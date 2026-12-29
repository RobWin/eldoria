"""Coloured renders of the Crown house kit (reads assets/source/env-crownhouse-*.blend, writes only images): the four houses from their placements, the modules.

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_house_preview.py -- \
      [--views houses,rear,side,hut,barn_small,inside,modules] [--out DIR] [--samples 24] [--res 1400x800] [--open-door]
"""
import sys
from pathlib import Path

import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_house_layout as LY  # noqa: E402
import crown_kit_preview as KP  # noqa: E402
import town_kit_preview as P  # noqa: E402

OUT = P.REPO / "assets/previews/crownhouse-assembly"
AT = {"barn_small": -72.0, "hut": -34.0, "smithy": 0.0, "barn": 42.0}
VIEWS = {
    "houses": dict(az=18, el=14, dist=180, target=(-13, 0, 9), lens=38), "front": dict(az=0, el=5, dist=190, target=(-13, 0, 9), lens=38),
    "rear": dict(az=200, el=14, dist=180, target=(-13, 0, 9), lens=38), "side": dict(az=90, el=5, dist=60, target=(58, 0, 10), lens=36),
    "hut": dict(az=-32, el=10, dist=48, target=(-34, 0, 10), lens=36), "smithy": dict(az=38, el=9, dist=52, target=(0, 0, 9), lens=34),
    "barn_small": dict(az=-32, el=10, dist=56, target=(-72, 0, 10), lens=36),
    "inside": dict(az=0, el=52, dist=125, target=(-13, 0, 0), lens=30), "modules": dict(az=-20, el=18, dist=120, target=(0, 0, 6), lens=38),
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(name, default):
        return argv[argv.index(name) + 1] if name in argv else default
    out = Path(opt("--out", str(OUT)))
    out.mkdir(parents=True, exist_ok=True)
    res = tuple(int(v) for v in opt("--res", "1400x800").split("x"))
    sc = P.setup()
    cols = P.load([LY.PREFIX + n for n in LY.NAMES])
    KP.patch_colour_materials(cols)
    P.plane(1400, -0.05, P.flat("grass", (0.2, 0.36, 0.08, 1), 1.0))
    KP.sky_world(sc)
    if "--open-door" in argv:
        for o in cols[LY.PREFIX + "wall-door"].objects:
            if o.name.split(".")[0].endswith("Leaf1"):
                o.matrix_world = o.matrix_world @ P.Rz(-LY.DOOR["angle"])
    houses, roofs, mods = [], [], []
    for name, x in AT.items():
        for p in LY.HOUSES[name]["make"]()["placements"]:
            e = P.instance(cols, LY.PREFIX + p.mod, P.Tr(x + p.x, p.y, p.z) @ P.Rz(p.yaw))
            (roofs if p.mod in ("roof-bay", "gable-end") else houses).append(e)
    x = -62.0
    for n in LY.NAMES:
        w = 20.0 if n in ("wall-door", "gable-end", "roof-bay") else 10.0
        mods.append(P.instance(cols, LY.PREFIX + n, P.Tr(x + w / 2, 0, 1.0 if n in ("roof-bay", "gable-end") else 0) @ Matrix.Identity(4)))
        x += w
    P.figure((-34.0, -13.0, 0.0), 10, 1.0)
    for v in opt("--views", "houses,rear,hut,smithy,inside,modules").split(","):
        for e in houses:
            e.hide_render = v == "modules"
        for e in roofs:
            e.hide_render = v in ("modules", "inside")
        for e in mods:
            e.hide_render = v != "modules"
        c = VIEWS[v]
        a, b, lens = KP.view_cam(c["az"], c["el"], c["dist"], c["target"], c["lens"])
        P.shoot(sc, v, a, b, lens, res, out / f"{v}.png", int(opt("--samples", "24")))


if __name__ == "__main__":
    main()
