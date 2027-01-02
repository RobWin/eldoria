"""Render the #440 pose export with the registered Robelior knight asset exports.

Uses a local export library and the retained rigid cape. Studio playback and
skinned cape motion require a native check. Does not modify the pose or QC.
"""
import argparse
import json
import math
from pathlib import Path
import re
import sys

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import animmath as am
import convert as cv

ROOT = HERE.parents[1]
BASIS = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))
METRES_PER_STUD = 0.28  # Robelior GLB exporter and fit manifest.
REGISTRATION = {
    "125711025222852": "kit_robelior_human_m_base-v4-20261227.glb",
    "101360452151432": "kit_robelior_human_m_knight-v4-20261227.glb",
    "140629651417842": "eldoria-weapon-longsword-v3.fbx",
}


def triple(source, name):
    data = re.search(r"\b" + name + r"\s*=\s*\{([^}]+)\}", source)
    if not data:
        raise ValueError(f"Manifest field missing: {name}")
    return tuple(float(value) for value in data[1].split(",") if value.strip())


def model_sources():
    server = ROOT / "src/server"
    figure = (server / "FigureLibrary.luau").read_text(encoding="utf-8")
    base = (server / "KitManifestRobeliorHumanM.luau").read_text(encoding="utf-8")
    knight = (server / "KitManifestRobeliorHumanMKnight.luau").read_text(encoding="utf-8")
    for key, asset_id in zip(("BASE", "KNIGHT"), REGISTRATION):
        if f"ROBELIOR_{key}_ASSET_ID = {asset_id}" not in figure:
            raise ValueError(f"Robelior {key} registration changed")
    weapon = (ROOT / "src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau").read_text(encoding="utf-8")
    iron = re.search(r"\bIronSword = \{(.*?)\n\t\},", weapon, re.S)[1]
    if 'rbxassetid://140629651417842' not in iron:
        raise ValueError("IronSword registration changed")
    size = tuple(float(re.search(rf"\b{k} = ([\d.]+)", iron)[1]) for k in "xyz")
    grip_z = float(re.search(r"gripPosZ = ([\d.]+)", iron)[1])
    grips = (ROOT / "src/shared/Eldoria/WeaponGrips.luau").read_text(encoding="utf-8")
    pitch = float(re.search(r"\bsword = \{ gripPitchDeg = (-?[\d.]+)", grips)[1])
    return base, knight, size, grip_z, pitch


def rig_spec(base, parents):
    body = base.split("\tbody = {", 1)[1].split("\n\t},", 1)[0]
    parts = dict(re.findall(r"\n\t\t(\w+) = \{(.*?)\n\t\t\},", body, re.S))
    transitions = {"Head": "Neck", "UpperTorso": "Waist", "LowerTorso": "Root"}
    for side in ("Left", "Right"):
        for part, joint in (("UpperArm", "Shoulder"), ("LowerArm", "Elbow"), ("Hand", "Wrist"),
                            ("UpperLeg", "Hip"), ("LowerLeg", "Knee"), ("Foot", "Ankle")):
            transitions[side + part] = side + joint
    rig = {}
    for part, parent in parents.items():
        joint = transitions[part] + "RigAttachment"
        rig[part] = {
            "c0": triple(parts[parent], joint) if parent in parts else (0, 0, 0),
            "c1": triple(parts[part], joint),
            "size": triple(parts[part], "size"),
        }
    return rig


def import_meshes(file, operator):
    before = set(bpy.data.objects)
    operator(filepath=str(file))
    return [obj for obj in bpy.data.objects if obj not in before and obj.type == "MESH"]


def vertex_bounds(mesh):
    return [(min(v.co[i] for v in mesh.vertices), max(v.co[i] for v in mesh.vertices)) for i in range(3)]


def srgb_linear(value):
    value /= 255
    return value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4


def tint(mesh, kind):
    if kind not in ("skin", "hair"):
        return
    # KitManifestRobeliorHumanM Scout preset: human_light and matching hairSide.
    colour = [srgb_linear(v) for v in ((240, 171, 116) if kind == "skin" else (122, 70, 35))]
    layer = mesh.color_attributes.active_color
    for entry in layer.data:
        entry.color = tuple(a * b for a, b in zip(entry.color[:3], colour)) + (entry.color[3],)


def kit_parts(folder, base, knight, pivots):
    for index, name in enumerate(tuple(REGISTRATION.values())[:2]):
        for obj in import_meshes(folder / name, bpy.ops.import_scene.gltf):
            slot, selection, part, kind = obj.name.split("__")
            if index == 0 and not (
                slot in {"body", "ears"}
                or (slot, selection) in {("face", "human_m_smirk"), ("hairstyle", "human_m_tousled")}
            ):
                bpy.data.objects.remove(obj, do_unlink=True)
                continue
            manifest = knight if index else base
            block = re.search(r"\b" + re.escape(obj.name) + r" = \{(.*?)\n\t\t\},", manifest, re.S)[1]
            offset = BASIS @ Vector(triple(block, "offset")) * METRES_PER_STUD
            obj.data.transform(obj.matrix_world)
            bounds = vertex_bounds(obj.data)
            centre = Vector(tuple((a + b) / 2 for a, b in bounds))
            obj.data.transform(Matrix.Translation(-centre))
            for span, declared in zip((b-a for a,b in bounds),
                                      BASIS @ Vector(triple(block, "size")) * METRES_PER_STUD):
                if abs(span - abs(declared)) > 0.002:
                    raise ValueError(f"Export dimensions differ from manifest: {obj.name}")
            tint(obj.data, kind)
            obj.parent = pivots[part]
            obj.matrix_basis = Matrix.Translation(offset)
            yield obj


def sword_mesh(folder, size, grip_z, pitch, pivot, anchor):
    sword, = import_meshes(folder / tuple(REGISTRATION.values())[2], bpy.ops.import_scene.fbx)
    sword.data.transform(sword.matrix_world)
    bounds = vertex_bounds(sword.data)
    centre = Vector(tuple((a+b)/2 for a,b in bounds))
    # The FBX export's long direction is -Y in Blender. Convert the export to
    # the game Handle basis (-Z blade), then apply the registered MeshPart size.
    dimensions = Vector((size[0], size[2], size[1])) * METRES_PER_STUD
    factor = tuple(d / (b-a) for d,(a,b) in zip(dimensions, bounds))
    if max(factor) - min(factor) > 0.002:
        raise ValueError("IronSword export proportions differ from registered Handle")
    orient = Matrix.Diagonal((-1.0, 1.0, 1.0, 1.0))
    sword.data.transform(orient @ Matrix.Diagonal((*factor, 1.0)) @ Matrix.Translation(-centre))
    grip = Matrix.Translation((0, 0, grip_z)) @ Matrix.Rotation(math.radians(pitch), 4, "X")
    # Roblox's player RightGripAttachment rotation is modelled by the same
    # Rx(-90) convention as convert.handle_orientation. C0 position from manifest.
    attachment = Matrix.Translation(anchor) @ Matrix.Rotation(-math.pi / 2, 4, "X")
    basis = BASIS.to_4x4()
    sword.parent = pivot
    sword.matrix_basis = basis @ attachment @ grip.inverted() @ basis.inverted()
    sword.location *= METRES_PER_STUD
    return sword


def render(folder, pose, out, stills_only):
    base, knight, size, grip_z, pitch = model_sources()
    profile = cv.load_json(HERE / "profiles/quaternius_ual_to_r15.json")
    parents = {part: spec["parent"] for part, spec in profile["parts"].items()}
    rig = rig_spec(base, parents)
    times = [key["time"] for key in pose["keyframes"]]
    frames = cv.reconstruct(pose["keyframes"], parents, times)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    pivots = {}
    for part in parents:
        pivot = bpy.data.objects.new(part, None)
        scene.collection.objects.link(pivot)
        pivot.rotation_mode = "QUATERNION"
        pivots[part] = pivot
    meshes = list(kit_parts(folder, base, knight, pivots))
    sword_mesh(folder, size, grip_z, pitch, pivots["RightHand"], triple(base, "RightGripAttachment"))
    rest = am.r15_forward(rig, parents, {})
    for part, (_, position) in rest.items():
        pivots[part].location = BASIS @ Vector(position) * METRES_PER_STUD
    bpy.context.view_layer.update()
    floor = min((obj.matrix_world @ vertex.co).z for obj in meshes
                if obj.name.startswith("footwear__") for vertex in obj.data.vertices)
    previous = {}
    for index, frame in enumerate(frames, 1):
        for part, (orientation, position) in am.r15_forward(rig, parents, frame).items():
            pivot = pivots[part]
            rot = (BASIS @ Matrix(orientation) @ BASIS.inverted()).to_quaternion()
            if part in previous:
                rot.make_compatible(previous[part])
            previous[part] = rot.copy()
            pivot.rotation_quaternion = rot
            pivot.location = BASIS @ Vector(position) * METRES_PER_STUD - Vector((0, 0, floor))
            pivot.keyframe_insert("rotation_quaternion", frame=index)
            pivot.keyframe_insert("location", frame=index)

    scene.frame_start, scene.frame_end, scene.render.fps = 1, len(times), 60
    for name, time in pose["markers"].items():
        scene.timeline_markers.new(name, frame=1 + round(time * 60))
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.color_type = "VERTEX"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.background_type = "WORLD"
    scene.world = bpy.data.worlds.new("Review")
    scene.world.color = (0.12, 0.13, 0.16)
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x = scene.render.resolution_y = 600
    scene.render.image_settings.file_format = "PNG"
    camera = bpy.data.objects.new("Review camera", bpy.data.cameras.new("Review camera"))
    scene.collection.objects.link(camera)
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 4.35
    scene.camera = camera
    for view, position in (("three-quarter", (-3, -6, 2.5)), ("side", (-6, 0, 1.9))):
        camera.location = position
        camera.rotation_euler = (Vector((0, 0, 0.95)) - camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.frame_set(1 if view == "three-quarter" else 17)
        scene.render.filepath = str(out / f"Robelior-Sword-A-{view}-offline.png")
        bpy.ops.render.render(write_still=True)
        if view == "three-quarter":
            scene.render.filepath = "//frames/"
            scene["Review"] = "Offline. Registered Robelior export meshes, rigid cape, IronSword export and inferred attachment rotation."
            bpy.ops.wm.save_as_mainfile(filepath=str(out / "Robelior-Sword-A-offline.blend"))
        if not stills_only:
            directory = out / view
            directory.mkdir(exist_ok=True)
            scene.render.filepath = str(directory) + "/"
            bpy.ops.render.render(animation=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("asset_exports", type=Path)
    parser.add_argument("pose", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--stills-only", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    out = args.out.resolve()
    if not out.is_relative_to(ROOT / "builds"):
        parser.error("output directory must be inside builds")
    out.mkdir(parents=True, exist_ok=True)
    render(args.asset_exports, json.loads(args.pose.read_text(encoding="utf-8")), out, args.stills_only)


if __name__ == "__main__":
    main()
