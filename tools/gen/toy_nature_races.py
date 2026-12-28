"""Toy nature kit, race pieces (env-toy-elf-*, env-toy-dwarf-*, env-toy-orc-*): the "Natur" rows of the private race kit sheets.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_nature_races.py -- [--only id,id] [--list] [--sidecars-only]
  node tools/assets.mjs prepare <id>

Same technique as toy_nature.py (flat vertex colours, studs, ground pivot, front -Y). Every asset carries its own realm
(cfg["realms"]); the batch 1 assets keep their empty realms. Elf: cherry-like blossom tree, pale flower, tall bush.
Dwarf: snow-covered spruce, purple heather, berry bush. Orc: crooked living tree, bare thorn bush, rough grass tuft, robust flower.
Look target only (nothing traced or copied): the sheets' Natur rows were looked at.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403
from toy_nature import broadleaf, trunk_note  # noqa: E402

GENERATOR = "tools/gen/toy_nature_races.py"
REALMS = []

BLOSSOM = ("#D98ED3", "#F0B4EC", "#B06BAA")
BLOSSOM_DARK = ("#C77DC6", "#E3A0E0", "#9A5A98")
BLOSSOM_LIGHT = ("#E8A6E2", "#F8CCF3", "#BE82B8")
BRIGHT = ("#58B83C", "#74D04A", "#3F9030")
BRIGHT_DARK = ("#46A032", "#62BC40", "#348028")
BRIGHT_LIGHT = ("#6CC845", "#8CE05A", "#4C9C34")
OLIVE = [("#6F9B2F", "#8BBB3B", "#567A26"), ("#5E8A2A", "#7AA835", "#496E20"), ("#80A838", "#9CC845", "#62822C")]
BERRY = [("#E8651A", "#F58A32", "#B84A14"), ("#CC2F28", "#E84A3A", "#9A2020")]
HEATHER = [("#8E5BC4", "#B07FE2", "#6B4296"), ("#A06FD0", "#C497EE", "#7A50A8")]
HEATH_LEAF = ("#3F7A2A", "#58A035", "#2F6122")
SNOW = ("#E3ECF5", "#FFFFFF", "#B8C6D6")
SPRUCE_SNOW = [("#2E7A3A", "#4A9A45", "#276A32"), ("#27683A", "#3C8238", "#205A2C")]
PETAL_LILAC = ("#EBC4F0", "#FAE4FC", "#C196CC")
STEM = ("#3E7F23", "#5BA032", "#2C5F22")
LEAF_BROAD = ("#2F7228", "#459030", "#235A1E")
BRANCH = ("#8A5A3A", "#A87A52", "#5E3E28")
TWIG = ("#A8703F", "#C48E5A", "#704824")


def dirv(az, el):
    """Unit vector at azimuth az and angle el from vertical (radians)."""
    return Vector((math.sin(el) * math.cos(az), math.sin(el) * math.sin(az), math.cos(el)))


def tri_ring(c, d, r, ph=0.0, n=3):
    d = Vector(d).normalized()
    a = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
    u = d.cross(a).normalized()
    v = d.cross(u).normalized()
    return [Vector(c) + (u * math.cos(ph + 2 * math.pi * i / n) + v * math.sin(ph + 2 * math.pi * i / n)) * r for i in range(n)]


# ------------------------------------------------------------------ elf
def build_blossom_tree(rng):
    """Cherry-like tree: the broadleaf trunk of the kit under a round crown of pink-lilac blocks."""
    return broadleaf(rng, 9.5, 1.7, 1.6, (1.0, 0.7, 0.4), [
        (7.4, 3.6, 8.0, 4.6, 7, 5.4, 10, (BLOSSOM_DARK, BLOSSOM, BLOSSOM_LIGHT), 0, 0),
        (10.2, 3.2, 6.6, 3.0, 5, 4.6, 30, (BLOSSOM, BLOSSOM_LIGHT, BLOSSOM_DARK), 0, 0),
        (12.6, 2.4, 4.2, 1.4, 3, 3.0, 60, (BLOSSOM_LIGHT, BLOSSOM, BLOSSOM_LIGHT), 0, 0)],
        stubs=[(1.9, 0.2, 5.6, 0.5, 1.4, 50)])


def bloom(p, rng, cx, cy, h, n, petal, centre, stem_r, r1, wscale=0.75, lean=(0.0, 0.0)):
    """Open stem (3 sides), n flat wedge petals (3-sided prisms) and a centre block; nothing overlaps, no closed bottoms."""
    top_c = Vector((cx + lean[0], cy + lean[1], h))
    d = (top_c - Vector((cx, cy, 0))).normalized()
    p.solid(tri_ring((cx, cy, 0), d, stem_r, 0.3), tri_ring(top_c, d, stem_r * 0.9, 0.3), STEM, caps=False)
    half = math.pi / n
    r0 = 0.12                                   # petal tips start inside the centre block: no gap
    w = r1 * math.tan(half) * wscale
    for i in range(n):
        a = 2 * math.pi * i / n + math.radians(10)
        ca, sa = math.cos(a), math.sin(a)

        def pt(u, v, z):
            return Vector((top_c.x + ca * u - sa * v, top_c.y + sa * u + ca * v, z))
        z0 = h - 0.07
        z1 = h + 0.09 + (0.04 if i % 2 else 0.0)
        bot = [pt(r0, 0, z0), pt(r1, -w, z0), pt(r1, w, z0)]
        top = [pt(r0 + 0.03, 0, z1), pt(r1 - 0.05, -w * 0.82, z1 - 0.03), pt(r1 - 0.05, w * 0.82, z1 - 0.03)]
        cen = (sum(bot, Vector()) + sum(top, Vector())) / 6
        p.solid(bot, top, petal, hint=cen, caps=False, tint=rng.uniform(0.96, 1.04))
        p.poly(top, petal[1], cen)
    cw = 0.3
    bot = rect(top_c.x, top_c.y, h - 0.04, cw / 2, cw / 2, math.radians(20))
    top = rect(top_c.x, top_c.y, h + 0.2, cw / 2 * 0.8, cw / 2 * 0.8, math.radians(20))
    p.solid(bot, top, centre, caps=False)
    p.poly(top, centre[1], Vector((top_c.x, top_c.y, h + 0.08)))


def leaf_block(p, centre, half, rot_y_deg, cols, rng, tint=1.0):
    obox(p, centre, half, Matrix.Rotation(math.radians(rot_y_deg), 3, "Y"), cols, tint=tint, taper=0.55)


def leaf_on(p, stem_xy, tilt_deg, half, cols, rng, dy=0.0):
    """Leaf block standing on the ground at a stem: its lower end sits on the stem axis, its lowest corner at z = 0."""
    th = math.radians(tilt_deg)
    zc = half[2] * math.cos(th) + half[0] * abs(math.sin(th))
    leaf_block(p, (stem_xy[0] + math.sin(th) * half[2], stem_xy[1] + dy, zc), half, tilt_deg, cols, rng)


def build_elf_flower(rng):
    p = Part()
    bloom(p, rng, -0.35, 0.1, 1.35, 5, PETAL_LILAC, CENTRE_YELLOW, 0.07, 0.62, lean=(-0.08, 0.0))
    bloom(p, rng, 0.4, -0.15, 1.0, 5, PETAL_LILAC, CENTRE_YELLOW, 0.07, 0.58, lean=(0.06, 0.0))
    leaf_on(p, (-0.35, 0.1), -58, (0.07, 0.17, 0.3), STEM, rng)
    leaf_on(p, (0.4, -0.15), 62, (0.07, 0.15, 0.26), STEM, rng)
    return p


def build_tall_bush(rng):
    """Tall egg-shaped bush of bright green blocks: widest in the middle, about 7.5 studs high."""
    p = Part()
    ao = ao_ground(0.2, 1.6)
    cols = (BRIGHT, BRIGHT_DARK, BRIGHT_LIGHT)
    k = 0

    def put(x, y, z, w, h):
        nonlocal k
        block(p, x, y, z, w, w * rng.uniform(0.9, 1.1), h, cols[k % 3], rng, taper=0.92, yaw_deg=9, jit=0.05, ao=ao, tint=rng.uniform(0.9, 1.08))
        k += 1
    for z0, h, rr, n, w, ph in ((0.0, 2.4, 1.3, 7, 1.7, 5), (1.8, 2.4, 1.55, 6, 1.7, 20), (3.7, 2.2, 1.3, 5, 1.6, 40), (5.3, 1.8, 0.8, 4, 1.4, 15)):
        put(0, 0, z0, 1.9, h)
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-6, 6))
            put(math.cos(a) * rr, math.sin(a) * rr, z0 + rng.uniform(0.0, 0.2), w, h * rng.uniform(0.85, 1.0))
    put(0, 0, 6.3, 1.5, 1.3)
    return p


# ------------------------------------------------------------------ dwarf
def lerp_r(r, f):
    return r * (1.0 - 0.5 * f)


def build_snow_spruce(rng):
    """Conifer of five stacked octagonal tiers; the upper 60 percent of every tier is snow, with a small lip."""
    p = Part()
    ao = ao_ground(0.25, 2.0)
    facet_trunk(p, 0.0, 4.0, 1.3, 1.1, 0, 0, 0.0, BARK, rng, ao, 0.0)
    tiers = [(2.4, 6.0, 5.4), (5.4, 5.0, 4.8), (8.4, 4.0, 4.4), (11.2, 3.1, 3.8), (13.6, 2.2, 3.8)]
    n = 8
    f = 0.4
    for i, (z0, r, h) in enumerate(tiers):
        yaw = math.radians(22.5 * (i % 2))
        cols = SPRUCE_SNOW[i % 2]
        bot = ring(0, 0, z0, r, r, n, yaw, start=math.radians(22.5))
        mid = ring(0, 0, z0 + h * f, lerp_r(r, f), lerp_r(r, f), n, yaw, start=math.radians(22.5))
        hint = Vector((0, 0, z0 + h * 0.3))
        p.solid(bot, mid, cols, hint=hint, caps=False, tint=1.0)
        p.poly(bot, cols[2], hint)
        lip = ring(0, 0, z0 + h * f, lerp_r(r, f) * 1.05, lerp_r(r, f) * 1.05, n, yaw, start=math.radians(22.5))
        if i < len(tiers) - 1:
            top = ring(0, 0, z0 + h, r * 0.5, r * 0.5, n, yaw, start=math.radians(22.5))
            p.solid(lip, top, SNOW, hint=Vector((0, 0, z0 + h * 0.7)), caps=False, tint=1.0)
            p.poly(top, SNOW[1], Vector((0, 0, z0 + h * 0.7)))
            p.poly(lip, SNOW[2], Vector((0, 0, z0 + h * 0.7)))
        else:
            p.solid(lip, Vector((0.0, 0.0, 17.6)), SNOW, apex=True, caps=False, hint=Vector((0, 0, z0 + h * 0.7)), tint=1.02)
            p.poly(lip, SNOW[2], Vector((0, 0, z0 + h * 0.7)))
    return p


def build_heather(rng):
    """Low leafy base and fifteen thin purple-tipped sprigs fanned outwards."""
    p = Part()
    ao = ao_ground(0.2, 1.0)
    for x, y, w, h in ((0.0, 0.0, 1.5, 0.5), (0.6, -0.4, 1.0, 0.45), (-0.6, 0.4, 1.0, 0.4)):
        block(p, x, y, 0, w, w, h, HEATH_LEAF, rng, taper=0.85, yaw_deg=15, jit=0.03, ao=ao)
    N = 15
    for i in range(N):
        az = math.radians(137.5 * i)
        r = 0.7 * math.sqrt((i + 0.5) / N)
        b = Vector((math.cos(az) * r * 0.6, math.sin(az) * r * 0.6, 0.3))
        el = math.radians(10 + 28 * r / 0.7 + rng.uniform(-4, 4))
        L = rng.uniform(1.2, 1.7)
        d = dirv(az, el)
        stem = tri_ring(b, d, 0.06, 0.4)
        p.solid(stem, b + d * L * 0.5, HEATH_LEAF, apex=True, caps=False)
        sb = b + d * L * 0.42
        p.solid(tri_ring(sb, d, 0.2, 0.2), b + d * L, HEATHER[i % 2], apex=True, caps=True, tint=rng.uniform(0.95, 1.06))
    return p


def build_berry_bush(rng):
    """Round olive-green bush of 18 blocks with 14 orange and red berry blocks sitting on the crown and the flanks."""
    p = Part()
    ao = ao_ground(0.2, 1.4)
    tops = []
    k = 0

    def put(x, y, z, w, h):
        nonlocal k
        block(p, x, y, z, w, w * rng.uniform(0.9, 1.1), h, OLIVE[k % 3], rng, taper=0.92, yaw_deg=9, jit=0.05, ao=ao, tint=rng.uniform(0.9, 1.08))
        tops.append((x, y, z + h * 0.92))
        k += 1
    for i in range(9):
        a = math.radians(40 * i + rng.uniform(-6, 6))
        put(math.cos(a) * 2.1, math.sin(a) * 2.1, 0.0, 1.6, rng.uniform(1.2, 1.6))
    for i in range(6):
        a = math.radians(60 * i + 25 + rng.uniform(-6, 6))
        put(math.cos(a) * 1.1, math.sin(a) * 1.1, 0.9, 1.7, rng.uniform(1.3, 1.6))
    for i in range(3):
        a = math.radians(120 * i + 10)
        put(math.cos(a) * 0.5, math.sin(a) * 0.5, 2.0, 1.5, 1.5)
    for i in range(14):
        if i < 8:
            x, y, z = tops[9 + i]
            x += rng.uniform(-0.3, 0.3)
            y += rng.uniform(-0.3, 0.3)
            z -= 0.1
        else:
            a = math.radians(360 / 6 * (i - 8) + rng.uniform(15, 40))
            x, y, z = math.cos(a) * 2.95, math.sin(a) * 2.95, rng.uniform(0.45, 1.1)
        block(p, x, y, z, 0.46, 0.46, 0.4, BERRY[i % 2], rng, taper=0.85, yaw_deg=25, jit=0.0, tint=1.0)
    return p


# ------------------------------------------------------------------ orc
TRUNK_PATH = [(0.0, 0.0, 0.0), (0.7, -0.3, 2.6), (2.0, -0.2, 5.0), (2.7, 0.6, 7.4), (2.3, 1.5, 9.6), (1.3, 1.8, 11.6)]
TRUNK_W = [3.4, 3.0, 2.7, 2.4, 2.1, 1.8]


def build_crooked_tree(rng):
    """Living crooked tree: a twisting, leaning trunk of five sheared segments, two branches and three irregular leaf lobes."""
    p = Part()
    ao = ao_ground(0.10, 2.0)
    cols = [BARK_DARK, BARK, BARK_DARK, BARK, BARK_DARK]
    for i in range(5):
        a, b = TRUNK_PATH[i], TRUNK_PATH[i + 1]
        bot = rect(a[0], a[1], a[2], TRUNK_W[i] / 2, TRUNK_W[i] / 2 * 0.92, math.radians(9 * i))
        top = rect(b[0], b[1], b[2], TRUNK_W[i + 1] / 2, TRUNK_W[i + 1] / 2 * 0.92, math.radians(9 * (i + 1)))
        hint = (Vector(a) + Vector(b)) / 2
        p.solid(bot, top, cols[i], hint=hint, caps=False, ao=ao, tint=1.0 if i % 2 else 0.96)
        if i == 0:
            p.poly(bot, cols[i][2], hint, ao)
        if i == 4:
            p.poly(top, cols[i][1], hint, ao)
    for k, ang in enumerate((20, 110, 200, 290)):                      # low ground roots (below z 1)
        a = math.radians(ang + rng.uniform(-8, 8))
        obox(p, (math.cos(a) * 2.1, math.sin(a) * 2.1, 0.45), (1.5, 0.9, 0.5), Matrix.Rotation(a, 3, "Z"), BARK if k % 2 else BARK_DARK, tint=rng.uniform(0.95, 1.05), ao=ao)
    obox(p, (4.1, 1.6, 11.0), (0.7, 0.7, 2.4), Matrix.Rotation(math.radians(55), 3, "Y"), BARK, tint=1.03, taper=0.8)
    obox(p, (0.6, 1.5, 11.0), (0.6, 0.6, 2.2), Matrix.Rotation(math.radians(-50), 3, "Y"), BARK_DARK, tint=1.0, taper=0.8)

    def lobe(cx, cy, z0, centre, ring_r, n, w, h, cs, ph=10):
        block(p, cx, cy, z0, centre, centre, h, cs[0], rng, taper=0.97, yaw_deg=3, jit=0.08, tint=rng.uniform(0.94, 1.02))
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-6, 6))
            rr = ring_r * rng.uniform(0.95, 1.05)
            ww = w * rng.uniform(0.9, 1.1)
            block(p, cx + math.cos(a) * rr, cy + math.sin(a) * rr, z0 + rng.uniform(-0.3, 0.4), ww, ww * rng.uniform(0.92, 1.05), h * rng.uniform(0.9, 1.1),
                  cs[(i + 1) % 3], rng, taper=0.97, yaw_deg=4, jit=0.08, tint=rng.uniform(0.9, 1.08))
    lobe(5.8, 1.6, 11.2, 4.2, 2.4, 5, 3.4, 2.8, (LEAF_DARK, LEAF, LEAF_LIGHT))
    lobe(5.8, 1.6, 13.6, 2.6, 0, 0, 0, 1.8, (LEAF_LIGHT, LEAF, LEAF_LIGHT))
    lobe(-1.2, 1.6, 11.4, 4.0, 2.2, 5, 3.2, 2.6, (LEAF, LEAF_LIGHT, LEAF_DARK), 40)
    lobe(-1.2, 1.6, 13.6, 2.6, 0, 0, 0, 1.8, (LEAF_LIGHT, LEAF, LEAF_LIGHT))
    lobe(1.4, 1.8, 12.6, 4.6, 2.6, 5, 3.6, 2.8, (LEAF_DARK, LEAF_LIGHT, LEAF), 25)
    lobe(1.4, 1.8, 14.8, 3.2, 1.2, 3, 2.2, 2.0, (LEAF, LEAF_LIGHT, LEAF_DARK), 60)
    lobe(1.4, 1.8, 16.4, 2.0, 0, 0, 0, 1.2, (LEAF_LIGHT, LEAF, LEAF_LIGHT))
    return p


def build_thorn_bush(rng):
    """Bare thorn bush: nine bent three-sided stems radiating from the ground, each with three pointed twigs; no leaves."""
    p = Part()
    N = 9
    for i in range(N):
        az = math.radians(360 / N * i + rng.uniform(-12, 12))
        base = Vector((math.cos(az) * 0.3, math.sin(az) * 0.3, 0.0))
        e1 = math.radians(rng.uniform(22, 40))
        d1 = dirv(az, e1)
        L1 = rng.uniform(1.7, 2.1)
        j1 = base + d1 * L1
        az2 = az + math.radians(rng.choice((-1, 1)) * rng.uniform(15, 30))
        d2 = dirv(az2, e1 + math.radians(rng.uniform(12, 24)))
        L2 = rng.uniform(1.5, 1.8)
        j2 = j1 + d2 * L2
        ra = tri_ring(base, d1, 0.2, 0.1)
        rj = tri_ring(j1, (d1 + d2).normalized(), 0.15, 0.1)
        p.solid(ra, rj, BRANCH, caps=False)
        rj2 = tri_ring(j2, d2, 0.1, 0.1)
        p.solid(rj, rj2, BRANCH, caps=False)
        d3 = dirv(az2 + math.radians(rng.uniform(-20, 20)), math.radians(rng.uniform(55, 75)))
        p.solid(rj2, j2 + d3 * rng.uniform(0.9, 1.3), TWIG, apex=True, caps=False)
        for s, t in enumerate((0.35, 0.75)):
            c = j1 + (j2 - j1) * t if s else base + (j1 - base) * 0.7
            sd = dirv(az + math.radians((1 if (i + s) % 2 else -1) * rng.uniform(55, 95)), math.radians(rng.uniform(40, 70)))
            p.solid(tri_ring(c, sd, 0.1, 0.1), c + sd * rng.uniform(0.9, 1.3), TWIG, apex=True, caps=False)
    return p


def blade_tuft(rng, blades, base_hex, tip_hex, zmax, w0, w1, tk):
    """Blades (lean deg, height, azimuth deg): base rectangle, mid rectangle, bent tip point, colour gradient by height."""
    p = Part()
    base, tip_c = hx(base_hex), hx(tip_hex)
    cf = lambda z: tuple(a + (b - a) * min(1.0, max(0.0, z / zmax)) for a, b in zip(base, tip_c))
    for th, h, phi in blades:
        t, f = math.radians(th), math.radians(phi)
        d0 = dirv(f, t)
        side = Vector((-math.sin(f), math.cos(f), 0))
        thick = d0.cross(side).normalized()
        b = Vector((math.cos(f) * 0.15, math.sin(f) * 0.15, 0.0))
        mid = b + d0 * h * 0.52
        tip = b + dirv(f, t * 1.5) * h
        r0 = [b + side * sx * w0 + thick * sy * tk for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        r1 = [mid + side * sx * w1 + thick * sy * tk for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        hint_q = (sum(r0, Vector()) + sum(r1, Vector())) / 8
        hint_t = (sum(r1, Vector()) + tip) / 5
        for i in range(4):
            j = (i + 1) % 4
            grad_poly(p, [r0[i], r0[j], r1[j], r1[i]], hint_q, cf)
            grad_poly(p, [r1[i], r1[j], tip], hint_t, cf)
    return p


def build_rough_tuft(rng):
    """Eleven thick ragged blades fanned in all directions, dark olive at the root to dry yellow-green at the tips."""
    blades = []
    for i in range(11):
        phi = 360 / 11 * i + rng.uniform(-14, 14)
        blades.append((rng.uniform(14, 46), rng.uniform(1.3, 2.5), phi))
    return blade_tuft(rng, blades, "#4C7A27", "#B5C654", 2.4, 0.26, 0.22, 0.08)


def build_robust_flower(rng):
    p = Part()
    leaf_on(p, (-0.1, 0.0), -45, (0.2, 0.1, 0.4), LEAF_BROAD, rng)
    leaf_on(p, (0.35, 0.1), 50, (0.2, 0.1, 0.36), LEAF_BROAD, rng)
    leaf_on(p, (0.35, 0.1), -35, (0.2, 0.1, 0.34), LEAF_BROAD, rng, dy=0.12)
    bloom(p, rng, -0.1, 0.0, 1.0, 5, PETAL_WHITE, CENTRE_YELLOW, 0.13, 0.6, wscale=0.9, lean=(-0.1, 0.0))
    bloom(p, rng, 0.35, 0.1, 0.75, 5, PETAL_WHITE, CENTRE_YELLOW, 0.13, 0.55, wscale=0.9, lean=(0.08, 0.0))
    return p


# ------------------------------------------------------------------ table
def veg(**k):
    return dict(cat="vegetation", **k)


ASSETS = {
    "env-toy-elf-blossom-tree-a": veg(fn=build_blossom_tree, reviewed="2026-12-28", seed=131, realms=["elf"], tris=1000, collision=("Hull", "trunk", [3.4, 3.4, 8.0], [0, 0, 4.0]),
        collision_note=trunk_note([3.4, 3.4, 8.0], "the root flare, branch stub and blossom crown"),
        summary="Toy elf blossom tree A: cherry-like tree with a round crown of pink-lilac blocks on a slim brown trunk, about 15 studs tall (Natur row of the elf kit sheet).",
        tags=["toy", "tree", "blossom", "cherry", "pink", "elf", "blocky", "forest"], ground="grass, forest floor, elf settlements", slope=25, spacing=10, with_=["env-toy-elf-flower-a", "env-toy-elf-bush-a", "env-toy-grass-tuft-a"], density=[0, 2]),
    "env-toy-elf-flower-a": veg(fn=build_elf_flower, reviewed="2026-12-28", seed=132, realms=["elf"], tris=150, collision=None,
        summary="Toy elf flower A: two slim pale lilac flowers with yellow centres and two leaves on a thin stem pair, about 1.5 studs tall.",
        tags=["toy", "flower", "lilac", "pink", "elf", "scatter"], ground="grass, meadow, elf settlements", slope=25, spacing=1, with_=["env-toy-elf-bush-a", "env-toy-grass-tuft-a"], density=[4, 14]),
    "env-toy-elf-bush-a": veg(fn=build_tall_bush, reviewed="2026-12-28", seed=133, realms=["elf"], tris=500, collision=None,
        summary="Toy elf tall bush A: tall egg-shaped bush of about 30 bright green blocks, roughly 5 studs wide and 7.5 tall (clearly taller than the low bush A).",
        tags=["toy", "bush", "shrub", "tall", "elf", "blocky"], ground="grass, forest edge, elf settlements", slope=30, spacing=3, with_=["env-toy-elf-blossom-tree-a", "env-toy-elf-flower-a"], density=[1, 4]),
    "env-toy-dwarf-snow-spruce-a": veg(fn=build_snow_spruce, reviewed="2026-12-28", seed=134, realms=["dwarf"], tris=600, collision=("Hull", "trunk", [2.6, 2.6, 4.0], [0, 0, 2.0]),
        collision_note=trunk_note([2.6, 2.6, 4.0], "the snow-covered pyramid tiers"),
        summary="Toy dwarf snow spruce A: conifer of five stacked octagonal tiers, the upper 60 percent of each tier snow white, about 17.6 studs tall.",
        tags=["toy", "tree", "spruce", "conifer", "snow", "winter", "dwarf", "faceted", "mountain"], ground="snow, mountain slope, dwarf settlements", slope=35, spacing=8, with_=["env-toy-dwarf-heather-a", "env-toy-rock-chunk-a"], density=[1, 5]),
    "env-toy-dwarf-heather-a": veg(fn=build_heather, reviewed="2026-12-28", seed=135, realms=["dwarf"], tris=150, collision=None,
        summary="Toy dwarf heather A: low leafy base with fifteen thin purple-tipped sprigs fanned outwards, about 2.4 x 2.1 x 1.9 studs.",
        tags=["toy", "heather", "purple", "plant", "dwarf", "scatter"], ground="mountain meadow, rocky slope, dwarf settlements", slope=35, spacing=1.5, with_=["env-toy-dwarf-berry-bush-a", "env-toy-rock-group-a"], density=[3, 10]),
    "env-toy-dwarf-berry-bush-a": veg(fn=build_berry_bush, reviewed="2026-12-28", seed=136, realms=["dwarf"], tris=500, collision=None,
        summary="Toy dwarf berry bush A: round olive-green stepped bush of 18 blocks with 14 orange and red berry blocks, about 6 x 6 x 3.5 studs.",
        tags=["toy", "bush", "shrub", "berries", "orange", "red", "dwarf", "blocky"], ground="mountain meadow, forest edge, dwarf settlements", slope=30, spacing=3, with_=["env-toy-dwarf-heather-a", "env-toy-dwarf-snow-spruce-a"], density=[1, 3]),
    "env-toy-orc-crooked-tree-a": veg(fn=build_crooked_tree, reviewed="2026-12-28", seed=137, realms=["orc"], tris=1000,
        collision=[("Box", "trunk 1", [3.6, 3.23, 0.76], [0.1, -0.05, 0.38]), ("Box", "trunk 2", [3.6, 3.25, 0.76], [0.31, -0.14, 1.14]), ("Box", "trunk 3", [3.6, 3.26, 0.76], [0.51, -0.22, 1.9]), ("Box", "trunk 4", [3.71, 3.23, 0.76], [0.77, -0.28, 2.66]), ("Box", "trunk 5", [3.79, 3.23, 0.76], [1.14, -0.27, 3.42]), ("Box", "trunk 6", [3.77, 3.23, 0.76], [1.55, -0.23, 4.18]), ("Box", "trunk 7", [3.66, 3.31, 0.76], [1.92, -0.16, 4.94]), ("Box", "trunk 8", [3.5, 3.41, 0.76], [2.19, 0.02, 5.7]), ("Box", "trunk 9", [3.44, 3.37, 0.76], [2.41, 0.28, 6.46]), ("Box", "trunk 10", [3.32, 3.33, 0.76], [2.61, 0.53, 7.22])],
        collision_note="ten stacked trunk-only Box proxies (0.76 studs high each, 3.4 to 3.9 studs wide) follow the leaning trunk up to 7.6 studs and overhang the visible trunk by at most 0.5 studs; the upper trunk, roots, branches and leaf lobes are visible but NOT collidable (CanCollide false)",
        summary="Toy orc crooked tree A: living tree with a twisting, leaning trunk, two bent branches and three irregular lobes of green leaf blocks, about 14.8 studs wide, 9.8 deep and 17.7 tall.",
        tags=["toy", "tree", "crooked", "twisted", "leaves", "orc", "blocky"], ground="grass, ashlands edge, orc settlements", slope=25, spacing=10, with_=["env-toy-orc-thorn-bush-a", "env-toy-orc-rough-tuft-a"], density=[1, 3]),
    "env-toy-orc-thorn-bush-a": veg(fn=build_thorn_bush, reviewed="2026-12-28", seed=138, realms=["orc"], tris=500, collision=None,
        summary="Toy orc thorn bush A: bare tangle of nine bent three-sided brown stems with pointed twigs, no leaves, about 6.5 x 6.9 x 3.7 studs.",
        tags=["toy", "bush", "thorn", "bare", "dead", "orc", "scatter"], ground="dirt, ashlands, orc settlements", slope=30, spacing=3, with_=["env-toy-orc-crooked-tree-a", "env-toy-orc-rough-tuft-a"], density=[1, 4]),
    "env-toy-orc-rough-tuft-a": veg(fn=build_rough_tuft, reviewed="2026-12-28", seed=139, realms=["orc"], tris=150, collision=None,
        summary="Toy orc rough tuft A: eleven thick ragged grass blades fanned in all directions, dark olive to dry yellow-green, about 3 x 3.8 studs and 2.1 tall.",
        tags=["toy", "grass", "tuft", "rough", "orc", "scatter"], ground="dirt, ashlands, grass edges, orc settlements", slope=35, spacing=1.5, with_=["env-toy-orc-flower-robust-a", "env-toy-orc-thorn-bush-a"], density=[10, 30]),
    "env-toy-orc-flower-robust-a": veg(fn=build_robust_flower, reviewed="2026-12-28", seed=140, realms=["orc"], tris=150, collision=None,
        summary="Toy orc robust flower A: two sturdy white flowers with yellow centres on thick stems between three broad dark-green leaves, about 2 x 1.4 x 1.2 studs.",
        tags=["toy", "flower", "white", "robust", "orc", "scatter"], ground="dirt, ashlands, grass edges, orc settlements", slope=25, spacing=1, with_=["env-toy-orc-rough-tuft-a", "env-toy-orc-crooked-tree-a"], density=[3, 10]),
}

for _cfg in ASSETS.values():
    _cfg.setdefault("collision_note", None)


apply_records(ASSETS)


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
