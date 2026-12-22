"""Shared per-material bake table and generic helpers for the weapon v3 generators.

Imported by the per-weapon generators (build_cleaver_v3.py first). It does NOT replace or edit
tools/gen/bake_weapon_textures.py (BW) or tools/gen/build_longsword_v3.py: the longsword v3 stays
frozen. It reuses BW's generic parts (node builder G, bake_all/route, setup_cycles, smart_uv,
uv_report, triangulate, PNG IO, preview camera helpers) and re-implements what is keyed to the
four longsword materials: the material builder, check_maps, fbx_asserts, frames.

Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1).

Equivalence with the longsword is NOT claimed: nothing here has been compared with a
longsword re-bake.

HOW TO ADD A MATERIAL
  1. Add an entry to MATERIALS: key = exact Blender material name, value = dict(metalness=0.0|1.0,
     bevel=<bevel node radius in m>, flat=<True if the normal map of this material stays flat, so
     the flat-texel check may sample it>, recipe=dict(...)).
  2. Required recipe keys: see REQUIRED. Optional feature keys switch effects on (each needs its own
     parameters, see build_material): wrap, hammer, grain, rust, pits, streak, gradient, scratches.
  3. Metalness is binary (0 or 1). Metal albedo must not sit near 0.04 (renders black at metalness 1):
     iron uses about #454342 (cleaver FIX run; painted key/gradient light is kept small, otherwise the
     baked iron turns pale). UNVERIFIED: an albedo <= ~75 at metalness 1 may render very dark in Roblox.
  4. Procedural rust or dirt inside a metal material must not touch the metalness map: it only
     changes colour and roughness (the metalness Value node is constant per material).
  5. A generator may override single recipes via the `overrides` argument of build_material so the
     table entry itself stays stable for other weapons.
Node names 'EB output', 'EB principled', 'EB emit <role>', object 'Handle' and UV layer 'UVMap'
are required by BW.bake_all/route and are kept.
"""

import hashlib
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402
import export_weapon as EW  # noqa: E402
import bake_weapon_textures as BW  # noqa: E402

REQUIRED = ("base", "shade", "edgeColour", "cavityColour", "keyColour", "coolColour", "mottle", "broad",
            "noiseScale", "edgeLo", "edgeHi", "edgeWear", "softRadius", "softLo", "softHi", "softWear",
            "aoDistance", "aoWide", "aoLo", "cavity", "aoCool", "key", "cool", "rough", "roughVar", "edgeRough")
LIGHT = tuple(Vector((0.30, 0.55, 0.78)).normalized())  # painted key direction (build frame, as the longsword)

# Materials of the library cleaver collection "WEAPON | Orc iron cleaver" (library base colours are
# linear and metal 0.5 for iron/steel). Iron albedo (#454342) is lighter than the library's 0.04 (it would
# render black at metalness 1): documented deviation.
MATERIALS = {
    "Ashlands | iron": dict(metalness=1.0, bevel=0.0030, flat=False, recipe=dict(
        base="#454342", shade="#2E2C2B", edgeColour="#8E8983", cavityColour="#1E1B1A", keyColour="#8A8176",
        coolColour="#2C2F38", mottle=0.6, broad=0.6, noiseScale=32.0, edgeLo=0.004, edgeHi=0.06, edgeWear=0.45,
        gradient=True, gradAxis="Z", gradY0=-0.05, gradY1=0.12, gradColour="#55514E", gradStrength=0.15,
        softRadius=0.008, softLo=0.01, softHi=0.14, softWear=0.2, aoDistance=0.03, aoWide=0.10, aoLo=0.5,
        cavity=0.75, aoCool=0.45, key=0.06, cool=0.28, rough=0.38, roughVar=0.22, edgeRough=-0.2,
        hammer=True, hammerScale=70.0, bumpStrength=0.55, bumpDistance=0.0014,
        rust=True, rustScale=7.0, rustLo=0.50, rustHi=0.62, rustCavity=0.85, rustStrength=0.9,
        rustColour="#5A2A14", rustColour2="#8A4A22", rustRough=0.3,
        pits=True, pitScale=120.0, pitStrength=0.5, scratches=0.18, scratchColour="#9C968F", scratchRough=0.12)),
    "Neutral | steel": dict(metalness=1.0, bevel=0.0025, flat=True, recipe=dict(
        base="#8A8E93", shade="#5C6068", edgeColour="#C4C1B8", cavityColour="#383B40", keyColour="#F2E2CA",
        coolColour="#4C566A", mottle=0.35, broad=0.2, noiseScale=45.0, edgeLo=0.004, edgeHi=0.05, edgeWear=0.7,
        softRadius=0.006, softLo=0.01, softHi=0.12, softWear=0.15, aoDistance=0.02, aoWide=0.08, aoLo=0.55,
        cavity=0.6, aoCool=0.4, key=0.12, cool=0.3, rough=0.34, roughVar=0.12, edgeRough=-0.1,
        scratches=0.4, scratchColour="#E4E8EC", scratchRough=0.18)),
    "Ashlands | rust": dict(metalness=0.0, bevel=0.0030, flat=False, recipe=dict(
        base="#753A1C", shade="#341709", edgeColour="#A8662F", cavityColour="#24100A", keyColour="#C98C5C",
        coolColour="#2E2430", mottle=0.7, broad=0.4, noiseScale=55.0, edgeLo=0.01, edgeHi=0.1, edgeWear=0.4,
        softRadius=0.006, softLo=0.01, softHi=0.15, softWear=0.0, aoDistance=0.02, aoWide=0.06, aoLo=0.5,
        cavity=0.6, aoCool=0.4, key=0.22, cool=0.25, rough=0.88, roughVar=0.1, edgeRough=-0.1,
        hammer=True, hammerScale=140.0, bumpStrength=0.6, bumpDistance=0.0012)),
    "Ashlands | bone": dict(metalness=0.0, bevel=0.0030, flat=False, recipe=dict(
        base="#D4C8A6", shade="#9C8C64", edgeColour="#F2EAD0", cavityColour="#42321C", keyColour="#FFEBC8",
        coolColour="#42404E", mottle=0.55, broad=0.4, noiseScale=40.0, edgeLo=0.01, edgeHi=0.12, edgeWear=0.3,
        softRadius=0.008, softLo=0.01, softHi=0.15, softWear=0.0, aoDistance=0.02, aoWide=0.07, aoLo=0.5,
        cavity=0.7, aoCool=0.5, key=0.28, cool=0.3, rough=0.6, roughVar=0.14, edgeRough=-0.08,
        streak=0.55, streakScale=(70.0, 7.0, 70.0), streakColour="#7C6A46",
        grain=True, grainScale=60.0, bumpStrength=0.3, bumpDistance=0.0008)),
    "Ashlands | hide": dict(metalness=0.0, bevel=0.0030, flat=False, recipe=dict(
        base="#704B33", shade="#33200F", edgeColour="#A87C52", cavityColour="#1C1008", keyColour="#C9925A",
        coolColour="#33283A", mottle=0.5, broad=0.35, noiseScale=55.0, edgeLo=0.01, edgeHi=0.12, edgeWear=0.3,
        softRadius=0.008, softLo=0.01, softHi=0.15, softWear=0.0, aoDistance=0.02, aoWide=0.06, aoLo=0.5,
        cavity=0.75, aoCool=0.55, key=0.3, cool=0.35, rough=0.8, roughVar=0.12, edgeRough=-0.08,
        wrap=True, wrapPitch=0.02, wrapDark=0.8, wrapAxis="Y", bumpStrength=0.7, bumpDistance=0.0015)),
    "Ashlands | fur": dict(metalness=0.0, bevel=0.0030, flat=False, recipe=dict(
        base="#5E4733", shade="#2A1D12", edgeColour="#9A8264", cavityColour="#150D07", keyColour="#B89270",
        coolColour="#2C2A3A", mottle=0.7, broad=0.5, noiseScale=50.0, edgeLo=0.01, edgeHi=0.14, edgeWear=0.25,
        softRadius=0.006, softLo=0.01, softHi=0.15, softWear=0.0, aoDistance=0.03, aoWide=0.08, aoLo=0.45,
        cavity=0.8, aoCool=0.5, key=0.3, cool=0.3, rough=0.93, roughVar=0.05, edgeRough=-0.05,
        streak=0.6, streakScale=(120.0, 12.0, 120.0), streakColour="#8E7556",
        gradient=True, gradY0=0.16, gradY1=0.04, gradColour="#B09878", gradStrength=0.55)),
}


def srgb(h):
    return BW.srgb(h)


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def rel(p):
    return str(Path(p).resolve().relative_to(REPO)).replace("\\", "/")


def metalness_table(names):
    return {n: MATERIALS[n]["metalness"] for n in names}


def bevel_table(names):
    return {n: MATERIALS[n]["bevel"] for n in names}


def validate_table(names):
    for n in names:
        if n not in MATERIALS:
            raise SystemExit(f"material {n!r} not in the weapon_bake_lib table")
        e = MATERIALS[n]
        if e["metalness"] not in (0.0, 1.0):
            raise SystemExit(f"{n}: metalness must be 0 or 1")
        miss = [k for k in REQUIRED if k not in e["recipe"]]
        if miss:
            raise SystemExit(f"{n}: recipe keys missing {miss}")


# ---------------------------------------------------------------- mesh helpers
def loft(bm, rings, mat, smooth=False, caps=(True, True)):
    """Bridge rings (lists of Vectors; a 1-point ring is an apex); ngon caps at open ends.
    mat: one material index, or a sequence with one index per ring segment (point i to i+1)."""
    vs = [[bm.verts.new(p) for p in ring] for ring in rings]
    faces = []

    def mi(i):
        return mat[i] if isinstance(mat, (list, tuple)) else mat

    for a, b in zip(vs, vs[1:]):
        if len(a) == 1 or len(b) == 1:
            apex, ring = (a[0], b) if len(a) == 1 else (b[0], a)
            for i in range(len(ring)):
                f = bm.faces.new((ring[i], ring[(i + 1) % len(ring)], apex))
                f.material_index = mi(i)
                faces.append(f)
        else:
            n = len(a)
            for i in range(n):
                f = bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
                f.material_index = mi(i)
                faces.append(f)
    cap_mat = mi(0)
    if caps[0] and len(vs[0]) > 2:
        f = bm.faces.new(vs[0])
        f.material_index = cap_mat
        faces.append(f)
    if caps[1] and len(vs[-1]) > 2:
        f = bm.faces.new(list(reversed(vs[-1])))
        f.material_index = cap_mat
        faces.append(f)
    for f in faces:
        f.smooth = smooth
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    return faces


def lathe_ring_y(r, y, sides, start_deg=0.0):
    """Ring around the build Y axis (x, z plane), matching the longsword lathe_ring (no x scale)."""
    return [Vector((r * math.cos(math.radians(start_deg) + 2 * math.pi * k / sides), y,
                    r * math.sin(math.radians(start_deg) + 2 * math.pi * k / sides))) for k in range(sides)]


def axis_frame(direction):
    d = Vector(direction).normalized()
    helper = Vector((1.0, 0.0, 0.0)) if abs(d.x) < 0.9 else Vector((0.0, 0.0, 1.0))
    u = d.cross(helper).normalized()
    return d, u, d.cross(u).normalized()


def axis_ring(base, direction, s, r, sides, start_deg=0.0):
    """Ring of radius r at distance s along `direction` from `base` (r == 0 gives a 1-point apex)."""
    d, u, v = axis_frame(direction)
    c = Vector(base) + d * s
    if r == 0.0:
        return [c]
    return [c + r * (u * math.cos(math.radians(start_deg) + 2 * math.pi * k / sides)
                     + v * math.sin(math.radians(start_deg) + 2 * math.pi * k / sides)) for k in range(sides)]


def interp(table, y):
    """Piecewise-linear interpolation over ((y, value), ...) sorted by y."""
    if y <= table[0][0]:
        return table[0][1]
    for (y0, v0), (y1, v1) in zip(table, table[1:]):
        if y <= y1:
            return v0 if y1 == y0 else v0 + (v1 - v0) * (y - y0) / (y1 - y0)
    return table[-1][1]


# ---------------------------------------------------------------- generic bake material
def build_material(mat, rc, metalness, bevel_radius):
    """Procedural bake material from a recipe. Nodes keep the names BW.bake_all/route expect."""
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
    bev.inputs["Radius"].default_value = bevel_radius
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
    bump_terms = []
    if rc.get("streak"):  # anisotropic noise: streaks along the build Y axis (bone grain, fur strands)
        mp = g.n("ShaderNodeMapping", vector_type="POINT")
        g.link(obj, mp.inputs["Vector"])
        mp.inputs["Scale"].default_value = rc["streakScale"]
        st = g.maprange(g.noise(mp.outputs["Vector"], 1.0, detail=2.0, rough=0.55), 0.4, 0.66)
        col = g.mix(g.math("MULTIPLY", st, rc["streak"]), col, srgb(rc["streakColour"]))
        rough = g.math("ADD", rough, g.math("MULTIPLY", st, -0.06))
    if rc.get("gradient"):  # colour gradient along build axis gradAxis (default Y; fur tips, iron spine-to-edge)
        col = g.mix(g.math("MULTIPLY", g.maprange(sep.outputs[rc.get("gradAxis", "Y")], rc["gradY0"], rc["gradY1"]),
                           rc["gradStrength"]), col, srgb(rc["gradColour"]))
    if rc.get("pits"):  # sparse small pits (darker, rougher): Voronoi spots gated by low-frequency noise
        vor = g.n("ShaderNodeTexVoronoi", voronoi_dimensions="3D", feature="F1")
        g.link(obj, vor.inputs["Vector"])
        vor.inputs["Scale"].default_value = rc["pitScale"]
        gate = g.maprange(g.noise(obj, 9.0, detail=2.0, rough=0.5), 0.5, 0.62)
        pit = g.math("MULTIPLY", g.maprange(vor.outputs["Distance"], 0.2, 0.07), gate)
        col = g.mix(g.math("MULTIPLY", pit, rc["pitStrength"]), col, srgb(rc["cavityColour"]))
        rough = g.math("ADD", rough, g.math("MULTIPLY", pit, 0.2))
    if rc.get("scratches"):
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
        col = g.mix(g.math("MULTIPLY", lines, rc["scratches"]), col, srgb(rc["scratchColour"]))
        rough = g.math("ADD", rough, g.math("MULTIPLY", lines, rc.get("scratchRough", 0.15)))
    if rc.get("rust"):  # colour + roughness only: the metalness Value node stays constant
        patch = g.maprange(g.noise(obj, rc["rustScale"], detail=4.0, rough=0.6), rc["rustLo"], rc["rustHi"])
        rm = g.math("MAXIMUM", patch, g.math("MULTIPLY", cavity, rc["rustCavity"]))
        speck = g.maprange(g.noise(obj, rc["rustScale"] * 6.0, detail=3.0, rough=0.6), 0.45, 0.7)
        rcol = g.mix(speck, srgb(rc["rustColour"]), srgb(rc["rustColour2"]))
        col = g.mix(g.math("MULTIPLY", rm, rc["rustStrength"]), col, rcol)
        rough = g.math("ADD", rough, g.math("MULTIPLY", rm, rc["rustRough"]))
    if rc.get("wrap"):  # helical wrap around the build Y axis (same maths as the longsword grip)
        ang = g.math("ARCTAN2", sep.outputs["Z"], sep.outputs["X"])
        phase = g.math("ADD", g.math("MULTIPLY", sep.outputs["Y"], 2 * math.pi / rc["wrapPitch"]), ang)
        band = g.maprange(g.math("SINE", phase), -0.2, 0.9)
        col = g.mix(g.math("MULTIPLY", g.math("SUBTRACT", 1.0, band), rc["wrapDark"]), col, srgb(rc["shade"]))
        bump_terms.append(band)
        rough = g.math("ADD", rough, g.math("MULTIPLY", band, -0.06))
    if rc.get("hammer"):
        bump_terms.append(g.noise(obj, rc["hammerScale"], detail=2.0, rough=0.5))
    if rc.get("grain"):
        bump_terms.append(g.noise(obj, rc["grainScale"], detail=3.0, rough=0.6))
    col = g.mix(g.math("MULTIPLY", lit, rc["key"]), col, srgb(rc["keyColour"]))
    coolf = g.math("MAXIMUM", g.math("MULTIPLY", g.math("SUBTRACT", 1.0, lit), rc["cool"]),
                   g.math("MULTIPLY", shadow, rc["aoCool"]))
    col = g.mix(coolf, col, srgb(rc["coolColour"]))
    wear = g.math("MULTIPLY", soft_edge, g.maprange(broad, 0.25, 0.6, 0.5, 1.0))
    col = g.mix(g.math("MULTIPLY", wear, rc["softWear"]), col, srgb(rc["edgeColour"]))
    col = g.mix(g.math("MULTIPLY", edge, rc["edgeWear"]), col, srgb(rc["edgeColour"]))
    col = g.mix(g.math("MULTIPLY", cavity, rc["cavity"]), col, srgb(rc["cavityColour"]))
    rough = g.math("ADD", rough, g.math("MULTIPLY", g.math("MAXIMUM", edge, wear), rc["edgeRough"]))
    rough = g.math("MAXIMUM", g.math("MINIMUM", rough, 0.95), 0.05)
    metal = g.n("ShaderNodeValue", "EB metal value")
    metal.outputs[0].default_value = metalness
    if bump_terms:
        h = bump_terms[0]
        for t in bump_terms[1:]:
            h = g.math("ADD", h, t)
        bump = g.n("ShaderNodeBump", "EB bump")
        bump.inputs["Strength"].default_value = rc["bumpStrength"]
        bump.inputs["Distance"].default_value = rc["bumpDistance"]
        g.link(h, bump.inputs["Height"])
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
    mat["eldoria_metalness"] = metalness


# ---------------------------------------------------------------- map checks (material-table driven)
def check_maps(me, baked, names, bevels=None):
    """Generic version of BW.check_maps: flat texels on materials with flat=True, OpenGL sign test at
    convex flat-shaded edges, binary metalness. `names` = the material slot names (table keys)."""
    size = BW.SIZE
    nrm = baked["normal"][1]
    met = baked["metalness"][1][..., 0]
    uvl = me.uv_layers[0].data
    mats = [m.name for m in me.materials]
    bev = {n: (bevels or {}).get(n, MATERIALS[n]["bevel"]) for n in names}
    flat_names = [n for n in names if MATERIALS[n]["flat"]]
    tris = []
    for p in me.polygons:
        pts = [me.vertices[i].co.copy() for i in p.vertices]
        uv = [tuple(uvl[li].uv) for li in p.loop_indices]
        tris.append((p, pts, uv))
    edge_faces = {}
    for p in me.polygons:
        for k in p.edge_keys:
            edge_faces.setdefault(k, []).append(p.index)
    creases = []
    for k, fs in edge_faces.items():
        if len(fs) == 2 and me.polygons[fs[0]].normal.angle(me.polygons[fs[1]].normal) > math.radians(5):
            creases.append((me.vertices[k[0]].co.copy(), me.vertices[k[1]].co.copy()))
    flat = []
    for p, pts, uv in tris:
        name = mats[p.material_index]
        if name not in flat_names:
            continue
        c = sum(pts, Vector()) / 3
        dmin = min(BW._seg_dist(c, a, b) for a, b in creases)
        if dmin < 2.5 * bev[name]:
            continue
        cu = sum(q[0] for q in uv) / 3
        cv = sum(q[1] for q in uv) / 3
        px = BW._sample(nrm, cu, cv)
        flat.append({"material": name, "smooth": bool(p.use_smooth), "area": p.area,
                     "texel": [int(px[0]), int(px[1]), int(px[2])], "creaseDistM": round(dmin, 4)})
    flat.sort(key=lambda d: -d["area"])
    flat_sel = flat[:8]
    worst_flat = max((max(abs(a - b) for a, b in zip(d["texel"], (128, 128, 255))) for d in flat_sel), default=None)
    agree_x = agree_y = flip_y = n_x = n_y = 0
    for k, fs in edge_faces.items():
        if len(fs) != 2:
            continue
        for fi, gi in ((fs[0], fs[1]), (fs[1], fs[0])):
            f = me.polygons[fi]
            gpoly = me.polygons[gi]
            name = mats[f.material_index]
            if f.use_smooth or f.normal.angle(gpoly.normal) < math.radians(25):
                continue
            pts = [me.vertices[i].co.copy() for i in f.vertices]
            uv = [tuple(uvl[li].uv) for li in f.loop_indices]
            fr = BW._tangent_frame(pts, uv)
            if fr is None:
                continue
            t, b, n = fr
            a, bb = me.vertices[k[0]].co, me.vertices[k[1]].co
            mid = (a + bb) / 2
            cen = sum(pts, Vector()) / 3
            ed = (bb - a).normalized()
            o = (mid - cen) - ed * ed.dot(mid - cen)
            if o.length < 1e-9:
                continue
            o.normalize()
            if gpoly.normal.dot(o) <= 0:
                continue
            q = mid - o * (0.35 * bev[name])
            v0, v1, v2 = pts[1] - pts[0], pts[2] - pts[0], q - pts[0]
            d00, d01, d11, d20, d21 = v0.dot(v0), v0.dot(v1), v1.dot(v1), v2.dot(v0), v2.dot(v1)
            den = d00 * d11 - d01 * d01
            if abs(den) < 1e-18:
                continue
            w1 = (d11 * d20 - d01 * d21) / den
            w2 = (d00 * d21 - d01 * d20) / den
            w0 = 1 - w1 - w2
            if min(w0, w1, w2) < 0.02:
                continue
            if min(math.dist(uv[i], uv[(i + 1) % 3]) for i in range(3)) * size < 4:
                continue
            qu = w0 * uv[0][0] + w1 * uv[1][0] + w2 * uv[2][0]
            qv = w0 * uv[0][1] + w1 * uv[1][1] + w2 * uv[2][1]
            px = BW._sample(nrm, qu, qv)
            mx, my = px[0] / 127.5 - 1, px[1] / 127.5 - 1
            ex, ey = gpoly.normal.dot(t), gpoly.normal.dot(b)
            if abs(ex) > 0.2 and abs(mx) > 0.05:
                n_x += 1
                agree_x += int((ex > 0) == (mx > 0))
            if abs(ey) > 0.2 and abs(my) > 0.05:
                n_y += 1
                agree_y += int((ey > 0) == (my > 0))
                flip_y += int((ey > 0) == (my < 0))
    nonbin = (met != 0) & (met != 255)
    ys, xs = np.nonzero(nonbin)
    unexplained = 0
    for y, x in zip(ys, xs):
        win = met[max(0, y - 2):y + 3, max(0, x - 2):x + 3]
        if not ((win == 0).any() and (win == 255).any()):
            unexplained += 1
    # metalness must match the table per material: sample the UV centroid of each triangle
    per_mat = {}
    for p, pts, uv in tris:
        name = mats[p.material_index]
        cu = sum(q[0] for q in uv) / 3
        cv = sum(q[1] for q in uv) / 3
        want = int(MATERIALS[name]["metalness"] * 255)
        per_mat.setdefault(name, [0, 0])
        per_mat[name][1] += 1
        if int(BW._sample(baked["metalness"][1][..., 0], cu, cv)) == want:
            per_mat[name][0] += 1
    return {
        "flatNormalTexels": {"method": "nearest texel at the centroid of the largest triangles of materials "
                                       "with flat=True that lie >= 2.5 bevel radii from every crease edge "
                                       "(dihedral > 5 deg)",
                             "materials": flat_names, "samples": flat_sel, "worstDeviation": worst_flat,
                             "pass": worst_flat is not None and worst_flat <= 2},
        "openGlSignTest": {"method": "at convex edges (>= 25 deg) of flat-shaded faces, sample 0.35 bevel radii "
                                     "inside the face; sign(R-128) must match neighbourNormal.T and sign(G-128) "
                                     "neighbourNormal.B with B = dP/dv (+V up = OpenGL); DirectX would flip G",
                           "samplesX": n_x, "agreeX": agree_x, "samplesY": n_y, "agreeYOpenGL": agree_y,
                           "agreeYDirectX": flip_y,
                           "pass": n_y >= 10 and agree_y >= 0.9 * n_y and n_x >= 10 and agree_x >= 0.9 * n_x},
        "metalness": {"texels0": int((met == 0).sum()), "texels255": int((met == 255).sum()),
                      "nonBinaryTexels": int(nonbin.sum()), "nonBinaryNotAtBorder": unexplained,
                      "perMaterialTriangleCentroidMatchesTable": {k: {"match": v[0], "of": v[1]}
                                                                 for k, v in per_mat.items()},
                      "pass": unexplained == 0 and all(v[0] >= 0.95 * v[1] for v in per_mat.values())},
    }


# ---------------------------------------------------------------- FBX read-back (generic)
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
        raise SystemExit(f"{Path(path).name}: expected one Geometry, got {len(geoms)}")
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


def fbx_asserts(info, expect, kind, n_materials, check_edge_y=True):
    """expect: headRawZ (cm, +Z = head), edgeRawY (cm, +Y = cutting edge side), bboxMin/bboxMax (raw cm)."""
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
        errs.append(f"raw max z {hi[2]} != head extreme {expect['headRawZ']}")
    if not hi[2] > -lo[2]:
        errs.append(f"raw max z {hi[2]} not > -(raw min z) {-lo[2]}: head not on +Z")
    if check_edge_y and abs(hi[1] - expect["edgeRawY"]) > 0.01:
        errs.append(f"raw max y {hi[1]} != edge extreme {expect['edgeRawY']}")
    if check_edge_y and not hi[1] > -lo[1]:
        errs.append(f"raw max y {hi[1]} not > -(raw min y) {-lo[1]}: edge not on +Y")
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
        "rawMaxY": EW.r(hi[1], 3), "expectedHeadRawZ": EW.r(expect["headRawZ"], 3),
        "expectedEdgeRawY": EW.r(expect["edgeRawY"], 3), "bboxWorstDeviationM": EW.r(worst, 6),
        "rawVertexSha256": hashlib.sha256(json.dumps([round(c, 4) for c in raw]).encode()).hexdigest(),
        "errors": errs, "pass": not errs,
    }


def frames(named_points, bmin, bmax):
    """Exported (-x, z, y) and predicted rendered (x, z, -y) frames from build coordinates."""
    def exported(v):
        return Vector((-v[0], v[2], v[1]))

    corners = [Vector((x, y, z)) for x in (bmin[0], bmax[0]) for y in (bmin[1], bmax[1]) for z in (bmin[2], bmax[2])]
    out = {}
    for name, f in (("exported", exported), ("predictedRendered", EW.to_exported)):
        cs = [f(c) for c in corners]
        lo = Vector([min(c[i] for c in cs) for i in range(3)])
        hi = Vector([max(c[i] for c in cs) for i in range(3)])
        centre = (lo + hi) / 2
        pts = {k: f(Vector(v)) for k, v in named_points.items()}
        out[name] = {"bboxMin": EW.m_and_studs(lo), "bboxMax": EW.m_and_studs(hi),
                     "bboxCentre": EW.m_and_studs(centre),
                     "sizeStuds": EW.vec([(hi[i] - lo[i]) / C.STUD for i in range(3)], 3),
                     "points": {k: EW.m_and_studs(v) for k, v in pts.items()},
                     "relativeToBboxCentre": {k: EW.m_and_studs(v - centre) for k, v in pts.items()},
                     "_lo": list(lo), "_hi": list(hi)}
    return out


# ---------------------------------------------------------------- bake pipeline + previews
def bake_pipeline(out_blend, tex_dir, asset_id, names, single_bake=False, bevels=None):
    """Bake twice (separate temp dirs), compare PNG hashes, copy A into tex_dir, check the maps."""
    import shutil
    import tempfile
    tmp_a = Path(tempfile.mkdtemp(prefix="eldoria-wbl-a-"))
    tmp_b = Path(tempfile.mkdtemp(prefix="eldoria-wbl-b-"))
    try:
        baked_a, hashes_a = BW.bake_from_blend(out_blend, tmp_a, asset_id)
        checks = check_maps(bpy.data.objects["Handle"].data, baked_a, names, bevels)
        if single_bake:
            hashes_b, identical = None, None
        else:
            _b, hashes_b = BW.bake_from_blend(out_blend, tmp_b, asset_id)
            identical = hashes_a == hashes_b
            if not identical:
                raise SystemExit(f"NON-DETERMINISTIC bake: {hashes_a} vs {hashes_b}")
        Path(tex_dir).mkdir(parents=True, exist_ok=True)
        final = {}
        for role, (p, _a) in baked_a.items():
            shutil.copyfile(p, Path(tex_dir) / p.name)
            final[role] = Path(tex_dir) / p.name
    finally:
        shutil.rmtree(tmp_a, ignore_errors=True)
        shutil.rmtree(tmp_b, ignore_errors=True)
    headers = {role: BW.read_png_header(p) for role, p in final.items()}
    for role, _suffix, _cs, channels, _slot in BW.MAPS:
        h = headers[role]
        if (h["width"], h["height"], h["bitDepth"], h["alpha"], h["channels"]) != (BW.SIZE, BW.SIZE, 8, False,
                                                                                    channels):
            raise SystemExit(f"{role}: unexpected PNG header {h}")
    return final, headers, checks, {"bakeA": hashes_a, "bakeB": hashes_b, "identical": identical}


def render_extra_views(preview_dir, views):
    """Extra Eevee looks after BW.render_previews (which has no view of the -X flat). Re-uses its
    camera and the same three suns / grey world; the object keeps the preview material in memory."""
    preview_dir = Path(preview_dir)
    scene = bpy.context.scene
    obj = bpy.data.objects["Handle"]
    cam = bpy.data.objects["PREVIEW | camera"]
    for o in [o for o in bpy.data.objects if o.type == "LIGHT"]:
        bpy.data.objects.remove(o)
    BW._sun(scene, "PREVIEW | key", 3.2, (1.0, 0.93, 0.82), (50, 0, -35))
    BW._sun(scene, "PREVIEW | rim", 3.5, (1.0, 0.72, 0.42), (-60, 0, 160))
    BW._sun(scene, "PREVIEW | fill", 0.8, (0.70, 0.80, 1.0), (60, 0, 110))
    scene.world = BW._flat_world("PREVIEW | studio extra", (0.42, 0.42, 0.44))
    r = scene.render
    r.film_transparent = False
    r.image_settings.color_mode = "RGB"
    r.resolution_x = r.resolution_y = BW.PREVIEW_SIZE
    written = []
    for name, d in views:
        BW._frame_camera(cam, obj, d, margin=1.12)
        r.filepath = str(preview_dir / f"{name}.png")
        bpy.ops.render.render(write_still=True)
        written.append(preview_dir / f"{name}.png")
    r.filepath = "//"
    return written
