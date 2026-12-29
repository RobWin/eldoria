"""Roe deer doe in the faceted low-poly toy style: 12 rigid parts on the current roe rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/roedeer.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and root box equal assets/specs/creatures-roedeer-v1.json (checked on every run), so
the existing clips drive it. Shapes are written in stag studs and scaled by K like the current roe: slimmer body, neck
and legs than toy/deer.py, no antlers, no ruff, bigger ears, short dark muzzle, short white tail. Procedural, own work.
"""
import importlib.util
import json
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import toy_common as tc  # noqa: E402

# By file path: `import deer` could find the fur-era generator of the same name in the parent folder.
_loader = importlib.util.spec_from_file_location("toy_deer", HERE / "deer.py")
D = importlib.util.module_from_spec(_loader)
_loader.loader.exec_module(D)

wc, cr, cc = tc.wc, tc.cr, tc.cc
K = 0.62  # uniform scale from the stag, as in creatures-roedeer-v1

cc.PALETTE.update({
    "ToyRoe_Coat": ((204, 122, 62), 0.0, 0.85),
    "ToyRoe_CoatLight": ((220, 142, 78), 0.0, 0.85),
    "ToyRoe_CoatDark": ((176, 98, 48), 0.0, 0.85),  # back line, inner legs
    "ToyRoe_Brown": ((112, 62, 38), 0.0, 0.85),  # muzzle, ear backs, lashes
    "ToyRoe_Cream": ((246, 226, 198), 0.0, 0.85),
    "ToyRoe_CreamShade": ((228, 202, 168), 0.0, 0.85),
    "ToyRoe_Rump": ((252, 246, 236), 0.0, 0.85),  # rump patch, tail
    "ToyRoe_Hoof": ((72, 50, 44), 0.0, 0.7),
    "ToyRoe_Black": ((16, 12, 14), 0.0, 0.45),
    "ToyRoe_White": ((255, 255, 255), 0.0, 0.4),
    "ToyRoe_EarInner": ((244, 206, 184), 0.0, 0.85),
})
COAT, LIGHT, DARK, BROWN = "ToyRoe_Coat", "ToyRoe_CoatLight", "ToyRoe_CoatDark", "ToyRoe_Brown"
CREAM, SHADE, RUMP, HOOF = "ToyRoe_Cream", "ToyRoe_CreamShade", "ToyRoe_Rump", "ToyRoe_Hoof"
EARIN = "ToyRoe_EarInner"
REMAP = {"Toy_Brown": BROWN, "Toy_Cream": CREAM, "Toy_Black": "ToyRoe_Black", "Toy_White": "ToyRoe_White",
         "Toy_Hoof": HOOF}


def sc(p):
    return tuple(c * K for c in p)


ROOT_POS, NECK, TAIL1, TAIL2, TAIL_TIP = (sc(p) for p in (D.ROOT_POS, D.NECK, D.TAIL1, D.TAIL2, D.TAIL_TIP))
SHOULDER, CARPUS = sc(D.SHOULDER), sc(D.CARPUS)
JOINTS = [(n, p, c, sc(pos)) for n, p, c, pos in D.JOINTS]


# --------------------------------------------------------------------------- torso
def build_torso():
    g = cr.Geo()

    def ring(bottom, top, w, belly=0.28):
        """7 half points: belly centre, belly edge, belly colour edge, flank, shoulder line, back edge, back."""
        return tc.prof(bottom, top, [(0, 0), (0.05, w * .5), (belly, w * .92), (0.55, w), (0.8, w * 0.85),
                                     (0.96, w * 0.42), (1, 0)])
    rings = [ring((-2.5, 3.1), (-1.95, 3.88), 0.4), ring((-2.3, 2.7), (-1.55, 4.12), 0.62),
             ring((-1.75, 2.42), (-0.95, 4.32), 0.76), ring((-1.0, 2.38), (-0.35, 4.16), 0.74),
             ring((-0.2, 2.46), (0.35, 4.1), 0.68), ring((0.75, 2.68), (1.1, 4.22), 0.72, .25),
             ring((1.45, 2.78), (1.62, 4.2), 0.78), ring((1.93, 2.88), (1.96, 4.04), 0.66),
             ring((2.12, 2.96), (2.12, 3.98), 0.5), ring((2.2, 3.05), (2.2, 3.9), 0.4)]

    def colour(p, s, t):
        if p >= 7:
            return RUMP if s < 5 else COAT  # round white patch behind the hips
        if s == 0 or (s == 1 and p > 1):
            return SHADE if s == 0 else CREAM
        if p <= 1 and s <= 2:
            return CREAM  # bib between the front legs
        return DARK if s == 5 else COAT
    tc.half_loft(g, rings, colour)
    # Tail root: holds the Tail1 pivot, hidden inside the tail fluff.
    tc.half_loft(g, [tc.prof((1.8, 3.72), (1.8, 4.05), [(0, 0), (.4, .16), (.85, .12), (1, 0)]),
                     tc.prof((2.32, 3.76), (2.32, 4.05), [(0, 0), (.4, .13), (.85, .1), (1, 0)])],
                 lambda p, s, t: COAT if s == 2 else RUMP)
    return g


# --------------------------------------------------------------------------- head and neck
def build_neck(g):
    def ring(front, back, w):
        """6 half points from the throat (front) to the nape (back)."""
        return tc.prof(front, back, [(0, 0), (0.05, w * 0.55), (0.24, w * 0.9), (0.55, w), (0.9, w * 0.45), (1, 0)])
    rings = [ring((-2.86, 4.95), (-2.32, 5.5), 0.35), ring((-2.8, 4.6), (-2.14, 5.14), 0.38),
             ring((-2.72, 4.2), (-1.86, 4.72), 0.44), ring((-2.62, 3.72), (-1.45, 4.36), 0.54),
             ring((-2.42, 3.2), (-1.1, 4.16), 0.6)]

    def colour(p, s, t):
        if s <= 1:
            return CREAM  # throat stripe that runs into the bib
        return DARK if s == 4 else COAT
    tc.half_loft(g, rings, colour, cap1=0.12)


def build_skull(g):
    # half points: chin, chin edge, jaw line, cheek, brow, forehead edge, forehead; shorter muzzle than the stag
    p = tc.prof
    rings = [
        p((-2.32, 4.98), (-2.28, 5.5), [(0, 0), (.08, .24), (.3, .38), (.52, .42), (.74, .4), (.93, .26), (1, 0)]),
        p((-2.6, 4.74), (-2.55, 5.8), [(0, 0), (.04, .3), (.24, .5), (.5, .58), (.78, .54), (.95, .34), (1, 0)]),
        p((-2.95, 4.66), (-2.92, 5.88), [(0, 0), (.03, .3), (.24, .48), (.5, .58), (.8, .52), (.96, .33), (1, 0)]),
        p((-3.3, 4.68), (-3.28, 5.62), [(0, 0), (.03, .26), (.27, .4), (.52, .38), (.8, .31), (.98, .21), (1, 0)]),
        p((-3.55, 4.7), (-3.55, 5.38), [(0, 0), (.04, .23), (.3, .32), (.55, .3), (.8, .24), (.98, .17), (1, 0)]),
        p((-3.75, 4.72), (-3.78, 5.23), [(0, 0), (.05, .2), (.3, .28), (.55, .27), (.8, .22), (.98, .16), (1, 0)]),
        p((-3.84, 4.8), (-3.88, 5.16), [(0, 0), (.08, .15), (.3, .22), (.55, .22), (.8, .18), (.98, .13), (1, 0)])]

    def colour(p, s, t):
        if s == 0 or (s == 1 and p) or (s == 2 and p >= 3):
            return CREAM
        if p >= 4 and s >= 3:
            return BROWN  # short dark muzzle
        return LIGHT if s == 5 else COAT
    tc.half_loft(g, rings, colour, cap1=0.03)


def build_face(g):
    """Stag eyes, nose and mouth, pulled back to the shorter muzzle."""
    f = cr.Geo()
    D.build_face(f)
    for v in f.verts:
        if v.z < -3.4:
            v.x, v.z = v.x * .88, -3.4 + (v.z + 3.4) * .77
    f.mats = [REMAP[m] for m in f.mats]
    k, n = len(g.verts), len(g.faces)
    g.verts += f.verts
    g.faces += [[i + k for i in q] for q in f.faces]
    g.mats += f.mats
    g.islands += [(a + n, b + n) for a, b in f.islands]


def build_ear(g, s):
    a, b, n = Vector((0.34, 5.5, -2.62)), Vector((1.3, 6.62, -2.1)), Vector((0.5, 0.0, -0.87)).normalized()
    d, off = b - a, n * 0.03
    tc.blade(g, a, b, n, [(0.0, 0.16), (0.36, 0.37), (0.7, 0.28)], 0.0, 0.14, (BROWN,) * 3, s)
    tc.blade(g, a + d * 0.1 + off, a + d * 0.88 + off, n, [(0.0, 0.09), (0.36, 0.26), (0.7, 0.18)], -0.02, 0.05,
             (EARIN,) * 3, s)


def build_head():
    g = cr.Geo()
    build_skull(g)
    build_neck(g)
    build_face(g)
    for s in (1, -1):
        build_ear(g, s)
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    """Short upturned puff, first half."""
    g = cr.Geo()
    tc.half_loft(g, [tc.prof((1.98, 3.72), (1.98, 4.1), [(0, 0), (.35, .17), (.75, .14), (1, 0)]),
                     tc.prof((2.2, 3.58), (2.26, 4.14), [(0, 0), (.35, .25), (.75, .2), (1, 0)]),
                     tc.prof((2.42, 3.52), (2.56, 4.08), [(0, 0), (.35, .24), (.75, .2), (1, 0)]),
                     tc.prof((2.52, 3.56), (2.68, 3.94), [(0, 0), (.35, .16), (.75, .13), (1, 0)])],
                 lambda p, s, t: COAT if p == 0 and s == 2 else RUMP)
    for s in (1, -1):
        tc.clump(g, [(.12, 3.98, 2.26), (.22, 3.76, 2.44), (.25, 3.52, 2.5), (.2, 3.28, 2.48)], (.1, .18, .14), .09,
                 (.75, 0, .65), RUMP, s)
    return g


def build_tail2():
    """Second half: middle clump with a blunt tip and two small ones beside it."""
    g = cr.Geo()
    tc.half_loft(g, [tc.prof((2.32, 3.72), (2.34, 4.06), [(0, 0), (.4, .17), (.8, .14), (1, 0)]),
                     tc.prof((2.48, 3.6), (2.66, 4.02), [(0, 0), (.4, .2), (.8, .16), (1, 0)]),
                     tc.prof((2.6, 3.5), (2.78, 3.76), [(0, 0), (.4, .15), (.8, .11), (1, 0)])],
                 lambda p, s, t: RUMP)
    tc.clump(g, [(0, 3.96, 2.56), (0, 3.74, 2.76), (0, 3.44, 2.8), (0, 3.14, 2.7)], (.12, .2, .16), .1, (0, 0, 1), RUMP)
    for s in (1, -1):
        tc.clump(g, [(.1, 3.86, 2.56), (.16, 3.66, 2.68), (.17, 3.46, 2.68), (.14, 3.26, 2.6)], (.08, .13, .11), .08,
                 (.4, 0, .9), RUMP, s)
    return g


# --------------------------------------------------------------------------- legs
def coat(p, i, t):
    """Inner facets are darker; i = side of box_ring."""
    return DARK if i in (5, 6, 7) else COAT


def shin(p, i, t):
    """Lower leg: coat, a cream band above the hoof."""
    if p >= 3:
        return SHADE if i in (5, 6, 7) else CREAM
    return coat(p, i, t)


ZIG = (0.0, 0.07, -0.05, 0.06, -0.04, 0.07, -0.05, 0.04)  # fur edge of the pastern band


def hoof(g, s, z0, z1, top):
    """Two toes with a slit between them; the sole is at y = 0."""
    for x0, x1 in ((.29, .505), (.525, .74)):
        ring = [(x0, z0 + .05), (x1, z0 + .05), (x1, z1), (x0, z1)]
        tc.loft(g, [[Vector((x, 0.0, z)) for x, z in ring],
                    [Vector((.515 + (x - .515) * .9, top, z0 + (z1 - z0) * .24 + (z - z0) * .74)) for x, z in ring]],
                lambda p, i, t: HOOF, s)


def build_upper_front(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(3.92, .3, .64, -1.48, -.98), r(3.58, .25, .82, -1.68, -.82, .3, (0, 0, .18, -.12, 0, 0, 0, 0)),
                r(3.1, .24, .9, -1.72, -.76, .22, (0, 0, -.2, .2, .1, 0, 0, 0)),
                r(2.62, .25, .84, -1.68, -.86, .32, (0, 0, .1, -.14, 0, 0, 0, 0)), r(2.2, .27, .77, -1.62, -.98),
                r(1.85, .3, .72, -1.58, -1.04), r(1.5, .31, .7, -1.56, -1.06)], coat, s)
    return g


def build_lower_front(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(1.86, .28, .75, -1.62, -1.0, .26), r(1.5, .28, .74, -1.63, -1.01), r(1.1, .3, .72, -1.58, -1.05),
                r(.72, .31, .72, -1.55, -1.07, .3, ZIG), r(.32, .29, .74, -1.58, -1.1)], shin, s, cap0=0.03)
    hoof(g, s, -1.71, -1.15, .36)
    return g


def build_upper_back(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(4.0, .3, .62, 1.18, 1.72), r(3.78, .24, .76, .96, 1.86, .3, (0, 0, .1, -.08, 0, 0, 0, 0)),
                r(3.48, .22, .87, .8, 1.95, .28, (0, 0, -.12, .14, .05, 0, 0, 0)),
                r(3.12, .22, .92, .73, 1.98, .24, (0, 0, .1, -.18, -.1, 0, 0, 0)),
                r(2.84, .23, .86, .75, 1.94, .3, (0, 0, -.1, .02, 0, 0, 0, 0)), r(2.6, .25, .8, .81, 1.88),
                r(2.4, .28, .74, .95, 1.84)], coat, s, cap0=.03, cap1=.03)
    return g


def build_lower_back(s):
    g, r = cr.Geo(), tc.box_ring
    tc.loft(g, [r(2.8, .3, .77, .82, 1.5), r(2.55, .28, .79, .83, 1.86), r(2.2, .29, .76, 1.22, 2.04),
                r(1.85, .3, .73, 1.58, 2.2)], coat, s, cap0=.02, cap1=.1)
    tc.loft(g, [r(1.98, .29, .75, 1.5, 2.22), r(1.62, .29, .74, 1.7, 2.28), r(1.15, .3, .72, 1.82, 2.28),
                r(.72, .31, .72, 1.86, 2.29, .3, ZIG), r(.32, .29, .74, 1.88, 2.34)], shin, s)
    hoof(g, s, 1.8, 2.35, .36)
    return g


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg], out["LowerLeg_F" + leg] = build_upper_front(s), build_lower_front(s)
        out["UpperLeg_B" + leg], out["LowerLeg_B" + leg] = build_upper_back(s), build_lower_back(s)
    for g in out.values():
        g.verts = [v * K for v in g.verts]
    return out


SPECIES = wc.Species(
    name="RoeDeer", asset_id="eldoria-creatures-roedeer-toy-v1",
    description="Roe deer doe in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/roedeer.py",
    min_tris=100, max_tris=3000, max_total=3500, max_materials=13,
    withers_range=(2.6, 2.8), max_torso_top=2.945, ball_radius=0.043, root_pos=ROOT_POS,
    root_box={"sizeStuds": [round(x * K, 4) for x in (1.3, 2.0, 4.4)], "centreStuds": [0, ROOT_POS[1], 0]},
    hip_height=ROOT_POS[1] - 2.0 * K / 2, knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=45.0, shoulder=SHOULDER,
    carpus=CARPUS, tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all)


def check_rig():
    """The clips only fit when joints and root box equal the current roe spec."""
    name = "creatures-roedeer-v1.json"
    spec = json.loads((wc.REPO / "assets/specs" / name).read_text(encoding="utf-8"))
    old = [(j["name"], j["parentPart"].removeprefix("RoeDeer_"), j["childPart"].removeprefix("RoeDeer_"),
            tuple(j["positionStuds"])) for j in spec["joints"]]
    worst = max(abs(a - b) for o, n in zip(old, JOINTS) for a, b in zip(o[3], n[3]))
    if [o[:3] for o in old] != [n[:3] for n in JOINTS] or worst > 1e-6:
        raise SystemExit(f"joints differ from {name} (largest deviation {worst})")
    box, new = spec["rootBox"], SPECIES.root_box
    pairs = list(zip(box["sizeStuds"] + box["centreStuds"], new["sizeStuds"] + new["centreStuds"]))
    if max(abs(a - b) for a, b in pairs + [(box["hipHeightStuds"], SPECIES.hip_height)]) > 1e-6:
        raise SystemExit(f"rootBox differs from {name}")
    print(f"PIVOTS and ROOTBOX equal to {name}, largest joint deviation {worst}")


if __name__ == "__main__":
    check_rig()
    tc.run(SPECIES, "toy/roedeer.py")
