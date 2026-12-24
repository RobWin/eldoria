"""Parametric bow generator (bandit short bow B09, elven yew recurve E14, human hunting crossbow H14, their ammunition).

One parameter table per asset id (PARAMS) and one set of hooks per family (FAMILIES: builder, file checks,
expectations, render shots, spec texts). Local build only: no upload, no Studio, no src/ edits. Runs inside Blender's
bundled Python (set PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_bow_set.py -- --only eldoria-weapon-bow-bandit-shortbow-v1 [--force]

  --force       overwrite an existing .blend and spec (refused otherwise); needs --only
  --hash-only   build in memory, compare the mesh hash with the spec, write nothing

Frames of the bows (metres unless noted; 1 stud = 0.28 m)
  build (.blend)      limbs Z (upper tip +Z), arrow flies toward +Y, string on -Y, thickness X, origin =
                      grip centre. The arrow rest is on -X: the left side for a right-handed archer.
  raw FBX             (x, y, z) of the build frame, in cm: upper tip raw +Z, string raw -Y, rest raw -X.
  predicted rendered  (-x, y, -z): upper tip on part-local -Z like the other weapon sets. PREDICTED only,
                      derived from their convention, not measured in Studio for this mesh.
Frames of the crossbow: the same three mappings; stock Z (muzzle +Z), flight groove +Y, trigger -Y, prod across X,
so the predicted rendered muzzle is part-local -Z with the top on +Y.
Frames of the arrows and the bolt: the same three mappings; shaft Z (tip +Z), string direction X, cock vane +Y, origin =
seat of the nock on the string. Their build also lays them on the weapons named in "fits" (check_fit).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402

COLOR_ATTR = "EldoriaBake"
CM = 100.0
MAX_MATERIALS = 5

PARAMS = {
    "eldoria-weapon-bow-bandit-shortbow-v1": {
        "family": "selfbow",
        "name": "Bandit short bow v1",
        "arsenalId": "B09",
        "lengthStuds": 4.0,
        "maxTris": 1500,
        "seed": 9,
        "sides": 8,  # points per stave cross-section
        # upper limb, mirrored for the lower one: z, centre line y, half width x, half thickness y
        "limb": [
            (0.000, 0.000, 0.0170, 0.0190), (0.060, 0.000, 0.0200, 0.0195), (0.130, -0.004, 0.0235, 0.0165),
            (0.210, -0.022, 0.0225, 0.0140), (0.300, -0.057, 0.0200, 0.0125), (0.390, -0.105, 0.0165, 0.0112),
            (0.460, -0.144, 0.0135, 0.0102), (0.500, -0.157, 0.0120, 0.0096), (0.530, -0.153, 0.0112, 0.0092),
            (0.560, -0.134, 0.0085, 0.0075),
        ],
        "stations": [0.035, 0.060, 0.095, 0.130, 0.175, 0.220, 0.270, 0.320, 0.370, 0.415, 0.455, 0.485, 0.503],
        "wobble": 0.0022,
        "nockZ": 0.522,
        "nockGroove": 0.0068,
        "gripHalf": 0.056,
        "gripTurns": 6,
        "shelfZ": 0.070,
        "shelfTop": 0.128,
        "shelfCutX": -0.0045,
        "stringRadius": 0.0030,
        "bindings": [(0.185, 0.017, 3), (-0.155, 0.015, 3), (-0.330, 0.026, 4)],  # z, half length, coils
        "stubs": [(0.292, 1), (-0.243, -1)],  # pruned twig: z, x side
        "materials": {
            "wood": ("Bow | rough wood", "#80592F", 0.85), "dark": ("Bow | dark wood", "#4C321F", 0.8),
            "cut": ("Bow | cut wood", "#D2A468", 0.8), "leather": ("Bow | dark leather", "#452A1E", 0.75),
            "hemp": ("Bow | hemp", "#BBA373", 0.95),
        },
        # material keys the FBX read-back looks for; "notch" is None when the cut has no colour of its own
        "roles": {"stave": ("wood", "dark", "cut"), "notch": "cut", "pad": "leather", "string": "hemp"},
        "attachmentNote": "a MeshPart pivots on its bbox centre, so use fromBboxCentre for Attachment.Position. "
                          "ArrowNock is the string centre and lies below the rest; stringLevelWithRest is the point "
                          "on the string that keeps the arrow level.",
    },
    "eldoria-weapon-bow-elf-yewrecurve-v1": {
        "family": "recurve",
        "name": "Elven yew recurve bow v1",
        "arsenalId": "E14",
        "lengthStuds": 5.0,
        "maxTris": 1500,
        "seed": 14,
        "sides": 10,
        # z, centre line y, half width x, half thickness y; the last row lies beyond the tip so the slope stays true
        "limb": [
            (0.000, 0.000, 0.0130, 0.0170), (0.060, 0.001, 0.0138, 0.0172), (0.105, 0.006, 0.0165, 0.0180),
            (0.150, 0.009, 0.0165, 0.0158), (0.200, 0.003, 0.0178, 0.0122), (0.290, -0.030, 0.0185, 0.0104),
            (0.390, -0.084, 0.0165, 0.0094), (0.480, -0.136, 0.0138, 0.0086), (0.545, -0.164, 0.0116, 0.0082),
            (0.590, -0.170, 0.0102, 0.0080), (0.628, -0.158, 0.0090, 0.0078), (0.660, -0.128, 0.0080, 0.0076),
            (0.685, -0.088, 0.0074, 0.0074), (0.700, -0.056, 0.0070, 0.0072), (0.712, -0.030, 0.0070, 0.0072),
        ],
        "wobble": 0.0,
        "stations": [0.020, 0.110, 0.155, 0.205, 0.270, 0.360, 0.450, 0.515, 0.556, 0.586, 0.612, 0.633, 0.652],
        "skip": [0.020, -0.155],  # stations left out on one side only, to stay under the cap
        "tip": 0.692,
        "nockZ": 0.671,
        "nockGroove": 0.0042,
        "gripHalf": 0.055,
        "gripTurns": 4,
        "shelfZ": 0.072,
        "shelfTop": 0.132,
        "shelfCutX": -0.0035,
        "stringRadius": 0.0025,
        # z, half length, (material per segment)
        "bindings": [(0.176, 0.013, ("silver", "leather", "silver")), (-0.176, 0.013, ("silver", "leather", "silver")),
                     (0.500, 0.011, ("silver", "silver")), (-0.500, 0.011, ("silver", "silver"))],
        # look: elf section header of the weapon arsenal plan ("pale steel, silver, green leather, pale wood"); green is
        # common.py PALETTES silverwood "cloth", silver is neutral "silver"
        "grain": 0.35,
        "handled": 0.12,
        "materials": {
            "wood": ("Elf bow | pale yew", "#E2C38E", 0.6), "dark": ("Elf bow | dark laminate", "#5F3D25", 0.55),
            "leather": ("Elf bow | green leather", "#3D6B52", 0.7),
            "silver": ("Elf bow | silver thread", "#C9D0D8", 0.35, 1.0),
            "string": ("Elf bow | pale string", "#E4DDC8", 0.8),
        },
        "roles": {"stave": ("wood", "dark"), "notch": None, "pad": "leather", "string": "string"},
        "levelNock": True,
        "attachmentNote": "a MeshPart pivots on its bbox centre, so use fromBboxCentre for Attachment.Position. "
                          "ArrowNock already is the point on the string level with the rest (same height as Muzzle), "
                          "so the arrow is level; stringCentre is the point opposite the grip.",
        "views": [("detail-nock", (-1, -0.7, 0.3), "stringUpperEnd", 0.12),
                  ("detail-tip", (1, 0, 0), "stringUpperLift", 0.26)],
    },
    "eldoria-weapon-crossbow-human-hunting-v1": {
        "family": "crossbow",
        "name": "Human hunting crossbow v1",
        "arsenalId": "H14",
        "lengthStuds": 3.0,  # butt to stirrup
        "maxTris": 1500,
        "seed": 14,
        # stock cross-sections: z, top y, bottom y, half width, top edge cut, bottom edge cut, groove depth, zone
        "deck": 0.034,
        "stock": [
            (-0.3050, 0.0060, -0.0800, 0.0190, 0.005, 0.010, 0.0, "plate"),
            (-0.3005, 0.0105, -0.0865, 0.0225, 0.005, 0.012, 0.0, "plate"),
            (-0.2920, 0.0110, -0.0855, 0.0225, 0.005, 0.012, 0.0, "stock"),
            (-0.2300, 0.0110, -0.0690, 0.0215, 0.006, 0.014, 0.0, "stock"),
            (-0.1500, 0.0110, -0.0430, 0.0195, 0.008, 0.013, 0.0, "stock"),
            (-0.0850, 0.0130, -0.0260, 0.0178, 0.010, 0.012, 0.0, "stock"),
            (-0.0450, 0.0165, -0.0205, 0.0170, 0.010, 0.011, 0.0, "stock"),
            (0.0000, 0.0190, -0.0190, 0.0170, 0.010, 0.011, 0.0, "stock"),
            (0.0400, 0.0230, -0.0225, 0.0185, 0.008, 0.010, 0.0, "stock"),
            (0.0600, 0.0340, -0.0250, 0.0215, 0.004, 0.007, 0.0, "stock"),
            (0.1235, 0.0340, -0.0250, 0.0225, 0.003, 0.007, 0.0, "stock"),
            (0.1245, 0.0340, -0.0250, 0.0225, 0.003, 0.007, 0.0050, "stock"),
            (0.1700, 0.0340, -0.0250, 0.0220, 0.003, 0.007, 0.0050, "stock"),
            (0.2150, 0.0340, -0.0180, 0.0195, 0.003, 0.008, 0.0050, "stock"),
            (0.3000, 0.0340, -0.0130, 0.0180, 0.003, 0.009, 0.0050, "stock"),
            (0.4000, 0.0340, -0.0130, 0.0185, 0.003, 0.009, 0.0050, "stock"),
            (0.4230, 0.0340, -0.0160, 0.0220, 0.003, 0.006, 0.0050, "stock"),
            (0.4700, 0.0340, -0.0160, 0.0220, 0.003, 0.006, 0.0050, "stock"),
        ],
        "grooveHalf": (0.0030, 0.0055),  # half width at the bottom and at the lips
        "gripHalf": 0.040,
        "gripTurns": 3,
        "nut": (0.032, 0.115),  # y, z of the roller nut axle
        "lockBand": (0.030, 0.165),
        "prodY": 0.009,
        "prodZ": 0.447,
        "prodSag": 0.074,
        # half of the prod: x, half height y, half thickness z (nock groove between the shoulder and the knob)
        "prod": [(0.000, 0.0165, 0.0062), (0.055, 0.0165, 0.0062), (0.110, 0.0150, 0.0058), (0.165, 0.0130, 0.0052),
                 (0.215, 0.0110, 0.0046), (0.258, 0.0095, 0.0042), (0.2705, 0.0092, 0.0042), (0.2730, 0.0054, 0.0028),
                 (0.2790, 0.0054, 0.0028), (0.2815, 0.0090, 0.0042), (0.2900, 0.0052, 0.0024)],
        "nockX": 0.276,
        "stringRadius": 0.0030,
        "stringGap": 0.0012,  # serving above the stock
        "foreGripZ": 0.270,
        "grain": 0.6,
        "handled": 0.15,
        "materials": {
            "wood": ("Crossbow | oiled wood", "#7E5431", 0.6), "steel": ("Crossbow | steel", "#8D949C", 0.35, 1.0),
            "leather": ("Crossbow | dark leather", "#3A2618", 0.75), "horn": ("Crossbow | horn", "#D9CFB4", 0.5),
            "cord": ("Crossbow | cord", "#C8B48A", 0.9),
        },
        "roles": {"stock": "wood", "metal": "steel", "wrap": "leather", "nut": "horn", "string": "cord"},
        "attachmentNote": "a MeshPart pivots on its bbox centre, so use fromBboxCentre for Attachment.Position. "
                          "ArrowNock is the string seat of the nut (cocked position); Muzzle is above the bolt rest at "
                          "the same x and y, so the bolt lies parallel to the stock. The modelled string is uncocked: "
                          "stringCentre is its middle.",
    },
    "eldoria-weapon-arrow-plain-v1": {
        "family": "projectile",
        "name": "Plain arrow v1",
        "lengthStuds": 2.7,
        "maxTris": 300,
        "seed": 21,
        "tipZ": 0.7505,
        "shaft": {"radius": 0.0042, "sides": 6, "z": [0.0120, 0.0165, 0.1250, 0.3300, 0.5400, 0.7000]},
        "nock": {"half": 0.0044, "outer": 0.0052, "slot": 0.0018, "prong": 0.0055, "end": 0.0140},
        "vanes": 3,
        "vaneHalf": 0.0007,
        # outline of one vane: z, distance from the shaft axis (the rows at 0.003 are inside the shaft)
        "vane": [(0.0190, 0.0030), (0.0200, 0.0165), (0.0380, 0.0185), (0.0700, 0.0150), (0.1000, 0.0085), (0.1130, 0.0030)],
        "bands": [(0.0165, 0.0050, 0.0010), (0.1110, 0.0060, 0.0011)],  # thread: z, half length, height above the shaft
        "socket": [(0.6830, 0.0055), (0.7030, 0.0042)],  # z, radius
        # diamond section of the head: z, half width x, half thickness y
        "head": [(0.6960, 0.0045, 0.0042), (0.7110, 0.0128, 0.0036), (0.7280, 0.0088, 0.0030), (0.7505, 0.0004, 0.0004)],
        "cockTint": (0.62, 0.36, 0.26),
        "materials": {
            "wood": ("Arrow | ash wood", "#B98D57", 0.7), "steel": ("Arrow | iron", "#7D8288", 0.45, 1.0),
            "vane": ("Arrow | goose feather", "#DAD3C2", 0.85), "wrap": ("Arrow | linen thread", "#8C6F45", 0.9),
        },
        "fits": ["eldoria-weapon-bow-bandit-shortbow-v1", "eldoria-weapon-bow-elf-yewrecurve-v1"],
    },
    "eldoria-weapon-arrow-war-v1": {
        "family": "projectile",
        "name": "War arrow v1",
        "lengthStuds": 2.7,
        "maxTris": 300,
        "seed": 22,
        "tipZ": 0.7505,
        "shaft": {"radius": 0.0044, "sides": 6, "z": [0.0120, 0.0165, 0.1450, 0.3300, 0.5400, 0.6900]},
        "nock": {"half": 0.0046, "outer": 0.0054, "slot": 0.0018, "prong": 0.0055, "end": 0.0140},
        "vanes": 3,
        "vaneHalf": 0.0008,
        "vane": [(0.0230, 0.0030), (0.0180, 0.0175), (0.0300, 0.0190), (0.1420, 0.0055), (0.1440, 0.0030)],
        "bands": [(0.0165, 0.0050, 0.0011), (0.1410, 0.0070, 0.0013)],
        "socket": [(0.6620, 0.0063), (0.6900, 0.0050)],
        "head": [(0.6820, 0.0050, 0.0050), (0.7020, 0.0078, 0.0066), (0.7260, 0.0062, 0.0050), (0.7505, 0.0004, 0.0004)],
        # outline of one barb plate: x, z (mirrored for the other side)
        "barb": [(0.0020, 0.7440), (0.0125, 0.7170), (0.0195, 0.6780), (0.0125, 0.6900), (0.0030, 0.7030)],
        "barbHalf": 0.0014,
        "materials": {
            "wood": ("War arrow | stained wood", "#5E3F28", 0.7), "steel": ("War arrow | steel", "#A7AEB6", 0.35, 1.0),
            "vane": ("War arrow | raven feather", "#2B2D36", 0.8), "wrap": ("War arrow | red thread", "#7E2620", 0.85),
        },
        "fits": ["eldoria-weapon-bow-bandit-shortbow-v1", "eldoria-weapon-bow-elf-yewrecurve-v1"],
    },
    "eldoria-weapon-arrow-fire-v1": {
        "family": "projectile",
        "name": "Fire arrow v1",
        "lengthStuds": 2.7,
        "maxTris": 300,
        "seed": 23,
        "tipZ": 0.7505,
        "shaft": {"radius": 0.0042, "sides": 6, "z": [0.0120, 0.0165, 0.1150, 0.4300, 0.5700, 0.7000]},
        "nock": {"half": 0.0044, "outer": 0.0052, "slot": 0.0018, "prong": 0.0055, "end": 0.0140},
        "vanes": 3,
        "vaneHalf": 0.0007,
        # singed: a notch is burnt into the outer edge and the front half is lower
        "vane": [(0.0190, 0.0030), (0.0210, 0.0170), (0.0480, 0.0165), (0.0560, 0.0095), (0.0720, 0.0125), (0.0960, 0.0030)],
        "bands": [(0.0980, 0.0070, 0.0012)],
        "socket": None,
        "head": [(0.7000, 0.0052, 0.0052), (0.7180, 0.0068, 0.0068), (0.7505, 0.0004, 0.0004)],
        # pitch-soaked wrap: z, radius (ridge and valley alternate), leaning by "lean" across its width
        "pitch": [(0.6260, 0.0036), (0.6360, 0.0105), (0.6470, 0.0088), (0.6600, 0.0135), (0.6730, 0.0108),
                  (0.6870, 0.0134), (0.7090, 0.0040)],
        "lean": 0.0050,
        "char": (0.4300, 0.6000),  # the shaft darkens from the first to the second z
        "materials": {
            "wood": ("Fire arrow | ash wood", "#A87C4B", 0.75), "steel": ("Fire arrow | sooty iron", "#55565A", 0.6, 1.0),
            "vane": ("Fire arrow | scorched feather", "#A58B68", 0.9), "wrap": ("Fire arrow | pitch cloth", "#3A2A20", 0.95),
        },
        "fits": ["eldoria-weapon-bow-bandit-shortbow-v1", "eldoria-weapon-bow-elf-yewrecurve-v1"],
    },
    "eldoria-weapon-bolt-crossbow-v1": {
        "family": "projectile",
        "name": "Crossbow bolt v1",
        "lengthStuds": 1.35,
        "maxTris": 250,
        "seed": 24,
        "tipZ": 0.3780,
        "shaft": {"radius": 0.0062, "sides": 8, "z": [0.0150, 0.1200, 0.2300, 0.3380]},
        # flattened butt that fits between the two halves of the nut: z, half width x, half height y
        "butt": [(0.0000, 0.0034, 0.0038), (0.0025, 0.0034, 0.0042), (0.0088, 0.0034, 0.0055)],
        "vanes": 2,
        "vaneHalf": 0.0009,
        "vane": [(0.0240, 0.0040), (0.0220, 0.0180), (0.0420, 0.0190), (0.1080, 0.0085), (0.1140, 0.0040)],
        "bands": [(0.1150, 0.0050, 0.0008)],
        "socket": [(0.3220, 0.0069), (0.3500, 0.0060)],
        "head": [(0.3460, 0.0060, 0.0060), (0.3525, 0.0108, 0.0108), (0.3780, 0.0004, 0.0004)],
        "materials": {
            "wood": ("Bolt | oak wood", "#8A6238", 0.7), "steel": ("Bolt | steel", "#8D949C", 0.4, 1.0),
            "vane": ("Bolt | leather vane", "#6E3B26", 0.8), "wrap": ("Bolt | cord", "#C8B48A", 0.9),
        },
        "fits": ["eldoria-weapon-crossbow-human-hunting-v1"],
    },
}

# How a projectile lies on each weapon (read by check_fit): the axis runs from the nock point to Muzzle, raised by
# lift x shaft radius along up. Bows: both points lie on the top of the pad, so the axis is one radius higher. Crossbow:
# both points already lie on the bolt axis above the groove, so there is nothing to raise. rollX is the weapon direction of
# the projectile's X axis (nock slot, i.e. the string direction); it puts the cock vane on the side away from the riser.
FIT = {
    "eldoria-weapon-bow-bandit-shortbow-v1": {"nock": "stringLevelWithRest", "lift": 1.0, "up": (0, 0, 1),
                                              "rollX": (0, 0, -1), "pad": "arrow rest"},
    "eldoria-weapon-bow-elf-yewrecurve-v1": {"nock": "ArrowNock", "lift": 1.0, "up": (0, 0, 1), "rollX": (0, 0, -1),
                                             "pad": "arrow rest"},
    "eldoria-weapon-crossbow-human-hunting-v1": {"nock": "ArrowNock", "lift": 0.0, "up": (0, 1, 0), "rollX": (1, 0, 0),
                                                 "pad": "bolt rest"},
}
FIT_EXCLUDED = ("the bowstring is left out: the crossbow string is modelled uncocked and crosses the bolt axis, and the "
                "serving of the short bow (radius 4.65 mm) and of the recurve (radius 3.75 mm, slot half-width 1.8 mm) is wider than any nock slot")
PAD_GAP_MAX = 0.001


# ---------------------------------------------------------------- helpers
def r(x, nd=4):
    return round(float(x), nd) + 0.0


def vec(v, nd=4):
    return [r(c, nd) for c in v]


def both(v):
    return {"m": vec(v), "studs": vec([c / C.STUD for c in v], 3)}


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def rel(p):
    return Path(p).resolve().relative_to(REPO).as_posix()


def to_raw(v):
    """build -> raw FBX axes (metres)."""
    return Vector((v[0], v[1], v[2]))


def to_rendered(v):
    """build -> PREDICTED rendered part-local axes (metres)."""
    return Vector((-v[0], v[1], -v[2]))


def hermite(table, z, col):
    """C1 interpolation of table[*][col] over table[*][0], clamped at both ends."""
    n = len(table)
    if z <= table[0][0]:
        return table[0][col]
    if z >= table[-1][0]:
        return table[-1][col]
    i = next(k for k in range(n - 1) if z <= table[k + 1][0])

    def slope(k):
        a, b = max(k - 1, 0), min(k + 1, n - 1)
        return (table[b][col] - table[a][col]) / (table[b][0] - table[a][0]) if k else 0.0

    z0, z1 = table[i][0], table[i + 1][0]
    h = z1 - z0
    t = (z - z0) / h
    return ((2 * t ** 3 - 3 * t ** 2 + 1) * table[i][col] + (t ** 3 - 2 * t ** 2 + t) * h * slope(i)
            + (-2 * t ** 3 + 3 * t ** 2) * table[i + 1][col] + (t ** 3 - t ** 2) * h * slope(i + 1))


def mesh_hash(me):
    h = hashlib.sha256()
    h.update(json.dumps([round(c, 6) for v in me.vertices for c in v.co]).encode())
    h.update(json.dumps([list(p.vertices) + [p.material_index] for p in me.polygons]).encode())
    ca = me.color_attributes[COLOR_ATTR]
    h.update(json.dumps([[round(c, 4) for c in d.color] for d in ca.data]).encode())
    return h.hexdigest()


def tris_of(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


def skin(rings, mat_of=None):
    """Closed loft through equally sized rings; mat_of(ring index, side index) -> material index."""
    bm = bmesh.new()
    vr = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(rings[0])
    for i, (a, b) in enumerate(zip(vr, vr[1:])):
        for k in range(n):
            f = bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
            f.material_index = mat_of(i, k) if mat_of else 0
    lo, hi = bm.faces.new(list(reversed(vr[0]))), bm.faces.new(vr[-1])
    if mat_of:
        lo.material_index, hi.material_index = mat_of(0, 0), mat_of(len(rings) - 2, 0)
    return bm


# ---------------------------------------------------------------- self bow
class Limb:
    """Centre line and cross-section of the whole stave (z may be negative = lower limb)."""

    def __init__(self, P):
        self.P, self.t = P, P["limb"]

    def centre(self, z):
        # the wobble fades out at the grip and at the nocks, so the string stays in the plane x = 0
        a = abs(z)
        fade = max(0.0, math.sin(math.pi * min(1.0, max(0.0, (a - 0.09) / (self.P["nockZ"] - 0.09)))))
        seed = self.P["seed"]
        wx = noise.noise(Vector((z * 9.0, seed * 1.7, 0.3))) * self.P["wobble"] * 2.0 * fade
        wy = noise.noise(Vector((z * 11.0, 4.1, seed * 2.3))) * self.P["wobble"] * fade
        return Vector((wx, hermite(self.t, a, 1) + wy, z))

    def half(self, z):
        return hermite(self.t, abs(z), 2), hermite(self.t, abs(z), 3)

    def normal(self, z):
        """Unit normal in the YZ plane toward the back of the bow (+Y at the grip)."""
        d = self.centre(z + 0.004) - self.centre(z - 0.004)
        return Vector((0.0, d.z, -d.y)).normalized()

    def ring(self, z, hw, ht, tilt=0.0, jitter=0.0, xcut=None):
        """P["sides"] points round the stave; k counter-clockwise seen from +Z, starting next to +X."""
        half = 180.0 / self.P["sides"]
        c, n = self.centre(z), self.normal(z)
        t = Vector((1, 0, 0)).cross(n)
        out = []
        for k in range(self.P["sides"]):
            a = math.radians(half + 2 * half * k)
            px, py = math.cos(a) / math.cos(math.radians(half)), math.sin(a) / math.cos(math.radians(half))
            j = 1.0 + jitter * noise.noise(Vector((z * 31.0, k * 2.7, self.P["seed"] * 0.9)))
            p = c + Vector((px * hw * j, 0, 0)) + n * (py * ht * j) + t * (tilt * (px + 0.8 * py))
            if xcut is not None:
                p.x = max(p.x, xcut)
            out.append(p)
        return out


def side_sets(n):
    """Index sets for an n-sided ring: faces on -X, belly faces (string side), rearmost and next ring points."""
    step = 2 * math.pi / n
    sf = [math.sin(step * (k + 1)) for k in range(n)]  # face k lies between the points k and k + 1
    sv = [math.sin(step * (k + 0.5)) for k in range(n)]
    left = n // 2 - 1
    return {"left": {left - 1, left, left + 1}, "belly": {k for k in range(n) if sf[k] < -0.5},
            "flank": {left, n - 1}, "rear": {k for k in range(n) if sv[k] < -0.8},
            "nearRear": {k for k in range(n) if -0.8 <= sv[k] < -0.2}}


def add_coils(a, limb, name, z0, half, coils, mat, over, tilt=0.0, crest=0.5, valley=0.2, swell=0.0,
              sink=0.003):
    """Wrapped cord (crest 0.5) or overlapping strap (crest near 1): a ridged sleeve, one ridge per coil."""
    rings = []
    pitch = 2 * half / coils

    def add(z, grow):
        hw, ht = limb.half(z)
        grow += swell * math.cos(0.5 * math.pi * (z - z0) / half)
        rings.append(limb.ring(z, hw + grow, ht + grow, tilt=tilt))

    add(z0 - half, -sink)
    for i in range(coils):
        zb = z0 - half + i * pitch
        add(zb + crest * pitch, over)
        if i < coils - 1:
            add(zb + pitch, over * valley)
    add(z0 + half, -sink)
    return C.emit(a, name, skin(rings), mat, smooth=True, angle=28)


def build_selfbow(a, P):
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    limb = Limb(P)
    S = side_sets(P["sides"])
    nz, groove = P["nockZ"], P["nockGroove"]
    tip = P["limb"][-1][0]

    # stave: one closed loft from the lower to the upper tip, notch cut into the -X side above the grip
    st = []  # z, half width, half thickness, x cut, zone
    for s in (-1, 1):
        for z in P["stations"]:
            if s > 0 and P["shelfZ"] - 0.012 < z < P["shelfTop"] + 0.012:
                continue
            st.append((s * z, *limb.half(z), None, "limb"))
        for dz, w in ((-0.0115, None), (-0.0055, groove), (0.0055, groove), (0.0115, None)):
            hw, ht = limb.half(nz + dz)
            st.append((s * (nz + dz), w or hw, ht, None, "tip" if dz > 0 else "limb"))
        hw, ht = limb.half(tip)
        st.append((s * (tip - 0.010), hw * 1.12, ht * 1.08, None, "tip"))
        st.append((s * tip, hw * 0.55, ht * 0.55, None, "tip"))
    sz, top, cut = P["shelfZ"], P["shelfTop"], P["shelfCutX"]
    for z, x, zone in ((sz - 0.001, None, "ledge"), (sz, cut, "cut"), (0.5 * (sz + top), cut, "cut"),
                       (top, cut, "cut"), (top + 0.022, None, "limb")):
        st.append((z, *limb.half(z), x, zone))
    st.sort(key=lambda s: s[0])
    rings = [limb.ring(z, hw, ht, jitter=0.0 if abs(z) < 0.15 or abs(z) > 0.49 else 0.16, xcut=x)
             for z, hw, ht, x, _ in st]

    def mat_of(i, k):
        z0, z1 = st[i], st[i + 1]
        if (z0[4] == "tip" and z1[4] == "tip"):
            return 1
        if "cut" in (z0[4], z1[4]) and k in S["left"]:  # faces on -X
            return 2
        return 1 if k in S["belly"] else 0  # belly (string side) is the darker heartwood

    C.emit(a, "stave", skin(rings, mat_of), [M["wood"], M["dark"], M["cut"]], smooth=True, angle=38)

    # arrow rest: leather pad on the ledge, overhanging to -X
    hw, ht = limb.half(sz)
    pad = [(-hw - 0.0125, -0.013), (-hw - 0.0125, 0.013), (-hw + 0.004, 0.0165), (cut + 0.003, 0.0165),
           (cut + 0.003, -0.0165), (-hw + 0.004, -0.0165)]
    lo = [Vector((x * 0.96, y * 0.86, sz - (0.004 if x < -hw else 0.007))) for x, y in pad]
    mid = [Vector((x, y, sz + 0.0035 + (0.003 if x < -hw else 0.0))) for x, y in pad]
    C.emit(a, "arrow rest", skin([lo, mid]), M["leather"], smooth=False)
    rest = Vector((0.5 * (-hw + cut), 0.0, sz + 0.0035))

    # grip: leather strap wound at an angle, a thicker end roll at the bottom
    add_coils(a, limb, "grip wrap", 0.0, P["gripHalf"], P["gripTurns"], M["leather"], 0.0034, tilt=0.0065,
              crest=0.85, valley=0.3, swell=0.0028)
    for i, (z, half, coils) in enumerate(P["bindings"]):
        add_coils(a, limb, f"binding {i}", z, half, coils, M["hemp"], 0.0030, tilt=0.0012)

    # pruned twig stubs: rough, unworked wood
    for i, (z, side) in enumerate(P["stubs"]):
        hw, ht = limb.half(z)
        base = limb.centre(z) + Vector((side * hw * 0.75, 0.2 * ht, 0))
        d = Vector((side, 0.35, 0.55 if z > 0 else -0.55)).normalized()
        u = d.orthogonal().normalized()
        w = d.cross(u)
        rr = [[base + d * dist + (u * math.cos(2 * math.pi * k / 5) + w * math.sin(2 * math.pi * k / 5)) * rad
               for k in range(5)] for dist, rad in ((-0.004, 0.0088), (0.0125, 0.0058))]
        C.emit(a, f"twig stub {i}", skin(rr, lambda _i, _k: 0), M["cut"], smooth=False)

    # string: straight between the nocks, touching the belly just inside them like on a real recurved tip
    rad = P["stringRadius"]
    belly = min(p.y for z, hw, ht, _, _ in st if 0.46 < abs(z) <= nz for p in limb.ring(z, hw, ht))
    ys = belly - rad * 0.5
    serve = rad * 1.55
    prof = [(-nz, rad), (-0.052, rad), (-0.049, serve), (0.112, serve), (0.115, rad), (nz, rad)]
    srings = [[Vector((q * math.cos(math.pi * (0.25 + 0.5 * k)), ys + q * math.sin(math.pi * (0.25 + 0.5 * k)), z))
               for k in range(4)] for z, q in prof]
    C.emit(a, "string", skin(srings), M["hemp"], smooth=False)
    # string loops in the nock grooves, widened toward the string so that they carry it
    for s in (-1, 1):
        hw, ht = limb.half(nz)
        reach = (limb.centre(nz).y - ht) - (ys - rad)
        lrings = []
        for dz, g in ((-0.0085, -0.002), (-0.0045, 0.0034), (0.0, 0.0010), (0.0045, 0.0034),
                      (0.0085, -0.002)):
            ring = limb.ring(s * nz + dz, groove + g, ht + g)
            lrings.append([p + Vector((0, -reach if k in S["rear"] else (-0.4 * reach if k in S["nearRear"] else 0), 0))
                           for k, p in enumerate(ring)])
        C.emit(a, f"string loop {s}", skin(lrings), M["hemp"], smooth=True, angle=28)

    # clear gap between string and stave inside the nocks
    gap = min(p.y for z, hw, ht, _, _ in st if abs(z) < 0.40 for p in limb.ring(z, hw, ht)) - (ys + serve)
    if gap < 0.02:
        raise SystemExit(f"string too close to the stave: {gap:.4f} m")
    return {
        "grip": Vector((0, 0, 0)), "gripUpperEnd": Vector((0, 0, P["gripHalf"])),
        "gripLowerEnd": Vector((0, 0, -P["gripHalf"])),
        "ArrowNock": Vector((0, ys, 0)), "Muzzle": rest,
        "stringUpperEnd": Vector((0, ys, nz)), "stringLowerEnd": Vector((0, ys, -nz)),
        "stringLevelWithRest": Vector((0, ys, rest.z)),
    }


# ---------------------------------------------------------------- recurve
def add_spiral(a, surface, name, half, turns, segs, mat, over):
    """One continuous leather strap wound as a helix; triangular section, the crest leans to the upper edge."""
    pitch = 2 * half / (turns + 1.15)
    total = turns * segs
    rings = []
    for j in range(total + 1):
        zc = -half + pitch * (0.575 + j / segs)
        fade = min(1.0, (j + 1) / 3, (total + 1 - j) / 3)
        rings.append([surface(zc + dz * pitch, g)[j % segs]
                      for dz, g in ((-0.575, 0.0003), (0.22, over * fade), (0.575, 0.0003))])
    return C.emit(a, name, skin(rings), mat, smooth=True, angle=50)


def sweep4(path, radii):
    """Square section swept along a path in the plane x = 0; returns the rings."""
    out = []
    for i, (p, q) in enumerate(zip(path, radii)):
        d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        n = Vector((0.0, d.z, -d.y))  # toward the back of the bow
        h = q * math.sqrt(0.5)
        out.append([p + Vector((sx * h, 0, 0)) + n * (sy * h) for sx, sy in ((1, 1), (-1, 1), (-1, -1), (1, -1))])
    return out


def bvh(obj):
    me = obj.data
    return BVHTree.FromPolygons([v.co.copy() for v in me.vertices], [tuple(p.vertices) for p in me.polygons])


def check_string(string, solids, contact, reach):
    """The string must not cut into any solid, and its nodes past the lift-off must lie on the stave belly."""
    tree = bvh(string)
    for o in solids:
        hits = tree.overlap(bvh(o))
        if hits:
            raise SystemExit(f"string penetrates {o.name}: {len(hits)} face pairs")
    stave = bvh(solids[0])
    gaps = [stave.find_nearest(p)[3] for p in contact]
    # overlap() only sees crossing faces, so also prove that no node lies inside the stave
    for p in contact:
        co, normal, _, _ = stave.find_nearest(p)
        if (p - co).dot(normal) <= 0:
            raise SystemExit(f"string node inside the stave at {vec(p)}")
    if max(gaps) > reach:
        raise SystemExit(f"string floats {max(gaps):.4f} m off the belly past the lift-off point")


def build_recurve(a, P):
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    limb = Limb(P)
    S = side_sets(P["sides"])
    nz, groove, tip = P["nockZ"], P["nockGroove"], P["tip"]

    def along(z, ds):
        """z after moving ds along the (steep) centre line."""
        n = limb.normal(z)
        return z + ds * n.y

    # stave: one closed loft; the shelf is cut into the -X side above the grip only
    st = []  # z, half width, half thickness, x cut, zone
    for s in (-1, 1):
        for z in P["stations"]:
            if s * z in P["skip"] or (s > 0 and P["shelfZ"] - 0.008 < z < P["shelfTop"] + 0.024):
                continue
            st.append((s * z, *limb.half(z), None, "limb"))
        for ds, w, f in ((-0.0085, None, 1.12), (-0.0035, groove, 1.0), (0.0035, groove, 1.0), (0.0085, None, 1.08)):
            z = along(nz, ds)
            hw, ht = limb.half(z)
            st.append((s * z, w or hw * f, ht * f, None, "tip"))
        hw, ht = limb.half(tip)
        st.append((s * tip, hw * 0.45, ht * 0.45, None, "cap"))
    sz, top, cut = P["shelfZ"], P["shelfTop"], P["shelfCutX"]
    for z, x, zone in ((sz - 0.001, None, "ledge"), (sz, cut, "cut"), (0.5 * (sz + top), cut, "cut"),
                       (top, cut, "cut"), (top + 0.020, None, "limb")):
        st.append((z, *limb.half(z), x, zone))
    st.sort(key=lambda q: q[0])
    rings = [limb.ring(z, hw, ht, xcut=x) for z, hw, ht, x, _ in st]

    def surface(z, grow):
        """Ring on the real (faceted) stave surface at height z, pushed outward by grow."""
        i = next(q for q in range(len(st) - 1) if st[q][0] <= z <= st[q + 1][0])
        t = (z - st[i][0]) / (st[i + 1][0] - st[i][0])
        ring = [p.lerp(q, t) for p, q in zip(rings[i], rings[i + 1])]
        mid = sum(ring, Vector()) / len(ring)
        return [p + (p - mid).normalized() * grow for p in ring]

    def mat_of(i, k):
        zones = (st[i][4], st[i + 1][4])
        if "cap" in zones:
            return 2  # silver tip
        if zones == ("tip", "tip"):
            return 1  # dark nock overlay
        if "cut" in zones and k in S["left"]:
            return 0
        return 1 if k in S["flank"] else 0  # the laminate line runs along both edges

    stave = C.emit(a, "stave", skin(rings, mat_of), [M["wood"], M["dark"], M["silver"]], smooth=True,
                   angle=50)
    solids = [stave]

    # leather pad on the shelf, overhanging to -X
    hw, ht = limb.half(sz)
    cy = limb.centre(sz).y
    pad = [(-hw - 0.0085, -0.007), (-hw - 0.0085, 0.007), (-hw + 0.004, 0.0135), (cut + 0.003, 0.0135),
           (cut + 0.003, -0.0135), (-hw + 0.004, -0.0135)]
    lo = [Vector((x * 0.96, cy + y * 0.86, sz - (0.002 if x < -hw else 0.006))) for x, y in pad]
    mid = [Vector((x, cy + y, sz + 0.0030 + (0.0025 if x < -hw else 0.0))) for x, y in pad]
    solids.append(C.emit(a, "arrow rest", skin([lo, mid]), M["leather"], smooth=False))
    rest = Vector((0.5 * (-hw + cut), cy, sz + 0.0030))

    solids.append(add_spiral(a, surface, "grip wrap", P["gripHalf"], P["gripTurns"], P["sides"], M["leather"], 0.0032))
    for i, (z0, half, keys) in enumerate(P["bindings"]):
        n = len(keys)
        rr = [surface(z0 - half + 2 * half * j / n, 0.0007 if j in (0, n) else 0.0022) for j in range(n + 1)]
        names = sorted(set(keys))
        solids.append(C.emit(a, f"binding {i}", skin(rr, lambda q, _k, nn=names, kk=keys: nn.index(kk[q])),
                             [M[q] for q in names], smooth=True, angle=60))

    # string: straight between the two lift-off points, then lying on the belly up to the nocks
    rad = P["stringRadius"]
    off = rad * math.sqrt(0.5) + 0.0004
    belly = []  # (belly point, outward normal) on the upper limb, taken from the real stave rings
    inner, end = along(nz, -0.0040), along(nz, 0.0040)  # skip the first groove ring, end inside the string loop
    for (z, _, _, _, _), ring in zip(st, rings):
        if 0.40 < z < inner or nz < z < end:
            rear = min(p.dot(limb.normal(z)) for p in ring)
            c, n = limb.centre(z), limb.normal(z)
            belly.append((c + n * (rear - c.dot(n)), -n))
    lift = min(range(len(belly)), key=lambda i: belly[i][0].y)
    ys = belly[lift][0].y - off
    onlimb = [Vector((0, ys, belly[lift][0].z))] + [p + n * off for p, n in belly[lift + 1:]]
    if len(onlimb) < 4 or max(p.y for p in onlimb) - ys < 0.03:
        raise SystemExit("the string does not follow the recurved tip")
    serve = rad * 1.5
    straight = [(rest.z - 0.095, rad), (rest.z - 0.092, serve), (rest.z + 0.052, serve), (rest.z + 0.055, rad)]
    up = [(p, rad) for p in onlimb]
    nodes = [(Vector((0, p.y, -p.z)), q) for p, q in reversed(up)] + [(Vector((0, ys, z)), q) for z, q in straight] + up
    string = C.emit(a, "string", skin(sweep4([p for p, _ in nodes], [q for _, q in nodes])), M["string"], smooth=False)
    mirrored = [Vector((0, p.y, -p.z)) for p in onlimb]
    check_string(string, solids, onlimb + mirrored, off + 0.0010)

    # string loops: seated in the nock grooves, thicker on the belly where they take the string end
    for s in (-1, 1):
        rr = []
        for ds, g in ((-0.0042, -0.0012), (0.0, 0.0026), (0.0042, -0.0012)):
            z = along(nz, ds)
            _, ht = limb.half(z)
            n = limb.normal(s * z)
            extra = 0.0034 if ds == 0.0 else 0.0016
            rr.append([p - n * (extra if k in S["rear"] else 0.0)
                       for k, p in enumerate(limb.ring(s * z, groove + g, ht + g))])
        C.emit(a, f"string loop {s}", skin(rr), M["string"], smooth=True, angle=60)

    if min(p.y for q, ring in zip(st, rings) if abs(q[0]) < 0.45 for p in ring) - (ys + serve) < 0.02:
        raise SystemExit("string too close to the stave")
    return {
        "grip": Vector((0, 0, 0)), "gripUpperEnd": Vector((0, 0, P["gripHalf"])),
        "gripLowerEnd": Vector((0, 0, -P["gripHalf"])),
        "ArrowNock": Vector((0, ys, rest.z)), "Muzzle": rest, "stringCentre": Vector((0, ys, 0)),
        "stringUpperLift": onlimb[0], "stringLowerLift": mirrored[0],
        "stringUpperEnd": onlimb[-1], "stringLowerEnd": mirrored[-1],
        "stringLevelWithRest": Vector((0, ys, rest.z)),
    }


# ---------------------------------------------------------------- crossbow
def stock_ring(row, groove):
    """12 points round the stock, mirrored in x; the flight groove is part of the profile (depth 0 = flat top)."""
    z, top, bottom, w, c, d, depth, _ = row
    half = [(groove[0], top - depth), (groove[1], top), (w - c, top), (w, top - c), (w, bottom + d), (w * 0.55, bottom)]
    return [Vector((x, y, z)) for x, y in half] + [Vector((-x, y, z)) for x, y in reversed(half)]


def build_crossbow(a, P):
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    rows, deck = P["stock"], P["deck"]
    rings = [stock_ring(q, P["grooveHalf"]) for q in rows]
    stock = C.emit(a, "stock", skin(rings, lambda i, _k: 1 if rows[i][7] == "plate" else 0), [M["wood"], M["steel"]],
                   smooth=True, angle=32)

    def surface(z, grow):
        i = next(q for q in range(len(rows) - 1) if rows[q][0] <= z <= rows[q + 1][0])
        t = (z - rows[i][0]) / (rows[i + 1][0] - rows[i][0])
        ring = [p.lerp(q, t) for p, q in zip(rings[i], rings[i + 1])]
        mid = sum(ring, Vector()) / len(ring)
        return [p + (p - mid).normalized() * grow for p in ring]

    # leather strap round the wrist, one ridge per turn
    half, turns = P["gripHalf"], P["gripTurns"]
    pitch = 2 * half / turns
    wrap = [surface(-half, -0.0010)]
    for i in range(turns):
        wrap += [surface(-half + (i + 0.10) * pitch, 0.0010), surface(-half + (i + 0.86) * pitch, 0.0042)]
    wrap.append(surface(half, -0.0010))
    C.emit(a, "grip wrap", skin(wrap), M["leather"], smooth=True, angle=28)

    # string height: the serving runs stringGap above the deck
    flat = math.sqrt(0.5)
    rad = P["stringRadius"]
    serve = rad * 1.45
    ys = deck + P["stringGap"] + serve * flat

    # steel prod: closed loft along x, bent back and canted up so that both nocks reach the string height
    nx, zp = P["nockX"], P["prodZ"]

    def prod_at(x):
        q = (x / nx) ** 2
        return P["prodY"] + (ys - P["prodY"]) * q, zp - P["prodSag"] * q

    def prod_ring(x, h, t):
        y, z = prod_at(x)
        return [Vector((x, y + dy * h, z + dz * t))
                for dy, dz in ((1, 0), (0.62, 1), (-0.62, 1), (-1, 0), (-0.62, -1), (0.62, -1))]

    table = [(-x, h, t) for x, h, t in reversed(P["prod"][1:])] + list(P["prod"])
    prod = C.emit(a, "prod", skin([prod_ring(*q) for q in table]), M["steel"], smooth=True, angle=40)

    # leather lashing: per side two loops from the stock over the front of the prod and back into the stock
    side = next(q for q in rows if q[0] >= 0.40)[3]
    solids = [stock, prod]
    for s in (1, -1):
        for i, x in enumerate((0.0285, 0.0365)):
            y, z = prod_at(x)
            h, t, c, za = 0.0165, 0.0062, 0.0030, 0.396 - 0.006 * i
            path = [(side - 0.003, y + 0.002, za), (x, y + h + c * 0.6, z - t - 0.003),
                    (x, y + h * 0.72 + c, z + t + c * 0.8),
                    (x, y - h * 0.72 - c, z + t + c * 0.8), (x, y - h - c * 0.6, z - t - 0.003),
                    (side - 0.003, y - 0.005, za)]
            solids.append(C.emit(a, f"lashing {s} {i}", C.bm_tube(path, 0.0044, sides=4), M["leather"],
                                 Matrix.Diagonal((s, 1, 1, 1)), smooth=True, angle=50))

    # string at rest: one straight run between the nocks, thicker serving in the middle
    _, zt = prod_at(nx)
    t_nock = next(q[2] for q in P["prod"] if q[0] >= nx)
    zs = zt - t_nock - rad * flat - 0.0003
    run = [(-nx, rad), (-0.052, rad), (-0.049, serve), (0.049, serve), (0.052, rad), (nx, rad)]
    srings = [[Vector((x, ys + sy * q * flat, zs + sz * q * flat)) for sy, sz in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
              for x, q in run]
    string = C.emit(a, "string", skin(srings), M["cord"], smooth=False)
    tree = bvh(string)
    for o in solids:
        if tree.overlap(bvh(o)):
            raise SystemExit(f"string penetrates {o.name}")
    # string loops seated in the nock grooves; the rear points reach round the string end
    h_nock = next(q[1] for q in P["prod"] if q[0] >= nx)
    back = (zt - t_nock) - (zs - rad * flat)
    for s in (-1, 1):
        lr = []
        for dx, g in ((-0.0029, 0.0002), (0.0, 0.0024), (0.0029, 0.0002)):
            y, z = prod_at(nx + dx)
            lr.append([Vector((s * (nx + dx), y + dy * (h_nock + g), z + dz * (t_nock + g) - (back if dz < 0 else 0)))
                       for dy, dz in ((1, 0), (0.62, 1), (-0.62, 1), (-1, 0), (-0.62, -1), (0.62, -1))])
        C.emit(a, f"string loop {s}", skin(lr), M["cord"], smooth=True, angle=50)

    # lock: horn nut in two halves with a string notch, axle ends in the stock sides, steel plate, trigger, guard
    ny, nz = P["nut"]
    prof = [(0, 0.0155), (0.0030, 0.0152), (0.0032, 0.0058), (0.0094, 0.0052), (0.0126, 0.0092), (0.0155, 0.0010),
            (0.0112, -0.0108), (0.0, -0.0155), (-0.0120, -0.0060), (-0.0120, 0.0080)]
    for s in (1, -1):
        C.slab(a, f"nut {s}", [(ny + y, nz + z) for y, z in prof], 0.0078, M["horn"], loc=(s * 0.0076, 0, 0), axis="X",
               smooth=False)
    C.emit(a, "nut axle", C.bm_tube([(-0.0245, 0.012, nz), (0.0245, 0.012, nz)], 0.0062, sides=6), M["horn"],
           smooth=False)
    under = next(q for q in rows if q[0] >= nz)[2]
    lo, hi = P["lockBand"]
    C.box(a, "lock plate", (0.019, 0.004, hi - lo - 0.012), M["steel"], loc=(0, under - 0.001, 0.5 * (lo + hi)), bevel=0.0,
          smooth=False)
    C.tube(a, "trigger guard", [(0, under - dy, z) for dy, z in
                                ((0.001, 0.050), (0.016, 0.048), (0.031, 0.057), (0.036, 0.082), (0.032, 0.114),
                                 (0.017, 0.134), (0.001, 0.147))], 0, M["steel"], section=(0.0105, 0.0034))
    C.tube(a, "trigger", [(0, under - dy, z) for dy, z in ((0.001, 0.097), (0.011, 0.091), (0.020, 0.090), (0.028, 0.095))],
           0, M["steel"], section=[(0.007, 0.008), (0.007, 0.007), (0.007, 0.006), (0.006, 0.004)])

    # bolt rest at the front end of the groove (horn) and the foot stirrup
    rest = [(0.0034, deck - 0.0043), (0.0058, deck + 0.0006), (0.0125, deck + 0.0006), (0.0125, deck - 0.0070)]
    rest = rest + [(-x, y) for x, y in reversed(rest)]
    C.emit(a, "bolt rest", skin([[Vector((x, y, z)) for x, y in rest] for z in (0.4570, 0.4712)]), M["horn"], smooth=False)
    st = [(0.015, 0.462), (0.016, 0.474), (0.037, 0.482), (0.047, 0.499), (0.043, 0.518), (0.030, 0.5305)]
    C.tube(a, "stirrup", [(x, 0.007, z) for x, z in st] + [(-x, 0.007, z) for x, z in reversed(st)], 0.0045, M["steel"],
           sides=5)
    return {
        "grip": Vector((0, 0, 0)), "gripFrontEnd": Vector((0, 0, half)), "gripRearEnd": Vector((0, 0, -half)),
        "ArrowNock": Vector((0, ys, nz + 0.0055 + rad * flat)), "Muzzle": Vector((0, ys, 0.464)),
        "stringCentre": Vector((0, ys, zs)), "stringLeftNock": Vector((-nx, ys, zs)),
        "stringRightNock": Vector((nx, ys, zs)),
        "foreGrip": Vector((0, next(q for q in rows if q[0] >= P["foreGripZ"])[2], P["foreGripZ"])),
        "trigger": Vector((0, under - 0.020, 0.093)), "buttCentre": Vector((0, -0.037, rows[0][0])),
    }


# ---------------------------------------------------------------- arrows and bolt
def polar(z, radius, sides, start=0.5 * math.pi):
    """Regular ring; the first point sits at +Y so that vanes and shaft edges line up."""
    angles = [start + 2 * math.pi * k / sides for k in range(sides)]
    return [Vector((radius * math.cos(q), radius * math.sin(q), z)) for q in angles]


def add_plate(a, name, outline, half, mat, at):
    """Closed plate: an outline (radial, z) extruded by +-half; at(radial, side, z) places a point."""
    return C.emit(a, name, skin([[at(q, s * half, z) for q, z in outline] for s in (-1, 1)]), mat, smooth=False)


def vane_angles(P):
    """Arrows: cock vane on +Y, then every 120 degrees. Bolt: both vanes horizontal (+-X)."""
    start = 0.5 * math.pi if P["vanes"] == 3 else 0.0
    return [start + 2 * math.pi * k / P["vanes"] for k in range(P["vanes"])]


def build_projectile(a, P):
    """Shaft along Z, tip +Z, string seat of the nock in the origin, string direction X. Every part is a closed solid."""
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    sh = P["shaft"]
    rad, sides = sh["radius"], sh["sides"]
    start = 0.5 * math.pi if sides == 6 else math.pi / 8
    rings = []
    for z, hx, hy in P.get("butt", []):  # half extents of the octagon, not its corner radius
        f = 1 / math.cos(math.pi / 8)
        rings.append([Vector((p.x * f * hx, p.y * f * hy, z)) for p in polar(z, 1.0, sides, start)])
    rings += [polar(z, rad, sides, start) for z in sh["z"]]
    C.emit(a, "shaft", skin(rings), M["wood"], smooth=True, angle=62)

    if "nock" in P:  # two prongs on either side of a slot along X; the slot floor is the origin
        n = P["nock"]
        o, s, d = n["outer"], n["slot"], -n["prong"]
        outline = [(-o * 0.9, n["end"]), (o * 0.9, n["end"]), (o, d), (s * 1.15, d), (s, 0.0), (-s, 0.0), (-s * 1.15, d),
                   (-o, d)]
        add_plate(a, "nock", outline, n["half"], M["wood"], lambda q, t, z: Vector((t, q, z)))

    for i, ang in enumerate(vane_angles(P)):
        u, v = Vector((math.cos(ang), math.sin(ang), 0)), Vector((-math.sin(ang), math.cos(ang), 0))
        add_plate(a, f"vane {i}", [(q, z) for z, q in P["vane"]], P["vaneHalf"], M["vane"],
                  lambda q, t, z, u=u, v=v: u * q + v * t + Vector((0, 0, z)))
    for i, (z, half, over) in enumerate(P["bands"]):
        C.emit(a, f"thread {i}", skin([polar(z - half, rad - 0.0006, sides, start), polar(z, rad + over, sides, start),
                                       polar(z + half, rad - 0.0006, sides, start)]), M["wrap"], smooth=True, angle=62)

    if P["socket"]:
        C.emit(a, "socket", skin([polar(z, q, sides, start) for z, q in P["socket"]]), M["steel"], smooth=True, angle=62)
    C.emit(a, "head", skin([[Vector((x, 0, z)), Vector((0, y, z)), Vector((-x, 0, z)), Vector((0, -y, z))]
                            for z, x, y in P["head"]]), M["steel"], smooth=False)
    if "barb" in P:
        for s in (1, -1):
            add_plate(a, f"barb {s}", P["barb"], P["barbHalf"], M["steel"], lambda q, t, z, s=s: Vector((s * q, t, z)))
    if "pitch" in P:
        rr = []
        for i, (z, q) in enumerate(P["pitch"]):
            lean = P["lean"] if 0 < i < len(P["pitch"]) - 1 else 0.0
            ring = polar(z, q, 6, 0.5 * math.pi)
            for k, p in enumerate(ring):  # lumpy cloth, wound at a slant
                j = 1.0 + (0.22 * noise.noise(Vector((k * 2.3, i * 1.9, P["seed"]))) if lean else 0.0)
                ring[k] = Vector((p.x * j, p.y * j, z + lean * math.cos(2 * math.pi * k / 6) * (1 if i % 2 else 0.8)))
            rr.append(ring)
        C.emit(a, "pitch wrap", skin(rr), M["wrap"], smooth=True, angle=35)
    shoulder = max(P["head"], key=lambda q: q[1])
    return {"nock": Vector((0, 0, 0)), "tip": Vector((0, 0, P["tipZ"])), "headShoulder": Vector((0, 0, shoulder[0])),
            "vaneRearEnd": Vector((0, 0, min(z for z, _ in P["vane"]))),
            "vaneFrontEnd": Vector((0, 0, max(z for z, _ in P["vane"])))}


def tint_projectile(kind, v, P):
    """Extra colour factor (r, g, b): dark nock, cock vane, feather edges, soot. Paint only: no glow, no emission."""
    q = math.hypot(v.x, v.y)
    f = Vector((1, 1, 1))
    rad = P["shaft"]["radius"]
    if kind == "wood" and v.z < (0.0145 if "nock" in P else 0.0100):
        f *= 0.5
    if kind == "vane":
        if "cockTint" in P and v.y > 0.0025 and abs(v.x) < 0.0015:
            f = Vector(P["cockTint"])
        f *= 1.08 if q > 2.0 * rad else 0.72  # quill side darker than the outer edge
    if kind == "steel":
        f *= 1.25 if q > 1.7 * rad or v.z > P["tipZ"] - 0.002 else 0.85  # honed edges
    if "char" in P:
        a, b = P["char"]
        if kind == "wood":
            f *= 1.0 - 0.86 * min(1.0, max(0.0, (v.z - a) / (b - a)))
        elif kind == "vane":  # the vane tips and the front end are burnt
            f *= 0.16 if v.z > 0.050 else (0.55 if q > 2.0 * rad else 1.0)
        elif kind == "wrap" and v.z > 0.2:  # cloth ridges, wet pitch in the valleys
            near = min(range(len(P["pitch"])), key=lambda i: abs(P["pitch"][i][0] - v.z))
            f *= 3.4 if near % 2 else 0.5
    return f


# ---------------------------------------------------------------- colour
def paint(me, P):
    """Per-corner colours (linear): material base x wood grain / wear / contact shading."""
    keys = {v[0]: k for k, v in P["materials"].items()}
    kinds = [keys[m.name] for m in me.materials]
    base = [C.rgb(P["materials"][k][1]) for k in kinds]
    ca = me.color_attributes.new(COLOR_ATTR, "BYTE_COLOR", "CORNER")
    data = []
    seed = P["seed"]
    tint = FAMILIES[P["family"]].get("tint")
    for p in me.polygons:
        kind = kinds[p.material_index]
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            if kind in ("wood", "dark"):
                g = 1.0 + P.get("grain", 0.75) * noise.noise(Vector((v.x * 70 + seed, v.y * 45, v.z * 13)))
                low = 1.0 - P.get("handled", 0.28)
                if "grooveHalf" in P and abs(v.x) < P["grooveHalf"][0] + 1e-4 and v.z > P["nut"][1]:
                    g *= 0.55  # contact shade at the bottom of the flight groove
                if "gripHalf" in P:  # handled, dark near grip
                    g *= low + (1.0 - low) * min(1.0, max(0.0, (abs(v.z) - P["gripHalf"]) / 0.05))
            elif kind == "leather":
                g = 1.0 + 0.35 * noise.noise(Vector((v.x * 40, v.y * 40, v.z * 55 + seed)))
                g *= 1.25 if v.y > 0.012 else 1.0
            elif kind == "cut":
                g = 0.92 + 0.3 * noise.noise(Vector((v.x * 60, v.y * 60, v.z * 25 + seed)))
            else:
                g = 0.95 + 0.25 * noise.noise(Vector((v.x * 90, v.y * 90, v.z * 60 + seed)))
            own = base[p.material_index]
            if tint:
                own = [c * f for c, f in zip(own, tint(kind, v, P))]
            data += [min(1.0, max(0.0, c * g)) for c in own] + [1.0]
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0


# ---------------------------------------------------------------- fit of a projectile on its weapons
def raw_parts(aid):
    """Fresh scene -> (asset, points) with every part still a separate, named object."""
    P = PARAMS[aid]
    text = FAMILIES[P["family"]]["text"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = C.new_library()
    a = C.begin_asset(lib, aid, P["name"], kind="WEAPON", origin="grip", max_tris=P["maxTris"],
                      props={"roblox_import": "own export in tools/gen/build_bow_set.py; FBX in cm, 1 stud = 28 cm",
                             **text.get("props", {})})
    return a, FAMILIES[P["family"]]["build"](a, P)


def length_factor(zs, P):
    """Exact length: a small z scale absorbs the slanted tip ends."""
    k = P["lengthStuds"] * C.STUD / (max(zs) - min(zs))
    if not 0.98 < k < 1.02:
        raise SystemExit(f"length correction out of range: {k}")
    return k


def solids_of(aid):
    """Parts and points of an asset at its final length -> ({part: (vertices, faces)}, points)."""
    a, pts = raw_parts(aid)
    prefix = f"{a.name} | "
    parts = {o.name.removeprefix(prefix): ([v.co.copy() for v in o.data.vertices],
                                           [tuple(p.vertices) for p in o.data.polygons]) for o in a.objects}
    k = length_factor([v.z for vs, _ in parts.values() for v in vs], PARAMS[aid])
    grow = Matrix.Diagonal((1, 1, k))
    return {n: ([grow @ v for v in vs], fs) for n, (vs, fs) in parts.items()}, {n: grow @ p for n, p in pts.items()}


def inside(tree, p):
    """Ray parity in a slanted direction; valid for one closed solid."""
    d = Vector((0.5377, 0.2113, 0.8162)).normalized()
    hits, q = 0, p.copy()
    while True:
        co, _, _, dist = tree.ray_cast(q, d)
        if co is None:
            return hits % 2 == 1
        hits += 1
        q = co + d * 1e-6


def face_samples(vs, faces, step=0.001):
    """Points on every face, at most step apart along the shaft and a quarter of the face across."""
    out = []
    for f in faces:
        c = [vs[i] for i in f]
        a, b, d, e = c if len(c) == 4 else (c[0], c[1], c[2], c[2])
        n = max(1, math.ceil(max((e - a).length, (d - b).length, 0) / step))
        m = max(4, math.ceil(max((b - a).length, (d - e).length) / step)) if len(c) == 3 else \
            max(4, math.ceil(min(0.02, max((b - a).length, (d - e).length)) / step))
        out += [a.lerp(b, i / m).lerp(e.lerp(d, i / m), j / n) for i in range(m + 1) for j in range(n + 1)]
    return out


def fit_on(weapon, parts, P, lift=None):
    """Lay the projectile parts on a weapon -> (problems, report). Excludes only the part named 'string'."""
    solids, pts = solids_of(weapon)
    F = FIT[weapon]
    radius = P["shaft"]["radius"]
    lift = F["lift"] if lift is None else lift
    if "string" not in solids or F["pad"] not in solids:
        raise SystemExit(f"{weapon}: no part 'string' or {F['pad']!r}, got {sorted(solids)}")
    nock, muzzle = pts[F["nock"]], pts["Muzzle"]
    z = (muzzle - nock).normalized()
    up = Vector(F["up"])
    up = (up - z * up.dot(z)).normalized()
    x = Vector(F["rollX"])
    x = (x - z * x.dot(z)).normalized()
    turn = Matrix((x, z.cross(x), z)).transposed()
    origin = nock + up * lift * radius
    placed = {n: ([origin + turn @ v for v in vs], fs) for n, (vs, fs) in parts.items()}
    trees = {n: BVHTree.FromPolygons(vs, fs) for n, (vs, fs) in placed.items()}
    samples = {n: face_samples(vs, fs) for n, (vs, fs) in placed.items()}
    err, gaps, tested = [], {}, 0
    for name, (vs, fs) in solids.items():
        if name == "string":
            continue
        tree = BVHTree.FromPolygons(vs, fs)
        best = (1e9, None)
        for part, own in trees.items():
            tested += 1
            crossing = own.overlap(tree)
            if crossing:
                err.append(f"{part} cuts {name} ({len(crossing)} face pairs)")
            if any(inside(tree, p) for p in placed[part][0]) or any(inside(own, p) for p in vs):
                err.append(f"{part} and {name}: a vertex of one lies inside the other")
            near = min(min(tree.find_nearest(p)[3] for p in samples[part]), min(own.find_nearest(p)[3] for p in vs))
            best = min(best, (near, part))
        gaps[name] = best
    pad = gaps.pop(F["pad"])
    if pad[0] > PAD_GAP_MAX:
        err.append(f"gap to {F['pad']} is {pad[0] * 1000:.2f} mm")
    order = sorted(gaps.items(), key=lambda q: q[1][0])
    deg = math.degrees(math.acos(max(-1.0, min(1.0, z.dot(Vector((0, 0, 1)) if F["lift"] == 0 else Vector((0, 1, 0)))))))
    return err, {
        "pass": not err, "nockPoint": F["nock"], "liftM": r(lift * radius, 5), "axisAngleToWeaponDeg": r(deg, 2),
        "solidsTested": len(solids) - 1, "partPairsTested": tested, "excluded": "string",
        "pad": F["pad"], "padGapMm": r(pad[0] * 1000, 3),
        "nextNearest": [{"solid": n, "part": q[1], "clearanceMm": r(q[0] * 1000, 3)} for n, q in order[:3]]}


def check_fit(aid):
    """Every weapon in PARAMS[aid]['fits']; raises when the projectile does not lie freely on one of them."""
    P = PARAMS[aid]
    parts, _ = solids_of(aid)
    out = {"excludedReason": FIT_EXCLUDED, "padGapMaxMm": PAD_GAP_MAX * 1000,
           "method": "BVH face overlap, vertex-in-solid ray parity and sampled distances, each projectile part against each "
                     "weapon part, in the undrawn pose (crossbow: string seat of the nut)", "weapons": {}}
    for weapon in P["fits"]:
        err, rep = fit_on(weapon, parts, P)
        print(f"FIT {aid} on {weapon}: " + json.dumps(rep))
        if err:
            raise SystemExit(f"{aid} does not fit {weapon}: " + "; ".join(err))
        out["weapons"][weapon] = rep
    return out


# ---------------------------------------------------------------- build
def build(aid):
    """Fresh scene -> (collection, Handle object, named points, QA)."""
    P = PARAMS[aid]
    a, pts = raw_parts(aid)
    handle = C.join(a, list(a.objects), "Handle")
    handle.name = handle.data.name = "Handle"
    me = handle.data
    k = length_factor([v.co.z for v in me.vertices], P)
    me.transform(Matrix.Diagonal((1, 1, k, 1)))
    pts = {n: Vector((p.x, p.y, p.z * k)) for n, p in pts.items()}
    if P.get("levelNock") and abs(pts["ArrowNock"].z - pts["Muzzle"].z) > 1e-6:
        raise SystemExit("ArrowNock is not level with Muzzle")
    if P["family"] == "crossbow":
        check_bolt_line(pts)
    me.update()
    paint(me, P)
    empties = FAMILIES[P["family"]]["text"].get("empties", {"ArrowNock": "ArrowNock", "Muzzle": "Muzzle"})
    for name, point in empties.items():
        e = bpy.data.objects.new(name, None)
        e.empty_display_type, e.empty_display_size = "ARROWS", 0.03
        e.location = pts[point]
        a.collection.objects.link(e)
        e.parent = a.root
    bpy.context.view_layer.update()
    return a.collection, handle, pts, C.check_asset(a.collection)


def check_bolt_line(pts):
    """Crossbow: nut seat and bolt rest differ only along the stock, with the muzzle in front."""
    a, b = pts["ArrowNock"], pts["Muzzle"]
    if abs(a.x - b.x) > 1e-6 or abs(a.y - b.y) > 1e-6 or b.z - a.z < 0.1:
        raise SystemExit(f"ArrowNock {vec(a)} and Muzzle {vec(b)} are not on one line along the stock")


# ---------------------------------------------------------------- previews
def bow_shots(P, pts, lo, hi):
    mid, full = (lo + hi) / 2, (hi.z - lo.z) * 1.08
    shots = [("front", (0, -1, 0), mid, full), ("side", (1, 0, 0), mid, full), ("rear", (0, 1, 0), mid, full),
             ("three-quarter", (-1, 0.8, 0.45), mid, full),
             ("detail-grip", (-1, 0.7, 0.5), Vector((0, 0, 0.05)), 0.30),
             ("detail-nock", (-1, -0.7, 0.3), Vector((0, lo.y + 0.02, hi.z - 0.05)), 0.16)]
    own = [(n, d, pts[p], scale) for n, d, p, scale in P.get("views", [])]
    return [s for s in shots if s[0] not in {o[0] for o in own}] + own, (700, 1000)


def crossbow_shots(P, pts, lo, hi):
    """Landscape, +Y (the top) up; the top view has the muzzle up instead."""
    mid, full, wide = (lo + hi) / 2, (hi.z - lo.z) * 1.08, (hi.x - lo.x) * 1.12
    up, nock = Vector((0, 1, 0)), pts["ArrowNock"]
    shots = [("top", (0, 1, 0), mid, (hi.z - lo.z) * 1.5, Vector((0, 0, 1))), ("side", (1, 0, 0), mid, full, up),
             ("muzzle", (0, 0, 1), mid, wide, up), ("rear", (0, 0, -1), mid, wide, up),
             ("three-quarter", (-0.75, 0.75, 0.55), mid, full * 0.95, up),
             ("three-quarter-rear", (0.7, 0.6, -0.8), mid, full * 0.95, up),
             ("detail-lock", (-1, 0.6, 0.45), nock + Vector((0, -0.03, -0.01)), 0.24, up),
             ("detail-trigger", (-1, -0.35, 0.2), nock + Vector((0, -0.05, -0.03)), 0.24, up),
             ("detail-prod-tip", (0.35, 0.7, -0.8), pts["stringRightNock"] + Vector((-0.02, 0, 0)), 0.12, up),
             ("detail-front", (-0.6, 0.7, 0.8), Vector((0, 0.01, 0.45)), 0.26, up)]
    return shots, (1000, 700)


def projectile_shots(P, pts, lo, hi):
    """Landscape, +Y (cock vane, or the top of the bolt) up; side has the tip on the left."""
    mid, full = (lo + hi) / 2, (hi.z - lo.z) * 1.06
    up = Vector((0, 1, 0))
    vane = (pts["vaneRearEnd"] + pts["vaneFrontEnd"]) / 2
    head = Vector((0, 0, pts["tip"].z - 0.055 if P["vanes"] == 3 else pts["tip"].z - 0.035))
    near = 0.19 if P["vanes"] == 3 else 0.13
    shots = [("side", (1, 0, 0), mid, full, up), ("top", (0, 1, 0), mid, full, Vector((-1, 0, 0))),
             ("rear", (0, 0, -1), Vector((0, 0, 0)), 0.13, up), ("three-quarter", (0.8, 0.55, 0.45), mid, full * 0.93, up),
             ("detail-head", (0.75, 0.6, 0.5), head, near, up), ("detail-head-top", (0, 1, 0), head, near, Vector((-1, 0, 0))),
             ("detail-fletching", (0.8, 0.5, -0.45), vane, near, up),
             ("detail-nock", (0.8, 0.35, -0.75), Vector((0, 0, 0.012)), 0.07, up)]
    return shots, (1500, 560)


def render(handle, outdir, P, pts):
    """Workbench views of the baked vertex colours in a temporary scene; the shots come from the family."""
    outdir.mkdir(parents=True, exist_ok=True)
    cs = [v.co for v in handle.data.vertices]
    lo = Vector([min(c[i] for c in cs) for i in range(3)])
    hi = Vector([max(c[i] for c in cs) for i in range(3)])
    shots, res = FAMILIES[P["family"]]["shots"](P, pts, lo, hi)
    scene = bpy.data.scenes.new("QA | render")
    world = bpy.data.worlds.new("QA | world")
    world.color = (0.33, 0.34, 0.36)
    cam = bpy.data.objects.new("QA | camera", bpy.data.cameras.new("QA | camera"))
    scene.collection.objects.link(handle)
    scene.collection.objects.link(cam)
    scene.world, scene.camera = world, cam
    rd = scene.render
    rd.engine = "BLENDER_WORKBENCH"
    rd.threads_mode, rd.threads = "FIXED", C.RENDER_THREADS
    rd.resolution_x, rd.resolution_y, rd.resolution_percentage = *res, 100
    rd.image_settings.file_format = "PNG"
    rd.image_settings.color_mode = "RGB"
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "VERTEX"
    sh.show_cavity, sh.cavity_type = True, "BOTH"
    scene.display.render_aa = "16"
    cam.data.type = "ORTHO"
    cam.data.clip_start, cam.data.clip_end = 0.01, 20
    out = []
    for name, d, target, scale, *up in shots:
        d = Vector(d).normalized()
        cam.location = target + d * 4
        if up:  # explicit up vector; to_track_quat always rolls toward world Z
            right = up[0].cross(d).normalized()
            cam.rotation_euler = Matrix((right, d.cross(right), d)).transposed().to_euler()
        else:
            cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
        cam.data.ortho_scale = scale
        rd.filepath = str(outdir / f"{name}.png")
        bpy.ops.render.render(write_still=True, scene=scene.name)
        out.append(rel(outdir / f"{name}.png"))
    bpy.data.scenes.remove(scene)
    return out


# ---------------------------------------------------------------- FBX
def read_fbx(path):
    from io_scene_fbx import parse_fbx

    root, version = parse_fbx.parse(str(path))

    def find(e, key):
        return [c for c in e.elems if c.id == key]

    def props70(e):
        return {p.props[0].decode(): list(p.props[4:]) for b in find(e, b"Properties70") for p in b.elems}

    objects = find(root, b"Objects")[0]
    models = [(e.props[1].split(b"\x00\x01")[0].decode(), e.props[2].decode(), props70(e))
              for e in find(objects, b"Model")]
    geoms = []
    for e in find(objects, b"Geometry"):
        v = list(find(e, b"Vertices")[0].props[0])
        g = {"verts": [v[i:i + 3] for i in range(0, len(v), 3)], "faces": [], "matIdx": [], "colors": [],
             "colorLayers": len(find(e, b"LayerElementColor"))}
        face = []
        for i in find(e, b"PolygonVertexIndex")[0].props[0]:
            face.append(i if i >= 0 else -i - 1)
            if i < 0:
                g["faces"].append(face)
                face = []
        for lay in find(e, b"LayerElementMaterial"):
            g["matIdx"] = list(find(lay, b"Materials")[0].props[0])
        for lay in find(e, b"LayerElementColor"):
            c = list(find(lay, b"Colors")[0].props[0])
            g["colors"] = [c[4 * i:4 * i + 3] for i in find(lay, b"ColorIndex")[0].props[0]]
        geoms.append(g)
    mats = [e.props[1].split(b"\x00\x01")[0].decode() for e in find(objects, b"Material")]
    return {"version": version, "models": models, "geoms": geoms, "materials": mats,
            "unit": props70(find(root, b"GlobalSettings")[0]).get("UnitScaleFactor", [None])[0]}


def check_notch(stave, band):
    """One-sided shelf: inside the band the stave is cut back on raw -X at +Z, but not at the mirrored -Z."""
    a, b = band[0] + 0.2 * (band[1] - band[0]), band[1] - 0.2 * (band[1] - band[0])
    upper = [p[0] for p in stave if a <= p[2] <= b]
    lower = [p[0] for p in stave if a <= -p[2] <= b]
    if not upper or not lower:
        return "no stave vertices in the notch band", None
    ext = {"notchBandRawZCm": [r(a, 3), r(b, 3)], "minRawXUpperCm": r(min(upper), 3),
           "minRawXMirroredLowerCm": r(min(lower), 3)}
    if not -min(upper) < 0.6 * -min(lower):
        return f"no one-sided notch on raw -X / +Z: {ext}", ext
    if abs(max(upper) - max(lower)) > 0.25 * max(lower):
        return f"the stave is also changed on raw +X in the notch band: {ext}", ext
    return None, ext


def check_bow(g, verts_of, size, expect, P):
    """Bow-only file asserts -> (errors, report fields)."""
    err = []
    names, roles = {k: v[0] for k, v in P["materials"].items()}, P["roles"]
    if not size[0] < size[1] < size[2]:
        err.append(f"axes: expected thickness X < arrow axis Y < limbs Z, got {size}")
    # asymmetry: the notch and the whole leather overhang sit on raw +Z / raw -X
    stave = verts_of([names[k] for k in roles["stave"]])
    problem, extents = check_notch(stave, [z * CM for z in expect["notchBand"]])
    if problem:
        err.append(problem)
    notch = [p for p in verts_of([names[roles["notch"]]]) if abs(p[2]) < 15.0] if roles["notch"] else None
    if notch is not None and (not notch or min(p[2] for p in notch) <= 0):
        err.append("arrow-rest notch is not on the raw +Z side of the grip")
    core = [p for p in stave if abs(p[2]) < 4.0]
    off = [abs(min(p[i] for p in core) + max(p[i] for p in core)) / 2 for i in (0, 1)] if core else [99.0]
    if max(off) > 0.2:
        err.append(f"grip is not centred on the origin: {off} cm")
    leather = verts_of([names[roles["pad"]]])
    pad_x = min(p[0] for p in leather)
    if not (pad_x < -max(p[0] for p in leather) and max(p[2] for p in leather if p[0] < pad_x + 0.1) > 0):
        err.append("arrow-rest pad does not overhang on raw -X above the grip")
    hemp = verts_of([names[roles["string"]]])
    centre = [p for p in hemp if abs(p[0]) < 0.6 and p[1] < expect["stringY"] * CM + 0.6]
    if not centre or expect["stringY"] >= 0 or min(p[1] for p in g["verts"]) != min(p[1] for p in centre + hemp):
        err.append("string is not the rearmost part on raw -Y")
    out = {"notchCheck": extents, "arrowRestPadMinRawXCm": r(pad_x, 3), "stringRawYCm": r(expect["stringY"] * CM, 3)}
    if notch:
        out["notchRawZCm"] = [r(min(p[2] for p in notch), 3), r(max(p[2] for p in notch), 3)]
    return err, out


def y_hits(tris, x, z):
    """Heights at which the raw Y line through (x, z) meets the triangles, ascending."""
    out = []
    for a, b, c in tris:
        d = (b[0] - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (b[2] - a[2])
        if abs(d) < 1e-9:
            continue
        u = ((x - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (z - a[2])) / d
        v = ((b[0] - a[0]) * (z - a[2]) - (x - a[0]) * (b[2] - a[2])) / d
        if u >= -1e-9 and v >= -1e-9 and u + v <= 1 + 1e-9:
            out.append(a[1] + u * (b[1] - a[1]) + v * (c[1] - a[1]))
    return sorted(out)


def check_crossbow(g, verts_of, size, expect, P):
    """Crossbow file asserts in raw cm -> (errors, report fields). Every group must find its geometry."""
    err, out = [], {}
    names = {k: P["materials"][m][0] for k, m in P["roles"].items()}
    e = {k: [c * CM for c in v] if isinstance(v, (list, tuple, Vector)) else v * CM for k, v in expect["crossbow"].items()}
    if not size[1] < size[0] < size[2]:
        err.append(f"axes: expected height Y < prod X < stock Z, got {size}")

    # the wide part is the prod, and it sits only in the band between the string and the prod front
    wide = [p for p in g["verts"] if abs(p[0]) > 6.0]
    band = [e["string"][2] - 1.0, e["prodZ"] + 1.5]
    if not wide or min(p[0] for p in wide) > -20 or max(p[0] for p in wide) < 20:
        err.append("no prod reaching out on both raw X sides")
    elif min(p[2] for p in wide) < band[0] or max(p[2] for p in wide) > band[1]:
        err.append(f"wide geometry outside the front prod band {vec(band, 2)}")
    if wide:
        out["wideRawZCm"] = [r(min(p[2] for p in wide), 3), r(max(p[2] for p in wide), 3)]

    # mirror symmetry in raw X
    grid = {}
    for p in g["verts"]:
        grid.setdefault(tuple(round(c / 0.05) for c in p), []).append(p)
    worst = 0.0
    for p in g["verts"]:
        q = (-p[0], p[1], p[2])
        i, j, k = (round(c / 0.05) for c in q)
        near = [o for a in (-1, 0, 1) for b in (-1, 0, 1) for c in (-1, 0, 1) for o in grid.get((i + a, j + b, k + c), [])]
        worst = max(worst, min((math.dist(q, o) for o in near), default=0.05))
    if worst > 0.002:
        err.append(f"mesh is not mirror-symmetric in raw X: worst vertex {worst:.4f} cm")
    out["mirrorWorstCm"] = r(worst, 5)

    stock_v = verts_of([names["stock"]])
    stock = [stock_v[i:i + 3] for i in range(0, len(stock_v), 3)]

    # flight groove: concave on raw +Y only, measured by section lines through the stock surface
    depths, lower = [], []
    for z in e["grooveAt"]:
        mid, sides = y_hits(stock, 0.0, z), [y_hits(stock, s * 0.8, z) for s in (-1, 1)]
        if len(mid) < 2 or any(len(h) < 2 for h in sides):
            err.append(f"no stock section at raw z {z:.2f}")
            continue
        depths.append(min(h[-1] for h in sides) - mid[-1])
        lower.append(mid[0] - max(h[0] for h in sides))
    if not depths or min(depths) < 0.3:
        err.append(f"no flight groove on raw +Y: depths {vec(depths, 3)}")
    if not lower or max(lower) > 0.05:
        err.append(f"the underside (raw -Y) is grooved too: {vec(lower, 3)}")
    out["grooveDepthCm"], out["undersideDepthCm"] = vec(depths, 3), vec(lower, 3)

    # lock: all steel in the lock band hangs under the stock (up to 0.15 cm let in), trigger and guard clearly below
    z0, z1 = e["lockBand"]
    under = [h[0] for z in (z0 + 3.0, 0.5 * (z0 + z1), z1 - 1.0) for h in [y_hits(stock, 0.5, z)] if h]
    metal = [p for p in verts_of([names["metal"]]) if z0 <= p[2] <= z1]
    if len(under) != 3 or not metal:
        err.append("no steel or no stock underside in the lock band")
    else:
        if max(p[1] for p in metal) > min(under) + 0.15:
            err.append("steel above the stock underside in the lock band: "
                       f"{max(p[1] for p in metal):.3f} > {min(under):.3f}")
        if min(p[1] for p in metal) > min(under) - 2.5:
            err.append("no trigger guard hanging below the stock")
        out["lockSteelRawYCm"] = [r(min(p[1] for p in metal), 3), r(max(p[1] for p in metal), 3)]
        out["lockUndersideRawYCm"] = r(min(under), 3)

    # nut: horn round the string seat, with a claw above it
    seat = e["nock"]
    horn = [p for p in verts_of([names["nut"]]) if abs(p[2] - seat[2]) < 3.0]
    claw = [p for p in horn if p[1] > seat[1] + 0.3 and seat[2] - 1.5 < p[2] < seat[2] + 0.5]
    if not claw or min(math.dist(p[1:], seat[1:]) for p in horn) > 0.6:
        err.append("no nut claw at the string seat")

    # string: straight, seated in both prod nocks, just above the deck
    cord = {tuple(p) for p in verts_of([names["string"]])}
    tip = e["nockX"]
    nodes = {}  # string cross-sections inside the loops, by raw x
    for p in cord:
        if abs(p[0]) < tip - 0.6:
            nodes.setdefault(round(p[0], 2), []).append(p)
    axis = {x: [sum(q[i] for q in ps) / len(ps) for i in (1, 2)] for x, ps in nodes.items()}
    ends = [p for p in cord if abs(abs(p[0]) - tip) < 0.002]
    if len(axis) < 4 or min(axis, default=0) > -4 or max(axis, default=0) < 4 or not ends:
        err.append("string nodes missing")
    else:
        spread = [max(c[i] for c in axis.values()) - min(c[i] for c in axis.values()) for i in (0, 1)]
        ay, az = (sum(c[i] for c in axis.values()) / len(axis) for i in (0, 1))
        half = P["stringRadius"] * CM * math.sqrt(0.5)
        corner = 0.0
        for s in (-1, 1):  # the string end sections must lie on the same axis
            for dy in (-half, half):
                for dz in (-half, half):
                    corner = max(corner, min(math.dist(p, (s * tip, ay + dy, az + dz)) for p in ends))
        if max(spread + [corner]) > 0.01:
            err.append(f"string is not straight: node spread {vec(spread, 4)}, end offset {corner:.4f} cm")
        steel = verts_of([names["metal"]])
        gaps = []
        for s in (-1, 1):
            groove = [p for p in steel if abs(p[0] - s * tip) < 0.4]
            sections = {}  # raw x -> heights, from the shoulder over the groove to the knob
            for p in steel:
                if abs(s * p[0] - tip) < 0.7:
                    sections.setdefault(round(s * p[0], 2), []).append(p[1])
            tall = {x: max(ys) - min(ys) for x, ys in sections.items()}
            inner, outer = [h for x, h in tall.items() if x < tip - 0.4], [h for x, h in tall.items() if x > tip + 0.4]
            if not groove or not inner or not outer:
                err.append(f"no prod nock on raw X side {s}")
                continue
            lo, hi = min(p[1] for p in groove), max(p[1] for p in groove)
            if min(min(inner), min(outer)) - max(h for x, h in tall.items() if abs(x - tip) < 0.4) < 0.4:
                err.append(f"prod nock on raw X side {s} is not cut in")
            # belly plane of the groove at the nock, interpolated between its two end sections
            rear = {}
            for p in groove:
                rear[round(p[0], 2)] = min(rear.get(round(p[0], 2), 1e9), p[2])
            gap = sum(rear.values()) / len(rear) - (az + half)
            gaps.append(gap)
            if not lo < ay < hi or not -0.01 <= gap <= 0.1:
                err.append(f"string is not seated on the prod nock, raw X side {s}: gap {gap:.3f} cm")
        tops = [h[-1] for s in (-1, 1) for h in [y_hits(stock, s * 0.8, az)] if h]
        low = min(p[1] for p in cord if abs(p[0]) < 5.0)
        if len(tops) != 2 or not 0.0 <= low - max(tops) <= 0.3:
            err.append(f"string is not 0-3 mm above the stock: {vec([low - t for t in tops], 3)} cm")
        if math.dist((ay, az), e["string"][1:]) > 0.01 or abs(ay - seat[1]) > 0.01:
            err.append("string is not at the spec height or not level with the nut seat")
        out.update({"stringRawYZCm": vec((ay, az), 3), "stringAxisSpreadCm": vec(spread + [corner], 4),
                    "stringNockGapCm": vec(gaps, 3), "stringAboveStockCm": r(low - max(tops), 3) if tops else None})
    core = [p for p in stock_v if abs(p[2]) < 2.0]
    off = [abs(min(p[i] for p in core) + max(p[i] for p in core)) / 2 for i in (0, 1)] if core else [99.0]
    if max(off) > 0.2:
        err.append(f"grip is not centred on the origin: {off} cm")
    return err, out


def expect_projectile(pts, P):
    """Z extent per material key, taken from the parameter table (metres)."""
    k = pts["tip"].z / P["tipZ"]
    lean = P.get("lean", 0.0)
    wrap = [z + s * h for z, h, _ in P["bands"] for s in (-1, 1)] + [q[0] for q in P.get("pitch", [])]
    rear = -P["nock"]["prong"] if "nock" in P else P["butt"][0][0]
    steel = [q[0] for q in P["head"]] + [q[0] for q in P["socket"] or []] + [z for _, z in P.get("barb", [])]
    bands = {"wood": [rear, P["shaft"]["z"][-1]], "vane": [z for z, _ in P["vane"]], "wrap": wrap, "steel": steel}
    if "pitch" in P and max(P["pitch"][-2][0] + lean, P["pitch"][-1][0]) != P["pitch"][-1][0]:
        raise SystemExit("the pitch wrap leans past its own end")
    return {"projectile": {"bands": {n: (min(z) * k, max(z) * k) for n, z in bands.items()}, "rear": rear * k,
                           "tip": P["tipZ"] * k, "k": k}}


def clusters(points, gap=30.0):
    """Group points by angle round Z (degrees); a new group starts after an empty arc wider than gap."""
    ang = sorted(math.degrees(math.atan2(p[1], p[0])) % 360 for p in points)
    if not ang:
        return []
    cut = max(range(len(ang)), key=lambda i: (ang[i] - ang[i - 1]) % 360 if len(ang) > 1 else 0)
    ang = ang[cut:] + [q + 360 for q in ang[:cut]]
    out = [[ang[0]]]
    for q in ang[1:]:
        if q - out[-1][-1] > gap:
            out.append([])
        out[-1].append(q)
    return [(0.5 * (c[0] + c[-1])) % 360 for c in out]


def check_projectile(g, verts_of, size, expect, P):
    """Arrow and bolt file asserts in raw cm -> (errors, report fields). Every group must find its geometry."""
    err, out = [], {}
    e = expect["projectile"]
    pts = {k: sorted({tuple(p) for p in verts_of([v[0]])}) for k, v in P["materials"].items()}
    if len(P["materials"]) > 4:
        err.append(f"{len(P['materials'])} materials, 4 allowed")
    if size[2] < 8 * max(size[0], size[1]):
        err.append(f"axes: expected the length on Z, got {size}")
    radius = P["shaft"]["radius"] * CM

    # every material role is present and fills exactly its own Z band
    bands = {}
    for k, (lo, hi) in e["bands"].items():
        if not pts[k]:
            err.append(f"no geometry with the role {k}")
            continue
        bands[k] = [min(p[2] for p in pts[k]), max(p[2] for p in pts[k])]
        if abs(bands[k][0] - lo * CM) > 0.02 or abs(bands[k][1] - hi * CM) > 0.02:
            err.append(f"role {k} spans raw z {vec(bands[k], 3)}, expected {vec((lo * CM, hi * CM), 3)}")
    out["roleRawZCm"] = {k: vec(v, 3) for k, v in bands.items()}

    # straight round shaft: ring centroids on the axis, one radius all the way
    rings = {}
    for p in pts["wood"]:
        if p[2] > 1.45 and p[2] < e["bands"]["wood"][1] * CM + 0.01:
            rings.setdefault(round(p[2], 2), []).append(p)
    off = [math.hypot(sum(p[0] for p in q) / len(q), sum(p[1] for p in q) / len(q)) for q in rings.values()]
    radii = [math.hypot(p[0], p[1]) for q in rings.values() for p in q]
    if len(rings) < 4 or min(rings, default=99) > 2 or any(len(q) != P["shaft"]["sides"] for q in rings.values()):
        err.append(f"shaft rings missing: {[(z, len(q)) for z, q in sorted(rings.items())]}")
    elif max(off) > 0.001 or max(radii) - min(radii) > 0.001 or abs(max(radii) - radius) > 0.001:
        err.append(f"shaft not straight or not round: centroid {max(off):.4f} cm, "
                   f"radius {min(radii):.4f}-{max(radii):.4f} cm")
    out["shaftRings"], out["shaftCentroidWorstCm"] = len(rings), r(max(off, default=99), 5)
    out["shaftRadiusCm"] = r(max(radii, default=0), 4)
    if P["vanes"] == 2 and max(radii, default=99) > 0.65:
        err.append("bolt shaft wider than 6.5 mm radius")

    # pointed at raw +Z, and the +Z end belongs to the head
    head = pts["steel"]
    top = max(p[2] for p in g["verts"])
    end = [math.hypot(p[0], p[1]) for p in head if p[2] > top - 0.05]
    shoulder = max((math.hypot(p[0], p[1]) for p in head), default=0.0)
    if not end or max(end) > 0.1 * shoulder or shoulder < 1.2 * radius or abs(top - e["tip"] * CM) > 0.01:
        err.append(f"tip is not pointed: end radius {max(end, default=99):.3f} cm, shoulder {shoulder:.3f} cm, z {top:.2f}")
    out["tipRadiusCm"], out["headShoulderRadiusCm"] = r(max(end, default=99), 3), r(shoulder, 3)

    # fletching: N equal vanes, evenly spaced, in the rear quarter (bolt: rear third) and nothing wide in between
    outer = [p for p in pts["vane"] if math.hypot(p[0], p[1]) > 1.5 * radius]
    found = clusters(outer)
    want = sorted(math.degrees(q) % 360 for q in vane_angles(P))
    turn = max((min(abs((a - b + 180) % 360 - 180) for b in found) for a in want), default=99) if found else 99
    if len(found) != P["vanes"] or turn > 0.5:
        err.append(f"vanes at {vec(found, 1)} degrees, expected {vec(want, 1)}")
    n = P["vanes"]
    c, s = math.cos(2 * math.pi / n), math.sin(2 * math.pi / n)
    turned = [(c * p[0] - s * p[1], s * p[0] + c * p[1], p[2]) for p in pts["vane"]]
    worst = max((min(math.dist(p, q) for q in pts["vane"]) for p in turned), default=99)
    if worst > 0.002:
        err.append(f"fletching is not {n}-fold symmetric: {worst:.4f} cm")
    rear = max((p[2] for p in pts["vane"]), default=99)
    if rear > top * (0.2 if n == 3 else 0.34):
        err.append(f"fletching reaches raw z {rear:.2f} cm, not only the rear band")
    front = min([p[2] for p in head] + [p[2] for p in pts["wrap"] if p[2] > 0.5 * top])
    mid = [p for p in g["verts"] if rear + 1.0 < p[2] < front - 0.01 and math.hypot(p[0], p[1]) > radius + 0.05]
    if mid:
        err.append(f"{len(mid)} wide vertices between fletching and head")
    out["vaneAnglesDeg"], out["vaneSymmetryWorstCm"] = vec(found, 1), r(worst, 5)

    # nock at the origin: the slot along X is open behind the seat and has a prong on each side (bolt: narrow flat butt)
    if "nock" in P:
        slot = P["nock"]["slot"] * CM
        behind = [p for p in g["verts"] if p[2] < -0.01]
        seat = [p for p in g["verts"] if abs(p[2]) < 0.005 and abs(p[1]) < slot + 0.01]
        if not seat or not any(p[1] > slot for p in behind) or not any(p[1] < -slot for p in behind):
            err.append("nock seat or prongs missing at the origin")
        elif min(abs(p[1]) for p in behind) < slot:
            err.append("the nock slot is closed")
    else:
        butt = [p for p in g["verts"] if p[2] < 0.9]
        if not butt or abs(min(p[2] for p in butt)) > 0.005 or max(abs(p[0]) for p in butt) > 0.35:
            err.append("the butt does not start at the origin or is too wide for the nut")
        else:
            out["buttHalfWidthCm"] = r(max(abs(p[0]) for p in butt), 4)
    if abs(min(p[2] for p in g["verts"]) - e["rear"] * CM) > 0.005:
        err.append("the rear end is not at the expected distance from the nock seat")
    return err, out


def check_fbx(path, expect, P):
    """Assert the raw file content (not a Blender re-import); raises on the first violated group."""
    info, err = read_fbx(path), []
    names = {k: v[0] for k, v in P["materials"].items()}
    if [m[:2] for m in info["models"]] != [("Handle", "Mesh")] or len(info["geoms"]) != 1:
        raise SystemExit(f"FBX must hold one mesh Model 'Handle', got {[m[:2] for m in info['models']]}")
    lcl = {k: v for k, v in info["models"][0][2].items() if k.startswith("Lcl ")}
    for k, v in lcl.items():
        ident = 1.0 if k == "Lcl Scaling" else 0.0
        if any(abs(c - ident) > 1e-6 for c in v):
            err.append(f"residual {k} {v}")
    g = info["geoms"][0]
    lo = [min(p[i] for p in g["verts"]) / CM for i in range(3)]
    hi = [max(p[i] for p in g["verts"]) / CM for i in range(3)]
    worst = max(abs(a - b) for a, b in zip(lo + hi, list(expect["lo"]) + list(expect["hi"])))
    if worst > 1e-4:
        err.append(f"bbox deviates by {worst} m")
    if info["unit"] != 1.0:
        err.append(f"UnitScaleFactor {info['unit']} != 1 (cm)")
    if len(g["faces"]) != expect["triangles"] or any(len(f) != 3 for f in g["faces"]):
        err.append(f"triangles {len(g['faces'])} != {expect['triangles']}")

    def verts_of(names):
        ids = {info["materials"].index(n) for n in names}
        return [g["verts"][i] for f, m in zip(g["faces"], g["matIdx"]) if m in ids for i in f]

    if sorted(info["materials"]) != sorted(names.values()) or len(info["materials"]) > MAX_MATERIALS:
        err.append(f"materials {info['materials']} do not match the parameter table")
        raise SystemExit("FBX read-back failed: " + "; ".join(err))
    size = [b - a for a, b in zip(lo, hi)]
    problems, fields = FAMILIES[P["family"]]["check"](g, verts_of, size, expect, P)
    err += problems
    if g["colorLayers"] != 1 or len(g["colors"]) != 3 * len(g["faces"]):
        err.append("vertex colour layer missing or incomplete")
    mean = [sum(c[i] for c in g["colors"]) / max(1, len(g["colors"])) for i in range(3)]
    if max(abs(a - b) for a, b in zip(mean, expect["meanSrgb"])) > 0.004:
        err.append(f"mean vertex colour {mean} != {expect['meanSrgb']} (sRGB)")
    if err:
        raise SystemExit("FBX read-back failed: " + "; ".join(err))
    out = {
        "pass": True, "models": [m[0] for m in info["models"]], "geometries": 1,
        "lclTransforms": lcl or "absent (identity)", "unitScaleFactor": info["unit"], "fbxVersion": info["version"],
        "rawBboxMinCm": vec([c * CM for c in lo], 3), "rawBboxMaxCm": vec([c * CM for c in hi], 3),
        "bboxWorstDeviationM": float(f"{worst:.2e}"), "triangles": len(g["faces"]), "rawVertexCount": len(g["verts"]),
        "materials": info["materials"], "colourLayers": g["colorLayers"],
        "distinctColours": len({tuple(round(x, 4) for x in c) for c in g["colors"]}), "meanVertexColourSrgb": vec(mean),
        **{k: v for k, v in fields.items() if k != "notchRawZCm"},
        "rawVertexSha256": hashlib.sha256(json.dumps([[round(c, 4) for c in p] for p in g["verts"]]).encode()).hexdigest(),
    }
    if "notchRawZCm" in fields:
        out["notchRawZCm"] = fields["notchRawZCm"]
    return out


def expect_bow(pts, P):
    k = pts["gripUpperEnd"].z / P["gripHalf"]  # length correction applied in build()
    return {"stringY": pts["ArrowNock"].y, "notchBand": (P["shelfZ"] * k, P["shelfTop"] * k)}


def expect_crossbow(pts, P):
    k = pts["gripFrontEnd"].z / P["gripHalf"]
    return {"crossbow": {"string": to_raw(pts["stringCentre"]), "nock": to_raw(pts["ArrowNock"]), "nockX": P["nockX"],
                         "prodZ": P["prodZ"] * k, "lockBand": [z * k for z in P["lockBand"]],
                         "grooveAt": [z * k for z in (0.140, 0.260, 0.360, 0.440)]}}


def expectation(me, pts, P):
    """What the FBX must contain, from the triangulated mesh still in the build frame."""
    ca = me.color_attributes[COLOR_ATTR]
    return {"lo": to_raw([min(v.co[i] for v in me.vertices) for i in range(3)]),
            "hi": to_raw([max(v.co[i] for v in me.vertices) for i in range(3)]), "triangles": tris_of(me),
            "meanSrgb": [sum(d.color_srgb[i] for d in ca.data) / len(ca.data) for i in range(3)],
            **FAMILIES[P["family"]]["expect"](pts, P)}


def triangulate(me):
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="FIXED", ngon_method="BEAUTY")
    bm.to_mesh(me)
    bm.free()


def export_fbx(handle, pts, path, P):
    """Changes the in-memory mesh (after the .blend was saved): triangulate, turn, write, read back."""
    me = handle.data
    triangulate(me)
    expect = expectation(me, pts, P)
    # The exporter maps Blender (x, y, z) to raw (x, z, -y); +90 degrees about X first gives raw = build.
    me.transform(Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
    me.update()
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    handle.select_set(True)
    bpy.context.view_layer.objects.active = handle
    res = bpy.ops.export_scene.fbx(
        filepath=str(path), use_selection=True, apply_unit_scale=True, global_scale=1.0, axis_forward="-Z",
        axis_up="Y", bake_space_transform=True, object_types={"MESH"}, use_mesh_modifiers=False,
        add_leaf_bones=False, bake_anim=False, path_mode="STRIP", embed_textures=False, colors_type="SRGB")
    if "FINISHED" not in res:
        raise SystemExit("FBX export failed")
    return check_fbx(path, expect, P)


# ---------------------------------------------------------------- spec
def points_in(pts, centre, fn, ref="fromGrip"):
    return {n: {ref: both(fn(p)), "fromBboxCentre": both(fn(p - centre))} for n, p in pts.items()}


PRED = "PREDICTED - not measured in Studio"
BOW_TEXT = {
    "edgeNote": "a bow has no cutting edge",
    "axisOrder": "FBX raw (x, y, z) = (thickness, arrow axis, limb length)",
    "frames": {
        "build": "limbs Z (upper tip +Z), arrow toward +Y, string on -Y, arrow rest on -X, origin = grip",
        "raw": "raw FBX = build (x, y, z) in cm: upper tip +Z, string -Y, rest -X (asserted on the file)",
        "predictedRendered": "(-x, y, -z): upper tip on part-local -Z, string -Y, rest +X. " + PRED},
    "previewNote": "front looks along +Y and shows the string side; the bow profile is in side",
    "notDone": ["texture bake", "UV map", "textured FBX", "icon", "upload", "Studio import",
                "WeaponDefs row, Grip data or item", "separate or animated string, draw deformation, arrow model",
                "collision geometry"],
    "extra": {},
}
CROSSBOW_TEXT = {
    "edgeNote": "a crossbow has no cutting edge",
    "axisOrder": "FBX raw (x, y, z) = (prod width, height, stock length incl. stirrup)",
    "frames": {
        "build": "stock Z (muzzle and stirrup +Z, butt -Z), flight groove +Y, trigger -Y, prod across X, origin = grip",
        "raw": "raw FBX = build (x, y, z) in cm: muzzle +Z, groove +Y, trigger -Y, prod X (asserted on the file)",
        "predictedRendered": "(-x, y, -z): muzzle on part-local -Z, top +Y, i.e. the Tool forward and up directions at an "
                             "identity Grip. " + PRED},
    "previewNote": "top looks down on the flight groove (muzzle up); muzzle and rear look along the stock",
    "notDone": ["texture bake", "UV map", "textured FBX", "icon", "upload", "Studio import",
                "WeaponDefs row, Grip data or item", "cocked state, separate or animated string, prod flex, moving nut "
                "and trigger, bolt model", "collision geometry"],
    "extra": {"ownerLater": ["gripPitchDeg", "gripPosZ", "left hand (point foreGrip is only a proposal)"]},
}

PROJECTILE_TEXT = {
    "edgeNote": "a projectile has a point, no weapon edge; damage values are not part of the model",
    "axisOrder": "FBX raw (x, y, z) = (string direction, cock vane direction, shaft length)",
    "frames": {
        "build": "shaft Z (tip +Z, nock -Z), string in the nock along X, cock vane of an arrow +Y, vanes of the bolt +-X, "
                 "origin = seat of the nock on the string",
        "raw": "raw FBX = build (x, y, z) in cm: tip +Z, cock vane +Y (asserted on the file)",
        "predictedRendered": "(-x, y, -z): tip on part-local -Z, cock vane +Y. " + PRED},
    "previewNote": "side and top show the whole length with the tip on the left; rear looks along the shaft at the nock",
    "notDone": ["texture bake", "UV map", "textured FBX", "icon", "upload", "Studio import", "ItemData row or ammo values",
                "flight, trail or impact effects", "collision geometry"],
    "notVerified": ["orientation, scale, pivot and attachments in Studio", "vertex colours in Roblox",
                    "clearance while the bow is drawn or the projectile leaves it", "readability in flight at game distance"],
    "props": {"attachment_point": "Nock seat (0, 0, 0)", "eldoria_origin": "nock"},
    "empties": {"Nock": "nock", "Tip": "tip"},
    "extra": {},
}


def spec_weapon(P, d, centre):
    """Spec blocks of a bow or crossbow that a projectile does not have."""
    ren = points_in(d["pts"], centre, to_rendered)
    return {
        "category": "weapon",
        "identity": {"arsenalId": P["arsenalId"], "arsenalLengthStuds": P["lengthStuds"]},
        "origin": "grip (centre of the hand grip at the Blender origin)",
        "reference": {
            "hands": "two", "gripOffsetStuds": ren["grip"]["fromBboxCentre"]["studs"],
            "gripOffsetNote": f"grip centre relative to the bbox centre, predicted-rendered axes; {PRED}"},
        "attachments": {
            "status": PRED, "inFbx": False, "inBlend": True, "note": P["attachmentNote"],
            "ArrowNock": ren["ArrowNock"], "Muzzle": ren["Muzzle"]},
        "from": "fromGrip", "extra": {}}


def spec_projectile(P, d, centre):
    ren = points_in(d["pts"], centre, to_rendered, "fromNock")
    raw = points_in(d["pts"], centre, to_raw, "fromNock")
    axis = {"passesThrough": "nock and tip"}
    for name, fn, src in (("raw", to_raw, raw), ("predictedRendered", to_rendered, ren)):
        axis[name] = {"direction": vec(fn(Vector((0, 0, 1)))), "stringDirection": vec(fn(Vector((1, 0, 0)))),
                      "pointFromBboxCentre": src["nock"]["fromBboxCentre"]}
    return {
        "category": "ammunition",
        "identity": {"arsenalId": None,
                     "arsenalNote": "ammunition is not a row of the weapon arsenal. ItemData has one placeholder ammo item, "
                                    "Arrow, which matches the plain arrow; no item row was added",
                     "designLengthStuds": P["lengthStuds"]},
        "origin": "nock seat (the point where the string touches the projectile, at the Blender origin)",
        "reference": {
            "nockOffsetStuds": ren["nock"]["fromBboxCentre"]["studs"],
            "nockOffsetNote": f"nock seat relative to the bbox centre, predicted-rendered axes; {PRED}",
            "vanes": P["vanes"], "shaftRadiusM": P["shaft"]["radius"]},
        "attachments": {
            "status": PRED, "inFbx": False, "inBlend": True,
            "note": "a MeshPart pivots on its bbox centre, and with three vanes that centre lies beside the shaft axis, so use "
                    "all three components of fromBboxCentre. To load a weapon, put Nock on ArrowNock (short bow: on the point "
                    "stringLevelWithRest) and point the tip at Muzzle; on the bows move the axis up by shaftRadiusM, because "
                    "their points lie on top of the rest. On the crossbow do not move it.",
            "Nock": ren["nock"], "Tip": ren["tip"], "shaftAxis": axis},
        "from": "fromNock", "extra": {"fit": d["fit"]}}


FAMILIES = {
    "selfbow": {"build": build_selfbow, "check": check_bow, "expect": expect_bow, "shots": bow_shots,
                "text": BOW_TEXT, "spec": spec_weapon},
    "recurve": {"build": build_recurve, "check": check_bow, "expect": expect_bow, "shots": bow_shots,
                "text": BOW_TEXT, "spec": spec_weapon},
    "crossbow": {"build": build_crossbow, "check": check_crossbow, "expect": expect_crossbow, "shots": crossbow_shots,
                 "text": CROSSBOW_TEXT, "spec": spec_weapon},
    "projectile": {"build": build_projectile, "check": check_projectile, "expect": expect_projectile,
                   "shots": projectile_shots, "text": PROJECTILE_TEXT, "spec": spec_projectile, "tint": tint_projectile},
}


def write_spec(path, aid, d):
    P, lo, hi = PARAMS[aid], d["lo"], d["hi"]
    text = FAMILIES[P["family"]]["text"]
    size, centre = hi - lo, (lo + hi) / 2
    studs = vec(size / C.STUD, 3)
    own = FAMILIES[P["family"]]["spec"](P, d, centre)
    spec = {
        "id": aid, "kind": "WEAPON", "name": P["name"], "category": own["category"], **own["identity"],
        "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + vertex colours + local FBX export; no Studio import, no upload, no src/ edits",
        "source": rel(d["blend"]), "sourceSha256": sha256(d["blend"]),
        "generator": "tools/gen/build_bow_set.py", "generatorParams": f"PARAMS['{aid}'] in the generator",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "provenance": "procedural, own design, no concept pixels",
        "blenderVersion": bpy.app.version_string.split(" ")[0],
        "blenderVersionNote": "mise.toml pins 5.2.5; this asset was generated with the version above",
        "origin": own["origin"],
        "triangles": d["tris"], "vertexCount": d["verts"], "maxTriangles": P["maxTris"],
        "meshSha256": d["hash"], "geometryDeterministic": True,
        "geometryDeterministicNote": "the generator builds twice per run and aborts on a different mesh hash (vertices, "
                                     "faces, material indices, colours); --hash-only repeats it in a separate process. "
                                     "File hashes of the .blend and FBX are not claimed to be reproducible.",
        "lengthM": r(size.z), "lengthStuds": r(size.z / C.STUD, 3), **own["reference"],
        "edge": "none", "edgeNote": text["edgeNote"],
        "wearOverlay": "none authored; wear is only the painted vertex-colour variation",
        "expectedMeshSizeStuds": {
            "exportedAxes": studs, "axisOrder": text["axisOrder"],
            "predictedRenderedAxes": studs, "unscaledImportWouldBeStuds": vec(size * CM, 2)},
        "fbxUnitNote": "FBX units are cm (UnitScaleFactor 1, 1 stud = 28 cm). An unscaled import is 28x too large; "
                       "expect expectedMeshSizeStuds after a 1/28 scale.",
        "bbox": {"buildMinM": vec(lo), "buildMaxM": vec(hi), "sizeM": vec(size)},
        "frames": text["frames"],
        "attachments": own["attachments"],
        "points": {
            "raw": {"unit": "metres (x 100 = file values)", **points_in(d["pts"], centre, to_raw, own["from"])},
            "predictedRendered": {"status": PRED, **points_in(d["pts"], centre, to_rendered, own["from"])}},
        "materials": [{"name": m[0], "baseColour": m[1], "roughness": m[2],
                       "metalness": m[3] if len(m) > 3 else 0.0}
                      for m in P["materials"].values()],
        "vertexColours": {"attribute": COLOR_ATTR, "type": "BYTE_COLOR, face corner", "exportEncoding": "sRGB"},
        "qa": {"ok": d["qa"]["ok"], "issues": d["qa"]["issues"]},
        "exports": {"vertexColourFbx": {"path": rel(d["fbx"]), "sha256": sha256(d["fbx"]), "readBack": d["check"]},
                    "tracked": False},
        "previews": {"paths": d["previews"], "tracked": False,
                     "renderer": "Workbench, vertex colours (local preview, not Roblox rendering)",
                     "note": text["previewNote"]},
        "notDone": text["notDone"],
        "notVerified": text.get("notVerified", ["orientation, scale, pivot and attachments in Studio",
                                                "vertex colours in Roblox", "grip fit in the hand"]),
        **text["extra"], **own["extra"],
    }
    path.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


# ---------------------------------------------------------------- main
def targets(aid):
    return REPO / f"assets/source/{aid}.blend", REPO / f"assets/specs/{aid}.json"


def run(aid, args):
    blend, spec = targets(aid)
    fit = check_fit(aid) if "fits" in PARAMS[aid] and not args.hash_only else None
    first = mesh_hash(build(aid)[1].data)
    coll, handle, pts, qa = build(aid)
    digest = mesh_hash(handle.data)
    if first != digest:
        raise SystemExit(f"geometry is not deterministic: {first} != {digest}")
    if args.hash_only:
        want = json.loads(spec.read_text(encoding="utf-8"))["meshSha256"]
        if want != digest:
            raise SystemExit(f"mesh hash {digest} differs from the spec {want}")
        print(f"HASH OK {aid} {digest}")
        return
    C.print_qa_table([qa])
    if not qa["ok"]:
        raise SystemExit("QA failed; nothing saved")
    me = handle.data
    d = {"pts": pts, "hash": digest, "qa": qa, "tris": tris_of(me), "verts": len(me.vertices), "blend": blend,
         "fit": fit,
         "lo": Vector([min(v.co[i] for v in me.vertices) for i in range(3)]),
         "hi": Vector([max(v.co[i] for v in me.vertices) for i in range(3)])}
    C.save_blend(blend)
    hits = C.scan_blend_for_absolute_paths(blend)
    if hits:
        blend.unlink()
        raise SystemExit(f"absolute paths in the .blend, file removed: {hits}")
    d["previews"] = render(handle, REPO / f"assets/previews/{aid}", PARAMS[aid], pts)
    d["fbx"] = REPO / f"assets/export/handoff/{aid}/{aid}.fbx"
    d["check"] = export_fbx(handle, pts, d["fbx"], PARAMS[aid])
    write_spec(spec, aid, d)
    print(f"DONE {aid} tris={d['tris']} verts={d['verts']} hash={digest}")
    print("READBACK " + json.dumps(d["check"]))


def main():
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_bow_set.py --")
    ap.add_argument("--only", choices=sorted(PARAMS), action="append", help="asset id (default: all)")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--hash-only", action="store_true")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.force and not args.only:
        ap.error("--force needs --only <asset id>")
    ids = args.only or sorted(PARAMS)
    if not args.hash_only and not args.force:
        there = [rel(p) for aid in ids for p in targets(aid) if p.exists()]
        if there:
            raise SystemExit(f"refusing to overwrite without --only <asset id> --force: {', '.join(there)}")
    for aid in ids:
        run(aid, args)


if __name__ == "__main__":
    main()
