"""Renders of the Crown watchtower (reads assets/source/env-crown-watchtower-*.blend, writes only images).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_tower_preview.py -- \
      [--views crop,front,side,rear,threequarter,top,lookout] [--out DIR] [--samples 32] [--res 1284x964] [--open-door] [--flat]

Same lighting, colour wiring and helpers as crown_kit_preview.py. `top` is a cutaway: everything above z = 12 is cut away from copies of the shell
and the door is open (outward); `lookout` looks down on the platform without the roof.
"""
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_kit_preview as KP  # noqa: E402
import crown_tower_layout as LY  # noqa: E402
import town_kit_preview as P  # noqa: E402

REPO = P.REPO
IDS = [LY.PREFIX + k for k in ("shell", "top", "yard", "door")]
OUT = REPO / "assets/previews/crown-watchtower-assembly"
VIEWS = {
    "crop": dict(az=30, el=3, dist=92, target=(-2, -2, 28), lens=36),
    "front": dict(az=0, el=5, dist=112, target=(0, 0, 27), lens=34),
    "side": dict(az=90, el=5, dist=112, target=(0, 0, 27), lens=34),
    "rear": dict(az=180, el=5, dist=112, target=(0, 0, 27), lens=34),
    "threequarter": dict(az=-38, el=13, dist=118, target=(0, 0, 26), lens=32),
    "top": dict(az=0, el=89, dist=95, target=(0, -4, 5), lens=42),
    "lookout": dict(az=-30, el=38, dist=70, target=(0, 0, 36), lens=36),
    "door": dict(az=-18, el=4, dist=60, target=(0, -8, 11), lens=60),
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(name, default):
        return argv[argv.index(name) + 1] if name in argv else default
    if "--compare" in argv:
        i = argv.index("--compare")
        KP.compare(argv[i + 1], argv[i + 2], argv[i + 3])
        return
    out = Path(opt("--out", str(OUT)))
    out.mkdir(parents=True, exist_ok=True)
    res = tuple(int(v) for v in opt("--res", "1284x964").split("x"))
    sc = P.setup()
    cols = P.load(IDS)
    KP.patch_colour_materials(cols, "--debug-back" in argv, "--flat" in argv)
    views = opt("--views", "crop,front,side,rear,threequarter,top").split(",")
    d = LY.DOOR
    door_m = P.Tr(d["hinge_x"], d["mount_y"], LY.FLOOR)
    if "--open-door" in argv or views == ["top"]:
        door_m = door_m @ P.Rz(-d["angle"])
    rng = random.Random(4)
    P.plane(190, -0.02, KP.cobble_material())
    P.plane(1400, -0.05, P.flat("grass", (0.2, 0.36, 0.08, 1), 1.0))
    KP.sky_world(sc)
    normal = [v for v in views if v not in ("top", "lookout")]
    objs = []
    if normal:
        for i in IDS[:3]:
            objs.append(P.instance(cols, i, Matrix.Identity(4)))
        objs.append(P.instance(cols, IDS[3], door_m))
        trees = [(x, y, h * 0.6, KP.tree(x, y, h * 0.6, rng)) for x, y, h in ((-60, 22, 84), (62, 26, 90), (-30, 70, 80), (30, 78, 84), (-105, -10, 70), (105, 0, 80),
                                                                              (-80, -60, 80), (80, -70, 80), (0, -175, 70), (-120, 50, 80), (120, 50, 80))]
        P.figure((14.0, -22.0, 0.0), 10, 1.0)
        for v in normal:
            cfg = VIEWS[v]
            a, b, lens = KP.view_cam(cfg["az"], cfg["el"], cfg["dist"], cfg["target"], cfg["lens"])
            for x, y, h, objs_ in trees:
                for o in objs_:
                    o.hide_render = KP.blocks_view(a, b, x, y, h)
            P.shoot(sc, v, a, b, lens, res, out / f"tower-{v}.png", int(opt("--samples", "32")))
    if "lookout" in views:
        for o in objs:
            bpy.data.objects.remove(o)
        objs = []
        for i in (IDS[0], IDS[2]):
            objs.append(P.instance(cols, i, Matrix.Identity(4)))
        objs.append(P.instance(cols, IDS[3], door_m))
        # the top module without its roof: instances cannot be filtered, so link copies of the non-roof meshes
        for o in cols[IDS[1]].objects:
            if o.type == "MESH" and not any(k in o.name for k in ("tiles", "roof-trim", "finial")):
                n = bpy.data.objects.new(o.name + ".nr", o.data)
                n.matrix_world = o.matrix_world
                sc.collection.objects.link(n)
        P.figure((-6.0, 5.0, LY.DECK_TOP), 200, 1.0)
        cfg = VIEWS["lookout"]
        a, b, lens = KP.view_cam(cfg["az"], cfg["el"], cfg["dist"], cfg["target"], cfg["lens"])
        P.shoot(sc, "lookout", a, b, lens, res, out / "tower-lookout.png", int(opt("--samples", "32")))
    if "top" in views:
        for o in objs:
            bpy.data.objects.remove(o)
        for o in [o for o in bpy.data.objects if o.name.endswith(".nr")]:
            bpy.data.objects.remove(o)
        KP.cut_copy(cols, IDS[0], 12.0)
        P.instance(cols, IDS[2], Matrix.Identity(4))
        P.instance(cols, IDS[3], door_m)
        P.figure((0.0, -4.0, LY.FLOOR), 0, 1.0)
        cfg = VIEWS["top"]
        a, b, lens = KP.view_cam(cfg["az"], cfg["el"], cfg["dist"], cfg["target"], cfg["lens"])
        P.shoot(sc, "top", a, b, lens, res, out / "tower-top.png", int(opt("--samples", "32")))


if __name__ == "__main__":
    main()
