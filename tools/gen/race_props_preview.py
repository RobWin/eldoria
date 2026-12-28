"""Renders of the race props: front, side, rear, three-quarter, closed and (for openables) open, from assets/source/<id>.blend into assets/previews/<id>/ (git-ignored).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/race_props_preview.py -- --ids env-orc-prop-chest,env-orc-prop-barrel [--res 640] [--samples 32]
The open pose turns every Leaf* mesh about its origin (the hinge) by the item's open angle, in the direction that lifts it. Uses the helpers of toy_orc_landscape_preview.py.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector as V

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_preview as P  # noqa: E402

REPO = P.REPO


def render(aid, res, samples):
    sc = P.reset(samples)
    f = REPO / "assets/source" / f"{aid}.blend"
    with bpy.data.libraries.load(str(f), link=False) as (src, dst):
        dst.collections = [c for c in src.collections if c.startswith("ENV | ")]
    objs = []
    for c in dst.collections:
        for o in c.all_objects:
            if o.type == "MESH" and not o.hide_render:
                for s in o.material_slots:
                    P.patch(s.material)
                objs.append(o)
    P.sky(sc)
    placed = []
    for o in objs:
        n = bpy.data.objects.new(o.name, o.data)
        n.location = o.location
        sc.collection.objects.link(n)
        placed.append(n)
    leaves = [o for o in placed if "Leaf" in o.name]
    P.ground(sc, 400, (0.40, 0.42, 0.40))
    for state in ("closed", "open") if leaves else ("closed",):
        if state == "open":
            for o in leaves:
                best = None
                for sg in (-1, 1):
                    o.rotation_euler = (math.radians(sg * 80), 0, 0)
                    bpy.context.view_layer.update()
                    top = max((o.matrix_world @ V(c)).z for c in o.bound_box)
                    if best is None or top > best[0]:
                        best = (top, sg)
                o.rotation_euler = (math.radians(best[1] * 80), 0, 0)
        pts = P.corners(placed)
        for v, (az, el) in P.VIEWS.items():
            cam = P.camera(sc, pts, az, el, (res, res))
            P.shoot(sc, REPO / "assets/previews" / aid / f"{state}-{v}.png")
            bpy.data.objects.remove(cam)


def main():
    a = sys.argv[sys.argv.index("--") + 1:]
    ids = a[a.index("--ids") + 1].split(",")
    res = int(a[a.index("--res") + 1]) if "--res" in a else 640
    samples = int(a[a.index("--samples") + 1]) if "--samples" in a else 32
    for i in ids:
        render(i, res, samples)


main()
