"""Orc iron cleaver v3: procedural geometry from scratch, baked PBR maps and two FBX exports
(vertex-colour and textured). No upload, no Studio, no src/ edits.

Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_cleaver_v3.py -- [--force] [--single-bake]

--force deletes earlier cleaver v3 outputs (only these paths) before the run; --single-bake skips
the second bake (tuning only).

Frames. The library cleaver (tools/gen/upgrade_existing.py build_cleaver) has the head on library
+Z, the cutting edge toward +X and the thickness along Y. This generator REBUILDS the weapon from
scratch (the library is a proportion reference only) in the build frame
    library (x, y, z) -> build (y, z, x):  thickness = build X, length = build Y (head +Y),
    cutting edge toward build +Z, haft grip centre at the origin.
Predicted rendered frame (the Studio-measured importer behaviour of the longsword, NOT verified
for this asset): rendered = (x, z, -y) of the build coordinates, i.e. head on part-local -Z,
cutting edge on +Y, flats on +/-X. The export copy (reopened, never saved) is turned pi about
Blender Z, (x, y, z) -> (-x, -y, z); with axis_forward -Z / axis_up Y the FBX is (-x, z, y):
head on raw +Z and cutting edge on raw +Y (both asserted).

Imports weapon_bake_lib.py (the per-material table and generic helpers) and, unedited,
bake_weapon_textures.py, export_weapon.py and export_vertex_colors.py. Concept boards were not
read (rule LS-5); style reference is the existing longsword v3 look.
"""

import argparse
import json
import math
import shutil
import sys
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
import weapon_bake_lib as WL  # noqa: E402
from weapon_bake_lib import interp, loft, axis_ring, lathe_ring_y  # noqa: E402

ASSET_ID = "eldoria-weapon-cleaver-v3"
COLLECTION = "WEAPON | Orc iron cleaver v3"
ROOT_NAME = "ROOT | Orc iron cleaver v3"
OUT_BLEND = f"assets/source/{ASSET_ID}.blend"
SPEC_OUT = f"assets/specs/{ASSET_ID}.json"
TEX_DIR = f"assets/export/textures/{ASSET_ID}"
PREVIEW_DIR = f"assets/previews/{ASSET_ID}"
HANDOFF_DIR = f"assets/export/handoff/{ASSET_ID}"
LIBRARY = EW.DEFAULT_SOURCE
LIBRARY_SHA256 = "8e823576fcd0143abf78ca83f6c467ecc29a9d4248cc663734a11c413d6ed0bc"
MAX_TRIS = 3000  # owner decision: accessories <= 4000 (docs/ASSET-PIPELINE.md:13, CHARACTER-PIPELINE.md:40-44)
MATS = ("Ashlands | iron", "Neutral | steel", "Ashlands | bone", "Ashlands | hide", "Ashlands | fur")
IRON, STEEL, BONE, HIDE, FUR = range(5)
assert [MATS[i] for i in (IRON, STEEL, BONE, HIDE, FUR)] == [
    "Ashlands | iron", "Neutral | steel", "Ashlands | bone", "Ashlands | hide", "Ashlands | fur"]
PROTECTED = [
    "assets/source/eldoria-weapon-longsword-v1.blend", "assets/source/eldoria-weapon-longsword-v2-textured.blend",
    "assets/source/eldoria-weapon-longsword-v3.blend", EW.DEFAULT_SOURCE,
    "assets/specs/eldoria-weapon-longsword-v3.json", "tools/gen/export_weapon.py",
    "tools/gen/bake_weapon_textures.py", "tools/gen/build_longsword_v3.py", "tools/gen/export_vertex_colors.py",
    "tools/gen/render_weapon_icon.py", "tools/gen/common.py",
] + [f"assets/export/textures/eldoria-weapon-longsword-v3/eldoria-weapon-longsword-v3_{s}.png"
     for s in ("color", "normal", "roughness", "metalness")]

# ---------------------------------------------------------------- geometry tables (metres, build frame)
# Blade ring at height y: spine (back, -Z) ws(y), cutting edge (+Z) we(y). Cross-section in (x, z):
# spine flat +-T0, taper to +-TB at the start of the honed bevel, edge at x = 0.
T0, TB, BEVEL_W = 0.024, 0.010, 0.030
TOP = 1.040
SPINE = ((0.200, -0.032), (0.250, -0.044), (0.310, -0.054), (0.400, -0.056),
         (0.420, -0.056), (0.462, -0.092), (0.467, -0.058),   # saw tooth A
         (0.480, -0.058), (0.540, -0.102), (0.545, -0.060),   # tooth B
         (0.558, -0.060), (0.610, -0.084), (0.616, -0.050),   # tooth C (smaller)
         (0.632, -0.052), (0.710, -0.112), (0.716, -0.060),   # tooth D (big)
         (0.730, -0.060), (0.790, -0.094), (0.795, -0.056),   # tooth E
         (0.810, -0.056), (0.850, -0.074), (0.855, -0.048),   # tooth F (small)
         (0.900, -0.044), (0.960, -0.042), (0.990, -0.050), (1.012, -0.092), (1.030, -0.100), (TOP, -0.040))
EDGE = ((0.200, 0.050), (0.250, 0.085), (0.310, 0.140), (0.370, 0.186), (0.450, 0.206),
        (0.455, 0.206), (0.468, 0.192), (0.481, 0.207),       # small nick
        (0.560, 0.209), (0.650, 0.205), (0.705, 0.200),
        (0.745, 0.172), (0.762, 0.150), (0.780, 0.188),       # chipped notch
        (0.810, 0.212), (0.880, 0.218), (0.950, 0.207), (0.995, 0.212), (1.022, 0.208),
        (1.034, 0.170), (TOP, 0.080))
# haft (bone) lathe, 8 sides: (r, y). Butt apex first.
HAFT = ((0.000, -0.212), (0.010, -0.200), (0.022, -0.180), (0.032, -0.160), (0.036, -0.142), (0.032, -0.126),
        (0.022, -0.110), (0.019, -0.090), (0.0195, 0.0), (0.019, 0.090), (0.024, 0.110), (0.030, 0.125),
        (0.032, 0.140), (0.026, 0.160), (0.020, 0.178), (0.019, 0.260))
# hide wrap lathe, 10 sides: end cuffs and five wrapped bands
_BANDS = [(0.0245 if i % 2 == 0 else 0.0275, -0.080 + 0.0127 * i) for i in range(14)]
HIDE_PROFILE = ((0.0235, -0.112), (0.030, -0.108), (0.030, -0.098), (0.0255, -0.093), *_BANDS,
        (0.0255, 0.090), (0.030, 0.095), (0.030, 0.105), (0.0235, 0.110))
COLLAR = ((0.030, 0.150), (0.038, 0.158), (0.040, 0.178), (0.037, 0.215), (0.030, 0.248), (0.026, 0.262))
FUR_RING = ((0.030, 0.100), (0.045, 0.112), (0.050, 0.130), (0.044, 0.150), (0.034, 0.158))
# fur spikes: (angle deg about the haft, length, horizontal share of the direction)
FUR_SPIKES = ((0, 0.115, 0.32), (28, 0.085, 0.42), (63, 0.125, 0.28), (91, 0.095, 0.38), (118, 0.080, 0.46),
              (151, 0.120, 0.30), (181, 0.090, 0.40), (209, 0.130, 0.26), (243, 0.085, 0.44),
              (270, 0.110, 0.34), (302, 0.095, 0.40), (331, 0.122, 0.30))
FUR_BASE_R, FUR_BASE_Y = 0.040, 0.130
SPIKE_BONE = {"base": (0.0, 0.925, -0.030), "dir": (0.0, 0.45, -1.0),
              "profile": ((-0.010, 0.020), (0.0, 0.0215), (0.040, 0.0145), (0.075, 0.007), (0.100, 0.0))}
RIVETS = ((0.015, 0.36, IRON), (0.075, 0.62, BONE), (0.040, 0.86, IRON))  # w, y, material
SURF_WS0, SURF_WB0 = -0.060, 0.148  # fixed plane of the iron flats: x = T0 at w -0.06, TB at w 0.148
DROPPED = [
    "through hole in the blade (the loft cannot; a squared toe and a hooked spine corner instead); rust plates (rust exists only in the baked colour/roughness maps, so the vertex-colour FBX has no rust)",
    "individual fur hairs, stitch geometry and hide wrap strands (wrap and fur streaks are in the maps only)",
    "more than one chipped notch plus one small nick on the cutting edge; no per-tooth rounding",
    "bone and hide lashings as separate meshes (one hide lathe wrap only)",
    "emission / glow: the library cleaver has none",
]
LIBRARY_REFERENCE = {
    "collection": "WEAPON | Orc iron cleaver", "polygons": 578, "objects": 6,
    "bboxM": {"x": [-0.126, 0.215], "y": [-0.057, 0.067], "z": [-0.26, 0.99]},
    "note": "measured read-only with Blender 5.3.1 in this stage (library SHA-256 unchanged); the library head is +Z, "
            "the cutting edge +X, the thickness Y; per-material meshes, one object per material",
}
LIBRARY_BASE_COLOURS_LINEAR = {  # from the stage brief's library dump
    "Neutral | steel": [0.366, 0.413, 0.468], "Ashlands | iron": [0.044, 0.037, 0.034],
    "Ashlands | rust": [0.258, 0.042, 0.018], "Ashlands | bone": [0.694, 0.624, 0.456],
    "Ashlands | hide": [0.156, 0.07, 0.033], "Ashlands | fur": [0.112, 0.061, 0.032]}


def sha256(path):
    return WL.sha256(path)


def rel(p):
    return WL.rel(p)


def protected_hashes():
    return {p: sha256(REPO / p) for p in PROTECTED}


def surface_x(w):
    """Half thickness of the iron flat at w: ONE fixed plane for every ring (flats stay planar along the
    blade, so spine saw teeth do not tilt the flats into vertical bands). Also places patches and rivets."""
    return T0 - (T0 - TB) * (w - SURF_WS0) / (SURF_WB0 - SURF_WS0)


def blade_ring(y):
    ws, we = interp(SPINE, y), interp(EDGE, y)
    wb = max(we - BEVEL_W, ws + 0.02)
    pts = ((surface_x(ws), ws), (surface_x(wb), wb), (0.0, we), (-surface_x(wb), wb), (-surface_x(ws), ws))
    return [Vector((x, y, w)) for x, w in pts]


def rivet_rings(cw, cy, side):
    xs = surface_x(cw)
    out = []
    for dx, r in ((-0.002, 0.015), (0.004, 0.0165), (0.0085, 0.0115), (0.010, 0.006)):
        out.append([Vector((side * (xs + dx), cy + r * math.sin(math.radians(30 + 60 * k)),
                            cw + r * math.cos(math.radians(30 + 60 * k)))) for k in range(6)])
    return out


def build_mesh(name):
    bm = bmesh.new()
    ys = sorted({y for y, _ in SPINE} | {y for y, _ in EDGE})
    loft(bm, [blade_ring(y) for y in ys], [IRON, STEEL, STEEL, IRON, IRON])
    for cw, cy, mat in RIVETS:
        for side in (1, -1):
            loft(bm, rivet_rings(cw, cy, side), mat)
    loft(bm, [lathe_ring_y(r, y, 8, 0.0) if r > 0 else [Vector((0.0, y, 0.0))] for r, y in HAFT], BONE, smooth=True)
    loft(bm, [lathe_ring_y(r, y, 10, 18.0) for r, y in HIDE_PROFILE], HIDE, smooth=True)
    loft(bm, [lathe_ring_y(r, y, 8, 22.5) for r, y in COLLAR], IRON)
    loft(bm, [lathe_ring_y(r, y, 8, 10.0) for r, y in FUR_RING], FUR, smooth=True)
    for ang, length, h in FUR_SPIKES:
        a = math.radians(ang)
        base = Vector((FUR_BASE_R * math.cos(a), FUR_BASE_Y, FUR_BASE_R * math.sin(a)))
        d = Vector((h * math.cos(a), -math.sqrt(max(0.0, 1.0 - h * h)), h * math.sin(a)))
        prof = ((-0.012, 0.017), (0.0, 0.016), (0.45 * length, 0.010), (length, 0.0))
        loft(bm, [axis_ring(base, d, s, r, 5, 0.0) for s, r in prof], FUR)
    sp = SPIKE_BONE
    loft(bm, [axis_ring(sp["base"], sp["dir"], s, r, 5, 0.0) for s, r in sp["profile"]], BONE)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in MATS:
        me.materials.append(bpy.data.materials.get(m) or bpy.data.materials.new(m))
    BW.triangulate(me)
    return me


# ---------------------------------------------------------------- measurements
def measure(me):
    allp = [v.co for v in me.vertices]
    idx = {}
    for p in me.polygons:
        idx.setdefault(me.materials[p.material_index].name, set()).update(p.vertices)
    tri_by_mat = {}
    for p in me.polygons:
        n = me.materials[p.material_index].name
        tri_by_mat[n] = tri_by_mat.get(n, 0) + len(p.vertices) - 2
    bmin = [min(p[i] for p in allp) for i in range(3)]
    bmax = [max(p[i] for p in allp) for i in range(3)]
    return {
        "bboxMin": EW.vec(bmin), "bboxMax": EW.vec(bmax),
        "lengthM": EW.r(bmax[1] - bmin[1]), "widthAlongEdgeAxisM": EW.r(bmax[2] - bmin[2]),
        "thicknessM": EW.r(bmax[0] - bmin[0]),
        "trianglesPerMaterial": tri_by_mat,
    }


def named_points():
    top_pts = [Vector((0.0, TOP, (interp(EDGE, TOP) + interp(SPINE, TOP)) / 2))]
    return {
        "grip": Vector(),
        "headTop": top_pts[0],
        "edgeMid": Vector((0.0, 0.56, interp(EDGE, 0.56))),
        "bigToothTip": Vector((0.0, 0.710, interp(SPINE, 0.710))),
        "buttTip": Vector((0.0, HAFT[0][1], 0.0)),
    }


# ---------------------------------------------------------------- build + save
def build_blend(out_blend):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    WL.validate_table(MATS)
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
    for k, v in (("asset_id", ASSET_ID), ("catalog_id", "GEAR-004"), ("eldoria_origin", "grip"),
                 ("eldoria_max_tris", MAX_TRIS), ("eldoria_min_tris", 0), ("eldoria_solid", False),
                 ("eldoria_asset_id", ASSET_ID), ("eldoria_gear_source", "GEAR-004"),
                 ("unit_scale", "1 Blender unit = 1 meter")):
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
    if tuple(m.name for m in me.materials) != MATS:
        raise SystemExit("material order changed")
    BW.setup_cycles(scene)
    try:
        qa = C.check_asset(coll, origin="grip", max_tris=MAX_TRIS, min_tris=0, solid=False)
        qa = {"ok": qa.get("ok"), "issues": qa.get("issues")}
    except Exception as exc:  # report only; the explicit checks are authoritative
        qa = {"ok": None, "issues": [f"check_asset raised {exc!r}"]}
    if any(n.type == "TEX_IMAGE" for m in bpy.data.materials for n in m.node_tree.nodes) or bpy.data.images:
        raise SystemExit("image data present before save")
    out_blend.parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(out_blend)
    hits = C.scan_blend_for_absolute_paths(out_blend)
    if hits:
        out_blend.unlink()
        raise SystemExit(f"absolute paths in the new .blend (deleted): {hits}")
    return {"triangles": tris, "meshSha256": hash_a, "meshSha256Twin": hash_b, "geometryDeterministic": True,
            "uv": uv, "qa": qa, "measure": measure(me), "smoothPolygons": sum(p.use_smooth for p in me.polygons),
            "polygons": len(me.polygons)}


# ---------------------------------------------------------------- FBX
def export_fbx(out_blend, handoff):
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    obj = bpy.data.objects["Handle"]
    me = obj.data
    allp = [v.co.copy() for v in me.vertices]
    bmin = [min(p[i] for p in allp) for i in range(3)]  # exact (unrounded) build-frame bbox
    bmax = [max(p[i] for p in allp) for i in range(3)]
    pts = named_points()
    fr = WL.frames(pts, bmin, bmax)
    me.transform(Matrix.Rotation(math.pi, 4, "Z"))  # (x, y, z) -> (-x, -y, z), det +1
    me.update()
    base_cols = {}
    for mat in me.materials:
        lin = (*C.rgb(WL.MATERIALS[mat.name]["recipe"]["base"]), 1.0)
        mat.node_tree.nodes["EB principled"].inputs["Base Color"].default_value = lin
        base_cols[mat.name] = EW.vec(lin)
    expect = {"headRawZ": bmax[1] * 100.0, "edgeRawY": bmax[2] * 100.0,
              "bboxMin": fr["exported"]["_lo"], "bboxMax": fr["exported"]["_hi"]}
    handoff.mkdir(parents=True, exist_ok=True)
    fbx_vc = handoff / f"{ASSET_ID}.fbx"
    fbx_tex = handoff / f"{ASSET_ID}-textured.fbx"
    VC.export([obj], fbx_vc, bake_space_transform=True)
    if obj.name != "Handle":
        raise SystemExit("VC.export changed the Handle name")
    vc = WL.fbx_asserts(WL.fbx_walk(fbx_vc), expect, "vertexColour", len(MATS))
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
    tex = WL.fbx_asserts(WL.fbx_walk(fbx_tex), expect, "textured", len(MATS))
    for f in fr.values():
        f.pop("_lo")
        f.pop("_hi")
    return {"vertexColour": {"path": rel(fbx_vc), "sha256": sha256(fbx_vc), "check": vc},
            "textured": {"path": rel(fbx_tex), "sha256": sha256(fbx_tex), "check": tex},
            "baseColoursLinear": base_cols, "frames": fr,
            "buildPoints": {k: EW.vec(v) for k, v in pts.items()}}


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
    if before[LIBRARY] != LIBRARY_SHA256:
        raise SystemExit("library SHA-256 differs from the pinned value")
    build = build_blend(out_blend)
    blend_sha = sha256(out_blend)
    final, headers, checks, determinism = WL.bake_pipeline(out_blend, tex_dir, ASSET_ID, MATS, args.single_bake)
    previews = BW.render_previews(final, preview_dir)  # replaces slots in memory; reopened below
    previews += WL.render_extra_views(preview_dir, (("flat-minus-x", (-1.0, 0.0, 0.0)),
                                                    ("three-quarter-minus-x", (-1.0, -1.0, 0.8))))
    fbx = export_fbx(out_blend, handoff)
    if sha256(out_blend) != blend_sha:
        raise SystemExit("cleaver .blend changed after save")
    after = protected_hashes()
    changed = [p for p in PROTECTED if before[p] != after[p]]
    report = {
        "assetId": ASSET_ID, "blenderVersion": bpy.app.version_string, "build": build,
        "blend": rel(out_blend), "blendSha256": blend_sha,
        "textures": {role: {"path": rel(p), "sha256": sha256(p), "png": headers[role]} for role, p in final.items()},
        "determinism": determinism, "checks": checks, "previews": [rel(p) for p in previews], "fbx": fbx,
        "protected": {"unchanged": not changed, "changed": changed, "sha256": after},
    }
    print("CLEAVER_REPORT " + json.dumps(report, indent=2))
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
    print("CLEAVER_OK")


def write_spec(path, rep):
    b = rep["build"]
    fr = rep["fbx"]["frames"]
    tex = []
    for role, _suffix, cs, channels, slot in BW.MAPS:
        t = rep["textures"][role]
        tex.append({"role": role, "robloxSlot": f"SurfaceAppearance.{slot}", "path": t["path"],
                    "size": [BW.SIZE, BW.SIZE], "bitDepth": 8, "channels": channels, "alpha": False,
                    "colourSpace": cs, "sha256": t["sha256"], "tracked": False})
    pr = fr["predictedRendered"]
    spec = {
        "id": ASSET_ID,
        "kind": "WEAPON",
        "name": "Orc iron cleaver v3",
        "category": "weapon",
        "status": "candidate - not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural rebuild + local bake + local FBX exports; no Studio import, no upload, no src/ edits",
        "gearSourceId": "GEAR-004",
        "source": rep["blend"],
        "sourceSha256": rep["blendSha256"],
        "generator": "tools/gen/build_cleaver_v3.py",
        "sharedModule": "tools/gen/weapon_bake_lib.py (per-material table, generic material builder, "
                        "check_maps, fbx_asserts, frames)",
        "license": EW.LICENSE,
        "provenance": "procedural, own design; no concept-board pixels (concept boards not read at all, rule LS-5)",
        "provenanceNote": "geometry tables and Blender node recipes only, no external images. The library cleaver "
                          "(upgrade_existing.py build_cleaver) was used as a proportion/orientation reference only; "
                          "all meshes are rebuilt from scratch, nothing is cut from the library",
        "libraryReference": LIBRARY_REFERENCE | {"baseColoursLinear": LIBRARY_BASE_COLOURS_LINEAR,
                                                 "sha256": LIBRARY_SHA256},
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {EW.MISE_BLENDER_PIN}",
        "origin": "grip (build convention: haft grip centre at the Blender origin)",
        "triangles": b["triangles"],
        "maxTriangles": MAX_TRIS,
        "triangleCapNote": "3000: owner decision for accessories (<= 4000, docs/ASSET-PIPELINE.md:13 and "
                           "docs/CHARACTER-PIPELINE.md:40-44; 'PC first, max detail'); the earlier 1500/2000 "
                           "weapon caps are retired. The owner should confirm the weapon budget.",
        "meshSha256": b["meshSha256"],
        "geometryDeterministic": b["geometryDeterministic"],
        "materialNames": list(MATS),
        "metalness": WL.metalness_table(MATS),
        "metalnessNote": "iron and steel 1, bone/hide/fur 0 (binary map; no rust material). Procedural rust inside the iron is "
                         "colour + roughness only, so rusty iron stays metalness 1 (a rust-coloured metal; real rust "
                         "is dielectric): known simplification",
        "albedoDeviation": "library iron base colour (0.044, 0.037, 0.034) linear would render black at metalness 1; "
                           "the baked iron base is #454342 (was #5F5A56; lowered with the painted key/gradient light "
                           "because the baked iron came out pale). UNVERIFIED: an albedo <= ~75 at metalness 1 may "
                           "render very dark in Roblox; nothing is verified in Studio",
        "measure": b["measure"],
        "libraryComparison": {
            "lengthM": {"library": 1.25, "v3": b["measure"]["lengthM"]},
            "edgeAxisSpanM": {"library": 0.341, "v3": b["measure"]["widthAlongEdgeAxisM"]},
            "note": "library x span includes a bone spine tooth at -0.126; v3 span is spine tooth to cutting edge"},
        "droppedOrNotModelled": DROPPED,
        "uv": b["uv"],
        "normalMapConvention": "OpenGL",
        "normalMapCheck": rep["checks"]["openGlSignTest"] | {"flatTexel": rep["checks"]["flatNormalTexels"]},
        "metalnessCheck": rep["checks"]["metalness"],
        "bake": {"engine": "Cycles", "device": "CPU", "samples": BW.BAKE_SAMPLES, "seed": BW.BAKE_SEED,
                 "adaptiveSampling": False, "denoise": False, "threads": BW.BAKE_THREADS, "margin": BW.BAKE_MARGIN,
                 "recipe": "weapon_bake_lib.MATERIALS + build_material; bake, UV, previews imported unedited from "
                           "tools/gen/bake_weapon_textures.py",
                 "bevelRadiusM": WL.bevel_table(MATS),
                 "surface": ["iron: hammered bump, pits, scratches (colour/roughness), noise-masked rust patches and "
                             "cavity rust (colour + roughness only, metalness stays 1), edge wear",
                             "steel cutting bevel: scratches in colour and roughness only, flat normal",
                             "bone: anisotropic grain streaks + grain bump; hide: helical wrap bump; "
                             "fur: strand streaks and lighter tips",
                             "no emissive / glow: none in the library cleaver"]},
        "determinism": rep["determinism"],
        "textures": tex,
        "orientation": {
            "status": "PREDICTED, provisional: only sword/axe holds exist in game (shared Rx(-70) grip); "
                      "nothing is Studio-verified for this asset",
            "libraryFrame": "library head +Z, cutting edge +X, thickness Y (upgrade_existing.py:799-831; "
                            "re-measured read-only: iron z up to 0.99, edge x up to 0.215, thickness +-0.027)",
            "buildFrame": "library (x, y, z) -> build (y, z, x): thickness build X, length build Y (head +Y), "
                          "cutting edge toward build +Z, grip centre at the origin; haft butt on -Y",
            "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z'), (x, y, z) -> (-x, -y, z)",
            "exportedAxes": "build (x, y, z) -> exported FBX (-x, z, y): head on raw +Z, cutting edge on raw +Y, "
                            "flats on raw +/-X (head and edge asserted from the read-back FBX)",
            "predictedRenderedAxes": "build (x, y, z) -> rendered part-local (x, z, -y): head toward -Z, cutting "
                                     "edge toward +Y, flats +/-X, haft butt toward +Z (same Studio-measured importer "
                                     "behaviour as the longsword v1/v3: X and Z mirrored, cm read as studs, 28x)",
            "headAxisExported": "+Z", "headAxisPredictedRendered": "-Z",
            "edgeAxisExported": "+Y", "edgeAxisPredictedRendered": "+Y",
            "unverified": "which flank of the head carries the edge in the game depends on the hold; "
                          "the edge side (+Y) is predicted only",
            "gripOffsetPredictedRenderedStuds": pr["relativeToBboxCentre"]["grip"]["studs"],
            "gripOffsetNote": "PREDICTED, not Studio-measured: grip point (haft grip centre) relative to the bbox "
                              "centre in the rendered frame, same procedure as the longsword spec",
        },
        "exportedCoordinates": fr["exported"],
        "predictedRenderedCoordinates": fr["predictedRendered"] | {
            "note": "the importer centres the MeshPart on its bbox; Grip offsets use relativeToBboxCentre. "
                    "Prediction only."},
        "exports": {"vertexColourFbx": rep["fbx"]["vertexColour"], "texturedFbx": rep["fbx"]["textured"],
                    "baseColoursLinear": rep["fbx"]["baseColoursLinear"], "buildPoints": rep["fbx"]["buildPoints"],
                    "tracked": False,
                    "texturedNote": "one material slot (name of the first slot kept), no colour layer, UVMap only"},
        "previews": {"paths": rep["previews"], "renderer": "Eevee (local preview only, not Roblox rendering)",
                     "extraViews": "flat-minus-x and three-quarter-minus-x added: front/rear are end-on and no stock "
                                   "view shows the -X flat",
                     "tracked": False},
        "notVerified": ["Studio import / rendering of either FBX (orientation, scale, pivot, grip)",
                        "SurfaceAppearance look of the maps in Roblox", "ViewportFrame icon look",
                        "which flank carries the cutting edge in the game hold"],
        "notDone": ["upload", "Studio", "SurfaceAppearance setup", "src/ or Grip data", "item template",
                    "mise run assets prepare (skipped: would overwrite the textured previews)"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_cleaver_v3.py --")
    ap.add_argument("--force", action="store_true", help="delete earlier cleaver v3 outputs first")
    ap.add_argument("--single-bake", action="store_true", help="tuning only: skip the second bake")
    run(ap.parse_args(argv))


if __name__ == "__main__":
    main()
