"""Strip all images/textures from a GLB (keeps geometry, node names and material names) and describe its parts.

  py -I tools/glb_geometry_only.py <in.glb> <out.glb>      -> writes out.glb, prints the parts JSON
Parts JSON: {nodeName: {"sheet": materialName} | {"glow": [r,g,b sRGB 0-1]}} used by assets/studio/ApplySurprisePieces.lua.
"""
import json
import struct
import sys


def read(path):
    b = open(path, "rb").read()
    jl = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + jl])
    off = 20 + jl
    bl = struct.unpack("<I", b[off:off + 4])[0]
    return j, b[off + 8:off + 8 + bl]


def srgb(c):
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def strip(j, binb):
    img_views = {i["bufferView"] for i in j.get("images", []) if "bufferView" in i}
    keep = [k for k in range(len(j["bufferViews"])) if k not in img_views]
    newbin, remap = bytearray(), {}
    for k in keep:
        bv = j["bufferViews"][k]
        while len(newbin) % 4:
            newbin.append(0)
        data = binb[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]]
        nbv = dict(bv)
        nbv["byteOffset"] = len(newbin)
        newbin += data
        remap[k] = len(remap)
        j["bufferViews"][k] = nbv
    j["bufferViews"] = [j["bufferViews"][k] for k in keep]
    for a in j.get("accessors", []):
        if "bufferView" in a:
            a["bufferView"] = remap[a["bufferView"]]
    for key in ("images", "textures", "samplers"):
        j.pop(key, None)
    for m in j.get("materials", []):
        pbr = m.get("pbrMetallicRoughness", {})
        for k in ("baseColorTexture", "metallicRoughnessTexture"):
            pbr.pop(k, None)
        m.pop("normalTexture", None)
        m.pop("occlusionTexture", None)
        m.pop("emissiveTexture", None)
    while len(newbin) % 4:
        newbin.append(0)
    j["buffers"] = [{"byteLength": len(newbin)}]
    return bytes(newbin)


def parts(j):
    out = {}
    for n in j["nodes"]:
        if "mesh" not in n:
            continue
        for p in j["meshes"][n["mesh"]]["primitives"]:
            m = j["materials"][p["material"]]
            if m["name"].endswith("_Neon"):
                e = m.get("emissiveFactor") or m.get("pbrMetallicRoughness", {}).get("baseColorFactor", [1, 1, 1])[:3]
                out[n["name"]] = {"glow": [round(srgb(c), 4) for c in e[:3]]}
            else:
                out.setdefault(n["name"], {"sheet": m["name"]})
    return out


def write(path, j, binb):
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    total = 12 + 8 + len(js) + 8 + len(binb)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total))
        f.write(struct.pack("<I4s", len(js), b"JSON") + js)
        f.write(struct.pack("<I4s", len(binb), b"BIN\0") + binb)


if __name__ == "__main__":
    j, binb = read(sys.argv[1])
    p = parts(j)
    nb = strip(j, binb)
    write(sys.argv[2], j, nb)
    print(json.dumps(p))
