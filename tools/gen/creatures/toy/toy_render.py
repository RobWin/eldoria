"""Review renders and picture sheets for the toy animals (Blender's bundled Python, writes PNG only).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python toy_render.py -- \
    views --blend FILE --out DIR [--views front,side,rear,threequarter] [--prefix P] [--res 900x900] [--zoom head]
  ... -- sheet --out FILE --cols N --cell 700x700 --tile "path|label[|x0,y0,x1,y1]" [--tile ...] [--title T]

A tile crop is given in pixels from the top left. Reference pictures stay outside the repository.
"""
import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.dont_write_bytecode = True
STUD_M = 0.28
NAVY = (0.012, 0.024, 0.05)
# animal faces -Y: "side" shows the head on the left, "threequarter" on the right, like the design sheets
DIRS = {"front": (0, -1, 0.03), "side": (1, 0, 0.03), "rear": (0, 1, 0.03), "threequarter": (-0.75, -1, 0.12),
        "top": (0, 0.001, 1), "bottom": (0, -0.001, -1), "rearquarter": (0.8, 1, 0.3)}


def scene_setup(res, samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples, sc.cycles.use_denoising = samples, True
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.resolution_percentage = 100
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    return sc


def sun(name, energy, angle, colour):
    ob = bpy.data.objects.new(name, bpy.data.lights.new(name, "SUN"))
    ob.data.energy, ob.data.angle, ob.data.color = energy, math.radians(angle), colour
    bpy.context.scene.collection.objects.link(ob)
    return ob


def aim(ob, d):
    ob.rotation_euler = Vector(d).to_track_quat("Z", "Y").to_euler()  # local +Z points back to the source


def review_world(sc):
    """Soft blue-white ambient light, but a dark navy backdrop for the camera."""
    sc.world = world = bpy.data.worlds.new("Review")
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out, mix = nt.nodes.new("ShaderNodeOutputWorld"), nt.nodes.new("ShaderNodeMixShader")
    path, amb, back = (nt.nodes.new(n) for n in ("ShaderNodeLightPath", "ShaderNodeBackground", "ShaderNodeBackground"))
    amb.inputs[0].default_value, amb.inputs[1].default_value = (0.86, 0.92, 1, 1), 0.5
    back.inputs[0].default_value, back.inputs[1].default_value = (*NAVY, 1), 1.0
    nt.links.new(path.outputs["Is Camera Ray"], mix.inputs[0])
    nt.links.new(amb.outputs[0], mix.inputs[1])
    nt.links.new(back.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])


def views(a):
    bpy.ops.wm.open_mainfile(filepath=str(Path(a.blend).resolve()))
    res = tuple(int(x) for x in a.res.split("x"))
    sc = scene_setup(res, a.samples)
    for o in list(bpy.data.objects):
        if o.type in ("LIGHT", "CAMERA"):
            bpy.data.objects.remove(o)
    review_world(sc)
    key, fill = sun("Key", 2.5, 12, (1, 0.96, 0.9)), sun("Fill", 0.6, 60, (0.85, 0.92, 1))
    pts = [o.matrix_world @ v.co for o in bpy.data.objects if o.type == "MESH"
           and (a.zoom != "head" or o.name.endswith("_Head")) for v in o.data.vertices]
    if a.zoom == "head":  # face only: skip the neck and the antler crown
        pts = [p for p in pts if 4.4 * STUD_M < p.z < 6.6 * STUD_M and p.y < -2.0 * STUD_M]
    c = (Vector([min(p[i] for p in pts) for i in range(3)]) + Vector([max(p[i] for p in pts) for i in range(3)])) / 2
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type, cam.data.clip_end = "ORTHO", 1000
    aspect = res[0] / res[1]
    for name in a.views.split(","):
        d = Vector(DIRS[name]).normalized()
        right = Vector((0, 0, 1)).cross(d).normalized()
        up = d.cross(right)
        xs, ys = [(p - c).dot(right) for p in pts], [(p - c).dot(up) for p in pts]
        w, h = max(xs) - min(xs), max(ys) - min(ys)
        cam.data.ortho_scale = max(w, h * aspect) * 1.08 / min(aspect, 1)
        cam.location = c + right * (max(xs) + min(xs)) / 2 + up * (max(ys) + min(ys)) / 2 + d * 50
        cam.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
        aim(key, d + up * 0.9 - right * 0.7)
        aim(fill, d * 0.6 + right + up * 0.1)
        sc.render.filepath = str(Path(a.out).resolve() / f"{a.prefix}{name}.png")
        bpy.ops.render.render(write_still=True)
        print("VIEW", sc.render.filepath)


def emission(name, image=None, colour=(1, 1, 1)):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    e, o = nt.nodes.new("ShaderNodeEmission"), nt.nodes.new("ShaderNodeOutputMaterial")
    e.inputs[0].default_value = (*colour, 1)
    if image:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = image
        nt.links.new(t.outputs[0], e.inputs[0])
    nt.links.new(e.outputs[0], o.inputs[0])
    return m


def sheet(a):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    cw, ch = (int(x) for x in a.cell.split("x"))
    label, gap, title = a.label_px, 14, (90 if a.title else 0)
    rows = math.ceil(len(a.tile) / a.cols)
    w, h = a.cols * (cw + gap) + gap, rows * (ch + label + gap) + gap + title
    sc = scene_setup((w, h), 16)
    sc.cycles.use_denoising = False
    sc.world = bpy.data.worlds.new("W")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.004, 0.009, 0.02, 1)
    gold = emission("Text", colour=(1, 0.86, 0.55))
    link = sc.collection.objects.link

    def text(s, x, y, size):
        cu = bpy.data.curves.new("T", "FONT")
        cu.body, cu.size, cu.align_x, cu.align_y = s, size, "CENTER", "CENTER"
        cu.materials.append(gold)
        ob = bpy.data.objects.new("T", cu)
        ob.location = (x, -y, 1)
        link(ob)
    if a.title:
        text(a.title, w / 2, title / 2 + 4, 56)
    for i, spec in enumerate(a.tile):
        f = spec.split("|")
        im = bpy.data.images.load(str(Path(f[0]).resolve()))
        iw, ih = im.size
        x0, y0, x1, y1 = (int(v) for v in f[2].split(",")) if len(f) > 2 and f[2] else (0, 0, iw, ih)
        k = min(cw / (x1 - x0), ch / (y1 - y0))
        pw, ph = (x1 - x0) * k, (y1 - y0) * k
        r, c = divmod(i, a.cols)
        cx, top = gap + c * (cw + gap) + cw / 2, title + gap + r * (ch + label + gap)
        cy = top + label + ch / 2
        me = bpy.data.meshes.new("P")
        me.from_pydata([(cx + sx * pw / 2, -cy + sy * ph / 2, 0) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))],
                       [], [(0, 1, 2, 3)])
        uv = me.uv_layers.new()
        for li, (ux, uy) in enumerate(((x0, y1), (x1, y1), (x1, y0), (x0, y0))):
            uv.data[li].uv = (ux / iw, 1 - uy / ih)
        me.materials.append(emission("I", im))
        link(bpy.data.objects.new("P", me))
        text(f[1], cx, top + label / 2, label * 0.72)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    link(cam)
    sc.camera = cam
    cam.data.type, cam.data.ortho_scale = "ORTHO", max(w, h)
    cam.location = (w / 2, -h / 2, 10)
    sc.render.filepath = str(Path(a.out).resolve())
    bpy.ops.render.render(write_still=True)
    print("SHEET", sc.render.filepath, w, h)


def main():
    ap = argparse.ArgumentParser(prog="toy_render.py")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("views")
    p.add_argument("--blend", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--views", default="front,side,rear,threequarter")
    p.add_argument("--prefix", default="")
    p.add_argument("--res", default="900x900")
    p.add_argument("--samples", type=int, default=48)
    p.add_argument("--zoom", default=None, choices=["head"])
    p.set_defaults(fn=views)
    p = sub.add_parser("sheet")
    p.add_argument("--out", required=True)
    p.add_argument("--cols", type=int, default=3)
    p.add_argument("--cell", default="700x700")
    p.add_argument("--label-px", type=int, default=64)
    p.add_argument("--title", default="")
    p.add_argument("--tile", action="append", required=True)
    p.set_defaults(fn=sheet)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    a.fn(a)


main()
