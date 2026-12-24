"""Elf, dwarf, orc and neutral emblems (original heraldry, no text)."""
import math

from mathutils import Matrix, Vector

import icon_studio as s


def _sym(right):
    """Mirror a top-centre to bottom-centre right half into a closed XZ outline."""
    return list(right) + [(-x, z) for x, z in right[-2:0:-1]]


def _scaled(outline, k, cz=0.0):
    return [(x * k, (z - cz) * k + cz) for x, z in outline]


def _smooth(outline, steps=6):
    return [(p.x, p.z) for p in s.catmull([(x, 0, z) for x, z in outline], steps, closed=True)]


def _line(points, radius, mat, y, taper=None, seg=10):
    s.tube([(x, y, z) for x, z in points], radius, mat, seg=seg, taper=taper)


def _leaf(base, tip, width, mat, vein, y):
    """Flat pointed leaf with a raised midrib."""
    b, t = Vector((base[0], 0, base[1])), Vector((tip[0], 0, tip[1]))
    d = t - b
    side = Vector((-d.z, 0, d.x)).normalized()
    right = [b + d * u + side * (width * math.sin(math.pi * u ** 0.8)) for u in [i / 10 for i in range(11)]]
    left = [b + d * u - side * (width * math.sin(math.pi * u ** 0.8)) for u in [i / 10 for i in range(11)]]
    pts = right + left[-2:0:-1]
    s.prism([(p.x, p.z) for p in pts], 0.12, mat, y=y, bev=0.045)
    s.tube([b + d * (i / 8 * 0.86) + Vector((0, y - 0.02, 0)) for i in range(9)], 0.035, vein,
           taper=lambda u: 1 - 0.7 * u)


def emblem_elf():
    """Silver-green leaf shield with gold veins, a teal heart stone and a crest of leaves."""
    silver = s.steel("silver", "#76848a", "#b4c4c4", "#e6f2ee", rough=0.28)
    green = s.painted("elfgreen", [(0.3, "#123c2c"), (0.5, "#27694a"), (0.72, "#5ea679")], scale=1.2, rough=0.36,
                      metal=0.35, edge=0.6, coat=0.3)
    sage = s.painted("sage", [(0.3, "#4f7d62"), (0.5, "#8fb999"), (0.72, "#cde8cc")], scale=2, rough=0.34,
                     metal=0.55, edge=0.7)
    gold = s.brass("elfgold", rough=0.27)
    teal = s.painted("teal", [(0.3, "#04877f"), (0.7, "#2ff0d8")], rough=0.08, emission=1.3, coat=1.0, edge=0.0)

    body = _smooth(_sym([(0, 2.0), (0.62, 1.55), (1.32, 0.95), (1.55, 0.05), (1.22, -0.95), (0.55, -1.7),
                         (0, -2.25)]))
    s.prism(body, 0.32, silver, bev=0.1)
    s.prism(_scaled(body, 0.85), 0.12, green, y=-0.07, bev=0.05)
    s.tube([(x, -0.09, z) for x, z in _scaled(body, 0.85)], 0.05, gold, closed=True)

    _line([(0, -2.0), (0, -0.6), (0, 0.6), (0, 1.62)], 0.065, gold, -0.13, taper=lambda t: 1 - 0.6 * t)
    for sgn in (-1, 1):
        for z0, x1, z1 in ((-1.35, 0.7, -0.95), (-0.7, 1.08, -0.15), (0.05, 1.12, 0.62), (0.75, 0.72, 1.18)):
            pts = s.catmull([(0, 0, z0), (sgn * x1 * 0.55, 0, z0 + (z1 - z0) * 0.3), (sgn * x1, 0, z1)], 8)
            _line([(p.x, p.z) for p in pts], 0.043, gold, -0.12, taper=lambda t: 1 - 0.75 * t)
    # heart stone in a silver setting
    s.ellipsoid((0, -0.14, 0.05), (0.52, 0.16, 0.66), gold)
    s.ellipsoid((0, -0.27, 0.05), (0.39, 0.17, 0.52), teal, 40, 20)
    s.ellipsoid((-0.12, -0.43, 0.25), (0.08, 0.04, 0.13), s.flat("glint", "#eafffb", emission=2.0))
    # crest leaves
    for tip, w, y in (((0, 2.95), 0.3, -0.18), ((-0.85, 2.55), 0.25, -0.1), ((0.85, 2.55), 0.25, -0.1),
                      ((-1.45, 1.9), 0.2, -0.04), ((1.45, 1.9), 0.2, -0.04)):
        _leaf((tip[0] * 0.12, 1.55), tip, w, sage, gold, y)
    s.ellipsoid((0, -0.3, 1.66), (0.17, 0.11, 0.17), teal)


def _octagon(r, sz=1.08):
    return [(r * math.cos(math.radians(22.5 + 45 * i)), sz * r * math.sin(math.radians(22.5 + 45 * i)))
            for i in range(8)]


def emblem_dwarf():
    """Octagonal iron and copper shield with a mountain and glowing amber runes."""
    iron = s.steel("iron", "#24282f", "#444a55", "#6c7481", rough=0.45)
    bright = s.steel("peak", "#77808d", "#aab3bf", "#dfe5ee", rough=0.32)
    copper = s.painted("copper", [(0.3, "#6e2a10"), (0.5, "#b8572a"), (0.72, "#ec9258")], scale=1.8, rough=0.33,
                       metal=0.95, edge=0.8, edge_col="#ffd0a8", ao=0.7)
    amber = s.flat("amber", "#ff8400", emission=1.3)

    s.prism(_octagon(2.05), 0.36, copper, bev=0.12)
    s.prism(_octagon(1.72), 0.14, iron, y=-0.08, bev=0.06)
    for x, z in _octagon(1.89):
        s.ellipsoid((x, -0.04, z), (0.14, 0.11, 0.14), bright, 20, 10)
    s.tube([(x, -0.09, z) for x, z in _octagon(1.1)], 0.055, copper, closed=True)

    # mountain: copper side peak behind, steel main peak with snow
    s.prism([(-1.0, -0.62), (-0.48, 0.3), (0.05, -0.62)], 0.12, copper, y=-0.18, bev=0.035)
    s.prism([(0.05, -0.62), (0.55, 0.18), (1.0, -0.62)], 0.12, copper, y=-0.18, bev=0.035)
    s.prism([(-0.72, -0.66), (0.0, 0.86), (0.72, -0.66)], 0.16, bright, y=-0.28, bev=0.045)
    s.prism([(0.0, 0.84), (0.72, -0.64), (0.14, -0.64), (0.22, -0.1)], 0.04, iron, y=-0.31, bev=0.012)
    snow = s.painted("snow", [(0.3, "#c9d4e4"), (0.7, "#ffffff")], rough=0.45, emission=0.15)
    s.prism([(0.0, 0.89), (0.3, 0.26), (0.13, 0.38), (0.0, 0.18), (-0.14, 0.4), (-0.3, 0.25)], 0.06, snow,
            y=-0.36, bev=0.018)
    s.prism([(-1.05, -0.86), (1.05, -0.86), (0.95, -0.62), (-0.95, -0.62)], 0.18, copper, y=-0.26, bev=0.045)

    # angular runes on the eight band segments
    glyphs = (
        [[(0, -1), (0, 1)], [(0, 1), (0.7, 0.45), (0, -0.05)]],
        [[(-0.5, -1), (-0.5, 1), (0.5, 0.3), (0.5, -1)]],
        [[(-0.5, -0.75), (0.5, -0.75), (0.5, 0.75), (-0.5, 0.75), (-0.5, -0.75)], [(-0.5, 0), (0.5, 0)]],
        [[(-0.5, -1), (0.5, 0.1), (-0.5, 1), (-0.5, -1)]],
    )
    for i in range(8):
        a = math.radians(45 * i + 90)
        cx, cz = 1.41 * math.cos(a), 1.41 * 1.08 * math.sin(a)
        for stroke in glyphs[i % 4]:
            _line([(cx + 0.19 * u, cz + 0.21 * v) for u, v in stroke], 0.045, amber, -0.11, seg=8)


def emblem_orc():
    """Jagged rusty shield, red war paint and a tusked skull."""
    rust = s.painted("rust", [(0.34, "#3a1a0c"), (0.5, "#7b3d1a"), (0.66, "#a5622e")], scale=3.2, rough=0.7,
                     metal=0.55, edge=0.9, edge_col="#d8a070", bump=0.9, bump_scale=9)
    iron = s.painted("blackiron", [(0.34, "#201c1a"), (0.5, "#3b342f"), (0.66, "#66483a")], scale=2.4, rough=0.55,
                     metal=0.7, edge=0.8, edge_col="#a89484", bump=0.8, bump_scale=10)
    red = s.painted("warpaint", [(0.34, "#6e0a06"), (0.5, "#b3190e"), (0.68, "#de3a1c")], scale=2.6, rough=0.75,
                    bump=0.5)
    bone = s.painted("bone", [(0.3, "#a8946a"), (0.5, "#d9c89c"), (0.72, "#f6ecc8")], scale=2.6, rough=0.55,
                     edge=0.5, ao=0.7)
    dark = s.flat("socket", "#120806", rough=0.8)
    eye = s.flat("eyeglow", "#ff4210", emission=2.0)

    outline = _sym([(0, 1.6), (0.42, 2.12), (0.66, 1.62), (1.2, 1.78), (1.92, 2.28), (1.66, 1.35), (1.86, 0.78),
                    (1.48, 0.55), (1.8, -0.22), (1.3, -0.4), (1.34, -1.12), (0.82, -1.12), (0.6, -1.72),
                    (0.3, -1.6), (0, -2.35)])
    s.prism(outline, 0.34, rust, bev=0.07)
    s.prism(_scaled(outline, 0.8, -0.1), 0.12, iron, y=-0.07, bev=0.04)
    for i, (x, z) in enumerate(_scaled(outline, 0.9, -0.1)):
        if i % 2 == 0:
            s.lathe([(0.11, 0), (0.07, 0.1), (0, 0.22)], 12, iron).matrix_world = (
                Matrix.Translation((x, -0.05, z)) @ Matrix.Rotation(math.pi / 2, 4, "X"))
    # war paint: three ragged claw slashes
    for dx, k in ((-0.62, 0.82), (0.0, 1.0), (0.62, 0.86)):
        s.prism([(dx + 0.62 * k, 1.5 * k), (dx + 0.82 * k, 1.28 * k), (dx - 0.2, -0.35),
                 (dx - 0.75 * k, -1.35 * k), (dx - 0.24, -0.12)], 0.05, red, y=-0.11, bev=0.012)

    # skull
    s.ellipsoid((0, -0.3, 0.38), (0.86, 0.46, 0.76), bone, 40, 20)
    for sgn in (-1, 1):
        s.ellipsoid((sgn * 0.55, -0.42, -0.08), (0.3, 0.25, 0.24), bone)  # cheek
        s.ellipsoid((sgn * 0.34, -0.72, 0.21), (0.26, 0.09, 0.2), dark, rot=Matrix.Rotation(sgn * 0.38, 3, "Y"))
        s.ellipsoid((sgn * 0.33, -0.81, 0.18), (0.08, 0.04, 0.065), eye)
        _line([(sgn * 0.05, 0.34), (sgn * 0.36, 0.5), (sgn * 0.7, 0.52)], 0.11, bone, -0.73,
              taper=lambda t: 1 - 0.45 * t)
    s.prism([(0, 0.1), (0.15, -0.22), (0, -0.15), (-0.15, -0.22)], 0.1, dark, y=-0.8, bev=0.02)
    # jaw and teeth
    s.ellipsoid((0, -0.35, -0.78), (0.66, 0.36, 0.3), bone)
    s.ellipsoid((0, -0.67, -0.5), (0.48, 0.09, 0.15), dark)
    for x in (-0.3, -0.1, 0.1, 0.3):
        s.prism([(x - 0.085, -0.34), (x + 0.085, -0.34), (x + 0.05, -0.52), (x - 0.05, -0.52)], 0.1, bone,
                y=-0.8, bev=0.025)
    for sgn in (-1, 1):
        pts = s.catmull([(sgn * 0.4, -0.66, -0.74), (sgn * 0.78, -0.84, -0.62), (sgn * 1.02, -0.88, -0.2),
                         (sgn * 1.0, -0.86, 0.28)], 10)
        s.tube(pts, 0.19, bone, seg=14, taper=lambda t: max(0.05, 1 - t))


def _disc(r, n=48):
    return [(r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def emblem_neutral():
    """Round stone and wood crest, quartered: crown, leaf, mountain and tusks of the four peoples."""
    stone = s.painted("stone", [(0.34, "#565652"), (0.5, "#8b8a82"), (0.66, "#b9b6a8")], scale=3.0, rough=0.82,
                      edge=0.8, bump=1.0, bump_scale=8)
    wood = s.painted("plank", [(0.36, "#3b220f"), (0.5, "#6e4421"), (0.66, "#98662f")], scale=2.4,
                     stretch=(2.2, 1.0, 0.22), rough=0.65, bump=0.8, bump_scale=9)
    iron = s.steel("band", "#2c2f35", "#525862", "#7e8692", rough=0.45)
    gold = s.brass("ngold", rough=0.28)
    green = s.painted("nleaf", [(0.3, "#2c7a3a"), (0.5, "#5cb45a"), (0.72, "#b4e68a")], scale=2.5, rough=0.4,
                      emission=0.12)
    copper = s.painted("ncopper", [(0.3, "#8a3816"), (0.5, "#cc6a32"), (0.72, "#f6a566")], scale=2, rough=0.33,
                       metal=0.85, edge=0.8)
    bone = s.painted("nbone", [(0.3, "#bba97c"), (0.5, "#e2d3a8"), (0.72, "#fbf3d4")], scale=2.6, rough=0.5)
    red = s.painted("nred", [(0.3, "#8c100a"), (0.7, "#cc2c18")], rough=0.6, emission=0.12)

    s.prism(_disc(1.75), 0.24, wood, bev=0.06)
    for x in (-1.0, -0.34, 0.34, 1.0):
        h = math.sqrt(1.7 ** 2 - x * x)
        _line([(x, -h), (x, h)], 0.028, s.flat("gap", "#1c0f06"), -0.005, seg=6)
    for i in range(12):
        a0, a1 = math.radians(30 * i + 1.6), math.radians(30 * i + 28.4)
        arc = [a0 + (a1 - a0) * k / 6 for k in range(7)]
        block = [(2.18 * math.cos(a), 2.18 * math.sin(a)) for a in arc]
        block += [(1.66 * math.cos(a), 1.66 * math.sin(a)) for a in arc[::-1]]
        s.prism(block, 0.34 + 0.05 * (i % 2), stone, y=-0.1 - 0.05 * (i % 2), bev=0.09)
    for pts in ([(0, -1.7), (0, 1.7)], [(-1.7, 0), (1.7, 0)]):
        _line(pts, 0.085, iron, -0.05)
    s.ellipsoid((0, -0.14, 0), (0.27, 0.18, 0.27), iron)
    s.ellipsoid((0, -0.3, 0), (0.14, 0.09, 0.14), gold)

    q = 0.76
    # top left: human crown
    x, z = -q, q
    s.prism([(x - 0.52, z - 0.34), (x + 0.52, z - 0.34), (x + 0.62, z + 0.38), (x + 0.28, z + 0.08),
             (x, z + 0.52), (x - 0.28, z + 0.08), (x - 0.62, z + 0.38)], 0.16, gold, y=-0.17, bev=0.045)
    for dx, dz in ((-0.62, 0.42), (0, 0.56), (0.62, 0.42)):
        s.ellipsoid((x + dx, -0.14, z + dz), (0.09, 0.08, 0.09), gold, 16, 8)
    s.ellipsoid((x, -0.19, z - 0.18), (0.11, 0.06, 0.09), red)
    # top right: elven leaf
    _leaf((q - 0.42, q - 0.45), (q + 0.42, q + 0.55), 0.33, green, gold, -0.17)
    # bottom left: dwarven mountain
    x, z = -q, -q
    s.prism([(x - 0.6, z - 0.38), (x - 0.18, z + 0.42), (x + 0.04, z + 0.06), (x + 0.24, z + 0.3),
             (x + 0.6, z - 0.38)], 0.16, copper, y=-0.17, bev=0.045)
    s.prism([(x - 0.18, z + 0.44), (x - 0.04, z + 0.17), (x - 0.18, z + 0.24), (x - 0.32, z + 0.17)], 0.04,
            bone, y=-0.21, bev=0.012)
    # bottom right: orc tusks
    x, z = q, -q
    for sgn in (-1, 1):
        pts = s.catmull([(x + sgn * 0.1, -0.16, z - 0.34), (x + sgn * 0.42, -0.2, z - 0.12),
                         (x + sgn * 0.44, -0.2, z + 0.44)], 10)
        s.tube(pts, 0.17, bone, taper=lambda t: max(0.08, 1 - t))
    _line([(x - 0.34, z - 0.36), (x + 0.34, z - 0.36)], 0.13, red, -0.16)


ICONS = {
    "emblem-elf": (emblem_elf, {"yaw": 16, "elevation": 7}),
    "emblem-dwarf": (emblem_dwarf, {"yaw": 16, "elevation": 7}),
    "emblem-orc": (emblem_orc, {"yaw": 14, "elevation": 7}),
    "emblem-neutral": (emblem_neutral, {"yaw": 14, "elevation": 7}),
}
