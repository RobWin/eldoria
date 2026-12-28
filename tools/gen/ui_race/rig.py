"""Blender rig for the UI kit: 1 unit = 1 final pixel, orthographic camera looking down -Z
(x right, y up, z towards the viewer), sun lights (no falloff, so straight edges shade evenly)."""
import math
import os
import tempfile

import bpy
import numpy as np
from mathutils import Vector

import icon_studio as I

SS = 2  # supersample
SAMPLES = 24


# ---------------------------------------------------------------- materials

def mat(name, cols, rough=0.45, metal=0.0, grain=0.05, bump=0.6, bump_scale=0.25, coat=0.0,
        emission=0.0, spec=0.5):
    """Noise colour ramp over object coordinates (pixels) and bump."""
    g = I._Graph(name)
    vec = g.coords()
    col = g.ramp(g.noise(vec, grain, detail=5.0), [(0.32, cols[0]), (0.5, cols[1]), (0.72, cols[2])])
    height = g.noise(vec, bump_scale, detail=4.0)
    bsdf = g.node("ShaderNodeBsdfPrincipled")
    g.link(col, bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Coat Weight"].default_value = coat
    bsdf.inputs["Specular IOR Level"].default_value = spec
    if emission:
        g.link(col, bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emission
    if bump:
        bmp = g.node("ShaderNodeBump")
        bmp.inputs["Strength"].default_value = bump
        bmp.inputs["Distance"].default_value = 1.6
        g.link(height, bmp.inputs["Height"])
        g.link(bmp.outputs[0], bsdf.inputs["Normal"])
    out = g.node("ShaderNodeOutputMaterial")
    g.link(bsdf.outputs[0], out.inputs[0])
    return g.mat


def emit(name, hexcol, strength=1.0):
    g = I._Graph(name)
    e = g.node("ShaderNodeEmission")
    e.inputs[0].default_value = I.lin(hexcol)
    e.inputs[1].default_value = strength
    out = g.node("ShaderNodeOutputMaterial")
    g.link(e.outputs[0], out.inputs[0])
    return g.mat


# ---------------------------------------------------------------- geometry

def obj(name, verts, faces, m, smooth=False, bev=0.0):
    o = I.obj(name, verts, faces, m, smooth)
    if bev:
        I.bevel(o, bev, 2)
    return o


def sweep(loops, m, smooth=False, name="sweep"):
    """loops: [(points2d, z)] with equal vertex counts, outer to inner."""
    n = len(loops[0][0])
    verts = [(x, y, z) for pts, z in loops for x, y in pts]
    faces = []
    for j in range(len(loops) - 1):
        for i in range(n):
            a, b = j * n + i, j * n + (i + 1) % n
            faces.append((a, b, b + n, a + n))
    obj(name, verts, faces, m, smooth)


def poly(pts, z0, z1, m, bev=1.5, name="poly"):
    """Extruded polygon from z0 up to z1 with bevelled edges."""
    n = len(pts)
    verts = [(x, y, z0) for x, y in pts] + [(x, y, z1) for x, y in pts]
    faces = [tuple(range(n))[::-1], tuple(range(n, 2 * n))]
    faces += [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
    o = obj(name, verts, faces, m)
    if bev:
        mod = o.modifiers.new("bev", "BEVEL")
        mod.width = bev
        mod.segments = 2
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(35)
    return o


def ball(cx, cy, cz, rx, ry, rz, m, seg=20, smooth=True):
    o = I.ellipsoid((cx, cy, cz), (rx, ry, rz), m, seg=seg, rings=seg // 2)
    if not smooth:
        for p in o.data.polygons:
            p.use_smooth = False
    return o


def tube(pts, radius, m, taper=None):
    return I.tube([Vector(p) for p in pts], radius, m, seg=8, taper=taper)


def lion(cx, cy, z, s, m, dark):
    """Heraldic lion head, about s pixels high: flowing mane locks, ears, a large face."""
    def lock(a, r0, r1, thick, zz, curl):
        pts = []
        for i in range(9):
            t = i / 8
            ang = a + curl * t * t
            r = r0 + (r1 - r0) * t
            # the mane hangs: locks below the face are longer
            drop = 1.0 + 0.16 * max(0.0, -math.sin(ang))
            pts.append((cx + math.cos(ang) * r * drop * 0.94, cy + math.sin(ang) * r * drop, z + zz * (1 - 0.6 * t)))
        tube(pts, thick, m, taper=lambda t: max(0.08, (1 - t) ** 0.7))

    for i in range(20):
        a = 2 * math.pi * i / 20
        lock(a, s * 0.18, s * 0.47, s * 0.062, s * 0.08, (-0.55 if math.cos(a) > 0 else 0.55))
    for i in range(16):
        a = 2 * math.pi * (i + 0.5) / 16
        lock(a, s * 0.16, s * 0.36, s * 0.052, s * 0.15, (0.5 if math.cos(a) > 0 else -0.5))
    for sx in (-1, 1):
        ball(cx + sx * s * 0.2, cy + s * 0.25, z + s * 0.19, s * 0.085, s * 0.095, s * 0.06, m)
        ball(cx + sx * s * 0.195, cy + s * 0.245, z + s * 0.245, s * 0.042, s * 0.05, s * 0.02, dark)
    ball(cx, cy + s * 0.01, z + s * 0.14, s * 0.23, s * 0.28, s * 0.16, m)           # skull
    ball(cx, cy - s * 0.25, z + s * 0.19, s * 0.1, s * 0.07, s * 0.09, m)            # chin
    ball(cx, cy - s * 0.19, z + s * 0.28, s * 0.075, s * 0.045, s * 0.045, dark)     # mouth
    for sx in (-1, 1):
        ball(cx + sx * s * 0.075, cy - s * 0.11, z + s * 0.29, s * 0.095, s * 0.072, s * 0.075, m)  # muzzle
        ball(cx + sx * s * 0.105, cy + s * 0.055, z + s * 0.295, s * 0.055, s * 0.028, s * 0.02, dark)  # eye
        tube([(cx + sx * s * 0.015, cy + s * 0.07, z + s * 0.32), (cx + sx * s * 0.11, cy + s * 0.115, z + s * 0.33),
              (cx + sx * s * 0.21, cy + s * 0.075, z + s * 0.24)], s * 0.032, m)     # brow
    tube([(cx, cy + s * 0.08, z + s * 0.3), (cx, cy - s * 0.05, z + s * 0.37)], s * 0.05, m)
    poly([(cx - s * 0.08, cy - s * 0.04), (cx, cy - s * 0.12), (cx + s * 0.08, cy - s * 0.04),
          (cx + s * 0.04, cy - s * 0.015), (cx - s * 0.04, cy - s * 0.015)], z + s * 0.3, z + s * 0.39, dark,
         bev=s * 0.02)


# ---------------------------------------------------------------- render

def setup(w, h, sun_strength=3.2, ambient=0.55):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    cy = sc.cycles
    cy.samples, cy.device, cy.seed, cy.use_denoising = SAMPLES, "CPU", 7, False
    cy.use_adaptive_sampling, cy.adaptive_threshold = True, 0.015
    sc.render.resolution_x, sc.render.resolution_y = w * SS, h * SS
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.exposure = 0.0

    world = bpy.data.worlds.new("w")
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    bg = nt.nodes["Background"]
    tc = nt.nodes.new("ShaderNodeTexCoord")
    dot = nt.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    nt.links.new(tc.outputs["Generated"], dot.inputs[0])
    dot.inputs[1].default_value = Vector((-0.55, 0.65, 0.5)).normalized()
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.0, (0.05, 0.06, 0.11, 1)
    els[1].position, els[1].color = 1.0, (1.5, 1.3, 1.0, 1)
    mid = els.new(0.6)
    mid.color = (0.3, 0.35, 0.5, 1)
    nt.links.new(dot.outputs["Value"], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], bg.inputs[0])
    bg.inputs[1].default_value = ambient

    def sun(direction, strength, color, angle=8):
        lt = bpy.data.lights.new("sun", "SUN")
        lt.energy, lt.color, lt.angle = strength, color, math.radians(angle)
        o = bpy.data.objects.new("sun", lt)
        sc.collection.objects.link(o)
        o.rotation_euler = Vector(direction).normalized().to_track_quat("Z", "Y").to_euler()

    sun((-0.55, 0.7, 0.55), sun_strength, (1.0, 0.9, 0.74), 12)
    sun((0.7, -0.4, 0.35), sun_strength * 0.3, (0.55, 0.7, 1.0), 20)

    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    cam.ortho_scale = max(w, h)
    cam.clip_end = 20000
    co = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(co)
    sc.camera = co
    co.location = (w / 2, h / 2, 5000)


def box_down(a, f=SS):
    pm = a.copy()
    pm[..., :3] *= pm[..., 3:4]
    h, w = pm.shape[0] // f, pm.shape[1] // f
    pm = pm.reshape(h, f, w, f, 4).mean(axis=(1, 3))
    al = pm[..., 3:4]
    rgb = np.where(al > 1e-5, pm[..., :3] / np.maximum(al, 1e-5), 0)
    return np.concatenate([np.clip(rgb, 0, 1), np.clip(al, 0, 1)], -1).astype(np.float32)


def render(w, h, build, **kw):
    I.reset()
    build(w, h)
    setup(w, h, **kw)
    path = os.path.join(tempfile.gettempdir(), f"ui_race_{os.getpid()}.png")
    sc = bpy.context.scene
    sc.render.filepath = path
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    bpy.ops.render.render(write_still=True)
    a = I.load_rgba(path)
    os.remove(path)
    return box_down(a)


def uniform(a, l, t, r, b, x=True, y=True, k=8):
    """Make the stretchable bands exactly constant along their stretch direction, so that
    nine-slicing cannot distort anything. Blends over k px inside the neighbouring margins."""
    a = a.copy()
    h, w = a.shape[:2]

    def along(a, lo, hi):  # axis 1
        if hi - lo < 2:
            return a
        pm = a.copy()
        pm[..., :3] *= pm[..., 3:4]
        mid = (lo + hi) // 2
        half = max(1, min(12, (hi - lo) // 2))
        line = np.median(pm[:, mid - half:mid + half], axis=1, keepdims=True)
        weight = np.zeros(a.shape[1], np.float32)
        weight[lo:hi] = 1
        kk = min(k, lo, a.shape[1] - hi)
        if kk:
            ramp = np.linspace(0, 1, kk + 2)[1:-1]
            weight[lo - kk:lo] = ramp
            weight[hi:hi + kk] = ramp[::-1]
        out = pm + (line - pm) * weight[None, :, None]
        al = out[..., 3:4]
        rgb = np.where(al > 1e-5, out[..., :3] / np.maximum(al, 1e-5), 0)
        return np.concatenate([np.clip(rgb, 0, 1), al], -1).astype(np.float32)

    if x:
        a = along(a, l, w - r)
    if y:
        a = along(a.transpose(1, 0, 2), t, h - b).transpose(1, 0, 2)
    return a
