"""Goose in the faceted low-poly toy style: 10 rigid parts on the current goose rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/goose.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and rootBox equal assets/specs/creatures-goose-v1.json (checked on every run), so the
existing bird clips drive it. Round cream goose with an S-curved neck, brows, chunky orange bill and feet and layered rounded
feather clumps, after the design sheet; base animal only, no accessory. Procedural, own work.
"""
import math
import sys
from pathlib import Path

import bmesh
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_bird as tb  # noqa: E402

tc, bc, wc, cr, cc, V = tb.tc, tb.bc, tb.wc, tb.cr, tb.cc, tb.V

cc.PALETTE.update({
    "ToyGoose_Cream": ((242, 228, 208), 0.0, 0.85),
    "ToyGoose_Flank": ((232, 215, 192), 0.0, 0.85),
    "ToyGoose_Shade": ((214, 197, 172), 0.0, 0.85),  # belly
    "ToyGoose_Orange": ((244, 144, 36), 0.0, 0.7),
    "ToyGoose_OrangeDark": ((214, 110, 28), 0.0, 0.7),
    "ToyGoose_Black": ((18, 14, 16), 0.0, 0.45),
    "ToyGoose_Glint": ((255, 255, 255), 0.0, 0.4),
})
CREAM, FLANK, SHADE = "ToyGoose_Cream", "ToyGoose_Flank", "ToyGoose_Shade"
ORANGE, ORANGED, BLACK, GLINT = "ToyGoose_Orange", "ToyGoose_OrangeDark", "ToyGoose_Black", "ToyGoose_Glint"

# Pivots of assets/specs/creatures-goose-v1.json, right side (x >= 0).
ROOT_POS, NECK, HEAD_J, TAIL = (0.0, 1.15, 0.0), (0.0, 1.4, -0.68), (0.0, 2.35, -0.98), (0.0, 1.36, 0.86)
WING, HIP, ANKLE = (0.402, 1.37, -0.32), (0.23, 0.92, 0.12), (0.24, 0.44, 0.2)


# --------------------------------------------------------------------------- own mesh helpers
def rrect(z, y0, y1, hw, r, top=1.0):
    """Rounded rectangle ring in the plane z, 12 points: right flank is side 2, top 5, left flank 8, bottom 11.

    top: width factor of the upper edge (below 1 = narrower at the top).
    """
    k, t = r * 0.3, hw * top
    half = [(hw - r, y0), (hw - k, y0 + k), (hw, y0 + r), (t, y1 - r), (t - k, y1 - k), (t - r, y1)]
    return [Vector((x, y, z)) for x, y in half] + [Vector((-x, y, z)) for x, y in reversed(half)]


def lock(g, ctrl, widths, mat, side=1, thick=0.6, normal=(0, 0, 1), rings=5, sides=8):
    """Thick rounded pointed lock along a smooth curve: oval cross-section. widths: per control point."""
    pts = [Vector(p) for p in ctrl]
    cols = list(zip(*[tuple(p) for p in pts]))
    at = [i * (len(pts) - 1) / rings for i in range(rings + 1)]
    line = [Vector(tuple(wc._cr(c, u) for c in cols)) for u in at]
    out = []
    for i, p in enumerate(line):
        t = (line[min(i + 1, rings)] - line[max(i - 1, 0)]).normalized()
        n = Vector(normal)
        n = (n - t * n.dot(t)).normalized()
        w, r = t.cross(n), max(wc._cr(list(widths), at[i]), 0.03)
        out.append([p + w * (r * math.cos(k * 2 * math.pi / sides))
                    + n * (r * thick * math.sin(k * 2 * math.pi / sides))
                    for k in range(sides)])
    tc.loft(g, out, lambda p, i, t: mat, side, cap0=0.03, cap1=0.05)


def oval(rx, ry, n=10):
    return [(rx * math.cos(2 * math.pi * i / n), ry * math.sin(2 * math.pi * i / n)) for i in range(n)]


def tidy(g):
    """Merge flat neighbouring facets of one colour and triangulate again: same shape and outline, far fewer triangles."""
    out = cr.Geo()
    for f0, f1 in g.islands:
        ids = sorted({i for f in g.faces[f0:f1] for i in f})
        names = sorted(set(g.mats[f0:f1]))
        bm = bmesh.new()
        vs = {i: bm.verts.new(g.verts[i]) for i in ids}
        for f, m in zip(g.faces[f0:f1], g.mats[f0:f1]):
            bm.faces.new([vs[i] for i in f]).material_index = names.index(m)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(1.0), use_dissolve_boundaries=False, verts=bm.verts,
                                 edges=bm.edges, delimit={"MATERIAL"})
        bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
        bm.verts.index_update()
        tc._add(out, [v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces],
                [names[f.material_index] for f in bm.faces])
        bm.free()
    return out


# --------------------------------------------------------------------------- body
ROUND = [(0, 0), (.067, .5), (.25, .87), (.5, 1.0), (.75, .87), (.933, .5), (1, 0)]


def egg(g, rows, colour, cap0=.03, cap1=.03):
    """Round loft along Z: rows (z, bottom y, top y, half width)."""
    tc.half_loft(g, [tc.prof((z, y0), (z, y1), [(f, w * k) for f, k in ROUND]) for z, y0, y1, w in rows], colour, cap0, cap1)


def feather(g, a, b, w, mat, side=1, normal=(1, .2, 0), bulge=.05, thick=.42):
    """Thick feather clump with a rounded end from a to b, bulging outwards in the middle."""
    a, b, n = Vector(a), Vector(b), Vector(normal).normalized()
    lock(g, [a, a.lerp(b, .35) + n * bulge, a.lerp(b, .75) + n * bulge, b], (w * .7, w, w * .95, w * .38), mat, side, thick,
         normal, 4, 6)


def build_body():
    g = cr.Geo()
    egg(g, [(-1.06, .88, 1.36, .3), (-.88, .64, 1.58, .56), (-.45, .5, 1.7, .72), (.1, .47, 1.72, .75), (.6, .58, 1.68, .64),
            (.95, .82, 1.62, .42), (1.12, 1.06, 1.54, .2)], lambda p, s, t: SHADE if s <= 1 else FLANK if s == 2 else CREAM)
    for s in (1, -1):  # fluffy thigh clumps over the legs
        feather(g, (.44, 1.0, -.3), (.46, .56, .35), .24, FLANK, s, (1, -.5, 0), .1)
    return g


# --------------------------------------------------------------------------- neck and head
def build_neck():
    """S-curved neck: full breast, swung back in the middle, forward again under the head; pointed collar feathers."""
    g = cr.Geo()
    lock(g, [(0, 1.1, -.5), (0, 1.5, -.7), (0, 1.88, -.62), (0, 2.18, -.76), (0, 2.5, -.98)], (.5, .47, .29, .235, .24),
         CREAM, 1, 1.0, (0, 0, 1), 7)
    down = (.35, 0, -1)
    feather(g, (0, 1.6, -1.02), (0, .98, -1.13), .19, CREAM, 1, (0, 0, -1), .04)
    for s in (1, -1):
        feather(g, (.22, 1.62, -.96), (.32, 1.08, -1.06), .18, CREAM, s, down, .05)
        feather(g, (.38, 1.66, -.78), (.58, 1.2, -.86), .18, CREAM, s, (.9, .1, -.7), .05)
    return g


EYE_C, EYE_N = (.266, 2.57, -1.345), (.6, .06, -.8)


def build_head():
    g = cr.Geo()
    egg(g, [(-.62, 2.36, 2.7, .18), (-.74, 2.23, 2.83, .29), (-.98, 2.17, 2.885, .345), (-1.2, 2.18, 2.86, .335),
            (-1.26, 2.2, 2.84, .325), (-1.38, 2.25, 2.78, .165)], lambda p, s, t: CREAM, .02, .0)
    # Chunky rounded bill: broad upper half over a lower half.
    tc.loft(g, [rrect(*r) for r in ((-1.3, 2.31, 2.56, .2, .08), (-1.5, 2.3, 2.53, .21, .08), (-1.74, 2.3, 2.45, .185, .06),
                                    (-1.86, 2.32, 2.4, .12, .035))], lambda p, i, t: ORANGE, diag=lambda p, i: i < 6)
    tc.loft(g, [rrect(*r) for r in ((-1.3, 2.21, 2.32, .165, .045), (-1.55, 2.225, 2.31, .17, .04),
                                    (-1.77, 2.26, 2.31, .12, .02))], lambda p, i, t: ORANGED, diag=lambda p, i: i < 6)
    c, (u, v, n) = Vector(EYE_C), tc.basis(EYE_N)
    for s in (1, -1):
        tc.plate(g, c, EYE_N, oval(.072, .125), BLACK, .09, .012, s)
        tc.plate(g, c + n * .016 + v * .055 + u * .01, EYE_N, oval(.02, .036, 6), GLINT, .02, .004, s)
        # raised friendly brow, following the forehead
        tc.stick(g, [(.13, 2.76, -1.375), (.2, 2.775, -1.33), (.29, 2.75, -1.265), (.335, 2.7, -1.21)], (.02, .032, .024),
                 (BLACK,) * 3, 5, s)
    return g


# --------------------------------------------------------------------------- wing, tail
def build_wing(s):
    """Layered rounded feather clumps: long flight feathers, a lower row, an upper row and the shoulder."""
    g = cr.Geo()
    tc.loft(g, [tc.box_ring(y, .3, .78, -.55, .25, .3) for y in (1.5, 1.22)], lambda p, i, t: CREAM, s)
    feather(g, (.6, 1.5, .1), (.46, 1.66, 1.42), .24, CREAM, s, (.8, .6, 0), .08)
    feather(g, (.7, 1.36, .15), (.56, 1.36, 1.4), .24, FLANK, s, (1, .2, 0), .08)
    for k in range(3):  # lower row, front to back
        z = .28 - .3 * k
        feather(g, (.64, 1.3, z - .15), (.74 - .05 * (2 - k), 1.02 - .1 * k, z + .72), .2, FLANK, s, (1, .1, 0), .08)
    for k in range(3):  # upper row over it
        z = .12 - .29 * k
        feather(g, (.62, 1.54, z - .2), (.86 - .04 * (2 - k), 1.3 - .09 * k, z + .6), .2, CREAM, s, (1, .35, 0), .09)
    return g


def build_tail():
    g = cr.Geo()
    egg(g, [(.74, 1.18, 1.56, .22), (1.0, 1.22, 1.6, .22), (1.2, 1.32, 1.6, .14)], lambda p, s, t: CREAM)
    feather(g, (0, 1.42, .95), (0, 1.86, 1.58), .2, CREAM, 1, (0, 1, -.6), -.05, .5)
    for s in (1, -1):
        feather(g, (.14, 1.38, .95), (.27, 1.68, 1.5), .17, FLANK, s, (.4, 1, -.5), -.04, .5)
    return g


# --------------------------------------------------------------------------- legs
def build_upper_leg(s):
    g = cr.Geo()
    tb.column(g, [(1.04, .24, .1, .15, .2), (.8, .25, .12, .2, .24), (.6, .25, .15, .19, .21), (.52, .25, .17, .13, .14),
                  (.34, .25, .19, .1, .105)], ORANGE, s, colour=lambda p, i, t: ORANGE if p >= 3 else FLANK)
    return g


def build_foot(s):
    """Chunky foot: thick shank, heel pad and three fat toes."""
    g = cr.Geo()
    x = .27
    tb.column(g, [(.56, x - .02, .19, .115, .12), (.2, x, .19, .12, .13), (.13, x, .17, .17, .17), (0, x, .16, .18, .19)],
              ORANGE, s)
    for dx, dz in ((-.16, -.4), (0, -.5), (.2, -.4)):
        tb.toe(g, (x + dx * .35, 0, .14), (x + dx, 0, .14 + dz), .095, .17, ORANGE, s)
    return g


def build_all():
    out = {"Body": build_body(), "Neck": build_neck(), "Head": build_head(), "Tail": build_tail(),
           "Wing_L": build_wing(-1), "Wing_R": build_wing(1), "UpperLeg_L": build_upper_leg(-1),
           "UpperLeg_R": build_upper_leg(1), "Foot_L": build_foot(-1), "Foot_R": build_foot(1)}
    return {k: tidy(g) for k, g in out.items()}


SPECIES = bc.Bird(
    name="Goose", asset_id="eldoria-creatures-goose-toy-v1",
    description="Goose in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/goose.py",
    joints=bc.joints(ROOT_POS, NECK, HEAD_J, TAIL, WING, HIP, ANKLE), build_all=build_all,
    root_box={"sizeStuds": [1.1, 1.1, 1.9], "centreStuds": [0, 1.15, 0]}, hip_height=0.6, ball_radius=0.03,
    height_range=(2.4, 2.9), max_tris=3000, max_total=3000, min_tris=60, max_materials=12,
    colour_zones={"body": "ToyGoose_Cream, ToyGoose_Flank sides and lower feathers, ToyGoose_Shade belly",
                  "head": "ToyGoose_Orange bill and legs, ToyGoose_OrangeDark lower bill, ToyGoose_Black eyes and brows"},
)

if __name__ == "__main__":
    tb.check_pivots("goose", SPECIES)
    tb.run(SPECIES, "toy/goose.py")
