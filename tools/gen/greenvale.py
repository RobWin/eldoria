"""Greenvale (human world) asset kit: ENV-101..110, built from code.

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/greenvale.py -- assets/source \
    [--previews assets/previews/greenvale-kit] [--fbx <dir>] [--spec assets/specs/greenvale-kit.json]

Writes assets/source/eldoria-greenvale-kit.blend (refuses to overwrite) via the
frozen tools/gen/common.py API. --spec (handled here, not by common.main) writes
the kit spec from the measured QA results. Validate with tools/gen/validate_kit.py.

Style after docs/WORLD-DESIGN.md (Greenvale row): chunky bevelled shapes, matte
painted colours, warm oak, mossy stone, steel-blue banners with a brass lion.
Modular pieces (hedge, fieldstone wall, keep tower) are exactly one 4.48 m
module along X. The keep joins the castle curtain wall (ENV-009: 1.12 m thick,
walkway z = 4.48 m, parapet top about 6.02 m) on its +/-X faces. Every asset is
deterministic: all randomness comes from common.asset_rng(<ID>).
"""
import json
import math
import sys

sys.dont_write_bytecode = True

from pathlib import Path  # noqa: E402

import bmesh  # noqa: E402,F401
import bpy  # noqa: E402,F401
from mathutils import Matrix, Vector, noise  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import upgrade_existing as U  # noqa: E402  (lion_crest, arch_outline; import has no side effects)

BLEND_NAME = "eldoria-greenvale-kit.blend"
M = C.MODULE
ST = C.STUD
WALL_T = 4 * ST   # curtain wall thickness 1.12 m (ENV-009)
WALL_H = M        # walkway height 4.48 m


def G(k):
    return C.pmat("greenvale", k)


def X(name, color, rough=0.8):
    return C.material(f"Greenvale | {name}", color, rough)


def props(cid, extra=None):
    p = {"eldoria_world": "greenvale", "provenance": "procedural", "eldoria_seed": f"common.asset_rng('{cid}')"}
    p.update(extra or {})
    return p


# ------------------------------------------------------------------ helpers
def bx(a, name, size, mat, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.03, segments=1):
    """C.box with the bevel clamped to the part size (avoids degenerate faces)."""
    bevel = min(bevel, 0.3 * min(size))
    return C.box(a, name, size, mat, loc, rot, bevel=bevel if bevel > 0.004 else 0.0, segments=segments)


def sit(obj, z=0.0):
    lo = min(v.co.z for v in obj.data.vertices)
    obj.data.transform(Matrix.Translation((0, 0, z - lo)))
    return obj


def top_z(obj):
    return max(v.co.z for v in obj.data.vertices)


def clamp_x(obj, half):
    for v in obj.data.vertices:
        v.co.x = max(-half, min(half, v.co.x))
    obj.data.update()


def tint(obj, up_idx=None, down_idx=None, up=0.55, down=-0.3):
    """Painted two/three-tone look: faces by normal direction."""
    for p in obj.data.polygons:
        if up_idx is not None and p.normal.z > up:
            p.material_index = up_idx
        elif down_idx is not None and p.normal.z < down:
            p.material_index = down_idx
        else:
            p.material_index = 0


def tuft(a, name, x, y, mat, h=0.32, z=0.012):
    """Three leaning grass blades (3-sided cones); z keeps the lean above ground."""
    r = a.rng
    for k in range(3):
        ang = math.radians(k * 120 + r.uniform(-25, 25))
        lean = r.uniform(12, 24)
        C.lathe(a, f"{name} {k}", [(0.035, 0.0), (0.0, h * r.uniform(0.75, 1.1))], mat,
                loc=(x + 0.03 * math.cos(ang), y + 0.03 * math.sin(ang), z),
                rot=(-lean * math.sin(ang), lean * math.cos(ang), 0), sides=3)


def bm_grid_box(size, n):
    """Closed box subdivided into an nx x ny x nz surface grid (shared verts)."""
    sx, sy, sz = size
    nx, ny, nz = n
    bm = bmesh.new()
    cache = {}

    def V(i, j, k):
        v = cache.get((i, j, k))
        if v is None:
            v = bm.verts.new((-sx / 2 + sx * i / nx, -sy / 2 + sy * j / ny, -sz / 2 + sz * k / nz))
            cache[(i, j, k)] = v
        return v

    for k in (0, nz):
        for i in range(nx):
            for j in range(ny):
                bm.faces.new((V(i, j, k), V(i + 1, j, k), V(i + 1, j + 1, k), V(i, j + 1, k)))
    for j in (0, ny):
        for i in range(nx):
            for k in range(nz):
                bm.faces.new((V(i, j, k), V(i + 1, j, k), V(i + 1, j, k + 1), V(i, j, k + 1)))
    for i in (0, nx):
        for j in range(ny):
            for k in range(nz):
                bm.faces.new((V(i, j, k), V(i, j + 1, k), V(i, j + 1, k + 1), V(i, j, k + 1)))
    return bm


def fill_widths(rng, total, lo, hi):
    widths = []
    while sum(widths) < total:
        widths.append(rng.uniform(lo, hi))
    s = total / sum(widths)
    return [w * s for w in widths]


def window(a, tag, x, y, z, s, frame, pane, shut=None, w=0.9, h=0.95, axis="Y"):
    """Framed window on a wall face at (x, y); s = outward sign along the axis."""
    def P(u, d, zz):
        return (x + u, y + s * d, zz) if axis == "Y" else (x + s * d, y + u, zz)

    def S(su, sd, sz):
        return (su, sd, sz) if axis == "Y" else (sd, su, sz)

    bx(a, f"{tag} frame", S(w + 0.2, 0.1, h + 0.2), frame, loc=P(0, 0.02, z), bevel=0)
    bx(a, f"{tag} pane", S(w, 0.1, h), pane, loc=P(0, 0.045, z), bevel=0)
    bx(a, f"{tag} mullion v", S(0.07, 0.06, h), frame, loc=P(0, 0.1, z), bevel=0)
    bx(a, f"{tag} mullion h", S(w, 0.06, 0.07), frame, loc=P(0, 0.1, z), bevel=0)
    bx(a, f"{tag} sill", S(w + 0.34, 0.2, 0.08), frame, loc=P(0, 0.08, z - h / 2 - 0.12), bevel=0.02)
    if shut is not None:
        for k in (-1, 1):
            bx(a, f"{tag} shutter {k}", S(0.42, 0.06, h + 0.04), shut, loc=P(k * (w / 2 + 0.31), 0.02, z), bevel=0)


# ------------------------------------------------------------------ ENV-101 hedge
def build_hedge(lib, loc):
    a = C.begin_asset(lib, "ENV-101", "Greenvale hedge segment", location=loc, max_tris=1500,
                      props=props("ENV-101", {"eldoria_xy_tol": 0.3, "roblox_import":
                                  "FBX per module; 1 module (16 studs) along X; snaps end to end."}))
    st, dk, leaf, light, shade, moss = G("stone"), G("stone_dark"), G("leaf"), G("leaf_light"), G("leaf_shade"), G("moss")
    L = M
    rng = a.rng
    bx(a, "footing", (L, 1.16, 0.22), dk, loc=(0, 0, 0.11), bevel=0.04)
    x = -L / 2
    for i, w in enumerate(fill_widths(rng, L, 0.5, 0.85)):
        h = rng.uniform(0.28, 0.34)
        bx(a, f"base stone {i}", (w - 0.04, 1.04 + rng.uniform(-0.03, 0.03), h), st, loc=(x + w / 2, 0, 0.2 + h / 2),
           bevel=0.045)
        x += w
    sx, sy, sz = L, 0.94, 1.22
    bm = bm_grid_box((sx, sy, sz), (16, 3, 4))
    off = Vector((101.3, 7.1, 3.7))
    for v in bm.verts:
        uy, uz = v.co.y / (sy / 2), v.co.z / (sz / 2)
        if uz > -0.99:
            if uz > 0:
                v.co.z -= sz / 2 * 0.2 * abs(uy) ** 3 * uz
                v.co.y *= 1 - 0.12 * uz ** 4
            d = Vector((0.0, uy, max(0.0, uz) * 0.9))
            if d.length > 1e-6:
                d.normalize()
                amp = 0.07 * noise.noise(v.co * 2.4 + off) + 0.03 * noise.noise(v.co * 6.3 + off)
                v.co += d * amp
        v.co.x = max(-sx / 2, min(sx / 2, v.co.x))
    o = C.emit(a, "hedge", bm, [leaf, light, shade], C.xform((0, 0, 0.5 + sz / 2)), smooth=False)
    tint(o, 1, 2, up=0.6, down=-0.35)
    for i in range(3):
        xm = rng.uniform(-1.8, 1.8)
        sy_ = rng.choice((-1, 1))
        m = C.rock(a, f"moss {i}", (rng.uniform(0.45, 0.7), 0.3, 0.1), moss, loc=(xm, sy_ * 0.47, 0), detail=0, jag=0.25)
        sit(m, 0.46)
    for i in range(6):
        tuft(a, f"tuft {i}", rng.uniform(-2.0, 2.0), (-1 if i % 2 else 1) * 0.6, leaf, h=0.28)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-102 flowering bush
def build_bush(lib, loc):
    a = C.begin_asset(lib, "ENV-102", "Greenvale flowering bush cluster", location=loc, max_tris=1500, props=props("ENV-102"))
    leaf, light, shade = G("leaf"), G("leaf_light"), G("leaf_shade")
    pink, white, yellow = X("blossom pink", "#E27A9C"), X("blossom white", "#F4EFE4"), G("thatch")
    clumps = [((0.0, 0.05), 0.95, 3, leaf, 0.0), ((0.88, 0.25), 0.68, 2, light, 0.0), ((-0.84, 0.2), 0.7, 2, light, 0.0),
              ((0.1, -0.62), 0.55, 2, leaf, 0.0), ((0.12, 0.12), 0.62, 1, light, 0.62)]
    objs = []
    for i, ((x, y), r, lobes, mat, z0) in enumerate(clumps):
        o = C.foliage(a, f"clump {i}", r, mat, loc=(x, y, 0), lobes=lobes, shade_mat=shade, squash=0.95, jag=0.2)
        sit(o, z0)
        zs = [v.co.z for v in o.data.vertices]
        objs.append((o, Vector((x, y, (min(zs) + max(zs)) / 2)), r))
    rng = a.rng
    cands = []
    for o, c, r in objs:
        for p in o.data.polygons:
            n, ctr = p.normal.copy(), p.center.copy()
            d = ctr - c
            if n.z < -0.05 or ctr.z < 0.3 or d.length < 0.55 * r or d.normalized().dot(n) < 0.45:
                continue
            if any(o2 is not o and (ctr - c2).length < 0.85 * r2 for o2, c2, r2 in objs):
                continue
            cands.append((ctr, n))
    rng.shuffle(cands)
    picked = []
    for ctr, n in cands:
        if all((ctr - p).length > 0.24 for p, _ in picked):
            picked.append((ctr, n))
        if len(picked) >= 26:
            break
    for i, (ctr, n) in enumerate(picked):
        e = n.to_track_quat("Z", "Y").to_euler("XYZ")
        mat = (pink, pink, white, pink, yellow)[i % 5]
        C.gem(a, f"blossom {i}", 0.1, 0.045, 0.015, mat, loc=tuple(ctr + n * 0.012),
              rot=tuple(math.degrees(v) for v in e), sides=5)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-103 market stall
def build_stall(lib, loc):
    a = C.begin_asset(lib, "ENV-103", "Greenvale market stall", location=loc, max_tris=1500, props=props("ENV-103"))
    oak, dark, blue, cream, red, leaf = G("oak"), G("oak_dark"), G("steel_blue"), G("plaster"), G("roof_red"), G("leaf")
    rng = a.rng
    PX, PYF, PYB, ZF, ZB = 1.4, -0.8, 0.8, 2.05, 2.45
    slope = (ZB - ZF) / (PYB - PYF)

    def zl(y):
        return ZF + (y - PYF) * slope

    for sx in (-1, 1):
        bx(a, f"front post {sx}", (0.14, 0.14, ZF), dark, loc=(sx * PX, PYF, ZF / 2), bevel=0.02)
        bx(a, f"rear post {sx}", (0.14, 0.14, ZB), dark, loc=(sx * PX, PYB, ZB / 2), bevel=0.02)
        C.beam(a, f"side rail {sx}", (sx * PX, PYF - 0.07, ZF - 0.08), (sx * PX, PYB + 0.07, ZB - 0.08), 0.1, 0.12, dark,
               bevel=0.0)
    bx(a, "front beam", (2 * PX + 0.14, 0.1, 0.12), dark, loc=(0, PYF, ZF - 0.08), bevel=0)
    bx(a, "rear beam", (2 * PX + 0.14, 0.1, 0.12), dark, loc=(0, PYB, ZB - 0.08), bevel=0)
    n, W = 8, 3.2
    y0, y1 = PYB + 0.15, PYF - 0.45
    for i in range(n):
        x = -W / 2 + W * (i + 0.5) / n
        mat = blue if i % 2 == 0 else cream
        dz = 0.01 * (-1) ** i
        C.beam(a, f"awning {i}", (x, y0, zl(y0) + 0.015 + dz), (x, y1, zl(y1) + 0.015 + dz), W / n, 0.05, mat, bevel=0.0)
        C.banner(a, f"valance {i}", W / n, 0.26, cream if i % 2 == 0 else blue, loc=(x, y1, zl(y1) + 0.02 + dz),
                 tail="point", thickness=0.03, wave=0.0, columns=2)
    # counter
    bx(a, "counter body", (2.6, 0.55, 0.78), dark, loc=(0, -0.42, 0.39), bevel=0.03)
    for i in range(8):
        bx(a, f"counter plank {i}", (0.31, 0.06, 0.74 + rng.uniform(-0.02, 0.0)), oak,
           loc=(-1.3 + 0.325 * (i + 0.5), -0.71, 0.4), bevel=0)
    bx(a, "counter top", (2.84, 0.78, 0.08), oak, loc=(0, -0.42, 0.82), bevel=0.02)
    for sx in (-1, 1):
        bx(a, f"tray {sx}", (0.62, 0.42, 0.12), oak, loc=(sx * 0.78, -0.45, 0.92), bevel=0.02)
    for i in range(6):
        ap = C.rock(a, f"apple {i}", (0.13, 0.13, 0.12), red, loc=(-0.98 + (i % 3) * 0.2, -0.55 + (i // 3) * 0.2, 0),
                    detail=0, jag=0.1)
        sit(ap, 0.97)
    for i in range(3):
        cb = C.foliage(a, f"cabbage {i}", 0.12, leaf, loc=(0.6 + i * 0.18, -0.45 + (0.06 if i % 2 else -0.06), 0),
                       lobes=1, detail=0, squash=0.85, jag=0.2)
        sit(cb, 0.96)
    for k in range(2):
        C.cylinder(a, f"cloth roll {k}", 0.075, 0.55, (blue, cream)[k], loc=(0, -0.48 + 0.15 * k, 0.935), rot=(0, 90, 8),
                   sides=8, bevel=0.0)
    # crates and sack
    for k, (x, y, z, s, rz) in enumerate(((1.9, -0.35, 0.0, 0.56, 0.0), (1.88, -0.3, 0.5, 0.46, 12.0))):
        h = s * 0.9
        bx(a, f"crate {k}", (s, s, h), oak, loc=(x, y, z + h / 2), rot=(0, 0, rz), bevel=0.03)
        for zz in (0.18, 0.78):
            bx(a, f"crate band {k}{zz}", (s + 0.02, s + 0.02, 0.06), dark, loc=(x, y, z + h * zz), rot=(0, 0, rz), bevel=0)
    for i in range(4):
        ap = C.rock(a, f"crate apple {i}", (0.13, 0.13, 0.12), red,
                    loc=(1.8 + (i % 2) * 0.18, -0.38 + (i // 2) * 0.18, 0), detail=0, jag=0.1)
        sit(ap, 0.5 + 0.46 * 0.9 - 0.04)
    sack = C.rock(a, "sack", (0.44, 0.4, 0.62), cream, loc=(-1.85, -0.4, 0), detail=1, jag=0.1)
    sit(sack, 0.0)
    C.lathe(a, "sack tie", [(0.0, top_z(sack) - 0.08), (0.07, top_z(sack) - 0.06), (0.05, top_z(sack) + 0.06),
                            (0.0, top_z(sack) + 0.08)], dark, loc=(-1.85, -0.4, 0), sides=6)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-104 lion banner standard
def build_standard(lib, loc):
    a = C.begin_asset(lib, "ENV-104", "Greenvale lion banner standard", location=loc, max_tris=1500, props=props("ENV-104"))
    st, dk, blue, brass, iron = G("stone"), G("oak_dark"), G("steel_blue"), G("brass"), G("iron")
    bx(a, "base", (0.84, 0.84, 0.24), st, loc=(0, 0, 0.12), bevel=0.05)
    bx(a, "base step", (0.56, 0.56, 0.2), st, loc=(0, 0, 0.34), bevel=0.04)
    C.cylinder(a, "collar", 0.11, 0.22, iron, loc=(0, 0, 0.55), sides=8, bevel=0.015)
    C.lathe(a, "pole", [(0.07, 0.4), (0.065, 2.0), (0.055, 3.45), (0.0, 3.5)], dk, sides=8)
    C.cylinder(a, "pole ring", 0.08, 0.06, brass, loc=(0, 0, 0.7), sides=8, bevel=0.0)
    bx(a, "crossbar", (1.24, 0.09, 0.09), dk, loc=(0, -0.1, 3.1), bevel=0.015)
    for sx in (-1, 1):
        C.gem(a, f"bar cap {sx}", 0.06, 0.07, 0.03, brass, loc=(sx * 0.64, -0.1, 3.1), rot=(0, sx * 90, 0))
        C.tube(a, f"tassel cord {sx}", [(sx * 0.57, -0.1, 3.08), (sx * 0.585, -0.12, 2.9), (sx * 0.6, -0.13, 2.72)], 0.012,
               brass, sides=4)
        C.lathe(a, f"tassel {sx}", [(0.0, 2.52), (0.05, 2.55), (0.035, 2.7), (0.0, 2.75)], brass,
                loc=(sx * 0.6, -0.13, 0), sides=6)
    C.lathe(a, "finial", [(0.0, 3.44), (0.06, 3.47), (0.085, 3.62), (0.0, 3.98)], brass, sides=6)
    C.banner(a, "banner", 1.0, 1.9, blue, loc=(0, -0.14, 3.09), tail="swallow", thickness=0.03, wave=0.0, columns=6)
    bx(a, "banner trim top", (1.0, 0.02, 0.05), brass, loc=(0, -0.162, 2.95), bevel=0)
    bx(a, "banner trim low", (1.0, 0.02, 0.04), brass, loc=(0, -0.162, 1.68), bevel=0)
    U.lion_crest(a, "crest", brass, (0, -0.167, 2.3), scale=1.1, depth=0.04, eye_mat=iron)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-105 townhouse
def build_townhouse(lib, loc):
    a = C.begin_asset(lib, "ENV-105", "Greenvale two-storey townhouse", location=loc, max_tris=3000, props=props("ENV-105"))
    st, pl, tim, oak, roofm, glow = G("stone"), G("plaster"), G("oak_dark"), G("oak"), G("roof_red"), G("lamp_glow")
    LX, DY, GF, J, UH, RH = 18 * ST, 16 * ST, 2.7, 0.42, 2.4, 2.5
    SB1 = GF + 0.22
    E = SB1 + UH
    UY = DY / 2 + J
    bx(a, "plinth", (LX + 0.16, DY + 0.16, 0.36), st, loc=(0, 0, 0.18), bevel=0.04)
    bx(a, "ground floor", (LX, DY, GF - 0.34), st, loc=(0, 0, 0.34 + (GF - 0.34) / 2), bevel=0.05)
    for sx in (-1, 1):
        for i, z in enumerate((0.75, 1.3, 1.85, 2.4)):
            wf, ws = (0.52, 0.34) if i % 2 == 0 else (0.34, 0.52)
            bx(a, f"quoin f {sx}{i}", (wf, 0.08, 0.3), st, loc=(sx * (LX / 2 - wf / 2 + 0.04), -DY / 2 - 0.03, z), bevel=0)
            bx(a, f"quoin s {sx}{i}", (0.08, ws, 0.3), st, loc=(sx * (LX / 2 + 0.03), -DY / 2 + ws / 2 - 0.04, z), bevel=0)
    bx(a, "sill beam", (LX + 0.12, 2 * UY + 0.12, 0.22), tim, loc=(0, 0, GF + 0.11), bevel=0.02)
    for sy in (-1, 1):
        for i in range(7):
            x = -LX / 2 + 0.36 + i * (LX - 0.72) / 6
            bx(a, f"joist {sy}{i}", (0.16, J + 0.04, 0.16), tim, loc=(x, sy * (DY / 2 + J / 2 - 0.02), GF - 0.08), bevel=0)
        for sx in (-1, 1):
            C.beam(a, f"jetty bracket {sx}{sy}", (sx * (LX / 2 - 0.14), sy * (DY / 2 - 0.02), GF - 0.8),
                   (sx * (LX / 2 - 0.14), sy * (UY - 0.06), GF - 0.02), 0.14, 0.14, tim, bevel=0)
    bx(a, "upper floor", (LX, 2 * UY, UH), pl, loc=(0, 0, SB1 + UH / 2), bevel=0.03)
    for sx in (-1, 1):
        for sy in (-1, 1):
            bx(a, f"corner post {sx}{sy}", (0.22, 0.22, UH), tim, loc=(sx * LX / 2, sy * UY, SB1 + UH / 2), bevel=0.02)
    # front/back timber frame (Raute in the middle panel)
    zr = SB1 + 0.85
    for sy in (-1, 1):
        y = sy * (UY + 0.03)
        bx(a, f"head {sy}", (LX + 0.08, 0.14, 0.2), tim, loc=(0, y, E - 0.21), bevel=0.02)
        bx(a, f"rail {sy}", (LX, 0.12, 0.16), tim, loc=(0, y, zr), bevel=0)
        for x in (-2.0, -0.8, 0.0, 0.8, 2.0):
            bx(a, f"stud {sy}{x}", (0.16, 0.12, UH - 0.2), tim, loc=(x, y, SB1 + (UH - 0.2) / 2), bevel=0)
        for sx in (-1, 1):
            C.beam(a, f"brace up {sy}{sx}", (sx * 0.8, y, zr + 0.06), (0, y, E - 0.22), 0.12, 0.1, tim, bevel=0)
            C.beam(a, f"brace low {sy}{sx}", (0, y, SB1 + 0.06), (sx * 0.8, y, zr - 0.06), 0.12, 0.1, tim, bevel=0)
        for sx in (-1, 1):
            window(a, f"upper window {sy}{sx}", sx * 1.4, sy * UY, SB1 + 1.35, sy, tim, glow, w=0.82, h=0.95)
    for sx in (-1, 1):
        x = sx * (LX / 2 + 0.03)
        bx(a, f"side head {sx}", (0.14, 2 * UY + 0.08, 0.2), tim, loc=(x, 0, E - 0.1), bevel=0)
        bx(a, f"side rail {sx}", (0.12, 2 * UY, 0.16), tim, loc=(x, 0, zr), bevel=0)
        for yy in (-0.6, 0.6):
            bx(a, f"side stud {sx}{yy}", (0.12, 0.16, UH - 0.2), tim, loc=(x, yy, SB1 + (UH - 0.2) / 2), bevel=0)
            s = 1 if yy > 0 else -1
            C.beam(a, f"side brace {sx}{yy}", (x, s * (UY - 0.14), SB1 + 0.06), (x, s * 0.66, zr - 0.06), 0.1, 0.12, tim,
                   bevel=0)
        window(a, f"side window {sx}", sx * LX / 2, 0, SB1 + 1.35, sx, tim, glow, w=0.7, h=0.9, axis="X")
    # ground floor: door, windows, sign
    yf = -DY / 2
    dx = -1.2
    for sx in (-1, 1):
        bx(a, f"door jamb {sx}", (0.16, 0.16, 2.1), tim, loc=(dx + sx * 0.58, yf - 0.04, 0.36 + 1.05), bevel=0.02)
    bx(a, "door lintel", (1.4, 0.18, 0.2), tim, loc=(dx, yf - 0.05, 0.36 + 2.2), bevel=0.02)
    for i in range(3):
        bx(a, f"door plank {i}", (0.32, 0.08, 2.1), oak, loc=(dx - 0.34 + i * 0.34, yf - 0.02, 0.36 + 1.05), bevel=0.015)
    bx(a, "door step", (1.3, 0.5, 0.36), st, loc=(dx, yf - 0.3, 0.18), bevel=0.04)
    window(a, "ground window front", 1.0, yf, 1.6, -1, tim, glow, shut=oak, w=0.9, h=0.95)
    window(a, "ground window back", 0.0, DY / 2, 1.6, 1, tim, glow, shut=oak, w=0.9, h=0.95)
    bx(a, "sign bracket", (0.08, 0.95, 0.1), tim, loc=(-2.05, yf - 0.43, 2.3), bevel=0)
    for k in (-1, 1):
        bx(a, f"sign hanger {k}", (0.03, 0.03, 0.16), tim, loc=(-2.05, yf - 0.6 + k * 0.2, 2.18), bevel=0)
    bx(a, "sign board", (0.06, 0.62, 0.44), oak, loc=(-2.05, yf - 0.6, 1.9), bevel=0.02)
    bx(a, "sign emblem", (0.08, 0.3, 0.2), roofm, loc=(-2.05, yf - 0.6, 1.9), bevel=0)
    # roof, gable, chimney
    C.slab(a, "gable fill", [(-UY, E), (UY, E), (0, E + RH - 0.24)], LX, pl, axis="X")
    C.roof(a, "roof", LX, 2 * UY, RH, roofm, loc=(0, 0, E), overhang=0.4, gable_overhang=0.35, courses=4, thickness=0.18)
    bx(a, "ridge", (LX + 0.76, 0.26, 0.26), tim, loc=(0, 0, E + RH - 0.02), rot=(45, 0, 0), bevel=0.02)
    for sx in (-1, 1):
        x = sx * (LX / 2 + 0.04)
        bx(a, f"king post {sx}", (0.12, 0.18, RH - 0.55), tim, loc=(x, 0, E + (RH - 0.55) / 2), bevel=0)
        bx(a, f"collar {sx}", (0.12, UY * 1.05, 0.16), tim, loc=(x, 0, E + 1.0), bevel=0)
        for s in (-1, 1):
            C.beam(a, f"gable brace {sx}{s}", (x, s * UY * 0.8, E + 0.06), (x, s * 0.12, E + 0.95), 0.1, 0.12, tim, bevel=0)
    ctop = E + RH + 0.7
    bx(a, "chimney", (0.8, 0.8, ctop - 4.0), st, loc=(1.5, 1.1, 4.0 + (ctop - 4.0) / 2), bevel=0.04)
    bx(a, "chimney cap", (1.0, 1.0, 0.16), st, loc=(1.5, 1.1, ctop + 0.08), bevel=0.03)
    C.cylinder(a, "chimney pot", 0.17, 0.32, roofm, loc=(1.5, 1.1, ctop + 0.32), sides=8, bevel=0.015)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-106 castle keep tower
def build_keep(lib, loc):
    a = C.begin_asset(lib, "ENV-106", "Greenvale castle keep tower", location=loc, max_tris=3000,
                      props=props("ENV-106", {"eldoria_xy_tol": 0.3, "roblox_import":
                                  "FBX per module; body exactly 1 module (4.48 m) square, pivot = grid-cell centre; "
                                  "curtain wall (ENV-009) joins the +/-X faces, outer side and gate face -Y."}))
    st, dk, oak, iron, blue, brass = G("stone"), G("stone_dark"), G("oak"), G("iron"), G("steel_blue"), G("brass")
    W, H, w, h = M, 8.0, 6 * ST, 2.8
    spring = h - w / 2
    C.slab(a, "keep body", U.arch_outline(W, H, w, h, 8), W, st, bevel=0.06)
    for sx in (-1, 1):
        bx(a, f"plinth {sx}", ((W - w) / 2, W + 0.36, 0.7), dk, loc=(sx * (w / 2 + (W - w) / 4), 0, 0.35), bevel=0.05)
    for sy in (-1, 1):
        bx(a, f"string course {sy}", (W, 0.16, 0.22), dk, loc=(0, sy * (W / 2 + 0.05), WALL_H - 0.12), bevel=0.03)
        bx(a, f"top band {sy}", (W, 0.2, 0.4), dk, loc=(0, sy * (W / 2 + 0.06), H - 0.35), bevel=0.03)
    for o in (-1.93, -0.64, 0.64, 1.93):
        for s in (-1, 1):
            bx(a, f"merlon y {o}{s}", (0.62, 0.46, 0.8), st, loc=(o, s * (W / 2 - 0.23), H + 0.4), bevel=0.04)
            if abs(o) < 1.9:
                bx(a, f"merlon x {o}{s}", (0.46, 0.62, 0.8), st, loc=(s * (W / 2 - 0.23), o, H + 0.4), bevel=0.04)
    R = w / 2 + 0.24
    for i in range(9):
        t = 180.0 * i / 8
        key = i == 4
        C.box(a, f"voussoir {i}", (0.62 if key else 0.48, 0.2, 0.52 if key else 0.38), dk,
              loc=(R * math.cos(math.radians(t)), -W / 2 - 0.06, spring + R * math.sin(math.radians(t))),
              rot=(0, -t, 0), bevel=0.03)
    C.arch(a, "rear arch ring", w, h, 0.14, 0.22, dk, loc=(0, W / 2 + 0.04, 0), segments=8, bevel=0.02)
    door_y, pw = -1.5, w / 6
    for i in range(6):
        x0 = -w / 2 + i * pw
        xo = max(abs(x0), abs(x0 + pw))
        ztop = spring + math.sqrt(max(0.0, (w / 2 - 0.02) ** 2 - xo ** 2)) + 0.05
        bx(a, f"door plank {i}", (pw - 0.02, 0.12, ztop), oak, loc=(x0 + pw / 2, door_y, ztop / 2), bevel=0)
    for z in (0.6, 1.6):
        bx(a, f"door strap {z}", (w - 0.1, 0.04, 0.12), iron, loc=(0, door_y - 0.08, z), bevel=0)
    py = -1.98
    for x in (-0.66, -0.33, 0.0, 0.33, 0.66):
        zt = spring + math.sqrt(max(0.0, (w / 2) ** 2 - x ** 2)) + 0.1
        bx(a, f"portcullis bar {x}", (0.07, 0.07, zt - 1.55), iron, loc=(x, py, 1.55 + (zt - 1.55) / 2), bevel=0)
        C.lathe(a, f"portcullis spike {x}", [(0.04, 1.56), (0.0, 1.4)], iron, loc=(x, py, 0), sides=4)
    for z in (1.75, 2.25):
        half = w / 2 if z <= spring else math.sqrt((w / 2) ** 2 - (z - spring) ** 2)
        bx(a, f"portcullis rail {z}", (2 * half + 0.1, 0.06, 0.07), iron, loc=(0, py, z), bevel=0)
    for x, z in ((0.0, 4.9), (0.0, 6.6)):
        bx(a, f"slit front {z}", (0.14, 0.06, 0.8), iron, loc=(x, -W / 2 - 0.01, z), bevel=0)
    for x, z in ((-1.2, 3.4), (1.2, 3.4), (0.0, 6.0)):
        bx(a, f"slit back {x}{z}", (0.14, 0.06, 0.8), iron, loc=(x, W / 2 + 0.01, z), bevel=0)
    for sx in (-1, 1):
        for yy in (-0.9, 0.9):
            bx(a, f"slit side {sx}{yy}", (0.06, 0.14, 0.7), iron, loc=(sx * (W / 2 - 0.029), yy, 6.9), bevel=0)
    rng = a.rng
    for sy in (-1, 1):
        placed = []
        tries = 0
        while len(placed) < 8 and tries < 300:
            tries += 1
            ww, hh = rng.uniform(0.45, 0.8), rng.uniform(0.26, 0.4)
            x, z = rng.uniform(-W / 2 + 0.5, W / 2 - 0.5), rng.uniform(0.95, 7.0)
            if abs(x) < 1.25 and z < 3.6:
                continue
            if sy < 0 and abs(abs(x) - 1.42) < 0.75 and z > 4.1:
                continue
            if abs(z - (WALL_H - 0.12)) < 0.35 or (abs(x) < 0.3 and z > 4.3):
                continue
            if any(abs(x - px) < (ww + pw_) / 2 + 0.06 and abs(z - pz) < (hh + ph) / 2 + 0.06 for px, pz, pw_, ph in placed):
                continue
            placed.append((x, z, ww, hh))
            bx(a, f"proud stone {sy}{len(placed)}", (ww, 0.08, hh), st, loc=(x, sy * (W / 2 + 0.03), z), bevel=0)
    for sx in (-1, 1):
        bxx, by = sx * 1.42, -W / 2 - 0.07
        for k in (-1, 1):
            bx(a, f"rod bracket {sx}{k}", (0.06, 0.14, 0.06), iron, loc=(bxx + k * 0.42, -W / 2 - 0.06, 7.25), bevel=0)
        C.cylinder(a, f"banner rod {sx}", 0.04, 1.15, brass, loc=(bxx, by - 0.02, 7.25), rot=(0, 90, 0), sides=8, bevel=0)
        C.banner(a, f"banner {sx}", 0.95, 2.7, blue, loc=(bxx, by, 7.23), thickness=0.04, wave=0.0, columns=4)
        U.lion_crest(a, f"crest {sx}", brass, (bxx, by - 0.035, 6.3), scale=1.2, depth=0.035, eye_mat=iron)
    bx(a, "roof hatch", (0.9, 0.7, 0.08), oak, loc=(-1.0, 1.0, H + 0.03), bevel=0)
    C.cylinder(a, "flag pole", 0.06, 2.5, oak, loc=(0, 0, H + 1.25), sides=8, bevel=0)
    C.gem(a, "flag finial", 0.09, 0.14, 0.04, brass, loc=(0, 0, H + 2.56))
    C.banner(a, "flag", 0.75, 1.3, blue, loc=(0.05, 0, H + 2.3), rot=(0, -90, 0), tail="swallow", thickness=0.03,
             wave=0.05, columns=5)
    return C.finish_asset(a, join="material", recenter=False)


# ------------------------------------------------------------------ ENV-107 haystack
def build_haystack(lib, loc):
    a = C.begin_asset(lib, "ENV-107", "Greenvale haystack with pitchfork", location=loc, max_tris=1500,
                      props=props("ENV-107"))
    straw, shade, oak, dark, iron, leaf = (G("thatch"), X("straw shade", "#9C7B3C"), G("oak"), G("oak_dark"), G("iron"),
                                           G("leaf"))
    rng = a.rng
    prof = [(1.1, 0.0), (1.2, 0.18), (1.22, 0.36), (1.1, 0.44), (1.12, 0.7), (1.05, 0.98), (0.9, 1.06), (0.86, 1.3),
            (0.68, 1.52), (0.42, 1.74), (0.18, 1.86), (0.0, 1.9)]
    bm = C.bm_lathe(prof, sides=20)
    off = Vector((10.7, 3.3, 107.0))
    for v in bm.verts:
        rr = math.hypot(v.co.x, v.co.y)
        if rr < 1e-6:
            continue
        th = math.atan2(v.co.y, v.co.x)
        f = 1 + 0.09 * noise.noise(Vector((v.co.x * 1.4, v.co.y * 1.4, v.co.z * 0.5)) + off)
        v.co.x *= f
        v.co.y *= f
        if v.co.z > 1e-6:  # lips droop unevenly around the stack; bottom ring stays on the ground
            v.co.z += 0.09 * math.sin(2 * th + 0.7) * min(1.0, v.co.z) + 0.04 * noise.noise(v.co * 3.0 + off)
    o = C.emit(a, "stack", bm, [straw, shade], None, smooth=False)
    tint(o, None, 1, down=-0.15)
    C.cylinder(a, "stack pole", 0.05, 0.8, dark, loc=(0, 0, 1.98), sides=6, bevel=0)
    surf = [(p.center.copy(), p.normal.copy()) for p in o.data.polygons if 0.25 < p.center.z < 1.6 and abs(p.normal.z) < 0.6]
    for i in range(14):
        ctr, n = surf[rng.randrange(len(surf))]
        e = (n * 0.6 + Vector((0, 0, -0.8))).normalized().to_track_quat("Z", "Y").to_euler("XYZ")
        C.lathe(a, f"straw wisp {i}", [(0.05, 0.0), (0.0, rng.uniform(0.2, 0.32))], straw, loc=tuple(ctr - n * 0.03),
                rot=tuple(math.degrees(v) for v in e), sides=3)
    rz = 18.0
    rot = Matrix.Rotation(math.radians(rz), 3, "Z")
    bc = Vector((1.55, 0.6, 0.25))
    bx(a, "bale", (1.0, 0.55, 0.5), straw, loc=tuple(bc), rot=(0, 0, rz), bevel=0.06)
    for k in (-0.25, 0.25):
        bx(a, f"bale twine {k}", (0.06, 0.57, 0.52), dark, loc=tuple(bc + rot @ Vector((k, 0, 0))), rot=(0, 0, rz), bevel=0)
    for i, (x, y) in enumerate(((-0.95, -0.95), (0.35, -1.3), (-1.3, 0.25))):
        sit(C.rock(a, f"loose hay {i}", (0.75, 0.55, 0.14), straw, loc=(x, y, 0), detail=0, jag=0.3), 0.0)
    for i, (x, y) in enumerate(((1.25, -0.9), (-1.2, -0.6), (0.9, 1.2), (-0.3, 1.3))):
        tuft(a, f"tuft {i}", x, y, leaf, h=0.3)
    parts = [C.cylinder(a, "fork handle", 0.04, 1.7, oak, loc=(0, 0, 1.2), sides=6, bevel=0),
             C.cylinder(a, "fork ferrule", 0.05, 0.14, iron, loc=(0, 0, 0.38), sides=6, bevel=0),
             bx(a, "fork bar", (0.42, 0.06, 0.07), iron, loc=(0, 0, 0.32), bevel=0)]
    for k in (-1, 0, 1):
        parts.append(C.tube(a, f"fork tine {k}", [(k * 0.18, 0, 0.32), (k * 0.18, 0, 0.12), (k * 0.17, 0.04, -0.1),
                                                   (k * 0.15, 0.09, -0.26)], [0.022, 0.02, 0.016, 0.0], iron, sides=4))
    fork = C.join(a, parts, "pitchfork")
    phi = math.atan2(-0.85, 0.5)
    m = (Matrix.Translation((0.82 * math.cos(phi), 0.82 * math.sin(phi), 1.05)) @ Matrix.Rotation(phi, 4, "Z")
         @ Matrix.Rotation(math.radians(28), 4, "Y"))
    fork.data.transform(m)
    del rng
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-108 fieldstone wall
def build_fieldwall(lib, loc):
    a = C.begin_asset(lib, "ENV-108", "Greenvale low fieldstone wall segment", location=loc, max_tris=1500,
                      props=props("ENV-108", {"eldoria_xy_tol": 0.3, "roblox_import":
                                  "FBX per module; 1 module (16 studs) along X; flat ends snap end to end."}))
    st, dk, moss, leaf = G("stone"), G("stone_dark"), G("moss"), G("leaf")
    L = M
    rng = a.rng
    bx(a, "core", (L, 0.42, 0.66), dk, loc=(0, 0, 0.33), bevel=0.04)
    caps = []
    off = Vector((108.0, 2.0, 5.0))
    for tag, z, hmin, hmax, wmin, wmax, depth in (("low", 0.0, 0.34, 0.4, 0.6, 0.85, 0.78),
                                                  ("mid", 0.3, 0.26, 0.32, 0.5, 0.75, 0.7),
                                                  ("cap", 0.56, 0.18, 0.22, 0.55, 0.8, 0.74)):
        x = -L / 2
        for i, w in enumerate(fill_widths(rng, L, wmin, wmax)):
            size = (w - 0.03, depth * rng.uniform(0.92, 1.05), rng.uniform(hmin, hmax))
            bm = C.bm_box(size)
            o = C.emit(a, f"{tag} stone {i}", bm, st,
                       C.xform((x + w / 2, rng.uniform(-0.03, 0.03), 0), (rng.uniform(-4, 4), rng.uniform(-3, 3),
                                                                          rng.uniform(-5, 5))),
                       smooth=False, bevel=min(0.08, 0.3 * min(size)))
            for v in o.data.vertices:  # coherent noise: lumpy fieldstone without folding the bevels
                v.co += noise.noise_vector(v.co * 2.2 + off) * 0.06
            clamp_x(o, L / 2)
            sit(o, z)
            if tag == "cap":
                caps.append((x + w / 2, top_z(o)))
            x += w
    for i in rng.sample(range(len(caps)), 3):
        cx, cz = caps[i]
        mo = C.rock(a, f"moss {i}", (0.42, 0.42, 0.08), moss, loc=(cx, rng.uniform(-0.1, 0.1), 0), detail=0, jag=0.25)
        sit(mo, cz - 0.06)
        clamp_x(mo, L / 2)
    for i in range(8):
        tuft(a, f"tuft {i}", -1.9 + i * 0.54 + rng.uniform(-0.1, 0.1), (-1 if i % 2 else 1) * 0.42, leaf, h=0.3)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-109 signpost
def build_signpost(lib, loc):
    a = C.begin_asset(lib, "ENV-109", "Greenvale signpost with three arms", location=loc, max_tris=1500,
                      props=props("ENV-109"))
    post, board, blue, brass, st, leaf = G("oak_dark"), G("oak"), G("steel_blue"), G("brass"), G("stone"), G("leaf")
    rng = a.rng
    bx(a, "post", (0.18, 0.18, 2.55), post, loc=(0, 0, 1.275), bevel=0.03)
    C.lathe(a, "cap", [(0.17, 2.53), (0.0, 2.75)], post, rot=(0, 0, 45), sides=4)
    C.gem(a, "finial", 0.05, 0.08, 0.02, brass, loc=(0, 0, 2.77))
    for i, (z, ang, L) in enumerate(((2.2, 20.0, 1.15), (1.88, 145.0, 1.0), (1.56, 255.0, 1.05))):
        c, s = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        outline = [(0.0, -0.13), (L - 0.2, -0.13), (L, 0.0), (L - 0.2, 0.13), (0.0, 0.13)]
        C.slab(a, f"arm {i}", outline, 0.06, board, loc=(0, 0, z), rot=(0, 0, ang), bevel=0.012)
        bx(a, f"arm band {i}", (0.1, 0.075, 0.272), blue, loc=(0.72 * L * c, 0.72 * L * s, z), rot=(0, 0, ang), bevel=0)
        bx(a, f"arm stripe {i}", (0.46 * L, 0.072, 0.03), blue, loc=(0.38 * L * c, 0.38 * L * s, z), rot=(0, 0, ang),
           bevel=0)
        for k in (-1, 1):
            C.gem(a, f"nail {i}{k}", 0.018, 0.012, 0.012, brass, loc=(0.14 * c - k * 0.0, 0.14 * s, z + k * 0.07),
                  rot=(90, 0, ang + 90), sides=4)
        C.beam(a, f"arm strut {i}", (0.07 * c, 0.07 * s, z - 0.36), (0.42 * c, 0.42 * s, z - 0.12), 0.05, 0.06, post,
               bevel=0)
    for i, (x, y, _) in enumerate(C.around(5, 0.3, rng.uniform(0, 70))):
        o = C.rock(a, f"cairn {i}", (rng.uniform(0.32, 0.42), rng.uniform(0.28, 0.36), rng.uniform(0.2, 0.3)), st,
                   loc=(x, y, 0), detail=1, jag=0.2)
        sit(o, 0.0)
    for i, (x, y, _) in enumerate(C.around(4, 0.62, 30)):
        tuft(a, f"tuft {i}", x, y, leaf, h=0.3)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-110 stone mill
def build_mill(lib, loc):
    a = C.begin_asset(lib, "ENV-110", "Greenvale stone mill with water wheel", location=loc, max_tris=3000,
                      props=props("ENV-110"))
    st, dk, roofm, oak, tim, water = G("stone"), G("stone_dark"), G("roof_red"), G("oak"), G("oak_dark"), G("water")
    LX, DY, WH, RH = 14 * ST, 12 * ST, 2.9, 1.8
    bx(a, "plinth", (LX + 0.2, DY + 0.2, 0.4), dk, loc=(0, 0, 0.2), bevel=0.04)
    bx(a, "body", (LX, DY, WH - 0.4), st, loc=(0, 0, 0.4 + (WH - 0.4) / 2), bevel=0.05)
    C.slab(a, "gable fill", [(-DY / 2, WH), (DY / 2, WH), (0, WH + RH - 0.2)], LX, st, axis="X")
    C.roof(a, "roof", LX, DY, RH, roofm, loc=(0, 0, WH), overhang=0.35, gable_overhang=0.3, courses=3, thickness=0.16)
    bx(a, "ridge", (LX + 0.66, 0.22, 0.22), tim, loc=(0, 0, WH + RH - 0.02), rot=(45, 0, 0), bevel=0.02)
    for sx in (-1, 1):
        for i, z in enumerate((0.8, 1.35, 1.9, 2.45)):
            wf, ws = (0.46, 0.3) if i % 2 == 0 else (0.3, 0.46)
            bx(a, f"quoin f {sx}{i}", (wf, 0.08, 0.28), dk, loc=(sx * (LX / 2 - wf / 2 + 0.03), -DY / 2 - 0.03, z), bevel=0)
            bx(a, f"quoin s {sx}{i}", (0.08, ws, 0.28), dk, loc=(sx * (LX / 2 + 0.03), -DY / 2 + ws / 2 - 0.03, z), bevel=0)
    yf, dx = -DY / 2, -0.7
    for sx in (-1, 1):
        bx(a, f"door jamb {sx}", (0.14, 0.14, 1.95), tim, loc=(dx + sx * 0.55, yf - 0.04, 0.4 + 0.975), bevel=0.02)
    bx(a, "door lintel", (1.3, 0.18, 0.2), tim, loc=(dx, yf - 0.05, 0.4 + 2.05), bevel=0.02)
    for i in range(3):
        bx(a, f"door plank {i}", (0.3, 0.07, 1.95), oak, loc=(dx - 0.32 + i * 0.32, yf - 0.01, 0.4 + 0.975), bevel=0.012)
    bx(a, "door step", (1.2, 0.45, 0.4), dk, loc=(dx, yf - 0.25, 0.2), bevel=0.04)
    for k, (x, y, s) in enumerate(((0.85, yf, -1), (0.0, DY / 2, 1))):
        bx(a, f"window frame {k}", (0.85, 0.1, 0.8), tim, loc=(x, y + s * 0.02, 1.75), bevel=0)
        bx(a, f"window dark {k}", (0.65, 0.1, 0.6), dk, loc=(x, y + s * 0.045, 1.75), bevel=0)
        bx(a, f"window bar v {k}", (0.06, 0.05, 0.62), oak, loc=(x, y + s * 0.1, 1.75), bevel=0)
        bx(a, f"window bar h {k}", (0.66, 0.05, 0.06), oak, loc=(x, y + s * 0.1, 1.75), bevel=0)
        bx(a, f"window sill {k}", (1.0, 0.2, 0.08), dk, loc=(x, y + s * 0.08, 1.29), bevel=0.02)
    xg = -(LX / 2 + 0.04)
    bx(a, "king post", (0.12, 0.16, RH - 0.45), tim, loc=(xg, 0, WH + (RH - 0.45) / 2), bevel=0)
    bx(a, "collar", (0.12, DY * 0.55, 0.14), tim, loc=(xg, 0, WH + 0.75), bevel=0)
    # water wheel on +X
    cx, cz, R = LX / 2 + 0.6, 1.45, 1.35
    angs = [2 * math.pi * i / 16 for i in range(16)]
    for k, xo in enumerate((-0.22, 0.22)):
        C.tube(a, f"wheel rim {k}", [(cx + xo, 1.22 * math.cos(t), cz + 1.22 * math.sin(t)) for t in angs], 0, oak,
               closed=True, section=(0.1, 0.16))
        for j in range(6):
            t = 2 * math.pi * j / 6 + 0.26
            C.beam(a, f"spoke {k}{j}", (cx + xo, 0.2 * math.cos(t), cz + 0.2 * math.sin(t)),
                   (cx + xo, 1.24 * math.cos(t), cz + 1.24 * math.sin(t)), 0.08, 0.08, oak, bevel=0)
    for i, t in enumerate(angs):
        th = t + math.pi / 16
        bx(a, f"paddle {i}", (0.6, 0.06, 0.42), tim,
           loc=(cx, 1.14 * math.cos(th), cz + 1.14 * math.sin(th)), rot=(math.degrees(th) - 90, 0, 0), bevel=0)
    C.cylinder(a, "hub", 0.24, 0.6, tim, loc=(cx, 0, cz), rot=(0, 90, 0), sides=10, bevel=0.02)
    C.cylinder(a, "axle", 0.09, 1.5, tim, loc=(LX / 2 + 0.25, 0, cz), rot=(0, 90, 0), sides=8, bevel=0)
    bx(a, "bearing block", (0.2, 0.5, 0.5), dk, loc=(LX / 2 + 0.08, 0, cz), bevel=0.03)
    bx(a, "mill race", (0.95, 4.4, 0.1), water, loc=(cx, 0, 0.05), bevel=0)
    for s in (-1, 1):
        bx(a, f"race kerb {s}", (0.22, 4.4, 0.28), dk, loc=(cx + s * 0.585, 0, 0.14), bevel=0.03)
    bx(a, "flume", (0.4, 2.6, 0.22), oak, loc=(cx, 1.55, 3.06), bevel=0.02)
    bx(a, "flume water", (0.3, 2.5, 0.03), water, loc=(cx, 1.55, 3.17), bevel=0)
    bx(a, "flume post", (0.14, 0.14, 2.95), tim, loc=(cx, 2.6, 1.475), bevel=0.02)
    C.beam(a, "flume bracket", (LX / 2 - 0.05, 1.0, 2.45), (cx, 1.0, 2.96), 0.12, 0.12, tim, bevel=0)
    ms = C.cylinder(a, "millstone", 0.48, 0.2, dk, loc=(-1.4, -1.92, 0.5), rot=(78, 0, 0), sides=12, bevel=0.03)
    sit(ms, 0.0)
    C.cylinder(a, "millstone eye", 0.1, 0.22, tim, loc=(-1.4, -1.92, 0.0), rot=(78, 0, 0), sides=6, bevel=0)
    eye = a.objects[-1]
    zc = (min(v.co.z for v in ms.data.vertices) + max(v.co.z for v in ms.data.vertices)) / 2
    eye.data.transform(Matrix.Translation((0, 0, zc)))
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ catalogue / spec
CATALOG = [
    ("ENV-101", "Greenvale hedge segment", "module", build_hedge, 0.3,
     "Clipped hedge on a low stone base; 1 module along X, flat ends."),
    ("ENV-102", "Greenvale flowering bush cluster", "module", build_bush, None,
     "Four leaf clumps with pink, white and yellow blossoms."),
    ("ENV-103", "Greenvale market stall", "module", build_stall, None,
     "Striped blue/cream awning, plank counter, produce, crates and a sack; front -Y."),
    ("ENV-104", "Greenvale lion banner standard", "module", build_standard, None,
     "Blue banner with brass lion crest on a pole and stone base; crest on the -Y side only."),
    ("ENV-105", "Greenvale two-storey townhouse", "hero", build_townhouse, None,
     "Stone ground floor, jettied timber-frame upper floor, red tile roof, chimney, hanging sign."),
    ("ENV-106", "Greenvale castle keep tower", "hero", build_keep, 0.3,
     "Body exactly 4.48 m square; joins ENV-009 on +/-X (walkway 4.48 m, parapet ~6.02 m); gate passage along Y."),
    ("ENV-107", "Greenvale haystack with pitchfork", "module", build_haystack, None,
     "Layered haystack with pole, bale, loose hay and a pitchfork stuck in the stack."),
    ("ENV-108", "Greenvale low fieldstone wall segment", "module", build_fieldwall, 0.3,
     "Dry fieldstone wall, 1 module along X, ends clamped flat for snapping."),
    ("ENV-109", "Greenvale signpost with three arms", "module", build_signpost, None,
     "Oak post with three arrow arms (blue bands, no text), stone cairn."),
    ("ENV-110", "Greenvale stone mill with water wheel", "hero", build_mill, None,
     "Small stone mill, red roof, undershot wheel in a mill race fed by a flume on +X."),
]


def run(library):
    for i, (cid, name, cls, fn, _tol, _note) in enumerate(CATALOG):
        stats = fn(library, C.grid_position(i, columns=5, spacing=16.0))
        print(f"BUILT {cid} {name}: {stats.get('tris')} tris, ok={stats['ok']} {stats['issues']}")


def write_spec(results, path):
    by = {r["id"]: r for r in results}
    assets = []
    for cid, name, cls, _fn, tol, note in CATALOG:
        r = by[cid]
        e = {"id": cid, "kind": "ENV", "name": name, "category": "environment", "status": "new-greenvale-kit",
             "owner": "tools/gen/greenvale.py (Greenvale kit)", "idRangeOwner": "greenvale", "provenance": "procedural",
             "seed": f"common.asset_rng('{cid}')", "budgetClass": cls, "origin": "ground",
             "maxTriangles": 3000 if cls == "hero" else 1500, "triangles": r["tris"], "materials": len(r["materials"]),
             "dimensions": [round(d, 3) for d in r["dims"]], "notes": note}
        if tol is not None:
            e["xyTol"] = tol
        assets.append(e)
    spec = {
        "kit": "greenvale-kit", "version": 1, "source": "assets/source/" + BLEND_NAME,
        "generator": "tools/gen/greenvale.py", "validator": "tools/gen/validate_kit.py",
        "libraryCollection": C.LIBRARY_COLLECTION, "rootPrefix": C.ROOT_PREFIX,
        "units": "1 Blender unit = 1 m, Z up, front -Y; module 16 studs = 4.48 m",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed "
                   "(see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "provenance": "procedural (generated from code by tools/gen/greenvale.py; concept boards used as style "
                      "reference only, nothing copied or embedded)",
        "approval": "candidate - not imported, not uploaded, not checked in Roblox Studio",
        "idRanges": {"ENV-100..": "Greenvale kit (this file: ENV-101..110)"},
        "idRangeOwner": "greenvale",
        "budgets": {k: list(v) for k, v in C.BUDGETS.items()},
        "assets": assets,
    }
    Path(path).write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"SPEC {path}")


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    spec_path = None
    if "--spec" in argv:
        k = argv.index("--spec")
        spec_path = argv[k + 1]
        del argv[k:k + 2]
    results = C.main(run, BLEND_NAME, argv)
    if spec_path:
        write_spec(results, spec_path)
