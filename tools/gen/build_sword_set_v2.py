"""Parametric straight-sword generator v2 (stage 3d'-2: E01 Leaf-blade sword final, E02 draft). Copy of
build_sword_set.py (v1, frozen) plus: guard style "curled" (swept quillons along a heading-integrated path), pommel
styles "leaf" (lathe profile, oval section: leaf/teardrop/round) next to disc/ring, an optional shallow fuller, and
the spec keys itemId, weaponType, lengthStuds, hands, gripOffsetStuds, edge, wearOverlay (UNVERIFIED wording; the
keys come from a message of the combat-animation session, there is no repo evidence yet). FINAL (frozen) from stage 3d'-2.

ONE core (this file), ONE parameter FILE per sword in tools/gen/sword_params_v2/<name>.py. Each param file defines
ASSET_ID, PARAM (geometry, material list, icon pose, spec keys, testStatus, droppedOrNotModelled) and
materials(helpers) -> dict of "Sword | ..." table entries registered into the shared weapon_bake_lib.MATERIALS dict.
Only the selected sword's param file is loaded per process. Specs record SHA-256 of this core, the param file and the
lib. Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_sword_set_v2.py -- --sword leaf_blade_sword [--mesh-only] [--force] [--single-bake]

Frames (as the cleaver/daggers): build X = thickness, build Y = length (tip +Y), build Z = guard axis, origin at
the middle of the (lead-hand) grip. Predicted rendered = (x, z, -y): tip on part-local -Z, flats +/-X, guard axis
Y. The export copy is turned pi about Blender Z; the FBX is then (-x, z, y): tip on raw +Z (asserted).
Blade sections: "hex" = flat hexagon (two wide flats, two edge bevels), "ridge" = octagon with a central ridge
on each face; optional fuller = shallow groove on both faces (depth ramps, width never collapses; the flat-texel
candidates come from the UNFULLERED part of the blade, the lands beside a groove are too narrow).
Guard: bar (chamfered, loft along Z) or curled (chamfered tube along a path in the Y-Z plane). Pommel: disc
(lathe), ring (welded torus in the Y-Z plane) or leaf (lathe profile with an oval section).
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
PARAM_DIR = "tools/gen/sword_params_v2"
SELF_REL = Path(__file__).resolve().relative_to(REPO).as_posix()  # derived, never hard-coded (copy hazard)
# STATIC protected list (24.2): every accepted file incl. the v1 sword core/params/outputs and the axe files. A missing
# entry is an error (24.1). Other v2 swords' param files and outputs are added per run (outputs optional).
PROTECTED = [
    "assets/source/eldoria-weapon-longsword-v3.blend", EW.DEFAULT_SOURCE, "assets/specs/eldoria-weapon-longsword-v3.json",
    "assets/source/eldoria-weapon-cleaver-v3.blend", "assets/specs/eldoria-weapon-cleaver-v3.json",
    "assets/source/eldoria-weapon-hunting-dagger-v3.blend", "assets/specs/eldoria-weapon-hunting-dagger-v3.json",
    "assets/source/eldoria-weapon-rondel-dagger-v3.blend", "assets/specs/eldoria-weapon-rondel-dagger-v3.json",
    "assets/source/eldoria-weapon-arming-sword-v3.blend", "assets/specs/eldoria-weapon-arming-sword-v3.json",
    "assets/source/eldoria-weapon-bastard-sword-v3.blend", "assets/specs/eldoria-weapon-bastard-sword-v3.json",
    "assets/source/eldoria-weapon-hatchet-v3.blend", "assets/specs/eldoria-weapon-hatchet-v3.json",
    "tools/gen/export_weapon.py", "tools/gen/bake_weapon_textures.py", "tools/gen/build_longsword_v3.py",
    "tools/gen/export_vertex_colors.py", "tools/gen/render_weapon_icon.py", "tools/gen/common.py",
    "tools/gen/weapon_bake_lib.py", "tools/gen/build_cleaver_v3.py", "tools/gen/build_dagger_set.py",
    "tools/gen/build_sword_set.py", "tools/gen/sword_params/arming_sword.py", "tools/gen/sword_params/bastard_sword.py",
    "tools/gen/build_axe_set.py", "tools/gen/axe_params/hatchet.py", "tools/gen/axe_params/battle_axe.py",
]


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
    """Load ONLY tools/gen/sword_params/<name>.py and register its materials into the lib table."""
    if not name.replace("_", "").isalnum():
        raise SystemExit(f"bad sword name {name!r}")
    path = EW.inside_repo(f"{PARAM_DIR}/{name}.py")
    if not path.exists():
        raise SystemExit(f"no param file {path}")
    spec = importlib.util.spec_from_file_location(f"sword_param_{name}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    WL.MATERIALS.update(mod.materials(HELPERS))
    return mod.PARAM, f"{PARAM_DIR}/{name}.py"


# ---------------------------------------------------------------- geometry
def fuller_depth(fu, yl):
    """Groove depth: 0 outside [y0, y1], full depth between y0+ramp and y1, linear ramps (kept steeper than 5 deg
    so every ramp edge is a counted crease for the flat-texel check)."""
    if yl <= fu["y0"] or yl >= fu["y1"] + fu["ramp"]:
        return 0.0
    if yl < fu["y0"] + fu["ramp"]:
        return fu["depth"] * (yl - fu["y0"]) / fu["ramp"]
    if yl <= fu["y1"]:
        return fu["depth"]
    return fu["depth"] * (1.0 - (yl - fu["y1"]) / fu["ramp"])


def blade_rings(bp, y_shift):
    """Rings from y0 (hidden inside the guard) to the last ring before the apex."""
    rings = []
    y0 = bp["y0"]
    fu = bp.get("fuller")
    stations = {y for y, _ in bp["half"]} | {y for y, _ in bp["thick"]}
    if fu:  # extra rings where the groove depth starts/ends its ramps (every ring carries the groove points)
        stations |= {fu["y0"], fu["y0"] + fu["ramp"], fu["y1"], fu["y1"] + fu["ramp"]}
    ys = sorted(stations)
    for yl in ys:
        w = interp(bp["half"], yl)
        t = interp(bp["thick"], yl)
        bw = bp["bevelFrac"] * w
        y = y0 + yl + y_shift
        if bp["section"] == "hex":
            if fu:
                d = fuller_depth(fu, yl)  # depth fades, the width stays (a collapsing width gives degenerate UVs)
                fh = fu["halfFrac"] * w
                fl = fu["floorFrac"] * fh
                pts = ((0.0, -w), (t, -w + bw), (t, -fh), (t - d, -fl), (t - d, fl), (t, fh), (t, w - bw), (0.0, w),
                       (-t, w - bw), (-t, fh), (-t + d, fl), (-t + d, -fl), (-t, -fh), (-t, -w + bw))
            else:
                pts = ((0.0, -w), (t, -w + bw), (t, w - bw), (0.0, w), (-t, w - bw), (-t, -w + bw))
        else:  # ridge: edge -> shoulder -> ridge (x = t at z = 0)
            ts = t * bp["shoulderFrac"]
            wr = w * bp["ridgeFrac"]
            pts = ((0.0, -w), (ts, -wr), (t, 0.0), (ts, wr), (0.0, w), (-ts, wr), (-t, 0.0), (-ts, -wr))
        rings.append([Vector((x, y, z)) for x, z in pts])
    apex = Vector((0.0, bp["tip"] + y_shift, 0.0))
    return rings, apex


def chamfer_ring_z(z, hx, hy, yc, ch):
    return [Vector(p) for p in (
        (hx - ch, yc - hy, z), (hx, yc - hy + ch, z), (hx, yc + hy - ch, z), (hx - ch, yc + hy, z),
        (-hx + ch, yc + hy, z), (-hx, yc + hy - ch, z), (-hx, yc - hy + ch, z), (-hx + ch, yc - hy, z))]


def quillon_path(segs, step):
    """Right-hand quillon path in the (z, y) plane from the guard centre: segs = ((arc length, heading change rad), ...)
    with heading 0 = outward (+Z) and positive = toward +Y (the blade tip). Returns [(s, z, y), ...]."""
    z = y = s = th = 0.0
    out = [(0.0, 0.0, 0.0)]
    for length, dth in segs:
        n = max(1, int(math.ceil(length / step)))
        ds = length / n
        for _ in range(n):
            th_mid = th + dth / n / 2  # midpoint heading of this step
            z += ds * math.cos(th_mid)
            y += ds * math.sin(th_mid)
            th += dth / n
            s += ds
            out.append((s, z, y))
    return out


def curled_guard_rings(gp, yc):
    """Chamfered-rectangle rings (hx along build X, hy along the in-plane path normal) along the symmetric quillon
    path. hx/hy interpolate over the arc length s from the centre via gp['profile'] = ((s, hx, hy), ...)."""
    right = quillon_path(gp["segs"], gp["step"])
    pts = [(s, -z, y) for s, z, y in reversed(right[1:])] + right
    ch = gp["chamfer"]
    rings = []
    for i, (s, z, y) in enumerate(pts):
        a, b = pts[max(0, i - 1)], pts[min(len(pts) - 1, i + 1)]
        tz, ty = b[1] - a[1], b[2] - a[2]
        n = math.hypot(tz, ty)
        tz, ty = tz / n, ty / n
        nz, ny = -ty, tz  # in-plane normal (+90 deg from the tangent)
        hx = interp([(q, h) for q, h, _ in gp["profile"]], s)
        hy = interp([(q, h) for q, _, h in gp["profile"]], s)
        c = min(ch, hx * 0.5, hy * 0.5)
        loc = ((hx - c, -hy), (hx, -hy + c), (hx, hy - c), (hx - c, hy), (-hx + c, hy), (-hx, hy - c), (-hx, -hy + c),
               (-hx + c, -hy))
        rings.append([Vector((u, yc + y + v * ny, z + v * nz)) for u, v in loc])
    return rings


def oval(ring, xs):
    return [Vector((v.x * xs, v.y, v.z)) for v in ring]


def disc_rings(y0, y1, radius, sides):
    prof = [(0.0, y0), (radius, y0), (radius, y1), (0.0, y1)]  # plain rim band: wide flat faces for the sign test
    return [lathe_ring_y(r, y, sides, 11.25) if r > 0 else [Vector((0.0, y, 0.0))] for r, y in prof]


def torus(bm, yc, big, small, nu, nv, mat, smooth=True):
    """Welded torus in the Y-Z plane (axis = build X): the ring pommel. Closed in both directions (shared verts)."""
    vs = []
    for i in range(nu):
        a = 2 * math.pi * i / nu
        row = []
        for j in range(nv):
            b = 2 * math.pi * j / nv + math.pi / nv
            rr = big + small * math.cos(b)
            row.append(bm.verts.new(Vector((small * math.sin(b), yc + rr * math.sin(a), rr * math.cos(a)))))
        vs.append(row)
    faces = []
    for i in range(nu):
        for j in range(nv):
            f = bm.faces.new((vs[i][j], vs[(i + 1) % nu][j], vs[(i + 1) % nu][(j + 1) % nv], vs[i][(j + 1) % nv]))
            f.material_index = mat
            f.smooth = smooth
            faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=faces)


def origin_y(P):
    """Build origin along the length (from the pommel end): grip middle, or P['originY'] (lead hand)."""
    g = P["grip"]
    return P.get("originY", (g["y0"] + g["y1"]) / 2)


def build_mesh(P, name):
    g = P["grip"]
    shift = -origin_y(P)  # origin -> y = 0
    bm = bmesh.new()
    mats = P["mats"]
    mi = {k: mats.index(v) for k, v in P["roles"].items()}
    bp = P["blade"]
    rings, apex = blade_rings(bp, shift)
    loft(bm, rings + [[apex]], mi["blade"], caps=(True, False))
    gp = P["guard"]
    yc = (gp["y0"] + gp["y1"]) / 2 + shift
    if gp.get("style", "bar") == "curled":
        loft(bm, curled_guard_rings(gp, yc), mi["guard"], smooth=True)
    else:
        rr = [chamfer_ring_z(z, hx, hy, yc, min(gp["chamfer"], hx * 0.5)) for z, hx, hy in gp["profile"]]
        loft(bm, rr, mi["guard"])
    ys = [g["y0"] + dy + shift for dy, _ in g["profile"]]
    gr = [oval(lathe_ring_y(r, y, g["sides"], 22.5), g["xscale"]) for (dy, r), y in zip(g["profile"], ys)]
    loft(bm, gr, mi["grip"], smooth=True)
    pm = P["pommel"]
    if pm["kind"] == "disc":
        loft(bm, [[v + Vector((0, shift, 0)) for v in r] for r in disc_rings(pm["y0"], pm["y1"], pm["radius"], pm["sides"])],
             mi["pommel"])
    elif pm["kind"] == "leaf":  # lathe profile ((y, r), ...) from the pommel end (r = 0 -> apex), oval section
        loft(bm, [oval(lathe_ring_y(r, y + shift, pm["sides"], 22.5), pm["xscale"]) if r > 0
                  else [Vector((0.0, y + shift, 0.0))] for y, r in pm["profile"]], mi["pommel"], smooth=True)
    else:
        torus(bm, pm["y0"] + pm["small"] + pm["big"] + shift, pm["big"], pm["small"], pm["nu"], pm["nv"], mi["pommel"])
        nk = pm["neck"]  # short lathe neck joining the ring to the grip
        loft(bm, [oval(lathe_ring_y(r, y + shift, 8, 22.5), 0.9) if r > 0 else [Vector((0.0, y + shift, 0.0))]
                  for y, r in nk], mi["pommel"], smooth=True)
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


def length_gate(P, ms):
    return abs(ms["lengthStuds"] - P["lengthTargetStuds"]) <= 0.05


def named_points(P, shift):
    g = P["grip"]
    return {"grip": Vector(), "tip": Vector((0.0, P["blade"]["tip"] + shift, 0.0)),
            "pommelEnd": Vector((0.0, shift, 0.0)),
            "guardCentre": Vector((0.0, (P["guard"]["y0"] + P["guard"]["y1"]) / 2 + shift, 0.0)),
            "gripLowEnd": Vector((0.0, g["y0"] + shift, 0.0)), "gripHighEnd": Vector((0.0, g["y1"] + shift, 0.0))}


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
    cys = []
    for p in me.polygons:
        name = mats[p.material_index]
        if not WL.MATERIALS[name]["flat"]:
            continue
        pts = [me.vertices[i].co.copy() for i in p.vertices]
        c = sum(pts, Vector()) / 3
        dmin = min(BW._seg_dist(c, a, b) for a, b in creases)
        if dmin >= 2.5 * bevels[name]:
            flat[name] = flat.get(name, 0) + 1
            cys.append(c.y)
    convex = 0
    for k, fs in edge_faces.items():
        if len(fs) != 2:
            continue
        f, gq = me.polygons[fs[0]], me.polygons[fs[1]]
        if not f.use_smooth and f.normal.angle(gq.normal) >= math.radians(25):
            convex += 1
    return {"flatCandidateTriangles": flat, "flatCandidatesTotal": sum(flat.values()),
            "flatCandidateCentroidY": [round(min(cys), 4), round(max(cys), 4)] if cys else None, "_cys": cys,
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


def export_fbx(P, out_blend, handoff, shift):
    aid = P["id"]
    mats = P["mats"]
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
    bp = P["blade"]
    cys = counts.pop("_cys")
    fu = bp.get("fuller")
    if fu:  # build Y of the groove zone (grip origin frame)
        lo = bp["y0"] + fu["y0"] + shift
        hi = bp["y0"] + fu["y1"] + fu["ramp"] + shift
        counts["flatCandidatesInsideFullerZone"] = sum(1 for y in cys if lo <= y <= hi)
        counts["fullerZoneBuildY"] = [round(lo, 4), round(hi, 4)]
    wmax = max(w for _, w in bp["half"])
    bwmin = bp["bevelFrac"] * min(w for _, w in bp["half"]) if bp["section"] == "hex" else None
    print("MESH_ONLY " + json.dumps({
        "id": P["id"], "triangles": tris, "measure": ms, "lengthGateOk": length_gate(P, ms),
        "uvIslands": uv.get("islands", uv.get("islandCount")),
        "uvKeys": sorted(uv.keys()), "uvSummary": {k: uv[k] for k in uv if k in (
            "loopsOutside0to1", "overlappingTrianglePairs", "degenerateUvTriangles", "texelDensityPxPerM")},
        "meshSha256": EW.mesh_hash(me), "nodeBevels": bevels, "bladeHalfWidthMaxM": wmax,
        "hexMinBevelFaceM": bwmin, **counts}, indent=1))
    if counts["flatCandidatesTotal"] == 0:
        raise SystemExit("STOP: zero flat candidates (weapon_bake_lib.py:444 would fail)")
    if not length_gate(P, ms):
        raise SystemExit("STOP: length outside the +/-0.05 stud gate")
    print("MESH_ONLY_OK " + P["id"])


def run(P, param_rel, args, others):
    aid = P["id"]
    pp = paths(aid)
    gen_sha = sha_of(SELF_REL)
    lib_sha = sha_of("tools/gen/weapon_bake_lib.py")
    param_sha = sha_of(param_rel)
    out_blend, spec_out = EW.inside_repo(pp["blend"]), EW.inside_repo(pp["spec"])
    tex_dir, preview_dir, handoff = (EW.inside_repo(pp[k]) for k in ("tex", "prev", "handoff"))
    missing = [p for p in PROTECTED if not (REPO / p).exists()]
    if missing:  # 24.1: the static list must exist (no silent drop)
        raise SystemExit(f"missing protected paths: {missing}")
    if pp["blend"] in PROTECTED or pp["spec"] in PROTECTED:  # 24.3: refuse BEFORE --force deletes anything
        raise SystemExit(f"refusing: {aid} outputs are in the protected list (ASSET_ID copied from an accepted sword?)")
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
    for o in others:  # other v2 swords: param file must exist (it was globbed); their outputs are optional (E02 draft)
        protected.append(f"{PARAM_DIR}/{o}.py")
        for p in (f"assets/source/{o_id(o)}.blend", f"assets/specs/{o_id(o)}.json"):
            if (REPO / p).exists():
                protected.append(p)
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
                                                    ("three-quarter-minus-x", (-1.0, -1.0, 0.8))))
    view_names = [p.stem for p in previews if not p.stem.startswith("icon-")]
    sheet = contact_sheet(preview_dir, view_names, "contact-sheet.png")
    fbx = export_fbx(P, out_blend, handoff, -origin_y(P))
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
    print("SWORD_REPORT " + json.dumps(report, indent=2))
    write_spec(P, spec_out, report, gen_sha, lib_sha, param_sha, param_rel, args.single_bake)
    print(f"SPEC {WL.rel(spec_out)}")
    failed = [k for k, v in checks.items() if not v["pass"]]
    uvr = build["uv"]
    if uvr["loopsOutside0to1"] or uvr["overlappingTrianglePairs"] or uvr["degenerateUvTriangles"]:
        failed.append("uv")
    if changed:
        failed.append(f"protected files changed: {changed}")
    if sha_of(SELF_REL) != gen_sha or sha_of(param_rel) != param_sha:
        failed.append("generator or param file changed during the run")
    for k in ("vertexColour", "textured"):
        if not fbx[k]["check"]["pass"]:
            failed.append(f"fbx {k}: {fbx[k]['check']['errors']}")
    for n, m in medians.items():
        if WL.MATERIALS[n]["metalness"] == 1.0 and "steel" in n and m["medianGray"] > 140:
            failed.append(f"steel albedo median {m['medianGray']} > 140 ({n})")
    if failed:
        raise SystemExit(f"ASSERTIONS FAILED: {failed} (outputs kept for review)")
    print("SWORD_OK " + aid)


def o_id(name):
    txt = (REPO / PARAM_DIR / f"{name}.py").read_text(encoding="utf-8")
    for line in txt.splitlines():
        if line.startswith("ASSET_ID"):
            return line.split("=", 1)[1].strip().strip('"')
    raise SystemExit(f"no ASSET_ID line in {name}")


def write_spec(P, path, rep, gen_sha, lib_sha, param_sha, param_rel, draft=False):
    aid = P["id"]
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
    spec = {
        "id": aid, "kind": "WEAPON", "name": f"{P['name']} v3", "category": "weapon",
        "arsenalId": P["arsenalId"], "arsenalLengthStuds": P["lengthTargetStuds"],
        "itemId": P["itemId"], "weaponType": P["weaponType"], "lengthStuds": b["measure"]["lengthStuds"],
        "hands": P["hands"], "gripOffsetStuds": pr["relativeToBboxCentre"]["grip"]["studs"],
        "edge": P["edge"], "wearOverlay": P["wearOverlay"],
        "agreedKeysNote": "itemId, weaponType, lengthStuds, hands (one|two|oneAndHalf), gripOffsetStuds, edge ('+Y'|'-Y', "
                          "rendered frame; '-Y' = neutral for a double-edged blade), wearOverlay: key names from a message "
                          "of the combat-animation session; NO repo evidence yet. Values are UNVERIFIED: lengthStuds is "
                          "measure() of the built mesh (gate +/-0.05 vs the arsenal target), gripOffsetStuds is the frames() "
                          "prediction (informational, importer-centred rendered frame), hands/edge/wearOverlay are design "
                          "intent; nothing is Studio-measured",
        "length": {"studs": b["measure"]["lengthStuds"], "metres": b["measure"]["lengthM"],
                   "source": "measure() of the built mesh, not typed", "targetStuds": P["lengthTargetStuds"],
                   "toleranceStuds": 0.05},
        "status": ("DRAFT (single-bake iteration; not final) - " if draft else "wip - ")
        + "model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + local bake + local FBX exports; no Studio import, no upload, no src/ edits",
        "gearSourceId": None, "gearIdNote": "no GEAR id assigned (none invented)",
        "source": rep["blend"], "sourceSha256": rep["blendSha256"], "generator": SELF_REL,
        "generatorSha256": gen_sha, "paramFile": param_rel, "paramFileSha256": param_sha,
        "weaponBakeLibSha256": lib_sha, "qa": b["qa"],
        "sharedModule": "tools/gen/weapon_bake_lib.py (not edited; sword materials are registered by the "
                        "param file via the generator, recipes derived from the library steel/iron/hide recipes and scaled)",
        "license": EW.LICENSE,
        "provenance": "procedural, own design; no concept-board pixels (concept boards not read, rule LS-5)",
        "libraryReference": "none (rebuilt from scratch; proportions from docs/WEAPON-ARSENAL.md)",
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {EW.MISE_BLENDER_PIN}",
        "origin": "grip (build convention: middle of the lead-hand grip at the Blender origin)",
        "triangles": b["triangles"], "maxTriangles": MAX_TRIS,
        "triangleCapNote": "3000: weapon budget per AMENDMENTS 5 (owner to confirm)",
        "meshSha256": b["meshSha256"], "geometryDeterministic": b["geometryDeterministic"],
        "materialNames": list(mats), "metalness": WL.metalness_table(mats),
        "metalnessNote": "steel/iron/brass 1, leather 0 (binary map)",
        "albedoMedians": rep["albedoMedians"],
        "albedoNote": "sampled median of the baked colour map per material (centroid + 3 interior points per triangle); "
                      "steel median <= 140 enforced. UNVERIFIED: dark albedo at metalness 1 in Roblox",
        "roughness": {m: WL.MATERIALS[m]["recipe"]["rough"] for m in mats},
        "scaling": {
            "bladeSection": P["blade"]["section"], "bladeParams": P["blade"],
            "nodeBevelRadiusM": WL.bevel_table(mats),
            "nodeBevelRule": "~0.0022-0.0025 m on metal; blade face width >= 8x bevel (weapon_bake_lib.py:360 / flat-texel)",
            "recipeScaleK": P["recipeScaleK"],
            "recipeScaleNote": "metre-absolute recipe radii x k; noise/hammer/grain frequencies / k"},
        "measure": b["measure"], "uv": b["uv"], "normalMapConvention": "OpenGL",
        "normalMapCheck": rep["checks"]["openGlSignTest"] | {"flatTexel": rep["checks"]["flatNormalTexels"]},
        "metalnessCheck": rep["checks"]["metalness"],
        "bake": {"engine": "Cycles", "device": "CPU", "samples": BW.BAKE_SAMPLES, "seed": BW.BAKE_SEED, "adaptiveSampling": False,
                 "denoise": False, "threads": BW.BAKE_THREADS, "margin": BW.BAKE_MARGIN,
                 "recipe": "weapon_bake_lib.build_material with the sword recipes (scratches/edge wear/AO; no emission)",
                 "noGlow": "no emissive/neon: baked colour only"},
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
            "edgeAxisNote": "symmetric about the guard axis: 'edge on raw +Y' assert disabled (check_edge_y=False); "
                            "tip assert and bbox prediction stay active",
            "gripOffsetPredictedRenderedStuds": pr["relativeToBboxCentre"]["grip"]["studs"],
            "gripFromPommelEndFraction": round(origin_y(P) / P["total"], 3),
            "gripNote": "informational prediction from frames() (importer centres the part on its bbox), no gate; the melee "
                        "session's data is UNVERIFIED against this model"},
        "exportedCoordinates": fr["exported"],
        "predictedRenderedCoordinates": fr["predictedRendered"] | {"note": "prediction only"},
        "exports": {"vertexColourFbx": rep["fbx"]["vertexColour"], "texturedFbx": rep["fbx"]["textured"],
                    "baseColoursLinear": rep["fbx"]["baseColoursLinear"], "buildPoints": rep["fbx"]["buildPoints"],
                    "tracked": False, "texturedNote": "one material slot, no colour layer, UVMap only"},
        "previews": {"paths": rep["previews"], "contactSheet": rep["previews"][-1],
                     "renderer": "Eevee (local preview only, not Roblox rendering)", "tracked": False},
        "icon": {"pose": P["icon"], "script": "tools/gen/render_weapon_icon.py",
                 "outputDir": f"assets/previews/icons/{aid}", "tracked": False, "uploaded": False},
        "testStatus": P["testStatus"],
        "notVerified": ["Studio import / rendering of either FBX (orientation, scale, pivot, grip)",
                        "SurfaceAppearance look of the maps in Roblox", "ViewportFrame icon look", "melee grip fit"],
        "notDone": ["upload", "Studio", "SurfaceAppearance setup", "src/ or Grip data", "item template"],
        "droppedOrNotModelled": P["droppedOrNotModelled"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_sword_set_v2.py --")
    ap.add_argument("--sword", required=True, help="param file name in tools/gen/sword_params_v2 (one sword per process)")
    ap.add_argument("--mesh-only", action="store_true", help="build the mesh, print counts, write nothing")
    ap.add_argument("--force", action="store_true", help="delete earlier outputs of this sword first")
    ap.add_argument("--single-bake", action="store_true", help="tuning only: skip the second bake")
    args = ap.parse_args(argv)
    P, param_rel = load_param(args.sword)
    others = sorted(p.stem for p in (REPO / PARAM_DIR).glob("*.py") if p.stem != args.sword and not p.stem.startswith("_"))
    if args.mesh_only:
        mesh_only(P)
    else:
        run(P, param_rel, args, others)


if __name__ == "__main__":
    main()
