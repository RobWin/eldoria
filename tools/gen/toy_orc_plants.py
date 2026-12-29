"""Toy orc plant kit (env-toyorc-*): ember and ash fungi, thorn hedge modules, root arch, wall vines, trophy tree, pod plants and mushroom farms. Notes and review record: docs/TOY-ORC-PLANTS.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_plants.py -- [--only key,key] [--replace] [--draft] [--list]

Writes per id the same files as toy_orc_landscape.py, whose build pipeline, palette and part helpers are used here; ids, sizes and colliders come from toy_orc_plants_layout.py.
Every glow is a separate mesh in several ember tones behind or inside a dark shell. Geometry only from code; the owner's images are a private mood reference, nothing is traced, copied or stored.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape as G  # noqa: E402
import toy_orc_plants_layout as LAY  # noqa: E402
from toy_orc_landscape_geo import (ASH, ASHD, BASALT, BONE, BONED, CHAR, G_ORANGE, G_RED, G_RIM, LEATHERD, RED, REDD, ROPE, STONED, TAU, TIP, V, WOOD, WOODD, WOODL,  # noqa: E402
                                   Rx, Ry, Rz, T, banner, frame, hx, mix, mul, skull)

BUILD = {}
G.LAY, G.BUILD = LAY, BUILD                    # the pipeline of the landscape kit builds this kit
CAPR = [hx(c) for c in ("#7E1B20", "#6C171D", "#8C2422")]
CAPO = [hx(c) for c in ("#A8481C", "#96401C", "#B5551F")]
CAPB = [hx(c) for c in ("#5A3426", "#684030", "#4E2D22")]
CAPA = [hx(c) for c in ("#8F8781", "#9C938B", "#827A75")]
STEM, STEMC = hx("#B59C7C"), hx("#4A4040")
BRIAR = [hx(c) for c in ("#4A2F2B", "#583830", "#3E2828", "#634035")]
DARK = [hx(c) for c in ("#2A2024", "#32262A", "#241B1F")]
SHELL = [hx(c) for c in ("#3A2B30", "#45333A", "#312429")]
LEAF = [hx(c) for c in ("#7A2A1E", "#8E3A22", "#6A2420", "#9A4E26")]
OCHRE = [hx(c) for c in ("#8A6A1E", "#9C7A24", "#7A5C1A")]


def builder(key):
    def deco(fn):
        BUILD[key] = fn
        return fn
    return deco


# ================================================================ helpers
def smooth(pts, k=3):
    """Catmull-Rom points through pts, k per span."""
    q = [V(p) for p in pts]
    q = [q[0] * 2 - q[1], *q, q[-1] * 2 - q[-2]]
    out = []
    for i in range(1, len(q) - 2):
        a, b, c, d = q[i - 1:i + 3]
        for j in range(k):
            t = j / k
            out.append((b * 2 + (c - a) * t + (a * 2 - b * 5 + c * 4 - d) * t * t + (b * 3 - a - c * 3 + d) * t ** 3) / 2)
    return [*out, q[-2]]


def clod(p, rx, ry, seed, h=0.34, pal=ASH, n=9, stones=4):
    """Irregular low ash plate under a plant, with a few pebbles."""
    rng = random.Random(seed)
    G.prism(p, [(math.cos(TAU * i / n) * rx * rng.uniform(0.82, 1.0), math.sin(TAU * i / n) * ry * rng.uniform(0.82, 1.0)) for i in range(n)], -0.05, h, pal, bev=0.16, ztilt=0.05)
    for _ in range(stones):
        a, w = rng.uniform(0, TAU), rng.uniform(0.45, 0.85)
        p.rock((math.cos(a) * rx * 0.76, math.sin(a) * ry * 0.76, h * 0.4), (w * 1.3, w, w * 0.8), STONED, m=Rz(rng.uniform(0, 360)))


def spot(g, pts, n, r, w=6):
    """Sunken ember spot on a facet: hexagon inside the face, dark red rim to amber core."""
    c = sum((V(q) for q in pts), V()) / len(pts)
    n = V(n).normalized()
    u = V((-n.y, n.x, 0)).normalized() if abs(n.z) < 0.98 else V((1, 0, 0))
    v = n.cross(u)
    G.ember(g, [c + n * 0.05 + (u * math.cos(TAU * i / w) + v * math.sin(TAU * i / w) * 0.86) * r for i in range(w)], n, 0.45)


def cap(p, g, c, r, h, seed, pal, tilt=(0.0, 0.0), n=8, spots=3, gill=True, top=0.40, warts=0):
    """Blocky mushroom cap: bevelled lip, two faceted tiers, flat crown; dark ribs with glowing slits underneath."""
    rng = random.Random(seed)
    m = T(*c) @ Rx(tilt[0]) @ Ry(tilt[1]) @ Rz(rng.uniform(0, 360))
    j = [rng.uniform(0.93, 1.05) for _ in range(n)]
    def ring(q, z):
        return [V((math.cos(TAU * i / n) * r * q * j[i], math.sin(TAU * i / n) * r * q * j[i], z * h)) for i in range(n)]
    R = [ring(0.90, 0.0), ring(1.0, 0.20), ring(0.80, 0.62), ring(top, 0.94)]
    col = p.pick(pal, 0.05)
    tone = [rng.choice((0.84, 0.95, 1.05, 1.16)) for _ in range(n)]
    pick = rng.sample([(b, i) for b in (1, 2) for i in range(n)], min(spots, 2 * n)) if spots else []
    with p.at(m), g.at(m):
        for b, k0, k1 in ((0, 0.52, 0.70), (1, 0.82, 1.0), (2, 1.02, 1.16)):
            for i in range(n):
                k = (i + 1) % n
                q = [R[b][i], R[b][k], R[b + 1][k], R[b + 1][i]]
                o = sum(q, V()) / 4
                o = V((o.x, o.y, (0, r * 0.5, r * 1.1)[b]))
                p.poly(q, [mul(col, tone[i] * k0)] * 2 + [mul(col, tone[i] * k1)] * 2, o)
                if (b, i) in pick:
                    nn = (q[1] - q[0]).cross(q[3] - q[0])
                    spot(g, q, nn if nn.dot(o) > 0 else -nn, r * rng.uniform(0.13, 0.19))
        p.poly(R[3], mul(col, 1.2), (0, 0, 1))
        inn = ring(0.24, 0.24)
        dk = mix(mul(col, 0.4), CHAR[0], 0.5)
        for i in range(n):
            k = (i + 1) % n
            p.poly([R[0][i], R[0][k], inn[k], inn[i]], [dk, dk, mul(dk, 0.7), mul(dk, 0.7)], (0, 0, -1))
            if gill:
                a, b = R[0][i].lerp(R[0][k], 0.30), R[0][i].lerp(R[0][k], 0.70)
                a2, b2 = inn[i].lerp(inn[k], 0.2), inn[i].lerp(inn[k], 0.8)
                lo = V((0, 0, -0.05))
                q0, q1, q2, q3 = a.lerp(a2, 0.10) + lo, b.lerp(b2, 0.10) + lo, b.lerp(b2, 0.62) + lo, a.lerp(a2, 0.62) + lo
                g.poly([q0, q1, q2, q3], [G_RIM, G_RIM, G_ORANGE, G_ORANGE], (0, 0, -1))
        for _ in range(warts):
            a, q = rng.uniform(0, TAU), rng.uniform(0.15, 0.62)
            w = r * rng.uniform(0.14, 0.22)
            p.cb((math.cos(a) * r * q, math.sin(a) * r * q, h * (0.98 - 0.42 * max(0, q - 0.3))), (w, w, w * 0.6), mul(col, 1.35), m=Rz(rng.uniform(0, 90)), b=w * 0.2)


def shroom(p, g, x, y, h, r, ch, seed, pal, stem=STEMC, sr=None, lean=(0.0, 0.0), z=0.0, n=8, **kw):
    """Whole mushroom: bent thick stem with a flared foot, cap on top. h = height of the cap rim."""
    sr = sr or r * 0.30
    a, b = V((x, y, z)), V((x + lean[0], y + lean[1], h + ch * 0.2))
    mid = a.lerp(b, 0.45) + V((-lean[0] * 0.25, -lean[1] * 0.25, 0))
    p.tube([a, a.lerp(mid, 0.4), mid, b], [sr * 1.45, sr * 1.05, sr * 0.92, sr * 0.80], [mul(stem, 0.72), mul(stem, 0.92), stem, mul(stem, 0.82)], 6, tint=0.12)
    cap(p, g, (b.x, b.y, h), r, ch, seed, pal, tilt=(-lean[1] * 9, lean[0] * 9), n=n, **kw)


def leaf(p, base, d, ln, w, pal=LEAF, up=(0, 0, 1), curl=0.25):
    """Folded pointed leaf along d, bent down by curl."""
    b, d, u = V(base), V(d).normalized(), V(up)
    s = d.cross(u)
    s = (s if s.length > 0.05 else V((1, 0, 0))).normalized()
    n = s.cross(d).normalized()
    m, t = b + d * ln * 0.45 + n * w * 0.12, b + d * ln - n * ln * curl
    l_, r_ = m + s * w / 2 - n * w * 0.10, m - s * w / 2 - n * w * 0.10
    rd = m + n * w * 0.16
    c = p.pick(pal, 0.08)
    for q, k in (([b, l_, rd], 0.80), ([l_, t, rd], 0.98), ([b, r_, rd], 0.92), ([r_, t, rd], 1.14)):
        p.poly(q, [mul(c, k * 0.8), mul(c, k), mul(c, k)], n)
    p.poly([b, l_, t], mul(c, 0.62), -n)
    p.poly([b, r_, t], mul(c, 0.70), -n)


def pod(p, g, m, r, h, seed, n=5, gap=0.30, open_=0.0, glow=True, small=False):
    """Seed pod along local +Z: ridged dark shell plates with side faces, behind the slits an ember body in deep red and orange. open_ spreads the plates."""
    rng = random.Random(seed)
    prof = [(0.0, 0.34), (0.46, 1.0), (1.0, 0.10)] if small else [(0.0, 0.30), (0.20, 0.84), (0.48, 1.0), (0.76, 0.66), (1.0, 0.10)]
    if open_:                                                  # burst pod: the plates lean outwards like a cup
        prof = [(0.0, 0.34), (0.26, 0.86), (0.54, 0.98 + 0.12 * open_), (0.80, 0.98 + 0.38 * open_), (1.0, 0.92 + 0.75 * open_)]
    st = rng.uniform(0, TAU)
    with p.at(m), g.at(m):
        for i in range(n):
            a = st + TAU * i / n
            hw = math.pi / n * (1 - gap)
            col = p.pick(SHELL, 0.10)
            row = []
            for z, q in prof:
                f = lambda aa, k: V((math.cos(aa) * r * q * k, math.sin(aa) * r * q * k, h * z))  # noqa: E731, B023
                w = hw * (1.0 if z < 0.9 else 0.35 if open_ else 0.8)
                row.append((f(a - w, 0.98), f(a, 1.10), f(a + w, 0.98), f(a - w * 0.94, 0.74), f(a + w * 0.94, 0.74)))
            o = V((math.cos(a), math.sin(a), 0))
            s = V((-math.sin(a), math.cos(a), 0))
            for (z0, _q0), (z1, _q1), A_, B_ in zip(prof, prof[1:], row, row[1:]):
                c0, c1 = mul(col, 0.86 + 0.5 * z0), mul(col, 0.86 + 0.5 * z1)
                oz = o + V((0, 0, (z0 + z1) / 2 - 0.45))
                p.poly([A_[0], A_[1], B_[1], B_[0]], [mul(c0, 0.9), mul(c0, 1.2), mul(c1, 1.2), mul(c1, 0.9)], oz - s * 0.3)
                p.poly([A_[1], A_[2], B_[2], B_[1]], [mul(c0, 1.2), mul(c0, 1.05), mul(c1, 1.05), mul(c1, 1.2)], oz + s * 0.3)
                p.poly([A_[0], B_[0], B_[3], A_[3]], mul(col, 0.55), -s)
                p.poly([A_[2], B_[2], B_[4], A_[4]], mul(col, 0.55), s)
                if open_:
                    p.poly([A_[3], A_[4], B_[4], B_[3]], mul(REDD, 0.8), -o)
        if glow:
            k = n * (1 if small else 2)
            zz = [(0.02, 0.24, G_RIM), (0.46, 0.80, G_ORANGE), (0.97, 0.08, G_RED)] if small else [(0.02, 0.20, G_RIM), (0.22, 0.66, G_RED), (0.48, 0.80, G_ORANGE), (0.74, 0.54, G_RED), (0.98, 0.08, G_RIM)]
            if open_:
                zz = [(0.02, 0.25, G_RIM), (0.24, 0.62, G_RIM), (0.48, 0.66, G_RED), (0.70, 0.44, G_ORANGE), (0.80, 0.12, G_ORANGE)]
            rs = [[V((math.cos(st + TAU * (i + 0.5 * (not small)) / k) * r * q, math.sin(st + TAU * (i + 0.5 * (not small)) / k) * r * q, h * z)) for i in range(k)] for z, q, _c in zz]
            for b in range(len(zz) - 1):
                for i in range(k):
                    j, t = (i + 1) % k, (1.0, 0.82)[i % 2]
                    q = [rs[b][i], rs[b][j], rs[b + 1][j], rs[b + 1][i]]
                    c = sum(q, V()) / 4
                    g.poly(q, [mul(zz[b][2], t)] * 2 + [mul(zz[b + 1][2], t)] * 2, V((c.x, c.y, 0)))
            g.poly(rs[-1], zz[-1][2], (0, 0, 1))


def bud(p, g, at, d, s, seed):
    """Small ember bud: one little pod on a short neck."""
    at, d = V(at), V(d).normalized()
    pod(p, g, frame(at, at + d), s * 0.5, s * 1.3, seed, n=4, gap=0.34, small=True)


def crack(g, pts, radii, i0, i1, side, w=0.16):
    """Ember crack along a tube between two of its points; side = direction from the centre line to the surface."""
    q, ns = [], []
    for i in range(i0, i1 + 1):
        d = (pts[min(len(pts) - 1, i + 1)] - pts[max(0, i - 1)]).normalized()
        s = V(side) - d * V(side).dot(d)
        s.normalize()
        t = d.cross(s) * (0.22 if i % 2 else -0.22)
        nn = (s + t).normalized()
        q.append(pts[i] + nn * radii[i] * 0.99)
        ns.append(nn)
    G.seam(g, q, w, ns)


def mini_skull(p, m, s=1.0, horns=0.0, col=BONE):
    """Light skull of a few blocks for hanging trophies, front -Y, origin in the middle."""
    dk = hx("#2A1712")
    with p.at(m @ G.Sc(s)):
        p.cb((0, 0.1, 0.35), (1.5, 1.35, 1.1), col, b=0.26, taper=(0.82, 0.8))
        p.cb((0, -0.12, -0.45), (0.95, 0.95, 0.75), mul(col, 0.93), b=0.16)
        for sg in (-1, 1):
            p.poly([(sg * 0.14, -0.60, 0.12), (sg * 0.56, -0.60, 0.34), (sg * 0.56, -0.60, -0.04), (sg * 0.24, -0.62, -0.10)], dk, (0, -1, 0), shade=False)
            p.spike((sg * 0.26, -0.5, -0.7), (sg * 0.30, -0.62, -1.25), 0.12, n=4, col=col)
            if horns:
                p.horn((sg * 0.62, 0.1, 0.5), (sg, 0, 0.2), (sg * 0.1, -0.1, 1), horns, 0.24, segs=4, n=5, col=col)


# ================================================================ fungi
@builder("fungus-ember-a")
def _(p, g, r):
    clod(p, 2.5, 2.2, 3, 0.30, stones=4)
    for k, (x, y, h, q, ch, lx, ly) in enumerate(((0.1, 0.35, 1.75, 1.20, 1.20, 0.10, 0.0), (-1.45, -0.35, 1.15, 0.90, 0.92, -0.18, -0.08), (1.35, -0.45, 1.25, 0.92, 0.95, 0.20, -0.10), (-0.35, -1.45, 0.62, 0.62, 0.66, -0.05, -0.12), (1.25, 1.15, 0.78, 0.66, 0.70, 0.12, 0.1))):
        shroom(p, g, x, y, h, q, ch, 11 + k, CAPR if k != 3 else CAPO, lean=(lx, ly), spots=(5, 4, 4, 2, 2)[k], sr=q * 0.34)


@builder("fungus-ember-b")
def _(p, g, r):
    clod(p, 2.8, 2.3, 8, 0.26, pal=CHAR, stones=3)
    for x, y, w in ((-0.9, 1.1, 1.3), (1.3, 0.9, 1.1), (0.2, -0.6, 1.0)):
        p.rock((x, y, 0.1), (w * 1.2, w, w * 0.5), CHAR, m=Rz(x * 70))
    for k, (x, y, h, q, ch, pal) in enumerate(((-0.2, 0.3, 1.25, 1.35, 0.78, CAPO), (-1.8, -0.5, 0.80, 1.00, 0.62, CAPB), (1.65, -0.25, 0.95, 1.05, 0.66, CAPR), (0.25, -1.45, 0.50, 0.80, 0.50, CAPA), (-1.35, 1.3, 0.62, 0.72, 0.50, CAPA), (1.35, 1.35, 0.55, 0.70, 0.46, CAPB), (-1.15, -1.75, 0.34, 0.46, 0.36, CAPO))):
        shroom(p, g, x, y, h, q, ch, 31 + k, pal, lean=(x * 0.06, y * 0.05), spots=(6, 0, 5, 0, 0, 0, 0)[k], gill=k in (0, 2), top=0.52, sr=q * 0.3, warts=(0, 3, 0, 3, 2, 0, 0)[k], n=8 if q > 0.7 else 6)


@builder("fungus-ash-cluster")
def _(p, g, r):
    clod(p, 3.7, 3.2, 5, 0.40, stones=6)
    for k, (x, y, h, q, ch, sr, lx, ly) in enumerate(((0.0, 0.55, 4.3, 2.05, 1.75, 0.95, 0.15, 0.1), (-1.65, -0.35, 2.9, 1.55, 1.35, 0.78, -0.42, -0.1), (1.75, -0.25, 3.3, 1.50, 1.30, 0.74, 0.45, -0.05), (0.15, -1.55, 1.7, 1.15, 1.0, 0.60, 0.0, -0.22), (-2.05, 1.55, 1.5, 0.95, 0.85, 0.5, -0.25, 0.12), (2.0, 1.55, 1.25, 0.85, 0.75, 0.45, 0.15, 0.12))):
        shroom(p, g, x, y, h, q, ch, 51 + k, CAPA, stem=mix(STEM, CAPA[0], 0.45), sr=sr, lean=(lx, ly), spots=(2, 1, 1, 0, 0, 0)[k], warts=(5, 3, 3, 2, 0, 0)[k], n=9 if k < 3 else 7)
    p.rope_round((0.05, 0.6, 1.1), (0, 0, 1), 1.04, 2, th=0.16, h=0.28)
    G.bone(p, (-0.9, -2.6, 0.52), (0.6, -2.85, 0.52), 0.24)


@builder("fungus-giant")
def _(p, g, r):
    clod(p, 5.2, 4.9, 6, 0.45, n=11, stones=7)
    pts = [V(q) for q in ((0.0, 0.0, 0.0), (0.15, 0.0, 1.4), (0.35, 0.05, 4.2), (0.15, 0.0, 7.4), (-0.1, 0.0, 10.2), (-0.1, 0.0, 12.4))]
    p.tube(pts, [2.7, 2.05, 1.72, 1.62, 1.80, 1.5], [mul(STEM, k) for k in (0.52, 0.72, 0.90, 0.98, 0.80, 0.55)], 9, tint=0.14)
    for i in range(6):                                                 # root claws
        a = TAU * i / 6 + 0.3
        e = V((math.cos(a), math.sin(a), 0))
        p.tube([e * 1.2 + V((0, 0, 1.9)), e * 2.5 + V((0, 0, 0.9)), e * 3.9 + V((0, 0, 0.1))], [0.75, 0.6, 0.0], [mul(STEM, 0.78), mul(STEM, 0.68), mul(STEM, 0.5)], 5)
    for i in range(9):                                                 # ragged skirt under the cap
        a = TAU * i / 9
        e, s = V((math.cos(a), math.sin(a), 0)), V((-math.sin(a), math.cos(a), 0))
        q = [V((-0.1, 0, 10.6)) + e * 1.7 - s * 0.62, V((-0.1, 0, 10.6)) + e * 1.7 + s * 0.62, V((0, 0, 9.1)) + e * 2.35 + s * 0.70, V((0, 0, 8.4 + 0.5 * (i % 3))) + e * 2.65, V((0, 0, 9.1)) + e * 2.35 - s * 0.70]
        c = mul(STEM, 0.86 + 0.08 * (i % 3))
        p.poly(q, c, e + V((0, 0, 0.5)))
        p.poly(q, mul(c, 0.6), -e - V((0, 0, 0.5)))
    cap(p, g, (-0.1, 0.0, 10.9), 7.0, 5.4, 71, CAPR, tilt=(3, -4), n=12, spots=11, top=0.36, warts=0)
    for a, h, q in ((200, 4.6, 1.5), (250, 6.6, 1.2), (330, 3.4, 1.35), (75, 5.6, 1.4)):       # shelf fungi: half caps sunk into the stem
        e = V((math.cos(math.radians(a)), math.sin(math.radians(a)), 0))
        cap(p, g, tuple(e * 1.75 + V((0.25, 0, h))), q, 0.72, int(a), CAPO, tilt=(-e.y * 8, e.x * 8), n=8, spots=1, top=0.5)
    p.rope_round((0.3, 0.05, 2.5), (0, 0, 1), 1.95, 3, n=9, th=0.24, h=0.4)
    for a in (-120, -90, -60):
        e = V((math.cos(math.radians(a)), math.sin(math.radians(a)), 0))
        p.horn(e * 1.95 + V((0.3, 0, 2.5)), e + V((0, 0, -0.3)), e * 0.3 + V((0, 0, -1)), 1.8, 0.30, segs=4, n=5)
    shroom(p, g, 4.1, -2.0, 3.0, 1.75, 1.6, 77, CAPR, stem=STEM, sr=0.62, lean=(0.35, -0.2), spots=5)
    shroom(p, g, 3.0, -3.5, 1.1, 0.85, 0.8, 78, CAPR, stem=STEM, sr=0.36, spots=2, lean=(0.1, -0.1))
    shroom(p, g, -3.6, 2.4, 1.7, 1.15, 1.1, 79, CAPR, stem=STEM, sr=0.45, spots=3, lean=(-0.2, 0.1))


# ================================================================ thorn hedge
LIMIT = []                                     # collider frames of the hedge in work: thorns end where a player would still be kept away from them


def outside(q):
    return min(LAY.MESH.box_dist((q.x, q.y, min(q.z, LAY.LOW)), f) for f in LIMIT)


def thorns(p, pts, rad, seed, step=1, ln=(1.2, 2.0), keep=None):
    """Long pale thorns along a briar, away from the hedge and up; shortened so that no tip stands more than 1.1 out of the collider."""
    rng = random.Random(seed)
    for i in range(1, len(pts) - 1, step):
        d = (pts[i + 1] - pts[i - 1]).normalized()
        o = V((rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), rng.uniform(0.1, 1.0)))
        side = V((0, pts[i].y, 0)) if abs(d.x) > abs(d.y) else V((pts[i].x, 0, 0)) if abs(d.y) > abs(d.z) else V((pts[i].x * 0.2, pts[i].y, 0))
        o += side.normalized() * rng.uniform(0.5, 1.1) if side.length > 0.2 else V((0, 0, 0.6))
        o = (o - d * o.dot(d)).normalized()
        k = rng.uniform(*ln)
        b0 = pts[i] + o * rad[i] * 0.55
        while k > 0.5 and LIMIT and outside(pts[i] + o * (rad[i] + k)) > 1.1:
            k -= 0.15
        b1 = pts[i] + o * (rad[i] + k)
        if k > 0.5 and (keep is None or keep(b0, b1)):
            p.tube([b0, b0.lerp(b1, 0.35), b1 + V((0, 0, 0.12))], [0.32, 0.20, 0.0], [mul(BONED, 0.62), mix(BONED, TIP, 0.45), TIP], 4, caps=(False, False), tint=0.10)


def briar(p, pts, r, seed, n=5, taper=False, k=2, step=2, keep=None, thorn=True, var=1.0):
    q = smooth(pts, k)
    rng = random.Random(seed)
    N = len(q) - 1
    rad = [r * rng.uniform(0.86, 1.12) for _ in q]
    rad[0] = r
    rad[-1] = r
    if taper:
        rad = [r * (1.12 - 0.80 * (i / N) ** 1.6) if i < N else 0.0 for i in range(N + 1)]
    c = mul(p.pick(BRIAR, 0.08), var)
    p.tube(q, rad, [mul(c, 0.86 + 0.34 * min(1.0, v.z / 14) + 0.10 * (i % 2)) for i, v in enumerate(q)], n, tint=0.20)
    if thorn:
        thorns(p, q, rad, seed + 1, step, keep=keep)
    return q, rad


def core(p, spots, seed):
    """Thin dark filling in the middle, so the hedge is closed to the eye between the briars. spots = (x, y, z, along, height, turned)."""
    rng = random.Random(seed)
    for x, y, z, w, h, turned in spots:
        p.rock((x, y, z), (w, 1.5, h), DARK, m=Rz(90 if turned else 0) @ Ry(rng.uniform(-5, 5)), cut=0.12, top=0.94, var=0.16)


def leaves(p, spots, seed, pal=LEAF, w=0.9):
    rng = random.Random(seed)
    for x, y, z in spots:
        sg = -1 if y < 0 else 1
        for _ in range(3):
            leaf(p, (x, y, z), (rng.uniform(-1, 1), sg * rng.uniform(0.35, 0.8), rng.uniform(-0.5, 0.7)), rng.uniform(1.2, 1.6), w * rng.uniform(0.8, 1.1), pal)


def upright(p, x, y, h, r, seed, bend, keep=None):
    """Rooted briar that climbs through the hedge and ends in a bent horn-like point above it."""
    pts = [V((x, y * 1.1, -0.1)), V((x + bend * 0.5, y * 1.15, h * 0.28)), V((x - bend * 0.5, -y * 0.9, h * 0.56)), V((x + bend * 0.2, y * 0.9, h * 0.82)), V((x + bend * 1.7, y * 0.6, h))]
    briar(p, pts, r, seed, taper=True, keep=keep, var=1.18)
    for sg in (-1, 1):
        p.tube([(x, y * 1.05, 1.5), (x + sg * 0.8, y * 1.25, 0.6), (x + sg * 1.6, y * 1.45, 0.0)], [r * 0.8, r * 0.6, 0.0], [BRIAR[1], BRIAR[0], BRIAR[2]], 5)


HR = (0.66, 0.62, 0.60, 0.58, 0.54, 0.50, 0.44)


def limit(mod):
    LIMIT[:] = LAY.MESH.box_frames(mod["boxes"])


@builder("thorn-hedge-straight")
def _(p, g, r):
    limit(r)
    core(p, [(x, 0, z + 0.3 * (k % 2), 5.7, 5.4, False) for z in (0, 4.5, 8.9) for k, x in enumerate((-5.3, 0.1, 5.3))], 3)
    for j, z in enumerate(LAY.HEDGE_Z):                       # two briars per joint height, braided: one in front, one behind, crossing at the joints and in the middle
        for sg in (-1, 1):
            up = 0.9 * (1 if (j % 2) else -1)
            pts = [V((-8, 0, z)), V((-5.4, 1.5 * sg, z + up * sg)), V((-1.6, 1.3 * sg, z + 0.3 * up)), V((1.6, -1.3 * sg, z - 0.3 * up)), V((5.4, -1.5 * sg, z - up * sg)), V((8, 0, z))]
            briar(p, pts, HR[j], 20 + j * 2 + (sg > 0), step=3 if j % 2 else 2)
    for x, y, h, q in ((-6.2, -1.4, 16.6, 0.8), (-2.0, 1.4, 15.8, -1.0), (2.8, -1.4, 16.9, -0.9), (6.0, 1.4, 16.2, -0.7)):
        upright(p, x, y, h, 0.74, int(x * 10) + 90, q)
    leaves(p, ((-4.4, -1.9, 12.2), (0.4, -1.9, 8.2), (5.2, -1.8, 13.0), (-6.8, 1.9, 9.4), (3.0, 1.9, 11.2), (4.6, -2.0, 5.2)), 5)
    for k, (x, y, z) in enumerate(((-3.4, -2.0, 6.8), (1.0, -2.0, 11.2), (0.6, 2.0, 7.4))):
        bud(p, g, (x, y, z), (0.2, y, 0.5), 1.15, 40 + k)


@builder("thorn-hedge-corner")
def _(p, g, r):
    limit(r)
    core(p, [(x, 0, z, 4.6, 5.4, False) for z in (0, 4.5, 8.9) for x in (-5.8, -1.6)] + [(0, y, z + 0.2, 4.6, 5.4, True) for z in (0, 4.5, 8.8) for y in (1.8, 5.8)], 13)
    for j, z in enumerate(LAY.HEDGE_Z):
        up = 0.8 if j % 2 else -0.8
        for sg in (-1, 1):
            a = 1.45 * sg
            briar(p, [V((-8, 0, z)), V((-5.4, a, z + up * sg)), V((-2.4, -a * 0.8, z)), V((a * 0.95, -a * 0.95, z + up * sg * 0.6)), V((a * 0.8, 2.4, z)), V((-a, 5.4, z - up * sg)), V((0, 8, z))], HR[j], 120 + j * 2 + (sg > 0), step=3)
    post = smooth([V((0.1, -0.1, -0.2)), V((-0.3, 0.3, 4)), V((0.4, -0.4, 8.5)), V((-0.1, 0.1, 13)), V((1.3, -1.3, 17.3))], 2)
    p.tube(post, [1.75, 1.5, 1.45, 1.35, 1.3, 1.15, 0.95, 0.6, 0.0], [mul(BRIAR[1], 0.85 + 0.05 * i) for i in range(9)], 8, tint=0.2)
    for a in (-100, -20, 40, 190):
        e = V((math.cos(math.radians(a)), math.sin(math.radians(a)), 0))
        p.tube([e * 0.8 + V((0, 0, 2.4)), e * 1.8 + V((0, 0, 1.0)), e * 3.1 + V((0, 0, 0))], [0.8, 0.62, 0.0], [BRIAR[1], BRIAR[0], BRIAR[2]], 5)
    upright(p, -5.6, -1.4, 16.0, 0.72, 151, 0.8)
    with p.at(Rz(90)):
        LIMIT[:] = LAY.MESH.box_frames([LAY.A("rear arm", -2.2, 8, -2.2, 2.2, 0, 15)])      # the rear arm in this turned frame
        upright(p, 5.6, -1.4, 16.2, 0.70, 152, -0.8)
        leaves(p, ((4.0, -1.9, 12.2), (6.4, -1.9, 7.4)), 16)
    leaves(p, ((-4.2, -1.9, 11.6), (-6.6, -1.9, 6.6), (-3.0, 1.9, 9.6)), 15)
    mini_skull(p, T(1.2, -2.0, 9.2) @ Rz(38), 1.25, horns=1.9)
    bud(p, g, (-4.8, -2.0, 8.6), (0, -1, 0.5), 1.15, 160)
    bud(p, g, (1.75, 4.6, 10.4), (1, 0, 0.5), 1.15, 161)


@builder("thorn-hedge-end")
def _(p, g, r):
    limit(r)
    core(p, [(x, 0, z, 5.4, 5.4, False) for z in (0, 4.5, 8.9) for x in (-5.4, -0.6)] + [(2.0, 0, 0, 3.2, 5.6, False), (1.8, 0, 4.4, 3.0, 5.4, False)], 23)
    for j, z in enumerate(LAY.HEDGE_Z):
        up, x = (0.9 if j % 2 else -0.9), 3.3 - 0.22 * j
        for sg in (-1, 1):
            a = 1.5 * sg
            briar(p, [V((-8, 0, z)), V((-5.4, a, z + up * sg)), V((-1.8, -a * 0.9, z)), V((x - 0.8, a * 0.8, z + 0.5)), V((x + 0.5, -a * 0.3, max(0.5, z - 1.0))), V((x - 1.0, -a * 1.1, max(0.0, z - 3.2)))], HR[j], 220 + j * 2 + (sg > 0), taper=True, step=3)
    for x, y, h, q in ((-6.0, -1.4, 16.5, 0.8), (-2.4, 1.4, 15.8, 0.9), (0.6, -1.4, 15.0, -0.7)):
        upright(p, x, y, h, 0.72, int(x * 10) + 290, q)
    G.pole(p, (3.4, 0, 0), (3.75, 0, 15.4), 0.78, tip=2.8, n=8)
    for z in (4.2, 9.6):
        p.rope_round((3.4 + 0.023 * z, 0, z), (0.02, 0, 1), 0.82, 3, th=0.2, h=0.34)
    mini_skull(p, T(3.6, -1.0, 11.0), 1.25, horns=1.7)
    for sg in (-1, 1):
        p.log((3.6 + sg * 0.3, -0.8, 9.6), (3.6 + sg * 0.4, -1.0, 7.9), 0.07, n=4, pal=[ROPE], cap=None)
        p.spike((3.6 + sg * 0.4, -1.0, 8.1), (3.6 + sg * 0.5, -1.05, 6.8), 0.2, n=4)
    leaves(p, ((-4.4, -1.9, 11.4), (-0.4, -1.9, 8.0), (-6.6, 1.9, 7.8), (-1.6, 1.8, 11.4)), 25)
    for k, (x, y, z) in enumerate(((-3.0, -2.0, 6.4), (0.4, -1.9, 11.4), (-4.8, 2.0, 10.4))):
        bud(p, g, (x, y, z), (0.2, y, 0.5), 1.15, 240 + k)


@builder("thorn-hedge-arch")
def _(p, g, r):
    limit(r)
    half, clear = LAY.HEDGE_GAP["half"], LAY.HEDGE_GAP["clear"]
    free = lambda a, b: all(abs(q.x) > half + 0.1 or q.z > clear + 0.1 for q in (a, a.lerp(b, 0.5), b))  # noqa: E731
    core(p, [(sg * 6.3, 0, z, 3.5, 5.2, False) for z in (0, 4.2, 8.4) for sg in (-1, 1)] + [(x, 0, 10.7, 4.8, 3.4, False) for x in (-3.2, 0.2, 3.4)], 33)
    for j, z in enumerate(LAY.HEDGE_Z):                       # every joint pair sweeps up and over the opening
        top, sidex = 10.7 + 0.62 * j, 5.0 + 0.30 * j
        for sg in (-1, 1):
            a = 1.5 * sg
            half_ = [V((-8, 0, z)), V((-6.7, a, z + 0.9)), V((-sidex, -a * 0.8, min(top - 1.2, max(z + 1.9, 8.6)))), V((-3.0, a * 0.9, top + 0.1))]
            briar(p, half_ + [V((0, -a * 0.5, top + 0.5))] + [V((-q.x, q.y, q.z)) for q in reversed(half_)], HR[j], 320 + j * 2 + (sg > 0), k=1 if j % 2 else 2, step=3 if j % 2 == 0 else 2, keep=free)
    for sg in (-1, 1):
        upright(p, sg * 5.4, -1.4, 15.6, 0.74, 340 + sg, sg * 0.7, keep=free)
        upright(p, sg * 6.8, 1.4, 16.2, 0.70, 350 + sg, -sg * 0.5, keep=free)
    skull(p, T(0, -2.0, 13.4), 1.3, horns=4.2, tusk=1.0)
    leaves(p, ((-6.6, -1.9, 10.2), (6.4, -1.9, 7.4), (-3.4, 1.9, 13.2), (6.8, 1.9, 9.8), (3.6, -1.9, 14.0)), 35)
    for k, (x, y, z) in enumerate(((-6.0, -2.0, 6.0), (6.2, -2.0, 10.4), (-2.8, 1.9, 12.0))):
        bud(p, g, (x, y, z), (0.2, y, 0.5), 1.15, 360 + k)


# ================================================================ roots and vines
@builder("root-arch")
def _(p, g, r):
    line, rad = [V(q) for q, _ in LAY.ROOT], [k for _, k in LAY.ROOT]
    pts = smooth(line, 2)
    rr = [rad[min(len(rad) - 1, i // 2)] if i % 2 == 0 else (rad[i // 2] + rad[min(len(rad) - 1, i // 2 + 1)]) / 2 for i in range(len(pts))]
    rng = random.Random(4)
    rr = [q * rng.uniform(0.92, 1.08) for q in rr]
    bark = [hx("#33272A"), hx("#5E463C")]
    p.tube(pts, rr, [mix(bark[0], bark[1], min(1, max(0, q.z / 13))) for q in pts], 9, tint=0.20)
    wind = []                                                  # second root wound round the first
    N = len(pts) - 1
    for i in range(0, N + 1):
        d = (pts[min(N, i + 1)] - pts[max(0, i - 1)]).normalized()
        u = V((0, 1, 0))
        w = d.cross(u).normalized()
        a = 1.0 + 2.35 * TAU * i / N * 0.5
        wind.append(pts[i] + (u * math.cos(a) + w * math.sin(a)) * rr[i] * 1.02)
    p.tube(wind, [0.72 if 0 < i < N else 0.8 for i in range(N + 1)], [mul(bark[1], 0.92 + 0.12 * (i % 2)) for i in range(N + 1)], 6, tint=0.16)
    for sg in (-1, 1):                                         # claw roots at both feet, outside the passage
        for k, (a, ln) in enumerate(((-80, 3.2), (-28, 3.4), (28, 3.2), (82, 3.3))):
            e = V((sg * math.cos(math.radians(a)), math.sin(math.radians(a)), 0))
            b = V((sg * 9.8, 0, 0))
            p.tube([b + e * 1.0 + V((0, 0, 2.3)), b + e * 2.3 + V((0, 0, 1.0)), b + e * ln + V((0, 0, 0.0))], [0.9, 0.62, 0.0], [bark[1], mix(*bark, 0.5), bark[0]], 6)
    for x, z, d, ln in ((-7.0, 11.0, (-0.8, -0.3, 0.9), 3.4), (-2.4, 14.2, (-0.2, 0.3, 1), 2.4), (3.0, 14.0, (0.5, -0.4, 1), 3.0), (8.2, 10.0, (1, 0.2, 0.7), 3.2), (-9.4, 6.4, (-1, 0.4, 0.35), 2.6)):
        a = min(pts, key=lambda q: (q.x - x) ** 2 + (q.z - z) ** 2)
        G.limb(p, a, d, ln + 1.2, 0.55, (bark[1], mul(bark[1], 1.25)), random.Random(int(x * 10) + 200), 5, 3, 0.3)
    for i0, i1, s in ((1, 5, (0.25, -1, 0)), (6, 9, (0, -1, 0.5)), (10, 14, (0, -1, 0.3)), (2, 5, (0, 1, 0)), (9, 12, (0, 1, 0.4))):
        crack(g, pts, rr, i0, i1, s, 0.24)
    G.clip_ground(p, -0.25)
    G.clip_ground(g, -0.25)
    for x, y in ((-10.8, -3.0), (10.6, 2.8), (9.0, -3.2)):
        p.rock((x, y, 0), (1.8, 1.5, 1.1), CHAR, m=Rz(x * 20))
    shroom(p, g, -7.6, -2.3, 0.8, 0.72, 0.66, 401, CAPR, spots=2)
    shroom(p, g, -6.8, -2.9, 0.45, 0.5, 0.46, 402, CAPO, spots=1, n=6)


def twigleaf(p, q, seed, n=6, w=0.95, front=True):
    """Dry leaves along a vine that lies on a face towards -Y."""
    rng = random.Random(seed)
    for k in range(n):
        i = 1 + int((len(q) - 2) * (k + rng.uniform(0.1, 0.8)) / n)
        a = q[min(i, len(q) - 1)]
        sg = -1 if k % 2 else 1
        leaf(p, a + V((0, -0.15, 0)), (sg * rng.uniform(0.5, 1.0), -0.28, rng.uniform(-0.75, 0.25)), rng.uniform(1.25, 1.75), w * rng.uniform(0.85, 1.15), LEAF if rng.random() < 0.75 else OCHRE, up=(0, -1, 0), curl=0.08)


@builder("vine-wall-a")
def _(p, g, r):
    rng = random.Random(9)
    for k, (x0, x1, h, q) in enumerate(((-3.6, -7.0, 10.6, 0.42), (-3.0, -3.8, 13.4, 0.50), (-1.0, 0.4, 14.0, 0.54), (2.6, 3.6, 12.6, 0.48), (3.2, 7.0, 11.4, 0.42), (1.4, 5.4, 7.6, 0.36), (-2.0, -6.0, 6.4, 0.36))):
        n = 6
        pts = [V((x0 + (x1 - x0) * (i / n) ** 0.8 + (0.55 * math.sin(i * 2.1 + k) if 0 < i else 0), 0.25 + 0.22 * math.sin(i * 1.7 + k * 2), h * i / n - (0.1 if i == 0 else 0))) for i in range(n + 1)]
        pts = smooth(pts, 2)
        c = mul(p.pick(BRIAR, 0.05), 1.25)
        p.tube(pts, [q * (1.15 - 0.85 * i / (len(pts) - 1)) if i < len(pts) - 1 else 0.0 for i in range(len(pts))], [mul(c, 0.8 + 0.3 * i / len(pts)) for i in range(len(pts))], 6, tint=0.16)
        for i in (4, 7, 9):                                        # side shoots
            sg = rng.choice((-1, 1))
            if abs(pts[i].x + sg * 2) < 7.2:
                e = [pts[i], pts[i] + V((sg * 1.1, -0.1, 0.7)), pts[i] + V((sg * 2.0, 0.0, 0.7 + rng.uniform(-0.3, 1.0)))]
                p.tube(e, [q * 0.55, q * 0.4, 0.0], [c, c, mul(c, 1.2)], 5)
                leaf(p, e[-1] + V((0, -0.1, 0)), (sg, -0.25, -0.35), 1.5, 0.9, LEAF, up=(0, -1, 0), curl=0.08)
        twigleaf(p, pts, 60 + k, 7)
        for i in (3, 6, 8):
            b = pts[i] + V((0, -q * 0.4, 0))
            p.tube([b, b + V((rng.uniform(-0.5, 0.5), -0.75, 0.35))], [0.17, 0.0], [BONED, TIP], 4)
    for x, y, w in ((-3.4, -0.2, 1.8), (-0.8, -0.2, 1.9), (2.8, -0.2, 2.0)):
        p.rock((x, y, 0), (w * 1.2, w * 0.8, w * 0.5), ASH, m=Rz(x * 9))
    for k, (x, z) in enumerate(((-5.2, 8.0), (-1.6, 10.6), (2.0, 6.6), (5.2, 9.4), (-3.2, 4.2))):
        bud(p, g, (x, -0.1, z), (0.25 * (-1) ** k, -0.55, -1), 1.0, 70 + k)


@builder("vine-wall-b")
def _(p, g, r):
    rng = random.Random(5)
    ends = [(-7.0, 14.0), (0.1, 14.3), (7.0, 14.0)]
    for (x0, z0), (x1, z1) in zip(ends, ends[1:]):              # rope sagging between three bone hooks
        G.twist(p, [(x0 + (x1 - x0) * i / 8, 0.2, z0 + (z1 - z0) * i / 8 - 1.1 * (1 - (i / 4 - 1) ** 2)) for i in range(9)], 0.32, 4, n=4)
    for x, z in ends:
        p.horn((x, 0.75, z + 0.1), (0, -1, -0.3), (0, 0.1, 1), 2.0, 0.34, segs=5, n=5, collar=True)
    for k, (x, lo, q) in enumerate(((-6.6, 7.4, 0.30), (-5.2, 3.6, 0.36), (-3.6, 0.0, 0.42), (-2.1, 5.8, 0.32), (-0.4, 8.6, 0.28), (1.2, 3.0, 0.36), (2.9, 6.4, 0.32), (4.6, 0.0, 0.42), (6.3, 5.0, 0.32))):
        t = (x + 7) / 7.1 if x < 0.1 else (x - 0.1) / 6.9
        top = 14.1 - 1.1 * (1 - (2 * t - 1) ** 2)
        n = 5
        pts = smooth([V((x + (0.45 * math.sin(i * 1.9 + k * 1.3) if i else 0), 0.15 + 0.2 * math.cos(i * 2.2 + k), top + (lo - top) * i / n)) for i in range(n + 1)], 2)
        c = mul(p.pick(BRIAR, 0.05), 1.25)
        end = lo <= 0
        p.tube(pts, [q * (0.9 + 0.3 * i / len(pts)) if end else q * (1.05 - 0.6 * i / len(pts)) for i in range(len(pts))], [mul(c, 1.1 - 0.25 * i / len(pts)) for i in range(len(pts))], 6, tint=0.16)
        p.rope_round((x, 0.18, top), (1, 0, 0), 0.46, 2, n=6, th=0.12, h=0.24, col=c)
        twigleaf(p, pts, 80 + k, max(4, round((top - lo) / 1.5)), w=0.9)
        if end:
            for sg in (-1, 1):
                p.tube([pts[-1] + V((0, 0, 0.9)), pts[-1] + V((sg * 0.8, -0.1, 0.4)), pts[-1] + V((sg * 1.5, -0.1, 0.0))], [q * 0.9, q * 0.7, 0], [c, c, mul(c, 0.8)], 5)
        else:
            pod(p, g, frame(pts[-1] + V((0, 0, 0.25)), pts[-1] + V((rng.uniform(-0.2, 0.2), -0.15, -1))), 0.55, 1.5, 90 + k, n=4, gap=0.28)


@builder("trophy-tree")
def _(p, g, r):
    trunk, rad = G.dead_tree(p, 14.5, 1.75, (0.7, 0.2), 44, (), bark=("#4A3028", "#7A5442"))
    top, bark = trunk[-1], (hx("#6A4838"), hx("#93694F"))
    arms = {"left": [(-0.1, 0, 10.4), (-2.6, -0.3, 13.0), (-6.2, -0.5, 14.4), (-9.4, -0.4, 14.0), (-11.8, -0.2, 16.2)], "right": [(0.5, 0, 11.6), (3.2, -0.4, 14.6), (6.6, -0.6, 15.4), (9.6, -0.4, 14.8), (12.0, 0.0, 17.2)],
            "up": [tuple(top - V((0, 0, 0.6))), (0.0, 0.5, 17.6), (-1.6, 0.9, 20.4), (-1.0, 1.0, 23.8)], "up2": [tuple(top - V((0, 0, 0.6))), (2.2, 0.2, 17.4), (3.8, 0.4, 19.6), (6.0, 0.2, 22.4)],
            "back": [(0.4, 0.4, 12.2), (-0.6, 2.4, 14.4), (-3.0, 4.2, 17.0)]}
    for k, (nm, a) in enumerate(arms.items()):
        q = smooth(a, 2)
        r0 = (0.95, 0.95, 0.8, 0.7, 0.62)[k]
        p.tube(q, [r0 * (1 - 0.72 * i / (len(q) - 1)) if i < len(q) - 1 else 0.0 for i in range(len(q))], [mix(*bark, i / len(q)) for i in range(len(q))], 7, tint=0.16)
        for i in range(3, len(q) - 1, 2):
            G.limb(p, q[i], (0.4 * (-1) ** i + (q[i].x > 0) * 0.3, 0.3 * (-1) ** k, 1), 2.8, r0 * 0.36, bark, random.Random(k * 9 + i), 5, 3, 0.35)

    def hang(x, y, z0, z1, fn):
        p.log((x, y, z0), (x, y, z1), 0.09, n=4, pal=[ROPE], cap=None)
        p.rope_round((x, y, z0 + 0.35), (1, 0, 0.05), 0.62, 2, n=7, th=0.12, h=0.2)
        fn(T(x, y, z1 - 0.95))
    hang(-10.2, -0.4, 14.2, 10.6, lambda m: mini_skull(p, m @ Rz(-12), 1.05))
    hang(-3.2, -0.3, 13.2, 11.0, lambda m: mini_skull(p, m @ Rz(10), 0.95, horns=1.3))
    hang(5.0, -0.5, 14.9, 11.4, lambda m: mini_skull(p, m @ Rz(8), 1.15, horns=1.7))
    hang(10.4, -0.3, 14.9, 10.4, lambda m: mini_skull(p, m @ Rz(-14), 1.0))
    banner(p, T(-6.6, -0.95, 14.4), 3.0, 6.2, teeth=3, seed=5)
    banner(p, T(7.8, -1.0, 15.2), 2.6, 5.6, teeth=3, seed=8, emb=False)
    for x, z, w in ((-6.6, 14.35, 3.6), (7.8, 15.15, 3.2)):
        p.log((x - w / 2, -0.85, z), (x + w / 2, -0.85, z), 0.2, n=6, pal=WOODL, rings=False)
        for sg in (-1, 1):
            p.rope_round((x + sg * w * 0.32, -0.75, z), (1, 0, 0), 0.42, 1, n=6, th=0.12, h=0.3)
    skull(p, T(0.35, -1.95, 8.9), 1.35, horns=3.6)
    p.rope_round((0.2, 0, 6.5), (0.03, 0, 1), 1.65, 3, n=8, th=0.22, h=0.38)
    G.shield(p, T(0.25, -1.95, 4.3) @ Rx(84), 1.5)
    G.spear(p, (2.9, -1.5, -0.1), (2.2, -1.9, 8.2))
    G.spear(p, (-2.7, -1.3, -0.1), (-2.5, -2.2, 7.4))
    p.rock((3.1, 1.6, 0), (2.0, 1.7, 1.2), STONED)
    p.rock((-2.9, 1.4, 0), (1.7, 1.5, 1.0), STONED, m=Rz(40))
    mini_skull(p, T(-3.4, -2.6, 0.55) @ Rz(-30), 0.9)
    G.bone(p, (-2.2, -3.0, 0.25), (-0.4, -3.4, 0.25), 0.22)
    G.bone(p, (0.8, -3.2, 0.25), (2.2, -2.6, 0.25), 0.2)


# ================================================================ pods and farms
@builder("pod-plant-a")
def _(p, g, r):
    clod(p, 2.7, 2.4, 14, 0.34, stones=4)
    for k, (pts, q, h) in enumerate(((((0, 0.1, 0), (0.5, 0.3, 2.2), (0.1, 0.2, 5.4)), 1.35, 3.9), (((-0.3, -0.3, 0), (-1.5, -0.5, 1.6), (-1.7, -0.6, 3.1)), 1.05, 2.9), (((0.4, -0.3, 0), (1.5, -0.6, 1.3), (1.9, -0.7, 2.2)), 0.90, 2.5))):
        q_ = smooth(pts, 2)
        c = mul(BRIAR[1], 1.1)
        p.tube(q_, [(0.62 - 0.05 * i) * q / 1.1 for i in range(len(q_))], [mul(c, 0.8 + 0.1 * i) for i in range(len(q_))], 7)
        t = q_[-1] + V((0, 0, -0.25))
        d = (q_[-1] - q_[-2]).normalized() * 0.35 + V((0, 0, 1))
        pod(p, g, frame(t, t + d), q, h, 500 + k, n=5, gap=0.32)
        for i in range(5):                                         # collar leaves under the pod
            a = TAU * i / 5 + k
            leaf(p, t + V((0, 0, 0.15)), (math.cos(a), math.sin(a), 0.35), q * 1.25, q * 0.62, LEAF, curl=0.35)
        for i in (2, 3):
            b = q_[i]
            p.tube([b, b + V((0.9 * (-1) ** (i + k), -0.5, 0.35))], [0.2, 0.0], [BONED, TIP], 4)
    for i in range(7):
        a = TAU * i / 7 + 0.2
        leaf(p, (math.cos(a) * 0.5, math.sin(a) * 0.5, 0.35), (math.cos(a), math.sin(a), 0.62), 2.9, 1.15, LEAF, curl=0.30)


@builder("pod-plant-b")
def _(p, g, r):
    clod(p, 3.0, 2.7, 24, 0.34, pal=CHAR, stones=5)
    for k, (x, y, q, h, tx, ty) in enumerate(((0.0, 0.7, 1.45, 3.7, 6, 0), (-1.75, -0.1, 1.15, 2.7, 2, -24), (1.8, 0.0, 1.20, 2.9, 2, 24), (-0.9, 2.0, 0.85, 2.0, -18, -12))):
        pod(p, g, T(x, y, 0.15) @ Rx(-tx) @ Ry(ty), q, h, 520 + k, n=5, gap=0.32)
    pod(p, g, T(0.15, -1.45, 0.15) @ Rx(24), 1.10, 2.0, 530, n=6, gap=0.14, open_=0.7)
    for i in range(9):
        a = TAU * i / 9 + 0.1
        leaf(p, (math.cos(a) * 1.6, math.sin(a) * 1.5, 0.25), (math.cos(a), math.sin(a), 0.42), 2.2, 1.15, LEAF if i % 3 else OCHRE, curl=0.22)


@builder("mushroom-farm-a")
def _(p, g, r):
    for sg in (-1, 1):                                             # trestles
        x = sg * 5.2
        p.beam((x, -2.2, 0), (x, 0.55, 7.4), 0.85, 0.75, WOOD, up=V((1, 0, 0)), end=TIP)
        p.beam((x, 2.0, 0), (x, -0.55, 7.4), 0.85, 0.75, WOODD, up=V((1, 0, 0)), end=TIP)
        p.beam((x, -1.7, 2.0), (x, 1.6, 2.0), 0.5, 0.5, WOODL, up=V((1, 0, 0)))
        p.rope_round((x, 0, 6.3), (1, 0, 0), 0.60, 4, th=0.2, h=0.34)
    p.log((-6.2, 0, 6.3), (6.2, 0, 6.3), 0.5, n=7, pal=WOODL)
    p.log((-5.6, -1.5, 2.15), (5.6, -1.5, 2.15), 0.38, n=6, pal=WOODD)
    logs = []
    for k, (x, l_) in enumerate(((-3.9, 0.3), (-1.4, -0.25), (1.2, 0.2), (3.8, -0.3))):      # rotten logs leaning on the front of the bar
        a, b = V((x, -2.7, 0.05)), V((x + l_, -0.55, 7.0 + 0.3 * (k % 2)))
        p.log(a, b, 0.92, 0.80, n=8, pal=[hx("#4E3A30"), hx("#5A4438"), hx("#43322B")], cap=hx("#A07A54"))
        logs.append((a, b))
    for k, (i, t, s, q, pal) in enumerate(((0, 0.30, -0.35, 0.80, CAPR), (0, 0.52, 0.40, 0.66, CAPR), (0, 0.76, -0.20, 0.72, CAPO), (1, 0.24, 0.30, 0.72, CAPA), (1, 0.44, -0.35, 0.80, CAPA), (1, 0.66, 0.30, 0.64, CAPA), (1, 0.86, -0.1, 0.54, CAPA),
                                           (2, 0.32, 0.0, 0.88, CAPR), (2, 0.56, -0.40, 0.66, CAPO), (2, 0.74, 0.35, 0.72, CAPR), (3, 0.22, -0.30, 0.70, CAPO), (3, 0.46, 0.30, 0.82, CAPR), (3, 0.70, -0.25, 0.66, CAPA))):
        a, b = logs[i]
        c = a.lerp(b, t) + V((s, -0.72, 0.18))
        p.tube([c + V((0, 0.35, -0.15)), c + V((0, -0.25, 0.05)), c + V((0, -0.38, 0.30))], [q * 0.32, q * 0.30, q * 0.26], [mul(STEM, 0.7), STEM, STEM], 5)
        cap(p, g, tuple(c + V((0, -0.40, 0.24))), q, q * 0.78, 600 + k, pal, tilt=(16, 0), n=7, spots=2 if pal is not CAPA else 0, gill=pal is not CAPA, warts=1 if pal is CAPA else 0)
    with p.at(T(5.3, -2.7, 0)), g.at(T(5.3, -2.7, 0)):                                    # harvest basket
        G.barrel(p, (0, 0, 0), 0.95, 1.5, pal=WOODL)
        for x, y, q in ((-0.35, 0.1, 0.5), (0.4, -0.2, 0.46), (0.1, 0.45, 0.42)):
            cap(p, g, (x, y, 1.45), q, 0.42, int(x * 90) + 640, CAPR, n=6, spots=1, gill=False)
    mini_skull(p, T(0, -0.75, 7.3), 0.85, horns=1.2)


@builder("mushroom-farm-b")
def _(p, g, r):
    rng = random.Random(12)

    def frame_(x0, x1, y0, y1, z0, z1, n):
        ln = (z1 - z0) / n
        for i in range(n):
            z = z0 + ln * (i + 0.5)
            p.cb(((x0 + x1) / 2, y0, z), (x1 - x0, 0.45, ln * 0.94), WOOD, grain=True, b=0.1)
            p.cb(((x0 + x1) / 2, y1, z), (x1 - x0, 0.45, ln * 0.94), WOODD, b=0.1)
            for x in (x0, x1):
                p.cb((x, (y0 + y1) / 2, z), (0.45, y1 - y0, ln * 0.94), WOODD, b=0.1)
        G.prism(p, [(x0 + 0.1, y0 + 0.1), (x1 - 0.1, y0 + 0.1), (x1 - 0.1, y1 - 0.1), (x0 + 0.1, y1 - 0.1)], z0 + 0.1, z1 - 0.22, [ASHD, mul(ASHD, 1.12)], bev=0.1)
    frame_(-5.0, 5.0, -3.8, 0.2, 0, 1.7, 2)
    frame_(-5.0, 5.0, 0.2, 3.8, 0, 3.3, 3)
    for x in (-5.0, 5.0):
        for y, h in ((-3.9, 2.6), (0.2, 4.1), (3.9, 6.0)):
            G.pole(p, (x, y, 0), (x, y, h), 0.42, tip=1.0)
            p.rope_round((x, y, h - 1.6), (0, 0, 1), 0.44, 2, n=7, th=0.12, h=0.24)
    k = 0
    for y, z, h0, row in ((-2.9, 1.45, 0.55, 5), (-1.3, 1.45, 0.95, 4), (1.3, 3.05, 0.65, 5), (2.8, 3.05, 1.15, 4)):
        for i in range(row):
            x = -4.0 + 8.0 * (i + 0.5 * (row == 4)) / 4 + rng.uniform(-0.25, 0.25)
            pal = (CAPR, CAPA, CAPR, CAPO)[(k * 3 + i) % 4] if row == 5 else (CAPR, CAPO)[k % 2]
            q = rng.uniform(0.60, 0.80) + (row == 4) * 0.12
            shroom(p, g, x, y + rng.uniform(-0.2, 0.2), z + h0 * rng.uniform(0.85, 1.15), q, q * 0.85, 700 + k, pal, stem=STEM, z=z - 0.1, n=6, spots=2 if pal is not CAPA else 0, gill=False, sr=q * 0.32)
            k += 1
    skull(p, T(5.0, 3.55, 6.0), 0.85)
    p.log((-6.0, -2.4, 0.0), (-5.55, 0.2, 4.7), 0.17, n=6, pal=WOODL, rings=False)       # hoe with a shoulder blade
    with p.at(T(-5.55, 0.15, 4.6) @ Rz(-90) @ Ry(12)):
        p.flat([(-0.2, 0.2), (0.25, 0.25), (1.6, 0.0), (1.9, -0.6), (0.3, -0.35), (-0.2, -0.25)], -0.12, 0.12, BONE)
        p.poly([(x, 0.12, z) for x, z in [(-0.2, 0.2), (0.25, 0.25), (1.6, 0.0), (1.9, -0.6), (0.3, -0.35), (-0.2, -0.25)]], BONED, (0, 1, 0))
        p.rope_round((0, 0, 0), (0, 0, 1), 0.24, 3, n=6, th=0.1, h=0.18)


# ================================================================ output
def fix_spec(key):
    """The pipeline writes the names of the landscape kit into the notes; this kit has its own layout, data file and document."""
    f = G.L.REPO / "assets/specs" / f"{LAY.PREFIX}{key}.json"
    t = f.read_text(encoding="utf-8")
    for a, b in (("TOY-ORC-LANDSCAPE", "TOY-ORC-PLANTS"), ("toy_orc_landscape", "toy_orc_plants"), ("toy orc landscape", "toy orc plants"), ("no collision (scattered dressing)", f"no collision on purpose: {LAY.SOFT_IDS.get(key)}")):
        t = t.replace(a, b)
    f.write_text(t, encoding="utf-8")


def sidecar(key):
    """Create the catalogue sidecar once; an existing one may carry hand-written notes and is never touched."""
    mod, aid = LAY.modules()[key], LAY.PREFIX + key
    path = G.L.REPO / "assets/catalog/models" / f"{aid}.json"
    if path.exists():
        return
    place = dict(mod["place"])
    if "goesWith" in place:
        place["goesWith"] = [LAY.PREFIX + k for k in place["goesWith"] if k != key]
    olds = [f"Replaces the look of {o} ({st}{'; ' + n if n else ''})." for o, new, _off, st, n in LAY.BASE.MAPPING if key in new] or ["New piece; replaces no old model."]
    data = {"id": aid, "summary": mod["summary"] + ".", "category": mod["cat"], "realms": ["orc"], "tags": sorted({"orc", "toy", "plants", *mod["tags"]}), "ids": [], "placement": place,
            "notes": f"Pivot, front, sockets and collision: assets/specs/{aid}.json. Kit rules, sample scene and review record: {LAY.DOC}. {LAY.status_texts(aid)[2]} No owner approval of the design is recorded. {' '.join(olds)}"}
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    mods = LAY.modules()
    if "--list" in argv:
        print("\n".join(LAY.PREFIX + k for k in mods))
        return
    names = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(mods)
    failed, sizes = [f"{k}: no builder" for k in mods if k not in BUILD], {}
    for n in (n.replace(LAY.PREFIX, "") for n in names):
        try:
            dims, tris, per = G.build(n, "--replace" in argv, sizes)
        except SystemExit as e:
            failed.append(str(e))
            continue
        fix_spec(n)
        if "--draft" not in argv:
            sidecar(n)
        print("PLANT", n, tris, dims, "lo", sizes[n][1], per, "SIZE " + "; ".join(sizes[n][2]) if sizes[n][2] else "")
    if failed:
        raise SystemExit("\n".join(["FAILED", *failed]))


if __name__ == "__main__":
    main()
