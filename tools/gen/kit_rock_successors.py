"""Successors of the old rock modules in the style of the modular rock kit, ENV-770..ENV-813 (Blender headless).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/kit_rock_successors.py -- [--dry] [--no-write] [--previews] [--sheets DIR [--sheet cliff,small,peaks,needle,rest]] [--only KEY,KEY]

--dry checks only; --no-write skips the source, spec, sidecars and exports but still renders; --previews writes the four views
of each module (Git-ignored); --sheets DIR writes the comparison sheets (old beside new) and the assembled cliff row to DIR, --sheet picks some of them.

Own build and write step: assets/source/eldoria-robelior-rock-successors.blend, assets/specs/robelior-rock-successors.json, the
sidecars ENV-7xx.json and, Git-ignored, the visual and collision GLBs. robelior_rock.py and robelior_ridge_kit.py are imported
only (crag, cap, palettes, make_objects, checks, exporters); their run/write_outputs are never called.

Frame: studs (make_objects applies 0.28), front -Y, pivot = middle of the cell on the underside.
Cliff set (ENV-773..779, with snow ENV-780..786): cell depth 16, height 16, back flat at y = +8, same cells, joining faces and
  collision boxes as the env-toydwarf-cliff modules, but not the same rock surface: replace whole runs.
  On every joining face the same group (seam_group, one fixed seed: one broad lump, one foot stone, two rock wedges that close the
  gap behind the front rocks) stands half in each module. Nothing else touches the joint plane: the rocks of a module are moved
  back from it (JOINT_GAP), so there are no cut faces of its own that could lie open or flicker against the neighbour.
  Snow modules are the grass sibling (same seeds, same mesh) with the green triangles recoloured to the snow of the kit.
  Colours are lit from above only (robelior_ridge_kit._lum), because corners and walls are turned by 90 degrees.
"""
from __future__ import annotations

import hashlib
import json
import math
import random
import re
import sys
import zlib
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import robelior_rock as RR  # noqa: E402
import robelior_ridge_kit as RK  # noqa: E402

REPO, S = RR.REPO, RR.S
KIT = "robelior-rock-successors"
BLEND = f"eldoria-{KIT}.blend"
BUILT = "2026-12-30"
H, HALF = 16.0, 8.0                      # cell height, half cell depth
FRONT = -6.6                             # front face of the collision box
UP = 1.8
BED = H - 0.66                           # flat green filling under the lumps, only seen in the creases between them
JOINT_GAP = 0.12                         # own rocks of a module keep this distance from a joint plane
TOP_SINK = 0.7                           # the visible top may lie this far below the walkable collision top

# The grey is taken from the kit. The basalt is not: RK.DARK reads as ordinary blue-grey stone in Studio, because facet_tones() lifts it and the sky
# light adds blue; this one is darker and nearly without blue. The lava tee keeps the kit tone ("channel"), it stands between kit modules.
PAL = {"grey": RK.STONE, "basalt": {"dark": "#121112", "mid": "#2B2A2A", "light": "#656363"}, "channel": RK.DARK, "obsidian": {"dark": "#060709", "mid": "#17191F", "light": "#858EA2"}}      # obsidian (not in the kit): near black with a light sheen on the slopes


# ------------------------------------------------------------------ pieces on a scratch part, then cut into the cell
class Scratch:
    """What crag() needs of a module, with its own part, so that a piece can be turned and cut before it joins the module."""

    def __init__(self, mid, rng, stone):
        self.id, self.rng, self.stone, self.P = mid, rng, stone, RR.Part()

    def part(self):
        return self.P


def lump(P, rng, x, y, w, d, rot=0.0, peak=H - 0.05, th=2.9, front=False):
    """One broad grass lump: chunk_points() of the kit with cut corners and a wide chamfer, so that it reads as a single piece;
    front = the lower edge hangs down unevenly as a lip."""
    turn = math.radians(rot)
    c, sn = math.cos(turn), math.sin(turn)
    for _ in range(12):
        pts = RR.chunk_points(rng, (w, d, th), jag=0.03, cuts=2, bulge=0.04)
        tx, ty = rng.uniform(-0.035, 0.035), rng.uniform(-0.035, 0.035)         # each lump leans its own way
        for p in pts:
            if p.z > th * 0.6:
                p.z += tx * p.x + ty * p.y - 0.3 * ((2 * p.x / w) ** 2 + (2 * p.y / d) ** 2)        # low dome: a few broad facets instead of one plate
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
        if len(P.chunks) == k:
            P.skipped -= 1
            continue
        t0, _t1, v0, _v1 = P.chunks[-1]
        if len({frozenset(t) for t in P.T[t0:]}) == len(P.T) - t0:
            return
        P.chunks.pop()                                                          # two triangles on the same corners: the chamfer folded, try again
        del P.T[t0:], P.col[t0:], P.V[v0:]
    raise RuntimeError(f"no closed lump at {x, y}")


def slab_lump(P, rng, poly, peak, th, front):
    """Grass lump on a given convex plan. Its neighbours use the other side of the same lines, so lumps meet in a shallow crease and never
    lie in or over each other (no flicker, no dark notch)."""
    mid = sum(poly, Vector((0, 0))) / len(poly)
    half = [max(abs(v[i] - mid[i]) for v in poly) for i in (0, 1)]
    for _ in range(12):
        tx, ty, pts = rng.uniform(-0.03, 0.03), rng.uniform(-0.03, 0.03), []

        def top(x, y):
            return peak + tx * x + ty * y - 0.17 * ((x / half[0]) ** 2 + (y / half[1]) ** 2)
        for a, b in zip(poly, poly[1:] + poly[:1]):
            a, b = a - mid, b - mid
            pts.append(Vector((a.x, a.y, top(a.x, a.y))))
            if (a - b).length > 6:
                q = a.lerp(b, rng.uniform(0.35, 0.65))
                pts.append(Vector((q.x, q.y, top(q.x, q.y))))
            for q in (a,) + ((a.lerp(b, rng.uniform(0.35, 0.65)),) if (a - b).length > 4 else ()):
                lip = front and q.y < -0.4 * half[1]
                if lip:                                                                     # the lip bulges in the middle and hangs down unevenly
                    pts.append(Vector((q.x * 0.98, q.y, peak - th * rng.uniform(0.4, 0.65))))
                pts.append(Vector((q.x * 0.93, q.y * 0.93 + (rng.uniform(0.2, 0.9) if lip else 0.0), peak - th + rng.uniform(-0.1, 0.4) - (rng.uniform(-0.5, 1.1) if lip else 0.0))))
        for k in range(5):
            a, r = k * math.tau / 5 + rng.uniform(0.1, 1.0), rng.uniform(0.25, 0.65)
            x, y = half[0] * r * math.cos(a), half[1] * r * math.sin(a)
            pts.append(Vector((x, y, top(x, y) + rng.uniform(0.0, 0.05))))
        bm = RR.hull_bm([p + Vector((mid.x, mid.y, 0)) for p in pts])
        rim = [e for e in bm.edges if min(v.co.z for v in e.verts) > peak - 1.2 and e.calc_face_angle(0.0) > math.radians(40)]
        bmesh.ops.bevel(bm, geom=rim, offset=0.4, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        dz = peak - max(v.co.z for v in bm.verts)
        for v in bm.verts:
            v.co.z += dz
        k = len(P.chunks)
        P.add_bm(bm, RK._grass(rng))
        if len(P.chunks) == k:
            P.skipped -= 1
            continue
        t0, _t1, v0, _v1 = P.chunks[-1]
        if len({frozenset(t) for t in P.T[t0:]}) == len(P.T) - t0:
            return
        P.chunks.pop()
        del P.T[t0:], P.col[t0:], P.V[v0:]
    raise RuntimeError(f"no closed lump at {mid}")


def lump_plans(rng, lumps, half, seams, joint_plans):
    """Plans of the lumps of a module: every rectangle grows a little and is then parted from each neighbour by one line through the middle of
    their overlap, and from the lumps on the joints by the edge that faces it."""
    g, polys = 0.02, []
    rect = [(x, y, w / 2 + 0.8, d / 2 + 0.8) for x, y, w, d, _rot, _front in lumps]
    for x, y, w, d in rect:
        polys.append([Vector((x + a * w, y + b * d)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    for i, a in enumerate(rect):
        for j in range(i):
            b = rect[j]
            lo, hi = [max(a[k] - a[k + 2], b[k] - b[k + 2]) for k in (0, 1)], [min(a[k] + a[k + 2], b[k] + b[k + 2]) for k in (0, 1)]
            over = [hi[k] - lo[k] for k in (0, 1)]
            if min(over) <= 0:
                continue
            ax = 0 if over[0] < over[1] else 1
            no = Vector((0.0, 0.0))
            no[ax], no[1 - ax] = 1.0 if a[ax] > b[ax] else -1.0, rng.uniform(-0.2, 0.2)      # from b to a
            no.normalize()
            d = no.dot(Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2)))
            polys[j], polys[i] = clip(polys[j], no, d - g), clip(polys[i], -no, -d - g)
    for i, poly in enumerate(polys):
        for sd, no in (("x-", (-1, 0)), ("x+", (1, 0)), ("y-", (0, -1)), ("y+", (0, 1))):
            if sd not in seams:
                n = Vector(no)
                turn = 0.0 if sd == "y+" else rng.uniform(-0.05, 0.05)                      # the back is flush, a free edge is a little uneven
                m = Vector((n.x - turn * n.y, n.y + turn * n.x)).normalized()
                mid = sum(poly, Vector((0, 0))) / len(poly)
                off = half[0 if sd[0] == "x" else 1] - (0.0 if sd == "y+" else rng.uniform(0.15, 0.6))
                foot = Vector((n.x * off if n.x else mid.x, n.y * off if n.y else mid.y))
                poly = clip(poly, m, m.dot(foot))
        for ring in joint_plans:
            mid, best = sum(poly, Vector((0, 0))) / len(poly), None
            for a, b in zip(ring, ring[1:] + ring[:1]):                                     # counter-clockwise ring: the outside is on the right
                if (b - a).length > 0.5:
                    n = Vector((b.y - a.y, a.x - b.x)).normalized()
                    if best is None or n.dot(mid - a) > best[0]:
                        best = n.dot(mid - a), n, n.dot(a)
            poly = clip(poly, -best[1], -best[2] - g)
        if "y-" not in seams:                                                               # broken front corners, so the lip is no row of boxes
            low = min(v.y for v in poly)
            for sg in (-1, 1):
                x = (max if sg > 0 else min)(v.x for v in poly if v.y < low + 1.2)
                if low < -half[1] + 1.5 and sg * x < half[0] - 0.4:
                    n = Vector((sg * rng.uniform(0.5, 1.0), -1.0)).normalized()
                    poly = clip(poly, n, n.dot(Vector((x, low))) - rng.uniform(0.5, 1.3))
        polys[i] = [a for a, b in zip(poly, poly[1:] + poly[:1]) if (a - b).length > 0.3]
    return polys


def plan_ring(pts):
    """Convex outline of points on the ground plan, counter-clockwise."""
    ring = []
    for row in (sorted({(p[0], p[1]) for p in pts}), sorted({(p[0], p[1]) for p in pts}, reverse=True)):
        half = []
        for q in row:
            while len(half) > 1 and (half[-1][0] - half[-2][0]) * (q[1] - half[-2][1]) - (half[-1][1] - half[-2][1]) * (q[0] - half[-2][0]) <= 1e-9:
                half.pop()
            half.append(q)
        ring += half[:-1]
    return [Vector(q) for q in ring]


def bed(P, rng, lo, hi, top):
    P.add_bm(RR.hull_bm([Vector((x, y, z)) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (13.3, top)]), RK._grass(rng))


def graft(dst, src, frame=None, cell=None, more=()):
    """Copy the closed shells of src into dst, turned by frame and cut at the planes of cell (lo, hi) and at more (point, outward normal). Triangle colours are
    kept; a cut face gets the mean colour of its shell in facet shades."""
    frame = frame or Matrix.Identity(4)
    planes = list(more)
    if cell:
        for ax in range(3):
            e = Vector([float(i == ax) for i in range(3)])
            planes += [(cell[0], -e), (cell[1], e)]
    for t0, t1, v0, v1 in src.chunks:
        cut = tuple(sum(c[i] for c in src.col[t0:t1]) / (t1 - t0) for i in range(3))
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
            shade = 0.86 + 0.2 * (zlib.crc32(repr([round(v, 1) for v in f.calc_center_median()]).encode()) % 97) / 96
            dst.col.append(src.col[f[lay] - 1] if f[lay] else tuple(min(1.0, v * shade) for v in cut))
        dst.chunks.append((first, len(dst.T), base, len(dst.V)))
        bm.free()


# ------------------------------------------------------------------ cliff set
def frame(x, y, deg):
    return Matrix.Translation((x, y, 0.0)) @ Matrix.Rotation(math.radians(deg), 4, "Z")


def rocks(m, deg, items, planes):
    """items: (s, t, rs, rt, h, grass on top). Lower rocks stand before higher ones, so ledges appear.
    Built UP times larger and shrunk: the grass slab of crag() has a fixed thickness made for rocks of ridge size.
    planes: (point, outward normal) of the joints and of the back; a rock that would touch one is moved back whole, never cut."""
    out = RR.Part()
    for s, t, rs, rt, h, cov in items:
        big = Scratch(m.id, m.rng, PAL["grey"])
        RK.crag(big, RK._line, s * UP, t * UP, rs * UP, rt * UP, h * UP, top=0.82, lean=0.4 * UP, bevel=0.4 * UP if h > 3 and deg != 180 else 0.0,      # the back stands against the mountain: no chamfers there
               
                cover="grass" if cov else None, tilt=0.03 if cov else 0.1)       # level ledges: a steep one leaves only a spike in front of a higher rock
        one = RR.Part()
        graft(one, big.P, frame(0, 0, deg) @ Matrix.Diagonal((1 / UP, 1 / UP, 1 / UP, 1.0)))
        for co, no in planes:
            over = max(no.dot(v - co) for v in one.V) + JOINT_GAP
            if over > 0:
                one.V = [v - no * over for v in one.V]
        graft(out, one)
    return out


def wedge(P, rng, side, t, under):
    """One half of the closing rock behind the front rocks: broad inside the module, only a narrow ridge reaches the joint plane."""
    pts = [Vector((0, t + d, z)) for d in (-0.22, 0.22) for z in (0.0, under(t + d))]
    for z, w in ((0.0, 1.5), (5.0, 1.7), (10.0, 1.6), (13.8, 1.3)):
        for x, k in ((1.5, 0.75), (2.9, 1.0)):
            pts += [Vector((side * (x + rng.uniform(-0.15, 0.15)), t + sg * w * k * rng.uniform(0.85, 1.1), z)) for sg in (-1, 1)]
    P.add_bm(RR.hull_bm(pts), RK._colour(rng, PAL["grey"], None))


def seam_group():
    """What stands on every joint of the set, centred on s = 0. Always the same, whatever the module."""
    rng = random.Random(zlib.crc32(f"{KIT}:seam".encode()))
    sc = Scratch("seam", rng, PAL["grey"])
    P = sc.P
    RK.crag(sc, RK._line, -0.3, -7.1, 1.4, 1.3, 1.9, top=0.6, bevel=0.2, tilt=0.35)
    tip = min(P.V, key=lambda v: v.y).copy()                # its foremost point lies on the joint and is the front of every cell
    P.V = [v + Vector((-tip.x, -HALF - tip.y, 0)) for v in P.V]
    k, v0 = P.chunks[-1][1], P.chunks[-1][3]
    lump(P, rng, 0.0, 0.5, 8.2, 17.4, 9, H, 3.1, front=True)
    top = max(P.V[v0:], key=lambda v: v.z).copy()           # its peak lies on the joint: the top of every cell is exactly H
    front = min(v.y for v in P.V[v0:])
    P.V[v0:] = [v - Vector((top.x, front + HALF - 0.1, 0)) for v in P.V[v0:]]
    RR.req(max(v.y for v in P.V[v0:]) > HALF, "seam group: the lump does not reach the back")
    bv = BVHTree.FromPolygons(P.V, P.T[k:])

    def under(t):                                           # the ridge ends at the lump, no overlap on the plane
        return bv.ray_cast(Vector((0.0, t, 5.0)), Vector((0, 0, 1)))[0].z
    for t in (-3.0, 3.6):
        state = rng.getstate()
        for side in (-1, 1):
            rng.setstate(state)
            wedge(P, rng, side, t, under)
    RR.req(not getattr(P, "skipped", 0) and len(P.chunks) == 6, "seam group: a piece is missing")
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
    planes = [(SEAM[sd](w).translation, (SEAM[sd](w).translation * Vector((1, 1, 0))).normalized()) for sd in seams]
    if "y+" not in seams:
        planes.append((Vector((0, HALF, 0)), Vector((0, 1, 0))))                    # the back: no ledge is cut into a sliver
    for deg, items in groups:
        graft(P, rocks(m, deg, items, planes), None, cell)
    top = RR.Part()
    edge = {sd: 0.4 if sd in seams else 2.0 if sd == "y-" else 0.8 if "y-" in seams else 1.6 for sd in ("x-", "x+", "y-")}
    bed(top, m.rng, (-w + edge["x-"], -HALF + edge["y-"]), (w - edge["x+"], HALF - 0.4), BED - 0.03)
    grp = seam_group()
    _t0, _t1, v0, v1 = grp.chunks[1]
    plans = lump_plans(random.Random(zlib.crc32(f"{KIT}:{m.base}:plans".encode())), lumps, (w, HALF), seams, [plan_ring([SEAM[sd](w) @ v for v in grp.V[v0:v1]]) for sd in seams])
    for i, ((x, _y, _w, _d, _rot, front), poly) in enumerate(zip(lumps, plans)):
        rng = random.Random(zlib.crc32(f"{KIT}:{m.base}:lump:{int((x + w) // 16)}:{i}".encode()))      # own seed per cell and lump
        slab_lump(top, rng, poly, H - rng.uniform(0.03, 0.22), rng.uniform(2.6, 3.2), front)
    graft(P, top, None, cell)
    m.own_shells = len(P.chunks)
    for i, sd in enumerate(seams):
        grp = seam_group()
        mitre = []
        if len(seams) == 2 and "x+" not in seams:                   # corners: the lumps of both joints meet on the diagonal, like a mitre, instead of lying in each other
            sg = 1.0 if seams[1] == "y+" else -1.0
            no = Vector((1.0, sg, 0.0)).normalized() * (-1.0 if i else 1.0)
            mitre = [(Vector((-w, sg * HALF, 0.0)) - no * 0.01, no)]
        # in a corner the end of the lump would lie on the other joint plane: it stops short of it, at the mitre
        lo, hi = cell[0].copy(), cell[1].copy()
        for other in seams:
            if other != sd and "x+" not in seams:
                ax = "xy".index(other[0])
                (lo if other[1] == "-" else hi)[ax] += 0.03 * (1 if other[1] == "-" else -1)
        foot, cap_, rest = RR.Part(), RR.Part(), RR.Part()
        for k, (t0, t1, v0, v1) in enumerate(grp.chunks):
            q = (foot, cap_, rest)[min(k, 2)]
            b, f = len(q.V), len(q.T)
            q.V += grp.V[v0:v1]
            q.T += [tuple(i - v0 + b for i in t) for t in grp.T[t0:t1]]
            q.col += grp.col[t0:t1]
            q.chunks.append((f, len(q.T), b, len(q.V)))
        graft(P, foot, SEAM[sd](w), cell)
        graft(P, cap_, SEAM[sd](w), (lo, hi), mitre)
        graft(P, rest, SEAM[sd](w), (lo, hi))
    fit(m, seams)
    count_lumps(m)
    if m.snow:
        to_snow(m)
    for nm, lo, hi in boxes:
        m.box(nm, lo, hi)
    RR.req(not getattr(P, "skipped", 0), f"{m.id}: chunk skipped")


def green(c):
    return c[1] > 1.2 * max(c[0], c[2])


def count_lumps(m):
    """Lumps counted on the finished mesh: green shells that rise above the filling; one that is cut on a joint counts half.
    Runs before to_snow(), so grass and snow siblings are measured by the same rule."""
    w, cells = m.nominal[0] / 2, [0.0] * (m.nominal[0] // 16)
    for part in m.parts.values():
        for t0, t1, v0, v1 in part.chunks:
            vs = part.V[v0:v1]
            if max(v.z for v in vs) < BED + 0.2 or not all(green(c) for c in part.col[t0:t1]):
                continue
            joint = any(abs(q.x) < 2e-3 for sd in m.seams for q in (SEAM[sd](w).inverted() @ v for v in vs))
            mid = (min(v.x for v in vs) + max(v.x for v in vs)) / 2
            cells[min(len(cells) - 1, int((mid + w) // 16))] += 0.5 if joint else 1.0
    m.lumps = cells


def to_snow(m):
    """Every green triangle gets the snow of the kit. The shade depends only on the old colour and the slope, so the two halves of a
    lump on a joint keep the same facets in both modules."""
    n_snow = 0
    for part in m.parts.values():
        for i, (tri, c) in enumerate(zip(part.T, part.col)):
            if not green(c):
                continue
            a, b, d = (part.V[k] for k in tri)
            nz = (b - a).cross(d - a).normalized().z
            noise = (zlib.crc32(repr([round(v, 3) for v in c]).encode()) % 1009) / 1008 - 0.5
            part.col[i] = RR.ramp(RR.SNOW, 0.42 + 0.36 * nz + 0.34 * noise)
            n_snow += 1
    RR.req(n_snow and not any(green(c) for part in m.parts.values() for c in part.col), f"{m.id}: green left on a snow module")
    m.snow_tris = n_snow


FULL = 15.2


def m_cliff_wall(m):
    cliff(m, ("x-", "x+"), ((-15, -4.0), (15, 4.6)), [
        (0, [(-12.5, -2.6, 3.7, 3.5, FULL, 0), (-6.2, -2.2, 3.5, 3.7, FULL, 0), (0.4, -3.0, 3.6, 3.7, FULL, 0), (6.6, -2.2, 3.4, 3.6, FULL, 0), (12.6, -2.8, 3.6, 3.5, FULL, 0),
             (-13.4, -5.0, 2.3, 2.6, 7.4, 1), (-8.9, -5.2, 2.5, 2.4, 4.8, 1), (-4.0, -5.0, 2.6, 2.7, 9.8, 1), (5.4, -5.0, 2.7, 2.7, 11.0, 1), (9.7, -5.3, 2.3, 2.4, 6.2, 1),
             (13.7, -5.0, 2.0, 2.4, 9.0, 1), (1.6, -6.9, 1.4, 0.9, 1.8, 0)]),
        (180, [(-12.6, -3.6, 3.6, 3.1, FULL, 0), (-6.4, -2.9, 3.3, 3.2, FULL, 0), (-0.4, -3.7, 3.3, 3.1, FULL, 0), (6.0, -3.0, 3.4, 3.2, FULL, 0), (12.4, -3.6, 3.8, 3.1, FULL, 0),
               (-8.8, -5.6, 2.5, 2.1, 8.4, 1), (3.4, -5.6, 2.4, 2.1, 5.6, 1), (8.4, -5.6, 2.3, 2.1, 10.4, 1)])],
          [(-7.4, -3.4, 9.6, 9.0, -4, 1), (-7.8, 4.4, 9.0, 8.0, 3, 0), (-1.2, 0.3, 6.8, 15.8, 8, 1), (5.2, -3.8, 8.6, 8.2, 4, 1), (5.4, 4.0, 8.2, 8.8, -4, 0), (10.6, 0.2, 6.2, 15.8, 6, 1)],
          [("cliff", (-16, FRONT, 0), (16, HALF, H))])


def m_cliff_wall_b(m):
    """Second long wall: two high buttresses beside a low step in the middle, other lumps; only the joints are the same as in m_cliff_wall."""
    cliff(m, ("x-", "x+"), ((-15, -3.6), (15, 4.6)), [
        (0, [(-12.8, -2.2, 3.4, 3.7, FULL, 0), (-7.0, -3.2, 3.9, 3.7, FULL, 0), (-0.6, -1.7, 3.6, 3.6, FULL, 0), (5.2, -2.0, 3.2, 3.5, FULL, 0), (11.4, -3.2, 4.4, 3.7, FULL, 0),
             (-12.6, -5.2, 2.7, 2.5, 5.2, 1), (-6.4, -5.3, 2.9, 2.4, 11.4, 1), (-1.6, -4.7, 2.6, 2.7, 4.2, 1), (2.8, -4.6, 2.7, 2.8, 7.6, 1), (8.6, -5.5, 2.3, 2.2, 3.4, 1),
             (12.9, -5.3, 2.7, 2.4, 10.4, 1), (-9.6, -6.8, 1.3, 1.0, 2.0, 0), (5.6, -6.6, 1.5, 1.1, 1.8, 0)]),
        (180, [(-12.0, -3.2, 4.0, 3.3, FULL, 0), (-5.2, -3.6, 3.6, 3.1, FULL, 0), (1.2, -3.0, 3.4, 3.2, FULL, 0), (6.8, -3.7, 3.3, 3.0, FULL, 0), (12.8, -3.1, 3.4, 3.2, FULL, 0),
               (-9.0, -5.6, 2.6, 2.1, 6.0, 1), (-1.6, -5.6, 2.3, 2.1, 9.6, 1), (9.8, -5.6, 2.5, 2.1, 7.2, 1)])],
          [(-10.4, 0.2, 6.6, 15.8, -7, 1), (-4.0, -4.2, 8.6, 8.0, -4, 1), (-3.6, 3.8, 9.0, 9.0, 4, 0), (3.2, 0.2, 7.4, 15.8, 8, 1), (9.2, -3.2, 8.4, 9.6, 3, 1), (9.4, 4.8, 8.6, 7.4, -3, 0)],
          [("cliff", (-16, FRONT, 0), (16, HALF, H))])


def m_cliff_wall_short(m):
    cliff(m, ("x-", "x+"), ((-7, -4.0), (7, 4.6)), [
        (0, [(-5.0, -2.2, 3.0, 3.6, FULL, 0), (0.4, -3.1, 3.4, 3.6, FULL, 0), (5.2, -2.4, 2.9, 3.6, FULL, 0),
             (-4.6, -5.0, 2.7, 2.6, 6.0, 1), (0.6, -5.4, 2.4, 2.3, 10.6, 1), (5.2, -5.1, 2.5, 2.5, 4.4, 1), (2.9, -6.9, 1.2, 1.0, 1.7, 0)]),
        (180, [(-5.0, -3.6, 3.0, 3.1, FULL, 0), (0.2, -3.0, 3.2, 3.2, FULL, 0), (5.0, -3.6, 3.0, 3.1, FULL, 0), (2.6, -5.6, 2.4, 2.1, 7.4, 1)])],
          [(0.2, -3.6, 8.8, 8.8, 4, 1), (-0.2, 4.2, 9.0, 8.6, -4, 0)],
          [("cliff", (-8, FRONT, 0), (8, HALF, H))])


def ring(front=5.0, x0=-5.2, x1=5.2, back=5.0):
    """Eight upright rocks around a 16 stud cell, so that no side is a plain face."""
    return [(x0, -front, 2.9, 2.8, FULL, 0), (0.2, -front + 0.7, 2.8, 2.9, FULL, 0), (x1, -front, 2.8, 2.8, FULL, 0), (x0, 0.2, 2.8, 2.7, FULL, 0), (x1, 0.4, 2.8, 2.8, FULL, 0),
            (x0, back, 2.9, 2.9, FULL, 0), (0.0, back - 0.7, 2.9, 2.9, FULL, 0), (x1, back + 0.1, 2.8, 2.8, FULL, 0)]


def m_cliff_end(m, sg):
    """sg = -1: closes a row on its left side (joins at x+), +1: on its right side."""
    turn = sg * 90                                                          # the free side
    lumps = [(-3.8, -3.6, 8.6, 8.8, -4, 1), (-4.2, 4.2, 7.8, 8.4, 4, 0), (1.4, 0.2, 6.4, 15.8, 7, 1)] if sg < 0 else [
        (0.2, -4.0, 8.8, 8.2, 4, 1), (0.6, 3.8, 9.4, 8.8, -4, 0), (5.2, 0.2, 5.8, 15.6, -5, 1)]
    cliff(m, ("x+" if sg < 0 else "x-",), ((min(sg * 4.6, -sg * 7), -4.0), (max(sg * 4.6, -sg * 7), 4.6)), [
        (0, ring(3.6, *sorted((-sg * 5.2, sg * 3.5)), 4.1) + [(-sg * 4.6, -5.2, 2.4, 2.4, 7.0, 1), (sg * 0.6, -5.4, 2.4, 2.3, 4.6, 1), (sg * 5.0, -4.8, 2.6, 2.7, 10.2, 1), (sg * 2.8, -6.9, 1.2, 1.0, 1.8, 0)]),
        (turn, [(-0.6 * sg, -5.8, 2.6, 1.9, 6.4, 1), (4.2 * sg, -5.6, 2.3, 2.0, 9.2, 1)]),
        (180, [(sg * 1.8, -5.6, 2.4, 2.0, 8.0, 1)])],
          lumps, [("cliff-end", (min(sg * 7, -sg * 8), FRONT, 0), (max(sg * 7, -sg * 8), HALF, H))])


def m_cliff_corner_in(m):
    cliff(m, ("x-", "y-"), ((-4.6, -4.6), (4.6, 4.6)), [
        (0, ring(5.0, -5.2, 4.4, 4.1)),                     # x- and y- are joints and never seen: no ledges there
        (90, [(-3.0, -5.6, 2.2, 2.1, 5.0, 1), (2.6, -5.6, 2.3, 2.1, 9.4, 1)]),
        (180, [(-2.6, -5.6, 2.3, 2.1, 6.2, 1), (3.2, -5.6, 2.2, 2.1, 10.2, 1)])],
          [(-0.2, 2.4, 8.0, 12.2, 3, 0), (5.0, 2.2, 6.6, 12.4, -3, 0)],
          [("cliff-rear", (-8, FRONT, 0), (8, HALF, H)), ("cliff-side", (FRONT, -8, 0), (8, FRONT, H))])


def m_cliff_corner_out(m):
    cliff(m, ("x-", "y+"), ((-4.6, -4.0), (4.0, 4.6)), [
        (0, ring(3.8, -5.2, 3.8) + [(-4.8, -5.3, 2.4, 2.3, 6.6, 1), (0.4, -5.3, 2.3, 2.4, 4.4, 1), (4.9, -4.9, 2.8, 2.8, 9.8, 1), (2.4, -6.9, 1.4, 1.0, 1.6, 0)]),
        (90, [(0.4, -5.4, 2.4, 2.2, 7.4, 1), (4.8, -5.4, 2.4, 2.2, 10.6, 1), (-2.2, -6.8, 1.1, 1.0, 2.2, 0)])],
          [(-0.4, -2.0, 8.4, 12.2, -3, 1), (5.0, -2.0, 6.4, 12.0, 3, 1)],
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


def facet_tones(m):
    """Dark rock only: all triangles of one facet get one tone, facets of a shell differ clearly and the chamfers catch the light. Without this
    the basalt reads as one dark mass in Roblox. Shells in m.run_on (columns that go through a joint of the needle) take their tone from
    the direction of the facet alone, so it is the same above and below the joint."""
    for role, P in m.parts.items():
        if not role.startswith("Rock"):
            continue
        for c, (t0, t1, v0, _v1) in enumerate(P.chunks):
            run_on, facets = c in getattr(m, "run_on", ()), {}
            for t in range(t0, t1):
                a, b, d = (P.V[i] for i in P.T[t])
                n = (b - a).cross(d - a)
                facets.setdefault(tuple(round(v, 1) + 0.0 for v in n.normalized()), []).append((t, n.length / 2))
            for key, tris in facets.items():
                area = sum(a for _t, a in tris)
                col = [sum(P.col[t][i] * a for t, a in tris) / area for i in range(3)]
                if max(col) > 0.55 or max(col) - min(col) > 0.16:                           # sulfur, crystals
                    continue
                pts = [P.V[i] for t, _a in tris for i in P.T[t]]
                ln = max((p - pts[0]).length for p in pts)
                az = math.atan2(key[1], key[0])
                k = 0.30 * math.sin(5 * az + 0.6) + 0.18 * math.sin(9 * az + 2.1) if run_on else 0.24 * ((zlib.crc32(repr((m.base, c, key)).encode()) % 997) / 498 - 1)
                if run_on:
                    if abs(key[2]) < 0.35:                                                  # no darker foot and no random share here
                        col = list(RR.ramp(PAL["basalt"], RK._lum(Vector(key), random.Random(0), 0.0)))
                f = 1.1 * (1 + k)
                if area / max(ln, 1e-6) < 0.6 and ln > 1.2 and key[2] > -0.2 and not run_on:
                    f *= 1.28                                                               # chamfer
                for t, _a in tris:
                    P.col[t] = tuple(min(1.0, v * f) for v in col)


def vein(rng):
    """Embers in a crack: dark orange walls, lighter top. Measured in Studio on material Neon with a white part colour: anything brighter than
    #F57416 reads yellow there, so #F2651A is the hottest tone. Not used by the lava tee, whose core has to match the kit channels."""
    def f(n, _c):
        lo, hi = ("#E85412", "#F2651A") if n.z > 0.5 else ("#D93C0E", "#E85412")
        return RR.mix(RR._srgb(lo), RR._srgb(hi), rng.random())
    return f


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
    for x, y, yaw, ln in ((-10.2, -11.6, 24, 5.6), (7.4, -8.4, -38, 4.6)):                            # fallen drums, both lie against the columns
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


# ------------------------------------------------------------------ grouped props: small rocks, peaks, needle
class Prop(Scratch):
    """Group of upright faceted rocks in the manner of the ridge modules, built `up` times larger (see m_standing_stone) and
    settled on the nominal size at the end. Pieces with a name become collision hulls of exactly their own shape."""

    def __init__(self, m, pal, up=2.5):
        super().__init__(m.id, m.rng, PAL[pal])
        self.m, self.up, self.glow, self.solids = m, up, RR.Part(), []
        m.tri_limit = RR.TRI_LIMIT_MESH

    def rock(self, x, y, rx, ry, h, name=None, yaw=0.0, bevel=0.16, lean=0.0, z0=0.0, pal=None, **k):
        up, k0, a = self.up, len(self.P.chunks), math.radians(yaw)
        c, sn = math.cos(a), math.sin(a)

        def F(s, t):                                            # plan turned about the middle of the rock
            s, t = s - x * up, t - y * up
            return x * up + s * c - t * sn, y * up + s * sn + t * c, yaw
        RK.crag(self, F, x * up, y * up, rx * up, ry * up, h * up, lean=lean * up, bevel=bevel * up, z0=z0 * up, pal=pal or self.stone, **k)
        if name:
            self.solids.append((name, [k0]))

    def solid(self, pts, fn=None, bevel=0.0, name=None, part=None):
        """Convex piece from points in studs; a bevel that folds is tried smaller."""
        P = part or self.P
        for b in (bevel, bevel * 0.5, 0.0):
            bm, k = RR.hull_bm([Vector(p) * self.up for p in pts]), len(P.chunks)
            RR.bevel_bm(bm, b * self.up)
            P.add_bm(bm, fn or RK._colour(self.rng, self.stone, None))
            if len(P.chunks) == k:
                P.skipped -= 1
            elif RK.VK._closed(P):
                break
            else:
                t0, _t1, v0, _v1 = P.chunks.pop()
                del P.T[t0:], P.col[t0:], P.V[v0:]
        else:
            raise RuntimeError(f"{self.id}: no closed piece {name}")
        if name and part is None:
            self.solids.append((name, [k]))
        return k

    def factors(self):
        """Stretch per axis and side that done() needs for the nominal half size."""
        vs = [v for p in (self.P, self.glow) for v in p.V]
        return {(ax, sg): self.m.nominal[ax] / 2 / max(sg * v[ax] for v in vs) for ax in (0, 1) for sg in (-1, 1)}

    def done(self, height=True):
        """Each side of the middle is stretched by a few percent onto the nominal half size, so the middle stays on the pivot."""
        m, parts = self.m, [p for p in (self.P, self.glow) if p.V]
        vs = [v for p in parts for v in p.V]
        n, up = m.nominal, self.up
        f = self.factors()
        lo, hi = min(v.z for v in vs), max(v.z for v in vs)
        fz = n[2] / (hi - lo) if height else 1 / up
        m.fit_xy = {f"{'xy'[ax]}{'-+'[sg > 0]}": round(v * up, 3) for (ax, sg), v in f.items()} | {"z": round(fz * up, 3)}
        RR.req(all(0.84 <= v <= 1.19 for v in m.fit_xy.values()), f"{m.id}: far from nominal {m.fit_xy}")
        for p in parts:
            p.V = [Vector((v.x * f[0, 1 if v.x > 0 else -1], v.y * f[1, 1 if v.y > 0 else -1], (v.z - lo) * fz)) for v in p.V]
        P = m.part()
        graft(P, self.P)
        RR.req(len(P.chunks) == len(self.P.chunks) and not getattr(self.P, "skipped", 0), f"{m.id}: a piece got lost")
        if self.glow.V:
            graft(m.part("Lava_Neon"), self.glow)
        for name, ks in self.solids:
            m.hull(name, [v for k in ks for v in P.V[P.chunks[k][2]:P.chunks[k][3]]])


def dark(pal, k=1.0):
    """Facet colours for plates, lit from above only like the rocks."""
    return lambda rng: lambda n, _c: tuple(v * k for v in RR.ramp(pal, RK._lum(n, rng, 0.16)))


def m_rock_small(m):
    p = Prop(m, "basalt")
    p.rock(-0.9, 0.5, 1.9, 1.7, 3.6, "rock-1", top=0.62, tilt=0.3, yaw=12)
    p.rock(1.5, 0.5, 1.5, 1.6, 2.5, "rock-2", top=0.66, tilt=0.3, yaw=-14)
    p.rock(0.4, -1.5, 1.4, 1.1, 1.6, "rock-3", top=0.7, tilt=0.3, yaw=8)
    p.rock(-2.7, -0.7, 1.0, 1.1, 1.4, top=0.66, tilt=0.35, bevel=0.1)
    p.rock(3.2, -0.8, 0.7, 0.7, 0.9, top=0.66, tilt=0.35, bevel=0.08)
    p.rock(-1.3, -2.5, 0.65, 0.6, 0.7, top=0.66, tilt=0.35, bevel=0.08)
    p.rock(1.0, 2.5, 0.8, 0.65, 0.9, top=0.66, tilt=0.35, bevel=0.08)
    p.done()


def m_rock_chunk(m):
    p = Prop(m, "grey")
    p.rock(-0.25, 0.25, 2.2, 1.7, 3.0, "chunk-1", top=0.74, tilt=0.22, bevel=0.2)
    p.rock(1.2, -0.7, 1.3, 1.2, 1.7, "chunk-2", top=0.74, tilt=0.25, bevel=0.16, yaw=-10)
    p.done()


def m_rock_group(m):
    p = Prop(m, "grey", 6.0)
    p.rock(-0.6, 0.35, 1.0, 0.9, 1.3, top=0.66, tilt=0.3, bevel=0.07, yaw=10)
    p.rock(0.6, 0.2, 0.8, 0.8, 0.85, top=0.68, tilt=0.3, bevel=0.06, yaw=-15)
    p.rock(0.0, -0.75, 0.7, 0.55, 0.55, top=0.7, tilt=0.3, bevel=0.05)
    p.rock(1.75, -0.35, 0.36, 0.32, 0.3, top=0.7, tilt=0.3, bevel=0.0)
    p.rock(-1.75, -0.6, 0.38, 0.34, 0.34, top=0.7, tilt=0.3, bevel=0.0)
    p.done()


def m_pebbles(m):
    p = Prop(m, "grey", 10.0)
    for x, y, r, h, yaw in ((-1.05, 0.75, 0.52, 0.35, 10), (0.15, 0.3, 0.42, 0.28, 40), (1.2, 0.95, 0.38, 0.24, 75), (-0.7, -0.75, 0.40, 0.26, 20), (0.6, -1.0, 0.46, 0.30, 55), (1.35, -0.15, 0.30, 0.2, 5)):
        p.rock(x, y, r, r * 0.8, h, yaw=yaw, top=0.68, tilt=0.25, bevel=0.0)
    p.done()


def m_rock_boulder(m):
    p = Prop(m, "grey")
    p.rock(-0.8, 0.7, 3.1, 3.0, 3.9, "boulder-1", top=0.76, tilt=0.06, bevel=0.3, cover="grass")
    p.rock(2.5, 0.2, 2.2, 2.4, 2.5, "boulder-2", top=0.76, tilt=0.06, bevel=0.24, yaw=-12, cover="grass")
    p.rock(0.7, -2.2, 1.9, 1.5, 1.9, "boulder-3", top=0.72, tilt=0.28, bevel=0.2, yaw=9)
    p.rock(-3.6, -1.1, 1.5, 1.5, 2.1, "boulder-4", top=0.68, tilt=0.3, bevel=0.18)
    p.rock(-4.9, -2.4, 0.9, 0.8, 0.9, top=0.68, tilt=0.35, bevel=0.1)
    p.rock(4.9, -1.7, 0.95, 0.9, 1.1, top=0.68, tilt=0.35, bevel=0.1)
    p.done()


def m_rock_outcrop(m):
    p = Prop(m, "grey")
    p.rock(-0.3, 0.1, 4.7, 2.9, 1.6, "ledge-1", top=0.9, tilt=0.1, bevel=0.2, yaw=3)
    p.rock(0.9, 0.6, 3.4, 2.2, 1.7, "ledge-2", z0=1.3, top=0.86, tilt=0.1, bevel=0.2, yaw=-6)
    p.rock(-3.6, -1.3, 1.4, 1.3, 2.0, "ledge-3", top=0.72, tilt=0.25, bevel=0.16)
    p.rock(4.1, -1.2, 1.3, 1.4, 1.3, "ledge-4", top=0.74, tilt=0.25, bevel=0.16)
    p.rock(1.1, -2.7, 1.1, 0.7, 0.8, top=0.7, tilt=0.3, bevel=0.1)
    p.done()


def m_stepping_stones(m):
    p = Prop(m, "grey", 4.0)
    for i, (x, y, rx, ry, h, yaw) in enumerate(((-5.0, 0.4, 1.6, 1.35, 0.7, 6), (-1.7, -0.65, 1.5, 1.25, 0.62, -9), (1.8, 0.5, 1.6, 1.35, 0.68, 12), (5.2, -0.35, 1.45, 1.25, 0.6, -5))):
        p.rock(x, y, rx, ry, h, f"step-{i + 1}", yaw=yaw, top=0.9, tilt=0.03, bevel=0.1)
    p.done()


def m_rock_snow_small(m):
    p = Prop(m, "grey")
    p.rock(-0.3, 0.45, 1.8, 1.65, 3.3, "rock-1", top=0.74, tilt=0.06, cover="grass")
    p.rock(1.6, 0.2, 1.3, 1.45, 2.1, "rock-2", top=0.72, tilt=0.06, cover="grass", yaw=-10)
    p.rock(0.3, -1.3, 1.2, 0.85, 1.4, top=0.7, tilt=0.3, yaw=8)
    p.rock(-2.1, -0.7, 0.9, 0.95, 1.3, top=0.68, tilt=0.3, bevel=0.1)
    p.done()
    to_snow(m)


# not in the kit: orange, burnt orange and a sandy orange, all hue <= 25, told apart by brightness (the earlier tones, hue about 34, read mustard yellow in Studio). The crust is part of the Rock mesh (not Neon), so these are the colours seen in Roblox
SULFUR = ({"dark": "#7A380C", "mid": "#B4531A", "light": "#D0682A"}, {"dark": "#5E240A", "mid": "#8F3A10", "light": "#B84E1C"}, {"dark": "#8A4A22", "mid": "#BC6A38", "light": "#D4854E"})


def sulfur_patches(p):
    """Broken crust: separate plates around the rim with gaps between them, patches lower on the flanks and a few flakes on the ground.
    The basalt stays visible between all of them."""
    rng = random.Random(zlib.crc32(f"{KIT}:sulfur".encode()))

    def skin(z):                                                            # radius of the rock face at the height z
        return 2.65 + (3.25 - z) * 0.5 if z > 1.4 else 3.58 + (1.4 - z) * 0.3

    def at(r, a, z):
        return (r * math.cos(a), r * math.sin(a) * 0.94, z)
    a = 0.35
    for i, (span, gap, up_) in enumerate(((0.95, 0.10, 0.2), (0.62, 0.30, 0.0), (0.80, 0.12, 0.12), (0.45, 0.55, -0.1), (1.0, 0.14, 0.22), (0.55, 0.12, 0.02), (0.42, 0.16, -0.08))):
        pts = []
        for k, q in enumerate((0.0, 0.5, 1.0)):
            b, out = a + span * q, rng.uniform(-0.2, 0.12)
            lowr = rng.uniform(0.0, 0.9)
            pts += [at(1.32 + rng.uniform(-0.1, 0.25), b, 2.9), at(1.45 + rng.uniform(-0.1, 0.2), b, 3.3 + up_ * 0.6), at(2.1, b, 3.36 + up_), at(2.62 + out, b, 3.12 + up_ * 0.4), at(skin(2.85 - lowr) + 0.1, b + rng.uniform(-0.08, 0.08), 2.85 - lowr), at(2.0, b, 2.7)]
        p.solid(pts, dark(SULFUR[(0, 0, 2, 0, 0, 1, 2)[i]])(rng), 0.0)
        a += span + gap
    flank = ((0.75, 2.1, 0.42, 0.55, 0), (1.15, 1.25, 0.26, 0.42, 1), (1.62, 0.55, 0.32, 0.5, 0), (2.5, 2.05, 0.30, 0.42, 1), (3.0, 1.1, 0.25, 0.4, 2), (3.75, 2.15, 0.40, 0.5, 0), (4.05, 1.2, 0.30, 0.5, 2),
             (4.55, 1.95, 0.30, 0.55, 1), (4.75, 0.95, 0.34, 0.6, 0), (5.35, 2.0, 0.24, 0.36, 2), (5.85, 1.0, 0.25, 0.42, 1))
    for b, z, ra, rz, tone in flank:
        pts, a0 = [], rng.uniform(0, math.tau)
        for k in range(7):
            c = a0 + math.tau * (k + rng.uniform(-0.3, 0.3)) / 7
            r = rng.uniform(0.7, 1.35)
            zz, bb = max(0.02, z + rz * r * math.sin(c)), b + ra * r * math.cos(c)
            pts += [at(skin(zz) + 0.04, bb, zz), at(skin(zz) - 0.55, bb, zz)]
        pts.append(at(skin(z) + 0.2, b, z))
        p.solid(pts, dark(SULFUR[tone])(rng))
    for b, r, s, tone in ((0.35, 4.3, 0.5, 2), (1.75, 4.05, 0.55, 0), (2.75, 4.35, 0.42, 1), (4.35, 4.25, 0.5, 0), (4.95, 4.1, 0.45, 2), (6.0, 4.4, 0.4, 1)):
        x, y, _z = at(r, b, 0)
        pts = [(x + s * q * u * math.cos(k * math.tau / 5 + b), y + s * q * u * math.sin(k * math.tau / 5 + b), z) for k in range(5) for u in (rng.uniform(0.75, 1.2),) for q, z in ((1.0, 0.0), (0.7, 0.2))]
        p.solid(pts, dark(SULFUR[tone])(rng))


def m_sulfur_vent(m):
    """Ring of basalt rocks around an open hole under broken plates of sulfur crust; the smoke effect is anchored over the hole."""
    p = Prop(m, "basalt")
    rng = p.rng
    n, k0 = 8, len(p.P.chunks)
    for i in range(n):                                                      # wedge rocks: outer foot, shoulder, rim, hole side
        a, h = math.tau * i / n + 0.2, 3.1 + 0.15 * (i % 2)
        pts = []
        for r, z, w in ((3.9, 0.0, 0.46), (3.5, 1.4, 0.45), (2.6, h, 0.42), (1.35, h - 0.1, 0.44), (1.2, 0.0, 0.44)):
            pts += [(r * j * math.cos(a + s), r * j * 0.94 * math.sin(a + s), z * rng.uniform(0.93, 1.0)) for s in (-w, w) for j in (rng.uniform(0.94, 1.06),)]
        p.solid(pts, bevel=0.14)
    p.solids.append(("vent", list(range(k0, k0 + n))))                       # the rock ring only: neither crust nor floor
    p.solid([(1.5 * math.cos(k * math.tau / 8), 1.45 * math.sin(k * math.tau / 8), z) for k in range(8) for z in (0.0, 1.5)], dark(RR.CRUST, 0.6)(rng))
    sulfur_patches(p)
    for x, y, r, h in ((4.0, -1.5, 0.95, 1.3), (-3.7, -2.0, 1.1, 1.6), (0.3, -3.7, 0.9, 0.9), (3.3, 2.6, 1.0, 1.2), (-3.4, 2.5, 0.8, 0.8)):
        p.rock(x, y, r, r * 0.9, h, top=0.66, tilt=0.35, bevel=0.1)
    p.done()
    m.anchors = [{"name": "smoke", "positionStuds": [0.0, 0.0, 3.0], "use": "sulfur smoke or steam emitter, upwards, over the open hole"}]
    bv, hole = BVHTree.FromPolygons(m.part().V, m.part().T), []
    for x, y in ((0, 0), (0.6, 0), (-0.6, 0), (0, 0.6), (0, -0.6)):
        hole.append(bv.ray_cast(Vector((x, y, 9.0)), Vector((0, 0, -1)))[0].z)
    RR.req(max(hole) < 2.0, f"{m.id}: the vent hole is closed at the smoke anchor ({hole})")
    hull = next(pts for name, pts, _k in m.proxies if name == "vent")
    for z, r in ((0.02, 3.0), (2.9, 1.2)):                                   # the hull surrounds the hole from the foot to the rim
        ring = [(v[0], v[1]) for v in hull if (v[2] < z if z < 1 else v[2] > z)]
        RR.req(all(_inside((r * math.cos(k * math.tau / 12), r * math.sin(k * math.tau / 12)), ring, 0.0) for k in range(12)), f"{m.id}: the hull does not surround the vent at {z}")


def clip(poly, no, d):
    """Convex polygon cut by the half plane no.p <= d."""
    out = []
    for a, b in zip(poly, poly[1:] + poly[:1]):
        da, db = no.dot(a) - d, no.dot(b) - d
        if da <= 0:
            out.append(a)
        if da * db < 0:
            out.append(a + (b - a) * (da / (da - db)))
    return out


def crust_cells(rng, n, rx, ry, gap):
    """n broken plates inside an ellipse: relaxed Voronoi cells with a gap between them, on the ground plan."""
    rim = [Vector((rx * q * math.cos(k * math.tau / 13), ry * q * math.sin(k * math.tau / 13))) for k in range(13) for q in (rng.uniform(0.80, 1.0),)]
    pts = [Vector((rx * r * math.cos(a), ry * r * math.sin(a))) for r, a in ((math.sqrt((i + 0.5) / n) * 0.9, i * 2.4 + rng.uniform(-0.35, 0.35)) for i in range(n))]

    def cells(g):
        out = []
        for i, p in enumerate(pts):
            poly = rim
            for j, q in enumerate(pts):
                if i != j:
                    no = (q - p).normalized()
                    poly = clip(poly, no, no.dot((p + q) / 2) - g / 2)
            out.append(poly)
        return out
    for _ in range(2):
        pts = [sum(c, Vector((0, 0))) / len(c) for c in cells(0.0)]
    return cells(gap), rim


def crusts(p, n, rx, ry, gap, top, glow, inset, name=None, low=0.0):
    """Plates of cooled crust that follow the height top(x, y) over one glowing body (own Neon mesh) that lies `glow` lower."""
    rng, ks = p.rng, []
    cells, rim = crust_cells(rng, n, rx, ry, gap)
    for poly in cells:
        mid, dz = sum(poly, Vector((0, 0))) / len(poly), rng.uniform(-1.0, 0.0) * low
        poly = [a for a, b in zip(poly, poly[1:] + poly[:1]) if (a - b).length > 0.25]
        pts = []
        for q in poly:
            t = mid + (q - mid) * max(0.5, 1 - inset / max(0.1, (q - mid).length))
            pts += [(q.x, q.y, 0.0), (q.x, q.y, max(0.08, (top(q) + dz) - inset * 0.7)), (t.x, t.y, top(t) + dz)]
        pts.append((*mid, top(mid) + dz + inset * 0.25))
        ks.append(p.solid(pts, RK._colour(rng, PAL["basalt"], None), 0.0))
    if name:
        p.solids.append((name, ks))
    ring = [q * 0.86 for q in rim]                            # ends inside the plates, so the cracks run out dark at the edge
    body = [(q.x * k, q.y * k, z) for q in ring for k in (1.0, 0.75, 0.4) for z in (0.0, max(0.12, top(q * k) - glow))]
    p.solid(body + [(0, 0, max(0.12, top(Vector((0, 0))) - glow))], vein(rng), part=p.glow)


def m_crust_hump(m):
    p = Prop(m, "basalt", 2.0)
    crusts(p, 12, 9.6, 7.0, 0.95, lambda q: 0.9 + 2.5 * max(0.0, 1 - (q.x / 10.5) ** 2 - (q.y / 8.0) ** 2), 0.55, 0.4, "crust", 0.35)
    for i, (x, y, rx, ry, h, yaw) in enumerate(((-8.3, -3.6, 2.4, 2.1, 3.9, 14), (-9.6, 0.3, 1.6, 1.8, 2.3, 0), (8.0, 4.0, 2.5, 2.2, 3.4, -10), (9.5, 0.9, 1.6, 1.6, 2.0, 8), (3.2, -7.0, 1.8, 1.4, 1.8, 0), (-3.6, 7.0, 1.9, 1.4, 2.1, 10))):
        p.rock(x, y, rx, ry, h, f"edge-{i + 1}", yaw=yaw, top=0.68, tilt=0.28, bevel=0.2)
    p.rock(-5.9, -6.1, 1.0, 0.9, 1.1, top=0.66, tilt=0.35, bevel=0.1)
    p.rock(6.2, 6.5, 1.1, 0.9, 1.1, top=0.66, tilt=0.35, bevel=0.1)
    p.done()


def m_ember_crust(m, n, gap):
    """Flat: every plate stays under 0.65 studs, so it needs no collision."""
    p, (rx, ry) = Prop(m, "basalt", 6.0), (m.nominal[0] * 0.55, m.nominal[1] * 0.55)      # the broken outline stays inside the ellipse
    crusts(p, n, rx, ry, gap, lambda q: 0.3 + 0.3 * max(0.0, 1 - (q.x / rx) ** 2 - (q.y / ry) ** 2), 0.2, 0.16, None, 0.08)
    p.done()


def m_rock_peaks(m):
    """Ridge in small: tall blunt peaks grown together, lower ones in front; the outer ones lean outwards a little."""
    p = Prop(m, "basalt")
    p.rock(0.2, 0.7, 2.0, 1.9, 11.0, "peak-1", top=0.42, tilt=0.16, bevel=0.2, lean=0.2)
    p.rock(-2.1, 0.5, 1.7, 1.7, 7.9, "peak-2", top=0.46, tilt=0.2, bevel=0.2, lean=0.5, yaw=75)
    p.rock(2.4, 0.5, 1.75, 1.7, 8.8, "peak-3", top=0.44, tilt=0.2, bevel=0.2, lean=0.5, yaw=-80)
    p.rock(0.9, -1.7, 1.5, 1.4, 5.8, "peak-4", top=0.5, tilt=0.2, bevel=0.18, lean=0.3, yaw=190)
    p.rock(-3.6, -0.7, 1.2, 1.4, 4.7, "peak-5", top=0.52, tilt=0.24, bevel=0.16, lean=0.3, yaw=100)
    p.rock(3.7, -1.0, 1.2, 1.3, 4.2, "peak-6", top=0.52, tilt=0.24, bevel=0.16, lean=0.3, yaw=-110)
    p.rock(-1.2, -2.0, 1.25, 1.1, 3.1, "peak-7", top=0.56, tilt=0.24, bevel=0.15)
    p.rock(0.7, 2.9, 1.6, 1.1, 5.0, "peak-8", top=0.52, tilt=0.24, bevel=0.16)
    p.rock(-2.9, -2.8, 0.7, 0.6, 0.9, top=0.62, tilt=0.35, bevel=0.08)
    p.rock(2.4, -3.1, 0.8, 0.7, 1.1, top=0.62, tilt=0.35, bevel=0.08)
    p.done()


def m_obsidian_peaks(m):
    """The same grouping in black glass: slimmer peaks with sharp edges, ringed by low basalt rocks."""
    p = Prop(m, "obsidian", 1.6)
    for i, (x, y, rx, ry, h, top, lean, yaw) in enumerate((
            (0.4, 0.6, 3.0, 2.8, 18.4, 0.32, 0.4, 0), (-3.1, 0.8, 2.6, 2.6, 14.2, 0.34, 0.9, 80), (3.7, 1.1, 2.6, 2.5, 12.6, 0.34, 0.9, -80), (0.2, 4.4, 2.7, 2.3, 11.6, 0.36, 0.8, 5),
            (1.6, -3.0, 2.4, 2.2, 10.0, 0.36, 0.7, 195), (-2.3, -3.2, 2.2, 2.2, 7.8, 0.38, 0.6, 160), (5.4, -2.4, 1.9, 2.0, 6.8, 0.4, 0.5, -110), (-5.6, 3.1, 1.9, 2.0, 6.6, 0.4, 0.5, 60))):
        p.rock(x, y, rx, ry, h, f"peak-{i + 1}", top=top, tilt=0.12, bevel=0.1, lean=lean, yaw=yaw)
    for i, (x, y, r, h) in enumerate(((-6.4, -1.4, 1.9, 3.2), (4.3, -6.0, 1.8, 2.6), (-1.6, -6.6, 2.1, 3.4), (6.7, 2.7, 1.7, 2.9), (3.5, 6.9, 2.0, 3.2), (-3.9, 6.7, 1.9, 2.7))):
        p.rock(x, y, r, r * 0.9, h, f"foot-{i + 1}", top=0.66, tilt=0.28, bevel=0.2, pal=PAL["basalt"])
    for x, y, r, h in ((-5.0, -5.0, 1.0, 1.1), (1.6, -8.5, 0.9, 1.0), (0.2, 8.6, 0.9, 1.1), (7.6, -0.4, 0.8, 0.9)):
        p.rock(x, y, r, r * 0.9, h, top=0.64, tilt=0.35, bevel=0.12, pal=PAL["basalt"])
    p.done()


# tall needle: base (seat 32) + shaft (seat 48) + pointed top or the old forge crown; every module stands on the axis 0, 0
SEAT_BASE, SEAT_SHAFT, NECK = 32.0, 48.0, 7.2                    # the seats of env-toyorc-spire-base / -shaft and the neck box of env-toyorc-spire-crown


def upright(rng, x, y, rx, ry, h, z0=0.0, top=0.8, tilt=0.12, foot=1.0, n=7):
    """The three rings of a crag() as points, for pieces that are cracked or start inside another rock (foot < 1: narrow underside)."""
    a0, ta, pts = rng.uniform(0, math.tau), rng.uniform(0, math.tau), []
    for i in range(n):
        a = a0 + math.tau * (i + rng.uniform(-0.18, 0.18)) / n
        c, d = math.cos(a), math.sin(a)
        r = (abs(c) ** 3.2 + abs(d) ** 3.2) ** (-1 / 3.2)
        for k, (q, z) in enumerate(((foot, 0.0), (0.97, 0.2 if foot < 1 else rng.uniform(0.6, 0.78)), (top, 1.0))):
            q *= rng.uniform(0.96, 1.04)
            zz = h * z * (1 - tilt * (0.5 + 0.5 * math.cos(a - ta)) if k == 2 else 1.0)
            pts.append(Vector((x + rx * r * c * q, y + ry * r * d * q, z0 + zz)))
    return pts


def cracked(p, pts, cuts, gap, name, bevel=0.4):
    """Rock split by upright planes (angle, offset from its middle) with a glowing core in the gap, as RS() of the kit does it for ENV-609."""
    mid = sum(pts, Vector()) / len(pts)
    pieces, cores, ks = [pts], [], []
    for ang, off in cuts:
        n = Vector((math.cos(math.radians(ang)), math.sin(math.radians(ang)), 0.0))              # upright, so foot and seat stay level
        o, nxt = n * (n.dot(mid) + off), []
        for pc in pieces:
            a, b, core = RR.split_pts([v - o for v in pc], n, gap)
            nxt += [[v + o for v in a], [v + o for v in b]]
            cores.append([v + o for v in core])
        pieces = nxt
    for pc in pieces:
        ks.append(p.solid(pc, bevel=bevel))
    for co in cores:
        c = sum(co, Vector()) / len(co)
        p.solid([Vector((c.x + (v.x - c.x) * 0.97, c.y + (v.y - c.y) * 0.97, v.z if v.z < 0.01 else v.z - 0.25)) for v in co], vein(p.rng), part=p.glow)
    p.solids.append((name, ks))


def m_needle_base(m):
    p, g = Prop(m, "basalt", 1.0), m.rng
    for i, (x, y, rx, ry, h, cut) in enumerate((                      # columns around it, high behind, stepping down to the front
            (-9.6, 5.2, 5.0, 5.2, 27.0, None), (0.6, 11.0, 5.6, 5.0, 24.5, 80), (10.2, 5.4, 4.8, 5.4, 28.5, None), (-10.6, -4.8, 4.8, 5.0, 23.5, 12), (10.8, -4.8, 4.9, 4.8, 21.0, -20),
            (-4.8, -10.2, 4.9, 4.6, 18.0, -70), (4.6, -9.6, 4.8, 4.6, 26.0, 100), (-7.6, 14.0, 4.4, 4.2, 14.0, None), (9.0, 14.0, 4.2, 4.2, 11.5, 40))):
        if cut is None:
            p.rock(x, y, rx, ry, h, f"column-{i + 1}", top=0.7, tilt=0.14, bevel=0.45)
        else:
            cracked(p, upright(g, x, y, rx, ry, h, top=0.7, tilt=0.16), ((cut, 0.3),), 1.5, f"column-{i + 1}")
    for i, (x, y, rx, ry, h) in enumerate(((-15.6, 2.6, 3.8, 4.2, 14.5), (15.8, 2.4, 3.6, 4.4, 12.0), (-12.6, -11.0, 4.2, 4.0, 11.0), (12.6, -11.4, 4.0, 4.0, 13.0), (0.4, -16.2, 4.2, 3.8, 9.0), (1.0, 17.2, 4.4, 3.4, 7.0))):
        p.rock(x, y, rx, ry, h, f"foot-{i + 1}", top=0.7, tilt=0.2, bevel=0.35)
    for i, (x, y, r, h) in enumerate(((-12.3, 1.2, 2.9, 35.6), (-6.4, 11.6, 3.0, 36.0), (12.2, 1.8, 2.8, 34.0))):       # shoulders that rise past the seat, behind and beside the shaft
        p.rock(x, y, r, r, h, f"shoulder-{i + 1}", top=0.6, tilt=0.14, bevel=0.0)           # no chamfers: triangle limit
    for i, (x, y, rx, ry, h) in enumerate(((-6.2, -11.6, 3.0, 2.7, 31.0), (0.6, -11.2, 2.7, 2.4, 34.4), (11.4, -3.4, 2.7, 3.2, 31.5))):       # more of them in front, so the seat has no open edge all around
        p.rock(x, y, rx, ry, h, f"collar-{i + 1}", top=0.62, tilt=0.2, bevel=0.3 if i < 2 else 0.0)          # stays under the 2800 triangles at which the exporter starts a second mesh
    for x, y, r, h in ((-6.6, -17.2, 2.0, 2.8), (8.0, -17.0, 2.2, 3.4), (-13.0, 12.6, 2.2, 3.6)):
        p.rock(x, y, r, r * 0.9, h, top=0.64, tilt=0.3, bevel=0.0)
    f, seats = p.factors(), []                                              # as in the shaft: the seat keeps its exact outline
    for i, rings in enumerate(base_columns()):
        ks = []
        for ring in rings:
            pts = [Vector((*(q * 1.003), SEAT_BASE)) for q in ring] + [Vector((*(q * 1.12), 0.0)) for q in ring]      # exactly the foot above it, a little wider downwards
            ks.append(p.solid([(v.x / f[0, 1 if v.x > 0 else -1], v.y / f[1, 1 if v.y > 0 else -1], v.z) for v in pts]))
        seats += ks
        p.solids.append((f"seat-{i + 1}", ks))
    p.done(height=False)
    m.run_on = set(seats)
    m.proxies = [(n, [Vector((v.x, v.y, min(v.z, SEAT_BASE))) for v in pts], k) for n, pts, k in m.proxies]             # no collider above the seat, as before
    m.stack = {"seatStuds": SEAT_BASE, "standsOn": None, "carries": ["ENV-802"]}


SEAT_SITES = ((0.3, 0.8), (-3.4, 2.9), (2.6, 4.0), (4.3, -0.9), (0.9, -4.0), (-3.3, -2.3))           # middle, then around it
SEAT_EDGE = (9.0, 5.7, 5.8, 5.2, 5.05, 5.75)                             # own front face of each column, distance from the axis
SEAT_HALF = 5.2
CUT = 1.5                                                                 # the rocks of the shaft start this much below its foot and are cut level: no chamfer, so no dark line on the joint


def seat_columns():
    """Outlines (middle, corners) of the columns that go through the joint of shaft and top. Both modules use the same ones, so the columns run on
    over the joint. They lie side by side (no overlap, so nothing flickers on the seat), every corner is chamfered."""
    b, out = SEAT_HALF, []
    sites = [Vector(q) for q in SEAT_SITES]
    for i, p in enumerate(sites):
        poly = [Vector(q) for q in ((-b, -b), (b, -b), (b, b), (-b, b))]
        for q in sites[:i] + sites[i + 1:]:
            no = (q - p).normalized()
            poly = clip(poly, no, no.dot((p + q) / 2) - 0.05)
        poly = clip(poly, p.normalized(), SEAT_EDGE[i])
        poly = [a for a, c in zip(poly, poly[1:] + poly[:1]) if (a - c).length > 0.3]
        cut = [a + (c - a) * min(0.3, 0.42 / (c - a).length) for a0, a, c0 in zip(poly[-1:] + poly[:-1], poly, poly[1:] + poly[:1]) for c in (a0, c0)]
        out.append((sum(cut, Vector((0, 0))) / len(cut), cut))
    return out


def base_columns():
    """Outlines of the columns that carry the shaft: the feet of its own seven side rocks, so each of them runs on below the joint without a ledge.
    The first two and the last carry a second foot with them (its inner columns, the cracked rock in front)."""
    feet = build(next(t for t in MODULES if t[1] == "successor_needle_shaft")).feet
    inner = plan_ring([q for k, ring in feet.items() if k.startswith("seat-") for q in ring])
    inner = [a for a, b in zip(inner, inner[1:] + inner[:1]) if (a - b).length > 0.7]              # hidden inside the side rocks: a coarse outline is enough
    return [[feet[f"side-{i}a"]] + ([feet["side-8"]] if i == 5 else [inner] if i == 1 else []) for i in range(1, 8)]


def seat_column(rng, mid, poly, rings, lean=None):
    """Points of one column: rings of (height, scale, jitter, tilt); the two points of a chamfered corner move together."""
    lean, pts, top = lean or Vector((0, 0)), [], rings[-1][0]
    for z, k, jit, tilt in rings:
        ta = rng.uniform(0, math.tau)
        for i in range(0, len(poly), 2):
            q = k * (1 + rng.uniform(-jit, jit))
            for v in poly[i:i + 2]:
                d = (v - mid) * q
                xy = mid + d + lean * (z / top) ** 2
                pts.append(Vector((xy.x, xy.y, z * (1 - tilt * (0.5 + 0.5 * math.cos(math.atan2(d.y, d.x) - ta))))))
    return pts


def m_needle_shaft(m):
    p, g = Prop(m, "basalt", 1.0), m.rng
    for i, (deg, h1, h2, h3) in enumerate(((75, 20.0, 34.0, 45.5), (128, 14.0, 30.0, 0), (182, 23.0, 38.0, 0), (232, 11.0, 26.0, 0), (285, 17.0, 0, 0), (335, 24.0, 41.0, 0), (25, 13.0, 29.0, 0))):
        a, z0 = math.radians(deg), -CUT                                     # like the ridge: broad rocks in steps, each higher one stands behind and in the lower one
        for k, (h, d, r) in enumerate(((h1, 5.1, 3.0), (h2, 4.35, 2.75), (h3, 3.7, 2.5))):
            if h:
                p.rock(d * math.cos(a), d * math.sin(a), r, r, h - z0, f"side-{i + 1}{'abc'[k]}", z0=z0, top=0.74, tilt=0.14, bevel=0.3)
                z0 = h - 6.0
    cracked(p, upright(g, -0.6, -4.7, 2.7, 2.6, 36.0 + CUT, z0=-CUT, top=0.72, tilt=0.1), ((12, 0.1),), 1.0, "side-8", 0.25)
    for nm in ("P", "glow"):
        level = RR.Part()
        graft(level, getattr(p, nm), None, None, [(Vector((0, 0, 0)), Vector((0, 0, -1)))])
        RR.req(len(level.chunks) == len(getattr(p, nm).chunks), f"{m.id}: a rock got lost at the level cut")
        setattr(p, nm, level)
    f = p.factors()                                                         # done() stretches the module: taken out here, so the seat is exactly seat_columns()
    for i, (mid, poly) in enumerate(seat_columns()):
        pts = seat_column(g, mid, poly, ((0.0, 1.12, 0.0, 0), (g.uniform(12, 20), 1.14, 0.05, 0), (g.uniform(34, 41), 1.07, 0.06, 0), (SEAT_SHAFT, 1.0, 0.0, 0)))
        p.solid([(v.x / f[0, 1 if v.x > 0 else -1], v.y / f[1, 1 if v.y > 0 else -1], v.z) for v in pts], name=f"seat-{i + 1}")
    p.done(height=False)
    P = m.part()
    m.feet = {}
    for name, ks in p.solids:
        ring = plan_ring([v for k in ks for v in P.V[P.chunks[k][2]:P.chunks[k][3]] if v.z < 0.01])
        ring = [a for a, b in zip(ring, ring[1:] + ring[:1]) if (a - b).length > 0.05]
        if len(ring) > 2:
            m.feet[name] = ring
    m.run_on = {k for name, ks in p.solids if name.startswith("seat-") or name.endswith("a") or name == "side-8" for k in ks}
    m.stack = {"seatStuds": SEAT_SHAFT, "standsOn": "ENV-801", "carries": ["ENV-803", "env-toyorc-spire-crown"]}


def m_needle_top(m):
    p, g = Prop(m, "basalt", 1.0), m.rng
    half = SEAT_HALF
    for i, ((mid, poly), (h, top, glass)) in enumerate(zip(seat_columns(), ((36.0, 0.62, 1), (24.0, 0.62, 0), (29.0, 0.55, 1), (16.0, 0.7, 0), (11.0, 0.72, 0), (20.0, 0.66, 0)))):
        pts = seat_column(g, mid, poly, ((0.0, 1.0, 0.0, 0), (h * g.uniform(0.3, 0.42), 1.1 if i else 1.3, 0.03, 0), (h * g.uniform(0.7, 0.8), 0.9 if i else 1.12, 0.05, 0), (h, top, 0.05, 0.12)), -0.3 * mid)
        pts = [Vector((max(-half, min(half, v.x)), max(-half, min(half, v.y)), v.z)) if v.z > 0.01 else Vector((v.x * 0.9995, v.y * 0.9995, 0.0)) for v in pts]

        def fn(n, c, glass=glass):                                          # no darker foot: the colour runs on from the shaft, the glass begins gradually
            k, lum = glass * max(0.0, min(1.0, (c.z - 9.0) / 12.0)), RK._lum(n, g, 0.15)
            return RR.mix(RR.ramp(PAL["basalt"], lum), RR.ramp(PAL["obsidian"], lum), k)
        p.solid(pts, fn, name=f"column-{i + 1}")
    p.done(height=False)
    m.run_on = {k for name, ks in p.solids if name != "column-1" and name != "column-3" for k in ks}      # the other two turn into glass
    m.stack = {"seatStuds": None, "standsOn": "ENV-802", "carries": []}


# ------------------------------------------------------------------ lava junction and small crystals
PORT, PORT_Z = 6.2, 0.6                                                 # lava port of the kit (robelior_volcano_kit.LAVA_PORTS): half width, bed height; the lava overlaps the next piece by 0.3 studs


class CalmLava(RR.Lava):
    """Lava of the kit in three clear tones per layer: the tone follows the swell of the surface instead of a random draw per triangle."""

    def cf(self, pal):
        def f(n, c):
            v = tee_swell(c.x, c.y) + 1.6 * (n.z - 0.93)
            return RR.ramp(pal, 0.92 if v > 0.25 else 0.5 if v > -0.45 else 0.12)
        return f


def tee_swell(x, y):
    """Waves across the flow, -1..1; they run down the main channel and turn into the arm."""
    s_ = y if x < 5.0 else x + 3.0
    return math.sin(0.72 * s_ + 0.9 * math.sin(0.35 * (x if x < 5.0 else y) + 0.6))


def tee_relief(m):
    """Lift and sink all three lava layers by the same swell, so they keep their order; nothing moves near a port (the cut there is fixed)."""
    for role, amp in (("LavaEdge_Neon", 0.42), ("Lava_Neon", 0.48), ("LavaCore_Neon", 0.42)):
        for i, v in enumerate(m.parts[role].V):
            if v.z > PORT_Z + 0.25:
                e = max(0.0, min(1.0, (min(16.0 - abs(v.y), 16.0 - v.x) - 2.6) / 3.5))
                m.parts[role].V[i] = v + Vector((0, 0, amp * e * (tee_swell(v.x, v.y) - 0.15)))


def m_lava_tee(m):
    """T piece for the lava channels ENV-610 / 672..675: ports at the front, the back and the right (+X). Lava ribbons and floor of the kit, banks of upright rocks."""
    rng, LV = m.rng, CalmLava(m)
    m.tri_limit = RR.TRI_LIMIT_MESH
    RK.VK._lava_floor(m)
    LV.flow([(0, -16.3, PORT_Z, PORT), (0, -11.5, PORT_Z, PORT + 0.1), (0.6, -4.0, PORT_Z, PORT + 0.4), (-0.5, 5.0, PORT_Z, PORT + 0.4), (0, 11.5, PORT_Z, PORT + 0.1), (0, 16.3, PORT_Z, PORT)], fade=3.0, spacing=3.6)
    LV.flow([(1.2, 0.2, PORT_Z - 0.25, PORT * 0.8), (11.0, 0, PORT_Z, PORT + 0.1), (16.3, 0, PORT_Z, PORT)], fade=3.0, spacing=3.6)
    b = Scratch(m.id, rng, PAL["channel"])
    for x, y, rx, ry, h in ((-11.6, -12.6, 4.1, 4.2, 8.2), (-11.5, -4.6, 4.0, 4.6, 9.8), (-11.7, 4.2, 4.1, 4.4, 7.6), (-11.5, 12.4, 4.0, 4.3, 9.2), (-14.6, -8.6, 2.3, 3.2, 5.2), (-14.6, 8.6, 2.3, 3.0, 5.0),
                            (11.6, -11.8, 4.2, 4.2, 9.4), (13.6, -9.0, 2.8, 1.7, 4.6), (9.0, -14.6, 1.7, 2.2, 4.8), (11.6, 11.8, 4.2, 4.2, 10.0), (14.2, 9.0, 2.4, 1.7, 5.2), (9.0, 14.6, 1.7, 2.2, 5.6)):
        RK.crag(b, RK._line, x, y, rx, ry, h, top=0.7, tilt=0.16, bevel=0.35)
    for x, y, rx, ry, h in ((-7.6, -8.8, 1.3, 1.9, 2.3), (-7.7, 0.2, 1.2, 2.2, 2.0), (-7.6, 8.4, 1.3, 1.8, 2.5), (7.8, -8.6, 1.4, 1.3, 2.6), (7.9, 8.2, 1.4, 1.3, 2.2)):      # low stones on the shore between the banks and the lava
        RK.crag(b, RK._line, x, y, rx, ry, h, top=0.72, tilt=0.25, bevel=0.0)
    for x, y, rx, ry in ((-3.9, -7.0, 2.4, 1.9), (3.7, 7.6, 2.0, 2.6), (10.8, -3.4, 2.6, 1.7)):           # cooled crust drifting beside the hot core
        RK.crag(b, RK._line, x, y, rx, ry, 1.9, z0=0.9, top=0.8, tilt=0.22, bevel=0.2)
    graft(m.part(), b.P, None, (Vector((-16, -16, 0)), Vector((16, 16, 99))))        # flush sides, so the next channel piece meets the bank
    tee_relief(m)
    RK.VK.trim(m)
    top = math.ceil((max(v.z for k in ("LavaEdge_Neon", "Lava_Neon", "LavaCore_Neon") for v in m.parts[k].V) + 0.1) * 10) / 10
    m.anchors = [{"name": nm, "positionStuds": [x, y, round(top - 0.1, 2)], "sizeStuds": [w, 0.2, ln], "direction": [dx, dy, 0],
                  "use": f"FX marker for docs/FX-KIT.md: invisible part {w:g} wide (Size.X), 0.2 thick (Size.Y), {ln:g} long (Size.Z), LookVector = flow direction ({dx}, {dy}, 0) in this frame ({text}); its top at {top:g} studs lies above the lava relief"}
                 for nm, x, y, w, ln, dx, dy, text in (("LavaAnchor_main", 0.0, 0.0, 12.0, 32.0, 0, -1, "from the back port to the front port"), ("LavaAnchor_arm", 11.0, 0.0, 12.0, 10.0, -1, 0, "from the right port into the main channel"))]
    m.box("bank-l", (-16, -16, 0), (-7.4, 16, 7.5))
    m.box("bank-r-front", (7.4, -16, 0), (16, -7.4, 7.5))
    m.box("bank-r-back", (7.4, 7.4, 0), (16, 16, 7.5))
    for nm, lo, hi in (("lava-hazard-1", (-7.2, -16, PORT_Z), (7.2, 16, 2.6)), ("lava-hazard-2", (7.2, -7.2, PORT_Z), (16, 7.2, 2.6))):
        m.hull(nm, [(x, y, z) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])])
    m.ports = [("front", (0, -1)), ("back", (0, 1)), ("right", (1, 0))]
    m.glow_note = "The lava is three separate meshes (edge, body, core), material Neon. Lava ports (bed z = 0.6, half width 6.2, middle of the side) at (0, -16), (0, 16) and (16, 0); the lava overlaps the next channel piece by 0.3 studs. lava-hazard-1 and -2 are the damage volumes, CanCollide off, not solid ground. "


def port_outline(m, d):
    """Cut of the lava edge ribbon on a port side: (offset from the middle, height), sorted."""
    ax = 0 if d[0] else 1
    v = m.parts["LavaEdge_Neon"].V
    end = max(q[ax] * d[ax] for q in v)
    pts = [(q[1 - ax], q.z) for q in v if q[ax] * d[ax] > end - 1.0]          # the last ring of the ribbon; it may stand a little askew
    mid = (min(p[0] for p in pts) + max(p[0] for p in pts)) / 2
    return end, mid, sorted((abs(t - mid), z) for t, z in pts)


def check_ports(mods):
    """Every port has the lava cut of the kit channel (ENV-673, front): same width, same heights, in the middle of the side, 0.3 studs over it."""
    for m in mods:
        if not hasattr(m, "ports"):
            continue
        ref = port_outline(RR.build_module(next(e for e in RR.MODULES if e[0] == "ENV-673")), (0, -1))[2]
        for name, d in m.ports:
            end, mid, got = port_outline(m, d)
            off = max(math.dist(a, b) for a, b in zip(got, ref)) if len(got) == len(ref) else 99.0
            m.port_off = max(getattr(m, "port_off", 0.0), round(off, 3))
            RR.req(off < 0.12 and abs(mid) < 0.05 and abs(end - 16.3) < 0.05, f"{m.id}: port {name} does not fit the kit channel (outline off {off:.3f}, middle {mid:.3f}, end {end:.3f})")


GEMS = {"red": RR.CRYSTAL, "ice": {"dark": "#5FA6D6", "mid": "#A9DBF5", "light": "#F2FBFF"}, "sky": {"dark": "#2F78BE", "mid": "#62B0EA", "light": "#C4E8FF"}, "deep": {"dark": "#1D4F9A", "mid": "#3A80D2", "light": "#8CC4F7"},
        "orange": {"dark": "#A8380A", "mid": "#F0711A", "light": "#FFB55A"}, "gold": {"dark": "#C07A08", "mid": "#F7BE2C", "light": "#FFEB9A"}, "amber": {"dark": "#A85408", "mid": "#EE9A1E", "light": "#FFD070"}}


def gem(p, x, y, h, r, to_x=0.0, to_y=0.0, pal="red", name=None, z0=0.2):
    """Six-sided pointed crystal as in ENV-612, leaning to_x / to_y degrees outwards. Not glowing, lit from above only."""
    rng, turn = p.rng, p.rng.uniform(0, 1.0)
    rot = Matrix.Rotation(math.radians(to_x), 3, "Y") @ Matrix.Rotation(math.radians(-to_y), 3, "X")
    ring = [(math.cos(k * math.tau / 6 + turn), math.sin(k * math.tau / 6 + turn), rng.uniform(0.92, 1.08)) for k in range(6)]
    pts = [Vector((r * c * q * f, r * d * q * f, z)) for c, d, q in ring for f, z in ((0.92, 0.0), (1.0, h * rng.uniform(0.66, 0.74)))] + [Vector((rng.uniform(-0.2, 0.2) * r, rng.uniform(-0.2, 0.2) * r, h))]
    pts = [Vector((x, y, z0)) + rot @ q for q in pts]
    p.solid([Vector((q.x, q.y, max(0.0, q.z))) for q in pts], lambda n, _c: RR.ramp(GEMS[pal], 0.40 + 0.5 * n.z + rng.uniform(-0.24, 0.24)), name=name)


def crystals(m, stone, rocks_, gems, solid):
    p = Prop(m, stone)
    for i, (x, y, rx, ry, h) in enumerate(rocks_):
        p.rock(x, y, rx, ry, h, f"foot-{i + 1}" if solid and i < 2 else None, top=0.7, tilt=0.25, bevel=0.14)
    for i, (x, y, h, r, tx, ty, pal) in enumerate(gems):
        gem(p, x, y, h + 0.5, r, tx, ty, pal, f"crystal-{i + 1}" if solid else None)
    p.done()


def m_crystal_red_a(m):
    crystals(m, "basalt", ((-0.4, 0.2, 2.1, 1.9, 1.5), (1.7, -0.5, 1.4, 1.5, 1.2), (-2.2, -1.0, 1.0, 1.0, 0.9), (0.6, -2.0, 1.1, 0.8, 0.8), (1.5, 1.8, 1.1, 0.9, 0.8)),
             ((0.0, 0.3, 4.0, 0.78, 2, -3, "red"), (1.3, 0.2, 3.1, 0.62, 17, 3, "red"), (-1.3, 0.1, 2.9, 0.62, -18, 2, "red"), (0.5, -1.0, 2.2, 0.52, 6, -20, "red"), (-0.5, 1.2, 2.4, 0.5, -6, 16, "red")), True)


def m_crystal_red_b(m):
    crystals(m, "basalt", ((-0.7, 0.1, 1.7, 1.6, 1.3), (1.2, -0.2, 1.5, 1.4, 1.1), (-2.3, -0.7, 0.8, 0.9, 0.8), (2.3, 0.6, 0.8, 0.8, 0.7)),
             ((-0.6, 0.2, 4.3, 0.85, -3, 2, "red"), (0.8, 0.0, 3.4, 0.68, 26, -4, "red"), (0.1, -1.0, 1.9, 0.42, 4, -18, "red")), True)


def m_crystal_red_c(m):
    crystals(m, "basalt", ((-1.4, 0.55, 1.5, 1.4, 1.0), (1.5, 0.55, 1.6, 1.4, 0.9), (0.1, -1.1, 1.1, 0.8, 0.7), (-2.5, -0.7, 0.7, 0.7, 0.6)),
             tuple((x, y, h, r, tx, ty, "red") for x, y, h, r, tx, ty in ((0.0, 0.3, 2.25, 0.5, 0, 2), (-0.75, 0.3, 2.0, 0.45, -18, 0), (0.75, 0.3, 2.05, 0.45, 18, 0), (-1.4, 0.1, 1.75, 0.4, -36, -4), (1.4, 0.1, 1.8, 0.4, 36, -4), (-0.4, -0.7, 1.5, 0.36, -9, -26), (0.5, -0.7, 1.4, 0.36, 12, -26))), True)


def m_crystal_ice_a(m):
    crystals(m, "grey", ((0.0, 0.0, 2.4, 2.2, 1.2), (-2.0, -1.2, 1.2, 1.1, 0.9), (2.1, 0.9, 1.2, 1.1, 0.8), (0.9, -2.2, 1.0, 0.8, 0.7), (-1.3, 2.2, 1.1, 0.8, 0.7)),
             ((0.1, 0.3, 3.4, 0.85, 3, 3, "ice"), (1.4, 0.0, 2.7, 0.66, 22, -4, "sky"), (-1.2, 0.5, 2.8, 0.7, -20, 6, "ice"), (0.2, -1.2, 2.2, 0.58, 4, -24, "sky"), (-1.3, -1.0, 1.8, 0.48, -26, -20, "ice"), (0.9, 1.5, 2.0, 0.5, 14, 24, "ice")), False)


def m_crystal_ice_b(m):
    crystals(m, "grey", ((-0.3, 0.2, 2.2, 2.2, 1.2), (1.8, -0.9, 1.3, 1.2, 1.0), (-2.2, 0.8, 1.1, 1.2, 0.8), (-0.9, -2.2, 1.1, 0.8, 0.7), (1.2, 2.1, 1.1, 0.8, 0.7)),
             ((-0.5, 0.1, 3.7, 0.8, -5, 2, "sky"), (0.7, 0.5, 3.2, 0.72, 12, 6, "deep"), (1.6, -0.6, 2.2, 0.55, 28, -8, "ice"), (-1.7, 0.4, 2.3, 0.58, -27, 5, "deep"), (-0.4, -1.2, 2.3, 0.58, -5, -22, "ice"), (0.8, -1.4, 1.6, 0.42, 14, -28, "sky"), (-0.5, 1.6, 1.9, 0.5, -6, 24, "sky")), False)


def m_crystal_ember(m):
    crystals(m, "basalt", ((0.0, 0.1, 2.3, 2.2, 1.4), (2.0, 0.7, 1.2, 1.2, 1.0), (-2.0, -0.6, 1.2, 1.2, 1.0), (0.7, -2.2, 1.1, 0.8, 0.8), (-0.8, 2.3, 1.1, 0.8, 0.7)),
             ((0.0, 0.1, 4.0, 0.85, -2, 2, "orange"), (1.2, 0.3, 3.0, 0.68, 20, 4, "gold"), (-1.2, 0.0, 2.8, 0.66, -22, 0, "amber"), (0.4, -1.3, 2.2, 0.55, 8, -24, "gold"), (-0.3, 1.4, 2.3, 0.55, -5, 22, "orange"), (-1.3, -1.3, 1.7, 0.45, -22, -24, "orange")), False)


# ------------------------------------------------------------------ rock overhang and cliff with a side door
BROW_PITCH = 48.0                                                       # joint planes of a brow run; the rocks reach 4 studs past them into the neighbour, as in the ridge ENV-684..691


BROW_SNOW = 24.5
STRATA = (("foot", 0.0, 10.6, -4.4, 14.6, 1.0), ("belly", 7.6, 23.6, -9.4, 13.0, 4.0), ("crest", 18.6, 30.4, -14.6, 10.2, 5.0))        # name, underside, top, front, back, how far the underside lies back


def brow_colour(rng):
    """Grey rock, thick snow on the crest and on the ledges of the back; the same tones as crag(). The tongues past the joint planes draw from the place
    of the facet instead of from rng, so they have the same colours in every module."""
    def f(n, c, rng=rng):
        if abs(c.x) > BROW_PITCH / 2:
            rng = random.Random(zlib.crc32(repr([round(v, 2) for v in (*c, *n)]).encode()))
        rock_ = RK._colour(rng, PAL["grey"], BROW_SNOW)
        if n.z > 0.62 and c.z > 9.0:
            return RR.ramp(RR.SNOW, 0.45 + 0.4 * n.z + rng.uniform(-0.12, 0.12))
        return rock_(n, c)
    return f


def brow_ring(x, base, df=0.0, db=0.0, dz=0.0, crack=0.0, jit=None, low=0.0, lean=0.0, belly=0.66):
    """Outline of one bed of rock at x, front to back: undercut foot, belly, chamfered top edge, back. crack pulls the whole outline in,
    low moves the underside, lean lets the crack run aslant over the front, belly = height of the foremost edge."""
    _nm, z0, z1, f, b, under = base
    z0 += low if z0 > 0 else 0.0
    h, f, b, z1 = z1 - z0, f + df + crack, b + db - crack * 0.8, z1 + dz - crack * 0.45
    pts = [(f + under, z0), (f + under * 0.3, z0 + h * 0.36), (f, z0 + h * belly), (f + 0.5, z1 - 1.5), (f + 2.2, z1), ((f + b) / 2, z1 + 0.7), (b - 1.6, z1 - 0.3), (b, z1 - 1.7), (b + 0.3, z0 + h * 0.4), (b + 0.1, z0)]
    j = jit or (lambda: 0.0)
    return [Vector((x + lean * ((z - z0) / h - 0.5) + (j() if 0 < i < 9 else 0.0), y + (j() if i not in (0, 9) else 0.0), z + (0.6 * j() if 0 < i < 9 else 0.0))) for i, (y, z) in enumerate(pts)]


def brow_bed(p, base, blocks, seed):
    """One closed bed of rock over the whole width: blocks (x from, x to, front, back, top) parted by cracks. On both joint planes lies the same crack in every
    module; past it a rounded nose of 4 studs runs into the neighbour or closes a free end. The noses have their own random numbers and are the same in
    every module. The crest is calmer than the lower beds, so its snow lip runs through."""
    rng, j, name = random.Random(seed), BROW_PITCH / 2, base[0]
    calm = 0.5 if name == "crest" else 1.0
    jit = lambda: calm * rng.uniform(-0.38, 0.38)                                                # noqa: E731
    joint = brow_ring(0.0, base, crack=1.5 * calm)
    mid = sum(joint, Vector()) / len(joint)

    def tongue(sg):
        """Three rings from the joint outwards: full, shoulder, blunt tip."""
        own, out = random.Random(zlib.crc32(f"{KIT}:brow-end:{name}:{sg}".encode())), []
        for x, ky, kz, a in ((1.5, 0.92, 0.95, 0.25), (3.0, 0.78, 0.83, 0.25), (4.0, 0.56, 0.62, 0.0)):
            out.append([Vector((sg * (j + x + (own.uniform(-a, a) if a else 0.0 if i in (2, 5, 8) else own.uniform(-0.45, -0.1))),
                                mid.y + (v.y - mid.y) * ky * own.uniform(0.97, 1.03), v.z if v.z < 0.01 else mid.z + (v.z - mid.z) * kz * own.uniform(0.97, 1.03))) for i, v in enumerate(joint)])
        return out
    for _ in range(7):
        rng.random()                                                                             # numbers the end once drew here: the blocks keep their shape
    rings, cuts = [*reversed(tongue(-1)), [v + Vector((-j, 0, 0)) for v in joint]], [-j]
    slant = [0.0] + [rng.uniform(1.4, 3.2) * rng.choice((-1, 1)) for _ in blocks[1:]] + [0.0]
    for k, (x0, x1, df, db, dz) in enumerate(blocks):
        low, belly = rng.uniform(-1.6, 1.6), rng.uniform(0.45, 0.78)
        rings.append(brow_ring(x0 + 1.0, base, df, db, dz, 0.0, jit, low, slant[k], belly))
        n = 2 if x1 - x0 > 13 else 1
        for i in range(n):                                                                       # broad facets inside a block: the front swells and falls back
            q = (i + rng.uniform(0.75, 1.25)) / (n + 1)
            rings.append(brow_ring(x0 + (x1 - x0) * q, base, df + calm * rng.uniform(-1.3, 0.9), db + rng.uniform(-0.2, 0.7), dz + calm * rng.uniform(-0.6, 0.9), 0.0, jit, low + rng.uniform(-0.8, 0.8), slant[k] * (1 - q) + slant[k + 1] * q, belly + rng.uniform(-0.1, 0.1)))
        rings.append(brow_ring(x1 - 1.0, base, df, db, dz, 0.0, jit, low, slant[k + 1], belly))
        if k < len(blocks) - 1:
            rings.append(brow_ring(x1, base, (df + blocks[k + 1][2]) / 2, (db + blocks[k + 1][3]) / 2, min(dz, blocks[k + 1][4]), 1.3 * calm, None, 0.0, slant[k + 1]))
        cuts.append(x1)
    rings += [[v + Vector((j, 0, 0)) for v in joint], *tongue(1)]
    vs = [v for r in rings for v in r]
    if name == "crest":                                                                         # the nominal box is touched exactly, so done() stretches nothing and all joints stay alike
        lo, hi = min(vs, key=lambda v: v.y), max(vs, key=lambda v: v.z)
        for v in vs:
            v.y, v.z = max(v.y, -15.8), min(v.z, 31.9)
        lo.y, hi.z = -16.0, 32.0
    bm = bmesh.new()
    grid = [[bm.verts.new(v) for v in r] for r in rings]
    n = len(joint)
    for a, b in zip(grid, grid[1:]):
        for i in range(n):
            bm.faces.new((a[i], b[i], b[(i + 1) % n], a[(i + 1) % n]))
    bm.faces.new(grid[0])
    bm.faces.new(grid[-1])
    k = len(p.P.chunks)
    p.P.add_bm(bm, brow_colour(random.Random(seed + 1)))
    for _ in range(2 * n * (len(rings) - 4) - 4):
        p.rng.random()                                                                           # as many numbers as the colours once drew: the spurs and props keep their shape
    RR.req(len(p.P.chunks) == k + 1 and RK.VK._closed(p.P), f"{p.id}: the {name} bed is not one closed shell")
    return name, k, cuts


def m_brow(m, beds, spurs, props):
    """One rock ledge of three beds, each leaning out over the one below, cracked into broad uneven blocks; spurs of upright rock stand against the
    back, and a few grow out of the foot under the overhang, so the beds do not read as courses of a wall."""
    p = Prop(m, "grey", 1.0)
    done = [brow_bed(p, base, blocks, zlib.crc32(f"{KIT}:{m.base}:{base[0]}".encode())) for base, blocks in zip(STRATA, beds)]
    for i, (x, y, rx, ry, h) in enumerate(spurs):
        p.rock(x, y, rx, ry, h, f"spur-{i + 1}", top=0.7, tilt=0.16, bevel=0.4, zsnow=9.0)
    for i, (x, y, rx, ry, h) in enumerate(props):
        p.rock(x, y, rx, ry, h, f"prop-{i + 1}", top=0.8, tilt=0.12, bevel=0.35, lean=-1.2)
    far = max(range(len(p.P.V)), key=lambda i: p.P.V[i].y)
    p.P.V[far].y = 16.0
    p.done()
    RR.req(all(abs(v - 1) < 2e-3 for v in m.fit_xy.values()), f"{m.id}: stretched, the joints would differ {m.fit_xy}")
    P = m.part()
    for name, k, cuts in done:                                                                  # convex hull per block, the end blocks with their tongue
        vs = P.V[P.chunks[k][2]:P.chunks[k][3]]
        ends = [-99.0] + cuts[1:-1] + [99.0]
        for i, (a, b) in enumerate(zip(ends, ends[1:])):
            m.hull(f"{name}-{i + 1}", [v for v in vs if a - 0.01 <= v.x <= b + 0.01])
    m.grid_note = "pitch 48 in a run, 4 studs of rock past each joint plane"
    m.brow = True
    m.place_note = ("Run: set the modules 48 studs apart (x), same height, same yaw; ENV-811 and ENV-812 in turn. The beds of rock run on over the joint, a crack lies on it; the rocks reach 4 studs past the joint plane into the neighbour, so three modules are 152 studs wide "
                    "and a free end needs no end piece. Flat base: sink it 2 studs into the ground or the piece below. ")


def m_brow_a(m):
    m_brow(m, (((-24, -3, 0.6, 0.0, 1.4), (-3, 24, -0.6, -0.4, -1.2)),
               ((-24, -13, -0.8, -0.4, 2.2), (-13, 8, 1.6, 0.5, -2.4), (8, 24, -1.6, -0.6, 1.8)),
               ((-24, -8, 0.4, 0.6, -1.2), (-8, 13, -1.0, -0.8, 0.6), (13, 24, 0.3, 0.8, -0.8))),
           ((-17.5, 12.2, 3.6, 3.2, 17.5), (-4.0, 12.6, 3.0, 2.9, 11.0), (4.6, 12.0, 4.2, 3.4, 21.0), (17.6, 12.6, 3.4, 2.9, 14.0)),
           ((-16.4, -3.0, 5.6, 4.0, 15.0), (-7.2, -4.0, 4.2, 2.9, 7.0), (4.2, -2.8, 6.2, 4.2, 18.0), (16.4, -3.6, 5.2, 3.4, 11.0)))


def m_brow_b(m):
    m_brow(m, (((-24, 6, -0.5, 0.2, -0.8), (6, 24, 0.6, -0.4, 1.6)),
               ((-24, -5, 1.4, 0.4, -1.8), (-5, 10, -1.5, -0.7, 2.4), (10, 24, 0.6, 0.1, -0.6)),
               ((-24, -14, -0.4, 0.4, -0.6), (-14, 4, 0.5, 0.9, -1.4), (4, 24, -1.0, -0.4, 0.5))),
           ((-18.2, 12.4, 3.2, 3.0, 13.0), (-9.6, 12.0, 4.0, 3.4, 20.0), (7.4, 12.5, 3.2, 3.0, 12.0), (15.8, 12.1, 4.0, 3.3, 18.0)),
           ((-14.0, -3.0, 6.2, 4.2, 16.5), (-2.6, -4.0, 4.6, 3.0, 8.0), (8.4, -2.8, 5.2, 4.1, 17.0), (17.4, -3.8, 4.4, 3.1, 9.0)))


def check_brows(mods):
    """Every order of two brows: no hole at the joint seen from the front or from above; the foot lies back under the crest."""
    brows = [m for m in mods if hasattr(m, "brow")]
    def ends(m):
        P = m.part()
        return sorted(tuple(round(q, 3) + 0.0 for q in v) for v in P.V if abs(v.x) > BROW_PITCH / 2 - 0.01), sorted(tuple(round(q, 3) for q in c) for t, c in zip(P.T, P.col) if min(abs(P.V[i].x) for i in t) > BROW_PITCH / 2 - 0.01)
    for m in brows:
        P = m.part()
        RR.req(ends(m) == ends(brows[0]), f"{m.id}: its ends are not those of {brows[0].id}")
        m.overhang = round(min(v.y for v in P.V if v.z < 1.0) - min(v.y for v in P.V), 2)
        RR.req(m.overhang >= 8.0, f"{m.id}: overhang only {m.overhang} studs")
        RR.req(len(_flat(m, 0.0)) > 12, f"{m.id}: no flat base")
        for q in brows:
            a, b, holes, shift = BVHTree.FromPolygons(P.V, P.T), BVHTree.FromPolygons(q.part().V, q.part().T), [], Vector((BROW_PITCH, 0, 0))

            def hit(o, d):
                return a.ray_cast(o, d)[0] is not None or b.ray_cast(o - shift, d)[0] is not None
            for i in range(41):
                x = BROW_PITCH / 2 - 10 + i * 0.5
                holes += [("front", x, z) for z in range(1, 25) if not hit(Vector((x, -40, z)), Vector((0, 1, 0)))]
                holes += [("top", x, y) for y in range(-8, 10) if not hit(Vector((x, y, 60)), Vector((0, 0, -1)))]
            RR.req(not holes, f"{m.id} beside {q.id}: {len(holes)} open places at the joint {holes[:4]}")


DOOR = (Vector((-5.0, -14.0, 0.0)), Vector((5.0, 0.0, 12.0)))              # the passable volume of env-dwarfkit-rock-postern: 10 x 14 x 12 at (0, -7, 6)


def m_postern(m):
    """Cliff around a side door: rock groups left and right step up, a lintel rock and the peaks lie over the opening."""
    p = Prop(m, "grey", 1.0)
    sides = {"left": ((-17.6, -7.0, 6.2, 5.6, 0, 15.5, 1), (-10.8, -6.0, 4.0, 6.4, 0, 24.0, 0), (-20.0, 3.4, 4.2, 8.8, 0, 34.0, 1), (-12.6, 3.8, 5.8, 8.8, 0, 41.0, 0), (-15.2, 5.0, 7.6, 7.4, 0, 53.0, 0), (-9.4, -11.6, 2.2, 1.4, 0, 3.6, 0)),
             "right": ((18.0, -6.6, 5.8, 5.8, 0, 20.0, 1), (10.9, -6.6, 4.1, 6.0, 0, 18.5, 1), (20.0, 3.8, 4.2, 8.6, 0, 29.0, 1), (12.7, 3.4, 5.9, 9.0, 0, 37.0, 0), (15.4, 5.4, 7.8, 7.0, 0, 46.5, 0), (14.6, -12.0, 2.4, 1.3, 0, 4.2, 0)),
             "above": ((0.2, -4.0, 12.8, 6.6, 13.4, 24.0, 0), (-3.6, -1.6, 7.0, 6.4, 18.0, 31.0, 1), (-5.4, 2.4, 9.0, 8.8, 13.4, 47.0, 0), (6.6, 3.4, 9.0, 8.6, 13.4, 42.0, 0), (0.6, 4.6, 8.8, 7.8, 15, 62.0, 0))}
    for side, row in sides.items():
        for i, (x, y, rx, ry, z0, z1, ledge) in enumerate(row):
            p.rock(x, y, rx, ry, z1 - z0, f"{side}-{i + 1}", z0=z0, top=0.72 if z1 < 60 else 0.55, tilt=0.08 if ledge else 0.16, bevel=0.5, cover="snow" if ledge else None, zsnow=38.0)
    p.done()
    m.passages.append({"name": "side door", "lo": Vector((-5.0, -14.0, 0.05)), "hi": Vector((5.0, 13.5, 12.0)), "axis": "y"})
    m.door = True
    m.place_note = ("The pivot is also the centre of the side door on the wall face (x = 0, y = 0, floor): put it on the door, front half before the wall, rear half in it. Passable: 10 x 14 x 12 studs at (0, -7, 6), open through the whole depth. "
                    "Rock only: the masonry frame with the gold band and diamond of env-dwarfkit-rock-postern is lost. ")


def check_door(mods):
    """Clear passage: no triangle of the mesh and no collision hull reaches into the door volume; and the opening stays a door, not a gap."""
    lo, hi = DOOR
    for m in mods:
        if not hasattr(m, "door"):
            continue
        RR.req(m.shift.length < 0.01, f"{m.id}: the pivot is not on the door centre (shift {tuple(m.shift)})")

        def tree(pts):
            bm = RR.hull_bm(pts)
            bmesh.ops.triangulate(bm, faces=list(bm.faces))
            bm.verts.ensure_lookup_table()
            bm.verts.index_update()
            t = BVHTree.FromPolygons([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces])
            bm.free()
            return t
        box = tree([Vector((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z + 0.05, hi.z)])

        def within(v):
            return all(lo[i] < v[i] < hi[i] for i in range(3))
        for part in m.parts.values():
            RR.req(not box.overlap(BVHTree.FromPolygons(part.V, part.T)) and not any(within(v) for v in part.V), f"{m.id}: rock in the door passage")
        for name, pts, _k in m.proxies:
            RR.req(not box.overlap(tree(pts)) and not any(within(v) for v in pts), f"{m.id}: collision {name} in the door passage")
        for side in ("left", "right", "above"):
            RR.req(any(n.startswith(side) for n, _p, _k in m.proxies), f"{m.id}: no collision {side}")
        V = [v for part in m.parts.values() for v in part.V]
        m.door_clear = [round(min(v.x for v in V if v.x > 0 and v.z < 11), 2), round(-max(v.x for v in V if v.x < 0 and v.z < 11), 2), round(min(v.z for v in V if abs(v.x) < 5 and v.z > 1), 2)]


# ------------------------------------------------------------------ table
_CLIFF = "flat ground, on top of another module of the set, or sunk; 16 stud grid, back (y = +8) against the mountain, walkable top at 16 studs"
_SET = [f"ENV-{i}" for i in range(773, 780)]
MODULES = [  # id, key, name, nominal, summary, category, tags, fn, realm, ground, replaces, slope, goesWith
    ("ENV-770", "successor_basalt_columns", "Robelior basalt column bundle", (28, 30, 22), "Bundle of six-sided basalt columns with obliquely cut tops, highest behind the middle, two fallen drums at the foot",
     ["volcano", "basalt", "columns"], m_basalt_columns, "orc", "flat or ash ground, may be sunk by up to 2 studs", ["env-ashlands-basalt-columns", "env-toyorc-basalt-columns"], 10, ["ENV-609", "ENV-772"]),
    ("ENV-771", "successor_standing_stone_grey", "Robelior standing stone grey", (8, 6, 9), "Grey standing stone with a leaning companion, foot stones and a little turf",
     ["mountain", "standing-stone", "menhir"], lambda m: m_standing_stone(m, "grey"), "dwarf", "any ground, may be sunk by up to 1 stud", ["env-toy-rock-standing-a"], 20, ["ENV-613"]),
    ("ENV-772", "successor_standing_stone_basalt", "Robelior standing stone basalt", (8, 6, 9), "Dark basalt standing stone with a leaning companion and foot stones, bare",
     ["volcano", "basalt", "standing-stone", "menhir"], lambda m: m_standing_stone(m, "basalt"), "orc", "any ground, may be sunk by up to 1 stud", ["env-toy-rock-standing-a"], 20, ["ENV-609", "ENV-770"]),
    ("ENV-773", "successor_cliff16_wall", "Robelior low cliff wall", (32, 16, 16), "Low cliff wall, 16 studs high, upright grey rocks with grass ledges and a walkable grass top; joins on both sides",
     ["mountain", "cliff", "wall", "modular"], m_cliff_wall, "dwarf", _CLIFF, ["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-wall-b", "env-toydwarf-rockwall-a"], 0, _SET),
    ("ENV-774", "successor_cliff16_end_l", "Robelior low cliff end left", (16, 16, 16), "Left end of the low cliff, the rocks step down at the free side; joins on its right side",
     ["mountain", "cliff", "end", "modular"], lambda m: m_cliff_end(m, -1), "dwarf", _CLIFF, ["env-toydwarf-cliff-end-l"], 0, _SET),
    ("ENV-775", "successor_cliff16_end_r", "Robelior low cliff end right", (16, 16, 16), "Right end of the low cliff, the rocks step down at the free side; joins on its left side",
     ["mountain", "cliff", "end", "modular"], lambda m: m_cliff_end(m, 1), "dwarf", _CLIFF, ["env-toydwarf-cliff-end-r"], 0, _SET),
    ("ENV-776", "successor_cliff16_corner_in", "Robelior low cliff corner inner", (16, 16, 16), "Inner corner of the low cliff; joins a wall on its left (x-) and a wall turned by -90 degrees in front of it (y-)",
     ["mountain", "cliff", "corner", "modular"], m_cliff_corner_in, "dwarf", _CLIFF, ["env-toydwarf-cliff-corner-in"], 0, _SET),
    ("ENV-777", "successor_cliff16_corner_out", "Robelior low cliff corner outer", (16, 16, 16), "Outer corner of the low cliff; joins a wall on its left (x-) and a wall turned by 90 degrees behind it (y+)",
     ["mountain", "cliff", "corner", "modular"], m_cliff_corner_out, "dwarf", _CLIFF, ["env-toydwarf-cliff-corner-out"], 0, _SET),
    ("ENV-778", "successor_cliff16_wall_b", "Robelior low cliff wall B", (32, 16, 16), "Second low cliff wall, 16 studs high, two high buttresses beside a low step, grass top; takes turns with the first wall in long runs",
     ["mountain", "cliff", "wall", "modular"], m_cliff_wall_b, "dwarf", _CLIFF, ["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-wall-b", "env-toydwarf-rockwall-a"], 0, _SET),
    ("ENV-779", "successor_cliff16_wall_short", "Robelior low cliff wall short", (16, 16, 16), "Short low cliff wall, 16 studs wide and high, three rock ledges and a grass top; fills 16 stud gaps in a run, joins on both sides",
     ["mountain", "cliff", "wall", "short", "modular"], m_cliff_wall_short, "dwarf", _CLIFF, ["env-toydwarf-cliff-wall-c", "env-toydwarf-rockwall-b"], 0, _SET),
]


def snowy(fn):
    def f(m):
        m.snow = True
        fn(m)
    return f


_SNOW_SET = [f"ENV-{i}" for i in range(780, 787)]
BASE = {t[1] + "_snow": t[1] for t in MODULES if t[0] in _SET}
MODULES += [(f"ENV-{int(t[0][4:]) + 7}", t[1] + "_snow", t[2] + " snow", t[3], t[4].replace("grass", "snow"), t[5] + ["snow", "winter"], snowy(t[6]), t[7], t[8],
             t[9] + ["env-toydwarf-cliff-cap-snow"], t[10], _SNOW_SET) for t in MODULES if t[0] in _SET]
_SMALL = "any ground, may be sunk by up to a quarter of its height"
MODULES += [
    ("ENV-787", "successor_rock_small", "Robelior small basalt rocks", (7.9, 6.4, 3.6), "Small group of upright basalt rocks, three grown together and four stones at the foot",
     ["volcano", "basalt", "small-rock"], m_rock_small, "orc", _SMALL, ["env-toyorc-rock-small"], 20, ["ENV-609", "ENV-772"]),
    ("ENV-788", "successor_sulfur_vent", "Robelior sulfur vent", (10.1, 8.7, 3.8), "Ring of basalt rocks around an open dark vent hole, broken orange and burnt orange sulfur plates on the rim and in patches down the flanks; smoke anchor over the hole",
     ["volcano", "basalt", "sulfur", "vent"], m_sulfur_vent, "orc", "flat ash or rock ground, not sunk (the hole must stay open)", ["env-toyorc-sulfur-vent"], 5, ["ENV-609", "ENV-787"]),
    ("ENV-789", "successor_lava_crust_hump", "Robelior lava crust hump", (22.5, 17, 4), "Low hump of broken basalt crust plates over glowing seams, upright basalt rocks at the edge; walkable",
     ["volcano", "basalt", "lava", "crust"], m_crust_hump, "orc", "flat ash or rock ground, may be sunk by up to 0.5 studs", ["env-ashlands-lava-crust-rock", "env-toyorc-lava-crust-rock"], 8, ["ENV-609", "ENV-798"]),
    ("ENV-790", "successor_rock_snow_small", "Robelior small snow rock", (6.1, 4.4, 4), "Small group of upright grey rocks with snow caps",
     ["mountain", "small-rock", "snow", "winter"], m_rock_snow_small, "dwarf", _SMALL, ["env-toydwarf-rock-snow-small"], 20, ["ENV-780"]),
    ("ENV-791", "successor_rock_boulder", "Robelior boulder", (11.7, 7.5, 4.5), "Boulder of grown together upright grey rocks with a grass cap and two satellite stones",
     ["mountain", "boulder"], m_rock_boulder, "dwarf", _SMALL, ["env-toy-rock-boulder-a"], 15, ["ENV-613", "ENV-771"]),
    ("ENV-792", "successor_rock_chunk", "Robelior rock chunk", (5.1, 4, 3), "Single broad grey rock with a lower shoulder",
     ["mountain", "small-rock"], m_rock_chunk, "dwarf", _SMALL, ["env-toy-rock-chunk-a"], 25, ["ENV-791", "ENV-793"]),
    ("ENV-793", "successor_rock_group", "Robelior small rock group", (4.3, 2.9, 1.3), "Three small grey rocks grown together and two pebbles, ground decoration without collision",
     ["mountain", "small-rock", "decoration"], m_rock_group, "dwarf", _SMALL, ["env-toy-rock-group-a"], 25, ["ENV-792", "ENV-796"]),
    ("ENV-794", "successor_rock_outcrop", "Robelior rock outcrop", (10.8, 6.8, 3.2), "Layered grey outcrop of two broad ledges with rocks at the corners",
     ["mountain", "outcrop"], m_rock_outcrop, "dwarf", _SMALL, ["env-toy-rock-outcrop-a"], 15, ["ENV-791", "ENV-792"]),
    ("ENV-795", "successor_stepping_stones", "Robelior stepping stones", (13.2, 3.8, 0.7), "Four flat grey stepping stones along a gentle curve, walkable",
     ["mountain", "stepping-stones", "path", "walkable"], m_stepping_stones, "dwarf", "flat ground or shallow water, may be sunk by up to 0.3 studs", ["env-toy-rock-stepping-a"], 8, ["ENV-796"]),
    ("ENV-796", "successor_pebbles", "Robelior pebbles", (3.3, 2.9, 0.35), "Six small grey pebbles, ground decoration without collision",
     ["mountain", "pebbles", "decoration"], m_pebbles, "dwarf", "any ground", ["env-toy-pebbles-a"], 30, ["ENV-793", "ENV-795"]),
    ("ENV-797", "successor_ember_crust_small", "Robelior ember crust small", (10.9, 10.3, 0.6), "Flat patch of nine dark crust plates with wide glowing cracks, without collision",
     ["volcano", "ember", "crust", "decoration"], lambda m: m_ember_crust(m, 9, 0.62), "orc", "flat ash or rock ground beside lava", ["env-veg-ember-crust"], 5, ["ENV-609", "ENV-789"]),
    ("ENV-798", "successor_ember_crust_large", "Robelior ember crust large", (13.9, 13.1, 0.6), "Flat patch of fourteen dark crust plates with glowing cracks, without collision",
     ["volcano", "ember", "crust", "decoration"], lambda m: m_ember_crust(m, 14, 0.52), "orc", "flat ash or rock ground beside lava", ["env-toy-orc-ember-crust-a"], 5, ["ENV-609", "ENV-789"]),
]
MODULES += [
    ("ENV-799", "successor_basalt_peaks", "Robelior basalt peaks", (10, 8.2, 11), "Small ridge of eight tall blunt basalt peaks grown together, the outer ones leaning outwards; natural obstacle",
     ["volcano", "basalt", "peaks", "obstacle"], m_rock_peaks, "orc", "any ground, may be sunk by up to 2 studs", ["env-toyorc-rock-spikes"], 15, ["ENV-609", "ENV-787", "ENV-800"]),
    ("ENV-800", "successor_obsidian_peaks", "Robelior obsidian peaks", (17, 19.2, 18.4), "Group of eight slim black obsidian peaks grown together, ringed by low basalt rocks",
     ["volcano", "obsidian", "peaks", "obstacle"], m_obsidian_peaks, "orc", "any ground, may be sunk by up to 2 studs", ["env-ashlands-obsidian-shards", "env-toyorc-obsidian-shards"], 12, ["ENV-609", "ENV-799"]),
]
_NEEDLE = ["env-ashlands-obsidian-spire"]
MODULES += [
    ("ENV-801", "successor_needle_base", "Robelior rock needle base", (40, 42, 36), "Foot of the tall rock needle: grouped basalt columns that step up to a flat seat at 32 studs, glowing lava veins in the cracks",
     ["volcano", "basalt", "lava", "needle", "landmark", "modular"], m_needle_base, "orc", "flat ash or rock ground, may be sunk by up to 2 studs (the seat sinks with it)", _NEEDLE + ["env-toyorc-spire-base"], 3, ["ENV-802", "ENV-803", "ENV-799", "ENV-800"]),
    ("ENV-802", "successor_needle_shaft", "Robelior rock needle shaft", (16, 16, 48), "Middle of the tall rock needle: grouped faceted basalt columns over the whole height, one with a glowing crack, flat seat at 48 studs for the pointed top or the old forge crown",
     ["volcano", "basalt", "lava", "needle", "landmark", "modular"], m_needle_shaft, "orc", "on the seat of ENV-801 (32 studs above its foot), same axis", _NEEDLE + ["env-toyorc-spire-shaft"], 0, ["ENV-801", "ENV-803"]),
    ("ENV-803", "successor_needle_top", "Robelior rock needle top", (10.4, 10.4, 36), "Pointed top of the tall rock needle: the columns of the shaft run on, step up and close in on an obsidian peak",
     ["volcano", "basalt", "obsidian", "needle", "landmark", "modular"], m_needle_top, "orc", "on the seat of ENV-802 (48 studs above its foot), same axis", _NEEDLE, 0, ["ENV-801", "ENV-802"]),
]
MODULES += [
    ("ENV-804", "successor_lava_tee", "Robelior lava tee", (32, 32, 10), "T junction of the lava channel: lava ports at the front, the back and the right side, banks of upright basalt rocks with low shore stones, three rafts of cooled crust",
     ["volcano", "basalt", "lava", "junction", "modular"], m_lava_tee, "orc", "flat ash or rock ground, 16 stud grid, same foot height as the other channel pieces", ["env-toyorc-lava-tee"], 0, ["ENV-610", "ENV-672", "ENV-673", "ENV-674", "ENV-675"]),
]
_CRYSTAL = "any ground, may be sunk by up to 0.4 studs"
MODULES += [(f"ENV-{805 + i}", f"successor_crystal_{k}", f"Robelior small crystals {k.replace('_', ' ')}", size, text, tags + ["crystal", "accent"], fn, realm, _CRYSTAL, [old], 20, near) for i, (k, size, text, tags, fn, realm, old, near) in enumerate((
    ("red_a", (6.66, 5.86, 4.7), "Small cluster of five red crystals, one tall in the middle, on a dark rock foot; not glowing", ["volcano", "red"], m_crystal_red_a, "orc", "env-toyorc-crystal-red-a", ["ENV-612", "ENV-806", "ENV-807"]),
    ("red_b", (5.96, 3.99, 5.0), "One tall and one leaning red crystal with a splinter between low dark rocks; not glowing", ["volcano", "red"], m_crystal_red_b, "orc", "env-toyorc-crystal-red-b", ["ENV-612", "ENV-805", "ENV-807"]),
    ("red_c", (6.19, 4.17, 2.93), "Low fan of seven short red crystals between dark stones; not glowing", ["volcano", "red"], m_crystal_red_c, "orc", "env-toyorc-crystal-red-c", ["ENV-612", "ENV-805", "ENV-806"]),
    ("ice_a", (7.0, 6.44, 4.09), "Cluster of six pale ice blue and sky blue crystals on grey rocks; not glowing, without collision", ["mountain", "ice", "winter"], m_crystal_ice_a, "dwarf", "env-veg-ice-crystal-a", ["ENV-790", "ENV-809"]),
    ("ice_b", (6.79, 6.25, 4.35), "Cluster of seven sky blue, deep blue and ice white crystals on grey rocks; not glowing, without collision", ["mountain", "ice", "winter"], m_crystal_ice_b, "dwarf", "env-veg-ice-crystal-b", ["ENV-790", "ENV-808"]),
    ("ember", (6.6, 6.53, 4.74), "Cluster of six orange, gold and amber crystals on dark rocks; not glowing, without collision", ["volcano", "ember"], m_crystal_ember, "orc", "env-veg-ember-crystal", ["ENV-797", "ENV-787"])))]
_BROW = "flat base sunk 2 studs into the ground or the piece below, on a facade edge or cliff top; the front leans out over it"
MODULES += [(f"ENV-{811 + i}", f"successor_brow_{k}", f"Robelior rock brow {k}", (56, 32, 32), f"Rock overhang, variant {k.upper()}: one ledge of three cracked beds of grey rock, each leaning out over the one below, with snow on the crest; modules 48 studs apart form one closed run",
             ["mountain", "brow", "overhang", "snow", "modular"], fn, "dwarf", _BROW, ["env-toypeak-brow-a", "env-toypeak-crag-brow", "env-dwarfkit-rock-brow"], 0, ["ENV-811", "ENV-812", "ENV-622", "ENV-684"]) for i, (k, fn) in enumerate((("a", m_brow_a), ("b", m_brow_b)))]
MODULES += [
    ("ENV-813", "successor_postern", "Robelior postern cliff", (48, 26, 62), "Cliff of stepped grey rocks with snow on the ledges and peaks around an open 10 x 12 side door",
     ["mountain", "cliff", "door", "passage", "modular"], m_postern, "dwarf", "flat ground in front of a wall, the pivot on the door centre; not sunk (the floor of the door)", ["env-dwarfkit-rock-postern", "env-toypeak-crag-postern"], 0, ["ENV-622", "ENV-684", "ENV-811"]),
]
KEYS = [t[1] for t in MODULES]
RR.NO_FIT.update(KEYS)
RR.FIXED_XY.update(k for k in KEYS if "cliff16" in k or "lava_tee" in k)                    # keep the cell pivot


def build(row):
    mid, key, name, nominal, summary, tags, fn = row[:7]

    def start(m):
        m.base, m.snow = BASE.get(key, key), False
        m.rng = random.Random(zlib.crc32(f"{RR.KIT}:{m.base}".encode()))        # as in RR.Module, but a snow module draws the numbers of its sibling
        fn(m)
        if row[7] == "orc":
            facet_tones(m)
    m = RR.build_module((mid, key, name, nominal, summary, "rock", tags, start))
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


def _overlap(p, q):
    """Two convex outlines on the plane share more than their edges (a point of one lies clearly inside the other;
    the chamfered lump is up to 0.04 studs hollow against its convex outline)."""
    return any(_inside(a, o, -0.06) for x, o in ((p, q), (q, p)) for a in x + [(sum(v[0] for v in x) / len(x), sum(v[1] for v in x) / len(x))])


def check_seams(mods):
    """On the joint plane every module shows exactly the pieces of the seam group, from the ground to the top: the whole outline and nothing of
    its own. So no cut face of a module can lie open beside its neighbour or flicker against it. Own shells also keep a distance."""
    whole = RR.Part()
    graft(whole, seam_group(), None, (Vector((0, -HALF, 0)), Vector((99, HALF, H))))
    ref = _plane(whole, Matrix.Identity(4))
    RR.req(len(ref) == 4, f"joint outline: {len(ref)} pieces instead of 4")
    RR.req(not any(_overlap(p, q) for i, p in enumerate(ref) for q in ref[:i]), f"joint outline: pieces overlap on the plane {[[tuple(round(v, 2) for v in q) for q in p] for p in ref]}")
    for m in mods:
        for sd in getattr(m, "seams", ()):
            inv = SEAM[sd](m.nominal[0] / 2).inverted()
            shells = [[inv @ v for v in part.V[v0:v1]] for part in m.parts.values() for _a, _b, v0, v1 in part.chunks]
            got = [p for part in m.parts.values() for p in _plane(part, inv)]
            pts = [q for p in got for q in p]
            RR.req(pts, f"{m.id} {sd}: nothing on the joint plane")
            gap = max(min(math.dist(a, b) for b in pts) for p in ref for a in p)
            out = [q for q in pts if not any(_inside(q, p) for p in ref)]
            own = min(min(abs(q.x) for q in vs) for vs in shells[:m.own_shells])
            m.seam_gap = max(getattr(m, "seam_gap", 0.0), gap)
            m.own_gap = min(getattr(m, "own_gap", 99.0), own)
            RR.req(gap < 0.06, f"{m.id} {sd}: joint outline off by {gap:.2f} studs")
            RR.req(not out, f"{m.id} {sd}: own points outside of the joint outline {[tuple(round(v, 2) for v in q) for q in out]}")
            RR.req(len(got) == len(ref), f"{m.id} {sd}: {len(got)} cut faces on the joint plane, not only the {len(ref)} of the seam group {[[tuple(round(v, 2) for v in q) for q in p] for p in got]}")
            RR.req(own >= JOINT_GAP - 0.03, f"{m.id} {sd}: own shell only {own:.3f} studs from the joint plane")


def _flat(m, z):
    """Corner points of the module on the height z."""
    return [(v.x, v.y) for part in m.parts.values() for v in part.V if abs(v.z - z) < 0.02]


def check_stack(mods):
    """Needle: seats at 32 and 48, every module on the axis, the foot of the next module (and the neck of the kept forge crown) stands
    completely on the flat seat below it, and nothing of the lower module reaches into the upper one."""
    by = {m.id: m for m in mods if hasattr(m, "stack")}
    for m in by.values():
        lo, hi = bounds(m)["min"], bounds(m)["max"]
        RR.req(all(abs(lo[i] + hi[i]) < 0.02 for i in (0, 1)) and m.shift.length < 0.01, f"{m.id}: not on the axis 0, 0 ({lo} {hi}, shift {m.shift})")
        seat = m.stack["seatStuds"]
        RR.req(seat is None or max(v.z for _n, pts, _k in m.proxies for v in pts) <= seat + 0.01, f"{m.id}: collider above the seat")
    square = [(x * NECK / 2, y * NECK / 2) for x in (-1, 1) for y in (-1, 1)]
    for low, up in (("ENV-801", "ENV-802"), ("ENV-802", "ENV-803"), ("ENV-802", None)):
        if low not in by or (up and up not in by):
            continue
        m, seat = by[low], by[low].stack["seatStuds"]
        top, foot = _flat(m, seat), _flat(by[up], 0.0) if up else square
        who = up or "forge crown"
        RR.req(len(top) > 3 and len(foot) > 3, f"{low}: no flat seat at {seat}")
        out = [q for q in foot if len(top) < 4 or not _inside(q, top, 0.0)]
        RR.req(not out, f"{who} does not stand on the seat of {low}: {[tuple(round(v, 2) for v in q) for q in out]}")
        m.stack.setdefault("fits", {})[who] = round(min((min(math.dist(q, c) for q in foot) for c in top), default=0.0), 2)
        if up:
            high = [(v.x, v.y, v.z - seat) for part in m.parts.values() for v in part.V if v.z > seat + 0.02]
            if high:                                                    # parts beside the shaft: no edge or corner of one mesh lies inside the other
                a = BVHTree.FromPolygons([v - Vector((0, 0, seat)) for v in m.part().V], m.part().T)
                b = BVHTree.FromPolygons(by[up].part().V, by[up].part().T)
                hit = [(i, j) for i, j in a.overlap(b) if max(m.part().V[k].z for k in m.part().T[i]) > seat + 0.05]
                RR.req(not hit, f"{low} reaches into {up}: {len(hit)} triangle pairs")
        else:
            RR.req(not [1 for part in m.parts.values() for v in part.V if v.z > seat + 0.02], f"{low}: something stands above the seat of the crown")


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
    m.flat_z = max(planes, key=planes.get)[2:]
    RR.req(n and low <= TOP_SINK, f"{m.id}: visible top up to {low:.2f} studs under the walkable top ({n} rays)")
    cells = m.lumps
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
    check_stack(mods)
    check_ports(mods)
    check_brows(mods)
    check_door(mods)
    bpy.context.view_layer.update()
    qa = [C.check_asset(c) for c in lib.children]
    for q in qa:
        RR.req(q["ok"], f"{q['collection']}: {q['issues']}")
    return mods, report, qa


# ------------------------------------------------------------------ files
def _dump(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


# visual and collision Model assets on Roblox (assets/catalog/roblox-rock-successor-asset-ids.md); modules without collision have no collision asset
ASSET_IDS = {
    "ENV-770": "98198404978229", "ENV-771": "95153374056913", "ENV-772": "106254009482030",
    "ENV-773": "108403095488021", "ENV-774": "104885028824149", "ENV-775": "96456265088557",
    "ENV-776": "139934690602028", "ENV-777": "126609824907807", "ENV-778": "117756317148146",
    "ENV-779": "128316140472528", "ENV-780": "100646052333987", "ENV-781": "127270208444892",
    "ENV-782": "136063349257190", "ENV-783": "97293400930914", "ENV-784": "119249568645987",
    "ENV-785": "101034878380162", "ENV-786": "95190602157061", "ENV-787": "72486613239650",
    "ENV-788": "86428034851881", "ENV-789": "114380313644760", "ENV-790": "126570575302122",
    "ENV-791": "105676022400183", "ENV-792": "138953770791608", "ENV-793": "134448022185951",
    "ENV-794": "84026043620461", "ENV-795": "97330553804094", "ENV-796": "134520946271502",
    "ENV-797": "70404214605119", "ENV-798": "128682572923626", "ENV-799": "102961350880486",
    "ENV-800": "110491010203274", "ENV-801": "109491047710172", "ENV-802": "100849795584452",
    "ENV-803": "137124531737397", "ENV-804": "81388252592065", "ENV-805": "85859604959705",
    "ENV-806": "132447526863990", "ENV-807": "99755657051688", "ENV-808": "72354705702954",
    "ENV-809": "129166295447556", "ENV-810": "73676099521416", "ENV-811": "86678689721166",
    "ENV-812": "109212707747795", "ENV-813": "94317053748516",
}
COLLISION_IDS = {
    "ENV-770": "83505565784661", "ENV-771": "89621667249719", "ENV-772": "94529845220072",
    "ENV-773": "126916749540178", "ENV-774": "104100686000709", "ENV-775": "93279807603167",
    "ENV-776": "135849465144373", "ENV-777": "122821014415464", "ENV-778": "103941770979645",
    "ENV-779": "115759652120749", "ENV-780": "135085896338361", "ENV-781": "125698317731537",
    "ENV-782": "112708641384194", "ENV-783": "82724825783355", "ENV-784": "98270367027473",
    "ENV-785": "126623949701080", "ENV-786": "138255313325016", "ENV-787": "111323866130543",
    "ENV-788": "81292832591595", "ENV-789": "116394032065362", "ENV-790": "116674063949863",
    "ENV-791": "77243312194675", "ENV-792": "118339052161289", "ENV-794": "139014320232242",
    "ENV-795": "138800761811191", "ENV-799": "123063091341096", "ENV-800": "99720248174487",
    "ENV-801": "86696828737000", "ENV-802": "84536555002482", "ENV-803": "119361181200442",
    "ENV-804": "112147741735344", "ENV-805": "140148640913120", "ENV-806": "101222346825844",
    "ENV-807": "120164171729721", "ENV-811": "121586004490841", "ENV-812": "121749071083536",
    "ENV-813": "95243014156091",
}
CHECKED = "2026-12-30"                                       # uploaded assets updated in place and load-checked in Studio
UPDATED_COLLISION = ("ENV-770", "ENV-788", "ENV-789", "ENV-801", "ENV-802", "ENV-811", "ENV-812")
STATUS = ("hochgeladen, nicht platziert: visual mesh and, where the module has collision, collision GLB uploaded to Roblox 2026-12-29, "
          f"visual meshes and the changed collision assets updated in place {CHECKED} (same asset ids), load-checked and measured in Studio {CHECKED}, not placed, not walk-tested in Roblox.")
RECORD = "assets/catalog/roblox-rock-successor-asset-ids.md"          # holds the SHA256 of every uploaded GLB


def not_uploaded(mods, out):
    """Exported GLBs that are not the uploaded ones: {id: ["visual", "collision"]}, from the recorded SHA256 of each upload."""
    known = dict(re.findall(r"^\| (ENV-\S+\.glb) \| ([0-9a-f]{64}) \|", (REPO / RECORD).read_text(encoding="utf-8"), re.M))
    found = {}
    for m in mods:
        for part, name in (("visual", f"{m.id}-{m.key}.glb"), ("collision", f"{m.id}-{m.key}-collision.glb")):
            if part == "visual" or m.proxies:
                if hashlib.sha256((out / name).read_bytes()).hexdigest() != known[name]:
                    found.setdefault(m.id, []).append(part)
    return found


def status_all(newer):
    if not newer:
        return STATUS
    ids = {part: ", ".join(i for i in sorted(newer) if part in newer[i]) or "none" for part in ("visual", "collision")}
    return STATUS + f" The uploaded asset is older than the local source (GLB differs from the recorded SHA256) for visual: {ids['visual']}; collision: {ids['collision']}."


def status(mid, newer=()):
    what = "visual mesh and collision GLB uploaded to Roblox" if mid in COLLISION_IDS else "visual mesh uploaded to Roblox, collision none"
    col = "" if mid not in COLLISION_IDS else " and collision asset" if mid in UPDATED_COLLISION else " (collision asset unchanged since 2026-12-29)"
    text = (f"hochgeladen, nicht platziert: {what}, not placed, not walk-tested in Roblox. Visual asset{col} updated in place {CHECKED} (same asset id). "
            f"Load check {CHECKED}: InsertService:LoadAsset in a new unpublished Baseplate, loads and measures as in the spec{' of that version' if newer else ''}.")
    if newer:
        rest = "" if mid not in COLLISION_IDS or "collision" in newer else " The uploaded collision asset matches the local source."
        text += f" The uploaded {' and '.join(newer)} asset is older than the local source: later changes are not uploaded and not loaded in Studio.{rest}"
    return text


NOT_UPLOADED = "Blender only: not uploaded, not imported into Studio, not placed, not walk-tested in Roblox."


def bounds(m):
    vs = [v for p in m.parts.values() for v in p.V]
    return {k: [round(fn(v[i] for v in vs), 2) + 0.0 for i in range(3)] for k, fn in (("min", min), ("max", max))}


def write(mods, report, qa):
    out = REPO / "assets/export" / KIT
    for m in mods:
        g = RR.export_glb(m, m._root, m._visual, out / f"{m.id}-{m.key}.glb")
        assert g["with_COLOR_0"] == g["primitives"], f"vertex colours lost in {m.id}"
        m.res["glb"] = g
        lo, hi, _n = RR.glb_bounds_and_nodes(out / f"{m.id}-{m.key}.glb")
        if m._col:
            RR.export_collision_glb(m, m._root, m._col, out / f"{m.id}-{m.key}-collision.glb", (lo, hi))
    newer, assets = not_uploaded(mods, out), []
    print("not uploaded:", newer)
    for m, q in zip(mods, qa):
        realm, _ground, replaces = m.row[7:10]
        a = {"id": m.id, "kind": "ENV", "name": m.name, "category": "environment", "status": "new-v1", "owner": "rock successors (tools/gen/kit_rock_successors.py)",
             "provenance": "procedural", "budget": "hero (up to 3000 triangles for the whole module)", "origin": "ground",
             "grid": f"nominal {'x'.join(str(v) for v in m.nominal)} studs" + (f" ({m.grid_note})" if hasattr(m, "grid_note") else " (target size, not on a grid)") + f"; measured {', '.join(str(round(v, 1)) for v in m.size)} studs",
             "maxTriangles": m.tri_limit, "triangles": q["tris"], "materials": len(q["materials"]),
             "meshes": {k: v["triangles"] for k, v in m.res["meshes"].items()}, "collisionProxies": len(m.proxies), "lod1Triangles": m.res["lod1_triangles"],
             "dimensions": [round(v * S, 3) for v in m.size], "dimensionsStuds": [round(v, 2) for v in m.size], "xyTol": round(0.02 * S * max(m.size[:2]), 3),
             "notes": m.summary, "realm": realm, "replaces": replaces,
             "collision": {"export": f"assets/export/{KIT}/{m.id}-{m.key}-collision.glb (ignored by Git) and the .blend collection '{KIT} | collision'" if m.proxies else None,
                           "proxies": [{"name": n, "fidelity": k, "minStuds": [round(min(p[i] for p in pts), 2) for i in range(3)], "maxStuds": [round(max(p[i] for p in pts), 2) for i in range(3)]} for n, pts, k in m.proxies]}}
        if hasattr(m, "stack"):
            a["stack"] = m.stack
        if hasattr(m, "brow"):
            a["run"] = {"pitchStuds": BROW_PITCH, "pastJointStuds": m.nominal[0] / 2 - BROW_PITCH / 2, "overhangStuds": m.overhang}
        if hasattr(m, "door"):
            a["passable"] = [{"name": "side door", "sizeStuds": [DOOR[1][i] - DOOR[0][i] for i in range(3)], "centerStuds": [(DOOR[1][i] + DOOR[0][i]) / 2 for i in range(3)], "clearRightLeftTopStuds": m.door_clear}]
        if hasattr(m, "ports"):
            a["lavaPorts"] = [{"name": n, "positionStuds": [16 * d[0], 16 * d[1], PORT_Z], "halfWidthStuds": PORT} for n, d in m.ports]
            a["portOutlineOffStuds"] = m.port_off
        if hasattr(m, "anchors"):
            a["anchors"] = m.anchors                                # further keys of an anchor (size, direction) are repeated in its use text, which is all the sidecars print
        if hasattr(m, "seams"):
            a["fit"] = {"cellStuds": list(m.nominal), "seamFaces": list(m.seams), "walkableTopStuds": H, "visibleTopLowestStuds": round(H - m.top_gap, 2),
                        "boundsStuds": bounds(m), "capLumpsPerCell": m.lumps, "largestFlatTopShare": m.flat_share,
                        "capMaterial": "snow" if m.snow else "grass", "ownRockToJointStuds": round(m.own_gap, 2)}
            if m.snow:
                a["fit"]["snowTriangles"], a["fit"]["grassSibling"] = m.snow_tris, f"ENV-{int(m.id[4:]) - 7}"
        assets.append(a)
    _dump(REPO / "assets/specs" / f"{KIT}.json", {
        "kit": KIT, "version": 1, "source": f"assets/source/{BLEND}", "generator": "tools/gen/kit_rock_successors.py", "validator": "tools/gen/validate_kit.py",
        "previews": f"assets/previews/{KIT}/modules/<ID>/{{front,side,rear,three-quarter}}.png (ignored by Git, regenerate with --previews)",
        "libraryCollection": C.LIBRARY_COLLECTION, "rootPrefix": C.ROOT_PREFIX,
        "units": "1 Blender unit = 1 m, Z up, front -Y; the saved .blend is in metres, GLB exports are scaled by 1/0.28 (1 GLB unit = 1 stud) and carry per-corner vertex colours (COLOR_0)",
        "provenance": "procedural", "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "reuseDecision": "extends the modular rock kit: crag() and palettes of robelior_ridge_kit.py, cap(), checks and exporters of robelior_rock.py; no external asset or dependency",
        "approval": "candidate, built " + BUILT + ", renders reviewed by agent only, no owner sign-off. " + status_all(newer),
        "budgets": {"module": [100, RR.TRI_LIMIT_MESH], "perMeshMax": RR.TRI_LIMIT_MESH}, "assets": assets})
    for m in mods:
        realm, ground, _rep, slope, near = m.row[7:12]
        _dump(REPO / "assets/catalog/models" / f"{m.id}.json", {
            "id": m.id, "summary": m.summary, "category": "rock", "realms": [realm], "tags": ["robelior", "rock-successor"] + m.tags,
            "ids": [{"type": "Model", "id": d[m.id], "state": "current", "name": n} for n, d in (("visual", ASSET_IDS), ("collision", COLLISION_IDS)) if m.id in d],
            "placement": {"ground": ground, "maxSlopeDeg": slope, "clearanceStuds": 0, "goesWith": [i for i in near if i != m.id]},
            "notes": f"Built {BUILT} (Claude). Front, side, rear and three-quarter renders reviewed {BUILT} by the building agent (Claude) only, no owner sign-off. Front = -Y, pivot = middle of the "
                     + ("cell" if hasattr(m, "seams") else "footprint") + " on the underside. Collision: " + (RR._proxy_summary(m) or "none (CanCollide off), as the old module") + ". "
                     + "".join(f"Anchor {k['name']} at {k['positionStuds']} studs (x, y, z up): {k['use']}. " for k in getattr(m, "anchors", ()))
                     + (("Stacked on the axis 0, 0, same yaw: " + (f"seat {m.stack['seatStuds']:g} studs above its foot, carries {' or '.join(m.stack['carries'])}. " if m.stack["carries"] else f"stands on {m.stack['standsOn']}. ")) if hasattr(m, "stack") else "")
                     + (getattr(m, "glow_note", "The glowing cracks are a separate mesh, material Neon. ") if "Lava_Neon" in m.parts else "")
                     + getattr(m, "place_note", "")
                     + (f"{'Snow' if m.snow else 'Grass'} lumps and front lip have no collision; the walkable top is flat at 16 studs, the visible {'snow' if m.snow else 'grass'} lies up to "
                        f"{m.top_gap} studs lower. Does not join the old env-toydwarf-cliff modules: replace whole runs only. "
                        + ("Same mesh as its grass sibling " + f"ENV-{int(m.id[4:]) - 7}, only the cap colour differs. " if m.snow else "") if hasattr(m, "seams") else "") + (status(m.id, newer.get(m.id, ())) if m.id in ASSET_IDS else NOT_UPLOADED)})
    blend = REPO / "assets/source" / BLEND
    C.save_blend(blend)
    hits = C.scan_blend_for_absolute_paths(blend)
    assert not hits, f"absolute paths in the source: {hits}"
    _dump(REPO / "assets/reports" / f"{KIT}.build.json", report)


# ------------------------------------------------------------------ renders
ROW = [("end_l", -72, 0, 0), ("wall_short", -56, 0, 0), ("wall_b", -32, 0, 0), ("wall", 0, 0, 0), ("corner_in", 24, 0, 0), ("wall_b", 24, -24, -90), ("corner_out", 24, -48, -90),
       ("wall", 48, -48, 0), ("wall_short", 72, -48, 0), ("end_r", 88, -48, 0)]


def previews(mods):
    import robelior_rock_preview as PV
    for m in mods:
        for view, d in PV.VIEWS.items():
            sc, co = PV.new_scene(640, 640)
            PV.ground(sc, 300)
            PV.place(sc, m, (0, 0, 0))
            fx = m.size.x / 2 + 3.5
            PV.figure(sc, {"front": (fx, 0, 0), "side": (0, m.size.y / 2 + 3.5, 0), "rear": (-fx, 0, 0), "three-quarter": (-fx, 0, 0)}[view])      # never in front of the module
            PV.frame(co, Vector((0, 0, m.size.z / 2)) * S, d, m.size.length / 2 * S * 3.0 + min(3.0, 0.3 + 0.05 * m.size.length), 50)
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
    c16 = "successor_cliff16_"
    sc, co = PV.new_scene(2400, 1500)
    PV.ground(sc, 900)
    rows = [(80, [("ridge_straight_a", 56), ("cliff_wall", 34), ("organic_cliff", 34), ("basalt_ridge_straight_a", 56)]),
            (14, [(c16 + k, w) for k, w in (("end_l", 20), ("wall_short", 20), ("wall", 36), ("wall_b", 36), ("end_r", 20), ("corner_in", 20), ("corner_out", 20))]),
            (-34, [(c16 + k + "_snow", w) for k, w in (("end_l", 20), ("wall_short", 20), ("wall", 36), ("wall_b", 36), ("end_r", 20), ("corner_in", 20), ("corner_out", 20))]),
            (-88, [("boulder_cluster", 26), ("successor_standing_stone_grey", 14), ("successor_standing_stone_basalt", 14), ("successor_basalt_columns", 32), ("basalt_rock", 28)])]
    for y, items in rows:
        x = -sum(w + 5 for _k, w in items) / 2
        for key, w in items:
            m = kit.get(key) or new[key]
            PV.place(sc, m, (x + w / 2, y, 0))
            label(sc, ("Kit " if key in kit else "NEU ") + m.id, (x + w / 2, y - m.size.y / 2 - 6, 0.1))
            x += w + 5
    PV.figure(sc, (-76, -92, 0))
    PV.frame(co, Vector((0, 0, 6)) * S, (0.0, -1.0, 0.85), 430 * S, 50)
    PV.render(sc, Path(outdir) / "muster-vergleich.png")
    joint = (-0.25, -1.0, 0.22)
    shots = [("muster-reihe", "", (-0.45, -1.0, 0.62), (10, -20, 4), 250), ("muster-reihe-nah", "", (-0.62, -1.0, 0.30), (10, -14, 7), 85), ("muster-reihe-oben", "", (0.35, -0.6, 1.0), (10, -22, 8), 240),
             ("muster-reihe-hinten", "", (0.4, 1.0, 0.5), (-24, 0, 6), 130), ("muster-schnee", "_snow", (-0.45, -1.0, 0.62), (10, -20, 4), 250), ("muster-schnee-nah", "_snow", (-0.62, -1.0, 0.30), (10, -14, 7), 85),
             ("muster-schnee-oben", "_snow", (0.35, -0.6, 1.0), (10, -22, 8), 240),
             ("muster-fuge-779-778", "", joint, (-48, -7, 8), 34), ("muster-fuge-778-773", "", joint, (-16, -7, 8), 34), ("muster-fuge-773-776", "", joint, (16, -7, 8), 34),
             ("muster-fuge-776-778", "", (-1.0, -0.25, 0.22), (17, -8, 8), 34), ("muster-fuge-778-777", "", (-1.0, 0.1, 0.3), (17, -40, 8), 34), ("muster-fuge-773-779", "", joint, (64, -55, 8), 34),
             ("muster-fuge-oben", "", (0.1, -0.5, 1.0), (-16, 0, 15), 40), ("muster-fuge-hinten", "", (0.2, 1.0, 0.25), (-16, 8, 8), 34),
             ("muster-fuge-schnee-785-780", "_snow", joint, (-16, -7, 8), 34)]
    for nm, suffix, d, tgt, dist in shots:
        sc, co = PV.new_scene(2000, 1100) if "fuge" not in nm else PV.new_scene(1400, 1000)
        PV.ground(sc, 900)
        for key, x, y, yaw in ROW:
            PV.place(sc, new[c16 + key + suffix], (x, y, 0), yaw)
        PV.figure(sc, (-4, -14, 0))
        PV.figure(sc, (48, -46, H))
        PV.frame(co, Vector(tgt) * S, d, dist * S, 50)
        PV.render(sc, Path(outdir) / f"{nm}.png")


def old_model(sc, oid, loc):
    """The old module from its own .blend beside the new one (render only). The files use studs, this scene metres. Returns False if it is not in this branch."""
    path = REPO / "assets/source" / f"{oid}.blend"
    if not path.exists():
        return False
    with bpy.data.libraries.load(str(path)) as (src, dst):
        dst.objects = list(src.objects)
    obs = [o for o in dst.objects if o and o.type == "MESH" and not re.search(r"COL|collision|LOD|lod\d", o.name) and not any(re.search(r"collision|LOD", c.name, re.I) for c in o.users_collection)]
    dims = json.loads((REPO / "assets/specs" / f"{oid}.json").read_text(encoding="utf-8"))["dimensions"]
    bpy.context.view_layer.update()
    def world(o):
        return o.matrix_basis if o.parent is None else world(o.parent) @ o.matrix_parent_inverse @ o.matrix_basis
    pts = [world(o) @ v.co for o in obs for v in o.data.vertices]
    ext = max(max(v[i] for v in pts) - min(v[i] for v in pts) for i in range(3))
    k = max(dims) / ext * S
    for o in obs:
        w = world(o)
        o.parent = None
        o.matrix_world = Matrix.Translation(Vector(loc) * S) @ Matrix.Scale(k, 4) @ w
        o.hide_render = False
        sc.collection.objects.link(o)
    return True


def pairs(out, items, view, dist, size=(2400, 1100), figure_at=(0, 0), text=1.0, gap=3.0):
    """Upper row: old modules; lower row: the new ones at the same place."""
    import robelior_rock_preview as PV
    new = {t[0]: build(t) for t in MODULES if t[0] in {i[1] for i in items}}
    sc, co = PV.new_scene(*size)
    PV.ground(sc, 900)
    depth = max(m.size.y + 0.9 * max(0.0, m.size.z - 5) for m in new.values()) + 6 * text
    x = -sum(new[i].size.x + gap for _o, i in items) / 2
    for oid, i in items:
        m = new[i]
        cx = x + (m.size.x + gap) / 2
        PV.place(sc, m, (cx, -depth / 2, 0))
        label(sc, "NEU " + i, (cx, -depth / 2 - m.size.y / 2 - 1.6 * text, 0.05), text)
        ok = old_model(sc, oid, (cx, depth / 2, 0))
        label(sc, "ALT" if ok else "ALT nicht im Zweig", (cx, depth / 2 - m.size.y / 2 - 1.6 * text, 0.05), text)
        x += m.size.x + gap
    PV.figure(sc, (*figure_at, 0))
    PV.frame(co, Vector((0, 0, 0)) * S, view, dist * S, 50)
    PV.render(sc, out)


def sheet_small(outdir):
    pairs(Path(outdir) / "muster-klein.png", [("env-toy-pebbles-a", "ENV-796"), ("env-toy-rock-group-a", "ENV-793"), ("env-toy-rock-chunk-a", "ENV-792"), ("env-toydwarf-rock-snow-small", "ENV-790"), ("env-toyorc-rock-small", "ENV-787"),
                                                ("env-toy-rock-boulder-a", "ENV-791"), ("env-toy-rock-outcrop-a", "ENV-794"), ("env-toy-rock-stepping-a", "ENV-795"), ("env-toyorc-sulfur-vent", "ENV-788")], (0, -1, 0.75), 155, (2600, 900), (-53, -10), 1.2)
    pairs(Path(outdir) / "muster-klein-krusten.png", [("env-toyorc-lava-crust-rock", "ENV-789"), ("env-veg-ember-crust", "ENV-797"), ("env-toy-orc-ember-crust-a", "ENV-798")], (0, -1, 0.85), 115, (2000, 1200), (-32, -14), 1.2)


    PV = sys.modules["robelior_rock_preview"]
    sc, co = PV.new_scene(1400, 1000)
    PV.ground(sc, 900)
    PV.place(sc, build(next(t for t in MODULES if t[0] == "ENV-788")), (0, 0, 0))
    PV.frame(co, Vector((0, 0, 1.6)) * S, (-0.4, -1, 0.6), 27 * S, 50)
    PV.render(sc, Path(outdir) / "muster-schwefel.png")


def sheet_peaks(outdir):
    pairs(Path(outdir) / "muster-spitzen.png", [("env-toyorc-rock-spikes", "ENV-799"), ("env-toyorc-obsidian-shards", "ENV-800")], (-0.15, -1, 0.7), 130, (2000, 1400), (-24, -18), 1.3, 6.0)


CRYSTALS = [("env-toyorc-crystal-red-a", "ENV-805"), ("env-toyorc-crystal-red-b", "ENV-806"), ("env-toyorc-crystal-red-c", "ENV-807"), ("env-veg-ice-crystal-a", "ENV-808"), ("env-veg-ice-crystal-b", "ENV-809"), ("env-veg-ember-crystal", "ENV-810")]


def sheet_rest(outdir):
    """Lava junction in a channel run beside its kit neighbours, and the small crystals old beside new."""
    import robelior_rock_preview as PV
    pairs(Path(outdir) / "muster-rest-kristalle.png", CRYSTALS, (0, -1, 0.6), 84, (2400, 1000), (-29, -8), 0.9, 2.0)
    pairs(Path(outdir) / "muster-rest.png", [("env-toyorc-lava-tee", "ENV-804")] + CRYSTALS + [("env-dwarfkit-rock-postern", "ENV-813"), ("env-toypeak-brow-a", "ENV-811"), ("env-toypeak-brow-a", "ENV-812")], (0, -1, 0.8), 480, (2800, 1500), (-100, -72), 1.7, 8.0)
    new = {t[0]: build(t) for t in MODULES if t[0] in ("ENV-811", "ENV-812")}
    for nm, d, tgt, dist, size in (("muster-brow-reihe", (0, -1, 0.28), (0, 0, 20), 640, (2800, 900)), ("muster-brow-fuge", (-0.25, -1, 0.1), (71, 0, 15), 110, (1600, 1000)), ("muster-brow-schraeg", (-0.8, -1, 0.35), (95, 0, 15), 300, (2000, 1100)), ("muster-brow-seite", (1, -0.15, 0.1), (170, 0, 15), 110, (1400, 1000))):
        sc, co = PV.new_scene(*size)
        PV.ground(sc, 1600)
        for x, y, z, i in ((47, 0, 0, "ENV-811"), (95, 0, 0, "ENV-812"), (143, 0, 0, "ENV-811")):
            PV.place(sc, new[i], (x, y, z))
        if nm == "muster-brow-reihe":
            old_model(sc, "env-dwarfkit-rock-brow", (-95, 0, 0))
            label(sc, "ALT env-dwarfkit-rock-brow", (-95, -34, 0.1), 7)
            label(sc, "NEU ENV-811 + 812 + 811", (95, -34, 0.1), 7)
        PV.figure(sc, (4, -14, 0))
        PV.figure(sc, (71, -20, 0))
        PV.frame(co, Vector(tgt) * S, d, dist * S, 50)
        PV.render(sc, Path(outdir) / f"{nm}.png")
    sc, co = PV.new_scene(1400, 1300)
    PV.ground(sc, 900)
    PV.place(sc, build(next(t for t in MODULES if t[0] == "ENV-813")), (0, 0, 0))
    PV.figure(sc, (0, -7, 0))
    PV.frame(co, Vector((0, 0, 26)) * S, (0.3, -1, 0.15), 140 * S, 50)
    PV.render(sc, Path(outdir) / "muster-rest-tuer.png")
    kit = {i: RR.build_module(next(e for e in RR.MODULES if e[0] == i)) for i in ("ENV-610", "ENV-673", "ENV-674")}
    tee = build(next(t for t in MODULES if t[0] == "ENV-804"))
    for nm, d, dist in (("muster-rest-lava", (-0.35, -1, 0.75), 190), ("muster-rest-lava-nah", (0.6, -1, 0.5), 85)):
        sc, co = PV.new_scene(2000, 1300)
        PV.ground(sc, 900)
        for m, x, y, yaw in ((tee, 0, 0, 0), (kit["ENV-610"], 0, -32, 0), (kit["ENV-673"], 0, 32, 0), (kit["ENV-674"], 32, 0, 90)):
            PV.place(sc, m, (x, y, 0), yaw)
        if "nah" not in nm:
            old_model(sc, "env-toyorc-lava-tee", (-56, 0, 0))
            for x, y, t in ((-56, -22, "ALT"), (38, -22, "NEU ENV-804 (Mitte)")):
                label(sc, t, (x, y, 0.1), 3)
        PV.figure(sc, (-24, -14, 0))
        PV.frame(co, Vector((-10, 0, 2) if "nah" not in nm else (6, 0, 2)) * S, d, dist * S, 50)
        PV.render(sc, Path(outdir) / f"{nm}.png")


def sheet_needle(outdir):
    """The stack with the pointed top, with the kept forge crown, and the old spire; then the seat from close by."""
    import robelior_rock_preview as PV
    new = {t[0]: build(t) for t in MODULES if t[0] in ("ENV-801", "ENV-802", "ENV-803")}
    kit = RR.build_module(next(e for e in RR.MODULES if e[0] == "ENV-688"))
    for nm, d, tgt, dist, size in (("muster-nadel", (-0.25, -1, 0.22), (0, 0, 50), 350, (2400, 1700)), ("muster-nadel-sitz-32", (-0.5, -1, 0.35), (-28, 0, 33), 85, (1400, 1100)), ("muster-nadel-sitz-80", (-0.5, -1, 0.35), (28, 0, 82), 65, (1400, 1100)), ("muster-nadel-spitze", (-0.5, -1, 0.35), (-28, 0, 86), 85, (1400, 1100)),
                                   ("muster-nadel-hinten", (0.4, 1, 0.25), (0, 0, 50), 330, (2000, 1700))):
        sc, co = PV.new_scene(*size)
        PV.ground(sc, 900)
        for x, crown in ((-28, False), (28, True)):
            PV.place(sc, new["ENV-801"], (x, 0, 0))
            PV.place(sc, new["ENV-802"], (x, 0, SEAT_BASE))
            if crown:
                old_model(sc, "env-toyorc-spire-crown", (x, 0, SEAT_BASE + SEAT_SHAFT))
            else:
                PV.place(sc, new["ENV-803"], (x, 0, SEAT_BASE + SEAT_SHAFT))
        if nm == "muster-nadel":
            for z, k in ((0, "base"), (SEAT_BASE, "shaft"), (SEAT_BASE + SEAT_SHAFT, "crown")):
                old_model(sc, f"env-toyorc-spire-{k}", (84, 0, z))
            PV.place(sc, kit, (-84, 0, 0))
            for x, t in ((-84, "Kit ENV-688"), (-28, "NEU 801 + 802 + 803"), (28, "NEU 801 + 802 + alte Krone"), (84, "ALT")):
                label(sc, t, (x, -34, 0.1), 3.6)
        PV.figure(sc, (0, -20, 0))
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
        print(m.id, m.key, "size", [round(v, 2) for v in m.size], "tris", q["tris"], "fit", getattr(m, "fit_xy", "-"), "top gap", getattr(m, "top_gap", "-"), "lumps", getattr(m, "lumps", "-"), "flat", getattr(m, "flat_share", "-"), getattr(m, "flat_z", "-"),
              "seam", round(getattr(m, "seam_gap", 0.0), 3), "own gap", round(getattr(m, "own_gap", 0.0), 3), "hash", m.geom_hash)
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
        names = argv[argv.index("--sheet") + 1].split(",") if "--sheet" in argv else ["cliff", "small", "peaks", "needle", "rest"]
        for nm in names:
            {"cliff": sheets, "small": sheet_small, "peaks": sheet_peaks, "needle": sheet_needle, "rest": sheet_rest}[nm](argv[argv.index("--sheets") + 1])


if __name__ == "__main__":
    main()
