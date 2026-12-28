"""Shared helpers for the coloured elfland previews (parts, overview sheet, sample scene). Output is never committed.

Vertex colours (sRGB values stored as float, written to COLOR_0) are shown through a render material that converts them to
linear, so the render shows the intended sRGB colours. `assets prepare` renders ignore vertex colours; these do not.
Importing this module has no side effect.
"""
from __future__ import annotations

import math
import os
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
HOME = Path(os.path.expanduser("~"))
OUT_DEFAULT = HOME / "Documents" / "EldoriaBackup" / "toy-elf-preview"
SHEET = HOME / "Documents" / "EldoriaBackup" / "robelior-design" / "kit-elf-silverwood.webp"
_MAT = {}
NEON = 0.55                  # emission of _Neon parts: glows, but keeps its colour in daylight
TONE = "Khronos PBR Neutral"  # rolls bright ivory off instead of clipping it to flat white; colours stay saturated


def reset(samples=32, denoise=True):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _MAT.clear()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = denoise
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
    if strength != 1.0:
        amb = nt.nodes.new("ShaderNodeBackground")
        amb.inputs[0].default_value = (*sky, 1)
        amb.inputs[1].default_value = strength
        lp = nt.nodes.new("ShaderNodeLightPath")
        mix = nt.nodes.new("ShaderNodeMixShader")
        nt.links.new(lp.outputs["Is Camera Ray"], mix.inputs[0])
        nt.links.new(amb.outputs[0], mix.inputs[1])
        nt.links.new(bg.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], nt.nodes["World Output"].inputs[0])


def sun(sc, strength=3.0, rot=(math.radians(48), 0, math.radians(35)), color=(1.0, 0.95, 0.85), shadow=True):
    d = bpy.data.lights.new("sun", "SUN")
    d.energy = strength
    d.angle = math.radians(6)
    d.use_shadow = shadow
    d.color = color
    o = bpy.data.objects.new("sun", d)
    sc.collection.objects.link(o)
    o.rotation_euler = rot
    return o


def point_light(sc, loc, color, watts, radius=0.6):
    d = bpy.data.lights.new("lamp", "POINT")
    d.energy = watts
    d.color = color
    d.shadow_soft_size = radius
    o = bpy.data.objects.new("lamp", d)
    sc.collection.objects.link(o)
    o.location = loc
    return o


def _mat(kind, attr="Col"):
    key = (kind, attr)
    if key in _MAT:
        return _MAT[key]
    m = bpy.data.materials.new("render-" + kind)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    a = nt.nodes.new("ShaderNodeAttribute")
    a.attribute_name = attr
    g = nt.nodes.new("ShaderNodeGamma")
    g.inputs["Gamma"].default_value = 2.2
    nt.links.new(a.outputs["Color"], g.inputs["Color"])
    nt.links.new(g.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.95
    if kind == "neon":
        nt.links.new(g.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = NEON
    if kind == "water":
        bsdf.inputs["Roughness"].default_value = 0.15
        tr = nt.nodes.new("ShaderNodeBsdfTransparent")
        mix = nt.nodes.new("ShaderNodeMixShader")
        out = nt.nodes["Material Output"]
        mix.inputs[0].default_value = 0.72
        nt.links.new(tr.outputs[0], mix.inputs[1])
        nt.links.new(bsdf.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], out.inputs["Surface"])
    _MAT[key] = m
    return m


def kind_of(name):
    return "neon" if name.endswith("_Neon") else "water" if name.endswith("_Water") else "body"


def load_module(aid, cache={}):
    """Append the mesh objects of assets/source/<aid>.blend (or import the GLB when it exists and prefer_glb is set in env
    ELFLAND_GLB=1); returns {kind: object}. Objects are hidden templates: use instance()."""
    if aid in cache and cache[aid][0] is bpy.context.scene:
        return cache[aid][1]
    out = {}
    use_glb = os.environ.get("ELFLAND_GLB") == "1" and (REPO / "assets" / "export" / f"{aid}.glb").exists()
    if use_glb:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=str(REPO / "assets" / "export" / f"{aid}.glb"))
        new = [o for o in bpy.data.objects if o not in before]
        for e in [o for o in new if o.type != "MESH"]:
            bpy.data.objects.remove(e)
        objs = [o for o in new if o.type == "MESH"]
        for o in objs:
            o.parent = None
            o.matrix_world = Matrix.Identity(4)
    else:
        path = REPO / "assets" / "source" / f"{aid}.blend"
        with bpy.data.libraries.load(str(path), link=False) as (src, dst):
            dst.objects = [n for n in src.objects]
        objs = [o for o in dst.objects if o is not None and o.type == "MESH"]
    for o in objs:
        kind = kind_of(o.name.split(".")[0])
        me = o.data
        names = [x.name for x in me.color_attributes]
        me.materials.clear()
        me.materials.append(_mat(kind, names[0] if names else "Col"))
        me.shade_flat()
        o.hide_render = True
        o.hide_viewport = True
        if o.name not in bpy.context.scene.collection.objects:
            bpy.context.scene.collection.objects.link(o)
        out[kind] = o
    cache[aid] = (bpy.context.scene, out)
    return out


def instance(sc, aid, loc=(0, 0, 0), yaw_deg=0.0, scale=1.0):
    objs = load_module(aid)
    made = []
    for kind, src in objs.items():
        o = bpy.data.objects.new(src.name, src.data)
        sc.collection.objects.link(o)
        o.location = loc
        o.rotation_euler = (0, 0, math.radians(yaw_deg))
        o.scale = (scale, scale, scale)
        made.append(o)
    return made


def floor(sc, size=400, col=(0.35, 0.5, 0.2), z=-0.02):
    bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, z))
    f = bpy.context.object
    m = bpy.data.materials.new("floor")
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*col, 1)
    m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1
    f.data.materials.append(m)
    return f


def camera(sc, loc, target, lens=35, ortho=None, clip_end=6000):
    for c in [x for x in sc.objects if x.type == "CAMERA"]:
        bpy.data.objects.remove(c)
    cd = bpy.data.cameras.new("cam")
    cd.lens = lens
    if ortho:
        cd.type = "ORTHO"
        cd.ortho_scale = ortho
    cam = bpy.data.objects.new("cam", cd)
    sc.collection.objects.link(cam)
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    cd.clip_end = clip_end
    sc.camera = cam
    return cam


def render(sc, path, w, h):
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def text(sc, s, loc, size, col=(1, 1, 1), rot=(math.radians(90), 0, 0)):
    d = bpy.data.curves.new("t", "FONT")
    d.body = s
    d.size = size
    d.align_x = "CENTER"
    o = bpy.data.objects.new("t", d)
    sc.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = rot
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


def image_plane(sc, path, loc, width, crop=None):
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
    return o, (w, h)


def board(files_labels, cols, cell, out, bg=(0.12, 0.14, 0.2), cell_h=None, label_size=20):
    sc = reset(samples=1, denoise=False)
    world(sc, bg, 1.0)
    cell_h = cell_h or cell
    rows = math.ceil(len(files_labels) / cols)
    W, H = cols * cell, rows * (cell_h + 36)
    for i, (f, label) in enumerate(files_labels):
        cx = (i % cols) * cell + cell / 2
        cy = -((i // cols) * (cell_h + 36) + (cell_h + 36) / 2 - 16)
        if Path(f).exists():
            image_plane(sc, f, (cx, 0, cy), cell * 0.97)
        text(sc, label, (cx, 0, cy - cell_h / 2 - 8), label_size)
    camera(sc, (W / 2, -1000, -H / 2), (W / 2, 0, -H / 2), ortho=W if W / H >= 1 else H)
    sc.camera.data.ortho_scale = max(W, H)
    render(sc, out, int(W), int(H))


def side_by_side(left, right, out, h=1080, title_l="Konzeptblatt (Referenz)", title_r="Blender-Vorschau (env-elfland-*)", bg=(0.08, 0.09, 0.13)):
    """Two pictures with the same height next to each other (outside the repo only)."""
    sc = reset(samples=1, denoise=False)
    world(sc, bg, 1.0)
    pl, (lw, lh) = image_plane(sc, left, (0, 0, 0), 100)
    pr, (rw, rh) = image_plane(sc, right, (0, 0, 0), 100)
    hh = 100.0
    # both scaled to the same height hh
    pl.scale = (hh * lw / lh, hh, 1)
    pr.scale = (hh * rw / rh, hh, 1)
    wl, wr = hh * lw / lh, hh * rw / rh
    pl.location = (-wl / 2 - 1, 0, 0)
    pr.location = (wr / 2 + 1, 0, 0)
    W = wl + wr + 2
    text(sc, title_l, (-wl / 2 - 1, 0, -hh / 2 - 4), 3.2)
    text(sc, title_r, (wr / 2 + 1, 0, -hh / 2 - 4), 3.2)
    Hc = hh + 12
    k = h / Hc
    camera(sc, (0, -1000, -2), (0, 0, -2), ortho=max(W, Hc))
    render(sc, out, int(W * k), int(h))


def load_external(key, path, cache={}):
    """Import an external GLB (read-only source) once; returns its mesh objects as hidden templates with the render material."""
    if key in cache and cache[key][0] is bpy.context.scene:
        return cache[key][1]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    new = [o for o in bpy.data.objects if o not in before]
    for e in [o for o in new if o.type != "MESH"]:
        bpy.data.objects.remove(e)
    objs = [o for o in new if o.type == "MESH"]
    for o in objs:
        o.parent = None
        o.matrix_world = Matrix.Identity(4)
        names = [x.name for x in o.data.color_attributes]
        o.data.materials.clear()
        o.data.materials.append(_mat("body", names[0] if names else "Col"))
        o.data.shade_flat()
        o.hide_render = True
    cache[key] = (bpy.context.scene, objs)
    return objs


def instance_external(sc, key, path, loc, yaw_deg=0.0, scale=1.0):
    for src in load_external(key, path):
        o = bpy.data.objects.new(src.name, src.data)
        sc.collection.objects.link(o)
        o.location = loc
        o.rotation_euler = (0, 0, math.radians(yaw_deg))
        o.scale = (scale,) * 3
