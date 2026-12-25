"""Tamworth-style farm pig (Eldoria villages): 12 rigid mesh parts, RigKind "Quad", DRAFT.

Ginger-red coat, long straight snout with a flat pink disc, upright pointed ears, long back, curly tail.
Same conventions and command line as deer.py (wildlife_common.py, farm_common.py); asset creatures-pig-v1.
Own design. Deterministic; refuses to overwrite an existing .blend or spec.
"""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import farm_common as fc  # noqa: E402

wc, cr, cc, V = fc.wc, fc.cr, fc.cc, fc.V

cc.PALETTE.update({
    "Pig_Coat": ((184, 96, 50), 0.0, 0.85),
    "Pig_CoatDark": ((140, 70, 38), 0.0, 0.85),  # back ridge, tail
    "Pig_Belly": ((204, 128, 82), 0.0, 0.85),
    "Pig_Snout": ((216, 140, 122), 0.0, 0.7),  # disc, inner ears
    "Pig_Hoof": ((66, 46, 38), 0.0, 0.6),
    "Pig_Black": ((28, 20, 18), 0.0, 0.4),  # eyes, nostrils
})
COAT, DARK, BELLY, SNOUT, HOOF, BLACK = ("Pig_Coat", "Pig_CoatDark", "Pig_Belly", "Pig_Snout", "Pig_Hoof",
                                         "Pig_Black")

ROOT_POS = (0.0, 1.95, 0.0)
NECK = (0.0, 2.1, -1.55)
TAIL1 = (0.0, 2.3, 1.92)
TAIL2 = (0.0, 2.44, 2.22)
TAIL_TIP = (0.0, 2.55, 2.45)
SHOULDER = (0.46, 1.75, -1.15)
CARPUS = (0.46, 0.8, -1.17)
HIP = (0.48, 1.85, 1.35)
STIFLE = (0.5, 1.2, 1.1)

BODY = wc.Body([(-1.85, 2.45, 1.6, 0.34), (-1.55, 2.72, 1.22, 0.62), (-0.95, 2.82, 0.98, 0.76),
                (-0.1, 2.8, 0.92, 0.79), (0.75, 2.85, 1.02, 0.75), (1.4, 2.8, 1.18, 0.72),
                (1.85, 2.6, 1.42, 0.55), (2.08, 2.35, 1.72, 0.28)], n=24)
BODY_SEGS = 24
FRONT = wc.Limb(
    [(0.46, 2.05, -1.15), SHOULDER, (0.46, 1.25, -1.13), CARPUS, (0.46, 0.45, -1.18), (0.46, 0.24, -1.22),
     (0.46, 0.035, -1.25)],
    [(0.24, 0.33), (0.29, 0.38), (0.22, 0.27), (0.16, 0.18), (0.12, 0.13), (0.13, 0.14), (0.14, 0.16)])
BACK = wc.Limb(
    [(0.46, 2.15, 1.35), HIP, (0.5, 1.55, 1.25), STIFLE, (0.5, 0.82, 1.55), (0.5, 0.55, 1.66), (0.5, 0.32, 1.57),
     (0.5, 0.035, 1.52)],
    [(0.3, 0.45), (0.36, 0.55), (0.32, 0.47), (0.22, 0.29), (0.14, 0.18), (0.13, 0.15), (0.12, 0.13),
     (0.14, 0.16)])
HEAD = wc.Limb(
    [(0, 2.05, -1.2), NECK, (0, 2.22, -2.02), (0, 2.24, -2.45), (0, 2.08, -2.78), (0, 1.92, -3.07),
     (0, 1.84, -3.27)],
    [(0.6, 0.66), (0.58, 0.68), (0.52, 0.6), (0.45, 0.5), (0.33, 0.35), (0.27, 0.26), (0.28, 0.27)])
# A hooked curl (no self-crossing, so the joint ball test stays valid).
TAIL = wc.Limb(
    [(0, 2.2, 1.75), TAIL1, TAIL2, (0, 2.52, 2.45), (0, 2.7, 2.53), (0, 2.86, 2.42), (0, 2.84, 2.23),
     (0, 2.71, 2.18), (0, 2.66, 2.29)],
    [(0.12, 0.12), (0.11, 0.11), (0.09, 0.09), (0.077, 0.077), (0.067, 0.067), (0.06, 0.06), (0.052, 0.052),
     (0.044, 0.044), (0.033, 0.033)])


def build_torso():
    g = cr.Geo()
    BODY.add(g, 1.9, COAT, segs=BODY_SEGS, e=2.15)
    wc.recolour_rings(g, 0, BODY_SEGS, lambda p, a: BELLY if wc.near(a, 90, 48) else (
        DARK if wc.near(a, 270, 16) else None))
    return g


def build_head():
    g = cr.Geo()
    fc.swept(g, HEAD, 0, 6, 22, COAT, segs=18, cap0=0.1, cap1=0.02,
             fn=lambda s, a: SNOUT if s >= 5.75 else (BELLY if s > 2 and wc.near(a, 90, 55) else None))
    cr.ellipsoid(g, (0, 1.83, -3.31), (0.32, 0.1, 0.3), SNOUT, u=14, v=6, e=2.3,
                 rot=cr.frame((0, -0.45, -1)))  # the flat disc, facing forward
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.11, 1.83, -3.4)), (0.05, 0.08, 0.05), BLACK, u=8, v=4)  # nostril
        cr.ellipsoid(g, V(s, (0.385, 2.42, -2.45)), (0.06, 0.07, 0.075), BLACK, u=10, v=6)  # eye
        a, b = V(s, (0.24, 2.6, -2.12)), V(s, (0.56, 3.28, -2.38))
        wc.leaf(g, a, b, 0.25, 0.06, COAT, segs=12)
        wc.ear_inner(g, a, b, 0.17, 0.035, SNOUT, 0.06)
    return g


def build_tail(s0, s1):
    g = cr.Geo()
    fc.swept(g, TAIL, s0, s1, 20, DARK, segs=8)
    return g


def leg(limb, side, s0, s1, n, hoof):
    return fc.leg_part(limb, side, s0, s1, n, COAT, fn=lambda s, a: HOOF if s >= hoof else None)


def build_all():
    return {
        "Torso": build_torso(), "Head": build_head(), "Tail1": build_tail(0, 2.4), "Tail2": build_tail(1.4, 8),
        "UpperLeg_FL": leg(FRONT, -1, 0, 3.6, 13, 99), "UpperLeg_FR": leg(FRONT, 1, 0, 3.6, 13, 99),
        "UpperLeg_BL": leg(BACK, -1, 0, 3.7, 14, 99), "UpperLeg_BR": leg(BACK, 1, 0, 3.7, 14, 99),
        "LowerLeg_FL": leg(FRONT, -1, 2.5, 6, 14, 5.05), "LowerLeg_FR": leg(FRONT, 1, 2.5, 6, 14, 5.05),
        "LowerLeg_BL": leg(BACK, -1, 2.4, 7, 18, 6.1), "LowerLeg_BR": leg(BACK, 1, 2.4, 7, 18, 6.1),
    }


JOINTS = fc.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)

SPECIES = wc.Species(
    name="Pig", asset_id="creatures-pig-v1",
    description="Farm pig (Tamworth style) for the villages: ginger-red, long snout, upright ears, long back, curly "
                "tail; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/pig.py",
    min_tris=100, max_tris=3000, max_total=10000, max_materials=6,
    withers_range=(2.6, 3.0), max_torso_top=3.0, ball_radius=0.055, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.5, 1.5, 3.9], "centreStuds": [0, 1.95, 0]}, hip_height=1.2,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=30.0, shoulder=SHOULDER, carpus=CARPUS,
    tip_checks=[("Head", (0, 1.7, -3.38), 0.1, SNOUT)],
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"coat": "Pig_Coat, paler Pig_Belly underneath, a narrow Pig_CoatDark back ridge and tail",
                  "face": "Pig_Snout disc and inner ears, Pig_Black eyes and nostrils", "hooves": "Pig_Hoof"},
    head_view_pad=0.08,
)
if __name__ == "__main__":
    fc.run(SPECIES, "pig.py")
