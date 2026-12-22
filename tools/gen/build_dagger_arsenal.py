"""Parametric dagger arsenal generator (own derived copy of the sibling build_dagger_set.py).

ONE builder, one parameter table (PARAMS) per dagger: blade (length, widths, thickness, optional bend,
fuller / mid-rib, edge teeth), guard (bar with optional y-curve / disc), grip (lathe, oval, optional wrap
ripple, collars), pommel (lathe profile / disc), accents. Each dagger gets its own asset id, .blend, spec,
maps, handoff FBXs, previews (+ one contact sheet) exactly like the cleaver v3. No upload, no Studio, no
src/ edits. Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_dagger_arsenal.py -- --only eldoria-weapon-dagger-human-v1 [--force] [--single-bake]

PARAMS: human (baselard), elf, dwarf, orc, goblin, bandit, undead, tusk. Further peoples are added by
PARAMS entries only; every geometry feature below is an OPTIONAL key:

  blade.bend     ((y_local, z_offset), ...)  Catmull-Rom z-offset of the blade centre line (curved / bent blades)
  blade.teeth    dict(side=-1|0|1, table=((y_local, dz), ...))  edge notches/teeth added to the half width
  blade.edge_teeth / blade.spine_teeth  [(y_start, y_end, pitch, depth, shape[, side]), ...]  shape saw|wave|chip,
                 y in blade-local metres; edge = build +Z side (default side +1), spine = build -Z side (default -1);
                 optional 6th item side -1|0|1 overrides; depth is subtracted from that half width
  blade.chips    [(y, width, depth[, side]), ...]  smooth single notches (default side +1)
  blade.clip     (y_start, drop)  concave clip-point: the spine side (-Z) is cut toward the tip, total `drop` metres
  blade.section  "flat" (default) | "lens" | "round"  oval / lens profile on the same ring point count
                 (fuller / rib are ignored for lens and round)
  arsenalTargetM per variant literal metres of the arsenal list length (None = no target)
  blade.fuller   dict(y1, width, depth, ramp)  real groove geometry (human)
  blade.rib      dict(width, flat)  real raised mid-rib (elf)
  guard.ycurve   ((abs_z, dy), ...)  sweeps the bar ends along build Y (toward blade +, toward pommel -)
  grip.wrap      dict(pitch, amp, ranges)  radius ripple of the lathe (cord / leather bands)
  grip.smooth    False keeps an octagonal grip faceted
  per-people materials: registered into WL.MATERIALS here (scale_recipe / _derive)

Frames (as the cleaver): build X = thickness, build Y = length (tip +Y), build Z = guard / edge axis,
origin at the middle of the grip. Predicted rendered = (x, z, -y). The export copy is turned pi about
Blender Z; the FBX is then (-x, z, y): tip on raw +Z (asserted); build +Z (edge or convex belly of a curved
dagger) ends up on raw +Y. Per variant `symmetric`: True skips the edge-Y asserts and instead asserts raw
max y == -min y (0.01 cm); False asserts the +Y side is the larger one. Tip assert and bbox assert always run.

Uses weapon_bake_lib.py (committed library; its fbx_asserts has no symmetric switch, so a local
fbx_asserts_local is used) and, unedited, bake_weapon_textures.py, export_weapon.py, export_vertex_colors.py.
Concept boards were not read (rule LS-5): procedural, own design.
"""

import argparse
import copy
import hashlib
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
from weapon_bake_lib import interp, loft, lathe_ring_y  # noqa: E402

LIBRARY = EW.DEFAULT_SOURCE
LIBRARY_SHA256 = "8e823576fcd0143abf78ca83f6c467ecc29a9d4248cc663734a11c413d6ed0bc"
MAX_TRIS = 3000
STUD = C.STUD
GENERATOR = "tools/gen/build_dagger_arsenal.py"
_PROTECTED_CANDIDATES = [
    "assets/source/eldoria-weapon-longsword-v3.blend", EW.DEFAULT_SOURCE, "assets/specs/eldoria-weapon-longsword-v3.json",
    "assets/source/eldoria-weapon-cleaver-v3.blend", "assets/specs/eldoria-weapon-cleaver-v3.json",
    "tools/gen/export_weapon.py", "tools/gen/bake_weapon_textures.py", "tools/gen/build_longsword_v3.py",
    "tools/gen/export_vertex_colors.py", "tools/gen/render_weapon_icon.py", "tools/gen/common.py",
    "tools/gen/weapon_bake_lib.py", "tools/gen/build_cleaver_v3.py",
]
PROTECTED = [p for p in _PROTECTED_CANDIDATES if (REPO / p).is_file()]

TEST_STATUS = {
    "mise run doctor": "PASSED 2026-12-22 (mise 2026.12.14; exit 0, Blender at C:/Program Files/Blender Foundation/Blender 5.3/blender.exe = 5.3.1; mise.toml pins 5.2.5 and downloaded it, but tools/assets.mjs still picks the newest installed Blender)",
    "mise run test:assets": "PASSED 2026-12-22 (5/5, exit 0); the suite contains no dagger asset, so it says nothing about these models",
    "mise run assets prepare <id>": "PASSED 2026-12-22 (exit 0, GLB validation ok:true; export + validate + render). The prepare previews are generic; the textured contact sheets and icons from the generator were restored and are the reviewed ones. GLB validator is basic (no UV/normal/topology review)",
    "generator assertions": "per build: DAGGER_OK = double-bake determinism, UV, flat-texel/sign/metalness map checks, FBX tip + bbox asserts",
}


# ---------------------------------------------------------------- materials (registered into the lib table here)
def scale_recipe(rc, k):
    """Scale metre-absolute radii by k and noise frequencies by 1/k (the lib recipes are cleaver-sized)."""
    rc = copy.deepcopy(rc)
    for key in ("softRadius", "aoDistance", "aoWide", "bumpDistance", "wrapPitch"):
        if key in rc:
            rc[key] = round(rc[key] * k, 5)
    for key in ("noiseScale", "hammerScale", "pitScale", "grainScale", "rustScale"):
        if key in rc:
            rc[key] = round(rc[key] / k, 3)
    if "streakScale" in rc:
        rc["streakScale"] = tuple(round(s / k, 3) for s in rc["streakScale"])
    return rc


def _derive(src, /, **over):
    rc = copy.deepcopy(src)
    rc.update(over)
    return rc


RECIPE_K = 0.4  # dagger (~0.6 m) vs cleaver (1.25 m) feature scale
_steel = scale_recipe(WL.MATERIALS["Neutral | steel"]["recipe"], RECIPE_K)
_wood = scale_recipe(WL.MATERIALS["Ashlands | bone"]["recipe"], RECIPE_K)
_hide = scale_recipe(WL.MATERIALS["Ashlands | hide"]["recipe"], RECIPE_K)

NEW_MATERIALS = {
    # ---- human
    "Human | blade steel": dict(metalness=1.0, bevel=0.0008, flat=True, recipe=_derive(
        _steel, base="#74787F", shade="#4E525A", edgeColour="#B9B7B0", keyColour="#E6D8C2", key=0.08,
        rough=0.40, roughVar=0.10, scratches=0.32, scratchColour="#C8CCD0")),
    "Human | bronze": dict(metalness=1.0, bevel=0.0014, flat=False, recipe=_derive(
        _steel, base="#8F6A2E", shade="#5A3F16", edgeColour="#CDA85C", cavityColour="#2A1C08", keyColour="#E8CE92",
        coolColour="#3A3020", key=0.10, rough=0.40, roughVar=0.12, scratches=0.06, scratchColour="#D8BC7A",
        scratchRough=0.12, mottle=0.10, broad=0.08, cavity=0.30, aoCool=0.15)),
    "Human | dark leather": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=_derive(
        _hide, base="#3A2A1E", shade="#1C120B", edgeColour="#6A5038", cavityColour="#0E0804", keyColour="#8E6A48",
        coolColour="#201C28", rough=0.78, bumpStrength=0.55)),
    # ---- elf
    "Elf | blade steel": dict(metalness=1.0, bevel=0.0008, flat=True, recipe=_derive(
        _steel, base="#7E8A92", shade="#566068", edgeColour="#D2D8DA", cavityColour="#2E3A40", keyColour="#EAF0F2",
        coolColour="#46607A", key=0.10, rough=0.30, roughVar=0.08, scratches=0.22, scratchColour="#DCE6EA",
        mottle=0.25)),
    "Elf | silver-gilt": dict(metalness=1.0, bevel=0.0012, flat=False, recipe=_derive(
        _steel, base="#A8A07C", shade="#6C6A50", edgeColour="#E0D6A4", cavityColour="#2C2A1C", keyColour="#F4EAC0",
        coolColour="#3C4840", key=0.10, rough=0.34, roughVar=0.10, scratches=0.18, scratchColour="#EADFB0",
        scratchRough=0.14)),
    "Elf | pale wood": dict(metalness=0.0, bevel=0.0012, flat=False, recipe=_derive(
        _wood, base="#B8A47C", shade="#7C6A44", edgeColour="#DCCCA0", cavityColour="#30241A", keyColour="#F0E0B8",
        coolColour="#34384A", rough=0.62, streak=0.45, streakColour="#6C5A3A", grain=True, bumpStrength=0.25)),
    # >>> WORKER-A entries below
    # ---- dwarf
    "Dwarf | dark steel": dict(metalness=1.0, bevel=0.0016, flat=True, recipe=_derive(
        _steel, base="#4A4F5C", shade="#2A2D38", edgeColour="#9AA0AC", cavityColour="#12141A", keyColour="#C8CCD8",
        coolColour="#2A3650", key=0.08, rough=0.36, roughVar=0.14, scratches=0.30, scratchColour="#A8AEBA",
        mottle=0.30)),
    "Dwarf | rune bronze": dict(metalness=1.0, bevel=0.0016, flat=False, recipe=_derive(
        _steel, base="#7A4C22", shade="#4A2A10", edgeColour="#C48A48", cavityColour="#1E1006", keyColour="#E0A868",
        coolColour="#2C2018", key=0.10, rough=0.46, roughVar=0.14, scratches=0.08, scratchColour="#D0A060",
        scratchRough=0.14, mottle=0.12, broad=0.10, cavity=0.55)),
    "Dwarf | dark wood": dict(metalness=0.0, bevel=0.0014, flat=False, recipe=_derive(
        _wood, base="#3A281A", shade="#1C1209", edgeColour="#6C4E32", cavityColour="#0C0704", keyColour="#8A6644",
        coolColour="#1C1A24", rough=0.70, streak=0.55, streakColour="#201408", grain=True, bumpStrength=0.35)),
    # ---- orc
    "Orc | rough iron": dict(metalness=1.0, bevel=0.0008, flat=True, recipe=_derive(
        scale_recipe(WL.MATERIALS["Ashlands | iron"]["recipe"], RECIPE_K), base="#4C4A46", shade="#2C2A27",
        edgeColour="#9A948C", rustStrength=0.75, scratches=0.30, hammer=False, pits=False,
        bumpStrength=0.0)),
    "Orc | blackened iron": dict(metalness=1.0, bevel=0.0012, flat=False, recipe=_derive(
        scale_recipe(WL.MATERIALS["Ashlands | iron"]["recipe"], RECIPE_K), base="#2A2826", shade="#161412",
        edgeColour="#68625A", cavityColour="#0C0A09", keyColour="#6A6258", rustStrength=0.45, rough=0.5)),
    "Orc | bone wrap": dict(metalness=0.0, bevel=0.0014, flat=False, recipe=_derive(
        _wood, base="#C2B28C", shade="#7C6C48", edgeColour="#E8DCB8", cavityColour="#2E2212", keyColour="#F4E4BC",
        coolColour="#3A3844", rough=0.66, streak=0.6, streakColour="#5C4A2C", grain=True, bumpStrength=0.4,
        wrap=True, wrapPitch=0.0075, wrapDark=0.75, wrapAxis="Y")),
    # ---- elf stiletto (flat-faced fine silver so the flat-texel check has large flat faces on the guard disc)
    "Elf | fine silver": dict(metalness=1.0, bevel=0.0008, flat=True, recipe=_derive(
        _steel, base="#B4B2A0", shade="#76766A", edgeColour="#EEEAD0", cavityColour="#2C2C24", keyColour="#FAF6E0",
        coolColour="#3C4650", key=0.10, rough=0.28, roughVar=0.08, scratches=0.14, scratchColour="#F0ECD0",
        scratchRough=0.12, hammer=False, pits=False, bumpStrength=0.0)),
    # <<< WORKER-A end
    # >>> WORKER-B entries below
    "Goblin | rusty iron": dict(metalness=1.0, bevel=0.0008, flat=True, recipe=_derive(
        scale_recipe(WL.MATERIALS["Ashlands | iron"]["recipe"], RECIPE_K), base="#6C6048", shade="#3A2E22",
        edgeColour="#A08A62", cavityColour="#1E140C", keyColour="#C8A878", rustLo=0.40, rustHi=0.55,
        rustStrength=1.0, rustColour="#6A2E12", rustColour2="#9A5A26", rough=0.5, hammer=False, pits=False,
        bumpStrength=0.0)),
    "Goblin | scrap iron": dict(metalness=1.0, bevel=0.0016, flat=False, recipe=_derive(
        scale_recipe(WL.MATERIALS["Ashlands | iron"]["recipe"], RECIPE_K), base="#58534C", shade="#2E2A26",
        edgeColour="#8C8272", cavityColour="#14100C", keyColour="#B8A88C", rustLo=0.55, rustHi=0.68,
        rustStrength=0.7, rustColour="#4E2810", rustColour2="#7C4A22")),
    "Goblin | rag cord": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=_derive(
        _hide, base="#5C5A3A", shade="#2A2A18", edgeColour="#8A8458", cavityColour="#0E0E06", keyColour="#A8A272",
        coolColour="#2C3020", wrapPitch=0.0105, wrapDark=0.85, bumpStrength=0.9)),
    "Bandit | worn steel": dict(metalness=1.0, bevel=0.0008, flat=True, recipe=_derive(
        _steel, base="#5C6066", shade="#363840", edgeColour="#A8A8A2", cavityColour="#1C1E22", keyColour="#D4C8B4",
        coolColour="#3C4654", key=0.06, rough=0.46, roughVar=0.16, scratches=0.55, scratchColour="#B0B4B8",
        mottle=0.5)),
    "Bandit | plain iron": dict(metalness=1.0, bevel=0.0016, flat=False, recipe=_derive(
        scale_recipe(WL.MATERIALS["Ashlands | iron"]["recipe"], RECIPE_K), base="#5A5650", shade="#34302C",
        edgeColour="#8E877C", cavityColour="#16120E", keyColour="#B8AC94", rustLo=0.60, rustHi=0.72,
        rustStrength=0.45, rough=0.55)),
    "Bandit | rag wrap": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=_derive(
        _hide, base="#6E6450", shade="#3A3226", edgeColour="#9C927A", cavityColour="#161008", keyColour="#B8AC8C",
        coolColour="#2C2E36", wrapPitch=0.0075, wrapDark=0.7, rough=0.85, bumpStrength=0.8)),
    "Dwarf | worn steel": dict(metalness=1.0, bevel=0.0008, flat=True, recipe=_derive(
        _steel, base="#4E5360", shade="#2C2F3A", edgeColour="#9CA2AE", cavityColour="#14161C", keyColour="#C8CCD8",
        coolColour="#2A3650", key=0.08, rough=0.42, roughVar=0.16, scratches=0.40, scratchColour="#A8AEBA",
        mottle=0.35, hammer=False, pits=False, bumpStrength=0.0)),
    "Orc | bone blade": dict(metalness=0.0, bevel=0.0008, flat=True, recipe=_derive(
        _wood, base="#CDBE94", shade="#86744C", edgeColour="#EEE2BC", cavityColour="#34261A", keyColour="#FFF0C8",
        coolColour="#3A3A3C", mottle=0.45, rough=0.55, roughVar=0.12, streak=0.7, streakColour="#7C5E30",
        bumpStrength=0.0, hammer=False, pits=False)),
    # <<< WORKER-B end
    # >>> WORKER-C entries below
    "Undead | corroded iron": dict(metalness=1.0, bevel=0.0008, flat=True, recipe=_derive(
        scale_recipe(WL.MATERIALS["Ashlands | iron"]["recipe"], RECIPE_K), base="#34332E", shade="#1A1A16",
        edgeColour="#6C6A58", cavityColour="#0C0C08", keyColour="#7C7A66", coolColour="#1E2420", mottle=0.9,
        broad=0.8, rust=True, rustScale=10.0, rustLo=0.46, rustHi=0.60, rustCavity=0.95, rustStrength=0.75,
        rustColour="#566650", rustColour2="#5E3C1E", rustRough=0.85, pits=True, pitScale=260.0, pitStrength=0.9,
        rough=0.62, roughVar=0.30, scratches=0.10, scratchColour="#8A9078", hammer=False)),
    "Undead | grave bone": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=_derive(
        _wood, base="#C4B27A", shade="#6E5E36", edgeColour="#E6D8A2", cavityColour="#2A200E", keyColour="#F0E4B0",
        coolColour="#2C3430", mottle=0.8, rough=0.7, streak=0.7, streakColour="#4E4426", bumpStrength=0.45)),
    "Undead | rotten leather": dict(metalness=0.0, bevel=0.0014, flat=False, recipe=_derive(
        _hide, base="#2E2A1C", shade="#12120A", edgeColour="#5A5A3A", cavityColour="#080804", keyColour="#6E6A44",
        coolColour="#1C2622", mottle=0.8, rough=0.92, bumpStrength=0.8)),
    # ---- tusk (orc)
    "Tusk | ivory": dict(metalness=0.0, bevel=0.0008, flat=True, recipe=_derive(
        _wood, base="#D8C58E", shade="#8C7440", edgeColour="#F4E8BC", cavityColour="#3A2A12", keyColour="#FFF0C4",
        coolColour="#3A3A3C", mottle=0.45, rough=0.5, roughVar=0.12, streak=0.85, streakColour="#8A6A30",
        bumpStrength=0.4)),
    "Tusk | dark iron": dict(metalness=1.0, bevel=0.0008, flat=False, recipe=_derive(
        scale_recipe(WL.MATERIALS["Ashlands | iron"]["recipe"], RECIPE_K), base="#3A3836", shade="#232220",
        rustStrength=0.7, scratches=0.22, hammer=False)),
    "Tusk | hide strip": dict(metalness=0.0, bevel=0.0014, flat=False, recipe=_derive(
        _hide, base="#6A4228", shade="#2C170A", edgeColour="#A8764A", rough=0.85, bumpStrength=0.85)),
    # <<< WORKER-C end
}
WL.MATERIALS.update(NEW_MATERIALS)


# ---------------------------------------------------------------- parameter table
# Coordinates are measured from the POMMEL END along +Y (metres) and shifted so the grip middle is y = 0.
# Blade tables use y_local = distance from blade.y0 (hidden inside the guard).
PARAMS = {
    "eldoria-weapon-dagger-human-v1": dict(
        name="Human baselard dagger", arsenalId="H16", arsenalTargetM=None,
        variantNote="long variant, stays (2.2 studs, no arsenal length target); shortened sibling: eldoria-weapon-dagger-human-short-v1 (H17)",
        total=0.616, symmetric=True,
        mats=("Human | blade steel", "Human | bronze", "Human | dark leather"),
        pommel=dict(kind="lathe", mat=1, sides=16, xscale=1.0, smooth=True, profile=(
            (0.0, 0.0), (0.0040, 0.0005), (0.0060, 0.0030), (0.0058, 0.0060), (0.0040, 0.0085), (0.0036, 0.0095),
            (0.0220, 0.0098), (0.0245, 0.0112), (0.0245, 0.0158), (0.0220, 0.0172), (0.0120, 0.0178),
            (0.0105, 0.0200), (0.0108, 0.0400))),
        grip=dict(y0=0.040, y1=0.190, mat=2, sides=8, xscale=0.85, smooth=False,
                  profile=((0.0, 0.0118), (0.025, 0.0130), (0.075, 0.0138), (0.120, 0.0130), (0.150, 0.0116)),
                  wrap=dict(pitch=0.0090, amp=0.0006, ranges=((0.008, 0.142),)),
                  collars=((0.040, 0.047), (0.112, 0.118), (0.183, 0.190)), mat_collar=1),
        guard=dict(kind="bar", y0=0.190, y1=0.206, mat=1,
                   profile=((-0.048, 0.0030, 0.0050), (-0.043, 0.0048, 0.0066), (-0.034, 0.0062, 0.0078),
                            (-0.018, 0.0072, 0.0082), (0.0, 0.0076, 0.0082), (0.018, 0.0072, 0.0082),
                            (0.034, 0.0062, 0.0078), (0.043, 0.0048, 0.0066), (0.048, 0.0030, 0.0050)),
                   ycurve=((0.0, 0.0), (0.028, 0.0), (0.038, -0.0035), (0.048, -0.0110))),
        blade=dict(y0=0.198, tip=0.616, bevelW=0.0030, tb=0.0010, step=0.020, mat=0,
                   half=((0.0, 0.0170), (0.040, 0.0168), (0.130, 0.0150), (0.250, 0.0108), (0.340, 0.0062),
                         (0.386, 0.0028), (0.410, 0.0012)),
                   thick=((0.0, 0.0050), (0.130, 0.0046), (0.270, 0.0036), (0.410, 0.0014)),
                   fuller=dict(y1=0.270, width=0.0060, depth=0.0017, ramp=0.070)),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-elf-v1": dict(
        name="Elf leaf dagger", arsenalId="E05", arsenalTargetM=0.504, total=0.580, symmetric=False,
        mats=("Elf | blade steel", "Elf | silver-gilt", "Elf | pale wood"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.55, smooth=True, profile=(
            (0.0, 0.0), (0.0042, 0.0035), (0.0085, 0.0110), (0.0105, 0.0200), (0.0092, 0.0300), (0.0058, 0.0385),
            (0.0042, 0.0430), (0.0040, 0.0475))),
        grip=dict(y0=0.044, y1=0.150, mat=2, sides=10, xscale=0.90, smooth=True,
                  profile=((0.0, 0.0086), (0.030, 0.0098), (0.060, 0.0096), (0.090, 0.0088), (0.106, 0.0084)),
                  wrap=dict(pitch=0.0120, amp=0.00035, ranges=((0.010, 0.096),)),
                  collars=((0.044, 0.049), (0.145, 0.150)), mat_collar=1),
        guard=dict(kind="bar", y0=0.150, y1=0.166, mat=1,
                   profile=((-0.022, 0.0016, 0.0028), (-0.018, 0.0022, 0.0034), (-0.012, 0.0032, 0.0046),
                            (-0.005, 0.0042, 0.0058), (0.0, 0.0046, 0.0062), (0.005, 0.0042, 0.0058),
                            (0.012, 0.0032, 0.0046), (0.018, 0.0022, 0.0034), (0.022, 0.0016, 0.0028)),
                   ycurve=((0.0, 0.0), (0.006, 0.0010), (0.012, 0.0050), (0.018, 0.0110), (0.022, 0.0170))),
        blade=dict(y0=0.158, tip=0.580, bevelW=0.0022, tb=0.0008, step=0.020, mat=0,
                   half=((0.0, 0.0085), (0.030, 0.0078), (0.060, 0.0082), (0.120, 0.0115), (0.190, 0.0130),
                         (0.250, 0.0120), (0.320, 0.0078), (0.380, 0.0040), (0.410, 0.0015)),
                   thick=((0.0, 0.0044), (0.150, 0.0040), (0.300, 0.0030), (0.410, 0.0012)),
                   bend=((0.0, 0.0), (0.060, 0.0020), (0.150, 0.0070), (0.240, 0.0120), (0.320, 0.0135),
                         (0.380, 0.0115), (0.422, 0.0080)),
                   rib=dict(width=0.30, flat=0.55)),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    # >>> WORKER-A entries below
    "eldoria-weapon-dagger-dwarf-v1": dict(
        name="Dwarf rune dagger", arsenalId="D05", arsenalTargetM=0.504, total=0.540, symmetric=True,
        mats=("Dwarf | dark steel", "Dwarf | rune bronze", "Dwarf | dark wood"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.95, smooth=True, profile=(
            (0.0, 0.0), (0.0120, 0.0020), (0.0215, 0.0080), (0.0240, 0.0150), (0.0225, 0.0230), (0.0150, 0.0300),
            (0.0120, 0.0320), (0.0120, 0.0340))),
        grip=dict(y0=0.034, y1=0.124, mat=2, sides=8, xscale=0.90, smooth=False,
                  profile=((0.0, 0.0136), (0.030, 0.0152), (0.060, 0.0152), (0.090, 0.0138)),
                  collars=((0.034, 0.042), (0.116, 0.124)), mat_collar=1),
        guard=dict(kind="bar", y0=0.124, y1=0.148, mat=1,
                   profile=((-0.040, 0.0060, 0.0070), (-0.035, 0.0090, 0.0100), (-0.024, 0.0105, 0.0116),
                            (-0.010, 0.0110, 0.0120), (0.0, 0.0112, 0.0120), (0.010, 0.0110, 0.0120),
                            (0.024, 0.0105, 0.0116), (0.035, 0.0090, 0.0100), (0.040, 0.0060, 0.0070)),
                   ycurve=((0.0, 0.0), (0.024, 0.0), (0.035, -0.0025), (0.040, -0.0060))),
        blade=dict(y0=0.136, tip=0.540, bevelW=0.0040, tb=0.0014, step=0.020, mat=0,
                   half=((0.0, 0.0210), (0.030, 0.0210), (0.150, 0.0192), (0.250, 0.0158), (0.320, 0.0105),
                         (0.360, 0.0052), (0.390, 0.0018)),
                   thick=((0.0, 0.0072), (0.150, 0.0068), (0.300, 0.0054), (0.390, 0.0022)),
                   fuller=dict(y1=0.300, width=0.0085, depth=0.0026, ramp=0.080),
                   chips=[(0.200, 0.016, 0.0012, 1), (0.285, 0.012, 0.0010, -1)]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-orc-v1": dict(
        name="Orc jagged dirk", arsenalId="O06", arsenalTargetM=0.504, total=0.560, symmetric=True,
        mats=("Orc | rough iron", "Orc | blackened iron", "Orc | bone wrap"),
        pommel=dict(kind="lathe", mat=2, sides=7, xscale=0.80, smooth=False, profile=(
            (0.0, 0.0), (0.0090, 0.0020), (0.0170, 0.0090), (0.0180, 0.0200), (0.0130, 0.0320), (0.0112, 0.0380),
            (0.0112, 0.0400))),
        grip=dict(y0=0.040, y1=0.150, mat=2, sides=7, xscale=0.85, smooth=False,
                  profile=((0.0, 0.0112), (0.030, 0.0128), (0.060, 0.0126), (0.090, 0.0136), (0.110, 0.0120)),
                  wrap=dict(pitch=0.0150, amp=0.0010, ranges=((0.008, 0.100),)),
                  collars=((0.040, 0.046), (0.144, 0.150)), mat_collar=1),
        guard=dict(kind="bar", y0=0.150, y1=0.164, mat=1,
                   profile=((-0.026, 0.0050, 0.0050), (-0.020, 0.0070, 0.0070), (-0.010, 0.0080, 0.0075),
                            (0.0, 0.0085, 0.0075), (0.010, 0.0080, 0.0075), (0.020, 0.0070, 0.0070),
                            (0.026, 0.0050, 0.0050)),
                   ycurve=((0.0, 0.0), (0.010, 0.0), (0.020, 0.0020), (0.026, 0.0060))),
        blade=dict(y0=0.157, tip=0.560, bevelW=0.0035, tb=0.0016, step=0.020, mat=0,
                   half=((0.0, 0.0180), (0.050, 0.0185), (0.150, 0.0175), (0.250, 0.0150), (0.330, 0.0095),
                         (0.375, 0.0040), (0.396, 0.0015)),
                   thick=((0.0, 0.0060), (0.150, 0.0058), (0.300, 0.0045), (0.396, 0.0020)),
                   edge_teeth=[(0.060, 0.260, 0.020, 0.0050, "saw")],
                   chips=[(0.300, 0.020, 0.0040, 1), (0.120, 0.020, 0.0025, -1), (0.225, 0.024, 0.0030, -1)]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-human-throwing-v1": dict(
        name="Human throwing knife", arsenalId="H07", arsenalTargetM=0.392, total=0.392, symmetric=True,
        mats=("Human | blade steel", "Human | bronze", "Human | dark leather"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.55, smooth=True, profile=(
            (0.0, 0.0), (0.0060, 0.0010), (0.0120, 0.0060), (0.0125, 0.0120), (0.0085, 0.0165), (0.0075, 0.0190),
            (0.0100, 0.0225), (0.0100, 0.0275), (0.0085, 0.0320))),
        grip=dict(y0=0.030, y1=0.120, mat=2, sides=8, xscale=0.88, smooth=True,
                  profile=((0.0, 0.0098), (0.025, 0.0108), (0.055, 0.0106), (0.090, 0.0094)),
                  wrap=dict(pitch=0.0080, amp=0.0006, ranges=((0.008, 0.082),)),
                  collars=((0.030, 0.036), (0.114, 0.120)), mat_collar=1),
        guard=dict(kind="bar", y0=0.120, y1=0.130, mat=1,
                   profile=((-0.013, 0.0030, 0.0045), (-0.008, 0.0048, 0.0060), (0.0, 0.0056, 0.0062),
                            (0.008, 0.0048, 0.0060), (0.013, 0.0030, 0.0045))),
        blade=dict(y0=0.124, tip=0.392, bevelW=0.0024, tb=0.0009, step=0.020, mat=0,
                   half=((0.0, 0.0085), (0.030, 0.0120), (0.080, 0.0172), (0.130, 0.0170), (0.190, 0.0115),
                         (0.235, 0.0058), (0.260, 0.0016)),
                   thick=((0.0, 0.0050), (0.120, 0.0046), (0.200, 0.0032), (0.268, 0.0012))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-elf-thorn-v1": dict(
        name="Elf thorn knife", arsenalId="E06", arsenalTargetM=0.448, total=0.448, symmetric=False,
        mats=("Elf | blade steel", "Elf | silver-gilt", "Elf | pale wood"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.70, smooth=True, profile=(
            (0.0, 0.0), (0.0040, 0.0015), (0.0080, 0.0070), (0.0090, 0.0140), (0.0065, 0.0210), (0.0050, 0.0270),
            (0.0046, 0.0320))),
        grip=dict(y0=0.030, y1=0.115, mat=2, sides=10, xscale=0.90, smooth=True,
                  profile=((0.0, 0.0084), (0.025, 0.0096), (0.055, 0.0094), (0.085, 0.0086)),
                  wrap=dict(pitch=0.0110, amp=0.0003, ranges=((0.008, 0.078),)),
                  collars=((0.030, 0.035), (0.110, 0.115)), mat_collar=1),
        guard=dict(kind="bar", y0=0.115, y1=0.127, mat=1,
                   profile=((-0.018, 0.0020, 0.0030), (-0.012, 0.0032, 0.0044), (-0.005, 0.0042, 0.0054),
                            (0.0, 0.0044, 0.0056), (0.005, 0.0042, 0.0054), (0.012, 0.0032, 0.0044),
                            (0.018, 0.0020, 0.0030)),
                   ycurve=((0.0, 0.0), (0.008, 0.0010), (0.013, 0.0045), (0.018, 0.0110))),
        blade=dict(y0=0.121, tip=0.448, bevelW=0.0022, tb=0.0008, step=0.020, mat=0, section="lens",
                   half=((0.0, 0.0085), (0.030, 0.0090), (0.080, 0.0140), (0.140, 0.0145), (0.210, 0.0110),
                         (0.270, 0.0060), (0.318, 0.0014)),
                   thick=((0.0, 0.0044), (0.150, 0.0040), (0.280, 0.0020), (0.327, 0.0008)),
                   bend=((0.0, 0.0), (0.060, 0.0020), (0.120, 0.0080), (0.200, 0.0220), (0.270, 0.0420),
                         (0.318, 0.0580), (0.327, 0.0640)),
                   chips=[(0.165, 0.024, 0.0036, -1)]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-elf-stiletto-v1": dict(
        name="Elf silk stiletto", arsenalId="E07", arsenalTargetM=0.476, total=0.476, symmetric=True,
        mats=("Elf | blade steel", "Elf | fine silver", "Elf | pale wood"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.45, smooth=True, profile=(
            (0.0, 0.0), (0.0030, 0.0030), (0.0075, 0.0100), (0.0090, 0.0170), (0.0070, 0.0260), (0.0045, 0.0330),
            (0.0040, 0.0380))),
        grip=dict(y0=0.036, y1=0.170, mat=2, sides=10, xscale=0.92, smooth=True,
                  profile=((0.0, 0.0068), (0.040, 0.0080), (0.090, 0.0076), (0.134, 0.0068)),
                  wrap=dict(pitch=0.0085, amp=0.0006, ranges=((0.008, 0.050), (0.060, 0.098), (0.108, 0.126))),
                  collars=((0.036, 0.041), (0.053, 0.058), (0.101, 0.106), (0.129, 0.134)), mat_collar=1),
        guard=dict(kind="disc", y0=0.170, y1=0.177, mat=1, radius=0.019, sides=16),
        blade=dict(y0=0.173, tip=0.476, bevelW=0.0020, tb=0.0008, step=0.020, mat=0, section="round",
                   half=((0.0, 0.0056), (0.050, 0.0058), (0.150, 0.0050), (0.230, 0.0036), (0.280, 0.0018),
                         (0.296, 0.0008)),
                   thick=((0.0, 0.0052), (0.050, 0.0054), (0.150, 0.0047), (0.230, 0.0034), (0.280, 0.0017),
                          (0.296, 0.0007))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    # <<< WORKER-A end
    # >>> WORKER-B entries below
    "eldoria-weapon-dagger-goblin-v1": dict(
        name="Goblin fang dagger", arsenalId="G05", arsenalTargetM=0.364, total=0.390, symmetric=False,
        mats=("Goblin | rusty iron", "Goblin | scrap iron", "Goblin | rag cord"),
        pommel=dict(kind="lathe", mat=1, sides=8, xscale=0.8, smooth=True, profile=(
            (0.0, 0.0), (0.0040, 0.0010), (0.0085, 0.0060), (0.0090, 0.0120), (0.0060, 0.0180), (0.0042, 0.0225),
            (0.0042, 0.0290))),
        grip=dict(y0=0.026, y1=0.112, mat=2, sides=8, xscale=0.85, smooth=True,
                  profile=((0.0, 0.0095), (0.015, 0.0118), (0.035, 0.0100), (0.055, 0.0125), (0.075, 0.0102),
                           (0.086, 0.0090)),
                  wrap=dict(pitch=0.0110, amp=0.0012, ranges=((0.006, 0.080),)),
                  collars=((0.026, 0.031), (0.107, 0.112)), mat_collar=1),
        guard=dict(kind="bar", y0=0.112, y1=0.126, mat=1,
                   profile=((-0.020, 0.0030, 0.0040), (-0.012, 0.0045, 0.0055), (0.0, 0.0055, 0.0060),
                            (0.012, 0.0045, 0.0055), (0.020, 0.0030, 0.0040)),
                   ycurve=((0.0, 0.0), (0.012, 0.0), (0.020, -0.0060))),
        # blade tables scaled x0.75 along y (row G05 1.30 studs; aim 1.39): length retune, grip/guard/pommel unchanged
        blade=dict(y0=0.120, tip=0.390, bevelW=0.0022, tb=0.0008, step=0.020, mat=0,
                   half=((0.0, 0.0095), (0.0225, 0.0110), (0.060, 0.0195), (0.1125, 0.0205), (0.1725, 0.0155),
                         (0.225, 0.0085), (0.2625, 0.0012)),
                   thick=((0.0, 0.0040), (0.1125, 0.0036), (0.225, 0.0024), (0.2625, 0.0010)),
                   bend=((0.0, 0.0), (0.0375, -0.0015), (0.090, 0.0045), (0.150, 0.0090), (0.210, 0.0030),
                         (0.2625, -0.0090)),
                   edge_teeth=[(0.0375, 0.2325, 0.018, 0.0040, "wave")],
                   spine_teeth=[(0.075, 0.225, 0.0225, 0.0032, "saw")]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-bandit-v1": dict(
        name="Bandit working knife", arsenalId="B11", arsenalTargetM=None, total=0.616, symmetric=True,
        variantNote="long variant, stays (2.2 studs, no arsenal length target); shortened sibling: eldoria-weapon-dagger-bandit-short-v1 (B12)",
        mats=("Bandit | worn steel", "Bandit | plain iron", "Bandit | rag wrap"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.9, smooth=True, profile=(
            (0.0, 0.0), (0.0060, 0.0004), (0.0130, 0.0030), (0.0140, 0.0080), (0.0120, 0.0120), (0.0085, 0.0135),
            (0.0085, 0.0220))),
        grip=dict(y0=0.020, y1=0.125, mat=2, sides=8, xscale=0.85, smooth=True,
                  profile=((0.0, 0.0100), (0.020, 0.0120), (0.050, 0.0125), (0.080, 0.0120), (0.105, 0.0105)),
                  wrap=dict(pitch=0.0075, amp=0.0007, ranges=((0.006, 0.080), (0.088, 0.099))),
                  collars=((0.020, 0.025),), mat_collar=1),
        guard=dict(kind="bar", y0=0.125, y1=0.139, mat=1,
                   profile=((-0.034, 0.0035, 0.0045), (-0.022, 0.0050, 0.0060), (0.0, 0.0058, 0.0065),
                            (0.022, 0.0050, 0.0060), (0.034, 0.0035, 0.0045))),
        blade=dict(y0=0.131, tip=0.616, bevelW=0.0026, tb=0.0009, step=0.020, mat=0,
                   half=((0.0, 0.0215), (0.030, 0.0225), (0.120, 0.0225), (0.280, 0.0215), (0.380, 0.0190),
                         (0.440, 0.0120), (0.476, 0.0040)),
                   thick=((0.0, 0.0050), (0.200, 0.0046), (0.400, 0.0034), (0.476, 0.0016)),
                   clip=(0.28, 0.0190),
                   chips=[(0.16, 0.016, 0.0030), (0.24, 0.012, 0.0040), (0.32, 0.018, 0.0050), (0.39, 0.012, 0.0030)],
                   edge_teeth=[(0.10, 0.42, 0.045, 0.0016, "chip")]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-dwarf-mining-v1": dict(
        name="Dwarf mining knife", arsenalId="D06", arsenalTargetM=0.476, total=0.476, symmetric=True,
        mats=("Dwarf | worn steel", "Dwarf | rune bronze", "Dwarf | dark wood"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.95, smooth=True, profile=(
            (0.0, 0.0070), (0.0090, 0.0030), (0.0190, 0.0004), (0.0245, 0.0060), (0.0250, 0.0160), (0.0210, 0.0250),
            (0.0150, 0.0290), (0.0140, 0.0320))),
        grip=dict(y0=0.032, y1=0.150, mat=2, sides=8, xscale=0.90, smooth=False,
                  profile=((0.0, 0.0150), (0.030, 0.0172), (0.060, 0.0178), (0.090, 0.0170), (0.118, 0.0158)),
                  collars=((0.032, 0.040), (0.142, 0.150)), mat_collar=1),
        guard=dict(kind="bar", y0=0.150, y1=0.172, mat=1,
                   profile=((-0.032, 0.0070, 0.0070), (-0.028, 0.0110, 0.0105), (-0.016, 0.0125, 0.0115),
                            (0.0, 0.0130, 0.0120), (0.016, 0.0125, 0.0115), (0.028, 0.0110, 0.0105),
                            (0.032, 0.0070, 0.0070)),
                   ycurve=((0.0, 0.0), (0.020, 0.0), (0.032, -0.0030))),
        blade=dict(y0=0.162, tip=0.476, bevelW=0.0045, tb=0.0016, step=0.020, mat=0,
                   half=((0.0, 0.0200), (0.030, 0.0205), (0.150, 0.0200), (0.220, 0.0185), (0.270, 0.0140),
                         (0.300, 0.0070), (0.312, 0.0025)),
                   thick=((0.0, 0.0085), (0.150, 0.0080), (0.270, 0.0060), (0.312, 0.0028)),
                   chips=[(0.080, 0.012, 0.0010, -1), (0.120, 0.018, 0.0018, 1), (0.190, 0.014, 0.0014, -1),
                          (0.245, 0.020, 0.0022, 1)]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-dwarf-chisel-v1": dict(
        name="Dwarf chisel dagger", arsenalId="D07", arsenalTargetM=0.448, total=0.448, symmetric=True,
        mats=("Dwarf | worn steel", "Dwarf | rune bronze", "Dwarf | dark wood"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.95, smooth=True, profile=(
            (0.0, 0.0), (0.0120, 0.0020), (0.0215, 0.0080), (0.0240, 0.0150), (0.0225, 0.0230), (0.0150, 0.0300),
            (0.0120, 0.0320), (0.0120, 0.0340))),
        grip=dict(y0=0.034, y1=0.122, mat=2, sides=8, xscale=0.90, smooth=False,
                  profile=((0.0, 0.0128), (0.030, 0.0142), (0.060, 0.0142), (0.088, 0.0130)),
                  collars=((0.034, 0.042), (0.114, 0.122)), mat_collar=1),
        guard=dict(kind="bar", y0=0.122, y1=0.138, mat=1,
                   profile=((-0.026, 0.0060, 0.0070), (-0.022, 0.0085, 0.0095), (-0.012, 0.0100, 0.0110),
                            (0.0, 0.0104, 0.0112), (0.012, 0.0100, 0.0110), (0.022, 0.0085, 0.0095),
                            (0.026, 0.0060, 0.0070))),
        blade=dict(y0=0.130, tip=0.448, bevelW=0.0036, tb=0.0014, step=0.020, mat=0,
                   half=((0.0, 0.0150), (0.030, 0.0155), (0.200, 0.0152), (0.290, 0.0148), (0.315, 0.0145)),
                   thick=((0.0, 0.0070), (0.150, 0.0066), (0.240, 0.0050), (0.315, 0.0020)),
                   fuller=dict(y1=0.200, width=0.0045, depth=0.0016, ramp=0.060),
                   clip=(0.262, 0.0140)),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-orc-bone-v1": dict(
        name="Orc bone knife", arsenalId="O05", arsenalTargetM=0.476, total=0.476, symmetric=True,
        mats=("Orc | bone blade", "Orc | blackened iron", "Orc | bone wrap"),
        pommel=dict(kind="lathe", mat=2, sides=8, xscale=0.85, smooth=False, profile=(
            (0.0, 0.0), (0.0090, 0.0020), (0.0175, 0.0080), (0.0170, 0.0150), (0.0100, 0.0200), (0.0105, 0.0250),
            (0.0185, 0.0310), (0.0185, 0.0380), (0.0120, 0.0430), (0.0112, 0.0450))),
        grip=dict(y0=0.045, y1=0.140, mat=2, sides=7, xscale=0.85, smooth=False,
                  profile=((0.0, 0.0112), (0.025, 0.0128), (0.055, 0.0124), (0.080, 0.0134), (0.095, 0.0118)),
                  wrap=dict(pitch=0.0140, amp=0.0010, ranges=((0.008, 0.088),)),
                  collars=((0.045, 0.051), (0.134, 0.140)), mat_collar=1),
        guard=dict(kind="bar", y0=0.140, y1=0.154, mat=1,
                   profile=((-0.024, 0.0050, 0.0050), (-0.018, 0.0070, 0.0070), (-0.008, 0.0082, 0.0075),
                            (0.0, 0.0085, 0.0075), (0.008, 0.0082, 0.0075), (0.018, 0.0070, 0.0070),
                            (0.024, 0.0050, 0.0050))),
        blade=dict(y0=0.147, tip=0.476, bevelW=0.0040, tb=0.0016, step=0.020, mat=0,
                   half=((0.0, 0.0170), (0.040, 0.0185), (0.140, 0.0185), (0.240, 0.0160), (0.290, 0.0100),
                         (0.320, 0.0040), (0.327, 0.0012)),
                   thick=((0.0, 0.0062), (0.150, 0.0058), (0.300, 0.0036), (0.327, 0.0014)),
                   chips=[(0.100, 0.034, 0.0075, 1), (0.175, 0.034, 0.0080, 1), (0.245, 0.030, 0.0070, 1),
                          (0.130, 0.026, 0.0055, -1), (0.215, 0.026, 0.0060, -1)]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    # <<< WORKER-B end
    # >>> WORKER-C entries below
    "eldoria-weapon-dagger-undead-v1": dict(
        name="Undead grave dagger", arsenalId="U04", arsenalTargetM=0.476, total=0.505, symmetric=False,
        mats=("Undead | corroded iron", "Undead | grave bone", "Undead | rotten leather"),
        pommel=dict(kind="lathe", mat=1, sides=10, xscale=0.9, smooth=True, profile=(
            (0.0, 0.0), (0.0060, 0.0010), (0.0115, 0.0060), (0.0130, 0.0120), (0.0092, 0.0170), (0.0078, 0.0195),
            (0.0112, 0.0235), (0.0128, 0.0290), (0.0098, 0.0350), (0.0092, 0.0400))),
        grip=dict(y0=0.040, y1=0.135, mat=1, sides=8, xscale=0.88, smooth=True,
                  profile=((0.0, 0.0092), (0.020, 0.0102), (0.045, 0.0090), (0.065, 0.0100), (0.095, 0.0086)),
                  wrap=dict(pitch=0.0100, amp=0.0006, ranges=((0.012, 0.082),)),
                  collars=((0.040, 0.049), (0.060, 0.074), (0.128, 0.135)), mat_collar=2),
        guard=dict(kind="bar", y0=0.135, y1=0.151, mat=0,
                   profile=((-0.031, 0.0030, 0.0052), (-0.024, 0.0046, 0.0068), (-0.011, 0.0064, 0.0078),
                            (0.0, 0.0070, 0.0082), (0.012, 0.0062, 0.0078), (0.021, 0.0042, 0.0060),
                            (0.025, 0.0026, 0.0046)),
                   ycurve=((0.0, 0.0), (0.016, 0.0), (0.025, -0.0060), (0.031, -0.0130))),
        blade=dict(y0=0.143, tip=0.505, bevelW=0.0026, tb=0.0009, step=0.020, mat=0,
                   half=((0.0, 0.0160), (0.040, 0.0159), (0.120, 0.0150), (0.220, 0.0132), (0.300, 0.0112),
                         (0.340, 0.0100)),
                   thick=((0.0, 0.0048), (0.150, 0.0044), (0.300, 0.0036), (0.340, 0.0030)),
                   bend=((0.0, 0.0), (0.060, 0.0010), (0.140, 0.0050), (0.220, 0.0125), (0.300, 0.0240),
                         (0.340, 0.0300), (0.362, 0.0330)),
                   edge_teeth=[(0.050, 0.280, 0.055, 0.0042, "chip", 1)],
                   spine_teeth=[(0.090, 0.320, 0.070, 0.0032, "chip", -1)],
                   chips=[(0.120, 0.030, 0.0068, 1), (0.200, 0.028, 0.0062, -1), (0.285, 0.040, 0.0085, 1),
                          (0.322, 0.025, 0.0055, -1)]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-tusk-v1": dict(
        name="Tusk dagger", arsenalId="O07", arsenalTargetM=0.476, total=0.500, symmetric=False,
        mats=("Tusk | ivory", "Tusk | dark iron", "Tusk | hide strip"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.95, smooth=False, profile=(
            (0.0, 0.0), (0.0060, 0.0010), (0.0108, 0.0070), (0.0108, 0.0160), (0.0082, 0.0235), (0.0098, 0.0320))),
        grip=dict(y0=0.032, y1=0.118, mat=2, sides=10, xscale=0.92, smooth=False,
                  profile=((0.0, 0.0098), (0.030, 0.0108), (0.060, 0.0106), (0.086, 0.0114)),
                  wrap=dict(pitch=0.0080, amp=0.0008, ranges=((0.010, 0.076),)),
                  collars=((0.032, 0.040), (0.108, 0.118)), mat_collar=1),
        guard=dict(kind="bar", y0=0.118, y1=0.134, mat=0,
                   profile=((-0.026, 0.0045, 0.0050), (-0.018, 0.0085, 0.0075), (-0.008, 0.0125, 0.0080),
                            (0.0, 0.0130, 0.0080), (0.008, 0.0125, 0.0080), (0.018, 0.0085, 0.0075),
                            (0.026, 0.0045, 0.0050))),
        blade=dict(y0=0.126, tip=0.500, bevelW=0.0030, tb=0.0010, step=0.020, mat=0, section="round",
                   half=tuple((round(0.02 * i, 4), round(0.0150 * (1 - 0.02 * i / 0.378) ** 0.80
                                                          + 0.0009 * (1 - 0.02 * i / 0.378) ** 0.5
                                                          * (1 if i % 2 else -1)
                                                          + 0.0009 * (1 - 0.02 * i / 0.378), 5)) for i in range(19)),
                   thick=tuple((round(0.02 * i, 4), round(0.90 * (0.0150 * (1 - 0.02 * i / 0.378) ** 0.80
                                                                  + 0.0009 * (1 - 0.02 * i / 0.378) ** 0.5
                                                                  * (1 if i % 2 else -1)
                                                                  + 0.0009 * (1 - 0.02 * i / 0.378)), 5))
                               for i in range(19)),
                   bend=tuple((round(0.042 * i, 4), round(0.100 * (0.042 * i / 0.378) ** 2.0, 5)) for i in range(10))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-goblin-shiv-v1": dict(
        name="Goblin rusty shiv", arsenalId="G03", arsenalTargetM=0.392, total=0.392, symmetric=False,
        mats=("Goblin | rusty iron", "Goblin | scrap iron", "Goblin | rag cord"),
        pommel=dict(kind="lathe", mat=1, sides=8, xscale=0.85, smooth=False, profile=(
            (0.0, 0.0), (0.0050, 0.0006), (0.0085, 0.0030), (0.0042, 0.0072), (0.0034, 0.0130), (0.0034, 0.0240))),
        grip=dict(y0=0.020, y1=0.096, mat=2, sides=8, xscale=0.85, smooth=True,
                  profile=((0.0, 0.0086), (0.012, 0.0112), (0.028, 0.0090), (0.044, 0.0122), (0.060, 0.0094),
                           (0.076, 0.0100)),
                  wrap=dict(pitch=0.0125, amp=0.0014, ranges=((0.006, 0.070),)),
                  collars=((0.020, 0.025),), mat_collar=1),
        guard=dict(kind="bar", y0=0.096, y1=0.104, mat=1,
                   profile=((-0.013, 0.0030, 0.0036), (-0.007, 0.0040, 0.0046), (0.0, 0.0046, 0.0050),
                            (0.007, 0.0040, 0.0046), (0.013, 0.0030, 0.0036)),
                   ycurve=((0.0, 0.0), (0.007, 0.0), (0.013, -0.0030))),
        blade=dict(y0=0.100, tip=0.392, bevelW=0.0016, tb=0.0006, step=0.020, mat=0,
                   half=((0.0, 0.0092), (0.030, 0.0096), (0.120, 0.0088), (0.210, 0.0062), (0.270, 0.0030),
                         (0.288, 0.0010)),
                   thick=((0.0, 0.0034), (0.150, 0.0030), (0.288, 0.0011)),
                   bend=((0.0, 0.0), (0.060, 0.0020), (0.120, -0.0040), (0.190, 0.0060), (0.250, 0.0170),
                         (0.292, 0.0240)),
                   chips=[(0.170, 0.022, 0.0016, -1)]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-goblin-hook-v1": dict(
        name="Goblin hook knife", arsenalId="G04", arsenalTargetM=0.420, total=0.420, symmetric=False,
        ownerPending="OPEN owner decision: arsenal row G04 asks for a hooked blade; this model is a gently curved sabre-like blade with a hooked tip. Shape left as is until the owner answers",
        mats=("Goblin | rusty iron", "Goblin | scrap iron", "Undead | grave bone"),
        pommel=dict(kind="lathe", mat=2, sides=8, xscale=0.9, smooth=False, profile=(
            (0.0, 0.0), (0.0060, 0.0010), (0.0105, 0.0060), (0.0100, 0.0130), (0.0075, 0.0200), (0.0092, 0.0262),
            (0.0095, 0.0310))),
        grip=dict(y0=0.030, y1=0.115, mat=2, sides=8, xscale=0.88, smooth=False,
                  profile=((0.0, 0.0092), (0.030, 0.0106), (0.060, 0.0104), (0.085, 0.0098)),
                  wrap=dict(pitch=0.0140, amp=0.0015, ranges=((0.008, 0.076),)),
                  collars=((0.030, 0.036), (0.109, 0.115)), mat_collar=1),
        guard=dict(kind="bar", y0=0.115, y1=0.126, mat=1,
                   profile=((-0.017, 0.0034, 0.0044), (-0.010, 0.0050, 0.0058), (0.0, 0.0060, 0.0064),
                            (0.010, 0.0050, 0.0058), (0.017, 0.0034, 0.0044)),
                   ycurve=((0.0, 0.0), (0.010, 0.0), (0.017, 0.0030))),
        blade=dict(y0=0.121, tip=0.420, bevelW=0.0020, tb=0.0007, step=0.020, mat=0,
                   half=((0.0, 0.0108), (0.040, 0.0112), (0.150, 0.0098), (0.230, 0.0080), (0.270, 0.0054),
                         (0.290, 0.0032), (0.296, 0.0012)),
                   thick=((0.0, 0.0040), (0.150, 0.0036), (0.296, 0.0014)),
                   bend=((0.0, 0.0), (0.080, 0.0010), (0.160, 0.0030), (0.220, 0.0105), (0.260, 0.0260),
                         (0.285, 0.0420), (0.299, 0.0520)),
                   edge_teeth=[(0.190, 0.250, 0.060, 0.0036, "saw", 1)]),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-bandit-boot-v1": dict(
        name="Bandit boot knife", arsenalId="B05", arsenalTargetM=0.420, total=0.420, symmetric=True,
        mats=("Bandit | worn steel", "Bandit | plain iron", "Bandit | rag wrap"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=0.95, smooth=True, profile=(
            (0.0, 0.0), (0.0050, 0.0004), (0.0082, 0.0030), (0.0092, 0.0070), (0.0082, 0.0110), (0.0050, 0.0136),
            (0.0042, 0.0160), (0.0042, 0.0200))),
        grip=dict(y0=0.016, y1=0.098, mat=2, sides=8, xscale=0.85, smooth=True,
                  profile=((0.0, 0.0094), (0.020, 0.0108), (0.045, 0.0112), (0.070, 0.0108), (0.082, 0.0100)),
                  wrap=dict(pitch=0.0070, amp=0.0006, ranges=((0.006, 0.076),)),
                  collars=((0.016, 0.021),), mat_collar=1),
        guard=dict(kind="bar", y0=0.098, y1=0.110, mat=1,
                   profile=((-0.021, 0.0030, 0.0040), (-0.013, 0.0046, 0.0056), (0.0, 0.0054, 0.0062),
                            (0.013, 0.0046, 0.0056), (0.021, 0.0030, 0.0040))),
        blade=dict(y0=0.104, tip=0.420, bevelW=0.0024, tb=0.0009, step=0.020, mat=0,
                   half=((0.0, 0.0130), (0.030, 0.0142), (0.100, 0.0152), (0.170, 0.0150), (0.230, 0.0126),
                         (0.280, 0.0072), (0.305, 0.0024)),
                   thick=((0.0, 0.0050), (0.150, 0.0046), (0.305, 0.0020))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-dagger-bandit-stiletto-v1": dict(
        name="Bandit stiletto", arsenalId="B04", arsenalTargetM=0.476, total=0.476, symmetric=True,
        mats=("Bandit | worn steel", "Bandit | plain iron", "Bandit | rag wrap"),
        pommel=dict(kind="lathe", mat=1, sides=12, xscale=1.0, smooth=True, profile=(
            (0.0, 0.0), (0.0050, 0.0006), (0.0090, 0.0028), (0.0108, 0.0066), (0.0105, 0.0100), (0.0080, 0.0140),
            (0.0042, 0.0165), (0.0034, 0.0190), (0.0034, 0.0280))),
        grip=dict(y0=0.026, y1=0.125, mat=2, sides=8, xscale=0.88, smooth=True,
                  profile=((0.0, 0.0078), (0.025, 0.0088), (0.055, 0.0090), (0.085, 0.0084), (0.099, 0.0080)),
                  wrap=dict(pitch=0.0072, amp=0.0004, ranges=((0.006, 0.092),)),
                  collars=((0.026, 0.031), (0.120, 0.125)), mat_collar=1),
        guard=dict(kind="bar", y0=0.125, y1=0.134, mat=1,
                   profile=((-0.022, 0.0026, 0.0034), (-0.013, 0.0036, 0.0046), (0.0, 0.0042, 0.0052),
                            (0.013, 0.0036, 0.0046), (0.022, 0.0026, 0.0034))),
        blade=dict(y0=0.130, tip=0.476, bevelW=0.0050, tb=0.0004, step=0.020, mat=0,
                   half=((0.0, 0.0096), (0.040, 0.0092), (0.150, 0.0068), (0.250, 0.0040), (0.335, 0.0012)),
                   thick=((0.0, 0.0046), (0.150, 0.0040), (0.335, 0.0012))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    # <<< WORKER-C end
}


def derive_short(src_id, new_id, name, arsenal_id, target_m, note):
    """Shortened sibling of an existing dagger: only the blade is shortened (blade y tables scaled by k,
    widths/thicknesses unchanged); pommel, grip and guard are copied as they are."""
    P = copy.deepcopy(PARAMS[src_id])
    B = P["blade"]
    old_len = B["tip"] - B["y0"]
    delta = P["total"] - target_m
    k = (old_len - delta) / old_len
    B["tip"] = round(B["tip"] - delta, 5)
    for key in ("half", "thick", "bend"):
        if key in B:
            B[key] = tuple((round(y * k, 5), v) for y, v in B[key])
    if "chips" in B:
        B["chips"] = [(round(c[0] * k, 5),) + tuple(c[1:]) for c in B["chips"]]
    if "edge_teeth" in B:
        B["edge_teeth"] = [(round(t[0] * k, 5), round(t[1] * k, 5)) + tuple(t[2:]) for t in B["edge_teeth"]]
    if "clip" in B:
        B["clip"] = (round(B["clip"][0] * k, 5), B["clip"][1])
    if "fuller" in B:
        f = dict(B["fuller"])
        f["y1"] = round(f["y1"] * k, 5)
        f["ramp"] = round(f["ramp"] * k, 5)
        B["fuller"] = f
    P.update(name=name, arsenalId=arsenal_id, arsenalTargetM=target_m, total=target_m,
             variantOf=src_id, variantNote=note)
    PARAMS[new_id] = P


derive_short("eldoria-weapon-dagger-human-v1", "eldoria-weapon-dagger-human-short-v1", "Human short baselard dagger",
             "H17", 0.504, "shortened sibling of eldoria-weapon-dagger-human-v1 (H16, long variant, stays): blade shortened only")
derive_short("eldoria-weapon-dagger-bandit-v1", "eldoria-weapon-dagger-bandit-short-v1", "Bandit short working knife",
             "B12", 0.476, "shortened sibling of eldoria-weapon-dagger-bandit-v1 (B11, long variant, stays): blade shortened only")


def asset_id_ok(aid):
    if aid not in PARAMS:
        raise SystemExit(f"unknown id {aid!r}; known: {sorted(PARAMS)}")


# ---------------------------------------------------------------- geometry helpers
def catmull(table, y):
    """Catmull-Rom (C1) interpolation over ((y, value), ...); end tangents by duplication."""
    if y <= table[0][0]:
        return table[0][1]
    if y >= table[-1][0]:
        return table[-1][1]
    for i in range(len(table) - 1):
        y1, v1 = table[i]
        y2, v2 = table[i + 1]
        if y <= y2:
            v0 = table[i - 1][1] if i > 0 else v1
            v3 = table[i + 2][1] if i + 2 < len(table) else v2
            u = (y - y1) / (y2 - y1)
            return 0.5 * ((2 * v1) + (-v0 + v2) * u + (2 * v0 - 5 * v1 + 4 * v2 - v3) * u * u
                          + (-v0 + 3 * v1 - 3 * v2 + v3) * u ** 3)
    return table[-1][1]


TOOTH_SHAPES = ("saw", "wave", "chip")
SECTIONS = ("flat", "lens", "round")
_TOOTH_FRACS = {"saw": (0.0, 0.85), "wave": (0.0, 0.25, 0.5, 0.75), "chip": (0.0, 0.3, 0.5, 0.7)}
CLIP_NODES = 6


def tooth_phase(shape, u):
    """Tooth profile 0..1 over one pitch (u in [0, 1)); 0 at both ends so the pattern is continuous."""
    if shape == "saw":
        return u / 0.85 if u < 0.85 else (1.0 - u) / 0.15
    if shape == "wave":
        return 0.5 - 0.5 * math.cos(2.0 * math.pi * u)
    if shape == "chip":
        return 0.5 - 0.5 * math.cos(2.0 * math.pi * (u - 0.3) / 0.4) if 0.3 <= u <= 0.7 else 0.0
    raise ValueError(f"unknown tooth shape {shape!r}; use one of {TOOTH_SHAPES}")


def _tooth_entries(bp, key, default_side):
    for e in bp.get(key, ()):
        ys, ye, pitch, depth, shape = e[:5]
        if shape not in TOOTH_SHAPES:
            raise ValueError(f"{key}: unknown tooth shape {shape!r}; use one of {TOOTH_SHAPES}")
        if pitch <= 0 or ye <= ys:
            raise ValueError(f"{key}: need pitch > 0 and y_end > y_start, got {e!r}")
        yield ys, ye, pitch, depth, shape, (e[5] if len(e) > 5 else default_side)


def _chip_entries(bp):
    for e in bp.get("chips", ()):
        yield e[0], e[1], e[2], (e[3] if len(e) > 3 else 1)


def blade_extra_nodes(bp, ylast):
    """Extra ring stations for the optional tooth / chip / clip keys (empty set when none is present)."""
    nodes = set()
    for key, side in (("edge_teeth", 1), ("spine_teeth", -1)):
        for ys, ye, pitch, _d, shape, _s in _tooth_entries(bp, key, side):
            nodes.add(round(ys, 6))
            nodes.add(round(ye, 6))
            for k in range(int(math.ceil((ye - ys) / pitch)) + 1):
                for f in _TOOTH_FRACS[shape]:
                    nodes.add(round(ys + (k + f) * pitch, 6))
    for yc, w, _d, _s in _chip_entries(bp):
        nodes |= {round(yc + f * w, 6) for f in (-0.5, -0.25, 0.0, 0.25, 0.5)}
    if "clip" in bp:
        ys = bp["clip"][0]
        nodes |= {round(ys + (ylast - ys) * i / CLIP_NODES, 6) for i in range(CLIP_NODES + 1)}
    return {y for y in nodes if 0.0 <= y <= ylast}


def tooth_cut(bp, yl):
    """(cut_left, cut_right) metres removed from the -Z / +Z half widths at yl by teeth, chips and clip."""
    cl = cr = 0.0
    for key, side in (("edge_teeth", 1), ("spine_teeth", -1)):
        for ys, ye, pitch, depth, shape, sd in _tooth_entries(bp, key, side):
            if ys <= yl <= ye:
                d = depth * tooth_phase(shape, ((yl - ys) / pitch) % 1.0)
                if sd in (-1, 0):
                    cl += d
                if sd in (0, 1):
                    cr += d
    for yc, w, depth, sd in _chip_entries(bp):
        if abs(yl - yc) < w / 2:
            d = depth * 0.5 * (1.0 + math.cos(math.pi * (yl - yc) / (w / 2)))
            if sd in (-1, 0):
                cl += d
            if sd in (0, 1):
                cr += d
    if "clip" in bp:
        ys, drop = bp["clip"]
        ylast = bp["half"][-1][0]
        if yl > ys:
            u = min(1.0, (yl - ys) / (ylast - ys))
            cl += drop * (1.0 - (1.0 - u) ** 2)  # concave: fast drop first, then flattens toward the tip
    return cl, cr


def blade_ys(bp):
    ylast = bp["half"][-1][0]
    nodes = {round(y, 6) for tb_ in ("half", "thick") for y, _ in bp[tb_]}
    if "bend" in bp:
        nodes |= {round(y, 6) for y, _ in bp["bend"] if y <= ylast}
    if "teeth" in bp:
        nodes |= {round(y, 6) for y, _ in bp["teeth"]["table"] if y <= ylast}
    nodes |= blade_extra_nodes(bp, ylast)
    n = int(ylast / bp["step"])
    nodes |= {round(i * bp["step"], 6) for i in range(n + 1)}
    return sorted(y for y in nodes if y <= ylast + 1e-9)


def blade_section(bp, yl):
    """Half section (+x side) from z=-wl to z=+wr as (x, z) tuples, plus the centre-line z offset."""
    w = interp(bp["half"], yl)
    t = interp(bp["thick"], yl)
    wl = wr = w
    if "teeth" in bp:
        dz = interp(bp["teeth"]["table"], yl)
        if bp["teeth"].get("side", 0) in (0, -1):
            wl += dz
        if bp["teeth"].get("side", 0) in (0, 1):
            wr += dz
    if any(k in bp for k in ("edge_teeth", "spine_teeth", "chips", "clip")):
        cl, cr = tooth_cut(bp, yl)
        floor = 0.0006 if "clip" in bp else 0.3 * w  # teeth keep >= 30 % width; a clip may cut deeper, never to zero
        wl, wr = max(wl - cl, floor), max(wr - cr, floor)
    sect = bp.get("section", "flat")
    if sect not in SECTIONS:
        raise ValueError(f"unknown blade section {sect!r}; use one of {SECTIONS}")
    if sect != "flat":
        # same 5 half-ring points as the plain flat blade (8-point ring); fuller / rib ignored
        zc, a = 0.5 * (wr - wl), 0.5 * (wl + wr)
        if sect == "round":
            ss = [(-math.cos(math.pi * k / 4), t * math.sin(math.pi * k / 4)) for k in range(5)]
        else:
            ss = [(s, t * (1.0 - s * s)) for s in (-1.0, -0.55, 0.0, 0.55, 1.0)]
        return [(0.0 if k in (0, 4) else x, zc + a * s) for k, (s, x) in enumerate(ss)]
    wmin = min(wl, wr)
    bwl, bwr = min(bp["bevelW"], 0.45 * wl), min(bp["bevelW"], 0.45 * wr)
    tb = min(bp["tb"], t * 0.6)
    mid = [(t, 0.0)]
    if "fuller" in bp:
        f = bp["fuller"]
        fw = min(f["width"], 0.40 * wmin)
        fd = max(0.0002, f["depth"] * min(1.0, max(0.0, (f["y1"] - yl) / f["ramp"]))) if yl <= f["y1"] else 0.0002
        fd = min(fd, 0.55 * t)
        mid = [(t, -fw), (t - fd, -fw * 0.7), (t - fd, fw * 0.7), (t, fw)]
    elif "rib" in bp:
        rb = bp["rib"]
        rw = rb["width"] * wmin
        tf = t * rb["flat"]
        mid = [(tf, -rw), (t, 0.0), (tf, rw)]
    half = [(0.0, -wl), (tb, -wl + bwl)] + mid + [(tb, wr - bwr), (0.0, wr)]
    return half


def blade_rings(bp, y_shift):
    """Rings along the blade from y0 (hidden inside the guard) to the last ring before the apex."""
    rings = []
    bend = bp.get("bend")
    for yl in blade_ys(bp):
        half = blade_section(bp, yl)
        ring_pts = half + [(-x, z) for x, z in reversed(half[1:-1])]
        zo = catmull(bend, yl) if bend else 0.0
        y = bp["y0"] + yl + y_shift
        rings.append([Vector((x, y, z + zo)) for x, z in ring_pts])
    tip_l = bp["tip"] - bp["y0"]
    apex = Vector((0.0, bp["tip"] + y_shift, catmull(bend, tip_l) if bend else 0.0))
    return rings, apex


def chamfer_ring_z(z, hx, hy, yc, ch):
    return [Vector(p) for p in (
        (hx - ch, yc - hy, z), (hx, yc - hy + ch, z), (hx, yc + hy - ch, z), (hx - ch, yc + hy, z),
        (-hx + ch, yc + hy, z), (-hx, yc + hy - ch, z), (-hx, yc - hy + ch, z), (-hx + ch, yc - hy, z))]


def oval(ring, xs):
    return [Vector((v.x * xs, v.y, v.z)) for v in ring]


def disc_rings(y0, y1, radius, sides):
    c = 0.0012
    prof = [(0.0, y0), (radius - c, y0), (radius, y0 + c), (radius, y1 - c), (radius - c, y1), (0.0, y1)]
    return [lathe_ring_y(r, y, sides, 11.25) if r > 0 else [Vector((0.0, y, 0.0))] for r, y in prof]


def grip_profile(g):
    """Dense (dy, r) list: base profile nodes plus an optional sinusoidal wrap ripple inside `ranges`."""
    base = g["profile"]
    w = g.get("wrap")
    if not w:
        return list(base)
    dys = {round(d, 6) for d, _ in base}
    for a, b in w["ranges"]:
        n = max(1, int(round((b - a) / (w["pitch"] / 3.0))))
        dys |= {round(a + (b - a) * i / n, 6) for i in range(n + 1)}
    out = []
    for d in sorted(dys):
        r = interp(base, d)
        for a, b in w["ranges"]:
            if a <= d <= b:
                u = 0.5 - 0.5 * math.cos(2 * math.pi * (d - a) / w["pitch"])
                env = min(1.0, (d - a) / 0.006, (b - d) / 0.006)
                r += w["amp"] * u * max(0.0, env)
        out.append((d, r))
    return out


def build_mesh(aid, name):
    P = PARAMS[aid]
    g = P["grip"]
    shift = -(g["y0"] + g["y1"]) / 2  # grip middle -> y = 0
    bm = bmesh.new()
    mats = P["mats"]
    # blade
    bp = P["blade"]
    rings, apex = blade_rings(bp, shift)
    loft(bm, rings + [[apex]], bp.get("mat", 0), caps=(True, False))
    # guard
    gp = P["guard"]
    if gp["kind"] == "bar":
        yc0 = (gp["y0"] + gp["y1"]) / 2 + shift
        hy_scale = (gp["y1"] - gp["y0"]) / 2 / max(h for _, _, h in gp["profile"])
        yc_curve = gp.get("ycurve")
        rr = []
        for z, hx, hy in gp["profile"]:
            dy = interp(yc_curve, abs(z)) if yc_curve else 0.0
            rr.append(chamfer_ring_z(z, hx, hy * hy_scale, yc0 + dy, min(0.0018, hx * 0.5)))
        loft(bm, rr, gp["mat"])
    else:
        loft(bm, [[v + Vector((0, shift, 0)) for v in r] for r in disc_rings(gp["y0"], gp["y1"], gp["radius"], gp["sides"])],
             gp["mat"])
    # grip (oval lathe, optional wrap ripple)
    gprof = grip_profile(g)
    gr = [oval(lathe_ring_y(r, g["y0"] + dy + shift, g["sides"], 22.5), g["xscale"]) for dy, r in gprof]
    loft(bm, gr, g["mat"], smooth=g.get("smooth", True))
    for ca, cb in g["collars"]:
        ring_ys = [ca, (ca + cb) / 2, cb]
        loft(bm, [oval(lathe_ring_y(interp(g["profile"], min(max(y - g["y0"], 0.0), 1.0)) + (0.0013 if i == 1 else 0.0004),
                                    y + shift, g["sides"], 22.5), g["xscale"]) for i, y in enumerate(ring_ys)],
             g.get("mat_collar", 1))
    # pommel
    pm = P["pommel"]
    if pm["kind"] == "lathe":
        prof = [(r, dy + shift) for r, dy in pm["profile"]]
        loft(bm, [oval(lathe_ring_y(r, y, pm["sides"], 22.5), pm["xscale"]) if r > 0 else [Vector((0.0, y, 0.0))]
                  for r, y in prof], pm["mat"], smooth=pm.get("smooth", True))
    else:
        loft(bm, [[v + Vector((0, shift, 0)) for v in r] for r in disc_rings(pm["y0"], pm["y1"], pm["radius"], pm["sides"])],
             pm["mat"])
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
            "lengthStuds": EW.r((bmax[1] - bmin[1]) / STUD, 3), "guardAxisSpanM": EW.r(bmax[2] - bmin[2]),
            "thicknessM": EW.r(bmax[0] - bmin[0]), "trianglesPerMaterial": tri_by_mat}


def named_points(aid, shift):
    P = PARAMS[aid]
    bp = P["blade"]
    g = P["grip"]
    bend = bp.get("bend")
    tip_l = bp["tip"] - bp["y0"]
    return {"grip": Vector(), "tip": Vector((0.0, bp["tip"] + shift, catmull(bend, tip_l) if bend else 0.0)),
            "pommelEnd": Vector((0.0, shift, 0.0)),
            "guardCentre": Vector((0.0, (P["guard"]["y0"] + P["guard"]["y1"]) / 2 + shift, 0.0)),
            "gripLowEnd": Vector((0.0, g["y0"] + shift, 0.0)), "gripHighEnd": Vector((0.0, g["y1"] + shift, 0.0))}


# ---------------------------------------------------------------- paths
def paths(aid):
    return dict(blend=f"assets/source/{aid}.blend", spec=f"assets/specs/{aid}.json",
                tex=f"assets/export/textures/{aid}", prev=f"assets/previews/{aid}",
                handoff=f"assets/export/handoff/{aid}")


# ---------------------------------------------------------------- FBX asserts (local, with a symmetric switch)
def fbx_asserts_local(info, expect, kind, n_materials, symmetric):
    """Body of WL.fbx_asserts, with the edge-Y asserts replaced for symmetric daggers.
    expect: headRawZ (cm, +Z = tip), edgeRawY (cm), bboxMin/bboxMax (raw cm, metres in expect)."""
    raw = info["raw"]
    pts = [raw[i:i + 3] for i in range(0, len(raw), 3)]
    lo = [min(p[i] for p in pts) for i in range(3)]
    hi = [max(p[i] for p in pts) for i in range(3)]
    errs = []
    if info["models"] != ["Handle"]:
        errs.append(f"models {info['models']}")
    if info["lclProps"]:
        errs.append(f"Lcl props {info['lclProps']}")
    if info["unitScaleFactor"] != 1.0:
        errs.append(f"unitScaleFactor {info['unitScaleFactor']} (expected 1.0 = cm)")
    if abs(hi[2] - expect["headRawZ"]) > 0.01:
        errs.append(f"raw max z {hi[2]} != tip extreme {expect['headRawZ']}")
    if not hi[2] > -lo[2]:
        errs.append(f"raw max z {hi[2]} not > -(raw min z) {-lo[2]}: tip not on +Z")
    if symmetric:
        if abs(hi[1] + lo[1]) > 0.01:
            errs.append(f"symmetric dagger: raw max y {hi[1]} != -(raw min y) {-lo[1]} (> 0.01 cm)")
    else:
        if abs(hi[1] - expect["edgeRawY"]) > 0.01:
            errs.append(f"raw max y {hi[1]} != edge/belly extreme {expect['edgeRawY']}")
        if not hi[1] > -lo[1]:
            errs.append(f"raw max y {hi[1]} not > -(raw min y) {-lo[1]}: edge/belly not on +Y")
    worst = max(max(abs(a / 100 - b) for a, b in zip(lo, expect["bboxMin"])),
                max(abs(a / 100 - b) for a, b in zip(hi, expect["bboxMax"])))
    if worst > 1e-4:
        errs.append(f"bbox {lo}..{hi} cm differs from predicted by {worst} m")
    if kind == "vertexColour":
        if info["layerElementColor"] < 1 or info["distinctColours"] < n_materials:
            errs.append(f"colour layers {info['layerElementColor']} distinct {info['distinctColours']}")
        if len(info["materials"]) != n_materials:
            errs.append(f"materials {info['materials']}")
    else:
        if info["layerElementUV"] != 1:
            errs.append(f"LayerElementUV {info['layerElementUV']}")
        if info["layerElementColor"] != 0:
            errs.append(f"unexpected colour layer {info['layerElementColor']}")
        if len(info["materials"]) != 1:
            errs.append(f"materials {info['materials']}")
    return {
        "models": info["models"], "lclProps": info["lclProps"] or "none", "unitScaleFactor": info["unitScaleFactor"],
        "materials": info["materials"], "layerElementUV": info["layerElementUV"],
        "layerElementColor": info["layerElementColor"], "distinctColours": info["distinctColours"],
        "rawBboxMinCm": EW.vec(lo, 3), "rawBboxMaxCm": EW.vec(hi, 3), "rawMaxZ": EW.r(hi[2], 3),
        "rawMaxY": EW.r(hi[1], 3), "rawMinY": EW.r(lo[1], 3), "expectedHeadRawZ": EW.r(expect["headRawZ"], 3),
        "expectedEdgeRawY": EW.r(expect["edgeRawY"], 3), "symmetric": symmetric,
        "edgeAssert": "raw max y == -(raw min y) within 0.01 cm" if symmetric else "raw max y is the larger side (+Y) and == expected",
        "bboxWorstDeviationM": EW.r(worst, 6),
        "rawVertexSha256": hashlib.sha256(json.dumps([round(c, 4) for c in raw]).encode()).hexdigest(),
        "errors": errs, "pass": not errs,
    }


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
    return {"triangles": tris, "vertexCount": len(me.vertices), "meshSha256": hash_a, "meshSha256Twin": hash_b,
            "geometryDeterministic": True, "uv": uv, "qa": qa, "measure": measure(me),
            "smoothPolygons": sum(p.use_smooth for p in me.polygons), "polygons": len(me.polygons),
            "gripShiftM": EW.r(shift)}


def export_fbx(aid, out_blend, handoff, shift):
    P = PARAMS[aid]
    mats = P["mats"]
    sym = P["symmetric"]
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    obj = bpy.data.objects["Handle"]
    me = obj.data
    allp = [v.co.copy() for v in me.vertices]
    bmin = [min(p[i] for p in allp) for i in range(3)]
    bmax = [max(p[i] for p in allp) for i in range(3)]
    pts = named_points(aid, shift)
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
    size_exp = fr["exported"]["sizeStuds"]
    for f in fr.values():
        f.pop("_lo")
        f.pop("_hi")
    lo_cm, hi_cm = tex["rawBboxMinCm"], tex["rawBboxMaxCm"]
    expected_mesh = {
        "rawImporterStuds": EW.vec([h - l for h, l in zip(hi_cm, lo_cm)], 3),
        "rawImporterNote": "raw FBX bbox size in cm per raw axis (x, y, z); the Studio importer reads cm as studs "
                           "(28x too big)",
        "targetStuds": size_exp, "targetNote": "exported bbox size in metres / 0.28 per raw axis (x, y, z)",
        "requiredImportScale": 0.0357, "requiredImportScaleNote": "1/28 (UNVERIFIED in Studio)",
    }
    return {"vertexColour": {"path": WL.rel(fbx_vc), "sha256": WL.sha256(fbx_vc), "check": vc},
            "textured": {"path": WL.rel(fbx_tex), "sha256": WL.sha256(fbx_tex), "check": tex},
            "baseColoursLinear": base_cols, "frames": fr, "buildPoints": {k: EW.vec(v) for k, v in pts.items()},
            "expectedMeshSize": expected_mesh}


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
    """Median albedo value (0-255) per material from the baked colour map, sampled at the UV centroid and
    three interior points of every triangle."""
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
    if LIBRARY in before and before[LIBRARY] != LIBRARY_SHA256:
        raise SystemExit("library SHA-256 differs from the pinned value")
    mats = P["mats"]
    build = build_blend(aid, out_blend)
    blend_sha = WL.sha256(out_blend)
    final, headers, checks, determinism = WL.bake_pipeline(out_blend, tex_dir, aid, mats, args.single_bake)
    medians = albedo_medians(bpy.data.objects["Handle"].data, mats, final["colour"])
    previews = BW.render_previews(final, preview_dir)
    previews += WL.render_extra_views(preview_dir, (("flat-minus-x", (-1.0, 0.0, 0.0)),
                                                    ("three-quarter-minus-x", (-1.0, -1.0, 0.8))))
    view_names = [p.stem for p in previews if not p.stem.startswith("icon-")]
    sheet = contact_sheet(preview_dir, view_names, "contact-sheet.png")
    fbx = export_fbx(aid, out_blend, handoff, -(P["grip"]["y0"] + P["grip"]["y1"]) / 2)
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
    print("DAGGER_REPORT " + json.dumps(report, indent=2))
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
    if failed:
        raise SystemExit(f"ASSERTIONS FAILED: {failed} (outputs kept for review)")
    print("DAGGER_OK " + aid)


def write_spec(aid, path, rep):
    P = PARAMS[aid]
    b = rep["build"]
    fr = rep["fbx"]["frames"]
    mats = P["mats"]
    sym = P["symmetric"]
    tgt = P.get("arsenalTargetM")
    tex = []
    for role, _suffix, cs, channels, slot in BW.MAPS:
        t = rep["textures"][role]
        tex.append({"role": role, "robloxSlot": f"SurfaceAppearance.{slot}", "path": t["path"], "size": [BW.SIZE, BW.SIZE],
                    "bitDepth": 8, "channels": channels, "alpha": False, "colourSpace": cs, "sha256": t["sha256"],
                    "tracked": False})
    pr = fr["predictedRendered"]
    icon = P["icon"]
    spec = {
        "id": aid, "kind": "WEAPON", "name": f"{P['name']} v1", "category": "weapon",
        "arsenalId": P["arsenalId"], "arsenalTargetM": tgt,
        "arsenalLengthStuds": round(tgt / STUD, 2) if tgt is not None else "none",
        "totalLengthM": b["measure"]["lengthM"], "totalLengthStuds": b["measure"]["lengthStuds"],
        "arsenalLengthDeltaM": EW.r(b["measure"]["lengthM"] - tgt) if tgt is not None else "none",
        "arsenalLengthDeltaStuds": EW.r((b["measure"]["lengthM"] - tgt) / STUD, 3) if tgt is not None else "none",
        "arsenalNote": "arsenalLengthStuds comes from the per-variant arsenalTargetM; totalLength* is the built mesh",
        "ownerDecision": "owner decision 2026-12-22 (relayed via parent session): orient lengths to the arsenal rows; the long human (H16) and bandit (B11) daggers at 2.2 studs STAY unchanged, shortened new variants H17 human-short (1.80) and B12 bandit-short (1.70) match the arsenal lengths. Builder interpretation, NOT an owner ruling: a built length within +/-0.30 studs of the arsenal row counts as a hit",
        "variantOf": P.get("variantOf"), "variantNote": P.get("variantNote"), "ownerPending": P.get("ownerPending"),
        "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + local bake + local FBX exports; no Studio import, no upload, no src/ edits",
        "gearSourceId": None, "gearIdNote": "no GEAR id assigned (none invented)",
        "source": rep["blend"], "sourceSha256": rep["blendSha256"], "generator": GENERATOR,
        "generatorParams": f"PARAMS[{aid!r}] in the generator",
        "sharedModule": "tools/gen/weapon_bake_lib.py (committed library; dagger materials are registered by the "
                        "generator, recipes derived from the library steel/bone/hide recipes and scaled)",
        "license": EW.LICENSE,
        "provenance": "procedural, own design; no concept-board pixels (concept boards not read, rule LS-5)",
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {EW.MISE_BLENDER_PIN}",
        "origin": "grip (build convention: middle of the grip at the Blender origin)",
        "symmetric": sym,
        "triangles": b["triangles"], "vertexCount": b["vertexCount"], "maxTriangles": MAX_TRIS,
        "triangleCapNote": "3000: weapon budget per AMENDMENTS 5 (owner to confirm)",
        "meshSha256": b["meshSha256"], "geometryDeterministic": b["geometryDeterministic"],
        "materialNames": list(mats), "metalness": WL.metalness_table(mats),
        "metalnessNote": "metal 1, leather/wood 0 (binary map)",
        "albedoMedians": rep["albedoMedians"],
        "albedoNote": "sampled median of the baked colour map per material (centroid + 3 interior points per triangle); "
                      "steel median <= 140 enforced. UNVERIFIED: dark albedo at metalness 1 in Roblox",
        "roughness": {m: WL.MATERIALS[m]["recipe"]["rough"] for m in mats},
        "scaling": {
            "geometricEdgeBevelM": P["blade"]["bevelW"], "bladeWidthM": b["measure"]["guardAxisSpanM"],
            "bevelRule": "geometric edge bevel ~8-9% of the blade width, never below 0.0015 m",
            "nodeBevelRadiusM": WL.bevel_table(mats), "nodeBevelRule": "<= 1/8 of the blade-face width (flat-texel / sign test)",
            "recipeScaleK": RECIPE_K,
            "recipeScaleNote": "metre-absolute recipe radii (soft bevel, AO distances, bump distance, wrap pitch) x k; "
                               "noise/hammer/grain frequencies / k, applied to the cleaver-sized library recipes"},
        "measure": b["measure"], "uv": b["uv"], "normalMapConvention": "OpenGL",
        "normalMapCheck": rep["checks"]["openGlSignTest"] | {"flatTexel": rep["checks"]["flatNormalTexels"]},
        "metalnessCheck": rep["checks"]["metalness"],
        "bake": {"engine": "Cycles", "device": "CPU", "samples": BW.BAKE_SAMPLES, "seed": BW.BAKE_SEED, "adaptiveSampling": False,
                 "denoise": False, "threads": BW.BAKE_THREADS, "margin": BW.BAKE_MARGIN,
                 "recipe": "weapon_bake_lib.build_material with the dagger recipes (scratches/edge wear/AO; no emission)",
                 "noGlow": "no emissive/neon: baked colour only (honest gap vs the library neon accents)"},
        "determinism": rep["determinism"], "textures": tex,
        "orientation": {
            "status": "PREDICTED, provisional: only sword/axe holds exist in game (shared Rx(-70) grip); nothing is "
                      "Studio-verified for this asset",
            "buildFrame": "thickness build X, length build Y (tip +Y), guard/edge axis build Z, grip middle at the origin",
            "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z')",
            "exportedAxes": "build (x, y, z) -> exported FBX (-x, z, y): tip on raw +Z (asserted), flats +/-X",
            "predictedRenderedAxes": "build (x, y, z) -> rendered part-local (x, z, -y): tip toward -Z, guard axis Y, flats +/-X, "
                                     "pommel toward +Z",
            "tipAxisExported": "+Z", "tipAxisPredictedRendered": "-Z",
            "edgeAxisNote": ("symmetric about the guard axis: the cleaver's edge-on-raw-+Y assert is replaced by raw max y == "
                             "-(raw min y) within 0.01 cm; tip assert and bbox prediction stay active") if sym else
                            ("curved dagger: the convex belly/edge faces build +Z = raw +Y (asserted: raw +Y side larger); "
                             "tip assert and bbox prediction stay active"),
            "gripOffsetStuds": pr["relativeToBboxCentre"]["grip"]["studs"],
            "gripOffsetNote": "grip point in the RENDERED part frame (x, z, -y) relative to the bbox centre, studs; "
                              "PREDICTED from frames() (importer centres the part on its bbox), no gate",
            "gripFromPommelEndFraction": round(((P["grip"]["y0"] + P["grip"]["y1"]) / 2) / P["total"], 3),
            "gripNote": "The melee session's dagger pitch/gripPos is their data and UNVERIFIED against this model."},
        "gripOffsetStuds": pr["relativeToBboxCentre"]["grip"]["studs"],
        "expectedMeshSize": rep["fbx"]["expectedMeshSize"],
        "exportedCoordinates": fr["exported"],
        "predictedRenderedCoordinates": fr["predictedRendered"] | {"note": "prediction only"},
        "exports": {"vertexColourFbx": rep["fbx"]["vertexColour"], "texturedFbx": rep["fbx"]["textured"],
                    "baseColoursLinear": rep["fbx"]["baseColoursLinear"], "buildPoints": rep["fbx"]["buildPoints"],
                    "tracked": False, "texturedNote": "one material slot, no colour layer, UVMap only"},
        "previews": {"paths": rep["previews"], "contactSheet": rep["previews"][-1],
                     "renderer": "Eevee (local preview only, not Roblox rendering)", "tracked": False},
        "icon": {"pose": icon, "script": "tools/gen/render_weapon_icon.py",
                 "outputDir": f"assets/previews/icons/{aid}",
                 "command": (f"PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec "
                             f"--python-exit-code 1 --python tools/gen/render_weapon_icon.py -- "
                             f"--fbx assets/export/handoff/{aid}/{aid}-textured.fbx "
                             f"--textures assets/export/textures/{aid} --asset-id {aid} "
                             f"--spin {icon['spin']:g} --tilt {icon['tilt']:g}"),
                 "sizes": [256, 128, 64], "tracked": False, "uploaded": False},
        "testStatus": TEST_STATUS,
        "notVerified": ["Studio import / rendering of either FBX (orientation, scale, pivot, grip)",
                        "SurfaceAppearance look of the maps in Roblox", "ViewportFrame icon look", "melee grip fit"],
        "notDone": ["upload", "Studio", "SurfaceAppearance setup", "src/ or Grip data", "item template"],
        "droppedOrNotModelled": ["emission / glow", "engraving", "individual wire wrap or stitch geometry (ripple only)"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog=f"blender ... --python {GENERATOR} --")
    ap.add_argument("--only", action="append", help="asset id to build (repeatable); default: all in PARAMS")
    ap.add_argument("--force", action="store_true", help="delete earlier outputs of the selected daggers first")
    ap.add_argument("--single-bake", action="store_true", help="tuning only: skip the second bake")
    args = ap.parse_args(argv)
    ids = args.only or sorted(PARAMS)
    for aid in ids:
        asset_id_ok(aid)
        run(aid, args)


if __name__ == "__main__":
    main()
