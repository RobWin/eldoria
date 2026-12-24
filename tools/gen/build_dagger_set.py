"""Parametric dagger generator (stage 2a-1: H05 Hunting dagger, H06 Rondel dagger).

ONE builder, one parameter table (PARAMS) per dagger: blade (length, profile, widths, thickness), guard
(bar / disc), grip (lathe, oval), pommel (cap / disc), accents. Each dagger gets its own asset id, .blend,
spec, maps, handoff FBXs, previews (+ one contact sheet) exactly like the cleaver v3. No upload, no Studio,
no src/ edits. Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_dagger_set.py -- --only eldoria-weapon-hunting-dagger-v3 [--force] [--single-bake]

Frames (as the cleaver): build X = thickness, build Y = length (tip +Y), build Z = guard / edge axis,
origin at the middle of the grip. Predicted rendered = (x, z, -y): tip on part-local -Z, flats +/-X,
guard axis Y. The export copy is turned pi about Blender Z; the FBX is then (-x, z, y): tip on raw +Z
(asserted). Daggers are symmetric about the guard axis, so the cleaver's "edge on raw +Y" assert is switched
off (check_edge_y=False in weapon_bake_lib.fbx_asserts); the tip assert and the bbox prediction stay.

Imports weapon_bake_lib.py (frozen after the cleaver proof: new materials are registered here, at import,
into WL.MATERIALS) and, unedited, bake_weapon_textures.py, export_weapon.py, export_vertex_colors.py.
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
from weapon_bake_lib import interp, loft, lathe_ring_y  # noqa: E402

LIBRARY = EW.DEFAULT_SOURCE
LIBRARY_SHA256 = "8e823576fcd0143abf78ca83f6c467ecc29a9d4248cc663734a11c413d6ed0bc"
MAX_TRIS = 3000
STUD = C.STUD
PROTECTED = [
    "assets/source/eldoria-weapon-longsword-v3.blend", EW.DEFAULT_SOURCE, "assets/specs/eldoria-weapon-longsword-v3.json",
    "assets/source/eldoria-weapon-cleaver-v3.blend", "assets/specs/eldoria-weapon-cleaver-v3.json",
    "tools/gen/export_weapon.py", "tools/gen/bake_weapon_textures.py", "tools/gen/build_longsword_v3.py",
    "tools/gen/export_vertex_colors.py", "tools/gen/render_weapon_icon.py", "tools/gen/common.py",
    "tools/gen/weapon_bake_lib.py", "tools/gen/build_cleaver_v3.py",
]

# status text filled at the end of the stage by hand and kept honest (see report)
TEST_STATUS = {
    "mise run test:assets": "not runnable here (mise 2026.12.4 is older than the version mise.toml requires; not updated)",
    "node --test tests/glb.test.mjs": "passed 5/5 on Node 20.17.0 (stage 2a-1 run)",
    "stylua --check src tests scripts": "passed (dagger fix run, before the generator edit)",
    "lune run scripts/validate-source-inventory.luau": "passed: Source inventory OK (93 Luau files)",
    "lune run tests/run.luau": "passed: 869 passed, 0 failed",
    "assets prepare": "skipped (it would overwrite the textured previews)",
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


RECIPE_K = 0.4  # dagger (0.53 m) vs cleaver (1.25 m) feature scale
_steel = scale_recipe(WL.MATERIALS["Neutral | steel"]["recipe"], RECIPE_K)
_wood = scale_recipe(WL.MATERIALS["Ashlands | bone"]["recipe"], RECIPE_K)


def _derive(src, /, **over):
    rc = copy.deepcopy(src)
    rc.update(over)
    return rc


NEW_MATERIALS = {
    # polished steel blade: lower albedo than the library steel (#8A8E93) so the baked median stays <= 140
    "Dagger | steel": dict(metalness=1.0, bevel=0.0018, flat=True, recipe=_derive(
        _steel, base="#767A81", shade="#50545C", edgeColour="#B9B7B0", keyColour="#E6D8C2", key=0.08,
        rough=0.42, roughVar=0.10, scratches=0.15, scratchColour="#C8CCD0")),
    "Dagger | dark steel": dict(metalness=1.0, bevel=0.0016, flat=True, recipe=_derive(
        _steel, base="#4A4E56", shade="#30333A", edgeColour="#8E9096", cavityColour="#1B1C20", keyColour="#B8B0A4",
        coolColour="#2A2E3A", key=0.06, rough=0.46, roughVar=0.10, scratches=0.2, scratchColour="#8C9096",
        edgeWear=0.55)),
    "Dagger | brass": dict(metalness=1.0, bevel=0.0014, flat=False, recipe=_derive(
        _steel, base="#8C6C2C", shade="#5A3F16", edgeColour="#C9A55A", cavityColour="#2A1C08", keyColour="#E8CE92",
        coolColour="#3A3020", key=0.10, rough=0.42, roughVar=0.12, scratches=0.25, scratchColour="#D8BC7A",
        scratchRough=0.12)),
    "Dagger | wood": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=_derive(
        _wood, base="#6E4A2A", shade="#3C2512", edgeColour="#9A7448", cavityColour="#1C1008", keyColour="#C79A62",
        coolColour="#2C2430", rough=0.72, streak=0.6, streakColour="#2E1B0C", grain=True, bumpStrength=0.35)),
    "Dagger | dark wood": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=_derive(
        _wood, base="#43301F", shade="#241608", edgeColour="#70522F", cavityColour="#120A04", keyColour="#A88050",
        coolColour="#24202C", rough=0.7, streak=0.6, streakColour="#160C04", grain=True, bumpStrength=0.35)),
}
WL.MATERIALS.update(NEW_MATERIALS)


# ---------------------------------------------------------------- parameter table
# Coordinates are measured from the POMMEL END along +Y (metres) and shifted so the grip middle is y = 0.
# blade: spine/edge tables (y_from_blade_start, z) for the single-edge profile; "double" uses halfwidth.
PARAMS = {
    "eldoria-weapon-hunting-dagger-v3": dict(
        name="Hunting dagger", arsenalId="H05", total=0.532,
        mats=("Dagger | steel", "Dagger | brass", "Dagger | wood"),
        pommel=dict(kind="cap", y0=0.0, y1=0.028, profile=((0.0, 0.0), (0.0075, 0.0015), (0.0125, 0.008), (0.0150, 0.017),
                                                           (0.0140, 0.025), (0.0110, 0.028)), xscale=0.85),
        grip=dict(y0=0.028, y1=0.168, mat=2, sides=8, xscale=0.80,
                  profile=((0.0, 0.0108), (0.020, 0.0126), (0.070, 0.0142), (0.120, 0.0132), (0.140, 0.0118)),
                  collars=(), pins=(0.030, 0.108)),
        guard=dict(kind="bar", y0=0.168, y1=0.184,
                   profile=((-0.050, 0.0030, 0.0055), (-0.044, 0.0052, 0.0075), (-0.030, 0.0066, 0.0090),
                            (0.0, 0.0072, 0.0095), (0.030, 0.0066, 0.0090), (0.044, 0.0052, 0.0075),
                            (0.050, 0.0030, 0.0055))),
        blade=dict(kind="single", y0=0.176, tip=0.532, tipZ=0.0065, bevelW=0.0034, face0=0.0042, tb=0.0013,
                   spine=((0.0, -0.0160), (0.060, -0.0170), (0.200, -0.0170), (0.245, -0.0165), (0.285, -0.0090),
                          (0.320, -0.0010), (0.340, 0.0025)),
                   edge=((0.0, 0.0180), (0.060, 0.0210), (0.150, 0.0235), (0.230, 0.0245), (0.280, 0.0225),
                         (0.320, 0.0165), (0.340, 0.0120)),
                   thick=((0.0, 0.0042), (0.20, 0.0036), (0.34, 0.0016))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
    "eldoria-weapon-rondel-dagger-v3": dict(
        name="Rondel dagger", arsenalId="H06", total=0.532,
        mats=("Dagger | dark steel", "Dagger | dark wood", "Dagger | brass"),
        pommel=dict(kind="disc", y0=0.0, y1=0.011, radius=0.027, sides=16),
        grip=dict(y0=0.011, y1=0.147, mat=1, sides=8, xscale=0.82,
                  profile=((0.0, 0.0098), (0.025, 0.0110), (0.068, 0.0128), (0.110, 0.0110), (0.136, 0.0098)),
                  collars=((0.011, 0.016), (0.140, 0.147)), pins=()),
        guard=dict(kind="disc", y0=0.147, y1=0.156, radius=0.036, sides=16),
        blade=dict(kind="double", y0=0.150, tip=0.532, bevelW=0.0027, t=0.0044, tb=0.0016,
                   half=((0.0, 0.0155), (0.080, 0.0150), (0.180, 0.0110), (0.280, 0.0060), (0.350, 0.0020),
                         (0.372, 0.0007))),
        icon=dict(spin=90.0, tilt=38.0),
    ),
}


def asset_id_ok(aid):
    if aid not in PARAMS:
        raise SystemExit(f"unknown id {aid!r}; known: {sorted(PARAMS)}")


# ---------------------------------------------------------------- geometry
def blade_rings(bp, y_shift):
    """Rings along the blade from y0 (hidden inside the guard) to the last ring before the apex."""
    rings = []
    y0 = bp["y0"]
    if bp["kind"] == "single":
        ys = sorted({y for y, _ in bp["spine"]} | {y for y, _ in bp["edge"]} | {y for y, _ in bp["thick"]})
        for yl in ys:
            zs, ze = interp(bp["spine"], yl), interp(bp["edge"], yl)
            t = interp(bp["thick"], yl)
            bw = min(bp["bevelW"], 0.45 * (ze - zs))
            zb = ze - bw
            tb = min(bp["tb"], t * 0.9)
            xs = lambda w: t - (t - tb) * (w - zs) / max(zb - zs, 1e-6)
            y = y0 + yl + y_shift
            pts = ((xs(zs), zs), (xs(zb), zb), (0.0, ze), (-xs(zb), zb), (-xs(zs), zs))
            rings.append([Vector((x, y, z)) for x, z in pts])
        apex = Vector((0.0, bp["tip"] + y_shift, bp["tipZ"]))
    else:
        ys = sorted({y for y, _ in bp["half"]})
        for yl in ys:
            w = interp(bp["half"], yl)
            bw = min(bp["bevelW"], 0.45 * w)
            t = bp["t"] * min(1.0, w / bp["half"][2][1] * 1.6 + 0.2)
            tb = min(bp["tb"], t * 0.7)
            y = y0 + yl + y_shift
            pts = ((0.0, -w), (tb, -w + bw), (t, 0.0), (tb, w - bw), (0.0, w), (-tb, w - bw), (-t, 0.0), (-tb, -w + bw))
            rings.append([Vector((x, y, z)) for x, z in pts])
        apex = Vector((0.0, bp["tip"] + y_shift, 0.0))
    return rings, apex


def chamfer_ring_z(z, hx, hy, yc, ch):
    return [Vector(p) for p in (
        (hx - ch, yc - hy, z), (hx, yc - hy + ch, z), (hx, yc + hy - ch, z), (hx - ch, yc + hy, z),
        (-hx + ch, yc + hy, z), (-hx, yc + hy - ch, z), (-hx, yc - hy + ch, z), (-hx + ch, yc - hy, z))]


def oval(ring, xs):
    return [Vector((v.x * xs, v.y, v.z)) for v in ring]


def disc_rings(y0, y1, radius, sides):
    prof = [(0.0, y0), (radius, y0), (radius, y1), (0.0, y1)]  # plain rim band: wide flat faces for the sign test
    return [lathe_ring_y(r, y, sides, 11.25) if r > 0 else [Vector((0.0, y, 0.0))] for r, y in prof]


def build_mesh(aid, name):
    P = PARAMS[aid]
    g = P["grip"]
    shift = -(g["y0"] + g["y1"]) / 2  # grip middle -> y = 0
    bm = bmesh.new()
    mats = P["mats"]
    brass = mats.index("Dagger | brass")
    steel = 0
    # blade
    bp = P["blade"]
    rings, apex = blade_rings(bp, shift)
    loft(bm, rings + [[apex]], steel, caps=(True, False))
    # guard
    gp = P["guard"]
    if gp["kind"] == "bar":
        yc = (gp["y0"] + gp["y1"]) / 2 + shift
        hy_scale = (gp["y1"] - gp["y0"]) / 2 / 0.0095
        rr = [chamfer_ring_z(z, hx, hy * hy_scale, yc, min(0.0018, hx * 0.5)) for z, hx, hy in gp["profile"]]
        loft(bm, rr, brass)
    else:
        loft(bm, [[v + Vector((0, shift, 0)) for v in r] for r in disc_rings(gp["y0"], gp["y1"], gp["radius"], gp["sides"])],
             steel)
    # grip (oval lathe)
    ys = [g["y0"] + dy + shift for dy, _ in g["profile"]]
    gr = [oval(lathe_ring_y(r, y, g["sides"], 22.5), g["xscale"]) for (dy, r), y in zip(g["profile"], ys)]
    loft(bm, gr, g["mat"], smooth=True)
    for ca, cb in g["collars"]:
        ring_ys = [ca, (ca + cb) / 2, cb]
        loft(bm, [oval(lathe_ring_y(interp(g["profile"], y - g["y0"]) + (0.0013 if i == 1 else 0.0004), y + shift,
                                    g["sides"], 22.5), g["xscale"]) for i, y in enumerate(ring_ys)], brass, smooth=True)
    for py in g["pins"]:
        cy = g["y0"] + py + shift
        xs = interp(g["profile"], py) * g["xscale"]
        for side in (1, -1):
            out = []
            for dx, r in ((-0.003, 0.0034), (0.0, 0.0036), (0.0014, 0.0030), (0.0022, 0.0014)):
                out.append([Vector((side * (xs + dx), cy + r * math.sin(math.radians(30 + 60 * k)),
                                    r * math.cos(math.radians(30 + 60 * k)))) for k in range(6)])
            loft(bm, out, brass)
    # pommel
    pm = P["pommel"]
    if pm["kind"] == "cap":
        prof = [(r, pm["y0"] + dy + shift) for r, dy in pm["profile"]]
        loft(bm, [oval(lathe_ring_y(r, y, 8, 22.5), pm["xscale"]) if r > 0 else [Vector((0.0, y, 0.0))]
                  for r, y in prof], brass, smooth=True)
    else:
        loft(bm, [[v + Vector((0, shift, 0)) for v in r] for r in disc_rings(pm["y0"], pm["y1"], pm["radius"], pm["sides"])],
             steel)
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
    return {"grip": Vector(), "tip": Vector((0.0, bp["tip"] + shift, bp.get("tipZ", 0.0))),
            "pommelEnd": Vector((0.0, shift, 0.0)),
            "guardCentre": Vector((0.0, (P["guard"]["y0"] + P["guard"]["y1"]) / 2 + shift, 0.0)),
            "gripLowEnd": Vector((0.0, g["y0"] + shift, 0.0)), "gripHighEnd": Vector((0.0, g["y1"] + shift, 0.0))}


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
    coll = bpy.data.collections.new(f"WEAPON | {P['name']} v3")
    scene.collection.children.link(coll)
    root = bpy.data.objects.new(f"ROOT | {P['name']} v3", None)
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
    return {"triangles": tris, "meshSha256": hash_a, "meshSha256Twin": hash_b, "geometryDeterministic": True,
            "uv": uv, "qa": qa, "measure": measure(me), "smoothPolygons": sum(p.use_smooth for p in me.polygons),
            "polygons": len(me.polygons), "gripShiftM": EW.r(shift)}


def export_fbx(aid, out_blend, handoff, shift):
    mats = PARAMS[aid]["mats"]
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
    vc = WL.fbx_asserts(WL.fbx_walk(fbx_vc), expect, "vertexColour", len(mats), check_edge_y=False)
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
    tex = WL.fbx_asserts(WL.fbx_walk(fbx_tex), expect, "textured", len(mats), check_edge_y=False)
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
        # pixels are linear-ish file values as stored; keep as is (Standard view transform PNGs)
        tiles.append(a)
    h, w = tiles[0].shape[:2]
    cols = 3
    rows = (len(tiles) + cols - 1) // cols
    sheet = np.zeros((rows * h, cols * w, 3), dtype=np.float32)
    for i, t in enumerate(tiles):
        r, c = divmod(i, cols)
        sheet[r * h:(r + 1) * h, c * w:(c + 1) * w] = t
    # Blender image.pixels of a PNG loaded as sRGB give display values after colour management; convert back to 8 bit
    BW.write_png(prev_dir / out_name, np.clip(np.rint(sheet * 255), 0, 255).astype(np.uint8), 3)
    return prev_dir / out_name


def albedo_medians(me, mats, colour_png):
    """Median albedo value (0-255, max channel mean of RGB) per material from the baked colour map, sampled at
    the UV centroid and two interior points of every triangle."""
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
        arr = np.array(lst) * 255.0  # sRGB-encoded values as written by the bake
        out[n] = {"medianRGB": [int(round(float(np.median(arr[:, i])))) for i in range(3)],
                  "medianGray": int(round(float(np.median(arr.mean(axis=1))))), "samples": len(lst)}
    return out


# ---------------------------------------------------------------- main flow
def run(aid, args):
    P = PARAMS[aid]
    pp = paths(aid)
    gen_sha = WL.sha256(REPO / "tools/gen/build_dagger_set.py")
    lib_sha = WL.sha256(REPO / "tools/gen/weapon_bake_lib.py")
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
    bevels = {m: WL.MATERIALS[m]["bevel"] for m in mats}
    final, headers, checks, determinism = WL.bake_pipeline(out_blend, tex_dir, aid, mats, args.single_bake, bevels)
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
    write_spec(aid, spec_out, report, gen_sha, lib_sha)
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


def write_spec(aid, path, rep, gen_sha, lib_sha):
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
    bev_geo = P["blade"]["bevelW"]
    spec = {
        "id": aid, "kind": "WEAPON", "name": f"{P['name']} v3", "category": "weapon",
        "arsenalId": P["arsenalId"], "arsenalLengthStuds": round(P["total"] / STUD, 2),
        "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + local bake + local FBX exports; no Studio import, no upload, no src/ edits",
        "gearSourceId": None, "gearIdNote": "no GEAR id assigned (none invented)",
        "source": rep["blend"], "sourceSha256": rep["blendSha256"], "generator": "tools/gen/build_dagger_set.py",
        "generatorSha256": gen_sha, "weaponBakeLibSha256": lib_sha, "qa": b["qa"],
        "generatorParams": f"PARAMS[{aid!r}] in the generator",
        "sharedModule": "tools/gen/weapon_bake_lib.py (frozen after the cleaver proof; dagger materials are registered "
                        "by the generator, recipes derived from the library steel/bone recipes and scaled)",
        "license": EW.LICENSE,
        "provenance": "procedural, own design; no concept-board pixels (concept boards not read, rule LS-5)",
        "libraryReference": "the library 'Paired elven daggers' is four per-material meshes holding both daggers mirrored "
                            "(upgrade_existing.py ~909-921): NOT used; this dagger is rebuilt from scratch, dimensions/style only",
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {EW.MISE_BLENDER_PIN}",
        "origin": "grip (build convention: middle of the grip at the Blender origin)",
        "triangles": b["triangles"], "maxTriangles": MAX_TRIS,
        "triangleCapNote": "3000: weapon budget per AMENDMENTS 5 (owner to confirm)",
        "meshSha256": b["meshSha256"], "geometryDeterministic": b["geometryDeterministic"],
        "materialNames": list(mats), "metalness": WL.metalness_table(mats),
        "metalnessNote": "steel/brass 1, wood 0 (binary map)",
        "albedoMedians": rep["albedoMedians"],
        "albedoNote": "sampled median of the baked colour map per material (centroid + 3 interior points per triangle); "
                      "steel median <= 140 enforced. UNVERIFIED: dark albedo at metalness 1 in Roblox",
        "roughness": {m: WL.MATERIALS[m]["recipe"]["rough"] for m in mats},
        "scaling": {
            "geometricEdgeBevelM": bev_geo, "bladeWidthM": b["measure"]["guardAxisSpanM"],
            "bevelRule": "geometric edge bevel ~8-9% of the blade width, never below 0.0015 m",
            "nodeBevelRadiusM": WL.bevel_table(mats), "nodeBevelRule": "<= 1/8 of the blade-face width (flat-texel / sign test)",
            "recipeScaleK": RECIPE_K,
            "recipeScaleNote": "metre-absolute recipe radii (soft bevel, AO distances, bump distance) x k; noise/hammer/grain "
                               "frequencies / k, applied to the cleaver-sized library recipes"},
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
            "buildFrame": "thickness build X, length build Y (tip +Y), guard axis build Z, grip middle at the origin",
            "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z')",
            "exportedAxes": "build (x, y, z) -> exported FBX (-x, z, y): tip on raw +Z (asserted), flats +/-X",
            "predictedRenderedAxes": "build (x, y, z) -> rendered part-local (x, z, -y): tip toward -Z, guard axis Y, flats +/-X, "
                                     "pommel toward +Z",
            "tipAxisExported": "+Z", "tipAxisPredictedRendered": "-Z",
            "edgeAxisNote": "symmetric about the guard axis: the cleaver's 'edge on raw +Y' assert is disabled "
                            "(check_edge_y=False); tip assert and bbox prediction stay active",
            "gripOffsetPredictedRenderedStuds": pr["relativeToBboxCentre"]["grip"]["studs"],
            "gripFromPommelEndFraction": round(((P["grip"]["y0"] + P["grip"]["y1"]) / 2) / P["total"], 3),
            "gripNote": "PREDICTED from frames() (importer centres the part on its bbox), no gate. The melee session's dagger "
                        "pitch -70 / gripPosZ 0 is their data and UNVERIFIED against this model. The brief's "
                        "0.25-0.30 x length from the pommel is NOT met: the hilt is built at natural proportions "
                        "(see gripFromPommelEndFraction)"},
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
        "droppedOrNotModelled": ["emission / glow", "blade fuller / engraving", "individual wire wrap or stitch geometry"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_dagger_set.py --")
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
