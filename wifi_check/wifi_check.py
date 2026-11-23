#!/usr/bin/env python3
"""
wifi_check.py - find out what is slowing down your WiFi.

Works on Windows, macOS and Linux with Python 3.7+. Nothing to install, and it
does NOT need your router password: everything is measured from this computer.

What it checks
  * Signal strength, band (2.4 / 5 / 6 GHz), link rate, WiFi standard, encryption
  * Channel congestion from neighbouring networks, and the least crowded channel
  * Latency, jitter and packet loss to your router (the WiFi hop) and to the internet
  * DNS speed of the DNS server you use now vs. public ones
  * Download / upload speed, and how much latency rises under load (bufferbloat)
  * How many devices are on your network

Usage
  python wifi_check.py               Windows: py wifi_check.py   macOS: python3 wifi_check.py
  python wifi_check.py --plan 500    also compare against the speed you pay for (Mbit/s)
  python wifi_check.py --quick       skip the speed test and the device count

Run it at the spot where WiFi feels slow. The report is printed and saved to
wifi_report.txt. MAC addresses are masked and network names are hidden, so the
report is safe to share.
"""
import sys

if sys.version_info < (3, 7):
    sys.exit("This script needs Python 3.7 or newer - get it from https://www.python.org/downloads/")

import argparse
import http.client
import ipaddress
import os
import platform
import random
import re
import shutil
import socket
import ssl
import statistics
import struct
import subprocess
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from typing import Callable, Dict, List, Optional, Tuple

SYSTEM = platform.system()
IS_WIN = SYSTEM == "Windows"
IS_MAC = SYSTEM == "Darwin"
IS_LINUX = SYSTEM == "Linux"

INTERNET_HOST = "1.1.1.1"
PUBLIC_DNS = [("Cloudflare", "1.1.1.1"), ("Google", "8.8.8.8"), ("Quad9", "9.9.9.9")]
DNS_TEST_NAMES = ["google.com", "youtube.com", "netflix.com", "wikipedia.org", "amazon.com"]
SPEED_HOST = "speed.cloudflare.com"
DOWN_PATH = "/__down?bytes={n}"
UP_PATH = "/__up"
DOWN_CHUNK = 25_000_000
UP_CHUNK = 10_000_000
USER_AGENT = "wifi-check/1.0"

Probe = Callable[[], Optional[float]]


# --------------------------------------------------------------------------
# Small helpers
# --------------------------------------------------------------------------

def say(msg: str) -> None:
    print(msg, flush=True)


def _decode(data: bytes) -> str:
    """Console tools on Windows print in the OEM code page; elsewhere UTF-8."""
    if not data:
        return ""
    if IS_WIN:
        for enc in ("oem", "mbcs"):
            try:
                return data.decode(enc)
            except (LookupError, UnicodeDecodeError):
                pass
    return data.decode("utf-8", errors="replace")


def run(cmd: List[str], timeout: float = 20) -> Tuple[int, str]:
    """Run a command and return (exit code, combined output). Never raises."""
    kwargs = {"creationflags": 0x08000000} if IS_WIN else {}  # CREATE_NO_WINDOW
    try:
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           stdin=subprocess.DEVNULL, timeout=timeout, **kwargs)
        return p.returncode, _decode(p.stdout)
    except FileNotFoundError:
        return 127, ""
    except subprocess.TimeoutExpired as e:
        return 124, _decode(e.stdout or b"")
    except OSError as e:
        return 126, str(e)


def _num(text: Optional[str]) -> Optional[float]:
    """First number in a string; accepts both '866.7' and '866,7'."""
    if not text:
        return None
    m = re.search(r"-?\d+(?:[.,]\d+)?", text)
    return float(m.group().replace(",", ".")) if m else None


_MAC_RE = re.compile(r"\b[0-9A-Fa-f]{1,2}(?:[:-][0-9A-Fa-f]{1,2}){5}\b")
_IPV4_RE = re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b")


def normalize_mac(mac: str) -> str:
    return ":".join(p.zfill(2) for p in re.split(r"[:-]", mac.lower()))


def mask_mac(mac: str) -> str:
    """Keep the manufacturer part (first 3 bytes), hide the rest."""
    return ":".join(normalize_mac(mac).split(":")[:3] + ["xx", "xx", "xx"])


def mask_text(text: str) -> str:
    return _MAC_RE.sub(lambda m: mask_mac(m.group()), text)


def fmt_ms(v: Optional[float]) -> str:
    if v is None:
        return "-"
    return f"{v:.1f} ms" if v < 10 else f"{v:.0f} ms"


def fmt_mbps(v: Optional[float]) -> str:
    return "-" if v is None else (f"{v:.1f} Mbit/s" if v < 10 else f"{v:.0f} Mbit/s")


# --------------------------------------------------------------------------
# WiFi data model and channel maths
# --------------------------------------------------------------------------

@dataclass
class AP:
    ssid: str = ""
    bssid: str = ""
    channel: Optional[int] = None
    band: Optional[float] = None      # 2.4, 5.0 or 6.0 (GHz)
    width: Optional[int] = None       # channel width in MHz
    dbm: Optional[float] = None       # signal strength
    radio: str = ""                   # e.g. 802.11ax
    util_pct: Optional[float] = None  # channel utilisation the AP reports (Windows)
    stations: Optional[int] = None    # clients the AP reports (Windows)


@dataclass
class Link(AP):
    rx_mbps: Optional[float] = None
    tx_mbps: Optional[float] = None
    noise: Optional[float] = None
    cipher: str = ""
    auth: str = ""
    interface: str = ""

    @property
    def rate(self) -> Optional[float]:
        rates = [r for r in (self.rx_mbps, self.tx_mbps) if r]
        return max(rates) if rates else None


@dataclass
class WifiInfo:
    link: Optional[Link] = None
    aps: List[AP] = field(default_factory=list)
    raw_link: str = ""
    raw_scan: str = ""
    notes: List[str] = field(default_factory=list)


def pct_to_dbm(pct: float) -> float:
    """Windows / NetworkManager signal % -> approximate dBm."""
    return pct / 2 - 100


def band_for_channel(ch: int) -> float:
    return 2.4 if ch <= 14 else 5.0


def parse_band(text: Optional[str]) -> Optional[float]:
    v = _num(text)
    if v is None:
        return None
    if 2 <= v < 3:
        return 2.4
    if 4.9 <= v < 5.95:
        return 5.0
    if 5.95 <= v < 7.2:
        return 6.0
    return None


def freq_to_channel(mhz: float) -> Tuple[Optional[int], Optional[float]]:
    mhz = int(round(mhz))
    if mhz == 2484:
        return 14, 2.4
    if 2412 <= mhz <= 2472:
        return (mhz - 2407) // 5, 2.4
    if 5150 <= mhz <= 5895:
        return (mhz - 5000) // 5, 5.0
    if 5925 <= mhz <= 7125:
        return (mhz - 5950) // 5, 6.0
    return None, None


def signal_label(dbm: float) -> str:
    if dbm >= -50:
        return "excellent"
    if dbm >= -60:
        return "good"
    if dbm >= -67:
        return "fair"
    if dbm >= -75:
        return "weak"
    return "very weak"


BLOCKS_5GHZ = [(36, 48), (52, 64), (100, 112), (116, 128), (132, 144), (149, 161)]


def block_5ghz(ch: Optional[int]) -> Optional[Tuple[int, int]]:
    for lo, hi in BLOCKS_5GHZ:
        if ch is not None and lo <= ch <= hi:
            return lo, hi
    return None


def overlap_24(a: int, b: int) -> float:
    """How much two 20 MHz channels in 2.4 GHz overlap (1 = same, 0 = none)."""
    return max(0.0, (5 - abs(a - b)) / 5)


def _mw(dbm: float) -> float:
    return 10 ** (dbm / 10)


# --------------------------------------------------------------------------
# Windows: netsh wlan
# --------------------------------------------------------------------------

_KV_RE = re.compile(r"^\s*([^:\r\n]+?)\s*:\s?(.*?)\s*$")


def _win_key(key: str) -> Optional[str]:
    """Map an (often translated) netsh label to a field name."""
    k = re.sub(r"\s+\d+$", "", key.strip().lower())  # "SSID 1" -> "ssid"
    if k == "ssid":
        return "ssid"
    if k in ("bssid", "ap bssid"):
        return "bssid"
    if k in ("name", "namn", "nom", "nombre", "navn", "nimi"):
        return "name"
    if k in ("channel", "kanal", "canal", "kanaal", "canale", "kanava"):
        return "channel"
    if k in ("band", "bande", "banda", "bånd", "taajuusalue"):
        return "band"
    if k.startswith("radio"):
        return "radio"
    if k == "rssi":
        return "rssi"
    if k in ("signal", "signaal", "señal", "segnale", "sygnał", "signaali"):
        return "signal"
    if "utiliz" in k or "utnytt" in k or "auslastung" in k:
        return "util"
    if "station" in k:
        return "stations"
    if any(s in k for s in ("receive", "mottag", "empfang", "réception", "recepción", "vastaanotto")):
        return "rx"
    if any(s in k for s in ("transmit", "överför", "sende", "transmission", "transmisión", "lähetys")):
        return "tx"
    if k in ("cipher", "chiffer", "chiffrement", "encryption", "kryptering", "verschlüsselung", "cifrado"):
        return "cipher"
    if k in ("authentication", "autentisering", "authentifizierung", "authentification", "autenticación"):
        return "auth"
    return None


def _kv_blocks(text: str) -> List[Dict[str, str]]:
    blocks: List[Dict[str, str]] = []
    cur: Dict[str, str] = {}
    for line in text.splitlines():
        if not line.strip():
            if cur:
                blocks.append(cur)
                cur = {}
            continue
        m = _KV_RE.match(line)
        if m:
            kind = _win_key(m.group(1))
            if kind and kind not in cur:
                cur[kind] = m.group(2)
    if cur:
        blocks.append(cur)
    return blocks


def parse_netsh_interfaces(text: str) -> Optional[Link]:
    for b in _kv_blocks(text):
        if "ssid" not in b or not ("signal" in b or "rssi" in b or "channel" in b):
            continue
        link = Link(ssid=b["ssid"], bssid=b.get("bssid", ""), radio=b.get("radio", ""),
                    cipher=b.get("cipher", ""), auth=b.get("auth", ""), interface=b.get("name", ""))
        ch = _num(b.get("channel"))
        link.channel = int(ch) if ch is not None else None
        link.band = parse_band(b.get("band")) or (band_for_channel(link.channel) if link.channel else None)
        rssi, pct = _num(b.get("rssi")), _num(b.get("signal"))
        if rssi is not None and rssi < 0:
            link.dbm = rssi
        elif pct is not None:
            link.dbm = pct_to_dbm(pct)
        link.rx_mbps, link.tx_mbps = _num(b.get("rx")), _num(b.get("tx"))
        return link
    return None


def parse_netsh_networks(text: str) -> List[AP]:
    aps: List[AP] = []
    ssid = ""
    cur: Optional[AP] = None
    for line in text.splitlines():
        m = _KV_RE.match(line)
        if not m:
            continue
        kind, val = _win_key(m.group(1)), m.group(2)
        if kind == "ssid":
            ssid, cur = val, None
        elif kind == "bssid":
            cur = AP(ssid=ssid, bssid=val)
            aps.append(cur)
        elif cur is None:
            continue
        elif kind == "signal":
            p = _num(val)
            if p is not None and cur.dbm is None:
                cur.dbm = pct_to_dbm(p)
        elif kind == "rssi":
            r = _num(val)
            if r is not None and r < 0:
                cur.dbm = r
        elif kind == "channel":
            c = _num(val)
            cur.channel = int(c) if c is not None else None
        elif kind == "band":
            cur.band = parse_band(val)
        elif kind == "radio":
            cur.radio = val
        elif kind == "util":
            pm = re.search(r"\(\s*(\d+(?:[.,]\d+)?)\s*%", val)
            raw = _num(val)
            if pm:
                cur.util_pct = float(pm.group(1).replace(",", "."))
            elif raw is not None:
                cur.util_pct = raw * 100 / 255 if raw > 100 else raw
        elif kind == "stations":
            s = _num(val)
            cur.stations = int(s) if s is not None else None
    for ap in aps:
        if ap.band is None and ap.channel:
            ap.band = band_for_channel(ap.channel)
    return aps


def wifi_windows() -> WifiInfo:
    info = WifiInfo()
    code, out = run(["netsh", "wlan", "show", "interfaces"])
    info.raw_link = out
    info.link = parse_netsh_interfaces(out)
    code2, scan = run(["netsh", "wlan", "show", "networks", "mode=bssid"])
    info.raw_scan = scan
    info.aps = parse_netsh_networks(scan)
    if info.link is None or (not info.aps and code2 != 0):
        if "location" in (out + scan).lower() or code != 0 or code2 != 0:
            info.notes.append(
                "Windows 11 hides WiFi details unless Location is on: Settings > Privacy & security > "
                "Location > turn on 'Location services' and 'Let desktop apps access your location', "
                "then run this again.")
    if info.aps:
        info.notes.append("Windows lists nearby networks from its last background scan; "
                          "a few may be missing.")
    return info


# --------------------------------------------------------------------------
# macOS: system_profiler
# --------------------------------------------------------------------------

def parse_system_profiler(text: str) -> Tuple[Optional[Link], List[AP]]:
    current: Optional[Dict[str, str]] = None
    others: List[Dict[str, str]] = []
    section, section_indent, entry_indent = None, -1, None
    entry: Optional[Dict[str, str]] = None
    iface = ""
    for line in text.splitlines():
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip(" "))
        s = line.strip()
        if s in ("Current Network Information:", "Other Local Wi-Fi Networks:"):
            section = "current" if s.startswith("Current") else "other"
            section_indent, entry_indent, entry = indent, None, None
            continue
        if section and indent <= section_indent:
            section, entry = None, None
        if not section:
            m = re.match(r"^(en\d+|wl\w+):$", s)
            if m:
                iface = m.group(1)
            continue
        if entry_indent is None:
            entry_indent = indent
        if indent == entry_indent and s.endswith(":"):
            entry = {"ssid": s[:-1].strip(), "_iface": iface}
            if section == "current":
                if current is None:
                    current = entry
            else:
                others.append(entry)
        elif entry is not None and ":" in s:
            k, v = s.split(":", 1)
            entry[k.strip().lower()] = v.strip()

    def to_ap(d: Dict[str, str], cls):
        ap = cls(ssid=d.get("ssid", ""), radio=d.get("phy mode", ""))
        ch = d.get("channel", "")
        m = re.match(r"\s*(\d+)", ch)
        ap.channel = int(m.group(1)) if m else None
        m = re.search(r"(\d+(?:\.\d+)?)\s*GHz", ch)
        ap.band = parse_band(m.group(0)) if m else (band_for_channel(ap.channel) if ap.channel else None)
        m = re.search(r"(\d+)\s*MHz", ch)
        ap.width = int(m.group(1)) if m else None
        nums = re.findall(r"-\d+", d.get("signal / noise", ""))
        if nums:
            ap.dbm = float(nums[0])
        if cls is Link:
            if len(nums) > 1:
                ap.noise = float(nums[1])
            ap.tx_mbps = _num(d.get("transmit rate"))
            ap.auth = d.get("security", "")
            ap.interface = d.get("_iface", "")
        return ap

    link = to_ap(current, Link) if current else None
    return link, [to_ap(d, AP) for d in others]


def wifi_mac() -> WifiInfo:
    info = WifiInfo()
    code, out = run(["system_profiler", "SPAirPortDataType"], timeout=40)
    info.raw_link = out
    info.link, info.aps = parse_system_profiler(out)
    if info.link and info.link.ssid.startswith("<"):
        info.notes.append("macOS hides network names unless Terminal has Location access "
                          "(System Settings > Privacy & Security > Location Services). "
                          "That's fine - names aren't needed.")
    return info


# --------------------------------------------------------------------------
# Linux: nmcli / iw
# --------------------------------------------------------------------------

def split_nmcli(line: str) -> List[str]:
    """Split nmcli terse output on ':' while honouring '\\:' escapes."""
    fields, cur, esc = [], [], False
    for ch in line:
        if esc:
            cur.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            fields.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    fields.append("".join(cur))
    return fields


def parse_nmcli(text: str) -> Tuple[Optional[Link], List[AP]]:
    link, aps = None, []
    for line in text.splitlines():
        f = split_nmcli(line)
        if len(f) < 8:
            continue
        inuse, ssid, bssid, chan, freq, rate, signal, sec = f[:8]
        ap = AP(ssid=ssid, bssid=bssid.lower())
        ch, fr, sig = _num(chan), _num(freq), _num(signal)
        if fr:
            ap.channel, ap.band = freq_to_channel(fr)
        if ch is not None:
            ap.channel = int(ch)
        if ap.band is None and ap.channel:
            ap.band = band_for_channel(ap.channel)
        ap.dbm = pct_to_dbm(sig) if sig is not None else None
        aps.append(ap)
        if inuse.strip() == "*" and link is None:
            link = Link(**vars(ap))
            link.rx_mbps = _num(rate)
            link.auth = sec
    return link, aps


def parse_iw_link(text: str, link: Optional[Link]) -> Optional[Link]:
    if "Connected to" not in text:
        return link
    link = link or Link()
    m = re.search(r"Connected to ([0-9a-fA-F:]{17})", text)
    if m:
        link.bssid = m.group(1).lower()
    m = re.search(r"^\s*SSID:\s*(.+)$", text, re.M)
    if m and not link.ssid:
        link.ssid = m.group(1).strip()
    m = re.search(r"freq:\s*([\d.]+)", text)
    if m:
        link.channel, link.band = freq_to_channel(float(m.group(1)))
    m = re.search(r"signal:\s*(-\d+)\s*dBm", text)
    if m:
        link.dbm = float(m.group(1))
    m = re.search(r"rx bitrate:\s*([\d.]+)", text)
    if m:
        link.rx_mbps = float(m.group(1))
    m = re.search(r"tx bitrate:\s*([\d.]+)", text)
    if m:
        link.tx_mbps = float(m.group(1))
    m = re.search(r"\b(20|40|80|160|320)MHz", text)
    if m:
        link.width = int(m.group(1))
    return link


def wireless_ifaces_linux() -> List[str]:
    try:
        return sorted(n for n in os.listdir("/sys/class/net")
                      if os.path.isdir(f"/sys/class/net/{n}/wireless"))
    except OSError:
        return []


def wifi_linux() -> WifiInfo:
    info = WifiInfo()
    link: Optional[Link] = None
    if shutil.which("nmcli"):
        fields = "IN-USE,SSID,BSSID,CHAN,FREQ,RATE,SIGNAL,SECURITY"
        code, out = run(["nmcli", "-t", "-f", fields, "dev", "wifi", "list", "--rescan", "auto"], 40)
        if code != 0:
            code, out = run(["nmcli", "-t", "-f", fields, "dev", "wifi", "list"], 40)
        info.raw_scan = out
        link, info.aps = parse_nmcli(out)
    if shutil.which("iw"):
        for iface in wireless_ifaces_linux():
            _, out = run(["iw", "dev", iface, "link"])
            if "Connected to" in out:
                info.raw_link = out
                link = parse_iw_link(out, link)
                link.interface = iface
                break
    if link and not link.interface:
        ifaces = wireless_ifaces_linux()
        link.interface = ifaces[0] if ifaces else ""
    if not shutil.which("nmcli") and not shutil.which("iw"):
        info.notes.append("Install NetworkManager (nmcli) or 'iw' for WiFi details.")
    info.link = link
    return info


def get_wifi_info() -> WifiInfo:
    try:
        if IS_WIN:
            return wifi_windows()
        if IS_MAC:
            return wifi_mac()
        if IS_LINUX:
            return wifi_linux()
    except Exception as e:  # never let one probe kill the whole check
        return WifiInfo(notes=[f"Reading WiFi details failed: {e!r}"])
    return WifiInfo(notes=[f"WiFi details aren't supported on {SYSTEM}."])


# --------------------------------------------------------------------------
# IP, gateway (router) and DNS servers
# --------------------------------------------------------------------------

@dataclass
class NetInfo:
    local_ip: str = ""
    gateway: str = ""
    interface: str = ""
    dns: List[str] = field(default_factory=list)


def local_ip() -> str:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect((INTERNET_HOST, 80))  # UDP connect sends nothing
        return s.getsockname()[0]
    except OSError:
        return ""
    finally:
        s.close()


def _ipv4s(text: str) -> List[str]:
    out = []
    for ip in _IPV4_RE.findall(text):
        if ip not in out and not ip.startswith(("127.", "0.")):
            out.append(ip)
    return out


_PS_NET = (
    "$r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | "
    "Sort-Object { $_.RouteMetric + (Get-NetIPInterface -InterfaceIndex $_.ifIndex "
    "-AddressFamily IPv4).InterfaceMetric } | Select-Object -First 1; "
    "if ($r) { 'GW=' + $r.NextHop; 'IF=' + $r.InterfaceAlias; "
    "'DNS=' + ((Get-DnsClientServerAddress -InterfaceIndex $r.ifIndex -AddressFamily IPv4)"
    ".ServerAddresses -join ',') }"
)


def parse_route_print(text: str, my_ip: str = "") -> str:
    best = None
    for m in re.finditer(r"^\s*0\.0\.0\.0\s+0\.0\.0\.0\s+(\S+)\s+(\S+)\s+(\d+)", text, re.M):
        gw, iface_ip, metric = m.group(1), m.group(2), int(m.group(3))
        if not _IPV4_RE.fullmatch(gw):
            continue
        rank = (0 if iface_ip == my_ip else 1, metric)
        if best is None or rank < best[0]:
            best = (rank, gw)
    return best[1] if best else ""


def parse_proc_route(text: str, prefer: List[str]) -> Tuple[str, str]:
    best = None
    for line in text.splitlines()[1:]:
        p = line.split()
        if len(p) < 7 or p[1] != "00000000" or p[2] == "00000000":
            continue
        gw = socket.inet_ntoa(struct.pack("<L", int(p[2], 16)))
        rank = (0 if p[0] in prefer else 1, int(p[6]))
        if best is None or rank < best[0]:
            best = (rank, gw, p[0])
    return (best[1], best[2]) if best else ("", "")


def get_net_info() -> NetInfo:
    net = NetInfo(local_ip=local_ip())
    try:
        if IS_WIN:
            _, out = run(["powershell", "-NoProfile", "-NonInteractive", "-Command", _PS_NET], 30)
            for line in out.splitlines():
                if line.startswith("GW="):
                    net.gateway = (_ipv4s(line[3:]) or [""])[0]
                elif line.startswith("IF="):
                    net.interface = line[3:].strip()
                elif line.startswith("DNS="):
                    net.dns = _ipv4s(line[4:])
            if not net.gateway:
                _, out = run(["route", "print", "-4"])
                net.gateway = parse_route_print(out, net.local_ip)
        elif IS_MAC:
            _, out = run(["route", "-n", "get", "default"])
            m = re.search(r"gateway:\s*(\S+)", out)
            net.gateway = m.group(1) if m and _IPV4_RE.fullmatch(m.group(1)) else ""
            m = re.search(r"interface:\s*(\S+)", out)
            net.interface = m.group(1) if m else ""
            _, out = run(["scutil", "--dns"])
            net.dns = _ipv4s("\n".join(re.findall(r"nameserver\[\d+\]\s*:\s*(\S+)", out)))[:3]
        else:
            try:
                with open("/proc/net/route") as fh:
                    net.gateway, net.interface = parse_proc_route(fh.read(), wireless_ifaces_linux())
            except OSError:
                pass
            try:
                with open("/etc/resolv.conf") as fh:
                    net.dns = _ipv4s("\n".join(re.findall(r"^\s*nameserver\s+(\S+)", fh.read(), re.M)))
            except OSError:
                pass
            if not net.dns and shutil.which("resolvectl"):  # systemd-resolved stub at 127.0.0.53
                _, out = run(["resolvectl", "dns"])
                net.dns = _ipv4s(out)[:3]
    except Exception:
        pass
    return net


# --------------------------------------------------------------------------
# Latency: ping (or TCP connect when ping isn't usable)
# --------------------------------------------------------------------------

_RTT_RE = re.compile(r"([=<])\s*(\d+(?:[.,]\d+)?)\s*ms", re.I)


def parse_ping_rtt(output: str) -> Optional[float]:
    """RTT of the reply line. Reply lines carry 'TTL' in every language."""
    for line in output.splitlines():
        if "ttl" in line.lower():
            m = _RTT_RE.search(line)
            if m:
                v = float(m.group(2).replace(",", "."))
                return v / 2 if m.group(1) == "<" else v
    return None


def ping_once(host: str) -> Optional[float]:
    if IS_WIN:
        cmd = ["ping", "-n", "1", "-w", "1000", host]
    elif IS_MAC:
        cmd = ["ping", "-c", "1", "-t", "2", host]
    else:
        cmd = ["ping", "-c", "1", "-W", "1", host]
    _, out = run(cmd, timeout=4)
    return parse_ping_rtt(out)


def tcp_rtt(host: str, port: int, timeout: float = 1.0) -> Optional[float]:
    t0 = time.perf_counter()
    try:
        with socket.create_connection((host, port), timeout=timeout):
            pass
    except ConnectionRefusedError:
        pass  # a refusal is still a full round trip
    except OSError:
        return None
    return (time.perf_counter() - t0) * 1000


@dataclass
class Latency:
    host: str
    method: str
    samples: List[Optional[float]] = field(default_factory=list)

    @property
    def rtts(self) -> List[float]:
        return [s for s in self.samples if s is not None]

    @property
    def sent(self) -> int:
        return len(self.samples)

    @property
    def received(self) -> int:
        return len(self.rtts)

    @property
    def loss_pct(self) -> float:
        return 100.0 * (self.sent - self.received) / self.sent if self.sent else 0.0

    @property
    def median(self) -> Optional[float]:
        return statistics.median(self.rtts) if self.rtts else None

    @property
    def p95(self) -> Optional[float]:
        r = sorted(self.rtts)
        return r[int(round(0.95 * (len(r) - 1)))] if r else None

    @property
    def max(self) -> Optional[float]:
        return max(self.rtts) if self.rtts else None

    @property
    def jitter(self) -> Optional[float]:
        r = self.rtts
        return statistics.mean(abs(a - b) for a, b in zip(r, r[1:])) if len(r) > 1 else None

    def summary(self) -> str:
        if not self.sent:
            return "not measured"
        if not self.received:
            return f"no replies ({self.sent} tries, {self.method})"
        return (f"median {fmt_ms(self.median)}, 95% under {fmt_ms(self.p95)}, worst {fmt_ms(self.max)}, "
                f"jitter {fmt_ms(self.jitter)}, loss {self.loss_pct:.0f}% ({self.sent} x {self.method})")


def make_probe(host: str, use_icmp: bool, tcp_ports: List[int]) -> Tuple[Probe, str]:
    if use_icmp:
        for _ in range(3):
            if ping_once(host) is not None:
                return (lambda: ping_once(host)), "ping"
    for port in tcp_ports:
        if tcp_rtt(host, port) is not None:
            return (lambda p=port: tcp_rtt(host, p)), f"TCP:{port}"
    if use_icmp:
        return (lambda: ping_once(host)), "ping"
    return (lambda: None), "TCP"


def measure_latency(probe: Probe, host: str, method: str, count: Optional[int] = 40,
                    interval: float = 0.25, stop: Optional[threading.Event] = None) -> Latency:
    lat = Latency(host, method)
    next_t = time.perf_counter()
    while (count is None or lat.sent < count) and not (stop and stop.is_set()):
        lat.samples.append(probe())
        next_t += interval
        delay = next_t - time.perf_counter()
        if delay > 0:
            if stop:
                stop.wait(delay)
            else:
                time.sleep(delay)
        else:
            next_t = time.perf_counter()
    return lat


# --------------------------------------------------------------------------
# DNS
# --------------------------------------------------------------------------

def build_dns_query(name: str, tid: int) -> bytes:
    q = struct.pack(">HHHHHH", tid, 0x0100, 1, 0, 0, 0)  # recursion desired, 1 question
    for part in name.strip(".").split("."):
        q += bytes([len(part)]) + part.encode("ascii")
    return q + b"\x00" + struct.pack(">HH", 1, 1)  # type A, class IN


def dns_query(server: str, name: str, timeout: float = 2.0) -> Optional[float]:
    tid = random.randint(0, 0xFFFF)
    query = build_dns_query(name, tid)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.settimeout(timeout)
        try:
            t0 = time.perf_counter()
            s.sendto(query, (server, 53))
            while time.perf_counter() - t0 < timeout:
                data, _ = s.recvfrom(4096)
                if len(data) >= 4 and struct.unpack(">H", data[:2])[0] == tid and data[2] & 0x80:
                    return (time.perf_counter() - t0) * 1000
        except OSError:
            return None
    return None


@dataclass
class DnsResult:
    label: str
    server: str
    is_current: bool
    times: List[Optional[float]] = field(default_factory=list)

    @property
    def ok(self) -> List[float]:
        return [t for t in self.times if t is not None]

    @property
    def median(self) -> Optional[float]:
        return statistics.median(self.ok) if self.ok else None


def dns_test(net: NetInfo) -> List[DnsResult]:
    servers: List[DnsResult] = []
    for ip in net.dns[:2]:
        label = "Your DNS (the router)" if ip == net.gateway else "Your DNS"
        servers.append(DnsResult(label, ip, True))
    for name, ip in PUBLIC_DNS:
        if ip not in net.dns[:2]:
            servers.append(DnsResult(name, ip, False))

    def work(r: DnsResult) -> None:
        r.times = [dns_query(r.server, n) for n in DNS_TEST_NAMES]

    with ThreadPoolExecutor(len(servers) or 1) as ex:
        list(ex.map(work, servers))
    return servers


# --------------------------------------------------------------------------
# Devices on the network
# --------------------------------------------------------------------------

def parse_neighbors(text: str, net: ipaddress.IPv4Network) -> Dict[str, str]:
    found: Dict[str, str] = {}
    for line in text.splitlines():
        ipm, macm = _IPV4_RE.search(line), _MAC_RE.search(line)
        if not ipm or not macm:
            continue
        if re.search(r"\b0x0\b", line):  # /proc/net/arp: incomplete entry
            continue
        ip, mac = ipm.group(), normalize_mac(macm.group())
        try:
            addr = ipaddress.ip_address(ip)
        except ValueError:
            continue
        if addr not in net or addr in (net.network_address, net.broadcast_address):
            continue
        if mac == "00:00:00:00:00:00" or int(mac[:2], 16) & 1:  # empty / multicast / broadcast
            continue
        found[ip] = mac
    return found


def count_devices(net_info: NetInfo) -> Optional[Dict[str, str]]:
    """Nudge every address in the /24 so the OS learns who is there, then read the ARP table."""
    if not net_info.local_ip:
        return None
    net = ipaddress.ip_network(net_info.local_ip + "/24", strict=False)
    if not net.is_private:
        return None
    targets = [str(h) for h in net.hosts() if str(h) != net_info.local_ip]
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        for _ in range(2):
            for ip in targets:
                try:
                    s.sendto(b"\x00", (ip, 9))  # discard port; we only need the ARP lookup
                except OSError:
                    pass
            time.sleep(0.6)
    time.sleep(2.0)
    if IS_LINUX and os.path.exists("/proc/net/arp"):
        with open("/proc/net/arp") as fh:
            text = fh.read()
    else:
        _, text = run(["arp", "-an"] if IS_MAC else ["arp", "-a"])
    devices = parse_neighbors(text, net)
    if net_info.local_ip:
        devices.setdefault(net_info.local_ip, "this computer")
    return devices


# --------------------------------------------------------------------------
# Speed test with latency under load
# --------------------------------------------------------------------------

@dataclass
class SpeedResult:
    down: Optional[float] = None
    up: Optional[float] = None
    load_down: Optional[Latency] = None
    load_up: Optional[Latency] = None
    error: str = ""


def _https_conn() -> http.client.HTTPConnection:
    return http.client.HTTPSConnection(SPEED_HOST, timeout=10, context=ssl.create_default_context())


def _err(e: BaseException) -> str:
    if isinstance(e, ssl.SSLCertVerificationError) or "CERTIFICATE_VERIFY_FAILED" in str(e):
        return ("Python can't verify HTTPS certificates. On macOS open Applications > Python 3.x and "
                "run 'Install Certificates.command', then try again.")
    if isinstance(e, socket.gaierror):
        return f"couldn't look up {SPEED_HOST} (no internet connection or DNS failure)"
    return f"{type(e).__name__}: {e}"


def throughput_mbps(samples: List[Tuple[float, int]], warmup: float) -> Optional[float]:
    after = [s for s in samples if s[0] >= warmup]
    if len(after) < 2:
        after = samples
    if len(after) < 2:
        return None
    (t0, b0), (t1, b1) = after[0], after[-1]
    return (b1 - b0) * 8 / (t1 - t0) / 1e6 if t1 > t0 else None


def _transfer(work, streams: int, duration: float, warmup: float) -> Tuple[Optional[float], List[str]]:
    stop = threading.Event()
    lock = threading.Lock()
    total = [0]
    errors: List[str] = []

    def add(n: int) -> None:
        with lock:
            total[0] += n

    threads = [threading.Thread(target=work, args=(stop, add, errors), daemon=True) for _ in range(streams)]
    for t in threads:
        t.start()
    samples: List[Tuple[float, int]] = []
    t0 = time.perf_counter()
    while True:
        elapsed = time.perf_counter() - t0
        with lock:
            samples.append((elapsed, total[0]))
        if elapsed >= duration or not any(t.is_alive() for t in threads):
            break
        time.sleep(0.2)
    stop.set()
    for t in threads:
        t.join(timeout=2)
    return throughput_mbps(samples, warmup), errors


def _download_worker(conn_factory):
    def work(stop, add, errors):
        while not stop.is_set():
            conn = None
            try:
                conn = conn_factory()
                conn.request("GET", DOWN_PATH.format(n=DOWN_CHUNK), headers={"User-Agent": USER_AGENT})
                resp = conn.getresponse()
                if resp.status != 200:
                    errors.append(f"download: HTTP {resp.status}")
                    return
                while not stop.is_set():
                    data = resp.read(65536)
                    if not data:
                        break
                    add(len(data))
            except Exception as e:
                if not stop.is_set():
                    errors.append("download: " + _err(e))
                return
            finally:
                if conn:
                    conn.close()
    return work


def _upload_worker(conn_factory):
    block = os.urandom(65536)

    def work(stop, add, errors):
        while not stop.is_set():
            conn = None
            try:
                conn = conn_factory()
                conn.putrequest("POST", UP_PATH)
                conn.putheader("User-Agent", USER_AGENT)
                conn.putheader("Content-Type", "application/octet-stream")
                conn.putheader("Content-Length", str(UP_CHUNK))
                conn.endheaders()
                sent = 0
                while sent < UP_CHUNK and not stop.is_set():
                    piece = block[: min(len(block), UP_CHUNK - sent)]
                    conn.send(piece)
                    sent += len(piece)
                    add(len(piece))
                if sent >= UP_CHUNK:
                    resp = conn.getresponse()
                    resp.read()
                    if resp.status >= 400:
                        errors.append(f"upload: HTTP {resp.status}")
                        return
            except Exception as e:
                if not stop.is_set():
                    errors.append("upload: " + _err(e))
                return
            finally:
                if conn:
                    conn.close()
    return work


def run_speedtest(probe: Probe, method: str, host: str, conn_factory=_https_conn,
                  duration: float = 10.0, streams: int = 4, warmup: float = 2.0) -> SpeedResult:
    res = SpeedResult()
    try:  # fail fast if the test server isn't reachable
        conn = conn_factory()
        conn.request("GET", DOWN_PATH.format(n=1000), headers={"User-Agent": USER_AGENT})
        resp = conn.getresponse()
        resp.read()
        conn.close()
        if resp.status != 200:
            res.error = f"speed test server answered HTTP {resp.status}"
            return res
    except Exception as e:
        res.error = _err(e)
        return res

    for phase, worker in (("down", _download_worker(conn_factory)), ("up", _upload_worker(conn_factory))):
        stop = threading.Event()
        holder: Dict[str, Latency] = {}
        lt = threading.Thread(
            target=lambda: holder.__setitem__("lat", measure_latency(probe, host, method, None, 0.25, stop)),
            daemon=True)
        lt.start()
        mbps, errors = _transfer(worker, streams, duration, warmup)
        stop.set()
        lt.join(timeout=5)
        if phase == "down":
            res.down, res.load_down = mbps, holder.get("lat")
        else:
            res.up, res.load_up = mbps, holder.get("lat")
        if errors and not mbps:
            res.error = (res.error + "; " if res.error else "") + errors[0]
    return res


# --------------------------------------------------------------------------
# Analysis
# --------------------------------------------------------------------------

HIGH, MED, LOW, OK = 3, 2, 1, 0
SEV_LABEL = {HIGH: "HIGH", MED: "MED ", LOW: "INFO", OK: " OK "}


@dataclass
class Finding:
    sev: int
    area: str     # wifi | internet | dns | info
    title: str
    why: str = ""
    fix: str = ""


@dataclass
class Context:
    net: NetInfo = field(default_factory=NetInfo)
    wifi: WifiInfo = field(default_factory=WifiInfo)
    router: Optional[Latency] = None
    internet: Optional[Latency] = None
    dns: List[DnsResult] = field(default_factory=list)
    speed: Optional[SpeedResult] = None
    devices: Optional[Dict[str, str]] = None
    plan: Optional[float] = None


def _is_own(ap: AP, link: Link) -> bool:
    if link.bssid and ap.bssid and normalize_mac(ap.bssid) == normalize_mac(link.bssid):
        return True
    return bool(link.ssid) and not link.ssid.startswith("<") and ap.ssid == link.ssid


def neighbours(ctx: Context) -> List[AP]:
    link = ctx.wifi.link
    return [ap for ap in ctx.wifi.aps
            if ap.channel and ap.dbm is not None and not (link and _is_own(ap, link))]


def best_24_channel(aps: List[AP]) -> Tuple[int, Dict[int, float]]:
    scores = {c: sum(_mw(ap.dbm) * overlap_24(c, ap.channel) for ap in aps
                     if ap.band == 2.4 and ap.dbm >= -85) for c in (1, 6, 11)}
    return min(scores, key=scores.get), scores


def best_5_block(aps: List[AP]) -> Tuple[Tuple[int, int], Dict[Tuple[int, int], float]]:
    seen_149 = any(ap.band == 5.0 and ap.channel and ap.channel >= 149 for ap in aps)
    blocks = [b for b in BLOCKS_5GHZ if b[0] != 149 or seen_149]
    scores = {b: sum(_mw(ap.dbm) for ap in aps if ap.band == 5.0 and block_5ghz(ap.channel) == b
                     and ap.dbm >= -85) for b in blocks}
    return min(scores, key=scores.get), scores


def _block_name(b: Tuple[int, int]) -> str:
    return f"{b[0]}-{b[1]}" + (" (DFS)" if 52 <= b[0] <= 144 else "")


def analyze(ctx: Context) -> List[Finding]:
    F: List[Finding] = []
    link = ctx.wifi.link
    r, i = ctx.router, ctx.internet

    # ---- the WiFi link itself
    if link is None:
        F.append(Finding(LOW, "info", "Couldn't read WiFi details on this computer",
                         "It may be on Ethernet, or the OS blocked access (see notes). Latency, DNS and "
                         "speed results below are still valid for this connection."))
    else:
        if ctx.net.interface and link.interface and ctx.net.interface != link.interface:
            F.append(Finding(LOW, "info", f"Internet traffic goes over '{ctx.net.interface}', not WiFi",
                             "Latency and speed results describe that connection, not the WiFi."))
        if link.dbm is not None:
            d = link.dbm
            fix = ("Move closer to the router or clear the path (walls, floors, mirrors, aquariums, "
                   "appliances). Put the router high, central and in the open - not in a cabinet, behind "
                   "the TV or on the floor. For rooms far away, add a mesh node or access point "
                   "(ideally wired to the router).")
            if d < -75:
                F.append(Finding(HIGH, "wifi", f"Very weak WiFi signal ({d:.0f} dBm)",
                                 "Below -75 dBm the connection drops to its slowest speeds and loses packets.",
                                 fix))
            elif d < -67:
                F.append(Finding(MED, "wifi", f"Weak WiFi signal ({d:.0f} dBm)",
                                 "Video calls and streaming want -67 dBm or better.", fix))
            else:
                F.append(Finding(OK, "wifi", f"Signal strength is {signal_label(d)} ({d:.0f} dBm)"))
        if link.noise is not None and link.dbm is not None:
            snr = link.dbm - link.noise
            if snr < 20:
                F.append(Finding(HIGH if snr < 15 else MED, "wifi", f"Noisy radio environment (SNR {snr:.0f} dB)",
                                 "Interference from microwaves, baby monitors, cordless phones, Bluetooth, "
                                 "USB 3 hubs/drives or cheap LED drivers drowns out the WiFi signal.",
                                 "Keep the router and this device away from those sources; prefer 5 GHz."))
        if link.band == 2.4:
            own5 = [ap for ap in ctx.wifi.aps if _is_own(ap, link) and ap.band and ap.band >= 5]
            why = "2.4 GHz is slower and shared with every neighbour, microwave and Bluetooth device."
            if own5:
                why += (f" Your router's 5 GHz signal is visible here at {max(a.dbm for a in own5):.0f} dBm,"
                        " so this device could use it.")
            F.append(Finding(MED, "wifi", "Connected on the 2.4 GHz band", why,
                             "Connect to the router's 5 GHz network. If it uses one name for both bands and "
                             "keeps putting you on 2.4 GHz, give 5 GHz its own name in the router settings "
                             "(or move closer - 5 GHz has shorter range)."))
        elif link.band:
            F.append(Finding(OK, "wifi", f"Connected on the faster {link.band:g} GHz band"))
        m = re.search(r"802\.11\s*([a-z]+)", link.radio.lower())
        mode = m.group(1) if m else ""
        if mode in ("a", "b", "g"):
            F.append(Finding(HIGH, "wifi", f"Old WiFi standard in use (802.11{mode}, max 54 Mbit/s)",
                             "Either the router or this computer's WiFi card is very old, or the router "
                             "is set to a legacy mode.",
                             "Set the router's wireless mode to include n/ac/ax; replace a pre-2012 router."))
        elif mode == "n" and link.band and link.band >= 5:
            F.append(Finding(LOW, "wifi", "WiFi 4 (802.11n) on 5 GHz",
                             "The router or this WiFi card only supports WiFi 4; WiFi 5/6 is 3-10x faster."))
        sec = (link.cipher + " " + link.auth).lower()
        if "tkip" in sec or "wep" in sec:
            F.append(Finding(HIGH, "wifi", "Legacy encryption (WEP/TKIP) caps WiFi at 54 Mbit/s",
                             "Routers drop to 802.11g speeds when TKIP or WEP is enabled - and it's insecure.",
                             "In the router's wireless security settings choose WPA2-AES (CCMP) or WPA3."))
        rate = link.rate
        if rate:
            low = 60 if link.band == 2.4 else 200
            if rate < low:
                F.append(Finding(MED, "wifi", f"Low WiFi link rate ({rate:.0f} Mbit/s)",
                                 "That's the raw radio speed to the router; real downloads get roughly half. "
                                 "It's usually caused by weak signal, interference or narrow channels.",
                                 "See the signal and channel items above."))
        if link.width and link.band and link.band >= 5 and link.width <= 20:
            F.append(Finding(MED, "wifi", f"Narrow {link.width} MHz channel on {link.band:g} GHz",
                             "On 5 GHz, 80 MHz channels are about 4x faster than 20 MHz.",
                             "In the router's 5 GHz settings set channel width to 80 MHz (or 'auto 20/40/80')."))

        # ---- channel congestion
        nbrs = neighbours(ctx)
        if link.channel and link.band == 2.4:
            ov = [ap for ap in nbrs if ap.band == 2.4 and overlap_24(link.channel, ap.channel) > 0 and ap.dbm >= -82]
            strong = [ap for ap in ov if ap.dbm >= -67]
            best, scores = best_24_channel(nbrs)
            cur_score = sum(_mw(ap.dbm) * overlap_24(link.channel, ap.channel) for ap in nbrs
                            if ap.band == 2.4 and ap.dbm >= -85)
            better = best != link.channel and cur_score > 2 * scores[best] + 1e-12
            fix = f"In the router's 2.4 GHz settings pick channel {best} (least crowded here) with 20 MHz width." \
                if better else "Use 5 GHz for anything that needs speed."
            if link.channel not in (1, 6, 11):
                F.append(Finding(MED, "wifi", f"Router uses channel {link.channel} on 2.4 GHz",
                                 "Only channels 1, 6 and 11 don't overlap; anything in between collides "
                                 "with two sets of neighbours.", fix))
            if len(ov) >= 6 or len(strong) >= 2:
                F.append(Finding(HIGH, "wifi", f"Crowded channel: {len(ov)} neighbouring networks overlap "
                                 f"channel {link.channel}", "WiFi takes turns: every network on the same "
                                 "airwaves steals talk time from yours.", fix))
            elif len(ov) >= 3 or strong:
                F.append(Finding(MED, "wifi", f"Busy channel: {len(ov)} neighbouring networks overlap "
                                 f"channel {link.channel}", "Overlapping networks share the airtime with yours.",
                                 fix))
            elif link.channel in (1, 6, 11):
                F.append(Finding(OK, "wifi", f"Channel {link.channel} is not crowded "
                                 f"({len(ov)} overlapping neighbours)"))
        elif link.channel and link.band == 5.0:
            same = [ap for ap in nbrs if ap.band == 5.0 and ap.channel == link.channel and ap.dbm >= -82]
            cur_block = block_5ghz(link.channel)
            in_block = [ap for ap in nbrs if ap.band == 5.0 and cur_block and block_5ghz(ap.channel) == cur_block
                        and ap.dbm >= -82]
            best, scores = best_5_block(nbrs)
            fix = (f"In the router's 5 GHz settings pick a channel in {_block_name(best)}, the least crowded "
                   "range here." if cur_block and best != cur_block else "Nothing to change.")
            if len(same) >= 3 or any(ap.dbm >= -67 for ap in same) or len(in_block) >= 6:
                F.append(Finding(MED, "wifi", f"{len(in_block)} neighbouring networks share your 5 GHz "
                                 f"channels ({_block_name(cur_block) if cur_block else link.channel})",
                                 "They compete with your network for airtime.", fix))
            else:
                F.append(Finding(OK, "wifi", f"5 GHz channel {link.channel} is not crowded"))
        own_scan = [ap for ap in ctx.wifi.aps if link.bssid and ap.bssid
                    and normalize_mac(ap.bssid) == normalize_mac(link.bssid)]
        util = own_scan[0].util_pct if own_scan else None
        if util is not None and util >= 40:
            F.append(Finding(HIGH if util >= 60 else MED, "wifi",
                             f"Your router says its channel is busy {util:.0f}% of the time",
                             "That's airtime already used by your own devices and neighbours before "
                             "this device gets a turn.",
                             "Move to a less crowded channel, put stationary devices (TV, console, PC) on "
                             "Ethernet, and pause cloud backups/updates while you need speed."))

    # ---- WiFi hop: this device -> router
    if r and r.sent:
        if not r.received:
            F.append(Finding(LOW, "info", "The router didn't answer latency probes",
                             "Some routers block ping; the WiFi hop couldn't be measured."))
        else:
            fix = ("Get a stronger signal (see above), switch to 5 GHz, and turn off WiFi power saving "
                   "(Windows: Control Panel > Power Options > 'Wireless Adapter Settings' = Maximum Performance).")
            bad = False
            if r.loss_pct >= 5:
                F.append(Finding(HIGH, "wifi", f"{r.loss_pct:.0f}% packet loss between this device and the router",
                                 "Losing packets on the WiFi hop itself means weak signal or interference; "
                                 "every lost packet is resent and slows everything down.", fix))
                bad = True
            elif r.loss_pct > 0:
                F.append(Finding(MED, "wifi", f"Some packet loss to the router ({r.loss_pct:.1f}%)",
                                 "A healthy WiFi hop loses nothing.", fix))
                bad = True
            if r.median is not None and r.median > 20:
                F.append(Finding(HIGH, "wifi", f"Slow WiFi hop: router answers in {fmt_ms(r.median)} (median)",
                                 "A healthy WiFi link answers in 1-5 ms.", fix))
                bad = True
            elif r.median is not None and r.median > 8:
                F.append(Finding(MED, "wifi", f"Sluggish WiFi hop: router answers in {fmt_ms(r.median)} (median)",
                                 "A healthy WiFi link answers in 1-5 ms.", fix))
                bad = True
            if (r.jitter or 0) > 15 or (r.p95 or 0) > 100:
                F.append(Finding(MED, "wifi", f"Unstable WiFi latency (jitter {fmt_ms(r.jitter)}, "
                                 f"worst {fmt_ms(r.max)})",
                                 "Spikes on the WiFi hop come from interference, a congested channel or the "
                                 "device's WiFi power saving. They cause lag in calls and games.", fix))
                bad = True
            if not bad:
                F.append(Finding(OK, "wifi", f"WiFi hop to the router is healthy ({fmt_ms(r.median)}, no loss)"))

    # ---- router -> internet
    if i and i.sent:
        if not i.received:
            F.append(Finding(HIGH, "internet", f"No replies from the internet ({i.host})",
                             "The internet test host couldn't be reached at all.",
                             "Restart the modem and router; if it stays down, contact your ISP."))
        else:
            r_loss = r.loss_pct if r and r.received else 0.0
            extra_loss = i.loss_pct - r_loss
            if extra_loss >= 3:
                F.append(Finding(HIGH, "internet", f"{i.loss_pct:.0f}% packet loss to the internet, "
                                 f"{r_loss:.0f}% to the router",
                                 "Packets vanish between your router and the internet - that's the modem, "
                                 "the line or your ISP, not WiFi.",
                                 "Restart modem and router, check/replace the cable between them; if it "
                                 "persists, send this report to your ISP."))
            base = r.median if r and r.received and r.median is not None else 0.0
            extra = (i.median or 0) - base
            if extra > 80:
                F.append(Finding(MED, "internet", f"High latency beyond your router ({fmt_ms(i.median)} to "
                                 f"{i.host})", "Fixed-line internet is usually 5-30 ms to Cloudflare.",
                                 "Restart the modem; if it stays high, ask your ISP."))
            elif extra_loss < 3:
                F.append(Finding(OK, "internet", f"Internet latency is fine ({fmt_ms(i.median)} to {i.host})"))

    # ---- speed and bufferbloat
    sp = ctx.speed
    if sp:
        idle = i.median if i and i.received else None
        loaded = [l.median for l in (sp.load_down, sp.load_up) if l and l.received and l.median is not None]
        if idle is not None and loaded:
            inc = max(loaded) - idle
            fix = ("Turn on SQM / Smart Queue Management in the router (often called 'Smart Queue', "
                   "'Adaptive QoS', 'Bandwidth Control', fq_codel or CAKE) and set it to ~90% of your "
                   "measured speeds. If your router has no such option, a newer router fixes it.")
            if inc >= 100:
                F.append(Finding(HIGH, "internet", f"Bufferbloat: latency jumps by {inc:.0f} ms when the "
                                 "connection is busy", "Whenever something downloads or uploads (updates, "
                                 "backups, streaming), everything else turns laggy - calls freeze, pages "
                                 "hang. This is one of the most common 'slow WiFi' causes.", fix))
            elif inc >= 30:
                F.append(Finding(MED, "internet", f"Some bufferbloat: latency rises {inc:.0f} ms under load",
                                 "Calls and games will stutter while others are downloading.", fix))
            else:
                F.append(Finding(OK, "internet", f"No bufferbloat (latency +{max(inc, 0):.0f} ms under load)"))
        rate = link.rate if link else None
        wifi_path = bool(link) and not (ctx.net.interface and link.interface and ctx.net.interface != link.interface)
        if sp.down and rate and wifi_path and sp.down >= 0.55 * rate:
            F.append(Finding(MED, "wifi", f"The WiFi link is capping your speed ({fmt_mbps(sp.down)} on a "
                             f"{rate:.0f} Mbit/s link)", "You're getting about all this WiFi link can carry.",
                             "Stronger signal, 5 GHz, wider channels or a newer router raise the ceiling."))
        if ctx.plan and sp.down:
            pct = 100 * sp.down / ctx.plan
            if pct < 50:
                F.append(Finding(HIGH, "internet" if not rate or sp.down < 0.4 * rate else "wifi",
                                 f"Download is {fmt_mbps(sp.down)} - only {pct:.0f}% of the "
                                 f"{ctx.plan:g} Mbit/s you pay for",
                                 "If the WiFi items above look fine, the shortfall is the router or the ISP.",
                                 "Test with a laptop on an Ethernet cable at the router: if that is also "
                                 "slow, call your ISP; if it's fast, the problem is WiFi."))
            elif pct < 80:
                F.append(Finding(MED, "info", f"Download is {pct:.0f}% of your {ctx.plan:g} Mbit/s plan",
                                 "Over WiFi, 60-80% of the plan is normal on fast plans."))
            else:
                F.append(Finding(OK, "internet", f"You get {pct:.0f}% of the speed you pay for"))
        if ctx.plan and rate and wifi_path and rate * 0.6 < ctx.plan:
            F.append(Finding(LOW, "wifi", f"This WiFi link ({rate:.0f} Mbit/s) can't carry your full "
                             f"{ctx.plan:g} Mbit/s plan", "WiFi delivers roughly 50-70% of its link rate."))

    # ---- DNS
    cur = [d for d in ctx.dns if d.is_current]
    pub = [d for d in ctx.dns if not d.is_current and d.median is not None]
    if cur and pub:
        best = min(pub, key=lambda d: d.median)
        dead = [d for d in cur if not d.ok]
        working = [d for d in cur if d.median is not None]
        if dead and not working:
            F.append(Finding(HIGH, "dns", "Your DNS server isn't answering",
                             "Websites can't be looked up, so they hang before loading.",
                             f"Use {best.server} ({best.label}) as DNS in the router or on this device."))
        elif working:
            cm = min(d.median for d in working)
            fails = sum(len(d.times) - len(d.ok) for d in cur)
            if cm > 40 and cm > 2 * best.median:
                F.append(Finding(MED, "dns", f"Slow DNS: your DNS takes {fmt_ms(cm)} vs {fmt_ms(best.median)} "
                                 f"for {best.label}", "Every new site needs DNS lookups first, so pages are "
                                 "slow to start loading.",
                                 f"Set DNS to {best.server} ({best.label}) in the router's DHCP/LAN or WAN "
                                 "settings, or on this device."))
            elif fails:
                F.append(Finding(MED, "dns", f"Your DNS server dropped {fails} of {sum(len(d.times) for d in cur)} "
                                 "lookups", "Failed lookups make pages hang for seconds.",
                                 f"Use {best.server} ({best.label}) as DNS."))
            else:
                F.append(Finding(OK, "dns", f"DNS is responsive ({fmt_ms(cm)})"))

    # ---- devices
    if ctx.devices is not None and len(ctx.devices) >= 30:
        F.append(Finding(LOW, "info", f"{len(ctx.devices)} devices answered on your network",
                         "Every device shares the router's airtime; idle ones still chatter.",
                         "In the router's device list, remove anything you don't recognise, and move "
                         "TVs, consoles and desktops to Ethernet."))

    F.sort(key=lambda f: -f.sev)
    return F


def verdict(findings: List[Finding]) -> str:
    wifi = [f for f in findings if f.area == "wifi" and f.sev >= MED]
    inet = [f for f in findings if f.area in ("internet", "dns") and f.sev >= MED]
    if any(f.sev == HIGH for f in wifi) and not any(f.sev == HIGH for f in inet):
        return "The main problem is the WiFi link between this device and your router."
    if wifi and inet:
        return ("Problems on both the WiFi link and the internet side. Fix the WiFi items first "
                "(they're usually free), then the internet ones.")
    if wifi:
        return "The WiFi link between this device and your router is holding you back."
    if inet:
        return ("Your WiFi looks fine - the slowdown is between your router and the internet "
                "(router settings, modem or ISP).")
    return ("No serious problems found from this spot right now. If WiFi is slow at other times "
            "or places, run this again there and then.")


# --------------------------------------------------------------------------
# Report
# --------------------------------------------------------------------------

def _wrap(text: str, indent: int, width: int = 92) -> List[str]:
    words, lines, cur = text.split(), [], ""
    for w in words:
        if cur and len(cur) + 1 + len(w) > width - indent:
            lines.append(cur)
            cur = w
        else:
            cur = f"{cur} {w}" if cur else w
    if cur:
        lines.append(cur)
    return [" " * indent + l for l in lines]


def render(ctx: Context, findings: List[Finding], include_raw: bool = False) -> str:
    out: List[str] = []
    add = out.append
    bar = "=" * 92
    add(bar)
    add(f" WiFi check report - {time.strftime('%Y-%m-%d %H:%M')} - {SYSTEM} {platform.release()}")
    add(bar)
    add("")
    add("VERDICT")
    out.extend(_wrap(verdict(findings), 2))
    problems = [f for f in findings if f.sev >= LOW]
    good = [f for f in findings if f.sev == OK]
    add("")
    add("PROBLEMS FOUND (most important first)" if problems else "PROBLEMS FOUND: none")
    for f in problems:
        add(f"  [{SEV_LABEL[f.sev]}] {f.title}")
        if f.why:
            out.extend(_wrap("Why: " + f.why, 9))
        if f.fix:
            out.extend(_wrap("Fix: " + f.fix, 9))
    if good:
        add("")
        add("LOOKS GOOD")
        for f in good:
            add(f"  [ OK ] {f.title}")

    add("")
    add("MEASUREMENTS")
    link = ctx.wifi.link
    if link:
        parts = []
        if link.band:
            parts.append(f"{link.band:g} GHz")
        if link.channel:
            parts.append(f"channel {link.channel}")
        if link.width:
            parts.append(f"{link.width} MHz wide")
        if link.radio:
            parts.append(link.radio)
        add(f"  WiFi        : {', '.join(parts) or 'connected'}")
        if link.dbm is not None:
            snr = f", noise {link.noise:.0f} dBm, SNR {link.dbm - link.noise:.0f} dB" if link.noise is not None else ""
            add(f"  Signal      : {link.dbm:.0f} dBm ({signal_label(link.dbm)}){snr}")
        rates = [f"{n} {fmt_mbps(v)}" for n, v in (("receive", link.rx_mbps), ("send", link.tx_mbps)) if v]
        if rates:
            add(f"  Link rate   : {', '.join(rates)}")
        if link.auth or link.cipher:
            add(f"  Security    : {' / '.join(x for x in (link.auth, link.cipher) if x)}")
    else:
        add("  WiFi        : not detected")
    add(f"  Router      : {ctx.net.gateway or 'unknown'}" + (f" via {ctx.net.interface}" if ctx.net.interface else ""))
    if ctx.router:
        add(f"  To router   : {ctx.router.summary()}")
    if ctx.internet:
        add(f"  To internet : {ctx.internet.summary()}")
    sp = ctx.speed
    if sp:
        if sp.down or sp.up:
            add(f"  Speed       : download {fmt_mbps(sp.down)}, upload {fmt_mbps(sp.up)} (Cloudflare)")
        loaded = [(n, l) for n, l in (("downloading", sp.load_down), ("uploading  ", sp.load_up)) if l and l.sent]
        for k, (name, l) in enumerate(loaded):
            add(f"  {'Under load' if k == 0 else '':<12}{':' if k == 0 else ' '} while {name} - {l.summary()}")
        if sp.error:
            out.extend(_wrap(f"Speed test problem: {sp.error}", 2))
    if ctx.dns:
        add("  DNS lookups :")
        for d in ctx.dns:
            fails = len(d.times) - len(d.ok)
            res = fmt_ms(d.median) + (f", {fails} failed" if fails else "") if d.ok else "no answer"
            add(f"      {d.label + ' ' + d.server:<34} {res}")
    if ctx.devices is not None:
        rnd = sum(1 for m in ctx.devices.values() if ":" in m and int(m[:2], 16) & 2)
        add(f"  Devices     : {len(ctx.devices)} found on the local network"
            + (f" ({rnd} with private/random addresses - usually phones, tablets, laptops)" if rnd else ""))

    nb = neighbours(ctx)
    if nb:
        add("")
        add(f"NEARBY NETWORKS ({len(nb)} seen, not counting yours)")
        for band in (2.4, 5.0, 6.0):
            chans: Dict[int, List[float]] = {}
            for ap in nb:
                if ap.band == band:
                    chans.setdefault(ap.channel, []).append(ap.dbm)
            if not chans:
                continue
            cells = []
            for ch in sorted(chans):
                mark = "*" if link and link.channel == ch and link.band == band else ""
                cells.append(f"ch{ch}{mark}: {len(chans[ch])} (best {max(chans[ch]):.0f})")
            out.extend(_wrap(f"{band:g} GHz: " + "  ".join(cells), 2))
        best = []
        if any(ap.band == 2.4 for ap in nb):
            best.append(f"2.4 GHz channel {best_24_channel(nb)[0]}")
        if any(ap.band == 5.0 for ap in nb):
            best.append(f"5 GHz channels {_block_name(best_5_block(nb)[0])}")
        if best:
            add("  Least crowded: " + "; ".join(best) + ("   (* = your channel)" if link else ""))

    if ctx.devices:
        add("")
        add("DEVICES (MAC addresses masked)")
        def ipkey(ip: str):
            return tuple(int(x) for x in ip.split("."))
        for ip in sorted(ctx.devices, key=ipkey):
            mac = ctx.devices[ip]
            tag = " (router)" if ip == ctx.net.gateway else ""
            if ":" in mac:
                tag += " (private/random address)" if int(mac[:2], 16) & 2 else ""
                mac = mask_mac(mac)
            add(f"  {ip:<16} {mac}{tag}")

    if ctx.wifi.notes:
        add("")
        add("NOTES")
        for n in ctx.wifi.notes:
            out.extend(_wrap("- " + n, 2))

    raw = []
    if include_raw or link is None:
        raw.append(("WiFi connection", ctx.wifi.raw_link))
    if include_raw:
        raw.append(("WiFi scan", ctx.wifi.raw_scan))
    for title, text in raw:
        if text.strip():
            if link and link.ssid and not link.ssid.startswith("<"):
                text = text.replace(link.ssid, "<your network>")
            add("")
            add(f"RAW: {title} (MAC addresses masked)")
            out.extend("  " + l.rstrip() for l in mask_text(text).splitlines() if l.strip())
    add("")
    add(bar)
    return "\n".join(out)


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------

def parse_args(argv=None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Find what is slowing down your WiFi (no router password needed).")
    p.add_argument("--plan", type=float, metavar="MBPS", help="download speed you pay for, in Mbit/s")
    p.add_argument("--quick", action="store_true", help="skip the speed test and the device count")
    p.add_argument("--no-speedtest", action="store_true", help="skip the speed test")
    p.add_argument("--no-devices", action="store_true", help="skip counting devices on the network")
    p.add_argument("--raw", action="store_true",
                   help="append raw OS output (includes neighbours' network names)")
    p.add_argument("--out", default="wifi_report.txt", help="where to save the report (default: wifi_report.txt)")
    return p.parse_args(argv)


def main(argv=None) -> int:
    args = parse_args(argv)
    try:
        sys.stdout.reconfigure(errors="replace")
    except Exception:
        pass
    ctx = Context(plan=args.plan)
    do_speed = not (args.quick or args.no_speedtest)
    do_devices = not (args.quick or args.no_devices)

    say("WiFi check - takes about a minute. Stay where WiFi feels slow and pause big downloads.\n")
    say("[1/5] Reading network settings and the WiFi connection...")
    ctx.net = get_net_info()
    ctx.wifi = get_wifi_info()

    say("[2/5] Measuring latency to your router and the internet (~15 s)...")
    icmp_ok = ping_once("127.0.0.1") is not None
    inet_probe, inet_method = make_probe(INTERNET_HOST, icmp_ok, [443, 53])
    results: Dict[str, Latency] = {}
    threads = [threading.Thread(target=lambda: results.__setitem__(
        "internet", measure_latency(inet_probe, INTERNET_HOST, inet_method)))]
    if ctx.net.gateway:
        gw_probe, gw_method = make_probe(ctx.net.gateway, icmp_ok, [80, 443, 53])
        threads.append(threading.Thread(target=lambda: results.__setitem__(
            "router", measure_latency(gw_probe, ctx.net.gateway, gw_method))))
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    ctx.router, ctx.internet = results.get("router"), results.get("internet")

    say("[3/5] Testing DNS speed...")
    ctx.dns = dns_test(ctx.net)

    if do_devices:
        say("[4/5] Looking for devices on your network...")
        try:
            ctx.devices = count_devices(ctx.net)
        except Exception:
            ctx.devices = None
    else:
        say("[4/5] Device count skipped.")

    if do_speed:
        say("[5/5] Speed test with latency under load (~25 s)...")
        ctx.speed = run_speedtest(inet_probe, inet_method, INTERNET_HOST)
    else:
        say("[5/5] Speed test skipped.")

    report = render(ctx, analyze(ctx), include_raw=args.raw)
    say("")
    say(report)
    try:
        with open(args.out, "w", encoding="utf-8") as fh:
            fh.write(report + "\n")
        say(f"\nSaved to {os.path.abspath(args.out)}")
    except OSError as e:
        say(f"\nCouldn't save the report: {e}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit("\nStopped.")
