"""Farm pig in the faceted low-poly toy style: 12 rigid parts on the current pig rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/pig.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and root box equal assets/specs/creatures-pig-v1.json (checked on every run), so the
existing clips drive it. Base animal only, no saddle, harness or other accessory. Procedural, own work.
"""
import math
import sys
from pathlib import Path

from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_farm as tf  # noqa: E402

tc, wc, cr, cc, V = tf.tc, tf.wc, tf.cr, tf.cc, tf.V

cc.PALETTE.update({
    "ToyPig_Pink": ((240, 150, 142), 0.0, 0.85),
    "ToyPig_PinkLight": ((247, 178, 167), 0.0, 0.85),
    "ToyPig_PinkDark": ((222, 124, 120), 0.0, 0.85),
    "ToyPig_Snout": ((236, 118, 122), 0.0, 0.8),
    "ToyPig_Nostril": ((122, 44, 56), 0.0, 0.7),
    "ToyPig_Inner": ((214, 104, 108), 0.0, 0.85),
    "ToyPig_Hoof": ((84, 58, 54), 0.0, 0.7),
    "ToyPig_HoofGap": ((40, 26, 26), 0.0, 0.8),
    "ToyPig_Tuft": ((250, 214, 176), 0.0, 0.9),
    "ToyPig_Black": ((16, 12, 14), 0.0, 0.45),
    "ToyPig_White": ((255, 255, 255), 0.0, 0.4),
})
PINK, LIGHT, DARK, SNOUT = "ToyPig_Pink", "ToyPig_PinkLight", "ToyPig_PinkDark", "ToyPig_Snout"
NOSTRIL, INNER, HOOF, BLACK, WHITE = "ToyPig_Nostril", "ToyPig_Inner", "ToyPig_Hoof", "ToyPig_Black", "ToyPig_White"
GAP, TUFT = "ToyPig_HoofGap", "ToyPig_Tuft"

# Pivots of assets/specs/creatures-pig-v1.json, right side (x >= 0).
ROOT_POS, NECK, TAIL1, TAIL2 = (0.0, 1.95, 0.0), (0.0, 2.1, -1.55), (0.0, 2.3, 1.92), (0.0, 2.44, 2.22)
TAIL_TIP = (0.0, 2.55, 2.45)
SHOULDER, CARPUS, HIP, STIFLE = (0.46, 1.75, -1.15), (0.46, 0.8, -1.17), (0.48, 1.85, 1.35), (0.5, 1.2, 1.1)


# --------------------------------------------------------------------------- helpers
def face_probe(g):
    """probe(x, y) -> (point, normal) on the front of the geometry built so far (normal smoothed over radius r)."""
    tree = BVHTree.FromPolygons([tuple(v) for v in g.verts], [tuple(f) for f in g.faces])

    def probe(x, y, r=0.1):
        n = Vector((0, 0, 0))
        for dx, dy in ((0, 0), (r, 0), (-r, 0), (0, r), (0, -r)):
            hit = tree.ray_cast(Vector((x + dx, y + dy, -9)), Vector((0, 0, 1)))
            if hit[0] is not None:
                n += hit[1] if hit[1].z < 0 else -hit[1]
        p = tree.ray_cast(Vector((x, y, -9)), Vector((0, 0, 1)))[0]
        return p, n.normalized()
    return probe


def slab(g, path, width, halves, thick, mats, side=1):
    """Bent thick flap (ear). path: centre line; halves: half width per point; mats: (outer face, rim, inner face)."""
    path = [Vector(p) for p in path]
    rings = []
    for i, p in enumerate(path):
        t = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        w = Vector(width)
        w = (w - t * w.dot(t)).normalized()
        n = t.cross(w).normalized()
        h, k = halves[i], thick * (1.0 if i < len(path) - 1 else .7)
        rings.append([p - w * h, p - w * h * .72 + n * k, p + w * h * .72 + n * k, p + w * h, p + w * h * .72 - n * k,
                      p - w * h * .72 - n * k])
    tc.loft(g, rings, lambda p, i, t: mats[0] if i <= 2 else mats[2] if i == 4 else mats[1], side, 0.02, 0.03)


# --------------------------------------------------------------------------- torso
def build_torso():
    """Barrel body, widest and deepest in the middle, few large facets; the legs add shoulder and haunch."""
    g = cr.Geo()

    def ring(z, y0, y1, w):
        return tc.prof((z, y0), (z, y1), [(0, 0), (.04, w * .55), (.22, w * .92), (.5, w), (.76, w * .88), (.94, w * .5),
                                          (1, 0)])
    rings = [ring(-1.85, 1.5, 2.75, .64), ring(-1.5, 1.05, 3.12, 1.0), ring(-.8, .86, 3.34, 1.15),
             ring(.05, .8, 3.4, 1.22), ring(.9, .84, 3.32, 1.2), ring(1.55, 1.0, 3.08, 1.07),
             ring(1.98, 1.36, 2.74, .76), ring(2.16, 1.74, 2.42, .4)]
    tc.half_loft(g, rings, lambda p, s, t: LIGHT if s <= 1 and p < 6 else PINK)
    # hair tuft on the nape and a small one on the rump
    for a, b, w in (((0, 3.16, -1.2), (0, 3.62, -.72), .17), ((0, 3.26, -.8), (0, 3.68, -.3), .16),
                    ((0, 3.3, -.4), (0, 3.6, .1), .13), ((0, 3.2, 1.0), (0, 3.44, 1.46), .11)):
        tc.blade(g, a, b, (0, .7, -.7), [(0, w), (.45, w * .85)], .12, .12, (TUFT,) * 3)
    for s in (1, -1):
        for a, b, w in (((.12, 3.16, -1.0), (.34, 3.52, -.5), .13), ((.12, 3.24, -.6), (.32, 3.54, -.12), .12)):
            tc.blade(g, a, b, (0, .7, -.7), [(0, w), (.45, w * .85)], .1, .1, (TUFT,) * 3, s)
    return g


# --------------------------------------------------------------------------- head
def build_head():
    """Big round head: the forehead slopes back, full cheeks low down, barrel snout, big folded ears."""
    g = cr.Geo()

    def ring(z0, y0, z1, y1, w):
        return tc.prof((z0, y0), (z1, y1), [(0, 0), (.05, w * .52), (.22, w * .92), (.48, w), (.75, w * .88),
                                            (.94, w * .5), (1, 0)])
    rings = [ring(-1.2, 1.62, -1.2, 2.98, .72), ring(-1.55, 1.34, -1.45, 3.36, 1.0), ring(-2.05, 1.26, -1.85, 3.5, 1.1),
             ring(-2.5, 1.32, -2.25, 3.38, 1.04), ring(-2.78, 1.46, -2.55, 3.1, .86), ring(-2.92, 1.62, -2.76, 2.78, .58)]
    tc.half_loft(g, rings, lambda p, s, t: LIGHT if s <= 1 else PINK, cap0=.05, cap1=.03)
    probe = face_probe(g)
    # snout: ten-sided barrel with a bevelled rim
    cy = 2.02
    tc.loft(g, [tf.oval(-2.7, 0, cy, .5, .42, 10, .314), tf.oval(-3.12, 0, cy, .52, .43, 10, .314),
                tf.oval(-3.3, 0, cy, .56, .46, 10, .314), tf.oval(-3.4, 0, cy, .47, .38, 10, .314)],
            lambda p, i, t: PINK if p == 0 else SNOUT, 1, cap1=0.0)
    for s in (1, -1):
        tc.plate(g, (.19, cy, -3.405), (0, 0, -1),
                 [(.09 * math.cos(k * math.pi / 4), .17 * math.sin(k * math.pi / 4)) for k in range(8)],
                 NOSTRIL, .05, .015, s)
        c, n = probe(.62, 2.62)
        tf.eye(g, c + n * .035, n, .17, .25, BLACK, WHITE, s, dome=.05)
        c, n = probe(.62, 2.98)
        tc.plate(g, c + n * .02, n, [(-.17, -.03), (.0, .03), (.16, -.02), (.17, .03), (.02, .1), (-.15, .04)], NOSTRIL,
                 .05, .02, s)
        # smile: thin line around the lower half of the snout, up into the cheek
        line = [probe(x, y, .05) for x, y in ((.0, 1.52), (.34, 1.56), (.62, 1.72), (.76, 1.92))]
        for (a, na), (b, nb) in zip(line, line[1:]):
            tc.bar(g, a + na * .005, b + nb * .005, .022, NOSTRIL, s)
        slab(g, [(.52, 3.14, -1.86), (.86, 3.52, -1.84), (1.24, 3.52, -1.8), (1.56, 3.14, -1.74), (1.74, 2.66, -1.68)],
             (-.4, -.5, -1), [.4, .6, .62, .46, .14], .085, (PINK, DARK, INNER), s)
        tc.blade(g, (.12, 3.36, -2.1), (.34, 3.6, -1.96), (0, .7, -.7), [(0, .1), (.45, .1)], .05, .05, (TUFT,) * 3, s)
    for a, b, w in (((0, 3.32, -2.24), (.0, 3.64, -2.02), .13), ((0, 3.42, -1.98), (0, 3.74, -1.62), .14)):
        tc.blade(g, a, b, (0, .7, -.7), [(0, w), (.45, w)], .06, .06, (TUFT,) * 3)
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    g = cr.Geo()
    pts = [(0, 2.26, 1.78), (0, 2.34, 2.0), (0, 2.4, 2.14), (0, 2.47, 2.3), (0, 2.52, 2.42), (0, 2.56, 2.52)]
    tc.stick(g, pts, (.19, .18, .17, .15, .1), (PINK,) * 5, 6)
    return g


def build_tail2():
    """Fat curl in the side plane: back and up, over the top and in again."""
    g = cr.Geo()
    pts = [(0, 2.37, 2.1), (0, 2.45, 2.28), (0, 2.6, 2.48), (0, 2.82, 2.54), (0, 3.0, 2.42), (0, 3.02, 2.22),
           (0, 2.88, 2.1), (0, 2.74, 2.18), (0, 2.76, 2.28)]
    tc.stick(g, pts, (.16, .16, .15, .145, .14, .13, .115, .09), (PINK,) * 8, 6)
    return g


# --------------------------------------------------------------------------- legs
# keys: (y, x_inner, x_outer, z_front, z_back); thick pillars, the top swells into shoulder and haunch
FRONT_KEYS = [(2.5, .2, .8, -1.45, -.8), (2.1, .2, 1.13, -1.66, -.6), (1.6, .2, 1.22, -1.7, -.56),
              (1.15, .2, 1.12, -1.64, -.66), (.8, .2, 1.06, -1.55, -.72), (.42, .2, 1.02, -1.53, -.75),
              (.4, .2, 1.02, -1.53, -.75), (0.0, .16, 1.08, -1.53, -.73)]
BACK_KEYS = [(2.7, .2, .84, .95, 1.8), (2.25, .2, 1.18, .72, 2.04), (1.7, .2, 1.27, .66, 2.1), (1.2, .2, 1.16, .72, 1.92),
             (.85, .2, 1.08, .74, 1.78), (.42, .2, 1.04, .76, 1.7), (.4, .2, 1.04, .76, 1.7), (0.0, .16, 1.1, .68, 1.82)]


def tone(y, i):
    return HOOF if y < 0.41 else PINK


def build_leg(keys, ys, ins, s, lower=False):
    g = cr.Geo()
    tf.leg(g, keys, ys, s, tone, ins)
    if lower:  # cleft of the hoof: dark wedge on the front face
        x0, x1, z0 = keys[-1][1:4]
        tc.plate(g, ((x0 + x1) / 2, 0.0, z0 - .006), (0, (keys[-2][3] - z0) / keys[-2][0], -1), [(-.08, .012), (.08, .012), (.0, .3)], GAP, .04, .012, s)
    return g


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    uf, lf = [2.5, 2.1, 1.6, 1.15, .8, .62], [.95, .8, .42, .4, 0.0]
    ub, lb = [2.7, 2.25, 1.7, 1.2, .98], [1.4, 1.2, .85, .42, .4, 0.0]
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg] = build_leg(FRONT_KEYS, uf, (0,) * 5 + (.05,), s)
        out["LowerLeg_F" + leg] = build_leg(FRONT_KEYS, lf, (.09,) + (0,) * 4, s, True)
        out["UpperLeg_B" + leg] = build_leg(BACK_KEYS, ub, (0,) * 4 + (.05,), s)
        out["LowerLeg_B" + leg] = build_leg(BACK_KEYS, lb, (.05,) + (0,) * 5, s, True)
    return out


JOINTS = tf.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)

SPECIES = wc.Species(
    name="Pig", asset_id="eldoria-creatures-pig-toy-v1",
    description="Farm pig in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/pig.py",
    min_tris=25, max_tris=3000, max_total=3500, max_materials=9,
    withers_range=(3.0, 3.45), max_torso_top=3.7, ball_radius=0.055, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.5, 1.5, 3.9], "centreStuds": [0, 1.95, 0]}, hip_height=1.2,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=30.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all)

if __name__ == "__main__":
    tf.check_pivots("pig", JOINTS)
    tf.check_root_box("pig", SPECIES.root_box, SPECIES.hip_height)
    tc.run(SPECIES, "toy/pig.py")
