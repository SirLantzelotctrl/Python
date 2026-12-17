"""Install the MoleyBridge plugin into Roblox Studio's local Plugins folder (Windows).

Creates token.txt if needed and writes the plugin with that token baked in.
Studio loads it automatically; if the toolbar button doesn't appear, restart Studio.
Uninstall: delete %LOCALAPPDATA%\\Roblox\\Plugins\\MoleyBridge.lua
"""
import os
import secrets

HERE = os.path.dirname(os.path.abspath(__file__))
token_file = os.path.join(HERE, "token.txt")
if not os.path.exists(token_file):
    with open(token_file, "w", encoding="utf-8") as f:
        f.write(secrets.token_hex(16))
token = open(token_file, encoding="utf-8").read().strip()

with open(os.path.join(HERE, "MoleyBridge.plugin.lua"), encoding="utf-8") as f:
    source = f.read().replace("__MOLEY_BRIDGE_TOKEN__", token)

plugins = os.path.join(os.environ["LOCALAPPDATA"], "Roblox", "Plugins")
os.makedirs(plugins, exist_ok=True)
target = os.path.join(plugins, "MoleyBridge.lua")
with open(target, "w", encoding="utf-8") as f:
    f.write(source)
print("installed", target)
