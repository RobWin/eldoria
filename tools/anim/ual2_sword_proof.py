"""Offline-only UAL2 Sword_Regular_A retarget; never writes game registries.

Run from repository root after tools/anim/fetch.py quaternius-ual2:
  mise exec -- blender -b --factory-startup --disable-autoexec --python-exit-code 1
    --python tools/anim/ual2_sword_proof.py -- builds/ual2-sword [--render]
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import animmath as am
import convert as cv
import emit_luau

ROOT = HERE.parents[1]
SOURCE = "quaternius-ual2"
CLIP = "Sword_Regular_A"
FPS = 60
SCALE = 0.28
CONVERT = Matrix(((1, 0, 0), (0, 0, 1), (0, 1, 0)))
FIELDS = ("rx", "ry", "rz", "x", "y", "z")


def proof():
    profile = cv.load_json(HERE / "profiles/quaternius_ual_to_r15.json")
    jobs = cv.load_json(ROOT / "assets/animations/jobs.json")
    job = {"source": SOURCE, "file": "Unreal-Godot/UAL2_Standard.glb"}
    record = cv.check_sources(jobs, [job])[SOURCE]
    _bpy, arm = cv.blender_import(cv.source_path(record, job))
    bones = sorted({v["bone"] for v in profile["parts"].values()} | {profile["rootBone"]})
    duration, times, samples, rest, src_fps, source_range = cv.sample_source(bpy, arm, CLIP, FPS, bones)
    if not 0.42 < duration < 0.45:
        raise ValueError(f"Unexpected {CLIP} duration {duration}")
    series, scale = cv.retarget(profile, times, samples, rest, jobs["tolerance"])
    # These are observed review landmarks only, not combat markers.
    markers = {"End": round(duration, 4)}
    keys, errors = cv.build_keys(times, series, jobs["tolerance"], markers, FPS)
    raised = cv.clamp_root_height(profile, keys, times)
    # Check the emitted clip at exactly the precision the Luau consumer receives.
    for key in keys:
        for pose in key["poses"].values():
            for n in FIELDS:
                pose[n] = round(pose[n], 3 if n in ("x", "y", "z") else 2)
    ground = cv.ground_report(profile, keys, times)
    if min(ground[p]["soleMinAboveGround"] for p in ("LeftFoot", "RightFoot")) < -0.051:
        raise ValueError("Retarget sinks below the project sole floor")
    source_travel = cv.root_travel(profile, samples)
    clip = {
        "id": "proof.ual2SwordRegularA",
        "moduleName": "UAL2SwordRegularAProof",
        "description": "Offline-only Human R15 retarget; no combat or playback integration.",
        "source": f"Quaternius UAL2 Standard CC0 / {CLIP}",
        "frameRate": FPS,
        "duration": round(duration, 4),
        "loop": False,
        "rootMotion": "stripped" if source_travel >= 0.02 else "none",
        "priority": "Action",
        "markers": markers,
        "keyframes": keys,
    }
    for i, key in enumerate(keys):
        if i and key["time"] <= keys[i-1]["time"]:
            raise ValueError("Non-increasing keys")
        for p, values in key["poses"].items():
            if not all(math.isfinite(values[n]) for n in FIELDS):
                raise ValueError(f"Nonfinite pose: {p}")
    parents = {p: m["parent"] for p, m in profile["parts"].items()}
    frames = cv.reconstruct(keys, parents, times)
    frame_rig = profile["r15Rig"]
    wrists = []
    max_wrist_step = 0.0
    last_wrist = None
    transforms = []
    for frame in frames:
        fk = am.r15_forward(frame_rig, parents, frame)
        transforms.append(fk)
        wrist = fk["RightHand"][0]
        if last_wrist is not None:
            dot = abs(sum(x*y for x, y in zip(am.quat_from_matrix(last_wrist), am.quat_from_matrix(wrist))))
            max_wrist_step = max(max_wrist_step, math.degrees(2 * math.acos(min(1, dot))))
        last_wrist = wrist
        wrists.append(fk["RightHand"][1])
    contacts = {}
    ground_y = -frame_rig["HipHeight"]
    for foot in ("LeftFoot", "RightFoot"):
        soles = [am.foot_sole_height(frame_rig, fk, foot) for fk in transforms]
        near = [height - ground_y <= 0.05 for height, _ in soles]
        drift = [
            math.hypot(a[1][0] - b[1][0], a[1][1] - b[1][1])
            for i, (a, b) in enumerate(zip(soles, soles[1:]))
            if near[i] and near[i + 1]
        ]
        contacts[foot] = {
            "nearFloorSampleTimesSeconds": [round(t, 4) for t, contact in zip(times, near) if contact],
            "contiguousNearFloorHorizontalTravelStuds": round(sum(drift), 3),
            "maxNearFloorHorizontalStepStuds": round(max(drift, default=0.0), 3),
        }
    wrist_path = sum(math.dist(a, b) for a, b in zip(wrists, wrists[1:]))
    if wrist_path < 0.1:
        raise ValueError("Retarget is unexpectedly static")
    if max(v["maxErrorDeg"] for v in errors.values()) > jobs["tolerance"]["degrees"]:
        raise ValueError("Retarget exceeds conversion tolerance")
    report = {
        "sourceSha256": record["sha256"],
        "sourceFps": src_fps, "sourceFrameRange": list(source_range),
        "sourceRootTravelMetres": round(source_travel, 4), "retargetScale": round(scale, 4),
        "groundRaiseStuds": raised, "ground": ground,
        "nearFloorContactDiagnostics": contacts,
        "rightHandTravelStuds": round(wrist_path, 3),
        "maxWorldRightWristDeltaDegreesPer60Hz": round(max_wrist_step, 2),
        "perPartDecimation": errors,
        "limitations": [
            "The clip preserves the full source A range with no appended recovery; not designed to loop.",
            "Pose samples and floor are offline standard-R15 geometry, not an actual character contact solve.",
            "Preview sword socket is a diagnostic display fit, not Studio Tool.Grip validation.",
            "No damage, timing authority, combo or runtime wiring was changed.",
        ],
    }
    return clip, report, transforms, frame_rig


def draw(out, transforms, rig, render):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    hero = ROOT / "assets/source/eldoria-hero-human-m-v1.blend"
    names = {}
    for part in transforms[0]:
        suffix = {"Head": "human_m_plain", "RightHand": "hero_grip", "LeftHand": "hero_open"}.get(part, "hero_human_m")
        names[part] = f"HumanHM_body.{part}.{suffix}"
    with bpy.data.libraries.load(str(hero)) as (src, dst):
        if any(n not in src.objects for n in names.values()):
            raise ValueError("Human mesh list no longer matches proof")
        dst.objects = list(names.values())
    parts = {p: bpy.data.objects[n] for p, n in names.items()}
    for part, ob in parts.items():
        scene.collection.objects.link(ob)
        ob.parent = None
        ob.rotation_mode = "QUATERNION"
        ob.color = (0.25, 0.42, 0.52, 1) if "Torso" in part else (0.63, 0.45, 0.31, 1)
    previous = {}
    for frame, poses in enumerate(transforms, start=1):
        for part, (rot, location) in poses.items():
            ob = parts[part]
            q = (CONVERT @ Matrix(rot) @ CONVERT).to_quaternion()
            if part in previous and q.dot(previous[part]) < 0:
                q.negate()
            previous[part] = q.copy()
            ob.rotation_quaternion = q
            ob.location = (CONVERT @ Vector(location)) * SCALE + Vector((0, 0, rig["HipHeight"] * SCALE))
            ob.keyframe_insert("location", frame=frame, group=part)
            ob.keyframe_insert("rotation_quaternion", frame=frame, group=part)
    sword_source = ROOT / "assets/source/eldoria-weapon-arming-sword-v3.blend"
    with bpy.data.libraries.load(str(sword_source)) as (_src, dst):
        dst.objects = ["Handle"]
    sword = dst.objects[0]
    scene.collection.objects.link(sword)
    sword.parent = parts["RightHand"]
    sword.matrix_parent_inverse = Matrix.Identity(4)
    sword.location = (0, 0, -0.158 * SCALE)
    sword.rotation_euler = (math.radians(25), 0, 0)
    sword.color = (0.72, 0.77, 0.82, 1)
    bpy.ops.mesh.primitive_plane_add(size=200)
    bpy.context.object.color = (0.20, 0.24, 0.28, 1)
    scene.frame_start, scene.frame_end, scene.render.fps = 1, len(transforms), FPS
    scene.timeline_markers.new("Source A end (no recovery)", frame=scene.frame_end)
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    scene.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 2.45
    scene.camera = cam
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "OBJECT"
    scene.display.shading.show_shadows = True
    scene.render.resolution_x = scene.render.resolution_y = 560
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    def camera(position):
        cam.location = position
        cam.rotation_euler = (Vector((0, 0, 0.88)) - cam.location).to_track_quat("-Z", "Y").to_euler()

    camera((2.3, -4.5, 1.65))
    scene.frame_set(1)
    scene.render.filepath = "//frames/"
    bpy.ops.wm.save_as_mainfile(filepath=str(out / "ual2-sword-a-human-r15.blend"))
    if render:
        for view, position in (("three-quarter", (2.3, -4.5, 1.65)), ("side", (5, 0, 1.5))):
            camera(position)
            (out / view).mkdir(exist_ok=True)
            scene.render.filepath = str(out / view) + "/"
            bpy.ops.render.render(animation=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--render", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    out = args.out.resolve()
    # Protect the production source trees from accidental generated assets.
    if not out.is_relative_to(ROOT / "builds"):
        parser.error("output must be inside the git-ignored builds directory")
    clip, report, transforms, rig = proof()
    out.mkdir(parents=True, exist_ok=True)
    (out / "UAL2SwordRegularAProof.luau").write_text(emit_luau.emit(clip))
    (out / "ual2-sword-a-pose.json").write_text(json.dumps(clip, indent=2) + "\n")
    (out / "ual2-sword-a-validation.json").write_text(json.dumps(report, indent=2) + "\n")
    draw(out, transforms, rig, args.render)


if __name__ == "__main__":
    main()
