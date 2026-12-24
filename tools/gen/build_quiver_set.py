"""Quiver sets for human / bandit, elf, dwarf and orc: per people one body with strap and three fill levels (empty, few, full).

Local build only: no upload, no Studio, no src/ edits, not wired into the character kits. Runs inside Blender's bundled
Python:

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_quiver_set.py -- --only eldoria-accessory-quiver-human-empty-v1 [--force]

  --force          overwrite an existing .blend and spec (refused otherwise); needs --only
  --hash-only      build in memory, compare the mesh hashes with the spec, write nothing
  --lineup [FBX]   only render the owner lineup; FBX = optional export of the old quiver to compare with
  --people P       whose set --lineup shows: human (default), elf, dwarf or orc
  --sweep          print the clearance of the elf quiver to the real elf kit over depth and size, write nothing

Frames (this is the accessory convention of tools/gen/characters, NOT the weapon convention of build_bow_set.py)
  design    studs, character frame of chars_common: Z up, face -Y, character left +X, feet at z = 0.
  .blend    metres, same axes, origin = BodyBackAttachment.
  FBX       as chars_common.export_fbx: vertices in metres plus the exporter's -90 degree X rotation and scale 100 on
            the model; the effective file coordinates are (x, z, -y) in cm.
  Roblox    chars_common.blender_to_roblox: (-x, z, y), character faces -Z. PREDICTED, not measured in Studio.
  worn kit  human and elf are fitted in the approximate block frame of chars_common, unchanged. Dwarf and orc are fitted in
            the measured frame (rig_frame, assets/specs/r15-reference-rig.json): same BodyBackAttachment, but the torso top
            is 1.061 studs above it instead of 0.8, so neck, shoulder and head pieces sit 0.21 to 0.26 studs higher.
  scale     everything is built UNSCALED, like tools/gen/characters/orc.py. EldoriaRaceSystem scales the orc at runtime
            (BODY_SCALES: width 1.25, depth 1.15, height 1.1, head 0.92); the dwarf has no entry there.

The body (tube, trim, strap, buckle) comes from one shared builder and is joined first, so its vertices, faces and colours
are bit-identical in all three meshes of a people. The arrows only move the bounding box, and a MeshPart pivots on the
centre of its box: handleAttachmentPositionStuds in each spec compensates for that.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "characters"))
import build_bow_set as B  # noqa: E402  (read-only helpers and the colours of the plain arrow)
import chars_common as cc  # noqa: E402
import common as C  # noqa: E402

REPO = B.REPO
STUD = C.STUD
ATTACHMENT = "BodyBackAttachment"
BODY_PART, ORIGIN = cc.R15_ATTACHMENTS[ATTACHMENT][0], Vector(cc.R15_ATTACHMENTS[ATTACHMENT][1])
CLOTH_M = 0.01  # cloth margin kept free around the UpperTorso
PLAIN = B.PARAMS["eldoria-weapon-arrow-plain-v1"]
PRED = "PREDICTED - not measured in Studio"

# Shared body. Studs; "t" runs along the tube axis, 0 = tube centre, positive toward the opening.
BODY = {
    "seed": 31,
    "sides": 10,
    "centre": (-0.30, 0.935, 3.25),
    "leanDeg": 20.0,  # toward the character's right shoulder (-X)
    "bottom": (-0.73, 0.205), "mouth": (0.74, 0.278), "inner": (0.74, 0.240), "floor": (0.28, 0.222),  # t, radius
    "rim": [(0.234, 0.680), (0.300, 0.680), (0.306, 0.770), (0.234, 0.770)],  # radius, t
    "base": [(-0.765, 0.150), (-0.725, 0.236), (-0.600, 0.240)],  # t, radius
    "upperBand": [(0.250, 0.430), (0.300, 0.500), (0.250, 0.570)],  # radius, t
    "cord": [(-0.530, 0.244), (-0.430, 0.249)],  # t, radius: turns of cord that hold the lower lug
    "knot": ((0.10, 0.245, -0.480), (0.09, 0.06, 0.12)),  # tube frame: position, size
    "lugs": {"upper": ((-0.475, 0.658, 3.725), (0.21, 0.076, 0.20)), "lower": ((-0.125, 0.690, 2.775), (0.19, 0.12, 0.17))},
    "strapWidth": 0.15, "strapThick": 0.045,
    # inner face of the strap and its outward normal: from the upper lug over the right shoulder, down across the
    # chest, round the left side under the arm and back up to the lower lug
    "strap": [
        ((-0.475, 0.632, 3.725), (0, 1, 0)), ((-0.660, 0.622, 3.920), (0, 1, 0.35)),
        ((-0.745, 0.540, 4.060), (0, 0.5, 0.87)), ((-0.815, -0.545, 4.060), (0, -0.5, 0.87)),
        ((-0.760, -0.625, 3.920), (0, -1, 0.35)), ((-0.250, -0.640, 3.510), (0, -1, 0)),
        ((0.350, -0.640, 3.060), (0, -1, 0)), ((0.930, -0.620, 2.670), (0.25, -1, 0)),
        ((1.062, -0.530, 2.600), (0.87, -0.5, 0)), ((1.062, 0.530, 2.480), (0.87, 0.5, 0)),
        ((0.930, 0.620, 2.480), (0.25, 1, 0)), ((0.400, 0.632, 2.600), (0, 1, 0)),
        ((-0.125, 0.645, 2.775), (0, 1, 0)),
    ],
    "buckleSegment": (5, 0.42),  # strap segment and position on it
    "buckle": {"outer": (0.115, 0.105), "inner": (0.083, 0.070), "sink": 0.012, "rise": 0.034},  # half width, half length
}
# Upper 35-38 % of the plain arrow: nock end up, no head, the lower part does not exist. Metres, z = 0 at the nock seat.
ARROW = {
    "topLengthM": 0.2850,
    "nockEnd": -0.0055, "nockCollar": 0.0140, "radius": 0.0042, "nockRadius": 0.0052,
    "vane": [(0.0190, 0.0012), (0.0235, 0.0182), (0.0700, 0.0150), (0.1130, 0.0012)],  # plain outline, 4 points
    "vaneHalf": 0.0008,
    "wallMarginStuds": 0.008,
}
# Each arrow: floor radius, floor angle, opening radius, opening angle, roll (degrees), depth below the floor (studs)
SETS = {
    "eldoria-accessory-quiver-human-empty-v1": {"people": "human", "fill": "empty", "maxTris": 500, "arrows": []},
    "eldoria-accessory-quiver-human-few-v1": {"people": "human", "fill": "few", "maxTris": 800, "arrows": [
        (0.08, 200, 0.185, 172, 20, 0.020), (0.10, 120, 0.165, 108, 75, 0.060), (0.06, 330, 0.185, 20, 45, 0.030),
        (0.10, 250, 0.170, 262, 5, 0.050), (0.03, 60, 0.060, 330, 100, 0.090)]},
    "eldoria-accessory-quiver-human-full-v1": {"people": "human", "fill": "full", "maxTris": 1200, "arrows": [
        (0.150, 0, 0.190, 4, 8, 0.030), (0.150, 45, 0.188, 46, -10, 0.080), (0.140, 90, 0.190, 92, 14, 0.020),
        (0.150, 135, 0.186, 134, -6, 0.060), (0.150, 180, 0.190, 184, 10, 0.035), (0.140, 225, 0.188, 226, -14, 0.095),
        (0.150, 270, 0.190, 268, 6, 0.025), (0.150, 315, 0.186, 318, -9, 0.070), (0.055, 20, 0.075, 30, 18, 0.045),
        (0.055, 110, 0.080, 118, -16, 0.100), (0.055, 200, 0.075, 212, 12, 0.055), (0.055, 290, 0.080, 296, -8, 0.085)]},
}
ARROW_COUNT = {"empty": 0, "few": 5, "full": 12}  # required number, checked against the finished parts
KNOWN_CUTS = {
    "status": "known, not fixed; measured once on the exported FBX of the existing human accessories, not checked by the build",
    "Jerkin_Leather": "skirt, one crossed chest strap and brass ring (see jerkinFit.notCovered)",
    "Mantle_Ranger": "capelet and cloak cut the tube, rim, upper band and arrows; the capelet also the strap, buckle and upper "
                     "lug, the cloak also the cord and base cap",
    "Hood_Ranger": "cuts the tube, rim and strap, in the full variant also the arrows",
    "note": "all three belong to the Waldlaeufer set, so this quiver does not fit that set as it is",
}
FILL_RULE = {
    "unit": "absolute number of arrows the character carries, not a share of maxStack",
    "rule": [{"minArrows": 0, "maxArrows": 0, "fill": "empty"}, {"minArrows": 1, "maxArrows": 9, "fill": "few"},
             {"minArrows": 10, "maxArrows": None, "fill": "full"}],  # write_spec adds the id of the people
    "note": "maxStack 99 of Arrow in ItemData is only a placeholder, so the limits do not depend on it. Used by slice 3e "
            "(docs/RANGED-ANIMATION.md section 9); nothing reads it yet.",
}
# ---- elf: slim bark tube. Same frames and units as BODY; centre y and the radii are the result of --sweep, not a style choice.
ELF_BODY = {
    "seed": 47,
    "sides": 8,
    "centre": (-0.30, 1.14, 3.20),
    "leanDeg": 20.0,
    "outer": [(-0.72, 0.168), (-0.20, 0.206), (0.28, 0.196), (0.74, 0.262)],  # t, radius: foot, belly, waist, flared mouth
    "mouth": (0.74, 0.262), "inner": (0.74, 0.240), "floor": (0.28, 0.178), "minWall": 0.012,
    "rim": [(0.234, 0.690), (0.286, 0.690), (0.294, 0.768), (0.234, 0.768)],
    "base": [(-0.800, 0.070), (-0.730, 0.206), (-0.620, 0.200)],
    "band": [(-0.560, 0.196), (-0.500, 0.200)],  # solid gold band below the floor of the opening
    "leaf": [(-0.450, 0.0), (-0.340, 0.060), (-0.190, 0.102), (0.000, 0.108), (0.190, 0.080), (0.360, 0.036), (0.520, 0.0)],
    "leafRise": (0.018, 0.056, 0.008),  # edge and midrib above the bark, underside below it
    "leaflet": {"t": -0.300, "half": (0.125, 0.042, 0.022), "tilt": 28.0},  # one on each neighbouring face
    # end at the strap (centre, half width, half height), end at the tube (angle of the face, t, shift along the face)
    "lugs": {"upper": ((-0.715, 0.610, 3.720), (0.048, 0.080), (225, 0.500, -0.018)),
             "lower": ((-0.130, 0.613, 2.740), (0.070, 0.070), (270, -0.440, 0.0))},
    "strapWidth": 0.14, "strapThick": 0.030,
    # on the tunic and under the cloak: upper lug, right shoulder between tunic and hair, chest below the mantle petals
    "strap": [
        ((-0.715, 0.605, 3.720), (0, 1, 0)), ((-0.910, 0.605, 3.890), (0, 1, 0)), ((-0.950, 0.600, 4.030), (-0.15, 1, 0.35)),
        ((-0.950, 0.505, 4.120), (-0.30, 0.35, 1)), ((-0.950, -0.505, 4.120), (-0.30, -0.35, 1)),
        ((-0.950, -0.605, 4.030), (-0.15, -1, 0.35)), ((-0.910, -0.625, 3.730), (0, -1, 0)),
        ((0.930, -0.628, 2.640), (0.15, -1, 0)), ((1.092, -0.520, 2.580), (1, -0.35, 0)),
        ((1.092, 0.520, 2.550), (1, 0.35, 0)), ((0.930, 0.608, 2.550), (0.15, 1, 0)), ((-0.130, 0.608, 2.740), (0, 1, 0)),
    ],
    "buckleSegment": (6, 0.46),
    # leaf outline across and along the strap, the hole is the same outline scaled
    "buckle": {"outline": [(0.0, -0.170), (0.112, -0.050), (0.084, 0.080), (0.0, 0.205), (-0.084, 0.080), (-0.112, -0.050)],
               "hole": 0.66, "sink": 0.010, "rise": 0.030},
}
ELF_ARROW = {
    "topLengthM": 0.2850,
    "nockEnd": -0.0055, "nockCollar": 0.0140, "radius": 0.0040, "nockRadius": 0.0052,
    "vane": [(0.0180, 0.0012), (0.0290, 0.0172), (0.0760, 0.0128), (0.1240, 0.0012)],  # longer and slimmer than the human one
    "vaneHalf": 0.0008,
    "cockTint": (0.60, 0.80, 0.62),  # pale moss on the cock vane
    "wallMarginStuds": 0.008,
}
SETS.update({
    "eldoria-accessory-quiver-elf-empty-v1": {"people": "elf", "fill": "empty", "maxTris": 500, "arrows": []},
    "eldoria-accessory-quiver-elf-few-v1": {"people": "elf", "fill": "few", "maxTris": 800, "arrows": [
        (0.070, 200, 0.180, 175, 20, 0.020), (0.090, 115, 0.170, 105, 75, 0.060), (0.060, 335, 0.180, 20, 45, 0.030),
        (0.090, 250, 0.165, 262, 5, 0.050), (0.030, 60, 0.050, 330, 100, 0.090)]},
    "eldoria-accessory-quiver-elf-full-v1": {"people": "elf", "fill": "full", "maxTris": 1200, "arrows": [
        (0.120, 0, 0.186, 4, 8, 0.030), (0.120, 45, 0.184, 46, -10, 0.080), (0.115, 90, 0.186, 92, 14, 0.020),
        (0.120, 135, 0.182, 134, -6, 0.060), (0.120, 180, 0.186, 184, 10, 0.035), (0.115, 225, 0.184, 226, -14, 0.095),
        (0.120, 270, 0.186, 268, 6, 0.025), (0.120, 315, 0.182, 318, -9, 0.070), (0.048, 20, 0.075, 30, 18, 0.045),
        (0.048, 110, 0.080, 118, -16, 0.100), (0.048, 200, 0.075, 212, 12, 0.055), (0.048, 290, 0.080, 296, -8, 0.085)]},
})
# ---- dwarf and orc: fitted to the worn kits in the MEASURED R15 frame (see rig_frame). Both carry the quiver on one girth
# strap that runs under both arms, because pauldrons, collar and head leave no room for a strap over the shoulder.
DWARF_BODY = {
    "seed": 61,
    "sides": 12,
    "centre": (-0.13, 1.075, 3.10),
    "leanDeg": 16.0,
    "outer": [(-0.66, 0.262), (-0.10, 0.278), (0.66, 0.300)],  # t, radius: stout, slightly conical iron tube
    "mouth": (0.66, 0.300), "inner": (0.66, 0.262), "floor": (0.20, 0.215), "minWall": 0.020,
    "rim": [(0.256, 0.590), (0.330, 0.580), (0.352, 0.620), (0.345, 0.710), (0.318, 0.730), (0.256, 0.730)],  # radius, t
    "base": [(-0.735, 0.150), (-0.715, 0.235), (-0.670, 0.292), (-0.560, 0.292), (-0.535, 0.270)],  # t, radius
    "bands": {"upper": [(0.270, 0.420), (0.314, 0.410), (0.324, 0.450), (0.322, 0.500), (0.270, 0.510)],
              "lower": [(0.252, -0.400), (0.290, -0.410), (0.300, -0.370), (0.302, -0.320), (0.258, -0.310)]},
    "bandRivets": {"upper": (0.458, 0.323), "lower": (-0.360, 0.301), "rim": (0.665, 0.349)}, "rivetCount": 8,  # t, radius
    "ribs": {"angles": (28, 152, 208, 332), "t": (-0.55, 0.60), "halfWidth": 0.034, "rise": 0.030},
    "plate": {"t": 0.045, "half": (0.158, 0.285), "corner": 0.075, "back": 0.236, "frame": 0.318, "stone": 0.338, "rune": 0.354,
              "runeSize": 0.34, "runeWidth": 0.040},
    # iron carrier plate on the cuirass over its back ridge: centre, half width, half depth, half height
    "carrier": {"centre": (-0.08, 0.710, 3.300), "half": (0.360, 0.026, 0.350), "corner": 0.09},
    "carrierRivets": [(-0.285, 0.285), (0.285, 0.285), (-0.285, -0.285), (0.285, -0.285)],
    "lugs": {"upper": ((-0.150, 0.722, 3.420), (0.115, 0.070), 0.300), "lower": ((-0.075, 0.722, 2.990), (0.115, 0.070), -0.150)},
    "strapWidth": 0.21, "strapThick": 0.040,
    # inner face and outward normal, from the carrier round the right side, the chest (behind the beard) and the left side
    "strap": [
        ((-0.330, 0.660, 3.400), (0, 1, 0)), ((-0.920, 0.640, 3.400), (0, 1, 0)), ((-1.050, 0.570, 3.400), (-1, 1, 0)),
        ((-1.092, 0.440, 3.400), (-1, 0.2, 0)), ((-1.092, -0.440, 3.400), (-1, -0.2, 0)), ((-1.050, -0.570, 3.400), (-1, -1, 0)),
        ((-0.920, -0.628, 3.400), (0, -1, 0)), ((0.920, -0.628, 3.400), (0, -1, 0)), ((1.050, -0.570, 3.400), (1, -1, 0)),
        ((1.092, -0.440, 3.400), (1, -0.2, 0)), ((1.092, 0.440, 3.400), (1, 0.2, 0)), ((1.050, 0.570, 3.400), (1, 1, 0)),
        ((0.920, 0.640, 3.400), (0, 1, 0)), ((0.170, 0.660, 3.400), (0, 1, 0)),
    ],
    "buckleSegment": (6, 0.90),
    "buckle": {"outer": (0.140, 0.100), "inner": (0.106, 0.064), "sink": 0.012, "rise": 0.026},
    "strapRivets": [(6, 0.16), (6, 0.07), (0, 0.55), (12, 0.45)],  # segment, position
}
DWARF_ARROW = {
    "topLengthM": 0.2850,
    "nockEnd": -0.0055, "nockCollar": 0.0150, "radius": 0.0050, "nockRadius": 0.0064,  # thick war shafts, iron nock collar
    "vane": [(0.0190, 0.0014), (0.0230, 0.0170), (0.0800, 0.0170), (0.1010, 0.0014)],  # short, square cut
    "vaneHalf": 0.0009,
    "cockTint": (1.45, 0.62, 0.14),  # amber paint on the cock vane
    "wallMarginStuds": 0.008,
}
ORC_BODY = {
    "seed": 83,
    "sides": 14,
    "centre": (0.22, 1.300, 3.03),
    "leanDeg": 12.0,
    "pitchDeg": 11.0,  # the mouth stands farther from the back than the foot, so the tops clear the fur collar
    # t, radius: sagging hide sack, no straight line
    "outer": [(-0.755, 0.110), (-0.700, 0.205), (-0.580, 0.272), (-0.360, 0.304), (-0.120, 0.294), (0.120, 0.270),
              (0.340, 0.262), (0.520, 0.276), (0.660, 0.304)],
    "mouth": (0.660, 0.304), "inner": (0.660, 0.266), "floor": (0.200, 0.215), "minWall": 0.020,
    "rim": [(0.258, 0.620), (0.318, 0.612), (0.342, 0.650), (0.338, 0.700), (0.306, 0.724), (0.258, 0.710)],  # radius, t
    "ruff": {"t": 0.545, "radius": 0.292, "minor": 0.072, "major": 20, "jag": 0.62, "droop": 1.0},
    "hoops": {"upper": [(0.248, 0.300), (0.286, 0.292), (0.296, 0.335), (0.288, 0.378), (0.248, 0.370)],
              "lower": [(0.286, -0.420), (0.318, -0.428), (0.328, -0.385), (0.324, -0.340), (0.286, -0.332)]},
    "hoopRivets": {"upper": (0.335, 0.295), "lower": (-0.384, 0.327)}, "rivetCount": 7,
    "ribs": [(28, 1.0), (152, 0.94), (-22, 0.90), (202, 0.96)],  # angle, length factor
    "rib": {"t": (-0.560, 0.500), "radius": (0.022, 0.040, 0.043, 0.036, 0.024, 0.006), "lift": 0.018, "sides": 6},
    "claw": [((0.0, 0.05, -0.690), 0.085), ((0.02, 0.075, -0.790), 0.064), ((0.045, 0.135, -0.870), 0.036), ((0.065, 0.205, -0.915), 0.005)],
    "skull": {"at": (0.0, 0.335, -0.020), "half": (0.135, 0.105, 0.128)},
    # stitched seam of the sack: angle and heights
    "stitches": {"angle": 118, "t": (-0.260, -0.170, -0.080, 0.010, 0.100, 0.190), "half": (0.050, 0.010, 0.013)},
    "carrier": {"centre": (0.19, 0.725, 3.190), "half": (0.330, 0.040, 0.400)},  # rounded hide pad on the harness
    "lugs": {"upper": ((0.155, 0.735, 3.420), (0.090, 0.075), 0.200), "lower": ((0.235, 0.735, 2.930), (0.090, 0.080), -0.200)},
    "strapWidth": 0.13, "strapThick": 0.036,
    # sagging girth strap: sides between bracer cuff and shoulder fur, front below the skull boss of the harness
    "strap": [
        ((-0.080, 0.692, 3.400), (0, 1, 0)), ((-0.640, 0.688, 3.405), (0, 1, 0)), ((-0.930, 0.625, 3.405), (-0.2, 1, 0)),
        ((-1.074, 0.585, 3.405), (-1, 1, 0)), ((-1.090, 0.420, 3.405), (-1, 0.2, 0)), ((-1.090, -0.420, 3.405), (-1, -0.2, 0)),
        ((-1.074, -0.585, 3.395), (-1, -1, 0)), ((-0.930, -0.625, 3.350), (-0.1, -1, 0)), ((-0.450, -0.692, 2.975), (0, -1, 0)),
        ((-0.130, -0.692, 2.765), (0, -1, 0)), ((0.130, -0.692, 2.765), (0, -1, 0)), ((0.450, -0.692, 2.975), (0, -1, 0)),
        ((0.930, -0.625, 3.350), (0.1, -1, 0)), ((1.074, -0.585, 3.395), (1, -1, 0)), ((1.090, -0.420, 3.405), (1, -0.2, 0)),
        ((1.090, 0.420, 3.405), (1, 0.2, 0)), ((1.074, 0.585, 3.405), (1, 1, 0)), ((0.930, 0.625, 3.405), (0.2, 1, 0)),
        ((0.640, 0.688, 3.405), (0, 1, 0)), ((0.460, 0.692, 3.400), (0, 1, 0)),
    ],
    "buckleSegment": (11, 0.36),
    "toggle": [(-0.150, 0.006), (-0.110, 0.030), (-0.030, 0.024), (0.030, 0.024), (0.110, 0.030), (0.150, 0.006)],  # along, radius
}
ORC_ARROW = {
    "topLengthM": 0.2850,
    "nockEnd": -0.0055, "nockCollar": 0.0150, "radius": 0.0048, "nockRadius": 0.0066,
    "vane": [(0.0170, 0.0014), (0.0360, 0.0178), (0.0620, 0.0110), (0.1010, 0.0014)],  # ragged: high shoulder, torn tail
    "vaneHalf": 0.0010,
    "cockTint": (0.62, 0.075, 0.075),  # dried red
    "wallMarginStuds": 0.008,
}
SETS.update({
    "eldoria-accessory-quiver-dwarf-empty-v1": {"people": "dwarf", "fill": "empty", "maxTris": 2300, "arrows": []},
    "eldoria-accessory-quiver-dwarf-few-v1": {"people": "dwarf", "fill": "few", "maxTris": 2600, "arrows": [
        (0.090, 200, 0.194, 172, 20, 0.020), (0.110, 118, 0.180, 106, 75, 0.060), (0.070, 330, 0.194, 20, 45, 0.030),
        (0.110, 250, 0.185, 262, 5, 0.050), (0.030, 60, 0.060, 330, 100, 0.080)]},
    "eldoria-accessory-quiver-dwarf-full-v1": {"people": "dwarf", "fill": "full", "maxTris": 3000, "arrows": [
        (0.155, 0, 0.206, 4, 8, 0.030), (0.155, 45, 0.204, 46, -10, 0.075), (0.150, 90, 0.206, 92, 14, 0.020),
        (0.155, 135, 0.202, 134, -6, 0.055), (0.155, 180, 0.206, 184, 10, 0.035), (0.150, 225, 0.204, 226, -14, 0.080),
        (0.155, 270, 0.206, 268, 6, 0.025), (0.155, 315, 0.202, 318, -9, 0.065), (0.060, 20, 0.082, 30, 18, 0.045),
        (0.060, 110, 0.086, 118, -16, 0.080), (0.060, 200, 0.082, 212, 12, 0.055), (0.060, 290, 0.086, 296, -8, 0.075)]},
    "eldoria-accessory-quiver-orc-empty-v1": {"people": "orc", "fill": "empty", "maxTris": 2900, "arrows": []},
    "eldoria-accessory-quiver-orc-few-v1": {"people": "orc", "fill": "few", "maxTris": 3200, "arrows": [
        (0.110, 205, 0.196, 165, 25, 0.030), (0.100, 110, 0.190, 98, 80, 0.070), (0.080, 320, 0.196, 28, 40, 0.020),
        (0.105, 245, 0.150, 280, 10, 0.055), (0.030, 70, 0.080, 320, 95, 0.080)]},
    "eldoria-accessory-quiver-orc-full-v1": {"people": "orc", "fill": "full", "maxTris": 3600, "arrows": [
        (0.150, 0, 0.208, 6, 12, 0.020), (0.155, 45, 0.200, 44, -14, 0.080), (0.145, 90, 0.208, 94, 20, 0.040),
        (0.155, 135, 0.200, 132, -10, 0.060), (0.150, 180, 0.208, 186, 16, 0.025), (0.150, 225, 0.198, 224, -18, 0.080),
        (0.150, 270, 0.196, 266, 9, 0.050), (0.155, 315, 0.204, 320, -12, 0.075), (0.060, 25, 0.088, 36, 22, 0.030),
        (0.060, 115, 0.080, 124, -20, 0.080), (0.060, 205, 0.090, 216, 15, 0.060), (0.060, 295, 0.082, 300, -11, 0.080)]},
})
DWARF_MATERIALS = {  # iron, bronze and leather: names, colours, roughness and metalness of tools/gen/characters/dwarf.py
    "iron": ("Dwarf_Iron", "#42444C", 0.55, 0.35), "bronze": ("Dwarf_Bronze", "#B67436", 0.45, 0.45),
    "leather": ("Dwarf_LeatherDark", "#3A261A", 0.75),
    "wood": ("Quiver | dwarf arrow wood", "#8A6236", 0.75), "vane": ("Quiver | grey goose feather", "#B9B6AC", 0.85),
}
ORC_MATERIALS = {  # names, colours, roughness and metalness of tools/gen/characters/orc.py
    "hide": ("Orc_Hide", "#60402A", 0.8), "dark": ("Orc_HideDark", "#38271D", 0.8), "rust": ("Orc_Rust", "#8A4424", 0.8, 0.15),
    "bone": ("Orc_Bone", "#DACCAA", 0.7), "fur": ("Orc_Fur", "#AA9C84", 0.95),
}
# Colours that are only vertex paint on one of the five materials (sRGB of the kit palettes)
AMBER, STONE_GREY, IRON_EDGE = "#FFA42C", "#7E7C76", "#70727C"
EMBER, ORC_IRON, ORC_CORD = "#FF701A", "#4A484C", "#A08A62"
MATERIALS = {
    "leather": ("Quiver | brown leather", "#80532F", 0.75), "dark": ("Quiver | dark leather", "#4A2E1C", 0.8),
    "brass": ("Quiver | brass", "#C9A043", 0.45, 1.0),
    "wood": ("Quiver | ash wood and cord", PLAIN["materials"]["wood"][1], 0.75),
    "vane": ("Quiver | goose feather", PLAIN["materials"]["vane"][1], 0.85),
}
ELF_MATERIALS = {  # names, colours and roughness of the palette in tools/gen/characters/elf.py
    "bark": ("Elf_Bark", "#644C38", 0.75), "dark": ("Elf_BarkDark", "#3E2E24", 0.75),
    "silver": ("Elf_Silver", "#C6CED4", 0.4, 0.45), "gold": ("Elf_LeafGold", "#D6AC4C", 0.45, 0.45),
    "vane": ("Elf_Feather", "#ECEEE2", 0.9),
}
# The worn elf kit the elf quiver has to live with: read-only, see outfit()
ELF_OUTFIT = "assets/source/eldoria-characters-elf-v2.blend"
RIG = "assets/specs/r15-reference-rig.json"
OUTFIT_MARGIN_M = 0.005
OLD_ELF_TUBE = {"centre": (-0.30, 1.08, 3.20), "radius": 0.22, "halfLength": 0.75}  # elf.py quiver(); known to cut the hair
r, vec, both = B.r, B.vec, B.both


# ---------------------------------------------------------------- frames
def tube_matrix(body):
    """Tube frame (studs, z along the axis toward the opening) -> design frame (studs)."""
    m = Matrix.Translation(Vector(body["centre"])) @ Matrix.Rotation(-math.radians(body["leanDeg"]), 4, "Y")
    return m @ Matrix.Rotation(-math.radians(body["pitchDeg"]), 4, "X") if "pitchDeg" in body else m


def rig_frame():
    """(parts, attachments) like the tables of chars_common, but from the measured rig. BodyBackAttachment keeps its place."""
    rig = json.loads((REPO / RIG).read_text(encoding="utf-8"))["parts"]
    local = lambda part, name: Vector((-rig[part]["attachments"][name][0], rig[part]["attachments"][name][2],  # noqa: E731
                                       rig[part]["attachments"][name][1]))  # Roblox axes -> Blender axes
    centre = {BODY_PART: ORIGIN - local(BODY_PART, ATTACHMENT)}
    joints = [(BODY_PART, "Head", "Neck"), (BODY_PART, "LowerTorso", "Waist")]
    for s in ("Left", "Right"):
        joints += [(BODY_PART, f"{s}UpperArm", f"{s}Shoulder"), (f"{s}UpperArm", f"{s}LowerArm", f"{s}Elbow"),
                   (f"{s}LowerArm", f"{s}Hand", f"{s}Wrist"), ("LowerTorso", f"{s}UpperLeg", f"{s}Hip"),
                   (f"{s}UpperLeg", f"{s}LowerLeg", f"{s}Knee"), (f"{s}LowerLeg", f"{s}Foot", f"{s}Ankle")]
    for a, c, name in joints:
        centre[c] = centre[a] + local(a, f"{name}RigAttachment") - local(c, f"{name}RigAttachment")
    parts = {n: (tuple(centre[n]), (q["size"][0], q["size"][2], q["size"][1])) for n, q in rig.items()}
    points = {name: (n, tuple(centre[n] + local(n, name))) for n, q in rig.items() for name in q["attachments"]
              if not name.endswith("RigAttachment")}
    return parts, points


APPROX = (cc.R15_PARTS, cc.R15_ATTACHMENTS)
MEASURED = rig_frame()


def to_build(p):
    """Design studs -> .blend metres (origin = attachment)."""
    return (Vector(p) - ORIGIN) * STUD


def to_design(p):
    return Vector(p) / STUD + ORIGIN


def handle_offset(lo, hi):
    """Attachment position in the Handle (studs, Roblox axes): the attachment relative to the bbox centre."""
    return Vector(cc.blender_to_roblox(tuple(-(lo + hi) / 2 / STUD)))


def bounds(points):
    return Vector([min(p[i] for p in points) for i in range(3)]), Vector([max(p[i] for p in points) for i in range(3)])


# ---------------------------------------------------------------- solids
def ring(t, radius, n):
    return [Vector((radius * math.cos(a), radius * math.sin(a), t)) for a in
            (2 * math.pi * (k + 0.5) / n for k in range(n))]


def closed_loops(loops):
    """Closed solid through equally sized loops that end where they start (a ring)."""
    bm = bmesh.new()
    vr = [[bm.verts.new(p) for p in lo] for lo in loops]
    n = len(loops[0])
    for a, b in zip(vr, vr[1:] + vr[:1]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    return bm


def lathe_ring(profile, n):
    """(radius, t) section turned round the tube axis."""
    return closed_loops([[Vector((q * math.cos(a), q * math.sin(a), t)) for q, t in profile] for a in
                         (2 * math.pi * (k + 0.5) / n for k in range(n))])


def strap_frames(body):
    """(inner point, tangent, width direction, normal) for every strap station."""
    pts = [Vector(p) for p, _ in body["strap"]]
    out = []
    for i, (p, n) in enumerate(body["strap"]):
        n = Vector(n).normalized()
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        b = t.cross(n).normalized()
        out.append((Vector(p), t, b, b.cross(t).normalized()))
    return out


def frame_box(o, axes, half):
    """Rings of a box for B.skin: along axes[2]."""
    x, y, z = axes
    return [[o + x * sx * half[0] + y * sy * half[1] + z * sz * half[2] for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            for sz in (-1, 1)]


class Build:
    """Emits parts in metres and remembers name, colour rule and group of each one in join order."""

    def __init__(self, aid):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.aid, self.P = aid, SETS[aid]
        self.style = PEOPLE[self.P["people"]]
        self.asset = C.begin_asset(
            C.new_library(), aid, f"{self.style['label']} quiver {self.P['fill']} v1", kind="ITEM", origin="grip", max_tris=self.P["maxTris"],
            props={"roblox_import": "accessory convention, see tools/gen/build_quiver_set.py; 1 stud = 0.28 m",
                   "attachment_point": f"{ATTACHMENT} (0, 0, 0)", "eldoria_origin": "grip", "eldoria_attachment": ATTACHMENT,
                   "eldoria_body_part": BODY_PART, "eldoria_fill": self.P["fill"]})
        self.mats = {k: C.material(*v) for k, v in self.style["materials"].items()}
        self.parts = []  # (name, object, matrix part -> .blend)

    def add(self, name, bm, mats, matrix, smooth=True, angle=40.0):
        """matrix: part frame -> design studs."""
        world = Matrix.Scale(STUD, 4) @ Matrix.Translation(-ORIGIN) @ matrix
        keys = mats if isinstance(mats, tuple) else (mats,)
        o = C.emit(self.asset, name, bm, [self.mats[k] for k in keys], world, smooth=smooth, angle=angle)
        self.parts.append((name, o, world))
        return o


def build_body(b):
    """The part every variant of one people shares."""
    b.style["build"](b)


def human_body(b):
    P = b.style["body"]
    T, I, n = tube_matrix(P), Matrix.Identity(4), P["sides"]
    rings = [ring(*P[k], n) for k in ("bottom", "mouth", "inner", "floor")]
    b.add("tube", B.skin(rings, lambda i, k: 0 if i < 2 else 1), ("leather", "dark"), T)
    b.add("rim", lathe_ring(P["rim"], n), "brass", T, angle=50)
    b.add("base cap", B.skin([ring(*q, n) for q in P["base"]]), "brass", T, angle=50)
    b.add("upper band", lathe_ring(P["upperBand"], n), "dark", T, angle=70)
    b.add("cord", B.skin([ring(*q, n) for q in P["cord"]]), "wood", T, angle=50)
    at, size = P["knot"]
    axes = [Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))]
    b.add("cord knot", B.skin(frame_box(Vector(at), axes, [s / 2 for s in size])), "wood", T, smooth=False)
    for key, (at, size) in P["lugs"].items():
        b.add(f"lug {key}", B.skin(frame_box(Vector(at), axes, [s / 2 for s in size])), "dark", I, smooth=False)

    w, h = P["strapWidth"] / 2, P["strapThick"]
    fr = strap_frames(P)
    b.add("strap", B.skin([[p - d * w, p + d * w, p + d * w + n * h, p - d * w + n * h] for p, _, d, n in fr]), "dark", I,
          angle=35)

    o, t, d, n = buckle_frame(P, fr)
    q = P["buckle"]
    lo, hi = h - q["sink"], h + q["rise"]
    loops = []
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        a, c = [o + d * sx * s[0] + t * sy * s[1] for s in (q["inner"], q["outer"])]
        loops.append([a + n * lo, c + n * lo, c + n * hi, a + n * hi])
    b.add("buckle", closed_loops(loops), "brass", I, smooth=False)
    mid = o + n * (h + 0.018)
    b.add("buckle tongue", B.skin(frame_box(mid + t * 0.004, [d, n, t], (0.013, 0.022, 0.092))), "brass", I, smooth=False)
    # loose end of the strap: tucked under the lower bar, lies on the strap and tapers
    tail = [(0.040, 0.050, 0.0), (0.330, 0.028, 0.006)]
    b.add("strap end", B.skin([[o + t * s + d * x * hw + n * (h - 0.012 + lift + y) for x, y in
                                ((-1, 0), (1, 0), (1, 0.034), (-1, 0.034))] for s, hw, lift in tail]), "dark", I, smooth=False)


def buckle_frame(P, fr):
    """Point on the inner face of the strap, strap direction, width direction, normal."""
    seg, f = P["buckleSegment"]
    p0, p1 = fr[seg][0], fr[seg + 1][0]
    o, t = p0.lerp(p1, f), (p1 - p0).normalized()
    n = fr[seg][3].lerp(fr[seg + 1][3], f)
    d = t.cross(n).normalized()
    return o, t, d, d.cross(t).normalized()


def radius_at(profile, t):
    for (t0, r0), (t1, r1) in zip(profile, profile[1:]):
        if t <= t1:
            return r0 + (r1 - r0) * (t - t0) / (t1 - t0)
    return profile[-1][1]


def back_leaf(P):
    """Closed leaf on the back face (+Y) of the tube: it follows the profile, hugs the neighbouring faces and is sunk in."""
    n, (edge, rib, sink) = P["sides"], P["leafRise"]

    def surface(x, t):
        q = radius_at(P["outer"], t)
        return q * math.cos(math.pi / n) - max(0.0, abs(x) - q * math.sin(math.pi / n))

    bm, rows = bmesh.new(), []
    for t, w in P["leaf"]:
        pts = [(0, surface(0, t) - 0.004, t)] if w == 0 else [
            (-w, surface(w, t) + edge, t), (0, surface(0, t) - sink, t), (w, surface(w, t) + edge, t), (0, surface(0, t) + rib, t)]
        rows.append([bm.verts.new(q) for q in pts])
    for a, c in zip(rows, rows[1:]):
        for k in range(4):
            j = (k + 1) % 4
            quad = [a[0]] if len(a) == 1 else [a[k], a[j]]
            bm.faces.new(quad + ([c[0]] if len(c) == 1 else [c[j], c[k]]))
    return bm


def leaflet(P, side):
    """Small flat leaf (octahedron) on the face next to the back face, sunk to half its thickness."""
    q, n = P["leaflet"], P["sides"]
    a = math.radians(90 - side * 360 / n)
    out, along = Vector((math.cos(a), math.sin(a), 0)), Vector((0, 0, 1))
    c = out * radius_at(P["outer"], q["t"]) * math.cos(math.pi / n) + along * q["t"]
    side_dir = along.cross(out) * -side
    tilt = math.radians(q["tilt"])
    u = along * math.cos(tilt) + side_dir * math.sin(tilt)
    v = out.cross(u)
    h = q["half"]
    bm = bmesh.new()
    e = [bm.verts.new(c + d * s * k) for d, k in ((u, h[0]), (v, h[1]), (out, h[2])) for s in (1, -1)]
    for i, j in ((0, 2), (2, 1), (1, 3), (3, 0)):
        bm.faces.new((e[i], e[j], e[4]))
        bm.faces.new((e[j], e[i], e[5]))
    return bm


def tube_lug(P, at, half, end):
    """Block from the strap to a face of the tube, sunk 6 thousandths of a stud into the bark."""
    M = tube_matrix(P)
    angle, t, shift = end
    out = Vector((math.cos(math.radians(angle)), math.sin(math.radians(angle)), 0))
    across = Vector((-out.y, out.x, 0))
    far = M @ (out * (radius_at(P["outer"], t) * math.cos(math.pi / P["sides"]) - 0.006) + across * shift + Vector((0, 0, t)))
    turn = M.to_3x3()
    corners = ((-1, -1), (1, -1), (1, 1), (-1, 1))
    x, z = Vector((1, 0, 0)), Vector((0, 0, 1))
    return B.skin([[Vector(at) + x * i * half[0] + z * k * half[1] for i, k in corners],
                   [far + turn @ (across * i * half[0] + z * k * half[1]) for i, k in corners]])


def elf_body(b):
    P = b.style["body"]
    T, I, n = tube_matrix(P), Matrix.Identity(4), P["sides"]
    outer = len(P["outer"])
    rings = [ring(*q, n) for q in (*P["outer"], P["inner"], P["floor"])]
    b.add("tube", B.skin(rings, lambda i, k: 0 if i < outer else 1), ("bark", "dark"), T)
    b.add("rim", lathe_ring(P["rim"], n), "silver", T, angle=50)
    b.add("base", B.skin([ring(*q, n) for q in P["base"]]), "silver", T, angle=50)
    b.add("band", B.skin([ring(*q, n) for q in P["band"]]), "gold", T, angle=50)
    b.add("leaf", back_leaf(P), "gold", T, angle=60)
    for side in (-1, 1):
        b.add(f"leaflet {side:+d}", leaflet(P, side), "gold", T, smooth=False)
    for key, row in P["lugs"].items():
        b.add(f"lug {key}", tube_lug(P, *row), "dark", I, smooth=False)
    w, h = P["strapWidth"] / 2, P["strapThick"]
    fr = strap_frames(P)
    b.add("strap", B.skin([[p - d * w, p + d * w, p + d * w + m * h, p - d * w + m * h] for p, _, d, m in fr]), "dark", I,
          angle=35)
    o, t, d, m = buckle_frame(P, fr)
    q = P["buckle"]
    lo, hi = h - q["sink"], h + q["rise"]
    loops = []
    for x, y in q["outline"]:
        a, c = [o + (d * x + t * y) * k for k in (q["hole"], 1.0)]
        loops.append([a + m * lo, c + m * lo, c + m * hi, a + m * hi])
    b.add("buckle", closed_loops(loops), "gold", I, smooth=False)
    lines = [s[1] for s in q["outline"]]
    mid = o + m * (h + 0.012) + t * 0.5 * (min(lines) + max(lines))
    b.add("buckle rib", B.skin(frame_box(mid, [d, m, t], (0.012, 0.024, 0.46 * (max(lines) - min(lines))))), "gold", I, smooth=False)
    tail = [(0.100, 0.045, 0.0), (0.400, 0.022, 0.0)]  # loose end below the leaf
    b.add("strap end", B.skin([[o + t * s + d * x * hw + m * (h - 0.010 + lift + y) for x, y in
                                ((-1, 0), (1, 0), (1, 0.026), (-1, 0.026))] for s, hw, lift in tail]), "dark", I, smooth=False)


def arrow_matrix(row, style):
    """Arrow frame (metres, z from the nock down the shaft, as the plain arrow) -> design studs."""
    body = style["body"]
    fr, fa, mr, ma, roll, sink = row
    t0, t1 = body["floor"][0], body["mouth"][0]
    a = Vector((fr * math.cos(math.radians(fa)), fr * math.sin(math.radians(fa)), t0))
    c = Vector((mr * math.cos(math.radians(ma)), mr * math.sin(math.radians(ma)), t1))
    up = (c - a).normalized()
    nock = a - up * sink + up * (style["arrow"]["topLengthM"] / STUD)
    x = Vector((1, 0, 0))
    x = (x - up * x.dot(up)).normalized()
    turn = Matrix((x, (-up).cross(x), -up)).transposed().to_4x4()  # arrow +z points down into the tube
    return tube_matrix(body) @ Matrix.Translation(nock) @ turn @ Matrix.Rotation(math.radians(roll), 4, "Z") @ Matrix.Scale(1 / STUD, 4)


def build_arrow(b, i, row):
    A, M = b.style["arrow"], arrow_matrix(row, b.style)
    shaft = [(A["nockEnd"], A["nockRadius"]), (A["nockCollar"], A["radius"]), (A["topLengthM"], A["radius"])]
    b.add(f"arrow {i} shaft", B.skin([B.polar(z, q, 4) for z, q in shaft]), b.style["shaft"], M, angle=100)
    for k in range(3):
        a = 0.5 * math.pi + 2 * math.pi * k / 3
        u, v = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        b.add(f"arrow {i} vane {k}", B.skin([[u * q + v * s * A["vaneHalf"] + Vector((0, 0, z)) for z, q in A["vane"]]
                                             for s in (-1, 1)]), b.style.get("vane", "vane"), M, smooth=False)


# ---------------------------------------------------------------- dwarf and orc parts
def tube_point(angle, radius, t):
    a = math.radians(angle)
    return Vector((radius * math.cos(a), radius * math.sin(a), t))


def knob(at, out, size, rise, n=6):
    """Domed rivet: a ring sunk into the surface, a smaller ring and a closed top. at = point on the surface."""
    out = out.normalized()
    side = out.orthogonal().normalized()
    up = out.cross(side)
    return B.skin([[at + out * h + (side * math.cos(a) + up * math.sin(a)) * q for a in (2 * math.pi * k / n for k in range(n))]
                   for h, q in ((-0.012, size), (rise * 0.35, size), (rise, size * 0.45))])


def knobs(rows):
    """Several separate rivets in one part: rows of knob arguments."""
    bm = bmesh.new()
    for row in rows:
        one = knob(*row)
        me = bpy.data.meshes.new("tmp")
        one.to_mesh(me)
        one.free()
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    return bm


def horn(rows, n=6):
    """Closed curved spike: rows of (point, radius), rings perpendicular to the path."""
    pts = [Vector(p) for p, _ in rows]
    side, rings = None, []
    for i, (p, (_, q)) in enumerate(zip(pts, rows)):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        side = t.orthogonal().normalized() if side is None else (side - t * side.dot(t)).normalized()
        up = t.cross(side)
        rings.append([p + (side * math.cos(a) + up * math.sin(a)) * q for a in (2 * math.pi * k / n for k in range(n))])
    return B.skin(rings)


def blob(centre, half, n=10, levels=(-0.96, -0.72, -0.28, 0.24, 0.68, 0.95), shape=None):
    """Closed ellipsoid, rings along z; shape(level) -> (width, depth, y shift) changes a ring."""
    c, rings = Vector(centre), []
    for v in levels:
        q = math.sqrt(1 - v * v)
        sx, sy, dy = shape(v) if shape else (1, 1, 0)
        rings.append([c + Vector((half[0] * q * sx * math.cos(a), half[1] * (q * sy * math.sin(a) + dy), half[2] * v))
                      for a in (2 * math.pi * (k + 0.5) / n for k in range(n))])
    return B.skin(rings)


def cut_corners(hx, hz, c):
    """Octagonal outline, counter-clockwise in (x, z)."""
    return [(-hx + c, -hz), (hx - c, -hz), (hx, -hz + c), (hx, hz - c), (hx - c, hz), (-hx + c, hz), (-hx, hz - c), (-hx, -hz + c)]


def slab(outline, centre, rows):
    """Chamfered plate facing +Y: rows of (y, scale of the outline)."""
    c = Vector(centre)
    return B.skin([[c + Vector((x * s, y, z * s)) for x, z in outline] for y, s in rows])


def round_lug(P, at, half, t, n=8):
    """Rounded block from the carrier to the side of the tube that faces the back; it follows the turned tube."""
    M = tube_matrix(P)
    far = M @ tube_point(270, radius_at(P["outer"], t) * math.cos(math.pi / P["sides"]) - 0.012, t)
    x, z, turn = Vector((1, 0, 0)), Vector((0, 0, 1)), M.to_3x3()
    ang = [2 * math.pi * (k + 0.5) / n for k in range(n)]
    ell = lambda e, q: math.copysign(abs(e) ** 0.6, e) * q  # noqa: E731  rounded rectangle
    ring_at = lambda o, u, v, s: [o + u * ell(math.cos(a), half[0] * s) + v * ell(math.sin(a), half[1] * s) for a in ang]  # noqa: E731
    near = Vector(at)
    return B.skin([ring_at(near, x, z, 1.12), ring_at(near.lerp(far, 0.45), x, z, 0.94), ring_at(far, turn @ x, turn @ z, 0.92)])


def strap_skin(P, fr):
    """Closed strap band with a slightly narrower outer face."""
    w, h = P["strapWidth"] / 2, P["strapThick"]
    return B.skin([[p - d * w, p + d * w, p + d * (w - 0.010) + m * h, p - d * (w - 0.010) + m * h] for p, _, d, m in fr])


def strap_point(P, fr, seg, f):
    a, c = fr[seg], fr[seg + 1]
    n = a[3].lerp(c[3], f).normalized()
    return a[0].lerp(c[0], f) + n * P["strapThick"], n


# strokes of the dwarf rune, as RUNE_STROKES in tools/gen/characters/dwarf.py: x, z, length (unit size), tilt in degrees
RUNE = [(0.0, 0.0, 1.0, 0.0), (-0.16, 0.24, 0.46, -32.0), (0.16, 0.24, 0.46, 32.0), (-0.13, -0.3, 0.34, 40.0), (0.13, -0.3, 0.34, -40.0)]


def dwarf_body(b):
    P = b.style["body"]
    T, I, n = tube_matrix(P), Matrix.Identity(4), P["sides"]
    outer = len(P["outer"])
    b.add("tube", B.skin([ring(*q, n) for q in (*P["outer"], P["inner"], P["floor"])], lambda i, k: 0 if i < outer else 1),
          ("iron", "leather"), T)
    b.add("rim", lathe_ring(P["rim"], n), "bronze", T, angle=35)
    b.add("base", B.skin([ring(*q, n) for q in P["base"]]), "bronze", T, angle=35)
    for key, profile in P["bands"].items():
        b.add(f"band {key}", lathe_ring(profile, n), "bronze", T, angle=35)
    q = P["ribs"]
    for i, a in enumerate(q["angles"]):
        out, rows = tube_point(a, 1, 0), []
        along = Vector((-out.y, out.x, 0))
        for t in (q["t"][0], P["outer"][1][0], q["t"][1]):
            at = radius_at(P["outer"], t) * math.cos(math.pi / n)
            rows.append([out * (at - 0.008) - along * q["halfWidth"] + Vector((0, 0, t)), out * (at - 0.008) + along * q["halfWidth"] + Vector((0, 0, t)),
                         out * (at + q["rise"]) + along * q["halfWidth"] * 0.6 + Vector((0, 0, t)),
                         out * (at + q["rise"]) - along * q["halfWidth"] * 0.6 + Vector((0, 0, t))])
        b.add(f"rib {i}", B.skin(rows), "iron", T, smooth=False)
    step = 360 / P["rivetCount"]
    for key, (t, q) in P["bandRivets"].items():
        # the rivets sit on the middle of a face or on an edge: the polygon radius of that angle
        rows = []
        for k in range(P["rivetCount"]):
            a = (k + 0.5) * step
            off = (a - 360 / n * 0.5) % (360 / n) - 180 / n
            at = q * math.cos(math.pi / n) / math.cos(math.radians(off))
            rows.append((tube_point(a, at, t), tube_point(a, 1, 0), 0.030, 0.026))
        b.add(f"rivets {key}", knobs(rows), "iron", T, angle=50)

    q = P["plate"]
    shape = cut_corners(*q["half"], q["corner"])
    b.add("plate", slab(shape, (0, 0, q["t"]), [(q["back"], 1.0), (q["frame"] - 0.018, 1.0), (q["frame"], 0.90)]), "bronze", T, smooth=False)
    b.add("plate stone", slab(shape, (0, 0, q["t"]), [(q["frame"] - 0.010, 0.78), (q["stone"] - 0.006, 0.78), (q["stone"], 0.72)]), "iron", T,
          smooth=False)
    size, w = q["runeSize"], q["runeWidth"] / 2
    for i, (dx, dz, length, tilt) in enumerate(RUNE):
        a = math.radians(tilt)
        u, v = Vector((math.sin(a), 0, math.cos(a))), Vector((math.cos(a), 0, -math.sin(a)))
        c = Vector((dx * size, 0, q["t"] + dz * size))
        deep = q["rune"] - 0.0015 * i  # no two strokes share a plane
        b.add(f"rune {i}", B.skin([[c + v * s * w + u * e * length * size / 2 + Vector((0, y, 0)) for s, e in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                                   for y in (q["stone"] - 0.008, deep)]), "bronze", T, smooth=False)

    q = P["carrier"]
    hx, hy, hz = q["half"]
    b.add("carrier", slab(cut_corners(hx, hz, q["corner"]), q["centre"], [(-hy, 1.0), (hy - 0.012, 1.0), (hy, 0.955)]), "iron", I, smooth=False)
    c = Vector(q["centre"]) + Vector((0, hy, 0))
    b.add("carrier rivets", knobs([(c + Vector((x, 0, z)), Vector((0, 1, 0)), 0.036, 0.030) for x, z in P["carrierRivets"]]), "bronze", I, angle=50)
    for key, row in P["lugs"].items():
        b.add(f"lug {key}", round_lug(P, *row), "bronze", I, angle=50)

    h, fr = P["strapThick"], strap_frames(P)
    b.add("strap", strap_skin(P, fr), "leather", I, angle=30)
    b.add("strap rivets", knobs([(*strap_point(P, fr, *q), 0.034, 0.022) for q in P["strapRivets"]]), "bronze", I, angle=50)
    o, t, d, m = buckle_frame(P, fr)
    q = P["buckle"]
    lo, hi, loops = h - q["sink"], h + q["rise"], []
    for (x0, y0), (x1, y1) in zip(cut_corners(*q["inner"], 0.022), cut_corners(*q["outer"], 0.036)):
        a, c = o + d * x0 + t * y0, o + d * x1 + t * y1
        e = a.lerp(c, 0.75)
        loops.append([a + m * lo, c + m * lo, c + m * (hi - 0.010), e + m * hi, a + m * hi])
    b.add("buckle", closed_loops(loops), "bronze", I, smooth=False)
    b.add("buckle tongue", B.skin(frame_box(o + m * (h + 0.012) + t * 0.004, [d, m, t], (0.016, 0.018, 0.088))), "iron", I, smooth=False)
    tail = [(-0.080, 0.080, 0.0), (-0.165, 0.076, 0.002), (-0.210, 0.030, 0.002)]  # ends before the beard
    b.add("strap end", B.skin([[o + t * s + d * x * hw + m * (h - 0.008 + lift + y) for x, y in ((-1, 0), (1, 0), (1, 0.018), (-1, 0.018))]
                               for s, hw, lift in tail]), "leather", I, smooth=False)


def fur_ruff(q):
    """Closed tufted ring round the tube, as fur_ring in tools/gen/characters/orc.py: every second step bulges and droops."""
    loops = []
    for i in range(q["major"]):
        tuft = i % 2 == 0
        vary = 1 + 0.35 * noise.noise(Vector((i * 1.7, 3.1, 0.4)))
        loop = []
        for k in range(6):
            e = 2 * math.pi * k / 6
            c, s = math.cos(e), math.sin(e)
            out = q["minor"] * c * (1 + q["jag"] * vary if tuft and c > 0.2 else 1)
            z = q["minor"] * s - (q["droop"] * vary * q["minor"] if tuft and s < 0.3 and c > -0.2 else 0)
            loop.append(tube_point(360 * i / q["major"], q["radius"] + out, q["t"] + z))
        loops.append(loop)
    return closed_loops(loops)


def orc_body(b):
    P = b.style["body"]
    T, I, n = tube_matrix(P), Matrix.Identity(4), P["sides"]
    outer = len(P["outer"])
    b.add("tube", B.skin([ring(*q, n) for q in (*P["outer"], P["inner"], P["floor"])], lambda i, k: 0 if i < outer else 1),
          ("hide", "dark"), T, angle=60)
    b.add("rim", lathe_ring(P["rim"], n), "bone", T, angle=60)
    b.add("ruff", fur_ruff(P["ruff"]), "fur", T, angle=80)
    for key, profile in P["hoops"].items():
        b.add(f"hoop {key}", lathe_ring(profile, n), "rust", T, angle=40)
        t, q = P["hoopRivets"][key]
        step = 360 / P["rivetCount"]
        b.add(f"rivets {key}", knobs([(tube_point((k + 0.3) * step, q * math.cos(math.pi / n), t), tube_point((k + 0.3) * step, 1, 0), 0.032, 0.038)
                                      for k in range(P["rivetCount"])]), "rust", T, angle=50)
    q = P["rib"]
    m = len(q["radius"])
    for i, (a, share) in enumerate(P["ribs"]):
        rows = []
        for k, w in enumerate(q["radius"]):
            f = k / (m - 1)
            t = q["t"][0] + (q["t"][1] - q["t"][0]) * share * f
            bow = 10 * math.sin(math.pi * f) * (1 if a < 90 else -1)  # the ribs bend toward the middle of the back
            rows.append((tube_point(a + bow, radius_at(P["outer"], t) + q["lift"] + 0.030 * f * f, t), w))
        b.add(f"rib {i}", horn(rows, q["sides"]), "bone", T, angle=70)
    b.add("claw", horn(P["claw"], 7), "bone", T, angle=70)
    # small horned skull, grown round: cranium, snout, eyes (ember paint), horns, teeth
    q = P["skull"]
    at, half = Vector(q["at"]), Vector(q["half"])
    b.add("skull", blob(at, half, 10, shape=lambda v: (1.0 + 0.10 * v, 1.0, 0.0)), "bone", T, angle=80)
    b.add("skull snout", blob(at + Vector((0, 0.045, -0.105)), (0.078, 0.080, 0.088), 8, (-0.94, -0.45, 0.2, 0.75, 0.97)), "bone", T, angle=80)
    for s in (-1, 1):
        eye = at + Vector((0.052 * s, 0.093, -0.012))
        b.add(f"skull eye {s:+d}", knob(eye, Vector((0.35 * s, 1, -0.1)), 0.030, 0.014, 6), "bone", T, angle=60)
        b.add(f"skull horn {s:+d}", horn([(at + Vector(v), w) for v, w in (
            ((0.095 * s, 0.010, 0.065), 0.034), ((0.165 * s, 0.022, 0.095), 0.028), ((0.215 * s, 0.030, 0.155), 0.018), ((0.222 * s, 0.034, 0.235), 0.004))], 6),
              "bone", T, angle=70)
        b.add(f"skull fang {s:+d}", horn([(at + Vector(v), w) for v, w in (
            ((0.036 * s, 0.078, -0.150), 0.018), ((0.042 * s, 0.096, -0.196), 0.013), ((0.040 * s, 0.104, -0.236), 0.003))], 5), "bone", T, angle=70)
    q = P["stitches"]
    out = tube_point(q["angle"], 1, 0)
    along, z = Vector((-out.y, out.x, 0)), Vector((0, 0, 1))
    for i, t in enumerate(q["t"]):
        tilt = math.radians(24 if i % 2 else -16)
        u = along * math.cos(tilt) + z * math.sin(tilt)
        c = out * (radius_at(P["outer"], t) * 0.99 - 0.001) + z * t
        b.add(f"stitch {i}", B.skin(frame_box(c, [z * math.cos(tilt) - along * math.sin(tilt), out, u], (q["half"][2], q["half"][1] + 0.006, q["half"][0]))),
              "dark", T, smooth=False)

    q = P["carrier"]
    c, (hx, hy, hz) = Vector(q["centre"]), q["half"]
    pad = []
    for k in range(16):  # rounded, slightly uneven hide pad
        a = 2 * math.pi * k / 16
        w = 1 + 0.07 * noise.noise(Vector((math.cos(a) * 2, math.sin(a) * 2, P["seed"])))
        pad.append((math.copysign(abs(math.cos(a)) ** 0.65, math.cos(a)) * hx * w, math.copysign(abs(math.sin(a)) ** 0.65, math.sin(a)) * hz * w))
    b.add("carrier", slab(pad, c, [(-hy, 0.97), (0.0, 1.0), (hy * 0.65, 0.97), (hy, 0.86)]), "hide", I, angle=50)
    for key, row in P["lugs"].items():
        b.add(f"lug {key}", round_lug(P, *row, n=10), "dark", I, angle=60)

    h, fr = P["strapThick"], strap_frames(P)
    b.add("strap", strap_skin(P, fr), "dark", I, angle=30)
    o, t, d, m = buckle_frame(P, fr)
    b.add("toggle", horn([(o + m * (h + 0.018) + d * s, w) for s, w in P["toggle"]], 8), "bone", I, angle=60)
    for i, s in enumerate((-0.032, 0.032)):  # two turns of cord that hold the toggle
        w = P["strapWidth"] / 2 + 0.010
        loops = [[o + t * (s + e) + d * x + m * y for x, y in sec] for e, sec in (
            (-0.014, [(-w, -0.006), (w, -0.006), (w, h + 0.012), (0.04, h + 0.050), (-0.04, h + 0.050), (-w, h + 0.012)]),
            (0.014, [(-w, -0.006), (w, -0.006), (w, h + 0.012), (0.04, h + 0.050), (-0.04, h + 0.050), (-w, h + 0.012)]))]
        b.add(f"cord {i}", B.skin(loops), "hide", I, smooth=False)
    tail = [(0.050, 0.050, 0.0), (0.200, 0.040, 0.004), (0.300, 0.012, 0.006)]
    b.add("strap end", B.skin([[o + t * s + d * x * hw + m * (h - 0.008 + lift + y) for x, y in ((-1, 0), (1, 0), (1, 0.026), (-1, 0.026))]
                               for s, hw, lift in tail]), "hide", I, smooth=False)


# ---------------------------------------------------------------- colour
def human_colour(name, kind, p, mid):
    """Linear factor (r, g, b) on the material colour; p = corner, mid = face centre, both in the part's own frame."""
    seed = BODY["seed"]
    f = Vector((1, 1, 1))
    if name.startswith("arrow"):
        g = 0.95 + 0.25 * noise.noise(Vector((p.x * 90, p.y * 90, p.z * 60 + seed)))
        if kind == "wood":
            f *= 0.38 if mid.z < ARROW["nockCollar"] else (0.45 if p.z > 0.2 else 1.05)  # dark nock, shaded in the tube
        else:
            if name.endswith("vane 0"):
                f = Vector(PLAIN["cockTint"])
            f *= 1.08 if math.hypot(p.x, p.y) > 0.0084 else 0.72
        return f * g
    g = 1.0 + 0.30 * noise.noise(Vector((p.x * 5 + seed, p.y * 5, p.z * 4)))
    if name == "tube":
        if kind == "leather":
            g *= 0.72 if p.z < -0.5 else 1.0
        else:  # liner: darker with depth, so the opening reads as a hole
            g = 0.10 if p.z < BODY["floor"][0] + 0.01 else 0.42
    elif kind == "wood":  # cord
        f, g = Vector((0.80, 0.78, 0.74)), g * 0.95
    elif kind == "brass":
        g = 0.95 + 0.25 * noise.noise(Vector((p.x * 14, p.y * 14, p.z * 9 + seed)))
        if name == "rim":
            g *= 1.1 if p.z > 0.74 else 0.75
    elif name == "strap end":
        g *= 1.55
    elif name.startswith("lug") or name == "upper band":
        g *= 0.85
    return f * g


def elf_colour(name, kind, p, mid):
    seed = ELF_BODY["seed"]
    f = Vector((1, 1, 1))
    if name.startswith("arrow"):
        g = 0.96 + 0.18 * noise.noise(Vector((p.x * 90, p.y * 90, p.z * 60 + seed)))
        if kind == "silver":
            f *= 0.42 if mid.z < ELF_ARROW["nockCollar"] else (0.40 if p.z > 0.2 else 0.92)
        else:
            if name.endswith("vane 0"):
                f = Vector(ELF_ARROW["cockTint"])
            f *= 1.05 if math.hypot(p.x, p.y) > 0.0084 else 0.78
        return f * g
    g = 1.0 + 0.24 * noise.noise(Vector((p.x * 5 + seed, p.y * 5, p.z * 3)))
    if name == "tube":
        if kind == "bark":  # long streaks: the noise turns quickly round the tube and slowly along it
            g = 1.05 + 0.55 * noise.noise(Vector((p.x * 11, p.y * 11, p.z * 1.6 + seed)))
            g *= 0.80 if p.z < -0.6 else 1.0
        else:
            g = 0.10 if p.z < ELF_BODY["floor"][0] + 0.01 else 0.55
    elif kind in ("silver", "gold"):
        g = 0.96 + 0.16 * noise.noise(Vector((p.x * 14, p.y * 14, p.z * 9 + seed)))
        if name == "rim":
            g *= 1.0 if p.z > 0.74 else 0.72
        elif name == "base":
            g *= 0.72 if p.z < -0.75 else 0.95
        elif name == "leaf":
            g *= 1.12 if abs(p.x) < 0.004 else 0.74  # light midrib, shaded edge
    elif name == "strap end":
        g *= 1.5
    elif name.startswith("lug"):
        g *= 0.85
    return f * g


def as_paint(target, material):
    """Factor that turns the colour of a material into another palette colour (vertex paint, no extra material)."""
    return Vector([t / m for t, m in zip(C.rgb(target), C.rgb(material[1]))])


def dwarf_colour(name, kind, p, mid):
    M, seed = DWARF_MATERIALS, DWARF_BODY["seed"]
    f = Vector((1, 1, 1))
    if name.startswith("arrow"):
        g = 0.96 + 0.20 * noise.noise(Vector((p.x * 90, p.y * 90, p.z * 60 + seed)))
        if kind == "wood":
            return as_paint(IRON_EDGE, M["wood"]) * g if mid.z < DWARF_ARROW["nockCollar"] else f * g * (0.40 if p.z > 0.2 else 1.0)
        if name.endswith("vane 0"):
            f = Vector(DWARF_ARROW["cockTint"])
        return f * g * (1.02 if math.hypot(p.x, p.y) > 0.0084 else 0.72)
    if name.startswith("rune"):
        return as_paint(AMBER, M["bronze"])
    g = 0.98 + 0.22 * noise.noise(Vector((p.x * 9 + seed, p.y * 9, p.z * 6)))
    if name == "tube":
        if kind == "leather":
            return f * (0.12 if p.z < DWARF_BODY["floor"][0] + 0.01 else 0.75)
        g = 0.88 + 0.40 * noise.noise(Vector((p.x * 7 + seed, p.y * 7, p.z * 5)))  # uneven forged iron, darker at the foot
        return f * g * (0.72 if p.z < -0.5 else 1.0)
    if name.startswith("rib "):
        return as_paint(IRON_EDGE, M["iron"]) * g * 0.72
    if name.startswith("rivets") or name == "buckle tongue":
        return as_paint(IRON_EDGE, M["iron"]) * g * 1.10
    if name == "plate stone":
        return as_paint(STONE_GREY, M["iron"]) * g * 0.72
    if name == "carrier":
        return f * g * 1.10
    if kind == "bronze":
        if name == "rim":
            g *= 1.10 if p.z > 0.72 else 0.82
        elif name in ("base", "band upper", "band lower") or name.startswith("lug"):
            g *= 0.80
        elif name == "plate":
            g *= 1.05 if p.y > DWARF_BODY["plate"]["frame"] - 0.002 else 0.62
    elif name == "strap end":
        g *= 1.45
    return f * g


def orc_colour(name, kind, p, mid):
    M, seed = ORC_MATERIALS, ORC_BODY["seed"]
    f = Vector((1, 1, 1))
    if name.startswith("arrow"):
        g = 0.94 + 0.30 * noise.noise(Vector((p.x * 90, p.y * 90, p.z * 60 + seed)))
        if kind == "hide":
            return f * g * (0.45 if mid.z < ORC_ARROW["nockCollar"] else (0.45 if p.z > 0.2 else 1.30))
        f = Vector(ORC_ARROW["cockTint"]) if name.endswith("vane 0") else f * 0.80
        return f * g * (1.05 if math.hypot(p.x, p.y) > 0.0084 else 0.62)
    if name.startswith("skull eye"):
        return as_paint(EMBER, M["bone"])
    g = 0.96 + 0.40 * noise.noise(Vector((p.x * 7 + seed, p.y * 7, p.z * 5)))
    if name == "tube":
        if kind == "dark":
            return f * (0.12 if p.z < ORC_BODY["floor"][0] + 0.01 else 0.85)
        return f * g * (0.62 if p.z < -0.6 else 0.95)
    if kind == "rust":  # iron and rust in patches, only as paint
        w = min(1.0, max(0.0, 0.5 + 1.7 * noise.noise(Vector((p.x * 6, p.y * 6 + seed, p.z * 9)))))
        if name.startswith("rivets"):
            w = 0.0
        return f.lerp(as_paint(ORC_IRON, M["rust"]), 1 - w) * (0.95 + 0.2 * noise.noise(p * 15))
    if kind == "bone":
        g = 0.92 + 0.24 * noise.noise(Vector((p.x * 8 + seed, p.y * 8, p.z * 5)))
        if name.startswith("rib "):
            f = Vector((1, 0.94, 0.84)) * (0.72 if p.z < -0.45 else 1.0)
        elif name == "rim":
            f = Vector((1, 0.93, 0.80)) * (0.92 if p.z > 0.69 else 0.66)
        elif name == "claw":
            f *= 0.45 if p.z > -0.76 else 0.9
        elif name in ("skull", "skull snout"):
            f *= 0.88 if p.y > 0.36 else 0.62
        return f * g
    if kind == "fur":
        q = math.hypot(p.x, p.y)
        return f * (0.52 if q < 0.31 else (0.78 if q < 0.36 else 1.02)) * (0.90 + 0.45 * noise.noise(Vector((p.x * 12, p.y * 12, seed))))
    if name.startswith("stitch"):
        return as_paint(ORC_CORD, M["dark"]) * g
    if name == "strap end" or name.startswith("cord"):
        return f * g * 1.35
    if name == "carrier":
        return f * g * 0.78
    return f * g


def paint(me, spans, style):
    ca = me.color_attributes.new(B.COLOR_ATTR, "BYTE_COLOR", "CORNER")
    keys = {v[0]: k for k, v in style["materials"].items()}
    kinds = [keys[m.name] for m in me.materials]
    base = [Vector(C.rgb(style["materials"][k][1])) for k in kinds]
    data = []
    for name, faces, back in spans:
        for i in faces:
            p = me.polygons[i]
            for vi in p.vertices:
                f = style["colour"](name, kinds[p.material_index], back @ me.vertices[vi].co, back @ p.center)
                data += [min(1.0, max(0.0, a * c)) for a, c in zip(base[p.material_index], f)] + [1.0]
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0


# ---------------------------------------------------------------- geometry checks (on the separate parts)
def accessory_name(aid):
    """Object, mesh and FBX model name: the accessory name, as in the existing kits (Quiver.fbx holds 'Quiver')."""
    return f"Quiver_{PEOPLE[SETS[aid]['people']]['label']}_{SETS[aid]['fill'].capitalize()}"


def solids_of(b):
    """{part: (vertices in design studs, faces)}"""
    return {n: ([to_design(v.co) for v in o.data.vertices], [tuple(p.vertices) for p in o.data.polygons]) for n, o, _ in b.parts}


def inside(tree, p):
    """Majority of three ray parities: a single ray that meets an edge can be counted wrongly."""
    votes = 0
    for d in ((0.5377, 0.2113, 0.8162), (-0.3319, 0.8437, 0.4219), (0.2741, -0.4653, -0.8416)):
        d, q, hits = Vector(d).normalized(), p.copy(), 0
        while True:
            co = tree.ray_cast(q, d)[0]
            if co is None:
                break
            hits += 1
            q = co + d * 1e-6
        votes += hits % 2
    return votes >= 2


def touching(a, c):
    """Surfaces cut each other, or one closed solid lies inside the other."""
    ta, tc = BVHTree.FromPolygons(*a), BVHTree.FromPolygons(*c)
    return bool(ta.overlap(tc)) or any(inside(tc, p) for p in a[0]) or any(inside(ta, p) for p in c[0])


def check_connected(S, style):
    """Every solid of the body hangs on the tube; the strap is held at both ends."""
    err, P = [], style["body"]
    need = [*style.get("contacts", (("strap", "lug upper"), ("strap", "lug lower"), ("lug upper", "tube"), ("lug lower", "tube"),
                                    ("buckle", "strap"), ("strap end", "strap"))), *style["moreContacts"]]
    err += [f"{a} does not touch {c}" for a, c in need if not touching(S[a], S[c])]
    body = [n for n in S if not n.startswith("arrow")]
    seen, todo = {"tube"}, ["tube"]
    while todo:
        cur = todo.pop()
        for n in body:
            if n not in seen and touching(S[cur], S[n]):
                seen.add(n)
                todo.append(n)
    err += [f"{n} is not connected to the tube" for n in body if n not in seen]
    back = tube_matrix(P).inverted()
    t0, t1 = P["floor"][0], P["mouth"][0]
    limit = P["floor"][1] * math.cos(math.pi / P["sides"])
    for n in body:
        if n != "tube" and any(t0 < q.z < t1 and math.hypot(q.x, q.y) < limit for q in (back @ p for p in S[n][0])):
            err.append(f"{n} reaches into the interior of the tube")
    return err, {"pass": not err, "bodySolids": len(body), "requiredContacts": [f"{a} / {c}" for a, c in need]}


def check_wall(S, style):
    """Thickness of the tube wall between floor and mouth, measured on the mesh: the bark must stay outside the liner."""
    P = style["body"]
    n, back = P["sides"], tube_matrix(P).inverted()
    rows = [(q.z, math.hypot(q.x, q.y)) for q in (back @ p for p in S["tube"][0])]
    loops = [rows[k * n] for k in range(len(rows) // n)]
    outer, inner = loops[:-2], loops[:-3:-1]
    ts = sorted({t for t, _ in loops if inner[0][0] - 1e-6 <= t <= inner[-1][0] + 1e-6})
    wall = min((radius_at(outer, t) - radius_at(inner, t)) * math.cos(math.pi / n) for t in ts)
    err = [] if wall >= P["minWall"] else [f"tube wall is only {wall:.4f} studs thick"]
    return err, {"pass": not err, "minThickness": both_mm(wall), "required": both_mm(P["minWall"])}


def check_arrows(S, want, style):
    """Count, contact and wall distance of the arrow tops, measured on the mesh."""
    P = style["body"]
    err, back = [], tube_matrix(P).inverted()
    shafts = [n for n in S if n.startswith("arrow") and n.endswith("shaft")]
    if len(shafts) != want:
        err.append(f"{len(shafts)} arrows, expected {want}")
    t0, t1 = P["floor"][0], max(t for _, t in P["rim"])
    c = math.cos(math.pi / P["sides"])
    wall = min(P["rim"][0][0], P["inner"][1]) * c
    worst, leans, rise = 1e9, [], []
    for n in shafts:
        own = n.removesuffix(" shaft")
        for k in range(3):
            v = f"{own} vane {k}"
            if v not in S or not touching(S[v], S[n]):
                err.append(f"{v} is missing or not on its shaft")
        q = [back @ p for p in S[n][0]]
        low, top = min(q, key=lambda p: p.z), max(q, key=lambda p: p.z)
        if low.z >= t0 or math.hypot(low.x, low.y) > P["floor"][1] * c or not touching(S[n], S["tube"]):
            err.append(f"{own} does not stand in the floor of the tube (lowest point {low.z - t0:+.3f} studs)")
        if top.z < t1 + 0.3:
            err.append(f"{own} does not stick out of the opening")
        rise.append(top.z - t1)
        ends = [sum((p for p in q if (p.z > 0.5 * (low.z + top.z)) == up), Vector()) for up in (False, True)]
        cnt = [sum(1 for p in q if (p.z > 0.5 * (low.z + top.z)) == up) for up in (False, True)]
        d = ends[1] / cnt[1] - ends[0] / cnt[0]
        leans.append(math.degrees(math.atan2(math.hypot(d.x, d.y), d.z)))
        for f in S[n][1]:
            for i, j in zip(f, f[1:] + f[:1]):
                a, e = sorted((q[i], q[j]), key=lambda p: p.z)
                if a.z > t1 or e.z < t0:
                    continue
                for t in (max(a.z, t0), min(e.z, t1)):
                    p = a.lerp(e, (t - a.z) / (e.z - a.z)) if e.z - a.z > 1e-9 else a
                    # the wall narrows from the opening to the floor
                    lim = min(wall, c * (P["floor"][1] + (P["inner"][1] - P["floor"][1])
                                         * min(1.0, (t - t0) / (P["inner"][0] - t0))))
                    worst = min(worst, lim - math.hypot(p.x, p.y))
    if shafts and worst < style["arrow"]["wallMarginStuds"]:
        err.append(f"an arrow is only {worst:.4f} studs from the wall")
    names = [n for n in S if n.startswith("arrow")]
    trees = {n: BVHTree.FromPolygons(*S[n]) for n in names}
    cross = [(a, e) for i, a in enumerate(names) for e in names[i + 1:]
             if a.split()[1] != e.split()[1] and trees[a].overlap(trees[e])]
    if any(a.endswith("shaft") and e.endswith("shaft") for a, e in cross):
        err.append("two arrow shafts cut each other")
    vane_rim = sum(1 for n in names if "vane" in n and (trees[n].overlap(BVHTree.FromPolygons(*S["rim"]))
                                                        or trees[n].overlap(BVHTree.FromPolygons(*S["tube"]))))
    if vane_rim:
        err.append(f"{vane_rim} vanes cut the rim or the tube")
    out = {"pass": not err, "count": len(shafts)}
    if shafts:
        out.update(minWallGapStuds=r(worst), leanDegMinMax=[r(min(leans), 1), r(max(leans), 1)],
                   aboveRimStudsMinMax=[r(min(rise), 3), r(max(rise), 3)], vaneContactsBetweenArrows=len(cross))
    return err, out


def box_solid(centre, size, grow=0.0):
    c, h = Vector(centre), [s / 2 + grow for s in size]
    vs = [c + Vector((sx * h[0], sy * h[1], sz * h[2])) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    return vs, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]


def box_distance(p, centre, size):
    return math.sqrt(sum(max(0.0, abs(p[i] - centre[i]) - size[i] / 2) ** 2 for i in range(3)))


def dense(solid, step=0.02):
    """Points on every face at most step apart (studs)."""
    vs, faces = solid
    out = []
    for f in faces:
        for k in range(1, len(f) - 1):
            a, b, c = vs[f[0]], vs[f[k]], vs[f[k + 1]]
            n = max(1, math.ceil(max((b - a).length, (c - a).length, (c - b).length) / step))
            out += [a + (b - a) * (i / n) + (c - a) * (j / n) for i in range(n + 1) for j in range(n + 1 - i)]
    return out


def check_torso(S, style):
    """No part cuts or enters the UpperTorso box grown by the cloth margin (exact face test); distances are sampled."""
    err, near = [], {}
    rig = style.get("frame", APPROX)[0]
    centre, size = rig[BODY_PART]
    grown = box_solid(centre, size, CLOTH_M / STUD)
    for n, s in S.items():
        if touching(s, grown):
            err.append(f"{n} cuts the {BODY_PART} box plus {CLOTH_M * 1000:.0f} mm cloth")
        pts = dense(s)
        near[n] = min(box_distance(p, centre, size) for p in pts)
        for other in ("LowerTorso", "Head"):
            q = rig[other]
            if touching(s, box_solid(*q)):
                err.append(f"{n} cuts the {other} box")
    if len(near) != len(S) or not near:
        err.append("not every part was measured")
    # sides of the strap loop: the loop really goes round the torso
    c, h = Vector(centre), [q / 2 for q in size]
    pts = dense(S["strap"])
    sides = {"midChest": [(-p.y - h[1]) for p in pts if p.y < -h[1] and abs(p.x) < 0.3],
             "front": [(-p.y - h[1]) for p in pts if p.y < -h[1] and abs(p.x) < h[0] and abs(p.z - c.z) < h[2]],
             "back": [(p.y - h[1]) for p in pts if p.y > h[1] and abs(p.x) < h[0] and abs(p.z - c.z) < h[2]],
             "overRightShoulder": [(p.z - c.z - h[2]) for p in pts if p.z > c.z + h[2] and p.x < 0 and abs(p.y) < h[1]],
             "leftSide": [(p.x - h[0]) for p in pts if p.x > h[0] and abs(p.y) < h[1]]}
    if style.get("strapPath") == "girth":  # round the chest under both arms, nothing over the shoulder
        sides.pop("overRightShoulder")
        sides["rightSide"] = [(-p.x - h[0]) for p in pts if p.x < -h[0] and abs(p.y) < h[1]]
    err += [f"the strap does not pass the torso at {k}" for k, q in sides.items() if not q]
    sides = {k: min(q, default=0.0) for k, q in sides.items()}
    body = {n: q for n, q in near.items() if not n.startswith("arrow")}
    out = {
        "pass": not err, "box": {"part": BODY_PART, "centreStuds": vec(centre), "sizeStuds": vec(size),
                                 "source": style.get("torsoSource", "chars_common.R15_PARTS (approximate block R15, not measured in Studio)")},
        "clothMarginM": CLOTH_M, "clothMarginStuds": r(CLOTH_M / STUD), "minDistance": both_mm(min(near.values())),
        "nearestPart": min(near, key=near.get), "strapGap": {k: both_mm(v) for k, v in sides.items()},
        "quiverGap": both_mm(min(q for n, q in body.items() if n in style["tubeParts"])),
        "alsoFree": ["LowerTorso box", "Head box (without hair or hat)"],
        "note": style["torsoNote"]}
    return err, out


def both_mm(studs):
    return {"studs": r(studs), "mm": r(studs * STUD * 1000, 1)}


def jerkin_check(S, style):
    """Against the bevelled body box of the existing human jerkin (size from human.py jerkin_leather); report only
    the distance, abort on a cut. Its skirt, crossed chest straps and ring are not part of this proxy: they are cut."""
    o = cc.box("QA jerkin", (2.06, 1.16, 1.58), (0, 0, 3.2), None, bevel=0.12, segments=2)
    cc._apply_modifiers(o)
    proxy = ([v.co / STUD for v in o.data.vertices], [tuple(p.vertices) for p in o.data.polygons])
    cc._PARTS.remove(o)
    me = o.data
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(me)
    bpy.data.collections.remove(bpy.data.collections["_build_scratch"])
    tree = BVHTree.FromPolygons(*proxy)
    err = [f"{n} cuts the jerkin" for n, s in S.items() if touching(s, proxy)]
    near = min((tree.find_nearest(p)[3], n) for n in ("strap", "lug upper", "lug lower", "rim", "tube", "base cap")
               for p in dense(S[n]))
    return err, {"pass": not err, "minDistance": both_mm(near[0]), "nearestPart": near[1],
                 "notCovered": "KNOWN CUTS, not fixed: this check covers only the body box of Jerkin_Leather. The quiver strap "
                               "also cuts its skirt (20 face pairs), one of the crossed chest straps and the brass ring; the "
                               "buckle and the loose strap end cut the ring too. Measured once on the exported old FBX, not "
                               "checked by the build"}


# ---------------------------------------------------------------- the worn kits (elf, dwarf, orc)
_OUTFIT = {}  # people -> pieces, raw meshes, control


def triangles(faces):
    return [(f[0], f[k], f[k + 1]) for f in faces for k in range(1, len(f) - 1)]


class Solid:
    """Triangles in design studs with everything the exact distance needs."""

    def __init__(self, vs, tris):
        used = {i: k for k, i in enumerate(sorted({i for f in tris for i in f}))}
        self.vs = [Vector(vs[i]) for i in used]
        self.tris = [tuple(used[i] for i in f) for f in tris]
        self.tree = BVHTree.FromPolygons(self.vs, self.tris)
        e = np.array(sorted({tuple(sorted(q)) for f in self.tris for q in zip(f, f[1:] + f[:1])}))
        c = np.array(self.vs)
        self.a, self.d = c[e[:, 0]], c[e[:, 1]] - c[e[:, 0]]
        self.lo, self.hi = c.min(axis=0), c.max(axis=0)


def solid_distance(p, q):
    """Exact distance of two triangle meshes that do not cut each other: corner to face both ways, then edge to edge."""
    best = min(min(q.tree.find_nearest(v)[3] for v in p.vs), min(p.tree.find_nearest(v)[3] for v in q.vs))
    w = p.a[:, None, :] - q.a[None, :, :]
    a, e = (p.d ** 2).sum(1)[:, None], (q.d ** 2).sum(1)[None, :]
    b, c, f = p.d @ q.d.T, (w * p.d[:, None, :]).sum(2), (w * q.d[None, :, :]).sum(2)
    den = a * e - b * b
    ok = den > 1e-12
    den = np.where(ok, den, 1.0)
    s, t = (b * f - c * e) / den, (a * f - b * c) / den
    ok &= (s > 0) & (s < 1) & (t > 0) & (t < 1)
    if ok.any():
        gap = w + s[:, :, None] * p.d[:, None, :] - t[:, :, None] * q.d[None, :, :]
        best = min(best, float(np.sqrt((gap ** 2).sum(2)[ok].min())))
    return best


def box_gap(p, q):
    """Lower bound of the distance: the gap of the two bounding boxes."""
    return float(np.linalg.norm(np.maximum(0.0, np.maximum(p.lo - q.hi, q.lo - p.hi))))


def nearest(pairs):
    """(distance, name) of the closest pair of (name, solid, solid); pairs whose boxes are farther away are skipped."""
    best = (1e9, "")
    for low, n, p, q in sorted(((box_gap(p, q), n, p, q) for n, p, q in pairs), key=lambda k: k[:2]):
        if low >= best[0]:
            break
        best = min(best, (solid_distance(p, q), n))
    return best


def cuts(p, q):
    """Number of face pairs that cut; -1 if one of the two only lies inside the other."""
    n = len(p.tree.overlap(q.tree))
    return n or (-1 if inside(q.tree, p.vs[0]) or inside(p.tree, q.vs[0]) else 0)


def island_name(kit, mats, lo, hi):
    """Which piece of an elf.py accessory a closed island is (materials and position, not vertex order)."""
    if kit == "Elf_Cloak":
        if mats == {"Elf_LeafGold"}:
            return "cloak emblem" if hi.z < 3 else "cloak pins"
        return "cloak collar" if mats == {"Elf_GreenDark"} else "cloak panel"
    if kit == "Elf_Hair_Long":
        if lo.z < 3.2:
            return "hair tips"
        return "hair sheet" if lo.z < 3.5 else "hair cap, curtains and locks"
    if kit == "Elf_Tunic":
        return "tunic shell" if "Elf_GreenDark" in mats else "tunic flaps and trims"
    return {"Elf_Mantle": "mantle", "Elf_Pauldron_R": "right pauldron", "Elf_Belt": "belt", "Elf_Bracer_L": "left bracer"}[kit]


def dwarf_island(kit, mats, lo, hi):
    if kit == "Dwarf_Chestplate":
        if lo.y > 0.5:
            return "back ridge"
        if mats == {"Dwarf_Iron"}:
            return "cuirass shell"
        return "mail skirt" if hi.z < 2.45 else "cuirass bands" if hi.x - lo.x > 2 else "cuirass plates and emblem"
    if kit == "Dwarf_Helmet":
        return "hair under the helmet" if mats == {"Dwarf_Beard"} else "helmet"
    return {"Dwarf_Goggles": "goggles", "Dwarf_Beard": "beard", "Dwarf_BeardBraid_L": "beard braids", "Dwarf_BeardBraid_R": "beard braids",
            "Dwarf_Pauldron_L": "left pauldron", "Dwarf_Pauldron_R": "right pauldron", "Dwarf_Apron": "apron", "Dwarf_Belt": "belt",
            "Dwarf_Bracer_L": "left bracer", "Dwarf_Bracer_R": "right bracer"}[kit]


def orc_island(kit, mats, lo, hi):
    if kit == "Orc_WarHarness":
        if mats == {"Orc_Hide"}:
            return "harness vest and rags"
        if mats == {"Orc_Leather"}:
            return "harness straps"
        return "harness rivets" if lo.z > 3.8 else "harness boss and skull"
    if kit == "Orc_FurCollar":
        return "tooth necklace" if mats == {"Orc_Bone"} else "fur collar"
    return {"Orc_Topknot": "topknot", "Orc_Braid": "braid", "Orc_Tusks": "tusks", "Orc_BrowRidge": "brow ridge",
            "Orc_FurPauldron_L": "left fur pauldron", "Orc_FurPauldron_R": "right fur pauldron", "Orc_IronPauldron": "iron pauldron",
            "Orc_WarKilt": "war kilt", "Orc_Belt": "belt", "Orc_Bracer_L": "left bracer", "Orc_Bracer_R": "right bracer"}[kit]


# One worn kit per people: file, accessories with their attachment, piece names with the expected number of closed islands,
# frame the pieces are placed in, and the strap contacts that are known. Any other cut aborts the build. Boots are left out.
OUTFITS = {
    "elf": {
        "source": ELF_OUTFIT, "prefix": "Elf_", "island": island_name, "frame": APPROX,
        "pieces": {"cloak panel": 1, "cloak collar": 1, "cloak pins": 2, "cloak emblem": 3, "hair sheet": 1, "hair tips": 3,
                   "hair cap, curtains and locks": 7, "tunic shell": 1, "tunic flaps and trims": 9, "mantle": 9,
                   "right pauldron": 6, "belt": 6, "left bracer": 5},
        "kit": {"Elf_Cloak": "BodyBackAttachment", "Elf_Hair_Long": "HairAttachment", "Elf_Tunic": "BodyFrontAttachment",
                "Elf_Mantle": "NeckAttachment", "Elf_Pauldron_R": "RightShoulderAttachment", "Elf_Belt": "WaistFrontAttachment",
                "Elf_Bracer_L": "LeftGripAttachment"},
        "known": {("lug upper", "cloak panel"), ("lug lower", "cloak panel"), ("strap", "cloak collar"), ("strap", "mantle"),
                  ("strap", "left bracer")}},
    "dwarf": {
        "source": "assets/source/eldoria-characters-dwarf-v2.blend", "prefix": "Dwarf_", "island": dwarf_island, "frame": MEASURED,
        "pieces": {"helmet": 24, "hair under the helmet": 1, "goggles": 8, "beard": 16, "beard braids": 20, "left pauldron": 15,
                   "right pauldron": 15, "cuirass shell": 1, "cuirass bands": 2, "cuirass plates and emblem": 15, "back ridge": 1,
                   "mail skirt": 2, "apron": 9, "belt": 18, "left bracer": 11, "right bracer": 11},
        "kit": {"Dwarf_Helmet": "HairAttachment", "Dwarf_Goggles": "HatAttachment", "Dwarf_Beard": "FaceFrontAttachment",
                "Dwarf_BeardBraid_L": "FaceFrontAttachment", "Dwarf_BeardBraid_R": "FaceFrontAttachment",
                "Dwarf_Pauldron_L": "LeftShoulderAttachment", "Dwarf_Pauldron_R": "RightShoulderAttachment",
                "Dwarf_Chestplate": "BodyFrontAttachment", "Dwarf_Apron": "WaistFrontAttachment", "Dwarf_Belt": "WaistFrontAttachment",
                "Dwarf_Bracer_L": "LeftGripAttachment", "Dwarf_Bracer_R": "RightGripAttachment"},
        "known": set(),
        # probes that must cut: the quiver tube pushed against the back ridge, and a small box at the height the shoulder
        # piece only reaches in the measured frame (it must be free when the piece sits at the approximate height)
        "control": {"tube": {"centre": (-0.13, 0.80, 3.10), "radius": 0.262, "halfLength": 0.66}, "tubeCuts": "back ridge",
                    "box": {"centre": (-1.35, 0.0, 4.77), "size": (0.10, 0.10, 0.06)}, "boxCuts": "right pauldron",
                    "attachment": "RightShoulderAttachment"}},
    "orc": {
        "source": "assets/source/eldoria-characters-orc-v2.blend", "prefix": "Orc_", "island": orc_island, "frame": MEASURED,
        "pieces": {"topknot": 18, "braid": 12, "tusks": 5, "brow ridge": 5, "fur collar": 2, "tooth necklace": 7,
                   "left fur pauldron": 7, "right fur pauldron": 7, "iron pauldron": 15, "harness vest and rags": 11,
                   "harness straps": 4, "harness rivets": 4, "harness boss and skull": 10, "war kilt": 15, "belt": 14,
                   "left bracer": 10, "right bracer": 10},
        "kit": {"Orc_Topknot": "HairAttachment", "Orc_Braid": "HairAttachment", "Orc_Tusks": "FaceFrontAttachment",
                "Orc_BrowRidge": "FaceFrontAttachment", "Orc_FurCollar": "NeckAttachment",
                "Orc_FurPauldron_L": "LeftShoulderAttachment", "Orc_FurPauldron_R": "RightShoulderAttachment",
                "Orc_IronPauldron": "RightShoulderAttachment", "Orc_WarHarness": "BodyFrontAttachment", "Orc_WarKilt": "WaistFrontAttachment",
                "Orc_Belt": "WaistFrontAttachment", "Orc_Bracer_L": "LeftGripAttachment", "Orc_Bracer_R": "RightGripAttachment"},
        "known": set(),
        "control": {"tube": {"centre": (0.22, 0.95, 3.35), "radius": 0.28, "halfLength": 0.66}, "tubeCuts": "fur collar",
                    "box": {"centre": (0.0, 0.84, 4.40), "size": (0.20, 0.10, 0.06)}, "boxCuts": "fur collar",
                    "attachment": "NeckAttachment"}},
}


def outfit(people="elf"):
    """{piece: [Solid]} of the real kit accessories in design studs. The .blend is only read; every loaded datablock is
    removed again, so nothing of it can reach a saved quiver file. Loaded once per process, must run before Build()."""
    if people in _OUTFIT:
        return _OUTFIT[people]["pieces"]
    O = OUTFITS[people]
    before = set(bpy.data.user_map())
    with bpy.data.libraries.load(str(REPO / O["source"]), link=False) as (_, dst):
        dst.objects = list(O["kit"])
    pieces, raw = {}, []
    for o, (kit, att) in zip(dst.objects, O["kit"].items()):
        # every kit is authored at the approximate attachment; its mesh is relative to it, so it can sit in either frame
        authored, at, me = Vector(cc.R15_ATTACHMENTS[att][1]), Vector(O["frame"][1][att][1]), o.data
        root = o.parent.matrix_basis
        if o.name != kit or o.matrix_basis != Matrix.Identity(4) or (root.translation / STUD - authored).length > 1e-4:
            raise SystemExit(f"{O['source']}: {kit} is not in the frame of its {att}")
        vs = [v.co / STUD + at for v in me.vertices]  # metres relative to the attachment -> design studs
        me.calc_loop_triangles()
        group = list(range(len(vs)))

        def find(i):
            while group[i] != i:
                i = group[i]
            return i

        for f in me.polygons:
            for i in f.vertices[1:]:
                group[find(i)] = find(f.vertices[0])
        islands = {}
        for q in me.loop_triangles:
            islands.setdefault(find(q.vertices[0]), []).append(q)
        for tris in islands.values():
            mats = {me.materials[q.material_index].name.split(".")[0] for q in tris}  # ".001" if the scene has that name
            lo, hi = bounds([vs[i] for q in tris for i in q.vertices])
            pieces.setdefault(O["island"](kit, mats, lo, hi), []).append(Solid(vs, [tuple(q.vertices) for q in tris]))
        raw.append((kit, [tuple(to_build(v)) for v in vs], [tuple(f.vertices) for f in me.polygons],
                    [tuple(me.materials[f.material_index].diffuse_color[:3]) for f in me.polygons]))
    bpy.data.batch_remove(set(bpy.data.user_map()) - before)
    left = [n for n in (*bpy.data.objects.keys(), *bpy.data.meshes.keys()) if n.startswith((O["prefix"], f"ROOT | {O['prefix']}"))]
    got = {k: len(v) for k, v in pieces.items()}
    if left or got != O["pieces"]:
        raise SystemExit(f"{O['source']}: pieces {got}, expected {O['pieces']}; left over {left}")
    _OUTFIT[people] = {"pieces": pieces, "raw": raw, "control": blind_control(pieces) if people == "elf" else probe_control(people, pieces)}
    return pieces


def tube_solid(centre, radius, half):
    """Plain straight tube with the lean and side count of the elf quiver, for the control and the sweep."""
    m = tube_matrix({**ELF_BODY, "centre": centre})
    n = ELF_BODY["sides"]
    vs = [m @ q for t in (-half, half) for q in ring(t, radius, n)]
    return Solid(vs, triangles([*[(k, (k + 1) % n, (k + 1) % n + n, k + n) for k in range(n)],
                                tuple(range(n)), tuple(range(n, 2 * n))]))


def blind_control(pieces):
    """The old tube position is known to cut the hair sheet. If it does not, frames or units are wrong and the check is blind."""
    tube = tube_solid(OLD_ELF_TUBE["centre"], OLD_ELF_TUBE["radius"], OLD_ELF_TUBE["halfLength"])
    sheet = pieces["hair sheet"][0]
    n = cuts(tube, sheet)
    if n <= 0:
        raise SystemExit("the outfit check is blind: a tube at the old Elf_Quiver position does not cut the hair sheet")
    deep = max(sheet.tree.find_nearest(p)[3] for p in dense((tube.vs, tube.tris)) if inside(sheet.tree, p))
    return {"tubeCentreStuds": vec(OLD_ELF_TUBE["centre"]), "tubeRadiusStuds": OLD_ELF_TUBE["radius"], "cutsHairSheetFacePairs": n,
            "deepestTubePointInsideHair": both_mm(deep), "note": "must cut; the build aborts if it does not. The depth is the "
            "distance of the deepest tube point to the nearest hair surface"}


def probe_control(people, pieces):
    """Two probes in the frame of the kit that must be detected, and one shifted copy that must not: it shows the difference
    between the measured and the approximate frame. The build aborts otherwise."""
    O, Q = OUTFITS[people], OUTFITS[people]["control"]
    m, n = tube_matrix({**PEOPLE[people]["body"], "centre": Q["tube"]["centre"]}), PEOPLE[people]["body"]["sides"]
    vs = [m @ q for t in (-Q["tube"]["halfLength"], Q["tube"]["halfLength"]) for q in ring(t, Q["tube"]["radius"], n)]
    tube = Solid(vs, triangles([*[(k, (k + 1) % n, (k + 1) % n + n, k + n) for k in range(n)], tuple(range(n)), tuple(range(n, 2 * n))]))
    hits = sum(abs(cuts(tube, q)) for q in pieces[Q["tubeCuts"]])
    shift = Vector(O["frame"][1][Q["attachment"]][1]) - Vector(cc.R15_ATTACHMENTS[Q["attachment"]][1])

    def box_hits(offset):
        bvs, faces = box_solid(Vector(Q["box"]["centre"]) + offset, Q["box"]["size"])
        return sum(abs(cuts(Solid(bvs, triangles(faces)), q)) for q in pieces[Q["boxCuts"]])

    here, there = box_hits(Vector()), box_hits(shift)
    if hits <= 0 or here <= 0 or there:
        raise SystemExit(f"the {people} outfit check is blind or in the wrong frame: tube probe {hits}, box probe {here}, shifted box {there}")
    return {"tubeProbe": {"centreStuds": vec(Q["tube"]["centre"]), "radiusStuds": Q["tube"]["radius"], "cuts": Q["tubeCuts"], "facePairs": hits},
            "frameProbe": {"centreStuds": vec(Q["box"]["centre"]), "sizeStuds": vec(Q["box"]["size"]), "cuts": Q["boxCuts"], "facePairs": here,
                           "facePairsIfThePieceSatInTheApproximateFrame": there, "frameShiftStuds": vec(shift)},
            "note": "both probes must cut and the shifted one must not; the build aborts otherwise. Same frame as the fit check"}


def check_outfit(S, style):
    """Tube, trim and arrows keep the margin to every piece; strap parts may only cut what is listed as known."""
    people = style["outfit"]
    pieces, err, O = outfit(people), [], OUTFITS[people]
    parts = {n: Solid(vs, triangles(fs)) for n, (vs, fs) in S.items()}
    carried = [n for n in parts if n not in style["strapParts"]]
    need, near, known, strap = OUTFIT_MARGIN_M / STUD, {}, {}, {}
    groups = [(near, carried), (strap, [n for n in parts if n not in carried])]
    for piece, solids in pieces.items():
        for table, names in groups:
            hit = {n: sum(abs(cuts(parts[n], q)) for q in solids if box_gap(parts[n], q) == 0) for n in names}
            hit = {n: k for n, k in hit.items() if k}
            for n, k in hit.items():
                known.setdefault(piece, {})[n] = k
                if (n, piece) not in O["known"]:
                    err.append(f"{n} cuts the {piece} ({k} face pairs)")
            if names:
                table[piece] = (0.0, max(hit, key=hit.get)) if hit else nearest([(n, parts[n], q) for n in names for q in solids])
        if near[piece][0] < need and near[piece][0] > 0:
            err.append(f"{near[piece][1]} is only {near[piece][0] * STUD * 1000:.1f} mm from the {piece}")
    show = lambda t: {k: {**both_mm(g), "part": n} for k, (g, n) in t.items()}  # noqa: E731
    worst = min(near, key=lambda k: near[k][0])
    return err, {
        "pass": not err, "source": O["source"], "sourceSha256": B.sha256(REPO / O["source"]), "kit": list(O["kit"]),
        "tubeCentreStuds": vec(style["body"]["centre"]), "tubeRadiusStuds": max(q for _, q in style["body"]["outer"][:-1]),
        "mouthRadiusStuds": style["body"]["mouth"][1],
        "marginM": OUTFIT_MARGIN_M, "marginStuds": r(need), "minDistance": {**both_mm(near[worst][0]), "to": worst, "part": near[worst][1]},
        "tubeTrimAndArrows": show(near), "strapAndLugs": show(strap), "strapFacePairsCut": known,
        "positiveControl": _OUTFIT[people]["control"], **({"frame": style["frameNote"]} if "frameNote" in style else {}),
        "method": "triangles of the saved kit .blend at rest pose, read-only; exact mesh distance, 0 = cut"}


def sweep():
    """Clearance of the elf body and the full arrow set over depth and size (--sweep). Prints only."""
    print("SWEEP plain tube 1.5 studs long: centre y, circumradius, distance to the hair in mm (cut = face pairs)")
    pieces = outfit()
    hair = [q for k, v in pieces.items() if k.startswith("hair") for q in v]
    for y in (1.08, 1.10, 1.12, 1.14, 1.16):
        for q in (0.17, 0.20, 0.206, 0.22):
            t = tube_solid((-0.30, y, 3.20), q, 0.75)
            n = sum(abs(cuts(t, h)) for h in hair)
            print(f"SWEEP tube y={y:.2f} r={q:.3f} " + (f"cut {n}" if n else f"{min(solid_distance(t, h) for h in hair) * STUD * 1000:.1f}"))
    style = PEOPLE["elf"]
    aid = next(a for a, q in SETS.items() if q["people"] == "elf" and q["fill"] == "full")
    keep = style["body"]
    for k in (0.97, 1.0, 1.07):  # tube, trim, leaf: radii scaled, 1.0 = the design
        for y in [1.08 + 0.01 * i for i in range(13)]:
            P = {**keep, "centre": (keep["centre"][0], y, keep["centre"][2])}
            for key in ("outer", "base", "band"):
                P[key] = [(t, q * k) for t, q in keep[key]]
            P["rim"] = [(q * k, t) for q, t in keep["rim"]]
            style["body"] = P
            b = Build(aid)
            build_body(b)
            for i, row in enumerate(b.P["arrows"]):
                build_arrow(b, i, row)
            S = {n: s for n, s in solids_of(b).items() if n not in style["strapParts"]}
            err, out = check_outfit(S, style)
            print(f"SWEEP body k={k:.2f} r={max(q for _, q in P['outer'][:-1]):.3f} y={y:.2f} {out['minDistance']['mm']} mm "
                  f"{out['minDistance']['to']} / {out['minDistance']['part']} {'ok' if not err else 'FAIL'}")
    style["body"] = keep


# ---------------------------------------------------------------- people
# Everything that differs between the peoples: shape, colours, checks and the wording of the spec.
PEOPLE = {
    "human": {
        "label": "Human", "body": BODY, "arrow": ARROW, "materials": MATERIALS, "shaft": "wood", "colour": human_colour,
        "build": human_body, "fitChecks": [("jerkin", jerkin_check)], "moreContacts": [], "params": "BODY, ARROW",
        "tubeParts": ("tube", "rim", "base cap", "upper band", "cord"),
        "strapParts": ("strap", "strap end", "buckle", "buckle tongue", "lug upper", "lug lower"),
        "torsoNote": "the gap is meant for a jerkin; without one the strap stands off the bare torso by strapGap",
        "spec": {
            "race": "human, bandit",
            "provenance": "procedural, own design, no concept pixels; arrow colours and vane outline from eldoria-weapon-arrow-plain-v1",
            "budget": "human.py still enforces the older 800 on its own kit; the full quiver is above that number and is not part "
                      "of that kit.",
            "oldHeight": 1.899, "oldHeightNote": "the old value is measured on its exported FBX", "oldName": "Quiver",
            "differsFrom": "the existing human Quiver leans 20 degrees toward the LEFT shoulder (human.py quiver); the Elf_Quiver "
                           "leans right like this one",
            "fallback": {"accessory": "Quiver", "assetId": "rbxassetid://76198985993728", "kitId": "CHR-HUM-023",
                         "source": "assets/catalog/roblox-asset-ids.md",
                         "note": "stays in the game unchanged until these models are uploaded and approved; it has one fill level "
                                 "and leans to the other side"},
            "fitKeys": {"torsoFit": "torso", "jerkinFit": "jerkin"}, "knownCuts": KNOWN_CUTS,
            "worn": "worn-* show the approximate block dummy",
            "fitOpen": "fit during animation or with raised arms, hair and chest armor (known cuts: knownAccessoryCuts)",
        }},
    "elf": {
        "label": "Elf", "body": ELF_BODY, "arrow": ELF_ARROW, "materials": ELF_MATERIALS, "shaft": "silver", "colour": elf_colour,
        "build": elf_body, "outfit": "elf", "fitChecks": [("wall", check_wall), ("outfit", check_outfit)], "params": "ELF_BODY, ELF_ARROW",
        "moreContacts": [("leaf", "tube"), ("leaflet -1", "tube"), ("leaflet +1", "tube"), ("buckle rib", "buckle")],
        "tubeParts": ("tube", "rim", "base", "band"),
        "strapParts": ("strap", "strap end", "buckle", "buckle rib", "lug upper", "lug lower"),
        "torsoNote": "the gap is taken up by Elf_Tunic; without the tunic the strap stands off the bare torso by strapGap",
        "spec": {
            "race": "elf",
            "provenance": "procedural, own design, no concept pixels; palette of tools/gen/characters/elf.py, arrow top as in the "
                          "human set with elf colours",
            "budget": "elf.py enforces the older 900 (small accessory) and 6000 per set on its own kit (5932 used); the full quiver "
                      "is above 900 and is not part of that kit.",
            "oldHeight": 1.943, "oldHeightNote": "the old value is measured on its exported FBX "
                                                 "(assets/export/handoff/elf-accessories/Elf_Quiver.fbx, git-ignored)",
            "oldName": "Elf_Quiver",
            "differsFrom": "same side and lean as the existing Elf_Quiver (elf.py quiver); the old human Quiver leans left",
            "fallback": {"accessory": "Elf_Quiver", "assetId": "rbxassetid://77077923444182", "kitId": "CHR-ELF-012",
                         "source": "assets/catalog/roblox-asset-ids.md",
                         "note": "stays in the game unchanged until these models are uploaded and approved; it has one fill level"},
            "fitKeys": {"torsoFit": "torso", "outfitFit": "outfit", "tubeWall": "wall"},
            "knownCuts": {
                "status": "known, not fixed; measured by every build on the real kit meshes, any other cut aborts the build",
                "Elf_Cloak": "both lugs go through the cloak panel, because the strap lies on the tunic and the tube outside the "
                             "cloak; the strap cuts the lower edge of the cloak collar",
                "Elf_Mantle": "the strap passes over the right shoulder under the mantle leaf and cuts it",
                "Elf_Bracer_L": "the strap runs under the left arm through the bracer cuff (arm hanging down)",
                "note": "face pairs per part are in outfitFit.strapFacePairsCut"},
            "fitOpen": "fit during animation, with raised arms, with a swinging cloak or hair, or with other chest armor; "
                       "outfitFit covers the rest pose of the Silberwacht kit only",
            "worn": "worn-* show the block dummy with the real cloak, hair, tunic, mantle, right pauldron, belt and left bracer",
        }},
}
# What dwarf and orc have in common: measured frame, girth strap, more pictures, no old quiver to compare with or fall back to.
MEASURED_STYLE = {
    "frame": MEASURED, "strapPath": "girth", "frontView": True, "wornScale": 1.62, "viewScale": 0.82, "lineupStep": 1.72,
    "torsoSource": f"{RIG} (default R15 at scale 1.0, read in Studio on 2026-12-20; design frame with BodyBackAttachment at "
                   "(0, 0.5, 3.2))",
    "frameNote": f"kit pieces placed at the attachments of {RIG}, parts joined by their RigAttachments; the elf set still uses "
                 "the approximate table of chars_common",
    "contacts": (("strap", "carrier"), ("lug upper", "carrier"), ("lug lower", "carrier"), ("lug upper", "tube"), ("lug lower", "tube"),
                 ("strap end", "strap")),
    "fitChecks": [("wall", check_wall), ("outfit", check_outfit)],
}
MEASURED_SPEC = {
    "oldHeight": None, "oldName": None, "fitKeys": {"torsoFit": "torso", "outfitFit": "outfit", "tubeWall": "wall"},
    "armNote": "on both sides the strap runs under the arm, where the block R15 has no gap between arm and torso, so it lies inside "
               "the arm boxes and is covered while the arms hang down",
    "rigOpen": "the measured rig is the default R15 at scale 1.0; other body types are not checked",
}
PEOPLE["dwarf"] = {
    **MEASURED_STYLE, "label": "Dwarf", "outfit": "dwarf", "body": DWARF_BODY, "arrow": DWARF_ARROW, "materials": DWARF_MATERIALS,
    "shaft": "wood", "colour": dwarf_colour, "build": dwarf_body, "params": "DWARF_BODY, DWARF_ARROW",
    "moreContacts": [("buckle", "strap"), ("buckle tongue", "buckle"), ("rim", "tube"), ("base", "tube"), ("plate", "tube"), ("plate stone", "plate"),
                     *[(f"rune {i}", "plate stone") for i in range(5)]],
    "tubeParts": ("tube", "rim", "base", "band upper", "band lower"),
    "strapParts": ("strap", "strap rivets", "strap end", "buckle", "buckle tongue", "lug upper", "lug lower", "carrier", "carrier rivets"),
    "torsoNote": "the gap is taken up by Dwarf_Chestplate; without the cuirass the strap stands off the bare torso by strapGap",
    "spec": {
        **MEASURED_SPEC, "race": "dwarf",
        "provenance": "procedural, own design, no concept pixels; palette and rune strokes of tools/gen/characters/dwarf.py",
        "budget": "dwarf.py enforces the older 900 (small accessory) on its own kit; this quiver is above that number and is not part of "
                  "that kit.",
        "oldHeightNote": "there is no older dwarf quiver", "orientationLike": "accessories of the Eisenwaechter kit",
        "differsFrom": "same side as the human and elf sets of this generator, less lean (16 instead of 20 degrees) so the tops stay "
                       "between helmet and pauldron",
        "fallback": {"accessory": None, "assetId": None, "note": "none: the dwarf kit has no quiver; until these models are uploaded and "
                                                                 "approved a dwarf shows no quiver"},
        "knownCuts": {"status": "none with the Eisenwaechter kit at rest pose; measured by every build on the real kit meshes, any cut "
                                "aborts the build",
                      "note": "the girth strap avoids the pauldrons, which leave no room for a strap over the shoulder"},
        "fitOpen": "fit during animation, with raised arms or with other chest armor; outfitFit covers the rest pose of the Eisenwaechter "
                   "kit without boots only",
        "worn": "worn-* show the block dummy at measured size with the real Eisenwaechter kit without boots",
        "notVerified": ["head pieces (helmet with hair, goggles, beard) move with the head, the quiver with the torso: a turned or tilted "
                        "head is not checked", "the dwarf has no BODY_SCALES entry; if one is added, the fit has to be measured again"],
    }}
PEOPLE["orc"] = {
    **MEASURED_STYLE, "label": "Orc", "outfit": "orc", "body": ORC_BODY, "arrow": ORC_ARROW, "materials": ORC_MATERIALS,
    "shaft": "hide", "vane": "fur", "colour": orc_colour, "build": orc_body, "params": "ORC_BODY, ORC_ARROW",
    "moreContacts": [("toggle", "cord 0"), ("toggle", "cord 1"), ("cord 0", "strap"), ("cord 1", "strap"), ("rim", "tube"), ("ruff", "tube"),
                     ("claw", "tube"), ("skull", "tube"), ("skull snout", "skull"), *[(f"rib {i}", "hoop lower") for i in range(4)],
                     *[(f"stitch {i}", "tube") for i in range(6)]],
    "tubeParts": ("tube", "rim", "ruff", "hoop upper", "hoop lower", "claw"),
    "strapParts": ("strap", "strap end", "toggle", "cord 0", "cord 1", "lug upper", "lug lower", "carrier"),
    "torsoNote": "the gap is taken up by Orc_WarHarness; without the harness the strap stands off the bare torso by strapGap",
    "spec": {
        **MEASURED_SPEC, "race": "orc",
        "provenance": "procedural, own design, no concept pixels; palette and fur ring idea of tools/gen/characters/orc.py",
        "budget": "orc.py enforces the older 900 (small accessory) on its own kit; this quiver is above that number and is not part of "
                  "that kit.",
        "oldHeightNote": "there is no older orc quiver", "orientationLike": "accessories of the Aschenkrieger kit",
        "differsFrom": "same side as the other sets of this generator, but it hangs left of the middle, leans only 12 degrees and tips "
                       "11 degrees backwards, because the braid hangs on the right and the fur collar stands out behind the neck",
        "fallback": {"accessory": None, "assetId": None, "note": "none: the orc kit has no quiver; until these models are uploaded and "
                                                                 "approved an orc shows no quiver"},
        "knownCuts": {"status": "none with the Aschenkrieger kit at rest pose and scale 1.0; measured by every build on the real kit meshes, "
                                "any cut aborts the build",
                      "note": "braid, fur collar and iron pauldron are avoided by place, lean and tip of the tube and by the girth strap"},
        "fitOpen": "fit during animation, with raised arms, with a swinging braid or with other chest armor; outfitFit covers the rest pose "
                   "of the Aschenkrieger kit without boots only",
        "worn": "worn-* show the block dummy at measured size and scale 1.0 with the real Aschenkrieger kit without boots",
        "notVerified": ["the non-uniform orc scaling at runtime (BODY_SCALES in EldoriaRaceSystem: width 1.25, depth 1.15, height 1.1, head "
                        "0.92): the model and the fit are unscaled", "head pieces (topknot, braid) scale and move with the head, the quiver "
                        "with the torso: their shift against each other is not checked", "the custom orc body meshes (orc_body.py)"],
    }}


# ---------------------------------------------------------------- build
def build(aid, hook=None):
    """Fresh scene -> (asset, Handle, info). hook(Build) may change the parts before the checks (negative tests)."""
    if "outfit" in PEOPLE[SETS[aid]["people"]]:
        outfit(PEOPLE[SETS[aid]["people"]]["outfit"])
    b = Build(aid)
    build_body(b)
    body_parts = len(b.parts)
    for i, row in enumerate(b.P["arrows"]):
        build_arrow(b, i, row)
    if hook:
        hook(b)
        body_parts = sum(1 for n, _, _ in b.parts if not n.startswith("arrow"))
    S = solids_of(b)
    fit = {}
    for key, fn in (("contacts", check_connected), ("arrows", lambda s, q: check_arrows(s, ARROW_COUNT[b.P["fill"]], q)),
                    ("torso", check_torso), *b.style["fitChecks"]):
        err, fit[key] = fn(S, b.style)
        if err:
            raise SystemExit(f"{aid} {key}: " + "; ".join(err))
    zs = [p.z for n, (vs, _) in S.items() if n not in b.style["strapParts"] for p in vs]
    spans, nv, nf = [], 0, 0
    for k, (name, o, world) in enumerate(b.parts):
        spans.append((name, range(nf, nf + len(o.data.polygons)), world.inverted()))
        nv, nf = nv + len(o.data.vertices), nf + len(o.data.polygons)
        if k == body_parts - 1:
            body = (nv, nf)
    handle = C.join(b.asset, [o for _, o, _ in b.parts], "Handle")
    handle.name = handle.data.name = accessory_name(aid)
    paint(handle.data, spans, b.style)
    qa = C.check_asset(b.asset.collection)
    more = cc.qa_mesh(handle, max_tris=b.P["maxTris"], max_materials=B.MAX_MATERIALS)
    qa["issues"] += [e for e in more["errors"] if e not in qa["issues"]]
    qa["ok"] = not qa["issues"]
    lo, hi = bounds([v.co for v in handle.data.vertices])
    return b.asset, handle, {"qa": qa, "fit": fit, "body": body, "bodyBytes": body_bytes(handle.data, body), "lo": lo, "hi": hi,
                             "offset": vec(handle_offset(lo, hi)), "quiver": max(zs) - min(zs), "hash": B.mesh_hash(handle.data), "tris": B.tris_of(handle.data)}


def body_bytes(me, body):
    """Raw float32 vertices, faces, material names and colours of the shared part."""
    nv, nf = body
    out = b"".join(struct.pack("<3f", *v.co) for v in me.vertices[:nv])
    ca, loops = me.color_attributes[B.COLOR_ATTR], 0
    for p in me.polygons[:nf]:
        out += struct.pack(f"<{len(p.vertices)}I", *p.vertices) + me.materials[p.material_index].name.encode()
        loops += len(p.vertices)
    return out + b"".join(struct.pack("<4f", *ca.data[i].color) for i in range(loops))


def check_shared(infos):
    """Body bit-identical and in the same place after the importer has centred each mesh on its own box."""
    err, ids = [], sorted(infos)
    ref = infos[ids[0]]
    for aid in ids[1:]:
        if infos[aid]["bodyBytes"] != ref["bodyBytes"] or infos[aid]["body"] != ref["body"]:
            err.append(f"the body of {aid} differs from {ids[0]}")
    place, points = {}, {}
    for aid in ids:
        d = infos[aid]
        nv = d["body"][0]
        vs = [Vector(q) for q in struct.iter_unpack("<3f", d["bodyBytes"][:12 * nv])]
        centre, offset = (d["lo"] + d["hi"]) / 2, Vector(d["offset"])
        # part-local position as the importer would leave it, minus the attachment -> position on the character
        points[aid] = [Vector(cc.blender_to_roblox(tuple((v - centre) / STUD))) - offset for v in vs]
        place[aid] = vec(offset)
    # compared with the design position as well, so a common shift would also show
    worst = 0.0
    for aid in ids:
        vs = struct.iter_unpack("<3f", infos[aid]["bodyBytes"][:12 * infos[aid]["body"][0]])
        worst = max(worst, max((p - Vector(cc.blender_to_roblox(tuple(Vector(q) / STUD)))).length for p, q in zip(points[aid], vs)))
    if worst > 1.5e-4:
        err.append(f"the body jumps by {worst:.5f} studs between the variants")
    jump = max((Vector(place[a]) - Vector(place[c])).length for a in ids for c in ids)
    return err, {"pass": not err, "variants": ids, "bodySha256": hashlib.sha256(ref["bodyBytes"]).hexdigest(),
                 "bodyVertices": ref["body"][0], "bodyFaces": ref["body"][1], "maxBodyShiftStuds": float(f"{worst:.1e}"),
                 "jumpWithoutOffsetStuds": r(jump, 3), "handleAttachmentPositionStuds": place}


# ---------------------------------------------------------------- FBX
def export_fbx(handle, path, body_nv):
    me = handle.data
    B.triangulate(me)
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    handle.select_set(True)
    bpy.context.view_layer.objects.active = handle
    res = bpy.ops.export_scene.fbx(  # same arguments as chars_common.export_fbx, plus the vertex colours
        filepath=str(path), use_selection=True, apply_unit_scale=True, global_scale=1.0, axis_forward="-Z", axis_up="Y",
        add_leaf_bones=False, object_types={"MESH"}, path_mode="STRIP", embed_textures=False, use_mesh_modifiers=True,
        colors_type="SRGB")
    if "FINISHED" not in res:
        raise SystemExit("FBX export failed")
    return check_fbx(path, me, body_nv, handle.name)


def check_fbx(path, me, body_nv, name):
    """Assert the raw file content, including the transform every existing character accessory carries."""
    info, err = B.read_fbx(path), []
    if [m[:2] for m in info["models"]] != [(name, "Mesh")] or len(info["geoms"]) != 1:
        raise SystemExit(f"FBX must hold one mesh Model {name!r}, got {[m[:2] for m in info['models']]}")
    lcl = {k: v for k, v in info["models"][0][2].items() if k.startswith("Lcl ")}
    want = {"Lcl Rotation": (-90, 0, 0), "Lcl Scaling": (100, 100, 100), "Lcl Translation": (0, 0, 0)}
    for k, w in want.items():
        got = lcl.get(k, (0, 0, 0))
        if any(abs(a - c) > 1e-4 for a, c in zip(got, w)):
            err.append(f"{k} {got} != {w}")
    g = info["geoms"][0]
    file_cm = [Vector((v[0], v[2], -v[1])) * 100 for v in g["verts"]]  # model transform applied
    lo, hi = bounds(file_cm)
    elo, ehi = bounds([Vector((v.co.x, v.co.z, -v.co.y)) * 100 for v in me.vertices])
    worst = max(abs(a - c) for a, c in zip([*lo, *hi], [*elo, *ehi])) / 100
    if worst > 1e-4:
        err.append(f"bbox deviates by {worst} m")
    if info["unit"] != 1.0:
        err.append(f"UnitScaleFactor {info['unit']} != 1")
    if len(g["faces"]) != len(me.polygons) or any(len(f) != 3 for f in g["faces"]):
        err.append(f"triangles {len(g['faces'])} != {len(me.polygons)}")
    if info["materials"] != [m.name for m in me.materials]:
        err.append(f"materials {info['materials']}")
    if g["colorLayers"] != 1 or len(g["colors"]) != 3 * len(g["faces"]):
        err.append("vertex colour layer missing or incomplete")
    ca = me.color_attributes[B.COLOR_ATTR]
    mean = [sum(c[i] for c in g["colors"]) / max(1, len(g["colors"])) for i in range(3)]
    if max(abs(m - sum(d.color_srgb[i] for d in ca.data) / len(ca.data)) for i, m in enumerate(mean)) > 0.004:
        err.append(f"mean vertex colour {mean}")
    if err:
        raise SystemExit("FBX read-back failed: " + "; ".join(err))
    return {"pass": True, "models": [name], "geometries": 1, "lclTransforms": {k: vec(v, 3) for k, v in lcl.items()},
            "unitScaleFactor": info["unit"], "fbxVersion": info["version"], "fileBboxMinCm": vec(lo, 3), "fileBboxMaxCm": vec(hi, 3),
            "bboxWorstDeviationM": float(f"{worst:.2e}"), "triangles": len(g["faces"]), "rawVertexCount": len(g["verts"]),
            "materials": info["materials"], "colourLayers": g["colorLayers"], "meanVertexColourSrgb": vec(mean),
            "bodyVertexSha256": hashlib.sha256(struct.pack(f"<{3 * body_nv}d", *[c for v in g["verts"][:body_nv] for c in v])).hexdigest()}


# ---------------------------------------------------------------- previews
def flat_colour(o, rgb=None):
    """Vertex colours for preview objects that have none: rgb or the base colour of each material."""
    me = o.data
    ca = me.color_attributes.new(B.COLOR_ATTR, "BYTE_COLOR", "CORNER")
    data = []
    for p in me.polygons:
        c = rgb or (me.materials[p.material_index].diffuse_color[:3] if me.materials else (0.5, 0.5, 0.5))
        data += [*c, 1.0] * len(p.vertices)
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca


def dummy_objects(style):
    """R15 block dummy of chars_common in the .blend frame. Preview scene only, never saved or exported."""
    keep = cc.R15_PARTS
    cc.R15_PARTS = style.get("frame", APPROX)[0]
    try:
        col = cc.build_r15_dummy(bpy.context.scene.collection)
    finally:
        cc.R15_PARTS = keep
    out = [o for o in col.objects if o.type == "MESH"]
    for o in out:
        o.data.transform(Matrix.Translation(-ORIGIN * STUD))
        flat_colour(o, (0.30, 0.25, 0.21) if "Head" in o.name or "Hand" in o.name else (0.15, 0.17, 0.20))
    return out


def label(text, at, size=0.06):
    cu = bpy.data.curves.new(text, "FONT")
    cu.body, cu.size, cu.align_x = text, size, "CENTER"
    o = bpy.data.objects.new(f"QA | {text}", cu)
    o.location, o.rotation_euler = at, (math.radians(90), 0, math.radians(180))
    return o


def shoot(objects, shots, outdir):
    """shots: (file name, direction to the camera, target, ortho scale, up or None, resolution, hidden objects)."""
    outdir.mkdir(parents=True, exist_ok=True)
    scene = bpy.data.scenes.new("QA | render")
    world = bpy.data.worlds.new("QA | world")
    world.color = (0.33, 0.34, 0.36)
    cam = bpy.data.objects.new("QA | camera", bpy.data.cameras.new("QA | camera"))
    for o in [*objects, cam]:
        scene.collection.objects.link(o)
    scene.world, scene.camera = world, cam
    rd = scene.render
    rd.engine = "BLENDER_WORKBENCH"
    rd.threads_mode, rd.threads = "FIXED", C.RENDER_THREADS
    rd.image_settings.file_format, rd.image_settings.color_mode = "PNG", "RGB"
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type, sh.show_cavity, sh.cavity_type = "STUDIO", "VERTEX", True, "BOTH"
    sh.show_specular_highlight = False  # the highlight greys the dark interior and the strap
    scene.display.render_aa = "16"
    cam.data.type, cam.data.clip_start, cam.data.clip_end = "ORTHO", 0.01, 20
    out = []
    for name, d, target, scale, up, res, hidden in shots:
        for o in objects:
            o.hide_render = o in hidden
        d = Vector(d).normalized()
        right = Vector(up or (0, 0, 1)).cross(d).normalized()
        cam.location = Vector(target) + d * 4
        cam.rotation_euler = Matrix((right, d.cross(right), d)).transposed().to_euler()
        cam.data.ortho_scale = scale
        rd.resolution_x, rd.resolution_y, rd.resolution_percentage = *res, 100
        rd.filepath = str(outdir / f"{name}.png")
        bpy.ops.render.render(write_still=True, scene=scene.name)
        out.append(B.rel(outdir / f"{name}.png"))
    bpy.data.scenes.remove(scene)
    return out


def outfit_objects(style):
    """The real kit accessories as plain preview meshes (base colours). Preview scene only, after the .blend was saved."""
    out = []
    for name, vs, fs, cols in _OUTFIT.get(style.get("outfit"), {}).get("raw", ()):
        me = bpy.data.meshes.new(f"QA | {name}")
        me.from_pydata(vs, [], fs)
        ca = me.color_attributes.new(B.COLOR_ATTR, "BYTE_COLOR", "CORNER")
        ca.data.foreach_set("color", [c for p, col in zip(me.polygons, cols) for c in (*col, 1.0) * len(p.vertices)])
        me.color_attributes.active_color = ca
        out.append(bpy.data.objects.new(f"QA | {name}", me))
    return out


def render(handle, outdir, lo, hi, style):
    dummy, body = dummy_objects(style), style["body"]
    worn = outfit_objects(style)
    zoom = style.get("wornScale", 1.02)  # metres across the picture of the worn views
    mid, axis = (lo + hi) / 2, (tube_matrix(body).to_3x3() @ Vector((0, 0, 1))).normalized()
    tube = to_build(tube_matrix(body) @ Vector((0, 0, 0.35)))
    mouth = to_build(tube_matrix(body) @ Vector((0, 0, body["mouth"][0])))
    chest = to_build((0.0, -0.6, 3.3)) if "viewScale" not in style else to_build(buckle_frame(body, strap_frames(body))[0])
    near = style.get("viewScale", 0.68)
    sq = (900, 900)
    limbs = [o for o in dummy if BODY_PART not in o.name] + worn
    dummy += worn
    more = [("worn-side", (-1, 0, 0), to_build((0, 0.3, 3.6)), zoom, None, sq, []),
            ("worn-above", (-0.25, 0.8, 1), to_build((0, 0.4, 3.7)), 0.80, None, sq, [])] if worn else []
    if style.get("frontView"):
        more.append(("front", (0, -1, 0), mid, near, None, sq, dummy))
    return shoot([handle, *dummy], [
        ("back", (0, 1, 0), mid, near, None, sq, dummy),
        ("side", (-1, 0, 0), mid, near, None, sq, dummy),
        ("three-quarter", (-0.65, 1, 0.45), mid, near, None, sq, dummy),
        ("top-down", axis + Vector((0, 0.12, 0)), mouth, 0.30, (0, -1, 0), sq, dummy),
        ("detail-opening", (-0.35, 1, 0.9), tube, 0.36, None, sq, dummy),
        ("strap-loop", (0.75, -1, 0.5), mid, max(near, 0.72), None, sq, dummy),
        ("detail-buckle", (0.15, -1, 0.15), chest, 0.26, None, sq, dummy),
        ("torso-fit-front", (0.9, -1, 0.55), mid, max(near, 0.80), None, sq, limbs),
        ("torso-fit-side", (1, 0, 0), mid, near, None, sq, limbs),
        ("worn-back", (0.0, 1, 0.1), to_build((0, 0, 3.6)), zoom, None, sq, []),
        ("worn-three-quarter", (-0.7, 1, 0.4), to_build((0, 0, 3.6)), zoom, None, sq, []),
        ("worn-front", (0.3, -1, 0.15), to_build((0, 0, 3.6)), zoom, None, sq, []), *more], outdir)


def lineup(old, people):
    """empty | few | full (| old Quiver) from behind, alone and on the dummy, all placed by the same attachment."""
    if old and not Path(old).is_file():
        raise SystemExit("the FBX given to --lineup does not exist")
    if old and not PEOPLE[people]["spec"]["oldName"]:
        raise SystemExit(f"there is no old {people} quiver to compare with")
    meshes = []
    for aid in ids_of(people):
        _, h, _ = build(aid)
        meshes.append((SETS[aid]["fill"], [list(v.co) for v in h.data.vertices], [list(p.vertices) for p in h.data.polygons],
                       [list(d.color) for d in h.data.color_attributes[B.COLOR_ATTR].data]))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    base = []
    for name, vs, fs, cols in meshes:
        me = bpy.data.meshes.new(name)
        me.from_pydata(vs, [], fs)
        ca = me.color_attributes.new(B.COLOR_ATTR, "BYTE_COLOR", "CORNER")
        ca.data.foreach_set("color", [c for q in cols for c in q])
        me.color_attributes.active_color = ca
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(40))
        base.append(bpy.data.objects.new(name, me))
    if old:
        bpy.ops.import_scene.fbx(filepath=str(Path(old).resolve()))
        o = next(q for q in bpy.context.scene.objects if q.type == "MESH")
        o.data.transform(o.matrix_world)
        o.matrix_world = Matrix.Identity(4)
        flat_colour(o)
        o.name = f"old {PEOPLE[people]['spec']['oldName']}"
        base.append(o)
    style = PEOPLE[people]
    dummy, out = [*dummy_objects(style), *outfit_objects(style)], REPO / f"assets/previews/eldoria-accessory-quiver-{people}"

    def stage(step, worn):
        objects, bodies = [], []
        for i, o in enumerate(base):  # seen from behind +X is on the left, so the first one goes there
            o.location = (((len(base) - 1) / 2 - i) * step, 0, 0)
            objects.append(o)
            for q in dummy if worn else ():
                c = bpy.data.objects.new(f"{q.name} {i}", q.data)
                c.location = o.location
                bodies.append(c)
        return objects, bodies

    objects, _ = stage(0.72, False)
    labels = [label(o.name, o.location + Vector((0, 0.4, -0.36)), 0.055) for o in objects]
    wide = len(base) * 0.72 * 1.02
    files = shoot([*objects, *labels], [("lineup-back", (0, 1, 0.12), (0, 0, 0.02), wide, None, (2000, 760), []),
                                        ("lineup-above", (0, 1, 0.8), (0, 0, 0.04), wide, None, (2000, 700), labels)], out)
    step = style.get("lineupStep", 1.22)
    objects, bodies = stage(step, True)
    files += shoot([*objects, *bodies], [("lineup-worn", (0, 1, 0.12), (0, 0, 0.12), len(base) * step, None, (2000, 620), [])], out)
    for f in files:
        print(f"LINEUP {f}")


# ---------------------------------------------------------------- spec
def write_spec(path, aid, d):
    P, lo, hi = SETS[aid], d["lo"], d["hi"]
    style = PEOPLE[P["people"]]
    body, arrow, X = style["body"], style["arrow"], style["spec"]
    size, centre = hi - lo, (lo + hi) / 2
    axis = tube_matrix(body).to_3x3() @ Vector((0, 0, 1))
    pcentre = Vector(style.get("frame", APPROX)[0][BODY_PART][0])
    to_rbx = lambda v: Vector(cc.blender_to_roblox(tuple(v)))  # noqa: E731
    size_rbx = vec([abs(c) for c in to_rbx(size / STUD)], 3)
    rule = [{**q, "id": a} for q in FILL_RULE["rule"] for a in ids_of(P["people"]) if SETS[a]["fill"] == q["fill"]]
    rows = [q for q in rule if q["id"] == aid]
    spec = {
        "id": aid, "kind": "ACCESSORY", "name": f"{style['label']} quiver, {P['fill']} v1", "category": "character-accessory",
        "accessoryName": accessory_name(aid), "race": X["race"], "fill": P["fill"], "arrowsInMesh": len(P["arrows"]),
        "status": "wip - model built locally, not uploaded, not imported in Studio, not wired into the character kits",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + vertex colours + local FBX export; no Studio import, no upload, no src/ edits",
        "source": B.rel(d["blend"]), "sourceSha256": B.sha256(d["blend"]), "generator": "tools/gen/build_quiver_set.py",
        "generatorParams": f"{style['params']} and SETS['{aid}'] in the generator",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "provenance": X["provenance"],
        "blenderVersion": bpy.app.version_string.split(" ")[0],
        "blenderVersionNote": "mise.toml pins 5.2.5; this asset was generated with the version above",
        "triangles": d["tris"], "vertexCount": d["verts"], "maxTriangles": P["maxTris"],
        "budgetNote": "project target per accessory: 4000 triangles (docs/CHARACTER-PIPELINE.md, PC decision of 2026-12-20). "
                      + X["budget"],
        "meshSha256": d["hash"], "geometryDeterministic": True,
        "geometryDeterministicNote": "all three variants are built twice per run and compared (vertices, faces, material "
                                     "indices, colours); --hash-only repeats it in a separate process. File hashes of the "
                                     ".blend and FBX are not claimed to be reproducible.",
        "attachment": ATTACHMENT, "bodyPart": BODY_PART, "origin": f"{ATTACHMENT} (Blender origin of all three variants)",
        "handleAttachmentPositionStuds": d["offset"],
        "handleAttachmentNote": "Position of the Attachment 'BodyBackAttachment' inside the Handle, Roblox axes: the attachment "
                                "relative to the centre of THIS mesh's bounding box. A MeshPart pivots on that centre and the "
                                "arrows move it, so every variant has its own value; with it the body stays in place when the "
                                f"variant is swapped. {PRED}",
        "approxBodyAttachmentPositionStuds": vec(to_rbx(ORIGIN - pcentre)),
        "sharedBody": d["shared"],
        "bbox": {"buildMinM": vec(lo), "buildMaxM": vec(hi), "sizeM": vec(size), "centreM": vec(centre)},
        "expectedMeshSizeStuds": {"robloxAxes": size_rbx, "axisOrder": "X = character width, Y = up, Z = depth",
                                  "blenderAxes": vec(size / STUD, 3)},
        "quiverHeightStuds": {"thisVariant": r(d["quiver"], 3), "oldQuiver": X["oldHeight"],
                              "note": "tube and arrow tops, without the strap; " + X["oldHeightNote"]},
        "frames": {
            "build": "metres, Z up, character faces -Y, character left +X, origin = BodyBackAttachment",
            "file": "vertices in metres with Lcl Rotation (-90, 0, 0) and Lcl Scaling 100, as every existing character "
                    "accessory; effective (x, z, -y) in cm (asserted on the file)",
            "predictedRoblox": f"(-x, z, y): up +Y, character faces -Z, character left -X. {PRED}",
            "orientation": "identity rotation between Handle and attachment, like the existing " + (X["oldName"] or X["orientationLike"]),
            "studioImport": "3D Importer, Mesh Scale Unit = Meter, as docs/CHARACTER-PIPELINE.md; if the import is turned by "
                            "180 degrees, negate x and z of the offset"},
        "side": {"leansToward": "character's right shoulder", "leanDeg": body["leanDeg"], **({"pitchDeg": body["pitchDeg"]} if "pitchDeg" in body else {}), "buildAxis": vec(axis),
                 "predictedRobloxAxis": vec(to_rbx(axis)),
                 "reason": "a right-handed archer reaches over the right shoulder",
                 "differsFrom": X["differsFrom"]},
        **{k: d["fit"][v] for k, v in X["fitKeys"].items()}, "knownAccessoryCuts": X["knownCuts"], "contacts": d["fit"]["contacts"],
        "armNote": X.get("armNote") or "on the left side the strap runs under the arm, where the block R15 has no gap between arm and torso, so it "
                   "lies inside the arm box and is covered while the arm hangs down",
        "arrows": {**d["fit"]["arrows"], "topLengthM": arrow["topLengthM"], "shareOfPlainArrow": r(arrow["topLengthM"] / 0.756, 2),
                   "trianglesEach": 56, "note": "only the top with nock and vanes exists; it stands in the floor of the opening. No "
                                               "arrow head and no lower shaft are modelled"},
        "fillRule": {**FILL_RULE, "rule": rule, "thisVariant": {k: rows[0][k] for k in ("minArrows", "maxArrows")}},
        "fallback": X["fallback"],
        "materials": [{"name": m[0], "baseColour": m[1], "roughness": m[2], "metalness": m[3] if len(m) > 3 else 0.0}
                      for m in style["materials"].values() if m[0] in d["check"]["materials"]],
        "vertexColours": {"attribute": B.COLOR_ATTR, "type": "BYTE_COLOR, face corner", "exportEncoding": "sRGB"},
        "qa": {"ok": d["qa"]["ok"], "issues": d["qa"]["issues"]},
        "exports": {"vertexColourFbx": {"path": B.rel(d["fbx"]), "sha256": B.sha256(d["fbx"]), "readBack": d["check"]},
                    "tracked": False},
        "previews": {"paths": d["previews"], "tracked": False,
                     "renderer": "Workbench, vertex colours (local preview, not Roblox rendering); " + X["worn"]},
        "notDone": ["UV map", "texture bake", "textured FBX", "icon", "upload", "Studio import", "wiring into characters or HUD "
                    "(slice 3e)", "arrow models for war or fire arrows in the quiver"],
        "notVerified": ["scale, orientation, pivot and offset in Studio", "vertex colours in Roblox",
                        X.get("rigOpen", "the real R15 rig (the torso box is approximate)"), X["fitOpen"], "readability at game distance",
                        *X.get("notVerified", [])],
    }
    path.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


# ---------------------------------------------------------------- main
def ids_of(people):
    return [aid for aid, q in SETS.items() if q["people"] == people]


def build_all(people):
    """All variants of one people in memory -> infos; checks QA and the shared body."""
    infos = {aid: build(aid)[2] for aid in ids_of(people)}
    bad = {aid: d["qa"]["issues"] for aid, d in infos.items() if not d["qa"]["ok"]}
    if bad:
        raise SystemExit(f"QA failed; nothing saved: {bad}")
    err, shared = check_shared(infos)
    if err:
        raise SystemExit("shared body: " + "; ".join(err))
    return infos, shared


def run(aid, infos, shared, hash_only):
    blend, spec = B.targets(aid)
    asset, handle, d = build(aid)
    if d["hash"] != infos[aid]["hash"] or d["bodyBytes"] != infos[aid]["bodyBytes"]:
        raise SystemExit(f"geometry is not deterministic: {d['hash']} != {infos[aid]['hash']}")
    if hash_only:
        want = json.loads(spec.read_text(encoding="utf-8"))
        if want["meshSha256"] != d["hash"] or want["sharedBody"]["bodySha256"] != shared["bodySha256"]:
            raise SystemExit(f"{aid}: mesh hash {d['hash']} or the body hash differs from the spec")
        print(f"HASH OK {aid} {d['hash']}")
        return
    C.print_qa_table([d["qa"]])
    me = handle.data
    d.update(blend=blend, shared=shared, verts=len(me.vertices))
    C.save_blend(blend)
    hits = C.scan_blend_for_absolute_paths(blend)
    if hits:
        blend.unlink()
        raise SystemExit("absolute paths in the .blend, file removed")
    with bpy.data.libraries.load(str(blend)) as (src, _):
        inside_file = (list(src.objects), list(src.meshes))
    if [n for n in inside_file[0] if not n.startswith("ROOT | ")] != [handle.name] or inside_file[1] != [me.name]:
        blend.unlink()
        raise SystemExit(f"the .blend holds more than the quiver, file removed: {inside_file}")
    d["previews"] = render(handle, REPO / f"assets/previews/{aid}", d["lo"], d["hi"], PEOPLE[SETS[aid]["people"]])
    d["fbx"] = REPO / f"assets/export/handoff/{aid}/{aid}.fbx"
    d["check"] = export_fbx(handle, d["fbx"], d["body"][0])
    write_spec(spec, aid, d)
    print(f"DONE {aid} tris={d['tris']}/{SETS[aid]['maxTris']} verts={d['verts']} hash={d['hash']}")
    print("FIT " + json.dumps(d["fit"]))
    print("READBACK " + json.dumps(d["check"]))


def main():
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_quiver_set.py --")
    ap.add_argument("--only", choices=sorted(SETS), action="append", help="asset id (default: all)")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--hash-only", action="store_true")
    ap.add_argument("--lineup", nargs="?", const="", metavar="FBX")
    ap.add_argument("--people", choices=sorted(PEOPLE), default="human", help="whose set --lineup shows")
    ap.add_argument("--sweep", action="store_true", help="print the elf clearance over depth and size, write nothing")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.force and not args.only:
        ap.error("--force needs --only <asset id>")
    if args.lineup is not None:
        lineup(args.lineup, args.people)
        return
    if args.sweep:
        sweep()
        return
    ids = args.only or list(SETS)
    if not args.hash_only and not args.force:
        there = [B.rel(p) for aid in ids for p in B.targets(aid) if p.exists()]
        if there:
            raise SystemExit(f"refusing to overwrite without --only <asset id> --force: {', '.join(there)}")
    for people in PEOPLE:
        mine = [aid for aid in ids if SETS[aid]["people"] == people]
        if mine:
            infos, shared = build_all(people)
            print("SHARED " + json.dumps(shared))
            for aid in mine:
                run(aid, infos, shared, args.hash_only)


if __name__ == "__main__":
    main()
