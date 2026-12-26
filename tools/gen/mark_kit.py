"""env-markkit-*: a pair of colossal stone wardens flanking a river pass, carved into cliff plinths (docs/MARK-KIT.md).

Two original figures: the Spear Warden (hooded helm, forked beard, long spear in the right hand, hanging lantern in the left) and the
Shield Warden (winged crest helm, tower shield on the left arm, both hands on a grounded sword). Each warden is several modules with
ONE common pivot (ground centre of the plinth top, front = -y), so a warden is assembled by placing every module of it at the same point.
Frame: studs, x right, y into the cliff, z up from the foot of the plinth; Roblox (x, z, -y). The plinth top is at z = 50.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/mark_kit.py -- [--only key,...] [--views]
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import dwarf_kit as DK  # noqa: E402  (Clay, cliff, lock, merge helpers; its own asset table is not used)
import ironpeak_mesh as IM  # noqa: E402
from ironpeak_mesh import Mesh, diamond, rect  # noqa: E402

L = IM.L
Rz = DK.Rz
Tr = DK.Tr
ZP = 50.0                      # plinth top = soles of the wardens
ASSETS = {}
PROXIES = {}
TAU = math.tau


def asset(key, name, desc, pivot, **kw):
    def deco(fn):
        ASSETS[key] = dict(name=name, desc=desc, pivot=pivot, fn=fn, **kw)
        return fn
    return deco


# ------------------------------------------------------------------ helpers
def fold(th, z, amp, n1=7, n2=15, seed=0.0, sharp=0.72):
    """Signed fold ridge value around a garment: two sine families whose phase wanders with height."""
    a = math.sin(n1 * th + 1.4 * math.sin(z / 26.0 + seed) + seed)
    b = math.sin(n2 * th + 2.2 * math.sin(z / 12.0 + 2 * seed) + 2 * seed)
    f = 0.68 * (2 * abs(a) - 1) + 0.32 * b           # sharp creases in the valleys, rounded ridges
    return amp * math.copysign(abs(f) ** sharp, f)


def garment(prof, cols, amp, seed, n1=7, n2=15):
    """Loft sections [(z, rx, ry, cy)] with fold ridges: amp(z) -> relative amplitude."""
    secs = []
    for z, rx, ry, cy in prof:
        pts = []
        for i in range(cols):
            th = TAU * i / cols
            f = 1.0 + fold(th, z, amp(z), n1, n2, seed)
            pts.append((rx * f * math.cos(th), cy + ry * f * math.sin(th)))
        secs.append((z, pts))
    return secs


def ell(rx, ry, n=16, cy=0.0, cx=0.0):
    return [(cx + rx * math.cos(TAU * i / n), cy + ry * math.sin(TAU * i / n)) for i in range(n)]


def sheet(m, surf, grid, closed=False, face=(0, -1, 0)):
    """Open sheet from a grid of points grid[row][col] (row up/col across)."""
    bm = bmesh.new()
    g = [[bm.verts.new(p) for p in r] for r in grid]
    for a in range(len(g) - 1):
        for i in range(len(g[0]) - 1):
            bm.faces.new((g[a][i], g[a][i + 1], g[a + 1][i + 1], g[a + 1][i]))
    m.add(bm, surf, closed=closed, face=face)


def slab(m, surf, front, back, face=(0, -1, 0)):
    """Closed thick cloth: two grids (front, back) joined along the four edges."""
    bm = bmesh.new()
    F = [[bm.verts.new(p) for p in r] for r in front]
    B = [[bm.verts.new(p) for p in r] for r in back]
    nr, nc = len(F), len(F[0])
    for a in range(nr - 1):
        for i in range(nc - 1):
            bm.faces.new((F[a][i], F[a][i + 1], F[a + 1][i + 1], F[a + 1][i]))
            bm.faces.new((B[a][i], B[a + 1][i], B[a + 1][i + 1], B[a][i + 1]))
    for i in range(nc - 1):
        bm.faces.new((F[0][i], B[0][i], B[0][i + 1], F[0][i + 1]))
        bm.faces.new((F[-1][i], F[-1][i + 1], B[-1][i + 1], B[-1][i]))
    for a in range(nr - 1):
        bm.faces.new((F[a][0], F[a + 1][0], B[a + 1][0], B[a][0]))
        bm.faces.new((F[a][-1], B[a][-1], B[a + 1][-1], F[a + 1][-1]))
    m.add(bm, surf, closed=True)


def shell(m, surf, rim, apex, prof, cols=36, rows=9, base=(16.2, 18.6), cy=1.0, curl=0.0, tip_dx=0.0):
    """Helmet dome: rows from the rim line rim(theta) up to the apex height, radius profile prof(t)."""
    bm = bmesh.new()
    rings = []
    for r in range(rows + 1):
        t = r / rows
        if r == rows:
            rings.append([bm.verts.new((tip_dx, cy + curl, apex))])
            break
        ring = []
        for i in range(cols):
            th = TAU * i / cols
            z0 = rim(th)
            s = prof(t)
            ring.append(bm.verts.new((base[0] * s * math.cos(th) + tip_dx * t ** 3, cy + base[1] * s * math.sin(th) + curl * t ** 3, z0 + t * (apex - z0))))
        rings.append(ring)
    L.C._bridge(bm, rings, False, False)
    m.add(bm, surf, closed=False, face=(0, 0, 1))


def rod(m, a, b, r, surf, sides=6, cap=(True, True)):
    a, b = Vector(a), Vector(b)
    q = (b - a).to_track_quat("Z", "Y").to_matrix().to_4x4()
    ln = (b - a).length
    m.ngon_prism(sides, [(0, 2 * r), (ln, 2 * r)], surf, cap, 22.5, matrix=Matrix.Translation(a) @ q)


def transform(m, mtx):
    bmesh.ops.transform(m.bm, matrix=mtx, verts=m.bm.verts)


def into(dst, src, mtx=None):
    """Copy a Mesh (with its surface tags) into another."""
    DK._merge(dst, src, mtx if mtx is not None else Matrix.Identity(4))


def tint(f, nm):
    """Weathered stone tone: lighter on upward faces, darker below, slow drift with position."""
    c = f.calc_center_median()
    n = f.normal
    drift = 0.9 + 0.1 * IM.fbm(c.x / 55.0, c.y / 55.0, c.z / 55.0, 7, 3)
    up = 0.78 + 0.22 * max(0.0, n.z) ** 0.7 + 0.04 * (1.0 - abs(n.x))
    k = max(0.55, min(1.0, up * drift))
    return (k * 1.0, k * 0.985, k * 0.96)


# ================================================================== cloth helpers
def skin(m, surf, rows, cols, fn, cyclic=True):
    """Grid surface from fn(u, v) -> (x, y, z), u = row 0..1, v = column 0..1; outward by the centroid test."""
    bm = bmesh.new()
    V = [[bm.verts.new(fn(r / (rows - 1), c / (cols if cyclic else cols - 1))) for c in range(cols)] for r in range(rows)]
    for r in range(rows - 1):
        for c in range(cols if cyclic else cols - 1):
            c2 = (c + 1) % cols
            bm.faces.new((V[r][c], V[r][c2], V[r + 1][c2], V[r + 1][c]))
    bm.normal_update()
    cen = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
    if sum(f.calc_area() * f.normal.dot(f.calc_center_median() - cen) for f in bm.faces) < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    m._raw(bm, surf)


def tube_skin(m, surf, pts, rad, cols=16, amp=0.1, seed=0.0, flat=0.92, k=3, n1=5, n2=9):
    """Folded sleeve along a path: rings around the path with fold ridges."""
    fine, r = DK.smooth_path(pts, rad, k)
    n = len(fine)
    ref = Vector((1.0, 0.2, 0.1)).normalized()

    def fn(u, v):
        i = min(n - 1, int(round(u * (n - 1))))
        t = (fine[min(i + 1, n - 1)] - fine[max(i - 1, 0)]).normalized()
        a = t.cross(ref).normalized()
        b = t.cross(a).normalized()
        th = TAU * v
        f = 1.0 + fold(th, fine[i].z * 1.3 + fine[i].y, amp, n1, n2, seed)
        return tuple(fine[i] + a * (math.cos(th) * r[i] * f) + b * (math.sin(th) * r[i] * flat * f))
    skin(m, surf, n, cols, fn)


def robe_skin(m, hem, waist, h, rows, cols, amp_hem, amp_top, n1, n2, seed, cy_hem=-2.0, lift=6.0):
    def fn(u, v):
        u = u ** 1.3
        th = TAU * v
        s = (1 - u) ** 1.7
        rx, ry = waist[0] + (hem[0] - waist[0]) * s, waist[1] + (hem[1] - waist[1]) * s
        z = ZP + h * u
        a = amp_top + (amp_hem - amp_top) * (1 - u) ** 1.15
        f = fold(th, z, a, n1, n2, seed)
        z += lift * (1 - u) ** 5 * max(0.0, -f / a)
        return (rx * (1 + f) * math.cos(th), cy_hem * s + ry * (1 + f) * math.sin(th), z)
    skin(m, "rock", rows, cols, fn)


def mantle_skin(m, z_hem, z_neck, rx, ry, rows=15, cols=48, seed=3.1, droop=16.0):
    def fn(u, v):
        th = TAU * v
        r = (1 - u) ** 0.9
        z = z_hem + (z_neck - z_hem) * u ** 1.5 - droop * r * math.cos(th) ** 2 - 6.0 * (1 - u) ** 4 * (0.5 + 0.5 * math.cos(11 * th))
        f = fold(th, z, 0.05 + 0.08 * (1 - u), 7, 14, seed)
        return ((22 + (rx - 22) * r) * (1 + f) * math.cos(th), 1.0 + (17 + (ry - 17) * r) * (1 + f) * math.sin(th), z)
    skin(m, "rock", rows, cols, fn)


def cloak_slab(m, z0, z1, span, seed, amp=0.15, rx=(50, 26, 8), ry=(38, 14, 8), rows=22, cols=28):
    F, B = [], []
    for k in range(rows):
        u = k / (rows - 1)
        z = z0 + (z1 - z0) * u
        rf, rb = [], []
        for i in range(cols):
            v = i / (cols - 1) * 2 - 1
            th = math.radians(180 + v * span)
            ax = rx[0] + rx[1] * (1 - u) ** 1.5 - rx[2] * u
            ay = ry[0] + ry[1] * (1 - u) ** 1.4 - ry[2] * u
            f = fold(th, z, amp * (1 - 0.5 * u), 6, 12, seed)
            hang = 7.0 * (1 - u) ** 4 * max(0.0, -f / amp) if u < 0.3 else 0.0
            x, y = ax * (1 + f) * math.cos(th), ay * (1 + f) * math.sin(th) + 2
            rf.append((x, y, z + hang))
            rb.append((x * 0.95, y - 3.6, z + hang))
        F.append(rf)
        B.append(rb)
    slab(m, "rock", F, B, face=(0, 1, 0))


# ================================================================== SPEAR WARDEN
# ---- robe -------------------------------------------------------------------------------------------------------------
def boots(m, spread=17.0, toe=-36.0):
    for s in (-1, 1):
        n = Mesh("t")
        n.loft([(ZP - 3, DK._squarish2(21, 44, 7)), (ZP + 2, DK._squarish2(21.5, 44, 7)), (ZP + 7, DK._squarish2(19, 34, 7)), (ZP + 11, DK._squarish2(17, 24, 7))],
               "rock", (True, False))
        n.box(-7, 7, -23, -7, ZP - 3, ZP + 6, "rock", 2.4, drop=("bottom",))
        into(m, n, Tr(s * spread, toe + 5, 0) @ Rz(7 * s))


def tabard(t, w0, w1, z_top, drop, pleats=6.0, amp=3.4, rows=22, cols=17, y0=28.0):
    front, back = [], []
    for k in range(rows):
        u = k / (rows - 1)
        rowf, rowb = [], []
        for i in range(cols):
            v = i / (cols - 1) * 2 - 1
            zbot = ZP + drop + 30 * abs(v) ** 1.2 - 6 * (1 - abs(v))
            z = zbot + (z_top - zbot) * u
            half = w0 + (w1 - w0) * (1 - u) ** 1.3
            x = v * half
            ripple = amp * math.sin(v * pleats + 0.4 * u) * (0.45 + 0.55 * (1 - u)) + 1.2 * math.sin(u * 7.0 + v * 2.0)
            ym = -(y0 + 14 * (1 - u) ** 1.2) * math.sqrt(max(0.0, 1 - (x / (66 - 22 * u)) ** 2)) - 3.6 + ripple
            rowf.append((x, ym - 1.8, z))
            rowb.append((x, ym + 2.4, z))
        front.append(rowf)
        back.append(rowb)
    slab(t, "rock", front, back)


@asset("warden-spear-robe", "Markkit Spear Warden Robe", "Spear Warden, lower robe 170 high: deeply folded robe flaring to a 124 wide hem with a lifted, scalloped edge, front tabard with a pointed hem, boots.",
       "warden origin: ground centre of the plinth top (z = 50 in the cliff frame); place every module of the warden at the same point")
def spear_robe():
    r = Mesh("robe", "structure", note="robe body")
    robe_skin(r, (63, 47), (37, 27), 170, 22, 68, 0.21, 0.06, 8, 15, 1.7)
    t = Mesh("tabard", note="front tabard, boots")
    tabard(t, 20, 33, ZP + 158, 8)
    boots(t)
    t.rib([(-17, ZP + 36), (-9, ZP + 25), (0, ZP + 38), (9, ZP + 25), (17, ZP + 36)], 2.6, 1.4, -42.5, "gold plain")
    return [r, t]


# ---- body ---------------------------------------------------------------------------------------------------------------
def fist(c, at, size=(11, 10, 11), rot=(0, 0, 0)):
    c.block(at, size, rot, 2.2)


SLEEVES = {
    "spear": (((-47, 1, 216), (-63, -3, 176), (-62, -14, 158), (-60, -24, 151)), ((47, 1, 216), (68, -8, 178), (66, -30, 171), (60, -48, 168))),
    "shield": (((-47, 1, 216), (-60, -4, 180), (-53, -22, 170), (-43, -32, 171)), ((47, 1, 216), (62, -4, 184), (56, -24, 180), (47, -36, 182))),
}


def torso_clay(kind):
    c = DK.Clay()
    zz = lambda r: ZP + r  # noqa: E731
    c.loft([(zz(136), ell(31, 21)), (zz(158), ell(34, 22, cy=-1)), (zz(185), ell(41, 25, cy=-2)), (zz(210), ell(46, 25, cy=-2)), (zz(228), ell(38, 21, cy=0)), (zz(240), ell(14, 13, cy=1))])
    c.tube([(0, 0.5, zz(228)), (0, 1.5, zz(244))], [11.5, 10.0])
    if kind == "spear":
        c.tube([(-47, 1, zz(216)), (-62, -2, zz(172)), (-62, -14, zz(154)), (-60, -26, zz(141))], [13.5, 12.5, 11.5, 9.0], flat=0.9)
        fist(c, (-60, -27, zz(133)), (13, 12, 15))
        c.tube([(47, 1, zz(216)), (68, -8, zz(176)), (66, -30, zz(168)), (60, -52, zz(166))], [13.5, 12.5, 11.5, 9.5], flat=0.9)
        fist(c, (59, -58, zz(163)), (13, 12, 13), (0, 0, 15))
    else:
        c.tube([(-47, 1, zz(216)), (-60, -4, zz(176)), (-52, -22, zz(166)), (-40, -34, zz(168))], [13.5, 12.5, 11.5, 9.5], flat=0.9)
        fist(c, (-39, -35, zz(164)), (14, 13, 14))
        c.tube([(47, 1, zz(216)), (62, -4, zz(180)), (56, -24, zz(176)), (46, -40, zz(180))], [13.5, 12.5, 11.5, 9.5], flat=0.9)
        fist(c, (44, -42, zz(178)), (13, 12, 13))
    return c


def sleeves(m, kind, seed):
    for k, (pts, end) in enumerate(zip(SLEEVES[kind], (21.0, 19.0))):
        P = [(x, y, ZP + z) for x, y, z in pts]
        tube_skin(m, "rock", P, [15.5, 15.0, 15.5, end], 18, 0.11, seed + k * 2.3, 0.94, 3, 5, 9)


@asset("warden-spear-body", "Markkit Spear Warden Body", "Spear Warden, body 100 high: belted chest, both arms in wide folded sleeves (right fist on the shaft, left holding up the lantern), "
       "scalloped shoulder mantle and back cloak.", "warden origin: ground centre of the plinth top; place every module of the warden at the same point")
def spear_body():
    m = Mesh("torso", note="chest and arms")
    m._raw(torso_clay("spear").fire(1.15, 2850, 1), "rock")
    cl = Mesh("cloth", note="mantle, sleeves, belt")
    mantle_skin(cl, ZP + 188, ZP + 239, 62, 38)
    sleeves(cl, "spear", 2.0)
    cl.loft([(ZP + 146, ell(33.5, 23.5, 24, -0.8)), (ZP + 148, ell(35.0, 24.5, 24, -0.8)), (ZP + 158, ell(35.0, 24.5, 24, -0.8)), (ZP + 160, ell(33.5, 23.5, 24, -0.8))], "gold plain", (True, True))
    cl.relief(diamond(0, ZP + 153, 7.0, 7.0), -24.0, 3.0, 1.0, "rock")
    cl.relief(diamond(0, ZP + 153, 4.0, 4.0), -26.5, 1.4, 0.6, "gold plain")
    ck = Mesh("cloak", note="back cloak")
    cloak_slab(ck, ZP + 6, ZP + 226, 66, 4.0)
    return [m, cl, ck]


# ---- head ---------------------------------------------------------------------------------------------------------------
def face_clay(kind):
    """Human warden face, skull centre at the origin, front = -y, about 36 high."""
    c = DK.Clay()
    c.ball((0, 2.0, 5.0), (14.5, 17.0, 15.0))                                # cranium
    c.ball((0, -3.5, -8.0), (11.5, 12.5, 10.5))                              # jaw
    for s in (-1, 1):
        c.ball((s * 8.6, -10.5, -1.5), (5.2, 4.6, 3.8))                       # cheekbone
        c.ball((s * 10.2, -3.0, -8.8), (4.8, 7.0, 6.0))                       # jaw angle
        c.block((s * 5.6, -14.0, 3.9), (10.5, 4.4, 3.0), (6, s * 10, s * -14), 0.8)   # brow ridge
        c.ball((s * 5.3, -12.2, 1.6), (3.2, 2.0, 2.4))                        # eyeball
        c.block((s * 5.3, -13.7, 2.9), (6.4, 1.6, 1.1), (0, 0, s * -8), 0.3)  # upper lid
        c.block((s * 5.4, -13.2, 0.3), (5.8, 1.3, 0.9), (0, 0, s * -4), 0.3)  # lower lid
        c.ball((s * 2.9, -15.2, -6.4), (2.5, 2.1, 1.9))                       # nostril wing
        c.ball((s * 14.2, 3.0, -1.0), (1.8, 3.2, 4.4))                        # ear
    c.tube([(0, -13.6, 4.0), (0, -17.0, -1.0), (0, -19.6, -5.2)], [2.0, 2.5, 3.0])    # nose bridge to tip
    c.tube([(-5.3, -13.2, -10.9), (-2.4, -15.4, -10.2), (0, -15.9, -10.0), (2.4, -15.4, -10.2), (5.3, -13.2, -10.9)], [1.0, 1.35, 1.5, 1.35, 1.0], flat=0.8)   # upper lip
    c.tube([(-4.2, -13.0, -12.9), (0, -15.0, -13.2), (4.2, -13.0, -12.9)], [1.1, 1.45, 1.1], flat=0.8)       # lower lip
    if kind == "spear":
        c.ball((0, -12.4, -16.4), (5.0, 3.4, 3.6))                            # chin under the beard
    else:
        c.ball((0, -13.8, -16.5), (6.0, 3.8, 3.8))                            # firm square chin
        c.ball((0, -9.0, -18.2), (8.5, 6.5, 2.3))
    c.tube([(0, 2.5, -14.0), (0, 3.0, -26.0), (0, 3.0, -36.0)], [8.4, 8.8, 9.2])      # neck
    return c


def beard(h, kind):
    if kind == "spear":
        for s in (-1, 1):
            DK.lock(h, [(s * 0.6, -15.4, -9.9), (s * 5.0, -15.2, -10.8), (s * 10.4, -11.5, -14.2), (s * 11.0, -8.5, -22.0)], [1.7, 2.4, 2.0, 0.3], "rock", 6)
            DK.lock(h, [(s * 0.9, -15.7, -10.2), (s * 6.0, -15.4, -12.6), (s * 8.0, -13.4, -19.0), (s * 8.4, -12.0, -28.0)], [1.4, 2.0, 1.8, 0.3], "rock", 5)
        for row, (n, w, y, zt, zb, r) in enumerate(((11, 12.5, -6.0, -4.0, -46.0, 3.1), (8, 8.0, -12.5, -11.0, -54.0, 3.2), (5, 4.2, -15.0, -15.0, -62.0, 3.0))):
            for i in range(n):
                t = i / (n - 1) * 2 - 1
                sway = 1.6 * math.sin(i * 1.9 + row)
                DK.lock(h, [(t * w, y, zt), (t * w * 1.08, y - 3.0 - row * 0.8, zt + (zb - zt) * 0.30), (t * w * 0.72 + sway, y - 5.4 - row * 0.9, zt + (zb - zt) * 0.66),
                            (t * w * 0.30 + t * 2.2 + sway, y - 7.0 - row, zb + (4 if i % 2 else 0))], [r * 0.85, r, r * 0.88, 0.35], "rock", 5)
    else:
        for s in (-1, 1):
            DK.lock(h, [(s * 0.6, -15.4, -9.9), (s * 5.0, -15.2, -10.6), (s * 9.0, -12.5, -12.6), (s * 11.4, -8.0, -15.0)], [1.4, 1.8, 1.5, 0.3], "rock", 5)
        for i in range(5):
            t = i / 4 * 2 - 1
            DK.lock(h, [(t * 6.0, -13.4, -14.4), (t * 5.0, -15.0, -18.5), (t * 3.4, -15.0, -23.0), (t * 2.6, -14.0, -27.0 - (3 - abs(t) * 3))], [2.3, 2.6, 2.1, 0.4], "rock", 5)


def cheek(m, s, z0=-13.0, z1=0.5, rx=17.6, ry=20.0, cy=1.2, th=(-40.0, 22.0), flare=3.2, thick=2.4, toe=8.0):
    """Cheek plate following the side of the head, flaring out at the foot, pointed towards the chin."""
    rows, cols = 7, 10
    F, B = [], []
    for r in range(rows):
        u = r / (rows - 1)
        rf, rb = [], []
        for c in range(cols):
            v = c / (cols - 1)
            a = math.radians(th[0] + (th[1] - th[0]) * v)
            if s < 0:
                a = math.pi - a
            lo = z0 + toe * (1 - v) ** 2.2
            z = lo + (z1 - lo) * u
            k = 1.0 + flare / rx * (1 - u) ** 1.6
            rf.append((rx * k * math.cos(a), cy + ry * k * math.sin(a), z))
            rb.append(((rx - thick) * k * math.cos(a), cy + (ry - thick) * k * math.sin(a), z))
        F.append(rf)
        B.append(rb)
    slab(m, "rock", F, B, face=(s, 0, 0))
    # gold edge along the foot
    e = [(rx * (1 + flare / rx) * math.cos(math.pi - math.radians(th[0] + (th[1] - th[0]) * c / (cols - 1)) if s < 0 else math.radians(th[0] + (th[1] - th[0]) * c / (cols - 1))),
          cy + ry * (1 + flare / rx) * math.sin(math.pi - math.radians(th[0] + (th[1] - th[0]) * c / (cols - 1)) if s < 0 else math.radians(th[0] + (th[1] - th[0]) * c / (cols - 1))),
          z0 + toe * (1 - c / (cols - 1)) ** 2.2 + 0.8) for c in range(cols)]
    bm = bmesh.new()
    lo = [bm.verts.new((x, y, z - 0.5)) for x, y, z in e]
    hi = [bm.verts.new((x, y, z + 2.2)) for x, y, z in e]
    for i in range(cols - 1):
        bm.faces.new((lo[i], lo[i + 1], hi[i + 1], hi[i]))
    g = Mesh("t")
    g.add(bm, "gold plain", closed=False, face=(s, -1, 0))
    into(m, g)


def spear_helm(m):
    """Hooded mountain helm: tall pointed crown that curls back, hanging back skirt, gold brow band, nasal bar, cheek plates."""
    rim = lambda th: -1.5 + 8.2 * max(0.0, -math.sin(th)) ** 1.4 - 14.0 * max(0.0, math.sin(th)) ** 1.1    # noqa: E731
    prof = lambda t: (1 - t ** 1.25) ** 0.78 * (1 + 0.05 * math.sin(t * 9))       # noqa: E731
    shell(m, "rock", rim, 36.0, prof, 40, 11, (16.4, 19.2), 1.2, curl=11.0)
    # brow band follows the front rim
    bm = bmesh.new()
    pts = []
    for i in range(41):
        th = math.radians(200 + 140 * i / 40)
        z0 = rim(th) + 0.4
        pts.append((th, z0))
    lo = [bm.verts.new((16.9 * math.cos(th), 1.2 + 19.7 * math.sin(th), z0 - 0.2)) for th, z0 in pts]
    hi = [bm.verts.new((16.9 * math.cos(th) * 0.995, 1.2 + 19.7 * math.sin(th) * 0.995, z0 + 4.2)) for th, z0 in pts]
    for i in range(40):
        bm.faces.new((lo[i], lo[i + 1], hi[i + 1], hi[i]))
    g = Mesh("band")
    g.add(bm, "gold plain", closed=False, face=(0, -1, 0))
    into(m, g)
    m.box(-1.5, 1.5, -21.2, -18.6, -6.0, 10.5, "iron plain", 0.5, rot=(8, 0, 0))                    # nasal
    for s in (-1, 1):
        cheek(m, s)


@asset("warden-spear-head", "Markkit Spear Warden Head", "Spear Warden, head 50 high: stern bearded face, deep brow, hooded pointed helm with gold brow band, nasal bar and cheek plates, "
       "long forked beard.", "warden origin: ground centre of the plinth top; place every module of the warden at the same point", sharp=34.0)
def spear_head():
    f = Mesh("face", note="face and neck")
    f._raw(face_clay("spear").fire(0.52, 2900, 1), "rock")
    hm, bd = Mesh("helm", note="helm"), Mesh("beard", note="beard and moustache")
    spear_helm(hm)
    beard(bd, "spear")
    at = Tr(0, -2.0, ZP + 263.0) @ Matrix.Rotation(math.radians(-4), 4, "X")
    for mm in (f, hm, bd):
        transform(mm, at)
    return [f, hm, bd]


# ---- spear and lantern --------------------------------------------------------------------------------------------------
SPEAR_AT = (-60.0, -27.0)


@asset("warden-spear-spear", "Markkit Spear Warden Spear", "The long spear, 360 high from the plinth: banded octagonal shaft, gold rings, leaf blade with midrib and two wing lugs, butt spike "
       "(the right fist is part of the body module).", "warden origin: ground centre of the plinth top; place every module of the warden at the same point")
def spear_spear():
    m = Mesh("shaft", note="shaft, bindings, blade")
    x, y = SPEAR_AT
    z1 = ZP + 360
    m.ngon_prism(8, [(ZP, 5.2), (z1 - 40, 5.8)], "iron plain", (True, True), 22.5, at=(x, y))
    for z in range(int(ZP + 40), int(z1 - 40), 58):                                                        # bands
        m.ngon_prism(8, [(z, 9.0), (z + 1.4, 11.0), (z + 5.2, 11.0), (z + 6.6, 9.0)], "gold plain", (True, True), 22.5, at=(x, y))
    for z in (ZP + 6, ZP + 14):
        m.ngon_prism(8, [(z, 8.0), (z + 3.0, 8.0)], "gold plain", (True, True), 22.5, at=(x, y))
    # binding below the blade
    m.ngon_prism(8, [(z1 - 62, 8.0), (z1 - 58, 12.0), (z1 - 32, 12.0), (z1 - 28, 8.0)], "gold plain", (True, True), 22.5, at=(x, y))
    for k in range(5):
        m.ngon_prism(8, [(z1 - 58 + k * 6.5, 12.0), (z1 - 56.6 + k * 6.5, 13.6), (z1 - 55 + k * 6.5, 12.0)], "iron plain", (True, True), 22.5, at=(x, y))
    # blade: leaf with raised midrib
    def sec(z, hw, th):
        return (z, [(x - hw, y), (x, y - th), (x + hw, y), (x, y + th)])
    blade = [sec(z1 - 40, 3.6, 3.6), sec(z1 - 30, 7.6, 3.8), sec(z1 - 8, 14.0, 3.2), sec(z1 + 14, 12.0, 2.6), sec(z1 + 34, 6.0, 1.7), sec(z1 + 52, 0.4, 0.4)]
    m.loft(blade, "iron plain", (True, True))
    m.loft([sec(z1 - 36, 3.4, 4.6), sec(z1 - 8, 2.4, 5.0), sec(z1 + 40, 0.5, 1.4)], "gold plain", (True, True))
    for s in (-1, 1):                                                                                          # wing lugs
        n = Mesh("t")
        n.loft([(0, [(-1.4, -1.6), (-1.4, 1.6), (1.4, 1.6), (1.4, -1.6)]), (14, [(-0.4, -0.5), (-0.4, 0.5), (0.4, 0.5), (0.4, -0.5)])], "gold plain", (True, True))
        into(m, n, Tr(x + s * 6, y, z1 - 44) @ Matrix.Rotation(math.radians(80 * s), 4, "Y") @ Matrix.Rotation(math.radians(-8), 4, "Y"))
    m.ngon_prism(8, [(ZP - 6, 0.5), (ZP, 8.0)], "iron plain", (True, True), 22.5, at=(x, y))                    # butt spike
    return [m]


@asset("warden-spear-lantern", "Markkit Spear Warden Lantern", "The warden's hanging lantern 44 high: ring and chain from the left fist, iron cage with gold caps, a glow core "
       "(glow mesh needs the Neon material).", "warden origin: ground centre of the plinth top; place every module of the warden at the same point")
def spear_lantern():
    m, g = Mesh("cage", note="chain and cage"), Mesh("glow", note="light core")
    cx, cy, zt = 59.0, -56.0, ZP + 148.0
    for k in range(5):                                                   # chain links
        m.box(cx - 0.9 + (0.0), cx + 0.9, cy - 1.2 - (k % 2) * 0.6, cy + 1.2 + (k % 2) * 0.6, zt - 3.0 - k * 3.4, zt - 0.2 - k * 3.4, "iron plain", 0.3)
    z0 = zt - 20.0
    m.loft([(z0 + 0.0, DK._squarish2(18, 18, 4).__class__([(cx + a, cy + b) for a, b in DK._squarish2(18, 18, 4)])),
            (z0 - 3.0, [(cx + a, cy + b) for a, b in DK._squarish2(20, 20, 4)]), (z0 - 5.0, [(cx + a, cy + b) for a, b in DK._squarish2(20, 20, 4)]), (z0 - 6.0, [(cx + a, cy + b) for a, b in DK._squarish2(15, 15, 3)])],
           "gold plain", (True, True))
    m.loft([(z0 + 1.5, [(cx + a, cy + b) for a, b in DK._squarish2(9, 9, 2)]), (z0 + 7.5, [(cx + a, cy + b) for a, b in DK._squarish2(4, 4, 1)])], "gold plain", (True, True))   # roof peak
    zb = z0 - 6.0 - 20.0
    for sx in (-1, 1):
        for sy in (-1, 1):
            m.box(cx + sx * 7.7 - 0.9, cx + sx * 7.7 + 0.9, cy + sy * 7.7 - 0.9, cy + sy * 7.7 + 0.9, zb, z0 - 6.0, "iron plain", 0.2)
    m.loft([(zb - 1.2, [(cx + a, cy + b) for a, b in DK._squarish2(15, 15, 3)]), (zb, [(cx + a, cy + b) for a, b in DK._squarish2(15.6, 15.6, 3)]), (zb + 1.4, [(cx + a, cy + b) for a, b in DK._squarish2(15.6, 15.6, 3)]),
            (zb + 2.6, [(cx + a, cy + b) for a, b in DK._squarish2(11, 11, 2)])], "gold plain", (True, True))
    m.ngon_prism(6, [(zb - 6.0, 0.4), (zb - 1.2, 4.0)], "gold plain", (True, True), at=(cx, cy))                  # pendant
    g.ngon_prism(8, [(zb + 3.0, 8.0), (zb + 8.0, 11.5), (zb + 14.0, 11.5), (zb + 19.0, 8.0)], "glow", (True, True), 22.5, at=(cx, cy))
    return [m, g]


# ================================================================== SHIELD WARDEN
@asset("warden-shield-robe", "Markkit Shield Warden Robe", "Shield Warden, lower robe 170 high: heavy pleated skirt flaring to a 116 wide hem over scaled leg guards with gold bands, broad boots, "
       "pleated apron.", "warden origin: ground centre of the plinth top; place every module of the warden at the same point")
def shield_robe():
    r = Mesh("robe", note="robe body")
    robe_skin(r, (58, 44), (36, 26), 170, 22, 66, 0.17, 0.05, 10, 16, 9.1, lift=4.0)
    t = Mesh("guards", note="leg guards, boots, pleated apron")
    for s in (-1, 1):
        n = Mesh("t")
        n.loft([(ZP + 8, DK._squarish2(26, 30, 8)), (ZP + 36, DK._squarish2(23, 27, 8)), (ZP + 66, DK._squarish2(24, 28, 8)), (ZP + 74, DK._squarish2(22, 24, 8))], "rock", (True, True))
        for z in (ZP + 18, ZP + 40, ZP + 60):
            n.loft([(z, DK._squarish2(24.5, 28.5, 8)), (z + 2.0, DK._squarish2(25.5, 29.5, 8)), (z + 3.4, DK._squarish2(24.5, 28.5, 8))], "gold plain", (True, True))
        into(t, n, Tr(s * 19, -29, 0))
    boots(t, 19.0, -45.0)
    tabard(t, 21, 27, ZP + 160, 76, pleats=9.0, amp=2.4, rows=18, cols=15, y0=24.0)
    return [r, t]


@asset("warden-shield-body", "Markkit Shield Warden Body", "Shield Warden, body 100 high: lamellar breastplate with gold bands, three-plate pauldrons, bracers, right fist on the sword pommel, "
       "left arm behind the shield, folded sleeves, back cloak.", "warden origin: ground centre of the plinth top; place every module of the warden at the same point")
def shield_body():
    m = Mesh("torso", note="chest and arms")
    m._raw(torso_clay("shield").fire(1.15, 2850, 1), "rock")
    sl = Mesh("armour", note="sleeves, pauldrons, breastplate bands, belt")
    sleeves(sl, "shield", 6.0)
    for s in (-1, 1):
        for k, (x, z, w, tilt) in enumerate(((52, 207, 30, 64), (53, 222, 36, 50), (48, 237, 40, 32))):
            n = Mesh("t")
            q = DK._squarish2(w * 0.9, w * 1.2, w * 0.25)
            sc = lambda k2: [(a * k2, b * k2) for a, b in q]  # noqa: E731,B023
            n.loft([(-1.5, sc(1.0)), (3.0, sc(1.0)), (9.0, sc(0.78)), (13.0, sc(0.42))], "rock", (True, True))
            n.loft([(-1.8, sc(1.04)), (0.4, sc(1.04))], "gold plain", (True, True))
            into(sl, n, Tr(s * x, 0, ZP + z) @ Matrix.Rotation(math.radians(tilt * s), 4, "Y"))
    for k, z in enumerate((172, 188, 204)):                                      # breast lamellae bands
        w = 40 - k * 2
        sl.loft([(ZP + z, ell(w + 1.2, 26.5 - k * 0.4, 28, -2)), (ZP + z + 2.2, ell(w + 3.0, 27.8 - k * 0.4, 28, -2.6)), (ZP + z + 9.0, ell(w + 3.0, 27.8 - k * 0.4, 28, -2.6)),
                 (ZP + z + 11.0, ell(w + 1.2, 26.5 - k * 0.4, 28, -2))], "rock" if k != 1 else "gold plain", (False, False))
    sl.loft([(ZP + 146, ell(33.5, 23.5, 24, -0.8)), (ZP + 148, ell(35.0, 24.5, 24, -0.8)), (ZP + 160, ell(35.0, 24.5, 24, -0.8)), (ZP + 162, ell(33.5, 23.5, 24, -0.8))], "gold plain", (True, True))
    sl.relief(diamond(0, ZP + 154, 7.0, 8.0), -24.5, 3.0, 1.0, "rock")
    sl.relief(diamond(0, ZP + 154, 3.8, 4.6), -27.0, 1.4, 0.6, "gold plain")
    ck = Mesh("cloak", note="back cloak")
    cloak_slab(ck, ZP + 4, ZP + 232, 62, 6.0, 0.13, (52, 24, 8), (38, 14, 8), 22, 28)
    return [m, sl, ck]


def shield_helm(m):
    """Winged crest helm: rounded skull cap with a tall comb, two swept wing fins, brow guard, nasal, tall cheek plates."""
    rim = lambda th: -0.5 + 6.6 * max(0.0, -math.sin(th)) ** 1.6 - 11.0 * max(0.0, math.sin(th)) ** 1.3        # noqa: E731
    prof = lambda t: math.sqrt(max(0.0, 1 - t ** 1.9))                                                         # noqa: E731
    shell(m, "rock", rim, 26.0, prof, 40, 10, (16.6, 19.4), 1.2, curl=3.0)
    n = Mesh("t")
    n.loft([(-19.0, [(-1.7, -16), (1.7, -16), (1.7, 22), (-1.7, 22)]), (-12.0, [(-2.1, -17), (2.1, -17), (2.1, 24), (-2.1, 24)]), (0.0, [(-2.4, -17), (2.4, -17), (2.4, 25), (-2.4, 25)]),
            (16.0, [(-2.2, -14), (2.2, -14), (2.2, 19), (-2.2, 19)]), (31.0, [(-1.4, -7), (1.4, -7), (1.4, 9), (-1.4, 9)])], "rock", (True, True), Tr(0, 0, 0))        # comb in profile: x thin, y long
    into(m, n, Tr(0, 0, 8.0))
    for s in (-1, 1):                                                                                          # wing fins
        w = Mesh("t")
        w.loft([(0, [(-2.0, 0), (2.0, 0), (1.6, 6), (-1.6, 6)]), (10, [(-1.8, -1), (1.8, -1), (1.3, 6), (-1.3, 6)]), (24, [(-1.4, -6), (1.4, -6), (0.9, 5), (-0.9, 5)]),
                (38, [(-0.7, -13), (0.7, -13), (0.4, 1), (-0.4, 1)])], "rock", (True, True))
        w.loft([(1, [(-2.4, 0.2), (2.4, 0.2), (2.0, 4.6), (-2.0, 4.6)]), (6, [(-2.3, 0.0), (2.3, 0.0), (1.9, 4.6), (-1.9, 4.6)])], "gold plain", (True, True))
        into(m, w, Tr(s * 14.5, 0.5, 3.0) @ Matrix.Rotation(math.radians(-68 * s), 4, "Y") @ Matrix.Rotation(math.radians(-30), 4, "X") @ Matrix.Rotation(math.radians(0), 4, "Z"))
        cheek(m, s, z0=-16.0, z1=1.0, th=(-48.0, 24.0), toe=10.0, flare=4.0)
    bm = bmesh.new()
    pts = [(math.radians(205 + 130 * i / 40)) for i in range(41)]
    lo = [bm.verts.new((17.2 * math.cos(th), 1.2 + 20.0 * math.sin(th), rim(th) - 0.2)) for th in pts]
    hi = [bm.verts.new((17.1 * math.cos(th), 1.2 + 19.9 * math.sin(th), rim(th) + 3.8)) for th in pts]
    for i in range(40):
        bm.faces.new((lo[i], lo[i + 1], hi[i + 1], hi[i]))
    g = Mesh("band")
    g.add(bm, "gold plain", closed=False, face=(0, -1, 0))
    into(m, g)
    m.box(-1.6, 1.6, -21.6, -18.8, -7.0, 8.0, "iron plain", 0.5, rot=(6, 0, 0))                                 # nasal
    m.box(-9.5, 9.5, -20.2, -17.0, 6.6, 9.4, "rock", 0.8)                                                      # brow guard


@asset("warden-shield-head", "Markkit Shield Warden Head", "Shield Warden, head 56 high: square-jawed face under a winged crest helm with brow guard, nasal bar and tall cheek plates, short "
       "forked beard.", "warden origin: ground centre of the plinth top; place every module of the warden at the same point", sharp=34.0)
def shield_head():
    f = Mesh("face", note="face and neck")
    f._raw(face_clay("shield").fire(0.52, 2900, 1), "rock")
    hm, bd = Mesh("helm", note="helm"), Mesh("beard", note="moustache and beard")
    shield_helm(hm)
    beard(bd, "shield")
    at = Tr(0, -2.0, ZP + 263.0) @ Matrix.Rotation(math.radians(-3), 4, "X")
    for mm in (f, hm, bd):
        transform(mm, at)
    return [f, hm, bd]


SHIELD_AT = (38.0, -62.0)


@asset("warden-shield-shield", "Markkit Shield Warden Shield And Sword", "The tower shield 196 x 100 on the left arm (resting on the plinth, tilted 6 degrees) with a domed boss, gold rim and a sunken "
       "crest, and the grounded two-hand sword, 180 above the plinth.", "warden origin: ground centre of the plinth top; place every module of the warden at the same point")
def shield_shield():
    m = Mesh("shield", note="shield body and rim")
    g = Mesh("trim", note="boss, rim, crest, sword")
    cx, cy = SHIELD_AT
    # kite shield: broad shoulders, pointed foot, curved in plan
    H, W = 196.0, 100.0
    rows, cols = 26, 15
    F, B = [], []
    for k in range(rows):
        u = k / (rows - 1)
        z = ZP + 2 + H * u
        half = W / 2 * (1.0 if u > 0.55 else (0.30 + 0.70 * (u / 0.55) ** 0.7)) * (1.0 - 0.1 * max(0.0, u - 0.9) / 0.1)
        rf, rb = [], []
        for i in range(cols):
            v = i / (cols - 1) * 2 - 1
            x = v * half
            bulge = -9.0 * (1 - v * v) * (0.6 + 0.4 * u) - 3.0 * (1 - v * v) * math.sin(u * 3.14)
            rf.append((cx + x, cy + bulge - 4.2, z))
            rb.append((cx + x, cy + bulge + 4.8, z))
        F.append(rf)
        B.append(rb)
    slab(m, "rock", F, B)
    tilt = Matrix.Translation((cx, cy, ZP)) @ Matrix.Rotation(math.radians(-6), 4, "X") @ Matrix.Translation((-cx, -cy, -ZP))
    # rim: gold ring following the outline
    outline = []
    for k in range(rows):
        u = k / (rows - 1)
        half = W / 2 * (1.0 if u > 0.55 else (0.30 + 0.70 * (u / 0.55) ** 0.7))
        outline.append((half, ZP + 2 + H * u))
    left = [(-h, z) for h, z in outline]
    right = [(h, z) for h, z in reversed(outline)]
    poly = left + right
    bm = bmesh.new()
    ring_o, ring_i = [], []
    for x, z in poly:
        u = (z - ZP - 2) / H
        v = x / max(1.0, (W / 2 * (1.0 if u > 0.55 else (0.30 + 0.70 * (u / 0.55) ** 0.7))))
        b = -9.0 * (1 - v * v) * (0.6 + 0.4 * u) - 3.0 * (1 - v * v) * math.sin(u * 3.14)
        ring_o.append(bm.verts.new((cx + x, cy + b - 4.6, z)))
        ring_i.append(bm.verts.new((cx + x * 0.93, cy + b - 6.2, z + (-0.0 if z > ZP + H / 2 else 1.5) )))
    n = len(poly)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((ring_o[i], ring_o[j], ring_i[j], ring_i[i]))
    g.add(bm, "gold plain", closed=False, face=(0, -1, 0))
    # boss
    g.loft([(0, ell(15, 15, 16)), (2.0, ell(16.6, 16.6, 16)), (6.0, ell(12.5, 12.5, 16)), (11.0, ell(5.0, 5.0, 16)), (12.5, ell(1.2, 1.2, 16))], "gold plain", (True, True),
           Tr(cx, cy - 14.5, ZP + 128) @ Matrix.Rotation(math.radians(90), 4, "X"))
    # crest: two peaks over a wave, sunk into the face
    pk = lambda x0, z0, w, h: [(x0 - w, z0), (x0, z0 + h), (x0 + w, z0), (x0 + 0.2 * w, z0 + 0.15 * h)]  # noqa: E731
    g.relief([(cx - 31, ZP + 168), (cx - 14, ZP + 190), (cx - 6, ZP + 176), (cx, ZP + 192), (cx + 6, ZP + 176), (cx + 14, ZP + 190), (cx + 31, ZP + 168), (cx, ZP + 160)], cy - 15.5, 2.4, 0.9, "gold plain")
    for k in range(3):
        g.rib([(cx - 28, ZP + 78 - k * 11), (cx - 14, ZP + 88 - k * 11), (cx, ZP + 78 - k * 11), (cx + 14, ZP + 88 - k * 11), (cx + 28, ZP + 78 - k * 11)], 3.4, 1.8, cy - 11.2, "gold plain")
    for s in (-1, 1):                                                                       # rivets
        for k in range(7):
            g.ngon_prism(6, [(0, 3.6), (2.0, 2.2)], "gold plain", (True, True), 0, matrix=Tr(cx + s * 42.0 * (1 - 0.0), cy - 10.4, ZP + 40 + k * 22) @ Matrix.Rotation(math.radians(90), 4, "X"))
    transform(m, tilt)
    transform(g, tilt)
    # sword: grounded point, hilt and pommel under the right fist
    sx, sy = -39.0, -35.0
    sw = Mesh("sword")
    sw.loft([(ZP + 28, [(sx - 7.0, sy - 1.8), (sx + 7.0, sy - 1.8), (sx + 7.0, sy + 1.8), (sx - 7.0, sy + 1.8)]), (ZP + 100, [(sx - 6.4, sy - 1.8), (sx + 6.4, sy - 1.8), (sx + 6.4, sy + 1.8), (sx - 6.4, sy + 1.8)]),
            (ZP + 118, [(sx - 5.8, sy - 1.6), (sx + 5.8, sy - 1.6), (sx + 5.8, sy + 1.6), (sx - 5.8, sy + 1.6)])], "iron plain", (True, True))
    sw.loft([(ZP + 0.0, [(sx - 0.4, sy - 0.4), (sx + 0.4, sy - 0.4), (sx + 0.4, sy + 0.4), (sx - 0.4, sy + 0.4)]), (ZP + 28, [(sx - 7.0, sy - 1.8), (sx + 7.0, sy - 1.8), (sx + 7.0, sy + 1.8), (sx - 7.0, sy + 1.8)])], "iron plain", (True, True))
    sw.box(sx - 28, sx + 28, sy - 4.0, sy + 4.0, ZP + 118, ZP + 124, "gold plain", 1.0)
    sw.box(sx - 31, sx - 22, sy - 3.4, sy + 3.4, ZP + 116, ZP + 126, "gold plain", 1.2)
    sw.box(sx + 22, sx + 31, sy - 3.4, sy + 3.4, ZP + 116, ZP + 126, "gold plain", 1.2)
    sw.ngon_prism(8, [(ZP + 124, 6.0), (ZP + 190, 6.0)], "iron plain", (True, True), 22.5, at=(sx, sy))
    sw.ngon_prism(8, [(ZP + 154, 7.4), (ZP + 156, 8.4), (ZP + 164, 8.4), (ZP + 166, 7.4)], "gold plain", (True, True), 22.5, at=(sx, sy))
    sw.ngon_prism(8, [(ZP + 190, 9.0), (ZP + 193, 12.0), (ZP + 199, 12.0), (ZP + 202, 8.0), (ZP + 203, 0.4)], "gold plain", (True, True), 22.5, at=(sx, sy))
    return [m, g, sw]


# ================================================================== PLINTHS AND CLIFF
def hewn(name, W, D, H, seed, front, amp):
    def shape(u, v):
        return front(u, v), 1.0 - 0.05 * v, 1.0
    return DK.cliff(name, W, D, H, seed, shape, amp, tris=2900)


@asset("plinth-a", "Markkit Plinth A", "Cliff plinth 150 x 120 x 50 for a warden: hewn rock block stepping in at the front, with a ledge of rubble at the foot; top at z = 50, grows out of the cliff behind.",
       "ground, centre of the plinth; the warden stands on the top at z = 50", sharp=24.0, reach=40.0, stream=640.0, solid=False)
def plinth_a():
    f = lambda u, v: -60 + 10 * abs(u) ** 2.5 - 12 * v ** 2 + 4 * math.sin(u * 6 + v * 3)       # noqa: E731
    m = hewn("plinth a", 150, 60, 50, 811, f, (3.2, 1.6, 0.4))
    transform(m, Matrix.Translation((0, 0, 0)))
    n = Mesh("foot", "rock")
    ff = lambda u, v: -78 + 14 * abs(u) ** 1.6 + 6 * v        # noqa: E731
    return [m]


@asset("plinth-b", "Markkit Plinth B", "Cliff plinth 150 x 120 x 50, second hewing (mirror of A in layout): stepped front corners and a split block.",
       "ground, centre of the plinth; the warden stands on the top at z = 50", sharp=24.0, reach=40.0, stream=640.0, solid=False)
def plinth_b():
    f = lambda u, v: -58 + 12 * abs(u + 0.15) ** 2.2 - 10 * v ** 2 + 5 * math.sin(u * 5 + 1.0)   # noqa: E731
    return [hewn("plinth b", 150, 60, 50, 929, f, (3.2, 1.6, 0.4))]


@asset("cliff-niche", "Markkit Cliff Niche", "Cliff wall 300 x 400 behind the wardens: two cheeks and a brow frame an arched niche 130 wide and 330 high into which a warden is carved; the cliff "
       "continues behind and beside it (3 meshes).", "ground, centre of the niche; wall face at y = 0, niche floor flush with the plinth", sharp=24.0, reach=60.0, stream=640.0, solid=False)
def cliff_niche():
    out = []

    def mk(name, W, D, H, seed, shape, amp, at, hole=None):
        m = DK.cliff(name, W, D, H, seed, shape, amp, tris=2900, hole=hole)
        transform(m, Matrix.Translation(at))
        out.append(m)
    # left and right cheeks: tall cliff pieces whose inner side leans over the niche
    for s, seed in ((-1, 1301), (1, 1409)):
        def shape(u, v, s=s):
            fy = -40 + 26 * v ** 1.2 + 10 * abs(u) ** 2 + 18 * (0.5 - 0.5 * u * s) ** 2.5 * v
            return fy, 1.0 - 0.12 * v ** 1.5, 1.0 - 0.1 * v
        mk(f"cheek {s}", 110, 70, 400, seed, shape, (8.0, 3.0, 0.6), (s * 120.0, 0, 0))
    def brow(u, v):
        return -30 + 20 * v + 8 * abs(u) ** 2, 1.0, 1.0
    mk("brow", 140, 60, 80, 1511, brow, (6.0, 2.4, 0.5), (0.0, 0, 330.0))
    return out


# ================================================================== build
PROXIES.update({
    "warden-spear-robe": [("robe", (0, -2, ZP + 85), (120, 90, 170)), ("boots", (0, -38, ZP + 5), (68, 52, 14))],
    "warden-spear-body": [("torso", (0, 0, ZP + 195), (96, 56, 100)), ("right arm", (-60, -8, ZP + 175), (30, 50, 90)), ("left arm", (62, -26, ZP + 185), (30, 70, 60))],
    "warden-spear-head": [("head", (0, -2, ZP + 263), (36, 44, 74))],
    "warden-spear-spear": [("shaft", (-60, -27, ZP + 210), (12, 12, 420))],
    "warden-spear-lantern": [("lantern", (59, -56, ZP + 112), (22, 22, 52))],
    "warden-shield-robe": [("robe", (0, -2, ZP + 85), (116, 88, 170)), ("boots", (0, -42, ZP + 5), (70, 56, 14))],
    "warden-shield-body": [("torso", (0, 0, ZP + 190), (100, 56, 110)), ("right arm", (-48, -20, ZP + 180), (30, 50, 70)), ("left arm", (50, -24, ZP + 190), (30, 50, 70))],
    "warden-shield-head": [("head", (0, -2, ZP + 266), (38, 46, 80))],
    "warden-shield-shield": [("shield", (38, -64, ZP + 100), (100, 24, 200)), ("sword", (-39, -35, ZP + 100), (60, 12, 204))],
    "plinth-a": [("block", (0, -2, 22), (140, 100, 44))],
    "plinth-b": [("block", (0, -2, 22), (140, 100, 44))],
    "cliff-niche": [("left cheek", (-120, 4, 200), (96, 50, 400)), ("right cheek", (120, 4, 200), (96, 50, 400)), ("brow", (0, 14, 370), (130, 40, 70))],
})


def write_catalog(id_, summary, category, tags, notes):
    p = IM.REPO / "assets/catalog/models" / f"{id_}.json"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps({"id": id_, "summary": summary, "category": category, "realms": ["dwarf", "human"], "tags": ["markkit", "kit", "modular", *tags], "ids": [], "notes": notes},
                            indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def build(key):
    a = ASSETS[key]
    props = {"eldoria_world": "ironpeak", "eldoria_solid": False, "eldoria_waive": "min Z,origin off ground centre"}
    L.STREAM_LIMIT_STUDS = a.get("stream", 640.0)
    b = L.Build(f"env-markkit-{key}", a["name"], 12 * 3000, xy_tol=400.0, props=props)
    meshes = a["fn"]()
    k = IM.STUD
    prox = []
    for name, c, s in PROXIES[key]:
        b.col_box(name, [v * k for v in s], [v * k for v in c], "whole model")
        prox.append({"name": f"COL {name}", "fidelity": "Box", "centerStuds": list(c), "sizeStuds": list(s)})
    IM.finish(b, meshes, {
        "generator": "tools/gen/mark_kit.py", "max_triangles": 3000, "description": a["desc"], "pivot": a["pivot"],
        "notes": "Studs, shared warden origin; the cliff pieces use the cliff frame (wall face y = 0). Visual only: use the box proxies for collision.",
        "streaming": f"extent below {int(L.STREAM_LIMIT_STUDS)} studs (checked); colossal by design",
    }, reach=a.get("reach", 30.0), sharp=a.get("sharp", 32.0), tint=tint, collision_spec={
        "rule": "Visual meshes CanCollide = false; use these boxes (a warden is ornamental, the plinth and cliff are the walkable mass).",
        "proxies": prox, "passable": [], "nonCollidable": ["glow meshes", "relief, crest, bands"], "farLod": False})
    write_catalog(f"env-markkit-{key}", a["desc"].split(":")[0] if len(a["desc"]) > 200 else a["desc"], "structure", [key.split("-")[0]], "Placement: docs/MARK-KIT.md. Built only: not imported, uploaded or placed.")


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    keys = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(ASSETS)
    for kk in keys:
        build(kk)
        if "--views" in argv:
            IM.qa_views(f"env-markkit-{kk}")
