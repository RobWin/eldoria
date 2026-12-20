"""Stage 2: Elf accessory kit "Silberwacht" for the standard R15 avatar (Eldoria, Silverwood).

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/characters/elf.py -- \
    [--out assets/source/eldoria-characters-elf-v2.blend] [--specs assets/specs] \
    [--render assets/previews/characters-elf-v2] [--export assets/export/characters-elf-v2] [--report FILE]

Mirrors human.py: builds rigid accessories fitted to the APPROXIMATE R15 reference
dummy of chars_common, joins each accessory into one mesh with its origin at the
standard R15 attachment, runs static QA (mesh checks, per-piece budgets, set
budget, body-clearance check against the dummy in rest pose), saves the .blend
(refuses to overwrite), writes the kit spec + attachment sidecar, and optionally
renders previews and exports one FBX per accessory. Deterministic; no randomness.
Rigging, layered-clothing cages, animation clipping and Studio fitting are NOT covered.
"""
import argparse
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
from chars_common import PALETTE, box, cylinder, ico  # noqa: E402

KIT_ID = "characters-elf-v2"
REPO = HERE.parents[2]
SOURCE_REL = "assets/source/eldoria-characters-elf-v2.blend"
LIBRARY = "Eldoria | Elfen"
SET_NAME = "Silberwacht"
MAX_SMALL_TRIS = 900
MAX_LARGE_TRIS = 2500
MAX_SET_TRIS = 6000

# Silverwood palette (sRGB 0-255, metallic, roughness). Matte painted look.
PALETTE.update({
    "Elf_Green": ((52, 98, 66), 0.0, 0.85),
    "Elf_GreenDark": ((30, 60, 44), 0.0, 0.85),
    "Elf_Moss": ((104, 140, 92), 0.0, 0.85),
    "Elf_Silver": ((198, 206, 212), 0.45, 0.4),
    "Elf_LeafGold": ((214, 172, 76), 0.45, 0.45),
    "Elf_Teal_Neon": ((64, 214, 196), 0.0, 0.4),
    "Elf_Bark": ((100, 76, 56), 0.0, 0.75),
    "Elf_BarkDark": ((62, 46, 36), 0.0, 0.75),
    "Elf_Hair": ((234, 224, 190), 0.0, 0.7),
    "Elf_HairShade": ((196, 182, 142), 0.0, 0.75),
    "Elf_Skin": ((234, 202, 172), 0.0, 0.7),
    "Elf_SkinShade": ((210, 164, 142), 0.0, 0.7),
    "Elf_Feather": ((236, 238, 226), 0.0, 0.9),
})


# --------------------------------------------------------------------------- local builders
def _emit(name, pts, faces, mat):
    """Closed mesh from stud coordinates; ngons are ear-clipped, normals recalculated."""
    bm = bmesh.new()
    vs = [bm.verts.new(cc.mv(p)) for p in pts]
    for f in faces:
        bm.faces.new([vs[i] for i in f])
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4], ngon_method="EAR_CLIP")
    return cc._object_from_bmesh(name, bm, mat, (0, 0, 0), (0, 0, 0))


def ring(z, hx, hy, r, cx=0.0, cy=0.0, nc=2, zf=None):
    """Rounded rectangle loop at height z (studs); zf(x, y) -> z overrides the height."""
    pts = []
    for qx, qy, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        ccx, ccy = cx + qx * (hx - r), cy + qy * (hy - r)
        for k in range(nc + 1):
            a = math.radians(a0 + 90 * k / nc)
            x, y = ccx + r * math.cos(a), ccy + r * math.sin(a)
            pts.append((x, y, zf(x, y) if zf else z))
    return pts


def shell(name, rings, mat, thickness, inner=None, cap_top=False):
    """Open tube through rings (bottom to top), optional top cap, solidified outwards."""
    n = len(rings[0])
    pts = [p for r in rings for p in r]
    faces = []
    for a in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            faces.append((a * n + i, a * n + j, (a + 1) * n + j, (a + 1) * n + i))
    if cap_top:
        faces.append(tuple(range((len(rings) - 1) * n, len(rings) * n)))
    obj = _emit(name, pts, faces, mat)
    return cc.add_solidify(obj, thickness, offset=1.0, inner_material=inner)


def section_loft(name, sections, mat):
    """Closed solid through paired cross-sections (outer points + inner points reversed).

    Ends are capped with quad strips between matching outer/inner points, so curved
    (crescent) sections never get triangles across their concave side.
    """
    n = len(sections[0])
    k = n // 2 - 1
    pts = [p for s in sections for p in s]
    faces = []
    for a in range(len(sections) - 1):
        for i in range(n):
            j = (i + 1) % n
            faces.append((a * n + i, a * n + j, (a + 1) * n + j, (a + 1) * n + i))
    for base in (0, (len(sections) - 1) * n):
        for i in range(k):
            faces.append((base + i, base + i + 1, base + n - 2 - i, base + n - 1 - i))
    return _emit(name, pts, faces, mat)


def _bezier(p0, p1, p2, u):
    return p0 * (1 - u) ** 2 + p1 * (2 * u * (1 - u)) + p2 * (u * u)


def leaf(name, p0, p1, p2, width, mat, hint, rows=7, cols=3, base=0.0, thickness=0.05, cup=0.0,
         rib=0.0, lift=0.0, tip=1.0, cup_fade=0.0):
    """Leaf-shaped closed plate along a quadratic Bezier p0 -> p1 -> p2 (studs).

    width is the half-width; base > 0 gives a blunt base (fraction of a sine lobe);
    hint is the desired outer normal; thickness grows towards -normal; cup bends the
    edges towards -normal, rib raises the midline; lift shifts the whole leaf along normal.
    tip < 1 ends the leaf blunt at that fraction of the curve; cup_fade reduces cup towards the tip.
    """
    p0, p1, p2, h = Vector(p0), Vector(p1), Vector(p2), Vector(hint).normalized()
    ks = [-1 + 2 * c / (cols - 1) for c in range(cols)]
    pts, top, bot = [], [], []
    for i in range(rows + 1):
        u = i / rows * tip
        c = _bezier(p0, p1, p2, u)
        t = (2 * (1 - u) * (p1 - p0) + 2 * u * (p2 - p1)).normalized()
        s = h.cross(t).normalized()
        n = t.cross(s).normalized()
        c = c + n * lift
        w = width * math.sin(math.pi * (base + (1 - base) * u))
        if w < 1e-4:
            top.append([len(pts)])
            pts.append(tuple(c))
            bot.append([len(pts)])
            pts.append(tuple(c - n * thickness))
            continue
        trow, brow = [], []
        for k in ks:
            p = c + s * (k * w) - n * (cup * (1 - cup_fade * u) * k * k) + n * (rib * (1 - abs(k)))
            trow.append(len(pts))
            pts.append(tuple(p))
            brow.append(len(pts))
            pts.append(tuple(p - n * thickness))
        top.append(trow)
        bot.append(brow)
    faces = []
    for i in range(rows):
        a_t, b_t, a_b, b_b = top[i], top[i + 1], bot[i], bot[i + 1]
        if len(a_t) > 1 and len(b_t) > 1:
            for k in range(cols - 1):
                faces.append((a_t[k], a_t[k + 1], b_t[k + 1], b_t[k]))
                faces.append((a_b[k + 1], a_b[k], b_b[k], b_b[k + 1]))
            faces.append((a_t[0], b_t[0], b_b[0], a_b[0]))
            faces.append((a_t[-1], a_b[-1], b_b[-1], b_t[-1]))
        elif len(a_t) > 1:  # towards a point (tip)
            for k in range(cols - 1):
                faces.append((a_t[k], a_t[k + 1], b_t[0]))
                faces.append((a_b[k + 1], a_b[k], b_b[0]))
            faces.append((a_t[0], b_t[0], b_b[0], a_b[0]))
            faces.append((a_t[-1], a_b[-1], b_b[0], b_t[0]))
        else:  # from a point (pointed base)
            for k in range(cols - 1):
                faces.append((a_t[0], b_t[k + 1], b_t[k]))
                faces.append((a_b[0], b_b[k], b_b[k + 1]))
            faces.append((a_t[0], b_t[0], b_b[0], a_b[0]))
            faces.append((a_t[0], a_b[0], b_b[-1], b_t[-1]))
    for row_t, row_b in ((top[0], bot[0]), (top[-1], bot[-1])):
        if len(row_t) > 1:
            faces.append(tuple(row_t) + tuple(reversed(row_b)))
    return _emit(name, pts, faces, mat)


def sheet_section(z, hw, y_edge, bulge, t, k=6, cx=0.0):
    """Cross-section of a hanging hair sheet behind the head (bulges towards +Y)."""
    outer, inner = [], []
    for i in range(k + 1):
        x = -hw + 2 * hw * i / k
        f = 1 - (x / hw) ** 2
        yi = y_edge + bulge * f
        inner.append((cx + x, yi, z))
        outer.append((cx + x, yi + t * (0.55 + 0.45 * f), z))
    return outer + inner[::-1]


def side_section(z, y0, y1, x_in, bulge, t, s, k=4):
    """Cross-section of a side hair curtain (bulges outwards, towards +X*s)."""
    outer, inner = [], []
    for i in range(k + 1):
        y = y0 + (y1 - y0) * i / k
        f = 1 - (2 * i / k - 1) ** 2
        xi = x_in + bulge * f
        inner.append((s * xi, y, z))
        outer.append((s * (xi + t * (0.55 + 0.45 * f)), y, z))
    return outer + inner[::-1]


def arc_section(z, rx, ry, t, span, k=8, cy=0.0):
    """Crescent around the front (-Y) of the neck, from -span to +span degrees."""
    outer, inner = [], []
    for i in range(k + 1):
        a = math.radians(-span + 2 * span * i / k)
        inner.append((rx * math.sin(a), cy - ry * math.cos(a), z))
        outer.append(((rx + t) * math.sin(a), cy - (ry + t) * math.cos(a), z))
    return outer + inner[::-1]


def outline(name, pts, thickness, y, mat):
    """Flat plate from an (x, z) outline in the XZ plane, from y to y + thickness."""
    n = len(pts)
    verts = [(x, y, z) for x, z in pts] + [(x, y + thickness, z) for x, z in pts]
    faces = [tuple(range(n)), tuple(reversed(range(n, 2 * n)))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, n + i, n + j, j))
    return _emit(name, verts, faces, mat)


# --------------------------------------------------------------------------- head
def hair_long():
    H, S = "Elf_Hair", "Elf_HairShade"

    def front_lift(z0, amount):
        def zf(x, y):
            f = min(1.0, max(0.0, (-y - 0.2) / 0.3))
            return z0 + amount * f * f * (3 - 2 * f)
        return zf

    # Cap: open over the forehead (front edge raised), down to the ear line at the sides/back.
    shell("cap", [ring(4.55, 0.665, 0.68, 0.28, cy=0.02, zf=front_lift(4.55, 0.43)),
                  ring(5.1, 0.675, 0.69, 0.3, cy=0.02, zf=front_lift(5.1, 0.04)),
                  ring(5.3, 0.6, 0.63, 0.3, cy=0.02),
                  ring(5.37, 0.36, 0.38, 0.2, cy=0.02)], H, 0.07, inner=S, cap_top=True)
    # Long straight sheet down the back, kept narrower than the head so it clears the shoulders.
    section_loft("sheet", [sheet_section(4.95, 0.62, 0.62, 0.05, 0.10),
                           sheet_section(4.5, 0.66, 0.64, 0.06, 0.12),
                           sheet_section(4.0, 0.64, 0.70, 0.06, 0.12),
                           sheet_section(3.55, 0.58, 0.76, 0.06, 0.11),
                           sheet_section(3.25, 0.48, 0.80, 0.05, 0.08)], H)
    for x in (-0.3, 0.0, 0.3):
        leaf("tip", (x, 0.86, 3.32), (x * 1.1, 0.9, 3.1), (x * 1.2, 0.86, 2.9), 0.15, H, hint=(0, 1, 0),
             rows=4, base=0.45, thickness=0.06, rib=0.02)
    for s in (1, -1):
        # side curtains behind the ears, ending above the shoulder line
        section_loft("curtain", [side_section(4.9, 0.0, 0.62, 0.66, 0.04, 0.09, s),
                                 side_section(4.5, 0.05, 0.64, 0.68, 0.05, 0.1, s),
                                 side_section(4.22, 0.12, 0.62, 0.70, 0.04, 0.07, s)], H)
        # swept fringe from the centre parting to the temples
        leaf("fringe", (0.04 * s, -0.66, 5.32), (0.42 * s, -0.8, 5.24), (0.7 * s, -0.74, 4.86), 0.17, H,
             hint=(0.3 * s, -1, 0.5), rows=5, base=0.4, thickness=0.08, rib=0.02)
        # long lock in front of the ear
        leaf("lock", (0.73 * s, -0.3, 5.0), (0.8 * s, -0.37, 4.6), (0.75 * s, -0.33, 4.25), 0.12, H,
             hint=(s, -0.3, 0), rows=4, base=0.45, thickness=0.08, rib=0.02)


def ears():
    for s in (1, -1):
        p0, p1, p2 = (0.56 * s, 0.1, 4.56), (0.8 * s, 0.3, 4.82), (1.02 * s, 0.46, 5.08)
        hint = (s, -0.45, -0.1)
        leaf("ear", p0, p1, p2, 0.14, "Elf_Skin", hint=hint, rows=6, base=0.3, thickness=0.06, cup=0.03)
        leaf("inner", (0.62 * s, 0.16, 4.62), (0.82 * s, 0.31, 4.8), (0.95 * s, 0.41, 4.98), 0.065,
             "Elf_SkinShade", hint=hint, rows=4, base=0.3, thickness=0.03, lift=0.02)


def circlet():
    shell("band", [ring(5.0, 0.785, 0.795, 0.34, cy=0.02), ring(5.08, 0.785, 0.795, 0.34, cy=0.02)],
          "Elf_Silver", 0.04)
    leaf("drop", (0, -0.83, 5.08), (0, -0.84, 4.94), (0, -0.66, 4.82), 0.12, "Elf_Silver", hint=(0, -1, 0.2),
         rows=5, base=0.5, thickness=0.04, rib=0.015)
    ico("gem", 0.075, (0, -0.86, 4.97), "Elf_Teal_Neon", scale=(0.9, 0.7, 1.3))
    for s in (1, -1):
        leaf("leaf", (0.08 * s, -0.85, 5.03), (0.3 * s, -0.86, 5.04), (0.46 * s, -0.8, 5.16), 0.06,
             "Elf_LeafGold", hint=(0, -1, 0.1), rows=4, thickness=0.03, rib=0.01)


# --------------------------------------------------------------------------- body
def cloak():
    """Ranger cloak hanging from the shoulder line behind the back; leaf-gold hem and emblem."""
    top_z, y0, wt, wb, h, flare, fold = 3.98, 0.67, 1.9, 2.9, 3.2, 0.4, 0.07
    vs = [0.0, 0.2, 0.4, 0.6, 0.8, 0.93, 1.0]
    cols = 8

    def surf(u, v):
        w = wt + (wb - wt) * v
        x = u * w / 2
        y = y0 + flare * v * v + fold * math.sin(u * math.pi * 3.2) * (v ** 1.3)
        z = top_z - h * v - 0.3 * v ** 4 * (1 - u * u)  # leaf-pointed hem
        return (x, y, z)

    bm = bmesh.new()
    grid = [[bm.verts.new(cc.mv(surf(c / cols * 2 - 1, v))) for c in range(cols + 1)] for v in vs]
    for r in range(len(vs) - 1):
        for c in range(cols):
            f = bm.faces.new((grid[r][c], grid[r + 1][c], grid[r + 1][c + 1], grid[r][c + 1]))
            f.material_index = 1 if r == len(vs) - 2 else 0
    obj = cc._object_from_bmesh("cloak", bm, "Elf_Green", (0, 0, 0), (0, 0, 0))
    for mname in ("Elf_LeafGold", "Elf_GreenDark", "Elf_LeafGold"):
        obj.data.materials.append(cc.material(mname))
    mod = obj.modifiers.new("Solidify", "SOLIDIFY")
    mod.thickness = cc.m(0.05)
    mod.offset = 0.0
    mod.use_even_offset = True
    mod.use_rim = True
    mod.material_offset = 2
    mod.material_offset_rim = 2
    cylinder("collar", 0.09, 1.86, (0, 0.71, 3.98), "Elf_GreenDark", verts=8, rot=(0, 90, 0))
    for s in (1, -1):
        leaf("pin", (0.86 * s, 0.76, 4.02), (0.95 * s, 0.8, 3.95), (1.0 * s, 0.78, 3.78), 0.08, "Elf_LeafGold",
             hint=(0, 1, 0.2), rows=4, thickness=0.03, rib=0.01)

    def on_cloak(x, z, off):
        v = (top_z - z) / h
        return (x, y0 + flare * v * v + 0.025 + off, z)

    leaf("emblem", on_cloak(0, 1.6, 0.03), on_cloak(0, 2.05, 0.06), on_cloak(0, 2.55, 0.03), 0.2,
         "Elf_LeafGold", hint=(0, 1, 0.1), rows=6, thickness=0.04, rib=0.03)
    for s in (1, -1):
        leaf("emblemSide", on_cloak(0.05 * s, 1.75, 0.03), on_cloak(0.3 * s, 1.95, 0.05),
             on_cloak(0.42 * s, 2.25, 0.03), 0.1, "Elf_LeafGold", hint=(0, 1, 0.1), rows=4, thickness=0.03,
             rib=0.02)


def mantle():
    """Open leaf collar over chest and shoulder tops (open at the back, where hair and cloak lie)."""
    section_loft("collar", [arc_section(4.08, 0.8, 0.74, 0.06, 105), arc_section(4.25, 0.84, 0.78, 0.05, 105)],
                 "Elf_GreenDark")
    section_loft("trim", [arc_section(4.24, 0.85, 0.79, 0.04, 103), arc_section(4.29, 0.86, 0.8, 0.035, 103)],
                 "Elf_LeafGold")
    for i, a in enumerate((-72, -38, 0, 38, 72)):
        t = math.radians(a)
        d = Vector((math.sin(t), -math.cos(t), 0))
        base = Vector((0.82 * math.sin(t), -0.78 * math.cos(t), 4.16))
        if abs(a) < 50:  # hang over the chest, in front of the tunic (outer surface y = -0.59)
            base.y = min(base.y, -0.7)
            p1 = base + d * 0.08 + Vector((0, 0, -0.25))
            p2 = base + d * 0.02 + Vector((0, 0, -0.62 + 0.1 * abs(a) / 38))
            p1.y = min(p1.y, -0.74)
            p2.y = min(p2.y, -0.7)
        else:  # lie on the shoulder top
            p1 = base + d * 0.18 + Vector((0, 0, 0.02))
            p2 = base + d * 0.3 + Vector((0, 0, -0.04))
        mat = "Elf_Green" if i % 2 == 0 else "Elf_Moss"
        leaf("petal", tuple(base), tuple(p1), tuple(p2), 0.22, mat, hint=(d.x, d.y, 0.6), rows=4,
             base=0.15 if abs(a) < 50 else 0.3, thickness=0.04, cup=0.03, rib=0.02)
    leaf("claspLeaf", (-0.2, -0.86, 4.12), (0, -0.9, 4.2), (0.2, -0.86, 4.12), 0.1, "Elf_LeafGold",
         hint=(0, -1, 0), rows=4, thickness=0.03, rib=0.01)
    ico("clasp", 0.08, (0, -0.9, 4.12), "Elf_Teal_Neon", scale=(0.9, 0.7, 1.2))


def tunic():
    G = "Elf_Green"
    shell("body", [ring(2.1, 1.03, 0.54, 0.13), ring(3.2, 1.03, 0.54, 0.13), ring(3.9, 1.03, 0.54, 0.13),
                   ring(4.02, 1.0, 0.54, 0.15), ring(4.08, 0.84, 0.55, 0.2), ring(4.12, 0.68, 0.6, 0.28)],
          G, 0.05, inner="Elf_GreenDark")
    # Leaf-pointed skirt flaps, front and back, with a leaf-gold border.
    flap = [(-0.7, 2.3), (0.7, 2.3), (0.72, 1.62), (0.4, 1.42), (0.0, 1.2), (-0.4, 1.42), (-0.72, 1.62)]
    big = [(x * 1.07, 2.3 - (2.3 - z) * 1.07) for x, z in flap]
    outline("flapFront", flap, 0.04, -0.68, G)
    outline("borderFront", big, 0.04, -0.665, "Elf_LeafGold")
    outline("flapBack", flap, 0.04, 0.645, G)
    outline("borderBack", big, 0.04, 0.62, "Elf_LeafGold")
    box("placket", (0.07, 0.03, 1.3), (0, -0.6, 2.95), "Elf_LeafGold", bevel=0.01)
    for s in (1, -1):
        leaf("applique", (0.12 * s, -0.6, 2.6), (0.42 * s, -0.62, 2.7), (0.6 * s, -0.6, 3.05), 0.1,
             "Elf_LeafGold", hint=(0, -1, 0), rows=4, thickness=0.03, rib=0.01)
        box("hemTrim", (0.06, 0.03, 0.5), (0.9 * s, -0.6, 2.55), "Elf_Moss", bevel=0.01)


def pauldron(s):
    """Leaf-shaped light shoulder piece: deeply cupped leaf-gold shell under a silver leaf, a second
    smaller silver leaf layered on top (scale look), two moss leaves hanging at front and back."""
    p0, p1, p2 = (1.12 * s, 0, 4.32), (2.36 * s, 0, 4.64), (2.3 * s, 0, 3.32)
    hint = (0.6 * s, 0, 1)
    leaf("gold", p0, p1, p2, 0.7, "Elf_LeafGold", hint=hint, rows=6, cols=5, base=0.45, thickness=0.05, cup=0.26, cup_fade=0.8)
    leaf("silver", p0, p1, p2, 0.62, "Elf_Silver", hint=hint, rows=6, cols=5, base=0.45, thickness=0.04,
         cup=0.24, cup_fade=0.8, rib=0.04, lift=0.035, tip=0.96)
    leaf("lame", (1.7 * s, 0, 4.5), (2.38 * s, 0, 4.54), (2.38 * s, 0, 3.62), 0.42, "Elf_Silver", hint=hint,
         rows=5, cols=5, base=0.4, thickness=0.04, cup=0.14, cup_fade=0.8, rib=0.04, lift=0.08)
    for sy in (1, -1):
        leaf("under", (1.5 * s, 0.56 * sy, 4.14), (2.2 * s, 0.7 * sy, 4.06), (2.16 * s, 0.68 * sy, 3.5), 0.18,
             "Elf_Moss", hint=(0.3 * s, sy, 0.3), rows=4, base=0.3, thickness=0.04, cup=0.03, rib=0.02)
    ico("gem", 0.08, (1.4 * s, 0, 4.45), "Elf_Teal_Neon", scale=(1.0, 0.8, 0.6))


def bracer(s):
    x = 1.5 * s
    shell("cuff", [ring(2.36, 0.55, 0.55, 0.14, cx=x), ring(2.96, 0.58, 0.58, 0.15, cx=x)],
          "Elf_Bark", 0.05, inner="Elf_BarkDark")
    for z in (2.36, 2.88):
        shell("band", [ring(z, 0.6, 0.6, 0.16, cx=x), ring(z + 0.08, 0.61, 0.61, 0.16, cx=x)],
              "Elf_Silver", 0.03)
    leaf("leaf", (2.12 * s, 0, 2.42), (2.2 * s, 0, 2.72), (2.13 * s, 0, 3.06), 0.22, "Elf_LeafGold",
         hint=(s, 0, 0), rows=5, thickness=0.04, rib=0.03)
    ico("gem", 0.06, (2.21 * s, 0, 2.66), "Elf_Teal_Neon", scale=(0.6, 1.0, 1.2))


def belt():
    shell("band", [ring(2.15, 1.1, 0.61, 0.18, nc=3), ring(2.31, 1.1, 0.61, 0.18, nc=3)], "Elf_Bark", 0.04)
    leaf("buckle", (-0.28, -0.66, 2.23), (0, -0.74, 2.23), (0.28, -0.66, 2.23), 0.13, "Elf_LeafGold",
         hint=(0, -1, 0), rows=6, thickness=0.04, rib=0.02)
    ico("gem", 0.06, (0, -0.73, 2.23), "Elf_Teal_Neon", scale=(1.2, 0.6, 0.9))
    leaf("sash", (0.44, -0.69, 2.2), (0.52, -0.76, 1.86), (0.46, -0.76, 1.46), 0.12, "Elf_Moss",
         hint=(0, -1, 0), rows=6, base=0.35, thickness=0.03, rib=0.01)
    box("pouch", (0.3, 0.18, 0.3), (-0.66, -0.75, 2.04), "Elf_BarkDark", bevel=0.05)
    box("flap", (0.32, 0.2, 0.1), (-0.66, -0.76, 2.17), "Elf_Bark", bevel=0.03)


def quiver():
    centre, tilt = Vector((-0.3, 1.08, 3.2)), math.radians(-20)
    axis = Vector((math.sin(tilt), 0, math.cos(tilt)))
    cylinder("tube", 0.22, 1.5, tuple(centre), "Elf_Bark", verts=8, rot=(0, -20, 0), bevel=0.02)
    for t in (0.68, -0.68):
        cylinder("ring", 0.245, 0.07, tuple(centre + axis * t), "Elf_Silver", verts=8, rot=(0, -20, 0))
    leaf("leaf", tuple(centre + axis * -0.45 + Vector((0, 0.2, 0))), tuple(centre + Vector((0, 0.26, 0))),
         tuple(centre + axis * 0.45 + Vector((0, 0.2, 0))), 0.13, "Elf_LeafGold", hint=(0, 1, 0), rows=5,
         thickness=0.04, rib=0.02)
    for i, dx in enumerate((-0.09, 0.05, -0.02, 0.1)):
        base = centre + axis * 0.7 + Vector((dx, (i % 2) * 0.1 - 0.05, 0))
        tip = base + axis * 0.5
        box("shaft", (0.05, 0.05, 0.5), tuple((base + tip) / 2), "Elf_Silver", bevel=0.0, rot=(0, -20, 0))
        box("fletch", (0.03, 0.16, 0.22), tuple(tip - axis * 0.07), "Elf_Feather", bevel=0.0, rot=(0, -20, 0))
    # Strap over the right shoulder: front and back diagonals plus the bridge over the shoulder top.
    box("strapFront", (0.13, 0.05, 2.3), (0.025, -0.64, 3.15), "Elf_BarkDark", bevel=0.015, rot=(0, -42, 0))
    box("strapBack", (0.13, 0.04, 2.3), (0.025, 0.615, 3.15), "Elf_BarkDark", bevel=0.015, rot=(0, -42, 0))
    box("strapTop", (0.13, 1.3, 0.05), (-0.78, 0, 4.14), "Elf_BarkDark", bevel=0.015)


def boot(s):
    x = 0.5 * s
    box("foot", (1.08, 1.24, 0.31), (x, -0.08, 0.145), "Elf_Bark", bevel=0.08)
    leaf("toe", (x, -0.52, 0.36), (x, -0.8, 0.38), (x, -0.9, 0.2), 0.42, "Elf_BarkDark", hint=(0, -0.3, 1),
         rows=5, cols=3, base=0.45, thickness=0.05, cup=0.04)
    shell("shaft", [ring(0.3, 0.56, 0.56, 0.14, cx=x),
                    ring(1.02, 0.59, 0.59, 0.15, cx=x)], "Elf_Bark", 0.04, inner="Elf_BarkDark")
    shell("cuffTrim", [ring(0.96, 0.61, 0.61, 0.16, cx=x), ring(1.03, 0.61, 0.61, 0.16, cx=x)],
          "Elf_LeafGold", 0.03)
    leaf("shin", (x, -0.64, 0.55), (x, -0.7, 0.85), (x, -0.66, 1.2), 0.22, "Elf_Green", hint=(0, -1, 0),
         rows=5, base=0.3, thickness=0.04, cup=0.03, rib=0.02)
    ico("stud", 0.05, (x, -0.72, 0.7), "Elf_LeafGold", scale=(1, 0.6, 1))


# --------------------------------------------------------------------------- registry
# (id, name, attachment, builder, folder, replaces, max_triangles)
S, L = MAX_SMALL_TRIS, MAX_LARGE_TRIS
ACCESSORIES = [
    ("CHR-ELF-001", "Elf_Hair_Long", "HairAttachment", hair_long, "Hair", ["Hair"], L),
    ("CHR-ELF-002", "Elf_Ears", "FaceFrontAttachment", ears, "Faces", ["ElfEar"], S),
    ("CHR-ELF-003", "Elf_Circlet", "HatAttachment", circlet, "Accessories", ["Circlet"], S),
    ("CHR-ELF-004", "Elf_Cloak", "BodyBackAttachment", cloak, "Clothing", ["Cloak"], L),
    ("CHR-ELF-005", "Elf_Mantle", "NeckAttachment", mantle, "Clothing", [], S),
    ("CHR-ELF-006", "Elf_Tunic", "BodyFrontAttachment", tunic, "Clothing", [], L),
    ("CHR-ELF-007", "Elf_Pauldron_L", "LeftShoulderAttachment", lambda: pauldron(1), "Armor", ["ShoulderGuard"], S),
    ("CHR-ELF-008", "Elf_Pauldron_R", "RightShoulderAttachment", lambda: pauldron(-1), "Armor", ["ShoulderGuard"],
     S),
    ("CHR-ELF-009", "Elf_Bracer_L", "LeftGripAttachment", lambda: bracer(1), "Armor", [], S),
    ("CHR-ELF-010", "Elf_Bracer_R", "RightGripAttachment", lambda: bracer(-1), "Armor", [], S),
    ("CHR-ELF-011", "Elf_Belt", "WaistFrontAttachment", belt, "Accessories", ["Belt"], S),
    ("CHR-ELF-012", "Elf_Quiver", "BodyBackAttachment", quiver, "Accessories", [], S),
    ("CHR-ELF-013", "Elf_Boot_L", "LeftFootAttachment", lambda: boot(1), "Armor", [], S),
    ("CHR-ELF-014", "Elf_Boot_R", "RightFootAttachment", lambda: boot(-1), "Armor", [], S),
]
FOLDERS = ("Hair", "Faces", "Armor", "Clothing", "Accessories")
REPLACEABLE = ("Hair", "ElfEar", "Cloak", "ShoulderGuard", "Belt", "Circlet")

# Deliberate overlaps with the APPROXIMATE dummy in rest pose (studs of penetration allowed).
# Torso layers overlap the inner arm faces because blocky R15 arms touch the torso (as in the
# Human kit); ear roots sit inside the head; the inner boot walls overlap the other leg.
_ARMS = ("LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand")
BODY_ALLOW = {
    "Elf_Ears": {"Head": 0.16},
    "Elf_Tunic": {p: 0.1 for p in _ARMS},
    "Elf_Belt": {p: 0.16 for p in _ARMS},
    "Elf_Boot_L": {"RightLowerLeg": 0.12, "RightFoot": 0.12},
    "Elf_Boot_R": {"LeftLowerLeg": 0.12, "LeftFoot": 0.12},
    "Elf_Bracer_L": {"UpperTorso": 0.16, "LowerTorso": 0.16},
    "Elf_Bracer_R": {"UpperTorso": 0.16, "LowerTorso": 0.16},
}
BODY_TOLERANCE = 0.005


def members():
    return [a[1] for a in ACCESSORIES]


# --------------------------------------------------------------------------- QA
def _rounded_box_sdf(p, centre, size, radius):
    q = [abs(p[i] - centre[i]) - (size[i] / 2 - radius) for i in range(3)]
    outside = math.sqrt(sum(max(c, 0.0) ** 2 for c in q))
    return outside + min(max(q), 0.0) - radius


def body_clearance(name, obj, root):
    """Max penetration (studs) of vertices, edge midpoints and face centres into each dummy part."""
    origin = root.location / cc.STUD_M
    me = obj.data
    pts = [v.co for v in me.vertices]
    pts += [(me.vertices[e.vertices[0]].co + me.vertices[e.vertices[1]].co) / 2 for e in me.edges]
    pts += [p.center for p in me.polygons]
    result = {}
    for part, (centre, size) in cc.R15_PARTS.items():
        radius = 0.22 if part == "Head" else 0.05
        depth, count = 0.0, 0
        for co in pts:
            p = co / cc.STUD_M + origin
            d = -_rounded_box_sdf(p, centre, size, radius)
            if d > BODY_TOLERANCE:
                count += 1
                depth = max(depth, d)
        if count:
            result[part] = {"samples": count, "maxDepthStuds": round(depth, 3)}
    errors = []
    allow = BODY_ALLOW.get(name, {})
    for part, r in result.items():
        if r["maxDepthStuds"] > allow.get(part, BODY_TOLERANCE):
            errors.append(f"penetrates {part} by {r['maxDepthStuds']} studs ({r['samples']} samples)")
    return result, errors


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    library = bpy.data.collections.new(LIBRARY)
    scene.collection.children.link(library)
    dummy = cc.build_r15_dummy(scene.collection)
    results = []
    for aid, name, attachment, builder, folder, replaces, budget in ACCESSORIES:
        builder()
        root, obj = cc.assemble_accessory(library, name, attachment,
                                          meta={"id": aid, "sets": SET_NAME, "max_triangles": budget,
                                                "folder": folder, "replaces": ",".join(replaces)})
        results.append((aid, name, attachment, folder, replaces, budget, root, obj))
    scratch = bpy.data.collections.get("_build_scratch")
    if scratch is not None:
        if scratch.objects:
            raise RuntimeError("unassembled parts left over")
        bpy.data.collections.remove(scratch)
    return library, dummy, results


def qa(results):
    report = {"accessories": {}, "sets": {}, "errors": []}
    names = set()
    for aid, name, attachment, folder, replaces, budget, root, obj in results:
        r = cc.qa_mesh(obj, max_tris=budget)
        r["body_penetration"], body_errors = body_clearance(name, obj, root)
        r["errors"] = r["errors"] + body_errors
        if not name.startswith("Elf_") or name in names:
            r["errors"].append("name must be unique and start with Elf_")
        names.add(name)
        if folder not in FOLDERS or any(x not in REPLACEABLE for x in replaces):
            r["errors"].append("bad folder or replaces entry")
        report["accessories"][name] = r
        report["errors"] += [f"{name}: {e}" for e in r["errors"]]
    tris = sum(report["accessories"][n]["triangles"] for n in members())
    report["sets"][SET_NAME] = {"accessories": members(), "triangles": tris}
    if tris > MAX_SET_TRIS:
        report["errors"].append(f"{SET_NAME} set {tris} > {MAX_SET_TRIS}")
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        report["errors"].append("absolute paths stored")
    return report


def specs(results, report, specs_dir):
    acc_specs, sidecar = [], []
    for aid, name, attachment, folder, replaces, budget, root, obj in results:
        lo, hi = cc.local_bounds(obj)
        dims = hi - lo
        centre = (lo + hi) / 2
        handle = cc.blender_to_roblox(tuple(-c / cc.STUD_M for c in centre))
        acc_specs.append({
            "id": aid, "name": name, "attachment": attachment, "bodyPart": cc.R15_ATTACHMENTS[attachment][0],
            "folder": folder, "sets": [SET_NAME], "replaces": replaces, "maxTriangles": budget,
            "triangles": report["accessories"][name]["triangles"],
            "materials": report["accessories"][name]["material_names"],
            "dimensionsMeters": [round(d, 4) for d in dims],
            "dimensionsStuds": [round(d / cc.STUD_M, 3) for d in dims],
        })
        part, pos = cc.R15_ATTACHMENTS[attachment]
        pcentre = cc.R15_PARTS[part][0]
        body_local = cc.blender_to_roblox(tuple(pos[i] - pcentre[i] for i in range(3)))
        sidecar.append({
            "id": aid, "name": name, "attachment": attachment, "bodyPart": part,
            "meshOriginAtAttachment": True,
            "handleAttachmentPositionStuds": [round(v, 4) for v in handle],
            "approxBodyAttachmentPositionStuds": [round(v, 4) for v in body_local],
        })
    kit = {
        "id": KIT_ID,
        "category": "character-accessory-kit",
        "description": "Stage 2 Elf accessory kit 'Silberwacht' for the standard R15 avatar (rigid accessories, "
                       "flat colours). Static generator output, not production art; Studio fitting unverified.",
        "source": SOURCE_REL,
        "generator": "tools/gen/characters/elf.py",
        "provenance": "procedural (generated by the script above; concept boards used as style reference only, "
                      "not copied or embedded)",
        "race": "Elf",
        "world": "Silverwood",
        "units": {"blender": "metre", "studM": cc.STUD_M},
        "forwardAxisBlender": "-Y",
        "referenceRig": "approximate default blocky R15 (not measured in Studio)",
        "budgets": {"maxTrianglesSmallAccessory": MAX_SMALL_TRIS, "maxTrianglesLargeAccessory": MAX_LARGE_TRIS,
                    "maxTrianglesSet": MAX_SET_TRIS, "maxMaterialsPerAccessory": 6,
                    "note": "project targets, not verified Roblox limits"},
        "folderNote": "folder = ServerStorage.EldoriaAssets outfit folder (Hair/Faces/Armor/Clothing/Accessories); "
                      "replaces = procedural CreatureFactory parts this piece stands in for",
        "sets": {SET_NAME: {"accessories": members(), "triangles": report["sets"][SET_NAME]["triangles"]}},
        "accessories": acc_specs,
    }
    att = {
        "kit": KIT_ID,
        "units": "studs",
        "axes": "Roblox (character faces -Z, left = -X); converted from Blender (faces -Y, left = +X)",
        "assumptions": [
            "Body attachment positions are from an APPROXIMATE R15 block rig; check against the real rig in Studio.",
            "handleAttachmentPositionStuds assumes the 3D Importer centres the MeshPart on its bounding box "
            "and keeps the Blender front as Roblox front; verify after import.",
        ],
        "accessories": sidecar,
    }
    specs_dir = Path(specs_dir)
    cc.write_json(specs_dir / f"{KIT_ID}.json", kit)
    cc.write_json(specs_dir / f"{KIT_ID}-attachments.json", att)


def figure_bounds(names, dummy, offset):
    objs = list(dummy.objects) + [o for n in names for o in bpy.data.collections[f"ACC | {n}"].objects]
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        if o.type != "MESH":
            continue
        a, b = cc.bounds(o)
        for i in range(3):
            lo[i] = min(lo[i], a[i] + offset[i])
            hi[i] = max(hi[i], b[i] + offset[i])
    return lo, hi


def render(library, dummy, out_dir):
    scene = bpy.context.scene
    for lc in bpy.context.view_layer.layer_collection.children:
        lc.exclude = True

    def stage(figs, spacing):
        for o in [o for o in scene.collection.objects if o.name.startswith("FIG | ")]:
            bpy.data.objects.remove(o)
        lo = Vector((1e9, 1e9, 1e9))
        hi = Vector((-1e9, -1e9, -1e9))
        for i, (label, names) in enumerate(figs):
            tmp = bpy.data.collections.get(f"TMP | {label}") or bpy.data.collections.new(f"TMP | {label}")
            if dummy.name not in tmp.children:
                tmp.children.link(dummy)
            for n in names:
                c = bpy.data.collections[f"ACC | {n}"]
                if c.name not in tmp.children:
                    tmp.children.link(c)
            e = bpy.data.objects.new(f"FIG | {label}", None)
            e.instance_type = "COLLECTION"
            e.instance_collection = tmp
            off = Vector(((i - (len(figs) - 1) / 2) * spacing, 0, 0))
            e.location = off
            scene.collection.objects.link(e)
            a, b = figure_bounds(names, dummy, off)
            lo = Vector(tuple(min(lo[k], a[k]) for k in range(3)))
            hi = Vector(tuple(max(hi[k], b[k]) for k in range(3)))
        return lo, hi

    out = Path(out_dir)
    lo, hi = stage([(SET_NAME, members())], 0)
    files = cc.render_views(out, "silberwacht-", lo, hi)
    no_back = [n for n in members() if n not in ("Elf_Cloak", "Elf_Quiver")]
    figs = [("bare", []), ("full", members()), ("noCloak", no_back)]
    lo, hi = stage(figs, 1.6)
    files += cc.render_views(out, "lineup-", lo, hi, views=("front", "three-quarter", "back"),
                             resolution=(1600, 640), margin=1.06)
    head = ["Elf_Hair_Long", "Elf_Ears", "Elf_Circlet", "Elf_Mantle"]
    lo, hi = stage([("head", head)], 0)
    lo.z = 3.4 * cc.STUD_M
    files += cc.render_views(out, "head-", lo, hi, margin=1.1)
    return files


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="elf.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--export", default=None)
    p.add_argument("--report", default=None, help="QA report JSON path")
    p.add_argument("--no-save", action="store_true", help="QA (and renders) only; write no .blend or specs")
    return p.parse_args(argv)


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    if out.exists() and not args.no_save:
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    library, dummy, results = build()
    report = qa(results)
    for name, r in report["accessories"].items():
        print(f"QA {name:16s} tris={r['triangles']:4d} mats={r['materials']} body={r['body_penetration']} "
              f"errors={r['errors']}")
    for s, v in report["sets"].items():
        print(f"SET {s:12s} tris={v['triangles']}")
    if args.report:
        cc.write_json(args.report, report)
    if args.render and args.no_save:
        for f in render(library, dummy, args.render):
            print("RENDER", f)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    if args.no_save:
        return
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    specs(results, report, args.specs)
    if args.export:
        for r in results:
            print("EXPORT", cc.export_fbx(r[6], args.export))
    if args.render:
        for f in render(library, dummy, args.render):
            print("RENDER", f)


main()
