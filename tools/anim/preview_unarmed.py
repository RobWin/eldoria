"""Render and measure the unarmed study on one shared Robelior model assembly."""
import argparse
import json
from pathlib import Path
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import preview_overhead_axe as view
import unarmed_review as study

ROOT = study.bodies.ROOT
RENDER_FPS = 30
RACE_X = (3.9, 1.3, -1.3, -3.9)
PAIRS = tuple((side + limb, body)
              for side, other in (("Left", "Right"), ("Right", "Left"))
              for limb in ("Hand", "LowerArm")
              for body in ("Head", "UpperTorso", "LowerTorso", other + "Hand", other + "LowerArm"))


def make_models(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = view.setup_scene()
    scene.render.resolution_percentage = 65
    scene.display.shading.show_shadows = False
    scene.display.shading.show_cavity = False
    for name in study.bodies.RACES:
        print("Assembling " + name, flush=True)
        asset, parts = view.actor_meshes(name)
        pivots = {}
        for label, data in parts.items():
            part = data["part"]
            if part not in pivots:
                pivots[part] = view.pivot(f"Unarmed | {name} | {part}")
            obj = view.figures.preview_object(f"Unarmed | {name} | {label}", data, view.kit.lb.material())
            obj.data.transform(view.Matrix.Translation(-asset.centre[part] * view.STUD))
            obj.parent = pivots[part]
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(path), compress=True)


def probe(rig, parents, pivots, clip):
    """Test unintended arm, opposite guard and figure intersections outside elbow/wrist seams."""
    shapes = {name: view.mesh_data(pivot.children) for name, pivot in pivots.items()}
    samples = study.am.sample_times(clip["duration"], study.FPS * 2)
    contacts = []
    zero = Vector((0, 0, 0))
    for time, pose in zip(samples, study.cv.reconstruct(clip["keyframes"], parents, samples)):
        fk = study.am.r15_forward(rig, parents, pose)
        transforms = {part: view.transform(*value, zero) for part, value in fk.items()}
        trees = {}
        for part in {name for pair in PAIRS for name in pair}:
            vertices, faces = shapes[part]
            points = [transforms[part] @ v for v in vertices]
            bounds = [[fn(p[i] for p in points) for i in range(3)] for fn in (min, max)]
            trees[part] = BVHTree.FromPolygons(points, faces, all_triangles=True), bounds
        overlaps = set()
        for first, second in PAIRS:
            a, (alo, ahi) = trees[first]
            b, (blo, bhi) = trees[second]
            if any(ahi[i] < blo[i] or bhi[i] < alo[i] for i in range(3)):
                continue
            if a.overlap(b):
                overlaps.add("/".join(sorted((first, second))))
        if overlaps:
            contacts.append({"time": round(time, 4), "pairs": sorted(overlaps)})
    return {"sampleCount": len(samples), "contacts": contacts}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("models", type=Path)
    parser.add_argument("--create-models", action="store_true")
    parser.add_argument("--poses", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--render", choices=("before","after"))
    parser.add_argument("--probe", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    models = args.models.resolve()
    if not models.is_relative_to(ROOT / "builds"):
        parser.error("model scene must be under builds")
    if args.create_models:
        models.parent.mkdir(parents=True, exist_ok=True)
        return make_models(models)
    if not args.poses or not args.output or not (args.render or args.probe):
        parser.error("--poses and --output plus --render or --probe are required")
    out = args.output.resolve()
    if not out.is_relative_to(ROOT / "builds"):
        parser.error("output must be under builds")
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(models), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    scene.render.fps = RENDER_FPS
    poses = study.cv.load_json(args.poses)
    parents = study.profile_parents()
    contact_report = {}
    for (name,rig,floor,_,_),x in zip(study.bodies.race_rigs(parents),RACE_X):
        pivots = {part: bpy.data.objects[f"Unarmed | {name} | {part}"] for part in rig}
        start = 1
        contact_report[name] = {}
        for action, pair in poses.items():
            if args.probe:
                contact_report[name][action] = {label: probe(rig, parents, pivots, clip)
                    for label, clip in (("before", pair["before"]), ("after", pair["after"][name]))}
            if not args.render:
                continue
            clip = pair["before"] if args.render == "before" else pair["after"][name]
            offset = Vector((x, 0, floor * view.STUD))
            times = study.am.sample_times(clip["duration"], RENDER_FPS)
            frames = study.cv.reconstruct(clip["keyframes"], parents, times)
            for index, pose in enumerate(frames):
                fk = study.am.r15_forward(rig, parents, pose)
                for part, (rotation, point) in fk.items():
                    view.key_pose(pivots[part], view.transform(rotation, point, offset), start+index)
            if name == "Human":
                scene.timeline_markers.new(action, frame=start)
                scene.timeline_markers.new(action + " Impact",frame=start + round(clip["markers"]["Impact"]*RENDER_FPS))
            start += len(frames)
    if args.probe:
        (out / "unarmed-mesh-contacts.json").write_text(json.dumps(contact_report,indent=2)+"\n",encoding="utf-8")
    if args.render:
        scene.frame_end = start-1
        scene.frame_set(1)
        scene.render.filepath = str(out/"frame-")
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(out/f"Robelior-Unarmed-{args.render}.blend"),compress=True)
        bpy.ops.render.render(animation=True)


if __name__ == "__main__":
    main()
