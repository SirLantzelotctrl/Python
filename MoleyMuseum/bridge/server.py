"""Moley Bridge server: lets a coding agent run Luau in an open Roblox Studio and read its Output.

Runs on 127.0.0.1 only. The MoleyBridge Studio plugin long-polls /poll for commands, posts their
results to /result and streams Output lines to /log. bridge.py (the CLI) talks to /submit and /logs.
Every request must carry the shared token from token.txt (header X-Bridge-Token).

Start:  pythonw server.py      (no window)   or   python server.py
Stop:   python bridge.py stop
"""
import json
import os
import socket
import secrets
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HERE = os.path.dirname(os.path.abspath(__file__))
PORT = int(os.environ.get("MOLEY_BRIDGE_PORT", "47800"))
TOKEN_FILE = os.path.join(HERE, "token.txt")
POLL_HOLD_SECONDS = 20
MAX_LOG_LINES = 5000

if not os.path.exists(TOKEN_FILE):
    with open(TOKEN_FILE, "w", encoding="utf-8") as f:
        f.write(secrets.token_hex(16))
TOKEN = open(TOKEN_FILE, encoding="utf-8").read().strip()

lock = threading.Condition()
queues = {"edit": [], "server": [], "client": []}
results = {}
logs = []  # dicts: n, t, ctx, type, msg
log_counter = 0
last_seen = {}  # ctx -> time of last poll
shutdown_requested = False


def add_log(ctx, kind, msg):
    global log_counter
    log_counter += 1
    logs.append({"n": log_counter, "t": time.time(), "ctx": ctx, "type": kind, "msg": msg})
    if len(logs) > MAX_LOG_LINES:
        del logs[: len(logs) - MAX_LOG_LINES]


class Handler(BaseHTTPRequestHandler):
    server_version = "MoleyBridge/1"

    def log_message(self, *args):
        pass

    def _send(self, code, payload=None):
        body = b"" if payload is None else json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    def _authorized(self):
        if self.headers.get("X-Bridge-Token") != TOKEN:
            self._send(403, {"error": "bad token"})
            return False
        return True

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(n).decode("utf-8")) if n else {}

    def do_GET(self):
        if not self._authorized():
            return
        url = urlparse(self.path)
        q = parse_qs(url.query)
        if url.path == "/poll":
            ctx = q.get("ctx", ["edit"])[0]
            deadline = time.time() + POLL_HOLD_SECONDS
            with lock:
                last_seen[ctx] = time.time()
                while not queues.get(ctx) and time.time() < deadline and not shutdown_requested:
                    lock.wait(timeout=max(0.0, deadline - time.time()))
                last_seen[ctx] = time.time()
                if queues.get(ctx):
                    cmd = queues[ctx].pop(0)
                    return self._send(200, cmd)
            return self._send(200, {"id": None})
        if url.path == "/logs":
            since = int(q.get("since", ["0"])[0])
            with lock:
                return self._send(200, {"logs": [l for l in logs if l["n"] > since], "last": log_counter})
        if url.path == "/status":
            with lock:
                now = time.time()
                return self._send(200, {"connected": {k: round(now - v, 1) for k, v in last_seen.items()}, "queued": {k: len(v) for k, v in queues.items()}})
        self._send(404, {"error": "not found"})

    def do_POST(self):
        global shutdown_requested
        if not self._authorized():
            return
        url = urlparse(self.path)
        data = self._body()
        if url.path == "/submit":
            ctx = data.get("ctx", "edit")
            if ctx not in queues:
                return self._send(400, {"error": "ctx must be edit, server or client"})
            cmd_id = uuid.uuid4().hex
            timeout = float(data.get("timeout", 120))
            with lock:
                queues[ctx].append({"id": cmd_id, "code": data["code"], "name": data.get("name", "chunk")})
                lock.notify_all()
                deadline = time.time() + timeout
                while cmd_id not in results and time.time() < deadline:
                    lock.wait(timeout=max(0.0, deadline - time.time()))
                if cmd_id in results:
                    return self._send(200, results.pop(cmd_id))
                # drop it if the plugin never picked it up
                queues[ctx] = [c for c in queues[ctx] if c["id"] != cmd_id]
            return self._send(504, {"ok": False, "error": f"no result within {timeout:.0f}s (is the MoleyBridge plugin on in Studio?)"})
        if url.path == "/result":
            with lock:
                results[data["id"]] = data
                lock.notify_all()
            return self._send(200, {"ok": True})
        if url.path == "/log":
            with lock:
                for m in data.get("messages", []):
                    add_log(data.get("ctx", "?"), m.get("type", "Output"), m.get("msg", ""))
            return self._send(200, {"ok": True})
        if url.path == "/stop":
            self._send(200, {"ok": True})
            with lock:
                shutdown_requested = True
                lock.notify_all()
            threading.Thread(target=self.server.shutdown, daemon=True).start()
            return
        self._send(404, {"error": "not found"})


class ThreadingHTTPServerV6(ThreadingHTTPServer):
    address_family = socket.AF_INET6


if __name__ == "__main__":
    # Studio refuses IP literals like 127.0.0.1, so the plugin uses "localhost", which can resolve
    # to either loopback address. Listen on both (loopback only, never the network).
    httpd = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    httpd.daemon_threads = True
    try:
        httpd6 = ThreadingHTTPServerV6(("::1", PORT), Handler)
        httpd6.daemon_threads = True
        threading.Thread(target=httpd6.serve_forever, daemon=True).start()
        original_shutdown = httpd.shutdown

        def shutdown_both():
            httpd6.shutdown()
            original_shutdown()

        httpd.shutdown = shutdown_both
    except OSError:
        pass
    print(f"Moley Bridge listening on http://localhost:{PORT}")
    httpd.serve_forever()
