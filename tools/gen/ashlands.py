"""Ashlands (orc world) environment kit ENV-401..410, built from code.

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/ashlands.py -- assets/source \
    [--previews assets/previews/ashlands-kit] [--fbx <dir>] [--spec assets/specs/ashlands-kit.json]

Writes assets/source/eldoria-ashlands-kit.blend (refuses to overwrite) and, with
--spec, the kit spec consumed by tools/gen/validate_kit.py. Uses the frozen
tools/gen/common.py API only. Orcs live in underground fortresses and cave halls
(docs/WORLD-DESIGN.md): cave mouths, bone gates and palisades, no castles.
Palette: basalt black, ash grey, rust red, olive, bone, dark iron, red cloth;
lava orange is the only emissive accent (materials named *_Neon).
Modules snap to the 16-stud (4.48 m) grid; props are sized against the 5.2-stud
R15 reference figure rendered next to every asset.
"""
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy  # noqa: F401  (Blender only)
from mathutils import Matrix, Vector, noise

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

BLEND_NAME = "eldoria-ashlands-kit.blend"
KIT = "ashlands-kit"
M = C.MODULE
H = M / 2

CATALOG = [
    ("ENV-401", "Ashlands lava river tile", 1500), ("ENV-402", "Ashlands volcanic rock spire cluster", 1500),
    ("ENV-403", "Ashlands orc palisade segment", 1500), ("ENV-404", "Ashlands bone gate", 3000),
    ("ENV-405", "Ashlands underground fortress cave mouth", 3000), ("ENV-406", "Ashlands spiked banner post", 1500),
    ("ENV-407", "Ashlands war drum on a stand", 1500), ("ENV-408", "Ashlands hide tent orc hut", 1500),
    ("ENV-409", "Ashlands dragon cave entrance", 3000), ("ENV-410", "Ashlands charred dead tree", 1500),
]


def A(k):
    return C.pmat("ashlands", k)


# ------------------------------------------------------------------ helpers
def sit(obj, z=0.0):
    """Translate obj's mesh so its lowest vertex is at z (ROOT-local)."""
    lo = min(v.co.z for v in obj.data.vertices)
    obj.data.transform(Matrix.Translation((0, 0, z - lo)))
    return obj


def bez(p0, p1, p2, n):
    p0, p1, p2 = Vector(p0), Vector(p1), Vector(p2)
    out = []
    for i in range(n):
        t = i / (n - 1)
        out.append(tuple((1 - t) ** 2 * p0 + 2 * (1 - t) * t * p1 + t * t * p2))
    return out


def horn(a, name, p0, p1, p2, r0, mat, n=6, sides=6, power=1.0, r_tip=0.0):
    """Curved tapering bone/tusk/horn along a quadratic Bezier (tip = pole)."""
    pts = bez(p0, p1, p2, n)
    radii = [r0 * (1 - i / (n - 1)) ** power + r_tip * (i / (n - 1)) for i in range(n)]
    return C.tube(a, name, pts, radii, mat, sides=sides)


def spike(a, name, p0, p1, r, mat, sides=5):
    return C.tube(a, name, [p0, p1], [r, 0.0], mat, sides=sides)


def mtx(loc=(0, 0, 0), rot=(0, 0, 0), scale=1.0):
    s = scale if isinstance(scale, (tuple, list)) else (scale, scale, scale)
    return C.xform(loc, rot) @ Matrix.Diagonal((*s, 1.0))


def skull(a, name, loc, scale, bone, dark, rz=0.0, eye=None, tusks=True):
    """Orc/beast skull facing -Y (before rz); base (jaw) at loc z."""
    T = mtx(loc, (0, 0, rz), scale)

    def put(nm, bm, mat, l=(0, 0, 0), r=(0, 0, 0), bevel=0.0):
        return C.emit(a, f"{name} {nm}", bm, mat, T @ C.xform(l, r), True, bevel=bevel)

    put("cranium", C.bm_lathe([(0, 0.05), (0.11, 0.06), (0.155, 0.13), (0.15, 0.21), (0.1, 0.28), (0, 0.3)], 8,
                              start_deg=22.5), bone)
    put("snout", C.bm_box((0.17, 0.12, 0.1)), bone, (0, -0.11, 0.08))
    put("jaw", C.bm_box((0.14, 0.1, 0.05)), bone, (0, -0.1, 0.025))
    for sx in (-1, 1):
        put(f"eye {sx}", C.bm_lathe([(0.04, -0.03), (0.04, 0.03)], 6), eye or dark, (sx * 0.06, -0.14, 0.18),
            (90, 0, 0))
    put("nose", C.bm_box((0.04, 0.03, 0.04)), dark, (0, -0.155, 0.135))
    put("teeth", C.bm_box((0.13, 0.02, 0.025)), dark, (0, -0.165, 0.045))
    if tusks:
        for sx in (-1, 1):
            pts = bez((sx * 0.065, -0.14, 0.03), (sx * 0.11, -0.21, 0.09), (sx * 0.1, -0.2, 0.19), 4)
            C.emit(a, f"{name} tusk {sx}", C.bm_tube(pts, [0.022, 0.017, 0.01, 0.0], 5), bone, T, True)


def orc_crest(a, name, loc, s, bone, dark, depth=0.03, eye=None):
    """Flat orc emblem (tusked skull) facing -Y, painted on cloth or wood."""
    x, y, z = loc
    out = [(-0.22, 0.1), (-0.18, 0.24), (-0.08, 0.31), (0.08, 0.31), (0.18, 0.24), (0.22, 0.1), (0.15, -0.04),
           (0.12, -0.18), (-0.12, -0.18), (-0.15, -0.04)]
    sc = lambda pts: [(u * s, v * s) for u, v in pts]  # noqa: E731
    C.slab(a, f"{name} skull", sc(out), depth, bone, loc=(x, y, z))
    yf = y - depth * 0.6
    for sx in (-1, 1):
        eye_pts = [(sx * 0.035, 0.09), (sx * 0.16, 0.14), (sx * 0.1, 0.0)]
        tusk = [(sx * 0.06, -0.2), (sx * 0.13, -0.15), (sx * 0.3, 0.1)]
        C.slab(a, f"{name} eye {sx}", sc(eye_pts), depth, eye or dark, loc=(x, yf, z))
        C.slab(a, f"{name} tusk {sx}", sc(tusk), depth, bone, loc=(x, y - depth * 0.3, z))
    C.slab(a, f"{name} nose", sc([(-0.035, -0.03), (0.035, -0.03), (0.0, 0.05)]), depth, dark, loc=(x, yf, z))
    C.box(a, f"{name} teeth", (0.2 * s, depth, 0.03 * s), dark, loc=(x, yf, z - 0.11 * s), bevel=0.0)


def jag_outline(rx, ry, n, rng, amp=0.15):
    return [(rx * math.cos(2 * math.pi * i / n) * (1 + rng.uniform(-amp, amp)),
             ry * math.sin(2 * math.pi * i / n) * (1 + rng.uniform(-amp, amp))) for i in range(n)]


def rock_at(a, name, size, mat, x, y, z=0.0, rz=0.0, detail=1, jag=0.22):
    return sit(C.rock(a, name, size, mat, loc=(x, y, 5.0), rot=(0, 0, rz), detail=detail, jag=jag), z)


def arch_z(w, spring, x):
    """Top of a round-topped opening (width w, spring height) at x."""
    r = w / 2
    return spring + math.sqrt(max(0.0, r * r - x * x))


# ------------------------------------------------------------------ ENV-401
def build_lava_river(lib, loc):
    a = C.begin_asset(lib, "ENV-401", "Ashlands lava river tile", location=loc, max_tris=1500,
                      props={"eldoria_snap": "1 module; lava runs along Y; bank edges repeat at y = +-2.24 m"})
    bas, ash, rust, lava = A("basalt"), A("ash"), A("rust"), A("lava_glow")
    rng = a.rng
    C.box(a, "bed", (M, M, 0.16), bas, loc=(0, 0, 0.08), bevel=0.0)
    C.box(a, "lava", (2.5, M, 0.14), lava, loc=(0, 0, 0.2), bevel=0.0)
    ph = rng.uniform(0, 6.28)

    def edge(y, s):
        t = (y + H) / M
        return 0.98 + 0.16 * math.sin(4 * math.pi * t + ph + (0 if s > 0 else 2.1)) + 0.07 * math.sin(
            8 * math.pi * t + 1.3 * s)

    ys = [H - M * i / 12 for i in range(13)]
    for s in (-1, 1):
        bank = [(s * H, -H), (s * H, H)] + [(s * edge(y, s), y) for y in ys]
        C.slab(a, f"bank {s}", bank, 0.56, bas, loc=(0, 0, 0.28), axis="Z", bevel=0.06)
        rim = [(s * (edge(y, s) + 0.3), y) for y in ys] + [(s * (edge(y, s) - 0.12), y) for y in reversed(ys)]
        C.slab(a, f"scorched rim {s}", rim, 0.42, rust, loc=(0, 0, 0.21), axis="Z", bevel=0.0)
        for i, (yy, sz) in enumerate(((-1.3, (0.75, 0.6, 0.6)), (0.7, (0.6, 0.55, 0.45)), (1.7, (0.5, 0.45, 0.4)))):
            x = s * (1.65 + 0.25 * rng.random())
            rock_at(a, f"boulder {s}{i}", sz, bas, x, yy + s * 0.3, 0.42, rz=rng.uniform(0, 360))
        for i, yy in enumerate((-0.3, 1.2) if s > 0 else (-1.7, 0.2)):
            rock_at(a, f"ash drift {s}{i}", (1.0, 0.85, 0.16), ash, s * 1.75, yy, 0.5, rz=rng.uniform(0, 360),
                    detail=0, jag=0.15)
    for i, (x, y, sx) in enumerate(((-0.35, -1.5, 0.6), (0.4, -0.4, 0.45), (-0.2, 0.8, 0.55), (0.35, 1.8, 0.4))):
        rock_at(a, f"crust plate {i}", (sx, sx * 0.8, 0.12), bas, x, y, 0.21, rz=rng.uniform(0, 360), detail=0,
                jag=0.12)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-402
def build_spires(lib, loc):
    a = C.begin_asset(lib, "ENV-402", "Ashlands volcanic rock spire cluster", location=loc, max_tris=1500)
    bas, rust, ash, lava = A("basalt"), A("rust"), A("ash"), A("lava_glow")
    rng = a.rng

    def spire(name, base, h, r0, lean, n=7, levels=9):
        secs = []
        prof = [1.0, 0.95, 0.72, 0.66, 0.5, 0.42, 0.27, 0.18]  # stepped, broken taper
        wob = [(0.0, 0.0)] + [(rng.uniform(-0.12, 0.12), rng.uniform(-0.12, 0.12)) for _ in range(levels - 1)]
        for k in range(levels):
            t = k / (levels - 1)
            cx = base[0] + lean[0] * t * t * h + wob[k][0] * r0
            cy = base[1] + lean[1] * t * t * h + wob[k][1] * r0
            if k == levels - 1:
                secs.append((h, [(cx, cy)]))
                break
            r = r0 * prof[k] + 0.05
            rot = rng.uniform(-0.25, 0.25)
            pts = [(cx + r * rng.uniform(0.72, 1.2) * math.cos(2 * math.pi * j / n + rot),
                    cy + r * rng.uniform(0.72, 1.2) * math.sin(2 * math.pi * j / n + rot)) for j in range(n)]
            z = (h * (t + rng.uniform(-0.03, 0.03))) if 0 < k else 0.0
            secs.append((z, pts))
        obj = C.emit(a, name, C.bm_loft(secs), [bas, rust, ash], smooth=False)
        for p in obj.data.polygons:
            if p.normal.z > 0.4:
                p.material_index = 2
            elif p.center.z < 0.55 * h and rng.random() < 0.18:
                p.material_index = 1
        return secs

    big = spire("spire tall", (0.0, 0.3), 7.2, 1.35, (0.05, 0.02))
    spire("spire mid", (1.75, 0.9), 4.6, 0.95, (0.12, 0.05))
    spire("spire low", (-1.6, 0.9), 3.1, 0.8, (-0.12, 0.04))
    spire("spire shard", (0.95, -0.95), 2.2, 0.5, (0.35, -0.2), levels=6)
    # glowing fissure zig-zagging over the front edges of the tall spire
    j = min(range(7), key=lambda i: big[1][1][i][1])
    pts = []
    for k in range(0, 5):
        jj = (j + (k % 2)) % 7
        pts.append(Vector((big[k][1][jj][0], big[k][1][jj][1], big[k][0])))
    for k in range(len(pts) - 1):
        C.beam(a, f"fissure {k}", pts[k], pts[k + 1], 0.12, 0.14, lava, bevel=0.0)
    # columnar basalt at the foot
    cols = [(-1.3, -0.9, 1.9), (-0.82, -1.18, 1.35), (-1.78, -1.18, 1.05), (-1.3, -1.46, 0.75),
            (-0.82, -0.62, 2.3), (-1.78, -0.62, 1.55), (-0.34, -0.9, 0.85)]
    for i, (x, y, hh) in enumerate(cols):
        bm = C.bm_lathe([(0.27, 0.0), (0.27, hh)], 6, start_deg=30)
        tilt = math.tan(math.radians(rng.uniform(8, 18)))
        for v in bm.verts:
            if v.co.z > 0.01:
                v.co.z += tilt * v.co.x
        C.emit(a, f"column {i}", bm, bas, C.xform((x, y, 0), (0, 0, rng.uniform(0, 60))), True, bevel=0.03)
    pool = jag_outline(0.75, 0.5, 9, rng, 0.18)
    C.slab(a, "lava pool", pool, 0.08, lava, loc=(0.35, -1.55, 0.04), axis="Z", bevel=0.0)
    for i, (x, y, s) in enumerate(((1.25, -1.7, 0.6), (-0.35, -1.75, 0.5), (0.45, -2.15, 0.45), (2.2, -0.2, 0.8),
                                   (-2.25, 0.0, 0.7))):
        rock_at(a, f"boulder {i}", (s, s * 0.85, s * 0.7), ash if i % 2 else bas, x, y, 0.0,
                rz=rng.uniform(0, 360), detail=1 if s > 0.55 else 0)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-403
def build_palisade(lib, loc):
    a = C.begin_asset(lib, "ENV-403", "Ashlands orc palisade segment", location=loc, max_tris=1500,
                      props={"eldoria_snap": "1 module along X, front -Y"})
    wood, tip, iron, bone, ash, bas = A("wood"), A("hide"), A("iron"), A("bone"), A("ash"), A("basalt")
    rng = a.rng
    xs = [-2.0 + 0.5 * i for i in range(9)]
    for i, x in enumerate(xs):
        r = rng.uniform(0.21, 0.25)
        h = rng.uniform(3.2, 3.9) - (0.25 if i in (2, 6) else 0.0)
        rot = (rng.uniform(-2, 2), rng.uniform(-2, 2), rng.uniform(0, 50))
        prof = [(r, 0.0), (r * 1.04, h * 0.45), (r * 0.96, h - 0.62), (r * 0.45, h - 0.3), (0.0, h)]
        log = C.emit(a, f"log {i}", C.bm_lathe(prof, 7), [wood, tip], C.xform((x, 0, 0), rot), True)
        for p in log.data.polygons:
            if p.center.z > h - 0.6:
                p.material_index = 1
        sit(log)
        R = C.xform((x, 0, 0), rot)
        C.cylinder(a, f"lashing {i}", r + 0.03, 0.14, tip, loc=tuple(R @ Vector((0, 0, 2.55))), rot=rot, sides=6,
                   bevel=0.0)
    for z in (0.85, 2.3):
        C.box(a, f"rail {z}", (M - 0.1, 0.2, 0.2), wood, loc=(0, 0.3, z), bevel=0.03)
    for sx in (-1.3, 1.3):
        sit(C.beam(a, f"brace {sx}", (sx, 1.55, 0.0), (sx, 0.32, 2.3), 0.18, 0.18, wood, bevel=0.02))
    C.box(a, "iron band", (M - 0.16, 0.12, 0.24), iron, loc=(0, -0.22, 1.45), bevel=0.02)
    for i, x in enumerate(xs[::2]):
        C.cylinder(a, f"rivet {i}", 0.05, 0.06, iron, loc=(x, -0.29, 1.45), rot=(90, 0, 0), sides=6, bevel=0.0)
    for sx in (-1, 1):
        horn(a, f"tusk {sx}", (sx * 1.55, -0.2, 1.5), (sx * 1.6, -0.85, 1.55), (sx * 1.35, -1.05, 2.15), 0.1, bone,
             n=6, sides=6, power=0.8)
        horn(a, f"low tusk {sx}", (sx * 0.75, -0.2, 1.4), (sx * 0.85, -0.7, 1.3), (sx * 0.95, -0.9, 1.75), 0.07,
             bone, n=5, sides=5)
    skull(a, "skull", (0, -0.36, 1.95), 1.35, bone, bas)
    for i, x in enumerate((-1.6, -0.5, 0.6, 1.65)):
        rock_at(a, f"berm {i}", (1.25, 0.7, 0.42), ash, x, rng.uniform(-0.25, -0.05), 0.0, rz=rng.uniform(-15, 15),
                detail=0, jag=0.15)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-404
def build_bone_gate(lib, loc):
    a = C.begin_asset(lib, "ENV-404", "Ashlands bone gate", location=loc, max_tris=3000)
    bone, iron, bas, cloth, rust, lava = A("bone"), A("iron"), A("basalt"), A("red_cloth"), A("rust"), A("lava_glow")
    rng = a.rng
    tusk = {}
    for s in (-1, 1):
        p = ((s * 3.0, 0.0, 0.9), (s * 4.3, -0.9, 5.4), (s * 0.4, -0.35, 7.7))
        horn(a, f"great tusk {s}", *p, 0.58, bone, n=11, sides=8, power=0.85, r_tip=0.04)
        tusk[s] = bez(*p, 200)
        rock_at(a, f"plinth {s}", (2.0, 2.0, 1.5), bas, s * 3.05, 0.05, 0.0, rz=rng.uniform(0, 360))
        C.cylinder(a, f"collar {s}", 0.66, 0.42, iron, loc=(s * 3.08, -0.03, 1.4), sides=10, bevel=0.03)
        C.cylinder(a, f"collar band {s}", 0.6, 0.16, rust, loc=(s * 3.15, -0.08, 2.0), sides=10, bevel=0.0)
        horn(a, f"plinth tusk {s}", (s * 3.4, -0.45, 0.9), (s * 4.1, -1.1, 1.0), (s * 4.45, -1.35, 1.75), 0.16,
             bone, n=5, sides=6)
    zl = 4.4
    cx, cy, _ = min(tusk[1], key=lambda p: abs(p[2] - zl))
    C.box(a, "lintel", (2 * cx, 0.5, 0.42), iron, loc=(0, cy, zl), bevel=0.04)
    for i, x in enumerate((-1.6, -0.8, 0.8, 1.6)):
        spike(a, f"lintel spike {i}", (x, cy, zl + 0.15), (x * 1.05, cy - 0.1, zl + 0.75), 0.09, iron)
    C.box(a, "sill", (2 * cx + 0.9, 0.9, 0.3), bas, loc=(0, cy, 0.15), bevel=0.04)
    inner = cx - 0.55
    ribs = [-inner + 2 * inner * i / 7 for i in range(8)]
    for i, x in enumerate(ribs):
        bulge = -0.28 if x < 0 else 0.28
        horn(a, f"rib {i}", (x, cy, 0.12), (x + bulge, cy - 0.38, 2.2), (x, cy, zl), 0.11, bone, n=7, sides=6,
             power=0.0, r_tip=0.0)
    for z in (1.3, 3.1):
        for s in (-1, 1):
            C.box(a, f"strap {s} {z}", (inner + 0.1, 0.32, 0.18), iron, loc=(s * (inner / 2 + 0.02), cy - 0.16, z),
                  bevel=0.02)
    tip = tusk[1][-1]
    C.box(a, "crown collar", (1.5, 0.95, 0.85), iron, loc=(0, tip[1] + 0.05, tip[2] - 0.3), bevel=0.06)
    C.box(a, "crown band", (1.6, 1.0, 0.18), rust, loc=(0, tip[1] + 0.05, tip[2] - 0.2), bevel=0.0)
    for i, x in enumerate((-0.45, 0.0, 0.45)):
        spike(a, f"crown spike {i}", (x, tip[1] + 0.05, tip[2] + 0.05),
              (x * 1.4, tip[1] + 0.05, tip[2] + (0.95 if i == 1 else 0.65)), 0.13, iron, sides=6)
    skull(a, "gate skull", (0, cy - 0.05, zl + 0.18), 3.3, bone, bas, eye=lava)
    for s in (-1, 1):
        bx = s * (cx - 0.75)
        C.banner(a, f"banner {s}", 0.95, 2.3, cloth, loc=(bx, cy - 0.26, zl), thickness=0.04, wave=0.012,
                 columns=4)
        orc_crest(a, f"crest {s}", (bx, cy - 0.3, zl - 0.75), 1.15, bone, bas, depth=0.03)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-405
def build_cave_mouth(lib, loc):
    a = C.begin_asset(lib, "ENV-405", "Ashlands underground fortress cave mouth", location=loc, max_tris=3000,
                      props={"eldoria_snap": "3 modules wide along X; rear face meets a hillside"})
    bas, ash, wood, iron, cloth, lava = A("basalt"), A("ash"), A("wood"), A("iron"), A("red_cloth"), A("lava_glow")
    rng = a.rng
    W2 = 3 * M / 2
    w, h = 4.2, 4.8
    spring = h - w / 2
    D = 3.0
    top = []
    steps = [0.0, 0.5, -0.3, 0.7, 0.2, 1.1, -0.2, 0.9, 0.4, -0.4, 0.6, 0.0, 0.8, -0.3, 0.3, 0.1, 0.0]
    for i in range(17):
        x = -W2 + 0.3 + (2 * W2 - 0.6) * i / 16
        top.append((x, 2.9 + 4.6 * (1 - (x / W2) ** 2) ** 0.8 + steps[i] + rng.uniform(-0.2, 0.2)))
    out = [(-W2, 0.0), (-W2 + 0.12, 1.7)] + top + [(W2 - 0.1, 1.8), (W2, 0.0), (w / 2, 0.0), (w / 2, spring)]
    for i in range(1, 8):
        t = math.pi * i / 8
        out.append((w / 2 * math.cos(t), spring + w / 2 * math.sin(t)))
    out += [(-w / 2, spring), (-w / 2, 0.0)]
    C.slab(a, "rock face", out, D, bas, bevel=0.12)
    fy = -D / 2
    R = w / 2 + 0.6
    for i in range(9):
        t = 180.0 * i / 8
        key = i == 4
        s = 1.3 if key else 1.0
        tr = math.radians(t)
        C.rock(a, f"arch stone {i}", (1.05 * s, 0.9 * s, 1.35 * s), ash if i % 2 else bas,
               loc=(R * math.cos(tr), fy - 0.1, spring + R * math.sin(tr)), rot=(0, 90 - t, 0), detail=0, jag=0.25,
               flat_bottom=False)
    ledges = [(-4.7, 2.3, 12, 3.4), (-3.3, 4.9, -8, 3.0), (4.6, 2.1, -10, 3.2), (3.4, 5.0, 9, 2.8),
              (-1.2, 7.0, 4, 3.4), (5.6, 4.0, -18, 1.8)]
    for i, (x, z, tilt, wdt) in enumerate(ledges):
        C.rock(a, f"ledge {i}", (wdt, 1.1, 1.5), ash if i % 2 else bas, loc=(x, fy + 0.05, z), rot=(0, tilt, 0),
               detail=1, jag=0.3, flat_bottom=False)
    for i, (x, y, sz) in enumerate(((-5.3, -1.7, (2.3, 1.9, 2.0)), (5.4, -1.6, (2.2, 1.8, 1.8)),
                                    (-3.9, -1.9, (1.3, 1.1, 0.9)), (3.85, -2.0, (1.2, 1.0, 0.8)))):
        rock_at(a, f"foot rock {i}", sz, ash if i < 2 else bas, x, y, 0.0, rz=rng.uniform(0, 360),
                detail=1 if i < 2 else 0, jag=0.32)
    for i, x in enumerate((-4.2, 0.6, 4.4)):
        zt = 2.9 + 4.6 * (1 - (x / W2) ** 2) ** 0.8
        rock_at(a, f"crown rock {i}", (3.0, 2.6, 1.9), ash if i == 1 else bas, x, rng.uniform(-0.4, 0.3), zt - 0.6,
                rz=rng.uniform(0, 360), jag=0.32)
    # iron-banded door, inset in the opening
    dy, pw = -0.1, w / 6
    for i in range(6):
        x0 = -w / 2 + i * pw
        xo = max(abs(x0), abs(x0 + pw))
        zt = arch_z(w - 0.06, spring, xo)
        # plank(): width runs along local Y, thick along local X -> after rot Y 90 thick is the board width
        C.plank(a, f"door plank {i}", zt, 0.14, pw - 0.03, wood, loc=(x0 + pw / 2, dy, zt / 2), rot=(0, 90, 0),
                jitter=0.008, bevel=0.0)
    C.box(a, "door backing", (w + 0.2, 0.12, spring + w / 2 + 0.1), bas, loc=(0, 0.35, (spring + w / 2 + 0.1) / 2),
          bevel=0.0)  # dark plate behind the stepped plank tops; its corners sit inside the rock slab
    for k, z in enumerate((0.9, 2.1, 3.3)):
        half = min(w / 2, math.sqrt(max(0.0, (w / 2) ** 2 - max(0.0, z + 0.1 - spring) ** 2))) - 0.06
        C.box(a, f"door band {k}", (2 * half, 0.07, 0.2), iron, loc=(0, dy - 0.1, z), bevel=0.0)
        for sx in (-1, 1):
            spike(a, f"door spike {k}{sx}", (sx * 0.9, dy - 0.12, z), (sx * 0.9, dy - 0.55, z), 0.06, iron)
    C.box(a, "door seam", (0.14, 0.07, spring + w / 2 - 0.1), iron, loc=(0, dy - 0.1, (spring + w / 2 - 0.1) / 2),
          bevel=0.0)
    for sx in (-1, 1):
        C.torus(a, f"door ring {sx}", 0.16, 0.035, iron, loc=(sx * 0.38, dy - 0.17, 1.55), rot=(90, 0, 0), seg=8,
                rseg=4)
    C.box(a, "threshold", (w, 1.4, 0.2), bas, loc=(0, -0.85, 0.1), bevel=0.03)
    C.box(a, "outer step", (w + 1.6, 0.9, 0.2), bas, loc=(0, fy - 0.4, 0.1), bevel=0.03)
    for i in range(5):
        t = math.radians(35 + 27.5 * i)
        c, s = math.cos(t), math.sin(t)
        spike(a, f"arch spike {i}", (c * (R + 0.2), fy - 0.3, spring + s * (R + 0.2)),
              (c * (R + 1.7), fy - 1.0, spring + s * (R + 1.7)), 0.13, iron)
    for sx in (-1, 1):
        for k in range(3):
            x = sx * (3.1 + 0.55 * k)
            sit(spike(a, f"stake {sx}{k}", (x, fy - 0.6, 0.1), (x + sx * 0.15, fy - 1.6, 1.5 - 0.15 * k), 0.12, wood,
                      sides=6))
        px = sx * 3.55
        C.beam(a, f"banner pole {sx}", (px, fy + 0.4, 5.3), (px, fy - 0.9, 5.3), 0.12, 0.12, iron, bevel=0.0)
        C.banner(a, f"banner {sx}", 1.3, 2.9, cloth, loc=(px, fy - 0.75, 5.3), thickness=0.04, wave=0.012, columns=4)
        orc_crest(a, f"crest {sx}", (px, fy - 0.79, 4.25), 1.55, ash, bas, depth=0.03, eye=lava)
        bx = sx * 2.85
        C.lathe(a, f"brazier {sx}", [(0.36, 0.0), (0.12, 0.14), (0.1, 0.8), (0.42, 0.98), (0.52, 1.22), (0.0, 1.22)],
                iron, loc=(bx, fy - 1.2, 0.0), sides=8)
        rock_at(a, f"brazier coals {sx}", (0.8, 0.8, 0.36), lava, bx, fy - 1.2, 1.1, detail=0, jag=0.2)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-406
def build_banner_post(lib, loc):
    a = C.begin_asset(lib, "ENV-406", "Ashlands spiked banner post", location=loc, max_tris=1500)
    wood, iron, cloth, bone, bas, hide = A("wood"), A("iron"), A("red_cloth"), A("bone"), A("basalt"), A("hide")
    rng = a.rng
    for i, (x, y, s) in enumerate(((0.32, -0.1, 0.75), (-0.3, 0.2, 0.7), (0.0, 0.42, 0.6))):
        rock_at(a, f"cairn {i}", (s, s * 0.9, s * 0.75), bas, x, y, 0.0, rz=rng.uniform(0, 360))
    rock_at(a, "cairn cap", (0.5, 0.45, 0.35), bas, 0.05, 0.1, 0.38, rz=40, detail=0)
    C.cylinder(a, "pole", 0.1, 4.6, wood, loc=(0, 0, 2.3), sides=8, bevel=0.015)
    for z in (1.0, 2.2):
        C.cylinder(a, f"band {z}", 0.122, 0.11, iron, loc=(0, 0, z), sides=8, bevel=0.0)
    C.cylinder(a, "lashing", 0.125, 0.16, hide, loc=(0, 0, 1.55), sides=8, bevel=0.0)
    C.box(a, "crossbar", (1.7, 0.3, 0.17), wood, loc=(0, 0, 4.05), bevel=0.03)
    C.banner(a, "banner", 1.25, 2.45, cloth, loc=(0, -0.165, 4.05), thickness=0.04, wave=0.012, columns=4,
             tail="swallow")
    orc_crest(a, "crest", (0, -0.19, 3.2), 1.6, bone, bas)
    for sx in (-1, 1):
        spike(a, f"bar spike {sx}", (sx * 0.78, 0, 4.1), (sx * 0.9, 0, 4.85), 0.05, iron)
        skull(a, f"bar skull {sx}", (sx * 0.81, 0.0, 4.2), 1.0, bone, bas, rz=sx * 12, tusks=False)
        spike(a, f"bar side spike {sx}", (sx * 0.8, 0, 4.05), (sx * 1.3, 0, 4.2), 0.05, iron)
        horn(a, f"tusk {sx}", (sx * 0.05, -0.02, 1.5), (sx * 0.5, -0.12, 1.55), (sx * 0.58, -0.18, 2.1), 0.065, bone,
             n=5, sides=6, power=0.8)
    skull(a, "top skull", (0, 0.0, 4.56), 1.25, bone, bas)
    spike(a, "top spike", (0, 0, 4.5), (0, 0, 5.3), 0.05, iron)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-407
def build_war_drum(lib, loc):
    a = C.begin_asset(lib, "ENV-407", "Ashlands war drum on a stand", location=loc, max_tris=1500)
    wood, hide, iron, cloth, bone, bas = A("wood"), A("hide"), A("iron"), A("red_cloth"), A("bone"), A("basalt")
    z0 = 0.62
    for sx in (-1, 1):
        for sy in (-1, 1):
            sit(C.beam(a, f"leg {sx}{sy}", (sx * 0.66, sy * 0.66, 0.0), (sx * 0.42, sy * 0.42, z0 + 0.04), 0.13, 0.13,
                       wood, bevel=0.02))
    for s in (-1, 1):
        C.box(a, f"frame x {s}", (1.12, 0.12, 0.12), wood, loc=(0, s * 0.42, z0 - 0.02), bevel=0.02)
        C.box(a, f"frame y {s}", (0.12, 1.12, 0.12), wood, loc=(s * 0.42, 0, z0 - 0.02), bevel=0.02)
    prof = [(0.5, 0.0), (0.6, 0.2), (0.64, 0.4), (0.61, 0.6), (0.55, 0.78)]
    C.lathe(a, "drum body", [(p[0], z0 + p[1]) for p in prof], wood, sides=12)
    top = z0 + 0.78
    C.cylinder(a, "top hoop", 0.575, 0.08, iron, loc=(0, 0, top - 0.03), sides=12, bevel=0.0)
    C.cylinder(a, "bottom hoop", 0.525, 0.08, iron, loc=(0, 0, z0 + 0.04), sides=12, bevel=0.0)
    C.lathe(a, "drum skin", [(0.55, top - 0.02), (0.54, top + 0.03), (0.3, top + 0.055), (0.0, top + 0.06)], hide,
            sides=12)
    lace = []
    n = 8
    for i in range(n):
        ta, tb = 2 * math.pi * i / n, 2 * math.pi * (i + 0.5) / n
        tm1, tm2 = (ta + tb) / 2, tb + math.pi / (2 * n)
        lace += [(0.585 * math.cos(ta), 0.585 * math.sin(ta), top - 0.1),
                 (0.655 * math.cos(tm1), 0.655 * math.sin(tm1), z0 + 0.42),
                 (0.535 * math.cos(tb), 0.535 * math.sin(tb), z0 + 0.1),
                 (0.655 * math.cos(tm2), 0.655 * math.sin(tm2), z0 + 0.42)]
    C.tube(a, "lacing", lace, 0.022, cloth, closed=True, sides=4)
    skull(a, "drum skull", (0, -0.7, z0 + 0.16), 1.45, bone, bas)
    C.banner(a, "skirt", 0.72, 0.45, cloth, loc=(0, -0.47, z0 - 0.02), thickness=0.03, wave=0.01, columns=3,
             tail="point")
    for sx in (-1, 1):
        horn(a, f"stand tusk {sx}", (sx * 0.45, -0.45, z0 - 0.04), (sx * 0.75, -0.62, z0 + 0.2),
             (sx * 0.72, -0.72, z0 + 0.62), 0.055, bone, n=5, sides=5)
    for i, (p0, p1) in enumerate((((-0.32, -0.22), (0.3, 0.18)), ((-0.28, 0.25), (0.34, -0.12)))):
        z = top + 0.1 + 0.05 * i
        C.tube(a, f"bone stick {i}", [(p0[0], p0[1], z), ((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, z),
                                       (p1[0], p1[1], z)], [0.05, 0.03, 0.04], bone, sides=6)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-408
def build_tent(lib, loc):
    a = C.begin_asset(lib, "ENV-408", "Ashlands hide tent orc hut", location=loc, max_tris=1500)
    hide, bone, bas, lava, cloth = A("hide"), A("bone"), A("basalt"), A("lava_glow"), A("red_cloth")
    pale = C.material("Ashlands | pale hide", "#9C7B56", 0.85)
    rng = a.rng
    prof = [(2.05, 0.0), (1.62, 0.75), (1.12, 1.65), (0.62, 2.5), (0.28, 3.0), (0.0, 3.08)]
    bm = C.bm_lathe(prof, 12, start_deg=-60)
    for v in bm.verts:
        r = math.hypot(v.co.x, v.co.y)
        if r < 1e-6:
            continue
        ang = math.degrees(math.atan2(v.co.y, v.co.x))
        k = round((ang + 60) / 30) % 12
        if k % 2 == 1:
            f = 0.86 if v.co.z < 2.9 else 0.95
            v.co.x *= f
            v.co.y *= f
    cover = C.emit(a, "cover", bm, [hide, pale, bas], smooth=False)
    for p in cover.data.polygons:
        ang = math.degrees(math.atan2(p.center.y, p.center.x))
        sector = int(((ang + 60) % 360) // 60)
        band = 0 if p.center.z < 0.75 else (1 if p.center.z < 1.65 else 2)
        p.material_index = 2 if p.center.z > 2.45 else (sector + band) % 2
    tips = []
    for i in range(6):
        t = math.radians(-60 + 60 * i)
        c, s = math.cos(t), math.sin(t)
        z_end = 3.95 + 0.15 * (i % 2)
        p0, p2 = Vector((2.35 * c, 2.35 * s, 0.0)), Vector((2.35 * c, 2.35 * s, 0.0)).lerp(
            Vector((0.15 * c, 0.15 * s, 3.2)), z_end / 3.2)
        mid = p0.lerp(p2, 0.5) + Vector((c, s, 0)) * 0.06
        sit(C.tube(a, f"bone pole {i}", [tuple(p0), tuple(mid), tuple(p2)], [0.1, 0.075, 0.085], bone, sides=6))
        C.lathe(a, f"pole knob {i}", [(0.0, -0.1), (0.12, -0.06), (0.13, 0.04), (0.0, 0.1)], bone, loc=tuple(p2),
                sides=6)
        tips.append(p2)
    for i in (1, 4):
        p = tips[i]
        ang = math.degrees(math.atan2(p.y, p.x))
        C.banner(a, f"rag {i}", 0.26, 0.75, cloth, loc=(p.x, p.y, p.z - 0.06), rot=(0, 0, ang + 90 + 180),
                 thickness=0.03, wave=0.01, columns=2, tail="point")
    slope = math.degrees(math.atan(0.86 * (2.05 - 1.62) / 0.75))
    door = [(-0.5, 0.0), (0.5, 0.0), (0.5, 0.85)] + [(0.5 * math.cos(math.pi * i / 6), 0.85 + 0.5 * math.sin(
        math.pi * i / 6)) for i in range(1, 6)] + [(-0.5, 0.85)]
    C.slab(a, "doorway", door, 0.3, bas, loc=(0, -0.86 * 2.05 + 0.1, 0.0), rot=(-slope, 0, 0))
    for sx in (-1, 1):
        sit(horn(a, f"door tusk {sx}", (sx * 0.68, -1.86, 0.0), (sx * 0.82, -1.75, 1.2), (sx * 0.12, -1.25, 1.75),
                 0.09, bone, n=6, sides=6, power=0.7))
    skull(a, "door skull", (0, -1.18, 1.55), 1.35, bone, bas)
    for i in range(11):
        t = math.radians(-90 + 32 + 26.7 * i)
        rock_at(a, f"hem stone {i}", (0.5, 0.42, 0.32), bas, 2.0 * math.cos(t), 2.0 * math.sin(t), 0.0,
                rz=rng.uniform(0, 360), detail=0, jag=0.18)
    fx, fy = 1.55, -2.95
    for i, (x, y, _) in enumerate(C.around(6, 0.5, 15)):
        rock_at(a, f"fire stone {i}", (0.3, 0.26, 0.22), bas, fx + x, fy + y, 0.0, rz=rng.uniform(0, 360), detail=0)
    rock_at(a, "embers", (0.62, 0.6, 0.18), lava, fx, fy, 0.0, detail=0, jag=0.2)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-409
def build_dragon_cave(lib, loc):
    a = C.begin_asset(lib, "ENV-409", "Ashlands dragon cave entrance", location=loc, max_tris=3000,
                      props={"eldoria_hero": True})
    bas, ash, bone, lava, rust = A("basalt"), A("ash"), A("bone"), A("lava_glow"), A("rust")
    rng = a.rng
    rock_at(a, "hill", (11.5, 8.5, 7.0), bas, 0.0, 3.0, 0.0, detail=2, jag=0.26)
    face = [(-5.0, 0.0), (-5.3, 1.4), (-4.95, 2.8)]
    face += [(4.6 * math.cos(math.radians(d)) * (1 + (0.04 * rng.uniform(-1, 1) if 0 < d < 180 else 0)),
              3.6 + 3.6 * math.sin(math.radians(d)) * (1 + (0.05 * rng.uniform(-1, 1) if 0 < d < 180 else 0)))
             for d in range(180, -1, -15)]
    face += [(4.95, 2.8), (5.3, 1.4), (5.0, 0.0), (2.6, 0.0), (2.85, 1.3), (2.5, 2.5), (1.5, 3.1), (0.0, 3.35),
             (-1.5, 3.1), (-2.5, 2.5), (-2.85, 1.3), (-2.6, 0.0)]
    C.slab(a, "skull face", face, 2.4, ash, loc=(0, -1.0, 0), bevel=0.15)
    C.box(a, "throat", (5.8, 0.8, 3.5), bas, loc=(0, 0.1, 1.75), bevel=0.0)
    C.box(a, "ember floor", (5.2, 2.3, 0.1), lava, loc=(0, -1.0, 0.05), bevel=0.0)
    for i, (x, y) in enumerate(((-1.2, -0.5), (0.9, -0.8), (0.1, -0.2), (1.9, -0.4))):
        rock_at(a, f"ember rock {i}", (0.6, 0.5, 0.35), lava if i % 2 == 0 else bas, x, y, 0.05, detail=0,
                rz=rng.uniform(0, 360))
    for sx in (-1, 1):
        C.cylinder(a, f"eye socket {sx}", 0.9, 0.3, bas, loc=(sx * 2.05, -2.25, 4.45), rot=(90, 0, 0), sides=8,
                   bevel=0.03)
        C.gem(a, f"ember eye {sx}", 0.34, 0.22, 0.1, lava, loc=(sx * 2.05, -2.45, 4.4), rot=(90, 0, 0), sides=6)
        C.rock(a, f"brow {sx}", (2.9, 1.3, 0.95), ash, loc=(sx * 2.05, -2.2, 5.45), rot=(0, -sx * 17, 0), detail=1,
               jag=0.2, flat_bottom=False)
        rock_at(a, f"cheek {sx}", (1.9, 1.5, 1.2), ash, sx * 3.85, -2.05, 2.0, rz=sx * 10, jag=0.15)
        nostril = [(0.0, 0.0), (sx * 0.4, 0.7), (sx * -0.05, 0.55)]
        C.slab(a, f"nostril {sx}", [(sx * 0.18 + u, v) for u, v in nostril], 0.2, bas, loc=(0, -2.25, 3.7))
        horn(a, f"horn {sx}", (sx * 3.9, -0.7, 4.8), (sx * 6.4, 0.2, 7.0), (sx * 5.5, 2.7, 9.0), 0.78, bone, n=10,
             sides=8, power=0.9)
        C.cylinder(a, f"horn ring {sx}", 0.72, 0.25, rust, loc=(sx * 4.2, -0.62, 5.2), rot=(0, sx * 40, 0), sides=8,
                   bevel=0.0)
        for x, L, r in ((2.0, 1.5, 0.34), (1.1, 0.85, 0.22), (0.35, 0.55, 0.17)):
            zt = 3.35 if x < 1.5 else (3.1 - (x - 1.5) * 0.6)
            spike(a, f"fang {sx}{x}", (sx * x, -2.0, zt + 0.35), (sx * x * 0.96, -2.3, zt - L), r, bone, sides=6)
        for x, L in ((1.6, 1.0), (0.7, 0.7)):
            spike(a, f"low fang {sx}{x}", (sx * x, -2.55, 0.35), (sx * x * 1.03, -2.7, 0.45 + L), 0.22, bone, sides=6)
        rock_at(a, f"base rock {sx}", (2.2, 1.8, 1.6), bas, sx * 5.4, -2.2, 0.0, rz=rng.uniform(0, 360))
        rock_at(a, f"scree {sx}", (1.0, 0.9, 0.6), ash, sx * 4.2, -3.3, 0.0, rz=rng.uniform(0, 360), detail=0)
    rock_at(a, "jaw lip", (6.6, 1.5, 0.75), ash, 0.0, -2.6, 0.0, jag=0.12)
    for x in (-1.5, 0.0, 1.5):
        zt = 3.6 + 3.6 * math.sqrt(max(0.0, 1 - (x / 4.6) ** 2))
        spike(a, f"crest spike {x}", (x, -1.1, zt - 0.4), (x * 1.15, -0.4, zt + 1.1), 0.32, bone, sides=6)
    for i, x in enumerate((-3.3, 2.9)):
        sit(horn(a, f"old rib {i}", (x - 0.5, -3.6, 0.1), (x + 0.1, -4.3, 0.85), (x + 0.6, -3.7, 0.1), 0.09, bone,
                 n=6, sides=5, power=0.0, r_tip=0.07))
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-410
def build_dead_tree(lib, loc):
    a = C.begin_asset(lib, "ENV-410", "Ashlands charred dead tree", location=loc, max_tris=1500)
    char, ash, lava, wood = A("basalt"), A("ash"), A("lava_glow"), A("wood")
    rng = a.rng
    sides = 9
    prof = [(0.72, 0.0), (0.5, 0.3), (0.4, 0.9), (0.36, 1.8), (0.3, 2.7), (0.23, 3.5), (0.13, 4.2), (0.0, 4.5)]
    bm = C.bm_lathe(prof, sides)
    for v in bm.verts:
        z = v.co.z
        s = 1.0 + 0.26 * noise.noise(Vector((v.co.x * 1.7, v.co.y * 1.7, z * 0.9 + 4.1)))
        v.co.x = v.co.x * s + 0.32 * (z / 4.5) ** 2
        v.co.y = v.co.y * s + 0.12 * math.sin(z * 1.3)
    bm.verts.ensure_lookup_table()
    rings = [[bm.verts[i * sides + j].co.copy() for j in range(sides)] for i in range(len(prof) - 1)]
    C.emit(a, "trunk", bm, char, smooth=False)

    def axis(z):
        return Vector((0.32 * (z / 4.5) ** 2, 0.12 * math.sin(z * 1.3), z))

    for j, top in ((7, 4), (2, 3)):
        for k in range(1, top):
            C.beam(a, f"ember crack {j}{k}", rings[k][j], rings[k + 1][j], 0.07, 0.07, lava, bevel=0.0)
    branches = [(2.0, 20, 1.6, 0.9, 0.16), (2.6, 150, 1.5, 1.1, 0.14), (3.3, 260, 1.2, 1.0, 0.12),
                (3.8, 80, 1.0, 0.9, 0.1), (1.3, 300, 0.7, 0.3, 0.15)]
    for i, (z, az, L, up, r) in enumerate(branches):
        t = math.radians(az)
        d = Vector((math.cos(t), math.sin(t), 0))
        p0 = axis(z)
        p1 = p0 + d * L * 0.4 + Vector((0, 0, up * 0.3))
        p2 = p0 + d * L * 0.75 + Vector((rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2), up * 0.75))
        p3 = p0 + d * L + Vector((0, 0, up))
        if i == 4:  # snapped stub with raw wood showing
            C.tube(a, f"stub {i}", [tuple(p0), tuple(p1), tuple(p2)], [r, r * 0.85, r * 0.8], char, sides=6)
            dd = (p2 - p1).normalized()
            C.tube(a, "stub wood", [tuple(p2 - dd * 0.03), tuple(p2 + dd * 0.04)], [r * 0.72, r * 0.6], wood, sides=6)
            continue
        C.tube(a, f"branch {i}", [tuple(p) for p in (p0, p1, p2, p3)], [r, r * 0.7, r * 0.4, 0.0], char, sides=6)
        if i < 2:
            q = p1.lerp(p2, 0.5)
            side = Vector((-d.y, d.x, 0)) * (1 if i else -1)
            C.tube(a, f"twig {i}", [tuple(q), tuple(q + side * 0.35 + Vector((0, 0, 0.35))),
                                    tuple(q + side * 0.55 + d * 0.2 + Vector((0, 0, 0.75)))], [r * 0.5, r * 0.3, 0.0],
                   char, sides=5)
    for i, (x, y, _) in enumerate(C.around(5, 1.0, 35)):
        d = Vector((x, y, 0))
        C.tube(a, f"root {i}", [(x * 0.2, y * 0.2, 0.5), tuple(d * 0.62 + Vector((0, 0, 0.2))),
                                tuple(d * 1.15 + Vector((0, 0, 0.06)))], [0.22, 0.13, 0.0], char, sides=5)
    rock_at(a, "ash mound", (2.6, 2.4, 0.38), ash, 0.05, 0.0, 0.0, detail=1, jag=0.12)
    for i, (x, y) in enumerate(((0.75, -0.75), (-0.85, -0.45), (0.3, 0.95))):
        rock_at(a, f"ember {i}", (0.26, 0.22, 0.14), lava, x, y, 0.1, detail=0)
    for i, (x, y) in enumerate(((1.25, 0.45), (-1.1, 0.8))):
        rock_at(a, f"charred rock {i}", (0.55, 0.45, 0.4), char, x, y, 0.0, detail=0, rz=rng.uniform(0, 360))
    return C.finish_asset(a, join="material", recenter=True)


BUILDERS = {
    "ENV-401": build_lava_river, "ENV-402": build_spires, "ENV-403": build_palisade, "ENV-404": build_bone_gate,
    "ENV-405": build_cave_mouth, "ENV-406": build_banner_post, "ENV-407": build_war_drum, "ENV-408": build_tent,
    "ENV-409": build_dragon_cave, "ENV-410": build_dead_tree,
}


def run(library):
    for i, (cid, name, _) in enumerate(CATALOG):
        stats = BUILDERS[cid](library, C.grid_position(i, columns=5, spacing=22.0))
        print(f"BUILT {cid} {name}: {stats.get('tris')} tris, dims {stats.get('dims')}, ok={stats['ok']} "
              f"{stats['issues']}")


def write_spec(path, results):
    by_id = {r["id"]: r for r in results}
    assets = []
    for cid, name, budget in CATALOG:
        r = by_id[cid]
        assets.append({
            "id": cid, "kind": "ENV", "name": name, "category": "environment", "status": "new-ashlands",
            "owner": "ashlands kit (tools/gen/ashlands.py)", "provenance": "procedural", "origin": "ground",
            "budget": "hero" if budget > 1500 else "module", "maxTriangles": budget, "triangles": r["tris"],
            "materials": len(r["materials"]), "dimensions": [round(d, 3) for d in r["dims"]],
        })
    spec = {
        "kit": KIT, "version": 1, "source": f"assets/source/{BLEND_NAME}", "generator": "tools/gen/ashlands.py",
        "validator": "tools/gen/validate_kit.py", "libraryCollection": C.LIBRARY_COLLECTION,
        "rootPrefix": C.ROOT_PREFIX, "units": "1 Blender unit = 1 m, Z up, front -Y; module 16 studs = 4.48 m",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed "
                   "(see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "approval": "candidate - not imported, not uploaded", "provenance": "procedural",
        "styleReference": "docs/WORLD-DESIGN.md Ashlands row; concept boards viewed as style reference only, "
                          "nothing copied or embedded",
        "idRanges": {"ENV-400..": "ashlands"},
        "budgets": {"module": list(C.BUDGETS["module"]), "hero": list(C.BUDGETS["hero"])},
        "assets": assets,
    }
    Path(path).write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")
    print(f"SPEC {path}")


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    spec_path = None
    if "--spec" in argv:
        i = argv.index("--spec")
        spec_path = argv[i + 1]
        del argv[i:i + 2]
    results = C.main(run, BLEND_NAME, argv=argv)
    if spec_path:
        write_spec(spec_path, results)
