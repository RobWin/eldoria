"""Previews of the mark kit (images only): one warden, or the pair either side of a river pass. Terrain, river and sky are stand-ins.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/mark_preview.py -- spear|shield|pair|PARTIAL [shot ...]

Output: assets/previews/mark-kit-assembled/ (not in Git).
"""
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402

OUT = IM.REPO / "assets/previews/mark-kit-assembled"
SPEAR = ["warden-spear-robe", "warden-spear-body", "warden-spear-head", "warden-spear-spear", "warden-spear-lantern"]
SHIELD = ["warden-shield-robe", "warden-shield-body", "warden-shield-head", "warden-shield-shield"]


def at(x, y, z=0.0, yaw=0.0, mirror=False):
    m = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(yaw), 4, "Z")
    return m @ Matrix.Diagonal((-1, 1, 1, 1)) if mirror else m


def put(key, *mats):
    IM.instance(f"env-markkit-{key}", mats)


def plane(name, x0, x1, y0, y1, z, colour):
    me = bpy.data.meshes.new(name)
    me.from_pydata([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], [], [(0, 1, 2, 3)])
    me.materials.append(IM.L.C.material(name, colour, 0.95))
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)


def scene(w=1500, h=1000):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    IM.cycles(s, w, h, 64)
    IM.sky(s, sun_dir=(-0.45, -0.75, 0.55), sun=3.2, strength=1.1)
    return s


def run(what, shots):
    s = scene()
    shots = shots or []
    if what == "pair":
        # cliffs at y = 0 (face), wardens stand on plinths in front of the niches at x = +-330; river between
        plane("ground", -1400, 1400, -900, 0, 0.0, "#4a4638")
        plane("river", -190, 190, -900, 0, -3.0, "#35566b")
        plane("hill", -1400, 1400, 0, 700, 0.0, "#4a4638")
        for sx, parts, plinth in ((-1, SPEAR, "plinth-a"), (1, SHIELD, "plinth-b")):
            x = sx * 330.0
            yaw = -sx * 12.0
            put("cliff-niche", at(x, 60.0, 0.0, 0.0))
            put(plinth, at(x, 0.0, 0.0, yaw))
            for p in parts:
                put(p, at(x, 0.0, 0.0, yaw))
        views = {
            "front": ((0, -980, 330), (0, 0, 240), 28),
            "pass-left": ((-80, -700, 180), (-330, 0, 220), 35),
            "pass-right": ((80, -700, 180), (330, 0, 220), 35),
            "river-low": ((0, -520, 30), (0, 0, 260), 24),
            "side": ((1100, -300, 190), (0, 0, 220), 40),
        }
    else:
        parts = SPEAR if what == "spear" else SHIELD if what == "shield" else [what]
        if what in ("spear", "shield"):
            put("plinth-a" if what == "spear" else "plinth-b", at(0, 0))
        for p in parts:
            put(p, at(0, 0))
        pts = [o.matrix_world @ Vector(c) for o in s.objects if o.type == "MESH" for c in o.bound_box]
        lo = Vector([min(p[i] for p in pts) for i in range(3)])
        hi = Vector([max(p[i] for p in pts) for i in range(3)])
        plane("ground", lo.x - 400, hi.x + 400, lo.y - 400, hi.y + 400, 0.0, "#4a4638")
        c, r = (lo + hi) / 2, (hi - lo).length
        head = Vector((0, -2, 313))
        views = {
            "front": (c + Vector((0, -1, 0.05)).normalized() * r * 1.55, c, 50),
            "three-quarter": (c + Vector((0.8, -1, 0.3)).normalized() * r * 1.5, c, 50),
            "side": (c + Vector((1, 0, 0.05)).normalized() * r * 1.55, c, 50),
            "back": (c + Vector((-0.5, 1, 0.2)).normalized() * r * 1.55, c, 50),
            "head": (head + Vector((0.45, -1, 0.1)).normalized() * 190, head, 50),
            "head-front": (head + Vector((0, -1, 0.0)).normalized() * 190, head, 50),
            "torso": (Vector((60, -330, 250)), Vector((0, 0, 220)), 50),
            "robe": (Vector((150, -330, 110)), Vector((0, 0, 100)), 50),
        }
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (eye, tgt, lens) in views.items():
        if shots and name not in shots:
            continue
        IM.shoot(s, OUT / f"{what}-{name}.png", Vector(eye), Vector(tgt), lens)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    run(argv[0], argv[1:])
