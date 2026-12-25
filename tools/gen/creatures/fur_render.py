"""Engine switch and soft lighting for the textured wildlife previews (Eevee or Cycles instead of Workbench).

Pure helpers for Blender's bundled Python; nothing runs on import. wildlife_video.py (stills and videos) and
fur_texture.py (standing views) share them. The default engine everywhere stays Workbench (flat material
colours), so the flat-colour species keep their output unchanged. Preview only, not verified in Roblox.
"""
import math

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
