"""Deer (stag) in the faceted low-poly toy style: 12 rigid parts on the current deer rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/deer.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names and joint order equal assets/specs/creatures-deer-v1.json (checked on every run), so the
existing clips drive it. Base animal only, no saddle or other accessory. Procedural, own work.
"""
import json
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_common as tc  # noqa: E402

wc, cr, cc, V = tc.wc, tc.cr, tc.cc, tc.V

cc.PALETTE.update({
    "Toy_Coat": ((182, 108, 54), 0.0, 0.85),
    "Toy_CoatLight": ((200, 122, 62), 0.0, 0.85),
    "Toy_CoatDark": ((160, 88, 42), 0.0, 0.85),  # back line, inner legs
    "Toy_Brown": ((112, 58, 34), 0.0, 0.85),  # forehead cap, ear backs
    "Toy_Cream": ((240, 222, 204), 0.0, 0.85),
    "Toy_CreamShade": ((222, 200, 176), 0.0, 0.85),
    "Toy_Hoof": ((72, 50, 44), 0.0, 0.7),
    "Toy_Black": ((16, 12, 14), 0.0, 0.45),
    "Toy_White": ((255, 255, 255), 0.0, 0.4),
    "Toy_EarPink": ((240, 208, 196), 0.0, 0.85),
    "Toy_Antler": ((214, 156, 92), 0.0, 0.7),
    "Toy_AntlerLight": ((232, 186, 124), 0.0, 0.7),
    "Toy_AntlerTip": ((248, 220, 172), 0.0, 0.7),
    "Toy_AntlerBase": ((138, 84, 48), 0.0, 0.75),
})
COAT, LIGHT, DARK, BROWN = "Toy_Coat", "Toy_CoatLight", "Toy_CoatDark", "Toy_Brown"
CREAM, SHADE, HOOF, BLACK = "Toy_Cream", "Toy_CreamShade", "Toy_Hoof", "Toy_Black"
WHITE, PINK = "Toy_White", "Toy_EarPink"
ABASE, ANT, ALIGHT, TIP = "Toy_AntlerBase", "Toy_Antler", "Toy_AntlerLight", "Toy_AntlerTip"

# Pivots of assets/specs/creatures-deer-v1.json, right side (x >= 0).
ROOT_POS, NECK, TAIL1, TAIL2 = (0.0, 3.3, 0.0), (0.0, 4.0, -1.6), (0.0, 3.95, 2.2), (0.0, 3.9, 2.45)
TAIL_TIP = (0.0, 3.66, 2.7)
SHOULDER, CARPUS, HIP, STIFLE = (0.43, 3.55, -1.25), (0.43, 1.65, -1.22), (0.44, 3.6, 1.45), (0.48, 2.55, 0.95)


# --------------------------------------------------------------------------- torso
def build_torso():
    g = cr.Geo()

    def ring(bottom, top, w, belly=0.3, flat=0.5):
        """7 half points: belly centre, belly edge, belly colour edge, flank, shoulder line, back edge, back."""
        return tc.prof(bottom, top, [(0, 0), (0.05, w * flat), (belly, w * 0.93), (0.55, w), (0.8, w * 0.86),
                                     (0.96, w * 0.42), (1, 0)])
    rings = [ring((-2.62, 3.12), (-1.95, 3.92), 0.52), ring((-2.34, 2.56), (-1.5, 4.18), 0.8),
             ring((-1.75, 2.24), (-0.95, 4.4), 0.94), ring((-1.0, 2.15), (-0.35, 4.16), 0.88),
             ring((-0.2, 2.2), (0.35, 4.12), 0.8), ring((0.75, 2.42), (1.1, 4.25), 0.84, 0.27),
             ring((1.45, 2.56), (1.62, 4.22), 0.9), ring((1.95, 2.75), (1.98, 4.02), 0.72),
             ring((2.12, 2.82), (2.12, 3.98), 0.52), ring((2.2, 2.92), (2.2, 3.9), 0.42)]

    def colour(p, s, t):
        if p == 8:
            return CREAM  # rump patch around the tail
        if p == 7:
            return SHADE if s == 0 else COAT
        if s <= 1:
            return SHADE if s == 0 or p < 3 else CREAM
        if p <= 1 and s == 2:
            return SHADE  # chest under the ruff
        if s == 5:
            return DARK
        return COAT
    tc.half_loft(g, rings, colour)
    # Tail root: holds the Tail1 pivot, hidden inside the tail fluff.
    tc.half_loft(g, [tc.prof((1.8, 3.72), (1.8, 4.05), [(0, 0), (.4, .16), (.85, .12), (1, 0)]),
                     tc.prof((2.32, 3.76), (2.32, 4.05), [(0, 0), (.4, .13), (.85, .1), (1, 0)])],
                 lambda p, s, t: COAT if s == 2 else CREAM)
    # Lower layer of the chest ruff: big pointed tufts, outer pair first so that the middle one lies on top.
    for s in (1, -1):
        tc.clump(g, [(.44, 3.62, -2.12), (.5, 3.4, -2.24), (.58, 3.12, -2.27), (.62, 2.68, -2.1)], (.2, .34, .28), .1,
                 (.6, 0, -.8), CREAM, s)
        tc.clump(g, [(.22, 3.3, -2.4), (.28, 3.05, -2.52), (.34, 2.72, -2.36), (.36, 2.34, -2.04)], (.2, .28, .22), .1,
                 (.35, 0, -.95), CREAM, s)
    tc.clump(g, [(0, 3.7, -2.45), (0, 3.2, -2.64), (0, 2.65, -2.44), (0, 2.08, -1.94)], (.28, .42, .37), .12, (0, 0, -1),
             CREAM)
    return g


# --------------------------------------------------------------------------- head, neck, antlers
def build_neck(g):
    def ring(front, back, w):
        """6 half points from the throat (front) to the nape (back)."""
        return tc.prof(front, back, [(0, 0), (0.05, w * 0.6), (0.24, w * 0.9), (0.55, w), (0.9, w * 0.45), (1, 0)])
    rings = [ring((-2.95, 4.95), (-2.35, 5.55), 0.42), ring((-2.94, 4.6), (-2.18, 5.2), 0.5),
             ring((-2.92, 4.15), (-1.86, 4.8), 0.62), ring((-2.84, 3.66), (-1.4, 4.46), 0.76),
             ring((-2.55, 3.2), (-1.05, 4.22), 0.78)]

    def colour(p, s, t):
        if s <= 1:
            return CREAM if p < 2 else SHADE
        return DARK if s == 4 else COAT
    tc.half_loft(g, rings, colour, cap1=0.12)
    # Upper ruff layer hanging from the throat over the chest: two side tufts, the long middle one on top.
    for s in (1, -1):
        tc.clump(g, [(.3, 4.72, -2.66), (.4, 4.3, -2.78), (.46, 3.9, -2.78), (.46, 3.46, -2.62)], (.16, .31, .29), .1,
                 (.6, 0, -.8), CREAM, s)
    tc.clump(g, [(0, 4.78, -2.82), (0, 4.25, -2.97), (0, 3.75, -2.95), (0, 3.12, -2.74)], (.22, .39, .36), .12,
             (0, 0, -1), CREAM)


def build_skull(g):
    # half points: chin, chin edge, jaw line, cheek, brow, forehead edge, forehead
    p = tc.prof
    rings = [
        p((-2.32, 4.98), (-2.28, 5.5), [(0, 0), (.08, .24), (.3, .38), (.52, .42), (.74, .4), (.93, .26), (1, 0)]),
        p((-2.6, 4.72), (-2.55, 5.8), [(0, 0), (.04, .3), (.24, .5), (.5, .58), (.78, .53), (.95, .33), (1, 0)]),
        p((-2.95, 4.64), (-2.92, 5.86), [(0, 0), (.03, .3), (.24, .48), (.5, .58), (.8, .52), (.96, .32), (1, 0)]),
        p((-3.32, 4.66), (-3.3, 5.64), [(0, 0), (.03, .27), (.27, .41), (.52, .38), (.8, .31), (.98, .22), (1, 0)]),
        p((-3.62, 4.66), (-3.62, 5.42), [(0, 0), (.04, .26), (.3, .36), (.55, .33), (.8, .26), (.98, .19), (1, 0)]),
        p((-3.88, 4.68), (-3.92, 5.25), [(0, 0), (.05, .23), (.3, .32), (.55, .31), (.8, .25), (.98, .18), (1, 0)]),
        p((-3.98, 4.77), (-4.02, 5.18), [(0, 0), (.08, .17), (.3, .25), (.55, .25), (.8, .2), (.98, .15), (1, 0)])]

    def colour(p, s, t):
        if s == 0 or (s == 1 and p):
            return CREAM
        if s == 2 and (p >= 3 or (p == 2 and t == 1)):
            return CREAM
        if s == 3 and p >= 5:
            return CREAM
        if s == 5 and (p <= 1 or (p == 2 and t == 0)):
            return BROWN  # cap with a V on the forehead
        return LIGHT if s == 5 else COAT
    tc.half_loft(g, rings, colour, cap1=0.03)


EYE_C, EYE_N = (0.475, 5.33, -3.11), (0.86, 0.2, -0.47)


def build_face(g):
    u, v, n = tc.basis(EYE_N)
    c = Vector(EYE_C)
    # u points to the front of the head on the right side; left eyes are mirrored
    lid = [(-.27, -.04), (-.16, -.22), (.03, -.25), (.23, -.18), (.31, .02), (.25, .24), (.04, .31), (-.19, .22)]
    eye = [(-.22, .02), (-.16, -.14), (-.02, -.2), (.14, -.15), (.22, .01), (.16, .17), (-.01, .2), (-.16, .15)]
    lash = [(-.36, .13), (-.19, .06), (-.13, .12), (0, .16), (.13, .13), (.22, .0), (.24, .12), (.16, .23), (-.01, .27),
            (-.19, .21)]
    dot = [(-.045, -.03), (0, -.055), (.045, -.03), (.045, .035), (0, .055), (-.045, .035)]
    for s in (1, -1):
        tc.plate(g, c - n * 0.015, EYE_N, lid, CREAM, 0.1, 0.0, s)
        tc.plate(g, c, EYE_N, eye, BLACK, 0.05, 0.025, s)
        tc.plate(g, c + n * 0.008, EYE_N, lash, BROWN, 0.05, 0.0, s)
        tc.plate(g, c + n * 0.03 + u * 0.06 + v * 0.06, EYE_N, dot, WHITE, 0.03, 0.004, s)
    # nose pad: wide on top, pointed below; short line down to the mouth, mouth line along the jaw edge
    tc.plate(g, (0, 5.13, -4.05), (0, .28, -1), [(-.13, .13), (.13, .13), (.2, .05), (.16, -.05), (.05, -.13),
                                                (-.05, -.13), (-.16, -.05), (-.2, .05)], BLACK, 0.16, 0.03)
    tc.plate(g, (0, 4.94, -4.02), (0, -.1, -1), [(-.01, -.07), (.01, -.07), (.01, .07), (-.01, .07)], BROWN, .05, 0)
    mouth = [(0, 4.88, -4.025), (.14, 4.865, -4.012), (.25, 4.86, -3.985), (.32, 4.85, -3.885), (.36, 4.89, -3.62)]
    for s in (1, -1):
        for a, b in zip(mouth, mouth[1:]):
            tc.bar(g, a, b, 0.01, BROWN, s)


def build_ear(g, s):
    a, b, n = Vector((0.4, 5.5, -2.6)), Vector((1.24, 6.18, -1.95)), Vector((0.55, 0.05, -0.85)).normalized()
    d, off = b - a, n * 0.03
    tc.blade(g, a, b, n, [(0.0, 0.15), (0.32, 0.32), (0.7, 0.23)], 0.0, 0.14, (BROWN,) * 3, s)
    tc.blade(g, a + d * 0.1 + off, a + d * 0.88 + off, n, [(0.0, 0.08), (0.34, 0.22), (0.7, 0.15)], -0.02, 0.05,
             (PINK,) * 3, s)


def build_antler(g, s):
    beam = [(0.24, 5.68, -2.78), (0.42, 6.04, -2.74), (0.86, 6.4, -2.5), (1.34, 6.6, -2.12), (1.68, 6.88, -1.78),
            (1.78, 7.28, -1.66), (1.66, 7.66, -1.76), (1.34, 7.98, -2.0)]
    tc.stick(g, beam, (.2, .18, .17, .17, .155, .13, .095), (ABASE, ANT, ANT, ANT, ANT, ALIGHT, TIP), 6, s)
    for pts, rad in (
            (((.52, 6.08, -2.74), (.66, 6.36, -2.86), (.68, 6.6, -2.92), (.6, 6.86, -2.96)), (.12, .095, .06)),  # brow
            (((.95, 6.38, -2.46), (1.02, 6.52, -2.82), (1.02, 6.78, -3.04), (.94, 7.1, -3.1)), (.13, .11, .075)),
            (((1.5, 6.72, -1.98), (1.42, 7.1, -2.14), (1.22, 7.44, -2.32), (.82, 7.66, -2.5)), (.16, .135, .095)),
            (((1.74, 7.05, -1.72), (1.9, 7.24, -1.42), (1.94, 7.46, -1.28), (1.86, 7.76, -1.26)), (.12, .1, .065))):
        tc.stick(g, pts, rad, (ANT, ALIGHT, TIP), 5, s)


def build_head():
    g = cr.Geo()
    build_skull(g)
    build_neck(g)
    build_face(g)
    for s in (1, -1):
        build_ear(g, s)
        build_antler(g, s)
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    """Upper tail plume: orange root on top and one thick clump on each side."""
    g = cr.Geo()
    tc.half_loft(g, [tc.prof((1.96, 3.66), (1.96, 4.12), [(0, 0), (.35, .2), (.75, .17), (1, 0)]),
                     tc.prof((2.18, 3.45), (2.3, 4.13), [(0, 0), (.35, .3), (.75, .24), (1, 0)]),
                     tc.prof((2.3, 3.2), (2.7, 3.94), [(0, 0), (.35, .3), (.75, .24), (1, 0)]),
                     tc.prof((2.36, 3.05), (2.82, 3.5), [(0, 0), (.35, .22), (.75, .15), (1, 0)])],
                 lambda p, s, t: COAT if p == 0 and s == 2 else CREAM)
    for s in (1, -1):
        tc.clump(g, [(.16, 3.92, 2.3), (.3, 3.6, 2.5), (.38, 3.2, 2.58), (.36, 2.8, 2.56)], (.12, .24, .2), .11,
                 (.75, 0, .65), CREAM, s)
    return g


def build_tail2():
    """Lower tail plume: thick middle clump that hangs down to one point, two shorter ones beside it."""
    g = cr.Geo()
    tc.half_loft(g, [tc.prof((2.28, 3.7), (2.33, 4.07), [(0, 0), (.4, .19), (.8, .16), (1, 0)]),
                     tc.prof((2.34, 3.4), (2.72, 3.84), [(0, 0), (.4, .22), (.8, .18), (1, 0)]),
                     tc.prof((2.42, 3.0), (2.7, 3.25), [(0, 0), (.4, .2), (.8, .14), (1, 0)])],
                 lambda p, s, t: CREAM)
    tc.clump(g, [(0, 3.86, 2.6), (0, 3.55, 2.86), (0, 3.05, 2.92), (0, 2.5, 2.74)], (.13, .26, .24), .13, (0, 0, 1),
             CREAM)
    for s in (1, -1):
        tc.clump(g, [(.12, 3.6, 2.6), (.2, 3.25, 2.78), (.23, 2.95, 2.78), (.2, 2.62, 2.66)], (.1, .18, .16), .1,
                 (.4, 0, .9), CREAM, s)
    return g


# --------------------------------------------------------------------------- legs
def coat(p, i, t):
    """Inner facets are darker; i = side of box_ring."""
    return DARK if i in (5, 6, 7) else COAT


def sock(p, i, t):
    return SHADE if i in (5, 6, 7) else CREAM


ZIG = (0.0, 0.1, -0.06, 0.08, -0.04, 0.1, -0.06, 0.06)  # fur edge of the white socks


def hoof(g, s, z0, z1, top):
    """Two toes with a slit between them; the sole is at y = 0."""
    for x0, x1 in ((.25, .55), (.575, .875)):
        ring = [(x0, z0 + .06), (x1, z0 + .06), (x1, z1), (x0, z1)]
        tc.loft(g, [[Vector((x, 0.0, z)) for x, z in ring],
                    [Vector((.56 + (x - .56) * .92, top, z0 + (z1 - z0) * .24 + (z - z0) * .74)) for x, z in ring]],
                lambda p, i, t: HOOF, s)


def build_upper_front(s):
    """Shoulder and upper leg; the slanted outer edges (dy) break the flank into big triangles like the sheet."""
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(3.95, .3, .74, -1.5, -.95), r(3.6, .25, .96, -1.76, -.74, .3, (0, 0, .2, -.12, 0, 0, 0, 0)),
                r(3.1, .22, 1.09, -1.86, -.64, .22, (0, 0, -.22, .22, .1, 0, 0, 0)),
                r(2.62, .22, .99, -1.86, -.8, .32, (0, 0, .1, -.16, 0, 0, 0, 0)), r(2.25, .24, .92, -1.84, -.98),
                r(1.9, .28, .85, -1.83, -1.06), r(1.5, .29, .82, -1.8, -1.06)], coat, s)
    return g


def build_lower_front(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(1.86, .23, .9, -1.88, -.98, .26, ZIG), r(1.5, .235, .88, -1.82, -.99), r(1.25, .25, .86, -1.72, -1.02),
                r(1.0, .265, .84, -1.63, -1.03), r(.36, .26, .85, -1.64, -1.11)], sock, s, cap0=0.03)
    hoof(g, s, -1.8, -1.19, .4)
    return g


def build_upper_back(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(4.02, .3, .7, 1.15, 1.75), r(3.8, .24, .86, .92, 1.94, .3, (0, 0, .1, -.08, 0, 0, 0, 0)),
                r(3.5, .21, 1.0, .76, 2.04, .28, (0, 0, -.12, .14, .05, 0, 0, 0)),
                r(3.15, .2, 1.09, .7, 2.1, .24, (0, 0, .1, -.2, -.1, 0, 0, 0)),
                r(2.85, .2, 1.02, .73, 2.12, .3, (0, 0, -.1, .02, 0, 0, 0, 0)), r(2.6, .22, .95, .8, 2.1),
                r(2.4, .26, .88, .95, 2.08)], coat, s, cap0=.03, cap1=.03)
    return g


def build_lower_back(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(2.82, .28, .9, .8, 1.6), r(2.55, .25, .94, .81, 2.08), r(2.2, .26, .9, 1.22, 2.2),
                r(1.85, .27, .86, 1.62, 2.36)], coat, s, cap0=.02, cap1=.1)
    tc.loft(g, [r(1.98, .25, .9, 1.52, 2.4, .28, ZIG), r(1.62, .25, .88, 1.81, 2.44), r(1.05, .265, .85, 1.92, 2.43),
                r(.36, .26, .85, 1.97, 2.47)], sock, s, cap0=.0)
    hoof(g, s, 1.9, 2.47, .4)
    return g


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg], out["LowerLeg_F" + leg] = build_upper_front(s), build_lower_front(s)
        out["UpperLeg_B" + leg], out["LowerLeg_B" + leg] = build_upper_back(s), build_lower_back(s)
    return out


JOINTS = [("Root", "HumanoidRootPart", "Torso", ROOT_POS), ("Neck", "Torso", "Head", NECK),
          ("Tail1", "Torso", "Tail1", TAIL1), ("Tail2", "Tail1", "Tail2", TAIL2)]
for _name, _parent, _part, _pos in (("Shoulder_F", "Torso", "UpperLeg_F", SHOULDER), ("Hip_B", "Torso", "UpperLeg_B", HIP),
                                    ("Knee_F", "UpperLeg_F", "LowerLeg_F", CARPUS),
                                    ("Knee_B", "UpperLeg_B", "LowerLeg_B", STIFLE)):
    JOINTS += [(_name + e, _parent if _parent == "Torso" else _parent + e, _part + e, tuple(V(k, _pos)))
               for e, k in (("L", -1), ("R", 1))]

SPECIES = wc.Species(
    name="Deer", asset_id="eldoria-creatures-deer-toy-v1",
    description="Stag in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/deer.py",
    min_tris=100, max_tris=3000, max_total=3500, max_materials=13,
    withers_range=(4.2, 4.5), max_torso_top=4.75, ball_radius=0.07, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.3, 2.0, 4.4], "centreStuds": [0, 3.3, 0]}, hip_height=2.3,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=45.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all)


def check_pivots():
    """The clips only fit when every joint equals the current deer spec."""
    spec = json.loads((wc.REPO / "assets/specs/creatures-deer-v1.json").read_text(encoding="utf-8"))
    old = [(j["name"], j["parentPart"].removeprefix("Deer_"), j["childPart"].removeprefix("Deer_"),
            tuple(j["positionStuds"])) for j in spec["joints"]]
    worst = max(abs(a - b) for o, n in zip(old, JOINTS) for a, b in zip(o[3], n[3]))
    if [o[:3] for o in old] != [n[:3] for n in JOINTS] or worst > 1e-6:
        raise SystemExit(f"joints differ from creatures-deer-v1.json (largest deviation {worst})")
    print(f"PIVOTS equal to creatures-deer-v1.json, largest deviation {worst}")


if __name__ == "__main__":
    check_pivots()
    tc.run(SPECIES, "toy/deer.py")
