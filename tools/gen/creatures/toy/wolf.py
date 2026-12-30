"""Forest wolf (Waldwolf) in the faceted low-poly toy style: 12 rigid parts on the current wolf rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/wolf.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and root box equal assets/specs/creatures-wolf-v1.json (checked on every run), so the
existing clips drive it. Hostile look: low brows, yellow eyes, fangs, layered mane, dark claws. Base animal only, no
accessories. Procedural, own work.
"""
import math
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
    "WolfToy_Dark": ((78, 74, 82), 0.0, 0.85),  # back, mane top, ears
    "WolfToy_Mid": ((108, 103, 108), 0.0, 0.85),
    "WolfToy_Light": ((150, 142, 138), 0.0, 0.85),
    "WolfToy_Beige": ((208, 190, 168), 0.0, 0.85),
    "WolfToy_BeigeShade": ((182, 162, 142), 0.0, 0.85),
    "WolfToy_Black": ((34, 30, 33), 0.0, 0.5),  # nose, claws, lids, lips
    "WolfToy_Eye": ((255, 186, 16), 0.0, 0.4),
    "WolfToy_Ear": ((168, 92, 80), 0.0, 0.85),
    "WolfToy_Tooth": ((244, 236, 218), 0.0, 0.5),
})
DARK, MID, LIGHT, BEIGE, SHADE = ("WolfToy_Dark", "WolfToy_Mid", "WolfToy_Light", "WolfToy_Beige",
                                  "WolfToy_BeigeShade")
BLACK, EYE, EAR, TOOTH = "WolfToy_Black", "WolfToy_Eye", "WolfToy_Ear", "WolfToy_Tooth"

# Pivots of assets/specs/creatures-wolf-v1.json, right side (x >= 0).
ROOT_POS, NECK, TAIL1, TAIL2 = (0.0, 2.3, 0.0), (0.0, 3.0, -1.55), (0.0, 3.02, 2.08), (0.0, 2.66, 2.84)
TAIL_TIP = (0.0, 2.26, 3.78)
SHOULDER, CARPUS, HIP, STIFLE = (0.47, 2.62, -1.22), (0.47, 1.17, -1.18), (0.43, 2.66, 1.36), (0.47, 1.74, 0.98)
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


# --------------------------------------------------------------------------- fur
def tuft(g, base, d, length, width, normal, mats, side=1):
    """One pointed, ridged fur leaf (14 triangles); mats: the two front halves and the back."""
    a = Vector(base)
    tc.blade(g, a, a + Vector(d).normalized() * length, normal, [(0, width * .7), (.38, width)], width * .32, width * .3,
             mats, side)


def fur_mats(deg, k):
    """Colour of a mane tuft by its angle from the back line (0) to the throat (180)."""
    if deg < 42:
        return (DARK, MID, DARK) if k % 2 else (MID, DARK, DARK)
    if deg < 78:
        return (MID, LIGHT, MID)
    if deg < 112:
        return (LIGHT, BEIGE, LIGHT)
    return (BEIGE, SHADE, SHADE)


def collar(g, z, cy, rx, ry, angles, length, width, flare=.3):
    """Row of tufts around the neck or back: they point backwards on top and hang down at the throat."""
    for k, deg in enumerate(angles):
        a = math.radians(deg)
        n = Vector((math.sin(a), math.cos(a), 0))
        t = min(1.0, max(0.0, (deg - 45) / 95))
        d = Vector((0, -.1, 1)).lerp(Vector((0, -1, .2)), t).normalized() + n * flare
        base = Vector((rx * math.sin(a), cy + ry * math.cos(a), z - .25 * t))
        for s in ((1, -1) if 0 < deg < 180 else (1,)):
            tuft(g, base, d, length, width, n + Vector((0, 0, -.35)), fur_mats(deg, k), s)


# --------------------------------------------------------------------------- torso
def build_torso():
    g = cr.Geo()

    def ring(bottom, top, w):
        return tc.prof(bottom, top, [(0, 0), (.06, w * .5), (.3, w * .9), (.58, w), (.82, w * .82), (.96, w * .4), (1, 0)])
    rings = [ring((-2.08, 2.35), (-1.95, 3.1), .42), ring((-1.85, 1.95), (-1.6, 3.34), .66),
             ring((-1.3, 1.82), (-1.1, 3.43), .76), ring((-.6, 1.9), (-.5, 3.38), .72), ring((.2, 2.12), (.2, 3.26), .62),
             ring((.9, 2.24), (.9, 3.28), .62), ring((1.5, 2.22), (1.45, 3.37), .68), ring((1.92, 2.42), (1.9, 3.3), .54),
             ring((2.16, 2.62), (2.14, 3.2), .34)]

    def colour(p, s, t):
        if s <= 1:
            return SHADE if s == 0 else BEIGE
        if s == 2:
            return LIGHT if t == p % 2 else (BEIGE if p < 5 else MID)
        if s == 3:
            return MID
        return DARK if s == 5 or (p + t) % 3 else MID
    tc.half_loft(g, rings, colour)
    collar(g, -1.35, 2.75, .62, .72, (0, 30, 60, 92, 124), .95, .28, .5)
    collar(g, -.72, 2.72, .6, .68, (16, 46, 76), .85, .26, .36)
    collar(g, -.1, 2.68, .52, .62, (0, 32), .8, .24, .2)
    collar(g, .55, 2.66, .5, .62, (18,), .75, .22, .18)
    collar(g, 1.1, 2.68, .5, .68, (0, 36), .75, .22, .16)
    # chest bib between the front legs
    tuft(g, (0, 2.6, -2.0), (0, -1, .28), .95, .3, (0, 0, -1), (BEIGE, SHADE, SHADE))
    for s in (1, -1):
        tuft(g, (.3, 2.62, -1.92), (.05, -1, .25), .8, .25, (.4, 0, -.9), (BEIGE, SHADE, SHADE), s)
    return g


# --------------------------------------------------------------------------- head
EYE_C, EYE_N = (0.42, 3.74, -2.9), (0.74, 0.22, -0.63)


def build_skull(g):
    p = tc.prof
    rings = [
        p((-2.08, 3.02), (-2.03, 4.0), [(0, 0), (.08, .24), (.3, .42), (.52, .48), (.76, .42), (.94, .24), (1, 0)]),
        p((-2.4, 2.94), (-2.35, 4.17), [(0, 0), (.05, .28), (.28, .5), (.52, .57), (.78, .5), (.95, .3), (1, 0)]),
        p((-2.74, 2.97), (-2.7, 4.1), [(0, 0), (.05, .27), (.28, .46), (.54, .53), (.8, .47), (.96, .28), (1, 0)]),
        p((-3.0, 3.02), (-2.99, 3.86), [(0, 0), (.05, .23), (.28, .36), (.54, .38), (.84, .34), (.97, .2), (1, 0)]),
        p((-3.2, 3.05), (-3.22, 3.66), [(0, 0), (.05, .2), (.28, .29), (.54, .27), (.84, .21), (.97, .14), (1, 0)]),
        p((-3.56, 3.07), (-3.58, 3.56), [(0, 0), (.06, .16), (.3, .24), (.56, .22), (.84, .17), (.97, .11), (1, 0)]),
        p((-3.78, 3.12), (-3.82, 3.51), [(0, 0), (.08, .12), (.32, .19), (.56, .18), (.84, .13), (.97, .09), (1, 0)])]

    def colour(p, s, t):
        if s == 0:
            return SHADE
        if s <= 2:
            return BEIGE
        if s == 3:
            return BEIGE if p >= 3 else LIGHT
        if s == 4:
            return LIGHT if p >= 4 else (MID if t == p % 2 else DARK)
        return MID if p >= 3 else DARK
    tc.half_loft(g, rings, colour, cap1=.02)
    return BVHTree.FromPolygons(g.verts, g.faces)


def build_face(g, tree):
    u, v, _n = tc.basis(EYE_N)
    c = Vector(EYE_C)
    # u points to the front: the inner corner is low, the outer corner high, under a heavy slanted brow
    lid = [(-.24, .1), (-.13, -.06), (.05, -.13), (.24, -.12), (.17, .03), (.0, .12), (-.14, .16)]
    eye = [(-.16, .06), (-.08, -.04), (.05, -.09), (.17, -.085), (.12, .01), (-.02, .08), (-.1, .1)]
    pupil = [(-.03, .0), (.005, -.075), (.04, .0), (.005, .06)]
    brow = [(-.3, .13), (-.05, .08), (.26, -.06), (.27, .03), (.1, .17), (-.26, .28)]
    for s in (1, -1):
        seated(g, tree, c, EYE_N, lid, BLACK, s, .004, .0)
        seated(g, tree, c, EYE_N, eye, EYE, s, .024, .01)
        seated(g, tree, c + u * .02, EYE_N, pupil, BLACK, s, .05, .004)
        seated(g, tree, c, EYE_N, brow, DARK, s, .05, .03)
        # lips and fangs
        lips = [(0, 3.22, -3.83), (.1, 3.2, -3.82), (.19, 3.22, -3.75), (.245, 3.2, -3.56), (.3, 3.21, -3.2),
                (.375, 3.3, -2.98)]
        for a, b in zip(lips, lips[1:]):
            tc.bar(g, a, b, .014, BLACK, s)
        for a, b, r in (((.175, 3.24, -3.7), (.2, 3.04, -3.73), .062), ((.235, 3.23, -3.45), (.255, 3.09, -3.46), .05)):
            tc.stick(g, [a, b], (r,), (TOOTH,), 4, s)
        # pointed ears with a red-brown inside
        a, b, nr = Vector((.32, 3.98, -2.42)), Vector((.52, 4.64, -2.22)), Vector((.38, .12, -.92)).normalized()
        d, off = b - a, nr * .03
        tc.blade(g, a, b, nr, [(0, .24), (.4, .22)], .0, .16, (DARK, MID, DARK), s)
        tc.blade(g, a + d * .12 + off, a + d * .86 + off, nr, [(0, .14), (.4, .13)], -.012, .05, (EAR,) * 3, s)
        # cheek ruff
        for base, d, ln, w, m in (
                ((.46, 3.82, -2.5), (.5, -.05, .9), .62, .17, (MID, LIGHT, MID)),
                ((.5, 3.52, -2.58), (.55, -.3, .85), .68, .2, (LIGHT, BEIGE, LIGHT)),
                ((.44, 3.24, -2.62), (.42, -.65, .7), .66, .2, (BEIGE, SHADE, SHADE)),
                ((.24, 3.06, -2.66), (.18, -.9, .45), .6, .19, (BEIGE, SHADE, SHADE))):
            tuft(g, base, d, ln, w, (.85, .1, -.5), m, s)
    tc.plate(g, (0, 3.45, -3.86), (0, .3, -1), [(-.09, .08), (.09, .08), (.14, .02), (.1, -.05), (.03, -.09), (-.03, -.09),
                                               (-.1, -.05), (-.14, .02)], BLACK, .14, .035)


def build_head():
    g = cr.Geo()
    tree = build_skull(g)
    build_face(g, tree)
    # neck, holds the Neck pivot
    tc.half_loft(g, [rounded((-2.42, 3.02), (-2.2, 4.02), .46), rounded((-2.2, 2.66), (-1.78, 3.98), .6),
                     rounded((-1.95, 2.36), (-1.3, 3.7), .68), rounded((-1.55, 2.2), (-.95, 3.36), .58)],
                 lambda p, s, t: BEIGE if s <= 1 else (MID if s == 2 else DARK))
    collar(g, -2.14, 3.42, .5, .6, (0, 34, 66, 98, 130), .8, .22, .34)
    collar(g, -1.76, 3.14, .62, .72, (17, 50, 82, 114, 146), .92, .27, .44)
    tuft(g, (0, 2.98, -2.42), (0, -1, .3), .9, .25, (0, 0, -1), (BEIGE, SHADE, SHADE))
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    g = cr.Geo()
    tc.half_loft(g, [rounded((1.9, 2.84), (2.0, 3.18), .17), rounded((2.25, 2.6), (2.42, 3.12), .28),
                     rounded((2.6, 2.38), (2.86, 2.96), .34), rounded((2.88, 2.3), (3.1, 2.76), .27)],
                 lambda p, s, t: DARK if s >= 3 else (MID if s == 2 else LIGHT))
    for s in (1, -1):
        tuft(g, (.2, 2.84, 2.3), (.25, -.55, .9), .85, .2, (1, .3, 0), (MID, LIGHT, MID), s)
        tuft(g, (.12, 2.6, 2.4), (.2, -.8, .75), .75, .19, (1, -.2, -.2), (LIGHT, BEIGE, LIGHT), s)
    tuft(g, (0, 3.08, 2.3), (0, -.32, .95), .8, .2, (0, 1, .3), (DARK, MID, DARK))
    return g


def build_tail2():
    """Bushy lower tail, grey on top, long beige tufts that hang to one point."""
    g = cr.Geo()
    tc.half_loft(g, [rounded((2.62, 2.42), (2.76, 2.88), .24), rounded((2.92, 2.08), (3.2, 2.74), .36),
                     rounded((3.28, 1.82), (3.56, 2.46), .33), rounded((3.56, 1.68), (3.8, 2.12), .2)],
                 lambda p, s, t: (MID if p else DARK) if s >= 3 and p < 2 else (LIGHT if p == 0 else BEIGE), cap1=.12)
    for s in (1, -1):
        tuft(g, (.22, 2.56, 3.0), (.22, -.6, .85), .95, .22, (1, .4, 0), (LIGHT, BEIGE, LIGHT), s)
        tuft(g, (.2, 2.22, 3.05), (.16, -.75, .75), .9, .22, (1, -.1, -.2), (BEIGE, SHADE, SHADE), s)
        tuft(g, (.16, 2.12, 3.45), (.05, -.65, .8), .75, .18, (1, .2, .2), (BEIGE, SHADE, SHADE), s)
    tuft(g, (0, 2.62, 3.15), (0, -.6, .85), .95, .22, (0, .8, .6), (MID, LIGHT, MID))
    tuft(g, (0, 2.1, 3.5), (0, -.62, .8), .85, .2, (0, .8, .6), (BEIGE, SHADE, SHADE))
    return g


# --------------------------------------------------------------------------- legs
ZIG = (0.0, 0.12, -0.08, 0.1, -0.06, 0.12, -0.08, 0.06)


def tone(fur):
    """Grey fur on the first `fur` ring pairs, beige below; inner sides darker."""
    def colour(p, i, t):
        inner = i in (5, 6, 7)
        if p < fur:
            return DARK if inner or (p + i + t) % 3 == 0 else MID
        return SHADE if inner else BEIGE
    return colour


def paw(g, s, x0, x1, z0, z1, h, toe):
    """Broad paw block with three toes and dark claws; the sole is at y = 0."""
    r = tc.box_ring
    tc.loft(g, [r(0, x0 + .03, x1 - .03, z0, z1, .22), r(h * .5, x0, x1, z0 - .02, z1 + .02, .22),
                r(h, x0 + .05, x1 - .05, z0 + .08, z1 - .03, .28)], lambda p, i, t: SHADE if i in (5, 6, 7) else BEIGE, s)
    w = (x1 - x0) / 3
    for k in range(3):
        a, b, f = x0 + k * w + .012, x0 + (k + 1) * w - .012, z0 - toe * (1.0 if k == 1 else .75)
        tc.loft(g, [[Vector(q) for q in ((a + .03, y, f + e), (b - .03, y, f + e), (b, y, z0 + .12), (a, y, z0 + .12))]
                    for y, e in ((0, .04), (h * .45, 0), (h * .88, .12))], lambda p, i, t: BEIGE, s, cap1=.02)
        m = (a + b) / 2
        tc.stick(g, [(m, h * .42, f + .06), (m, h * .34, f - .07), (m, .012, f - .17)], (.07, .058), (BLACK, BLACK), 4, s)


def build_upper_front(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(3.06, .3, .74, -1.58, -.86), r(2.72, .2, .93, -1.74, -.68, .28, (0, 0, .1, -.1, 0, 0, 0, 0)),
                r(2.25, .18, .96, -1.7, -.66, .26, (0, 0, -.12, .12, 0, 0, 0, 0)), r(1.8, .19, .87, -1.58, -.78, .3, ZIG),
                r(1.35, .22, .78, -1.5, -.88), r(1.0, .25, .74, -1.44, -.94)], tone(3), s, cap0=.03, cap1=.03)
    tuft(g, (.55, 2.0, -.82), (.05, -.75, .6), .6, .2, (1, 0, .4), (MID, LIGHT, MID), s)
    return g


def build_lower_front(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(1.36, .25, .74, -1.45, -.92), r(1.12, .2, .8, -1.52, -.85), r(.72, .22, .77, -1.52, -.9),
                r(.26, .2, .79, -1.58, -.9)], tone(0), s, cap0=.03)
    paw(g, s, .16, .84, -1.68, -.9, .34, .2)
    return g


def build_upper_back(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(3.12, .28, .66, 1.0, 1.8), r(2.82, .2, .86, .72, 2.02, .28, (0, 0, .1, -.08, 0, 0, 0, 0)),
                r(2.35, .17, .93, .56, 2.04, .26, (0, 0, -.12, .14, 0, 0, 0, 0)), r(1.95, .18, .88, .55, 1.88, .3, ZIG),
                r(1.62, .21, .8, .6, 1.62), r(1.4, .25, .74, .68, 1.5)], tone(3), s, cap0=.03, cap1=.03)
    tuft(g, (.5, 2.25, 1.88), (.05, -.85, .5), .7, .22, (.6, 0, .8), (MID, LIGHT, MID), s)
    return g


def build_lower_back(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(1.94, .28, .72, .74, 1.4), r(1.68, .22, .8, .66, 1.62), r(1.3, .22, .78, .92, 1.88),
                r(.95, .23, .76, 1.26, 2.0), r(.6, .23, .76, 1.34, 1.92), r(.26, .21, .78, 1.26, 1.88)], tone(0), s, cap0=.03)
    paw(g, s, .17, .83, 1.14, 1.88, .34, .2)
    return g


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg], out["LowerLeg_F" + leg] = build_upper_front(s), build_lower_front(s)
        out["UpperLeg_B" + leg], out["LowerLeg_B" + leg] = build_upper_back(s), build_lower_back(s)
    return out


JOINTS = tf.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)
SPECIES = wc.Species(
    name="Wolf", asset_id="eldoria-creatures-wolf-toy-v1",
    description="Forest wolf in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/wolf.py",
    min_tris=100, max_tris=3000, max_total=3500, max_materials=13,
    withers_range=(3.2, 3.45), max_torso_top=4.0, ball_radius=0.07, root_pos=ROOT_POS,
    root_box={"sizeStuds": [2.2, 2.0, 4.6], "centreStuds": [0, 2.3, 0]}, hip_height=1.3,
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
    tf.check_pivots("wolf", JOINTS)
    tf.check_root_box("wolf", SPECIES.root_box, SPECIES.hip_height)
    tc.run(SPECIES, "toy/wolf.py")
    scrub_file_browser()
