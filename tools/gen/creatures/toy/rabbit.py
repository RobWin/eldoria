"""Wild rabbit in the faceted low-poly toy style: 12 rigid parts on the current rabbit rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/rabbit.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and root box equal assets/specs/creatures-rabbit-v1.json (checked on every run), so
the existing clips drive it. Base animal only, no accessories. Procedural, own work.
"""
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_common as tc  # noqa: E402
import toy_farm as tf  # noqa: E402

wc, cr, cc, V = tc.wc, tc.cr, tc.cc, tc.V

cc.PALETTE.update({
    "RabbitToy_Coat": ((186, 130, 82), 0.0, 0.85),
    "RabbitToy_CoatLight": ((204, 150, 100), 0.0, 0.85),
    "RabbitToy_CoatDark": ((152, 100, 62), 0.0, 0.85),  # back line, inner legs, ear backs
    "RabbitToy_Brown": ((96, 60, 40), 0.0, 0.85),  # brow, mouth
    "RabbitToy_Cream": ((246, 232, 214), 0.0, 0.85),
    "RabbitToy_CreamShade": ((226, 208, 186), 0.0, 0.85),
    "RabbitToy_White": ((255, 252, 246), 0.0, 0.8),  # scut, eye highlight
    "RabbitToy_Pink": ((236, 176, 164), 0.0, 0.85),  # inner ears
    "RabbitToy_Nose": ((206, 118, 112), 0.0, 0.7),
    "RabbitToy_Black": ((22, 15, 14), 0.0, 0.45),
})
COAT, LIGHT, DARK, BROWN = "RabbitToy_Coat", "RabbitToy_CoatLight", "RabbitToy_CoatDark", "RabbitToy_Brown"
CREAM, SHADE, WHITE = "RabbitToy_Cream", "RabbitToy_CreamShade", "RabbitToy_White"
PINK, NOSE, BLACK = "RabbitToy_Pink", "RabbitToy_Nose", "RabbitToy_Black"

# Pivots of assets/specs/creatures-rabbit-v1.json, right side (x >= 0).
ROOT_POS, NECK, TAIL1, TAIL2 = (0.0, 0.8, 0.0), (0.0, 1.0, -0.8), (0.0, 1.1, 1.18), (0.0, 1.15, 1.3)
TAIL_TIP = (0.0, 1.22, 1.45)
SHOULDER, CARPUS, HIP, STIFLE = (0.3, 0.95, -0.5), (0.3, 0.43, -0.66), (0.5, 0.95, 0.62), (0.56, 0.58, 0.1)
HALF = [(0, 0), (.1, .6), (.35, .95), (.62, 1), (.9, .55), (1, 0)]  # soft rounded half ring, unit width


def rounded(bottom, top, w):
    return tc.prof(bottom, top, [(f, w * k) for f, k in HALF])


def seated(g, tree, c, n, outline, mat, side, lift=0.008, dome=0.01):
    """toy_common.plate laid on the skull: raised until no outline point is below the surface, thick enough for no gap."""
    u, v, nn = tc.basis(n)
    c = Vector(c)
    heights = []
    for a, b in [*outline, (0, 0)]:
        hit = tree.ray_cast(c + u * a + v * b + nn, -nn, 2.0)
        if hit[0] is not None:
            heights.append(1.0 - hit[3])
    top = max(heights) + lift
    tc.plate(g, c + nn * top, n, outline, mat, top - min(heights) + 0.03, dome, side)


# --------------------------------------------------------------------------- torso
def build_torso():
    g = cr.Geo()

    def ring(bottom, top, w):
        return tc.prof(bottom, top, [(0, 0), (.06, w * .55), (.3, w * .94), (.55, w), (.8, w * .84), (.96, w * .42),
                                     (1, 0)])
    rings = [ring((-1.02, .62), (-.92, 1.16), .34), ring((-.9, .4), (-.74, 1.38), .5),
             ring((-.52, .31), (-.42, 1.47), .58), ring((-.08, .31), (-.02, 1.4), .57),
             ring((.36, .32), (.4, 1.47), .6), ring((.8, .32), (.78, 1.52), .64), ring((1.14, .4), (1.08, 1.4), .56),
             ring((1.34, .58), (1.3, 1.16), .34)]

    def colour(p, s, t):
        if s == 0:
            return SHADE
        if s == 1:
            return CREAM
        if s == 5 or (s == 4 and (p + t) % 3 == 0):
            return DARK
        return LIGHT if (2 * p + s + t) % 5 == 0 else COAT
    tc.half_loft(g, rings, colour)
    # chest ruff: pointed tufts, outer pairs first so that the long middle one lies on top
    for s in (1, -1):
        tc.clump(g, [(.3, 1.26, -.86), (.42, 1.02, -.96), (.46, .76, -.93), (.42, .5, -.8)], (.13, .19, .15), .07,
                 (.6, 0, -.8), CREAM, s)
        tc.clump(g, [(.14, 1.2, -1.0), (.2, .95, -1.1), (.22, .7, -1.06), (.2, .4, -.88)], (.13, .18, .14), .07,
                 (.3, 0, -.95), CREAM, s)
    tc.clump(g, [(0, 1.2, -1.04), (0, .92, -1.17), (0, .62, -1.1), (0, .28, -.86)], (.13, .2, .17), .08, (0, 0, -1),
             CREAM)
    return g


# --------------------------------------------------------------------------- head
EYE_C, EYE_N = (0.45, 1.65, -1.57), (0.85, 0.17, -0.5)


def build_skull(g):
    p = tc.prof
    rings = [
        p((-.84, 1.24), (-.82, 1.8), [(0, 0), (.08, .16), (.3, .27), (.52, .3), (.76, .26), (.94, .15), (1, 0)]),
        p((-1.0, 1.1), (-.96, 2.0), [(0, 0), (.05, .24), (.26, .42), (.52, .47), (.78, .4), (.95, .22), (1, 0)]),
        p((-1.24, 1.05), (-1.2, 2.1), [(0, 0), (.04, .26), (.25, .48), (.5, .53), (.78, .45), (.96, .25), (1, 0)]),
        p((-1.5, 1.08), (-1.48, 2.05), [(0, 0), (.04, .26), (.25, .46), (.5, .5), (.78, .41), (.96, .23), (1, 0)]),
        p((-1.72, 1.12), (-1.72, 1.86), [(0, 0), (.04, .24), (.28, .4), (.52, .38), (.8, .3), (.97, .18), (1, 0)]),
        p((-1.9, 1.17), (-1.9, 1.64), [(0, 0), (.06, .19), (.32, .29), (.56, .27), (.82, .2), (.97, .13), (1, 0)]),
        p((-1.97, 1.24), (-1.98, 1.57), [(0, 0), (.1, .12), (.34, .2), (.58, .19), (.82, .14), (.97, .09), (1, 0)])]

    def colour(p, s, t):
        if s == 0 or (s == 1 and p >= 1):
            return CREAM
        if s == 2 and p >= 3:
            return CREAM
        if s in (3, 4) and p >= 5:
            return CREAM
        if s == 5:
            return DARK if p <= 1 or (p == 2 and t == 0) else LIGHT
        return LIGHT if (p + s + t) % 4 == 0 else COAT
    tc.half_loft(g, rings, colour, cap1=.02)
    return BVHTree.FromPolygons(g.verts, g.faces)


def build_head():
    g = cr.Geo()
    tree = build_skull(g)
    # neck: from the back of the skull down into the body, holds the Neck pivot
    tc.half_loft(g, [rounded((-1.36, 1.3), (-.84, 1.84), .3), rounded((-1.24, 1.02), (-.62, 1.6), .38),
                     rounded((-.98, .62), (-.42, 1.28), .4)],
                 lambda p, s, t: CREAM if s <= 1 else (DARK if s == 4 else COAT))
    u, v, _n = tc.basis(EYE_N)
    for s in (1, -1):
        # cheek ruff
        tc.clump(g, [(.4, 1.56, -1.18), (.5, 1.36, -1.1), (.52, 1.16, -1.02), (.46, .98, -.94)], (.14, .2, .16), .07,
                 (.95, 0, -.3), COAT, s)
        # eye: cream lid, dark almond with highlight, short brow
        ring = [(-.15, 0), (-.105, -.125), (.015, -.165), (.12, -.115), (.155, .02), (.11, .15), (0, .195), (-.115, .13)]
        eye = [(-.115, .01), (-.085, -.09), (0, -.13), (.085, -.09), (.115, .01), (.085, .11), (0, .15), (-.085, .1)]
        dot = [(-.035, -.03), (0, -.045), (.035, -.03), (.035, .03), (0, .045), (-.035, .03)]
        brow = [(-.13, .12), (.0, .18), (.1, .14), (.115, .185), (.0, .24), (-.145, .18)]
        seated(g, tree, EYE_C, EYE_N, ring, CREAM, s, .004, .0)
        seated(g, tree, EYE_C, EYE_N, eye, BLACK, s, .03, .012)
        seated(g, tree, Vector(EYE_C) + u * .045 + v * .06, EYE_N, dot, WHITE, s, .062, .004)
        seated(g, tree, EYE_C, EYE_N, brow, BROWN, s, .02, .0)
        # ears: long upright leaves with a pink inside, slightly splayed and tilted back
        a, b, nr = Vector((.19, 1.9, -1.22)), Vector((.45, 3.02, -.86)), Vector((.3, .1, -.95)).normalized()
        d, off = b - a, nr * .024
        tc.blade(g, a, b, nr, [(0, .11), (.22, .185), (.62, .2), (.86, .12)], .0, .12, (COAT, COAT, DARK), s)
        tc.blade(g, a + d * .1 + off, a + d * .9 + off, nr, [(0, .055), (.24, .115), (.65, .13), (.87, .07)], -.012, .05,
                 (PINK,) * 3, s)
        # mouth line from the nose to the cheek
        for p0, p1 in (((0, 1.36, -2.0), (.09, 1.31, -1.985)), ((.09, 1.31, -1.985), (.19, 1.33, -1.94))):
            tc.bar(g, p0, p1, .009, BROWN, s)
    tc.plate(g, (0, 1.4, -2.0), (0, 0, -1), [(-.008, -.045), (.008, -.045), (.008, .045), (-.008, .045)], BROWN, .04, 0)
    tc.plate(g, (0, 1.49, -2.02), (0, .18, -1), [(-.085, .05), (.085, .05), (.1, .015), (.02, -.06), (-.02, -.06),
                                                (-.1, .015)], NOSE, .1, .02)
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    g = cr.Geo()
    tc.half_loft(g, [rounded((1.02, .96), (1.02, 1.26), .14), rounded((1.22, .86), (1.2, 1.36), .23),
                     rounded((1.42, .92), (1.4, 1.4), .2)], lambda p, s, t: WHITE)
    for s in (1, -1):
        tc.clump(g, [(.1, .94, 1.3), (.24, 1.06, 1.36), (.28, 1.26, 1.38), (.22, 1.5, 1.4)], (.09, .14, .12), .07,
                 (.7, 0, .7), WHITE, s)
    return g


def build_tail2():
    """Scut: a thick upright flame of white tufts around a faceted core."""
    g = cr.Geo()
    tc.half_loft(g, [rounded((1.2, 1.0), (1.2, 1.36), .17), rounded((1.42, .9), (1.38, 1.56), .29),
                     rounded((1.62, 1.0), (1.56, 1.6), .25), rounded((1.72, 1.16), (1.68, 1.46), .13)],
                 lambda p, s, t: WHITE)
    for s in (1, -1):
        tc.clump(g, [(.1, .98, 1.56), (.18, 1.2, 1.7), (.18, 1.44, 1.68), (.12, 1.7, 1.56)], (.1, .16, .14), .07,
                 (.45, 0, .9), WHITE, s)
    tc.clump(g, [(0, 1.2, 1.7), (0, 1.42, 1.74), (0, 1.66, 1.66), (0, 1.92, 1.5)], (.1, .16, .13), .08, (0, .1, 1),
             WHITE)
    return g


# --------------------------------------------------------------------------- legs
def coat(p, i, t):
    return DARK if i in (5, 6, 7) else (LIGHT if (p + i + t) % 5 == 0 else COAT)


def sock(p, i, t):
    return SHADE if i in (5, 6, 7) else CREAM


def paw(g, s, x0, x1, z0, z1, h, toe):
    """White foot block with three rounded toes in front; the sole is at y = 0."""
    r = tc.box_ring
    tc.loft(g, [r(0, x0 + .02, x1 - .02, z0, z1, .2), r(h * .5, x0, x1, z0 - .01, z1 + .02, .2),
                r(h, x0 + .03, x1 - .03, z0 + .06, z1 - .02, .25)], sock, s)
    w = (x1 - x0) / 3
    for k in range(3):
        a, b, f = x0 + k * w + .008, x0 + (k + 1) * w - .008, z0 - toe * (1.0 if k == 1 else .8)
        back = z0 + .1
        tc.loft(g, [[Vector(q) for q in ((a + .02, y, f + e), (b - .02, y, f + e), (b, y, back), (a, y, back))]
                    for y, e in ((0, .03), (h * .42, 0), (h * .86, .08))], lambda p, i, t: CREAM, s, cap1=.01)


def build_upper_front(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(1.24, .16, .5, -.74, -.32), r(1.06, .12, .64, -.86, -.2), r(.8, .11, .68, -.89, -.2, .24),
                r(.68, .11, .64, -.89, -.26),
                r(.56, .12, .6, -.88, -.32), r(.45, .135, .575, -.87, -.38), r(.34, .15, .55, -.85, -.44)], coat, s, cap0=.02, cap1=.02)
    return g


def build_lower_front(s):
    g, r = cr.Geo(), tc.box_ring
    zig = (.0, .05, -.03, .04, -.02, .05, -.03, .03)
    tc.loft(g, [r(.56, .16, .53, -.83, -.46), r(.4, .13, .575, -.88, -.43), r(.26, .13, .57, -.9, -.45, .3, zig)], coat, s)
    tc.loft(g, [r(.3, .14, .56, -.89, -.46), r(.1, .13, .57, -.92, -.46)], sock, s)
    paw(g, s, .12, .58, -.93, -.45, .19, .13)
    return g


def build_upper_back(s):
    """Big rounded haunch, the widest part of the animal."""
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(1.36, .3, .6, .36, .92), r(1.2, .24, .77, .1, 1.14), r(.94, .22, .87, -.08, 1.27, .27),
                r(.76, .21, .91, -.13, 1.3, .24), r(.6, .22, .88, -.14, 1.3, .3), r(.44, .26, .82, -.08, 1.26), r(.28, .32, .74, .1, 1.16)], coat, s,
            cap0=.03, cap1=.02)
    return g


def build_lower_back(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(.74, .38, .74, -.04, .5), r(.52, .32, .8, -.08, .84), r(.34, .31, .81, -.02, 1.1),
                r(.17, .3, .82, .06, 1.16)], coat, s, cap0=.02)
    paw(g, s, .3, .83, -.02, 1.16, .22, .17)
    return g


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg], out["LowerLeg_F" + leg] = build_upper_front(s), build_lower_front(s)
        out["UpperLeg_B" + leg], out["LowerLeg_B" + leg] = build_upper_back(s), build_lower_back(s)
    return out


JOINTS = tf.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)
SPECIES = wc.Species(
    name="Rabbit", asset_id="eldoria-creatures-rabbit-toy-v1",
    description="Wild rabbit in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/rabbit.py",
    min_tris=100, max_tris=3000, max_total=3500, max_materials=13,
    withers_range=(1.35, 1.6), max_torso_top=1.65, ball_radius=0.05, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.0, 1.0, 2.0], "centreStuds": [0, 0.8, 0]}, hip_height=0.3,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=30.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all)


def scrub_file_browser():
    """Blender stores the user's documents folder in the hidden file browser of the startup UI: overwrite it, save again."""
    for screen in bpy.data.screens:
        for area in screen.areas:
            for space in area.spaces:
                if space.type == "FILE_BROWSER" and space.params:
                    space.params.directory = b"/" * 400  # longer than any real path, so that no rest of it stays
                    space.params.directory = b"//"
    bpy.context.preferences.filepaths.save_version = 0  # no .blend1 backup next to the source
    bpy.ops.wm.save_as_mainfile(filepath=bpy.data.filepath, compress=True)


if __name__ == "__main__":
    tf.check_pivots("rabbit", JOINTS)
    tf.check_root_box("rabbit", SPECIES.root_box, SPECIES.hip_height)
    tc.run(SPECIES, "toy/rabbit.py")
    scrub_file_browser()
