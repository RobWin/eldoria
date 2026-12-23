"""Parametric axe generator (stage 3c: H08 Hatchet built; H10 Battle axe is a mesh-only draft).

ONE core (this file), ONE parameter FILE per axe in tools/gen/axe_params/<name>.py. Each param file defines PARAM
(geometry, material list, wear/hands/length notes, icon pose) and materials(helpers) -> dict of "Axe | ..." table
entries that are registered into the shared weapon_bake_lib.MATERIALS dict. Only the selected axe's param file is
loaded per process. Specs record SHA-256 of this core, the param file and the lib. Runs inside Blender's bundled
Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_axe_set.py -- --axe hatchet [--mesh-only] [--force] [--single-bake]

Frames (as the sword/cleaver/daggers): build X = head thickness (flats +/-X), build Y = haft length (butt at y = 0
before the origin shift, head end +Y), build Z = bit axis. The bit (cutting edge) faces build -Z when PARAM
edgeSign = -1 (docs/MELEE-ANIMATION.md:100-103: Handle -Y is the forward edge); edgeSign = +1 mirrors it, 0 builds
towards +Z and skips the core-local edge assert (reserved for a later double-bit axe).
Predicted rendered = (x, z, -y): working end on part-local -Z, edge on part-local -Y for edgeSign -1. The export copy
is turned pi about Blender Z; the FBX is then (-x, z, y): head end on raw +Z, edge on raw -Y (both asserted; the
lib's raw +Y edge assert is disabled with check_edge_y=False and replaced by edge_check() below).
Head: stations (d, ytop, ybot, t) lofted along the bit axis with four-point rectangular rings. t depends on d only,
so the cheeks are planar. Eye and haft are not fused: the oval haft runs through the head (inside the cheeks).
Concept boards were not read (rule LS-5): procedural, own design. No upload, no Studio, no src/ edits.
"""

import argparse
import copy
import importlib.util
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
PARAM_DIR = "tools/gen/axe_params"
PROTECTED = [
    "assets/source/eldoria-weapon-longsword-v3.blend", EW.DEFAULT_SOURCE, "assets/specs/eldoria-weapon-longsword-v3.json",
    "assets/source/eldoria-weapon-cleaver-v3.blend", "assets/specs/eldoria-weapon-cleaver-v3.json",
    "assets/source/eldoria-weapon-hunting-dagger-v3.blend", "assets/specs/eldoria-weapon-hunting-dagger-v3.json",
    "assets/source/eldoria-weapon-rondel-dagger-v3.blend", "assets/specs/eldoria-weapon-rondel-dagger-v3.json",
    "assets/source/eldoria-weapon-arming-sword-v3.blend", "assets/specs/eldoria-weapon-arming-sword-v3.json",
    "assets/source/eldoria-weapon-bastard-sword-v3.blend", "assets/specs/eldoria-weapon-bastard-sword-v3.json",
    "tools/gen/export_weapon.py", "tools/gen/bake_weapon_textures.py", "tools/gen/build_longsword_v3.py",
    "tools/gen/export_vertex_colors.py", "tools/gen/render_weapon_icon.py", "tools/gen/common.py",
    "tools/gen/weapon_bake_lib.py", "tools/gen/build_cleaver_v3.py", "tools/gen/build_dagger_set.py",
    "tools/gen/build_sword_set.py", "tools/gen/sword_params/arming_sword.py", "tools/gen/sword_params/bastard_sword.py",
]

# status text of the stage-3c run (recorded by the single core edit before the final bake; kept honest)
TEST_STATUS = {
    "mise run test:assets": "not runnable here (mise 2026.12.4 is older than the version mise.toml requires; not updated)",
    "node --test tests/glb.test.mjs": "passed 5/5 on Node 20.17.0 (stage 3c run)",
    "stylua --check src tests scripts": "passed (stage 3c run, before the final bake)",
    "lune run scripts/validate-source-inventory.luau": "passed: Source inventory OK (93 Luau files)",
    "lune run tests/run.luau": "passed: 869 passed, 0 failed",
    "assets prepare": "skipped (it would overwrite the textured previews)",
}


# ---------------------------------------------------------------- helpers handed to the param files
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


def derive(src, /, **over):
    rc = copy.deepcopy(src)
    rc.update(over)
    return rc


HELPERS = {"scale_recipe": scale_recipe, "derive": derive, "TABLE": WL.MATERIALS}


def sha_of(rel):
    return WL.sha256(REPO / rel)


def load_param(name):
    """Load ONLY tools/gen/axe_params/<name>.py and register its materials into the lib table."""
    if not name.replace("_", "").isalnum():
        raise SystemExit(f"bad axe name {name!r}")
    path = EW.inside_repo(f"{PARAM_DIR}/{name}.py")
    if not path.exists():
        raise SystemExit(f"no param file {path}")
    spec = importlib.util.spec_from_file_location(f"axe_param_{name}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    WL.MATERIALS.update(mod.materials(HELPERS))
    return mod.PARAM, f"{PARAM_DIR}/{name}.py"


# ---------------------------------------------------------------- geometry
def oval(ring, xs):
    return [Vector((v.x * xs, v.y, v.z)) for v in ring]


def bit_z(P, d):
    """Distance d along the bit axis (+ = toward the bit) -> build Z."""
    return (P["edgeSign"] or 1) * d


def head_rings(P, shift):
    hd = P["head"]
    yc = hd["yc"] + shift
    rings = []
    for d, yt, yb, t in hd["stations"]:
        z = bit_z(P, d)
        rings.append([Vector((t, yc + yt, z)), Vector((t, yc + yb, z)), Vector((-t, yc + yb, z)), Vector((-t, yc + yt, z))])
    return rings


def haft_radius(P, y):
    return interp(P["haft"]["profile"], y)


def build_mesh(P, name):
    shift = -P["originY"]  # origin -> y = 0 (measured from the butt end)
    bm = bmesh.new()
    mats = P["mats"]
    mi = {k: mats.index(v) for k, v in P["roles"].items()}
    h = P["haft"]
    loft(bm, [oval(lathe_ring_y(r, y + shift, h["sides"], 22.5), h["xscale"]) for y, r in h["profile"]], mi["haft"],
         smooth=True)
    for role, y0, y1, dr in P["bands"]:  # grip band / iron bands: slightly proud of the haft, chamfered ends
        e = min(0.004, (y1 - y0) / 4)
        ys = (y0, y0 + e, y1 - e, y1)
        ds = (0.3 * dr, dr, dr, 0.3 * dr)
        loft(bm, [oval(lathe_ring_y(haft_radius(P, y) + d, y + shift, h["sides"], 22.5), h["xscale"])
                  for y, d in zip(ys, ds)], mi[role], smooth=True)
    loft(bm, head_rings(P, shift), mi["head"])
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
            "lengthStuds": EW.r((bmax[1] - bmin[1]) / STUD, 3), "bitAxisSpanM": EW.r(bmax[2] - bmin[2]),
            "bitAxisSpanStuds": EW.r((bmax[2] - bmin[2]) / STUD, 3), "thicknessM": EW.r(bmax[0] - bmin[0]),
            "trianglesPerMaterial": tri_by_mat}


def length_gate(P, ms):
    return abs(ms["lengthStuds"] - P["lengthTargetStuds"]) <= 0.05


def named_points(P, shift):
    hd = P["head"]
    edge_d = max(d for d, *_ in hd["stations"])
    g = P["gripBand"]
    return {"grip": Vector(), "buttEnd": Vector((0.0, shift, 0.0)),
            "haftTop": Vector((0.0, P["haft"]["profile"][-1][0] + shift, 0.0)),
            "eyeCentre": Vector((0.0, hd["yc"] + shift, 0.0)),
            "edgeMid": Vector((0.0, hd["yc"] + shift, bit_z(P, edge_d))),
            "gripBandLow": Vector((0.0, g[0] + shift, 0.0)), "gripBandHigh": Vector((0.0, g[1] + shift, 0.0))}


def mesh_only_counts(me, bevels):
    """Own re-implementation of the geometry-only parts of weapon_bake_lib.check_maps (:353-361, :371-408)."""
    mats = [m.name for m in me.materials]
    edge_faces = {}
    for p in me.polygons:
        for k in p.edge_keys:
            edge_faces.setdefault(k, []).append(p.index)
    creases = []
    for k, fs in edge_faces.items():
        if len(fs) == 2 and me.polygons[fs[0]].normal.angle(me.polygons[fs[1]].normal) > math.radians(5):
            creases.append((me.vertices[k[0]].co.copy(), me.vertices[k[1]].co.copy()))
    flat = {}
    for p in me.polygons:
        name = mats[p.material_index]
        if not WL.MATERIALS[name]["flat"]:
            continue
        pts = [me.vertices[i].co.copy() for i in p.vertices]
        c = sum(pts, Vector()) / 3
        dmin = min(BW._seg_dist(c, a, b) for a, b in creases)
        if dmin >= 2.5 * bevels[name]:
            flat[name] = flat.get(name, 0) + 1
    convex = 0
    for k, fs in edge_faces.items():
        if len(fs) != 2:
            continue
        f, gq = me.polygons[fs[0]], me.polygons[fs[1]]
        if not f.use_smooth and f.normal.angle(gq.normal) >= math.radians(25):
            convex += 1
    return {"flatCandidateTriangles": flat, "flatCandidatesTotal": sum(flat.values()),
            "creaseEdgesOver25degFlatShaded": convex}


# ---------------------------------------------------------------- paths
def paths(aid):
    return dict(blend=f"assets/source/{aid}.blend", spec=f"assets/specs/{aid}.json",
                tex=f"assets/export/textures/{aid}", prev=f"assets/previews/{aid}",
                handoff=f"assets/export/handoff/{aid}")


# ---------------------------------------------------------------- build + save
def build_blend(P, out_blend):
    mats = P["mats"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    WL.validate_table(mats)
    for m in mats:
        mat = bpy.data.materials.new(m)
        if mat.node_tree is None:
            mat.use_nodes = True
    me_a, shift = build_mesh(P, "Handle")
    me_b, _ = build_mesh(P, "Handle twin")
    hash_a, hash_b = EW.mesh_hash(me_a), EW.mesh_hash(me_b)
    bpy.data.meshes.remove(me_b)
    if hash_a != hash_b:
        raise SystemExit(f"geometry not deterministic: {hash_a} vs {hash_b}")
    aid = P["id"]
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
    ms = measure(me)
    if not length_gate(P, ms):
        raise SystemExit(f"length {ms['lengthStuds']} studs not within 0.05 of {P['lengthTargetStuds']}")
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
            "uv": uv, "qa": qa, "measure": ms, "smoothPolygons": sum(p.use_smooth for p in me.polygons),
            "polygons": len(me.polygons), "gripShiftM": EW.r(shift)}


def edge_check(info, sign, bmin, bmax):
    """Core-local edge assert (the lib's accepts only raw +Y). raw y = build z in the exported frame."""
    if sign == 0:
        return {"skipped": "edgeSign 0", "errors": [], "pass": True}
    ys = info["raw"][1::3]
    lo, hi = min(ys), max(ys)
    errs = []
    if sign < 0:
        want = bmin[2] * 100.0
        if abs(lo - want) > 0.01:
            errs.append(f"raw min y {lo} != edge extreme {want}")
        if not -lo > hi:
            errs.append(f"raw min y {lo} not beyond the back (max y {hi}): edge not on -Y")
    else:
        want = bmax[2] * 100.0
        if abs(hi - want) > 0.01:
            errs.append(f"raw max y {hi} != edge extreme {want}")
        if not hi > -lo:
            errs.append(f"raw max y {hi} not beyond the back (min y {lo}): edge not on +Y")
    return {"edgeSign": sign, "rawMinY": EW.r(lo, 3), "rawMaxY": EW.r(hi, 3), "expectedEdgeRawY": EW.r(want, 3),
            "errors": errs, "pass": not errs}


def export_fbx(P, out_blend, handoff, shift):
    aid = P["id"]
    mats = P["mats"]
    sign = P["edgeSign"]
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    obj = bpy.data.objects["Handle"]
    me = obj.data
    allp = [v.co.copy() for v in me.vertices]
    bmin = [min(p[i] for p in allp) for i in range(3)]
    bmax = [max(p[i] for p in allp) for i in range(3)]
    pts = named_points(P, shift)
    fr = WL.frames(pts, bmin, bmax)
    me.transform(Matrix.Rotation(math.pi, 4, "Z"))
    me.update()
    base_cols = {}
    for mat in me.materials:
        lin = (*C.rgb(WL.MATERIALS[mat.name]["recipe"]["base"]), 1.0)
        mat.node_tree.nodes["EB principled"].inputs["Base Color"].default_value = lin
        base_cols[mat.name] = EW.vec(lin)
    # edgeRawY must exist (weapon_bake_lib.py:547 reads it even with check_edge_y=False); not asserted by the lib
    expect = {"headRawZ": bmax[1] * 100.0, "edgeRawY": (bmin[2] if sign < 0 else bmax[2]) * 100.0,
              "bboxMin": fr["exported"]["_lo"], "bboxMax": fr["exported"]["_hi"]}
    handoff.mkdir(parents=True, exist_ok=True)
    fbx_vc = handoff / f"{aid}.fbx"
    fbx_tex = handoff / f"{aid}-textured.fbx"
    VC.export([obj], fbx_vc, bake_space_transform=True)
    if obj.name != "Handle":
        raise SystemExit("VC.export changed the Handle name")
    info_vc = WL.fbx_walk(fbx_vc)
    vc = WL.fbx_asserts(info_vc, expect, "vertexColour", len(mats), check_edge_y=False)
    vc["edgeLocal"] = edge_check(info_vc, sign, bmin, bmax)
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
    info_tex = WL.fbx_walk(fbx_tex)
    tex = WL.fbx_asserts(info_tex, expect, "textured", len(mats), check_edge_y=False)
    tex["edgeLocal"] = edge_check(info_tex, sign, bmin, bmax)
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


def albedo_medians(me, colour_png):
    """Median albedo per material from the baked colour map (UV centroid + 3 interior points per triangle)."""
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
def mesh_only(P):
    mats = P["mats"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    WL.validate_table(mats)
    me, shift = build_mesh(P, "Handle")
    obj = bpy.data.objects.new("Handle", me)
    bpy.context.scene.collection.objects.link(obj)
    tris = EW.tris_of(me)
    BW.smart_uv(obj)
    uv = BW.uv_report(me)
    uv.pop("_triIsland", None)
    bevels = {m: WL.MATERIALS[m]["bevel"] for m in mats}
    counts = mesh_only_counts(me, bevels)
    ms = measure(me)
    hd = P["head"]
    thinnest = min(t for *_, t in hd["stations"])
    cheek_t = max(t for *_, t in hd["stations"])
    print("MESH_ONLY " + json.dumps({
        "id": P["id"], "triangles": tris, "measure": ms, "lengthGateOk": length_gate(P, ms),
        "uvIslands": uv.get("islands", uv.get("islandCount")),
        "uvSummary": {k: uv[k] for k in uv if k in (
            "loopsOutside0to1", "overlappingTrianglePairs", "degenerateUvTriangles", "texelDensityPxPerM")},
        "meshSha256": EW.mesh_hash(me), "nodeBevels": bevels, "headCheekHalfThicknessM": cheek_t,
        "headEdgeStationHalfThicknessM": thinnest, "halfThicknessGate0_5xBevel": cheek_t >= 0.5 * bevels[P["roles"]["head"]],
        **counts}, indent=1))
    if counts["flatCandidatesTotal"] == 0:
        raise SystemExit("STOP: zero flat candidates (weapon_bake_lib.py:444 would fail)")
    if not length_gate(P, ms):
        raise SystemExit("STOP: length outside the +/-0.05 stud gate")
    print("MESH_ONLY_OK " + P["id"])


def run(P, param_rel, args, others):
    aid = P["id"]
    pp = paths(aid)
    gen_sha = sha_of("tools/gen/build_axe_set.py")
    lib_sha = sha_of("tools/gen/weapon_bake_lib.py")
    param_sha = sha_of(param_rel)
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
    protected = list(PROTECTED)
    for o in others:  # the other axe's param file, blend and spec
        protected += [f"{PARAM_DIR}/{o}.py", f"assets/source/{o_id(o)}.blend", f"assets/specs/{o_id(o)}.json"]
    protected = [p for p in protected if (REPO / p).exists()]
    before = {p: WL.sha256(REPO / p) for p in protected}
    if before[LIBRARY] != LIBRARY_SHA256:
        raise SystemExit("library SHA-256 differs from the pinned value")
    mats = P["mats"]
    build = build_blend(P, out_blend)
    blend_sha = WL.sha256(out_blend)
    bevels = {m: WL.MATERIALS[m]["bevel"] for m in mats}
    final, headers, checks, determinism = WL.bake_pipeline(out_blend, tex_dir, aid, mats, args.single_bake, bevels)
    medians = albedo_medians(bpy.data.objects["Handle"].data, final["colour"])
    previews = BW.render_previews(final, preview_dir)
    previews += WL.render_extra_views(preview_dir, (("flat-minus-x", (-1.0, 0.0, 0.0)),
                                                    ("three-quarter-minus-x", (-1.0, -1.0, 0.8)),
                                                    ("bit-side-minus-z", (0.0, 0.0, -1.0))))
    view_names = [p.stem for p in previews if not p.stem.startswith("icon-")]
    sheet = contact_sheet(preview_dir, view_names, "contact-sheet.png")
    fbx = export_fbx(P, out_blend, handoff, -P["originY"])
    if WL.sha256(out_blend) != blend_sha:
        raise SystemExit(f"{aid} .blend changed after save")
    after = {p: WL.sha256(REPO / p) for p in protected}
    changed = [p for p in protected if before[p] != after[p]]
    report = {
        "assetId": aid, "blenderVersion": bpy.app.version_string, "build": build, "blend": WL.rel(out_blend),
        "blendSha256": blend_sha,
        "textures": {role: {"path": WL.rel(p), "sha256": WL.sha256(p), "png": headers[role]} for role, p in final.items()},
        "determinism": determinism, "checks": checks, "albedoMedians": medians,
        "previews": [WL.rel(p) for p in previews] + [WL.rel(sheet)], "fbx": fbx,
        "protected": {"unchanged": not changed, "changed": changed, "count": len(protected)},
    }
    print("AXE_REPORT " + json.dumps(report, indent=2))
    write_spec(P, spec_out, report, gen_sha, lib_sha, param_sha, param_rel)
    print(f"SPEC {WL.rel(spec_out)}")
    failed = [k for k, v in checks.items() if not v["pass"]]
    uvr = build["uv"]
    if uvr["loopsOutside0to1"] or uvr["overlappingTrianglePairs"] or uvr["degenerateUvTriangles"]:
        failed.append("uv")
    if changed:
        failed.append(f"protected files changed: {changed}")
    if sha_of("tools/gen/build_axe_set.py") != gen_sha or sha_of(param_rel) != param_sha:
        failed.append("generator or param file changed during the run")
    for k in ("vertexColour", "textured"):
        if not fbx[k]["check"]["pass"]:
            failed.append(f"fbx {k}: {fbx[k]['check']['errors']}")
        if not fbx[k]["check"]["edgeLocal"]["pass"]:
            failed.append(f"fbx {k} edge: {fbx[k]['check']['edgeLocal']['errors']}")
    for n, m in medians.items():
        if WL.MATERIALS[n]["metalness"] == 1.0 and "steel" in n and m["medianGray"] > 140:
            failed.append(f"steel albedo median {m['medianGray']} > 140 ({n})")
    if failed:
        raise SystemExit(f"ASSERTIONS FAILED: {failed} (outputs kept for review)")
    print("AXE_OK " + aid)


def o_id(name):
    txt = (REPO / PARAM_DIR / f"{name}.py").read_text(encoding="utf-8")
    for line in txt.splitlines():
        if line.startswith("ASSET_ID"):
            return line.split("=", 1)[1].strip().strip('"')
    raise SystemExit(f"no ASSET_ID line in {name}")


def write_spec(P, path, rep, gen_sha, lib_sha, param_sha, param_rel):
    aid = P["id"]
    b = rep["build"]
    fr = rep["fbx"]["frames"]
    mats = P["mats"]
    ms = b["measure"]
    tex = []
    for role, _suffix, cs, channels, slot in BW.MAPS:
        t = rep["textures"][role]
        tex.append({"role": role, "robloxSlot": f"SurfaceAppearance.{slot}", "path": t["path"], "size": [BW.SIZE, BW.SIZE],
                    "bitDepth": 8, "channels": channels, "alpha": False, "colourSpace": cs, "sha256": t["sha256"],
                    "tracked": False})
    pr = fr["predictedRendered"]
    edge_name = {-1: "-Y", 1: "+Y", 0: "none (not asserted)"}[P["edgeSign"]]
    spec = {
        "id": aid, "kind": "WEAPON", "name": f"{P['name']} v3", "category": "weapon",
        "arsenalId": P["arsenalId"], "arsenalLengthStuds": P["lengthTargetStuds"],
        "length": {"studs": ms["lengthStuds"], "metres": ms["lengthM"], "source": "measure() of the built mesh, not typed",
                   "targetStuds": P["lengthTargetStuds"], "toleranceStuds": 0.05},
        "hands": P["hands"],
        "wearOverlay": {"note": P["wearOverlay"],
                        "status": "UNVERIFIED / not implemented: spec field only (owner requirement); base maps are baked with "
                                  "rust=False; the UV layout is single-layer, so a runtime tint or overlay is possible"},
        "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + local bake + local FBX exports; no Studio import, no upload, no src/ edits",
        "gearSourceId": None, "gearIdNote": "no GEAR id assigned (none invented)",
        "source": rep["blend"], "sourceSha256": rep["blendSha256"], "generator": "tools/gen/build_axe_set.py",
        "generatorSha256": gen_sha, "paramFile": param_rel, "paramFileSha256": param_sha,
        "weaponBakeLibSha256": lib_sha, "qa": b["qa"],
        "sharedModule": "tools/gen/weapon_bake_lib.py (unedited in this stage; axe materials are registered by the "
                        "param file via the generator, recipes derived from the library steel/bone/hide recipes and scaled)",
        "license": EW.LICENSE,
        "provenance": "procedural, own design; no concept-board pixels (concept boards not read, rule LS-5)",
        "libraryReference": "none (rebuilt from scratch; proportions from docs/WEAPON-ARSENAL.md)",
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {EW.MISE_BLENDER_PIN}",
        "origin": f"grip (build origin {P['originY'] / STUD:.2f} studs from the butt end, inside the leather grip band)",
        "triangles": b["triangles"], "maxTriangles": MAX_TRIS,
        "triangleCapNote": "3000: weapon budget per AMENDMENTS 5 (owner to confirm)",
        "meshSha256": b["meshSha256"], "geometryDeterministic": b["geometryDeterministic"],
        "materialNames": list(mats), "metalness": WL.metalness_table(mats),
        "metalnessNote": "steel/iron 1, wood/leather 0 (binary map)",
        "albedoMedians": rep["albedoMedians"],
        "albedoNote": "sampled median of the baked colour map per material (centroid + 3 interior points per triangle); "
                      "steel median <= 140 enforced. UNVERIFIED: dark albedo at metalness 1 in Roblox",
        "roughness": {m: WL.MATERIALS[m]["recipe"]["rough"] for m in mats},
        "scaling": {
            "headStations": P["head"], "haft": P["haft"], "bands": P["bands"], "gripBand": P["gripBand"],
            "nodeBevelRadiusM": WL.bevel_table(mats),
            "nodeBevelRule": "~0.0022-0.0025 m on steel; head cheek face width >= 8x bevel (weapon_bake_lib.py:360 / "
                             "flat-texel); the honed bevel faces are narrower by design (not flat-texel candidates)",
            "headMaterial": "flat=True without hammer/grain (weapon_bake_lib.py:444), planar cheeks (thickness depends on "
                            "the bit-axis distance only)",
            "recipeScaleK": P["recipeScaleK"],
            "recipeScaleNote": "metre-absolute recipe radii x k; noise/grain frequencies / k",
            "textureDensityNote": "texel density is a result (uv.texelDensityPxPerM), not a gate, for axes"},
        "measure": ms, "uv": b["uv"], "normalMapConvention": "OpenGL",
        "normalMapCheck": rep["checks"]["openGlSignTest"] | {"flatTexel": rep["checks"]["flatNormalTexels"]},
        "metalnessCheck": rep["checks"]["metalness"],
        "bake": {"engine": "Cycles", "device": "CPU", "samples": BW.BAKE_SAMPLES, "seed": BW.BAKE_SEED, "adaptiveSampling": False,
                 "denoise": False, "threads": BW.BAKE_THREADS, "margin": BW.BAKE_MARGIN,
                 "recipe": "weapon_bake_lib.build_material with the axe recipes (scratches/edge wear/AO; rust=False; no emission)",
                 "noGlow": "no emissive/neon: baked colour only"},
        "determinism": rep["determinism"], "textures": tex,
        "orientation": {
            "status": "PREDICTED, provisional: only sword/axe holds exist in game (shared Rx(-70) grip); nothing is "
                      "Studio-verified for this asset",
            "buildFrame": "thickness build X, haft length build Y (head end +Y, butt at -Y), bit axis build Z, grip band at "
                          "the origin",
            "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z')",
            "exportedAxes": "build (x, y, z) -> exported FBX (-x, z, y): head end on raw +Z, edge on raw " + edge_name +
                            ", flats on raw +/-X (head end by the lib assert; edge by the core-local edge_check)",
            "predictedRenderedAxes": "build (x, y, z) -> rendered part-local (x, z, -y): working end toward -Z, bit axis "
                                     "Y, flats +/-X, butt toward +Z",
            "headAxisExported": "+Z", "headAxisPredictedRendered": "-Z",
            "edgeSign": P["edgeSign"], "edgeAxisExported": edge_name, "edgeAxisPredictedRendered": edge_name,
            "edgeFlankStatus": "PREDICTED: docs/MELEE-ANIMATION.md:100-103 and :226 give Handle -Y as the forward edge; "
                               "which flank leads in the game hold is not measured. Axe swings have no edge-lead measurement "
                               "(MELEE-ANIMATION.md:244-245) and the bit protrusion vs the 0.01 ground margin "
                               "(:239-240) is UNVERIFIED",
            "cleaverNote": "the cleaver v3 edge is on +Y (cleaver spec); this axe uses -Y. Open question, not regenerated",
            "gripOffsetPredictedRenderedStuds": pr["relativeToBboxCentre"]["grip"]["studs"],
            "gripFromButtEndStuds": round(P["originY"] / STUD, 3),
            "gripNote": "informational prediction from frames() (importer centres the part on its bbox), no gate; the hand "
                        "sits about 0.3-0.4 studs from the butt (WeaponGrips.luau body contact); the melee session's data is "
                        "UNVERIFIED against this model"},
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
                        "SurfaceAppearance look of the maps in Roblox", "ViewportFrame icon look", "melee grip fit",
                        "edge flank and bit protrusion against the ground margin"],
        "notDone": ["upload", "Studio", "SurfaceAppearance setup", "src/ or Grip data", "item template"],
        "droppedOrNotModelled": ["emission / glow", "engraving / maker's mark", "wedge / eye fused with the haft (the haft "
                                 "runs through the head as a separate overlapping shell)", "individual stitch geometry",
                                 "rust / wear (spec field wearOverlay only)"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_axe_set.py --")
    ap.add_argument("--axe", required=True, help="param file name in tools/gen/axe_params (one axe per process)")
    ap.add_argument("--mesh-only", action="store_true", help="build the mesh, print counts, write nothing")
    ap.add_argument("--force", action="store_true", help="delete earlier outputs of this axe first")
    ap.add_argument("--single-bake", action="store_true", help="tuning only: skip the second bake")
    args = ap.parse_args(argv)
    P, param_rel = load_param(args.axe)
    others = sorted(p.stem for p in (REPO / PARAM_DIR).glob("*.py") if p.stem != args.axe and not p.stem.startswith("_"))
    if args.mesh_only:
        mesh_only(P)
    else:
        run(P, param_rel, args, others)


if __name__ == "__main__":
    main()
