# wifi_check

Finds what is slowing down your WiFi. A single Python file that works on Windows, macOS
and Linux with nothing to install. It **doesn't need your router password**: it measures
everything from the computer it runs on.

## Run it

Run it on a laptop at the spot where WiFi feels slow, and pause big downloads first.

| OS      | Command                         |
|---------|---------------------------------|
| Windows | `py wifi_check.py`              |
| macOS   | `python3 wifi_check.py`         |
| Linux   | `python3 wifi_check.py`         |

Options:

- `--plan 500` compares your speed with what you pay for (Mbit/s)
- `--quick` skips the speed test and the device count (takes about 20 s instead of about 60 s)
- `--raw` adds the raw OS output, which includes your neighbours' network names

The report is printed and saved to `wifi_report.txt`. MAC addresses are masked and
network names are left out, so you can share it.

## What it checks

| Check | What a bad result means |
|---|---|
| Signal strength, noise | The device is too far from the router, or something is interfering |
| Band (2.4 / 5 / 6 GHz), link rate, WiFi standard | The device is stuck on a slow band, or the router or WiFi card is old |
| Encryption | WEP/TKIP limits WiFi to 54 Mbit/s |
| Nearby networks per channel | Neighbours compete for airtime; the report suggests the least crowded channel |
| Ping to the router | Problems on the WiFi hop itself (loss, lag spikes) |
| Ping to the internet | Problems past the router: the modem, the line or the ISP |
| Latency while downloading/uploading | Bufferbloat; fix it with SQM/QoS in the router |
| DNS speed vs. Cloudflare/Google/Quad9 | A slow DNS server makes every new page slow to start |
| Download/upload speed | Compared with the WiFi link rate and, with `--plan`, with your plan |
| Devices on the network | Many devices share the airtime |

## Notes

- **Windows 11:** WiFi details need Location turned on. Go to Settings > Privacy & security > Location,
  turn on *Location services* and *Let desktop apps access your location*.
- **macOS:** network names show as `<redacted>` unless Terminal has Location access. The
  check still works without them.
- The speed test uses Cloudflare's public endpoint `speed.cloudflare.com`.
