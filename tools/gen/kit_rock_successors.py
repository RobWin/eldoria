"""Successors of the old rock modules in the style of the modular rock kit, pilot ENV-770..ENV-777 (Blender headless).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/kit_rock_successors.py -- [--dry] [--no-write] [--previews] [--sheets DIR] [--only KEY,KEY]

--dry checks only; --no-write skips the source, spec, sidecars and exports but still renders; --previews writes the four views
of each module (Git-ignored); --sheets DIR writes the comparison sheet and the assembled cliff row to DIR.

Own build and write step: assets/source/eldoria-robelior-rock-successors.blend, assets/specs/robelior-rock-successors.json, the
sidecars ENV-77x.json and, Git-ignored, the visual and collision GLBs. robelior_rock.py and robelior_ridge_kit.py are imported
only (crag, cap, palettes, make_objects, checks, exporters); their run/write_outputs are never called.

Frame: studs (make_objects applies 0.28), front -Y, pivot = middle of the cell on the underside.
Cliff set (ENV-773..777): cell depth 16, height 16, back flat at y = +8, same cells, joining faces and collision boxes as the
  env-toydwarf-cliff modules, but not the same rock surface: replace whole runs. The grass top is made of single faceted lumps.
  On every joining face the same group (seam_group, one fixed seed: two lumps, one filling rock, one foot stone) stands half in
  each module; it is cut on the joint plane, so the two halves are one piece again. The other rocks only lean against the plane.
  Colours are lit from above only (robelior_ridge_kit._lum), because corners and walls are turned by 90 degrees.
"""
from __future__ import annotations

import json
import math
import random
import sys
import zlib
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import robelior_rock as RR  # noqa: E402
import robelior_ridge_kit as RK  # noqa: E402

REPO, S = RR.REPO, RR.S
KIT = "robelior-rock-successors"
BLEND = f"eldoria-{KIT}.blend"
BUILT = "2026-12-29"
H, HALF = 16.0, 8.0                      # cell height, half cell depth
FRONT = -6.6                             # front face of the collision box
UP = 1.8
BED = H - 0.66                           # flat green filling under the lumps, only seen in the creases between them
TOP_SINK = 0.7                           # the visible top may lie this far below the walkable collision top

# The only place where colours are chosen; everything is taken from the kit, so a new kit basalt arrives here by itself.
PAL = {"grey": RK.STONE, "basalt": RK.DARK}


# ------------------------------------------------------------------ pieces on a scratch part, then cut into the cell
class Scratch:
    """What crag() needs of a module, with its own part, so that a piece can be turned and cut before it joins the module."""

    def __init__(self, mid, rng, stone):
        self.id, self.rng, self.stone, self.P = mid, rng, stone, RR.Part()

    def part(self):
        return self.P


def lump(P, rng, x, y, w, d, rot=0.0, peak=H - 0.05, th=2.9, front=False):
    """One chunky grass lump: chunk_points() of the kit with cut corners and a wide chamfer, so that it reads as a single piece;
    front = the lower edge hangs down unevenly as a lip."""
    turn = math.radians(rot)
    c, sn = math.cos(turn), math.sin(turn)
    for _ in range(12):
        pts = RR.chunk_points(rng, (w, d, th), jag=0.045, cuts=4, bulge=0.05)
        tx, ty = rng.uniform(-0.035, 0.035), rng.uniform(-0.035, 0.035)         # each lump leans its own way
        for p in pts:
            if p.z > th * 0.6:
                p.z += tx * p.x + ty * p.y
            elif p.z < th * 0.3:
                p.z += rng.uniform(-0.1, 0.4) - (rng.uniform(0.0, 0.9) if front and p.y < 0 else 0.0)
                p.x, p.y = p.x * 0.94, p.y * 0.94
        bm = RR.hull_bm([Vector((x + p.x * c - p.y * sn, y + p.x * sn + p.y * c, p.z)) for p in pts])
        top = [e for e in bm.edges if max(v.co.z for v in e.verts) > th * 0.6 and e.calc_face_angle(0.0) > math.radians(28)]
        bmesh.ops.bevel(bm, geom=top, offset=0.75, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        dz = peak - max(v.co.z for v in bm.verts)
        for v in bm.verts:
            v.co.z += dz
        k = len(P.chunks)
        P.add_bm(bm, RK._grass(rng))
        if len(P.chunks) > k:
            return
        P.skipped -= 1
    raise RuntimeError(f"no closed lump at {x, y}")


def bed(P, rng, lo, hi, top):
    P.add_bm(RR.hull_bm([Vector((x, y, z)) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (13.3, top)]), RK._grass(rng))


def graft(dst, src, frame=None, cell=None):
    """Copy the closed shells of src into dst, turned by frame and cut at the planes of cell (lo, hi). Triangle colours are
    kept, a cut face gets the mean colour of its shell."""
    frame = frame or Matrix.Identity(4)
    planes = []
    if cell:
        for ax in range(3):
            e = Vector([float(i == ax) for i in range(3)])
            planes += [(cell[0], -e), (cell[1], e)]
    for t0, t1, v0, v1 in src.chunks:
        cut = tuple(0.85 * sum(c[i] for c in src.col[t0:t1]) / (t1 - t0) for i in range(3))
        bm = bmesh.new()
        lay = bm.faces.layers.int.new("tri")
        vs = [bm.verts.new(frame @ v) for v in src.V[v0:v1]]
        for t in range(t0, t1):
            bm.faces.new([vs[i - v0] for i in src.T[t]])[lay] = t + 1
        for co, no in planes:
            ds = [no.dot(v.co - co) for v in bm.verts]
            if not ds or max(ds) <= 1e-4:
                continue
            if min(ds) >= -1e-4:
                bmesh.ops.delete(bm, geom=list(bm.verts), context="VERTS")
                break
            bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), dist=1e-4, plane_co=co, plane_no=no, clear_outer=True)
            rim = [e for e in bm.edges if len(e.link_faces) == 1]
            for f in bmesh.ops.holes_fill(bm, edges=rim, sides=0)["faces"]:
                f[lay] = 0
        for d in (0.015, 0.005, 0.0005):                    # merge slivers of the cut; more gently where that would tear the shell
            t = bm.copy()
            bmesh.ops.remove_doubles(t, verts=list(t.verts), dist=d)
            bmesh.ops.dissolve_degenerate(t, dist=d * 0.7, edges=list(t.edges))
            bmesh.ops.triangulate(t, faces=list(t.faces))
            if all(len(e.link_faces) == 2 for e in t.edges):
                break
            if d > 0.001:
                t.free()
        bm.free()
        bm = t
        lay = bm.faces.layers.int["tri"]
        if not bm.faces:
            bm.free()
            continue
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        RR.req(all(len(e.link_faces) == 2 for e in bm.edges), f"graft: open shell {t0}")
        base, first = len(dst.V), len(dst.T)
        bm.verts.index_update()
        dst.V += [v.co.copy() for v in bm.verts]
        for f in bm.faces:
            dst.T.append(tuple(base + v.index for v in f.verts))
            dst.col.append(src.col[f[lay] - 1] if f[lay] else cut)
        dst.chunks.append((first, len(dst.T), base, len(dst.V)))
        bm.free()


# ------------------------------------------------------------------ cliff set
def frame(x, y, deg):
    return Matrix.Translation((x, y, 0.0)) @ Matrix.Rotation(math.radians(deg), 4, "Z")


def rocks(sc, items, bevel=0.4):
    """items: (s, t, rs, rt, h, grass on top). Lower rocks stand before higher ones, so ledges appear.
    Built UP times larger and shrunk: the grass slab of crag() has a fixed thickness made for rocks of ridge size."""
    big = Scratch(sc.id, sc.rng, sc.stone)
    for s, t, rs, rt, h, cov in items:
        RK.crag(big, RK._line, s * UP, t * UP, rs * UP, rt * UP, h * UP, top=0.82, lean=0.4 * UP, bevel=bevel * UP if h > 3 else 0.0,
                cover="grass" if cov else None, tilt=0.1)
    graft(sc.P, big.P, Matrix.Diagonal((1 / UP, 1 / UP, 1 / UP, 1.0)))


def seam_group():
    """What stands on every joint of the set, centred on s = 0. Always the same, whatever the module."""
    sc = Scratch("seam", random.Random(zlib.crc32(f"{KIT}:seam".encode())), PAL["grey"])
    P = sc.P
    RK.crag(sc, RK._line, 0.0, 0.2, 2.6, 0.9, 13.2, top=0.9, bevel=0.0, tilt=0.05)      # closes the view between the rocks of both modules
    RK.crag(sc, RK._line, -0.3, -7.1, 1.4, 1.3, 1.9, top=0.6, bevel=0.2, tilt=0.35)
    v0 = P.chunks[-1][2]
    tip = min(P.V[v0:], key=lambda v: v.y).copy()           # its foremost point lies on the joint and is the front of every cell
    P.V[v0:] = [v + Vector((-tip.x, -HALF - tip.y, 0)) for v in P.V[v0:]]
    bed(P, sc.rng, (-4.2, -6.0), (4.2, 9.0), BED)
    lump(P, sc.rng, 0.2, -3.5, 8.8, 8.6, 4, H - 0.1, 3.1, front=True)
    lump(P, sc.rng, -0.2, 4.0, 9.4, 8.6, -4, H)
    v0 = P.chunks[-1][2]                                    # its peak lies on the joint: the top of every cell is exactly H
    top = max(P.V[v0:], key=lambda v: v.z).copy()
    P.V[v0:] = [v - Vector((top.x, 0, 0)) for v in P.V[v0:]]
    return P


SEAM = {"x-": lambda w: frame(-w, 0, 0), "x+": lambda w: frame(w, 0, 0), "y+": lambda w: frame(0, HALF, 90), "y-": lambda w: frame(0, -HALF, -90)}


def fit(m, seams):
    """Exact cell: every part is stretched on each side onto the nominal half size; a joining side must need no stretch."""
    vs = [v for p in m.parts.values() for v in p.V]
    m.fit_xy = {}
    f = {}
    for ax in (0, 1):
        for sg in (-1, 1):
            side = [sg * v[ax] for v in vs if sg * v[ax] > 0.5]
            nm = f"{'xy'[ax]}{'-+'[sg > 0]}"
            RR.req(side, f"{m.id}: no vertices on side {nm}")
            f[ax, sg] = m.nominal[ax] / 2 / max(side) if side else 1.0
            m.fit_xy[nm] = round(f[ax, sg], 4)
            RR.req(abs(f[ax, sg] - 1) < (1e-3 if nm in seams else 0.1), f"{m.id}: side {nm} far from nominal ({f[ax, sg]:.3f})")
    for p in m.parts.values():
        p.V = [Vector((v.x * f[0, 1 if v.x > 0 else -1], v.y * f[1, 1 if v.y > 0 else -1], v.z)) for v in p.V]
    vs = [v for p in m.parts.values() for v in p.V]
    lo, hi = ([fn(v[i] for v in vs) for i in range(3)] for fn in (min, max))
    want = [-m.nominal[0] / 2, -m.nominal[1] / 2, 0.0], [m.nominal[0] / 2, m.nominal[1] / 2, m.nominal[2]]
    assert all(abs(a - b) < 0.01 for a, b in zip(lo + hi, want[0] + want[1])), f"{m.id}: box {lo} {hi} is not nominal {want}"


def cliff(m, seams, core, groups, lumps, boxes):
    """core: (lo, hi) plan of the filling; groups: (frame, rocks); lumps: (x, y, w, d, turn, front)."""
    m.grey, m.tri_limit, m.seams, m.walk = True, RR.TRI_LIMIT_MESH, seams, boxes
    m.grid_note = "16 stud grid, joins the other modules of the set"
    w = m.nominal[0] / 2
    cell = Vector((-w, -HALF, 0.0)), Vector((w, HALF, H))
    P = m.part()
    fill = RR.Part()
    pts = [Vector((x, y, z)) for x in (core[0][0], core[1][0]) for y in (core[0][1], core[1][1]) for z in (0.0, 13.8)]
    fill.add_bm(RR.hull_bm(pts), RK._colour(m.rng, PAL["grey"], None))
    graft(P, fill, None, cell)
    for deg, items in groups:
        sc = Scratch(m.id, m.rng, PAL["grey"])
        rocks(sc, items, 0.0 if deg == 180 else 0.4)                     # the back stands against the mountain: no chamfers there
        graft(P, sc.P, frame(0, 0, deg), cell)
    top = RR.Part()
    edge = {sd: 0.4 if sd in seams else 2.0 if sd == "y-" else 0.8 if "y-" in seams else 1.6 for sd in ("x-", "x+", "y-")}
    bed(top, m.rng, (-w + edge["x-"], -HALF + edge["y-"]), (w - edge["x+"], HALF - 0.4), BED - 0.03)
    for i, (x, y, lw, ld, rot, front) in enumerate(lumps):
        rng = random.Random(zlib.crc32(f"{KIT}:{m.key}:lump:{int((x + w) // 16)}:{i}".encode()))      # own seed per cell and lump
        lump(top, rng, x, y, lw, ld, rot, H - rng.uniform(0.03, 0.22), rng.uniform(2.6, 3.2), front)
    graft(P, top, None, cell)
    for i, sd in enumerate(seams):
        grp = seam_group()
        if i and len(seams) == 2 and "x+" not in seams:             # corners: the lumps of both joints cross, so the second one dips away from its joint
            grp.V = [Vector((v.x, v.y, v.z - 0.05 * min(1.0, abs(v.x)))) if v.z > 13.0 else v for v in grp.V]
        graft(P, grp, SEAM[sd](w), cell)
    fit(m, seams)
    for nm, lo, hi in boxes:
        m.box(nm, lo, hi)
    RR.req(not getattr(P, "skipped", 0), f"{m.id}: chunk skipped")


FULL = 15.2


def m_cliff_wall(m):
    cliff(m, ("x-", "x+"), ((-15, -4.0), (15, 4.6)), [
        (0, [(-12.5, -2.6, 3.7, 3.5, FULL, 0), (-6.2, -2.2, 3.5, 3.7, FULL, 0), (0.4, -3.0, 3.6, 3.7, FULL, 0), (6.6, -2.2, 3.4, 3.6, FULL, 0), (12.6, -2.8, 3.6, 3.5, FULL, 0),
             (-13.6, -5.0, 2.3, 2.6, 7.4, 1), (-8.9, -5.2, 2.5, 2.4, 4.8, 1), (-4.0, -5.0, 2.6, 2.7, 9.8, 1), (5.4, -5.0, 2.7, 2.7, 11.0, 1), (9.7, -5.3, 2.3, 2.4, 6.2, 1),
             (13.9, -5.0, 2.0, 2.4, 9.0, 1), (1.6, -6.9, 1.4, 0.9, 1.8, 0)]),
        (180, [(-12.6, -4.6, 3.6, 3.1, FULL, 0), (-6.4, -3.9, 3.3, 3.2, FULL, 0), (-0.4, -4.7, 3.3, 3.1, FULL, 0), (6.0, -4.0, 3.4, 3.2, FULL, 0), (12.4, -4.6, 3.8, 3.1, FULL, 0),
               (-8.8, -5.8, 2.5, 2.1, 8.4, 1), (3.4, -5.8, 2.4, 2.1, 5.6, 1), (8.4, -5.8, 2.3, 2.1, 10.4, 1)])],
          [(-8.2, -3.3, 9.6, 8.8, -5, 1), (0.3, -3.6, 9.2, 8.2, 6, 1), (8.4, -3.4, 9.4, 8.8, -3, 1), (-8.0, 3.8, 10.4, 8.4, 5, 0), (0.6, 3.6, 9.4, 8.8, -5, 0), (8.6, 3.9, 9.6, 8.2, 4, 0)],
          [("cliff", (-16, FRONT, 0), (16, HALF, H))])


def ring(front=5.0, x0=-5.2, x1=5.2):
    """Eight upright rocks around a 16 stud cell, so that no side is a plain face."""
    return [(x0, -front, 2.9, 2.8, FULL, 0), (0.2, -front + 0.7, 2.8, 2.9, FULL, 0), (x1, -front, 2.8, 2.8, FULL, 0), (x0, 0.2, 2.8, 2.7, FULL, 0), (x1, 0.4, 2.8, 2.8, FULL, 0),
            (x0, 5.0, 2.9, 2.9, FULL, 0), (0.0, 4.3, 2.9, 2.9, FULL, 0), (x1, 5.1, 2.8, 2.8, FULL, 0)]


def m_cliff_end(m, sg):
    """sg = -1: closes a row on its left side (joins at x+), +1: on its right side."""
    turn = sg * 90                                                          # the free side
    lumps = [(0.0, -3.5, 7.4, 8.4, sg * 5, 1), (sg * 4.7, -3.7, 6.6, 8.0, -sg * 6, 1), (-sg * 0.2, 3.8, 7.6, 8.6, -sg * 4, 0), (sg * 4.6, 3.7, 6.8, 8.6, sg * 5, 0)] if sg < 0 else [
        (0.6, -3.6, 8.6, 8.2, 7, 1), (5.0, -2.4, 5.8, 10.6, -5, 1), (2.6, 4.0, 10.8, 8.2, -4, 0)]
    cliff(m, ("x+" if sg < 0 else "x-",), ((min(sg * 4.6, -sg * 7), -4.0), (max(sg * 4.6, -sg * 7), 4.6)), [
        (0, ring(3.6, *sorted((-sg * 5.2, sg * 4.3))) + [(-sg * 4.6, -5.2, 2.4, 2.4, 7.0, 1), (sg * 0.6, -5.4, 2.4, 2.3, 4.6, 1), (sg * 5.0, -4.8, 2.6, 2.7, 10.2, 1), (sg * 2.8, -6.9, 1.2, 1.0, 1.8, 0)]),
        (turn, [(-0.6 * sg, -5.8, 2.6, 1.9, 6.4, 1), (4.2 * sg, -5.6, 2.3, 2.0, 9.2, 1)]),
        (180, [(sg * 1.8, -5.8, 2.4, 2.0, 8.0, 1)])],
          lumps, [("cliff-end", (min(sg * 7, -sg * 8), FRONT, 0), (max(sg * 7, -sg * 8), HALF, H))])


def m_cliff_corner_in(m):
    cliff(m, ("x-", "y-"), ((-4.6, -4.6), (4.6, 4.6)), [
        (0, ring() + [(-2.8, -5.9, 2.2, 1.9, 8.6, 1), (3.0, -5.9, 2.3, 1.9, 5.4, 1), (-6.2, -6.2, 1.4, 1.4, 4.0, 1)]),
        (90, [(2.6, -5.9, 2.3, 1.9, 9.4, 1)]),
        (180, [(-2.6, -5.9, 2.3, 1.9, 6.2, 1), (3.2, -5.9, 2.2, 1.9, 10.2, 1)])],
          [(3.8, -0.8, 8.6, 8.2, 5, 0), (4.4, 4.6, 7.2, 7.0, -5, 0), (-1.2, 3.7, 8.6, 8.8, 5, 0)],
          [("cliff-rear", (-8, FRONT, 0), (8, HALF, H)), ("cliff-side", (FRONT, -8, 0), (8, FRONT, H))])


def m_cliff_corner_out(m):
    cliff(m, ("x-", "y+"), ((-4.6, -4.0), (4.0, 4.6)), [
        (0, ring(3.8, -5.2, 3.8) + [(-4.8, -5.3, 2.4, 2.3, 6.6, 1), (0.4, -5.3, 2.3, 2.4, 4.4, 1), (4.9, -4.9, 2.8, 2.8, 9.8, 1), (2.4, -6.9, 1.4, 1.0, 1.6, 0)]),
        (90, [(0.4, -5.4, 2.4, 2.2, 7.4, 1), (4.8, -5.4, 2.4, 2.2, 10.6, 1), (-2.2, -6.8, 1.1, 1.0, 2.2, 0)])],
          [(0.0, -3.4, 8.2, 8.8, -5, 1), (4.6, -3.0, 6.8, 9.6, 6, 1), (0.6, 2.2, 9.4, 8.4, -6, 0)],
          [("cliff-corner", (-8, FRONT, 0), (-FRONT, HALF, H))])


# ------------------------------------------------------------------ props
def hexagon(sc, cx, cy, r, h, turn, splay, slope, rng, z0=0.0, cap=True):
    """Six-sided basalt column with an oblique cut top; splay moves the head outwards."""
    tilt, dirn = slope
    ring = [Vector((r * math.cos(turn + k * math.tau / 6), r * math.sin(turn + k * math.tau / 6), 0)) * rng.uniform(0.95, 1.04) for k in range(6)]
    pts = []
    for p in ring:
        z = z0 + h - (tilt * (0.5 + 0.5 * math.cos(math.atan2(p.y, p.x) - dirn)) if cap else 0.0)
        pts += [Vector((cx, cy, z0)) + p, Vector((cx + splay.x * z / 22, cy + splay.y * z / 22, z)) + p * 0.97]
    bm = RR.hull_bm(pts)
    edges = [e for e in bm.edges if max(v.co.z for v in e.verts) > z0 + 0.1]            # the ground edge stays sharp
    bmesh.ops.bevel(bm, geom=edges, offset=0.26, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
    tone = rng.uniform(0.82, 1.2)
    fn = RK._colour(rng, sc.stone, None)
    sc.P.add_bm(bm, lambda n, c: tuple(min(1.0, v * (tone if n.z < 0.6 else 1.12)) for v in fn(n, c)))


def m_basalt_columns(m):
    m.grey, m.tri_limit = False, RR.TRI_LIMIT_MESH
    rng, pitch, r = m.rng, 4.9, 2.95
    sc = Scratch(m.id, rng, PAL["basalt"])
    peak, cols = Vector((1.2, 2.6)), []
    for i in range(-4, 5):
        for j in range(-4, 5):
            c = Vector((pitch * (i + 0.5 * (j % 2)), pitch * 0.866 * j))
            if (c.x / 12.2) ** 2 + (c.y / 13.0) ** 2 > 1.0:
                continue
            d = ((c.x - peak.x) ** 2 / 150 + (c.y - peak.y) ** 2 / 190) ** 0.5
            h = max(2.2, 22.0 * (1 - 0.86 * min(1.0, d) ** 1.35) * rng.uniform(0.78, 1.0))
            cols.append((c, h))
    big = max(h for _c, h in cols)
    cols = [(c, h * 22.0 / big) for c, h in cols]
    for c, h in cols:
        hexagon(sc, c.x, c.y, r, h, math.pi / 6 + rng.uniform(-0.05, 0.05), c * 0.09, (rng.uniform(0.5, 2.0), rng.uniform(0, math.tau)), rng)
    for x, y, yaw, ln in ((-10.2, -11.6, 24, 5.6), (10.6, -10.4, -38, 4.4)):                          # fallen drums
        one = Scratch(m.id, rng, PAL["basalt"])
        hexagon(one, 0, 0, 1.9, ln, 0.0, Vector((0, 0)), (0.7, 1.0), rng)
        turn = frame(x, y, yaw) @ Matrix.Translation((0, 0, 1.55)) @ Matrix.Rotation(math.radians(90), 4, "Y") @ Matrix.Rotation(math.radians(30), 4, "Z")
        graft(sc.P, one.P, turn, (Vector((-99, -99, 0)), Vector((99, 99, 99))))
    for x, y, q, h in ((-12.4, 5.6, 1.6, 2.6), (12.6, 3.0, 1.5, 2.2), (2.6, -14.2, 1.5, 2.0), (-4.2, -13.8, 1.1, 1.3)):
        RK.crag(sc, RK._line, x, y, q, q, h, top=0.6, bevel=0.2, tilt=0.35, pal=PAL["basalt"])
    graft(m.part(), sc.P)
    for k, thr in enumerate((0.0, 7.0, 13.0, 17.5)):                                                  # four steps around the columns that are at least so high
        use = [(c, h) for c, h in cols if h >= thr]
        top = min(h for _c, h in use) if k == 0 else thr
        m.hull(f"columns-{k + 1}", [(c.x + r * 0.94 * math.cos(a), c.y + r * 0.94 * math.sin(a), z) for c, _h in use
                                     for a in (math.pi / 6 + n * math.tau / 6 for n in range(6)) for z in (0.0, max(top, 3.0) if k == 0 else top)])
    m.hull("columns-5", [(c.x + r * 0.9 * math.cos(n * math.tau / 6 + math.pi / 6), c.y + r * 0.9 * math.sin(n * math.tau / 6 + math.pi / 6), z)
                          for c, h in cols if h >= 19.0 for n in range(6) for z in (0.0, 20.0)])


def m_standing_stone(m, kind):
    """Built UP times larger and shrunk at the end: the clean-up distances of the kit are too coarse for stones of one stud."""
    m.grey, m.tri_limit, up = kind == "grey", RR.TRI_LIMIT_MESH, 2.5
    moss = "grass" if m.grey else None
    sc = Scratch(m.id, m.rng, PAL[kind])

    def put(s, t, rs, rt, h, lean=0.0, bevel=0.24, **k):
        RK.crag(sc, RK._line, s * up, t * up, rs * up, rt * up, h * up, lean=lean * up, bevel=bevel * up, pal=PAL[kind], **k)
    put(0.5, 0.5, 2.15, 1.55, 9.2, top=0.62, lean=0.3, tilt=0.34)
    put(-2.0, 0.1, 1.55, 1.75, 4.9, top=0.74, lean=0.2, tilt=0.4, cover=moss)
    put(2.7, -0.7, 1.15, 1.4, 2.9, top=0.66, tilt=0.35)
    put(0.3, -2.0, 1.25, 0.95, 1.5, top=0.78, tilt=0.3, bevel=0.16, cover=moss)
    put(-2.9, -1.9, 0.8, 0.75, 1.0, top=0.65, bevel=0.12)
    graft(m.part(), sc.P, Matrix.Diagonal((1 / up, 1 / up, 1 / up, 1.0)))
    m.hull("stone", [(x * k + 0.5, y * k + 0.5, z) for k, z in ((1.0, 0.0), (0.92, 6.5), (0.6, 8.6)) for x in (-2.0, 2.0) for y in (-1.45, 1.45)])
    m.box("foot", (-3.4, -1.5, 0), (-0.6, 1.7, 4.2))


# ------------------------------------------------------------------ table
_CLIFF = "flat ground, on top of another module of the set, or sunk; 16 stud grid, back (y = +8) against the mountain, walkable top at 16 studs"
_SET = ["ENV-773", "ENV-774", "ENV-775", "ENV-776", "ENV-777"]
MODULES = [  # id, key, name, nominal, summary, category, tags, fn, realm, ground, replaces, slope, goesWith
    ("ENV-770", "successor_basalt_columns", "Robelior basalt column bundle", (28, 30, 22), "Bundle of six-sided basalt columns with obliquely cut tops, highest behind the middle, two fallen drums at the foot",
     ["volcano", "basalt", "columns"], m_basalt_columns, "orc", "flat or ash ground, may be sunk by up to 2 studs", ["env-ashlands-basalt-columns", "env-toyorc-basalt-columns"], 10, ["ENV-609", "ENV-613", "ENV-772"]),
    ("ENV-771", "successor_standing_stone_grey", "Robelior standing stone grey", (8, 6, 9), "Grey standing stone with a leaning companion, foot stones and a little turf",
     ["mountain", "standing-stone", "menhir"], lambda m: m_standing_stone(m, "grey"), "dwarf", "any ground, may be sunk by up to 1 stud", ["env-toy-rock-standing-a"], 20, ["ENV-613"]),
    ("ENV-772", "successor_standing_stone_basalt", "Robelior standing stone basalt", (8, 6, 9), "Dark basalt standing stone with a leaning companion and foot stones, bare",
     ["volcano", "basalt", "standing-stone", "menhir"], lambda m: m_standing_stone(m, "basalt"), "orc", "any ground, may be sunk by up to 1 stud", ["env-toy-rock-standing-a"], 20, ["ENV-609", "ENV-770"]),
    ("ENV-773", "successor_cliff16_wall", "Robelior low cliff wall", (32, 16, 16), "Low cliff wall, 16 studs high, upright grey rocks with grass ledges and a walkable grass top; joins on both sides",
     ["mountain", "cliff", "wall", "modular"], m_cliff_wall, "dwarf", _CLIFF, ["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-wall-b", "env-toydwarf-rockwall-a", "env-toydwarf-rockwall-b"], 0, _SET),
    ("ENV-774", "successor_cliff16_end_l", "Robelior low cliff end left", (16, 16, 16), "Left end of the low cliff, the rocks step down at the free side; joins on its right side",
     ["mountain", "cliff", "end", "modular"], lambda m: m_cliff_end(m, -1), "dwarf", _CLIFF, ["env-toydwarf-cliff-end-l"], 0, _SET),
    ("ENV-775", "successor_cliff16_end_r", "Robelior low cliff end right", (16, 16, 16), "Right end of the low cliff, the rocks step down at the free side; joins on its left side",
     ["mountain", "cliff", "end", "modular"], lambda m: m_cliff_end(m, 1), "dwarf", _CLIFF, ["env-toydwarf-cliff-end-r"], 0, _SET),
    ("ENV-776", "successor_cliff16_corner_in", "Robelior low cliff corner inner", (16, 16, 16), "Inner corner of the low cliff; joins a wall on its left (x-) and a wall turned by -90 degrees in front of it (y-)",
     ["mountain", "cliff", "corner", "modular"], m_cliff_corner_in, "dwarf", _CLIFF, ["env-toydwarf-cliff-corner-in"], 0, _SET),
    ("ENV-777", "successor_cliff16_corner_out", "Robelior low cliff corner outer", (16, 16, 16), "Outer corner of the low cliff; joins a wall on its left (x-) and a wall turned by 90 degrees behind it (y+)",
     ["mountain", "cliff", "corner", "modular"], m_cliff_corner_out, "dwarf", _CLIFF, ["env-toydwarf-cliff-corner-out"], 0, _SET),
]
KEYS = [t[1] for t in MODULES]
RR.NO_FIT.update(KEYS)
RR.FIXED_XY.update(k for k in KEYS if "cliff16" in k)                    # keep the cell pivot


def build(row):
    mid, key, name, nominal, summary, tags, fn = row[:7]
    m = RR.build_module((mid, key, name, nominal, summary, "rock", tags, fn))
    m.row = row
    return m


# ------------------------------------------------------------------ own checks
def _plane(part, inv):
    """Per closed shell the points on the joint plane as (t, z)."""
    out = [[(q.y, q.z) for q in (inv @ v for v in part.V[v0:v1]) if abs(q.x) < 2e-3] for _a, _b, v0, v1 in part.chunks]
    return [p for p in out if len(p) > 2]


def _inside(p, poly, eps=0.06):
    """Point inside the convex outline of a shell (every shell of the set is a convex rock or slab), or at most eps outside."""
    cross = lambda o, a, b: (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])      # noqa: E731
    ring = []
    for pts in (sorted(poly), sorted(poly, reverse=True)):
        half = []
        for q in pts:
            while len(half) > 1 and cross(half[-2], half[-1], q) <= 0:
                half.pop()
            half.append(q)
        ring += half[:-1]
    return all(cross(a, b, p) >= -eps * math.dist(a, b) for a, b in zip(ring, ring[1:] + ring[:1]))


def check_seams(mods):
    """On the joint plane every module shows the whole outline of the seam group. In the grass zone it shows nothing of its own outside of
    it; below, the rocks of both modules only lean against the plane."""
    whole = RR.Part()
    graft(whole, seam_group(), None, (Vector((0, -HALF, 0)), Vector((99, HALF, H))))
    ref = _plane(whole, Matrix.Identity(4))
    ref = [[a for a in p if a[1] > 0.05] for p in ref]
    for m in mods:
        for sd in getattr(m, "seams", ()):
            got = [p for part in m.parts.values() for p in _plane(part, SEAM[sd](m.nominal[0] / 2).inverted())]
            pts = [q for p in got for q in p]
            gap = max(min(math.dist(a, b) for b in pts) for p in ref for a in p)
            out = [q for q in pts if q[1] > 13.0 and not any(_inside(q, p) for p in ref)]
            m.seam_gap = max(getattr(m, "seam_gap", 0.0), gap)
            RR.req(gap < 0.06, f"{m.id} {sd}: joint outline off by {gap:.2f} studs")
            RR.req(not out, f"{m.id} {sd}: own points outside of the joint outline {[tuple(round(v, 2) for v in q) for q in out]}")


def check_top(m, visual, loc):
    """Visible top against the walkable collision top on a 1 stud grid, and how much of it is one flat face."""
    bv, low, n, planes = RR.bvh_of(visual), 0.0, 0, {}
    for _nm, lo, hi in m.walk:
        x = lo[0] + 1.0
        while x <= hi[0] - 1.0:
            y = lo[1] + 1.0
            while y <= hi[1] - 0.5:
                p, no, _i, _d = bv.ray_cast(loc + Vector((x, y, 30.0)) * S, Vector((0, 0, -1)))
                z = (p.z - loc.z) / S if p is not None else -99.0
                low, n = max(low, H - z), n + 1
                if p is not None:
                    k = (*(round(v, 2) for v in no), round(no.dot(p - loc) / S, 1))
                    planes[k] = planes.get(k, 0) + 1
                y += 1.0
            x += 1.0
    m.top_gap = round(low, 2)
    m.flat_share = round(max(planes.values()) / n, 3)
    RR.req(n and low <= TOP_SINK, f"{m.id}: visible top up to {low:.2f} studs under the walkable top ({n} rays)")
    # lumps counted on the finished mesh: green shells that rise above the filling; one that is cut on a joint counts half
    w, cells = m.nominal[0] / 2, [0.0] * (m.nominal[0] // 16)
    for part in m.parts.values():
        for t0, t1, v0, v1 in part.chunks:
            vs = part.V[v0:v1]
            if max(v.z for v in vs) < BED + 0.2 or not all(c[1] > 1.2 * max(c[0], c[2]) for c in part.col[t0:t1]):
                continue
            joint = any(abs(q.x) < 2e-3 for sd in m.seams for q in (SEAM[sd](w).inverted() @ v for v in vs))
            mid = (min(v.x for v in vs) + max(v.x for v in vs)) / 2
            cells[min(len(cells) - 1, int((mid + w) // 16))] += 0.5 if joint else 1.0
    m.lumps = cells
    RR.req(m.flat_share <= 0.2, f"{m.id}: one flat face covers {m.flat_share:.0%} of the top")
    RR.req(all(3 <= c <= 5 for c in cells), f"{m.id}: grass lumps per cell {cells}, not 3 to 5")


def run(rows):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = C.new_library()
    colls = {}
    for k in ("collision", "LOD1"):
        colls[k] = bpy.data.collections.new(f"{KIT} | {k}")
        bpy.context.scene.collection.children.link(colls[k])
        colls[k].hide_render = True
    report, mods = [], []
    for i, row in enumerate(rows):
        m = build(row)
        loc = Vector(((i % 4) * 12.0, (i // 4) * 12.0, 0.0))
        a = C.begin_asset(lib, m.id, m.name, kind="ENV", location=loc, origin="ground", max_tris=m.tri_limit, solid=True, props={
            "eldoria_world": "robelior", "provenance": "procedural",
            "unit_scale": "authored in studs, stored in metres (1 unit = 1 m); GLB export scaled by 1/0.28 (1 unit = 1 stud)",
            "roblox_import": "GLB at stud scale, vertex colours (COLOR_0), static, anchored; use the collision proxies"})
        visual = RR.make_objects(m, a.collection, a.root)
        a.objects += visual
        cobjs = []
        for nm, pts, kind in m.proxies:
            me = RR.hull_mesh_from_points(f"COL {m.name} {nm}", pts)
            me.transform(Matrix.Translation(loc))
            co = bpy.data.objects.new(me.name, me)
            colls["collision"].objects.link(co)
            co.hide_render, co.display_type = True, "WIRE"
            co["eldoria_collision_for"], co["eldoria_collision_fidelity"] = m.id, kind
            cobjs.append(co)
        bpy.context.view_layer.update()
        res = RR.check_module(m, a.root, visual, cobjs, report)
        if hasattr(m, "walk"):
            check_top(m, visual, loc)
        lods, res["lod1_triangles"] = RR.lod1_stats(visual)
        for o in lods:
            colls["LOD1"].objects.link(o)
            o.hide_render = True
        m._root, m._visual, m._col, m.res = a.root, visual, cobjs, res
        mods.append(m)
    check_seams(mods)
    bpy.context.view_layer.update()
    qa = [C.check_asset(c) for c in lib.children]
    for q in qa:
        RR.req(q["ok"], f"{q['collection']}: {q['issues']}")
    return mods, report, qa


# ------------------------------------------------------------------ files
def _dump(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


STATUS = "Blender only: not uploaded, not imported into Studio, not placed, not walk-tested in Roblox."


def bounds(m):
    vs = [v for p in m.parts.values() for v in p.V]
    return {k: [round(fn(v[i] for v in vs), 2) + 0.0 for i in range(3)] for k, fn in (("min", min), ("max", max))}


def write(mods, report, qa):
    assets = []
    for m, q in zip(mods, qa):
        realm, _ground, replaces = m.row[7:10]
        a = {"id": m.id, "kind": "ENV", "name": m.name, "category": "environment", "status": "new-v1", "owner": "rock successors (tools/gen/kit_rock_successors.py)",
             "provenance": "procedural", "budget": "hero (up to 3000 triangles for the whole module)", "origin": "ground",
             "grid": f"nominal {'x'.join(str(v) for v in m.nominal)} studs" + (f" ({m.grid_note})" if hasattr(m, "grid_note") else " (target size, not on a grid)") + f"; measured {', '.join(str(round(v, 1)) for v in m.size)} studs",
             "maxTriangles": m.tri_limit, "triangles": q["tris"], "materials": len(q["materials"]),
             "meshes": {k: v["triangles"] for k, v in m.res["meshes"].items()}, "collisionProxies": len(m.proxies), "lod1Triangles": m.res["lod1_triangles"],
             "dimensions": [round(v * S, 3) for v in m.size], "dimensionsStuds": [round(v, 2) for v in m.size], "xyTol": round(0.02 * S * max(m.size[:2]), 3),
             "notes": m.summary, "realm": realm, "replaces": replaces,
             "collision": {"export": f"assets/export/{KIT}/{m.id}-{m.key}-collision.glb (ignored by Git) and the .blend collection '{KIT} | collision'",
                           "proxies": [{"name": n, "fidelity": k, "minStuds": [round(min(p[i] for p in pts), 2) for i in range(3)], "maxStuds": [round(max(p[i] for p in pts), 2) for i in range(3)]} for n, pts, k in m.proxies]}}
        if hasattr(m, "seams"):
            a["fit"] = {"cellStuds": list(m.nominal), "seamFaces": list(m.seams), "walkableTopStuds": H, "visibleTopLowestStuds": round(H - m.top_gap, 2),
                        "boundsStuds": bounds(m), "capLumpsPerCell": m.lumps, "largestFlatTopShare": m.flat_share}
        assets.append(a)
    _dump(REPO / "assets/specs" / f"{KIT}.json", {
        "kit": KIT, "version": 1, "source": f"assets/source/{BLEND}", "generator": "tools/gen/kit_rock_successors.py", "validator": "tools/gen/validate_kit.py",
        "previews": f"assets/previews/{KIT}/modules/<ID>/{{front,side,rear,three-quarter}}.png (ignored by Git, regenerate with --previews)",
        "libraryCollection": C.LIBRARY_COLLECTION, "rootPrefix": C.ROOT_PREFIX,
        "units": "1 Blender unit = 1 m, Z up, front -Y; the saved .blend is in metres, GLB exports are scaled by 1/0.28 (1 GLB unit = 1 stud) and carry per-corner vertex colours (COLOR_0)",
        "provenance": "procedural", "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "reuseDecision": "extends the modular rock kit: crag() and palettes of robelior_ridge_kit.py, cap(), checks and exporters of robelior_rock.py; no external asset or dependency",
        "approval": "candidate, built " + BUILT + ", renders reviewed by agent only, no owner sign-off. " + STATUS,
        "budgets": {"module": [100, RR.TRI_LIMIT_MESH], "perMeshMax": RR.TRI_LIMIT_MESH}, "assets": assets})
    for m in mods:
        realm, ground, _rep, slope, near = m.row[7:12]
        _dump(REPO / "assets/catalog/models" / f"{m.id}.json", {
            "id": m.id, "summary": m.summary, "category": "rock", "realms": [realm], "tags": ["robelior", "rock-successor"] + m.tags, "ids": [],
            "placement": {"ground": ground, "maxSlopeDeg": slope, "clearanceStuds": 0, "goesWith": [i for i in near if i != m.id]},
            "notes": f"Built {BUILT} (Claude). Front, side, rear and three-quarter renders reviewed {BUILT} by the building agent (Claude) only, no owner sign-off. Front = -Y, pivot = middle of the "
                     + ("cell" if hasattr(m, "seams") else "footprint") + " on the underside. Collision: " + RR._proxy_summary(m) + ". "
                     + ("Grass lumps and front lip have no collision; the walkable top is flat at 16 studs, the visible grass lies up to "
                        f"{m.top_gap} studs lower. Does not join the old env-toydwarf-cliff modules: replace whole runs only. " if hasattr(m, "seams") else "") + STATUS})
    out = REPO / "assets/export" / KIT
    for m in mods:
        g = RR.export_glb(m, m._root, m._visual, out / f"{m.id}-{m.key}.glb")
        assert g["with_COLOR_0"] == g["primitives"], f"vertex colours lost in {m.id}"
        m.res["glb"] = g
        lo, hi, _n = RR.glb_bounds_and_nodes(out / f"{m.id}-{m.key}.glb")
        RR.export_collision_glb(m, m._root, m._col, out / f"{m.id}-{m.key}-collision.glb", (lo, hi))
    blend = REPO / "assets/source" / BLEND
    C.save_blend(blend)
    hits = C.scan_blend_for_absolute_paths(blend)
    assert not hits, f"absolute paths in the source: {hits}"
    _dump(REPO / "assets/reports" / f"{KIT}.build.json", report)


# ------------------------------------------------------------------ renders
ROW = [("end_l", -24, 0, 0), ("wall", 0, 0, 0), ("corner_in", 24, 0, 0), ("wall", 24, -24, -90), ("corner_out", 24, -48, -90), ("wall", 48, -48, 0), ("end_r", 72, -48, 0)]


def previews(mods):
    import robelior_rock_preview as PV
    for m in mods:
        for view, d in PV.VIEWS.items():
            sc, co = PV.new_scene(640, 640)
            PV.ground(sc, 300)
            PV.place(sc, m, (0, 0, 0))
            fx = m.size.x / 2 + 3.5
            PV.figure(sc, (fx if view != "rear" else -fx, -m.size.y / 2 - 3 if view in ("front", "three-quarter") else 0, 0))
            PV.frame(co, Vector((0, 0, m.size.z / 2)) * S, d, m.size.length / 2 * S * 3.0 + 3.0, 50)
            PV.render(sc, REPO / "assets/previews" / KIT / "modules" / m.id / f"{view}.png")


def label(sc, text, loc, size=2.4):
    cu = bpy.data.curves.new("label", "FONT")
    cu.body, cu.size, cu.align_x = text, size * S, "CENTER"
    mat = bpy.data.materials.new("label")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.02, 0.02, 0.02, 1)
    cu.materials.append(mat)
    ob = bpy.data.objects.new("label", cu)
    ob.location = Vector(loc) * S
    sc.collection.objects.link(ob)


def sheets(outdir):
    import robelior_rock_preview as PV
    new = {t[1]: build(t) for t in MODULES}
    kit = {e[1]: RR.build_module(e) for e in RR.MODULES if e[0] in ("ENV-602", "ENV-623", "ENV-613", "ENV-609", "ENV-684", "ENV-688")}
    sc, co = PV.new_scene(2200, 1300)
    PV.ground(sc, 900)
    rows = [(74, [("ridge_straight_a", 56), ("cliff_wall", 34), ("organic_cliff", 34), ("basalt_ridge_straight_a", 56)]),
            (0, [("boulder_cluster", 26), ("successor_cliff16_end_l", 20), ("successor_cliff16_wall", 36), ("successor_cliff16_end_r", 20), ("successor_cliff16_corner_in", 20), ("successor_cliff16_corner_out", 20)]),
            (-52, [("successor_standing_stone_grey", 14), ("successor_standing_stone_basalt", 14), ("successor_basalt_columns", 32), ("basalt_rock", 28)])]
    for y, items in rows:
        x = -sum(w + 5 for _k, w in items) / 2
        for key, w in items:
            m = kit.get(key) or new[key]
            PV.place(sc, m, (x + w / 2, y, 0))
            label(sc, ("Kit " if key in kit else "NEU ") + m.id, (x + w / 2, y - m.size.y / 2 - 6, 0.1))
            x += w + 5
    PV.figure(sc, (-62, -56, 0))
    PV.frame(co, Vector((0, 18, 6)) * S, (0.0, -1.0, 0.8), 350 * S, 50)
    PV.render(sc, Path(outdir) / "muster-vergleich.png")
    for nm, d, tgt, dist in (("muster-reihe", (-0.55, -1.0, 0.62), (22, -20, 5), 165), ("muster-reihe-nah", (-0.62, -1.0, 0.30), (10, -14, 7), 85), ("muster-reihe-oben", (0.35, -0.5, 1.0), (22, -24, 8), 170)):
        sc, co = PV.new_scene(2000, 1100)
        PV.ground(sc, 900)
        for key, x, y, yaw in ROW:
            PV.place(sc, new["successor_cliff16_" + key], (x, y, 0), yaw)
        PV.figure(sc, (-4, -14, 0))
        PV.figure(sc, (40, -46, H))
        PV.frame(co, Vector(tgt) * S, d, dist * S, 50)
        PV.render(sc, Path(outdir) / f"{nm}.png")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else None
    rows = [t for t in MODULES if only is None or t[0] in only]
    if only and not ({"--dry", "--no-write"} & set(argv)):
        raise SystemExit("--only is for trials: use it with --dry or --no-write")
    mods, report, qa = run(rows)
    C.print_qa_table(qa)
    for m, q in zip(mods, qa):
        print(m.id, m.key, "size", [round(v, 2) for v in m.size], "tris", q["tris"], "fit", getattr(m, "fit_xy", "-"), "top gap", getattr(m, "top_gap", "-"), "lumps", getattr(m, "lumps", "-"), "flat", getattr(m, "flat_share", "-"),
              "seam", round(getattr(m, "seam_gap", 0.0), 3), "hash", m.geom_hash)
    if RR.PROBLEMS:
        print("PROBLEMS:", *RR.PROBLEMS, sep="\n  ")
        sys.exit(1)
    if "--dry" in argv:
        return
    if "--no-write" not in argv:
        write(mods, report, qa)
        print("OK rock successors written")
    if "--previews" in argv:
        previews(mods)
    if "--sheets" in argv:
        sheets(argv[argv.index("--sheets") + 1])


if __name__ == "__main__":
    main()
