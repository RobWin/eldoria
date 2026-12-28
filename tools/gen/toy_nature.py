"""Toy nature kit (env-toy-*): trees, bushes, plants and small rocks (ground tiles live in toy_nature_ground.py).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_nature.py -- [--only id,id] [--list] [--sidecars-only]
  node tools/assets.mjs prepare <id>      (export GLB with COLOR_0, validate, four plain renders)
  mise exec -- blender --background --factory-startup --python tools/gen/toy_nature_render.py     (coloured preview renders)

Look target (private design pictures, nothing traced or copied): blocky crowns as clusters of cuboid blocks on thick
square-ish brown trunks, conifers as stacked faceted pyramids, faceted blue-grey rocks, grass blade tufts, flowers.
Helpers, palette and output live in toy_common.py (importing never builds anything).
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403
from toy_common import _n  # noqa: E402,F401

GENERATOR = "tools/gen/toy_nature.py"
REALMS = []



def build_oak(rng):
    p = Part()
    ao = ao_ground(0.10, 2.5)
    yaw = math.radians(6)
    # root flare: wide base, four ground roots
    facet_trunk(p, 0.0, 3.2, 5.6, 4.0, 0, 0, yaw, BARK_DARK, rng, ao, 0.2)
    for k, ang in enumerate((15, 105, 195, 285)):
        a = math.radians(ang + rng.uniform(-6, 6))
        cx, cy = math.cos(a) * 5.6, math.sin(a) * 5.6
        obox(p, (cx, cy, 0.9), (2.3, 1.5, 1.1), Matrix.Rotation(a, 3, "Z"), BARK if k % 2 else BARK_DARK, tint=rng.uniform(0.95, 1.05), ao=ao)
    # massive trunk, three segments with small offsets
    facet_trunk(p, 3.0, 9.0, 4.0, 3.7, 0.0, 0.0, yaw, BARK, rng, ao)
    facet_trunk(p, 8.8, 14.6, 3.7, 3.5, 0.2, -0.1, yaw + 0.05, BARK_DARK, rng, ao)
    facet_trunk(p, 14.4, 19.0, 3.5, 3.4, -0.1, 0.15, yaw + 0.1, BARK, rng, ao)
    # branch stubs
    obox(p, (5.4, 0.3, 11.0), (1.5, 1.5, 3.4), Matrix.Rotation(math.radians(8), 3, "Z") @ Matrix.Rotation(math.radians(55), 3, "Y"), BARK, tint=1.04, taper=0.8)
    obox(p, (-5.0, -0.8, 12.0), (1.2, 1.2, 2.4), Matrix.Rotation(math.radians(-50), 3, "Y"), BARK_DARK, taper=0.8)
    # crown: three flat-topped stepped layers of big cuboids, wider than the trunk by far
    def lay(z0, h, centre, ring_r, n, w, ph, cols):
        block(p, 0, 0, z0, centre, centre, h, cols[0], rng, taper=0.97, yaw_deg=3, jit=0.08, tint=rng.uniform(0.94, 1.02))
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-6, 6))
            rr = ring_r * rng.uniform(0.95, 1.05)
            ww = w * rng.uniform(0.9, 1.1)
            block(p, math.cos(a) * rr, math.sin(a) * rr, z0 + rng.uniform(-0.4, 0.5), ww, ww * rng.uniform(0.92, 1.05), h * rng.uniform(0.9, 1.1),
                  cols[(i + 1) % 3], rng, taper=0.97, yaw_deg=4, jit=0.08, tint=rng.uniform(0.9, 1.08))
    lay(14.2, 4.6, 14.0, 8.6, 7, 10.0, 10, (LEAF_DARK, LEAF, LEAF_LIGHT))
    lay(18.0, 4.2, 11.5, 5.2, 5, 8.4, 30, (LEAF, LEAF_LIGHT, LEAF_DARK))
    lay(21.4, 3.2, 8.0, 2.6, 3, 5.4, 60, (LEAF_LIGHT, LEAF, LEAF_LIGHT))
    return p


def build_spruce(rng):
    p = Part()
    ao = ao_ground(0.25, 2.0)
    facet_trunk(p, 0.0, 6.0, 1.7, 1.5, 0, 0, math.radians(0), BARK, rng, ao, 0.0)
    # stacked octagonal tiers, each starting inside the one below so the lower rim overhangs cleanly
    tiers = [(3.4, 8.2, 6.6), (7.4, 6.9, 6.0), (11.2, 5.7, 5.4), (14.8, 4.6, 5.0), (18.0, 3.5, 4.5), (21.5, 2.6, 4.5)]
    n = 8
    for i, (z0, r, h) in enumerate(tiers):
        yaw = math.radians(22.5 * (i % 2))
        cols = SPRUCE if i % 2 == 0 else SPRUCE_DARK
        bot = ring(0, 0, z0, r, r, n, yaw, start=math.radians(22.5))
        if i < len(tiers) - 1:
            top = ring(0, 0, z0 + h, r * 0.5, r * 0.5, n, yaw, start=math.radians(22.5))
            p.solid(bot, top, cols, tint=1.0)
        else:
            p.solid(bot, Vector((0.0, 0.0, 26.0)), cols, apex=True, tint=1.02)
    return p


def build_bush(rng, tops=None):
    p = Part()
    ao = ao_ground(0.2, 1.2)
    cols = (LEAF, LEAF_DARK, LEAF_LIGHT)
    k = 0

    def put(x, y, z, w, h):
        nonlocal k
        block(p, x, y, z, w, w * rng.uniform(0.9, 1.1), h, cols[k % 3], rng, taper=0.92, yaw_deg=9, jit=0.05, ao=ao, tint=rng.uniform(0.9, 1.08))
        k += 1
        if tops is not None:
            tops.append((x, y, z + h * 0.92, w))
    for i in range(8):                                    # outer foot ring
        a = math.radians(45 * i + rng.uniform(-8, 8))
        put(math.cos(a) * 1.95, math.sin(a) * 1.95, 0.0, 1.5, rng.uniform(1.1, 1.5))
    for i in range(6):                                    # second step
        a = math.radians(60 * i + 20 + rng.uniform(-8, 8))
        put(math.cos(a) * 1.1, math.sin(a) * 1.1, 0.9, 1.6, rng.uniform(1.2, 1.5))
    for i in range(3):                                    # crown step
        a = math.radians(120 * i + 10)
        put(math.cos(a) * 0.5, math.sin(a) * 0.5, 2.0, 1.4, 1.4)
    for i in range(6):                                    # low outer lumps
        a = math.radians(60 * i + 40)
        put(math.cos(a) * 2.2, math.sin(a) * 2.2, 0.0, 1.0, 0.8)
    return p


def build_tuft(rng):
    """Five broad chunky blades fanned in a V (lean angles -48..48 deg), each: base rectangle, mid rectangle, tip point."""
    p = Part()
    base, tip_c = hx("#6C9F36"), hx("#B2D856")
    cf = lambda z: tuple(a + (b - a) * min(1.0, max(0.0, z / 1.6)) for a, b in zip(base, tip_c))
    blades = [(-48, 1.05, -15, 0.0), (-24, 1.4, 12, 0.1), (0, 1.62, 0, -0.1), (24, 1.35, -14, 0.1), (48, 1.0, 16, 0.0)]
    for th, h, phi, y0 in blades:
        t, f = math.radians(th), math.radians(phi)

        def dirv(a):
            return Vector((math.sin(a) * math.cos(f), math.sin(a) * math.sin(f), math.cos(a)))
        side = Vector((-math.sin(f), math.cos(f), 0)) if False else Vector((-math.sin(f) * 1.0, math.cos(f), 0)).normalized()
        thick = dirv(t).cross(side).normalized()
        b = Vector((math.sin(t) * 0.12, y0, 0.0))
        w0, w1, tk = 0.3, 0.26, 0.07
        mid = b + dirv(t) * h * 0.52 + dirv(t * 1.8).normalized() * 0.0
        tip = b + dirv(t * 1.7) * h
        r0 = [b + side * sx * w0 + thick * sy * tk for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        r1 = [mid + side * sx * w1 + thick * sy * tk for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        hint_q = (sum(r0, Vector()) + sum(r1, Vector())) / 8          # inside the straight lower part
        hint_t = (sum(r1, Vector()) + tip) / 5                         # inside the (bent) tip pyramid
        for i in range(4):
            j = (i + 1) % 4
            grad_poly(p, [r0[i], r0[j], r1[j], r1[i]], hint_q, cf)
            grad_poly(p, [r1[i], r1[j], tip], hint_t, cf)
    return p



def build_flower(rng, n=6, petal=PETAL_WHITE, centre=CENTRE_YELLOW, hz=1.08):
    """Stem, two leaves, n wedge petals (no two petals overlap, so no coplanar faces) and a yellow centre block."""
    p = Part()
    stem = ("#3E7F23", "#5BA032", "#2C5F22")
    p.solid(ring(0, 0, 0, 0.09, 0.09, 3, 0.2), ring(0, 0.0, 1.05, 0.08, 0.08, 3, 0.2), stem, tint=1.0)
    for sgn, z in ((1, 0.28), (-1, 0.5)):
        obox(p, (0.28 * sgn, 0.0, z + 0.15), (0.06, 0.16, 0.26), Matrix.Rotation(math.radians(55 * sgn), 3, "Y"), stem, taper=0.5)
    half = math.pi / n
    r0, r1 = 0.17, 0.72
    w0, w1 = r0 * math.tan(half) * 0.9, r1 * math.tan(half) * 0.68
    for i in range(n):
        a = 2 * math.pi * i / n + math.radians(8)
        ca, sa = math.cos(a), math.sin(a)

        def pt(u, v, z):
            return Vector((ca * u - sa * v, sa * u + ca * v, z))
        z0 = hz - 0.06
        z1 = hz + 0.09 + (0.04 if i % 2 else 0.0)
        bot = [pt(r0, -w0, z0), pt(r1, -w1, z0), pt(r1, w1, z0), pt(r0, w0, z0)]
        top = [pt(r0 + 0.03, -w0 * 0.9, z1), pt(r1 - 0.06, -w1 * 0.84, z1 - 0.03), pt(r1 - 0.06, w1 * 0.84, z1 - 0.03), pt(r0 + 0.03, w0 * 0.9, z1)]
        p.solid(bot, top, petal, tint=rng.uniform(0.96, 1.04))
    block(p, 0, 0, hz - 0.04, 0.4, 0.4, 0.22, centre, rng, taper=0.85, yaw_deg=20, jit=0.0, tint=1.0)
    return p


def build_flower_pink(rng):
    return build_flower(rng, 5, PETAL_PINK, CENTRE_YELLOW, 1.0)


def build_flower_blue(rng):
    return build_flower(rng, 6, PETAL_BLUE, CENTRE_YELLOW, 1.15)


def build_rock(rng):
    """One large slab boulder: flat sloped faces, a tilted flat top, warm neutral grey."""
    p = Part()
    ao = ao_ground(0.15, 1.2)
    pts = [(-2.5, -1.6, 0), (0.5, -2.0, 0), (2.5, -1.0, 0), (2.6, 1.4, 0), (0.3, 2.0, 0), (-2.4, 1.2, 0),
           (-2.3, -1.5, 1.4), (0.6, -1.9, 1.3), (2.35, -0.9, 1.7), (2.25, 1.2, 1.9), (-2.2, 1.0, 1.8),
           (-1.3, -0.9, 2.95), (1.3, -0.7, 3.0), (1.1, 1.0, 2.55), (-1.5, 0.8, 2.7)]
    hull_part(p, [Vector(q) for q in pts], ROCK, rng, ao=ao, noise=0.05)
    return p



def broadleaf(rng, trunk_h, hw, flare_h, roots, layers, bark=(BARK, BARK_DARK), lean=0.0, stubs=()):
    """Generic oak: root flare + roots, two trunk segments, stub branches, crown of stepped cuboid layers.
    layers: (z0, h, centre, ring_r, n, w, phase, cols3, ox, oy)."""
    p = Part()
    ao = ao_ground(0.10, max(trunk_h * 0.14, 1.5))
    yaw = math.radians(6)
    facet_trunk(p, 0.0, flare_h, hw * 1.4, hw * 1.0, 0, 0, yaw, bark[1], rng, ao, 0.2 * hw / 4)
    for k, ang in enumerate((15, 105, 195, 285)):
        a = math.radians(ang + rng.uniform(-6, 6))
        d = hw * 1.4
        obox(p, (math.cos(a) * d, math.sin(a) * d, roots[2]), (roots[0], roots[1], roots[2] * 1.2), Matrix.Rotation(a, 3, "Z"), bark[k % 2], tint=rng.uniform(0.95, 1.05), ao=ao)
    z1 = flare_h - 0.2 * hw / 4
    zm = z1 + (trunk_h - z1) * 0.55
    facet_trunk(p, z1, zm, hw, hw * 0.93, 0.0, 0.0, yaw, bark[0], rng, ao)
    facet_trunk(p, zm - 0.2, trunk_h, hw * 0.93, hw * 0.88, lean * 0.5, -0.1, yaw + 0.05, bark[1], rng, ao)
    for (cx, cy, cz, hx_, hz_, rotdeg) in stubs:
        obox(p, (cx, cy, cz), (hx_, hx_, hz_), Matrix.Rotation(math.radians(rotdeg), 3, "Y"), bark[0], tint=1.02, taper=0.8)
    for (z0, h, centre, ring_r, n, w, ph, cols, ox, oy) in layers:
        block(p, ox, oy, z0, centre, centre, h, cols[0], rng, taper=0.97, yaw_deg=3, jit=0.08, tint=rng.uniform(0.94, 1.02))
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-6, 6))
            rr = ring_r * rng.uniform(0.95, 1.05)
            ww = w * rng.uniform(0.9, 1.1)
            block(p, ox + math.cos(a) * rr, oy + math.sin(a) * rr, z0 + rng.uniform(-0.3, 0.4) * h / 4, ww, ww * rng.uniform(0.92, 1.05), h * rng.uniform(0.9, 1.1),
                  cols[(i + 1) % 3], rng, taper=0.97, yaw_deg=4, jit=0.08, tint=rng.uniform(0.9, 1.08))
    return p


def build_oak_small(rng):
    return broadleaf(rng, 8.0, 1.9, 1.5, (1.1, 0.8, 0.45), [
        (6.4, 2.8, 7.0, 4.2, 6, 5.0, 10, (LEAF_DARK, LEAF, LEAF_LIGHT), 0, 0),
        (8.8, 2.4, 5.6, 2.6, 4, 4.0, 30, (LEAF, LEAF_LIGHT, LEAF_DARK), 0, 0),
        (10.8, 1.8, 3.6, 1.1, 3, 2.6, 60, (LEAF_LIGHT, LEAF, LEAF_LIGHT), 0, 0)],
        stubs=[(2.4, 0.2, 5.0, 0.6, 1.4, 50)])


def build_oak_large(rng):
    return broadleaf(rng, 26.0, 5.0, 4.4, (3.0, 2.0, 1.4), [
        (19.5, 6.8, 20.0, 12.0, 8, 13.5, 10, (LEAF_DARK, LEAF, LEAF_LIGHT), 0, 0),
        (25.6, 6.2, 16.0, 7.8, 6, 11.5, 30, (LEAF, LEAF_LIGHT, LEAF_DARK), 0, 0),
        (31.0, 5.2, 11.0, 3.6, 4, 7.6, 60, (LEAF_LIGHT, LEAF, LEAF_LIGHT), 0, 0)],
        stubs=[(7.2, 0.4, 15.0, 2.0, 4.6, 55), (-6.8, -1.0, 17.0, 1.7, 3.2, -50)])


def build_oak_b(rng):
    """Leaning two-lobed oak: crown shifted off the trunk axis, big side branch."""
    return broadleaf(rng, 15.5, 3.2, 3.0, (1.9, 1.3, 0.9), [
        (12.0, 4.0, 9.0, 5.6, 5, 7.4, 0, (LEAF_LIGHT, LEAF, LEAF_DARK), 2.4, 0.0),
        (15.4, 3.6, 8.0, 4.2, 4, 6.4, 25, (LEAF, LEAF_DARK, LEAF_LIGHT), -2.2, 1.2),
        (18.6, 2.8, 5.0, 2.2, 3, 4.2, 50, (LEAF_LIGHT, LEAF, LEAF_LIGHT), 0.6, -0.6)],
        lean=2.5, stubs=[(4.4, 0.2, 10.5, 1.2, 3.0, 58), (-3.6, 0.6, 9.0, 0.9, 2.0, -55)])


def build_oak_autumn(rng):
    return broadleaf(rng, 17.5, 3.6, 3.2, (2.1, 1.4, 0.9), [
        (13.0, 4.2, 12.6, 7.8, 7, 9.0, 10, (LEAF_AUTUMN[0], LEAF_AUTUMN[2], LEAF_AUTUMN[1]), 0, 0),
        (16.4, 3.8, 10.4, 4.8, 5, 7.6, 30, (LEAF_AUTUMN[1], LEAF_AUTUMN[0], LEAF_AUTUMN[2]), 0, 0),
        (19.4, 2.9, 7.2, 2.4, 3, 4.8, 60, (LEAF_AUTUMN[2], LEAF_AUTUMN[0], LEAF_AUTUMN[2]), 0, 0)],
        stubs=[(4.9, 0.3, 10.0, 1.4, 3.1, 55), (-4.6, -0.7, 11.0, 1.1, 2.2, -50)])


def spruce_gen(rng, trunk_h, trunk_hw, frusta, apex, n, cols, cols2):
    """Stacked n-gon tiers; the apex pyramid must cover the cap of the last frustum (asserted)."""
    p = Part()
    ao = ao_ground(0.25, 2.0)
    facet_trunk(p, 0.0, trunk_h, trunk_hw, trunk_hw * 0.9, 0, 0, 0.0, BARK, rng, ao, 0.0)
    yaw_step = 180.0 / n
    tiers = [(z0, r, h, False) for (z0, r, h) in frusta] + [(apex[0], apex[1], apex[2], True)]
    for i, (z0, r, h, is_apex) in enumerate(tiers):
        yaw = math.radians(yaw_step * (i % 2))
        c = cols if i % 2 == 0 else cols2
        bot = ring(0, 0, z0, r, r, n, yaw, start=math.radians(yaw_step))
        if is_apex:
            pz0, pr, ph = frusta[-1]
            cap_z, cap_r = pz0 + ph, pr * 0.5
            cone_r = r * (1 - (cap_z - z0) / (h - z0)) * math.cos(math.pi / n)
            assert cone_r >= cap_r, f"spruce apex does not cover the last cap: {cone_r:.2f} < {cap_r:.2f}"
            p.solid(bot, Vector((0.0, 0.0, h)), c, apex=True, tint=1.02)
        else:
            top = ring(0, 0, z0 + h, r * 0.5, r * 0.5, n, yaw, start=math.radians(yaw_step))
            p.solid(bot, top, c, tint=1.0)
    return p


def build_spruce_small(rng):
    return spruce_gen(rng, 3.0, 1.1, [(1.8, 4.8, 4.0), (4.4, 3.9, 3.4), (6.7, 3.0, 3.0)], (9.2, 2.3, 14.0), 8, SPRUCE, SPRUCE_DARK)


def build_spruce_b(rng):
    return spruce_gen(rng, 4.5, 1.5, [(2.6, 6.4, 5.4), (6.4, 5.4, 4.6), (9.8, 4.3, 4.0), (12.8, 3.3, 3.4)], (14.8, 3.1, 21.5), 6, SPRUCE_B, SPRUCE_DARK)


def hedge_blocks(p, rng, ao, lower, upper, axis):
    cols = (LEAF, LEAF_DARK, LEAF_LIGHT)
    k = 0
    for (c, ln) in lower:
        x, y, w, d = (c, 0.0, ln, 2.7) if axis == "x" else (0.0, c, 2.7, ln)
        block(p, x, y, 0.0, w, d, 2.3, cols[k % 3], rng, taper=0.94, yaw_deg=1.5, jit=0.04, ao=ao, tint=rng.uniform(0.92, 1.06))
        k += 1
    for (c, ln) in upper:
        x, y, w, d = (c, 0.0, ln, 2.2) if axis == "x" else (0.0, c, 2.2, ln)
        block(p, x, y, 1.9, w, d, 1.6, cols[k % 3], rng, taper=0.93, yaw_deg=2, jit=0.04, ao=ao, tint=rng.uniform(0.92, 1.08))
        k += 1


def build_hedge_straight(rng):
    p = Part()
    ao = ao_ground(0.2, 1.4)
    hedge_blocks(p, rng, ao, [(-3.0, 2.1), (-1.0, 2.1), (1.0, 2.1), (3.0, 2.1)], [(-2.0, 2.0), (0.0, 2.0), (2.0, 2.0)], "x")
    for x in (-2.0, 2.0):                                  # small lumps seated on the middle of an upper block (top surface z 3.5)
        block(p, x, 0.2, 3.35, 1.3, 1.2, 0.7, LEAF_LIGHT, rng, taper=0.9, yaw_deg=8, jit=0.04, ao=ao)
    return p


def build_hedge_corner(rng):
    """L-shaped corner: arms run along +x and +y from the corner block; the arm ends meet straight hedges on the 8-stud grid."""
    p = Part()
    ao = ao_ground(0.2, 1.4)
    block(p, 0, 0, 0.0, 2.7, 2.7, 2.3, LEAF, rng, taper=0.94, yaw_deg=1.5, jit=0.04, ao=ao)
    block(p, 0, 0, 1.9, 2.2, 2.2, 1.6, LEAF_LIGHT, rng, taper=0.93, yaw_deg=2, jit=0.04, ao=ao)
    hedge_blocks(p, rng, ao, [(2.1, 1.9), (3.4, 1.7)], [(2.4, 1.8)], "x")
    hedge_blocks(p, rng, ao, [(2.1, 1.9), (3.4, 1.7)], [(2.4, 1.8)], "y")
    return p


def build_bush_flowering(rng):
    tops = []
    p = build_bush(rng, tops)
    ao = ao_ground(0.1, 2.0)
    cols = [("#E4709A", "#F58BB0", "#BE5580"), ("#F4F0E6", "#FFFFFF", "#D6D2C6"), ("#E4709A", "#F58BB0", "#BE5580")]
    for i, (x, y, z, w) in enumerate(tops[::2][:10]):
        block(p, x + rng.uniform(-0.2, 0.2), y + rng.uniform(-0.2, 0.2), z - 0.08, 0.5, 0.5, 0.34, cols[i % 3], rng, taper=0.8, yaw_deg=25, jit=0.0, tint=1.0)
    return p


def pebble(p, rng, cx, cy, r, h, cols):
    """Chunky pebble: low faceted hull of a lower and a smaller, rotated upper ring."""
    pts = []
    for k in range(5):
        a = 2 * math.pi * k / 5 + rng.uniform(-0.2, 0.2)
        rr = r * rng.uniform(0.85, 1.05)
        pts.append(Vector((cx + math.cos(a) * rr, cy + math.sin(a) * rr * 0.85, 0.0)))
    for k in range(4):
        a = 2 * math.pi * k / 4 + rng.uniform(0, 0.6)
        pts.append(Vector((cx + math.cos(a) * r * 0.55, cy + math.sin(a) * r * 0.5, h * rng.uniform(0.9, 1.0))))
    hull_part(p, pts, cols, rng, noise=0.04)


def build_pebbles(rng):
    p = Part()
    spots = [(-1.0, 0.8, 0.5, 0.36), (0.1, -0.6, 0.42, 0.3), (1.2, 0.6, 0.36, 0.26), (-0.2, 1.5, 0.3, 0.22), (1.3, -1.0, 0.3, 0.22), (-1.5, -0.6, 0.28, 0.2)]
    for k, (x, y, r, h) in enumerate(spots):
        pebble(p, rng, x, y, r, h, PEBBLE[k % 3])
    return p


def rock_small(p, rng, cx, cy, sx, sy, sz, cols):
    pts = []
    for k in range(6):
        a = 2 * math.pi * k / 6 + rng.uniform(-0.15, 0.15)
        pts.append(Vector((cx + math.cos(a) * sx * rng.uniform(0.9, 1.05), cy + math.sin(a) * sy * rng.uniform(0.9, 1.05), 0.0)))
    for k in range(5):
        a = 2 * math.pi * k / 5 + rng.uniform(0.2, 0.6)
        pts.append(Vector((cx + math.cos(a) * sx * 0.55, cy + math.sin(a) * sy * 0.55, sz * rng.uniform(0.92, 1.0))))
    hull_part(p, pts, cols, rng, ao=ao_ground(0.15, 1.0), noise=0.05)


def build_rock_group(rng):
    p = Part()
    rock_small(p, rng, -0.9, 0.2, 1.3, 1.0, 1.3, ROCK)
    rock_small(p, rng, 1.2, -0.5, 1.0, 0.8, 1.0, ROCK)
    rock_small(p, rng, 0.5, 1.2, 0.7, 0.6, 0.7, ROCK)
    pebble(p, rng, 1.8, 1.0, 0.3, 0.2, PEBBLE[0])
    pebble(p, rng, -1.6, -1.0, 0.28, 0.2, PEBBLE[1])
    return p


def trunk_note(size, visible):
    return "trunk-only hull proxy sized to the main trunk (%s studs); %s are visible but NOT collidable (CanCollide false)" % ("x".join(str(v) for v in size), visible)


ASSETS = {
    "env-toy-oak-a": dict(fn=build_oak, reviewed="2026-12-27", seed=101, cat="vegetation", tris=1000, collision=("Hull", "trunk", [8.0, 8.0, 19.0], [0, 0, 9.5]), collision_note=trunk_note([8.0, 8.0, 19.0], "the root flare, branch stubs and crown"),
                          roblox_ids=[{"type": "Model", "id": "93750386902869", "state": "current"}],
                          status_note="Uploaded by another session, recorded 2026-12-28: Roblox asset 93750386902869, moderation Approved (assets/catalog/roblox-vegetation-asset-ids.md); not imported or placed by this session and not walk-tested. Wiring notes: the import is grey until MeshPart.Color is set to white (vertex colours multiply the part colour); it needs Anchored = true and a yaw; Roblox default collision is far too wide under the crown (about 15 studs), so use the trunk box proxies from the spec when wiring.",
                          studio_status="uploaded by another session (Roblox asset 93750386902869, Approved, recorded 2026-12-28); not walk-tested here. Imports grey until MeshPart.Color = white; needs Anchored = true and a yaw; the default collision is about 15 studs wide under the crown, use box proxies",
                          approval="uploaded and Approved by moderation (asset 93750386902869, by another session); owner review of the look pending; not placed or walk-tested by this session",
                          summary="Toy oak A: broadleaf tree with a crown of clustered cuboid blocks on a thick square-ish trunk with root flare and a branch stub, about 24 studs tall.",
                          tags=["toy", "tree", "oak", "broadleaf", "blocky", "forest"], ground="grass, forest floor", slope=25, spacing=14, with_=["env-toy-bush-a", "env-toy-grass-tuft-a", "env-toy-rock-chunk-a"], density=[1, 4]),
    "env-toy-spruce-a": dict(fn=build_spruce, reviewed="2026-12-27", seed=102, cat="vegetation", tris=600, collision=("Hull", "trunk", [3.4, 3.4, 6.5], [0, 0, 3.25]), collision_note=trunk_note([3.4, 3.4, 6.5], "the pyramid tiers"),
                             summary="Toy spruce A: conifer of six stacked octagonal pyramids on a short square trunk, about 26 studs tall.",
                             tags=["toy", "tree", "spruce", "conifer", "faceted", "forest"], ground="grass, forest floor", slope=30, spacing=10, with_=["env-toy-rock-chunk-a", "env-toy-grass-tuft-a"], density=[2, 6]),
    "env-toy-bush-a": dict(fn=build_bush, reviewed="2026-12-27", seed=103, cat="vegetation", tris=300, collision=None,
                           summary="Toy bush A: low stepped cluster of 23 small chunky green blocks, about 5 x 5 x 3.5 studs.",
                           tags=["toy", "bush", "shrub", "blocky"], ground="grass, forest edge", slope=30, spacing=3, with_=["env-toy-oak-a", "env-toy-flower-white-a"], density=[2, 6]),
    "env-toy-grass-tuft-a": dict(fn=build_tuft, reviewed="2026-12-27", seed=104, cat="vegetation", tris=60, collision=None,
                                 summary="Toy grass tuft A: five broad chunky blades fanned in a V, about 2 studs wide and 1.6 tall.",
                                 tags=["toy", "grass", "tuft", "blades", "scatter"], ground="grass, path edges", slope=35, spacing=1, with_=["env-toy-flower-white-a", "env-toy-ground-grass"], density=[20, 60]),
    "env-toy-flower-white-a": dict(fn=build_flower, reviewed="2026-12-27", seed=105, cat="vegetation", tris=120, collision=None,
                                   summary="Toy white flower A: six chunky white petals around a yellow centre on a slim stem, about 1.3 studs tall.",
                                   tags=["toy", "flower", "white", "scatter"], ground="grass, meadow", slope=25, spacing=1, with_=["env-toy-grass-tuft-a"], density=[4, 14]),
    "env-toy-rock-chunk-a": dict(fn=build_rock, reviewed="2026-12-27", seed=106, cat="rock", tris=150, collision=("Hull", "rock", [5.0, 4.0, 3.0], [0, 0, 1.5]),
                                 summary="Toy rock chunk A: one large flat-faceted slab boulder in warm neutral grey, about 5 x 4 x 3 studs.",
                                 tags=["toy", "rock", "boulder", "faceted", "grey"], ground="grass, dirt, path edges", slope=35, spacing=4, with_=["env-toy-grass-tuft-a", "env-toy-spruce-a"], density=[1, 5]),
    "env-toy-oak-small-a": dict(fn=build_oak_small, reviewed="2026-12-27", seed=111, cat="vegetation", tris=1000, collision=("Hull", "trunk", [3.6, 3.6, 7.0], [0, 0, 3.5]), collision_note=trunk_note([3.6, 3.6, 7.0], "the root flare, branch stub and crown"),
                                summary="Toy oak small A: young broadleaf tree, blocky three-layer crown on a short thick trunk, about 14 studs wide and 13 tall.",
                                tags=["toy", "tree", "oak", "broadleaf", "small", "blocky", "forest"], ground="grass, forest floor", slope=25, spacing=8, with_=["env-toy-bush-a", "env-toy-grass-tuft-a"], density=[2, 8]),
    "env-toy-oak-large-a": dict(fn=build_oak_large, reviewed="2026-12-27", seed=112, cat="vegetation", tris=1400, collision=("Hull", "trunk", [10.0, 10.0, 26.0], [0, 0, 13.0]), collision_note=trunk_note([10.0, 10.0, 26.0], "the wider root flare (up to 14 studs), branch stubs and crown"),
                                summary="Toy oak large A: old broadleaf giant, three stepped crown layers of big cuboids on a massive trunk, about 36 studs tall and 38 wide.",
                                tags=["toy", "tree", "oak", "broadleaf", "large", "blocky", "forest"], ground="grass, forest floor", slope=25, spacing=24, with_=["env-toy-oak-a", "env-toy-bush-a", "env-toy-rock-group-a"], density=[0, 1]),
    "env-toy-oak-b": dict(fn=build_oak_b, reviewed="2026-12-27", seed=113, cat="vegetation", tris=1000, collision=("Hull", "trunk", [6.4, 6.4, 15.5], [0, 0, 7.75]), collision_note=trunk_note([6.4, 6.4, 15.5], "the root flare, branch stubs and crown"),
                          summary="Toy oak B: medium broadleaf with a leaning trunk and an off-centre two-lobed crown, about 22 studs tall.",
                          tags=["toy", "tree", "oak", "broadleaf", "blocky", "forest"], ground="grass, forest floor", slope=25, spacing=12, with_=["env-toy-oak-a", "env-toy-bush-a"], density=[1, 4]),
    "env-toy-autumn-oak-a": dict(fn=build_oak_autumn, reviewed="2026-12-27", seed=114, cat="vegetation", tris=1000, collision=("Hull", "trunk", [7.2, 7.2, 17.5], [0, 0, 8.75]), collision_note=trunk_note([7.2, 7.2, 17.5], "the root flare, branch stubs and crown"),
                                 summary="Toy autumn oak A: medium broadleaf with an orange, red and yellow blocky crown, about 22 studs tall.",
                                 tags=["toy", "tree", "oak", "broadleaf", "autumn", "orange", "blocky", "forest"], ground="grass, forest floor", slope=25, spacing=12, with_=["env-toy-oak-a", "env-toy-grass-tuft-a"], density=[1, 3]),
    "env-toy-spruce-small-a": dict(fn=build_spruce_small, reviewed="2026-12-27", seed=115, cat="vegetation", tris=600, collision=("Hull", "trunk", [2.2, 2.2, 3.0], [0, 0, 1.5]), collision_note=trunk_note([2.2, 2.2, 3.0], "the pyramid tiers"),
                                   summary="Toy spruce small A: young conifer of three octagonal tiers and a pyramid tip, about 14 studs tall.",
                                   tags=["toy", "tree", "spruce", "conifer", "small", "faceted", "forest"], ground="grass, forest floor", slope=30, spacing=6, with_=["env-toy-spruce-a", "env-toy-grass-tuft-a"], density=[2, 8]),
    "env-toy-spruce-b": dict(fn=build_spruce_b, reviewed="2026-12-27", seed=116, cat="vegetation", tris=600, collision=("Hull", "trunk", [3.0, 3.0, 4.5], [0, 0, 2.25]), collision_note=trunk_note([3.0, 3.0, 4.5], "the pyramid tiers"),
                             summary="Toy spruce B: medium blue-green conifer of four hexagonal tiers and a pyramid tip, about 21 studs tall.",
                             tags=["toy", "tree", "spruce", "conifer", "hexagonal", "faceted", "forest"], ground="grass, forest floor", slope=30, spacing=9, with_=["env-toy-spruce-a", "env-toy-rock-group-a"], density=[2, 6]),
    "env-toy-hedge-straight": dict(fn=build_hedge_straight, reviewed="2026-12-27", seed=117, cat="vegetation", tris=300, collision=("Box", "hedge", [8.0, 2.7, 3.2], [0, 0, 1.6]),
                                   summary="Toy hedge straight: 8 stud long clipped hedge of stacked chunky green blocks, about 2.7 wide and 3.5 tall, joins end to end on the 8-stud grid.",
                                   tags=["toy", "hedge", "fence", "blocky", "garden"], ground="flat grass, path edges", slope=15, spacing=8, with_=["env-toy-hedge-corner", "env-toy-paving-cobble"], density=None),
    "env-toy-hedge-corner": dict(fn=build_hedge_corner, reviewed="2026-12-27", seed=118, cat="vegetation", tris=300, collision=[("Box", "hedge arm +x", [5.4, 2.7, 3.2], [1.35, 0, 1.6]), ("Box", "hedge arm +y", [2.7, 2.7, 3.2], [0, 2.7, 1.6])],
                                 collision_note="two Box proxies, one per arm of the L (the arm +y box starts where the arm +x box ends in y); the open inner quadrant (x and y > 1.35) is not collidable",
                                 summary="Toy hedge corner: L-shaped clipped hedge, arms run +x and +y from the corner block and meet straight hedges end to end.",
                                 tags=["toy", "hedge", "fence", "corner", "blocky", "garden"], ground="flat grass, path edges", slope=15, spacing=8, with_=["env-toy-hedge-straight"], density=None),
    "env-toy-flower-pink-a": dict(fn=build_flower_pink, reviewed="2026-12-27", seed=119, cat="vegetation", tris=150, collision=None,
                                  summary="Toy pink flower A: five chunky pink wedge petals around a yellow centre on a slim stem, about 1.3 studs tall.",
                                  tags=["toy", "flower", "pink", "scatter"], ground="grass, meadow", slope=25, spacing=1, with_=["env-toy-flower-white-a", "env-toy-grass-tuft-a"], density=[4, 14]),
    "env-toy-flower-blue-a": dict(fn=build_flower_blue, reviewed="2026-12-27", seed=120, cat="vegetation", tris=150, collision=None,
                                  summary="Toy blue flower A: six chunky blue wedge petals around a yellow centre on a slim stem, about 1.4 studs tall.",
                                  tags=["toy", "flower", "blue", "scatter"], ground="grass, meadow", slope=25, spacing=1, with_=["env-toy-flower-white-a", "env-toy-grass-tuft-a"], density=[4, 14]),
    "env-toy-bush-flowering-a": dict(fn=build_bush_flowering, reviewed="2026-12-27", seed=121, cat="vegetation", tris=500, collision=None,
                                     summary="Toy flowering bush A: the stepped green bush with ten small pink and white flower blocks on its crown, about 5 x 5 x 3.5 studs.",
                                     tags=["toy", "bush", "shrub", "flowering", "pink", "blocky"], ground="grass, garden edge", slope=30, spacing=3, with_=["env-toy-hedge-straight", "env-toy-flower-pink-a"], density=[1, 3]),
    "env-toy-pebbles-a": dict(fn=build_pebbles, reviewed="2026-12-27", seed=122, cat="rock", tris=200, collision=None, kind="pebbles", collision_note="no collision: CanCollide false (ground decoration)",
                              summary="Toy pebbles A: six small flat-faceted grey pebbles scattered over about 3 x 2.5 studs, no taller than half a stud.",
                              tags=["toy", "rock", "pebbles", "scatter", "ground-decoration"], ground="grass, dirt, path edges", slope=35, spacing=2, with_=["env-toy-ground-dirt-path", "env-toy-grass-tuft-a"], density=[2, 10]),
    "env-toy-rock-group-a": dict(fn=build_rock_group, reviewed="2026-12-27", seed=123, cat="rock", tris=200, collision=None, kind="pebbles", collision_note="no collision: CanCollide false (small ground decoration; large boulders are a separate asset)",
                                 summary="Toy rock group A: three small faceted grey rocks and two pebbles in a cluster, about 4.5 x 3 x 1.4 studs (ground decoration, not a boulder).",
                                 tags=["toy", "rock", "group", "scatter", "ground-decoration"], ground="grass, dirt, forest floor", slope=35, spacing=3, with_=["env-toy-grass-tuft-a", "env-toy-spruce-b"], density=[1, 4]),
}


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
