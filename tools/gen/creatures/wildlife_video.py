"""Preview videos (MP4, H.264 via Blender's FFmpeg output) and still frames for the wildlife animals, DRAFT.

Run with Blender's bundled Python (trusted script; writes files under the --out folder, never the .blend):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/wildlife_video.py -- --species deer \
    [--out assets/previews/creatures-deer-v1/video] [--clips idle,walk,graze] [--stills idle:0.8,graze:1.2]

The saved .blend is opened (assets/source/creatures-<species>-v1.blend); the 12 rigid parts are posed per frame
with the same forward kinematics as the preview stills (cr.pose_matrices) and rendered with the Workbench engine
(flat material colours, studio light, soft shadows) over a striped ground so foot contact and travel are visible.

Motion sources: idle and walk are CreaturePose.SampleQuad values (wildlife_common.sample_quad / quad_bob, a
Python port; walk travels at a fixed preview speed, the game has no stride-matched root motion). graze, hop and
nibble are NEW preview-only motion from wildlife_motion.py (not in the game). For graze, hop and nibble the
preview snaps the lowest vertex to the ground (hop adds the airtime arc on top). The idle clip uses the sampler
exactly, whose breathing, sway and tail periods do not share a common period, so its loop has a small jump.
Not verified in Studio.
"""
import argparse
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import wildlife_common as wc  # noqa: E402
import wildlife_motion as wm  # noqa: E402

cr, cc = wc.cr, wc.cc
REPO = HERE.parents[2]
FPS = 24
STRIPE_STUDS = 2.0
WALK_CYCLE_S = 1.2
WALK_TRAVEL_PER_CYCLE = 8.0  # studs; a multiple of the 4-stud stripe pair so the ground loops
CLIPS = {  # species -> clip -> (duration s, camera view, snap to ground)
    "deer": {"idle": (3.6, "three-quarter", False), "walk": (3.6, "side", False), "graze": (3.6, "three-quarter", True)},
    "rabbit": {"idle": (3.6, "three-quarter", False), "hop": (3.6, "side", True),
               "nibble": (3.0, "three-quarter", True)},
}


def clip_pose(species, clip, t):
    """-> (joint pose, root dict {pitch, lift, progress/dist}, bob studs, travelled studs)."""
    if clip == "idle":
        return wc.sample_quad(0.0, 0.0, t), {"pitch": 0.0, "lift": 0.0}, wc.quad_bob(0.0, 0.0, t), 0.0
    if clip == "walk":
        ph = 2 * math.pi * t / WALK_CYCLE_S
        return (wc.sample_quad(ph, 1.0, 0.0), {"pitch": 0.0, "lift": 0.0}, wc.quad_bob(ph, 1.0, 0.0),
                WALK_TRAVEL_PER_CYCLE * t / WALK_CYCLE_S)
    if clip == "graze":
        pose, root = wm.graze(t)
        return pose, root, 0.0, 0.0
    if clip == "hop":
        n = math.floor(t / wm.HOP_CYCLE_S)
        pose, root = wm.hop((t / wm.HOP_CYCLE_S) % 1.0)
        return pose, root, 0.0, wm.HOP_TRAVEL_STUDS * (n + root["progress"])
    if clip == "nibble":
        pose, root = wm.nibble(t)
        return pose, root, 0.0, 0.0
    raise ValueError(clip)


class Rig:
    def __init__(self, spec):
        self.prefix = spec["creature"] + "_"
        self.joints = [(j["name"], j["parentPart"], j["childPart"], tuple(j["positionStuds"])) for j in spec["joints"]
                       if j["parentPart"] != "HumanoidRootPart"]
        self.pivot = Vector(next(j["positionStuds"] for j in spec["joints"] if j["name"] == "Root"))
        self.torso = self.prefix + "Torso"
        self.objs = {n: bpy.data.objects[self.prefix + n] for n in wc.PARTS}
        self.rest_bounds = cr.world_bounds(bpy.data.collections[f"Eldoria | {spec['creature']}"])  # before any posing
        self.verts = {self.prefix + n: [cr.to_roblox(v.co) for v in o.data.vertices] for n, o in self.objs.items()}

    def matrices(self, pose, pitch, offset_y):
        root = (Matrix.Translation((0, offset_y, 0)) @ Matrix.Translation(self.pivot)
                @ cr.rot4((pitch, 0, 0)) @ Matrix.Translation(-self.pivot))
        cfs = cr.pose_matrices(self.joints, pose, self.torso)
        return {p: root @ m for p, m in cfs.items()}

    def min_y(self, mats):
        return min((m @ v).y for p, m in mats.items() for v in self.verts[p])

    def apply(self, pose, pitch, bob, lift, snap):
        offset = bob
        if snap:
            offset = -self.min_y(self.matrices(pose, pitch, 0.0)) + lift
        mats = self.matrices(pose, pitch, offset)
        for n, o in self.objs.items():
            o.matrix_world = cr.blender_matrix(mats[self.prefix + n])


def make_ground():
    me = bpy.data.meshes.new("Ground")
    bm = bmesh.new()
    n, half_x, ext = 160, 40.0, 160.0
    for i in range(n):
        y0, y1 = (-ext + i * 2 * ext / n), (-ext + (i + 1) * 2 * ext / n)
        vs = [bm.verts.new(cr.to_blender((x, 0.0, y))) for x, y in
              ((-half_x, y0), (half_x, y0), (half_x, y1), (-half_x, y1))]
        f = bm.faces.new(vs)
        f.material_index = i % 2
    bm.to_mesh(me)
    bm.free()
    for k, rgb in enumerate(((0.16, 0.27, 0.12), (0.2, 0.33, 0.15))):
        m = bpy.data.materials.new(f"Ground{k}")
        m.diffuse_color = (*rgb, 1.0)
        me.materials.append(m)
    obj = bpy.data.objects.new("Ground", me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def setup_scene(res):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = res
    scene.render.resolution_percentage = 100
    scene.render.fps = FPS
    sh = scene.display.shading
    sh.light, sh.color_type, sh.show_shadows, sh.shadow_intensity = "STUDIO", "MATERIAL", True, 0.35
    sh.show_cavity = False
    sh.show_object_outline = False
    scene.display.render_aa = "8"
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.get("Preview world") or bpy.data.worlds.new("Preview world")
    scene.world = world
    world.color = (0.55, 0.68, 0.8)
    return scene


def place_camera(scene, rig, view, extra_h, res):
    lo, hi = (v.copy() for v in rig.rest_bounds)
    lo.z = 0.0
    hi.z += extra_h * cc.STUD_M
    centre, size = (lo + hi) / 2, hi - lo
    dirs = {"side": (1, 0, 0.08), "three-quarter": (0.8, -1, 0.35)}
    d = Vector(dirs[view]).normalized()
    cam = bpy.data.objects.new("Video camera", bpy.data.cameras.new("Video camera"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.type = "ORTHO"
    aspect = res[0] / res[1]
    horiz = size.y if view == "side" else max(size.x, size.y) * 1.05
    cam.data.ortho_scale = max(horiz, size.z * aspect) * 1.18
    cam.data.clip_end = 1000
    cam.location = centre + d * (size.length * 3 + 2)
    cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="wildlife_video.py")
    ap.add_argument("--species", required=True, choices=sorted(CLIPS))
    ap.add_argument("--out", default=None)
    ap.add_argument("--clips", default=None)
    ap.add_argument("--stills", default=None, help="clip:seconds,clip:seconds - PNG instead of MP4")
    ap.add_argument("--res", default="640x400")
    args = ap.parse_args(argv)
    aid = f"creatures-{args.species}-v1"
    import json
    spec = json.loads((REPO / "assets/specs" / f"{aid}.json").read_text(encoding="utf-8"))
    out = Path(args.out) if args.out else REPO / "assets/previews" / aid / "video"
    out = out if out.is_absolute() else REPO / out
    out.mkdir(parents=True, exist_ok=True)
    res = tuple(int(x) for x in args.res.split("x"))
    bpy.ops.wm.open_mainfile(filepath=str(REPO / spec["source"]))
    rig = Rig(spec)
    scene = setup_scene(res)
    ground = make_ground()
    clips = args.clips.split(",") if args.clips else list(CLIPS[args.species])
    stills = [(c, float(t)) for c, t in (x.split(":") for x in args.stills.split(","))] if args.stills else None

    def pose_at(clip, t):
        pose, root, bob, dist = clip_pose(args.species, clip, t)
        rig.apply(pose, root["pitch"], bob, root["lift"], CLIPS[args.species][clip][2])
        ground.location.y = (dist % (2 * STRIPE_STUDS)) * cc.STUD_M

    if stills:
        for clip, t in stills:
            place_camera(scene, rig, CLIPS[args.species][clip][1], 1.6 if clip == "hop" else 0.2, res)
            pose_at(clip, t)
            bpy.context.view_layer.update()
            scene.render.image_settings.file_format = "PNG"
            scene.render.filepath = str(out / f"still-{clip}-{t:.2f}.png")
            bpy.ops.render.render(write_still=True)
            print("STILL", scene.render.filepath)
        return
    for clip in clips:
        dur, view, _snap = CLIPS[args.species][clip]
        for o in [o for o in bpy.data.objects if o.name == "Video camera"]:
            bpy.data.objects.remove(o)
        place_camera(scene, rig, view, 1.6 if clip == "hop" else 0.2, res)
        frames = round(dur * FPS)
        scene.frame_start, scene.frame_end = 1, frames

        def on_frame(sc, _dg=None, clip=clip):
            pose_at(clip, (sc.frame_current - 1) / FPS)
        bpy.app.handlers.frame_change_pre.append(on_frame)
        r = scene.render
        r.image_settings.media_type = "VIDEO"
        r.image_settings.file_format = "FFMPEG"
        r.ffmpeg.format, r.ffmpeg.codec = "MPEG4", "H264"
        r.ffmpeg.constant_rate_factor, r.ffmpeg.ffmpeg_preset = "MEDIUM", "GOOD"
        r.ffmpeg.gopsize = FPS
        r.filepath = str(out / f"{args.species}-{clip}")
        bpy.ops.render.render(animation=True)
        bpy.app.handlers.frame_change_pre.remove(on_frame)
        raw = Path(f"{r.filepath}{1:04d}-{frames:04d}.mp4")  # Blender appends the frame range
        final = Path(r.filepath + ".mp4")
        if raw.exists():
            raw.replace(final)
        print("VIDEO", final, frames, "frames")


main()
