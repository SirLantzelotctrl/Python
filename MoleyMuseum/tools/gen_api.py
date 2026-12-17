"""Turn Roblox's Full-API-Dump.json into a Luau table the mock validates against.
Usage: python3 gen_api.py Full-API-Dump.json api.luau"""
import json, sys


def q(text):
    # JSON string escaping is valid Luau string syntax for these names
    return json.dumps(text)


src, dst = sys.argv[1], sys.argv[2]
d = json.load(open(src))
WRITABLE = (None, "None", "PluginSecurity", "LocalUserSecurity")
out = ["__API = {classes={"]
for c in d["Classes"]:
    props = []
    for m in c["Members"]:
        if m["MemberType"] != "Property":
            continue
        tags = m.get("Tags") or []
        sec = m.get("Security")
        write = sec.get("Write") if isinstance(sec, dict) else sec
        ro = "ReadOnly" in tags or "NotScriptable" in tags or write not in WRITABLE
        props.append('[%s]={ro=%s,t=%s,cat=%s}' % (q(m["Name"]), "true" if ro else "false", q(m["ValueType"]["Name"]), q(m["ValueType"]["Category"])))
    sup = q(c["Superclass"]) if c["Superclass"] != "<<<ROOT>>>" else "nil"
    creatable = "false" if "NotCreatable" in (c.get("Tags") or []) else "true"
    out.append('[%s]={super=%s,creatable=%s,props={%s}},' % (q(c["Name"]), sup, creatable, ",".join(props)))
out.append("},enums={")
for e in d["Enums"]:
    out.append('[%s]={%s},' % (q(e["Name"]), ",".join('[%s]=%d' % (q(i["Name"]), i["Value"]) for i in e["Items"])))
out.append("}}")
open(dst, "w").write("\n".join(out))
print("API version", d.get("Version"), "classes", len(d["Classes"]), "enums", len(d["Enums"]))
