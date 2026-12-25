"""CONCEPT RENDER (design study, not a game asset): own ship designs, boats and a fisher jetty.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/ship_concept.py [-- human elf orc fishing rowboat jetty harbour lineup] [--draft]

Vessels (bow +y, studs, water z=0): human merchant carrack with sun-patterned sails, slim elf ship with swan prow and leaf sails,
dark orc corsair with triangular sails and skull ram, clinker rowboat, fishing boat with nets, jetty with fisher figures.
Hulls are lapped strakes (one plank ribbon per strake and board length), deck planks, ribs, rails; sails are UV-mapped cloth objects
with procedurally painted motifs (images are made in memory only). Only PNGs go to assets/previews/ships/ (gitignored): no .blend, no export, no upload.
"""
import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402
import wood_house_concept as WH  # noqa: E402

OUT = IM.REPO / "assets/previews/ships"
DRAFT = "--draft" in sys.argv
ARGV = [a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("--")] if "--" in sys.argv else []
R = random.Random(11)

WH.BASE.update({
    "birch": ((0.66, 0.60, 0.47), (0.34, 0.29, 0.21), "wood", 8, 0.75),
    "rope": ((0.50, 0.40, 0.24), (0.22, 0.17, 0.10), "wood", 26, 0.95),
    "skin": ((0.62, 0.44, 0.33), (0.45, 0.30, 0.22), "soft", 16, 0.7),
    "hair": ((0.28, 0.18, 0.09), (0.09, 0.06, 0.03), "soft", 12, 0.9),
    "bone": ((0.74, 0.68, 0.52), (0.42, 0.37, 0.28), "soft", 8, 0.8),
    "tred": ((0.45, 0.12, 0.09), (0.22, 0.06, 0.05), "soft", 22, 1.0),
    "tblue": ((0.14, 0.21, 0.33), (0.07, 0.10, 0.17), "soft", 22, 1.0),
    "tgreen": ((0.23, 0.31, 0.14), (0.10, 0.15, 0.07), "soft", 22, 1.0),
    "tbrown": ((0.34, 0.25, 0.14), (0.17, 0.12, 0.07), "soft", 22, 1.0),
    "tgrey": ((0.36, 0.35, 0.31), (0.18, 0.17, 0.15), "soft", 22, 1.0),
})


def cub(c, size, pal, **k):
    WH.cuboid(c, size, pal, **k)


def lg(p0, p1, r, pal, **k):
    k.setdefault("n", 6)
    k.setdefault("bow", 0.0)
    WH.log(p0, p1, r, pal, **k)


def pv(pal):
    return f"{pal}{R.randrange(3)}"


def rope(a, b, r=0.05, sag=0.0, pal="rope1"):
    a, b = Vector(a), Vector(b)
    if sag <= 0:
        WH.log(a, b, r, pal, n=4, bow=0, ends=False)
        return
    prev = a
    for i in range(1, 6):
        t = i / 5
        p = a.lerp(b, t) - Vector((0, 0, sag * 4 * t * (1 - t)))
        WH.log(prev, p, r, pal, n=4, bow=0, ends=False)
        prev = p


# ------------------------------------------------------------------------------------------------ materials
def _emission(name, col, strength):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    e = nt.nodes.new("ShaderNodeEmission")
    e.inputs["Color"].default_value = (*col, 1)
    e.inputs["Strength"].default_value = strength
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(e.outputs[0], out.inputs["Surface"])
    return m


def add_mats():
    def reg(name, m):
        WH._MATS[name] = m
        for ax in "xyz":
            WH._MATS[f"{name}:{ax}"] = m
    reg("glow", _emission("glow", (1.0, 0.6, 0.27), 7.0))
    reg("lamp", _emission("lamp", (1.0, 0.68, 0.32), 7.0))
    reg("elfglow", _emission("elfglow", (0.7, 1.0, 0.78), 5.0))
    reg("ember", _emission("ember", (1.0, 0.3, 0.05), 14.0))
    reg("fire", _emission("fire", (1.0, 0.45, 0.1), 9.0))
    g, _ = WH._principled("gold", (0.80, 0.56, 0.16), 0.32, 1.0)
    reg("gold", g)
    WH._MATS["goldend"] = g
    WH._MATS["ironend"] = WH.mat("iron")
    WH._MATS["ropeend"] = WH.mat("rope1")
    wp = next(n for n in WH.mat("water0").node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    wp.inputs["Roughness"].default_value = 0.2
    wp.inputs["Base Color"].default_value = (0.04, 0.09, 0.10, 1)


def patches(col, U, V, asp, rng, n, colors, lo=0.08, hi=0.22):
    for _ in range(n):
        w, h = rng.uniform(lo, hi) / asp, rng.uniform(lo, hi)
        x0, y0 = rng.uniform(-0.02, 1 - w), rng.uniform(-0.02, 1 - h)
        m = (U > x0) & (U < x0 + w) & (V > y0) & (V < y0 + h)
        c = np.array(rng.choice(colors)) * rng.uniform(0.88, 1.12)
        col[m] = c
        e = m & ((U < x0 + 0.004) | (U > x0 + w - 0.004) | (V < y0 + 0.006) | (V > y0 + h - 0.006))
        col[e] *= 0.55
        st = m & ((np.abs(U - x0 - 0.012) < 0.0015) | (np.abs(V - y0 - 0.014) < 0.002)) & (((U + V) * 220) % 2 < 1)
        col[st] *= 0.6


def p_sun(col, U, V, asp):
    col[:] = (0.80, 0.72, 0.55)
    X, Y = (U - 0.5) * asp, V - 0.5
    r, a = np.hypot(X, Y), np.arctan2(Y, X)
    n = 16
    k = (a / (2 * math.pi) * n)
    ang = k % 1.0
    idx = np.floor(k).astype(int) % 2
    tri = np.abs(ang - 0.5) * 2
    L = np.where(idx == 0, 0.38, 0.31)
    wd = np.clip(1 - (r - 0.215) / (L - 0.215), 0, 1)
    ray = (r > 0.215) & (r < L) & (tri < wd * 0.9 + 0.02)
    col[ray] = (0.88, 0.50, 0.10)
    col[r < 0.20] = (0.90, 0.64, 0.14)
    col[(r > 0.13) & (r < 0.15)] = (0.55, 0.10, 0.07)
    col[r < 0.075] = (0.86, 0.38, 0.08)
    ex, ey = np.minimum(U, 1 - U) * asp, np.minimum(V, 1 - V)
    e = np.minimum(ex, ey)
    col[e < 0.065] = (0.50, 0.09, 0.07)
    col[(e >= 0.065) & (e < 0.082)] = (0.80, 0.58, 0.14)


def p_stripes(col, U, V, asp):
    col[:] = (0.80, 0.72, 0.55)
    s = np.floor(U * asp * 9).astype(int) % 2 == 0
    col[s] = (0.52, 0.10, 0.07)
    ex, ey = np.minimum(U, 1 - U) * asp, np.minimum(V, 1 - V)
    e = np.minimum(ex, ey)
    col[e < 0.05] = (0.80, 0.58, 0.14)
    col[(e >= 0.05) & (e < 0.065)] = (0.30, 0.07, 0.05)


def p_leaf(col, U, V, asp):
    col[:] = (0.84, 0.85, 0.76)
    X = U - 0.5
    hw = 0.40 * np.sin(np.pi * np.clip(V * 0.94 + 0.03, 0, 1)) ** 0.6
    inside = np.abs(X) < hw
    col[inside] = (0.16, 0.37, 0.20)
    ol = inside & (np.abs(X) > hw - 0.02)
    col[ol] = (0.78, 0.62, 0.22)
    vein = inside & (((V * 9 + np.abs(X) * 11) % 1.0) < 0.07) & (np.abs(X) < hw - 0.03)
    col[vein] = (0.46, 0.72, 0.42)
    col[inside & (np.abs(X) < 0.007)] = (0.78, 0.62, 0.22)
    e = np.minimum(np.minimum(U, 1 - U) * asp, np.minimum(V, 1 - V))
    col[e < 0.03] = (0.14, 0.32, 0.18)
    col[(e >= 0.03) & (e < 0.04)] = (0.78, 0.62, 0.22)


def p_orc(col, U, V, asp):
    col[:] = (0.10, 0.08, 0.065)
    patches(col, U, V, asp, random.Random(3), 16, [(0.17, 0.13, 0.09), (0.06, 0.05, 0.045), (0.21, 0.10, 0.07)], 0.06, 0.2)
    red = (0.55, 0.07, 0.05)
    for c in (-0.22, 0.0, 0.22):
        m = (np.abs((U - 0.5) - (V - 0.5) * 0.5 - c) < 0.028 * (1.2 - V * 0.6)) & (V > 0.12) & (V < 0.78)
        col[m] = red
    col[(V < 0.06) & (((U * 26) % 1.0) < (1 - (V / 0.06)))] = red
    col[(np.abs(U - 0.5) < 0.012) & (V > 0.1) & (V < 0.8)] = (0.62, 0.55, 0.40)


def p_fish(col, U, V, asp):
    col[:] = (0.58, 0.46, 0.30)
    patches(col, U, V, asp, random.Random(8), 12, [(0.46, 0.32, 0.20), (0.64, 0.56, 0.40), (0.40, 0.36, 0.30), (0.52, 0.25, 0.16)], 0.08, 0.24)
    e = np.minimum(np.minimum(U, 1 - U) * asp, np.minimum(V, 1 - V))
    col[e < 0.02] *= 0.6


def mk_sail_mat(name, painter, asp, seams=7):
    w = h = 1024
    U, V = np.meshgrid((np.arange(w) + 0.5) / w, (np.arange(h) + 0.5) / h)
    col = np.zeros((h, w, 3), np.float32)
    painter(col, U, V, asp)
    sm = np.abs(((U * asp * seams) % 1.0) - 0.0) < 0.006
    col[sm] *= 0.78
    rs = np.random.RandomState(5)
    col *= (1 + 0.05 * rs.standard_normal((h, w, 1))).astype(np.float32)
    col *= (1 + 0.035 * np.sin(V * h * 0.55))[..., None].astype(np.float32)
    col *= (0.84 + 0.16 * np.clip(V * 1.6, 0, 1))[..., None].astype(np.float32)
    arr = np.concatenate([np.clip(col, 0, 1), np.ones((h, w, 1), np.float32)], axis=2)
    img = bpy.data.images.new(name, w, h)
    img.pixels.foreach_set(arr.ravel())
    m, p = WH._principled(name, (1, 1, 1), 1.0)
    nt = m.node_tree
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], p.inputs["Base Color"])
    g = nt.nodes.new("ShaderNodeNewGeometry")
    nz = nt.nodes.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value, nz.inputs["Detail"].default_value = 40, 6
    nt.links.new(g.outputs["Position"], nz.inputs["Vector"])
    b = nt.nodes.new("ShaderNodeBump")
    b.inputs["Strength"].default_value = 0.35
    nt.links.new(nz.outputs["Fac"], b.inputs["Height"])
    nt.links.new(b.outputs[0], p.inputs["Normal"])
    try:
        p.inputs["Subsurface Weight"].default_value = 0.2
        p.inputs["Subsurface Radius"].default_value = (1.0, 0.7, 0.4)
    except KeyError:
        pass
    return m


SM = {}


def sail_mats():
    SM["sun"] = mk_sail_mat("sail-sun", p_sun, 1.2)
    SM["stripe"] = mk_sail_mat("sail-stripe", p_stripes, 1.3)
    SM["leaf"] = mk_sail_mat("sail-leaf", p_leaf, 0.62, 4)
    SM["orc"] = mk_sail_mat("sail-orc", p_orc, 0.9, 5)
    SM["fish"] = mk_sail_mat("sail-fish", p_fish, 1.0, 5)


def sail_obj(name, mat, c00, c10, c01, c11, bulge, bd=(0, 1, 0), nu=18, nv=14, jag=0.0, seed=0, edge_ropes=True, rr=0.075):
    M = WH.STACK[-1]
    c00, c10, c01, c11, bd = Vector(c00), Vector(c10), Vector(c01), Vector(c11), Vector(bd)
    rng = random.Random(seed)
    pts = [[None] * (nu + 1) for _ in range(nv + 1)]
    for v in range(nv + 1):
        tv = v / nv
        for u in range(nu + 1):
            tu = u / nu
            p = c00.lerp(c10, tu).lerp(c01.lerp(c11, tu), tv)
            bl = bulge * math.sin(math.pi * tu) ** 0.8 * (0.35 + 0.65 * math.sin(math.pi * (0.1 + 0.8 * tv)))
            p = p + bd * (bl + 0.1 * math.sin(tu * 9 + seed) * math.sin(tv * 5 + 1))
            if jag and v <= 1:
                p.z -= jag * rng.random() * (1.0 if v == 0 else 0.4) * abs(math.sin(u * 2.3 + seed))
            pts[v][u] = p
    verts = [M @ p for row in pts for p in row]
    idx = lambda v, u: v * (nu + 1) + u  # noqa: E731
    faces = [[idx(v, u), idx(v, u + 1), idx(v + 1, u + 1), idx(v + 1, u)] for v in range(nv) for u in range(nu)]
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    uv = me.uv_layers.new(name="uv")
    for pi, f in enumerate(me.polygons):
        for li, vi in zip(f.loop_indices, f.vertices):
            uv.data[li].uv = ((vi % (nu + 1)) / nu, (vi // (nu + 1)) / nv)
    for f in me.polygons:
        f.use_smooth = True
    me.materials.append(mat)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    if edge_ropes:
        for v in range(nv):
            for u in (0, nu):
                WH.log(pts[v][u], pts[v + 1][u], rr, "rope1", n=4, bow=0, ends=False)
        for u in range(nu):
            for v in (0, nv):
                if (c00 - c01).length < 0.01 and v == nv:
                    continue
                WH.log(pts[v][u], pts[v][u + 1], rr, "rope1", n=4, bow=0, ends=False)
    return pts


# ------------------------------------------------------------------------------------------------ planking helpers
def plank_wall_y(xc, y0, y1, z0, z1, pal, th=0.3, ch=0.55):
    n = max(1, int(round((z1 - z0) / ch)))
    h = (z1 - z0) / n
    for k in range(n):
        ys = [y0]
        while ys[-1] < y1 - 3:
            ys.append(min(y1, ys[-1] + R.uniform(3.5, 7.0)))
        ys.append(y1)
        for a, b in zip(ys[:-1], ys[1:]):
            if b - a > 0.2:
                cub((xc, (a + b) / 2, z0 + (k + 0.5) * h), (th, b - a - 0.05, h - 0.06), pv(pal))


def plank_wall_x(yc, x0, x1, z0, z1, pal, th=0.3, ch=0.55):
    n = max(1, int(round((z1 - z0) / ch)))
    h = (z1 - z0) / n
    for k in range(n):
        xs = [x0]
        while xs[-1] < x1 - 3:
            xs.append(min(x1, xs[-1] + R.uniform(3.5, 7.0)))
        xs.append(x1)
        for a, b in zip(xs[:-1], xs[1:]):
            if b - a > 0.2:
                cub(((a + b) / 2, yc, z0 + (k + 0.5) * h), (b - a - 0.05, th, h - 0.06), pv(pal))


def plank_floor(x0, x1, y0, y1, z, pal, pw=0.95):
    n = max(1, int(round((x1 - x0) / pw)))
    w = (x1 - x0) / n
    for k in range(n):
        ys = [y0]
        while ys[-1] < y1 - 3:
            ys.append(min(y1, ys[-1] + R.uniform(3.0, 6.5)))
        ys.append(y1)
        for a, b in zip(ys[:-1], ys[1:]):
            if b - a > 0.2:
                cub((x0 + (k + 0.5) * w, (a + b) / 2, z), (w - 0.07, b - a - 0.05, 0.22), pv(pal))


def rail_run(p0, p1, h=1.25, step=2.2, pal="oak1", r=0.13):
    p0, p1 = Vector(p0), Vector(p1)
    L = (p1 - p0).length
    n = max(1, int(L / step))
    for i in range(n + 1):
        p = p0.lerp(p1, i / n)
        lg(p, p + Vector((0, 0, h)), r, pv(pal[:-1]), n=5)
    for hz in (h, h * 0.52):
        lg(p0 + Vector((0, 0, hz)), p1 + Vector((0, 0, hz)), r * 0.75, pv(pal[:-1]), n=5)


def block(p, s=0.32):
    cub(p, (s, s * 0.7, s * 1.3), "oak0")


# ------------------------------------------------------------------------------------------------ hull
class Hull:
    pass


def hull(sp, rng):
    """Lapped-strake hull: bow +y. sp: ln wd m n_st f zk zg pals lap; open: ribs instead of deck."""
    M = WH.STACK[-1]
    ln, wd, m, n_st = sp["ln"], sp["wd"], sp["m"], sp["n_st"]
    f, zk, zg = sp["f"], sp["zk"], sp["zg"]
    lap = sp.get("lap", 0.15)

    def pt(t, s, sg):
        half = wd / 2 * f(t)
        return Vector((sg * half * math.sin(s * math.pi / 2) ** 0.8, (t - 0.5) * ln, zk(t) + (zg(t) - zk(t)) * s))

    ts = [i / (n_st - 1) for i in range(n_st)]
    # inner shell (dark) closes the lap gaps
    ov, of = [], []
    K = m + 1
    for sg in (-1, 1):
        base = len(ov)
        for t in ts:
            for j in range(K):
                p = pt(t, j / m, sg)
                ov.append(M @ Vector((p.x - sg * 0.1, p.y, p.z)))
        for i in range(n_st - 1):
            for j in range(m):
                a = base + i * K + j
                of.append([a, a + 1, a + 1 + K, a + K])
    WH.CUR.add("tar0:y", ov, of)
    for sg in (-1, 1):
        for j in range(m):
            pal = sp["pals"][j]
            bounds = [0]
            while bounds[-1] < n_st - 1:
                bounds.append(min(n_st - 1, bounds[-1] + rng.randrange(5, 10)))
            for a, b in zip(bounds[:-1], bounds[1:]):
                if b - a < 1:
                    continue
                v, fc = [], []
                for i in range(a, b + 1):
                    lo = pt(ts[i], j / m, sg) + Vector((sg * (lap if j > 0 else 0), 0, 0))
                    hi = pt(ts[i], (j + 1) / m, sg)
                    v += [M @ lo, M @ hi]
                for k in range(b - a):
                    fc.append([2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2])
                WH.CUR.add(f"{pal[:-1]}{rng.randrange(3)}:y" if pal[-1].isdigit() else f"{pal}{rng.randrange(3)}:y", v, fc)
            if j > 0:   # lip strip hides the lap gap
                v, fc = [], []
                for i in range(n_st):
                    v += [M @ (pt(ts[i], j / m, sg) + Vector((sg * lap, 0, 0))), M @ pt(ts[i], j / m, sg)]
                for k in range(n_st - 1):
                    fc.append([2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2])
                WH.CUR.add("tar0:y", v, fc)
    for i in range(n_st - 1):                                      # keel + gunwale logs
        t0, t1 = ts[i], ts[i + 1]
        lg((0, (t0 - 0.5) * ln, zk(t0) - 0.12), (0, (t1 - 0.5) * ln, zk(t1) - 0.12), 0.42 * min(1, sp["depth"] / 2), "oak0", ends=False)
        for sg in (-1, 1):
            a, b = pt(t0, 1, sg) + Vector((0, 0, 0.1)), pt(t1, 1, sg) + Vector((0, 0, 0.1))
            lg(a, b, 0.26 if sp["depth"] > 1.4 else 0.17, sp.get("gun", "oak1"), ends=False)
            if sp["depth"] > 1.4:
                lg(a + Vector((sg * 0.15, 0, -0.55)), b + Vector((sg * 0.15, 0, -0.55)), 0.17, sp.get("gun", "oak1"), ends=False)
    zd = sp["zd"]
    h = Hull()
    h.pt, h.f, h.zk, h.zg, h.zd, h.ln, h.wd, h.m, h.ts = pt, f, zk, zg, zd, ln, wd, m, ts

    def xd(t):
        sd = min(1.0, max(0.0, (zd - zk(t)) / (zg(t) - zk(t))))
        return wd / 2 * f(t) * math.sin(sd * math.pi / 2) ** 0.8
    h.xd = xd
    # deck boards
    dv, df = [], []
    for t in ts:
        dv += [M @ Vector((-xd(t), (t - 0.5) * ln, zd - 0.12)), M @ Vector((xd(t), (t - 0.5) * ln, zd - 0.12))]
    for i in range(n_st - 1):
        df.append([2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2])
    WH.CUR.add("dark:y", dv, df)
    if not sp.get("open"):
        K = sp.get("deck_planks", 11)
        for k in range(K):
            u0, u1 = -1 + 2 * k / K + 0.012, -1 + 2 * (k + 1) / K - 0.012
            bounds = [0]
            while bounds[-1] < n_st - 1:
                bounds.append(min(n_st - 1, bounds[-1] + rng.randrange(3, 7)))
            for a, b in zip(bounds[:-1], bounds[1:]):
                if b - a < 1:
                    continue
                v, fc = [], []
                for i in range(a, b + 1):
                    t = ts[i]
                    v += [M @ Vector((u0 * xd(t), (t - 0.5) * ln, zd)), M @ Vector((u1 * xd(t), (t - 0.5) * ln, zd))]
                for q in range(b - a):
                    fc.append([2 * q, 2 * q + 1, 2 * q + 3, 2 * q + 2])
                WH.CUR.add(f"{sp.get('deck_pal', 'grey')}{rng.randrange(3)}:y", v, fc)
        for t in (0.12, 0.22, 0.34, 0.5, 0.62, 0.74, 0.86):             # deck beams (ends visible)
            for sg in (-1, 1):
                cub((sg * (xd(t) + 0.05), (t - 0.5) * ln, zd - 0.35), (0.4, 0.5, 0.45), "oak0")
    # stem / stern posts
    lg((0, ln / 2 - 0.3, zk(1.0)), (0, ln / 2 + sp.get("stem_out", 1.0), zg(1.0) + sp.get("stem_up", 0.9)), 0.42 if sp["depth"] > 1.4 else 0.24, "oak0", n=7, bow=0.03)
    lg((0, -ln / 2, zk(0) + 0.3), (0, -ln / 2 - 0.5, zg(0) + 0.8), 0.42 if sp["depth"] > 1.4 else 0.24, "oak0", n=7, bow=0.03)
    # ribs (frames) inside
    if sp.get("open"):
        for t in [0.1 + 0.08 * k for k in range(11)]:
            for sg in (-1, 1):
                prev = None
                for s in (0.08, 0.35, 0.65, 1.0):
                    p = pt(t, s, sg) - Vector((sg * 0.16, 0, 0))
                    if prev is not None:
                        lg(prev, p, 0.15, "oak1", n=5, ends=False)
                    prev = p
    return h


# ------------------------------------------------------------------------------------------------ rigging
def mast(my, zb, h, r0, r1, pal="oak0", lean=0.0):
    lg((0, my, zb), (0, my - lean * h, zb + h), r0, pal, r1=r1, n=10, bow=0.05)
    for fz in (0.12, 0.3, 0.52, 0.74):
        z = zb + h * fz
        WH.lathe((0, my - lean * h * fz, z - 0.15), [(0, r0 + (r1 - r0) * fz + 0.07), (0.3, r0 + (r1 - r0) * fz + 0.07)], "iron", 10, 0.01, cap=False)
    return Vector((0, my - lean * h, zb + h))


def yard(my, z, half, r=0.28, pal="oak1"):
    lg((-half, my, z), (half, my, z), r, pal, r1=r * 0.55, n=7, bow=0.04)
    lg((half, my, z), (-half, my, z), r, pal, r1=r * 0.55, n=7, bow=0.04)
    for q in (-1, 1):
        cub((q * half, my, z), (0.35, 0.35, 0.35), "iron")


def shrouds(my, mz, hz, wd, zr, spread=2.0, lines=6, zs=None, r=0.07):
    for q in (-1, 1):
        for dy in (-spread, 0.0, spread):
            a = Vector((q * 0.4, my + dy * 0.2, mz))
            b = Vector((q * (wd / 2 - 0.5), my + dy, zr))
            rope(a, b, r)
            block(b + Vector((0, 0, 0.1)))
        for k in range(1, lines + 1):
            tk = k / (lines + 1.0)
            for dy0, dy1 in ((-spread, 0.0), (0.0, spread)):
                p0 = Vector((q * 0.4, my + dy0 * 0.2, mz)).lerp(Vector((q * (wd / 2 - 0.5), my + dy0, zr)), tk)
                p1 = Vector((q * 0.4, my + dy1 * 0.2, mz)).lerp(Vector((q * (wd / 2 - 0.5), my + dy1, zr)), tk)
                rope(p0, p1, 0.035)


def barrel(x, y, z, h=3.2, r=1.0):
    WH.barrel(x, y, z, h, r)


def sacks(x, y, z, n=4):
    for k in range(n):
        WH.lathe((x + R.uniform(-.7, .7), y + R.uniform(-.7, .7), z), [(0, 0.6), (0.4, 0.95), (0.9, 0.9), (1.4, 0.5), (1.6, 0.2)], "cloth1", 9, 0.12)


def coil(x, y, z, r=1.1, n=5):
    for k in range(n):
        WH.lathe((x, y, z + k * 0.17), [(0, r - k * 0.04), (0.16, r - k * 0.04)], "rope0", 12, 0.04, cap=False)


def anchor(x, y, z, s=1.0, rot=0.0):
    with WH.frame(WH.T(x, y, z, rot)):
        lg((0, 0, 0), (0, 0, 4.6 * s), 0.17 * s, "iron", n=6, ends=False)
        lg((-1.3 * s, 0, 4.2 * s), (1.3 * s, 0, 4.2 * s), 0.12 * s, "iron", n=5, ends=False)
        for q in (-1, 1):
            lg((0, 0, 0.1 * s), (q * 1.6 * s, 0, 1.2 * s), 0.14 * s, "iron", n=5, ends=False)
            cub((q * 1.6 * s, 0, 1.25 * s), (0.5 * s, 0.14 * s, 0.7 * s), "iron", rot=(0, q * 0.5, 0))


def lantern(x, y, z, glow="lamp", power=500):
    lg((x, y, z), (x, y, z + 1.0), 0.05, "iron", n=4, ends=False)
    cub((x, y, z + 1.4), (0.5, 0.5, 0.7), glow)
    cub((x, y, z + 1.85), (0.62, 0.62, 0.1), "iron")
    cub((x, y, z + 1.0), (0.62, 0.62, 0.1), "iron")
    WH.candle(x, y, z + 1.4, power)


def oar(a, b, blade_len=2.6, pal="oak1", wid=0.5):
    a, b = Vector(a), Vector(b)
    lg(a, b, 0.1, pal, r1=0.07, n=5, ends=False)
    d = (b - a).normalized()
    e = b + d * blade_len
    lg(b, e, 0.07, pal, n=4, ends=False)
    side = d.cross(Vector((0, 0, 1)))
    side = side.normalized() if side.length > 0.01 else Vector((1, 0, 0))
    q = [b + side * wid * 0.5, e + side * wid * 0.45, e - side * wid * 0.45, b - side * wid * 0.5]
    M = WH.STACK[-1]
    WH.CUR.add(f"{pal}:y", [M @ p for p in q], [[0, 1, 2, 3]])
    WH.CUR.add(f"{pal}:y", [M @ (p + Vector((0, 0, 0.08))) for p in q], [[3, 2, 1, 0]])


def shield(x, y, z, face_x, r=1.0, pals=("pred", "ochre"), rot=0.0):
    """Round shield on a rail side; face_x = +1/-1 outward."""
    with WH.frame(WH.T(x, y, z, 0)):
        tilt = (0, face_x * math.pi / 2, 0)
        WH.lathe((0, 0, 0), [(-0.08, r), (0.08, r)], pals[0] + "1", 14, 0.01, tilt=tilt, cap=True)
        WH.lathe((0.0, 0, 0), [(-0.12, r * 0.62), (0.12, r * 0.62)], pals[1] + "1", 14, 0.01, tilt=tilt, cap=True)
        WH.lathe((0.0, 0, 0), [(-0.2, r * 0.25), (0.2, r * 0.25)], "iron", 10, 0.01, tilt=tilt, cap=True)
        WH.lathe((0.0, 0, 0), [(-0.1, r * 1.03), (0.1, r * 1.03)], "iron", 14, 0.005, tilt=tilt, cap=False)


# ------------------------------------------------------------------------------------------------ people
def person(x, y, z, face, pose="stand", tunic="tbrown", legs="tgrey", hat="straw", hatk="cap", seed=1, hold=None):
    """Simple faceted villager (about 9 studs). Poses: stand, sit (legs hang to +y), kneel, haul."""
    rr = random.Random(seed)
    with WH.frame(WH.T(x, y, z, face) @ Matrix.Scale(0.62, 4)):
        if pose == "sit":
            hipz, lean = 1.9, 0.0
            for q in (-1, 1):
                lg((q * 0.55, 0, hipz), (q * 0.6, 2.4, hipz + 0.1), 0.42, legs + "1", n=6)
                lg((q * 0.6, 2.4, hipz + 0.1), (q * 0.6, 2.7, hipz - 3.4), 0.34, legs + "1", n=6)
                cub((q * 0.6, 2.9, hipz - 3.6), (0.6, 1.1, 0.5), "bark0")
            arms = [((1.0, 0.0, 3.0), (0.9, 2.3, 2.7)), ((-1.0, 0.0, 3.0), (-0.6, 2.0, 2.3))]
            lean = 0.12
        elif pose == "kneel":
            hipz, lean = 2.6, 0.35
            lg((0.55, 0, hipz), (0.6, 1.9, 0.5), 0.42, legs + "1", n=6)
            lg((-0.55, 0, hipz), (-0.6, -1.0, 0.45), 0.42, legs + "1", n=6)
            lg((-0.6, -1.0, 0.45), (-0.6, -2.6, 0.4), 0.34, legs + "1", n=6)
            arms = [((1.0, 0.0, 3.0), (0.6, 2.0, 0.9)), ((-1.0, 0.0, 3.0), (-0.4, 1.6, 0.8))]
        elif pose == "haul":
            hipz, lean = 3.5, -0.35
            for q, dy in ((-1, -1.2), (1, 1.4)):
                lg((q * 0.55, 0, hipz), (q * 0.7, dy, 0.55), 0.42, legs + "1", n=6)
                cub((q * 0.7, dy + 0.2, 0.3), (0.6, 1.2, 0.55), "bark0")
            arms = [((1.0, 0.0, 3.0), (0.5, 2.0, 1.2)), ((-1.0, 0.0, 3.0), (-0.5, 2.0, 1.1))]
        else:
            hipz, lean = 3.5, 0.0
            for q in (-1, 1):
                lg((q * 0.55, 0, hipz), (q * 0.6, 0, 0.5), 0.42, legs + "1", n=6)
                cub((q * 0.6, 0.2, 0.3), (0.6, 1.2, 0.55), "bark0")
            arms = [((1.0, 0.0, 3.0), (1.25, 0.3, 0.3)), ((-1.0, 0.0, 3.0), (-1.25, 0.3, 0.3))]
            if hold == "basket":
                arms = [((1.0, 0.0, 3.0), (1.5, 0.9, 1.5)), ((-1.0, 0.0, 3.0), (-1.5, 0.9, 1.5))]
            if hold == "up":
                arms = [((1.0, 0.0, 3.0), (1.3, 0.6, 5.2)), ((-1.0, 0.0, 3.0), (-1.2, 0.2, 1.0))]
        with WH.frame(WH.T(0, 0, hipz) @ Matrix.Rotation(lean, 4, "X")):
            WH.lathe((0, 0, -0.2), [(0, 0.95), (1.0, 1.15), (2.8, 1.1), (3.4, 0.75)], tunic + "1", 10, 0.04)
            WH.lathe((0, 0, 0.55), [(0, 1.0), (0.22, 1.0)], "bark0", 10, 0.01, cap=False)
            WH.lathe((0, 0, 3.2), [(0, 0.3), (0.2, 0.36), (0.45, 0.3)], "skin1", 8, 0.03)
            WH.lathe((0, 0.1, 3.5), [(0, 0.45), (0.5, 0.78), (1.4, 0.82), (1.9, 0.6), (2.3, 0.2)], "skin1", 10, 0.03)
            cub((0, 0.76, 4.3), (0.26, 0.3, 0.5), "skin1")
            if hat == "straw":
                WH.lathe((0, 0.1, 4.95), [(0, 1.5), (0.12, 1.5), (0.25, 0.85), (0.9, 0.55), (1.1, 0.0)], "straw1", 12, 0.04)
            elif hat == "hood":
                WH.lathe((0, 0.0, 4.9), [(0, 0.95), (0.6, 0.9), (1.2, 0.5), (1.55, 0.0)], tunic + "1", 10, 0.05)
            else:
                WH.lathe((0, 0.1, 5.0), [(0, 0.85), (0.35, 0.8), (0.6, 0.0)], "tgreen1", 10, 0.04)
                cub((0, 0.1, 4.62), (1.7, 1.7, 0.45), "hair1")
            for (a, b) in arms:
                lg(a, (a[0] * 1.02, (a[1] + b[1]) / 2 + 0.2, (a[2] + b[2]) / 2 - 0.15), 0.3, tunic + "1", n=6, ends=False)
                lg((a[0] * 1.02, (a[1] + b[1]) / 2 + 0.2, (a[2] + b[2]) / 2 - 0.15), b, 0.27, tunic + "1", n=6, ends=False)
                lg(b, (b[0], b[1] + 0.1, b[2] - 0.22), 0.26, "skin1", n=6, ends=False)


# ------------------------------------------------------------------------------------------------ vessels
def f_human(t):
    if t < 0.35:
        return 1 - 0.28 * (1 - t / 0.35) ** 2
    if t < 0.55:
        return 1.0
    return max(0.03, 1 - 0.97 * ((t - 0.55) / 0.45) ** 1.7)


def ship_human(x, y):
    """Merchant carrack: lapped oak, ochre/red wale, aft castle, two masts with sun sails, shields on the waist."""
    ln, wd = 44.0, 11.6
    rng = random.Random(4)
    sp = dict(ln=ln, wd=wd, depth=3.0, m=10, n_st=34, f=f_human,
              zk=lambda t: -3.0 * (1 - 0.75 * max(0, (t - 0.55) / 0.45) ** 1.6 - 0.2 * max(0, (0.3 - t) / 0.3)),
              zg=lambda t: 3.8 + 3.0 * (1.3 * max(0, (t - 0.72) / 0.28) ** 2 + 0.8 * max(0, (0.3 - t) / 0.3) ** 2),
              pals=["oak1"] * 6 + ["oak0", "ochre1", "pred1", "oak0"], zd=2.4, depth_=3)
    with WH.frame(WH.T(x, y, 1.1, 0)):
        H = hull(sp, rng)
        zd = H.zd
        cy = -ln / 2 + 5.4
        xd = H.xd(0.12) * 0.97
        # aft castle: plank walls, plank deck, stern wall with windows, rails
        plank_wall_y(xd - 0.2, cy - 4.8, cy + 4.8, zd, zd + 4.1, "oak", 0.34)
        plank_wall_y(-xd + 0.2, cy - 4.8, cy + 4.8, zd, zd + 4.1, "oak", 0.34)
        plank_wall_x(cy + 4.8, -xd + 0.3, xd - 0.3, zd, zd + 4.1, "oak", 0.34)
        plank_floor(-xd + 0.1, xd - 0.1, cy - 5.0, cy + 5.0, zd + 4.15, "grey")
        plank_wall_x(-ln / 2 + 0.55, -xd * 0.82, xd * 0.82, zd, zd + 4.1, "oak", 0.3)
        for wx in (-2.7, 0, 2.7):
            cub((wx, -ln / 2 + 0.3, zd + 2.2), (1.5, 0.12, 1.6), "glow")
            cub((wx, -ln / 2 + 0.25, zd + 3.05), (1.9, 0.18, 0.18), "oak0")
            cub((wx, -ln / 2 + 0.25, zd + 1.35), (1.9, 0.18, 0.18), "oak0")
            for dx in (-0.95, 0.95):
                cub((wx + dx, -ln / 2 + 0.25, zd + 2.2), (0.18, 0.18, 1.8), "oak0")
        cub((0, -ln / 2 + 0.28, zd + 0.7), (2 * xd * 0.82, 0.3, 0.4), "oak0")
        cub((0, -ln / 2 + 0.28, zd + 3.8), (2 * xd * 0.84, 0.3, 0.4), "oak0")
        sun = WH.STACK[-1]
        with WH.frame(WH.T(0, -ln / 2 + 0.18, zd + 1.0)):                     # gold sun emblem on the transom
            WH.lathe((0, 0, 0), [(0, 0.55), (0.12, 0.5)], "gold", 12, 0.0, tilt=(math.pi / 2, 0, 0), cap=True)
        del sun
        rail_run((-xd + 0.1, cy - 4.8, zd + 4.15), (-xd + 0.1, cy + 4.8, zd + 4.15), 1.2)
        rail_run((xd - 0.1, cy - 4.8, zd + 4.15), (xd - 0.1, cy + 4.8, zd + 4.15), 1.2)
        rail_run((-xd + 0.1, -ln / 2 + 0.5, zd + 4.15), (xd - 0.1, -ln / 2 + 0.5, zd + 4.15), 1.2)
        rail_run((-xd + 0.1, cy + 4.8, zd + 4.15), (xd - 0.1, cy + 4.8, zd + 4.15), 1.2)
        for q in (-1, 1):                                                       # stair to the castle
            cub((q * 0.0 + 0, cy + 6.1, zd + 0.8), (3.2, 0.22, 1.6), "oak0", rot=(0.0, 0, 0))
        for k in range(5):
            cub((0, cy + 5.7 + k * 0.55, zd + 0.3 + k * 0.5 * 0.8), (3.4, 0.5, 0.18), "oak2")
        lg((0, -ln / 2 + 0.8, zd + 5.2), (0, -ln / 2 + 0.8, zd + 8.4), 0.16, "oak0", n=6)
        lantern(0, -ln / 2 + 0.8, zd + 8.2, "lamp", 700)
        # waist rails with shields
        t0, t1 = 0.3, 0.8
        pts_ = [i for i, t in enumerate(H.ts) if t0 <= t <= t1]
        for sg in (-1, 1):
            for a, b in zip(pts_[:-1], pts_[1:]):
                pa, pb = H.pt(H.ts[a], 1, sg), H.pt(H.ts[b], 1, sg)
                if a % 2 == 0:
                    lg(pa, pa + Vector((0, 0, 1.2)), 0.13, "oak1", n=5)
                lg(pa + Vector((0, 0, 1.2)), pb + Vector((0, 0, 1.2)), 0.1, "oak1", n=5, ends=False)
                lg(pa + Vector((0, 0, 0.62)), pb + Vector((0, 0, 0.62)), 0.1, "oak1", n=5, ends=False)
            for k in range(8):
                tk = 0.34 + k * 0.06
                p = H.pt(tk, 1, sg)
                shield(p.x + sg * 0.2, p.y, p.z + 0.6, sg, 0.82, ("pred", "ochre") if k % 2 == 0 else ("ochre", "pred"))
        # forecastle
        fy = ln / 2 - 6.6
        plank_floor(-H.xd(0.86) + 0.3, H.xd(0.86) - 0.3, fy - 2.5, fy + 2.5, zd + 2.35, "grey")
        for q in (-1, 1):
            for yy in (fy - 2.4, fy + 2.4):
                lg((q * (H.xd(0.86) - 0.5), yy, zd), (q * (H.xd(0.86) - 0.5), yy, zd + 2.4), 0.3, "oak1", n=6)
            plank_wall_y(q * (H.xd(0.86) - 0.4), fy - 2.5, fy + 2.5, zd + 0.3, zd + 2.3, "oak", 0.28)
        rail_run((-H.xd(0.86) + 0.3, fy + 2.5, zd + 2.4), (H.xd(0.86) - 0.3, fy + 2.5, zd + 2.4), 1.0)
        anchor(H.xd(0.84) + 0.3, fy + 1.0, zd + 1.0, 0.9, 1.2)
        # hatch, cargo
        cub((0, ln * 0.04, zd + 0.45), (3.2, 3.8, 0.9), "oak0")
        for k in range(6):
            cub((0, ln * 0.04 - 1.5 + k * 0.6, zd + 0.93), (3.0, 0.12, 0.1), "dark")
        for (bx, by) in ((3.3, ln * 0.3), (-3.5, ln * 0.33), (3.4, ln * 0.265)):
            barrel(bx, by, zd, 3.2, 1.0)
        sacks(-3.2, -ln * 0.06, zd, 4)
        cub((3.2, -ln * 0.06, zd + 0.9), (2.2, 2.2, 1.8), "oak2")
        cub((3.2, -ln * 0.06 - 2.4, zd + 0.7), (1.8, 1.8, 1.4), "oak1")
        cub((3.3, -ln * 0.06, zd + 1.9), (1.9, 1.9, 0.28), "oak0")
        coil(-3.0, ln * 0.12, zd, 1.3, 6)
        # rudder + bowsprit
        cub((0, -ln / 2 - 0.9, -0.2), (0.5, 1.6, 5.0), "oak1")
        bs = (0, ln / 2 + 10.5, H.zg(1.0) + 5.4)
        lg((0, ln / 2 - 2.2, H.zg(1.0) + 0.3), bs, 0.5, "oak0", r1=0.25, n=7, bow=0.05)
        # masts, sails
        tops = []
        for tf, mh, seed in ((-0.2, 41.0, 1), (0.17, 35.0, 2)):
            my = tf * ln
            top = mast(my, zd - 0.3, mh, 0.8, 0.36)
            cub((0, my, zd + mh * 0.82), (2.3, 2.3, 0.4), "oak1")
            for q in (-1, 1):
                cub((q * 0.9, my, zd + mh * 0.82 - 0.3), (0.3, 1.9, 0.3), "oak0")
            tops.append((my, mh))
            sb1, st1 = zd + mh * 0.2, zd + mh * 0.55
            sb2, st2 = zd + mh * 0.58, zd + mh * 0.86
            for (zb, zt, wb, wt, bl, mk, sd) in ((sb1, st1, 16.0, 13.5, 3.2, "sun", seed), (sb2, st2, 12.0, 9.8, 2.4, "stripe", seed + 5)):
                sail_obj(f"sail {mk} {seed}", SM[mk], (-wb / 2, my, zb), (wb / 2, my, zb), (-wt / 2, my, zt), (wt / 2, my, zt), bl, seed=sd)
                yard(my, zt, wt / 2 + 0.9)
                yard(my, zb - 0.1, wb / 2 + 0.6, 0.2)
                for q in (-1, 1):
                    rope((q * (wt / 2 + 0.9), my, zt), (q * 0.4, my, zd + mh * 0.97), 0.05)
                    rope((q * (wb / 2 + 0.6), my + 0.3, zb), (q * (wd / 2 - 0.3), my - 4.5, H.zg(0.5) + 0.2), 0.06, 0.15)
            shrouds(my, zd + mh * 0.78, 0, wd, H.zg(0.5) + 0.2)
        rope((0, tops[1][0], zd + tops[1][1] * 0.97), bs, 0.07, 0.4)
        rope((0, tops[0][0], zd + tops[0][1] * 0.97), (0, tops[1][0], zd + tops[1][1] * 0.97), 0.07, 0.3)
        rope((0, tops[0][0], zd + tops[0][1] * 0.97), (0, -ln / 2 - 0.4, H.zg(0) + 2.0), 0.07, 0.3)
        # jib
        A, B, C = Vector(bs) + Vector((0, -0.6, -0.3)), Vector((0, tops[1][0] + 0.8, zd + tops[1][1] * 0.6)), Vector((0, ln / 2 - 1.8, zd + 3.5))
        sail_obj("jib", SM["stripe"], C, A, C.lerp(B, 0.995), B, 1.3, bd=(1, 0, 0), nu=10, nv=10, seed=9, rr=0.05)
        # pennant
        lg((0, tops[0][0], zd + tops[0][1]), (0, tops[0][0], zd + tops[0][1] + 3.2), 0.1, "oak0", n=5)
    return H


def f_elf(t):
    return max(0.04, math.sin(math.pi * min(1, max(0, t))) ** 0.55) * (1.0 + 0.1 * math.sin(math.pi * t * 2))


def sweep_tube(pts, rs, pal, n=12, sub=6):
    """One continuous smooth tube (Catmull-Rom through pts, radius rs) in the current frame; path lies in the YZ plane."""
    P = [Vector(q) for q in pts]
    P = [P[0] * 2 - P[1]] + P + [P[-1] * 2 - P[-2]]
    path, rad = [], []
    for i in range(1, len(P) - 2):
        for j in range(sub):
            t = j / sub
            a, b, c, d = P[i - 1], P[i], P[i + 1], P[i + 2]
            path.append(0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3))
            rad.append(rs[i - 1] + (rs[min(i, len(rs) - 1)] - rs[i - 1]) * t)
    path.append(P[-2])
    rad.append(rs[-1])
    M_ = WH.STACK[-1]
    X = Vector((1, 0, 0))
    rings = []
    for i, c in enumerate(path):
        tg = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        nrm = X.cross(tg).normalized()
        rings.append([M_ @ (c + (X * math.cos(2 * math.pi * k / n) + nrm * math.sin(2 * math.pi * k / n)) * rad[i]) for k in range(n)])
    verts = [v for r in rings for v in r]
    faces = []
    for i in range(len(rings) - 1):
        for k in range(n):
            k2 = (k + 1) % n
            faces.append([i * n + k, i * n + k2, (i + 1) * n + k2, (i + 1) * n + k])
    ce, cs = len(verts), len(verts) + 1
    verts += [M_ @ path[-1], M_ @ path[0]]
    last = (len(rings) - 1) * n
    for k in range(n):
        k2 = (k + 1) % n
        faces.append([ce, last + k, last + k2])
        faces.append([cs, k2, k])
    WH.CUR.add(pal, verts, faces)


def ship_elf(x, y):
    """Slim woodland-silver ship: pale birch strakes, green sheer strakes, gold trim, swan prow, leaf sail, banks of oars."""
    ln, wd = 40.0, 7.6
    rng = random.Random(14)
    sp = dict(ln=ln, wd=wd, depth=1.9, m=9, n_st=40, f=f_elf, lap=0.1,
              zk=lambda t: -1.9 * (1 - 0.8 * max(0, (t - 0.6) / 0.4) ** 1.8 - 0.8 * max(0, (0.25 - t) / 0.25) ** 1.8),
              zg=lambda t: 2.5 + 1.2 * max(0, (t - 0.6) / 0.4) ** 2 + 2.6 * max(0, (0.2 - t) / 0.2) ** 2,
              pals=["birch1"] * 6 + ["pgreen1", "birch0", "pgreen1"], zd=1.0, gun="birch1", stem_out=0.2, stem_up=0.2, deck_pal="birch")
    with WH.frame(WH.T(x, y, 0.9, 0)):
        H = hull(sp, rng)
        zd = H.zd
        for sg in (-1, 1):                                                    # gold sheer line + rail
            for a, b in zip(H.ts[:-1], H.ts[1:]):
                pa, pb = H.pt(a, 1, sg) + Vector((sg * 0.15, 0, 0.45)), H.pt(b, 1, sg) + Vector((sg * 0.15, 0, 0.45))
                lg(pa, pb, 0.11, "gold", n=5, ends=False)
        # swan neck at the bow
        base = Vector((0, ln / 2 + 0.2, H.zg(1.0) + 0.1))
        path = [(0, 0), (1.2, 2.0), (2.1, 4.4), (1.9, 7.0), (1.2, 9.4), (2.2, 11.2), (4.0, 12.0), (5.6, 11.4)]
        rs = [0.95, 0.85, 0.75, 0.66, 0.62, 0.66, 0.74, 0.6]
        ps = [base + Vector((0, dy, dz)) for dy, dz in path]
        sweep_tube(ps, rs, "birch0:y", n=14, sub=8)
        hp = ps[-1]
        with WH.frame(WH.T(hp.x, hp.y - 0.4, hp.z - 0.1)):
            WH.lathe((0, 0, 0), [(0, 0.3), (0.5, 0.62), (1.0, 0.58), (1.4, 0.35), (1.6, 0.12)], "birch0", 10, 0.02, tilt=(-1.2, 0, 0))
        lg(hp + Vector((0, 0.3, 0.05)), hp + Vector((0, 2.4, -0.55)), 0.4, "ochre1", r1=0.1, n=6, ends=False)
        for q in (-1, 1):
            cub((q * 0.52, hp.y + 0.1, hp.z + 0.3), (0.14, 0.3, 0.3), "elfglow")
        # wing feathers either side of the bow
        for sg in (-1, 1):
            for k in range(7):
                tt = 0.93 - k * 0.028
                pb = H.pt(tt, 0.8, sg)
                L = 3.2 - k * 0.2
                lg(pb, pb + Vector((sg * 0.35, -L * 0.9, 0.9 + 0.25 * k)), 0.07, "gold", n=4, ends=False)
                M_ = WH.STACK[-1]
                quad = [pb + Vector((0, 0, 0)), pb + Vector((sg * 0.4, -L, 0.8 + 0.25 * k)), pb + Vector((sg * 0.4, -L * 0.85, 1.6 + 0.25 * k)), pb + Vector((0, 0.3, 1.2 + 0.1 * k))]
                WH.CUR.add("birch2:y", [M_ @ p for p in quad], [[0, 1, 2, 3], [3, 2, 1, 0]])
        # stern tail: rising leaf fan
        sb = Vector((0, -ln / 2 - 0.3, H.zg(0) + 0.2))
        tp = [(0, 0), (-0.6, 1.2), (-1.3, 2.6), (-2.3, 3.8), (-3.4, 4.5)]
        for i in range(len(tp) - 1):
            lg(sb + Vector((0, *tp[i])), sb + Vector((0, *tp[i + 1])), 0.4 - i * 0.05, "birch0", n=8, ends=False)
        tip = sb + Vector((0, *tp[-1]))
        for k in range(-3, 4):
            ang = k * 0.32
            e = tip + Vector((math.sin(ang) * 3.2, -math.cos(ang) * 1.2 - 1.4, 0.7 * (1 - abs(k) / 4)))
            lg(tip, e, 0.07, "gold", n=4, ends=False)
            M_ = WH.STACK[-1]
            quad = [tip, e + Vector((0.35, 0, 0)), e + Vector((-0.35, 0, 0))]
            WH.CUR.add("pgreen2:y", [M_ @ p for p in quad], [[0, 1, 2], [2, 1, 0]])
        # deck: thwarts, oar benches, open arbor of bent ribs, mast
        for k in range(10):
            ty = -ln * 0.3 + k * 2.3
            if abs(ty - 0.0) < 6:
                continue
            w = H.xd((ty / ln) + 0.5) - 0.2
            cub((0, ty, zd + 0.7), (2 * w, 0.7, 0.2), "birch1")
            for sg in (-1, 1):
                cub((sg * (w - 0.2), ty, zd + 0.35), (0.35, 0.5, 0.7), "birch0")
        for k in range(5):                                                   # arbor over the middle
            ty = -3.2 + k * 1.6
            w = H.xd(ty / ln + 0.5) - 0.35
            prev = None
            for a in range(0, 9):
                th = math.pi * a / 8
                p = Vector((-math.cos(th) * w, ty, zd + math.sin(th) * 3.4))
                if prev is not None:
                    lg(prev, p, 0.14, "birch1", n=5, ends=False)
                prev = p
        lg((0, -3.2, zd + 3.4), (0, 3.2, zd + 3.4), 0.12, "gold", n=5, ends=False)
        for k in range(4):                                                   # leaf thatch on the arbor: overlapping leaf panels
            for sg in (-1, 1):
                ty = -3.0 + k * 1.7
                w = H.xd(ty / ln + 0.5) - 0.35
                a0, a1 = Vector((sg * (w - 0.1), ty, zd + 0.5)), Vector((sg * 0.1, ty + 0.9, zd + 3.5))
                M_ = WH.STACK[-1]
                mid = a0.lerp(a1, 0.5) + Vector((sg * 0.6, 0, 0.4))
                quad = [a0 + Vector((0, -0.8, 0)), mid + Vector((0, -0.2, 0)), a1 + Vector((0, 0.2, 0)), mid + Vector((0, 1.2, 0))]
                WH.CUR.add("pgreen1:y", [M_ @ p for p in quad], [[0, 1, 2, 3], [3, 2, 1, 0]])
        # mast, yards, leaf sails
        my = 3.4 + 0.0
        mh = 33.0
        top = mast(my + 8.0, zd - 0.2, mh, 0.5, 0.22, "birch0", lean=0.03)
        my = my + 8.0
        sb1, st1 = zd + 6.0, zd + 19.0
        sb2, st2 = zd + 20.0, zd + 27.0
        sail_obj("leaf main", SM["leaf"], (-3.7, my, sb1), (3.7, my, sb1), (-2.4, my, st1), (2.4, my, st1), 1.8, seed=2, rr=0.06)
        sail_obj("leaf top", SM["leaf"], (-2.3, my, sb2), (2.3, my, sb2), (-1.5, my, st2), (1.5, my, st2), 1.1, seed=3, rr=0.05)
        for z, hw, r in ((st1, 3.3, 0.2), (sb1, 4.2, 0.16), (st2, 2.2, 0.15), (sb2, 2.7, 0.12)):
            yard(my, z, hw, r, "birch1")
        for q in (-1, 1):
            rope((q * 4.8, my, sb1), (q * (wd / 2 - 0.3), my - 3.0, H.zg(0.5) + 0.2), 0.045, 0.1)
            rope((q * 3.8, my, st1), (q * 0.3, my, zd + mh * 0.97), 0.04)
        shrouds(my, zd + mh * 0.75, 0, wd, H.zg(0.5) + 0.2, 1.6, 8, r=0.05)
        rope((0, my, zd + mh * 0.97), (0, ln / 2 + 1.8, H.zg(1.0) + 1.4), 0.05, 0.35)
        rope((0, my, zd + mh * 0.97), (0, -ln / 2 - 1.0, H.zg(0) + 1.2), 0.05, 0.35)
        lg((0, my - 1.0, zd + mh * 0.97), (0, my - 1.0, zd + mh * 0.97 + 3.0), 0.06, "gold", n=4, ends=False)
        # oars: two banks sticking out through ports
        for sg in (-1, 1):
            for k in range(9):
                tt = 0.18 + k * 0.058
                pb = H.pt(tt, 0.97, sg)
                a = pb + Vector((-sg * 0.8, -0.2, 0.4))
                b = pb + Vector((sg * 4.4, -0.6 - (k % 3) * 0.2, -1.9 - 0.2 * (k % 2)))
                oar(a, b, 3.0, "birch1", 0.5)
                cub(pb + Vector((0, 0, 0.25)), (0.45, 0.4, 0.4), "gold")
        # lanterns on bow and stern posts
        lg((0.0, ln / 2 - 1.0, H.zg(1.0) + 0.2), (0.0, ln / 2 - 1.0, H.zg(1.0) + 2.3), 0.1, "gold", n=5)
        lantern(0.0, ln / 2 - 1.0, H.zg(1.0) + 2.2, "elfglow", 500)
        for sg in (-1, 1):
            lantern(sg * 1.5, -ln / 2 + 2.0, H.zg(0.05) + 0.3, "elfglow", 300)
    return H


def f_orc(t):
    if t < 0.4:
        return 1.0 - 0.3 * (1 - t / 0.4) ** 2
    return max(0.04, 1 - 0.96 * ((t - 0.4) / 0.6) ** 1.4)


def ship_orc(x, y):
    """Dark orc corsair: tarred and burnt strakes, blood-red top strake, spikes, bone shields, skull ram, triangular rag sails."""
    ln, wd = 40.0, 9.6
    rng = random.Random(22)
    sp = dict(ln=ln, wd=wd, depth=2.6, m=9, n_st=36, f=f_orc, lap=0.2,
              zk=lambda t: -2.6 * (1 - 0.7 * max(0, (t - 0.5) / 0.5) ** 1.5 - 0.2 * max(0, (0.3 - t) / 0.3)),
              zg=lambda t: 3.0 + 2.4 * max(0, (t - 0.7) / 0.3) ** 2 + 2.0 * max(0, (0.25 - t) / 0.25) ** 2,
              pals=["tar1", "tar0", "bark0", "tar1", "grey0", "tar1", "bark0", "tar0", "pred0"], zd=1.7, gun="tar1", stem_out=1.6, stem_up=0.5, deck_pal="bark")
    with WH.frame(WH.T(x, y, 0.9, 0)):
        H = hull(sp, rng)
        zd = H.zd
        # iron straps around the hull
        for tt in (0.2, 0.35, 0.5, 0.65, 0.8):
            for sg in (-1, 1):
                prev = None
                for s in (0.35, 0.6, 0.85, 1.0):
                    p = H.pt(tt, s, sg) + Vector((sg * 0.25, 0, 0))
                    if prev is not None:
                        lg(prev, p, 0.12, "iron", n=4, ends=False)
                    prev = p
        # spikes along the rail (outward leaning), shield wall of bone-boss shields
        for sg in (-1, 1):
            for k in range(14):
                tt = 0.1 + k * 0.058
                p = H.pt(tt, 1, sg)
                with WH.frame(WH.T(p.x + sg * 0.2, p.y, p.z + 0.15)):
                    WH.lathe((0, 0, 0), [(0, 0.28), (0.8, 0.2), (1.9, 0.0)], "iron", 6, 0.05, tilt=(0, sg * 0.45, 0), cap=False)
            for k in range(8):
                tt = 0.28 + k * 0.065
                p = H.pt(tt, 1, sg)
                shield(p.x + sg * 0.28, p.y, p.z + 0.1 - 0.0, sg, 0.9, ("pred", "bone") if k % 2 == 0 else ("tar", "pred"))
            for a, b in zip(H.ts[:-1], H.ts[1:]):
                if 0.1 < a < 0.96:
                    lg(H.pt(a, 1, sg) + Vector((0, 0, 1.1)), H.pt(b, 1, sg) + Vector((0, 0, 1.1)), 0.1, "tar1", n=5, ends=False)
        # stern castle: spiked, brazier
        cy = -ln / 2 + 5.0
        xd = H.xd(0.12) * 0.96
        plank_wall_y(xd - 0.2, cy - 4.2, cy + 4.2, zd, zd + 3.6, "tar", 0.34)
        plank_wall_y(-xd + 0.2, cy - 4.2, cy + 4.2, zd, zd + 3.6, "tar", 0.34)
        plank_wall_x(cy + 4.2, -xd + 0.3, xd - 0.3, zd, zd + 3.6, "tar", 0.34)
        plank_wall_x(-ln / 2 + 0.7, -xd * 0.8, xd * 0.8, zd, zd + 3.6, "tar", 0.3)
        plank_floor(-xd + 0.1, xd - 0.1, cy - 4.4, cy + 4.4, zd + 3.65, "bark")
        for q in (-1, 1):
            for yy in (cy - 4.2, cy - 1.4, cy + 1.4, cy + 4.2):
                WH.lathe((q * (xd - 0.2), yy, zd + 3.6), [(0, 0.3), (1.3, 0.2), (3.0, 0.0)], "iron", 6, 0.05, cap=False)
        for k in range(5):
            WH.lathe((-xd * 0.8 + k * xd * 0.4, -ln / 2 + 0.7, zd + 3.6), [(0, 0.3), (1.2, 0.2), (2.6, 0.0)], "iron", 6, 0.05, cap=False)
        # brazier + fire
        WH.lathe((0, cy, zd + 3.65), [(0, 0.3), (0.8, 0.35), (1.1, 0.9), (1.4, 0.95)], "iron", 10, 0.02, cap=False)
        cub((0, cy, zd + 5.0), (1.4, 1.4, 0.8), "fire")
        WH.candle(0, cy, zd + 5.2, 1500, (1.0, 0.4, 0.12))
        for k in range(4):
            lg((0.4, cy + 0.2, zd + 5.3), (0.4 + (k - 1.5) * 0.25, cy + 0.2, zd + 6.8 + k * 0.2), 0.1, "ember", n=4, ends=False)
        for a in (-1, 1):                                                   # red war banner poles
            lg((a * 2.8, -ln / 2 + 1.2, zd + 3.6), (a * 2.8, -ln / 2 + 1.2, zd + 11.5), 0.15, "tar0", n=6)
            sail_obj(f"banner {a}", SM["orc"], (a * 2.8, -ln / 2 + 1.2, zd + 8.0), (a * 2.8 + 0.05, -ln / 2 + 1.2, zd + 8.0), (a * 2.8, -ln / 2 + 1.2, zd + 11.2), (a * 2.8, -ln / 2 + 1.2, zd + 11.2), 0.9, bd=(1, 0, 0), nu=2, nv=8, seed=4, edge_ropes=False, jag=0.5)
        # skull ram at the bow
        bz = H.zg(1.0)
        lg((0, ln / 2 - 4.0, bz - 0.6), (0, ln / 2 + 4.6, bz + 0.1), 0.62, "tar0", r1=0.35, n=8, bow=0.05)
        lg((0, ln / 2 + 3.8, bz + 0.05), (0, ln / 2 + 6.4, bz + 0.1), 0.42, "iron", r1=0.08, n=6, ends=False)
        for k in range(3):
            lg((0, ln / 2 + 2.6 + k * 0.7, bz - 0.0), (0, ln / 2 + 2.6 + k * 0.7 + 0.15, bz + 0.0), 0.56 - k * 0.07, "iron", n=8, ends=False)
        # skull on the stem
        with WH.frame(WH.T(0, ln / 2 + 2.0, bz + 0.5, 0)):
            WH.lathe((0, 0, 0), [(0, 0.5), (0.5, 0.9), (1.1, 1.0), (1.7, 0.8), (2.1, 0.3)], "bone1", 10, 0.04, tilt=(0, 0, 0))
            cub((0, 0.7, 0.2), (1.2, 0.9, 0.55), "bone1")
            for q in (-1, 1):
                cub((q * 0.45, 0.75, 1.0), (0.45, 0.4, 0.5), "dark")
                lg((q * 0.4, 0.9, -0.1), (q * 0.55, 1.7, -1.1), 0.14, "bone1", r1=0.03, n=5, ends=False)
            cub((0, 0.96, 0.5), (0.2, 0.2, 0.3), "dark")
        lg((0, ln / 2 - 0.5, bz + 0.4), (0, ln / 2 + 2.0, bz + 1.3), 0.35, "tar0", n=7)
        # masts: raked, two triangular rag sails + jib
        tops = []
        for tf, mh, wb, seed in ((-0.12, 36.0, 12.0, 1), (0.2, 30.0, 10.0, 2)):
            my = tf * ln
            top = mast(my, zd - 0.3, mh, 0.62, 0.28, "tar0", lean=0.05)
            tops.append((my, mh, top))
            zb, zt = zd + 5.0, zd + mh * 0.95
            sail_obj(f"orc sail {seed}", SM["orc"], (-wb / 2, my + 0.6, zb), (wb / 2, my + 0.6, zb), (-0.1, my - mh * 0.045, zt), (0.1, my - mh * 0.045, zt), 2.4, nu=20, nv=16, jag=0.7, seed=seed, rr=0.07)
            lg((-wb / 2 - 1.2, my + 0.6, zb), (wb / 2 + 1.2, my + 0.6, zb), 0.26, "tar1", r1=0.15, n=6, bow=0.05)
            lg((wb / 2 + 1.2, my + 0.6, zb), (-wb / 2 - 1.2, my + 0.6, zb), 0.26, "tar1", r1=0.15, n=6, bow=0.05)
            for q in (-1, 1):
                rope((q * (wb / 2 + 1.2), my + 0.6, zb), (q * (wd / 2 - 0.4), my - 5.0, H.zg(0.5) + 0.2), 0.06, 0.2)
            shrouds(my, zd + mh * 0.7, 0, wd, H.zg(0.5) + 0.2, 1.8, 6)
            cub((0, my, zd + mh * 0.9), (1.6, 1.6, 0.4), "tar1")
            WH.lathe((0, my - mh * 0.05, zd + mh), [(0, 0.12), (0.7, 0.12), (1.0, 0.0)], "iron", 5, 0.0, cap=False)
        A, B, C = Vector((0, ln / 2 + 4.0, bz + 0.6)), Vector((0, tops[1][0] + 0.2, zd + tops[1][1] * 0.85)), Vector((0, ln / 2 - 3.0, zd + 2.5))
        sail_obj("orc jib", SM["orc"], C, A, C.lerp(B, 0.99), B, 1.6, bd=(1, 0, 0), nu=12, nv=12, jag=0.4, seed=7, rr=0.055)
        rope(Vector((0, tops[1][0], zd + tops[1][1] * 0.97)), A, 0.07, 0.3)
        rope(Vector((0, tops[0][0], zd + tops[0][1] * 0.97)), Vector((0, tops[1][0], zd + tops[1][1] * 0.97)), 0.07, 0.3)
        rope(Vector((0, ln / 2 + 2.0, bz + 2.6)), Vector((0, tops[1][0], zd + tops[1][1] * 0.97)), 0.07, 0.4, "iron")   # skull stay, ends on the foremast head
        rope(Vector((0, tops[0][0], zd + tops[0][1] * 0.97)), Vector((0, -ln / 2 - 0.8, H.zg(0) + 3.0)), 0.07, 0.3)
        # oars through ports, grappling hooks
        for sg in (-1, 1):
            for k in range(8):
                tt = 0.2 + k * 0.07
                pb = H.pt(tt, 0.62, sg)
                a = pb + Vector((-sg * 0.8, -0.3, 0.8))
                b = pb + Vector((sg * 3.8, -0.4 - (k % 3) * 0.3, -1.4 - 0.4 * (k % 2)))
                oar(a, b, 3.2, "tar1", 0.55)
                cub(pb + Vector((sg * 0.05, 0, 0)), (0.45, 0.5, 0.5), "iron")
        barrel(3.0, ln * 0.05, zd, 3.2, 1.0)
        barrel(-3.2, ln * 0.09, zd, 3.2, 1.0)
        cub((0, ln * 0.02, zd + 0.45), (3.0, 3.4, 0.9), "tar0")
        coil(2.9, -ln * 0.08, zd, 1.2, 5)
        anchor(H.xd(0.84) + 0.3, ln / 2 - 5.0, zd + 1.1, 0.9, 1.0)
    return H


def f_fish(t):
    if t < 0.4:
        return 1 - 0.32 * (1 - t / 0.4) ** 2
    return max(0.05, 1 - 0.95 * ((t - 0.4) / 0.6) ** 1.8)


def net_sheet(o, u, v, nu, nv, sag=0.0, r=0.025, floats=0):
    """Hanging net: lines along u and v (vectors) from origin o, sagging in the middle."""
    o, u, v = Vector(o), Vector(u), Vector(v)

    def P(a, b):
        return o + u * a + v * b - Vector((0, 0, sag * math.sin(math.pi * a) * (b if b < 1 else 1)))
    for i in range(nu + 1):
        for j in range(nv):
            rope(P(i / nu, j / nv), P(i / nu, (j + 1) / nv), r)
    for j in range(nv + 1):
        for i in range(nu):
            rope(P(i / nu, j / nv), P((i + 1) / nu, j / nv), r)
    for i in range(floats):
        p = P((i + 0.5) / floats, 0)
        WH.lathe((p.x, p.y, p.z - 0.2), [(0, 0.1), (0.25, 0.22), (0.55, 0.2), (0.75, 0.0)], "pine1", 7, 0.03)


def fish_obj(x, y, z, rot=0.0, s=1.0):
    with WH.frame(WH.T(x, y, z, rot)):
        WH.lathe((0, 0, 0), [(0, 0.01), (0.3 * s, 0.25 * s), (0.8 * s, 0.4 * s), (1.3 * s, 0.3 * s), (1.7 * s, 0.1 * s), (1.85 * s, 0.01)], "fish1", 8, 0.02, tilt=(math.pi / 2, 0, 0))
        cub((0, -0.1 * s, 0), (0.05, 0.5 * s, 0.7 * s), "fish0")


def basket(x, y, z, r=1.0, h=1.2, fill=None):
    WH.lathe((x, y, z), [(0, r * 0.7), (h * 0.5, r * 0.95), (h, r)], "straw1", 10, 0.04, cap=False)
    WH.lathe((x, y, z + h), [(-0.08, r), (0.06, r)], "straw0", 10, 0.01, cap=False)
    if fill:
        for k in range(fill):
            fish_obj(x + R.uniform(-0.4, 0.4), y + R.uniform(-0.4, 0.4), z + h * 0.7 + k * 0.08, R.uniform(0, 6), 0.55)


def boat_fishing(x, y):
    """Clinker fishing boat: pine strakes with blue sheer strake, cuddy, stubby mast with patched gaff sail, nets over the side."""
    ln, wd = 17.0, 6.0
    rng = random.Random(30)
    sp = dict(ln=ln, wd=wd, depth=1.8, m=7, n_st=26, f=f_fish, lap=0.14,
              zk=lambda t: -1.8 * (1 - 0.75 * max(0, (t - 0.5) / 0.5) ** 1.6 - 0.2 * max(0, (0.3 - t) / 0.3)),
              zg=lambda t: 2.5 + 1.2 * max(0, (t - 0.75) / 0.25) ** 2 + 0.4 * max(0, (0.3 - t) / 0.3) ** 2,
              pals=["pine1", "pine0", "pine1", "pine2", "pine1", "pblue1", "pblue0"], zd=0.35, gun="oak1", open=True, stem_out=0.6, stem_up=0.6)
    with WH.frame(WH.T(x, y, 0.95, 0)):
        H = hull(sp, rng)
        zd = H.zd
        plank_floor(-1.9, 1.9, -5.2, 5.0, zd + 0.05, "grey", 0.8)
        for k in range(3):                                                      # thwarts
            yy = -3.2 + k * 3.4
            w = H.xd(yy / ln + 0.5)
            cub((0, yy, 1.1), (2 * w, 0.8, 0.2), "oak0")
            for sg in (-1, 1):
                cub((sg * (w - 0.3), yy, 0.7), (0.3, 0.6, 0.9), "oak1")
        # cuddy at the bow
        cy = ln / 2 - 4.2
        for q in (-1, 1):
            plank_wall_y(q * 1.9, cy - 1.8, cy + 1.8, zd, zd + 2.6, "pine", 0.25)
        plank_wall_x(cy - 1.8, -1.9, 1.9, zd, zd + 2.6, "pine", 0.25)
        for q in (-1, 1):
            for k in range(8):
                cub((q * 1.0, cy - 1.8 + k * 0.5 + 0.2, zd + 3.0), (2.15, 0.46, 0.14), pv("grey"), rot=(0, q * 0.3, 0))
        cub((0, cy - 1.85, zd + 1.2), (0.8, 0.12, 1.4), "dark")
        # mast, boom, patched gaff sail (lowered half way), stay, shrouds
        my = 1.8
        mast(my, zd, 13.5, 0.38, 0.2, "oak0")
        z0 = zd + 2.4
        sail_obj("fishing sail", SM["fish"], (0, my - 4.6, z0 + 0.2), (0, my + 0.1, z0 + 0.2), (0, my - 2.3, z0 + 10.0), (0, my + 0.1, z0 + 10.0), 1.2, bd=(1, 0, 0), nu=14, nv=14, seed=2, rr=0.06)
        lg((0, my - 5.8, z0 + 0.2), (0, my + 0.2, z0 + 0.4), 0.2, "oak1", r1=0.12, n=6)
        lg((0, my - 2.3, z0 + 10.0), (0, my - 5.2, z0 + 8.0), 0.12, "oak1", n=5)
        lg((0, my - 5.4, z0 + 0.15), (0, my - 5.4, z0 - 0.0), 0.05, "oak1", n=4)
        for q in (-1, 1):
            rope((q * 0.25, my, zd + 12.5), (q * (wd / 2 - 0.4), my - 0.8, 2.3), 0.05)
            rope((q * 0.25, my, zd + 12.5), (q * (wd / 2 - 0.4), my + 1.8, 2.3), 0.05)
        rope((0, my, zd + 13.0), (0, ln / 2 + 0.2, H.zg(1.0) + 0.5), 0.05, 0.25)
        rope((0, my, zd + 13.0), (0, -ln / 2 - 0.2, H.zg(0) + 0.6), 0.05, 0.25)
        # net hung over the starboard side, floats on its head rope, lead weights
        net_sheet((2.5, -4.0, 2.4), Vector((0, 8.5, 0)), Vector((0.5, 0, -4.0)), 1, 1, 0, 0.001)
        nu, nv = 12, 5
        o = Vector((H.xd(0.45) + 0.05, -4.2, 2.45))
        for i in range(nu + 1):
            for j in range(nv):
                a = o + Vector((0.5 * j / nv, i * 8.4 / nu, -j * 3.2 / nv - 0.12 * math.sin(i)))
                b = o + Vector((0.5 * (j + 1) / nv, i * 8.4 / nu, -(j + 1) * 3.2 / nv - 0.12 * math.sin(i)))
                rope(a, b, 0.022)
        for j in range(nv + 1):
            for i in range(nu):
                a = o + Vector((0.5 * j / nv, i * 8.4 / nu, -j * 3.2 / nv - 0.12 * math.sin(i)))
                b = o + Vector((0.5 * j / nv, (i + 1) * 8.4 / nu, -j * 3.2 / nv - 0.12 * math.sin(i + 1)))
                rope(a, b, 0.022)
        rope(o, o + Vector((0, 8.4, 0)), 0.06)
        for i in range(0, nu + 1, 2):
            p = o + Vector((0.1, i * 8.4 / nu, 0.2))
            WH.lathe((p.x, p.y, p.z), [(0, 0.1), (0.25, 0.25), (0.55, 0.22), (0.8, 0.0)], "pine1", 7, 0.03)
        # net heap on the stern, crates and baskets
        for k in range(70):
            c = Vector((R.uniform(-1.3, 1.3), R.uniform(-6.4, -4.4), zd + R.uniform(0.2, 1.2)))
            rope(c, c + Vector((R.uniform(-1, 1), R.uniform(-1, 1), R.uniform(-0.2, 0.3))), 0.04)
        for k in range(10):
            p = Vector((R.uniform(-1.2, 1.2), R.uniform(-6.4, -4.4), zd + 0.5))
            WH.lathe((p.x, p.y, p.z), [(0, 0.1), (0.25, 0.25), (0.55, 0.22), (0.8, 0.0)], "pine1", 7, 0.03)
        basket(1.0, -1.2, zd + 0.05, 1.0, 1.2, 4)
        basket(-1.1, 1.4, zd + 0.05, 0.9, 1.1, 3)
        cub((1.2, 2.2, zd + 0.5), (1.8, 1.3, 0.9), "oak1")
        for k in range(5):
            fish_obj(1.2 + R.uniform(-.5, .5), 2.2 + R.uniform(-.4, .4), zd + 1.0 + k * 0.03, R.uniform(0, 6), 0.7)
        barrel(-1.3, -2.8, zd, 2.2, 0.8)
        # drying fish line, lantern, oars shipped, rudder tiller
        rope((-1.9, cy + 1.7, zd + 3.2), (-1.9, 0.5, 5.2), 0.03, 0.3)
        lg((0, -ln / 2 - 0.2, zd), (0, -ln / 2 - 0.2, zd + 3.0), 0.1, "oak0", n=5)
        lantern(0, -ln / 2 - 0.2, zd + 3.0, "lamp", 220)
        oar((-2.1, 1.5, 1.8), (-2.4, -4.6, 1.5), 2.2, "oak1", 0.45)
        lg((0.0, -ln / 2 - 0.3, 1.4), (0.0, -ln / 2 - 2.3, 1.7), 0.12, "oak0", n=5, ends=False)
        cub((0, -ln / 2 - 0.5, -0.7), (0.3, 1.0, 3.2), "oak1")
    return H


def f_row(t):
    if t < 0.45:
        return 1 - 0.35 * (1 - t / 0.45) ** 2
    return max(0.05, 1 - 0.95 * ((t - 0.45) / 0.55) ** 1.6)


def boat_row(x, y, seed=1, with_net=False):
    ln, wd = 12.0, 4.4
    rng = random.Random(seed)
    sp = dict(ln=ln, wd=wd, depth=1.0, m=5, n_st=22, f=f_row, lap=0.11,
              zk=lambda t: -1.0 * (1 - 0.7 * max(0, (t - 0.5) / 0.5) ** 1.6 - 0.2 * max(0, (0.3 - t) / 0.3)),
              zg=lambda t: 1.45 + 0.8 * max(0, (t - 0.8) / 0.2) ** 2 + 0.4 * max(0, (0.25 - t) / 0.25) ** 2,
              pals=["oak2", "oak1", "oak2", "oak1", "pgreen1"], zd=-0.4, gun="oak1", open=True, stem_out=0.5, stem_up=0.5)
    with WH.frame(WH.T(x, y, 0.55, 0)):
        H = hull(sp, rng)
        plank_floor(-1.0, 1.0, -3.0, 2.2, -0.35, "grey", 0.7)
        for k in range(3):
            yy = -2.4 + k * 2.3
            w = H.xd(yy / ln + 0.5)
            cub((0, yy, 0.35), (2 * w, 0.7, 0.14), "oak0")
        cub((0, -ln * 0.43, 0.2), (1.9, 1.3, 0.14), "oak0")
        for q in (-1, 1):
            p = H.pt(0.46, 1, q)
            cub(p + Vector((0, 0, 0.12)), (0.3, 0.8, 0.25), "oak0")
            lg(p + Vector((0, 0, 0.3)), p + Vector((0, 0, 0.9)), 0.07, "iron", n=4, ends=False)
            oar(p + Vector((-q * 1.9, -0.2, 0.7)), p + Vector((q * 3.6, -0.1 - q * 0.3, -0.4)), 2.6, "oak1", 0.45)
        coil(0.4, ln * 0.2, -0.3, 0.8, 4)
        WH.lathe((-0.5, 3.0, -0.35), [(0, 0.35), (0.5, 0.5)], "oak1", 8, 0.04, cap=False)
        cub((0, ln / 2 - 0.6, 1.1), (0.14, 0.14, 0.6), "iron")
        if with_net:
            for k in range(30):
                c = Vector((R.uniform(-0.7, 0.7), R.uniform(-3, -1.2), -0.2 + R.uniform(0, 0.5)))
                rope(c, c + Vector((R.uniform(-.7, .7), R.uniform(-.7, .7), 0.1)), 0.03)
    return H


def jetty(x, y, rz=0.0, ln=34.0, wd=7.0, dz=2.6):
    """Plank jetty on log piles (axis +y, deck at dz): crossbeams, knees, bollards, ladder, drying rack, props and four fishers."""
    with WH.frame(WH.T(x, y, 0, rz)):
        for k in range(0, int(ln / 4.2) + 1):
            yy = k * 4.2
            for sg in (-1, 1):
                for dy in (0.0,):
                    lg((sg * (wd / 2 - 0.2) + R.uniform(-.1, .1), yy, -8), (sg * (wd / 2 - 0.2) + R.uniform(-.1, .1), yy, dz + 0.2), 0.55, pv("oak"), n=8, bow=0.12)
                    lg((sg * (wd / 2 + 0.2), yy + 0.6, -8), (sg * (wd / 2 + 0.1), yy + 0.6, dz - 0.7), 0.4, pv("oak"), n=7, bow=0.1)
            cub((0, yy, dz - 0.3), (wd + 0.5, 0.5, 0.5), "oak0")
            for sg in (-1, 1):
                lg((sg * (wd / 2 - 0.2), yy, dz - 1.4), (sg * (wd / 2 - 1.8), yy, dz - 0.5), 0.17, "oak1", n=5, ends=False)
        for sg in (-1, 1):                                                                 # stringers
            lg((sg * (wd / 2 - 0.2), -0.5, dz - 0.7), (sg * (wd / 2 - 0.2), ln + 0.3, dz - 0.7), 0.3, "oak1", n=6, ends=False)
        pw = 0.8
        n = int(wd / pw)
        for k in range(n):
            xs = -wd / 2 + (k + 0.5) * wd / n
            ys = [-0.4]
            while ys[-1] < ln - 3:
                ys.append(min(ln + 0.4, ys[-1] + R.uniform(3.0, 5.5)))
            ys.append(ln + 0.4)
            for a, b in zip(ys[:-1], ys[1:]):
                if b - a > 0.3:
                    cub((xs, (a + b) / 2, dz), (wd / n - 0.07, b - a - 0.05, 0.24), pv("grey"), jit=0.01)
        for sg in (-1, 1):                                                                 # kerb boards
            cub((sg * (wd / 2 + 0.05), ln / 2, dz + 0.3), (0.3, ln + 1.0, 0.45), "oak1")
        for yy in (2.0, 12.0, 22.0, ln - 1.0):                                              # bollards
            for sg in (-1, 1):
                lg((sg * (wd / 2 - 0.3), yy, dz), (sg * (wd / 2 - 0.3), yy, dz + 1.5), 0.32, "oak0", n=7, bow=0)
                WH.lathe((sg * (wd / 2 - 0.3), yy, dz + 1.45), [(0, 0.34), (0.3, 0.4)], "iron", 7, 0.01, cap=True)
        # lantern post, props
        lg((-wd / 2 + 0.5, ln - 0.5, dz), (-wd / 2 + 0.5, ln - 0.5, dz + 7.0), 0.2, "oak0", n=6)
        lg((-wd / 2 + 0.5, ln - 0.5, dz + 6.8), (-wd / 2 + 1.7, ln - 0.5, dz + 6.8), 0.1, "oak0", n=5)
        lantern(-wd / 2 + 1.7, ln - 0.5, dz + 5.6, "lamp", 900)
        barrel(-2.2, 6.0, dz + 0.12, 3.0, 0.95)
        barrel(-2.0, 7.7, dz + 0.12, 3.0, 0.95)
        cub((2.3, 4.5, dz + 1.1), (2.0, 2.0, 2.0), "oak2")
        cub((2.3, 4.5, dz + 3.0), (1.6, 1.6, 1.6), "oak1")
        coil(1.7, 10.0, dz + 0.1, 1.1, 5)
        basket(-1.9, 14.6, dz + 0.12, 1.0, 1.2, 5)
        basket(2.0, 16.8, dz + 0.12, 0.9, 1.1, 4)
        # drying rack with fish and nets
        for sx in (-1, 1):
            lg((sx * 2.8, 24.0, dz), (sx * 2.8, 24.0, dz + 7.0), 0.2, "oak0", n=6)
        lg((-2.9, 24.0, dz + 6.8), (2.9, 24.0, dz + 6.8), 0.14, "oak1", n=5, ends=False)
        lg((-2.9, 24.0, dz + 3.5), (2.9, 24.0, dz + 3.5), 0.12, "oak1", n=5, ends=False)
        for k in range(7):
            p = Vector((-2.2 + k * 0.75, 24.0, dz + 3.4))
            rope(p, p - Vector((0, 0, 0.9)), 0.02)
            fish_obj(p.x, p.y, p.z - 2.8, 0.0, 0.9)
        for q in (-1, 1):
            pass
        nu, nv = 11, 5
        o = Vector((-2.8, 24.15, dz + 6.7))
        for i in range(nu + 1):
            for j in range(nv):
                a = o + Vector((i * 5.6 / nu, 0.0, -j * 2.6 / nv - 0.1 * math.sin(i)))
                rope(a, a + Vector((0, 0.0, -2.6 / nv)), 0.02)
        for j in range(nv + 1):
            for i in range(nu):
                a = o + Vector((i * 5.6 / nu, 0.0, -j * 2.6 / nv - 0.1 * math.sin(i)))
                b = o + Vector(((i + 1) * 5.6 / nu, 0.0, -j * 2.6 / nv - 0.1 * math.sin(i + 1)))
                rope(a, b, 0.02)
        # ladder down on the +x side
        for sg in (-0.45, 0.45):
            lg((wd / 2 + 0.1 + sg * 0.2, 18.0 + sg, dz - 0.1), (wd / 2 + 0.7 + sg * 0.2, 18.0 + sg, -3.2), 0.12, "oak1", n=5, ends=False)
        for k in range(7):
            z = dz - 0.5 - k * 0.55
            cub((wd / 2 + 0.3 + (dz - z) * 0.07, 18.0, z), (0.2, 1.1, 0.12), "oak1")
        # fishers
        person(-1.2, 28.5, dz + 0.12, math.pi * 0.0, "stand", "tblue", "tgrey", "straw", seed=1, hold="up")     # carries a basket
        basket(-0.4, 29.1, dz + 5.2, 0.5, 0.55, 2)
        person(wd / 2 - 0.9, 32.2, dz + 0.12, 0.0, "sit", "tgreen", "tbrown", "hood", seed=2)                       # angler at the end, legs over the water
        lg((wd / 2 - 0.5, 33.2, dz + 3.0), (wd / 2 + 3.5, 40.0, dz + 7.2), 0.07, "bark1", r1=0.03, n=4, ends=False)
        rope((wd / 2 + 3.5, 40.0, dz + 7.2), (wd / 2 + 3.4, 40.4, 0.0), 0.01, 0.4)
        cub((wd / 2 + 3.4, 40.4, 0.0), (0.2, 0.2, 0.2), "oak0")
        person(-wd / 2 + 0.8, 18.5, dz + 0.12, math.pi * 0.5, "haul", "tred", "tbrown", "cap", seed=3)             # hauls a rope
        rope((-wd / 2 - 0.5, 18.8, dz + 1.4), (-wd / 2 - 3.5, 18.5, 0.3), 0.06, 0.6)
        person(1.8, 12.5, dz + 0.12, math.pi * -0.5, "kneel", "tbrown", "tgrey", "straw", seed=4)                    # gutting fish
        cub((3.3, 12.5, dz + 0.45), (1.4, 1.1, 0.14), "oak1")
        fish_obj(3.2, 12.2, dz + 0.6, 1.2, 0.8)
        fish_obj(3.5, 12.9, dz + 0.6, 0.2, 0.7)
    return None


# ------------------------------------------------------------------------------------------------ scene
def water(cx, cy, hx, hy, cell=2.5):
    nxs, nys = int(2 * hx / cell), int(2 * hy / cell)
    xs = np.linspace(cx - hx, cx + hx, nxs + 1)
    ys = np.linspace(cy - hy, cy + hy, nys + 1)
    X, Y = np.meshgrid(xs, ys)
    Z = 0.16 * np.sin(X * 0.21 + Y * 0.13) + 0.1 * np.sin(X * 0.47 - Y * 0.35 + 1.0) + 0.05 * np.sin(X * 0.9 + Y * 0.7 + 2.0)
    verts = np.stack([X, Y, Z], axis=-1).reshape(-1, 3).tolist()
    W = nxs + 1
    faces = [[j * W + i, j * W + i + 1, (j + 1) * W + i + 1, (j + 1) * W + i] for j in range(nys) for i in range(nxs)]
    me = bpy.data.meshes.new("water")
    me.from_pydata(verts, [], faces)
    for f in me.polygons:
        f.use_smooth = True
    me.materials.append(WH.mat("water0"))
    o = bpy.data.objects.new("water", me)
    bpy.context.scene.collection.objects.link(o)
    base = bpy.data.meshes.new("sea")
    base.from_pydata([(-6000, -6000, -0.32), (6000, -6000, -0.32), (6000, 6000, -0.32), (-6000, 6000, -0.32)], [], [[0, 1, 2, 3]])
    base.materials.append(WH.mat("water0"))
    bpy.context.scene.collection.objects.link(bpy.data.objects.new("sea", base))


ANCH = {
    "human": (0, 0), "elf": (260, 0), "orc": (520, 0), "fishing": (780, 0), "rowboat": (1040, 0),
}


def build_main():
    sail_mats()
    WH.seed(1)
    for name, fn, args in (("human", ship_human, ANCH["human"]), ("elf", ship_elf, ANCH["elf"]), ("orc", ship_orc, ANCH["orc"]),
                           ("fishing", boat_fishing, ANCH["fishing"]), ("rowboat", boat_row, ANCH["rowboat"])):
        p = WH.newpart(name)
        R.seed(sum(map(ord, name)))
        with WH.using(p):
            fn(*args)
    j = WH.newpart("jetty")
    R.seed(77)
    with WH.using(j):
        jetty(1300, -17, 0.0)


def build_lineup():
    for name, fn, args in (("lh", ship_human, (0, -700)), ("le", ship_elf, (72, -700)), ("lo", ship_orc, (140, -700)),
                           ("lf", boat_fishing, (188, -700)), ("lr", boat_row, (216, -700))):
        p = WH.newpart(name)
        R.seed(sum(map(ord, name)))
        with WH.using(p):
            fn(*args)


def build_harbour(hx, hy):
    """Harbour: land + stone quay on the west, jetty running east, boats alongside, big ships on the roads."""
    ground = WH.newpart("harbour land", bevel=False)
    with WH.using(ground):
        WH.cuboid((hx - 80, hy + 5, 1.2), (110, 130, 3.4), "earth1", axis="x")
        WH.cuboid((hx - 80, hy + 5, 2.95), (110, 130, 0.3), "ground")
    q = WH.newpart("quay")
    R.seed(5)
    with WH.using(q):
        for k in range(7):
            for i in range(int(60 / 3.2)):
                cub((hx - 25.3 + 0.0, hy - 27 + i * 3.2 + (k % 2) * 1.6 + 1.6, 0.0 + k * 0.42 - 0.2), (1.6, 3.1, 0.4), pv("stone"), jit=0.02)
        for k in range(10):
            lg((hx - 26, hy - 24 + k * 6.5, 3.2), (hx - 26, hy - 24 + k * 6.5, 4.7), 0.35, "oak0", n=7, bow=0)
    sh = WH.newpart("harbour stuff")
    R.seed(9)
    with WH.using(sh):
        for k in range(6):                                           # crates and barrels on the quay
            cub((hx - 33 + (k % 3) * 2.3, hy - 4 + (k // 3) * 2.4, 4.6 + (k % 2) * 0.5), (2.0, 2.0, 2.0), pv("oak"))
        barrel(hx - 31, hy + 4.5, 3.1, 3.2, 1.0)
        barrel(hx - 29, hy + 6.0, 3.1, 3.2, 1.0)
        for k in range(14):                                          # stacked logs
            lg((hx - 38, hy + 20 + (k % 5) * 1.0, 3.3 + (k // 5) * 0.8), (hx - 30, hy + 20 + (k % 5) * 1.0, 3.3 + (k // 5) * 0.8), 0.45, "bark1", n=7, bow=0.05)
    jt = WH.newpart("harbour jetty")
    R.seed(77)
    with WH.using(jt):
        jetty(hx - 24, hy - 8, -math.pi / 2, ln=44.0, wd=7.0)
    for name, fn, args in (("hf", boat_fishing, (hx - 5, hy - 22)), ("hr1", boat_row, (hx - 8, hy + 1)), ("hr2", boat_row, (hx + 4, hy + 3.6)),
                           ("hs", ship_human, (hx + 32, hy + 72)), ("he", ship_elf, (hx + 32, hy + 130)), ("ho", ship_orc, (hx + 32, hy + 18))):
        p = WH.newpart(name)
        R.seed(sum(map(ord, name)))
        with WH.using(p):
            fn(*args)


def orbit(c, d, dist, ez, tz=None, tx=0.0):
    c = Vector(c)
    d = Vector(d).normalized()
    return (c.x + d.x * dist + tx, c.y + d.y * dist, ez), (c.x + tx, c.y, tz if tz is not None else ez * 0.5)


# name -> (center, dists front/side/rear/threeq, eye z, target z, lens)
VIEWS = {
    "human": ((0, 0), (105, 115, 105, 110), 14, 15, 40),
    "elf": ((260, 0), (75, 80, 75, 78), 13, 12, 40),
    "orc": ((520, 0), (72, 82, 72, 78), 12, 11, 40),
    "fishing": ((780, 0), (34, 36, 34, 34), 7, 5, 40),
    "rowboat": ((1040, 0), (22, 24, 22, 22), 5, 1, 40),
}
DIRS = {"front": (0, 1), "side": (1, 0), "rear": (0, -1), "threeq": (0.62, 0.78)}


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    WH._MATS.clear()
    WH.PARTS.clear()
    s = bpy.context.scene
    IM.cycles(s, 1500, 1000, 40 if DRAFT else 110)
    s.cycles.max_bounces = 6
    s.cycles.use_adaptive_sampling = True
    s.cycles.adaptive_threshold = 0.03
    IM.sky(s, sun_dir=(0.7, -0.25, 0.75), sun=4.2, sky_col=(0.55, 0.64, 0.78), strength=0.9, warm=(1.0, 0.9, 0.75), angle=2.5)
    s.view_settings.exposure = 0.0
    add_mats()
    water(520, -330, 900, 900, 4.0)
    want = ARGV or ["human", "elf", "orc", "fishing", "rowboat", "jetty", "harbour", "lineup"]
    build_main()
    if "harbour" in want:
        build_harbour(0, 1500)
        water(0, 1500, 320, 320, 3.0)
    if "lineup" in want:
        build_lineup()
    WH.flush()
    W, H_ = (750, 500) if DRAFT else (1500, 1000)
    pre = "draft-" if DRAFT else ""
    for k in want:
        if k in VIEWS:
            c, dists, ez, tz, lens = VIEWS[k]
            for (nm, d), dist in zip(DIRS.items(), dists):
                eye, tgt = orbit(c, d, dist, ez, tz)
                WH.camera(OUT / f"{pre}{k}-{nm}.png", eye, tgt, lens, W, H_)
        elif k == "jetty":
            for nm, eye, tgt in (("three-quarter", (1300 + 26, -17 + 52, 13), (1300, -17 + 24, 5)), ("side", (1300 + 40, -17 + 24, 8), (1300, -17 + 24, 5)),
                                 ("end", (1300, -17 + 70, 9), (1300, -17 + 28, 4)), ("rear", (1300 - 6, -17 - 20, 10), (1300, -17 + 22, 5))):
                WH.camera(OUT / f"{pre}jetty-{nm}.png", eye, tgt, 40, W, H_)
        elif k == "harbour":
            WH.camera(OUT / f"{pre}harbour.png", (160, 1500 + 72, 20), (30, 1500 + 72, 8), 24, W, H_)
        elif k == "lineup":
            WH.camera(OUT / f"{pre}lineup.png", (105, -880, 24), (105, -700, 9), 24, 1800 if not DRAFT else 900, 700 if not DRAFT else 350)


main()
