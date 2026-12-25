"""Upload-ready GLBs and src/shared/Eldoria/WildlifeManifest.luau for the four existing wildlife models.

Run with Blender's bundled Python (never saves a .blend):

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/export_wildlife.py -- [--out assets/export] [--manifest src/shared/Eldoria/WildlifeManifest.luau]

Same route as the character figures (tools/gen/characters/export_hero.py): per corner FLOAT_COLOR with the material base
colour converted to sRGB, exported as COLOR_0 (Roblox reads it as sRGB); no materials; glTF +Y up in metres
(1 stud = 0.28 m). One <assetId>.glb per species with 12 nodes <assetId>__<Part> with identity transforms.

Manifest space: studs, Roblox axes (X right, Y up, forward = -Z), origin on the ground under the root. The ground
offsets are the root's total vertical offset (root lift included) at phase i/16, computed like the snap of
wildlife_video.py: with the clip's root pitch/yaw/roll about the Root joint, -(lowest vertex y) + lift.
Existing nonzero assetIds in the manifest are kept.
"""
import argparse
import json
import math
import re
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import wildlife_common as wc  # noqa: E402
import wildlife_motion as wm  # noqa: E402

cr = wc.cr
REPO = HERE.parents[2]
ATTR = "EldoriaBake"
SAMPLES = 16
WALK_CYCLE_S = 1.2  # one gait cycle of the SampleQuad walk, as in wildlife_video.py
IDLE_CYCLE_S = math.pi  # period of the SampleQuad breathing sin(2t), the only idle motion that moves the feet
ROE_SCALE = 0.62  # roe deer root lift relative to the stag clips (wildlife_video.py SPECIES_SCALE)
# manifest key, asset id, wildlife_motion clip set (None: SampleQuad idle/walk only), lift scale
SPECIES = [("Deer", "creatures-deer-v1", "deer", 1.0), ("RoeDeer", "creatures-roedeer-v1", "roedeer", ROE_SCALE),
           ("Rabbit", "creatures-rabbit-v1", "rabbit", 1.0), ("Wolf", "creatures-wolf-v1", None, 1.0)]


def srgb(c):
    # Roblox reads COLOR_0 as sRGB, not linear as glTF says
    return [12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055 for v in c[:3]] + [1.0]


def base_colour(mat):
    b = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if mat.use_nodes else None
    if b is None:
        return list(mat.diffuse_color)
    assert not b.inputs["Base Color"].is_linked, f"{mat.name}: textured base colour cannot be baked"
    return list(b.inputs["Base Color"].default_value)


def bake(source, name):
    """Unparented copy of a part with the material colours as per corner sRGB and no materials."""
    assert source.matrix_world == Matrix.Identity(4), f"{source.name}: transform is not identity"
    me = source.data.copy()
    cols = [srgb(base_colour(s.material)) for s in source.material_slots]
    for a in list(me.color_attributes):
        me.color_attributes.remove(a)
    ca = me.color_attributes.new(ATTR, "FLOAT_COLOR", "CORNER")
    data = []
    for poly in me.polygons:
        for _ in poly.loop_indices:
            data.extend(cols[poly.material_index])
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color_index = 0
    me.materials.clear()
    me.name = name
    obj = bpy.data.objects.new(name, me)
    assert obj.name == name and me.name == name, f"name {name} already taken"
    bpy.context.scene.collection.objects.link(obj)
    return obj


def write_glb(path, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_apply=False,
                              export_yup=True, export_normals=True, export_materials="NONE",
                              export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True,
                              export_animations=False, export_skins=False, export_cameras=False,
                              export_lights=False)


def sample_quad_clip(walk):
    def fn(t):
        phase, blend, idle = (2 * math.pi * t / WALK_CYCLE_S, 1.0, 0.0) if walk else (0.0, 0.0, t)
        root = {"pitch": 0.0, "yaw": 0.0, "roll": 0.0, "lift": wc.quad_bob(phase, blend, idle)}
        return wc.sample_quad(phase, blend, idle), root
    return (WALK_CYCLE_S if walk else IDLE_CYCLE_S), fn


def clips_of(clip_set):
    """{name: (duration s, fn(t) -> (joint pose, root))}; a wildlife_motion "idle" replaces the SampleQuad one."""
    out = {"idle": sample_quad_clip(False), "walk": sample_quad_clip(True)}
    for name, clip in wm.CLIPS.get(clip_set, {}).items():
        out[name] = (clip.duration, lambda t, c=clip: c.sample(t)[:2])
    return out


def ground_offsets(joints, verts, torso, pivot, duration, fn, lift_scale):
    out = []
    for i in range(SAMPLES):
        pose, root = fn(duration * i / SAMPLES)
        turn = (Matrix.Translation(pivot) @ cr.rot4((root["pitch"], root["yaw"], root["roll"]))
                @ Matrix.Translation(-pivot))
        mats = cr.pose_matrices(joints, pose, torso)
        assert set(mats) == set(verts), "a part is not reached by the joints"
        low = min((turn @ mats[p] @ v).y for p, vs in verts.items() for v in vs)
        out.append(root["lift"] * lift_scale - low)
    return out


def export_species(asset_id, clip_set, lift_scale, out_dir):
    spec = json.loads((REPO / "assets/specs" / f"{asset_id}.json").read_text(encoding="utf-8"))
    bpy.ops.wm.open_mainfile(filepath=str(REPO / spec["source"]))
    prefix = spec["creature"] + "_"

    def short(name):
        return name if name == "HumanoidRootPart" else name.removeprefix(prefix)

    by_child = {short(j["childPart"]): j for j in spec["joints"]}
    assert sorted(by_child) == sorted(wc.PARTS), f"{asset_id}: every part needs exactly one joint"
    sources = {p: bpy.data.objects[prefix + p] for p in wc.PARTS}
    verts, centres = {}, {}
    for part, obj in sources.items():
        verts[part] = [cr.to_roblox(v.co) for v in obj.data.vertices]
        centres[part] = [(min(v[i] for v in verts[part]) + max(v[i] for v in verts[part])) / 2 for i in range(3)]
    assert centres["Head"][2] < centres["Tail1"][2], f"{asset_id}: forward is not -Z"
    assert centres["UpperLeg_FL"][0] < 0 < centres["UpperLeg_FR"][0], f"{asset_id}: left is not -X"

    joints = [(j["name"], short(j["parentPart"]), short(j["childPart"]), tuple(j["positionStuds"]))
              for j in spec["joints"] if j["parentPart"] != "HumanoidRootPart"]
    pivot = Vector(by_child["Torso"]["positionStuds"])
    entry = {
        "meshPrefix": asset_id,
        "hipHeight": spec["rootBox"]["centreStuds"][1],
        "rootSize": spec["rootBox"]["sizeStuds"],
        "parts": [{"name": p, "parent": short(by_child[p]["parentPart"]), "motor": by_child[p]["name"],
                   "pivot": by_child[p]["positionStuds"], "center": centres[p]} for p in wc.PARTS],
        "ground": {name: {"duration": duration,
                          "offsets": ground_offsets(joints, verts, "Torso", pivot, duration, fn, lift_scale)}
                   for name, (duration, fn) in clips_of(clip_set).items()},
    }
    write_glb(out_dir / f"{asset_id}.glb", [bake(sources[p], f"{asset_id}__{p}") for p in wc.PARTS])
    print("GLB", out_dir / f"{asset_id}.glb")
    return entry


def num(v):
    s = f"{v:.4f}".rstrip("0").rstrip(".")
    return "0" if s == "-0" else s


def vec(v):
    return f"Vector3.new({num(v[0])}, {num(v[1])}, {num(v[2])})"


def luau(entries, ids):
    lines = ["--!strict",
             "-- GENERATED by tools/gen/creatures/export_wildlife.py; only the assetId values are edited by hand",
             "-- (regenerating keeps them). Studs, model space: X right, Y up, forward = -Z, origin on the ground",
             "-- under the root. hipHeight is the height of the root part's centre (not Humanoid.HipHeight).",
             "-- ground.<clip>.offsets: total vertical root offset (lift included) at phase i/16, i = 0..15.",
             "return {"]
    for key, _asset, _set, _scale in SPECIES:
        e = entries[key]
        lines += [f"\t{key} = {{", f"\t\tassetId = {ids.get(key, 0)},", f'\t\tmeshPrefix = "{e["meshPrefix"]}",',
                  f"\t\thipHeight = {num(e['hipHeight'])},", f"\t\trootSize = {vec(e['rootSize'])},", "\t\tparts = {"]
        for p in e["parts"]:
            lines += ["\t\t\t{", f'\t\t\t\tname = "{p["name"]}",', f'\t\t\t\tparent = "{p["parent"]}",',
                      f'\t\t\t\tmotor = "{p["motor"]}",', f"\t\t\t\tpivot = {vec(p['pivot'])},",
                      f"\t\t\t\tcenter = {vec(p['center'])},", "\t\t\t},"]
        lines += ["\t\t},", "\t\tground = {"]
        for name, clip in e["ground"].items():
            lines += [f"\t\t\t{name} = {{", f"\t\t\t\tduration = {num(clip['duration'])},", "\t\t\t\toffsets = {"]
            lines += [f"\t\t\t\t\t{num(o)}," for o in clip["offsets"]]
            lines += ["\t\t\t\t},", "\t\t\t},"]
        lines += ["\t\t},", "\t},"]
    return "\n".join(lines + ["}", ""])


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="export_wildlife.py")
    ap.add_argument("--out", default="assets/export")
    ap.add_argument("--manifest", default="src/shared/Eldoria/WildlifeManifest.luau")
    args = ap.parse_args(argv)
    out, manifest = (p if p.is_absolute() else REPO / p for p in (Path(args.out), Path(args.manifest)))
    out.mkdir(parents=True, exist_ok=True)
    # ids come from the committed manifest too, so a run into another folder keeps them
    ids = {}
    for f in (REPO / "src/shared/Eldoria/WildlifeManifest.luau", manifest):
        if f.exists():
            found = re.findall(r"(\w+)\s*=\s*\{\s*assetId\s*=\s*(\d+)", f.read_text(encoding="utf-8"))
            ids.update({k: int(v) for k, v in found if int(v)})
    entries = {key: export_species(asset, clip_set, scale, out) for key, asset, clip_set, scale in SPECIES}
    manifest.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_text(luau(entries, ids), encoding="utf-8", newline="\n")
    print("MANIFEST", manifest)


main()
