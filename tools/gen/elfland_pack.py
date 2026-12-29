#!/usr/bin/env python3
"""One upload pack of env-elfland-* modules plus the data that places them in Studio (plain Python, no Blender).

  py -I tools/gen/elfland_pack.py [--pack kit|scene] [--out DIR] [--data-only] [--chunk BYTES]      (CI: python3 -I)

Packs (PACKS): "kit" (default, builds/elfland-pack) = the 55 uploaded modules (frozen list UPLOADED) and the test city;
"scene" (builds/elfland-scene-pack) = the ten scene modules (frozen list SCENE, uploaded), no city: only the row of modules.
The names below are those of the kit pack; the scene pack writes env-elfland-scene-pack.glb.

Why not bundle_kit.py: that script needs Blender, re-encodes every mesh, lays the meshes out on a grid, splits by budget and
writes a tracked manifest per kit. Here the exported GLB buffers are copied unchanged, so the pack is the same bytes every time
and every mesh keeps its module origin (all nodes at the origin, identity transforms).

Written (nothing tracked by Git):
  env-elfland-pack.glb   one node and one mesh per source mesh; name = elfland_<module with _>[_Neon|_Water]
  manifest.json          meshes, triangles, collision shapes and the axis conversion, readable
  data.txt               the same numbers plus the city baum2 and the row of unused modules, compact (format: see encode())
  tool.luau              tools/studio/elfland_place.luau without comments and indentation
  chunks/NN-*.luau       ready-to-run Studio snippets of at most --chunk bytes with checksums; http.luau is the short way
--data-only skips the GLB (and needs none): all numbers come from assets/specs, and the pack build checks the GLBs against them.

AXES. Specs and layouts: Blender, x east, y north, z up, 1 unit = 1 stud. Here "module axes" means Roblox axes with
(X, Y, Z) = (x, z, -y): the axes of the GLB and of the transform in elfland_city_baum2.json; a yaw keeps its value as a turn about +Y.
The Studio import shows a mesh turned by 180 degrees about Y (assets/catalog/roblox-model-ids-toyorc.md); the place tool corrects that.

COLLISION comes from collision.proxies of the specs. Box = block, Wedge = wedge (high end at +y), Hull = round: a cylinder for a round
footprint, two cylinders and a block between them for a longish one, never one box. The walkable mound becomes four flat cylinders with
0.7 stud steps that follow its profile. elfland_walkcheck.py itself never reads proxies, it walks on the visible meshes.
"""
import json
import math
import re
import struct
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
P = "env-elfland-"
# Frozen: the modules of the uploaded pack (roblox-elfland-asset-ids.md). Newer modules stay out until a new upload is approved.
UPLOADED = tuple(P + n for n in """
    banner-leaf bridge-arched-32 bridge-portal bridge-rope-32 fairy-ring fern-giant garden-bed gate-arch ground-leaf-litter
    ground-moss ground-paving-ivory ground-roots hanger hollow-door lantern-hanging lantern-post moon-pool moon-ruin-arch
    moon-shrine mound mushroom-glow-a mushroom-glow-b platform-bracket platform-deck-16 platform-deck-32 platform-railing-16
    platform-railing-8 platform-railing-gate platform-ring-quarter root-arch root-curtain root-ground-a root-ground-b
    rune-stone signpost spirit-totem spring-spout stair-landing-end stair-spiral-quarter stair-straight statue-warden
    tree-crown-blossom tree-crown-gold tree-crown-green tree-crown-lobe-blossom tree-crown-lobe-gold tree-crown-lobe-green
    tree-fork-top tree-limb-a tree-limb-b tree-root-base tree-trunk-a tree-trunk-b vine-hanging walkway-straight-16
""".split())
# Frozen: the second uploaded pack, the scene modules of 2026-12-29. Its row stands west of the row of the kit pack.
SCENE = tuple(P + n for n in """
    bridge-wood-arched-32 fence-rail-8 lantern-post-wood path-curve-90 path-plaza-24 path-straight-16 shrine-stone
    tree-blossom-a tree-blossom-b waterfall-rim
""".split())
CITY = REPO / "tools/gen/elfland_city_baum2.json"
TOOL = REPO / "tools/studio/elfland_place.luau"
SUFFIXES = ("", "_Neon", "_Water")
# printable ASCII without quotes, backslash, square brackets and backtick: 88 characters = 44 digits x continuation bit
ALPHABET = "".join(chr(c) for c in range(33, 127) if chr(c) not in "\"'\\[]`")
BASE = 44
MOUND_RINGS = ((0.0, 13.5), (1.1, 10.3), (2.2, 7.4), (2.8, 5.8))      # (z, radius), build_mound() in elfland_kit.py
ROW_X, ROW_GAP = -170.0, 8.0                                           # row of unused modules, west of the city
# pack name -> modules, city layout (or none: every module stands in the row), x of the row
PACKS = {"kit": {"name": "env-elfland-pack", "modules": UPLOADED, "city": True, "row_x": ROW_X},
         "scene": {"name": "env-elfland-scene-pack", "modules": SCENE, "city": False, "row_x": -240.0}}
FIXED, LOOSE, ROW = 0, 1, 2


def fail(message):
    raise SystemExit(f"elfland_pack: {message}")


def r3(v):
    return round(v, 3) + 0.0


def load_specs(modules):
    specs = {}
    for module in sorted(modules):
        f = REPO / "assets/specs" / f"{module}.json"
        if not f.exists():
            fail(f"{module}: spec is missing")
        specs[module] = json.loads(f.read_text(encoding="utf-8"))
    return specs


def pack_name(node):
    body = node
    suffix = next((s for s in SUFFIXES[1:] if node.endswith(s)), "")
    if suffix:
        body = node[:-len(suffix)]
    return re.sub(r"[^a-z0-9]+", "_", body.removeprefix("env-")) + suffix


# ------------------------------------------------------------------ pack
def read_glb(path):
    raw = path.read_bytes()
    magic, version, total = struct.unpack_from("<4sII", raw)
    if magic != b"glTF" or version != 2 or total != len(raw):
        fail(f"{path.name} is no GLB 2 file")
    size, kind = struct.unpack_from("<I4s", raw, 12)
    if kind != b"JSON":
        fail(f"{path.name}: first chunk is not JSON")
    doc = json.loads(raw[20:20 + size])
    start = 20 + size
    size, kind = struct.unpack_from("<I4s", raw, start)
    if kind != b"BIN\0":
        fail(f"{path.name}: second chunk is not BIN")
    return doc, raw[start + 8:start + 8 + size]


def check_glb(module, spec, doc):
    """The GLB must be the export of the committed spec: same nodes, triangles and bounds."""
    want = {m["object"]: m for m in spec["modules"]}
    nodes = doc["nodes"]
    if sorted(n["name"] for n in nodes) != sorted(want):
        fail(f"{module}: nodes differ from the spec, export it again")
    for n in nodes:
        if set(n) - {"name", "mesh"} or len(doc["meshes"][n["mesh"]]["primitives"]) != 1:
            fail(f"{module}: node {n['name']} has a transform or several primitives")
        prim, m = doc["meshes"][n["mesh"]]["primitives"][0], want[n["name"]]
        pos = doc["accessors"][prim["attributes"]["POSITION"]]
        lo = [pos["min"][0], -pos["max"][2], pos["min"][1]]
        hi = [pos["max"][0], -pos["min"][2], pos["max"][1]]
        far = max(abs(a - b) for a, b in zip(lo + hi, m["boundsStuds"]["min"] + m["boundsStuds"]["max"]))
        if far > 0.002 or doc["accessors"][prim["indices"]]["count"] != 3 * m["triangles"]:
            fail(f"{module}: {n['name']} differs from the spec, export it again")


def build_pack(specs, pack_id):
    out = {"asset": {"generator": "eldoria elfland_pack.py", "version": "2.0"}, "scene": 0,
           "scenes": [{"name": pack_id, "nodes": []}], "nodes": [], "materials": [], "meshes": [],
           "accessors": [], "bufferViews": [], "buffers": []}
    blob = bytearray()
    for module, spec in specs.items():
        path = REPO / "assets/export" / f"{module}.glb"
        if not path.exists():
            fail(f"{path.name} is missing: mise run assets prepare {module}")
        doc, data = read_glb(path)
        check_glb(module, spec, doc)
        views, accessors, materials = len(out["bufferViews"]), len(out["accessors"]), []
        for m in doc["materials"]:
            if m not in out["materials"]:
                out["materials"].append(m)
            materials.append(out["materials"].index(m))
        for v in doc["bufferViews"]:
            out["bufferViews"].append({**v, "buffer": 0, "byteOffset": v.get("byteOffset", 0) + len(blob)})
        for a in doc["accessors"]:
            out["accessors"].append({**a, "bufferView": a["bufferView"] + views})
        for n in sorted(doc["nodes"], key=lambda n: n["name"]):
            prim = doc["meshes"][n["mesh"]]["primitives"][0]
            name = pack_name(n["name"])
            out["scenes"][0]["nodes"].append(len(out["nodes"]))
            out["nodes"].append({"name": name, "mesh": len(out["meshes"])})
            out["meshes"].append({"name": name, "primitives": [{
                **prim, "attributes": {k: v + accessors for k, v in prim["attributes"].items()},
                "indices": prim["indices"] + accessors, "material": materials[prim["material"]]}]})
        blob += data
        blob += b"\0" * (-len(blob) % 4)
    out["buffers"] = [{"byteLength": len(blob)}]
    text = json.dumps(out, separators=(",", ":"), sort_keys=True).encode()
    text += b" " * (-len(text) % 4)
    head = struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob))
    return head + struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob)


# ------------------------------------------------------------------ manifest
def shape(kind, source, size, centre, yaw=0.0, rot_x=0.0, walkable=False):
    """size and centre in Blender axes; result in module axes (X, Y, Z) = (x, z, -y)."""
    return {"shape": kind, "source": source, "size": [r3(size[0]), r3(size[2]), r3(size[1])],
            "center": [r3(centre[0]), r3(centre[2]), r3(-centre[1])], "yawDeg": r3(yaw), "rotXDeg": r3(rot_x), "walkable": walkable}


def mound_radius(z):
    for (z0, r0), (z1, r1) in zip(MOUND_RINGS, MOUND_RINGS[1:]):
        if z <= z1:
            return r0 + (r1 - r0) * (z - z0) / (z1 - z0)
    return MOUND_RINGS[-1][1]


def shapes(module, proxy):
    kind, name = proxy["fidelity"], proxy["name"]
    size, centre = proxy["sizeStuds"], proxy["centerStuds"]
    yaw, rot_x, walk = proxy["yawDeg"], proxy["rotXDeg"], proxy["walkable"]
    if kind == "Box":
        return [shape("block", name, size, centre, yaw, rot_x, walk)]
    if yaw or rot_x:
        fail(f"{module}: turned {kind} {name} is not supported")
    if kind == "Wedge":
        return [shape("wedge", name, size, centre, walkable=walk)]
    if kind != "Hull":
        fail(f"{module}: unknown proxy {kind}")
    w, d, h = size
    if walk:
        if module != P + "mound" or h != MOUND_RINGS[-1][0]:
            fail(f"{module}: no profile for the walkable hull {name}")
        step = h / 4
        return [shape("cylinder", name, [2 * mound_radius(step * (k + 0.5))] * 2 + [step], [0, 0, step * (k + 0.5)], walkable=True) for k in range(4)]
    if w == d:
        return [shape("cylinder", name, size, centre)]
    small, half = min(w, d), abs(w - d) / 2
    ax, ay = (half, 0) if w > d else (0, half)
    ends = [shape("cylinder", name, [small, small, h], [centre[0] + s * ax, centre[1] + s * ay, centre[2]]) for s in (-1, 1)]
    middle = [2 * half, d, h] if w > d else [w, 2 * half, h]
    return ends + [shape("block", name, middle, centre)]


def build_manifest(specs, pack_id):
    meshes, modules = [], []
    for module, spec in specs.items():
        own = []
        for m in sorted(spec["modules"], key=lambda m: m["object"]):
            lo, hi = m["boundsStuds"]["min"], m["boundsStuds"]["max"]
            own.append({"name": pack_name(m["object"]), "module": module,
                        "offset": [r3((lo[0] + hi[0]) / 2), r3((lo[2] + hi[2]) / 2), r3(-(lo[1] + hi[1]) / 2)],
                        "size": [r3(hi[0] - lo[0]), r3(hi[2] - lo[2]), r3(hi[1] - lo[1])], "triangles": m["triangles"]})
        meshes += own
        modules.append({"id": module, "meshes": [m["name"] for m in own],
                        "colliders": [s for p in spec["collision"]["proxies"] for s in shapes(module, p)]})
    if len({m["name"] for m in meshes}) != len(meshes):
        fail("mesh names are not unique")
    return {"version": 1, "pack": pack_id + ".glb", "units": "studs",
            "axes": "Roblox axes; (X, Y, Z) = (x, z, -y) of the Blender module, yaw about +Y unchanged. offset = centre of the bounding box "
                    "from the module origin. The imported mesh is expected turned by 180 degrees about Y (toy orc finding): the place "
                    "tool turns the mesh about its own centre, the offsets here need no change.",
            "triangles": sum(m["triangles"] for m in meshes), "meshes": meshes, "modules": modules}


# ------------------------------------------------------------------ placement
def footprint(spec):
    lo = [min(m["boundsStuds"]["min"][a] for m in spec["modules"]) for a in range(3)]
    hi = [max(m["boundsStuds"]["max"][a] for m in spec["modules"]) for a in range(3)]
    return lo, hi


def build_layout(specs, with_city, row_x):
    """[(module id, flag, x, y, z, yaw)] in layout coordinates, plus pads and the footprint of city and row."""
    city = json.loads(CITY.read_text(encoding="utf-8")) if with_city else None
    items = [(it["id"], LOOSE if it.get("grounded") and "pad" not in it else FIXED, *it["pos"], it["yaw"] % 360)
             for it in (city["items"] if city else [])]
    unused = [i for i in specs if i not in {it[0] for it in items}]
    spans = [footprint(specs[i]) for i in unused]
    y = -(sum(hi[1] - lo[1] for lo, hi in spans) + ROW_GAP * (len(unused) - 1)) / 2
    start = y
    row = []
    for i, (lo, hi) in zip(unused, spans):
        row.append((i, ROW, r3(row_x - (lo[0] + hi[0]) / 2), r3(y - lo[1]), 0, 0))       # z comes from the ground in Studio
        y += hi[1] - lo[1] + ROW_GAP
    half = max(hi[0] - lo[0] for lo, hi in spans) / 2
    if not city:
        return row, [], [r3(row_x - half), r3(start), r3(row_x + half), r3(y - ROW_GAP)]
    if row_x + half > city["bounds"]["min"][0]:
        fail("the row of unused modules touches the city")
    lo, hi = city["bounds"]["min"], city["bounds"]["max"]
    rect = [r3(min(lo[0], row_x - half)), r3(min(lo[1], y * -1 + ROW_GAP)), r3(hi[0]), r3(max(hi[1], y - ROW_GAP))]
    return items + row, city["pads"], rect


# ------------------------------------------------------------------ compact data
def milli(v):
    n = round(v * 1000)
    if abs(v * 1000 - n) > 1e-6:
        fail(f"{v} has more than three decimals")
    return n


def encode(manifest, items, pads, rect):
    """ELF1|module ids without prefix, comma separated|stream of whole numbers.

    Number: digits of base 44, low digit first, one character each; the character index is digit + 44 when another digit follows.
    Signed values are stored as 2n (n >= 0) or -2n - 1. Lengths in 1/1000 stud, angles in 1/1000 degree.
      meshes   count, then module, suffix (0 none, 1 _Neon, 2 _Water), signed offset XYZ, size XYZ, triangles
      shapes   count, then module, kind (0 block, 1 wedge, 2 cylinder), signed centre XYZ, size XYZ, signed yaw, signed rotX, walkable
      pads     count, then signed x, signed y, radius, signed z (layout axes)
      rect     signed min x, min y, max x, max y (layout axes)
      groups   count, then module, flag (0 fixed, 1 loose on the ground, 2 row), fine (1: 1/1000, 0: whole studs), quarter (1: yaw in
               quarter turns), count, then per item signed x, y, z as differences to the item before, and yaw
    """
    ids = [m["id"] for m in manifest["modules"]]
    out = []

    def u(n):
        if n < 0:
            fail("negative number in an unsigned field")
        while n >= BASE:
            out.append(ALPHABET[n % BASE + BASE])
            n //= BASE
        out.append(ALPHABET[n])

    def s(n):
        u(2 * n if n >= 0 else -2 * n - 1)

    u(len(manifest["meshes"]))
    for m in manifest["meshes"]:
        u(ids.index(m["module"]))
        u(next(k for k in (2, 1, 0) if m["name"].endswith(SUFFIXES[k])))
        for v in m["offset"]:
            s(milli(v))
        for v in m["size"]:
            u(milli(v))
        u(m["triangles"])
    every = [(k, c) for k, m in enumerate(manifest["modules"]) for c in m["colliders"]]
    u(len(every))
    for k, c in every:
        u(k)
        u(("block", "wedge", "cylinder").index(c["shape"]))
        for v in c["center"]:
            s(milli(v))
        for v in c["size"]:
            u(milli(v))
        s(milli(c["yawDeg"]))
        s(milli(c["rotXDeg"]))
        u(int(c["walkable"]))
    u(len(pads))
    for p in pads:
        s(milli(p["pos"][0]))
        s(milli(p["pos"][1]))
        u(milli(p["radius"]))
        s(milli(p["z"]))
    for v in rect:
        s(milli(v))
    groups = {}
    for it in items:
        groups.setdefault((ids.index(it[0]), it[1]), []).append(it[2:])
    u(len(groups))
    for (module, flag), group in sorted(groups.items()):
        group.sort(key=lambda g: (g[2], g[0], g[1], g[3]))
        fine = any(v % 1 for g in group for v in g[:3])
        quarter = all(g[3] % 90 == 0 for g in group)
        for v in (module, flag, int(fine), int(quarter), len(group)):
            u(v)
        last = (0, 0, 0)
        for g in group:
            here = tuple(milli(v) if fine else int(v) for v in g[:3])
            for a, b in zip(here, last):
                s(a - b)
            u(int(g[3] // 90) if quarter else milli(g[3]))
            last = here
    return "ELF1|" + ",".join(i.removeprefix(P) for i in ids) + "|" + "".join(out)


# ------------------------------------------------------------------ Studio snippets
def checksum(text):
    h = 5381
    for b in text.encode("ascii"):
        h = (h * 33 + b) % 4294967296
    return h


def strip_tool(source):
    """No comments, no indentation. The tool must not hold long strings and starts comments only on their own line."""
    if "]==]" in source or not source.isascii():
        fail("the place tool must be ASCII without ]==]")
    source = re.sub(r"\A--\[\[.*?\]\]\n", "", source, flags=re.S)
    if "[[" in source:
        fail("the place tool must not hold long strings")
    lines = [line.strip() for line in source.split("\n")]
    return "\n".join(line for line in lines if line and not line.startswith("--")) + "\n"


HASH = "local function H(s)local h=5381 for i=1,#s do h=(h*33+s:byte(i))%4294967296 end return h end\n"
STORE = """local S=game:GetService("ServerStorage")
local F=S:FindFirstChild("ElflandPack_Data")
if not F then F=Instance.new("Folder")F.Name="ElflandPack_Data"F:SetAttribute("ElflandPack",true)F.Parent=S end
"""
INSTALL = """local M=S:FindFirstChild("ElflandPack_Tool")or Instance.new("ModuleScript")
M.Name="ElflandPack_Tool"M:SetAttribute("ElflandPack",true)M.Source=T M.Parent=S
"""


def chunk_snippet(name, k, n, part):
    return (STORE + HASH + f"local d=[==[\n{part}]==]\nassert(#d=={len(part)} and H(d)=={checksum(part)},\"checksum {name} {k}\")\n"
            f"local v=F:FindFirstChild(\"{name}_{k:02d}\")or Instance.new(\"StringValue\")\nv.Name=\"{name}_{k:02d}\"v.Value=d v.Parent=F\n"
            f"return \"stored {name} {k}/{n}\"\n")


def finish_snippet(counts, texts):
    out = STORE + HASH + "local function J(n,c,l,h)local t={}for i=1,c do t[i]=assert(F:FindFirstChild(n..string.format(\"_%02d\",i)),n..\" chunk missing: \"..i).Value end\n"
    out += "local s=table.concat(t)assert(#s==l and H(s)==h,\"checksum \"..n)return s end\n"
    for var, name in (("T", "tool"), ("D", "data")):
        out += f"local {var}=J(\"{name}\",{counts[name]},{len(texts[name])},{checksum(texts[name])})\n"
    return out + INSTALL + "for _,c in F:GetChildren()do if c.Name~=\"data\"then c:Destroy()end end\n" \
        "local v=Instance.new(\"StringValue\")v.Name=\"data\"v.Value=D v.Parent=F\nreturn \"tool and data installed\"\n"


def http_snippet(texts):
    out = "-- in builds/elfland-pack: py -I -m http.server 8931 --bind 127.0.0.1    (needs HttpEnabled already on)\n" + STORE + HASH
    out += "local function G(n,l,h)local s=game:GetService(\"HttpService\"):GetAsync(\"http://127.0.0.1:8931/\"..n,true)\nassert(#s==l and H(s)==h,\"checksum \"..n)return s end\n"
    out += f"local T=G(\"tool.luau\",{len(texts['tool'])},{checksum(texts['tool'])})\nlocal D=G(\"data.txt\",{len(texts['data'])},{checksum(texts['data'])})\n"
    return out + INSTALL + "F:ClearAllChildren()\nlocal v=Instance.new(\"StringValue\")v.Name=\"data\"v.Value=D v.Parent=F\nreturn \"tool and data installed\"\n"


def snippets(texts, limit):
    out, counts, number = {}, {}, 1
    for name in ("tool", "data"):
        room = limit - len(chunk_snippet(name, 99, 99, "")) - 20
        if room < 200:
            fail(f"--chunk {limit} is too small")
        parts = [texts[name][k:k + room] for k in range(0, len(texts[name]), room)]
        counts[name] = len(parts)
        for k, part in enumerate(parts, 1):
            out[f"{number:02d}-{name}.luau"] = chunk_snippet(name, k, len(parts), part)
            number += 1
    out[f"{number:02d}-install.luau"] = finish_snippet(counts, texts)
    out["http.luau"] = http_snippet(texts)
    for name, text in out.items():
        if len(text) > limit:
            fail(f"{name} has {len(text)} bytes, more than {limit}")
    return out


def main():
    args = sys.argv[1:]
    out, limit, data_only, which = None, 4096, False, "kit"
    while args:
        a = args.pop(0)
        if a == "--data-only":
            data_only = True
        elif a == "--pack" and args and args[0] in PACKS:
            which = args.pop(0)
        elif a == "--out" and args:
            out = Path(args.pop(0))
        elif a == "--chunk" and args:
            limit = int(args.pop(0))
        else:
            fail(f"unknown argument {a}")
    cfg = PACKS[which]
    pack_id = cfg["name"]
    out = out or REPO / "builds" / pack_id.removeprefix("env-")
    specs = load_specs(cfg["modules"])
    manifest = build_manifest(specs, pack_id)
    items, pads, rect = build_layout(specs, cfg["city"], cfg["row_x"])
    texts = {"tool": strip_tool(TOOL.read_text(encoding="utf-8")), "data": encode(manifest, items, pads, rect)}
    files = {"manifest.json": json.dumps(manifest, indent=1) + "\n", "data.txt": texts["data"], "tool.luau": texts["tool"]}
    files.update({"chunks/" + k: v for k, v in snippets(texts, limit).items()})
    pack = None if data_only else build_pack(specs, pack_id)
    (out / "chunks").mkdir(parents=True, exist_ok=True)
    for old in (out / "chunks").glob("*.luau"):
        old.unlink()
    for name, text in files.items():
        (out / name).write_bytes(text.encode("ascii"))
    if pack:
        (out / f"{pack_id}.glb").write_bytes(pack)
    print(f"{len(manifest['modules'])} modules, {len(manifest['meshes'])} meshes, {manifest['triangles']} triangles, "
          f"{sum(len(m['colliders']) for m in manifest['modules'])} collision shapes, {len(items)} placements, "
          f"{sum(1 for i in items if i[1] == ROW)} in the row of unused modules")
    print(f"pack {len(pack) if pack else 'skipped'}, data {len(texts['data'])}, tool {len(texts['tool'])}, snippets {len(files) - 3} -> {out}")


if __name__ == "__main__":
    main()
