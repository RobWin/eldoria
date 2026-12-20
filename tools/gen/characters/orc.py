"""Stage 2: Orc accessory kit "Aschenkrieger" for the standard R15 avatar (Eldoria, Ashlands).

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/characters/orc.py -- \
    [--out assets/source/eldoria-characters-orc-v2.blend] [--specs assets/specs] \
    [--render assets/previews/characters-orc-v2] [--export DIR] [--report FILE]

Same conventions as human.py: rigid accessories fitted to the APPROXIMATE R15
reference dummy, one joined mesh per accessory with its origin at the standard
R15 attachment, static QA, .blend (refuses to overwrite), kit spec + attachment
sidecar, optional previews and one FBX per accessory. Deterministic.
Style: Ashlands (bone, rusted iron, dark hide, fur, sparse ember-orange glow).
Orc pieces are bulkier than the human ones but remain rigid R15 accessories.
Rigging, layered-clothing cages and Studio fitting are NOT covered here.
"""
import argparse
import json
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
from chars_common import (box, cylinder, ico, loft, outline_plate)  # noqa: E402

KIT_ID = "characters-orc-v2"
REPO = HERE.parents[2]
SOURCE_REL = "assets/source/eldoria-characters-orc-v2.blend"
LIBRARY = "Eldoria | Orks"
SET_NAME = "Aschenkrieger"
MAX_SMALL_TRIS = 900
MAX_LARGE_TRIS = 2500
MAX_SET_TRIS = 12000  # own project target for this kit (bulkier than the human Krieger 6,000)
PREFIX = "Orc_"
# Procedural Orc parts in src/shared/Eldoria/CreatureFactory.luau (ApplyRaceAppearance):
# generic "Hair" cap for all races, then Orc-only Brow, Tusk, Braid, FurPauldron, IronPauldron.
ORC_PROCEDURAL_PARTS = ["Hair", "Brow", "Tusk", "Braid", "FurPauldron", "IronPauldron"]
SLOT_FOLDERS = ["Hair", "Faces", "Armor", "Clothing", "Accessories"]  # AssetLibrary OUTFIT_FOLDERS

# Own named sRGB colours (chars_common.material() only knows PALETTE names).
cc.PALETTE.update({
    "Orc_HairBlack": ((30, 26, 26), 0.0, 0.75),
    "Orc_BrowDark": ((26, 22, 20), 0.0, 0.8),
    "Orc_Bone": ((218, 204, 170), 0.0, 0.7),
    "Orc_Iron": ((74, 72, 76), 0.35, 0.6),
    "Orc_Rust": ((138, 68, 36), 0.15, 0.8),
    "Orc_Hide": ((96, 64, 42), 0.0, 0.8),
    "Orc_HideDark": ((56, 39, 29), 0.0, 0.8),
    "Orc_Leather": ((70, 46, 32), 0.0, 0.7),
    "Orc_Fur": ((170, 156, 132), 0.0, 0.95),
    "Orc_FurDark": ((104, 88, 70), 0.0, 0.95),
    "Orc_ClothRed": ((124, 32, 26), 0.0, 0.85),
    "Orc_Ember_Neon": ((255, 112, 26), 0.0, 0.4),
    # Reference dummy recoloured for review only (never exported): CreatureFactory Orc skin / leather.
    "Dummy_Skin": ((112, 132, 78), 0.0, 0.7),
    "Dummy_Body": ((86, 74, 58), 0.0, 0.8),
})


# --------------------------------------------------------------------------- local helpers
def spike(name, base, tip, radius, mat, verts=5, flat=1.0, radius_top=0.0):
    """Cone/frustum from base to tip (studs)."""
    b, t = Vector(base), Vector(tip)
    d = t - b
    rot = d.to_track_quat("Z", "Y").to_euler()
    cylinder(name, radius, d.length, tuple((b + t) / 2), mat, verts=verts,
             rot=tuple(math.degrees(a) for a in rot), radius_top=radius_top, scale_xy=(1.0, flat))


def seg_box(name, p0, p1, w, d, mat, bevel=0.06, segments=1, extend=0.0):
    """Box whose local Z runs from p0 to p1 (studs), slightly extended for overlap."""
    a, b = Vector(p0), Vector(p1)
    v = b - a
    rot = v.to_track_quat("Z", "Y").to_euler()
    box(name, (w, d, v.length + extend), tuple((a + b) / 2), mat, bevel=bevel, segments=segments,
        rot=tuple(math.degrees(x) for x in rot))


def fur_ring(name, rx, ry, minor, loc, mat, major=16, minor_segments=5, jag=0.45, droop=0.6,
             minor_scale_z=1.0):
    """Closed tufted torus: every second major step bulges outward and droops down (fur ruff)."""
    bm = bmesh.new()
    loops = []
    for i in range(major):
        a = 2 * math.pi * i / major
        ca, sa = math.cos(a), math.sin(a)
        tuft = i % 2 == 0
        loop = []
        for k in range(minor_segments):
            b = 2 * math.pi * k / minor_segments
            cb, sb = math.cos(b), math.sin(b)
            r = minor * (1 + jag) if (tuft and cb > 0.2) else minor
            radial = r * cb
            z = minor * sb * minor_scale_z
            if tuft and sb < -0.3:
                z -= droop * minor
            loop.append(bm.verts.new((cc.m((rx + radial) * ca), cc.m((ry + radial) * sa), cc.m(z))))
        loops.append(loop)
    for i in range(major):
        p, q = loops[i], loops[(i + 1) % major]
        for k in range(minor_segments):
            kk = (k + 1) % minor_segments
            bm.faces.new((p[k], q[k], q[kk], p[kk]))
    return cc._object_from_bmesh(name, bm, mat, loc, (0, 0, 0))


def fur_arc(name, rx, ry, minor, loc, mat, a0, a1, steps=11, minor_segments=4, jag=0.5, droop=0.6):
    """Open tufted torus segment from angle a0 to a1 (degrees, 0 = +X, 90 = +Y) with capped ends.

    Used where a full ring would cut into a neighbouring body part (inner leg, torso side).
    """
    bm = bmesh.new()
    loops = []
    for i in range(steps):
        a = math.radians(a0 + (a1 - a0) * i / (steps - 1))
        ca, sa = math.cos(a), math.sin(a)
        tuft = i % 2 == 1
        loop = []
        for k in range(minor_segments):
            b = 2 * math.pi * k / minor_segments
            cb, sb = math.cos(b), math.sin(b)
            r = minor * (1 + jag) if (tuft and cb > 0.2) else minor
            z = minor * sb - (droop * minor if (tuft and sb < -0.3) else 0.0)
            loop.append(bm.verts.new((cc.m((rx + r * cb) * ca), cc.m((ry + r * cb) * sa), cc.m(z))))
        loops.append(loop)
    for p, q in zip(loops, loops[1:]):
        for k in range(minor_segments):
            kk = (k + 1) % minor_segments
            bm.faces.new((p[k], q[k], q[kk], p[kk]))
    bm.faces.new(loops[0])
    bm.faces.new(list(reversed(loops[-1])))
    return cc._object_from_bmesh(name, bm, mat, loc, (0, 0, 0))


def superellipse_point(rx, ry, a_deg, exponent=3.0):
    """Point on a superellipse at polar parameter a (0 = front -Y, +90 = character left +X)."""
    a = math.radians(a_deg)
    s, c = math.sin(a), math.cos(a)
    x = rx * math.copysign(abs(s) ** (2 / exponent), s)
    y = -ry * math.copysign(abs(c) ** (2 / exponent), c)
    return x, y


def flap(name, width, length, top, angle_deg, mat, tilt=-8.0, thickness=0.06, notch=True):
    """Hanging hide flap facing outward at angle (0 = front), pivot at its top centre."""
    # Quad strip (no concave n-gon): columns across the width, ragged hem, slight outward bow.
    hem = [0.8, 1.0, 0.86, 0.97, 0.78] if notch else [1.0, 1.0]
    n = len(hem)
    bm = bmesh.new()
    cols = []
    for k, f in enumerate(hem):
        u = k / (n - 1) * 2 - 1
        x = u * width / 2 * (1.0 - 0.08 * f)
        bow = -0.03 * (1 - u * u)
        col = []
        for z in (0.0, -length * f):
            for y in (bow, bow + thickness):
                col.append(bm.verts.new((cc.m(x), cc.m(y), cc.m(z))))
        cols.append(col)  # top-front, top-back, bottom-front, bottom-back
    for a, b in zip(cols, cols[1:]):
        bm.faces.new((a[0], b[0], b[2], a[2]))  # front
        bm.faces.new((a[1], a[3], b[3], b[1]))  # back
        bm.faces.new((a[0], a[1], b[1], b[0]))  # top
        bm.faces.new((a[2], b[2], b[3], a[3]))  # hem
    for c, rev in ((cols[0], False), (cols[-1], True)):
        f = (c[0], c[2], c[3], c[1])
        bm.faces.new(tuple(reversed(f)) if rev else f)
    return cc._object_from_bmesh(name, bm, mat, top, (tilt, 0, angle_deg))


# --------------------------------------------------------------------------- head
def topknot():
    H = "Orc_HairBlack"
    # Shaved sides (skin stays visible): a broad crest strip over the crown, a high knot and a tail.
    box("crest", (0.66, 1.26, 0.28), (0, 0.03, 5.2), H, bevel=0.11, segments=2, top_scale=(0.82, 0.94))
    box("back", (0.62, 0.22, 0.72), (0, 0.6, 4.86), H, bevel=0.08, top_scale=(1.0, 1.15))
    spike("widow", (0, -0.5, 5.2), (0, -0.7, 5.04), 0.2, H, verts=6, flat=0.6)
    cylinder("knotBase", 0.32, 0.34, (0, 0.22, 5.4), H, verts=8, radius_top=0.24, bevel=0.03)
    cylinder("band", 0.29, 0.13, (0, 0.22, 5.44), "Orc_Iron", verts=8, bevel=0.02)
    box("knot", (0.5, 0.5, 0.4), (0, 0.22, 5.7), H, bevel=0.16, segments=2)
    cylinder("pin", 0.05, 1.0, (0, 0.22, 5.66), "Orc_Bone", verts=6, rot=(0, 90, 0))
    for s in (1, -1):
        ico("pinEnd", 0.08, (0.5 * s, 0.22, 5.66), "Orc_Bone", scale=(1.2, 0.9, 0.9))
    # Tail ends above the fur collar (Orc_FurCollar ruff top is about z 4.25 at the back).
    pts = [(0, 0.4, 5.86), (0, 0.72, 5.76), (0, 0.94, 5.44), (0, 1.0, 5.08), (0, 0.97, 4.78), (0, 0.93, 4.6)]
    widths = [0.38, 0.36, 0.32, 0.28, 0.24]
    for i, (p0, p1) in enumerate(zip(pts, pts[1:])):
        seg_box("tail", p0, p1, widths[i], widths[i] * 0.8, H, bevel=0.08, extend=0.12)
    cylinder("tailBand", 0.15, 0.1, (0, 0.98, 4.9), "Orc_Iron", verts=8, rot=(-6, 0, 0))
    spike("tailTip", (0, 0.93, 4.6), (0, 0.88, 4.36), 0.12, H, verts=6, flat=0.8)
    for x, y in ((0.12, 0.12), (-0.14, 0.18)):
        spike("tuft", (x * 0.5, 0.22 + y * 0.3, 5.82), (x, 0.22 - y, 6.04), 0.12, H, verts=5, flat=0.7)


def braid():
    H = "Orc_HairBlack"
    # Hangs from behind the character's right side of the head, laid over the fur collar ruff
    # (outer back edge about y 1.0-1.1 near x -0.6) and back onto the harness.
    pts = [Vector((-0.42, 0.52, 4.66)), Vector((-0.5, 0.98, 4.36)), Vector((-0.56, 1.22, 4.06)),
           Vector((-0.6, 1.16, 3.72)), Vector((-0.62, 0.84, 3.36))]
    n = 8
    path = []
    for i in range(n + 1):
        t = i / n * (len(pts) - 1)
        k = min(int(t), len(pts) - 2)
        path.append(pts[k].lerp(pts[k + 1], t - k))
    for i in range(n):
        seg_box("braid", tuple(path[i]), tuple(path[i + 1]), 0.28 - 0.012 * i, 0.24 - 0.01 * i, H,
                bevel=0.08, extend=0.06)
    for i in (2, 5):
        p = (path[i] + path[i + 1]) / 2
        d = path[i + 1] - path[i]
        rot = d.to_track_quat("Z", "Y").to_euler()
        cylinder("bead", 0.17, 0.12, tuple(p), "Orc_Bone", verts=8,
                 rot=tuple(math.degrees(a) for a in rot))
    end = path[-1]
    cylinder("ring", 0.14, 0.1, tuple(end), "Orc_Iron", verts=8)
    spike("tip", tuple(end + Vector((0, 0, -0.04))), tuple(end + Vector((0.0, -0.04, -0.36))), 0.11, H)


def tusks():
    B = "Orc_Bone"
    for s in (1, -1):
        base = Vector((0.27 * s, -0.64, 4.14))
        mid = Vector((0.32 * s, -0.71, 4.33))
        tip = Vector((0.41 * s, -0.71, 4.52))
        spike("root", tuple(base), tuple(mid), 0.085, B, verts=7, radius_top=0.068)
        spike("point", tuple(mid), tuple(tip), 0.068, B, verts=7)
    cylinder("ring", 0.1, 0.06, (0.28, -0.655, 4.2), "Orc_Iron", verts=7, rot=(-18, 12, 0))


def brow_ridge():
    D = "Orc_BrowDark"
    for s in (1, -1):
        # Heavy, inward-sloping ridge: inner ends lower for a scowl.
        box("ridge", (0.46, 0.16, 0.15), (0.25 * s, -0.665, 4.85), D, bevel=0.045, rot=(0, -18 * s, 0),
            top_scale=(1.0, 0.8))
        box("tuft", (0.18, 0.12, 0.1), (0.44 * s, -0.645, 4.93), D, bevel=0.03, rot=(0, -30 * s, 0))
    box("knot", (0.16, 0.14, 0.12), (0, -0.665, 4.76), D, bevel=0.04)


# --------------------------------------------------------------------------- torso / shoulders
def fur_collar():
    fur_ring("ruff", 0.92, 0.84, 0.22, (0, 0, 4.03), "Orc_Fur", major=18, minor_segments=5, jag=0.5,
             droop=0.7, minor_scale_z=0.9)
    fur_ring("under", 0.98, 0.9, 0.14, (0, 0, 3.86), "Orc_FurDark", major=14, minor_segments=4, jag=0.6,
             droop=0.9)
    # Tooth necklace hanging over the chest.
    for i, a in enumerate((-48, -32, -16, 0, 16, 32, 48)):
        x, y = superellipse_point(0.74, 0.7, a, 2.4)
        long_ = 0.34 if a == 0 else (0.26 if abs(a) < 40 else 0.2)
        spike("tooth", (x, y - 0.02, 3.76), (x * 1.04, y - 0.08, 3.76 - long_), 0.07 if a else 0.09,
              "Orc_Bone", verts=5, flat=0.7)


def fur_pauldron(s):
    cx = 1.54 * s
    seg, ex = 12, 2.6
    dome = [(0.8, 0.78, 3.62, cx), (0.74, 0.72, 3.98, cx), (0.46, 0.46, 4.24, cx), (0.12, 0.14, 4.3, cx)]
    loft("dome", dome, "Orc_Hide", segments=seg, exponent=ex, cap_top=True, thickness=0.08)
    fur_ring("ruff", 0.86, 0.82, 0.17, (cx, 0, 3.6), "Orc_Fur", major=16, minor_segments=5, jag=0.5,
             droop=0.8)
    # Fur pelt over the top of the pad (ring with a small hole, closed by the dome below).
    fur_ring("pelt", 0.42, 0.4, 0.26, (cx + 0.04 * s, 0, 4.26), "Orc_Fur", major=12, minor_segments=5,
             jag=0.6, droop=0.3, minor_scale_z=0.7)
    ico("peltTop", 0.24, (cx + 0.04 * s, 0, 4.38), "Orc_FurDark", scale=(1.2, 1.1, 0.6))
    box("strap", (0.16, 1.66, 0.07), (cx + 0.06 * s, 0, 4.12), "Orc_Leather", bevel=0.02, rot=(0, 34 * s, 0))
    for y in (-0.5, 0.5):
        ico("stud", 0.08, (cx + 0.66 * s, y * 0.62, 3.98), "Orc_Bone", scale=(0.8, 1.0, 1.0))


def iron_pauldron():
    """Asymmetric spiked iron shoulder for the character's right (-X), worn over Orc_FurPauldron_R."""
    s = -1
    cx = 1.62 * s
    seg, ex = 12, 2.6
    rings = [(0.98, 0.94, 3.86, cx), (0.94, 0.9, 4.28, cx), (0.66, 0.64, 4.62, cx), (0.22, 0.24, 4.74, cx)]
    loft("dome", rings, "Orc_Iron", segments=seg, exponent=ex, cap_top=True, thickness=0.1)
    loft("rim", [(1.02, 0.98, 3.8, cx), (1.02, 0.98, 3.92, cx)], "Orc_Rust", segments=seg, exponent=ex,
         thickness=0.06)
    loft("lame", [(0.92, 0.88, 4.36, cx), (0.86, 0.82, 4.48, cx)], "Orc_Rust", segments=seg, exponent=ex,
         thickness=0.05)
    spikes = [((cx - 0.05, 0.0, 4.66), (cx - 0.28, 0.0, 5.5), 0.2),
              ((cx + 0.5 * s, -0.42, 4.36), (cx + 1.1 * s, -0.62, 4.86), 0.16),
              ((cx + 0.5 * s, 0.42, 4.36), (cx + 1.1 * s, 0.62, 4.86), 0.16),
              ((cx + 0.82 * s, 0.0, 4.12), (cx + 1.42 * s, 0.0, 4.34), 0.15)]
    for base, tip, r in spikes:
        spike("spike", base, tip, r, "Orc_Iron", verts=6)
        b, t = Vector(base), Vector(tip)
        d = (t - b).normalized()
        rot = d.to_track_quat("Z", "Y").to_euler()
        cylinder("collar", r + 0.06, 0.1, tuple(b + d * 0.05), "Orc_Rust", verts=6,
                 rot=tuple(math.degrees(a) for a in rot))
    for th in (-50, 50):
        t = math.radians(th)
        r = 1.03
        px = r * abs(math.cos(t)) ** (2 / ex)
        py = math.copysign(r * abs(math.sin(t)) ** (2 / ex), t)
        ico("rivet", 0.07, (cx + s * px, py, 4.08), "Orc_Rust")
    # Ember rune scratched into the outer face (sparse glow accent).
    box("rune", (0.05, 0.08, 0.3), (cx + 1.04 * s, 0.0, 4.06), "Orc_Ember_Neon", bevel=0.0, rot=(0, -12, 0))
    box("runeBar", (0.05, 0.22, 0.06), (cx + 1.04 * s, 0.0, 4.12), "Orc_Ember_Neon", bevel=0.0,
        rot=(0, -12, 0))


def war_harness():
    box("vest", (2.14, 1.2, 1.5), (0, 0, 3.26), "Orc_Hide", bevel=0.12, segments=2)
    for sy, rz in ((-1, 0), (1, 180)):
        for i, x in enumerate((-0.84, -0.42, 0.0, 0.42, 0.84)):
            ln = 0.3 if i % 2 == 0 else 0.22
            outline_plate("rag", [(-0.22, 0.0), (0.22, 0.0), (0.04, -ln), (-0.06, -ln * 0.8)], 0.06,
                          (x, 0.62 * sy, 2.58), "Orc_Hide", rot=(0, 0, rz))
        for a in (34, -34):
            box("strap", (0.2, 0.08, 2.0), (0, 0.635 * sy, 3.22), "Orc_Leather", bevel=0.025, rot=(0, a, 0))
    for s in (1, -1):
        for sy in (-1, 1):
            ico("rivet", 0.06, (0.52 * s, 0.68 * sy, 3.94), "Orc_Rust", scale=(1, 0.6, 1))
    cylinder("boss", 0.32, 0.1, (0, -0.69, 3.26), "Orc_Iron", verts=10, rot=(90, 0, 0), bevel=0.02)
    cylinder("bossRim", 0.36, 0.06, (0, -0.665, 3.26), "Orc_Rust", verts=10, rot=(90, 0, 0))
    # Bone trophy: small horned skull with ember eyes.
    box("skull", (0.36, 0.28, 0.32), (0, -0.86, 3.34), "Orc_Bone", bevel=0.1, segments=2,
        top_scale=(1.05, 0.95))
    box("jaw", (0.24, 0.2, 0.11), (0, -0.85, 3.13), "Orc_Bone", bevel=0.04)
    for s in (1, -1):
        ico("eye", 0.055, (0.08 * s, -0.995, 3.35), "Orc_Ember_Neon", scale=(1.0, 0.5, 1.0))
        spike("horn", (0.15 * s, -0.86, 3.44), (0.34 * s, -0.9, 3.66), 0.06, "Orc_Bone", verts=5)
    for x in (-0.06, 0.06):
        box("tooth", (0.05, 0.04, 0.06), (x, -0.95, 3.15), "Orc_Bone", bevel=0.0)


def war_kilt():
    top = 2.12
    n = 12
    for i in range(n):
        a = 360.0 * i / n + 15.0
        if abs(((a + 180) % 360) - 180) < 20:  # keep the front free for the red loincloth
            continue
        layer = 0.05 if i % 2 else 0.0
        x, y = superellipse_point(1.08 + layer, 0.6 + layer, a, 3.0)
        length = 0.86 if i % 2 else 0.74
        flap("flap", 0.56, length, (x, y, top), a, "Orc_HideDark" if i % 2 else "Orc_Hide", tilt=-9)
    flap("loin", 0.64, 1.22, (0, -0.7, top + 0.04), 0, "Orc_ClothRed", tilt=-4, thickness=0.05)
    flap("loinBack", 0.6, 0.98, (0, 0.7, top + 0.04), 180, "Orc_ClothRed", tilt=-6, thickness=0.05)
    # Bone fang emblem on the loincloth.
    outline_plate("emblem", [(0.0, 0.16), (0.12, 0.04), (0.06, -0.2), (0.0, -0.08), (-0.06, -0.2),
                             (-0.12, 0.04)], 0.04, (0, -0.79, 1.68), "Orc_Bone", rot=(-4, 0, 0))
    for s in (1, -1):
        box("tie", (0.1, 0.06, 0.3), (0.3 * s, -0.75, 2.02), "Orc_Leather", bevel=0.02)


def orc_belt():
    z = 2.2
    box("band", (2.26, 1.4, 0.34), (0, 0, z), "Orc_Leather", bevel=0.05)
    box("wrap", (2.3, 1.44, 0.08), (0, 0, z - 0.06), "Orc_HideDark", bevel=0.02, rot=(0, 3, 0))
    pts = [(-0.34, 0.18), (0.34, 0.18), (0.4, 0.0), (0.28, -0.24), (0.0, -0.3), (-0.28, -0.24), (-0.4, 0.0)]
    outline_plate("buckle", pts, 0.09, (0, -0.79, z + 0.02), "Orc_Iron", bevel=0.02)
    outline_plate("buckleRust", [(x * 0.7, zz * 0.7) for x, zz in pts], 0.04, (0, -0.83, z + 0.0),
                  "Orc_Rust")
    spike("fang", (0, -0.86, z + 0.04), (0, -0.88, z - 0.24), 0.07, "Orc_Bone", verts=5, flat=0.7)
    for s in (1, -1):
        spike("hornL", (0.3 * s, -0.84, z + 0.1), (0.5 * s, -0.96, z + 0.24), 0.06, "Orc_Bone", verts=5)
        for x in (0.62, 0.88):
            ico("stud", 0.08, (x * s, -0.715, z), "Orc_Iron", scale=(1, 0.6, 1))
    # Bone charm on the left hip.
    box("cord", (0.05, 0.05, 0.36), (1.02, -0.5, z - 0.3), "Orc_Leather", bevel=0.0)
    spike("charmA", (1.0, -0.5, z - 0.46), (0.98, -0.52, z - 0.74), 0.07, "Orc_Bone", verts=5)
    spike("charmB", (1.06, -0.48, z - 0.44), (1.12, -0.5, z - 0.66), 0.06, "Orc_Bone", verts=5)


# --------------------------------------------------------------------------- limbs
def outer_arc(s, gap):
    """Angles (deg) of an arc around the outer side, leaving 2*gap free on the inner side."""
    return (-180 + gap, 180 - gap) if s > 0 else (gap, 360 - gap)


def bracer(s):
    # Centre shifted outward so the inner face stays at the torso side (x = 1.0).
    x = 1.56 * s
    box("wrap", (1.12, 1.12, 0.72), (x, 0, 2.68), "Orc_Hide", bevel=0.08)
    for z in (2.96, 2.42):
        box("band", (1.14, 1.16, 0.08), (x + 0.01 * s, 0, z), "Orc_Iron", bevel=0.025)
    box("plate", (0.08, 0.76, 0.5), (x + 0.6 * s, 0, 2.69), "Orc_Iron", bevel=0.03)
    for y in (-0.22, 0.0, 0.22):
        b = (x + 0.62 * s, y, 2.69)
        spike("spike", b, (x + 1.0 * s, y * 1.15, 2.74), 0.085, "Orc_Rust" if y else "Orc_Iron", verts=5)
    a0, a1 = outer_arc(s, 38)
    fur_arc("cuff", 0.6, 0.62, 0.1, (x, 0, 3.06), "Orc_Fur", a0, a1, steps=11, jag=0.6, droop=0.6)
    box("glove", (1.06, 1.08, 0.3), (x - 0.02 * s, 0, 2.15), "Orc_HideDark", bevel=0.08)
    box("knuckle", (0.12, 1.1, 0.12), (x + 0.48 * s, 0, 2.15), "Orc_Iron", bevel=0.03)


def boot(s):
    # Centre shifted outward so the two boots meet at the midline instead of overlapping.
    x = 0.54 * s
    box("sole", (1.08, 1.34, 0.14), (x, -0.1, 0.07), "Orc_Leather", bevel=0.04)
    box("foot", (1.06, 1.28, 0.32), (x + 0.01 * s, -0.09, 0.26), "Orc_HideDark", bevel=0.08)
    box("toecap", (0.96, 0.3, 0.24), (x + 0.01 * s, -0.66, 0.22), "Orc_Iron", bevel=0.06)
    box("shaft", (1.04, 1.04, 0.62), (x + 0.02 * s, 0, 0.7), "Orc_HideDark", bevel=0.06)
    for i, z in enumerate((0.46, 0.62, 0.78, 0.94)):
        tilt = 4 if i % 2 else -4
        box("wrapBand", (1.06, 1.1, 0.13), (x + 0.01 * s, 0, z), "Orc_Hide" if i % 2 else "Orc_Leather",
            bevel=0.03, rot=(tilt, 0, 0))
    a0, a1 = outer_arc(s, 48)
    fur_arc("cuff", 0.56, 0.6, 0.14, (x + 0.02 * s, 0, 1.0), "Orc_Fur", a0, a1, steps=13, jag=0.55,
            droop=0.6)
    ico("toggle", 0.07, (x + 0.14 * s, -0.6, 0.62), "Orc_Bone", scale=(1.6, 0.7, 0.7))
    spike("heel", (x, 0.56, 0.2), (x, 0.74, 0.12), 0.08, "Orc_Iron", verts=5)


# --------------------------------------------------------------------------- registry
# (id, name, attachment, builder, slot folder, replaces, max triangles)
S, L = MAX_SMALL_TRIS, MAX_LARGE_TRIS
ACCESSORIES = [
    ("CHR-ORC-001", "Orc_Topknot", "HairAttachment", topknot, "Hair", ["Hair"], S),
    ("CHR-ORC-002", "Orc_Braid", "HairAttachment", braid, "Hair", ["Braid"], S),
    ("CHR-ORC-003", "Orc_Tusks", "FaceFrontAttachment", tusks, "Faces", ["Tusk"], S),
    ("CHR-ORC-004", "Orc_BrowRidge", "FaceFrontAttachment", brow_ridge, "Faces", ["Brow"], S),
    ("CHR-ORC-005", "Orc_FurCollar", "NeckAttachment", fur_collar, "Accessories", [], S),
    ("CHR-ORC-006", "Orc_FurPauldron_L", "LeftShoulderAttachment", lambda: fur_pauldron(1), "Armor",
     ["FurPauldron"], S),
    ("CHR-ORC-007", "Orc_FurPauldron_R", "RightShoulderAttachment", lambda: fur_pauldron(-1), "Armor",
     ["FurPauldron"], S),
    ("CHR-ORC-008", "Orc_IronPauldron", "RightShoulderAttachment", iron_pauldron, "Armor", ["IronPauldron"], L),
    ("CHR-ORC-009", "Orc_WarHarness", "BodyFrontAttachment", war_harness, "Clothing", [], L),
    ("CHR-ORC-010", "Orc_WarKilt", "WaistFrontAttachment", war_kilt, "Clothing", [], L),
    ("CHR-ORC-011", "Orc_Belt", "WaistFrontAttachment", orc_belt, "Clothing", [], S),
    ("CHR-ORC-012", "Orc_Bracer_L", "LeftGripAttachment", lambda: bracer(1), "Armor", [], S),
    ("CHR-ORC-013", "Orc_Bracer_R", "RightGripAttachment", lambda: bracer(-1), "Armor", [], S),
    ("CHR-ORC-014", "Orc_Boot_L", "LeftFootAttachment", lambda: boot(1), "Armor", [], S),
    ("CHR-ORC-015", "Orc_Boot_R", "RightFootAttachment", lambda: boot(-1), "Armor", [], S),
]
SETS = [SET_NAME]
HEAD_PIECES = ["Orc_Topknot", "Orc_Braid", "Orc_Tusks", "Orc_BrowRidge", "Orc_FurCollar"]


def members(set_name):
    return [a[1] for a in ACCESSORIES] if set_name == SET_NAME else []


# --------------------------------------------------------------------------- main
def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="orc.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--export", default=None)
    p.add_argument("--report", default=None, help="QA report JSON path")
    p.add_argument("--threads", type=int, default=4, help="render threads")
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
    for aid, name, attachment, builder, slot, replaces, max_tris in ACCESSORIES:
        builder()
        root, obj = cc.assemble_accessory(library, name, attachment,
                                          meta={"id": aid, "sets": SET_NAME, "slot": slot,
                                                "replaces": ",".join(replaces), "max_triangles": max_tris})
        results.append((aid, name, attachment, slot, replaces, max_tris, root, obj))
    scratch = bpy.data.collections.get("_build_scratch")
    if scratch is not None:
        if scratch.objects:
            raise RuntimeError("unassembled parts left over")
        bpy.data.collections.remove(scratch)
    return library, dummy, results


def other_kit_names(specs_dir):
    """Accessory names already used by other race kits (characters-*-v2.json, not this kit)."""
    names = {}
    for f in sorted(Path(specs_dir).glob("characters-*-v2.json")):
        if f.name == f"{KIT_ID}.json":
            continue
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        for acc in data.get("accessories", []):
            names[acc.get("name")] = f.name
    return names


def body_penetration(obj, inset=0.04):
    """Vertices (world) inside the APPROXIMATE dummy blocks shrunk by inset studs: a clipping hint only."""
    inside = 0
    mw = obj.matrix_world
    boxes = []
    for part, (c, size) in cc.R15_PARTS.items():
        lo = Vector(tuple((c[i] - size[i] / 2 + inset) * cc.STUD_M for i in range(3)))
        hi = Vector(tuple((c[i] + size[i] / 2 - inset) * cc.STUD_M for i in range(3)))
        boxes.append((part, lo, hi))
    parts = {}
    for v in obj.data.vertices:
        p = mw @ v.co
        for part, lo, hi in boxes:
            if all(lo[i] < p[i] < hi[i] for i in range(3)):
                inside += 1
                parts[part] = parts.get(part, 0) + 1
                break
    return {"vertices": len(obj.data.vertices), "inside": inside, "parts": parts}


def qa(results, specs_dir):
    report = {"accessories": {}, "sets": {}, "errors": [], "warnings": [], "clipping_hint": {}}
    bpy.context.view_layer.update()
    taken = other_kit_names(specs_dir)
    seen = set()
    for aid, name, attachment, slot, replaces, max_tris, root, obj in results:
        r = cc.qa_mesh(obj, max_tris=max_tris)
        r["max_triangles"] = max_tris
        report["accessories"][name] = r
        report["errors"] += [f"{name}: {e}" for e in r["errors"]]
        if not name.startswith(PREFIX) or obj.name != name or root.name != f"ROOT | {name}":
            report["errors"].append(f"{name}: name/object/ROOT not prefixed {PREFIX} or mismatched")
        if name in seen:
            report["errors"].append(f"{name}: duplicate name in kit")
        seen.add(name)
        if name in taken:
            report["errors"].append(f"{name}: already used by {taken[name]}")
        if slot not in SLOT_FOLDERS:
            report["errors"].append(f"{name}: slot {slot} not in {SLOT_FOLDERS}")
        bad = [p for p in replaces if p not in ORC_PROCEDURAL_PARTS]
        if bad:
            report["errors"].append(f"{name}: replaces unknown procedural parts {bad}")
        for m in r["material_names"]:
            if m not in cc.PALETTE or not m.startswith(PREFIX):
                report["errors"].append(f"{name}: material {m} is not an own Orc_ palette colour")
        hint = body_penetration(obj)
        report["clipping_hint"][name] = hint
        if hint["inside"]:
            report["warnings"].append(f"{name}: {hint['inside']}/{hint['vertices']} vertices inside dummy "
                                      f"blocks {hint['parts']}")
    for s in SETS:
        tris = sum(report["accessories"][n]["triangles"] for n in members(s))
        report["sets"][s] = {"accessories": members(s), "triangles": tris}
        if tris > MAX_SET_TRIS:
            report["errors"].append(f"{s} set {tris} > {MAX_SET_TRIS}")
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        report["errors"].append("absolute paths stored")
    return report


def specs(results, report, specs_dir):
    acc_specs, sidecar = [], []
    for aid, name, attachment, slot, replaces, max_tris, root, obj in results:
        lo, hi = cc.local_bounds(obj)
        dims = hi - lo
        centre = (lo + hi) / 2
        handle = cc.blender_to_roblox(tuple(-c / cc.STUD_M for c in centre))
        acc_specs.append({
            "id": aid, "name": name, "attachment": attachment, "bodyPart": cc.R15_ATTACHMENTS[attachment][0],
            "slot": slot, "sets": [SET_NAME], "replaces": replaces, "maxTriangles": max_tris,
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
        "description": "Stage 2 Orc accessory kit 'Aschenkrieger' (Ashlands) for the standard R15 avatar "
                       "(rigid accessories, flat colours). Static generator output, not production art; "
                       "Studio fitting unverified.",
        "source": SOURCE_REL,
        "generator": "tools/gen/characters/orc.py",
        "provenance": "procedural (generated by the script above; concept boards used as style reference only, "
                      "not copied or embedded)",
        "race": "Orc",
        "world": "Ashlands",
        "units": {"blender": "metre", "studM": cc.STUD_M},
        "forwardAxisBlender": "-Y",
        "referenceRig": "approximate default blocky R15 (not measured in Studio)",
        "slotFolders": SLOT_FOLDERS,
        "proceduralParts": {
            "source": "src/shared/Eldoria/CreatureFactory.luau ApplyRaceAppearance (Orc)",
            "names": ORC_PROCEDURAL_PARTS,
            "note": "'replaces' lists the procedural parts an accessory supersedes. CreatureFactory has no "
                    "Orc Belt, so Orc_Belt replaces nothing. Orc_IronPauldron (right only) supersedes both "
                    "procedural IronPauldron parts.",
        },
        "budgets": {"maxTrianglesSmallAccessory": MAX_SMALL_TRIS, "maxTrianglesLargeAccessory": MAX_LARGE_TRIS,
                    "maxTrianglesAschenkriegerSet": MAX_SET_TRIS, "maxMaterialsPerAccessory": 6,
                    "note": "project targets, not verified Roblox limits"},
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
            "Pieces are fitted to the unscaled R15 dummy; Orc body scale from the HumanoidDescription is untested.",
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


def render(dummy, out_dir, threads):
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
    lo, hi = stage([(SET_NAME, members(SET_NAME))], 0)
    files = cc.render_views(out, "aschenkrieger-", lo, hi,
                            views=("front", "side", "back", "three-quarter", "left-three-quarter"),
                            threads=threads)
    lo, hi = stage([("head", HEAD_PIECES)], 0)
    lo.z = 3.3 * cc.STUD_M
    hi.z = max(hi.z, 6.1 * cc.STUD_M)
    files += cc.render_views(out, "head-", lo, hi, views=("front", "side", "back", "three-quarter"),
                             threads=threads, margin=1.08)
    lo, hi = stage([("bare", []), ("dressed", members(SET_NAME))], 1.6)
    files += cc.render_views(out, "compare-", lo, hi, views=("front", "three-quarter"),
                             resolution=(1200, 640), threads=threads, margin=1.06)
    return files


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    library, dummy, results = build()
    report = qa(results, args.specs)
    for name, r in report["accessories"].items():
        print(f"QA {name:20s} tris={r['triangles']:4d}/{r['max_triangles']} mats={r['materials']} "
              f"errors={r['errors']}")
    for s, v in report["sets"].items():
        print(f"SET {s:14s} tris={v['triangles']} (max {MAX_SET_TRIS})")
    for w in report["warnings"]:
        print("WARN clipping hint:", w)
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    specs(results, report, args.specs)
    if args.export:
        for r in results:
            print("EXPORT", cc.export_fbx(r[6], args.export))
    if args.render:
        # Absolute path: Blender does not resolve a relative render filepath against the shell cwd.
        for f in render(dummy, str(Path(args.render).resolve()), args.threads):
            print("RENDER", f)


main()
