"""env-dwarfkit-*: modular dwarf architecture carved into rock (docs/DWARF-KIT.md).

Frame = local frame of the fortress in tools/studio/vr_strongholds.luau: x right, y = d into the mountain (0 = face of the first
tier), z up from the gate floor; Roblox (x, z, -y). The constants below repeat that tool's numbers, so the visible models cover its
collision parts.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/dwarf_kit.py -- [--only gate-portal,...] [--views]
"""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402
from ironpeak_mesh import Mesh, diamond, lancet, rect  # noqa: E402

L = IM.L
Rz = lambda a: Matrix.Rotation(math.radians(a), 4, "Z")  # noqa: E731
Tr = lambda x, y, z: Matrix.Translation((x, y, z))  # noqa: E731

# ---- numbers of the fortress in vr_strongholds.luau (buildFortress, ROOMS)
GATE_W, GATE_H = 24.0, 34.0            # opening box(-12, 12) x (0, 34)
TIERS = ((0.0, 56.0, 110.0, 0.0), (56.0, 100.0, 84.0, 2.0), (100.0, 140.0, 52.0, 4.0))   # z0, z1, half width, face depth
PILASTERS = (20.0, 44.0, 72.0, 106.0)  # 6 wide, d -3..1, 58 high
LEAF = (12.0, 1.6, 33.0)
STATUE_AT = (34.0, -14.0)              # base 20 x 16, about 50 high
BRIDGE_W, BRIDGE_PIER_STEP, PIER_DEPTH, PIER_LOW = 20.0, 19.0, 6.0, -30.0
PARAPET_X, PARAPET_H = 9.4, 3.2
TERRACE = (104.0, 60.0, 24.0)
PILLAR_W, PILLAR_H = 7.0, 80.0         # great hall; gate hall and throne room use 6 x 50
POSTERN = (10.0, 12.0)

ARCH = [(-12, 0), (-12, 24.5), (-6.5, 34), (6.5, 34), (12, 24.5), (12, 0)]

ASSETS = {}


def asset(key, name, desc, pivot, **kw):
    def deco(fn):
        ASSETS[key] = dict(name=name, desc=desc, pivot=pivot, fn=fn, **kw)
        return fn
    return deco


# ------------------------------------------------------------------ shared ornament
def bay(m, x0, x1, z0, z1, path, yf, profile, front="ashlar", reveal="stone mid", back=None, back_mesh=None):
    """Wall field x0..x1, z0..z1 at depth yf with an angular six-point opening `path`; the profile starts at the back."""
    out = profile[-1][0]
    n = [(path[0][0] - out, path[0][1])]
    # outer ring of the opening, mitred the same way as the sweep
    ring = IM.offset_poly([path[0], path[5], path[4], path[3], path[2], path[1]], out)
    ring = [(ring[0][0], z0), ring[5], ring[4], ring[3], ring[2], (ring[1][0], z0)]
    del n
    box = [(x0, z0), (x0, ring[1][1]), (x0, z1), (x1, z1), (x1, ring[4][1]), (x1, z0)]
    bm = bmesh.new()
    a = [bm.verts.new((x, yf, z)) for x, z in box]
    b = [bm.verts.new((x, yf, z)) for x, z in ring]
    for i in range(5):
        bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    m.add(bm, front, closed=False)
    m.sweep(path, profile, reveal, caps=False)
    if back:
        bm = bmesh.new()
        bm.faces.new([bm.verts.new((x, profile[0][1], z)) for x, z in path])
        (back_mesh or m).add(bm, back, closed=False)


def strip(m, x0, x1, pts, surf, ends=True):
    """Horizontal moulding: profile pts [(z, y)] extruded along x."""
    bm = bmesh.new()
    a = [bm.verts.new((x0, y, z)) for z, y in pts]
    b = [bm.verts.new((x1, y, z)) for z, y in pts]
    for i in range(len(pts) - 1):
        bm.faces.new((a[i], b[i], b[i + 1], a[i + 1]))
    if ends and len(pts) > 2:
        bm.faces.new(a)
        bm.faces.new(b)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    m.add(bm, surf, closed=False)


def interlace(m, x0, x1, z0, z1, y, rows, width, height, surf):
    """Two crossing zigzag bands = a chain of diamonds, with a stud in every eye."""
    xm, dz = (x0 + x1) / 2, (z1 - z0) / rows
    a = [(x0 if i % 2 else xm, z0 + dz * i / 1.0) for i in range(rows + 1)]
    left = [(xm if i % 2 == 0 else x0, z0 + dz * i) for i in range(rows + 1)]
    right = [(xm if i % 2 == 0 else x1, z0 + dz * i) for i in range(rows + 1)]
    del a
    m.rib(left, width, height, y, surf, caps=False)
    m.rib(right, width, height * 0.92, y, surf, caps=False)
    for i in range(1, rows, 2):
        m.relief(diamond(xm, z0 + dz * i, (x1 - x0) * 0.13, dz * 0.26), y, height * 0.9, height * 0.4, surf)


def chevrons(m, xm, half, z0, n, step, y, width, height, surf, rise=0.75):
    for i in range(n):
        z = z0 + i * step
        m.rib([(xm - half, z), (xm, z + half * rise), (xm + half, z)], width, height, y, surf, caps=True)


def emblem(m, cx, cz, r, y, stone="stone light", metal="gold plain"):
    """Kit crest (own design): diamond frame, three facetted peaks over a split chevron."""
    m.relief(diamond(cx, cz, r, r), y, 1.0, 0.35, "stone dark")
    m.rib(diamond(cx, cz, r * 0.92, r * 0.92)[::-1], r * 0.16, 0.9, y - 0.9, metal, closed=True)
    for dx, h, w in ((-0.27, 0.40, 0.2), (0.27, 0.30, 0.2), (0.0, 0.62, 0.24)):
        x, z = cx + dx * r, cz - 0.20 * r
        bm = bmesh.new()
        a, b, t, f = (bm.verts.new(p) for p in ((x - w * r, y - 1, z), (x + w * r, y - 1, z), (x, y - 1, z + h * r), (x, y - 1.0 - 0.17 * r, z)))
        for tri in ((a, f, t), (f, b, t), (a, b, f)):
            bm.faces.new(tri)
        m.add(bm, stone, closed=False)
    m.rib([(cx - r * 0.42, cz - 0.30 * r), (cx, cz - 0.62 * r), (cx + r * 0.42, cz - 0.30 * r)], r * 0.12, 0.7, y - 0.95, metal)


# ------------------------------------------------------------------ gate
@asset("gate-portal", "Dwarfkit Gate Portal", "Monumental gate portal: five-step angular arch around a 24 x 34 opening, rune jambs, flanking piers with "
       "knot relief, gable with the three-peak crest. Covers x -24..24 of the first tier.", "gate floor, centre of the opening, on the face of the first tier (d = 0)")
def gate_portal():
    a = Mesh("arch", note="stepped arch, reveals, rune jambs")
    a.sweep(ARCH, [(0, 9), (0, 3.0)], "ashlar dark", caps=False)
    a.sweep(ARCH, [(0, 3.0), (0.8, 2.2), (1.8, 2.2), (1.8, 0.6), (2.5, -0.2), (3.6, -0.2), (3.6, -2.2), (4.0, -2.6)], "stone mid", caps=False)
    a.sweep(ARCH, [(1.05, 2.2), (1.05, 1.9), (1.5, 1.9), (1.5, 2.2)], "gold plain", caps=False)
    a.sweep(ARCH, [(2.8, -0.2), (2.8, -0.5), (3.25, -0.5), (3.25, -0.2)], "gold plain", caps=False)
    a.sweep(ARCH, [(4.0, -2.6), (6.0, -2.6)], "stone dark", caps=False)
    a.sweep(ARCH, [(6.0, -2.6), (6.0, -3.6), (6.5, -4.1), (7.3, -4.1), (7.8, -3.6), (7.8, 0.2)], "stone light", caps=False)
    for s in (-1, 1):
        for i in range(6):          # rune tablets let into the jamb
            z = 5 + i * 3.6
            a.relief(rect(*sorted((s * 16.15, s * 17.85)), z, z + 2.6), -2.6, 0.45, 0.2, "gold plain" if i % 3 == 1 else "stone light")
        a.box(*sorted((s * 11.6, s * 20.3)), -4.9, 3.2, 0, 3.4, "stone light", 0.35, drop=("back", "bottom"))
        a.box(*sorted((s * 11.8, s * 20.0)), -4.5, 2.8, 3.4, 4.3, "gold plain", 0.2, drop=("back", "bottom"))
    # keystone wedge
    bm = bmesh.new()
    q = [bm.verts.new(p) for p in ((-2.6, -5.0, 33.4), (2.6, -5.0, 33.4), (4.2, -5.0, 43.4), (-4.2, -5.0, 43.4),
                                   (-2.6, 0, 33.4), (2.6, 0, 33.4), (4.2, 0, 43.4), (-4.2, 0, 43.4))]
    for f in ((0, 1, 2, 3), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
        bm.faces.new([q[i] for i in f])
    a.add(bm, "stone light", closed=False)
    a.relief([(-1.7, 35), (1.7, 35), (2.6, 41.8), (0, 43), (-2.6, 41.8)], -5.0, 0.6, 0.25, "gold plain")
    a.relief(diamond(0, 38.6, 1.1, 2.0), -5.6, 0.5, 0.45, "stone dark")

    w = Mesh("surround", note="wall field, gable mouldings, crest")
    out = IM.offset_poly([(-12, 0), (12, 0), (12, 24.5), (6.5, 34), (-6.5, 34), (-12, 24.5)], 7.6)
    ring = [(out[0][0], 0), out[5], out[4], out[3], out[2], (out[1][0], 0)]
    bm = bmesh.new()
    box = [(-24, 0), (-24, ring[1][1]), (-24, 57), (24, 57), (24, ring[4][1]), (24, 0)]
    va, vb = [bm.verts.new((x, 0, z)) for x, z in box], [bm.verts.new((x, 0, z)) for x, z in ring]
    for i in range(5):
        bm.faces.new((va[i], va[i + 1], vb[i + 1], vb[i]))
    w.add(bm, "ashlar", closed=False)
    gable = [(-18.6, 38.5), (-9.5, 53.4), (9.5, 53.4), (18.6, 38.5)]
    w.sweep(gable, [(0, 0), (0, -2.2), (0.6, -2.8), (1.7, -2.8), (2.2, -2.3), (2.2, 0)], "stone light", caps=False)
    w.sweep(gable, [(-1.2, 0), (-1.2, -0.9), (-0.55, -0.9), (-0.55, 0)], "gold plain", caps=False)
    emblem(w, 0, 48.2, 5.4, -0.6)
    for s in (-1, 1):
        w.rib([(s * 7.0, 51.6), (s * 10.6, 45.6), (s * 8.0, 41.8)], 1.0, 0.8, 0, "stone light")
        w.rib([(s * 12.4, 46.6), (s * 9.7, 50.9)], 1.0, 0.8, 0, "stone light")

    p = Mesh("piers", note="flanking piers")
    for s in (-1, 1):
        mir = Matrix.Diagonal((s, 1, 1, 1))
        n = Mesh("tmp")
        n.names = p.names
        x0, x1 = 19.4, 25.4
        n.bm.free()
        n.bm, n.tag = bmesh.new(), None
        n.tag = n.bm.faces.layers.int.new("surf")
        c = (x0 + x1) / 2
        # plinth, shaft with a sunk lancet panel, stepped capital
        n.loft([(0, _r(x0 - 0.8, x1 + 0.8, -6.6, 0)), (4.6, _r(x0 - 0.8, x1 + 0.8, -6.6, 0)), (6.4, _r(x0, x1, -4.6, 0))], "stone light", (False, False))
        fld = lancet(x0 + 1.2, x1 - 1.2, 8.0, 45.5, 3.2)
        path = [fld[0], fld[5], fld[4], fld[3], fld[2], fld[1]]
        bay(n, x0, x1, 6.4, 48, [(path[0][0], 8.0)] + path[1:5] + [(path[5][0], 8.0)], -4.6, [(0, -3.5), (0, -4.2), (0.4, -4.6)], "stone mid", "stone dark", "stone dark")
        n.box(x0 + 0.8, x1 - 0.8, -4.62, -3.4, 6.4, 8.05, "stone mid", 0, drop=("back", "bottom"))
        for x in (x0, x1):
            bm = bmesh.new()
            bm.faces.new([bm.verts.new(v) for v in ((x, -4.6, 6.4), (x, 0, 6.4), (x, 0, 48), (x, -4.6, 48))])
            n.add(bm, "stone mid", closed=False, face=(-1 if x == x0 else 1, 0, 0))
        interlace(n, x0 + 1.75, x1 - 1.75, 10.5, 42.5, -3.5, 8, 0.75, 0.6, "gold plain")
        for z, g in ((48, 0.4), (50.2, 1.0), (52.4, 1.6)):
            n.box(x0 - g, x1 + g, -4.6 - g, 0, z, z + 2.0, "stone light" if g != 1.0 else "stone dark", 0.3, drop=("back",))
        n.box(x0 - 1.9, x1 + 1.9, -6.6, 0.5, 54.4, 57.6, "stone light", 0.5, drop=("back",))
        n.relief(diamond(c, 56.0, 1.5, 1.1), -6.6, 0.4, 0.2, "gold plain")
        p.names = n.names
        _merge(p, n, mir)
    return [a, w, p]


def _r(x0, x1, y0, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def _merge(dst, src, matrix):
    """Copy an oriented Mesh into another one (shared surface list), mirrored if the matrix says so."""
    bm = src.bm
    bm.transform(matrix)
    if matrix.determinant() < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    vm = {v: dst.bm.verts.new(v.co) for v in bm.verts}
    for f in bm.faces:
        dst.bm.faces.new([vm[v] for v in f.verts])[dst.tag] = dst.surf(src.names[f[src.tag]])
    bm.free()


@asset("door-leaf", "Dwarfkit Door Leaf", "One gate leaf 12 x 33: forged iron plate with a gold diamond lattice, rune band and ring handle, identical on both faces. "
       "Turn it 180 degrees about the hinge for the right leaf.", "hinge edge at floor level, centre of the thickness; the leaf extends to +x")
def door_leaf():
    d = Mesh("leaf")
    w, t, h = LEAF
    d.box(0.05, w - 0.05, -0.5, 0.5, 0.0, h, "iron", 0.12)
    for s in (1, -1):
        mir = Matrix.Diagonal((1, s, 1, 1))
        n = Mesh("tmp")
        y = -0.5
        n.rib([(0.75, 0.85), (0.75, h - 0.7), (w - 0.75, h - 0.7), (w - 0.75, 0.85)], 1.3, 0.35, y, "stone dark", closed=True)
        n.rib([(1.65, 1.8), (1.65, h - 1.65), (w - 1.65, h - 1.65), (w - 1.65, 1.8)], 0.35, 0.3, y, "gold plain", closed=True)
        for z0, z1 in ((2.4, 13.4), (19.2, 30.6)):
            zm, xm = (z0 + z1) / 2, w / 2
            n.rib([(2.3, zm), (xm, z1), (w - 2.3, zm), (xm, z0)], 0.7, 0.36, y, "gold plain", closed=True)
            n.rib([(xm - 2.1, zm), (xm, zm + 3.0), (xm + 2.1, zm), (xm, zm - 3.0)], 0.45, 0.3, y, "gold plain", closed=True)
            n.relief(diamond(xm, zm, 1.0, 1.5), y, 0.36, 0.3, "stone light")
            for sx in (-1, 1):
                for sz in (-1, 1):
                    n.rib([(xm + sx * 4.1, zm + sz * 5.0), (xm + sx * 4.1, zm + sz * 2.9), (xm + sx * 2.1, zm + sz * 5.0)], 0.4, 0.28, y, "gold plain")
        n.relief(rect(1.9, w - 1.9, 14.2, 18.4), y, 0.32, 0.12, "stone dark")
        for i in range(4):
            n.relief(rect(2.35 + i * 1.86, 3.95 + i * 1.86, 15.0, 17.6), y - 0.32, 0.12, 0.05, "gold plain" if i % 2 else "stone light")
        for z in (4.5, 28.5):         # hinge straps
            n.relief([(0.1, z - 0.7), (3.4, z - 0.45), (4.4, z), (3.4, z + 0.45), (0.1, z + 0.7)], y - 0.36, 0.2, 0.1, "iron plain")
        bm = bmesh.new()               # ring handle
        rg = [[bm.verts.new((w - 2.9 + (1.0 + 0.16 * math.cos(b)) * math.cos(a), y - 0.55 + 0.16 * math.sin(b), 12.6 + (1.0 + 0.16 * math.cos(b)) * math.sin(a)))
               for b in (0, 2.09, 4.19)] for a in [2 * math.pi * i / 10 for i in range(10)]]
        for i in range(10):
            for k in range(3):
                bm.faces.new((rg[i][k], rg[(i + 1) % 10][k], rg[(i + 1) % 10][(k + 1) % 3], rg[i][(k + 1) % 3]))
        n.add(bm, "gold plain", closed=True)
        _merge(d, n, mir)
    return [d]


# ------------------------------------------------------------------ facade fields
@asset("wall-panel", "Dwarfkit Wall Panel", "Relief wall field 22 x 57: three sunk lancets with knot and chevron relief over a battered plinth, rune frieze and cornice. "
       "Fits the 22-stud bay between the pilasters at 44 and 72; scale x 0.82 / 1.27 for the 18 and 28 bays.", "floor level, centre of the bay, on the wall face")
def wall_panel():
    m, o = Mesh("panel", note="lancets, plinth, frieze"), Mesh("relief", note="carved relief")
    strip(m, -11, 11, [(0, -2.4), (3.4, -2.4), (5.0, -0.6), (5.0, 1.9)], "stone light", False)
    wd = 22 / 3
    for i in range(3):
        x0 = -11 + i * wd
        path = [(x0 + 1.3, 5), (x0 + 1.3, 42), (x0 + wd * 0.38, 46.5), (x0 + wd * 0.62, 46.5), (x0 + wd - 1.3, 42), (x0 + wd - 1.3, 5)]
        bay(m, x0, x0 + wd, 5, 49, path, -0.6, [(0, 1.8), (0, 0.6), (0.35, 0.25), (0.35, -0.25), (0.7, -0.6)], "stone mid", "stone light", "ashlar dark")
        xm = x0 + wd / 2
        if i == 1:
            interlace(o, xm - 1.9, xm + 1.9, 8, 40, 1.8, 8, 0.8, 0.8, "stone light")
        else:
            chevrons(o, xm, 1.9, 9, 3, 2.6, 1.8, 0.8, 0.7, "stone light")
            o.relief([(xm - 1.5, 20), (xm, 18), (xm + 1.5, 20), (xm + 1.5, 33), (xm, 36.5), (xm - 1.5, 33)], 1.8, 0.9, 0.4, "stone mid")
            o.relief(diamond(xm, 27, 0.9, 3.2), 0.9, 0.4, 0.3, "stone dark")
    strip(m, -11, 11, [(49, -0.6), (49, -1.2), (49.6, -1.6), (50.2, -1.6), (50.2, -0.9)], "stone light", False)
    strip(m, -11, 11, [(50.2, -0.9), (53.8, -0.9)], "stone dark", False)
    for i in range(7):
        x = -9.45 + i * 3.15
        o.relief(rect(x - 1.1, x + 1.1, 50.8, 53.2), -0.9, 0.4, 0.2, "gold plain" if i % 3 == 0 else "stone light")
    strip(m, -11, 11, [(53.8, -0.9), (53.8, -2.0), (55.4, -3.0), (57, -3.0), (57, 1.6)], "stone light", False)
    return [m, o]


@asset("niche", "Dwarfkit Statue Niche", "Deep angular niche 22 x 57 with a three-sided back and rib vault, made to stand behind the colossal warrior.",
       "floor level, centre of the bay, on the wall face")
def niche():
    m, o = Mesh("niche"), Mesh("ribs")
    path = [(-8.2, 0), (-8.2, 40), (-3.6, 49), (3.6, 49), (8.2, 40), (8.2, 0)]
    bay(m, -11, 11, 0, 57, path, -0.6, [(0, 2.4), (0, 1.2), (0.6, 0.6), (1.2, 0.6), (1.2, -0.1), (1.7, -0.6)], "ashlar", "stone light")
    # shell: sides and three-sided back
    inner = [(-4.6, 0), (-4.6, 38), (-2.0, 45), (2.0, 45), (4.6, 38), (4.6, 0)]
    bm = bmesh.new()
    a, b = [bm.verts.new((x, 2.4, z)) for x, z in path], [bm.verts.new((x, 7.4, z)) for x, z in inner]
    for i in range(5):
        bm.faces.new((a[i], b[i], b[i + 1], a[i + 1]))
    bm.faces.new(b[::-1])
    m.add(bm, "ashlar dark", closed=False)
    o.sweep(path, [(1.9, -0.6), (1.9, -1.1), (2.4, -1.1), (2.4, -0.6)], "gold plain", caps=False)
    for x in (-3.4, 0, 3.4):
        o.rib([(x, 2), (x, 36 if x else 41)], 0.9, 0.7, 7.4, "stone mid")
    for k in range(4):
        o.rib([(-4.4, 30 - k * 7), (0, 33.4 - k * 7), (4.4, 30 - k * 7)], 0.8, 0.6, 7.4, "stone light")
    emblem(o, 0, 53.4, 3.1, -0.6)
    strip(m, -11, 11, [(0, -2.0), (2.6, -2.0), (3.6, -0.6), (3.6, 7.5)], "stone light", False)
    strip(o, -11, 11, [(56, -0.6), (56, -2.2), (57, -2.8), (58, -2.8), (58, 1.6)], "stone light", False)
    return [m, o]


@asset("buttress", "Dwarfkit Buttress", "Facade buttress 6 wide, 61 high: splayed foot, two set-offs, chevron and diamond relief, corbelled cap. Covers one pilaster of the tool "
       "(x 20, 44, 72, 106).", "floor level, centre of the pilaster, on the wall face")
def buttress():
    m = Mesh("buttress")
    q = lambda x, y: _r(-x, x, y, 1.0)  # noqa: E731
    m.loft([(0, q(4.2, -7.6)), (2.6, q(4.2, -7.6)), (3.4, q(3.8, -7.0)), (8.6, q(3.3, -4.0))], "stone light", (False, False))
    m.loft([(8.6, q(3.0, -3.8)), (27, q(3.0, -3.8)), (30.5, q(2.8, -3.0)), (50, q(2.8, -3.0))], "ashlar", (False, False))
    m.loft([(26.2, q(3.5, -4.4)), (27.6, q(3.5, -4.4)), (30.9, q(2.95, -3.1))], "stone light", (False, False))
    m.rib([(-2.1, 10.5), (-2.1, 24.5), (0, 26.0), (2.1, 24.5), (2.1, 10.5), (0, 9.4)], 0.6, 0.5, -3.8, "stone light", closed=True)
    for z in (13.4, 17.6, 21.8):
        m.relief(diamond(0, z, 1.15, 1.8), -3.8, 0.7, 0.55, "stone mid" if z != 17.6 else "gold plain")
    chevrons(m, 0, 2.2, 32.5, 6, 2.6, -3.0, 0.75, 0.55, "stone light", 0.8)
    for z, g in ((50, 0.4), (52, 1.0), (54, 1.6)):
        m.box(-2.9 - g, 2.9 + g, -3.1 - g * 1.2, 1.0, z, z + 1.8, "stone light" if g != 1.0 else "stone mid", 0.25, drop=("back",))
    m.box(-4.8, 4.8, -5.6, 1.0, 55.8, 58.4, "stone light", 0.4, drop=("back",))
    m.loft([(58.4, q(4.2, -5.0)), (59.4, q(4.2, -5.0)), (62.0, q(1.6, -2.2))], "stone mid", (False, True))
    m.relief(diamond(0, 57.1, 1.6, 0.9), -5.6, 0.35, 0.15, "gold plain")
    return [m]


@asset("battlement-ledge", "Dwarfkit Battlement Ledge", "Battlement ledge 24 long: corbel table, string course, parapet with angular merlons and slits, narrow walk behind. "
       "Repeat along the tier edges.", "underside of the corbels, centre of the length, on the wall face")
def battlement():
    m = Mesh("ledge")
    for i in range(6):
        x = -10 + i * 4
        m.loft([(0, _r(x - 0.5, x + 0.5, -0.5, 0.2)), (1.6, _r(x - 0.8, x + 0.8, -1.7, 0.2)), (1.7, _r(x - 0.8, x + 0.8, -2.4, 0.2)),
                (3.2, _r(x - 0.8, x + 0.8, -3.1, 0.2))], "stone light", (True, False))
    strip(m, -12, 12, [(3.2, 0.2), (3.2, -3.4), (4.0, -4.0), (4.8, -4.0), (5.2, -3.5)], "stone light", False)
    strip(m, -12, 12, [(5.2, -3.5), (7.6, -3.5), (7.9, -3.8), (8.4, -3.8), (8.4, -1.6), (5.4, -1.6), (5.4, 4.0)], "stone mid", False)
    for i in range(3):
        x = -8 + i * 8
        for s in (-1, 1):
            a, b = sorted((x + s * 0.4, x + s * 2.7))
            m.box(a, b, -3.7, -1.7, 8.4, 11.4, "stone mid", 0, drop=("bottom",))
        m.loft([(11.4, _r(x - 3.0, x + 3.0, -4.0, -1.4)), (12.0, _r(x - 3.0, x + 3.0, -4.0, -1.4)), (13.4, _r(x - 1.4, x + 1.4, -3.0, -2.4))],
               "stone light", (True, True))
        m.relief(diamond(x, 6.5, 0.9, 0.9), -3.5, 0.35, 0.2, "gold plain")
        for s in (-1, 1):
            m.relief(rect(*sorted((x + s * 1.6, x + s * 3.4)), 5.8, 7.2), -3.5, 0.25, 0.12, "stone light")
    return [m]


def _windows(m, g, o, x0, x1, z0, z1, yf, slit=0.75):
    """One bay with a tall arrow slit in a stepped lancet."""
    xm, half = (x0 + x1) / 2, (x1 - x0) / 2
    w = half - 1.5
    path = [(xm - w, z0 + 2), (xm - w, z1 - 6.5), (xm - w * 0.4, z1 - 2.6), (xm + w * 0.4, z1 - 2.6), (xm + w, z1 - 6.5), (xm + w, z0 + 2)]
    bay(m, x0, x1, z0 + 2, z1, path, yf, [(0, yf + 2.4), (0, yf + 1.2), (0.5, yf + 0.7), (0.5, yf + 0.3), (0.9, yf)], "ashlar", "stone light", "ashlar dark")
    s0, s1 = z0 + 7, z1 - 9
    sp = [(xm - slit, s0), (xm - slit, s1), (xm - slit * 0.35, s1 + 2), (xm + slit * 0.35, s1 + 2), (xm + slit, s1), (xm + slit, s0)]
    y = yf + 2.4
    bm = bmesh.new()
    bm.faces.new([bm.verts.new((x, y - 0.12, z)) for x, z in sp])
    g.add(bm, "glow", closed=False)
    o.sweep(sp, [(0, y), (0, y - 1.0), (0.45, y - 1.3), (0.9, y - 1.3), (0.9, y)], "stone light", caps=False)
    o.relief([(xm - 1.9, s0), (xm - 1.4, s0 - 1.6), (xm + 1.4, s0 - 1.6), (xm + 1.9, s0)], y, 1.7, 0.4, "stone light")
    for z in np.linspace(s0 + 4, s1 - 3, 3):
        o.box(xm - slit, xm + slit, y - 0.55, y - 0.2, z - 0.18, z + 0.18, "iron plain")
    return y


@asset("window-tier", "Dwarfkit Window Tier", "Upper facade tier 24 x 44: two stepped lancets with barred, glowing arrow slits between pier strips, diamond lights and a rune string course. "
       "Seven cover the second tier (168), the third uses four at x scale 1.083.", "bottom of the tier, centre of the width, on the wall face")
def window_tier():
    m, o, g = Mesh("tier"), Mesh("tracery"), Mesh("windows", "glow")
    strip(m, -12, 12, [(0, -1.6), (1.2, -1.6), (2.0, -0.4), (2.0, 2.5)], "stone light", False)
    for x0 in (-12, 0):
        y = _windows(m, g, o, x0, x0 + 12, 0, 33, 0.0)
        xm = x0 + 6
        chevrons(o, xm, 3.6, 3.4, 1, 1, y, 0.8, 0.7, "stone mid", 0.4)
        # diamond light in the frieze
        bm = bmesh.new()
        bm.faces.new([bm.verts.new((x, -0.35, z)) for x, z in diamond(xm, 38.4, 1.5, 1.9)])
        g.add(bm, "glow", closed=False)
        o.sweep(diamond(xm, 38.4, 1.5, 1.9)[::-1], [(0, -0.3), (0, -1.0), (0.6, -1.3), (1.0, -1.0), (1.0, -0.2)], "stone light", closed=True)
        for s in (-1, 1):
            o.rib([(xm + s * 5.2, 41.2), (xm + s * 3.0, 38.4), (xm + s * 5.2, 35.6)], 0.7, 0.6, -0.2, "gold plain")
    strip(m, -12, 12, [(33, 0), (33, -0.9), (33.8, -1.5), (34.6, -1.5), (34.6, -0.2), (42.2, -0.2), (42.2, -1.2), (43.0, -2.0), (44, -2.0), (44, 1.0)], "stone light", False)
    for x in (-12, 0, 12):            # pier strips; halves meet the neighbour
        a, b = max(-12, x - 1.15), min(12, x + 1.15)
        o.box(a, b, -1.7, 0.1, 2.0, 33.0, "stone mid", 0, drop=("back", "bottom", "top"))
        o.box(a, b, -2.3, 0.1, 30.2, 33.4, "stone light", 0, drop=("back",))
    for z in (9, 17, 25):
        o.relief(diamond(0, z, 0.8, 2.2), -1.7, 0.5, 0.35, "stone light" if z != 17 else "gold plain")
    return [m, o, g]


@asset("turret", "Dwarfkit Engaged Turret", "Half-octagonal turret 20 wide, 72 high, with slits, corbelled fighting top and faceted roof; breaks the flat tier line.",
       "bottom centre on the wall face")
def turret():
    m, o, g = Mesh("shaft"), Mesh("head"), Mesh("windows", "glow")

    def half(r, k=0.414):
        return [(-r, 0.5), (-r, -r * k), (-r * k, -r), (r * k, -r), (r, -r * k), (r, 0.5)]
    m.loft([(0, half(9.6)), (3, half(9.6)), (5, half(8.4)), (26, half(8.4)), (28.5, half(7.7)), (47, half(7.7))], "ashlar", (False, False))
    m.loft([(24.6, half(8.9)), (26.2, half(8.9)), (28.8, half(7.8))], "stone light", (False, False))
    for a in (-45, 0, 45):
        rot = Rz(a)
        r1, r2 = 8.4 * (1 if a == 0 else 1.0), 7.7
        for z0, z1, r in ((8, 20, r1), (32, 43, r2)):
            path = [(-1.0, z0), (-1.0, z1), (-0.4, z1 + 1.8), (0.4, z1 + 1.8), (1.0, z1), (1.0, z0)]
            o.sweep(path, [(0, -r + 0.05), (0, -r - 0.5), (0.5, -r - 0.8), (1.0, -r - 0.8), (1.0, -r + 0.1)], "stone light", caps=False, matrix=rot)
            bm = bmesh.new()
            bm.faces.new([bm.verts.new((x, -r - 0.06, z)) for x, z in path])
            g.add(bm, "glow", rot, closed=False)
    o.loft([(47, half(7.7)), (49, half(8.6)), (49.1, half(9.2)), (51.4, half(10.2)), (53.4, half(10.2)), (57.0, half(9.8))], "stone light", (False, False))
    o.loft([(57.0, half(9.8)), (57.0, half(8.0)), (55.0, half(8.0))], "stone mid", (False, True))
    for a in (-90, -45, 0, 45, 90):
        n = Mesh("t")
        n.loft([(57, _r(-2.0, 2.0, -10.0, -8.2)), (60.4, _r(-2.0, 2.0, -10.0, -8.2)), (62.0, _r(-0.9, 0.9, -9.4, -8.8))], "stone light", (False, True))
        n.relief(diamond(0, 55.2, 1.3, 1.3), -9.95, 0.5, 0.25, "gold plain")
        if abs(a) == 90:
            bmesh.ops.delete(n.bm, geom=[f for f in n.bm.faces if f.calc_center_median().x * (1 if a > 0 else -1) > 3], context="FACES")
        _merge(o, n, Rz(a))
    o.loft([(55.0, half(6.6)), (62.0, half(6.6)), (62.4, half(7.6)), (63.4, half(7.6)), (72, [(-1.2, 0.5), (-1.2, -0.5), (-0.5, -1.2), (0.5, -1.2), (1.2, -0.5), (1.2, 0.5)])],
           "stone mid", (False, True))
    return [m, o, g]


@asset("crown-gable", "Dwarfkit Crown Gable", "Central crown of the facade, 52 x 48: stepped gable over a great diamond window with the kit's knot tracery and three tall lights.",
       "bottom centre on the wall face")
def crown_gable():
    m, o, g = Mesh("gable"), Mesh("tracery"), Mesh("windows", "glow")
    outline = [(-26, 0), (26, 0), (26, 29), (19, 29), (19, 34), (9.5, 41), (0, 48), (-9.5, 41), (-19, 34), (-19, 29), (-26, 29)]
    m.relief(outline, 6.0, 6.0, 0.0, "ashlar")
    path = [(26, 0), (26, 29), (19, 29), (19, 34), (0, 48), (-19, 34), (-19, 29), (-26, 29), (-26, 0)]
    m.sweep(path[1:-1], [(0.0, 0), (0.0, -1.4), (-0.5, -1.9), (-1.7, -1.9), (-2.1, -1.4), (-2.1, 0)], "stone light", caps=True)
    m.sweep(path[1:-1], [(-2.6, 0), (-2.6, -0.6), (-3.2, -0.6), (-3.2, 0)], "gold plain", caps=False)
    # great diamond window
    cz, r = 25.0, 8.4
    d = diamond(0, cz, r, r * 1.15)
    bm = bmesh.new()
    bm.faces.new([bm.verts.new((x, -0.3, z)) for x, z in d])
    g.add(bm, "glow", closed=False)
    o.sweep(d[::-1], [(0, -0.2), (0, -1.6), (0.8, -2.3), (1.8, -2.3), (2.3, -1.7), (2.3, 0)], "stone light", closed=True)
    for k in (-0.5, 0, 0.5):
        o.rib([(k * r - r * (1 - abs(k)) / 2 * 1.0, cz - (1 - abs(k)) * r * 0.575 * 1), (k * r + r * (1 - abs(k)) / 2, cz + (1 - abs(k)) * r * 0.575)], 0.75, 0.9, -0.3, "stone mid", caps=False)
        o.rib([(k * r + r * (1 - abs(k)) / 2, cz - (1 - abs(k)) * r * 0.575), (k * r - r * (1 - abs(k)) / 2, cz + (1 - abs(k)) * r * 0.575)], 0.75, 0.8, -0.3, "stone mid", caps=False)
    emblem(o, 0, 40.6, 3.0, -0.3)
    for x in (-20.5, 20.5):
        sp = [(x - 1.4, 3), (x - 1.4, 20), (x - 0.5, 23), (x + 0.5, 23), (x + 1.4, 20), (x + 1.4, 3)]
        bm = bmesh.new()
        bm.faces.new([bm.verts.new((a, -0.2, z)) for a, z in sp])
        g.add(bm, "glow", closed=False)
        o.sweep(sp, [(0, -0.1), (0, -1.0), (0.6, -1.5), (1.2, -1.5), (1.2, 0)], "stone light", caps=False)
    for x in (-15.5, -10.5, 10.5, 15.5):
        o.rib([(x, 1.5), (x, 13)], 1.4, 1.1, 0, "stone mid")
        o.relief(diamond(x, 7, 0.9, 2.0), -1.1, 0.5, 0.35, "gold plain")
    strip(o, -9, 9, [(1, 0), (1, -1.6), (2.4, -2.4), (3.6, -2.4), (4.4, -1.6), (12.6, -1.0), (12.6, 0)], "stone mid")
    for i in range(4):
        x = -6.3 + 4.2 * i
        o.relief(rect(x - 1.5, x + 1.5, 6.2, 11.0), -1.35, 0.55, 0.25, "stone light" if i % 2 else "gold plain")
    m.loft([(28.9, _r(-25.6, -20.0, -1.8, 5.8)), (33, _r(-25.6, -20.0, -1.8, 5.8)), (37, _r(-23.4, -22.2, 0.8, 3.0))], "stone light", (False, True))
    m.loft([(28.9, _r(20.0, 25.6, -1.8, 5.8)), (33, _r(20.0, 25.6, -1.8, 5.8)), (37, _r(22.2, 23.4, 0.8, 3.0))], "stone light", (False, True))
    return [m, o, g]


# ------------------------------------------------------------------ hall pillar
def _oct(w):
    k = w / 2 * 0.4142
    h = w / 2
    return [(h, -k), (h, k), (k, h), (-k, h), (-h, k), (-h, -k), (-k, -h), (k, -h)]


def _squarish(w, c):
    h = w / 2
    return [(h, -h + c), (h, h - c), (h - c, h), (-h + c, h), (-h, h - c), (-h, -h + c), (-h + c, -h), (h - c, -h)]


FOUR = [Rz(a) for a in (0, 90, 180, 270)]


@asset("pillar-base", "Dwarfkit Pillar Base", "Hall pillar base 10 high: square chamfered plinth 11.4 wide stepping to the octagonal shaft, crest on every side.", "floor, pillar axis")
def pillar_base():
    m = Mesh("base")
    s = _squarish
    m.loft([(0, s(11.4, 1.6)), (2.4, s(11.4, 1.6)), (3.0, s(10.8, 1.6)), (3.0, s(10.0, 1.7)), (6.4, s(9.6, 1.8)), (7.0, s(10.2, 1.9)), (7.8, s(10.2, 1.9)),
            (8.6, s(8.9, 2.2)), (10, s(8.2, 2.3))], "stone mid", (False, True))
    for r in FOUR:
        m.relief(rect(-4.0, 4.0, 0.5, 2.0), -5.7, 0.3, 0.15, "stone light", matrix=r)
        for x in (-2.7, 0, 2.7):
            m.relief(diamond(x, 4.7, 1.0, 1.25), -4.85, 0.45, 0.3, "gold plain" if x == 0 else "stone light", matrix=r)
    m.loft([(8.0, s(9.7, 2.0)), (8.0, s(10.0, 2.0)), (8.5, s(9.6, 2.1)), (8.5, s(9.0, 2.1))], "gold plain", (False, False))
    return [m]


@asset("pillar-shaft", "Dwarfkit Pillar Shaft", "Hall pillar shaft 28 high, chamfered square 8 wide, a sunk knot panel on every face between carved bands; stack two for the 80-stud hall.",
       "bottom, pillar axis")
def pillar_shaft():
    m, o = Mesh("shaft"), Mesh("relief")
    for r in FOUR:
        path = [(-1.9, 3), (-1.9, 22.6), (-0.8, 24.6), (0.8, 24.6), (1.9, 22.6), (1.9, 3)]
        n = Mesh("t")
        bay(n, -2.4, 2.4, 3, 26, path, -4.0, [(0, -3.2), (0, -3.7), (0.3, -4.0)], "stone mid", "stone dark", "stone dark")
        bm = bmesh.new()                # chamfer faces of the square shaft
        bm.faces.new([bm.verts.new(v) for v in ((2.4, -4.0, 0), (4.0, -2.4, 0), (4.0, -2.4, 28), (2.4, -4.0, 28))])
        n.add(bm, "ashlar", closed=False, face=(1, -1, 0))
        bm = bmesh.new()                # sill of the sunk panel
        bm.faces.new([bm.verts.new(v) for v in ((-2.4, -4.0, 3), (2.4, -4.0, 3), (2.4, -3.1, 3), (-2.4, -3.1, 3))])
        n.add(bm, "stone mid", closed=False, face=(0, 0, 1))
        for z0, z1 in ((0, 3), (26, 28)):
            bm = bmesh.new()
            bm.faces.new([bm.verts.new(v) for v in ((-2.4, -4.0, z0), (2.4, -4.0, z0), (2.4, -4.0, z1), (-2.4, -4.0, z1))])
            n.add(bm, "stone mid", closed=False)
        _merge(m, n, r)
        n = Mesh("t")
        interlace(n, -1.35, 1.35, 4.4, 22.0, -3.2, 6, 0.55, 0.6, "gold plain")
        _merge(o, n, r)
    for z, h, g in ((0.4, 1.7, "stone light"), (26.2, 1.5, "stone light")):
        s = _squarish
        m.loft([(z, s(8.0, 1.6)), (z + 0.3, s(8.9, 1.9)), (z + h - 0.3, s(8.9, 1.9)), (z + h, s(8.0, 1.6))], g, (False, False))
    return [m, o]


@asset("pillar-capital", "Dwarfkit Pillar Capital", "Hall pillar capital 14 high: gold necking, three corbel steps with angular leaves, square abacus 12 wide.", "bottom, pillar axis")
def pillar_capital():
    m = Mesh("capital")
    s = _squarish
    m.loft([(0, s(8.0, 1.6)), (1.0, s(8.0, 1.6))], "stone mid", (False, False))
    m.loft([(1.0, s(8.0, 1.6)), (1.3, s(8.8, 1.8)), (2.3, s(8.8, 1.8)), (2.6, s(8.0, 1.7))], "gold plain", (False, False))
    m.loft([(2.6, s(8.0, 1.7)), (5.6, s(8.4, 1.6)), (8.2, s(10.4, 1.7)), (8.2, s(11.0, 1.7)), (9.4, s(11.0, 1.7)), (10.2, s(11.8, 1.6)), (10.2, s(12.4, 1.2)),
            (13.4, s(12.4, 1.2)), (14, s(11.9, 1.2))], "stone mid", (False, True))
    for r in FOUR:
        for x in (-2.5, 0, 2.5):        # angular leaves leaning out with the bell
            bm = bmesh.new()
            w, y0, y1 = 1.15, -4.05, -5.75
            v = [bm.verts.new(p) for p in ((x - w, y0, 3.0), (x + w, y0, 3.0), (x + w, -4.35, 6.2), (x, y1, 9.0), (x - w, -4.35, 6.2), (x, -4.9, 3.2), (x, -5.3, 6.2))]
            for f in ((0, 5, 6, 4), (5, 1, 2, 6), (4, 6, 3), (6, 2, 3)):
                bm.faces.new([v[i] for i in f])
            m.add(bm, "stone light", r, closed=False)
        m.relief(rect(-4.4, 4.4, 10.9, 12.7), -6.2, 0.3, 0.15, "stone dark", matrix=r)
        for x in (-3.0, 0, 3.0):
            m.relief(diamond(x, 11.8, 0.95, 0.75), -6.5, 0.3, 0.15, "gold plain", matrix=r)
    return [m]


# ------------------------------------------------------------------ outdoor pieces
@asset("bridge-segment", "Dwarfkit Bridge Segment", "Bridge bay 20 wide, 19 long (pier centre to pier centre): paved deck, angular arch, battered half piers down to -30, panelled parapets 3.2 high. "
       "Scale y 0.842 for the 16-stud end bays.", "deck level, centre of the bay", embed=30.0)
def bridge_segment():
    m, p = Mesh("arch", note="deck, arch, piers"), Mesh("parapet")
    h = 9.5
    arch = [(-6.3, -30), (-6.3, -14), (-2.6, -6.2), (2.6, -6.2), (6.3, -14), (6.3, -30)]
    for s in (1, -1):
        r = Rz(90 * s)
        n = Mesh("t")
        bay(n, -h, h, -30, -1.6, arch, -9.2, [(0, -8.2), (0, -9.0), (0.9, -9.7), (1.7, -9.7), (1.7, -9.2)], "ashlar", "stone light")
        n.loft([(-30, _r(-h, -h + 3.6, -11.6, -9.0)), (-22, _r(-h, -h + 3.4, -11.0, -9.0)), (-5.5, _r(-h, -h + 2.6, -10.2, -9.0)), (-3.4, _r(-h, -h + 2.6, -9.2, -9.0))], "stone mid", (False, False))
        n.loft([(-30, _r(h - 3.6, h, -11.6, -9.0)), (-22, _r(h - 3.4, h, -11.0, -9.0)), (-5.5, _r(h - 2.6, h, -10.2, -9.0)), (-3.4, _r(h - 2.6, h, -9.2, -9.0))], "stone mid", (False, False))
        strip(n, -h, h, [(-2.6, -9.2), (-2.6, -9.9), (-1.8, -10.6), (-0.2, -10.6), (0.35, -10.1), (0.35, -8.7)], "stone light", False)
        _merge(m, n, r)
        n = Mesh("t")
        # parapet: outside at 10.0, inside at 8.8
        strip(n, -h, h, [(0.3, -9.9), (2.6, -9.9), (2.6, -10.3), (3.0, -10.4), (3.4, -10.1), (3.4, -8.7), (3.0, -8.4), (2.6, -8.5), (2.6, -8.85), (0, -8.85)], "stone mid", False)
        for x in (-6.2, 0, 6.2):
            n.relief(rect(x - 2.3, x + 2.3, 0.75, 2.3), -9.9, 0.3, 0.14, "stone light")
            n.relief(diamond(x, 1.52, 1.2, 0.6), -10.2, 0.25, 0.1, "gold plain")
            n.relief(rect(x - 2.3, x + 2.3, 0.6, 2.2), 8.85, 0.25, 0.12, "stone light", matrix=Rz(180))
        for x in (-h + 0.9, h - 0.9):
            n.loft([(0, _r(x - 0.9, x + 0.9, -10.7, -8.1)), (4.0, _r(x - 0.9, x + 0.9, -10.7, -8.1)), (4.9, _r(x - 0.4, x + 0.4, -9.8, -9.0))], "stone light", (False, True))
        _merge(p, n, r)
    # soffit between the two rings, deck
    m.sweep(arch, [(0, -8.2), (0, 8.2)], "ashlar dark", caps=False, face=(0, 0, -1), matrix=Rz(90))
    bm = bmesh.new()
    bm.faces.new([bm.verts.new(v) for v in ((-8.9, -h, 0), (8.9, -h, 0), (8.9, h, 0), (-8.9, h, 0))])
    m.add(bm, "flagstone", closed=False, face=(0, 0, 1))
    for s in (-1, 1):                   # solid pier ends, seen where the bridge starts
        bm = bmesh.new()
        bm.faces.new([bm.verts.new(v) for v in ((-9.0, s * (h - 0.02), -30), (9.0, s * (h - 0.02), -30), (9.0, s * (h - 0.02), -0.05), (-9.0, s * (h - 0.02), -0.05))])
        m.add(bm, "ashlar dark", closed=False, face=(0, s, 0))
    for s in (-1, 1):
        bm = bmesh.new()
        bm.faces.new([bm.verts.new(v) for v in ((s * 7.4, -h, 0.06), (s * 8.9, -h, 0.06), (s * 8.9, h, 0.06), (s * 7.4, h, 0.06))])
        m.add(bm, "stone dark", closed=False, face=(0, 0, 1))
    return [m, p]


@asset("brazier", "Dwarfkit Brazier", "Fire bowl 5 wide on an octagonal stone foot with iron claws and layered flames.", "floor, centre")
def brazier():
    m, g = Mesh("bowl"), Mesh("flames", "glow")
    m.ngon_prism(8, [(0, 4.4), (0.6, 4.4), (0.9, 3.8), (1.0, 2.6), (2.3, 2.0), (2.7, 2.6), (3.0, 2.6)], "stone mid", (False, True), 22.5)
    m.ngon_prism(8, [(1.5, 2.6), (1.7, 2.9), (2.0, 2.7), (2.2, 2.3)], "gold plain", (False, False), 22.5)
    m.ngon_prism(8, [(2.9, 2.4), (3.4, 3.9), (4.2, 4.8), (4.5, 5.2), (4.9, 5.2), (4.9, 4.5), (4.3, 3.8)], "iron plain", (False, True), 22.5)
    for i in range(8):
        r = Rz(45 * i)
        if i % 2 == 0:
            m.loft([(3.2, _r(-0.25, 0.25, -2.1, -1.6)), (4.4, _r(-0.35, 0.35, -2.95, -2.3)), (5.4, _r(-0.3, 0.3, -3.0, -2.6)), (6.1, _r(-0.08, 0.08, -2.6, -2.45))], "iron plain", (True, True), r)
        else:
            m.relief(diamond(0, 4.0, 0.42, 0.42), -2.36, 0.3, 0.12, "gold plain", matrix=r)
    rng = random.Random(7)
    for i in range(7):
        a, d = i * 2.4, 0.0 if i == 0 else 1.15
        x, y, h, w = d * math.cos(a), d * math.sin(a), (3.6 if i == 0 else rng.uniform(1.6, 2.7)), (1.0 if i == 0 else 0.72)
        tw = [rng.uniform(-0.25, 0.25) for _ in range(4)]
        secs = []
        for k, (t, s) in enumerate(((0, 0.55), (0.3, 1.0), (0.65, 0.55))):
            secs.append((4.3 + h * t, [(x + tw[0] * k + w * s * math.cos(b), y + tw[1] * k + w * s * math.sin(b)) for b in (0, 1.257, 2.513, 3.77, 5.027)]))
        secs.append((4.3 + h, [(x + tw[0] * 3 + tw[2] + 0.03 * math.cos(b), y + tw[1] * 3 + tw[3] + 0.03 * math.sin(b)) for b in (0, 1.257, 2.513, 3.77, 5.027)]))
        g.loft(secs, "glow", (True, True))
    return [m, g]


@asset("lamp-post", "Dwarfkit Lamp Post", "Bridge post 2.8 square, 7 high, with an iron-framed lantern on top (10.6 in all).", "deck level, centre")
def lamp_post():
    m, g = Mesh("post"), Mesh("lantern", "glow")
    s = _squarish
    m.loft([(0, s(3.2, 0.4)), (1.0, s(3.2, 0.4)), (1.4, s(2.5, 0.4)), (5.4, s(2.3, 0.4)), (5.8, s(3.0, 0.4)), (6.6, s(3.0, 0.4)), (7.0, s(2.2, 0.4))], "stone mid", (False, True))
    for r in FOUR:
        m.relief([(-0.6, 2), (0.6, 2), (0.6, 4.2), (0, 4.9), (-0.6, 4.2)], -1.18, 0.22, 0.12, "stone light", matrix=r)
        m.relief(diamond(0, 6.2, 0.7, 0.3), -1.5, 0.16, 0.08, "gold plain", matrix=r)
        m.box(-0.95, -0.72, -0.95, -0.72, 7.0, 9.4, "iron plain", 0, drop=("bottom", "top"))
        m.box(-0.95, 0.95, -0.95, -0.8, 8.1, 8.28, "iron plain") if r is FOUR[0] else None
    for sx, sy in ((1, -1), (1, 1), (-1, 1)):
        m.box(*sorted((sx * 0.72, sx * 0.95)), *sorted((sy * 0.72, sy * 0.95)), 7.0, 9.4, "iron plain", 0, drop=("bottom", "top"))
    m.box(-0.95, 0.95, 0.8, 0.95, 8.1, 8.28, "iron plain")
    m.loft([(9.4, s(2.4, 0.3)), (9.7, s(2.4, 0.3)), (10.5, s(0.5, 0.1)), (10.9, s(0.12, 0.03))], "iron plain", (True, True))
    g.loft([(7.05, s(1.1, 0.25)), (8.2, s(1.35, 0.3)), (9.35, s(0.9, 0.2))], "glow", (True, True))
    return [m, g]


@asset("terrace-wall", "Dwarfkit Terrace Wall", "Retaining wall bay 26 wide, 24 high, under the forecourt edge: battered ashlar, blind angular arches and coping. Four cover the 104-stud terrace.",
       "terrace level, centre of the width, on the terrace edge", embed=24.0)
def terrace_wall():
    m = Mesh("wall")
    for x0 in (-13, 0):
        path = [(x0 + 2.4, -24), (x0 + 2.4, -9), (x0 + 5, -4.6), (x0 + 8, -4.6), (x0 + 10.6, -9), (x0 + 10.6, -24)]
        bay(m, x0, x0 + 13, -24, -2, path, -0.8, [(0, 1.6), (0, 0), (0.8, -0.8)], "ashlar", "stone light", "ashlar dark")
    for x in (-13, 0, 13):
        a, b = max(-13, x - 1.5), min(13, x + 1.5)
        m.loft([(-24, _r(a, b, -4.4, 0)), (-20, _r(a, b, -4.0, 0)), (-6, _r(a, b, -2.0, 0)), (-3.4, _r(a, b, -1.0, 0))], "stone mid", (False, False))
        if a > -13 and b < 13:
            m.relief(diamond(0, -4.6 + 1.2, 0.9, 0.9), -1.3, 0.5, 0.2, "gold plain")
    strip(m, -13, 13, [(-2.8, -0.8), (-2.8, -1.5), (-1.9, -2.2), (-0.3, -2.2), (0.12, -1.8), (0.12, 1.8)], "stone light", False)
    return [m]


@asset("terrace-corner", "Dwarfkit Terrace Corner", "Corner pier 6 x 6, 29 high, that closes two terrace walls: battered shaft, coping and a pointed cap.",
       "terrace level, corner of the terrace edges", embed=24.0)
def terrace_corner():
    m = Mesh("corner")
    s = _squarish
    m.loft([(-24, s(9.4, 1.2)), (-20, s(8.6, 1.2)), (-6, s(5.8, 0.9)), (-2.8, s(5.4, 0.9)), (-2.6, s(6.4, 1.0)), (-1.9, s(7.2, 1.1)), (-0.3, s(7.2, 1.1)), (0.2, s(6.4, 1.0)),
            (0.2, s(4.4, 0.7)), (3.6, s(4.2, 0.7)), (3.8, s(5.0, 0.8)), (4.6, s(5.0, 0.8)), (6.4, s(1.0, 0.2))], "stone light", (False, True))
    for r in FOUR:
        m.relief(diamond(0, 1.95, 1.2, 1.2), -2.12, 0.3, 0.15, "gold plain", matrix=r)
        m.relief([(-1.3, -17), (1.3, -17), (1.3, -8.4), (0, -6.6), (-1.3, -8.4)], -3.1, 0.8, 0.3, "stone mid", matrix=r)
    return [m]


@asset("parapet", "Dwarfkit Parapet", "Free-standing parapet 10.35 long, 3.4 high with posts; closes the forecourt edge (four per side of the bridge mouth).", "floor, centre")
def parapet():
    m = Mesh("parapet")
    h = 10.35 / 2
    strip(m, -h, h, [(0, -0.6), (2.6, -0.6), (2.6, -0.95), (3.0, -1.0), (3.4, -0.7), (3.4, 0.7), (3.0, 1.0), (2.6, 0.95), (2.6, 0.6), (0, 0.6)], "stone mid", False)
    for r in (Matrix.Identity(4), Rz(180)):
        for x in (-2.0, 2.0):
            m.relief(rect(x - 1.6, x + 1.6, 0.6, 2.2), -0.6, 0.28, 0.14, "stone light", matrix=r)
            m.relief(diamond(x, 1.4, 0.9, 0.55), -0.88, 0.22, 0.1, "gold plain", matrix=r)
    for x in (-h + 0.7, h - 0.7):
        m.loft([(0, _r(x - 0.7, x + 0.7, -1.1, 1.1)), (3.9, _r(x - 0.7, x + 0.7, -1.1, 1.1)), (4.7, _r(x - 0.25, x + 0.25, -0.4, 0.4))], "stone light", (False, True))
    return [m]


@asset("floor-slab", "Dwarfkit Floor Slab", "Forecourt paving 26 x 20: flagstones in a dressed border with an inlaid diamond. Twelve cover the terrace.", "centre, walking surface at z = 0", embed=0.5)
def floor_slab():
    m = Mesh("floor")
    m.box(-13, 13, -10, 10, -0.4, 0.0, "stone mid", 0, drop=("bottom",))

    def flat(poly, z, surf):
        bm = bmesh.new()
        bm.faces.new([bm.verts.new((x, y, z)) for x, y in poly])
        m.add(bm, surf, closed=False, face=(0, 0, 1))
    flat(rect(-12, 12, -9, 9), 0.05, "flagstone")
    flat(diamond(0, 0, 7.6, 7.6), 0.08, "stone dark")
    flat(diamond(0, 0, 6.8, 6.8), 0.11, "flagstone")
    flat(diamond(0, 0, 2.4, 2.4), 0.14, "stone light")
    return [m]


@asset("stairs", "Dwarfkit Stairs", "Stair flight 20 wide including cheeks: eight steps of 2 x 1 studs between stepped cheeks; repeat 16 out and 8 down.", "top edge, floor level, centre; descends towards -y", embed=14.0)
def stairs():
    m = Mesh("stairs")
    prof = [(0.0, 0.0)]
    for i in range(8):
        prof += [(-1.0 * (i + 1), -2.0 * i), (-1.0 * (i + 1), -2.0 * (i + 1))]
    strip(m, -9, 9, prof, "stone mid", False)
    for s in (-1, 1):
        for i in range(4):
            a, b = sorted((s * 8.7, s * 10.2))
            m.box(a, b, -4.0 * (i + 1), -4.0 * i, -2.0 * i - 6, -2.0 * i + 0.9, "stone light", 0.15, drop=("bottom", "back"))
            m.relief(diamond(-4.0 * i - 2.0, -2.0 * i - 1.2, 1.0, 1.0), -10.2, 0.3, 0.15, "stone mid", matrix=Rz(90 * s) if s > 0 else Rz(-90) @ Matrix.Diagonal((-1, 1, 1, 1)))
    return [m]


# ------------------------------------------------------------------ rock
def facets(P, seed, size):
    """Angular blocks: nearest seed point with its own offset and tilt. P (n, 3) -> displacement in -1..1."""
    rng = np.random.RandomState(seed)
    lo, hi = P.min(0) - size, P.max(0) + size
    n = max(8, int(np.prod(np.maximum(hi - lo, size) / size) * 0.9))
    n = min(n, 1500)
    S = lo + rng.rand(n, 3) * (hi - lo)
    off, tilt = rng.uniform(-0.55, 0.55, n), rng.uniform(-1, 1, (n, 3)) * 1.5 / size
    out = np.empty(len(P))
    metric = np.array([1.0, 1.0, 0.42])       # taller than wide
    for i in range(0, len(P), 2000):
        q = P[i:i + 2000]
        d = (((q[:, None, :] - S[None]) * metric) ** 2).sum(2)
        k = d.argmin(1)
        out[i:i + 2000] = off[k] + ((q - S[k]) * tilt[k]).sum(1)
    return np.clip(out, -1.4, 1.4)


def cliff(name, W, D, H, seed, shape, amp=(9.0, 3.4, 0.7), tris=2900, hole=None, open_back=True):
    """Craggy rock body. shape(u, v) -> (front y, scale of width) with u in -1..1 along x and v in 0..1 up; back stays at y = D."""
    nu, nv, nd = max(12, int(W / 1.7)), max(12, int(H / 1.7)), max(8, int(D / 1.8))
    verts, faces, idx = [], [], {}

    def vid(key, p):
        if key not in idx:
            idx[key] = len(verts)
            verts.append(p)
        return idx[key]

    def surf(i, j, k):
        """i along x (0..nu), j up (0..nv), k from front to back (0..nd) on the shell."""
        u, v, w = i / nu * 2 - 1, j / nv, k / nd
        fy, sx, sz = shape(u, v)
        # rounded in plan and at the top
        x = u * W / 2 * sx
        y = fy + (D - fy) * w
        z = v * H * sz
        return (x, y, z)

    def quad(a, b, c, d):
        faces.append((a, b, c, d))
    for i in range(nu):
        for j in range(nv):
            quad(*[vid((a, b, 0), surf(a, b, 0)) for a, b in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))])
    for j in range(nv):
        for k in range(nd):
            quad(*[vid((0, b, c), surf(0, b, c)) for b, c in ((j, k + 1), (j, k), (j + 1, k), (j + 1, k + 1))])
            quad(*[vid((nu, b, c), surf(nu, b, c)) for b, c in ((j, k), (j, k + 1), (j + 1, k + 1), (j + 1, k))])
    for i in range(nu):
        for k in range(nd):
            quad(*[vid((a, nv, c), surf(a, nv, c)) for a, c in ((i, k), (i + 1, k), (i + 1, k + 1), (i, k + 1))])
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    P = np.array(verts)
    N = np.array([v.normal[:] for v in me.vertices])
    N[:, 2] *= 0.45                              # push sideways: ledges, not domes
    d = amp[0] * facets(P, seed, 30.0) + amp[1] * facets(P + 0.12 * amp[0], seed + 1, 12.0) + amp[2] * facets(P, seed + 2, 5.0)
    # vertical fissures and bedding ledges
    fis = np.array([IM.vnoise(p[0] / 9.0, p[1] / 9.0, p[2] / 60.0, seed + 5) for p in P])
    d -= 4.5 * np.clip(0.16 - np.abs(fis), 0, 1) / 0.16 * (amp[0] / 7.0)
    bed = P[:, 2] + 0.22 * P[:, 0] + 5.0 * np.array([IM.vnoise(p[0] / 24.0, p[1] / 24.0, 0.5, seed + 6) for p in P])
    d += 1.5 * (((bed / 13.0) % 1.0) - 0.5) * (amp[0] / 7.0)
    fade = np.clip((D - P[:, 1]) / 8.0, 0.0, 1.0)      # calm at the hidden back edge
    P = P + N * (d * fade)[:, None]
    P[:, 2] = np.maximum(P[:, 2], 0.0)
    P[P[:, 2] < 1.2, 2] = np.minimum(P[P[:, 2] < 1.2, 2], 0.0)
    if hole:
        P = hole(P)
    for v, p in zip(me.vertices, P):
        v.co = p
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    mod = o.modifiers.new("d", "DECIMATE")
    me.calc_loop_triangles()
    mod.ratio = tris / len(me.loop_triangles)
    low = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(me)
    bm = bmesh.new()
    bm.from_mesh(low)
    bpy.data.meshes.remove(low)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    clean(bm)
    m = Mesh(name, "rock")
    # the shell is authored outward; keep that orientation
    m._raw(bm, "rock")
    return m


def clean(bm):
    for v in bm.verts:
        v.co.z = max(v.co.z, 0.0)
    bmesh.ops.dissolve_degenerate(bm, dist=0.02, edges=bm.edges)
    for _ in range(5):
        bad = {min(e.link_faces, key=lambda f: f.calc_area()) for e in bm.edges if len(e.link_faces) > 2}
        bad |= {f for f in bm.faces if f.calc_area() < 1e-3}
        if not bad:
            break
        bmesh.ops.delete(bm, geom=list(bad), context="FACES")
    isl = sorted(L.C._islands(bm), key=len)
    if len(isl) > 1:
        bmesh.ops.delete(bm, geom=[f for i in isl[:-1] for f in i], context="FACES")
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if not e.link_faces], context="EDGES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()


ROCK = dict(sharp=24.0, reach=26.0, stream=192.0, solid=False)


@asset("rock-flank-a", "Dwarfkit Rock Flank A", "Cliff buttress 78 x 128, leaning back in ledges, that frames the facade and swallows its edge.", "ground, centre of the width, y = 0 on the wall face", **ROCK)
def rock_flank_a():
    def shape(u, v):
        fy = -34 + 30 * v ** 1.3 + 16 * abs(u) ** 2.2 - 6 * math.sin(v * 7 + u * 2)
        return fy, 1.0 - 0.34 * v ** 1.6, 1.0 - 0.30 * max(0, u) ** 1.4 - 0.1 * abs(min(0, u)) ** 2
    return [cliff("rock a", 78, 26, 128, 101, shape), ]


@asset("rock-flank-b", "Dwarfkit Rock Flank B", "Second cliff buttress 66 x 104 with a split head, for the other side or to double the range.", "ground, centre of the width, y = 0 on the wall face", **ROCK)
def rock_flank_b():
    def shape(u, v):
        fy = -28 + 22 * v ** 1.1 + 14 * abs(u + 0.2) ** 2 + 7 * math.exp(-((u - 0.25) / 0.14) ** 2) * v
        return fy, 1.0 - 0.28 * v ** 1.4, 1.0 - 0.26 * max(0, -u) ** 1.2 - 0.16 * math.exp(-((u - 0.25) / 0.18) ** 2)
    return [cliff("rock b", 66, 26, 104, 211, shape)]


@asset("rock-shoulder", "Dwarfkit Rock Shoulder", "Broken rock shoulder 62 x 76 for the steps between the facade tiers.", "bottom, centre of the width, y = 0 on the wall face", **ROCK)
def rock_shoulder():
    def shape(u, v):
        fy = -13 + 22 * v ** 1.2 + 9 * abs(u) ** 2.5 + 26 * max(0.0, 1 - v * 4.5) ** 1.6
        return fy, 1.0 - 0.25 * v, 1.0 - 0.42 * (0.5 - 0.5 * u) ** 1.3
    return [cliff("rock shoulder", 62, 34, 76, 307, shape, (7.5, 3.0, 0.6))]


@asset("rock-brow", "Dwarfkit Rock Brow", "Wide overhanging rock brow 150 x 58 that closes the facade at the top.", "bottom, centre of the width, y = 0 on the wall face", **ROCK)
def rock_brow():
    def shape(u, v):
        fy = -9 + 34 * v ** 1.5 + 12 * abs(u) ** 2 - 5 * math.sin(u * 5.5) + 24 * max(0.0, 1 - v * 4.0) ** 1.6
        ridge = 0.72 + 0.28 * math.sin(u * 2.4 + 0.9) - 0.42 * abs(u) ** 2.4
        return fy, 1.0 - 0.2 * v, ridge
    return [cliff("rock brow", 150, 52, 58, 409, shape, (9.0, 3.4, 0.7))]


@asset("rock-postern", "Dwarfkit Rock Postern", "Cliff piece 46 x 62 with a cave mouth in front of the 10 x 12 side door; the passage stays clear.", "floor, centre of the side door, y = 0 on the wall face",
       passable=[("side door", (10.0, 14.0, 12.0), (0.0, -7.0, 6.0))], **ROCK)
def rock_postern():
    def shape(u, v):
        return -13 + 10 * v ** 1.2 + 7 * abs(u) ** 2, 1.0 - 0.22 * v ** 2, 1.0 - 0.2 * max(0, -u) - 0.1 * u * u

    def hole(P):
        """Pull the front back to the wall inside the mouth, with an irregular angular rim."""
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        r = np.maximum(np.abs(x) / 6.4, (z - 1.0) / 13.2) + 0.25 * np.clip(np.abs(x) / 6.4 + (z - 6) / 13.2 - 1.05, 0, 1)
        k = np.clip((1.25 - r) / 0.25, 0, 1)
        P[:, 1] = y * (1 - k) + np.maximum(y, 1.2) * k
        # keep the walls of the mouth out of the passage
        near = (k > 0) & (k < 1) & (z < 13)
        P[near, 0] = np.where(np.abs(x[near]) < 6.3, np.sign(x[near] + 1e-6) * 6.3, x[near])
        return P
    m = cliff("rock postern", 46, 14, 62, 503, shape, (5.5, 2.6, 0.5), hole=hole)
    n = Mesh("frame")
    path = [(-5.2, 0), (-5.2, 10.2), (-3.2, 12.4), (3.2, 12.4), (5.2, 10.2), (5.2, 0)]
    n.sweep(path, [(0, 2.5), (0, -0.4), (0.4, -0.8), (1.5, -0.8), (1.5, 2.0)], "stone mid", caps=False)
    n.sweep(path, [(0.7, -0.8), (0.7, -1.0), (1.1, -1.0), (1.1, -0.8)], "gold plain", caps=False)
    n.relief(diamond(0, 14.0, 1.0, 1.0), -0.6, 0.5, 0.25, "gold plain")
    return [m, n]


@asset("rock-talus", "Dwarfkit Rock Talus", "Fallen blocks and scree tongue 44 x 26, 15 high, for the foot of the cliffs and the terrace corners.", "ground, centre", **dict(ROCK, reach=12.0))
def rock_talus():
    m = Mesh("talus", "rock")
    rng = random.Random(77)
    spots = [(-12, 3, 11, 15), (4, 5, 13, 13), (15, 2, 9, 9), (-2, -5, 8, 7), (-17, -5, 6, 5), (11, -7, 6, 4.5), (-8, -10, 5, 3.5), (3, -11, 3.6, 2.6), (19, -8, 4, 3), (-20, 4, 7, 7), (17, 8, 7, 8)]
    for i, (x, y, w, h) in enumerate(spots):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
        P = np.array([v.co[:] for v in bm.verts])
        # cut by random planes: angular blocks
        for _ in range(9):
            n = np.array([rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.5, 1)])
            n /= np.linalg.norm(n)
            t = rng.uniform(0.55, 0.8)
            over = np.clip(P @ n - t, 0, None)
            P -= over[:, None] * n
        P *= np.array([w * 0.72, w * 0.62, h * 0.95])
        P += 0.35 * facets(P, 900 + i, 4.0)[:, None] * P / (np.linalg.norm(P, axis=1)[:, None] + 1e-6)
        a = rng.uniform(0, 6.28)
        for v, p in zip(bm.verts, P):
            v.co = (x + p[0] * math.cos(a) - p[1] * math.sin(a), y + p[0] * math.sin(a) + p[1] * math.cos(a), p[2] + h * 0.18)
        bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces], plane_co=(0, 0, 0), plane_no=(0, 0, 1), clear_inner=True)
        me = bpy.data.meshes.new("t")
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new("t", me)
        bpy.context.scene.collection.objects.link(o)
        o.modifiers.new("d", "DECIMATE").ratio = 0.30 if w > 6 else 0.16
        low = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        bpy.data.objects.remove(o)
        b2 = bmesh.new()
        b2.from_mesh(low)
        bmesh.ops.triangulate(b2, faces=b2.faces)
        clean(b2)
        m._raw(b2, "rock")
    return [m]


# ------------------------------------------------------------------ statue
class Clay:
    """Overlapping primitives that are fused by a voxel remesh, relaxed and simplified to a triangle budget."""

    def __init__(self):
        self.bm = bmesh.new()

    def _in(self, bm, mtx=None):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if mtx is not None:
            bmesh.ops.transform(bm, matrix=mtx, verts=bm.verts)
        me = bpy.data.meshes.new("c")
        bm.to_mesh(me)
        bm.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)

    def ball(self, c, r, rot=(0, 0, 0)):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
        self._in(bm, L.C.xform(c, rot) @ Matrix.Diagonal((*r, 1)))
        return self

    def block(self, c, size, rot=(0, 0, 0), ch=0.4):
        bm = L.C.bm_box(size)
        if ch:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(ch, 0.4 * min(size)), offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        self._in(bm, L.C.xform(c, rot))
        return self

    def tube(self, pts, radii, flat=1.0, sides=10):
        """Tapered tube through pts with a rounded start and end; flat < 1 squeezes it front to back."""
        P = [Vector(p) for p in pts]
        fine, rad = [], []
        n = len(P)
        for i in range(n - 1):
            p0, p1, p2, p3 = P[max(0, i - 1)], P[i], P[i + 1], P[min(n - 1, i + 2)]
            for k in range(5):
                t = k / 5
                fine.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
                rad.append(radii[i] + (radii[i + 1] - radii[i]) * t)
        fine.append(P[-1])
        rad.append(radii[-1])
        bm = L.C.bm_tube(fine, rad, sides)
        if flat != 1.0:
            for v in bm.verts:
                c = min(fine, key=lambda q: (q - v.co).length_squared)
                v.co.y = c.y + (v.co.y - c.y) * flat
        self._in(bm)
        return self

    def loft(self, secs):
        self._in(L.C.bm_loft(secs))
        return self

    def mirror(self):
        """Copy everything so far to -x."""
        me = bpy.data.meshes.new("c")
        b = self.bm.copy()
        bmesh.ops.transform(b, matrix=Matrix.Diagonal((-1, 1, 1, 1)), verts=b.verts)
        bmesh.ops.reverse_faces(b, faces=b.faces)
        b.to_mesh(me)
        b.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)
        return self

    def fire(self, voxel, tris, relax=2):
        me = bpy.data.meshes.new("clay")
        self.bm.to_mesh(me)
        self.bm.free()
        o = bpy.data.objects.new("clay", me)
        bpy.context.scene.collection.objects.link(o)
        r = o.modifiers.new("r", "REMESH")
        r.mode, r.voxel_size = "VOXEL", voxel
        s = o.modifiers.new("s", "SMOOTH")
        s.factor, s.iterations = 0.5, relax
        dg = bpy.context.evaluated_depsgraph_get()
        hi = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
        hi.calc_loop_triangles()
        n = len(hi.loop_triangles)
        o.modifiers.clear()
        o.data = hi
        d = o.modifiers.new("d", "DECIMATE")
        d.ratio = min(1.0, tris / n)
        low = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        bpy.data.objects.remove(o)
        bm = bmesh.new()
        bm.from_mesh(low)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bmesh.ops.dissolve_degenerate(bm, dist=0.01, edges=bm.edges)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        print("clay", n, "->", len(bm.faces))
        return bm


def smooth_path(pts, radii, k=4):
    P, n, fine, rad = [Vector(p) for p in pts], len(pts), [], []
    for i in range(n - 1):
        p0, p1, p2, p3 = P[max(0, i - 1)], P[i], P[i + 1], P[min(n - 1, i + 2)]
        for j in range(k):
            t = j / k
            fine.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
            rad.append(radii[i] + (radii[i + 1] - radii[i]) * t)
    return fine + [P[-1]], rad + [radii[-1]]


def lock(m, pts, radii, surf, sides=5, k=3):
    """One carved lock of hair: a tapered angular strand."""
    fine, rad = smooth_path(pts, radii, k)
    bm = L.C.bm_tube(fine, rad, sides)
    m.add(bm, surf, closed=True)


def sleeve(m, a, b, ra, rb, surf, sides=8, t0=0.0, t1=1.0, lip=0.0, trim=None):
    """Octagonal armour sleeve from a to b (t0..t1 of the way) with optional raised trims at both ends."""
    a, b = Vector(a), Vector(b)
    q = (b - a).to_track_quat("Z", "Y").to_matrix().to_4x4()
    ln, mt = (b - a).length, Matrix.Translation(a) @ q
    r = lambda t: ra + (rb - ra) * t  # noqa: E731
    m.ngon_prism(sides, [(ln * t0, 2 * r(t0)), (ln * t1, 2 * r(t1))], surf, (True, True), 22.5, matrix=mt)
    if trim:
        for t, d in ((t0, 1), (t1, -1)):
            z = ln * t
            w = 2 * (r(t) + 0.28)
            m.ngon_prism(sides, [(z - 0.1, w), (z + d * 0.75, w)] if d > 0 else [(z - 0.75, w), (z + 0.1, w)], trim, (True, True), 22.5, matrix=mt)


def dwarf_head(m, hair, relief=False):
    """Helmeted head around the origin (skull centre): heavy brow, broad nose, moustache, ringed forked beard. relief: no back, longer beard."""
    c = Clay()
    c.ball((0, 0, 0), (4.5, 4.7, 5.2)).ball((0, -1.5, -3.4), (4.2, 3.6, 3.2))
    for s in (-1, 1):
        c.block((s * 2.05, -4.55, 2.0), (3.9, 1.9, 1.35), (10, s * 15, s * -8), 0.35)            # frowning brow
        c.ball((s * 1.95, -4.05, 0.62), (0.95, 0.75, 0.55))                                       # eye
        c.block((s * 1.95, -4.72, 0.95), (2.1, 0.5, 0.32), (0, s * 12, 0), 0.1)                   # lid
        c.ball((s * 3.0, -3.75, -0.95), (1.55, 1.35, 1.2)).ball((s * 1.15, -5.95, -0.95), (0.95, 1.05, 0.8))
    c.tube([(0, -4.5, 2.2), (0, -5.7, 1.0), (0, -6.5, -0.2), (0, -6.6, -1.0)], [0.8, 0.95, 1.3, 1.25])
    c.ball((0, -4.9, -3.4), (1.5, 0.9, 0.55))
    m._raw(c.fire(0.15, 1700, 1), "stone light")
    # moustache: three locks a side
    for s in (-1, 1):
        lock(hair, [(s * 0.35, -6.2, -1.9), (s * 2.6, -6.9, -2.5), (s * 4.9, -6.1, -4.6), (s * 5.7, -6.0, -7.6)], [0.75, 1.25, 1.0, 0.12], "stone light", 6)
        lock(hair, [(s * 0.6, -6.3, -2.6), (s * 2.5, -6.8, -3.7), (s * 4.0, -6.3, -5.8), (s * 4.3, -6.4, -8.2)], [0.6, 1.0, 0.8, 0.1], "stone light", 5)
    # beard: back row fans out from the jaw, front row lies on top, both run into two forks
    for row, (n, w0, w1, y, z0, z1, r) in enumerate(((9, 4.4, 4.9, -3.4, -2.6, -11.4, 1.15), (6, 2.6, 3.0, -5.0, -3.8, -12.2, 1.1))):
        for i in range(n):
            t = i / (n - 1) * 2 - 1
            f = 1 if t > 0.01 else -1 if t < -0.01 else 0
            if f == 0:
                lock(hair, [(0, y - 0.3, z0), (0, y - 2.2, z0 - 2.6), (0, y - 2.6, z0 - 5.2)], [r, r * 0.9, 0.1], "stone light", 5)
                continue
            lock(hair, [(t * w0, y, z0 - 0.3), (t * w1 * 1.08, y - 1.7, z0 - 3.4), (t * w1 * 0.62 + f * 0.75, y - 2.3 + 0.6 * row, z0 - 6.4), (f * 2.3 + t * 0.6, -6.4, z1)],
                 [r, r * 1.05, r * 0.85, r * 0.45], "stone light", 5)
    for s in (-1, 1):
        n = Mesh("t")
        n.ngon_prism(8, [(-0.9, 2.5), (-0.6, 3.0), (0.6, 3.0), (0.9, 2.5)], "gold plain", start=22.5)
        n.loft([(-3.6, _ell(0.12, 0.12, 6)), (-2.6, _ell(0.85, 0.8, 6)), (-0.8, _ell(1.05, 1.0, 6))], "stone light", (True, True))
        _merge(hair, n, Tr(s * 2.4, -6.4, -12.0))
        # braid in front of the ear, beads of alternating width
        n = Mesh("t")
        for k in range(5):
            n.ngon_prism(6, [(-1.7 * k - 1.7, 1.3), (-1.7 * k - 0.85, 2.2), (-1.7 * k, 1.3)], "stone light", start=30)
        n.ngon_prism(8, [(-9.5, 1.5), (-9.2, 1.9), (-8.6, 1.9), (-8.4, 1.5)], "gold plain")
        _merge(hair, n, Tr(s * 5.4, -3.9, -2.2) @ Matrix.Rotation(math.radians(10), 4, "X"))
    # helmet
    n = Mesh("t")
    n.loft([(2.6, _ell(5.1, 5.35, 12)), (4.6, _ell(5.1, 5.35, 12)), (7.0, _ell(4.5, 4.8, 12)), (9.0, _ell(2.9, 3.2, 12)), (10.0, _ell(1.0, 1.2, 12))], "stone mid", (True, True))
    n.loft([(2.7, _ell(5.45, 5.7, 12)), (3.0, _ell(5.65, 5.9, 12)), (4.3, _ell(5.65, 5.9, 12)), (4.6, _ell(5.35, 5.6, 12))], "gold plain", (True, True))
    _merge(m, n, Matrix.Identity(4))
    for k in range(-2, 3):
        m.relief(diamond(k * 1.75, 3.65, 0.55, 0.5), -5.88 + 0.28 * k * k, 0.3, 0.12, "stone light")
    m.relief([(-0.5, 0.9), (0.5, 0.9), (0.95, 3.4), (0, 5.6), (-0.95, 3.4)], -5.5, 1.0, 0.25, "gold plain")            # nasal
    for s in (-1, 1):                                                                                                      # cheek guard
        n = Mesh("t")
        n.relief([(-1.9, -2.6), (0.4, -4.4), (2.2, -2.2), (2.2, 2.9), (-2.2, 2.9)], -4.55, 0.55, 0.25, "stone mid")
        n.rib([(-1.5, 2.4), (-1.3, -2.2), (0.4, -3.6), (1.6, -1.9), (1.6, 2.4)], 0.35, 0.2, -5.1, "gold plain")
        _merge(m, n, Rz(76 * s) @ (Matrix.Diagonal((-1, 1, 1, 1)) if s > 0 else Matrix.Identity(4)))
    if not relief:                                                                                                         # neck guard
        for a in (124, 180, 236):
            n = Mesh("t")
            for k in range(3):
                n.relief([(-3.1, -4.6 + 2.6 * k), (3.1, -4.6 + 2.6 * k), (2.9, -1.4 + 2.6 * k), (-2.9, -1.4 + 2.6 * k)], -4.5 - 0.3 * (2 - k) + 0.3, 0.8, 0.2, "stone mid" if k != 1 else "stone light")
            _merge(m, n, Rz(a))
    # stepped ridge from brow to nape
    for y0, y1, z0, z1 in ((-5.0, -3.4, 4.4, 8.4), (-3.6, -1.4, 6.6, 10.4), (-1.6, 1.6, 8.4, 11.6), (1.4, 3.4, 6.6, 10.2), (3.2, 4.9, 4.4, 8.0)):
        if not (relief and y0 > 0):
            m.box(-0.55, 0.55, y0, y1, z0, z1, "gold plain", 0.22, drop=("bottom",))


@asset("statue-warrior", "Dwarfkit Colossal Warrior", "Colossal dwarf warrior, 53 high on a 20 x 20 plinth: stepped-ridge helmet, forked ringed beard, plated shoulders and bracers, lamellar skirt "
       "and cloak, both hands on a grounded war hammer.", "ground, centre of the plinth", sharp=34.0, reach=7.0, solid=False)
def statue():
    # legs: boots, greaves, knees ---------------------------------------------------------------------------------
    m1 = Mesh("legs", note="boots, greaves, lamellar skirt, belt")
    for s in (-1, 1):
        n = Mesh("t")
        n.loft([(8, _squarish2(5.0, 9.4, 1.0)), (9.4, _squarish2(5.0, 9.4, 1.0)), (11.0, _squarish2(4.4, 7.4, 1.0)), (12.4, _squarish2(4.4, 5.0, 1.1))], "stone mid", (False, True))
        n.box(-2.7, 2.7, -5.0, -2.6, 8.0, 10.0, "stone light", 0.5, drop=("bottom",))                                     # toe cap
        for i in range(3):
            n.relief([(-1.9, 10.0 + i * 0.9), (1.9, 10.0 + i * 0.9), (1.4, 11.2 + i * 0.9), (-1.4, 11.2 + i * 0.9)], -3.4 + i * 0.75, 0.5, 0.2, "stone light" if i % 2 else "stone mid")
        _merge(m1, n, Tr(s * 5.0, -0.4, 0) @ Rz(9 * s))
        sleeve(m1, (s * 5.0, 0.3, 11.6), (s * 4.7, 0.6, 18.5), 2.7, 3.4, "stone mid", trim="gold plain")
        m1.relief([(s * 5.0 - 1.3, 13.0), (s * 5.0 + 1.3, 13.0), (s * 5.0 + 1.7, 16.2), (s * 5.0, 17.8), (s * 5.0 - 1.7, 16.2)], -2.6, 0.9, 0.5, "stone light")
    m1.loft([(15, [(p[0], p[1] + 0.8) for p in _ell(7.4, 5.2, 12)]), (24.4, [(p[0], p[1] + 0.8) for p in _ell(7.2, 5.1, 12)])], "stone dark", (True, True))
    for row, (z, rx, ry) in enumerate(((13.2, 9.4, 7.0), (16.6, 8.8, 6.5), (20.0, 8.2, 6.0))):                          # lamellae
        cnt = 14
        for i in range(cnt):
            a = 2 * math.pi * (i + 0.5 * (row % 2)) / cnt
            t = Vector((-rx * math.sin(a), ry * math.cos(a))).normalized()
            n = Mesh("t")
            w = 2 * math.pi * math.sqrt((rx * rx + ry * ry) / 2) / cnt * 0.5
            n.relief([(-w * 0.94, 1.3), (0, 0), (w * 0.94, 1.3), (w * 0.94, 4.9), (-w * 0.94, 4.9)], 0, 0.75, 0.3, "stone light" if row != 1 else "stone mid")
            _merge(m1, n, Tr(rx * math.cos(a), 0.8 + ry * math.sin(a), z) @ Rz(math.degrees(math.atan2(t.y, t.x))) @ Matrix.Rotation(math.radians(-7), 4, "X"))
    n = Mesh("t")
    n.loft([(23.6, _ell(8.0, 5.9, 12)), (23.9, _ell(8.5, 6.4, 12)), (25.7, _ell(8.5, 6.4, 12)), (26.0, _ell(8.0, 5.9, 12))], "gold plain", (True, True))
    _merge(m1, n, Tr(0, 0.8, 0))
    m1.relief(diamond(0, 24.8, 2.1, 2.1), -5.4, 1.0, 0.4, "stone light")
    # torso -------------------------------------------------------------------------------------------------------
    c = Clay()
    c.loft([(24, _ell(7.2, 5.0)), (28, _ell(8.4, 5.9)), (32, _ell(9.4, 6.2)), (35.5, _ell(8.6, 5.4)), (38.5, _ell(4.6, 4.2)), (40, _ell(3.6, 3.6))])
    for s in (-1, 1):
        c.ball((s * 3.9, -3.6, 32.2), (4.0, 2.7, 3.1))
        c.tube([(s * 9.0, 0.8, 34.0), (s * 11.6, 0.2, 30.2), (s * 11.6, -1.8, 27.0)], [2.8, 2.7, 2.5])
        c.tube([(s * 11.6, -1.8, 27.0), (s * 7.4, -5.2, 26.8), (s * 2.6, -7.0, 27.4 if s > 0 else 29.4)], [2.5, 2.3, 1.7])
    for z, s in ((26.4, 1), (29.6, -1)):                       # fists stacked on the haft
        c.block((0.35 * s, -7.3, z), (3.9, 3.7, 2.6), (0, 0, 12 * s), 0.6)
        for k in range(4):
            c.tube([(-1.7 * s, -8.3, z - 0.98 + k * 0.65), (0.2 * s, -9.5, z - 0.98 + k * 0.65), (1.9 * s, -8.6, z - 0.98 + k * 0.65)], [0.40, 0.46, 0.40], sides=6)
    m2 = Mesh("torso", note="breast, arms, fists, shoulder and arm plates")
    m2._raw(c.fire(0.18, 1900, 1), "stone mid")
    for s in (-1, 1):
        sleeve(m2, (s * 11.4, -2.4, 26.9), (s * 3.4, -6.7, 27.3 if s > 0 else 29.1), 3.0, 2.35, "stone light", t0=0.12, t1=0.80, trim="gold plain")
        n = Mesh("t")
        for k, (x, z, w, tilt) in enumerate(((11.9, 29.3, 6.6, 66), (11.0, 32.0, 8.2, 50), (9.0, 34.6, 9.6, 30))):       # overlapping shoulder plates
            mt = Tr(x, 0.6, z) @ Matrix.Rotation(math.radians(tilt), 4, "Y")
            q = _squarish2(w * 0.86, w * 1.18, w * 0.26)
            sc = lambda k2: [(a * k2, b * k2) for a, b in q]  # noqa: E731,B023
            n.loft([(-0.5, sc(1.0)), (0.7, sc(1.0)), (2.1, sc(0.78)), (2.8, sc(0.42))], "stone light" if k != 1 else "stone mid", (True, True), mt)
            n.loft([(-0.65, sc(1.05)), (0.15, sc(1.05))], "gold plain", (True, True), mt)
            for a, b in ((-0.28, 0.42), (-0.28, -0.42)):
                n.ngon_prism(6, [(1.2, 1.0), (2.1, 0.5)], "gold plain", (False, True), at=(a * w, b * w), matrix=mt)
        _merge(m2, n, Matrix.Diagonal((s, 1, 1, 1)))
    # breastplate bands
    m2.rib([(-6.4, 35.0), (0, 30.2), (6.4, 35.0)], 1.0, 1.0, -5.9, "gold plain")
    # cloak: hanging folds ---------------------------------------------------------------------------------------------
    m3 = Mesh("cloak", note="cloak")
    zs = (8.2, 14, 21, 28, 34, 37.5)
    front, back = [], []
    cols = 25
    for zi, z in enumerate(zs):
        k = (z - 8) / 30
        half, depth = 11.0 - 3.2 * k ** 1.3, 7.4 - 2.4 * k
        rowf, rowb = [], []
        for i in range(cols):
            t = i / (cols - 1) * 2 - 1
            fold = (0.85 if i % 2 else -0.45) * (1.15 - 0.85 * k)
            x, y = half * math.sin(t * 1.45) / math.sin(1.45), -2.0 + (depth + 4.4 - 1.6 * k + fold) * math.cos(t * 1.45) ** 0.62
            rowb.append((x, y + 0.2, z))
            rowf.append((x * 0.94, y - 1.0, z))
        front.append(rowf)
        back.append(rowb)
    bm = bmesh.new()
    B, F = [[bm.verts.new(p) for p in r] for r in back], [[bm.verts.new(p) for p in r] for r in front]
    for a in range(len(zs) - 1):
        for i in range(cols - 1):
            bm.faces.new((B[a][i], B[a + 1][i], B[a + 1][i + 1], B[a][i + 1]))
            bm.faces.new((F[a][i], F[a][i + 1], F[a + 1][i + 1], F[a + 1][i]))
        for i in (0, cols - 1):
            q = (B[a][i], F[a][i], F[a + 1][i], B[a + 1][i])
            bm.faces.new(q if i == 0 else q[::-1])
    for i in range(cols - 1):
        bm.faces.new((B[0][i], B[0][i + 1], F[0][i + 1], F[0][i]))
        bm.faces.new((B[-1][i], F[-1][i], F[-1][i + 1], B[-1][i + 1]))
    m3.add(bm, "stone dark", closed=True)
    # head
    m4 = Mesh("head", note="face, helmet")
    m6 = Mesh("beard", note="moustache, beard, braids")
    h, k = Mesh("t"), Mesh("t")
    dwarf_head(h, k)
    _merge(m4, h, Tr(0, -0.6, 41.6))
    _merge(m6, k, Tr(0, -0.6, 41.6))
    # hammer and plinth ------------------------------------------------------------------------------------------------
    m5 = Mesh("plinth", note="plinth and hammer")
    n = Mesh("t")
    n.ngon_prism(8, [(12, 1.7), (31.0, 1.6)], "iron plain", (False, True), 22.5)
    n.ngon_prism(8, [(31.0, 2.0), (31.4, 2.6), (32.0, 2.6), (32.6, 1.2)], "gold plain", (True, True), 22.5)
    for z in (15.5, 19.5, 23.0):
        n.ngon_prism(8, [(z, 2.1), (z + 0.7, 2.1)], "gold plain", (True, True), 22.5)
    _merge(m5, n, Tr(0, -7.3, 0))
    m5.box(-5.4, 5.4, -9.9, -4.7, 8.0, 13.0, "stone mid", 0.9)
    for s in (-1, 1):
        m5.box(*sorted((s * 3.0, s * 4.2)), -10.15, -4.45, 7.98, 13.25, "gold plain", 0.25)
        m5.loft([(0, _r(-2.2, 2.2, -2.3, 2.3)), (0.9, _r(-1.7, 1.7, -1.8, 1.8))], "iron plain", (False, True), Tr(s * 5.4, -7.3, 10.5) @ Matrix.Rotation(math.radians(90 * s), 4, "Y"))
    m5.relief(diamond(0, 10.5, 1.9, 1.9), -9.9, 0.4, 0.2, "gold plain")
    m5.relief(diamond(0, 10.5, 1.0, 1.0), -10.3, 0.3, 0.2, "stone light")
    q = lambda x, y0, y1, k: [(x, y0 + k), (x, y1 - k), (x - k, y1), (-x + k, y1), (-x, y1 - k), (-x, y0 + k), (-x + k, y0), (x - k, y0)]  # noqa: E731
    m5.loft([(0, q(10.8, -11.4, 9.4, 3)), (1.6, q(10.8, -11.4, 9.4, 3)), (2.2, q(10.0, -10.8, 8.8, 2.8)), (5.0, q(9.6, -10.5, 8.5, 2.8)), (5.4, q(10.3, -11.1, 9.0, 2.9)),
             (6.4, q(10.3, -11.1, 9.0, 2.9)), (6.4, q(9.7, -10.6, 8.6, 2.8)), (8.0, q(9.5, -10.4, 8.4, 2.8))], "stone mid", (False, True))
    for i in range(5):
        x = -5.6 + 2.8 * i
        m5.relief(rect(x - 1.05, x + 1.05, 2.6, 4.7), -10.65, 0.35, 0.15, "gold plain" if i == 2 else "stone light")
    return [m1, m2, m3, m4, m6, m5]


@asset("face-relief", "Dwarfkit Forefather Relief", "Forefather face 24 x 44 for the middle bay of the second tier: helmeted dwarf head with a flowing forked beard in a stepped angular "
       "niche.", "bottom of the tier, centre of the width, on the wall face", sharp=34.0)
def face_relief():
    m, o = Mesh("frame"), Mesh("face", note="face, beard, helmet")
    path = [(-9.6, 0), (-9.6, 30), (-4.4, 41), (4.4, 41), (9.6, 30), (9.6, 0)]
    bay(m, -12, 12, 0, 44, path, -0.4, [(0, 3.0), (0, 1.0), (0.8, 0.2), (0.8, -1.2), (1.6, -2.0), (2.2, -2.0), (2.2, -0.4)], "stone mid", "stone light", "ashlar dark")
    m.sweep(path, [(1.0, -1.4), (1.0, -1.9), (1.4, -2.2), (1.4, -1.8)], "gold plain", caps=False)
    hr = Mesh("beard")
    h, k = Mesh("t"), Mesh("t")
    dwarf_head(h, k, True)
    big = Tr(0, 1.0, 26.4) @ Matrix.Diagonal((1.55, 1.25, 1.45, 1))
    _merge(o, h, big)
    _merge(hr, k, big)
    strip(m, -12, 12, [(0, -2.6), (1.8, -2.6), (3.0, -1.2), (3.0, 3.0)], "stone light", False)
    for x in (-7, 0, 7):
        m.relief(diamond(x, 0.95, 1.3, 0.6), -2.6, 0.3, 0.15, "gold plain")
    return [m, o, hr]


def _squarish2(w, d, c):
    x, y = w / 2, d / 2
    return [(x, -y + c), (x, y - c), (x - c, y), (-x + c, y), (-x, y - c), (-x, -y + c), (-x + c, -y), (x - c, -y)]


def _ell(rx, ry, n=16, dy=0.0):
    return [(rx * math.cos(2 * math.pi * i / n), dy + ry * math.sin(2 * math.pi * i / n)) for i in range(n)]


# ------------------------------------------------------------------ collision proxies (studs: centre, size), mirrored from the tool
PROXIES = {
    "gate-portal": [("jamb left", (-18.4, -1.5, 17), (12.8, 5, 34)), ("jamb right", (18.4, -1.5, 17), (12.8, 5, 34)), ("lintel", (0, -1.5, 45.5), (49.6, 5, 23))],
    "door-leaf": [("leaf", (6, 0, 16.5), (12, 1.6, 33))],
    "wall-panel": [("wall", (0, 0.4, 28.5), (22, 4, 57))],
    "niche": [("back", (0, 7.6, 28.5), (22, 1.2, 57)), ("left", (-9.7, 3, 28.5), (2.6, 9, 57)), ("right", (9.7, 3, 28.5), (2.6, 9, 57))],
    "buttress": [("foot", (0, -3.3, 4.3), (8.4, 8.6, 8.6)), ("shaft", (0, -1.4, 35), (6, 4.8, 53))],
    "battlement-ledge": [("ledge", (0, 0.2, 2.6), (24, 8, 5.2)), ("parapet", (0, -2.6, 7.6), (24, 2.2, 4.8))],
    "window-tier": [("wall", (0, 1.0, 22), (24, 4, 44))],
    "turret": [("shaft", (0, -4, 28), (16.8, 9, 56)), ("head", (0, -4.6, 59), (13, 9, 13))],
    "crown-gable": [("lower", (0, 2, 12.5), (52, 8, 25)), ("upper", (0, 2, 32), (26, 8, 18))],
    "pillar-base": [("base", (0, 0, 5), (10.5, 10.5, 10))],
    "pillar-shaft": [("shaft", (0, 0, 14), (8, 8, 28))],
    "pillar-capital": [("neck", (0, 0, 4), (8.4, 8.4, 8)), ("abacus", (0, 0, 11), (12, 12, 6))],
    "statue-warrior": [("plinth", (0, -1.3, 4), (20, 18, 8)), ("body", (0, 0.8, 22), (18, 12, 28)), ("shoulders", (0, 0, 32), (26, 11, 9)), ("head", (0, -1.6, 43.0), (11.4, 13, 18)), ("hammer", (0, -7.4, 19.5), (4, 4, 23))],
    "bridge-segment": [("deck", (0, 0, -1.5), (20, 19, 3)), ("parapet left", (-9.4, 0, 1.6), (1.2, 19, 3.2)), ("parapet right", (9.4, 0, 1.6), (1.2, 19, 3.2)),
                       ("pier near", (0, -8, -16.5), (18, 3, 27)), ("pier far", (0, 8, -16.5), (18, 3, 27))],
    "face-relief": [("wall", (0, 1.0, 22), (24, 4, 44)), ("face", (0, -4, 24), (17, 10, 38))],
    "brazier": [("bowl", (0, 0, 2.5), (4.4, 4.4, 5))],
    "lamp-post": [("post", (0, 0, 3.5), (2.6, 2.6, 7))],
    "terrace-wall": [("wall", (0, 0, -12), (26, 3, 24))],
    "terrace-corner": [("pier", (0, 0, -10), (6, 6, 28))],
    "parapet": [("parapet", (0, 0, 1.6), (10.35, 1.2, 3.2))],
    "floor-slab": [("floor", (0, 0, -1.5), (26, 20, 3))],
    "stairs": [("step %d" % i, (0, -2 * i - 1, -i - 4), (20, 2, 6)) for i in range(0, 8)],
    "rock-flank-a": [("core", (0, 2, 52), (62, 38, 104))],
    "rock-flank-b": [("core", (0, 2, 42), (54, 34, 84))],
    "rock-shoulder": [("core", (0, 14, 26), (50, 34, 52))],
    "rock-brow": [("core", (0, 26, 20), (124, 44, 40))],
    "rock-postern": [("left", (-14.5, 0, 22), (17, 20, 44)), ("right", (14.5, 0, 22), (17, 20, 44)), ("above", (0, 0, 30), (12, 20, 33))],
    "rock-talus": [("mass", (-3, 4, 5), (26, 12, 10))],
}


def build(key):
    a = ASSETS[key]
    embed = a.get("embed", 0.0)
    props = {"eldoria_world": "ironpeak", "eldoria_solid": False}
    if embed:
        props["eldoria_ground_embed"] = embed * IM.STUD
    L.STREAM_LIMIT_STUDS = a.get("stream", 96.0)
    b = L.Build(f"env-dwarfkit-{key}", a["name"], 12 * 3000, xy_tol=200.0, props=props)
    meshes = a["fn"]()
    k = IM.STUD
    prox = []
    for name, c, s in PROXIES[key]:
        b.col_box(name, [v * k for v in s], [v * k for v in c], "whole model")
        prox.append({"name": f"COL {name}", "fidelity": "Box", "centerStuds": list(c), "sizeStuds": list(s)})
    passable = [{"name": "gate", "centerStuds": [0, 0, 17], "sizeStuds": [24, 12, 34], "blockedBy": []}] if key == "gate-portal" else \
               [{"name": n, "sizeStuds": list(s), "centerStuds": list(c), "blockedBy": []} for n, s, c in a.get("passable", [])]
    IM.finish(b, meshes, {
        "generator": "tools/gen/dwarf_kit.py", "max_triangles": 3000, "description": a["desc"], "pivot": a["pivot"],
        "notes": "Studs in the fortress frame of vr_strongholds.luau. Visual only there: the tool's own parts stay as collision. "
                 "The gate arch and lancets are narrower than their boxes only above head height.",
        "streaming": f"extent below {int(L.STREAM_LIMIT_STUDS)} studs (checked); larger than the 64 of the module grid by design",
    }, reach=a.get("reach", 9.0), sharp=a.get("sharp", 32.0), collision_spec={
        "rule": "Inside the fortress use the invisible parts of vr_strongholds.luau. Elsewhere use these boxes; visual meshes CanCollide = false.",
        "proxies": prox, "passable": passable, "nonCollidable": ["glow meshes", "relief, crest, flames"], "farLod": False})


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    keys = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(ASSETS)
    for kk in keys:
        build(kk)
        if "--views" in argv:
            IM.qa_views(f"env-dwarfkit-{kk}")
