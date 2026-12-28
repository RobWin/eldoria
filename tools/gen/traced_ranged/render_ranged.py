"""Preview renders of the traced toy ranged weapons (Blender's bundled Python only, PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/traced_ranged/render_ranged.py -- views <asset id> [...]
  blender ... --python tools/gen/traced_ranged/render_ranged.py -- overview <out.png> <asset id> [...]

`views` writes assets/previews/<id>/{front,side,rear,three-quarter}.png and four-view.png (Workbench, vertex colours,
orthographic). Bows: front = profile seen from build +X (the arrow-shelf side, raw -X), side = from build -Z (the string
side, the archer's view), rear = from build -X. Crossbows: front = profile from build +X, side = TOP view from build +Z (the
flight groove side, shows the prod), rear = from build -X. `overview` puts all weapons side by side at one common scale
(bows in profile, crossbows in top view with the muzzle up). Previews are gitignored.
"""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[3]
VIEWS = {"bow": [("front", (1, 0, 0)), ("side", (0, 0, -1)), ("rear", (-1, 0, 0)), ("three-quarter", (1, 0.3, -0.8))],
         "crossbow": [("front", (1, 0, 0)), ("side", (0, 0, 1)), ("rear", (-1, 0, 0)), ("three-quarter", (1, 0.7, 0.9))]}


def kind_of(asset_id):
    return "crossbow" if "crossbow" in asset_id else "bow"


def load(asset_id):
    blend = REPO / f"assets/source/{asset_id}.blend"
    before = set(bpy.data.objects)
    bpy.ops.wm.append(directory=str(blend) + "/Object/", filename="Handle")
    obj = next(o for o in bpy.data.objects if o not in before)
    if obj.name not in bpy.context.scene.objects:
        bpy.context.scene.collection.objects.link(obj)
    return obj


def setup(res, ortho, centre, direction, up_hint=(0.0, 1.0, 0.0)):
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
    xc = Vector(up_hint).cross(d).normalized()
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


def bounds(obj):
    pts = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    return [min(p[i] for p in pts) for i in range(3)], [max(p[i] for p in pts) for i in range(3)]


def sheet(out, names):
    import numpy as np
    imgs = [bpy.data.images.load(str(out / f"{n}.png")) for n in names]
    w, h = imgs[0].size
    arrs = []
    for im in imgs:
        a = np.empty(w * h * 4, dtype=np.float32)
        im.pixels.foreach_get(a)
        arrs.append(a.reshape(h, w, 4))
    img = bpy.data.images.new("sheet", w * len(imgs), h)
    img.pixels.foreach_set(np.concatenate(arrs, axis=1).ravel())
    img.filepath_raw = str(out / "four-view.png")
    img.file_format = "PNG"
    img.save()


def views(ids):
    for asset_id in ids:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        obj = load(asset_id)
        bpy.context.view_layer.update()
        lo, hi = bounds(obj)
        out = REPO / f"assets/previews/{asset_id}"
        out.mkdir(parents=True, exist_ok=True)
        centre = tuple((a + b) / 2 for a, b in zip(lo, hi))
        kind = kind_of(asset_id)
        names = []
        for name, d in VIEWS[kind]:
            names.append(name)
            span = max(hi[i] - lo[i] for i in range(3)) * 1.1
            res = (600, 900) if kind == "bow" else (800, 800)
            hint = (0.0, 1.0, 0.0)
            if kind == "crossbow":
                span = max(hi[1] - lo[1], hi[0] - lo[0]) * 1.1 if name == "side" else span
            cam = setup(res, span if kind == "crossbow" else (hi[1] - lo[1]) * 1.08, centre, d, hint)
            bpy.context.scene.render.filepath = str(out / f"{name}.png")
            bpy.ops.render.render(write_still=True)
            bpy.data.objects.remove(cam)
        sheet(out, names)
        print("VIEWS", asset_id, out)


def overview(out, ids):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objs, x, gap = [], 0.0, 0.06
    for asset_id in ids:
        o = load(asset_id)
        if kind_of(asset_id) == "crossbow":
            o.rotation_euler = (0.0, math.pi / 2, 0.0)  # build +Z (groove side) faces the camera at +X, muzzle stays up
        bpy.context.view_layer.update()
        lo, hi = bounds(o)
        # screen right is build -Z: put each object's width range [lo_z, hi_z] to the left of the previous one
        o.location.z = x - hi[2]
        bpy.context.view_layer.update()
        lo, hi = bounds(o)
        x = lo[2] - gap
        objs.append(o)
    los, his = zip(*(bounds(o) for o in objs))
    lo = [min(b[i] for b in los) for i in range(3)]
    hi = [max(b[i] for b in his) for i in range(3)]
    height, width = hi[1] - lo[1], hi[2] - lo[2]
    res_y = 1000
    res_x = max(600, int(res_y * (width + 0.1) / (height * 1.06)))
    centre = (0.0, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2)
    setup((res_x, res_y), max(height * 1.06 * res_x / res_y, width + 0.1), centre, (1, 0, 0))
    bpy.context.scene.render.filepath = str(out)
    bpy.ops.render.render(write_still=True)
    print("OVERVIEW", out, res_x, res_y)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    if argv[0] == "views":
        views(argv[1:])
    elif argv[0] == "overview":
        overview(Path(argv[1]), argv[2:])
    else:
        raise SystemExit("usage: views <ids> | overview <out.png> <ids>")


main()
