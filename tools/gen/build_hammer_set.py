"""Parametric one-handed hammer / mace / club generator (pilot: human warhammer, arsenal H12).

ONE framework, one parameter table (PARAMS) per weapon, one builder function per head family (BUILDERS).
Each weapon gets its own asset id, .blend, spec, maps, handoff FBXs, previews (+ one contact sheet) exactly like
the cleaver v3 / dagger set. No upload, no Studio, no src/ edits. Runs inside Blender's bundled Python only
(PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_hammer_set.py -- --only eldoria-weapon-hammer-human-warhammer-v1 [--force] [--single-bake]

Frames (as the dagger): build Y = length (HEAD at +Y, butt at -Y), build Z = head axis (hammer face / spike),
build X = flats, origin = centre of the hand grip. Predicted rendered = (x, z, -y): striking head on part-local
-Z, flats +/-X, head axis +/-Y, butt +Z. The export copy is turned pi about Blender Z; the FBX is then
(-x, z, y): head on raw +Z (asserted). Raw FBX Y = build Z: an ASYMMETRIC head (warhammer: face reaches
further on +Z than the back spike on -Z) passes the stock "raw max y > -(raw min y)" assert; SYMMETRIC heads
use the local wrapper fbx_asserts_local() below, which drops only that error and records it in the spec.

Grip convention (owner's wording, an INTERPRETATION, recorded in every spec): the hand-grip centre sits
GRIP_FROM_BUTT_STUDS (0.55 studs = 0.154 m) from the butt end along the haft. PR #99 grip data
(gripPitchDeg -70, gripPosZ 0.55) is not touched here.

Imports weapon_bake_lib.py (frozen: new materials are registered here, at import, into WL.MATERIALS) and,
unedited, bake_weapon_textures.py, export_weapon.py, export_vertex_colors.py.
Concept boards were not read (rule LS-5): procedural, own design.
"""

import argparse
import copy
import json
import math
import shutil
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402
import export_weapon as EW  # noqa: E402
import export_vertex_colors as VC  # noqa: E402
import bake_weapon_textures as BW  # noqa: E402
import weapon_bake_lib as WL  # noqa: E402
from weapon_bake_lib import interp, loft, lathe_ring_y, axis_ring, axis_frame  # noqa: E402

LIBRARY = EW.DEFAULT_SOURCE
LIBRARY_SHA256 = "8e823576fcd0143abf78ca83f6c467ecc29a9d4248cc663734a11c413d6ed0bc"
MAX_TRIS = 3000
STUD = C.STUD
GRIP_FROM_BUTT_STUDS = 0.55
GRIP_FROM_BUTT_M = round(GRIP_FROM_BUTT_STUDS * STUD, 4)  # 0.154 m
PROTECTED = [
    "assets/source/eldoria-weapon-longsword-v3.blend", EW.DEFAULT_SOURCE, "assets/specs/eldoria-weapon-longsword-v3.json",
    "assets/source/eldoria-weapon-cleaver-v3.blend", "assets/specs/eldoria-weapon-cleaver-v3.json",
    "tools/gen/export_weapon.py", "tools/gen/bake_weapon_textures.py", "tools/gen/build_longsword_v3.py",
    "tools/gen/export_vertex_colors.py", "tools/gen/render_weapon_icon.py", "tools/gen/common.py",
    "tools/gen/weapon_bake_lib.py", "tools/gen/build_cleaver_v3.py",
]

# what was actually run for this stage (kept honest; update by hand)
TEST_STATUS = {
    "mise run test:assets": "not runnable here (installed mise 2026.12.4 is older than the 2026.12.14 mise.toml requires)",
    "node --test tests/glb.test.mjs": "passed 5/5 on Node 20.17.0 (run in the hammer pilot session)",
    "node tools/assets.mjs doctor": "ran in the hammer pilot session: node v20.17.0, Blender 5.3.1, rojo 7.8.1 found",
    "assets prepare": "skipped (it would overwrite the textured previews; GLB path not used for this asset)",
}


# ---------------------------------------------------------------- materials (registered into the lib table here)
def scale_recipe(rc, k):
    """Scale metre-absolute radii by k and noise frequencies by 1/k (the lib recipes are cleaver-sized)."""
    rc = copy.deepcopy(rc)
    for key in ("softRadius", "aoDistance", "aoWide", "bumpDistance"):
        if key in rc:
            rc[key] = round(rc[key] * k, 5)
    for key in ("noiseScale", "hammerScale", "pitScale", "grainScale", "rustScale"):
        if key in rc:
            rc[key] = round(rc[key] / k, 3)
    if "streakScale" in rc:
        rc["streakScale"] = tuple(round(s / k, 3) for s in rc["streakScale"])
    return rc


RECIPE_K = 0.7  # hammer (~0.87 m) vs cleaver (1.25 m) feature scale
_steel = scale_recipe(WL.MATERIALS["Neutral | steel"]["recipe"], RECIPE_K)
_wood = scale_recipe(WL.MATERIALS["Ashlands | bone"]["recipe"], RECIPE_K)
_hide = scale_recipe(WL.MATERIALS["Ashlands | hide"]["recipe"], RECIPE_K)
_iron = scale_recipe(WL.MATERIALS["Ashlands | iron"]["recipe"], RECIPE_K)
_rustm = scale_recipe(WL.MATERIALS["Ashlands | rust"]["recipe"], RECIPE_K)


def _derive(src, /, **over):
    rc = copy.deepcopy(src)
    rc.update(over)
    return rc


# flat=True materials carry NO hammer/bump/grain/wrap: their normal map stays flat on flat faces (flat-texel check).
# The Voronoi scratch pattern of the library recipes is OFF (scratches=0) on all of them: it read as cobblestones on
# faces normal to Y. Wear variety comes from pits (colour/roughness only, no normal change), edge wear and mottle.
_PITS = dict(pits=True, pitScale=150.0, pitStrength=0.38, scratches=0.0)
NEW_MATERIALS = {
    "Hammer | steel": dict(metalness=1.0, bevel=0.0022, flat=True, recipe=_derive(
        _steel, base="#767A81", shade="#4E525A", edgeColour="#D0CEC6", cavityColour="#2A2C31", keyColour="#E6D8C2",
        key=0.08, rough=0.40, roughVar=0.14, edgeWear=0.85, softWear=0.22, mottle=0.60, broad=0.35, **_PITS)),
    "Hammer | dark steel": dict(metalness=1.0, bevel=0.0018, flat=True, recipe=_derive(
        _steel, base="#4A4E56", shade="#30333A", edgeColour="#9A9CA2", cavityColour="#1B1C20", keyColour="#B8B0A4",
        coolColour="#2A2E3A", key=0.06, rough=0.46, roughVar=0.12, edgeWear=0.7, mottle=0.6, broad=0.35, **_PITS)),
    "Hammer | silver": dict(metalness=1.0, bevel=0.0016, flat=True, recipe=_derive(
        _steel, base="#868B92", shade="#585D65", edgeColour="#D8DADC", cavityColour="#30333A", keyColour="#F2EAD8",
        key=0.10, rough=0.34, roughVar=0.10, edgeWear=0.7, mottle=0.4, **_PITS)),
    "Hammer | iron": dict(metalness=1.0, bevel=0.0026, flat=True, recipe=_derive(
        _iron, base="#4E4B49", shade="#2E2C2B", edgeColour="#9C968E", hammer=False, gradient=False, edgeWear=0.6,
        rustLo=0.50, rustHi=0.64, rustStrength=0.85, scratches=0.0)),
    "Hammer | rust iron": dict(metalness=1.0, bevel=0.0026, flat=True, recipe=_derive(
        _iron, base="#52463C", shade="#2C2622", edgeColour="#8E8070", hammer=False, gradient=False, edgeWear=0.5,
        rustLo=0.44, rustHi=0.64, rustStrength=0.9, rustCavity=1.0, rustColour="#5A3A24", rustColour2="#7E5A3A",
        scratches=0.0)),
    "Hammer | grave iron": dict(metalness=1.0, bevel=0.0026, flat=True, recipe=_derive(
        _iron, base="#605044", shade="#30292A", edgeColour="#98897A", hammer=False, gradient=False, edgeWear=0.5,
        rustLo=0.44, rustHi=0.64, rustStrength=0.85, rustCavity=1.0, rustColour="#684630", rustColour2="#8A6644",
        scratches=0.0)),
    "Hammer | gold": dict(metalness=1.0, bevel=0.0016, flat=False, recipe=_derive(
        _steel, base="#9C7B2C", shade="#5F4514", edgeColour="#D8B866", cavityColour="#2A1C08", keyColour="#F0D890",
        coolColour="#3A3020", key=0.10, rough=0.38, roughVar=0.12, edgeWear=0.7, mottle=0.5, **_PITS)),
    "Hammer | wood": dict(metalness=0.0, bevel=0.0020, flat=False, recipe=_derive(
        _wood, base="#5A3A1E", shade="#33200F", edgeColour="#8A6640", cavityColour="#1C1008", keyColour="#C79A62",
        coolColour="#2C2430", rough=0.72, streak=0.9, streakColour="#1E1007", streakScale=(130.0, 8.0, 130.0),
        grain=True, grainScale=70.0, bumpStrength=0.75, mottle=0.7)),
    "Hammer | oak": dict(metalness=0.0, bevel=0.0020, flat=False, recipe=_derive(
        _wood, base="#8C683A", shade="#4C3318", edgeColour="#B8905A", cavityColour="#24160A", keyColour="#E0B678",
        coolColour="#2C2830", rough=0.66, streak=0.8, streakColour="#3A220E", streakScale=(120.0, 8.0, 120.0),
        grain=True, grainScale=70.0, bumpStrength=0.7, mottle=0.65)),
    "Hammer | bone": dict(metalness=0.0, bevel=0.0020, flat=False, recipe=_derive(
        _wood, base="#AE9A58", shade="#5A4A26", edgeColour="#D2C28A", cavityColour="#2A200E", keyColour="#E8D8A0",
        rough=0.68, streak=0.9, streakColour="#4E3C1A", grain=True, bumpStrength=0.5, mottle=0.85)),
    "Hammer | rotwood": dict(metalness=0.0, bevel=0.0020, flat=False, recipe=_derive(
        _wood, base="#3C2C1E", shade="#1E140C", edgeColour="#6A5236", cavityColour="#0E0804", keyColour="#8A7050",
        coolColour="#26242A", rough=0.88, streak=0.9, streakColour="#120A04", streakScale=(110.0, 8.0, 110.0),
        grain=True, grainScale=60.0, bumpStrength=0.7, mottle=0.8)),
    "Hammer | leather": dict(metalness=0.0, bevel=0.0018, flat=False, recipe=_derive(
        _hide, base="#5A3A24", shade="#2A180B", edgeColour="#8A6440", cavityColour="#150B05", keyColour="#B98B58",
        coolColour="#2A222E", rough=0.78, wrapPitch=0.0115, wrapDark=0.75, wrapAxis="Y", bumpStrength=0.65)),
    "Hammer | hide": dict(metalness=0.0, bevel=0.0020, flat=False, recipe=_derive(
        _hide, base="#4A3322", shade="#20130A", edgeColour="#7A5A3A", cavityColour="#120A04", keyColour="#A07C54",
        coolColour="#2A222E", rough=0.85, wrapPitch=0.017, wrapDark=0.8, wrapAxis="Y", bumpStrength=0.8)),
    "Hammer | cloth": dict(metalness=0.0, bevel=0.0018, flat=False, recipe=_derive(
        _hide, base="#6A6050", shade="#2E281E", edgeColour="#948A74", cavityColour="#18140E", keyColour="#C8BCA0",
        coolColour="#2A2A30", rough=0.9, wrapPitch=0.0095, wrapDark=0.7, wrapAxis="Y", bumpStrength=0.55)),
    "Hammer | stone": dict(metalness=0.0, bevel=0.0030, flat=False, recipe=_derive(
        _rustm, base="#6F6B64", shade="#3E3A36", edgeColour="#A29D92", cavityColour="#1C1A18", keyColour="#CFC8B8",
        coolColour="#2C2E36", rough=0.9, hammerScale=60.0, grain=True, grainScale=45.0, bumpStrength=0.25,
        bumpDistance=0.0007, mottle=0.75, broad=0.55)),
}
NEW_MATERIALS["Hammer | flint"] = dict(metalness=0.0, bevel=0.0030, flat=False, recipe=_derive(
    NEW_MATERIALS["Hammer | stone"]["recipe"], base="#5C5A55", shade="#34322E", keyColour="#C0B8A8", bumpStrength=0.10,
    bumpDistance=0.0004, mottle=0.8))
WL.MATERIALS.update(NEW_MATERIALS)


# ---------------------------------------------------------------- parameter table
# Lengths along the haft are measured from the BUTT end (s, metres); the builders shift them so that the hand-grip
# centre (GRIP_FROM_BUTT_M from the butt) is build y = 0. Material names are given per part (strings).
HUMAN_POMMEL = dict(sides=16, xscale=0.92, mat="Hammer | steel",
                    profile=((0.0, 0.0), (0.0128, 0.0026), (0.0218, 0.0098), (0.0278, 0.0192), (0.0295, 0.0282),
                             (0.0278, 0.0375), (0.0225, 0.0459), (0.0178, 0.0504)))
HUMAN_GRIP = dict(s0=0.0505, s1=0.2575, sides=8, xscale=0.90, mat="Hammer | leather", ferrule_mat="Hammer | dark steel",
                  profile=((0.0, 0.0160), (0.014, 0.0200), (0.055, 0.0225), (0.105, 0.0238), (0.150, 0.0225),
                           (0.185, 0.0205), (0.207, 0.0180)),
                  ferrules=((0.0505, 0.060), (0.2485, 0.2575)), cords=(0.100, 0.130, 0.170))

PARAMS = {
    "eldoria-weapon-hammer-human-warhammer-v1": dict(
        name="Human warhammer", arsenalId="H12", arsenalLengthStuds=3.50, total=0.868,
        builder="warhammer", symmetricHead=False, cy=0.750,
        mats=("Hammer | steel", "Hammer | dark steel", "Hammer | wood", "Hammer | leather"),
        pommel=HUMAN_POMMEL, grip=HUMAN_GRIP,
        haft=dict(s0=0.2545, s1=0.78, sides=8, mat="Hammer | wood",
                  profile=((0.2545, 0.0185), (0.34, 0.0195), (0.46, 0.0188), (0.58, 0.0195), (0.66, 0.0205),
                           (0.78, 0.0215))),
        langets=dict(angles=(0.0, 90.0, 180.0, 270.0), mat="Hammer | dark steel", rivet=(0.0045, 0.0030),
                     profile=((0.660, 0.0115, 0.0034), (0.605, 0.0115, 0.0034), (0.545, 0.0105, 0.0033),
                              (0.505, 0.0082, 0.0031), (0.482, 0.0048, 0.0029), (0.465, 0.0012, 0.0027)),
                     rivets=(0.625, 0.560)),
        collars=(dict(mat="Hammer | dark steel", sides=10, xscale=1.0,
                      profile=((0.0240, 0.630), (0.0262, 0.640), (0.0278, 0.650), (0.0322, 0.654), (0.0325, 0.663),
                               (0.0282, 0.667), (0.0282, 0.681), (0.0318, 0.685), (0.0318, 0.695), (0.0282, 0.6995))),
                 dict(mat="Hammer | dark steel", sides=10, xscale=1.0,
                      profile=((0.0205, 0.7955), (0.0225, 0.8035), (0.0225, 0.809), (0.0185, 0.8125)))),
        head=dict(
            core=((0.6954, 0.0306, 0.0370, 0.0050), (0.7051, 0.0380, 0.0440, 0.0058), (0.750, 0.0390, 0.0449, 0.0058),
                  (0.7962, 0.0380, 0.0440, 0.0058), (0.8053, 0.0306, 0.0370, 0.0050)),  # (s, hx, hz, chamfer)
            hammer=((0.033, 0.0351), (0.055, 0.0335), (0.075, 0.0351), (0.0975, 0.0384), (0.1268, 0.0410),
                    (0.1294, 0.0410), (0.1352, 0.0348)),
            hammer_ch=0.0058,
            spike=((-0.028, 0.0340, 0.0340), (-0.052, 0.0275, 0.0278), (-0.073, 0.0210, 0.0210),
                   (-0.091, 0.0150, 0.0148), (-0.106, 0.0098, 0.0095), (-0.118, 0.0055, 0.0052)),
            spike_tip=-0.130, spike_droop=0.020,
            plates=dict(rings=((0.0382, 0.0390, 0.0312, 0.0045), (0.0420, 0.0390, 0.0312, 0.0045),
                               (0.0440, 0.0352, 0.0274, 0.0036)), rivet=(0.0046, 0.0030),
                        rivets=((0.0247, 0.0163), (0.0247, -0.0163), (-0.0247, 0.0163), (-0.0247, -0.0163))),
            top=dict(sides=12, mat="Hammer | steel",
                     profile=((0.0165, 0.800), (0.0150, 0.812), (0.0120, 0.8255), (0.0082, 0.840), (0.0044, 0.8545),
                              (0.0, 0.868)))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-hammer-dwarf-greathammer-v1": dict(
        name="Dwarf greathammer", arsenalId="D11", arsenalLengthStuds=3.60, total=0.924,
        builder="greathammer", symmetricHead=True, cy=0.830,
        mats=("Hammer | dark steel", "Hammer | gold", "Hammer | wood", "Hammer | leather"),
        pommel=dict(sides=16, xscale=1.0, mat="Hammer | dark steel",
                    profile=((0.0, 0.0), (0.0150, 0.003), (0.0250, 0.011), (0.0310, 0.021), (0.0320, 0.031),
                             (0.0300, 0.041), (0.0245, 0.050), (0.0185, 0.0555))),
        grip=dict(s0=0.056, s1=0.252, sides=8, xscale=0.92, mat="Hammer | leather", ferrule_mat="Hammer | gold",
                  profile=((0.0, 0.0200), (0.014, 0.0235), (0.05, 0.0255), (0.098, 0.0262), (0.14, 0.0255),
                           (0.175, 0.0238), (0.196, 0.0215)),
                  ferrules=((0.056, 0.0675), (0.2415, 0.252)), cords=()),
        haft=dict(s0=0.248, s1=0.900, sides=8, mat="Hammer | wood",
                  profile=((0.248, 0.0220), (0.40, 0.0235), (0.56, 0.0240), (0.70, 0.0245), (0.90, 0.0250))),
        collars=(dict(mat="Hammer | gold", sides=12, xscale=1.0,
                      profile=((0.0270, 0.7350), (0.0300, 0.7400), (0.0300, 0.7480), (0.0270, 0.7530))),
                 dict(mat="Hammer | gold", sides=12, xscale=1.0,
                      profile=((0.0295, 0.768), (0.0345, 0.776), (0.0345, 0.7865), (0.0335, 0.792))),
                 dict(mat="Hammer | gold", sides=12, xscale=1.0,
                      profile=((0.0335, 0.868), (0.0345, 0.876), (0.0345, 0.886), (0.0295, 0.892))),
                 dict(mat="Hammer | gold", sides=12, xscale=1.0,
                      profile=((0.0285, 0.888), (0.0240, 0.8985), (0.0150, 0.9115), (0.0, 0.924)))),
        head=dict(
            block=((0.0, 0.0400, 0.0420), (0.050, 0.0395, 0.0415), (0.085, 0.0440, 0.0460), (0.108, 0.0525, 0.0525),
                   (0.1135, 0.0525, 0.0525), (0.1175, 0.0440, 0.0440)),  # (|z|, hx, hy), mirrored in z
            ch=0.0065, bands=(0.098,), band_bulge=0.0045,
            glyphs=((-0.058, "fehu"), (0.0, "algiz"), (0.058, "uruz")), glyph_size=0.026, glyph_w=0.0050,
            glyph_h=0.0030, border=True),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-hammer-orc-maul-v1": dict(
        name="Orc maul", arsenalId="O12", arsenalLengthStuds=3.80, total=0.924,
        builder="maul", symmetricHead=False, cy=0.790,
        mats=("Hammer | iron", "Hammer | wood", "Hammer | hide"),
        pommel=dict(sides=10, xscale=1.0, mat="Hammer | hide", smooth=True, jit=0.05,
                    profile=((0.0, 0.0), (0.012, 0.004), (0.024, 0.012), (0.029, 0.024), (0.025, 0.036),
                             (0.0215, 0.044))),
        grip=dict(s0=0.040, s1=0.268, sides=8, xscale=0.95, mat="Hammer | hide", ferrules=(),
                  profile=((0.0, 0.0215), (0.02, 0.0255), (0.06, 0.0235), (0.10, 0.0275), (0.16, 0.0255),
                           (0.20, 0.0285), (0.228, 0.0235)), cords=(0.075, 0.120, 0.170, 0.215)),
        haft=dict(s0=0.262, s1=0.924, sides=8, mat="Hammer | wood", jit=0.04, cap_top=True,
                  profile=((0.262, 0.0225), (0.36, 0.0260), (0.46, 0.0235), (0.58, 0.0275), (0.68, 0.0255),
                           (0.78, 0.0290), (0.88, 0.0295), (0.905, 0.0270), (0.924, 0.0150)),
                  bend=((0.262, 0.0), (0.40, 0.006), (0.55, -0.007), (0.70, 0.005), (0.78, 0.0), (0.924, 0.0))),
        collars=(dict(mat="Hammer | hide", sides=8, xscale=1.0, smooth=True,
                      profile=((0.0295, 0.700), (0.0345, 0.706), (0.0345, 0.722), (0.0300, 0.728))),
                 dict(mat="Hammer | hide", sides=8, xscale=1.0, smooth=True,
                      profile=((0.0300, 0.857), (0.0355, 0.863), (0.0355, 0.879), (0.0310, 0.887)))),
        head=dict(
            rings=((-0.122, 0.045, 0.048, 0.003, 0.0), (-0.115, 0.057, 0.061, 0.002, 0.002),
                   (-0.062, 0.0615, 0.064, -0.002, 0.001), (0.0, 0.060, 0.0625, 0.0, 0.0),
                   (0.060, 0.0625, 0.067, 0.003, -0.002), (0.116, 0.058, 0.061, 0.0, 0.002),
                   (0.1255, 0.047, 0.050, 0.0, 0.0)),
            ch=0.008, bands=(-0.088, 0.020, 0.092), band_w=0.0105, band_bulge=0.0050, nails=True),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-hammer-goblin-clubhammer-v1": dict(
        name="Goblin clubhammer", arsenalId="G09", arsenalLengthStuds=2.50, total=0.700,
        builder="clubhammer", symmetricHead=False, cy=0.600,
        mats=("Hammer | flint", "Hammer | wood", "Hammer | hide", "Hammer | iron"),
        grip=dict(s0=0.025, s1=0.283, sides=8, xscale=0.95, mat="Hammer | hide", ferrules=(),
                  profile=((0.0, 0.0185), (0.02, 0.0225), (0.10, 0.0215), (0.20, 0.0230), (0.258, 0.0185)),
                  cords=(0.06, 0.095, 0.13, 0.17, 0.21)),
        haft=dict(s0=0.0, s1=0.700, sides=7, mat="Hammer | wood", jit=0.05, cap_top=True, cap_bottom=True,
                  profile=((0.0, 0.0145), (0.02, 0.0170), (0.27, 0.0235), (0.40, 0.0225), (0.52, 0.0225), (0.64, 0.0215),
                           (0.68, 0.0175), (0.700, 0.0100)),
                  bend=((0.0, 0.0), (0.27, 0.0), (0.34, 0.010), (0.42, 0.020), (0.50, 0.012), (0.60, 0.0),
                        (0.66, -0.003), (0.700, 0.0))),
        collars=(),
        head=dict(
            rings=((-0.060, 0.010), (-0.046, 0.036), (-0.020, 0.050), (0.010, 0.052), (0.040, 0.046), (0.060, 0.034),
                   (0.066, 0.012)),
            jag=(1.0, 0.84, 1.12, 0.90, 1.08, 0.80, 1.10, 0.88, 1.0), band_z=(-0.012, 0.026), band_bulge=0.0045,
            shards=((0.046, 0.022, 0.012, 1.0, 0.35, 0.1, 0.0105, 0.058),
                    (-0.044, 0.014, -0.006, -1.0, 0.4, -0.1, 0.0100, 0.050),
                    (0.010, 0.050, 0.030, 0.1, 1.0, 0.5, 0.0095, 0.048),
                    (-0.010, -0.044, -0.020, 0.2, -1.0, -0.3, 0.0090, 0.040),
                    (0.030, -0.046, 0.040, 0.3, -1.0, 0.4, 0.0125, 0.030),
                    (-0.034, 0.040, -0.030, -0.3, 1.0, -0.4, 0.0115, 0.028)),
            plate=dict(x=0.046, hy=0.026, hz=0.028, t=0.0160)),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-hammer-bandit-mace-v1": dict(
        name="Bandit mace", arsenalId="B08", arsenalLengthStuds=3.00, total=0.840,
        builder="studclub", symmetricHead=True, cy=0.740,
        mats=("Hammer | rust iron", "Hammer | wood", "Hammer | cloth"),
        pommel=dict(sides=10, xscale=1.0, mat="Hammer | rust iron",
                    profile=((0.0, 0.0), (0.0115, 0.003), (0.0190, 0.010), (0.0200, 0.020), (0.0170, 0.030))),
        grip=dict(s0=0.032, s1=0.276, sides=8, xscale=0.92, mat="Hammer | cloth", ferrules=(),
                  profile=((0.0, 0.0160), (0.015, 0.0190), (0.07, 0.0200), (0.13, 0.0205), (0.19, 0.0198),
                           (0.225, 0.0185), (0.244, 0.0160)), cords=(0.085, 0.115, 0.150, 0.185, 0.215)),
        haft=dict(s0=0.268, s1=0.665, sides=8, mat="Hammer | wood",
                  profile=((0.268, 0.0178), (0.40, 0.0185), (0.52, 0.0182), (0.665, 0.0195))),
        collars=(dict(mat="Hammer | rust iron", sides=10, xscale=1.0,
                      profile=((0.0195, 0.615), (0.0235, 0.623), (0.0235, 0.635), (0.0205, 0.643))),),
        head=dict(
            body=dict(sides=10, mat="Hammer | wood", jit=0.05,
                      profile=((0.020, 0.640), (0.031, 0.652), (0.041, 0.672), (0.047, 0.702), (0.051, 0.735),
                               (0.0525, 0.770), (0.050, 0.806))),
            dent=(0.0035, 0.0030), cap=dict(mat="Hammer | rust iron", sides=10,
                                            profile=((0.0555, 0.798), (0.0585, 0.808), (0.0585, 0.826), (0.0520, 0.840))),
            hoops=(0.668, 0.782), stud_rows=((0.682, 5, 0.0), (0.716, 6, 30.0), (0.758, 5, 14.0)),
            stud=(0.0078, 0.0110), nail=dict(s=0.742, z=0.006, half=0.066, r=0.0050, head_r=0.0115)),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-hammer-elf-oakmace-v1": dict(
        name="Elf oak mace", arsenalId="E11", arsenalLengthStuds=3.10, total=0.868,
        builder="bud", symmetricHead=True, cy=0.740,
        mats=("Hammer | oak", "Hammer | silver", "Hammer | leather"),
        pommel=dict(sides=8, xscale=1.0, mat="Hammer | silver",
                    profile=((0.0, 0.0), (0.0120, 0.002), (0.0215, 0.008), (0.0235, 0.020), (0.0215, 0.032),
                             (0.0160, 0.040))),
        grip=dict(s0=0.042, s1=0.266, sides=8, xscale=0.92, mat="Hammer | leather", ferrule_mat="Hammer | silver",
                  profile=((0.0, 0.0135), (0.014, 0.0160), (0.06, 0.0170), (0.11, 0.0178), (0.16, 0.0170),
                           (0.20, 0.0155), (0.224, 0.0138)),
                  ferrules=((0.042, 0.062), (0.2475, 0.266)), cords=()),
        haft=dict(s0=0.262, s1=0.700, sides=8, mat="Hammer | oak",
                  profile=((0.262, 0.0148), (0.40, 0.0153), (0.55, 0.0158), (0.70, 0.0168)),
                  bend=((0.262, 0.0), (0.34, 0.006), (0.50, 0.016), (0.62, 0.010), (0.70, 0.0))),
        collars=(dict(mat="Hammer | silver", sides=8, xscale=1.0,
                      profile=((0.0235, 0.672), (0.0275, 0.678), (0.0275, 0.692), (0.0240, 0.696))),
                 dict(mat="Hammer | silver", sides=12, xscale=1.0,
                      profile=((0.0240, 0.830), (0.0268, 0.835), (0.0268, 0.845), (0.0225, 0.850)))),
        head=dict(
            body=dict(sides=12, mat="Hammer | oak", smooth=True,
                      profile=((0.020, 0.672), (0.031, 0.684), (0.041, 0.700), (0.0465, 0.722), (0.0480, 0.746),
                               (0.0450, 0.772), (0.0385, 0.796), (0.0295, 0.818), (0.0205, 0.834), (0.0155, 0.842))),
            ribs=dict(angles=(0.0, 60.0, 120.0, 180.0, 240.0, 300.0), mat="Hammer | oak",
                      long=(0.688, 0.826, 0.0150), short=(0.688, 0.790, 0.0125), h=0.0105, twist=32.0),
            top=dict(sides=8, mat="Hammer | silver",
                     profile=((0.0140, 0.846), (0.0100, 0.853), (0.0055, 0.860), (0.0, 0.868)))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-hammer-undead-gravemaul-v1": dict(
        name="Undead gravemaul", arsenalId="U07", arsenalLengthStuds=3.80, total=0.924,
        builder="gravemaul", symmetricHead=False, cy=0.790,
        mats=("Hammer | stone", "Hammer | bone", "Hammer | cloth", "Hammer | grave iron", "Hammer | rotwood"),
        pommel=dict(sides=10, xscale=1.0, mat="Hammer | bone", smooth=True,
                    profile=((0.0, 0.0), (0.012, 0.003), (0.0205, 0.012), (0.0215, 0.024), (0.0170, 0.036),
                             (0.0145, 0.042))),
        grip=dict(s0=0.044, s1=0.264, sides=8, xscale=0.92, mat="Hammer | cloth", ferrules=(),
                  profile=((0.0, 0.0150), (0.014, 0.0180), (0.06, 0.0192), (0.12, 0.0198), (0.18, 0.0190),
                           (0.20, 0.0170), (0.22, 0.0150)), cords=(0.07, 0.11, 0.15, 0.19)),
        haft=dict(s0=0.26, s1=0.924, sides=8, mat="Hammer | bone", jit=0.03, cap_top=True,
                  profile=((0.26, 0.0185), (0.40, 0.0215), (0.52, 0.0195), (0.66, 0.0225), (0.78, 0.0210),
                           (0.88, 0.0215), (0.905, 0.0190), (0.924, 0.0110)),
                  bend=((0.26, 0.0), (0.40, 0.008), (0.55, -0.006), (0.70, 0.007), (0.78, 0.0), (0.924, 0.0))),
        collars=(),
        head=dict(
            left=((-0.112, 0.034, 0.040), (-0.106, 0.046, 0.054), (-0.050, 0.052, 0.058), (-0.004, 0.050, 0.056)),
            right=((0.004, 0.051, 0.057), (0.050, 0.054, 0.060), (0.114, 0.049, 0.055), (0.120, 0.036, 0.042)),
            right_off=(0.004, -0.004), ch=0.007, band_z=(-0.075, -0.030, 0.040, 0.085), band_bulge=0.0045,
            iron_band_z=0.100, plate=dict(x=-0.052, hy=0.030, hz=0.038, t=0.0045),
            chips=(("L", 1, 1, 0.012), ("L", 2, 5, 0.010), ("R", 1, 2, 0.012), ("R", 2, 6, 0.011), ("R", 3, 4, 0.010),
                   ("L", 0, 3, 0.008)),
            rot=((0.36, 0.47), (0.64, 0.72), (0.80, 0.865)),
            hooks=(((0.022, -0.056, 0.062), (0.1, -1.0, 0.25), (0.0, 0.1, 1.0), 0.0150, 0.075),
                   ((-0.020, -0.057, -0.046), (-0.1, -1.0, -0.35), (0.0, -0.1, -1.0), 0.0165, 0.080),
                   ((0.010, 0.057, 0.085), (0.1, 1.0, 0.3), (0.0, 0.2, 1.0), 0.0130, 0.060)),
            ring=dict(c=(0.0, -0.075, 0.100), R=0.021, r=0.0036)),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-hammer-human-flangedmace-v1": dict(
        name="Human flanged mace", arsenalId="H11", arsenalLengthStuds=3.20, total=0.896,
        builder="flanged", symmetricHead=True, cy=0.725,
        mats=("Hammer | steel", "Hammer | dark steel", "Hammer | wood", "Hammer | leather"),
        pommel=HUMAN_POMMEL, grip=HUMAN_GRIP,
        haft=dict(s0=0.2545, s1=0.70, sides=8, mat="Hammer | wood",
                  profile=((0.2545, 0.0185), (0.34, 0.0195), (0.46, 0.0188), (0.58, 0.0195), (0.66, 0.0205),
                           (0.70, 0.0210))),
        langets=dict(angles=(0.0, 90.0, 180.0, 270.0), mat="Hammer | dark steel", rivet=(0.0042, 0.0028),
                     profile=((0.650, 0.0105, 0.0032), (0.600, 0.0105, 0.0032), (0.570, 0.0085, 0.0030),
                              (0.552, 0.0045, 0.0028), (0.540, 0.0010, 0.0025)), rivets=(0.610,)),
        collars=(dict(mat="Hammer | dark steel", sides=10, xscale=1.0,
                      profile=((0.0205, 0.625), (0.0245, 0.635), (0.0262, 0.645), (0.0300, 0.650), (0.0300, 0.658),
                               (0.0262, 0.662))),),
        head=dict(
            body=dict(sides=14, mat="Hammer | steel", jit=0.0, smooth=False,
                      profile=((0.0200, 0.652), (0.0300, 0.662), (0.0385, 0.676), (0.0430, 0.700), (0.0435, 0.730),
                               (0.0405, 0.756), (0.0330, 0.778), (0.0220, 0.792), (0.0120, 0.798))),
            flange_angles=tuple(i * 360.0 / 7 for i in range(7)), flange_mat="Hammer | steel", flange_ch=0.0018,
            flange=((0.662, 0.030, 0.042, 0.0042), (0.672, 0.034, 0.060, 0.0050), (0.700, 0.039, 0.074, 0.0054),
                    (0.730, 0.040, 0.080, 0.0055), (0.758, 0.038, 0.072, 0.0052), (0.780, 0.030, 0.054, 0.0046),
                    (0.792, 0.024, 0.040, 0.0040)),
            top=dict(sides=12, mat="Hammer | steel",
                     profile=((0.0150, 0.796), (0.0125, 0.815), (0.0095, 0.840), (0.0055, 0.870), (0.0, 0.896))),
            socket_rivets=(0.640,)),
        icon=dict(spin=90.0, tilt=38.0),
    ),
}


def asset_id_ok(aid):
    if aid not in PARAMS:
        raise SystemExit(f"unknown id {aid!r}; known: {sorted(PARAMS)}")


# ---------------------------------------------------------------- geometry helpers
def oct_pts(hx, hh, ch):
    """Chamfered rectangle (8 points), counter-clockwise in (a, b)."""
    ch = max(0.0, min(ch, 0.48 * min(hx, hh)))
    return [(hx - ch, -hh), (hx, -hh + ch), (hx, hh - ch), (hx - ch, hh),
            (-hx + ch, hh), (-hx, hh - ch), (-hx, -hh + ch), (-hx + ch, -hh)]


def ring_xz(y, hx, hz, ch, cx=0.0, cz=0.0):
    return [Vector((cx + a, y, cz + b)) for a, b in oct_pts(hx, hz, ch)]


def ring_xy(z, hx, hy, ch, cx=0.0, cy=0.0):
    return [Vector((cx + a, cy + b, z)) for a, b in oct_pts(hx, hy, ch)]


def ring_yz(x, hy, hz, ch, cy=0.0, cz=0.0):
    return [Vector((x, cy + a, cz + b)) for a, b in oct_pts(hy, hz, ch)]


def ring_ridge(z, hx, hy, ch, rw, rg, cx=0.0, cy=0.0):
    """Chamfered rectangle with a raised central ridge (fuller crest) on both +-Y faces (14 points)."""
    ch = max(0.0, min(ch, 0.48 * min(hx, hy)))
    rw = min(rw, hx - ch - 0.0005)
    pts = [(hx - ch, -hy), (hx, -hy + ch), (hx, hy - ch), (hx - ch, hy), (rw, hy), (0.0, hy + rg), (-rw, hy),
           (-hx + ch, hy), (-hx, hy - ch), (-hx, -hy + ch), (-hx + ch, -hy), (-rw, -hy), (0.0, -hy - rg), (rw, -hy)]
    return [Vector((cx + a, cy + b, z)) for a, b in pts]


def oval(ring, xs):
    return [Vector((v.x * xs, v.y, v.z)) for v in ring]


class Ctx:
    def __init__(self, bm, shift, mats):
        self.bm, self.shift, self.mats = bm, shift, list(mats)

    def Y(self, s):
        return s + self.shift

    def m(self, name):
        return self.mats.index(name)


def lathe(ctx, prof, sides, xs, mat, start=22.5, smooth=False, caps=(False, False), jit=0.0, seed=0, off=None):
    """Lathe around the build Y axis. prof = ((radius, s), ...); radius 0 = apex. off(s) -> (dx, dz) bends the part."""
    rings = []
    for i, (r, s) in enumerate(prof):
        ox, oz = off(s) if off else (0.0, 0.0)
        if r <= 0:
            rings.append([Vector((ox, ctx.Y(s), oz))])
            continue
        pts = []
        for k in range(sides):
            a = math.radians(start) + 2 * math.pi * k / sides
            rr = r * (1.0 + jit * math.sin(2.7 * k + 1.9 * i + seed)) if jit else r
            pts.append(Vector((ox + rr * math.cos(a) * xs, ctx.Y(s), oz + rr * math.sin(a))))
        rings.append(pts)
    loft(ctx.bm, rings, ctx.m(mat), smooth=smooth, caps=caps)


def add_rivet(ctx, base, direction, r, h, mat, sides=5):
    """Small domed rivet head standing on a surface point."""
    rings = [axis_ring(base, direction, -0.0004, r, sides, 18.0), axis_ring(base, direction, h * 0.55, r * 0.74, sides, 18.0),
             axis_ring(base, direction, h, 0.0, sides)]
    loft(ctx.bm, rings, ctx.m(mat), caps=(False, False))


def add_spike(ctx, base, direction, r, h, mat, sides=5):
    rings = [axis_ring(base, direction, -0.003, r, sides, 10.0), axis_ring(base, direction, h * 0.45, r * 0.55, sides, 10.0),
             axis_ring(base, direction, h, 0.0, sides)]
    loft(ctx.bm, rings, ctx.m(mat), caps=(False, False))


def add_strip(ctx, theta_deg, prof, haft_apothem, mat, ch=0.0016):
    """Steel langet strip along the haft at angle theta (0 = +X, 90 = +Z): prof = ((s, halfwidth, thickness), ...)."""
    th = math.radians(theta_deg)
    u = Vector((math.cos(th), 0.0, math.sin(th)))
    v = Vector((-math.sin(th), 0.0, math.cos(th)))
    rings = []
    for s, w, t in prof:
        rin = haft_apothem(s) - 0.0026
        rout = haft_apothem(s) + t
        c = min(ch, 0.5 * w, 0.8 * t)
        pts = [(rin, -w), (rin, w), (rout - c, w), (rout, w - c), (rout, -w + c), (rout - c, -w)]
        rings.append([Vector((0.0, ctx.Y(s), 0.0)) + u * a + v * b for a, b in pts])
    loft(ctx.bm, rings, ctx.m(mat), caps=(False, True))
    return u


def flange(ctx, mat, theta_deg, prof, ch):
    """Radial fin around the head axis: prof = ((s, r_in, r_out, half_thickness), ...); outline = r_out(s)."""
    th = math.radians(theta_deg)
    u = Vector((math.cos(th), 0.0, math.sin(th)))
    v = Vector((-math.sin(th), 0.0, math.cos(th)))
    rings = []
    for s, rin, rout, w in prof:
        c = min(ch, 0.8 * w, 0.45 * max(rout - rin, 0.001))
        pts = [(rin, -w), (rin, w), (rout - c, w), (rout, w - c), (rout, -w + c), (rout - c, -w)]
        rings.append([Vector((0.0, ctx.Y(s), 0.0)) + u * a + v * b for a, b in pts])
    loft(ctx.bm, rings, ctx.m(mat), caps=(True, True))


def table_at(tbl, z, col):
    """Piecewise-linear value of column `col` of a table keyed by column 0 (|z|)."""
    return interp([(r[0], r[col]) for r in tbl], abs(z))


GLYPHS = {  # strokes in a [-1, 1] box, (a, b) = (along head axis, along haft)
    "fehu": (((0.0, -1.0), (0.0, 1.0)), ((0.0, 0.25), (0.8, 0.95)), ((0.0, -0.35), (0.8, 0.3))),
    "uruz": (((-0.5, -1.0), (-0.5, 1.0)), ((-0.5, 1.0), (0.5, 0.4)), ((0.5, 0.4), (0.5, -1.0))),
    "algiz": (((0.0, -1.0), (0.0, 1.0)), ((0.0, 0.1), (-0.7, 1.0)), ((0.0, 0.1), (0.7, 1.0))),
    "thurs": (((-0.4, -1.0), (-0.4, 1.0)), ((-0.4, 0.5), (0.5, 0.0)), ((0.5, 0.0), (-0.4, -0.5))),
}


def bar(ctx, mat, x_base, side, p0, p1, w, h):
    """Raised bar on a +-X face from p0 to p1 given as (z, y_absolute); base plane x_base, top inset."""
    dz, dy = p1[0] - p0[0], p1[1] - p0[1]
    ln = math.hypot(dz, dy)
    dz, dy = dz / ln, dy / ln
    nz, ny = -dy, dz
    e = w / 2

    def corners(sc, grow):
        a = (p0[0] - dz * e * grow, p0[1] - dy * e * grow)
        b = (p1[0] + dz * e * grow, p1[1] + dy * e * grow)
        hw = e * sc
        return [(a[0] + nz * hw, a[1] + ny * hw), (b[0] + nz * hw, b[1] + ny * hw),
                (b[0] - nz * hw, b[1] - ny * hw), (a[0] - nz * hw, a[1] - ny * hw)]

    r0 = [Vector((x_base, y, z)) for z, y in corners(1.0, 1.0)]
    r1 = [Vector((x_base + side * h, y, z)) for z, y in corners(0.62, 0.6)]
    loft(ctx.bm, [r0, r1], ctx.m(mat), caps=(False, True))


def slab(ctx, mat, back, front, inner=0.55):
    """Plate: side walls between two rings, front face = annulus + inner cap (welded), so the big flat face has interior
    triangles far from the rim (the flat-texel check needs them). back/front are same-length rings."""
    bm = ctx.bm
    vb = [bm.verts.new(p) for p in back]
    vf = [bm.verts.new(p) for p in front]
    cen = sum(front, Vector()) / len(front)
    vi = [bm.verts.new(cen + (p - cen) * inner) for p in front]
    n = len(back)
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces.append(bm.faces.new((vb[i], vb[j], vf[j], vf[i])))
        faces.append(bm.faces.new((vf[i], vf[j], vi[j], vi[i])))
    faces.append(bm.faces.new(list(reversed(vi))))
    for f in faces:
        f.material_index = ctx.m(mat)
        f.smooth = False
    bmesh.ops.recalc_face_normals(bm, faces=faces)


def bend_fn(tbl):
    return (lambda s: (interp(tbl, s), 0.0)) if tbl else None


# ---------------------------------------------------------------- builders (one per head family)
def build_common_haft(ctx, P):
    """Pommel, grip (+ferrules, cords), haft, langets, collars: shared by the haft-and-head weapons."""
    pm = P.get("pommel")
    if pm:
        lathe(ctx, pm["profile"], pm["sides"], pm["xscale"], pm["mat"], start=15.0, smooth=pm.get("smooth", False),
              caps=(False, True), jit=pm.get("jit", 0.0), seed=1)
    g = P["grip"]
    gr = []
    for dy, r in g["profile"]:
        gr.append(oval(lathe_ring_y(r, ctx.Y(g["s0"] + dy), g["sides"], 22.5), g["xscale"]))
    loft(ctx.bm, gr, ctx.m(g["mat"]), smooth=True, caps=(True, True))
    for a, b in g["ferrules"]:
        ys = [a, (a + b) / 2, b]
        loft(ctx.bm, [oval(lathe_ring_y(interp(g["profile"], y - g["s0"]) + (0.0013 if i == 1 else 0.0004),
                                        ctx.Y(y), g["sides"], 22.5), g["xscale"]) for i, y in enumerate(ys)],
             ctx.m(g["ferrule_mat"]), caps=(False, False))
    for cs in g.get("cords", ()):  # raised wrap cords
        ys = [cs - 0.0032, cs, cs + 0.0032]
        loft(ctx.bm, [oval(lathe_ring_y(interp(g["profile"], y - g["s0"]) + (0.0016 if i == 1 else 0.0003),
                                        ctx.Y(y), g["sides"], 22.5), g["xscale"]) for i, y in enumerate(ys)],
             ctx.m(g["mat"]), smooth=True, caps=(False, False))
    h = P["haft"]
    off = bend_fn(h.get("bend"))
    lathe(ctx, [(r_, s_) for s_, r_ in h["profile"]], h["sides"], 1.0, h["mat"], start=22.5, smooth=True,
          caps=(h.get("cap_bottom", False), h.get("cap_top", False)),
          jit=h.get("jit", 0.0), seed=3, off=off)
    ap = lambda s: interp(h["profile"], s) * math.cos(math.pi / h["sides"])  # noqa: E731
    lg = P.get("langets")
    if lg:
        for ang in lg["angles"]:
            u = add_strip(ctx, ang, lg["profile"], ap, lg["mat"])
            for rs in lg["rivets"]:
                base = Vector((0.0, ctx.Y(rs), 0.0)) + u * (
                    ap(rs) + interp([(s, t) for s, _w, t in sorted(lg["profile"])], rs) - 0.0002)
                add_rivet(ctx, base, u, lg["rivet"][0], lg["rivet"][1], lg["mat"])
    for c in P.get("collars", ()):
        lathe(ctx, c["profile"], c["sides"], c["xscale"], c["mat"], start=18.0, smooth=c.get("smooth", False))


def build_warhammer(ctx, P):
    build_common_haft(ctx, P)
    steel, dark = ctx.m("Hammer | steel"), ctx.m("Hammer | dark steel")
    hd = P["head"]
    cy = ctx.Y(P["cy"])
    loft(ctx.bm, [ring_xz(ctx.Y(s), hx, hz, ch) for s, hx, hz, ch in hd["core"]], steel)
    ch = hd["hammer_ch"]
    loft(ctx.bm, [ring_xy(z, a, a, ch, cy=cy) for z, a in hd["hammer"]], steel, caps=(False, True))
    z0 = hd["spike"][0][0]
    zt = hd["spike_tip"]

    def sy(z):
        t = min(1.0, max(0.0, (z0 - z) / (z0 - zt)))
        return cy - hd["spike_droop"] * t ** 1.8

    rings = [ring_ridge(z, hx, hy, 0.0045, 0.38 * hx, 0.16 * hy, cy=sy(z)) for z, hx, hy in hd["spike"]]
    loft(ctx.bm, rings + [[Vector((0.0, sy(zt), zt))]], steel, caps=(False, False))
    pl = hd["plates"]
    for side in (1, -1):
        loft(ctx.bm, [ring_yz(side * x, hy, hz, c, cy=cy) for x, hy, hz, c in pl["rings"]], dark, caps=(False, True))
        xo = pl["rings"][-1][0]
        for dy, dz in pl["rivets"]:
            add_rivet(ctx, Vector((side * (xo - 0.0004), cy + dy, dz)), Vector((side, 0.0, 0.0)), pl["rivet"][0],
                      pl["rivet"][1], "Hammer | steel")
    tp = hd["top"]
    lathe(ctx, tp["profile"], tp["sides"], 0.95, tp["mat"], start=22.5, smooth=False)


def build_greathammer(ctx, P):
    build_common_haft(ctx, P)
    hd = P["head"]
    cy = ctx.Y(P["cy"])
    mat, gold = ctx.m("Hammer | dark steel"), ctx.m("Hammer | gold")
    tbl = hd["block"]
    zs = sorted({s * r[0] for r in tbl for s in (1, -1)})
    ch = hd["ch"]
    loft(ctx.bm, [ring_xy(z, table_at(tbl, z, 1), table_at(tbl, z, 2), ch, cy=cy) for z in zs], mat, caps=(True, True))
    for zb in hd["bands"]:
        for sgn in (1, -1):
            z = sgn * zb
            a, b = table_at(tbl, z, 1), table_at(tbl, z, 2)
            bw = 0.006
            loft(ctx.bm, [ring_xy(z - bw, a + 0.0012, b + 0.0012, ch, cy=cy),
                          ring_xy(z, a + hd["band_bulge"], b + hd["band_bulge"], ch, cy=cy),
                          ring_xy(z + bw, a + 0.0012, b + 0.0012, ch, cy=cy)], gold, caps=(False, False))
    gs, gw, gh = hd["glyph_size"], hd["glyph_w"], hd["glyph_h"]
    for side in (1, -1):
        for zc, name in hd["glyphs"]:
            xb = table_at(tbl, zc, 1) - 0.0012
            for (a0, b0), (a1, b1) in GLYPHS[name]:
                bar(ctx, "Hammer | gold", side * xb, side, (zc + a0 * gs * 0.7, cy + b0 * gs),
                    (zc + a1 * gs * 0.7, cy + b1 * gs), gw, gh)
        if hd.get("border"):  # inlaid frame of the side faces
            xb = table_at(tbl, 0.0, 1) - 0.0012
            zf, yf = 0.090, 0.036
            for p0, p1 in (((-zf, cy - yf), (zf, cy - yf)), ((-zf, cy + yf), (zf, cy + yf))):
                bar(ctx, "Hammer | gold", side * xb, side, p0, p1, 0.0042, 0.0026)


def build_maul(ctx, P):
    build_common_haft(ctx, P)
    hd = P["head"]
    cy = ctx.Y(P["cy"])
    iron = ctx.m("Hammer | iron")
    loft(ctx.bm, [ring_xy(z, hx, hy, hd["ch"], cx=cx, cy=cy + dy) for z, hx, hy, cx, dy in hd["rings"]], iron,
         caps=(True, True))

    def half(z, col):
        return interp([(r[0], r[col]) for r in hd["rings"]], z)

    for zb in hd["bands"]:
        a, b = half(zb, 1), half(zb, 2)
        w = hd["band_w"]
        loft(ctx.bm, [ring_xy(zb - w, a + 0.0015, b + 0.0015, 0.007, cy=cy),
                      ring_xy(zb, a + hd["band_bulge"], b + hd["band_bulge"], 0.007, cy=cy),
                      ring_xy(zb + w, a + 0.0015, b + 0.0015, 0.007, cy=cy)], iron, caps=(False, False))
        if hd.get("nails"):
            for sx in (1, -1):
                for dy in (-0.022, 0.022):
                    add_rivet(ctx, Vector((sx * (a + hd["band_bulge"] - 0.0006), cy + dy, zb)), Vector((sx, 0.0, 0.0)),
                              0.0050, 0.0035, "Hammer | iron")
    xs = half(0.0, 1) - 0.003  # crossed hide lashing straps on both side faces
    for sx in (1, -1):
        for p0, p1 in (((-0.075, cy - 0.052), (0.075, cy + 0.052)), ((0.075, cy - 0.052), (-0.075, cy + 0.052))):
            bar(ctx, "Hammer | hide", sx * xs, sx, p0, p1, 0.015, 0.0065)


def jag_ring(z, rx, ry, cx, cy, mult, rot):
    n = len(mult)
    return [Vector((cx + rx * m * math.cos(rot + 2 * math.pi * k / n), cy + ry * m * math.sin(rot + 2 * math.pi * k / n), z))
            for k, m in enumerate(mult)]


def build_clubhammer(ctx, P):
    build_common_haft(ctx, P)
    hd = P["head"]
    cy = ctx.Y(P["cy"])
    stone_name = P["mats"][0]
    stone, hide = ctx.m(stone_name), ctx.m("Hammer | hide")
    jag = hd["jag"]
    bx = interp(P["haft"]["bend"], P["cy"])
    rings = []
    for i, (z, r) in enumerate(hd["rings"][:-1]):
        mult = jag[i % 3:] + jag[:i % 3]
        rings.append(jag_ring(z, r, r * 1.04, bx, cy, mult, 0.31 * i))
    zt = hd["rings"][-1][0]
    loft(ctx.bm, rings + [[Vector((bx + 0.004, cy - 0.003, zt))]], stone, caps=(True, False))
    rr = hd["rings"]
    for zb in hd["band_z"]:
        r = interp(rr, zb)
        w = 0.0065
        loft(ctx.bm, [ring_xy(zb - w, r * 0.96, r, 0.006, cx=bx, cy=cy),
                      ring_xy(zb, r * 0.96 + hd["band_bulge"], r + hd["band_bulge"], 0.006, cx=bx, cy=cy),
                      ring_xy(zb + w, r * 0.96, r, 0.006, cx=bx, cy=cy)], hide, smooth=True, caps=(False, False))
    for sx, sy_, sz, dx, dy, dz, rad, hh in hd["shards"]:
        add_spike(ctx, Vector((bx + sx, cy + sy_, sz)), Vector((dx, dy, dz)).normalized(), rad, hh, stone_name, sides=5)
    pl = hd["plate"]
    slab(ctx, "Hammer | iron", ring_yz(bx + pl["x"], pl["hy"], pl["hz"], 0.004, cy=cy, cz=0.004),
         ring_yz(bx + pl["x"] + pl["t"], pl["hy"], pl["hz"], 0.004, cy=cy, cz=0.004))
    slab(ctx, "Hammer | iron", ring_yz(bx - pl["x"], 0.022, 0.026, 0.004, cy=cy - 0.012, cz=-0.004),
         ring_yz(bx - pl["x"] - pl["t"], 0.022, 0.026, 0.004, cy=cy - 0.012, cz=-0.004))
    for dy, dz in ((0.020, 0.022), (0.020, -0.014), (-0.020, 0.022), (-0.020, -0.014)):
        add_rivet(ctx, Vector((bx + pl["x"] + pl["t"] - 0.0004, cy + dy, dz)), Vector((1, 0, 0)), 0.0040, 0.0028,
                  "Hammer | iron")


def build_flanged(ctx, P):
    build_common_haft(ctx, P)
    hd = P["head"]
    bd = hd["body"]
    lathe(ctx, bd["profile"], bd["sides"], 1.0, bd["mat"], start=10.0, smooth=bd.get("smooth", False),
          jit=bd.get("jit", 0.0), seed=5)
    for ang in hd["flange_angles"]:
        flange(ctx, hd["flange_mat"], ang, hd["flange"], hd["flange_ch"])
    tp = hd.get("top")
    if tp:
        lathe(ctx, tp["profile"], tp["sides"], 1.0, tp["mat"], start=22.5, smooth=False)
    for s in hd.get("socket_rivets", ()):
        c0 = P["collars"][0]
        r = interp([(s_, r_) for r_, s_ in c0["profile"]], s)
        for ang in (0.0, 90.0, 180.0, 270.0):
            th = math.radians(ang)
            u = Vector((math.cos(th), 0.0, math.sin(th)))
            add_rivet(ctx, Vector((0.0, ctx.Y(s), 0.0)) + u * (r - 0.0004), u, 0.0040, 0.0028, c0["mat"])


def build_gravemaul(ctx, P):
    build_common_haft(ctx, P)
    hd = P["head"]
    cy = ctx.Y(P["cy"])
    stone, cloth, iron = ctx.m("Hammer | stone"), ctx.m("Hammer | cloth"), ctx.m("Hammer | grave iron")
    ch = hd["ch"]
    ox, oy = hd["right_off"]
    lrings = [ring_xy(z, hx, hy, ch, cy=cy) for z, hx, hy in hd["left"]]
    rrings = [ring_xy(z, hx, hy, ch, cx=ox, cy=cy + oy) for z, hx, hy in hd["right"]]
    for side, ri, pi_, dep in hd.get("chips", ()):  # chipped corners: pull one ring point toward the axis
        ring = (lrings if side == "L" else rrings)[ri]
        c0 = Vector((ring[pi_].x * 0.0 + (0.0 if side == "L" else ox), cy + (0.0 if side == "L" else oy), ring[pi_].z))
        v = ring[pi_] - c0
        ring[pi_] = c0 + v * (1.0 - dep / max(v.length, 1e-6))
    loft(ctx.bm, lrings, stone, caps=(True, True))
    loft(ctx.bm, rrings, stone, caps=(True, True))
    allr = list(hd["left"]) + list(hd["right"])

    def half(z, col):
        return interp([(r[0], r[col]) for r in allr], z)

    for zb in hd["band_z"]:
        a, b = half(zb, 1), half(zb, 2)
        cxx, cyy = (ox, oy) if zb > 0 else (0.0, 0.0)
        w = 0.0075
        loft(ctx.bm, [ring_xy(zb - w, a + 0.0012, b + 0.0012, ch, cx=cxx, cy=cy + cyy),
                      ring_xy(zb, a + hd["band_bulge"], b + hd["band_bulge"], ch, cx=cxx, cy=cy + cyy),
                      ring_xy(zb + w, a + 0.0012, b + 0.0012, ch, cx=cxx, cy=cy + cyy)], cloth, smooth=True,
             caps=(False, False))
    zb = hd["iron_band_z"]
    a, b = half(zb, 1), half(zb, 2)
    loft(ctx.bm, [ring_xy(zb - 0.0085, a + 0.0015, b + 0.0015, ch, cx=ox, cy=cy + oy),
                  ring_xy(zb, a + 0.0050, b + 0.0050, ch, cx=ox, cy=cy + oy),
                  ring_xy(zb + 0.0085, a + 0.0015, b + 0.0015, ch, cx=ox, cy=cy + oy)], iron, caps=(False, False))
    pl = hd["plate"]
    slab(ctx, "Hammer | grave iron", ring_yz(pl["x"], pl["hy"], pl["hz"], 0.004, cy=cy, cz=-0.040),
         ring_yz(pl["x"] - pl["t"], pl["hy"], pl["hz"], 0.004, cy=cy, cz=-0.040))
    for dy, dz in ((0.024, -0.070), (0.024, -0.010), (-0.024, -0.070), (-0.024, -0.010)):
        add_rivet(ctx, Vector((pl["x"] - pl["t"] + 0.0004, cy + dy, dz)), Vector((-1, 0, 0)), 0.0042, 0.0030,
                  "Hammer | grave iron")
    haft_r = lambda s_: interp(P["haft"]["profile"], s_)  # noqa: E731
    off = bend_fn(P["haft"].get("bend"))
    for a, b in hd["rot"]:  # darker rotted-wood sleeves over the bone haft
        ss = [a + (b - a) * k / 5 for k in range(6)]
        prof = [(haft_r(x) + (0.0004 if k in (0, 5) else 0.0017), x) for k, x in enumerate(ss)]
        lathe(ctx, prof, 8, 1.0, "Hammer | rotwood", start=22.5, smooth=True, jit=0.07, seed=7, off=off)
    for base, d0, d1, r0, ln in hd["hooks"]:
        hook(ctx, "Hammer | bone", Vector(base) + Vector((0.0, ctx.shift + 0.0, 0.0)) + Vector((0.0, P["cy"], 0.0)),
             Vector(d0).normalized(), Vector(d1).normalized(), r0, ln)
    rg = hd["ring"]
    torus(ctx, "Hammer | grave iron", Vector(rg["c"]) + Vector((0.0, ctx.shift + P["cy"], 0.0)), rg["R"], rg["r"])


def hook(ctx, mat, base, d0, d1, r0, length, n=7, sides=6):
    """Curved bone tusk: a tapering tube whose direction turns from d0 to d1 over its length."""
    rings = []
    p = Vector(base)
    for k in range(n + 1):
        t = k / n
        d = (d0 * (1 - t) + d1 * t).normalized()
        r = r0 * (1.0 - t) ** 0.8 * (1.0 + 0.35 * math.sin(math.pi * min(1.0, t * 1.6)) * 0.0)
        rings.append([p.copy()] if k == n else axis_ring(p, d, 0.0, max(r, 0.0006), sides, 18.0))
        p = p + d * (length / n)
    rings[0] = axis_ring(Vector(base) - d0 * 0.004, d0, 0.0, r0 * 1.12, sides, 18.0)
    loft(ctx.bm, rings, ctx.m(mat), caps=(True, False))


def torus(ctx, mat, c, R, r, n=12, m=5):
    """Ring in the build YZ plane (normal X), welded closed."""
    bm = ctx.bm
    vs = []
    for i in range(n):
        a = 2 * math.pi * i / n
        rad = Vector((0.0, math.cos(a), math.sin(a)))
        row = []
        for j in range(m):
            b = 2 * math.pi * j / m + 0.3
            row.append(bm.verts.new(c + rad * (R + r * math.cos(b)) + Vector((r * math.sin(b), 0.0, 0.0))))
        vs.append(row)
    faces = []
    for i in range(n):
        for j in range(m):
            f = bm.faces.new((vs[i][j], vs[(i + 1) % n][j], vs[(i + 1) % n][(j + 1) % m], vs[i][(j + 1) % m]))
            f.material_index = ctx.m(mat)
            f.smooth = True
            faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=faces)


def leaf_rib(ctx, mat, theta0, s0, s1, wmax, hmax, twist, rbody, n=8):
    """Raised leaf-shaped ridge on a bud body, twisting around it along its length."""
    rings = []
    for k in range(n):
        t = k / (n - 1)
        s_ = s0 + (s1 - s0) * t
        env = max(math.sin(math.pi * t) ** 0.75, 0.10)
        w, h, r = wmax * env, hmax * env, interp(rbody, s_)
        th = math.radians(theta0 + twist * t)
        u = Vector((math.cos(th), 0.0, math.sin(th)))
        v = Vector((-math.sin(th), 0.0, math.cos(th)))
        rin, rout = 0.86 * r, 0.97 * r + h
        rings.append([Vector((0.0, ctx.Y(s_), 0.0)) + u * a + v * b
                      for a, b in ((rin, -w), (rin, w), (rout, 0.55 * w), (rout, -0.55 * w))])
    loft(ctx.bm, rings, ctx.m(mat), caps=(True, True))


def build_bud(ctx, P):
    build_common_haft(ctx, P)
    hd = P["head"]
    bd = hd["body"]
    lathe(ctx, bd["profile"], bd["sides"], 1.0, bd["mat"], start=10.0, smooth=True)
    rbody = [(s_, r_) for r_, s_ in bd["profile"]]
    rb = hd["ribs"]
    for i, ang in enumerate(rb["angles"]):
        s0, s1, w = rb["long"] if i % 2 == 0 else rb["short"]
        leaf_rib(ctx, rb["mat"], ang, s0, s1, w, rb["h"], rb["twist"], rbody)
    tp = hd["top"]
    lathe(ctx, tp["profile"], tp["sides"], 1.0, tp["mat"], start=22.5, smooth=False)


def build_studclub(ctx, P):
    build_common_haft(ctx, P)
    hd = P["head"]
    bd = hd["body"]
    ddx, ddz = hd["dent"]

    def off(s_):
        return (ddx * math.sin(s_ * 47.0 + 0.6), ddz * math.sin(s_ * 31.0 + 1.3))

    lathe(ctx, bd["profile"], bd["sides"], 1.0, bd["mat"], start=10.0, smooth=False, jit=bd["jit"], seed=5, off=off)
    rb = [(s_, r_) for r_, s_ in bd["profile"]]
    cp = hd["cap"]
    lathe(ctx, cp["profile"], cp["sides"], 1.0, cp["mat"], start=10.0, smooth=False, caps=(False, True), off=off)
    rust = cp["mat"]
    for s_ in hd["hoops"]:
        r = interp(rb, s_) + 0.0045
        lathe(ctx, [(r - 0.0025, s_ - 0.0075), (r, s_ - 0.002), (r, s_ + 0.002), (r - 0.0025, s_ + 0.0075)], 10, 1.0, rust,
              start=10.0, smooth=False, off=off)
    sr, sh = hd["stud"]
    for s_, cnt, a0 in hd["stud_rows"]:
        r = interp(rb, s_) * 0.955
        ox, oz = off(s_)
        for k in range(cnt):
            a = math.radians(a0 + 360.0 * k / cnt + 7.0 * math.sin(3.1 * k + s_ * 40.0))
            d = Vector((math.cos(a), 0.0, math.sin(a)))
            add_spike(ctx, Vector((ox, ctx.Y(s_), oz)) + d * r, d, sr, sh, rust, sides=4)
    nl = hd["nail"]
    ox, oz = off(nl["s"])
    base = Vector((ox - nl["half"], ctx.Y(nl["s"]), oz + nl["z"]))
    dx = Vector((1.0, 0.0, 0.0))
    L = 2 * nl["half"]
    pr = [(0.0, 0.0028), (0.006, nl["r"]), (L - 0.007, nl["r"]), (L - 0.007, nl["head_r"]), (L, nl["head_r"] * 0.92)]
    loft(ctx.bm, [axis_ring(base, dx, a, r, 6, 10.0) for a, r in pr], ctx.m(rust), caps=(True, True))


BUILDERS = {"warhammer": build_warhammer, "greathammer": build_greathammer, "maul": build_maul,
            "clubhammer": build_clubhammer, "flanged": build_flanged, "gravemaul": build_gravemaul,
            "bud": build_bud, "studclub": build_studclub}


def build_mesh(aid, name):
    P = PARAMS[aid]
    shift = -GRIP_FROM_BUTT_M
    bm = bmesh.new()
    mats = P["mats"]
    ctx = Ctx(bm, shift, mats)
    BUILDERS[P["builder"]](ctx, P)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(bpy.data.materials.get(m) or bpy.data.materials.new(m))
    BW.triangulate(me)
    return me, shift


def measure(me):
    allp = [v.co for v in me.vertices]
    tri_by_mat = {}
    for p in me.polygons:
        n = me.materials[p.material_index].name
        tri_by_mat[n] = tri_by_mat.get(n, 0) + len(p.vertices) - 2
    bmin = [min(p[i] for p in allp) for i in range(3)]
    bmax = [max(p[i] for p in allp) for i in range(3)]
    return {"bboxMin": EW.vec(bmin), "bboxMax": EW.vec(bmax), "lengthM": EW.r(bmax[1] - bmin[1]),
            "lengthStuds": EW.r((bmax[1] - bmin[1]) / STUD, 3), "headAxisSpanM": EW.r(bmax[2] - bmin[2]),
            "thicknessM": EW.r(bmax[0] - bmin[0]), "headAxisPlusZM": EW.r(bmax[2]), "headAxisMinusZM": EW.r(bmin[2]),
            "trianglesPerMaterial": tri_by_mat}


def named_points(aid, shift, bmin, bmax):
    P = PARAMS[aid]
    cy = P["cy"] + shift
    return {"grip": Vector(), "buttEnd": Vector((0.0, bmin[1], 0.0)), "topEnd": Vector((0.0, bmax[1], 0.0)),
            "headCentre": Vector((0.0, cy, 0.0)), "headPlusZ": Vector((0.0, cy, bmax[2])),
            "headMinusZ": Vector((0.0, cy, bmin[2])),
            "gripLowEnd": Vector((0.0, P["grip"]["s0"] + shift, 0.0)),
            "gripHighEnd": Vector((0.0, P["grip"]["s1"] + shift, 0.0))}


# ---------------------------------------------------------------- paths
def paths(aid):
    return dict(blend=f"assets/source/{aid}.blend", spec=f"assets/specs/{aid}.json",
                tex=f"assets/export/textures/{aid}", prev=f"assets/previews/{aid}",
                handoff=f"assets/export/handoff/{aid}")


# ---------------------------------------------------------------- build + save
def build_blend(aid, out_blend):
    P = PARAMS[aid]
    mats = P["mats"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    WL.validate_table(mats)
    for m in mats:
        mat = bpy.data.materials.new(m)
        if mat.node_tree is None:
            mat.use_nodes = True
    me_a, shift = build_mesh(aid, "Handle")
    me_b, _ = build_mesh(aid, "Handle twin")
    hash_a, hash_b = EW.mesh_hash(me_a), EW.mesh_hash(me_b)
    bpy.data.meshes.remove(me_b)
    if hash_a != hash_b:
        raise SystemExit(f"geometry not deterministic: {hash_a} vs {hash_b}")
    coll = bpy.data.collections.new(f"WEAPON | {P['name']} v1")
    scene.collection.children.link(coll)
    root = bpy.data.objects.new(f"ROOT | {P['name']} v1", None)
    coll.objects.link(root)
    for k, v in (("asset_id", aid), ("eldoria_origin", "grip"), ("eldoria_max_tris", MAX_TRIS), ("eldoria_min_tris", 0),
                 ("eldoria_solid", False), ("eldoria_asset_id", aid), ("unit_scale", "1 Blender unit = 1 meter")):
        root[k] = v
    obj = bpy.data.objects.new("Handle", me_a)
    coll.objects.link(obj)
    obj.parent = root
    me = obj.data
    tris = EW.tris_of(me)
    if tris > MAX_TRIS:
        raise SystemExit(f"triangles {tris} > {MAX_TRIS}")
    BW.smart_uv(obj)
    uv = BW.uv_report(me)
    uv.pop("_triIsland", None)
    for m in me.materials:
        e = WL.MATERIALS[m.name]
        WL.build_material(m, e["recipe"], e["metalness"], e["bevel"])
    if tuple(m.name for m in me.materials) != tuple(mats):
        raise SystemExit("material order changed")
    BW.setup_cycles(scene)
    try:
        qa = C.check_asset(coll, origin="grip", max_tris=MAX_TRIS, min_tris=0, solid=False)
        qa = {"ok": qa.get("ok"), "issues": qa.get("issues")}
    except Exception as exc:
        qa = {"ok": None, "issues": [f"check_asset raised {exc!r}"]}
    if any(n.type == "TEX_IMAGE" for m in bpy.data.materials for n in m.node_tree.nodes) or bpy.data.images:
        raise SystemExit("image data present before save")
    out_blend.parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(out_blend)
    hits = C.scan_blend_for_absolute_paths(out_blend)
    if hits:
        out_blend.unlink()
        raise SystemExit(f"absolute paths in the new .blend (deleted): {hits}")
    return {"triangles": tris, "vertices": len(me.vertices), "meshSha256": hash_a, "meshSha256Twin": hash_b,
            "geometryDeterministic": True, "uv": uv, "qa": qa, "measure": measure(me),
            "smoothPolygons": sum(p.use_smooth for p in me.polygons), "polygons": len(me.polygons),
            "gripShiftM": EW.r(shift)}


def fbx_asserts_local(info, expect, kind, n_materials, symmetric):
    """WL.fbx_asserts with ONE documented local relaxation for SYMMETRIC heads: the library assumes the cleaver's
    cutting edge on raw +Y (raw max y > -(raw min y)); a head symmetric about its axis cannot satisfy that, so
    exactly that error (and the raw max-y equality error, if it fires) is dropped, the pass flag recomputed and
    the relaxation recorded. Everything else (head on raw +Z, bbox prediction, units, models) stays active.
    No global monkeypatch."""
    res = WL.fbx_asserts(info, expect, kind, n_materials)
    res["relaxedChecks"] = []
    if symmetric:
        keep = []
        for e in res["errors"]:
            if e.startswith("raw max y "):
                res["relaxedChecks"].append(e)
            else:
                keep.append(e)
        res["errors"] = keep
        res["pass"] = not keep
    return res


def export_fbx(aid, out_blend, handoff, shift):
    P = PARAMS[aid]
    mats = P["mats"]
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    obj = bpy.data.objects["Handle"]
    me = obj.data
    allp = [v.co.copy() for v in me.vertices]
    bmin = [min(p[i] for p in allp) for i in range(3)]
    bmax = [max(p[i] for p in allp) for i in range(3)]
    pts = named_points(aid, shift, bmin, bmax)
    fr = WL.frames(pts, bmin, bmax)
    me.transform(Matrix.Rotation(math.pi, 4, "Z"))
    me.update()
    base_cols = {}
    for mat in me.materials:
        lin = (*C.rgb(WL.MATERIALS[mat.name]["recipe"]["base"]), 1.0)
        mat.node_tree.nodes["EB principled"].inputs["Base Color"].default_value = lin
        base_cols[mat.name] = EW.vec(lin)
    expect = {"headRawZ": bmax[1] * 100.0, "edgeRawY": bmax[2] * 100.0,
              "bboxMin": fr["exported"]["_lo"], "bboxMax": fr["exported"]["_hi"]}
    handoff.mkdir(parents=True, exist_ok=True)
    fbx_vc = handoff / f"{aid}.fbx"
    fbx_tex = handoff / f"{aid}-textured.fbx"
    VC.export([obj], fbx_vc, bake_space_transform=True)
    if obj.name != "Handle":
        raise SystemExit("VC.export changed the Handle name")
    sym = P["symmetricHead"]
    vc = fbx_asserts_local(WL.fbx_walk(fbx_vc), expect, "vertexColour", len(mats), sym)
    for p in me.polygons:
        p.material_index = 0
    while len(me.materials) > 1:
        me.materials.pop(index=-1)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.fbx(
        filepath=str(fbx_tex), use_selection=True, apply_unit_scale=True, global_scale=1.0,
        axis_forward="-Z", axis_up="Y", add_leaf_bones=False, object_types={"MESH"},
        path_mode="STRIP", embed_textures=False, use_mesh_modifiers=True, colors_type="NONE",
        bake_space_transform=True)
    tex = fbx_asserts_local(WL.fbx_walk(fbx_tex), expect, "textured", len(mats), sym)
    for f in fr.values():
        f.pop("_lo")
        f.pop("_hi")
    return {"vertexColour": {"path": WL.rel(fbx_vc), "sha256": WL.sha256(fbx_vc), "check": vc},
            "textured": {"path": WL.rel(fbx_tex), "sha256": WL.sha256(fbx_tex), "check": tex},
            "baseColoursLinear": base_cols, "frames": fr, "buildPoints": {k: EW.vec(v) for k, v in pts.items()}}


# ---------------------------------------------------------------- previews: contact sheet + albedo medians
def contact_sheet(prev_dir, names, out_name):
    tiles = []
    for n in names:
        im = bpy.data.images.load(str(prev_dir / f"{n}.png"))
        a = np.array(im.pixels[:], dtype=np.float32).reshape(im.size[1], im.size[0], 4)[::-1, :, :3]
        bpy.data.images.remove(im)
        tiles.append(a)
    h, w = tiles[0].shape[:2]
    cols = 3
    rows = (len(tiles) + cols - 1) // cols
    sheet = np.zeros((rows * h, cols * w, 3), dtype=np.float32)
    for i, t in enumerate(tiles):
        r, c = divmod(i, cols)
        sheet[r * h:(r + 1) * h, c * w:(c + 1) * w] = t
    BW.write_png(prev_dir / out_name, np.clip(np.rint(sheet * 255), 0, 255).astype(np.uint8), 3)
    return prev_dir / out_name


def albedo_medians(me, mats, colour_png):
    """Median albedo value (0-255, mean of RGB) per material from the baked colour map, sampled at
    the UV centroid and three interior points of every triangle."""
    im = bpy.data.images.load(str(colour_png))
    a = np.array(im.pixels[:], dtype=np.float32).reshape(im.size[1], im.size[0], 4)[:, :, :3]
    bpy.data.images.remove(im)
    uvl = me.uv_layers[0].data
    S = a.shape[0]
    acc = {}
    for p in me.polygons:
        uv = [uvl[li].uv for li in p.loop_indices]
        for wts in ((1 / 3, 1 / 3, 1 / 3), (0.6, 0.2, 0.2), (0.2, 0.6, 0.2), (0.2, 0.2, 0.6)):
            u = sum(w * q[0] for w, q in zip(wts, uv[:3]))
            v = sum(w * q[1] for w, q in zip(wts, uv[:3]))
            x, y = min(S - 1, max(0, int(u * S))), min(S - 1, max(0, int(v * S)))
            acc.setdefault(me.materials[p.material_index].name, []).append(a[y, x])
    out = {}
    for n, lst in acc.items():
        arr = np.array(lst) * 255.0
        out[n] = {"medianRGB": [int(round(float(np.median(arr[:, i])))) for i in range(3)],
                  "medianGray": int(round(float(np.median(arr.mean(axis=1))))), "samples": len(lst)}
    return out


# ---------------------------------------------------------------- main flow
EXTRA_VIEWS = (("flat-minus-x", (-1.0, 0.0, 0.0)), ("three-quarter-minus-x", (-1.0, -1.0, 0.8)),
               ("hammer-face", (0.0, 0.0, 1.0)), ("spike-side", (0.0, 0.0, -1.0)),
               ("three-quarter-spike", (1.0, -1.0, -0.8)))


def run(aid, args):
    P = PARAMS[aid]
    pp = paths(aid)
    out_blend, spec_out = EW.inside_repo(pp["blend"]), EW.inside_repo(pp["spec"])
    tex_dir, preview_dir, handoff = (EW.inside_repo(pp[k]) for k in ("tex", "prev", "handoff"))
    if args.force:
        for p in (out_blend, spec_out):
            if p.exists():
                p.unlink()
        for d in (tex_dir, preview_dir, handoff):
            shutil.rmtree(d, ignore_errors=True)
    for p in (out_blend, spec_out):
        if p.exists():
            raise SystemExit(f"refusing to overwrite existing {p} (use --force)")
    before = {p: WL.sha256(REPO / p) for p in PROTECTED}
    if before[LIBRARY] != LIBRARY_SHA256:
        raise SystemExit("library SHA-256 differs from the pinned value")
    mats = P["mats"]
    build = build_blend(aid, out_blend)
    blend_sha = WL.sha256(out_blend)
    final, headers, checks, determinism = WL.bake_pipeline(out_blend, tex_dir, aid, mats, args.single_bake)
    medians = albedo_medians(bpy.data.objects["Handle"].data, mats, final["colour"])
    previews = BW.render_previews(final, preview_dir)
    previews += WL.render_extra_views(preview_dir, EXTRA_VIEWS)
    view_names = [p.stem for p in previews if not p.stem.startswith("icon-")]
    sheet = contact_sheet(preview_dir, view_names, "contact-sheet.png")
    fbx = export_fbx(aid, out_blend, handoff, -GRIP_FROM_BUTT_M)
    if WL.sha256(out_blend) != blend_sha:
        raise SystemExit(f"{aid} .blend changed after save")
    after = {p: WL.sha256(REPO / p) for p in PROTECTED}
    changed = [p for p in PROTECTED if before[p] != after[p]]
    report = {
        "assetId": aid, "blenderVersion": bpy.app.version_string, "build": build, "blend": WL.rel(out_blend),
        "blendSha256": blend_sha,
        "textures": {role: {"path": WL.rel(p), "sha256": WL.sha256(p), "png": headers[role]} for role, p in final.items()},
        "determinism": determinism, "checks": checks, "albedoMedians": medians,
        "previews": [WL.rel(p) for p in previews] + [WL.rel(sheet)], "fbx": fbx,
        "protected": {"unchanged": not changed, "changed": changed},
    }
    print("HAMMER_REPORT " + json.dumps(report, indent=2))
    write_spec(aid, spec_out, report)
    print(f"SPEC {WL.rel(spec_out)}")
    failed = [k for k, v in checks.items() if not v["pass"]]
    uvr = build["uv"]
    if uvr["loopsOutside0to1"] or uvr["overlappingTrianglePairs"] or uvr["degenerateUvTriangles"]:
        failed.append("uv")
    if changed:
        failed.append(f"protected files changed: {changed}")
    for k in ("vertexColour", "textured"):
        if not fbx[k]["check"]["pass"]:
            failed.append(f"fbx {k}: {fbx[k]['check']['errors']}")
    for n, m in medians.items():
        if WL.MATERIALS[n]["metalness"] == 1.0 and "steel" in n and m["medianGray"] > 140:
            failed.append(f"steel albedo median {m['medianGray']} > 140 ({n})")
        if WL.MATERIALS[n]["metalness"] == 1.0 and m["medianGray"] < 60:
            failed.append(f"metal albedo median {m['medianGray']} < 60 ({n})")
    if build["measure"]["lengthStuds"] < 2.5 or build["measure"]["lengthStuds"] > 3.4:
        failed.append(f"length {build['measure']['lengthStuds']} studs outside 2.5-3.4")
    if failed:
        raise SystemExit(f"ASSERTIONS FAILED: {failed} (outputs kept for review)")
    print("HAMMER_OK " + aid)


def write_spec(aid, path, rep):
    P = PARAMS[aid]
    b = rep["build"]
    fr = rep["fbx"]["frames"]
    mats = P["mats"]
    tex = []
    for role, _suffix, cs, channels, slot in BW.MAPS:
        t = rep["textures"][role]
        tex.append({"role": role, "robloxSlot": f"SurfaceAppearance.{slot}", "path": t["path"], "size": [BW.SIZE, BW.SIZE],
                    "bitDepth": 8, "channels": channels, "alpha": False, "colourSpace": cs, "sha256": t["sha256"],
                    "tracked": False})
    pr = fr["predictedRendered"]
    ex = fr["exported"]
    ms = b["measure"]
    grip_rel = pr["relativeToBboxCentre"]["grip"]
    butt_rel = pr["relativeToBboxCentre"]["buttEnd"]
    grip_to_butt_studs = round(grip_rel["studs"][2], 3)  # rendered +Z = toward the butt
    exp_size = ex["sizeStuds"]
    spec = {
        "id": aid, "kind": "WEAPON", "name": f"{P['name']} v1", "category": "weapon",
        "arsenalId": P["arsenalId"], "arsenalLengthStuds": P["arsenalLengthStuds"],
        "arsenalLengthNote": "WEAPON-ARSENAL.md target length; the build length is lengthStuds below (owner brief asked "
                             "2.5-3.4 studs per variant, human ~3.1)",
        "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + local bake + local FBX exports; no Studio import, no upload, no src/ edits",
        "gearSourceId": None, "gearIdNote": "no GEAR id assigned (none invented)",
        "source": rep["blend"], "sourceSha256": rep["blendSha256"], "generator": "tools/gen/build_hammer_set.py",
        "generatorParams": f"PARAMS[{aid!r}] in the generator",
        "sharedModule": "tools/gen/weapon_bake_lib.py (frozen; hammer materials are registered by the generator, recipes "
                        "derived from the library steel/bone/hide recipes and scaled)",
        "license": EW.LICENSE,
        "provenance": "procedural, own design; no concept-board pixels (concept boards not read, rule LS-5)",
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {EW.MISE_BLENDER_PIN}",
        "origin": "grip (build convention: middle of the hand grip at the Blender origin)",
        "triangles": b["triangles"], "vertexCount": b["vertices"], "maxTriangles": MAX_TRIS,
        "triangleCapNote": "3000: weapon budget per AMENDMENTS 5 (owner to confirm)",
        "meshSha256": b["meshSha256"], "geometryDeterministic": b["geometryDeterministic"],
        "lengthM": ms["lengthM"], "lengthStuds": ms["lengthStuds"],
        "expectedMeshSizeStuds": {
            "exportedAxes": exp_size, "axisOrder": "FBX raw (x, y, z) = (thickness, head axis, length)",
            "predictedRenderedAxes": pr["sizeStuds"],
            "note": "bbox of the exported mesh in studs. The exported FBX is in cm (unitScaleFactor 1.0, 1 stud = 28 cm "
                    "= 0.28 m): an UNSCALED import is 28x too large",
            "unscaledImportWouldBeStuds": [round(v * 28.0, 2) for v in exp_size]},
        "fbxUnitNote": "FBX units are cm; Studio imports 1 FBX unit = 1 stud unless scaled: expect MeshSize in studs "
                       "(expectedMeshSizeStuds); a MeshSize 28x larger means the 1/28 scale was not applied",
        "head": {"family": P["builder"], "symmetricAboutHeadAxis": P["symmetricHead"],
                 "headAxisPlusZM": ms["headAxisPlusZM"], "headAxisMinusZM": ms["headAxisMinusZM"],
                 "note": "build +Z maps to raw FBX +Y; see headAxisPlusZM / headAxisMinusZM"},
        "haft": {"lengthM": P["total"], "buttToGripCentreM": GRIP_FROM_BUTT_M},
        "grip": {
            "gripFromButtStuds": GRIP_FROM_BUTT_STUDS, "gripFromButtM": GRIP_FROM_BUTT_M,
            "buttBehindHandStuds": GRIP_FROM_BUTT_STUDS,
            "gripRelativeToBboxCentrePredictedRendered": grip_rel,
            "impliedGripPosZEquivalentStuds": grip_to_butt_studs,
            "impliedGripPosZNote": "distance of the grip centre from the bbox centre toward the butt (rendered +Z), "
                                   "in studs; WeaponGrips.luau gripPosZ is an offset from the part centre",
            "buttRelativeToBboxCentrePredictedRendered": butt_rel,
            "interpretation": "INTERPRETATION of the owner's wording: the hand-grip centre is 0.55 studs from the BUTT "
                              "end along the haft (the butt sits 0.55 studs behind the hand). The alternative reading "
                              "(PR #99 hammer gripPosZ 0.55 = grip 0.55 studs from the PART CENTRE toward the butt) is "
                              "NOT what was built; PR #99 grip data (gripPitchDeg -70, gripPosZ 0.55) is not changed "
                              "here and is UNVERIFIED against this model"},
        "materialNames": list(mats), "metalness": WL.metalness_table(mats),
        "metalnessNote": "steel / dark steel 1, wood / leather 0 (binary map)",
        "albedoMedians": rep["albedoMedians"],
        "albedoNote": "sampled median of the baked colour map per material (centroid + 3 interior points per triangle); "
                      "steel median <= 140 enforced. UNVERIFIED: dark albedo at metalness 1 in Roblox",
        "roughness": {m: WL.MATERIALS[m]["recipe"]["rough"] for m in mats},
        "scaling": {
            "nodeBevelRadiusM": WL.bevel_table(mats), "nodeBevelRule": "per-material bevel registered in WL.MATERIALS",
            "recipeScaleK": RECIPE_K,
            "recipeScaleNote": "metre-absolute recipe radii (soft bevel, AO distances, bump distance) x k; noise/hammer/grain "
                               "frequencies / k, applied to the cleaver-sized library recipes; gradient/wrap keys overridden "
                               "for a ~0.9 m object"},
        "measure": ms, "uv": b["uv"], "qa": b["qa"], "normalMapConvention": "OpenGL",
        "normalMapCheck": rep["checks"]["openGlSignTest"] | {"flatTexel": rep["checks"]["flatNormalTexels"]},
        "metalnessCheck": rep["checks"]["metalness"],
        "bake": {"engine": "Cycles", "device": "CPU", "samples": BW.BAKE_SAMPLES, "seed": BW.BAKE_SEED, "adaptiveSampling": False,
                 "denoise": False, "threads": BW.BAKE_THREADS, "margin": BW.BAKE_MARGIN,
                 "recipe": "weapon_bake_lib.build_material with the hammer recipes (scratches/edge wear/AO; no emission)",
                 "noGlow": "no emissive/neon: baked colour only"},
        "determinism": rep["determinism"] | {"note": ("two independent bakes, PNG SHA-256 identical" if rep["determinism"]["identical"] else "SINGLE bake only (--single-bake): the double-bake hash comparison was NOT run for this asset; no identical-second-bake claim")},
        "textures": tex,
        "orientation": {
            "status": "PREDICTED, provisional: nothing is Studio-verified for this asset",
            "buildFrame": "length build Y (head +Y, butt -Y), head axis build Z (strike face +Z), flats build X, grip "
                          "centre at the origin",
            "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z')",
            "exportedAxes": "build (x, y, z) -> exported FBX (-x, z, y): head on raw +Z (asserted), raw Y = build Z",
            "predictedRenderedAxes": "build (x, y, z) -> rendered part-local (x, z, -y): striking head toward -Z, flats "
                                     "+/-X, head axis +/-Y, butt toward +Z, identity rotation",
            "headAxisExported": "+Z", "headAxisPredictedRendered": "-Z",
            "relaxedAsserts": ("none: asymmetric head, stock fbx_asserts unchanged" if not P["symmetricHead"] else
                               "raw max y > -(raw min y) dropped (symmetric head) via fbx_asserts_local"),
            "relaxedChecksActuallyDropped": {"vertexColour": rep["fbx"]["vertexColour"]["check"].get("relaxedChecks"),
                                             "textured": rep["fbx"]["textured"]["check"].get("relaxedChecks")},
            "gripOffsetPredictedRenderedStuds": grip_rel["studs"],
            "gripNote": "PREDICTED from frames() (importer centres the part on its bbox), no gate"},
        "exportedCoordinates": fr["exported"],
        "predictedRenderedCoordinates": fr["predictedRendered"] | {"note": "prediction only"},
        "exports": {"vertexColourFbx": rep["fbx"]["vertexColour"], "texturedFbx": rep["fbx"]["textured"],
                    "baseColoursLinear": rep["fbx"]["baseColoursLinear"], "buildPoints": rep["fbx"]["buildPoints"],
                    "tracked": False, "texturedNote": "one material slot, no colour layer, UVMap only"},
        "previews": {"paths": rep["previews"], "contactSheet": rep["previews"][-1],
                     "renderer": "Eevee (local preview only, not Roblox rendering)", "tracked": False},
        "icon": {"pose": P["icon"], "script": "tools/gen/render_weapon_icon.py",
                 "outputDir": f"assets/previews/icons/{aid}", "tracked": False, "uploaded": False},
        "testStatus": TEST_STATUS,
        "notVerified": ["Studio import / rendering of either FBX (orientation, scale, pivot, grip)",
                        "SurfaceAppearance look of the maps in Roblox", "ViewportFrame icon look", "melee grip fit"],
        "notDone": ["upload", "Studio", "SurfaceAppearance setup", "src/ or Grip data", "item template"],
        "droppedOrNotModelled": ["emission / glow", "engraving", "individual wire wrap or stitch geometry",
                                 "collision/hit geometry"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_hammer_set.py --")
    ap.add_argument("--only", action="append", help="asset id to build (repeatable); default: all in PARAMS")
    ap.add_argument("--force", action="store_true", help="delete earlier outputs of the selected weapons first")
    ap.add_argument("--single-bake", action="store_true", help="tuning only: skip the second bake")
    args = ap.parse_args(argv)
    ids = args.only or sorted(PARAMS)
    for aid in ids:
        asset_id_ok(aid)
        run(aid, args)


if __name__ == "__main__":
    main()
