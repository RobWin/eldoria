"""Textured review renders of vegetation blends: front, side, top and three-quarter per id plus one contact sheet.
blender --background --factory-startup --disable-autoexec --python tools/gen/veg_preview.py -- --out assets/previews/veg [--lod N] [--size 480] id id ...
Writes <out>/<id>/{front,side,top,three-quarter}.png and <out>/sheet-<name>.png (rows = ids, columns = the four views)."""
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

REPO = Path(__file__).resolve().parents[2]


def setup_scene(scene, size):
    r = scene.render
    r.resolution_x = r.resolution_y = size
    r.image_settings.file_format = "PNG"
    r.film_transparent = False
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "CYCLES"):
        try:
            r.engine = eng
            break
        except TypeError:
            continue
    if r.engine == "CYCLES":
        scene.cycles.samples = 24
        scene.cycles.device = "CPU"
    world = bpy.data.worlds.new("veg-world")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.62, 0.72, 0.85, 1)
    bg.inputs[1].default_value = 1.0
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 4.0
    sun.angle = math.radians(8)
    so = bpy.data.objects.new("sun", sun)
    scene.collection.objects.link(so)
    so.rotation_euler = (math.radians(50), math.radians(8), math.radians(35))
    fill = bpy.data.lights.new("fill", "SUN")
    fill.energy = 0.8
    fo = bpy.data.objects.new("fill", fill)
    scene.collection.objects.link(fo)
    fo.rotation_euler = (math.radians(65), 0, math.radians(215))
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    return cam


def ground(scene, rad):
    bpy.ops.mesh.primitive_circle_add(vertices=48, radius=rad, fill_type="NGON", location=(0, 0, -0.001))
    g = bpy.context.object
    m = bpy.data.materials.new("ground")
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.2, 0.3, 0.1, 1)
    m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    g.data.materials.append(m)
    g.name = "preview-ground"
    return g


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    out = Path(argv[argv.index("--out") + 1]) if "--out" in argv else REPO / "assets/previews/veg"
    out = out if out.is_absolute() else REPO / out
    size = int(argv[argv.index("--size") + 1]) if "--size" in argv else 480
    lod = int(argv[argv.index("--lod") + 1]) if "--lod" in argv else 0
    name = argv[argv.index("--name") + 1] if "--name" in argv else "all"
    skip = {"--out", "--size", "--lod", "--name"}
    ids, i = [], 0
    while i < len(argv):
        if argv[i] in skip:
            i += 2
            continue
        ids.append(argv[i])
        i += 1
    rows = []
    for id_ in ids:
        bpy.ops.wm.open_mainfile(filepath=str(REPO / "assets/source" / f"{id_}.blend"))
        scene = bpy.context.scene
        meshes = []
        for o in bpy.data.objects:
            if o.type != "MESH":
                continue
            lv = o.get("eldoria_lod")
            vis = (lv == lod) if lod else (lv is None and "COL" not in o.name)
            o.hide_render = not vis
            if vis:
                meshes.append(o)
        pts = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
        lo = Vector([min(p[i] for p in pts) for i in range(3)])
        hi = Vector([max(p[i] for p in pts) for i in range(3)])
        centre = (lo + hi) / 2
        ext = max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)
        cam = setup_scene(scene, size)
        ground(scene, ext * 0.9)
        views = [("front", (0, -1, 0.12), "ORTHO"), ("side", (1, 0, 0.12), "ORTHO"), ("top", (0, -0.001, 1), "ORTHO"), ("three-quarter", (1, -1, 0.55), "PERSP")]
        imgs = []
        for vname, vec, typ in views:
            cam.data.type = typ
            d = Vector(vec).normalized()
            if typ == "ORTHO":
                cam.data.ortho_scale = ext * 1.12
                cam.location = centre + d * ext * 3
            else:
                cam.data.lens = 45
                cam.data.sensor_width = 36
                cam.location = centre + d * ext * 1.85
            cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()
            p = out / id_ / (vname + ("" if not lod else f"-lod{lod}") + ".png")
            p.parent.mkdir(parents=True, exist_ok=True)
            scene.render.filepath = str(p)
            bpy.ops.render.render(write_still=True)
            im = bpy.data.images.load(str(p), check_existing=False)
            a = np.array(im.pixels[:]).reshape(size, size, 4)[:, :, :3]
            imgs.append(a)
            bpy.data.images.remove(im)
        rows.append(np.concatenate(imgs, axis=1))
        print("RENDERED", id_)
    if rows:
        sheet = np.concatenate(rows[::-1], axis=0)   # Blender pixel rows run bottom-up
        h, w = sheet.shape[:2]
        im = bpy.data.images.new("sheet", w, h)
        rgba = np.ones((h, w, 4))
        rgba[:, :, :3] = sheet
        im.pixels = rgba.ravel().tolist()
        im.filepath_raw = str(out / f"sheet-{name}.png")
        im.file_format = "PNG"
        im.save()
        print("SHEET", out / f"sheet-{name}.png")


main()
