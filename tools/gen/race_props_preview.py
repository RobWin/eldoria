"""Renders of the race props: front, side, rear, three-quarter, closed and (for openables) open, from assets/source/<id>.blend into assets/previews/<id>/ (git-ignored).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/race_props_preview.py -- --ids env-orc-prop-chest,env-orc-prop-barrel [--res 640] [--samples 32]
The open pose follows the mode of each Leaf* (assets/specs/<id>.json wiring.leaves): lid about X, door about Z (free edge to the front), drawer slides to the front. Uses the helpers of toy_orc_landscape_preview.py.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector as V

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_preview as P  # noqa: E402

REPO = P.REPO
STUD = P.STUD


def open_leaf(o, row):
    """Open one Leaf* object about its origin (the hinge), by its mode: a lid lifts its front edge (-Y), a door swings its free edge to the front,
    a drawer slides towards the front (-Y). The sign is chosen by the result (what moves furthest to the front / up), not typed."""
    if row["mode"] == "drawer":
        o.location.y -= abs(row["slide"]) * STUD
        return
    ang = math.radians(row["openAngle"])
    best = None
    for sg in (-1, 1):
        o.rotation_euler = (sg * ang, 0, 0) if row["mode"] == "lid" else (0, 0, sg * ang)
        bpy.context.view_layer.update()
        zs = [(o.matrix_world @ V(c)) for c in o.bound_box]
        score = max(c.z for c in zs) if row["mode"] == "lid" else -min(c.y for c in zs)
        if best is None or score > best[0]:
            best = (score, sg)
    o.rotation_euler = (best[1] * ang, 0, 0) if row["mode"] == "lid" else (0, 0, best[1] * ang)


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
    wiring = json.loads((REPO / "assets/specs" / f"{aid}.json").read_text(encoding="utf-8")).get("wiring", {}).get("leaves", [])
    P.ground(sc, 400, (0.40, 0.42, 0.40))
    for state in ("closed", "open") if leaves else ("closed",):
        if state == "open":
            for o in leaves:
                open_leaf(o, next(r for r in wiring if r["mesh"] in o.name))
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
