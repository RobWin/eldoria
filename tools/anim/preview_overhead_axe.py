"""Editable offline Robelior R15 comparison scene from the registered project sources."""
import argparse
import json
from math import ceil
from pathlib import Path
import sys

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import overhead_axe_review as chop
import ual2_robelior_preview as robelior

ROOT = chop.review.ROOT
sys.path.insert(0, str(ROOT / "tools/gen/characters"))
import export_robelior_figure as figures
import export_robelior_kit as kit
import export_robelior_race_figure as races

BASIS = robelior.BASIS
STUD = robelior.METRES_PER_STUD


def human_knight():
    body = kit.R
    base, rig = body.base_rig(), body.Rig(body.fit_scales("human"))
    scope = body.Frame(base, rig)
    parts = {}
    for source in (body.build_base(scope), body.build_knight(scope)):
        parts.update(kit.bake_kit(source, base, rig))
    shown = {name: mesh for name, mesh in parts.items() if mesh["key"][1] in kit.BLEND_SHOWN}
    tinted = races.bake_colours(shown, kit.tone_rgb("human_light")["skin"],
                               lambda _slot, option: (kit.hair_rgb(option),) * 2)
    return rig, tinted


def actor_meshes(name):
    if name == "Human":
        rig, meshes = human_knight()
    else:
        source = races.RACES[name.lower()]()
        rig = source["rig"]
        worn = races.pick(source["meshes"], source["look"], source["worn"])
        tinted = lambda _slot, option: (races.T.rgb(source["hairs"][option][2]),) * 2
        meshes = races.bake_colours(worn, source["skin"], tinted)
    return rig, figures.merge(meshes, None)


def axe_source():
    spec = chop.cv.load_json(ROOT / "assets/specs/eldoria-weapon-orc-war-axe-v3.json")
    try:
        with bpy.data.libraries.load(str(ROOT / spec["source"])) as (source, target):
            assert "Handle" in source.objects
            target.objects = ["Handle"]
        mesh = target.objects[0].data.copy()
    except OSError:
        # Older Blender cannot append some production files. Rebuild the same registered
        # geometry from its first-party generator and use the documented per-material median.
        sys.path.insert(0, str(ROOT / "tools/gen"))
        import build_axe_set
        parameters, _ = build_axe_set.load_param("orc_war_axe")
        mesh, _ = build_axe_set.build_mesh(parameters, "AxeOrcWar | registered source")
        actual = build_axe_set.measure(mesh)
        for field in ("bboxMin", "bboxMax", "trianglesPerMaterial"):
            if actual[field] != spec["measure"][field]:
                raise ValueError(f"Rebuilt AxeOrcWar differs from the registered source at {field}")
        colours = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
        for face in mesh.polygons:
            recipe = mesh.materials[face.material_index].name
            colour = [robelior.srgb_linear(v) for v in spec["albedoMedians"][recipe]["medianRGB"]]
            for index in face.loop_indices:
                colours.data[index].color = (*colour, 1)
    centre = Vector(spec["predictedRenderedCoordinates"]["bboxCentre"]["studs"])
    to_handle = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0)))
    mesh.transform((BASIS @ to_handle).to_4x4())
    mesh.transform(Matrix.Translation(-(BASIS @ centre) * STUD))
    return mesh


def transform(rotation, position, anchor):
    return Matrix.Translation(BASIS @ Vector(position) * STUD + anchor) @ (
        BASIS @ Matrix(rotation) @ BASIS.transposed()
    ).to_4x4()


def key_pose(node, matrix, frame):
    node.location = matrix.translation
    rotation = matrix.to_quaternion()
    if frame > 1 and node.rotation_quaternion.dot(rotation) < 0:
        rotation.negate()
    node.rotation_quaternion = rotation
    node.keyframe_insert(data_path="location", frame=frame)
    node.keyframe_insert(data_path="rotation_quaternion", frame=frame)


def pivot(name):
    node = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(node)
    node.rotation_mode = "QUATERNION"
    return node


def mesh_data(group):
    vertices, polygons = [], []
    for obj in group:
        offset = len(vertices)
        vertices.extend(v.co.copy() for v in obj.data.vertices)
        polygons.extend(tuple(offset + i for i in face.vertices) for face in obj.data.polygons)
    return vertices, polygons


def build_actor(name, rig, shape, weapon_mesh, label):
    asset_rig, parts = shape
    links = {part: pivot(f"{label} | {name} | {part}") for part in rig}
    for part_name, data in parts.items():
        part = data["part"]
        obj = figures.preview_object(f"{label} | {name} | {part_name}", data, kit.lb.material())
        obj.data.transform(Matrix.Translation(-asset_rig.centre[part] * STUD))
        obj.parent = links[part]
    axe = bpy.data.objects.new(f"{label} | {name} | AxeOrcWar", weapon_mesh)
    bpy.context.scene.collection.objects.link(axe)
    axe.rotation_mode = "QUATERNION"
    return links, axe


def template_actor(name, rig):
    by_tag = {obj.name.rsplit(" | ", 2)[-1]: obj for obj in bpy.context.scene.objects
              if f" | {name} | " in obj.name and (obj.type == "EMPTY" or obj.name.endswith(" | AxeOrcWar"))}
    axe = by_tag.pop("AxeOrcWar")
    if set(by_tag) != set(rig):
        raise ValueError(f"{name} template is missing R15 parts")
    for node in (*by_tag.values(), axe):
        node.animation_data_clear()
    return by_tag, axe


def mesh_contacts(frames, times, rig, parents, right, weapon, links, axe):
    trees = {}
    for part, link in links.items():
        if part in {"LeftHand", "RightHand"}:
            continue
        vertices, polygons = mesh_data(link.children)
        lo, hi = ([fn(v[axis] for v in vertices) for axis in range(3)] for fn in (min, max))
        trees[part] = BVHTree.FromPolygons(vertices, polygons, all_triangles=True), lo, hi
    vertices, polygons = mesh_data((axe,))
    samples = []
    zero = Vector((0, 0, 0))
    for time, pose in zip(times, frames):
        fk = chop.am.r15_forward(rig, parents, pose)
        blade, origin = chop.review.handle_frame(fk, right, weapon)
        weapon_matrix = transform(blade, origin, zero)
        contacts = []
        for part, (tree, lo, hi) in trees.items():
            relative = transform(*fk[part], zero).inverted() @ weapon_matrix
            points = [relative @ v for v in vertices]
            if any(max(v[i] for v in points) < lo[i] or min(v[i] for v in points) > hi[i] for i in range(3)):
                continue
            if tree.overlap(BVHTree.FromPolygons(points, polygons, all_triangles=True)):
                contacts.append(part)
        if contacts:
            samples.append({"time": round(time, 4), "parts": contacts})
    return {"sampleCount": len(times), "contacts": samples}


def track_actor(links, axe, rig, guide, floor, right, weapon, parents, x, probe):
    anchor = Vector((x, 0, floor * STUD))
    times = chop.am.sample_times(guide["duration"], chop.FPS)
    poses = chop.cv.reconstruct(guide["keyframes"], parents, times)
    for n, pose in enumerate(poses, 1):
        fk = chop.am.r15_forward(rig, parents, pose)
        blade, origin = chop.review.handle_frame(fk, right, weapon)
        key_pose(axe, transform(blade, origin, anchor), n)
        for part, (rotation, point) in fk.items():
            key_pose(links[part], transform(rotation, point, anchor), n)
    if not probe:
        return []
    times = chop.am.sample_times(guide["duration"], 2 * chop.FPS)
    frames = chop.cv.reconstruct(guide["keyframes"], parents, times)
    return mesh_contacts(frames, times, rig, parents, right, weapon, links, axe)


def setup_scene():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "VERTEX"
    scene.display.shading.show_shadows = True
    scene.display.shading.show_cavity = True
    scene.display.shading.background_type = "WORLD"
    scene.world = bpy.data.worlds.new("Review background")
    scene.world.color = (0.055, 0.060, 0.074)
    bpy.ops.mesh.primitive_plane_add(size=200)
    bpy.context.object.name = "Floor"
    camera = bpy.data.objects.new("Four R15 rigs", bpy.data.cameras.new("Four R15 rigs"))
    scene.collection.objects.link(camera)
    camera.location = (-2.5, -17, 6.2)
    camera.rotation_euler = (Vector((0, 0, 1.1)) - camera.location).to_track_quat("-Z", "Y").to_euler()
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 11.8
    scene.camera = camera
    scene.render.resolution_x = 1152
    scene.render.resolution_y = 540
    scene.render.resolution_percentage = 100
    scene.render.fps = chop.FPS
    scene.view_settings.view_transform = "Standard"
    scene.render.image_settings.file_format = "PNG"
    return scene


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pose_data", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--render", action="store_true")
    parser.add_argument("--template", type=Path, help="reuse a locally generated R15 review scene")
    parser.add_argument("--probe-meshes", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    out = args.output.resolve()
    if not out.is_relative_to(ROOT / "builds"):
        parser.error("output must be under builds")
    if args.template:
        template = args.template.resolve()
        if not template.is_relative_to(ROOT / "builds"):
            parser.error("template must be under builds")
        bpy.ops.wm.open_mainfile(filepath=str(template), load_ui=False, use_scripts=False)
        scene = bpy.context.scene
    else:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene = setup_scene()
    guides = chop.cv.load_json(args.pose_data)
    if "keyframes" in guides:
        guides = {name: guides for name in chop.review.RACES}
    jobs = chop.cv.load_json(ROOT / "assets/animations/jobs.json")
    source = next(job for job in jobs["clips"] if job["id"] == "combat.chop")
    profile = chop.cv.load_json(HERE / "profiles" / source["profile"])
    parents = {p: part["parent"] for p, part in profile["parts"].items()}
    weapon = chop.review.weapon_fields("AxeOrcWar", 2)
    weapon_mesh = None if args.template else axe_source()
    results = {}
    for (name, rig, floor, right, _), x in zip(chop.review.race_rigs(parents), (3.9, 1.3, -1.3, -3.9)):
        guide = guides[name]
        print(f"Preparing {name} project geometry", flush=True)
        if args.template:
            links, axe = template_actor(name, rig)
        else:
            links, axe = build_actor(name, rig, actor_meshes(name), weapon_mesh, args.pose_data.stem)
        results[name] = track_actor(links, axe, rig, guide, floor, right, weapon, parents, x, args.probe_meshes)
    print("Four R15 model assemblies ready", flush=True)
    scene.frame_end = ceil(guide["duration"] * chop.FPS) + 1
    scene.timeline_markers.clear()
    for name, time in guide["markers"].items():
        scene.timeline_markers.new(name, frame=round(time * chop.FPS) + 1)
    scene.frame_set(1)
    out.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(out / "frame-")
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(out / "R15-Axe-Review.blend"), compress=True)
    if args.probe_meshes:
        (out / "mesh-intersections.json").write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")
    if args.render:
        bpy.ops.render.render(animation=True)


if __name__ == "__main__":
    main()
