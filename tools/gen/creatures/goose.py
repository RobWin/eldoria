"""Greylag goose (Eldoria villages and ponds): 10 rigid mesh parts, RigKind "Bird", DRAFT. About 0.8 m long.

Heavy body, barred grey-brown back and wings, pale belly, white rear, long neck, thick orange bill, pink webbed
feet. Own design. Run like hen.py (bird_common.py); asset creatures-goose-v1.
"""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bird_common as bc  # noqa: E402

fc, wc, cr, cc, V = bc.fc, bc.wc, bc.cr, bc.cc, bc.V

cc.PALETTE.update({
    "Goose_Grey": ((134, 120, 104), 0.0, 0.85),
    "Goose_GreyDark": ((92, 80, 70), 0.0, 0.85),  # flight feathers, back
    "Goose_Bar": ((164, 151, 132), 0.0, 0.85),  # pale feather edges
    "Goose_Pale": ((226, 218, 204), 0.0, 0.85),  # belly, undertail
    "Goose_Orange": ((232, 122, 34), 0.0, 0.55),  # bill
    "Goose_Pink": ((214, 122, 118), 0.0, 0.7),  # legs
    "Goose_Black": ((22, 18, 16), 0.0, 0.3),
})
GREY, DARK, BAR, PALE, ORANGE, PINK, BLACK = ("Goose_Grey", "Goose_GreyDark", "Goose_Bar", "Goose_Pale",
                                              "Goose_Orange", "Goose_Pink", "Goose_Black")

ROOT_POS = (0.0, 1.15, 0.0)
NECK = (0.0, 1.4, -0.68)
HEAD_J = (0.0, 2.35, -0.98)
TAIL = (0.0, 1.36, 0.86)
WING = (0.402, 1.37, -0.32)
HIP = (0.23, 0.92, 0.12)
ANKLE = (0.24, 0.44, 0.2)

BODY = wc.Body([(-0.92, 1.42, 1.0, 0.18), (-0.7, 1.55, 0.78, 0.4), (-0.3, 1.62, 0.66, 0.53),
                (0.2, 1.6, 0.66, 0.53), (0.65, 1.55, 0.8, 0.4), (0.95, 1.52, 1.04, 0.22),
                (1.08, 1.5, 1.24, 0.08)], n=26)


def build_body():
    g = cr.Geo()
    segs = 24
    BODY.add(g, 1.12, GREY, segs=segs, e=2.0, cap0=0.08, cap1=0.05)
    zs = [(a[0] + b[0]) / 2 for a, b in zip(BODY.rings, BODY.rings[1:])]

    def zones(p, a):
        if wc.near(a, 90, 62) and zs[p] > -0.6 or zs[p] > 0.82 and not wc.near(a, 270, 55):
            return PALE  # belly and white rear
        if wc.near(a, 270, 70):
            return BAR if p % 3 == 0 else DARK  # barred back
        return None
    wc.recolour_rings(g, 0, segs, zones)
    return g


def build_neck():
    g = cr.Geo()
    neck = wc.Limb([(0, 1.18, -0.46), NECK, (0, 1.68, -0.95), (0, 2.02, -0.98), HEAD_J, (0, 2.42, -0.98)],
                   [(0.3, 0.3), (0.23, 0.24), (0.16, 0.17), (0.125, 0.13), (0.12, 0.125), (0.08, 0.08)])
    fc.swept(g, neck, 0, 5, 26, GREY, segs=14, cap0=0.1, cap1=0.05,
             fn=lambda u, a: PALE if wc.near(a, 90, 45) and u < 1.6 else None)
    return g


def build_head():
    g = cr.Geo()
    skull = wc.Limb([(0, 2.36, -0.9), (0, 2.43, -1.02), (0, 2.42, -1.14), (0, 2.39, -1.22)],
                    [(0.08, 0.08), (0.14, 0.15), (0.125, 0.13), (0.095, 0.1)])
    wc.sweep(g, skull, 0, 3, 10, GREY, segs=14, cap0=0.06, cap1=0.03)
    bill = wc.Limb([(0, 2.4, -1.19), (0, 2.38, -1.32), (0, 2.34, -1.45), (0, 2.31, -1.53)],
                   [(0.085, 0.095), (0.068, 0.068), (0.05, 0.04), (0.03, 0.022)])
    wc.sweep(g, bill, 0, 3, 10, ORANGE, segs=12, cap0=0.02, cap1=0.02)
    cr.ellipsoid(g, (0, 2.295, -1.545), (0.024, 0.02, 0.025), PALE, u=8, v=4)  # nail at the tip
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.122, 2.465, -1.1)), (0.028, 0.036, 0.036), ORANGE, u=8, v=6)  # eye ring
        cr.ellipsoid(g, V(s, (0.143, 2.467, -1.103)), (0.015, 0.024, 0.024), BLACK, u=8, v=6)
    return g


def smooth_blade(g, pts, widths, thick, mat, n, side_axis=(0, 1, 0), segs=12):
    curve = wc.Limb(pts, [(w, 0) for w in widths])
    us = [(len(pts) - 1) * i / (n - 1) for i in range(n)]
    fc.blade(g, [curve.pos(u) for u in us], [curve.rad(u)[0] for u in us], thick, mat, side_axis=side_axis, segs=segs)


def build_wing(s):
    g = cr.Geo()
    smooth_blade(g, [V(s, p) for p in ((0.33, 1.4, -0.56), (0.445, 1.37, -0.34), (0.55, 1.27, 0.1),
                                       (0.46, 1.26, 0.55), (0.24, 1.42, 0.95))],
                 [0.09, 0.25, 0.29, 0.19, 0.05], 0.1, GREY, 17)
    wc.recolour_rings(g, 0, 12, lambda p, a: BAR if p in (6, 9, 12) else (DARK if p >= 13 else None))
    for y, z, x in ((1.42, 0.42, 0.44), (1.3, 0.45, 0.5)):  # long flight feathers over the rump
        smooth_blade(g, [V(s, (x, y, z)), V(s, (x * 0.7, y + 0.04, z + 0.4)), V(s, (x * 0.24, y + 0.09, z + 0.82))],
                     [0.08, 0.075, 0.012], 0.026, DARK, 7, segs=8)
    return g


def build_upper_leg(s):
    g = cr.Geo()
    limb = wc.Limb([V(s, p) for p in ((0.2, 1.02, 0.1), HIP, (0.235, 0.66, 0.15), ANKLE, (0.24, 0.36, 0.19))],
                   [(0.15, 0.2), (0.15, 0.2), (0.095, 0.115), (0.058, 0.06), (0.045, 0.045)])
    fc.swept(g, limb, 0, 4, 12, PALE, segs=12, fn=lambda u, a: PINK if u > 2.3 else None)
    return g


def build_foot(s):
    g = cr.Geo()
    bc.feet(g, s, 0.24, ANKLE[2], 0.08, ANKLE[1], 0.058, 0.035, 0.29, PINK, web=PINK)
    return g


def build_tail():
    g = cr.Geo()
    cr.ellipsoid(g, (0, 1.34, 0.9), (0.2, 0.15, 0.22), PALE, u=14, v=8)
    for x, z, y, mat in ((0.0, 1.45, 1.52, GREY), (0.09, 1.4, 1.48, PALE), (0.16, 1.32, 1.42, GREY)):
        for s in ((1,) if x == 0 else (1, -1)):
            fc.blade(g, [V(s, (x * 0.6, 1.36, 0.88)), V(s, (x, (1.38 + y) / 2, 1.15)), V(s, (x * 1.2, y, z))],
                     [0.1, 0.11, 0.035], 0.032, mat, side_axis=(1, 0, 0))
    return g


def build_all():
    return {"Body": build_body(), "Neck": build_neck(), "Head": build_head(), "Tail": build_tail(),
            "Wing_L": build_wing(-1), "Wing_R": build_wing(1),
            "UpperLeg_L": build_upper_leg(-1), "UpperLeg_R": build_upper_leg(1),
            "Foot_L": build_foot(-1), "Foot_R": build_foot(1)}


SPECIES = bc.Bird(
    name="Goose", asset_id="creatures-goose-v1",
    description="Greylag goose for village ponds: heavy body, barred grey-brown back, pale belly, long neck, thick "
                "orange bill, pink webbed feet; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/goose.py",
    joints=bc.joints(ROOT_POS, NECK, HEAD_J, TAIL, WING, HIP, ANKLE), build_all=build_all,
    root_box={"sizeStuds": [1.1, 1.1, 1.9], "centreStuds": [0, 1.15, 0]}, hip_height=0.6, ball_radius=0.035,
    height_range=(2.5, 2.7),
    colour_zones={"body": "Goose_Grey with Goose_GreyDark back barred Goose_Bar, Goose_Pale belly and rear",
                  "head": "Goose_Orange bill and eye ring, Goose_Black eyes", "legs": "Goose_Pink legs and webbed feet"},
    tip_checks=[("Head", (0, 2.34, -1.45), 0.08, ORANGE)],
)
if __name__ == "__main__":
    bc.run(SPECIES, "goose.py")
