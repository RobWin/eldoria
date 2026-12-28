"""Volcano adventure modules of the RobelioR rock kit, ENV-664..ENV-683 (sibling of robelior_rock.py, like robelior_cone.py).

Registered through entries(rr) at the end of robelior_rock.MODULES; built, checked and exported by robelior_rock.py.
Frame: studs, front = -Y, pivot = middle of the footprint on the underside (FIXED_XY), footprint on the 16 stud grid.
Conventions shared by the set (docs/maps/ROBELIOR-VOLCANO-ADVENTURE.md):
  walkable tops lie at z = 16 (ledge, ledge path, end of the stairs), so a level is always "place at level - 16";
  tunnel pieces have their floor at z = TF = 2 and are placed at level - 2;
  lava ports: centre of a footprint side, lava bed z = 0.6, half width 6.2 (same as ENV-610), so pieces chain without a gap.
Proxies named lava-* are hazard volumes, every other proxy is solid.
"""
from __future__ import annotations

import math

from mathutils import Matrix, Vector

RR = None
VOLC = {"dark": "#17181D", "mid": "#34363E", "light": "#666872"}      # dark basalt of the massif
ASH = {"dark": "#443C35", "mid": "#73685B", "light": "#9E907C"}       # trodden ash: the walkable route must read
STEP = {"dark": "#38322E", "mid": "#6A6056", "light": "#9A8D7B"}
PAD = {"dark": "#4A4036", "mid": "#6E6050", "light": "#93826B"}
IRON = {"dark": "#2B2523", "mid": "#54453D", "light": "#84695A"}
TF, TW, TH = 2.0, 8.0, 16.0          # tunnel: floor height, half clear width, clear height above the floor
PORT = 6.2
FIRST_ID = 664


def cell(w, d, h=1e9, extra=None):
    """Clamp into the nominal footprint: neighbours meet flush and the pivot stays exact."""
    def f(p):
        q = Vector((max(-w / 2, min(w / 2, p.x)), max(-d / 2, min(d / 2, p.y)), max(0.0, min(h, p.z))))
        return extra(q) if extra else q
    return f


def _closed(P):
    """True if every edge of the last shell in P has exactly two triangles."""
    t0, t1, _v0, _v1 = P.chunks[-1]
    n = {}
    for t in P.T[t0:t1]:
        for a, b in zip(t, t[1:] + t[:1]):
            n[min(a, b), max(a, b)] = n.get((min(a, b), max(a, b)), 0) + 1
    return all(c == 2 for c in n.values())


def rock(P, rng, size, loc, rot=(0, 0, 0), pal=None, **kw):
    """Rock chunk; a degenerate or open shell is thrown away and drawn again, so no wall piece is ever missing."""
    kw.setdefault("jag", 0.07)
    kw.setdefault("cuts", 3)
    for _ in range(12):
        n = len(P.chunks)
        RR.R(P, rng, size, loc, rot, pal=pal or VOLC, **kw)
        if len(P.chunks) > n:
            if _closed(P):
                return
            t0, _t1, v0, _v1 = P.chunks.pop()
            del P.T[t0:], P.col[t0:], P.V[v0:]
        else:
            P.skipped -= 1
    raise RuntimeError(f"no closed rock chunk at {tuple(loc)}")


def trim(m):
    """Flush sides: rock faces that bulge past the nominal footprint are pulled back to it (exact snapping, centred pivot)."""
    for role, p in m.parts.items():
        o = 0.3 if role.startswith("Lava") else 0.0        # lava overlaps the next piece by 0.3 studs at the ports
        w, d = m.nominal[0] / 2 + o, m.nominal[1] / 2 + o
        p.V = [Vector((max(-w, min(w, v.x)), max(-d, min(d, v.y)), max(0.0, v.z))) for v in p.V]


def slab(P, rng, lo, hi, pal=None, **kw):
    """Plain filling block with exact faces."""
    size = tuple(hi[i] - lo[i] for i in range(3))
    kw.setdefault("bevel", 0.4)
    RR.R(P, rng, size, ((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2]), pal=pal or VOLC, jag=0.0, cuts=0, bulge=0.0, poke=False, **kw)


def relief(P, rng, w, d, h, side, depth=3.6, course=(9.0, 13.0), widths=(9.0, 14.0), z0=0.0, clamp=None):
    """Broken rock blocks along one side: side 0 = front (-Y), 1 = right (+X), 2 = back, 3 = left. Recess up to `depth`."""
    rm = Matrix.Rotation(math.radians(90 * side), 3, "Z")
    run, dep = (w, d) if side % 2 == 0 else (d, w)
    cl = clamp or cell(w, d, h)
    z = z0
    while z < h - 1:
        ch = rng.uniform(*course)
        if h - z - ch < 0.6 * course[0]:
            ch = h - z
        x = -run / 2
        while x < run / 2 - 1:
            bw = rng.uniform(*widths)
            if run / 2 - x - bw < 0.6 * widths[0]:
                bw = run / 2 - x
            pro, dp = rng.uniform(0.0, depth), rng.uniform(7.0, 9.0)
            at = rm @ Vector((x + bw / 2, -dep / 2 + pro + dp / 2, 0))
            rock(P, rng, (bw + 1.0, dp, ch + 1.2), (at.x, at.y, z - 0.3), (rng.uniform(-3, 3), rng.uniform(-3, 3), 90 * side + rng.uniform(-5, 5)),
                 pal=VOLC if rng.random() < 0.75 else RR.BASALT, bevel=0.9, clamp=cl)
            x += bw
        z += ch


def paving(P, rng, x0, x1, y0, y1, z, pal=None, step=8.0, th=1.6):
    """Irregular flat slabs; tops between z - 0.14 and z, the collision top is z."""
    pal = pal or ASH
    ny = max(1, round((y1 - y0) / step))
    for j in range(ny):
        ya, yb = y0 + (y1 - y0) * j / ny, y0 + (y1 - y0) * (j + 1) / ny
        x = x0
        while x < x1 - 0.5:
            bw = rng.uniform(0.75, 1.35) * step
            if x1 - x - bw < 0.5 * step:
                bw = x1 - x
            t = z - rng.uniform(0.0, 0.14)
            RR.R(P, rng, (bw - 0.3, yb - ya - 0.3, th), (x + bw / 2, (ya + yb) / 2, t - th), pal=pal, jag=0.0, cuts=0, bulge=0.0, bevel=0.22, poke=False,
                 colfn=RR.facet_colfn(pal, rng, contrast=1.0, noise=0.10, top_boost=0.0))
            x += bw


# ------------------------------------------------------------------ massif
def m_massif_face(m, sides=(0,)):
    rng, P = m.rng, m.part()
    w = d = h = 32.0
    ins = 5.0
    slab(P, rng, (-w / 2 + (ins if 3 in sides else 0), -d / 2 + ins, 0), (w / 2 - (ins if 1 in sides else 0), d / 2, h))
    for s in sides:
        relief(P, rng, w, d, h, s)
    m.box("body", (-w / 2, -d / 2, 0), (w / 2, d / 2, h))


def m_massif_corner(m):
    m_massif_face(m, (0, 1))


def m_massif_cap(m):
    rng, P = m.rng, m.part()
    cl = cell(32, 32, 26)
    for x, y, sx, sy, h in ((-8, 8, 17, 17, 25), (8, 7, 18, 18, 18), (-7, -8, 19, 17, 15), (8, -8, 17, 17, 10), (1, 1, 14, 15, 23)):
        rock(P, rng, (sx, sy, h), (x, y, 0), (rng.uniform(-5, 5), rng.uniform(-5, 5), rng.uniform(-14, 14)), jag=0.1, taper=0.22, bevel=1.1, clamp=cl)
    for a in (20, 100, 190, 280, 330):
        r = math.radians(a + rng.uniform(-10, 10))
        rock(P, rng, (9, 7, rng.uniform(4, 8)), (13 * math.cos(r), 13 * math.sin(r), 0), (0, 0, a), pal=RR.BASALT, jag=0.12, clamp=cl)
    slab(P, rng, (-14, -14, 0), (14, 14, 1.6))
    m.hull("crag", [(x, y, z) for x, y in ((-15.5, -15.5), (15.5, -15.5), (15.5, 15.5), (-15.5, 15.5)) for z in (0, 6)]
           + [(-12, 12, 23), (3, 12, 21), (-12, 0, 19), (6, 0, 17)])


def m_massif_buttress(m):
    rng, P = m.rng, m.part()
    cl = cell(16, 16, 48)
    for x, y, sx, sy, h, tx, ty in ((-1, 2, 12, 11, 48, -3, 2), (4, -2, 9, 9.6, 37, -5, -3), (-4, -3, 9, 9, 28, -6, 4), (2, -5, 9, 7, 17, -6, 0), (5, 4, 7, 8, 24, 0, -5)):
        rock(P, rng, (sx, sy, h), (x, y, 0), (tx, ty, rng.uniform(-15, 15)), jag=0.07, taper=0.35, bevel=0.9, clamp=cl)
    for _ in range(5):
        rock(P, rng, (4.8, 4.4, rng.uniform(3, 6)), (rng.uniform(-6, 6), rng.uniform(-7, -4), 0), (0, 0, rng.uniform(0, 90)), pal=RR.BASALT, clamp=cl)
    slab(P, rng, (-8, -8, 0), (8, 8, 0.8))
    m.hull("pillar", [(-7, -7, 0), (7, -7, 0), (7, 7, 0), (-7, 7, 0), (-5, -1, 40), (3, -1, 40), (3, 6, 46), (-5, 6, 46)])


def m_massif_ledge(m):
    rng, P = m.rng, m.part()
    slab(P, rng, (-13, -13, 0), (13, 13, 14.6))
    for s in range(4):
        relief(P, rng, 32, 32, 14.8, s, depth=1.6, course=(14.0, 15.0), widths=(13.0, 18.0))
    paving(P, rng, -16, 16, -16, 16, 16.0)
    m.box("body", (-16, -16, 0), (16, 16, 16))


def m_ledge_path(m):
    rng, P = m.rng, m.part()
    slab(P, rng, (-16, -4, 0), (16, 8, 14.6))
    relief(P, rng, 32, 16, 14.8, 0, depth=2.0, course=(7.0, 8.0), widths=(8.0, 12.0))
    paving(P, rng, -16, 16, -8, 8, 16.0)
    for x in (-15.2, -7.6, 0.0, 7.6, 15.2):
        RR.timber(P, rng, (x, -7.3, 15.0), (x, -7.3, 20.0), 1.1, 1.1)
    for z in (17.8, 19.4):
        RR.timber(P, rng, (-16, -7.3, z), (16, -7.3, z), 0.7, 0.8, bevel=0.12)
    m.box("body", (-16, -8, 0), (16, 8, 16))
    m.box("rail", (-16, -7.9, 16), (16, -6.7, 20))
    m.deck = {"width": 14.6, "z": 16.0}


def m_basalt_stairs(m):
    rng, P = m.rng, m.part()
    n, rise, run, half = 10, 1.6, 3.2, 6.8
    for k in range(n):
        y0, top = -16 + k * run, rise * (k + 1)
        RR.R(P, rng, (2 * half + 0.6, run + 1.2, top), (0, y0 + run / 2 + 0.5, 0), (0, 0, 0), pal=STEP, jag=0.012, cuts=0, bevel=0.3, bulge=0.0, poke=False,
             colfn=RR.facet_colfn(STEP, rng, contrast=0.9, top_boost=0.18, noise=0.09), clamp=cell(32, 32, top))
    for sg in (-1, 1):
        cl = cell(32, 32, 20, lambda p, s=sg: Vector((max(p.x, half + 0.2) if s > 0 else min(p.x, -half - 0.2), p.y, p.z)))
        for k in range(4):
            y0 = -16 + 8 * k
            rock(P, rng, (10.4, 9.0, 4 * k + 5.4 + rng.uniform(0, 1.2)), (sg * 11.6, y0 + 4, 0), (0, 0, rng.uniform(-5, 5)), jag=0.05, bevel=0.8, clamp=cl)
        rock(P, rng, (6, 5, 3.4), (sg * 12.5, -13.5, 0), (0, 0, sg * 25), pal=RR.BASALT, clamp=cl)
    m.hull("ramp", [(-half, -16, 0), (half, -16, 0), (-half, 16.05, 0), (half, 16.05, 0), (-half, 16.05, 16), (half, 16.05, 16), (-half, -16, 0.3), (half, -16, 0.3)])
    for nm, a, b in (("shoulder-l", -16, -half), ("shoulder-r", half, 16)):
        m.hull(nm, [(x, y, z) for x in (a, b) for y, z in ((-16, 0), (16, 0), (-16, 5), (16, 18.5))])
    m.ramp = {"rise": rise, "run": run, "steps": n, "walk_width": 2 * half}


# ------------------------------------------------------------------ lava
def _lava_floor(m, w=32.0, d=32.0):
    slab(m.part(), m.rng, (-w / 2, -d / 2, 0), (w / 2, d / 2, 0.6), pal=RR.BASALT, bevel=0.15)
    m.box("bed", (-w / 2, -d / 2, 0), (w / 2, d / 2, 0.6))


def _bank(m, sg, y0=-16.0, y1=16.0, x_in=7.2, hmin=5.5, hmax=9.0, h_solid=6.5):
    rng, P = m.rng, m.part()
    cl = cell(32, 32, extra=lambda p: Vector((max(p.x, x_in) if sg > 0 else min(p.x, -x_in), p.y, p.z)))
    y = y0
    while y < y1 - 1:
        ln = min(rng.uniform(7.5, 10.0), y1 - y)
        if y1 - y - ln < 4:
            ln = y1 - y
        rock(P, rng, (rng.uniform(6.5, 8.0), ln + 1, rng.uniform(hmin, hmax)), (sg * 10.6, y + ln / 2, 0), (0, 0, rng.uniform(-9, 9)), bevel=0.7, clamp=cl, poke=False)
        rock(P, rng, (5, ln, rng.uniform(3, 5)), (sg * 14.0, y + ln / 2, 0), (0, 0, rng.uniform(-9, 9)), pal=RR.BASALT, bevel=0.6, clamp=cl, poke=False)
        y += ln
    m.box("bank-r" if sg > 0 else "bank-l", (x_in, y0, 0) if sg > 0 else (-15.5, y0, 0), (15.5, y1, h_solid) if sg > 0 else (-x_in, y1, h_solid))


def m_lava_turn(m):
    """Quarter turn: ports at the front (-Y) and the right (+X), centre line = arc of radius 16 round (16, -16)."""
    rng, P = m.rng, m.part()
    LV = RR.Lava(m)
    _lava_floor(m)
    arc = lambda r, a: Vector((16 - r * math.cos(math.radians(a)), -16 + r * math.sin(math.radians(a)), 0))  # noqa: E731
    pts = [(0, -16.3, 0.6, PORT)] + [(*arc(16 + w, a)[:2], 0.6, PORT + e) for a, w, e in ((22, 0.7, 0.5), (45, -0.6, 0.9), (68, 0.6, 0.4))] + [(16.3, 0, 0.6, PORT)]
    LV.flow(pts, fade=3.0, spacing=2.8)

    def radial(lo, hi):
        def f(p):
            v = Vector((p.x - 16, p.y + 16, 0))
            r = max(0.01, v.length)
            q = v * (max(lo, min(hi, r)) / r)
            return Vector((q.x + 16, q.y - 16, p.z))
        return cell(32, 32, extra=f)
    for a in (6, 24, 42, 60, 78, 88):
        c = arc(27.2, a)
        rock(P, rng, (8.4, 10.4, rng.uniform(6, 9.5)), c, (0, 0, -a), bevel=0.7, clamp=radial(23.4, 99))
    rock(P, rng, (12, 12, 11), (-11.5, 11.5, 0), (0, 0, 40), bevel=1.0, clamp=radial(23.4, 99))
    rock(P, rng, (9, 9, 7), (13, -13, 0), (0, 0, 20), bevel=0.8, clamp=radial(0.0, 8.4))
    for a, w in ((18, 1.5), (50, -2.0), (75, 1.0)):
        c = arc(16 + w, a)
        LV.plate(c.x, c.y, 1.7, 3.0, 2.4)
    for i, (a0, a1) in enumerate(((0, 30), (30, 60), (60, 90))):
        out = [arc(r, a) for r in (23.4, 28.0) for a in (a0, a1)]
        m.hull(f"bank-outer-{i + 1}", [Vector((max(-16, p.x), min(16, p.y), z)) for p in out for z in (0, 6.5)])
        m.hull(f"lava-turn-{i + 1}", [Vector((p.x, p.y, z)) for p in (arc(r, a) for r in (8.8, 23.2) for a in (a0, a1)) for z in (0.6, 2.6)])
    m.box("bank-inner", (8.5, -16, 0), (16, -8.5, 6))


def m_lava_pool(m):
    """End of a flow: port at the back (+Y), round pool closed by a ring of rocks."""
    rng, P = m.rng, m.part()
    LV = RR.Lava(m)
    _lava_floor(m)
    LV.pool((0, -2.5, 0.6), 11.0, 10.4, n=16)
    LV.flow([(0, 16.3, 0.6, PORT), (0.6, 11.5, 0.6, 6.5), (-0.4, 7.0, 0.6, 6.8), (0, 3.0, 0.6, 5.6)], fade=3.0, spacing=2.6)

    def ring(p):
        v = Vector((p.x, p.y + 2.5, 0))
        r = max(0.01, v.length)
        if r < 11.0:
            v *= 11.0 / r
        x = v.x
        if p.y > 5:
            x = max(x, 7.2) if x > 0 else min(x, -7.2)
        return Vector((x, v.y - 2.5, p.z))
    for a in range(120, 421, 30):
        r = math.radians(a)
        rock(P, rng, (8.2, 8.0, rng.uniform(4.5, 8.5)), (14.0 * math.cos(r), -2.5 + 13.4 * math.sin(r), 0), (0, 0, a + rng.uniform(-10, 10)),
             pal=VOLC if a % 60 else RR.BASALT, bevel=0.7, clamp=cell(32, 32, extra=ring), poke=False)
    for sg in (-1, 1):
        rock(P, rng, (8, 9, rng.uniform(6, 8)), (sg * 11.5, 12, 0), (0, 0, sg * 6), bevel=0.8, clamp=cell(32, 32, extra=ring))
        rock(P, rng, (7, 7, 6.5), (sg * 13, -13, 0), (0, 0, 45), bevel=0.8, clamp=cell(32, 32, extra=ring))
        m.box(f"bank-{'r' if sg > 0 else 'l'}", (min(sg * 7.4, sg * 15.5), 6, 0), (max(sg * 7.4, sg * 15.5), 16, 6))
        m.box(f"side-{'r' if sg > 0 else 'l'}", (min(sg * 11.8, sg * 15.8), -15.8, 0), (max(sg * 11.8, sg * 15.8), 6, 5))
    m.box("front", (-11.8, -15.8, 0), (11.8, -13.4, 5))
    for x, y in ((-4, -4), (4.5, -6), (1, 4)):
        LV.plate(x, y, 1.8, 3.2, 2.6)
    m.hull("lava-pool", [(10.8 * math.cos(k * math.tau / 10), -2.5 + 10.4 * math.sin(k * math.tau / 10), z) for k in range(10) for z in (0.6, 2.6)])
    m.box("lava-inflow", (-7.0, 6.0, 0.6), (7.0, 16.0, 2.6))


def m_lava_channel_pier(m):
    """Straight channel with a broad basalt island in the middle: the centre trestle of ENV-607 stands on rock, not in lava."""
    rng, P = m.rng, m.part()
    LV = RR.Lava(m)
    _lava_floor(m)
    for sg in (-1, 1):
        _bank(m, sg, x_in=7.6)
    LV.flow([(0, 16.3, 0.6, PORT), (0, 13.6, 0.6, 6.4), (0, 10.4, 0.6, 5.4)], fade=2.0, spacing=3.6)
    for sg in (-1, 1):
        LV.flow([(sg * 2.6, 12.0, 0.6, 2.8), (sg * 4.9, 7.5, 0.6, 2.4), (sg * 5.1, 0, 0.6, 2.3), (sg * 4.9, -7.5, 0.6, 2.4), (sg * 2.6, -12.0, 0.6, 2.8)], spacing=6.6)
    LV.flow([(0, -10.4, 0.6, 5.4), (0, -13.6, 0.6, 6.4), (0, -16.3, 0.6, PORT)], fade=2.0, spacing=3.6)
    cl = lambda p: Vector((max(-2.7, min(2.7, p.x)), max(-10.0, min(10.0, p.y)), p.z))  # noqa: E731
    for y, h in ((-6.2, 3.4), (0.0, 2.6), (6.4, 3.6)):
        rock(P, rng, (5.8, 7.4, h), (0, y, 0.3), (0, 0, rng.uniform(-8, 8)), bevel=0.5, clamp=cl, poke=False)
    m.box("pier", (-2.6, -9.6, 0), (2.6, 9.6, 3.0))
    m.box("lava-left", (-7.4, -16, 0.6), (-2.7, 16, 2.6))
    m.box("lava-right", (2.7, -16, 0.6), (7.4, 16, 2.6))
    m.box("lava-in", (-7.4, 9.7, 0.6), (7.4, 16, 2.6))
    m.box("lava-out", (-7.4, -16, 0.6), (7.4, -9.7, 2.6))


def m_lava_cascade(m):
    """Two-step lava fall over 48 studs. Ports: back at the top (z = 48.6) and front at the foot (z = 0.6), so it never starts or ends in mid-air."""
    rng, P = m.rng, m.part()
    LV = RR.Lava(m)
    zA, zB, yA, yB = 48.6, 25.0, 3.0, -5.0
    _lava_floor(m)
    slab(P, rng, (-8.4, yA, 0), (8.4, 16, zA), pal=RR.BASALT)
    slab(P, rng, (-8.4, yB, 0), (8.4, yA + 0.5, zB), pal=RR.BASALT)
    f, lip, face = (0, 0, 1), (0, -0.6, 0.8), (0, -1, 0)
    LV.flow([(0, 16.3, zA, PORT), (0.5, 11.0, zA, 6.4), (-0.3, 6.5, zA, 6.0), (0, yA + 0.9, zA, 5.6), (0, yA + 0.2, zA - 0.4, 5.4), (0.1, yA, zA - 2.0, 5.0),
             (0.8, yA, 41.0, 4.8), (-0.5, yA, 33.0, 5.3), (0.2, yA, zB + 0.6, 5.9)], ups=[f] * 4 + [lip] + [face] * 4, fade=3.0, spacing=4.6)
    LV.pool((0, -0.6, zB), 7.4, 3.8, h=(0.8, 1.2, 1.6), n=12)
    LV.flow([(0, -1.4, zB, 5.2), (0, yB + 0.9, zB, 5.5), (0, yB + 0.2, zB - 0.4, 5.4), (0, yB, zB - 2.0, 5.0), (0.8, yB, 17.0, 4.8), (-0.5, yB, 9.0, 5.3),
             (0.1, yB - 0.1, 2.6, 5.8), (0, yB - 1.4, 0.8, 6.2), (0, -11.0, 0.6, 6.6), (0, -16.3, 0.6, PORT)],
            ups=[f, f, lip, face, face, face, face, lip, f, f], fade=3.0, spacing=4.6)
    LV.splash((0, yB - 1.6, 1.0), 4.6, 5)
    LV.splash((0, yA - 1.0, zB + 0.8), 4.0, 3, hmax=1.9)
    LV.plate(3.0, -12.0, 1.8, 3.0, 2.4)
    for sg in (-1, 1):
        cl = cell(32, 32, extra=lambda p, s=sg: Vector((max(p.x, 7.6) if s > 0 else min(p.x, -7.6), p.y, p.z)))
        for y, dy, h in ((-12.0, 9, rng.uniform(7, 10)), (-4.5, 10, rng.uniform(27, 32)), (3.0, 10, rng.uniform(38, 43)), (11.5, 11, rng.uniform(52, 55))):
            rock(P, rng, (10.5, dy, h), (sg * 12.2, y, 0), (0, 0, rng.uniform(-6, 6)), jag=0.05, bevel=1.0, clamp=cl, poke=h > 30)
        rock(P, rng, (6, 7, 14), (sg * 13.0, -9.5, 0), (0, 0, sg * 15), pal=RR.BASALT, clamp=cl)
        a, b = (7.8, 16) if sg > 0 else (-16, -7.8)
        nm = "r" if sg > 0 else "l"
        m.box(f"flank-front-{nm}", (a, -16, 0), (b, -8.5, 7))
        m.box(f"flank-mid-{nm}", (a, -8.5, 0), (b, 0, 27))
        m.box(f"flank-back-{nm}", (a, 0, 0), (b, 16, 48))
    m.box("step-top", (-8.4, yA, 0), (8.4, 16, zA))
    m.box("step-mid", (-8.4, yB, 0), (8.4, yA, zB))
    m.box("lava-top", (-7, yA, zA), (7, 16, zA + 2))
    m.box("lava-fall-1", (-6.4, yA - 2, zB), (6.4, yA, zA))
    m.box("lava-mid", (-7.4, yB, zB), (7.4, yA, zB + 2))
    m.box("lava-fall-2", (-6.4, yB - 2, 0.6), (6.4, yB, zB))
    m.box("lava-foot", (-7.4, -16, 0.6), (7.4, yB, 2.6))


def m_lava_spring(m):
    """Clean start of a flow: the lava wells up in a dark rock cleft and leaves through the front port."""
    rng, P = m.rng, m.part()
    LV = RR.Lava(m)
    _lava_floor(m)
    LV.pool((0, 5.0, 0.6), 7.2, 5.6, n=12)
    LV.flow([(0, 5.0, 0.6, 5.2), (0.5, -1.5, 0.6, 5.8), (-0.5, -8.5, 0.6, 6.4), (0, -16.3, 0.6, PORT)], fade=3.0, spacing=2.8)
    LV.splash((0, 5.5, 1.4), 2.4, 4)
    LV.plate(-2.0, -7.0, 1.8, 3.0, 2.4)
    inside = lambda c: abs(c.x) < 9.5 and -3 < c.y < 11.5 and c.z < 16  # noqa: E731
    dark = RR.facet_colfn(VOLC, rng, dark_if=inside, dark_k=0.6)
    for sg in (-1, 1):
        cl = cell(32, 32, extra=lambda p, s=sg: Vector((max(p.x, 7.6) if s > 0 else min(p.x, -7.6), p.y, p.z)))
        for y, dy, h in ((-12.0, 9, rng.uniform(7, 11)), (-4.0, 10, rng.uniform(17, 22)), (4.5, 10, rng.uniform(25, 29)), (12.0, 9, 31)):
            rock(P, rng, (10.5, dy, h), (sg * 12.2, y, 0), (0, 0, rng.uniform(-6, 6)), jag=0.05, bevel=1.0, clamp=cl, colfn=dark)
        a, b = (7.8, 16) if sg > 0 else (-16, -7.8)
        m.box("side-r" if sg > 0 else "side-l", (a, -8.5, 0), (b, 16, 22))
        m.box("bank-r" if sg > 0 else "bank-l", (a, -16, 0), (b, -8.5, 7))
    slab(P, rng, (-9, 11, 0), (9, 16, 28), pal=RR.BASALT, colfn=RR.facet_colfn(RR.BASALT, rng, dark_if=inside, dark_k=0.45))
    top = cell(32, 32, extra=lambda p: Vector((p.x, p.y, max(p.z, 12.5))))
    for x, y, w, d, h in ((-3, 1.5, 20, 9, 11), (4, 9, 22, 11, 17), (-7, 10, 12, 11, 19)):
        rock(P, rng, (w, d, h), (x, y, 12.5), (0, 0, rng.uniform(-6, 6)), jag=0.07, bevel=1.0, clamp=top, colfn=dark)
    m.box("hood", (-8, -3, 12.5), (8, 16, 26))
    m.box("back", (-8, 11, 0), (8, 16, 12.5))
    m.box("lava-spring", (-7.4, -16, 0.6), (7.4, 11, 2.8))


# ------------------------------------------------------------------ mine
def _in_tunnel(c):
    return abs(c.x) < TW + 1.6 and c.z < TF + TH + 1.2


def _wall(m, x0, x1, y0, y1, h, face):
    """Rock wall x0..x1, y0..y1. face(p) keeps the points out of the clear passage."""
    rng, P = m.rng, m.part()
    nx, ny = max(1, round((x1 - x0) / 11)), max(1, round((y1 - y0) / 11))
    for i in range(nx):
        for j in range(ny):
            w, d = (x1 - x0) / nx, (y1 - y0) / ny
            rock(P, rng, (w + 1.6, d + 1.4, h + rng.uniform(-1.5, 0)), (x0 + (i + 0.5) * w, y0 + (j + 0.5) * d, 0), (0, 0, rng.uniform(-5, 5)), jag=0.05, bevel=0.8,
                 clamp=cell(m.nominal[0], m.nominal[1], m.nominal[2], face), colfn=RR.facet_colfn(VOLC, rng, contrast=1.3))


def _roof(m, y0, y1, h, zc=TF + TH, half=16.0):
    rng, P = m.rng, m.part()
    n = max(1, round((y1 - y0) / 11))
    keep = cell(m.nominal[0], m.nominal[1], m.nominal[2], lambda p: Vector((p.x, p.y, max(p.z, zc))))
    for j in range(n):
        d = (y1 - y0) / n
        for sg in (-1, 1):
            rock(P, rng, (half + 2, d + 1.4, h - zc - rng.uniform(0, 2)), (sg * half / 2, y0 + (j + 0.5) * d, zc), (0, 0, rng.uniform(-3, 3)), jag=0.05, bevel=0.8, clamp=keep)


def _floor(m, d, w=32.0):
    rng, P = m.rng, m.part()
    slab(P, rng, (-w / 2, -d / 2, 0), (w / 2, d / 2, 1.2), pal=RR.BASALT)
    paving(P, rng, -TW - 0.6, TW + 0.6, -d / 2, d / 2, TF, step=8.0)
    m.box("floor", (-w / 2, -d / 2, 0), (w / 2, d / 2, TF))


def _rails(m, pts):
    """Mine rails along a polyline (visual only, 0.45 studs above the floor)."""
    rng, P = m.rng, m.part()
    for a, b in zip(pts, pts[1:]):
        a, b = Vector((*a, 0)), Vector((*b, 0))
        t = (b - a).normalized()
        n = Vector((-t.y, t.x, 0))
        k = max(1, round((b - a).length / 5.0))
        for i in range(k):
            c = a + (b - a) * ((i + 0.5) / k)
            RR.timber(P, rng, c - n * 3.0 + Vector((0, 0, TF + 0.05)), c + n * 3.0 + Vector((0, 0, TF + 0.05)), 1.0, 0.4, bevel=0.08)
        for s in (-1, 1):
            RR.timber(P, rng, a + n * s * 2.0 + Vector((0, 0, TF + 0.32)), b + n * s * 2.0 + Vector((0, 0, TF + 0.32)), 0.45, 0.3, bevel=0.06, pal=IRON)


def _passage(m, name, y0, y1):
    m.passages.append({"name": name, "lo": Vector((-6.0, y0, TF + 0.9)), "hi": Vector((6.0, y1, TF + 12.0)), "axis": "y", "rays_to": y1})


def _keep_x(sg, x=TW + 0.15):
    return lambda p: Vector((max(p.x, x) if sg > 0 else min(p.x, -x), p.y, p.z))


def m_mine_portal(m):
    """Open mine mouth: rock front with a heavy timber gate frame, lanterns, and rails that run on into the tunnel pieces."""
    rng, P = m.rng, m.part()
    _floor(m, 16)
    for sg in (-1, 1):
        a, b = (TW, 16) if sg > 0 else (-16, -TW)
        _wall(m, a, b, -16 / 2 + 2.0, 8, 30, _keep_x(sg))
        rock(P, rng, (7, 6, rng.uniform(9, 14)), (sg * 13, -5, 0), (0, 0, sg * 12), pal=RR.BASALT, clamp=cell(32, 16, 32, _keep_x(sg, 9.4)))
        m.box("wall-r" if sg > 0 else "wall-l", (a, -6, 0), (b, 8, 30))
        RR.timber(P, rng, (sg * 7.6, -7.0, TF), (sg * 7.6, -7.0, TF + 14.4), 1.9, 1.9)
        RR.timber(P, rng, (sg * 7.4, -7.0, TF + 10.6), (sg * 4.4, -7.0, TF + 14.4), 1.1, 1.1, bevel=0.15)
        m.box("post-r" if sg > 0 else "post-l", (min(sg * 6.6, sg * 8.6), -8, 0), (max(sg * 6.6, sg * 8.6), -6, TF + 14.4))
    _roof(m, -5.0, 8, 31)
    RR.timber(P, rng, (-10.6, -7.0, TF + 15.3), (10.6, -7.0, TF + 15.3), 2.0, 2.0)
    RR.timber(P, rng, (-9.0, -6.8, TF + 18.4), (9.0, -6.8, TF + 18.4), 1.6, 1.6)
    L = m.part("Lantern_Neon")
    for sg in (-1, 1):
        RR.timber(P, rng, (sg * 9.6, -7.0, TF + 14.5), (sg * 9.6, -7.0, TF + 12.2), 0.42, 0.42, bevel=0.05)
        RR.lantern(L, rng, (sg * 9.7, -6.7, TF + 10.2), 0.9)
        RR.lantern_frame(P, rng, (sg * 9.7, -6.7, TF + 10.2), 0.9)
    _rails(m, [(0, -8), (0, 8)])
    m.box("roof", (-16, -6, TF + TH), (16, 8, 30))
    m.box("lintel", (-10.6, -8, TF + 14.4), (10.6, -6, TF + 19.2))
    _passage(m, "portal 12 x 11", -8, 8)


def m_tunnel_straight(m):
    _floor(m, 32)
    for sg in (-1, 1):
        a, b = (TW, 16) if sg > 0 else (-16, -TW)
        _wall(m, a, b, -16, 16, 22, _keep_x(sg))
        m.box("wall-r" if sg > 0 else "wall-l", (a, -16, 0), (b, 16, 24))
    _roof(m, -16, 16, 24)
    _rails(m, [(0, -16), (0, 16)])
    m.box("roof", (-16, -16, TF + TH), (16, 16, 24))
    _passage(m, "tunnel 12 x 11", -16, 16)


def m_tunnel_turn(m):
    """Quarter turn: ports at the front (-Y) and the right (+X)."""
    rng, P = m.rng, m.part()
    _floor(m, 32)
    paving(P, rng, TW + 0.6, 16, -TW, TW, TF)
    _wall(m, -16, -TW, -16, 16, 22, _keep_x(-1))
    _wall(m, -TW, 16, TW, 16, 22, lambda p: Vector((p.x, max(p.y, TW + 0.15), p.z)))
    _wall(m, TW, 16, -16, -TW, 22, lambda p: Vector((max(p.x, TW + 0.15), min(p.y, -TW - 0.15), p.z)))
    _roof(m, -16, 16, 24)
    _rails(m, [(0, -16), (0.6, -9), (3.2, -3.2), (9, -0.6), (16, 0)])
    m.box("wall-l", (-16, -16, 0), (-TW, 16, 24))
    m.box("wall-back", (-TW, TW, 0), (16, 16, 24))
    m.box("wall-corner", (TW, -16, 0), (16, -TW, 24))
    m.box("roof", (-16, -16, TF + TH), (16, 16, 24))
    _passage(m, "front half 12 x 11", -16, 5)


def m_tunnel_junction(m):
    """T junction: ports at the front (-Y), the back (+Y) and the right (+X)."""
    rng, P = m.rng, m.part()
    _floor(m, 32)
    paving(P, rng, TW + 0.6, 16, -TW, TW, TF)
    _wall(m, -16, -TW, -16, 16, 22, _keep_x(-1))
    for sg in (-1, 1):
        _wall(m, TW, 16, *((TW, 16) if sg > 0 else (-16, -TW)), 22, lambda p, s=sg: Vector((max(p.x, TW + 0.15), max(p.y, TW + 0.15) if s > 0 else min(p.y, -TW - 0.15), p.z)))
        m.box("corner-back" if sg > 0 else "corner-front", (TW, min(sg * TW, sg * 16), 0), (16, max(sg * TW, sg * 16), 24))
    _roof(m, -16, 16, 24)
    _rails(m, [(0, -16), (0, 16)])
    _rails(m, [(5, 0), (16, 0)])
    m.box("wall-l", (-16, -16, 0), (-TW, 16, 24))
    m.box("roof", (-16, -16, TF + TH), (16, 16, 24))
    _passage(m, "through 12 x 11", -16, 16)


def m_mine_support(m):
    """Timber set that fits the 16 x 16 tunnel section: 13 studs clear between the posts. Stands on the tunnel floor."""
    rng, P = m.rng, m.part()
    for sg in (-1, 1):
        RR.timber(P, rng, (sg * 7.25, 0, 0), (sg * 7.25, 0, 14.0), 1.5, 1.5, jit=0.0)
        RR.timber(P, rng, (sg * 7.1, 0, 10.4), (sg * 4.0, 0, 14.0), 1.0, 1.0, bevel=0.15)
        rock(P, rng, (1.5, 2.6, 1.6), (sg * 7.25, sg * 0.4, 0), pal=RR.BASALT, jag=0.05, bevel=0.2, clamp=lambda p, s=sg: Vector((max(6.5, min(8, p.x)) if s > 0 else max(-8, min(-6.5, p.x)), max(-2, min(2, p.y)), max(0, p.z))))
        m.box("post-r" if sg > 0 else "post-l", (min(sg * 6.5, sg * 8), -0.75, 0), (max(sg * 6.5, sg * 8), 0.75, 14.0))
    RR.timber(P, rng, (-8, 0, 14.9), (8, 0, 14.9), 1.9, 1.8, jit=0.0)
    for x in (-5.4, -1.8, 1.8, 5.4):
        RR.timber(P, rng, (x, -2.0, 15.85), (x, 2.0, 15.85), 2.6, 0.3, jit=0.0, bevel=0.05)
    RR.timber(P, rng, (4.6, 0, 14.2), (4.6, 0, 12.4), 0.42, 0.42, bevel=0.04)
    RR.lantern(m.part("Lantern_Neon"), rng, (4.6, 0, 10.6), 0.75)
    RR.lantern_frame(P, rng, (4.6, 0, 10.6), 0.75)
    m.box("beam", (-8, -1, 14.0), (8, 1, 16.0))
    m.passages.append({"name": "between the posts 12 x 9", "lo": Vector((-6.0, -2.0, 0.3)), "hi": Vector((6.0, 2.0, 9.0)), "axis": "y", "rays_to": 2.0})


def m_basalt_cave(m):
    poke, bevel = RR.poke_big, RR.bevel_bm      # plain faces and unbevelled small timber: the whole module stays under 3000 triangles
    RR.poke_big = lambda *a, **k: None
    RR.bevel_bm = lambda bm, width, segments=1: None if width <= 0.15 else bevel(bm, width, segments)
    try:
        RR.m_cave_entrance(m, pal=VOLC)
    finally:
        RR.poke_big, RR.bevel_bm = poke, bevel


# ------------------------------------------------------------------ house pads
def _pad(m, w, d):
    rng, P = m.rng, m.part()
    slab(P, rng, (-w / 2 + 0.6, -d / 2 + 0.6, 0), (w / 2 - 0.6, d / 2 - 0.6, 0.7), pal=PAD, bevel=0.2)
    paving(P, rng, -w / 2, w / 2, -d / 2, d / 2, 1.0, pal=PAD, th=0.85)
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (w / 2 - 2.0), sy * (d / 2 - 2.0)
            rock(P, rng, (4.6, 4.6, 3.0), (x, y, 0), (0, 0, rng.uniform(0, 90)), bevel=0.4, clamp=cell(w, d))
            m.box(f"stone{' -+'[sx]}{' -+'[sy]}", (x - 1.8, y - 1.8, 0), (x + 1.8, y + 1.8, 2.8))
    m.box("pad", (-w / 2, -d / 2, 0), (w / 2, d / 2, 1.0))


def m_house_pad(m):
    _pad(m, 48.0, 32.0)


def m_house_pad_small(m):
    _pad(m, 32.0, 32.0)


# ------------------------------------------------------------------ registration
LAVA_PORTS = "lava ports: bed z = 0.6 above the pivot plane, half width 6.2, centre of the footprint side (fits ENV-610)"
_T = [  # key, name, nominal, category, tags, fn, summary, ground rule, neighbours
    ("massif_face", "massif face", (32, 32, 32), "rock", ["massif", "cliff"], m_massif_face, "Dark basalt massif piece, 32 studs cube, broken rock blocks on the front, flat top, back and sides (one piece instead of about nine loose blocks)",
     "stack on the 32 stud raster, front to the open side", ("massif_corner", "massif_cap", "massif_ledge")),
    ("massif_corner", "massif corner", (32, 32, 32), "rock", ["massif", "cliff", "corner"], m_massif_corner, "Dark basalt massif corner, 32 studs cube, broken blocks on the front and the right side",
     "stack on the 32 stud raster, front and right side to the open sides", ("massif_face", "massif_cap")),
    ("massif_cap", "massif cap", (32, 32, 26), "rock", ["massif", "crag"], m_massif_cap, "Craggy top piece for a massif column, not walkable", "on top of massif face or corner", ("massif_face", "massif_corner")),
    ("massif_buttress", "massif buttress", (16, 16, 48), "rock", ["massif", "pillar"], m_massif_buttress, "Tall leaning basalt pillar that breaks up the raster of a cliff", "in front of a massif face, outside of paths", ("massif_face",)),
    ("massif_ledge", "massif terrace ledge", (32, 32, 16), "terrain", ["massif", "terrace", "path"], m_massif_ledge, "Walkable terrace ledge with trodden ash slabs, top at 16 studs, rock on all four sides",
     "place at level - 16; courtyards, landings and plazas", ("ledge_path", "basalt_stairs", "house_pad")),
    ("ledge_path", "ledge path", (32, 16, 20), "terrain", ["ledge", "path"], m_ledge_path, "Ledge path segment, top at 16 studs, timber rail on the front, 14.6 studs clear", "place at level - 16, back against the rock", ("massif_ledge", "basalt_stairs")),
    ("basalt_stairs", "basalt stairs", (32, 32, 20), "terrain", ["stairs", "path"], m_basalt_stairs, "Dark basalt stairs between rock shoulders, 16 studs rise on 32 studs (26.6 degrees), 13.6 studs clear", "low end at the front; place at the lower level", ("massif_ledge", "ledge_path")),
    ("lava_cascade", "lava cascade", (32, 32, 55), "terrain", ["lava", "lavafall"], m_lava_cascade, "Two-step lava fall over 48 studs with a port at the top back and at the foot front, stackable every 48 studs", LAVA_PORTS + "; foot front to a channel, top back to a spring or the next cascade", ("lava_spring", "lava_pool")),
    ("lava_spring", "lava spring", (32, 32, 31), "terrain", ["lava", "source"], m_lava_spring, "Rock cleft in which a lava flow starts, port at the front", LAVA_PORTS, ("lava_cascade", "lava_turn")),
    ("lava_turn", "lava turn", (32, 32, 11), "terrain", ["lava", "channel"], m_lava_turn, "Lava channel quarter turn, ports at the front and the right side", LAVA_PORTS, ("lava_pool", "lava_channel_pier")),
    ("lava_pool", "lava pool", (32, 32, 9), "terrain", ["lava", "pool"], m_lava_pool, "Round lava pool in which a channel ends, port at the back", LAVA_PORTS, ("lava_turn", "lava_channel_pier")),
    ("lava_channel_pier", "lava channel with pier", (32, 32, 9), "terrain", ["lava", "channel", "bridge"], m_lava_channel_pier, "Straight lava channel with a basalt island for the centre trestle of the wooden bridge ENV-607", LAVA_PORTS + "; bridge ENV-607 across at the same origin", ("lava_pool", "lava_cascade")),
    ("mine_portal", "mine portal", (32, 16, 32), "structure", ["mine", "tunnel", "timber"], m_mine_portal, "Open mine mouth with timber frame, lanterns and rails, 13.2 studs clear at the posts", "place at level - 2, back joins a tunnel piece", ("tunnel_straight", "mine_support")),
    ("tunnel_straight", "tunnel straight", (32, 32, 24), "structure", ["mine", "tunnel"], m_tunnel_straight, "Straight tunnel with rails, 16 x 16 studs clear", "place at level - 2 inside the massif", ("mine_portal", "tunnel_turn", "tunnel_junction", "mine_support")),
    ("tunnel_turn", "tunnel turn", (32, 32, 24), "structure", ["mine", "tunnel"], m_tunnel_turn, "Tunnel quarter turn with rails, ports at the front and the right side", "place at level - 2 inside the massif", ("tunnel_straight", "tunnel_junction")),
    ("tunnel_junction", "tunnel junction", (32, 32, 24), "structure", ["mine", "tunnel"], m_tunnel_junction, "Tunnel T junction with rails, ports at the front, the back and the right side", "place at level - 2 inside the massif", ("tunnel_straight", "tunnel_turn")),
    ("mine_support", "mine support", (16, 4, 16), "structure", ["mine", "timber"], m_mine_support, "Timber set with lantern for the tunnel pieces, 13 studs clear between the posts", "on the tunnel floor (tunnel origin + 2)", ("tunnel_straight", "mine_portal")),
    ("basalt_cave", "basalt cave", (32, 24, 24), "structure", ["cave", "timber"], m_basalt_cave, "Dark basalt variant of the cave entrance ENV-605, closed at the back, no grass", "flat ground at the foot of a cliff", ("massif_face",)),
    ("house_pad", "house pad", (48, 32, 3), "terrain", ["pad", "outpost"], m_house_pad, "Stone pad 48 x 32 studs, 1 stud high, for a house with up to 44 x 22 studs", "on a terrace ledge", ("massif_ledge",)),
    ("house_pad_small", "small house pad", (32, 32, 3), "terrain", ["pad", "outpost"], m_house_pad_small, "Stone pad 32 x 32 studs, 1 stud high, for a hut with up to 22 x 18 studs", "on a terrace ledge", ("massif_ledge",)),
]
KEYS = [t[0] for t in _T]
IDS = {k: f"ENV-{FIRST_ID + i}" for i, k in enumerate(KEYS)}


def entries(rr):
    """Module table entries appended to robelior_rock.MODULES."""
    global RR
    RR = rr
    rr.NO_FIT.update(KEYS)
    rr.FIXED_XY.update(k for k in KEYS if k != "basalt_cave")
    out = []
    for key, name, nominal, cat, tags, fn, summary, ground, near in _T:
        def build(m, fn=fn, ground=ground, near=near):
            m.tri_limit = rr.TRI_LIMIT_MESH                     # whole module, not only each mesh
            fn(m)
            if m.key != "basalt_cave":
                trim(m)
                rr.req(not any(getattr(p, "skipped", 0) for p in m.parts.values()), f"{m.id}: chunk skipped")
            m.placement = {"ground": ground, "maxSlopeDeg": 45 if m.key == "basalt_stairs" else 5, "clearanceStuds": 0, "goesWith": [IDS[k] for k in near]}
        out.append((IDS[key], key, "Robelior " + name, nominal, summary, cat, ["volcano", "basalt"] + tags, build))
    return out
