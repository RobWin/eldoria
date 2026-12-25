"""Contract check of a fur blend against its flat source (Blender's bundled Python, read-only, writes only a temp GLB).

  blender --background --factory-startup --disable-autoexec --python tools/gen/creatures/fur_check.py -- SRC.blend FUR.blend

Prints one line 'FURCHECK {json}': same object names, identical vertex positions and count, faces triangulated with
the same triangle count (no thickening), exactly one UV layer FurUV inside 0..1, exactly one material, no vertex
colours, and a temporary GLB export that carries TEXCOORD_0 on every primitive and no COLOR_0. Exit 1 on any problem."""
import json
import struct
import sys
import tempfile
from pathlib import Path

import bpy


def snapshot():
    out = {}
    for o in bpy.data.objects:
        if o.type != "MESH":
            continue
        me = o.data
        out[o.name] = {"verts": [tuple(v.co) for v in me.vertices],
                       "tris": sum(len(p.vertices) - 2 for p in me.polygons), "sides": {len(p.vertices) for p in me.polygons},
                       "uv": [u.name for u in me.uv_layers], "mats": [m.name if m else None for m in me.materials],
                       "colours": list(me.color_attributes.keys()),
                       "uvmin": min((min(d.uv) for d in (me.uv_layers[0].data if me.uv_layers else [])), default=0),
                       "uvmax": max((max(d.uv) for d in (me.uv_layers[0].data if me.uv_layers else [])), default=0)}
    return out


def main():
    src, fur = sys.argv[sys.argv.index("--") + 1:][:2]
    bpy.ops.wm.open_mainfile(filepath=src)
    a = snapshot()
    bpy.ops.wm.open_mainfile(filepath=fur)
    b = snapshot()
    errs = []
    if set(a) != set(b):
        errs.append(f"object names differ: {sorted(set(a) ^ set(b))}")
    mats = set()
    for n in sorted(set(a) & set(b)):
        x, y = a[n], b[n]
        if x["verts"] != y["verts"]:
            errs.append(f"{n}: vertex positions or count changed")
        if y["sides"] != {3}:
            errs.append(f"{n}: faces are not all triangles")
        if x["tris"] != y["tris"]:
            errs.append(f"{n}: triangle count {x['tris']} -> {y['tris']}")
        if y["uv"] != ["FurUV"]:
            errs.append(f"{n}: UV layers {y['uv']}")
        if len(y["mats"]) != 1 or y["mats"][0] is None:
            errs.append(f"{n}: materials {y['mats']}")
        mats.update(y["mats"])
        if y["colours"]:
            errs.append(f"{n}: vertex colours {y['colours']}")
        if y["uvmin"] < -1e-6 or y["uvmax"] > 1 + 1e-6:
            errs.append(f"{n}: UVs outside 0..1")
    if len(mats) != 1:
        errs.append(f"materials in use: {sorted(map(str, mats))}")
    glb_prims = 0
    with tempfile.TemporaryDirectory() as td:
        path = Path(td) / "check.glb"
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_apply=False)
        data = path.read_bytes()
        n = struct.unpack("<I", data[12:16])[0]
        gltf = json.loads(data[20:20 + n].decode("utf-8"))
        for mesh in gltf["meshes"]:
            for prim in mesh["primitives"]:
                glb_prims += 1
                if "TEXCOORD_0" not in prim["attributes"]:
                    errs.append(f"GLB {mesh.get('name')}: no TEXCOORD_0")
                if "COLOR_0" in prim["attributes"]:
                    errs.append(f"GLB {mesh.get('name')}: COLOR_0 present")
    print("FURCHECK " + json.dumps({"objects": len(b), "glbPrimitives": glb_prims, "errors": errs}))
    if errs or glb_prims < len(b):
        sys.exit(1)


main()
