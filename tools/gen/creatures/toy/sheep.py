"""Sheep in the faceted low-poly toy style: 12 rigid parts on the current sheep rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/sheep.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and root box equal assets/specs/creatures-sheep-v1.json (checked on every run), so the
existing clips drive it. The fleece is one body of large, strongly overlapping 60 facet clumps over a smaller core. Base animal only, no
accessories. Procedural, own work.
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
    "ToySheep_Wool": ((244, 233, 218), 0.0, 0.9),
    "ToySheep_WoolLight": ((250, 242, 230), 0.0, 0.9),
    "ToySheep_WoolShade": ((234, 220, 204), 0.0, 0.9),
    "ToySheep_Face": ((240, 190, 152), 0.0, 0.85),
    "ToySheep_FaceLight": ((248, 208, 176), 0.0, 0.85),
    "ToySheep_Snout": ((226, 126, 118), 0.0, 0.8),
    "ToySheep_Nostril": ((120, 62, 56), 0.0, 0.7),
    "ToySheep_Ear": ((232, 176, 140), 0.0, 0.85),
    "ToySheep_EarInner": ((226, 140, 124), 0.0, 0.85),
    "ToySheep_Leg": ((232, 180, 136), 0.0, 0.85),
    "ToySheep_Hoof": ((104, 70, 54), 0.0, 0.7),
    "ToySheep_HoofGap": ((50, 32, 28), 0.0, 0.8),
    "ToySheep_Black": ((20, 14, 14), 0.0, 0.45),
    "ToySheep_White": ((255, 255, 255), 0.0, 0.4),
})
WOOL, WLIGHT, WSHADE = "ToySheep_Wool", "ToySheep_WoolLight", "ToySheep_WoolShade"
FACE, FLIGHT, SNOUT, NOSTRIL = "ToySheep_Face", "ToySheep_FaceLight", "ToySheep_Snout", "ToySheep_Nostril"
EAR, INNER = "ToySheep_Ear", "ToySheep_EarInner"
LEG, HOOF, GAP, BLACK, WHITE = "ToySheep_Leg", "ToySheep_Hoof", "ToySheep_HoofGap", "ToySheep_Black", "ToySheep_White"

# Pivots of assets/specs/creatures-sheep-v1.json, right side (x >= 0).
ROOT_POS, NECK, TAIL1, TAIL2 = (0.0, 1.8, 0.0), (0.0, 2.05, -1.3), (0.0, 2.22, 1.62), (0.0, 1.95, 1.84)
TAIL_TIP = (0.0, 1.7, 2.0)
SHOULDER, CARPUS, HIP, STIFLE = (0.44, 1.6, -0.95), (0.43, 0.72, -0.97), (0.46, 1.65, 1.05), (0.48, 1.12, 0.86)


# --------------------------------------------------------------------------- helpers
def _ball_mesh():
    """Unit ball of 32 corners and 60 facets: icosahedron corners plus the centres of its faces."""
    ico = [Vector(p).normalized() for p in tf._ICO]
    centres = [(ico[a] + ico[b] + ico[c]).normalized() for a, b, c in tf._ICO_F]
    owner = {(f[i], f[(i + 1) % 3]): k for k, f in enumerate(tf._ICO_F) for i in range(3)}
    return ico + centres, [[a, 12 + owner[(b, a)], 12 + k] for (a, b), k in owner.items()]


BALL_V, BALL_F = _ball_mesh()


def puff(g, c, r, side=1, squash=(1.0, .94, 1.0), turn=0.0, mat=None):
    """Soft wool clump: round 60 facet ball at c (right side point; side -1 mirrors)."""
    co, si = math.cos(turn), math.sin(turn)
    pts = [Vector((p.x * co + p.z * si, p.y, -p.x * si + p.z * co)) for p in BALL_V]
    g.add([V(side, Vector(c) + Vector((p.x * r * squash[0], p.y * r * squash[1], p.z * r * squash[2]))) for p in pts],
          [list(f) for f in BALL_F], mat or wool_tone(c[1]))


def wool_tone(y):
    return WLIGHT if y > 2.4 else (WSHADE if y < 1.5 else WOOL)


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


# --------------------------------------------------------------------------- torso: core + one fluffy fleece
def build_torso():
    g = cr.Geo()

    def ring(z, y0, y1, w):
        return tc.prof((z, y0), (z, y1), [(0, 0), (.06, w * .6), (.3, w * .96), (.6, w), (.88, w * .7), (1, 0)])
    rings = [ring(-1.5, 1.5, 2.4, .45), ring(-1.1, 1.1, 2.75, .84), ring(.15, 1.0, 2.86, .96), ring(1.2, 1.1, 2.75, .84),
             ring(1.65, 1.5, 2.4, .45)]
    tc.half_loft(g, rings, lambda p, s, t: WSHADE if s <= 1 else WOOL)
    # (x, y, z, r, mirrored): staggered rows, the clumps overlap by about half
    clumps = [(.58, 1.98, -1.0, .60, 1), (.68, 1.92, -.28, .62, 1), (.68, 1.98, .48, .64, 1), (.58, 1.94, 1.16, .60, 1),
              (.38, 2.5, -.72, .56, 1), (.40, 2.56, .08, .60, 1), (.36, 2.48, .86, .57, 1),
              (.53, 1.42, -.88, .56, 1), (.60, 1.40, .05, .60, 1), (.55, 1.42, .92, .56, 1),
              (0, 1.72, -1.28, .60, 0), (0, 1.32, -.75, .50, 0),
              (.30, 2.32, 1.36, .50, 1), (.28, 1.58, 1.42, .50, 1)]
    for i, (x, y, z, r, mirror) in enumerate(clumps):
        for s in ((1, -1) if mirror else (1,)):
            puff(g, (x, y, z), r, s, turn=.5 * i)
    return g


# --------------------------------------------------------------------------- head, neck wool, ears
def build_head():
    """Round face with a small muzzle, big eyes, side ears; wool cap and woolly neck."""
    g = cr.Geo()

    def ring(z0, y0, z1, y1, w):
        return tc.prof((z0, y0), (z1, y1), [(0, 0), (.05, w * .5), (.22, w * .88), (.5, w), (.78, w * .88), (.94, w * .5),
                                            (1, 0)])
    rings = [ring(-1.45, 1.95, -1.45, 2.95, .5), ring(-1.85, 1.8, -1.75, 3.06, .68), ring(-2.25, 1.8, -2.08, 3.0, .66),
             ring(-2.46, 1.9, -2.34, 2.8, .5)]
    tc.half_loft(g, rings, lambda p, s, t: FACE, cap0=.05, cap1=.06)
    probe = face_probe(g)
    # small rounded muzzle with a pink nose and a gentle mouth
    cy = 2.1
    tc.loft(g, [tf.oval(-2.25, 0, cy, .4, .3, 8, .393), tf.oval(-2.6, 0, cy - .01, .36, .27, 8, .393),
                tf.oval(-2.74, 0, cy - .02, .25, .18, 8, .393)], lambda p, i, t: FLIGHT, 1, cap1=.02)
    tc.plate(g, (0, 2.21, -2.775), (0, .5, -1), [(-.09, -.09), (.09, -.09), (.19, .02), (.16, .1), (-.16, .1), (-.19, .02)],
             SNOUT, .08, .05)
    for s in (1, -1):
        tc.bar(g, (0, 2.02, -2.765), (.1, 1.98, -2.755), .017, NOSTRIL, s)
        tc.bar(g, (.1, 1.98, -2.755), (.2, 2.04, -2.745), .017, NOSTRIL, s)
        c, n = probe(.42, 2.5)
        tf.eye(g, c + n * .035, n, .13, .19, BLACK, WHITE, s, dome=.05)
        slab(g, [(.5, 2.72, -1.74), (.82, 2.72, -1.76), (1.1, 2.56, -1.8), (1.3, 2.34, -1.84)], (-.1, 1, -.55),
             [.15, .23, .2, .07], .06, (EAR, EAR, INNER), s)
    for c, r, mirror in (((0, 3.1, -1.95), .40, 0), ((.34, 3.02, -1.84), .36, 1), ((0, 3.02, -1.52), .46, 0),
                         ((.42, 2.62, -1.42), .44, 1), ((.36, 2.12, -1.4), .44, 1), ((.17, 2.96, -2.14), .24, 1)):
        for s in ((1, -1) if mirror else (1,)):
            puff(g, c, r, s, turn=.8 * c[1] + c[2], mat=WLIGHT if c[1] > 2.8 else WOOL)
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    g = cr.Geo()
    puff(g, (0, 2.14, 1.76), .33, squash=(.95, 1, 1), mat=WOOL)
    return g


def build_tail2():
    g = cr.Geo()
    puff(g, (0, 1.86, 1.92), .28, squash=(.95, 1.05, 1), turn=.6, mat=WLIGHT)
    return g


# --------------------------------------------------------------------------- legs: short thick pillars out of the wool
FRONT_KEYS = [(1.95, .16, .7, -1.2, -.68), (1.2, .17, .8, -1.27, -.64), (.72, .17, .76, -1.24, -.66),
              (.32, .17, .74, -1.22, -.68), (0.0, .13, .79, -1.24, -.65)]
BACK_KEYS = [(2.0, .16, .74, .7, 1.4), (1.3, .17, .84, .62, 1.42), (.9, .17, .8, .62, 1.3), (.32, .17, .76, .64, 1.22),
             (0.0, .13, .81, .6, 1.26)]


def tone(y, i):
    if y < 0.31:
        return HOOF
    return WSHADE if y > 1.5 else LEG


def build_leg(keys, ys, ins, s, lower=False):
    g = cr.Geo()
    tf.leg(g, keys, ys, s, tone, ins)
    if lower:  # cleft of the hoof: dark wedge on the front face
        x0, x1, z0 = keys[-1][1:4]
        tc.plate(g, ((x0 + x1) / 2, 0.0, z0 - .006), (0, .06, -1), [(-.06, .006), (.06, .006), (.0, .23)], GAP, .04, .012, s)
    return g


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    uf, lf = [1.95, 1.2, .72, .56], [.88, .72, .32, 0.0]
    ub, lb = [2.0, 1.3, 1.12, .94], [1.28, 1.1, .9, .32, 0.0]
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg] = build_leg(FRONT_KEYS, uf, (0, 0, 0, .04), s)
        out["LowerLeg_F" + leg] = build_leg(FRONT_KEYS, lf, (.04, 0, 0, 0), s, True)
        out["UpperLeg_B" + leg] = build_leg(BACK_KEYS, ub, (0, 0, 0, .04), s)
        out["LowerLeg_B" + leg] = build_leg(BACK_KEYS, lb, (.04, 0, 0, 0, 0), s, True)
    return out


JOINTS = tf.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)

SPECIES = wc.Species(
    name="Sheep", asset_id="eldoria-creatures-sheep-toy-v1",
    description="Sheep in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/sheep.py",
    min_tris=50, max_tris=3000, max_total=3500, max_materials=11,
    withers_range=(2.55, 2.95), max_torso_top=3.3, ball_radius=0.05, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.6, 1.5, 3.3], "centreStuds": [0, 1.8, 0]}, hip_height=1.05,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=68.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all)

if __name__ == "__main__":
    tf.check_pivots("sheep", JOINTS)
    tf.check_root_box("sheep", SPECIES.root_box, SPECIES.hip_height)
    tc.run(SPECIES, "toy/sheep.py")
