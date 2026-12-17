"""Write a Rojo-style sourcemap.json for src/ so luau-lsp can type-check requires.
Usage: python3 tools/sourcemap.py [SRC_DIR] [OUT]"""
import json
import os
import sys

INITS = {"init.luau": "ModuleScript", "init.server.luau": "Script", "init.client.luau": "LocalScript"}


def node(path):
    name = os.path.basename(path)
    if os.path.isdir(path):
        found = [f for f in INITS if os.path.exists(os.path.join(path, f))]
        n = {"name": name, "className": INITS[found[0]] if found else "Folder", "children": []}
        if found:
            n["filePaths"] = [os.path.join(path, found[0])]
        for child in sorted(os.listdir(path)):
            if child in INITS:
                continue
            c = node(os.path.join(path, child))
            if c:
                n["children"].append(c)
        return n
    if not name.endswith(".luau"):
        return None
    base, cls = name[:-5], "ModuleScript"
    if base.endswith(".server"):
        base, cls = base[:-7], "Script"
    elif base.endswith(".client"):
        base, cls = base[:-7], "LocalScript"
    return {"name": base, "className": cls, "filePaths": [path]}


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "src"
    out = sys.argv[2] if len(sys.argv) > 2 else "sourcemap.json"
    game = {"name": "Game", "className": "DataModel", "children": []}
    services = {}
    for svc in sorted(os.listdir(src)):
        kids = [node(os.path.join(src, svc, c)) for c in sorted(os.listdir(os.path.join(src, svc)))]
        kids = [k for k in kids if k]
        if svc == "StarterPlayerScripts":
            sp = services.setdefault("StarterPlayer", {"name": "StarterPlayer", "className": "StarterPlayer", "children": []})
            sp["children"].append({"name": "StarterPlayerScripts", "className": "StarterPlayerScripts", "children": kids})
        else:
            services[svc] = {"name": svc, "className": svc, "children": kids}
    game["children"] = list(services.values())
    with open(out, "w") as f:
        json.dump(game, f, indent=1)
    print("wrote", out)


if __name__ == "__main__":
    main()
