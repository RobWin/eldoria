"""Potions and food."""
import math

from mathutils import Matrix, Vector

import icon_studio as s


def healing_salve():
    """Round-bellied flask of red salve with cork, cord and a glowfern sprig."""
    def arc(radius, cz, a0, a1, n):
        return [(radius * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
                 cz + radius * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]

    body = arc(1.32, 0.0, -90, 60, 30)
    body[0] = (0, -1.32)
    outer = body + [(0.5, 1.3), (0.44, 1.5), (0.44, 1.95), (0.58, 2.02), (0.6, 2.16), (0.44, 2.2)]
    s.lathe(outer, 64, s.glass(tint="#a9e2d6"))

    fill = 0.5
    inner = arc(1.2, 0.0, -90, math.degrees(math.asin(fill / 1.2)), 26)
    inner[0] = (0, -1.2)
    inner += [(0.6 * inner[-1][0], fill + 0.045), (0, fill + 0.05)]
    s.lathe(inner, 64, s.liquid("salve", "#3c0008", "#a30016", "#ff3418", -1.2, 0.6, glow=0.4))
    # bright meniscus
    s.tube([(1.085 * math.cos(a), 1.085 * math.sin(a), fill) for a in
            [2 * math.pi * i / 64 for i in range(64)]], 0.035, s.flat("foam", "#ff5a48", emission=0.5),
           closed=True)
    for x, z, r in ((-0.45, -0.25, 0.11), (-0.2, 0.12, 0.07), (0.5, -0.55, 0.08), (0.28, -0.1, 0.045),
                    (-0.6, 0.2, 0.05)):
        y = -math.sqrt(max(0.05, 1.19 ** 2 - x * x - z * z))
        s.ellipsoid((x, y - 0.02, z), (r, r * 0.5, r), s.flat("bubble", "#ff8a70", rough=0.1, emission=0.4))
    # painted glints
    glint = s.flat("glint", "#ffffff", emission=2.2)
    for az0, az1, el0, el1, w in ((-138, -128, 44, -12, 0.06), (-133, -129, -22, -30, 0.055)):
        pts = []
        for i in range(17):
            t = i / 16
            az, el = math.radians(az0 + (az1 - az0) * t), math.radians(el0 + (el1 - el0) * t)
            pts.append(Vector((math.cos(el) * math.cos(az), math.cos(el) * math.sin(az), math.sin(el))) * 1.34)
        s.tube(pts, w, glint, seg=8, taper=lambda t: 0.25 + 0.75 * math.sin(math.pi * t))

    cork = s.painted("cork", [(0.35, "#7a4a22"), (0.5, "#b07c45"), (0.68, "#d4a66a")], scale=7,
                     rough=0.85, bump=0.8, bump_scale=14)
    s.bevel(s.lathe([(0, 1.95), (0.4, 1.95), (0.42, 2.15), (0.5, 2.62), (0.46, 2.7), (0, 2.72)], 32, cork),
            0.04)
    cord = s.painted("cord", [(0.35, "#6a4a20"), (0.5, "#a9803c"), (0.7, "#d5ad62")], scale=9, rough=0.75)
    for k, z in enumerate((1.53, 1.66, 1.79)):
        s.tube([(0.5 * math.cos(a), 0.5 * math.sin(a), z + 0.03 * math.sin(a + k)) for a in
                [2 * math.pi * i / 40 for i in range(40)]], 0.07, cord, closed=True)
    s.ellipsoid((0.2, -0.53, 1.66), (0.14, 0.11, 0.14), cord)
    s.tube(s.catmull([(0.2, -0.56, 1.66), (0.55, -0.85, 1.35), (0.68, -1.15, 0.92)], 10), 0.045, cord)
    s.tube(s.catmull([(0.2, -0.56, 1.66), (0.3, -0.85, 1.25), (0.22, -1.2, 0.9)], 10), 0.045, cord)

    leaf = s.painted("fern", [(0.35, "#1d6b22"), (0.5, "#43a82c"), (0.68, "#9be04a")], scale=3,
                     rough=0.45, emission=0.12, edge=0.5)

    def blade(base, direction, ln, wd):
        base, d = Vector(base), Vector(direction).normalized()
        side = d.cross(Vector((0, -1, 0))).normalized()

        def f(u, v):
            w = math.sin(math.pi * min(0.97, v * 0.9 + 0.05)) * wd
            x = u * 2 - 1
            return base + d * (v * ln) + side * (x * w) + Vector((0, -0.12 * (x * x) * wd * 3 - 0.2 * v * v, 0))
        s.solidify(s.grid(8, 14, f, leaf), 0.04)
        s.tube([base + d * (v / 10 * ln * 0.9) + Vector((0, -0.04 - 0.2 * (v / 11) ** 2, 0)) for v in range(11)],
               0.022, s.flat("vein", "#c8f27a"))

    blade((0.42, -0.45, 1.8), (1.0, 0, 0.55), 1.25, 0.34)
    blade((0.45, -0.45, 1.72), (1.0, 0, -0.12), 0.95, 0.27)


def bread():
    """A crusty scored loaf with a cut slice leaning in front."""
    crust = s.bread_crust()
    a, b, c = 1.95, 1.12, 1.02

    def loaf(u, v):
        th = 2 * math.pi * u
        ph = -math.pi / 2 + math.pi * v
        cp = max(0.0, math.cos(ph))
        x = a * math.copysign(abs(cp * math.cos(th)) ** 0.82, math.cos(th))
        y = b * math.copysign(abs(cp * math.sin(th)) ** 0.9, math.sin(th))
        z = c * math.sin(ph)
        z = z * 0.45 if z < 0 else z
        p = Vector((x, y, z))
        return p * (1 + 0.035 * s.fbm(p, 1.7))

    o = s.grid(200, 100, loaf, crust, closed_u=True)
    me = o.data
    pale = me.attributes.new("pale", "FLOAT", "POINT")
    for i, vert in enumerate(me.vertices):
        p = vert.co.copy()
        if p.z < 0.25:
            continue
        cut = 0.0
        for cx in (-0.95, 0.0, 0.95):
            u = p.x - cx - p.y * 0.55 + 0.04 * s.fbm(p, 4)
            half = 0.23 * max(0.0, 1 - (p.y / (b * 0.85)) ** 2)
            if half > 0.01 and abs(u) < half * 1.7:
                t = u / half
                if abs(t) < 1:
                    vert.co.z = p.z - 0.17 * (1 - t * t) - 0.02
                    cut = max(cut, min(1.0, (1 - t * t) * 1.8))
                else:  # raised torn lip on one side
                    lip = max(0.0, 1 - abs(abs(t) - 1.25) / 0.35)
                    vert.co.z = p.z + (0.11 if t > 0 else 0.03) * lip
        pale.data[i].value = cut

    # slice: a loaf cross-section with crumb face
    def outline(k):
        pts = []
        for i in range(48):
            t = 2 * math.pi * i / 48
            x, z = math.cos(t) * 0.82 * k, math.sin(t)
            z = z * 0.85 * k if z > 0 else max(z * 0.8, -0.5) * k
            pts.append((x * (1 + 0.03 * math.sin(5 * t)), z))
        return pts

    crumb = s.painted("crumb", [(0.36, "#d9a458"), (0.5, "#f0cb84"), (0.66, "#fbe3ad")], scale=4.5,
                      rough=0.8, bump=1.0, bump_scale=7, spec=0.2, edge=0.1, ao=0.4)
    parts = [s.prism(outline(1.0), 0.34, crust, bev=0.1), s.prism(outline(0.86), 0.1, crumb, y=-0.055, bev=0.045)]
    hole = s.flat("hole", "#c18c45", rough=0.9)
    for x, z, r in ((-0.3, 0.25, 0.08), (0.2, -0.05, 0.06), (0.32, 0.38, 0.05), (-0.1, -0.2, 0.045),
                    (0.05, 0.5, 0.035), (-0.42, -0.08, 0.035)):
        parts.append(s.ellipsoid((x, -0.05, z), (r, 0.014, r * 0.75), hole, 16, 8))
    m = (Matrix.Translation((1.05, -1.45, 0.08)) @ Matrix.Rotation(math.radians(-18), 4, "Z")
         @ Matrix.Rotation(math.radians(-16), 4, "X") @ Matrix.Rotation(math.radians(9), 4, "Y"))
    for p in parts:
        p.data.transform(m)


ICONS = {
    "healing-salve": (healing_salve, {"yaw": 0, "elevation": 14, "roll": -14}),
    "bread": (bread, {"yaw": -26, "elevation": 32}),
}
