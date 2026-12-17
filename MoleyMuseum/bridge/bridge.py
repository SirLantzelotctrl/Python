"""Moley Bridge CLI.

  python bridge.py start                 start the server in the background (no window)
  python bridge.py status                is Studio connected?
  python bridge.py run FILE [--ctx edit|server|client] [--timeout S]
                                         run a Luau file in Studio, print its result and Output
  python bridge.py exec "CODE" [...]     same, for a code string
  python bridge.py play [--seconds S]    Play-test for S seconds, then print errors and warnings
  python bridge.py logs [--since N] [--all]
  python bridge.py stop                  stop the server
"""
import argparse
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
PORT = int(os.environ.get("MOLEY_BRIDGE_PORT", "47800"))
BASE = f"http://127.0.0.1:{PORT}"


def token():
    with open(os.path.join(HERE, "token.txt"), encoding="utf-8") as f:
        return f.read().strip()


def call(method, path, payload=None, timeout=30):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(BASE + path, data=data, method=method, headers={"X-Bridge-Token": token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as e:
        return json.loads(e.read().decode("utf-8") or "{}")


def last_log():
    return call("GET", "/logs?since=999999999")["last"]


def print_logs(since, only_problems=False, contexts=None):
    out = call("GET", f"/logs?since={since}")
    shown = 0
    for line in out["logs"]:
        if contexts and line["ctx"] not in contexts:
            continue
        if only_problems and line["type"] not in ("MessageError", "MessageWarning"):
            continue
        tag = {"MessageError": "ERROR", "MessageWarning": "WARN", "MessageInfo": "info"}.get(line["type"], "out")
        print(f"[{line['ctx']}:{tag}] {line['msg']}")
        shown += 1
    return out["last"], shown


def run_code(code, ctx, timeout, name):
    before = last_log()
    res = call("POST", "/submit", {"code": code, "ctx": ctx, "timeout": timeout, "name": name}, timeout=timeout + 10)
    time.sleep(0.8)  # let the plugin flush Output lines
    print("--- Output ---")
    print_logs(before, contexts=[ctx])
    print("--- Result ---")
    if res.get("ok"):
        print("OK", res.get("value", ""))
        return 0
    print("FAILED", res.get("error", res))
    return 1


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("start")
    sub.add_parser("status")
    sub.add_parser("stop")
    p = sub.add_parser("run")
    p.add_argument("file")
    p.add_argument("--ctx", default="edit")
    p.add_argument("--timeout", type=float, default=180)
    p = sub.add_parser("exec")
    p.add_argument("code")
    p.add_argument("--ctx", default="edit")
    p.add_argument("--timeout", type=float, default=60)
    p = sub.add_parser("play")
    p.add_argument("--seconds", type=float, default=20)
    p = sub.add_parser("logs")
    p.add_argument("--since", type=int, default=0)
    p.add_argument("--all", action="store_true")
    a = ap.parse_args()

    if a.cmd == "start":
        pyw = os.path.join(os.path.dirname(sys.executable), "pythonw.exe")
        exe = pyw if os.path.exists(pyw) else sys.executable
        flags = 0x00000008 | 0x00000200 if os.name == "nt" else 0  # DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP
        subprocess.Popen([exe, os.path.join(HERE, "server.py")], cwd=HERE, creationflags=flags, close_fds=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
        for _ in range(20):
            time.sleep(0.25)
            try:
                print("server up:", call("GET", "/status", timeout=2))
                return 0
            except Exception:
                pass
        print("server did not start")
        return 1
    if a.cmd == "status":
        s = call("GET", "/status", timeout=5)
        print(json.dumps(s))
        seen = s.get("connected", {}).get("edit")
        print("Studio plugin connected" if seen is not None and seen < 30 else "Studio plugin NOT connected (open Studio and check the Moley Bridge button is on)")
        return 0
    if a.cmd == "stop":
        print(call("POST", "/stop", {}))
        return 0
    if a.cmd == "run":
        with open(a.file, encoding="utf-8") as f:
            code = f.read()
        return run_code(code, a.ctx, a.timeout, os.path.basename(a.file))
    if a.cmd == "exec":
        return run_code(a.code, a.ctx, a.timeout, "exec")
    if a.cmd == "play":
        before = last_log()
        code = (
            'local STS = game:GetService("StudioTestService")\n'
            f"local result = STS:ExecutePlayModeAsync({{ MoleyBridgeSeconds = {a.seconds} }})\n"
            'return "play test ended: " .. tostring(result)'
        )
        res = call("POST", "/submit", {"code": code, "ctx": "edit", "timeout": a.seconds + 90, "name": "play"}, timeout=a.seconds + 100)
        time.sleep(1.5)
        print("--- Play-mode Output (server + client) ---")
        print_logs(before, contexts=["server", "client"])
        print("--- Errors and warnings ---")
        _, problems = print_logs(before, only_problems=True, contexts=["server", "client"])
        print(f"{problems} error/warning line(s)")
        print("--- Result ---")
        print(res.get("value") if res.get("ok") else ("FAILED " + str(res.get("error", res))))
        return 0 if res.get("ok") and problems == 0 else 1
    if a.cmd == "logs":
        print_logs(a.since, only_problems=not a.all)
        return 0


if __name__ == "__main__":
    sys.exit(main() or 0)
