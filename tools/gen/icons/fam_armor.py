"""Armour and clothing."""
import math

from mathutils import Vector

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


def iron_helm():
    """Rounded conical helm: brow band, crest ridge, nasal, cheek plates, brass rivets."""
    iron = s.steel()
    band = s.steel("band", "#3a414e", "#677286", "#9fa9ba", rough=0.3)
    brass = s.brass()
    inside = s.flat("inside", "#140e0b", rough=0.9)

    def dome_radius(z):
        t = max(0.0, min(1.0, z / 1.75))
        return 1.3 * (1 - t ** 2.3) ** 0.6

    def point(ang, z, off=0.0):
        """ang: 0 = front (-Y)."""
        r = (dome_radius(z) if z >= 0 else 1.3 + (-z) * 0.05) + off
        return Vector((r * math.sin(ang), -r * math.cos(ang) * 1.08, z))

    def dome(u, v):
        return point(2 * math.pi * u - math.pi, 1.75 * math.sin(v * math.pi / 2))

    s.solidify(s.grid(72, 30, dome, iron, closed_u=True), 0.07)

    # neck and cheek guard below the brow, open over the face
    def skirt_bottom(ang):
        a = abs(ang)
        return _interp([(0.46, -0.55), (0.62, -1.28), (1.05, -1.22), (1.7, -0.72), (2.4, -0.98), (math.pi, -1.05)], a)

    def skirt(u, v):
        side = 1 if u >= 0.5 else -1
        ang = side * (0.5 + abs(u - 0.5) * 2 * (math.pi - 0.5))
        return point(ang, skirt_bottom(ang) * v)

    for lo, hi in ((0.0, 0.5), (0.5, 1.0)):
        half = lambda u, v, lo=lo: skirt(lo + u * 0.4999, v)
        s.solidify(s.grid(36, 10, half, iron), 0.09)
        edge = [point((1 if lo else -1) * (0.5 + abs(lo + i / 40 * 0.4999 - 0.5) * 2 * (math.pi - 0.5)), 0)
                for i in range(41)]
        angs = [(1 if lo else -1) * (0.5 + abs(lo + i / 40 * 0.4999 - 0.5) * 2 * (math.pi - 0.5))
                for i in range(41)]
        rim = [point(a, skirt_bottom(a), 0.02) for a in angs]
        s.tube(rim, 0.085, band)
        front = (1 if lo else -1) * 0.5
        s.tube([point(front, skirt_bottom(front) * k / 12, 0.02) for k in range(13)], 0.085, band)
        del edge
    s.ellipsoid((0, 0.22, 0.12), (1.08, 1.05, 0.9), inside)

    ring = [point(2 * math.pi * i / 80, 0.1, 0.05) for i in range(80)]
    s.tube(ring, 0.2, band, seg=12, closed=True, flat_z=0.42, normal=lambda p: (p.x, p.y, 0))
    for i in range(14):
        a = 2 * math.pi * (i + 0.5) / 14
        s.ellipsoid(point(a, 0.1, 0.14), (0.085, 0.085, 0.085), brass, 16, 8)

    def crest(ang):
        pts = [point(ang, 1.75 * math.sin(i / 30 * math.pi / 2), 0.05) for i in range(8, 31)]
        return pts

    for ang in (math.pi / 2, -math.pi / 2):
        s.tube(crest(ang), 0.1, band, flat_z=0.7)
    front, back = crest(0.0), crest(math.pi)
    s.tube(front + back[::-1][1:], 0.12, brass, flat_z=0.7)
    s.lathe([(0, 1.72), (0.22, 1.74), (0.17, 1.86), (0.09, 1.92), (0.15, 2.05), (0, 2.18)], 24, brass)

    # nasal bar
    nose = [point(0, z, 0.13) for z in (0.08, -0.2, -0.45, -0.7, -0.86)]
    s.tube(s.catmull(nose, 6), 0.15, band, flat_z=0.55, normal=lambda p: (0, -1, 0),
           taper=lambda t: 1.0 if t < 0.75 else 1.0 + (t - 0.75) * 1.2)
    s.ellipsoid(point(0, -0.1, 0.23), (0.07, 0.07, 0.07), brass, 16, 8)
    s.ellipsoid(point(0, -0.55, 0.23), (0.07, 0.07, 0.07), brass, 16, 8)
    for side in (-1, 1):
        for ang, z in ((0.68, -0.35), (0.68, -0.95), (1.2, -0.98), (1.9, -0.6)):
            s.ellipsoid(point(side * ang, z, 0.07), (0.075, 0.075, 0.075), brass, 16, 8)


def leather_jerkin():
    """Laced leather vest with shoulder caps, belt and buckle."""
    hide = s.leather("hide", "#4a2410", "#8a4a22", "#b8713a")
    dark = s.leather("darkhide", "#24120a", "#4a2914", "#6d4024", scale=2.5)
    thread = s.flat("thread", "#e8cf94", rough=0.7)
    lace = s.leather("lace", "#8a6a3a", "#c49a58", "#e3bf7c", scale=6)
    brass = s.brass()

    width = [(-1.9, 1.38), (-1.2, 1.12), (-0.75, 1.0), (0.35, 1.33), (1.05, 1.45), (1.65, 1.2)]
    depth = [(-1.9, 0.7), (-0.75, 0.58), (0.5, 0.78), (1.65, 0.5)]

    def top(th):
        """th: 0 = front. V neck in front, shoulders, scooped armholes."""
        a = abs(th)
        return _interp([(0.0, 0.3), (0.5, 1.62), (0.85, 1.6), (1.25, 0.5), (1.57, 0.28), (1.9, 0.55),
                        (2.3, 1.55), (2.7, 1.55), (math.pi, 1.25)], a)

    def surf(th, z, off=0.0):
        w, d = _interp(width, z) + off, _interp(depth, z) + off
        sx = math.copysign(abs(math.sin(th)) ** 0.85, math.sin(th))
        cy = math.copysign(abs(math.cos(th)) ** 0.85, math.cos(th))
        crease = 0.035 * s.fbm((th * 2.2, z * 2.6, 0.3), 1.0) if off == 0 else 0.02
        return Vector((w * sx * (1 + crease), -d * cy * (1 + crease), z))

    def body(u, v):
        th = 2 * math.pi * u - math.pi
        return surf(th, -1.9 + v * (top(th) + 1.9))

    s.solidify(s.grid(128, 48, body, hide, closed_u=True), 0.1)
    angs = [2 * math.pi * i / 160 - math.pi for i in range(160)]
    s.tube([surf(a, top(a), 0.02) for a in angs], 0.095, dark, closed=True)
    s.tube([surf(a, -1.9, 0.02) for a in angs], 0.1, dark, closed=True)
    s.stitches([surf(a, top(a) - 0.18, 0.075) for a in angs], thread)
    s.stitches([surf(a, -1.68, 0.075) for a in angs], thread)

    # front opening and criss-cross lacing
    s.tube([surf(0, z, 0.06) for z in [-0.9 + i * 0.06 for i in range(21)]], 0.04, dark)
    zs = [-0.82, -0.47, -0.12, 0.2]
    for z0, z1 in zip(zs, zs[1:]):
        for sgn in (-1, 1):
            s.tube([surf(sgn * 0.17 * (1 - 2 * t), z0 + (z1 - z0) * t, 0.1 + 0.03 * (sgn > 0))
                    for t in [i / 8 for i in range(9)]], 0.05, lace)
    for z in zs:
        for sgn in (-1, 1):
            s.ellipsoid(surf(sgn * 0.19, z, 0.07), (0.08, 0.06, 0.08), brass, 16, 8)
    for sgn in (-1, 1):
        s.stitches([surf(sgn * 0.36, z, 0.07) for z in [-0.9 + i * 0.1 for i in range(20)]], thread)
        s.stitches([surf(sgn * 1.05, z, 0.07) for z in [-1.65 + i * 0.1 for i in range(27)]], thread)
        s.tube([surf(sgn * 1.12, z, 0.04) for z in [-1.85 + i * 0.1 for i in range(27)]], 0.035, dark)

    # belt
    belt = [surf(a, -0.98, 0.09) for a in angs]
    s.tube(belt, 0.24, dark, closed=True, flat_z=0.3, normal=lambda p: (p.x, p.y * 2, 0))
    cx, cz = 0.0, -0.98
    y = surf(0, cz, 0.2).y
    frame = []
    for i in range(48):
        t = 2 * math.pi * i / 48
        c, sn = math.cos(t), math.sin(t)
        frame.append((cx + math.copysign(abs(c) ** 0.45, c) * 0.34, y, cz + math.copysign(abs(sn) ** 0.45, sn) * 0.3))
    s.tube(frame, 0.085, brass, closed=True)
    s.tube([(cx - 0.3, y - 0.04, cz), (cx + 0.34, y - 0.08, cz)], 0.05, brass)
    s.tube(s.catmull([surf(0.55, -1.0, 0.13), surf(0.62, -1.3, 0.15), surf(0.66, -1.65, 0.14)], 8), 0.17, dark,
           flat_z=0.3, normal=lambda p: (p.x, p.y * 2, 0))

    # layered shoulder caps
    for sgn in (-1, 1):
        for k, (dx, dz, sc) in enumerate(((0.0, 0.0, 1.0), (0.2, -0.26, 0.9))):
            def cap(u, v, sgn=sgn, dx=dx, dz=dz, sc=sc):
                a = -1.15 + 2.3 * u  # front to back
                b = v * 1.25  # inner to outer
                x = sgn * (0.95 + dx + math.sin(b) * 0.72 * sc)
                return Vector((x, math.sin(a) * 0.68 * sc, 1.28 + dz + math.cos(b) * 0.42 * math.cos(a * 0.9)))
            s.solidify(s.grid(20, 12, cap, dark if k else hide), 0.09)
            rim = [cap(i / 24, 1.0) for i in range(25)]
            s.tube(rim, 0.07, dark)
            s.stitches([cap(i / 24, 0.82) + Vector((sgn * 0.03, 0, 0.07)) for i in range(25)], thread)
        s.ellipsoid((sgn * 1.33, -0.45, 1.6), (0.11, 0.11, 0.11), brass, 16, 8)


def travellers_cape():
    """Hooded green travelling cape with a russet lining, hem trim and brass clasp."""
    wool = s.cloth("wool", "#12301f", "#2c6440", "#58985c")
    lining = s.cloth("lining", "#3a0f0c", "#7c2a1c", "#a8482c")
    trim = s.leather("trim", "#7a4e1e", "#c08a38", "#e6b862", scale=5)
    brass = s.brass()
    gem = s.painted("gem", [(0.3, "#8a0a18"), (0.7, "#e0303c")], rough=0.08, emission=0.3, coat=1.0, edge=0.0)

    def drape(th, v, off=0.0):
        """th: 0 = back centre, +-pi = front centre; v: 0 = shoulders, 1 = hem."""
        fold = math.sin(th * 9 + 0.6) * 0.23 * v ** 0.8 + math.sin(th * 4 - 0.4) * 0.07 * v
        r = _interp([(0.0, 0.62), (0.1, 1.2), (0.3, 1.34), (1.0, 1.95)], v) + fold + off
        z = 1.45 - 3.6 * v - (0.16 * math.sin(th * 9 + 0.6) + 0.22 * math.cos(th * 0.5) - 0.1) * v ** 3
        return Vector((r * math.sin(th) + 0.75 * v * v, r * 0.62 * math.cos(th), z + 0.3 * v * v * max(0.0, math.sin(th))))

    def gap(v):
        return 0.14 + 0.85 * v ** 1.3  # half opening angle at the front

    def outer(u, v):
        lim = math.pi - gap(v)
        return drape(-lim + 2 * lim * u, v)

    o = s.grid(140, 50, outer, wool)
    o.data.materials.append(lining)
    m = o.modifiers.new("sol", "SOLIDIFY")
    m.thickness, m.offset, m.material_offset = 0.07, 0.0, 0
    # inner lining surface, visible through the front opening
    s.grid(120, 40, lambda u, v: drape((u * 2 - 1) * (math.pi - gap(v) - 0.03), v, -0.11), lining)

    vs = [i / 50 for i in range(51)]
    for sgn in (-1, 1):
        s.tube([drape(sgn * (math.pi - gap(v)), v, 0.02) for v in vs], 0.085, trim)
    hem_lim = math.pi - gap(1.0)
    hem = [drape(-hem_lim + 2 * hem_lim * i / 160, 1.0, 0.02) for i in range(161)]
    s.tube(hem, 0.095, trim)
    band = [drape(-hem_lim + 2 * hem_lim * i / 160, 0.9, 0.08) for i in range(161)]
    s.tube(band, 0.04, trim)

    # hood: deep open cowl resting on the shoulders
    def hood(u, v):
        th = math.pi * (u * 2 - 1)  # around the face opening
        k = v  # 0 = opening rim, 1 = back tip
        r = math.cos(k * math.pi / 2) ** 0.7
        rx, rz = 1.08 * r, 0.9 * r
        y = -0.42 + 1.35 * math.sin(k * math.pi / 2)
        z = 1.82 - 0.3 * k + rz * math.cos(th) + 0.28 * max(0.0, math.cos(th)) ** 6 * (1 - k)
        x = rx * math.sin(th) * (1 + 0.04 * math.sin(th * 5) * k)
        return Vector((x, y - 0.18 * max(0.0, math.cos(th)) ** 4 * (1 - k), z))

    s.solidify(s.grid(64, 20, hood, wool, closed_u=True), 0.1)
    s.grid(64, 20, lambda u, v: (hood(u, v) - Vector((0, 0, 1.66))) * 0.9 + Vector((0, 0.04, 1.66)), lining,
           closed_u=True)
    s.tube([hood(i / 80, 0.0) for i in range(80)], 0.1, trim, closed=True)

    # shoulder capelet covering the hood seam, with a scalloped trimmed edge
    mantle = s.cloth("mantle", "#0b2214", "#1d4a2c", "#3f7a46")

    def capelet(u, v):
        th = (u * 2 - 1) * (math.pi - 0.16)
        low = 0.34 - 0.07 * math.cos(th) - 0.035 * abs(math.sin(th * 5))
        return drape(th, 0.02 + v * low, 0.17 + 0.05 * v + 0.04 * math.sin(th * 11) * v)

    s.solidify(s.grid(120, 16, capelet, mantle), 0.08)
    s.tube([capelet(i / 140, 1.0) for i in range(141)], 0.075, trim)
    s.stitches([capelet(i / 140, 0.82) * 1.0 + Vector((0, -0.05, 0.02)) for i in range(141)],
               s.flat("thread", "#e8cf94", rough=0.7))
    s.tube([capelet(i / 90, 0.04) for i in range(91)], 0.13, mantle, flat_z=0.75)
    left, right = capelet(0.0, 0.55) + Vector((0, -0.1, 0)), capelet(1.0, 0.55) + Vector((0, -0.1, 0))
    mid = (left + right) / 2 + Vector((0, -0.08, -0.22))
    s.tube(s.catmull([left, mid, right], 16), 0.05, brass)
    for p in (left, right):
        s.ellipsoid(p, (0.27, 0.12, 0.27), brass)
        s.ellipsoid(p + Vector((0, -0.1, 0)), (0.14, 0.09, 0.14), gem)


ICONS = {
    "iron-helm": (iron_helm, {"yaw": 22, "elevation": 11, "roll": -6}),
    "leather-jerkin": (leather_jerkin, {"yaw": 20, "elevation": 12}),
    "travellers-cape": (travellers_cape, {"yaw": 24, "elevation": 17, "roll": 7}),
}
