"""Export ONE weapon of the environment library as a single-asset .blend plus a
vertex-coloured FBX for a local Roblox Studio import test (no upload).

Runs inside Blender's bundled Python only:

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/export_weapon.py -- \
      --asset-id eldoria-weapon-longsword-v1 \
      --out-blend assets/source/eldoria-weapon-longsword-v1.blend \
      [--spec-out assets/specs/eldoria-weapon-longsword-v1.json] \
      [--source assets/source/eldoria-environment-library-v2.blend] \
      [--collection "WEAPON | Human longsword"] [--gear-id GEAR-001] \
      [--blade-axis -Z|+Y] [--roll 0|180] [--export-dir DIR] [--preview-dir DIR]

  blender ... --python tools/gen/export_weapon.py -- --verify-fbx PATH [--blade-axis -Z]

What it does: appends ONLY the named collection from the library (the library is
read, never saved; its SHA-256 must be unchanged afterwards), moves the ROOT empty
to the origin (= hand grip), joins all meshes into one object "Handle" (materials
kept), applies the blade-axis pre-rotation to the mesh data, saves a new .blend
(refuses to overwrite), renders four Workbench previews and exports the Handle
mesh alone through export_vertex_colors.export(..., bake_space_transform=True).
The written FBX is read back with Blender's io_scene_fbx.parse_fbx and checked.

Coordinates. The FBX export uses axis_forward -Z, axis_up Y, so Blender (x, y, z)
becomes exported (x, z, -y). Default --blade-axis -Z: the blade lies along Blender
+Y before export (exported -Z), the blade width along Blender Z (exported Y) and
the thickness along Blender X (exported X, flat faces +/-X). --roll 0 maps the
library's (x, y, z) to (y, z, x); --roll 180 is the same turned 180 degrees about
the blade. --blade-axis +Y keeps the library orientation (roll 180 = about Z) and
is NOT verified. Nothing here is verified in Roblox Studio.

Note: tools/gen/characters/chars_common.py assumes Roblox = (-x, z, y) for
characters; that is 180 degrees from this weapon convention, so do not share an
orientation helper between characters and weapons.
"""

import argparse
import hashlib
import json
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402
import export_vertex_colors as VC  # noqa: E402

DEFAULT_SOURCE = "assets/source/eldoria-environment-library-v2.blend"
DEFAULT_COLLECTION = "WEAPON | Human longsword"
BLADE_MATERIAL = "Neutral | steel"  # exact name; the gems use 'Greenvale | steel blue'
GEM_MATERIAL = "Greenvale | steel blue"
MISE_BLENDER_PIN = "5.2.5"
LICENSE = ("First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally "
           "reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)")

# Pre-rotations (applied to the mesh data in Blender space, rows = new x, y, z).
PRE_ROTATIONS = {
    ("-Z", 0): ((0, 1, 0), (0, 0, 1), (1, 0, 0)),     # (x, y, z) -> (y, z, x)
    ("-Z", 180): ((0, -1, 0), (0, 0, 1), (-1, 0, 0)),  # (x, y, z) -> (-y, z, -x)
    ("+Y", 0): ((1, 0, 0), (0, 1, 0), (0, 0, 1)),      # library orientation
    ("+Y", 180): ((-1, 0, 0), (0, -1, 0), (0, 0, 1)),  # 180 degrees about the blade (Z)
}
EXPORTED_BLADE = {"-Z": (0, 0, -1), "+Y": (0, 1, 0)}


def to_exported(v):
    """Blender (x, y, z) -> exported FBX/Roblox axes (x, z, -y), metres."""
    return Vector((v[0], v[2], -v[1]))


def r(x, nd=4):
    return round(float(x), nd) + 0.0


def vec(v, nd=4):
    return [r(c, nd) for c in v]


def m_and_studs(v):
    return {"m": vec(v), "studs": vec([c / C.STUD for c in v], 3)}


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def inside_repo(p):
    p = Path(p)
    p = (p if p.is_absolute() else REPO / p).resolve()
    try:
        p.relative_to(REPO)
    except ValueError:
        raise SystemExit(f"refusing to write outside the repository: {p}")
    return p


def tris_of(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


# ---------------------------------------------------------------- FBX read-back
def read_fbx(path):
    """Parse the FBX with Blender's bundled parser; return a plain dict."""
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
    models, geoms = [], []
    for e in objects.elems:
        if e.id == b"Model":
            name = e.props[1].split(b"\x00\x01")[0].decode()
            models.append({"name": name, "type": e.props[2].decode(), "props": props70(e)})
        elif e.id == b"Geometry":
            verts = find(e, b"Vertices")[0].props[0]
            geoms.append({"name": e.props[1].split(b"\x00\x01")[0].decode(), "vertices": list(verts),
                          "color": bool(find(e, b"LayerElementColor")),
                          "materialLayer": bool(find(e, b"LayerElementMaterial"))})
    return {"version": version, "unitScaleFactor": gs.get("UnitScaleFactor", [None])[0],
            "originalUnitScaleFactor": gs.get("OriginalUnitScaleFactor", [None])[0],
            "models": models, "geometries": geoms}


def check_fbx(path, blade_axis, expected_bbox=None):
    """Assertions on the written FBX (raw file data, not a Blender re-import)."""
    info = read_fbx(path)
    models = info["models"]
    if len(models) != 1 or models[0]["name"] != "Handle":
        raise SystemExit(f"FBX must hold exactly one Model 'Handle', got {[m['name'] for m in models]}")
    if len(info["geometries"]) != 1:
        raise SystemExit(f"FBX must hold exactly one Geometry, got {len(info['geometries'])}")
    props = models[0]["props"]
    rot = props.get("Lcl Rotation")
    scl = props.get("Lcl Scaling")
    loc = props.get("Lcl Translation")
    if rot is not None and any(abs(c) > 1e-6 for c in rot):
        raise SystemExit(f"FBX Model 'Handle' has residual Lcl Rotation {rot}")
    geo = info["geometries"][0]
    if not geo["color"]:
        raise SystemExit("FBX Geometry has no LayerElementColor")
    raw = geo["vertices"]
    pts = [(raw[i], raw[i + 1], raw[i + 2]) for i in range(0, len(raw), 3)]
    lo = [min(p[i] for p in pts) for i in range(3)]
    hi = [max(p[i] for p in pts) for i in range(3)]
    # raw values are centimetres (see report: unitScaleFactor); convert to metres
    lo_m, hi_m = [c / 100.0 for c in lo], [c / 100.0 for c in hi]
    if blade_axis == "-Z" and not lo[2] < 0:
        raise SystemExit(f"blade tip not along -Z: raw min z = {lo[2]}")
    if expected_bbox is not None:
        elo, ehi = expected_bbox
        worst = max(max(abs(a - b) for a, b in zip(lo_m, elo)), max(abs(a - b) for a, b in zip(hi_m, ehi)))
        if worst > 1e-4:
            raise SystemExit(f"FBX bbox {lo_m}..{hi_m} differs from predicted {elo}..{ehi} by {worst}")
    digest = hashlib.sha256(json.dumps([round(c, 4) for c in raw]).encode()).hexdigest()
    return {
        "fbxVersion": info["version"],
        "models": [m["name"] for m in models],
        "lclRotation": rot if rot is not None else "absent (= 0,0,0)",
        "lclScaling": scl if scl is not None else "absent (= 1,1,1)",
        "lclTranslation": loc if loc is not None else "absent (= 0,0,0)",
        "unitScaleFactor": info["unitScaleFactor"],
        "originalUnitScaleFactor": info["originalUnitScaleFactor"],
        "layerElementColor": geo["color"],
        "rawVertexCount": len(pts),
        "rawBboxMin": vec(lo, 3), "rawBboxMax": vec(hi, 3),
        "rawUnit": "cm (divide by 100 for m)",
        "bboxMinM": vec(lo_m), "bboxMaxM": vec(hi_m),
        "rawBladeTipZ": r(lo[2], 3) if blade_axis == "-Z" else None,
        "rawVertexSha256": digest,
    }


def verify_fbx(path, blade_axis):
    """Throwaway read-back: raw parse + Blender re-import into an empty scene."""
    raw = check_fbx(path, blade_axis)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=str(path), colors_type="SRGB")
    objs = list(bpy.data.objects)
    meshes = [o for o in objs if o.type == "MESH"]
    pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    lo = [min(p[i] for p in pts) for i in range(3)]
    hi = [max(p[i] for p in pts) for i in range(3)]
    out = {
        "fbx": str(path), "raw": raw,
        "reimport": {
            "objects": len(objs), "meshObjects": [o.name for o in meshes],
            "triangles": sum(tris_of(o.data) for o in meshes),
            "materials": sorted({m.name for o in meshes for m in o.data.materials if m}),
            "colorAttributes": [a.name for o in meshes for a in o.data.color_attributes],
            "bboxMinBlender": vec(lo), "bboxMaxBlender": vec(hi),
            "dimensionsBlender": vec([h - l for l, h in zip(lo, hi)]),
            "note": "Blender re-import converts back to Blender axes (Z up); proves FBX space only",
        },
    }
    print("WEAPON_VERIFY " + json.dumps(out, indent=2))


# ---------------------------------------------------------------- build
def append_collection(source, name):
    with bpy.data.libraries.load(str(source), link=False) as (src, dst):
        if name not in src.collections:
            raise SystemExit(f"collection {name!r} not in {source}")
        dst.collections = [name]
    coll = dst.collections[0]
    if coll is None:
        raise SystemExit(f"could not append {name!r}")
    # Append must leave no linked data; the empty Library datablock it may keep is removed.
    linked = [i.name for i in bpy.data.user_map() if getattr(i, "library", None) is not None]
    if linked:
        raise SystemExit(f"linked (not appended) data after load: {linked}")
    for lib in list(bpy.data.libraries):
        bpy.data.libraries.remove(lib)
    return coll


def measure_library_space(meshes):
    """Blade base/tip and gem centroids in library space (blade along +Z)."""
    steel, gems = [], []
    for o in meshes:
        me = o.data
        names = [m.name if m else "" for m in me.materials]
        for p in me.polygons:
            mname = names[p.material_index] if p.material_index < len(names) else ""
            pts = [me.vertices[i].co.copy() for i in p.vertices]
            if mname == BLADE_MATERIAL:
                steel += pts
            elif mname == GEM_MATERIAL:
                gems += pts
    if not steel:
        raise SystemExit(f"no vertices with material {BLADE_MATERIAL!r}")
    zmin = min(p.z for p in steel)
    zmax = max(p.z for p in steel)

    def centroid(ps):
        return sum(ps, Vector()) / len(ps)

    base = centroid([p for p in steel if abs(p.z - zmin) < 1e-6])
    tip = centroid([p for p in steel if abs(p.z - zmax) < 1e-6])
    guard_gem = centroid([p for p in gems if p.z > 0]) if any(p.z > 0 for p in gems) else None
    pommel_gem = centroid([p for p in gems if p.z < 0]) if any(p.z < 0 for p in gems) else None
    return {"steel": steel, "base": base, "tip": tip, "guardGem": guard_gem, "pommelGem": pommel_gem}


def join_handle(coll, root, meshes):
    vl = bpy.context.view_layer
    for o in meshes:  # bake any transform relative to ROOT; identity afterwards
        local = root.matrix_world.inverted() @ o.matrix_world
        if o.data.users > 1:
            o.data = o.data.copy()
        o.data.transform(local)
        if local.determinant() < 0:
            o.data.flip_normals()
        o.parent = root
        o.matrix_parent_inverse = Matrix.Identity(4)
        o.matrix_basis = Matrix.Identity(4)
    vl.update()
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    vl.objects.active = meshes[0]
    if len(meshes) > 1:
        result = bpy.ops.object.join()
        if "FINISHED" not in result:
            raise SystemExit("join failed")
    handle = vl.objects.active
    handle.name = "Handle"
    handle.data.name = "Handle"
    for o in [o for o in coll.all_objects if o.type == "MESH" and o is not handle]:
        raise SystemExit(f"unexpected mesh left after join: {o.name}")
    bpy.ops.object.select_all(action="DESELECT")
    return handle


def mesh_hash(me):
    h = hashlib.sha256()
    h.update(json.dumps([round(c, 6) for v in me.vertices for c in v.co]).encode())
    h.update(json.dumps([list(p.vertices) + [p.material_index] for p in me.polygons]).encode())
    return h.hexdigest()


def run(args):
    source = (REPO / args.source).resolve() if not Path(args.source).is_absolute() else Path(args.source)
    out_blend = inside_repo(args.out_blend)
    export_dir = inside_repo(args.export_dir or f"assets/export/handoff/{args.asset_id}")
    preview_dir = inside_repo(args.preview_dir or f"assets/previews/{args.asset_id}")
    spec_out = inside_repo(args.spec_out) if args.spec_out else None
    if out_blend.exists():
        raise SystemExit(f"refusing to overwrite existing {out_blend}")
    if spec_out is not None and spec_out.exists():
        raise SystemExit(f"refusing to overwrite existing {spec_out}")
    if out_blend.resolve() == source.resolve():
        raise SystemExit("out-blend must not be the source library")
    lib_sha_before = sha256(source)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    coll = append_collection(source, args.collection)
    scene.collection.children.link(coll)
    root = C.find_root(coll)
    if root is None:
        raise SystemExit(f"no ROOT empty in {coll.name}")
    library_root_location = vec(root.location)
    root.location = (0, 0, 0)  # grip at the world origin in the new file
    root["eldoria_asset_id"] = args.asset_id
    root["eldoria_gear_source"] = args.gear_id
    bpy.context.view_layer.update()

    meshes = sorted([o for o in coll.all_objects if o.type == "MESH"], key=lambda o: o.name)
    for o in meshes:
        if o.modifiers:
            raise SystemExit(f"{o.name}: unexpected modifiers")
    lib_tris = sum(tris_of(o.data) for o in meshes)
    probe = measure_library_space(meshes)

    handle = join_handle(coll, root, meshes)
    me = handle.data
    if tris_of(me) != lib_tris:
        raise SystemExit(f"join changed triangles {lib_tris} -> {tris_of(me)}")
    mats = [m.name for m in me.materials if m]
    if len(mats) > C.MAX_MATERIALS:
        raise SystemExit(f"materials {len(mats)} > {C.MAX_MATERIALS}")

    rot = Matrix(PRE_ROTATIONS[(args.blade_axis, args.roll)])
    if abs(rot.determinant() - 1) > 1e-9:
        raise SystemExit("pre-rotation is not a proper rotation")
    me.transform(rot.to_4x4())
    me.update()
    bpy.context.view_layer.update()

    qa = C.check_asset(coll, origin="grip", max_tris=C.BUDGETS["gear"][1], min_tris=0)
    if not qa["ok"]:
        raise SystemExit(f"QA failed: {qa['issues']}")

    # Measurements in exported coordinates (metres).
    ex = [to_exported(v.co) for v in me.vertices]
    lo = Vector([min(p[i] for p in ex) for i in range(3)])
    hi = Vector([max(p[i] for p in ex) for i in range(3)])
    centre = (lo + hi) / 2
    dims_ex = hi - lo
    blender_pts = [v.co for v in me.vertices]
    blo = Vector([min(p[i] for p in blender_pts) for i in range(3)])
    bhi = Vector([max(p[i] for p in blender_pts) for i in range(3)])
    base = to_exported(rot @ probe["base"])
    tip = to_exported(rot @ probe["tip"])
    grip = Vector((0, 0, 0))
    blade_dir = Vector(EXPORTED_BLADE[args.blade_axis])
    measured_dir = (tip - base).normalized()
    if (measured_dir - blade_dir).length > 1e-3:
        raise SystemExit(f"blade direction {measured_dir} != expected {blade_dir}")
    steel_ex = [to_exported(rot @ p) for p in probe["steel"]]
    extents = {ax: max(p[i] for p in steel_ex) - min(p[i] for p in steel_ex) for i, ax in enumerate("XYZ")}
    cross = sorted([ax for i, ax in enumerate("XYZ") if abs(blade_dir[i]) < 0.5], key=lambda a: -extents[a])
    width_axis, thickness_axis = cross[0], cross[1]
    gem = to_exported(rot @ probe["guardGem"]) if probe["guardGem"] is not None else None
    gem_side = None
    if gem is not None:
        i = "XYZ".index(thickness_axis)
        gem_side = ("+" if gem[i] > 0 else "-") + thickness_axis

    # Save the single-asset .blend (never the library).
    for o in bpy.data.objects:
        if o.name not in coll.all_objects:
            raise SystemExit(f"stray object {o.name}")
    out_blend.parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(out_blend)
    hits = C.scan_blend_for_absolute_paths(out_blend)
    if hits:
        out_blend.unlink()
        raise SystemExit(f"absolute paths in the new .blend (deleted): {hits}")

    previews = [str(p.relative_to(REPO)).replace("\\", "/") for p in C.render_views(coll, preview_dir)]

    fbx = export_dir / f"{args.asset_id}.fbx"
    if fbx.exists():
        fbx.unlink()
    VC.export([handle], fbx, bake_space_transform=True)
    if handle.name != "Handle":
        raise SystemExit("export changed the Handle name")
    fbx_check = check_fbx(fbx, args.blade_axis, expected_bbox=(list(lo), list(hi)))

    lib_sha_after = sha256(source)
    if lib_sha_after != lib_sha_before:
        raise SystemExit("LIBRARY CHANGED: SHA-256 differs")

    rel = lambda p: str(Path(p).relative_to(REPO)).replace("\\", "/")  # noqa: E731
    report = {
        "assetId": args.asset_id, "gearSourceId": args.gear_id, "collection": coll.name,
        "blenderVersion": bpy.app.version_string, "misePinBlender": MISE_BLENDER_PIN,
        "source": rel(source), "sourceSha256Before": lib_sha_before, "sourceSha256After": lib_sha_after,
        "libraryRootLocation": library_root_location,
        "triangles": tris_of(me), "materials": mats, "objects": sorted(o.name for o in coll.all_objects),
        "bladeAxis": args.blade_axis, "roll": args.roll,
        "preRotationBlender": [list(row) for row in PRE_ROTATIONS[(args.blade_axis, args.roll)]],
        "dimensionsBlender": m_and_studs(bhi - blo),
        "bboxBlender": {"min": vec(blo), "max": vec(bhi)},
        "exported": {
            "axes": "Blender (x, y, z) -> exported (x, z, -y)",
            "bboxMin": m_and_studs(lo), "bboxMax": m_and_studs(hi), "dimensions": m_and_studs(dims_ex),
            "bboxCentre": m_and_studs(centre),
            "grip": m_and_studs(grip), "bladeBase": m_and_studs(base), "bladeTip": m_and_studs(tip),
            "relativeToBboxCentre": {"grip": m_and_studs(grip - centre), "bladeBase": m_and_studs(base - centre),
                                     "bladeTip": m_and_studs(tip - centre)},
            "bladeDirection": vec(blade_dir), "bladeWidthAxis": width_axis, "bladeThicknessAxis": thickness_axis,
            "bladeSteelExtents": {k: r(v) for k, v in extents.items()},
            "flatFacesFace": "+/-" + thickness_axis,
            "guardGem": vec(gem) if gem is not None else None, "guardGemSide": gem_side,
        },
        "bladeMaterial": BLADE_MATERIAL,
        "bladeBaseLibraryZ": r(probe["base"].z), "bladeTipLibraryZ": r(probe["tip"].z),
        "meshSha256": mesh_hash(me),
        "fbx": rel(fbx), "fbxCheck": fbx_check,
        "blend": rel(out_blend), "previews": previews,
        "qa": {"ok": qa["ok"], "issues": qa["issues"]},
    }
    print("WEAPON_REPORT " + json.dumps(report, indent=2))
    if spec_out is not None:
        write_spec(spec_out, args, report)
        print(f"SPEC {rel(spec_out)}")


def write_spec(path, args, rep):
    ex = rep["exported"]
    spec = {
        "id": path.stem,
        "kind": "WEAPON",
        "name": "Human longsword (single asset)",
        "category": "weapon",
        "status": "candidate - not imported, not uploaded",
        "approval": "candidate - not imported, not uploaded",
        "owner": "tools/gen/export_weapon.py (single-asset export of the library weapon)",
        "gearSourceId": args.gear_id,
        "source": rep["blend"],
        "sourceLibrary": rep["source"],
        "sourceLibrarySha256": rep["sourceSha256Before"],
        "sourceCollection": rep["collection"],
        "libraryRootLocation": rep["libraryRootLocation"],
        "generator": "tools/gen/export_weapon.py",
        "exporter": "tools/gen/export_vertex_colors.py export(..., bake_space_transform=True)",
        "license": LICENSE,
        "blenderVersion": rep["blenderVersion"],
        "blenderVersionNote": f"generated with Blender {rep['blenderVersion']}; mise.toml pins {MISE_BLENDER_PIN}",
        "units": "1 Blender unit = 1 m; studs = m / 0.28 (assumes Studio 3D Importer Mesh Scale Unit = Meter, "
                 "unverified); raw FBX vertices are centimetres",
        "origin": "grip",
        "maxTriangles": C.BUDGETS["gear"][1],
        "triangles": rep["triangles"],
        "materials": len(rep["materials"]),
        "materialNames": rep["materials"],
        "colour": "vertex colours from material base colours (Roblox ignores FBX material colours); "
                  "no texture, no emissive material",
        "dimensions": rep["dimensionsBlender"]["m"],
        "dimensionsStuds": rep["dimensionsBlender"]["studs"],
        "orientation": {
            "status": "preliminary, confirmation pending (owner: melee session); Studio-unverified",
            "bladeAxis": rep["bladeAxis"],
            "roll": rep["roll"],
            "preRotationBlender": rep["preRotationBlender"],
            "axes": ex["axes"],
            "bladeWidthAxis": ex["bladeWidthAxis"],
            "flatFacesFace": ex["flatFacesFace"],
            "guardGemSide": ex["guardGemSide"],
            "fbxNode": {"lclRotation": rep["fbxCheck"]["lclRotation"], "lclScaling": rep["fbxCheck"]["lclScaling"],
                        "unitScaleFactor": rep["fbxCheck"]["unitScaleFactor"]},
        },
        "exportedCoordinates": {
            "note": "exported FBX/Roblox axes; the Roblox importer centres the MeshPart on its bounding box, so "
                    "the Handle pivot is bboxCentre, not the hand; Tool.Grip must use relativeToBboxCentre. "
                    "Studio-unverified.",
            "dimensions": ex["dimensions"],
            "bboxMin": ex["bboxMin"],
            "bboxMax": ex["bboxMax"],
            "bboxCentre": ex["bboxCentre"],
            "relativeToBboxCentre": ex["relativeToBboxCentre"],
        },
        "gripExported": ex["grip"],
        "bladeBaseExported": ex["bladeBase"],
        "bladeTipExported": ex["bladeTip"],
        "bladeMarkerDefinition": f"min/max along the blade axis of vertices with material '{BLADE_MATERIAL}' "
                                 f"(library z {rep['bladeBaseLibraryZ']} .. {rep['bladeTipLibraryZ']} m)",
        "exports": {"fbx": rep["fbx"], "previews": rep["previews"], "tracked": False},
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/export_weapon.py --")
    ap.add_argument("--source", default=DEFAULT_SOURCE)
    ap.add_argument("--collection", default=DEFAULT_COLLECTION)
    ap.add_argument("--asset-id")
    ap.add_argument("--gear-id", default="GEAR-001")
    ap.add_argument("--blade-axis", choices=("-Z", "+Y"), default="-Z")
    ap.add_argument("--roll", type=int, choices=(0, 180), default=0)
    ap.add_argument("--out-blend")
    ap.add_argument("--export-dir")
    ap.add_argument("--preview-dir")
    ap.add_argument("--spec-out")
    ap.add_argument("--verify-fbx")
    args = ap.parse_args(argv)
    if args.verify_fbx:
        verify_fbx(inside_repo(args.verify_fbx), args.blade_axis)
        return
    if not args.asset_id or not args.out_blend:
        ap.error("--asset-id and --out-blend are required")
    run(args)


if __name__ == "__main__":
    main()
