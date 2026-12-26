"""Blender headless: list the clips and bones of FBX/GLB files.

Run: mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
       --python tools/anim/blender_inspect.py -- OUT.json FILE [FILE ...]
Only imports animation data (glTF/FBX importers); never opens a .blend and never runs scripts from the files.
"""
import json
import os
import sys

import bpy


def args():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_file(path):
    ext = os.path.splitext(path)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    else:
        raise RuntimeError("unsupported: " + path)


def inspect(path):
    clear()
    import_file(path)
    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    out = {"file": os.path.basename(path), "armatures": [], "clips": []}
    for arm in arms:
        out["armatures"].append({
            "name": arm.name,
            "bones": [
                {"name": b.name, "parent": b.parent.name if b.parent else None,
                 "head": [round(v, 5) for v in (arm.matrix_world @ b.head_local)],
                 "tail": [round(v, 5) for v in (arm.matrix_world @ b.tail_local)]}
                for b in arm.data.bones
            ],
        })
    for act in bpy.data.actions:
        lo, hi = act.frame_range
        out["clips"].append({"name": act.name, "frameStart": lo, "frameEnd": hi,
                             "frames": int(round(hi - lo)) + 1, "fcurves": sum(1 for _ in act.fcurves) if hasattr(act, "fcurves") else None})
    out["clips"].sort(key=lambda c: c["name"])
    out["fps"] = bpy.context.scene.render.fps
    return out


def main():
    a = args()
    out_path, files = a[0], a[1:]
    result = [inspect(f) for f in files]
    with open(out_path, "w", encoding="utf8") as fh:
        json.dump(result, fh, indent=1)
    print("inspected", len(files), "files")


main()
