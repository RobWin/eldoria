"""Greenvale Crownkeep: enterable keep and corner tower plus their door leaves (builders + driver).

  blender --background --factory-startup --disable-autoexec --python tools/gen/greenvale_crownkeep_interior.py -- \
      [--only env-greenvale-crownkeep-keep-hollow,...] [--replace] [--no-previews]

Extends tools/gen/greenvale_crownkeep.py (imported read-only; its ids are not built or touched here). Unknown ids in
--only are refused and an existing .blend is only rebuilt with --replace. Floor plans: docs/CROWNKEEP-INTERIOR-PLAN.md.

This file works in STUDS (cell-local, +X right, +Y back, front -Y); the helpers convert to the metres gv_lib expects.
Walls are closed rings on a (column, level) grid, so doors and loopholes are real holes in one welded mesh.
"""
import json
import math
import random
import sys

sys.dont_write_bytecode = True
from pathlib import Path  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import common as C  # noqa: E402
import gv_lib  # noqa: E402
from greenvale_crownkeep import PREFIX, PROVENANCE as KIT_PROVENANCE, banner_pole, crenels, mats_for, place, ring, wall_run  # noqa: E402
from gv_lib import Build, MOD, REPO, bx  # noqa: E402

GENERATOR = "tools/gen/greenvale_crownkeep_interior.py"
MODULE_CAP = 3000
S = 0.28                                     # metres per stud
GRID = 16.0 / 3                              # floor subdivision; a third of the 16-stud texture period, so planks run on across the cuts
FLOOR0 = 0.5                                 # ground floor surface


# ---------------------------------------------------------------- shell / helpers (studs in, metres out)
def new(part, name, n_modules, cap=MODULE_CAP):
    return Build(PREFIX + part, name, max_tris=cap * n_modules, xy_tol=100.0,
                 props={"eldoria_poi": "Crownkeep", "eldoria_part": part, "eldoria_ground_embed": 0.15,
                        "eldoria_origin_note": "ROOT = forward-most lower corner of the module grid footprint (door leaves: hinge); "
                                               "eldoria_xy_tol waives the centre rule for modular landmark pieces"})


def m3(p):
    return tuple(v * S for v in p)


def B(a, name, x, y, z, mat, rot=(0, 0, 0)):
    """Axis-aligned box from (lo, hi) ranges in studs."""
    return bx(a, name, m3((x[1] - x[0], y[1] - y[0], z[1] - z[0])), mat,
              loc=m3(((x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2)), rot=rot)


def by_normal(o, mats, pick):
    """Give every face of o the material mats[pick(normal)]."""
    o.data.materials.clear()
    for m in mats:
        o.data.materials.append(m)
    for p in o.data.polygons:
        p.material_index = pick(p.normal)
    return o


def up_down(n):
    return 0 if n.z > 0.9 else 1 if n.z < -0.9 else 2


def plate(a, name, outline, z0, z1, mats):
    """Horizontal slab with an (x, y) outline; mats = (top, bottom, sides). Large slabs are split on a grid so that the
    baked vertex-colour occlusion has enough vertices (no dark wedges across the floor)."""
    bm = C.bm_slab([m3(p) for p in outline], (z1 - z0) * S, "Z")
    bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, (z0 + z1) / 2 * S))
    for axis in (0, 1):
        lo, hi = min(p[axis] for p in outline), max(p[axis] for p in outline)
        no = Vector((1 - axis, axis, 0))
        for k in range(math.floor(lo / GRID) + 1, math.ceil(hi / GRID)) if hi - lo > 1.5 * GRID else ():
            if min(k * GRID - lo, hi - k * GRID) > 0.4:
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-4, plane_co=no * k * GRID * S, plane_no=no)
    return by_normal(C.emit(a, name, bm, mats[0]), mats, up_down)


def rect(x, y):
    return [(x[0], y[0]), (x[1], y[0]), (x[1], y[1]), (x[0], y[1])]


def col_box(b, name, x, y, z, module):
    b.col_box(name, m3((x[1] - x[0], y[1] - y[0], z[1] - z[0])), m3(((x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2)), module)


def col_hull(b, name, pts, module):
    b.col_hull(name, [m3(p) for p in pts], module)


def col_prism(b, name, poly, z0, z1, module):
    col_hull(b, name, [(x, y, z) for x, y in poly for z in (z0, z1)], module)


def ring_grid(a, name, cols, tags, levels, is_open, mats):
    """Closed wall ring. cols[i](z) -> (outer xy, inner xy); cell i lies between cols i and i+1 and carries tags[i].
    is_open(tag, z0, z1) leaves a hole. mats = (outside, inside, reveals)."""
    bm = bmesh.new()
    n, nz = len(cols), len(levels)
    vo = [[bm.verts.new(m3((*c(z)[0], z))) for z in levels] for c in cols]
    vi = [[bm.verts.new(m3((*c(z)[1], z))) for z in levels] for c in cols]

    def solid(i, k):
        if not 0 <= k < nz - 1 or tags[i % n] == "void":
            return False
        return not is_open(tags[i % n], levels[k], levels[k + 1])

    def face(vs, m):
        bm.faces.new(vs).material_index = m
    for i in range(n):
        j = (i + 1) % n
        for k in range(nz - 1):
            if not solid(i, k):
                continue
            face((vo[i][k], vo[j][k], vo[j][k + 1], vo[i][k + 1]), 0)
            face((vi[j][k], vi[i][k], vi[i][k + 1], vi[j][k + 1]), 1)
            if not solid(i - 1, k):
                face((vo[i][k], vo[i][k + 1], vi[i][k + 1], vi[i][k]), 2)
            if not solid(i + 1, k):
                face((vo[j][k], vi[j][k], vi[j][k + 1], vo[j][k + 1]), 2)
            if not solid(i, k - 1):
                face((vo[i][k], vi[i][k], vi[j][k], vo[j][k]), 2)
            if not solid(i, k + 1):
                face((vo[i][k + 1], vo[j][k + 1], vi[j][k + 1], vi[i][k + 1]), 2)
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    return C.emit(a, name, bm, list(mats))


def hole_test(tag, z0, z1):
    return tag is not None and tag["z"][0] < z1 - 1e-6 and tag["z"][1] > z0 + 1e-6


def ring_collision(b, name, cols, tags, breaks, module):
    """One convex hull per wall cell and height band; loopholes and windows stay closed, only doors are left open."""
    n = len(cols)
    keep = [i for i in range(n) if tags[i] is None or tags[i - 1] is None or tags[i].get("door") or tags[i - 1].get("door")]
    # drop the columns that only bound a window: a window is solid for collision
    keep = [i for i in keep if not (tags[i] and not tags[i].get("door")) and not (tags[i - 1] and not tags[i - 1].get("door"))]
    for q, i in enumerate(keep):
        j = keep[(q + 1) % len(keep)]
        door = tags[i] if tags[i] and tags[i].get("door") else None
        for z0, z1 in zip(breaks, breaks[1:]):
            spans = [(z0, z1)]
            if door:
                spans = [(z0, min(z1, door["z"][0])), (max(z0, door["z"][1]), z1)]
            for s0, s1 in spans:
                if s1 - s0 > 1e-3:
                    col_hull(b, f"wall {name} {q} z{s0:g}", [(*p, z) for z in (s0, s1) for c in (cols[i], cols[j]) for p in c(z)], module)


def lerp_profile(prof):
    def f(z):
        for (z0, v0), (z1, v1) in zip(prof, prof[1:]):
            if z <= z1 + 1e-9:
                return v0 + (v1 - v0) * (z - z0) / (z1 - z0)
        return prof[-1][1]
    return f


def rail(a, b, name, p0, p1, z, mats, module, h=3.0, first=0):
    """Oak guard rail between two floor points: posts, two rails, one thin hull proxy. first=1 leaves the start post to the neighbour."""
    oak, oakd = mats
    p0, p1 = Vector((*p0, z)), Vector((*p1, z))
    d = p1 - p0
    ang = math.degrees(math.atan2(d.y, d.x))
    n = max(1, round(d.length / 5))
    for i in range(first, n + 1):
        p = p0 + d * (i / n)
        bx(a, f"{name} post {i}", m3((0.45, 0.45, h + 0.1)), oakd, loc=m3((p.x, p.y, z + h / 2 - 0.05)), rot=(0, 0, ang))
    mid = (p0 + p1) / 2
    for k, (hz, w) in enumerate(((h - 0.15, 0.36), (h * 0.5, 0.26))):
        bx(a, f"{name} bar {k}", m3((d.length, w, 0.3)), oak, loc=m3((mid.x, mid.y, z + hz)), rot=(0, 0, ang))
    u = d.normalized() * 0.2
    s = Vector((-u.y, u.x, 0))
    col_prism(b, name, [((q + e * u + f * s).x, (q + e * u + f * s).y) for q, e in ((p0, -1), (p1, 1)) for f in (-1, 1)], z, z + h, module)


# ================================================================== keep
KC = 24.0                                    # keep centre
KI = 15.0                                    # half width of the rooms (9 .. 39)
KH = lerp_profile([(0, 23.57), (7.14, 19.64), (39.29, 18.57), (41.0, 20.18), (43.0, 20.18)])   # outer half width of the uploaded shaft
KF = (0.5, 14.0, 28.0, 42.0)
DX = 19.36                                   # keep door centre
# flights: name, x range, y start, direction, base z, top z
KEEP_FLIGHTS = (("flight 1", (9.0, 16.0), 13.0, 1, 0.5, 14.0), ("flight 2", (32.0, 39.0), 35.0, -1, 14.0, 28.0), ("flight 3", (14.0, 21.0), 13.0, 1, 28.0, 42.0))
N_STEP, TREAD = 14, 1.5
SLIT = 1.2


def keep_ring(openings):
    """Columns (counter-clockwise from the south-west corner) and cell tags for a square ring.
    openings: dicts with side 0=S 1=E 2=N 3=W, u = centre coordinate along the side, w = width, z = (lo, hi)."""
    cols, tags = [], []

    def at(side, u):
        r = u - KC
        def f(z):
            h = KH(z)
            o, i = ((r, -h), (h, r), (r, h), (-h, r))[side], ((r, -KI), (KI, r), (r, KI), (-KI, r))[side]
            return (KC + o[0], KC + o[1]), (KC + i[0], KC + i[1])
        return f

    def corner(side):
        sx, sy = ((-1, -1), (1, -1), (1, 1), (-1, 1))[side]
        return lambda z: ((KC + sx * KH(z), KC + sy * KH(z)), (KC + sx * KI, KC + sy * KI))
    for side in range(4):
        cols.append(corner(side))
        tags.append(None)
        sign = 1 if side < 2 else -1
        for o in sorted((o for o in openings if o["side"] == side), key=lambda o: sign * o["u"]):
            cols += [at(side, o["u"] - sign * o["w"] / 2), at(side, o["u"] + sign * o["w"] / 2)]
            tags += [o, None]
    return cols, tags


def face_pt(side, u, off, z):
    """Point `off` studs in front of the keep's outer face."""
    h = KH(z) + off
    r = u - KC
    x, y = ((r, -h), (h, r), (r, h), (-h, r))[side]
    return KC + x, KC + y, z


def flight(a, b, spec, mats, module):
    name, (x0, x1), y0, d, z0, z1 = spec
    r = (z1 - z0) / N_STEP
    ye = y0 + d * TREAD * N_STEP
    pts = [(y0, z0 - 0.1)]
    for k in range(1, N_STEP + 1):
        pts += [(y0 + d * TREAD * (k - 1), z0 + r * k), (y0 + d * TREAD * k, z0 + r * k)]
    drop = 1.7                               # underside parallel to the slope
    pts += [(ye, z1 - drop), (y0 + d * (drop - 0.1) * TREAD / r, z0 - 0.1)]
    wall = 0.2                               # flights beside a wall run a little into it
    vx0, vx1 = x0 - wall * (x0 == 9.0), x1 + wall * (x1 == 39.0)
    o = C.slab(a, name, [m3(p) for p in pts], (vx1 - vx0) * S, mats[0], loc=((vx0 + vx1) / 2 * S, 0, 0), axis="X")
    by_normal(o, mats, up_down)
    for k in range(1, N_STEP + 1):
        ya, yb = sorted((y0 + d * TREAD * (k - 1), y0 + d * TREAD * k))
        top = z0 + r * k
        col_box(b, f"{name} step {k:02d}", (x0, x1), (ya, yb), (max(z0 - 0.1, top - 2.0), top), module)


def slit_trim(a, side, o, dk, tag):
    """Sill and head stones of a keep window."""
    for nm, z, h in (("sill", o["z"][0] - 0.24, 0.6), ("head", o["z"][1] + 0.24, 0.6)):
        x, y, _ = face_pt(side, o["u"], 0.0, z)
        size = (o["w"] + 1.0, 0.7, h)
        bx(a, f"{tag} {nm}", m3(size if side % 2 == 0 else (size[1], size[0], h)), dk, loc=m3((x, y, z)))


def grille(a, side, o, iron, tag, inset=1.2):
    """Iron bars in the wider windows (they are closed for collision as well)."""
    u0, u1, (z0, z1) = o["u"] - o["w"] / 2, o["u"] + o["w"] / 2, o["z"]
    nv, nh = max(2, round(o["w"] / 1.2)), max(2, round((z1 - z0) / 2.4))
    for k in range(1, nv):
        x, y, _ = face_pt(side, u0 + (u1 - u0) * k / nv, -inset, (z0 + z1) / 2)
        bx(a, f"{tag} bar {k}", m3((0.2, 0.2, z1 - z0 + 0.1)), iron, loc=m3((x, y, (z0 + z1) / 2)))
    for k in range(1, nh):
        z = z0 + (z1 - z0) * k / nh
        x, y, _ = face_pt(side, o["u"], -inset, (z0 + z1) / 2)
        L = o["w"] + 0.1
        bx(a, f"{tag} rail {k}", m3((L, 0.14, 0.14) if side % 2 == 0 else (0.14, L, 0.14)), iron, loc=m3((x, y, z)))


def keep_dressing(a, rng, openings, z0, z1, dk, tag, count):
    """Proud dark blocks on the outer faces, kept off every opening and the forebuilding."""
    k = 0
    while k < count:
        side, u, z = rng.randrange(4), rng.uniform(8.5, 39.5), rng.uniform(z0 + 1.0, z1 - 1.0)
        w, h = rng.uniform(1.8, 3.5), rng.uniform(0.9, 1.6)
        if any(o["side"] == side and abs(o["u"] - u) < (o["w"] + w) / 2 + 0.8 and o["z"][0] - 1.6 < z + h / 2 and o["z"][1] + 1.6 > z - h / 2 for o in openings):
            continue
        if side == 0 and 10 < u < 28.7 and z < 23.5:
            continue
        x, y, _ = face_pt(side, u, 0.0, z)
        bx(a, f"{tag} mottle {k}", m3((w, 0.25, h) if side % 2 == 0 else (0.25, w, h)), dk, loc=m3((x, y, z)))
        k += 1


def build_keep_hollow():
    part = "keep-hollow"
    b = new(part, "Greenvale Crownkeep Keep Hollow", 4)
    a = b.a
    rng = random.Random(7301)
    st, dk, moss, roof, cloth, iron, pl, oak, oakd = mats_for("stone", "stone_dark", "moss", "roof_red", "barn_red", "iron", "plaster", "oak", "oak_dark")
    road = gv_lib.X("road", "#B89A62", 0.95)      # packed earth; stone cells would turn mossy indoors (gv_trim moss switch)
    cm = KC * S
    timber = (oak, oakd)
    floor_mats = (oak, oakd, oakd)

    # ------------------------------------------------ storey 0: store
    mod = "storey-0"
    mk = b.new_parts()
    op0 = [{"side": 0, "u": DX, "w": 9.6, "z": (0.0, 12.9), "door": True}, {"side": 0, "u": 32.0, "w": SLIT, "z": (6.6, 10.6)}] + \
          [{"side": s, "u": u, "w": SLIT, "z": (6.6, 10.6)} for s, u in ((1, 16.0), (1, 32.0), (2, 20.0), (2, 31.0), (3, 11.0), (3, 36.5))]
    cols, tags = keep_ring(op0)
    # the lowest band is 6.6 high on purpose: gv_trim switches low stone faces (centre below 3.2 studs) to moss, also indoors
    ring_grid(a, "wall 0", cols, tags, [0, 6.6, 7.14, 10.6, 12.9, 14.0], hole_test, (st, st, dk))
    ring_collision(b, "0", cols, tags, [0, 7.14, 14.0], mod)
    for k, o in enumerate(op0[1:]):
        slit_trim(a, o["side"], o, dk, f"slit0 {k}")
    plate(a, "floor 0", rect((8.6, 39.4), (8.6, 39.4)), 0, FLOOR0, (road, road, road))
    B(a, "threshold", (DX - 4.75, DX + 4.75), (0.6, 8.6), (0, FLOOR0 - 0.02), oakd)
    col_box(b, "floor", (8.0, 40.0), (8.6, 40.0), (0, FLOOR0), mod)
    col_box(b, "floor threshold", (DX - 4.8, DX + 4.8), (0.6, 8.6), (0, FLOOR0), mod)
    B(a, "door step", (DX - 5.5, DX + 5.5), (-1.7, 0.6), (0, 0.28), dk)
    # forebuilding, split around the passage (x 11.86..26.86, y 0.79..6.5 as uploaded)
    fx0, fx1, fy0, fy1, fh, dh = 11.86, 26.86, 0.79, 6.5, 18.57, 4.6
    for nm, x, z in (("fore jamb w", (fx0, DX - dh), (0, 12.7)), ("fore jamb e", (DX + dh, fx1), (0, 12.7)), ("fore front", (fx0, fx1), (12.7, fh - 0.5))):
        B(a, nm, x, (fy0, fy1), z, pl)
        col_box(b, f"wall {nm}", x, (fy0, fy1), z, mod)
    C.slab(a, "forebuilding roof", [m3(p) for p in ((fy0 - 0.54, fh - 0.36), (fy1 + 0.71, fh + 3.21), (fy1 + 0.71, fh + 2.5), (fy0 - 0.54, fh - 1.07))],
           (fx1 - fx0 + 1.8) * S, roof, loc=(DX * S, 0, 0), axis="X")
    C.arch(a, "door arch", 9.0 * S, 12.5 * S, 0.9 * S, 1.0 * S, dk, loc=m3((DX, 0.7, 0.0)), segments=10)
    flight(a, b, KEEP_FLIGHTS[0], floor_mats, mod)
    B(a, "pillar", (23.0, 25.0), (25.0, 27.0), (FLOOR0 - 0.1, 12.2), dk)
    B(a, "pillar foot", (22.6, 25.4), (24.6, 27.4), (FLOOR0 - 0.1, 1.5), oakd)
    B(a, "pillar head", (22.6, 25.4), (24.6, 27.4), (11.4, 12.25), oakd)
    col_box(b, "pillar", (22.6, 25.4), (24.6, 27.4), (FLOOR0, 12.2), mod)
    for k, y in enumerate((12.5, 19.0, 26.0, 33.0)):
        B(a, f"beam {k}", (16.4, 39.3), (y - 0.5, y + 0.5), (12.15, 13.05), oakd)
    for k in range(7):                       # moss at the foot, off the door
        side, u = (k * 3 + 1) % 4, rng.uniform(6, 42)
        if side == 0 and 9 < u < 30:
            u = 37.0
        x, y, _ = face_pt(side, u, -2.0, 0.0)
        C.foliage(a, f"moss {k}", rng.uniform(0.45, 0.8), moss, loc=(x * S, y * S, 0.28), seed=7330 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    keep_dressing(a, rng, op0, 7.5, 14.0, dk, "s0", 7)
    b.module(mod, b.parts_since(mk), (0, 0, 0), (3, 3, 1), "structure", "store: battered plinth, forebuilding with the door passage, floor at 0.5, flight 1")

    # ------------------------------------------------ storey 1: great hall
    mod = "storey-1"
    mk = b.new_parts()
    op1 = [{"side": s, "u": u, "w": SLIT, "z": (18.0, 23.0)} for s, u in ((0, 32.0), (0, 36.5), (1, 12.0), (1, 37.0), (2, 20.0), (2, 34.5), (3, 12.5), (3, 26.0), (3, 36.5))]
    cols, tags = keep_ring(op1)
    ring_grid(a, "wall 1", cols, tags, [14.0, 18.0, 23.0, 28.0], hole_test, (st, pl, dk))
    ring_collision(b, "1", cols, tags, [14.0, 28.0], mod)
    for k, o in enumerate(op1):
        slit_trim(a, o["side"], o, dk, f"slit1 {k}")
    plate(a, "floor 1", [(8.5, 8.5), (39.5, 8.5), (39.5, 39.5), (8.5, 39.5), (8.5, 34), (16, 34), (16, 17.5), (8.5, 17.5)], 13.0, 14.0, floor_mats)
    for nm, x, y in (("floor 1 a", (16.0, 39.5), (8.5, 39.5)), ("floor 1 b", (8.5, 16.0), (8.5, 17.5)), ("floor 1 c", (8.5, 16.0), (34.0, 39.5))):
        col_box(b, nm, x, y, (13.0, 14.0), mod)
    rail(a, b, "rail 1 a", (16.3, 17.2), (16.3, 33.7), 14.0, timber, mod, first=1)
    rail(a, b, "rail 1 b", (9.3, 17.2), (16.3, 17.2), 14.0, timber, mod)
    flight(a, b, KEEP_FLIGHTS[1], floor_mats, mod)
    for k, y in enumerate((12.0, 18.5, 25.0, 31.5, 37.0)):
        B(a, f"beam {k}", (8.7, 31.6), (y - 0.5, y + 0.5), (26.15, 27.05), oakd)
    keep_dressing(a, rng, op1, 14.0, 28.0, dk, "s1", 10)
    b.module(mod, b.parts_since(mk), (0, 0, 0), (3, 3, 1), "structure", "great hall: floor at 14, plastered, stair hole of flight 1, flight 2")

    # ------------------------------------------------ storey 2: lord's chamber
    mod = "storey-2"
    mk = b.new_parts()
    great = {"side": 1, "u": 20.4, "w": 5.0, "z": (30.5, 39.29)}
    bay = {"side": 0, "u": 24.0, "w": 3.0, "z": (32.0, 36.5)}
    op2 = [great, bay] + [{"side": s, "u": u, "w": SLIT, "z": (32.0, 36.5)} for s, u in ((0, 34.0), (1, 34.0), (2, 13.0), (2, 31.5), (3, 16.0), (3, 30.0))]
    cols, tags = keep_ring(op2)
    ring_grid(a, "wall 2", cols, tags, [28.0, 30.5, 32.0, 36.5, 39.29, 41.0], hole_test, (st, pl, dk))
    ring_collision(b, "2", cols, tags, [28.0, 39.29, 41.0], mod)
    for k, o in enumerate(op2[1:]):
        slit_trim(a, o["side"], o, dk, f"slit2 {k}")
    C.arch(a, "great window", 4.88 * S, 8.73 * S, 0.8 * S, 0.9 * S, dk, loc=m3((KC + KH(35.0) + 0.1, 20.4, 30.5)), rot=(0, 0, 90), segments=8)
    B(a, "great window sill", (KC + KH(30.5) - 0.6, KC + KH(30.5) + 0.7), (16.8, 24.0), (29.9, 30.55), dk)
    grille(a, 1, great, iron, "great grille")
    grille(a, 0, bay, iron, "bay grille")
    plate(a, "floor 2", [(8.5, 8.5), (39.5, 8.5), (39.5, 14), (32, 14), (32, 29), (39.5, 29), (39.5, 39.5), (8.5, 39.5)], 27.0, 28.0, floor_mats)
    for nm, x, y in (("floor 2 a", (8.5, 32.0), (8.5, 39.5)), ("floor 2 b", (32.0, 39.5), (8.5, 14.0)), ("floor 2 c", (32.0, 39.5), (29.0, 39.5))):
        col_box(b, nm, x, y, (27.0, 28.0), mod)
    rail(a, b, "rail 2 a", (31.7, 14.3), (31.7, 29.3), 28.0, timber, mod)
    rail(a, b, "rail 2 b", (31.7, 29.3), (38.7, 29.3), 28.0, timber, mod, first=1)
    flight(a, b, KEEP_FLIGHTS[2], floor_mats, mod)
    for k, y in enumerate((12.0, 18.5, 25.0, 31.5, 37.0)):
        B(a, f"beam {k}", (21.4, 39.3), (y - 0.5, y + 0.5), (40.15, 41.05), oakd)
    keep_dressing(a, rng, op2, 28.0, 39.0, dk, "s2", 8)
    b.module(mod, b.parts_since(mk), (0, 0, 0), (3, 3, 1), "structure", "lord's chamber: floor at 28, great window (iron grille), stair hole of flight 2, flight 3")

    # ------------------------------------------------ roof
    mod = "roof"
    mk = b.new_parts()
    e0, e1 = KC - 20.18, KC + 20.18
    deck_mats = (oakd, oakd, st)
    for nm, x, y in (("deck w", (e0, 14.0), (e0, e1)), ("deck e", (21.0, e1), (e0, e1)), ("deck s", (14.0, 21.0), (e0, 19.0)), ("deck n", (14.0, 21.0), (34.0, e1))):
        plate(a, nm, rect(x, y), 41.0, 42.0, deck_mats)
        col_box(b, f"floor {nm}", x, y, (41.0, 42.0), mod)
    h = 5.4
    pts = [(cm - h, cm - h), (cm + h, cm - h), (cm + h, cm + h), (cm - h, cm + h)]
    zd, low = 42.0 * S, 2.6 * S
    for i in range(4):
        crenels(a, (*pts[i], zd), (*pts[(i + 1) % 4], zd), zd, st, rng, thick=0.55, pitch=2.1, h=1.0, low=low, damage=0.3, tag=f"deck{i}")
    pi, po = 19.29 - 0.98, 19.29 + 0.98
    for nm, x, y in (("s", (KC - po, KC + po), (KC - po, KC - pi)), ("n", (KC - po, KC + po), (KC + pi, KC + po)),
                     ("w", (KC - po, KC - pi), (KC - pi, KC + pi)), ("e", (KC + pi, KC + po), (KC - pi, KC + pi))):
        col_box(b, f"parapet {nm}", x, y, (42.0, 44.6), mod)
    tops = {(-1, -1): 14.0, (1, -1): 13.6, (-1, 1): 14.1, (1, 1): 14.7}      # metres, as uploaded
    for (sx, sy), top in tops.items():
        x, y, zb = cm + sx * 4.4, cm + sy * 4.4, 41.5 * S
        bx(a, f"turret {sx}{sy}", (2.7, 2.7, top - zb), st, loc=(x, y, (top + zb) / 2), bevel=0.03)
        bx(a, f"turret collar {sx}{sy}", (3.0, 3.0, 0.3), dk, loc=(x, y, top - 0.13))
        b.col_box(f"turret {sx}{sy}", (2.7, 2.7, top - zd), (x, y, (top + zd) / 2), mod)
        if (sx, sy) == (1, 1):
            C.roof(a, "turret roof", 3.0, 3.0, 2.4, roof, loc=(x, y, top), kind="hip", overhang=0.25)
            C.cylinder(a, "turret finial", 0.07, 0.6, iron, loc=(x, y, top + 2.6), sides=6, bevel=0)
        else:
            for k in range(8):
                if rng.random() < 0.2:
                    continue
                t = k * 45 + 22
                bx(a, f"tmerlon {sx}{sy}{k}", (0.55, 0.45, 0.75), st, loc=(x + 1.26 * math.cos(math.radians(t)), y + 1.26 * math.sin(math.radians(t)), top + 0.345), rot=(0, 0, t))
    banner_pole(a, cm - 4.4, cm - 4.4, 14.0, 2.8, cloth, iron)
    # hollow stair-head: x 13..28, y 18..38, door to the north (x 20.3..26.7, so that the open leaf lies along the east wall)
    hx0, hx1, hy0, hy1, ht = 13.0, 28.0, 18.0, 38.0, 51.0
    d0, d1 = 20.3, 26.7
    walls = (("w", (hx0, hx0 + 1), (hy0, hy1), (42, ht)), ("e", (hx1 - 1, hx1), (hy0, hy1), (42, ht)), ("s", (hx0 + 1, hx1 - 1), (hy0, hy0 + 1), (42, ht)),
             ("n1", (hx0 + 1, d0), (hy1 - 1, hy1), (42, ht)), ("n2", (d1, hx1 - 1), (hy1 - 1, hy1), (42, ht)), ("n3", (d0, d1), (hy1 - 1, hy1), (50.2, ht)))
    for nm, x, y, z in walls:
        B(a, f"stairhead {nm}", x, y, z, pl)
        col_box(b, f"wall stairhead {nm}", x, y, z, mod)
    for nm, x, z in (("l", (d0 - 0.7, d0 + 0.2), (42.0, 50.1)), ("r", (d1 - 0.2, d1 + 0.7), (42.0, 50.1)), ("t", (d0 - 0.7, d1 + 0.7), (50.1, 50.65))):
        B(a, f"stairhead frame {nm}", x, (hy1 - 0.35, hy1 + 0.25), z, oakd)
    B(a, "stairhead ceiling", (hx0 + 0.5, hx1 - 0.5), (hy0 + 0.5, hy1 - 0.5), (ht - 0.05, ht + 0.35), oakd)
    ym, span, rh = (hy0 + hy1) / 2, hy1 - hy0, 5.77
    C.roof(a, "stairhead roof", (hx1 - hx0) * S, span * S, rh * S, roof, loc=m3(((hx0 + hx1) / 2, ym, ht)), overhang=0.15, courses=3)
    for nm, x in (("w", hx0 + 0.5), ("e", hx1 - 0.5)):
        C.slab(a, f"stairhead gable {nm}", [m3(p) for p in ((hy0 + 0.4, ht - 0.02), (hy1 - 0.4, ht - 0.02), (ym, ht + rh - 0.35))], 0.9 * S, pl, loc=(x * S, 0, 0), axis="X")
    col_hull(b, "stairhead roof", [(x, y, z) for x in (hx0 - 1, hx1 + 1) for y, z in ((hy0 - 1, ht - 0.2), (hy1 + 1, ht - 0.2), (ym, ht + rh))], mod)
    rail(a, b, "rail 3", (21.35, 19.2), (21.35, 33.7), 42.0, timber, mod)
    B(a, "chimney", (27.9, 30.7), (31.9, 34.7), (41.5, 53.9), st)
    B(a, "chimney cap", (27.6, 31.0), (31.6, 35.0), (53.2, 53.95), dk)
    col_box(b, "chimney", (27.9, 30.7), (31.9, 34.7), (42.0, 53.9), mod)
    b.module(mod, b.parts_since(mk), (0, 0, 0), (3, 3, 2), "structure", "walkable deck at 42 with parapet, four turrets, hollow stair-head with a door to the north")
    return b, {"description": "Crownkeep keep, enterable: store, great hall and lord's chamber on three storeys, three flights and a walkable roof.",
               "max_triangles": MODULE_CAP * 4, "generator": f"{GENERATOR} (build_keep_hollow)",
               "pivot": "ROOT = 3x3 cell block corner; every MOD pivot = cell min corner (place all four at ROOT); front (door) faces -Y",
               "notes": "Same footprint, plinth, turrets and forebuilding as env-greenvale-crownkeep-keep. Loopholes and windows are real holes but closed for collision. "
                        "Door leaves are separate ids (see interior.storeys[].doors). Furniture is not modelled (see propSlots, lootSpots)."}, keep_interior()


def item(kind, x, y, yaw, size, **kw):
    return {"kind": kind, "x": x, "y": y, "yaw": yaw, "size": list(size), **kw}


def keep_interior():
    def walls(z0, z1, door=None):
        seg = [("wall e", (39, 9), (39, 39)), ("wall n", (39, 39), (9, 39)), ("wall w", (9, 39), (9, 9))]
        seg = [("wall s", (9, 9), (39, 9))] + seg if not door else [("wall s1", (9, 9), (DX - 4.8, 9)), ("wall s2", (DX + 4.8, 9), (39, 9))] + seg
        return [{"name": n, "p0": list(p), "p1": list(q), "thickness": 4, "z0": z0, "z1": z1} for n, p, q in seg]
    room = {"x0": 9, "y0": 9, "x1": 39, "y1": 39}
    fl = [{"name": n, "x0": x[0], "x1": x[1], "yStart": y, "yEnd": y + d * TREAD * N_STEP, "z0": z0, "z1": z1, "steps": N_STEP, "rise": round((z1 - z0) / N_STEP, 3), "tread": TREAD} for n, x, y, d, z0, z1 in KEEP_FLIGHTS]
    return [
        {"name": "store", "module": "storey-0", "floorZ": 0.5, "clearHeight": 12.5, "floorRect": room, "walls": walls(0.5, 13, True), "floorHoles": [], "stairsUp": fl[0],
         "doors": [{"name": "keep door", "asset": PREFIX + "door-keep", "hinge": [23.91, 1.75, 0.55], "yawClosed": 0, "yawOpen": 270, "center": [DX, 1.5], "clearWidth": 9, "clearHeight": 12}],
         "propSlots": [item("barrel", 36.8, 36.8, 0, (3, 3, 3.6)), item("barrel", 33.0, 37.2, 0, (3, 3, 3.6)), item("barrel", 37.2, 33.0, 0, (3, 3, 3.6)), item("crate", 36.5, 11.5, 0, (3.5, 3.5, 3.5)),
                       item("crate", 37.0, 16.0, 0, (3, 3, 3)), item("rack", 10.4, 29.5, 90, (6, 2, 5), note="under flight 1")],
         "lootSpots": [item("chest", 21.0, 37.6, 0, (3.6, 2.2, 2.2), z=0.5, tier="common"), item("chest", 27.5, 37.6, 0, (3.6, 2.2, 2.2), z=0.5, tier="common"), item("crate", 32.0, 11.0, 180, (3, 3, 3), z=0.5, tier="common")]},
        {"name": "great hall", "module": "storey-1", "floorZ": 14, "clearHeight": 13, "floorRect": room, "walls": walls(14, 27), "floorHoles": [{"x0": 9, "x1": 16, "y0": 17.5, "y1": 34}], "stairsUp": fl[1], "doors": [],
         "propSlots": [item("table", 24.0, 20.0, 90, (9, 4, 3)), item("table", 24.0, 29.0, 90, (7, 4, 3)), item("hearth", 27.5, 37.5, 0, (6, 3, 7), note="below the chimney (x 29.3) with a slight offset"),
                       item("shelf", 22.0, 10.0, 180, (6, 2, 7)), item("bench", 20.2, 20.0, 90, (8, 1.6, 1.8))],
         "lootSpots": [item("chest", 36.8, 11.0, 270, (3.6, 2.2, 2.2), z=14, tier="uncommon", note="below the head of flight 2"), item("cupboard", 29.0, 10.2, 180, (4, 2, 6), z=14, tier="uncommon")]},
        {"name": "lord's chamber", "module": "storey-2", "floorZ": 28, "clearHeight": 13, "floorRect": room, "walls": walls(28, 41), "floorHoles": [{"x0": 32, "x1": 39, "y0": 14, "y1": 29}], "stairsUp": fl[2], "doors": [],
         "propSlots": [item("bed", 26.0, 34.8, 0, (6, 8, 4)), item("wardrobe", 33.0, 37.6, 0, (5, 2.4, 8)), item("table", 26.5, 22.0, 90, (6, 4, 3)), item("shelf", 26.0, 10.0, 180, (6, 2, 7))],
         "lootSpots": [item("chest", 37.4, 32.0, 270, (4, 2.4, 2.4), z=28, tier="best"), item("drawers", 10.2, 24.0, 90, (4, 2, 4), z=28, tier="uncommon")]},
        {"name": "roof", "module": "roof", "floorZ": 42, "clearHeight": None, "floorRect": {"x0": 5.7, "y0": 5.7, "x1": 42.3, "y1": 42.3}, "walls": [], "floorHoles": [{"x0": 14, "x1": 21, "y0": 19, "y1": 34}],
         "note": "Stair-head room x 14..27, y 19..37, 8.95 high; four solid turrets (9.6 x 9.6) at the corners.",
         "doors": [{"name": "stair-head door", "asset": PREFIX + "door-tower-upper", "hinge": [26.65, 37.35, 42.05], "yawClosed": 180, "yawOpen": 270, "center": [23.5, 37.55], "clearWidth": 6, "clearHeight": 8}],
         "propSlots": [item("crate", 25.3, 29.0, 270, (3, 3, 3))], "lootSpots": [item("chest", 24.8, 20.3, 180, (3.6, 2.2, 2.2), z=42, tier="uncommon", note="inside the stair-head")]},
    ]


# ================================================================== corner tower
TC, TI = 16.0, 11.0                          # centre, inner radius (to the polygon corners)
TO = lerp_profile([(0, 15.3), (7.1, 14.3), (28.5, 14.0), (30.5, 15.0), (34.0, 15.0)])       # outer radius (corners)
TF = (0.5, 12.5, 25.0)
TOP = 33.6                                   # wall top / roof start
DOORS = (-40.0, 45.0, 130.0)
HA = 18.0                                    # half angle of the flat door facets
WALLR = 11.4                                 # floor slabs reach this far into the wall
POLY = [-22.0, 2.5, 27.0, 63.0, 87.5, 112.0, 148.0] + [148.0 + 154.0 / 6 * i for i in range(1, 7)]   # corner angles; the last one is 302 = -58
FLIGHTS_T = (("flight 1", 151.0, 0.5, 12.5), ("flight 2", 306.0, 12.5, 25.0))
N_T, DEG = 13, 10.0                          # steps per flight, degrees per step
STEP_R = (6.0, 11.2)


def pol(r, t, z=None):
    x, y = TC + r * math.cos(math.radians(t)), TC + r * math.sin(math.radians(t))
    return (x, y) if z is None else (x, y, z)


def facet(i):
    t0, t1 = POLY[i - 1], POLY[i]
    if t0 > t1:
        t0 -= 360.0
    return t0, t1


def facet_index(t):
    """Index i of the facet (POLY[i-1], POLY[i]) that holds angle t."""
    for i in range(len(POLY)):
        t0, t1 = facet(i)
        if any(t0 < t + d < t1 for d in (-720, -360, 0, 360)):
            return i
    raise ValueError(t)


def rad(t, r, s):
    """Point at distance r along direction t and s along its counter-clockwise tangent."""
    c, n = math.cos(math.radians(t)), math.sin(math.radians(t))
    return TC + r * c - s * n, TC + r * n + s * c


def tower_ring(openings, outer=TO, inner=None):
    inner = inner or (lambda z: TI)
    cols, tags = [], []

    def vertex(t):
        return lambda z: (pol(outer(z), t), pol(inner(z), t))

    def cut(t, k, s):
        return lambda z: (rad(t, outer(z) * k, s), rad(t, inner(z) * k, s))
    for i in range(len(POLY)):
        t0, t1 = facet(i)
        cols.append(vertex(t0))
        tags.append(None)
        for o in openings:
            if facet_index(o["t"]) == i:
                tm, k = (t0 + t1) / 2, math.cos(math.radians((t1 - t0) / 2))
                cols += [cut(tm, k, -o["w"] / 2), cut(tm, k, o["w"] / 2)]
                tags += [o, None]
    return cols, tags


def tower_floor(a, b, name, h0, h1, z, mats, module):
    """Round floor slab with a stair hole (radius > 6) from angle h0 to h1."""
    corners = [t + 360 * k for k in (-1, 0, 1, 2) for t in POLY]
    out = [h1] + sorted(t for t in corners if h1 + 0.5 < t < h0 + 360 - 0.5) + [h0 + 360]

    def edge(t):                             # radius of the wall polygon (scaled to WALLR) at angle t
        i = facet_index(t + 1e-4)
        t0, t1 = facet(i)
        tm = (t0 + t1) / 2
        return WALLR * math.cos(math.radians((t1 - t0) / 2)) / math.cos(math.radians(t - tm))
    n = 10
    outline = [pol(edge(t), t) for t in out] + [pol(STEP_R[0], h0 + (h1 - h0) * i / n) for i in range(n + 1)]
    plate(a, name, outline, z - 1.0, z, mats)
    pies, cur = [], [out[0]]
    for t in out[1:]:                        # convex pies of at most 90 degrees for collision
        if t - cur[0] > 90:
            pies.append(cur)
            cur = [cur[-1]]
        cur.append(t)
    pies.append(cur)
    for k, p in enumerate(pies):
        col_prism(b, f"{name} {k}", [(TC, TC)] + [pol(edge(t), t) for t in p], z - 1.0, z, module)
    col_prism(b, f"{name} middle", [(TC, TC)] + [pol(STEP_R[0], h0 + (h1 - h0) * i / 5) for i in range(6)], z - 1.0, z, module)


def spiral(a, b, spec, mats, module):
    name, t0, z0, z1 = spec
    r = (z1 - z0) / N_T
    for k in range(1, N_T + 1):
        ta, tb, top = t0 + DEG * (k - 1), t0 + DEG * k, z0 + r * k
        bot = max(z0 - 0.1, top - 2.0)
        poly = [pol(STEP_R[0], ta), pol(STEP_R[1], ta), pol(STEP_R[1], tb), pol(STEP_R[0], tb)]
        plate(a, f"{name} step {k}", poly, max(bot, top - 1.45), top, mats)
        col_prism(b, f"{name} step {k:02d}", poly, bot, top, module)


def arc_rail(a, b, name, h0, h1, z, mats, module):
    """Rail on the floor side of a stair hole: along radius 5.75 and across the slab edge at angle h0."""
    n, h1 = 4, h1 - DEG                      # the last step is level with the floor and needs no rail
    for i in range(n):
        rail(a, b, f"{name} arc {i}", pol(5.75, h0 - 1.5 + (h1 - h0 + 1.5) * i / n), pol(5.75, h0 - 1.5 + (h1 - h0 + 1.5) * (i + 1) / n), z, mats, module, first=1)
    rail(a, b, f"{name} end", rad(h0, 5.75, -0.3), rad(h0, 10.5, -0.3), z, mats, module)


def radial_box(a, name, t, r, s, z, mat):
    x, y = rad(t, (r[0] + r[1]) / 2, (s[0] + s[1]) / 2)
    return bx(a, name, m3((r[1] - r[0], s[1] - s[0], z[1] - z[0])), mat, loc=m3((x, y, (z[0] + z[1]) / 2)), rot=(0, 0, t))


def tower_door_trim(a, t, z0, z1, dk, tag):
    for s in (-1, 1):
        radial_box(a, f"{tag} jamb {s}", t, (13.15, 13.75), tuple(sorted((s * 3.0, s * 3.3))), (z0, z1), dk)
    radial_box(a, f"{tag} head", t, (13.15, 13.75), (-3.3, 3.3), (z1, z1 + 0.35), dk)


def tower_slits(a, slits, dk, tag):
    for k, o in enumerate(slits):
        t0, t1 = facet(facet_index(o["t"]))
        tm, c = (t0 + t1) / 2, math.cos(math.radians((t1 - t0) / 2))
        for nm, z in (("sill", o["z"][0] - 0.24), ("head", o["z"][1] + 0.24)):
            radial_box(a, f"{tag} {nm} {k}", tm, (TO(z) * c - 0.4, TO(z) * c + 0.3), (-1.1, 1.1), (z - 0.3, z + 0.3), dk)


def tower_band(a, name, z0, z1, mat, skip):
    cols, tags = tower_ring([], lambda z: TO(z) + 0.28, lambda z: TO(z) - 0.35)
    for t in skip:
        tags[facet_index(t)] = "void"
    ring_grid(a, name, cols, tags, [z0, z1], lambda *_: False, (mat, mat, mat))


def cut_part(a, o, t, d):
    """Keep the part of o beyond distance d (studs) from the tower axis in direction t; cap the cut."""
    n = Vector((math.cos(math.radians(t)), math.sin(math.radians(t)), 0))
    co = Vector((TC * S, TC * S, 0)) + n * d * S
    side = [(v.co - co).dot(n) for v in o.data.vertices]
    if min(side) > -1e-6:
        return
    if max(side) < 0.02 or "moss" in o.name or "ivy" in o.name:
        a.objects.remove(o)
        bpy.data.objects.remove(o)
        return
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-5, plane_co=co, plane_no=n, clear_inner=True)
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()


def on_plane(y, d):
    """x on the +X stub's cut plane (direction -40, distance d) for a given y."""
    c, s = math.cos(math.radians(DOORS[0])), math.sin(math.radians(DOORS[0]))
    return TC + (d - (y - TC) * s) / c


def build_tower_hollow():
    part = "corner-tower-hollow"
    b = new(part, "Greenvale Crownkeep Corner Tower Hollow", 5)
    a = b.a
    rng = random.Random(7201)
    st, dk, moss, roof, cloth, iron, pl, oak, oakd = mats_for("stone", "stone_dark", "moss", "roof_red", "barn_red", "iron", "plaster", "oak", "oak_dark")
    road = gv_lib.X("road", "#B89A62", 0.95)      # packed earth; stone cells would turn mossy indoors (gv_trim moss switch)
    jit = [1 + rng.uniform(-0.035, 0.035) for _ in range(11)]       # same draws as build_tower: identical roof lean and stubs
    timber, floor_mats = (oak, oakd), (oak, oakd, oakd)
    face_r = 14.0 * math.cos(math.radians(HA))                      # distance of the outer wall face at a door, 13.31

    def slits(ts, z):
        return [{"t": t, "w": SLIT, "z": z} for t in ts]
    # ------------------------------------------------ storey 0: supplies
    mod = "storey-0"
    mk = b.new_parts()
    s0 = slits((-9.75, 99.75, 289.0), (6.6, 10.4))
    cols, tags = tower_ring([{"t": 45.0, "w": 6.4, "z": (0.0, 9.7), "door": True}] + s0)
    ring_grid(a, "wall 0", cols, tags, [0, 6.6, 7.1, 9.7, 10.4, 12.5], hole_test, (st, st, dk))
    ring_collision(b, "0", cols, tags, [0, 12.5], mod)
    tower_slits(a, s0, dk, "slit0")
    tower_band(a, "band 0", 5.2, 5.8, dk, (45.0,))
    plate(a, "floor 0", [pol(WALLR, t) for t in POLY], 0.0, FLOOR0, (road, road, road))
    col_prism(b, "floor", [pol(WALLR, t) for t in POLY], 0.0, FLOOR0, mod)
    radial_box(a, "threshold", 45.0, (10.0, 15.0), (-3.15, 3.15), (0.0, FLOOR0 + 0.03), oakd)
    col_prism(b, "floor threshold", [rad(45.0, r, s) for r in (10.0, 15.0) for s in (-3.2, 3.2)], 0.0, FLOOR0, mod)
    tower_door_trim(a, 45.0, FLOOR0 - 0.1, 9.6, dk, "door 0")
    spiral(a, b, FLIGHTS_T[0], floor_mats, mod)
    for k in range(4):
        C.foliage(a, f"moss base {k}", 0.5, moss, loc=m3((*pol(15.0, 75 + k * 75), 0.8)), seed=7210 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    b.module(mod, b.parts_since(mk), (0, 0, 0), (2, 2, 1), "structure", "supply room: floor at 0.5, door to the courtyard diagonal, spiral flight 1")

    # ------------------------------------------------ storey 1: guard room
    mod = "storey-1"
    mk = b.new_parts()
    s1 = slits((99.75, 160.0, 212.0, 263.0), (16.0, 20.5))
    cols, tags = tower_ring(s1)
    ring_grid(a, "wall 1", cols, tags, [12.5, 16.0, 20.5, 25.0], hole_test, (st, pl, dk))
    ring_collision(b, "1", cols, tags, [12.5, 25.0], mod)
    tower_slits(a, s1, dk, "slit1")
    tower_band(a, "band 1", 12.2, 12.8, dk, ())
    tower_floor(a, b, "floor 1", 171.0, 281.0, 12.5, floor_mats, mod)
    for k, y in enumerate((20.0, 24.3)):
        hw = math.sqrt(10.9 ** 2 - (y - TC) ** 2)
        B(a, f"beam {k}", (TC - hw, TC + hw), (y - 0.4, y + 0.4), (10.85, 11.55), oakd)
    arc_rail(a, b, "rail 1", 171.0, 281.0, 12.5, timber, mod)
    spiral(a, b, FLIGHTS_T[1], floor_mats, mod)
    b.module(mod, b.parts_since(mk), (0, 0, 0), (2, 2, 1), "structure", "guard room: floor at 12.5, plastered, stair hole of flight 1, spiral flight 2")

    # ------------------------------------------------ storey 2: watch post
    mod = "storey-2"
    mk = b.new_parts()
    s2 = slits((14.75, 75.0, 186.0, 237.0, 289.0), (28.5, 32.0))
    doors = [{"t": t, "w": 6.4, "z": (25.0, 33.3), "door": True} for t in (DOORS[0], DOORS[2])]
    cols, tags = tower_ring(doors + s2)
    ring_grid(a, "wall 2", cols, tags, [25.0, 28.5, 30.5, 32.0, 33.3, TOP], hole_test, (st, pl, dk))
    ring_collision(b, "2", cols, tags, [25.0, TOP], mod)
    tower_band(a, "band 2", 24.7, 25.3, dk, (DOORS[0], DOORS[2]))
    for i in range(11):                      # corbels moved out to the wider drum, off the two doors
        t = 8 + 360 * i / 11
        if any(abs((t - d + 180) % 360 - 180) < HA + 4 for d in (DOORS[0], DOORS[2])):
            continue
        bx(a, f"corbel {i}", (0.5, 0.55, 0.7), dk, loc=m3((*pol(14.25, t), 29.1)), rot=(0, 0, t))
    tower_floor(a, b, "floor 2", 336.0, 436.0, 25.0, floor_mats, mod)
    for k, x in enumerate((12.0, 7.7)):
        hw = math.sqrt(10.9 ** 2 - (x - TC) ** 2)
        B(a, f"beam {k}", (x - 0.4, x + 0.4), (TC - hw, TC + hw), (23.35, 24.05), oakd)
    arc_rail(a, b, "rail 2", 336.0, 436.0, 25.0, timber, mod)
    for t in (DOORS[0], DOORS[2]):
        radial_box(a, f"threshold {t:g}", t, (10.2, face_r + 0.3), (-3.15, 3.15), (24.9, 25.1), oakd)
        tower_door_trim(a, t, 25.0, 33.2, dk, f"door {t:g}")
    b.module(mod, b.parts_since(mk), (0, 0, 0), (2, 2, 1), "structure", "watch post: floor at 25 (wall-walk height), two doors onto the +X and +Y wall walks, corbelled head")

    # ------------------------------------------------ wall stubs (same draws as the uploaded tower, cut off at the drum)
    mod = "stubs"
    mk = b.new_parts()
    wm = (st, dk, moss, moss)
    cx = MOD
    wall_run(a, cx, 2 * MOD, MOD / 2, rng, wm, tag="stubx", damage=0.25)
    sm = b.new_parts()
    wall_run(a, 0.0, cx, MOD / 2, rng, wm, tag="stuby", damage=0.25)
    place(b.parts_since(sm), -90.0, (0, 0, 0), (0, 2 * MOD, 0))
    for o in b.parts_since(mk):
        t = DOORS[2] if "stuby" in o.name else DOORS[0]
        d = face_r if any(k in o.name for k in ("parapet", "merlon", "coping")) else 12.6 if "inner curb" in o.name else 12.0
        cut_part(a, o, t, d)
    b.module(mod, b.parts_since(mk), (0, 0, 0), (2, 2, 2), "structure", "wall stubs toward +X and +Y, cut at the drum so that nothing reaches into the rooms; walk at 25")
    y0, y1, yb0, yb1, zb = 8 - 3.571, 8 + 3.571, 8 - 5.536, 8 + 5.536, 5.0
    for nm, flip in (("stub x", False), ("stub y", True)):
        def f(p, flip=flip):
            return (p[1], p[0], p[2]) if flip else p
        col_hull(b, nm, [f((x, y, z)) for y in (y0, y1) for x in (on_plane(y, 12.0), 32.0) for z in (0, 25.0)], mod)
        col_hull(b, nm + " batter", [f((x, y, z)) for y, z in ((yb0, 0), (yb1, 0), (y0, zb), (y1, zb)) for x in (on_plane(y, 12.0), 32.0)], mod)
        col_hull(b, nm + " outer parapet", [f((x, y, z)) for y in (y0, y0 + 1.786) for x in (on_plane(y, face_r), 32.0) for z in (25.0, 28.571)], mod)

    # ------------------------------------------------ roof
    mod = "roof"
    mk = b.new_parts()
    dz = TOP * S - 9.3
    zs = [(9.3, 4.54), (9.9, 4.2), (11.2, 3.35), (12.6, 2.37), (13.9, 1.4), (14.9, 0.65), (15.4, 0.25)]
    secs = []
    for z, r in zs:
        t = (z - 9.3) / 6.0
        secs.append((z + dz, ring(cx + 0.22 * t, cx + 0.1 * t, r, 11, 8, [1 + (j - 1) * 0.5 for j in jit])))
    secs.append((15.7 + dz, [(cx + 0.26, cx + 0.12)]))
    by_normal(C.loft(a, "roof", secs, roof, bevel=0), (roof, oakd), lambda n: 1 if n.z < -0.9 else 0)
    banner_pole(a, cx + 0.26, cx + 0.12, 15.6 + dz, 1.8, cloth, iron)
    b.module(mod, b.parts_since(mk), (0, 0, 0), (2, 2, 2), "structure", "leaning conical roof and banner pole of the uploaded tower, eaves widened; its flat underside is the ceiling of the watch post")
    b.col_hull("roof", [(x, y, z) for z, pts in (secs[0], secs[-1]) for x, y in pts], mod)
    return b, {"description": "Crownkeep corner tower, enterable: supply room, guard room and watch post, spiral stairs, doors to the courtyard and to both wall walks.",
               "max_triangles": MODULE_CAP * 5, "generator": f"{GENERATOR} (build_tower_hollow)",
               "pivot": "ROOT = 2x2 block corner (SW corner of the castle); every MOD pivot = cell min corner (place all five at ROOT); tower centre at (16, 16) studs; stubs toward +X and +Y; rotate 90 deg steps about Z (never mirror)",
               "notes": "Drum is wider than env-greenvale-crownkeep-corner-tower (outer radius 14.0 instead of about 12.3 studs, head 15.0 instead of 14.1). Loopholes are real holes but closed for collision. "
                        "The wall-walk curb and coping have no proxy (as on wall-straight). Door leaves are separate ids (see interior.storeys[].doors)."}, tower_interior()


def tower_interior():
    def walls(z0, z1, doors=()):
        out = []
        for i in range(len(POLY)):
            t0, t1 = facet(i)
            segs = [(pol(TI, t0), pol(TI, t1))]
            if any(facet_index(d) == i for d in doors):
                tm = (t0 + t1) / 2
                k = TI * math.cos(math.radians((t1 - t0) / 2))
                segs = [(pol(TI, t0), rad(tm, k, -3.2)), (rad(tm, k, 3.2), pol(TI, t1))]
            for q, (p, r) in enumerate(segs):
                out.append({"name": f"wall {i}{'ab'[q] if len(segs) > 1 else ''}", "p0": [round(v, 3) for v in p], "p1": [round(v, 3) for v in r], "thickness": 3, "z0": z0, "z1": z1})
        return out

    def door(name, t, z, part, h):
        hx, hy = rad(t, 12.7, -3.15)
        c = rad(t, 12.9, 0)
        return {"name": name, "asset": PREFIX + part, "hinge": [round(hx, 3), round(hy, 3), z], "yawClosed": (t + 90) % 360, "yawOpen": (t + 180) % 360,
                "center": [round(v, 3) for v in c], "clearWidth": 6, "clearHeight": h}

    def at(kind, t, r, size, **kw):          # back to the wall, front to the middle
        x, y = pol(r, t)
        return item(kind, round(x, 2), round(y, 2), round((t - 90) % 360, 1), size, **kw)
    poly = [[round(v, 3) for v in pol(TI, t)] for t in POLY]
    rect = {"x0": 11.8, "y0": 11.8, "x1": 20.2, "y1": 20.2}
    fl = [{"name": n, "angleStart": t0, "angleEnd": t0 + N_T * DEG, "r0": STEP_R[0], "r1": TI, "z0": z0, "z1": z1, "steps": N_T, "rise": round((z1 - z0) / N_T, 3), "treadAtR8.5": 1.48} for n, t0, z0, z1 in FLIGHTS_T]
    note = "floorRect is the free middle inside the stair radius; floorPolygon is the room at the wall face"
    return [
        {"name": "supplies", "module": "storey-0", "floorZ": 0.5, "clearHeight": 11, "floorRect": rect, "floorPolygon": poly, "note": note, "walls": walls(0.5, 11.5, (45.0,)), "floorHoles": [], "stairsUp": fl[0],
         "doors": [door("courtyard door", 45.0, 0.55, "door-tower", 9)],
         "propSlots": [at("barrel", 87, 8.8, (2.8, 2.8, 3.6)), at("barrel", 111, 8.8, (2.8, 2.8, 3.6)), at("crate", 340, 8.4, (3, 3, 3))],
         "lootSpots": [at("crate", 312, 8.6, (3, 2.6, 2.6), z=0.5, tier="common"), at("chest", 268, 8.8, (3.4, 2.2, 2.2), z=0.5, tier="common", note="below the head of flight 1")]},
        {"name": "guard room", "module": "storey-1", "floorZ": 12.5, "clearHeight": 11, "floorRect": rect, "floorPolygon": poly, "note": note, "walls": walls(12.5, 24), "floorHoles": [{"r0": 6, "r1": 11, "angleStart": 171, "angleEnd": 281}],
         "stairsUp": fl[1], "doors": [], "propSlots": [at("bunk", 117, 8.6, (6, 3, 3)), at("weapon rack", 38, 9.2, (4, 1.6, 5))],
         "lootSpots": [at("chest", 154, 8.9, (3.4, 2.2, 2.2), z=12.5, tier="uncommon"), at("crate", 62, 8.6, (2.6, 2.6, 2.6), z=12.5, tier="common", note="below the head of flight 2")]},
        {"name": "watch post", "module": "storey-2", "floorZ": 25, "clearHeight": 8.6, "floorRect": rect, "floorPolygon": poly, "note": note, "walls": walls(25, 33.6, (DOORS[0], DOORS[2])),
         "floorHoles": [{"r0": 6, "r1": 11, "angleStart": 336, "angleEnd": 436}],
         "doors": [door("wall walk +X", DOORS[0], 25.13, "door-tower-upper", 8), door("wall walk +Y", DOORS[2], 25.13, "door-tower-upper", 8)],
         "propSlots": [at("table", 190, 8.2, (4, 3, 3)), at("weapon rack", 262, 9.3, (4, 1.6, 5))], "lootSpots": [at("chest", 226, 8.7, (3.6, 2.2, 2.2), z=25, tier="best")]},
    ]


# ================================================================== door leaves
def build_leaf(part, name, w, h, t, seed, hand=1):
    """Oak leaf; ROOT = hinge at the bottom inner edge. Extends toward hand * X, outside face toward -Y (y -t .. 0).
    Closed at yaw 0 of the opening, opens inward by hand * 90 degrees and then lies inside the opening."""

    def X(x0, x1):
        return tuple(sorted((hand * x0, hand * x1)))
    b = new(part, name, 1)
    a = b.a
    rng = random.Random(seed)
    oak, oakd, iron = mats_for("oak", "oak_dark", "iron")
    mk = b.new_parts()
    n = round(w / 1.3)
    pw = w / n
    for i in range(n):
        out = rng.uniform(0.0, 0.07)
        B(a, f"plank {i}", X(pw * i + 0.015, pw * (i + 1) - 0.015), (-t + 0.12 - out, -0.1), (0.0 if i in (0, n - 1) else rng.uniform(0, 0.04), h), oak if i % 3 else oakd)
    for k, z in enumerate((h * 0.13, h * 0.5, h * 0.87)):
        B(a, f"ledge {k}", X(0.1, w - 0.1), (-0.14, 0.0), (z - 0.45, z + 0.45), oakd)
    for k, z in enumerate((h * 0.13, h * 0.87)):
        B(a, f"strap {k}", X(0.0, w * 0.82), (-t - 0.02, -t + 0.14), (z - 0.22, z + 0.22), iron)
        C.cylinder(a, f"hinge {k}", 0.13 * S, 1.0 * S, iron, loc=m3((hand * 0.13, -0.13, z)), sides=8, bevel=0)
    B(a, "lock plate", X(w - 1.1, w - 0.35), (-t - 0.02, -t + 0.14), (3.4, 4.6), iron)
    C.torus(a, "ring", 0.36 * S, 0.07 * S, iron, loc=m3((hand * (w - 0.72), -t - 0.09, 3.75)), rot=(90, 0, 0), seg=10, rseg=5)
    b.module(part, b.parts_since(mk), (0, 0, 0), (1, 1, 1), "door", "oak plank door leaf with iron straps, hinge pivot")
    col_box(b, "leaf", X(0.0, w), (-t, 0.0), (0.0, h), part)
    leaf = {"width": w, "height": h, "thickness": t, "opensDegrees": 90 * hand, "pivot": f"bottom of the hinge edge, inner face; leaf extends {'+X' if hand > 0 else '-X'}, outside faces -Y; yaw is counter-clockwise from above in Blender and opens inward"}
    return b, {"description": f"{name}: oak door leaf {w:g} x {h:g} studs with a hinge pivot.", "max_triangles": MODULE_CAP, "generator": f"{GENERATOR} (build_leaf {part})",
               "pivot": "ROOT = hinge (bottom, inner face)", "notes": "Used by keep-hollow / corner-tower-hollow at interior.storeys[].doors (hinge, yawClosed, yawOpen)."}, leaf


BUILDERS = {PREFIX + "keep-hollow": build_keep_hollow, PREFIX + "corner-tower-hollow": build_tower_hollow,
            PREFIX + "door-keep": lambda: build_leaf("door-keep", "Greenvale Crownkeep Door Keep", 9.1, 12.05, 0.5, 8101, hand=-1),
            PREFIX + "door-tower": lambda: build_leaf("door-tower", "Greenvale Crownkeep Door Tower", 6.3, 9.05, 0.4, 8102),
            PREFIX + "door-tower-upper": lambda: build_leaf("door-tower-upper", "Greenvale Crownkeep Door Tower Upper", 6.3, 8.05, 0.4, 8103)}


def patch_spec(cid, data):
    sp = REPO / "assets/specs" / f"{cid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    n = len({m["name"] for m in spec["modules"]})
    spec["provenance"] = KIT_PROVENANCE.replace("tools/gen/greenvale_crownkeep.py", f"{GENERATOR} with helpers from tools/gen/greenvale_crownkeep.py,")
    spec["maxTriangles"], spec["maxTrianglesPerMesh"] = MODULE_CAP * n, MODULE_CAP
    spec["budgetBasis"] = f"module cap {MODULE_CAP} (hero budget, enforced at generation) x {n} module(s), declared in {GENERATOR} before measuring"
    spec["units"] = ("studs (1 Blender unit = 1 stud = 0.28 m; GLB numbers are studs). 1 unit = 1 stud confirmed once for default GLB import "
                     "(one test, one asset family; see docs/GREENVALE-STUDIO-IMPORT-TEST.md); not tested for this kit's own GLBs.")
    spec["approval"] = "candidate - textured with the Greenvale trim sheet; not uploaded, not checked in Roblox Studio"
    if isinstance(data, list):
        spec["interior"] = {"frame": "studs, asset-local Blender axes: +X right, +Y back (front -Y), +Z up. In Roblox (glTF axes) x = x, height = z, z = -y.",
                            "yaw": "degrees counter-clockwise about +Z seen from above; 0 = front toward -Y (doors: the leaf as authored, outside toward -Y). x, y = centre of the piece; size = width, depth, height.",
                            "walkCheck": "tools/gen/crownkeep_walk_check.py", "storeys": data}
    else:
        spec["doorLeaf"] = data
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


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
        b, ex, data = BUILDERS[cid]()
        gv_lib.finalize(b, ex, previews="--no-previews" not in argv, replace=replace, trim=True)
        patch_spec(cid, data)


if __name__ == "__main__":
    main()
