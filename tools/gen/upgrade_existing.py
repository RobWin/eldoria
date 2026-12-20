"""Rebuild the owned v1 assets from code and assemble the 46-asset v2 library.

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/upgrade_existing.py -- assets/source \
    [--previews assets/previews/environment-library-v2] [--fbx <dir>]

Writes assets/source/eldoria-environment-library-v2.blend (refuses to
overwrite). Owned IDs (rebuilt here, same names and ROOT naming): ENV-005, 007,
008, 009, 010, 013, 014, 016, 017, 018, 019, 020, 024, 029, GEAR-001..008,
ITEM-001..003. All other v1 assets are appended unchanged in shape from
assets/source/eldoria-environment-library.blend; only their modifiers and
object transforms are baked into the meshes (world-space geometry identical),
ngons are triangulated, emissive materials get the _Neon suffix, and QA
annotations are added as ROOT properties (see NORMALISED_NOTE).

Sizes follow docs/WORLD-DESIGN.md: castle pieces snap to the 4.48 m module;
buildings and gear are sized against a 5.2-stud (1.46 m) R15 character.
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

BLEND_NAME = "eldoria-environment-library-v2.blend"
V1_SOURCE = Path(__file__).resolve().parents[2] / "assets" / "source" / "eldoria-environment-library.blend"
NORMALISED_NOTE = ("v1 asset copied by tools/gen/upgrade_existing.py: modifiers and transforms baked, ngons "
                   "triangulated, emissive materials suffixed _Neon; shape unchanged")

# (catalog id, kind, name) in v1 catalogue order.
CATALOG = [
    ("ENV-001", "ENV", "Greenvale meadow tile"), ("ENV-002", "ENV", "Ironpeak snow and scree tile"),
    ("ENV-003", "ENV", "Shadowmarsh bog tile"), ("ENV-004", "ENV", "Ashlands basalt tile"),
    ("ENV-005", "ENV", "Greenvale broadleaf oak"), ("ENV-006", "ENV", "River stone bridge"),
    ("ENV-007", "ENV", "Fortified oak gatehouse"), ("ENV-008", "ENV", "Round watchtower"),
    ("ENV-009", "ENV", "Castle curtain wall"), ("ENV-010", "ENV", "Greenvale timber cottage"),
    ("ENV-011", "ENV", "Overgrown ruin arch"), ("ENV-012", "ENV", "Ancient rune shrine"),
    ("ENV-013", "ENV", "Ironpeak mine entrance"), ("ENV-014", "ENV", "Treasure chest"),
    ("ENV-015", "ENV", "Ore and crystal vein"), ("ENV-016", "ENV", "Moonbloom healing herb"),
    ("ENV-017", "ENV", "Village stone well"), ("ENV-018", "ENV", "Castle wall corner"),
    ("ENV-019", "ENV", "Castle wall end cap"), ("ENV-020", "ENV", "Castle stair flight"),
    ("ENV-021", "ENV", "Forest path bend"), ("ENV-022", "ENV", "Greenvale cliff ledge"),
    ("ENV-023", "ENV", "Village split rail fence"), ("ENV-024", "ENV", "Greenvale red barn"),
    ("ENV-025", "ENV", "Harvestable wheat patch"), ("ENV-026", "ENV", "Barrels and trade crate"),
    ("ENV-027", "ENV", "Handcart transport prop"), ("ENV-028", "ENV", "Crafting workbench"),
    ("ENV-029", "ENV", "Dwarven blacksmith anvil"), ("ENV-030", "ENV", "Village lantern post"),
    ("ENV-031", "ENV", "Campfire cooking station"), ("ENV-032", "ENV", "Alchemy cauldron"),
    ("ENV-033", "ENV", "Harvested oak stump"), ("ENV-034", "ENV", "Forgotten knight statue"),
    ("ENV-035", "ENV", "Abandoned broken wagon"),
    ("GEAR-001", "WEAPON", "Human longsword"), ("GEAR-002", "WEAPON", "Elven yew recurve bow"),
    ("GEAR-003", "WEAPON", "Dwarven rune warhammer"), ("GEAR-004", "WEAPON", "Orc iron cleaver"),
    ("GEAR-005", "WEAPON", "Human heraldic round shield"), ("GEAR-006", "WEAPON", "Human hunting crossbow"),
    ("GEAR-007", "WEAPON", "Arcane amethyst staff"), ("GEAR-008", "WEAPON", "Paired elven daggers"),
    ("ITEM-001", "ITEM", "Minor healing potion"), ("ITEM-002", "ITEM", "Silver moonstone amulet"),
    ("ITEM-003", "ITEM", "Wilderness ration bundle"),
]

M = C.MODULE
WALL_T = 4 * C.STUD      # 1.12 m curtain wall thickness
WALL_H = M               # 4.48 m walkway height


def G(k):
    return C.pmat("greenvale", k)


def S(k):
    return C.pmat("silverwood", k)


def I(k):  # noqa: E743
    return C.pmat("ironpeak", k)


def A(k):
    return C.pmat("ashlands", k)


def N(k):
    return C.pmat("neutral", k)


# ------------------------------------------------------------------ small helpers
def sit(obj, z=0.0):
    """Translate obj's mesh so its lowest vertex is at z."""
    lo = min(v.co.z for v in obj.data.vertices)
    obj.data.transform(Matrix.Translation((0, 0, z - lo)))
    return obj


def top_z(obj):
    return max(v.co.z for v in obj.data.vertices)


def arch_outline(W, H, w, h, seg=8):
    """Block W x H (base at z=0) with a round-topped opening w wide, h tall."""
    spring = h - w / 2
    pts = [(-W / 2, 0), (-W / 2, H), (W / 2, H), (W / 2, 0), (w / 2, 0), (w / 2, spring)]
    for i in range(1, seg):
        t = math.pi * i / seg
        pts.append((w / 2 * math.cos(t), spring + w / 2 * math.sin(t)))
    return pts + [(-w / 2, spring), (-w / 2, 0)]


def star(n, r_out, r_in, start=90.0):
    pts = []
    for i in range(2 * n):
        r = r_out if i % 2 == 0 else r_in
        t = math.radians(start + 180.0 * i / n)
        pts.append((r * math.cos(t), r * math.sin(t)))
    return pts


def ellipse(rx, rz, n, cz=0.0, a0=0.0, a1=360.0, closed=True):
    count = n if closed else n + 1
    return [(rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)), cz + rz * math.sin(math.radians(a0 + (a1 - a0) * i / n)))
            for i in range(count)]


def ridged(r_lo, r_hi, z0, z1, ridges):
    """Lathe profile of a wrapped grip: alternating radii between z0 and z1."""
    prof = [(0, z0), (r_lo, z0)]
    for i in range(ridges):
        za = z0 + (z1 - z0) * (i + 0.25) / ridges
        zb = z0 + (z1 - z0) * (i + 0.75) / ridges
        prof += [(r_hi, za), (r_hi, zb)]
    return prof + [(r_lo, z1), (0, z1)]


def sector_block(a, name, r_in, r_out, a0, a1, z0, z1, mat, bevel=0.03):
    bm = bmesh.new()
    vs = []
    for z in (z0, z1):
        for r, ang in ((r_in, a0), (r_out, a0), (r_out, a1), (r_in, a1)):
            t = math.radians(ang)
            vs.append(bm.verts.new((r * math.cos(t), r * math.sin(t), z)))
    b, t = vs[:4], vs[4:]
    bm.faces.new(list(reversed(b)))
    bm.faces.new(t)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((b[i], b[j], t[j], t[i]))
    return C.emit(a, name, bm, mat, bevel=bevel)


def rune(a, name, mat, centre, size, axis="Y", sign=-1, depth=0.012):
    """Angular dwarf-style rune glyph (3 bars) on a face; centre = surface point."""
    cx, cy, cz = centre
    h, w = size, size * 0.55
    bars = [((0, -h / 2), (0, h / 2)), ((0, h / 2), (w / 2, h / 4)), ((0, 0), (w / 2, -h / 4)),
            ((0, 0), (-w / 2, h / 4))]
    out = []
    for i, ((u0, v0), (u1, v1)) in enumerate(bars):
        if axis == "Y":
            p0, p1 = (cx + u0, cy + sign * depth / 2, cz + v0), (cx + u1, cy + sign * depth / 2, cz + v1)
        else:
            p0, p1 = (cx + sign * depth / 2, cy + u0, cz + v0), (cx + sign * depth / 2, cy + u1, cz + v1)
        roll = 0.0
        out.append(C.beam(a, f"{name} {i}", p0, p1, size * 0.14, depth * 2, mat, roll=roll, bevel=0.0))
    return out


def lion_crest(a, name, mat, loc, scale=1.0, depth=0.03, facing=-1, eye_mat=None):
    """Stylised heraldic lion head (faces -Y): ragged mane, tapered face, round
    ears, brow, dark eyes, triangular nose and muzzle pads."""
    x, y, z = loc
    s = scale
    rng = a.rng
    mane = []
    for i in range(22):
        t = math.radians(90 + 360.0 * i / 22)
        r = (0.34 if i % 2 == 0 else 0.25) * (1.0 + 0.06 * rng.uniform(-1, 1))
        mane.append((r * math.cos(t) * s, (r * math.sin(t) - 0.02) * s))
    C.slab(a, f"{name} mane", mane, depth, mat, loc=(x, y, z))
    f1 = y + facing * depth * 0.9
    face = [(-0.15, 0.13), (0.15, 0.13), (0.17, 0.02), (0.11, -0.12), (0.0, -0.18), (-0.11, -0.12), (-0.17, 0.02)]
    C.slab(a, f"{name} face", [(u * s, v * s) for u, v in face], depth, mat, loc=(x, f1, z), bevel=0.006 * s / 0.62)
    f2 = f1 + facing * depth * 0.8
    for sx in (-1, 1):
        C.cylinder(a, f"{name} ear {sx}", 0.055 * s, depth, mat, loc=(x + sx * 0.14 * s, f1, z + 0.15 * s), rot=(90, 0, 0),
                   sides=7, bevel=0.0)
        C.box(a, f"{name} eye {sx}", (0.065 * s, depth * 0.6, 0.028 * s), eye_mat or mat,
              loc=(x + sx * 0.065 * s, f2, z + 0.035 * s), rot=(0, sx * 14, 0), bevel=0.0)
        C.cylinder(a, f"{name} muzzle {sx}", 0.045 * s, depth, mat, loc=(x + sx * 0.04 * s, f2, z - 0.1 * s),
                   rot=(90, 0, 0), sides=7, bevel=0.0)
    C.box(a, f"{name} brow", (0.24 * s, depth * 0.8, 0.035 * s), mat, loc=(x, f2, z + 0.08 * s), bevel=0.0)
    C.slab(a, f"{name} nose", [(-0.045 * s, 0.0), (0.045 * s, 0.0), (0.0, -0.06 * s)], depth * 1.2, mat,
           loc=(x, f2 + facing * depth * 0.4, z - 0.015 * s), bevel=0.0)


# ------------------------------------------------------------------ ENV builders
def build_oak(lib, loc):
    a = C.begin_asset(lib, "ENV-005", "Greenvale broadleaf oak", location=loc, max_tris=1500,
                      props={"asset_id": "eldoria.env.greenvale_broadleaf_oak"})
    bark, leaf, light, shade = G("oak_dark"), G("leaf"), G("leaf_light"), G("leaf_shade")
    C.lathe(a, "trunk", [(0.8, 0), (0.58, 0.2), (0.47, 0.6), (0.43, 1.5), (0.4, 2.3), (0.33, 3.2), (0, 3.6)],
            bark, sides=9)
    for i, (x, y, _) in enumerate(C.around(5, 1.0, 25)):
        C.tube(a, f"root {i}", [(x * 0.2, y * 0.2, 0.55), (x * 0.62, y * 0.62, 0.2), (x * 0.98, y * 0.98, 0.07)],
               [0.24, 0.15, 0.07], bark, sides=5)
    clumps = [((0.1, 0.1, 5.35), 2.35, 4, leaf), ((1.75, 0.5, 4.3), 1.65, 3, light),
              ((-1.65, 0.8, 4.4), 1.6, 3, leaf), ((-0.15, -1.65, 4.2), 1.55, 3, light),
              ((0.35, 1.7, 4.55), 1.45, 1, leaf)]
    for i, ((x, y, z), r, lobes, mat) in enumerate(clumps):
        if i:
            C.tube(a, f"branch {i}", [(x * 0.06, y * 0.06, 2.3 + 0.2 * i), (x * 0.4, y * 0.4, z - 1.0),
                                     (x * 0.7, y * 0.7, z - 0.45)], [0.22, 0.14, 0.08], bark, sides=6)
        C.foliage(a, f"canopy {i}", r, mat, loc=(x, y, z), lobes=lobes, shade_mat=shade, squash=0.72, jag=0.2)
    return C.finish_asset(a, join="material", recenter=True)


def build_gatehouse(lib, loc):
    a = C.begin_asset(lib, "ENV-007", "Fortified oak gatehouse", location=loc, max_tris=3000)
    st, dk, oak, iron, blue, brass = G("stone"), G("stone_dark"), G("oak"), G("iron"), G("steel_blue"), G("brass")
    W, D, H, w, h = 2 * M, M, 22 * C.STUD, 12 * C.STUD, M
    spring = h - w / 2
    C.slab(a, "gate block", arch_outline(W, H, w, h, 8), D, st, bevel=0.06)
    for sx in (-1, 1):
        C.box(a, f"plinth {sx}", ((W - w) / 2 + 0.15, D + 0.3, 0.6), dk, loc=(sx * (w / 2 + ((W - w) / 2 + 0.15) / 2), 0, 0.3),
              bevel=0.05)
    TH, TS = 28 * C.STUD, 8 * C.STUD
    for sx in (-1, 1):
        tx, ty = sx * (W / 2 - 0.84), -D / 2 + 0.56
        C.box(a, f"tower {sx}", (TS, TS, TH - 0.7), st, loc=(tx, ty, 0.7 + (TH - 0.7) / 2), bevel=0.07)
        C.box(a, f"tower plinth {sx}", (TS + 0.36, TS + 0.36, 0.7), dk, loc=(tx, ty, 0.35), bevel=0.05)
        C.box(a, f"tower band {sx}", (TS + 0.28, TS + 0.28, 0.62), dk, loc=(tx, ty, TH - 0.31), bevel=0.05)
        for i, cx in enumerate((-0.6, 0.0, 0.6)):
            C.box(a, f"corbel {sx} f{i}", (0.24, 0.3, 0.34), dk, loc=(tx + cx, ty - TS / 2 - 0.1, TH - 0.78), bevel=0.0)
            C.box(a, f"corbel {sx} s{i}", (0.3, 0.24, 0.34), dk, loc=(tx + sx * (TS / 2 + 0.1), ty + cx, TH - 0.78),
                  bevel=0.0)
        for mx in (-1, 1):
            for my in (-1, 1):
                C.box(a, f"tower merlon {sx}{mx}{my}", (0.66, 0.66, 0.62), st,
                      loc=(tx + mx * (TS / 2 - 0.19), ty + my * (TS / 2 - 0.19), TH + 0.31), bevel=0.04)
        for k, z in enumerate((3.2, 5.2)):
            C.box(a, f"slit {sx}{k}", (0.16, 0.06, 0.72), iron, loc=(tx, ty - TS / 2 - 0.01, z), bevel=0.0)
        bx, by = tx, ty - TS / 2 - 0.07
        C.cylinder(a, f"banner rod {sx}", 0.04, 1.55, brass, loc=(bx, by - 0.02, 6.62), rot=(0, 90, 0), sides=8, bevel=0.0)
        C.banner(a, f"banner {sx}", 1.25, 2.9, blue, loc=(bx, by, 6.6), thickness=0.04, wave=0.03, columns=5)
        lion_crest(a, f"crest {sx}", brass, (bx, by - 0.075, 5.55), scale=1.2, depth=0.035, eye_mat=iron)
    for i, mx in enumerate((-1.89, -0.63, 0.63, 1.89)):
        C.box(a, f"merlon front {i}", (0.72, 0.5, 0.62), st, loc=(mx, -D / 2 + 0.25, H + 0.31), bevel=0.04)
    for i in range(6):
        mx = -W / 2 + 0.75 + i * (W - 1.5) / 5
        C.box(a, f"merlon back {i}", (0.8, 0.5, 0.62), st, loc=(mx, D / 2 - 0.25, H + 0.31), bevel=0.04)
    C.box(a, "string course front", (W - 2 * TS + 0.6, 0.16, 0.22), dk, loc=(0, -D / 2 - 0.05, H - 0.55), bevel=0.03)
    C.box(a, "string course back", (W + 0.1, 0.16, 0.22), dk, loc=(0, D / 2 + 0.05, H - 0.55), bevel=0.03)
    R = w / 2 + 0.24
    for i in range(9):
        t = 180.0 * i / 8
        key = i == 4
        size = (0.62 if key else 0.48, 0.2, 0.52 if key else 0.38)
        C.box(a, f"voussoir {i}", size, dk,
              loc=(R * math.cos(math.radians(t)), -D / 2 - 0.06, spring + R * math.sin(math.radians(t))),
              rot=(0, -t, 0), bevel=0.03)
    door_y, pw = -D / 2 + 0.7, w / 8
    for i in range(8):
        x0 = -w / 2 + i * pw
        xo = max(abs(x0), abs(x0 + pw))
        ztop = spring + math.sqrt(max(0.0, (w / 2 - 0.03) ** 2 - xo ** 2))
        C.plank(a, f"door plank {i}", ztop, pw - 0.02, 0.12, oak, loc=(x0 + pw / 2, door_y, ztop / 2), rot=(0, 90, 0),
                jitter=0.006, bevel=0.0)
    for sx in (-1, 1):
        for k, z in enumerate((0.8, 2.0, 3.2)):
            C.box(a, f"strap {sx}{k}", (w / 2 - 0.18, 0.05, 0.14), iron, loc=(sx * w / 4, door_y - 0.08, z), bevel=0.0)
    return C.finish_asset(a, join="material", recenter=True)


def build_watchtower(lib, loc):
    a = C.begin_asset(lib, "ENV-008", "Round watchtower", location=loc, max_tris=3000)
    st, dk, roofm, oak, iron, brass = G("stone"), G("stone_dark"), G("steel_blue"), G("oak"), G("iron"), G("brass")
    C.lathe(a, "shaft", [(2.3, 0), (2.3, 0.45), (2.04, 1.05), (1.9, 8.2), (0, 8.2)], st, sides=16, smooth=True)
    C.tube(a, "string course", [(math.cos(t) * 1.98, math.sin(t) * 1.98, 4.3) for t in
                                [2 * math.pi * i / 16 for i in range(16)]], 0, dk, closed=True, section=(0.16, 0.22))
    for i, (x, y, d) in enumerate(C.around(14, 1.97, 0)):
        C.box(a, f"corbel {i}", (0.34, 0.26, 0.4), dk, loc=(x, y, 7.95), rot=(0, 0, d), bevel=0.0)
    C.lathe(a, "parapet", [(1.75, 8.15), (2.28, 8.15), (2.3, 9.0), (1.75, 9.0)], st, sides=16)
    for i, (x, y, d) in enumerate(C.around(8, 2.04, 22.5)):
        C.box(a, f"merlon {i}", (0.46, 0.78, 0.66), st, loc=(x, y, 9.33), rot=(0, 0, d), bevel=0.04)
    C.lathe(a, "roof drum", [(1.5, 8.9), (1.5, 9.55), (0, 9.55)], dk, sides=12)
    C.lathe(a, "roof", [(0, 9.35), (2.0, 9.35), (1.8, 9.62), (0.95, 11.0), (0.32, 12.0), (0, 12.6)], roofm, sides=12)
    C.lathe(a, "finial", [(0, 12.45), (0.08, 12.5), (0.11, 12.66), (0.04, 12.8), (0.025, 13.5), (0, 13.55)], brass, sides=6)
    C.banner(a, "pennant", 0.75, 0.32, roofm, loc=(0.4, 0, 13.4), rot=(90, 0, 0), tail="swallow", thickness=0.03,
             wave=0.03, columns=4)
    C.arch(a, "door frame", 1.3, 2.3, 0.7, 0.26, dk, loc=(0, -2.12, 0), segments=6, bevel=0.03)
    door = [(x, z) for x, z in arch_outline(0, 0, 1.3, 2.3, 6)[4:]]
    door = [(x * 0.97, z * 0.99) for x, z in door]
    C.slab(a, "door", door, 0.14, oak, loc=(0, -2.24, 0), bevel=0.02)
    for k, z in enumerate((0.55, 1.5)):
        C.box(a, f"door strap {k}", (1.1, 0.04, 0.1), iron, loc=(0, -2.33, z), bevel=0.0)
    for i, (ang, z) in enumerate(((-90, 3.2), (30, 5.6), (150, 5.6), (-90, 6.2))):
        r = 1.92
        x, y = r * math.cos(math.radians(ang)), r * math.sin(math.radians(ang))
        C.box(a, f"slit {i}", (0.08, 0.16, 0.7), iron, loc=(x, y, z), rot=(0, 0, ang), bevel=0.0)
    rng = a.rng
    for i in range(12):
        ang = rng.uniform(0, 360)
        z = rng.uniform(1.4, 7.3)
        r = 2.04 - (z - 1.05) / (8.2 - 1.05) * 0.14
        C.box(a, f"quoin {i}", (0.09, rng.uniform(0.45, 0.8), rng.uniform(0.26, 0.38)), st,
              loc=(r * math.cos(math.radians(ang)), r * math.sin(math.radians(ang)), z), rot=(0, 0, ang), bevel=0.025)
    return C.finish_asset(a, join="material", recenter=True)


def wall_run(a, xa, xb, outer=-1, rotz=0.0, tag="", proud=True, moss=True):
    """Curtain-wall run from xa to xb along local X; outer side = sign of Y."""
    st, dk, mo, iron = G("stone"), G("stone_dark"), G("moss"), G("iron")
    R = Matrix.Rotation(math.radians(rotz), 3, "Z")

    def P(x, y, z):
        return tuple(R @ Vector((x, y, z)))

    rot = (0, 0, rotz)
    L, cx, T, H = xb - xa, (xa + xb) / 2, WALL_T, WALL_H
    C.box(a, f"{tag}plinth", (L, T + 0.3, 0.6), dk, loc=P(cx, 0, 0.3), rot=rot, bevel=0.05)
    C.box(a, f"{tag}body", (L, T, H - 0.6), st, loc=P(cx, 0, 0.6 + (H - 0.6) / 2), rot=rot, bevel=0.05, segments=2)
    C.box(a, f"{tag}string course", (L, 0.16, 0.2), dk, loc=P(cx, outer * (T / 2 + 0.05), H - 0.12), rot=rot, bevel=0.03)
    C.box(a, f"{tag}parapet", (L, 0.44, 0.92), st, loc=P(cx, outer * (T / 2 - 0.22), H + 0.46), rot=rot, bevel=0.04)
    C.box(a, f"{tag}inner lip", (L, 0.22, 0.3), st, loc=P(cx, -outer * (T / 2 - 0.11), H + 0.15), rot=rot, bevel=0.03)
    m = xa + 0.56
    k = 0
    while m < xb - 0.3:
        C.box(a, f"{tag}merlon {k}", (0.7, 0.48, 0.62), st, loc=P(m, outer * (T / 2 - 0.24), H + 0.92 + 0.31), rot=rot,
              bevel=0.045)
        C.box(a, f"{tag}merlon slit {k}", (0.12, 0.04, 0.36), iron, loc=P(m, outer * (T / 2 + 0.005), H + 1.25),
              rot=rot, bevel=0.0)
        m += 1.12
        k += 1
    rng = a.rng
    if proud:
        placed = []
        tries = 0
        n = max(2, int(L / 0.62))
        while len(placed) < n and tries < 200:
            tries += 1
            w, hh = rng.uniform(0.5, 0.85), rng.uniform(0.28, 0.42)
            x = rng.uniform(xa + w / 2 + 0.12, xb - w / 2 - 0.12)
            z = rng.uniform(0.95, H - 0.55)
            if any(abs(x - px) < (w + pw) / 2 + 0.06 and abs(z - pz) < (hh + ph) / 2 + 0.06 for px, pz, pw, ph in placed):
                continue
            placed.append((x, z, w, hh))
            C.box(a, f"{tag}proud stone {len(placed)}", (w, 0.08, hh), st, loc=P(x, outer * (T / 2 + 0.03), z), rot=rot,
                  bevel=0.03)
    if moss:
        for i in range(2):
            x = rng.uniform(xa + 0.5, xb - 0.5)
            o = C.rock(a, f"{tag}moss {i}", (rng.uniform(0.6, 0.9), 0.32, 0.14), mo,
                       loc=P(x, outer * (T / 2 + 0.1), 0.62), rot=rot, jag=0.25)
            sit(o, 0.56)


def build_curtain_wall(lib, loc):
    a = C.begin_asset(lib, "ENV-009", "Castle curtain wall", location=loc, max_tris=1500,
                      props={"roblox_import": "FBX per module; Mesh Scale Unit Meter; 1 module = 16 studs; parapet faces -Y."})
    wall_run(a, -M / 2, M / 2, outer=-1)
    return C.finish_asset(a, join="material")


def corner_tower(a, size, height, tag="corner"):
    st, dk = G("stone"), G("stone_dark")
    C.box(a, f"{tag} plinth", (size + 0.36, size + 0.36, 0.7), dk, loc=(0, 0, 0.35), bevel=0.05)
    C.box(a, f"{tag} body", (size, size, height - 0.7), st, loc=(0, 0, 0.7 + (height - 0.7) / 2), bevel=0.06, segments=2)
    C.box(a, f"{tag} band", (size + 0.26, size + 0.26, 0.5), dk, loc=(0, 0, height - 0.25), bevel=0.04)
    for mx in (-1, 1):
        for my in (-1, 1):
            C.box(a, f"{tag} merlon {mx}{my}", (0.62, 0.62, 0.62), st,
                  loc=(mx * (size / 2 - 0.18), my * (size / 2 - 0.18), height + 0.31), bevel=0.04)
    for i, z in enumerate((1.2, 2.0, 2.8, 3.6, 4.4)):
        big = i % 2 == 0
        C.box(a, f"{tag} quoin {i}", (0.62 if big else 0.42, 0.62 if not big else 0.42, 0.36), st,
              loc=(-size / 2 + (0.27 if big else 0.17), -size / 2 + (0.17 if big else 0.27), z), bevel=0.03)
        C.box(a, f"{tag} quoin b{i}", (0.1, 0.62 if big else 0.42, 0.36), st,
              loc=(-size / 2 - 0.03, -size / 2 + (0.27 if not big else 0.17) + 0.1, z), bevel=0.025)


def build_wall_corner(lib, loc):
    a = C.begin_asset(lib, "ENV-018", "Castle wall corner", location=loc, max_tris=1500,
                      props={"eldoria_xy_tol": 0.6,
                             "roblox_import": "FBX per module; pivot = 4.48 m grid-cell centre; arms to +X and +Y, "
                                              "parapets face -Y/-X."})
    corner_tower(a, M / 2, WALL_H + 1.12)
    wall_run(a, M / 4, M / 2, outer=-1, tag="arm x ", proud=False, moss=False)
    wall_run(a, M / 4, M / 2, outer=1, rotz=90, tag="arm y ", proud=False, moss=False)
    return C.finish_asset(a, join="material")


def build_wall_end(lib, loc):
    a = C.begin_asset(lib, "ENV-019", "Castle wall end cap", location=loc, max_tris=1500,
                      props={"roblox_import": "FBX per module; 1 module long; wall continues toward -X, pier at +X."})
    st, dk = G("stone"), G("stone_dark")
    wall_run(a, -M / 2, M / 8, outer=-1, proud=True, moss=True)
    px, ps, ph = M / 2 - 0.84, 1.68, WALL_H + 0.9
    C.box(a, "pier plinth", (ps + 0.36, ps + 0.36, 0.7), dk, loc=(px, 0, 0.35), bevel=0.05)
    C.box(a, "pier", (ps, ps, ph - 0.7), st, loc=(px, 0, 0.7 + (ph - 0.7) / 2), bevel=0.06, segments=2)
    C.box(a, "pier band", (ps + 0.22, ps + 0.22, 0.26), dk, loc=(px, 0, ph + 0.13), bevel=0.04)
    C.lathe(a, "pier cap", [(1.3, ph + 0.26), (0.0, ph + 1.05)], st, loc=(px, 0, 0), sides=4, bevel=0.03)
    C.lathe(a, "pier finial", [(0, ph + 0.95), (0.16, ph + 1.08), (0.18, ph + 1.22), (0.08, ph + 1.38), (0, ph + 1.42)],
            dk, loc=(px, 0, 0), sides=8)
    for i, z in enumerate((1.3, 2.3, 3.3)):
        C.box(a, f"pier quoin {i}", (0.55, 0.1, 0.34), st, loc=(px + (0.3 if i % 2 else -0.3), -ps / 2 - 0.03, z),
              bevel=0.025)
    return C.finish_asset(a, join="material")


def build_stairs(lib, loc):
    a = C.begin_asset(lib, "ENV-020", "Castle stair flight", location=loc, max_tris=1500,
                      props={"roblox_import": "FBX per module; 8 steps of 1 stud rise, 2 studs tread; rises toward +Y; "
                                              "two flights reach the 4.48 m walkway."})
    st, dk, mo = G("stone"), G("stone_dark"), G("moss")
    n, rise, tread, width = 8, C.STUD, 2 * C.STUD, 8 * C.STUD
    y0 = -M / 2
    for i in range(n):
        top = (i + 1) * rise
        C.box(a, f"step {i}", (width, tread + 0.04, top), st, loc=(0, y0 + tread * (i + 0.5), top / 2), bevel=0.035)
        C.box(a, f"tread {i}", (width + 0.02, 0.12, 0.05), dk, loc=(0, y0 + tread * i + 0.06, top - 0.02), bevel=0.0)
    for sx in (-1, 1):
        x = sx * (width / 2 + 0.16)
        outline = [(y0, 0), (M / 2, 0), (M / 2, n * rise + 0.5), (y0 + 0.6, rise + 0.5), (y0, rise + 0.5)]
        C.slab(a, f"side wall {sx}", outline, 0.32, st, loc=(x, 0, 0), axis="X", bevel=0.04)
        C.beam(a, f"coping {sx}", (x, y0 + 0.5, rise + 0.56), (x, M / 2, n * rise + 0.56), 0.42, 0.14, dk, bevel=0.03)
        C.box(a, f"newel {sx}", (0.46, 0.46, 1.25), dk, loc=(x, y0 + 0.26, 0.625), bevel=0.04)
        C.lathe(a, f"newel cap {sx}", [(0.36, 1.25), (0, 1.55)], st, loc=(x, y0 + 0.26, 0), sides=4, bevel=0.0)
    rng = a.rng
    for i in range(3):
        k = rng.randrange(n)
        sx = rng.choice((-1, 1))
        o = C.rock(a, f"moss {i}", (0.42, 0.3, 0.1), mo, loc=(sx * (width / 2 - 0.2), y0 + tread * (k + 0.2), 0), jag=0.3)
        sit(o, (k + 1) * rise - 0.04)
    return C.finish_asset(a, join="material", recenter=True)


def build_cottage(lib, loc):
    a = C.begin_asset(lib, "ENV-010", "Greenvale timber cottage", location=loc, max_tris=3000)
    st, pl, tim, oak, roofm, glow = G("stone"), G("plaster"), G("oak_dark"), G("oak"), G("roof_red"), G("lamp_glow")
    LX, DY, FZ, WT = 24 * C.STUD, 16 * C.STUD, 0.5, 3.42
    RH = 2.6
    yf, yb = -DY / 2 - 0.03, DY / 2 + 0.03
    C.box(a, "footing", (LX + 0.2, DY + 0.2, FZ), st, loc=(0, 0, FZ / 2), bevel=0.05)
    C.box(a, "walls", (LX, DY, WT - FZ), pl, loc=(0, 0, FZ + (WT - FZ) / 2), bevel=0.03)
    C.slab(a, "gable fill", [(-DY / 2, WT), (DY / 2, WT), (0, 3.5 + RH - 0.22)], LX, pl, axis="X")
    C.roof(a, "roof", LX, DY, RH, roofm, loc=(0, 0, 3.5), overhang=0.45, gable_overhang=0.35, courses=4, thickness=0.18)
    C.box(a, "ridge", (LX + 0.76, 0.26, 0.26), tim, loc=(0, 0, 3.5 + RH - 0.02), rot=(45, 0, 0), bevel=0.02)
    # timber frame
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.box(a, f"corner post {sx}{sy}", (0.26, 0.26, WT - FZ), tim, loc=(sx * LX / 2, sy * DY / 2, FZ + (WT - FZ) / 2),
                  bevel=0.025)
    for y, side in ((yf, "front"), (yb, "back")):
        C.box(a, f"sill {side}", (LX + 0.1, 0.14, 0.2), tim, loc=(0, y, FZ + 0.1), bevel=0.02)
        C.box(a, f"head {side}", (LX + 0.1, 0.14, 0.22), tim, loc=(0, y, WT - 0.13), bevel=0.02)
        C.box(a, f"rail {side}", (LX, 0.12, 0.16), tim, loc=(0, y, 1.62), bevel=0.02)
    for x in (-LX / 2, LX / 2):
        for z, n in ((FZ + 0.1, "sill"), (WT - 0.13, "head")):
            C.box(a, f"side {n} {x:+.0f}", (0.14, DY, 0.2), tim, loc=(x + (0.03 if x > 0 else -0.03), 0, z), bevel=0.02)
        xs = x + (0.04 if x > 0 else -0.04)
        C.box(a, f"side stud {x:+.0f}", (0.12, 0.2, WT - FZ), tim, loc=(xs, 0, FZ + (WT - FZ) / 2), bevel=0.02)
        for sy in (-1, 1):
            C.beam(a, f"side brace {x:+.0f}{sy}", (xs, sy * (DY / 2 - 0.15), FZ + 0.2), (xs, sy * 0.12, WT - 0.25),
                   0.12, 0.16, tim, bevel=0.015)
        C.box(a, f"gable collar {x:+.0f}", (0.12, DY * 0.62, 0.18), tim, loc=(xs, 0, 4.55), bevel=0.02)
        C.box(a, f"king post {x:+.0f}", (0.12, 0.18, 1.9), tim, loc=(xs, 0, WT + 0.95), bevel=0.02)
    for x in (-1.32, -0.08, 0.86, 2.34):
        C.box(a, f"front stud {x}", (0.2, 0.12, WT - FZ - 0.4), tim, loc=(x, yf, FZ + (WT - FZ) / 2), bevel=0.02)
    for x0, x1 in ((0.96, 2.24), (-3.24, -1.42)):
        C.beam(a, f"front brace {x0}", (x0, yf, FZ + 0.2), (x1, yf, 1.55), 0.12, 0.12, tim, bevel=0.015)
        C.beam(a, f"front brace b {x0}", (x1, yf, FZ + 0.2), (x0, yf, 1.55), 0.12, 0.12, tim, bevel=0.015)
    for x in (-1.9, 0.0, 1.9):
        C.box(a, f"back stud {x}", (0.2, 0.12, WT - FZ - 0.4), tim, loc=(x, yb, FZ + (WT - FZ) / 2), bevel=0.02)
    for x0, x1 in ((-3.2, -2.0), (3.2, 2.0)):
        C.beam(a, f"back brace {x0}", (x0, yb, FZ + 0.2), (x1, yb, 1.55), 0.12, 0.12, tim, bevel=0.015)
    # door
    dx = -0.7
    for i in range(3):
        C.plank(a, f"door plank {i}", 2.15, 0.36, 0.1, oak, loc=(dx - 0.37 + i * 0.37, yf - 0.02, FZ + 1.075),
                rot=(0, 90, 0), jitter=0.004, bevel=0.015)
    C.box(a, "door lintel", (1.5, 0.16, 0.22), tim, loc=(dx, yf - 0.02, FZ + 2.3), bevel=0.02)
    C.box(a, "door brace", (1.0, 0.05, 0.12), tim, loc=(dx, yf - 0.09, FZ + 1.6), bevel=0.0)
    C.box(a, "door brace low", (1.0, 0.05, 0.12), tim, loc=(dx, yf - 0.09, FZ + 0.5), bevel=0.0)
    C.box(a, "step", (1.5, 0.5, 0.24), st, loc=(dx, -DY / 2 - 0.3, 0.12), bevel=0.04)
    # windows: front x2, back x1
    for i, (x, y, s) in enumerate(((1.6, yf, -1), (-2.38, yf, -1), (-0.6, yb, 1))):
        C.box(a, f"window frame {i}", (1.16, 0.08, 1.04), tim, loc=(x, y, 2.45), bevel=0.02)
        C.box(a, f"window pane {i}", (0.92, 0.06, 0.82), glow, loc=(x, y + s * 0.03, 2.45), bevel=0.0)
        C.box(a, f"mullion v {i}", (0.07, 0.05, 0.84), tim, loc=(x, y + s * 0.06, 2.45), bevel=0.0)
        C.box(a, f"mullion h {i}", (0.94, 0.05, 0.07), tim, loc=(x, y + s * 0.06, 2.45), bevel=0.0)
        C.box(a, f"window sill {i}", (1.32, 0.2, 0.08), tim, loc=(x, y + s * 0.08, 1.9), bevel=0.02)
        for sx in (-1, 1):
            C.plank(a, f"shutter {i}{sx}", 0.98, 0.44, 0.05, oak, loc=(x + sx * 0.84, y + s * 0.04, 2.45),
                    rot=(0, 90, 0), jitter=0.004, bevel=0.0)
    # chimney
    C.box(a, "chimney", (0.8, 0.8, 4.4), st, loc=(2.4, 1.0, 4.3), bevel=0.04)
    C.box(a, "chimney cap", (0.98, 0.98, 0.16), st, loc=(2.4, 1.0, 6.56), bevel=0.03)
    C.cylinder(a, "chimney pot", 0.16, 0.3, roofm, loc=(2.4, 1.0, 6.78), sides=8, bevel=0.015)
    return C.finish_asset(a, join="material", recenter=True)


def build_barn(lib, loc):
    a = C.begin_asset(lib, "ENV-024", "Greenvale red barn", location=loc, max_tris=3000)
    red, trim, roofm, st, dark = G("barn_red"), G("plaster"), G("stone_dark"), G("stone"), G("oak_dark")
    LX, LY, FZ, EZ, RH = 24 * C.STUD, 32 * C.STUD, 0.4, 4.0, 3.4
    C.box(a, "footing", (LX + 0.2, LY + 0.2, FZ), st, loc=(0, 0, FZ / 2), bevel=0.04)
    C.box(a, "walls", (LX, LY, EZ - 0.08 - FZ), red, loc=(0, 0, FZ + (EZ - 0.08 - FZ) / 2), bevel=0.03)
    gam = [(-LX / 2, EZ - 0.08), (LX / 2, EZ - 0.08), (LX / 2 * 0.62, EZ + RH * 0.62 - 0.2), (0, EZ + RH - 0.2),
           (-LX / 2 * 0.62, EZ + RH * 0.62 - 0.2)]
    C.slab(a, "gable fill", gam, LY, red, axis="Y")
    C.roof(a, "roof", LY, LX, RH, roofm, loc=(0, 0, EZ), rot=(0, 0, 90), kind="gambrel", overhang=0.4,
           gable_overhang=0.3, courses=3, thickness=0.18)
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.box(a, f"corner board {sx}{sy}", (0.22, 0.22, EZ - FZ - 0.1), trim,
                  loc=(sx * LX / 2, sy * LY / 2, FZ + (EZ - FZ - 0.1) / 2), bevel=0.02)
    for sx in (-1, 1):
        for i in range(7):
            y = -LY / 2 + (i + 1) * LY / 8
            C.box(a, f"batten {sx}{i}", (0.07, 0.1, EZ - FZ - 0.2), red, loc=(sx * (LX / 2 + 0.03), y, FZ + (EZ - FZ) / 2),
                  bevel=0.0)
    yf = -LY / 2
    dw, dh = 12 * C.STUD, 3.1
    for sx in (-1, 1):
        cx = sx * dw / 4
        C.box(a, f"door leaf {sx}", (dw / 2 - 0.04, 0.1, dh), red, loc=(cx, yf - 0.05, FZ + dh / 2), bevel=0.02)
        for name, size, off in (("top", (dw / 2, 0.06, 0.16), (0, dh / 2 - 0.08)), ("bottom", (dw / 2, 0.06, 0.16), (0, -dh / 2 + 0.08)),
                                ("left", (0.16, 0.06, dh), (-dw / 4 + 0.08, 0)), ("right", (0.16, 0.06, dh), (dw / 4 - 0.08, 0))):
            C.box(a, f"door trim {sx} {name}", size, trim, loc=(cx + off[0], yf - 0.12, FZ + dh / 2 + off[1]), bevel=0.0)
        for k in (-1, 1):
            C.beam(a, f"door x {sx}{k}", (cx - dw / 4 + 0.12, yf - 0.13, FZ + 0.12 if k > 0 else FZ + dh - 0.12),
                   (cx + dw / 4 - 0.12, yf - 0.13, FZ + dh - 0.12 if k > 0 else FZ + 0.12), 0.14, 0.05, trim, bevel=0.0)
    C.box(a, "door header", (dw + 0.5, 0.18, 0.22), trim, loc=(0, yf - 0.1, FZ + dh + 0.14), bevel=0.02)
    C.box(a, "door rail", (dw + 1.4, 0.08, 0.08), dark, loc=(0, yf - 0.2, FZ + dh + 0.34), bevel=0.0)
    lz = EZ + 0.75
    C.box(a, "loft door", (1.3, 0.1, 1.3), red, loc=(0, yf - 0.05, lz), bevel=0.02)
    for name, size, off in (("top", (1.5, 0.06, 0.14), (0, 0.65)), ("bottom", (1.5, 0.06, 0.14), (0, -0.65)),
                            ("left", (0.14, 0.06, 1.44), (-0.68, 0)), ("right", (0.14, 0.06, 1.44), (0.68, 0))):
        C.box(a, f"loft trim {name}", size, trim, loc=(off[0], yf - 0.11, lz + off[1]), bevel=0.0)
    C.beam(a, "loft x a", (-0.55, yf - 0.12, lz - 0.55), (0.55, yf - 0.12, lz + 0.55), 0.12, 0.05, trim, bevel=0.0)
    C.beam(a, "loft x b", (-0.55, yf - 0.12, lz + 0.55), (0.55, yf - 0.12, lz - 0.55), 0.12, 0.05, trim, bevel=0.0)
    C.roof(a, "hay hood", 1.2, 1.9, 0.55, roofm, loc=(0, yf - 0.55, lz + 1.15), rot=(0, 0, 90), overhang=0.12,
           gable_overhang=0.0, thickness=0.1)
    C.beam(a, "hoist beam", (0, yf + 0.2, lz + 1.05), (0, yf - 1.15, lz + 1.05), 0.2, 0.2, dark, bevel=0.02)
    C.box(a, "hoist pulley", (0.08, 0.22, 0.22), dark, loc=(0, yf - 1.0, lz + 0.84), bevel=0.02)
    for sx in (-1, 1):
        for i, y in enumerate((-1.9, 1.9)):
            x = sx * (LX / 2 + 0.04)
            C.box(a, f"window trim {sx}{i}", (0.06, 1.1, 1.0), trim, loc=(x, y, 2.6), bevel=0.0)
            C.box(a, f"window pane {sx}{i}", (0.06, 0.84, 0.74), dark, loc=(x + sx * 0.02, y, 2.6), bevel=0.0)
            C.box(a, f"window bar {sx}{i}", (0.05, 0.08, 0.76), trim, loc=(x + sx * 0.05, y, 2.6), bevel=0.0)
    cz = EZ + RH - 0.25
    C.box(a, "cupola", (1.0, 1.0, 1.0), red, loc=(0, 0, cz + 0.5), bevel=0.03)
    for sx in (-1, 1):
        for k in range(3):
            C.box(a, f"louver {sx}{k}", (0.04, 0.7, 0.08), trim, loc=(sx * 0.52, 0, cz + 0.3 + k * 0.22), rot=(0, sx * 20, 0),
                  bevel=0.0)
    C.roof(a, "cupola roof", 1.0, 1.0, 0.55, roofm, loc=(0, 0, cz + 1.0), kind="hip", overhang=0.14, thickness=0.08)
    C.cylinder(a, "vane pole", 0.025, 0.8, dark, loc=(0, 0, cz + 1.85), sides=6, bevel=0.0)
    C.slab(a, "vane arrow", [(-0.4, -0.03), (0.25, -0.03), (0.25, -0.09), (0.42, 0), (0.25, 0.09), (0.25, 0.03), (-0.4, 0.03),
                            (-0.48, 0.1), (-0.48, -0.1)], 0.02, dark, loc=(0, 0, cz + 2.1))
    return C.finish_asset(a, join="material", recenter=True)


def build_mine(lib, loc):
    a = C.begin_asset(lib, "ENV-013", "Ironpeak mine entrance", location=loc, max_tris=3000)
    sl, snow, st, iron, brass, amber = I("slate"), I("snow"), I("stone"), I("iron"), I("brass"), I("amber_glow")
    py = -0.9
    rocks = [((-2.3, 0.55), (2.1, 2.5, 3.6)), ((2.35, 0.7), (2.0, 2.4, 3.3)), ((0.0, 1.1), (3.9, 2.4, 2.4)),
             ((0.3, 1.8), (3.0, 1.6, 2.4)), ((-2.05, -1.55), (0.75, 0.65, 0.55)), ((2.0, -1.75), (0.55, 0.5, 0.42))]
    tops = []
    for i, ((x, y), size) in enumerate(rocks):
        o = C.rock(a, f"rock {i}", size, sl, loc=(x, y, 0), jag=0.2)
        sit(o, 0.0 if i != 2 else 2.9)
        tops.append(top_z(o))
    for i, k in enumerate((0, 1, 2)):
        (x, y), size = rocks[k]
        o = C.rock(a, f"snow cap {i}", (size[0] * 0.82, size[1] * 0.78, 0.55), snow, loc=(x * 0.97, y + 0.08, 0), jag=0.15)
        sit(o, tops[k] - 0.5)
    for sx in (-1, 1):
        x = sx * 1.4
        C.box(a, f"pillar base {sx}", (0.86, 0.86, 0.36), st, loc=(x, py, 0.18), bevel=0.04)
        C.box(a, f"pillar {sx}", (0.6, 0.6, 2.5), st, loc=(x, py, 0.36 + 1.25), bevel=0.04)
        C.box(a, f"pillar step {sx}", (0.7, 0.7, 0.18), st, loc=(x, py, 2.1), bevel=0.03)
        C.box(a, f"capital {sx}", (0.86, 0.86, 0.3), st, loc=(x, py, 2.86 + 0.15), bevel=0.04)
        C.box(a, f"capital brass {sx}", (0.92, 0.92, 0.07), brass, loc=(x, py, 2.86), bevel=0.015)
    lintel = [(-2.05, 0), (2.05, 0), (1.85, 0.42), (1.15, 0.42), (0.95, 0.78), (-0.95, 0.78), (-1.15, 0.42), (-1.85, 0.42)]
    C.slab(a, "lintel", lintel, 0.95, st, loc=(0, py, 3.16), bevel=0.04)
    C.box(a, "lintel brass", (4.0, 1.0, 0.08), brass, loc=(0, py, 3.16), bevel=0.015)
    hexagon = [(0.4 * math.cos(math.radians(30 + 60 * i)), 0.4 * math.sin(math.radians(30 + 60 * i))) for i in range(6)]
    C.slab(a, "keystone", hexagon, 0.16, sl, loc=(0, py - 0.52, 3.6), bevel=0.03)
    C.torus(a, "keystone ring", 0.4, 0.035, brass, loc=(0, py - 0.6, 3.6), rot=(90, 0, 0), seg=6, rseg=4)
    rune(a, "gate rune", amber, (0, py - 0.6, 3.6), 0.42)
    for sx in (-1, 1):
        rune(a, f"pillar rune {sx}", amber, (sx * 1.4, py - 0.3, 1.55), 0.34)
    C.box(a, "tunnel back", (2.3, 0.1, 2.9), iron, loc=(0, 0.45, 1.45), bevel=0.0)
    for sx in (-1, 1):
        C.box(a, f"tunnel side {sx}", (0.1, 1.4, 2.9), iron, loc=(sx * 1.12, -0.2, 1.45), bevel=0.0)
    C.box(a, "tunnel roof", (2.3, 1.4, 0.1), iron, loc=(0, -0.2, 2.86), bevel=0.0)
    C.box(a, "apron", (3.6, 2.0, 0.1), st, loc=(0, -1.75, 0.05), bevel=0.03)
    for i in range(5):
        C.box(a, f"sleeper {i}", (1.3, 0.24, 0.1), sl, loc=(0, 0.2 - i * 0.62, 0.15), bevel=0.02)
    for sx in (-1, 1):
        C.box(a, f"rail {sx}", (0.08, 3.1, 0.1), iron, loc=(sx * 0.45, -1.05, 0.25), bevel=0.01)
    lx, ly, lz = 0.86, py - 0.62, 2.25
    C.beam(a, "lantern bracket", (1.1, py - 0.3, 2.7), (lx, ly, 2.7), 0.06, 0.06, iron, bevel=0.0)
    C.beam(a, "lantern hook", (lx, ly, 2.7), (lx, ly, lz + 0.2), 0.03, 0.03, iron, bevel=0.0)
    C.box(a, "lantern glow", (0.17, 0.17, 0.26), amber, loc=(lx, ly, lz), bevel=0.01)
    C.lathe(a, "lantern cap", [(0.16, lz + 0.13), (0.0, lz + 0.26)], iron, loc=(lx, ly, 0), sides=4)
    C.box(a, "lantern base", (0.22, 0.22, 0.05), iron, loc=(lx, ly, lz - 0.15), bevel=0.0)
    for mx in (-1, 1):
        for my in (-1, 1):
            C.box(a, f"lantern post {mx}{my}", (0.03, 0.03, 0.27), iron, loc=(lx + mx * 0.095, ly + my * 0.095, lz),
                  bevel=0.0)
    return C.finish_asset(a, join="material", recenter=True)


def build_chest(lib, loc):
    a = C.begin_asset(lib, "ENV-014", "Treasure chest", location=loc, max_tris=1500)
    oak, dark, iron, gold = G("oak"), G("oak_dark"), G("iron"), G("brass")
    L, Dp = 1.04, 0.62
    for i in range(3):
        C.box(a, f"body plank {i}", (L, Dp, 0.16), oak, loc=(0, 0, 0.08 + i * 0.16), bevel=0.022)
    C.box(a, "lid rim", (L + 0.04, Dp + 0.04, 0.07), dark, loc=(0, 0, 0.5), bevel=0.02)
    arc = [(0.31 * math.cos(math.radians(t)), 0.24 * math.sin(math.radians(t))) for t in range(0, 181, 30)]
    C.emit(a, "lid", C.bm_slab(arc, L, axis="X"), oak, C.xform((0, 0, 0.535)), smooth=True, angle=20, bevel=0.02)
    band = [(0.335 * math.cos(math.radians(t)), 0.265 * math.sin(math.radians(t))) for t in range(0, 181, 30)]
    for sx in (-1, 1):
        C.box(a, f"band {sx}", (0.09, Dp + 0.05, 0.5), iron, loc=(sx * 0.3, 0, 0.27), bevel=0.012)
        C.slab(a, f"lid band {sx}", band, 0.09, iron, loc=(sx * 0.3, 0, 0.535), axis="X", bevel=0.012)
        C.slab(a, f"lid end {sx}", [(u * 1.02, v * 1.02) for u, v in arc], 0.035, gold, loc=(sx * (L / 2 + 0.005), 0, 0.535),
               axis="X", bevel=0.01)
        C.torus(a, f"handle {sx}", 0.07, 0.016, iron, loc=(sx * (L / 2 + 0.03), 0, 0.34), rot=(0, 90, 0), seg=10, rseg=4)
        for sy in (-1, 1):
            C.box(a, f"corner {sx}{sy}", (0.1, 0.1, 0.5), gold, loc=(sx * (L / 2 - 0.03), sy * (Dp / 2 - 0.03), 0.26),
                  bevel=0.015)
    C.slab(a, "lock plate", [(-0.09, 0.1), (0.09, 0.1), (0.09, -0.04), (0, -0.12), (-0.09, -0.04)], 0.03, gold,
           loc=(0, -Dp / 2 - 0.035, 0.5), bevel=0.008)
    C.box(a, "keyhole", (0.026, 0.02, 0.07), iron, loc=(0, -Dp / 2 - 0.055, 0.49), bevel=0.0)
    return C.finish_asset(a, join="material", recenter=True)


def build_herb(lib, loc):
    a = C.begin_asset(lib, "ENV-016", "Moonbloom healing herb", location=loc, max_tris=1500)
    soil, leaf, leaf2, petal, glow = S("moss"), S("canopy"), S("forest"), S("petal"), S("moon_glow")
    sit(C.rock(a, "mound", (0.75, 0.65, 0.2), soil, jag=0.18), 0.0)
    rng = a.rng
    for i in range(7):
        ang = math.radians(i * 360 / 7 + rng.uniform(-12, 12))
        ln = rng.uniform(0.38, 0.5)
        d = Vector((math.cos(ang), math.sin(ang), 0))
        pts = [d * 0.04 + Vector((0, 0, 0.12)), d * ln * 0.35 + Vector((0, 0, 0.24)),
               d * ln * 0.7 + Vector((0, 0, 0.26)), d * ln + Vector((0, 0, 0.16))]
        C.tube(a, f"leaf {i}", pts, 0, leaf if i % 2 else leaf2, section=[(0.03, 0.02), (0.15, 0.022), (0.12, 0.02), (0, 0)])
    heads = [(0.0, 0.0, 0.78), (0.17, 0.1, 0.6), (-0.15, 0.12, 0.55)]
    for i, (x, y, z) in enumerate(heads):
        C.tube(a, f"stem {i}", [(x * 0.2, y * 0.2, 0.12), (x * 0.7, y * 0.7, z * 0.6), (x, y, z - 0.03)], 0.016, leaf2,
               sides=5)
        tilt = (rng.uniform(-15, 15), rng.uniform(-15, 15), rng.uniform(0, 72))
        C.slab(a, f"bloom {i}", star(5, 0.15, 0.06), 0.035, petal, loc=(x, y, z), rot=tilt, axis="Z", bevel=0.008)
        C.gem(a, f"heart {i}", 0.045, 0.06, 0.02, glow, loc=(x, y, z + 0.035))
    for i in range(3):
        ang = rng.uniform(0, 6.28)
        C.gem(a, f"bud {i}", 0.03, 0.07, 0.03, glow, loc=(0.28 * math.cos(ang), 0.28 * math.sin(ang), 0.3))
    return C.finish_asset(a, join="material", recenter=True)


def build_well(lib, loc):
    a = C.begin_asset(lib, "ENV-017", "Village stone well", location=loc, max_tris=1500)
    st, roofm, oak, iron, water = G("stone"), G("roof_red"), G("oak"), G("iron"), G("water")
    for course in range(2):
        off = 18.0 * course
        for i in range(9):
            a0 = off + i * 40 + 0.6
            sector_block(a, f"well stone {course}.{i}", 0.62, 0.92, a0, a0 + 38.8, course * 0.42, course * 0.42 + 0.41, st)
    C.tube(a, "cap ring", [(0.77 * math.cos(t), 0.77 * math.sin(t), 0.9) for t in [2 * math.pi * i / 12 for i in range(12)]],
           0, st, closed=True, section=(0.4, 0.13))
    C.cylinder(a, "water", 0.64, 0.05, water, loc=(0, 0, 0.62), sides=16, bevel=0.0)
    for sx in (-1, 1):
        C.box(a, f"post {sx}", (0.17, 0.17, 1.78), oak, loc=(sx * 0.8, 0, 0.96 + 0.89), bevel=0.02)
        C.beam(a, f"strut {sx}", (sx * 0.8, -0.5, 0.97), (sx * 0.8, -0.06, 1.55), 0.1, 0.1, oak, bevel=0.012)
    C.roof(a, "roof", 1.9, 1.2, 0.55, roofm, loc=(0, 0, 2.72), overhang=0.18, gable_overhang=0.12, courses=2, thickness=0.1)
    C.cylinder(a, "axle", 0.065, 1.86, oak, loc=(0, 0, 2.2), rot=(0, 90, 0), sides=8, bevel=0.0)
    C.beam(a, "crank arm", (1.0, 0, 2.2), (1.0, 0, 1.92), 0.05, 0.05, iron, bevel=0.0)
    C.beam(a, "crank grip", (1.0, 0, 1.92), (1.2, 0, 1.92), 0.05, 0.05, iron, bevel=0.0)
    C.cylinder(a, "rope", 0.014, 0.82, oak, loc=(0, 0, 1.73), sides=5, bevel=0.0)
    C.lathe(a, "bucket", [(0, 1.06), (0.13, 1.06), (0.16, 1.32), (0.13, 1.32), (0.13, 1.26), (0, 1.26)], oak, sides=8)
    C.tube(a, "bucket band", [(0.15 * math.cos(t), 0.15 * math.sin(t), 1.2) for t in [2 * math.pi * i / 10 for i in range(10)]],
           0, iron, closed=True, section=(0.02, 0.04))
    C.tube(a, "bucket handle", [(-0.15, 0, 1.3), (-0.1, 0, 1.4), (0, 0, 1.43), (0.1, 0, 1.4), (0.15, 0, 1.3)], 0.012, iron,
           sides=4)
    return C.finish_asset(a, join="material", recenter=True)


def build_anvil(lib, loc):
    a = C.begin_asset(lib, "ENV-029", "Dwarven blacksmith anvil", location=loc, max_tris=1500)
    wood, iron, steel, brass, amber = I("wood"), I("iron"), I("steel"), I("brass"), I("amber_glow")
    C.cylinder(a, "block", 0.42, 0.56, wood, loc=(0, 0, 0.28), sides=8, bevel=0.03)
    for z in (0.1, 0.46):
        C.cylinder(a, f"block band {z}", 0.435, 0.06, iron, loc=(0, 0, z), sides=8, bevel=0.008)
    rune(a, "block rune", amber, (0, -0.405, 0.28), 0.26, sign=-1, depth=0.03)
    feet = [(-0.36, 0), (0.36, 0), (0.29, 0.08), (0.14, 0.14), (-0.14, 0.14), (-0.29, 0.08)]
    C.slab(a, "feet", feet, 0.42, iron, loc=(0, 0, 0.56), bevel=0.02)
    C.box(a, "waist", (0.26, 0.26, 0.17), iron, loc=(0, 0, 0.785), bevel=0.02)
    C.box(a, "waist brass", (0.3, 0.3, 0.045), brass, loc=(0, 0, 0.72), bevel=0.01)
    C.box(a, "body", (0.62, 0.32, 0.15), iron, loc=(0, 0, 0.945), bevel=0.025)
    C.box(a, "face", (0.56, 0.28, 0.035), steel, loc=(0, 0, 1.03), bevel=0.01)
    C.box(a, "body brass", (0.64, 0.34, 0.035), brass, loc=(0, 0, 0.89), bevel=0.008)
    C.lathe(a, "horn", [(0.0, -0.02), (0.13, -0.02), (0.11, 0.12), (0.06, 0.3), (0, 0.44)], iron, loc=(0.3, 0, 0.955),
            rot=(0, 90, 0), sides=8)
    C.box(a, "heel", (0.2, 0.22, 0.1), iron, loc=(-0.39, 0, 0.98), bevel=0.02)
    rune(a, "body rune", amber, (0, -0.165, 0.945), 0.1, sign=-1, depth=0.012)
    C.beam(a, "hammer haft", (0.52, -0.32, 0.0), (0.42, -0.36, 0.62), 0.045, 0.045, wood, bevel=0.01)
    C.box(a, "hammer head", (0.2, 0.1, 0.1), iron, loc=(0.415, -0.365, 0.66), rot=(0, -9, 0), bevel=0.015)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ gear
def gear(lib, gid, name, loc, origin="grip", max_tris=1500, solid=True):
    props = {}
    if origin == "centre":
        props["roblox_import"] = "FBX per asset; Mesh Scale Unit Meter; origin at the item centre."
    else:
        props["roblox_import"] = "FBX hierarchy; Mesh Scale Unit Meter; ROOT = hand grip; fit Tool.Grip in Studio."
    return C.begin_asset(lib, gid, name, kind="ITEM" if gid.startswith("ITEM") else "WEAPON", location=loc,
                         origin=origin, max_tris=max_tris, solid=solid, props=props)


def blade_section(hw, ht, fuller):
    """12-point blade cross-section in XY; fuller=depth factor 0..1."""
    f = ht * (1 - 0.6 * fuller)
    top = [(hw, 0), (hw * 0.45, ht), (hw * 0.2, ht), (0, f), (-hw * 0.2, ht), (-hw * 0.45, ht), (-hw, 0)]
    bot = [(-hw * 0.45, -ht), (-hw * 0.2, -ht), (0, -f), (hw * 0.2, -ht), (hw * 0.45, -ht)]
    return top + bot


def build_longsword(lib, loc):
    a = gear(lib, "GEAR-001", "Human longsword", loc)
    steel, gold, leather, blue = N("steel"), N("gold"), N("leather"), G("steel_blue")
    secs = [(0.17, blade_section(0.048, 0.012, 0.0)), (0.24, blade_section(0.046, 0.012, 1.0)),
            (0.8, blade_section(0.04, 0.011, 1.0)), (0.9, blade_section(0.033, 0.010, 0.0)),
            (1.0, blade_section(0.016, 0.007, 0.0)), (1.05, [(0, 0)])]
    C.loft(a, "blade", secs, steel, smooth=True)
    guard = [(x, 0, 0.145 + 0.035 * (x / 0.17) ** 2) for x in (-0.17, -0.12, -0.06, 0.0, 0.06, 0.12, 0.17)]
    C.tube(a, "crossguard", guard, 0, gold, section=[(0.03, 0.04), (0.045, 0.04), (0.05, 0.045), (0.055, 0.05), (0.05, 0.045),
                                                       (0.045, 0.04), (0.03, 0.04)])
    for sx in (-1, 1):
        C.gem(a, f"guard tip {sx}", 0.026, 0.03, 0.03, gold, loc=(sx * 0.178, 0, 0.183), rot=(0, sx * -60, 0))
    C.box(a, "guard block", (0.08, 0.06, 0.07), gold, loc=(0, 0, 0.145), bevel=0.012)
    C.gem(a, "guard gem", 0.02, 0.012, 0.012, blue, loc=(0, -0.034, 0.145), rot=(90, 0, 0))
    C.lathe(a, "grip", ridged(0.021, 0.025, -0.12, 0.11, 6), leather, sides=8)
    C.lathe(a, "pommel", [(0, -0.215), (0.028, -0.212), (0.042, -0.19), (0.04, -0.155), (0.022, -0.128), (0.024, -0.118),
                          (0, -0.116)], gold, sides=10)
    C.gem(a, "pommel gem", 0.018, 0.01, 0.01, blue, loc=(0, -0.041, -0.17), rot=(90, 0, 0))
    return C.finish_asset(a, join="material")


def build_bow(lib, loc):
    a = gear(lib, "GEAR-002", "Elven yew recurve bow", loc)
    wood, gold, cloth, string, teal = S("wood"), S("leaf_gold"), S("cloth"), N("cloth"), S("teal_glow")
    path = [(0.0, 0, 0.09), (-0.012, 0, 0.18), (-0.035, 0, 0.29), (-0.07, 0, 0.4), (-0.105, 0, 0.5), (-0.13, 0, 0.58),
            (-0.138, 0, 0.635), (-0.125, 0, 0.675), (-0.095, 0, 0.7)]
    secs = [(0.045 - 0.022 * i / 8, 0.032 - 0.016 * i / 8) for i in range(9)]
    up = C.tube(a, "upper limb", path, 0, wood, section=[(w, h) for w, h in secs])
    C.copy(a, up, "lower limb", mirror="Z")
    C.box(a, "riser", (0.05, 0.048, 0.22), wood, bevel=0.012)
    C.lathe(a, "grip wrap", ridged(0.03, 0.034, -0.085, 0.085, 5), cloth, sides=8)
    C.box(a, "arrow shelf", (0.03, 0.03, 0.02), gold, loc=(-0.032, 0, 0.1), bevel=0.006)
    C.gem(a, "riser gem", 0.016, 0.012, 0.012, teal, loc=(0.03, -0.015, 0.1), rot=(0, 90, 0))
    for sz in (-1, 1):
        for k, (x, z, ang) in enumerate(((-0.05, 0.33, 18), (-0.11, 0.53, 30))):
            C.slab(a, f"leaf inlay {sz}{k}", [(0, -0.05), (0.022, -0.012), (0, 0.05), (-0.022, -0.012)], 0.05, gold,
                   loc=(x, 0, sz * z), rot=(0, sz * ang, 0) if sz > 0 else (180, -ang, 0), bevel=0.004)
        C.gem(a, f"tip cap {sz}", 0.022, 0.04, 0.015, gold, loc=(-0.095, 0, sz * 0.712), rot=(0, 0, 0) if sz > 0 else (180, 0, 0))
    C.tube(a, "string", [(-0.13, 0, 0.665), (-0.13, 0, 0.0), (-0.13, 0, -0.665)], 0.0045, string, sides=4)
    return C.finish_asset(a, join="material")


def build_warhammer(lib, loc):
    a = gear(lib, "GEAR-003", "Dwarven rune warhammer", loc)
    wood, leather, brass, iron, steel, amber = I("wood"), I("leather"), I("brass"), I("iron"), I("steel"), I("amber_glow")
    C.cylinder(a, "haft", 0.028, 1.06, wood, loc=(0, 0, 0.25), sides=8, bevel=0.0)
    C.lathe(a, "grip wrap", ridged(0.031, 0.035, -0.2, 0.14, 6), leather, sides=8)
    C.lathe(a, "pommel", [(0, -0.4), (0.03, -0.39), (0.048, -0.34), (0.04, -0.3), (0.033, -0.27), (0, -0.265)], brass, sides=8)
    for z in (0.22, 0.48):
        C.cylinder(a, f"haft band {z}", 0.035, 0.03, brass, loc=(0, 0, z), sides=8, bevel=0.006)
    hz = 0.86
    C.box(a, "head", (0.32, 0.17, 0.18), iron, loc=(0, 0, hz), bevel=0.022, segments=2)
    for sx in (-1, 1):
        C.box(a, f"face collar {sx}", (0.05, 0.2, 0.21), iron, loc=(sx * 0.18, 0, hz), bevel=0.014)
        C.box(a, f"striking face {sx}", (0.035, 0.17, 0.18), steel, loc=(sx * 0.22, 0, hz), bevel=0.012)
        C.box(a, f"head band {sx}", (0.03, 0.185, 0.195), brass, loc=(sx * 0.105, 0, hz), bevel=0.008)
        C.box(a, f"langet {sx}", (0.014, 0.045, 0.22), iron, loc=(0, sx * 0.03, hz - 0.17), bevel=0.004)
        rune(a, f"head rune {sx}", amber, (0, sx * 0.085, hz), 0.12, sign=sx, depth=0.008)
    C.lathe(a, "top spike", [(0.05, hz + 0.09), (0.0, hz + 0.2)], iron, sides=4)
    return C.finish_asset(a, join="material")


def build_cleaver(lib, loc):
    a = gear(lib, "GEAR-004", "Orc iron cleaver", loc)
    iron, steel, rust, fur, leather, bone = A("iron"), N("steel"), A("rust"), A("fur"), A("hide"), A("bone")
    body = [(-0.045, 0.17), (-0.055, 0.6), (-0.035, 0.82), (-0.07, 0.9), (-0.03, 0.99), (0.07, 0.985), (0.16, 0.93),
            (0.13, 0.84), (0.13, 0.32), (0.07, 0.2), (0.03, 0.17)]

    def thick(u, v):
        return 0.036 - 0.022 * max(0.0, min(1.0, (u + 0.03) / 0.16))

    C.slab(a, "blade body", body, thick, iron, bevel=0.004)
    edge = [(0.12, 0.29), (0.12, 0.85), (0.155, 0.925), (0.2, 0.9), (0.215, 0.76), (0.19, 0.71), (0.205, 0.66),
            (0.2, 0.48), (0.17, 0.33), (0.1, 0.21), (0.065, 0.21)]

    def thick_edge(u, v):
        return 0.016 - 0.012 * max(0.0, min(1.0, (u - 0.12) / 0.09))

    C.slab(a, "blade edge", edge, thick_edge, steel, bevel=0.0)
    for k, (px, pz, s) in enumerate(((0.0, 0.42, 1.0), (0.05, 0.7, 0.7), (-0.02, 0.88, 0.55))):
        patch = [(px + u * s, pz + v * s) for u, v in
                 ((-0.03, -0.04), (0.015, -0.05), (0.04, -0.01), (0.025, 0.045), (-0.015, 0.05), (-0.04, 0.01))]
        C.slab(a, f"rust {k}", patch, lambda u, v: thick(u, v) + 0.006, rust, bevel=0.0)
    for i, z in enumerate((0.3, 0.55, 0.78)):
        C.cylinder(a, f"rivet {i}", 0.014, 0.05, bone if i == 1 else iron, loc=(-0.02, 0, z), rot=(90, 0, 0), sides=6,
                   bevel=0.004)
    C.lathe(a, "spine tooth", [(0.022, 0), (0, 0.07)], bone, loc=(-0.06, 0, 0.88), rot=(0, -70, 0), sides=5)
    C.box(a, "collar", (0.08, 0.055, 0.05), iron, loc=(0, 0, 0.15), bevel=0.01)
    C.cylinder(a, "grip core", 0.022, 0.28, leather, loc=(0, 0, -0.01), sides=8, bevel=0.0)
    C.lathe(a, "grip strap", ridged(0.024, 0.029, -0.14, 0.04, 4), leather, sides=7)
    o1 = C.rock(a, "fur wrap", (0.13, 0.12, 0.1), fur, loc=(0, 0, 0.09), jag=0.35)
    o2 = C.rock(a, "fur tuft", (0.09, 0.09, 0.07), fur, loc=(0.02, 0.01, 0.03), jag=0.4)
    del o1, o2
    C.lathe(a, "pommel spike", [(0, -0.26), (0.03, -0.16), (0.025, -0.14), (0, -0.135)], bone, sides=6)
    return C.finish_asset(a, join="material")


def build_shield(lib, loc):
    a = gear(lib, "GEAR-005", "Human heraldic round shield", loc)
    blue, gold, oak, leather, iron = G("steel_blue"), G("brass"), G("oak"), G("oak_dark"), G("iron")
    fy = -0.08  # back face plane of the dome (front is -Y)
    C.lathe(a, "face", [(0, 0), (0.4, 0), (0.4, 0.045), (0.34, 0.075), (0.2, 0.095), (0, 0.105)], blue,
            loc=(0, fy, 0), rot=(90, 0, 0), sides=24)
    C.tube(a, "rim", [(0.405 * math.cos(t), 0.405 * math.sin(t), 0) for t in [2 * math.pi * i / 24 for i in range(24)]],
           0, gold, loc=(0, fy - 0.03, 0), rot=(90, 0, 0), closed=True, section=(0.05, 0.075))
    for i, (x, z, _) in enumerate(C.around(12, 0.335, 15)):
        C.lathe(a, f"stud {i}", [(0.022, 0), (0.016, 0.014), (0, 0.02)], gold, loc=(x, fy - 0.075, z), rot=(90, 0, 0),
                sides=6)
    lion_crest(a, "lion", gold, (0, fy - 0.112, 0.0), scale=0.66, depth=0.025, eye_mat=iron)
    C.cylinder(a, "back board", 0.385, 0.03, oak, loc=(0, fy + 0.015, 0), rot=(90, 0, 0), sides=16, bevel=0.0)
    for sz in (-1, 1):
        C.box(a, f"brace {sz}", (0.62, 0.03, 0.07), iron, loc=(0, fy + 0.044, sz * 0.2), bevel=0.008)
    C.tube(a, "handle", [(-0.09, fy + 0.03, 0), (-0.06, 0.0, 0), (0.06, 0.0, 0), (0.09, fy + 0.03, 0)], 0, leather,
           section=(0.03, 0.05))
    C.tube(a, "arm strap", [(0, fy + 0.03, 0.2), (0, fy + 0.07, 0.14), (0, fy + 0.07, -0.05), (0, fy + 0.03, -0.12)], 0,
           leather, section=(0.07, 0.015))
    return C.finish_asset(a, join="material")


def build_crossbow(lib, loc):
    a = gear(lib, "GEAR-006", "Human hunting crossbow", loc)
    oak, steel, iron, brass, cloth = G("oak"), N("steel"), G("iron"), G("brass"), N("cloth")
    stock = [(-0.035, 0.42), (-0.035, -0.02), (-0.03, -0.3), (-0.02, -0.5), (0.12, -0.52), (0.1, -0.34),
             (0.035, -0.16), (0.09, -0.08), (0.09, -0.02), (0.035, 0.03), (0.035, 0.42)]
    C.slab(a, "stock", stock, 0.06, oak, axis="X", bevel=0.012)
    C.box(a, "butt plate", (0.065, 0.15, 0.025), brass, loc=(0, 0.05, -0.515), rot=(-8, 0, 0), bevel=0.006)
    pz = 0.4
    prod = [(x, -0.02, pz - 0.085 * (x / 0.34) ** 2) for x in (-0.34, -0.25, -0.16, -0.08, 0, 0.08, 0.16, 0.25, 0.34)]
    C.tube(a, "prod", prod, 0, steel, section=[(0.024, 0.014), (0.03, 0.016), (0.034, 0.018), (0.036, 0.02), (0.038, 0.022),
                                                (0.036, 0.02), (0.034, 0.018), (0.03, 0.016), (0.024, 0.014)])
    C.box(a, "prod block", (0.09, 0.07, 0.08), brass, loc=(0, -0.005, pz), bevel=0.01)
    nut = (0, -0.045, 0.06)
    for sx in (-1, 1):
        C.tube(a, f"string {sx}", [(sx * 0.335, -0.02, pz - 0.085), nut], 0.004, cloth, sides=4)
        C.slab(a, f"side plate {sx}", [(-0.02, -0.12), (0.03, -0.12), (0.03, 0.1), (-0.02, 0.1)], 0.006, brass,
               loc=(sx * 0.033, 0, 0.0), axis="X")
    C.cylinder(a, "nut", 0.018, 0.075, brass, loc=(0, -0.035, 0.06), rot=(0, 90, 0), sides=8, bevel=0.004)
    C.cylinder(a, "bolt shaft", 0.008, 0.44, oak, loc=(0, -0.048, 0.29), sides=6, bevel=0.0)
    C.lathe(a, "bolt head", [(0.0, 0.0), (0.018, 0.005), (0, 0.06)], steel, loc=(0, -0.048, 0.505), sides=4)
    for k in (-1, 1):
        C.slab(a, f"fletch {k}", [(0, 0), (0.025, 0.02), (0.025, 0.07), (0, 0.06)], 0.004, cloth,
               loc=(0, -0.048, 0.08), rot=(0, 0, 90 * (k > 0)), axis="Y")
    C.tube(a, "stirrup", [(-0.06, -0.01, 0.44), (-0.07, -0.01, 0.5), (-0.04, -0.01, 0.55), (0.04, -0.01, 0.55),
                          (0.07, -0.01, 0.5), (0.06, -0.01, 0.44)], 0.009, iron, sides=5)
    C.tube(a, "trigger", [(0, 0.03, -0.04), (0, 0.07, -0.05), (0, 0.1, -0.08)], 0.007, iron, sides=4)
    return C.finish_asset(a, join="material")


def build_staff(lib, loc):
    a = gear(lib, "GEAR-007", "Arcane amethyst staff", loc)
    wood, brass, leather, glow, crystal = N("wood"), G("brass"), N("leather"), N("amethyst_glow"), N("amethyst")
    rng = a.rng
    pts = [(rng.uniform(-0.012, 0.012) if 0 < i < 11 else 0, rng.uniform(-0.012, 0.012) if 0 < i < 11 else 0, -0.5 + i * 0.145)
           for i in range(12)]
    C.tube(a, "shaft", pts, [0.03 - 0.008 * i / 11 for i in range(12)], wood, sides=7)
    C.lathe(a, "grip wrap", ridged(0.031, 0.035, -0.12, 0.12, 5), leather, sides=8)
    C.lathe(a, "ferrule", [(0, -0.6), (0.016, -0.56), (0.032, -0.49), (0.034, -0.45), (0, -0.44)], brass, sides=8)
    for z in (0.3, 0.68):
        C.cylinder(a, f"band {z}", 0.033, 0.035, brass, loc=(0, 0, z), sides=8, bevel=0.006)
    C.lathe(a, "collar", [(0, 1.06), (0.03, 1.06), (0.05, 1.1), (0.045, 1.14), (0, 1.14)], brass, sides=8)
    for i, (x, y, d) in enumerate(C.around(3, 1.0, 90)):
        C.tube(a, f"claw {i}", [(x * 0.03, y * 0.03, 1.1), (x * 0.085, y * 0.085, 1.2), (x * 0.08, y * 0.08, 1.3),
                                (x * 0.035, y * 0.035, 1.38)], [0.02, 0.017, 0.012, 0.0], wood, sides=5)
    C.gem(a, "crystal", 0.06, 0.17, 0.07, glow, loc=(0, 0, 1.25), sides=6)
    for i, (x, y, d) in enumerate(C.around(3, 0.05, 30)):
        C.gem(a, f"shard {i}", 0.022, 0.06, 0.015, crystal, loc=(x, y, 1.15), rot=(25 * y / 0.05, -25 * x / 0.05, 0), sides=5)
    return C.finish_asset(a, join="material")


def build_daggers(lib, loc):
    a = gear(lib, "GEAR-008", "Paired elven daggers", loc)
    silver, gold, cloth, teal = N("silver"), S("leaf_gold"), S("cloth"), S("teal_glow")
    xo = 0.07
    widths = [(0.075, 0.018), (0.11, 0.036), (0.18, 0.046), (0.25, 0.042), (0.31, 0.028), (0.35, 0.012), (0.37, 0.0)]
    secs = [(z, [(w, 0), (0, 0.006 + w * 0.08), (-w, 0), (0, -0.006 - w * 0.08)] if w > 0 else [(0, 0)]) for z, w in widths]
    parts = [C.loft(a, "blade", secs, silver, loc=(xo, 0, 0), smooth=False)]
    guard = [(xo + x, 0, 0.06 + 0.035 * (x / 0.065) ** 2) for x in (-0.065, -0.04, -0.015, 0.0, 0.015, 0.04, 0.065)]
    parts.append(C.tube(a, "guard", guard, 0, gold, section=[(0.012, 0.02), (0.02, 0.024), (0.026, 0.028), (0.03, 0.03),
                                                               (0.026, 0.028), (0.02, 0.024), (0.012, 0.02)]))
    parts.append(C.lathe(a, "grip", ridged(0.014, 0.017, -0.075, 0.055, 4), cloth, loc=(xo, 0, 0), sides=7))
    parts.append(C.lathe(a, "pommel cup", [(0, -0.1), (0.016, -0.094), (0.02, -0.08), (0, -0.074)], gold, loc=(xo, 0, 0),
                         sides=7))
    parts.append(C.gem(a, "pommel gem", 0.014, 0.012, 0.022, teal, loc=(xo, 0, -0.112)))
    for p in parts:
        C.copy(a, p, p.name.split(" | ")[-1] + " left", mirror="X")
    return C.finish_asset(a, join="material")


def build_potion(lib, loc):
    a = gear(lib, "ITEM-001", "Minor healing potion", loc, origin="centre")
    red, glass, cork, rope, label = N("potion_glow"), N("glass"), N("cork"), N("rope"), N("cloth")
    C.lathe(a, "liquid", [(0, -0.16), (0.06, -0.16), (0.095, -0.13), (0.112, -0.07), (0.108, -0.02), (0.096, 0.005),
                          (0, 0.005)], red, sides=14)
    C.lathe(a, "glass", [(0, 0.008), (0.094, 0.008), (0.078, 0.045), (0.045, 0.072), (0.032, 0.09), (0.032, 0.125),
                         (0.042, 0.133), (0.042, 0.148), (0, 0.148)], glass, sides=14)
    C.lathe(a, "cork", [(0, 0.14), (0.027, 0.14), (0.031, 0.175), (0.026, 0.182), (0, 0.182)], cork, sides=8)
    C.torus(a, "neck cord", 0.037, 0.0075, rope, loc=(0, 0, 0.1), seg=10, rseg=4)
    C.tube(a, "cord tail", [(0.03, -0.02, 0.1), (0.05, -0.04, 0.07), (0.055, -0.05, 0.03)], 0.006, rope, sides=4)
    C.box(a, "label", (0.085, 0.012, 0.065), label, loc=(0, -0.105, -0.075), rot=(-6, 0, 0), bevel=0.004)
    C.box(a, "label cross v", (0.016, 0.006, 0.046), red, loc=(0, -0.113, -0.075), rot=(-6, 0, 0), bevel=0.0)
    C.box(a, "label cross h", (0.046, 0.006, 0.016), red, loc=(0, -0.113, -0.075), rot=(-6, 0, 0), bevel=0.0)
    return C.finish_asset(a, join="material")


def build_amulet(lib, loc):
    a = gear(lib, "ITEM-002", "Silver moonstone amulet", loc, origin="centre")
    silver, glow, dark = N("silver"), N("moonstone_glow"), N("steel_dark")
    pz = -0.112
    frame = [(0.05 * math.cos(t), 0, pz + 0.062 * math.sin(t)) for t in [2 * math.pi * i / 14 for i in range(14)]]
    C.tube(a, "frame", frame, 0.008, silver, closed=True, sides=5)
    C.slab(a, "back plate", ellipse(0.05, 0.062, 14, cz=0.0), 0.01, dark, loc=(0, 0.004, pz), axis="Y")
    C.lathe(a, "moonstone", [(0, 0), (0.04, 0), (0.036, 0.012), (0.022, 0.022), (0, 0.026)], glow, loc=(0, -0.002, pz),
            rot=(90, 0, 0), sides=12)
    C.slab(a, "crescent", [(x, z) for x, z in ellipse(0.032, 0.032, 8, a0=200, a1=340, closed=False)] +
           [(x * 0.7, z * 0.55 - 0.005) for x, z in reversed(ellipse(0.032, 0.032, 8, a0=200, a1=340, closed=False))],
           0.008, silver, loc=(0, -0.006, pz + 0.098), rot=(0, 180, 0))
    for sx in (-1, 1):
        C.slab(a, f"leaf {sx}", [(0, -0.018), (0.01, 0), (0, 0.022), (-0.01, 0)], 0.006, silver,
               loc=(sx * 0.055, -0.004, pz + 0.05), rot=(0, sx * -35, 0))
        C.slab(a, f"leaf low {sx}", [(0, -0.018), (0.01, 0), (0, 0.022), (-0.01, 0)], 0.006, silver,
               loc=(sx * 0.045, -0.004, pz - 0.065), rot=(0, sx * 145, 0))
    C.torus(a, "bail", 0.012, 0.004, silver, loc=(0, 0, pz + 0.078), rot=(0, 90, 0), seg=8, rseg=4)
    n = 20
    pts = []
    for i in range(n):
        t = 2 * math.pi * i / n
        pts.append((0.13 * math.sin(t), 0.0, -0.012 + 0.19 * (1 - math.cos(t)) / 2))
    for i, (x, y, z) in enumerate(pts):
        nxt = pts[(i + 1) % n]
        ang = math.degrees(math.atan2(nxt[2] - z, nxt[0] - x))
        C.torus(a, f"link {i}", 0.011, 0.0028, silver, loc=(x, y, z + 0.0),
                rot=(90 if i % 2 else 0, -ang, 0) if i % 2 else (0, -ang, 0), seg=6, rseg=4)
    return C.finish_asset(a, join="material")


def build_ration(lib, loc):
    a = gear(lib, "ITEM-003", "Wilderness ration bundle", loc, origin="centre")
    cloth, rope, bread, cheese, sausage = N("cloth"), N("rope"), N("bread"), N("cheese"), A("rust")
    bm = C.bm_rock((0.36, 0.28, 0.2), seed=7, detail=1, jag=0.07, flat_bottom=True)
    C.emit(a, "bundle", bm, cloth, C.xform((0, 0, -0.02)), smooth=True, angle=60)
    rng = a.rng
    for i, (x, y, _) in enumerate(C.around(4, 1.0, 45)):
        tip = Vector((x * 0.07, y * 0.07, 0.15 + rng.uniform(0, 0.03)))
        C.tube(a, f"knot flap {i}", [(x * 0.01, y * 0.01, 0.06), (x * 0.03, y * 0.03, 0.11), tuple(tip)], 0, cloth,
               section=[(0.06, 0.014), (0.05, 0.012), (0.0, 0.0)])
    C.lathe(a, "knot", [(0, 0.05), (0.03, 0.06), (0.035, 0.09), (0.02, 0.11), (0, 0.112)], cloth, sides=7)
    C.tube(a, "twine a", [(0.185 * math.cos(t), 0.145 * math.sin(t), -0.01) for t in [2 * math.pi * i / 14 for i in range(14)]],
           0.008, rope, closed=True, sides=4)
    C.tube(a, "twine b", [(0.0, 0.15 * math.cos(t), -0.02 + 0.11 * math.sin(t)) for t in
                          [2 * math.pi * i / 14 for i in range(14)]], 0.008, rope, closed=True, sides=4)
    C.lathe(a, "loaf", [(0, -0.12), (0.035, -0.11), (0.05, -0.06), (0.052, 0.04), (0.04, 0.1), (0, 0.12)], bread,
            loc=(0.12, -0.07, 0.05), rot=(0, 75, 10), sides=8)
    C.wedge(a, "cheese", (0.1, 0.12, 0.07), cheese, loc=(-0.1, -0.15, -0.045), rot=(0, 0, 20), bevel=0.006)
    C.tube(a, "sausage", [(-0.16, 0.06, 0.06), (-0.12, 0.1, 0.1), (-0.05, 0.13, 0.11), (0.02, 0.12, 0.1)], 0.018, sausage,
           sides=6)
    return C.finish_asset(a, join="material")


BUILDERS = {
    "ENV-005": build_oak, "ENV-007": build_gatehouse, "ENV-008": build_watchtower, "ENV-009": build_curtain_wall,
    "ENV-010": build_cottage, "ENV-013": build_mine, "ENV-014": build_chest, "ENV-016": build_herb,
    "ENV-017": build_well, "ENV-018": build_wall_corner, "ENV-019": build_wall_end, "ENV-020": build_stairs,
    "ENV-024": build_barn, "ENV-029": build_anvil,
    "GEAR-001": build_longsword, "GEAR-002": build_bow, "GEAR-003": build_warhammer, "GEAR-004": build_cleaver,
    "GEAR-005": build_shield, "GEAR-006": build_crossbow, "GEAR-007": build_staff, "GEAR-008": build_daggers,
    "ITEM-001": build_potion, "ITEM-002": build_amulet, "ITEM-003": build_ration,
}

# v1 assets with geometry below Z=0 (inherited, not owned here): allowed depth in m.
INHERITED_EMBED = {"ENV-001": 0.95, "ENV-002": 0.95, "ENV-003": 0.95, "ENV-004": 0.95, "ENV-015": 0.3,
                   "ENV-021": 0.9, "ENV-022": 0.3, "ENV-025": 1.95, "ENV-026": 0.12, "ENV-030": 0.12,
                   "ENV-031": 0.3, "ENV-033": 0.02, "ENV-035": 0.56, "ENV-006": 0.06}
# Inherited v1 defects this generator must not fix (shape/pivot owned elsewhere).
# Each entry is a QA waiver and is listed in assets/specs/environment-library-v2.json.
INHERITED_WAIVERS = {"ENV-006": "triangles", "ENV-025": "triangles", "ENV-027": "triangles,min Z,origin",
                     "ENV-028": "min Z", "ENV-030": "origin", "ENV-032": "min Z", "ENV-034": "origin"}


# ------------------------------------------------------------------ v1 copies
def append_v1(names):
    if not V1_SOURCE.exists():
        raise SystemExit(f"v1 source missing: {V1_SOURCE}")
    with bpy.data.libraries.load(str(V1_SOURCE), link=False) as (src, dst):
        missing = [n for n in names if n not in src.collections]
        if missing:
            raise SystemExit(f"v1 collections missing: {missing}")
        dst.collections = list(names)
    return {c.name: c for c in dst.collections}


def normalise_copy(coll, cid):
    root = C.find_root(coll)
    dg = bpy.context.evaluated_depsgraph_get()
    for o in [o for o in coll.objects if o.type == "MESH"]:
        if o.modifiers:
            eo = o.evaluated_get(dg)
            me = bpy.data.meshes.new_from_object(eo, preserve_all_data_layers=True, depsgraph=dg)
            me.name = o.data.name
            o.modifiers.clear()
            o.data = me
        elif o.data.users > 1:
            o.data = o.data.copy()
        local = root.matrix_world.inverted() @ o.matrix_world
        o.data.transform(local)
        if local.determinant() < 0:
            o.data.flip_normals()
        o.parent = root
        o.matrix_parent_inverse = Matrix.Identity(4)
        o.matrix_basis = Matrix.Identity(4)
        bm = bmesh.new()
        bm.from_mesh(o.data)
        changed = False
        if any(f.calc_area() < 1e-10 for f in bm.faces):
            # zero-area faces left by clamped v1 bevels; collapsing them keeps the shape
            bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges)
            changed = True
        ngons = [f for f in bm.faces if len(f.verts) > 4]
        if ngons:
            bmesh.ops.triangulate(bm, faces=ngons, quad_method="BEAUTY", ngon_method="BEAUTY")
            changed = True
        if changed:
            bm.to_mesh(o.data)
        bm.free()
        for slot in o.material_slots:
            m = slot.material
            if m is None or m.name.endswith(C.NEON_SUFFIX) or not m.node_tree:
                continue
            for n in m.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED" and n.inputs["Emission Strength"].default_value > 0 and \
                        max(n.inputs["Emission Color"].default_value[:3]) > 0:
                    m.name = m.name + C.NEON_SUFFIX
                    break
    root["catalog_id"] = cid
    root["eldoria_origin"] = "ground" if cid.startswith("ENV") else ("centre" if cid.startswith("ITEM") else "grip")
    root["eldoria_max_tris"] = 1500
    root["eldoria_render"] = False
    root["eldoria_note"] = NORMALISED_NOTE
    if cid in INHERITED_EMBED:
        root["eldoria_ground_embed"] = INHERITED_EMBED[cid]
    if cid in INHERITED_WAIVERS:
        root["eldoria_waive"] = INHERITED_WAIVERS[cid]


def layout_position(cid, index):
    if cid.startswith("ENV"):
        return C.grid_position(index, columns=7, spacing=14.0)
    return C.grid_position(index, columns=6, spacing=3.0, start=(0.0, 76.0))


def run(library):
    copies = [(cid, kind, name) for cid, kind, name in CATALOG if cid not in BUILDERS]
    appended = append_v1([f"{kind} | {name}" for _, kind, name in copies])
    for cid, kind, name in copies:
        library.children.link(appended[f"{kind} | {name}"])
    bpy.context.view_layer.update()
    for cid, kind, name in copies:
        normalise_copy(appended[f"{kind} | {name}"], cid)
    env_i = gear_i = 0
    order = []
    for cid, kind, name in CATALOG:
        idx = env_i if cid.startswith("ENV") else gear_i
        pos = layout_position(cid, idx)
        if cid.startswith("ENV"):
            env_i += 1
        else:
            gear_i += 1
        if cid in BUILDERS:
            stats = BUILDERS[cid](library, pos)
            print(f"BUILT {cid} {name}: {stats.get('tris')} tris, ok={stats['ok']} {stats['issues']}")
        else:
            C.find_root(appended[f"{kind} | {name}"]).location = pos
        order.append(f"{kind} | {name}")
    for name in order:  # keep v1 catalogue order inside the library collection
        coll = bpy.data.collections[name]
        library.children.unlink(coll)
        library.children.link(coll)
    for lib in list(bpy.data.libraries):
        bpy.data.libraries.remove(lib)


if __name__ == "__main__":
    C.main(run, BLEND_NAME)
