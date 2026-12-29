"""Renders of the toy orc great hall interior kit (reads assets/source/*.blend; writes images only, never into the tracked repo).

  B="blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_hall_preview.py --"
  $B --views [--only key,key] [--res 420]    front, side, rear, three-quarter per model -> assets/previews/<id>/ (git-ignored) and <out>/hall-views-N.png
  $B --scene hall --shot reference|hearth|table|overview [--name N]   the composed hall from third-person eye level inside, warm light -> <out>/N.png
  $B --side IMAGE --name N --with N2         IMAGE | <out>/N2.png side by side (IMAGE is a private picture path; the result stays outside the repo)
  Common: --out DIR (default <home>/Documents/EldoriaBackup/toyorc), --samples N, --width N

Picture only, no module and no layout data: an orc-height placeholder figure (5.6 studs), a stand-in roof plane, the green yard seen through the entrance and the point lights.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy  # noqa: E402
import numpy as np  # noqa: E402
import toy_orc_gate_preview as GP  # noqa: E402
import toy_orc_hall_layout as LAY  # noqa: E402
import toy_orc_landscape_preview as PV  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

V, REPO = Vector, LAY.REPO
RZ = GP.RZ
# lantern, fire and candle positions in module coordinates (picture lights only)
LIGHTS = {
    "hall-in-panel-shields": [((0, -8.6, 16.5), 260)], "hall-in-corner": [((-7, -7, 18.2), 260)], "hall-in-post-beam": [((0, -5.2, 19.0), 260)],
    "hall-in-door-frame": [((-11.9, -8.6, 17.4), 300), ((11.9, -8.6, 17.4), 300)], "hall-in-hearth-forge": [((0, -3.0, 5.0), 900), ((0, -4.0, 9.5), 300)],
    "hall-in-table-feast": [((-4.5, 0, 6.6), 40), ((4.5, 0, 6.6), 40)],
}


def assemble(sc, shot):
    ps = LAY.hall_inside()
    lib = PV.load(sorted({p.mod for p in ps}))
    for p in ps:
        m = Matrix.Translation((p.x, p.y, p.z)) @ RZ(p.yaw)
        PV.put(sc, lib[p.mod], m)
        for c, e in LIGHTS.get(p.mod, ()):
            GP.light(sc, m @ V(c), e * 4.0, 0.8)
    for x in (-24, 0, 24):                                     # soft warm fill from the roof beams, picture only
        for y in (-24, 0, 24):
            GP.light(sc, (x, y, 21.0 + LAY.RAISE), 2600, 3.0)
    if shot != "overview":                                     # stand-in roof, picture only
        GP.fill(sc, -46, 46, -46, 46, 24.6 + LAY.RAISE, 26.0 + LAY.RAISE, (0.20, 0.12, 0.08))


def job_scene(out, shot, samples, width, fname):
    sc = PV.reset(samples)
    sc.cycles.max_bounces = 6
    PV.sky(sc, top=(0.30, 0.55, 0.95), low=(0.62, 0.78, 0.95), amb=0.10, sun=0.0, warm=(1.0, 0.9, 0.8))
    for o in [o for o in sc.collection.objects if o.type == "LIGHT" and o.data.type == "SUN"]:
        bpy.data.objects.remove(o)
    assemble(sc, shot)
    PV.ground(sc, 600, (0.42, 0.50, 0.25), z=0.3, center=(0, -300))
    sun = bpy.data.lights.new("yard", "SUN")                  # daylight that only reaches the interior through the entrance
    sun.energy, sun.color = 3.0, (1.0, 0.92, 0.8)
    so = bpy.data.objects.new("yard", sun)
    so.rotation_euler = V((0.35, 0.55, -0.7)).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(so)
    GP.orc(sc, -3.0, -4.0, 0.6 + LAY.RAISE, 180)
    GP.orc(sc, 12.0, -14.0, 0.6 + LAY.RAISE, 250)
    res = (width, round(width * 9 / 16))
    eyes = {"reference": ((-4, 31, 9.0), (4, -40, 7.0), 20), "hearth": ((-14, -8, 9.0), (36, 2, 8.0), 20), "table": ((12, 20, 10.0), (-34, 2, 5.0), 22), "overview": ((-20, 88, 78), (6, -6, 4), 30)}
    eye, to, lens = eyes[shot]
    eye, to = (eye[0], eye[1], eye[2] + LAY.RAISE), (to[0], to[1], to[2] + LAY.RAISE)
    PV.look(sc, eye, to, res, lens)
    PV.shoot(sc, out / f"{fname}.png")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(n, d):
        return argv[argv.index(n) + 1] if n in argv else d
    out = Path(opt("--out", str(Path.home() / "Documents" / "EldoriaBackup" / "toyorc")))
    if REPO in out.resolve().parents:
        raise SystemExit("--out must be outside the repository")
    out.mkdir(parents=True, exist_ok=True)
    samples, keys = int(opt("--samples", "32")), opt("--only", ",".join(LAY.modules())).replace(LAY.PREFIX, "").split(",")
    if "--views" in argv:
        PV.job_views(keys, int(opt("--res", "420")), samples, list(PV.VIEWS))
        PV.reset(1)
        for i in range(0, len(keys), 4):
            PV.grid([(REPO / "assets/previews" / f"{LAY.PREFIX}{k}" / f"{v}.png", f"{k}: {v}") for k in keys[i:i + 4] for v in PV.VIEWS], 4, out / f"hall-views-{i // 4 + 1}.png", int(opt("--res", "420")), cap=24)
    if "--scene" in argv:
        shot = opt("--shot", "reference")
        job_scene(out, shot, samples, int(opt("--width", "1800")), opt("--name", f"hall-{shot}"))
    if "--side" in argv:
        PV.reset(1)
        a = PV.read(opt("--side", ""), w=1400)
        b = PV.read(out / f"{opt('--with', '')}.png", w=1400)
        h = min(a.shape[0], b.shape[0])
        PV.save(np.concatenate([a[:h], np.ones((h, 10, 3), dtype=np.float32), b[:h]], axis=1), out / f"{opt('--name', 'hall-side')}.png")


if __name__ == "__main__":
    main()
