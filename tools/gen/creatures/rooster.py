"""Farm rooster (Eldoria villages): 10 rigid mesh parts, RigKind "Bird", DRAFT. About 0.5 m long.

The hen's layout scaled up by 1.25 with a large comb and wattles, golden-orange neck and saddle hackles, a dark
breast and long arched dark sickle tail feathers. Own design. Run like hen.py; asset creatures-rooster-v1.
"""
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import hen as H  # noqa: E402

bc, fc, wc, cr, cc, V = H.bc, H.fc, H.wc, H.cr, H.cc, H.V
K = 1.25

cc.PALETTE.update({
    "Rooster_Coat": ((134, 46, 28), 0.0, 0.75),  # mahogany back and wings
    "Rooster_Gold": ((226, 138, 36), 0.0, 0.65),  # hackles
    "Rooster_Dark": ((30, 56, 48), 0.25, 0.45),  # green-black breast, tail
    "Rooster_Red": ((196, 32, 28), 0.0, 0.65),
    "Rooster_Yellow": ((222, 170, 58), 0.0, 0.6),
    "Rooster_Black": ((22, 16, 14), 0.0, 0.3),
})
COAT, GOLD, DARK, RED, YELLOW, BLACK = ("Rooster_Coat", "Rooster_Gold", "Rooster_Dark", "Rooster_Red",
                                        "Rooster_Yellow", "Rooster_Black")
REMAP = {H.COAT: COAT, H.LIGHT: COAT, H.DARK: DARK, H.RED: RED, H.YELLOW: YELLOW, H.BLACK: BLACK}


def body_extras(g):
    zs = [(a[0] + b[0]) / 2 for a, b in zip(H.BODY.rings, H.BODY.rings[1:])]
    wc.recolour_rings(g, 0, 20, lambda p, a: DARK if wc.near(a, 90, 70) or (zs[p] < -0.2 and wc.near(a, 90, 110))
                      else COAT)
    for s in (1, -1):  # saddle hackles over the rump
        for x, z, drop, run in ((0.07, 0.14, 0.2, 0.3), (0.16, 0.14, 0.26, 0.26), (0.23, 0.18, 0.28, 0.2)):
            top = H.BODY.at(z)[0]
            y = top - x * x * 1.9 - 0.012
            fc.blade(g, [V(s, (x * 0.7, y - 0.035, z - 0.08)), V(s, (x, y + 0.005, z + run * 0.35)),
                         V(s, (x + 0.07, y - drop * 0.35, z + run * 0.8)), V(s, (x + 0.1, y - drop, z + run))],
                     [0.055, 0.075, 0.05, 0.006], 0.022, GOLD, side_axis=(1, 0, 0))


def build_neck():
    g = H.build_neck()
    g.mats = [GOLD] * len(g.mats)
    # Hackle feathers: a mantle flowing from below the head over the shoulders (angle 0 = back).
    angles = [0] + [s * a for a in (34, 68, 102, 134) for s in (1, -1)]
    for a in angles:
        sx, cz = math.sin(math.radians(a)), math.cos(math.radians(a))
        front = max(0.0, -cz)
        pts = [(0.075 * sx, 1.13, -0.44 + 0.075 * cz), (0.15 * sx, 0.98, -0.37 + 0.15 * cz),
               (0.23 * sx, 0.84 - 0.05 * front, -0.28 + 0.21 * cz)]
        fc.blade(g, pts, [0.045, 0.06, 0.008], 0.016, GOLD, side_axis=(cz, 0, -sx))
    return g


def build_head():
    g = cr.Geo()
    cr.ellipsoid(g, (0, 1.19, -0.49), (0.11, 0.12, 0.135), GOLD, u=14, v=10)
    beak = wc.Limb([(0, 1.18, -0.57), (0, 1.175, -0.67), (0, 1.14, -0.745)],
                   [(0.055, 0.052), (0.036, 0.036), (0.008, 0.008)])
    wc.sweep(g, beak, 0, 2, 8, YELLOW, segs=10, cap0=0.02, cap1=0.012)
    for y, z, r, h in ((1.32, -0.585, 0.042, 0.055), (1.365, -0.525, 0.046, 0.08), (1.375, -0.455, 0.046, 0.085),
                       (1.345, -0.385, 0.042, 0.07), (1.3, -0.35, 0.038, 0.048)):
        cr.ellipsoid(g, (0, y, z), (0.022, h, r), RED, u=8, v=6)  # tall serrated comb
    cr.ellipsoid(g, (0, 1.285, -0.48), (0.024, 0.055, 0.12), RED, u=10, v=6)  # comb base
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.03, 1.045, -0.575)), (0.028, 0.085, 0.038), RED, u=8, v=6)  # wattles
        cr.ellipsoid(g, V(s, (0.082, 1.18, -0.54)), (0.034, 0.052, 0.055), RED, u=8, v=6)  # face
        cr.ellipsoid(g, V(s, (0.108, 1.2, -0.55)), (0.017, 0.022, 0.022), BLACK, u=8, v=6)
    return g


def build_tail():
    g = cr.Geo()
    cr.ellipsoid(g, (0, 0.9, 0.39), (0.15, 0.13, 0.15), COAT, u=12, v=8)
    # Main tail: short upright fan; sickles: long feathers arching up and over.
    for x, tip_y, tip_z in ((0.02, 1.34, 0.62), (0.065, 1.2, 0.72)):
        for s in (1, -1):
            fc.blade(g, [V(s, (x * 0.6, 0.88, 0.36)), V(s, (x, (0.9 + tip_y) / 2, (0.45 + tip_z) / 2 - 0.02)),
                         V(s, (x * 1.2, tip_y, tip_z))], [0.08, 0.09, 0.03], 0.034, DARK, side_axis=(0, -0.45, 0.9))
    for x, peak, end_y, end_z in ((0.028, 1.62, 1.12, 1.22), (0.08, 1.45, 0.86, 1.14), (0.13, 1.24, 0.72, 0.98)):
        for s in (1, -1):
            pts = [V(s, p) for p in ((x * 0.4, 0.9, 0.38), (x * 0.8, peak - 0.18, 0.52), (x, peak, 0.77),
                                     (x * 1.2, peak - 0.1, 1.02), (x * 1.4, end_y, end_z))]
            curve = wc.Limb(pts, [(w, 0) for w in (0.045, 0.072, 0.075, 0.05, 0.008)])  # smooth arch
            us = [4 * i / 14 for i in range(15)]
            fc.blade(g, [curve.pos(u) for u in us], [curve.rad(u)[0] for u in us], 0.022, DARK, side_axis=None)
    return g


def build_all():
    parts = H.build_all()
    for g in parts.values():
        g.mats = [REMAP.get(m, m) for m in g.mats]
    parts["Neck"], parts["Head"], parts["Tail"] = build_neck(), build_head(), build_tail()
    body_extras(parts["Body"])
    for g in parts.values():
        g.verts = [v * K for v in g.verts]
    return parts


def sc(p):
    return tuple(c * K for c in p)


SPECIES = bc.Bird(
    name="Rooster", asset_id="creatures-rooster-v1",
    description="Farm rooster for the villages: large red comb and wattles, golden-orange neck and saddle hackles, "
                "dark green-black breast and arched sickle tail; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/rooster.py",
    joints=bc.joints(sc(H.ROOT_POS), sc(H.NECK), sc(H.HEAD_J), sc(H.TAIL), sc(H.WING), sc(H.HIP), sc(H.ANKLE)),
    build_all=build_all,
    root_box={"sizeStuds": [0.875, 0.825, 1.25], "centreStuds": [0, H.ROOT_POS[1] * K, 0]},
    hip_height=H.ROOT_POS[1] * K - 0.825 / 2, ball_radius=0.027, height_range=(1.8, 2.15),
    colour_zones={"body": "Rooster_Coat back and wings, Rooster_Dark breast, belly, wing tips and sickle tail",
                  "hackles": "Rooster_Gold head, neck and saddle feathers",
                  "head": "Rooster_Red comb, wattles and face, Rooster_Yellow beak and legs"},
    tip_checks=[("Head", sc((0, 1.14, -0.745)), 0.06, YELLOW)],
)
if __name__ == "__main__":
    bc.run(SPECIES, "rooster.py")
