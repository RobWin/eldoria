"""Coloured preview renders of the toy nature kit (vertex colours shown; `assets prepare` renders ignore them).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_nature_render.py -- [--out DIR] [--reference FILE] [--parts] [--scene] [--overview] [--compare]

Reads assets/export/<id>.glb (what a game import would get, so COLOR_0 is what is rendered). Output is NOT committed:
default folder %USERPROFILE%/Documents/EldoriaBackup/toy-nature-preview. Per asset: front/side/rear/three-quarter,
plus uebersicht.png, szene.png and vergleich.png (reference picture next to szene.png).
"""
from __future__ import annotations

import math
import os
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
IDS = ["env-toy-oak-a", "env-toy-spruce-a", "env-toy-bush-a", "env-toy-grass-tuft-a", "env-toy-flower-white-a", "env-toy-rock-chunk-a",
       "env-toy-paving-flagstone", "env-toy-ground-dirt-path", "env-toy-ground-grass"]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = Path(argv[argv.index("--out") + 1]) if "--out" in argv else Path(os.path.expanduser("~/Documents/EldoriaBackup/toy-nature-preview"))
REF = argv[argv.index("--reference") + 1] if "--reference" in argv else os.path.expanduser("~/Documents/EldoriaBackup/robelior-design/ingame-wald-ruine.webp")
SAMPLES = int(argv[argv.index("--samples") + 1]) if "--samples" in argv else 40
OUT.mkdir(parents=True, exist_ok=True)


_MAT = {}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _MAT.clear()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = False
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    return sc


def world(sc, sky=(0.45, 0.62, 0.95), strength=1.0):
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = nt.nodes["Background"]
    bg.inputs[0].default_value = (*sky, 1)
    bg.inputs[1].default_value = 1.0
    if strength != 1.0:                                   # camera sees the saturated sky, the lighting uses a brighter one
        amb = nt.nodes.new("ShaderNodeBackground")
        amb.inputs[0].default_value = (*sky, 1)
        amb.inputs[1].default_value = strength
        lp = nt.nodes.new("ShaderNodeLightPath")
        mix = nt.nodes.new("ShaderNodeMixShader")
        nt.links.new(lp.outputs["Is Camera Ray"], mix.inputs[0])
        nt.links.new(amb.outputs[0], mix.inputs[1])
        nt.links.new(bg.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], nt.nodes["World Output"].inputs[0])


def sun(sc, strength=3.0, rot=(math.radians(48), 0, math.radians(35))):
    d = bpy.data.lights.new("sun", "SUN")
    d.energy = strength
    d.angle = math.radians(6)
    o = bpy.data.objects.new("sun", d)
    sc.collection.objects.link(o)
    o.rotation_euler = rot


def render_material():
    """Vertex colour (sRGB values stored as float) -> linear, so the render shows the intended sRGB colours."""
    if "m" in _MAT:
        return _MAT["m"]
    m = bpy.data.materials.new("render")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    attr = nt.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "Color"
    gamma = nt.nodes.new("ShaderNodeGamma")
    gamma.inputs["Gamma"].default_value = 2.2
    nt.links.new(attr.outputs["Color"], gamma.inputs["Color"])
    nt.links.new(gamma.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.95
    _MAT["m"] = m
    return m


def import_glb(aid):
    """Import the exported GLB; returns the (single) mesh object with the render material and its COLOR_0 attribute."""
    path = REPO / "assets" / "export" / f"{aid}.glb"
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    new = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    assert len(new) == 1, f"{aid}: {len(new)} mesh objects"
    o = new[0]
    for e in [x for x in bpy.data.objects if x not in before and x.type != "MESH"]:
        bpy.data.objects.remove(e)
    o.parent = None
    o.matrix_world = Matrix.Identity(4)
    me = o.data
    names = [a.name for a in me.color_attributes]
    assert names, f"{aid}: no vertex colour attribute after import (COLOR_0 missing)"
    me.color_attributes.active_color = me.color_attributes[0]
    # the attribute node needs the real name
    render_material().node_tree.nodes["Attribute"].attribute_name = names[0]
    me.materials.clear()
    me.materials.append(render_material())
    me.shade_flat()
    return o


def link(sc, o):
    if o.name not in sc.collection.objects:
        sc.collection.objects.link(o)


def floor(sc, size=400, col=(0.78, 0.8, 0.82)):
    bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, -0.02))
    f = bpy.context.object
    m = bpy.data.materials.new("floor")
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*col, 1)
    m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1
    f.data.materials.append(m)
    return f


def camera(sc, loc, target, lens=35, ortho=None):
    cd = bpy.data.cameras.new("cam")
    cd.lens = lens
    if ortho:
        cd.type = "ORTHO"
        cd.ortho_scale = ortho
    cam = bpy.data.objects.new("cam", cd)
    sc.collection.objects.link(cam)
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    cd.clip_end = 5000
    sc.camera = cam
    return cam


def render(sc, path, w, h):
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def render_parts():
    for aid in IDS:
        sc = reset()
        world(sc, (0.85, 0.87, 0.9), 1.0)
        sun(sc, 2.4)
        o = import_glb(aid)
        sc.collection.objects.link(o) if o.name not in sc.collection.objects else None
        pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
        lo = Vector(tuple(min(p[i] for p in pts) for i in range(3)))
        hi = Vector(tuple(max(p[i] for p in pts) for i in range(3)))
        ctr = (lo + hi) / 2
        size = (hi - lo).length
        floor(sc, size * 6)
        for name, vec in (("front", (0, -1, 0.12)), ("side", (1, 0, 0.12)), ("rear", (0, 1, 0.12)), ("three-quarter", (1, -1, 0.6)), ("top", (0, -0.25, 1))):
            for c in [x for x in sc.objects if x.type == "CAMERA"]:
                bpy.data.objects.remove(c)
            camera(sc, ctr + Vector(vec).normalized() * size * 2.2, ctr, ortho=size * 1.15)
            render(sc, OUT / f"{aid}-{name}.png", 640, 640)
        print("parts", aid)


# ------------------------------------------------------------------ scene
def instance(sc, aid, loc, yaw=0.0, scale=1.0, cache={}):
    if aid not in cache:
        src = import_glb(aid)
        src.hide_render = True
        src.location = (0, 0, -500)
        link(sc, src)
        cache[aid] = src
    o = bpy.data.objects.new(aid, cache[aid].data)
    sc.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (0, 0, yaw)
    o.scale = (scale, scale, scale)
    return o


def dummy(sc, loc=(0, 0, 0)):
    m = bpy.data.materials.new("dummy")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0.1, 0.105, 0.12, 1)
    b.inputs["Roughness"].default_value = 0.8
    parts = [((0, 0, 3.0), (1.9, 1.0, 2.0)), ((0, 0, 4.5), (1.0, 1.0, 1.0)), ((-1.45, 0, 3.0), (0.9, 0.9, 2.0)), ((1.45, 0, 3.0), (0.9, 0.9, 2.0)),
             ((-0.5, 0, 1.0), (0.9, 0.9, 2.0)), ((0.5, 0, 1.0), (0.9, 0.9, 2.0))]
    objs = []
    for c, s in parts:
        bpy.ops.mesh.primitive_cube_add(size=1, location=(loc[0] + c[0], loc[1] + c[1], loc[2] + c[2]))
        o = bpy.context.object
        o.scale = s
        o.data.materials.append(m)
        objs.append(o)
    return objs


def cloud(sc, x, y, z, s, mat):
    for dx, dz, w, h in ((0, 0, 1.0, 0.35), (0.35, 0.3, 0.6, 0.3), (-0.4, 0.2, 0.5, 0.25)):
        bpy.ops.mesh.primitive_cube_add(size=1, location=(x + dx * s * 40, y, z + dz * s * 14))
        o = bpy.context.object
        o.scale = (w * s * 40, s * 12, h * s * 14)
        o.data.materials.append(mat)
        o.visible_shadow = False


def render_scene():
    sc = reset()
    world(sc, (0.30, 0.55, 1.0), 2.6)
    sun(sc, 3.4, (math.radians(58), 0, math.radians(-28)))
    sc.objects["sun"].data.color = (1.0, 0.94, 0.82)
    rng = random.Random(7)
    # path: flagstone first, then wide dirt that curves right; every tile row overlaps the next, so no gaps
    flag = {(i, j) for i in (-1, 0) for j in (-2, -1, 0, 1)}
    dirt = {(i, j) for i in (-1, 0) for j in (2, 3)} | {(i, j) for i in (0, 1) for j in (4, 5)} | {(i, j) for i in (1, 2) for j in (6, 7)} \
        | {(i, j) for i in (2, 3) for j in (8, 9)} | {(i, j) for i in (3, 4) for j in (10, 11)} | {(i, j) for i in (4, 5) for j in (12, 13)}
    for i in range(-14, 15):
        for j in range(-2, 22):
            k = (i, j)
            aid = "env-toy-paving-flagstone" if k in flag else "env-toy-ground-dirt-path" if k in dirt else "env-toy-ground-grass"
            instance(sc, aid, (i * 8, j * 8, 0), 0.0 if aid == "env-toy-paving-flagstone" else math.radians(90 * rng.randint(0, 3)))
    # background floor so the horizon is never bare
    bpy.ops.mesh.primitive_plane_add(size=3000, location=(0, 800, -0.05))
    gm = bpy.data.materials.new("far")
    gm.use_nodes = True
    gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.13, 0.31, 0.05, 1)
    bpy.context.object.data.materials.append(gm)
    r2 = random.Random(21)

    def pathx(y):
        return -4 + max(0.0, (y - 24)) * 0.55
    # trees everywhere off the path: dense, oaks and spruces
    for y in range(8, 200, 12):
        for x in range(-130, 131, 14):
            xx, yy = x + r2.uniform(-4, 4) + (4.5 if (y // 9) % 2 else 0), y + r2.uniform(-3, 3)
            if abs(xx - pathx(yy)) < (30 if yy < 90 else 20) or (yy < 18 and abs(xx + 4) < 36):
                continue
            kind = "env-toy-oak-a" if r2.random() < 0.35 else "env-toy-spruce-a"
            instance(sc, kind, (xx, yy, 0), r2.uniform(0, 6.28), r2.uniform(0.85, 1.3))
    for x, y in ((-34, 6), (-40, -2), (26, 12), (32, 2)):            # close trees framing the view
        instance(sc, "env-toy-oak-a" if x < 0 else "env-toy-spruce-a", (x, y, 0), r2.uniform(0, 6.28), 1.1)
    for x, y in ((-14, 6), (-17, 18), (14, 14), (26, 30), (-20, 34), (6, 24)):
        instance(sc, "env-toy-bush-a", (x, y, 0), r2.uniform(0, 6.28), r2.uniform(0.9, 1.2))
    for _ in range(70):
        x, y = r2.uniform(-40, 40), r2.uniform(-8, 70)
        if abs(x - pathx(y)) < 9:
            continue
        instance(sc, "env-toy-grass-tuft-a", (x, y, 0), r2.uniform(0, 6.28), r2.uniform(1.0, 1.6))
    for x, y in ((-12, 2.5), (11, 3), (-13, 11), (15, 16), (-15, 22), (-10, -4), (13, -4), (19, 26)):
        instance(sc, "env-toy-flower-white-a", (x, y, 0), r2.uniform(0, 6.28), 1.2)
    for x, y, s in ((-20, 12, 1.5), (-13, 26, 1.0), (21, 18, 1.4), (24, 36, 1.2), (-26, 40, 1.4)):
        instance(sc, "env-toy-rock-chunk-a", (x, y, 0), r2.uniform(0, 6.28), s)
    dummy(sc, (-4, 0, 0.5))
    cm = bpy.data.materials.new("cloud")
    cm.use_nodes = True
    nt = cm.node_tree
    nt.nodes.clear()
    e = nt.nodes.new("ShaderNodeEmission")
    e.inputs[0].default_value = (1, 1, 1, 1)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(e.outputs[0], out.inputs[0])
    for x, y, z, s in ((-60, 420, 130, 1.6), (40, 460, 160, 1.3), (110, 380, 120, 1.0), (-130, 400, 150, 1.2)):
        cloud(sc, x, y, z, s, cm)
    camera(sc, (-4.5, -18, 8.0), (-2.0, 40, 5.2), lens=26)
    render(sc, OUT / "szene.png", 1846, 852)
    print("scene done")


# ------------------------------------------------------------------ boards
def text(sc, s, loc, size, col=(1, 1, 1)):
    d = bpy.data.curves.new("t", "FONT")
    d.body = s
    d.size = size
    d.align_x = "CENTER"
    o = bpy.data.objects.new("t", d)
    sc.collection.objects.link(o)
    o.location = loc
    m = bpy.data.materials.new("tm")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    e = nt.nodes.new("ShaderNodeEmission")
    e.inputs[0].default_value = (*col, 1)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(e.outputs[0], out.inputs[0])
    o.data.materials.append(m)
    return o


def image_plane(sc, path, loc, width):
    img = bpy.data.images.load(str(path))
    w, h = img.size
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc)
    o = bpy.context.object
    o.scale = (width, width * h / w, 1)
    o.rotation_euler = (math.radians(90), 0, 0)
    m = bpy.data.materials.new("img")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    e = nt.nodes.new("ShaderNodeEmission")
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(tex.outputs["Color"], e.inputs["Color"])
    nt.links.new(e.outputs[0], out.inputs[0])
    o.data.materials.append(m)
    # UVs of the default plane already map 0..1; flip not needed with this rotation
    return o


def board(files_labels, cols, cell, out, bg=(0.12, 0.14, 0.2), title=None):
    sc = reset()
    sc.render.engine = "BLENDER_EEVEE" if False else "CYCLES"
    sc.cycles.samples = 1
    sc.view_settings.view_transform = "Standard"
    world(sc, bg, 1.0)
    rows = math.ceil(len(files_labels) / cols)
    W, H = cols * cell, rows * (cell + 40)
    for i, (f, label) in enumerate(files_labels):
        cx = (i % cols) * cell + cell / 2
        cy = -((i // cols) * (cell + 40) + (cell + 40) / 2 - 18)
        image_plane(sc, f, (cx, 0, cy), cell * 0.96)
        text(sc, label, (cx, 0, cy - cell / 2 - 10), 22).rotation_euler = (math.radians(90), 0, 0)
    camera(sc, (W / 2, -1000, -H / 2), (W / 2, 0, -H / 2), ortho=max(W, H * 1.0) if W / H > 1 else H)
    sc.camera.data.ortho_scale = W if W / H >= 1 else H
    render(sc, out, int(W), int(H))


def render_sheets():
    for a in IDS:
        board([(OUT / f"{a}-{v}.png", v) for v in ("front", "side", "rear", "three-quarter")], 2, 512, OUT / f"{a}-sheet.png")
    print("sheets done")


def render_overview():
    files = [(OUT / f"{a}-three-quarter.png", a.replace("env-toy-", "")) for a in IDS]
    board(files, 3, 512, OUT / "uebersicht.png")
    print("overview done")


def render_compare():
    sc = reset()
    world(sc, (0.1, 0.12, 0.18), 1.0)
    sc.cycles.samples = 1
    image_plane(sc, REF, (-100, 0, 0), 200)
    image_plane(sc, OUT / "szene.png", (100, 0, 0), 200)
    for x, s in ((-100, "Reference (in-game design picture)"), (100, "Preview scene (Blender, env-toy-* kit)")):
        text(sc, s, (x, 0, -62), 6).rotation_euler = (math.radians(90), 0, 0)
    camera(sc, (0, -1000, -2), (0, 0, -2), ortho=400)
    render(sc, OUT / "vergleich.png", 3000, 1500)
    print("compare done")


def main():
    flags = [a for a in argv if a.startswith("--")]
    everything = not any(f in flags for f in ("--parts", "--scene", "--overview", "--compare", "--sheets"))
    if "--sheets" in flags:
        render_sheets()
    if everything or "--parts" in flags:
        render_parts()
    if everything or "--scene" in flags:
        render_scene()
    if everything or "--overview" in flags:
        render_overview()
    if everything or "--compare" in flags:
        render_compare()


main()
