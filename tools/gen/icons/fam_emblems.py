"""People emblems (original heraldry, no text)."""
import math

from mathutils import Matrix, Vector

import icon_studio as s


def _heater(k, dz=0.0):
    """Heater shield outline in XZ, scaled by k about the shield centre."""
    right = [(0.0, 1.75), (0.7, 1.68), (1.62, 1.85), (1.66, 1.0), (1.58, 0.2), (1.32, -0.6), (0.85, -1.35),
             (0.0, -2.05)]
    top = s.catmull([(x, 0, z) for x, z in right[:3]], 8)
    side = s.catmull([(x, 0, z) for x, z in right[2:]], 8)
    pts = top + side[1:]
    pts = pts + [Vector((-p.x, 0, p.z)) for p in pts[-2:0:-1]]
    return [(p.x * k, p.z * k + dz) for p in pts]


def emblem_human():
    """Blue and brass heater shield bearing a crowned lion head."""
    gold = s.brass("gold", rough=0.28)
    gold2 = s.painted("gold2", [(0.3, "#a86f1c"), (0.5, "#e0ab3e"), (0.72, "#ffd978")], scale=2.5, rough=0.33,
                      metal=0.9, edge=0.8, edge_col="#fff4c4")
    deep = s.painted("deepgold", [(0.3, "#5a3608"), (0.7, "#8f6016")], rough=0.4, metal=0.9)
    blue = s.painted("azure", [(0.3, "#0c1f5c"), (0.5, "#1a3f9a"), (0.72, "#3567c8")], scale=1.1, rough=0.34,
                     metal=0.15, edge=0.5, bump=0.25, coat=0.4)
    dark = s.flat("dark", "#1b0f06", rough=0.4)
    ruby = s.painted("ruby", [(0.3, "#80081a"), (0.7, "#e02438")], rough=0.07, emission=0.35, coat=1.0, edge=0.0)

    s.prism(_heater(1.0), 0.32, gold, bev=0.11)
    s.prism(_heater(0.855, 0.02), 0.1, blue, y=-0.06, bev=0.05)
    s.tube([(x, -0.08, z) for x, z in _heater(0.855, 0.02)], 0.055, gold2, closed=True)
    ring = _heater(0.928, 0.01)
    for i in range(0, len(ring), 6):
        x, z = ring[i]
        s.ellipsoid((x, -0.02, z), (0.075, 0.06, 0.075), gold2, 16, 8)

    # mane: two rings of curved locks
    centre = Vector((0, -0.24, -0.42))

    def lock(ang, r0, r1, width, y, mat, twist=0.22):
        pts = []
        for i in range(9):
            t = i / 8
            a = ang + twist * t * t
            r = r0 + (r1 - r0) * t
            pts.append(centre + Vector((math.sin(a) * r, y + 0.05 * t, math.cos(a) * r)))
        s.tube(pts, width, mat, seg=10, flat_z=0.55, normal=lambda p: (0, -1, 0),
               taper=lambda t: max(0.06, math.sin(math.pi * (0.28 + 0.72 * t))))

    for i in range(16):
        a = 2 * math.pi * (i + 0.5) / 16
        lock(a, 0.45, 1.19 + 0.06 * (i % 2), 0.18, 0.04, gold, twist=0.3 if math.sin(a) >= 0 else -0.3)
    for i in range(13):
        a = 2 * math.pi * i / 13
        lock(a, 0.4, 0.92, 0.15, -0.09, gold2, twist=0.24 if math.sin(a) >= 0 else -0.24)

    def ell(rel, radii, mat, rot=0.0):
        s.ellipsoid(centre + Vector(rel), radii, mat, rot=Matrix.Rotation(rot, 3, "Y"))

    ell((0, -0.1, 0.02), (0.56, 0.3, 0.62), gold)
    for sgn in (-1, 1):
        ell((sgn * 0.46, -0.1, 0.5), (0.19, 0.12, 0.21), gold2)
        ell((sgn * 0.46, -0.2, 0.49), (0.09, 0.05, 0.11), deep)
        ell((sgn * 0.19, -0.3, -0.24), (0.23, 0.17, 0.18), gold2)  # muzzle pads
        ell((sgn * 0.24, -0.34, 0.14), (0.14, 0.07, 0.075), dark, rot=sgn * 0.3)  # eyes
        ell((sgn * 0.22, -0.41, 0.135), (0.075, 0.03, 0.045), s.flat("spark", "#ffab18", emission=1.6))
        s.tube([centre + Vector(p) for p in
                ((sgn * 0.06, -0.42, 0.18), (sgn * 0.24, -0.44, 0.3), (sgn * 0.45, -0.34, 0.27))],
               0.075, gold2, taper=lambda t: 1 - 0.55 * t)  # brows
    s.tube([centre + Vector((0, -0.36, 0.28)), centre + Vector((0, -0.46, -0.08))], 0.085, gold2)
    ell((0, -0.47, -0.12), (0.17, 0.09, 0.11), deep)
    ell((0, -0.33, -0.43), (0.15, 0.1, 0.11), dark)  # mouth
    ell((0, -0.24, -0.55), (0.23, 0.15, 0.13), gold2)  # chin

    # crown above
    base = [(-0.72, 0.82), (0.72, 0.82), (0.7, 1.03), (-0.7, 1.03)]
    tips = [(-0.7, 1.0), (0.7, 1.0), (0.84, 1.55), (0.44, 1.23), (0.29, 1.42), (0.0, 1.72),
            (-0.29, 1.42), (-0.44, 1.23), (-0.84, 1.55)]
    s.prism(tips, 0.18, gold2, y=-0.26, bev=0.05)
    s.prism(base, 0.24, gold, y=-0.32, bev=0.06)
    for x, z in ((-0.84, 1.57), (0.0, 1.75), (0.84, 1.57)):
        s.ellipsoid((x, -0.2, z), (0.11, 0.11, 0.11), gold2, 16, 8)
    for x, r in ((0.0, 0.1), (-0.43, 0.075), (0.43, 0.075)):
        s.ellipsoid((x, -0.33, 0.925), (r * 1.15, 0.07, r), ruby, 24, 12)


ICONS = {
    "emblem-human": (emblem_human, {"yaw": 17, "elevation": 7}),
}
