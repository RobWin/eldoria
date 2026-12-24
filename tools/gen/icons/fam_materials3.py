"""Organic materials: glowfern, elderwood, moonpetal, glowcap, boar hide, spider silk, rat tail, slime."""
import math
import random

from mathutils import Matrix, Vector

import icon_studio as s

FRONT = Vector((0, -1, 0))


def _blade(base, tip, width, mat, cup=0.18, bend=0.25, thick=0.06, power=0.8, nu=12, nv=18):
    """Leaf or petal from base to tip, facing the viewer; cupped across and bent along its length."""
    base, tip = Vector(base), Vector(tip)
    d = tip - base
    side = d.cross(FRONT).normalized()

    def fn(u, v):
        x = u * 2 - 1
        w = width * max(0.04, math.sin(math.pi * min(0.985, v * 0.93 + 0.05)) ** power)
        return base + d * v + side * (x * w) + FRONT * (cup * (x * x - 0.5) + bend * math.sin(math.pi * v * 0.9))

    s.solidify(s.grid(nu, nv, fn, mat), thick, offset=0)
    return fn


def _glow(name, deep, mid, bright, emission, scale=2.0, rough=0.4):
    return s.painted(name, [(0.33, deep), (0.5, mid), (0.68, bright)], scale=scale, rough=rough, edge=0.6,
                     bump=0.15, emission=emission, ao=0.6)


def herb():
    """Glowfern: three fronds with curled tips and glowing spore dots, tied with twine."""
    leaf = _glow("fern", "#0c5a30", "#22a850", "#8cf08a", 0.25, scale=1.5)
    leaf2 = _glow("fern2", "#084430", "#128052", "#48c884", 0.18, scale=1.5)
    stem = _glow("stem", "#1c5a18", "#4a9a2a", "#a8e058", 0.15)
    dot = _glow("spore", "#90ff90", "#d0ffb0", "#f8ffe0", 1.6)
    twine = s.leather("twine", "#6a4a20", "#b08a48", "#e4c684", scale=8)

    def frond(ctrl, curl_dir, width, mat, y):
        path = s.catmull([(x, y, z) for x, z in ctrl], 24)
        end = path[-1]
        d = (path[-1] - path[-2]).normalized()
        ang = math.atan2(d.z, d.x)
        p = end.copy()
        for i in range(34):
            ang += curl_dir * (0.11 + i * 0.006)
            p = p + Vector((math.cos(ang), 0, math.sin(ang))) * 0.075 * (1 - i / 45)
            path.append(p.copy())
        n = len(path)
        s.tube(path, 0.11, stem, taper=lambda t: 1.0 - 0.45 * t)
        for k in range(8, n - 22, 6):
            t = k / (n - 1)
            dd = (path[k + 1] - path[k - 1]).normalized()
            side = dd.cross(FRONT).normalized()
            size = width * (1.0 - 0.6 * t) * min(1.0, 0.55 + t * 3)
            for sg in (-1, 1):
                base = path[k]
                _blade(base, base + (side * sg + dd * 0.55).normalized() * size, size * 0.27, mat, cup=0.08,
                       bend=0.1, thick=0.05, nu=6, nv=10)
        s.ellipsoid(p + FRONT * 0.1, (0.15, 0.15, 0.15), dot, 14, 8)

    frond([(0, -1.6), (-0.35, -0.5), (-0.95, 0.35), (-1.45, 0.75)], 1, 1.05, leaf2, 0.2)
    frond([(0, -1.6), (0.45, -0.6), (1.05, 0.05), (1.6, 0.25)], -1, 0.95, leaf2, 0.35)
    frond([(0, -1.6), (-0.05, -0.3), (0.05, 0.85), (0.35, 1.65)], -1, 1.2, leaf, -0.1)
    for z in (-1.38, -1.25, -1.12):
        ring = [(0.25 * math.cos(a), 0.05 + 0.3 * math.sin(a), z) for a in [2 * math.pi * i / 20 for i in range(20)]]
        s.tube(ring, 0.07, twine, closed=True)
    for x, z in ((-1.55, -0.35), (1.25, 1.15), (-0.85, 1.65), (1.65, -0.55)):
        s.ellipsoid((x, -0.1, z), (0.075,) * 3, dot, 10, 6)


def elderwood():
    """One ancient twisted bough, violet-grey bark with glowing veins and glowing growth rings."""
    def veins(g, col, vec):
        n = g.noise(vec, 1.1, detail=1.0)
        fac = g.ramp(n, [(0.48, (0, 0, 0, 1)), (0.5, (1, 1, 1, 1)), (0.52, (0, 0, 0, 1))])
        return g.mix(fac, col, s.lin("#b48cff"))

    bark = s.painted("elderbark", [(0.36, "#160e1c"), (0.5, "#33223e"), (0.66, "#64486c")], scale=2.6,
                     stretch=(1.4, 1.4, 0.4), rough=0.7, edge=0.9, edge_col="#c8b4f0", bump=1.0, bump_scale=9,
                     extra=veins, emission=0.3, spec=0.3)

    def rings(g, col, vec):
        sep = g.node("ShaderNodeSeparateXYZ")
        g.link(g.coords(), sep.inputs[0])
        x, y = sep.outputs[0], sep.outputs[1]
        r = g.math("SQRT", g.math("ADD", g.math("MULTIPLY", x, x), g.math("MULTIPLY", y, y)))
        r = g.math("ADD", r, g.math("MULTIPLY", g.noise(vec, 3.0), 0.16))
        wave = g.math("FRACT", g.math("MULTIPLY", r, 3.8))
        return g.mix(g.ramp(wave, [(0.45, (0, 0, 0, 1)), (0.7, (1, 1, 1, 1)), (0.95, (0, 0, 0, 1))]),
                     col, s.lin("#4a1c90"))

    end = s.painted("elderend", [(0.3, "#806098"), (0.5, "#a888c4"), (0.7, "#ccb0e4")], scale=2.5, rough=0.6,
                    edge=0.3, extra=rings, emission=0.15, ao=0.4)
    crystal = _glow("eldercrystal", "#5a20c0", "#9a5cff", "#e0c8ff", 0.6, rough=0.1)

    def radius(th, z):
        twist = th * 4 + z * 2.4
        flare = 0.42 * max(0.0, -z - 0.6) ** 1.6
        return 0.82 + 0.13 * math.sin(twist) + 0.09 * s.fbm((math.cos(th) * 2, math.sin(th) * 2, z), 1.4) + flare * (
            0.6 + 0.4 * math.sin(th * 3))

    def bend(z):
        return Vector((0.2 * math.sin(z * 1.7), 0, 0))

    def side(u, v):
        th, z = 2 * math.pi * u, -1.6 + 3.2 * v
        r = radius(th, z)
        return bend(z) + Vector((r * math.cos(th), r * math.sin(th), z))

    s.grid(96, 56, side, bark, closed_u=True)

    def cap(u, v):
        th = 2 * math.pi * u
        r = radius(th, 1.6) * v
        return Vector((r * math.cos(th), r * math.sin(th), 0.05 * (1 - v ** 6)))

    s.grid(96, 12, cap, end, closed_u=True).location = tuple(bend(1.6) + Vector((0, 0, 1.6)))
    lip = [side(i / 80, 1.0) for i in range(80)]
    s.tube(lip, 0.11, bark, closed=True)
    for pts, r in (([(-0.5, -0.2, -0.15), (-1.25, -0.3, 0.25), (-1.55, -0.3, 1.05)], 0.34),
                   ([(0.5, -0.3, -0.75), (1.2, -0.45, -0.55), (1.5, -0.5, 0.05)], 0.27)):
        s.tube(s.catmull(pts, 14), r, bark, seg=16, taper=lambda t: 1 - 0.55 * t)
        tip = Vector(pts[-1])
        sg = 1 if tip.x > 0 else -1
        for dx, dz, rr in ((0.05 * sg, 0.75, 0.19), (0.45 * sg, 0.45, 0.14), (-0.25 * sg, 0.45, 0.12)):
            end_pt = tip + Vector((dx, -0.1, dz))
            s.tube([tip, tip.lerp(end_pt, 0.72), end_pt], rr, crystal, seg=6,
                   taper=lambda t: 1.0 if t < 0.9 else 0.05).data.polygons.foreach_set("use_smooth", [False] * 14)


def moonpetal():
    """A wide pale lavender moon flower with pointed petals and a golden centre on a leafy stem."""
    outer = _glow("petalout", "#6a48c0", "#9c7cec", "#cdb6ff", 0.2, scale=1.2)
    inner = _glow("petalin", "#a890e8", "#d8ccff", "#fbf8ff", 0.3, scale=1.4)
    gold = _glow("pollen", "#d08a10", "#ffc830", "#fff090", 0.55, scale=6)
    green = s.painted("stemleaf", [(0.3, "#123c38"), (0.5, "#24705c"), (0.7, "#58ac84")], scale=2, rough=0.55,
                      edge=0.5, bump=0.3)
    c = Vector((0, 0, 0.45))

    for i in range(6):
        a = math.pi / 2 + 2 * math.pi * i / 6
        d = Vector((math.cos(a), 0, math.sin(a)))
        _blade(c + Vector((0, 0.15, 0)), c + d * 1.85 + Vector((0, -0.2, 0)), 0.6, outer, cup=-0.3, bend=-0.05,
               power=0.75)
        s.tube([c + d * 0.3 + FRONT * 0.02, c + d * 1.45 + FRONT * 0.12], 0.028, inner, seg=6)
    for i in range(6):
        a = math.pi / 2 + 2 * math.pi * (i + 0.5) / 6
        d = Vector((math.cos(a), 0, math.sin(a)))
        _blade(c + Vector((0, -0.12, 0)), c + d * 1.05 + Vector((0, -0.6, 0)), 0.36, inner, cup=-0.22, bend=0.05)
    s.ellipsoid(c + Vector((0, -0.35, 0)), (0.4, 0.26, 0.4), gold)
    rng = random.Random(3)
    for i in range(14):
        a = 2 * math.pi * i / 14
        r = rng.uniform(0.42, 0.56)
        tip = c + Vector((r * math.cos(a), -0.8, r * math.sin(a)))
        s.tube([c + Vector((0, -0.3, 0)), tip], 0.025, gold, seg=6)
        s.ellipsoid(tip, (0.085,) * 3, gold, 10, 6)
    stem = s.catmull([(0, 0.35, 0.4), (0.15, 0.4, -0.7), (-0.15, 0.3, -1.45), (-0.5, 0.2, -1.95)], 16)
    s.tube(stem, 0.14, green)
    _blade((0.05, 0.3, -1.3), (1.6, 0.1, -1.15), 0.42, green, bend=0.3)
    _blade((-0.1, 0.3, -1.45), (-1.45, 0.15, -0.95), 0.32, green, bend=0.25)


def glowcap():
    """Three blue glowing mushrooms with pale spots on a mossy mound."""
    cap = _glow("cap", "#04356e", "#0a78c8", "#30c0f0", 0.28, scale=1.8, rough=0.25)
    spot = _glow("capspot", "#a0e8ff", "#d8f8ff", "#ffffff", 0.9)
    gill = _glow("gill", "#3aa0c0", "#8ce0f0", "#d8fcff", 0.55, scale=7)
    stalk = s.painted("stalk", [(0.32, "#8aa0a8"), (0.5, "#cfdcd4"), (0.7, "#f4f4e4")], scale=2.5,
                      stretch=(2, 2, 0.5), rough=0.6, edge=0.4, bump=0.4)
    soil = s.painted("moss", [(0.35, "#171e14"), (0.5, "#2e4022"), (0.68, "#5a7634")], scale=6, rough=0.9, bump=1.0,
                     bump_scale=14, edge=0.3)

    def shroom(foot, height, r, lean, seed):
        foot = Vector(foot)
        top = foot + Vector((lean, 0, height))
        s.tube(s.catmull([foot, foot.lerp(top, 0.5) - Vector((lean * 0.2, 0, 0)), top], 16), r * 0.3, stalk, seg=20,
               taper=lambda t: 1.35 - 0.55 * t + 0.25 * t ** 6)
        rot = Matrix.Rotation(lean * 0.45, 3, "Y") @ Matrix.Rotation(math.radians(8), 3, "X")

        def at(p):
            return top + rot @ Vector(p)

        h = r * 0.82
        prof = [(math.cos(a) * r, math.sin(a) * h) for a in [math.pi / 2 * i / 14 for i in range(15)]]
        dome = [(r * 0.93, -0.1 * r)] + prof[:-1] + [(0.0, h)]
        o = s.lathe(dome, 56, cap, warp=lambda p, a: p * (1 + 0.025 * math.sin(a * 5 + seed)))
        g = s.lathe([(r * 0.2, -0.02), (r * 0.93, -0.1 * r)], 72, gill,
                    warp=lambda p, a: p + Vector((0, 0, 0.05 * r * math.sin(a * 24) - 0.01)))
        for part in (o, g):
            part.location = top
            part.rotation_euler = rot.to_euler()
        rng = random.Random(seed)
        for i in range(11):
            a = rng.uniform(-0.6, 0.6) + 2 * math.pi * i / 11
            el = rng.uniform(0.25, 1.15)
            p = (math.cos(el) * math.cos(a) * r, math.cos(el) * math.sin(a) * r, math.sin(el) * h)
            n = Vector((p[0] / r ** 2, p[1] / r ** 2, p[2] / h ** 2)).normalized()
            q = n.to_track_quat("Z", "Y").to_matrix()
            sz = r * rng.uniform(0.09, 0.15)
            s.ellipsoid(at(p), (sz, sz, sz * 0.35), spot, 14, 8, rot=rot @ q)

    shroom((-0.15, 0.2, -1.5), 2.35, 1.3, 0.05, 2)
    shroom((0.75, -0.45, -1.55), 1.15, 0.82, 0.55, 5)
    shroom((-0.95, -0.55, -1.55), 0.75, 0.58, -0.45, 9)
    s.ellipsoid((0, -0.1, -1.6), (1.6, 1.0, 0.34), soil)


def boar_hide():
    """A rolled boar hide: bristly brown outside, tan spiral end, roped, with two tusks."""
    skin = s.leather("flesh", "#8a4e28", "#c4844c", "#eab47c", scale=2.4, rough=0.65)
    under = s.fur("boarunder", "#24140c", "#432818", "#643e24")
    mats = [s.fur("brDark", "#1c0f08", "#34200f", "#503018"), s.fur("brMid", "#4a2a14", "#754622", "#9c6432"),
            s.fur("brLight", "#8a5c30", "#b88450", "#dcae74")]
    rope = s.painted("rope", [(0.35, "#8a7040"), (0.5, "#c8ac70"), (0.7, "#f0dca8")], scale=10, rough=0.85, bump=0.6)
    tusk = s.painted("tusk", [(0.32, "#b8a478"), (0.5, "#eadcb4"), (0.7, "#fff8e0")], scale=2, rough=0.3, edge=0.5)
    turns, half = 2.4, 1.6

    def spiral(t):
        a = math.pi * 1.5 - (1 - t) * turns * 2 * math.pi
        r = 0.22 + 0.98 * t
        return Vector((0, r * math.cos(a), r * math.sin(a)))

    def sheet(u, v):
        x = (v - 0.5) * 2 * half
        p = spiral(u)
        return p + Vector((x + 0.07 * s.fbm((p.y * 2, p.z * 2, x), 1.0), 0, 0))

    s.solidify(s.grid(170, 14, sheet, skin), 0.19, offset=0)

    def outer(a, x, lift=0.0):
        t = 1 - ((math.pi * 1.5 - a) % (2 * math.pi)) / (turns * 2 * math.pi)
        r = 0.22 + 0.98 * t + 0.1 + lift
        return Vector((x, r * math.cos(a), r * math.sin(a)))

    s.grid(120, 16, lambda u, v: outer(-math.pi / 2 - u * 1.995 * math.pi, (v - 0.5) * 2 * half * 0.97, 0.02), under)
    rng = random.Random(17)
    samples = []
    for _ in range(5200):
        a, x = rng.uniform(0, 2 * math.pi), rng.uniform(-half * 0.95, half * 0.95)
        p = outer(a, x, 0.02)
        n = Vector((0, p.y, p.z)).normalized()
        flow = Vector((0.25, -n.z, n.y))
        crest = abs(a - math.radians(105)) < 0.28
        mi = 0 if crest or s.fbm((x, a, 2), 1.4) < -0.15 else (2 if rng.random() < 0.18 else 1)
        samples.append((p, n, flow, mi, 1.8 if crest else 1.0))
    s.tufts(samples, mats, seed=8, length=0.3, width=0.055, jitter=0.25)
    for x0 in (-0.85, 0.75):
        for dx in (0, 0.19):
            ring = [outer(2 * math.pi * i / 64, x0 + dx, 0.14) for i in range(64)]
            ring = [Vector((x0 + dx, p.y * 0 + 1.36 * math.cos(2 * math.pi * i / 64),
                            1.36 * math.sin(2 * math.pi * i / 64))) for i, p in enumerate(ring)]
            s.tube(ring, 0.1, rope, closed=True)
    for sg, x0 in ((-1, -0.3), (1, 0.3)):
        pts = [(x0, -1.35, 0.45), (x0 + sg * 0.15, -1.72, -0.05), (x0 + sg * 0.55, -1.7, -0.45),
               (x0 + sg * 1.05, -1.5, -0.35)]
        s.tube(s.catmull(pts, 14), 0.22, tusk, taper=lambda t: max(0.05, 1 - t * 0.95))
    s.tube([(-0.3, -1.3, 0.5), (0.3, -1.3, 0.5)], 0.2, rope)


def spider_silk():
    """A fat skein of white silk wound on a wooden spindle, with a small spider on top."""
    silk = s.painted("silk", [(0.3, "#a8a4c0"), (0.5, "#dcd8ea"), (0.72, "#fbfaff")], scale=2.5, rough=0.28,
                     edge=0.3, bump=0.2, coat=0.5, sheen=0.4, emission=0.06, ao=0.8)
    core = s.painted("silkcore", [(0.3, "#8884a4"), (0.7, "#c4c0d8")], scale=4, rough=0.4, ao=0.7)
    stick = s.painted("spindle", [(0.36, "#4a2a10"), (0.5, "#80501f"), (0.66, "#ae7838")], scale=2.2,
                      stretch=(3, 3, 0.4), rough=0.55, edge=0.7, bump=0.4)
    black = s.painted("spider", [(0.35, "#0c0810"), (0.65, "#2c2038")], rough=0.22, edge=0.8, edge_col="#9a8ac0")
    red = s.flat("spidermark", "#e02418", rough=0.3, emission=0.3)

    s.tube([(0, 0, -2.25), (0, 0, 2.15)], 0.17, stick)
    for z in (-2.25, 2.15):
        s.ellipsoid((0, 0, z), (0.27, 0.27, 0.22), stick)
    rx, rz = 1.15, 1.4
    s.ellipsoid((0, 0, 0), (rx * 0.94, rx * 0.94, rz * 0.94), core)
    rng = random.Random(5)
    for tilt_y, tilt_x, n in ((0.55, 0.1, 17), (-0.6, -0.15, 13), (0.05, 0.3, 6)):
        rot = Matrix.Rotation(tilt_y, 3, "Y") @ Matrix.Rotation(tilt_x, 3, "X")
        for i in range(n):
            off = -0.8 + 1.6 * i / (n - 1) + rng.uniform(-0.04, 0.04)
            k = math.sqrt(max(0.05, 1 - off * off))
            lift = rng.uniform(0.97, 1.04)
            pts = []
            for j in range(48):
                a = 2 * math.pi * j / 48
                v = rot @ Vector((k * math.cos(a), k * math.sin(a), off))
                pts.append((v.x * rx * lift, v.y * rx * lift, v.z * rz * lift))
            s.tube(pts, 0.042, silk, seg=6, closed=True)
    s.tube(s.catmull([(0.9, -0.6, -0.5), (1.55, -0.7, -0.9), (1.35, -0.7, -1.55), (1.8, -0.7, -1.9)], 16), 0.045,
           silk, seg=8)
    c = Vector((-0.4, -1.3, 0.45))
    s.ellipsoid(c, (0.34, 0.26, 0.4), black)
    s.ellipsoid(c + Vector((0, -0.05, -0.47)), (0.22, 0.2, 0.2), black)
    s.ellipsoid(c + Vector((0, -0.25, 0.04)), (0.11, 0.05, 0.17), red)
    for sg in (-1, 1):
        s.ellipsoid(c + Vector((sg * 0.09, -0.24, -0.54)), (0.055,) * 3, red, 10, 6)
        for j, (dz, ez) in enumerate(((0.45, 0.85), (0.1, 0.3), (-0.2, -0.3), (-0.45, -0.8))):
            a = c + Vector((sg * 0.2, 0, dz * 0.5 - 0.15))
            knee = c + Vector((sg * 0.72, -0.2, ez * 0.8 + 0.08))
            foot = c + Vector((sg * 0.98, 0.12, ez * 0.9 - 0.3))
            s.tube([a, knee, foot], 0.06, black, seg=8, taper=lambda t: 1 - 0.55 * t)


def rat_tail():
    """A long pink ringed tail coiled into a spiral, cut base with a tuft of grey-brown fur."""
    skin = s.painted("tailskin", [(0.32, "#96545a"), (0.5, "#cf8c84"), (0.7, "#f2bcae")], scale=3, rough=0.42,
                     edge=0.4, bump=0.35, bump_scale=14, ao=0.8)
    mats = [s.fur("ratDark", "#2c2420", "#4a3c34", "#6c5a4c"), s.fur("ratMid", "#5c4c40", "#86705e", "#ac947c")]
    meat = s.painted("cut", [(0.35, "#6a0c0c"), (0.65, "#b83028")], scale=6, rough=0.3, coat=0.5)
    ctrl = [(1.75, -1.35), (0.5, -1.65), (-0.95, -1.3), (-1.65, -0.1), (-1.25, 1.15), (0.0, 1.65), (1.15, 1.2),
            (1.45, 0.15), (0.85, -0.6), (-0.05, -0.65), (-0.55, 0.0), (-0.3, 0.6), (0.3, 0.6), (0.45, 0.2)]
    path = s.catmull([(x, -0.35 * i / len(ctrl), z) for i, (x, z) in enumerate(ctrl)], 40)

    def taper(t):
        return (1 - 0.87 * t ** 0.9) * (1 + 0.07 * abs(math.sin(t * 150)) - 0.035)

    s.tube(path, 0.38, skin, seg=24, taper=taper)
    base = path[0]
    d = (path[0] - path[1]).normalized()
    s.ellipsoid(base + d * 0.02, (0.3, 0.3, 0.3), meat)
    rng = random.Random(2)
    samples = []
    for _ in range(700):
        k = rng.randrange(0, 34)
        dd = (path[k + 1] - path[k]).normalized()
        n = dd.orthogonal().normalized()
        n.rotate(Matrix.Rotation(rng.uniform(0, 2 * math.pi), 3, dd))
        r = 0.38 * taper(k / (len(path) - 1))
        samples.append((path[k] + n * r, n, dd, rng.randrange(2), 1.0 - k / 60))
    s.tufts(samples, mats, seed=4, length=0.42, width=0.07, jitter=0.35)


def slime_gel():
    """A glossy green gel blob with drips, inner bubbles and a puddle."""
    gel = s.liquid("gel", "#06541a", "#24a820", "#90e828", -1.4, 1.5, glow=0.18)
    bubble = _glow("bubble", "#a0f060", "#d4ff94", "#f8ffd8", 0.55)
    shine = s.flat("shine", "#ffffff", rough=0.1, emission=1.0)

    def body(p, a):
        k = 1 + 0.07 * s.fbm((p.x, p.y, p.z), 1.1) + 0.11 * math.sin(a * 5) * max(0.0, -p.z - 0.6)
        return Vector((p.x * k, p.y * k * 0.85, p.z))

    profile = [(0, -1.45), (1.5, -1.45), (1.95, -1.3), (1.75, -1.05), (1.45, -0.8), (1.42, -0.3), (1.32, 0.3),
               (1.05, 0.8), (0.65, 1.12), (0.35, 1.35), (0.22, 1.62), (0.16, 1.9), (0, 2.0)]
    pts = s.catmull([(r, 0, z) for r, z in profile], 6)
    s.lathe([(max(0.0, p.x), p.z) for p in pts], 64, gel,
            warp=lambda p, a: body(p, a) + Vector((0.45 * max(0.0, p.z - 0.9) ** 2, 0, 0)))
    for x, z, r in ((0.55, -0.35, 0.26), (-0.15, -0.8, 0.17), (0.8, 0.25, 0.12), (0.05, 0.05, 0.09)):
        y = -0.85 * math.sqrt(max(0.1, 1.45 ** 2 - x * x - 0.3 * max(0, z) ** 2)) * 0.99
        s.ellipsoid((x, y, z), (r, r * 0.5, r), bubble)
    s.ellipsoid((-0.68, -0.93, 0.48), (0.17, 0.08, 0.34), shine, rot=Matrix.Rotation(0.55, 3, "Y"))
    s.ellipsoid((-0.92, -0.98, 0.0), (0.09, 0.05, 0.09), shine)
    s.ellipsoid((1.95, -0.35, -1.28), (0.34, 0.34, 0.24), gel)


ICONS = {
    "herb": (herb, {"yaw": 0, "elevation": 6}),
    "elderwood": (elderwood, {"yaw": -10, "elevation": 26, "roll": 30}),
    "moonpetal": (moonpetal, {"yaw": -10, "elevation": 8}),
    "glowcap": (glowcap, {"yaw": -6, "elevation": 14}),
    "boar-hide": (boar_hide, {"yaw": -48, "elevation": 18}),
    "spider-silk": (spider_silk, {"yaw": 0, "elevation": 8, "roll": 28}),
    "rat-tail": (rat_tail, {"yaw": -5, "elevation": 12}),
    "slime-gel": (slime_gel, {"yaw": 0, "elevation": 16}),
}
