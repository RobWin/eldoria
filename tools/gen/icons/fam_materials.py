"""Gathered materials."""
import math
import random

from mathutils import Vector

import icon_studio as s


def wood():
    """Three chunky logs stacked and roped, growth rings towards the viewer."""
    bark = s.wood_bark()
    rope = s.painted("rope", [(0.35, "#7a5a28"), (0.5, "#b99250"), (0.7, "#e0bf7c")], scale=10, rough=0.85,
                     bump=0.6)
    logs = [((-0.02, -0.78, 0.0), 0.8, 3.3, 1), ((0.06, 0.8, -0.02), 0.77, 3.15, 2),
            ((-0.12, 0.04, 1.25), 0.78, 3.0, 3)]
    for center, radius, length, seed in logs:
        c = Vector(center)

        def rad(th, x, seed=seed, radius=radius):
            ridge = s.fbm((math.cos(th) * 3.2, math.sin(th) * 3.2, x * 0.55 + seed * 7), 1.6)
            return radius * (1 + 0.10 * ridge - 0.05 * abs(math.sin(th * 9 + 2.5 * s.fbm((x, seed, th), 1.2))))

        def side(u, v, c=c, length=length, rad=rad):
            th, x = 2 * math.pi * u, (v - 0.5) * length
            r = rad(th, x)
            return c + Vector((x, r * math.cos(th), r * math.sin(th)))

        s.grid(96, 48, side, bark, closed_u=True)
        for sgn in (-1, 1):
            end = s.wood_end(f"end{seed}{sgn}", "X", (c.y + 0.07 * sgn, c.z - 0.05))
            x = sgn * length / 2

            def cap(u, v, c=c, x=x, sgn=sgn, rad=rad):
                th = 2 * math.pi * u
                r = rad(th, x) * 0.86 * v
                return c + Vector((x + sgn * (0.07 * (1 - v ** 6)), r * math.cos(th), r * math.sin(th)))

            def lip(u, v, c=c, x=x, sgn=sgn, rad=rad):
                th = 2 * math.pi * u
                r = rad(th, x) * (0.86 + 0.14 * v)
                return c + Vector((x + sgn * 0.06 * math.sin(v * math.pi), r * math.cos(th), r * math.sin(th)))

            s.grid(64, 10, cap, end, closed_u=True)
            s.grid(96, 4, lip, bark, closed_u=True)
    # stubby branch knot
    knot = s.lathe([(0.24, 0), (0.17, 0.34), (0.17, 0.36), (0, 0.37)], 20, bark)
    knot.location = (0.75, -1.3, 0.45)
    knot.rotation_euler = (math.radians(58), 0, 0)
    end = s.lathe([(0.17, 0.0), (0, 0.02)], 20, s.wood_end("knotend", "Z"))
    end.parent = knot
    end.location = (0, 0, 0.36)
    # rope binding around the pile
    hull = [(-1.6, -0.3), (-1.45, -0.68), (-0.8, -0.86), (0.8, -0.85), (1.45, -0.66), (1.62, -0.05),
            (1.35, 0.55), (0.72, 1.72), (0.04, 2.08), (-0.66, 1.75), (-1.35, 0.6)]
    for x0 in (-0.62, -0.42):
        pts = s.catmull([(x0 + 0.03 * (i % 2), y, z) for i, (y, z) in enumerate(hull)], 8, closed=True)
        s.tube(pts, 0.095, rope, closed=True)


def wolf_pelt():
    """A flat stretched wolf hide: legs spread, tail down, leather edge around short fur."""
    mats = [s.fur("furDark", "#2a2a30", "#45454e", "#63636c"), s.fur("furMid", "#5e6068", "#858790", "#a9abb0"),
            s.fur("furLight", "#a8a08e", "#cbc2ae", "#e8e0cc")]
    under = s.fur("under", "#3c3b42", "#5d5c65", "#7c7b83")
    tan = s.leather("tan", "#8a5a30", "#c08c52", "#e2b47a", scale=2.2, rough=0.7)
    hole = s.flat("slit", "#2a180c", rough=0.8)

    half = [(0.0, 2.5), (0.2, 2.42), (0.3, 2.2), (0.55, 2.28), (0.52, 1.95), (0.42, 1.6), (0.85, 1.45),
            (1.5, 1.85), (1.95, 2.05), (2.2, 1.8), (1.85, 1.35), (1.3, 0.85), (1.0, 0.3), (0.98, -0.35),
            (1.25, -0.9), (1.85, -1.35), (2.15, -1.85), (1.8, -2.1), (1.25, -1.7), (0.65, -1.55), (0.3, -1.8),
            (0.3, -2.45), (0.0, -2.9)]
    outline = half + [(-x, z) for x, z in half[-2:0:-1]]
    pts = s.catmull([(x, 0, z) for x, z in outline], 6, closed=True)
    poly = [(p.x, p.z) for p in pts]

    def inside(x, z):
        hit = False
        for (x1, z1), (x2, z2) in zip(poly, poly[1:] + poly[:1]):
            if (z1 > z) != (z2 > z) and x < x1 + (z - z1) / (z2 - z1) * (x2 - x1):
                hit = not hit
        return hit

    def edge_dist(x, z):
        best = 9.0
        for (x1, z1), (x2, z2) in zip(poly, poly[1:] + poly[:1]):
            dx, dz = x2 - x1, z2 - z1
            t = max(0.0, min(1.0, ((x - x1) * dx + (z - z1) * dz) / max(1e-9, dx * dx + dz * dz)))
            best = min(best, math.hypot(x - x1 - t * dx, z - z1 - t * dz))
        return best

    rng = random.Random(11)
    margin = 0.17

    # leather: the full outline, with stretching slits round the rim
    s.prism(poly, 0.1, tan, y=0.0, bev=0.035)
    for k in range(3, len(poly), 7):
        x, z = poly[k]
        (ax, az), (bx, bz) = poly[k - 1], poly[(k + 1) % len(poly)]
        tx, tz = bx - ax, bz - az
        ln = math.hypot(tx, tz) or 1.0
        for sign in (1, -1):
            px, pz = x - sign * tz / ln * 0.085, z + sign * tx / ln * 0.085
            if inside(px, pz):
                s.ellipsoid((px, -0.005, pz), (0.035, 0.02, 0.035), hole, 10, 6)
                break

    def fur_edge(x, z):
        return edge_dist(x, z) - margin - 0.05 * s.fbm((x * 3.5, z * 3.5, 1), 1.0)

    def height(x, z):
        d = max(0.0, min(fur_edge(x, z), 0.5)) / 0.5
        return -0.02 - 0.12 * math.sin(d * math.pi / 2)

    step = 0.055
    cache, verts, faces = {}, [], []

    def vid(i, j):
        if (i, j) not in cache:
            x, z = i * step, j * step
            cache[i, j] = len(verts)
            verts.append((x, height(x, z), z))
        return cache[i, j]

    for i in range(-42, 42):
        for j in range(-54, 47):
            cx, cz = (i + 0.5) * step, (j + 0.5) * step
            if inside(cx, cz) and fur_edge(cx, cz) > 0:
                faces.append((vid(i, j), vid(i + 1, j), vid(i + 1, j + 1), vid(i, j + 1)))
    s.obj("furbase", verts, faces, under)

    def colour(x, z):
        n = s.fbm((x * 1.2, z * 0.8, 3), 1.6)
        if abs(x) < 0.24 + 0.16 * n + (0.1 if 0.4 < z < 1.3 else 0.0):
            return 0
        if fur_edge(x, z) < 0.24 + 0.2 * n:
            return 2
        return 0 if n < -0.35 else 1

    samples = []
    while len(samples) < 6500:
        x, z = rng.uniform(-2.2, 2.2), rng.uniform(-2.9, 2.5)
        if not inside(x, z) or fur_edge(x, z) < 0.03:
            continue
        flow = Vector((0.25 * x, 0, -1.0))
        if abs(x) > 1.05:
            flow = Vector((x, 0, 0.6 * (z - 0.1)))
        samples.append((Vector((x, height(x, z) - 0.01, z)), Vector((0, -1, 0)), flow.normalized(),
                        colour(x, z), 0.75 if z > 1.6 else 1.0))
    s.tufts(samples, mats, seed=5, length=0.2, width=0.05, jitter=0.25)

    # flat head: only two ear patches and a small nose tip
    for sgn in (-1, 1):
        s.prism([(sgn * 0.17, 2.0), (sgn * 0.45, 2.17), (sgn * 0.38, 1.82)], 0.05, mats[0], y=-0.21, bev=0.02)
    s.ellipsoid((0, -0.14, 2.3), (0.11, 0.07, 0.09), s.flat("nose", "#0e0b0b", rough=0.3))


ICONS = {
    "wood": (wood, {"yaw": -52, "elevation": 20}),
    "wolf-pelt": (wolf_pelt, {"yaw": 14, "elevation": 8, "roll": -12}),
}
