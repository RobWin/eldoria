"""Renders of the toy orc market square kit (reads assets/source/*.blend; writes images only, never into the tracked repo).

  B="blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_market_preview.py --"
  $B --views [--only key,key] [--res 480]   front, side, rear, three-quarter per model -> assets/previews/<id>/ (git-ignored) and <out>/market-views-N.png
  $B --scene market_square [--name N] [--eye x,y,z --to x,y,z --lens 22]   the composition from a third-person eye-level camera -> <out>/N.png
  $B --side IMAGE --name N --with N2        IMAGE | <out>/N2.png side by side -> <out>/N.png (IMAGE: any picture path; the result stays outside the repo)
  Common: --out DIR (default <home>/Documents/EldoriaBackup/toyorc), --samples N, --width N

Picture only, no module and no layout data: placeholder figures (5.6 studs high), smoke-free sky, sun and the point lights at fires and lanterns.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np  # noqa: E402
import toy_orc_gate_preview as GP  # noqa: E402
import toy_orc_market_layout as LAY  # noqa: E402
from mathutils import Matrix  # noqa: E402

PV, REPO = GP.PV, LAY.REPO
RZ = GP.RZ
# point lights in the frame of each module: (x, y, z, energy)
LIGHTS = {
    "fire-plinth": [(0, 0, 5.4, 420)], "fire-plinth-tall": [(0, 0, 7.8, 420)], "lookout-horned": [(0, 0, 16.2, 260)],
    "stall-awning-red": [(5.7, -4.5, 6.2, 150)], "stall-awning-tan": [(-5.1, -4.0, 5.6, 130)], "smithy-wagon": [(-4.8, -0.3, 6.2, 300), (6.3, -4.5, 8.1, 120)],
    "forge-stall": [(0, 1.0, 3.0, 380), (0, -5.4, 9.0, 120)], "hall-front-door": [(-3, 0, 11.4, 200), (3, 0, 11.4, 200)],
    "hall-front-end-left": [(-4.4, 0, 19.0, 420)], "hall-front-end-right": [(4.4, 0, 19.0, 420)], "lantern-hook-post": [(3.1, 0, 7.6, 140)],
}
# placeholder orcs: x, y, yaw (180 = back to the camera, 0 = facing it)
FIGURES = [(0.0, -13.0, 180, False), (-16.0, 40.0, 90, False), (-29.0, 6.0, 20, False), (18.0, 14.0, -90, False), (30.0, 14.0, 90, False), (5.0, 41.0, 160, True), (13.0, 38.0, 200, False), (22.0, 40.0, -90, False)]


def assemble(sc, name, mountain):
    ps, rocks = LAY.COMPOSITIONS[name][0](), LAY.ROCKS[name]
    lib = PV.load(sorted({p.mod for p in ps}))
    tris = 0
    for p in ps:
        m = Matrix.Translation((p.x, p.y, p.z)) @ RZ(p.yaw)
        for o in PV.put(sc, lib[p.mod], m):
            tris += sum(len(f.vertices) - 2 for f in o.data.polygons)
        for lx, ly, lz, e in LIGHTS.get(p.mod, ()):
            c = m @ GP.V((lx, ly, lz))
            GP.light(sc, c, e)
    kit = PV.load_mountain(mountain, sorted({r[0] for r in rocks if r[0].startswith("ENV-")}))
    kit.update(GP.load_other(sorted({r[0] for r in rocks if r[0].startswith("env-")})))
    for k, x, y, z, yaw, q, t in rocks:
        rows = kit.get(k)
        if not rows:
            print("MISSING", k)
            continue
        PV.put(sc, GP.tinted(rows, t, k.startswith("ENV-")) if t else rows, Matrix.Translation((x, y, z)) @ RZ(yaw) @ Matrix.Scale(q, 4))
    print("SCENE", name, len(ps), "modules", len(rocks), "dressing", tris, "kit triangles")


def vec(text, d):
    return tuple(float(v) for v in text.split(",")) if text else d


def job_scene(name, out, samples, width, mountain, fname, eye, to, lens):
    sc = PV.reset(samples)
    sc.cycles.max_bounces = 4
    assemble(sc, name, mountain)
    GP.day(sc, (-0.35, 0.55, -0.95))
    GP.light(sc, (0, LAY.FRONT + 14, 9), 900, 2.0)          # the hall inside, warm, seen through the door
    GP.fill(sc, -9, 9, LAY.FRONT + 18, LAY.FRONT + 20, 0, 18, (0.30, 0.15, 0.08))
    grass = (0.45, 0.49, 0.22)
    PV.ground(sc, 700, grass, z=0.3, center=(0, 100))
    for x, y, yaw, spear in FIGURES:
        GP.orc(sc, x, y, 0.6, yaw, spear)
    GP.clouds(sc, ((-150, 380, 130, 48), (200, 380, 135, 52), (-300, 400, 150, 40)))
    PV.look(sc, eye, to, (width, round(width * 852 / 1846)), lens)
    PV.shoot(sc, out / f"{fname}.png")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(n, d):
        return argv[argv.index(n) + 1] if n in argv else d
    out = Path(opt("--out", str(Path.home() / "Documents" / "EldoriaBackup" / "toyorc")))
    if REPO in out.resolve().parents:
        raise SystemExit("--out must be outside the repository")
    out.mkdir(parents=True, exist_ok=True)
    samples, keys = int(opt("--samples", "24")), opt("--only", ",".join(LAY.modules())).replace(LAY.PREFIX, "").split(",")
    if "--views" in argv:
        PV.job_views(keys, int(opt("--res", "420")), samples, list(PV.VIEWS))
        PV.reset(1)
        for i in range(0, len(keys), 5):
            PV.grid([(REPO / "assets/previews" / f"{LAY.PREFIX}{k}" / f"{v}.png", f"{k}: {v}") for k in keys[i:i + 5] for v in PV.VIEWS], 4, out / f"market-views-{i // 5 + 1}.png", int(opt("--res", "420")), cap=24)
    if "--scene" in argv:
        n = opt("--scene", "market_square")
        eye, to = vec(opt("--eye", ""), (0.0, -23.0, 9.6)), vec(opt("--to", ""), (0.0, 40.0, 8.0))
        job_scene(n, out, samples, int(opt("--width", "1600")), opt("--mountain-blend", str(REPO / "assets/source/eldoria-robelior-rock-kit.blend")), opt("--name", f"market-{n}"), eye, to, float(opt("--lens", "20")))
    if "--side" in argv:
        PV.reset(1)
        a = PV.read(opt("--side", ""), w=1400)
        b = PV.read(out / f"{opt('--with', '')}.png", w=1400)
        h = min(a.shape[0], b.shape[0])
        PV.save(np.concatenate([a[:h], np.ones((h, 10, 3), dtype=np.float32), b[:h]], axis=1), out / f"{opt('--name', 'market-side')}.png")


if __name__ == "__main__":
    main()
