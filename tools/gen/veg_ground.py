"""Vegetation kit, flowers and ground cover: daisy, poppy, bluebell, lavender, sunflower, buttercup, foxglove, wild-mix
patches, grass tufts, tall grass, clover, reeds, cattails, lily pads, mushrooms (red, brown, cluster, glowing elven),
ferns, ivy, moss, root and leaf-litter patches. Every asset is a small patch of several plants so that one instance
already reads as a cluster; LOD steps thin the plant count. No collision."""
from __future__ import annotations

import math
import random

from mathutils import Vector as V

import veg_lib as VL
import veg_plants as P
import veg_trim as T
from veg_lib import UP, WHITE, hexlin, jit, ico, leaf, lathe, ribbon, tube
from veg_plants import blade, bell, berry, mound, mushroom, petal_ring, rot_z, stem, BLADE_R, STEM_R

SW = {"white": 0, "cream": 1, "yellow": 2, "orange": 3, "red": 4, "pink": 5, "magenta": 6, "violet": 7, "blue": 8, "lightblue": 9, "lavender": 10, "purple": 11}
GREEN = [hexlin("#F2F8E6"), hexlin("#E6F2D2"), hexlin("#F8FFE8")]


def disc_pts(rnd, n, R, mind=0.0):
    pts = []
    tries = 0
    while len(pts) < n and tries < n * 40:
        tries += 1
        a, r = rnd.uniform(0, 6.2832), R * math.sqrt(rnd.uniform(0.0, 1.0))
        p = V((math.cos(a) * r, math.sin(a) * r, 0))
        if all((p - q).length >= mind for q in pts):
            pts.append(p)
    return pts


def basal_leaves(vm, c, n, L_, rnd, cell="leaf long", lift=0.35, tint=None, width=0.28, double=False):
    for i in range(n):
        a = rnd.uniform(0, 6.28) if n > 1 else 0.0
        a = 2 * math.pi * i / n + rnd.uniform(-0.3, 0.3)
        d = V((math.cos(a), math.sin(a), 0))
        axis = (d + V((0, 0, lift + rnd.uniform(-0.1, 0.1)))).normalized()
        leaf(vm, V(c), axis, UP, L_ * rnd.uniform(0.8, 1.1), L_ * width, cell, jit(rnd, tint or WHITE, 0.1), None, 0.0, double, curl=0.1, droop=0.15)


# ------------------------------------------------------------------ flower heads
def head_daisy(vm, top, rnd, s=1.0, lod=0):
    petal_ring(vm, top, 13 if lod == 0 else 8, 0.075 * s, 0.026 * s, UP, 0.08, SW["white"], WHITE, rnd, 0.06)
    P.dome(vm, top + V((0, 0, 0.004)), 0.026 * s, 0.022 * s, 6, 8)


def head_poppy(vm, top, rnd, s=1.0, lod=0, nrm=UP):
    petal_ring(vm, top, 4, 0.085 * s, 0.1 * s, nrm, 0.75, SW["red"], WHITE, rnd, 0.16, spin=rnd.uniform(0, 6), shape="ovate")
    P.dome(vm, top + V((0, 0, 0.004)), 0.02 * s, 0.03 * s, 6, 9)


def head_buttercup(vm, top, rnd, s=1.0, lod=0):
    petal_ring(vm, top, 5, 0.04 * s, 0.045 * s, UP, 0.7, SW["yellow"], WHITE, rnd, 0.14, spin=rnd.uniform(0, 6), shape="ovate")
    P.dome(vm, top, 0.011 * s, 0.012 * s, 5, 8)


def head_wild(vm, top, rnd, kind, s=1.0, lod=0):
    {"daisy": head_daisy, "poppy": head_poppy, "buttercup": head_buttercup}[kind](vm, top, rnd, s, lod)


def flower_plant(vm, base, kind, h, rnd, lod, with_leaves=True, tint_leaf=None):
    lean = V((rnd.uniform(-1, 1), rnd.uniform(-1, 1), 0)) * h * 0.12
    top = V(base) + lean + V((0, 0, h))
    stem(vm, base, top, 0.006 + 0.002 * h, 0.004, bend=V((lean.y, -lean.x, 0)) * 0.3, sides=3, segs=2, col=jit(rnd, WHITE, 0.08))
    head_wild(vm, top, rnd, kind, 0.85 + 0.3 * h, lod)
    if with_leaves:
        basal_leaves(vm, base, 3 if lod == 0 else 2, 0.16 + 0.1 * h, rnd, "leaf long", 0.3, tint_leaf or hexlin("#F0F8DC"), 0.3)


def render_daisy(vm, lod):
    rnd = random.Random(601)
    pts = disc_pts(rnd, 7, 0.55, 0.22)
    for i, p in enumerate(pts):
        h = rnd.uniform(0.2, 0.42)
        keep = i % (1, 2, 3)[lod] == 0
        r2 = random.Random(rnd.randrange(999))
        if keep:
            flower_plant(vm, p, "daisy", h, r2, lod)
    for i in range(5 if lod == 0 else 2):
        a = rnd.uniform(0, 6.28)
        basal_leaves(vm, V((math.cos(a), math.sin(a), 0)) * rnd.uniform(0.0, 0.5), 5, 0.14, rnd, "leaf long", 0.1, hexlin("#EAF4D0"), 0.45)


def render_poppy(vm, lod):
    rnd = random.Random(611)
    pts = disc_pts(rnd, 6, 0.6, 0.3)
    for i, p in enumerate(pts):
        if i % (1, 2, 3)[lod]:
            continue
        r2 = random.Random(rnd.randrange(999))
        h = r2.uniform(0.38, 0.62)
        flower_plant(vm, p, "poppy", h, r2, lod, True, hexlin("#DDEBB8"))
        if r2.random() < 0.5 and lod == 0:       # bud
            bp = p + V((r2.uniform(-0.12, 0.12), r2.uniform(-0.12, 0.12), 0))
            top = bp + V((0.04, 0, h * 0.8))
            stem(vm, bp, top, 0.005, 0.004, bend=V((0.05, 0.02, 0)), sides=3, segs=2)
            ico(vm, top + V((0, 0, 0.03)), 0.025, 0, (1, 1, 1.4), 0.0, 1, lambda u: VL.palette_uv(0), WHITE, ncen=top)


def render_bluebell(vm, lod):
    rnd = random.Random(621)
    pts = disc_pts(rnd, 6, 0.6, 0.3)
    for i, p in enumerate(pts):
        r2 = random.Random(rnd.randrange(999))
        h = r2.uniform(0.28, 0.4)
        a = r2.uniform(0, 6.28)
        d = V((math.cos(a), math.sin(a), 0))
        top = p + d * 0.14 + V((0, 0, h * 0.92))
        if i % (1, 2, 3)[lod] == 0:
            spts = stem(vm, p, top, 0.006, 0.004, bend=d * 0.07, sides=3, segs=4, col=hexlin("#D8EBC0"))
            nb = 5 if lod == 0 else 3
            for k in range(nb):
                t = 0.5 + 0.46 * k / max(1, nb - 1)
                i = min(3, int(t * 4))
                sp = spts[i].lerp(spts[i + 1], t * 4 - i)
                side = rot_z(d, 1.2 * (1 if k % 2 else -1)) * 0.035
                bell(vm, sp + V((0, 0, 0.0)), (side + V((0, 0, -0.55))).normalized(), 0.055, 0.007, 0.022, SW["blue"], jit(rnd, WHITE, 0.08))
        for j in range(4 if lod == 0 else 2):
            aj = a + j * 1.57 + r2.uniform(-0.3, 0.3)
            dd = V((math.cos(aj), math.sin(aj), 0))
            blade(vm, p + dd * 0.02, dd, 0.34, 0.032, 0.6, jit(rnd, hexlin("#F6FFE4"), 0.08), "leaf long", (0, 0, 1, 1))


def render_lavender(vm, lod):
    rnd = random.Random(631)
    base = V((0, 0, 0))
    for m in range(2 if lod < 2 else 1):
        c = base + V((m * 0.55 - 0.27, rnd.uniform(-0.1, 0.1), 0))
        n = 13 if lod == 0 else 7
        for i in range(n):
            a = rnd.uniform(0, 6.28)
            d = V((math.cos(a), math.sin(a), 0))
            h = rnd.uniform(0.45, 0.62)
            top = c + d * rnd.uniform(0.02, 0.2) + V((0, 0, h))
            stem(vm, c + d * 0.03, top, 0.007, 0.004, bend=d * 0.04, sides=3, segs=2, col=hexlin("#C8D8A8"))
            prof = [(0.0, 0.0), (0.014, 0.012), (0.019, 0.04), (0.017, 0.085), (0.008, 0.12), (0.0, 0.135)]
            VL.lathe(vm, prof, 5, top - V((0, 0, 0.04)), "palette", T.swatch(4, 10 if i % 3 else 11), "cyl", jit(rnd, WHITE, 0.08))
        for j in range(18 if lod == 0 else 8):
            a = 2 * math.pi * j / 18 + rnd.uniform(-0.2, 0.2)
            d = V((math.cos(a), math.sin(a), 0))
            blade(vm, c + d * 0.04, d, rnd.uniform(0.18, 0.3), 0.018, 0.5, jit(rnd, hexlin("#D4E2C0"), 0.1), "leaf long", (0, 0, 1, 1), 2)


def render_sunflower(vm, lod):
    rnd = random.Random(641)
    for i in range(3 if lod < 2 else 2):
        a = 2 * math.pi * i / 3 + rnd.uniform(-0.3, 0.3)
        c = V((math.cos(a), math.sin(a), 0)) * (0.28 if i else 0.0)
        h = rnd.uniform(1.4, 1.9)
        face = V((math.cos(a + 0.4), math.sin(a + 0.4), 0.0))
        lean = face * 0.12
        top = c + lean + V((0, 0, h))
        pts = stem(vm, c, top, 0.028, 0.02, bend=-face * 0.06, sides=5 if lod == 0 else 4, segs=4, col=hexlin("#D9EAB8"))
        # head tilted toward `face`
        nrm = (face * 0.75 + V((0, 0, 0.55))).normalized()
        hc = top + nrm * 0.02
        petal_ring(vm, hc, 21 if lod == 0 else 12, 0.15, 0.06, nrm, 0.1, SW["yellow"], WHITE, rnd, 0.08)
        petal_ring(vm, hc + nrm * 0.005, 14 if lod == 0 else 8, 0.12, 0.05, nrm, 0.22, SW["orange"], WHITE, rnd, 0.08, spin=0.2)
        # seed disc
        ref = nrm.orthogonal().normalized()
        _disc_oriented(vm, hc, nrm, 0.11, 0.045, 10 if lod == 0 else 6, 7)
        for k in range(5 if lod == 0 else 2):
            t = 0.16 + 0.6 * k / 4
            lp = c + (top - c) * t
            ang = a + k * 2.4
            d = V((math.cos(ang), math.sin(ang), 0))
            leaf(vm, lp, (d + V((0, 0, 0.12))).normalized(), UP, 0.38 - 0.04 * k, 0.28 - 0.03 * k, "leaf oak", jit(rnd, hexlin("#F4FFDC"), 0.1), None, 0.0, False,
                 curl=0.1, droop=0.25)


def _disc_oriented(vm, c, nrm, r, h, sides, palette_k):
    nrm = V(nrm).normalized()
    ref = nrm.orthogonal().normalized()
    ref2 = nrm.cross(ref)
    prof = [(0.0, 0.0), (r, 0.0), (r * 1.08, h * 0.3), (r * 0.98, h * 0.8), (r * 0.4, h), (0.0, h * 1.05)]
    rings = []
    reg = T.swatch(4, palette_k)
    for i, (rr, z) in enumerate(prof):
        if rr <= 1e-5:
            rings.append([vm.vert(c + nrm * z, T.uv("palette", 0.5, 0.5, reg), WHITE, -nrm if i == 0 else nrm)])
            continue
        ring = []
        for k in range(sides + 1):
            th = 2 * math.pi * (k % sides) / sides
            d = ref * math.cos(th) + ref2 * math.sin(th)
            ring.append(vm.vert(c + nrm * z + d * rr, T.uv("palette", 0.5, 0.5, reg), WHITE, (d + nrm * 0.4) if i > 1 else -nrm))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        if len(r0) == 1:
            for k in range(sides):
                vm.face(r0[0], r1[k + 1], r1[k])
        elif len(r1) == 1:
            for k in range(sides):
                vm.face(r0[k], r0[k + 1], r1[0])
        else:
            for k in range(sides):
                vm.face(r0[k], r0[k + 1], r1[k + 1], r1[k])


def render_buttercup(vm, lod):
    rnd = random.Random(651)
    pts = disc_pts(rnd, 9, 0.62, 0.2)
    for i, p in enumerate(pts):
        if i % (1, 2, 3)[lod]:
            continue
        r2 = random.Random(rnd.randrange(999))
        flower_plant(vm, p, "buttercup", r2.uniform(0.18, 0.3), r2, lod, True, hexlin("#EEF8D2"))


def render_foxglove(vm, lod):
    rnd = random.Random(661)
    spikes = 3 if lod < 2 else 2
    for s in range(spikes):
        a = 2 * math.pi * s / 3 + 0.4
        c = V((math.cos(a), math.sin(a), 0)) * (0.3 if s else 0.0)
        h = rnd.uniform(1.0, 1.35) - 0.2 * (s == 2)
        lean = V((rnd.uniform(-0.05, 0.05), rnd.uniform(-0.05, 0.05), 0))
        top = c + lean + V((0, 0, h))
        stem(vm, c, top, 0.016, 0.008, bend=lean * 0.5, sides=4, segs=4, col=hexlin("#E0EFC0"))
        n = 12 if lod == 0 else 6
        for k in range(n):
            t = 0.3 + 0.68 * k / (n - 1)
            sp = c + (top - c) * t
            ang = k * 2.4 + a
            d = V((math.cos(ang), math.sin(ang), 0))
            size = 1.0 - 0.55 * (k / (n - 1))
            bell(vm, sp + d * 0.012, (d * 0.75 + V((0, 0, -0.45))).normalized(), 0.075 * size, 0.012 * size, 0.034 * size, SW["magenta"], jit(rnd, WHITE, 0.08))
        # unopened buds at the tip
        ico(vm, top + V((0, 0, 0.03)), 0.014, 0, (1, 1, 1.6), 0.0, 1, lambda u: VL.palette_uv(13), WHITE, ncen=top)
        basal_leaves(vm, c, 6 if lod == 0 else 3, 0.4, rnd, "leaf oak", 0.15, hexlin("#E8F4CA"), 0.34)


def render_wildmix(vm, lod, seed, kinds, count, R):
    rnd = random.Random(seed)
    pts = disc_pts(rnd, count, R, 0.2)
    for i, p in enumerate(pts):
        r2 = random.Random(rnd.randrange(999))
        kind = kinds[i % len(kinds)]
        if i % (1, 2, 4)[lod]:
            continue
        if kind == "bluebell":
            a = r2.uniform(0, 6.28)
            d = V((math.cos(a), math.sin(a), 0))
            h = r2.uniform(0.22, 0.3)
            top = p + d * 0.1 + V((0, 0, h))
            spts = stem(vm, p, top, 0.005, 0.004, bend=d * 0.05, sides=3, segs=4, col=hexlin("#D8EBC0"))
            for k in range(4):
                tt = 0.55 + 0.12 * k
                ii = min(3, int(tt * 4))
                sp = spts[ii].lerp(spts[ii + 1], tt * 4 - ii)
                bell(vm, sp, (rot_z(d, 1.3 * (1 if k % 2 else -1)) * 0.5 + V((0, 0, -0.5))).normalized(), 0.045, 0.006, 0.018, SW["blue"], WHITE)
        else:
            flower_plant(vm, p, kind, r2.uniform(0.24, 0.46), r2, lod)
    for j in range(16 if lod == 0 else 6):
        a = rnd.uniform(0, 6.28)
        d = V((math.cos(a), math.sin(a), 0))
        blade(vm, V((math.cos(a), math.sin(a), 0)) * rnd.uniform(0.0, R), d, rnd.uniform(0.18, 0.34), 0.03, rnd.uniform(0.2, 0.7),
              jit(rnd, GREEN[j % 3], 0.1))


# ------------------------------------------------------------------ grass and ground cover
def grass_tuft(vm, lod, seed, n, hmin, hmax, curl, width, seedheads=0, R=0.22):
    rnd = random.Random(seed)
    for i in range(n):
        a = rnd.uniform(0, 6.28)
        r = R * math.sqrt(rnd.uniform(0, 1))
        base = V((math.cos(a) * r, math.sin(a) * r, 0))
        d = V((math.cos(a + rnd.uniform(-0.6, 0.6)), math.sin(a + rnd.uniform(-0.6, 0.6)), 0))
        h = rnd.uniform(hmin, hmax) * (1 - 0.2 * r / max(R, 1e-3))
        cur = rnd.uniform(curl * 0.4, curl)
        tint = jit(rnd, GREEN[i % 3], 0.12, rnd.uniform(0.85, 1.05))
        if i % (1, 2, 3)[lod] and lod:
            continue
        blade(vm, base, d, h, width * rnd.uniform(0.8, 1.25), cur, tint, segs=3 if lod == 0 else 2)
    for i in range(seedheads if lod < 2 else 0):
        a = rnd.uniform(0, 6.28)
        r = R * math.sqrt(rnd.uniform(0, 0.8))
        base = V((math.cos(a) * r, math.sin(a) * r, 0))
        h = hmax * rnd.uniform(1.0, 1.25)
        d = V((math.cos(a), math.sin(a), 0))
        top = base + d * 0.04 + V((0, 0, h))
        stem(vm, base, top, 0.004, 0.003, bend=d * 0.04, sides=3, segs=2, col=hexlin("#D8E6A8"))
        VL.lathe(vm, [(0.0, 0.0), (0.009, 0.01), (0.011, 0.045), (0.006, 0.08), (0.0, 0.1)], 4, top - V((0, 0, 0.02)), "blade stem", (0.0, 0.0, 0.5, 1.0), "cyl",
                 hexlin("#F6F0B8"))


def render_clover(vm, lod):
    rnd = random.Random(701)
    mound(vm, V((0, 0, -0.01)), 0.95, 0.07, rnd, "moss clover", (0, 0, 1, 1), hexlin("#F6FFE8"), 1 if lod < 2 else 0, 0.08)
    if lod == 2:
        return
    pts = disc_pts(rnd, 34 if lod == 0 else 16, 0.8, 0.12)
    for p in pts:
        a = rnd.uniform(0, 6.28)
        c = V((p.x, p.y, 0.05))
        for k in range(3):
            ak = a + k * 2.094
            d = V((math.cos(ak), math.sin(ak), 0))
            leaf(vm, c + d * 0.01, (d + V((0, 0, 0.18))).normalized(), UP, 0.1, 0.095, "moss clover", jit(rnd, hexlin("#F6FFE0"), 0.12), None, 0.0, False, curl=0.15,
                 region=(0.2, 0.2, 0.45, 0.45), shape="diamond")
    for _ in range(8 if lod == 0 else 3):
        p = disc_pts(rnd, 1, 0.75)[0]
        top = V((p.x, p.y, 0.15 + rnd.uniform(0, 0.06)))
        stem(vm, V((p.x, p.y, 0.04)), top, 0.004, 0.003, sides=3, segs=1, col=hexlin("#D8E8B8"))
        ico(vm, top, 0.028, 0, (1, 1, 0.9), 0.0, 1, lambda u: VL.palette_uv(14), WHITE, ncen=top - V((0, 0, 0.05)))


def render_reeds(vm, lod, seed=711, hk=1.0, n0=15):
    rnd = random.Random(seed)
    n = n0 if lod == 0 else max(5, n0 // 2)
    for i in range(n):
        a = rnd.uniform(0, 6.28)
        r = 0.6 * math.sqrt(rnd.uniform(0, 1))
        base = V((math.cos(a) * r, math.sin(a) * r, 0))
        d = V((math.cos(a + 0.3), math.sin(a + 0.3), 0))
        h = rnd.uniform(1.7, 2.7) * hk
        if i % (1, 2, 3)[lod] and lod == 2:
            continue
        blade(vm, base, d, h, 0.07, rnd.uniform(0.2, 0.7), jit(rnd, GREEN[i % 3], 0.1), "blade stem", BLADE_R, 5)
        if i % 3 == 0 and lod == 0:
            blade(vm, base + d * 0.02, rot_z(d, 1.6), h * 0.7, 0.05, rnd.uniform(0.3, 0.8), jit(rnd, GREEN[(i + 1) % 3], 0.1), "blade stem", BLADE_R, 4)


def render_cattails(vm, lod):
    rnd = random.Random(721)
    n = 8 if lod == 0 else 5
    for i in range(n):
        a = rnd.uniform(0, 6.28)
        r = 0.5 * math.sqrt(rnd.uniform(0, 1))
        base = V((math.cos(a) * r, math.sin(a) * r, 0))
        d = V((math.cos(a), math.sin(a), 0))
        h = rnd.uniform(1.4, 2.1)
        top = base + d * rnd.uniform(0.02, 0.12) + V((0, 0, h))
        stem(vm, base, top, 0.012, 0.008, bend=d * 0.05, sides=4 if lod == 0 else 3, segs=3, col=hexlin("#E4F0C4"))
        hz = 0.28
        VL.lathe(vm, [(0.0, 0.0), (0.03, 0.01), (0.036, 0.06), (0.036, hz * 0.8), (0.02, hz), (0.0, hz + 0.05)], 6 if lod == 0 else 4, top - V((0, 0, hz * 0.9)), "palette",
                 T.swatch(4, 6), "cyl", jit(rnd, WHITE, 0.1))
        for k in range(2 if lod == 0 else 1):
            ak = a + 1.57 * (k * 2 - 1) + rnd.uniform(-0.3, 0.3)
            dk = V((math.cos(ak), math.sin(ak), 0))
            blade(vm, base + dk * 0.015, dk, h * rnd.uniform(0.7, 0.95), 0.05, 0.5, jit(rnd, GREEN[k], 0.1), "blade stem", BLADE_R, 4)


def render_lilypads(vm, lod, seed=731):
    rnd = random.Random(seed)
    pads = []
    tries = 0
    while len(pads) < 6 and tries < 80:
        tries += 1
        a, r = rnd.uniform(0, 6.28), 1.0 * math.sqrt(rnd.uniform(0, 1))
        c = V((math.cos(a) * r, math.sin(a) * r, 0.0))
        R = rnd.uniform(0.28, 0.52)
        if all((c - q).length > (R + qr) * 0.9 for q, qr in pads):
            pads.append((c, R))
    for i, (c, R) in enumerate(pads):
        sides = 14 if lod == 0 else 8
        notch = rnd.uniform(0, 6.28)
        tint = jit(rnd, hexlin("#F0FAD8"), 0.12, rnd.uniform(0.9, 1.05))
        hub = vm.vert(c + V((0, 0, 0.025)), T.uv("leaf oak", 0.5, 0.5), tint, UP)
        ring = []
        for k in range(sides + 1):
            th = notch + 0.18 + (2 * math.pi - 0.36) * k / sides
            p = c + V((math.cos(th) * R, math.sin(th) * R, 0.0))
            ring.append(vm.vert(p, T.uv("leaf oak", 0.5 + 0.5 * math.cos(th), 0.5 + 0.5 * math.sin(th)), tint, V((math.cos(th) * 0.15, math.sin(th) * 0.15, 1.0))))
        for k in range(sides):
            vm.face(hub, ring[k], ring[k + 1])
        # underside (so the pad is visible from below the water plane is not needed): single-sided top only
    if lod < 2:
        for fx in range(2 if lod == 0 else 1):
            c = V((rnd.uniform(-0.5, 0.5), rnd.uniform(-0.5, 0.5), 0.03))
            for ring_i, (n, L_, tilt, sw) in enumerate(((8, 0.15, 0.55, 0), (6, 0.11, 0.9, 0))):
                petal_ring(vm, c + V((0, 0, 0.02 * ring_i)), n, L_, 0.07, UP, tilt, sw, WHITE, rnd, 0.1, spin=ring_i * 0.4)
            P.dome(vm, c + V((0, 0, 0.03)), 0.03, 0.03, 6, 8)


def render_mushrooms(vm, lod, seed, items, cell, cap_region, stem_region, ground=True):
    rnd = random.Random(seed)
    for i, (x, y, R, H, lean_a) in enumerate(items):
        if lod == 2 and i > 1:
            continue
        lean = V((math.cos(lean_a), math.sin(lean_a), 0)) * rnd.uniform(0.02, 0.12) * H
        reg = cap_region[i % len(cap_region)] if isinstance(cap_region, list) else cap_region
        mushroom(vm, V((x, y, -0.01)), R, H, lean, cell, reg, stem_region, rnd, jit(rnd, WHITE, 0.06), jit(rnd, WHITE, 0.04), 9 if lod == 0 else 6)
    if ground and lod < 2:
        for i in range(3 if lod == 0 else 1):
            c = V((rnd.uniform(-0.2, 0.2), rnd.uniform(-0.2, 0.2), 0.0))
            mound(vm, c, 0.25, 0.04, rnd, "moss clover", (0, 0, 1, 1), hexlin("#C8D8A8"), 0, 0.1)


MR = {"red": (0.0, 0.0, 0.5, 0.5), "stem": (0.5, 0.0, 1.0, 0.5), "brown": (0.0, 0.5, 0.5, 1.0), "tan": (0.5, 0.5, 1.0, 1.0)}
MG = {"glow": (0.0, 0.0, 0.5, 0.5), "stem": (0.5, 0.0, 1.0, 0.5), "purple": (0.0, 0.5, 0.5, 1.0), "pale": (0.5, 0.5, 1.0, 1.0)}


def fern(vm, lod, seed, nf, flen, width_k, lift, leaflets, leaf_k=1.0, tint=None):
    rnd = random.Random(seed)
    tint = tint or hexlin("#EEF8D8")
    for i in range(nf):
        a = 2 * math.pi * i / nf + rnd.uniform(-0.25, 0.25)
        d = V((math.cos(a), math.sin(a), 0))
        L_ = flen * rnd.uniform(0.75, 1.1)
        up = lift * rnd.uniform(0.85, 1.15)
        pts = []
        for k in range(6):
            t = k / 5
            pts.append(d * (L_ * 0.75 * (t ** 1.1)) + V((0, 0, L_ * (up * math.sin(t * 1.6) * 0.8 + 0.05 * t) * (1 - 0.55 * t * t))))
        ribbon(vm, pts, [0.03 * flen, 0.026 * flen, 0.022 * flen, 0.018 * flen, 0.012 * flen, 0.0], "blade stem", BLADE_R, hexlin("#C8DC96"), face=UP, double=(lod == 0))
        if lod == 2:
            continue
        nl = leaflets if lod == 0 else leaflets // 2
        for k in range(nl):
            t = 0.12 + 0.86 * (k / max(1, nl - 1)) if nl > 1 else 0.5
            idx = min(4, int(t * 5))
            frac = t * 5 - idx
            p = pts[idx].lerp(pts[idx + 1], frac)
            tan = (pts[idx + 1] - pts[idx]).normalized()
            for side in (-1, 1):
                sd = tan.cross(UP).normalized() * side
                ax = (sd * 0.9 + tan * 0.35 + V((0, 0, 0.0))).normalized()
                size = flen * 0.2 * leaf_k * (1.0 - 0.6 * t) * rnd.uniform(0.9, 1.1)
                leaf(vm, p, ax, UP, size, size * width_k, "leaf long", jit(rnd, tint, 0.1, rnd.uniform(0.9, 1.05)), None, 0.0, False, curl=0.05, droop=0.1, shape="diamond")


def render_ivy(vm, lod, seed, kind):
    rnd = random.Random(seed)
    nv = 4 if kind == "wall" else 5
    for v in range(nv):
        x0 = (v - (nv - 1) / 2) * (0.55 if kind == "wall" else 0.5) + rnd.uniform(-0.1, 0.1)
        H = rnd.uniform(1.9, 2.6) if kind == "wall" else rnd.uniform(2.0, 2.4)
        pts = []
        for k in range(9):
            t = k / 8
            z = (H * t) if kind == "wall" else (1.7 - H * t * 0.9 if False else 2.0 - H * t)
            pts.append(V((x0 + 0.1 * math.sin(t * 7 + v), 0.0 if kind == "wall" else 0.0, z if kind != "wall" else z + 0.0)))
        if kind == "hang":
            pts = [V((x0 + 0.06 * math.sin(t * 6 + v), 0.03 * math.sin(t * 4), max(0.0, 2.0 - H * t))) for t in [k / 8 for k in range(9)]]
        rad = [0.014 * (1 - k / 12) for k in range(9)]
        if lod < 2:
            tube(vm, pts, rad, 4 if lod == 0 else 3, "bark dead", 1e9, hexlin("#A8906E"), None)
        nl = 18 if lod == 0 else 8
        for k in range(nl):
            t = k / max(1, nl - 1)
            i = min(7, int(t * 8))
            p = pts[i].lerp(pts[i + 1], t * 8 - i)
            side = 1 if k % 2 else -1
            ax = V((side * 0.75, -0.0, 0.1 if kind == "wall" else -0.5)).normalized()
            size = rnd.uniform(0.15, 0.27)
            front = V((0, -1, 0.0))
            leaf(vm, p + V((0, -0.015, 0)), ax, front, size, size * 0.85, "leaf oak", jit(rnd, hexlin("#9CB888"), 0.15, rnd.uniform(0.7, 1.0)), None, 0.0, False, curl=0.05, droop=0.1,
                 shape="diamond")
    # back plate so the panel reads as growing on a surface
    if kind == "wall" and lod < 2:
        pass


def render_moss(vm, lod):
    rnd = random.Random(741)
    for i, (x, y, R, h) in enumerate(((0.0, 0.0, 0.9, 0.12), (0.8, 0.3, 0.55, 0.09), (-0.6, 0.55, 0.5, 0.1), (0.1, -0.8, 0.5, 0.08))):
        mound(vm, V((x, y, -0.02)), R, h, rnd, "moss clover", (0, 0, 1, 1), jit(rnd, hexlin("#E8F4D0"), 0.1), 1 if lod == 0 else (1 if lod == 1 else 0), 0.14)


def render_roots(vm, lod):
    rnd = random.Random(751)
    for i in range(6):
        a = 2 * math.pi * i / 6 + rnd.uniform(-0.3, 0.3)
        d = V((math.cos(a), math.sin(a), 0))
        L_ = rnd.uniform(1.2, 2.0)
        pts = []
        for k in range(6):
            t = k / 5
            w = V((-d.y, d.x, 0)) * math.sin(t * 6 + i) * 0.1
            pts.append(d * (L_ * t) + w + V((0, 0, 0.2 * math.sin(math.pi * t) * (1 - t * 0.5) - 0.03)))
        rad = [0.14 * (1 - k / 6) + 0.025 for k in range(6)]
        if lod < 2 or i < 3:
            tube(vm, pts, rad, (7, 5, 4)[lod], "bark oak", 1e9, hexlin("#E0D4C8"), None, tip=True)
        if lod == 0 and i % 2 == 0:
            s = pts[3]
            d2 = rot_z(d, 0.8)
            tube(vm, [s, s + d2 * 0.4 + V((0, 0, 0.03)), s + d2 * 0.75 + V((0, 0, -0.02))], [0.045, 0.03, 0.015], 5, "bark oak", 1e9, hexlin("#E0D4C8"), None, tip=True)
    mound(vm, V((0, 0, -0.02)), 0.45, 0.14, rnd, "moss clover", (0, 0, 1, 1), hexlin("#DCE8C0"), 1, 0.1)


def render_litter(vm, lod, seed, kind):
    rnd = random.Random(seed)
    mound(vm, V((0, 0, -0.015)), 1.05, 0.03, rnd, "litter", (0, 0, 1, 1), hexlin("#F4EADC"), 1 if lod < 2 else 0, 0.05)
    if lod == 2:
        return
    n = 46 if lod == 0 else 20
    for i in range(n):
        a, r = rnd.uniform(0, 6.28), 0.95 * math.sqrt(rnd.uniform(0, 1))
        c = V((math.cos(a) * r, math.sin(a) * r, 0.012 + 0.004 * (i % 5)))
        ang = rnd.uniform(0, 6.28)
        ax = V((math.cos(ang), math.sin(ang), rnd.uniform(0.0, 0.12))).normalized()
        nrm = (UP + V((rnd.uniform(-0.2, 0.2), rnd.uniform(-0.2, 0.2), 0))).normalized()
        if kind == "oak":
            tint = jit(rnd, hexlin(("#F6E2C4", "#E8C690", "#D8A46A")[i % 3]), 0.1)
            leaf(vm, c, ax, nrm, rnd.uniform(0.18, 0.3), 0.12, "litter", tint, None, 0.0, False, curl=0.06, region=(0.1, 0.1, 0.6, 0.6), shape="diamond")
        else:
            tint = jit(rnd, hexlin(("#FFE0A8", "#FFB070", "#FF9070")[i % 3]), 0.1)
            VL.star_leaf(vm, c, ax, nrm, rnd.uniform(0.18, 0.28), "leaf maple", tint, None, 0.0, False)


# ------------------------------------------------------------------ registry
# presentation scale (stylised enlargement so small plants read at game distances; the spec records the final stud size)
SCALE = {"env-veg-daisy": 1.6, "env-veg-poppy": 1.6, "env-veg-bluebell": 1.6, "env-veg-lavender": 1.5, "env-veg-buttercup": 1.6, "env-veg-foxglove": 1.3,
         "env-veg-wildmix-a": 1.6, "env-veg-wildmix-b": 1.6, "env-veg-grass-tuft-a": 1.5, "env-veg-grass-tuft-b": 1.5, "env-veg-grass-tuft-c": 1.5,
         "env-veg-tall-grass": 1.2, "env-veg-clover-patch": 1.2, "env-veg-lily-pads": 1.3, "env-veg-mushroom-red": 1.8, "env-veg-mushroom-brown": 1.8,
         "env-veg-mushroom-cluster": 1.8, "env-veg-mushroom-glow": 1.8, "env-veg-fern-a": 1.4, "env-veg-fern-b": 1.4, "env-veg-fern-c": 1.4,
         "env-veg-moss-patch": 1.3, "env-veg-leaf-litter-a": 1.2, "env-veg-leaf-litter-b": 1.2}

def _spec(id_, name, realm, make, max_tris, seed, xy=1.2, embed=0.08):
    return dict(id=id_, name=name, realm=realm, make=make, max_tris=max_tris, collide=None, xy_tol=xy, embed=embed, seed=seed)


def registry():
    R = {}
    flowers = {"daisy": render_daisy, "poppy": render_poppy, "bluebell": render_bluebell, "lavender": render_lavender, "sunflower": render_sunflower,
               "buttercup": render_buttercup, "foxglove": render_foxglove}
    names = {"daisy": "Daisy Patch", "poppy": "Poppy Patch", "bluebell": "Bluebell Patch", "lavender": "Lavender Clump", "sunflower": "Sunflower Trio",
             "buttercup": "Buttercup Patch", "foxglove": "Foxglove Spikes"}
    for k, fn in flowers.items():
        R[f"env-veg-{k}"] = _spec(f"env-veg-{k}", names[k], "human" if k != "lavender" else "human", fn, 2600, 600, 1.2 if k != "sunflower" else 1.8, 0.1)
    R["env-veg-wildmix-a"] = _spec("env-veg-wildmix-a", "Wildflower Meadow Patch A", "human", lambda vm, lod: render_wildmix(vm, lod, 801, ["daisy", "buttercup", "bluebell", "poppy"], 16, 1.1), 3000, 801, 1.8)
    R["env-veg-wildmix-b"] = _spec("env-veg-wildmix-b", "Wildflower Meadow Patch B", "human", lambda vm, lod: render_wildmix(vm, lod, 803, ["buttercup", "daisy", "poppy"], 14, 1.0), 3000, 803, 1.8)
    for k, (n, hmin, hmax, curl, w, sh, R_) in {"a": (26, 0.3, 0.5, 0.45, 0.038, 0, 0.24), "b": (30, 0.18, 0.3, 0.3, 0.045, 4, 0.26), "c": (20, 0.42, 0.65, 0.8, 0.04, 0, 0.3)}.items():
        R[f"env-veg-grass-tuft-{k}"] = _spec(f"env-veg-grass-tuft-{k}", f"Grass Tuft {k.upper()}", "human",
                                             lambda vm, lod, k=k, n=n, hmin=hmin, hmax=hmax, curl=curl, w=w, sh=sh, R_=R_: grass_tuft(vm, lod, 810 + ord(k), n, hmin, hmax, curl, w, sh, R_),
                                             900, 810 + ord(k), 0.6, 0.05)
    R["env-veg-tall-grass"] = _spec("env-veg-tall-grass", "Tall Grass Clump", "human", lambda vm, lod: grass_tuft(vm, lod, 821, 30, 0.8, 1.25, 0.55, 0.06, 6, 0.45), 1600, 821, 1.0, 0.05)
    R["env-veg-clover-patch"] = _spec("env-veg-clover-patch", "Clover Patch", "human", render_clover, 1500, 701, 1.6, 0.05)
    R["env-veg-reeds"] = _spec("env-veg-reeds", "Reeds", "human", render_reeds, 1800, 711, 1.2, 0.05)
    R["env-veg-cattails"] = _spec("env-veg-cattails", "Cattails", "human", render_cattails, 1500, 721, 1.2, 0.05)
    R["env-veg-lily-pads"] = _spec("env-veg-lily-pads", "Lily Pads", "human", render_lilypads, 1200, 731, 2.0, 0.05)
    R["env-veg-mushroom-red"] = _spec("env-veg-mushroom-red", "Red Spotted Mushrooms", "human",
                                      lambda vm, lod: render_mushrooms(vm, lod, 901, [(0, 0, 0.2, 0.36, 0.5), (0.3, 0.12, 0.13, 0.24, 2.4), (-0.22, 0.28, 0.09, 0.17, 4.0)],
                                                                       "mushroom red", MR["red"], MR["stem"]), 1200, 901, 0.8)
    R["env-veg-mushroom-brown"] = _spec("env-veg-mushroom-brown", "Brown Mushrooms", "human",
                                        lambda vm, lod: render_mushrooms(vm, lod, 903, [(0, 0, 0.17, 0.3, 1.0), (0.25, -0.1, 0.12, 0.22, 3.5), (-0.2, 0.2, 0.1, 0.19, 5.5)],
                                                                         "mushroom red", [MR["brown"], MR["tan"], MR["brown"]], MR["stem"]), 1200, 903, 0.8)
    items = []
    rnd = random.Random(905)
    for i in range(9):
        a = rnd.uniform(0, 6.28)
        r = 0.45 * math.sqrt(rnd.uniform(0.02, 1))
        s = rnd.uniform(0.6, 1.0)
        items.append((math.cos(a) * r, math.sin(a) * r, 0.055 * s + 0.04, 0.12 * s + 0.07, rnd.uniform(0, 6.28)))
    R["env-veg-mushroom-cluster"] = _spec("env-veg-mushroom-cluster", "Mushroom Cluster", "human",
                                          lambda vm, lod: render_mushrooms(vm, lod, 905, items, "mushroom red", [MR["tan"], MR["brown"], MR["tan"]], MR["stem"]), 2200, 905, 1.0)
    gitems = [(0, 0, 0.16, 0.3, 0.5), (0.3, 0.12, 0.11, 0.21, 2.4), (-0.25, 0.22, 0.12, 0.23, 4.0), (0.1, -0.3, 0.08, 0.16, 5.0), (-0.3, -0.2, 0.07, 0.14, 1.0)]
    R["env-veg-mushroom-glow"] = _spec("env-veg-mushroom-glow", "Glowing Elven Mushrooms", "elf",
                                       lambda vm, lod: render_mushrooms(vm, lod, 907, gitems, "mushrooms", [MG["glow"]], MG["stem"]), 1600, 907, 0.9)
    for k, (seed, nf, flen, wk, lift, lflets, lk) in {"a": (1001, 9, 0.9, 0.55, 0.55, 12, 1.0), "b": (1003, 12, 1.1, 0.4, 0.95, 14, 0.85), "c": (1005, 7, 0.7, 0.8, 0.3, 9, 1.3)}.items():
        R[f"env-veg-fern-{k}"] = _spec(f"env-veg-fern-{k}", f"Fern {k.upper()}", "human",
                                       lambda vm, lod, seed=seed, nf=nf, flen=flen, wk=wk, lift=lift, lflets=lflets, lk=lk: fern(vm, lod, seed, nf, flen, wk, lift, lflets, lk),
                                       2200, seed, 1.0, 0.06)
    R["env-veg-ivy-a"] = _spec("env-veg-ivy-a", "Ivy Wall Panel", "human", lambda vm, lod: render_ivy(vm, lod, 1101, "wall"), 1600, 1101, 2.0, 0.15)
    R["env-veg-ivy-b"] = _spec("env-veg-ivy-b", "Ivy Hanging Vines", "human", lambda vm, lod: render_ivy(vm, lod, 1103, "hang"), 1600, 1103, 2.0, 0.15)
    R["env-veg-moss-patch"] = _spec("env-veg-moss-patch", "Moss Patch", "human", render_moss, 1000, 741, 1.4, 0.05)
    R["env-veg-root-patch"] = _spec("env-veg-root-patch", "Root Patch", "human", render_roots, 1500, 751, 1.6, 0.25)
    R["env-veg-leaf-litter-a"] = _spec("env-veg-leaf-litter-a", "Leaf Litter (oak)", "human", lambda vm, lod: render_litter(vm, lod, 1201, "oak"), 1200, 1201, 1.4, 0.05)
    R["env-veg-leaf-litter-b"] = _spec("env-veg-leaf-litter-b", "Leaf Litter (maple)", "human", lambda vm, lod: render_litter(vm, lod, 1203, "maple"), 1600, 1203, 1.4, 0.05)
    for id_, k in SCALE.items():
        R[id_]["scale"] = k
        R[id_]["xy_tol"] *= k
        R[id_]["embed"] *= k
    return R
