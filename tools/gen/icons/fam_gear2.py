"""Consumables, clothing and jewellery."""
import math
import random

import bpy
from mathutils import Matrix, Vector

import icon_studio as s


def _interp(table, t):
    if t <= table[0][0]:
        return table[0][1]
    for (a, va), (b, vb) in zip(table, table[1:]):
        if t <= b:
            k = (t - a) / (b - a)
            k = k * k * (3 - 2 * k)
            return va + (vb - va) * k
    return table[-1][1]


def fuse(build, mat, voxel=0.045, smooth=8):
    """Run build(), merge the closed meshes it created by voxel remesh into one soft form."""
    before = set(bpy.context.scene.objects)
    build()
    new = [o for o in bpy.context.scene.objects if o not in before]
    verts, faces = [], []
    for o in new:
        n = len(verts)
        verts += [o.matrix_world @ v.co for v in o.data.vertices]
        faces += [tuple(n + i for i in p.vertices) for p in o.data.polygons]
    for o in new:
        bpy.data.objects.remove(o)
    o = s.obj("fused", verts, faces, mat)
    m = o.modifiers.new("remesh", "REMESH")
    m.mode, m.voxel_size, m.use_smooth_shade = "VOXEL", voxel, True
    sm = o.modifiers.new("smooth", "SMOOTH")
    sm.iterations, sm.factor = smooth, 0.6
    return o


def moved(build, matrix):
    """Run build() and transform everything it created."""
    before = set(bpy.context.scene.objects)
    build()
    bpy.context.view_layer.update()
    for o in set(bpy.context.scene.objects) - before:
        o.data.transform(matrix)


def ring_path(center, rx, ry, n=64, a0=0.0, a1=2 * math.pi):
    c = Vector(center)
    return [c + Vector((rx * math.sin(a0 + (a1 - a0) * i / n), -ry * math.cos(a0 + (a1 - a0) * i / n), 0))
            for i in range(n)]


def leaf_mat():
    return s.painted("leaf", [(0.3, "#1c5220"), (0.5, "#3f8c32"), (0.7, "#86c850")], scale=3, rough=0.45)


def leaf(base, direction, size, mat, width=0.36, lift=-0.08):
    b, d = Vector(base), Vector(direction).normalized()
    side = d.cross(Vector((0, -1, 0))).normalized()

    def surf(u, v):
        w = math.sin(math.pi * u ** 0.75) * size * width
        return b + d * (u * size) + side * ((v - 0.5) * 2 * w) + Vector((0, lift * (1 - abs(v - 0.5) * 2), 0))

    s.solidify(s.grid(16, 8, surf, mat), 0.04)
    s.tube([surf(i / 10, 0.5) + Vector((0, -0.03, 0)) for i in range(10)], 0.022, mat, seg=6)


# ---------------------------------------------------------------- consumables

def moon_salve():
    """Squat midnight-blue jar of glowing violet cream, silver lid tipped open, crescent emblem."""
    glaze = s.painted("glaze", [(0.3, "#141436"), (0.5, "#2a2a6e"), (0.7, "#4a4aa8")], scale=1.6, rough=0.18,
                      coat=0.8, edge=0.8, edge_col="#b0b8ff", bump=0.08)
    silver = s.painted("silver", [(0.3, "#737a94"), (0.5, "#b4bcd6"), (0.7, "#e8ecfb")], scale=2, rough=0.26,
                       metal=0.95, edge=0.8, edge_col="#ffffff", bump=0.08)
    cream = s.painted("cream", [(0.3, "#8a5ce0"), (0.5, "#b794ff"), (0.7, "#e6d6ff")], scale=2.2, rough=0.3,
                      emission=0.75, edge=0.0, bump=0.3, bump_scale=6, ao=0.35, coat=0.4)
    s.lathe([(0, -1.2), (1.05, -1.2), (1.4, -0.95), (1.55, -0.35), (1.45, 0.25), (1.12, 0.55), (1.02, 0.68),
             (0.9, 0.68), (0.9, 0.4), (0, 0.4)], 56, glaze)
    for r, z, t in ((1.1, 0.68, 0.13), (1.18, -1.1, 0.12), (1.52, 0.02, 0.06)):
        s.tube(ring_path((0, 0, z), r, r, 80), t, silver, closed=True)

    def swirl(p, a):
        k = max(0.0, p.z - 0.6)
        return Vector((p.x, p.y, p.z + 0.09 * math.sin(2 * a + math.hypot(p.x, p.y) * 7) * min(1.0, k * 3)))

    s.lathe([(0.96, 0.6), (0.82, 0.88), (0.55, 1.04), (0.3, 1.12), (0.16, 1.32), (0, 1.45)], 48, cream, warp=swirl)

    # crescent emblem on the belly
    def moon(u, v):
        a = math.radians(55 + 250 * u)
        outer = Vector((0.52 * math.cos(a), 0, 0.52 * math.sin(a)))
        t = 2 * u - 1
        inner = outer * (1 - 0.55 * (1 - t * t)) + Vector((0.0, 0, 0))
        p = outer.lerp(inner, v)
        x, z = p.x + 0.08, p.z - 0.32
        r = _interp([(-0.95, 1.4), (-0.35, 1.55), (0.25, 1.45)], z)
        return Vector((x, -math.sqrt(max(0.1, r * r - x * x)) - 0.08, z))

    s.solidify(s.grid(40, 6, moon, silver), 0.09)

    def lid():
        s.lathe([(0, -0.16), (1.12, -0.16), (1.2, -0.05), (1.14, 0.1), (0.7, 0.3), (0, 0.36)], 48, glaze)
        s.tube(ring_path((0, 0, -0.04), 1.2, 1.2, 80), 0.11, silver, closed=True)
        s.ellipsoid((0, 0, 0.45), (0.24, 0.24, 0.2), silver)

    moved(lid, Matrix.Translation((1.28, 0.75, 1.05)) @ Matrix.Rotation(math.radians(58), 4, "Y")
          @ Matrix.Scale(0.95, 4))
    for x, z, r in ((-1.25, 1.45, 0.17), (-0.6, 1.95, 0.11), (-1.6, 0.75, 0.09)):
        pts = []
        for i in range(8):
            a = math.pi * i / 4
            k = r * (1.6 if i % 2 == 0 else 0.45)
            pts.append((x + k * math.cos(a), z + k * math.sin(a)))
        s.prism(pts, 0.08, s.flat("spark", "#d8c8ff", emission=1.6), y=-0.2, bev=0.02)


def water_flask():
    """Round leather canteen with stitched seam, brass neck, cork, carry strap and a blue drop."""
    hide = s.leather("hide", "#4a250e", "#8c4f22", "#bd7a3a")
    dark = s.leather("dark", "#22110a", "#462612", "#6c4022", scale=3)
    thread = s.flat("thread", "#ecd49a", rough=0.7)
    brass = s.brass()
    cork = s.painted("cork", [(0.3, "#8a6236"), (0.5, "#bd9058"), (0.7, "#dcb880")], scale=6, rough=0.8, bump=0.8)
    blue = s.painted("water", [(0.3, "#0e58b8"), (0.5, "#2a93e8"), (0.7, "#8ad4ff")], scale=1.5, rough=0.08,
                     coat=1.0, emission=0.35, edge=0.8, edge_col="#e8faff", bump=0.0)

    def body(u, v):
        th = 2 * math.pi * u
        ph = -math.pi / 2 + math.pi * v
        r = math.cos(ph) ** 0.55
        y = math.sin(ph)
        return Vector((1.45 * r * math.sin(th), 0.62 * math.copysign(abs(y) ** 0.9, y), 1.45 * r * math.cos(th)))

    s.grid(72, 36, body, hide, closed_u=True)

    def circle(r, y, n=96):
        return [(r * math.sin(2 * math.pi * i / n), y, r * math.cos(2 * math.pi * i / n)) for i in range(n)]

    s.tube(circle(1.47, 0), 0.14, dark, closed=True, normal=lambda p: (0, 1, 0))
    s.stitches(circle(1.28, -0.5) + circle(1.28, -0.5)[:1], thread, spacing=0.22, length=0.12, radius=0.028)
    s.tube(circle(0.95, -0.55), 0.07, dark, closed=True, normal=lambda p: (0, 1, 0))

    def drop(u, v):
        t = math.pi * v  # 0 = tip
        a = 2 * math.pi * u
        r = 0.5 * math.sin(t) * math.sin(t / 2) ** 0.9
        return Vector((r * math.cos(a) * 1.15, -0.64 + r * math.sin(a) * 0.55, 0.62 * math.cos(t) - 0.04))

    s.grid(40, 30, drop, blue, closed_u=True)
    s.lathe([(0, 1.3), (0.52, 1.34), (0.4, 1.55), (0.34, 1.85), (0.44, 1.93), (0.44, 2.04), (0, 2.04)], 32, brass)
    s.lathe([(0, 2.0), (0.28, 2.02), (0.34, 2.42), (0.28, 2.48), (0, 2.48)], 24, cork)
    for sgn in (-1, 1):
        s.tube(ring_path((0, 0, 0), 0.1, 0.1), 0.01, dark, closed=True)
        lug = [(sgn * 1.02 + 0.2 * math.cos(a), -0.05, 1.08 + 0.2 * math.sin(a))
               for a in (2 * math.pi * i / 32 for i in range(32))]
        s.tube(lug, 0.075, brass, closed=True, normal=lambda p: (0, 1, 0))
    strap = s.catmull([(-1.08, -0.05, 1.15), (-1.72, 0, 1.9), (-1.0, 0.1, 2.65), (0.15, 0.55, 2.8),
                       (1.25, 0.2, 2.3), (1.55, 0, 1.55), (1.08, -0.05, 1.12)], 16)
    s.tube(strap, 0.17, dark, flat_z=0.38, normal=lambda p: (0, 1, 0))


def wildberries():
    """A heap of glossy berries with leaves and a stem."""
    def skin(name, a, b, c):
        return s.painted(name, [(0.3, a), (0.5, b), (0.7, c)], scale=1.4, rough=0.16, coat=0.9, edge=0.5,
                         edge_col="#ffc8e8", bump=0.05, ao=0.8)

    skins = [skin("plum", "#3a0830", "#80165c", "#b83484"), skin("red", "#5a0414", "#b01030", "#e83c50"),
             skin("blue", "#10163c", "#27387c", "#4c68b8")]
    calyx = s.flat("calyx", "#22120c", rough=0.8)
    stem = s.painted("stem", [(0.3, "#3a2a0c"), (0.5, "#6a5218"), (0.7, "#96802c")], scale=4, rough=0.6)
    green = leaf_mat()
    berries = [  # x, y, z, radius, skin
        (-0.95, -0.1, -0.35, 0.6, 0), (0.12, -0.45, -0.6, 0.66, 1), (1.1, -0.05, -0.32, 0.57, 2),
        (-0.42, -0.25, 0.42, 0.6, 2), (0.66, -0.3, 0.34, 0.62, 0), (0.1, 0.15, 1.0, 0.55, 1),
        (-0.25, 0.5, -0.2, 0.62, 1), (0.6, 0.55, -0.1, 0.55, 0)]
    for x, y, z, r, k in berries:
        c = Vector((x, y, z))
        s.ellipsoid(c, (r, r, r * 0.96), skins[k], 40, 22)
        face = Vector((x * 0.3, -1, -0.15 + z * 0.3)).normalized()
        u = face.orthogonal().normalized()
        v = face.cross(u)
        for i in range(5):
            a = 2 * math.pi * i / 5 + x
            d = u * math.cos(a) + v * math.sin(a)
            s.tube([c + face * r * 0.98, c + (face * 0.97 + d * 0.2).normalized() * r * 1.02], 0.045, calyx, seg=6,
                   taper=lambda t: 1.0 - 0.8 * t)
    s.tube(s.catmull([(0.05, 0.3, 0.9), (0.0, 0.25, 1.6), (0.3, 0.2, 2.0)], 10), 0.11, stem)
    leaf((0.05, 0.3, 1.45), (-1, 0, 0.3), 1.75, green)
    leaf((0.1, 0.3, 1.5), (1, 0, 0.12), 1.5, green)
    leaf((-0.6, 0.55, -0.3), (-1, 0, -0.45), 1.35, green)


# ---------------------------------------------------------------- clothing

def leather_cap():
    """Stitched leather cap with panel seams, rolled band and ear flaps."""
    hide = s.leather("hide", "#55280f", "#9a5526", "#cb8440")
    dark = s.leather("dark", "#27140a", "#4e2b15", "#784826", scale=3)
    thread = s.flat("thread", "#f0d8a0", rough=0.7)
    inside = s.flat("inside", "#1a100a", rough=0.9)
    brass = s.brass()

    def point(a, t, off=0.0):
        """a: 0 = front; t: 0 = brim, 1 = crown."""
        ph = t * math.pi / 2
        r = 1.45 * math.cos(ph) ** 0.75 + off
        z = 1.3 * math.sin(ph) ** 0.95 + off * math.sin(ph)
        return Vector((r * math.sin(a), -r * math.cos(a), z))

    s.solidify(s.grid(72, 24, lambda u, v: point(2 * math.pi * u, v), hide, closed_u=True), 0.08)
    s.ellipsoid((0, 0, 0.02), (1.34, 1.34, 0.12), inside)
    for i in range(6):
        a = 2 * math.pi * i / 6 + 0.12
        s.tube([point(a, k / 24, 0.03) for k in range(24)], 0.055, dark)
        for d in (-0.11, 0.11):
            s.stitches([point(a + d / max(0.35, math.cos(k / 24 * 1.45)), k / 24, 0.035) for k in range(2, 19)],
                       thread, spacing=0.17, length=0.09, radius=0.022)
    s.ellipsoid(point(0, 1, 0.03), (0.22, 0.22, 0.15), dark)
    s.tube([point(2 * math.pi * i / 96, 0.04, 0.06) for i in range(96)], 0.17, dark, closed=True)
    s.stitches([point(2 * math.pi * i / 96, 0.04, 0.23) for i in range(97)], thread, spacing=0.2, radius=0.024)

    def brim(u, v):
        a = (u * 2 - 1) * 0.95
        ext = v * 0.62 * math.cos(a * 1.5) ** 0.6 if abs(a * 1.5) < math.pi / 2 else 0.0
        r = 1.48 + ext
        return Vector((r * math.sin(a), -r * math.cos(a), 0.02 - 0.22 * v * math.cos(a)))

    s.solidify(s.grid(36, 8, brim, hide), 0.1)
    s.tube([brim(i / 48, 1.0) for i in range(49)], 0.075, dark)

    for sgn in (-1, 1):
        def flap(u, v, sgn=sgn):
            half = 0.52 * (1 - v ** 2.4 * 0.75)
            a = sgn * (math.pi / 2 + 0.15) + (u * 2 - 1) * half
            r = 1.5 - 0.12 * v * v
            return Vector((r * math.sin(a), -r * math.cos(a), -v * 1.0))

        s.solidify(s.grid(20, 14, flap, hide), 0.11)
        edge = [flap(0, i / 16) for i in range(17)] + [flap(i / 16, 1) for i in range(1, 17)] \
            + [flap(1, 1 - i / 16) for i in range(1, 17)]
        s.tube(edge, 0.075, dark)
        p = flap(0.5, 0.55)
        s.ellipsoid(p * 1.06, (0.14, 0.14, 0.14), brass, 20, 10)
        s.tube(s.catmull([flap(0.5, 1), flap(0.5, 1) + Vector((sgn * 0.1, -0.15, -0.4)),
                          flap(0.5, 1) + Vector((-sgn * 0.08, -0.25, -0.72))], 10), 0.065, dark)


def padded_trousers():
    """Quilted trousers: diamond padding, leather belt with buckle, knee patches, ankle cuffs."""
    quilt = s.cloth("quilt", "#4b4232", "#837457", "#b8a882", scale=1.4)
    dark = s.leather("dark", "#27170c", "#503218", "#7a5230", scale=3)
    thread = s.flat("thread", "#e6d6ac", rough=0.7)
    brass = s.brass()

    def puff(a, z):
        d1 = math.sin((a * 4 + z * 4.6))
        d2 = math.sin((a * 4 - z * 4.6))
        return 0.085 * (min(abs(d1), abs(d2)) ** 0.45 - 0.6)

    def waist(u, v):
        a = 2 * math.pi * u - math.pi
        z = 0.35 + 1.25 * v
        rx = _interp([(0.35, 1.22), (0.85, 1.28), (1.6, 1.06)], z) + puff(a, z)
        return Vector((rx * math.sin(a), -(rx * 0.56) * math.cos(a), z))

    s.grid(128, 24, waist, quilt, closed_u=True)

    def leg_axis(sgn, z):
        x = sgn * _interp([(-2.0, 1.0), (-0.6, 0.8), (0.75, 0.6)], z)
        r = _interp([(-2.0, 0.38), (-1.2, 0.5), (-0.6, 0.47), (0.1, 0.64), (0.75, 0.66)], z)
        return x, r

    for sgn in (-1, 1):
        def leg(u, v, sgn=sgn):
            a = 2 * math.pi * u - math.pi
            z = -2.0 + 2.75 * v
            x, r = leg_axis(sgn, z)
            r += puff(a, z) + 0.025 * math.sin(z * 9 + a) * math.exp(-((z + 0.7) / 0.3) ** 2)
            return Vector((x + r * math.sin(a), -r * 0.92 * math.cos(a), z))

        s.grid(96, 72, leg, quilt, closed_u=True)

        def band(z, grow, t, mat, sgn=sgn):
            x, r = leg_axis(sgn, z)
            s.tube(ring_path((x, 0, z), r + grow, (r + grow) * 0.92), t, mat, closed=True)

        band(-1.95, 0.03, 0.14, dark)
        band(-1.7, 0.02, 0.06, dark)

        def knee(u, v, sgn=sgn):
            a = (u * 2 - 1) * 0.85 * (1 - 0.3 * (2 * v - 1) ** 2)
            z = -1.05 + 0.8 * v
            x, r = leg_axis(sgn, z)
            r += 0.08
            return Vector((x + r * math.sin(a), -r * 0.95 * math.cos(a), z))

        s.solidify(s.grid(24, 14, knee, dark), 0.07)
        edge = [knee(0, i / 12) for i in range(13)] + [knee(i / 12, 1) for i in range(1, 13)] \
            + [knee(1, 1 - i / 12) for i in range(1, 13)] + [knee(1 - i / 12, 0) for i in range(1, 13)]
        s.stitches([p + Vector((0, -0.07, 0)) for p in edge], thread, spacing=0.17, radius=0.024)

    s.tube([(0, -0.74, z) for z in (1.4, 1.0, 0.6, 0.3)], 0.04, dark)
    s.tube(ring_path((0, 0, 1.55), 1.13, 0.67, 96), 0.24, dark, closed=True, flat_z=0.45,
           normal=lambda p: (p.x, p.y * 3, 0))
    frame = []
    for i in range(48):
        t = 2 * math.pi * i / 48
        c, sn = math.cos(t), math.sin(t)
        frame.append((math.copysign(abs(c) ** 0.45, c) * 0.32, -0.83, 1.55 + math.copysign(abs(sn) ** 0.45, sn) * 0.27))
    s.tube(frame, 0.09, brass, closed=True)
    s.tube([(-0.28, -0.86, 1.55), (0.3, -0.9, 1.55)], 0.055, brass)


def travel_boots():
    """A pair of sturdy laced-strap travel boots with turned-down cuffs."""
    hide = s.leather("hide", "#45200c", "#83461c", "#b56e30")
    cuff = s.leather("cuff", "#70461e", "#b27c3c", "#dcaa64", scale=3)
    sole = s.leather("sole", "#140b06", "#2e1a0e", "#4c2e1a", scale=4)
    dark = s.leather("dark", "#22120a", "#452411", "#6a3c1e", scale=3)
    thread = s.flat("thread", "#eed49c", rough=0.7)
    inside = s.flat("inside", "#140d08", rough=0.9)
    brass = s.brass()

    def boot():
        """Toe points to -Y; ankle at x=0."""
        def upper():
            s.lathe([(0, -1.15), (0.58, -1.15), (0.6, -0.5), (0.57, 0.0), (0.66, 0.6), (0.72, 1.15), (0, 1.15)],
                    40, hide)
            s.ellipsoid((0, -0.55, -0.98), (0.66, 1.08, 0.52), hide)
            s.ellipsoid((0, -1.15, -1.05), (0.62, 0.62, 0.46), hide)
            s.ellipsoid((0, 0.12, -0.98), (0.64, 0.66, 0.5), hide)

        fuse(upper, hide, voxel=0.04)
        outline = []
        for i in range(64):
            a = 2 * math.pi * i / 64
            y = -0.55 - 1.34 * math.cos(a)
            x = 0.73 * math.sin(a) * (1 - 0.1 * math.exp(-((y + 0.3) / 0.35) ** 2))
            outline.append((x, y))
        n = len(outline)
        verts = [(x, y, z) for z in (-1.6, -1.27) for x, y in outline]
        faces = [tuple(range(n))[::-1], tuple(range(n, 2 * n))]
        faces += [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
        s.bevel(s.obj("sole", verts, faces, sole), 0.08, 3)
        s.tube([(x * 1.0, y, -1.25) for x, y in outline], 0.065, dark, closed=True)
        s.stitches([(x * 1.03, y * 1.0 - 0.01, -1.14) for x, y in outline + outline[:1]], thread, spacing=0.19,
                   radius=0.024)
        s.lathe([(0.7, 0.7), (0.85, 0.68), (0.9, 0.95), (0.86, 1.32), (0.76, 1.36), (0.66, 1.28)], 48, cuff)
        s.ellipsoid((0, 0, 1.24), (0.68, 0.68, 0.07), inside)
        s.stitches(ring_path((0, 0, 0.82), 0.9, 0.9, 80), thread, spacing=0.2, radius=0.025)
        for z, r in ((0.25, 0.66), (-0.38, 0.63)):
            s.tube(ring_path((0, 0, z), r, r), 0.15, dark, closed=True, flat_z=0.4, normal=lambda p: (p.x, p.y, 0))
            a = 0.45
            c = Vector((r * math.sin(a), -r * math.cos(a) - 0.06, z))
            side = Vector((math.cos(a), math.sin(a), 0))
            frame = [c + side * (0.17 * math.cos(t)) + Vector((0, 0, 0.19 * math.sin(t)))
                     for t in (2 * math.pi * i / 24 for i in range(24))]
            s.tube(frame, 0.05, brass, closed=True)

    turn = Matrix.Rotation(math.radians(-52), 4, "Z")
    moved(boot, Matrix.Translation((0.72, 0.75, 0.28)) @ Matrix.Rotation(math.radians(-44), 4, "Z"))
    moved(boot, Matrix.Translation((-0.62, -0.45, -0.1)) @ turn)


def leather_gloves():
    """A pair of leather work gloves with flared, stitched cuffs."""
    hide = s.leather("hide", "#59300f", "#a0652a", "#d09a50")
    hide2 = s.leather("hide2", "#43200b", "#7d451c", "#a96a30")
    dark = s.leather("dark", "#24130a", "#492813", "#704322", scale=3)
    thread = s.flat("thread", "#f4dca4", rough=0.7)
    brass = s.brass()

    def glove(mat):
        """Back of the hand faces -Y, fingers up, thumb to -X."""
        fingers = [(-0.51, 1.55, -0.1), (-0.17, 1.82, -0.03), (0.18, 1.72, 0.04), (0.51, 1.36, 0.11)]

        def hand():
            s.ellipsoid((0, 0, 0.0), (0.78, 0.4, 0.85), mat)
            s.lathe([(0, -0.95), (0.6, -0.95), (0.68, -0.3), (0, -0.2)], 32, mat,
                    warp=lambda p, a: Vector((p.x, p.y * 0.55, p.z)))
            for x, top, lean in fingers:
                pts = [(x, 0, 0.3), (x + lean * 0.5, -0.03, (top + 0.3) / 2), (x + lean, -0.02, top)]
                s.tube(s.catmull(pts, 8), 0.19, mat, seg=16)
                s.ellipsoid(pts[-1], (0.19, 0.19, 0.19), mat, 20, 10)
            thumb = [(-0.3, 0, -0.45), (-0.88, -0.08, -0.02), (-1.08, -0.1, 0.62)]
            s.tube(s.catmull(thumb, 8), 0.235, mat, seg=16)
            s.ellipsoid(thumb[-1], (0.235, 0.235, 0.235), mat, 20, 10)

        fuse(hand, mat, voxel=0.035, smooth=4)
        s.lathe([(0.56, -1.0), (0.66, -1.05), (0.92, -2.0), (0.84, -2.04), (0.62, -1.6)], 48, dark,
                warp=lambda p, a: Vector((p.x, p.y * 0.55, p.z)))
        for z, r in ((-1.0, 0.68), (-2.0, 0.92)):
            s.tube(ring_path((0, 0, z), r, r * 0.56), 0.085, mat, closed=True)
        s.stitches(ring_path((0, 0, -1.78), 0.9, 0.53, 80), thread, spacing=0.18, radius=0.025)
        for x in (-0.3, 0.02, 0.34):
            s.stitches([(x * (1 + 0.1 * t), -0.43 + 0.06 * t * t, -0.45 + t * 0.95) for t in
                        (i / 8 for i in range(9))], thread, spacing=0.17, radius=0.025)
        s.tube(ring_path((0, 0, -0.78), 0.66, 0.4), 0.13, dark, closed=True, flat_z=0.45,
               normal=lambda p: (p.x, p.y * 2, 0))
        s.ellipsoid((0.2, -0.45, -0.78), (0.15, 0.08, 0.15), brass, 20, 10)

    mirror = Matrix.Scale(-1, 4, (1, 0, 0))

    def right():
        moved(lambda: glove(hide2), mirror)
        for o in bpy.context.scene.objects:
            if o.type == "MESH":
                o.data.flip_normals()

    moved(right, Matrix.Translation((0.72, 0.7, 0.3)) @ Matrix.Rotation(math.radians(24), 4, "Y"))
    moved(lambda: glove(hide), Matrix.Translation((-0.45, -0.35, -0.15)) @ Matrix.Rotation(math.radians(-16), 4, "Y"))


# ---------------------------------------------------------------- jewellery

def copper_ring():
    """Chunky hammered copper ring with engraved edges and a small green stone."""
    copper = s.painted("copper", [(0.3, "#7a2e12"), (0.5, "#c4622e"), (0.72, "#f0a468")], scale=2.4, rough=0.27,
                       metal=0.95, edge=0.9, edge_col="#ffe0c0", bump=0.45, bump_scale=5, ao=0.75)
    patina = s.painted("patina", [(0.3, "#4a1e0e"), (0.5, "#763418"), (0.7, "#9a4c24")], scale=4, rough=0.4,
                       metal=0.8)
    stone = s.painted("stone", [(0.3, "#0a5a48"), (0.5, "#17a07c"), (0.7, "#80ecc8")], scale=2, rough=0.06,
                      coat=1.0, emission=0.25, edge=1.0, edge_col="#e8fff6", bump=0.0)

    def circle(r, y, n=96):
        return [(r * math.sin(2 * math.pi * i / n), y, r * math.cos(2 * math.pi * i / n)) for i in range(n)]

    s.tube(circle(1.5, 0), 0.38, copper, seg=24, closed=True, flat_z=1.15, normal=lambda p: (0, 1, 0))
    for y in (-0.36, 0.36):
        s.tube(circle(1.76, y), 0.09, copper, closed=True)
        s.tube(circle(1.26, y), 0.08, copper, closed=True)
    for y in (-0.43, 0.43):
        for i in range(22):
            a = 2 * math.pi * (i + 0.5) / 22
            s.ellipsoid((1.5 * math.sin(a), y, 1.5 * math.cos(a)), (0.085, 0.05, 0.085), patina, 12, 6)
    s.lathe([(0, 1.6), (0.55, 1.66), (0.78, 2.0), (0.7, 2.14), (0.52, 2.1), (0, 2.1)], 8, copper)
    s.ellipsoid((0, 0, 2.12), (0.52, 0.52, 0.42), stone, 10, 6)
    for o in bpy.context.scene.objects:
        if o.name.startswith("ell") and o.data.materials[0] == stone:
            for p in o.data.polygons:
                p.use_smooth = False
    for i in range(4):
        a = 2 * math.pi * i / 4 + math.pi / 4
        s.ellipsoid((0.58 * math.cos(a), 0.58 * math.sin(a), 2.2), (0.13, 0.13, 0.17), copper, 14, 8)


def ward_amulet():
    """Silver warding medallion with a glowing cyan stone and rune studs on a leather cord."""
    silver = s.painted("silver", [(0.3, "#5c6682"), (0.5, "#9aa6c0"), (0.72, "#dce4f4")], scale=2.2, rough=0.3,
                       metal=0.95, edge=0.9, edge_col="#ffffff", bump=0.2, ao=0.8)
    face = s.painted("face", [(0.3, "#141c34"), (0.5, "#243258"), (0.7, "#3a4c7c")], scale=2, rough=0.35,
                     metal=0.7, bump=0.2)
    brass = s.brass()
    cord = s.leather("cord", "#3a1c0c", "#71401c", "#a46a32", scale=6)
    gem = s.painted("gem", [(0.3, "#0670a0"), (0.5, "#24c4e8"), (0.7, "#c4fbff")], scale=1.5, rough=0.05,
                    coat=1.0, emission=0.8, edge=1.0, edge_col="#ffffff", bump=0.0, ao=0.2)

    def disc(r, n, rot=0.0):
        return [(r * math.cos(2 * math.pi * i / n + rot), r * math.sin(2 * math.pi * i / n + rot)) for i in range(n)]

    def circle(r, y, n=96):
        return [(r * math.cos(2 * math.pi * i / n), y, r * math.sin(2 * math.pi * i / n)) for i in range(n)]

    star = []
    for i in range(16):
        k = 1.62 if i % 4 == 0 else (1.38 if i % 2 == 0 else 1.12)
        star.append((k * math.cos(math.pi * i / 8 + math.pi / 2), k * math.sin(math.pi * i / 8 + math.pi / 2)))
    s.prism(star, 0.22, silver, y=0.0, bev=0.07)
    s.prism(disc(1.18, 48), 0.2, face, y=-0.14, bev=0.05)
    s.tube(circle(1.18, -0.14), 0.16, silver, closed=True, normal=lambda p: (0, 1, 0))
    s.tube(circle(0.64, -0.18), 0.12, brass, closed=True, normal=lambda p: (0, 1, 0))
    verts = []
    for r, y, rot in ((0.56, -0.18, 0), (0.34, -0.55, math.pi / 8)):
        verts += [(r * math.cos(math.pi * i / 4 + rot), y, r * math.sin(math.pi * i / 4 + rot)) for i in range(8)]
    faces = [tuple(range(8, 16))]
    for i in range(8):
        j = (i + 1) % 8
        faces += [(i, j, 8 + i), (j, 8 + j, 8 + i)]
    s.obj("gem", verts, faces, gem, smooth=False)
    rng = random.Random(4)
    glow = s.flat("rune", "#8ae8ff", emission=1.2)
    for i in range(8):
        a = math.pi * i / 4 + math.pi / 8
        c = Vector((0.9 * math.cos(a), -0.17, 0.9 * math.sin(a)))
        for _ in range(3):
            p = c + Vector((rng.uniform(-0.1, 0.1), 0, rng.uniform(-0.1, 0.1)))
            q = c + Vector((rng.uniform(-0.1, 0.1), 0, rng.uniform(-0.1, 0.1)))
            s.tube([p, q], 0.028, glow, seg=6)

    def loop(center, r, t, mat):
        s.tube([(r * math.cos(2 * math.pi * i / 40), center[1], center[2] + r * math.sin(2 * math.pi * i / 40))
                for i in range(40)], t, mat, closed=True, normal=lambda p: (0, 1, 0))

    loop((0, 0.05, 1.82), 0.27, 0.1, brass)
    for sgn in (-1, 1):
        path = s.catmull([(0, 0.05, 2.05), (sgn * 0.5, 0.05, 2.25), (sgn * 1.12, 0.1, 2.6),
                          (sgn * 0.9, 0.2, 2.95), (0, 0.25, 3.08)], 16)
        s.tube(path, 0.13, cord)
        s.lathe([(0, -0.14), (0.17, -0.12), (0.17, 0.12), (0, 0.14)], 16, brass).location = path[20]


ICONS = {
    "moon-salve": (moon_salve, {"yaw": 8, "elevation": 22}),
    "water-flask": (water_flask, {"yaw": 22, "elevation": 12, "roll": -10}),
    "wildberries": (wildberries, {"yaw": 8, "elevation": 14}),
    "leather-cap": (leather_cap, {"yaw": 30, "elevation": 17, "roll": -6}),
    "padded-trousers": (padded_trousers, {"yaw": 18, "elevation": 12, "roll": -5}),
    "travel-boots": (travel_boots, {"yaw": 0, "elevation": 20}),
    "leather-gloves": (leather_gloves, {"yaw": 14, "elevation": 10}),
    "copper-ring": (copper_ring, {"yaw": 36, "elevation": 22, "roll": 14}),
    "ward-amulet": (ward_amulet, {"yaw": 18, "elevation": 10, "roll": -5}),
}
