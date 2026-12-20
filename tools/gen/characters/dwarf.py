"""Stage 2: Dwarf accessory kit "Eisenwaechter" for the standard R15 avatar (Eldoria, Ironpeak).

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/characters/dwarf.py -- \
    [--out assets/source/eldoria-characters-dwarf-v2.blend] [--specs assets/specs] \
    [--render assets/previews/characters-dwarf-v2] [--export assets/export/characters-dwarf-v2] \
    [--report FILE]

Same conventions as human.py (see docs/CHARACTER-PIPELINE.md): rigid accessories fitted to
the APPROXIMATE R15 reference dummy, one mesh per accessory with its origin at the standard
R15 attachment, static QA, refuses to overwrite the .blend, kit spec + attachment sidecar,
optional renders and FBX export. Deterministic; no randomness.
Art direction (Ironpeak): dark iron, bronze, stone grey, amber rune glow; stout, heavy,
craftsman-warrior. Rigging, layered clothing and Studio fitting are NOT covered here.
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
from chars_common import PALETTE, box, cylinder, ico, loft, outline_plate  # noqa: E402

KIT_ID = "characters-dwarf-v2"
REPO = HERE.parents[2]
SOURCE_REL = "assets/source/eldoria-characters-dwarf-v2.blend"
LIBRARY = "Eldoria | Zwerge"
SET_TOKEN = "Eisenwaechter"
MAX_SMALL_TRIS = 900
MAX_LARGE_TRIS = 2500
MAX_SET_TRIS = 9000  # kit target for the full Eisenwaechter set (14 pieces)

# Dwarf-only palette (sRGB 0-255, metallic, roughness). Names are prefixed to stay unique across races.
PALETTE.update({
    "Dwarf_Iron": ((66, 68, 76), 0.35, 0.55),
    "Dwarf_IronEdge": ((112, 114, 124), 0.35, 0.5),
    "Dwarf_Bronze": ((182, 116, 54), 0.45, 0.45),
    "Dwarf_BronzeDark": ((120, 72, 36), 0.4, 0.5),
    "Dwarf_Stone": ((126, 124, 118), 0.0, 0.85),
    "Dwarf_Leather": ((104, 64, 38), 0.0, 0.7),
    "Dwarf_LeatherDark": ((58, 38, 26), 0.0, 0.75),
    "Dwarf_Mail": ((92, 96, 104), 0.3, 0.6),
    "Dwarf_Beard": ((150, 70, 34), 0.0, 0.8),
    "Dwarf_BeardDark": ((104, 46, 24), 0.0, 0.8),
    "Dwarf_Lens": ((122, 84, 34), 0.2, 0.25),
    "Dwarf_Amber_Neon": ((255, 164, 44), 0.0, 0.4),
})
IRON, EDGE, BRONZE, BRONZE_D = "Dwarf_Iron", "Dwarf_IronEdge", "Dwarf_Bronze", "Dwarf_BronzeDark"
STONE, LEATHER, LEATHER_D, MAIL = "Dwarf_Stone", "Dwarf_Leather", "Dwarf_LeatherDark", "Dwarf_Mail"
BEARD, BEARD_D, LENS, AMBER = "Dwarf_Beard", "Dwarf_BeardDark", "Dwarf_Lens", "Dwarf_Amber_Neon"


def spike(name, base, tip, radius, mat, verts=5, flat=1.0, radius_top=0.0):
    """Cone from base to tip (studs), e.g. beard locks."""
    b, t = Vector(base), Vector(tip)
    d = t - b
    rot = d.to_track_quat("Z", "Y").to_euler()
    cylinder(name, radius, d.length, tuple((b + t) / 2), mat, verts=verts,
             rot=tuple(math.degrees(a) for a in rot), radius_top=radius_top, scale_xy=(1.0, flat))


# Rune glyph "Eisen": stave with two raised arms and a lower chevron. (dx, dz, length, tilt), unit size.
RUNE_STROKES = [(0.0, 0.0, 1.0, 0.0), (-0.16, 0.24, 0.46, -32.0), (0.16, 0.24, 0.46, 32.0),
                (-0.13, -0.3, 0.34, 40.0), (0.13, -0.3, 0.34, -40.0)]


def rune(center, size, facing, mat=AMBER, width=0.07, depth=0.04):
    """Raised glyph. facing: 'front' (-Y), 'back' (+Y), '+x' or '-x' (outward side)."""
    cx, cy, cz = center
    for dx, dz, length, tilt in RUNE_STROKES:
        if facing in ("front", "back"):
            box("rune", (width, depth, length * size), (cx + dx * size, cy, cz + dz * size), mat,
                bevel=0.0, rot=(0, tilt, 0))
        else:
            sgn = 1 if facing == "+x" else -1
            box("rune", (depth, width, length * size), (cx, cy - dx * size * sgn, cz + dz * size), mat,
                bevel=0.0, rot=(tilt * sgn, 0, 0))


# --------------------------------------------------------------------------- head
DOME = [(0.74, 4.86), (0.76, 5.1), (0.72, 5.3), (0.6, 5.47), (0.4, 5.58), (0.14, 5.64)]
DOME_T = 0.08


def helmet():
    """Iron dome helm with bronze rim, crest, nasal guard and an amber forehead gem."""
    loft("dome", [(r, r, z) for r, z in DOME], IRON, segments=12, exponent=3.0, cap_top=True,
         thickness=DOME_T)
    loft("rim", [(0.85, 0.85, 4.78), (0.85, 0.85, 4.98)], BRONZE, segments=12, exponent=3.0, thickness=0.06)
    # Crest along the centre line: band between the dome surface and 0.18 above it (side profile).
    pts_in, pts_out = [], []
    path = [(-r, z) for r, z in DOME[2:]] + [(0.0, 5.66)] + [(r, z) for r, z in reversed(DOME[2:])]
    for u, z in path:
        n = Vector((u, z - 5.0)).normalized()
        pts_in.append((u + n.x * 0.02, z + n.y * 0.02))
        pts_out.append((u + n.x * (DOME_T + 0.08), z + n.y * (DOME_T + 0.08)))
    outline_plate("crest", pts_out + list(reversed(pts_in)), 0.16, (0.08, 0, 0), BRONZE, rot=(0, 0, 90))
    # Hair at the back of the head under the rim (the helmet replaces the procedural Hair).
    box("hairBack", (1.36, 0.5, 0.62), (0, 0.42, 4.47), BEARD, bevel=0.1, top_scale=(1.0, 1.0))
    # Nasal guard, bottom tilted towards the face.
    box("nasal", (0.16, 0.08, 0.5), (0, -0.84, 4.66), IRON, bevel=0.03, rot=(12, 0, 0), top_scale=(1.3, 1.0))
    box("setting", (0.34, 0.06, 0.3), (0, -0.91, 4.9), BRONZE, bevel=0.03)
    ico("gem", 0.13, (0, -0.95, 4.9), AMBER, scale=(1.0, 0.55, 1.2))
    # Side bosses with a small rune and rivets around the rim.
    for s in (1, -1):
        box("boss", (0.08, 0.36, 0.34), (0.9 * s, 0.0, 4.98), STONE, bevel=0.03)
        rune((0.945 * s, 0.0, 4.98), 0.26, "+x" if s > 0 else "-x", width=0.045, depth=0.03)
    for th in (-55, -25, 25, 55, 140, -140):
        t = math.radians(th)
        r = 0.91
        px = r * abs(math.sin(t)) ** (2 / 3) * math.copysign(1, math.sin(t))
        py = -r * abs(math.cos(t)) ** (2 / 3) * math.copysign(1, math.cos(t))
        ico("rivet", 0.06, (px, py, 4.88), EDGE)


def goggles():
    """Smith goggles pushed up onto the helmet dome (sits on the helmet, not on bare hair)."""
    loft("strap", [(0.86, 0.86, 5.18), (0.85, 0.85, 5.3)], LEATHER_D, segments=12, exponent=3.0, thickness=0.04)
    for s in (1, -1):
        cylinder("rim", 0.19, 0.14, (0.27 * s, -0.9, 5.25), BRONZE, verts=10, rot=(90, 0, 0), bevel=0.02)
        cylinder("lens", 0.13, 0.04, (0.27 * s, -0.98, 5.25), LENS, verts=10, rot=(90, 0, 0))
        cylinder("hinge", 0.05, 0.12, (0.47 * s, -0.86, 5.25), EDGE, verts=6, rot=(90, 0, 0))
    box("bridge", (0.2, 0.08, 0.07), (0, -0.92, 5.25), BRONZE, bevel=0.015)


def beard():
    """Big auburn beard: sideburns, jaw mass, mustache and a two-tier chest beard (no braids)."""
    for s in (1, -1):
        box("sideburn", (0.17, 0.72, 0.74), (0.67 * s, -0.3, 4.38), BEARD, bevel=0.07, segments=2,
            top_scale=(1.0, 0.75))
        box("cheek", (0.36, 0.3, 0.46), (0.5 * s, -0.66, 4.24), BEARD, bevel=0.1, segments=2,
            rot=(0, 0, -18 * s))
        spike("moustache", (0.08 * s, -0.72, 4.35), (0.5 * s, -0.8, 4.06), 0.12, BEARD_D, verts=6, flat=0.7)
    box("jaw", (1.36, 0.36, 0.52), (0, -0.78, 4.16), BEARD, bevel=0.12, segments=2, top_scale=(0.92, 0.9))
    box("lip", (0.3, 0.14, 0.12), (0, -0.72, 4.36), BEARD_D, bevel=0.04)
    # Chest beard in front of the chestplate (back face at y=-0.66, plate front -0.61).
    box("upper", (1.24, 0.36, 0.7), (0, -0.84, 3.62), BEARD, bevel=0.12, segments=2, top_scale=(1.08, 1.0))
    box("lower", (0.84, 0.32, 0.5), (0, -0.86, 3.12), BEARD, bevel=0.1, segments=2, top_scale=(1.25, 1.0))
    # Lock grooves on the front (darker strands).
    for x, z, h in ((-0.32, 3.62, 0.56), (0.0, 3.58, 0.6), (0.32, 3.62, 0.56), (-0.16, 3.12, 0.4),
                    (0.16, 3.12, 0.4)):
        box("strand", (0.08, 0.06, h), (x, -1.02, z), BEARD_D, bevel=0.02)
    cylinder("clasp", 0.16, 0.12, (0, -0.86, 2.92), BRONZE, verts=8, bevel=0.02)


def beard_braid(s):
    """Braid hanging from the chest beard with two bronze rings."""
    start, end = Vector((0.36 * s, -0.86, 3.4)), Vector((0.42 * s, -0.9, 2.62))
    n = 5
    for i in range(n):
        p = start.lerp(end, (i + 0.5) / n)
        box("braid", (0.26, 0.22, 0.2), tuple(p), BEARD, bevel=0.07, rot=(0, 16 if i % 2 else -16, 0))
    for t in (0.42, 0.86):
        p = start.lerp(end, t)
        cylinder("ring", 0.16, 0.1, tuple(p), BRONZE, verts=8, bevel=0.02)
        box("ringBand", (0.06, 0.05, 0.1), tuple(p + Vector((0, -0.16, 0))), BRONZE_D, bevel=0.0)
    spike("tip", tuple(end + Vector((0, 0, -0.06))), tuple(end + Vector((0.02 * s, -0.02, -0.34))), 0.12,
          BEARD, verts=6)


# --------------------------------------------------------------------------- armour
def pauldron(s):
    """Heavy dark-iron pauldron: dome, two lames, bronze trims, stone rune plate with amber glow."""
    cx = 1.58 * s
    seg, ex = 12, 3.2
    dome = [(0.86, 0.84, 3.74, cx), (0.83, 0.82, 4.12, cx), (0.58, 0.58, 4.44, cx), (0.2, 0.22, 4.54, cx)]
    loft("dome", dome, IRON, segments=seg, exponent=ex, cap_top=True, thickness=0.12)
    loft("trim1", [(0.9, 0.88, 3.7, cx), (0.9, 0.88, 3.82, cx)], BRONZE, segments=seg, exponent=ex,
         thickness=0.06)
    loft("lame2", [(0.8, 0.79, 3.46, cx), (0.81, 0.8, 3.76, cx)], IRON, segments=seg, exponent=ex,
         thickness=0.1)
    loft("trim2", [(0.84, 0.83, 3.42, cx), (0.84, 0.83, 3.52, cx)], BRONZE, segments=seg, exponent=ex,
         thickness=0.05)
    loft("ridge", [(0.08, 0.64, 4.4, cx), (0.08, 0.68, 4.6, cx)], BRONZE, segments=8, exponent=4.0,
         cap_top=True, cap_bottom=True)
    # Outer rune plate (stone) with amber rune, bronze frame studs.
    px = cx + s * 1.0
    box("runePlate", (0.1, 0.62, 0.5), (px, 0, 3.98), STONE, bevel=0.03, rot=(0, -12 * s, 0))
    rune((px + s * 0.07, 0, 3.98), 0.34, "+x" if s > 0 else "-x", width=0.055, depth=0.04)
    for dy in (-0.25, 0.25):
        ico("stud", 0.06, (px + s * 0.06, dy, 4.2), BRONZE)
    for th in (-50, 50):
        t = math.radians(th)
        r = 0.98
        py = math.copysign(r * abs(math.sin(t)) ** (2 / ex), t)
        pxx = r * abs(math.cos(t)) ** (2 / ex)
        cylinder("rivet", 0.06, 0.08, (cx + s * pxx, py, 4.0), EDGE, verts=6, rot=(0, 90 * s, th * s))


def chestplate():
    """Dark-iron cuirass with bronze bands, rune emblem low on the belly and a short mail skirt."""
    box("shell", (2.08, 1.22, 1.6), (0, 0, 3.2), IRON, bevel=0.14, segments=2)
    box("bandTop", (2.12, 1.26, 0.08), (0, 0, 3.96), BRONZE, bevel=0.025)
    box("bandLow", (2.12, 1.26, 0.1), (0, 0, 2.46), BRONZE, bevel=0.03)
    for s in (1, -1):
        for z in (2.72, 2.92, 3.12):
            box("rib", (0.46, 0.06, 0.1), (0.7 * s, -0.62, z), EDGE, bevel=0.02, rot=(0, 0, 6 * s))
        box("sidePlate", (0.05, 0.8, 1.1), (1.05 * s, 0, 3.2), STONE, bevel=0.02)
    # Belly emblem (below the beard tip): bronze octagon, stone inset, amber rune.
    octo = [(0.24 * math.sin(math.radians(22.5 + 45 * i)), 0.24 * math.cos(math.radians(22.5 + 45 * i)))
            for i in range(8)]
    outline_plate("emblem", octo, 0.05, (0, -0.66, 2.72), BRONZE, bevel=0.012)
    outline_plate("inset", [(x * 0.72, z * 0.72) for x, z in octo], 0.03, (0, -0.69, 2.72), STONE)
    rune((0, -0.705, 2.72), 0.26, "front", width=0.045, depth=0.03)
    box("backRidge", (0.34, 0.1, 1.2), (0, 0.62, 3.25), EDGE, bevel=0.04)
    loft("mail", [(1.06, 0.68, 1.64), (1.03, 0.64, 2.0), (1.02, 0.61, 2.42)], MAIL, segments=16,
         exponent=6.0, thickness=0.04)
    loft("mailHem", [(1.09, 0.71, 1.6), (1.08, 0.7, 1.7)], BRONZE, segments=16, exponent=6.0, thickness=0.03)


def apron():
    """Heavy leather smith apron hanging from the belt (front only)."""
    box("apron", (1.12, 0.07, 0.98), (0, -0.765, 1.53), LEATHER_D, bevel=0.03, top_scale=(1.12, 1.0))
    for s in (1, -1):
        box("edge", (0.06, 0.08, 0.92), (0.58 * s, -0.77, 1.54), BRONZE_D, bevel=0.015, rot=(0, 3.5 * s, 0))
    box("hem", (1.08, 0.08, 0.07), (0, -0.77, 1.08), BRONZE_D, bevel=0.015)
    # Hammer-and-anvil tool mark (bronze) and a stone patch.
    box("patch", (0.5, 0.04, 0.42), (0, -0.81, 1.52), STONE, bevel=0.02)
    box("hHandle", (0.07, 0.04, 0.34), (0, -0.835, 1.5), BRONZE, bevel=0.01, rot=(0, 30, 0))
    box("hHead", (0.24, 0.05, 0.1), (0.07, -0.84, 1.63), BRONZE, bevel=0.015, rot=(0, 30, 0))
    for x in (-0.4, 0.4):
        ico("rivet", 0.045, (x, -0.81, 1.92), EDGE)


def belt():
    """Broad leather belt with bronze edges, a big rune buckle and two side pouches."""
    z = 2.2
    # Width kept near the torso (2.0) so the band does not cut deep into the hanging gloves.
    box("band", (2.14, 1.46, 0.42), (0, 0, z), LEATHER, bevel=0.05)
    for dz in (-0.2, 0.2):
        box("edge", (2.18, 1.5, 0.05), (0, 0, z + dz), BRONZE_D, bevel=0.015)
    box("buckle", (0.62, 0.1, 0.54), (0, -0.78, z), BRONZE, bevel=0.05)
    box("inset", (0.4, 0.05, 0.34), (0, -0.835, z), STONE, bevel=0.02)
    rune((0, -0.86, z), 0.26, "front", width=0.045, depth=0.03)
    for x in (0.52, 0.72, -0.52, -0.72):
        ico("stud", 0.06, (x, -0.75, z), BRONZE, scale=(1, 0.6, 1))
    for s in (1, -1):
        box("pouch", (0.32, 0.24, 0.38), (0.8 * s, -0.84, 1.98), LEATHER_D, bevel=0.05)
        box("flap", (0.34, 0.27, 0.12), (0.8 * s, -0.85, 2.14), LEATHER, bevel=0.03)


def bracer(s):
    """Iron bracer with bronze bands and an outer rune plate; leather glove with knuckle plate."""
    x = 1.5 * s
    box("cuff", (1.12, 1.16, 0.72), (x, 0, 2.66), IRON, bevel=0.09)
    for z in (3.0, 2.32):
        box("band", (1.16, 1.2, 0.08), (x, 0, z), BRONZE, bevel=0.025)
    box("plate", (0.08, 0.66, 0.46), (2.1 * s, 0, 2.66), STONE, bevel=0.025)
    rune((2.15 * s, 0, 2.66), 0.32, "+x" if s > 0 else "-x", width=0.05, depth=0.03)
    box("glove", (1.1, 1.12, 0.34), (x, 0, 2.13), LEATHER_D, bevel=0.08)
    box("knuckle", (0.1, 0.9, 0.2), (2.07 * s, 0, 2.13), EDGE, bevel=0.03)


def boot(s):
    """Heavy dwarf boot: stone sole, iron toecap and shin plate, leather shaft, bronze cuff."""
    x = 0.5 * s
    box("sole", (1.18, 1.38, 0.08), (x, -0.1, 0.04), STONE, bevel=0.02)
    box("foot", (1.14, 1.32, 0.36), (x, -0.1, 0.24), LEATHER_D, bevel=0.07)
    box("toecap", (1.04, 0.34, 0.3), (x, -0.66, 0.24), IRON, bevel=0.07)
    box("shaft", (1.12, 1.12, 0.62), (x, 0, 0.66), LEATHER, bevel=0.07)
    box("cuff", (1.2, 1.2, 0.16), (x, 0, 1.0), BRONZE_D, bevel=0.04)
    box("shin", (0.62, 0.1, 0.5), (x, -0.6, 0.68), IRON, bevel=0.04)
    ico("rivet", 0.06, (x, -0.66, 0.84), BRONZE, scale=(1, 0.6, 1))
    box("strap", (1.16, 1.16, 0.06), (x, 0, 0.46), LEATHER_D, bevel=0.015)


# --------------------------------------------------------------------------- registry
# (id, name, attachment, slot folder, builder, replaces procedural parts, max triangles)
ACCESSORIES = [
    ("CHR-DWF-001", "Dwarf_Helmet", "HairAttachment", "Hair", helmet, ["Hair"], MAX_SMALL_TRIS),
    ("CHR-DWF-002", "Dwarf_Beard", "FaceFrontAttachment", "Faces", beard, ["Beard"], MAX_LARGE_TRIS),
    ("CHR-DWF-003", "Dwarf_BeardBraid_L", "FaceFrontAttachment", "Faces", lambda: beard_braid(1),
     ["BeardBraid"], MAX_SMALL_TRIS),
    ("CHR-DWF-004", "Dwarf_BeardBraid_R", "FaceFrontAttachment", "Faces", lambda: beard_braid(-1),
     ["BeardBraid"], MAX_SMALL_TRIS),
    ("CHR-DWF-005", "Dwarf_Pauldron_L", "LeftShoulderAttachment", "Armor", lambda: pauldron(1),
     ["ShoulderGuard"], MAX_SMALL_TRIS),
    ("CHR-DWF-006", "Dwarf_Pauldron_R", "RightShoulderAttachment", "Armor", lambda: pauldron(-1),
     ["ShoulderGuard"], MAX_SMALL_TRIS),
    ("CHR-DWF-007", "Dwarf_Chestplate", "BodyFrontAttachment", "Armor", chestplate, [], MAX_LARGE_TRIS),
    ("CHR-DWF-008", "Dwarf_Apron", "WaistFrontAttachment", "Clothing", apron, [], MAX_SMALL_TRIS),
    ("CHR-DWF-009", "Dwarf_Belt", "WaistFrontAttachment", "Clothing", belt, ["Belt"], MAX_SMALL_TRIS),
    ("CHR-DWF-010", "Dwarf_Bracer_L", "LeftGripAttachment", "Armor", lambda: bracer(1), [], MAX_SMALL_TRIS),
    ("CHR-DWF-011", "Dwarf_Bracer_R", "RightGripAttachment", "Armor", lambda: bracer(-1), [], MAX_SMALL_TRIS),
    ("CHR-DWF-012", "Dwarf_Boot_L", "LeftFootAttachment", "Armor", lambda: boot(1), [], MAX_SMALL_TRIS),
    ("CHR-DWF-013", "Dwarf_Boot_R", "RightFootAttachment", "Armor", lambda: boot(-1), [], MAX_SMALL_TRIS),
    ("CHR-DWF-014", "Dwarf_Goggles", "HatAttachment", "Accessories", goggles, [], MAX_SMALL_TRIS),
]
SETS = [SET_TOKEN]


def members(set_name):
    return [a[1] for a in ACCESSORIES] if set_name == SET_TOKEN else []


# --------------------------------------------------------------------------- main
def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="dwarf.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--export", default=None)
    p.add_argument("--report", default=None, help="QA report JSON path")
    p.add_argument("--threads", type=int, default=4)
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
    for aid, name, attachment, slot, builder, replaces, max_tris in ACCESSORIES:
        builder()
        root, obj = cc.assemble_accessory(library, name, attachment,
                                          meta={"id": aid, "sets": SET_TOKEN, "slot": slot,
                                                "replaces": ",".join(replaces), "max_triangles": max_tris})
        results.append((aid, name, attachment, slot, replaces, max_tris, root, obj))
    scratch = bpy.data.collections.get("_build_scratch")
    if scratch is not None:
        if scratch.objects:
            raise RuntimeError("unassembled parts left over")
        bpy.data.collections.remove(scratch)
    return library, dummy, results


def qa(results):
    report = {"accessories": {}, "sets": {}, "errors": []}
    names = set()
    for aid, name, attachment, slot, replaces, max_tris, root, obj in results:
        r = cc.qa_mesh(obj, max_tris=max_tris)
        r["max_triangles"] = max_tris
        report["accessories"][name] = r
        report["errors"] += [f"{name}: {e}" for e in r["errors"]]
        if not name.startswith("Dwarf_") or name in names:
            report["errors"].append(f"{name}: name not Dwarf_-prefixed or not unique")
        names.add(name)
        for mat in r["material_names"]:
            if not mat.startswith("Dwarf_"):
                report["errors"].append(f"{name}: material {mat} not Dwarf_-prefixed")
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
            "slotFolder": slot, "sets": [SET_TOKEN], "setsAttribute": SET_TOKEN, "replaces": replaces,
            "maxTriangles": max_tris,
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
        "description": "Stage 2 Dwarf accessory kit 'Eisenwaechter' for the standard R15 avatar (rigid accessories, "
                       "flat colours). Static generator output, not production art; Studio fitting unverified.",
        "source": SOURCE_REL,
        "generator": "tools/gen/characters/dwarf.py",
        "provenance": "procedural (generated by the script above; concept boards used as style reference only, "
                      "not copied or embedded)",
        "race": "Dwarf",
        "world": "Ironpeak",
        "units": {"blender": "metre", "studM": cc.STUD_M},
        "forwardAxisBlender": "-Y",
        "referenceRig": "approximate default blocky R15 (not measured in Studio)",
        "budgets": {"maxTrianglesSmallAccessory": MAX_SMALL_TRIS, "maxTrianglesLargeAccessory": MAX_LARGE_TRIS,
                    "largeAccessories": [a[1] for a in ACCESSORIES if a[6] == MAX_LARGE_TRIS],
                    "maxTrianglesEisenwaechterSet": MAX_SET_TRIS, "maxMaterialsPerAccessory": 6,
                    "note": "kit-specific project targets set for this work package, not verified Roblox limits"},
        "replacesVocabulary": ["Hair", "Beard", "BeardBraid", "ShoulderGuard", "Belt"],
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
            "Dwarf_Goggles sit on the Dwarf_Helmet dome; worn without the helmet they float above the head.",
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


def render(library, dummy, out_dir, threads):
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
    full = members(SET_TOKEN)
    lo, hi = stage([(SET_TOKEN, full)], 0)
    files = cc.render_views(out, "eisenwaechter-", lo, hi, threads=threads)
    head = ["Dwarf_Helmet", "Dwarf_Goggles", "Dwarf_Beard", "Dwarf_BeardBraid_L", "Dwarf_BeardBraid_R"]
    lo, hi = stage([("head", head)], 0)
    lo.z = 2.4 * cc.STUD_M
    files += cc.render_views(out, "head-", lo, hi, threads=threads, margin=1.08)
    figs = [("bare", []), ("beard", ["Dwarf_Beard", "Dwarf_BeardBraid_L", "Dwarf_BeardBraid_R"]),
            ("full", full)]
    lo, hi = stage(figs, 1.4)
    files += cc.render_views(out, "lineup-", lo, hi, views=("front", "three-quarter", "back"),
                             resolution=(1400, 640), margin=1.06, threads=threads)
    return files


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    library, dummy, results = build()
    report = qa(results)
    for name, r in report["accessories"].items():
        print(f"QA {name:20s} tris={r['triangles']:4d}/{r['max_triangles']} mats={r['materials']} "
              f"errors={r['errors']}")
    for s, v in report["sets"].items():
        print(f"SET {s:14s} tris={v['triangles']}/{MAX_SET_TRIS}")
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    specs(results, report, args.specs)
    # Resolve against the shell's cwd: Blender would resolve a relative render path against the drive root.
    if args.export:
        for result in results:
            print("EXPORT", cc.export_fbx(result[6], Path(args.export).resolve()))
    if args.render:
        for f in render(library, dummy, Path(args.render).resolve(), args.threads):
            print("RENDER", f)


main()
