"""Shared infrastructure for the Greenvale hero-slice generators (landmarks and scatter).

Executed by Blender's bundled Python only. Builds on the frozen tools/gen/common.py API and
does not change it.

Scale decision (recorded in every spec): geometry is authored in metres (so the existing
bevel/QA helpers apply) and the whole asset is then scaled by 1/0.28 before the .blend is saved,
so 1 Blender unit = 1 Roblox stud = 0.28 m. The scene unit scale is set to 0.28 accordingly.
The GLB therefore carries stud-sized numbers; ASSUMPTION (unverified in Studio): the importer is set to read 1 file unit as 1 stud (no metre
conversion). The older ENV kit (docs/ENVIRONMENT-SLICE-CATALOG.md) uses metre FBX with Mesh Scale Unit = Meter;
if a GLB is imported as metres these assets arrive 3.57x too large. See docs/GREENVALE-HERO-KIT.md.

One asset id = one .blend (tools/assets.mjs prepare needs that) = one ROOT with module
objects (MOD ...). Collision proxies and LOD1/LOD2 meshes live in sibling collections and are
hidden from render, so `assets prepare` exports and renders only the visual LOD0 meshes.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
STUD = C.STUD
MOD = C.MODULE            # 4.48 m = 16 studs
K = 1.0 / STUD            # metres -> studs
MAX_PER_ASSET_MATERIALS = 10
MAX_PER_MODULE_MATERIALS = 6
STREAM_LIMIT_STUDS = 64.0
C.MAX_MATERIALS = MAX_PER_ASSET_MATERIALS   # shared palette: up to 10 per assembled asset, 6 per module


def G(key):
    return C.pmat("greenvale", key)


def X(name, color, rough=0.8):
    return C.material(f"Greenvale | {name}", color, rough)


def bx(a, name, size, mat, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.0, segments=1):
    """Box with the bevel clamped to the part size."""
    bevel = min(bevel, 0.3 * min(size))
    return C.box(a, name, size, mat, loc, rot, bevel=bevel if bevel > 0.004 else 0.0, segments=segments)


def tri_count(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    eo = obj.evaluated_get(dg)
    me = eo.to_mesh()
    me.calc_loop_triangles()
    n = len(me.loop_triangles)
    eo.to_mesh_clear()
    return n


def bounds(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    lo = Vector([min(p[i] for p in pts) for i in range(3)])
    hi = Vector([max(p[i] for p in pts) for i in range(3)])
    return lo, hi


class Build:
    """One asset id: a fresh scene, the asset, its modules, collision proxies and LODs."""

    def __init__(self, asset_id, name, max_tris, props=None, xy_tol=None):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.id = asset_id
        self.name = name
        self.lib = C.new_library()
        p = {"eldoria_world": "greenvale", "provenance": "procedural",
             "eldoria_seed": "fixed random.Random seeds and explicit seed arguments in the generator (no asset_rng)",
             "unit_scale": "1 Blender unit = 1 stud = 0.28 m (scene unit scale 0.28); authored in metres, scaled on save (assumes the Studio import reads 1 unit as 1 stud; unverified)",
             "roblox_import": "GLB at stud scale; importer unit setting must read 1 unit = 1 stud (unverified); static, anchored; use the collision proxies"}
        if xy_tol is not None:
            p["eldoria_xy_tol"] = float(xy_tol)
        p.update(props or {})
        self.a = C.begin_asset(self.lib, asset_id, name, max_tris=max_tris, props=p)
        self.modules = []
        self.col_coll = None
        self.collision = []     # dicts: name, obj, module
        self.lods = {}          # level -> (collection, Asset)

    # ---------------------------------------------------------------- modules
    def new_parts(self):
        return set(self.a.objects)

    def parts_since(self, mark):
        return [o for o in self.a.objects if o not in mark]

    def module(self, name, parts, cell_origin, cell_size, role="structure", note=""):
        """Merge parts into one MOD object. cell_origin: grid-cell minimum corner (m, ROOT space) used as
        the object pivot (forward-most lower corner, front = -Y). cell_size: (nx, ny, nz) in modules."""
        parts = [p for p in parts if p.type == "MESH"]
        obj = C.join(self.a, parts, f"MOD {name}") if len(parts) > 1 else parts[0]
        obj.name = obj.data.name = f"{self.a.name} | MOD {name}"
        piv = Vector(cell_origin)
        obj.data.transform(Matrix.Translation(-piv))
        obj.location = piv
        obj["eldoria_module"] = name
        obj["eldoria_role"] = role
        obj["eldoria_cell_origin_m"] = list(cell_origin)
        obj["eldoria_cell_modules"] = list(cell_size)
        self.modules.append({"name": name, "obj": obj, "role": role, "note": note,
                             "cell_origin_m": [round(c, 4) for c in cell_origin],
                             "cell_modules": list(cell_size)})
        return obj

    # ---------------------------------------------------------------- collision
    def _col(self):
        if self.col_coll is None:
            self.col_coll = bpy.data.collections.new(f"{self.id} | collision")
            bpy.context.scene.collection.children.link(self.col_coll)
        return self.col_coll

    def _add_col(self, name, bm, module, fidelity):
        me = bpy.data.meshes.new(f"COL {name}")
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new(f"COL {name}", me)
        self._col().objects.link(o)
        o.hide_render = True
        o.display_type = "WIRE"
        o["eldoria_collision_for"] = module
        o["eldoria_collision_fidelity"] = fidelity
        self.collision.append({"name": o.name, "obj": o, "module": module, "fidelity": fidelity})
        return o

    def col_box(self, name, size, loc, module, rot=(0, 0, 0)):
        bm = C.bm_box(size)
        bmesh.ops.transform(bm, matrix=C.xform(loc, rot), verts=bm.verts)
        return self._add_col(name, bm, module, "Box")

    def col_hull(self, name, points, module):
        bm = bmesh.new()
        vs = [bm.verts.new(p) for p in points]
        res = bmesh.ops.convex_hull(bm, input=vs)
        inner = res.get("geom_interior", [])
        if inner:
            bmesh.ops.delete(bm, geom=inner, context="VERTS")
        bmesh.ops.triangulate(bm, faces=bm.faces)
        return self._add_col(name, bm, module, "Hull")

    def col_slab(self, name, outline, thickness, axis, loc, module):
        bm = C.bm_slab(outline, thickness, axis)
        bmesh.ops.transform(bm, matrix=C.xform(loc), verts=bm.verts)
        return self._add_col(name, bm, module, "Hull")

    # ---------------------------------------------------------------- LOD
    def lod_asset(self, level):
        coll = bpy.data.collections.new(f"{self.id} | LOD{level}")
        bpy.context.scene.collection.children.link(coll)
        a = C.Asset(self.id, self.name, "ENV", coll, self.a.root, "ground", 99999, 0, True)
        self.lods[level] = (coll, a)
        return a

    # ---------------------------------------------------------------- stats
    def module_stats(self):
        out = []
        for m in self.modules:
            o = m["obj"]
            lo, hi = bounds([o])
            mats = [s.material.name for s in o.material_slots if s.material]
            out.append({"name": m["name"], "role": m["role"], "triangles": tri_count(o),
                        "extent_m": [round(v, 3) for v in (hi - lo)], "materials": mats,
                        "cell_origin_m": m["cell_origin_m"], "cell_modules": m["cell_modules"], "note": m["note"]})
        return out


def mesh_health(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.transform(obj.matrix_world)
    st = C._mesh_stats(bm)
    bm.free()
    return st


def to_studs():
    """Scale every mesh in the file by 1/0.28 (uniform, positive) and set the scene unit scale."""
    seen = set()
    for o in bpy.data.objects:
        if o.type == "MESH":
            if o.data.as_pointer() not in seen:
                seen.add(o.data.as_pointer())
                o.data.transform(Matrix.Scale(K, 4))
            o.location = o.location * K
        elif o.type == "EMPTY":
            o.empty_display_size *= K
            for key in ("eldoria_ground_embed", "eldoria_xy_tol"):
                if key in o:
                    o[key] = float(o[key]) * K
            o.location = o.location * K
    u = bpy.context.scene.unit_settings
    u.system = "METRIC"
    u.scale_length = STUD
    u.length_unit = "METERS"
    bpy.context.view_layer.update()


def export_glb(path, objs, materials=True):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_viewport = False
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_apply=False,
                              export_materials="EXPORT" if materials else "NONE", export_yup=True)
    bpy.ops.object.select_all(action="DESELECT")
    return path


def make_workbench_preview(coll, outdir):
    return C.render_views(coll, outdir)


def lod_strip_preview(b, outdir):
    """Render LOD0..n side by side (front three-quarter, orthographic Workbench) in a temporary scene."""
    levels = [(0, b.a.collection)] + [(n, c) for n, (c, _a) in sorted(b.lods.items())]
    if len(levels) < 2:
        return []
    scene = bpy.data.scenes.new("QA | lods")
    world = bpy.data.worlds.new("QA | lodworld")
    cam_data = bpy.data.cameras.new("QA | lodcam")
    cam = bpy.data.objects.new("QA | lodcam", cam_data)
    tmp = []
    try:
        world.color = (0.2, 0.21, 0.23)
        scene.world = world
        scene.collection.objects.link(cam)
        scene.camera = cam
        xoff, boxes = 0.0, []
        for n, coll in levels:
            objs = [o for o in coll.all_objects if o.type == "MESH"]
            lo, hi = bounds(objs)
            w = hi.x - lo.x
            for o in objs:
                d = bpy.data.objects.new(f"{o.name}.lodview", o.data)
                d.matrix_world = Matrix.Translation((xoff - lo.x, 0, 0)) @ o.matrix_world
                scene.collection.objects.link(d)
                tmp.append(d)
            boxes.append((xoff - lo.x + lo.x, hi.z))
            xoff += w * 1.25 + 0.5
        pts = [o.matrix_world @ Vector(c) for o in tmp for c in o.bound_box]
        lo = Vector([min(p[i] for p in pts) for i in range(3)])
        hi = Vector([max(p[i] for p in pts) for i in range(3)])
        center = (lo + hi) / 2
        r = scene.render
        r.engine = "BLENDER_WORKBENCH"
        r.resolution_x, r.resolution_y = 1400, 640
        r.image_settings.file_format = "PNG"
        scene.view_settings.view_transform = "Standard"
        sh = scene.display.shading
        sh.light, sh.color_type, sh.show_cavity, sh.show_shadows = "STUDIO", "MATERIAL", True, False
        cam_data.type = "ORTHO"
        d = Vector((0.0, -1.0, 0.0)).normalized()
        q = (-d).to_track_quat("-Z", "Y")
        cam_data.ortho_scale = max((hi.x - lo.x) * 1.08, (hi.z - lo.z) * 1.08 * 1400 / 640)
        cam.location = center + d * 60
        cam.rotation_euler = q.to_euler()
        path = Path(outdir) / "lods.png"
        path.parent.mkdir(parents=True, exist_ok=True)
        r.filepath = str(path)
        bpy.ops.render.render(write_still=True, scene=scene.name)
        return [path]
    finally:
        scene.render.filepath = "//"
        bpy.data.scenes.remove(scene)
        for d in tmp:
            bpy.data.objects.remove(d)
        bpy.data.objects.remove(cam)
        bpy.data.cameras.remove(cam_data)
        bpy.data.worlds.remove(world)


TRIM_IDS = {"env-greenvale-willowmill", "env-greenvale-kingsbridge", "env-greenvale-sunken-abbey",
            "env-greenvale-oak-a", "env-greenvale-oak-b", "env-greenvale-rock-a", "env-greenvale-rock-b",
            "env-greenvale-rock-c", "env-greenvale-rock-d", "env-greenvale-rock-e",
            "env-greenvale-fence-wood", "env-greenvale-fern", "env-greenvale-rock-f", "env-greenvale-rock-g",
            "env-greenvale-stump", "env-greenvale-log", "env-greenvale-wall-ruin", "env-greenvale-fence-rail", "env-greenvale-fence-broken",
            "env-greenvale-bush", "env-greenvale-abbey-crypt", "env-greenvale-abbey-roof"}


def apply_trim_sheet(b):
    """Texture convention (docs/TRIM-SHEET-CONVENTION.md): replace the flat palette materials of the visual
    meshes (LOD0 and each LOD collection) by the one shared trim-sheet material, with UVs, moss switching
    and vertex-colour AO/wear. Runs in metres, before QA and the stud scaling."""
    import gv_trim
    rep = {}
    groups = {"lod0": [o for o in b.a.collection.objects if o.type == "MESH"]}
    for n, (coll, _la) in sorted(b.lods.items()):
        groups[f"lod{n}"] = [o for o in coll.all_objects if o.type == "MESH"]
    for name, objs in groups.items():
        rep[name] = {}
        gv_trim.process_objects(objs, b.id, rep[name])
    return rep


def split_trim_sheet(b):
    """After QA: move stone-sheet faces into sibling objects so every mesh keeps one material (see gv_trim.split_by_sheet)."""
    import gv_trim
    groups = {"lod0": [o for o in b.a.collection.objects if o.type == "MESH"]}
    for n, (coll, _la) in sorted(b.lods.items()):
        groups[f"lod{n}"] = [o for o in coll.all_objects if o.type == "MESH"]
    return {k: gv_trim.split_by_sheet(v) for k, v in groups.items()}


def finalize(b, spec_extra, previews=True, replace=False, trim=None):
    """QA (metres), module/LOD stats, previews, stud scale, save .blend, export collision/LOD GLBs,
    write the asset spec and the build report. Returns the report dict."""
    a = b.a
    if trim is None:
        trim = b.id in TRIM_IDS
    trim_report = apply_trim_sheet(b) if trim else None
    blend = REPO / "assets/source" / f"{b.id}.blend"
    if blend.exists() and not replace:
        raise SystemExit(f"refusing to overwrite {blend} (use --replace for a deliberate rebuild of this id)")
    # centre-less QA: ROOT is the grid corner, so origin rule is waived via eldoria_xy_tol on the ROOT
    qa = C.check_asset(a.collection)
    mods = b.module_stats()
    issues = list(qa["issues"])
    for m in mods:
        if len(set(m["materials"])) > MAX_PER_MODULE_MATERIALS:
            issues.append(f"module {m['name']}: {len(set(m['materials']))} materials > {MAX_PER_MODULE_MATERIALS}")
        big = max(m["extent_m"][0], m["extent_m"][1], m["extent_m"][2]) / STUD
        if big >= STREAM_LIMIT_STUDS:
            issues.append(f"module {m['name']}: extent {big:.1f} studs >= {STREAM_LIMIT_STUDS}")
    # budgets come from the documented rules (common.BUDGETS: module 1500, hero 3000), declared per builder
    # before measuring; modular landmarks get hero budget per module, single-mesh scatter its declared cap
    if len(mods) > 1:
        budget_mesh = C.BUDGETS["hero"][1]
        budget_total = budget_mesh * len(mods)
        budget_basis = f"hero budget {budget_mesh} per module x {len(mods)} modules (docs/WORLD-DESIGN.md)"
    else:
        budget_mesh = budget_total = spec_extra["max_triangles"]
        budget_basis = "per-asset cap declared in the generator before measuring"
    for m in mods:
        if m["triangles"] > C.BUDGETS["hero"][1]:
            issues.append(f"module {m['name']}: {m['triangles']} tris > {C.BUDGETS['hero'][1]}")
    lod_stats = {}
    for n, (coll, _la) in sorted(b.lods.items()):
        objs = [o for o in coll.all_objects if o.type == "MESH"]
        t = sum(tri_count(o) for o in objs)
        lo, hi = bounds(objs)
        health = [mesh_health(o) for o in objs]
        bad = {k: sum(h[k] for h in health) for k in ("ngons", "nonmanifold", "inconsistent", "flipped", "degenerate")}
        bad["open"] = sum(h["open"] for h in health)
        if any(bad.values()):
            issues.append(f"LOD{n}: {bad}")
        lod_stats[n] = {"triangles": t, "extent_m": [round(v, 3) for v in (hi - lo)]}
    if issues:
        print("QA ISSUES", b.id, issues)
        raise SystemExit(f"QA failed for {b.id}: {issues}")
    lo, hi = bounds([o for o in a.collection.objects if o.type == "MESH"])
    dims_m = hi - lo
    col_stats = []
    for c in b.collision:
        me = c["obj"].data
        me.calc_loop_triangles()
        col_stats.append({"name": c["name"], "module": c["module"], "fidelity": c["fidelity"],
                          "triangles": len(me.loop_triangles)})
    if previews:
        wb = REPO / "assets/previews" / b.id / "workbench"
        make_workbench_preview(a.collection, wb)
        if b.lods:
            lod_strip_preview(b, wb)
    to_studs()
    # keep the QA honest after scaling (stud space)
    qa2 = C.check_asset(a.collection)
    if not qa2["ok"]:
        raise SystemExit(f"QA after stud scaling failed for {b.id}: {qa2['issues']}")
    # last step before saving: the split boundary is an open edge by construction, so it must follow both QA runs
    split_report = split_trim_sheet(b) if trim else None
    blend.parent.mkdir(parents=True, exist_ok=True)
    if blend.exists():
        blend.unlink()
    C.save_blend(blend)
    for im in bpy.data.images:          # in-memory only (the .blend is already saved): absolute path for the LOD exports
        if im.source == "FILE" and im.filepath.startswith("//"):
            im.filepath = str((blend.parent / im.filepath[2:]).resolve())
            im.reload()
    hits = C.scan_blend_for_absolute_paths(blend)
    if hits:
        print("WARNING absolute paths in .blend:", hits)
    exports = []
    exp_dir = REPO / "assets/export"
    if b.collision:
        p = export_glb(exp_dir / f"{b.id}-collision.glb", [c["obj"] for c in b.collision], materials=False)
        exports.append(p.name)
    for n, (coll, _la) in sorted(b.lods.items()):
        objs = [o for o in coll.all_objects if o.type == "MESH"]
        p = export_glb(exp_dir / f"{b.id}-lod{n}.glb", objs)
        exports.append(p.name)
    studs = [round(v * K, 3) for v in dims_m]
    report = {
        "id": b.id, "generator": spec_extra.get("generator"), "blend": f"assets/source/{b.id}.blend",
        "triangles_lod0": qa["tris"], "modules": mods, "lods": lod_stats, "collision": col_stats,
        "dimensions_m": [round(v, 3) for v in dims_m], "dimensions_studs": studs,
        "materials": qa["materials"], "extra_exports": exports,
        "qa": {k: qa[k] for k in ("ngons", "nonmanifold", "open", "inconsistent", "flipped", "degenerate")},
    }
    spec = {
        "id": b.id,
        "category": "environment",
        "description": spec_extra["description"],
        "maxTriangles": budget_total,
        "maxTrianglesPerMesh": budget_mesh,
        "budgetBasis": budget_basis,
        "dimensions": studs,
        "units": "studs (1 Blender unit = 1 stud = 0.28 m; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer must read 1 file unit as 1 stud; if it reads glTF as metres the asset arrives 3.57x too large. The older ENV kit uses metre FBX with Mesh Scale Unit = Meter (docs/ENVIRONMENT-SLICE-CATALOG.md): two conventions coexist until Studio import settles one.",
        "scale": {"authoredIn": "metres", "scaledByOnSave": round(K, 6), "sceneUnitScale": STUD},
        "pivot": spec_extra["pivot"],
        "front": "-Y in Blender (+Z in glTF); static geometry, no animation, anchored",
        "streaming": f"every module extent < {int(STREAM_LIMIT_STUDS)} studs (checked at generation)",
        "modules": [{k: m[k] for k in ("name", "role", "triangles", "cell_origin_m", "cell_modules", "materials", "note")}
                    | {"extentStuds": [round(v * K, 2) for v in m["extent_m"]]} for m in mods],
        "lods": {f"lod{n}": {"triangles": s["triangles"], "export": f"assets/export/{b.id}-lod{n}.glb"}
                 for n, s in lod_stats.items()},
        "collision": {"export": f"assets/export/{b.id}-collision.glb" if b.collision else None,
                      "proxies": col_stats,
                      "note": "separate hidden convex/box proxies; set MeshPart.CollisionFidelity Box or Hull, "
                              "never Default on large modules; CanQuery/CastShadow per docs/GREENVALE-HERO-KIT.md"},
        "materials": qa["materials"],
        "textures": ({
            "convention": "docs/TRIM-SHEET-CONVENTION.md",
            "sheet": "greenvale-trim (1024x1024, 4x4 cells of 256 px, 240 px periodic core + 8 px wrapped gutter)"
                     + (" + greenvale-stone-trim (same layout; masonry/brick/slate cells; own material on a sibling object)"
                        if trim_report["lod0"].get("stone_sheet_faces") else ""),
            "files": ["assets/textures/greenvale/greenvale-trim-albedo.png",
                      "assets/textures/greenvale/greenvale-trim-normal.png",
                      "assets/textures/greenvale/greenvale-trim-roughness.png"]
                     + ([f"assets/textures/greenvale/greenvale-stone-trim-{k}.png" for k in ("albedo", "normal", "roughness")]
                        if trim_report["lod0"].get("stone_sheet_faces") else []),
            "stoneSheetFaces": {k: v.get("stone_sheet_faces", 0) for k, v in trim_report.items()},
            "splitObjects": split_report,
            "uvPeriodStuds": __import__("gv_trim").PERIOD_STUDS, "texelsPerStud": round(__import__("gv_trim").CORE / __import__("gv_trim").PERIOD_STUDS, 1),
            "vertexColour": "Col: ambient occlusion x grime/edge wear (point domain, linear)",
            "mossSwitchedFaces": {k: v["moss_switched"] for k, v in trim_report.items()},
            "provenance": "procedural: generated by tools/gen/gv_trim.py from fixed seeds (numpy FFT noise, Voronoi, "
                          "analytic patterns); no photo, scan, external image, generative service, concept board or "
                          "Eldoria Design Pack content was read or derived",
            "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
            "studioStatus": "not uploaded; SurfaceAppearance not created; vertex-colour use in Studio unverified",
        } if trim_report else None),
        "source": f"assets/source/{b.id}.blend",
        "generator": spec_extra["generator"],
        "provenance": "procedural (generated from code; no third-party meshes or textures; concept boards used "
                      "as private style reference only, nothing copied, traced or embedded)",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed "
                   "(see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "reuseDecision": "built on tools/gen/common.py (reuse); no external asset or dependency added",
        "approval": "candidate - not imported, not uploaded, not checked in Roblox Studio",
        "notes": spec_extra.get("notes", ""),
    }
    sp = REPO / "assets/specs" / f"{b.id}.json"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    rp = REPO / "assets/reports" / f"{b.id}.build.json"
    rp.parent.mkdir(parents=True, exist_ok=True)
    rp.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"BUILT {b.id}: LOD0 {qa['tris']} tris, modules " +
          ", ".join(f"{m['name']}={m['triangles']}" for m in mods) +
          (", LODs " + ", ".join(f"L{n}={s['triangles']}" for n, s in lod_stats.items()) if lod_stats else "") +
          f", dims studs {studs}")
    return report
