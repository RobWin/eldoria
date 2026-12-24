"""Build vegetation assets: blender --background --factory-startup --disable-autoexec --python tools/gen/veg_build.py -- [--only id,id] [--group trees|shrubs|flowers|ground] [--replace]"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import veg_lib as VL  # noqa: E402
import veg_meta as M  # noqa: E402


def registry():
    R = {}
    import veg_trees
    R.update(veg_trees.registry())
    for mod in ("veg_shrubs", "veg_ground", "veg_realm", "veg_war", "veg_bldg"):
        try:
            m = __import__(mod)
        except ModuleNotFoundError:
            continue
        R.update(m.registry())
    return R


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = None
    group = None
    for i, a in enumerate(argv):
        if a == "--only":
            only = set(argv[i + 1].split(","))
        if a == "--group":
            group = argv[i + 1]
    R = registry()
    ids = [i for i in R if (only is None or i in only) and (group is None or M.group_of(i) == group)]
    failed = []
    for id_ in ids:
        spec = R[id_]
        try:
            b = VL.build_asset(spec)
            meta = M.META[id_]
            VL.finalize(b, {"description": meta["description"], "max_triangles": spec["max_tris"], "pivot": meta["pivot"],
                            "realm": meta["realm"], "vegetation": M.vegetation_block(id_), "generator": "tools/gen/veg_build.py (veg_trees/veg_shrubs/veg_ground/veg_realm.py)",
                            "notes": meta.get("notes", ""), "allow_wide": spec.get("allow_wide", False), "cells": meta.get("cells", []),
                            "collision_note": meta.get("collision_note", "trunk-only hull proxy (Hull fidelity); leaves, branches and crowns never collide (CanCollide false)")
                            if spec.get("collide") else None} | ({} if spec.get("collide") else {"collision_note": "no collision: foliage, flowers and ground cover never collide (CanCollide false)"}))
        except SystemExit as e:
            print("FAILED", id_, e)
            failed.append(id_)
    for r in VL.ANCHOR_REPORT:
        if r[1]:
            print("ANCHOR", *r)
    print("DONE", len(ids) - len(failed), "ok", "FAILED:", failed)
    if failed:
        sys.exit(1)


main()
