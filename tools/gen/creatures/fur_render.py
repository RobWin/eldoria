"""Engine switch and soft lighting for the textured wildlife previews (Eevee or Cycles instead of Workbench).

Pure helpers for Blender's bundled Python; nothing runs on import. wildlife_video.py (stills and videos) and
fur_texture.py (standing views) share them. The default engine everywhere stays Workbench (flat material
colours), so the flat-colour species keep their output unchanged. Preview only, not verified in Roblox.
"""
import math
from pathlib import Path

import bpy
from mathutils import Vector

ENGINES = ("workbench", "eevee", "cycles")


def setup_engine(scene, engine, samples=48):
    """Switch the scene renderer; returns True when a physically based engine is active (soft lighting needed)."""
    if engine == "workbench":
        return False
    if engine == "eevee":
        scene.render.engine = "BLENDER_EEVEE"
        scene.eevee.taa_render_samples = samples
    elif engine == "cycles":
        scene.render.engine = "CYCLES"
        cy = scene.cycles
        cy.device, cy.samples, cy.use_adaptive_sampling = "CPU", samples, True
        cy.use_denoising, cy.denoiser = True, "OPENIMAGEDENOISE"
        cy.seed, cy.use_animated_seed = 0, False
    else:
        raise ValueError(f"unknown engine {engine}")
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.render.film_transparent = False
    return True


def _sun(scene, name, direction, energy, angle_deg, colour):
    data = bpy.data.lights.new(name, "SUN")
    data.energy, data.angle, data.color = energy, math.radians(angle_deg), colour
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    obj.rotation_euler = (-Vector(direction)).to_track_quat("-Z", "Y").to_euler()
    return obj


def soft_lighting(scene, world):
    """Sky-dome ambient plus a wide-angle key sun (soft shadows) and a dim warm fill from the other side."""
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.62, 0.72, 0.88, 1.0)
    bg.inputs["Strength"].default_value = 0.85
    scene.world = world
    return [_sun(scene, "Key sun", (0.45, -0.55, 0.85), 3.4, 16.0, (1.0, 0.95, 0.86)),
            _sun(scene, "Fill sun", (-0.7, 0.4, 0.45), 0.7, 30.0, (0.82, 0.88, 1.0))]


def pbr_ground(obj):
    """Give the striped ground materials node-based base colours (Workbench reads diffuse_color only)."""
    for m in obj.data.materials:
        m.use_nodes = True
        p = m.node_tree.nodes["Principled BSDF"]
        p.inputs["Base Color"].default_value = m.diffuse_color
        p.inputs["Roughness"].default_value = 0.95


VIEWS = (("front", (0.0, -1.0, 0.18)), ("side", (1.0, 0.0, 0.14)), ("rear", (0.0, 1.0, 0.18)),
         ("threequarter", (0.72, -0.72, 0.30)))


def render_four_views(scene, objs, out_dir, name, size=(900, 700), samples=64):
    """Render front, side, rear and three-quarter stills (Eevee, soft light, green ground) of the given mesh objects.

    The animals face Blender -Y. Adds a camera, lights and a ground plane to the open scene (call after saving the
    .blend, the helper objects are never meant to be stored). Files: <out_dir>/<name>_<view>.png."""
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    lo = Vector([min(p[i] for p in pts) for i in range(3)])
    hi = Vector([max(p[i] for p in pts) for i in range(3)])
    centre, radius = (lo + hi) / 2, (hi - lo).length / 2
    setup_engine(scene, "eevee", samples)
    world = bpy.data.worlds.new("FurViewWorld")
    soft_lighting(scene, world)
    ground = bpy.data.meshes.new("FurViewGround")
    ground.from_pydata([(-6, -6, -0.002), (6, -6, -0.002), (6, 6, -0.002), (-6, 6, -0.002)], [], [(0, 1, 2, 3)])
    gobj = bpy.data.objects.new("FurViewGround", ground)
    scene.collection.objects.link(gobj)
    gm = bpy.data.materials.new("FurViewGround")
    gm.use_nodes = True
    gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.20, 0.27, 0.12, 1.0)
    gm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    ground.materials.append(gm)
    target = bpy.data.objects.new("FurViewTarget", None)
    target.location = centre
    scene.collection.objects.link(target)
    cam_data = bpy.data.cameras.new("FurViewCam")
    cam_data.lens = 70
    cam = bpy.data.objects.new("FurViewCam", cam_data)
    scene.collection.objects.link(cam)
    con = cam.constraints.new("TRACK_TO")
    con.target, con.track_axis, con.up_axis = target, "TRACK_NEGATIVE_Z", "UP_Y"
    scene.camera = cam
    scene.render.resolution_x, scene.render.resolution_y = size
    dist = radius * 3.9
    paths = []
    for view, d in VIEWS:
        cam.location = centre + Vector(d).normalized() * dist
        scene.render.filepath = str(out_dir / f"{name}_{view}.png")
        bpy.ops.render.render(write_still=True)
        paths.append(scene.render.filepath)
    return paths
