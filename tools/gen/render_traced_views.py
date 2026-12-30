"""Preview renders of built traced toy weapons (Blender's bundled Python only, PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/render_traced_views.py -- views <asset id> [<asset id> ...]
  blender ... --python tools/gen/render_traced_views.py -- edge <asset id> [<asset id> ...]     (edge.png from build +Z)
  blender ... --python tools/gen/render_traced_views.py -- overview <out.png> <asset id> [<asset id> ...]

`views` writes assets/previews/<id>/{front,side,rear,three-quarter}.png (Workbench, vertex colours, orthographic, front =
broad face seen from +X, side = from build -Z, the cutting edge side). `overview` puts all weapons side by side at one
common scale (front view, grip origins on one line). Previews are gitignored.
"""

import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
VIEWS = [("front", (1, 0, 0)), ("side", (0, 0, -1)), ("rear", (-1, 0, 0)), ("three-quarter", (1, 0.3, -0.8))]


def load(asset_id, offset_z=0.0):
    blend = REPO / f"assets/source/{asset_id}.blend"
    before = set(bpy.data.objects)
    bpy.ops.wm.append(directory=str(blend) + "/Object/", filename="Handle")
    obj = next(o for o in bpy.data.objects if o not in before)
    bpy.context.scene.collection.objects.link(obj) if obj.name not in bpy.context.scene.objects else None
    obj.location = (0.0, 0.0, offset_z)
    return obj


def setup(res, ortho, centre, direction, flat=False):
    scene = bpy.context.scene
    world = bpy.data.worlds.new("w")
    world.color = (0.30, 0.32, 0.38)
    scene.world = world
    cd = bpy.data.cameras.new("c")
    cd.type, cd.ortho_scale, cd.clip_start, cd.clip_end = "ORTHO", ortho, 0.01, 30
    cam = bpy.data.objects.new("c", cd)
    scene.collection.objects.link(cam)
    d = Vector(direction).normalized()
    cam.location = Vector(centre) + d * 6.0
    xc = Vector((0.0, 1.0, 0.0)).cross(d).normalized()
    yc = d.cross(xc)
    cam.rotation_euler = Matrix((xc, yc, d)).transposed().to_euler()
    scene.camera = cam
    r = scene.render
    r.engine = "BLENDER_WORKBENCH"
    r.resolution_x, r.resolution_y, r.resolution_percentage = res[0], res[1], 100
    r.image_settings.file_format, r.image_settings.color_mode = "PNG", "RGB"
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "VERTEX"
    try:
        sh.studio_light = "paint.sl"
    except TypeError:
        pass
    sh.show_specular_highlight = False
    sh.show_cavity = sh.show_shadows = sh.show_object_outline = False
    scene.display.render_aa = "8"
    return cam


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def bounds(obj):
    pts = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    return [min(p[i] for p in pts) for i in range(3)], [max(p[i] for p in pts) for i in range(3)]


def sheet(out):
    """four-view.png: the four renders side by side (front, side, rear, three-quarter)."""
    import numpy as np
    imgs = [bpy.data.images.load(str(out / f"{n}.png")) for n, _ in VIEWS]
    w, h = imgs[0].size
    arrs = []
    for im in imgs:
        a = np.empty(w * h * 4, dtype=np.float32)
        im.pixels.foreach_get(a)
        arrs.append(a.reshape(h, w, 4))
    sheet_img = bpy.data.images.new("sheet", w * len(imgs), h)
    sheet_img.pixels.foreach_set(np.concatenate(arrs, axis=1).ravel())
    sheet_img.filepath_raw = str(out / "four-view.png")
    sheet_img.file_format = "PNG"
    sheet_img.save()


def views(ids):
    for asset_id in ids:
        reset()
        obj = load(asset_id)
        bpy.context.view_layer.update()
        lo, hi = bounds(obj)
        out = REPO / f"assets/previews/{asset_id}"
        out.mkdir(parents=True, exist_ok=True)
        centre = ((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2)
        for name, d in VIEWS:
            cam = setup((600, 900), (hi[1] - lo[1]) * 1.08, centre, d)
            bpy.context.scene.render.filepath = str(out / f"{name}.png")
            bpy.ops.render.render(write_still=True)
            bpy.data.objects.remove(cam)
        sheet(out)
        print("VIEWS", asset_id, out)


def edge(ids):
    """edge.png: the weapon seen from build +Z (the cutting-edge side of a cleaver, whose edge is on +Z; `side` shows its back)."""
    for asset_id in ids:
        reset()
        obj = load(asset_id)
        bpy.context.view_layer.update()
        lo, hi = bounds(obj)
        out = REPO / f"assets/previews/{asset_id}"
        out.mkdir(parents=True, exist_ok=True)
        centre = ((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2)
        setup((600, 900), (hi[1] - lo[1]) * 1.08, centre, (0, 0, 1))
        bpy.context.scene.render.filepath = str(out / "edge.png")
        bpy.ops.render.render(write_still=True)
        print("EDGE", asset_id, out / "edge.png")


def overview(out, ids):
    reset()
    objs, z, gap = [], 0.0, 0.05
    for asset_id in ids:
        probe = load(asset_id, 0.0)
        bpy.context.view_layer.update()
        lo, hi = bounds(probe)
        # place so that the mesh occupies z in [z - width, z] ... right in the front view is -Z
        probe.location.z = z - hi[2]
        objs.append(probe)
        z = z - hi[2] + lo[2] - gap
    bpy.context.view_layer.update()
    los, his = zip(*(bounds(o) for o in objs))
    lo = [min(b[i] for b in los) for i in range(3)]
    hi = [max(b[i] for b in his) for i in range(3)]
    height = hi[1] - lo[1]
    width = hi[2] - lo[2]
    res_y = 1000
    res_x = max(600, int(res_y * (width + 0.1) / (height * 1.06)))
    centre = (0.0, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2)
    setup((res_x, res_y), max(height * 1.06 * res_x / res_y, width + 0.1), centre, (1, 0, 0))  # ortho_scale spans the longer image side
    bpy.context.scene.render.filepath = str(out)
    bpy.ops.render.render(write_still=True)
    print("OVERVIEW", out, res_x, res_y)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    if argv[0] == "views":
        views(argv[1:])
    elif argv[0] == "edge":
        edge(argv[1:])
    elif argv[0] == "overview":
        overview(Path(argv[1]), argv[2:])
    else:
        raise SystemExit("usage: views <ids> | edge <ids> | overview <out.png> <ids>")


main()
