"""Blender headless preview: the SOURCE mannequin (left) next to an R15-like block rig (right) driven by the poses of a
generated clip module (sampled by tools/anim/dump_clip.luau through PoseSample, i.e. the real consumer maths).
Right limbs are orange, left limbs blue, the head has a dark face block on its -Z front so twists and turns show.

A job with a `grip` also draws the held blade on both figures (red strip = forward edge): left from the source weapon bone,
right by the Handle rule of WeaponGrips.luau; the frames then concentrate on the strike and a top view is added.

Run: mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
       --python tools/anim/preview.py -- OUTDIR JOB_ID DUMP.json [--video]
Writes OUTDIR/<id>_front.png, <id>_side.png (3x3 contact sheets: 8 even frames and the marker frame as the last tile)
and, with --video, OUTDIR/<id>.mp4 (front view at 30 fps).
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import animmath as am  # noqa: E402
import convert as cv  # noqa: E402

COLORS = {"Right": (0.95, 0.5, 0.1, 1), "Left": (0.15, 0.45, 0.95, 1)}
SCALE = 0.338  # metres per stud, so R15 (5.2 studs) matches the 1.75 m mannequin
TILE = (420, 420)


def color_for(part):
    for side, c in COLORS.items():
        if part.startswith(side):
            return c
    return (0.7, 0.7, 0.7, 1) if part != "Head" else (0.95, 0.85, 0.3, 1)


def make_box(bpy, name, color):
    bpy.ops.mesh.primitive_cube_add(size=1.0)
    obj = bpy.context.object
    obj.name = name
    obj.color = color
    return obj


def to_blender_matrix(mathutils, rot, pos, size, offset):
    """Part-local Roblox box -> Blender world (Cvt conjugation, scaled to metres, shifted by `offset`)."""
    cvt = am.BLENDER_TO_ROBLOX
    lin = am.mmul(cvt, rot)
    m = mathutils.Matrix.Identity(4)
    for i in range(3):
        for j in range(3):
            m[i][j] = lin[i][j] * size[j] * SCALE
    p = am.mvec(cvt, pos)
    m[0][3] = p[0] * SCALE + offset[0]
    m[1][3] = p[1] * SCALE + offset[1]
    m[2][3] = (p[2] + 2.0) * SCALE + offset[2]
    return m


def add_blade(bpy, name):
    """Dark blade and red strip on the forward edge."""
    return make_box(bpy, "R15_%sBlade" % name, (0.1, 0.15, 0.3, 1)), make_box(bpy, "R15_%sEdge" % name, (0.9, 0.05, 0.05, 1))


def place_blade(mathutils, boxes, handle, hand_pos, reach, offset):
    """handle: world orientation of the Handle (blade -Z, forward edge -Y), hand_pos in studs; both Roblox axes."""
    for obj, y, size in ((boxes[0], 0.0, (0.12, 0.3, reach)), (boxes[1], -0.2, (0.14, 0.1, reach))):
        local = am.mvec(handle, (0.0, y, -reach / 2))
        obj.matrix_world = to_blender_matrix(mathutils, handle, tuple(a + b for a, b in zip(hand_pos, local)), size, offset)


def handle_from_directions(blade, edge):
    """Orientation whose -Z is `blade` and whose -Y is `edge`."""
    x = am.cross(edge, blade)
    return tuple((x[k], -edge[k], -blade[k]) for k in range(3))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    outdir, job_id, dump_path = argv[0], argv[1], argv[2]
    want_video = "--video" in argv
    os.makedirs(outdir, exist_ok=True)
    jobs = cv.load_json(os.path.join(cv.ROOT, "assets", "animations", "jobs.json"))
    job = next(j for j in jobs["clips"] if j["id"] == job_id)
    profile = cv.load_json(os.path.join(HERE, "profiles", job["profile"]))
    rec = cv.check_sources(jobs, [job])[job["source"]]  # licence gate applies to previews too
    dump = cv.load_json(dump_path)
    path = cv.source_path(rec, job)
    bpy, arm = cv.blender_import(path)
    import mathutils

    scene = bpy.context.scene
    action = bpy.data.actions[job["clip"]]
    arm.animation_data_create()
    arm.animation_data.action = action
    src_fps = scene.render.fps / scene.render.fps_base
    lo = job["frameRange"][0] if job.get("frameRange") else action.frame_range[0]

    rig = profile["r15Rig"]
    parents = {p: s["parent"] for p, s in profile["parts"].items()}
    grip = cv.job_grip(profile, job)
    boxes = {}
    for part in parents:
        boxes[part] = make_box(bpy, "R15_" + part, color_for(part))
    face = make_box(bpy, "R15_Face", (0.1, 0.1, 0.1, 1))
    if grip:
        source_blade, r15_blade = add_blade(bpy, "Source"), add_blade(bpy, "Held")
        grip_rest = cv.mat3((arm.matrix_world @ arm.data.bones[grip["bone"]].matrix_local).to_3x3())
    bpy.ops.mesh.primitive_plane_add(size=12)
    ground = bpy.context.object
    ground.color = (0.82, 0.82, 0.82, 1)
    ground.location = (0, 0, -0.002)
    for o in bpy.data.objects:
        if o.type == "MESH" and not o.name.startswith("R15_") and o is not ground:
            o.color = (0.55, 0.55, 0.6, 1)

    scene.render.engine = "BLENDER_WORKBENCH"
    shading = scene.display.shading
    shading.light = "STUDIO"
    shading.color_type = "OBJECT"
    shading.show_shadows = False
    scene.render.resolution_x, scene.render.resolution_y = TILE
    scene.render.film_transparent = False
    world = bpy.data.worlds.new("w")
    world.color = (0.95, 0.95, 0.97)
    scene.world = world

    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 4.4
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam

    views = {
        "front": {"mannequin": (-1.1, 0, 0), "r15": (1.1, 0, 0), "cam": (0, -8, 1.5), "rot": (90, 0, 0)},
        "side": {"mannequin": (0, -1.1, 0), "r15": (0, 1.1, 0), "cam": (8, 0, 1.5), "rot": (90, 0, 90)},
    }

    if grip:  # room for the blades, and the view that shows a horizontal cut
        cam_data.ortho_scale = 7.2
        views["front"].update(mannequin=(-1.8, 0, 0), r15=(1.8, 0, 0), cam=(0, -8, 1.2))
        views["side"].update(mannequin=(0, -1.8, 0), r15=(0, 1.8, 0), cam=(8, 0, 1.2))
        views["top"] = {"mannequin": (-1.8, 0, 0), "r15": (1.8, 0, 0), "cam": (0, 0, 8), "rot": (0, 0, 0)}

    recovery = job.get("recovery")

    def pose(i, view):
        v = views[view]
        t = i / dump["frameRate"]
        frame = lo + t * src_fps
        if recovery:  # the second action of the job starts where the main range ends
            past = frame - job["frameRange"][1]
            arm.animation_data.action = bpy.data.actions[recovery["clip"] if past > 0 else job["clip"]]
            frame = recovery["frameRange"][0] + past if past > 0 else frame
        whole = int(frame // 1)
        scene.frame_set(whole, subframe=frame - whole)
        arm.location = v["mannequin"]
        for o in bpy.data.objects:
            if o.type == "MESH" and o.parent is None and not o.name.startswith("R15_") and o is not ground:
                o.location = v["mannequin"]
        locals_ = {p: tuple(dump["frames"][i].get(p, [0, 0, 0, 0, 0, 0])) for p in parents}
        fk = am.r15_forward(rig, {**parents, "HumanoidRootPart": ""}, locals_)
        for part, obj in boxes.items():
            rot, p = fk[part]
            obj.matrix_world = to_blender_matrix(mathutils, rot, p, rig[part]["size"], v["r15"])
        rot, p = fk["Head"]
        sz = rig["Head"]["size"]
        fp = tuple(p[k] + sum(rot[k][j] * (0.0, 0.1, -sz[2] / 2)[j] for j in range(3)) for k in range(3))
        face.matrix_world = to_blender_matrix(mathutils, rot, fp, (0.5, 0.25, 0.12), v["r15"])
        if grip:
            rot, p = fk[grip["part"]]
            place_blade(mathutils, r15_blade, cv.handle_orientation(rot, grip), p, grip["bladeReachStuds"], v["r15"])
            bpy.context.view_layer.update()
            pm = arm.matrix_world @ arm.pose.bones[grip["bone"]].matrix
            directions = cv.source_blade(grip, grip_rest, cv.mat3(pm.to_3x3()))
            local = tuple((pm.translation[k] - v["mannequin"][k]) / SCALE for k in range(3))
            p = am.mvec(am.BLENDER_TO_ROBLOX, local)
            place_blade(mathutils, source_blade, handle_from_directions(*directions), (p[0], p[1] - 2.0, p[2]),
                        grip["bladeReachStuds"], v["mannequin"])
        cam.location = v["cam"]
        cam.rotation_euler = [x * 3.14159265 / 180 for x in v["rot"]]
        bpy.context.view_layer.update()

    def render(i, view, path_out):
        pose(i, view)
        scene.render.filepath = path_out
        scene.render.image_settings.file_format = "PNG"
        bpy.ops.render.render(write_still=True)

    count = len(dump["frames"])
    marks = dump["markers"]

    def index_of(seconds):
        return min(range(count), key=lambda i: abs(i / dump["frameRate"] - seconds))

    marker_i = index_of(marks.get("Hit", marks.get("GatheringImpact", marks.get("Impact", marks["End"]))))
    picks = [round(k * (count - 1) / 7) for k in range(8)] + [marker_i]
    if job.get("strikes"):  # combo: TrailOn and Hit of the strikes, the last Hit is the marker tile
        hits = [index_of(marks[name + str(n + 1)]) for n in range(len(job["strikes"])) for name in ("TrailOn", "Hit")]
        marker_i = hits.pop()
        picks = sorted(([0, count - 1] + hits + [round(k * (count - 1) / 4) for k in (1, 2, 3)])[:8]) + [marker_i]
    elif grip:
        on, off = index_of(marks["TrailOn"]), index_of(marks["TrailOff"])
        picks = [0, on // 2, on, marker_i - 1, marker_i + 1, off, (off + count - 1) // 2, count - 1, marker_i]
    tmp = os.path.join(outdir, "tmp_" + job_id.replace(".", "_"))
    os.makedirs(tmp, exist_ok=True)
    import numpy as np

    for view in views:
        tiles = []
        for n, i in enumerate(picks):
            fp = os.path.join(tmp, "%s_%02d.png" % (view, n))
            render(i, view, fp)
            img = bpy.data.images.load(fp)
            arr = np.array(img.pixels[:], dtype=np.float32).reshape(TILE[1], TILE[0], 4)
            bpy.data.images.remove(img)
            if n == 8:  # marker tile: red frame
                arr[:6, :, :3] = (1, 0, 0)
                arr[-6:, :, :3] = (1, 0, 0)
                arr[:, :6, :3] = (1, 0, 0)
                arr[:, -6:, :3] = (1, 0, 0)
            tiles.append(arr)
        rows = [np.concatenate(tiles[r * 3:(r + 1) * 3], axis=1) for r in (2, 1, 0)]  # image rows are bottom-up
        sheet = np.concatenate(rows, axis=0)
        out = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0])
        out.pixels.foreach_set(sheet.ravel())
        out.filepath_raw = os.path.join(outdir, "%s_%s.png" % (job_id.replace(".", "_"), view))
        out.file_format = "PNG"
        out.save()
        print("sheet", out.filepath_raw, "frames", picks, "marker tile = last, frame", marker_i)
    if want_video:
        frames_dir = os.path.join(tmp, "video")
        os.makedirs(frames_dir, exist_ok=True)
        for i in range(count):
            render(i, "front", os.path.join(frames_dir, "f%04d.png" % i))
        print("video frames", frames_dir, count)


if __name__ == "__main__":
    main()
