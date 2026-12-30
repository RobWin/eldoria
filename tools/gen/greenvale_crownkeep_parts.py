"""Greenvale Crownkeep fortress parts: wall connectors and foundation skirts (builders + driver).

  blender --background --factory-startup --disable-autoexec --python tools/gen/greenvale_crownkeep_parts.py -- \
      [--only env-greenvale-crownkeep-wall-corner,...] [--replace] [--no-previews]

Extends tools/gen/greenvale_crownkeep.py (imported read-only; its eight ids are not built or touched here). Unknown
ids in --only are refused and an existing .blend is only rebuilt with --replace. Authored in metres on the 16-stud
(4.48 m) grid, ROOT = grid-cell min corner, front/outer face = -Y; gv_lib scales to studs.

Skirts hang from z = 0 to z = -4.48 m under the piece with the same cell footprint. Every skirt end that chains to a
neighbour is a vertical cut with the same trapezoid: +-1.55 m at z = 0, +-2.00 m at z = -4.48 m about the wall centre line.
"""
import json
import math
import random
import sys

sys.dont_write_bytecode = True
from pathlib import Path  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import common as C  # noqa: E402
import gv_lib  # noqa: E402
from greenvale_crownkeep import PREFIX, PROVENANCE as KIT_PROVENANCE, WALK, finish, mats_for  # noqa: E402
from gv_lib import Build, MOD, REPO, bx  # noqa: E402

GENERATOR = "tools/gen/greenvale_crownkeep_parts.py"
CAP = 3000
YC = MOD / 2          # wall centre line (cell-local)
TOP, BASE, BREAK = 1.0, 1.55, 1.4     # wall_run half widths at the top / at z = 0, and the height of the batter break
DEPTH = MOD           # skirt depth below z = 0
BATTER = 0.45         # outward slope of a skirt over its full depth
SPLIT = MOD / 2       # skirt faces are split on this raster (small moss patches, finer vertex colour)


# ---------------------------------------------------------------- spec / asset shell
def new(part, name, embed):
    return Build(PREFIX + part, name, max_tris=CAP, xy_tol=100.0,
                 props={"eldoria_poi": "Crownkeep", "eldoria_part": part, "eldoria_ground_embed": embed,
                        "eldoria_origin_note": "ROOT = forward-most lower corner of the module grid footprint at z = 0 (not bbox centre); "
                                               "eldoria_xy_tol waives the centre rule for modular landmark pieces"})


def extra(desc, pivot, notes, gen):
    return {"description": desc, "max_triangles": CAP, "pivot": pivot, "notes": notes, "generator": f"{GENERATOR} ({gen})"}


def patch_spec(cid, cap):
    sp = REPO / "assets/specs" / f"{cid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["provenance"] = KIT_PROVENANCE.replace("tools/gen/greenvale_crownkeep.py", f"{GENERATOR} with helpers from tools/gen/greenvale_crownkeep.py,")
    spec["maxTriangles"] = cap
    spec["budgetBasis"] = f"per-asset cap {cap} declared in {GENERATOR} before measuring (per-module hero cap 3000 still enforced at generation)"
    spec["units"] = ("studs (1 Blender unit = 1 stud = 0.28 m; GLB numbers are studs). 1 unit = 1 stud confirmed once for default GLB import "
                     "(one test, one asset family; see docs/GREENVALE-STUDIO-IMPORT-TEST.md); not tested for this kit's own GLBs.")
    spec["approval"] = "candidate - textured with the Greenvale trim sheet; not uploaded, not checked in Roblox Studio as a kit"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


# ---------------------------------------------------------------- wall connector helpers
def ring_solid(a, name, rings, mat):
    """Closed solid through equally sized vertex rings. A twisted side quad is split along its outer (convex) diagonal,
    so the visual equals the convex hull used as its collision proxy."""
    bm = bmesh.new()
    vr = [[bm.verts.new(p) for p in r] for r in rings]
    for A, B in zip(vr, vr[1:]):
        ctr = sum((v.co for v in A + B), Vector()) / (2 * len(A))
        for i in range(len(A)):
            j = (i + 1) % len(A)
            q = (A[i], A[j], B[j], B[i])
            nrm = (q[1].co - q[0].co).cross(q[3].co - q[0].co)
            if nrm.length > 1e-9 and abs((q[2].co - q[0].co).dot(nrm.normalized())) > 1e-4:
                d02 = ((q[0].co + q[2].co) / 2 - ctr).length
                d13 = ((q[1].co + q[3].co) / 2 - ctr).length
                tris = ((0, 1, 2), (0, 2, 3)) if d02 > d13 else ((0, 1, 3), (1, 2, 3))
                for t in tris:
                    bm.faces.new([q[k] for k in t])
            else:
                bm.faces.new(q)
    bm.faces.new(list(reversed(vr[0])))
    bm.faces.new(vr[-1])
    return C.emit(a, name, bm, mat)


def morph_x(a, name, s0, s1, x0, x1, mat):
    """Loft along +X between two (offset from the centre line, z) sections."""
    return ring_solid(a, name, [[(x, YC + dy, z) for dy, z in s] for x, s in ((x0, s0), (x1, s1))], mat)


def rect(y0, y1, z0, z1):
    return [(y0, z0), (y1, z0), (y1, z1), (y0, z1)]


def sweep_corner(a, name, prof, mat):
    """Mitred sweep of an (outward offset d, z) profile: in along +X at y = YC, turning to +Y at x = YC."""
    return ring_solid(a, name, [[(0.0, YC - d, z) for d, z in prof], [(YC + d, YC - d, z) for d, z in prof],
                                [(YC + d, MOD, z) for d, z in prof]], mat)


# ================================================================== stair transition (1 x 1 cell)
def build_transition():
    part = "stair-transition"
    b = new(part, "Greenvale Crownkeep Stair Transition", 0.15)
    a = b.a
    rng = random.Random(7701)
    st, dk, moss = mats_for("stone", "stone_dark", "moss")
    L, hs = MOD, 1.2                    # hs = half width of the rampart-stair body

    def lerp(p, q, x):
        return p + (q - p) * x / L
    mk = b.new_parts()
    morph_x(a, "body", [(-hs, 0), (hs, 0), (hs, BREAK), (hs, WALK), (-hs, WALK), (-hs, BREAK)],
            [(-BASE, 0), (BASE, 0), (TOP, BREAK), (TOP, WALK), (-TOP, WALK), (-TOP, BREAK)], 0.0, L, st)
    morph_x(a, "plinth course", rect(-hs - 0.04, -hs + 0.05, 1.3, 1.5), rect(-1.15, -0.95, 1.3, 1.5), 0.0, L, dk)
    # 2 cm proud of the wall face at x = L so that it does not lie coplanar with the body
    morph_x(a, "coping", rect(-1.10, -0.40, 6.9, 7.1), rect(-1.02, -0.30, 6.9, 7.1), 0.0, L, dk)
    morph_x(a, "parapet", rect(-1.20, -0.70, WALK, WALK + 0.8), rect(-1.0, -0.5, WALK, WALK + 0.8), 0.0, L, st)
    # the stair landing has no inner curb: it rises here and ends in the wall_run section (6.995 .. 7.445)
    xa, xb = 0.35, 1.3
    ea, eb = lerp(hs, TOP, xa), lerp(hs, TOP, xb)
    ring_solid(a, "inner curb", [[(x, YC + dy, z) for dy, z in rect(e - 0.3, e, 6.995, zt)]
                                 for x, e, zt in ((xa, ea, 7.06), (xb, eb, 7.445), (L, TOP, 7.445))], st)
    ang = math.degrees(math.atan2(0.2, L))
    for k, (x, w, h) in enumerate(((1.1, 1.0, 0.95), (3.35, 1.05, 0.9))):
        bx(a, f"merlon {k}", (w, 0.5, h), st, loc=(x, YC + lerp(-0.95, -0.75, x), WALK + 0.8 + h / 2), rot=(0, 0, ang))
    x = 2.7
    face = YC + lerp(-hs, -TOP, x)
    bx(a, "slit frame", (0.36, 0.1, 1.15), dk, loc=(x, face - 0.02, 4.3), rot=(0, 0, ang))
    bx(a, "slit", (0.14, 0.12, 0.85), dk, loc=(x, face - 0.06, 4.3), rot=(0, 0, ang))
    for k, (x, z) in enumerate(((0.9, 5.6), (1.5, 2.9), (3.7, 5.9), (3.6, 2.4), (0.8, 3.9))):
        bx(a, f"mottle {k}", (rng.uniform(0.45, 0.9), 0.07, rng.uniform(0.25, 0.4)), dk,
           loc=(x, YC + lerp(-hs, -TOP, x) - 0.03, z), rot=(0, 0, ang))
    for k, x in enumerate((1.3, 3.5)):
        C.foliage(a, f"moss {k}", rng.uniform(0.35, 0.5), moss, loc=(x, YC - lerp(1.3, 1.5, x), 0.22), seed=7710 + k,
                  lobes=2, detail=0, squash=0.45, jag=0.2)
    finish(b, part, b.parts_since(mk), (1, 1, 2), "morphs the rampart-stair landing section (x = 0) into the wall-straight section (x = 4.48 m), deck flush at 7.0 m")
    b.col_hull("body", [(x, YC + s * w, z) for x, w in ((0, hs), (L, TOP)) for s in (-1, 1) for z in (0, WALK)], part)
    b.col_hull("batter", [(x, YC + s * w, z) for x, w, z in ((0, hs, 0), (0, hs, BREAK), (L, BASE, 0), (L, TOP, BREAK)) for s in (-1, 1)], part)
    b.col_hull("outer parapet", [(x, YC + dy, z) for x, dys in ((0, (-1.2, -0.7)), (L, (-1.0, -0.5))) for dy in dys for z in (WALK, WALK + 1.0)], part)
    return b, extra("Crownkeep connector between the top of the rampart stair and a straight wall.",
                    "ROOT = grid-cell corner; MOD pivot = cell min corner; stair joins at x=0, wall at x=4.48 m, outer face -Y; rotate in 90-degree steps, never mirror",
                    "Only fits a stair climbing toward +X (the outer parapet is on the right-hand side of the climb). The inner curb has no proxy, as on wall-straight.", "build_transition")


# ================================================================== wall corner without tower (1 x 1 cell)
def build_corner():
    part = "wall-corner"
    b = new(part, "Greenvale Crownkeep Wall Corner", 0.15)
    a = b.a
    rng = random.Random(7801)
    st, dk, moss, leaf = mats_for("stone", "stone_dark", "moss", "leaf")
    o, i_ = YC + TOP, YC - TOP          # outer corner (o, i_), inner corner (i_, o)
    mk = b.new_parts()
    sweep_corner(a, "body", [(BASE, 0), (TOP, BREAK), (TOP, WALK), (-TOP, WALK), (-TOP, BREAK), (-BASE, 0)], st)
    sweep_corner(a, "plinth course", rect(0.95, 1.15, 1.3, 1.5), dk)
    sweep_corner(a, "coping", rect(0.30, 1.02, 6.9, 7.1), dk)      # 2 cm proud, see build_transition
    sweep_corner(a, "parapet", rect(0.5, 1.0, WALK, WALK + 0.8), st)
    sweep_corner(a, "inner curb", rect(-1.0, -0.7, 6.995, 7.445), st)
    z0 = WALK + 0.8
    C.loft(a, "corner merlon", [(z, [(o - 0.9, i_), (o, i_), (o, i_ + 0.9), (o - 0.5, i_ + 0.9), (o - 0.5, i_ + 0.5), (o - 0.9, i_ + 0.5)])
                                for z in (z0, z0 + 0.95)], st)
    bx(a, "merlon x", (0.98, 0.5, 0.95), st, loc=(0.95, YC - 0.75, z0 + 0.475), rot=(0, 0, 0.8))
    bx(a, "merlon y", (0.5, 0.95, 0.45), st, loc=(YC + 0.75, MOD - 0.95, z0 + 0.225), rot=(0, 0, -0.8))      # broken stump
    for nm, w, t, h, off in (("slit frame", 0.36, 0.1, 1.15, 0.02), ("slit", 0.14, 0.12, 0.85, 0.06)):
        bx(a, f"{nm} x", (w, t, h), dk, loc=(1.6, i_ - off, 4.3))
        bx(a, f"{nm} y", (t, w, h), dk, loc=(o + off, MOD - 1.6, 4.3))
    for k in range(8):
        w, h, u, z = rng.uniform(0.45, 0.9), rng.uniform(0.25, 0.4), rng.uniform(0.6, 2.6), rng.uniform(1.9, 6.4)
        if k % 2:
            bx(a, f"mottle {k}", (0.07, w, h), dk, loc=(o + 0.03, MOD - u, z))
        else:
            bx(a, f"mottle {k}", (w, 0.07, h), dk, loc=(u, i_ - 0.03, z))
    for k, (x, y) in enumerate(((1.1, YC - 1.5), (YC + 1.5, MOD - 1.0), (YC + 1.4, YC - 1.4))):
        C.foliage(a, f"moss {k}", rng.uniform(0.35, 0.5), moss, loc=(x, y, 0.22), seed=7810 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    C.foliage(a, "ivy", 0.5, leaf, loc=(YC + 1.1, 2.0, 2.9), seed=7820, lobes=2, detail=0, squash=0.55, jag=0.18)
    finish(b, part, b.parts_since(mk), (1, 1, 2), "tower-less 90-degree wall corner: mitred wall-straight section, walk at 7.0 m, outer faces -Y and +X")
    b.col_box("body x", (o, 2 * TOP, WALK), (o / 2, YC, WALK / 2), part)
    b.col_box("body y", (2 * TOP, MOD - o, WALK), (YC, (o + MOD) / 2, WALK / 2), part)

    def leg(d, z, turned):              # half of the mitred plan at half width d
        pts = [(0, YC - d), (YC + d, YC - d), (YC - d, YC + d), (0, YC + d)]
        return [((MOD - y, MOD - x, z) if turned else (x, y, z)) for x, y in pts]
    for nm, turned in (("batter x", False), ("batter y", True)):
        b.col_hull(nm, leg(BASE, 0, turned) + leg(TOP, BREAK, turned), part)
    b.col_box("outer parapet x", (o, 0.5, 1.0), (o / 2, i_ + 0.25, WALK + 0.5), part)
    b.col_box("outer parapet y", (0.5, MOD - i_ - 0.5, 1.0), (o - 0.25, (i_ + 0.5 + MOD) / 2, WALK + 0.5), part)
    return b, extra("Crownkeep wall corner without a tower: 90-degree turn of the curtain wall with a continuous wall walk.",
                    "ROOT = grid-cell corner; MOD pivot = cell min corner; wall-straight joins at x=0 (unrotated) and at y=4.48 m (rotated 90 deg); outer faces -Y and +X; rotate in 90-degree steps, never mirror",
                    "Outer (convex) corner only: the parapet is on the outside of the turn. The inner curb has no proxy, as on wall-straight.", "build_corner")


# ================================================================== foundation skirts
def offset_poly(poly, dists):
    """Move edge i (poly[i] -> poly[i+1], counter-clockwise) outward by dists[i] and intersect neighbouring edges."""
    n, lines = len(poly), []
    for i in range(n):
        p, q = Vector(poly[i]), Vector(poly[(i + 1) % n])
        u = (q - p).normalized()
        lines.append((p + Vector((u.y, -u.x)) * dists[i], u))
    out = []
    for i in range(n):
        (p, u), (q, v) = lines[i - 1], lines[i]
        t = (q - p).cross(v) / u.cross(v)
        out.append(tuple(p + u * t))
    return out


def skirt_solid(a, tag, poly, chain, rng, m, raster=None, blocks=0.9):
    """Battered foundation block under the counter-clockwise footprint `poly` (closed solid, vertical at `chain` edges),
    with a dark string course and a few proud blocks. raster = (nx, ny) splits the faces on SPLIT planes."""
    st, dk = m
    n = len(poly)
    d = [0.0 if i in chain else BATTER for i in range(n)]
    bm = C.bm_loft([(-DEPTH, offset_poly(poly, d)), (0.0, poly)])
    planes = [((0, 0, -DEPTH / 2), (0, 0, 1))]
    if raster:
        planes += [((k * SPLIT, 0, 0), (1, 0, 0)) for k in range(1, raster[0])]
        planes += [((0, k * SPLIT, 0), (0, 1, 0)) for k in range(1, raster[1])]
    for co, no in planes:
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-5, plane_co=co, plane_no=no)
    C.emit(a, f"{tag} mass", bm, st)
    # string course; 1 cm short of chained ends so that its end face is not coplanar with the mass
    C.loft(a, f"{tag} course", [(z, offset_poly(poly, [-0.01 if i in chain else BATTER * -z / DEPTH + 0.07 for i in range(n)]))
                                for z in (-0.55, -0.3)], dk)
    tilt = -math.degrees(math.atan2(BATTER, DEPTH))
    for i in range(n):
        p, q = Vector(poly[i]), Vector(poly[(i + 1) % n])
        length = (q - p).length
        if i in chain or length < 1.8:
            continue
        u = (q - p) / length
        for k in range(max(1, round(length * blocks))):
            w, h, z = rng.uniform(0.45, 0.95), rng.uniform(0.25, 0.42), rng.uniform(-4.0, -0.95)
            s = rng.uniform(0.15 + w / 2, length - 0.15 - w / 2)
            c = p + u * s + Vector((u.y, -u.x)) * (BATTER * -z / DEPTH + 0.01)
            bx(a, f"{tag} block {i}-{k}", (w, 0.12, h), dk if rng.random() < 0.7 else st, loc=(c.x, c.y, z),
               rot=(tilt, 0, math.degrees(math.atan2(u.y, u.x))))


def skirt_hull(b, name, poly, chain, part):
    d = [0.0 if i in chain else BATTER for i in range(len(poly))]
    b.col_hull(name, [(*p, 0.0) for p in poly] + [(*p, -DEPTH) for p in offset_poly(poly, d)], part)


def box_poly(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]          # edges: 0 = -Y, 1 = +X, 2 = +Y, 3 = -X


def skirt(part, name, seed, cells, solids, hulls, desc, pivot, notes, note):
    """solids: (tag, poly, chain edges, raster); hulls: (name, poly, chain edges)."""
    b = new(part, name, DEPTH)
    rng = random.Random(seed)
    m = mats_for("stone", "stone_dark")
    mk = b.new_parts()
    for tag, poly, chain, raster in solids:
        skirt_solid(b.a, tag, poly, chain, rng, m, raster)
    finish(b, part, b.parts_since(mk), (*cells, 1), note)
    for nm, poly, chain in hulls:
        skirt_hull(b, nm, poly, chain, part)
    return b, extra(desc, "ROOT = grid-cell corner at z = 0 (top of the skirt); same placement and rotation as the piece above; " + pivot,
                    "Hangs 4.48 m (16 studs) below z = 0. " + notes, f"skirt {part}")


def build_skirt_wall():
    # ledge between lx0 and lx1 carries what lies outside the wall base: wall-straight rubble (y from 0.06 m), wall-breach
    # shore feet and rubble (y -0.17 .. 4.54 m). Its rear edge stays inside the cell (the keep block may stand behind it).
    L, y0, y1, lx0, lx1, ly0, ly1 = 3 * MOD, YC - BASE, YC + BASE, 3.9, 11.5, -0.25, 4.46
    poly = [(0, y0), (lx0, y0), (lx0, ly0), (lx1, ly0), (lx1, y0), (L, y0), (L, y1), (lx1, y1), (lx1, ly1), (lx0, ly1), (lx0, y1), (0, y1)]
    return skirt("skirt-wall", "Greenvale Crownkeep Skirt Wall", 7901, (3, 1), [("skirt", poly, (5, 11), (6, 2))],
                 [("skirt", box_poly(0, y0, L, y1), (1, 3)), ("ledge", box_poly(lx0, ly0, lx1, ly1), ())],
                 "Crownkeep foundation skirt, 3x1 cells, under wall-straight, wall-breach and rampart-stair.", "chains along X (vertical ends)",
                 "The middle ledge (x 3.9 .. 11.5 m, y -0.25 .. 4.46 m) carries the rubble and shore feet of the walls and is a plain step under "
                 "rampart-stair; at the bottom it reaches 0.7 m in front of and 0.43 m behind the cell. The rampart-stair body is narrower than the "
                 "wall base (+-1.2 m), leaving a 0.35 m ledge.",
                 "battered foundation with a projecting middle ledge; vertical ends for chaining")


def build_skirt_straight1():
    poly = box_poly(0.0, YC - BASE, MOD, YC + BASE)
    return skirt("skirt-straight1", "Greenvale Crownkeep Skirt Straight 1", 7911, (1, 1), [("skirt", poly, (1, 3), (2, 2))], [("skirt", poly, (1, 3))],
                 "Crownkeep foundation skirt, 1x1 cell, under stair-transition.", "chains along X (vertical ends)",
                 "Top is the wall base width over the whole cell, so a ledge of up to 0.35 m shows at the stair end.",
                 "battered foundation under stair-transition; vertical ends for chaining")


def build_skirt_corner():
    o, i_ = YC + BASE, YC - BASE
    poly = [(0, i_), (o, i_), (o, MOD), (i_, MOD), (i_, o), (0, o)]      # chain edges: 2 = +Y end, 5 = -X end
    return skirt("skirt-corner", "Greenvale Crownkeep Skirt Corner", 7921, (1, 1), [("skirt", poly, (2, 5), (2, 2))],
                 [("leg x", [(0, i_), (o, i_), (i_, o), (0, o)], (1, 3)), ("leg y", [(o, i_), (o, MOD), (i_, MOD), (i_, o)], (1, 3))],
                 "Crownkeep foundation skirt under wall-corner.", "chains at x=0 and y=4.48 m", "Collision is two convex halves split on the mitre.",
                 "battered L-shaped foundation under wall-corner; vertical chain ends")


def build_skirt_tower():
    n, r = 12, 4.30 / math.cos(math.pi / 12)      # inscribed radius 4.30 m covers the uneven visual drum base (max 4.24 m measured)
    drum = [(MOD + r * math.cos(2 * math.pi * (k + 0.5) / n), MOD + r * math.sin(2 * math.pi * (k + 0.5) / n)) for k in range(n)]
    sx = box_poly(MOD, YC - BASE, 2 * MOD, YC + BASE)
    sy = box_poly(YC - BASE, MOD, YC + BASE, 2 * MOD)
    return skirt("skirt-tower", "Greenvale Crownkeep Skirt Tower", 7931, (2, 2),
                 [("drum", drum, (), None), ("stub x", sx, (1, 3), (4, 2)), ("stub y", sy, (0, 2), (2, 4))],
                 [("drum", drum, ()), ("stub x", sx, (1, 3)), ("stub y", sy, (0, 2))],
                 "Crownkeep foundation skirt under corner-tower and corner-tower-b, including both wall stubs.", "chains at x=8.96 m and y=8.96 m",
                 "The drum foot reaches about 0.3 m outside the 2x2 block at the bottom.", "12-sided battered drum foundation plus two wall-stub foundations")


def build_skirt_gate():
    poly = box_poly(0.0, YC - BASE, 3 * MOD, 8.25)      # gatehouse base: y 0.74 .. 8.20 m, x 0.2 .. 13.24 m
    return skirt("skirt-gate", "Greenvale Crownkeep Skirt Gate", 7941, (3, 2), [("skirt", poly, (1, 3), (6, 4))], [("skirt", poly, (1, 3))],
                 "Crownkeep foundation skirt under the gatehouse, full block width; its top is the passage floor.", "chains along X (vertical ends)",
                 "The front batter continues the wall skirts.", "battered block foundation under the gatehouse; vertical X ends")


def build_skirt_keep():
    s, x0, x1, y0 = 3 * MOD, 3.0, 7.9, -0.6             # keep steps: x 4.52 .. 6.32 m, down to y = -0.48 m
    poly = [(0, 0), (x0, 0), (x0, y0), (x1, y0), (x1, 0), (s, 0), (s, s), (0, s)]
    return skirt("skirt-keep", "Greenvale Crownkeep Skirt Keep", 7951, (3, 3), [("skirt", poly, (), (6, 6))],
                 [("block", box_poly(0, 0, s, s), ()), ("landing", box_poly(x0, y0, x1, 2.0), (2,))],
                 "Crownkeep foundation skirt under the keep, with a landing for the forebuilding steps.", "no chained ends",
                 "Reaches 0.6 m (landing, at z = 0) and 1.05 m (at the bottom) in front of the cell and 0.45 m outside it on the other sides.",
                 "battered block foundation under the keep with a projecting landing in front of the door")


BUILDERS = {PREFIX + "stair-transition": build_transition, PREFIX + "wall-corner": build_corner, PREFIX + "skirt-wall": build_skirt_wall,
            PREFIX + "skirt-straight1": build_skirt_straight1, PREFIX + "skirt-corner": build_skirt_corner, PREFIX + "skirt-tower": build_skirt_tower,
            PREFIX + "skirt-gate": build_skirt_gate, PREFIX + "skirt-keep": build_skirt_keep}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ids = list(BUILDERS)
    if "--only" in argv:
        only = set(argv[argv.index("--only") + 1].split(","))
        bad = sorted(only - set(BUILDERS))
        if bad:
            raise SystemExit(f"refusing foreign/unknown ids: {bad} (this driver owns {sorted(BUILDERS)})")
        ids = [i for i in ids if i in only]
    replace = "--replace" in argv
    existing = [i for i in ids if (REPO / "assets/source" / f"{i}.blend").exists()]
    if existing and not replace:
        raise SystemExit(f"refusing to overwrite existing .blend of {existing} (use --replace)")
    for cid in ids:
        b, ex = BUILDERS[cid]()
        gv_lib.finalize(b, ex, previews="--no-previews" not in argv, replace=replace, trim=True)
        patch_spec(cid, ex["max_triangles"])


if __name__ == "__main__":
    main()
