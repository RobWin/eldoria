"""Goat (Eldoria villages and mountain farms): 12 rigid mesh parts, RigKind "Quad", DRAFT.

Brown and white, back-curved ridged horns, chin beard, short upright tail, slim legs. Same conventions and
command line as deer.py (wildlife_common.py, farm_common.py); asset creatures-goat-v1. Own design.
Deterministic; refuses to overwrite an existing .blend or spec.
"""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import farm_common as fc  # noqa: E402

wc, cr, cc, V = fc.wc, fc.cr, fc.cc, fc.V

cc.PALETTE.update({
    "Goat_Brown": ((134, 86, 50), 0.0, 0.9),
    "Goat_Dark": ((78, 50, 34), 0.0, 0.9),  # spine stripe, leg fronts
    "Goat_White": ((236, 228, 212), 0.0, 0.9),
    "Goat_Horn": ((166, 148, 118), 0.0, 0.6),
    "Goat_Pink": ((196, 134, 124), 0.0, 0.8),
    "Goat_Eye": ((214, 164, 40), 0.0, 0.3),
    "Goat_Black": ((30, 24, 20), 0.0, 0.45),  # pupils, nostrils, hooves
})
BROWN, DARK, WHITE, HORN, PINK, EYE, BLACK = ("Goat_Brown", "Goat_Dark", "Goat_White", "Goat_Horn", "Goat_Pink",
                                              "Goat_Eye", "Goat_Black")

ROOT_POS = (0.0, 1.9, 0.0)
NECK = (0.0, 2.25, -1.0)
TAIL1 = (0.0, 2.33, 1.4)
TAIL2 = (0.0, 2.56, 1.57)
TAIL_TIP = (0.0, 2.82, 1.62)
SHOULDER = (0.35, 1.8, -0.82)
CARPUS = (0.34, 0.82, -0.84)
HIP = (0.36, 1.85, 0.98)
STIFLE = (0.39, 1.28, 0.76)

BODY = wc.Body([(-1.3, 2.35, 1.72, 0.24), (-1.05, 2.56, 1.45, 0.44), (-0.6, 2.54, 1.28, 0.52),
                (0.0, 2.44, 1.3, 0.56), (0.55, 2.46, 1.35, 0.57), (1.05, 2.52, 1.48, 0.5),
                (1.45, 2.38, 1.75, 0.26)], n=24)
FRONT = wc.Limb(
    [(0.33, 2.1, -0.82), SHOULDER, (0.34, 1.3, -0.82), CARPUS, (0.34, 0.45, -0.86), (0.34, 0.24, -0.9),
     (0.34, 0.035, -0.92)],
    [(0.18, 0.25), (0.21, 0.27), (0.115, 0.135), (0.09, 0.1), (0.066, 0.072), (0.08, 0.088), (0.095, 0.11)])
BACK = wc.Limb(
    [(0.35, 2.15, 0.98), HIP, (0.39, 1.52, 0.9), STIFLE, (0.39, 0.92, 1.1), (0.39, 0.66, 1.24), (0.39, 0.35, 1.15),
     (0.39, 0.035, 1.1)],
    [(0.2, 0.3), (0.25, 0.37), (0.21, 0.29), (0.14, 0.18), (0.085, 0.115), (0.078, 0.095), (0.072, 0.08),
     (0.095, 0.11)])
HEAD = wc.Limb(
    [(0, 2.05, -0.75), NECK, (0, 2.65, -1.35), (0, 3.02, -1.57), (0, 3.1, -1.85), (0, 2.92, -2.13),
     (0, 2.72, -2.36)],
    [(0.33, 0.42), (0.3, 0.38), (0.22, 0.28), (0.23, 0.27), (0.27, 0.27), (0.17, 0.18), (0.13, 0.12)])
TAIL = wc.Limb([(0, 2.2, 1.2), TAIL1, TAIL2, TAIL_TIP], [(0.14, 0.11), (0.15, 0.1), (0.16, 0.085), (0.07, 0.05)])
HORN_PTS = [(0.1, 3.27, -1.77), (0.18, 3.65, -1.68), (0.29, 3.88, -1.38), (0.41, 3.85, -1.05),
            (0.5, 3.62, -0.88)]


def build_torso():
    g = cr.Geo()
    BODY.add(g, 1.95, BROWN, segs=24, e=2.15)
    zs = [(a[0] + b[0]) / 2 for a, b in zip(BODY.rings, BODY.rings[1:])]

    def zones(p, a):
        if wc.near(a, 90, 58):
            return WHITE
        if wc.near(a, 270, 14):
            return DARK
        if abs(zs[p] - 0.3 - 0.14 * fc.jitter(int(a) // 30, 2)) < 0.3 + 0.16 * fc.jitter(int(a) // 30) and not wc.near(a, 270, 55):
            return WHITE  # pied belt
        return None
    wc.recolour_rings(g, 0, 24, zones)
    return g


def build_head():
    g = cr.Geo()
    fc.swept(g, HEAD, 0, 6, 24, BROWN, segs=18, cap0=0.1, cap1=0.07,
             fn=lambda s, a: WHITE if s >= 5.2 or (s >= 3.3 and wc.near(a, 270, 24)) else None)  # blaze, muzzle
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.232, 3.13, -1.88)), (0.05, 0.068, 0.08), EYE, u=10, v=6)
        cr.ellipsoid(g, V(s, (0.27, 3.132, -1.885)), (0.022, 0.026, 0.056), BLACK, u=8, v=6)  # slot pupil
        cr.ellipsoid(g, V(s, (0.062, 2.76, -2.45)), (0.028, 0.034, 0.024), BLACK, u=8, v=4)
        a, b = V(s, (0.2, 3.14, -1.62)), V(s, (0.85, 3.05, -1.55))
        wc.leaf(g, a, b, 0.15, 0.045, BROWN, segs=12)
        wc.ear_inner(g, a, b, 0.09, 0.028, PINK, 0.045)
        horn = wc.Limb([V(s, p) for p in HORN_PTS], [(r, r * 1.25) for r in (0.11, 0.095, 0.075, 0.052, 0.02)])
        ss = wc.sweep(g, horn, 0, 4, 21, HORN, segs=8)
        first = len(g.islands) - 1
        f0, f1 = g.islands[first]
        for i in sorted({i for f in g.faces[f0:f1] for i in f}):  # growth ridges
            v = g.verts[i]
            u = min(range(81), key=lambda k: (horn.pos(k / 20) - v).length) / 20
            k = round(u / 4 * (len(ss) - 1))
            if k % 2 == 0 and 0 < k < 16:
                g.verts[i] = v + (v - horn.pos(u)) * 0.14
    for x, y, z, ln in ((0.0, 2.68, -2.2, 0.55), (0.05, 2.7, -2.12, 0.42)):
        for s in ((1,) if x == 0 else (1, -1)):
            fc.lock(g, [V(s, (x * 0.5, y, z)), V(s, (x, y - ln * 0.5, z + 0.02)), V(s, (x * 1.2, y - ln, z + 0.1))],
                    0.065, 0.055, WHITE, segs=8, n=6)  # beard
    return g


def build_tail(s0, s1):
    g = cr.Geo()
    fc.swept(g, TAIL, s0, s1, 12, BROWN, segs=12, fn=lambda s, a: WHITE if wc.near(a, 90, 90) else None)
    return g


def leg(limb, side, s0, s1, n, sock=99, hoof=99):
    def zone(s, a):
        if s >= hoof:
            return BLACK
        return WHITE if s >= sock else None
    return fc.leg_part(limb, side, s0, s1, n, BROWN, segs=14, fn=zone)


def build_all():
    return {
        "Torso": build_torso(), "Head": build_head(), "Tail1": build_tail(0, 2.3), "Tail2": build_tail(1.6, 3),
        "UpperLeg_FL": leg(FRONT, -1, 0, 3.6, 14), "UpperLeg_FR": leg(FRONT, 1, 0, 3.6, 14),
        "UpperLeg_BL": leg(BACK, -1, 0, 3.7, 14), "UpperLeg_BR": leg(BACK, 1, 0, 3.7, 14),
        "LowerLeg_FL": leg(FRONT, -1, 2.5, 6, 16, sock=3.7, hoof=5.05),
        "LowerLeg_FR": leg(FRONT, 1, 2.5, 6, 16, sock=3.7, hoof=5.05),
        "LowerLeg_BL": leg(BACK, -1, 2.4, 7, 20, sock=4.7, hoof=6.2),
        "LowerLeg_BR": leg(BACK, 1, 2.4, 7, 20, sock=4.7, hoof=6.2),
    }


JOINTS = fc.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)

SPECIES = wc.Species(
    name="Goat", asset_id="creatures-goat-v1",
    description="Goat for village and mountain farms: brown and white, back-curved ridged horns, beard, short "
                "upright tail, slim legs; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/goat.py",
    min_tris=100, max_tris=4000, max_total=11000, max_materials=6,
    withers_range=(2.45, 2.65), max_torso_top=2.65, ball_radius=0.045, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.1, 1.4, 2.7], "centreStuds": [0, 1.9, 0]}, hip_height=1.2,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=30.0, shoulder=SHOULDER, carpus=CARPUS,
    tip_checks=[("Head", (0, 2.62, -2.4), 0.11, WHITE)],
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"coat": "Goat_Brown with a Goat_White belly belt, belly, socks, blaze, muzzle and beard; "
                          "Goat_Dark spine stripe",
                  "head": "Goat_Horn horns, Goat_Eye eyes with Goat_Black slot pupils", "hooves": "Goat_Black"},
    head_view_pad=0.08,
)
if __name__ == "__main__":
    fc.run(SPECIES, "goat.py")
