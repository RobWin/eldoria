"""Toy longsword v1: chunky one-handed human knight sword in the owner's RobelioR design-sheet style.
One mesh, flat palette materials, colour exported as vertex colours; no textures, no bake, no upload.

Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_toy_sword.py -- [--force]

--force deletes earlier outputs of THIS asset id (and only those) before the run. Without it an existing
output makes the run stop (no overwrite).

Frames. The saved .blend uses the v1/v3 axes: blade along Blender +Y, width along Z, thickness along X, hand
grip at the origin, pommel end y=-0.240 m, tip y=1.075 m (same as longsword v3), model symmetric about the grip
axis in X and Z. The export copy (reopened, never saved) is turned 180 degrees about Blender Z, (x, y, z) ->
(-x, -y, z), and exported with bake_space_transform=True exactly like build_longsword_v3.py export_fbx(), so the
exported frame matches v3. Not Studio-verified.

Reference: the owner's private design sheets (weapons-race-kit.webp "Beispiel: Einhandschwert", sheet-11.webp).
They are looked at for judging only; no pixel is copied into the repo.
"""

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402
import export_vertex_colors as VC  # noqa: E402
import export_weapon as EW  # noqa: E402
import toy_weapon_lib as T  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-longsword-v1"
COLLECTION = "WEAPON | Human toy longsword v1"
ROOT_NAME = "ROOT | Human toy longsword v1"
OUT_BLEND = REPO / f"assets/source/{ASSET_ID}.blend"
SPEC_OUT = REPO / f"assets/specs/{ASSET_ID}.json"
HANDOFF = REPO / f"assets/export/handoff/{ASSET_ID}"
MAX_TRIS = 3000

POMMEL_END_Y = -0.240
TIP_Y = 1.075
V3_GUARD_SPAN = 0.4478

# ---------------------------------------------------------------- geometry tables (metres, Blender frame)
BLADE_OUTLINE = ((0.170, 0.105), (0.215, 0.148), (0.292, 0.100), (0.925, 0.100), (TIP_Y, 0.0))  # (y, half width)
BLADE_HALF_THICK = 0.017
BLADE_SHOULDER = (0.45, 0.50)  # edge bevel bands = 25% of the full width each side
# guard path, one half (z >= 0): z, y, half thickness (X), half height; slim near-straight bar, trumpet caps flaring up and down
GUARD_PATH = ((0.000, 0.150, 0.030, 0.034), (0.060, 0.150, 0.027, 0.026), (0.110, 0.151, 0.025, 0.022),
              (0.150, 0.153, 0.026, 0.024), (0.185, 0.157, 0.036, 0.040), (0.212, 0.162, 0.044, 0.056))
GUARD_CHAMFER = 0.60
GUARD_MOUNT = dict(centre=(0.152, 0.0), up=0.095, down=0.078, half_w=0.072, half_thick=0.036)
GUARD_TONGUE = dict(centre=(0.215, 0.0), up=0.135, down=0.05, half_w=0.034, half_thick=0.027)
GUARD_GEM = dict(centre=(0.152, 0.0), x_face=0.036, half_h=0.046, half_w=0.036, height=0.012, bezel=1.25)
GRIP_Y = (-0.128, 0.086)
GRIP_RADIUS = 0.036
GRIP_TURNS = 1.6
FERRULES = ((0.080, 0.104, 0.045), (-0.152, -0.128, 0.044))  # y0, y1, radius
POMMEL_PROFILE = ((0.040, -0.150), (0.066, -0.166), (0.066, -0.196), (0.048, -0.220), (0.034, POMMEL_END_Y))
POMMEL_GEM = dict(centre=(-0.181, 0.0), x_face=0.056, half_h=0.017, half_w=0.022, height=0.013)
KEYS = ("steel_light", "steel_mid", "steel_dark", "gold", "gold_dark", "leather_light", "leather_dark", "blue")


def build_mesh(name):
    parts = T.Parts()
    for k in KEYS:
        parts.mat(k)  # fixed slot order
    T.blade(parts, BLADE_OUTLINE, BLADE_HALF_THICK, shoulder=BLADE_SHOULDER)
    T.guard(parts, GUARD_PATH, "gold", GUARD_CHAMFER)
    T.diamond_mount(parts, **GUARD_MOUNT)
    T.tongue(parts, **GUARD_TONGUE)
    for side in (1, -1):
        T.gem(parts, side=side, **GUARD_GEM)
        T.gem(parts, side=side, **POMMEL_GEM)
    T.grip(parts, GRIP_Y[0], GRIP_Y[1], GRIP_RADIUS, GRIP_TURNS, 0.032, 0.006)
    for y0, y1, r in FERRULES:
        T.ferrule(parts, y0, y1, r)
    T.pommel(parts, POMMEL_PROFILE)
    return parts.to_mesh(name)


def measure(me):
    idx = {}
    for p in me.polygons:
        idx.setdefault(me.materials[p.material_index].name, set()).update(p.vertices)
    allp = [v.co for v in me.vertices]
    gold = [me.vertices[i].co for i in idx[T.material_name("gold")]]
    steel = [me.vertices[i].co for k in ("steel_light", "steel_mid", "steel_dark") for i in idx[T.material_name(k)]]
    return {
        "bboxMin": [min(p[i] for p in allp) for i in range(3)],
        "bboxMax": [max(p[i] for p in allp) for i in range(3)],
        "guardSpanM": max(p.z for p in gold) - min(p.z for p in gold),
        "bladeWidthM": 2 * max(abs(p.z) for p in steel),
        "bladeThicknessM": 2 * max(abs(p.x) for p in steel if p.y > 0.3),
        "tipY": max(p.y for p in steel),
    }


def fbx_raw_bbox(path):
    from io_scene_fbx import parse_fbx
    root, _ = parse_fbx.parse(str(path))
    objects = next(e for e in root.elems if e.id == b"Objects")
    geoms = [e for e in objects.elems if e.id == b"Geometry"]
    models = [e.props[1].split(b"\x00\x01")[0].decode() for e in objects.elems if e.id == b"Model"]
    raw = list(next(e for e in geoms[0].elems if e.id == b"Vertices").props[0])
    pts = [raw[i:i + 3] for i in range(0, len(raw), 3)]
    ncol = sum(1 for e in geoms[0].elems if e.id == b"LayerElementColor")
    return ([min(p[i] for p in pts) for i in range(3)], [max(p[i] for p in pts) for i in range(3)], models, len(geoms), ncol)


def build_blend():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    me = build_mesh("Handle")
    coll = bpy.data.collections.new(COLLECTION)
    scene.collection.children.link(coll)
    root = bpy.data.objects.new(ROOT_NAME, None)
    coll.objects.link(root)
    for k, v in (("asset_id", ASSET_ID), ("eldoria_origin", "grip"), ("eldoria_max_tris", MAX_TRIS),
                 ("eldoria_min_tris", 0), ("eldoria_solid", False), ("eldoria_asset_id", ASSET_ID),
                 ("unit_scale", "1 Blender unit = 1 meter")):
        root[k] = v
    obj = bpy.data.objects.new("Handle", me)
    coll.objects.link(obj)
    obj.parent = root
    tris = EW.tris_of(me)
    if tris > MAX_TRIS:
        raise SystemExit(f"triangles {tris} > {MAX_TRIS}")
    qa = C.check_asset(coll, origin="grip", max_tris=MAX_TRIS, min_tris=0, solid=False)
    OUT_BLEND.parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(OUT_BLEND)
    hits = C.scan_blend_for_absolute_paths(OUT_BLEND)
    if hits:
        OUT_BLEND.unlink()
        raise SystemExit(f"absolute paths in the new .blend (deleted): {hits}")
    return {"triangles": tris, "meshSha256": EW.mesh_hash(me), "measure": measure(me),
            "qa": {"ok": qa.get("ok"), "issues": qa.get("issues")}}


def export_fbx():
    bpy.ops.wm.open_mainfile(filepath=str(OUT_BLEND), load_ui=False)
    obj = bpy.data.objects["Handle"]
    me = obj.data
    m = measure(me)
    me.transform(Matrix.Rotation(math.pi, 4, "Z"))  # (x, y, z) -> (-x, -y, z), det +1; copy only, never saved
    me.update()
    HANDOFF.mkdir(parents=True, exist_ok=True)
    fbx = HANDOFF / f"{ASSET_ID}.fbx"
    VC.export([obj], fbx, bake_space_transform=True)
    lo, hi, models, ngeom, ncol = fbx_raw_bbox(fbx)
    # exported (x, y, z) -> (-x, z, y), centimetres
    exp_lo = [-m["bboxMax"][0] * 100, m["bboxMin"][2] * 100, m["bboxMin"][1] * 100]
    exp_hi = [-m["bboxMin"][0] * 100, m["bboxMax"][2] * 100, m["bboxMax"][1] * 100]
    worst = max(max(abs(a - b) for a, b in zip(lo, exp_lo)), max(abs(a - b) for a, b in zip(hi, exp_hi)))
    errs = []
    if models != ["Handle"] or ngeom != 1:
        errs.append(f"models {models} geometries {ngeom}")
    if ncol < 1:
        errs.append("no vertex colour layer")
    if worst > 0.01:
        errs.append(f"fbx bbox differs by {worst} cm")
    return {"path": str(fbx.relative_to(REPO)).replace("\\", "/"), "rawBboxMinCm": [round(v, 3) for v in lo],
            "rawBboxMaxCm": [round(v, 3) for v in hi], "models": models, "colourLayers": ncol,
            "bboxWorstDeviationCm": round(worst, 5), "errors": errs, "pass": not errs}


def write_spec(rep, fbx):
    m = rep["measure"]
    lo, hi = [round(v, 4) for v in m["bboxMin"]], [round(v, 4) for v in m["bboxMax"]]
    size = [round(h - l, 4) for l, h in zip(lo, hi)]
    spec = {
        "id": ASSET_ID, "kind": "WEAPON", "name": "Human toy longsword v1 (RobelioR sheet style)",
        "category": "weapon", "weaponType": "longsword",
        "status": "candidate - not uploaded, not in Studio", "approval": "candidate - not uploaded",
        "scope": "procedural toy-style rebuild from the owner's design sheets; local FBX + GLB only; no Studio, no upload, no src/ edits",
        "source": f"assets/source/{ASSET_ID}.blend", "generator": "tools/gen/build_toy_sword.py",
        "partsLibrary": "tools/gen/toy_weapon_lib.py",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "provenance": "derived from the owner's RobelioR design sheets",
        "provenanceNote": "geometry tables only; the private sheets (weapons-race-kit, weapons-rarity-kit, sheet-11) were looked at for judging the shape, no pixel is copied into the repo",
        "blenderVersion": bpy.app.version_string, "blenderVersionNote": "mise.toml pins 5.2.5",
        "units": "1 Blender unit = 1 m; studs = m / 0.28 (unverified); raw FBX vertices are centimetres",
        "origin": "grip (hand grip at the Blender origin)",
        "frame": "blade along Blender +Y (tip up), width along Z, thickness along X; pommel end y=-0.240, tip y=1.075 (same as longsword v3); symmetric in X and Z",
        "triangles": rep["triangles"], "maxTriangles": MAX_TRIS, "meshSha256": rep["meshSha256"],
        "materials": len(KEYS),
        "materialNames": [T.material_name(k) for k in KEYS],
        "colour": "flat palette as vertex colours from material base colours; no texture, no metalness/roughness maps, no bake",
        "bbox": {"min": lo, "max": hi, "sizeM": size},
        "dimensionsStuds": [round(v / 0.28, 3) for v in size],
        "measure": {"guardSpanM": round(m["guardSpanM"], 4), "bladeWidthM": round(m["bladeWidthM"], 4),
                    "bladeThicknessM": round(m["bladeThicknessM"], 4), "tipY": round(m["tipY"], 4),
                    "v3GuardSpanM": V3_GUARD_SPAN,
                    "guardSpanVsV3Pct": round((m["guardSpanM"] / V3_GUARD_SPAN - 1) * 100, 1)},
        "orientation": {"status": "same export recipe as longsword v3, Studio-unverified",
                        "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z'), bake_space_transform=True",
                        "emblemAndGems": "identical on both faces (+/-X)"},
        "exports": {"vertexColourFbx": fbx},
        "notVerified": ["Studio import / rendering (orientation, scale, pivot, vertex colours)", "collision",
                        "owner approval of the look"],
        "notDone": ["upload", "Studio", "Grip data", "src/ changes"],
    }
    SPEC_OUT.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_toy_sword.py --")
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args(argv)
    outs = [OUT_BLEND, SPEC_OUT, HANDOFF / f"{ASSET_ID}.fbx"]
    present = [p for p in outs if p.exists()]
    if present and not args.force:
        raise SystemExit(f"refusing to overwrite {[str(p) for p in present]} (use --force for this asset id only)")
    for p in present:
        p.unlink()
    rep = build_blend()
    fbx = export_fbx()
    write_spec(rep, fbx)
    m = rep["measure"]
    print("TRIANGLES", rep["triangles"])
    print("BBOX_MIN", [round(v, 4) for v in m["bboxMin"]], "BBOX_MAX", [round(v, 4) for v in m["bboxMax"]])
    print("GUARD_SPAN", round(m["guardSpanM"], 4), "vs v3", V3_GUARD_SPAN, "BLADE_W", round(m["bladeWidthM"], 4),
          "BLADE_T", round(m["bladeThicknessM"], 4))
    print("QA", rep["qa"])
    print("FBX", fbx)
    tol = 1e-6
    errs = list(fbx["errors"])
    if abs(m["bboxMin"][1] - POMMEL_END_Y) > tol or abs(m["bboxMax"][1] - TIP_Y) > tol:
        errs.append("y extent not exactly -0.240 / 1.075")
    if abs(m["bboxMin"][0] + m["bboxMax"][0]) > tol or abs(m["bboxMin"][2] + m["bboxMax"][2]) > tol:
        errs.append("bbox not centred about the grip axis in X/Z")
    if not 0.9 * V3_GUARD_SPAN <= m["guardSpanM"] <= 1.1 * V3_GUARD_SPAN:
        errs.append("guard span outside +/-10% of v3")
    if errs:
        raise SystemExit(f"ACCEPTANCE FAILED: {errs}")
    print("ACCEPTANCE OK")


main()
