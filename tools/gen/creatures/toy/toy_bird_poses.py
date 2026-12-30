"""Clip stills of a toy bird blend: the current bird clips (bird_motion.CLIPS) pose the rigid parts, PNG only (Blender).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python toy_bird_poses.py -- \
    --species hen --blend FILE.blend --spec DRAFT_SPEC.json --out DIR [--stills idle:0,walk:0.2,peck:1.4,flap:0.9]

Writes DIR/pose-<clip>-<seconds>.png, same look and framing rule as toy_render.py views (threequarter, one common
camera scale for all stills). Posing follows wildlife_video.Rig: joints from the spec, root pitch/yaw/roll about the
Root pivot, the lowest vertex pinned to the ground for clips that snap. Posed copies are never saved.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import creature_common as cr  # noqa: E402
import bird_motion as bm  # noqa: E402

STUD_M = 0.28
NAVY = (0.012, 0.024, 0.05)


def sun(name, energy, angle, colour):
    ob = bpy.data.objects.new(name, bpy.data.lights.new(name, "SUN"))
    ob.data.energy, ob.data.angle, ob.data.color = energy, math.radians(angle), colour
    bpy.context.scene.collection.objects.link(ob)
    return ob


def aim(ob, d):
    ob.rotation_euler = Vector(d).to_track_quat("Z", "Y").to_euler()


def world(sc):
    sc.world = w = bpy.data.worlds.new("Review")
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    out, mix = nt.nodes.new("ShaderNodeOutputWorld"), nt.nodes.new("ShaderNodeMixShader")
    path, amb, back = (nt.nodes.new(n) for n in ("ShaderNodeLightPath", "ShaderNodeBackground", "ShaderNodeBackground"))
    amb.inputs[0].default_value, amb.inputs[1].default_value = (0.86, 0.92, 1, 1), 0.5
    back.inputs[0].default_value, back.inputs[1].default_value = (*NAVY, 1), 1.0
    nt.links.new(path.outputs["Is Camera Ray"], mix.inputs[0])
    nt.links.new(amb.outputs[0], mix.inputs[1])
    nt.links.new(back.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--species", required=True)
    ap.add_argument("--blend", required=True)
    ap.add_argument("--spec", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--stills", default="idle:0,walk:0.2,peck:1.4,flap:0.9")
    ap.add_argument("--res", default="700x700")
    ap.add_argument("--samples", type=int, default=32)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:])
    spec = json.loads(Path(a.spec).read_text(encoding="utf-8"))
    bpy.ops.wm.open_mainfile(filepath=str(Path(a.blend).resolve()))
    prefix = spec["creature"] + "_"
    joints = [(j["name"], j["parentPart"], j["childPart"], tuple(j["positionStuds"])) for j in spec["joints"]
              if j["parentPart"] != "HumanoidRootPart"]
    pivot = Vector(next(j["positionStuds"] for j in spec["joints"] if j["name"] == "Root"))
    objs = {prefix + n: bpy.data.objects[prefix + n] for n in ("Body", "Neck", "Head", "Wing_L", "Wing_R", "UpperLeg_L",
                                                              "UpperLeg_R", "Foot_L", "Foot_R", "Tail")}
    verts = {n: [cr.to_roblox(v.co) for v in o.data.vertices] for n, o in objs.items()}
    clips = bm.CLIPS[a.species]

    def mats(pose, root, offset):
        r = (Matrix.Translation((0, offset, 0)) @ Matrix.Translation(pivot)
             @ cr.rot4((root["pitch"], root["yaw"], root["roll"])) @ Matrix.Translation(-pivot))
        return {p: r @ m for p, m in cr.pose_matrices(joints, pose, prefix + "Body").items()}

    def apply(name, t):
        pose, root, _dist = clips[name].sample(t)
        offset = root["lift"]
        if clips[name].snap:
            m0 = mats(pose, root, 0.0)
            offset += -min((m0[p] @ v).y for p in objs for v in verts[p])
        m = mats(pose, root, offset)
        for p, o in objs.items():
            o.matrix_world = cr.blender_matrix(m[p])
        bpy.context.view_layer.update()
        return [o.matrix_world @ v.co for o in objs.values() for v in o.data.vertices]

    stills = [(s.split(":")[0], float(s.split(":")[1])) for s in a.stills.split(",")]
    res = tuple(int(x) for x in a.res.split("x"))
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples, sc.cycles.use_denoising = a.samples, True
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.resolution_percentage = 100
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    for o in list(bpy.data.objects):
        if o.type in ("LIGHT", "CAMERA"):
            bpy.data.objects.remove(o)
    world(sc)
    key, fill = sun("Key", 2.5, 12, (1, 0.96, 0.9)), sun("Fill", 0.6, 60, (0.85, 0.92, 1))
    d = Vector((-0.75, -1, 0.12)).normalized()
    right = Vector((0, 0, 1)).cross(d).normalized()
    up = d.cross(right)
    allpts = [p for n, t in stills for p in apply(n, t)]
    c0 = Vector((0, 0, 0))
    xs, ys = [(p - c0).dot(right) for p in allpts], [(p - c0).dot(up) for p in allpts]
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type, cam.data.clip_end = "ORTHO", 1000
    cam.data.ortho_scale = max(max(xs) - min(xs), max(ys) - min(ys)) * 1.1
    cam.location = right * (max(xs) + min(xs)) / 2 + up * (max(ys) + min(ys)) / 2 + d * 50
    cam.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    aim(key, d + up * 0.9 - right * 0.7)
    aim(fill, d * 0.6 + right + up * 0.1)
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    for name, t in stills:
        apply(name, t)
        sc.render.filepath = str(out / f"pose-{name}.png")
        bpy.ops.render.render(write_still=True)
        print("POSE", sc.render.filepath)


main()
