import json, struct, sys

def read_glb(path):
    with open(path, "rb") as f:
        data = f.read()
    magic, ver, length = struct.unpack_from("<4sII", data, 0)
    off = 12
    jchunk = None
    bchunk = None
    while off < length:
        clen, ctype = struct.unpack_from("<I4s", data, off)
        off += 8
        chunk = data[off:off + clen]
        off += clen
        if ctype == b"JSON":
            jchunk = json.loads(chunk.decode("utf-8"))
        else:
            bchunk = chunk
    return jchunk, bchunk

if __name__ == "__main__":
    path = sys.argv[1]
    j, b = read_glb(path)
    print("asset", j.get("asset"))
    print("scenes", j.get("scenes"))
    print("nodes:")
    for i, n in enumerate(j.get("nodes", [])):
        print(" ", i, n.get("name"), "mesh=", n.get("mesh"), "skin=", n.get("skin"), "children=", n.get("children"), "trans=", n.get("translation"), "rot=", n.get("rotation"), "scale=", n.get("scale"))
    print("meshes:", [(m.get("name"), len(m.get("primitives", [])), [p.get("material") for p in m.get("primitives", [])]) for m in j.get("meshes", [])])
    print("materials:", json.dumps(j.get("materials", []), indent=1)[:1500])
    print("textures:", j.get("textures"))
    print("images:", [(im.get("name"), im.get("mimeType"), im.get("uri")) for im in j.get("images", [])])
    for i, s in enumerate(j.get("skins", [])):
        print("skin", i, s.get("name"), "joints", [j["nodes"][k].get("name") for k in s.get("joints", [])], "skeleton", s.get("skeleton"))
    print("animations:", len(j.get("animations", [])))
    for i, a in enumerate(j.get("animations", [])):
        targets = {}
        for ch in a.get("channels", []):
            node = ch["target"].get("node")
            targets.setdefault(j["nodes"][node].get("name"), []).append(ch["target"]["path"])
        print(" ", i, a.get("name"), "channels", len(a.get("channels", [])), "samplers", len(a.get("samplers", [])), "targets", {k: sorted(set(v)) for k, v in targets.items()})
    print("accessors:", len(j.get("accessors", [])), "bufferViews:", len(j.get("bufferViews", [])), "bin bytes:", len(b) if b else 0)
