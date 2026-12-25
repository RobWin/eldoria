"""Farm hen (Eldoria villages): 10 rigid mesh parts, RigKind "Bird", DRAFT. About 0.4 m long.

Compact round russet body, small red comb and wattles, upright fanned tail. Own design.
Run like deer.py (see bird_common.py); asset creatures-hen-v1. rooster.py reuses this layout.
"""
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bird_common as bc  # noqa: E402

fc, wc, cr, cc, V = bc.fc, bc.wc, bc.cr, bc.cc, bc.V

cc.PALETTE.update({
    "Hen_Coat": ((146, 82, 46), 0.0, 0.9),  # russet body
    "Hen_Light": ((188, 126, 70), 0.0, 0.9),  # neck, breast
    "Hen_Dark": ((88, 50, 34), 0.0, 0.85),  # wing tips, tail
    "Hen_Red": ((190, 40, 34), 0.0, 0.7),  # comb, wattles, face patch
    "Hen_Yellow": ((220, 168, 62), 0.0, 0.6),  # beak, legs
    "Hen_Black": ((24, 18, 16), 0.0, 0.3),  # eyes
})
COAT, LIGHT, DARK, RED, YELLOW, BLACK = ("Hen_Coat", "Hen_Light", "Hen_Dark", "Hen_Red", "Hen_Yellow", "Hen_Black")

ROOT_POS = (0.0, 0.66, 0.0)
NECK = (0.0, 0.86, -0.3)
HEAD_J = (0.0, 1.14, -0.45)
TAIL = (0.0, 0.88, 0.36)
WING = (0.26, 0.82, -0.16)
HIP = (0.14, 0.55, 0.04)
ANKLE = (0.15, 0.25, 0.1)

BODY = wc.Body([(-0.52, 0.86, 0.62, 0.1), (-0.4, 0.96, 0.48, 0.25), (-0.16, 0.99, 0.38, 0.34),
                (0.12, 0.96, 0.38, 0.34), (0.34, 1.0, 0.48, 0.25), (0.5, 1.04, 0.68, 0.1)], n=14)


def build_body():
    g = cr.Geo()
    BODY.add(g, 0.68, COAT, segs=20, e=2.0, cap0=0.05, cap1=0.05)
    zs = [(a[0] + b[0]) / 2 for a, b in zip(BODY.rings, BODY.rings[1:])]
    wc.recolour_rings(g, 0, 20, lambda p, a: LIGHT if zs[p] < -0.18 and wc.near(a, 90, 80) else (
        LIGHT if wc.near(a, 90, 40) else None))
    return g


def build_neck():
    g = cr.Geo()
    neck = wc.Limb([(0, 0.72, -0.24), NECK, (0, 1.02, -0.41), HEAD_J, (0, 1.19, -0.46)],
                   [(0.17, 0.19), (0.155, 0.17), (0.11, 0.115), (0.088, 0.092), (0.06, 0.06)])
    fc.swept(g, neck, 0, 4, 14, LIGHT, segs=14, cap0=0.08, cap1=0.04)
    return g


def build_head():
    g = cr.Geo()
    cr.ellipsoid(g, (0, 1.18, -0.49), (0.115, 0.12, 0.135), LIGHT, u=14, v=10)
    beak = wc.Limb([(0, 1.17, -0.57), (0, 1.165, -0.66), (0, 1.14, -0.735)],
                   [(0.052, 0.05), (0.033, 0.033), (0.008, 0.008)])
    wc.sweep(g, beak, 0, 2, 8, YELLOW, segs=10, cap0=0.02, cap1=0.012)
    for i, (y, z, r) in enumerate(((1.295, -0.555, 0.04), (1.325, -0.5, 0.052), (1.305, -0.44, 0.04))):
        cr.ellipsoid(g, (0, y, z), (0.022, r, r * 0.8), RED, u=8, v=6)  # comb
    cr.ellipsoid(g, (0, 1.09, -0.59), (0.035, 0.055, 0.03), RED, u=8, v=6)  # wattle
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.088, 1.19, -0.54)), (0.032, 0.04, 0.045), RED, u=8, v=6)  # face patch
        cr.ellipsoid(g, V(s, (0.112, 1.2, -0.545)), (0.016, 0.022, 0.022), BLACK, u=8, v=6)
    return g


def build_wing(s):
    g = cr.Geo()
    fc.blade(g, [V(s, p) for p in ((0.21, 0.84, -0.3), (0.285, 0.82, -0.17), (0.34, 0.76, 0.05),
                                   (0.31, 0.74, 0.25), (0.24, 0.78, 0.42))],
             [0.06, 0.17, 0.19, 0.13, 0.035], 0.065, COAT, side_axis=(0, 1, 0), segs=12)
    wc.recolour_rings(g, 0, 12, lambda p, a: DARK if p >= 3 else None)  # dark wing tip
    for y, z, ln in ((0.8, 0.08, 0.36), (0.74, 0.09, 0.37), (0.68, 0.06, 0.32)):  # flight feathers
        fc.blade(g, [V(s, (0.34, y, z)), V(s, (0.355, y - 0.01, z + ln * 0.55)), V(s, (0.26, y + 0.02, z + ln))],
                 [0.045, 0.042, 0.01], 0.018, DARK, side_axis=(0, 1, 0))
    return g


def build_upper_leg(s):
    g = cr.Geo()
    limb = wc.Limb([V(s, p) for p in ((0.12, 0.62, 0.03), HIP, (0.145, 0.39, 0.06), ANKLE, (0.15, 0.2, 0.09))],
                   [(0.09, 0.12), (0.095, 0.125), (0.062, 0.075), (0.036, 0.038), (0.028, 0.028)])
    fc.swept(g, limb, 0, 4, 12, COAT, segs=12, fn=lambda u, a: YELLOW if u > 2.55 else None)
    return g


def build_foot(s):
    g = cr.Geo()
    bc.feet(g, s, 0.15, ANKLE[2], 0.03, ANKLE[1], 0.036, 0.022, 0.14, YELLOW)
    return g


def build_tail():
    g = cr.Geo()
    cr.ellipsoid(g, (0, 0.9, 0.39), (0.15, 0.13, 0.15), COAT, u=12, v=8)  # coverts
    # Upright fan: middle pair tallest, outer pairs lower and wider apart.
    for x, tip_y, tip_z, mat in ((0.018, 1.36, 0.6, DARK), (0.05, 1.27, 0.71, COAT), (0.085, 1.13, 0.77, DARK),
                                 (0.11, 0.99, 0.75, COAT)):
        for s in (1, -1):
            fc.blade(g, [V(s, (x * 0.6, 0.88, 0.36)), V(s, (x, (0.9 + tip_y) / 2, (0.45 + tip_z) / 2 - 0.02)),
                         V(s, (x * 1.2, tip_y, tip_z))],
                     [0.09, 0.11, 0.035], 0.034, mat, side_axis=(0, -0.45, 0.9))
    return g


def build_all():
    return {"Body": build_body(), "Neck": build_neck(), "Head": build_head(), "Tail": build_tail(),
            "Wing_L": build_wing(-1), "Wing_R": build_wing(1),
            "UpperLeg_L": build_upper_leg(-1), "UpperLeg_R": build_upper_leg(1),
            "Foot_L": build_foot(-1), "Foot_R": build_foot(1)}


SPECIES = bc.Bird(
    name="Hen", asset_id="creatures-hen-v1",
    description="Farm hen for the villages: compact russet body, small red comb and wattles, upright fanned tail, "
                "yellow beak and legs; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/hen.py",
    joints=bc.joints(ROOT_POS, NECK, HEAD_J, TAIL, WING, HIP, ANKLE), build_all=build_all,
    root_box={"sizeStuds": [0.7, 0.66, 1.0], "centreStuds": [0, 0.66, 0]}, hip_height=0.33, ball_radius=0.022,
    height_range=(1.3, 1.45),
    colour_zones={"body": "Hen_Coat, Hen_Light neck, breast and belly; Hen_Dark flight feathers and tail",
                  "head": "Hen_Red comb, wattle and face patch, Hen_Yellow beak and legs, Hen_Black eyes"},
    tip_checks=[("Head", (0, 1.14, -0.735), 0.05, YELLOW)],
)
if __name__ == "__main__":
    bc.run(SPECIES, "hen.py")
