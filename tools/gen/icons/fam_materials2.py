"""Mineral and loot materials: stones, ore, bone, scales, coins, goblin charm, imp ash."""
import math
import random

from mathutils import Matrix, Vector

import icon_studio as s
from fam_gear import rock, stone_mat


def _gem(name, deep, bright, glow=0.25):
    return s.painted(name, [(0.35, deep), (0.65, bright)], scale=2.0, rough=0.08, coat=1.0, edge=0.9,
                     emission=glow, bump=0.0, ao=0.4)


def boulder(center, radii, mat, seed, cuts=11, bev=0.07, name="boulder"):
    """Chunky hewn stone: a sphere sliced by random planes, with soft bevelled facet edges."""
    rng = random.Random(seed)
    planes = []
    while len(planes) < cuts:
        n = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)))
        if 0.2 < n.length <= 1:
            planes.append((n.normalized(), rng.uniform(0.7, 0.86)))
    seg, rings = 64, 40
    c = Vector(center)
    verts, faces = [], []
    for j in range(rings + 1):
        ph = -math.pi / 2 + math.pi * j / rings
        for i in range(seg):
            th = 2 * math.pi * i / seg
            v = Vector((math.cos(ph) * math.cos(th), math.cos(ph) * math.sin(th), math.sin(ph)))
            for n, d in planes:
                over = v.dot(n) - d
                if over > 0:
                    v -= n * over
            v *= 1 + 0.025 * s.fbm(v * 2.5 + Vector((seed, 0, 0)), 1.0)
            verts.append(c + Vector((v.x * radii[0], v.y * radii[1], v.z * radii[2])) * 1.15)
    for j in range(rings):
        for i in range(seg):
            a, b = j * seg + i, j * seg + (i + 1) % seg
            faces.append((a, b, b + seg, a + seg))
    o = s.obj(name, verts, faces, mat, smooth=False)
    s.bevel(o, bev, 2, 14)
    return o


def stone():
    """Rounded grey river boulders in a low pile, a little moss."""
    mat = s.painted("greystone", [(0.34, "#4c4e50"), (0.5, "#74767a"), (0.68, "#a2a29c")], scale=2.0, rough=0.78,
                    edge=1.0, edge_col="#e8e4d6", bump=0.8, bump_scale=9, spec=0.3, ao=0.8)
    warm = s.painted("warmstone", [(0.34, "#5c5448"), (0.5, "#857a68"), (0.68, "#b4a890")], scale=2.2, rough=0.78,
                     edge=1.0, edge_col="#f0e6cc", bump=0.8, bump_scale=9, spec=0.3, ao=0.8)
    moss = s.painted("moss", [(0.35, "#2c4a12"), (0.5, "#5a8422"), (0.68, "#98bc3c")], scale=8, rough=0.9, bump=1.0,
                     bump_scale=20, edge=0.2)
    boulder((-0.55, 0.2, 0.15), (1.35, 1.1, 1.15), mat, 3)
    boulder((1.15, -0.15, -0.3), (0.95, 0.9, 0.78), warm, 8)
    boulder((0.1, -1.05, -0.55), (0.68, 0.55, 0.5), mat, 14)
    rng = random.Random(4)
    for _ in range(70):
        a, b = rng.uniform(-0.8, 0.8), rng.uniform(-0.55, 0.55)
        p = (-0.7 + a * 0.6, 0.0 + b * 0.5, 1.15 - 0.3 * a * a - 0.3 * b * b)
        r = rng.uniform(0.08, 0.17)
        s.ellipsoid(p, (r, r, r * 0.6), moss, 10, 6)


def stone_shard():
    """Two long knapped flint blades with sharp points, dark slate blue."""
    mat = s.painted("flint", [(0.34, "#1f2633"), (0.5, "#3e4a5e"), (0.68, "#6d7c94")], scale=1.6, rough=0.3,
                    edge=1.0, edge_col="#dfeaff", bump=0.25, bump_scale=6, spec=0.6)

    def shard(base, tip, width, thick, seed, mat=mat):
        rng = random.Random(seed)
        base, tip = Vector(base), Vector(tip)
        d = tip - base
        side = d.cross(Vector((0, -1, 0))).normalized()
        front = Vector((0, -1, 0))
        prof = [(0.0, 0.45), (0.12, 0.85), (0.3, 1.0), (0.48, 0.82), (0.66, 0.66), (0.82, 0.42), (1.0, 0.0)]
        verts, faces = [], []
        for t, w in prof:
            p = base + d * t
            wl = w * width * rng.uniform(0.78, 1.2)
            wr = w * width * rng.uniform(0.62, 1.05)
            th = thick * (0.3 + 0.7 * w) if w else 0.0
            verts += [p - side * wl, p + front * th + side * rng.uniform(-.1, .1) * w, p + side * wr, p - front * th]
        for j in range(len(prof) - 1):
            for i in range(4):
                a, b = j * 4 + i, j * 4 + (i + 1) % 4
                faces.append((a, b, b + 4, a + 4))
        faces.append((3, 2, 1, 0))
        o = s.obj("shard", verts, faces, mat, smooth=False)
        s.bevel(o, 0.025, 2, 20)

    shard((-0.9, 0, -1.6), (1.35, 0, 1.9), 0.68, 0.3, 2)
    shard((0.1, -0.35, -1.65), (1.85, -0.35, 0.15), 0.42, 0.2, 7)
    boulder((-1.15, -0.3, -1.35), (0.38, 0.32, 0.3), mat, 5, cuts=14, bev=0.025)


def iron_ore():
    """Dark rusty rock studded with bright metallic ore nuggets and crystals."""
    host = s.painted("orehost", [(0.34, "#1e1512"), (0.5, "#3c2a22"), (0.68, "#6a4a38")], scale=2.6, rough=0.85,
                     edge=0.8, edge_col="#b08a70", bump=1.0, bump_scale=11, spec=0.25)
    ore = s.painted("ore", [(0.34, "#8a2c06"), (0.5, "#d86010"), (0.68, "#ffa030")], scale=1.5, rough=0.22,
                    metal=0.8, edge=1.0, edge_col="#fff0d0", bump=0.1, emission=0.06, ao=0.45)
    boulder((0, 0, 0), (1.65, 1.2, 1.3), host, 21, cuts=14)
    boulder((1.3, -0.4, -0.7), (0.65, 0.55, 0.5), host, 5)
    spots = [((-0.65, -1.15, 0.45), 0.55), ((0.55, -1.2, 0.0), 0.48), ((-0.35, -1.15, -0.6), 0.36),
             ((0.35, -0.8, 0.98), 0.44), ((1.4, -0.88, -0.6), 0.3), ((-1.4, -0.65, -0.15), 0.34)]
    for k, (p, r) in enumerate(spots):
        boulder(p, (r, r * 0.75, r * 0.9), ore, 40 + k, cuts=16, bev=0.03, name="nugget")


def bone_shard():
    """A broken long bone with a knobbed joint and a jagged splintered end, plus a splinter."""
    bone = s.painted("bone", [(0.32, "#a8916a"), (0.5, "#dccfae"), (0.7, "#f6eed6")], scale=1.8, rough=0.5,
                     edge=0.6, bump=0.35, bump_scale=14, ao=0.85)
    marrow = s.painted("marrow", [(0.35, "#3a1c10"), (0.65, "#7a4428")], scale=9, rough=0.8, bump=1.0, edge=0.3)

    def shaft(p0, p1, r0, r1, teeth, seed):
        p0, p1 = Vector(p0), Vector(p1)
        d = (p1 - p0).normalized()
        a = d.cross(Vector((0, 1, 0))).normalized()
        b = d.cross(a)
        ln = (p1 - p0).length
        rng = random.Random(seed)
        seg = 40
        jag = [rng.uniform(-0.15, 0.1) + (0.62 if i % 9 == 0 else 0.25 if i % 5 == 0 else 0) for i in range(seg)]

        def fn(u, v):
            i = int(round(u * seg)) % seg
            th = 2 * math.pi * u
            r = r0 + (r1 - r0) * v + 0.1 * (1 - v) ** 4 - 0.05 * math.sin(math.pi * v)
            z = v * ln + jag[i] * teeth * v ** 8
            return p0 + d * z + (a * math.cos(th) + b * math.sin(th)) * r

        o = s.grid(seg, 30, fn, bone, closed_u=True)
        s.solidify(o, 0.08, offset=0)
        s.ellipsoid(p0 + d * (ln - 0.22), (r1 * 0.82,) * 3, marrow, 20, 10)
        for sg in (-1, 1):  # flattened joint: two low condyles
            s.ellipsoid(p0 + a * (sg * 0.25) - d * 0.05, (0.36, 0.34, 0.36), bone)
        s.tube([p0 - d * 0.02, p0 + d * 0.55], 0.52, bone, seg=24, taper=lambda t: 1 - 0.38 * t)

    shaft((-1.35, -0.2, -1.3), (0.85, -0.2, 1.3), 0.3, 0.42, 1.2, 3)
    shaft((1.35, 0.35, -1.3), (-0.8, 0.35, 1.15), 0.28, 0.38, 1.2, 11)
    for a, b in (((-0.3, -0.5, -1.65), (0.45, -0.5, -1.25)), ((1.25, -0.3, 0.2), (1.75, -0.3, 0.85))):
        a, b = Vector(a), Vector(b)
        s.tube([a, a.lerp(b, 0.45), b], 0.19, bone, seg=4, taper=lambda t: max(0.04, 1 - abs(t - 0.45) * 1.9))


def wyvern_scale():
    """Three overlapping pointed wyvern scales with keel, growth ridges and gilded rims."""
    def mat(name, stops):
        return s.painted(name, stops, scale=1.4, rough=0.24, metal=0.55, edge=0.8, edge_col="#d8fff0", bump=0.3,
                         bump_scale=12, coat=0.6, ao=0.7)

    teal = mat("teal", [(0.34, "#0c3d38"), (0.5, "#1f8068"), (0.68, "#6fd0a0")])
    dark = mat("tealdark", [(0.34, "#08262e"), (0.5, "#14525a"), (0.68, "#3a94a0")])
    rim = s.painted("scalerim", [(0.35, "#5a6a28"), (0.65, "#cfd66a")], scale=3, rough=0.3, metal=0.7, edge=0.8)

    def scale(at, tilt, size, m, seed):
        rot = Matrix.Rotation(tilt, 3, "Y")
        c = Vector(at)

        def half(v):  # v: 0 point (bottom) .. 1 rounded top
            if v < 0.62:
                return 1.0 * math.sin(v / 0.62 * math.pi / 2) ** 0.9
            return math.sqrt(max(0.0, 1 - ((v - 0.62) / 0.385) ** 2 * 0.99))

        def point(x, v):
            w = half(v)
            z = -1.75 + 3.2 * v
            y = -0.42 * (1 - x * x) * math.sin(math.pi * min(1, v * 0.9 + 0.05))
            y -= 0.17 * max(0.0, 1 - abs(x) / 0.2) * math.sin(math.pi * v * 0.93)
            y -= 0.11 * ((v * 6.0 + x * x * 1.9) % 1.0) * min(1, (1 - abs(x)) * 4)
            return c + rot @ (Vector((x * w * 1.18, y, z)) * size)

        s.solidify(s.grid(48, 90, lambda u, v: point(u * 2 - 1, v), m), 0.12 * size, offset=0)
        edge = [point(-1, i / 40) for i in range(41)] + [point(1, 1 - i / 40) for i in range(1, 41)]
        s.tube(edge, 0.085 * size, rim, seg=10)

    scale((-0.95, 0.4, 0.35), math.radians(38), 0.78, dark, 1)
    scale((1.05, 0.25, 0.3), math.radians(-38), 0.78, dark, 2)
    scale((0, -0.25, -0.05), math.radians(4), 1.08, teal, 3)


def bandit_coin():
    """A stack of tarnished gold coins and one standing coin stamped with a skull."""
    gold = s.painted("coingold", [(0.3, "#7a5212"), (0.5, "#c8942c"), (0.72, "#f2cc60")], scale=2.6, rough=0.3,
                     metal=0.92, edge=1.0, edge_col="#fff2bc", bump=0.25, ao=0.75)
    face = s.painted("coinfield", [(0.3, "#5c3c0c"), (0.5, "#94691c"), (0.72, "#bc8e30")], scale=3, rough=0.42,
                     metal=0.9, edge=0.6, bump=0.3, ao=0.8)
    hole = s.flat("hole", "#2a1804", rough=0.6, metal=0.4)

    def coin(radius, thick):
        h = thick / 2
        return s.lathe([(0, -h * 0.6), (radius * 0.78, -h * 0.6), (radius * 0.82, -h), (radius * 0.97, -h),
                        (radius, -h * 0.7), (radius, h * 0.7), (radius * 0.97, h), (radius * 0.82, h),
                        (radius * 0.78, h * 0.6), (0, h * 0.6)], 48, gold)

    rng = random.Random(6)
    for k in range(5):
        o = coin(0.92, 0.28)
        o.location = (0.9 + rng.uniform(-0.12, 0.12), 0.2 + rng.uniform(-0.08, 0.08), -1.4 + k * 0.285)
    o = coin(0.7, 0.2)
    o.location = (0.45, -1.05, -1.4)

    o = coin(1.4, 0.3)
    o.rotation_euler = (math.radians(90), 0, 0)
    o.location = (-0.45, -0.3, -0.15)
    c = Vector((-0.45, -0.42, -0.15))
    s.ellipsoid(c, (1.06, 0.05, 1.06), face)
    for i in range(16):
        a = 2 * math.pi * i / 16
        s.ellipsoid(c + Vector((0.93 * math.cos(a), -0.06, 0.93 * math.sin(a))), (0.065,) * 3, gold, 10, 6)
    for sx in (-1, 1):
        s.tube([c + Vector((sx * -0.68, -0.1, -0.6)), c + Vector((sx * 0.68, -0.1, 0.45))], 0.1, gold)
        for p in ((sx * -0.68, -0.6), (sx * 0.68, 0.45)):
            s.ellipsoid(c + Vector((p[0], -0.1, p[1])), (0.15, 0.13, 0.15), gold, 12, 8)
    s.ellipsoid(c + Vector((0, -0.16, 0.17)), (0.52, 0.22, 0.47), gold)
    s.ellipsoid(c + Vector((0, -0.17, -0.3)), (0.31, 0.19, 0.24), gold)
    for sx in (-1, 1):
        s.ellipsoid(c + Vector((sx * 0.21, -0.37, 0.1)), (0.16, 0.08, 0.17), hole)
    s.ellipsoid(c + Vector((0, -0.38, -0.14)), (0.07, 0.05, 0.1), hole)
    for x in (-0.13, 0, 0.13):
        s.tube([c + Vector((x, -0.36, -0.3)), c + Vector((x, -0.34, -0.48))], 0.025, hole, seg=6)


def goblin_trinket():
    """Crude red stone bound in brass wire on a knotted cord, hung with fangs and feathers."""
    cord = s.leather("cord", "#2e1a0c", "#5e3a1e", "#946438", scale=6)
    brass = s.brass()
    gem = _gem("bloodstone", "#6e0a08", "#f04a30", 0.3)
    fang = s.painted("fang", [(0.32, "#b09a6c"), (0.5, "#e6d8b0"), (0.7, "#fbf2d8")], scale=2, rough=0.35, edge=0.5)
    pale = s.cloth("feather", "#8a7c60", "#cfc0a0", "#f2e8d0", scale=5)
    tip = s.cloth("feathertip", "#0e0c12", "#24202c", "#4a4458", scale=5)
    quill = s.flat("quill", "#d8c890")

    loop = s.catmull([(0, 0, 0.45), (-0.9, 0, 0.8), (-1.25, 0, 1.55), (-0.6, 0, 2.15), (0.6, 0, 2.15),
                      (1.25, 0, 1.55), (0.9, 0, 0.8)], 14, closed=True)
    s.tube(loop, 0.11, cord, closed=True)
    ring = [(0.3 * math.cos(a), 0, 0.3 + 0.3 * math.sin(a)) for a in [2 * math.pi * i / 24 for i in range(24)]]
    s.tube(ring, 0.09, brass, closed=True)
    for y, k, n in ((-0.02, 1.0, 6), (-0.3, 0.72, 6)):
        hexa = [(0.85 * k * math.sin(2 * math.pi * i / n), -0.75 + 0.95 * k * math.cos(2 * math.pi * i / n))
                for i in range(n)]
        s.prism(hexa, 0.3, gem, y=y - 0.12, bev=0.16, name="gem")
    rim = [(0.9 * math.sin(2 * math.pi * i / 6), -0.02, -0.75 + 1.0 * math.cos(2 * math.pi * i / 6))
           for i in range(6)]
    s.tube(rim, 0.13, brass, closed=True)
    s.lathe([(0, -0.1), (0.3, -0.05), (0.38, 0.1), (0.2, 0.22), (0, 0.22)], 20, brass).location = (0, -0.1, -0.02)

    for sx in (-1, 1):
        p = [(sx * 1.05, -0.1, 0.95), (sx * 1.45, -0.15, 0.3), (sx * 1.35, -0.2, -0.45), (sx * 0.98, -0.2, -0.95)]
        s.tube(s.catmull(p, 12), 0.22, fang, taper=lambda t: max(0.04, 1.05 - t))
        s.tube([(sx * 0.97, -0.1, 1.07), (sx * 1.14, -0.1, 0.8)], 0.26, brass)
    # feathers below the stone
    for ang, ln in ((-0.5, 1.25), (0.05, 1.45), (0.55, 1.2)):
        top = Vector((0, 0.15, -1.45))
        d = Vector((math.sin(ang), 0, -math.cos(ang)))
        side = Vector((math.cos(ang), 0, math.sin(ang)))

        def vane(u, v, d=d, side=side, ln=ln, top=top):
            x = u * 2 - 1
            w = 0.27 * math.sin(math.pi * min(0.97, v * 0.9 + 0.07)) ** 0.7 * (1 - 0.18 * ((v * 7) % 1.0))
            return top + d * (v * ln + abs(x) * 0.12) + side * (x * w) + Vector((0, -0.08 * (1 - x * x), 0))

        o = s.grid(8, 30, vane, pale, keep=lambda u, v: v < 0.62)
        s.solidify(o, 0.05, offset=0)
        s.solidify(s.grid(8, 30, vane, tip, keep=lambda u, v: v >= 0.62), 0.05, offset=0)
        s.tube([top, top + d * ln * 0.9 + Vector((0, -0.12, 0))], 0.035, quill, seg=6)


def imp_ash():
    """A heap of dark ash with glowing embers, a red imp horn stuck in it and rising sparks."""
    def cracks(g, col, vec):
        n = g.noise(vec, 2.3, detail=2.0)
        fac = g.ramp(n, [(0.47, (0, 0, 0, 1)), (0.495, (1, 1, 1, 1)), (0.52, (0, 0, 0, 1))])
        return g.mix(fac, col, s.lin("#e83c00"))

    ash = s.painted("ash", [(0.34, "#1c1718"), (0.5, "#423a3a"), (0.68, "#8a807c")], scale=1.8, rough=0.95,
                    edge=0.3, bump=1.0, bump_scale=16, spec=0.15, extra=cracks, emission=0.55, ao=0.5)
    ember = s.painted("ember", [(0.35, "#a01000"), (0.55, "#e84800"), (0.7, "#ff9a10")], scale=4, rough=0.5,
                      emission=0.6, edge=0.0, ao=0.0)
    horn = s.painted("horn", [(0.34, "#4a0e0a"), (0.5, "#96241a"), (0.68, "#d45030")], scale=3, rough=0.32,
                     edge=0.8, bump=0.4, ao=0.7)

    def heap(u, v):
        th = 2 * math.pi * u
        r = 2.0 * v * (1 + 0.12 * s.fbm((math.cos(th) * 2, math.sin(th) * 2, 4), 1.0))
        x, y = r * math.cos(th), 0.75 * r * math.sin(th)
        z = 1.45 * max(0.0, 1 - v ** 1.5) + 0.2 * s.fbm((x, y, 1), 2.2) * (1 - v ** 4)
        return Vector((x, y, z - 1.0))

    s.grid(72, 28, heap, ash, closed_u=True)
    rng = random.Random(13)
    for k in range(34):
        u, v = rng.random(), rng.uniform(0.3, 0.98)
        p = heap(u, v)
        r = rng.uniform(0.09, 0.2)
        rock(p, (r, r, r * 0.8), ember if k % 3 == 0 else ash, 100 + k, amp=0.3, name="clinker")
    path = s.catmull([(-0.15, -0.2, -0.1), (-0.3, -0.25, 0.8), (0.0, -0.25, 1.6), (0.75, -0.25, 1.95)], 20)
    s.tube(path, 0.48, horn, seg=20, taper=lambda t: max(0.03, (1 - t) ** 0.75) * (1 + 0.09 * ((t * 7) % 1.0)))
    for x, z, r in ((-1.35, 0.55, 0.14), (-0.95, 1.25, 0.1), (1.35, 0.55, 0.13), (1.65, 1.15, 0.08),
                    (-1.55, 1.55, 0.07)):
        rock((x, -0.2, z), (r * 0.8, r * 0.8, r * 1.3), ember, int(x * 10) + 60, amp=0.2, name="spark")


ICONS = {
    "stone": (stone, {"yaw": -12, "elevation": 22}),
    "stone-shard": (stone_shard, {"yaw": -8, "elevation": 10}),
    "iron-ore": (iron_ore, {"yaw": -10, "elevation": 20}),
    "bone-shard": (bone_shard, {"yaw": -6, "elevation": 12}),
    "wyvern-scale": (wyvern_scale, {"yaw": -14, "elevation": 10}),
    "bandit-coin": (bandit_coin, {"yaw": -14, "elevation": 20}),
    "goblin-trinket": (goblin_trinket, {"yaw": -10, "elevation": 8}),
    "imp-ash": (imp_ash, {"yaw": 0, "elevation": 20}),
}
