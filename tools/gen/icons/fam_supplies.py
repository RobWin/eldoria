"""Ammunition and supplies: crossbow, crossbow bolts, war arrow, fire arrow, repair kit, bandage.

Each reads differently at 48 px from the plain `arrow` bundle: the bolts are short, fat and dark, the
war arrow is one black shaft with a broad barbed head, the fire arrow is a single arrow with a
glowing flame, the crossbow is seen from above, the repair kit is a box with a brass cog and
hammer, the bandage is cream cloth rolls with a red stripe.
"""
import math

from mathutils import Matrix, Vector

import fam_gear as g
import icon_studio as s


def _placed(fn, matrix):
    """Run a builder and move everything it created by `matrix`."""
    before = set(s.bpy.context.scene.objects)
    fn()
    for o in set(s.bpy.context.scene.objects) - before:
        o.data.transform(matrix)


def _pyramid(z0, z1, half, mat, name="point"):
    base = [(-half, -half, z0), (half, -half, z0), (half, half, z0), (-half, half, z0)]
    faces = [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4), (3, 2, 1, 0)]
    return s.obj(name, base + [(0, 0, z1)], faces, mat, smooth=False)


def _fletch(z0, z1, reach, mat, rot=0.0):
    """Flat vane plate through the shaft, in the XZ plane, then turned about Z."""
    outline = [(-reach, z0), (-reach, z0 + (z1 - z0) * 0.55), (-reach * 0.3, z1), (reach * 0.3, z1),
               (reach, z0 + (z1 - z0) * 0.55), (reach, z0)]
    o = s.prism(outline, 0.045, mat, y=-0.022, bev=0.012)
    o.data.transform(Matrix.Rotation(rot, 4, "Z"))


# ---------------------------------------------------------------- crossbow bolts

def _bolt():
    """One short, fat bolt along +Z, about 3 long: square steel point, dark shaft, leather vanes."""
    point = s.steel("bodkin", "#3a4150", "#7a8498", "#c0c8d8", rough=0.36)
    shaft = g.wood("boltshaft", "#3a2410", "#5e3c1c", "#8a5e30")
    leather = s.leather("vane", "#2c1a0c", "#5a3a1c", "#8a6030", scale=5)
    band = s.brass()
    s.tube([(0, 0, -1.45), (0, 0, 1.05)], 0.15, shaft, seg=12)
    _pyramid(1.0, 2.0, 0.24, point)
    s.lathe([(0.17, 0.95), (0.25, 1.0), (0.25, 1.12), (0.17, 1.15)], 16, band)
    s.lathe([(0, -1.62), (0.18, -1.58), (0.17, -1.4), (0, -1.38)], 14, shaft)
    _fletch(-1.5, -0.55, 0.48, leather, 0.0)
    _fletch(-1.5, -0.55, 0.48, leather, math.pi / 2)


def crossbow_bolt():
    """Two stubby bolts crossed in a V."""
    for x, ang, z in ((0.5, 14.0, 0.0), (-0.5, -14.0, 0.0)):
        _placed(_bolt, Matrix.Translation((x * 0.5, 0, z)) @ Matrix.Rotation(math.radians(ang), 4, "Y"))


# ---------------------------------------------------------------- war arrow, fire arrow

def _shaft_arrow(shaft, head, feather, feather2, thread, head_stations, r=0.1, len_f=1.0):
    s.tube([(0, 0, -2.0), (0, 0, 1.7)], r, shaft, seg=12)
    g.blade(head_stations, head)
    g.wrap(1.45, 1.66, r + 0.01, 4, thread, 0.04)
    g.wrap(-1.0, -0.85, r + 0.01, 3, thread, 0.035)
    g.wrap(-1.95, -1.8, r + 0.01, 3, thread, 0.035)
    s.lathe([(0, -2.14), (0.12, -2.11), (0.11, -1.98), (0, -1.97)], 16, thread)
    for k, mat in enumerate((feather, feather, feather2)):
        a = (0, math.pi, -math.pi / 2)[k]
        d = Vector((math.cos(a), math.sin(a), 0))

        def vane(u, v, d=d):
            z = -1.95 + 1.2 * len_f * u
            w = 0.42 * min(1.0, (1 - u) / 0.45) ** 0.8 * min(1.0, 0.55 + u * 3)
            return d * (0.07 + v * w) + Vector((0, 0, z - 0.2 * v * min(1.0, w / 0.42)))

        s.solidify(s.grid(20, 4, vane, mat), 0.05)


def war_arrow():
    """One heavy arrow: black-stained shaft, broad barbed steel head, black and grey vanes."""
    head = s.steel("warhead", "#2c323e", "#6a7488", "#b4bccd", rough=0.3)
    shaft = g.wood("warshaft", "#120c08", "#2a1c12", "#4a3322")
    black = s.cloth("blackfeather", "#08080a", "#1c1c22", "#40404c", scale=4)
    grey = s.cloth("greyfeather", "#5a5c64", "#9a9ca6", "#d0d2da", scale=4)
    thread = s.leather("warthread", "#101010", "#2a2018", "#4a3a2c", scale=6)
    # barbed leaf: widest right behind the middle, with swept-back barbs
    stations = [(1.55, 0.08, 0.08, 0.09), (1.66, 0.7, 0.7, 0.1), (1.78, 0.52, 0.52, 0.11),
                (2.15, 0.46, 0.46, 0.1), (2.55, 0.2, 0.2, 0.07), (2.95, 0.01, 0.01, 0.01)]
    _placed(lambda: _shaft_arrow(shaft, head, black, grey, thread, stations, r=0.115, len_f=1.1),
            Matrix.Translation((0, 0, -0.2)))


def _flame(z0, scale, mat, bend=0.0):
    prof = [(0.0, 0.0), (0.2, 0.08), (0.34, 0.4), (0.3, 0.8), (0.18, 1.25), (0.07, 1.65), (0.0, 1.95)]
    s.lathe([(r * scale, z0 + z * scale) for r, z in prof], 14, mat,
            warp=lambda p, a: p + Vector((bend * (p.z - z0) ** 2 * 0.25, 0, 0)))


def fire_arrow():
    """One arrow with an oil-soaked rag head wrapped in flame, glowing orange."""
    steel = s.steel("firehead", "#3a4150", "#808a9e", "#c8d0e0", rough=0.3)
    shaft = g.wood("fireshaft", "#77491c", "#b8803c", "#e2b06a")
    red = s.cloth("firered", "#66100c", "#b8281c", "#e8583c", scale=4)
    cream = s.cloth("firecream", "#a89570", "#e0d0a8", "#fff2d0", scale=4)
    thread = s.leather("firethread", "#3a2010", "#6a3e1e", "#9a6434", scale=6)
    rag = s.cloth("rag", "#0c0806", "#2a1a10", "#5a3a22", scale=5)
    ember = s.painted("ember", [(0.3, "#d01800"), (0.5, "#ff4a00"), (0.7, "#ff8a10")], scale=1.5, rough=0.4,
                      emission=0.12, ao=0.0, edge=0.0, bump=0.0)
    core = s.painted("flamecore", [(0.3, "#ff8a00"), (0.5, "#ffb81c"), (0.7, "#ffe060")], scale=1.5, rough=0.4,
                     emission=0.2, ao=0.0, edge=0.0, bump=0.0)
    stations = [(1.62, 0.06, 0.06, 0.07), (1.72, 0.28, 0.28, 0.08), (1.95, 0.16, 0.16, 0.07),
                (2.25, 0.008, 0.008, 0.008)]

    def build():
        _shaft_arrow(shaft, steel, red, cream, thread, stations)
        s.ellipsoid((0, 0, 1.55), (0.3, 0.3, 0.42), rag, 16, 10)
        _flame(1.4, 1.3, ember, 0.0)
        _flame(1.55, 0.85, core, 0.0)
        _flame(1.4, 0.95, ember, 1.6)
        _flame(1.4, 0.85, ember, -1.6)

    _placed(build, Matrix.Translation((0, 0, -0.5)))


# ---------------------------------------------------------------- crossbow

def hunting_crossbow():
    """Plan view of a hunting crossbow, bolt on the rail: wooden stock, yew prod, string, steel stirrup."""
    stock = g.wood("xbstock", "#3a200c", "#6e4220", "#a86e36", rough=0.5)
    prod = g.wood("xbprod", "#4a2a10", "#8a5424", "#c48a44", rough=0.45)
    iron = s.steel("xbiron", "#3e4756", "#7f8ba0", "#c0c9da", rough=0.34)
    cord = s.flat("xbstring", "#efe6cc", rough=0.6)
    leather = s.leather("xbwrap", "#142018", "#2c4430", "#4c6c4c", scale=4)
    shaft = g.wood("xbbolt", "#3a2410", "#5e3c1c", "#8a5e30")
    nrm = lambda p: (0, 1, 0)  # flat towards the camera (-Y), seen from above
    # stock: butt at the bottom, fore-end with the stirrup at the top
    spine = s.catmull([(0, 0, -2.3), (0, 0, -1.0), (0, 0, 0.6), (0, 0, 1.6)], 10)
    s.tube(spine, 0.34, stock, seg=16, flat_z=0.62, normal=nrm,
           taper=lambda t: 1.0 + 0.7 * (1 - t) ** 3 - 0.18 * t)
    s.tube([(0, -0.16, -0.9), (0, -0.16, 1.5)], 0.13, prod, seg=10)  # raised bolt rail
    s.tube([(0, -0.2, -0.35), (0, -0.2, 0.35)], 0.17, leather, seg=10)
    # prod: two limbs sweeping forward from the stock
    for sgn in (-1, 1):
        limb = s.catmull([(0, 0, 1.2), (sgn * 0.8, 0, 1.12), (sgn * 1.55, 0, 1.3), (sgn * 2.1, 0, 1.85)], 12)
        s.tube(limb, 0.26, prod, seg=14, flat_z=0.55, normal=nrm, taper=lambda t: 1.0 - 0.55 * t)
        s.ellipsoid((sgn * 2.1, 0, 1.88), (0.14, 0.12, 0.16), iron, 14, 8)
    s.tube([(-0.35, -0.02, 1.0), (0.35, -0.02, 1.0)], 0.3, iron, seg=12, flat_z=0.7, normal=nrm)
    s.tube([(-2.1, -0.06, 1.88), (0.0, -0.1, 0.02), (2.1, -0.06, 1.88)], 0.045, cord, seg=8)
    # stirrup ring in front of the prod
    ring = [(0.34 * math.cos(2 * math.pi * k / 24), -0.04, 2.0 + 0.4 * math.sin(2 * math.pi * k / 24))
            for k in range(24)]
    s.tube(ring, 0.06, iron, seg=8, closed=True)
    # bolt resting on the rail, point towards the front
    s.tube([(0, -0.34, 0.0), (0, -0.34, 1.7)], 0.075, shaft, seg=10)
    _placed(lambda: _pyramid(0.0, 0.5, 0.1, iron), Matrix.Translation((0, -0.34, 1.7)))


# ---------------------------------------------------------------- repair kit

def _cog(r_in, r_out, teeth, mat, depth, y):
    """Cog outline in the XZ plane, `depth` along +Y from y."""
    step = 2 * math.pi / teeth
    outline = []
    for i in range(teeth):
        for frac, r in ((0.0, r_in), (0.1, r_out), (0.45, r_out), (0.55, r_in)):
            a = (i + frac) * step
            outline.append((r * math.cos(a), r * math.sin(a)))
    return s.prism(outline, depth, mat, y=y, bev=0.03)


def repair_kit():
    """Wood toolbox with brass straps and a cog on the lid, a steel hammer leaning across the front."""
    plank = [g.wood(f"box{i}", "#40240c", "#704214", "#a8702c") for i in range(3)]
    brass = s.brass()
    iron = s.steel("kitiron", "#3e4756", "#7f8ba0", "#c0c9da", rough=0.34)
    leather = s.leather("kithandle", "#2a1608", "#5a3416", "#8a5628", scale=4)
    haft = g.wood("hammerhaft", "#6a3c14", "#a8702c", "#dca458")
    width, height, depth = 3.0, 1.9, 1.6
    n = 3
    for i in range(n):
        z0 = -height / 2 + height * i / n + 0.012
        z1 = -height / 2 + height * (i + 1) / n - 0.012
        s.prism([(-width / 2, z0), (width / 2, z0), (width / 2, z1), (-width / 2, z1)], depth, plank[i], y=0.0,
                bev=0.05)
    for x in (-1.0, 1.0):
        s.prism([(x - 0.17, -height / 2 - 0.03), (x + 0.17, -height / 2 - 0.03), (x + 0.17, height / 2 + 0.03),
                 (x - 0.17, height / 2 + 0.03)], depth + 0.08, brass, y=-0.04, bev=0.04)
    # cog on the front
    _cog(0.5, 0.74, 10, iron, 0.1, -0.12)
    s.ellipsoid((0, -0.13, 0), (0.24, 0.07, 0.24), brass, 16, 8)
    # leather carrying handle on top
    s.tube(s.catmull([(-0.6, depth / 2, height / 2 + 0.02), (-0.4, depth / 2, height / 2 + 0.45),
                      (0.4, depth / 2, height / 2 + 0.45), (0.6, depth / 2, height / 2 + 0.02)], 8), 0.07,
           leather, seg=8)

    def hammer():
        s.tube([(0, 0, -1.25), (0, 0, 1.0)], 0.12, haft, seg=12)
        s.tube([(0, 0, -1.25), (0, 0, -0.55)], 0.15, leather, seg=12)
        s.prism([(-0.55, 0.8), (0.55, 0.8), (0.55, 1.3), (-0.55, 1.3)], 0.5, iron, y=-0.25, bev=0.07)
        s.prism([(-0.7, 0.85), (-0.55, 0.85), (-0.55, 1.25), (-0.7, 1.25)], 0.5, iron, y=-0.25, bev=0.05)

    _placed(hammer, Matrix.Translation((0.95, -1.05, -0.35)) @ Matrix.Rotation(math.radians(-38), 4, "Y")
            @ Matrix.Translation((0, 0, 0)))
    # nails scattered on the lid are too small at 48 px; a coil of wire instead
    s.tube([(-1.2 + 0.28 * math.cos(2 * math.pi * 3 * i / 60), -0.2 - 0.0, -0.75 + 0.28 * math.sin(2 * math.pi * 3 * i / 60) + 0.0)
            for i in range(61)], 0.035, iron, seg=6)


# ---------------------------------------------------------------- bandage

def _roll(cloth, red, axis_len=1.1, r=0.9):
    """Cloth roll along +Z with layered end faces and a red band, centred on the origin."""
    h = axis_len / 2
    prof = [(0.0, -h)]
    # stepped, spiral-looking end faces
    k = 8
    for i in range(k):
        rr = 0.12 + (r - 0.12) * i / (k - 1)
        prof += [(rr, -h + 0.03 * (i % 2)), (rr + 0.045, -h)] if i else []
    prof += [(r, -h + 0.02), (r + 0.02, -h + 0.1), (r + 0.03, 0.0), (r + 0.02, h - 0.1), (r, h - 0.02)]
    for i in range(k - 1, -1, -1):
        rr = 0.12 + (r - 0.12) * i / (k - 1)
        prof += [(rr + 0.045, h), (rr, h - 0.03 * (i % 2))] if i else []
    prof += [(0.0, h)]
    s.lathe(prof, 36, cloth)
    s.lathe([(r + 0.03, -0.17), (r + 0.075, -0.15), (r + 0.075, 0.15), (r + 0.03, 0.17)], 36, red)


def bandage():
    """Two rolls of cream linen with a red stripe: one standing, one lying, a loose tail unrolled."""
    cloth = s.cloth("linen", "#a89a7c", "#ece0c4", "#fffaec", scale=14)
    red = s.cloth("redband", "#5e0e0c", "#b82a24", "#e85a48", scale=8)
    _placed(lambda: _roll(cloth, red, 1.35, 0.95), Matrix.Translation((-0.55, 0.35, 0.6)))
    lying = Matrix.Translation((0.85, -0.55, -0.1)) @ Matrix.Rotation(math.radians(90), 4, "Y") \
        @ Matrix.Rotation(math.radians(20), 4, "X")
    _placed(lambda: _roll(cloth, red, 1.2, 0.72), lying)
    # loose tail from the lying roll across the front, with a red stripe down the middle
    def tail(u, v):
        x = 0.85 - 1.9 * u
        y = -1.3 - 0.4 * math.sin(u * 3.0) - 0.25 * u
        z = -0.72 + 0.1 * math.sin(u * 6.0 + 1.0) * (1 - u) + 0.04 * u
        return Vector((x, y + (v - 0.5) * 0.15 * math.sin(u * 3.0), z + (v - 0.5) * 0.9 * (0.4 + 0.6 * u)))

    s.solidify(s.grid(24, 6, tail, cloth), 0.03)
    s.solidify(s.grid(24, 2, lambda u, v: tail(u, 0.38 + 0.24 * v) + Vector((0, -0.012, 0)), red), 0.03)


ICONS = {
    "crossbow-bolt": (crossbow_bolt, {"yaw": 8, "elevation": 10, "roll": 38}),
    "war-arrow": (war_arrow, {"yaw": 8, "elevation": 10, "roll": 42}),
    "fire-arrow": (fire_arrow, {"yaw": 8, "elevation": 10, "roll": 42}),
    "hunting-crossbow": (hunting_crossbow, {"yaw": 0, "elevation": 38, "roll": 38}),
    "repair-kit": (repair_kit, {"yaw": 22, "elevation": 18, "roll": 0}),
    "bandage": (bandage, {"yaw": 14, "elevation": 34, "roll": -6}),
}
