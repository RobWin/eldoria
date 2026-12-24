"""Shared, deterministic rig, materials, mesh helpers and image tools for the UI item icons.

Family modules build a model (Z up, front towards -Y, roughly 4 units in size) and
`render_icon` frames, lights, renders and downsamples it. Rig values (area lights, world,
AgX, premultiplied downsample) follow the approved weapon icon rig
(tools/gen/render_weapon_icon.py), with more contrast for the small item shapes.
No external assets or textures: everything is procedural.
"""
import math
import os
import random

import bpy
import numpy as np
from mathutils import Matrix, Vector, noise

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
ICONS_ROOT = os.path.join(REPO, "assets", "previews", "icons")
RENDER_SIZE = 512
ICON_SIZES = (256, 128, 64)
SAMPLES = 96
FILL = 0.90  # longest projected side as a fraction of the frame


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


# ---------------------------------------------------------------- colour and materials

def lin(hexcol):
    """sRGB hex -> linear RGBA."""
    h = hexcol.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (*out, 1.0)


class _Graph:
    def __init__(self, name):
        self.mat = bpy.data.materials.new(name)
        self.mat.use_nodes = True
        self.nt = self.mat.node_tree
        self.nt.nodes.clear()

    def node(self, kind, **props):
        n = self.nt.nodes.new(kind)
        for k, v in props.items():
            setattr(n, k, v)
        return n

    def link(self, out, inp):
        self.nt.links.new(out, inp)

    def math(self, op, a, b=None, clamp=False):
        n = self.node("ShaderNodeMath", operation=op, use_clamp=clamp)
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                self.link(v, n.inputs[i])
        return n.outputs[0]

    def mix(self, fac, a, b, blend="MIX"):
        n = self.node("ShaderNodeMix", data_type="RGBA", blend_type=blend)
        for i, v in ((0, fac), (6, a), (7, b)):
            if isinstance(v, (int, float, tuple)):
                n.inputs[i].default_value = v
            else:
                self.link(v, n.inputs[i])
        return n.outputs[2]

    def ramp(self, fac, stops):
        n = self.node("ShaderNodeValToRGB")
        els = n.color_ramp.elements
        while len(els) < len(stops):
            els.new(0.5)
        for el, (pos, col) in zip(els, stops):
            el.position = pos
            el.color = lin(col) if isinstance(col, str) else col
        self.link(fac, n.inputs[0])
        return n.outputs[0]

    def noise(self, vec, scale, detail=4.0, rough=0.6, distortion=0.0):
        n = self.node("ShaderNodeTexNoise")
        self.link(vec, n.inputs["Vector"])
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        n.inputs["Distortion"].default_value = distortion
        return n.outputs[0]

    def coords(self, stretch=(1, 1, 1)):
        tc = self.node("ShaderNodeTexCoord")
        mp = self.node("ShaderNodeMapping")
        self.link(tc.outputs["Object"], mp.inputs["Vector"])
        mp.inputs["Scale"].default_value = stretch
        return mp.outputs[0]

    def attr(self, name):
        return self.node("ShaderNodeAttribute", attribute_name=name).outputs["Fac"]


def painted(name, stops, scale=2.0, rough=0.55, metal=0.0, stretch=(1, 1, 1), ao=0.75,
            edge=0.35, edge_col=None, bump=0.25, bump_scale=None, spec=0.5, extra=None,
            emission=0.0, coat=0.0, sheen=0.0, detail=4.0):
    """Painted-style PBR: noise colour ramp, baked-in cavity darkening, lit bevel edges.

    `extra(graph, colour_socket, coords)` may replace the base colour (rings, scores, grain).
    """
    g = _Graph(name)
    vec = g.coords(stretch)
    col = g.ramp(g.noise(vec, scale, detail=detail), stops)
    if extra:
        col = extra(g, col, vec)

    geo = g.node("ShaderNodeNewGeometry")
    bev = g.node("ShaderNodeBevel", samples=6)
    bev.inputs["Radius"].default_value = 0.07
    dot = g.node("ShaderNodeVectorMath", operation="DOT_PRODUCT")
    g.link(bev.outputs[0], dot.inputs[0])
    g.link(geo.outputs["Normal"], dot.inputs[1])
    edge_fac = g.math("MULTIPLY", g.math("SUBTRACT", 1.0, dot.outputs["Value"]), 7.0, clamp=True)
    # broken-up wear so highlights look brushed on, not ruled
    wear = g.math("MULTIPLY", g.noise(vec, scale * 4.5), 1.7, clamp=True)
    edge_fac = g.math("MULTIPLY", g.math("MULTIPLY", edge_fac, wear), edge, clamp=True)
    light_col = lin(edge_col or stops[-1][1])
    if not edge_col:
        light_col = tuple(min(1.0, c * 1.9 + 0.04) for c in light_col[:3]) + (1.0,)
    col = g.mix(edge_fac, col, light_col)

    aon = g.node("ShaderNodeAmbientOcclusion", samples=8)
    aon.inputs["Distance"].default_value = 0.45
    occl = g.math("MULTIPLY", g.math("SUBTRACT", 1.0, g.math("POWER", aon.outputs["AO"], 1.4)), ao, clamp=True)
    col = g.mix(occl, col, tuple(c * 0.12 for c in lin(stops[0][1])[:3]) + (1.0,))

    bsdf = g.node("ShaderNodeBsdfPrincipled")
    g.link(col, bsdf.inputs["Base Color"])
    rn = g.math("ADD", rough - 0.12, g.math("MULTIPLY", g.noise(vec, scale * 2.3), 0.24), clamp=True)
    g.link(rn, bsdf.inputs["Roughness"])
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Specular IOR Level"].default_value = spec
    bsdf.inputs["Coat Weight"].default_value = coat
    bsdf.inputs["Sheen Weight"].default_value = sheen
    if emission:
        g.link(col, bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emission
    bmp = g.node("ShaderNodeBump")
    bmp.inputs["Strength"].default_value = bump
    bmp.inputs["Distance"].default_value = 0.08
    g.link(g.noise(vec, bump_scale or scale * 5), bmp.inputs["Height"])
    g.link(bev.outputs[0], bmp.inputs["Normal"])
    g.link(bmp.outputs[0], bsdf.inputs["Normal"])
    out = g.node("ShaderNodeOutputMaterial")
    g.link(bsdf.outputs[0], out.inputs[0])
    return g.mat


def steel(name="steel", dark="#4c5666", mid="#8b96a8", light="#c4ccd8", rough=0.34):
    return painted(name, [(0.3, dark), (0.5, mid), (0.72, light)], scale=1.3, rough=rough, metal=0.9,
                   edge=0.9, edge_col="#f4f6ff", bump=0.18, bump_scale=14, ao=0.7)


def brass(name="brass", rough=0.3):
    return painted(name, [(0.3, "#8a5a17"), (0.5, "#cf9a33"), (0.72, "#f0c862")], scale=2.2, rough=rough,
                   metal=0.95, edge=0.8, edge_col="#fff0b8", bump=0.1, ao=0.7)


def leather(name, dark, mid, light, scale=1.8, rough=0.52):
    return painted(name, [(0.32, dark), (0.5, mid), (0.7, light)], scale=scale, rough=rough,
                   edge=0.75, bump=0.45, bump_scale=16, ao=0.75)


def cloth(name, dark, mid, light, scale=1.2):
    return painted(name, [(0.3, dark), (0.5, mid), (0.72, light)], scale=scale, rough=0.82,
                   edge=0.45, bump=0.3, bump_scale=28, spec=0.25, sheen=0.3)


def fur(name, dark, mid, light, scale=1.6):
    return painted(name, [(0.35, dark), (0.5, mid), (0.66, light)], scale=scale, rough=0.8,
                   edge=0.0, bump=0.0, spec=0.25, ao=0.55)


def wood_bark(name="bark"):
    return painted(name, [(0.38, "#2f1a0d"), (0.5, "#6a4123"), (0.66, "#9a6a3c")], scale=3.0,
                   stretch=(0.25, 1.6, 1.6), rough=0.8, edge=0.7, bump=1.0, bump_scale=9, spec=0.25)


def wood_end(name="endgrain", axis="X", center=(0, 0)):
    """Growth rings around the given local axis."""
    def rings(g, col, vec):
        sep = g.node("ShaderNodeSeparateXYZ")
        g.link(g.coords(), sep.inputs[0])
        a, b = {"X": (1, 2), "Y": (0, 2), "Z": (0, 1)}[axis]
        u = g.math("SUBTRACT", sep.outputs[a], center[0])
        v = g.math("SUBTRACT", sep.outputs[b], center[1])
        r = g.math("SQRT", g.math("ADD", g.math("MULTIPLY", u, u), g.math("MULTIPLY", v, v)))
        r = g.math("ADD", r, g.math("MULTIPLY", g.noise(vec, 3.0), 0.12))
        wave = g.math("FRACT", g.math("MULTIPLY", r, 6.5))
        return g.mix(g.ramp(wave, [(0.55, (0, 0, 0, 1)), (0.8, (1, 1, 1, 1)), (0.97, (0, 0, 0, 1))]),
                     col, lin("#8d5a2b"))
    return painted(name, [(0.3, "#c08a4c"), (0.5, "#dcab6a"), (0.7, "#ecc588")], scale=2.5, rough=0.7,
                   edge=0.4, bump=0.2, spec=0.25, extra=rings, ao=0.55)


def bread_crust(name="crust"):
    """Vertex attribute `pale` (0..1) opens the crumb colour in the score cuts."""
    def scores(g, col, vec):
        pale = g.attr("pale")
        sep = g.node("ShaderNodeSeparateXYZ")
        g.link(g.coords(), sep.inputs[0])
        low = g.math("MULTIPLY", g.math("SUBTRACT", 0.55, sep.outputs[2]), 0.75, clamp=True)
        col = g.mix(low, col, lin("#e2a24c"))
        col = g.mix(pale, col, lin("#f6d695"))
        flour = g.ramp(g.noise(vec, 9.0), [(0.6, (0, 0, 0, 1)), (0.72, (0.55, 0.55, 0.55, 1))])
        top = g.math("MULTIPLY", g.math("SUBTRACT", sep.outputs[2], 0.55), 1.4, clamp=True)
        return g.mix(g.math("MULTIPLY", flour, top), col, lin("#f4e2bd"))
    return painted(name, [(0.32, "#6e3208"), (0.5, "#a8560f"), (0.7, "#d08424")], scale=1.7, rough=0.5,
                   edge=0.2, bump=0.55, bump_scale=8, extra=scores, ao=0.5)


def glass(name="glass", tint="#cfeee6"):
    """Fake thin glass: clear in the middle, reflective and tinted towards the silhouette."""
    g = _Graph(name)
    lw = g.node("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = 0.35
    tr = g.node("ShaderNodeBsdfTransparent")
    tr.inputs[0].default_value = (0.93, 0.97, 0.96, 1)
    gl = g.node("ShaderNodeBsdfPrincipled")
    gl.inputs["Base Color"].default_value = lin(tint)
    gl.inputs["Roughness"].default_value = 0.08
    gl.inputs["Metallic"].default_value = 0.35
    fac = g.math("ADD", 0.07, g.math("MULTIPLY", g.math("POWER", lw.outputs["Facing"], 2.2), 0.9), clamp=True)
    mx = g.node("ShaderNodeMixShader")
    g.link(fac, mx.inputs[0])
    g.link(tr.outputs[0], mx.inputs[1])
    g.link(gl.outputs[0], mx.inputs[2])
    out = g.node("ShaderNodeOutputMaterial")
    g.link(mx.outputs[0], out.inputs[0])
    return g.mat


def liquid(name, deep, mid, bright, z_low, z_high, glow=0.35):
    """Vertical gradient (bright at the bottom, as if light passes through) with soft swirls."""
    def grad(g, col, vec):
        sep = g.node("ShaderNodeSeparateXYZ")
        g.link(g.coords(), sep.inputs[0])
        t = g.math("DIVIDE", g.math("SUBTRACT", sep.outputs[2], z_low), z_high - z_low, clamp=True)
        t = g.math("ADD", t, g.math("MULTIPLY", g.math("SUBTRACT", g.noise(vec, 2.0), 0.5), 0.9), clamp=True)
        return g.ramp(t, [(0.05, bright), (0.45, mid), (0.95, deep)])
    return painted(name, [(0.3, deep), (0.7, mid)], scale=1.5, rough=0.1, edge=0.0, bump=0.0,
                   extra=grad, emission=glow, ao=0.0, coat=0.6)


def flat(name, hexcol, rough=0.5, metal=0.0, emission=0.0):
    return painted(name, [(0.3, hexcol), (0.7, hexcol)], rough=rough, metal=metal, edge=0.2,
                   bump=0.0, emission=emission, ao=0.4)


# ---------------------------------------------------------------- mesh helpers

def obj(name, verts, faces, mat=None, smooth=True, mats=None, face_mats=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    for m in (mats or ([mat] if mat else [])):
        me.materials.append(m)
    if face_mats:
        for p, i in zip(me.polygons, face_mats):
            p.material_index = i
    for p in me.polygons:
        p.use_smooth = smooth
    return o


def bevel(o, width=0.04, segments=3, angle=35):
    m = o.modifiers.new("bev", "BEVEL")
    m.width = width
    m.segments = segments
    m.limit_method = "ANGLE"
    m.angle_limit = math.radians(angle)
    m.harden_normals = False
    return o


def subsurf(o, levels=2):
    m = o.modifiers.new("sub", "SUBSURF")
    m.levels = m.render_levels = levels
    return o


def solidify(o, thickness, offset=0.0):
    m = o.modifiers.new("sol", "SOLIDIFY")
    m.thickness = thickness
    m.offset = offset
    return o


def fbm(p, scale=1.0, octaves=3):
    v, amp = 0.0, 1.0
    q = Vector(p) * scale
    for _ in range(octaves):
        v += noise.noise(q) * amp
        q = q * 2.03
        amp *= 0.5
    return v


def grid(nu, nv, fn, mat, closed_u=False, keep=None, name="grid", smooth=True):
    """Parametric surface fn(u, v) with u, v in 0..1; `keep(u, v)` filters faces by centre."""
    cols = nu if closed_u else nu + 1
    verts = [fn(i / nu, j / nv) for j in range(nv + 1) for i in range(cols)]
    faces = []
    for j in range(nv):
        for i in range(nu):
            if keep and not keep((i + 0.5) / nu, (j + 0.5) / nv):
                continue
            a, b = j * cols + i, j * cols + (i + 1) % cols
            faces.append((a, b, b + cols, a + cols))
    o = obj(name, verts, faces, mat, smooth)
    used = {i for f in faces for i in f}
    if len(used) != len(verts):  # drop loose vertices so auto-framing ignores them
        remap = {old: new for new, old in enumerate(sorted(used))}
        bpy.data.objects.remove(o)
        o = obj(name, [verts[i] for i in sorted(used)], [tuple(remap[i] for i in f) for f in faces], mat, smooth)
    return o


def lathe(profile, seg, mat, name="lathe", warp=None):
    """Revolve [(radius, z)] around Z. A radius of 0 at either end closes the surface."""
    verts, faces = [], []
    for r, z in profile:
        for i in range(seg):
            a = 2 * math.pi * i / seg
            p = Vector((r * math.cos(a), r * math.sin(a), z))
            verts.append(warp(p, a) if warp else p)
    for j in range(len(profile) - 1):
        for i in range(seg):
            a, b = j * seg + i, j * seg + (i + 1) % seg
            faces.append((a, b, b + seg, a + seg))
    return obj(name, verts, faces, mat)


def catmull(points, steps, closed=False):
    pts = [Vector(p) for p in points]
    n = len(pts)
    out = []
    for i in range(n if closed else n - 1):
        p0 = pts[(i - 1) % n] if closed or i > 0 else pts[0]
        p1, p2 = pts[i], pts[(i + 1) % n]
        p3 = pts[(i + 2) % n] if closed or i + 2 < n else pts[-1]
        for s in range(steps):
            t = s / steps
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    if not closed:
        out.append(pts[-1])
    return out


def tube(points, radius, mat, seg=12, closed=False, name="tube", taper=None, flat_z=1.0, normal=None):
    """Round (or flattened, along `normal`) tube swept along a polyline; taper(t) scales radius."""
    pts = [Vector(p) for p in points]
    n = len(pts)
    verts, faces = [], []
    ref = None
    for i, p in enumerate(pts):
        a = pts[(i - 1) % n] if closed or i > 0 else p
        b = pts[(i + 1) % n] if closed or i < n - 1 else p
        d = (b - a).normalized()
        if normal:
            side = d.cross(Vector(normal(p))).normalized()
        else:
            if ref is None:
                ref = d.orthogonal().normalized()
            ref = (ref - d * ref.dot(d)).normalized()
            side = ref
        up = d.cross(side).normalized()
        r = radius * (taper(i / max(1, n - 1)) if taper else 1.0)
        for k in range(seg):
            t = 2 * math.pi * k / seg
            verts.append(p + side * (math.cos(t) * r) + up * (math.sin(t) * r * flat_z))
    for i in range(n if closed else n - 1):
        for k in range(seg):
            a, b = i * seg + k, i * seg + (k + 1) % seg
            c = ((i + 1) % n) * seg
            faces.append((a, b, c + (k + 1) % seg, c + k))
    if not closed:
        faces.append(tuple(range(seg))[::-1])
        faces.append(tuple(range((n - 1) * seg, n * seg)))
    return obj(name, verts, faces, mat)


def ellipsoid(center, radii, mat, seg=32, rings=16, rot=None, name="ell"):
    verts, faces = [], []
    m = rot or Matrix.Identity(3)
    c = Vector(center)
    for j in range(rings + 1):
        ph = -math.pi / 2 + math.pi * j / rings
        for i in range(seg):
            th = 2 * math.pi * i / seg
            v = Vector((radii[0] * math.cos(ph) * math.cos(th), radii[1] * math.cos(ph) * math.sin(th),
                        radii[2] * math.sin(ph)))
            verts.append(c + m @ v)
    for j in range(rings):
        for i in range(seg):
            a, b = j * seg + i, j * seg + (i + 1) % seg
            faces.append((a, b, b + seg, a + seg))
    return obj(name, verts, faces, mat)


def prism(outline, depth, mat, y=0.0, bev=0.05, name="prism"):
    """Extrude an XZ outline along +Y by `depth`, front face at y."""
    n = len(outline)
    verts = [(x, y, z) for x, z in outline] + [(x, y + depth, z) for x, z in outline]
    faces = [tuple(range(n)), tuple(range(n, 2 * n))[::-1]]
    faces += [(i, i + n, (i + 1) % n + n, (i + 1) % n) for i in range(n)]
    o = obj(name, verts, faces, mat, smooth=True)
    if bev:
        bevel(o, bev, 3)
    return o


def stitches(path, mat, spacing=0.16, length=0.09, radius=0.018, normal=None):
    """Small raised thread segments along a polyline."""
    pts = [Vector(p) for p in path]
    acc = 0.0
    for a, b in zip(pts, pts[1:]):
        seg = b - a
        ln = seg.length
        if ln < 1e-6:
            continue
        d = seg / ln
        while acc < ln:
            p = a + d * acc
            tube([p - d * length / 2, p + d * length / 2], radius, mat, seg=6, name="stitch")
            acc += spacing
        acc -= ln


def tufts(samples, mats, seed, length=0.22, width=0.05, jitter=0.35):
    """Fur made of many small curved tapered blades. samples: [(point, normal, flow, mat_index, scale)]."""
    rng = random.Random(seed)
    buckets = [([], []) for _ in mats]
    for p, nrm, flow, mi, s in samples:
        verts, faces = buckets[mi]
        d = (flow + Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * jitter).normalized()
        d = (d - nrm * d.dot(nrm)).normalized()
        side = d.cross(nrm).normalized()
        ln = length * s * rng.uniform(0.7, 1.3)
        w = width * s * rng.uniform(0.7, 1.3)
        base = p - nrm * 0.02
        mid = p + d * ln * 0.5 + nrm * ln * 0.28
        tip = p + d * ln + nrm * ln * 0.30
        i = len(verts)
        verts += [base + side * w, base - side * w, mid - side * w * 0.65, mid + side * w * 0.65, tip,
                  mid + nrm * w * 0.6]
        faces += [(i, i + 3, i + 5), (i, i + 5, i + 1), (i + 1, i + 5, i + 2), (i + 3, i + 4, i + 5),
                  (i + 5, i + 4, i + 2)]
    for (verts, faces), m in zip(buckets, mats):
        if verts:
            obj("fur", verts, faces, m, smooth=True)


# ---------------------------------------------------------------- rig and render

def _scene_points():
    dg = bpy.context.evaluated_depsgraph_get()
    chunks = []
    for o in bpy.context.scene.objects:
        if o.type != "MESH":
            continue
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        a = np.empty(len(me.vertices) * 3, dtype=np.float32)
        me.vertices.foreach_get("co", a)
        a = a.reshape(-1, 3)
        m = np.array(ev.matrix_world, dtype=np.float32)
        chunks.append(a @ m[:3, :3].T + m[:3, 3])
        ev.to_mesh_clear()
    return np.concatenate(chunks)


def setup_rig(yaw=0.0, elevation=18.0, roll=0.0):
    """Turn the model (yaw/roll), normalise it to 4 units, add lights and the auto-fitted camera."""
    sc = bpy.context.scene
    root = bpy.data.objects.new("root", None)
    sc.collection.objects.link(root)
    for o in list(sc.objects):
        if o is not root and o.parent is None:
            o.parent = root
    root.rotation_euler = (0, math.radians(roll), math.radians(yaw))
    bpy.context.view_layer.update()
    pts = _scene_points()
    lo, hi = pts.min(0), pts.max(0)
    s = 4.0 / float((hi - lo).max())
    root.scale = (s, s, s)
    root.location = tuple(float(-v * s) for v in (lo + hi) / 2)
    bpy.context.view_layer.update()

    sc.render.engine = "CYCLES"
    cy = sc.cycles
    cy.samples = SAMPLES
    cy.device = "CPU"
    cy.use_denoising = False
    cy.seed = 7
    cy.use_adaptive_sampling = True
    cy.adaptive_threshold = 0.01
    cy.transparent_max_bounces = 24
    sc.render.resolution_x = sc.render.resolution_y = RENDER_SIZE
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.dither_intensity = 1.0
    vs = sc.view_settings
    vs.view_transform = "AgX"
    vs.look = "AgX - Medium High Contrast"
    vs.exposure = 0.25
    vs.gamma = 1.0

    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.42, 0.50, 0.68, 1)
    bg.inputs[1].default_value = 0.8

    def light(name, loc, energy, color, size):
        lt = bpy.data.lights.new(name, "AREA")
        lt.energy, lt.color, lt.size = energy, color, size
        o = bpy.data.objects.new(name, lt)
        sc.collection.objects.link(o)
        o.location = loc
        o.rotation_euler = (-Vector(loc)).to_track_quat("-Z", "Y").to_euler()

    light("key", (-3.5, -4, 4.5), 560, (1.0, 0.86, 0.66), 2.5)
    light("fill", (4.5, -3.5, 0.5), 130, (0.62, 0.76, 1.0), 4)
    light("rim", (3.5, 3, 3), 620, (1.0, 0.82, 0.55), 1.6)
    light("rim2", (-4, 2.5, 0.5), 260, (0.55, 0.72, 1.0), 2)

    cam = bpy.data.cameras.new("cam")
    co = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(co)
    sc.camera = co
    el = math.radians(elevation)
    co.location = (0, -14 * math.cos(el), 14 * math.sin(el))
    co.rotation_euler = (math.radians(90) - el, 0, 0)
    bpy.context.view_layer.update()
    pts = _scene_points()
    m = np.array(co.matrix_world.inverted(), dtype=np.float32)
    c = pts @ m[:3, :3].T + m[:3, 3]
    uv = c[:, :2] / -c[:, 2:3]
    lo, hi = uv.min(0), uv.max(0)
    ext = float((hi - lo).max())
    cam.sensor_width = 36
    cam.lens = 36 * FILL / ext
    mid = (lo + hi) / 2
    cam.shift_x = float(mid[0]) * cam.lens / 36
    cam.shift_y = float(mid[1]) * cam.lens / 36
    return sc


def load_rgba(path):
    """Top-row-first float RGBA, values as stored (display encoded)."""
    im = bpy.data.images.load(path)
    im.colorspace_settings.name = "Non-Color"
    w, h = im.size
    a = np.empty(w * h * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    bpy.data.images.remove(im)
    return a.reshape(h, w, 4)[::-1].copy()


def save_rgba(arr, path):
    h, w = arr.shape[:2]
    im = bpy.data.images.new("tmp", w, h, alpha=True, float_buffer=False)
    im.colorspace_settings.name = "Non-Color"
    im.alpha_mode = "STRAIGHT"
    im.pixels.foreach_set(np.ascontiguousarray(arr[::-1], dtype=np.float32).ravel())
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)


def resize(a, size):
    """Area filter in premultiplied space (no dark fringe); any target size up to the source."""
    def weights(src, dst):
        edges = np.linspace(0, src, dst + 1)
        left = np.arange(src)
        ov = np.minimum(edges[1:, None], left + 1) - np.maximum(edges[:-1, None], left)
        ov = np.clip(ov, 0, None)
        return (ov / ov.sum(1, keepdims=True)).astype(np.float32)

    pm = a.copy()
    pm[..., :3] *= pm[..., 3:4]
    wy, wx = weights(a.shape[0], size), weights(a.shape[1], size)
    small = np.einsum("ij,jkc->ikc", wy, pm, optimize=True)
    small = np.einsum("kl,ilc->ikc", wx, small, optimize=True)
    al = small[..., 3:4]
    rgb = np.where(al > 1e-6, small[..., :3] / np.maximum(al, 1e-6), 0.0)
    return np.concatenate([np.clip(rgb, 0, 1), np.clip(al, 0, 1)], axis=-1).astype(np.float32)


def icon_dir(icon_id):
    d = os.path.join(ICONS_ROOT, icon_id)
    os.makedirs(d, exist_ok=True)
    return d


def icon_path(icon_id, size):
    return os.path.join(ICONS_ROOT, icon_id, f"icon-{icon_id}-{size}.png")


def render_icon(icon_id, build, view):
    reset()
    build()
    sc = setup_rig(**view)
    icon_dir(icon_id)
    full = icon_path(icon_id, RENDER_SIZE)
    sc.render.filepath = full
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.image_settings.color_depth = "8"
    bpy.ops.render.render(write_still=True)
    a = load_rgba(full)
    for size in ICON_SIZES:
        save_rgba(resize(a, size), icon_path(icon_id, size))


# ---------------------------------------------------------------- contact sheet

SLOT_BACKGROUNDS = ("#14100c", "#d8c394")


def contact_sheet(sources, out_path, columns=5):
    """sources: list of RGBA arrays. For each background: a block of 256px cells, then a 48px row."""
    reset()
    cell, pad = 272, 8
    rows = math.ceil(len(sources) / columns)
    width = columns * cell + pad * 2
    block_h = rows * cell + 72 + pad * 2
    sheet = np.ones((block_h * len(SLOT_BACKGROUNDS), width, 4), dtype=np.float32)

    def put(a, x, y):
        al = a[..., 3:4]
        tgt = sheet[y:y + a.shape[0], x:x + a.shape[1], :3]
        tgt[...] = a[..., :3] * al + tgt * (1 - al)

    for bi, hexcol in enumerate(SLOT_BACKGROUNDS):
        top = bi * block_h
        sheet[top:top + block_h, :, :3] = [int(hexcol[i:i + 2], 16) / 255 for i in (1, 3, 5)]
        for i, a in enumerate(sources):
            x = pad + (i % columns) * cell + 8
            y = top + pad + (i // columns) * cell + 8
            sheet[y - 2:y + 258, x - 2:x + 258, :3] *= 0.9
            put(resize(a, 256), x, y)
            sx = pad + 8 + i * 60
            sy = top + pad + rows * cell + 12
            sheet[sy - 2:sy + 50, sx - 2:sx + 50, :3] *= 0.85
            put(resize(a, 48), sx, sy)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    save_rgba(sheet, out_path)
