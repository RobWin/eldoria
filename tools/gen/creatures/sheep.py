"""Sheep (Eldoria villages and hill pastures): 12 rigid mesh parts, RigKind "Quad", DRAFT.

Thick lumpy cream fleece (a dense loft pushed out by rounded wool bumps), dark face and thin dark legs, short
woolly tail. Same conventions and command line as deer.py (wildlife_common.py, farm_common.py); asset
creatures-sheep-v1. Own design. Deterministic; refuses to overwrite an existing .blend or spec.
"""
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import farm_common as fc  # noqa: E402

wc, cr, cc, V = fc.wc, fc.cr, fc.cc, fc.V

cc.PALETTE.update({
    "Sheep_Wool": ((228, 216, 190), 0.0, 1.0),
    "Sheep_Face": ((66, 52, 44), 0.0, 0.85),  # face, ears, legs
    "Sheep_Muzzle": ((96, 76, 64), 0.0, 0.8),
    "Sheep_Hoof": ((34, 28, 24), 0.0, 0.5),
    "Sheep_Eye": ((206, 152, 48), 0.0, 0.3),
    "Sheep_Black": ((18, 14, 12), 0.0, 0.3),
})
WOOL, FACE, MUZZLE, HOOF, EYE, BLACK = ("Sheep_Wool", "Sheep_Face", "Sheep_Muzzle", "Sheep_Hoof", "Sheep_Eye",
                                        "Sheep_Black")

ROOT_POS = (0.0, 1.8, 0.0)
NECK = (0.0, 2.05, -1.3)
TAIL1 = (0.0, 2.22, 1.62)
TAIL2 = (0.0, 1.95, 1.84)
TAIL_TIP = (0.0, 1.7, 2.0)
SHOULDER = (0.44, 1.6, -0.95)
CARPUS = (0.43, 0.72, -0.97)
HIP = (0.46, 1.65, 1.05)
STIFLE = (0.48, 1.12, 0.86)

BODY = wc.Body([(-1.55, 2.3, 1.65, 0.3), (-1.3, 2.55, 1.3, 0.62), (-0.75, 2.62, 1.02, 0.8),
                (0.0, 2.55, 0.98, 0.82), (0.75, 2.62, 1.05, 0.8), (1.35, 2.55, 1.32, 0.68),
                (1.75, 2.32, 1.68, 0.3)], n=40)
FRONT = wc.Limb(
    [(0.42, 1.95, -0.95), SHOULDER, (0.43, 1.15, -0.95), CARPUS, (0.43, 0.4, -0.99), (0.43, 0.2, -1.03),
     (0.43, 0.035, -1.05)],
    [(0.22, 0.28), (0.25, 0.3), (0.13, 0.14), (0.095, 0.105), (0.08, 0.085), (0.095, 0.105), (0.11, 0.125)])
BACK = wc.Limb(
    [(0.44, 2.0, 1.05), HIP, (0.48, 1.35, 0.98), STIFLE, (0.48, 0.78, 1.18), (0.48, 0.55, 1.3), (0.48, 0.3, 1.23),
     (0.48, 0.035, 1.18)],
    [(0.26, 0.36), (0.3, 0.44), (0.26, 0.34), (0.16, 0.2), (0.1, 0.13), (0.09, 0.11), (0.085, 0.095),
     (0.11, 0.125)])
NECKWOOL = wc.Limb([(0, 1.85, -0.95), NECK, (0, 2.34, -1.62), (0, 2.6, -1.87)],
                   [(0.55, 0.6), (0.48, 0.52), (0.37, 0.4), (0.26, 0.28)])
FACEL = wc.Limb([(0, 2.45, -1.68), (0, 2.66, -1.94), (0, 2.62, -2.2), (0, 2.44, -2.43), (0, 2.3, -2.58)],
                [(0.22, 0.24), (0.31, 0.32), (0.26, 0.27), (0.18, 0.18), (0.15, 0.14)])
TAIL = wc.Limb([(0, 2.3, 1.42), TAIL1, TAIL2, TAIL_TIP],
               [(0.2, 0.2), (0.24, 0.2), (0.22, 0.18), (0.13, 0.12)])


def build_torso():
    g = cr.Geo()
    BODY.add(g, 1.85, WOOL, segs=44, e=2.1, cap0=0.08, cap1=0.08)
    centre = lambda v: Vector((0, 1.85, min(max(v.z, -1.0), 1.2)))  # noqa: E731
    fc.fleece(g, 0, centre, fc.surface_points(g, 0, 0.44), 0.3, 0.19)
    return g


def woolly(g, limb, s0, s1, n, segs, spacing, amp):
    fc.swept(g, limb, s0, s1, n, WOOL, segs=segs)
    isl = len(g.islands) - 1
    ref = [limb.pos(s0 + (s1 - s0) * i / 40) for i in range(41)]
    fc.fleece(g, isl, lambda v: min(ref, key=lambda p: (p - v).length), fc.surface_points(g, isl, spacing),
              spacing * 0.75, amp)


def build_head():
    g = cr.Geo()
    woolly(g, NECKWOOL, 0, 3, 18, 28, 0.3, 0.11)
    fc.swept(g, FACEL, 0, 4, 20, FACE, segs=16, cap0=0.1, cap1=0.07,
             fn=lambda s, a: MUZZLE if s >= 3.0 else None)
    for x, y, z, r in ((0.0, 2.99, -1.93, 0.19), (0.14, 2.92, -1.84, 0.16), (0.0, 2.9, -2.1, 0.13)):
        for s in ((1,) if x == 0 else (1, -1)):
            cr.ellipsoid(g, V(s, (x, y, z)), (r, r * 0.8, r), WOOL, u=10, v=6)  # wool cap
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.245, 2.73, -2.15)), (0.05, 0.065, 0.075), EYE, u=10, v=6)
        cr.ellipsoid(g, V(s, (0.285, 2.73, -2.155)), (0.022, 0.03, 0.055), BLACK, u=8, v=6)  # wide pupil
        cr.ellipsoid(g, V(s, (0.065, 2.36, -2.68)), (0.028, 0.03, 0.024), BLACK, u=8, v=4)  # nostril
        a, b = V(s, (0.24, 2.76, -1.88)), V(s, (0.82, 2.58, -1.9))
        wc.leaf(g, a, b, 0.17, 0.05, FACE, segs=12)
        wc.ear_inner(g, a, b, 0.1, 0.03, MUZZLE, 0.05)
    return g


def build_tail(s0, s1):
    g = cr.Geo()
    woolly(g, TAIL, s0, s1, 12, 16, 0.2, 0.05)
    return g


def leg(limb, side, s0, s1, n, wool_to=None, hoof=99):
    def zone(s, a):
        if wool_to is not None and s <= wool_to:
            return WOOL
        return HOOF if s >= hoof else None
    return fc.leg_part(limb, side, s0, s1, n, FACE, segs=14, fn=zone)


def build_all():
    return {
        "Torso": build_torso(), "Head": build_head(), "Tail1": build_tail(0, 2.3), "Tail2": build_tail(1.6, 3),
        "UpperLeg_FL": leg(FRONT, -1, 0, 3.6, 16, wool_to=1.75), "UpperLeg_FR": leg(FRONT, 1, 0, 3.6, 16, wool_to=1.75),
        "UpperLeg_BL": leg(BACK, -1, 0, 3.7, 16, wool_to=2.5), "UpperLeg_BR": leg(BACK, 1, 0, 3.7, 16, wool_to=2.5),
        "LowerLeg_FL": leg(FRONT, -1, 2.5, 6, 14, hoof=5.05), "LowerLeg_FR": leg(FRONT, 1, 2.5, 6, 14, hoof=5.05),
        "LowerLeg_BL": leg(BACK, -1, 2.4, 7, 18, hoof=6.2), "LowerLeg_BR": leg(BACK, 1, 2.4, 7, 18, hoof=6.2),
    }


JOINTS = fc.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)

SPECIES = wc.Species(
    name="Sheep", asset_id="creatures-sheep-v1",
    description="Sheep for village and hill pastures: thick lumpy cream fleece, dark face, ears and thin legs, "
                "amber eyes, short woolly tail; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/sheep.py",
    min_tris=100, max_tris=6000, max_total=15000, max_materials=6,
    withers_range=(2.55, 2.95), max_torso_top=2.95, ball_radius=0.05, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.6, 1.5, 3.3], "centreStuds": [0, 1.8, 0]}, hip_height=1.05,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=68.0, shoulder=SHOULDER, carpus=CARPUS,
    tip_checks=[("Head", (0, 2.19, -2.6), 0.13, MUZZLE)],
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"fleece": "Sheep_Wool body, neck, head cap, tail and upper legs",
                  "face": "Sheep_Face face, ears and legs, Sheep_Muzzle nose, Sheep_Eye eyes", "hooves": "Sheep_Hoof"},
    head_view_pad=0.08,
)
if __name__ == "__main__":
    fc.run(SPECIES, "sheep.py")
