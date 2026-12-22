"""Workbench previews of the assembled Crownkeep (detailed modules and the distant version) with a scale figure.

  blender --background --factory-startup --disable-autoexec --python tools/gen/crownkeep_assembly_preview.py

Reads assets/source/env-greenvale-crownkeep-*.blend (stud units), writes assets/previews/crownkeep-assembly/*.png
(generated, ignored by Git). Layout in cells of 16 studs: see tools/gen/greenvale_crownkeep.py docstring.
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
P = "env-greenvale-crownkeep-"
M = 16.0


def load(asset):
    with bpy.data.libraries.load(str(REPO / "assets/source" / f"{P}{asset}.blend"), link=False) as (src, dst):
        dst.objects = [n for n in src.objects if "| MOD " in n]
    objs = [o for o in dst.objects if o]
    for o in objs:
        bpy.context.scene.collection.objects.link(o)
        loc = o.location.copy()
        o.parent = None
        o.matrix_world = Matrix.Translation(loc)
    return objs


def put(objs, rot, canon_size, cell, rot_cells=None):
    bw, bd = canon_size
    sw, sd = (bd, bw) if rot % 180 else (bw, bd)
    c = Vector((bw / 2, bd / 2, 0))
    t = Vector((cell[0] * M + sw / 2, cell[1] * M + sd / 2, 0))
    m = Matrix.Translation(t) @ Matrix.Rotation(math.radians(rot), 4, "Z") @ Matrix.Translation(-c)
    for o in objs:
        o.matrix_world = m @ o.matrix_world


def mat(name, col):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*col, 1)
    return m


def render(path, loc, target, lens, res=(1280, 720)):
    sc = bpy.context.scene
    cam_d = bpy.data.cameras.new("cam")
    cam_d.lens, cam_d.clip_end = lens, 5000
    cam = bpy.data.objects.new("cam", cam_d)
    sc.collection.objects.link(cam)
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)


def scene(distant, out, figure_at):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sh = sc.display.shading
    sh.light, sh.color_type, sh.show_cavity, sh.show_shadows = "STUDIO", "TEXTURE", True, True
    w = bpy.data.worlds.new("w")
    w.color = (0.55, 0.65, 0.78)
    sc.world = w
    if distant:
        load("distant")  # parts are authored in assembled positions
    else:
        for asset, rot, cell in (("corner-tower", 0, (0, 0)), ("corner-tower", 90, (5, 0)), ("corner-tower-b", 180, (5, 5)), ("corner-tower", 270, (0, 5))):
            put(load(asset), rot, (32.0, 32.0), cell)
        put(load("gatehouse"), 0, (48.0, 32.0), (2, 0))
        for asset, rot, cell in (("wall-breach", -90, (0, 2)), ("wall-straight", 90, (6, 2)), ("wall-straight", 180, (2, 6))):
            put(load(asset), rot, (48.0, 16.0), cell)
        put(load("keep"), 0, (48.0, 48.0), (2, 3))
    ground = bpy.data.meshes.new("g")
    ground.from_pydata([(-400, -400, -0.5), (500, -400, -0.5), (500, 500, -0.5), (-400, 500, -0.5)], [], [(0, 1, 2, 3)])
    go = bpy.data.objects.new("ground", ground)
    ground.materials.append(mat("grass", (0.25, 0.4, 0.15)))
    ground.update()
    sc.collection.objects.link(go)
    fig = bpy.data.meshes.new("fig")
    fig.from_pydata([(-0.9, -0.5, 0), (0.9, -0.5, 0), (0.9, 0.5, 0), (-0.9, 0.5, 0), (-0.9, -0.5, 5.2), (0.9, -0.5, 5.2), (0.9, 0.5, 5.2), (-0.9, 0.5, 5.2)],
                    [], [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    fo = bpy.data.objects.new("scale figure 5.2 studs", fig)
    fig.materials.append(mat("fig", (0.9, 0.2, 0.9)))
    fo.location = figure_at
    sc.collection.objects.link(fo)
    out.mkdir(parents=True, exist_ok=True)
    tag = "distant" if distant else "detailed"
    c = (56.0, 56.0, 14.0)
    render(out / f"{tag}-three-quarter.png", (-150, -170, 110), c, 45)
    render(out / f"{tag}-front.png", (56, -230, 40), c, 40)
    render(out / f"{tag}-rear.png", (56, 340, 70), c, 40)
    render(out / f"{tag}-side.png", (330, 56, 50), c, 40)
    render(out / f"{tag}-far.png", (-700, -900, 160), (56, 56, 25), 50)


def scene_join(out):
    """rampart-stair + wall-straight + wall-breach in line (stair top landing meets the wall walk)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sh = sc.display.shading
    sh.light, sh.color_type, sh.show_cavity, sh.show_shadows = "STUDIO", "TEXTURE", True, True
    w = bpy.data.worlds.new("w")
    w.color = (0.55, 0.65, 0.78)
    sc.world = w
    put(load("rampart-stair"), 0, (48.0, 16.0), (0, 0))
    put(load("wall-straight"), 0, (48.0, 16.0), (3, 0))
    put(load("wall-breach"), 0, (48.0, 16.0), (6, 0))
    fig = bpy.data.meshes.new("fig")
    fig.from_pydata([(-0.9, -0.5, 0), (0.9, -0.5, 0), (0.9, 0.5, 0), (-0.9, 0.5, 0), (-0.9, -0.5, 5.2), (0.9, -0.5, 5.2), (0.9, 0.5, 5.2), (-0.9, 0.5, 5.2)],
                    [], [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    fo = bpy.data.objects.new("scale figure 5.2 studs", fig)
    fig.materials.append(mat("fig", (0.9, 0.2, 0.9)))
    fo.location = (6.0, 12.0, 0.0)
    sc.collection.objects.link(fo)
    render(out / "join-front.png", (72, -140, 30), (72, 8, 14), 40)
    render(out / "join-three-quarter.png", (-60, -100, 70), (72, 8, 12), 40)
    render(out / "join-rear.png", (72, 150, 30), (72, 8, 14), 40)


def scene_walk(out):
    """Fortress parts: stair + transition + wall-straight + wall-corner + wall-straight (turned 90, going +Y), each on its
    foundation skirt; the ground lies at the skirt bottom. Figures: one on the wall walk, one on the ground."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sh = sc.display.shading
    sh.light, sh.color_type, sh.show_cavity, sh.show_shadows = "STUDIO", "TEXTURE", True, True
    w = bpy.data.worlds.new("w")
    w.color = (0.55, 0.65, 0.78)
    sc.world = w
    long, single = (48.0, 16.0), (16.0, 16.0)
    for asset, skirt, rot, size, cell in (("rampart-stair", "skirt-wall", 0, long, (0, 0)), ("stair-transition", "skirt-straight1", 0, single, (3, 0)),
                                          ("wall-straight", "skirt-wall", 0, long, (4, 0)), ("wall-corner", "skirt-corner", 0, single, (7, 0)),
                                          ("wall-straight", "skirt-wall", 90, long, (7, 1))):
        put(load(asset), rot, size, cell)
        put(load(skirt), rot, size, cell)
    ground = bpy.data.meshes.new("g")
    ground.from_pydata([(-400, -400, -15.9), (500, -400, -15.9), (500, 500, -15.9), (-400, 500, -15.9)], [], [(0, 1, 2, 3)])
    ground.materials.append(mat("grass", (0.25, 0.4, 0.15)))
    sc.collection.objects.link(bpy.data.objects.new("ground", ground))
    fig = bpy.data.meshes.new("fig")
    fig.from_pydata([(-0.9, -0.5, 0), (0.9, -0.5, 0), (0.9, 0.5, 0), (-0.9, 0.5, 0), (-0.9, -0.5, 5.2), (0.9, -0.5, 5.2), (0.9, 0.5, 5.2), (-0.9, 0.5, 5.2)],
                    [], [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    fig.materials.append(mat("fig", (0.9, 0.2, 0.9)))
    for k, loc in enumerate(((68.0, 8.7, 25.0), (60.0, -8.0, -15.9))):
        fo = bpy.data.objects.new(f"scale figure 5.2 studs {k}", fig)
        fo.location = loc
        sc.collection.objects.link(fo)
    out.mkdir(parents=True, exist_ok=True)
    c = (68.0, 22.0, 6.0)
    render(out / "walk-front.png", (64, -175, 30), (64, 8, 7), 42)
    render(out / "walk-three-quarter.png", (215, -120, 95), c, 42)
    render(out / "walk-rear.png", (-15, 165, 85), c, 42)
    render(out / "walk-top.png", (64, 31, 230), (64, 32, 0), 50)


out = REPO / "assets/previews/crownkeep-assembly"
scene(False, out, (56.0, -6.0, 0.0))
scene(True, out, (56.0, -6.0, 0.0))
scene_join(out)
scene_walk(out)
