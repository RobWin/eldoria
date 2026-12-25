"""env-dwarfhouse-*: rock-cut dwarf house and natural cave-wall kit for the great hall (docs/DWARF-HOUSE-KIT.md).

Concept: tools/gen/dwarf_rockhouse_concept.py (owner approved) with the owner wish "cave walls too straight and hewn-off: more natural and
playful; pillars and stairs are fine; stairs keep room for 1-2 people side by side".

Frame as in dwarf_kit.py: x along the wall, y = d into the mountain, z up, front = -y. The hall wall of the +x side is the plane y = 0
(hall x 75); every module has max y <= 0 (nothing behind the wall); y -1 = hall x 74. Visual only in the game; collision proxies are boxes.
Limits in the spec notes assume a depth scale of 1.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/dwarf_house_kit.py -- [--only a,b] [--views]
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402
from ironpeak_mesh import Mesh, rect  # noqa: E402

L = IM.L
fbm = IM.fbm
PREFIX = "env-dwarfhouse-"
ASSETS = {}
GEOM = {}                 # key -> {mesh name: ndarray of vertices} before finish (assembly assertions)
REPORT = []
HEAD = 6.0                # head room above a walking surface
HALL_WALL_X = 75.0        # hall x of the wall plane


def asset(key, name, desc, pivot, **kw):
    def deco(fn):
        ASSETS[key] = dict(name=name, desc=desc, pivot=pivot, fn=fn, **kw)
        return fn
    return deco


def sstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ geometry helpers
def height_grid(m, xs, zs, proud, surf="rock", skip=None, store=None):
    """Heightfield facing -y: vertex (x, -proud(x, z), z). skip(xc, zc) leaves a cell out."""
    bm = bmesh.new()
    v = [[bm.verts.new((x, -proud(x, z), z)) for z in zs] for x in xs]
    if store is not None:
        store["left"] = [(round(-vv.co.y, 6), round(vv.co.z, 6)) for vv in v[0]]
        store["right"] = [(round(-vv.co.y, 6), round(vv.co.z, 6)) for vv in v[-1]]
    for i in range(len(xs) - 1):
        for j in range(len(zs) - 1):
            if skip and skip((xs[i] + xs[i + 1]) / 2, (zs[j] + zs[j + 1]) / 2):
                continue
            bm.faces.new((v[i][j], v[i + 1][j], v[i + 1][j + 1], v[i][j + 1]))
    bmesh.ops.delete(bm, geom=[vv for vv in bm.verts if not vv.link_faces], context="VERTS")
    m.add(bm, surf, closed=False)


def lump(m, cx, cz, rx, rz, depth, seed, rings=5, segs=12, rough=0.3, low=0.6, surf="rock", solid=False):
    """Noisy half ellipsoid standing on the wall plane (y = 0 rim, pole at y = -depth). low < 1 flattens the underside into an overhang."""
    bm = bmesh.new()
    pole = bm.verts.new((cx, -depth * (1 + rough * 0.4 * fbm(seed, 0, 1, seed, 2)), cz))
    prev = None
    ringv = []
    for i in range(1, rings + 1):
        th = (math.pi / 2) * i / rings
        s, c = math.sin(th), math.cos(th)
        row = []
        for j in range(segs):
            ph = 2 * math.pi * j / segs
            ux, uz = math.cos(ph), math.sin(ph)
            k = 1 + rough * fbm(ux * 1.4 + seed * 0.37, uz * 1.4 + 3.1, c * 1.6 + seed * 0.11, seed, 3)
            x = cx + ux * rx * s * k
            z = cz + uz * rz * s * k * (low if uz < 0 else 1.0)
            y = 0.0 if i == rings else -depth * (c ** 0.75) * (1 + 0.35 * rough * fbm(ux * 2.2, uz * 2.2, seed, seed + 4, 2))
            row.append(bm.verts.new((x, min(0.0, y), z)))
        ringv.append(row)
    for j in range(segs):
        bm.faces.new((pole, ringv[0][j], ringv[0][(j + 1) % segs]))
    for a, b in zip(ringv, ringv[1:]):
        for j in range(segs):
            bm.faces.new((a[j], b[j], b[(j + 1) % segs], a[(j + 1) % segs]))
    m.add(bm, surf, closed=False)
    del prev


def tongue(m, cx, cz, rx, th, depth, seed, nu=7, nv=3, tilt=0.3, surf="rock"):
    """Rock shelf: a closed irregular tongue grown out of the wall, flat top sloping slightly down, undercut underside, rounded lip; ends fade into the wall."""
    bm = bmesh.new()
    T = [[None] * (nv + 1) for _ in range(nu + 1)]
    B = [[None] * (nv + 1) for _ in range(nu + 1)]
    for i in range(nu + 1):
        u = -0.93 + 1.86 * i / nu
        env = (1 - u * u) ** 0.55
        jag = 1 + 0.3 * fbm(u * 1.9 + seed * 0.3, 0.4, seed, seed, 2)
        for j in range(nv + 1):
            v = j / nv
            y = -depth * env * jag * v ** 0.85
            t = th * (0.25 + 0.75 * env) * (1 - 0.5 * v * v) * (1 + 0.25 * fbm(u * 2.3, v * 2.0, seed, seed + 2, 2))
            zc = cz - tilt * (-y) * 0.5 + 0.35 * fbm(u * 1.5, v * 1.4, seed * 0.7, seed + 5, 2)
            x = cx + u * rx
            xn = x + 0.25 * fbm(u * 2.0, v * 1.8, 5.0, seed + 6, 2) * v
            T[i][j] = bm.verts.new((xn, y, zc + t * 0.45 + 0.1 * v))
            B[i][j] = bm.verts.new((xn, y * (1 - 0.18 * v), zc - t * 0.55))
    for i in range(nu):
        for j in range(nv):
            bm.faces.new((T[i][j], T[i + 1][j], T[i + 1][j + 1], T[i][j + 1]))
            bm.faces.new((B[i][j], B[i][j + 1], B[i + 1][j + 1], B[i + 1][j]))
        bm.faces.new((T[i][nv], T[i + 1][nv], B[i + 1][nv], B[i][nv]))
        bm.faces.new((T[i][0], B[i][0], B[i + 1][0], T[i + 1][0]))
    for i in (0, nu):
        for j in range(nv):
            bm.faces.new((T[i][j], T[i][j + 1], B[i][j + 1], B[i][j]))
    for row in B:
        for vv in row:
            vv.co.y = min(vv.co.y, 0.0)
    m.add(bm, surf, closed=True)


def spike(m, cx, cy, z_base, z_tip, r, seed, sides=7, surf="rock", n=4):
    """Stalactite (z_tip < z_base) or stalagmite: tapered noisy cone along z at (cx, cy)."""
    rng = random.Random(seed)
    secs = []
    for i in range(n + 1):
        t = i / n
        z = z_base + (z_tip - z_base) * t
        rr = r * (1 - t) ** 0.85 + 0.06
        jx, jy = rng.uniform(-0.12, 0.12) * r * t, rng.uniform(-0.12, 0.12) * r * t
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            q = 1 + 0.22 * fbm(math.cos(a) * 1.5 + seed, math.sin(a) * 1.5, t * 3, seed, 2)
            ring.append((cx + jx + rr * q * math.cos(a), cy + jy + rr * q * math.sin(a)))
        secs.append((z, ring))
    secs.sort(key=lambda s: s[0])
    m.loft(secs, surf, (secs[0][0] > 0.01, True))        # a stalagmite standing on the floor (z 0) has no bottom cap


def slab(m, x0, x1, z0, z1, proud, surf="stone light", chamfer=0.0):
    m.box(min(x0, x1), max(x0, x1), -proud, 0.0, z0, z1, surf, chamfer, drop=("back", "bottom") if z0 <= 0.0 else ("back",))    # floor-level bottoms are never seen and would double up


def frame(m, x0, x1, z0, z1, w, proud, surf="stone light"):
    """Frame (posts and head) around an opening x0..x1, z0..z1."""
    slab(m, x0 - w, x0, z0, z1 + w, proud, surf)
    slab(m, x1, x1 + w, z0, z1 + w, proud, surf)
    slab(m, x0, x1, z1, z1 + w, proud, surf)


def outline(m, pts, proud, surf="stone light", chamfer=0.0, y=0.0):
    m.relief(pts, y, proud, chamfer, surf)


GLOW_Y = 0.15                       # recessed glow quads stand proud of the rock field (max relief 0.12 + 0.02 plane tolerance), so the field never pokes through


def glow_quad(g, pts, y=-GLOW_Y):
    bm = bmesh.new()
    bm.faces.new([bm.verts.new((x, y, z)) for x, z in pts])
    g.add(bm, "glow", closed=False)


def hexagon(cx, cz, r):
    return [(cx + r * math.cos(math.radians(60 * i + 90)), cz + r * math.sin(math.radians(60 * i + 90))) for i in range(6)]


def hexwin(m, g, cx, cz, r, proud):
    pts = hexagon(cx, cz, r)
    m.relief(pts[::-1] if False else pts, 0.0, proud, 0.0, "stone light")
    glow_quad(g, hexagon(cx, cz, r * 0.62), -proud - 0.03)


def lantern(m, g, cx, cz, proud_base=0.35, s=1.0):
    slab(m, cx - 0.5 * s, cx + 0.5 * s, cz - 0.12 * s, cz, proud_base + 0.3, "gold plain")
    slab(m, cx - 0.5 * s, cx + 0.5 * s, cz + 0.9 * s, cz + 1.05 * s, proud_base + 0.3, "gold plain")
    glow_quad(g, rect(cx - 0.3 * s, cx + 0.3 * s, cz, cz + 0.9 * s), -(proud_base + 0.31))


def runes(m, x0, x1, z0, z1, proud=0.22, step=0.95, surf="gold plain"):
    a, i = x0 + 0.5, 0
    while a < x1 - 0.5:
        h = (z1 - z0) * (0.45 + 0.4 * ((i * 7) % 5) / 4)
        slab(m, a, a + 0.22, z0 + (z1 - z0 - h) / 2, z0 + (z1 - z0 + h) / 2, proud, surf)
        if i % 3 == 1:
            slab(m, a - 0.1, a + 0.5, (z0 + z1) / 2 - 0.12 * (z1 - z0), (z0 + z1) / 2 + 0.12 * (z1 - z0), proud + 0.06, surf)     # cross bar proud of the stem: no shared front plane
        a += step
        i += 1


def prism_xz(m, pts, y0, y1, surf):
    """Closed prism: polygon pts [(x, z)] extruded from y0 to y1."""
    bm = bmesh.new()
    a = [bm.verts.new((x, y0, z)) for x, z in pts]
    b = [bm.verts.new((x, y1, z)) for x, z in pts]
    n = len(pts)
    for i in range(n):
        bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bm.faces.new(a)
    bm.faces.new(b[::-1])
    m.add(bm, surf, closed=True)


def coords(lo, hi, step, extra=()):
    n = max(1, round((hi - lo) / step))
    return sorted({round(lo + (hi - lo) * i / n, 6) for i in range(n + 1)} | {round(e, 6) for e in extra})


# ------------------------------------------------------------------ natural cave wall
PW, PH = 22.0, 57.0
PXS = [-11.0 + i for i in range(23)]
PZS = [round(PH * j / 36, 6) for j in range(37)]
BORDER = {}
PANEL_STATS = {}


def border_proud(z):
    """The locked left/right border profile (proud of the wall plane, y = -value): the same for every panel."""
    lo = 0.22 + 0.10 * math.sin(z * 0.31 + 0.7) + 0.06 * math.sin(z * 0.83)         # 0.06 .. 0.38 up to z 28
    hi = sstep(28, 40, z) * (0.5 + 0.3 * math.sin(z * 0.21)) * (1 - 0.6 * sstep(48, 57, z))
    return lo + hi


def cap_natural(z):
    c = 1.5 + 4.0 * sstep(8, 17, z)
    return c * (1 - 0.7 * sstep(47, 57, z))


def cap_calm(z):
    c = 0.45 + 0.5 * sstep(22, 34, z) + 4.4 * sstep(36, 46, z)
    return c * (1 - 0.7 * sstep(47, 57, z))


def rock_field(x, z, seed):
    """0..1 shape of the rock: bulges, vertical fissures and warped strata ledges, domain-warped so nothing follows the grid."""
    wx = x + 2.6 * fbm(x * 0.10, z * 0.08, 11.0, seed + 8, 2)
    wz = z + 3.6 * fbm(x * 0.09, z * 0.07, 17.0, seed + 9, 2)
    big = fbm(wx * 0.075, wz * 0.05, 1.0, seed, 3)
    mid = fbm(wx * 0.2, wz * 0.15, 5.0, seed + 1, 3)
    fine = fbm(wx * 0.5, wz * 0.4, 9.0, seed + 2, 2)
    zw = wz * 0.15 + 1.2 * fbm(wx * 0.06, wz * 0.05, 3.0, seed + 3, 2)
    f = zw - math.floor(zw)
    strata = (f ** 1.5) * (1 - sstep(0.80, 1.0, f)) - 0.3     # rises up the bed, then steps back
    crack = max(0.0, 1.0 - abs(fbm(wx * 0.13, wz * 0.04, 7.0, seed + 4, 2)) / 0.09)
    s = 0.36 + 1.7 * big + 0.5 * mid + 0.12 * fine + 0.6 * strata - 0.55 * crack
    return min(1.0, max(0.0, s))


def panel_proud(seed, cap):
    def fn(x, z):
        w = sstep(0.0, 4.5, 11.0 - abs(x))
        b = border_proud(z)
        if w <= 0.0:
            return b
        return max(0.08, (1 - w) * b + w * min(cap(z) * (rock_field(x, z, seed) ** 1.0), cap(z)))
    return fn


def panel_lumps(m, rng, seed, tongues, boulders, zlo, zhi):
    placed = []

    def free(cx, cz, rx, rz):
        return all(abs(cx - a) > (rx + b) * 0.8 or abs(cz - c) > (rz + d) * 1.3 for a, c, b, d in placed)
    for k in range(tongues):
        for _try in range(40):
            rx, th = rng.uniform(2.8, 5.2), rng.uniform(2.0, 3.4)
            cx = rng.uniform(-8.3 + rx, 8.3 - rx)
            cz = rng.uniform(zlo, zhi)
            if free(cx, cz, rx, th * 2):
                break
        placed.append((cx, cz, rx, th * 2))
        depth = rng.uniform(2.2, 4.8) * (0.55 + 0.45 * sstep(8, 20, cz))
        tongue(m, cx, cz, rx, th, depth, seed * 17 + k, tilt=rng.uniform(0.1, 0.5))
    for k in range(boulders):
        for _try in range(40):
            rx, rz = rng.uniform(2.4, 4.0), rng.uniform(2.6, 5.0)
            cx = rng.uniform(-8.3 + rx, 8.3 - rx)
            cz = rng.uniform(zlo, zhi)
            if free(cx, cz, rx, rz):
                break
        placed.append((cx, cz, rx, rz))
        lump(m, cx, cz, rx, rz, rng.uniform(1.8, 3.2) * (0.55 + 0.45 * sstep(8, 20, cz)), seed * 31 + k, rings=5, segs=12, rough=rng.uniform(0.4, 0.6), low=0.9)


def build_panel(seed, calm=False):
    m = Mesh("wall", note="displaced rock panel, border locked")
    store = {}
    cap = cap_calm if calm else cap_natural
    height_grid(m, PXS, PZS, panel_proud(seed, cap), "rock", store=store)
    rng = random.Random(seed * 7919 + 13)
    if calm:
        panel_lumps(m, rng, seed, 2, 1, 40.0, 52.0)
    else:
        panel_lumps(m, rng, seed, 6, 2, 12.0, 52.0)
    return m, store


# ---- faceted rock: a dense displaced sheet, sheared so that brows hang over, then collapsed to large angular facets
CAVE = {}                 # key -> outline of the sculpted panel; x values are panel studs, buttress = (x at z 28, lean, half width, proud, z from, z to)
CAVE["rockwall-a"] = dict(seed=3, buttress=[(-5.6, 0.07, 3.6, 3.7, -9, 40), (3.4, -0.10, 3.0, 2.7, -9, 27), (4.6, 0.06, 4.6, 4.0, 23, 64)], cleft=[(-0.9, -0.08, 0.9, 4, 60)], drips=7)
CAVE["rockwall-b"] = dict(seed=11, buttress=[(4.6, -0.09, 4.0, 3.9, -9, 47), (-4.4, 0.10, 3.2, 2.5, -9, 21), (-4.2, -0.05, 4.4, 3.6, 29, 64)], cleft=[(0.4, 0.09, 0.8, 0, 46)], drips=7, foot=(1.0, 12.8))     # quiet foot: squeezed over the side door it backs the gallery walk
CAVE["rockwall-c"] = dict(seed=29, buttress=[(-0.6, 0.12, 4.6, 4.1, 13, 50), (-6.4, -0.03, 2.6, 2.6, -9, 33), (6.0, 0.05, 2.8, 2.9, -9, 30)], cleft=[(3.6, 0.10, 0.8, 6, 60)], drips=8)


def cap_cave(z, foot=(1.48, 8.0)):
    """Greatest relief at height z: foot = (relief, up to z), then opening to 5.5."""
    return IM.lerp(foot[0], 5.48, sstep(foot[1], foot[1] + 5.5, z)) * (1 - 0.68 * sstep(49, 57, z))


def cell_hash(i, j, k, seed):
    return random.Random((i * 73856093) ^ (j * 19349663) ^ (k * 83492791) ^ (seed * 2654435761)).random()


_CELLS = {}


def blocks(x, z, seed, sx=3.8, sz=5.6):
    """Angular fracture blocks: every Voronoi cell is a tilted plane, so neighbours break along straight edges. About -1..1."""
    i0, j0 = math.floor(x / sx), math.floor(z / sz)
    best = (1e9, 0.0)
    for i in range(i0 - 1, i0 + 2):
        for j in range(j0 - 1, j0 + 2):
            c = _CELLS.get((i, j, seed))
            if c is None:
                h = [cell_hash(i, j, k, seed) for k in range(5)]
                c = _CELLS[(i, j, seed)] = ((i + 0.15 + 0.7 * h[0]) * sx, (j + 0.15 + 0.7 * h[1]) * sz, h[2] * 1.3 - 0.65, h[3] * 1.2 - 0.6, h[4] * 1.2 - 0.6)
            dx, dz = (x - c[0]) / sx, (z - c[1]) / sz
            d = dx * dx + dz * dz
            if d < best[0]:
                best = (d, c[2] + c[3] * dx + c[4] * dz)
    return best[1]


def bed_table(seed):
    rng = random.Random(seed * 101 + 7)
    z, out = -14.0, []
    while z < 76:
        t = rng.choice((rng.uniform(1.8, 3.2), rng.uniform(4.0, 8.0)))
        out.append((z, t, rng.uniform(-0.7, 0.9), rng.random() < 0.42))
        z += t
    return out


def strata(x, z, seed, beds, dip=0.24):
    """Slanted beds, offset against each other: most start with a proud lip and lean back (brow), the others lean out and step back (ledge to stand on)."""
    q = z + dip * x + 2.4 * fbm(x * 0.09, z * 0.05, 3.0, seed + 3, 2)
    for k, (z0, t, _off, shelf) in enumerate(beds):
        if q < z0 + t:
            f = max(0.0, (q - z0) / t)

            def o(n):
                return beds[n][2] + 1.5 * fbm(x * 0.17 + n * 7.3, n * 3.1, 2.0, seed + 5, 2)
            here = o(k) + (1.25 * f if shelf else 0.95 * (1 - f))
            below = o(k - 1) + (1.25 if beds[k - 1][3] else 0.0) if k else here
            return IM.lerp(below, here, sstep(0.0, 0.45, q - z0))
    return 0.0


def cave_proud(cfg):
    seed, beds = cfg["seed"], bed_table(cfg["seed"])

    def fn(x, z):
        warp = 1.9 * fbm(x * 0.12, z * 0.10, 11.0, seed + 8, 3)
        p = 0.9
        for i, (cx, lean, hw, d, za, zb) in enumerate(cfg["buttress"]):
            c = cx + lean * (z - 28) + 1.6 * fbm(z * 0.07, i * 5.0, 1.0, seed + 20, 2)
            t = (x + warp - c) / (hw * (1 + 0.5 * fbm(z * 0.09, i * 9.0, 4.0, seed + 21, 2)))
            prof = min(1.0, max(0.0, (1 - abs(t)) * 2.1)) * (1 + 0.22 * t * (1 if i % 2 else -1))
            env = sstep(za - 1.0, za + 2.0, z + 0.3 * x) * (1 - sstep(zb - 9.0, zb, z - 0.35 * x))
            p = max(p, 0.9 + d * prof * env)
        wx, wz = x + 0.9 * fbm(x * 0.3, z * 0.3, 7.0, seed + 30, 2), z + 0.9 * fbm(x * 0.3, z * 0.3, 13.0, seed + 31, 2)
        p += (0.55 + 0.7 * sstep(-0.35, 0.25, fbm(x * 0.06, z * 0.06, 2.0, seed + 6, 2))) * strata(x, z, seed, beds)
        p += 1.15 * blocks(wx + 0.12 * wz, wz + 0.24 * wx, seed)
        p += 1.0 * fbm(x * 0.10, z * 0.06, 21.0, seed + 40, 2)
        p += 0.55 * (0.45 - abs(fbm(x * 0.38, z * 0.22, 23.0, seed + 41, 3)) * 2.2)
        for cx, lean, w, za, zb in cfg["cleft"]:
            c = cx + lean * (z - 28) + 2.2 * fbm(z * 0.11, 2.0, 6.0, seed + 50, 3)
            k = (1 - sstep(0.35 * w, 1.5 * w, abs(x - c))) * sstep(za, za + 5, z) * (1 - sstep(zb - 6, zb, z))
            p *= 1 - 0.88 * k
        return p
    return fn


def cave_point(cfg, proud):
    """(x, z) of the flat sheet -> point on the rock. The border columns stay exactly on the locked profile."""
    seed, foot = cfg["seed"], cfg.get("foot", (1.48, 8.0))

    def fn(x, z):
        b = border_proud(z)
        side = 11.0 - abs(x)
        if side <= 0:
            return (x, -b, z)
        width = 1.6 + 2.8 * fbm(z * 0.12, 3.0 if x > 0 else 8.0, 1.0, seed + 60, 2)          # the seam is a cleft with a wandering flank
        w = sstep(0.0, max(0.9, width), side)
        p = proud(x, z)
        p = max(0.06, IM.lerp((p - 1.3) / 2.6, p / 5.4, sstep(foot[1] - 1, foot[1] + 5, z))) * cap_cave(z, foot)      # the shallow foot uses its 1.5 fully
        p = IM.lerp(b, min(p, cap_cave(z, foot)), w)
        out = max(0.0, p - b)
        zz = z - 0.34 * out * sstep(9, 14, z) * (1 - sstep(49, 56, z))
        xx = x + 0.30 * out * math.sin(z * 0.13 + seed) * sstep(0.8, 4.0, side)
        return (max(-10.9, min(10.9, xx)), -min(p, cap_cave(zz, foot)), zz)
    return fn


def collapse(bm, tris, locked):
    """Quadric collapse to `tris`; vertices for which locked(co) holds are kept."""
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.verts.index_update()
    keep = [v.index for v in bm.verts if locked(v.co)]
    me = bpy.data.meshes.new("dense")
    bm.to_mesh(me)
    n = len(bm.faces)
    bm.free()
    o = bpy.data.objects.new("dense", me)
    bpy.context.scene.collection.objects.link(o)
    md = o.modifiers.new("d", "DECIMATE")
    md.ratio = tris / n
    if keep:
        g = o.vertex_groups.new(name="keep")
        g.add(keep, 1.0, "REPLACE")
        md.vertex_group, md.vertex_group_factor, md.invert_vertex_group = "keep", 1000.0, True
    ev = o.evaluated_get(bpy.context.evaluated_depsgraph_get())
    out = bmesh.new()
    out.from_mesh(ev.to_mesh())
    ev.to_mesh_clear()
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(me)
    for lay in list(out.verts.layers.deform):
        out.verts.layers.deform.remove(lay)
    return out


def relax(bm, passes, factor=0.5):
    """Light smoothing of the dense sheet (rims stay): removes the stair-steps where a steep flank crosses the sample grid."""
    inner = [a for a in bm.verts if not a.is_boundary]
    for _i in range(passes):
        bmesh.ops.smooth_vert(bm, verts=inner, factor=factor, use_axis_x=True, use_axis_y=True, use_axis_z=True)


def drips(m, point, rng, count, x0, x1, z0, z1, seed, length=(1.8, 5.0), floor=0.5):
    """Stalactites under the deepest brows: search the sheet for undersides and hang small groups from them."""
    spots = []
    x = x0
    while x <= x1:
        z = z0
        while z <= z1:
            lo, hi = point(x, z), point(x, z + 1.0)
            step = lo[1] - hi[1]
            if step > 0.9:
                spots.append((step + rng.uniform(0, 0.5), IM.lerp(lo[0], hi[0], 0.6), IM.lerp(lo[1], hi[1], 0.62), max(lo[2], hi[2])))
            z += 0.5
        x += 0.5
    spots.sort(reverse=True)
    used = []
    for _s, x, y, z in spots:
        if len(used) >= count:
            break
        near = [u for u in used if math.hypot(u[0] - x, u[1] - z) < 5.0]
        if len(near) >= 3 or any(math.hypot(u[0] - x, u[1] - z) < 0.95 for u in near):
            continue
        ln = rng.uniform(*length) * (0.55 if near else 1.0)
        y = min(-0.45, y)
        free = 0.0                                               # hang freely: stop above the next ledge, never lie on the face below
        while free < ln and point(x, z - 1.2 - free)[1] > y + 0.35:
            free += 0.4
        if free < 1.2:
            continue
        ln = min(ln, free, z - floor)
        if ln < 1.2:
            continue
        used.append((x, z))
        spike(m, x, y, z + 0.5, z - ln, min(0.7, 0.2 + 0.11 * ln), seed * 7 + len(used), sides=6, n=3)
    return len(used)


def build_cave(key):
    cfg = CAVE[key]
    m = Mesh("wall", note="sculpted cave rock, one continuous faceted surface, border locked")
    point = cave_point(cfg, cave_proud(cfg))
    sub, nx = 4, 80
    zs = [PH * j / (36 * sub) for j in range(36 * sub + 1)]
    xs = [-10.75 + 21.5 * i / nx for i in range(nx + 1)]
    bm = bmesh.new()
    v = [[bm.verts.new(point(x, z)) for z in zs] for x in xs]
    for i in range(nx):
        for j in range(len(zs) - 1):
            bm.faces.new((v[i][j], v[i + 1][j], v[i + 1][j + 1], v[i][j + 1]))
    for sx, col in ((-11.0, v[0]), (11.0, v[-1])):                 # the coarse locked column fans into the dense sheet
        edge = [bm.verts.new((sx, -border_proud(z), z)) for z in PZS]
        for j in range(36):
            tri = [(edge[j], col[j * sub + k], col[j * sub + k + 1]) for k in range(sub // 2)]
            tri.append((edge[j], col[j * sub + sub // 2], edge[j + 1]))
            tri += [(edge[j + 1], col[j * sub + k], col[j * sub + k + 1]) for k in range(sub // 2, sub)]
            for t in tri:
                bm.faces.new(t if sx > 0 else t[::-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    relax(bm, 1, 0.3)
    bm = collapse(bm, 2580, lambda c: abs(c.x) > 10.99)
    store = {"left": [], "right": []}
    for vv in bm.verts:
        c = vv.co
        if abs(c.x) > 10.99:
            z = min(PZS, key=lambda q: abs(q - c.z))
            vv.co = (math.copysign(11.0, c.x), -border_proud(z), z)
            store["left" if c.x < 0 else "right"].append((round(-vv.co.y, 6), round(vv.co.z, 6)))
            continue
        if c.z < 0.12:
            c.z = 0.0
        elif c.z > PH - 0.12:
            c.z = PH
        c.y = min(-0.02, max(c.y, -cap_cave(c.z, cfg.get("foot", (1.48, 8.0)))))
    for side in store.values():
        side.sort(key=lambda q: q[1])
    m.add(bm, "rock", closed=False)
    drips(m, point, random.Random(cfg["seed"]), cfg["drips"], -8.0, 8.0, 17.0, 50.0, cfg["seed"], floor=13.0)
    return m, store


def cave_panel(key):
    def fn():
        m, store = build_cave(key)
        BORDER[key] = store
        return [m]
    return fn


def rock_panel(key, seed, desc, calm=False):
    def fn():
        m, store = build_panel(seed, calm)
        BORDER[key] = store
        return [m]
    return fn


for _k, _s, _calm, _d in (
        ("rockwall-a", 3, False, "natural cave-wall panel A: leaning buttresses, a deep cleft, slanted strata ledges, overhanging brows with stalactites"),
        ("rockwall-b", 11, False, "natural cave-wall panel B (other seed)"),
        ("rockwall-c", 29, False, "natural cave-wall panel C (other seed)"),
        ("rockwall-calm", 5, True, "calm variant for behind the stair and the gallery"),
):
    ASSETS[_k] = dict(
        name="Dwarfhouse " + _k.replace("-", " ").title(),
        desc=("Natural cave-wall panel 22 x 57, noise-displaced rock, " + _d.split(": ")[-1] if not _calm else
              "Calm cave-wall panel 22 x 57 for behind the stair and the gallery: relief at most 0.5 up to z 24 and 1.0 up to z 36, natural rock above")
        + ". Left and right border profile identical across all four panels (tile freely). Visual only; nothing behind the wall plane y = 0; relief at most 1.5 below z 8, overhangs above.",
        pivot="floor level, centre of the bay, on the wall plane (y = 0 is hall x 75)", fn=rock_panel(_k, _s, _d, _calm) if _calm else cave_panel(_k), calm=_calm, reach=7.0, sharp=70.0 if _calm else 32.0)


# ------------------------------------------------------------------ side door frame
@asset("rockwall-door-frame", "Dwarfhouse Rock Door Frame",
       "Rough rock frame 18 x 21 around the 10 x 14 side door of the great hall: heavy overhanging lintel and jambs that run out into the wall. Covers the vertical joints at the "
       "door edges and the lower edge of the over-door panel at z 14 (the tool squeezes panels from the door top to 57). Relief at most 1.5 below z 8.",
       "floor level, centre of the door; the opening is x -5..5, z 0..14", reach=7.0, sharp=70.0)
def door_frame():
    m = Mesh("frame", note="rock frame")
    xs = coords(-9, 9, 1.0)
    zs = coords(0, 21, 0.75)

    def p(x, z):
        ax = abs(x)
        u = sstep(5.0, 9.0, ax)
        n = 0.5 + 0.5 * fbm(x * 0.33, z * 0.3, 2.0, 41, 3)
        jamb = (1.25 * (1 - u) ** 0.9 + 0.3 * n) * (1 - sstep(10.0, 21.0, z) * 0.0)
        low = min(1.4, jamb) if z < 8 else jamb + 0.8 * sstep(8, 14, z) * (1 - u)
        lint = 3.1 * sstep(12.8, 14.6, z) * (1 - sstep(17.0, 21.0, z)) * (1 - 0.45 * sstep(4.0, 9.0, ax)) * (0.78 + 0.22 * n)
        v = max(low if z < 14 else jamb + 0.8 * (1 - u), lint)
        edge = sstep(0.0, 1.6, 9.0 - ax) * sstep(0.0, 1.2, 21.0 - z)
        v = 0.12 + (v - 0.12) * edge
        if z < 8:
            v = min(v, 1.45)
        return max(v, 0.0)
    skip = lambda xc, zc: abs(xc) < 5.0 and zc < 14.0  # noqa: E731
    height_grid(m, xs, zs, p, "rock", skip=skip)
    # reveal faces of the opening: jambs and soffit run back to the wall plane
    bm = bmesh.new()
    for sx in (-5.0, 5.0):
        row = [(z, p(sx, z)) for z in zs if z <= 14.0]
        for (za, pa), (zb, pb) in zip(row, row[1:]):
            q = [bm.verts.new((sx, -pa, za)), bm.verts.new((sx, -pb, zb)), bm.verts.new((sx, 0.0, zb)), bm.verts.new((sx, 0.0, za))]
            bm.faces.new(q)
    for xa, xb in zip(coords(-5, 5, 1.0), coords(-5, 5, 1.0)[1:]):
        bm.faces.new([bm.verts.new((xa, -p(xa, 14.0), 14.0)), bm.verts.new((xb, -p(xb, 14.0), 14.0)), bm.verts.new((xb, 0.0, 14.0)), bm.verts.new((xa, 0.0, 14.0))])
    m.add(bm, "rock", closed=False, face=(0, 0, 0))
    # a few shelves and a hanging stalactite lump on the lintel
    lump(m, -3.0, 16.2, 3.2, 1.2, 3.8, 51, low=0.45)
    lump(m, 3.4, 18.0, 2.6, 1.3, 3.0, 52, low=0.45)
    lump(m, -7.6, 6.0, 1.2, 1.7, 1.4, 53, low=0.8)
    return [m]


# ------------------------------------------------------------------ outcrop
@asset("rock-outcrop", "Dwarfhouse Rock Outcrop",
       "Rock spur 14 wide, 7 deep, 17 high on the cave floor: broad foot, undercut waist, overhanging brow with stalactites, stalagmites in front. Irregular outline that runs out into the wall "
       "plane. For wall foot and corners.",
       "floor level, centre, on the wall plane", reach=7.0, sharp=32.0)
def outcrop():
    m = Mesh("outcrop", note="one continuous faceted spur, stalactites, stalagmites")
    seed, beds = 47, bed_table(47)

    def track(z, keys):
        for (za, a), (zb, c) in zip(keys, keys[1:]):
            if z <= zb:
                return IM.lerp(a, c, sstep(za, zb, z))
        return keys[-1][1]

    def point(x, z):
        hw = track(z, ((0, 6.8), (6.0, 5.6), (10, 6.6), (13.5, 5.6), (17.6, 1.4))) * (1 + 0.3 * fbm(z * 0.3, 1.0 if x > 0 else 6.0, 2.0, seed, 2))
        d = track(z + 0.55 * x, ((0, 5.4), (3.0, 4.6), (6.5, 3.0), (9.0, 4.7), (11.0, 4.2), (17.6, 0.5)))
        c = -0.7 + 0.12 * (z - 8) + 0.9 * fbm(z * 0.22, 4.0, 1.0, seed + 1, 2)
        t = (x - c) / hw
        prof = min(1.0, max(0.0, (1 - abs(t)) * 2.4)) * (1 - 0.2 * t)
        wx, wz = x + 0.8 * fbm(x * 0.35, z * 0.35, 7.0, seed + 2, 2), z + 0.8 * fbm(x * 0.35, z * 0.35, 13.0, seed + 3, 2)
        rough = 0.75 * strata(x, z, seed, beds) + 1.0 * blocks(wx, wz + 0.24 * wx, seed, 3.0, 3.6) + 0.5 * (0.45 - abs(fbm(x * 0.4, z * 0.25, 3.0, seed + 4, 3)) * 2.2)
        p = min(6.6, max(0.0, d * prof + rough * min(1.0, 1.6 * prof)))
        lim = max(0.0, 7.0 - abs(x)) * 4.0
        p = min(p, lim, max(0.0, 18.0 - z) * 3.0)
        return (x, -p, max(0.0, z - 0.22 * p * sstep(6, 10, z)))
    xs, zs = coords(-7, 7, 0.2), coords(0, 18, 0.2)
    bm = bmesh.new()
    v = [[bm.verts.new(point(x, z)) for z in zs] for x in xs]
    for i in range(len(xs) - 1):
        for j in range(len(zs) - 1):
            q = (v[i][j], v[i + 1][j], v[i + 1][j + 1], v[i][j + 1])
            if max(-a.co.y for a in q) > 0.02:                       # no flat sheet around the spur
                bm.faces.new(q)
    bmesh.ops.delete(bm, geom=[a for a in bm.verts if not a.link_faces], context="VERTS")
    for _i in range(6):                                          # even out the stair-stepped rim
        rim = {a: [e.other_vert(a).co.copy() for e in a.link_edges if e.is_boundary] for a in bm.verts if a.is_boundary and a.co.z > 0.01}
        for a, nb in rim.items():
            c = (nb[0] + nb[1]) / 2 if len(nb) == 2 else a.co
            a.co.x, a.co.z = (a.co.x + c.x) / 2, (a.co.z + c.z) / 2
    relax(bm, 2)
    bm = collapse(bm, 1500, lambda c: False)
    for a in bm.verts:
        a.co.y = min(0.0, a.co.y)
        if a.co.z < 0.1:
            a.co.z = 0.0
    m.add(bm, "rock", closed=False)
    drips(m, point, random.Random(seed), 6, -5.6, -0.5, 7.5, 14.5, seed, length=(1.3, 2.8))
    for i, (x, y, r, h) in enumerate(((4.7, -4.7, 1.15, 4.6), (5.9, -5.6, 0.75, 2.5), (3.6, -5.7, 0.6, 1.5), (-4.6, -5.6, 0.8, 2.1))):
        spike(m, x, y, 0.0, h, r, 80 + i)
    return [m]


# ------------------------------------------------------------------ house facades
def field(m, x0, x1, z0, z1, seed, amp=0.12, skip=None, extra_x=(), extra_z=()):
    xs, zs = coords(x0, x1, 1.0, extra_x), coords(z0, z1, 1.0, extra_z)
    height_grid(m, xs, zs, lambda x, z: amp * (0.5 + 0.5 * fbm(x * 0.35, z * 0.35, 0.5, seed, 3)), "rock", skip=skip)


@asset("house-facade-nave", "Dwarfhouse Facade Nave Side",
       "Rock-hewn house facade 24 x 17.5 for the nave side of a corner dwelling: plinth, corner pilasters, cornice, blind slab portal with stepped lintel, two slits, two lamp niches, "
       "two hexagon lights, rune band. Symmetric, so it also serves the mirrored corner. Relief below 1.0.",
       "floor level, centre of the facade, on the facade plane (front = -y)")
def facade_nave():
    m, g = Mesh("facade", note="field, frames, portal"), Mesh("lights", "glow")
    field(m, -12, 12, 0, 17.5, 21)
    slab(m, -11.8, -3.5, 0, 1.2, 0.5)                                  # plinth band, left and right of the portal
    slab(m, 3.5, 12, 0, 1.2, 0.5)
    for s in (-1, 1):
        slab(m, s * 10.2, s * 11.4, 1.2, 16.0, 0.4)                    # pilasters
        # slit with frame and sill
        a, b = (7.3, 8.7) if s > 0 else (-8.7, -7.3)
        frame(m, a, b, 6.5, 13.6, 0.5, 0.45)
        slab(m, a - 0.5, b + 0.5, 6.0, 6.5, 0.45)
        glow_quad(g, rect(a, b, 6.5, 13.6))
        # niche with a lamp
        a, b = (4.2, 5.8) if s > 0 else (-5.8, -4.2)
        frame(m, a, b, 3.0, 7.6, 0.35, 0.35)
        slab(m, a + 0.1, b - 0.1, 2.85, 3.0, 0.7)
        lantern(m, g, (a + b) / 2, 3.1, 0.2, 0.85)                     # stands on the sill
        hexwin(m, g, s * 5.0, 11.4, 1.35, 0.3)
    # blind portal: slab door, carved panels, bronze plate, stepped lintel
    frame(m, -2.8, 2.8, 0.0, 12.6, 0.7, 0.5)
    slab(m, -2.8, 2.8, 0.0, 1.3, 0.25)
    outline(m, [(-3.5, 13.3), (3.5, 13.3), (2.3, 14.0), (-2.3, 14.0)], 0.5)      # lintel starts on top of the frame head
    slab(m, -2.4, 2.4, 1.3, 12.2, 0.25, "stone mid")
    for k in range(3):
        slab(m, -2.0, 2.0, 1.0 + k * 3.7, 3.6 + k * 3.7, 0.35)
    slab(m, -0.3, 0.3, 5.2, 7.2, 0.42, "gold plain")
    slab(m, -9.0, 9.0, 14.6, 15.8, 0.3, "stone dark")                  # rune band with a frame
    frame(m, -9.0, 9.0, 14.6, 15.8, 0.3, 0.3)
    runes(m, -9.0, 9.0, 14.9, 15.5, 0.38)
    slab(m, -10.2, 10.2, 15.85, 16.05, 0.4, "gold plain")
    slab(m, -11.8, 12, 16.1, 17.5, 0.65)                               # cornice
    return [m, g]


THRESHOLD_H = 0.25                  # the court door threshold; the assembly check allows at most 0.3 in the doorway


@asset("house-facade-court", "Dwarfhouse Facade Court Return",
       "Court return of the corner dwelling, 18 x 17.5: 8.6 x 12 door opening with 0.25 linings and corbel wedges (8.1 clear; the plinth stops at the door, one 0.25 threshold is the only thing in the doorway), stepped crown, outer pilasters, lamp niche, rune band, cornice. "
       "Symmetric about the door, so it serves both corners. Relief below 1.0.",
       "floor level, centre of the door, on the facade plane (front = -y)")
def facade_court():
    m, g = Mesh("facade", note="field, door frame, crown"), Mesh("lights", "glow")
    field(m, -9, 9, 0, 17.5, 22, skip=lambda xc, zc: abs(xc) < 4.3 and zc < 12.0, extra_x=(-4.3, 4.3), extra_z=(12.0,))
    for s in (-1, 1):                                                                 # plinth stops at the door: nothing crosses the doorway
        slab(m, *sorted((s * 4.3, s * 9.0)), 0, 1.2, 0.55)
    slab(m, -9, 9, 16.9, 17.5, 0.7)
    for s in (-1, 1):
        slab(m, *sorted((s * 4.3, s * 4.05)), 0.0, 11.9, 0.25, "stone light")         # linings (their heads sit inside the corbel wedges)
        outline(m, [(4.35, 10.6), (3.75, 12.0), (4.35, 12.0)] if s > 0 else [(-4.35, 10.6), (-4.35, 12.0), (-3.75, 12.0)], 0.7)
        slab(m, *sorted((s * 5.9, s * 6.7)), 0.0, 13.0, 0.5)                              # outer pilasters
    slab(m, -4.3, 4.3, 12.0, 12.3, 0.7)
    frame(m, -5.1, 5.1, 0.0, 13.0, 0.9, 0.45)
    outline(m, [(-6.0, 15.0), (6.0, 15.0), (5.2, 15.8), (-5.2, 15.8)], 0.7)
    slab(m, -4.05, 4.05, 0.0, THRESHOLD_H, 0.7)                                      # the only thing in the doorway: one low threshold
    slab(m, -7.0, 7.0, 15.8, 16.5, 0.3, "stone dark")
    frame(m, -7.0, 7.0, 15.8, 16.5, 0.25, 0.3)
    runes(m, -7.0, 7.0, 16.0, 16.4, 0.38, 0.85)
    frame(m, -0.8, 0.8, 13.9, 14.7, 0.3, 0.3)
    lantern(m, g, 0.0, 14.0, 0.1, 1.0)
    return [m, g]


DOOR_W, DOOR_H = 8.6, 12.0          # the court door opening of house-facade-court (8.6 x 12; 8.1 clear between the linings)


@asset("door-leaf", "Dwarfhouse Door Leaf",
       "Stone slab leaf 8.6 x 0.8 x 12 (the court door opening of the house-facade-court) with carved panels and bronze studs, hinge edge at x 0, extends to +x. Turn about the hinge; the game decides the open angle.",
       "hinge edge at floor level, centre of the thickness; the leaf extends to +x")
def door_leaf():
    m = Mesh("leaf")
    m.box(0.0, DOOR_W, -0.4, 0.4, 0.0, DOOR_H, "stone mid", 0.12)
    sz = DOOR_H / 11.6
    for sy in (-1, 1):
        for k in range(3):
            m.box(1.0, DOOR_W - 1.0, *sorted((sy * 0.4, sy * 0.52)), (0.9 + k * 3.5) * sz, (3.4 + k * 3.5) * sz, "stone light", 0.1)
        for k in range(3):
            for xx in (DOOR_W * 0.3, DOOR_W * 0.7):
                m.box(xx - 0.25, xx + 0.25, *sorted((sy * 0.52, sy * 0.8)), (2.4 + k * 3.2) * sz, (2.9 + k * 3.2) * sz, "gold plain", 0.08)
    m.box(DOOR_W - 0.9, DOOR_W - 0.1, -0.8, 0.8, DOOR_H / 2 - 1.0, DOOR_H / 2 + 1.0, "gold plain", 0.1)
    return [m]


def tier_windows(m, g, specs, proud=0.35):
    for a, b, z0, z1 in specs:
        frame(m, a, b, z0, z1, 0.4, proud)
        glow_quad(g, rect(a, b, z0, z1))


def blind_portal(m, x0, x1, z1):
    frame(m, x0, x1, 0.0, z1, 0.6, 0.4)
    outline(m, [(x0 - 0.6, z1 + 0.6), (x1 + 0.6, z1 + 0.6), (x1 - 0.4, z1 + 1.8), (x0 + 0.4, z1 + 1.8)], 0.5)
    slab(m, x0 + 0.4, x1 - 0.4, 0.0, z1 - 0.4, 0.3, "stone mid")
    runes(m, x0 - 0.4, x1 + 0.4, z1 + 2.0, z1 + 2.8, 0.3, 0.8)


@asset("house-tier2-nave", "Dwarfhouse Tier 2 Nave Side",
       "Second tier of the corner dwelling, nave face 20 x 15.5 (stands on the 17.5 roof, set back 6): two lit slits, blind portal, hexagon light, bronze hearth vent with ember glow, "
       "skirting and cornice. Relief below 1.0.", "bottom of the tier, centre of the width, on the face plane (front = -y)")
def tier2_nave():
    m, g = Mesh("tier", note="field, windows, portal, vent"), Mesh("lights", "glow")
    field(m, -10, 10, 0, 15.5, 23)
    tier_windows(m, g, [(-7.0, -5.6, 4.0, 12.5), (-1.4, 0.0, 4.0, 12.5)])
    blind_portal(m, 2.0, 6.0, 9.5)
    hexwin(m, g, 8.7, 7.5, 1.3, 0.3)
    slab(m, -9.0, -7.6, 8.3, 11.7, 0.8, "gold plain")                       # vent hood
    glow_quad(g, rect(-8.85, -7.75, 8.7, 9.7), -0.85)
    glow_quad(g, rect(-8.85, -7.75, 10.3, 11.1), -0.85)
    slab(m, -10, 10, 14.5, 15.5, 0.7)
    slab(m, -10, 1.4, 0.0, 0.9, 0.4)                                        # skirting stops at the portal frame
    slab(m, 6.6, 10, 0.0, 0.9, 0.4)
    return [m, g]


@asset("house-tier2-court", "Dwarfhouse Tier 2 Court Side",
       "Second tier of the corner dwelling, court face 12 x 15.5: blind portal, hexagon light, two lamps, cornice. Relief below 1.0.",
       "bottom of the tier, centre of the width, on the face plane (front = -y)")
def tier2_court():
    m, g = Mesh("tier"), Mesh("lights", "glow")
    field(m, -6, 6, 0, 15.5, 24)
    blind_portal(m, -3.0, 3.0, 10.5)
    hexwin(m, g, 0.0, 13.5, 1.0, 0.42)                                      # proud of the portal runes
    slab(m, -6, 6, 14.5, 15.5, 0.7)
    for s in (-1, 1):
        lantern(m, g, s * 2.6, 0.8, 0.1, 0.9)
    return [m, g]


@asset("house-tier3", "Dwarfhouse Tier 3",
       "Third tier of the corner dwelling, 16 x 12 (stands on tier 2, set back 6): two tall lit slits, rune band, cornice. The wall panel above climbs on from here. Relief below 1.0.",
       "bottom of the tier, centre of the width, on the face plane (front = -y)")
def tier3():
    m, g = Mesh("tier"), Mesh("lights", "glow")
    field(m, -8, 8, 0, 12.0, 25)
    tier_windows(m, g, [(-3.0, -1.6, 3.0, 9.0), (2.0, 3.4, 3.0, 9.0)], 0.3)
    runes(m, -7.0, 7.0, 1.0, 2.0, 0.3, 0.9)
    slab(m, -8, 8, 11.0, 12.0, 0.6)
    return [m, g]


@asset("terrace-parapet", "Dwarfhouse Terrace Parapet",
       "Roof terrace parapet 12 long: low wall with chamfered cap and tall posts every 3 studs. Repeat along the roof edges (x scale 0.83 for the 10-long court edge).",
       "roof level, centre of the length, on the facade plane (front = -y)")
def terrace_parapet():
    m = Mesh("parapet")
    m.box(-6, 6, -0.8, 0.0, 0.0, 1.5, "stone light", 0.0, drop=("back", "bottom"))     # no floor bevel: the posts own it
    m.box(-6, 6, -0.95, 0.0, 1.5, 1.9, "stone light", 0.12, drop=("bottom",))
    for k in range(5):
        x = -6 + 0.6 + k * 3.0
        m.box(x - 0.5, x + 0.5, -1.1, 0.0, 0.0, 2.5, "stone light", 0.12, drop=("bottom", "back"))
    return [m]


# ------------------------------------------------------------------ gallery, portal, stair
GALLERY_L, GALLERY_DEPTH = 17.0, 8.0
GB = 3.5                    # walking surface of the gallery above the module floor (pivot z 0 is the lowest corbel)
PARAPET_Y = -7.1            # inner face of the gallery parapet (hall x 67.9)
RAIL_Y0, RAIL_Y1 = -7.0, -6.5      # stair rail: hall x 68.0 .. 68.5
POST_Y0, POST_Y1 = -7.2, -6.6      # posts: proud outwards, inner face recessed in the rail


@asset("gallery-ledge", "Dwarfhouse Gallery Ledge",
       "Rock-cut gallery ledge 17 long and 8 deep over the side door: walking surface at z 3.5 (hall height 17.5), uneven rock underside at z 1.4..1.6, two natural corbels down to z 0, edge trim, parapet "
       "with inner face at y -7.1 (hall x 67.9; posts recessed to -7.15). Clear walk 6.0 at the craft portal (relief 1.1).",
       "3.5 below the gallery walking surface (lowest corbel), centre of the length, on the wall plane (y 0 = hall x 75)", reach=7.0, sharp=70.0)
def gallery():
    m = Mesh("ledge", note="slab, corbels, parapet")
    hl = GALLERY_L / 2
    xs, ys = coords(-hl, hl, 1.0), coords(-GALLERY_DEPTH, 0.0, 1.0)
    bm = bmesh.new()                    # underside, facing down
    ug = [[bm.verts.new((x, y, -2.0 - 0.1 * fbm(x * 0.4, y * 0.4, 1.0, 91, 2))) for y in ys] for x in xs]
    for i in range(len(xs) - 1):
        for j in range(len(ys) - 1):
            bm.faces.new((ug[i][j], ug[i + 1][j], ug[i + 1][j + 1], ug[i][j + 1]))
    m.add(bm, "rock", closed=False, face=(0, 0, -1))
    bm = bmesh.new()                    # walking surface
    tg = [[bm.verts.new((x, y, 0.0)) for y in (PARAPET_Y, 0.0)] for x in (-hl, hl)]      # walking surface ends at the parapet
    bm.faces.new((tg[0][0], tg[1][0], tg[1][1], tg[0][1]))
    m.add(bm, "flagstone", closed=False, face=(0, 0, 1))
    # front edge (rock band) and ends
    bm = bmesh.new()
    row = [(x, -GALLERY_DEPTH, 0.0 - 0.0) for x in xs]
    lowr = [(x, -GALLERY_DEPTH + 0.2 * (1 + fbm(x * 0.5, 0, 2.0, 92, 2)), -2.0 - 0.1 * fbm(x * 0.4, -GALLERY_DEPTH * 0.4, 1.0, 91, 2)) for x in xs]
    a, b = [bm.verts.new(p) for p in row], [bm.verts.new(p) for p in lowr]
    for i in range(len(xs) - 1):
        bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    m.add(bm, "rock", closed=False, face=(0, -1, 0))
    for sx in (-hl, hl):
        bm = bmesh.new()
        q = [bm.verts.new((sx, y, z)) for y, z in ((-GALLERY_DEPTH, 0.0), (0.0, 0.0), (0.0, -2.0), (-GALLERY_DEPTH, -2.0))]
        bm.faces.new(q)
        m.add(bm, "rock", closed=False, face=(sx / hl, 0, 0))
    m.box(-hl - 0.05, hl + 0.05, -GALLERY_DEPTH - 0.1, -GALLERY_DEPTH + 0.5, -0.5, 0.0, "stone light", 0.08, drop=("back",))          # trim edge, proud of the end faces
    # parapet: wall, cap, posts. Inner face at PARAPET_Y, cap overhangs outwards only
    m.box(-hl, hl, -GALLERY_DEPTH, PARAPET_Y, 0.0, 1.5, "rock", 0.06, drop=("bottom",))
    m.box(-hl, hl, -GALLERY_DEPTH - 0.2, PARAPET_Y, 1.5, 1.8, "stone light", 0.08, drop=("bottom",))
    for k in range(6):
        x = -hl + 0.5 + k * (GALLERY_L - 1.0) / 5
        m.box(x - 0.6, x + 0.6, -GALLERY_DEPTH - 0.1, PARAPET_Y - 0.05, 0.0, 2.7, "stone light", 0.1, drop=("bottom",))     # inner face recessed 0.05 into the wall: not coplanar with it
        m.box(x - 0.5, x + 0.5, -GALLERY_DEPTH - 0.05, PARAPET_Y - 0.05, 2.7, 3.0, "gold plain", 0.06, drop=("bottom",))
    # natural corbels under the ledge, clear of the door crown: hang from the underside
    lump(m, -6.8, -2.0, 1.5, 1.4, 3.2, 95, low=1.0)
    lump(m, 6.4, -2.0, 1.5, 1.4, 3.2, 96, low=1.0)
    for v in m.bm.verts:
        v.co.z = max(v.co.z, -GB) + GB
    return [m]


@asset("craft-portal", "Dwarfhouse Craft Portal Relief",
       "Shallow blind relief of the craft hall portal, 15 wide, 30 high, on the wall above the gallery: two flat engaged columns, stepped trapezoid lintel with runes, three iron "
       "pilasters, forge glow, anvil hint, wall cressets, bronze vent hood with louvres. Nothing proud by more than 1.1.",
       "gallery floor level, centre of the portal, on the wall plane (front = -y)")
def craft_portal():
    m, g = Mesh("portal", note="columns, lintel, forge, vent"), Mesh("forge", "glow")
    glow_quad(g, rect(-2.2, 2.2, 0.9, 7.6), -0.05)                       # forge glow
    glow_quad(g, rect(-1.2, 1.2, 0.0, 0.7), -0.2)
    for s in (-1, 1):                                                    # flat engaged columns: half hexagon, 1.0 proud
        c = s * 4.6
        for z0, z1, w in ((0.0, 0.8, 2.0), (0.8, 11.8, 1.6), (11.8, 12.5, 2.0)):
            r = w / 2 / math.sin(math.radians(60))
            half = [(c - r, 0.0), (c - r / 2, -w / 2), (c + r / 2, -w / 2), (c + r, 0.0)]       # half hexagon on the wall plane
            m.loft([(z0, half), (z1, half)], "stone light", (True, True))
    for dx in (-2.6, 0.0, 2.6):                                          # iron pilasters, 0.35 proud
        slab(m, dx - 0.35, dx + 0.35, 0.0, 11.0, 0.35, "iron plain")
    slab(m, -3.0, 3.0, 11.2, 12.4, 0.5, "gold plain")
    slab(m, -2.0, 2.0, 0.0, 0.7, 0.4, "gold plain")
    slab(m, -2.2, 2.2, 0.7, 2.3, 0.7, "iron plain")                      # anvil hint
    slab(m, -1.6, 1.6, 2.3, 2.8, 0.8, "iron plain")
    slab(m, -3.7, -3.2, 0.0, 13.5, 0.5)                                  # frame posts; the lintel stone below is the head
    slab(m, 3.2, 3.7, 0.0, 13.5, 0.5)
    slab(m, -6.4, -3.7, 13.5, 14.7, 0.8)                                 # lintel stones: outer blocks, and the middle one above the frame head
    slab(m, 3.7, 6.4, 13.5, 14.7, 0.8)
    slab(m, -3.7, 3.7, 13.5, 14.7, 0.8)
    outline(m, [(-6.1, 14.7), (6.1, 14.7), (4.4, 16.1), (-4.4, 16.1)], 1.0)
    runes(m, -5.55, 5.6, 13.7, 14.5, 0.9, 0.9)
    for s in (-1, 1):                                                    # wall cressets, 1.0 proud, above head height from the floor? arm at 3.3
        x = s * 7.2
        slab(m, x - 0.15, x + 0.15, 3.3, 3.6, 1.0, "iron plain")
        slab(m, x - 0.45, x + 0.45, 3.6, 4.2, 0.9, "gold plain")
        glow_quad(g, rect(x - 0.3, x + 0.3, 4.2, 4.8), -0.85)
    # vent hood above the portal: frame around a glowing slot with louvres
    slab(m, -2.7, 2.7, 16.3, 17.0, 0.7)
    slab(m, -2.7, -2.2, 17.0, 29.5, 0.5)
    slab(m, 2.2, 2.7, 17.0, 29.5, 0.5)
    glow_quad(g, rect(-1.0, 1.0, 17.6, 28.4), -0.1)
    for k in range(6):
        slab(m, -1.8, 1.8, 18.0 + k * 1.1, 18.5 + k * 1.1, 0.4, "gold plain")
    return [m, g]


STAIR_L, STAIR_RISE, STAIR_STEPS = 20.0, 17.5, 35


def stair_top(x):
    """Tread height at x of the stair (rising towards -x), continuous line through the nosings."""
    return (STAIR_L / 2 - x) / STAIR_L * STAIR_RISE


@asset("stair-run", "Dwarfhouse Stair Run",
       "Rock-cut stair run 20 long, 35 steps of 0.5 rise (17.5 in all) rising towards -x, 6.5 studs wide (y -6.5..0) with a slim sloped rail wall and posts at y -7.2..-6.6 (outer face proud by 0.2, inner face recessed in the rail). "
       "Clear width 6.0 beside the calm wall panel: room for two dwarves side by side.",
       "foot of the stair at x +10 floor level, centre of the length, on the wall plane (rises towards -x)")
def stair():
    m = Mesh("stair", note="steps, rail, posts")
    run = STAIR_L / STAIR_STEPS
    prof = [(STAIR_L / 2, 0.0)]
    for i in range(1, STAIR_STEPS + 1):
        z = i * STAIR_RISE / STAIR_STEPS
        prof.append((STAIR_L / 2 - (i - 1) * run, z))
        prof.append((STAIR_L / 2 - i * run, z))
    # steps as one extruded staircase polygon (closed solid under the profile, front face at y -6.5)
    pts = prof + [(-STAIR_L / 2, 0.0)]
    bm = bmesh.new()
    a = [bm.verts.new((x, -6.5, z)) for x, z in pts]
    b = [bm.verts.new((x, 0.0, z)) for x, z in pts]
    n = len(pts)
    for i in range(n):
        bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    # caps are n-gons: triangulate via fan after add (Mesh.add triangulates > 4 verts)
    bm.faces.new(a)
    bm.faces.new(b[::-1])
    m.add(bm, "stone mid", closed=True)
    # rail: sloped wall above the nosing line and the cheek down to the floor
    h = STAIR_RISE
    prism_xz(m, [(STAIR_L / 2, 0.0), (-STAIR_L / 2, 0.0), (-STAIR_L / 2, h + 1.7), (STAIR_L / 2, 1.7)], RAIL_Y0, RAIL_Y1, "rock")
    prism_xz(m, [(STAIR_L / 2, 1.7), (-STAIR_L / 2, h + 1.7), (-STAIR_L / 2, h + 2.0), (STAIR_L / 2, 2.0)], RAIL_Y0, RAIL_Y1, "stone light")
    for x in (-8.2, -2.7, 2.8, 8.4):
        z = stair_top(x)
        # posts stand proud outwards only (outer face -7.2); the inner face -6.6 is recessed inside the rail (-6.5), so no face is coplanar with the rail
        m.box(x - 0.45, x + 0.45, POST_Y0, POST_Y1, z, z + 2.8, "stone light", 0.07, drop=("bottom",))
    return [m]


# ------------------------------------------------------------------ collision proxies (centre, size), studs
def rail_top(i):
    """Top of the rail collision box of stair column i: the visual rail cap (nosing line + 2.0) at the uphill (-x) end of the column."""
    return stair_top(STAIR_L / 2 - STAIR_L / 18 * (i + 1)) + 2.0


PROXIES = {
    "rockwall-a": [("wall", (0, -0.5, 28.5), (22, 1.0, 57))],
    "rockwall-b": [("wall", (0, -0.5, 28.5), (22, 1.0, 57))],
    "rockwall-c": [("wall", (0, -0.5, 28.5), (22, 1.0, 57))],
    "rockwall-calm": [("wall", (0, -0.25, 28.5), (22, 0.5, 57))],
    "rockwall-door-frame": [("left jamb", (-7.0, -0.7, 7), (4, 1.4, 14)), ("right jamb", (7.0, -0.7, 7), (4, 1.4, 14)), ("lintel", (0, -1.2, 17.5), (18, 2.4, 7))],
    "rock-outcrop": [("foot", (-1.0, -2.6, 3.5), (10.0, 5.2, 7.0)), ("brow", (-1.0, -2.4, 9.8), (9.6, 4.8, 5.6)), ("crown", (-1.0, -1.5, 13.8), (6.4, 3.0, 2.4)),
                     ("stalagmites", (5.0, -5.1, 1.6), (3.0, 2.2, 3.2))],
    "house-facade-nave": [("wall", (0, 0.0, 8.75), (24, 0.5, 17.5))],
    "house-facade-court": [("left", (-6.65, 0.0, 8.75), (4.7, 0.5, 17.5)), ("right", (6.65, 0.0, 8.75), (4.7, 0.5, 17.5)), ("over door", (0, 0.0, 14.75), (8.6, 0.5, 5.5))],
    "door-leaf": [("leaf", (DOOR_W / 2, 0, DOOR_H / 2), (DOOR_W, 0.8, DOOR_H))],
    "house-tier2-nave": [("wall", (0, 0.0, 7.75), (20, 0.5, 15.5))],
    "house-tier2-court": [("wall", (0, 0.0, 7.75), (12, 0.5, 15.5))],
    "house-tier3": [("wall", (0, 0.0, 6.0), (16, 0.5, 12))],
    "terrace-parapet": [("wall", (0, -0.4, 1.0), (12, 0.8, 2.0))],
    "gallery-ledge": [("slab", (0, -4.0, GB - 1.0), (17, 8, 2)), ("parapet", (0, -7.55, GB + 0.9), (17, 0.9, 1.8))],
    "craft-portal": [("none", (0, -0.1, 14.0), (12, 0.2, 28))],
    "stair-run": [("step %d" % i, (STAIR_L / 18 * (-i - 0.5) + STAIR_L / 2, -3.25, (i + 1) * STAIR_RISE / 18 / 2), (STAIR_L / 18, 6.5, (i + 1) * STAIR_RISE / 18)) for i in range(18)]
                 + [("rail %d" % i, (STAIR_L / 18 * (-i - 0.5) + STAIR_L / 2, (RAIL_Y0 + RAIL_Y1) / 2, rail_top(i) / 2), (STAIR_L / 18, RAIL_Y1 - RAIL_Y0, rail_top(i))) for i in range(18)],
}


# ------------------------------------------------------------------ assertions on the built geometry
def band_verts(arr, z0, z1):
    return arr[(arr[:, 2] >= z0) & (arr[:, 2] <= z1)]


def assert_all(built):
    out = []
    eps = 1e-6
    # every module: nothing behind the wall plane
    for k, d in GEOM.items():
        if k == "door-leaf":
            continue
        top = max(float(a[:, 1].max()) for a in d.values())
        assert top <= eps, (k, "geometry behind y 0", top)
    # panels: locked borders identical (y and z), left == right, and the relief limits
    panels = [k for k in ("rockwall-a", "rockwall-b", "rockwall-c", "rockwall-calm") if k in BORDER]
    if panels:
        ref = BORDER[panels[0]]["left"]
        for k in panels:
            assert BORDER[k]["left"] == ref and BORDER[k]["right"] == ref, ("border differs", k)
        assert min(p for p, _z in ref) >= 0.0 and max(p for p, _z in ref) <= 1.3
        out.append("panel borders identical on %d panels (%d verts each side, max proud %.2f)" % (len(panels), len(ref), max(p for p, _z in ref)))
        for k in panels:
            a = GEOM[k]["wall"]
            proud = -a[:, 1]
            lowz = proud[a[:, 2] < 8.0]
            assert lowz.max() <= 1.5 + eps, (k, "relief below z 8", lowz.max())
            assert float(np.abs(a[:, 0]).max()) <= 11.0 + eps, (k, "crosses the panel border")
            if k == "rockwall-calm":
                m24 = float(proud[a[:, 2] <= 24.0].max())
                m36 = float(proud[a[:, 2] <= 36.0].max())
                assert m24 <= 0.5 + eps and m36 < 1.1, (m24, m36)
                out.append("calm relief max %.3f up to z 24, %.3f up to z 36" % (m24, m36))
            else:
                out.append("%s relief max %.2f (z<8 %.2f) tris-> see build" % (k, float(proud.max()), float(lowz.max())))
    if "rockwall-b" in GEOM:                 # over the side door (z 14..57) the squeezed panel is the wall of the gallery walk (z 17.5..23.5)
        a = GEOM["rockwall-b"]["wall"]
        zw = 14.0 + a[:, 2] * 43.0 / 57.0
        pr = float((-a[:, 1])[(zw >= 17.5) & (zw <= 17.5 + HEAD)].max())
        assert -PARAPET_Y - pr >= 6.0 - eps, ("gallery clear in front of the over-door panel", pr)
        out.append("gallery walk clear %.2f in front of the over-door panel" % (-PARAPET_Y - pr))
    # facades: relief below 1.0 on the nave side and the upper tiers
    for k in ("house-facade-nave", "house-facade-court", "house-tier2-nave", "house-tier2-court", "house-tier3"):
        if k in GEOM:
            pr = max(float(-a[:, 1].min()) for a in GEOM[k].values())
            assert pr < 1.0, (k, pr)
            out.append("%s relief %.2f" % (k, pr))
    if "house-facade-court" in GEOM:
        lin = GEOM["house-facade-court"]["facade"]
        w = lin[(np.abs(lin[:, 0]) < 4.35) & (lin[:, 2] <= 10.0) & (lin[:, 1] > -0.3) & (lin[:, 1] < 0.0) & (lin[:, 2] >= 0.0) & (lin[:, 2] != 0.45)]
        inner = float(np.abs(w[:, 0]).min())
        assert 2 * inner >= 8.0 - eps, ("door clear", 2 * inner)
        out.append("court door clear %.2f" % (2 * inner))
    # door frame covers the opening and keeps 1.5 below z 8 (checked as a panel relief below)
    if "rockwall-door-frame" in GEOM:
        a = GEOM["rockwall-door-frame"]["frame"]
        assert float((-a[:, 1])[a[:, 2] < 8.0].max()) <= 1.5 + eps
    # stair: clear width per step (walking height band), only vertices of the rail in the band count
    calm_proud = float((-GEOM["rockwall-calm"]["wall"][:, 1])[GEOM["rockwall-calm"]["wall"][:, 2] <= 24.0].max()) if "rockwall-calm" in GEOM else 0.5
    if "stair-run" in GEOM:
        s = GEOM["stair-run"]["stair"]
        assert float(s[:, 1].min()) >= POST_Y0 - eps
        rail = s[s[:, 1] < -6.4]
        assert float(rail[:, 1].max()) <= RAIL_Y1 + eps and float(rail[:, 1].min()) >= POST_Y0 - eps
        run = STAIR_L / STAIR_STEPS
        worst = 99.0
        for i in range(STAIR_STEPS):
            xa, xb = STAIR_L / 2 - (i + 1) * run, STAIR_L / 2 - i * run
            z_t = (i + 1) * STAIR_RISE / STAIR_STEPS
            sel = s[(s[:, 0] >= xa - eps) & (s[:, 0] <= xb + eps) & (s[:, 2] >= z_t + 0.6) & (s[:, 2] <= z_t + HEAD)]
            # obstacles in the band left of the lane: the rail faces; right edge is the wall plane minus the calm relief
            obstacle = float(sel[:, 1].max()) if len(sel) else RAIL_Y1
            clear = (0.0 - calm_proud) - obstacle
            worst = min(worst, clear)
            assert clear >= 6.0 - eps, ("stair clear width", i, clear)
        out.append("stair clear width >= %.3f at all %d steps (rail y %.1f..%.1f, calm relief %.3f)" % (worst, STAIR_STEPS, RAIL_Y0, RAIL_Y1, calm_proud))
    # gallery walk incl. the portal: parapet inner face <= -7.1; portal proud <= 1.1; clear = 7.1 - proud
    if "gallery-ledge" in GEOM:
        gal = GEOM["gallery-ledge"]["ledge"]
        band = gal[(gal[:, 2] >= GB + 0.6) & (gal[:, 2] <= GB + HEAD)]
        assert float(band[:, 1].max()) <= PARAPET_Y + eps, ("parapet inner face", float(band[:, 1].max()))
        wall_proud = calm_proud
        if "craft-portal" in GEOM:
            po = np.vstack(list(GEOM["craft-portal"].values()))
            assert float(-po[:, 1].min()) <= 1.1 + eps, ("portal proud", float(-po[:, 1].min()))
            pb = po[(po[:, 2] >= 0.6) & (po[:, 2] <= HEAD)]
            wall_proud = max(wall_proud, float(-pb[:, 1].min()))
        gl = (-wall_proud) - float(band[:, 1].max())
        assert gl >= 6.0 - eps, ("gallery clear", gl)
        out.append("gallery walk clear %.3f incl. portal (parapet face y %.2f, wall relief %.2f)" % (gl, float(band[:, 1].max()), wall_proud))
    return out


# ------------------------------------------------------------------ build
def build(key):
    a = ASSETS[key]
    props = {"eldoria_world": "ironpeak", "eldoria_solid": False}
    L.STREAM_LIMIT_STUDS = a.get("stream", 96.0)
    b = L.Build(f"{PREFIX}{key}", a["name"], 12 * 3000, xy_tol=200.0, props=props)
    meshes = a["fn"]()
    GEOM[key] = {m.name: np.array([tuple(v.co) for v in m.bm.verts]) for m in meshes}
    for m in meshes:
        tris = sum(len(f.verts) - 2 for f in m.bm.faces)
        assert tris <= 3000, (key, m.name, tris)
    k = IM.STUD
    prox = []
    for name, c, s in PROXIES[key]:
        b.col_box(name, [v * k for v in s], [v * k for v in c], "whole model")
        prox.append({"name": f"COL {name}", "fidelity": "Box", "centerStuds": list(c), "sizeStuds": list(s)})
    IM.finish(b, meshes, {
        "generator": "tools/gen/dwarf_house_kit.py", "max_triangles": 3000, "description": a["desc"], "pivot": a["pivot"],
        "notes": "Studs, kit frame of dwarf_kit.py: x along the wall, y into the mountain (the hall wall plane is y 0 = hall x 75), z up, front = -y. Visual only in the game "
                 "(CanCollide false); the hall wall, house and stair parts of the Studio tools stay the collision. Limits in the spec assume a depth scale of 1. Nothing behind the wall plane (max y <= 0).",
        "streaming": f"extent below {int(L.STREAM_LIMIT_STUDS)} studs (checked)",
    }, reach=a.get("reach", 6.0), sharp=a.get("sharp", 34.0), collision_spec={
        "rule": "Use these boxes where the Studio tools have no part; visual meshes CanCollide = false. The wall plane y 0 is the real wall.",
        "proxies": prox, "passable": [], "nonCollidable": ["glow meshes", "relief"], "farLod": False})
    write_sidecar(key, a)
    sp = json.loads((IM.REPO / "assets/specs" / f"{PREFIX}{key}.json").read_text(encoding="utf-8"))
    print("BUILT %s%s: %s" % (PREFIX, key, ", ".join("%s=%d" % (m["name"], m["triangles"]) for m in sp["modules"])), "dims", sp["dimensions"])
    REPORT.append((key, [(m["name"], m["triangles"]) for m in sp["modules"]], sp["dimensions"]))


def write_sidecar(key, a):
    tags = ["dwarfhouse", "kit", "modular"] + (["rock", "cave", "wall"] if key.startswith(("rockwall", "rock-")) else ["house"] if key.startswith(("house", "terrace", "door-leaf")) else (["stair"] if key == "stair-run" else ["gallery"]))
    p = IM.REPO / "assets/catalog/models" / f"{PREFIX}{key}.json"
    data = {"id": f"{PREFIX}{key}", "summary": a["desc"], "category": "structure" if not key.startswith(("rockwall", "rock-")) else "rock",
            "realms": ["dwarf"], "tags": sorted(set(tags)), "ids": [],
            "notes": "Pivot: " + a["pivot"] + ". Rock-cut dwarf house kit of docs/DWARF-HOUSE-KIT.md, concept tools/gen/dwarf_rockhouse_concept.py. Built only: not imported, uploaded or placed."}
    p.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    keys = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(ASSETS)
    for kk in keys:
        build(kk)
    for line in assert_all(keys):
        print("ASSERT OK:", line)
    if "--views" in argv:
        for kk in keys:
            IM.qa_views(f"{PREFIX}{kk}")
