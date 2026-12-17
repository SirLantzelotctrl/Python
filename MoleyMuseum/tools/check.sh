#!/usr/bin/env bash
# Runs a Studio build script against the API-validated Roblox mock.
# Usage: tools/check.sh studio/01_BuildWorld.lua [out.txt]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cache="${MOLEY_TOOLS_CACHE:-$here/.cache}"
mkdir -p "$cache"
if [ ! -x "$cache/luau" ]; then
  curl -sSL -o "$cache/luau.zip" https://github.com/luau-lang/luau/releases/latest/download/luau-ubuntu.zip
  (cd "$cache" && unzip -o -q luau.zip)
fi
if [ ! -f "$cache/api.luau" ]; then
  curl -sSL -o "$cache/api.json" https://raw.githubusercontent.com/MaximumADHD/Roblox-Client-Tracker/roblox/Full-API-Dump.json
  python3 "$here/gen_api.py" "$cache/api.json" "$cache/api.luau"
fi
script="$1"
out="${2:-/dev/stdout}"
combined="$cache/combined_$(basename "$script" .lua).luau"
cat "$cache/api.luau" "$here/rbxmock.luau" "$script" "$here/dump_parts.luau" > "$combined"
"$cache/luau" "$combined" > "$out"
