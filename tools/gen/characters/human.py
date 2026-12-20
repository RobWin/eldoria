"""Stage 1: Human accessory kit for the standard R15 avatar (Eldoria, Greenvale).

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/characters/human.py -- \
    [--out assets/source/eldoria-characters-human-v2.blend] [--specs assets/specs] \
    [--render assets/previews/characters-human-v2] [--export assets/export/characters-human-v2]

Builds rigid accessories (hair, shoulder plates, tabard, ...) fitted to an
APPROXIMATE R15 reference dummy, joins each accessory into one mesh with its
origin at the standard R15 attachment, runs static QA, saves the .blend (refuses
to overwrite), writes the kit spec + attachment sidecar, and optionally renders
previews and exports one FBX per accessory. Deterministic; no randomness.
Rigging, layered-clothing cages and Studio fitting are NOT covered here.
"""
import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
from chars_common import (box, cloth_panel, cylinder, ico, loft, outline_plate, torus)  # noqa: E402

KIT_ID = "characters-human-v2"
REPO = HERE.parents[2]
SOURCE_REL = "assets/source/eldoria-characters-human-v2.blend"
LIBRARY = "Eldoria | Menschen"
MAX_ACCESSORY_TRIS = 800
MAX_KRIEGER_TRIS = 6000


def spike(name, base, tip, radius, mat, verts=5, flat=1.0, radius_top=0.0):
    """Cone from base to tip (studs), e.g. hair locks."""
    b, t = Vector(base), Vector(tip)
    d = t - b
    rot = d.to_track_quat("Z", "Y").to_euler()
    cylinder(name, radius, d.length, tuple((b + t) / 2), mat, verts=verts,
             rot=tuple(math.degrees(a) for a in rot), radius_top=radius_top, scale_xy=(1.0, flat))


# --------------------------------------------------------------------------- hair (3 styles)
def hair_swept():
    H = "Hair_Brown"
    box("cap", (1.36, 1.38, 0.44), (0, 0.03, 5.17), H, bevel=0.17, segments=2)
    box("back", (1.34, 0.34, 1.0), (0, 0.5, 4.74), H, bevel=0.14, segments=2, top_scale=(1.0, 1.15))
    for s in (1, -1):
        box("side", (0.12, 0.8, 0.5), (0.64 * s, 0.14, 4.98), H, bevel=0.05, top_scale=(1.0, 1.1))
        spike("sidelock", (0.66 * s, -0.18, 5.0), (0.68 * s, -0.3, 4.55), 0.15, H, flat=0.6)
    # Voluminous pompadour swept up and towards the character's right (-X), few soft tips.
    box("pomp", (1.24, 0.6, 0.42), (0.04, -0.36, 5.38), H, bevel=0.17, segments=2, rot=(-14, 0, 6),
        top_scale=(0.9, 0.8))
    box("crown", (1.1, 0.8, 0.3), (-0.04, 0.2, 5.4), H, bevel=0.13, segments=2, rot=(10, 0, 0))
    for i, x in enumerate((0.42, 0.12, -0.18)):
        spike("tip", (x, -0.42, 5.42), (x - 0.42, -0.36 + 0.12 * i, 5.76 - 0.06 * i), 0.22, H,
              verts=6, flat=0.55)
    spike("tip", (-0.32, 0.1, 5.42), (-0.62, 0.42, 5.6), 0.2, H, verts=6, flat=0.55)


def hair_short():
    H = "Hair_Brown"
    box("cap", (1.32, 1.34, 0.34), (0, 0.03, 5.14), H, bevel=0.14, segments=2)
    box("back", (1.3, 0.28, 0.8), (0, 0.5, 4.78), H, bevel=0.08)
    for s in (1, -1):
        box("side", (0.14, 0.8, 0.5), (0.64 * s, 0.1, 4.94), H, bevel=0.05)
    for x in (0.3, 0.05, -0.2):
        spike("fringe", (x, -0.46, 5.2), (x - 0.12, -0.72, 5.1), 0.15, H, flat=0.6)


def hair_braid():
    H = "Hair_Honey"
    box("cap", (1.36, 1.38, 0.44), (0, 0.03, 5.17), H, bevel=0.17, segments=2)
    for s in (1, -1):
        box("curtain", (0.16, 0.95, 1.1), (0.66 * s, 0.12, 4.66), H, bevel=0.06, top_scale=(1.0, 1.0))
    box("back", (1.34, 0.34, 1.4), (0, 0.52, 4.5), H, bevel=0.1)
    spike("fringe", (0.05, -0.5, 5.22), (0.55, -0.62, 5.0), 0.2, H, flat=0.6)
    spike("fringe", (-0.1, -0.5, 5.22), (-0.5, -0.64, 5.02), 0.18, H, flat=0.6)
    # Braid over the left shoulder, in front of the chest.
    start, end = Vector((0.62, -0.52, 4.12)), Vector((0.68, -0.8, 3.05))
    n = 6
    for i in range(n):
        p = start.lerp(end, (i + 0.5) / n)
        box("braid", (0.3, 0.24, 0.25), tuple(p), H, bevel=0.08, rot=(0, 18 if i % 2 else -18, 0))
    box("tie", (0.2, 0.2, 0.1), tuple(end + Vector((0, 0, -0.06))), "Leather_Dark", bevel=0.03)
    spike("tip", tuple(end + Vector((0, 0, -0.1))), tuple(end + Vector((0.02, -0.02, -0.4))), 0.12, H)


def brows_stern():
    for s in (1, -1):
        # inner ends lower: determined look as on the board
        box("brow", (0.34, 0.06, 0.09), (0.24 * s, -0.625, 4.84), "Brow_Dark", bevel=0.025,
            rot=(0, -14 * s, 0))


# --------------------------------------------------------------------------- Krieger armour
def shoulder_plate(s):
    """Layered pauldron: closed dome over the arm top plus two telescoping lames, brass edges."""
    cx = 1.56 * s
    seg, ex = 12, 3.2
    dome = [(0.8, 0.8, 3.78, cx), (0.75, 0.76, 4.12, cx), (0.48, 0.5, 4.4, cx),
            (0.16, 0.18, 4.48, cx)]
    loft("dome", dome, "Steel", segments=seg, exponent=ex, cap_top=True, thickness=0.1)
    loft("trim1", [(0.83, 0.83, 3.74, cx), (0.83, 0.83, 3.83, cx)], "Brass", segments=seg, exponent=ex,
         thickness=0.05)
    loft("lame2", [(0.74, 0.74, 3.5, cx), (0.75, 0.75, 3.8, cx)], "Steel", segments=seg, exponent=ex,
         thickness=0.09)
    loft("trim2", [(0.77, 0.77, 3.46, cx), (0.77, 0.77, 3.54, cx)], "Brass", segments=seg, exponent=ex,
         thickness=0.05)
    loft("lame3", [(0.68, 0.68, 3.26, cx), (0.69, 0.69, 3.52, cx)], "Steel", segments=seg, exponent=ex,
         thickness=0.08)
    loft("trim3", [(0.71, 0.71, 3.22, cx), (0.71, 0.71, 3.3, cx)], "Brass", segments=seg, exponent=ex,
         thickness=0.05)
    loft("ridge", [(0.06, 0.62, 4.36, cx), (0.06, 0.66, 4.5, cx)], "Brass", segments=8, exponent=4.0,
         cap_top=True, cap_bottom=True)
    for th in (-45, 0, 45):
        t = math.radians(th)
        r = 0.88  # outer dome surface (0.79 + thickness), superellipse exponent ex
        px = r * abs(math.cos(t)) ** (2 / ex)
        py = math.copysign(r * abs(math.sin(t)) ** (2 / ex), t)
        cylinder("rivet", 0.06, 0.08, (cx + s * px, py, 4.02), "Brass",
                 verts=6, rot=(0, 90 * s, th * s))


def chest_plate():
    box("shell", (2.06, 1.18, 1.56), (0, 0, 3.2), "Steel", bevel=0.14, segments=2)
    for s in (1, -1):
        box("pec", (0.46, 0.12, 0.72), (0.76 * s, -0.6, 3.44), "Steel", bevel=0.05, rot=(0, 0, 8 * s))
        box("pecTrim", (0.48, 0.15, 0.07), (0.76 * s, -0.61, 3.07), "Brass", bevel=0.025, rot=(0, 0, 8 * s))
    box("bandLow", (2.1, 1.22, 0.09), (0, 0, 2.45), "Brass", bevel=0.03)
    box("bandTop", (2.1, 1.22, 0.07), (0, 0, 3.95), "Brass", bevel=0.025)
    box("backRidge", (0.32, 0.1, 1.2), (0, 0.6, 3.25), "Steel", bevel=0.04)


def tabard():
    for sy in (-1, 1):
        box("border", (1.4, 0.05, 2.62), (0, 0.615 * sy, 2.55), "Brass", bevel=0.02, top_scale=(0.86, 1))
        box("panel", (1.3, 0.06, 2.56), (0, 0.645 * sy, 2.58), "Cloth_Blue", bevel=0.025,
            top_scale=(0.87, 1))
    # Lion crest relief (gold): mane star with ears, raised face, dark eyes and mouth line.
    cz, k = 3.08, 1.3  # crest centre and scale
    mane = []
    for i in range(18):
        a = 2 * math.pi * i / 18
        r = 0.34 if i % 2 == 0 else 0.26
        if i in (2, 16):  # ears near the top
            r = 0.41
        if i in (8, 9, 10):  # beard point at the bottom
            r = 0.4 if i == 9 else 0.3
        mane.append((k * r * math.sin(a), k * r * math.cos(a)))
    outline_plate("mane", mane, 0.05, (0, -0.72, cz), "Brass")
    face = [(-0.17, 0.13), (0.17, 0.13), (0.21, 0.0), (0.13, -0.19), (0.0, -0.26), (-0.13, -0.19), (-0.21, 0.0)]
    outline_plate("face", [(k * x, k * z) for x, z in face], 0.04, (0, -0.755, cz), "Brass", bevel=0.012)
    for s in (1, -1):
        box("eye", (0.11, 0.02, 0.05), (0.1 * s, -0.762, cz + 0.05), "Cloth_BlueDark", bevel=0.005,
            rot=(0, -15 * s, 0))
    box("nose", (0.13, 0.03, 0.1), (0, -0.765, cz - 0.1), "Brass", bevel=0.015)
    box("mouth", (0.18, 0.02, 0.035), (0, -0.762, cz - 0.22), "Cloth_BlueDark", bevel=0.005)


def cape():
    cloth_panel("cape", 1.95, 2.6, 3.45, (0, 0.74, 3.97), "Cloth_Blue", cols=8, rows=5, fold=0.07, curve=0.12,
                thickness=0.05, inner_material="Cloth_BlueDark", flare_back=0.25)
    cylinder("collar", 0.11, 1.9, (0, 0.7, 3.97), "Cloth_BlueDark", verts=6, rot=(0, 90, 0))


def scarf():
    torus("ring", 0.84, 0.8, 0.19, (0, 0, 4.07), "Cloth_Blue", major_segments=10, minor_segments=5,
          minor_scale_z=0.9)
    torus("cowl", 1.0, 0.86, 0.15, (0, 0, 3.93), "Cloth_Blue", major_segments=12, minor_segments=4,
          minor_scale_z=0.6)
    box("drape", (0.46, 0.12, 0.62), (-0.3, -0.86, 3.68), "Cloth_Blue", bevel=0.05, top_scale=(1.15, 1),
        rot=(-8, 0, 6))
    box("drapeFold", (0.3, 0.1, 0.4), (-0.12, -0.9, 3.78), "Cloth_BlueDark", bevel=0.04, rot=(-10, 0, -10))


def belt(depth=1.44, width=2.08, z=2.2):
    box("band", (width, depth, 0.28), (0, 0, z), "Leather", bevel=0.05)
    box("buckle", (0.44, 0.08, 0.38), (0, -depth / 2 - 0.03, z), "Brass", bevel=0.04)
    box("inset", (0.22, 0.04, 0.18), (0, -depth / 2 - 0.07, z), "Leather_Dark", bevel=0.02)
    for x in (0.5, 0.8, -0.5, -0.8):
        box("stud", (0.1, 0.05, 0.1), (x, -depth / 2 - 0.01, z), "Brass", bevel=0.02, rot=(0, 45, 0))


def tassets():
    """Steel thigh plates hanging from the belt beside the tabard."""
    for s in (1, -1):
        for z, w, dy in ((1.84, 0.46, 0.0), (1.52, 0.42, -0.03)):
            box("plate", (w, 0.1, 0.34), (0.93 * s, -0.6 + dy, z), "Steel", bevel=0.04, rot=(-6, 0, 14 * s))
            box("trim", (w + 0.02, 0.12, 0.06), (0.93 * s, -0.6 + dy - 0.01, z - 0.16), "Brass", bevel=0.02,
                rot=(-6, 0, 14 * s))
        box("strap", (0.12, 0.06, 0.22), (0.9 * s, -0.6, 2.0), "Leather_Dark", bevel=0.015)


def bracer(s, metal=True):
    x = 1.52 * s
    main, band = ("Steel", "Brass") if metal else ("Leather", "Leather_Dark")
    box("cuff", (1.1, 1.1, 0.66), (x, 0, 2.62), main, bevel=0.08)
    for z in (2.95, 2.3):
        box("band", (1.14, 1.14, 0.07), (x, 0, z), band, bevel=0.025)
    if metal:
        box("plate", (0.08, 0.7, 0.46), (2.09 * s, 0, 2.62), "Steel", bevel=0.03)
        ico("stud", 0.09, (2.14 * s, 0, 2.62), "Brass", scale=(0.7, 1.0, 1.3))
        box("gauntlet", (1.08, 1.1, 0.34), (x, 0, 2.12), "Steel", bevel=0.08)
    else:
        box("glove", (1.06, 1.08, 0.32), (x, 0, 2.13), "Leather_Dark", bevel=0.08)


def boot(s, metal=True):
    x = 0.5 * s
    box("foot", (1.1, 1.26, 0.36), (x, -0.09, 0.17), "Leather_Dark", bevel=0.07)
    if metal:
        box("toecap", (1.0, 0.3, 0.26), (x, -0.62, 0.2), "Steel", bevel=0.06)
        box("greave", (1.1, 1.1, 0.66), (x, 0, 0.67), "Steel", bevel=0.08)
        box("trim", (1.14, 1.14, 0.07), (x, 0, 1.0), "Brass", bevel=0.025)
        box("knee", (0.62, 0.22, 0.42), (x, -0.6, 1.07), "Steel", bevel=0.08, rot=(-10, 0, 0))
        ico("rivet", 0.08, (x, -0.72, 1.07), "Brass", scale=(1, 0.7, 1))
    else:
        box("shaft", (1.08, 1.08, 0.6), (x, 0, 0.64), "Leather", bevel=0.07)
        box("cuff", (1.14, 1.14, 0.14), (x, 0, 0.96), "Leather_Dark", bevel=0.04)
        box("strap", (1.12, 1.12, 0.06), (x, 0, 0.45), "Leather_Dark", bevel=0.02)
        box("buckle", (0.14, 0.06, 0.12), (x, -0.57, 0.45), "Brass", bevel=0.02)


# --------------------------------------------------------------------------- class swaps
def hood_ranger():
    rings = [(0.74, 0.76, 4.02, 0, 0.05), (0.77, 0.8, 4.6, 0, 0.07), (0.74, 0.79, 5.1, 0, 0.09),
             (0.52, 0.6, 5.42, 0, 0.14), (0.14, 0.2, 5.56, 0, 0.24)]
    loft("hood", rings, "Cloth_Green", segments=12, exponent=3.0, cap_top=True, thickness=0.07,
         inner_material="Cloth_GreenDark",
         delete=lambda c: c.y < -0.3 and 4.0 < c.z < 5.15 and abs(c.x) < 0.55)
    spike("tip", (0, 0.5, 5.35), (0, 0.95, 5.0), 0.2, "Cloth_Green", verts=6, flat=0.7)


def mantle_ranger():
    """Short capelet over chest and shoulder line plus a hanging back cloak; arms stay free."""
    rings = [(1.08, 0.72, 3.45), (1.06, 0.68, 3.95), (0.92, 0.66, 4.18), (0.74, 0.68, 4.28)]
    loft("capelet", rings, "Cloth_Green", segments=16, exponent=6.0, thickness=0.06,
         inner_material="Cloth_GreenDark")
    cloth_panel("cloak", 1.9, 2.5, 3.1, (0, 0.8, 3.95), "Cloth_Green", cols=8, rows=4, fold=0.07, curve=0.1,
                thickness=0.05, inner_material="Cloth_GreenDark", flare_back=0.2)
    ico("clasp", 0.1, (0, -0.79, 4.1), "Brass", scale=(1, 0.6, 1))


def jerkin_leather():
    box("body", (2.06, 1.16, 1.58), (0, 0, 3.2), "Leather", bevel=0.12, segments=2)
    loft("skirt", [(1.16, 0.7, 1.4), (1.1, 0.64, 2.0), (1.06, 0.6, 2.44)], "Leather", segments=16,
         exponent=6.0, thickness=0.06, inner_material="Leather_Dark")
    for a in (32, -32):
        box("strap", (0.14, 0.06, 1.9), (0, -0.6, 3.2), "Leather_Dark", bevel=0.02, rot=(0, a, 0))
    ico("ring", 0.1, (0, -0.65, 3.2), "Brass", scale=(1, 0.6, 1))


def quiver():
    centre, tilt = Vector((0.35, 1.12, 3.3)), math.radians(20)
    axis = Vector((math.sin(tilt), 0, math.cos(tilt)))
    cylinder("tube", 0.24, 1.5, tuple(centre), "Leather", verts=8, rot=(0, 20, 0), bevel=0.03)
    for t in (0.68, -0.68):
        cylinder("ring", 0.265, 0.07, tuple(centre + axis * t), "Brass", verts=8, rot=(0, 20, 0))
    for i, dx in enumerate((-0.1, 0.06, -0.02, 0.12)):
        base = centre + axis * 0.7 + Vector((dx, (i % 2) * 0.1 - 0.05, 0))
        tip = base + axis * 0.45
        box("shaft", (0.05, 0.05, 0.45), tuple((base + tip) / 2), "Wood", bevel=0.0, rot=(0, 20, 0))
        box("fletch", (0.03, 0.16, 0.2), tuple(tip - axis * 0.06), "Feather", bevel=0.0, rot=(0, 20, 0))
    for y in (-0.62, 0.62):
        box("strap", (0.14, 0.05, 2.3), (0, y, 3.15), "Leather_Dark", bevel=0.02, rot=(0, -38, 0))


def robe_mage():
    rings = [(1.38, 0.86, 0.36), (1.22, 0.74, 1.4), (1.08, 0.62, 2.4), (1.07, 0.61, 3.6), (1.0, 0.6, 4.02)]
    loft("robe", rings, "Cloth_Blue", segments=16, exponent=5.0, cap_top=True, thickness=0.06,
         inner_material="Cloth_BlueDark")
    box("trimUp", (0.24, 0.05, 1.62), (0, -0.64, 3.21), "Brass", bevel=0.015)
    box("trimLow", (0.24, 0.05, 2.06), (0, -0.765, 1.38), "Brass", bevel=0.015, rot=(-6.7, 0, 0))
    loft("hem", [(1.42, 0.9, 0.34), (1.39, 0.87, 0.5)], "Brass", segments=16, exponent=5.0, thickness=0.03)
    loft("collar", [(0.76, 0.68, 3.98), (0.84, 0.76, 4.36)], "Cloth_BlueDark", segments=12, exponent=3.0,
         thickness=0.06)


def hat_mage():
    cylinder("brim", 1.05, 0.08, (0, 0, 5.05), "Cloth_Blue", verts=14, bevel=0.03)
    rings = [(0.74, 0.74, 5.06), (0.66, 0.66, 5.5), (0.42, 0.44, 5.95, 0, 0.06), (0.18, 0.2, 6.3, 0, 0.22),
             (0.03, 0.03, 6.48, 0, 0.42)]
    loft("crown", rings, "Cloth_Blue", segments=10, exponent=2.2, cap_top=True, cap_bottom=True)
    loft("band", [(0.76, 0.76, 5.08), (0.72, 0.72, 5.24)], "Brass", segments=10, exponent=2.2, thickness=0.04)
    ico("gem", 0.1, (0, -0.8, 5.16), "Arcane_Neon", scale=(0.8, 0.6, 1.2))


def pouch_mage():
    belt(depth=1.48, width=2.34, z=2.25)
    box("pouch", (0.38, 0.26, 0.4), (0.62, -0.84, 2.03), "Leather", bevel=0.06)
    box("flap", (0.4, 0.29, 0.14), (0.62, -0.85, 2.21), "Leather_Dark", bevel=0.04)
    ico("button", 0.05, (0.62, -1.0, 2.16), "Brass")


def apron_smith():
    box("apron", (1.6, 0.07, 2.6), (0, -0.545, 2.4), "Leather_Dark", bevel=0.04, top_scale=(0.75, 1))
    for s in (1, -1):
        box("neckStrap", (0.12, 0.06, 0.34), (0.5 * s, -0.53, 3.86), "Leather", bevel=0.015)
        box("shoulderStrap", (0.12, 1.06, 0.05), (0.5 * s, 0, 4.03), "Leather", bevel=0.015)
        ico("rivet", 0.05, (0.56 * s, -0.59, 3.66), "Brass")
    box("tie", (2.04, 1.1, 0.08), (0, 0, 2.3), "Leather", bevel=0.02)
    box("pocket", (0.6, 0.06, 0.35), (0.2, -0.595, 1.9), "Leather", bevel=0.02)


def goggles_smith():
    loft("band", [(0.7, 0.7, 4.94), (0.7, 0.7, 5.06)], "Leather_Dark", segments=12, exponent=4.0, thickness=0.04)
    for s in (1, -1):
        cylinder("rim", 0.17, 0.12, (0.25 * s, -0.75, 5.0), "Brass", verts=8, rot=(90, 0, 0))
        cylinder("lens", 0.12, 0.04, (0.25 * s, -0.82, 5.0), "Glass_Teal", verts=8, rot=(90, 0, 0))
    box("bridge", (0.18, 0.06, 0.05), (0, -0.76, 5.0), "Brass", bevel=0.01)


def toolbelt_builder():
    belt()
    box("pouchL", (0.36, 0.24, 0.4), (0.62, -0.84, 2.02), "Leather_Dark", bevel=0.05)
    box("pouchR", (0.3, 0.22, 0.34), (-0.72, -0.82, 2.05), "Leather_Dark", bevel=0.05)
    box("handle", (0.08, 0.08, 0.75), (-0.35, -0.84, 1.9), "Wood", bevel=0.02, rot=(0, 8, 0))
    box("head", (0.34, 0.13, 0.13), (-0.3, -0.84, 2.28), "Steel", bevel=0.03)
    box("squareA", (0.06, 0.04, 0.5), (0.3, -0.78, 1.85), "Brass", bevel=0.0)
    box("squareB", (0.3, 0.04, 0.06), (0.42, -0.78, 1.63), "Brass", bevel=0.0)


def cap_builder():
    rings = [(0.74, 0.74, 4.98), (0.75, 0.74, 5.22), (0.56, 0.56, 5.44), (0.18, 0.18, 5.52)]
    loft("crown", rings, "Cloth_Ochre", segments=12, exponent=2.5, cap_top=True, thickness=0.05,
         inner_material="Leather_Dark")
    box("visor", (0.95, 0.5, 0.05), (0, -0.88, 5.0), "Leather_Dark", bevel=0.02, rot=(8, 0, 0))
    ico("button", 0.06, (0, 0, 5.56), "Brass", scale=(1, 1, 0.6))


# --------------------------------------------------------------------------- registry
# (id, name, attachment, builder, sets)
ACCESSORIES = [
    ("CHR-HUM-001", "Hair_Swept", "HairAttachment", hair_swept, ["Krieger"]),
    ("CHR-HUM-002", "Hair_Short", "HairAttachment", hair_short, ["Schmied"]),
    ("CHR-HUM-003", "Hair_Braid", "HairAttachment", hair_braid, ["Magier", "Baumeister"]),
    ("CHR-HUM-004", "Brows_Stern", "FaceFrontAttachment", brows_stern, ["Krieger", "Waldlaeufer", "Schmied"]),
    ("CHR-HUM-005", "ShoulderPlate_L", "LeftShoulderAttachment", lambda: shoulder_plate(1), ["Krieger"]),
    ("CHR-HUM-006", "ShoulderPlate_R", "RightShoulderAttachment", lambda: shoulder_plate(-1), ["Krieger"]),
    ("CHR-HUM-007", "ChestPlate", "BodyFrontAttachment", chest_plate, ["Krieger"]),
    ("CHR-HUM-008", "Tabard", "BodyFrontAttachment", tabard, ["Krieger"]),
    ("CHR-HUM-009", "Cape", "BodyBackAttachment", cape, ["Krieger", "Magier"]),
    ("CHR-HUM-010", "Scarf", "NeckAttachment", scarf, ["Krieger"]),
    ("CHR-HUM-011", "Belt", "WaistFrontAttachment", belt, ["Krieger", "Waldlaeufer"]),
    ("CHR-HUM-012", "Bracer_L", "LeftGripAttachment", lambda: bracer(1), ["Krieger"]),
    ("CHR-HUM-013", "Bracer_R", "RightGripAttachment", lambda: bracer(-1), ["Krieger"]),
    ("CHR-HUM-014", "Boot_L", "LeftFootAttachment", lambda: boot(1), ["Krieger"]),
    ("CHR-HUM-015", "Boot_R", "RightFootAttachment", lambda: boot(-1), ["Krieger"]),
    ("CHR-HUM-016", "BracerLeather_L", "LeftGripAttachment", lambda: bracer(1, False),
     ["Waldlaeufer", "Schmied", "Baumeister"]),
    ("CHR-HUM-017", "BracerLeather_R", "RightGripAttachment", lambda: bracer(-1, False),
     ["Waldlaeufer", "Schmied", "Baumeister"]),
    ("CHR-HUM-018", "BootLeather_L", "LeftFootAttachment", lambda: boot(1, False),
     ["Waldlaeufer", "Schmied", "Baumeister"]),
    ("CHR-HUM-019", "BootLeather_R", "RightFootAttachment", lambda: boot(-1, False),
     ["Waldlaeufer", "Schmied", "Baumeister"]),
    ("CHR-HUM-020", "Hood_Ranger", "HairAttachment", hood_ranger, ["Waldlaeufer"]),
    ("CHR-HUM-021", "Mantle_Ranger", "NeckAttachment", mantle_ranger, ["Waldlaeufer"]),
    ("CHR-HUM-022", "Jerkin_Leather", "BodyFrontAttachment", jerkin_leather, ["Waldlaeufer", "Baumeister"]),
    ("CHR-HUM-023", "Quiver", "BodyBackAttachment", quiver, ["Waldlaeufer"]),
    ("CHR-HUM-024", "Robe_Mage", "BodyFrontAttachment", robe_mage, ["Magier"]),
    ("CHR-HUM-025", "Hat_Mage", "HatAttachment", hat_mage, ["Magier"]),
    ("CHR-HUM-026", "BeltPouch_Mage", "WaistFrontAttachment", pouch_mage, ["Magier"]),
    ("CHR-HUM-027", "Apron_Smith", "BodyFrontAttachment", apron_smith, ["Schmied"]),
    ("CHR-HUM-028", "Goggles_Smith", "HatAttachment", goggles_smith, ["Schmied"]),
    ("CHR-HUM-029", "ToolBelt_Builder", "WaistFrontAttachment", toolbelt_builder, ["Baumeister"]),
    ("CHR-HUM-030", "Cap_Builder", "HatAttachment", cap_builder, ["Baumeister"]),
    ("CHR-HUM-031", "Tassets", "WaistFrontAttachment", tassets, ["Krieger"]),
]
SETS = ["Krieger", "Waldlaeufer", "Magier", "Schmied", "Baumeister"]


def members(set_name):
    return [a[1] for a in ACCESSORIES if set_name in a[4]]


# --------------------------------------------------------------------------- main
def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="human.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--export", default=None)
    p.add_argument("--report", default=None, help="QA report JSON path")
    return p.parse_args(argv)


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"  # factory default '/tmp/' would be an absolute path
    library = bpy.data.collections.new(LIBRARY)
    scene.collection.children.link(library)
    dummy = cc.build_r15_dummy(scene.collection)
    results = []
    for aid, name, attachment, builder, sets in ACCESSORIES:
        builder()
        root, obj = cc.assemble_accessory(library, name, attachment,
                                          meta={"id": aid, "sets": ",".join(sets),
                                                "max_triangles": MAX_ACCESSORY_TRIS})
        results.append((aid, name, attachment, sets, root, obj))
    scratch = bpy.data.collections.get("_build_scratch")
    if scratch is not None:
        if scratch.objects:
            raise RuntimeError("unassembled parts left over")
        bpy.data.collections.remove(scratch)
    return library, dummy, results


def qa(results):
    report = {"accessories": {}, "sets": {}, "errors": []}
    for aid, name, attachment, sets, root, obj in results:
        r = cc.qa_mesh(obj, max_tris=MAX_ACCESSORY_TRIS)
        report["accessories"][name] = r
        report["errors"] += [f"{name}: {e}" for e in r["errors"]]
    for s in SETS:
        tris = sum(report["accessories"][n]["triangles"] for n in members(s))
        report["sets"][s] = {"accessories": members(s), "triangles": tris}
    if report["sets"]["Krieger"]["triangles"] > MAX_KRIEGER_TRIS:
        report["errors"].append(f"Krieger set {report['sets']['Krieger']['triangles']} > {MAX_KRIEGER_TRIS}")
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        report["errors"].append("absolute paths stored")
    return report


def specs(results, report, specs_dir):
    acc_specs, sidecar = [], []
    for aid, name, attachment, sets, root, obj in results:
        lo, hi = cc.local_bounds(obj)
        dims = hi - lo
        centre = (lo + hi) / 2
        handle = cc.blender_to_roblox(tuple(-c / cc.STUD_M for c in centre))
        acc_specs.append({
            "id": aid, "name": name, "attachment": attachment, "bodyPart": cc.R15_ATTACHMENTS[attachment][0],
            "sets": sets, "maxTriangles": MAX_ACCESSORY_TRIS,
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
        "description": "Stage 1 Human accessory kit for the standard R15 avatar (rigid accessories, flat colours). "
                       "Static generator output, not production art; Studio fitting unverified.",
        "source": SOURCE_REL,
        "generator": "tools/gen/characters/human.py",
        "provenance": "procedural (generated by the script above; concept boards used as style reference only, "
                      "not copied or embedded)",
        "race": "Human",
        "world": "Greenvale",
        "units": {"blender": "metre", "studM": cc.STUD_M},
        "forwardAxisBlender": "-Y",
        "referenceRig": "approximate default blocky R15 (not measured in Studio)",
        "budgets": {"maxTrianglesPerAccessory": MAX_ACCESSORY_TRIS, "maxTrianglesKriegerSet": MAX_KRIEGER_TRIS,
                    "maxMaterialsPerAccessory": 6, "note": "project targets, not verified Roblox limits"},
        "sets": {s: {"accessories": members(s), "triangles": report["sets"][s]["triangles"]} for s in SETS},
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
    lo, hi = stage([("Krieger", members("Krieger"))], 0)
    files = cc.render_views(out, "krieger-", lo, hi)
    figs = [(s, members(s)) for s in SETS]
    lo, hi = stage(figs, 1.45)
    files += cc.render_views(out, "lineup-", lo, hi, views=("front", "three-quarter", "back"),
                             resolution=(1600, 640), margin=1.06)
    hair = [("swept", ["Hair_Swept", "Brows_Stern"]), ("short", ["Hair_Short", "Brows_Stern"]),
            ("braid", ["Hair_Braid"])]
    lo, hi = stage(hair, 1.0)
    lo.z = 3.7 * cc.STUD_M
    files += cc.render_views(out, "hair-", lo, hi, views=("front", "three-quarter", "back"),
                             resolution=(1200, 560), margin=1.1)
    return files


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    library, dummy, results = build()
    report = qa(results)
    for name, r in report["accessories"].items():
        print(f"QA {name:18s} tris={r['triangles']:4d} mats={r['materials']} errors={r['errors']}")
    for s, v in report["sets"].items():
        print(f"SET {s:12s} tris={v['triangles']}")
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    # Hide non-Krieger accessories in the viewport of the saved file (fitting view = Krieger).
    krieger = set(members("Krieger"))
    lib_layer = cc._layer_collection(bpy.context.view_layer.layer_collection, library.name)
    for child in lib_layer.children:
        child.hide_viewport = child.collection.name.split(" | ", 1)[-1] not in krieger
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    specs(results, report, args.specs)
    if args.export:
        for _, name, _, _, root, _ in results:
            print("EXPORT", cc.export_fbx(root, args.export))
    if args.render:
        for f in render(library, dummy, args.render):
            print("RENDER", f)


main()
