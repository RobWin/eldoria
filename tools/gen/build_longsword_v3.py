"""Longsword v3 ("hero" candidate): procedural geometry from scratch, baked PBR maps and
two FBX exports (vertex-colour and textured). No upload, no Studio, no src/ edits.

Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_longsword_v3.py -- [--force] [--single-bake]

--force deletes earlier v3 outputs (only the v3 paths) before the run; --single-bake skips
the second bake (tuning only; the determinism check then reports "not run").

Frames. The saved .blend uses the v1/v2 axes: blade along Blender +Y, blade width along Z,
thickness along X, hand grip at the origin. The export copy (reopened, never saved) is
turned 180 degrees about Blender Z, (x, y, z) -> (-x, -y, z), so with axis_forward -Z /
axis_up Y the exported FBX is (-x, z, y): blade on exported +Z. The Studio-measured importer
behaviour for v1 (renders X and Z mirrored) predicts the rendered frame (x, z, -y) =
export_weapon.to_exported(blend coordinates): blade tip on part-local -Z. That prediction is
NOT verified for v3.

Imports tools/gen/bake_weapon_textures.py, export_weapon.py and export_vertex_colors.py
unedited. Concept boards were looked at for judging only; no geometry or texture is derived
from them.
"""

import argparse
import hashlib
import json
import math
import shutil
import sys
import tempfile
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402
import export_weapon as EW  # noqa: E402
import export_vertex_colors as VC  # noqa: E402
import bake_weapon_textures as BW  # noqa: E402
from bake_weapon_textures import (  # noqa: E402
    bake_from_blend, check_maps, render_previews, smart_uv, triangulate, uv_report)

ASSET_ID = "eldoria-weapon-longsword-v3"
COLLECTION = "WEAPON | Human longsword v3"
ROOT_NAME = "ROOT | Human longsword v3"
OUT_BLEND = f"assets/source/{ASSET_ID}.blend"
SPEC_OUT = f"assets/specs/{ASSET_ID}.json"
TEX_DIR = f"assets/export/textures/{ASSET_ID}"
PREVIEW_DIR = f"assets/previews/{ASSET_ID}"
HANDOFF_DIR = f"assets/export/handoff/{ASSET_ID}"
V1_BLEND = "assets/source/eldoria-weapon-longsword-v1.blend"
MAX_TRIS = C.BUDGETS["gear"][1]
STEEL, LEATHER, GOLD, GEM = range(4)
MATS = BW.MATERIAL_ORDER
PROTECTED = [
    "assets/source/eldoria-weapon-longsword-v1.blend", "assets/source/eldoria-weapon-longsword-v2-textured.blend",
    EW.DEFAULT_SOURCE, "assets/specs/eldoria-weapon-longsword-v1.json",
    "assets/specs/eldoria-weapon-longsword-v2-textured.json", "tools/gen/export_weapon.py",
    "tools/gen/bake_weapon_textures.py", "tools/gen/export_vertex_colors.py", "tools/gen/common.py",
] + [f"assets/export/textures/eldoria-weapon-longsword-v2-textured/eldoria-weapon-longsword-v2-textured_{s}.png"
     for s in ("color", "normal", "roughness", "metalness")]

# ---------------------------------------------------------------- geometry tables (metres, Blender frame)
# blade rings: y, half width (Z), half thickness (X), fuller depth as a fraction of the thickness
BLADE = ((0.165, 0.066, 0.0110, 0.45), (0.200, 0.066, 0.0110, 0.45), (0.400, 0.064, 0.0104, 0.45),
         (0.600, 0.061, 0.0097, 0.42), (0.760, 0.056, 0.0090, 0.30), (0.860, 0.050, 0.0084, 0.0),
         (0.960, 0.037, 0.0074, 0.0), (1.030, 0.019, 0.0050, 0.0))
BLADE_TIP_Y = 1.075
EDGE_BEVEL = 0.76   # honed bevel starts at 0.76 of the half width
FULLER_HALF = 0.24  # fuller lip at 0.24 of the half width
# crossguard path (one half, z >= 0): z, y, half thickness (X), half height (normal in YZ)
GUARD = ((0.000, 0.155, 0.026, 0.026), (0.040, 0.155, 0.022, 0.021), (0.080, 0.156, 0.015, 0.014),
         (0.125, 0.160, 0.013, 0.012), (0.160, 0.167, 0.014, 0.013), (0.188, 0.178, 0.017, 0.015),
         (0.207, 0.194, 0.019, 0.015), (0.212, 0.212, 0.017, 0.012), (0.203, 0.226, 0.013, 0.010),
         (0.189, 0.229, 0.010, 0.008), (0.180, 0.222, 0.007, 0.006))  # pass 2: lower, tighter scroll
GUARD_CHAMFER = 0.55
EMBLEM_CENTRE = (0.162, 0.0)  # (y, z)
EMBLEM = ((0.0, 0.112), (0.034, 0.124), (0.046, 0.158), (0.034, 0.196), (0.0, 0.236), (-0.034, 0.196),
          (-0.046, 0.158), (-0.034, 0.124))  # (z, y)
EMBLEM_X = (0.004, 0.031, 0.036)  # inner, rim, raised face (inset 0.8)
POMMEL = ((0.015, -0.137), (0.026, -0.142), (0.022, -0.150), (0.035, -0.165), (0.044, -0.185),
          (0.035, -0.205), (0.022, -0.218), (0.026, -0.224), (0.014, -0.232))  # (r, y), apex below
POMMEL_APEX_Y = -0.240
GRIP = ((0.021, -0.128), (0.0235, -0.080), (0.0245, 0.0), (0.0235, 0.070), (0.021, 0.118))
GRIP_OVAL_X = 0.88
FERRULES = (((0.020, 0.110), (0.027, 0.115), (0.027, 0.130), (0.022, 0.136)),
            ((0.022, -0.122), (0.027, -0.127), (0.027, -0.140), (0.020, -0.146)))
# cabochon gems (hexagonal, in the YZ plane, on both faces +/-X): centre y, z; rings (x, r)
GEMS = (((0.162, 0.0), ((0.033, 0.015), (0.040, 0.0125), (0.044, 0.0065))),
        ((-0.185, 0.0), ((0.037, 0.013), (0.044, 0.011), (0.0475, 0.0055))))
DROPPED = [
    "grip ridge / wrap geometry (helical wrap and ridges are in the normal + colour maps only, B9)",
    "engraving and scroll ornament as geometry (normal + colour maps on gold only)",
    "rivets / pins on the guard block and the curled guard-end finials as separate knobs",
    "a second gem pair on the guard arms",
]


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def rel(p):
    return str(Path(p).resolve().relative_to(REPO)).replace("\\", "/")


def protected_hashes():
    return {p: sha256(REPO / p) for p in PROTECTED}


# ---------------------------------------------------------------- mesh helpers
def loft(bm, rings, mat, smooth=False):
    """Bridge rings (lists of Vectors; a 1-point ring is an apex); ngon caps at open ends."""
    vs = [[bm.verts.new(p) for p in ring] for ring in rings]
    faces = []
    for a, b in zip(vs, vs[1:]):
        if len(a) == 1 or len(b) == 1:
            apex, ring = (a[0], b) if len(a) == 1 else (b[0], a)
            for i in range(len(ring)):
                faces.append(bm.faces.new((ring[i], ring[(i + 1) % len(ring)], apex)))
        else:
            n = len(a)
            for i in range(n):
                faces.append(bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i])))
    if len(vs[0]) > 2:
        faces.append(bm.faces.new(vs[0]))
    if len(vs[-1]) > 2:
        faces.append(bm.faces.new(list(reversed(vs[-1]))))
    for f in faces:
        f.material_index = mat
        f.smooth = smooth
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    return faces


def lathe_ring(r, y, sides, start_deg, xscale=1.0):
    out = []
    for k in range(sides):
        a = math.radians(start_deg) + 2 * math.pi * k / sides
        out.append(Vector((r * math.cos(a) * xscale, y, r * math.sin(a))))
    return out


def blade_ring(y, w, t, f):
    d = f * t
    pts = ((0, w), (t, EDGE_BEVEL * w), (t, FULLER_HALF * w), (t - d, 0), (t, -FULLER_HALF * w),
           (t, -EDGE_BEVEL * w), (0, -w), (-t, -EDGE_BEVEL * w), (-t, -FULLER_HALF * w), (-t + d, 0),
           (-t, FULLER_HALF * w), (-t, EDGE_BEVEL * w))
    return [Vector((x, y, z)) for x, z in pts]


def guard_rings():
    pts = [(-z, y, sx, sy) for z, y, sx, sy in reversed(GUARD[1:])] + list(GUARD)
    c = GUARD_CHAMFER
    rings = []
    for i, (z, y, sx, sy) in enumerate(pts):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
        tz, ty = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(tz, ty)
        tz, ty = tz / ln, ty / ln
        nz, ny = -ty, tz
        octo = ((sx, c * sy), (c * sx, sy), (-c * sx, sy), (-sx, c * sy), (-sx, -c * sy), (-c * sx, -sy),
                (c * sx, -sy), (sx, -c * sy))
        rings.append([Vector((u, y + v * ny, z + v * nz)) for u, v in octo])
    return rings


def gem_rings(centre, rings, side):
    cy, cz = centre
    out = []
    for x, r in rings:
        out.append([Vector((side * x, cy + r * math.sin(math.radians(90 + 60 * k)),
                            cz + r * math.cos(math.radians(90 + 60 * k)))) for k in range(6)])
    return out


def build_mesh(name):
    bm = bmesh.new()
    loft(bm, [blade_ring(*row) for row in BLADE] + [[Vector((0.0, BLADE_TIP_Y, 0.0))]], STEEL)
    loft(bm, guard_rings(), GOLD)
    cy, cz = EMBLEM_CENTRE
    for side in (1, -1):
        rings = []
        for k, x in enumerate(EMBLEM_X):
            s = 0.8 if k == 2 else 1.0
            rings.append([Vector((side * x, cy + (y - cy) * s, cz + (z - cz) * s)) for z, y in EMBLEM])
        loft(bm, rings, GOLD)
        for centre, gr in GEMS:
            loft(bm, gem_rings(centre, gr, side), GEM)
    loft(bm, [lathe_ring(r, y, 8, 22.5) for r, y in POMMEL] + [[Vector((0.0, POMMEL_APEX_Y, 0.0))]], GOLD)
    loft(bm, [lathe_ring(r, y, 10, 0.0, GRIP_OVAL_X) for r, y in GRIP], LEATHER, smooth=True)
    for prof in FERRULES:
        loft(bm, [lathe_ring(r, y, 8, 22.5) for r, y in prof], GOLD)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in MATS:
        me.materials.append(bpy.data.materials.get(m) or bpy.data.materials.new(m))
    triangulate(me)
    return me


# ---------------------------------------------------------------- v3 bake materials
LIGHT = tuple(Vector((0.30, 0.55, 0.78)).normalized())  # painted key direction (Blender frame)
RECIPES = {
    "Neutral | steel": dict(
        base="#B6C0CB", shade="#7A8594", edgeColour="#FFF4E2", cavityColour="#333C4A", keyColour="#FFF0D8",
        coolColour="#4C5C7C", honedColour="#FAFCFF", fullerColour="#4A5668", scratchColour="#E6EDF4",
        honed=1.0, fuller=0.85, rimGrad=0.5, guardShade=0.4, tipLight=0.25, mottle=0.25, broad=0.12,
        noiseScale=40.0, edgeLo=0.004, edgeHi=0.05, edgeWear=0.8, softRadius=0.006, softLo=0.01, softHi=0.12,
        softWear=0.2, aoDistance=0.02, aoWide=0.08, aoLo=0.55, cavity=0.7, aoCool=0.5, key=0.25, cool=0.3,
        rough=0.32, roughVar=0.1, edgeRough=-0.10, scratches=0.35, scratchRough=0.16, blade=True),
    "Neutral | leather": dict(
        base="#6C4429", shade="#2E1B0D", edgeColour="#A47A50", cavityColour="#1A0F07", keyColour="#C9925A",
        coolColour="#33283A", mottle=0.4, broad=0.3, noiseScale=60.0, edgeLo=0.01, edgeHi=0.12, edgeWear=0.3,
        softRadius=0.008, softLo=0.01, softHi=0.15, softWear=0.0, aoDistance=0.02, aoWide=0.06, aoLo=0.5,
        cavity=0.7, aoCool=0.6, key=0.3, cool=0.35, rough=0.78, roughVar=0.12, edgeRough=-0.08,
        wrap=True, wrapPitch=0.022, wrapDark=0.8, bumpStrength=0.6, bumpDistance=0.0015),
    "Neutral | gold": dict(
        base="#D9A441", shade="#8C5A1D", edgeColour="#FFE6A0", cavityColour="#3E240B", keyColour="#FFE9B0",
        coolColour="#5E4652", engraveColour="#4A2C0C", mottle=0.3, broad=0.25, noiseScale=45.0,
        edgeLo=0.012, edgeHi=0.12, edgeWear=0.12, softRadius=0.010, softLo=0.02, softHi=0.22, softWear=0.55,
        aoDistance=0.03, aoWide=0.08, aoLo=0.5, cavity=0.75, aoCool=0.55, key=0.3, cool=0.3,
        rough=0.34, roughVar=0.1, edgeRough=-0.12, engrave=0.85, engraveScale=55.0, engraveRings=2.2,
        rays=0.8, hammer=120.0, bumpStrength=0.35, bumpDistance=0.0006),
    "Greenvale | steel blue": dict(
        base="#2F66D0", shade="#0E2462", edgeColour="#B8DEFF", cavityColour="#081230", keyColour="#9CCBFF",
        coolColour="#0A1A4A", glowColour="#6FB8FF", mottle=0.25, broad=0.2, noiseScale=80.0, edgeLo=0.01,
        edgeHi=0.12, edgeWear=0.7, softRadius=0.004, softLo=0.02, softHi=0.2, softWear=0.0, aoDistance=0.01,
        aoWide=0.03, aoLo=0.5, cavity=0.5, aoCool=0.3, key=0.25, cool=0.2, rough=0.12, roughVar=0.04,
        edgeRough=0.0, gem=True, glow=0.55),
}


def srgb(h):
    return BW.srgb(h)


def build_v3_material(mat, rc, profile):
    g = BW.G(mat)
    out = g.n("ShaderNodeOutputMaterial", "EB output")
    out.target = "ALL"
    bsdf = g.n("ShaderNodeBsdfPrincipled", "EB principled")
    tc = g.n("ShaderNodeTexCoord")
    obj = tc.outputs["Object"]
    sep = g.n("ShaderNodeSeparateXYZ")
    g.link(obj, sep.inputs[0])
    geo = g.n("ShaderNodeNewGeometry")
    nrm = geo.outputs["Normal"]
    bev = g.n("ShaderNodeBevel", "EB bevel", samples=16)
    bev.inputs["Radius"].default_value = BW.BEVEL_RADIUS[mat.name]
    soft = g.n("ShaderNodeBevel", "EB bevel soft", samples=16)
    soft.inputs["Radius"].default_value = rc["softRadius"]
    ao = g.n("ShaderNodeAmbientOcclusion", "EB ao", samples=16, only_local=True)
    ao.inputs["Distance"].default_value = rc["aoDistance"]
    aow = g.n("ShaderNodeAmbientOcclusion", "EB ao wide", samples=16, only_local=True)
    aow.inputs["Distance"].default_value = rc["aoWide"]
    lean = g.math("SUBTRACT", 1.0, g.vdot(bev.outputs["Normal"], nrm))
    lean_soft = g.math("SUBTRACT", 1.0, g.vdot(soft.outputs["Normal"], nrm))
    edge = g.maprange(lean, rc["edgeLo"], rc["edgeHi"])
    soft_edge = g.maprange(lean_soft, rc["softLo"], rc["softHi"])
    cavity = g.maprange(ao.outputs["AO"], rc["aoLo"], 1.0, 1.0, 0.0)
    shadow = g.maprange(aow.outputs["AO"], 0.3, 1.0, 1.0, 0.0)
    lit = g.maprange(g.vdot(nrm, LIGHT), -0.5, 0.9)
    mott = g.noise(obj, rc["noiseScale"], detail=3.0, rough=0.55)
    broad = g.noise(obj, rc["noiseScale"] * 0.18, detail=1.0, rough=0.4)
    col = g.mix(g.maprange(mott, 0.35, 0.65, 0.0, rc["mottle"]), srgb(rc["base"]), srgb(rc["shade"]))
    col = g.mix(g.maprange(broad, 0.3, 0.7, 0.0, rc["broad"]), col, srgb(rc["shade"]))
    rough = g.math("ADD", rc["rough"], g.math("MULTIPLY", g.math("SUBTRACT", mott, 0.5), rc["roughVar"]))
    bump_h = None
    if rc.get("blade"):
        ys, hws = profile
        span = ys[-1] - ys[0]
        fc = g.n("ShaderNodeFloatCurve")
        g.link(g.maprange(sep.outputs["Y"], ys[0], ys[-1], 0.0, 1.0, smooth=False), fc.inputs["Value"])
        curve = fc.mapping.curves[0]
        hmax = max(hws)
        while len(curve.points) > 2:
            curve.points.remove(curve.points[-1])
        curve.points[0].location = (0.0, hws[0] / hmax)
        curve.points[1].location = (1.0, hws[-1] / hmax)
        for y, hw in zip(ys[1:-1], hws[1:-1]):
            curve.points.new((y - ys[0]) / span, hw / hmax)
        for p in curve.points:
            p.handle_type = "VECTOR"
        fc.mapping.use_clip = True
        fc.mapping.update()
        hw = g.math("MAXIMUM", g.math("MULTIPLY", fc.outputs["Value"], hmax), 0.004)
        ratio = g.math("DIVIDE", g.math("ABSOLUTE", sep.outputs["Z"]), hw)
        honed = g.maprange(ratio, EDGE_BEVEL + 0.03, EDGE_BEVEL + 0.10)
        fuller_end = BLADE[4][0], BLADE[5][0]
        fuller = g.math("MULTIPLY", g.maprange(ratio, FULLER_HALF + 0.03, FULLER_HALF - 0.04),
                        g.maprange(sep.outputs["Y"], fuller_end[1], fuller_end[0]))
        # painted rim light: flats lighten towards the honed edges
        col = g.mix(g.maprange(ratio, FULLER_HALF + 0.04, EDGE_BEVEL, 0.0, rc["rimGrad"]), col,
                    srgb(rc["honedColour"]))
        col = g.mix(g.math("MULTIPLY", fuller, rc["fuller"]), col, srgb(rc["fullerColour"]))
        col = g.mix(g.math("MULTIPLY", honed, rc["honed"]), col, srgb(rc["honedColour"]))
        col = g.mix(g.maprange(sep.outputs["Y"], ys[0], ys[0] + 0.3, rc["guardShade"], 0.0), col,
                    srgb(rc["shade"]))
        col = g.mix(g.maprange(sep.outputs["Y"], ys[-1] - 0.3, ys[-1], 0.0, rc["tipLight"]), col,
                    srgb(rc["honedColour"]))
        # scratches: colour + roughness only (never the normal map)
        lines = None
        for scale, rot, width, seed_scale in (((45.0, 5.0, 45.0), (0.35, 0.0, 0.0), 0.045, 7.0),
                                              ((70.0, 6.0, 70.0), (-0.55, 0.0, 0.0), 0.05, 11.0)):
            mp = g.n("ShaderNodeMapping", vector_type="POINT")
            g.link(obj, mp.inputs["Vector"])
            mp.inputs["Rotation"].default_value = rot
            mp.inputs["Scale"].default_value = scale
            vor = g.n("ShaderNodeTexVoronoi", voronoi_dimensions="3D", feature="DISTANCE_TO_EDGE")
            g.link(mp.outputs["Vector"], vor.inputs["Vector"])
            vor.inputs["Scale"].default_value = 1.0
            ln = g.math("MULTIPLY", g.maprange(vor.outputs["Distance"], 0.0, width, 1.0, 0.0),
                        g.maprange(g.noise(obj, seed_scale, detail=1.0, rough=0.5), 0.5, 0.62))
            lines = ln if lines is None else g.math("MAXIMUM", lines, ln)
        lines = g.math("MULTIPLY", lines, g.math("SUBTRACT", 1.0, honed))
        col = g.mix(g.math("MULTIPLY", lines, rc["scratches"]), col, srgb(rc["scratchColour"]))
        rough = g.math("ADD", rough, g.math("MULTIPLY", lines, rc["scratchRough"]))
        rough = g.math("SUBTRACT", rough, g.math("MULTIPLY", honed, 0.12))
    if rc.get("wrap"):
        ang = g.math("ARCTAN2", sep.outputs["Z"], sep.outputs["X"])
        phase = g.math("ADD", g.math("MULTIPLY", sep.outputs["Y"], 2 * math.pi / rc["wrapPitch"]), ang)
        band = g.maprange(g.math("SINE", phase), -0.2, 0.9)
        col = g.mix(g.math("MULTIPLY", g.math("SUBTRACT", 1.0, band), rc["wrapDark"]), col, srgb(rc["shade"]))
        bump_h = band
        rough = g.math("ADD", rough, g.math("MULTIPLY", band, -0.06))
    if rc.get("engrave"):
        # own ornament: broken concentric arcs (scroll-like) around Voronoi feature points,
        # plus sunburst rays around the emblem cabochon on the raised emblem faces
        vor = g.n("ShaderNodeTexVoronoi", voronoi_dimensions="3D", feature="F1")
        g.link(obj, vor.inputs["Vector"])
        vor.inputs["Scale"].default_value = rc["engraveScale"]
        rings = g.math("ABSOLUTE", g.math("SINE", g.math("MULTIPLY", vor.outputs["Distance"],
                                                         2 * math.pi * rc["engraveRings"])))
        arcs = g.math("MULTIPLY", g.maprange(rings, 0.32, 0.12),
                      g.maprange(g.noise(obj, rc["engraveScale"] * 0.5, detail=1.0, rough=0.5), 0.42, 0.52))
        arcs = g.math("MULTIPLY", arcs, g.maprange(vor.outputs["Distance"], 0.75, 0.6))
        cy, cz = EMBLEM_CENTRE
        dy = g.math("SUBTRACT", sep.outputs["Y"], cy)
        rad = g.math("SQRT", g.math("ADD", g.math("MULTIPLY", dy, dy),
                                    g.math("MULTIPLY", sep.outputs["Z"], sep.outputs["Z"])))
        ray = g.maprange(g.math("ABSOLUTE", g.math("SINE", g.math("MULTIPLY", g.math("ARCTAN2", dy, sep.outputs["Z"]),
                                                                  8.0))), 0.25, 0.08)
        face = g.math("MULTIPLY", g.maprange(g.math("ABSOLUTE", sep.outputs["X"]), EMBLEM_X[1] + 0.001,
                                             EMBLEM_X[2] - 0.0005),
                      g.math("MULTIPLY", g.maprange(rad, 0.016, 0.019), g.maprange(rad, 0.040, 0.034)))
        rays = g.math("MULTIPLY", g.math("MULTIPLY", ray, face), rc["rays"])
        inner = g.maprange(lean_soft, 0.10, 0.03)  # keep ornament off the worn edges
        engr = g.math("MULTIPLY", g.math("MAXIMUM", g.math("MULTIPLY", arcs, g.math("SUBTRACT", 1.0, face)), rays),
                      inner)
        col = g.mix(g.math("MULTIPLY", engr, rc["engrave"]), col, srgb(rc["engraveColour"]))
        rough = g.math("ADD", rough, g.math("MULTIPLY", engr, 0.2))
        hammer = g.noise(obj, rc["hammer"], detail=1.0, rough=0.3)
        bump_h = g.math("ADD", g.math("SUBTRACT", 1.0, engr), g.math("MULTIPLY", hammer, 0.08))
    if rc.get("gem"):
        tn = geo.outputs["True Normal"]
        table = g.maprange(g.math("ABSOLUTE", g.vdot(tn, (1.0, 0.0, 0.0))), 0.9, 0.99)
        col = g.mix(g.math("MULTIPLY", g.math("SUBTRACT", 1.0, table), 0.45), col, srgb(rc["shade"]))
        col = g.mix(g.math("MULTIPLY", table, rc["glow"]), col, srgb(rc["glowColour"]))
    # painted look: warm key on the lit side, cool tint in shadow and AO-driven gradient
    col = g.mix(g.math("MULTIPLY", lit, rc["key"]), col, srgb(rc["keyColour"]))
    coolf = g.math("MAXIMUM", g.math("MULTIPLY", g.math("SUBTRACT", 1.0, lit), rc["cool"]),
                   g.math("MULTIPLY", shadow, rc["aoCool"]))
    col = g.mix(coolf, col, srgb(rc["coolColour"]))
    # soft edge wear (broad gradient, broken by noise) + a narrow highlight
    wear = g.math("MULTIPLY", soft_edge, g.maprange(broad, 0.25, 0.6, 0.5, 1.0))
    col = g.mix(g.math("MULTIPLY", wear, rc["softWear"]), col, srgb(rc["edgeColour"]))
    col = g.mix(g.math("MULTIPLY", edge, rc["edgeWear"]), col, srgb(rc["edgeColour"]))
    col = g.mix(g.math("MULTIPLY", cavity, rc["cavity"]), col, srgb(rc["cavityColour"]))
    rough = g.math("ADD", rough, g.math("MULTIPLY", g.math("MAXIMUM", edge, wear), rc["edgeRough"]))
    rough = g.math("MAXIMUM", g.math("MINIMUM", rough, 0.95), 0.05)
    metal = g.n("ShaderNodeValue", "EB metal value")
    metal.outputs[0].default_value = BW.METALNESS[mat.name]
    if bump_h is not None:
        bump = g.n("ShaderNodeBump", "EB bump")
        bump.inputs["Strength"].default_value = rc["bumpStrength"]
        bump.inputs["Distance"].default_value = rc["bumpDistance"]
        g.link(bump_h, bump.inputs["Height"])
        g.link(bev.outputs["Normal"], bump.inputs["Normal"])
        normal = bump.outputs["Normal"]
    else:
        normal = bev.outputs["Normal"]
    g.link(col, bsdf.inputs["Base Color"])
    g.link(rough, bsdf.inputs["Roughness"])
    g.link(metal.outputs[0], bsdf.inputs["Metallic"])
    g.link(normal, bsdf.inputs["Normal"])
    g.link(bsdf.outputs["BSDF"], out.inputs["Surface"])
    for role, sock in (("colour", col), ("roughness", rough), ("metalness", metal.outputs[0])):
        em = g.n("ShaderNodeEmission", f"EB emit {role}")
        em.inputs["Strength"].default_value = 1.0
        g.link(sock, em.inputs["Color"])
    mat["eldoria_bake_recipe"] = json.dumps(rc, sort_keys=True)
    mat["eldoria_metalness"] = BW.METALNESS[mat.name]


# ---------------------------------------------------------------- measurements
def measure(me, blend_frame=True):
    """Blade width, guard span, length and blade markers in the Blender frame (blade +Y)."""
    idx = {}
    for p in me.polygons:  # unique vertices per material (no face-count weighting)
        idx.setdefault(me.materials[p.material_index].name, set()).update(p.vertices)
    by = {k: [me.vertices[i].co.copy() for i in sorted(v)] for k, v in idx.items()}
    steel = by["Neutral | steel"]
    allp = [v.co for v in me.vertices]
    ymin, ymax = min(p.y for p in steel), max(p.y for p in steel)
    base = sum((p for p in steel if abs(p.y - ymin) < 1e-6), Vector()) / sum(1 for p in steel if abs(p.y - ymin) < 1e-6)
    tip = sum((p for p in steel if abs(p.y - ymax) < 1e-6), Vector()) / sum(1 for p in steel if abs(p.y - ymax) < 1e-6)
    gold = by["Neutral | gold"]
    return {
        "bladeWidthM": EW.r(2 * max(abs(p.z) for p in steel)),
        "bladeThicknessM": EW.r(2 * max(abs(p.x) for p in steel)),
        "guardSpanM": EW.r(max(p.z for p in gold) - min(p.z for p in gold)),
        "lengthM": EW.r(max(p.y for p in allp) - min(p.y for p in allp)),
        "bboxMin": EW.vec([min(p[i] for p in allp) for i in range(3)]),
        "bboxMax": EW.vec([max(p[i] for p in allp) for i in range(3)]),
        "bladeBase": base, "bladeTip": tip,
    }


def measure_v1():
    bpy.ops.wm.open_mainfile(filepath=str(REPO / V1_BLEND), load_ui=False)
    m = measure(bpy.data.objects["Handle"].data)
    m["triangles"] = EW.tris_of(bpy.data.objects["Handle"].data)
    m.pop("bladeBase")
    m.pop("bladeTip")
    return m


# ---------------------------------------------------------------- build + save
def build_blend(out_blend):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    for m in MATS:
        mat = bpy.data.materials.new(m)
        if mat.node_tree is None:
            mat.use_nodes = True
    me_a = build_mesh("Handle")
    me_b = build_mesh("Handle twin")
    hash_a, hash_b = EW.mesh_hash(me_a), EW.mesh_hash(me_b)
    bpy.data.meshes.remove(me_b)
    if hash_a != hash_b:
        raise SystemExit(f"geometry not deterministic: {hash_a} vs {hash_b}")
    coll = bpy.data.collections.new(COLLECTION)
    scene.collection.children.link(coll)
    root = bpy.data.objects.new(ROOT_NAME, None)
    coll.objects.link(root)
    for k, v in (("asset_id", ASSET_ID), ("catalog_id", "GEAR-001"), ("eldoria_origin", "grip"),
                 ("eldoria_max_tris", MAX_TRIS), ("eldoria_min_tris", 0), ("eldoria_solid", False),
                 ("eldoria_asset_id", ASSET_ID), ("eldoria_gear_source", "GEAR-001"),
                 ("unit_scale", "1 Blender unit = 1 meter")):
        root[k] = v
    obj = bpy.data.objects.new("Handle", me_a)
    coll.objects.link(obj)
    obj.parent = root
    me = obj.data
    tris = EW.tris_of(me)
    if tris > MAX_TRIS:
        raise SystemExit(f"triangles {tris} > {MAX_TRIS}")
    smart_uv(obj)
    uv = uv_report(me)
    uv.pop("_triIsland", None)
    profile = BW.blade_profile(me)
    for m in me.materials:
        build_v3_material(m, RECIPES[m.name], profile)
    if tuple(m.name for m in me.materials) != MATS:
        raise SystemExit("material order changed")
    BW.setup_cycles(scene)
    try:
        qa = C.check_asset(coll, origin="grip", max_tris=MAX_TRIS, min_tris=0, solid=False)
        qa = {"ok": qa.get("ok"), "issues": qa.get("issues")}
    except Exception as exc:  # report only; the explicit checks below are authoritative
        qa = {"ok": None, "issues": [f"check_asset raised {exc!r}"]}
    if any(n.type == "TEX_IMAGE" for m in bpy.data.materials for n in m.node_tree.nodes) or bpy.data.images:
        raise SystemExit("image data present before save")
    out_blend.parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(out_blend)
    hits = C.scan_blend_for_absolute_paths(out_blend)
    if hits:
        out_blend.unlink()
        raise SystemExit(f"absolute paths in the new .blend (deleted): {hits}")
    m = measure(me)
    return {"triangles": tris, "meshSha256": hash_a, "meshSha256Twin": hash_b, "geometryDeterministic": True,
            "uv": uv, "qa": qa, "measure": m, "smoothPolygons": sum(p.use_smooth for p in me.polygons),
            "polygons": len(me.polygons)}


# ---------------------------------------------------------------- FBX
def fbx_walk(path):
    from io_scene_fbx import parse_fbx

    root, version = parse_fbx.parse(str(path))

    def find(elem, key):
        return [e for e in elem.elems if e.id == key]

    def props70(elem):
        out = {}
        for p70 in find(elem, b"Properties70"):
            for p in p70.elems:
                if p.id == b"P":
                    out[p.props[0].decode()] = list(p.props[4:])
        return out

    gs = props70(find(root, b"GlobalSettings")[0])
    objects = find(root, b"Objects")[0]
    models = [e for e in objects.elems if e.id == b"Model"]
    geoms = [e for e in objects.elems if e.id == b"Geometry"]
    materials = [e.props[1].split(b"\x00\x01")[0].decode() for e in objects.elems if e.id == b"Material"]
    if len(geoms) != 1:
        raise SystemExit(f"{path.name}: expected one Geometry, got {len(geoms)}")
    g = geoms[0]
    raw = list(find(g, b"Vertices")[0].props[0])
    colours = set()
    col_layers = find(g, b"LayerElementColor")
    for cl in col_layers:
        vals = list(find(cl, b"Colors")[0].props[0])
        idx = find(cl, b"ColorIndex")
        used = sorted(set(idx[0].props[0])) if idx else range(len(vals) // 4)
        for i in used:
            colours.add(tuple(round(c, 4) for c in vals[4 * i:4 * i + 4]))
    model_props = [props70(m) for m in models]
    return {
        "fbxVersion": version, "unitScaleFactor": gs.get("UnitScaleFactor", [None])[0],
        "models": [m.props[1].split(b"\x00\x01")[0].decode() for m in models],
        "lclProps": sorted({k for mp in model_props for k in mp if k.startswith("Lcl")}),
        "materials": materials, "layerElementUV": len(find(g, b"LayerElementUV")),
        "layerElementColor": len(col_layers), "distinctColours": len(colours),
        "colours": sorted(colours), "raw": raw,
    }


def fbx_asserts(info, expect, kind):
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
    if abs(hi[2] - expect["tipRawZ"]) > 0.01:
        errs.append(f"raw max z {hi[2]} != steel tip {expect['tipRawZ']}")
    if not hi[2] > -lo[2]:
        errs.append(f"raw max z {hi[2]} not > -(raw min z) {-lo[2]}")
    worst = max(max(abs(a / 100 - b) for a, b in zip(lo, expect["bboxMin"])),
                max(abs(a / 100 - b) for a, b in zip(hi, expect["bboxMax"])))
    if worst > 1e-4:
        errs.append(f"bbox {lo}..{hi} cm differs from predicted by {worst} m")
    if kind == "vertexColour":
        if info["layerElementColor"] < 1 or info["distinctColours"] < 4:
            errs.append(f"colour layers {info['layerElementColor']} distinct {info['distinctColours']}")
        if len(info["materials"]) != 4:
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
        "expectedTipRawZ": EW.r(expect["tipRawZ"], 3), "bboxWorstDeviationM": EW.r(worst, 6),
        "rawVertexSha256": hashlib.sha256(json.dumps([round(c, 4) for c in raw]).encode()).hexdigest(),
        "errors": errs, "pass": not errs,
    }


def frames(base, tip, bmin, bmax):
    """Exported (-x, z, y) and predicted rendered (x, z, -y) frames from Blender coordinates."""
    def exported(v):
        return Vector((-v[0], v[2], v[1]))

    corners = [Vector((x, y, z)) for x in (bmin[0], bmax[0]) for y in (bmin[1], bmax[1]) for z in (bmin[2], bmax[2])]
    out = {}
    for name, f in (("exported", exported), ("predictedRendered", EW.to_exported)):
        cs = [f(c) for c in corners]
        lo = Vector([min(c[i] for c in cs) for i in range(3)])
        hi = Vector([max(c[i] for c in cs) for i in range(3)])
        centre = (lo + hi) / 2
        pts = {"grip": f(Vector()), "bladeBase": f(base), "bladeTip": f(tip)}
        out[name] = {"bboxMin": EW.m_and_studs(lo), "bboxMax": EW.m_and_studs(hi),
                     "bboxCentre": EW.m_and_studs(centre),
                     "points": {k: EW.m_and_studs(v) for k, v in pts.items()},
                     "relativeToBboxCentre": {k: EW.m_and_studs(v - centre) for k, v in pts.items()},
                     "_lo": list(lo), "_hi": list(hi)}
    return out


def export_fbx(out_blend, handoff):
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    obj = bpy.data.objects["Handle"]
    me = obj.data
    m = measure(me)
    fr = frames(m["bladeBase"], m["bladeTip"], m["bboxMin"], m["bboxMax"])
    me.transform(Matrix.Rotation(math.pi, 4, "Z"))  # (x, y, z) -> (-x, -y, z), det +1
    me.update()
    base_cols = {}
    for mat in me.materials:
        lin = (*C.rgb(RECIPES[mat.name]["base"]), 1.0)
        mat.node_tree.nodes["EB principled"].inputs["Base Color"].default_value = lin
        base_cols[mat.name] = EW.vec(lin)
    expect = {"tipRawZ": m["bladeTip"].y * 100.0, "bboxMin": fr["exported"]["_lo"], "bboxMax": fr["exported"]["_hi"]}
    handoff.mkdir(parents=True, exist_ok=True)
    fbx_vc = handoff / f"{ASSET_ID}.fbx"
    fbx_tex = handoff / f"{ASSET_ID}-textured.fbx"
    VC.export([obj], fbx_vc, bake_space_transform=True)
    if obj.name != "Handle":
        raise SystemExit("VC.export changed the Handle name")
    vc = fbx_asserts(fbx_walk(fbx_vc), expect, "vertexColour")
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
        bake_space_transform=True,
    )
    tex = fbx_asserts(fbx_walk(fbx_tex), expect, "textured")
    for f in fr.values():
        f.pop("_lo")
        f.pop("_hi")
    return {"vertexColour": {"path": rel(fbx_vc), "sha256": sha256(fbx_vc), "check": vc},
            "textured": {"path": rel(fbx_tex), "sha256": sha256(fbx_tex), "check": tex},
            "baseColoursLinear": base_cols, "frames": fr,
            "bladeBaseBlend": EW.vec(m["bladeBase"]), "bladeTipBlend": EW.vec(m["bladeTip"])}


# ---------------------------------------------------------------- main flow
def run(args):
    out_blend = EW.inside_repo(OUT_BLEND)
    spec_out = EW.inside_repo(SPEC_OUT)
    tex_dir = EW.inside_repo(TEX_DIR)
    preview_dir = EW.inside_repo(PREVIEW_DIR)
    handoff = EW.inside_repo(HANDOFF_DIR)
    if args.force:
        for p in (out_blend, spec_out):
            if p.exists():
                p.unlink()
        for d in (tex_dir, preview_dir, handoff):
            shutil.rmtree(d, ignore_errors=True)
    for p in (out_blend, spec_out):
        if p.exists():
            raise SystemExit(f"refusing to overwrite existing {p} (use --force)")
    before = protected_hashes()
    v1 = measure_v1()
    build = build_blend(out_blend)
    blend_sha = sha256(out_blend)
    tmp_a = Path(tempfile.mkdtemp(prefix="eldoria-v3-bake-a-"))
    tmp_b = Path(tempfile.mkdtemp(prefix="eldoria-v3-bake-b-"))
    try:
        baked_a, hashes_a = bake_from_blend(out_blend, tmp_a, ASSET_ID)
        checks = check_maps(bpy.data.objects["Handle"].data, baked_a)
        if args.single_bake:
            hashes_b, identical = None, None
        else:
            _b, hashes_b = bake_from_blend(out_blend, tmp_b, ASSET_ID)
            identical = hashes_a == hashes_b
            if not identical:
                raise SystemExit(f"NON-DETERMINISTIC bake: {hashes_a} vs {hashes_b}")
        tex_dir.mkdir(parents=True, exist_ok=True)
        final = {}
        for role, (p, _a) in baked_a.items():
            shutil.copyfile(p, tex_dir / p.name)
            final[role] = tex_dir / p.name
    finally:
        shutil.rmtree(tmp_a, ignore_errors=True)
        shutil.rmtree(tmp_b, ignore_errors=True)
    headers = {role: BW.read_png_header(p) for role, p in final.items()}
    for role, _suffix, _cs, channels, _slot in BW.MAPS:
        h = headers[role]
        if (h["width"], h["height"], h["bitDepth"], h["alpha"], h["channels"]) != (BW.SIZE, BW.SIZE, 8, False,
                                                                                    channels):
            raise SystemExit(f"{role}: unexpected PNG header {h}")
    previews = render_previews(final, preview_dir)  # replaces slots in memory; reopened below
    fbx = export_fbx(out_blend, handoff)
    if sha256(out_blend) != blend_sha:
        raise SystemExit("v3 .blend changed after save")
    after = protected_hashes()
    changed = [p for p in PROTECTED if before[p] != after[p]]
    m = build["measure"]
    silhouette = {
        "v1": v1, "v3": {k: v for k, v in m.items() if k not in ("bladeBase", "bladeTip")},
        "bladeWidthChangePct": EW.r(100 * (m["bladeWidthM"] / v1["bladeWidthM"] - 1), 1),
        "guardSpanChangePct": EW.r(100 * (m["guardSpanM"] / v1["guardSpanM"] - 1), 1),
        "lengthChangePct": EW.r(100 * (m["lengthM"] / v1["lengthM"] - 1), 1),
    }
    build["measure"] = silhouette["v3"]
    report = {
        "assetId": ASSET_ID, "blenderVersion": bpy.app.version_string, "build": build, "silhouette": silhouette,
        "blend": rel(out_blend), "blendSha256": blend_sha,
        "textures": {role: {"path": rel(p), "sha256": sha256(p), "png": headers[role]} for role, p in final.items()},
        "determinism": {"bakeA": hashes_a, "bakeB": hashes_b, "identical": identical},
        "checks": checks, "previews": [rel(p) for p in previews], "fbx": fbx,
        "protected": {"unchanged": not changed, "changed": changed, "sha256": after},
    }
    print("V3_REPORT " + json.dumps(report, indent=2))
    write_spec(spec_out, report)
    print(f"SPEC {rel(spec_out)}")
    failed = [k for k, v in checks.items() if not v["pass"]]
    uvr = build["uv"]
    if uvr["loopsOutside0to1"] or uvr["overlappingTrianglePairs"] or uvr["degenerateUvTriangles"]:
        failed.append("uv")
    if changed:
        failed.append(f"protected files changed: {changed}")
    for k in ("vertexColour", "textured"):
        if not fbx[k]["check"]["pass"]:
            failed.append(f"fbx {k}: {fbx[k]['check']['errors']}")
    if failed:
        raise SystemExit(f"ASSERTIONS FAILED: {failed} (outputs kept for review)")
    print("V3_OK")


def write_spec(path, rep):
    b = rep["build"]
    fr = rep["fbx"]["frames"]
    tex = []
    for role, _suffix, cs, channels, slot in BW.MAPS:
        t = rep["textures"][role]
        tex.append({"role": role, "robloxSlot": f"SurfaceAppearance.{slot}", "path": t["path"],
                    "size": [BW.SIZE, BW.SIZE], "bitDepth": 8, "channels": channels, "alpha": False,
                    "colourSpace": cs, "sha256": t["sha256"], "tracked": False})
    spec = {
        "id": ASSET_ID,
        "kind": "WEAPON",
        "name": "Human longsword v3 (hero candidate)",
        "category": "weapon",
        "status": "candidate - not uploaded",
        "approval": "candidate - not uploaded",
        "scope": "procedural rebuild + local bake + local FBX exports; no Studio import, no upload, no src/ edits",
        "gearSourceId": "GEAR-001",
        "source": rep["blend"],
        "sourceSha256": rep["blendSha256"],
        "generator": "tools/gen/build_longsword_v3.py",
        "license": EW.LICENSE,
        "provenance": "procedural, own design; no concept-board pixels",
        "provenanceNote": "geometry tables and Blender node recipes only, no external images; the concept boards "
                          "were looked at for judging the style only (rule LS-5), never used as input or copied",
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {EW.MISE_BLENDER_PIN}",
        "origin": "grip (build convention: hand grip at the Blender origin)",
        "triangles": b["triangles"],
        "maxTriangles": MAX_TRIS,
        "meshSha256": b["meshSha256"],
        "geometryDeterministic": b["geometryDeterministic"],
        "materialNames": list(MATS),
        "metalness": BW.METALNESS,
        "silhouetteVsV1": rep["silhouette"],
        "droppedToFitBudget": DROPPED,
        "uv": b["uv"],
        "normalMapConvention": "OpenGL",
        "normalMapCheck": rep["checks"]["openGlSignTest"] | {"flatTexel": rep["checks"]["flatNormalTexels"]},
        "metalnessCheck": rep["checks"]["metalness"],
        "bake": {"engine": "Cycles", "device": "CPU", "samples": BW.BAKE_SAMPLES, "seed": BW.BAKE_SEED,
                 "adaptiveSampling": False, "denoise": False, "threads": BW.BAKE_THREADS, "margin": BW.BAKE_MARGIN,
                 "recipe": "own v3 bake materials (tools/gen/build_longsword_v3.py build_v3_material); bake, UV, "
                           "checks and previews imported unedited from tools/gen/bake_weapon_textures.py",
                 "surface": ["gold engraving (Voronoi arc ornament + emblem rays) in colour, roughness and normal "
                             "(gold only)", "blade scratches in colour and roughness only (steel normal stays flat)",
                             "painted warm key / cool shadow and wide-AO gradient in the colour map",
                             "soft gold edge wear from a 10 mm Bevel-node gradient instead of a narrow outline"]},
        "determinism": rep["determinism"],
        "textures": tex,
        "orientation": {
            "status": "predicted from the v1 Studio measurement, not yet verified for v3",
            "blendFrame": "blade Blender +Y, width Z, thickness X (same as v1/v2)",
            "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z'), (x, y, z) -> (-x, -y, z)",
            "exportedAxes": "Blender (x, y, z) -> exported FBX (-x, z, y); blade on exported +Z",
            "studioImporterMeasured": "v1 (asset 127547414040683): importer renders X and Z mirrored "
                                      "(180 degrees about Y) and reads cm as studs (28x)",
            "predictedRenderedAxes": "Blender (x, y, z) -> rendered part-local (x, z, -y); blade tip on -Z, "
                                     "flat faces +/-X, width along Y",
            "emblemAndGems": "identical on both faces (+/-X); no side dependence",
            "bladeAxisExported": "+Z",
            "bladeAxisPredictedRendered": "-Z",
        },
        "exportedCoordinates": fr["exported"],
        "predictedRenderedCoordinates": fr["predictedRendered"] | {
            "note": "the importer centres the MeshPart on its bbox; Grip offsets use relativeToBboxCentre. "
                    "Prediction, not Studio-verified for v3."},
        "exports": {"vertexColourFbx": rep["fbx"]["vertexColour"], "texturedFbx": rep["fbx"]["textured"],
                    "baseColoursLinear": rep["fbx"]["baseColoursLinear"], "tracked": False,
                    "texturedNote": "one material slot ('Neutral | steel' name kept), no colour layer, UVMap only"},
        "previews": {"paths": rep["previews"], "renderer": "Eevee (local preview only, not Roblox rendering)",
                     "tracked": False},
        "notVerified": ["Studio import / rendering of either v3 FBX (orientation, scale, pivot)",
                        "SurfaceAppearance look of the maps in Roblox", "ViewportFrame icon look",
                        "vertex colours vs SurfaceAppearance on the textured FBX"],
        "notDone": ["upload", "Studio", "SurfaceAppearance setup", "src/ or Grip data",
                    "mise run assets prepare (would overwrite the textured previews)"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_longsword_v3.py --")
    ap.add_argument("--force", action="store_true", help="delete earlier v3 outputs first")
    ap.add_argument("--single-bake", action="store_true", help="tuning only: skip the second bake")
    run(ap.parse_args(argv))


if __name__ == "__main__":
    main()
