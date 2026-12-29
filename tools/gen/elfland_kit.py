"""Elf realm landscape kit (env-elfland-*): giant tree modules, platforms, walkways, stairs, roots, water, glow plants, tiles.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/elfland_kit.py -- [--only id,id] [--list]
  node tools/assets.mjs prepare <id>            (export GLB with COLOR_0, validate, four plain renders)
  mise exec -- blender --background --factory-startup --python tools/gen/elfland_preview.py   (coloured previews, sheet)
  mise exec -- blender --background --factory-startup --python tools/gen/elfland_walkcheck.py -- [--self-test]

Writes per asset: assets/source/<id>.blend, assets/specs/<id>.json (measured size, sockets, light sockets, walk paths,
collision proxies) and assets/catalog/models/<id>.json (sidecar, built, not uploaded). Look: chunky blocky toy style, huge
brown trunks with root flare, big blocky leaf masses, warm lanterns, green banners with a gold leaf, ivory stone with gold
trim, warm wood. Private design pictures were looked at only; nothing traced or copied. Constants below are the single
source for geometry AND sockets (sockets are computed from them, never typed twice). Importing this module has no side
effect; the generator only runs from main().
"""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

from mathutils import Matrix, Vector
from mathutils.geometry import intersect_ray_tri

sys.path.insert(0, str(Path(__file__).resolve().parent))
import elfland_geo as G  # noqa: E402
from elfland_geo import (Build, Part, ao_band, ao_ground, beam, bezier, block, box, column, hull_part, obox, prism, pyramid, rect, ring,  # noqa: E402,F401
                         sweep)

# ------------------------------------------------------------------ constants (studs)
TR = 14.0                    # trunk radius (28 studs across)
SIDES = 24                   # trunk polygon sides (bark ridges on odd corners)
RIDGE = 0.45
GRID = 8                     # vertical stack grid
SEG_H = 32                   # trunk-a / trunk-b height (4 grid steps)
ROOT_H = 24
FORK_H = 24
DECK_T = 1.5                 # deck thickness, walking surface at z = 0
RAIL_H = 4.0
RING_IN, RING_W = 13.5, 12.0
RING_OUT = RING_IN + RING_W  # 25.5
RING_MID = RING_IN + RING_W / 2
RING_SEG = 15.0              # degrees per ring sector
GAP_A0, GAP_A1 = 30.0, 60.0  # railing opening of the ring quarter (degrees): bridge / stair / gate
POST_R = RING_OUT - 0.5
GATE_W = 2 * POST_R * math.sin(math.radians((GAP_A1 - GAP_A0) / 2))   # chord of the opening, width of railing-gate
STEP_RISE, STEP_N = 1.0, 8   # every stair: 8 risers of 1 stud = 8 studs per module
STAIR_W = 10.0               # straight stair width
STAIR_RUN = 2.0              # tread depth of the straight stair
SPIRAL_W = RING_W
STEP_UNDER = 2.4             # tread blocks reach this far below the tread top
WALK16_W = 10.0
BRIDGE_W = 10.0
BRIDGE_L = 32.0
ARCH_H = 4.0                 # hump of the arched bridge
SAG = 2.2                    # sag of the rope bridge
ROPE_W = 8.4
DECK16, DECK32, PAD = 16.0, 32.0, 24.0
DECK_D = RING_OUT + WALK16_W * 0 + 16 + DECK32 / 2   # centre of a deck-32 whose inner edge is a 16 stud walkway beyond the ring
DECK_SUP = (8.0, -12.0)      # deck-32 underside support points (lateral, along the walkway axis from the deck centre)
LIMB_A_LEN = math.hypot(DECK_D + DECK_SUP[1], DECK_SUP[0])
LIMB_TIP_Z = DECK_T + 5.0    # top of limb-a tip, relative to the trunk mount; deck surface is then one grid step (8) above
LIMB_A_TIPR = 2.8
TILE, TILE_T = 8.0, 0.5
LIMB_B_LEN, LIMB_B_RISE = 44.0, 17.0

# palettes (side, top, bottom), sRGB hex
BARK = ("#9A5B30", "#B3703F", "#744526")
BARK_L = ("#AE6D3B", "#C58450", "#8A5530")
BARK_D = ("#84502B", "#9A5B30", "#63391F")
MOSS = ("#4F8F2E", "#6DB63A", "#3F7425")
MOSS_D = ("#3F7A2A", "#58A034", "#316220")
LEAF = [("#37901F", "#58B52A", "#276E18"), ("#4FA52C", "#74CC38", "#388222"), ("#277D2B", "#43A035", "#1C5C20"), ("#6AB835", "#92D844", "#4E9A28")]
GOLDLEAF = [("#B4B72D", "#D6D23B", "#8E9026"), ("#CDB02E", "#EBD443", "#A58B22"), ("#9DB02C", "#C3D13A", "#7C8E23"), ("#D9BC35", "#F4DE4E", "#B0962A")]
BLOSSOM = [("#E79AC4", "#F6BCDD", "#C77AA6"), ("#D98BCB", "#EDADE0", "#B96AAE"), ("#F3C4DE", "#FFE0EE", "#D8A4BF"), ("#E58FB5", "#F7B3D0", "#C46E95")]
IVORY = ("#EFE8D2", "#FBF6E6", "#C4BCA3")
IVORY_D = ("#DDD3B8", "#EBE3CB", "#B2A98E")
GOLD = ("#E0AE22", "#FFD54A", "#B08416")
WOOD = ("#B8814A", "#CF9A5E", "#8F6236")
WOOD_L = ("#C99358", "#DDAA6C", "#9E7040")
WOOD_D = ("#8D5E34", "#A57144", "#6C4626")
ROPE = ("#D4B87A", "#E6CC90", "#A98E55")
BANNER = ("#2F8140", "#3E9E52", "#256A33")
DARK = ("#4A2C18", "#5E3A20", "#2C1A0E")
SOIL = ("#5B3F2B", "#6E4C34", "#3B2A1C")
STONE = ("#BDB6A4", "#D8D2BF", "#8F8A7A")
STEM = ("#EADFC4", "#F5EBD2", "#BFB495")
GLOW_WARM = "#FFC94A"
GLOW_TEAL = ("#4FE0D0", "#9AF5E8", "#2FA89C")
GLOW_VIOLET = ("#C58CFF", "#E3C2FF", "#8F5FD0")
GLOW_MOON = ("#BFE6FF", "#E8F6FF", "#8EBBD8")
GLOW_GOLD = ("#FFC94A", "#FFE08A", "#E0A020")
WATER = ("#3FA7D9", "#6CC8F0", "#2E7DA8")

LAMP_COLOR = (1.0, 0.78, 0.35)

SNAP_RULES = ("Sockets carry name, type, position (studs, module space) and yawDeg (direction of the neighbour for horizontal sockets, 0 = +X, CCW). "
              "Two modules join when their socket types are mates (trunk-top/trunk-bottom, trunk-deck/trunk-mount, ring-end/ring-start, walk-end/walk-end facing "
              "each other, rail-mount-8/-16 with the same type, support-tip/deck-support, crown-mount/crown-base) and the world positions coincide. Vertical "
              "stacking is on an 8 stud grid. A module is placed with translate(position) x Rz(yaw).")


def rz(deg):
    return Matrix.Rotation(math.radians(deg), 3, "Z")


def shade(rng, lo=0.92, hi=1.08):
    return rng.uniform(lo, hi)


# ------------------------------------------------------------------ trunk helpers
def trunk_ring(z, r, yaw=0.0, off=(0.0, 0.0), ridge=RIDGE):
    pts = []
    for i in range(SIDES):
        a = yaw + 2 * math.pi * i / SIDES
        rr = r + (ridge if i % 2 else 0.0)
        pts.append(Vector((off[0] + math.cos(a) * rr, off[1] + math.sin(a) * rr, z)))
    return pts


CANON = (TR, 0.0, (0.0, 0.0), RIDGE)          # the ring every stack joint uses


def bands(part, rings, cols, rng, skip=(), ao=None, caps=(True, True), top_cols=None):
    """Quads between consecutive rings; skip = {(band, side)}; alternate tint gives the plank look."""
    for b in range(len(rings) - 1):
        a, c = rings[b], rings[b + 1]
        zc = (a[0].z + c[0].z) / 2
        h = Vector((0, 0, zc))
        for i in range(SIDES):
            if (b, i) in skip:
                continue
            j = (i + 1) % SIDES
            part.poly([a[i], a[j], c[j], c[i]], cols, h, ao, (0.93, 1.06)[i % 2] * rng.uniform(0.97, 1.03))
    if caps[0]:
        part.poly(rings[0], cols, Vector((0, 0, rings[0][0].z + 1)), ao, 1.0)
    if caps[1]:
        part.poly(rings[-1], top_cols or cols, Vector((0, 0, rings[-1][0].z - 1)), ao, 1.0)


def plates(part, rng, z0, z1, n, cols_list, ao=None, avoid=None, rmid=TR - 0.1):
    """Protruding bark plates (blocky detail), kept away from the stack planes."""
    for k in range(n):
        for _ in range(20):
            a = rng.uniform(0, 360)
            if avoid and abs(((a - avoid[0] + 180) % 360) - 180) < avoid[1]:
                continue
            break
        z = rng.uniform(z0 + 3.0, z1 - 3.0)
        w, h = rng.uniform(2.6, 5.0), rng.uniform(4.0, 8.5)
        ar = math.radians(a)
        c = Vector((math.cos(ar) * rmid, math.sin(ar) * rmid, z))
        obox(part, c, (1.0, w / 2, h / 2), rz(a), cols_list[k % len(cols_list)], tint=rng.uniform(0.95, 1.08), taper=0.85, ao=ao)


# ------------------------------------------------------------------ tree-only detail helpers (bark grooves, knots, moss, vines)
BARK_DD = ("#6E4023", "#83502D", "#4A2A16")       # groove faces
BARK_HI = ("#C48A58", "#DBA372", "#9A6A40")       # lit ridge faces
BARK_PALE = ("#C9A47A", "#DDBB90", "#A68260")     # worn / lichen patches
VINE = ("#3F8A2A", "#5FB038", "#2E651E")
VINE_L = ("#5EA83A", "#86CC48", "#438A2A")
CUT = ("#E3C48E", "#F0D8A8", "#B79A68")           # pale cut face of a branch stub
LEAF_HI = ("#86CC48", "#B4EC5E", "#5FA832")       # lighter top leaves
GOLD_HI = ("#E3D655", "#FBF08A", "#B9AC38")
BLOSSOM_HI = ("#FFD6EA", "#FFF0F7", "#E4B0CB")
CAP_MAX_R = 15.6             # trunk features never reach beyond this radius (envelope limit is 15.7)


def poly_radius(pts, a):
    """Distance from the origin to the 2D polygon boundary along angle a (origin inside)."""
    ca, sa = math.cos(a), math.sin(a)
    best = 0.0
    n = len(pts)
    for i in range(n):
        p, q = pts[i], pts[(i + 1) % n]
        ex, ey = q.x - p.x, q.y - p.y
        den = ca * ey - sa * ex
        if abs(den) < 1e-9:
            continue
        t = (p.x * ey - p.y * ex) / den
        s = (p.x * sa - p.y * ca) / den
        if t > 0 and -1e-6 <= s <= 1 + 1e-6:
            best = max(best, t)
    return best


def surf_radius(rings, z, deg):
    """Radius of the banded surface at height z and angle deg (rings are lists of Vectors at constant z)."""
    a = math.radians(deg)
    for k in range(len(rings) - 1):
        z0, z1 = rings[k][0].z, rings[k + 1][0].z
        if z0 - 1e-9 <= z <= z1 + 1e-9:
            f = (z - z0) / max(z1 - z0, 1e-9)
            return poly_radius(rings[k], a) * (1 - f) + poly_radius(rings[k + 1], a) * f
    return poly_radius(rings[-1], a)


def bark_bands(part, rings, rng, groove=None, skip=(), ao=None, tcol=BARK_D, caps=(True, True)):
    """Banded bark: groove vertices (set of (ring, side)) give dark faces; every ridge column has ONE tone (by side index only, so the
    ridges run unbroken from ring to ring). The old per-face random draws are still taken, so every later draw of the builders stays put."""
    groove = groove or set()
    n = len(rings[0])
    for b in range(len(rings) - 1):
        a, c = rings[b], rings[b + 1]
        h = Vector((0, 0, (a[0].z + c[0].z) / 2))
        for i in range(n):
            if (b, i) in skip:
                continue
            j = (i + 1) % n
            g = any(v in groove for v in ((b, i), (b, j), (b + 1, i), (b + 1, j)))
            rng.random()
            rng.uniform(0.97, 1.03)
            cols = BARK_DD if g else (BARK_L if (i // 2) % 2 else BARK)
            part.poly([a[i], a[j], c[j], c[i]], cols, h, ao, (0.95, 1.04)[i % 2])
    if caps[0]:
        part.poly(rings[0], BARK, Vector((0, 0, rings[0][0].z + 1)), ao, 1.0)
    if caps[1]:
        part.poly(rings[-1], tcol, Vector((0, 0, rings[-1][0].z - 1)), ao, 1.0)


def groove_rings(rings, depth, shift_fn, fade_fn=None, allow=None):
    """Pull groove vertices inward. Returns the set of (ring, side) that were moved; end rings (index 0 and -1) never move."""
    moved = set()
    for k in range(1, len(rings) - 1):
        z = rings[k][0].z
        f = fade_fn(z) if fade_fn else 1.0
        for i, q in enumerate(rings[k]):
            if allow is not None and i not in allow:
                continue
            if (i + shift_fn(k)) % 4 == 0 and i % 2 == 0:
                ln = math.hypot(q.x, q.y)
                s_ = max(ln - depth * f, 1.0) / ln
                q.x, q.y = q.x * s_, q.y * s_
                moved.add((k, i))
    return moved


def surf_box(part, rings, deg, z, depth, w, h, cols, out=0.5, cap=None, taper=0.85, tint=1.0, ao=None):
    """Box on the banded surface: its outer face sits `out` above the local surface (capped at `cap` radius), radial axis = x."""
    sr = surf_radius(rings, z, deg)
    outer = sr + out if cap is None else min(sr + out, cap)
    depth += 1.6                 # the back of the box sits inside the trunk, so no back face shows through a groove
    rc = outer - depth / 2
    ar = math.radians(deg)
    obox(part, Vector((math.cos(ar) * rc, math.sin(ar) * rc, z)), (depth / 2, w / 2, h / 2), rz(deg), cols, tint=tint, taper=taper, ao=ao)


def bark_knot(part, rings, deg, z, size, cap=None, out=0.8):
    surf_box(part, rings, deg, z, 1.4, size, size * 1.2, BARK_HI, out=out, cap=cap, taper=0.8)
    surf_box(part, rings, deg, z + size * 0.05, 1.0, size * 0.42, size * 0.55, DARK, out=out + 0.12, cap=None if cap is None else cap + 0.05, taper=0.9)


def moss_patch(part, rings, rng, deg, z, w, h, cap=None):
    surf_box(part, rings, deg, z, 0.7, w, h, MOSS, out=0.5, cap=cap, taper=0.9, tint=rng.uniform(0.95, 1.1))
    surf_box(part, rings, deg + rng.uniform(-3, 3), z + h * 0.62, 0.6, w * 0.5, h * 0.4, MOSS_D, out=0.65, cap=None if cap is None else cap + 0.05, taper=0.9)
    surf_box(part, rings, deg + w * 0.45 / 1.2, z - h * 0.55, 0.5, w * 0.28, h * 0.45, MOSS_D, out=0.45, cap=cap, taper=0.9)


def vine(part, rings, rng, deg, z_top, length, cap=None):
    """Hanging vine: a thin square chain that follows the surface, with leaf cubes beside it."""
    n = 5
    pts = []
    for k in range(n):
        z = z_top - length * k / (n - 1)
        d = deg + 2.2 * math.sin(k * 1.3)
        sr = surf_radius(rings, z, d) + 0.25
        if cap is not None:
            sr = min(sr, cap - 0.3)
        ar = math.radians(d)
        pts.append(Vector((math.cos(ar) * sr, math.sin(ar) * sr, z)))
    for k in range(n - 1):       # stem as radial boxes buried 1 stud in the trunk, so no back face shows through a groove
        q0, q1 = pts[k], pts[k + 1]
        dg = math.degrees(math.atan2((q0.y + q1.y) / 2, (q0.x + q1.x) / 2))
        rr = math.hypot((q0.x + q1.x) / 2, (q0.y + q1.y) / 2) - 0.8
        ar = math.radians(dg)
        obox(part, Vector((math.cos(ar) * rr, math.sin(ar) * rr, (q0.z + q1.z) / 2)), (1.0, 0.3, abs(q0.z - q1.z) / 2 + 0.05), rz(dg), VINE)
    for k in (1, 2, 3):
        q = pts[k]
        ar = math.radians(deg + (1 if k % 2 else -1) * 2.6)
        sr = min(math.hypot(q.x, q.y) + 0.15, (cap or 99) - 0.2) - 0.8       # leaf cube buried 1 stud in the trunk, outer face 0.2 above the surface
        obox(part, Vector((math.cos(ar) * sr, math.sin(ar) * sr, q.z)), (1.0, 0.7, 0.6), rz(deg + (1 if k % 2 else -1) * 2.6), VINE_L, taper=0.85)


def ring_profile(z, mids, sign):
    """(r, yaw, off, ridge) of the twisted trunk at height z: linear between the canonical end rings and the three mid rings."""
    knots = [(0.0, CANON)] + [(GRID * (i + 1), m) for i, m in enumerate(mids)] + [(float(SEG_H), CANON)]
    for k in range(len(knots) - 1):
        (z0, p0), (z1, p1) = knots[k], knots[k + 1]
        if z0 - 1e-9 <= z <= z1 + 1e-9:
            f = (z - z0) / (z1 - z0)
            return (p0[0] + (p1[0] - p0[0]) * f, p0[1] + (p1[1] - p0[1]) * f, (p0[2][0] + (p1[2][0] - p0[2][0]) * f, p0[2][1] + (p1[2][1] - p0[2][1]) * f),
                    p0[3] + (p1[3] - p0[3]) * f)
    raise ValueError(z)


def grooved_sweep(part, pts, radii, cols, rng, sides=8, rot=math.pi / 8, groove_sets=((2, 5), (3, 6)), depth=0.2, cut=None, tints=None, up=Vector((0, 0, 1))):
    """Sweep whose cross-section has inward groove corners (radius x (1 - depth)), shifting every two segments; the vertices next to the
    top face (0 and sides-1) never move, so the top of the tube stays where the plain sweep puts it. Faces next to a groove are dark.
    ONE groove set (groove_sets[0]) runs along the whole sweep, so the ridges are continuous. The old alternating sets only decide whether
    a face draws from rng (as before), so everything built after the sweep keeps its random stream."""
    pts = [Vector(p) for p in pts]
    rings, moved, moved_old = [], [], []
    for ri, (p, (t, nn, bb), r) in enumerate(zip(pts, G._frames(pts, up), radii)):
        inner = 0 < ri < len(pts) - 1
        gs = groove_sets[0] if inner else ()
        pr = []
        for k in range(sides):
            a = rot + 2 * math.pi * k / sides
            rr = r * (1 - depth) if k in gs else r
            pr.append(p + nn * math.cos(a) * rr + bb * math.sin(a) * rr)
        rings.append(pr)
        moved.append(set(gs))
        moved_old.append(set(groove_sets[(ri // 2) % len(groove_sets)]) if inner else set())
    for i in range(len(rings) - 1):
        h = (pts[i] + pts[i + 1]) / 2
        for k in range(sides):
            j = (k + 1) % sides
            g = k in moved[i] or j in moved[i] or k in moved[i + 1] or j in moved[i + 1]
            g_old = k in moved_old[i] or j in moved_old[i] or k in moved_old[i + 1] or j in moved_old[i + 1]
            if not g_old:
                rng.random()         # the old pale-patch draw
            c = BARK_DD if g else cols
            part.poly([rings[i][k], rings[i][j], rings[i + 1][j], rings[i + 1][k]], c, h, None, (tints[i] if tints else 1.0) * (0.95, 1.05)[k % 2])
    part.poly(rings[0], cols, pts[1], None, 1.0)
    if cut:
        part.poly(rings[-1], cut, pts[-2], None, 1.0)
    else:
        part.poly(rings[-1], cols, pts[-2], None, 1.0)
    return rings


def refine(pts, radii, n):
    """Subdivide a polyline n times (midpoints), radii interpolated; shape unchanged."""
    for _ in range(n):
        np_, nr = [], []
        for i in range(len(pts) - 1):
            np_ += [pts[i], (pts[i] + pts[i + 1]) / 2]
            nr += [radii[i], (radii[i] + radii[i + 1]) / 2]
        np_.append(pts[-1])
        nr.append(radii[-1])
        pts, radii = np_, nr
    return pts, radii


def stub(part, base, direction, length, r0, rng, cols=BARK_L):
    """Cut-off branch stub: short grooved cone with a pale cut face."""
    d = Vector(direction).normalized()
    pts = [Vector(base), Vector(base) + d * length * 0.5, Vector(base) + d * length]
    grooved_sweep(part, pts, [r0, r0 * 0.88, r0 * 0.78], cols, rng, groove_sets=((2, 5),), depth=0.18, cut=CUT, tints=[1.0, 1.0])


# ------------------------------------------------------------------ a) giant tree
def build_root_base(rng):
    b = Build()
    p = b.body
    ao = ao_ground(0.22, 3.5)
    spec = [(0.0, 21.0, 0.0, (0.0, 0.0), 1.6), (3.5, 18.0, 0.05, (0.3, 0.0), 1.2), (8.0, 14.8, 0.1, (0.3, 0.1), 0.5),
            (14.0, 14.2, 0.08, (0.2, 0.1), 0.6), (ROOT_H, TR, 0.0, (0.0, 0.0), RIDGE)]
    rings = [trunk_ring(z, r, yaw, off, rg) for z, r, yaw, off, rg in spec]
    # the quadrant 0..90 degrees (where a spiral stair starts on the ground) keeps almost no flare, so the stair stands clear of the foot
    for rg_ in rings[:-1]:
        for i in (23, 0, 1, 2, 3, 4, 5, 6, 7):
            f = 0.5 if i in (23, 7) else 0.08
            q = rg_[i]
            ln = math.hypot(q.x, q.y)
            tgt = TR + RIDGE * (i % 2) + (ln - TR - RIDGE * (i % 2)) * f
            s_ = tgt / ln
            q.x, q.y = q.x * s_, q.y * s_
    door = {(0, 17), (0, 18), (1, 17), (1, 18)}
    # inward bark grooves only outside the free sectors (door 240..300 degrees, stair quadrant 0..90 degrees); own random stream, so the
    # roots below keep their old positions
    r2 = random.Random(2011)
    groove = groove_rings(rings, 1.6, lambda k: 2, allow={8, 9, 10, 11, 12, 13, 14, 15, 21, 22})      # constant shift: sides 10, 14 and 22 stay grooved on every ring
    bark_bands(p, rings, r2, groove=groove, skip=door, ao=ao)
    for _ in range(92):       # the plain bands used to draw one tint per face (4 bands x 24 sides - 4 door faces): same draws keep the roots where they were
        rng.uniform(0.97, 1.03)
    A0, B0, A1, B1 = rings[0][17], rings[0][19], rings[2][17], rings[2][19]
    # recess: back wall, jambs, ceiling, floor (hints sit on the solid side so the normals face the cavity)
    BX, BY, FZ = 3.4, -9.5, 0.35
    p0, p1, p2, p3 = Vector((-BX, BY, FZ)), Vector((BX, BY, FZ)), Vector((BX, BY, A1.z)), Vector((-BX, BY, A1.z))
    p.poly([p0, p1, p2, p3], DARK, (0, -5, 4), None, 0.85)
    p.poly([A0 + Vector((0, 0, FZ)), p0, p3, A1], DARK, (-9, -13, 4), None, 0.75)
    p.poly([B0 + Vector((0, 0, FZ)), p1, p2, B1], DARK, (9, -13, 4), None, 0.75)
    p.poly([A1, B1, p2, p3], DARK, (0, -13, 12), None, 0.7)
    p.poly([A0 + Vector((0, 0, FZ)), B0 + Vector((0, 0, FZ)), p1, p0], ("#6B4A2A", "#7C5632", "#3A2616"), (0, -14, -2), None, 0.95)
    # frame: jamb posts, lintel, gold leaf arch above
    out = Vector((0, -0.9, 0))
    beam(p, A0 + out, A1 + out, 0.85, WOOD_D)
    beam(p, B0 + out, B1 + out, 0.85, WOOD_D)
    beam(p, A1 + out + Vector((0, 0, 0.4)), B1 + out + Vector((0, 0, 0.4)), 0.8, WOOD)
    mid = (A1 + B1) / 2 + Vector((0, -1.6, 0))
    apex = mid + Vector((0, 0, 4.2))
    beam(p, A1 + out + Vector((0, 0, 1.2)), apex, 0.5, GOLD, taper=0.9)
    beam(p, B1 + out + Vector((0, 0, 1.2)), apex, 0.5, GOLD, taper=0.9)
    obox(p, apex + Vector((0, 0, 0.5)), (0.7, 0.5, 0.9), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
    # two steps in front
    box(p, -6.5, -25.2, 0.03, 6.5, -20.4, 0.4, IVORY_D)
    box(p, -5.0, -23.0, 0.4, 5.0, -20.4, 0.85, IVORY)
    # welcome lanterns on the frame
    for sgn, V in ((-1, A1), (1, B1)):
        lc = Vector((V.x * 1.12, V.y - 1.9, V.z - 0.9))
        beam(p, V + out + Vector((0, 0, -0.2)), lc + Vector((0, 0.5, 1.3)), 0.25, GOLD)
        box(p, lc.x - 0.9, lc.y - 0.9, lc.z - 1.3, lc.x + 0.9, lc.y + 0.9, lc.z - 1.1, GOLD)
        box(p, lc.x - 0.9, lc.y - 0.9, lc.z + 1.1, lc.x + 0.9, lc.y + 0.9, lc.z + 1.3, GOLD)
        box(b.neon, lc.x - 0.75, lc.y - 0.75, lc.z - 1.1, lc.x + 0.75, lc.y + 0.75, lc.z + 1.1, GLOW_GOLD)
        b.light(f"door-lantern-{'l' if sgn < 0 else 'r'}", (lc.x, lc.y, lc.z), LAMP_COLOR, 34)
    # moss patches around the foot (not at the door)
    for k in range(9):
        a = 18 + k * (324 / 8)
        if abs(((a - 270 + 180) % 360) - 180) < 32 or -5 < a < 95:
            continue
        ar = math.radians(a)
        rr = 20.4 - 0.3 * (k % 2)
        obox(p, Vector((math.cos(ar) * rr, math.sin(ar) * rr, 1.4)), (0.55, rng.uniform(1.6, 2.6), 1.3), rz(a), (MOSS, MOSS_D)[k % 2], tint=rng.uniform(0.95, 1.1), taper=0.8)
    plates(p, rng, 9.0, ROOT_H, 5, (BARK_L, BARK_D), ao=ao, avoid=(270, 38), rmid=TR + 0.1)
    # twisting roots (clear of the door); squares in section, centre line kept above the ground
    # roots leave the door sector (270 +- 30) and the stair quadrant (0..90, where a spiral stair starts) free
    angs = [a + rng.uniform(-4, 4) for a in (100, 134, 168, 202, 322, 346)]
    for i, a in enumerate(angs):
        ar = math.radians(a)
        d = Vector((math.cos(ar), math.sin(ar), 0))
        side = Vector((-d.y, d.x, 0))
        amp = rng.uniform(-5.5, 5.5)
        # 90..180 degrees lies under the second stair quarter (treads from z = 9): those roots stay below the treads
        r0 = 3.9 if a < 185 else 6.4
        hs = (4.0, 3.6, 2.6, 1.6) if a < 185 else (11, 8.5, 4.0, 1.6)
        path = bezier(d * 12.5 + Vector((0, 0, hs[0])), d * 17 + Vector((0, 0, hs[1])), d * 23 + Vector((0, 0, hs[2])), d * 30.0 + Vector((0, 0, hs[3])), 6)
        pts, rad = [], []
        for j, q in enumerate(path):
            t_ = j / 6
            q = q + side * amp * math.sin(t_ * math.pi)
            r_ = r0 + (1.4 - r0) * t_ ** 0.8
            q.z = max(q.z, r_ + 0.05)
            pts.append(q)
            rad.append(r_)
        sweep(p, pts, rad, (BARK_D, BARK)[i % 2], sides=4, ao=ao, tints=[rng.uniform(0.92, 1.08) for _ in pts])
        q4 = pts[4]
        if 100 <= math.degrees(math.atan2(q4.y, q4.x)) % 360 <= 340:       # keep the free sectors free
            obox(p, Vector((q4.x, q4.y, q4.z + rad[4] - 0.15)), (1.9, rad[4] * 0.9, 0.4), rz(a), (MOSS, MOSS_D)[i % 2], tint=r2.uniform(0.95, 1.1), taper=0.85)
    for i, a in enumerate((117, 151, 185, 222, 337)):
        a += rng.uniform(-3, 3)
        ar = math.radians(a)
        d = Vector((math.cos(ar), math.sin(ar), 0))
        side = Vector((-d.y, d.x, 0))
        pts = [d * 15 + Vector((0, 0, 5.5)), d * 19 + side * 1.2 + Vector((0, 0, 3.0)), d * 23 + side * 2.0 + Vector((0, 0, 1.6)), d * 27 + side * 0.8 + Vector((0, 0, 1.0))]
        k_ = 0.75 if a < 180 else 1.0
        sweep(p, [Vector((q.x, q.y, max(q.z * k_, r_ * k_ + 0.05))) for q, r_ in zip(pts, (3.0, 2.3, 1.7, 1.1))], [3.0 * k_, 2.3 * k_, 1.7 * k_, 1.1 * k_], BARK_L, sides=4, ao=ao)
    # knots on the foot, buttress ribs and low rootlets, all in the allowed sectors (105..235 and 305..355 degrees)
    for dg, z in ((126, 5.5), (214, 7.0), (330, 8.0)):
        bark_knot(p, rings, dg + r2.uniform(-4, 4), z, 3.4, out=0.9)
    for dg in (108, 142, 176, 232, 315):
        ar = math.radians(dg + r2.uniform(-3, 3))
        obox(p, Vector((math.cos(ar) * 14.8, math.sin(ar) * 14.8, 4.7)), (2.6, 1.8, 4.3), rz(math.degrees(ar)), BARK_HI, taper=0.45, ao=ao, tint=r2.uniform(0.97, 1.05))
    for i, a in enumerate((118, 152, 188, 214, 334)):
        a += r2.uniform(-3, 3)
        ar = math.radians(a)
        d = Vector((math.cos(ar), math.sin(ar), 0))
        side = Vector((-d.y, d.x, 0))
        sg = 1 if i % 2 else -1
        pts = [d * 20.5 + Vector((0, 0, 2.6)), d * 24.5 + side * sg * 1.2 + Vector((0, 0, 1.9)), d * 27.0 + side * sg * 2.2 + Vector((0, 0, 1.3)), d * 29.8 + side * sg * 3.0 + Vector((0, 0, 0.9))]
        sweep(p, [Vector((q.x, q.y, max(q.z, r_ + 0.05))) for q, r_ in zip(pts, (1.4, 1.1, 0.85, 0.6))], [1.4, 1.1, 0.85, 0.6], BARK_HI, sides=4, ao=ao)
    b.socket("top", "trunk-top", (0, 0, ROOT_H), axis="z")
    b.proxy("Hull", "trunk", [2 * TR, 2 * TR, ROOT_H], [0, 0, ROOT_H / 2])
    b.extra["collisionNote"] = "trunk-only hull proxy; the roots, moss and the door recess are visible but NOT collidable (CanCollide false); the door recess is decoration, not an interior"
    return b


def twisted_trunk(rng, sign):
    b = Build()
    p = b.body
    # widest point stays inside r = 15.7: the inner walking line of ring platforms and spiral stairs is at r = 16
    mids = [(14.4, 0.14 * sign, (0.5 * sign, 0.2), 0.6), (13.0, 0.30 * sign, (1.2 * sign, -0.4), 0.5), (14.3, 0.16 * sign, (0.4 * sign, -0.5), 0.6)]
    zs = [0, 4, 8, 12, 16, 20, 24, 28, SEG_H]
    rings = [trunk_ring(z, *ring_profile(z, mids, sign)) for z in zs]
    rings[0] = trunk_ring(0, *CANON[:1], *CANON[1:])           # canonical end rings: untouched, so stacked trunks meet without a seam
    rings[-1] = trunk_ring(SEG_H, *CANON[:1], *CANON[1:])
    # inward bark grooves on the same sides of every ring: continuous vertical ridges (no staggering)
    depth = 1.5 if sign > 0 else 1.3
    moved = groove_rings(rings, depth, lambda k: 0, lambda z: min(1.0, z / 4.0, (SEG_H - z) / 4.0))
    bark_bands(p, rings, rng, groove=moved, tcol=BARK_D)
    # knots, worn plates, moss patches and hanging vines sit on the surface; none reaches beyond CAP_MAX_R, none near the stack planes
    kz = [(11.0, 40), (21.5, 215)] if sign > 0 else [(10.0, 130), (22.0, 305)]
    for z, d in kz:
        bark_knot(p, rings, d + rng.uniform(-6, 6), z, rng.uniform(3.0, 3.8), cap=CAP_MAX_R)
    for k in range(4):
        surf_box(p, rings, rng.uniform(0, 360), rng.uniform(5.0, 27.0), 1.0, rng.uniform(2.6, 4.4), rng.uniform(4.0, 7.0), (BARK_L, BARK_D, BARK_PALE)[k % 3], out=0.6, cap=CAP_MAX_R, taper=0.85, tint=rng.uniform(0.95, 1.08))
    for z, d in (((8.0, 300), (19.0, 95), (25.5, 200), (14.5, 150)) if sign > 0 else ((6.5, 20), (17.0, 250), (24.0, 85), (12.0, 330))):
        moss_patch(p, rings, rng, d + rng.uniform(-8, 8), z, rng.uniform(3.4, 5.0), rng.uniform(2.4, 3.6), cap=CAP_MAX_R)
    for z, d in (((27.0, 345), (26.0, 120)) if sign > 0 else ((27.0, 165), (26.0, 60))):
        vine(p, rings, rng, d + rng.uniform(-6, 6), z, rng.uniform(9.0, 12.0), cap=CAP_MAX_R)
    b.socket("bottom", "trunk-bottom", (0, 0, 0), axis="z")
    b.socket("top", "trunk-top", (0, 0, SEG_H), axis="z")
    for k in range(0, SEG_H // GRID):
        b.socket(f"mount-{k * GRID}", "trunk-deck", (0, 0, k * GRID), axis="z", note="platforms, stairs and limbs mount on the 8 stud grid")
    b.proxy("Hull", "trunk", [2 * TR, 2 * TR, SEG_H], [0, 0, SEG_H / 2])
    return b


def build_trunk_a(rng):
    return twisted_trunk(rng, 1)


def build_trunk_b(rng):
    return twisted_trunk(rng, -1)


def build_fork_top(rng):
    b = Build()
    p = b.body
    zs = [(0, CANON[0], CANON[1], CANON[2], CANON[3]), (3, 15.0, 0.02, (0.15, 0.0), 0.8), (6, 15.2, 0.05, (0.3, 0.0), 0.9), (9, 15.1, 0.08, (0.15, 0.0), 0.8), (12, 15.0, 0.1, (0.0, 0.0), 0.7)]
    rings = [trunk_ring(z, r, yaw, off, rg) for z, r, yaw, off, rg in zs]
    moved = groove_rings(rings, 1.3, lambda k: 0, lambda z: min(1.0, z / 3.0))
    bark_bands(p, rings, rng, groove=moved, tcol=BARK_D)
    column(p, 0, 0, 11.0, FORK_H, 9.6, 9.0, 12, BARK_D)
    arms = []
    for k in range(3):
        a = math.radians(90 + 120 * k + 18)
        d = Vector((math.cos(a), math.sin(a), 0))
        pts = [d * 3 + Vector((0, 0, 7)), d * 8 + Vector((0, 0, 13)), d * 11 + Vector((0, 0, 19)), d * 11.6 + Vector((0, 0, FORK_H))]
        radii = [8.0, 7.4, 6.7, 6.3]
        pts, radii = refine(pts, radii, 1)
        grooved_sweep(p, pts, radii, (BARK, BARK_L, BARK_D)[k], rng, sides=8, rot=math.pi / 8, groove_sets=((2, 5), (3, 6)), depth=0.14)
        arms.append((a, d, pts, radii))
    # buttress ribs between the arms: wedges that taper upwards into the fork
    for k in range(3):
        a = 90 + 120 * k + 18 + 60
        ar = math.radians(a)
        obox(p, Vector((math.cos(ar) * 14.6, math.sin(ar) * 14.6, 6.0)), (1.5, 2.2, 4.0), rz(a), BARK_HI, taper=0.35, tint=rng.uniform(0.97, 1.05))
    # branch stubs with pale cut faces on the arms (kept inside the fork's measured reach)
    for k, (a, d, pts, radii) in enumerate(arms):
        for f_, side in ((2, 1), (4, -1)):
            q = pts[f_]
            tang = (pts[f_ + 1] - pts[f_ - 1]).normalized()
            out = Vector((-d.y, d.x, 0)) * side
            stub(p, q + out * (radii[f_] * 0.7), out * 0.8 + Vector((0, 0, 0.55)), 2.4, 1.15, rng)
    plates(p, rng, 0, 12, 4, (BARK_L, BARK_D))
    for z, dg in ((7.5, 110), (4.5, 232)):
        moss_patch(p, rings, rng, dg + rng.uniform(-6, 6), z, 3.6, 2.6, cap=15.6)
    b.socket("bottom", "trunk-bottom", (0, 0, 0), axis="z")
    b.socket("crown", "crown-mount", (0, 0, FORK_H), axis="z")
    b.proxy("Hull", "fork", [2 * 15.0, 2 * 15.0, FORK_H], [0, 0, FORK_H / 2])
    return b


def limb_details(p, rng, path, radii, side_sign=(1, -1), n_moss=3, z_cap=None):
    """Knots, moss on the sides and a hanging vine below a limb; nothing is placed on top."""
    for k, (f, sd) in enumerate(((0.28, 1), (0.52, -1), (0.76, 1))[:n_moss]):
        i = int(f * (len(path) - 1))
        q, r = path[i], radii[i]
        zc = q.z - 0.2
        if k == 0:
            box(p, q.x - 1.6, q.y + sd * (r * 0.78), zc - 1.4, q.x + 1.6, q.y + sd * (r * 0.78 + 1.0), zc + 1.4, BARK_HI, taper=0.85)
            box(p, q.x - 0.7, q.y + sd * (r * 0.78 + 0.95), zc - 0.6, q.x + 0.7, q.y + sd * (r * 0.78 + 1.2), zc + 0.7, DARK)
        else:
            box(p, q.x - 2.4, q.y + sd * (r * 0.8), zc - 1.0, q.x + 2.4, q.y + sd * (r * 0.8 + 0.7), zc + 1.0, MOSS, taper=0.9)
            box(p, q.x - 1.0, q.y + sd * (r * 0.8 + 0.1), zc - 2.0, q.x + 1.2, q.y + sd * (r * 0.8 + 0.6), zc - 1.0, MOSS_D, taper=0.9)


def build_limb_a(rng):
    b = Build()
    p = b.body
    L = LIMB_A_LEN
    tipz = LIMB_TIP_Z - LIMB_A_TIPR * math.cos(math.pi / 8)
    path = [Vector((6, 0, -1.5)), Vector((15, 1.0, 0.0)), Vector((25, 1.8, 1.9)), Vector((L - 10, -1.2, tipz)), Vector((L, 0, tipz))]
    radii = [5.4, 4.8, 4.0, 3.2, LIMB_A_TIPR]
    pts, rad = refine(path, radii, 1)
    grooved_sweep(p, pts, rad, BARK, rng, groove_sets=((2, 5), (3, 6)), depth=0.17, tints=[1.0, 0.95, 1.05, 1.0, 0.97, 1.03, 1.0, 1.0])
    limb_details(p, rng, pts, rad)
    # root-like collar and a pale cut stub below the limb root (underside only; the top stays where it was)
    stub(p, Vector((16.0, 0.0, -3.2)), (0.25, 0.1, -1.0), 3.0, 1.3, rng, BARK_D)
    # side twig with a knot, and bark plates
    # the twig stays below the deck and walkway that rest on this limb
    tw = [Vector((22, 2.2, 1.2)), Vector((27, 6.5, 2.6)), Vector((31, 11.0, 3.8))]
    sweep(p, tw, [1.9, 1.4, 1.0], BARK_L, sides=8, rot=math.pi / 8)
    for x in (12.0, 20.0, 30.0):
        obox(p, Vector((x, 0.0, 0.5 + rng.uniform(-0.3, 0.8))), (1.5, 5.0, 0.9), Matrix.Identity(3), BARK_D, taper=0.8)
    # a hanging vine from the underside of the limb
    vp = [Vector((34.0, 0.4, 0.4)), Vector((34.1, 0.5, -1.8)), Vector((34.0, 0.6, -4.0)), Vector((34.2, 0.6, -6.4))]
    sweep(p, vp, [0.3] * 4, VINE, sides=4, caps=(False, True))
    for i_, zz in enumerate((-2.8, -4.4)):
        obox(p, Vector((34.0 + (0.5 if i_ else -0.5), 0.5, zz)), (0.7, 0.3, 0.6), Matrix.Identity(3), VINE_L, taper=0.85)
    b.socket("mount", "trunk-mount", (0, 0, 0), axis="z")
    b.socket("tip", "support-tip", (L, 0, LIMB_TIP_Z), axis="z", note="carries a deck-32 support point")
    b.proxy("Box", "limb", [L, 8.0, 7.0], [L / 2, 0, 2.0])
    b.extra["collisionNote"] = "one box proxy along the limb (walkable by accident only); twig and plates are NOT collidable"
    return b


def build_limb_b(rng):
    b = Build()
    p = b.body
    L = LIMB_B_LEN
    path = [Vector((6, 0, -1)), Vector((18, -2.0, 4.0)), Vector((32, 2.5, 11.0)), Vector((L, 0, LIMB_B_RISE))]
    radii = [6.6, 5.4, 4.2, 3.3]
    pts, rad = refine(path, radii, 1)
    grooved_sweep(p, pts, rad, BARK, rng, groove_sets=((2, 5), (3, 6)), depth=0.17, tints=[1.0, 1.05, 0.95, 1.0, 1.02, 0.98])
    limb_details(p, rng, pts, rad)
    tw1 = [Vector((22, 0.5, 6)), Vector((26, -7.5, 13)), Vector((25, -12.5, 19))]
    tw2 = [Vector((30, 1.5, 9)), Vector((34, 8.5, 15)), Vector((33, 12.5, 21))]
    for tw, rr, cc in ((tw1, [2.6, 1.9, 1.3], BARK_L), (tw2, [2.4, 1.7, 1.2], BARK_D)):
        tp, tr_ = refine(tw, rr, 1)
        grooved_sweep(p, tp, tr_, cc, rng, groove_sets=((2, 5),), depth=0.16, cut=CUT)
    stub(p, Vector((20.0, -0.6, 2.6)), (0.2, 0.9, 0.3), 2.8, 1.3, rng)
    b.socket("mount", "trunk-mount", (0, 0, 0), axis="z")
    b.socket("crown", "crown-mount", (L, 0, LIMB_B_RISE + 0.8), axis="z")
    b.proxy("Box", "limb", [L, 10.0, 12.0], [L / 2, 0, 6.0])
    return b


def crown_layers(sc):
    # (z0, height, centre block, ring radius, count, block width, phase)
    return [(0, 7.5, 22, 18, 8, 17, 8), (5, 9, 26, 22, 9, 18, 24), (13, 9, 24, 18, 7, 16, 40), (20.5, 8, 18, 11, 5, 13, 60), (27, 6, 11, 5, 3, 8, 15)]


def make_crown(rng, scale, pals, accent=None, accent_n=0, hi=LEAF_HI, budget=1500, tufts=6):
    b = Build()
    p = b.body
    zmax = 34.0 * scale
    ao = ao_band(-1, zmax, 0.68)
    k = 0
    tops, gaps = [], []      # (x, y, z of the block top, width) for the light top leaves; (x, y, z, w, h) of gap fillers
    for z0, h, cen, rr, n, w, ph in crown_layers(scale):
        z0, h, cen, rr, w = z0 * scale, h * scale, cen * scale, rr * scale, w * scale
        block(p, 0, 0, z0, cen, cen, h, pals[k % len(pals)], rng, taper=0.97, yaw_deg=3, jit=0.1, ao=ao, tint=rng.uniform(0.95, 1.05))
        tops.append((0.0, 0.0, z0 + h, cen * 0.62))
        k += 1
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-7, 7))
            rd = rr * rng.uniform(0.94, 1.06)
            ww = w * rng.uniform(0.9, 1.1)
            zb, hb = z0 + rng.uniform(-0.6, 0.8) * scale, h * rng.uniform(0.9, 1.12)
            block(p, math.cos(a) * rd, math.sin(a) * rd, zb, ww, ww * rng.uniform(0.92, 1.06), hb,
                  pals[(k + i) % len(pals)], rng, taper=0.96, yaw_deg=5, jit=0.1, ao=ao, tint=rng.uniform(0.9, 1.1))
            tops.append((math.cos(a) * rd, math.sin(a) * rd, zb + hb, ww * 0.62))
            a2 = a + math.pi / n
            gaps.append((math.cos(a2) * rr * 0.97, math.sin(a2) * rr * 0.97, z0 + 0.35 * h, w * 0.72, h * 0.62))
            k += 1
    # outcrop blocks on the rim and the underside give the mass its lumpy silhouette
    for i in range(int(22 * scale + 2)):
        a = math.radians(rng.uniform(0, 360))
        rd = rng.uniform(21, 29) * scale
        ww = rng.uniform(5, 8) * scale
        z0 = rng.choice((-1.5, 2.0, 7.5, 12.5, 16.5)) * scale
        block(p, math.cos(a) * rd, math.sin(a) * rd, z0, ww, ww, rng.uniform(5, 8) * scale, pals[(k + i) % len(pals)], rng, taper=0.95, yaw_deg=8, jit=0.12, ao=ao,
              tint=rng.uniform(0.9, 1.1))
    if accent:
        for i in range(accent_n):
            a = math.radians(rng.uniform(0, 360))
            rd = rng.uniform(0, 25) * scale
            hz = zmax * (0.86 - 0.5 * rd / (28 * scale)) - rng.uniform(0, 3)
            s = rng.uniform(1.8, 3.2) * scale
            block(p, math.cos(a) * rd, math.sin(a) * rd, hz, s, s, s * 0.8, accent[i % len(accent)], rng, taper=0.9, yaw_deg=40, jit=0.05, tint=rng.uniform(1.0, 1.1))
    # denser, lighter leaf layer (own random stream: the blocks above stay exactly as before); everything stays inside the old outline,
    # budget-aware so lobes get fewer pieces: light top leaves first, then hanging tufts, then gap-filling shoulder cubes
    r2 = random.Random(int(scale * 1000) + len(pals))
    lo_z = p.bounds()[0].z
    room = int(budget * 0.97) - p.tris()
    n_caps = min(len(tops), max(0, int(room * 0.45) // 12))
    n_tuft = min(tufts, max(0, int(room * 0.12) // 12))
    n_fill = min(len(gaps), max(0, (room - 12 * (n_caps + n_tuft)) // 12))
    for ci, (x, y, zt, ww) in enumerate(sorted(tops, key=lambda t: -t[2])[:n_caps]):
        zt += ((ci * 7) % 23) * 0.011 * scale          # no two caps share one top plane
        wd = ww * r2.uniform(0.9, 1.1)
        block(p, x + r2.uniform(-1, 1) * scale, y + r2.uniform(-1, 1) * scale, zt - 0.5 * scale, wd, wd * r2.uniform(0.85, 1.05), 1.1 * scale * r2.uniform(0.9, 1.12), hi, r2, taper=0.8, yaw_deg=12, jit=0.08, tint=r2.uniform(1.0, 1.1))
    for i in range(n_tuft):
        a = math.radians(360 / max(n_tuft, 1) * i + r2.uniform(-15, 15))
        rd = r2.uniform(19, 25) * scale
        ww = r2.uniform(1.8, 2.6) * scale
        block(p, math.cos(a) * rd, math.sin(a) * rd, lo_z + 0.3, ww, ww, 3.4 * scale, pals[i % len(pals)], r2, taper=1.5, yaw_deg=20, jit=0.06, ao=ao, tint=r2.uniform(0.9, 1.0))
    for x, y, z, w, h in r2.sample(gaps, n_fill):
        wd = w * r2.uniform(0.9, 1.05)
        block(p, x, y, z, wd, wd, h, pals[(int(x * 7) + int(y * 3)) % len(pals)], r2, taper=0.95, yaw_deg=10, jit=0.1, ao=ao, tint=r2.uniform(0.95, 1.08))
    b.socket("base", "crown-base", (0, 0, 0), axis="z")
    return b


def build_crown_green(rng):
    return make_crown(rng, 1.0, LEAF, hi=LEAF_HI, budget=1500)


def build_crown_gold(rng):
    return make_crown(rng, 1.0, GOLDLEAF, accent=[LEAF[1]], accent_n=0, hi=GOLD_HI, budget=1500)


def build_crown_blossom(rng):
    return make_crown(rng, 1.0, BLOSSOM + [LEAF[0]], accent=[("#FFF2F8", "#FFFFFF", "#F0D8E4"), BLOSSOM[2]], accent_n=34, hi=BLOSSOM_HI, budget=1800)


def build_lobe_green(rng):
    return make_crown(rng, 0.62, LEAF, hi=LEAF_HI, budget=900, tufts=4)


def build_lobe_gold(rng):
    return make_crown(rng, 0.62, GOLDLEAF, hi=GOLD_HI, budget=900, tufts=4)


def build_lobe_blossom(rng):
    return make_crown(rng, 0.62, BLOSSOM + [LEAF[0]], accent=[("#FFF2F8", "#FFFFFF", "#F0D8E4")], accent_n=16, hi=BLOSSOM_HI, budget=1000, tufts=3)


# ------------------------------------------------------------------ helpers for platforms
def T(x=0.0, y=0.0, z=0.0, yaw=0.0):
    return Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(yaw), 4, "Z")


def apt(r, deg, z=0.0):
    a = math.radians(deg)
    return Vector((math.cos(a) * r, math.sin(a) * r, z))


def post(part, x, y, z0, h, yaw=0.0, w=0.9, cap=True, tall_finial=False):
    with part.at(T(x, y, z0, yaw)):
        box(part, -w / 2, -w / 2, 0, w / 2, w / 2, h, IVORY)
        if cap:
            box(part, -w * 0.6, -w * 0.6, h, w * 0.6, w * 0.6, h + 0.45, GOLD)
            if tall_finial:
                pyramid(part, 0, 0, h + 0.45, w * 0.55, h + 1.9, 4, GOLD, math.pi / 4)


def rail_panel(part, length, posts_every=4.0, gap_ends=False):
    """Railing along +X centred on the origin, walking surface at z = 0: posts, gold top rail, ivory mid rail, gold leaf."""
    n = int(round(length / posts_every))
    xs = [-length / 2 + i * posts_every for i in range(n + 1)]
    for x in xs:
        post(part, x, 0, 0, RAIL_H)
    beam(part, Vector((xs[0], 0, 3.65)), Vector((xs[-1], 0, 3.65)), 0.3, GOLD)
    beam(part, Vector((xs[0], 0, 1.9)), Vector((xs[-1], 0, 1.9)), 0.22, IVORY_D)
    for i in range(n):
        xc = (xs[i] + xs[i + 1]) / 2
        obox(part, Vector((xc, 0, 2.8)), (0.55, 0.12, 0.55), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
        beam(part, Vector((xc - 1.2, 0, 1.9)), Vector((xc - 1.2, 0, 3.65)), 0.1, GOLD)
        beam(part, Vector((xc + 1.2, 0, 1.9)), Vector((xc + 1.2, 0, 3.65)), 0.1, GOLD)


def sector(part, r0, r1, a0, a1, z0, z1, cols, tint=1.0, ao=None):
    bot = [apt(r0, a0, z0), apt(r1, a0, z0), apt(r1, a1, z0), apt(r0, a1, z0)]
    top = [apt(r0, a0, z1), apt(r1, a0, z1), apt(r1, a1, z1), apt(r0, a1, z1)]
    part.solid(bot, top, cols, tint=tint, ao=ao)


def giant_tree_items(name, x, y, z, n, yaw=0.0, crown="green", seed=1):
    """Items and joints of one giant tree: root base, n trunks, fork, top crown and two rings of limbs with crowns/lobes.
    Pure data (module id, position, yaw), shared by the scene layout and the preview."""
    P = "env-elfland-"
    r = random.Random(seed)
    items, joints = [], []
    items.append({"name": f"{name}.root", "id": P + "tree-root-base", "pos": [x, y, z], "yaw": yaw, "grounded": True})
    prev, pz = (f"{name}.root", "top"), z + ROOT_H
    trunk_z = []
    for i in range(n):
        nm = f"{name}.t{i}"
        items.append({"name": nm, "id": P + ("tree-trunk-a" if i % 2 == 0 else "tree-trunk-b"), "pos": [x, y, pz], "yaw": yaw})
        joints.append([prev[0], prev[1], nm, "bottom"])
        trunk_z.append(pz)
        prev, pz = (nm, "top"), pz + SEG_H
    items.append({"name": f"{name}.fork", "id": P + "tree-fork-top", "pos": [x, y, pz], "yaw": yaw})
    joints.append([prev[0], prev[1], f"{name}.fork", "bottom"])
    items.append({"name": f"{name}.crown", "id": P + f"tree-crown-{crown}", "pos": [x, y, pz + FORK_H], "yaw": r.uniform(0, 360)})
    joints.append([f"{name}.fork", "crown", f"{name}.crown", "base"])
    fork_z = pz
    lobes = ["green", "gold", "blossom", "green"]
    for ring_i, (dz, big) in enumerate(((48, True), (24, False))):
        zl = fork_z - dz
        ti = max(i for i in range(n) if trunk_z[i] <= zl)
        mount = int(round((zl - trunk_z[ti]) / GRID)) * GRID
        for k in range(4):
            ang = 90 * k + (22 if ring_i == 0 else 67) + r.uniform(-6, 6)
            ln = f"{name}.l{ring_i}{k}"
            items.append({"name": ln, "id": P + "tree-limb-b", "pos": [x, y, trunk_z[ti] + mount], "yaw": yaw + ang})
            joints.append([f"{name}.t{ti}", f"mount-{mount}", ln, "mount"])
            cid = P + ("tree-crown-" + crown if big and k % 2 == 0 else "tree-crown-lobe-" + lobes[(k + ring_i) % 4])
            if big and k % 2 == 0:
                cid = P + "tree-crown-" + ("green" if k == 0 else "gold")
            items.append({"name": ln + ".c", "id": cid, "pos": None, "yaw": r.uniform(0, 360), "onLimb": ln})
            joints.append([ln, "crown", ln + ".c", "base"])
    return items, joints


# ------------------------------------------------------------------ b) platforms
def build_ring_quarter(rng):
    b = Build()
    p = b.body
    edges = [RING_IN - 1.0, 17.0, 21.5, RING_OUT - 0.9]
    nseg = int(90 / RING_SEG)
    for s in range(nseg):
        a0, a1 = s * RING_SEG, (s + 1) * RING_SEG
        for i in range(3):
            sector(p, edges[i], edges[i + 1], a0, a1, -DECK_T, 0.0, (WOOD_D, (WOOD, WOOD_L)[(s + i) % 2], WOOD_D), tint=rng.uniform(0.97, 1.04))
        in_gap = GAP_A0 <= a0 and a1 <= GAP_A1
        sector(p, RING_OUT - 0.9, RING_OUT, a0, a1, -2.6, 0.0 if in_gap else 0.4, (IVORY, GOLD if in_gap else IVORY, IVORY_D))
        sector(p, RING_OUT, RING_OUT + 0.25, a0, a1, -1.2, -0.2, GOLD)
    for a in (15, 45, 75):                                 # wooden knees under the deck
        beam(p, apt(14.2, a, -4.4), apt(23.0, a, -1.3), 0.55, WOOD_D)
        sector(p, 21.0, 24.0, a - 1.2, a + 1.2, -2.0, -1.5, IVORY_D)
    posts = [0, 15, 30, 60, 75, 90]
    for a in posts:
        q = apt(POST_R, a)
        post(p, q.x, q.y, 0, RAIL_H, a + 90, tall_finial=a in (30, 60))
    for a0, a1 in ((0, 15), (15, 30), (60, 75), (75, 90)):
        for z, hw, cols in ((3.65, 0.3, GOLD), (1.9, 0.22, IVORY_D)):
            beam(p, apt(POST_R, a0, z), apt(POST_R, a1, z), hw, cols)
        q = apt(POST_R, (a0 + a1) / 2, 2.8)
        obox(p, q, (0.55, 0.12, 0.55), rz((a0 + a1) / 2 + 90) @ Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
    b.socket("mount", "trunk-mount", (0, 0, 0), axis="z")
    b.socket("start", "ring-start", (RING_MID, 0, 0), yaw=270)
    b.socket("end", "ring-end", (0, RING_MID, 0), yaw=180)
    c = apt(RING_OUT, 45)
    b.socket("out", "walk-end", (c.x, c.y, 0), yaw=45, note="bridge, walkway or deck mounts here; the railing is open between 30 and 60 degrees")
    g = apt(POST_R, 45)
    b.socket("gate", "gate-mount", (g.x, g.y, 0), yaw=135, note="railing-gate closes the opening")
    b.walkpath("ring", "flat", [apt(RING_MID, a) for a in [0.5, *range(2, 89, 4), 89.5]], RING_W - 3.0)
    for a in (15, 45, 75):
        b.proxy("Box", f"deck-{a}", [RING_OUT - RING_IN + 1.0, 2 * RING_OUT * math.sin(math.radians(15)), DECK_T],
                [(RING_OUT + RING_IN - 1.0) / 2 * math.cos(math.radians(a)), (RING_OUT + RING_IN - 1.0) / 2 * math.sin(math.radians(a)), -DECK_T / 2], yaw=a, walkable=True)
    return b


def deck_common(b, rng, s, gap):
    """Square deck, walking surface z = 0. gap = half width of the curb opening on every edge (0 = no curb at all)."""
    p = b.body
    h = s / 2
    for i in range(int(s / 2)):                           # planks end at the fascia, never flush inside it
        y0, y1 = max(-h + 2 * i, -h + 0.9), min(-h + 2 * i + 2, h - 0.9)
        box(p, -h + 0.9, y0, -DECK_T, h - 0.9, y1, 0.0, (WOOD_D, (WOOD, WOOD_L)[i % 2], WOOD_D), tint=rng.uniform(0.97, 1.04))
    t = 0.9

    def edge(x0, y0, x1, y1, flush):
        if x1 - x0 > 0.01 and y1 - y0 > 0.01:
            box(p, x0, y0, -2.6, x1, y1, 0.0 if flush else 0.4, (IVORY, GOLD if flush else IVORY, IVORY_D))
    for sgn in (-1, 1):
        ya, yb = (-h, -h + t) if sgn < 0 else (h - t, h)
        xa, xb = (-h, -h + t) if sgn < 0 else (h - t, h)
        if gap > 0:
            edge(-h, ya, -gap, yb, False)
            edge(gap, ya, h, yb, False)
            edge(-gap, ya, gap, yb, True)
            edge(xa, -h + t, xb, -gap, False)
            edge(xa, gap, xb, h - t, False)
            edge(xa, -gap, xb, gap, True)
        else:
            edge(-h, ya, h, yb, True)
            edge(xa, -h + t, xb, h - t, True)
    box(p, -h - 0.25, -h - 0.25, -2.4, h + 0.25, h + 0.25, -1.7, GOLD)
    # pylon under the deck: inverted frustum, gold collar
    k = 0.4 if s < 20 else 0.3
    p.solid(rect(0, 0, -2.6, h * 0.85, h * 0.85), rect(0, 0, -2.6 - s * 0.3, h * k * 0.5, h * k * 0.5), (IVORY_D, IVORY_D, IVORY_D), tint=0.95)
    box(p, -h * 0.85 - 0.2, -h * 0.85 - 0.2, -3.5, h * 0.85 + 0.2, h * 0.85 + 0.2, -2.6, GOLD)
    for name, (x, y, yaw) in (("s", (0, -h, 270)), ("e", (h, 0, 0)), ("n", (0, h, 90)), ("w", (-h, 0, 180))):
        b.socket(f"walk-{name}", "walk-end", (x, y, 0), yaw=yaw)
    return h


def deck_rail_sockets(b, s, sizes):
    h = s / 2 - 0.6
    edges = {"s": ((0, -h), (1, 0), 0), "n": ((0, h), (1, 0), 0), "e": ((h, 0), (0, 1), 90), "w": ((-h, 0), (0, 1), 90)}
    for en, ((cx, cy), (tx, ty), yaw) in edges.items():
        for size, offs in sizes:
            for o in offs:
                b.socket(f"rail{size}-{en}{o:+g}", f"rail-mount-{size}", (cx + tx * o, cy + ty * o, 0), yaw=yaw, axis="line")


def build_deck16(rng):
    b = Build()
    deck_common(b, rng, DECK16, 0.0)
    deck_rail_sockets(b, DECK16, [(16, [0]), (8, [-4, 4])])
    b.walkpath("deck", "flat", [(x, 0) for x in range(-6, 7, 2)], DECK16 - 2)
    b.proxy("Box", "deck", [DECK16, DECK16, DECK_T], [0, 0, -DECK_T / 2], walkable=True)
    return b


def build_deck32(rng):
    b = Build()
    h = deck_common(b, rng, DECK32, 8.0)
    p = b.body
    n = 6
    ph = PAD / 2
    for i in range(n):
        for j in range(n):
            c = (IVORY, IVORY_D)[(i + j) % 2]
            x0, y0 = -ph + i * PAD / n, -ph + j * PAD / n
            box(p, x0, y0, 0.0, x0 + PAD / n, y0 + PAD / n, 0.08, c)
    for (x0, y0, x1, y1) in ((-ph, -ph, ph, -ph + 0.6), (-ph, ph - 0.6, ph, ph), (-ph, -ph + 0.6, -ph + 0.6, ph - 0.6), (ph - 0.6, -ph + 0.6, ph, ph - 0.6)):
        box(p, x0, y0, 0.08, x1, y1, 0.14, GOLD)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box(p, sx * (ph - 1.2) - 0.7, sy * (ph - 1.2) - 0.7, 0.08, sx * (ph - 1.2) + 0.7, sy * (ph - 1.2) + 0.7, 0.2, GOLD)
    deck_rail_sockets(b, DECK32, [(16, [-8, 8]), (8, [-12, -4, 4, 12])])
    b.socket("pad", "housePad", (0, 0, 0.14), axis="z", sizeStuds=[PAD, PAD], note="flat 24 x 24 stud pad for another team's house; the floor sits on the gold outline")
    for sx in (-1, 1):
        b.socket("support" + ("L" if sx < 0 else "R"), "deck-support", (sx * DECK_SUP[0], DECK_SUP[1], -DECK_T), axis="z", note="rests on a limb-a or bracket support-tip")
    b.walkpath("deck", "flat", [(0, y) for y in range(-12, 13, 4)], DECK32 - 6)
    b.proxy("Box", "deck", [DECK32, DECK32, DECK_T], [0, 0, -DECK_T / 2], walkable=True)
    return b


def build_railing(length):
    def fn(rng):
        b = Build()
        with b.body.at(Matrix.Identity(4)):
            rail_panel(b.body, length)
        b.socket("mount", f"rail-mount-{int(length)}", (0, 0, 0), axis="line")
        b.socket("end-l", "rail-end", (-length / 2, 0, 0), yaw=180)
        b.socket("end-r", "rail-end", (length / 2, 0, 0), yaw=0)
        return b
    return fn


def build_gate(rng):
    b = Build()
    p = b.body
    w = GATE_W
    for sx in (-1, 1):
        post(p, sx * w / 2, 0, 0, 7.2, w=1.3, tall_finial=True)
        # open gate leaf lying along the post, swung outward (+Y)
        x = sx * (w / 2 - 1.2)
        box(p, x - 0.2, 0.5, 0.4, x + 0.2, 5.6, 3.9, IVORY)
        box(p, x - 0.25, 0.44, 3.6, x + 0.25, 5.66, 3.95, GOLD)
        for yy in (1.7, 2.9, 4.1):
            box(p, x - 0.22, yy, 0.8, x + 0.22, yy + 0.18, 3.5, GOLD)
    a0, a1 = Vector((-w / 2, 0, 7.2)), Vector((w / 2, 0, 7.2))
    apex = Vector((0, 0, 10.2))
    beam(p, a0, apex, 0.45, GOLD)
    beam(p, a1, apex, 0.43, GOLD)
    beam(p, a0 + Vector((0, 0, -0.5)), a1 + Vector((0, 0, -0.5)), 0.3, IVORY_D)
    obox(p, Vector((0, 0, 8.6)), (0.9, 0.25, 0.9), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
    b.socket("mount", "gate-mount", (0, 0, 0), yaw=0, axis="line")
    b.walkpath("passage", "clearance", [(0, -2), (0, 2)], w - 3.0, minHeadroom=5.5)
    return b


def build_bracket(rng):
    b = Build()
    p = b.body
    L, H = 14.0, LIMB_TIP_Z
    path = bezier((0, 0, 0), (8, 0, 0.4), (12.5, 0, 2.6), (L, 0, H - 0.8), 6)
    sweep(p, path, [1.5, 1.4, 1.25, 1.1, 1.0, 0.95, 0.9], WOOD_D, sides=4, tints=[1.0, 0.95, 1.05, 1.0, 1.05, 1.0])
    box(p, -0.8, -2.6, -3.4, 0.2, 2.6, 3.4, IVORY)
    box(p, -0.9, -2.8, 3.0, 0.3, 2.8, 3.5, GOLD)
    box(p, L - 3.0, -2.2, H - 0.7, L + 2.5, 2.2, H, IVORY)
    obox(p, Vector((8.5, 0, 1.6)), (0.5, 0.15, 0.5), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
    b.socket("mount", "trunk-mount", (0, 0, 0), axis="z")
    b.socket("tip", "support-tip", (L, 0, H), axis="z")
    return b


# ------------------------------------------------------------------ c) walkways
def rail_y(part, x, length):
    """Railing along Y at lateral position x."""
    with part.at(T(x, 0, 0, 90)):
        rail_panel(part, length)


def build_walk16(rng):
    b = Build()
    p = b.body
    L, W = 16.0, WALK16_W
    for i in range(16):
        box(p, -W / 2, -8 + i, -1.0, W / 2, -7 + i, 0.0, (WOOD_D, (WOOD, WOOD_L)[i % 2], WOOD_D), tint=rng.uniform(0.97, 1.04))
    for sx in (-1, 1):
        x0, x1 = (W / 2, W / 2 + 1.2) if sx > 0 else (-W / 2 - 1.2, -W / 2)
        box(p, x0, -8, -2.6, x1, 8, 0.25, IVORY)
        gx = x1 if sx > 0 else x0
        box(p, gx - (0 if sx > 0 else 0.25), -8, -1.8, gx + (0.25 if sx > 0 else 0), 8, -1.0, GOLD)
        rail_y(p, sx * (W / 2 + 0.6), L)
    for y in (-5.0, 5.0):
        beam(p, Vector((-W / 2 + 0.5, y, -1.0)), Vector((W / 2 - 0.5, y, -1.0)), 0.55, WOOD_D)
    b.socket("s", "walk-end", (0, -8, 0), yaw=270)
    b.socket("n", "walk-end", (0, 8, 0), yaw=90)
    b.walkpath("walkway", "flat", [(0, y) for y in range(-7, 8)], W)
    b.proxy("Box", "deck", [W, L, 1.2], [0, 0, -0.6], walkable=True)
    return b


def arch_z(y):
    return ARCH_H * (1 - (y / (BRIDGE_L / 2)) ** 2)


def build_bridge_arch(rng):
    b = Build()
    p = b.body
    N, W = 8, BRIDGE_W
    ys = [-BRIDGE_L / 2 + BRIDGE_L / N * i for i in range(N + 1)]
    th = lambda y: 1.6 + 2.4 * (1 - (y / (BRIDGE_L / 2)) ** 2)
    for i in range(N):
        y0, y1 = ys[i], ys[i + 1]
        z0, z1 = arch_z(y0), arch_z(y1)
        top = [Vector((-W / 2, y0, z0)), Vector((W / 2, y0, z0)), Vector((W / 2, y1, z1)), Vector((-W / 2, y1, z1))]
        bot = [Vector((v.x, v.y, v.z - th(v.y))) for v in top]
        p.solid(bot, top, (IVORY, IVORY_D if i % 2 else IVORY, IVORY_D), tint=1.0)
        p.poly([Vector((-0.5, y0, z0 + 0.03)), Vector((0.5, y0, z0 + 0.03)), Vector((0.5, y1, z1 + 0.03)), Vector((-0.5, y1, z1 + 0.03))], GOLD, Vector((0, (y0 + y1) / 2, z0 - 2)))
        for sx in (-1, 1):
            xa, xb = (W / 2, W / 2 + 1.2) if sx > 0 else (-W / 2 - 1.2, -W / 2)
            pb = [Vector((xa, y0, z0)), Vector((xb, y0, z0)), Vector((xb, y1, z1)), Vector((xa, y1, z1))]
            pt = [Vector((v.x, v.y, v.z + 3.2)) for v in pb]
            p.solid(pb, pt, (IVORY, IVORY, IVORY_D))
            p.solid([Vector((v.x + (0.15 if sx > 0 else -0.15) * (1 if v.x == xb else -1) * 0 + (0.15 if v.x == xb and sx > 0 else -0.15 if v.x == xa and sx < 0 else 0), v.y, v.z + 3.2)) for v in pb],
                    [Vector((v.x + (0.15 if v.x == xb and sx > 0 else -0.15 if v.x == xa and sx < 0 else 0), v.y, v.z + 3.7)) for v in pb], (GOLD, GOLD, GOLD))
            ym, zm = (y0 + y1) / 2, (z0 + z1) / 2 + 1.5
            xo = xb + 0.06 if sx > 0 else xa - 0.06
            d = 1.0
            p.poly([Vector((xo, ym, zm + d)), Vector((xo, ym + d * 0.7, zm)), Vector((xo, ym, zm - d)), Vector((xo, ym - d * 0.7, zm))], GOLD, Vector((xo - sx, ym, zm)))
    for sx in (-1, 1):
        for y in (-16.0, -8.0, 0.0, 8.0, 16.0):
            if abs(y) == 16.0:
                post(p, sx * (W / 2 + 0.6), y - (0.0 if y < 0 else 0.0), arch_z(y), 5.0, w=1.9, tall_finial=True)
            else:
                post(p, sx * (W / 2 + 0.6), y, arch_z(y) + 0.0, 4.4, w=1.6, tall_finial=True)
        pts = [Vector((sx * (W / 2 + 0.6 + 0.0), y, -th(y) + arch_z(y) - 0.2)) for y in ys]
        sweep(p, [Vector((sx * (W / 2 + 0.35), y, arch_z(y) - th(y) - 0.1)) for y in ys], [0.33] * len(ys), GOLD, sides=4)
    b.socket("s", "walk-end", (0, -BRIDGE_L / 2, 0), yaw=270)
    b.socket("n", "walk-end", (0, BRIDGE_L / 2, 0), yaw=90)
    b.walkpath("bridge", "ramp", [(0, y / 2) for y in range(-31, 32)], BRIDGE_W - 1.0, maxSlopeDeg=40)
    ang = math.degrees(math.atan2(ARCH_H, BRIDGE_L / 2))
    for sgn in (-1, 1):
        b.proxy("Box", "span-" + ("a" if sgn < 0 else "b"), [BRIDGE_W, math.hypot(BRIDGE_L / 2, ARCH_H), 1.6], [0, sgn * BRIDGE_L / 4, ARCH_H / 2 - 0.8], rotX=-sgn * ang, walkable=True)
    return b


def rope_z(y):
    return -SAG * (1 - (y / (BRIDGE_L / 2)) ** 2)


def build_bridge_rope(rng):
    b = Build()
    p = b.body
    N = 20
    W = ROPE_W
    L = BRIDGE_L
    ys = [-L / 2 + L / N * i for i in range(N + 1)]
    for i in range(N):
        y0, y1 = ys[i], ys[i + 1]
        top = [Vector((-W / 2, y0, rope_z(y0))), Vector((W / 2, y0, rope_z(y0))), Vector((W / 2, y1, rope_z(y1))), Vector((-W / 2, y1, rope_z(y1)))]
        bot = [Vector((v.x, v.y, v.z - 0.8)) for v in top]
        p.solid(bot, top, (WOOD_D, (WOOD, WOOD_L, WOOD)[i % 3], WOOD_D), tint=rng.uniform(0.96, 1.05))
    for sx in (-1, 1):
        x = sx * (W / 2 + 0.1)
        sweep(p, [Vector((x, y, rope_z(y) + 3.7)) for y in ys[::2]], [0.3] * 11, ROPE, sides=4)
        sweep(p, [Vector((x, y, rope_z(y) - 0.2)) for y in ys[::2]], [0.42] * 11, ROPE, sides=4)
        for y in ys[2::4]:
            beam(p, Vector((x, y, rope_z(y) - 0.1)), Vector((x, y, rope_z(y) + 3.7)), 0.11, ROPE)
        for k, y in enumerate(ys[3:-3:3]):
            block(p, x + sx * 0.1, y, rope_z(y) + 3.2, rng.uniform(1.6, 2.4), 1.4, rng.uniform(1.0, 1.6), LEAF[k % 4], rng, taper=0.9, yaw_deg=25, jit=0.04)
        for y in (-L / 2, L / 2):
            with p.at(T(x, y, rope_z(y), 0)):
                box(p, -0.85, -0.85, -0.8, 0.85, 0.85, 6.0, WOOD_D)
                box(p, -1.0, -1.0, 6.0, 1.0, 1.0, 6.5, GOLD)
    b.socket("s", "walk-end", (0, -L / 2, 0), yaw=270)
    b.socket("n", "walk-end", (0, L / 2, 0), yaw=90)
    b.walkpath("bridge", "ramp", [(0, y / 2) for y in range(-31, 32)], W, maxSlopeDeg=40, gapTolerance=0.3)
    ang = math.degrees(math.atan2(SAG, L / 2))
    for sgn in (-1, 1):
        b.proxy("Box", "span-" + ("a" if sgn < 0 else "b"), [W, math.hypot(L / 2, SAG), 0.8], [0, sgn * L / 4, -SAG / 2 - 0.4], rotX=sgn * ang, walkable=True)
    return b


# ------------------------------------------------------------------ d) stairs
def build_stair_straight(rng):
    b = Build()
    p = b.body
    W = STAIR_W
    for k in range(STEP_N):
        z = (k + 1) * STEP_RISE
        y0 = k * STAIR_RUN
        box(p, -W / 2, y0, z - STEP_UNDER, W / 2, y0 + STAIR_RUN, z, (IVORY, (WOOD, WOOD_L)[k % 2], IVORY_D), tint=rng.uniform(0.97, 1.04))
        box(p, -W / 2 - 0.03, y0 - 0.1, z - 0.18, W / 2 + 0.03, y0 + 0.25, z + 0.01, GOLD)
    run = STAIR_RUN * STEP_N
    top = STEP_N * STEP_RISE
    for sx in (-1, 1):
        x = sx * (W / 2 + 0.6)
        beam(p, Vector((x, 0, -0.3)), Vector((x, run, top - 0.3)), 0.6, IVORY, taper=1.0)
        beam(p, Vector((x, 0, 3.6 + STEP_RISE / 2)), Vector((x, run, top + 3.6 + STEP_RISE / 2)), 0.3, GOLD)
        beam(p, Vector((x, 0, 1.9 + STEP_RISE / 2)), Vector((x, run, top + 1.9 + STEP_RISE / 2)), 0.2, IVORY_D)
        for k in (0, 2, 4, 6, 7):
            yy = k * STAIR_RUN + STAIR_RUN / 2
            z = (k + 1) * STEP_RISE
            with p.at(T(x, yy, z, 0)):
                box(p, -0.45, -0.45, 0, 0.45, 0.45, 3.9, IVORY)
                box(p, -0.55, -0.55, 3.9, 0.55, 0.55, 4.35, GOLD)
    b.socket("bottom", "walk-end", (0, 0, 0), yaw=270)
    b.socket("top", "walk-end", (0, run, top), yaw=90)
    b.walkpath("stair", "stair", [(0, y / 4) for y in range(1, int(run * 4))], W, maxRise=1.0, steps=STEP_N, z0=STEP_RISE)
    b.proxy("Wedge", "ramp", [W, run, top], [0, run / 2, top / 2], walkable=True)
    b.extra["collisionNote"] = "one Wedge proxy under the treads (slope %.1f degrees); railings are NOT collidable" % math.degrees(math.atan2(top, run))
    b.extra["stair"] = {"steps": STEP_N, "riseStuds": STEP_RISE, "treadDepthStuds": STAIR_RUN, "widthStuds": W, "slopeDeg": round(math.degrees(math.atan2(STEP_RISE, STAIR_RUN)), 2),
                        "totalRiseStuds": STEP_N * STEP_RISE}
    return b


def build_stair_spiral(rng):
    b = Build()
    p = b.body
    da = 90.0 / STEP_N
    rin = RING_IN - 1.0
    rout = RING_OUT - 0.9
    for k in range(STEP_N):
        a0, a1 = k * da, (k + 1) * da
        z = (k + 1) * STEP_RISE
        sector(p, rin, rout, a0 + 0.3, a1, z - STEP_UNDER, z, (IVORY, (WOOD, WOOD_L)[k % 2], IVORY_D), tint=rng.uniform(0.97, 1.04))
        sector(p, 14.2, rout, a0, a0 + 1.6, z - 0.18, z + 0.01, GOLD)
        sector(p, rout, RING_OUT, a0, a1, z - STEP_UNDER - 0.7, z - 0.03, (IVORY, IVORY, IVORY_D))
        sector(p, RING_OUT, RING_OUT + 0.25, a0, a1, z - 1.6, z - 0.4, GOLD)
        b.proxy("Box", f"step-{k}", [RING_OUT - rin, 2 * RING_OUT * math.sin(math.radians(da / 2)), STEP_UNDER],
                [(RING_OUT + rin) / 2 * math.cos(math.radians((a0 + a1) / 2)), (RING_OUT + rin) / 2 * math.sin(math.radians((a0 + a1) / 2)), z - STEP_UNDER / 2],
                yaw=(a0 + a1) / 2, walkable=True)
    posts = [(0.0, 0.0)] + [((k + 0.5) * da, (k + 1) * STEP_RISE) for k in range(STEP_N)] + [(90.0, STEP_N * STEP_RISE)]
    for a, z in posts:
        q = apt(POST_R, a)
        post(p, q.x, q.y, z, RAIL_H, a + 90)
    for h_, hw, cols in ((3.65, 0.3, GOLD), (1.9, 0.22, IVORY_D)):
        pts = [apt(POST_R, a, z + h_) for a, z in posts]
        sweep(p, pts, [hw] * len(pts), cols, sides=4)
    b.socket("start", "ring-start", (RING_MID, 0, 0), yaw=270)
    b.socket("end", "ring-end", (0, RING_MID, STEP_N * STEP_RISE), yaw=180)
    b.socket("mount", "trunk-mount", (0, 0, 0), axis="z")
    b.walkpath("spiral", "stair", [apt(RING_MID, a) for a in [1 + i * 0.5 for i in range(0, 177)]], RING_W - 3.0, maxRise=1.0, steps=STEP_N, z0=STEP_RISE)
    b.extra["collisionNote"] = "eight box proxies, one per step (stepped, walkable); railings are NOT collidable"
    tread_in = math.radians(da) * rin
    b.extra["stair"] = {"steps": STEP_N, "riseStuds": STEP_RISE, "treadDepthStuds": round(tread_in, 3), "widthStuds": RING_W, "slopeDeg": round(math.degrees(math.atan2(STEP_RISE, tread_in)), 2),
                        "totalRiseStuds": STEP_N * STEP_RISE, "note": "tread depth and slope are given at the inner edge (steepest); at the walking line they are %.2f studs and %.1f degrees" % (math.radians(da) * RING_MID, math.degrees(math.atan2(STEP_RISE, math.radians(da) * RING_MID)))}
    return b

# ------------------------------------------------------------------ e) roots and water
def root_path(rng, pts_xy, rad0, rad1, n=7, z_scale=0.6, wob=0.0):
    """Path of a ground root through 2D waypoints (bezier-smoothed), half buried."""
    pts = [Vector((x, y, 0)) for x, y in pts_xy]
    path = []
    for i in range(len(pts) - 1):
        a, c = pts[i], pts[i + 1]
        path.extend(bezier(a, a + (c - a) * 0.33, a + (c - a) * 0.66, c, 2)[:-1])
    path.append(pts[-1])
    return path


def build_root_arch(rng):
    b = Build()
    p = b.body
    ao = ao_ground(0.2, 3.0)
    for i, (yo, ph) in enumerate(((-3.6, 0.0), (0.0, 2.1), (3.6, 4.2))):
        pts, rad = [], []
        m = 12
        for j in range(m + 1):
            t = j / m
            x = -20 + 40 * t
            # arch: a flat-topped parabola, steeper legs
            z = 22.5 * (1 - abs((x / 20)) ** 2.6) + 0.0
            y = 3.2 * math.sin(2 * math.pi * t + ph) * (0.6 + 0.4 * math.sin(math.pi * t))
            r = 4.4 - 1.5 * math.sin(math.pi * t) ** 0.8 + (0.0)
            pts.append(Vector((x, y + yo * 0.4, max(z, r + 0.05))))
            rad.append(r)
        sweep(p, pts, rad, (BARK, BARK_L, BARK_D)[i], sides=4, ao=ao, tints=[rng.uniform(0.93, 1.07) for _ in pts])
    for sx in (-1, 1):                              # ground spurs that spread outwards
        for k, ya in enumerate((-9.5, -4.5, 4.5, 9.5)):
            pts = [Vector((sx * 17.0, ya * 0.35, 6.0)), Vector((sx * 20.5, ya * 0.7, 2.5)), Vector((sx * 24.0, ya, 1.3)), Vector((sx * 27.0, ya * 1.15, 1.0))]
            sweep(p, pts, [3.0, 2.2, 1.6, 1.0], BARK_D if k % 2 else BARK, sides=4, ao=ao)
    for k in range(7):                              # moss on top
        x = -12 + 4 * k
        zt = 22.5 * (1 - abs(x / 20) ** 2.6) + 3.4
        block(p, x, rng.uniform(-1, 1), zt - 0.6, rng.uniform(3.6, 5.0), rng.uniform(4.0, 6.0), 1.6, (MOSS, MOSS_D)[k % 2], rng, taper=0.85, yaw_deg=8, jit=0.05)
    for k, x in enumerate((-9.0, -3.0, 4.0, 10.5)):  # hanging vines
        zt = 22.5 * (1 - abs(x / 20) ** 2.6) - 3.0
        n = 5 + k % 2
        sweep(p, [Vector((x + 0.3 * math.sin(i), -2.0 + 0.3 * i % 1, zt - 2.6 * i)) for i in range(n)], [0.3] * n, MOSS_D, sides=4)
        for i in range(1, n):
            block(p, x + 0.35, -2.0, zt - 2.6 * i, 1.6, 0.4, 1.2, LEAF[(i + k) % 4], rng, taper=0.9, yaw_deg=30, jit=0.03)
    for sx in (-1, 1):
        b.proxy("Hull", "leg-" + ("l" if sx < 0 else "r"), [11.0, 16.0, 22.0], [sx * 17.0, 0, 11.0])
    b.walkpath("under", "clearance", [(0, y) for y in range(-10, 11, 2)], 14.0, minHeadroom=12.0)
    b.extra["collisionNote"] = "two leg hull proxies only; the opening (14 studs wide, 12+ high) stays free to walk under; moss and vines are NOT collidable"
    return b


def build_root_ground(seed_paths):
    def fn(rng):
        b = Build()
        p = b.body
        ao = ao_ground(0.2, 1.6)
        for i, (pts_xy, r0, r1) in enumerate(seed_paths):
            path = root_path(rng, pts_xy, r0, r1)
            rad = [r0 + (r1 - r0) * j / (len(path) - 1) for j in range(len(path))]
            path = [Vector((q.x, q.y, rad[j] * 0.55)) for j, q in enumerate(path)]
            sweep(p, path, rad, (BARK, BARK_D, BARK_L)[i % 3], sides=4, ao=ao, tints=[rng.uniform(0.92, 1.08) for _ in path])
            for j in range(1, len(path) - 1, 2):
                q = path[j]
                block(p, q.x, q.y, q.z + rad[j] * 0.8, rad[j] * 1.5, rad[j] * 1.4, 0.8, (MOSS, MOSS_D)[j % 2], rng, taper=0.85, yaw_deg=20, jit=0.03)
        b.extra["collisionNote"] = "no collision: CanCollide false, roots are ankle high decoration"
        return b
    return fn


def build_root_curtain(rng):
    b = Build()
    p = b.body
    ao = ao_ground(0.25, 5.0)
    W, H = 32.0, 24.0
    box(p, -W / 2, 0.2, 0, W / 2, 1.2, H + 1.5, ("#4B3A28", "#5B4631", "#2C2218"), tint=0.85)       # dark backing against the cliff
    xs = [-14.5, -10.5, -6.0, -2.0, 2.5, 6.5, 11.0, 14.5]
    for i, x in enumerate(xs):
        top = Vector((x, 2.0, H - 1.0))
        pts = [top, Vector((x + rng.uniform(-1, 1), 0.2 - 1.2, H * 0.7)), Vector((x + rng.uniform(-1.5, 1.5), -2.0, H * 0.4)), Vector((x + rng.uniform(-2, 2), -3.6, 6.0)),
               Vector((x + rng.uniform(-2, 2) + (1 if x > 0 else -1) * 1.2, -4.8, 2.4))]
        sweep(p, pts, [2.2, 2.0, 2.2, 2.6, 3.2], (BARK, BARK_D, BARK_L)[i % 3], sides=4, ao=ao, tints=[rng.uniform(0.92, 1.08) for _ in pts])
    for z, amp in ((8.0, 1.0), (15.0, -1.2)):
        pts = [Vector((-15 + 2.5 * k, -1.8 - 0.6 * math.sin(k * 0.9 + z), z + amp * math.sin(k * 1.3))) for k in range(13)]
        sweep(p, pts, [1.1] * 13, BARK_D, sides=4)
    for k in range(9):                                    # mossy lip along the top
        x = -15 + 3.8 * k
        block(p, x, -0.6, H - 0.8 - 0.03 * (k % 4), rng.uniform(3.4, 4.6), rng.uniform(5.0, 6.5), rng.uniform(2.0, 3.0), (MOSS, MOSS_D, MOSS)[k % 3], rng, taper=0.9, yaw_deg=7, jit=0.06)
    for k, x in enumerate((-12.5, -8.0, -0.5, 4.5, 9.0, 13.0)):   # vines
        n = 6 + k % 3
        zt = H - 1.2
        vp = [Vector((x + 0.5 * math.sin(i * 1.3 + k), -3.4 + 0.2 * (i % 2), zt - 2.7 * i)) for i in range(n)]
        sweep(p, vp, [0.28] * n, MOSS_D, sides=4)
        for i in range(1, n):
            block(p, vp[i].x + 0.35, vp[i].y, vp[i].z, rng.uniform(1.4, 2.0), 0.4, 1.3, LEAF[(i + k) % 4], rng, taper=0.9, yaw_deg=40, jit=0.03)
    b.proxy("Box", "curtain", [W, 5.0, H], [0, -1.8, H / 2])
    b.extra["collisionNote"] = "one thin box against the cliff face; vines are NOT collidable"
    return b


def rim_boxes(b, name, cx, cy, r_in, r_out, z0, z1):
    """Collision for an octagonal rim ring (corner radii r_in..r_out, flat sides at multiples of 45 degrees): eight boxes, the interior stays open."""
    ap_in, ap_out = r_in * math.cos(math.pi / 8), r_out * math.cos(math.pi / 8)
    ln = 2 * r_out * math.sin(math.pi / 8)
    for k in range(8):
        ang = 45 * k
        ra = (ap_in + ap_out) / 2
        b.proxy("Box", f"{name} {k}", [ln, ap_out - ap_in, z1 - z0], [cx + math.cos(math.radians(ang)) * ra, cy + math.sin(math.radians(ang)) * ra, (z0 + z1) / 2], yaw=ang + 90)


def build_spring_spout(rng):
    b = Build()
    p = b.body
    column(p, 0, 0, 0, 1.6, 6.2, 5.6, 8, IVORY_D, yaw=math.pi / 8)
    column(p, 0, 0, 1.0, 1.7, 6.4, 6.4, 8, GOLD, yaw=math.pi / 8)
    column(p, 0, 0, 1.6, 7.6, 2.7, 2.1, 8, IVORY, yaw=math.pi / 8)
    column(p, 0, 0, 4.6, 5.4, 2.8, 2.8, 8, GOLD, yaw=math.pi / 8)
    obox(p, Vector((0, -1.6, 8.5)), (2.5, 2.7, 1.3), Matrix.Identity(3), IVORY, taper=0.9)
    obox(p, Vector((0, -4.0, 7.7)), (1.4, 1.3, 0.55), Matrix.Identity(3), GOLD)
    for sx in (-1, 1):
        obox(p, Vector((sx * 1.7, -1.8, 10.0)), (0.35, 2.4, 1.2), Matrix.Rotation(sx * math.radians(25), 3, "Y"), GOLD, taper=0.5)
    box(b.neon, -0.6, -2.4, 9.8, 0.6, -1.2, 10.8, GLOW_GOLD)
    b.light("gem", (0, -1.8, 10.3), (1.0, 0.85, 0.5), 18, 0.6)
    ycen = -12.6
    for i in range(8):
        a0 = math.pi / 8 + i * math.pi / 4
        a1 = a0 + math.pi / 4
        r0, r1 = 4.9, 6.1
        mk = lambda r, a, z: Vector((math.cos(a) * r, ycen + math.sin(a) * r, z))
        p.solid([mk(r0, a0, 0), mk(r1, a0, 0), mk(r1, a1, 0), mk(r0, a1, 0)], [mk(r0, a0, 2.0), mk(r1, a0, 2.0), mk(r1, a1, 2.0), mk(r0, a1, 2.0)], (IVORY, IVORY, IVORY_D))
        p.solid([mk(5.7, a0, 1.9), mk(6.25, a0, 1.9), mk(6.25, a1, 1.9), mk(5.7, a1, 1.9)], [mk(5.7, a0, 2.2), mk(6.25, a0, 2.2), mk(6.25, a1, 2.2), mk(5.7, a1, 2.2)], GOLD)
    # no water mesh: the basin is rim + floor only; the water itself is real, enterable, animated Terrain water built in Studio from the spec
    column(p, 0, ycen, 0.0, 0.3, 4.9, 4.9, 8, ("#2E6E8A", "#2E6E8A", "#1F4F63"), yaw=math.pi / 8)
    b.extra["water"] = {
        "rule": "real, enterable, animated water (Terrain water or an equivalent water volume) built in Studio; this module has rim and floor only, no water mesh and no solid plate",
        "volume": {"shape": "octagon", "centreStuds": [0, ycen], "circumradiusStuds": 4.9, "yawDeg": 22.5, "floorZ": 0.3, "surfaceZ": 1.5, "depthStuds": 1.2,
                   "note": "z relative to the pivot (ground); the rim reaches z = 2.0, the surface lies 0.5 stud below the rim top"},
        "fall": {"startStuds": [0, -4.2, 7.4], "endStuds": [0, -11.1, 1.6], "halfWidthStartStuds": 0.7, "halfWidthEndStuds": 0.95,
                 "note": "the stream leaves the spout lip and lands in the basin 0.1 stud above the surface; it runs along -Y with z = 7.4 - 5.8 * t^1.8 (t = 0..1 along y), animated flow in Studio"},
        "studioFit": "UNVERIFIED in Studio: Terrain water voxels are 4 studs, the basin is only about 1.2 studs deep and the spout rim 1.2 studs wide; a Terrain fill may not fit and may need a water part or a deeper basin",
    }
    b.proxy("Hull", "pedestal", [12.4, 12.4, 8.0], [0, 0, 4.0])
    b.proxy("Hull", "basin floor", [12.2, 12.2, 0.3], [0, ycen, 0.15])
    rim_boxes(b, "basin rim", 0, ycen, 4.9, 6.1, 0.3, 2.0)
    b.extra["collisionNote"] = "pedestal hull plus the basin floor (hull, 0.3 high) and eight rim boxes; the basin interior and the water are NOT filled; the water fall and gems are NOT collidable"
    return b


def build_moon_pool(rng):
    b = Build()
    p = b.body
    R0, R1 = 9.6, 12.2
    for i in range(8):
        a0 = math.pi / 8 + i * math.pi / 4
        a1 = a0 + math.pi / 4
        mk = lambda r, a, z: Vector((math.cos(a) * r, math.sin(a) * r, z))
        p.solid([mk(R0, a0, 0), mk(R1, a0, 0), mk(R1, a1, 0), mk(R0, a1, 0)], [mk(R0, a0, 2.2), mk(R1, a0, 2.2), mk(R1, a1, 2.2), mk(R0, a1, 2.2)], (IVORY, (IVORY, IVORY_D)[i % 2], IVORY_D))
        p.solid([mk(10.4, a0, 2.2), mk(11.4, a0, 2.2), mk(11.4, a1, 2.2), mk(10.4, a1, 2.2)], [mk(10.4, a0, 2.34), mk(11.4, a0, 2.34), mk(11.4, a1, 2.34), mk(10.4, a1, 2.34)], GOLD)
        p.solid([mk(R1, a0, 0.2), mk(R1 + 0.2, a0, 0.2), mk(R1 + 0.2, a1, 0.2), mk(R1, a1, 0.2)], [mk(R1, a0, 0.9), mk(R1 + 0.2, a0, 0.9), mk(R1 + 0.2, a1, 0.9), mk(R1, a1, 0.9)], GOLD)
    for k in range(4):
        ang = 45 + 90 * k
        c = apt(10.07, ang)                               # middle of the rim (flat side of the octagon)
        with p.at(T(c.x, c.y, 2.3, ang)), b.neon.at(T(c.x, c.y, 2.3, ang)):
            box(p, -0.9, -0.9, 0, 0.9, 0.9, 1.4, IVORY)
            box(p, -1.1, -1.1, 1.4, 1.1, 1.1, 1.8, GOLD)
            for sx in (-1, 1):
                for sy in (-1, 1):
                    box(p, sx * 0.85 - 0.12, sy * 0.85 - 0.12, 1.8, sx * 0.85 + 0.12, sy * 0.85 + 0.12, 4.2, GOLD)
            box(p, -1.1, -1.1, 4.2, 1.1, 1.1, 4.5, GOLD)
            pyramid(p, 0, 0, 4.5, 1.2, 5.9, 4, GOLD, math.pi / 4)
            box(b.neon, -0.7, -0.7, 1.9, 0.7, 0.7, 4.1, GLOW_MOON)
        b.light(f"moonstone-{k}", (c.x, c.y, 4.5), (0.7, 0.88, 1.0), 26, 0.7)
    for k in range(4):                                    # gold crescent on the outer face of each cardinal edge
        ang = 90 * k
        with p.at(T(0, 0, 0, ang)):
            for j in range(5):
                t = (j - 2) / 2.0
                ra = R1 * math.cos(math.pi / 8)           # the flat side, not the corner radius
                box(p, ra - 0.05, t * 1.4 - 0.35, 0.8 + 0.5 * (1 - t * t), ra + 0.35, t * 1.4 + 0.35, 1.3 + 0.5 * (1 - t * t), GOLD)
    # no water mesh: the pool is rim + floor only; the water itself is real, enterable, animated Terrain water built in Studio from the spec
    column(p, 0, 0, 0.0, 0.3, R0, R0, 8, ("#2E6E8A", "#2E6E8A", "#1F4F63"), yaw=math.pi / 8)
    b.extra["water"] = {
        "rule": "real, enterable, animated water (Terrain water or an equivalent water volume) built in Studio; this module has rim and floor only, no water mesh and no solid plate",
        "volume": {"shape": "octagon", "centreStuds": [0, 0], "circumradiusStuds": R0, "yawDeg": 22.5, "floorZ": 0.3, "surfaceZ": 1.4, "depthStuds": 1.1,
                   "note": "z relative to the pivot (ground); the rim reaches z = 2.2, the surface lies 0.8 stud below the rim top"},
        "studioFit": "UNVERIFIED in Studio: Terrain water voxels are 4 studs but the pool is only about 1.1 studs deep; a Terrain fill may not fit and may need a water part or a deeper pool",
    }
    b.proxy("Hull", "pool floor", [2 * R1, 2 * R1, 0.3], [0, 0, 0.15])
    rim_boxes(b, "pool rim", 0, 0, R0, R1, 0.3, 2.2)
    b.extra["collisionNote"] = "floor hull (0.3 high) and eight rim boxes; the pool interior and the water are NOT filled; lamps and inlays are NOT collidable"
    return b


# ------------------------------------------------------------------ f) plants, lights, banner, sign, rune stone
def build_fern(rng):
    b = Build()
    p = b.body
    ao = ao_ground(0.25, 2.5)
    n = 10
    for i in range(n):
        a = math.radians(360 / n * i + rng.uniform(-8, 8))
        L = rng.uniform(7.0, 10.0)
        d = Vector((math.cos(a), math.sin(a), 0))
        side = Vector((-d.y, d.x, 0))
        sp = bezier(d * 0.5 + Vector((0, 0, 0.3)), d * L * 0.35 + Vector((0, 0, 3.2)), d * L * 0.7 + Vector((0, 0, 4.6)), d * L + Vector((0, 0, 2.2)), 6)
        sweep(p, sp, [0.32, 0.28, 0.24, 0.2, 0.16, 0.13, 0.1], LEAF[2], sides=4, ao=ao)
        pal = LEAF[(i % 3)]
        for j in range(1, 7):
            q = sp[j]
            tg = (sp[min(j + 1, 6)] - sp[j - 1]).normalized()
            lat = (2.4 - 0.28 * j) * rng.uniform(0.9, 1.1)
            tgh = Vector((tg.x, tg.y, 0)).normalized()
            for sgn in (-1, 1):
                rot = Matrix(((tgh.x, side.x * sgn, 0), (tgh.y, side.y * sgn, 0), (0, 0, 1))).transposed().transposed()
                rot = Matrix.Rotation(math.atan2(side.y * sgn, side.x * sgn), 3, "Z")
                rot = rot @ Matrix.Rotation(math.radians(rng.uniform(8, 20)), 3, "Y")      # leaflets droop, each a little differently
                ctr = q + side * sgn * (lat / 2 + 0.1) + Vector((0, 0, -0.2 - 0.12 * j * 0.3))
                obox(p, ctr, (lat / 2, 0.62, 0.1), rot, pal, tint=rng.uniform(0.95, 1.1), ao=ao, taper=0.8)
        tip = sp[-1]
        obox(p, tip + d * 0.4, (0.9, 0.5, 0.1), Matrix.Rotation(a, 3, "Z"), LEAF[3], taper=0.5)
    b.extra["collisionNote"] = "no collision: CanCollide false"
    return b


def stem_column(part, x, y, h, r0, r1):
    column(part, x, y, 0, h, r0, r1, 8, STEM, yaw=math.pi / 8, ao=ao_ground(0.2, 1.5))


def build_mush_a(rng):
    b = Build()
    p, nn = b.body, b.neon
    stem_column(p, 0, 0, 5.4, 1.5, 1.1)
    for (z0, z1, r0, r1, c) in ((5.0, 6.3, 3.6, 5.0, GLOW_TEAL), (6.3, 7.5, 5.0, 4.1, GLOW_TEAL), (7.5, 8.5, 4.1, 2.4, GLOW_TEAL)):
        nn.solid(ring(0, 0, z0, r0, r0, 8, math.pi / 8), ring(0, 0, z1, r1, r1, 8, math.pi / 8), c, tint=1.0)
    for k in range(5):
        a = math.radians(72 * k + 10)
        rr = 2.2 if k else 0.0
        box(nn, math.cos(a) * rr - 0.5, math.sin(a) * rr - 0.5, 8.5 if not k else 8.0 - 0.3 * 0, math.cos(a) * rr + 0.5, math.sin(a) * rr + 0.5, 8.75 if not k else 8.3, GLOW_MOON)
    for (x, y, h, r) in ((5.4, 1.0, 2.6, 1.9), (-4.6, 2.4, 2.0, 1.6), (2.6, -5.0, 1.6, 1.4)):
        stem_column(p, x, y, h, 0.55, 0.45)
        nn.solid(ring(x, y, h - 0.3, r * 0.8, r * 0.8, 8, math.pi / 8), ring(x, y, h + 0.7, r, r, 8, math.pi / 8), GLOW_TEAL)
        nn.solid(ring(x, y, h + 0.7, r, r, 8, math.pi / 8), ring(x, y, h + 1.2, r * 0.55, r * 0.55, 8, math.pi / 8), GLOW_TEAL)
    b.light("cap", (0, 0, 7.5), (0.4, 0.95, 0.85), 22, 0.6)
    b.extra["collisionNote"] = "no collision: CanCollide false"
    return b


def build_mush_b(rng):
    b = Build()
    p, nn = b.body, b.neon
    for (x, y, h, r) in ((0, 0, 9.0, 3.4), (4.6, 2.6, 5.6, 2.4), (-3.8, 3.4, 3.6, 1.8)):
        stem_column(p, x, y, h, r * 0.4, r * 0.3)
        nn.solid(ring(x, y, h - 0.6, r * 0.5, r * 0.5, 8, math.pi / 8), ring(x, y, h + 0.5, r, r, 8, math.pi / 8), GLOW_VIOLET)
        nn.solid(ring(x, y, h + 0.5, r, r, 8, math.pi / 8), ring(x, y, h + 1.0, r * 0.8, r * 0.8, 8, math.pi / 8), GLOW_VIOLET)
        box(nn, x - r * 0.2, y - r * 0.2, h + 1.0, x + r * 0.2, y + r * 0.2, h + 1.3, GLOW_MOON)
    b.light("cap", (0, 0, 9.5), (0.78, 0.55, 1.0), 24, 0.6)
    b.extra["collisionNote"] = "no collision: CanCollide false"
    return b


def build_vine(rng):
    b = Build()
    p = b.body
    top, n = 24.0, 16
    pts = [Vector((0.9 * math.sin(i * 0.7), 0.5 * math.cos(i * 0.9), top - 1.5 * i)) for i in range(n + 1)]
    sweep(p, pts, [0.36] * (n + 1), MOSS_D, sides=4)
    for i in range(1, n):
        for sgn in (-1, 1) if i % 3 == 0 else ((1,) if i % 2 else (-1,)):
            q = pts[i]
            rot = rz(math.degrees(i * 1.3) * sgn + (0 if sgn > 0 else 180))
            obox(p, q + rot @ Vector((1.0, 0, -0.25)), (1.0, 0.11, 0.75), rot @ Matrix.Rotation(math.radians(-18), 3, "Y"), LEAF[(i + (sgn > 0)) % 4], tint=rng.uniform(0.95, 1.1), taper=0.85)
    for k in range(3):
        q = pts[n - 1 - k * 2]
        box(p, q.x + 0.15, q.y - 0.4, q.z - 1.0, q.x + 0.95, q.y + 0.4, q.z - 0.2, BLOSSOM[k % 3])
    for k in range(4):
        block(p, rng.uniform(-0.7, 0.7), rng.uniform(-0.6, 0.6), top + k * 0.0 - 0.6, 2.4 - 0.3 * k, 2.4 - 0.3 * k, 1.3, BARK_D, rng, taper=0.85, yaw_deg=20, jit=0.05) if k < 2 else None
    b.extra["collisionNote"] = "no collision: CanCollide false"
    return b


def lantern_cage(b, z0, size, height, glow_name=None):
    p = b.body
    box(p, -size, -size, z0, size, size, z0 + 0.4, GOLD)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box(p, sx * (size - 0.12) - 0.13, sy * (size - 0.12) - 0.13, z0 + 0.4, sx * (size - 0.12) + 0.13, sy * (size - 0.12) + 0.13, z0 + 0.4 + height, GOLD)
    box(p, -size - 0.2, -size - 0.2, z0 + 0.4 + height, size + 0.2, size + 0.2, z0 + 0.8 + height, GOLD)
    pyramid(p, 0, 0, z0 + 0.8 + height, size + 0.35, z0 + 0.8 + height + 1.7, 4, GOLD, math.pi / 4)
    box(b.neon, -size + 0.3, -size + 0.3, z0 + 0.4, size - 0.3, size - 0.3, z0 + 0.4 + height, GLOW_GOLD)


def build_lantern_post(rng):
    b = Build()
    p = b.body
    box(p, -1.6, -1.6, 0, 1.6, 1.6, 0.8, IVORY_D)
    box(p, -1.2, -1.2, 0.8, 1.2, 1.2, 1.6, IVORY)
    column(p, 0, 0, 1.6, 8.4, 0.95, 0.75, 8, IVORY, yaw=math.pi / 8)
    column(p, 0, 0, 4.4, 5.0, 1.15, 1.15, 8, GOLD, yaw=math.pi / 8)
    lantern_cage(b, 8.4, 1.1, 2.6)
    b.light("lamp", (0, 0, 9.8), LAMP_COLOR, 42, 1.0)
    b.proxy("Box", "post", [2.4, 2.4, 8.4], [0, 0, 4.2])
    b.extra["collisionNote"] = "one slim box proxy on the post; the lantern head is NOT collidable"
    return b


def build_lantern_hang(rng):
    b = Build()
    p = b.body
    box(p, -0.5, -0.5, -0.4, 0.5, 0.5, 0.0, GOLD)
    beam(p, Vector((0, 0, -0.4)), Vector((0, 0, -3.0)), 0.14, GOLD)
    for z in (-1.0, -2.0):
        box(p, -0.3, -0.3, z - 0.2, 0.3, 0.3, z + 0.2, GOLD)
    lantern_cage(b, -6.5, 1.0, 2.5)
    p.solid(ring(0, 0, -6.5, 0.9, 0.9, 4, math.pi / 4), Vector((0, 0, -8.3)), GOLD, apex=True)
    b.light("lamp", (0, 0, -5.2), LAMP_COLOR, 34, 0.9)
    b.socket("hang", "hang-mount", (0, 0, 0), axis="z")
    b.extra["collisionNote"] = "no collision: CanCollide false"
    return b


def prism_xz(part, poly, y0, y1, cols, tint=1.0):
    part.solid([Vector((x, y0, z)) for x, z in poly], [Vector((x, y1, z)) for x, z in poly], cols, tint=tint)


def build_banner(rng):
    b = Build()
    p = b.body
    box(p, -1.4, -1.4, 0, 1.4, 1.4, 0.9, STONE)
    beam(p, Vector((0, 0, 0.9)), Vector((0, 0, 16.5)), 0.5, WOOD_D)
    pyramid(p, 0, 0, 16.5, 0.9, 18.7, 4, GOLD, math.pi / 4)
    beam(p, Vector((-3.8, 0, 14.6)), Vector((3.8, 0, 14.6)), 0.4, WOOD)
    for sx in (-1, 1):
        box(p, sx * 3.8 - 0.35, -0.5, 14.1, sx * 3.8 + 0.35, 0.5, 15.1, GOLD)
    cloth = [(-3.0, 14.2), (3.0, 14.2), (3.0, 6.6), (0.0, 3.8), (-3.0, 6.6)]
    prism_xz(p, cloth, -0.15, 0.15, BANNER)
    for (x0, z0, x1, z1) in ((-3.1, 13.7, 3.1, 14.25), (-3.1, 6.6, -2.65, 13.7), (2.65, 6.6, 3.1, 13.7)):
        box(p, x0, -0.22, z0, x1, 0.22, z1, GOLD)
    for sgn, (xa, za, xb, zb) in ((-1, (-3.0, 6.6, 0.0, 3.8)), (1, (3.0, 6.6, 0.0, 3.8))):
        beam(p, Vector((xa, 0, za)), Vector((xb, 0, zb)), 0.2, GOLD, up=Vector((0, 1, 0)))
    leaf = [(0.0, 12.9), (1.55, 10.2), (0.0, 7.1), (-1.55, 10.2)]
    prism_xz(p, leaf, -0.3, 0.3, GOLD)
    box(p, -0.09, -0.34, 7.5, 0.09, 0.34, 12.5, ("#8C6A12", "#A88418", "#6B500C"))
    b.proxy("Box", "pole", [2.8, 2.8, 16.5], [0, 0, 8.25])
    b.extra["collisionNote"] = "pole box only; cloth is NOT collidable"
    return b


def build_signpost(rng):
    b = Build()
    p = b.body
    box(p, -1.6, -1.6, 0, 1.6, 1.6, 0.6, STONE)
    beam(p, Vector((0, 0, 0.6)), Vector((0, 0, 10.2)), 0.6, WOOD_D)
    pyramid(p, 0, 0, 10.2, 0.95, 11.9, 4, GOLD, math.pi / 4)
    for z, yaw, flip in ((8.2, 18, 1), (5.6, 198, -1)):
        with p.at(T(0, 0, z, yaw)):
            pts = [(-3.2 * flip, -1.0), (3.0 * flip, -1.0), (4.7 * flip, 0.0), (3.0 * flip, 1.0), (-3.2 * flip, 1.0)]
            if flip < 0:
                pts = pts[::-1]
            prism_xz(p, pts, -0.35, 0.35, WOOD_L)
            box(p, min(-3.26 * flip, 3.0 * flip), -0.42, 0.8, max(-3.26 * flip, 3.0 * flip), 0.42, 1.06, GOLD)
            box(p, min(-3.26 * flip, 3.0 * flip), -0.42, -1.06, max(-3.26 * flip, 3.0 * flip), 0.42, -0.8, GOLD)
            obox(p, Vector((1.2 * flip, -0.4, 0.0)), (0.5, 0.06, 0.5), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
    b.proxy("Box", "post", [2.4, 2.4, 10.2], [0, 0, 5.1])
    b.extra["collisionNote"] = "post box only; boards are NOT collidable"
    return b


def build_rune_stone(rng):
    b = Build()
    p = b.body
    pts = [(-2.6, -1.6, 0), (2.6, -1.6, 0), (2.7, 1.7, 0), (-2.5, 1.6, 0), (-2.2, -1.3, 5), (2.3, -1.3, 5), (2.2, 1.3, 5), (-2.1, 1.2, 5),
           (-1.6, -1.0, 10.4), (1.5, -0.9, 11.0), (1.4, 0.9, 10.8), (-1.4, 0.8, 10.3)]
    hull_part(p, [Vector(q) for q in pts], STONE, rng, ao=ao_ground(0.2, 2.0), noise=0.05)
    for k in range(3):
        a = math.radians(70 * k + 200)
        block(p, math.cos(a) * 2.9, math.sin(a) * 2.5, 0.06 + 0.03 * k, 1.6, 1.4, 1.0, (MOSS, MOSS_D)[k % 2], rng, taper=0.8, yaw_deg=25, jit=0.03)
    yf = lambda z: -1.6 + 0.3 * min(z, 5) / 5 + 0.3 * max(z - 5, 0) / 5.4
    nn = b.neon
    rune = GLOW_MOON
    for (x0, z0, x1, z1) in ((-0.12, 3.2, 0.12, 9.0), (-1.2, 7.6, 0.0, 7.8), (0.0, 5.8, 1.1, 6.0), (-1.0, 4.4, 0.0, 4.6)):
        zc = (z0 + z1) / 2
        box(nn, x0, yf(zc) - 0.2, z0, x1, yf(zc) + 0.05, z1, rune)
    for (cx, cz) in ((0.0, 9.6), (-0.9, 3.4)):
        zc = cz
        prism_xz(nn, [(cx, zc + 0.55), (cx + 0.45, zc), (cx, zc - 0.55), (cx - 0.45, zc)], yf(zc) - 0.24, yf(zc) + 0.1, rune)
    b.light("runes", (0, yf(6) - 1.0, 6.5), (0.6, 0.9, 1.0), 20, 0.5)
    b.proxy("Hull", "stone", [5.4, 3.6, 11.0], [0, 0, 5.5])
    return b


# ------------------------------------------------------------------ g) ground tiles
def tile_sides(p, top_z, sidecol, h=None):
    a = TILE / 2
    hh = h or Vector((0, 0, top_z / 2))
    for (ax, ay, bx, by) in ((-a, -a, a, -a), (a, -a, a, a), (a, a, -a, a), (-a, a, -a, -a)):
        p.poly([(ax, ay, 0), (bx, by, 0), (bx, by, top_z), (ax, ay, top_z)], sidecol, hh)
    p.poly([(-a, -a, 0), (a, -a, 0), (a, a, 0), (-a, a, 0)], "#2C1E14", hh)


def unit_tops(p, rng, z, palette, tint=0.02, patch=1):
    a = TILE / 2
    h = Vector((0, 0, z / 2))
    pc = {}
    for i in range(8):
        for j in range(8):
            key = (i // patch, j // patch)
            if key not in pc:
                pc[key] = rng.choice(palette)
            x0, y0 = -a + i, -a + j
            p.poly([(x0, y0, z), (x0 + 1, y0, z), (x0 + 1, y0 + 1, z), (x0, y0 + 1, z)], pc[key], h, tint=rng.uniform(1 - tint, 1 + tint))


def build_tile_moss(rng):
    b = Build()
    p = b.body
    a = TILE / 2
    h = Vector((0, 0, TILE_T / 2))
    for (ax, ay, bx, by) in ((-a, -a, a, -a), (a, -a, a, a), (a, a, -a, a), (-a, a, -a, -a)):
        p.poly([(ax, ay, 0), (bx, by, 0), (bx, by, 0.3), (ax, ay, 0.3)], SOIL[0], h)
        p.poly([(ax, ay, 0.3), (bx, by, 0.3), (bx, by, TILE_T), (ax, ay, TILE_T)], "#4F8F2E", h)
    p.poly([(-a, -a, 0), (a, -a, 0), (a, a, 0), (-a, a, 0)], "#2C1E14", h)
    unit_tops(p, rng, TILE_T, ["#5E9C34", "#66A63A", "#54902F", "#6DAF3F", "#4C8A2C"], tint=0.03, patch=2)
    for k in range(6):                                    # darker moss flecks
        x, y = rng.uniform(-3.4, 3.4), rng.uniform(-3.4, 3.4)
        p.poly(rect(x, y, TILE_T + 0.02, rng.uniform(0.2, 0.45), rng.uniform(0.2, 0.4), rng.uniform(0, 3)), "#3F7A2A", h)
    return b


def build_tile_litter(rng):
    b = Build()
    p = b.body
    tile_sides(p, TILE_T, "#5B3F2B")
    unit_tops(p, rng, TILE_T, ["#7A5A34", "#84623A", "#6E5030", "#8A6A3E", "#5F6E34"], tint=0.03, patch=1)
    h = Vector((0, 0, TILE_T / 2))
    cols = ["#D8A830", "#E0B83C", "#C9822E", "#B5652A", "#9A7A2A", "#7CA23A", "#E9C85A"]
    placed = []                                           # (x, y, radius, layer): overlapping leaves lie in separate layers
    for k in range(44):
        x, y = rng.uniform(-3.6, 3.6), rng.uniform(-3.6, 3.6)
        hx_, hy_ = rng.uniform(0.22, 0.42), rng.uniform(0.14, 0.26)
        rad = math.hypot(hx_, hy_)
        used = {q[3] for q in placed if math.hypot(q[0] - x, q[1] - y) < q[2] + rad}
        layer = next(n for n in range(99) if n not in used)
        placed.append((x, y, rad, layer))
        p.poly(rect(x, y, TILE_T + 0.02 + 0.014 * layer, hx_, hy_, rng.uniform(0, math.pi)), cols[k % len(cols)], h, tint=rng.uniform(0.95, 1.08))
    return b


def build_tile_roots(rng):
    b = Build()
    p = b.body
    tile_sides(p, TILE_T, "#4A3222")
    unit_tops(p, rng, TILE_T, ["#5A4030", "#634732", "#523A2B", "#6B4E36"], tint=0.03, patch=1)
    segs = [((-4.0, 1.0), (-1.0, 1.0)), ((-1.0, -1.5), (-1.0, 1.7)), ((-1.0, -1.5), (2.0, -1.5)), ((2.0, -1.5), (2.0, 1.0)), ((2.0, 1.0), (4.0, 1.0)),
            ((-2.6, -4.0), (-2.6, -1.0)), ((-2.6, -1.0), (1.0, -1.0)), ((1.0, -1.0), (1.0, 3.0)), ((1.0, 3.0), (-2.6, 3.0)), ((-2.6, 3.0), (-2.6, 4.0))]
    for k, ((x0, y0), (x1, y1)) in enumerate(segs):
        hw = 0.74 - 0.012 * k                             # own width and height per root: crossing roots never share a plane
        xa, xb = min(x0, x1) - hw, max(x0, x1) + hw
        ya, yb = min(y0, y1) - hw, max(y0, y1) + hw
        xa, xb = max(xa, -4.0), min(xb, 4.0)
        ya, yb = max(ya, -4.0), min(yb, 4.0)
        box(p, xa, ya, TILE_T, xb, yb, TILE_T + 0.04 + 0.0095 * k, (BARK_D, (BARK, BARK_L)[k % 2], BARK_D), tint=rng.uniform(0.96, 1.05))
    return b


def build_tile_paving(rng):
    b = Build()
    p = b.body
    a = TILE / 2
    h = Vector((0, 0, TILE_T / 2))
    gz0, g = 0.42, 0.12                                   # floor of the joints, half width of a joint
    tile_sides(p, gz0, "#CFC6AC")
    p.poly([(-a, -a, gz0), (a, -a, gz0), (a, a, gz0), (-a, a, gz0)], "#B2A98E", h)
    for sx, sy in ((-1, 0), (1, 0), (0, -1), (0, 1)):     # joint ends close the tile edge
        cx, cy = sx * (a - 0.1), sy * (a - 0.1)
        hx_, hy_ = (0.1, g) if sx else (g, 0.1)
        box(p, cx - hx_, cy - hy_, gz0, cx + hx_, cy + hy_, TILE_T, ("#CFC6AC", "#C9C0A6", "#B2A98E"))
    for i in range(2):
        for j in range(2):
            x0, y0 = (-a, g)[i], (-a, g)[j]
            c = IVORY if (i + j) % 2 else IVORY_D
            box(p, x0, y0, gz0, x0 + a - g, y0 + a - g, TILE_T, c)
    gz = TILE_T + 0.02
    for (x0, y0, x1, y1) in ((-3.2, -3.2, 3.2, -3.0), (-3.2, 3.0, 3.2, 3.2), (-3.2, -3.0, -3.0, 3.0), (3.0, -3.0, 3.2, 3.0)):
        p.poly([(x0, y0, gz), (x1, y0, gz), (x1, y1, gz), (x0, y1, gz)], "#F2C94C", h)
    d = 1.5
    p.poly([(0, d, gz), (d * 0.6, 0, gz), (0, -d, gz), (-d * 0.6, 0, gz)], "#F2C94C", h)
    p.poly([(-0.08, d * 0.7, gz + 0.01), (0.08, d * 0.7, gz + 0.01), (0.08, -d * 0.7, gz + 0.01), (-0.08, -d * 0.7, gz + 0.01)], "#B08416", h)
    return b


# ------------------------------------------------------------------ h) batch 2: gate, ruin, shrine, totem, ring, statue, garden, portal, landing, hanger, mound
def arc_band(part, cx, cz, r0, r1, a0, a1, n, y0, y1, cols):
    """Band between two radii around (cx, cz) in the XZ plane, split into n convex blocks, y from y0 to y1 (front is -Y)."""
    for i in range(n):
        t0, t1 = a0 + (a1 - a0) * i / n, a0 + (a1 - a0) * (i + 1) / n

        def pts(y):
            return [Vector((cx + r * math.cos(t), y, cz + r * math.sin(t))) for r, t in ((r0, t0), (r1, t0), (r1, t1), (r0, t1))]
        part.solid(pts(y0), pts(y1), cols, tint=1.04 if i % 2 else 0.97)


def ogive_band(part, w, zs, t, y0, y1, cols, n=6, trim=None):
    """Pointed (two-centre) arch: centre line from x = -w to x = +w at height zs, band thickness t, apex on x = 0.
    The right arc is 0.04 thicker in y, so the two arcs never share a plane where they cross at the apex; the optional
    gold trim is a thin stripe on the middle of the band (front and back, every arc in its own plane).
    Returns the height of the centre line at the apex."""
    R = 1.5 * w
    c = R - w
    ap = math.acos(-c / R)
    arc_band(part, c, zs, R - t / 2, R + t / 2, math.pi, ap, n, y0, y1, cols)
    arc_band(part, -c, zs, R - t / 2, R + t / 2, 0.0, math.pi - ap, n, y0 - 0.04, y1 + 0.04, cols)
    if trim:
        for a_c, a0_, a1_, f0, f1, k0, k1 in ((c, math.pi, ap, y0 - 0.12, y0, y1, y1 + 0.12),
                                              (-c, 0.0, math.pi - ap, y0 - 0.16, y0 - 0.04, y1 + 0.04, y1 + 0.16)):
            arc_band(part, a_c, zs, R - 0.3, R + 0.3, a0_, a1_, n, f0, f1, trim)
            arc_band(part, a_c, zs, R - 0.3, R + 0.3, a0_, a1_, n, k0, k1, trim)
    return zs + math.sqrt(R * R - c * c)


def lantern_at(b, x, y, z0, size=0.6, height=1.4, name="lamp", rng_studs=26):
    m = T(x, y, 0.0, 0.0)
    with b.body.at(m), b.neon.at(m):
        lantern_cage(b, z0, size, height)
    b.light(name, (x, y, z0 + 0.4 + height / 2), LAMP_COLOR, rng_studs, 0.8)


def diamond(part, cx, cz, hw, hh, y0, y1, cols):
    prism_xz(part, [(cx, cz + hh), (cx + hw, cz), (cx, cz - hh), (cx - hw, cz)], y0, y1, cols)


def ogive_pillar(p, x, zs, half=1.6):
    box(p, x - half - 1.1, -half - 0.9, 0, x + half + 1.1, half + 0.9, 1.0, IVORY_D)
    box(p, x - half, -half, 1.0, x + half, half, zs - 0.9, IVORY)
    for z in (3.2, zs - 2.4):
        box(p, x - half - 0.15, -half - 0.15, z, x + half + 0.15, half + 0.15, z + 0.45, GOLD)
    box(p, x - half - 0.4, -half - 0.4, zs - 0.9, x + half + 0.4, half + 0.4, zs, IVORY_D)


def build_gate_arch(rng):
    b = Build()
    p = b.body
    W, ZS, T_ = 9.5, 10.0, 3.6
    for sx in (-1, 1):
        ogive_pillar(p, sx * W, ZS)
    ap = ogive_band(p, W, ZS, T_, -1.8, 1.8, IVORY, 6, GOLD)
    obox(p, Vector((0, 0, ap + 1.4)), (1.1, 1.0, 1.5), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
    pyramid(p, 0, 0, ap + 3.2, 0.6, ap + 4.8, 4, GOLD, math.pi / 4)
    for sx in (-1, 1):                                                      # lanterns on brackets at the pillar fronts
        beam(p, Vector((sx * W, -1.5, 7.4)), Vector((sx * W, -2.8, 7.4)), 0.2, GOLD)
        lantern_at(b, sx * W, -2.8, 4.9, 0.6, 1.4, "lamp-l" if sx < 0 else "lamp-r")
    for k, sx in enumerate((-1, 1)):
        block(p, sx * (W + 2.4), -1.2, 1.0, 1.6, 1.4, 0.9, (MOSS, MOSS_D)[k], rng, taper=0.8, yaw_deg=20, jit=0.03)
    b.walkpath("passage", "clearance", [(0, -3), (0, 3)], 12.0, minHeadroom=5.5)
    for sx in (-1, 1):
        b.proxy("Box", "pillar-" + ("l" if sx < 0 else "r"), [4.4, 4.0, ZS], [sx * W, 0, ZS / 2])
    b.extra["collisionNote"] = "two box proxies on the pillars; the arch above the passage (free height 10 studs, 15.4 wide) and the lanterns are NOT collidable"
    return b


def build_hollow_door(rng):
    b = Build()
    p, nn = b.body, b.neon
    X0 = 14.6                                    # plane of the dark panel, outside the 28 stud trunk (r 14, ridges 14.45)
    M = T(X0, 0, 0, 90)                          # local -Y (front) becomes +X, away from the trunk
    # everything stays inside the circle r = 16 around the trunk axis (the inner walking line of a ring platform), so the door can stand on a ring deck
    with p.at(M), nn.at(M):
        prism_xz(p, [(-4.6, 0), (4.6, 0), (4.6, 7.0), (0, 11.9), (-4.6, 7.0)], 0.7, 3.0, BARK_D)               # backing, reaches into the trunk
        prism_xz(p, [(-3.0, 0.5), (3.0, 0.5), (3.0, 6.4), (0, 10.8), (-3.0, 6.4)], 0.0, 0.7, DARK, tint=0.8)    # dark hollow panel, 0.7 stud behind the frame
        box(p, -6.4, 0.0, 0, 6.4, 0.7, 0.5, IVORY_D)
        box(p, -3.9, -0.66, -0.02, 3.9, 0.0, 0.25, IVORY)
        for sx in (-1, 1):
            box(p, sx * 3.55 - 0.6, -0.7, -0.04, sx * 3.55 + 0.6, 0.7, 6.5, WOOD_D)
            for z in (2.3, 4.3):
                box(p, sx * 3.55 - 0.3, -0.82, z, sx * 3.55 + 0.3, -0.7, z + 0.5, GOLD)
        beam(p, Vector((-3.55, -0.2, 6.4)), Vector((3.55, -0.2, 6.4)), 0.4, WOOD)
        beam(p, Vector((-3.55, -0.22, 6.4)), Vector((0, -0.22, 11.3)), 0.5, WOOD)
        beam(p, Vector((3.55, -0.25, 6.4)), Vector((0, -0.25, 11.3)), 0.5, WOOD_L)
        obox(p, Vector((0, -0.25, 11.7)), (0.6, 0.4, 0.8), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
        diamond(nn, 0, 8.4, 1.1, 1.5, -0.3, 0.15, GLOW_GOLD)
        for k, sx in enumerate((-1, 1)):
            block(p, sx * 3.55, 0.0, 6.5, 1.2, 1.0, 0.4, (MOSS, MOSS_D)[k], rng, taper=0.8, yaw_deg=15, jit=0.03)
    b.light("door-glow", (X0 + 0.8, 0, 8.4), LAMP_COLOR, 24, 0.8)
    b.socket("mount", "trunk-mount", (0, 0, 0), axis="z", note="mounts on a trunk mount socket (8 stud grid) at deck height; the door faces +X, away from the trunk axis")
    b.proxy("Box", "frame-l", [1.8, 1.4, 6.5], [X0, -3.55, 3.25])
    b.proxy("Box", "frame-r", [1.8, 1.4, 6.5], [X0, 3.55, 3.25])
    b.extra["collisionNote"] = "two jamb boxes; the door is a decorative recess of 0.7 stud depth, NOT a passage, there is no interior; frame, lintel and window are NOT collidable"
    return b


def build_moon_ruin_arch(rng):
    b = Build()
    p, nn = b.body, b.neon
    ZS, X = 9.5, 6.5
    box(p, -X - 2.6, -2.4, 0, -X + 2.6, 2.4, 1.0, STONE)
    box(p, -X - 1.7, -1.7, 1.0, -X + 1.7, 1.7, ZS - 0.8, IVORY)
    box(p, -X - 1.85, -1.85, 3.0, -X + 1.85, 1.85, 3.45, GOLD)
    box(p, -X - 2.0, -2.0, ZS - 0.8, -X + 2.0, 2.0, ZS, IVORY_D)
    box(p, X - 2.6, -2.4, 0, X + 2.6, 2.4, 1.0, STONE)                      # right pillar, broken at 5.6 with a stepped stump
    box(p, X - 1.7, -1.7, 1.0, X + 1.7, 1.7, 4.4, IVORY)
    box(p, X - 1.85, -1.85, 3.0, X + 1.85, 1.85, 3.45, GOLD)
    box(p, X - 1.7, -1.7, 4.4, X + 1.7, 0.2, 5.6, IVORY)
    box(p, X - 0.4, -0.9, 5.6, X + 1.7, 0.2, 6.4, IVORY_D)
    arc_band(p, 0, ZS, X - 1.7, X + 1.7, math.pi, math.radians(96), 5, -1.7, 1.7, IVORY)      # the left half of the round arch survives
    for i, (x, y, w, d, h, yw) in enumerate(((5.0, -4.4, 3.0, 2.0, 1.7, 22), (8.6, -3.6, 2.4, 1.8, 1.4, 35), (2.4, -6.4, 2.2, 1.6, 1.2, 10), (-1.0, 3.6, 2.6, 1.8, 1.5, 40))):
        block(p, x, y, 0.0, w, d, h, (IVORY_D, STONE)[i % 2], rng, taper=0.85, yaw_deg=1.0 + yw, jit=0.04)
    for k, (x, y, z, w, d) in enumerate(((-X, -0.8, ZS, 2.0, 1.6), (-X + 0.8, 0.9, ZS, 1.6, 1.2), (X - 1.0, -1.0, 5.6, 1.0, 0.8))):
        block(p, x, y, z, w, d, 0.5, (MOSS, MOSS_D)[k % 2], rng, taper=0.8, yaw_deg=10, jit=0.03)
    box(p, -1.9, -1.9, 0, 1.9, 1.9, 2.2, IVORY_D)                                           # pedestal of the crescent
    box(p, -2.05, -2.05, 1.0, 2.05, 2.05, 1.3, GOLD)
    cx, cz, R = 1.4, 5.9, 3.3
    n = 8
    box(p, 0.3, -0.35, 2.2, 1.4, 0.35, 3.0, GOLD)                                            # stem from the pedestal to the lower tip
    for i in range(n):                                                                       # glowing upright crescent opening to +X, the tips taper to nothing
        t0, t1 = math.radians(100 + 160 * i / n), math.radians(100 + 160 * (i + 1) / n)
        wd = lambda t: 1.5 * math.sin(math.pi * (t - math.radians(100)) / math.radians(160)) + 0.12

        def pts(y):
            return [Vector((cx + R * math.cos(t), y, cz + R * math.sin(t))) for t in (t0, t1)] + [Vector((cx + (R - wd(t)) * math.cos(t), y, cz + (R - wd(t)) * math.sin(t))) for t in (t1, t0)]
        nn.solid(pts(-0.5), pts(0.5), GLOW_MOON)
    b.light("crescent", (cx, 0, cz), (0.7, 0.85, 1.0), 30, 0.8)
    b.proxy("Box", "pillar-l", [4.0, 4.0, ZS], [-X, 0, ZS / 2])
    b.proxy("Box", "pillar-r", [4.0, 4.0, 5.6], [X, 0, 2.8])
    b.extra["collisionNote"] = "box proxies on the two pillars; crescent, fallen blocks and moss are NOT collidable; the arch is open underneath"
    return b


def build_moon_shrine(rng):
    b = Build()
    p, nn = b.body, b.neon
    ya = math.pi / 8
    column(p, 0, 0, 0, 0.7, 9.2, 8.8, 8, IVORY_D, yaw=ya)
    column(p, 0, 0, 0.25, 0.45, 9.28, 9.28, 8, GOLD, yaw=ya)
    column(p, 0, 0, 0.7, 1.4, 7.2, 6.9, 8, IVORY, yaw=ya)
    column(p, 0, 0, 1.4, 2.1, 5.2, 4.9, 8, IVORY_D, yaw=ya)
    column(p, 0, 0, 2.1, 4.2, 1.9, 1.5, 8, IVORY, yaw=ya)
    column(p, 0, 0, 4.2, 4.7, 2.05, 2.05, 8, GOLD, yaw=ya)
    pyramid(nn, 0, 0, 5.6, 1.9, 11.6, 6, GLOW_MOON)
    nn.solid(ring(0, 0, 5.6, 1.9, 1.9, 6), Vector((0, 0, 4.7)), GLOW_MOON, apex=True)
    for k in range(4):
        q = apt(6.0, 45 + 90 * k)
        box(p, q.x - 0.7, q.y - 0.7, 1.4, q.x + 0.7, q.y + 0.7, 7.0, IVORY)
        box(p, q.x - 0.9, q.y - 0.9, 7.0, q.x + 0.9, q.y + 0.9, 7.4, GOLD)
        pyramid(nn, q.x, q.y, 7.4, 0.62, 9.3, 4, GLOW_MOON, math.pi / 4)
        m = apt(6.3, 45 + 90 * k + 28)
        block(p, m.x, m.y, 1.4, 1.6, 1.4, 0.35, (MOSS, MOSS_D)[k % 2], rng, taper=0.8, yaw_deg=20, jit=0.02)
        e = apt(8.0, 90 * k)
        block(p, e.x, e.y, 0.7, 1.6, 1.4, 0.3, (MOSS_D, MOSS)[k % 2], rng, taper=0.8, yaw_deg=25, jit=0.02)
    b.light("moonstone", (0, 0, 8.0), (0.7, 0.85, 1.0), 38, 0.8)
    b.proxy("Hull", "tiers", [18.4, 18.4, 2.1], [0, 0, 1.05])
    b.proxy("Box", "pedestal", [4.0, 4.0, 4.7], [0, 0, 2.35])
    b.extra["collisionNote"] = "tier hull and pedestal box; the four posts and the crystal are NOT collidable"
    return b


def build_spirit_totem(rng):
    b = Build()
    p, nn = b.body, b.neon
    box(p, -3.4, -3.4, 0, 3.4, 3.4, 1.2, STONE)
    box(p, -2.7, -2.7, 1.2, 2.7, 2.7, 2.0, IVORY_D)
    box(p, -2.85, -2.85, 1.55, 2.85, 2.85, 1.8, GOLD)
    box(p, -2.3, -2.0, 2.0, 2.3, 2.0, 8.0, WOOD_D)                                           # lower body with wings and a beak
    for sx in (-1, 1):
        obox(p, Vector((sx * 3.0, 0.2, 5.4)), (0.45, 1.5, 2.9), Matrix.Rotation(math.radians(-sx * 14), 3, "Y"), WOOD, taper=0.8)
        box(nn, sx * 1.1 - 0.5, -2.15, 5.0, sx * 1.1 + 0.5, -1.95, 6.2, GLOW_TEAL)
    box(p, -0.55, -3.3, 3.5, 0.55, -2.0, 4.8, WOOD_L)
    box(p, -0.4, -3.45, 3.5, 0.4, -3.3, 4.2, GOLD)
    box(p, -2.45, -2.15, 7.6, 2.45, 2.15, 8.0, GOLD)
    box(p, -2.0, -1.8, 8.0, 2.0, 1.8, 13.2, WOOD)                                            # middle body with leaf eyes
    diamond(nn, -0.95, 11.0, 0.7, 1.3, -1.97, -1.75, GLOW_TEAL)
    diamond(nn, 0.95, 11.0, 0.7, 1.3, -1.97, -1.75, GLOW_TEAL)
    diamond(p, 0, 9.4, 0.6, 0.9, -1.95, -1.8, GOLD)
    for sx in (-1, 1):
        box(p, sx * 2.0 - (0 if sx > 0 else 0.3), -0.8, 8.8, sx * 2.0 + (0.3 if sx > 0 else 0), 0.8, 13.0, BANNER)
    box(p, -1.7, -1.6, 13.2, 1.7, 1.6, 18.0, WOOD_L)                                         # head
    for sx in (-1, 1):
        box(nn, sx * 0.75 - 0.4, -1.75, 15.5, sx * 0.75 + 0.4, -1.6, 16.3, GLOW_TEAL)
    box(p, -0.7, -1.7, 14.0, 0.7, -1.6, 14.6, DARK)
    box(p, -1.85, -1.75, 13.0, 1.85, 1.75, 13.4, GOLD)
    pyramid(p, 0, 0, 18.0, 2.3, 20.6, 4, WOOD_D, math.pi / 4)
    for sx in (-1, 1):                                                                       # antlers
        beam(p, Vector((sx * 1.4, 0, 17.6)), Vector((sx * 3.2, 0, 20.6)), 0.4, BARK_L)
        beam(p, Vector((sx * 3.2, 0, 20.6)), Vector((sx * 4.6, 0, 24.2)), 0.35, BARK_L, taper=0.8)
        beam(p, Vector((sx * 3.4, 0, 21.0)), Vector((sx * 6.0, 0, 21.8)), 0.3, BARK_L, taper=0.8)
        beam(p, Vector((sx * 4.0, 0, 22.6)), Vector((sx * 2.4, 0, 25.0)), 0.28, BARK_L, taper=0.8)
    prism_xz(p, [(0, 20.0), (1.0, 22.2), (0, 25.8), (-1.0, 22.2)], -0.3, 0.3, GOLD)
    for k, sx in enumerate((-1, 1)):
        block(p, sx * 3.05, -1.0, 1.2, 0.6, 1.4, 0.4, (MOSS, MOSS_D)[k], rng, taper=0.8, yaw_deg=10, jit=0.02)
    b.light("eyes", (0, -2.6, 8.0), (0.5, 1.0, 0.9), 22, 0.5)
    b.proxy("Box", "plinth-and-body", [6.8, 6.8, 8.0], [0, 0, 4.0])
    b.extra["collisionNote"] = "one box proxy on plinth and lower body; antlers, wings and banners are NOT collidable"
    return b


def build_fairy_ring(rng):
    b = Build()
    p, nn = b.body, b.neon
    column(p, 0, 0, 0, 0.35, 9.6, 9.2, 12, MOSS, yaw=math.pi / 12)
    hs = (3.4, 2.4, 4.2, 2.8, 3.6, 2.2, 4.0, 3.0)
    for k in range(8):
        a = 45 * k + 10
        q = apt(7.4, a)
        h = hs[k]
        obox(p, Vector((q.x, q.y, 0.35 + h / 2)), (1.1, 0.8, h / 2), rz(a + 90), (STONE, IVORY_D)[k % 2], tint=rng.uniform(0.95, 1.06), taper=0.78)
        pyramid(nn, q.x, q.y, 0.35 + h, 0.5, 0.35 + h + 0.95, 4, GLOW_TEAL if k % 2 else GLOW_VIOLET, math.pi / 4)
        c = apt(7.4, a + 22.5)
        box(p, c.x - 0.25, c.y - 0.25, 0.35, c.x + 0.25, c.y + 0.25, 1.1, STEM)
        column(nn, c.x, c.y, 1.1, 1.65, 0.85, 0.55, 6, GLOW_VIOLET if k % 2 else GLOW_TEAL)
    for k in range(12):
        q = apt(4.3, 30 * k + 7)
        obox(nn, Vector((q.x, q.y, 0.41)), (0.9, 0.2, 0.06), rz(30 * k + 97), GLOW_MOON)
    column(p, 0, 0, 0.35, 2.7, 0.9, 0.7, 6, STEM)
    column(nn, 0, 0, 2.7, 3.7, 2.3, 1.2, 8, GLOW_TEAL, yaw=math.pi / 8)
    b.light("ring", (0, 0, 3.0), (0.4, 1.0, 0.9), 30, 0.6)
    b.extra["collisionNote"] = "no collision: CanCollide false (decor on the ground; the stones are small enough to walk around)"
    return b


def build_statue_warden(rng):
    b = Build()
    p, nn = b.body, b.neon
    box(p, -4.0, -4.0, 0, 4.0, 4.0, 1.2, STONE)
    box(p, -3.2, -3.2, 1.2, 3.2, 3.2, 3.0, IVORY_D)
    box(p, -3.35, -3.35, 2.1, 3.35, 3.35, 2.45, GOLD)
    z0 = 3.0
    for sx in (-1, 1):
        box(p, sx * 0.95 - 0.9, -1.1, z0, sx * 0.95 + 0.9, 1.5, z0 + 0.9, IVORY_D)                  # boots
        box(p, sx * 0.95 - 0.75, -0.9, z0 + 0.9, sx * 0.95 + 0.75, 0.9, z0 + 4.8, IVORY, taper=0.92)   # legs
    box(p, -2.1, -1.2, z0 + 4.4, 2.1, 1.2, z0 + 6.6, IVORY_D)                                       # kilt
    box(p, -2.2, -1.25, z0 + 6.4, 2.2, 1.25, z0 + 7.0, GOLD)                                        # belt
    box(p, -2.0, -1.2, z0 + 7.0, 2.0, 1.2, z0 + 12.0, IVORY, taper=1.12)                            # chest
    diamond(p, 0, z0 + 9.4, 0.9, 1.3, -1.45, -1.2, GOLD)
    for sx in (-1, 1):
        box(p, sx * 2.8 - 0.9, -1.3, z0 + 10.4, sx * 2.8 + 0.9, 1.3, z0 + 12.4, IVORY_D)            # pauldrons
        box(p, sx * 2.8 - 0.95, -1.35, z0 + 10.4, sx * 2.8 + 0.95, 1.35, z0 + 10.7, GOLD)
    box(p, 2.2, -0.75, z0 + 7.2, 3.4, 0.75, z0 + 10.4, IVORY)                                       # right arm holds the spear
    box(p, 2.2, -2.4, z0 + 7.2, 3.4, -0.75, z0 + 8.6, IVORY_D)
    beam(p, Vector((3.0, -1.7, z0 + 0.4)), Vector((3.0, -1.7, z0 + 20.0)), 0.3, WOOD_D)
    pyramid(p, 3.0, -1.7, z0 + 20.0, 0.55, z0 + 22.4, 4, GOLD, math.pi / 4)
    box(p, -3.4, -0.75, z0 + 7.2, -2.2, 0.75, z0 + 10.4, IVORY)                                     # left arm carries the shield
    box(p, -3.4, -1.95, z0 + 8.0, -2.2, -0.75, z0 + 9.2, IVORY_D)
    prism_xz(p, [(-4.1, z0 + 12.4), (-1.9, z0 + 8.5), (-4.1, z0 + 4.3), (-6.3, z0 + 8.5)], -2.35, -1.95, GOLD)
    prism_xz(p, [(-4.1, z0 + 11.7), (-2.6, z0 + 8.5), (-4.1, z0 + 5.0), (-5.6, z0 + 8.5)], -2.55, -2.35, IVORY)
    diamond(p, -4.1, z0 + 8.5, 0.55, 0.9, -2.65, -2.55, GOLD)
    box(p, -1.3, -1.2, z0 + 12.0, 1.3, 1.2, z0 + 15.0, IVORY_D)                                     # head and helm
    box(p, -1.45, -1.35, z0 + 13.7, 1.45, 1.35, z0 + 15.3, IVORY, taper=0.95)
    box(p, -1.5, -1.4, z0 + 13.5, 1.5, 1.4, z0 + 13.8, GOLD)
    for sx in (-1, 1):
        box(nn, sx * 0.55 - 0.3, -1.33, z0 + 12.9, sx * 0.55 + 0.3, -1.2, z0 + 13.3, GLOW_TEAL)
    prism_xz(p, [(0, z0 + 14.9), (0.8, z0 + 16.9), (0, z0 + 18.7), (-0.8, z0 + 16.9)], -0.25, 0.25, GOLD)
    box(p, -2.3, 1.2, z0 + 6.0, 2.3, 1.8, z0 + 11.6, MOSS_D)                                        # moss-grown cloak behind
    for k, (x, y, w, d) in enumerate(((-3.6, -2.0, 0.8, 1.4), (3.6, 1.5, 0.8, 1.4), (-1.0, 3.6, 1.4, 0.8))):
        block(p, x, y, 1.2, w, d, 0.4, (MOSS, MOSS_D)[k % 2], rng, taper=0.8, yaw_deg=10, jit=0.02)
    b.light("eyes", (0, -2.2, z0 + 13.1), (0.5, 1.0, 0.9), 14, 0.4)
    b.proxy("Box", "plinth", [8.0, 8.0, 3.0], [0, 0, 1.5])
    b.proxy("Box", "figure", [6.0, 4.0, 15.0], [0, 0, z0 + 7.5])
    b.extra["collisionNote"] = "plinth box and one body box; spear, shield and cloak are NOT collidable"
    return b


def build_garden_bed(rng):
    b = Build()
    p = b.body
    L, Wd, H = 16.0, 8.0, 1.8
    h, w = L / 2, Wd / 2
    box(p, -h, -w, 0, h, -w + 0.8, H, (WOOD_D, WOOD, WOOD_D))                               # long boards
    box(p, -h, w - 0.8, 0, h, w, H, (WOOD_D, WOOD, WOOD_D))
    box(p, -h, -w + 0.8, 0, -h + 0.8, w - 0.8, H, (WOOD_D, WOOD_L, WOOD_D))                 # end boards
    box(p, h - 0.8, -w + 0.8, 0, h, w - 0.8, H, (WOOD_D, WOOD_L, WOOD_D))
    box(p, -h + 0.8, -w + 0.8, 0.2, h - 0.8, w - 0.8, 1.45, SOIL)                           # soil, below the rim
    for k in range(14):                                                                      # clods
        x, y = rng.uniform(-h + 1.8, h - 1.8), rng.uniform(-w + 1.5, w - 1.5)
        block(p, x, y, 1.45, rng.uniform(0.8, 1.4), rng.uniform(0.8, 1.2), 0.2 + 0.013 * k, SOIL, rng, taper=0.8, yaw_deg=30, jit=0.02)
    for sy in (-1, 1):                                                                       # ivory capping rails with gold studs on the boards
        y0, y1 = (-w - 0.15, -w + 0.95) if sy < 0 else (w - 0.95, w + 0.15)
        box(p, -h - 0.15, y0, H, h + 0.15, y1, H + 0.4, IVORY)
        for i in range(4):
            x = -h + 2.0 + i * 4.0
            obox(p, Vector((x, sy * w, 0.9)), (0.45, 0.06, 0.45), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
    for sx in (-1, 1):
        box(p, sx * h - (0.95 if sx > 0 else 0.15), -w + 0.95, H, sx * h + (0.15 if sx > 0 else 0.95), w - 0.95, H + 0.4, IVORY)
        for sy in (-1, 1):
            box(p, sx * (h - 0.1) - 0.55, sy * (w - 0.1) - 0.55, -0.02, sx * (h - 0.1) + 0.55, sy * (w - 0.1) + 0.55, H + 0.7, WOOD_D)
            box(p, sx * (h - 0.1) - 0.7, sy * (w - 0.1) - 0.7, H + 0.7, sx * (h - 0.1) + 0.7, sy * (w - 0.1) + 0.7, H + 1.2, GOLD)
    b.socket("end-w", "bed-end", (-h, 0, 0), yaw=180, note="another garden-bed joins here (rows of beds)")
    b.socket("end-e", "bed-end", (h, 0, 0), yaw=0, note="another garden-bed joins here (rows of beds)")
    b.proxy("Box", "bed", [L + 0.3, Wd + 0.3, H + 1.2], [0, 0, (H + 1.2) / 2])
    b.extra["collisionNote"] = "one box proxy for the whole bed; the frame only, no plants and no soil collision"
    return b


def build_bridge_portal(rng):
    b = Build()
    p, nn = b.body, b.neon
    L, W = 8.0, BRIDGE_W
    for i in range(int(L)):
        box(p, -W / 2, -L / 2 + i, -1.0, W / 2, -L / 2 + i + 1, 0.0, (WOOD_D, (WOOD, WOOD_L)[i % 2], WOOD_D), tint=rng.uniform(0.97, 1.04))
    for sx in (-1, 1):
        x0, x1 = (W / 2, W / 2 + 1.2) if sx > 0 else (-W / 2 - 1.2, -W / 2)
        box(p, x0, -L / 2, -2.6, x1, L / 2, 0.25, IVORY)
        gx = x1 if sx > 0 else x0
        box(p, gx - (0 if sx > 0 else 0.25), -L / 2, -1.8, gx + (0.25 if sx > 0 else 0), L / 2, -1.0, GOLD)
    for y in (-2.5, 2.5):
        beam(p, Vector((-W / 2 + 0.5, y, -1.0)), Vector((W / 2 - 0.5, y, -1.0)), 0.55, WOOD_D)
    PX, ZS = 7.9, 9.0
    for sx in (-1, 1):
        x = sx * PX
        box(p, x - 1.5, -1.5, -2.6, x + 1.5, 1.5, 0.8, IVORY_D)
        box(p, x - 1.1, -1.1, 0.8, x + 1.1, 1.1, ZS - 0.7, IVORY)
        box(p, x - 1.25, -1.25, 3.0, x + 1.25, 1.25, 3.4, GOLD)
        box(p, x - 1.5, -1.5, ZS - 0.7, x + 1.5, 1.5, ZS, IVORY_D)
        beam(p, Vector((x, -1.0, 6.9)), Vector((x, -2.0, 6.9)), 0.18, GOLD)
        lantern_at(b, x, -2.0, 4.5, 0.55, 1.3, "lamp-l" if sx < 0 else "lamp-r", 24)
    ap = ogive_band(p, PX, ZS, 2.2, -1.1, 1.1, IVORY, 6, GOLD)
    obox(p, Vector((0, 0, ap + 1.2)), (0.9, 0.8, 1.3), Matrix.Rotation(math.radians(45), 3, "Y"), GOLD)
    pyramid(p, 0, 0, ap + 2.7, 0.5, ap + 4.0, 4, GOLD, math.pi / 4)
    beam(p, Vector((0, 0, ap - 0.9)), Vector((0, 0, ap - 1.5)), 0.12, GOLD)
    diamond(nn, 0, ap - 2.6, 0.9, 1.3, -0.15, 0.15, GLOW_GOLD)
    b.socket("s", "walk-end", (0, -L / 2, 0), yaw=270)
    b.socket("n", "walk-end", (0, L / 2, 0), yaw=90)
    b.walkpath("portal", "flat", [(0, y / 2) for y in range(-7, 8)], W)
    b.proxy("Box", "deck", [W, L, 1.2], [0, 0, -0.6], walkable=True)
    b.extra["collisionNote"] = "deck box proxy (walkable); the portal pillars, the arch, the lanterns and the trim are NOT collidable"
    return b


def build_landing_end(rng):
    b = Build()
    p = b.body
    W, D = 10.0, 6.0
    box(p, -5.8, -3.3, -6.0, 5.8, 3.3, -1.0, IVORY_D)                                        # stone plinth under the landing
    box(p, -5.95, -3.45, -1.7, 5.95, 3.45, -1.15, GOLD)
    for i in range(int(D)):
        box(p, -W / 2, -D / 2 + i, -1.0, W / 2, -D / 2 + i + 1, 0.0, (WOOD_D, (WOOD, WOOD_L)[i % 2], WOOD_D), tint=rng.uniform(0.97, 1.04))
    for sx in (-1, 1):
        box(p, sx * 5.45 - 0.45, -D / 2, -1.0, sx * 5.45 + 0.45, D / 2, 0.5, IVORY)           # curbs at both sides
    ys = (-D / 2 + 0.5, 0.0, D / 2 - 0.5)
    for sx in (-1, 1):
        for y in ys:
            post(p, sx * 5.45, y, 0.5, 3.4, w=0.9)
        for z, hw, cols in ((3.55, 0.28, GOLD), (2.0, 0.2, IVORY_D)):
            beam(p, Vector((sx * 5.45, ys[0], z)), Vector((sx * 5.45, ys[-1], z)), hw, cols)
    for z, hw, cols in ((3.55, 0.28, GOLD), (2.0, 0.2, IVORY_D)):                              # the far end is closed: the landing ends here
        beam(p, Vector((-5.45, ys[-1], z)), Vector((5.45, ys[-1], z)), hw, cols)
    for x in (-2.7, 0.0, 2.7):
        beam(p, Vector((x, ys[-1], 2.0)), Vector((x, ys[-1], 3.55)), 0.12, GOLD)
    for sx in (-1, 1):
        lantern_at(b, sx * 5.45, ys[-1], 4.35, 0.55, 1.3, "lamp-l" if sx < 0 else "lamp-r", 22)
    b.socket("in", "walk-end", (0, -D / 2, 0), yaw=270, note="joins the top or the bottom of a stair; the far end (+Y) is closed by a railing")
    b.walkpath("landing", "flat", [(0, y) for y in (-2.5, -1.5, -0.5, 0.5, 1.5)], W - 1.0)
    b.proxy("Box", "landing", [W + 1.8, D + 0.6, 6.0], [0, 0, -3.0], walkable=True)
    b.extra["collisionNote"] = "one box proxy for plinth and deck (walkable); railings and lanterns are NOT collidable"
    return b


HANG_PATH = [((7.0, 0.0, -0.4), 2.0), ((15.0, 0.0, 0.8), 1.7), ((22.0, 0.0, 1.2), 1.4), ((29.0, 0.0, 0.4), 1.1)]
HANG_AT = (1, 2, 3)


def hang_z(i):
    (x, y, z), r = HANG_PATH[i]
    return z - 0.924 * r - 0.4


def build_hanger(rng):
    b = Build()
    p = b.body
    sweep(p, [Vector(q) for q, _ in HANG_PATH], [r for _, r in HANG_PATH], BARK_L, sides=8, rot=math.pi / 8, tints=[1.0, 0.96, 1.04])
    beam(p, Vector((8.0, 0, -7.0)), Vector((19.0, 0, 0.2)), 0.65, WOOD_D)                   # knee brace
    box(p, 13.2, -3.0, -3.6, 14.4, 3.0, 3.4, IVORY)                                         # plate against the trunk skin
    box(p, 13.1, -3.2, 2.9, 14.5, 3.2, 3.5, GOLD)
    for i in HANG_AT:
        x = HANG_PATH[i][0][0]
        z = hang_z(i)
        box(p, x - 0.95, -0.95, z, x + 0.95, 0.95, z + 0.7, GOLD)                             # hook plate, seat of a hanging lantern
        box(p, x - 0.45, -0.45, z - 0.25, x + 0.45, 0.45, z, GOLD)
        b.socket(f"seat-{int(x)}", "hang-seat", (x, 0, z - 0.25), axis="z", note="the hang-mount of a lantern-hanging (or any hanging item) joins here")
    block(p, 19.0, 1.2, 1.9, 2.6, 1.5, 0.6, MOSS, rng, taper=0.8, yaw_deg=15, jit=0.03)
    b.socket("mount", "trunk-mount", (0, 0, 0), axis="z", note="mounts on a trunk mount socket (8 stud grid); the hanger grows along +X")
    b.proxy("Box", "arm", [24.0, 4.0, 3.4], [19.0, 0, 0.5])
    b.extra["collisionNote"] = "one box proxy along the arm (walkable by accident only); hooks, plate and brace are NOT collidable"
    return b


def build_mound(rng):
    b = Build()
    p, nn = b.body, b.neon
    rings = [(0.0, 13.5, 0.7), (1.1, 10.3, 0.5), (2.2, 7.4, 0.4), (2.8, 5.8, 0.2)]
    pts = []
    for z, r, jit in rings:
        pts += ring(0, 0, z, r, r, 12, yaw=math.radians(7), jit=jit, rng=rng)
    hull_part(p, pts, (MOSS, MOSS, SOIL), rng, ao=ao_ground(0.25, 2.5), noise=0.05)
    for k, (x, y, w, d, h_) in enumerate(((-7.5, -8.2, 3.2, 2.4, 1.6), (9.0, 6.2, 2.8, 2.2, 1.3), (-9.6, 4.6, 2.4, 2.0, 1.2), (5.6, -9.6, 2.6, 2.0, 1.1))):
        block(p, x, y, 0.0, w, d, h_, (STONE, IVORY_D)[k % 2], rng, taper=0.82, yaw_deg=30, jit=0.04)
    obox(p, Vector((-2.4, 5.2, 2.5 + 2.4)), (0.9, 0.8, 2.4), Matrix.Identity(3), STONE, tint=1.0, taper=0.8)     # a small standing stone beside the path
    for k, (x, y) in enumerate(((3.2, -5.0), (4.6, -5.8))):
        box(p, x - 0.2, y - 0.2, 2.6, x + 0.2, y + 0.2, 3.5 - 0.5 * k, STEM)
        column(nn, x, y, 3.5 - 0.5 * k, 4.0 - 0.5 * k, 0.8, 0.5, 6, GLOW_TEAL)
    b.light("mushrooms", (4.0, -5.4, 4.2), (0.4, 1.0, 0.9), 14, 0.4)
    b.walkpath("ramp", "ramp", [(x, 0) for x in range(-11, 12)], 8.0, maxSlopeDeg=40)
    b.proxy("Hull", "mound", [27.0, 27.0, 2.8], [0, 0, 1.4], walkable=True)
    b.extra["collisionNote"] = "one hull proxy for the mound (walkable, slope about 20 degrees); stones, standing stone and mushrooms are NOT collidable"
    return b


# ------------------------------------------------------------------ scene modules (2026-12-29): shrine stone, wooden bridge, fence, lantern post, flagstones, blossom trees, waterfall rim
ROCKG = [("#8D8798", "#A9A3B2", "#67616F"), ("#7E798B", "#9993A4", "#5C5766"), ("#9B94A2", "#B8B1BD", "#746E7C")]
FLAG = [("#9B95A3", "#BBB5C0", "#77717F"), ("#918B9B", "#AEA8B6", "#6F6977"), ("#A59EAA", "#C6BFC9", "#807A87"), ("#97909A", "#B5ADB6", "#736D76")]
JOINT = ("#625D6C", "#736E7D", "#4C4855")
PALE = ("#C3BCBC", "#DDD6D2", "#9B949A")
TIMBER = ("#94603A", "#B2784A", "#70462A")
TIMBER_L = ("#A66D42", "#C48854", "#7E5030")
TIMBER_D = ("#865334", "#A26842", "#623B24")
TEAL = ("#1F6A70", "#2A868C", "#154C51")
GEM = ("#3E8FE8", "#8CCBFF", "#2560B0")
PINK = [("#FF9ECF", "#FFBEE0", "#EC86BA"), ("#FFB4DA", "#FFD4EC", "#F096C6"), ("#FA8CC4", "#FFAAD6", "#E274AC")]
PINK_B = [("#F49ADC", "#FFBCEA", "#DA80C2"), ("#E690DA", "#F8B2EA", "#CC76C0"), ("#FFAEDA", "#FFCEEC", "#EA92C2")]


def pointed(cx, z0, w, shoulder, tip):
    """Pointed slab outline in x/z: flat foot, straight sides, gable."""
    return [(cx - w, z0), (cx + w, z0), (cx + w, shoulder), (cx, tip), (cx - w, shoulder)]


def leaf_xz(part, cx, cz, length, width, lean, y0, y1, cols):
    """Pointed leaf in the x/z plane; lean in degrees from straight up (positive = towards -x)."""
    a = math.radians(lean)
    ux, uz, vx, vz = -math.sin(a), math.cos(a), math.cos(a), math.sin(a)
    pts = [(cx + ux * u + vx * v, cz + uz * u + vz * v) for u, v in ((-length / 2, 0), (-length * 0.05, width / 2), (length / 2, 0), (-length * 0.05, -width / 2))]
    prism_xz(part, pts, y0, y1, cols)


def line_xz(part, pts, y, hw, cols):
    """Raised trim along a polyline in the x/z plane; every piece has its own half width so no two faces share a plane."""
    for k, (a, b) in enumerate(zip(pts, pts[1:])):
        beam(part, Vector((a[0], y, a[1])), Vector((b[0], y, b[1])), hw + 0.014 * (k % 3), cols, up=Vector((0, 1, 0)))


def build_shrine_stone(rng):
    b = Build()
    p = b.body
    box(p, -6.8, -2.7, 0.0, 6.8, 2.7, 1.2, PALE, taper=0.97)
    prism_xz(p, pointed(0, 1.1, 3.8, 8.7, 12.4), -0.9, 1.1, PALE)
    prism_xz(p, pointed(0, 1.15, 3.0, 8.3, 11.3), -1.05, -0.7, IVORY_D)                 # raised inner field
    # coping stones on the gable
    for s in (-1, 1):
        beam(p, Vector((s * 4.15, 0.1, 8.6)), Vector((s * 0.15, 0.1, 12.55 + 0.02 * s)), 0.55 + 0.02 * s, PALE, up=Vector((0, 1, 0)))
    box(p, -0.55, -0.55, 12.4, 0.55, 0.75, 13.3, GOLD, taper=0.35)
    line_xz(p, [(-2.9, 4.6), (-2.9, 8.2), (0.0, 11.0), (2.9, 8.2), (2.9, 4.6), (0.0, 1.9), (-2.9, 4.6)], -1.1, 0.24, GOLD)
    arc_band(p, 0.0, 4.7, 1.45, 1.95, 0.0, 2 * math.pi, 16, -1.3, -0.95, GOLD)
    # faceted blue gem
    ring_pts = lambda r, y: [Vector((r * math.cos(math.radians(45 * k + 22.5)), y, 4.7 + r * math.sin(math.radians(45 * k + 22.5)))) for k in range(8)]
    b.neon.solid(ring_pts(1.38, -1.0), ring_pts(1.15, -1.55), GEM)
    b.neon.solid(ring_pts(0.7, -1.47), Vector((0.0, -2.0, 4.7)), ("#7CC4FF", "#B8E2FF", "#4E9AE0"), apex=True, caps=False)
    # gold leaf emblem
    beam(p, Vector((0, -1.12, 6.5)), Vector((0, -1.12, 8.0)), 0.17, GOLD, up=Vector((0, 1, 0)))
    leaf_xz(p, 0.0, 9.0, 2.8, 1.15, 0, -1.34, -0.95, GOLD)
    leaf_xz(p, -1.1, 7.95, 2.3, 0.95, 40, -1.28, -0.9, GOLD)
    leaf_xz(p, 1.1, 7.95, 2.3, 0.95, -40, -1.26, -0.88, GOLD)
    for s in (-1, 1):
        px = s * 5.15
        box(p, px - 1.4, -1.5, 1.1, px + 1.4, 1.5, 6.2, PALE, taper=0.95)
        box(p, px - 1.65, -1.75, 6.15, px + 1.65, 1.75, 6.9, PALE)
        box(p, px - 1.5, -1.6, 5.75, px + 1.5, 1.6, 6.17, GOLD)
        pyramid(p, px, 0.0, 6.85, 1.5, 8.3, 4, PALE, math.pi / 4)
        prism_xz(p, [(px - 0.98, 5.45), (px + 0.98, 5.45), (px + 0.98, 3.0), (px, 1.75), (px - 0.98, 3.0)], -1.62, -1.3, GOLD)
        prism_xz(p, [(px - 0.7, 5.2), (px + 0.7, 5.2), (px + 0.7, 3.1), (px, 2.2), (px - 0.7, 3.1)], -1.72, -1.45, TEAL)
    line_xz(p, [(-2.6, 3.4), (-2.6, 8.0), (0.0, 10.6), (2.6, 8.0), (2.6, 3.4), (-2.6, 3.4)], 1.14, 0.2, GOLD)
    leaf_xz(p, 0.0, 6.8, 3.4, 1.4, 0, 0.95, 1.3, GOLD)
    b.light("gem", (0, -2.4, 4.7), (0.45, 0.7, 1.0), 14, 0.7)
    b.proxy("Box", "step", [13.6, 5.4, 1.2], [0, 0, 0.6], walkable=True)
    b.proxy("Box", "slab", [7.6, 2.2, 11.2], [0, 0.1, 6.8])
    for s in (-1, 1):
        b.proxy("Box", "pillar-" + ("l" if s < 0 else "r"), [3.0, 3.2, 5.8], [s * 5.15, 0, 4.1])
    return b


WB_L, WB_W, WB_H = 32.0, 10.0, 4.0


def wb_z(y):
    return WB_H * (1 - (y / (WB_L / 2)) ** 2)


def build_bridge_wood(rng):
    b = Build()
    p = b.body
    n = 16
    for i in range(n):
        y0, y1 = -WB_L / 2 + 2 * i, -WB_L / 2 + 2 * i + 2
        z0, z1 = wb_z(y0), wb_z(y1)
        hw = WB_W / 2 + 0.5 + 0.02 * (i % 2)
        top = [Vector((-hw, y0, z0)), Vector((hw, y0, z0)), Vector((hw, y1, z1)), Vector((-hw, y1, z1))]
        p.solid([v - Vector((0, 0, 1.0)) for v in top], top, (TIMBER_L, TIMBER)[i % 2], tint=rng.uniform(0.96, 1.05))
    humps = ((-15.6, -0.15), (0.15, 15.6))
    for s in (-1, 1):
        x = s * 5.75
        for h, (ya, yb) in enumerate(humps):
            steps = 8
            ys = [ya + (yb - ya) * k / steps for k in range(steps + 1)]
            rail = [Vector((x, y, wb_z(y) + 1.25 + 1.75 * math.sin(math.pi * k / steps) ** 0.7)) for k, y in enumerate(ys)]
            sweep(p, rail, [0.68 + 0.02 * h] * len(rail), TIMBER_D, sides=4, flat=(1.0, 1.0), tints=[1.0, 1.06, 0.97, 1.04, 0.98, 1.05, 0.96, 1.02])
            for k in range(steps):
                ym = (ys[k], ys[k + 1])
                bot = [Vector((x - 0.42, ym[0], wb_z(ym[0]) - 0.7)), Vector((x + 0.42, ym[0], wb_z(ym[0]) - 0.7)),
                       Vector((x + 0.42, ym[1], wb_z(ym[1]) - 0.7)), Vector((x - 0.42, ym[1], wb_z(ym[1]) - 0.7))]
                top = [Vector((v.x, v.y, rail[k + j].z - 0.3)) for v, j in zip(bot, (0, 0, 1, 1))]
                p.solid(bot, top, (TIMBER, TIMBER_L)[k % 2])
        for y in (-15.3, 0.0, 15.3):                                   # knots where the humps meet
            z = wb_z(y)
            box(p, x - 0.92, y - 0.72, z - 1.3, x + 0.92, y + 0.72, z + 2.05, TIMBER_D, taper=0.9)
            box(p, x - 0.72, y - 0.54, z + 2.0, x + 0.72, y + 0.54, z + 2.35, GOLD)
        # arch under the deck: springs below the ends, meets the deck in the middle
        arch = [Vector((s * 4.6, y, wb_z(y) * 1.35 - 4.2)) for y in [-15.0 + 3.75 * k for k in range(9)]]
        sweep(p, arch, [0.62] * 9, TIMBER_D, sides=4)
        for y in (-7.5, 7.5):
            z = wb_z(y)
            beam(p, Vector((s * 4.6, y, z * 1.35 - 4.2)), Vector((s * 4.6, y, z - 0.6)), 0.4, TIMBER)
    for y in (-12.0, -4.0, 4.0, 12.0):
        beam(p, Vector((-4.6, y, wb_z(y) - 1.25)), Vector((4.6, y, wb_z(y) - 1.25)), 0.35, TIMBER)
    b.socket("s", "walk-end", (0, -WB_L / 2, 0), yaw=270)
    b.socket("n", "walk-end", (0, WB_L / 2, 0), yaw=90)
    b.walkpath("bridge", "ramp", [(0, y / 2) for y in range(-32, 33)], WB_W, maxSlopeDeg=30)
    for k in range(4):
        y0, y1 = -16.0 + 8 * k, -8.0 + 8 * k
        z0, z1 = wb_z(y0), wb_z(y1)
        ang = math.degrees(math.atan2(z1 - z0, 8.0))
        length, zc, yc = math.hypot(8.0, z1 - z0), (z0 + z1) / 2, (y0 + y1) / 2
        b.proxy("Box", f"span-{k}", [WB_W, length, 1.0], [0, yc, zc - 0.5 / math.cos(math.radians(ang))], rotX=ang, walkable=True)
        for s in (-1, 1):
            b.proxy("Box", f"parapet-{'l' if s < 0 else 'r'}-{k}", [1.4, length, 3.6], [s * 5.75, yc, zc + 1.4], rotX=ang)
    b.extra["collisionNote"] = "walkable deck as four sloped boxes (rotX) and a parapet wall of four boxes on each side; arch and struts are NOT collidable"
    return b


def fence_post(p, x0, x1, cap=True):
    box(p, x0, -0.7, 0.0, x1, 0.7, 4.6, TIMBER)
    box(p, x0 - (0.0 if abs(x0) == 4.0 else 0.2), -0.9, 4.6, x1 + (0.0 if abs(x1) == 4.0 else 0.2), 0.9, 5.1, GOLD)


def build_fence_rail(rng):
    b = Build()
    p = b.body
    fence_post(p, -4.0, -3.3)                      # half posts: two neighbours make one whole post
    fence_post(p, 3.3, 4.0)
    for z0, z1 in ((1.35, 2.15), (3.1, 3.95)):
        box(p, -3.4, -0.3, z0, 3.4, 0.3, z1, TIMBER_L)
    b.socket("end-l", "fence-end", (-4, 0, 0), yaw=180)
    b.socket("end-r", "fence-end", (4, 0, 0), yaw=0)
    b.proxy("Box", "fence", [8.0, 0.8, 5.1], [0, 0, 2.55])
    b.extra["collisionNote"] = "one box over the whole segment, 5.1 studs high"
    return b


def build_lantern_post_wood(rng):
    b = Build()
    p = b.body
    box(p, -1.5, -1.5, 0.0, 1.5, 1.5, 3.3, PALE, taper=0.94)
    box(p, -1.75, -1.75, 3.25, 1.75, 1.75, 3.9, PALE)
    box(p, -1.05, -1.05, 3.85, 1.05, 1.05, 4.75, GOLD)
    box(p, -0.7, -0.7, 4.7, 0.7, 0.7, 12.6, TIMBER)
    box(p, -0.9, -0.9, 12.0, 0.9, 0.9, 12.55, GOLD)
    pyramid(p, 0, 0, 12.55, 0.95, 14.1, 4, GOLD, math.pi / 4)
    beam(p, Vector((0.3, 0, 11.4)), Vector((4.2, 0, 11.4)), 0.36, TIMBER_L)
    beam(p, Vector((0.4, 0, 8.7)), Vector((2.6, 0, 11.3)), 0.26, TIMBER_D)
    box(p, 4.1, -0.45, 10.95, 4.55, 0.45, 11.85, GOLD)
    x = 3.6
    beam(p, Vector((x, 0, 11.2)), Vector((x, 0, 9.9)), 0.11, TIMBER_D)
    box(p, x - 0.55, -0.55, 9.85, x + 0.55, 0.55, 10.15, TIMBER_D)
    pyramid(p, x, 0, 9.2, 1.55, 10.0, 4, TIMBER_D, math.pi / 4)
    box(p, x - 0.95, -0.95, 8.9, x + 0.95, 0.95, 9.25, TIMBER_D)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box(p, x + sx * 0.72 - 0.13, sy * 0.72 - 0.13, 7.0, x + sx * 0.72 + 0.13, sy * 0.72 + 0.13, 8.95, TIMBER_D)
    box(p, x - 0.95, -0.95, 6.7, x + 0.95, 0.95, 7.05, TIMBER_D)
    box(p, x - 0.4, -0.4, 6.4, x + 0.4, 0.4, 6.75, GOLD)
    box(b.neon, x - 0.68, -0.68, 7.02, x + 0.68, 0.68, 8.93, ("#FFB347", "#FFD98A", "#E08A20"))
    b.light("lamp", (x, 0, 8.0), LAMP_COLOR, 24, 1.0)
    b.proxy("Box", "foot", [3.2, 3.2, 3.9], [0, 0, 1.95])
    b.proxy("Box", "post", [1.4, 1.4, 8.7], [0, 0, 8.25])
    b.extra["collisionNote"] = "boxes on the stone foot and the post; arm and hanging lantern are NOT collidable"
    return b


def flagstone(p, pts, rng):
    """One flagstone: convex outline, top exactly on the walking surface z = 0, bottom sunk in the joint bed."""
    c = sum((Vector((x, y, 0)) for x, y in pts), Vector()) / len(pts)
    top = [Vector((x, y, 0.0)) for x, y in pts]
    bot = [Vector((x + (x - c.x) * 0.03, y + (y - c.y) * 0.03, -0.35)) for x, y in pts]
    p.solid(bot, top, rng.choice(FLAG), tint=rng.uniform(0.96, 1.05))


def split(rng, a, b, lo, hi):
    """Cut [a, b] into pieces of lo..hi."""
    n = max(1, int(round((b - a) / ((lo + hi) / 2))))
    w = [rng.uniform(lo, hi) for _ in range(n)]
    k = (b - a) / sum(w)
    out = [a]
    for v in w:
        out.append(out[-1] + v * k)
    out[-1] = b
    return out


GAP = 0.13


def build_path_straight(rng):
    b = Build()
    p = b.body
    box(p, -6.0, -8.0, -0.6, 6.0, 8.0, -0.12, JOINT)
    rows = split(rng, -8.0, 8.0, 2.8, 3.7)
    for y0, y1 in zip(rows, rows[1:]):
        xs = split(rng, -6.0, 6.0, 2.6, 5.0)
        for i, (x0, x1) in enumerate(zip(xs, xs[1:])):
            e0 = -rng.uniform(0.0, 0.4) if i == 0 else 0.0
            e1 = rng.uniform(0.0, 0.4) if i == len(xs) - 2 else 0.0
            flagstone(p, [(x0 + GAP + e0, y0 + GAP), (x1 - GAP + e1, y0 + GAP), (x1 - GAP + e1, y1 - GAP), (x0 + GAP + e0, y1 - GAP)], rng)
    b.socket("s", "walk-end", (0, -8, 0), yaw=270)
    b.socket("n", "walk-end", (0, 8, 0), yaw=90)
    b.walkpath("path", "flat", [(0, y) for y in range(-8, 9)], 10.0)
    b.proxy("Box", "path", [12.0, 16.0, 0.6], [0, 0, -0.3], walkable=True)
    return b


CURVE_R = 16.0


def build_path_curve(rng):
    """Quarter bend: enters at (0, -8) heading +Y, leaves at (16, 8) heading +X."""
    b = Build()
    p = b.body
    pt = lambda r, a: (CURVE_R - r * math.cos(math.radians(a)), -8.0 + r * math.sin(math.radians(a)))
    for k in range(9):
        a0, a1 = k * 10.0, k * 10.0 + 10.0
        quad = [pt(10.0, a0), pt(22.0, a0), pt(22.0, a1), pt(10.0, a1)]
        p.solid([Vector((x, y, -0.6)) for x, y in quad], [Vector((x, y, -0.12)) for x, y in quad], JOINT)
    for r0, r1, cuts in ((10.0, 13.8, 4), (13.8, 18.0, 6), (18.0, 22.0, 7)):
        arcs = split(rng, 0.0, 90.0, 90.0 / cuts * 0.8, 90.0 / cuts * 1.2)
        for a0, a1 in zip(arcs, arcs[1:]):
            g0, g1 = math.degrees(GAP / r0), math.degrees(GAP / r1)
            flagstone(p, [pt(r0 + GAP, a0 + g0), pt(r1 - GAP, a0 + g1), pt(r1 - GAP, a1 - g1), pt(r0 + GAP, a1 - g0)], rng)
    b.socket("s", "walk-end", (0, -8, 0), yaw=270)
    b.socket("e", "walk-end", (16, 8, 0), yaw=0)
    b.walkpath("path", "flat", [pt(CURVE_R, a) for a in range(0, 91, 3)], 10.0)
    half = math.radians(5)                                     # nine tangential boxes that cover the whole slab ring 10..22
    inner, outer = 10.0 * math.cos(half), 22.0
    for k in range(9):
        a = 5.0 + 10 * k
        c = pt((inner + outer) / 2, a)
        b.proxy("Box", f"path-{k}", [outer - inner, 2 * outer * math.sin(half), 0.6], [c[0], c[1], -0.3], yaw=-a, walkable=True)
    return b


def build_path_plaza(rng):
    b = Build()
    p = b.body
    box(p, -12.0, -12.0, -0.6, 12.0, 12.0, -0.12, JOINT)
    cells = [-12.0, -8.6, -4.4, 4.4, 8.6, 12.0]
    for j, (y0, y1) in enumerate(zip(cells, cells[1:])):
        for i, (x0, x1) in enumerate(zip(cells, cells[1:])):
            if i == 2 and j == 2:
                continue
            wide, deep = x1 - x0, y1 - y0
            xs = split(rng, x0, x1, 2.9, 4.6) if wide > 5 else [x0, x1]
            ys = split(rng, y0, y1, 2.9, 4.6) if deep > 5 else [y0, y1]
            for a0, a1 in zip(xs, xs[1:]):
                for c0, c1 in zip(ys, ys[1:]):
                    flagstone(p, [(a0 + GAP, c0 + GAP), (a1 - GAP, c0 + GAP), (a1 - GAP, c1 - GAP), (a0 + GAP, c1 - GAP)], rng)
    # medallion: ivory square turned by 45 degrees with a gold leaf sprig, four corner stones
    r = 4.4 - GAP
    for sx in (-1, 1):
        for sy in (-1, 1):
            flagstone(p, [(sx * GAP, sy * r), (sx * r, sy * r), (sx * r, sy * GAP)][::1], rng)
    prism(p, [(0, -r + 0.1), (r - 0.1, 0), (0, r - 0.1), (-r + 0.1, 0)], -0.3, 0.0, IVORY)
    for cx, cy, lean, size in ((0.0, 0.7, 0, 3.2), (-1.15, -0.25, 42, 2.4), (1.15, -0.25, -42, 2.4)):
        a = math.radians(lean)
        ux, uy, vx, vy = -math.sin(a), math.cos(a), math.cos(a), math.sin(a)
        prism(p, [(cx + ux * u + vx * v, cy + uy * u + vy * v) for u, v in ((-size / 2, 0), (0, -size * 0.2), (size / 2, 0), (0, size * 0.2))], -0.2, 0.012 + 0.006 * (lean != 0) + 0.006 * (lean > 0), GOLD)
    box(p, -0.16, -2.2, -0.2, 0.16, -0.2, 0.006, GOLD)
    for name, pos, yaw in (("s", (0, -12, 0), 270), ("n", (0, 12, 0), 90), ("e", (12, 0, 0), 0), ("w", (-12, 0, 0), 180)):
        b.socket(name, "walk-end", pos, yaw=yaw)
    b.walkpath("ns", "flat", [(0, y) for y in range(-12, 13)], 10.0)
    b.walkpath("ew", "flat", [(x, 0) for x in range(-12, 13)], 10.0)
    b.proxy("Box", "plaza", [24.0, 24.0, 0.6], [0, 0, -0.3], walkable=True)
    return b


def flower(p, at, normal, size, rng, pal):
    """Five petals (thin closed kites) around a pale heart, facing `normal`."""
    n = Vector(normal).normalized()
    u = n.orthogonal().normalized()
    v = n.cross(u)
    turn = rng.uniform(0, 2 * math.pi)
    cols = rng.choice(pal)
    for k in range(5):
        a = turn + k * 2 * math.pi / 5
        d = lambda ang, r, h: Vector(at) + (u * math.cos(ang) + v * math.sin(ang)) * r + n * h
        outline = [(a, size * 0.08), (a - 0.55, size * 0.8), (a, size), (a + 0.55, size * 0.8)]
        p.solid([d(x, r, -0.12) for x, r in outline], [d(x, r, 0.1 + 0.012 * k) for x, r in outline], cols, tint=rng.uniform(0.97, 1.05))
    obox(p, Vector(at) + n * 0.15, (size * 0.17, size * 0.17, 0.16), Matrix((u, v, n)).transposed(), ("#FFE9A8", "#FFF3C8", "#E0C070"))


def seat_on(faces, centre, at, lift):
    """`at` pulled in along the ray from `centre` so that it sits at most `lift` above the convex surface `faces`."""
    ray = (at - centre).normalized()
    far = 0.0
    for f in faces:
        for a, b in zip(f[1:], f[2:]):
            hit = intersect_ray_tri(f[0], a, b, ray, centre, True)
            if hit is not None:
                far = max(far, (hit - centre).length)
    if far and (at - centre).length > far + lift:
        return centre + ray * (far + lift)
    return at


def blossom_cloud(p, centre, radii, count, size, rng, pal):
    """Leafy core of jittered blocks with flowers spread evenly over its upper surface."""
    c = Vector(centre)
    rx, ry, rz_ = radii
    lump = []
    for k in range(34):                                    # one rounded low-poly leaf mass
        up = 1 - 2 * (k + 0.5) / 34
        flat = math.sqrt(1 - up * up)
        r = rng.uniform(0.8, 0.95)
        lump.append(c + Vector((flat * math.cos(k * 2.39996) * rx * r, flat * math.sin(k * 2.39996) * ry * r, max(up, -0.7) * rz_ * r)))
    first = len(p.faces)
    hull_part(p, lump, pal[0], rng, noise=0.05)
    mass = [f for f, _ in p.faces[first:]]
    turn = rng.uniform(0, 6)
    for k in range(count):
        up = 0.98 - 1.3 * (k + 0.5) / count
        flat = math.sqrt(max(0.0, 1 - up * up))
        a = turn + k * 2.39996
        d = Vector((flat * math.cos(a), flat * math.sin(a), up))
        at = c + Vector((d.x * rx, d.y * ry, d.z * rz_)) * rng.uniform(0.97, 1.06)
        at = seat_on(mass, c, at, 0.05)                    # the leaf mass is smaller than the ellipsoid: no floating flowers
        flower(p, at, Vector((d.x / rx, d.y / ry, d.z / rz_ + 0.25 / rz_)), size * rng.uniform(0.85, 1.15), rng, pal)


def limb(p, pts, radii, cols=TIMBER):
    sweep(p, pts, radii, cols, sides=6, tints=[1.0, 0.95, 1.04, 0.97, 1.03, 0.96][:len(pts) - 1])


def roots(p, n, r, length, rng, turn=0.3):
    for k in range(n):
        a = turn + 2 * math.pi * k / n
        d = Vector((math.cos(a), math.sin(a), 0))
        limb(p, [d * r * 0.4 + Vector((0, 0, 2.2)), d * r + Vector((0, 0, 0.8)), d * (r + length) + Vector((0, 0, 0.25 + 0.01 * k))], [r * 0.55, r * 0.42, 0.25], TIMBER_D)


def build_blossom_a(rng):
    """Broad leaning tree."""
    b = Build()
    p = b.body
    limb(p, [(0, 0, 0.1), (0.5, 0.2, 4.0), (-0.6, 0.1, 8.0), (0.3, -0.2, 11.0), (0.8, 0, 14.0)], [2.3, 1.75, 1.55, 1.35, 1.0])
    roots(p, 5, 1.7, 3.2, rng)
    for pts, radii in (([(-0.4, 0.1, 8.0), (-4.0, 0.6, 11.0), (-6.5, 0.8, 14.0)], [1.1, 0.8, 0.5]),
                       ([(0.3, -0.2, 9.8), (3.8, -1.0, 12.0), (6.8, -1.4, 14.2)], [1.05, 0.75, 0.45]),
                       ([(0.2, 0, 10.5), (0.8, 3.0, 13.5), (0.6, 4.8, 15.8)], [0.9, 0.65, 0.4]),
                       ([(0.1, -0.2, 11.0), (-1.2, -3.0, 13.8), (-1.6, -4.6, 15.6)], [0.85, 0.6, 0.4])):
        limb(p, pts, radii)
    for centre, radii, count in (((0.8, 0.0, 18.3), (5.4, 5.2, 4.1), 12), ((-7.0, 1.0, 15.8), (4.4, 4.2, 3.1), 10), ((7.4, -1.6, 15.8), (4.2, 4.0, 3.0), 10),
                                 ((0.6, 5.6, 16.6), (3.8, 3.7, 2.8), 7), ((-2.0, -5.0, 16.4), (3.7, 3.5, 2.7), 7)):
        blossom_cloud(p, centre, radii, count, 1.45, rng, PINK)
    b.proxy("Hull", "trunk", [3.6, 3.6, 12.0], [0, 0, 6.0])
    b.extra["collisionNote"] = "one round hull on the trunk; roots, branches and blossoms are NOT collidable"
    return b


def build_blossom_b(rng):
    """Smaller tree with two twisting stems and a tall lilac-pink crown."""
    b = Build()
    p = b.body
    limb(p, [(0.5, 0, 0.1), (-0.6, 0.3, 3.4), (-1.8, 0.2, 6.8), (-2.6, 0, 9.8)], [1.75, 1.25, 1.0, 0.65])
    limb(p, [(-0.4, 0.1, 0.15), (0.8, -0.3, 3.8), (2.0, -0.2, 7.4), (1.9, 0.2, 12.0)], [1.45, 1.1, 0.9, 0.55])
    roots(p, 4, 1.5, 2.4, rng, turn=0.9)
    limb(p, [(1.6, -0.2, 6.4), (3.8, 1.4, 8.6), (4.6, 2.0, 10.4)], [0.6, 0.45, 0.3])
    for centre, radii, count in (((1.6, 0.2, 14.4), (4.2, 4.1, 3.8), 13), ((-3.4, 0.0, 11.4), (3.8, 3.6, 3.0), 10), ((4.6, 2.0, 11.2), (2.9, 2.8, 2.4), 6),
                                 ((-0.4, -2.6, 11.8), (2.8, 2.6, 2.2), 5)):
        blossom_cloud(p, centre, radii, count, 1.25, rng, PINK_B)
    b.proxy("Hull", "trunk", [3.4, 3.4, 9.0], [0, 0, 4.5])
    b.extra["collisionNote"] = "one round hull on the trunk; roots, branches and blossoms are NOT collidable"
    return b


def rock(p, cx, cy, z0, w, d, h, rng, moss=False):
    cols = rng.choice(ROCKG)
    z0 -= 0.017 * (len(p.faces) % 11)                    # foot faces of neighbouring rocks never share a plane
    h += 0.017 * (len(p.faces) % 11)
    if h > 4.0:                                            # tall rocks are two shifted blocks, so no smooth columns
        cut = h * rng.uniform(0.42, 0.62)
        block(p, cx, cy, z0, w * 1.04, d * 1.04, cut, cols, rng, taper=0.9, yaw_deg=8, jit=0.22)
        block(p, cx + rng.uniform(-0.2, 0.2), cy + rng.uniform(-0.1, 0.35), z0 + cut - 0.25, w * 0.9, d * 0.86, h - cut + 0.25, rng.choice(ROCKG), rng, taper=0.86, yaw_deg=12, jit=0.22)
    else:
        block(p, cx, cy, z0, w, d, h, cols, rng, taper=0.86, yaw_deg=10, jit=0.22)
    if moss:
        block(p, cx + rng.uniform(-0.3, 0.3), cy + rng.uniform(-0.2, 0.3), z0 + h - 0.35, w * 0.7, d * 0.68, rng.uniform(0.75, 1.0), rng.choice((MOSS, MOSS_D)), rng, taper=0.8, yaw_deg=16, jit=0.14)


def build_waterfall_rim(rng):
    """Stepped rock frame of a waterfall: two sills and flanks, a low pool kerb in front. No water geometry."""
    b = Build()
    p = b.body
    # sills of the channel (x -4..4): upper lip at z 12, middle ledge at z 6
    for k, x in enumerate((-2.7, 0.0, 2.7)):
        rock(p, x, 7.2 + 0.25 * (k % 2), 0.0, 3.0, 5.4, 11.6 + 0.12 * k, rng)
        rock(p, x, 2.0 + 0.3 * (k % 2), 0.0, 3.0, 5.6, 5.6 + 0.14 * k, rng)
    for s in (-1, 1):
        rock(p, s * 6.3, 7.4, 0.0, 4.6, 5.8, 13.6 + 0.3 * s, rng, moss=True)
        rock(p, s * 10.2, 8.0, 0.0, 4.4, 5.0, 9.6 - 0.4 * s, rng, moss=True)
        rock(p, s * 5.9, 2.2, 0.0, 4.0, 5.4, 7.7 + 0.2 * s, rng, moss=True)
        rock(p, s * 9.6, 2.8, 0.0, 4.2, 5.0, 5.0 + 0.3 * s, rng, moss=True)
        rock(p, s * 12.4, 5.6, 0.0, 3.0, 4.6, 4.2, rng)
        rock(p, s * 8.9, -2.6, 0.0, 3.8, 4.6, 2.9 + 0.2 * s, rng, moss=s < 0)
        rock(p, s * 7.4, -6.6, 0.0, 3.4, 3.8, 1.7 + 0.15 * s, rng)
    for k, x in enumerate((-4.6, -1.5, 1.6, 4.7)):                    # kerb of the plunge pool
        rock(p, x, -8.6 - 0.25 * (k % 2), 0.0, 3.0, 2.4, 1.0 + 0.11 * k, rng)
    lip = lambda name, y, z: {"name": name, "lipStuds": [0.0, y, z], "widthStuds": 8.0}
    b.extra["water"] = {"rule": "rim only: the water is real, enterable, animated water (terrain water, beams, particles) built in Studio; this module has no water mesh",
                        "falls": [dict(lip("upper", 4.6, 12.1), footStuds=[0.0, 3.6, 6.2]), dict(lip("lower", -0.9, 6.2), footStuds=[0.0, -2.2, 0.4])],
                        "pool": {"xStuds": [-5.5, 5.5], "yStuds": [-7.4, -0.8], "surfaceZ": 0.8}, "studioFit": "UNVERIFIED in Studio"}
    for s in (-1, 1):
        side = "l" if s < 0 else "r"
        b.proxy("Box", f"back-{side}", [8.6, 5.6, 9.6], [s * 8.2, 7.6, 4.8])
        b.proxy("Box", f"ledge-{side}", [7.6, 5.2, 5.2], [s * 7.6, 2.4, 2.6])
        b.proxy("Box", f"front-{side}", [3.6, 7.8, 1.8], [s * 8.2, -4.4, 0.9])
    b.proxy("Box", "sill-top", [8.4, 5.4, 11.4], [0, 7.3, 5.7])
    b.proxy("Box", "sill-mid", [8.4, 5.6, 5.4], [0, 2.1, 2.7])
    b.proxy("Box", "kerb", [12.4, 2.4, 1.0], [0, -8.7, 0.5])
    b.extra["collisionNote"] = "boxes on flanks, sills and kerb; the channel and the pool stay open"
    return b


# ------------------------------------------------------------------ table
def A(fn, seed, cat, tris, summary, tags, ground, pivot=None, **kw):
    d = dict(fn=fn, seed=seed, cat=cat, tris=tris, summary=summary, tags=["elfland", "toy", "elf", "blocky"] + tags, ground=ground,
             pivot=pivot or "ground at the object centre (x = 0, y = 0, z = 0 at the ground)", snap=SNAP_RULES)
    d.update(kw)
    return d


PIV_TREE = "tree axis at the module bottom (x = 0, y = 0, z = 0); stacks on the 8 stud grid"
PIV_SURF = "walking surface level at z = 0 (deck bottom at z = -1.5); x = y = 0 at the tree axis or the module centre"
SNAP = SNAP_RULES
ASSETS = {}


def add(aid, *a, **kw):
    ASSETS["env-elfland-" + aid] = A(*a, **kw)


GT = "forest floor, flat ground; trees stand on ground tiles at z = tile top"
add("tree-root-base", build_root_base, 201, "vegetation", 2200, "Giant tree root base: flared trunk foot with grooved two-tone bark, knots, buttress ribs, moss, 11 twisting roots with rootlets, a pointed door recess with lanterns and two steps, about 24 studs high and 60 wide.",
    ["tree", "giant", "root", "trunk", "door"], GT, PIV_TREE, spacing=70, with_=["env-elfland-tree-trunk-a", "env-elfland-tree-trunk-b", "env-elfland-ground-roots"], snap=SNAP_RULES)
add("tree-trunk-a", build_trunk_a, 202, "vegetation", 900, "Giant tree trunk segment A: 32 studs of twisted bark with inward grooves, light and dark bark faces, knots, plates, moss patches and hanging vines, 28 studs across; stacks on the 8 stud grid.",
    ["tree", "giant", "trunk", "stackable"], "stacks on tree-root-base or another trunk", PIV_TREE, with_=["env-elfland-tree-trunk-b"], snap=SNAP_RULES)
add("tree-trunk-b", build_trunk_b, 203, "vegetation", 900, "Giant tree trunk segment B: 32 studs with the same grooved bark, knots, moss and vines, twists the other way than A so stacked trunks look grown rather than extruded.",
    ["tree", "giant", "trunk", "stackable"], "stacks on tree-root-base or another trunk", PIV_TREE, with_=["env-elfland-tree-trunk-a"], snap=SNAP_RULES)
add("tree-fork-top", build_fork_top, 204, "vegetation", 1200, "Giant tree fork: the trunk splits into three grooved limbs with cut branch stubs, buttress ribs and moss, and a flat crown seat, 24 studs high.",
    ["tree", "giant", "fork", "crown-seat"], "tops a stacked trunk", PIV_TREE, with_=["env-elfland-tree-crown-green"], snap=SNAP_RULES)
add("tree-limb-a", build_limb_a, 205, "vegetation", 1000, "Heavy horizontal limb, about 46 studs, grooved two-tone bark with knots, moss and a hanging vine, whose tip carries a deck-32 support point.",
    ["tree", "limb", "branch", "support"], "mounts on a trunk side on the 8 stud grid", "mount point on the trunk axis (x = 0, y = 0, z = 0); the limb grows along +X", spacing=10, snap=SNAP_RULES)
add("tree-limb-b", build_limb_b, 206, "vegetation", 900, "Rising limb, 34 studs, grooved bark with knots and moss, two cut-end twigs and a stub; its tip takes a crown lobe.",
    ["tree", "limb", "branch", "crown-seat"], "mounts on a trunk side on the 8 stud grid", "mount point on the trunk axis (x = 0, y = 0, z = 0); the limb grows along +X", spacing=10, snap=SNAP_RULES)
add("tree-crown-green", build_crown_green, 207, "vegetation", 1500, "Giant green crown: stepped layers of leaf blocks with lighter top leaves, gap-filling cubes and a few hanging tufts, about 62 studs wide and 34 high.",
    ["tree", "giant", "crown", "leaves", "green"], "sits on tree-fork-top (crown-mount)", "centre bottom (z = 0 at the crown seat)", spacing=40, snap=SNAP_RULES)
add("tree-crown-gold", build_crown_gold, 208, "vegetation", 1500, "Giant golden-green crown, same shape as the green one with warm yellow-green leaf blocks.",
    ["tree", "giant", "crown", "leaves", "gold"], "sits on tree-fork-top (crown-mount)", "centre bottom (z = 0 at the crown seat)", spacing=40, snap=SNAP_RULES)
add("tree-crown-blossom", build_crown_blossom, 209, "vegetation", 1800, "Giant pale pink blossom crown with pink and lilac leaf blocks and small white petal cubes.",
    ["tree", "giant", "crown", "blossom", "pink"], "sits on tree-fork-top (crown-mount)", "centre bottom (z = 0 at the crown seat)", spacing=40, snap=SNAP_RULES)
add("tree-crown-lobe-green", build_lobe_green, 210, "vegetation", 900, "Smaller green leaf lobe (about 38 studs) for limb tips and for widening a canopy.",
    ["tree", "crown", "leaves", "green", "lobe"], "sits on tree-limb-b or beside a crown", "centre bottom (z = 0 at the seat)", spacing=24, snap=SNAP_RULES)
add("tree-crown-lobe-gold", build_lobe_gold, 211, "vegetation", 900, "Smaller golden-green leaf lobe (about 38 studs).",
    ["tree", "crown", "leaves", "gold", "lobe"], "sits on tree-limb-b or beside a crown", "centre bottom (z = 0 at the seat)", spacing=24, snap=SNAP_RULES)
add("tree-crown-lobe-blossom", build_lobe_blossom, 212, "vegetation", 1000, "Smaller pink blossom lobe (about 38 studs).",
    ["tree", "crown", "blossom", "pink", "lobe"], "sits on tree-limb-b or beside a crown", "centre bottom (z = 0 at the seat)", spacing=24, snap=SNAP_RULES)
add("platform-ring-quarter", build_ring_quarter, 221, "structure", 1500, "Quarter of a round deck that wraps the trunk (four make a ring, 51 studs across), ivory curb with gold trim and a railing that is open between 30 and 60 degrees.",
    ["platform", "ring", "deck", "walkable"], "mounts on a trunk on the 8 stud grid", PIV_SURF, spacing=0, snap=SNAP_RULES)
add("platform-deck-16", build_deck16, 222, "structure", 900, "Square wooden deck 16 x 16 with ivory fascia and a pylon underneath, walkway sockets on all four edges.",
    ["platform", "deck", "walkable"], "attaches to a walkway or a limb support", PIV_SURF, snap=SNAP_RULES)
add("platform-deck-32", build_deck32, 223, "structure", 1500, "Deck 32 x 32 with a marked 24 x 24 ivory house pad (housePad socket) for another team's house.",
    ["platform", "deck", "walkable", "housepad"], "attaches to a walkway, limb-a supports and railings", PIV_SURF, snap=SNAP_RULES)
add("platform-railing-8", build_railing(8.0), 224, "structure", 600, "Ivory railing 8 studs long, gold rail and leaf ornament, 4 studs high.",
    ["railing", "platform"], "mounts on deck edges", "centre of the panel at the walking surface (x = y = 0, z = 0); runs along X", snap=SNAP_RULES)
add("platform-railing-16", build_railing(16.0), 225, "structure", 1000, "Ivory railing 16 studs long, gold rail and leaf ornament, 4 studs high.",
    ["railing", "platform"], "mounts on deck edges", "centre of the panel at the walking surface (x = y = 0, z = 0); runs along X", snap=SNAP_RULES)
add("platform-railing-gate", build_gate, 226, "structure", 900, "Open elven railing gate, 12.9 studs wide, closes the opening of a ring quarter.",
    ["railing", "gate", "platform"], "mounts in the opening of platform-ring-quarter", "centre of the opening at the walking surface; the leaves swing towards +Y", snap=SNAP_RULES)
add("platform-bracket", build_bracket, 227, "structure", 700, "Curved wooden knee with ivory plates that carries a deck edge from the trunk (14 studs out, 6.5 up).",
    ["platform", "bracket", "support"], "mounts on a trunk on the 8 stud grid", "mount point on the trunk axis (z = 0); the bracket runs along +X", snap=SNAP_RULES)
add("walkway-straight-16", build_walk16, 231, "structure", 1000, "Straight 16 stud wooden walkway, 10 wide, with ivory side beams, gold trim and railings on both sides.",
    ["walkway", "bridge", "walkable"], "joins platforms, decks and stairs", PIV_SURF, snap=SNAP_RULES)
add("bridge-arched-32", build_bridge_arch, 232, "structure", 2200, "Arched elven bridge 32 studs long, ivory deck with gold inlay, parapets with gold rail and leaf ornament, finial posts.",
    ["bridge", "arch", "ivory", "gold", "walkable"], "spans between two platforms at the same height", PIV_SURF, snap=SNAP_RULES)
add("bridge-rope-32", build_bridge_rope, 233, "structure", 2000, "Sagging wood-and-rope bridge 32 studs long with leaf bunches on the rails.",
    ["bridge", "rope", "wood", "walkable"], "spans between two platforms at the same height", PIV_SURF, snap=SNAP_RULES)
add("stair-straight", build_stair_straight, 241, "structure", 1200, "Straight stair, 10 wide, 8 risers of 1 stud (rises 8 over 16 studs), ivory risers, wooden treads, gold nosing and railings.",
    ["stair", "walkable"], "connects two levels 8 studs apart", "bottom landing edge centre at the lower walking surface (x = 0, y = 0, z = 0); climbs along +Y", snap=SNAP_RULES)
add("stair-spiral-quarter", build_stair_spiral, 242, "structure", 1800, "Quarter turn of a spiral stair around the trunk: 8 risers of 1 stud, 12 wide, outer railing; four make one full turn (32 studs).",
    ["stair", "spiral", "walkable"], "wraps a trunk, bottom at ring-start", PIV_SURF, snap=SNAP_RULES)
add("root-arch", build_root_arch, 251, "vegetation", 2000, "Arch of three twisted giant roots to walk under (14 wide, 12+ high), moss on top and hanging vines.",
    ["root", "arch", "gateway"], "flat ground; the opening runs along Y", GT, spacing=30, snap=SNAP_RULES)
add("root-ground-a", build_root_ground([([(-12, -2), (-5, 3), (2, -1), (9, 4), (13, 1)], 2.8, 1.2), ([(-3, 8), (0, 3), (4, -6), (10, -9)], 2.2, 1.0), ([(-10, -8), (-4, -4), (1, -2)], 2.0, 1.0)]), 252, "vegetation", 1000,
    "Low ground roots A: three meandering roots half buried in the ground with moss on top.", ["root", "ground", "scatter"], "forest floor", slope=30, spacing=10, density=[2, 6])
add("root-ground-b", build_root_ground([([(-11, 3), (-4, -2), (3, 2), (11, -3)], 3.0, 1.2), ([(0, 9), (1, 3), (-3, -6), (-6, -10)], 2.3, 1.0), ([(5, -9), (7, -3), (12, 1)], 1.8, 0.9)]), 253, "vegetation", 1000,
    "Low ground roots B: another set of three roots, different bends.", ["root", "ground", "scatter"], "forest floor", slope=30, spacing=10, density=[2, 6])
add("root-curtain", build_root_curtain, 254, "vegetation", 2000, "Curtain of roots, moss and vines that drapes over a cliff face, 32 wide and 24 high, backing against the cliff at +Y.",
    ["root", "curtain", "cliff", "moss", "vines"], "against a cliff face (cliff on the +Y side)", "bottom centre against the cliff plane (x = 0, y = 0, z = 0 at the cliff foot)", spacing=34)
add("spring-spout", build_spring_spout, 255, "prop", 1200, "Ivory and gold spring: pedestal with a leaf spout and an empty octagonal basin (rim and floor only); the water and the fall are real animated water built in Studio from the spec field water.",
    ["spring", "fountain", "water", "ivory", "gold"], "flat ground; the basin lies on the -Y side", "pedestal centre at the ground (x = 0, y = 0, z = 0); the basin centre is at y = -12.6", spacing=26,
    sidecarNote="No water mesh: the basin volume and the fall are described in the spec field water.")
add("moon-pool", build_moon_pool, 256, "prop", 1400, "Octagonal moon pool, 24 studs across, ivory rim with gold inlay, four moonstone lamps and an empty basin (rim and floor only); the water is real animated water built in Studio from the spec field water.",
    ["pool", "water", "moon", "ivory", "gold"], "flat ground", "centre at the ground (x = 0, y = 0, z = 0); rim 2.2 high", spacing=30,
    sidecarNote="No water mesh: the pool volume is described in the spec field water.")
add("fern-giant", build_fern, 261, "vegetation", 3200, "Giant fern: ten arching fronds with chunky leaflets, about 20 studs across.",
    ["fern", "plant", "scatter"], "forest floor", slope=35, spacing=8, density=[4, 14], with_=["env-elfland-mushroom-glow-a"])
add("mushroom-glow-a", build_mush_a, 262, "vegetation", 900, "Glowing teal mushroom with stepped cap, white spots and three small ones around it.",
    ["mushroom", "glow", "plant", "scatter"], "forest floor, damp ground", slope=30, spacing=8, density=[1, 6], with_=["env-elfland-fern-giant"])
add("mushroom-glow-b", build_mush_b, 263, "vegetation", 900, "Cluster of three violet glowing mushrooms, 9, 5.6 and 3.6 studs high.",
    ["mushroom", "glow", "plant", "scatter"], "forest floor, damp ground", slope=30, spacing=8, density=[1, 6], with_=["env-elfland-fern-giant"])
add("vine-hanging", build_vine, 264, "vegetation", 900, "Hanging vine, 24 studs long, with leaf plates and a few pink buds.",
    ["vine", "plant", "hanging"], "hangs from limbs, railings and roots", "bottom end at z = 0, hangs from z = 24", slope=90, spacing=3)
add("lantern-post", build_lantern_post, 265, "prop", 1000, "Ivory lantern post with gold collar and a warm glowing lantern, 14 studs high.",
    ["lantern", "light", "post", "glow"], "ground tiles, decks and walkways", spacing=12, with_=["env-elfland-ground-paving-ivory"])
add("lantern-hanging", build_lantern_hang, 266, "prop", 900, "Hanging gold lantern on a chain, glowing glass, about 8 studs long.",
    ["lantern", "light", "hanging", "glow"], "hangs from limbs, bridges and railings", "hang point at the origin; the lantern hangs towards -Z", slope=90, spacing=4)
add("banner-leaf", build_banner, 267, "prop", 1000, "Green banner with a gold leaf emblem on a wooden pole with a gold finial, 18.7 studs high.",
    ["banner", "green", "gold", "leaf"], "ground tiles and decks", "pole foot centre at the ground (x = 0, y = 0, z = 0); the banner faces -Y", spacing=8)
add("signpost", build_signpost, 268, "prop", 1000, "Wooden signpost with two arrow boards and a gold leaf finial on a stone foot.",
    ["signpost", "sign", "path"], "path edges", spacing=6)
add("rune-stone", build_rune_stone, 269, "prop", 800, "Standing stone, 11 studs high, with softly glowing runes on its front.",
    ["rune", "stone", "glow", "landmark"], "forest floor, near moon pool and path", spacing=10, slope=25)
TILEGROUND = "flat; tile on the 8-stud grid"
add("ground-moss", build_tile_moss, 271, "terrain", 500, "Moss ground tile: 8 x 8 studs, 0.5 thick, patchwork of mossy greens, seamless on the 8-stud grid.",
    ["ground", "tile", "moss"], TILEGROUND, spacing=8, slope=10, with_=["env-elfland-ground-leaf-litter"])
add("ground-leaf-litter", build_tile_litter, 272, "terrain", 500, "Leaf litter ground tile: 8 x 8 studs, 0.5 thick, brown earth with scattered gold, ochre and green leaves.",
    ["ground", "tile", "leaves", "forest-floor"], TILEGROUND, spacing=8, slope=10, with_=["env-elfland-ground-moss"])
add("ground-roots", build_tile_roots, 273, "terrain", 500, "Root ground tile: 8 x 8 studs, dark earth with low roots crossing the tile, seamless on the 8-stud grid (0.1 relief above the 0.5 slab).",
    ["ground", "tile", "roots"], TILEGROUND, spacing=8, slope=10, with_=["env-elfland-ground-moss", "env-elfland-tree-root-base"])
add("ground-paving-ivory", build_tile_paving, 274, "terrain", 500, "Ivory paving tile: 8 x 8 studs, four slabs with a gold border line and a gold leaf in the middle, seamless on the 8-stud grid.",
    ["ground", "tile", "paving", "ivory", "gold", "path"], TILEGROUND, spacing=8, slope=10, with_=["env-elfland-lantern-post", "env-elfland-ground-moss"])


# batch 2 (2026-12-28): gates, ruins, shrine, totem, ring, statue, garden, portal, landing, hanger, mound
B2 = ("Batch 2 module. Sockets are matched by type pairs and position as in SNAP_RULES; "
      "this module's own rules: ")
add("gate-arch", build_gate_arch, 301, "structure", 1800, "Ivory and gold pointed gate arch on two pillars, 24 studs wide and 28 high, free passage 15 studs wide and 10 high, two lanterns; replaces ENV-209.",
    ["gate", "arch", "pillar", "ivory", "gold", "landmark"], "flat ground, on a path; the passage runs along Y", "centre between the pillars at the ground (x = 0, y = 0, z = 0)", spacing=30,
    front="-Y in Blender: the lanterns face -Y; the arch is symmetric, the passage runs along Y",
    snap=B2 + "no sockets, a free standing landmark placed on the ground; walk-under passage 12 studs wide, free height 10 studs.")
add("hollow-door", build_hollow_door, 302, "structure", 1500, "Trunk door piece: pointed wooden frame with a dark hollow panel, gold studs and a lit leaf window, 6 studs wide and 12 high, to mount on a giant tree trunk at deck height.",
    ["door", "trunk", "hollow", "tree", "decor"], "mounts on a trunk at a mount socket (8 stud grid), usually at deck level of a ring platform", "mount point on the trunk axis (x = 0, y = 0, z = 0 at deck level); the door grows along +X, the sill is on the walking surface",
    spacing=14, front="+X in Blender (away from the trunk axis); the door is a 1 stud deep decorative recess, no interior, not a passage",
    snap=B2 + "the mount socket (trunk-mount) joins a trunk-deck socket of a trunk; the piece sits on the deck at the same height and reaches only x = 15.4 from the trunk axis, so it stays inside the inner walking line (r = 16) of ring platforms.")
add("moon-ruin-arch", build_moon_ruin_arch, 303, "structure", 1800, "Ruined ivory arch with one broken pillar, fallen blocks, moss and a glowing crescent moon on a pedestal.",
    ["ruin", "arch", "moon", "crescent", "glow", "landmark"], "flat ground, forest floor or sanctuary", "centre between the pillars at the ground (x = 0, y = 0, z = 0)", spacing=20,
    front="-Y in Blender: the crescent opens upward and faces -Y",
    snap=B2 + "no sockets, free standing.")
add("moon-shrine", build_moon_shrine, 304, "structure", 1600, "Round three-tier moon shrine, 18 studs across, ivory with gold ring, four posts with moonstones and a glowing moon crystal on a pedestal.",
    ["shrine", "moon", "crystal", "glow", "ivory", "landmark"], "flat ground, near the moon pool or a path", "centre of the shrine at the ground (x = 0, y = 0, z = 0)", spacing=26,
    front="-Y in Blender; the shrine is eight-sided and has no preferred front",
    snap=B2 + "no sockets, free standing.")
add("spirit-totem", build_spirit_totem, 305, "prop", 1500, "Carved wooden spirit totem on a stone plinth, 26 studs high: owl-like lower body with wings, leaf-eyed middle, antlered head with glowing teal eyes and a gold leaf crest.",
    ["totem", "spirit", "wood", "glow", "landmark"], "flat ground, in clearings and sanctuaries", "centre of the plinth at the ground (x = 0, y = 0, z = 0)", spacing=16,
    front="-Y in Blender: the faces and the beak look towards -Y",
    snap=B2 + "no sockets, free standing.")
add("fairy-ring", build_fairy_ring, 306, "prop", 1400, "Fairy ring on a moss disc, 19 studs across: eight standing stones with glowing caps, eight glowing mushrooms between them and a big teal mushroom in the middle.",
    ["fairy-ring", "mushroom", "stones", "glow", "scatter"], "forest floor, flat ground, damp clearings", "centre of the ring at the ground (x = 0, y = 0, z = 0)", spacing=24, slope=15,
    front="-Y in Blender; the ring is round and has no front",
    snap=B2 + "no sockets, free standing.")
add("statue-warden", build_statue_warden, 307, "prop", 1700, "Ivory stone statue of an elf warden (original figure) with spear, leaf shield and a leaf crest helm on a stone plinth, 25 studs high; mossy cloak and teal eyes.",
    ["statue", "warden", "elf", "stone", "landmark"], "flat ground, on paths, near gates and sanctuaries", "centre of the plinth at the ground (x = 0, y = 0, z = 0)", spacing=14,
    front="-Y in Blender: the warden looks towards -Y, shield on the left, spear on the right",
    snap=B2 + "no sockets, free standing.")
add("garden-bed", build_garden_bed, 308, "prop", 1200, "Raised garden bed frame 16 x 8 studs: wooden boards, ivory capping rail with gold studs, corner posts with gold caps and an empty soil bed (no plants); beds chain end to end.",
    ["garden", "planter", "bed", "wood", "decor"], "flat ground, in rows near the paths and trees", "centre of the bed at the ground (x = 0, y = 0, z = 0); the long side runs along X",
    spacing=4, front="-Y in Blender: the bed is symmetric, the long side runs along X",
    snap=B2 + "bed-end sockets (new type, mates itself) at both short ends; two beds join when the sockets face each other and coincide (16 studs apart centre to centre, same yaw).")
add("bridge-portal", build_bridge_portal, 309, "structure", 2600, "Bridge head portal: 8 stud deck piece with a pointed ivory and gold arch on two pillars over it, two lanterns and a lit leaf; joins ring edges, walkways and bridges.",
    ["bridge", "portal", "arch", "gate", "walkable"], "at the edge of a ring or deck, between a platform and a walkway or bridge", PIV_SURF, spacing=0,
    front="-Y in Blender: the lanterns face -Y; walk-end sockets at both ends (s at -Y, n at +Y)",
    snap=B2 + "walk-end sockets at both ends (10 wide, like the walkway); the pillars stand outside the 10 stud walking width, free height under the arch 17 studs.")
add("stair-landing-end", build_landing_end, 310, "structure", 1800, "Stair landing that ends a stair run: 10 x 6 stud deck on a stone plinth with side curbs and railings, the far end is closed, lanterns on the far posts.",
    ["landing", "stair", "platform", "walkable", "end"], "at the bottom or at the top of a straight stair, on the ground or on a deck level", "walking surface at z = 0 (deck bottom at z = -1.0, plinth down to z = -6); x = y = 0 at the centre of the landing; the stair joins at -Y",
    spacing=0, front="-Y in Blender: the in socket (walk-end) at -Y; the closed railing end is at +Y",
    snap=B2 + "one walk-end socket at -Y; place it facing the stair socket it joins (rotate the landing by 180 degrees for a landing at the bottom of the stair).")
add("hanger", build_hanger, 311, "structure", 1400, "Hanging support: a gooseneck arm of bark that leaves a trunk (29 studs from the axis, 15 visible), with a knee brace, an ivory plate and three gold hooks that hold hanging lanterns.",
    ["hanger", "support", "arm", "hanging", "decor"], "mounts on a trunk at a mount socket (8 stud grid); keep 6 studs of clear height above walkways below", "mount point on the trunk axis (x = 0, y = 0, z = 0); the arm grows along +X, hooks hang from its underside",
    spacing=10, front="+X in Blender (the arm grows away from the trunk axis)",
    snap=B2 + "the mount socket (trunk-mount) joins a trunk-deck socket of a trunk; three hang-seat sockets (new type) mate with the hang-mount socket of lantern-hanging (axis z, the lantern hangs down).")
add("mound", build_mound, 312, "rock", 2000, "Low grassy mound, 27 studs across and 2.8 high, slopes about 20 degrees with a flat top, rocks at the foot, a small standing stone and two glowing mushrooms.",
    ["mound", "hill", "landscape", "walkable"], "flat ground, forest floor; sits on the ground and is walkable", "centre of the mound at the ground (x = 0, y = 0, z = 0); the base is 13.5 studs from the centre",
    spacing=20, slope=10, front="-Y in Blender; the mound is round and has no front",
    snap=B2 + "no sockets; place it with its base on the ground at the ground height (it sinks up to 0.35 stud into the ground).")



# scene modules (2026-12-29), uploaded as the scene pack
def scene(aid, *a, **kw):
    add(aid, *a, reviewDate="2026-12-29", specNotes="Scene modules of 2026-12-29: uploaded as the scene pack; owner review pending.",
        studioStatus="uploaded 2026-12-29; loaded and placed in a local Studio test place, vertex colours seen",
        approval="preview candidate - uploaded and checked in a local test place; owner review pending", **kw)


scene("shrine-stone", build_shrine_stone, 401, "prop", 1200, "Wayside shrine stone, 13 studs high: pale pointed slab with a gold outline, a gold three-leaf emblem over a faceted blue gem, two side pillars with teal banners on a low step.",
      ["shrine", "stone", "gold", "gem", "leaf", "landmark"], "flat ground or on a plaza, beside or at the end of a path", "centre of the step at the ground (x = 0, y = 0, z = 0)", spacing=14,
      front="-Y in Blender: emblem, gem and banners face -Y", with_=["env-elfland-path-plaza-24"])
scene("bridge-wood-arched-32", build_bridge_wood, 402, "structure", 2000, "Arched bridge of brown timber, 32 studs long and 10 wide: plank deck, two thick curved parapet humps on each side with gold-capped knots, arch beams below.",
      ["bridge", "arch", "wood", "walkable"], "over a stream or gorge between banks at the same height; joins flagstone paths", PIV_SURF, spacing=0,
      front="-Y in Blender: walk-end sockets at -Y and +Y", with_=["env-elfland-path-straight-16", "env-elfland-lantern-post-wood"])
scene("fence-rail-8", build_fence_rail, 403, "structure", 200, "Wooden rail fence segment, 8 studs long: two rails between a half post at each end, gold caps; two neighbours make one whole post.",
      ["fence", "rail", "wood"], "flat ground, along paths and banks", "centre of the segment at the ground (x = 0, y = 0, z = 0); runs along X", spacing=0,
      snap=SNAP_RULES + " Fence segments: fence-end/fence-end facing each other with coinciding positions; the two half posts make one whole post.",
      with_=["env-elfland-lantern-post-wood"])
scene("lantern-post-wood", build_lantern_post_wood, 404, "prop", 400, "Wooden post on a pale stone foot with a braced arm and a hanging warm lantern, 14 studs high.",
      ["lantern", "light", "post", "wood", "glow", "hanging"], "beside paths, bridge heads and fences", "post axis at the ground (x = 0, y = 0, z = 0); the arm points to +X", spacing=10,
      front="+X in Blender: the arm and the lantern point to +X", with_=["env-elfland-fence-rail-8"])
PATH_WITH = ["env-elfland-bridge-wood-arched-32", "env-elfland-shrine-stone"]
scene("path-straight-16", build_path_straight, 405, "structure", 500, "Straight flagstone path, 16 long and 12 wide: irregular pale grey slabs on a dark joint bed.",
      ["path", "paving", "flagstone", "ground", "walkable"], "on flat ground; cut the ground out under the piece or lift it about 0.08 studs (ground coplanar with the surface hides the path)", "walking surface at z = 0 (bed down to z = -0.6), centre of the piece", spacing=0, slope=10, with_=PATH_WITH)
scene("path-curve-90", build_path_curve, 406, "structure", 800, "Flagstone path bend of 90 degrees, 12 wide, centre line radius 16.",
      ["path", "paving", "flagstone", "curve", "ground", "walkable"], "on flat ground; cut the ground out under the piece or lift it about 0.08 studs (ground coplanar with the surface hides the path)", "walking surface at z = 0; the entry end is centred at x = 0, y = -8, the exit at x = 16, y = 8", spacing=0, slope=10, with_=PATH_WITH)
scene("path-plaza-24", build_path_plaza, 407, "structure", 900, "Square flagstone plaza, 24 x 24, with an ivory diamond and a gold leaf sprig in the middle; path ends on all four sides.",
      ["path", "plaza", "paving", "flagstone", "gold", "ground", "walkable"], "on flat ground; cut the ground out under the piece or lift it about 0.08 studs (ground coplanar with the surface hides the path)", "walking surface at z = 0, centre of the square", spacing=0, slope=10, with_=PATH_WITH)
scene("tree-blossom-a", build_blossom_a, 408, "vegetation", 4000, "Broad pink blossom tree, about 23 studs high: leaning gnarled trunk, four branches and clouds of five-petal flowers.",
      ["tree", "blossom", "pink", "flowers"], "grass, banks and settlements, clear of paths", "trunk foot at the ground (x = 0, y = 0, z = 0)", spacing=20, slope=25, density=[0, 2], with_=["env-elfland-tree-blossom-b"])
scene("tree-blossom-b", build_blossom_b, 409, "vegetation", 3200, "Smaller lilac-pink blossom tree, about 18 studs high: two twisting stems under a tall flower crown.",
      ["tree", "blossom", "pink", "lilac", "flowers"], "grass, banks and settlements, clear of paths", "trunk foot at the ground (x = 0, y = 0, z = 0)", spacing=14, slope=25, density=[0, 3], with_=["env-elfland-tree-blossom-a"])
scene("waterfall-rim", build_waterfall_rim, 410, "rock", 1200, "Stepped grey rock frame for a two-step waterfall with mossy flanks and a low pool kerb; rim only, no water.",
      ["waterfall", "rock", "rim", "water", "moss", "landscape"], "against a slope or cliff (back on +Y), foot at the pool floor", "centre of the channel between the steps at the pool floor (x = 0, y = 0, z = 0)", spacing=28, slope=10,
      front="-Y in Blender: the water falls towards -Y", sidecarNote="No water mesh: lips, feet and pool are described in the spec field water.")


# ------------------------------------------------------------------ generation
def coverage(part, plane, tol=1e-4):
    """Fraction of the 8 x 8 footprint (top/bottom) or of a side wall (8 x TILE_T) covered by faces pointing outwards."""
    a = TILE / 2
    def inside(pt, poly):
        d = []
        for i in range(len(poly)):
            p0, p1 = poly[i], poly[(i + 1) % len(poly)]
            d.append((p1[0] - p0[0]) * (pt[1] - p0[1]) - (p1[1] - p0[1]) * (pt[0] - p0[0]))
        return all(v >= -1e-7 for v in d) or all(v <= 1e-7 for v in d)
    polys = []
    for pts, _ in part.faces:
        n = (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized()
        if plane in ("top", "bottom"):
            if (n.z > 0.9 if plane == "top" else n.z < -0.9):
                polys.append([(q.x, q.y) for q in pts])
        else:
            ax, sg = plane
            if abs(n[ax]) > 0.9 and n[ax] * sg > 0 and all(abs(q[ax] - sg * a) < tol for q in pts):
                polys.append([(q[1 - ax], q.z) for q in pts])
    nx, ny = (64, 64) if plane in ("top", "bottom") else (64, 5)
    hit = 0
    for i in range(nx):
        for j in range(ny):
            pt = (-a + (i + 0.5) * TILE / nx, -a + (j + 0.5) * TILE / ny) if plane in ("top", "bottom") else (-a + (i + 0.5) * TILE / nx, (j + 0.5) * TILE_T / ny)
            if any(inside(pt, pl) for pl in polys):
                hit += 1
    return round(hit / (nx * ny), 4)


# ------------------------------------------------------------------ envelope limits of the giant tree modules
# Limits were measured on the geometry BEFORE the detail pass (2026-12-28, max over part.faces vertices, not part.bounds()) and hard-fail in main().
CROWN_MIN_Z = {"green": -1.557, "gold": -1.531, "blossom": -1.558, "lobe-green": -0.985, "lobe-gold": -0.98, "lobe-blossom": -0.965}     # underside today
CROWN_TOP_Z = {"green": 33.94, "gold": 34.291, "blossom": 34.095, "lobe-green": 20.909, "lobe-gold": 20.72, "lobe-blossom": 20.8}         # top today
ENVELOPE = {
    "tree-trunk-a": {"maxVertexRadius": 15.7, "minZ": 0.0, "maxZ": 32.0, "endRingsCanonical": True, "maxExtentXY": 32.0},
    "tree-trunk-b": {"maxVertexRadius": 15.7, "minZ": 0.0, "maxZ": 32.0, "endRingsCanonical": True, "maxExtentXY": 32.0},
    "tree-fork-top": {"maxVertexRadius": 17.6, "minZ": 0.0, "maxZ": 24.7, "endRingsCanonical": True},
    "tree-limb-a": {"maxZ": 6.9, "maxExtentXY": 64.0},
    "tree-limb-b": {"maxZ": 21.7, "maxAbsY": 13.5, "maxX": 45.6},
    "tree-root-base": {"maxVertexRadius": 31.2, "maxZ": 24.0, "stairQuadrantMaxRadius": 16.5, "doorSectorMaxRadius": 26.1, "roots90to180MaxZAboveR16": 8.2},
}
for _n, _z in CROWN_MIN_Z.items():
    ENVELOPE["tree-crown-" + _n] = {"minZ": _z, "maxZ": round(CROWN_TOP_Z[_n] + 0.8, 3), "maxExtentXY": 64.0}


def envelope_measure(aid, part):
    """Measured envelope values of the tree module (vertex based)."""
    key = aid.replace("env-elfland-", "")
    pts = [q for f, _ in part.faces for q in f]
    m = {"maxVertexRadius": max(math.hypot(q.x, q.y) for q in pts), "minZ": min(q.z for q in pts), "maxZ": max(q.z for q in pts),
         "maxAbsY": max(abs(q.y) for q in pts), "maxX": max(q.x for q in pts),
         "maxExtentXY": max(max(q.x for q in pts) - min(q.x for q in pts), max(q.y for q in pts) - min(q.y for q in pts))}
    if "trunk" in key or "fork" in key:
        canon = {(round(q.x, 4), round(q.y, 4)) for q in trunk_ring(0, *CANON[:1], *CANON[1:])}
        m["endRingsCanonical"] = all({(round(q.x, 4), round(q.y, 4)) for q in pts if abs(q.z - z) < 1e-6} == canon for z in ((0.0, float(SEG_H)) if "trunk" in key else (0.0,)))
    if key == "tree-root-base":
        ang = lambda q: math.degrees(math.atan2(q.y, q.x)) % 360
        m["stairQuadrantMaxRadius"] = max(math.hypot(q.x, q.y) for q in pts if 0 <= ang(q) <= 90)
        m["doorSectorMaxRadius"] = max(math.hypot(q.x, q.y) for q in pts if 240 <= ang(q) <= 300)
        m["roots90to180MaxZAboveR16"] = max(q.z for q in pts if 90 <= ang(q) <= 180 and math.hypot(q.x, q.y) > 16.0)
    return m


def envelope_check(aid, part):
    key = aid.replace("env-elfland-", "")
    lim = ENVELOPE.get(key)
    if not lim:
        return None
    m = envelope_measure(aid, part)
    for name, v in lim.items():
        if name == "endRingsCanonical":
            if v and not m[name]:
                raise SystemExit(f"{aid}: end rings differ from the canonical stack ring")
        elif name == "minZ":
            if m[name] < v - 1e-3:
                raise SystemExit(f"{aid}: minZ {m[name]:.3f} below the limit {v}")
        elif m[name] > v + 1e-3:
            raise SystemExit(f"{aid}: {name} {m[name]:.3f} exceeds the envelope limit {v}")
    return {"limits": lim, "measured": {n: (m[n] if isinstance(m[n], bool) else round(m[n], 3)) for n in lim},
            "basis": "limits measured on the geometry before the detail pass (2026-12-28), vertex based (part.faces), checked at generation"}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(ASSETS))
        return
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(ASSETS)
    for aid in only:
        if aid not in ASSETS:
            aid = "env-elfland-" + aid
        cfg = ASSETS[aid]
        build = cfg["fn"](random.Random(cfg["seed"]))
        cfg = dict(cfg)
        cfg.setdefault("collisionNote", build.extra.get("collisionNote"))
        tile = cfg["cat"] == "terrain"
        objs = G.emit(aid, build)
        measured = {}
        envelope = None
        for suffix, o in objs.items():
            part = {"": build.body, "_Neon": build.neon, "_Water": build.water}[suffix]
            lo, hi = part.bounds()
            tris = part.tris()
            cap = 500 if tile else 4000
            if tris > min(cap, cfg["tris"]):
                raise SystemExit(f"{aid}{suffix}: {tris} triangles exceed the cap {min(cap, cfg['tris'])}")
            for i in range(3):
                if hi[i] - lo[i] > 64.0:
                    raise SystemExit(f"{aid}{suffix}: extent {hi[i] - lo[i]:.1f} > 64 on axis {i}")
            measured[suffix] = (tris, lo, hi)
            if suffix == "":
                envelope = envelope_check(aid, part)
        import bpy
        bpy.ops.wm.save_as_mainfile(filepath=str(G.REPO / "assets" / "source" / f"{aid}.blend"))
        spec = G.spec_for(aid, cfg, build, measured)
        if envelope:
            spec["envelope"] = envelope
        if tile:
            spec["tile"] = {"sizeStuds": [TILE, TILE], "slabThickness": TILE_T, "closed": True,
                            "topCoverage": coverage(build.body, "top"), "bottomCoverage": coverage(build.body, "bottom"),
                            "sideCoverage": min(coverage(build.body, (ax, sg)) for ax in (0, 1) for sg in (-1, 1))}
        G.write_json(G.REPO / "assets" / "specs" / f"{aid}.json", spec)
        G.write_json(G.REPO / "assets" / "catalog" / "models" / f"{aid}.json", G.sidecar_for(aid, cfg))
        print(aid, {k or "body": (v[0], [round(v[2][i] - v[1][i], 1) for i in range(3)]) for k, v in measured.items()})


if __name__ == "__main__":
    main()
