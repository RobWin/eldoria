"""Toy nature kit (env-toy-*): chunky, blocky, faceted low-poly trees, bush, grass tuft, flower, rock and ground tiles.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_nature.py -- [--only id,id] [--list]
  node tools/assets.mjs prepare <id>      (export GLB with COLOR_0, validate, four plain renders)
  mise exec -- blender --background --factory-startup --python tools/gen/toy_nature_render.py     (coloured preview renders)

Writes per asset: assets/source/<id>.blend, assets/specs/<id>.json (measured size and triangles) and
assets/catalog/models/<id>.json (sidecar, built, not uploaded).

Look target (private design pictures, nothing traced or copied): broadleaf crowns as clusters of cuboid blocks on thick
square-ish brown trunks with root flare and a branch stub, conifers as stacked faceted pyramids, faceted blue-grey rocks,
grass blade tufts, a white flower with yellow centre, flagstone, speckled dirt and green grass ground tiles.

Technique (pattern of crown_kit_geo.py): no texture and no UVs that matter. Every face gets one flat sRGB colour
(palette x baked light from the face normal x block tint); the colour travels as the vertex colour attribute `Col`
(sRGB values, Roblox reads COLOR_0 as sRGB) and the ONE white material wires that attribute into Base Color, so the
glTF exporter (default settings) writes COLOR_0. Each asset is exactly one mesh object, authored in studs
(1 unit = 1 stud), z up, front = -Y, pivot at the ground centre. Deterministic: fixed seeds, no clock.
Reuse decision: bmesh and the repo's JSON conventions only; crown_kit_geo/common are not imported because they pull in
the house-kit stack (gv_lib, town_kit_geo) that these simple primitives do not need.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
MATERIAL = "Toy | flat colour"
LIGHT = Vector((-0.45, -0.55, 0.70)).normalized()
Z = Vector((0, 0, 1))


# ------------------------------------------------------------------ colour
def hx(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def lit(n):
    """Baked light factor of a face normal: bright tops, mid sun side, dark shade side and underside."""
    if n.z < -0.5:
        return 0.64
    f = 0.60 + 0.50 * max(n.dot(LIGHT), 0.0)
    if n.z > 0.7:
        f *= 1.06
    return f


def clamp(c):
    return tuple(max(0.0, min(1.0, v)) for v in c)


class Part:
    """Convex solids and quads collected as faces with one sRGB colour per corner."""

    def __init__(self):
        self.faces = []

    def poly(self, pts, col, hint, ao=None, tint=1.0):
        pts = [Vector(p) for p in pts]
        n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        if n.length < 1e-9:
            return
        c = sum(pts, Vector()) / len(pts)
        if n.dot(c - hint) < 0:
            pts.reverse()
            n = -n
        n.normalize()
        base = hx(col) if isinstance(col, str) else col
        k = lit(n) * tint
        cols = []
        for p in pts:
            a = ao(p) if ao else 1.0
            cols.append(clamp((base[0] * k * a, base[1] * k * a, base[2] * k * a)) + (1.0,))
        self.faces.append((pts, cols))

    def solid(self, bot, top, cols, hint=None, ao=None, tint=1.0, apex=False, caps=True):
        """Prism/frustum between two equal-length point rings (or a pyramid with apex=True: `top` is one point).
        cols = (side, top, bottom) hex or rgb."""
        n = len(bot)
        side, ctop, cbot = cols
        allp = list(bot) + ([top] if apex else list(top))
        h = hint if hint is not None else sum((Vector(p) for p in allp), Vector()) / len(allp)
        for i in range(n):
            j = (i + 1) % n
            if apex:
                self.poly([bot[i], bot[j], top], side, h, ao, tint)
            else:
                self.poly([bot[i], bot[j], top[j], top[i]], side, h, ao, tint)
        if caps:
            if not apex:
                self.poly(top, ctop, h, ao, tint)
            self.poly(bot, cbot, h, ao, tint)

    def tris(self):
        return sum(len(p) - 2 for p, _ in self.faces)


def ring(cx, cy, z, rx, ry, n, yaw=0.0, jit=0.0, rng=None, start=0.0):
    out = []
    for i in range(n):
        a = start + 2 * math.pi * i / n
        x, y = math.cos(a) * rx, math.sin(a) * ry
        c, s = math.cos(yaw), math.sin(yaw)
        px, py, pz = cx + x * c - y * s, cy + x * s + y * c, z
        if jit and rng:
            px += rng.uniform(-jit, jit)
            py += rng.uniform(-jit, jit)
            pz += rng.uniform(-jit, jit) * 0.5
        out.append(Vector((px, py, pz)))
    return out


def rect(cx, cy, z, hx_, hy_, yaw=0.0, jit=0.0, rng=None):
    """Four corners of a rectangle (half sizes) rotated by yaw, optionally jittered."""
    out = []
    c, s = math.cos(yaw), math.sin(yaw)
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        x, y = sx * hx_, sy * hy_
        p = Vector((cx + x * c - y * s, cy + x * s + y * c, z))
        if jit and rng:
            p += Vector((rng.uniform(-jit, jit), rng.uniform(-jit, jit), rng.uniform(-jit, jit) * 0.5))
        out.append(p)
    return out


def block(part, cx, cy, z0, w, d, h, cols, rng, taper=0.9, yaw_deg=6.0, jit=0.1, tint=None, ao=None, shear=(0, 0)):
    """Chunky cuboid: slightly tapered towards the top, yawed and jittered so it reads hand-faceted."""
    yaw = math.radians(rng.uniform(-yaw_deg, yaw_deg))
    t = tint if tint is not None else rng.uniform(0.9, 1.1)
    bot = rect(cx, cy, z0, w / 2, d / 2, yaw, jit, rng)
    top = rect(cx + shear[0], cy + shear[1], z0 + h, w / 2 * taper, d / 2 * taper, yaw, jit, rng)
    part.solid(bot, top, cols, ao=ao, tint=t)


def obox(part, centre, half, rot, cols, tint=1.0, taper=1.0, ao=None):
    """Oriented box: local half sizes (x, y, z), rotation matrix; taper scales the +z end."""
    pts = {}
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                k = taper if sz > 0 else 1.0
                pts[(sx, sy, sz)] = Vector(centre) + rot @ Vector((sx * half[0] * k, sy * half[1] * k, sz * half[2]))
    bot = [pts[(-1, -1, -1)], pts[(1, -1, -1)], pts[(1, 1, -1)], pts[(-1, 1, -1)]]
    top = [pts[(-1, -1, 1)], pts[(1, -1, 1)], pts[(1, 1, 1)], pts[(-1, 1, 1)]]
    part.solid(bot, top, cols, ao=ao, tint=tint)


# ------------------------------------------------------------------ palettes (sRGB hex)
LEAF = ("#3F8A2B", "#56A032", "#3A7A2A")          # side, top, bottom
LEAF_DARK = ("#2F7228", "#459030", "#2E6424")
LEAF_LIGHT = ("#4F9A34", "#6BB63C", "#3F8530")
BARK = ("#A8683A", "#BC7C4C", "#8A5430")
BARK_DARK = ("#96592F", "#A8683A", "#7A4A2A")
SPRUCE = ("#2E7A3A", "#4A9A45", "#276A32")
SPRUCE_DARK = ("#27683A", "#3C8238", "#205A2C")
ROCK = ("#8C8981", "#B4B0A7", "#6A6761")
GRASS_BASE, GRASS_TIP = "#3F8022", "#8BC845"
SOIL_SIDE = "#5B3F2B"


def ao_ground(strength=0.3, scale=2.2):
    return lambda p: 1.0 - strength * math.exp(-max(p.z, 0) / scale)


# ------------------------------------------------------------------ assets
def facet_trunk(p, z0, z1, hw0, hw1, ox, oy, yaw, cols, rng, ao, bump=0.16):
    """Massive square trunk segment whose four sides are each split into three vertical plank facets (middle one proud)."""
    def ringpts(z, hw, off):
        pts = []
        c, s = math.cos(yaw), math.sin(yaw)
        for (ax, ay, bx, by) in ((-1, -1, 1, -1), (1, -1, 1, 1), (1, 1, -1, 1), (-1, 1, -1, -1)):
            for t, b in ((0.0, 0.0), (1 / 3, bump), (2 / 3, bump)):
                x = (ax + (bx - ax) * t) * hw
                y = (ay + (by - ay) * t) * hw
                nx, ny = (by - ay), -(bx - ax)                 # outward normal of this side
                ln = math.hypot(nx, ny) or 1.0
                x += nx / ln * b * (1 if t else 0)
                y += ny / ln * b * (1 if t else 0)
                pts.append(Vector((ox + x * c - y * s, oy + x * s + y * c, z)))
        return pts
    bot, top = ringpts(z0, hw0, 0), ringpts(z1, hw1, 0)
    n = len(bot)
    side, ctop, cbot = cols
    cen = (sum(bot, Vector()) + sum(top, Vector())) / (2 * n)
    for i in range(n):
        j = (i + 1) % n
        t = (0.86, 1.1, 0.94)[i % 3] * rng.uniform(0.97, 1.03)
        p.poly([bot[i], bot[j], top[j], top[i]], side, cen, ao, t)
    p.poly(top, ctop, cen, ao, 1.0)
    p.poly(bot, cbot, cen, ao, 1.0)


def build_oak(rng):
    p = Part()
    ao = ao_ground(0.10, 2.5)
    yaw = math.radians(6)
    # root flare: wide base, four ground roots
    facet_trunk(p, 0.0, 3.2, 5.6, 4.0, 0, 0, yaw, BARK_DARK, rng, ao, 0.2)
    for k, ang in enumerate((15, 105, 195, 285)):
        a = math.radians(ang + rng.uniform(-6, 6))
        cx, cy = math.cos(a) * 5.6, math.sin(a) * 5.6
        obox(p, (cx, cy, 0.9), (2.3, 1.5, 1.1), Matrix.Rotation(a, 3, "Z"), BARK if k % 2 else BARK_DARK, tint=rng.uniform(0.95, 1.05), ao=ao)
    # massive trunk, three segments with small offsets
    facet_trunk(p, 3.0, 9.0, 4.0, 3.7, 0.0, 0.0, yaw, BARK, rng, ao)
    facet_trunk(p, 8.8, 14.6, 3.7, 3.5, 0.2, -0.1, yaw + 0.05, BARK_DARK, rng, ao)
    facet_trunk(p, 14.4, 19.0, 3.5, 3.4, -0.1, 0.15, yaw + 0.1, BARK, rng, ao)
    # branch stubs
    obox(p, (5.4, 0.3, 11.0), (1.5, 1.5, 3.4), Matrix.Rotation(math.radians(8), 3, "Z") @ Matrix.Rotation(math.radians(55), 3, "Y"), BARK, tint=1.04, taper=0.8)
    obox(p, (-5.0, -0.8, 12.0), (1.2, 1.2, 2.4), Matrix.Rotation(math.radians(-50), 3, "Y"), BARK_DARK, taper=0.8)
    # crown: three flat-topped stepped layers of big cuboids, wider than the trunk by far
    def lay(z0, h, centre, ring_r, n, w, ph, cols):
        block(p, 0, 0, z0, centre, centre, h, cols[0], rng, taper=0.97, yaw_deg=3, jit=0.08, tint=rng.uniform(0.94, 1.02))
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-6, 6))
            rr = ring_r * rng.uniform(0.95, 1.05)
            ww = w * rng.uniform(0.9, 1.1)
            block(p, math.cos(a) * rr, math.sin(a) * rr, z0 + rng.uniform(-0.4, 0.5), ww, ww * rng.uniform(0.92, 1.05), h * rng.uniform(0.9, 1.1),
                  cols[(i + 1) % 3], rng, taper=0.97, yaw_deg=4, jit=0.08, tint=rng.uniform(0.9, 1.08))
    lay(14.2, 4.6, 14.0, 8.6, 7, 10.0, 10, (LEAF_DARK, LEAF, LEAF_LIGHT))
    lay(18.0, 4.2, 11.5, 5.2, 5, 8.4, 30, (LEAF, LEAF_LIGHT, LEAF_DARK))
    lay(21.4, 3.2, 8.0, 2.6, 3, 5.4, 60, (LEAF_LIGHT, LEAF, LEAF_LIGHT))
    return p


def build_spruce(rng):
    p = Part()
    ao = ao_ground(0.25, 2.0)
    facet_trunk(p, 0.0, 6.0, 1.7, 1.5, 0, 0, math.radians(0), BARK, rng, ao, 0.0)
    # stacked octagonal tiers, each starting inside the one below so the lower rim overhangs cleanly
    tiers = [(3.4, 8.2, 6.6), (7.4, 6.9, 6.0), (11.2, 5.7, 5.4), (14.8, 4.6, 5.0), (18.0, 3.5, 4.5), (20.9, 2.4, 5.1)]
    n = 8
    for i, (z0, r, h) in enumerate(tiers):
        yaw = math.radians(22.5 * (i % 2))
        cols = SPRUCE if i % 2 == 0 else SPRUCE_DARK
        bot = ring(0, 0, z0, r, r, n, yaw, start=math.radians(22.5))
        if i < len(tiers) - 1:
            top = ring(0, 0, z0 + h, r * 0.5, r * 0.5, n, yaw, start=math.radians(22.5))
            p.solid(bot, top, cols, tint=1.0)
        else:
            p.solid(bot, Vector((0.0, 0.0, 26.0)), cols, apex=True, tint=1.02)
    return p


def build_bush(rng):
    p = Part()
    ao = ao_ground(0.2, 1.2)
    cols = (LEAF, LEAF_DARK, LEAF_LIGHT)
    k = 0

    def put(x, y, z, w, h):
        nonlocal k
        block(p, x, y, z, w, w * rng.uniform(0.9, 1.1), h, cols[k % 3], rng, taper=0.92, yaw_deg=9, jit=0.05, ao=ao, tint=rng.uniform(0.9, 1.08))
        k += 1
    for i in range(8):                                    # outer foot ring
        a = math.radians(45 * i + rng.uniform(-8, 8))
        put(math.cos(a) * 1.95, math.sin(a) * 1.95, 0.0, 1.5, rng.uniform(1.1, 1.5))
    for i in range(6):                                    # second step
        a = math.radians(60 * i + 20 + rng.uniform(-8, 8))
        put(math.cos(a) * 1.1, math.sin(a) * 1.1, 0.9, 1.6, rng.uniform(1.2, 1.5))
    for i in range(3):                                    # crown step
        a = math.radians(120 * i + 10)
        put(math.cos(a) * 0.5, math.sin(a) * 0.5, 2.0, 1.4, 1.4)
    for i in range(6):                                    # low outer lumps
        a = math.radians(60 * i + 40)
        put(math.cos(a) * 2.2, math.sin(a) * 2.2, 0.0, 1.0, 0.8)
    return p


def grad_poly(p, pts, hint, cf):
    p.poly(pts, "#FFFFFF", hint)
    f = p.faces[-1][0]
    k = lit(_n(f))
    p.faces[-1] = (f, [clamp(tuple(v * k for v in cf(q.z))) + (1.0,) for q in f])


def build_tuft(rng):
    """Five broad chunky blades fanned in a V (lean angles -48..48 deg), each: base rectangle, mid rectangle, tip point."""
    p = Part()
    base, tip_c = hx("#6C9F36"), hx("#B2D856")
    cf = lambda z: tuple(a + (b - a) * min(1.0, max(0.0, z / 1.6)) for a, b in zip(base, tip_c))
    blades = [(-48, 1.05, -15, 0.0), (-24, 1.4, 12, 0.1), (0, 1.62, 0, -0.1), (24, 1.35, -14, 0.1), (48, 1.0, 16, 0.0)]
    for th, h, phi, y0 in blades:
        t, f = math.radians(th), math.radians(phi)

        def dirv(a):
            return Vector((math.sin(a) * math.cos(f), math.sin(a) * math.sin(f), math.cos(a)))
        side = Vector((-math.sin(f), math.cos(f), 0)) if False else Vector((-math.sin(f) * 1.0, math.cos(f), 0)).normalized()
        thick = dirv(t).cross(side).normalized()
        b = Vector((math.sin(t) * 0.12, y0, 0.0))
        w0, w1, tk = 0.3, 0.26, 0.07
        mid = b + dirv(t) * h * 0.52 + dirv(t * 1.8).normalized() * 0.0
        tip = b + dirv(t * 1.7) * h
        r0 = [b + side * sx * w0 + thick * sy * tk for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        r1 = [mid + side * sx * w1 + thick * sy * tk for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        hint = b + dirv(t) * h * 0.3
        for i in range(4):
            j = (i + 1) % 4
            grad_poly(p, [r0[i], r0[j], r1[j], r1[i]], hint, cf)
            grad_poly(p, [r1[i], r1[j], tip], hint, cf)
    return p


def _n(pts):
    n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
    n.normalize()
    return n


def build_flower(rng):
    p = Part()
    stem = ("#3E7F23", "#5BA032", "#2C5F22")
    p.solid(ring(0, 0, 0, 0.09, 0.09, 3, 0.2), ring(0, 0.0, 1.05, 0.08, 0.08, 3, 0.2), stem, tint=1.0)
    for sgn, z in ((1, 0.28), (-1, 0.5)):
        obox(p, (0.28 * sgn, 0.0, z + 0.15), (0.06, 0.16, 0.26), Matrix.Rotation(math.radians(55 * sgn), 3, "Y"), stem, taper=0.5)
    hz = 1.08
    for i in range(6):                                   # six petals, inner ends buried in the centre block, neighbours touching
        a = math.radians(60 * i + 8)
        rot = Matrix.Rotation(a, 3, "Z")
        c = rot @ Vector((0.4, 0, 0))
        obox(p, (c.x, c.y, hz + (0.05 if i % 2 else 0.0)), (0.3, 0.21, 0.07), rot, ("#F4F0E6", "#FFFFFF", "#D6D2C6"), tint=rng.uniform(0.96, 1.04), taper=0.9)
    p.poly(ring(0, 0, hz + 0.05, 0.36, 0.36, 6), "#F4F0E6", Vector((0, 0, hz - 1)))      # fills the wedge gaps between the petals
    block(p, 0, 0, hz - 0.04, 0.4, 0.4, 0.22, ("#E8B21F", "#FFD83A", "#B98A1C"), rng, taper=0.85, yaw_deg=20, jit=0.0, tint=1.0)
    return p


def hull_part(part, pts, cols, rng, ao=None, noise=0.04):
    bm = bmesh.new()
    for q in pts:
        bm.verts.new(q)
    res = bmesh.ops.convex_hull(bm, input=bm.verts, use_existing_faces=False)
    del res
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(4), verts=bm.verts, edges=bm.edges)
    bm.normal_update()
    cen = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
    faces = sorted(bm.faces, key=lambda f: (round(f.calc_center_median().z, 3), round(f.calc_center_median().x, 3), round(f.calc_center_median().y, 3)))
    for f in faces:
        n = f.normal.copy()
        if n.z > 0.55:
            c = cols[1]
        elif n.z < -0.5:
            c = cols[2]
        else:
            c = cols[0]
        part.poly([v.co.copy() for v in f.verts], c, cen, ao=ao, tint=rng.uniform(1 - noise * 2, 1 + noise * 2))
    bm.free()


def build_rock(rng):
    """One large slab boulder: flat sloped faces, a tilted flat top, warm neutral grey."""
    p = Part()
    ao = ao_ground(0.15, 1.2)
    pts = [(-2.5, -1.6, 0), (0.5, -2.0, 0), (2.5, -1.0, 0), (2.6, 1.4, 0), (0.3, 2.0, 0), (-2.4, 1.2, 0),
           (-2.3, -1.5, 1.4), (0.6, -1.9, 1.3), (2.35, -0.9, 1.7), (2.25, 1.2, 1.9), (-2.2, 1.0, 1.8),
           (-1.3, -0.9, 2.95), (1.3, -0.7, 3.0), (1.1, 1.0, 2.55), (-1.5, 0.8, 2.7)]
    hull_part(p, [Vector(q) for q in pts], ROCK, rng, ao=ao, noise=0.05)
    return p


TILE = 8.0
THICK = 0.5


def slab(part, z1, cols, hint_z=0.0):
    h = Vector((0, 0, z1 / 2))
    a, b = TILE / 2, TILE / 2
    pts = [(-a, -b), (a, -b), (a, b), (-a, b)]
    bot = [Vector((x, y, 0)) for x, y in pts]
    top = [Vector((x, y, z1)) for x, y in pts]
    part.solid(bot, top, cols, hint=h)                   # closed: sides, mortar top, bottom


def build_grass_tile(rng):
    p = Part()
    patch = ["#6A9E3A", "#70A43F", "#659837"]            # muted olive greens, 2 x 2 stud patches
    h = Vector((0, 0, THICK / 2))
    a = TILE / 2
    for (ax, ay, bx, by) in ((-a, -a, a, -a), (a, -a, a, a), (a, a, -a, a), (-a, a, -a, -a)):
        p.poly([(ax, ay, 0), (bx, by, 0), (bx, by, 0.32), (ax, ay, 0.32)], SOIL_SIDE, h)
        p.poly([(ax, ay, 0.32), (bx, by, 0.32), (bx, by, THICK), (ax, ay, THICK)], "#5F9435", h)
    p.poly([(-a, -a, 0), (a, -a, 0), (a, a, 0), (-a, a, 0)], "#3B2A1C", h)
    pc = [[rng.choice(patch) for _ in range(4)] for _ in range(4)]
    for i in range(8):
        for j in range(8):
            x0, y0 = -a + i, -a + j
            p.poly([(x0, y0, THICK), (x0 + 1, y0, THICK), (x0 + 1, y0 + 1, THICK), (x0, y0 + 1, THICK)], pc[i // 2][j // 2], h, tint=rng.uniform(0.985, 1.015))
    return p


def build_dirt_tile(rng):
    p = Part()
    browns = ["#A5774F", "#9E7049", "#AA7C54", "#9A6C47", "#A27350"]
    h = Vector((0, 0, THICK / 2))
    a = TILE / 2
    for (ax, ay, bx, by) in ((-a, -a, a, -a), (a, -a, a, a), (a, a, -a, a), (-a, a, -a, -a)):
        p.poly([(ax, ay, 0), (bx, by, 0), (bx, by, THICK), (ax, ay, THICK)], "#7A5238", h)
    p.poly([(-a, -a, 0), (a, -a, 0), (a, a, 0), (-a, a, 0)], "#3B2A1C", h)
    for i in range(8):
        for j in range(8):
            x0, y0 = -a + i, -a + j
            p.poly([(x0, y0, THICK), (x0 + 1, y0, THICK), (x0 + 1, y0 + 1, THICK), (x0, y0 + 1, THICK)], rng.choice(browns), h, tint=rng.uniform(0.97, 1.03))
    z = THICK + 0.03
    stones = [(-2.2, 1.9), (2.6, -2.8), (0.5, 3.0), (-2.9, -2.2), (1.6, 0.6)]
    placed = list(stones)
    n = 0
    for k in range(400):                                  # fine speckle: many small flecks, none overlapping
        if n >= 56:
            break
        x, y = rng.uniform(-a + 0.4, a - 0.4), rng.uniform(-a + 0.4, a - 0.4)
        if any((x - qx) ** 2 + (y - qy) ** 2 < 0.36 for qx, qy in placed):
            continue
        placed.append((x, y))
        n += 1
        w, d = rng.uniform(0.14, 0.36), rng.uniform(0.14, 0.3)
        c = rng.choice(["#BC9068", "#B28560", "#8A5C3E", "#926244"])
        p.poly(rect(x, y, z, w / 2, d / 2, rng.uniform(0, math.pi)), c, h, tint=1.0)
    for x, y in stones:                                   # small grey stones
        block(p, x, y, THICK, rng.uniform(0.4, 0.7), rng.uniform(0.3, 0.5), 0.14, ("#8F8C86", "#AEABA4", "#5F5C57"), rng, taper=0.9, yaw_deg=40, jit=0.0, tint=1.0)
    return p


def build_flagstone(rng):
    p = Part()
    slab_h = 0.40
    a = TILE / 2
    slab(p, slab_h, ("#6E6A64", "#7E7A73", "#3A3835"))
    rows = [(0.0, 1.5, [3.1, 5.9]), (1.5, 2.7, [1.2, 4.6, 6.9]), (2.7, 4.4, [3.6, 6.3]), (4.4, 5.5, [2.0, 5.1]), (5.5, 7.0, [2.9, 4.9, 7.1]), (7.0, 8.0, [3.9])]
    gap = 0.14
    greys = ["#9A968E", "#A39F96", "#8E8A83", "#AAA59B", "#938F88", "#9C9790", "#A8A096"]
    for (y0, y1, cuts) in rows:
        xs = [0.0] + cuts + [TILE]
        for k in range(len(xs) - 1):
            x0, x1 = xs[k], xs[k + 1]
            bx0, bx1 = x0 + gap / 2 - a, x1 - gap / 2 - a
            by0, by1 = y0 + gap / 2 - a, y1 - gap / 2 - a
            c = rng.choice(greys)
            t = rng.uniform(0.94, 1.07)
            j = lambda: rng.uniform(-0.1, 0.1)
            ins = 0.12
            bot = [Vector(v) for v in ((bx0, by0, slab_h), (bx1, by0, slab_h), (bx1, by1, slab_h), (bx0, by1, slab_h))]
            top = [Vector(v) for v in ((bx0 + ins + abs(j()), by0 + ins + abs(j()), THICK), (bx1 - ins - abs(j()), by0 + ins + abs(j()), THICK),
                                       (bx1 - ins - abs(j()), by1 - ins - abs(j()), THICK + j() * 0.2), (bx0 + ins + abs(j()), by1 - ins - abs(j()), THICK))]
            hh = Vector(((bx0 + bx1) / 2, (by0 + by1) / 2, (slab_h + THICK) / 2))
            p.solid(bot, top, (c, c, c), hint=hh, tint=t, caps=False)
            p.poly(top, c, hh, tint=t * 1.05)
    return p


ASSETS = {
    "env-toy-oak-a": dict(fn=build_oak, seed=101, cat="vegetation", tris=1000, collision=("Hull", "trunk", [8.0, 8.0, 19.0], [0, 0, 9.5]),
                          summary="Toy oak A: broadleaf tree with a crown of clustered cuboid blocks on a thick square-ish trunk with root flare and a branch stub, about 24 studs tall.",
                          tags=["toy", "tree", "oak", "broadleaf", "blocky", "forest"], ground="grass, forest floor", slope=25, spacing=14, with_=["env-toy-bush-a", "env-toy-grass-tuft-a", "env-toy-rock-chunk-a"], density=[1, 4]),
    "env-toy-spruce-a": dict(fn=build_spruce, seed=102, cat="vegetation", tris=600, collision=("Hull", "trunk", [3.4, 3.4, 6.5], [0, 0, 3.25]),
                             summary="Toy spruce A: conifer of six stacked octagonal pyramids on a short square trunk, about 26 studs tall.",
                             tags=["toy", "tree", "spruce", "conifer", "faceted", "forest"], ground="grass, forest floor", slope=30, spacing=10, with_=["env-toy-rock-chunk-a", "env-toy-grass-tuft-a"], density=[2, 6]),
    "env-toy-bush-a": dict(fn=build_bush, seed=103, cat="vegetation", tris=300, collision=None,
                           summary="Toy bush A: low stepped cluster of 23 small chunky green blocks, about 5 x 5 x 3.5 studs.",
                           tags=["toy", "bush", "shrub", "blocky"], ground="grass, forest edge", slope=30, spacing=3, with_=["env-toy-oak-a", "env-toy-flower-white-a"], density=[2, 6]),
    "env-toy-grass-tuft-a": dict(fn=build_tuft, seed=104, cat="vegetation", tris=60, collision=None,
                                 summary="Toy grass tuft A: five broad chunky blades fanned in a V, about 2 studs wide and 1.6 tall.",
                                 tags=["toy", "grass", "tuft", "blades", "scatter"], ground="grass, path edges", slope=35, spacing=1, with_=["env-toy-flower-white-a", "env-toy-ground-grass"], density=[20, 60]),
    "env-toy-flower-white-a": dict(fn=build_flower, seed=105, cat="vegetation", tris=120, collision=None,
                                   summary="Toy white flower A: six chunky white petals around a yellow centre on a slim stem, about 1.3 studs tall.",
                                   tags=["toy", "flower", "white", "scatter"], ground="grass, meadow", slope=25, spacing=1, with_=["env-toy-grass-tuft-a"], density=[4, 14]),
    "env-toy-rock-chunk-a": dict(fn=build_rock, seed=106, cat="rock", tris=150, collision=("Hull", "rock", [5.0, 4.0, 3.0], [0, 0, 1.5]),
                                 summary="Toy rock chunk A: one large flat-faceted slab boulder in warm neutral grey, about 5 x 4 x 3 studs.",
                                 tags=["toy", "rock", "boulder", "faceted", "grey"], ground="grass, dirt, path edges", slope=35, spacing=4, with_=["env-toy-grass-tuft-a", "env-toy-spruce-a"], density=[1, 5]),
    "env-toy-paving-flagstone": dict(fn=build_flagstone, seed=107, cat="terrain", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                     summary="Toy flagstone paving tile: 8 x 8 studs, 0.5 thick, six rows of warm grey flagstones with mortar joints, seamless on the 8-stud grid.",
                                     tags=["toy", "ground", "tile", "paving", "flagstone", "path"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-ground-grass", "env-toy-ground-dirt-path"], density=None),
    "env-toy-ground-dirt-path": dict(fn=build_dirt_tile, seed=108, cat="terrain", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                     summary="Toy dirt path tile: 8 x 8 studs, 0.5 thick, speckled brown earth with a few grey pebbles, seamless on the 8-stud grid.",
                                     tags=["toy", "ground", "tile", "dirt", "path"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-ground-grass", "env-toy-paving-flagstone"], density=None),
    "env-toy-ground-grass": dict(fn=build_grass_tile, seed=109, cat="terrain", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                 summary="Toy grass ground tile: 8 x 8 studs, 0.5 thick, patchwork of bright greens with a soil rim, seamless on the 8-stud grid.",
                                 tags=["toy", "ground", "tile", "grass", "meadow"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-grass-tuft-a", "env-toy-flower-white-a"], density=None),
}


# ------------------------------------------------------------------ blender output
def make_material():
    m = bpy.data.materials.new(MATERIAL)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.9
    bsdf.inputs["Metallic"].default_value = 0.0
    return m


def emit(aid, part):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    me = bpy.data.meshes.new(aid)
    bm = bmesh.new()
    for pts, _ in part.faces:
        bm.faces.new([bm.verts.new(q) for q in pts])
    bm.to_mesh(me)
    bm.free()
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    flat = []
    for poly, (_, cols) in zip(me.polygons, part.faces):
        assert poly.loop_total == len(cols)
        for c in cols:
            flat.extend(c)
    attr.data.foreach_set("color", flat)
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = me.color_attributes.find("Col")
    me.materials.append(make_material())
    me.shade_flat()
    me.update()
    o = bpy.data.objects.new(aid, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def bounds(o):
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo = Vector(tuple(min(q[i] for q in pts) for i in range(3)))
    hi = Vector(tuple(max(q[i] for q in pts) for i in range(3)))
    return lo, hi


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def spec_for(aid, cfg, tris, lo, hi):
    dims = [round(hi[i] - lo[i], 3) for i in range(3)]
    coll = cfg["collision"]
    if coll:
        fid, name, size, centre = coll
        collision = {
            "export": None,
            "proxies": [{"name": f"COL {name}", "module": "mesh", "fidelity": fid, "sizeStuds": size, "centerStuds": centre}],
            "note": (("trunk-only hull proxy sized to the main trunk (%s studs); the root flare, branch stubs and crown are visible but NOT collidable (CanCollide false)" % "x".join(str(v) for v in size)) if "tree" in cfg["tags"]
                     else "simple Box/Hull proxy to build in Studio; no separate collision GLB is exported yet"),
        }
    else:
        collision = {"export": None, "proxies": [], "note": "no collision: CanCollide false (foliage, tuft, flower)"}
    vegetation = cfg["cat"] == "vegetation"
    return {
        "id": aid,
        "category": "environment",
        "subcategory": {"vegetation": "vegetation", "rock": "rock", "terrain": "ground"}[cfg["cat"]],
        "description": cfg["summary"],
        "maxTriangles": cfg["tris"],
        "maxTrianglesPerMesh": cfg["tris"],
        "budgetBasis": "per-asset cap set by the owner brief before measuring; chunky toy look, flat vertex colours, no texture",
        "dimensions": dims,
        "units": "studs (1 Blender unit = 1 stud; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer reads 1 file unit as 1 stud.",
        "scale": {"authoredIn": "studs", "scaledByOnSave": 1.0},
        "pivot": "ground at the object centre (x = 0, y = 0, z = 0 at the ground)",
        "front": "-Y in Blender (+Z in glTF); static geometry, anchored; any yaw is valid" if vegetation or cfg["cat"] == "rock" else "-Y in Blender (+Z in glTF); tile on the 8-stud grid, edges seamless, rotate in 90 degree steps",
        "streaming": "extent < 64 studs (checked at generation)",
        "modules": [{
            "name": "mesh", "role": "scatter-piece" if vegetation or cfg["cat"] == "rock" else "ground-tile", "triangles": tris,
            "cell_origin_m": [0, 0, 0], "cell_modules": [1, 1, 1], "materials": [MATERIAL],
            "note": "single mesh object, ground pivot", "extentStuds": dims,
        }],
        "collision": collision,
        "materials": [MATERIAL],
        "textures": {
            "convention": "none: one white material, colour as the vertex attribute Col (sRGB, written as COLOR_0)",
            "vertexColour": "Col (corner domain): palette colour x baked light from the face normal x block tint x ground AO; the material wires it into Base Color",
            "alpha": "none",
            "provenance": "procedural: tools/gen/toy_nature.py from fixed seeds; the private design pictures were looked at only, nothing traced, copied or embedded",
            "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
            "studioStatus": "not uploaded; vertex-colour use in Studio unverified",
        },
        "source": f"assets/source/{aid}.blend",
        "generator": "tools/gen/toy_nature.py",
        "provenance": "procedural (generated from code; no third-party meshes or textures)",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "reuseDecision": "own small generator on bmesh; follows the flat-vertex-colour technique of crown_kit_geo.py without importing the house-kit stack; no external asset or dependency",
        "approval": "preview candidate - not imported, not uploaded, not checked in Roblox Studio",
        "notes": "Preview set for the owner's design review; compare with the in-game design pictures before any upload.",
    }


def sidecar_for(aid, cfg):
    placement = {"ground": cfg["ground"], "maxSlopeDeg": cfg["slope"], "clearanceStuds": cfg["spacing"], "goesWith": cfg["with_"]}
    if cfg["density"]:
        placement["density"] = {"per100x100": cfg["density"]}
    return {
        "id": aid, "summary": cfg["summary"], "category": cfg["cat"], "realms": [], "tags": cfg["tags"], "ids": [],
        "placement": placement,
        "notes": "Own work (procedural, tools/gen/toy_nature.py; look and layout in the spec). Renders (front, side, rear, three-quarter, coloured with the vertex colours) reviewed by the implementing agent on 2026-12-27; owner review pending. Not uploaded, not imported, not verified in Studio.",
    }


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(ASSETS)
    if "--list" in argv:
        print("\n".join(ASSETS))
        return
    report = {}
    for aid in only:
        cfg = ASSETS[aid]
        part = cfg["fn"](random.Random(cfg["seed"]))
        o = emit(aid, part)
        lo, hi = bounds(o)
        tris = part.tris()
        if tris > cfg["tris"]:
            raise SystemExit(f"{aid}: {tris} triangles exceed the cap {cfg['tris']}")
        bpy.ops.wm.save_as_mainfile(filepath=str(REPO / "assets" / "source" / f"{aid}.blend"))
        write_json(REPO / "assets" / "specs" / f"{aid}.json", spec_for(aid, cfg, tris, lo, hi))
        write_json(REPO / "assets" / "catalog" / "models" / f"{aid}.json", sidecar_for(aid, cfg))
        report[aid] = {"tris": tris, "size": [round(hi[i] - lo[i], 2) for i in range(3)], "zmin": round(lo.z, 3)}
        print(aid, report[aid])


main()
