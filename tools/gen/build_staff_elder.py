"""Elder moon staff (mage weapon): one 6.0-stud upright staff, Blender-headless, own design.

Design: a twisting elderwood shaft with a vine spiralling up it, a leather-wrapped grip with brass bands,
a brass ferrule, and a crown of four curved elder tines that cradle a faceted moonstone crystal (Neon). A small
cord charm hangs under the collar. Not a copy of the Toolbox "Arcane_amethyst_staff" (amethyst/purple, other
silhouette); no external asset is read, wired or uploaded.

Run (Blender's bundled Python only; never overwrites an existing .blend):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_staff_elder.py -- assets/source --previews assets/previews --fbx assets/export

Build frame (previews, QA, the saved .blend): Z up, head at +Z, ROOT = hand grip at the origin, butt at -0.62 m,
crown tip at +1.06 m, total 1.68 m = 6.0 studs. For the Roblox handoff FBX (export only, after the .blend is
saved) the meshes are turned: Rx(-90) puts the head on Blender +Y, then Rz(pi); the raw FBX is then (x, z, -y)
of that copy with the head on raw +Z (asserted), i.e. the same recipe as the sibling spear generator. The final
part-local axis in Roblox (-Z working end) is a prediction until a test-place import (not done).
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

ASSET_ID = "eldoria-weapon-staff-elder-v1"
NAME = "Elder moon staff v1"
BUTT, TOP, TOTAL_STUDS = -0.62, 1.06, 6.0


def build(lib):
    a = C.begin_asset(lib, ASSET_ID, NAME, kind="WEAPON", origin="grip", max_tris=3000,
                      props={"roblox_import": "FBX; Mesh Scale Unit Meter; ROOT = hand grip; working end (crystal) at -Z."})
    wood = C.material("Elder | wood", "#8A6240", 0.85)
    wood_dark = C.material("Elder | wood dark", "#4C3220", 0.9)
    brass = C.material("Elder | brass", "#C9A043", 0.45, 0.6)
    leather = C.material("Elder | leather", "#3F5A55", 0.9)
    moon = C.material("Elder | moonstone", "#CFEAFF", 0.3, neon=True)

    # shaft: gentle S-bend, slightly thicker toward the head
    pts = []
    n = 16
    for i in range(n + 1):
        z = -0.55 + (0.80 - -0.55) * i / n
        pts.append((0.008 * math.sin(z * 5.0), 0.006 * math.cos(z * 4.0 + 1.0), z))
    rad = [0.019 + 0.005 * (i / n) for i in range(n + 1)]
    C.tube(a, "shaft", pts, rad, wood, sides=8)

    # twining vine (helix) around the upper shaft
    helix = []
    for i in range(41):
        t = i / 40
        z = 0.14 + t * 0.58
        ang = t * 2 * math.pi * 3.0
        r = 0.0245 + 0.003 * t
        c = pts[min(n, int((z + 0.55) / 1.35 * n))]
        helix.append((c[0] + r * math.cos(ang), c[1] + r * math.sin(ang), z))
    C.tube(a, "vine", helix, [0.0055] * 40 + [0.0], wood_dark, sides=5)

    # leather grip wrap with ridges, brass bands
    prof = [(0.0, -0.15), (0.027, -0.15)]
    z = -0.15
    for i in range(10):
        prof += [(0.0305, z + 0.013), (0.0265, z + 0.026)]
        z += 0.026
    prof += [(0.027, 0.11), (0.0, 0.11)]
    C.lathe(a, "grip wrap", prof, leather, sides=10)
    C.cylinder(a, "band low", 0.0335, 0.016, brass, loc=(0, 0, -0.158), sides=10, bevel=0.003)
    C.cylinder(a, "band high", 0.0335, 0.016, brass, loc=(0, 0, 0.118), sides=10, bevel=0.003)

    # brass ferrule at the butt
    C.lathe(a, "ferrule", [(0.0, BUTT), (0.014, BUTT), (0.027, -0.585), (0.031, -0.55), (0.034, -0.50),
                           (0.026, -0.46), (0.0, -0.46)], brass, sides=10)

    # knots in the shaft
    for kz, kr in ((0.30, 0.031), (0.50, 0.033)):
        C.lathe(a, f"knot {kz}", [(0.0, kz - 0.03), (kr * 0.7, kz - 0.022), (kr, kz), (kr * 0.7, kz + 0.022),
                                  (0.0, kz + 0.03)], wood_dark, sides=8)

    # collar under the head
    C.lathe(a, "collar", [(0.0, 0.70), (0.027, 0.70), (0.036, 0.725), (0.040, 0.765), (0.030, 0.80),
                          (0.0, 0.80)], brass, sides=10)

    # crown: four curved tines that cradle the crystal
    for k in range(4):
        ang = math.radians(45 + 90 * k)
        ca, sa = math.cos(ang), math.sin(ang)
        profile = [(0.018, 0.79), (0.046, 0.835), (0.067, 0.905), (0.064, 0.975), (0.040, 1.030), (0.016, TOP)]
        path = [(r * ca, r * sa, zz) for r, zz in profile]
        C.tube(a, f"tine {k}", path, [0.014, 0.0135, 0.0115, 0.0095, 0.0065, 0.0], wood, sides=6)

    # brass cup + ring hold the crystal; ring touches the tines
    C.lathe(a, "cup", [(0.0, 0.835), (0.016, 0.835), (0.034, 0.858), (0.030, 0.872), (0.0, 0.872)], brass, sides=10)
    C.torus(a, "ring", 0.0615, 0.0065, brass, loc=(0, 0, 0.915), seg=16, rseg=6)
    C.gem(a, "moonstone", 0.050, 0.085, 0.085, moon, loc=(0, 0, 0.93), sides=8)

    # cord charm
    cord = [(0.022, 0.0, 0.70), (0.040, 0.0, 0.685), (0.050, 0.0, 0.655), (0.050, 0.0, 0.625)]
    C.tube(a, "cord", cord, 0.0035, wood_dark, sides=5)
    C.gem(a, "charm", 0.014, 0.025, 0.025, moon, loc=(0.050, 0.0, 0.600), sides=6)
    return a


def run(lib):
    a = build(lib)
    stats = C.finish_asset(a, join="material")
    return stats


def handoff_fbx(coll, outdir):
    """Turn the meshes (export copy only: caller must not save afterwards), assert head on raw +Z, export FBX."""
    m = Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Rotation(-math.pi / 2, 4, "X")
    for o in coll.objects:
        if o.type == "MESH":
            o.data.transform(m)
            o.data.update()
    zs = [(-(v.co.y)) for o in coll.objects if o.type == "MESH" for v in o.data.vertices]  # raw z = -y
    lo, hi = min(zs), max(zs)
    assert hi > abs(lo) and abs(hi - TOP) < 1e-3, (lo, hi)  # head on raw +Z
    return C.export_fbx(coll, outdir), (lo, hi)


def contact_sheet(dirpath):
    names = ["front", "side", "rear", "three-quarter"]
    crops = []
    for nme in names:
        img = bpy.data.images.load(str(dirpath / f"{nme}.png"))
        w, h = img.size
        px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
        bg = px[2, 2, :3]
        mask = (np.abs(px[:, :, :3] - bg).sum(axis=2) > 0.02)
        ys, xs = np.where(mask)
        x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
        pad = 30
        x0, x1 = max(0, x0 - pad), min(w, x1 + pad)
        y0, y1 = max(0, y0 - 12), min(h, y1 + 12)
        crops.append(px[y0:y1, x0:x1])
        bpy.data.images.remove(img)
    hmax = max(c.shape[0] for c in crops)
    cols = []
    for c in crops:
        padded = np.empty((hmax, c.shape[1], 4), dtype=np.float32)
        padded[:] = c[2, 2]
        padded[:c.shape[0]] = c
        cols.append(padded)
    sheet = np.hstack(cols)
    out = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0])
    out.pixels = sheet.ravel().tolist()
    out.filepath_raw = str(dirpath / "contact-sheet.png")
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(out)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("outdir")
    ap.add_argument("--previews")
    ap.add_argument("--fbx")
    args = ap.parse_args(argv)
    target = Path(args.outdir).resolve() / f"{ASSET_ID}.blend"
    if target.exists():
        raise SystemExit(f"refusing to overwrite {target}")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = C.new_library()
    stats = run(lib)
    print("QA", json.dumps(stats, default=str, indent=1))
    if not stats.get("ok", False):
        raise SystemExit("QA failed")
    C.save_blend(target)
    coll = lib.children[0]
    if args.previews:
        d = Path(args.previews).resolve() / ASSET_ID
        C.render_views(coll, d, size=1400, scale_ref=False)
        contact_sheet(d)
    if args.fbx:
        path, z = handoff_fbx(coll, args.fbx)
        print("FBX", path, "raw z range", z)


main()
