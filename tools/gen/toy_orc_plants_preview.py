"""Renders of the toy orc plant kit; the render code is toy_orc_landscape_preview.py. Writes images only, never into the tracked repo.

  B="blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_plants_preview.py --"
  $B --views [--only key,key] [--res 520]     front, side, rear, three-quarter per id -> assets/previews/<id>/ (git-ignored)
  $B --contact [--only key,key]               all four views, four ids per sheet -> <out>/plants-views-N.png
  $B --scene [--shots yard,vines,gate]        composed yard -> <out>/plants-scene-*.png
  $B --compose                                hedge run and closed ring -> <out>/plants-compose-*.png
  Common: --out DIR (default <home>/Documents/EldoriaBackup/toyorc), --samples N, --width N
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_preview as PV  # noqa: E402
import toy_orc_plants_layout as LAY  # noqa: E402

SHOTS = {"yard": ((-6, -112, 40), (0, -6, 4), 34), "vines": ((-20, -15, 10), (-54, 1, 7), 24), "gate": ((13, -30, 8), (-2, 30, 8), 26), "right": ((-4, -52, 15), (40, -4, 6), 28)}


_patch = PV.patch


def matt(m, *a, **kw):
    """Neon surfaces do not mirror the sun in Roblox."""
    _patch(m, *a, **kw)
    if m is not None and m.name.split(".")[0].endswith("_Neon"):
        next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Specular IOR Level"].default_value = 0.0


PV.patch = matt


def place(sc, ps):
    rows = PV.load(sorted({p.mod for p in ps}))
    return [o for p in ps for o in PV.put(sc, rows[p.mod], PV.Matrix.Translation((p.x, p.y, p.z)) @ PV.Matrix.Rotation(PV.math.radians(p.yaw), 4, "Z"))]


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(n, d):
        return argv[argv.index(n) + 1] if n in argv else d
    out = Path(opt("--out", str(Path.home() / "Documents" / "EldoriaBackup" / "toyorc")))
    if PV.REPO in out.resolve().parents:
        raise SystemExit("--out must be outside the repository")
    keys = opt("--only", ",".join(LAY.modules())).split(",")
    samples, width = int(opt("--samples", "20")), int(opt("--width", "1600"))
    if "--views" in argv:
        PV.job_views(keys, int(opt("--res", "520")), samples, list(PV.VIEWS))
    if "--contact" in argv:
        for i in range(0, len(keys), 4):
            PV.reset(1)
            PV.FONT.clear()
            cells = [(PV.REPO / "assets/previews" / f"{LAY.PREFIX}{k}" / f"{v}.png", f"{k}: {v}") for k in keys[i:i + 4] for v in PV.VIEWS]
            PV.grid(cells, 4, out / f"{opt('--name', 'plants-views')}-{i // 4 + 1}.png", int(opt("--cell", "420")), cap=22)
    if "--scene" in argv:
        sc = PV.reset(samples)
        place(sc, LAY.scene())
        PV.sky(sc, sun=3.2, warm=(1.0, 0.86, 0.70))
        PV.ground(sc, 600, (0.36, 0.33, 0.31))
        for s in opt("--shots", ",".join(SHOTS)).split(","):
            PV.look(sc, *SHOTS[s][:2], (width, round(width * 0.5625)), SHOTS[s][2])
            PV.shoot(sc, out / f"plants-scene-{s}.png")
    if "--compose" in argv:
        for s, az, el, k in (("hedge_run", -18, 14, 0.36), ("hedge_ring", -30, 34, 0.62)):
            sc = PV.reset(samples)
            obs = place(sc, LAY.COMPOSITIONS[s][0]())
            PV.sky(sc)
            PV.ground(sc, 600, (0.40, 0.42, 0.40))
            PV.camera(sc, PV.corners(obs), az, el, (width, round(width * k)), fill=0.94)
            PV.shoot(sc, out / f"plants-compose-{s}.png")


if __name__ == "__main__":
    main()
