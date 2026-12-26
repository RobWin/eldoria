"""Ashlands (orc realm) blockout kit, first slice: 2 landmarks + 7 scatter pieces. Generator AND driver.

  blender --background --factory-startup --disable-autoexec --python tools/gen/ashlands_kit.py -- \
      [--only env-ashlands-war-gate,...] [--replace] [--no-previews]

Executed by Blender's bundled Python only. Imports tools/gen/common.py and tools/gen/gv_lib.py READ-ONLY
(neither is edited). Same conventions as the Greenvale hero slice (docs/GREENVALE-HERO-KIT.md): authored in
metres on the 16-stud (4.48 m) grid and scaled by 1/0.28 on save so 1 Blender unit = 1 stud; front = -Y,
long axis +X; every module < 64 studs per axis; at most 6 materials per module (10 per assembled asset);
pivots at the grid-cell corner for modules (ground at the centre for scatter); hidden collision proxies;
static only.

Only ids starting with `env-ashlands-` that are registered in BUILDERS are ever written. An existing
`.blend` is only overwritten with --replace AND only if its spec was written by this generator; a foreign
id (any other prefix, or an `env-ashlands-` id owned by another generator) is refused.

Palette and texture: the flat Ashlands materials defined in this file are only the authoring palette; before QA every
asset is mapped onto the Ashlands trim sheet by tools/gen/ashlands_trim.py (convention: docs/TRIM-SHEET-CONVENTION.md).
"ember orange" and the "lava crust" cracks are baked colour, NOT emissive; the glow/_Neon material is a recorded later step.
"""
from __future__ import annotations

import json
import math
import random
import sys

sys.dont_write_bytecode = True
from pathlib import Path  # noqa: E402

import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import gv_lib  # noqa: E402  (read-only import; sets the shared per-asset material cap to 10)
import ashlands_trim as AT  # noqa: E402  (Ashlands trim sheet; reuses gv_trim read-only)
from gv_lib import Build, MOD, REPO  # noqa: E402

GENERATOR = "tools/gen/ashlands_kit.py"
ID_PREFIX = "env-ashlands-"

# --------------------------------------------------------------------------- palette (flat colours)
PAL = {
    "basalt": ("#2E2A2B", 0.92, 0.0),
    "basalt dark": ("#1D1A1B", 0.95, 0.0),
    "basalt blocks": ("#3B3637", 0.93, 0.0),
    "lava crust": ("#2E2A2B", 0.9, 0.0),
    "ash grey": ("#7A746E", 0.97, 0.0),
    "ash light": ("#A8A19A", 1.0, 0.0),
    "ember orange": ("#E2561B", 0.6, 0.0),      # flat colour only; emissive/_Neon variant is a later step
    "iron": ("#3F3A38", 0.55, 0.5),
    "bone": ("#CFC1A0", 0.85, 0.0),
    "obsidian": ("#141119", 0.28, 0.0),
    "char wood": ("#2B1F19", 0.95, 0.0),
    "red cloth": ("#8A2A22", 0.9, 0.0),
}


def AM(key):
    col, rough, metal = PAL[key]
    return C.material(f"Ashlands | {key}", col, rough, metal)


def B(a, name, size, mat, loc=(0, 0, 0), rot=(0, 0, 0)):
    """Flat-shaded, un-bevelled box (hard, aggressive edges)."""
    return C.box(a, name, size, mat, loc, rot, bevel=0.0, smooth=False)


def noise(i, z, seed, salt):
    return C._noise3(Vector((i * 1.7 + salt, z * 0.9, salt * 0.5)), seed)


# --------------------------------------------------------------------------- geometry helpers
def column(a, name, mats, zs, rfun, ofun=None, sides=6, jag=0.12, aj=0.12, seed=0, pole=False, twist=0.0,
           face_mat=None, cap_mat=0, loc=(0, 0, 0), rot=(0, 0, 0), chisel=0.0):
    """Faceted jagged prism/needle through the z levels `zs`. Radius rfun(z), axis offset ofun(z) -> (x, y).
    Vertex jitter is a function of (ring index i, absolute z, seed) so two modules sliced from one needle meet
    exactly. pole: last level is a single apex vertex. face_mat(k, i) -> material index of side face. chisel
    slants the top cut. Closed, manifold, flat shaded."""
    bm = bmesh.new()
    mats = list(mats) if isinstance(mats, (list, tuple)) else [mats]
    n = len(zs)
    rings = []
    for k, z in enumerate(zs):
        ox, oy = ofun(z) if ofun else (0.0, 0.0)
        if pole and k == n - 1:
            rings.append([bm.verts.new((ox, oy, z))])
            continue
        r = rfun(z)
        ring = []
        for i in range(sides):
            ang = 2 * math.pi * i / sides + twist * z + aj * (2 * math.pi / sides) * noise(i, z, seed, 3.1)
            rr = max(0.02, r * (1 + jag * noise(i, z, seed, 7.7)))
            zz = z + (chisel * rr * math.cos(ang) if (chisel and k == n - 1) else 0.0)
            ring.append(bm.verts.new((ox + rr * math.cos(ang), oy + rr * math.sin(ang), zz)))
        rings.append(ring)
    for k in range(n - 1):
        A, Bb = rings[k], rings[k + 1]
        for i in range(sides):
            j = (i + 1) % sides
            if len(Bb) == 1:
                f = bm.faces.new((A[i], A[j], Bb[0]))
            else:
                f = bm.faces.new((A[i], A[j], Bb[j], Bb[i]))
            if face_mat:
                f.material_index = face_mat(k, i) or 0
    bm.faces.new(list(reversed(rings[0]))).material_index = 0
    if len(rings[-1]) > 2:
        bm.faces.new(rings[-1]).material_index = cap_mat
    return C.emit(a, name, bm, mats, C.xform(loc, rot), smooth=False)


def shard(a, name, mats, r0, h, sides=5, rings=2, tip=0.0, lean=(0.0, 0.0), bend=(0.0, 0.0), z0=0.0, seed=0,
          jag=0.14, **kw):
    """Leaning crooked blade/column. tip = top radius fraction (0 = pointed apex)."""
    zs = [z0 + h * k / rings for k in range(rings + 1)]

    def rf(z):
        return r0 * (1 - (1 - tip) * (z - z0) / h)

    def of(z):
        t = (z - z0) / h
        return (lean[0] * t + bend[0] * math.sin(math.pi * t), lean[1] * t + bend[1] * math.sin(math.pi * t))

    return column(a, name, mats, zs, rf, of, sides, jag=jag, seed=seed, pole=tip <= 0.01, **kw)


def log(a, name, mat, x, y, h, r, lean=(0.0, 0.0), sides=5, z0=-0.05, pts=4):
    """Sharpened vertical stake / palisade log (tapering to a point)."""
    if pts == 4:
        path = [(x, y, z0), (x + lean[0] * 0.5, y + lean[1] * 0.5, h * 0.5), (x + lean[0] * 0.9, y + lean[1] * 0.9, h * 0.9),
                (x + lean[0], y + lean[1], h)]
        rad = [r, r * 0.96, r * 0.8, 0]
    else:
        path = [(x, y, z0), (x + lean[0] * 0.7, y + lean[1] * 0.7, h * 0.7), (x + lean[0], y + lean[1], h)]
        rad = [r, r * 0.85, 0]
    return C.tube(a, name, path, rad, mat, sides=sides, smooth=False)


def stake(a, name, mat, p0, p1, r, sides=4):
    """Straight pointed stake from p0 (base) to p1 (tip)."""
    mid = tuple((p0[i] + p1[i]) / 2 for i in range(3))
    return C.tube(a, name, [p0, mid, p1], [r, r * 0.8, 0], mat, sides=sides, smooth=False)


def horn(a, name, mat, base, dirx, length, r, sweep=135.0, sides=5, seg=5):
    """Curved bone horn in the XZ plane, arching outward (dirx = +-1) and tapering to a point."""
    pts, rad = [], []
    for k in range(seg + 1):
        t = k / seg
        th = math.radians(sweep) * t
        pts.append((base[0] + dirx * length * (1 - math.cos(th)), base[1], base[2] + length * math.sin(th)))
        rad.append(r * (1 - t) ** 0.8 if k < seg else 0)
    return C.tube(a, name, pts, rad, mat, sides=sides, smooth=False)


def skull(a, tag, loc, s, bone, dark):
    """Stylised orc skull facing -Y: cranium, muzzle, eye sockets, two tusks."""
    x, y, z = loc
    B(a, f"skull cranium {tag}", (0.9 * s, 0.85 * s, 0.72 * s), bone, (x, y, z), (0, 0, 0))
    B(a, f"skull muzzle {tag}", (0.62 * s, 0.5 * s, 0.34 * s), bone, (x, y - 0.5 * s, z - 0.22 * s))
    for sx in (-1, 1):
        B(a, f"skull eye {tag}{sx}", (0.2 * s, 0.1 * s, 0.2 * s), dark, (x + sx * 0.2 * s, y - 0.44 * s, z + 0.06 * s))
        stake(a, f"skull tusk {tag}{sx}", bone, (x + sx * 0.2 * s, y - 0.62 * s, z - 0.36 * s),
              (x + sx * 0.26 * s, y - 0.7 * s, z - 0.86 * s), 0.07 * s, sides=4)


def brazier(a, tag, x, y, iron, ember, scale=1.0):
    """Iron tripod bowl with an ember-orange coal pad (baked colour, not emissive; glow is a later material step)."""
    s = scale
    C.cylinder(a, f"brazier bowl {tag}", 0.24 * s, 0.5 * s, iron, loc=(x, y, 1.15 * s), sides=6, radius_top=0.55 * s, bevel=0)
    C.cylinder(a, f"brazier coals {tag}", 0.5 * s, 0.1 * s, ember, loc=(x, y, 1.38 * s), sides=6, bevel=0)
    for k in range(3):
        t = 2 * math.pi * k / 3 + 0.5
        stake(a, f"brazier leg {tag}{k}", iron, (x + 0.55 * s * math.cos(t), y + 0.55 * s * math.sin(t), 0.0),
              (x + 0.12 * s * math.cos(t), y + 0.12 * s * math.sin(t), 1.0 * s), 0.07 * s, sides=4)


def rubble(a, rnd, n, cx, cy, spread, mat, size=(0.5, 1.0), seed=0, detail=0):
    for k in range(n):
        s = rnd.uniform(*size)
        C.rock(a, f"rubble {k}", (s * 1.3, s, s * 0.7), mat, loc=(cx + rnd.uniform(-spread, spread), cy + rnd.uniform(-spread * 0.4, spread * 0.4), s * 0.22),
               rot=(0, 0, rnd.uniform(0, 180)), seed=seed + k, detail=detail, jag=0.3)


# --------------------------------------------------------------------------- LOD scaffolding (own copy)
def merge(b, a, name):
    parts = [o for o in a.objects if o.type == "MESH"]
    if len(parts) > 1:
        return C.join(a, parts, name)
    parts[0].name = parts[0].data.name = f"{b.a.name} | {name}"
    return parts[0]


def sit(o, embed):
    z0 = min(v.co.z for v in o.data.vertices)
    o.data.transform(Matrix.Translation((0, 0, -embed - z0)))


def lod_loop(b, make, levels, embed=None, cells=(1, 1, 1), role="scatter-piece", note="single mesh, ground pivot"):
    """LOD0 into the asset, other levels into hidden collections (same seeds) exported as <id>-lodN.glb."""
    make(b.a, 0)
    obj = merge(b, b.a, "MOD mesh")
    if embed is not None:
        sit(obj, embed)
    b.module("mesh", [obj], (0, 0, 0), cells, role, note)
    for n in levels:
        la = b.lod_asset(n)
        make(la, n)
        o = merge(b, la, f"LOD{n}")
        o.hide_render = True
        o["eldoria_lod"] = n
        if embed is not None:
            sit(o, embed)
    return obj


def ring_pts(cx, cy, r, z, n=6, rot=0.0):
    return [(cx + r * math.cos(rot + 2 * math.pi * i / n), cy + r * math.sin(rot + 2 * math.pi * i / n), z) for i in range(n)]


# =========================================================================== LANDMARK 1: war gate
WG_GX = 3 * MOD          # gate module x origin = 13.44
TOWER_L = dict(cx=WG_GX + 2.4, cy=MOD, r=2.5, h=11.6)
TOWER_R = dict(cx=WG_GX + 3 * MOD - 2.5, cy=MOD, r=2.2, h=9.6)


TOWER_SPEC = {
    # stepped, leaning tiers: ledge heights (radius steps down 16 % at each, upper tier sheared sideways), crown flare
    "L": dict(ledges=(3.6, 7.0), shear=((0.35, -0.25), (-0.3, 0.3)), lean=(1.0, 0.0), flare=True),
    "R": dict(ledges=(3.2, 5.9), shear=((-0.3, 0.2), (0.4, -0.3)), lean=(-0.8, 0.25), flare=False),
}


def _tower(a, tag, t, mats, seed, accent=False, iron=None, ember=None):
    cx, cy, r0, h = t["cx"], t["cy"], t["r"], t["h"]
    sp = TOWER_SPEC[tag]
    led = sp["ledges"]

    def rf(z):
        r = r0 * (1 - 0.08 * z / h) * (0.84 ** sum(1 for L in led if z > L + 0.005))
        if sp["flare"] and z > h - 1.35:
            r *= 1.24                              # corbelled fighting top
        return r

    def of(z):
        sx = sum(sp["shear"][i][0] for i, L in enumerate(led) if z > L + 0.005)
        sy = sum(sp["shear"][i][1] for i, L in enumerate(led) if z > L + 0.005)
        return (cx + sp["lean"][0] * (z / h) ** 1.4 + sx, cy + sp["lean"][1] * (z / h) ** 1.4 + sy)

    zs = [0.0, 1.8, led[0]]
    zs += [led[0] + 0.01, (led[0] + led[1]) / 2, led[1], led[1] + 0.01]
    if sp["flare"]:
        zs += [(led[1] + h) / 2 - 0.3, h - 1.4, h - 1.39, h]
    else:
        zs += [(led[1] + h) / 2, h]
    fm = (lambda k, i: 1 if (k == 0 and i % 3 == 1) else 0) if accent else None
    column(a, f"tower {tag}", mats, zs, rf, of, sides=6, jag=0.08, aj=0.1, seed=seed, chisel=0.2 if tag == "L" else 0.7,
           face_mat=fm)
    for z in led + ((h - 1.4,) if sp["flare"] else ()):
        column(a, f"tower band {tag}{z}", iron, [z - 0.5, z - 0.1], lambda zz, z=z: rf(z - 0.2) * 1.1, of, sides=6, jag=0.0, aj=0.0, seed=seed)
    return rf, of


def _crown(a, tag, t, rf, of, mat, rnd, n, lmin, lmax):
    cx, cy, h = t["cx"], t["cy"], t["h"]
    for k in range(n):
        th = 2 * math.pi * (k + rnd.uniform(-0.2, 0.2)) / n
        ln = rnd.uniform(lmin, lmax)
        ox, oy = of(h - 0.5)
        r = rf(h - 0.5) * 0.85
        p0 = (ox + r * math.cos(th), oy + r * math.sin(th), h - 0.7)
        out = (math.cos(th), math.sin(th))
        pts = [p0, (p0[0] + out[0] * ln * 0.3, p0[1] + out[1] * ln * 0.3, p0[2] + ln * 0.4),
               (p0[0] + out[0] * ln * 0.55, p0[1] + out[1] * ln * 0.55, p0[2] + ln * 0.78),
               (p0[0] + out[0] * ln * 0.45, p0[1] + out[1] * ln * 0.45, p0[2] + ln)]
        C.tube(a, f"crown spike {tag}{k}", pts, [0.26, 0.2, 0.12, 0], mat, sides=4, smooth=False)


def build_war_gate():
    b = Build("env-ashlands-war-gate", "Ashlands War Gate", max_tris=9000, xy_tol=100.0,
              props={"eldoria_world": "ashlands", "eldoria_poi": "Orc War Gate",
                     "eldoria_ground_embed": 0.4,
                     "eldoria_origin_note": "ROOT = forward-most lower corner of the module grid footprint (not bbox centre); "
                                            "eldoria_xy_tol waives the centre rule for this modular landmark"})
    a = b.a
    bas, char, iron, bone, cloth, ember = (AM(k) for k in ("basalt", "char wood", "iron", "bone", "red cloth", "ember orange"))
    rnd = random.Random(4101)
    GX = WG_GX

    # ------------------------------------------------------------ gate module (3 x 2 cells): two towers + lintel
    mk = b.new_parts()
    rfL, ofL = _tower(a, "L", TOWER_L, [AM("basalt blocks"), AM("lava crust")], 41, accent=True, iron=iron)
    rfR, ofR = _tower(a, "R", TOWER_R, [AM("basalt blocks")], 77, accent=False, iron=iron)
    _crown(a, "L", TOWER_L, rfL, ofL, char, random.Random(11), 8, 2.6, 4.6)
    _crown(a, "R", TOWER_R, rfR, ofR, char, random.Random(23), 6, 1.8, 3.4)
    # broken top on the right tower: two splinters and fallen debris
    shard(a, "right splinter a", [bas], 0.5, 2.4, sides=5, rings=2, lean=(0.6, -0.3), z0=TOWER_R["h"] - 0.6, seed=5, tip=0.0,
          loc=(TOWER_R["cx"] + 0.7, TOWER_R["cy"] + 0.4, 0))
    # basalt spurs leaning against the tower feet (asymmetric)
    for k, (tx, ty, ox, oy, rr_, hh) in enumerate(((TOWER_L["cx"] - 1.9, MOD - 2.6, 0.9, 0.8, 1.1, 5.4), (TOWER_L["cx"] - 2.4, MOD + 2.0, 1.0, -0.6, 0.9, 4.0),
                                                   (TOWER_L["cx"] + 0.8, MOD + 3.0, 0.2, -1.2, 1.0, 4.6), (TOWER_R["cx"] + 2.0, MOD - 2.4, -1.0, 0.8, 1.0, 3.6),
                                                   (TOWER_R["cx"] + 1.0, MOD + 2.9, -0.5, -1.2, 0.8, 5.0))):
        shard(a, f"tower spur {k}", [bas], rr_, hh, sides=5, rings=3, lean=(ox, oy), seed=60 + k, loc=(tx, ty, -0.25))
    pcx = (TOWER_L["cx"] + TOWER_R["cx"]) / 2     # passage centre x
    yF = MOD - 1.35                               # front beam line
    yR = MOD + 1.35
    LZ = 7.2
    # lintel: two big beams, cross ties, deck, spiked parapet
    for y, tag in ((yF, "front"), (yR, "rear")):
        C.beam(a, f"lintel beam {tag}", (TOWER_L["cx"] + 0.6, y, LZ), (TOWER_R["cx"] - 0.4, y, LZ), 1.05, 1.0, char, bevel=0)
    for i in range(5):
        x = TOWER_L["cx"] + 1.2 + i * (TOWER_R["cx"] - TOWER_L["cx"] - 2.4) / 4
        C.beam(a, f"lintel tie {i}", (x, yF - 0.5, LZ + 0.1), (x, yR + 0.5, LZ + 0.1), 0.5, 0.5, char, bevel=0)
    B(a, "lintel iron strap", (TOWER_R["cx"] - TOWER_L["cx"] - 1.4, 0.16, 0.34), iron, (pcx, yF - 0.58, LZ + 0.2))
    B(a, "lintel deck", (TOWER_R["cx"] - TOWER_L["cx"] - 1.2, yR - yF + 0.9, 0.28), char, (pcx, MOD, LZ + 0.7))
    n = 9
    for i in range(n):
        x = TOWER_L["cx"] + 1.2 + i * (TOWER_R["cx"] - TOWER_L["cx"] - 2.4) / (n - 1)
        h = 1.6 + 1.2 * ((i * 5) % 3) / 2 + (1.2 if i in (0, n - 1) else 0)
        log(a, f"parapet log {i}", char, x, yF - 0.3, LZ + 0.85 + h, 0.2, (rnd.uniform(-0.12, 0.12), -rnd.uniform(0.0, 0.35)), sides=4, z0=LZ + 0.7, pts=3)
    # raised portcullis: iron bars hanging from the front beam
    for i in range(8):
        x = pcx - 1.6 + i * 3.2 / 7
        stake(a, f"portcullis bar {i}", iron, (x, yF - 0.62, LZ - 0.3), (x, yF - 0.62, LZ - (1.5 + 0.5 * (i % 3))), 0.11, sides=4)
    # great skull and horns over the passage
    skull(a, "gate", (pcx, yF - 0.9, LZ + 2.2 + 0.9), 1.9, bone, bas)
    horn(a, "great horn L", bone, (pcx - 1.1, yF - 0.8, LZ + 2.9), -1, 2.4, 0.3)
    horn(a, "great horn R", bone, (pcx + 1.1, yF - 0.8, LZ + 2.9), 1, 2.9, 0.3)
    # tattered banners on the lintel (red cloth, swallow tails)
    for x, hgt in ((pcx - 1.3, 3.6), (pcx + 1.45, 2.8)):
        C.banner(a, f"banner {x:.1f}", 1.3, hgt, cloth, loc=(x, yF - 0.7, LZ - 0.45), tail="swallow")
    # braziers at the tower feet, one skull pike each side
    brazier(a, "L", TOWER_L["cx"] + 2.9, yF - 1.0, iron, ember)
    brazier(a, "R", TOWER_R["cx"] - 2.5, yF - 0.8, iron, ember, 0.9)
    stake(a, "skull pike L", iron, (GX + 5.0, MOD - 3.7, 0.0), (GX + 5.05, MOD - 3.75, 3.7), 0.09)
    skull(a, "pikeL", (GX + 5.05, MOD - 3.75, 3.95), 0.7, bone, bas)
    stake(a, "skull pike R", iron, (GX + 8.7, MOD - 3.5, 0.0), (GX + 8.62, MOD - 3.6, 3.0), 0.09)
    skull(a, "pikeR", (GX + 8.62, MOD - 3.6, 3.25), 0.6, bone, bas)
    # rear buttress logs
    for tx, ox in ((TOWER_L["cx"], -1.0), (TOWER_R["cx"], 1.0)):
        for k, dx in enumerate((-0.9, 0.9)):
            stake(a, f"buttress {tx:.0f}{k}", char, (tx + dx * 1.4, MOD + 4.4, 0.0), (tx + dx * 0.9 + ox * 0.0, MOD + 2.1, 6.0 - k * 1.0), 0.28, sides=5)
    # rubble at the base, front and rear
    rubble(a, rnd, 6, TOWER_L["cx"], MOD - 2.6, 2.2, bas, (0.5, 1.0), seed=900)
    rubble(a, rnd, 5, TOWER_R["cx"], MOD + 2.6, 2.0, bas, (0.4, 0.9), seed=950)
    b.module("gate-span", b.parts_since(mk), (GX, 0, 0), (3, 2, 4), "structure",
             "two asymmetric battered basalt towers (left tall, right broken), spiked log lintel with raised portcullis, "
             "skull and horns, red banners, braziers; passage roughly 3 m (about 11 studs) clear at ground level (estimated from the generator parameters)")
    for t, rf_, of_, tag in ((TOWER_L, rfL, ofL, "L"), (TOWER_R, rfR, ofR, "R")):
        pts = []
        for z in (0.0, t["h"] * 0.5, t["h"] - 0.5):
            ox, oy = of_(z)
            pts += [(ox + rf_(z) * 0.86 * math.cos(2 * math.pi * i / 6), oy + rf_(z) * 0.86 * math.sin(2 * math.pi * i / 6), z) for i in range(6)]
        b.col_hull(f"tower {tag}", pts, "gate-span")
    b.col_box("lintel deck", (TOWER_R["cx"] - TOWER_L["cx"], yR - yF + 1.0, 1.5), (pcx, MOD, LZ + 0.35), "gate-span")

    # ------------------------------------------------------------ wing A (west): tall palisade, stake apron
    def palisade(x0, x1, step, hmin, hmax, rr, broken, tag):
        x = x0
        i = 0
        while x < x1:
            for row, dy in ((0, -0.24), (1, 0.3)):
                xx = x + (0.0 if row == 0 else step * 0.5)
                if xx > x1:
                    continue
                h = rr.uniform(hmin, hmax)
                if rr.random() < broken:
                    h = rr.uniform(2.6, 3.8)
                log(a, f"{tag} log {i}{row}", char, xx, MOD + dy, h, rr.uniform(0.27, 0.34), (rr.uniform(-0.2, 0.2), rr.uniform(-0.18, 0.18)))
            i += 1
            x += step

    mk = b.new_parts()
    rw = random.Random(4102)
    palisade(0.5, 12.8, 0.66, 5.6, 7.9, rw, 0.12, "wingA")
    log(a, "wingA end post", char, 13.0, MOD, 8.8, 0.38, (-0.3, 0.0), sides=6)
    B(a, "wingA rail low", (12.8, 0.16, 0.26), iron, (6.7, MOD - 0.56, 2.2))
    B(a, "wingA rail high", (12.6, 0.16, 0.26), iron, (6.5, MOD - 0.56, 4.6))
    for i in range(9):
        x = 1.0 + i * 1.4 + rw.uniform(-0.15, 0.15)
        stake(a, f"wingA apron stake {i}", char, (x, MOD - 2.6, 0.0), (x + rw.uniform(-0.2, 0.2), MOD - 4.3, 1.3 + rw.uniform(0, 0.5)), 0.17)
    for i in range(5):
        x = 1.8 + i * 2.7
        stake(a, f"wingA brace {i}", char, (x, MOD + 3.4, 0.0), (x + 0.2, MOD + 0.6, 4.6 - (i % 2) * 0.9), 0.24, sides=5)
    stake(a, "wingA skull pike", iron, (3.3, MOD - 1.6, 0.0), (3.35, MOD - 1.65, 4.2), 0.09)
    skull(a, "wingA", (3.35, MOD - 1.65, 4.45), 0.7, bone, bas)
    C.banner(a, "wingA banner", 1.2, 3.0, cloth, loc=(9.6, MOD - 0.75, 6.1), tail="swallow")
    rubble(a, rw, 6, 6.5, MOD - 1.3, 5.6, bas, (0.35, 0.85), seed=1200)
    brazier(a, "wingA", 11.4, MOD - 1.6, iron, ember, 0.85)
    b.module("wing-west", b.parts_since(mk), (0, 0, 0), (3, 2, 2), "structure",
             "spiked charred-log palisade in two staggered rows, uneven and partly broken, leaning stake apron, rear braces, "
             "skull pike, banner, brazier; joins the gate-span at x = 13.44 m")
    b.col_box("wing west line", (12.8, 1.6, 4.0), (6.9, MOD, 2.0), "wing-west")

    # ------------------------------------------------------------ wing B (east): watch platform and collapsed section
    mk = b.new_parts()
    X0 = WG_GX + 3 * MOD     # 26.88
    rw = random.Random(4103)
    palisade(X0 + 0.5, X0 + 8.4, 0.66, 5.2, 7.2, rw, 0.2, "wingB")
    # collapsed section: logs fallen and leaning on each other
    for i in range(6):
        x = X0 + 8.8 + i * 0.7
        h = rw.uniform(3.0, 5.2)
        stake(a, f"wingB fallen {i}", char, (x, MOD + 0.4, 0.0), (x + 2.4 + rw.uniform(0, 1.2), MOD + 1.2 + rw.uniform(-0.6, 0.6), h), 0.3, sides=5)
    # watch platform on four stilts
    px, py, pz = X0 + 11.6, MOD, 6.4
    for sx in (-1, 1):
        for sy in (-1, 1):
            log(a, f"wingB stilt {sx}{sy}", char, px + sx * 1.5, py + sy * 1.5, pz + 0.4, 0.34, (-sx * 0.1, -sy * 0.1), sides=5, pts=3)
    B(a, "wingB deck", (3.9, 3.9, 0.3), char, (px, py, pz + 0.15))
    for k, (dx, dy) in enumerate(((-1.8, -1.8), (1.8, -1.8), (-1.8, 1.8), (1.8, 1.8))):
        stake(a, f"wingB corner spike {k}", char, (px + dx, py + dy, pz + 0.3), (px + dx * 1.15, py + dy * 1.15, pz + 3.4 - 0.7 * (k % 2)), 0.2, sides=4)
    for i in range(7):
        x = px - 1.7 + i * 0.57
        log(a, f"wingB rail log {i}", char, x, py - 1.8, pz + 1.5 + (i % 2) * 0.4, 0.14, (0, 0), sides=4, z0=pz + 0.3, pts=3)
    for sx in (-1, 1):
        for i in range(3):
            y = py - 0.9 + i * 0.9
            log(a, f"wingB side log {sx}{i}", char, px + sx * 1.8, y, pz + 1.3 + (i % 2) * 0.4, 0.14, (0, 0), sides=4, z0=pz + 0.3, pts=3)
    B(a, "wingB iron band", (3.8, 0.12, 0.2), iron, (px, py - 1.9, pz + 0.9))
    skull(a, "wingB", (px, py - 1.95, pz + 2.1), 0.8, bone, bas)
    for k in range(7):
        B(a, f"wingB ladder rung {k}", (0.9, 0.12, 0.12), char, (px - 1.9, py - 2.9 - 0.2 * k, 0.5 + k * 0.85), (0, 0, 0))
    for dx in (-0.45, 0.45):
        stake(a, f"wingB ladder rail {dx}", char, (px - 1.9 + dx, py - 2.9, 0.0), (px - 1.9 + dx, py - 4.1, 6.5), 0.07, sides=4)
    C.banner(a, "wingB banner", 1.1, 2.6, cloth, loc=(X0 + 4.2, MOD - 0.75, 5.4), tail="swallow")
    brazier(a, "wingB", X0 + 6.0, MOD - 1.7, iron, ember)
    rubble(a, rw, 6, X0 + 6.5, MOD + 0.6, 6.0, bas, (0.35, 0.85), seed=1500)
    b.module("wing-east", b.parts_since(mk), (X0, 0, 0), (3, 2, 2), "structure",
             "shorter palisade with a collapsed section and a spiked watch platform on four stilts; joins the gate-span at x = 26.88 m")
    b.col_box("wing east line", (8.0, 1.6, 4.0), (X0 + 4.4, MOD, 2.0), "wing-east")
    for sx in (-1, 1):
        for sy in (-1, 1):
            b.col_box(f"wing east stilt {sx}{sy}", (0.8, 0.8, pz), (px + sx * 1.5, py + sy * 1.5, pz / 2), "wing-east")
    b.col_box("wing east deck", (3.9, 3.9, 0.4), (px, py, pz + 0.15), "wing-east")

    return b, {"description": "Ashlands orc war gate: asymmetric battered basalt towers with a spiked log lintel, portcullis, skull and horns, "
                              "flanked by a west palisade wing and an east wing with a watch platform and collapsed section; three modules "
                              "on the 16-stud grid (48 studs each along +X).",
               "max_triangles": 9000, "generator": f"{GENERATOR} (build_war_gate)",
               "pivot": "ROOT at the footprint corner (min X, min Y, Z = 0); each module's origin is its grid-cell minimum corner; "
                        "assembled x: west wing 0-13.44 m, gate 13.44-26.88 m, east wing 26.88-40.32 m",
               "notes": "Static blockout on the Ashlands trim sheet. The ember look is baked colour; the glow material is open. "
                        "The passage between the towers has no collision proxy; wing and tower proxies are boxes/hulls."}


# =========================================================================== LANDMARK 2: obsidian forge spire
SP_C = MOD * 1.5          # spire axis centre x = y = 6.72
SP_H = 31.0
SP_Z1 = 2 * MOD           # 8.96, shaft module origin
SP_Z2 = 5 * MOD           # 22.4, crown module origin


SP_LEDGES = (5.5, 10.2, 14.6, 18.8, 23.2, 26.6, 29.0)
SP_SHEAR = ((0.5, -0.3), (-0.45, 0.5), (0.5, 0.25), (-0.4, -0.45), (0.45, 0.3), (-0.3, 0.25), (0.2, -0.2))


def sp_r(z):
    """Needle radius: tapering, with abrupt 10 % steps at the fracture ledges (reads as split rock, not a trunk)."""
    base = 2.7 * max(0.05, 1 - z / SP_H) ** 1.2 + 0.15
    return max(0.1, base * (0.9 ** sum(1 for L in SP_LEDGES if z > L + 0.005)))


def sp_o(z):
    """Needle axis: lean towards +x, sheared sideways at each ledge (slab-like offsets)."""
    t = z / SP_H
    sx = sum(SP_SHEAR[i][0] for i, L in enumerate(SP_LEDGES) if z > L + 0.005)
    sy = sum(SP_SHEAR[i][1] for i, L in enumerate(SP_LEDGES) if z > L + 0.005)
    return (SP_C + 3.0 * t ** 1.7 + sx, SP_C - 1.4 * t ** 1.5 + sy)


def needle_zs(z0, z1, step=1.6, pole=False):
    zs = {round(z0, 4), round(z1, 4)}
    n = max(1, int(round((z1 - z0) / step)))
    zs |= {round(z0 + (z1 - z0) * k / n, 4) for k in range(n + 1)}
    for L in SP_LEDGES:
        if z0 + 0.15 < L < z1 - 0.15:
            zs |= {round(L, 4), round(L + 0.01, 4)}
    out = sorted(zs)
    # drop rings that crowd a ledge pair
    keep = []
    for z in out:
        if any(abs(z - L) < 0.3 and abs(z - L) > 0.02 and abs(z - L - 0.01) > 0.02 for L in SP_LEDGES):
            continue
        keep.append(z)
    return keep


def build_obsidian_spire():
    b = Build("env-ashlands-obsidian-spire", "Ashlands Obsidian Forge Spire", max_tris=9000, xy_tol=100.0,
              props={"eldoria_world": "ashlands", "eldoria_poi": "Obsidian Forge Spire", "eldoria_ground_embed": 0.4,
                     "eldoria_origin_note": "ROOT = forward-most lower corner of the module grid footprint (not bbox centre); "
                                            "eldoria_xy_tol waives the centre rule for this modular landmark"})
    a = b.a
    bas, obs, ember, ash, iron, bone = (AM(k) for k in ("basalt", "obsidian", "ember orange", "ash grey", "iron", "bone"))
    rnd = random.Random(4201)

    # ------------------------------------------------------------ crag base module (3 x 3 cells, 2 cells high)
    mk = b.new_parts()
    base_o = lambda z: (SP_C - 0.6 * z / 7.0, SP_C + 0.4 * z / 7.0)
    base_r = lambda z: 4.5 * (1 - 0.7 * z / 7.0)
    column(a, "crag mass", [bas, AM("lava crust")], [0.0, 1.8, 3.6, 5.4, 7.0], base_r, base_o, sides=8, jag=0.2, aj=0.1, seed=88,
           face_mat=lambda k, i: 1 if (k < 3 and i % 3 == 1) else 0)
    column(a, "needle base", [obs], needle_zs(0.0, SP_Z1), sp_r, sp_o, sides=6, jag=0.2, aj=0.15, seed=7)
    for k in range(7):
        th = 2 * math.pi * (k + rnd.uniform(-0.25, 0.25)) / 7
        rr = rnd.uniform(3.1, 3.7)
        ox, oy = SP_C + rr * math.cos(th), SP_C + rr * math.sin(th)
        h = rnd.uniform(3.4, 7.6)
        out = (math.cos(th), math.sin(th))
        lean = rnd.uniform(-0.5, 1.2)
        shard(a, f"crag blade {k}", [obs if k % 2 == 0 else bas], rnd.uniform(0.8, 1.3), h, sides=5, rings=3,
              lean=(out[0] * lean, out[1] * lean), bend=(rnd.uniform(-0.3, 0.3), rnd.uniform(-0.3, 0.3)), seed=300 + k,
              loc=(ox, oy, -0.2))
    # ash drifts and boulders around the foot
    for k in range(6):
        th = 2 * math.pi * k / 6 + 0.4
        rr = 5.0 + rnd.uniform(-0.2, 0.9)
        s = rnd.uniform(0.9, 1.5)
        C.rock(a, f"foot boulder {k}", (s * 1.5, s * 1.2, s * 0.8), ash if k % 2 else bas, loc=(SP_C + rr * math.cos(th), SP_C + rr * math.sin(th), s * 0.12),
               rot=(0, 0, k * 40), seed=500 + k, detail=1, jag=0.3)
    # forge hearth at the front: basalt block, iron frame, ember pad
    hx, hy = SP_C + 0.3, 3.4
    B(a, "hearth block", (3.4, 2.4, 2.4), AM("basalt blocks"), (hx, hy, 1.2))
    for sx in (-1, 1):
        B(a, f"hearth jamb {sx}", (0.3, 0.3, 1.9), iron, (hx + sx * 0.8, hy - 1.25, 1.0))
    B(a, "hearth lintel", (1.9, 0.3, 0.3), iron, (hx, hy - 1.25, 2.0))
    B(a, "hearth ember pad", (1.3, 0.1, 1.5), ember, (hx, hy - 1.2, 0.85))
    for k, (dx, dz) in enumerate(((-0.5, 2.7), (0.5, 3.2))):
        stake(a, f"hearth chimney {k}", iron, (hx + dx, hy + 0.5, 2.3), (hx + dx * 1.4, hy + 0.7, dz + 1.6), 0.28, sides=4)
    # impaled skulls on iron pikes
    for k, (dx, dy, hh) in enumerate(((-3.6, -3.4, 4.0), (3.9, -3.0, 3.0), (-0.9, -4.5, 2.4))):
        px_, py_ = SP_C + dx, SP_C + dy
        stake(a, f"pike {k}", iron, (px_, py_, 0.0), (px_ + 0.05, py_ - 0.05, hh), 0.09)
        skull(a, f"spire{k}", (px_ + 0.05, py_ - 0.05, hh + 0.28), 0.65, bone, bas)
    b.module("crag-base", b.parts_since(mk), (0, 0, 0), (3, 3, 2), "structure",
             "jagged basalt crag with lava-crust fissures (baked lava-crust colour), obsidian blades, forge hearth with iron frame, skull pikes")
    pts = []
    for z in (0.0, 3.5, 7.0):
        ox, oy = base_o(z)
        pts += [(ox + base_r(z) * 0.85 * math.cos(2 * math.pi * i / 8), oy + base_r(z) * 0.85 * math.sin(2 * math.pi * i / 8), z) for i in range(8)]
    b.col_hull("crag hull", pts, "crag-base")
    b.col_box("hearth block", (3.4, 2.4, 2.4), (hx, hy, 1.2), "crag-base")

    # ------------------------------------------------------------ shaft module (needle + leaning ledge blades)
    mk = b.new_parts()
    column(a, "needle shaft", [obs, AM("lava crust")], needle_zs(SP_Z1, SP_Z2), sp_r, sp_o, sides=6, jag=0.2, aj=0.15, seed=7,
           face_mat=lambda k, i: 1 if (k in (1, 5) and i == 3) or (k == 8 and i == 1) else 0)
    for k, (zb, th, h, lean) in enumerate(((9.4, 0.4, 5.5, 1.9), (12.5, 2.6, 6.8, 2.2), (15.5, 4.4, 5.2, 1.6), (18.0, 5.8, 4.6, 1.3))):
        ox, oy = sp_o(zb)
        rr = sp_r(zb) * 0.7
        out = (math.cos(th), math.sin(th))
        shard(a, f"ledge blade {k}", [obs if k % 2 == 0 else bas], 0.7 - 0.05 * k, h, sides=5, rings=3, lean=(out[0] * lean, out[1] * lean),
              bend=(0.25 * out[1], -0.25 * out[0]), z0=zb, seed=700 + k, loc=(ox + out[0] * rr, oy + out[1] * rr, 0))
    b.module("spire-shaft", b.parts_since(mk), (0, 0, SP_Z1), (3, 3, 3), "structure",
             "tapering crooked obsidian needle with four leaning ledge blades and a few ember fissure faces")
    pts = []
    for z in (SP_Z1, (SP_Z1 + SP_Z2) / 2, SP_Z2):
        ox, oy = sp_o(z)
        pts += [(ox + sp_r(z) * 0.82 * math.cos(2 * math.pi * i / 7), oy + sp_r(z) * 0.82 * math.sin(2 * math.pi * i / 7), z) for i in range(7)]
    b.col_hull("shaft hull", pts, "spire-shaft")

    # ------------------------------------------------------------ crown module: needle tip, forge platform, iron claws
    mk = b.new_parts()
    column(a, "needle tip", [obs], needle_zs(SP_Z2, SP_H, 1.4), sp_r, sp_o, sides=6, jag=0.2, aj=0.15, seed=7, pole=True)
    PZ = 24.6
    pox, poy = sp_o(PZ)
    column(a, "forge platform", [iron], [PZ - 0.2, PZ + 0.2], lambda z: 3.2, lambda z: (pox, poy), sides=8, jag=0.0, aj=0.0, seed=3)
    for k in range(8):
        t = 2 * math.pi * (k + 0.5) / 8
        stake(a, f"platform tooth {k}", iron, (pox + 3.1 * math.cos(t), poy + 3.1 * math.sin(t), PZ - 0.2),
              (pox + 3.4 * math.cos(t), poy + 3.4 * math.sin(t), PZ - 1.6 - 0.5 * (k % 2)), 0.22, sides=4)
        stake(a, f"platform rail spike {k}", iron, (pox + 2.9 * math.cos(t), poy + 2.9 * math.sin(t), PZ + 0.2),
              (pox + 3.0 * math.cos(t), poy + 3.0 * math.sin(t), PZ + 1.3 + 0.4 * (k % 3)), 0.1, sides=4)
    for k in range(4):
        t = 2 * math.pi * k / 4 + 0.4
        stake(a, f"platform strut {k}", iron, (pox + 2.8 * math.cos(t), poy + 2.8 * math.sin(t), PZ - 0.1),
              (sp_o(SP_Z2 + 0.4)[0] + 0.3 * math.cos(t), sp_o(SP_Z2 + 0.4)[1] + 0.3 * math.sin(t), SP_Z2 + 0.4), 0.2, sides=4)
    for k, (dx, dy, hh) in enumerate(((1.4, 0.9, 3.4), (-1.5, 0.4, 2.7), (0.2, 1.7, 2.1))):
        column(a, f"forge stack {k}", [bas], [PZ + 0.2, PZ + 0.2 + hh * 0.5, PZ + 0.2 + hh], lambda z, hh=hh: 0.55 - 0.1 * (z - PZ) / hh, lambda z, dx=dx, dy=dy: (pox + dx, poy + dy),
               sides=4, jag=0.05, aj=0.05, seed=20 + k)
    B(a, "forge mouth", (1.5, 0.3, 1.0), AM("ember orange"), (pox, poy - 2.0, PZ + 0.8))
    B(a, "forge hood", (2.3, 0.9, 0.35), iron, (pox, poy - 1.9, PZ + 1.5))
    for k in range(5):
        t = 2 * math.pi * k / 5 + 0.3
        pts, rad = [], []
        for j in range(6):
            u = j / 5
            ang_out = math.sin(math.pi * u) * 1.9
            ox, oy = sp_o(27.0 + 5.6 * u)
            pts.append((ox + (sp_r(27.0 + 5.6 * u) + 0.1 + ang_out) * math.cos(t), oy + (sp_r(27.0 + 5.6 * u) + 0.1 + ang_out) * math.sin(t), 27.0 + 5.6 * u))
            rad.append(0.32 * (1 - u) ** 0.7 if j < 5 else 0)
        C.tube(a, f"iron claw {k}", pts, rad, iron, sides=4, smooth=False)
    b.module("spire-crown", b.parts_since(mk), (0, 0, SP_Z2), (3, 3, 2), "structure",
             "needle tip, iron forge platform with teeth, three basalt stacks, ember furnace mouth, five curved iron claws")
    pts = []
    for z in (SP_Z2, 26.0, 28.0):
        ox, oy = sp_o(z)
        pts += [(ox + sp_r(z) * 0.82 * math.cos(2 * math.pi * i / 7), oy + sp_r(z) * 0.82 * math.sin(2 * math.pi * i / 7), z) for i in range(7)]
    b.col_hull("crown hull", pts, "spire-crown")

    return b, {"description": "Ashlands obsidian forge spire: a 31 m crooked obsidian needle on a basalt crag with lava-crust fissures, "
                              "crowned by an orc iron forge platform and claws; three stacked modules (crag, shaft, crown) on the 16-stud grid.",
               "max_triangles": 9000, "generator": f"{GENERATOR} (build_obsidian_spire)",
               "pivot": "ROOT at the footprint corner; modules stacked on whole grid cells (z = 0, 8.96 m, 22.4 m)",
               "notes": "Static blockout on the Ashlands trim sheet. Forge glow and lava glow are baked colour (glow material is open). "
                        "LOD1/LOD2 are automatic per-module decimations (each module under 64 studs); a merged far proxy above 64 studs is not allowed by the owner."}


# =========================================================================== SCATTER
def hull_from(b, name, pts, module="mesh"):
    return b.col_hull(name, pts, module)


# ---- charred dead trees
TREES = {
    "a": dict(name="Charred Dead Tree A", seed=611, trunk=[(0, 0, 0), (0.35, 0.1, 2.6), (-0.2, 0.4, 5.2), (0.2, 0.0, 7.6), (0.6, -0.3, 9.2)],
              rad=[0.62, 0.5, 0.36, 0.24, 0.0], nbr=7, desc="tall forked snag with hooked, kinked limbs, about 12 m"),
    "b": dict(name="Charred Dead Tree B", seed=641, trunk=[(0, 0, 0), (0.15, 0.1, 1.6), (-0.1, 0.0, 3.2), (0.1, 0.0, 4.6)],
              rad=[0.95, 0.82, 0.7, 0.6], nbr=3, desc="split, burnt-out stump with two splinters and a smouldering crack, about 7 m"),
}


def make_tree(key):
    d = TREES[key]

    def make(a, lod):
        char, ash, ember = AM("char wood"), AM("ash grey"), AM("ember orange")
        rnd = random.Random(d["seed"])
        sides = (6, 5, 4)[lod]
        tr = d["trunk"]
        rad = d["rad"]
        if lod == 2:
            tr = [tr[0], tr[len(tr) // 2], tr[-1]]
            rad = [rad[0], rad[len(rad) // 2], rad[-1]]
        C.tube(a, "trunk", tr, rad, char, sides=sides, smooth=False)
        nroots = (6, 4, 3)[lod]
        r0 = d["rad"][0]
        for i in range(nroots):
            ang = 2 * math.pi * i / nroots + 0.5
            C.tube(a, f"root {i}", [(r0 * 0.4 * math.cos(ang), r0 * 0.4 * math.sin(ang), 0.7), (r0 * 1.3 * math.cos(ang), r0 * 1.3 * math.sin(ang), 0.15),
                                    (r0 * 2.2 * math.cos(ang), r0 * 2.2 * math.sin(ang), -0.04)], [0.28, 0.2, 0.05], char, sides=max(3, sides - 2), smooth=False)
        nbr = (d["nbr"], max(2, d["nbr"] - 2), max(1, d["nbr"] // 3))[lod]
        full = d["trunk"]
        for k in range(d["nbr"]):
            t = 0.35 + 0.6 * k / max(1, d["nbr"] - 1) if key == "a" else 0.55 + 0.3 * k
            zi = min(len(full) - 2, int(t * (len(full) - 1)))
            f = min(1.0, max(0.0, t * (len(full) - 1) - zi))
            p0 = tuple(full[zi][j] * (1 - f) + full[zi + 1][j] * f for j in range(3))
            th = rnd.uniform(0, 2 * math.pi)
            ln = (rnd.uniform(2.0, 4.3) if key == "a" else rnd.uniform(1.0, 1.8)) * (1.0 - 0.1 * k / d["nbr"])
            if k >= nbr:
                continue
            o = (math.cos(th), math.sin(th))
            kink = rnd.uniform(-0.5, 0.5)
            hook = rnd.choice((-0.35, 0.35, 0.5))
            p1 = (p0[0] + o[0] * ln * 0.45, p0[1] + o[1] * ln * 0.45, p0[2] + ln * 0.32)
            p2 = (p1[0] + (o[0] - kink * o[1]) * ln * 0.35, p1[1] + (o[1] + kink * o[0]) * ln * 0.35, p1[2] + ln * 0.1)
            p3 = (p2[0] + o[0] * ln * 0.2, p2[1] + o[1] * ln * 0.2, p2[2] + ln * hook)
            br = 0.2 * (1 - 0.35 * t)
            C.tube(a, f"limb {k}", [p0, p1, p2, p3] if lod < 2 else [p0, p2, p3], [br, br * 0.75, br * 0.5, 0] if lod < 2 else [br, br * 0.5, 0],
                   char, sides=max(3, sides - 2), smooth=False)
        if key == "b":
            top = d["trunk"][-1]
            for k, (dx, h, lean) in enumerate(((0.3, 2.9, (0.9, 0.2)), (-0.35, 1.9, (-0.7, 0.4)), (0.0, 1.3, (0.1, -0.8)))):
                if k >= (3, 2, 2)[lod]:
                    continue
                shard(a, f"splinter {k}", [char], 0.34 - 0.06 * k, h, sides=max(3, sides - 2), rings=(2, 1, 1)[lod], lean=lean, z0=top[2] - 0.2,
                      seed=d["seed"] + k, loc=(top[0] + dx, top[1] + 0.2 * k, 0))
            if lod < 2:
                B(a, "ember crack a", (0.16, 0.5, 1.6), ember, (top[0], top[1] - 0.58, top[2] - 0.7), (0, 0, 5))
                B(a, "ember crack b", (0.12, 0.4, 0.9), ember, (top[0] + 0.32, top[1] - 0.55, top[2] - 1.7), (0, 0, -8))
            if lod == 0:
                stake(a, "fallen log", char, (1.8, 0.8, 0.28), (4.9, 1.4, 0.3), 0.3, sides=5)
        if lod < 2:
            C.rock(a, "ash mound", (3.0, 2.6, 0.5), ash, loc=(0.0, 0.0, 0.1), seed=d["seed"], detail=1 - lod, jag=0.25)

    def build():
        b = Build(f"env-ashlands-dead-tree-{key}", d["name"], max_tris=2200, xy_tol=3.5,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.3,
                         "eldoria_pivot_note": "ground at the trunk centre; limbs are asymmetric so the bbox-centre rule is waived (tolerance 3.5 m)"})
        lod_loop(b, make, (1, 2))
        tp, tr = d["trunk"], d["rad"]
        ring = []
        for (px, py, pz), r in list(zip(tp, tr))[:3]:
            ring += [(px + r * math.cos(2 * math.pi * i / 6), py + r * math.sin(2 * math.pi * i / 6), pz) for i in range(6)]
        b.col_hull("trunk", ring, "mesh")
        return b, {"description": f"Ashlands {d['name']}: {d['desc']}; LOD0/1/2 provided.", "max_triangles": 2200, "generator": f"{GENERATOR} (make_tree)",
                   "pivot": "ground at the trunk base (not bbox centre)",
                   "notes": "Charred snag on the trim sheet, no leaves; trunk collides (hull), limbs do not."}
    return build


# ---- basalt columns
def make_columns():
    rnd0 = random.Random(731)
    cols = [(0.0, 0.0, 0.95, 6.3, (0.5, 0.2), 1)]
    for k in range(5):
        th = 2 * math.pi * (k + rnd0.uniform(-0.2, 0.2)) / 5
        rr = rnd0.uniform(1.8, 2.2)
        cols.append((rr * math.cos(th), rr * math.sin(th), rnd0.uniform(0.6, 0.85), rnd0.uniform(2.6, 4.9), (math.cos(th) * rnd0.uniform(0.1, 0.6), math.sin(th) * rnd0.uniform(0.1, 0.6)), 1))
    for k in range(6):
        th = 2 * math.pi * (k + rnd0.uniform(-0.3, 0.3)) / 6 + 0.3
        rr = rnd0.uniform(3.2, 3.9)
        cols.append((rr * math.cos(th), rr * math.sin(th), rnd0.uniform(0.5, 0.7), rnd0.uniform(0.7, 2.3), (0.0, 0.0), 0))
    hulls = []

    def make(a, lod):
        bas, bd, ash = AM("basalt"), AM("basalt dark"), AM("ash light")
        keep = (len(cols), 9, 6)[lod]
        sides = (6, 6, 4)[lod]
        rings = (2, 1, 1)[lod]
        rr = random.Random(732)
        for k, (x, y, r, h, lean, tall) in enumerate(cols[:keep]):
            m = [bas, bd, ash] if k % 2 == 0 else [bd, bas, ash]
            ch = rr.uniform(-0.6, 0.6)
            o = shard(a, f"column {k}", m, r, h + 0.3, sides=sides, rings=rings, tip=0.92, lean=lean, z0=-0.3, seed=740 + k, jag=0.1 if lod < 2 else 0.0,
                      cap_mat=2, chisel=ch, loc=(x, y, 0))
            if lod == 0:
                pts = [tuple(v.co) for v in o.data.vertices]
                if tall:
                    hulls.append((f"column {k}", pts))
        if lod == 0:
            shard(a, "fallen column", [bd, bas, ash], 0.6, 3.4, sides=6, rings=2, tip=0.9, seed=790, jag=0.1, cap_mat=2, rot=(0, 90, 24), loc=(-1.6, 3.4, 0.55))

    def build():
        hulls.clear()
        b = Build("env-ashlands-basalt-columns", "Ashlands Basalt Columns", max_tris=900, xy_tol=1.8,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.45,
                         "eldoria_pivot_note": "ground at the cluster centre; columns embedded 0.3 m"})
        lod_loop(b, make, (1, 2))
        for name, pts in hulls:
            b.col_hull(name, pts, "mesh")
        return b, {"description": "Ashlands basalt columns: cluster of 12 hexagonal columns (one tall, rings of lower broken ones) plus a fallen column; LOD0/1/2 provided.",
                   "max_triangles": 900, "generator": f"{GENERATOR} (make_columns)", "pivot": "ground at the cluster centre; embedded 0.3 m",
                   "notes": "Blockout on the trim sheet; hull proxies for the six tall columns only (low stubs and the fallen column do not collide)."}
    return build


# ---- obsidian shards
def make_shards():
    rnd0 = random.Random(811)
    spec = []
    for k in range(7):
        th = 2 * math.pi * (k + rnd0.uniform(-0.25, 0.25)) / 7
        rr = 0.0 if k == 0 else rnd0.uniform(0.9, 1.7)
        out = (math.cos(th), math.sin(th))
        h = 5.4 if k == 0 else rnd0.uniform(2.0, 4.2)
        lean = rnd0.uniform(0.8, 2.1) if k else 0.9
        spec.append((rr * out[0], rr * out[1], rnd0.uniform(0.5, 0.85) if k else 0.9, h, (out[0] * lean, out[1] * lean),
                     (rnd0.uniform(-0.4, 0.4), rnd0.uniform(-0.4, 0.4))))
    hulls = []

    def make(a, lod):
        obs, bas, ember = AM("obsidian"), AM("basalt"), AM("ember orange")
        keep = (7, 5, 4)[lod]
        rings = (3, 2, 1)[lod]
        sides = (5, 4, 4)[lod]
        for k, (x, y, r, h, lean, bend) in enumerate(spec[:keep]):
            o = shard(a, f"shard {k}", [obs, ember], r, h, sides=sides, rings=rings, lean=lean, bend=bend if lod < 2 else (0, 0), seed=820 + k,
                      jag=0.12 if lod < 2 else 0.0, z0=-0.3, loc=(x, y, 0), face_mat=(lambda kk, i: 1 if (kk == 0 and i == 1 and lod < 2) else 0))
            if lod == 0 and k < 3:
                hulls.append((f"shard {k}", [tuple(v.co) for v in o.data.vertices]))
        n = (5, 3, 2)[lod]
        rr = random.Random(830)
        for k in range(n):
            th = 2 * math.pi * k / n + 0.7
            s = rr.uniform(0.5, 0.9)
            C.rock(a, f"rubble {k}", (s * 1.4, s, s * 0.6), bas, loc=(2.4 * math.cos(th), 2.4 * math.sin(th), 0.05), rot=(0, 0, k * 50), seed=840 + k,
                   detail=(1, 0, 0)[lod], jag=0.3)

    def build():
        hulls.clear()
        b = Build("env-ashlands-obsidian-shards", "Ashlands Obsidian Shards", max_tris=900, xy_tol=2.2,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.45,
                         "eldoria_pivot_note": "ground at the cluster centre; shards embedded 0.3 m"})
        lod_loop(b, make, (1, 2))
        for name, pts in hulls:
            b.col_hull(name, pts, "mesh")
        return b, {"description": "Ashlands obsidian shards: seven crooked glossy-black blades leaning out of a basalt rubble ring; LOD0/1/2 provided.",
                   "max_triangles": 900, "generator": f"{GENERATOR} (make_shards)", "pivot": "ground at the cluster centre; embedded 0.3 m",
                   "notes": "Obsidian cell (roughness 0.22), no reflection map; three hull proxies for the largest blades."}
    return build


# ---- rocks: ash boulder and lava-crust rock
def cap_faces(obj, idx, thr):
    for p in obj.data.polygons:
        if p.normal.z > thr:
            p.material_index = idx


def make_ash_boulder():
    parts = [((3.2, 2.7, 2.4), (0, 0, 0.95), 10, 0.3), ((1.3, 1.1, 0.8), (2.2, -1.3, 0.25), 55, 0.28), ((0.9, 0.8, 0.6), (-1.8, 1.4, 0.2), 120, 0.26)]

    def make(a, lod):
        ash, bas, light = AM("ash grey"), AM("basalt"), AM("ash light")
        for k, (size, loc, rz, jag) in enumerate(parts):
            if lod == 2 and k == 2:
                continue
            det = {0: 2 if k == 0 else 1, 1: 1 if k == 0 else 0, 2: 0}[lod]
            o = C.rock(a, f"rock {k}", size, [ash if k % 2 == 0 else bas, light], loc=loc, rot=(0, 0, rz), seed=910 + k, detail=det, jag=jag * 1.4)
            cap_faces(o, 1, 0.45)
        if lod < 2:
            o = C.rock(a, "ash drift", (5.2, 4.2, 0.6), light, loc=(0.2, 0.2, 0.0), seed=930, detail=1 - lod, jag=0.2)

    def build():
        b = Build("env-ashlands-ash-boulder", "Ashlands Ash Boulder", max_tris=1200, xy_tol=1.8,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.5, "eldoria_pivot_note": "ground at the pile centre"})
        o = lod_loop(b, make, (1, 2), embed=0.3)
        b.col_hull("rock hull", [tuple(v.co) for v in o.data.vertices], "mesh")
        return b, {"description": "Ashlands ash boulder: a large faceted boulder with two satellites, ash-light on all up-facing faces and a low ash drift around the foot; LOD0/1/2 provided.",
                   "max_triangles": 1200, "generator": f"{GENERATOR} (make_ash_boulder)", "pivot": "ground at the pile centre; embedded 0.3 m",
                   "notes": "Ash cover is the light-ash cell on up-facing faces."}
    return build


def make_lava_rock():
    parts = [((4.6, 3.8, 1.3), (0, 0, 0.5), 8, 0.28, (0, 0)), ((2.3, 1.9, 0.75), (-1.9, -1.1, 0.75), 35, 0.25, (10, -8)),
             ((2.0, 1.6, 0.7), (2.0, 1.2, 0.8), 150, 0.25, (-9, 12)), ((1.2, 1.0, 0.6), (1.1, -2.0, 0.3), 70, 0.22, (0, 0))]

    def make(a, lod):
        crust, bd = AM("lava crust"), AM("basalt dark")
        for k, (size, loc, rz, jag, tilt) in enumerate(parts):
            if lod == 2 and k > 1:
                continue
            det = {0: 2 if k == 0 else 1, 1: 1 if k == 0 else 0, 2: 0}[lod]
            o = C.rock(a, f"crust {k}", size, [crust if k % 2 == 0 else bd], loc=loc, rot=(tilt[0], tilt[1], rz), seed=950 + k, detail=det, jag=jag * 1.3)

    def build():
        b = Build("env-ashlands-lava-crust-rock", "Ashlands Lava Crust Rock", max_tris=1200, xy_tol=1.8,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.5, "eldoria_pivot_note": "ground at the pile centre"})
        o = lod_loop(b, make, (1, 2), embed=0.25)
        b.col_hull("rock hull", [tuple(v.co) for v in o.data.vertices], "mesh")
        return b, {"description": "Ashlands lava-crust rock: broken dark crust plates; the glowing-lava crack network comes from the trim sheet cell 'lava crust' (baked colour); LOD0/1/2 provided.",
                   "max_triangles": 1200, "generator": f"{GENERATOR} (make_lava_rock)", "pivot": "ground at the pile centre; embedded 0.25 m",
                   "notes": "Cracks are baked colour in the trim sheet (non-emissive). Glow/_Neon is a later material step."}
    return build


# ---- bone and spike fence
def make_fence(a, lod):
    char, bone, iron = AM("char wood"), AM("bone"), AM("iron")
    rnd = random.Random(870)
    sides = (5, 4, 4)[lod]
    for x in (0.14, 2.38):
        log(a, f"post {x}", char, x, 0.0, 2.1 + (0.3 if x < 1 else 0.0), 0.15, (0.05, 0.0), sides=sides, pts=3)
        if lod == 0:
            skull(a, f"post{x}", (x, -0.2, 1.55), 0.34, bone, AM("basalt dark"))
    if lod < 2:
        for z in (0.55, 1.2):
            B(a, f"rail {z}", (MOD, 0.1, 0.12), iron if z > 1 else char, (MOD / 2, 0.0, z))
        n = (11, 6)[lod]
        for i in range(n):
            x = 0.3 + (i + 0.5) * (MOD - 0.3) / n
            h = rnd.uniform(1.1, 1.7)
            tilt = rnd.uniform(0.25, 0.55)
            if i % 2 == 0:
                stake(a, f"stake {i}", char, (x, 0.18, 0.0), (x + rnd.uniform(-0.1, 0.1), -0.12 - tilt, h), 0.07, sides=4)
            else:
                stake(a, f"bone stake {i}", bone, (x, -0.1, 0.0), (x + rnd.uniform(-0.12, 0.12), 0.2 + tilt * 0.5, h * 0.9 + 0.2), 0.06, sides=4)
        if lod == 0:
            for i in range(2):
                horn(a, f"bone rib {i}", bone, (0.4 + 2.0 * i, 0.0, 0.3), 1, 0.9, 0.06, sweep=150, sides=4)
    else:
        B(a, "panel", (MOD - 0.3, 0.1, 1.3), char, (MOD / 2 + 0.1, 0.0, 0.8))


def build_fence():
    b = Build("env-ashlands-bone-spike-fence", "Ashlands Bone Spike Fence", max_tris=900, xy_tol=100.0,
              props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.1,
                     "eldoria_pivot_note": "segment start on the fence line (x = 0), one 16-stud module along +X; posts at x=0.14 and 2.38 m "
                                           "so segments chain with the same 2.24 m post spacing as the Greenvale fence"})
    lod_loop(b, make_fence, (1, 2))
    b.col_box("fence line", (MOD, 0.5, 1.4), (MOD / 2, 0.0, 0.7), "mesh")
    return b, {"description": "Ashlands bone and spike fence, one 16-stud module: charred posts with skulls, iron-banded rails, outward-leaning stakes and bones, snaps end to end; LOD0/1/2 provided.",
               "max_triangles": 900, "generator": f"{GENERATOR} (build_fence)", "pivot": "segment start x=0 on the fence line, ground z=0",
               "notes": "Single thin box collision proxy."}


# ---- orc dwelling pieces (priority 2): war drum, banner post, hide tent
def make_war_drum():
    def make(a, lod):
        char, cloth, iron, bone = AM("char wood"), AM("red cloth"), AM("iron"), AM("bone")
        sides = (8, 6, 5)[lod]
        C.cylinder(a, "drum body", 0.75, 0.95, char, loc=(0, 0, 0.95), sides=sides, radius_top=0.85, bevel=0, smooth=False)
        C.cylinder(a, "drum skin", 0.86, 0.08, cloth, loc=(0, 0, 1.46), sides=sides, bevel=0, smooth=False)
        if lod < 2:
            for z in (0.7, 1.25):
                C.cylinder(a, f"drum band {z}", 0.82 + 0.1 * (z - 0.7), 0.1, iron, loc=(0, 0, z), sides=sides, bevel=0, smooth=False)
        for k in range(3):
            t = 2 * math.pi * k / 3 + 0.4
            stake(a, f"drum leg {k}", char, (1.15 * math.cos(t), 1.15 * math.sin(t), 0.0), (0.5 * math.cos(t), 0.5 * math.sin(t), 1.1), 0.1, sides=4)
        if lod == 0:
            for sx in (-1, 1):
                stake(a, f"drum stick {sx}", bone, (sx * 0.45, -0.75, 1.5), (sx * 0.7, -1.3, 1.62), 0.045, sides=4)
            skull(a, "drum", (0.0, -0.98, 0.95), 0.3, bone, AM("basalt dark"))

    def build():
        b = Build("env-ashlands-war-drum", "Ashlands War Drum", max_tris=700, xy_tol=1.0,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.1, "eldoria_pivot_note": "ground at the drum centre; skull faces -Y"})
        o = lod_loop(b, make, (1, 2), embed=0.05)
        b.col_hull("drum hull", [tuple(v.co) for v in o.data.vertices], "mesh")
        return b, {"description": "Ashlands orc war drum: a charred wood drum with a red hide skin, iron bands, three pointed legs, a skull on the front and two bone sticks; LOD0/1/2 provided.",
                   "max_triangles": 700, "generator": f"{GENERATOR} (make_war_drum)", "pivot": "ground at the centre; embedded 0.05 m",
                   "notes": "Hull collision proxy around the drum and legs."}
    return build


def make_banner_post():
    def make(a, lod):
        char, cloth, iron, bone = AM("char wood"), AM("red cloth"), AM("iron"), AM("bone")
        log(a, "pole", char, 0.0, 0.0, 5.0, 0.16, (0.05, 0.0), sides=(6, 5, 4)[lod], pts=3)
        B(a, "crossbar", (2.2, 0.12, 0.12), iron, (0.0, 0.0, 4.35))
        B(a, "banner", (1.5, 0.05, 2.3), cloth, (0.0, -0.03, 3.15))
        if lod < 2:
            for sx in (-1, 1):
                B(a, f"banner tooth {sx}", (0.5, 0.05, 0.5), cloth, (sx * 0.5, -0.03, 1.85), (0, 45, 0))
        if lod == 0:
            skull(a, "banner", (0.0, -0.2, 5.15), 0.38, bone, AM("basalt dark"))
            for sx in (-1, 1):
                horn(a, f"banner horn {sx}", bone, (sx * 1.05, 0.0, 4.4), sx, 0.7, 0.07, sweep=120, sides=4)
            for k in range(3):
                t = 2 * math.pi * k / 3
                stake(a, f"banner brace {k}", char, (0.9 * math.cos(t), 0.9 * math.sin(t), 0.0), (0.12 * math.cos(t), 0.12 * math.sin(t), 1.5), 0.08, sides=4)

    def build():
        b = Build("env-ashlands-banner-post", "Ashlands Banner Post", max_tris=700, xy_tol=1.0,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.2, "eldoria_pivot_note": "ground at the pole; banner faces -Y"})
        lod_loop(b, make, (1, 2), embed=0.1)
        b.col_box("pole", (0.5, 0.5, 5.0), (0.0, 0.0, 2.5), "mesh")
        return b, {"description": "Ashlands banner post: a tall charred pole with an iron crossbar, a red war banner with a toothed hem, a skull on top and bone horns; LOD0/1/2 provided.",
                   "max_triangles": 700, "generator": f"{GENERATOR} (make_banner_post)", "pivot": "ground at the pole; embedded 0.1 m",
                   "notes": "Thin box collision proxy around the pole only (banner, horns, skull and the three ground braces are visual)."}
    return build


def make_hide_tent():
    def make(a, lod):
        char, cloth, bone, dark = AM("char wood"), AM("red cloth"), AM("bone"), AM("basalt dark")
        sides = (8, 6, 5)[lod]
        C.cylinder(a, "tent hide", 2.0, 2.6, cloth, loc=(0, 0, 1.3), sides=sides, radius_top=0.18, bevel=0, smooth=False)
        B(a, "tent door", (1.0, 0.1, 1.45), dark, (0.0, -1.56, 0.66), (-35, 0, 0))
        if lod < 2:
            for k in range(4):
                t = 2 * math.pi * k / 4 + 0.78
                stake(a, f"tent peg {k}", char, (2.3 * math.cos(t), 2.3 * math.sin(t), 0.0), (2.0 * math.cos(t), 2.0 * math.sin(t), 0.5), 0.08, sides=4)
        if lod == 0:
            for sx in (-1, 1):
                stake(a, f"tent pole {sx}", char, (sx * 0.75, -1.8, 0.0), (sx * 0.55, -1.0, 1.35), 0.09, sides=4)
            for k, sx in enumerate((-0.35, 0.0, 0.35)):
                stake(a, f"tent top pole {k}", char, (sx * 0.3, 0.0, 2.45), (sx * 1.1, 0.0, 3.5), 0.07, sides=4)
            skull(a, "tent", (0.0, -0.9, 1.85), 0.3, bone, dark)

    def build():
        b = Build("env-ashlands-hide-tent", "Ashlands Hide Tent", max_tris=900, xy_tol=1.5,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.1, "eldoria_pivot_note": "ground at the tent centre; door faces -Y"})
        o = lod_loop(b, make, (1, 2), embed=0.05)
        b.col_hull("tent hull", [tuple(v.co) for v in o.data.vertices], "mesh")
        return b, {"description": "Ashlands orc hide tent: a conical red hide tent (about 4 m across, 2.6 m high), a dark door slab leaning against the cone, crossed top poles, pegs and a skull over the entrance; LOD0/1/2 provided. Visual blockout; not enterable.",
                   "max_triangles": 900, "generator": f"{GENERATOR} (make_hide_tent)", "pivot": "ground at the centre; embedded 0.05 m",
                   "notes": "Hull collision proxy; the door is a raised dark slab leaning on the cone, there is no interior."}
    return build


# ---- lava bank and volcano rim segments (priority 2, modular, snap end to end along +X)
def make_lava_bank():
    """One 16-stud segment of a lava river: sunken crust channel with an ember strip, rocky banks left and right."""
    def make(a, lod):
        crust, bd, bas, ember = AM("lava crust"), AM("basalt dark"), AM("basalt"), AM("ember orange")
        B(a, "channel crust", (MOD, 1.9, 0.12), crust, (MOD / 2, 0.0, 0.06))
        if lod < 2:
            B(a, "ember strip", (MOD, 0.7, 0.05), ember, (MOD / 2, 0.0, 0.14))
        n = (7, 4, 3)[lod]
        for side in (-1, 1):
            rr = random.Random(1100 + side)
            for k in range(n):
                x = (k + 0.5) * MOD / n
                w = MOD / n * 1.25
                h = 0.55 + 0.35 * math.sin(2 * math.pi * 2 * x / MOD + side) + rr.uniform(0.0, 0.25)   # two whole cycles: ends match
                y = side * (1.55 + 0.25 * math.sin(2 * math.pi * 3 * x / MOD))
                C.rock(a, f"bank {side} {k}", (w, 1.5, h * 2), [bd if k % 2 == 0 else bas], loc=(x, y, h * 0.5 - 0.05),
                       rot=(0, 0, rr.uniform(-12, 12)), seed=1120 + k + (50 if side > 0 else 0), detail=0, jag=0.3)
            if lod == 0:
                for k in range(3):
                    x = (k + 0.5) * MOD / 3 + rr.uniform(-0.3, 0.3)
                    shard(a, f"bank spike {side} {k}", [AM("obsidian")], 0.18, rr.uniform(0.8, 1.4), sides=4, rings=1, tip=0.9, z0=0.2,
                          seed=1160 + k, lean=(0.0, side * 0.2), loc=(x, side * 2.15, 0))

    def build():
        b = Build("env-ashlands-lava-bank", "Ashlands Lava Bank", max_tris=1100, xy_tol=100.0,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.45,
                         "eldoria_pivot_note": "segment start x = 0 on the river centre line, one 16-stud module along +X; bank profile is periodic (whole sine cycles), so segments chain approximately"})
        o = lod_loop(b, make, (1, 2))
        for side in (-1, 1):
            pts = [tuple(v.co) for v in o.data.vertices if v.co.y * side > 1.0]
            b.col_hull(f"bank {side}", pts, "mesh")
        return b, {"description": "Ashlands lava river segment, one 16-stud module: a 1.9 m crust channel with an ember strip (baked colour, not emissive) between two rocky banks with square obsidian posts; chains end to end; LOD0/1/2 provided.",
                   "max_triangles": 1100, "generator": f"{GENERATOR} (make_lava_bank)", "pivot": "segment start x=0 on the centre line, ground z=0",
                   "notes": "Each bank has a convex hull proxy built from the bank rocks (the hull spans the rock tops, so gaps between rocks are filled); the channel has no collision proxy (it is a visual strip, the glowing lava has no damage logic here). The height and offset profiles are periodic, but per-rock jitter, seeds and rotations differ, so the two ends are similar, not identical; seams are unchecked in Studio."}
    return build


def make_volcano_rim():
    """One 48-stud (3 cells) crater-rim wall segment: outer ash slope, jagged crest, inner lava-crust face with an ember foot."""
    L = 3 * MOD

    def make(a, lod):
        bas, bd, ash, crust, ember = AM("basalt"), AM("basalt dark"), AM("ash grey"), AM("lava crust"), AM("ember orange")
        n = (10, 6, 4)[lod]
        rr = random.Random(1300)
        for k in range(n):
            x = (k + 0.5) * L / n
            ph = 2 * math.pi * x / L
            h = 3.4 + 0.9 * math.sin(ph * 2) + 0.5 * math.sin(ph * 3 + 1.0) + rr.uniform(-0.2, 0.2)      # whole cycles over L: ends match
            C.rock(a, f"rim crest {k}", (L / n * 1.5, 3.0, h * 1.05), [bd if k % 2 else bas, ash], loc=(x, 0.0, h * 0.3),
                   rot=(0, 0, rr.uniform(-8, 8)), seed=1310 + k, detail=(1, 0, 0)[lod], jag=0.32)
            C.rock(a, f"rim outer {k}", (L / n * 1.5, 4.2, h * 0.8), [ash, bas], loc=(x, 2.6, h * 0.15), seed=1340 + k, detail=0, jag=0.25)
            C.rock(a, f"rim inner {k}", (L / n * 1.5, 3.4, h * 0.7), [crust, bd], loc=(x, -2.4, h * 0.13), seed=1370 + k, detail=0, jag=0.25)
        B(a, "ember foot", (L, 0.9, 0.12), ember, (L / 2, -3.1, 0.06))
        if lod == 0:
            for k in range(7):
                x = (k + 0.5) * L / 7 + rr.uniform(-0.3, 0.3)
                shard(a, f"rim spike {k}", [AM("obsidian")], 0.3, rr.uniform(1.4, 2.4), sides=4, rings=1, tip=0.9, z0=-0.4, seed=1400 + k,
                      lean=(rr.uniform(-0.3, 0.3), -0.3), loc=(x, 0.0, 1.6 + 0.7 * math.sin(2 * math.pi * 2 * x / L)))

    def build():
        b = Build("env-ashlands-volcano-rim", "Ashlands Volcano Rim Segment", max_tris=2000, xy_tol=100.0,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.8,
                         "eldoria_pivot_note": "segment start x = 0 on the crest line, 48 studs (3 cells) along +X; inner lava face towards -Y; crest height profile is periodic (whole sine cycles), so segments chain approximately straight"})
        o = lod_loop(b, make, (1, 2))
        b.col_hull("rim wall", [tuple(v.co) for v in o.data.vertices], "mesh")
        return b, {"description": "Ashlands volcano crater-rim wall segment, 48 studs long: ash-grey outer slope, jagged basalt crest with partly buried square obsidian posts and a lava-crust inner face with an ember foot strip (baked colour); chains end to end for a crater ring; LOD0/1/2 provided.",
                   "max_triangles": 2000, "generator": f"{GENERATOR} (make_volcano_rim)", "pivot": "segment start x=0 on the crest line, ground z=0",
                   "notes": "One convex hull proxy over the wall rocks (over the whole mesh, so it fills the gaps between crest rocks and the space under the crest); whether it is walkable is not checked in Studio. Straight segment: a curved crater ring is built by placing rotated copies (the 48-stud length stays under the 64-stud rule)."}
    return build


# =========================================================================== VOLCANO CONE (landmark)
# Closed thick-shell sectors from ONE function of (column index, height), so module seams share exact vertices.
# NA columns around; LOD levels only take subsets of the LOD0 columns and heights.
VC_NA = 48                      # angle columns of LOD0 (12 per quadrant)
VC_C = 4 * MOD                  # centre of the 8 x 8 cell footprint (17.92 m)
VC_SPLIT = 2 * MOD              # lower / upper module boundary (8.96 m, on the grid)
VC_TOP = 16.0
VC_Z_LO = [[0.0, 1.5, 3.2, 5.0, 7.0, VC_SPLIT], [0.0, 3.2, 7.0, VC_SPLIT], [0.0, 5.0, VC_SPLIT]]
VC_Z_UP = [[VC_SPLIT, 10.6, 12.4, 14.2, VC_TOP], [VC_SPLIT, 12.4, VC_TOP], [VC_SPLIT, VC_TOP]]
VC_STREAM = (34, 35, 36)        # lava stream columns (centre = front, -Y)


def vc_noise(i, z, salt):
    return random.Random((i % VC_NA) * 100003 + int(round(z * 100)) * 31 + salt).uniform(-1.0, 1.0)


def vc_r(z):
    return 15.8 - 10.2 * (max(z, 0.0) / VC_TOP) ** 0.75


def vc_t(z):
    return 3.0 - 0.6 * z / VC_TOP


def vc_point(i, z, inner=False):
    """Vertex on column i at nominal height z. The top level gets a jagged crater rim."""
    th = 2 * math.pi * (i % VC_NA) / VC_NA
    zz = z + (vc_noise(i, z, 7) * 0.8 if z >= VC_TOP - 1e-6 else 0.0)
    ridge = 0.3 * math.sin(th * 9) + 0.15 * math.sin(th * 17 + z)
    r = vc_r(z) + vc_noise(i, z, 1) * (0.28 if z > 0 else 0.2) + ridge * (1.0 - 0.5 * z / VC_TOP)
    if i % VC_NA in VC_STREAM and not inner:
        r -= 0.35                                   # the stream runs in a shallow gully
    if inner:
        r -= vc_t(z)
    return Vector((VC_C + r * math.cos(th), VC_C + r * math.sin(th), zz))


def vc_sector(a, name, q, step, levels, mats):
    """Closed shell of quadrant q (0..3). mats = [basalt, basalt dark, lava crust, ember, ash]."""
    cols = list(range(q * VC_NA // 4, (q + 1) * VC_NA // 4 + 1, step))
    bm = bmesh.new()
    out = [[bm.verts.new(vc_point(i, z)) for i in cols] for z in levels]
    inn = [[bm.verts.new(vc_point(i, z, True)) for i in cols] for z in levels]

    def face(vs, mi):
        f = bm.faces.new(vs)
        f.material_index = mi

    for k in range(len(levels) - 1):
        for j in range(len(cols) - 1):
            span = range(cols[j], cols[j + 1])
            if step == 1:
                mi = 3 if cols[j] == VC_STREAM[1] else 2 if cols[j] in VC_STREAM else (1 if vc_noise(cols[j], levels[k], 3) > 0.25 else 0)
            else:
                mi = 2 if any(c in VC_STREAM for c in span) else (1 if vc_noise(cols[j], levels[k], 3) > 0.25 else 0)
            face([out[k][j], out[k][j + 1], out[k + 1][j + 1], out[k + 1][j]], mi)
            face([inn[k][j + 1], inn[k][j], inn[k + 1][j], inn[k + 1][j + 1]], 2)
    top = len(levels) - 1
    for j in range(len(cols) - 1):
        face([out[0][j + 1], out[0][j], inn[0][j], inn[0][j + 1]], 1)
        face([out[top][j], out[top][j + 1], inn[top][j + 1], inn[top][j]], 4 if levels[top] >= VC_TOP - 1e-6 else 1)
    for j, flip in ((0, False), (len(cols) - 1, True)):
        for k in range(top):
            vs = [out[k][j], out[k + 1][j], inn[k + 1][j], inn[k][j]]
            face(vs[::-1] if flip else vs, 1)
    return C.emit(a, name, bm, mats, smooth=False)


def vc_lake(a, sides, mats):
    r = vc_r(12.0) - vc_t(12.0) + 1.2               # reaches into the wall (wall is 2.5 m thick here)
    bm = bmesh.new()
    bot = [bm.verts.new((VC_C + r * math.cos(2 * math.pi * i / sides), VC_C + r * math.sin(2 * math.pi * i / sides), 11.6)) for i in range(sides)]
    top = [bm.verts.new((v.co.x, v.co.y, 12.0)) for v in bot]
    cb, ct = bm.verts.new((VC_C, VC_C, 11.6)), bm.verts.new((VC_C, VC_C, 12.0))
    for i in range(sides):
        j = (i + 1) % sides
        f = bm.faces.new([top[i], top[j], ct])
        f.material_index = 3 if i % 3 == 0 else 2
        bm.faces.new([bot[j], bot[i], cb])
        bm.faces.new([bot[i], bot[j], top[j], top[i]])
    return C.emit(a, name="lake", bm=bm, mats=mats, smooth=False)


VC_QUADS = ("ne", "nw", "sw", "se")


def vc_origin(q, upper):
    return (VC_C if q in (0, 3) else 0.0, VC_C if q in (0, 1) else 0.0, VC_SPLIT if upper else 0.0)


def build_volcano_cone():
    b = Build("env-ashlands-volcano-cone", "Ashlands Volcano Cone", max_tris=12000, xy_tol=100.0,
              props={"eldoria_world": "ashlands", "eldoria_poi": "Volcano Cone", "eldoria_ground_embed": 0.1,
                     "eldoria_origin_note": "ROOT = minimum corner of the 8 x 8 cell footprint; quadrant modules are 4 x 4 cells; "
                                            "eldoria_xy_tol waives the centre rule for this modular landmark"})
    a = b.a
    mats = [AM("basalt"), AM("basalt dark"), AM("lava crust"), AM("ember orange"), AM("ash grey")]
    spec = []                                     # (module name, origin, cells)
    for q, qn in enumerate(VC_QUADS):
        for upper, zs, tag in ((False, VC_Z_LO, "base"), (True, VC_Z_UP, "rim")):
            name = f"{tag}-{qn}"
            o = vc_sector(a, name, q, 1, zs[0], mats)
            b.module(name, [o], vc_origin(q, upper), (4, 4, 2), "structure",
                     "quadrant shell of the volcano cone" + (" with the jagged crater rim" if upper else ""))
            spec.append(name)
            # one hull per two columns and per LOD0 height band: thin convex slices that follow the flank
            for k in range(len(zs[0]) - 1):
                for s0 in range(q * 12, (q + 1) * 12, 2):
                    pts = [tuple(vc_point(i, z, inner)) for z in zs[0][k:k + 2] for i in range(s0, s0 + 3) for inner in (False, True)]
                    b.col_hull(f"{name} {s0}-{k}", pts, name)
    lake = vc_lake(a, 24, mats)
    lake_origin = (2 * MOD, 2 * MOD, VC_SPLIT)
    b.module("crater-lake", [lake], lake_origin, (4, 4, 1), "structure", "lava lake disc inside the crater (baked colour, not emissive)")
    b.col_hull("lake floor", [tuple(Vector(lake_origin) + v.co) for v in b.modules[-1]["obj"].data.vertices], "crater-lake")

    for level, step, sides in ((1, 2, 16), (2, 3, 12)):
        la = b.lod_asset(level)
        items = [(f"{tag}-{qn}", vc_origin(q, upper), lambda la, q=q, zs=zs, step=step, level=level: vc_sector(la, f"LOD{level}", q, step, zs[level], mats))
                 for q, qn in enumerate(VC_QUADS) for upper, zs, tag in ((False, VC_Z_LO, "base"), (True, VC_Z_UP, "rim"))]
        items.append(("crater-lake", lake_origin, lambda la, sides=sides: vc_lake(la, sides, mats)))
        for name, origin, make in items:
            o = make(la)
            o.name = o.data.name = f"{b.a.name} | LOD{level} {name}"
            o.data.transform(Matrix.Translation(-Vector(origin)))
            o.location = origin
            o.hide_render = True
            o["eldoria_lod"] = level
            o["eldoria_module"] = name
            xs = [v.co.x for v in o.data.vertices]; ys = [v.co.y for v in o.data.vertices]; zs_ = [v.co.z for v in o.data.vertices]
            if max(max(xs) - min(xs), max(ys) - min(ys), max(zs_) - min(zs_)) >= 64 * 0.28:
                raise SystemExit(f"LOD{level} {name} exceeds 64 studs")
    bpy.context.view_layer.update()              # main() skips auto LODs, so matrices must be fresh before the trim step

    return b, {"description": "Ashlands volcano cone: a 16.8 m (60 studs) high, 32 m wide crater cone of basalt with a lava-crust gully and ember stream on the front, "
                              "a jagged ash-topped crater rim and a lava lake inside; nine modules (four base quadrants, four rim quadrants, one lake), each under 64 studs.",
               "max_triangles": 12000, "generator": f"{GENERATOR} (build_volcano_cone)",
               "pivot": "ROOT at the minimum corner of the 8 x 8 cell footprint; base modules at z = 0, rim and lake modules at z = 8.96 m",
               "notes": "Static blockout on the Ashlands trim sheet. Lava and crater glow are baked colour (no emissive). "
                        "Collision: 216 thin convex hulls (two columns x one height band) plus one for the lake; walkability is not checked in Studio. "
                        "LOD1/LOD2 are coarser samples of the same function per module (no merged far proxy)."}


def make_pyre():
    def make(a, lod):
        char, ember, iron, bone, stone = AM("char wood"), AM("ember orange"), AM("iron"), AM("bone"), AM("basalt")
        # four cross-hatched layers of square logs, each layer resting on the one below
        for layer, (length, off) in enumerate(((3.0, 0.85), (2.7, 0.75), (2.4, 0.65), (2.0, 0.5))):
            z = 0.15 + 0.3 * layer
            for k, side in enumerate((-1, 1)):
                size = (length, 0.3, 0.3) if layer % 2 == 0 else (0.3, length, 0.3)
                loc = (0.0, side * off, z) if layer % 2 == 0 else (side * off, 0.0, z)
                B(a, f"log {layer}{k}", size, char, loc)
        B(a, "ember bed", (0.9, 1.1, 0.1), ember, (0.0, 0.0, 0.05))
        B(a, "post", (0.22, 0.22, 3.2), char, (0.0, 0.0, 1.6))
        B(a, "post crossbar", (1.1, 0.14, 0.14), iron, (0.0, -0.17, 2.6))
        if lod < 2:
            n = 10 if lod == 0 else 7
            for k in range(n):
                t = 2 * math.pi * k / n + 0.2
                C.rock(a, f"ring stone {k}", (0.55, 0.45, 0.4), [stone], loc=(2.05 * math.cos(t), 2.05 * math.sin(t), 0.14),
                       rot=(0, 0, math.degrees(t)), seed=1500 + k, detail=0, jag=0.25)
        if lod == 0:
            skull(a, "pyre", (0.0, 0.0, 3.29), 0.34, bone, AM("basalt dark"))

    def build():
        b = Build("env-ashlands-pyre", "Ashlands Pyre", max_tris=900, xy_tol=1.0,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.2, "eldoria_pivot_note": "ground at the pyre centre; skull faces -Y"})
        lod_loop(b, make, (1, 2))
        b.col_box("log stack", (3.0, 2.7, 1.2), (0.0, 0.0, 0.6), "mesh")
        b.col_box("post", (0.3, 0.3, 2.1), (0.0, 0.0, 2.25), "mesh")
        return b, {"description": "Ashlands orc pyre: a cross-hatched stack of charred square logs over an ember bed, a tall post with an iron crossbar and a skull, inside a ring of basalt stones; LOD0/1/2 provided. Unlit: the ember bed is baked colour, no flames.",
                   "max_triangles": 900, "generator": f"{GENERATOR} (make_pyre)", "pivot": "ground at the pyre centre",
                   "notes": "Two box collision proxies (log stack and post); the stone ring does not collide and the post box reaches only the lower half of the skull; the stack box covers the outer log ends and so is slightly generous at the corners."}
    return build


# =========================================================================== FORTRESS KIT (priority 2: walls, towers, gate, spikes)
# Original design: "Blackfang" war fortress of the orc realm. Battered basalt curtain wall with machicolation corbels and spiked
# merlons, fang buttresses, octagonal corner towers with a horned crown, a gatehouse with a closed portcullis and a great skull,
# stakes and palisade ends. Modular along +X on the 16-stud grid. Textured with the uploaded Blacktusk trim sheet.
FW_L = 3 * MOD            # wall module length, 13.44 m = 48 studs
FW_YC = MOD               # wall centre line y = 4.48 m (module is 2 cells deep: y 0..8.96)
FW_WALK = 8.4             # wall walk level in m


def _M():
    keys = (("bl", "basalt blocks"), ("br", "basalt"), ("bd", "basalt dark"), ("ir", "iron"), ("ch", "char wood"),
            ("bo", "bone"), ("cl", "red cloth"), ("em", "ember orange"), ("lc", "lava crust"), ("ob", "obsidian"))
    return {k: AM(v) for k, v in keys}


def rect4(x0, x1, y0, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def _rz(pts, ang, org):
    if not ang:
        return pts
    c, s = math.cos(math.radians(ang)), math.sin(math.radians(ang))
    return [(org[0] + (x - org[0]) * c - (y - org[1]) * s, org[1] + (x - org[0]) * s + (y - org[1]) * c) for x, y in pts]


def hexa(a, name, mat, bot, z0, top, z1, tilt=None, rotz=0.0, org=(0.0, 0.0)):
    """Closed 8-vertex block with flat faces. bot/top = 4 (x, y) corners counter-clockwise; tilt = (sx, sy) tips the top plane."""
    bm = bmesh.new()
    bot, top = _rz(bot, rotz, org), _rz(top, rotz, org)
    cx = sum(p[0] for p in top) / 4
    cy = sum(p[1] for p in top) / 4
    vb = [bm.verts.new((x, y, z0)) for x, y in bot]
    vt = [bm.verts.new((x, y, z1 + (tilt[0] * (x - cx) + tilt[1] * (y - cy) if tilt else 0.0))) for x, y in top]
    bm.faces.new(list(reversed(vb)))
    bm.faces.new(vt)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((vb[i], vb[j], vt[j], vt[i]))
    return C.emit(a, name, bm, mat, None, smooth=False)


def blk(a, name, mat, x0, x1, y0, y1, z0, z1, top=None, tilt=None, rotz=0.0, org=(0.0, 0.0)):
    t = top or (x0, x1, y0, y1)
    return hexa(a, name, mat, rect4(x0, x1, y0, y1), z0, rect4(*t), z1, tilt, rotz, org)


def fang(a, name, mat, cx, cy, z0, h, w, d, lean=(0.0, 0.0), tip=0.05, rotz=0.0, org=None):
    """Pointed spike: w x d base at z0 centred on (cx, cy), tip at height h leaning by `lean`."""
    o = org or (cx, cy)
    return hexa(a, name, mat, rect4(cx - w / 2, cx + w / 2, cy - d / 2, cy + d / 2), z0,
                rect4(cx + lean[0] - tip / 2, cx + lean[0] + tip / 2, cy + lean[1] - tip / 2, cy + lean[1] + tip / 2), z0 + h,
                None, rotz, o)


def oct_ring(cx, cy, rx, ry, cut):
    """8 corners of a chamfered rectangle, counter-clockwise."""
    return [(cx + rx - cut, cy - ry), (cx + rx, cy - ry + cut), (cx + rx, cy + ry - cut), (cx + rx - cut, cy + ry),
            (cx - rx + cut, cy + ry), (cx - rx, cy + ry - cut), (cx - rx, cy - ry + cut), (cx - rx + cut, cy - ry)]


def oct_loft(a, name, mat, cx, cy, z0, r0, z1, r1, cut=1.0):
    """Chamfered (octagonal) battered prism from half-sizes r0=(rx, ry) at z0 to r1 at z1; closed, flat shaded."""
    bm = bmesh.new()
    vb = [bm.verts.new((x, y, z0)) for x, y in oct_ring(cx, cy, r0[0], r0[1], cut)]
    vt = [bm.verts.new((x, y, z1)) for x, y in oct_ring(cx, cy, r1[0], r1[1], cut)]
    bm.faces.new(list(reversed(vb)))
    bm.faces.new(vt)
    for i in range(8):
        j = (i + 1) % 8
        bm.faces.new((vb[i], vb[j], vt[j], vt[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return C.emit(a, name, bm, mat, None, smooth=False)


def fo(z):
    """Half thickness of the curtain wall body at height z (battered)."""
    return 2.9 - 0.5 * min(z, 3.4) / 3.4 - 0.3 * max(0.0, min(z, 7.9) - 3.4) / 4.5


def plate(a, name, mat, x0, x1, z0, z1, off=0.05, thick=0.16, yc=FW_YC, rear=False):
    """Thin plate lying on the battered wall face (front, or rear when rear=True)."""
    s = 1 if rear else -1
    f0, f1 = fo(z0), fo(z1)
    if rear:
        return hexa(a, name, mat, rect4(x0, x1, yc + f0 - thick, yc + f0 + off), z0, rect4(x0, x1, yc + f1 - thick, yc + f1 + off), z1)
    return hexa(a, name, mat, rect4(x0, x1, yc - f0 - off, yc - f0 + thick), z0, rect4(x0, x1, yc - f1 - off, yc - f1 + thick), z1)


def ember_pot(a, m, x, y, z, s=1.0, sides=6):
    C.cylinder(a, "pot bowl", 0.26 * s, 0.4 * s, m["ir"], loc=(x, y, z + 0.5 * s), sides=sides, radius_top=0.5 * s, bevel=0)
    C.cylinder(a, "pot coals", 0.46 * s, 0.1 * s, m["em"], loc=(x, y, z + 0.72 * s), sides=sides, bevel=0)
    for k in range(3):
        t = 2 * math.pi * k / 3 + 0.3
        stake(a, f"pot leg {k}", m["ir"], (x + 0.45 * s * math.cos(t), y + 0.45 * s * math.sin(t), z),
              (x + 0.12 * s * math.cos(t), y + 0.12 * s * math.sin(t), z + 0.4 * s), 0.06 * s, sides=4)


# --------------------------------------------------------------------------- curtain wall
def fort_wall(a, lod, seed=5101, breach=None, stair=False):
    """One 48-stud curtain wall segment. breach: {section: top z} replaces those sections by jagged stumps. stair: ramp up the rear."""
    m = _M()
    rnd = random.Random(seed)
    L, yc = FW_L, FW_YC
    N = 6 if (breach or lod == 0) else (3 if lod == 1 else 2)
    dx = L / N
    prof = breach or {}
    for i in range(N):
        x0, x1 = i * dx, (i + 1) * dx
        xm = (x0 + x1) / 2
        h = prof.get(i)
        j = 0.0 if (i in (0, N - 1) or lod) else rnd.uniform(-0.12, 0.12)
        zt = 7.9 if h is None else min(h, 7.9)
        tl = None if h is None else (rnd.uniform(-0.45, 0.45), rnd.uniform(-0.25, 0.25))
        z1 = min(zt, 3.4)
        if lod and h is None:                   # one battered block per section
            blk(a, f"body {i}", m["bl"], x0, x1, yc - 2.9, yc + 2.9, 0.0, 7.9, top=(x0, x1, yc - fo(7.9), yc + fo(7.9)))
        else:
            blk(a, f"plinth {i}", m["bl"], x0, x1, yc - 2.9 - j, yc + 2.9, 0.0, z1, top=(x0, x1, yc - fo(z1), yc + fo(z1)),
                tilt=tl if zt <= 3.4 else None)
            if zt > 3.4:
                blk(a, f"mid {i}", m["bl"], x0, x1, yc - fo(3.4), yc + fo(3.4), 3.4, zt, top=(x0, x1, yc - fo(zt), yc + fo(zt)), tilt=tl)
        if h is not None:
            continue
        # machicolation deck, parapet and merlons
        blk(a, f"deck {i}", m["bl"], x0, x1, yc - 2.75, yc + 2.2, 7.9, FW_WALK)
        ph = 1.2 + (0.0 if lod else rnd.uniform(-0.1, 0.15))
        blk(a, f"parapet {i}", m["bl"], x0, x1, yc - 2.75, yc - 2.05, FW_WALK, FW_WALK + ph)
        if lod < 2:
            for k, f in enumerate((0.26, 0.74) if lod == 0 else (0.5,)):
                mx = x0 + dx * f
                mh = 1.1 + rnd.uniform(0.0, 1.5)
                blk(a, f"merlon {i}{k}", m["bl"], mx - 0.5, mx + 0.5, yc - 2.8, yc - 2.0, FW_WALK + ph, FW_WALK + ph + mh,
                    top=(mx - 0.12 + rnd.uniform(-0.1, 0.1), mx + 0.1, yc - 3.3 - 0.25 * mh / 2.5, yc - 3.05 - 0.25 * mh / 2.5))
                if lod == 0 and (i + k) % 2 == 0:
                    fang(a, f"merlon spike {i}{k}", m["ir"], mx, yc - 2.45, FW_WALK + ph + mh * 0.6, 1.35, 0.2, 0.2,
                         lean=(rnd.uniform(-0.1, 0.1), -0.45))
        if lod == 0:
            blk(a, f"rear rail {i}", m["bl"], x0, x1, yc + 1.95, yc + 2.2, FW_WALK, FW_WALK + 0.45)
            for k in (0.3, 0.72):
                fang(a, f"rear post {i}{k}", m["ch"], x0 + dx * k, yc + 2.08, FW_WALK, 1.0 + rnd.uniform(0, 0.4), 0.22, 0.22,
                     lean=(0.0, 0.18))
            blk(a, f"plank deck {i}", m["ch"], x0 + 0.02, x1 - 0.02, yc - 2.0, yc + 1.9, FW_WALK, FW_WALK + 0.1)
            jx = x0 + dx * 0.5
            blk(a, f"joist {i}", m["ch"], jx - 0.16, jx + 0.16, yc + fo(7.0) - 0.1, yc + 3.1, 7.2, 7.85)
            stake(a, f"joist brace {i}", m["ch"], (jx, yc + 3.0, 7.7), (jx, yc + fo(5.2) + 0.05, 5.2), 0.12, sides=4)
        # corbels under the overhang
        if lod == 0:
            for k, f in enumerate((0.25, 0.75)):
                cx = x0 + dx * f
                hexa(a, f"corbel {i}{k}", m["bd"], rect4(cx - 0.17, cx + 0.17, yc - fo(6.6) - 0.05, yc - fo(6.6) + 0.35), 6.6,
                     rect4(cx - 0.32, cx + 0.32, yc - 2.7, yc - fo(7.9) + 0.3), 7.9)
        # coursing ledge on the face
        if lod == 0:
            blk(a, f"ledge {i}", m["bd"], x0 + 0.1, x1 - 0.1, yc - fo(5.5) - 0.16, yc - fo(5.5) + 0.2, 5.5, 5.7)
    if N == 6 and lod < 2:
        for px in (dx, 3 * dx, 5 * dx):
            if any(prof.get(s) is not None for s in (round(px / dx) - 1, round(px / dx))):
                continue
            w = 1.55
            hexa(a, f"pier {px:.1f}", m["bl"], rect4(px - w / 2, px + w / 2, yc - 3.95, yc - 2.3), 0.0,
                 rect4(px - 0.38, px + 0.38, yc - 2.75, yc - 2.15), 7.5)
            if lod == 0:
                fang(a, f"pier spike {px:.1f}", m["ir"], px, yc - 3.55, 4.6, 1.5, 0.34, 0.34, lean=(0.0, -1.7), tip=0.07)
            # tall fang spire standing on the machicolation deck above the buttress (breaks the parapet line)
            hexa(a, f"pier spire {px:.1f}", m["bd"], rect4(px - 0.62, px + 0.62, yc - 3.0, yc - 1.9), 7.9,
                 rect4(px - 0.07 + 0.1, px + 0.07 + 0.1, yc - 3.75, yc - 3.6), 12.6 + 0.5 * ((round(px / dx) % 3) - 1))
            if lod == 0:
                blk(a, f"spire band {px:.1f}", m["ir"], px - 0.5, px + 0.5, yc - 3.05, yc - 2.55, 9.9, 10.2)
    if lod == 0:
        # face details: arrow slits, iron belt, glowing fissures, hanging banner, skull, fang spikes and a brazier
        for sx in (3.0, 5.9, 7.5, 10.4):
            if prof.get(int(sx / dx)) is None:
                plate(a, f"slit {sx}", m["bd"], sx - 0.17, sx + 0.17, 4.7, 6.1, off=0.07, thick=0.12)
        blk(a, "iron belt", m["ir"], 0.0, L, yc - fo(3.4) - 0.12, yc - fo(3.4) + 0.2, 3.2, 3.7)
        if not prof:
            plate(a, "fissure a", m["lc"], 3.1, 4.0, 0.5, 2.9, off=0.04)
            plate(a, "fissure b", m["lc"], 9.6, 10.9, 0.4, 2.6, off=0.04)
            C.banner(a, "wall banner", 1.15, 3.6, m["cl"], loc=(4.48, yc - 2.82, 7.5), tail="swallow")
            C.banner(a, "wall banner b", 1.0, 2.6, m["cl"], loc=(8.96, yc - 2.82, 7.5), tail="swallow")
            skull(a, "wall", (6.72, yc - 4.35, 3.4), 0.95, m["bo"], m["bd"])
            ember_pot(a, m, 10.0, yc + 0.6, FW_WALK + 0.1, 0.8)
            for k, (fx, fz) in enumerate(((1.0, 5.2), (3.4, 6.4), (8.1, 5.0), (10.4, 6.3), (12.4, 5.6))):
                fang(a, f"face spike {k}", m["ir"], fx, yc - fo(fz) + 0.1, fz, 1.0, 0.2, 0.2, lean=(0.05, -0.85 - 0.1 * (k % 2)), tip=0.05)
        else:
            lo, hi = min(prof), max(prof)
            cxb = (lo + hi + 1) * dx / 2
            for k in range(5):
                bx_ = cxb + rnd.uniform(-2.6, 2.6)
                stake(a, f"splinter {k}", m["ch"], (bx_, yc + 2.0 + rnd.uniform(0, 0.6), rnd.uniform(1.8, 3.0)),
                      (bx_ + rnd.uniform(-0.5, 0.5), yc + 2.9 + rnd.uniform(0, 0.8), rnd.uniform(2.6, 4.2)), 0.16, sides=4)
            rubble(a, rnd, 16, cxb, yc - 0.2, 4.2, m["bl"], (0.7, 1.7), seed=seed * 3, detail=1)
            for sec in sorted(prof):                      # jagged tops: tall wedge teeth along both faces of every stump
                xs0 = sec * dx
                ht = min(prof[sec], 7.9)
                for t in range(5):
                    tx = xs0 + dx * (0.12 + 0.19 * t)
                    face = -1 if t % 2 == 0 else 1
                    fang(a, f"stump tooth {sec}{t}", m["bl"], tx, yc + face * (fo(ht) - 0.75), ht - 0.3, 1.0 + rnd.uniform(0.5, 2.1) * (1.3 if sec == lo else 1.0),
                         1.0 + rnd.uniform(0, 0.5), 0.8, lean=(rnd.uniform(-0.3, 0.3), face * rnd.uniform(-0.2, 0.3)), tip=0.2, rotz=rnd.uniform(-20, 20))
            for k in range(4):
                bx2 = cxb + rnd.uniform(-3.5, 3.5)
                rubble(a, rnd, 2, bx2, yc + rnd.choice((-3.6, 3.6)), 0.6, m["bd"], (0.5, 1.1), seed=seed * 11 + k)
            for k in range(3):
                x = cxb + (k - 1) * 2.2
                fang(a, f"fallen merlon {k}", m["bl"], x, yc - 3.4 - 0.4 * k, 0.0, 0.7, 0.9, 0.7, lean=(0.7, -0.6), tip=0.1)
    if stair:
        _wall_stair(a, lod, m)


def _wall_stair(a, lod, m):
    """Steep stone ramp up the rear face (y 6.7..8.9), from the ground at x = 0.9 to the wall walk at x = 13.44."""
    L, yc = FW_L, FW_YC
    n = 19 if lod == 0 else (10 if lod == 1 else 4)
    x0, rise = 0.9, FW_WALK
    run = (L - x0) / n
    pts = [(x0, 0.0)] + [p for k in range(n) for p in ((x0 + run * k, rise * (k + 1) / n), (x0 + run * (k + 1), rise * (k + 1) / n))] + [(L, 0.0)]
    yb = yc + 2.1 + 1.0
    C.slab(a, "stair block", pts, 2.0, m["bl"], loc=(0, yb + 0.05, 0), axis="Y", bevel=0.0, smooth=False)
    # outer rail: leaning charred stakes with an iron cap rail
    for k in range(0, n, 3 if lod == 0 else 6):
        xx = x0 + run * (k + 0.5)
        zz = rise * (k + 1) / n
        fang(a, f"rail post {k}", m["ch"], xx, yb + 0.95, zz, 1.5, 0.26, 0.26, lean=(0.0, 0.2), tip=0.1)
    if lod == 0:
        stake(a, "stair rail", m["ir"], (x0 + 0.4, yb + 0.95, 1.0), (L - 0.3, yb + 0.95, rise + 1.0), 0.07, sides=4)
        skull(a, "stair", (x0 + 0.5, yb + 0.5, 1.3), 0.5, m["bo"], m["bd"])
        # stone landing wing under the first steps
        blk(a, "stair foot", m["bd"], 0.2, 2.2, yb - 1.2, yb + 1.2, 0.0, 0.5)


# --------------------------------------------------------------------------- corner tower
TW_PTS = [(0.0, 4.45), (2.4, 4.0), (4.6, 3.6), (4.62, 3.35), (7.6, 3.2), (10.4, 2.95), (11.7, 4.0), (11.72, 3.85), (14.4, 3.7)]
TW_C = MOD                # tower centre x = y = 4.48 m (2 x 2 cell footprint)


def tw_r(z):
    for (z0, r0), (z1, r1) in zip(TW_PTS, TW_PTS[1:]):
        if z0 <= z <= z1:
            return r0 + (r1 - r0) * (z - z0) / max(1e-6, z1 - z0)
    return TW_PTS[-1][1]


def _radial(a, name, mat, ang, z0, z1, w, off=0.06, depth=0.14, cx=TW_C, cy=TW_C):
    """Plate lying on an octagon face (face centre at angle `ang`), following the batter."""
    r0, r1 = tw_r(z0) * 0.924, tw_r(z1) * 0.924
    return hexa(a, name, mat, [(cx + r0 - depth, cy - w / 2), (cx + r0 + off, cy - w / 2), (cx + r0 + off, cy + w / 2), (cx + r0 - depth, cy + w / 2)], z0,
                [(cx + r1 - depth, cy - w / 2), (cx + r1 + off, cy - w / 2), (cx + r1 + off, cy + w / 2), (cx + r1 - depth, cy + w / 2)], z1,
                rotz=ang, org=(cx, cy))


def fort_tower(a, lod, seed=5201):
    m = _M()
    rnd = random.Random(seed)
    cx = cy = TW_C
    zs = [p[0] for p in TW_PTS]
    if lod == 1:
        zs = [0.0, 4.6, 4.62, 10.4, 11.7, 11.72, 14.4]
    elif lod == 2:
        zs = [0.0, 4.6, 10.4, 11.7, 14.4]

    def of(z):
        return (0.18 * (z / 14.4) ** 1.5, -0.1 * (z / 14.4))
    fm = (lambda k, i: 1 if (k == 0 and i % 3 == 1) else 0) if lod == 0 else None
    column(a, "tower shaft", [m["bl"], m["lc"]], zs, tw_r, of, sides=8, jag=0.05 if lod == 0 else 0.0, aj=0.06 if lod == 0 else 0.0,
           seed=seed, rot=(0, 0, 22.5), loc=(cx, cy, 0), face_mat=fm, cap_mat=0)
    for z in ((4.9, 9.6, 14.1) if lod == 0 else (9.6,)):
        column(a, f"tower band {z}", [m["ir"]], [z - 0.35, z + 0.05], lambda zz, z=z: tw_r(z) * 1.08, of, sides=8, jag=0.0, aj=0.0,
               seed=seed, rot=(0, 0, 22.5), loc=(cx, cy, 0))
    if lod == 0:
        # bracket corbels under the flared fighting platform, spikes on the rim, horns, brazier
        for k in range(8):
            ang = 45.0 * k
            hexa(a, f"tw corbel {k}", m["bd"], [(cx + 2.7, cy - 0.15), (cx + 2.98, cy - 0.15), (cx + 2.98, cy + 0.15), (cx + 2.7, cy + 0.15)], 9.3,
                 [(cx + 2.7, cy - 0.32), (cx + 3.5, cy - 0.32), (cx + 3.5, cy + 0.32), (cx + 2.7, cy + 0.32)], 11.0, rotz=ang, org=(cx, cy))
        for k in range(10):
            ang = 36.0 * k + rnd.uniform(-5, 5)
            rad = 3.42
            px, py = cx + rad * math.cos(math.radians(ang)), cy + rad * math.sin(math.radians(ang))
            fang(a, f"crown spike {k}", m["ir"] if k % 3 == 0 else m["bd"], px, py, 14.35, 1.9 + rnd.uniform(0.0, 1.5), 0.36, 0.62,
                 lean=(0.55 + rnd.uniform(0, 0.3), 0.0), tip=0.07, rotz=ang)
        for sx in (-1, 1):
            horn(a, f"tower horn {sx}", m["bo"], (cx + sx * 0.8, cy - 0.4, 14.35), sx, 2.7, 0.34, sweep=125)
        ember_pot(a, m, cx, cy, 14.35, 1.35)
        # arrow slits, glowing windows, skull, banner, fang spurs
        for ang in (180, 225, 270, 315):
            _radial(a, f"tw slit {ang}", m["bd"], ang, 6.4, 7.9, 0.34)
        for ang in (180, 225, 270, 315, 45, 135):
            _radial(a, f"tw window {ang}", m["bd"], ang, 12.5, 13.9, 1.0, off=0.08)
            _radial(a, f"tw glow {ang}", m["em"], ang, 12.8, 13.6, 0.55, off=0.13, depth=0.05)
        skull(a, "tower", (cx, cy - tw_r(8.9) * 0.924 - 0.3, 8.9), 0.85, m["bo"], m["bd"])
        C.banner(a, "tower banner", 1.2, 4.4, m["cl"], loc=(cx - 1.6, cy - 3.0, 10.3), tail="swallow")
        for k, (ang, hh, ln) in enumerate(((235, 5.4, 1.1), (305, 4.4, 1.0), (205, 3.6, 0.9), (335, 3.4, 0.8), (60, 3.9, 0.9), (120, 3.2, 0.9))):
            rr_ = 4.2
            px, py = cx + rr_ * math.cos(math.radians(ang)), cy + rr_ * math.sin(math.radians(ang))
            fang(a, f"base fang {k}", m["br"], px, py, -0.2, hh, 1.1, 0.9, lean=(-0.9 * math.cos(math.radians(ang)) * ln, -0.9 * math.sin(math.radians(ang)) * ln),
                 tip=0.12, rotz=ang)
    # wall stubs toward +X and +Y so the tower is a true corner piece
    yc = FW_YC
    for rz, tag in ((0.0, "east"), (90.0, "north")):
        blk(a, f"stub plinth {tag}", m["bl"], 7.0, 8.96, yc - 2.9, yc + 2.9, 0.0, 3.4, top=(7.0, 8.96, yc - fo(3.4), yc + fo(3.4)), rotz=rz, org=(cx, cy))
        blk(a, f"stub mid {tag}", m["bl"], 7.0, 8.96, yc - fo(3.4), yc + fo(3.4), 3.4, 7.9, top=(7.0, 8.96, yc - fo(7.9), yc + fo(7.9)), rotz=rz, org=(cx, cy))
        blk(a, f"stub deck {tag}", m["bl"], 7.0, 8.96, yc - 2.75, yc + 2.2, 7.9, FW_WALK, rotz=rz, org=(cx, cy))


# --------------------------------------------------------------------------- gatehouse
GH_X1L, GH_X0R = 4.72, 8.72          # inner faces of the two towers: clear passage 4.0 m (14 studs)
GH_LZ = 9.8                          # lintel top (walk level over the gate)


def gate_tower(a, m, lod, tag, x0, x1, rnd, tall, broken=False):
    yc = FW_YC
    xm = (x0 + x1) / 2
    rx = (x1 - x0) / 2
    ct = 0.95
    oct_loft(a, f"gt plinth {tag}", m["bl"], xm, yc, 0.0, (rx, 3.5), 4.0, (rx, 3.05), ct)
    zt = 9.4 if not broken else 8.0
    oct_loft(a, f"gt body {tag}", m["bl"], xm, yc, 4.0, (rx, 3.05), zt, (rx, 2.7), ct)
    if not broken:
        oct_loft(a, f"gt flare {tag}", m["bl"], xm, yc, 9.4, (rx, 2.7), 10.6, (rx, 3.15), ct)
        ztop = 12.6 if tall else 11.8
        oct_loft(a, f"gt crown {tag}", m["bl"], xm, yc, 10.6, (rx, 3.15), ztop, (rx, 3.0), ct)
        if lod < 2:
            # four round bartizans on the chamfers, corbelled out, with pointed caps (break the boxy outline)
            for k, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1))):
                bx_, by_ = xm + sx * (rx - 0.45), yc + sy * (3.0 - 0.45)
                C.cylinder(a, f"gt bartizan {tag}{k}", 0.55, 2.2, m["bl"], loc=(bx_, by_, ztop - 0.4 + 1.1), sides=8, radius_top=0.95, bevel=0)
                zc = ztop + 1.8
                C.cylinder(a, f"gt bartizan lip {tag}{k}", 1.05, 0.35, m["bd"], loc=(bx_, by_, zc + 0.17), sides=8, bevel=0)
                fang(a, f"gt bartizan cap {tag}{k}", m["ir"], bx_, by_, zc + 0.35, 1.4 + (0.6 if tall else 0.0) + 0.3 * (k % 2), 1.5, 1.5,
                     lean=(0.0, 0.0), tip=0.1, rotz=45.0)
            # central crown spikes behind the bartizans
            for k in range(3):
                px = x0 + (x1 - x0) * (0.25 + 0.25 * k)
                fang(a, f"gt spike {tag}{k}", m["ir"] if k % 2 else m["bd"], px, yc + (-0.9 if k != 1 else 0.9), ztop, (2.4 if tall else 1.8) + rnd.uniform(0, 0.8),
                     0.55, 0.55, lean=(rnd.uniform(-0.2, 0.2), (-0.3 if k != 1 else 0.3)), tip=0.08)
        if lod == 0:
            for k in range(3):
                cxx = x0 + (x1 - x0) * (0.3 + 0.2 * k)
                hexa(a, f"gt corbel f{tag}{k}", m["bd"], rect4(cxx - 0.14, cxx + 0.14, yc - 2.72, yc - 2.45), 8.5,
                     rect4(cxx - 0.3, cxx + 0.3, yc - 3.14, yc - 2.55), 10.6)
                hexa(a, f"gt corbel r{tag}{k}", m["bd"], rect4(cxx - 0.14, cxx + 0.14, yc + 2.45, yc + 2.72), 8.5,
                     rect4(cxx - 0.3, cxx + 0.3, yc + 2.55, yc + 3.14), 10.6)
            _gp(a, f"gt slit {tag}a", m["bd"], xm - 0.5, xm - 0.18, 5.2, 6.8, yc)
            _gp(a, f"gt slit {tag}b", m["bd"], xm + 0.18, xm + 0.5, 5.2, 6.8, yc)
            _gp(a, f"gt win {tag}", m["bd"], xm - 0.55, xm + 0.55, 11.0, 12.1, yc, flare=True)
            _gp(a, f"gt glow {tag}", m["em"], xm - 0.3, xm + 0.3, 11.3, 11.9, yc, flare=True, off=0.1, thick=0.04)
            oct_loft(a, f"gt band {tag}", m["ir"], xm, yc, 3.85, (rx + 0.03, 3.52), 4.2, (rx + 0.03, 3.4), ct)
            oct_loft(a, f"gt band2 {tag}", m["ir"], xm, yc, 9.15, (rx + 0.03, 2.74), 9.5, (rx + 0.03, 2.72), ct)
            _gp(a, f"gt fissure {tag}", m["lc"], x0 + 0.9, x1 - 0.9, 0.5, 2.7, yc, off=0.05, plinth=True)
    else:
        # shattered top: ragged ring of tall wedge shards of different height, split wall teeth and a fallen-block heap
        rim = ((-1.0, -2.3, 3.4), (-0.2, -2.6, 1.6), (0.8, -2.2, 3.9), (1.3, -0.6, 2.2), (1.2, 1.2, 3.1), (0.4, 2.4, 1.4),
               (-0.7, 2.3, 3.6), (-1.35, 0.9, 2.0), (-1.3, -0.7, 2.8))
        for k, (fx, fy, hh) in enumerate(rim):
            fang(a, f"gt shard {k}", m["bl"], xm + fx * rx / 1.3, yc + fy, zt - 0.4, hh + 0.4, 1.3, 1.1,
                 lean=(rnd.uniform(-0.45, 0.45), rnd.uniform(-0.45, 0.45)), tip=0.25 + 0.15 * (k % 3), rotz=rnd.uniform(0, 60))
        oct_loft(a, f"gt break lip {tag}", m["bd"], xm, yc, zt - 0.2, (rx - 0.15, 2.75), zt + 0.5, (rx - 0.6, 2.2), ct)
        for k in range(3):
            stake(a, f"gt rafter {k}", m["ch"], (xm - 1.0 + k * 1.0, yc + 1.0, zt + 0.3), (xm - 0.5 + k * 1.2, yc + 2.8 - k * 0.3, zt + 2.2 + 0.4 * k), 0.17, sides=4)


def _gp(a, name, mat, x0, x1, z0, z1, yc, off=0.07, thick=0.12, flare=False, plinth=False):
    """Plate on the front face of a gate tower (battered 3.05 -> 2.7; the flared crown overhangs to 3.15)."""
    def fy(z):
        if z <= 4.0:
            return 3.5 - 0.45 * z / 4.0
        if z <= 9.4:
            return 3.05 - 0.35 * (z - 4.0) / 5.4
        if z <= 10.6:
            return 2.7 + 0.45 * (z - 9.4) / 1.2
        return 3.15 - 0.15 * (z - 10.6) / 2.0
    return hexa(a, name, mat, rect4(x0, x1, yc - fy(z0) - off, yc - fy(z0) + thick), z0, rect4(x0, x1, yc - fy(z1) - off, yc - fy(z1) + thick), z1)


def fort_gate(a, lod, broken=False, seed=5301):
    m = _M()
    rnd = random.Random(seed + (7 if broken else 0))
    yc = FW_YC
    gate_tower(a, m, lod, "L", 0.0, GH_X1L, rnd, True)
    gate_tower(a, m, lod, "R", GH_X0R, FW_L, rnd, False, broken=broken)
    # lintel: chamfered pointed soffit, solid across the passage depth
    out = [(GH_X1L, 5.0), (6.72, 6.5), (GH_X0R, 5.0), (GH_X0R, GH_LZ), (GH_X1L, GH_LZ)]
    C.slab(a, "lintel", out, 6.0, m["bl"], loc=(0, yc, 0), axis="Y", bevel=0.0, smooth=False)
    xc = (GH_X1L + GH_X0R) / 2
    if lod < 2:
        # spiked walk parapet over the gate
        blk(a, "gate parapet", m["bl"], GH_X1L, GH_X0R, yc - 3.0, yc - 2.35, GH_LZ, GH_LZ + 1.1)
        for k in range(3):
            px = GH_X1L + 0.6 + k * 1.4
            blk(a, f"gate merlon {k}", m["bl"], px - 0.4, px + 0.4, yc - 3.0, yc - 2.35, GH_LZ + 1.1, GH_LZ + 1.7 + 0.5 * (k % 2),
                top=(px - 0.08, px + 0.08, yc - 3.5, yc - 3.4))
    if lod == 0:
        blk(a, "lintel strap", m["ir"], GH_X1L, GH_X0R, yc - 3.1, yc - 2.9, 9.35, 9.7)
        skull(a, "gate", (xc, yc - 3.7, 7.9), 1.75, m["bo"], m["bd"])
        if not broken:
            horn(a, "gate horn L", m["bo"], (xc - 0.95, yc - 3.2, 8.7), -1, 2.2, 0.28, sweep=120)
            horn(a, "gate horn R", m["bo"], (xc + 0.95, yc - 3.2, 8.7), 1, 2.2, 0.28, sweep=120)
        else:
            horn(a, "gate horn L", m["bo"], (xc - 0.95, yc - 3.2, 8.7), -1, 1.1, 0.28, sweep=70, seg=3)
        ember_pot(a, m, GH_X1L + 0.8, yc - 1.0, GH_LZ + 0.05, 0.8)
        ember_pot(a, m, GH_X0R - 0.8, yc + 1.0, GH_LZ + 0.05, 0.8)
        C.banner(a, "gate banner L", 1.3, 5.4, m["cl"], loc=(2.4, yc - 3.2, 10.0), tail="swallow")
        C.banner(a, "gate banner R", 1.3, 3.2 if broken else 5.0, m["cl"], loc=(11.1, yc - 3.2, 9.6), tail="swallow")
        for sx, ln in ((1.0, 4.0), (12.3, 3.6)):
            stake(a, f"gate pike {sx}", m["ir"], (sx, yc - 4.4, 0.0), (sx + 0.05, yc - 4.5, ln), 0.09)
            skull(a, f"pike{sx}", (sx + 0.05, yc - 4.5, ln + 0.28), 0.62, m["bo"], m["bd"])
        for k in range(6):
            px = 0.4 + k * 2.5 + rnd.uniform(-0.2, 0.2)
            if GH_X1L - 0.6 < px < GH_X0R + 0.6:
                continue
            fang(a, f"apron spike {k}", m["ch"], px, yc - 4.2 - rnd.uniform(0, 0.6), 0.0, 2.3 + rnd.uniform(0, 0.8), 0.4, 0.4, lean=(0.0, -0.8), tip=0.07)
    # portcullis (iron grid inside the passage); the broken variant hangs half dropped and bent
    if lod < 2:
        py = yc - 1.7
        nb = 8 if lod == 0 else 4
        for k in range(nb):
            bxp = GH_X1L + 0.32 + k * (GH_X0R - GH_X1L - 0.64) / (nb - 1)
            top = 6.0
            zb = 0.5
            if broken:
                zb = (0.5, 1.4, 2.6, 0.9, 3.6, 1.8, 0.5, 2.2)[k % 8]
            tipx = bxp + (0.0 if not broken else (-0.22 if k % 3 == 0 else 0.0))
            blk(a, f"portcullis bar {k}", m["ir"], bxp - 0.07, bxp + 0.07, py - 0.07, py + 0.07, zb + 0.25, top)
            hexa(a, f"portcullis tip {k}", m["ir"], rect4(tipx - 0.02, tipx + 0.02, py - 0.02, py + 0.02), zb - 0.25,
                 rect4(bxp - 0.07, bxp + 0.07, py - 0.07, py + 0.07), zb + 0.25)
        for k, z in enumerate((1.5, 3.1, 4.7)):
            if broken and k == 0:
                continue
            blk(a, f"portcullis rail {k}", m["ir"], GH_X1L + 0.02, GH_X0R - 0.02, py - 0.09, py + 0.09, z, z + 0.17, tilt=((0.06 if broken else 0.0), 0.0))
        if broken:
            for k in range(3):
                fang(a, f"gate debris {k}", m["bl"], 5.6 + 0.9 * k, yc - 2.6 - 0.3 * k, 0.0, 0.8 + 0.2 * k, 1.1, 0.9, lean=(0.4, -0.2), tip=0.2)
            rubble(a, rnd, 12, 10.9, yc - 4.2, 2.6, m["bl"], (0.7, 1.7), seed=seed * 5, detail=1)
            rubble(a, rnd, 5, 6.2, yc - 3.1, 1.6, m["bl"], (0.5, 1.0), seed=seed * 7)


# --------------------------------------------------------------------------- palisade corner and end
def _pal_line(a, m, p0, p1, step, hmin, hmax, rr, tag, lod, broken=0.0, skip_first=0.0):
    ln = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
    ux, uy = (p1[0] - p0[0]) / ln, (p1[1] - p0[1]) / ln
    nx, ny = -uy, ux
    t, i = skip_first, 0
    while t <= ln + 1e-6:
        for row, off in (((0, -0.24), (1, 0.3)) if lod < 2 else ((0, 0.0),)):
            tt = t + (0.0 if row == 0 else step * 0.5)
            if tt > ln:
                continue
            h = rr.uniform(hmin, hmax)
            if rr.random() < broken:
                h = rr.uniform(2.6, 3.8)
            lx, ly = rr.uniform(-0.2, 0.2), rr.uniform(-0.18, 0.18)
            log(a, f"{tag} log {i}{row}", m["ch"], p0[0] + ux * tt + nx * off, p0[1] + uy * tt + ny * off, h, rr.uniform(0.27, 0.34), (lx, ly),
                sides=(5, 4, 3)[lod], pts=(4, 3, 2)[lod])
        i += 1
        t += step


def fort_palisade_corner(a, lod, seed=5401):
    """L-shaped palisade corner: arms run to x = 0 (west) and y = 8.96 (north); heavy horned corner post."""
    m = _M()
    rr = random.Random(seed)
    yc = FW_YC
    step = (0.66, 1.1, 1.9)[lod]
    _pal_line(a, m, (0.0, yc), (yc - 0.7, yc), step, 5.6, 7.9, rr, "arm w", lod, 0.1)
    _pal_line(a, m, (yc, yc + 0.7), (yc, 2 * MOD), step, 5.6, 7.9, rr, "arm n", lod, 0.1)
    log(a, "corner post", m["ch"], yc, yc, 10.6, 0.55, (-0.3, 0.2), sides=6, pts=4)
    if lod == 0:
        for k in range(3):
            t = 2 * math.pi * k / 3 + 0.5
            stake(a, f"corner brace {k}", m["ch"], (yc + 1.9 * math.cos(t), yc + 1.9 * math.sin(t), 0.0),
                  (yc + 0.45 * math.cos(t), yc + 0.45 * math.sin(t), 5.2 - 0.6 * (k % 2)), 0.26, sides=5)
        blk(a, "corner band low", m["ir"], yc - 0.62, yc + 0.62, yc - 0.62, yc + 0.62, 3.0, 3.35)
        blk(a, "corner band mid", m["ir"], yc - 0.6, yc + 0.6, yc - 0.6, yc + 0.6, 6.3, 6.65)
        skull(a, "corner", (yc, yc - 0.8, 8.2), 0.95, m["bo"], m["bd"])
        for sx in (-1, 1):
            horn(a, f"corner horn {sx}", m["bo"], (yc + sx * 0.5, yc, 9.6), sx, 1.9, 0.26, sweep=120)
        C.banner(a, "corner banner", 1.2, 3.2, m["cl"], loc=(yc + 0.9, yc - 0.9, 8.4), tail="swallow")
        ember_pot(a, m, yc + 1.4, yc - 1.2, 0.0, 0.9)
        for i in range(6):
            x = 0.6 + i * 1.2 + rr.uniform(-0.15, 0.15)
            stake(a, f"apron stake {i}", m["ch"], (x, yc - 2.5, 0.0), (x + rr.uniform(-0.2, 0.2), yc - 3.4, 2.5 + rr.uniform(0, 0.8)), 0.2)
        rubble(a, rr, 4, yc - 1.2, yc - 1.8, 2.4, m["br"], (0.35, 0.8), seed=seed * 3)


def fort_palisade_end(a, lod, seed=5501):
    """Palisade end: staggered rows run in from x = 0, closed by a leaning pair of heavy end posts with crossbeam and skull."""
    m = _M()
    rr = random.Random(seed)
    yc = FW_YC
    step = (0.66, 1.1, 1.9)[lod]
    _pal_line(a, m, (0.0, yc), (5.4, yc), step, 5.4, 7.6, rr, "run", lod, 0.15)
    for sy in (-1, 1):
        log(a, f"end post {sy}", m["ch"], 6.6, yc + sy * 0.9, 9.4, 0.5, (-0.7, -sy * 0.55), sides=6, pts=4)
    if lod == 0:
        stake(a, "end beam", m["ch"], (6.0, yc - 0.9, 7.2), (6.0, yc + 0.9, 7.2), 0.2, sides=5)
        blk(a, "end band", m["ir"], 5.75, 6.55, yc - 0.65, yc + 0.65, 6.6, 6.95)
        skull(a, "end", (6.0, yc - 1.3, 7.9), 0.8, m["bo"], m["bd"])
        for k in range(3):
            stake(a, f"end brace {k}", m["ch"], (7.4 + 0.4 * k, yc + (k - 1) * 1.6, 0.0), (6.7, yc + (k - 1) * 0.7, 4.6 - 0.6 * (k % 2)), 0.23, sides=5)
        for i in range(7):
            x = 1.0 + i * 1.1 + rr.uniform(-0.15, 0.15)
            stake(a, f"apron stake {i}", m["ch"], (x, yc - 2.5, 0.0), (x + rr.uniform(-0.2, 0.2), yc - 3.5, 2.5 + rr.uniform(0, 0.8)), 0.2)
        for i in range(4):
            stake(a, f"rear brace {i}", m["ch"], (1.4 + i * 1.3, yc + 3.4, 0.0), (1.6 + i * 1.3, yc + 0.6, 4.4 - (i % 2) * 0.9), 0.24, sides=5)
        ember_pot(a, m, 4.6, yc - 1.6, 0.0, 0.9)
        rubble(a, rr, 5, 6.5, yc - 1.4, 2.6, m["br"], (0.35, 0.85), seed=seed * 3)


# --------------------------------------------------------------------------- spike row
def fort_spike_row(a, lod, seed=5601):
    """4.48 m snap segment: sill timber with big outward-leaning stakes and two iron caltrops in front."""
    m = _M()
    rr = random.Random(seed)
    stake(a, "sill", m["ch"], (0.0, 2.6, 0.22), (MOD, 2.6, 0.22), 0.2, sides=4)
    n = (9, 5, 3)[lod]
    for i in range(n):
        x = 0.28 + (i + 0.5) * (MOD - 0.56) / n
        h = 2.6 + rr.uniform(0.0, 1.2)
        tilt = rr.uniform(0.6, 1.0)
        stake(a, f"stake {i}", m["ch"] if i % 3 else m["bd"], (x, 2.65, 0.0), (x + rr.uniform(-0.15, 0.15), 2.65 - tilt, h), 0.15, sides=4)
    if lod < 2:
        for hx in ((1.15, 0.9), (3.4, 1.0)):
            for dx_, dy_, dz_ in ((1, 0.15, 0.7), (-1, -0.15, 0.7), (0.15, 1, 0.7), (-0.15, -1, 0.7), (0.5, -0.8, 1.0), (-0.5, 0.8, 0.0)):
                if dz_ == 0.0 and lod == 0:
                    continue
                stake(a, f"caltrop {hx[0]}", m["ir"], (hx[0], hx[1], 0.55), (hx[0] + dx_ * 0.85, hx[1] + dy_ * 0.85, 0.55 + dz_ * 0.85), 0.07, sides=4)
    if lod == 0:
        blk(a, "sill iron", m["ir"], 0.05, MOD - 0.05, 2.45, 2.75, 0.45, 0.6)


# --------------------------------------------------------------------------- builders
FORTRESS = {}


def _fort_build(cid, title, make, cells, desc, pivot, notes, cols, max_tris=3000, props=None, embed=None):
    def build():
        b = Build(cid, title, max_tris=max_tris, xy_tol=100.0,
                  props={"eldoria_world": "ashlands", "eldoria_ground_embed": 0.2, "eldoria_fortress": "Blackfang war fortress",
                         "eldoria_origin_note": "ROOT = grid-cell minimum corner of the footprint (not bbox centre); eldoria_xy_tol waives the centre rule for this modular piece",
                         **(props or {})})
        lod_loop(b, make, (1, 2), cells=cells, role="structure", note=desc, embed=embed)
        cols(b)
        return b, {"description": desc, "max_triangles": max_tris, "generator": f"{GENERATOR} (fort builders, {cid})",
                   "pivot": pivot, "notes": notes}
    FORTRESS[cid] = build
    return build


def _cols_wall(b, breach=None, stair=False):
    yc, L = FW_YC, FW_L
    if not breach:
        b.col_box("wall body", (L, 5.2, 7.9), (L / 2, yc, 3.95), "mesh")
        b.col_box("wall walk", (L, 5.0, 0.5), (L / 2, yc - 0.25, 8.15), "mesh")
        b.col_box("front parapet", (L, 0.7, 1.2), (L / 2, yc - 2.4, 9.0), "mesh")
    else:
        dx = L / 6
        for i in range(6):
            h = breach.get(i)
            hh = 7.9 if h is None else max(0.8, min(h, 7.9) - 0.3)
            b.col_box(f"wall section {i}", (dx, 5.0, hh), ((i + 0.5) * dx, yc, hh / 2), "mesh")
            if h is None:
                b.col_box(f"walk {i}", (dx, 5.0, 0.5), ((i + 0.5) * dx, yc - 0.25, 8.15), "mesh")
    if stair:
        pts = []
        for x, z in ((0.9, 0.0), (FW_L, 0.0), (FW_L, FW_WALK), (0.9 + 0.6, 0.45)):
            for y in (yc + 3.1 - 1.0, yc + 3.1 + 1.0):
                pts.append((x, y, z))
        b.col_hull("stair ramp", pts, "mesh")


def _cols_tower(b):
    cx = cy = TW_C
    pts = []
    for z, r in ((0.0, 4.2), (4.6, 3.4), (10.4, 2.8), (14.2, 3.5)):
        pts += [(cx + r * math.cos(2 * math.pi * i / 8 + 0.4), cy + r * math.sin(2 * math.pi * i / 8 + 0.4), z) for i in range(8)]
    b.col_hull("tower", pts, "mesh")
    yc = FW_YC
    b.col_box("stub east", (2.0, 5.2, 7.9), (7.98, yc, 3.95), "mesh")
    b.col_box("stub north", (5.2, 2.0, 7.9), (yc, 7.98, 3.95), "mesh")


def _cols_gate(b, broken=False):
    yc = FW_YC
    b.col_box("tower west", (GH_X1L, 6.8, 9.6), (GH_X1L / 2, yc, 4.8), "mesh")
    b.col_box("tower east", (FW_L - GH_X0R, 6.8, 8.6 if broken else 11.8), ((GH_X0R + FW_L) / 2, yc, 4.3 if broken else 5.9), "mesh")
    b.col_box("lintel", (GH_X0R - GH_X1L, 6.0, 4.8), ((GH_X1L + GH_X0R) / 2, yc, 7.4), "mesh")
    b.col_box("tower west crown", (GH_X1L, 6.4, 3.2), (GH_X1L / 2, yc, 11.0), "mesh")
    if not broken:
        b.col_box("tower east crown", (FW_L - GH_X0R, 6.4, 2.4), ((GH_X0R + FW_L) / 2, yc, 10.9), "mesh")
    xc = (GH_X1L + GH_X0R) / 2
    b.col_box("passage threshold", (GH_X0R - GH_X1L, 6.0, 0.3), (xc, yc, 0.15), "mesh")
    if not broken:
        b.col_box("portcullis", (GH_X0R - GH_X1L, 0.5, 5.6), (xc, yc - 1.7, 2.9), "mesh")      # closed gate blocks the passage
    else:
        b.col_box("debris heap", (3.6, 2.4, 1.4), (10.9, yc - 4.2, 0.7), "mesh")
        b.col_box("dropped bars", (1.4, 0.5, 1.6), (GH_X1L + 0.9, yc - 1.7, 0.9), "mesh")


def _cols_pal(b, end=False):
    yc = FW_YC
    if end:
        b.col_box("palisade run", (5.6, 1.6, 4.0), (2.7, yc, 2.0), "mesh")
        b.col_box("end posts", (1.8, 2.8, 5.0), (6.4, yc, 2.5), "mesh")
    else:
        b.col_box("arm west", (3.6, 1.6, 4.0), (1.8, yc, 2.0), "mesh")
        b.col_box("arm north", (1.6, 3.7, 4.0), (yc, yc + 2.35, 2.0), "mesh")
        b.col_box("corner post", (1.4, 1.4, 8.0), (yc, yc, 4.0), "mesh")


build_fort_wall = _fort_build(
    "env-ashlands-fortress-wall", "Ashlands Fortress Wall",
    lambda a, lod: fort_wall(a, lod, 5101), (3, 2, 3),
    "Blackfang fortress curtain wall, straight segment: battered basalt-block body in six sections with fang buttresses, machicolation corbels, a walkable wall walk with a spiked "
    "parapet and merlons, arrow slits, iron belt, glowing fissures, banner and skull; LOD0/1/2 provided.",
    "grid-cell minimum corner; length 13.44 m (48 studs) along +X, 2 cells deep (y 0..8.96), outer face -Y, wall centre line y = 4.48 m, wall walk at 8.4 m",
    "Snaps end to end every 13.44 m (48 studs) along +X at the same centre line; mate with fortress-corner-tower stub (x = 8.96 from its origin), gatehouse ends and the wall variants. "
    "Wall walk deck is flush with the stair, breach and tower stubs (8.4 m).",
    _cols_wall)
build_fort_wall_broken = _fort_build(
    "env-ashlands-fortress-wall-broken", "Ashlands Fortress Wall Broken",
    lambda a, lod: fort_wall(a, lod, 5102, breach={2: 4.6, 3: 2.2}), (3, 2, 3),
    "Blackfang fortress curtain wall with a breach: sections 2 and 3 are collapsed to jagged stumps with splintered timbers and a rubble heap; the end sections stay intact so it chains with the straight wall.",
    "same grid footprint and pivot as env-ashlands-fortress-wall",
    "Drop-in replacement for the straight segment: identical ends. The breach can be walked through (stump collision tops at 4.3 m and 1.9 m).",
    lambda b: _cols_wall(b, breach={2: 4.6, 3: 2.2}))
build_fort_wall_stair = _fort_build(
    "env-ashlands-fortress-wall-stair", "Ashlands Fortress Wall Stair",
    lambda a, lod: fort_wall(a, lod, 5103, stair=True), (3, 2, 3),
    "Blackfang fortress wall segment with a steep stone stair ramp up the rear face to the wall walk, charred stake rail and a skull.",
    "same grid footprint and pivot as env-ashlands-fortress-wall; the stair climbs along +X on the rear side (y 6.7..9.1) from the ground at x = 0.9 m to the walk at x = 13.44 m",
    "Stair top lands on the wall walk at the segment end (8.4 m), so the next straight segment continues the walk. Stair block reaches y = 9.2 m, slightly outside the 2-cell depth.",
    lambda b: _cols_wall(b, stair=True))
build_fort_tower = _fort_build(
    "env-ashlands-fortress-corner-tower", "Ashlands Fortress Corner Tower",
    lambda a, lod: fort_tower(a, lod), (2, 2, 4),
    "Blackfang fortress corner tower: battered octagonal basalt shaft with a flared fighting platform on bracket corbels, iron bands, horned spiked crown with brazier, arrow slits, "
    "ember-lit windows, skull, banner and base fangs; two wall stubs (east and north) make it a corner piece. About 17 m (60 studs) tall.",
    "grid-cell minimum corner; 2 x 2 cells (8.96 m); tower axis at (4.48, 4.48) = the wall centre line of both attached walls",
    "Wall segments attach at x = 8.96 (east, wall origin y = 0) and, rotated by 90 degrees about the tower axis, at y = 8.96 (north). Tower is about 17.2 m high with the horns.",
    _cols_tower)
build_fort_gate = _fort_build(
    "env-ashlands-fortress-gatehouse", "Ashlands Fortress Gatehouse",
    lambda a, lod: fort_gate(a, lod, False), (3, 2, 4),
    "Blackfang fortress gatehouse, closed: two battered flared gate towers with spiked crowns, a chamfered lintel over a 4 m (14 stud) passage, a closed iron portcullis, great skull with horns, "
    "banners, skull pikes and ember pots; wall walk over the gate at 9.8 m.",
    "grid-cell minimum corner; 3 x 2 cells (13.44 x 8.96 m), passage centre x = 6.72, centre line y = 4.48",
    "Chains with the straight wall at x = 0 and x = 13.44 (same centre line). Collision: passage threshold plus a solid portcullis box (closed gate blocks the passage; drop this part or script it to open the gate in the map).",
    _cols_gate)
build_fort_gate_broken = _fort_build(
    "env-ashlands-fortress-gatehouse-broken", "Ashlands Fortress Gatehouse Broken",
    lambda a, lod: fort_gate(a, lod, True), (3, 2, 4),
    "Blackfang fortress gatehouse, ruined: east tower shattered to a jagged stump, portcullis half dropped and bent with missing bars, one horn broken, debris in the passage mouth.",
    "same grid footprint and pivot as env-ashlands-fortress-gatehouse",
    "Drop-in ruin variant. The passage stays walkable (threshold floor only; a debris heap and a few dropped bars have collision at the passage sides).",
    lambda b: _cols_gate(b, True))
build_fort_pal_corner = _fort_build(
    "env-ashlands-fortress-palisade-corner", "Ashlands Fortress Palisade Corner",
    lambda a, lod: fort_palisade_corner(a, lod), (2, 2, 3),
    "Charred-log palisade corner for the fortress outworks and the war-gate wings: two staggered rows turning 90 degrees around a heavy horned corner post with skull, braces, stake apron and ember pot.",
    "grid-cell minimum corner; 2 x 2 cells; corner post at (4.48, 4.48); arms run to x = 0 (west, centre line y = 4.48) and to y = 8.96 (north, centre line x = 4.48)",
    "West arm joins a palisade run at x = 0 on centre line y = 4.48 (same row offsets as the war-gate wings).",
    _cols_pal)
build_fort_pal_end = _fort_build(
    "env-ashlands-fortress-palisade-end", "Ashlands Fortress Palisade End",
    lambda a, lod: fort_palisade_end(a, lod), (2, 2, 3),
    "Charred-log palisade end piece: staggered rows close with a leaning pair of heavy end posts, crossbeam, iron band and skull, with braces, stake apron and ember pot.",
    "grid-cell minimum corner; 2 x 2 cells; rows start at x = 0 on centre line y = 4.48 and end at x = 6.9",
    "Joins a palisade run at x = 0 (same centre line as the war-gate wings).",
    lambda b: _cols_pal(b, True))
build_fort_spikes = _fort_build(
    "env-ashlands-fortress-spike-row", "Ashlands Fortress Spike Row",
    lambda a, lod: fort_spike_row(a, lod), (1, 1, 1),
    "Defensive spike row for the approach to the fortress: a charred sill with nine big outward-leaning stakes and two iron caltrops, 16-stud snap segment.",
    "grid-cell minimum corner; 1 x 1 cell (4.48 m along +X); stakes lean toward -Y (the enemy side)",
    "Snaps end to end every 4.48 m (16 studs) along +X; stakes are inside the segment so neighbours do not overlap.",
    lambda b: b.col_box("stake line", (MOD, 1.2, 2.2), (MOD / 2, 2.2, 1.1), "mesh"), max_tris=1500)


BUILDERS = {
    "env-ashlands-war-gate": build_war_gate,
    "env-ashlands-obsidian-spire": build_obsidian_spire,
    "env-ashlands-dead-tree-a": make_tree("a"),
    "env-ashlands-dead-tree-b": make_tree("b"),
    "env-ashlands-basalt-columns": make_columns(),
    "env-ashlands-obsidian-shards": make_shards(),
    "env-ashlands-ash-boulder": make_ash_boulder(),
    "env-ashlands-lava-crust-rock": make_lava_rock(),
    "env-ashlands-bone-spike-fence": build_fence,
    "env-ashlands-war-drum": make_war_drum(),
    "env-ashlands-banner-post": make_banner_post(),
    "env-ashlands-hide-tent": make_hide_tent(),
    "env-ashlands-lava-bank": make_lava_bank(),
    "env-ashlands-volcano-rim": make_volcano_rim(),
    "env-ashlands-volcano-cone": build_volcano_cone,
    "env-ashlands-pyre": make_pyre(),
    **FORTRESS,
}


# --------------------------------------------------------------------------- driver
PROVENANCE = ("procedural (generated from code in tools/gen/ashlands_kit.py on tools/gen/common.py and tools/gen/gv_lib.py; "
              "no third-party meshes, textures or generative services; nothing derived from .local/concept boards or the Eldoria Design Pack)")


def _guard(cid, replace):
    if not cid.startswith(ID_PREFIX) or cid not in BUILDERS:
        raise SystemExit(f"refusing foreign or unknown id {cid!r}: this generator only writes its own {ID_PREFIX}* ids")
    blend = REPO / "assets/source" / f"{cid}.blend"
    spec = REPO / "assets/specs" / f"{cid}.json"
    if spec.exists() and not blend.exists():
        raise SystemExit(f"refusing {cid}: a spec exists without a .blend (not created by this run); resolve manually")
    if blend.exists():
        if not replace:
            raise SystemExit(f"refusing to overwrite {blend} (use --replace for a deliberate rebuild of this id)")
        owner = ""
        if spec.exists():
            try:
                owner = str(json.loads(spec.read_text(encoding="utf-8")).get("generator", ""))
            except ValueError:
                owner = ""
        if not owner.startswith(GENERATOR):
            raise SystemExit(f"refusing --replace: {cid} exists but its spec was not written by {GENERATOR}")


def make_landmark_lods(b, ratios=(0.4, 0.15)):
    """LOD1/LOD2 for a multi-module landmark: one decimated copy PER MODULE (each stays under 64 studs; owner rule:
    no merged far proxy above 64 studs). Automatic collapse decimation of the flat-colour module meshes; the trim
    sheet is applied to them afterwards like to LOD0. Blockout quality, see docs/ASHLANDS-KIT.md."""
    for level, ratio in enumerate(ratios, start=1):
        la = b.lod_asset(level)
        for m in b.modules:
            o = m["obj"]
            tmp = bpy.data.objects.new("tmp decimate", o.data.copy())
            b.a.collection.objects.link(tmp)
            mod = tmp.modifiers.new("dec", "DECIMATE")
            mod.ratio = ratio
            mod.use_collapse_triangulate = True
            bpy.context.view_layer.update()
            dg = bpy.context.evaluated_depsgraph_get()
            me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg), depsgraph=dg)
            bpy.data.objects.remove(tmp)
            me.name = f"{b.a.name} | LOD{level} {m['name']}"
            bm = bmesh.new()
            bm.from_mesh(me)
            bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
            bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
            loose = [e for e in bm.edges if not e.link_faces]
            if loose:
                bmesh.ops.delete(bm, geom=loose, context="EDGES")
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_edges], context="VERTS")
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            bm.faces.ensure_lookup_table()
            bm.faces.index_update()
            bad = []                      # collapsed thin parts (stakes, rails) become inside-out or open islands: drop them
            for isl in C._islands(bm):
                closed = all(len(e.link_faces) == 2 for f in isl for e in f.edges)
                vol = 0.0
                for f in isl:
                    vs = [v.co for v in f.verts]
                    for i in range(1, len(vs) - 1):
                        vol += vs[0].dot(vs[i].cross(vs[i + 1])) / 6.0
                if not closed or vol <= 1e-4:
                    bad += isl
            if bad:
                bmesh.ops.delete(bm, geom=bad, context="FACES")
                bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
            bm.to_mesh(me)
            bm.free()
            me.shade_flat()
            lo = bpy.data.objects.new(me.name, me)
            la.collection.objects.link(lo)
            lo.parent = b.a.root
            lo.matrix_parent_inverse = Matrix.Identity(4)
            lo.location = o.location
            lo.hide_render = True
            lo["eldoria_lod"] = level
            lo["eldoria_module"] = m["name"]
            la.objects.append(lo)


NOT_UPLOADED_NEW = ("env-ashlands-volcano-cone", "env-ashlands-pyre") + tuple(FORTRESS)

# Fortress pieces use the uploaded Blacktusk trim sheet (assets/studio/trim-sheet-ids.json), not the Ashlands sheet (no ids yet).
FORT_ALIAS = {"basalt": "basalt rough", "basalt dark": "basalt ash", "basalt blocks": "basalt blocks", "char wood": "log bark",
              "iron": "iron dull", "bone": "bone", "red cloth": "red cloth", "ember orange": "ember", "lava crust": "lava crust",
              "obsidian": "basalt ash", "ash grey": "ash light", "ash light": "ash light"}
FORT_SHEET = {}


def _fort_trim(b):
    import surprises_trim as ST                        # lazy: only the fortress pieces need the realm sheets (read-only reuse)
    sheet = ST.Sheet("orc", False)
    sheet.alias = dict(FORT_ALIAS)
    FORT_SHEET["sheet"] = sheet
    return ST.apply_trim_sheet(b, sheet)


class _SpecJson:
    """Stand-in for the `json` module inside gv_lib while it writes the spec: patches the Greenvale-specific text
    (provenance, textures, units note) in the dict BEFORE it is serialised, so the spec file is written once, correct."""

    def __init__(self, trim_report):
        self.trim_report = trim_report
        self.loads = json.loads

    def dumps(self, obj, **kw):
        if isinstance(obj, dict) and "maxTriangles" in obj and "provenance" in obj:
            obj = dict(obj)
            obj["world"] = "ashlands"
            obj["provenance"] = PROVENANCE
            obj["reuseDecision"] = ("built on tools/gen/common.py, tools/gen/gv_lib.py and tools/gen/gv_trim.py (read-only reuse); "
                                    "no external asset, texture or dependency added; trim sheet generated by tools/gen/ashlands_trim.py")
            obj["units"] = ("studs (1 Blender unit = 1 stud = 0.28 m; GLB numbers are studs). Studio default GLB import reads 1 file unit as "
                            "1 stud: 1 unit = 1 stud confirmed once for default GLB import, see docs/GREENVALE-STUDIO-IMPORT-TEST.md (one test, one asset family); not yet repeated for Ashlands.")
            obj["approval"] = "candidate - blockout quality; upload state in the catalog, Studio import checks (docs/ASHLANDS-STUDIO-IMPORT-TEST.md) not recorded"
            if obj.get("id") in NOT_UPLOADED_NEW:
                obj["approval"] = "candidate - blockout quality; not uploaded, not imported, not checked in Roblox Studio"
            obj["glowStatus"] = ("open: ember look is baked as colour in the trim sheet (cells 'lava crust' and 'ember orange'); "
                                 "emissive (SurfaceAppearance EmissiveMask / Neon) is a later step; Roblox docs researched 2026-12-21, findings in docs/ASHLANDS-KIT.md; build after the Studio import test")
            obj["textures"] = {
                "convention": "docs/TRIM-SHEET-CONVENTION.md",
                "sheet": "ashlands-trim (1024x1024, 4x4 cells of 256 px, 240 px periodic core + 8 px wrapped gutter; 12 cells used)",
                "files": [f"assets/textures/ashlands/{SHEET}-{k}.png" for k in ("albedo", "normal", "roughness")],
                "cells": AT.CELLS,
                "uvPeriodStuds": AT.T.PERIOD_STUDS, "texelsPerStud": round(AT.CORE / AT.T.PERIOD_STUDS, 1),
                "vertexColour": "Col: ambient occlusion x grime/edge wear (point domain, linear)",
                "dustSwitchedFaces": {k: v.get("dust_switched", 0) for k, v in self.trim_report.items()},
                "provenance": "procedural: generated by tools/gen/ashlands_trim.py (reusing tools/gen/gv_trim.py helpers) from fixed seeds "
                              "(numpy FFT noise, Voronoi, analytic patterns); no photo, scan, external image, generative service, "
                              "concept board or Eldoria Design Pack content was read or derived",
                "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
                "studioStatus": ("upload state: see assets/catalog/roblox-landscape-asset-ids.md (LOD0 of twelve Ashlands ids uploaded, moderation Approved; lava-bank and volcano-rim not uploaded); no Studio import measurements are recorded in this repository; SurfaceAppearance result and vertex-colour use in Studio unverified here; flat-colour materials import as default grey, so the sheet is required"),
            }
            if isinstance(obj, dict) and obj.get("id") in NOT_UPLOADED_NEW:
                obj["textures"]["studioStatus"] = "not uploaded; SurfaceAppearance, seams and collision unverified in Studio"
            if obj.get("id") in FORTRESS:
                sh = FORT_SHEET["sheet"]
                obj["textures"].update({
                    "sheet": "blacktusk-trim (uploaded realm sheet, ids in assets/studio/trim-sheet-ids.json 'Blacktusk | trim sheet'; 1024x1024, 4x4 cells, 16-stud period)",
                    "files": list(sh.files.values()),
                    "cells": sh.labels,
                    "cellMap": {k: {"cell": v[1], "how": v[2]} for k, v in sorted(sh.cache.items())},
                    "uvPeriodStuds": sh.period_studs,
                    "provenance": "procedural: tools/gen/realm_trim.py (reuses tools/gen/ashlands_trim.py cells and gv_trim helpers); no external image or generative service",
                    "studioStatus": "sheet uploaded (ids in assets/studio/trim-sheet-ids.json); this model is not uploaded, not imported into Studio",
                })
                obj["approval"] = "candidate - blockout quality; not uploaded, not imported, not checked in Roblox Studio"
        return json.dumps(obj, **kw)


SHEET = AT.SHEET_NAME


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = None
    if "--only" in argv:
        only = [s for s in argv[argv.index("--only") + 1].split(",") if s]
        if not only:
            raise SystemExit("--only needs at least one id")
        for cid in only:
            if cid not in BUILDERS:
                raise SystemExit(f"refusing foreign or unknown id {cid!r}: this generator only writes its own {ID_PREFIX}* ids")
    replace = "--replace" in argv
    previews = "--no-previews" not in argv
    ids = only or list(BUILDERS)
    for cid in ids:
        _guard(cid, replace)
    for cid in ids:
        b, extra = BUILDERS[cid]()
        if len(b.modules) > 1 and not b.lods:
            make_landmark_lods(b)
        # every Ashlands asset uses a sheet (flat colours import as grey); the fortress pieces use the uploaded Blacktusk sheet
        trim_report = _fort_trim(b) if cid in FORTRESS else AT.apply_trim_sheet(b)
        real_json = gv_lib.json
        gv_lib.json = _SpecJson(trim_report)
        try:
            gv_lib.finalize(b, extra, previews=previews, replace=replace, trim=False)
        finally:
            gv_lib.json = real_json


if __name__ == "__main__":
    main()
