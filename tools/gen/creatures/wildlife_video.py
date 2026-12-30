"""Preview videos (MP4, H.264 via Blender's FFmpeg output) and still frames for the wildlife animals, DRAFT.

Run with Blender's bundled Python (trusted script; writes files under the --out folder, never the .blend):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/wildlife_video.py -- --species deer \
    [--out assets/previews/creatures-deer-v1/video] [--clips idle,walk,graze] [--stills idle:0.8,graze:1.2]

The saved .blend is opened (assets/source/creatures-<species>-v1.blend); the 12 rigid parts are posed per frame
with the same forward kinematics as the preview stills (cr.pose_matrices) and rendered with the Workbench engine
(flat material colours, studio light, soft shadows) over a striped ground so foot contact and travel are visible.

Motion sources: quad_motion.py adds graze, rest, stroll and idle variations for wolf, pig, sheep, goat, cow and horse (their "idle" and "walk" are the SampleQuad ones). "walk" is the game's CreaturePose.SampleQuad (wildlife_common.sample_quad, diagonal pairs, the
CURRENT game motion). Every other clip is NEW preview-only motion from wildlife_motion.py (CLIPS registry:
duration, Idle/Wander/Flee state, travel, camera). Clips with snap pin the lowest vertex to the ground (plus root
lift). Extra options: --sheet clip:N (contact sheet PNG), --reel (one MP4 of all clips with the clip name burned in
via Blender's metadata stamp), --no-clips. Root pitch, yaw and roll are applied about the Root joint.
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
import fur_render as fr  # noqa: E402
import quad_motion as qm  # noqa: E402
import wildlife_common as wc  # noqa: E402
import wildlife_motion as wm  # noqa: E402

cr, cc = wc.cr, wc.cc
REPO = HERE.parents[2]
FPS = 24
STRIPE_STUDS = 2.0
WALK_CYCLE_S = 1.2
WALK_TRAVEL_PER_CYCLE = 8.0  # studs; a multiple of the 4-stud stripe pair so the ground loops
GAME_CLIPS = {"deer": {"walk": ("side", 0.4)}, "roedeer": {"walk": ("side", 0.4)},
              **{sp: {"walk": ("side", 0.4)} for sp in qm.CLIPS}}
SPECIES_SCALE = {"roedeer": 0.62}  # uniform size vs the stag: root lift, travel and stripe period scale with it  # clips from the game sampler (CreaturePose.SampleQuad port)
CLIP_ORDER = {
    "deer": ["idle", "alert", "graze", "drink", "lookback", "shake", "lie", "walk", "walk4", "trot", "flee"],
    "roedeer": ["idle", "alert", "graze", "drink", "lookback", "shake", "lie", "walk", "walk4", "trot", "flee"],
    "rabbit": ["idle", "sit", "groom", "nibble", "startle", "loaf", "hop", "dash"],
}
for _sp, _byname in qm.CLIPS.items():  # SampleQuad idle first, then the new clips, the old walk and the new stroll last
    CLIP_ORDER[_sp] = ["idle", *[c for c in _byname if c != "stroll"], "walk", "stroll"]
WALK_DURATION = 3.6
TOPPLE_S = 0.4  # FigureLibrary.TOPPLE_SECONDS
IDLE_DURATION = 4.0  # SampleQuad idle preview of the quadrupeds that have no idle clip of their own


def clip_info(species, clip):
    """-> (duration s, view, headroom studs, snap to ground, state, description)."""
    if clip == "idle" and clip not in wm.CLIPS[species]:
        return IDLE_DURATION, "three-quarter", 0.4, False, "Idle", "CURRENT GAME idle: SampleQuad breathing and tail"
    if clip == "walk":
        return WALK_DURATION, "side", 0.6, False, "Wander", "CURRENT GAME walk: diagonal pairs (CreaturePose.SampleQuad port)"
    c = wm.CLIPS[species][clip]
    return c.duration, c.view, c.extra_h, c.snap, c.state, c.desc


def clip_pose(species, clip, t):
    """-> (joint pose, root dict {pitch, yaw, roll, lift}, travelled studs)."""
    if clip == "idle" and clip not in wm.CLIPS[species]:
        return wc.sample_quad(0.0, 0.0, t), {"pitch": 0.0, "yaw": 0.0, "roll": 0.0, "lift": wc.quad_bob(0.0, 0.0, t)}, 0.0
    if clip == "walk":
        ph = 2 * math.pi * t / WALK_CYCLE_S
        root = {"pitch": 0.0, "yaw": 0.0, "roll": 0.0, "lift": wc.quad_bob(ph, 1.0, 0.0)}
        return wc.sample_quad(ph, 1.0, 0.0), root, WALK_TRAVEL_PER_CYCLE * t / WALK_CYCLE_S
    return wm.CLIPS[species][clip].sample(t)


class Rig:
    def __init__(self, spec):
        self.prefix = spec["creature"] + "_"
        self.joints = [(j["name"], j["parentPart"], j["childPart"], tuple(j["positionStuds"])) for j in spec["joints"]
                       if j["parentPart"] != "HumanoidRootPart"]
        self.pivot = Vector(next(j["positionStuds"] for j in spec["joints"] if j["name"] == "Root"))
        self.torso = self.prefix + "Torso"
        self.objs = {n: bpy.data.objects[self.prefix + n] for n in (wc.WOLF_PARTS if spec["creature"] == "Wolf" else wc.PARTS)}
        self.rest_bounds = cr.world_bounds(bpy.data.collections[f"Eldoria | {spec['creature']}"])  # before any posing
        self.verts = {self.prefix + n: [cr.to_roblox(v.co) for v in o.data.vertices] for n, o in self.objs.items()}

    def matrices(self, pose, rot, offset_y):
        root = (Matrix.Translation((0, offset_y, 0)) @ Matrix.Translation(self.pivot)
                @ cr.rot4(rot) @ Matrix.Translation(-self.pivot))
        cfs = cr.pose_matrices(self.joints, pose, self.torso)
        return {p: root @ m for p, m in cfs.items()}

    def min_y(self, mats):
        return min((m @ v).y for p, m in mats.items() for v in self.verts[p])

    def apply(self, pose, root, snap, roll=0.0):
        """`roll` (degrees): the corpse topple of FigureLibrary.toppleFrame, about the length axis at ground level with
        its 0.5 studs lift; shifted back over the origin so the camera keeps it in frame."""
        rot = (root["pitch"], root["yaw"], root["roll"])
        if snap:
            offset = -self.min_y(self.matrices(pose, rot, 0.0)) + root["lift"]
        else:
            offset = root["lift"]
        mats = self.matrices(pose, rot, offset)
        if roll:
            k = roll / 90.0
            turn = Matrix.Translation((0, 0.5 * k, 0)) @ Matrix.Rotation(math.radians(roll), 4, "Z")
            mats = {p: turn @ m for p, m in mats.items()}
            xs = [(m @ v).x for p, m in mats.items() for v in self.verts[p]]
            back = Matrix.Translation((-k * (min(xs) + max(xs)) / 2, 0, 0))
            mats = {p: back @ m for p, m in mats.items()}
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


def setup_scene(res, engine="workbench", samples=48):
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
    if fr.setup_engine(scene, engine, samples):  # textured species: physically based engine, soft lighting
        fr.soft_lighting(scene, world)
    return scene


def make_camera(scene, rig, view, extra_h, res, name, perspective=False):
    lo, hi = (v.copy() for v in rig.rest_bounds)
    lo.z = 0.0
    hi.z += extra_h * cc.STUD_M
    centre, size = (lo + hi) / 2, hi - lo
    dirs = {"side": (1, 0, 0.08), "three-quarter": (0.8, -1, 0.35), "front": (0, -1, 0.1), "rear": (0, 1, 0.1)}
    d = Vector(dirs[view]).normalized()
    cam = bpy.data.objects.new(name, bpy.data.cameras.new(name))
    scene.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    aspect = res[0] / res[1]
    horiz = size.y if view == "side" else size.x if view in ("front", "rear") else max(size.x, size.y) * 1.05
    cam.data.ortho_scale = max(horiz, size.z * aspect) * 1.18
    cam.data.clip_end = 1000
    cam.location = centre + d * (size.length * 3 + 2)
    if perspective:  # a 50 mm lens, backed off until the whole animal fits
        cam.data.type, cam.data.lens = "PERSP", 50.0
        centre = Vector((centre.x, centre.y, lo.z + size.z * 0.3))  # a lying animal sits low
        cam.location = centre + d * (max(size.x, size.y, size.z * aspect) * 1.05 + size.length * 0.25)
    cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()
    return cam


def video_settings(scene):
    r = scene.render
    r.image_settings.media_type = "VIDEO"
    r.image_settings.file_format = "FFMPEG"
    r.ffmpeg.format, r.ffmpeg.codec = "MPEG4", "H264"
    r.ffmpeg.constant_rate_factor, r.ffmpeg.ffmpeg_preset = "MEDIUM", "GOOD"
    r.ffmpeg.gopsize = FPS


def stamp_settings(scene):
    r = scene.render
    r.use_stamp = True
    for k in ("date", "time", "render_time", "frame", "frame_range", "memory", "camera", "lens", "scene",
              "marker", "filename", "sequencer_strip", "labels"):
        setattr(r, f"use_stamp_{k}", False)
    r.use_stamp_note = True
    r.stamp_font_size = 26
    r.stamp_foreground = (1, 1, 1, 1)
    r.stamp_background = (0, 0, 0, 0.55)


def render_video(scene, path, frames, handler):
    scene.frame_start, scene.frame_end = 1, frames
    bpy.app.handlers.frame_change_pre.append(handler)
    scene.render.filepath = str(path)
    bpy.ops.render.render(animation=True)
    bpy.app.handlers.frame_change_pre.remove(handler)
    raw = Path(f"{path}{1:04d}-{frames:04d}.mp4")  # Blender appends the frame range
    final = Path(str(path) + ".mp4")
    if raw.exists():
        raw.replace(final)
    print("VIDEO", final, frames, "frames")


def tile_sheet(files, out, cols):
    import numpy as np
    imgs = []
    for f in files:
        im = bpy.data.images.load(str(f))
        w, h = im.size
        imgs.append(np.array(im.pixels[:], dtype=np.float32).reshape(h, w, 4))
        bpy.data.images.remove(im)
    rows = (len(imgs) + cols - 1) // cols
    sheet = np.zeros((rows * h, cols * w, 4), dtype=np.float32)
    for i, a in enumerate(imgs):
        r, c = divmod(i, cols)
        sheet[(rows - 1 - r) * h:(rows - r) * h, c * w:(c + 1) * w] = a  # bottom-up pixel rows
    im = bpy.data.images.new("sheet", cols * w, rows * h)
    im.pixels.foreach_set(sheet.ravel())
    im.filepath_raw = str(out)
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)
    for f in files:
        Path(f).unlink()
    print("SHEET", out)


def view_camera(scene, lo, hi, direction, res, name, pad):
    centre, size = (lo + hi) / 2, hi - lo
    d = Vector(direction).normalized()
    cam = bpy.data.objects.new(name, bpy.data.cameras.new(name))
    scene.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    corners = [Vector((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z, hi.z)]
    right = d.cross(Vector((0, 0, 1))).normalized()
    up = right.cross(d).normalized()
    w = max(abs((c - centre).dot(right)) for c in corners) * 2
    h = max(abs((c - centre).dot(up)) for c in corners) * 2
    cam.data.ortho_scale = max(w, h * res[0] / res[1]) * pad
    cam.data.clip_end = 1000
    cam.location = centre + d * (size.length * 3 + 2)
    cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()
    return cam


def shoot_views(scene, rig, spec, views, res, out, pose_at):
    """Rest-pose stills (idle clip, t=0) of the whole animal and of the head, for texture review."""
    scene.render.resolution_x, scene.render.resolution_y = res
    pose_at("idle", 0.0)
    bpy.context.view_layer.update()
    lo, hi = rig.rest_bounds
    lo = lo.copy()
    lo.z = 0.0
    head = bpy.data.objects[rig.prefix + "Head"]
    pts = [head.matrix_world @ v.co for v in head.data.vertices]
    hlo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hhi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    dirs = {"front": (0, -1, 0.1), "side": (1, 0, 0.08), "back": (0, 1, 0.1), "three-quarter": (0.8, -1, 0.35)}
    for v in views:
        if v.startswith("head-"):
            cam = view_camera(scene, hlo - Vector((0.05,) * 3), hhi + Vector((0.05,) * 3), dirs[v[5:]], res, v, 1.1)
        else:
            cam = view_camera(scene, lo, hi, dirs[v], res, v, 1.12)
        scene.camera = cam
        scene.render.image_settings.media_type = "IMAGE"
        scene.render.image_settings.file_format = "PNG"
        scene.render.filepath = str(out / f"view-{v}.png")
        bpy.ops.render.render(write_still=True)
        print("VIEW", scene.render.filepath)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="wildlife_video.py")
    ap.add_argument("--species", required=True, choices=sorted(wm.CLIPS))
    ap.add_argument("--out", default=None)
    ap.add_argument("--clips", default=None)
    ap.add_argument("--topple", action="store_true", help="death clip only: roll the corpse onto its side as the server does")
    ap.add_argument("--stills", default=None, help="clip:seconds,clip:seconds - PNG instead of MP4")
    ap.add_argument("--sheet", default=None, help="clip:count - one PNG contact sheet of count frames over the loop")
    ap.add_argument("--reel", action="store_true", help="also render one reel of all clips with the clip name burned in")
    ap.add_argument("--no-clips", action="store_true", help="skip the per-clip videos (use with --reel)")
    ap.add_argument("--stamp", action="store_true", help="burn the clip name into --stills (caption check)")
    ap.add_argument("--view", default=None, choices=["side", "front", "rear", "three-quarter"],
                    help="camera for every clip instead of the clip's own (lying-pose review from all sides)")
    ap.add_argument("--perspective", action="store_true", help="perspective (50 mm) cameras instead of orthographic ones")
    ap.add_argument("--res", default="640x400")
    ap.add_argument("--engine", default="workbench", choices=fr.ENGINES,
                    help="workbench (flat colours, default) or eevee/cycles with soft lighting for textured species")
    ap.add_argument("--samples", type=int, default=48, help="eevee/cycles render samples")
    ap.add_argument("--source", default=None, help="open this .blend instead of the spec source (textured variant)")
    ap.add_argument("--views", default=None, help="rest-pose stills: front,side,back,three-quarter,head-front,"
                    "head-side,head-three-quarter (PNG, 900x700 unless --res is given)")
    args = ap.parse_args(argv)
    sp = args.species
    aid = f"creatures-{sp}-v1"
    import json
    spec = json.loads((REPO / "assets/specs" / f"{aid}.json").read_text(encoding="utf-8"))
    out = Path(args.out) if args.out else REPO / "assets/previews" / aid / "video"
    out = out if out.is_absolute() else REPO / out
    out.mkdir(parents=True, exist_ok=True)
    res = tuple(int(x) for x in args.res.split("x"))
    src = Path(args.source) if args.source else Path(spec["source"])
    bpy.ops.wm.open_mainfile(filepath=str(src if src.is_absolute() else REPO / src))
    rig = Rig(spec)
    scene = setup_scene(res, args.engine, args.samples)
    ground = make_ground()
    if args.engine != "workbench":
        fr.pbr_ground(ground)
    order = [c for c in CLIP_ORDER[sp] if c != "walk" or "walk" in GAME_CLIPS.get(sp, {})]
    clips = args.clips.split(",") if args.clips else order
    cams = {c: make_camera(scene, rig, args.view or clip_info(sp, c)[1], clip_info(sp, c)[2], res, f"Cam {c}", args.perspective) for c in order}

    def pose_at(clip, t):
        pose, root, dist = clip_pose(sp, clip, t)
        k = SPECIES_SCALE.get(sp, 1.0)
        roll = 90.0 * min(t / TOPPLE_S, 1.0) ** 2 if args.topple and clip == "death" else 0.0  # quad ease in
        rig.apply(pose, {**root, "lift": root["lift"] * k}, clip_info(sp, clip)[3], roll)
        ground.location.y = ((dist * k) % (2 * STRIPE_STUDS)) * cc.STUD_M

    def shoot_still(clip, t, path):
        scene.camera = cams[clip]
        scene.render.stamp_note_text = f"{sp}: {clip} ({clip_info(sp, clip)[4]})"
        pose_at(clip, t)
        bpy.context.view_layer.update()
        scene.render.image_settings.media_type = "IMAGE"
        scene.render.image_settings.file_format = "PNG"
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)

    if args.views:
        shoot_views(scene, rig, spec, args.views.split(","), res if args.res != "640x400" else (900, 700), out, pose_at)
        return
    if args.stills:
        if args.stamp:
            stamp_settings(scene)
        for clip, t in ((c, float(t)) for c, t in (x.split(":") for x in args.stills.split(","))):
            shoot_still(clip, t, out / f"still-{clip}-{t:.2f}.png")
            print("STILL", out / f"still-{clip}-{t:.2f}.png")
        return
    if args.sheet:
        clip, n = args.sheet.split(":")
        n = int(n)
        dur = clip_info(sp, clip)[0]
        files = []
        for i in range(n):
            f = out / f"_sheet-{clip}-{i:02d}.png"
            shoot_still(clip, dur * i / n, f)
            files.append(f)
        tile_sheet(files, out / f"sheet-{clip}.png", 4)
        return
    if not args.no_clips:
        for clip in clips:
            dur = clip_info(sp, clip)[0]
            scene.camera = cams[clip]
            video_settings(scene)
            scene.render.use_stamp = False

            def on_frame(sc, _dg=None, clip=clip):
                pose_at(clip, (sc.frame_current - 1) / FPS)
            render_video(scene, out / f"{sp}-{clip}", round(dur * FPS), on_frame)
    if args.reel:
        segs, f0 = [], 1
        for clip in clips:
            n = round(clip_info(sp, clip)[0] * FPS)
            segs.append((f0, f0 + n - 1, clip))
            f0 += n
        stamp_settings(scene)
        scene.camera = cams[clips[0]]
        video_settings(scene)

        def on_reel(sc, _dg=None):
            f = sc.frame_current
            a, b, clip = next(s for s in segs if s[0] <= f <= s[1])
            sc.camera = cams[clip]
            sc.render.stamp_note_text = f"{sp}: {clip} ({clip_info(sp, clip)[4]})"
            pose_at(clip, (f - a) / FPS)
        render_video(scene, out / f"{sp}-reel", segs[-1][1], on_reel)


main()
