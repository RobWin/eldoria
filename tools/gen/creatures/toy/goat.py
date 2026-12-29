"""Goat in the faceted low-poly toy style: 12 rigid parts on the current goat rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/goat.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and root box equal assets/specs/creatures-goat-v1.json (checked on every run), so the
existing clips drive it. Base animal only, no accessories. Procedural, own work.
"""
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_farm as tf  # noqa: E402

tc, wc, cr, cc, V = tf.tc, tf.wc, tf.cr, tf.cc, tf.V

cc.PALETTE.update({
    "ToyGoat_Coat": ((222, 184, 142), 0.0, 0.85),
    "ToyGoat_CoatLight": ((234, 202, 164), 0.0, 0.85),
    "ToyGoat_CoatDark": ((184, 140, 100), 0.0, 0.85),
    "ToyGoat_Cream": ((246, 234, 212), 0.0, 0.85),
    "ToyGoat_CreamShade": ((226, 206, 176), 0.0, 0.85),
    "ToyGoat_Horn": ((158, 120, 84), 0.0, 0.7),
    "ToyGoat_HornLight": ((200, 164, 120), 0.0, 0.7),
    "ToyGoat_HornTip": ((232, 210, 172), 0.0, 0.7),
    "ToyGoat_EarInner": ((234, 178, 152), 0.0, 0.85),
    "ToyGoat_Hoof": ((84, 58, 48), 0.0, 0.7),
    "ToyGoat_Nose": ((72, 50, 48), 0.0, 0.6),
    "ToyGoat_Black": ((18, 14, 14), 0.0, 0.45),
    "ToyGoat_White": ((255, 255, 255), 0.0, 0.4),
})
COAT, LIGHT, DARK = "ToyGoat_Coat", "ToyGoat_CoatLight", "ToyGoat_CoatDark"
CREAM, SHADE = "ToyGoat_Cream", "ToyGoat_CreamShade"
HORN, HLIGHT, HTIP = "ToyGoat_Horn", "ToyGoat_HornLight", "ToyGoat_HornTip"
EARIN, HOOF, NOSE, BLACK, WHITE = "ToyGoat_EarInner", "ToyGoat_Hoof", "ToyGoat_Nose", "ToyGoat_Black", "ToyGoat_White"

# Pivots of assets/specs/creatures-goat-v1.json, right side (x >= 0).
ROOT_POS, NECK, TAIL1, TAIL2 = (0.0, 1.9, 0.0), (0.0, 2.25, -1.0), (0.0, 2.33, 1.4), (0.0, 2.56, 1.57)
TAIL_TIP = (0.0, 2.82, 1.62)
SHOULDER, CARPUS, HIP, STIFLE = (0.35, 1.8, -0.82), (0.34, 0.82, -0.84), (0.36, 1.85, 0.98), (0.39, 1.28, 0.76)


# --------------------------------------------------------------------------- torso
def build_torso():
    g = cr.Geo()

    def ring(bottom, top, w):
        """7 half points: belly centre, belly edge, belly colour edge, flank, shoulder line, back edge, back."""
        return tc.prof(bottom, top, [(0, 0), (0.05, w * 0.5), (0.28, w * 0.93), (0.55, w), (0.8, w * 0.88),
                                     (0.96, w * 0.44), (1, 0)])
    rings = [ring((-1.3, 1.75), (-1.2, 2.35), 0.3), ring((-1.1, 1.5), (-1.0, 2.55), 0.5),
             ring((-0.5, 1.42), (-0.4, 2.58), 0.56), ring((0.2, 1.45), (0.25, 2.52), 0.5),
             ring((0.8, 1.45), (0.85, 2.52), 0.56), ring((1.3, 1.55), (1.3, 2.5), 0.46),
             ring((1.52, 1.8), (1.52, 2.42), 0.32)]

    def colour(p, s, t):
        if s <= 1:
            return CREAM if s == 0 or p < 2 or p > 3 else SHADE
        if s == 5:
            return DARK
        return LIGHT if s == 2 else COAT
    tc.half_loft(g, rings, colour)
    return g


# --------------------------------------------------------------------------- neck, head, horns
def build_neck(g):
    def ring(front, back, w):
        return tc.prof(front, back, [(0, 0), (0.05, w * 0.6), (0.24, w * 0.9), (0.55, w), (0.9, w * 0.5), (1, 0)])
    rings = [ring((-1.85, 2.82), (-1.45, 3.35), 0.26), ring((-1.72, 2.62), (-1.2, 3.2), 0.3),
             ring((-1.5, 2.35), (-0.95, 2.95), 0.36), ring((-1.3, 2.05), (-0.7, 2.7), 0.42),
             ring((-1.1, 1.8), (-0.45, 2.55), 0.45)]

    def colour(p, s, t):
        if s <= 1:
            return CREAM if p < 2 else SHADE
        return DARK if s == 4 else COAT
    tc.half_loft(g, rings, colour, cap1=0.1)


def build_skull(g):
    p = tc.prof
    rings = [
        p((-1.78, 2.78), (-1.72, 3.3), [(0, 0), (.06, .2), (.3, .3), (.55, .32), (.8, .3), (.95, .2), (1, 0)]),
        p((-1.95, 2.66), (-1.9, 3.28), [(0, 0), (.06, .22), (.3, .32), (.55, .34), (.8, .32), (.95, .21), (1, 0)]),
        p((-2.18, 2.64), (-2.12, 3.1), [(0, 0), (.07, .2), (.3, .27), (.55, .28), (.8, .25), (.95, .17), (1, 0)]),
        p((-2.38, 2.64), (-2.34, 2.96), [(0, 0), (.08, .17), (.3, .21), (.55, .21), (.8, .19), (.95, .14), (1, 0)]),
        p((-2.52, 2.65), (-2.5, 2.86), [(0, 0), (.1, .15), (.3, .17), (.55, .17), (.8, .15), (.95, .11), (1, 0)])]

    def colour(p, s, t):
        if p >= 2 and s <= 3:
            return CREAM  # muzzle
        if s <= 1:
            return SHADE
        return LIGHT if s == 5 else COAT
    tc.half_loft(g, rings, colour, cap1=0.03)


def build_face(g):
    for s in (1, -1):
        tf.eye(g, (.3, 3.03, -2.08), (.8, .12, -.58), .1, .14, BLACK, WHITE, s, dome=.05)
    # nose pad and mouth line
    tc.plate(g, (0, 2.76, -2.52), (0, .25, -1), [(-.1, .07), (.1, .07), (.12, 0), (.08, -.07), (-.08, -.07), (-.12, 0)],
             NOSE, 0.06, 0.02)
    tc.plate(g, (.05, 2.67, -2.53), (0, 0, -1), [(-.01, -.05), (.01, -.05), (.01, .05), (-.01, .05)], NOSE, .03, 0)


def build_horn(g, s):
    pts = [(.15, 3.24, -1.8), (.18, 3.5, -1.78), (.26, 3.76, -1.66), (.36, 3.93, -1.42), (.46, 3.97, -1.16),
           (.55, 3.88, -.94)]
    tc.stick(g, pts, (.12, .105, .09, .075, .055), (HORN, HORN, HLIGHT, HLIGHT, HTIP), 5, s)


def build_ear(g, s):
    a, b = Vector((.26, 3.12, -1.68)), Vector((1.08, 3.0, -1.5))
    tc.blade(g, a, b, (0, 1, .1), [(0, .2), (.4, .3), (.75, .2)], 0.04, 0.05, (LIGHT, LIGHT, COAT), s)
    off = Vector((0, .04, 0))
    tc.blade(g, a + (b - a) * .12 + off, a + (b - a) * .85 + off, (0, 1, .1), [(0, .12), (.4, .2), (.75, .12)], 0.0, 0.01,
             (EARIN,) * 3, s)


def build_head():
    g = cr.Geo()
    build_skull(g)
    build_neck(g)
    build_face(g)
    for s in (1, -1):
        build_horn(g, s)
        build_ear(g, s)
    # beard: short pointed tuft under the chin
    tc.clump(g, [(0, 2.7, -2.3), (0, 2.5, -2.28), (0, 2.28, -2.18), (0, 2.02, -2.12)], (.08, .12, .09), .06, (0, 0, -1),
             CREAM)
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    g = cr.Geo()
    tc.clump(g, [(0, 2.3, 1.3), (0, 2.38, 1.4), (0, 2.5, 1.5), (0, 2.62, 1.58), (0, 2.7, 1.62)], (.12, .14, .12, .09),
             .1, (1, 0, 0), COAT)
    tc.clump(g, [(0, 2.4, 1.4), (0, 2.5, 1.48), (0, 2.6, 1.55), (0, 2.66, 1.6)], (.06, .08, .06), .12, (0, 1, 0),
             CREAM)
    return g


def build_tail2():
    g = cr.Geo()
    tc.clump(g, [(0, 2.5, 1.5), (0, 2.58, 1.58), (0, 2.7, 1.62), (0, 2.82, 1.64), (0, 2.95, 1.66)], (.1, .12, .1, .07),
             .09, (1, 0, 0), SHADE)
    tc.clump(g, [(0, 2.56, 1.56), (0, 2.66, 1.6), (0, 2.78, 1.63), (0, 2.88, 1.65)], (.05, .06, .045), .11, (0, 1, 0),
             CREAM)
    return g


# --------------------------------------------------------------------------- legs
FRONT_KEYS = [(2.3, .06, .52, -1.2, -.5), (1.8, .12, .52, -1.14, -.55), (1.3, .17, .5, -1.1, -.6),
              (.82, .2, .46, -1.05, -.66), (.4, .21, .44, -1.04, -.68), (.38, .18, .47, -1.08, -.64),
              (0.0, .18, .47, -1.08, -.64)]
BACK_KEYS = [(2.3, .08, .6, .38, 1.5), (1.85, .1, .62, .3, 1.6), (1.45, .16, .54, .45, 1.45), (1.1, .2, .5, .62, 1.2),
             (.75, .22, .46, .82, 1.2), (.4, .22, .45, .9, 1.22), (.38, .19, .48, .86, 1.26), (0.0, .19, .48, .86, 1.26)]


def tone(y, i):
    if y < 0.39:
        return HOOF
    if y < 0.85:
        return SHADE if i in (5, 6, 7) else CREAM  # pale lower legs
    return DARK if i in (5, 6, 7) else COAT


def build_leg(keys, ys, ins, s):
    g = cr.Geo()
    tf.leg(g, keys, ys, s, tone, ins)
    return g


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    uf, lf = [2.3, 2.0, 1.7, 1.4, 1.1, .82, .67], [.97, .82, .65, .5, .4, .38, .2, 0.0]
    ub, lb = [2.3, 2.15, 2.0, 1.75, 1.5, 1.28, 1.13], [1.43, 1.28, 1.0, .8, .6, .4, .38, .2, 0.0]
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg] = build_leg(FRONT_KEYS, uf, (0,) * 6 + (.03,), s)
        out["LowerLeg_F" + leg] = build_leg(FRONT_KEYS, lf, (.03,) + (0,) * 7, s)
        out["UpperLeg_B" + leg] = build_leg(BACK_KEYS, ub, (0,) * 6 + (.03,), s)
        out["LowerLeg_B" + leg] = build_leg(BACK_KEYS, lb, (.03,) + (0,) * 8, s)
    return out


JOINTS = tf.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)

SPECIES = wc.Species(
    name="Goat", asset_id="eldoria-creatures-goat-toy-v1",
    description="Goat in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/goat.py",
    min_tris=100, max_tris=3000, max_total=3500, max_materials=12,
    withers_range=(2.45, 2.65), max_torso_top=2.65, ball_radius=0.045, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.1, 1.4, 2.7], "centreStuds": [0, 1.9, 0]}, hip_height=1.2,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=30.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all)

if __name__ == "__main__":
    tf.check_pivots("goat", JOINTS)
    tf.check_root_box("goat", SPECIES.root_box, SPECIES.hip_height)
    tc.run(SPECIES, "toy/goat.py")
