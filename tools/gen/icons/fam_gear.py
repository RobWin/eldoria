"""Weapons and tools: swords, stone tools, staff, bow, arrows, shield."""
import math
import random

from mathutils import Matrix, Vector

import icon_studio as s


# ---------------------------------------------------------------- shared helpers

def wood(name, dark, mid, light, stretch=(3.0, 3.0, 0.35), rough=0.6):
    """Smooth carved wood with grain running along Z."""
    return s.painted(name, [(0.36, dark), (0.5, mid), (0.66, light)], scale=2.2, stretch=stretch,
                     rough=rough, edge=0.7, bump=0.45, bump_scale=8, spec=0.35, ao=0.65)


def blade(stations, mat, name="blade"):
    """Diamond-section blade. stations: [(z, left_width, right_width, half_thickness)]."""
    verts, faces = [], []
    for z, wl, wr, t in stations:
        verts += [(-wl, 0, z), (-wl * 0.62, -t * 0.55, z), (0, -t, z), (wr * 0.62, -t * 0.55, z),
                  (wr, 0, z), (0, t, z)]
    for j in range(len(stations) - 1):
        for i in range(6):
            a, b = j * 6 + i, j * 6 + (i + 1) % 6
            faces.append((a, b, b + 6, a + 6))
    faces.append(tuple(range(6))[::-1])
    faces.append(tuple(range((len(stations) - 1) * 6, len(stations) * 6)))
    return s.obj(name, verts, faces, mat, smooth=False)


def wrap(z0, z1, radius, turns, mat, thick=0.055):
    """Helical cord wrap around the Z axis."""
    n = int(turns * 24)
    pts = [(radius * math.cos(2 * math.pi * turns * i / n), radius * math.sin(2 * math.pi * turns * i / n),
            z0 + (z1 - z0) * i / n) for i in range(n + 1)]
    s.tube(pts, thick, mat, seg=8, name="wrap")


def rock(center, radii, mat, seed, amp=0.16, shape=None, name="rock"):
    """Faceted knapped stone: low-poly displaced ellipsoid; shape(v) may reshape the unit sphere."""
    rng = random.Random(seed)
    seg, rings = 18, 11
    verts, faces = [], []
    c = Vector(center)
    for j in range(rings + 1):
        ph = -math.pi / 2 + math.pi * j / rings
        for i in range(seg):
            th = 2 * math.pi * (i + 0.5 * (j % 2)) / seg
            u = Vector((math.cos(ph) * math.cos(th), math.cos(ph) * math.sin(th), math.sin(ph)))
            k = 1 + rng.uniform(-amp, amp)
            p = Vector((u.x * radii[0], u.y * radii[1], u.z * radii[2])) * k
            if shape:
                p = shape(p, u)
            verts.append(c + p)
    for j in range(rings):
        for i in range(seg):
            a, b = j * seg + i, j * seg + (i + 1) % seg
            faces.append((a, b, b + seg, a + seg))
    o = s.obj(name, verts, faces, mat, smooth=False)
    s.bevel(o, 0.025, 2, 25)
    return o


def stone_mat(name="stone"):
    return s.painted(name, [(0.34, "#4f5258"), (0.5, "#83868a"), (0.68, "#b9b8b0")], scale=2.4, rough=0.72,
                     edge=1.0, edge_col="#eeeadc", bump=0.7, bump_scale=10, spec=0.35, ao=0.7)


# ---------------------------------------------------------------- swords

def old_sword():
    """Rusty, chipped short sword with a bent guard and a frayed grip."""
    def patches(g, col, vec):
        fac = g.ramp(g.noise(vec, 1.7, detail=6.0, rough=0.7), [(0.45, (0, 0, 0, 1)), (0.56, (1, 1, 1, 1))])
        rust = g.ramp(g.noise(vec, 6.0), [(0.35, "#4a1c0a"), (0.52, "#99461a"), (0.68, "#d07a30")])
        return g.mix(fac, col, rust)

    metal = s.painted("rustmetal", [(0.3, "#3d3b3b"), (0.5, "#6d6a66"), (0.72, "#a39c90")], scale=1.8,
                      rough=0.55, metal=0.55, edge=0.9, edge_col="#e8d8c0", bump=0.7, bump_scale=14,
                      extra=patches)
    iron = s.painted("oldiron", [(0.3, "#2c201a"), (0.5, "#59402e"), (0.7, "#8a5a36")], scale=3,
                     rough=0.55, metal=0.6, edge=0.9, edge_col="#d8b488", bump=0.6)
    grip = s.leather("oldgrip", "#24160c", "#4d321d", "#7a5532", scale=4)
    rag = s.cloth("rag", "#4c3f2a", "#80704c", "#b09e72", scale=4)

    nl = {0.55: 0.12, 1.55: 0.19}
    nr = {0.95: 0.15, 2.15: 0.1}
    st = []
    for i in range(61):
        z = i * 0.045
        w = 0.34 - 0.02 * z + 0.015 * math.sin(z * 9)
        wl = w - sum(d * max(0.0, 1 - abs(z - c) / 0.13) for c, d in nl.items())
        wr = w - sum(d * max(0.0, 1 - abs(z - c) / 0.15) for c, d in nr.items())
        if z > 2.25:  # broken, slanted tip
            k = max(0.0, 1 - (z - 2.25) / 0.5)
            wl *= k
            wr *= min(1.0, k * 1.7)
        st.append((z, max(wl, 0.012), max(wr, 0.012), 0.1))
    blade(st, metal)
    guard = s.catmull([(-0.72, 0, -0.16), (-0.4, 0, 0.01), (0, 0, -0.04), (0.42, 0, 0.0), (0.7, 0, 0.17)], 8)
    s.tube(guard, 0.13, iron, flat_z=0.9)
    for p in (guard[0], guard[-1]):
        s.ellipsoid(p, (0.16, 0.14, 0.16), iron, 16, 8)
    s.tube([(0, 0, -0.05), (0, 0, -1.0)], 0.13, grip)
    wrap(-0.95, -0.12, 0.14, 5.5, grip, 0.05)
    wrap(-0.34, -0.12, 0.17, 2.5, rag, 0.055)
    s.tube(s.catmull([(0.12, -0.14, -0.24), (0.34, -0.14, -0.45), (0.3, -0.1, -0.75)], 8), 0.07, rag,
           flat_z=0.35, taper=lambda t: 1.0 - 0.6 * t)
    s.ellipsoid((0, 0, -1.13), (0.21, 0.16, 0.19), iron, 20, 10)


def wooden_sword():
    """Practice sword carved from pale wood: blunt round tip, plank guard, rope binding."""
    pale = wood("pale", "#8a5524", "#c18a46", "#e8bd76")
    dark = wood("darkwood", "#4a2a10", "#80501f", "#ae7838", stretch=(0.4, 3.0, 3.0))
    rope = s.leather("rope", "#8d7446", "#c8ae72", "#ebd8a2", scale=6, rough=0.85)

    st = []
    for i in range(33):
        z = i * 0.08
        w = 0.34
        if z > 2.1:
            w = 0.34 * math.sqrt(max(0.0, 1 - ((z - 2.1) / 0.47) ** 2))
        st.append((z, max(w, 0.04), max(w, 0.04), 0.14 if z < 2.45 else 0.07))
    o = blade(st, pale)
    s.bevel(o, 0.05, 3, 20)
    for z in (0.95, 1.7):  # carved nicks from practice bouts
        s.tube([(-0.34, -0.03, z), (-0.17, -0.1, z - 0.09)], 0.022, dark, seg=8)
    g = s.prism([(-0.82, -0.16), (0.82, -0.16), (0.86, 0.08), (-0.86, 0.08)], 0.42, dark, y=-0.21, bev=0.08)
    assert g
    for turns, a in ((1, 1), (1, -1)):
        s.tube([(-0.27 * a, -0.235, -0.2), (0.27 * a, -0.235, 0.14)], 0.055, rope, seg=8)
    s.tube([(0, 0, -0.1), (0, 0, -1.05)], 0.15, pale)
    wrap(-0.88, -0.24, 0.17, 6, rope, 0.06)
    s.lathe([(0, -1.38), (0.2, -1.34), (0.25, -1.2), (0.2, -1.04), (0.1, -0.98), (0, -0.98)], 24, dark)


def iron_sword():
    """Well forged iron longsword: bright fullered blade, brass guard, blue grip, red pommel stone."""
    iron = s.steel("iron", dark="#5d6a80", mid="#a3b0c6", light="#e0e7f4", rough=0.27)
    groove = s.steel("groove", "#333c4e", "#56627a", "#7c89a2", rough=0.35)
    brass = s.brass()
    grip = s.leather("bluegrip", "#0e1c3a", "#1f3a70", "#3c62a8", scale=4)
    gem = s.painted("ruby", [(0.3, "#7a0612"), (0.7, "#e62d3a")], rough=0.07, emission=0.35, coat=1.0, edge=0.0)

    st = [(i * 0.1, 0.33 - 0.035 * i * 0.1, 0.33 - 0.035 * i * 0.1, 0.11) for i in range(26)]
    st += [(2.75, 0.19, 0.19, 0.08), (3.02, 0.012, 0.012, 0.012)]
    blade(st, iron)
    for y in (-0.105, 0.105):
        s.tube([(0, y, 0.1), (0, y, 2.2)], 0.075, groove, flat_z=0.3, normal=lambda p: (0, 1, 0),
               taper=lambda t: 1.0 - 0.75 * t)
    for sgn in (-1, 1):
        arm = s.catmull([(0, 0, -0.06), (sgn * 0.45, 0, -0.09), (sgn * 0.78, 0, 0.05), (sgn * 0.86, 0, 0.3)], 10)
        s.tube(arm, 0.13, brass, taper=lambda t: 1.0 - 0.3 * t)
        s.ellipsoid(arm[-1], (0.13, 0.13, 0.13), brass, 16, 8)
    s.ellipsoid((0, 0, -0.04), (0.27, 0.2, 0.22), brass)
    s.ellipsoid((0, -0.19, -0.04), (0.11, 0.07, 0.11), gem, 16, 8)
    s.tube([(0, 0, -0.1), (0, 0, -1.05)], 0.13, grip)
    wrap(-0.98, -0.25, 0.14, 7, grip, 0.045)
    for z in (-0.22, -1.0):
        s.lathe([(0, z - 0.07), (0.18, z - 0.06), (0.19, z + 0.06), (0, z + 0.07)], 24, brass)
    s.ellipsoid((0, 0, -1.27), (0.26, 0.17, 0.26), brass)
    s.ellipsoid((0, -0.15, -1.27), (0.13, 0.08, 0.13), gem, 16, 8)


# ---------------------------------------------------------------- stone tools

def _haft(mat, z0=-2.0, z1=1.55):
    pts = s.catmull([(0.04, 0, z0), (-0.06, 0, z0 + 1.0), (0.03, 0, 0.3), (0.0, 0, z1)], 14)
    s.tube(pts, 0.19, mat, seg=16, taper=lambda t: 1.12 - 0.2 * math.sin(math.pi * t))
    s.ellipsoid((0.04, 0, z0), (0.24, 0.24, 0.17), mat, 20, 10)


def _lashing(z, mat, radius=0.3):
    """Cords crossing over the head socket."""
    for dz in (-0.3, 0.3):
        wrap(z + dz - 0.1, z + dz + 0.1, 0.25, 3, mat, 0.06)
    for y in (-radius - 0.04, radius + 0.04):
        for sgn in (-1, 1):
            s.tube(s.catmull([(-0.24 * sgn, y * 0.7, z - 0.34), (0, y, z), (0.24 * sgn, y * 0.7, z + 0.34)], 8),
                   0.065, mat, seg=8)


def stone_axe():
    """Knapped stone axe head lashed to a wooden haft."""
    haft = wood("haft", "#3f220c", "#7a4a20", "#ab743a")
    cord = s.leather("cord", "#8a6a3c", "#c29c60", "#e8c88c", scale=6, rough=0.75)
    stone = stone_mat()
    _haft(haft)

    # crescent-edged head: outline in XZ, faces thinning to a ground edge on -X
    outline = s.catmull([(0.55, 0, 0.72), (0.58, 0, 1.36), (0.0, 0, 1.42), (-0.62, 0, 1.68), (-1.22, 0, 2.02),
                         (-1.52, 0, 1.55), (-1.6, 0, 1.0), (-1.45, 0, 0.42), (-1.08, 0, -0.02), (-0.58, 0, 0.5),
                         (0.0, 0, 0.66)], 3, closed=True)
    rng = random.Random(3)
    n = len(outline)
    centre = Vector((-0.45, 0, 1.02))
    rim = [p + Vector((rng.uniform(-0.035, 0.035), 0, rng.uniform(-0.035, 0.035))) for p in outline]
    verts, faces = list(rim), []
    for side in (-1, 1):
        base = len(verts)
        for p in rim:
            q = centre.lerp(p, 0.68)
            thick = 0.34 if q.x > -0.7 else 0.2
            verts.append(q + Vector((rng.uniform(-0.05, 0.05), side * (thick + rng.uniform(-0.05, 0.05)),
                                     rng.uniform(-0.05, 0.05))))
        verts.append(centre + Vector((0.2, side * 0.36, 0)))
        for i in range(n):
            j = (i + 1) % n
            quad = (i, j, base + j, base + i)
            tri = (base + i, base + j, base + n)
            faces += [quad, tri] if side < 0 else [quad[::-1], tri[::-1]]
    s.bevel(s.obj("axehead", verts, faces, stone, smooth=False), 0.025, 2, 20)
    _lashing(1.02, cord, 0.32)


def stone_pickaxe():
    """Two-pointed stone pick head lashed to a wooden haft."""
    haft = wood("haft", "#3f220c", "#7a4a20", "#ab743a")
    cord = s.leather("cord", "#6a2c18", "#a04a26", "#cc7440", scale=6, rough=0.7)
    stone = stone_mat()
    _haft(haft)

    def shape(p, u):
        k = abs(u.x)
        thin = 1 - 0.66 * k ** 1.6
        return Vector((p.x, p.y * thin, p.z * thin - 0.62 * k ** 2.2))

    rock((0, 0, 1.3), (1.55, 0.36, 0.42), stone, 11, amp=0.05, shape=shape)
    _lashing(1.22, cord, 0.32)


# ---------------------------------------------------------------- staff, bow, arrows

def elder_staff():
    """Gnarled elderwood staff: twisted shaft, curling crown around a glowing violet crystal."""
    bark = wood("elder", "#2c1a2a", "#5d3d55", "#926a7c", stretch=(3, 3, 0.45), rough=0.65)
    bark2 = wood("elder2", "#3c2418", "#70492e", "#a87a50", stretch=(3, 3, 0.45))
    silver = s.steel("silver", "#6a7088", "#aab2cc", "#e6e9fa", rough=0.25)
    crystal = s.painted("crystal", [(0.3, "#3a08a0"), (0.5, "#7c2cf0"), (0.7, "#c89cff")], scale=1.6,
                        rough=0.08, emission=0.6, coat=1.0, edge=1.0, edge_col="#ffffff", bump=0.0, ao=0.2)
    leaf = s.painted("leaf", [(0.3, "#1f5a22"), (0.5, "#44963a"), (0.7, "#8ccc56")], scale=3, rough=0.5)

    def twist(phase, mat, r):
        pts = []
        for i in range(61):
            z = -2.6 + 3.45 * i / 60
            a = phase + z * 3.6
            off = 0.12
            pts.append((off * math.cos(a) + 0.06 * math.sin(z * 2.1), off * math.sin(a), z))
        s.tube(pts, r, mat, seg=12, taper=lambda t: 0.82 + 0.4 * t)

    twist(0.0, bark, 0.2)
    twist(math.pi, bark2, 0.17)
    left = s.catmull([(0, 0, 0.75), (-0.5, 0, 1.15), (-0.72, 0, 1.75), (-0.48, 0, 2.34), (0.05, 0, 2.52),
                      (0.3, 0, 2.3)], 12)
    s.tube(left, 0.27, bark, taper=lambda t: 1.0 - 0.72 * t)
    right = s.catmull([(0, 0, 0.75), (0.5, 0, 1.12), (0.66, 0, 1.65), (0.55, 0, 2.05), (0.72, 0, 2.3)], 12)
    s.tube(right, 0.25, bark2, taper=lambda t: 1.0 - 0.7 * t)
    top, bot, mid = Vector((0, 0, 2.3)), Vector((0, 0, 0.9)), 1.58
    ring = [Vector((0.46 * math.cos(math.pi * i / 3 + 0.3), 0.46 * math.sin(math.pi * i / 3 + 0.3), mid))
            for i in range(6)]
    faces = []
    for i in range(6):
        faces += [(i, (i + 1) % 6, 6), ((i + 1) % 6, i, 7)]
    s.obj("gem", ring + [top, bot], faces, crystal, smooth=False)
    for z, r in ((0.82, 0.41), (-0.55, 0.36), (-2.55, 0.33)):
        s.lathe([(0, z - 0.12), (r - 0.02, z - 0.11), (r, z), (r - 0.02, z + 0.11), (0, z + 0.12)], 28, silver)
    for base, d, size in (((-0.62, -0.05, 1.45), (-1, 0, 0.35), 0.5), ((0.62, -0.05, 1.45), (1, 0, 0.1), 0.42),
                          ((0.1, -0.2, 0.2), (1, -0.2, 0.7), 0.4)):
        b, d = Vector(base), Vector(d).normalized()
        side = d.cross(Vector((0, -1, 0))).normalized()

        def surf(u, v, b=b, d=d, side=side, size=size):
            w = math.sin(math.pi * u ** 0.8) * size * 0.34
            return b + d * (u * size) + side * ((v - 0.5) * 2 * w) + Vector((0, -0.07 * (1 - abs(v - 0.5) * 2), 0))

        s.solidify(s.grid(14, 8, surf, leaf), 0.035)


def shortbow():
    """Recurve shortbow: thick tapered limbs, horn tips, wrapped grip and a taut string."""
    yew = wood("yew", "#5c2a0c", "#a55b22", "#dc9648", rough=0.45)
    belly = wood("belly", "#2c1406", "#55290e", "#82481c")
    horn = s.painted("horn", [(0.3, "#a89870"), (0.5, "#d8cba0"), (0.7, "#f4ead0")], scale=4, rough=0.35, coat=0.4)
    grip = s.leather("bowgrip", "#142a18", "#2c5432", "#4c7c4c", scale=4)
    band = s.brass()
    string = s.flat("string", "#efe6cc", rough=0.6)

    half = [(0.62, 0, 0.0), (0.52, 0, 0.6), (0.14, 0, 1.3), (-0.4, 0, 1.92), (-0.55, 0, 2.22), (-0.42, 0, 2.48)]
    pts = [(x, y, -z) for x, y, z in half[:0:-1]] + half
    limb = s.catmull(pts, 14)

    def taper(t):
        return 1.0 - 0.55 * abs(t - 0.5) * 2

    s.tube(limb, 0.31, yew, seg=16, taper=taper, flat_z=0.75, normal=lambda p: (0, 1, 0))
    s.tube([p + Vector((-0.11, -0.06, 0)) for p in limb[6:-6]], 0.1, belly, taper=taper)
    for sgn in (-1, 1):
        tip = [Vector((-0.4, 0, sgn * 1.92)), Vector((-0.55, 0, sgn * 2.22)), Vector((-0.4, 0, sgn * 2.5))]
        s.tube(s.catmull(tip, 8), 0.18, horn, taper=lambda t, sgn=sgn: 1.0 - 0.45 * (t if sgn > 0 else 1 - t))
        s.ellipsoid((-0.55, 0, sgn * 2.17), (0.21, 0.21, 0.1), band, 16, 8)
        s.ellipsoid((0.45, 0, sgn * 0.62), (0.31, 0.3, 0.1), band, 16, 8)
    s.tube(s.catmull([(0.55, 0, -0.45), (0.63, 0, 0), (0.55, 0, 0.45)], 16), 0.34, grip, seg=20)
    for i in range(9):
        z = -0.38 + i * 0.095
        x = 0.63 - 0.4 * z * z
        ring = [(x + 0.34 * math.cos(2 * math.pi * k / 24), 0.34 * math.sin(2 * math.pi * k / 24),
                 z + 0.04 * math.cos(2 * math.pi * k / 24)) for k in range(24)]
        s.tube(ring, 0.035, grip, seg=6, closed=True)
    s.tube([(-0.5, 0, -2.28), (-0.5, 0, 2.28)], 0.052, string, seg=8)
    s.tube([(-0.5, 0, -0.28), (-0.5, 0, 0.28)], 0.085, grip, seg=10)


def _arrow(head, shaft, feather, feather2, thread):
    """One arrow along +Z, about 4.4 long, centred on the origin."""
    s.tube([(0, 0, -2.0), (0, 0, 1.7)], 0.085, shaft, seg=12)
    blade([(1.62, 0.06, 0.06, 0.07), (1.72, 0.33, 0.33, 0.09), (2.0, 0.19, 0.19, 0.08), (2.4, 0.008, 0.008, 0.008)],
          head)
    wrap(1.45, 1.66, 0.095, 4, thread, 0.035)
    wrap(-0.98, -0.85, 0.095, 3, thread, 0.03)
    wrap(-1.92, -1.8, 0.095, 3, thread, 0.03)
    s.lathe([(0, -2.14), (0.11, -2.11), (0.1, -1.98), (0, -1.97)], 16, thread)
    for k, mat in enumerate((feather, feather, feather2)):
        a = (0, math.pi, -math.pi / 2)[k]
        d = Vector((math.cos(a), math.sin(a), 0))

        def vane(u, v, d=d):
            z = -1.93 + 1.02 * u
            w = 0.34 * min(1.0, (1 - u) / 0.45) ** 0.8 * min(1.0, 0.55 + u * 3)
            return d * (0.06 + v * w) + Vector((0, 0, z - 0.2 * v * min(1.0, w / 0.34)))

        s.solidify(s.grid(20, 4, vane, mat), 0.045)


def arrow():
    """Three arrows bound together with a leather strap."""
    head = s.steel("head", "#4d586c", "#939fb6", "#d8dfee", rough=0.3)
    shaft = wood("shaft", "#77491c", "#b8803c", "#e2b06a")
    red = s.cloth("red", "#66100c", "#b8281c", "#e8583c", scale=4)
    cream = s.cloth("cream", "#a89570", "#e0d0a8", "#fff2d0", scale=4)
    thread = s.leather("thread", "#3a2010", "#6a3e1e", "#9a6434", scale=6)

    for x, y, ang, z in ((0.34, 0.14, 10.0, -0.12), (-0.34, 0.14, -10.0, -0.12), (0.0, -0.14, 0.0, 0.18)):
        before = set(s.bpy.context.scene.objects)
        _arrow(head, shaft, red, cream, thread)
        rot = Matrix.Rotation(math.radians(ang), 4, "Y")
        tr = Matrix.Translation((x * 0.25, y, z)) @ rot
        for o in set(s.bpy.context.scene.objects) - before:
            o.data.transform(tr)
    for i in range(5):
        z = -0.32 + i * 0.11
        ring = [(0.34 * math.cos(2 * math.pi * k / 40), 0.27 * math.sin(2 * math.pi * k / 40), z) for k in range(40)]
        s.tube(ring, 0.066, thread, seg=10, closed=True)
    s.tube(s.catmull([(0.1, -0.3, -0.2), (0.45, -0.32, -0.5), (0.52, -0.25, -0.92)], 10), 0.09, thread, flat_z=0.4,
           taper=lambda t: 1.0 - 0.35 * t)


# ---------------------------------------------------------------- shield

def wooden_shield():
    """Round plank shield with an iron rim, boss and rivets."""
    tones = [wood("plank0", "#59300f", "#95602a", "#c48a46"), wood("plank1", "#6c3f16", "#ad7634", "#dba45a"),
             wood("plank2", "#48260b", "#7e4e20", "#aa7436")]
    iron = s.steel("rim", "#3e4756", "#6f7b90", "#aab4c6", rough=0.38)
    boss = s.steel("boss", "#55627a", "#98a6bd", "#dbe3f2", rough=0.28)
    brass = s.brass()
    back = s.flat("back", "#24140a", rough=0.9)

    radius = 2.0
    n = 6
    w = 2 * radius / n
    for i in range(n):
        x0, x1 = -radius + i * w + 0.022, -radius + (i + 1) * w - 0.022

        def chord(x):
            return math.sqrt(max(0.02, radius ** 2 - x * x))

        xs = [x0 + (x1 - x0) * k / 6 for k in range(7)]
        outline = [(x, -chord(x)) for x in xs] + [(x, chord(x)) for x in xs[::-1]]
        s.prism(outline, 0.24, tones[(i * 2 + i // 3) % 3], y=-0.02 * (i % 2), bev=0.045)
    s.prism([(1.95 * math.cos(2 * math.pi * i / 48), 1.95 * math.sin(2 * math.pi * i / 48)) for i in range(48)],
            0.06, back, y=0.2, bev=0)

    def circle(r, y):
        return [(r * math.cos(2 * math.pi * i / 96), y, r * math.sin(2 * math.pi * i / 96)) for i in range(96)]

    s.tube(circle(2.0, 0.04), 0.2, iron, seg=16, closed=True, flat_z=1.0, normal=lambda p: (0, 1, 0))
    for i in range(10):
        a = 2 * math.pi * (i + 0.5) / 10
        s.ellipsoid((2.0 * math.cos(a), -0.17, 2.0 * math.sin(a)), (0.11, 0.09, 0.11), brass, 16, 8)
    s.tube(circle(0.7, -0.06), 0.13, iron, closed=True, flat_z=0.6, normal=lambda p: (0, 1, 0))
    s.ellipsoid((0, 0.02, 0), (0.64, 0.58, 0.64), boss)
    for i in range(6):
        a = 2 * math.pi * i / 6
        s.ellipsoid((0.72 * math.cos(a), -0.17, 0.72 * math.sin(a)), (0.075, 0.065, 0.075), brass, 16, 8)


ICONS = {
    "old-sword": (old_sword, {"yaw": 14, "elevation": 8, "roll": 42}),
    "wooden-sword": (wooden_sword, {"yaw": 18, "elevation": 10, "roll": 42}),
    "iron-sword": (iron_sword, {"yaw": 14, "elevation": 8, "roll": 42}),
    "stone-axe": (stone_axe, {"yaw": 16, "elevation": 12, "roll": 34}),
    "stone-pickaxe": (stone_pickaxe, {"yaw": 16, "elevation": 12, "roll": 38}),
    "elder-staff": (elder_staff, {"yaw": 12, "elevation": 8, "roll": 40}),
    "shortbow": (shortbow, {"yaw": 10, "elevation": 8, "roll": 40}),
    "arrow": (arrow, {"yaw": 8, "elevation": 10, "roll": 42}),
    "wooden-shield": (wooden_shield, {"yaw": 22, "elevation": 10, "roll": -5}),
}
