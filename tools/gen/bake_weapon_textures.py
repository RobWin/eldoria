"""Texture pilot (Slice T1): UV-unwrap the single-asset longsword and bake PBR maps
(colour, OpenGL normal, roughness, metalness) locally. No FBX export, no Studio,
no upload, no src/ edits.

Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/bake_weapon_textures.py -- \
      --source-blend assets/source/eldoria-weapon-longsword-v1.blend \
      --asset-id eldoria-weapon-longsword-v2-textured \
      --out-blend assets/source/eldoria-weapon-longsword-v2-textured.blend \
      --spec-out assets/specs/eldoria-weapon-longsword-v2-textured.json

  # bake-only (determinism check from a separate process, any directory):
  blender ... --python tools/gen/bake_weapon_textures.py -- \
      --bake-only DIR --out-blend assets/source/eldoria-weapon-longsword-v2-textured.blend

Steps of the full run:
 1. open the v1 .blend (read only; its SHA-256 must be unchanged), triangulate the
    Handle, smart-UV-project ONE UV layer into 0..1, check it (one layer, inside 0..1,
    no overlapping islands, triangle count), measure texel density and seams;
 2. rebuild the four materials (same names, same order) as procedural bake materials
    (no image nodes): colour with painted edge wear / cavity, Bevel-node normal recipe,
    roughness, metalness steel 1 / gold 1 / leather 0 / gem 0 (deviation from v1 0.5);
 3. save the NEW v2 .blend with common.save_blend BEFORE any image node exists and
    scan it for absolute paths; it is never re-saved afterwards;
 4. reopen v2, bake (Cycles CPU, fixed seed and samples, no adaptive sampling, no
    denoise) into temp dir A, reopen, bake into temp dir B, compare SHA-256 of every
    PNG, copy A to assets/export/textures/<id>/ (git-ignored);
 5. assert 1024x1024 8-bit PNGs without alpha, flat normal texel (128,128,255) +/-2,
    OpenGL green channel (sign test at bevelled edges), binary metalness;
 6. Eevee previews with the baked maps (4 views + transparent icon 256/512) into
    assets/previews/<id>/ (git-ignored); 7. write the spec JSON.
"""

import argparse
import hashlib
import json
import math
import shutil
import struct
import sys
import tempfile
import zlib
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Quaternion, Vector

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402
import export_weapon as EW  # noqa: E402  (LICENSE, MISE_BLENDER_PIN, helpers; no side effects)

SIZE = 1024
BAKE_SAMPLES = 64
BAKE_SEED = 0
BAKE_THREADS = 4
BAKE_MARGIN = 4
UV_ISLAND_MARGIN = 0.01
UV_ANGLE_LIMIT_DEG = 66.0
UV_PACK_MARGIN = 0.008  # fraction of the UV square (about 8 px at 1024)
MATERIAL_ORDER = ("Neutral | steel", "Neutral | leather", "Neutral | gold", "Greenvale | steel blue")
METALNESS = {"Neutral | steel": 1.0, "Neutral | leather": 0.0, "Neutral | gold": 1.0,
             "Greenvale | steel blue": 0.0}
V1_METALLIC = {"Neutral | steel": 0.5, "Neutral | leather": 0.0, "Neutral | gold": 0.5,
               "Greenvale | steel blue": 0.5}
BEVEL_RADIUS = {"Neutral | steel": 0.0025, "Neutral | leather": 0.003, "Neutral | gold": 0.004,
                "Greenvale | steel blue": 0.002}
MAPS = (  # role, file suffix, colour space, channels, Roblox SurfaceAppearance slot
    ("colour", "color", "sRGB", 3, "ColorMap"),
    ("normal", "normal", "Non-Color", 3, "NormalMap"),
    ("roughness", "roughness", "Non-Color", 1, "RoughnessMap"),
    ("metalness", "metalness", "Non-Color", 1, "MetalnessMap"),
)
PREVIEW_SIZE = 640
ICON_SIZES = (256, 512)


def srgb(hexstr):
    return (*C.rgb(hexstr), 1.0)


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def rel(p):
    return str(Path(p).resolve().relative_to(REPO)).replace("\\", "/")


# ---------------------------------------------------------------- PNG (deterministic, no metadata)
def write_png(path, rows_top_down, channels):
    """rows_top_down: uint8 array (h, w, channels). Filter 0, zlib level 9, no ancillary chunks."""
    h, w = rows_top_down.shape[:2]
    ctype = {1: 0, 3: 2}[channels]
    raw = b"".join(b"\x00" + rows_top_down[y].tobytes() for y in range(h))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    data = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ctype, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    Path(path).write_bytes(data)


def read_png_header(path):
    data = Path(path).read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise SystemExit(f"not a PNG: {path}")
    w, h, depth, ctype = struct.unpack(">IIBB", data[16:26])
    return {"width": w, "height": h, "bitDepth": depth, "colorType": ctype,
            "alpha": ctype in (4, 6), "channels": {0: 1, 2: 3, 4: 2, 6: 4}.get(ctype)}


def image_array(img):
    """Byte image -> uint8 (h, w, 4), row 0 = bottom (Blender order)."""
    w, h = img.size
    buf = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(buf)
    return np.clip(np.rint(buf * 255.0), 0, 255).astype(np.uint8).reshape(h, w, 4)


# ---------------------------------------------------------------- mesh / UV
def triangulate(me):
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
    bm.to_mesh(me)
    bm.free()
    me.update()


def smart_uv(obj):
    vl = bpy.context.view_layer
    for uv in list(obj.data.uv_layers):
        obj.data.uv_layers.remove(uv)
    obj.data.uv_layers.new(name="UVMap")
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    vl.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    res = bpy.ops.uv.smart_project(angle_limit=math.radians(UV_ANGLE_LIMIT_DEG), island_margin=UV_ISLAND_MARGIN,
                                   area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    if "FINISHED" not in res:
        raise SystemExit(f"smart_project failed: {res}")
    # tuning pass 1: re-pack (uniform scale, rotation allowed) to fill the 0..1 square
    bpy.ops.uv.select_all(action="SELECT")
    res = bpy.ops.uv.pack_islands(udim_source="CLOSEST_UDIM", rotate=True, scale=True, margin_method="FRACTION",
                                  margin=UV_PACK_MARGIN, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    if "FINISHED" not in res:
        raise SystemExit(f"pack_islands failed: {res}")


def _tri_overlap(a, b, eps=1e-7):
    """2D SAT: True only if the triangles overlap with positive area (touching edges do not count)."""
    for tri in (a, b):
        for i in range(3):
            p, q = tri[i], tri[(i + 1) % 3]
            nx, ny = q[1] - p[1], p[0] - q[0]
            pa = [nx * x + ny * y for x, y in a]
            pb = [nx * x + ny * y for x, y in b]
            if min(pa) >= max(pb) - eps * (abs(nx) + abs(ny)) or min(pb) >= max(pa) - eps * (abs(nx) + abs(ny)):
                return False
    return True


def uv_report(me):
    if len(me.uv_layers) != 1:
        raise SystemExit(f"expected exactly one UV layer, got {[u.name for u in me.uv_layers]}")
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    uvl = bm.loops.layers.uv.active
    tris, out_of_range, degenerate = [], 0, 0
    for f in bm.faces:
        if len(f.loops) != 3:
            raise SystemExit("mesh is not triangulated")
        uv = [tuple(l[uvl].uv) for l in f.loops]
        out_of_range += sum(1 for u, v in uv if not (0.0 <= u <= 1.0 and 0.0 <= v <= 1.0))
        a2 = (uv[1][0] - uv[0][0]) * (uv[2][1] - uv[0][1]) - (uv[2][0] - uv[0][0]) * (uv[1][1] - uv[0][1])
        if abs(a2) < 1e-12:
            degenerate += 1
        tris.append((f.index, uv, abs(a2) / 2, f.calc_area(), f.material_index))
    # islands: faces joined across an edge when both edge ends have identical UVs
    parent = list(range(len(bm.faces)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    seams, seam_len, open_edges = 0, 0.0, 0
    for e in bm.edges:
        if len(e.link_faces) != 2:
            open_edges += 1
            continue
        f1, f2 = e.link_faces
        same = True
        for v in e.verts:
            u1 = next(l[uvl].uv for l in f1.loops if l.vert == v)
            u2 = next(l[uvl].uv for l in f2.loops if l.vert == v)
            if (u1 - u2).length > 1e-6:
                same = False
        if same:
            parent[find(f1.index)] = find(f2.index)
        else:
            seams += 1
            seam_len += e.calc_length()
    island = [find(i) for i in range(len(bm.faces))]
    n_islands = len(set(island))
    # overlap: all triangle pairs (bbox prune), positive-area intersection only
    boxes = [(min(p[0] for p in t[1]), min(p[1] for p in t[1]), max(p[0] for p in t[1]), max(p[1] for p in t[1]))
             for t in tris]
    order = sorted(range(len(tris)), key=lambda i: boxes[i][0])
    overlaps = []
    for ii, i in enumerate(order):
        for j in order[ii + 1:]:
            if boxes[j][0] >= boxes[i][2]:
                break
            if boxes[j][1] >= boxes[i][3] or boxes[i][1] >= boxes[j][3]:
                continue
            if _tri_overlap(tris[i][1], tris[j][1]):
                overlaps.append((tris[i][0], tris[j][0], island[i] == island[j]))
    # texel density (px per metre at SIZE): sqrt(uv area * SIZE^2 / 3D area)
    uv_total = sum(t[2] for t in tris)
    a3_total = sum(t[3] for t in tris)

    def density(uv_a, a3):
        return math.sqrt(uv_a * SIZE * SIZE / a3) if a3 > 0 else 0.0

    per_island = {}
    for t, isl in zip(tris, island):
        s = per_island.setdefault(isl, [0.0, 0.0])
        s[0] += t[2]
        s[1] += t[3]
    dens = sorted(density(u, a) for u, a in per_island.values() if a > 1e-8)
    per_mat = {}
    for t in tris:
        s = per_mat.setdefault(me.materials[t[4]].name, [0.0, 0.0])
        s[0] += t[2]
        s[1] += t[3]
    bm.free()
    return {
        "uvLayers": [u.name for u in me.uv_layers],
        "triangles": len(tris),
        "loopsOutside0to1": out_of_range,
        "degenerateUvTriangles": degenerate,
        "islands": n_islands,
        "overlappingTrianglePairs": len(overlaps),
        "overlapsBetweenIslands": sum(1 for o in overlaps if not o[2]),
        "overlapsWithinIsland": sum(1 for o in overlaps if o[2]),
        "uvCoverage": EW.r(uv_total, 4),
        "surfaceAreaM2": EW.r(a3_total, 5),
        "texelDensityPxPerM": {
            "atSize": SIZE,
            "overall": EW.r(density(uv_total, a3_total), 1),
            "islandMin": EW.r(dens[0], 1), "islandMedian": EW.r(dens[len(dens) // 2], 1),
            "islandMax": EW.r(dens[-1], 1),
            "perMaterial": {k: EW.r(density(*v), 1) for k, v in per_mat.items()},
        },
        "seamEdges": seams,
        "seamLengthM": EW.r(seam_len, 4),
        "openEdges": open_edges,
        "_triIsland": island,
    }


# ---------------------------------------------------------------- procedural bake materials
class G:
    """Tiny node-graph builder."""

    def __init__(self, mat):
        self.nt = mat.node_tree
        self.nt.nodes.clear()

    def n(self, kind, name=None, **props):
        node = self.nt.nodes.new(kind)
        if name:
            node.name = node.label = name
        for k, v in props.items():
            setattr(node, k, v)
        return node

    def link(self, out, inp):
        self.nt.links.new(out, inp)

    def _set(self, sock, val):
        if isinstance(val, bpy.types.NodeSocket):
            self.link(val, sock)
        else:
            sock.default_value = val

    def math(self, op, a, b=0.0, clamp=False):
        m = self.n("ShaderNodeMath", operation=op, use_clamp=clamp)
        self._set(m.inputs[0], a)
        self._set(m.inputs[1], b)
        return m.outputs[0]

    def vdot(self, a, b):
        m = self.n("ShaderNodeVectorMath", operation="DOT_PRODUCT")
        self._set(m.inputs[0], a)
        self._set(m.inputs[1], b)
        return m.outputs["Value"]

    def maprange(self, x, fl, fh, tl=0.0, th=1.0, smooth=True):
        m = self.n("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP" if smooth else "LINEAR", clamp=True)
        self._set(m.inputs["Value"], x)
        m.inputs["From Min"].default_value = fl
        m.inputs["From Max"].default_value = fh
        m.inputs["To Min"].default_value = tl
        m.inputs["To Max"].default_value = th
        return m.outputs["Result"]

    def mix(self, fac, a, b, blend="MIX"):
        m = self.n("ShaderNodeMix", data_type="RGBA", blend_type=blend, clamp_result=True)
        self._set(m.inputs[0], fac)
        ins = [s for s in m.inputs if s.type == "RGBA"]
        self._set(ins[0], a)
        self._set(ins[1], b)
        return next(s for s in m.outputs if s.type == "RGBA")

    def noise(self, vec, scale, detail=2.0, rough=0.5, distortion=0.0):
        t = self.n("ShaderNodeTexNoise", noise_dimensions="3D")
        self.link(vec, t.inputs["Vector"])
        t.inputs["Scale"].default_value = scale
        t.inputs["Detail"].default_value = detail
        t.inputs["Roughness"].default_value = rough
        t.inputs["Distortion"].default_value = distortion
        return t.outputs["Fac"]


def build_bake_material(mat, recipe, blade_profile):
    g = G(mat)
    out = g.n("ShaderNodeOutputMaterial", "EB output")
    out.target = "ALL"
    bsdf = g.n("ShaderNodeBsdfPrincipled", "EB principled")
    tc = g.n("ShaderNodeTexCoord")
    obj = tc.outputs["Object"]
    sep = g.n("ShaderNodeSeparateXYZ")
    g.link(obj, sep.inputs[0])
    geo = g.n("ShaderNodeNewGeometry")
    bev = g.n("ShaderNodeBevel", "EB bevel", samples=16)
    bev.inputs["Radius"].default_value = BEVEL_RADIUS[mat.name]
    ao = g.n("ShaderNodeAmbientOcclusion", "EB ao", samples=16, only_local=True)
    ao.inputs["Distance"].default_value = recipe["aoDistance"]
    # edge mask: how far the rounded (Bevel) normal leans away from the shading normal
    lean = g.math("SUBTRACT", 1.0, g.vdot(bev.outputs["Normal"], geo.outputs["Normal"]))
    edge = g.maprange(lean, recipe["edgeLo"], recipe["edgeHi"])
    cavity = g.maprange(ao.outputs["AO"], recipe["aoLo"], 1.0, 1.0, 0.0)
    mott = g.noise(obj, recipe["noiseScale"], detail=3.0, rough=0.55)
    broad = g.noise(obj, recipe["noiseScale"] * 0.18, detail=1.0, rough=0.4)
    # base: painted mottling between base and shade colour
    col = g.mix(g.maprange(mott, 0.35, 0.65, 0.0, recipe["mottle"]), srgb(recipe["base"]), srgb(recipe["shade"]))
    col = g.mix(g.maprange(broad, 0.3, 0.7, 0.0, recipe["broad"]), col, srgb(recipe["shade"]))
    bump_h = None
    rough = g.math("ADD", recipe["rough"], g.math("MULTIPLY", g.math("SUBTRACT", mott, 0.5), recipe["roughVar"]))
    if recipe.get("blade"):
        # cross-section ratio |z| / half-width(y): > 0.47 honed cutting facets, < 0.22 fuller
        ys, hws = blade_profile
        span = ys[-1] - ys[0]
        fc = g.n("ShaderNodeFloatCurve")
        g.link(g.maprange(sep.outputs["Y"], ys[0], ys[-1], 0.0, 1.0, smooth=False), fc.inputs["Value"])
        cmap = fc.mapping
        curve = cmap.curves[0]
        hmax = max(hws)
        while len(curve.points) > 2:
            curve.points.remove(curve.points[-1])
        curve.points[0].location = (0.0, hws[0] / hmax)
        curve.points[1].location = (1.0, hws[-1] / hmax)
        for y, hw in zip(ys[1:-1], hws[1:-1]):
            curve.points.new((y - ys[0]) / span, hw / hmax)
        for p in curve.points:
            p.handle_type = "VECTOR"
        cmap.use_clip = True
        cmap.update()
        hw = g.math("MAXIMUM", g.math("MULTIPLY", fc.outputs["Value"], hmax), 0.004)
        ratio = g.math("DIVIDE", g.math("ABSOLUTE", sep.outputs["Z"]), hw)
        honed = g.maprange(ratio, 0.44, 0.50)
        fuller = g.maprange(ratio, 0.24, 0.19)
        col = g.mix(g.math("MULTIPLY", fuller, recipe["fuller"]), col, srgb(recipe["fullerColour"]))
        col = g.mix(g.math("MULTIPLY", honed, recipe["honed"]), col, srgb(recipe["honedColour"]))
        # darker towards the guard, lighter towards the tip (painted value gradient)
        grad = g.maprange(sep.outputs["Y"], ys[0], ys[0] + 0.35, recipe["guardShade"], 0.0)
        col = g.mix(grad, col, srgb(recipe["shade"]))
        rough = g.math("SUBTRACT", rough, g.math("MULTIPLY", honed, 0.12))
    if recipe.get("wrap"):
        # helical leather wrap around the grip axis (Blender Y): phase = 2*pi*y/pitch + angle
        ang = g.math("ARCTAN2", sep.outputs["Z"], sep.outputs["X"])
        phase = g.math("ADD", g.math("MULTIPLY", sep.outputs["Y"], 2 * math.pi / recipe["wrapPitch"]), ang)
        wave = g.math("SINE", phase)
        band = g.maprange(wave, -0.2, 0.9)
        col = g.mix(g.math("MULTIPLY", g.math("SUBTRACT", 1.0, band), recipe["wrapDark"]), col,
                    srgb(recipe["shade"]))
        bump_h = band
        rough = g.math("ADD", rough, g.math("MULTIPLY", band, -0.06))
    if recipe.get("gem"):
        facet = g.maprange(g.math("ABSOLUTE", g.vdot(geo.outputs["True Normal"], (0.0, 1.0, 0.0))), 0.2, 0.9)
        col = g.mix(g.math("MULTIPLY", facet, 0.6), col, srgb(recipe["shade"]))
    # painted edge wear (warm rim feeling) and cavity dirt
    col = g.mix(g.math("MULTIPLY", edge, recipe["edgeWear"]), col, srgb(recipe["edgeColour"]))
    col = g.mix(g.math("MULTIPLY", cavity, recipe["cavity"]), col, srgb(recipe["cavityColour"]))
    rough = g.math("ADD", rough, g.math("MULTIPLY", edge, recipe["edgeRough"]))
    rough = g.math("MAXIMUM", g.math("MINIMUM", rough, 0.95), 0.05)
    if recipe.get("hammer"):
        bump_h = g.noise(obj, recipe["hammer"], detail=1.0, rough=0.3)
    metal = g.n("ShaderNodeValue", "EB metal value")
    metal.outputs[0].default_value = METALNESS[mat.name]
    if bump_h is not None:
        bump = g.n("ShaderNodeBump", "EB bump")
        bump.inputs["Strength"].default_value = recipe["bumpStrength"]
        bump.inputs["Distance"].default_value = recipe["bumpDistance"]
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
    mat["eldoria_bake_recipe"] = json.dumps(recipe, sort_keys=True)
    mat["eldoria_metalness"] = METALNESS[mat.name]


# Material recipes (sRGB hex). Tuning passes may change colours/roughness only, never metalness.
RECIPES = {
    "Neutral | steel": dict(
        base="#B4BDC7", shade="#7E8894", edgeColour="#F4EEE2", cavityColour="#3E4650",
        honedColour="#F2F5F8", fullerColour="#646E7C", honed=0.95, fuller=0.65, guardShade=0.35,
        mottle=0.35, broad=0.25, noiseScale=40.0, edgeLo=0.004, edgeHi=0.05, edgeWear=0.85,
        aoDistance=0.02, aoLo=0.55, cavity=0.7, rough=0.34, roughVar=0.12, edgeRough=-0.10, blade=True),
    "Neutral | leather": dict(
        base="#6A4429", shade="#33200F", edgeColour="#9A6E48", cavityColour="#1E1209",
        mottle=0.4, broad=0.3, noiseScale=60.0, edgeLo=0.01, edgeHi=0.12, edgeWear=0.45,
        aoDistance=0.02, aoLo=0.5, cavity=0.7, rough=0.78, roughVar=0.12, edgeRough=-0.08,
        wrap=True, wrapPitch=0.022, wrapDark=0.75, bumpStrength=0.6, bumpDistance=0.0015),
    "Neutral | gold": dict(
        base="#D8A23C", shade="#8A5A1C", edgeColour="#F8DC8C", cavityColour="#4A2E10",
        mottle=0.35, broad=0.25, noiseScale=45.0, edgeLo=0.012, edgeHi=0.12, edgeWear=0.6,
        aoDistance=0.03, aoLo=0.5, cavity=0.8, rough=0.36, roughVar=0.12, edgeRough=-0.10,
        hammer=120.0, bumpStrength=0.08, bumpDistance=0.0005),
    "Greenvale | steel blue": dict(
        base="#2F62C8", shade="#0F2560", edgeColour="#A8D4FF", cavityColour="#08122E",
        mottle=0.25, broad=0.2, noiseScale=80.0, edgeLo=0.01, edgeHi=0.12, edgeWear=0.8,
        aoDistance=0.01, aoLo=0.5, cavity=0.5, rough=0.14, roughVar=0.04, edgeRough=0.0, gem=True),
}


def blade_profile(me):
    """Half-width of the steel cross-section (max |z|) per distinct y, from the mesh."""
    steel = MATERIAL_ORDER.index("Neutral | steel")
    rows = {}
    for p in me.polygons:
        if p.material_index == steel:
            for i in p.vertices:
                co = me.vertices[i].co
                k = round(co.y, 4)
                rows[k] = max(rows.get(k, 0.0), abs(co.z))
    ys = sorted(rows)
    return ys, [rows[y] for y in ys]


# ---------------------------------------------------------------- bake
def setup_cycles(scene):
    scene.render.engine = "CYCLES"
    cy = scene.cycles
    cy.device = "CPU"
    cy.samples = BAKE_SAMPLES
    cy.use_adaptive_sampling = False
    cy.use_denoising = False
    cy.seed = BAKE_SEED
    cy.use_animated_seed = False
    scene.render.threads_mode = "FIXED"
    scene.render.threads = BAKE_THREADS
    bk = scene.render.bake
    bk.margin = BAKE_MARGIN
    bk.margin_type = "EXTEND"
    bk.use_clear = True
    bk.normal_space = "TANGENT"
    bk.normal_r, bk.normal_g, bk.normal_b = "POS_X", "POS_Y", "POS_Z"  # OpenGL (+Y up)


def route(mat, role):
    nt = mat.node_tree
    out = nt.nodes["EB output"]
    for l in list(out.inputs["Surface"].links):
        nt.links.remove(l)
    src = nt.nodes["EB principled"].outputs["BSDF"] if role in (None, "normal") else \
        nt.nodes[f"EB emit {role}"].outputs["Emission"]
    nt.links.new(src, out.inputs["Surface"])


def bake_all(outdir, asset_id):
    """Bake the four maps of the open v2 file into outdir; return {role: (path, array)}."""
    outdir = Path(outdir)
    outdir.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    setup_cycles(scene)
    obj = bpy.data.objects["Handle"]
    vl = bpy.context.view_layer
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    vl.objects.active = obj
    mats = [m for m in obj.data.materials]
    result = {}
    for role, suffix, cs, channels, _slot in MAPS:
        img = bpy.data.images.new(f"bake {role}", SIZE, SIZE, alpha=False, float_buffer=False)
        img.colorspace_settings.name = cs  # A12: set before baking
        for m in mats:
            node = m.node_tree.nodes.get("EB bake target") or m.node_tree.nodes.new("ShaderNodeTexImage")
            node.name = "EB bake target"
            node.image = img
            m.node_tree.nodes.active = node
            route(m, role)
        if role == "normal":
            res = bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", normal_r="POS_X", normal_g="POS_Y",
                                      normal_b="POS_Z", margin=BAKE_MARGIN, margin_type="EXTEND", use_clear=True,
                                      uv_layer="UVMap")
        else:
            res = bpy.ops.object.bake(type="EMIT", margin=BAKE_MARGIN, margin_type="EXTEND", use_clear=True,
                                      uv_layer="UVMap")
        if "FINISHED" not in res:
            raise SystemExit(f"bake {role} failed: {res}")
        arr = image_array(img)
        path = outdir / f"{asset_id}_{suffix}.png"
        top_down = arr[::-1]
        if channels == 1:
            if not (np.array_equal(arr[..., 0], arr[..., 1]) and np.array_equal(arr[..., 0], arr[..., 2])):
                raise SystemExit(f"{role}: grey map has differing RGB channels")
            write_png(path, np.ascontiguousarray(top_down[..., :1]), 1)
        else:
            write_png(path, np.ascontiguousarray(top_down[..., :3]), 3)
        result[role] = (path, arr)
    for m in mats:
        route(m, None)
    return result


# ---------------------------------------------------------------- assertions on baked maps
def _tangent_frame(p, uv):
    e1, e2 = p[1] - p[0], p[2] - p[0]
    du1, dv1 = uv[1][0] - uv[0][0], uv[1][1] - uv[0][1]
    du2, dv2 = uv[2][0] - uv[0][0], uv[2][1] - uv[0][1]
    det = du1 * dv2 - du2 * dv1
    if abs(det) < 1e-12:
        return None
    t = (e1 * dv2 - e2 * dv1) / det
    b = (e2 * du1 - e1 * du2) / det
    n = e1.cross(e2).normalized()
    t = (t - n * n.dot(t)).normalized()
    b = (b - n * n.dot(b) - t * t.dot(b)).normalized()
    return t, b, n


def _sample(arr, u, v):
    x = min(SIZE - 1, max(0, int(u * SIZE)))
    y = min(SIZE - 1, max(0, int(v * SIZE)))
    return arr[y, x]


def _seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-18)))
    return (a + ab * t - p).length


def check_maps(me, baked):
    nrm = baked["normal"][1]
    met = baked["metalness"][1][..., 0]
    uvl = me.uv_layers[0].data
    mats = [m.name for m in me.materials]
    tris = []
    for p in me.polygons:
        pts = [me.vertices[i].co.copy() for i in p.vertices]
        uv = [tuple(uvl[li].uv) for li in p.loop_indices]
        tris.append((p, pts, uv))
    # crease edges (dihedral > 5 degrees) for the "far from any crease" test
    edge_faces = {}
    for p in me.polygons:
        for k in p.edge_keys:
            edge_faces.setdefault(k, []).append(p.index)
    creases = []
    for k, fs in edge_faces.items():
        if len(fs) == 2 and me.polygons[fs[0]].normal.angle(me.polygons[fs[1]].normal) > math.radians(5):
            creases.append((me.vertices[k[0]].co.copy(), me.vertices[k[1]].co.copy()))
    # 1. flat texels: centroids of steel/gold triangles >= 2.5 bevel radii from every crease
    flat = []
    for p, pts, uv in tris:
        name = mats[p.material_index]
        if name not in ("Neutral | steel", "Neutral | gold"):
            continue
        c = sum(pts, Vector()) / 3
        dmin = min(_seg_dist(c, a, b) for a, b in creases)
        if dmin < 2.5 * BEVEL_RADIUS[name]:
            continue
        cu = sum(q[0] for q in uv) / 3
        cv = sum(q[1] for q in uv) / 3
        px = _sample(nrm, cu, cv)
        flat.append({"material": name, "smooth": bool(p.use_smooth), "area": p.area,
                     "texel": [int(px[0]), int(px[1]), int(px[2])], "creaseDistM": round(dmin, 4)})
    flat.sort(key=lambda d: -d["area"])
    steel_flat = [d for d in flat if d["material"] == "Neutral | steel"][:8]
    gold_flat = [d for d in flat if d["material"] == "Neutral | gold"][:4]
    worst_steel = max((max(abs(a - b) for a, b in zip(d["texel"], (128, 128, 255))) for d in steel_flat), default=None)
    # 2. OpenGL sign test at bevelled convex edges of flat-shaded faces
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
            fr = _tangent_frame(pts, uv)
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
            if gpoly.normal.dot(o) <= 0:  # concave edge
                continue
            q = mid - o * (0.35 * BEVEL_RADIUS[name])
            # barycentric of q in f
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
            # UV edge lengths >= 4 px so the sampled texel belongs to this triangle
            if min(math.dist(uv[i], uv[(i + 1) % 3]) for i in range(3)) * SIZE < 4:
                continue
            qu = w0 * uv[0][0] + w1 * uv[1][0] + w2 * uv[2][0]
            qv = w0 * uv[0][1] + w1 * uv[1][1] + w2 * uv[2][1]
            px = _sample(nrm, qu, qv)
            mx, my = px[0] / 127.5 - 1, px[1] / 127.5 - 1
            ex, ey = gpoly.normal.dot(t), gpoly.normal.dot(b)
            if abs(ex) > 0.2 and abs(mx) > 0.05:
                n_x += 1
                agree_x += int((ex > 0) == (mx > 0))
            if abs(ey) > 0.2 and abs(my) > 0.05:
                n_y += 1
                agree_y += int((ey > 0) == (my > 0))
                flip_y += int((ey > 0) == (my < 0))
    # 3. metalness binary except at material borders
    nonbin = (met != 0) & (met != 255)
    ys, xs = np.nonzero(nonbin)
    unexplained = 0
    for y, x in zip(ys, xs):
        win = met[max(0, y - 2):y + 3, max(0, x - 2):x + 3]
        if not ((win == 0).any() and (win == 255).any()):
            unexplained += 1
    return {
        "flatNormalTexels": {"method": "nearest texel at the centroid of the largest steel/gold triangles that lie "
                                       ">= 2.5 bevel radii from every crease edge (dihedral > 5 deg)",
                             "steel": steel_flat, "gold": gold_flat, "steelWorstDeviation": worst_steel,
                             "pass": worst_steel is not None and worst_steel <= 2},
        "openGlSignTest": {"method": "at convex edges (>= 25 deg) of flat-shaded faces, sample 0.35 bevel radii "
                                     "inside the face; the Bevel node tilts the normal towards the neighbour face, so "
                                     "sign(R-128) must match neighbourNormal.T and sign(G-128) must match "
                                     "neighbourNormal.B with B = dP/dv (+V up = OpenGL); DirectX would flip G",
                           "samplesX": n_x, "agreeX": agree_x, "samplesY": n_y, "agreeYOpenGL": agree_y,
                           "agreeYDirectX": flip_y,
                           "pass": n_y >= 10 and agree_y >= 0.9 * n_y and n_x >= 10 and agree_x >= 0.9 * n_x},
        "metalness": {"texels0": int((met == 0).sum()), "texels255": int((met == 255).sum()),
                      "nonBinaryTexels": int(nonbin.sum()), "nonBinaryNotAtBorder": unexplained,
                      "pass": unexplained == 0},
    }


# ---------------------------------------------------------------- previews (Eevee, in memory only)
def preview_material(paths):
    m = bpy.data.materials.new("PREVIEW | baked maps")
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    uvn = nt.nodes.new("ShaderNodeUVMap")
    uvn.uv_map = "UVMap"

    def tex(role, cs):
        img = bpy.data.images.load(str(paths[role]), check_existing=False)
        img.colorspace_settings.name = cs
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = img
        t.interpolation = "Linear"
        nt.links.new(uvn.outputs["UV"], t.inputs["Vector"])
        return t

    nt.links.new(tex("colour", "sRGB").outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex("roughness", "Non-Color").outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(tex("metalness", "Non-Color").outputs["Color"], bsdf.inputs["Metallic"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.space = "TANGENT"
    nm.uv_map = "UVMap"
    nt.links.new(tex("normal", "Non-Color").outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return m


def _eevee_engine():
    items = {e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items}
    for name in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        if name in items:
            return name
    raise SystemExit(f"no Eevee engine in {items}")


def _sun(scene, name, energy, colour, rot_deg):
    d = bpy.data.lights.new(name, "SUN")
    d.energy = energy
    d.color = colour
    d.angle = math.radians(3)
    o = bpy.data.objects.new(name, d)
    o.rotation_euler = [math.radians(a) for a in rot_deg]
    scene.collection.objects.link(o)
    return o


def _flat_world(name, colour):
    w = bpy.data.worlds.new(name)
    w.color = colour
    if w.node_tree is None:
        w.use_nodes = True
    bg = next((n for n in w.node_tree.nodes if n.type == "BACKGROUND"), None) if w.node_tree else None
    if bg is None:
        raise SystemExit("world has no Background node")
    bg.inputs["Color"].default_value = (*colour, 1.0)
    bg.inputs["Strength"].default_value = 1.0
    return w


def _frame_camera(cam, obj, direction, roll_deg=0.0, margin=1.08):
    d = Vector(direction).normalized()
    q = (-d).to_track_quat("-Z", "Y")
    if roll_deg:
        q = q @ Quaternion((0, 0, 1), math.radians(roll_deg))
    right, up = q @ Vector((1, 0, 0)), q @ Vector((0, 1, 0))
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    rs = [p.dot(right) for p in pts]
    us = [p.dot(up) for p in pts]
    w, h = max(rs) - min(rs), max(us) - min(us)
    centre_r, centre_u = (max(rs) + min(rs)) / 2, (max(us) + min(us)) / 2
    fwd = sum((p.dot(d) for p in pts), 0.0) / len(pts)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = max(w, h) * margin
    cam.data.clip_start = 0.01
    cam.data.clip_end = 20.0
    cam.location = right * centre_r + up * centre_u + d * (fwd + 5.0)
    cam.rotation_euler = q.to_euler()


def render_previews(paths, preview_dir):
    preview_dir = Path(preview_dir)
    preview_dir.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    obj = bpy.data.objects["Handle"]
    pm = preview_material(paths)
    for i in range(len(obj.data.materials)):
        obj.data.materials[i] = pm  # in memory only; the v2 .blend is never re-saved
    r = scene.render
    r.engine = _eevee_engine()
    r.resolution_percentage = 100
    r.image_settings.file_format = "PNG"
    r.image_settings.color_depth = "8"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.eevee.taa_render_samples = 64
    cam = bpy.data.objects.new("PREVIEW | camera", bpy.data.cameras.new("PREVIEW | camera"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    written = []
    # 4 views: warm key, warm rim from behind, cool fill, gradient environment for metal reads
    lights = [_sun(scene, "PREVIEW | key", 3.2, (1.0, 0.93, 0.82), (50, 0, -35)),
              _sun(scene, "PREVIEW | rim", 3.5, (1.0, 0.72, 0.42), (-60, 0, 160)),
              _sun(scene, "PREVIEW | fill", 0.8, (0.70, 0.80, 1.0), (60, 0, 110))]
    # tuning pass 1: uniform mid-grey studio world (the gradient variant rendered almost black)
    # tuning pass 2: world.color is ignored by node worlds; set the Background node instead
    scene.world = _flat_world("PREVIEW | studio", (0.42, 0.42, 0.44))
    r.film_transparent = False
    r.image_settings.color_mode = "RGB"
    r.resolution_x = r.resolution_y = PREVIEW_SIZE
    for name, d in C.VIEWS:
        _frame_camera(cam, obj, d, margin=1.12)
        r.filepath = str(preview_dir / f"{name}.png")
        bpy.ops.render.render(write_still=True)
        written.append(preview_dir / f"{name}.png")
    for o in lights:
        bpy.data.objects.remove(o)
    # ViewportFrame-like icon: uniform ambient + ONE directional light, transparent, fixed camera.
    # Approximates the ViewportFrame defaults Ambient (200,200,200) and LightColor (140,140,140)
    # in linear values (assumption, not measured in Studio).
    scene.world = _flat_world("PREVIEW | icon ambient", (0.58, 0.58, 0.58))
    _sun(scene, "PREVIEW | icon light", 1.0, (0.26, 0.26, 0.26), (45, 0, -60))
    r.film_transparent = True
    r.image_settings.color_mode = "RGBA"
    for s in ICON_SIZES:
        r.resolution_x = r.resolution_y = s
        _frame_camera(cam, obj, (-1.0, -0.35, 0.25), roll_deg=-45.0, margin=1.04)
        r.filepath = str(preview_dir / f"icon-{s}.png")
        bpy.ops.render.render(write_still=True)
        written.append(preview_dir / f"icon-{s}.png")
    r.filepath = "//"
    return written


# ---------------------------------------------------------------- main flow
def build_v2(args, source, out_blend):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False)
    obj = bpy.data.objects.get("Handle")
    if obj is None or obj.type != "MESH":
        raise SystemExit("v1 file has no mesh object 'Handle'")
    me = obj.data
    names = [m.name for m in me.materials]
    if tuple(names) != MATERIAL_ORDER:
        raise SystemExit(f"material slots {names} != expected {MATERIAL_ORDER}")
    v1_tris = EW.tris_of(me)
    v1_polys = len(me.polygons)
    v1_metallic = {m.name: m.node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value
                   for m in me.materials}
    for k, v in V1_METALLIC.items():
        if abs(v1_metallic[k] - v) > 1e-6:
            raise SystemExit(f"v1 metallic of {k} is {v1_metallic[k]}, expected {v}")
    triangulate(me)
    smart_uv(obj)
    uv = uv_report(me)
    tris = EW.tris_of(me)
    profile = blade_profile(me)
    for m in me.materials:
        build_bake_material(m, RECIPES[m.name], profile)
    if tuple(m.name for m in me.materials) != MATERIAL_ORDER:
        raise SystemExit("material order changed")
    root = obj.parent
    root["eldoria_asset_id"] = args.asset_id
    root["eldoria_derived_from"] = Path(args.source_blend).stem
    setup_cycles(bpy.context.scene)
    if any(n.type == "TEX_IMAGE" for m in bpy.data.materials for n in m.node_tree.nodes) or bpy.data.images:
        raise SystemExit("image data present before save")
    out_blend.parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(out_blend)
    hits = C.scan_blend_for_absolute_paths(out_blend)
    if hits:
        out_blend.unlink()
        raise SystemExit(f"absolute paths in the new .blend (deleted): {hits}")
    return {"v1Polygons": v1_polys, "v1Triangles": v1_tris, "triangles": tris, "uv": uv,
            "v1Metallic": v1_metallic, "meshSha256": EW.mesh_hash(me), "bladeProfile": profile,
            "absolutePathHits": hits}


def bake_from_blend(out_blend, outdir, asset_id):
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    baked = bake_all(outdir, asset_id)
    return baked, {role: sha256(p) for role, (p, _a) in baked.items()}


def run(args):
    source = EW.inside_repo(args.source_blend)
    out_blend = EW.inside_repo(args.out_blend)
    spec_out = EW.inside_repo(args.spec_out)
    tex_dir = EW.inside_repo(args.tex_dir or f"assets/export/textures/{args.asset_id}")
    preview_dir = EW.inside_repo(args.preview_dir or f"assets/previews/{args.asset_id}")
    for p in (out_blend, spec_out):
        if p.exists():
            raise SystemExit(f"refusing to overwrite existing {p}")
    if out_blend == source:
        raise SystemExit("out-blend must not be the v1 source")
    library = REPO / EW.DEFAULT_SOURCE
    v1_sha_before, lib_sha_before = sha256(source), sha256(library)

    build = build_v2(args, source, out_blend)
    v2_sha = sha256(out_blend)

    tmp_a = Path(tempfile.mkdtemp(prefix="eldoria-bake-a-"))
    tmp_b = Path(tempfile.mkdtemp(prefix="eldoria-bake-b-"))
    try:
        baked_a, hashes_a = bake_from_blend(out_blend, tmp_a, args.asset_id)
        checks = check_maps(bpy.data.objects["Handle"].data, baked_a)
        _baked_b, hashes_b = bake_from_blend(out_blend, tmp_b, args.asset_id)
        identical = hashes_a == hashes_b
        if not identical:
            raise SystemExit(f"NON-DETERMINISTIC bake: {hashes_a} vs {hashes_b}")
        tex_dir.mkdir(parents=True, exist_ok=True)
        final = {}
        for role, (p, _a) in baked_a.items():
            dest = tex_dir / p.name
            shutil.copyfile(p, dest)
            final[role] = dest
    finally:
        shutil.rmtree(tmp_a, ignore_errors=True)
        shutil.rmtree(tmp_b, ignore_errors=True)
    headers = {role: read_png_header(p) for role, p in final.items()}
    for role, suffix, cs, channels, _slot in MAPS:
        h = headers[role]
        if (h["width"], h["height"], h["bitDepth"], h["alpha"], h["channels"]) != (SIZE, SIZE, 8, False, channels):
            raise SystemExit(f"{role}: unexpected PNG header {h}")
    if sha256(out_blend) != v2_sha:
        raise SystemExit("v2 .blend changed after save")

    previews = render_previews(final, preview_dir)

    v1_sha_after, lib_sha_after = sha256(source), sha256(library)
    if v1_sha_after != v1_sha_before:
        raise SystemExit("v1 .blend CHANGED")
    if lib_sha_after != lib_sha_before:
        raise SystemExit("library CHANGED")
    report = {
        "assetId": args.asset_id, "blenderVersion": bpy.app.version_string, "misePinBlender": EW.MISE_BLENDER_PIN,
        "v1": {"blend": rel(source), "sha256Before": v1_sha_before, "sha256After": v1_sha_after},
        "library": {"blend": rel(library), "sha256Before": lib_sha_before, "sha256After": lib_sha_after},
        "build": build, "v2Blend": rel(out_blend), "v2BlendSha256": v2_sha,
        "textures": {role: {"path": rel(p), "sha256": sha256(p), "png": headers[role]} for role, p in final.items()},
        "determinism": {"bakeA": hashes_a, "bakeB": hashes_b, "identical": identical},
        "checks": checks, "previews": [rel(p) for p in previews],
    }
    report["build"]["uv"].pop("_triIsland", None)
    print("TEXTURE_REPORT " + json.dumps(report, indent=2))
    write_spec(spec_out, args, report)
    print(f"SPEC {rel(spec_out)}")
    failed = [k for k, v in checks.items() if not v["pass"]]
    uvr = build["uv"]
    if uvr["loopsOutside0to1"] or uvr["overlappingTrianglePairs"] or uvr["degenerateUvTriangles"]:
        failed.append("uv")
    if failed:
        raise SystemExit(f"ASSERTIONS FAILED: {failed} (outputs kept for review)")


def write_spec(path, args, rep):
    b = rep["build"]
    tex = []
    for role, suffix, cs, channels, slot in MAPS:
        t = rep["textures"][role]
        tex.append({"role": role, "robloxSlot": f"SurfaceAppearance.{slot}", "path": t["path"],
                    "size": [SIZE, SIZE], "bitDepth": 8, "channels": channels, "alpha": False,
                    "colourSpace": cs, "sha256": t["sha256"], "tracked": False})
    spec = {
        "id": args.asset_id,
        "kind": "WEAPON",
        "name": "Human longsword, textured (texture pilot T1)",
        "category": "weapon",
        "status": "candidate - not uploaded",
        "approval": "candidate - not uploaded",
        "scope": "Slice T1: local Blender bake only. No FBX export, no Studio import, no upload, no src/ edits.",
        "gearSourceId": "GEAR-001",
        "derivedFrom": {"id": Path(rep["v1"]["blend"]).stem, "blend": rep["v1"]["blend"],
                        "sha256": rep["v1"]["sha256Before"], "unchanged": rep["v1"]["sha256Before"] ==
                        rep["v1"]["sha256After"]},
        "sourceLibrarySha256Unchanged": rep["library"]["sha256Before"] == rep["library"]["sha256After"],
        "source": rep["v2Blend"],
        "sourceSha256": rep["v2BlendSha256"],
        "generator": "tools/gen/bake_weapon_textures.py",
        "license": EW.LICENSE,
        "provenance": "procedural, generated by tools/gen/bake_weapon_textures.py; no concept-board pixels used",
        "provenanceNote": "Blender node recipes only, no external images; concept boards were looked at for judging "
                          "the style only, never used as input, never copied",
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {rep['misePinBlender']}",
        "origin": "grip",
        "triangles": b["triangles"],
        "trianglesNote": f"v1 {b['v1Polygons']} polygons / {b['v1Triangles']} triangles; triangulated before unwrap",
        "materialNames": list(MATERIAL_ORDER),
        "materialNote": "slot names and order identical to v1; the v2 .blend holds procedural bake materials "
                        "(no image nodes)",
        "metalness": {"values": METALNESS, "v1Metallic": V1_METALLIC,
                      "deviation": "v1 used Metallic 0.5 for steel/gold/gem; v2 bakes steel 1, gold 1, leather 0, "
                                   "gem 0 so the MetalnessMap is binary (a mid-grey MetalnessMap would be wrong)"},
        "uv": {k: v for k, v in b["uv"].items()},
        "uvMethod": f"bmesh triangulate (BEAUTY), smart_project angle {UV_ANGLE_LIMIT_DEG} deg, island margin "
                    f"{UV_ISLAND_MARGIN}, area weight 0",
        "normalMapConvention": "OpenGL",
        "normalMapCheck": rep["checks"]["openGlSignTest"] | {"flatTexel": rep["checks"]["flatNormalTexels"]},
        "metalnessCheck": rep["checks"]["metalness"],
        "bake": {"engine": "Cycles", "device": "CPU", "samples": BAKE_SAMPLES, "seed": BAKE_SEED,
                 "adaptiveSampling": False, "denoise": False, "threads": BAKE_THREADS, "margin": BAKE_MARGIN,
                 "marginType": "EXTEND", "colourAndMasks": "EMIT passes from procedural nodes",
                 "normal": "NORMAL pass, tangent space, POS_X/POS_Y/POS_Z (Bevel node + bump recipe)",
                 "bevelRadiusM": BEVEL_RADIUS, "pngWriter": "own minimal writer: filter 0, zlib 9, no metadata"},
        "determinism": rep["determinism"],
        "textures": tex,
        "previews": {"paths": rep["previews"], "renderer": "Eevee (local preview only, not Roblox rendering)",
                     "tracked": False},
        "unknowns": [
            "SurfaceAppearance combined with the v1 vertex colours (the v2 mesh has no colour attribute)",
            "whether the importer ignores FBX material colours when SurfaceAppearance is used",
            "pivot / bounding-box centring of a re-exported textured mesh",
            "ViewportFrame look with PBR maps (only albedo + normal reported reliable)",
        ],
        "notDone": ["FBX export", "Studio import", "upload", "src/ edits", "assets prepare (would overwrite the "
                                                                          "previews with untextured renders)"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/bake_weapon_textures.py --")
    ap.add_argument("--source-blend", default="assets/source/eldoria-weapon-longsword-v1.blend")
    ap.add_argument("--asset-id", default="eldoria-weapon-longsword-v2-textured")
    ap.add_argument("--out-blend", default="assets/source/eldoria-weapon-longsword-v2-textured.blend")
    ap.add_argument("--spec-out", default="assets/specs/eldoria-weapon-longsword-v2-textured.json")
    ap.add_argument("--tex-dir")
    ap.add_argument("--preview-dir")
    ap.add_argument("--bake-only", help="open --out-blend and bake into this directory (determinism check)")
    args = ap.parse_args(argv)
    if args.bake_only:
        out_blend = EW.inside_repo(args.out_blend)
        before = sha256(out_blend)
        _b, hashes = bake_from_blend(out_blend, Path(args.bake_only).resolve(), args.asset_id)
        if sha256(out_blend) != before:
            raise SystemExit("v2 .blend changed")
        print("BAKE_ONLY " + json.dumps(hashes, indent=2))
        return
    run(args)


if __name__ == "__main__":
    main()
