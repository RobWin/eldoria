"""Generate one original Human 1H R15 authoring proof, not an uploaded Roblox asset.

Run from repository root with pinned Blender:
  blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/anim/author_sword_proof.py -- builds/sword-proof [--render]
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
SCALE = 0.28  # matches Human hero spec, metres per stud
FPS = 60
# Parent part and matched RigAttachment prefix.
JOINTS = {
    "LowerTorso": (None, "Root"),
    "UpperTorso": ("LowerTorso", "Waist"),
    "Head": ("UpperTorso", "Neck"),
}
for side in ("Left", "Right"):
    for part, parent, joint in (
        ("UpperArm", "UpperTorso", "Shoulder"),
        ("LowerArm", side + "UpperArm", "Elbow"),
        ("Hand", side + "LowerArm", "Wrist"),
        ("UpperLeg", "LowerTorso", "Hip"),
        ("LowerLeg", side + "UpperLeg", "Knee"),
        ("Foot", side + "LowerLeg", "Ankle"),
    ):
        JOINTS[side + part] = (parent, side + joint)

# Original stylized animation: tight anticipation, distinct accent and a longer return to guard.
# Key components are Eldoria's existing joint-local Roblox rx/ry/rz degrees in YXZ order.
# Only selected joints move; feet remain on this stationary authoring rig.
KEYS = {
    "UpperTorso": [(1, 0, 4, 0), (7, 0, -23, -5), (11, -7, 19, 3), (16, -9, 29, 7), (22, -2, 14, 2), (33, 0, 4, 0)],
    "Head": [(1, 0, -4, 0), (7, 0, 18, 3), (11, 0, -15, 0), (16, 0, -25, -2), (22, 0, -10, 0), (33, 0, -4, 0)],
    "RightUpperArm": [(1, 57, -6, 12), (7, 106, -14, 23), (11, 83, 34, 10), (16, 52, 48, 4), (22, 47, 21, 12), (33, 57, -6, 12)],
    "RightLowerArm": [(1, 24, 0, 0), (7, 46, 0, 0), (11, 15, 0, 0), (16, 5, 0, 0), (22, 18, 0, 0), (33, 24, 0, 0)],
    "RightHand": [(1, -8, 5, 0), (7, -18, 5, 15), (11, -43, 4, -18), (16, -51, 10, -23), (22, -23, 8, -8), (33, -8, 5, 0)],
    "LeftUpperArm": [(1, 20, -8, -15), (7, 34, 9, -18), (11, 18, -4, -28), (16, 10, -8, -33), (22, 15, -8, -22), (33, 20, -8, -15)],
    "LeftLowerArm": [(1, 28, 0, 0), (7, 35, 0, 0), (11, 16, 0, 0), (16, 21, 0, 0), (22, 23, 0, 0), (33, 28, 0, 0)],
}
CUES = {
    "TrailStart": 8, "HitStart": 11, "HitEnd": 15, "TrailEnd": 17,
    "ComboWindowOpen": 19, "ComboWindowClose": 29, "RecoveryEnd": 33,
}
CONVERSION = Matrix(((1, 0, 0), (0, 0, 1), (0, 1, 0)))


def coordinates(value):
    return CONVERSION @ Vector(value) * SCALE


def rotation(x, y, z):
    x, y, z = (math.radians(v) for v in (x, y, z))
    local = Matrix.Rotation(y, 3, "Y") @ Matrix.Rotation(x, 3, "X") @ Matrix.Rotation(z, 3, "Z")
    return (CONVERSION @ local @ CONVERSION).to_quaternion()


def link(obj, parent, offset):
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.location = offset
    return obj


def import_models():
    parts = {}
    hero = ROOT / "assets/source/eldoria-hero-human-m-v1.blend"
    with bpy.data.libraries.load(str(hero)) as (source, target):
        for part in JOINTS:
            suffix = {"Head": "human_m_plain", "LeftHand": "hero_open", "RightHand": "hero_grip"}.get(part, "hero_human_m")
            name = f"HumanHM_body.{part}.{suffix}"
            if name not in source.objects:
                raise ValueError(f"Missing Human part {name}")
            parts[part] = name
        target.objects = list(parts.values())
    sword = ROOT / "assets/source/eldoria-weapon-arming-sword-v3.blend"
    with bpy.data.libraries.load(str(sword)) as (source, target):
        if "Handle" not in source.objects:
            raise ValueError("Missing arming sword Handle")
        target.objects = ["Handle"]
    return {part: bpy.data.objects[name] for part, name in parts.items()}, target.objects[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--render", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    spec = json.loads((ROOT / "assets/specs/r15-reference-rig.json").read_text())
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    meshes, sword = import_models()
    joints = {}
    for part, (parent, prefix) in JOINTS.items():
        joint = bpy.data.objects.new(part, None)
        attachment_name = prefix + "RigAttachment"
        attach = coordinates(spec["parts"][part]["attachments"][attachment_name])
        if parent:
            parent_attach = coordinates(spec["parts"][parent]["attachments"][attachment_name])
            parent_in = JOINTS[parent][1] + "RigAttachment"
            offset = parent_attach - coordinates(spec["parts"][parent]["attachments"][parent_in])
        else:
            offset = Vector((0, 0, 0.86))
        joints[part] = link(joint, joints.get(parent), offset)
        mesh = link(meshes[part], joint, -attach)
        mesh.rotation_euler = (0, 0, 0)
        mesh.color = (0.25, 0.42, 0.5, 1) if "Torso" in part else (0.63, 0.45, 0.31, 1)
        joint.rotation_mode = "QUATERNION"
        previous = None
        for frame, x, y, z in KEYS.get(part, []):
            value = rotation(x, y, z)
            if previous is not None and value.dot(previous) < 0:
                value.negate()
            joint.rotation_quaternion = value
            joint.keyframe_insert("rotation_quaternion", frame=frame, group=part)
            previous = value
    hand_att = spec["parts"]["RightHand"]["attachments"]
    grip = coordinates(hand_att["RightGripAttachment"][:3]) - coordinates(hand_att["RightWristRigAttachment"])
    socket = link(bpy.data.objects.new("PreviewGrip", None), joints["RightHand"], grip)
    # Display attachment only; this is not an authoritative Tool.Grip calibration.
    socket.rotation_euler = (math.radians(25), 0, 0)
    link(sword, socket, Vector((0, 0, 0)))
    sword.color = (0.72, 0.77, 0.82, 1)
    for name, frame in CUES.items():
        scene.timeline_markers.new(name, frame=frame)
    scene.frame_start, scene.frame_end, scene.render.fps = 1, CUES["RecoveryEnd"], FPS

    cam = bpy.data.objects.new("ReviewCamera", bpy.data.cameras.new("ReviewCamera"))
    scene.collection.objects.link(cam)
    cam.location = (2.5, -4.5, 2.4)
    cam.rotation_euler = (Vector((0, 0, 1.15)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 3.1
    scene.camera = cam
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "OBJECT"
    scene.display.shading.show_shadows = True
    scene.display.shading.background_type = "WORLD"
    scene.world = bpy.data.worlds.new("ReviewBackdrop")
    scene.world.color = (0.045, 0.055, 0.075)
    scene.render.resolution_x = 560
    scene.render.resolution_y = 560
    scene.render.resolution_percentage = 100
    scene.frame_set(1)
    assert len(joints) == len(spec["parts"]) == 15
    assert set(KEYS) <= set(joints)
    assert all(1 <= frame <= scene.frame_end for frame in CUES.values())
    assert all(rows[0][1:] == rows[-1][1:] for rows in KEYS.values())
    scene.render.filepath = "//frames/"
    bpy.ops.wm.save_as_mainfile(filepath=str(out / "human-one-handed-proof.blend"))
    pose = {"fps": FPS, "orientation": "Roblox YXZ degrees",
            "keys": KEYS, "markersSeconds": {k: (v - 1) / FPS for k, v in CUES.items()}}
    (out / "human-one-handed-proof.json").write_text(json.dumps(pose, indent=2) + "\n")
    if args.render:
        scene.render.filepath = str(out / "frames") + "/"
        bpy.ops.render.render(animation=True)


if __name__ == "__main__":
    main()
