"""Ironpeak (dwarf world) environment kit, IDs ENV-301..310 (Blender headless).

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/ironpeak.py -- assets/source \
    [--previews assets/previews/ironpeak-kit] [--fbx <dir>]

Writes assets/source/eldoria-ironpeak-kit.blend (refuses to overwrite) with ten
new pieces built only from tools/gen/common.py (frozen API 1.0). Style after
docs/WORLD-DESIGN.md (Ironpeak row): fortress carved into the mountain, dark
slate and iron, wide brass trim, copper, amber rune glow as the only accent
(``*_Neon``), snow on ledges. The owner's concept boards were used as style
reference only; nothing is traced or embedded. Module grid 16 studs = 4.48 m;
modular pieces (ENV-301, 304, 307) keep exact grid extents and are not
recentred. Optional: set IRONPEAK_STATS=<file.json> to dump the QA stats.
"""
import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

BLEND_NAME = "eldoria-ironpeak-kit.blend"
M = C.MODULE
SQ2 = math.sqrt(2.0)
W = "ironpeak"


def I(k):  # noqa: E743
    return C.pmat(W, k)


def pine_mats():
    return (C.material("Ironpeak | pine needles", "#2F5543", rough=0.85),
            C.material("Ironpeak | pine shade", "#1E3A30", rough=0.9))


# ------------------------------------------------------------------ helpers
def sit(obj, z=0.0):
    lo = min(v.co.z for v in obj.data.vertices)
    obj.data.transform(Matrix.Translation((0, 0, z - lo)))
    return obj


def sq_lathe(a, name, prof, mat, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.0, smooth=True):
    """Square lathe; prof = [(half width, z)], faces aligned with X/Y."""
    bm = C.bm_lathe([(hw * SQ2, z) for hw, z in prof], 4, 45.0)
    return C.emit(a, name, bm, mat, C.xform(loc, rot), smooth, bevel=bevel)


def oct_lathe(a, name, prof, mat, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.0, smooth=True):
    """Octagonal lathe with a flat face towards -Y; prof = [(apothem, z)]."""
    k = 1.0 / math.cos(math.radians(22.5))
    bm = C.bm_lathe([(r * k, z) for r, z in prof], 8, 22.5)
    return C.emit(a, name, bm, mat, C.xform(loc, rot), smooth, bevel=bevel)


GLYPHS = {
    "tiwaz": [((0, -.5), (0, .5)), ((0, .5), (-.3, .2)), ((0, .5), (.3, .2))],
    "algiz": [((0, -.5), (0, .5)), ((0, .1), (-.32, .45)), ((0, .1), (.32, .45))],
    "hammer": [((0, -.5), (0, .25)), ((-.34, .25), (.34, .25)), ((-.34, .5), (.34, .5)), ((-.34, .25), (-.34, .5)),
               ((.34, .25), (.34, .5))],
    "ingwaz": [((0, -.5), (.32, 0)), ((.32, 0), (0, .5)), ((0, .5), (-.32, 0)), ((-.32, 0), (0, -.5))],
    "anvil": [((-.38, .3), (.38, .3)), ((0, .3), (0, -.3)), ((-.26, -.45), (.26, -.45))],
    "dagaz": [((-.3, -.5), (-.3, .5)), ((.3, -.5), (.3, .5)), ((-.3, .5), (.3, -.5)), ((-.3, -.5), (.3, .5))],
}


def glyph(a, name, mat, centre, size, normal=(0, -1, 0), kind="tiwaz", depth=0.03):
    """Angular dwarf rune of bars on a face. centre = point on the face, normal
    = outward face normal; bars protrude 0.75*depth and sink 0.25*depth."""
    n = Vector(normal).normalized()
    right = Vector((0, 0, 1)).cross(n).normalized()
    up = n.cross(right).normalized()
    c0 = Vector(centre) + n * (depth * 0.25)
    w = size * 0.13
    for i, ((u0, v0), (u1, v1)) in enumerate(GLYPHS[kind]):
        p0 = c0 + right * (u0 * size) + up * (v0 * size)
        p1 = c0 + right * (u1 * size) + up * (v1 * size)
        d = (p1 - p0)
        ln = d.length
        d.normalize()
        q = d.cross(n).normalized()
        basis = Matrix((q, n, d)).transposed().to_4x4()
        m = Matrix.Translation((p0 + p1) / 2) @ basis
        C.emit(a, f"{name} {i}", C.bm_box((w, depth, ln + w)), mat, m, smooth=False)


def gate_outline(Wd, H, w, h, ch):
    """Block Wd x H (base z=0) with a dwarven opening w x h, chamfered top corners."""
    return [(-Wd / 2, 0), (-Wd / 2, H), (Wd / 2, H), (Wd / 2, 0), (w / 2, 0), (w / 2, h - ch), (w / 2 - ch, h),
            (-w / 2 + ch, h), (-w / 2, h - ch), (-w / 2, 0)]


def opening_path(w, h, ch, y, z0=0.0):
    return [(-w / 2, y, z0), (-w / 2, y, h - ch), (-w / 2 + ch, y, h), (w / 2 - ch, y, h), (w / 2, y, h - ch),
            (w / 2, y, z0)]


def bridge(bm, rings, cap_start=True, cap_end=True):
    for A, B in zip(rings, rings[1:]):
        n = max(len(A), len(B))
        for i in range(n):
            j = (i + 1) % n
            if len(A) == 1:
                bm.faces.new((A[0], B[i], B[j]))
            elif len(B) == 1:
                bm.faces.new((A[i], A[j], B[0]))
            else:
                bm.faces.new((A[i], A[j], B[j], B[i]))
    if cap_start and len(rings[0]) > 2:
        bm.faces.new(list(reversed(rings[0])))
    if cap_end and len(rings[-1]) > 2:
        bm.faces.new(rings[-1])


def snow_by_normal(obj, index=1, nz=0.4):
    for p in obj.data.polygons:
        if p.normal.z > nz:
            p.material_index = index


def ring_pts(rx, ry, n, cx=0.0, cy=0.0, a0=0.0):
    return [(cx + rx * math.cos(a0 + 2 * math.pi * i / n), cy + ry * math.sin(a0 + 2 * math.pi * i / n))
            for i in range(n)]


# ------------------------------------------------------------------ ENV-301
def relief_wall(a, name, x0, x1, nx, rows, top_fn, back_y, step, amp, seed, mats):
    """Stepped cliff relief: front grid displaced by noise, strata receding by
    `step` per band (ledges catch snow), closed by a flat back and sides.
    rows = [(z or None for top, band)]."""
    bm = bmesh.new()
    rnd = a.rng
    off = Vector((seed % 97 * 1.7, seed % 53 * 2.3, seed % 31 * 0.9))
    xs = [x0 + (x1 - x0) * i / nx for i in range(nx + 1)]
    tops = [top_fn(x) for x in xs]
    F = []
    for i, x in enumerate(xs):
        col = []
        for j, (z, band) in enumerate(rows):
            zz = tops[i] if z is None else z
            if z is not None and j == len(rows) - 2 and rows[-1][0] is None:
                zz = min(z, tops[i] - 0.6)
            xx = x
            if 0 < i < nx and j > 0:
                xx += rnd.uniform(-0.14, 0.14)
                zz += rnd.uniform(-0.08, 0.08) if z is not None else 0.0
            p = Vector((xx * 0.42, 0.0, zz * 0.42)) + off
            y = band * step + amp * noise.noise(p) + 0.2 * amp * noise.noise(p * 3.1)
            if z is None:
                y += 0.35
            col.append(bm.verts.new((xx, y, zz)))
        F.append(col)
    nz = len(rows) - 1
    for i in range(nx):
        for j in range(nz):
            bm.faces.new((F[i][j], F[i + 1][j], F[i + 1][j + 1], F[i][j + 1]))
    bot = [bm.verts.new((x, back_y, 0.0)) for x in xs]
    top = [bm.verts.new((x, back_y, t)) for x, t in zip(xs, tops)]
    left = [bot[0]] + [bm.verts.new((xs[0], back_y, F[0][j].co.z)) for j in range(1, nz)] + [top[0]]
    right = [bot[-1]] + [bm.verts.new((xs[-1], back_y, F[-1][j].co.z)) for j in range(1, nz)] + [top[-1]]
    for i in range(nx):
        bm.faces.new((F[i][0], bot[i], bot[i + 1], F[i + 1][0]))
        bm.faces.new((F[i][nz], F[i + 1][nz], top[i + 1], top[i]))
    for j in range(nz):
        bm.faces.new((F[0][j], F[0][j + 1], left[j + 1], left[j]))
        bm.faces.new((F[-1][j], right[j], right[j + 1], F[-1][j + 1]))
    bm.faces.new(bot + right[1:-1] + list(reversed(top)) + list(reversed(left[1:-1])))
    return C.emit(a, name, bm, mats, smooth=False)


def build_fortress(lib, loc):
    a = C.begin_asset(lib, "ENV-301", "Ironpeak mountain fortress front", location=loc, max_tris=3000,
                      props={"eldoria_budget": "hero (3-module landmark set piece)",
                             "eldoria_grid": "3 x 1 modules wide (13.44 m), gate centred on x = 0"})
    sl, st, iron, brass, amber, snow = I("slate"), I("stone"), I("iron"), I("brass"), I("amber_glow"), I("snow")
    rng = a.rng
    half = 1.5 * M
    seed = rng.randrange(1 << 20)
    tn = Vector((seed % 41 * 0.37, 3.3, 1.1))

    def top_fn(x):
        bump = 1.1 * math.cos(x / half * math.pi / 2)
        return max(8.9, 9.6 + bump + 1.0 * noise.noise(Vector((x * 0.33, 0, 0)) + tn) + 0.3 * math.sin(x * 2.1))

    rows = [(0.0, 0), (1.6, 0), (1.78, 1), (3.3, 1), (3.48, 2), (5.0, 2), (5.18, 3), (6.7, 3), (6.88, 4), (8.2, 4),
            (None, 4)]
    cliff = relief_wall(a, "cliff relief", -half, half, 22, rows, top_fn, 3.3, 0.3, 0.42, seed, [sl, snow])
    snow_by_normal(cliff, 1, 0.42)
    # carved gate block, opening 3.4 x 4.6 m
    w, h, ch = 3.4, 4.6, 0.7
    C.slab(a, "gate block", gate_outline(6.2, 7.0, w, h, ch), 3.1, st, loc=(0, 0.45, 0), bevel=0.06)
    C.tube(a, "opening brass rim", opening_path(w, h, ch, -1.1, 0.66), 0, brass, section=(0.16, 0.2))
    for sx in (-1, 1):
        prof = [(0.88, 0), (0.88, 0.55), (0.74, 0.65), (0.64, 5.35), (0.76, 5.45), (0.82, 5.95), (0.82, 6.4), (0, 6.4)]
        sq_lathe(a, f"buttress {sx}", prof, st, loc=(sx * 2.75, -0.7, 0), bevel=0.04)
        for zb, hw in ((1.05, 0.725), (4.85, 0.66)):
            C.box(a, f"buttress band {sx} {zb}", (2 * hw + 0.08, 2 * hw + 0.08, 0.2), brass, loc=(sx * 2.75, -0.7, zb),
                  bevel=0.02)
        glyph(a, f"buttress rune {sx}", amber, (sx * 2.75, -0.7 - 0.69, 3.0), 0.62, kind="tiwaz" if sx < 0 else "algiz")
        C.box(a, f"buttress snow {sx}", (1.74, 1.74, 0.16), snow, loc=(sx * 2.75, -0.7, 6.45), bevel=0.0)
    C.box(a, "lintel", (4.4, 0.5, 0.9), st, loc=(0, -1.3, 5.05), bevel=0.05)
    C.box(a, "lintel brass", (4.5, 0.56, 0.1), brass, loc=(0, -1.3, 4.64), bevel=0.0)
    C.box(a, "lintel crown brass", (4.5, 0.56, 0.1), brass, loc=(0, -1.3, 5.46), bevel=0.0)
    for i, kind in enumerate(("hammer", "ingwaz", "anvil", "ingwaz", "dagaz")):
        glyph(a, f"lintel rune {i}", amber, ((i - 2) * 0.82, -1.55, 5.05), 0.5, kind=kind)
    C.box(a, "cornice brass", (6.4, 0.2, 0.24), brass, loc=(0, -1.12, 6.86), bevel=0.02)
    ped = [(-3.5, 7.0), (3.5, 7.0), (3.5, 7.35), (2.7, 7.35), (2.7, 7.75), (1.8, 7.75), (1.8, 8.2), (-1.8, 8.2),
           (-1.8, 7.75), (-2.7, 7.75), (-2.7, 7.35), (-3.5, 7.35)]
    C.slab(a, "pediment", ped, 1.3, st, loc=(0, -0.45, 0), bevel=0.04)
    sigil = [(-0.95, 7.22), (0.95, 7.22), (0.6, 7.7), (0.36, 7.48), (0.0, 8.02), (-0.36, 7.48), (-0.6, 7.7)]
    C.slab(a, "peak sigil", sigil, 0.1, brass, loc=(0, -1.12, 0), bevel=0.012)
    for sx in (-1, 1):
        C.box(a, f"pediment snow outer {sx}", (0.86, 1.36, 0.12), snow, loc=(sx * 3.1, -0.45, 7.39), bevel=0.0)
        C.box(a, f"pediment snow mid {sx}", (0.96, 1.36, 0.12), snow, loc=(sx * 2.25, -0.45, 7.79), bevel=0.0)
    C.box(a, "pediment snow top", (3.66, 1.36, 0.14), snow, loc=(0, -0.45, 8.25), bevel=0.06)
    # door
    C.box(a, "threshold", (3.7, 1.0, 0.66), st, loc=(0, -0.75, 0.33), bevel=0.0)
    e = 0.08
    for sx in (-1, 1):
        leaf = [(0.0, 0.66), (sx * (w / 2 + e), 0.66), (sx * (w / 2 + e), h - ch), (sx * (w / 2 - ch), h + e), (0.0, h + e)]
        if sx > 0:
            leaf = list(reversed(leaf))
        C.slab(a, f"door leaf {sx}", leaf, 0.18, iron, loc=(0, -0.6, 0), bevel=0.015)
        for zb in (1.35, 2.6, 3.75):
            C.box(a, f"door band {sx} {zb}", (w / 2 - 0.12, 0.08, 0.18), brass, loc=(sx * (w / 4 + 0.02), -0.7, zb),
                  bevel=0.0)
        C.torus(a, f"door ring {sx}", 0.17, 0.03, brass, loc=(sx * 0.55, -0.73, 2.0), rot=(90, 0, 0), seg=8, rseg=3)
    C.box(a, "door seam", (0.12, 0.1, h - 0.6), iron, loc=(0, -0.7, 0.66 + (h - 0.6) / 2), bevel=0.0)
    C.cylinder(a, "door medallion", 0.48, 0.1, brass, loc=(0, -0.74, 2.95), rot=(90, 0, 0), sides=8, bevel=0.0)
    glyph(a, "medallion rune", amber, (0, -0.79, 2.95), 0.5, kind="hammer")
    for i in range(3):
        d = 0.45 * (3 - i)
        C.box(a, f"step {i}", (6.6 - 0.5 * i, d + 0.1, 0.22 * (i + 1)), st,
              loc=(0, -1.1 - d / 2 + 0.05, 0.11 * (i + 1)), bevel=0.04)
    for sx in (-1, 1):
        C.box(a, f"watch slit frame {sx}", (1.0, 2.6, 2.0), st, loc=(sx * 4.95, 0.6, 5.2), bevel=0.06)
        C.box(a, f"watch slit glow {sx}", (0.2, 0.1, 1.2), amber, loc=(sx * 4.95, -0.72, 5.25), bevel=0.0)
        C.box(a, f"watch slit sill {sx}", (1.16, 0.34, 0.12), brass, loc=(sx * 4.95, -0.74, 4.25), bevel=0.0)
        C.box(a, f"watch slit snow {sx}", (1.1, 1.0, 0.1), snow, loc=(sx * 4.95, -0.3, 6.24), bevel=0.0)
        sit(C.rock(a, f"drift {sx}", (2.2, 1.6, 0.75), snow, loc=(sx * 5.3, -0.9, 0), jag=0.14, detail=0), 0.0)
        sit(C.rock(a, f"boulder {sx}", (1.0, 0.9, 0.8), sl, loc=(sx * 4.0, -1.15, 0), jag=0.24, detail=0), 0.0)
    return C.finish_asset(a, join="material")


# ------------------------------------------------------------------ ENV-302
def build_hall_door(lib, loc):
    a = C.begin_asset(lib, "ENV-302", "Ironpeak great hall door", location=loc, max_tris=1500,
                      props={"eldoria_grid": "1 module wide (4.48 m)"})
    st, dk, wood, iron, brass, amber = I("stone"), I("slate_dark"), I("wood"), I("iron"), I("brass"), I("amber_glow")
    w, h, ch = 2.3, 3.5, 0.5
    C.slab(a, "frame", gate_outline(3.6, 4.3, w, h, ch), 1.0, st, loc=(0, 0, 0), bevel=0.05)
    for sx in (-1, 1):
        prof = [(0.5, 0), (0.5, 0.35), (0.42, 0.42), (0.38, 3.9), (0.46, 3.98), (0.46, 4.3), (0, 4.3)]
        sq_lathe(a, f"jamb {sx}", prof, dk, loc=(sx * 1.74, -0.28, 0), bevel=0.0)
        C.box(a, f"jamb band {sx}", (0.88, 0.88, 0.14), brass, loc=(sx * 1.74, -0.28, 0.62), bevel=0.0)
        for i, kind in enumerate(("tiwaz", "ingwaz", "algiz")):
            glyph(a, f"jamb rune {sx} {i}", amber, (sx * 1.74, -0.28 - 0.39, 1.4 + i * 0.8), 0.36, kind=kind)
    C.box(a, "lintel", (4.48, 1.36, 0.5), dk, loc=(0, -0.08, 4.55), bevel=0.05)
    C.box(a, "lintel brass", (4.5, 1.4, 0.1), brass, loc=(0, -0.08, 4.32), bevel=0.015)
    crown = [(-1.7, 4.8), (1.7, 4.8), (1.7, 5.1), (1.05, 5.1), (1.05, 5.45), (0.5, 5.45), (0.5, 5.75), (-0.5, 5.75),
             (-0.5, 5.45), (-1.05, 5.45), (-1.05, 5.1), (-1.7, 5.1)]
    C.slab(a, "crown", crown, 0.8, st, loc=(0, -0.05, 0), bevel=0.04)
    C.cylinder(a, "crown medallion", 0.34, 0.08, brass, loc=(0, -0.48, 5.3), rot=(90, 0, 0), sides=8, bevel=0.0)
    glyph(a, "crown rune", amber, (0, -0.52, 5.3), 0.36, kind="anvil")
    C.tube(a, "opening brass rim", opening_path(w, h, ch, -0.5, 0.18), 0, brass, section=(0.12, 0.16))
    C.box(a, "threshold", (2.6, 1.3, 0.18), dk, loc=(0, -0.1, 0.09), bevel=0.03)
    e = 0.06
    for sx in (-1, 1):
        leaf = [(0.0, 0.18), (sx * (w / 2 + e), 0.18), (sx * (w / 2 + e), h - ch), (sx * (w / 2 - ch), h + e), (0.0, h + e)]
        if sx > 0:
            leaf = list(reversed(leaf))
        C.slab(a, f"leaf {sx}", leaf, 0.16, wood, loc=(0, -0.12, 0), bevel=0.012)
        rim = [(sx * 0.06, -0.21, 0.3), (sx * (w / 2 - 0.06), -0.21, 0.3), (sx * (w / 2 - 0.06), -0.21, h - ch - 0.05),
               (sx * (w / 2 - ch + 0.03), -0.21, h - 0.08), (sx * 0.06, -0.21, h - 0.08)]
        for k in range(len(rim)):
            C.beam(a, f"leaf brass rim {sx} {k}", rim[k], rim[(k + 1) % len(rim)], 0.1, 0.06, brass, bevel=0.0)
        for k in (1, 2, 3):
            C.box(a, f"plank seam {sx} {k}", (0.03, 0.04, h - 0.75), dk,
                  loc=(sx * k * w / 8, -0.205, 0.3 + (h - 0.75) / 2), bevel=0.0)
        for zb in (1.0, 2.3):
            C.box(a, f"strap {sx} {zb}", (w / 2 - 0.16, 0.05, 0.14), iron, loc=(sx * w / 4, -0.225, zb), bevel=0.0)
        C.torus(a, f"knocker {sx}", 0.13, 0.025, brass, loc=(sx * 0.32, -0.23, 1.64), rot=(90, 0, 0), seg=8, rseg=3)
    C.box(a, "door seam", (0.08, 0.2, h - 0.25), iron, loc=(0, -0.13, 0.18 + (h - 0.25) / 2), bevel=0.0)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-303
def build_brazier(lib, loc):
    a = C.begin_asset(lib, "ENV-303", "Ironpeak rune brazier", location=loc, max_tris=1500)
    st, dk, iron, brass, amber = I("stone"), I("slate_dark"), I("iron"), I("brass"), I("amber_glow")
    rng = a.rng
    sq_lathe(a, "base", [(0.52, 0), (0.52, 0.16), (0.44, 0.2), (0.44, 0.3), (0.34, 0.34), (0, 0.34)], dk, bevel=0.02)
    oct_lathe(a, "shaft", [(0.25, 0.3), (0.22, 1.2), (0, 1.2)], st, bevel=0.015)
    for z in (0.46, 1.1):
        oct_lathe(a, f"band {z}", [(0.265, z - 0.04), (0.265, z + 0.04), (0, z + 0.04)], brass, bevel=0.0)
    for k, kind in enumerate(("tiwaz", "algiz", "ingwaz", "hammer")):
        ang = math.radians(-90 + 90 * k)
        n = Vector((math.cos(ang), math.sin(ang), 0))
        glyph(a, f"shaft rune {k}", amber, n * 0.236 + Vector((0, 0, 0.78)), 0.34, normal=n, kind=kind, depth=0.025)
    sq_lathe(a, "capital", [(0.24, 1.18), (0.34, 1.3), (0.34, 1.38), (0.28, 1.42), (0, 1.42)], dk, bevel=0.015)
    C.lathe(a, "bowl", [(0, 1.4), (0.2, 1.4), (0.4, 1.52), (0.52, 1.7), (0.47, 1.73), (0.38, 1.62), (0, 1.6)], iron,
            sides=10)
    C.torus(a, "bowl rim", 0.5, 0.035, brass, loc=(0, 0, 1.71), seg=12, rseg=4)
    for k in range(4):
        t = math.radians(45 + 90 * k)
        c, s = math.cos(t), math.sin(t)
        C.tube(a, f"claw {k}", [(c * 0.3, s * 0.3, 1.32), (c * 0.43, s * 0.43, 1.44), (c * 0.5, s * 0.5, 1.6),
                                (c * 0.51, s * 0.51, 1.7)], [0.05, 0.045, 0.04, 0.0], brass, sides=5)
    for k in range(6):
        t = 2 * math.pi * k / 6 + rng.uniform(-0.3, 0.3)
        r = 0.28 if k % 2 else 0.18
        sit(C.rock(a, f"coal {k}", (0.2, 0.18, 0.13), iron, loc=(r * math.cos(t), r * math.sin(t), 0), detail=0,
                   jag=0.2), 1.58)
    base = [(0, 0), (0.3, 0.04), (0.36, 0.12), (0.28, 0.24), (0, 0.3)]
    C.emit(a, "flame bed", C.bm_lathe(base, 8, rng.uniform(0, 45)), amber, C.xform((0, 0, 1.56)), smooth=False)
    licks = [(0.0, 0.0, 0.95, 0.15), (0.17, 0.05, 0.7, 0.11), (-0.16, 0.08, 0.75, 0.11), (0.04, -0.18, 0.62, 0.1),
             (-0.06, 0.2, 0.55, 0.1), (0.24, -0.14, 0.45, 0.08), (-0.25, -0.12, 0.5, 0.08)]
    for k, (x, y, hgt, r) in enumerate(licks):
        ph = rng.uniform(0, 2 * math.pi)
        sway = 0.06 + 0.05 * rng.random()
        pts, rad = [], []
        for i in range(6):
            f = i / 5
            pts.append((x * (1 + 0.5 * f) + sway * math.sin(ph + f * 3.4) * f, y * (1 + 0.5 * f) +
                        sway * math.cos(ph + f * 3.4) * f, 1.62 + hgt * f))
            rad.append(r * (1.0 - f) ** 0.8 * (1.15 if i == 1 else 1.0))
        C.tube(a, f"flame lick {k}", pts, rad, amber, sides=6, smooth=False)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-304
def build_rail(lib, loc):
    a = C.begin_asset(lib, "ENV-304", "Ironpeak mine rail segment", location=loc, max_tris=1500,
                      props={"eldoria_grid": "1 module long along Y (4.48 m), gauge 1.0 m, rail centres x = +-0.5"})
    dk, wood, iron, steel, sl = I("slate_dark"), I("wood"), I("iron"), I("steel"), I("slate")
    L = M
    C.slab(a, "ballast", [(-0.95, 0), (0.95, 0), (0.72, 0.15), (-0.72, 0.15)], L, dk, bevel=0.0)
    for i in range(7):
        y = -L / 2 + L / 14 + i * L / 7
        C.plank(a, f"sleeper {i}", 1.5, 0.26, 0.13, wood, loc=(0, y, 0.205), rot=(0, 0, a.rng.uniform(-2.5, 2.5)),
                jitter=0.012, bevel=0.02)
        for sx in (-1, 1):
            C.box(a, f"tie plate {i} {sx}", (0.24, 0.2, 0.025), iron, loc=(sx * 0.5, y, 0.28), bevel=0.0)
            for dx in (-0.09, 0.09):
                C.box(a, f"spike {i} {sx} {dx}", (0.035, 0.035, 0.05), iron, loc=(sx * 0.5 + dx, y, 0.3), bevel=0.0)
    prof = [(-0.075, 0), (0.075, 0), (0.075, 0.025), (0.018, 0.04), (0.018, 0.09), (0.04, 0.1), (0.04, 0.13),
            (-0.04, 0.13), (-0.04, 0.1), (-0.018, 0.09), (-0.018, 0.04), (-0.075, 0.025)]
    for sx in (-1, 1):
        C.slab(a, f"rail {sx}", prof, L, iron, loc=(sx * 0.5, 0, 0.285), bevel=0.0)
        C.box(a, f"rail head {sx}", (0.082, L, 0.02), steel, loc=(sx * 0.5, 0, 0.41), bevel=0.0)
        C.box(a, f"fishplate {sx}", (0.05, 0.42, 0.06), iron, loc=(sx * (0.5 + 0.035), -L / 2 + 0.21, 0.35), bevel=0.0)
    rng = a.rng
    for k in range(9):
        side = -1 if k % 2 else 1
        x = side * rng.uniform(0.72, 0.88)
        y = -1.9 + k * 0.47 + rng.uniform(-0.12, 0.12)
        s = rng.uniform(0.14, 0.24)
        sit(C.rock(a, f"scree {k}", (s * 1.3, s, s * 0.8), sl if k % 3 else dk, loc=(x, y, 0), detail=0, jag=0.2), 0.0)
    return C.finish_asset(a, join="material")


# ------------------------------------------------------------------ ENV-305
def rect_loop(hx, hy, z, c=0.08):
    return [(hx, -hy + c, z), (hx, hy - c, z), (hx - c, hy, z), (-hx + c, hy, z), (-hx, hy - c, z), (-hx, -hy + c, z),
            (-hx + c, -hy, z), (hx - c, -hy, z)]


def build_cart(lib, loc):
    a = C.begin_asset(lib, "ENV-305", "Ironpeak mine cart with ore", location=loc, max_tris=1500,
                      props={"eldoria_grid": "wheels on the ENV-304 gauge (x = +-0.5)"})
    iron, wood, brass, dk, copper, amber = I("iron"), I("wood"), I("brass"), I("slate_dark"), I("copper"), I("amber_glow")
    rng = a.rng
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.cylinder(a, f"wheel {sx}{sy}", 0.2, 0.08, iron, loc=(sx * 0.5, sy * 0.42, 0.2), rot=(0, 90, 0), sides=10,
                       bevel=0.0)
            C.cylinder(a, f"flange {sx}{sy}", 0.235, 0.025, iron, loc=(sx * 0.445, sy * 0.42, 0.235), rot=(0, 90, 0),
                       sides=10, bevel=0.0)
            C.cylinder(a, f"hub {sx}{sy}", 0.075, 0.12, brass, loc=(sx * 0.53, sy * 0.42, 0.2), rot=(0, 90, 0), sides=6,
                       bevel=0.0)
        C.beam(a, f"chassis {sx}", (sx * 0.32, -0.72, 0.34), (sx * 0.32, 0.72, 0.34), 0.16, 0.14, wood, bevel=0.02)
    for sy in (-1, 1):
        C.cylinder(a, f"axle {sy}", 0.04, 1.08, iron, loc=(0, sy * 0.42, 0.2), rot=(0, 90, 0), sides=6, bevel=0.0)
        C.box(a, f"axle block {sy}", (0.8, 0.16, 0.12), wood, loc=(0, sy * 0.42, 0.27), bevel=0.02)
        C.box(a, f"bumper {sy}", (0.86, 0.12, 0.16), wood, loc=(0, sy * 0.79, 0.4), bevel=0.025)
    secs = [(0.4, [(0.42, -0.55), (0.42, 0.55), (-0.42, 0.55), (-0.42, -0.55)]),
            (1.0, [(0.56, -0.7), (0.56, 0.7), (-0.56, 0.7), (-0.56, -0.7)])]
    C.loft(a, "tub", secs, wood, bevel=0.03)
    C.tube(a, "top rim", rect_loop(0.575, 0.715, 0.99), 0, brass, closed=True, section=(0.07, 0.08))
    C.tube(a, "mid band", rect_loop(0.505, 0.64, 0.72, 0.07), 0, iron, closed=True, section=(0.05, 0.1))
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.beam(a, f"corner strap {sx}{sy}", (sx * 0.42, sy * 0.55, 0.4), (sx * 0.56, sy * 0.7, 1.0), 0.07, 0.07,
                   copper, bevel=0.0)
        for k in (-1, 0, 1):
            C.box(a, f"plank seam {sx} {k}", (0.03, 0.03, 0.5), dk, loc=(sx * (0.49 + 0.02), k * 0.4, 0.7),
                  rot=(0, sx * -13, 0), bevel=0.0)
    C.tube(a, "push bar", [(-0.45, 0.72, 0.9), (-0.45, 0.95, 1.02), (0.45, 0.95, 1.02), (0.45, 0.72, 0.9)], 0.03, iron,
           sides=6)
    ore = [(0, 0, 0.42), (0.28, -0.3, 0.3), (-0.26, -0.32, 0.32), (0.27, 0.32, 0.32), (-0.27, 0.3, 0.3), (0.05, 0.42, 0.26),
           (-0.05, -0.45, 0.26), (0.0, 0.05, 0.5)]
    for k, (x, y, s) in enumerate(ore):
        o = C.rock(a, f"ore {k}", (s * 1.2, s * 1.1, s * 0.9), dk, loc=(x, y, 0), detail=1 if k == 0 else 0, jag=0.25)
        sit(o, 0.86 if k != 7 else 1.0)
    for k, (x, y) in enumerate(((0.18, -0.12), (-0.2, 0.12), (0.02, 0.3))):
        C.gem(a, f"amber crystal {k}", 0.07, 0.22, 0.06, amber, loc=(x, y, 1.27 + 0.04 * k),
              rot=(rng.uniform(-25, 25), rng.uniform(-25, 25), 0))
    for k, (x, y) in enumerate(((-0.3, -0.15), (0.32, 0.12), (-0.1, -0.35))):
        sit(C.rock(a, f"copper nugget {k}", (0.13, 0.11, 0.09), copper, loc=(x, y, 0), detail=0, jag=0.2), 1.08)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-306
def build_forge(lib, loc):
    a = C.begin_asset(lib, "ENV-306", "Ironpeak forge", location=loc, max_tris=1500)
    st, iron, brass, leather, wood, amber = I("stone"), I("iron"), I("brass"), I("leather"), I("wood"), I("amber_glow")
    rng = a.rng
    C.box(a, "plinth", (2.6, 2.1, 0.3), st, loc=(0, 0.1, 0.15), bevel=0.05)
    C.box(a, "furnace", (2.2, 1.7, 1.5), st, loc=(0, 0.15, 1.05), bevel=0.05)
    for sx in (-1, 1):
        for k in range(3):
            C.box(a, f"quoin {sx} {k}", (0.3, 0.3 if k % 2 else 0.42, 0.42), st,
                  loc=(sx * 1.08, -0.62 if k % 2 else -0.56, 0.55 + k * 0.45), bevel=0.04)
    C.slab(a, "mouth frame", gate_outline(1.7, 1.42, 1.0, 0.95, 0.25), 0.34, st, loc=(0, -0.84, 0.3), bevel=0.04)
    C.tube(a, "mouth brass", opening_path(1.0, 0.95, 0.25, -1.01, 0.0), 0, brass, section=(0.08, 0.12), loc=(0, 0, 0.3))
    C.box(a, "mouth glow", (1.04, 0.06, 0.96), amber, loc=(0, -0.69, 0.3 + 0.48), bevel=0.0)
    for k in range(7):
        x = -0.38 + k * 0.127 + rng.uniform(-0.03, 0.03)
        sit(C.rock(a, f"coal {k}", (0.2, 0.18, 0.14), amber if k % 3 == 1 else iron, loc=(x, -0.82 + rng.uniform(-0.05, 0.05),
                                                                                         0), detail=0, jag=0.25), 0.3)
    C.box(a, "hearth shelf", (1.7, 0.5, 0.14), st, loc=(0, -1.22, 0.62), bevel=0.03)
    C.box(a, "hearth brass", (1.74, 0.06, 0.16), brass, loc=(0, -1.47, 0.62), bevel=0.0)
    for sx in (-1, 1):
        C.wedge(a, f"corbel {sx}", (0.18, 0.42, 0.32), st, loc=(sx * 0.6, -1.22, 0.39), rot=(0, 0, 180), bevel=0.0)
    C.box(a, "hood", (2.42, 1.9, 0.24), st, loc=(0, 0.15, 1.9), bevel=0.04)
    C.box(a, "hood brass", (2.46, 1.94, 0.08), brass, loc=(0, 0.15, 1.8), bevel=0.01)
    sq_lathe(a, "chimney", [(0.82, 2.0), (0.5, 2.7), (0.48, 4.15), (0.58, 4.2), (0.58, 4.42), (0, 4.42)], st,
             loc=(0, 0.35, 0), bevel=0.03)
    C.box(a, "chimney band", (1.06, 1.06, 0.14), brass, loc=(0, 0.35, 3.2), bevel=0.0)
    sq_lathe(a, "chimney cap", [(0.64, 4.4), (0.64, 4.48), (0.32, 4.7), (0, 4.74)], iron, loc=(0, 0.35, 0), bevel=0.0)
    glyph(a, "chimney rune", amber, (0, 0.35 - 0.505, 3.65), 0.42, kind="anvil")
    # bellows on +X
    bx = 1.78
    tear = [(-0.48, 0.0)] + [(0.1 + 0.32 * math.cos(math.radians(t)), 0.32 * math.sin(math.radians(t)))
                             for t in range(-140, 141, 35)][::-1]
    tear = [tear[0]] + tear[1:]
    for z, s in ((0.8, 1.0), (1.08, 1.0)):
        C.slab(a, f"bellows board {z}", [(x * s, y * s) for x, y in tear], 0.05, wood, loc=(bx, 0, z), axis="Z",
               bevel=0.0)
    secs = []
    for k, z in enumerate((0.82, 0.88, 0.94, 1.0, 1.06)):
        s = 0.92 if k % 2 == 0 else 0.78
        secs.append((z, [(0.05 + (x - 0.05) * s, y * s) for x, y in tear]))
    C.emit(a, "bellows leather", C.bm_loft(secs), leather, C.xform((bx, 0, 0)), smooth=False)
    C.cylinder(a, "nozzle", 0.07, 0.42, iron, loc=(bx - 0.62, 0, 0.94), rot=(0, 90, 0), sides=8, radius_top=0.04,
               bevel=0.0)
    C.beam(a, "lever", (bx + 0.25, 0, 1.08), (bx + 0.78, 0, 1.42), 0.07, 0.07, wood, bevel=0.0)
    C.box(a, "stand top", (0.86, 0.6, 0.06), wood, loc=(bx, 0, 0.75), bevel=0.012)
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.box(a, f"stand leg {sx}{sy}", (0.08, 0.08, 0.74), wood, loc=(bx + sx * 0.33, sy * 0.24, 0.37), bevel=0.0)
    for k in range(4):
        sit(C.rock(a, f"coal heap {k}", (0.34, 0.3, 0.22), iron, loc=(-1.55 + 0.18 * (k % 2), -0.55 + 0.28 * k, 0),
                   detail=0, jag=0.3), 0.0)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-307
def build_stair(lib, loc):
    a = C.begin_asset(lib, "ENV-307", "Ironpeak carved stone stair", location=loc, max_tris=1500,
                      props={"eldoria_grid": "1 x 1 module footprint, rises 8 x 0.28 m = 2.24 m towards +Y"})
    st, sl, brass, amber, snow = I("stone"), I("slate"), I("brass"), I("amber_glow"), I("snow")
    L, n, rise = M, 8, 0.28
    run = (L - 0.56) / (n - 1)
    out = [(-L / 2, 0.0), (L / 2, 0.0), (L / 2, n * rise)]
    for i in range(n - 1, -1, -1):
        y = -L / 2 + i * run
        out += [(y, (i + 1) * rise), (y, i * rise)] if i > 0 else [(y, rise)]
    C.slab(a, "steps", out, L - 0.98, st, axis="X", bevel=0.03)
    for i in range(n):
        y = -L / 2 + i * run
        C.box(a, f"brass nosing {i}", (L - 0.96, 0.07, 0.07), brass, loc=(0, y + 0.034, (i + 1) * rise - 0.025), bevel=0.0)
    yl = L / 2 - 0.56
    for sx in (-1, 1):
        cheek = [(-L / 2 + 0.1, 0), (L / 2, 0), (L / 2, n * rise + 0.5), (yl, n * rise + 0.5), (-L / 2 + 0.1, rise + 0.8)]
        C.slab(a, f"cheek {sx}", cheek, 0.46, sl, loc=(sx * (L / 2 - 0.26), 0, 0), axis="X", bevel=0.03)
        z0, z1 = rise + 0.8 + 0.05, n * rise + 0.5 + 0.05
        C.beam(a, f"cheek coping {sx}", (sx * (L / 2 - 0.25), -L / 2 + 0.3, z0 - 0.07), (sx * (L / 2 - 0.25), yl, z1),
               0.5, 0.12, st, bevel=0.02)
        C.box(a, f"cheek coping top {sx}", (0.5, 0.56, 0.12), st, loc=(sx * (L / 2 - 0.25), yl + 0.28, z1 - 0.01),
              bevel=0.02)
        C.beam(a, f"cheek brass {sx}", (sx * (L / 2 - 0.08), -L / 2 + 0.3, z0 - 0.01), (sx * (L / 2 - 0.08), yl, z1 + 0.06),
               0.1, 0.05, brass, bevel=0.0)
        C.box(a, f"cheek brass top {sx}", (0.1, 0.56, 0.05), brass, loc=(sx * (L / 2 - 0.08), yl + 0.28, z1 + 0.06),
              bevel=0.0)
        nx, ny = sx * (L / 2 - 0.4), -L / 2 + 0.4
        sq_lathe(a, f"newel {sx}", [(0.34, 0), (0.34, 1.25), (0.4, 1.25), (0.4, 1.4), (0, 1.66)], sl,
                 loc=(nx, ny, 0), bevel=0.03)
        C.box(a, f"newel band {sx}", (0.74, 0.74, 0.12), brass, loc=(nx, ny, 1.12), bevel=0.012)
        glyph(a, f"newel rune {sx}", amber, (nx, ny - 0.34, 0.62), 0.42, kind="tiwaz" if sx < 0 else "algiz",
              depth=0.03)
        glyph(a, f"cheek rune {sx}", amber, (sx * (L / 2 - 0.03), 0.6, 1.2), 0.5, normal=(sx, 0, 0), kind="hammer", depth=0.03)
        C.lathe(a, f"newel snow {sx}", [(0, 1.38), (0.34, 1.38), (0.3, 1.5), (0.12, 1.66), (0, 1.69)], snow,
                loc=(nx, ny, 0), sides=6)
    rng = a.rng
    for k, (i, sx) in enumerate(((1, -1), (4, 1), (6, -1))):
        y = -L / 2 + i * run + run * 0.6
        sit(C.rock(a, f"snow drift {k}", (0.62, run * 0.85, 0.18), snow, loc=(sx * 1.5, y, 0), detail=0, jag=0.12,
                   rot=(0, 0, rng.uniform(-10, 10))), (i + 1) * rise - 0.02)
    return C.finish_asset(a, join="material")


# ------------------------------------------------------------------ ENV-308
def pine_tier(r, h, n, rng, droop=0.16):
    bm = bmesh.new()
    ph = rng.uniform(0, math.pi)
    ang = [ph + math.pi * i / n for i in range(2 * n)]
    jit = [rng.uniform(0.93, 1.07) for _ in range(2 * n)]
    inner = [bm.verts.new((0.42 * r * math.cos(t), 0.42 * r * math.sin(t), -0.05)) for t in ang]
    outer = [bm.verts.new(((r * jit[i] if i % 2 == 0 else 0.74 * r) * math.cos(t),
                           (r * jit[i] if i % 2 == 0 else 0.74 * r) * math.sin(t),
                           -droop if i % 2 == 0 else 0.06)) for i, t in enumerate(ang)]
    mid = [bm.verts.new(((0.46 if i % 2 == 0 else 0.38) * r * math.cos(t), (0.46 if i % 2 == 0 else 0.38) * r * math.sin(t),
                         0.45 * h)) for i, t in enumerate(ang)]
    apex = [bm.verts.new((0, 0, h))]
    bridge(bm, [inner, outer, mid, apex], cap_start=True, cap_end=False)
    return bm


def pine_snow(r, h, n, rng):
    bm = bmesh.new()
    ph = rng.uniform(0, math.pi)
    ang = [ph + math.pi * i / n for i in range(2 * n)]
    inner = [bm.verts.new((0.46 * r * math.cos(t), 0.46 * r * math.sin(t), 0.3 * h)) for t in ang]
    edge = []
    for i, t in enumerate(ang):
        rr = (0.66 if i % 2 == 0 else 0.56) * r * rng.uniform(0.96, 1.04)
        z = (0.21 if i % 2 == 0 else 0.31) * h + 0.06
        edge.append(bm.verts.new((rr * math.cos(t), rr * math.sin(t), z)))
    apex = [bm.verts.new((0, 0, h + 0.06))]
    bridge(bm, [inner, edge, apex], cap_start=True, cap_end=False)
    return bm


def build_pine(lib, loc):
    a = C.begin_asset(lib, "ENV-308", "Ironpeak snowy pine tree", location=loc, max_tris=1500)
    wood, snow, sl = I("wood"), I("snow"), I("slate")
    pine, shade = pine_mats()
    rng = a.rng
    C.lathe(a, "trunk", [(0.3, 0), (0.22, 0.3), (0.17, 1.2), (0.08, 6.4), (0, 7.0)], wood, sides=7)
    tiers = [(1.05, 2.05, 1.9, 9), (2.25, 1.72, 1.7, 9), (3.35, 1.38, 1.5, 8), (4.35, 1.04, 1.35, 7), (5.25, 0.68, 1.7, 6)]
    for k, (z0, r, h, n) in enumerate(tiers):
        o = C.emit(a, f"tier {k}", pine_tier(r, h, n, rng), [pine, shade], C.xform((0, 0, z0)), smooth=False)
        for p in o.data.polygons:
            p.material_index = 1 if p.normal.z < -0.2 else 0
        C.emit(a, f"tier snow {k}", pine_snow(r, h, n, rng), snow, C.xform((0, 0, z0)), smooth=False)
    for k in range(4):
        t = math.radians(20 + 90 * k + rng.uniform(-15, 15))
        C.tube(a, f"root {k}", [(0.1 * math.cos(t), 0.1 * math.sin(t), 0.35), (0.34 * math.cos(t), 0.34 * math.sin(t), 0.08),
                                (0.5 * math.cos(t), 0.5 * math.sin(t), 0.0)], [0.12, 0.08, 0.0], wood, sides=5)
    sit(C.rock(a, "snow mound", (1.5, 1.3, 0.32), snow, detail=1, jag=0.12), 0.0)
    for k, (x, y, s) in enumerate(((0.75, -0.45, 0.55), (-0.65, 0.5, 0.42))):
        sit(C.rock(a, f"rock {k}", (s * 1.2, s, s * 0.8), sl, loc=(x, y, 0), detail=0, jag=0.25), 0.0)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-309
def build_timber(lib, loc):
    a = C.begin_asset(lib, "ENV-309", "Ironpeak mine timber support frame", location=loc, max_tris=1500,
                      props={"eldoria_grid": "clear width 2.7 m fits the ENV-304 track and ENV-305 cart"})
    wood, iron, brass, amber, st = I("wood"), I("iron"), I("brass"), I("amber_glow"), I("stone")
    rng = a.rng
    for sx in (-1, 1):
        sit(C.rock(a, f"footing {sx}", (0.66, 0.62, 0.3), st, loc=(sx * 1.5, 0, 0), detail=0, jag=0.12), 0.0)
        C.plank(a, f"post {sx}", 3.0, 0.32, 0.32, wood, loc=(sx * 1.5, 0, 1.72), rot=(0, 90, 0), jitter=0.015,
                bevel=0.025)
        C.beam(a, f"knee brace {sx}", (sx * 1.48, 0, 2.25), (sx * 0.78, 0, 3.26), 0.22, 0.22, wood, bevel=0.02)
        C.box(a, f"post strap {sx}", (0.38, 0.38, 0.1), iron, loc=(sx * 1.5, 0, 2.95), bevel=0.01)
        C.box(a, f"post strap low {sx}", (0.38, 0.38, 0.1), iron, loc=(sx * 1.5, 0, 0.55), bevel=0.01)
        C.box(a, f"header strap {sx}", (0.1, 0.42, 0.42), iron, loc=(sx * 1.2, 0, 3.39), bevel=0.01)
        C.box(a, f"brace plate {sx}", (0.36, 0.26, 0.2), iron, loc=(sx * 1.47, 0, 2.3), rot=(0, sx * 35, 0), bevel=0.01)
        C.wedge(a, f"wedge {sx}", (0.24, 0.12, 0.2), wood, loc=(sx * 1.5, -0.22, 3.12), bevel=0.01)
    C.plank(a, "header", 3.9, 0.36, 0.38, wood, loc=(0, 0, 3.39), jitter=0.012, bevel=0.025)
    for i in range(6):
        x = -1.6 + i * 0.64
        C.plank(a, f"lagging {i}", 1.4, 0.3, 0.08, wood, loc=(x, 0, 3.615), rot=(0, 0, 90 + rng.uniform(-4, 4)),
                jitter=0.01, bevel=0.012)
    for sx in (-1, 1):
        glyph(a, f"header rune {sx}", amber, (sx * 0.85, -0.18, 3.39), 0.24, kind="ingwaz" if sx < 0 else "tiwaz",
              depth=0.025)
    C.beam(a, "lantern rod", (0, 0, 3.22), (0, 0, 2.74), 0.03, 0.03, iron, bevel=0.0)
    C.torus(a, "lantern hook", 0.045, 0.012, iron, loc=(0, 0, 2.72), rot=(90, 0, 0), seg=8, rseg=4)
    C.lathe(a, "lantern cap", [(0, 2.64), (0.15, 2.64), (0.15, 2.68), (0.05, 2.78), (0, 2.8)], brass, sides=4)
    C.box(a, "lantern glow", (0.16, 0.16, 0.24), amber, loc=(0, 0, 2.52), bevel=0.01)
    for mx in (-1, 1):
        for my in (-1, 1):
            C.box(a, f"lantern post {mx}{my}", (0.025, 0.025, 0.28), iron, loc=(mx * 0.09, my * 0.09, 2.52), bevel=0.0)
    C.box(a, "lantern base", (0.22, 0.22, 0.05), iron, loc=(0, 0, 2.38), bevel=0.0)
    C.lathe(a, "lantern finial", [(0, 2.25), (0.04, 2.3), (0.07, 2.37), (0, 2.37)], brass, sides=4)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-310
def build_statue(lib, loc):
    a = C.begin_asset(lib, "ENV-310", "Ironpeak dwarven king statue pillar", location=loc, max_tris=3000,
                      props={"eldoria_budget": "hero prop"})
    st, dk, brass, amber, snow, hair = I("stone"), I("slate_dark"), I("brass"), I("amber_glow"), I("snow"), I("slate")
    sq_lathe(a, "pedestal", [(0.95, 0), (0.95, 0.25), (0.82, 0.3), (0.82, 0.42), (0.7, 0.46), (0.7, 1.32), (0.82, 1.36),
                             (0.82, 1.6), (0, 1.6)], dk, bevel=0.03)
    for z in (0.56, 1.24):
        C.box(a, f"pedestal band {z}", (1.48, 1.48, 0.1), brass, loc=(0, 0, z), bevel=0.012)
    C.slab(a, "plaque", [(-0.42, 0.68), (0.42, 0.68), (0.42, 1.04), (0.3, 1.14), (-0.3, 1.14), (-0.42, 1.04)], 0.06, brass,
           loc=(0, -0.71, 0), bevel=0.01)
    glyph(a, "plaque rune", amber, (0, -0.74, 0.9), 0.32, kind="hammer", depth=0.025)
    for sx in (-1, 1):
        glyph(a, f"side rune {sx}", amber, (sx * 0.7, 0, 0.9), 0.4, normal=(sx, 0, 0), kind="anvil", depth=0.025)
    Z = 1.6
    oct_lathe(a, "statue plinth", [(0.86, Z - 0.02), (0.86, Z + 0.12), (0, Z + 0.12)], st, bevel=0.02)
    Z += 0.12
    for sx in (-1, 1):
        C.box(a, f"boot {sx}", (0.3, 0.5, 0.26), st, loc=(sx * 0.3, -0.2, Z + 0.13), bevel=0.05)
        C.cylinder(a, f"leg {sx}", 0.17, 0.5, st, loc=(sx * 0.28, -0.08, Z + 0.45), sides=8, bevel=0.0)
    oct_lathe(a, "tunic skirt", [(0.64, Z + 0.38), (0.66, Z + 0.42), (0.54, Z + 0.98), (0, Z + 0.98)], st, bevel=0.0)
    secs = []
    for z, rx, ry in ((0.9, 0.52, 0.38), (1.3, 0.6, 0.44), (1.62, 0.63, 0.45), (1.84, 0.52, 0.38), (1.96, 0.24, 0.2)):
        secs.append((Z + z, ring_pts(rx, ry, 10, a0=math.pi / 10)))
    C.loft(a, "torso", secs, st, smooth=True)
    C.tube(a, "belt", [(0.56 * math.cos(t), 0.42 * math.sin(t), Z + 0.97) for t in
                       [2 * math.pi * i / 12 for i in range(12)]], 0, brass, closed=True, section=(0.07, 0.15))
    C.box(a, "buckle", (0.3, 0.08, 0.22), brass, loc=(0, -0.43, Z + 0.97), bevel=0.02)
    glyph(a, "buckle rune", amber, (0, -0.47, Z + 0.97), 0.16, kind="anvil", depth=0.02)
    # head and helm
    hz = Z - 0.02
    C.lathe(a, "head", [(0, hz + 1.9), (0.23, hz + 1.93), (0.31, hz + 2.08), (0.3, hz + 2.28), (0.2, hz + 2.4),
                        (0, hz + 2.44)], st, loc=(0, -0.05, 0), sides=8)
    C.lathe(a, "helm", [(0.34, hz + 2.2), (0.37, hz + 2.24), (0.34, hz + 2.3), (0.31, hz + 2.44), (0.19, hz + 2.58),
                        (0, hz + 2.64)], st, loc=(0, -0.05, 0), sides=10)
    C.torus(a, "crown band", 0.355, 0.045, brass, loc=(0, -0.05, hz + 2.27), seg=10, rseg=4)
    for k in range(5):
        t = math.radians(-90 + 72 * k)
        C.gem(a, f"crown point {k}", 0.07, 0.2, 0.03, brass, loc=(0.34 * math.cos(t), -0.05 + 0.34 * math.sin(t), hz + 2.38),
              rot=(-math.sin(t) * 18, math.cos(t) * 18, 0))
    C.lathe(a, "helm snow", [(0, hz + 2.5), (0.22, hz + 2.5), (0.19, hz + 2.58), (0.09, hz + 2.66), (0, hz + 2.68)], snow,
            loc=(0, -0.05, 0), sides=7)
    C.slab(a, "nose", [(-0.07, hz + 2.02), (0.07, hz + 2.02), (0.0, hz + 2.2)], 0.14, st, loc=(0, -0.34, 0), bevel=0.01)
    C.box(a, "brow", (0.48, 0.12, 0.09), hair, loc=(0, -0.31, hz + 2.2), bevel=0.02)
    for sx in (-1, 1):
        C.box(a, f"eye {sx}", (0.09, 0.04, 0.04), dk, loc=(sx * 0.11, -0.325, hz + 2.14), bevel=0.0)
    C.tube(a, "moustache", [(-0.33, -0.3, hz + 1.94), (-0.15, -0.37, hz + 2.01), (0.0, -0.38, hz + 2.03),
                            (0.15, -0.37, hz + 2.01), (0.33, -0.3, hz + 1.94)], [0.0, 0.06, 0.065, 0.06, 0.0], hair,
           sides=6)
    beard = [(hz + 2.1, 0.31, 0.15, -0.2), (hz + 1.8, 0.37, 0.17, -0.38), (hz + 1.5, 0.33, 0.15, -0.5),
             (hz + 1.25, 0.2, 0.11, -0.56)]
    secs = [(z, ring_pts(rx, ry, 10, cy=cy, a0=math.pi / 10)) for z, rx, ry, cy in beard] + [(hz + 1.08, [(0.0, -0.57)])]
    C.loft(a, "beard", secs, hair, smooth=True)
    for sx in (-1, 1):
        pts = [(sx * 0.27, -0.46, Z + 1.55), (sx * 0.3, -0.52, Z + 1.1), (sx * 0.3, -0.53, Z + 0.78)]
        C.tube(a, f"braid {sx}", pts, [0.075, 0.065, 0.0], hair, sides=6)
        C.torus(a, f"braid clasp {sx}", 0.07, 0.025, brass, loc=(sx * 0.3, -0.52, Z + 1.06), seg=8, rseg=4)
        C.tube(a, f"arm {sx}", [(sx * 0.6, -0.04, Z + 1.78), (sx * 0.62, -0.3, Z + 1.36), (sx * 0.2, -0.66, Z + 1.24)],
               [0.15, 0.13, 0.11], st, sides=8)
        C.lathe(a, f"pauldron {sx}", [(0.27, -0.06), (0.26, 0.06), (0.18, 0.17), (0, 0.21)], st,
                loc=(sx * 0.6, -0.04, Z + 1.74), rot=(0, sx * 28, 0), sides=8)
        C.torus(a, f"pauldron rim {sx}", 0.265, 0.03, brass, loc=(sx * 0.6, -0.04, Z + 1.74), rot=(0, sx * 28, 0), seg=10,
                rseg=4)
        C.lathe(a, f"pauldron snow {sx}", [(0, 0.15), (0.14, 0.15), (0.1, 0.22), (0, 0.24)], snow,
                loc=(sx * 0.62, -0.04, Z + 1.74), rot=(0, sx * 28, 0), sides=6)
        C.box(a, f"fist {sx}", (0.2, 0.22, 0.18), st, loc=(sx * 0.1, -0.68, Z + 1.24), bevel=0.04)
    C.cylinder(a, "haft", 0.05, 1.12, st, loc=(0, -0.68, Z + 0.3 + 0.56), sides=8, bevel=0.0)
    C.lathe(a, "pommel", [(0, Z + 1.32), (0.07, Z + 1.34), (0.08, Z + 1.4), (0, Z + 1.45)], brass, loc=(0, -0.68, 0), sides=6)
    C.box(a, "hammer head", (0.62, 0.34, 0.3), st, loc=(0, -0.66, Z + 0.15), bevel=0.04)
    for sx in (-1, 1):
        C.box(a, f"hammer band {sx}", (0.08, 0.38, 0.34), brass, loc=(sx * 0.21, -0.66, Z + 0.15), bevel=0.0)
        C.box(a, f"hammer face {sx}", (0.06, 0.38, 0.34), st, loc=(sx * 0.33, -0.66, Z + 0.15), bevel=0.03)
    glyph(a, "hammer rune", amber, (0, -0.83, Z + 0.15), 0.2, kind="tiwaz", depth=0.02)
    C.banner(a, "cape", 1.2, 1.55, st, loc=(0, 0.38, Z + 1.88), rot=(0, 0, 0), tail="flat", thickness=0.08, wave=0.05,
             columns=6)
    rng = a.rng
    for k, (x, y) in enumerate(((0.72, -0.72), (-0.75, 0.7), (-0.7, -0.74))):
        sit(C.rock(a, f"pedestal snow {k}", (0.46, 0.4, 0.16), snow, loc=(x, y, 0), detail=0, jag=0.12,
                   rot=(0, 0, rng.uniform(0, 90))), 0.25 - 0.03)
    return C.finish_asset(a, join="material", recenter=True)


BUILDERS = [build_fortress, build_hall_door, build_brazier, build_rail, build_cart, build_forge, build_stair, build_pine,
            build_timber, build_statue]


def run(library):
    for i, fn in enumerate(BUILDERS):
        stats = fn(library, C.grid_position(i, columns=5, spacing=20.0))
        print(f"BUILT {stats.get('id')} {stats['collection']}: {stats.get('tris')} tris, ok={stats['ok']} "
              f"{stats['issues']}")
    out = os.environ.get("IRONPEAK_STATS")
    if out:
        res = C.check_library(library)
        Path(out).write_text(json.dumps([{k: r.get(k) for k in ("id", "collection", "tris", "dims", "materials", "ok",
                                                                 "issues")} for r in res], indent=1), encoding="utf-8")


if __name__ == "__main__":
    C.main(run, BLEND_NAME)
