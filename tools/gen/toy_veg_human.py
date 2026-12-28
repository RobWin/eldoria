"""Toy vegetation, batch A (human realm): replacements of the old env-veg-* birch, willow, fruit tree, shrubs, flowers, ground plants and the greenvale rocks.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_veg_human.py -- [--only id,id] [--list] [--sidecars-only]
  node tools/assets.mjs prepare <id>
  docs/TOY-VEGETATION-REPLACEMENTS.md says which old id maps to which new one.

Same technique as toy_nature.py (flat vertex colours, studs, ground pivot, front -Y, one mesh per asset, deterministic seeds).
Each plant is built from what makes the species readable: white birch bark with dark marks, a hanging willow curtain, red fruit
on a round crown, arching hazel stems with catkins, spiky dark holly with berries, thorny canes, bell flowers on arching stems,
fronds with leaflets, plumed reeds. Look target only (nothing traced or copied): the "Natur" row of the private human sheet.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403
from toy_common import grad_poly  # noqa: E402
from toy_nature import broadleaf, rock_small, trunk_note  # noqa: E402,F401
from toy_nature_races import STEM, bloom, dirv, leaf_on, tri_ring  # noqa: E402

GENERATOR = "tools/gen/toy_veg_human.py"
REALMS = ["human"]

# ------------------------------------------------------------------ palette
BIRCH = ("#EFEDE6", "#F7F5EF", "#C8C5BB")
BIRCH_MARK = ("#2B2926", "#3A3834", "#1E1D1B")
BIRCH_LEAF = [("#8DBE3F", "#A9D45A", "#6E9A2F"), ("#7BAF38", "#98C74E", "#5F8C2A"), ("#A3C94A", "#BDDB62", "#82A63A")]
WILLOW_LEAF = [("#8FBF4C", "#A9D562", "#6E9A38"), ("#7DB040", "#97C955", "#5F8A2E"), ("#A8CC5A", "#C0E074", "#87A944")]
FRUIT_LEAF = [("#3F8A2B", "#56A032", "#3A7A2A"), ("#4F9A34", "#6BB63C", "#3F8530"), ("#2F7228", "#459030", "#2E6424")]
FRUIT_RED = [("#D8322A", "#EE5A45", "#A02018"), ("#E9701F", "#F8923A", "#B65215")]
HAZEL_LEAF = [("#7FB23F", "#9BCB52", "#5F8B2D"), ("#6BA235", "#88BC48", "#52802A"), ("#93C04A", "#AED862", "#729638")]
HAZEL_AUTUMN = [("#B8B53A", "#D2CE52", "#8E8B2C"), ("#9FB03A", "#BACB52", "#7A8A2C"), ("#C9A53A", "#E0BE52", "#9E8030")]
CATKIN = ("#D9C65A", "#EBDB78", "#A89A40")
HOLLY = [("#1F5A2E", "#2E7A3E", "#164424"), ("#26683A", "#378A4A", "#1C4F2C"), ("#1A4E2A", "#286E38", "#123C20")]
HOLLY_VAR = [("#4C8A3A", "#68A84E", "#386A2A"), ("#2A6A3A", "#3C8A4C", "#1E502C")]
HOLLY_BERRY = ("#D82A22", "#F04A3A", "#9A1A14")
BERRY_BUSH = [("#4FA03A", "#6AC048", "#3A7A2C"), ("#5CAE3F", "#78CC52", "#448A30"), ("#43923A", "#5CB048", "#327030")]
BERRY_RED = [("#D02840", "#EA4A5E", "#98182C"), ("#C01E38", "#DC3E54", "#8C1428")]
BERRY_BLUE = [("#3C4FB0", "#5C70D0", "#2A3A86"), ("#4A3C9C", "#6A5CBC", "#362C74")]
CANE = ("#8A4E3C", "#A8664E", "#683A2C")
CANE_DARK = ("#74402F", "#8E5640", "#552E22")
THORN = ("#C9B08A", "#DDC8A4", "#9C8A68")
BRAMBLE_LEAF = [("#3E7E2E", "#58A040", "#2E6022"), ("#4A8C34", "#64AE48", "#366C28")]
BLACKBERRY = ("#3A2048", "#56346A", "#26122E")
HAZEL_STEM = ("#9A6A44", "#B48458", "#744E30")
FERN = [("#2F8A3A", "#48B04E", "#216E2C"), ("#3C9A40", "#58BE58", "#2A7A32")]
FERN_LIGHT = [("#58A83C", "#78CA52", "#418A2E"), ("#4A9A38", "#68BC4A", "#387A2A")]
MOSS = [("#4E8A2A", "#6CAE38", "#386A20"), ("#5C9A32", "#7CC042", "#427A28"), ("#437A2A", "#5E9C38", "#316020")]
LITTER_BROWN = [("#8C5A2E", "#A87440", "#6A4222"), ("#A06A32", "#BC8644", "#7A4E26"), ("#7A4E2A", "#946438", "#5A3820")]
LITTER_AUTUMN = [("#C2601E", "#DE7C34", "#984818"), ("#B8431E", "#D45E32", "#8C3216"), ("#D09A2A", "#E8B440", "#A47820")]
CLOVER = [("#3E9A3A", "#5CBC52", "#2C7A2C"), ("#4AA83E", "#68C858", "#348A30")]
REED_PLUME = ("#8A5A32", "#A67442", "#6A4222")
CATTAIL = ("#6A3E22", "#845432", "#4A2A16")
PAD = [("#2F8A44", "#48AE5E", "#216A32"), ("#3A9A4C", "#56C068", "#2A7A3A"), ("#2A7A3C", "#40A056", "#1E5C2C")]
PETAL_YELLOW = ("#F2C61E", "#FFE04A", "#C29A18")
PETAL_RED = ("#D82E22", "#F04C38", "#A01E16")
PETAL_PURPLE = ("#8A56C8", "#A878E4", "#6A3CA0")
PETAL_PURPLE_SOFT = ("#A883D8", "#C4A4EE", "#8460B4")
BELL_BLUE = ("#4A62D0", "#6C84EC", "#364AA4")
FOX_PINK = ("#C8559A", "#E274B6", "#9A3C78")
LAVENDER_SPIKE = ("#8E6AC8", "#AE8EE6", "#6A4A9E")
LAVENDER_STEM = ("#6E8A58", "#88A66E", "#566E44")
DISK_BROWN = ("#5A3A1C", "#6E4A28", "#3E2814")
LOTUS = ("#F2D4E6", "#FFEAF4", "#CBA6BE")
ROCK_MOSS = ("#8C8981", "#6E9A3C", "#6A6761")
ROCK_COOL = ("#7E8088", "#A3A6AD", "#5C5E64")
ROCK_WARM = ("#928A7C", "#B8AE9C", "#6E6658")


# ------------------------------------------------------------------ helpers
def seg(p, a, b, ra, rb, cols, n=3, ph=0.3, caps=False, tint=1.0, ao=None):
    """Tapered n-sided stem from point a to point b (open ends unless caps)."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    p.solid(tri_ring(a, d, ra, ph, n), tri_ring(b, d, rb, ph, n), cols, caps=caps, tint=tint, ao=ao)


def spike(p, base, d, length, r, cols, n=3, tint=1.0):
    """Small closed pointed pyramid (thorn, bud, leaflet tip) standing on `base` along direction d."""
    d = Vector(d).normalized()
    p.solid(tri_ring(base, d, r, 0.2, n), Vector(base) + d * length, cols, apex=True, caps=True, tint=tint)


def blades(p, rng, specs, base_hex, tip_hex, zmax, w0, w1, tk, spread=0.0):
    """Chunky grass blades (lean deg, height, azimuth deg): base rectangle, mid rectangle, bent tip, height gradient."""
    base, tip_c = hx(base_hex), hx(tip_hex)
    cf = lambda z: tuple(a + (b - a) * min(1.0, max(0.0, z / zmax)) for a, b in zip(base, tip_c))
    for spec in specs:
        th, h, phi = spec[:3]
        ox, oy = (spec[3], spec[4]) if len(spec) > 4 else (math.cos(math.radians(phi)) * 0.15, math.sin(math.radians(phi)) * 0.15)
        t, f = math.radians(th), math.radians(phi)
        d0 = dirv(f, t)
        side = Vector((-math.sin(f), math.cos(f), 0))
        thick = d0.cross(side).normalized()
        b = Vector((ox, oy, 0.0))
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


def pad_slab(p, cx, cy, z0, r, h, cols, n=8, yaw=0.0, ao=None, tint=1.0):
    bot = ring(cx, cy, z0, r, r, n, yaw)
    top = ring(cx, cy, z0 + h, r * 0.94, r * 0.94, n, yaw)
    p.solid(bot, top, cols, ao=ao, tint=tint)


def crown(p, rng, layers):
    """Stepped cuboid crown layers (z0, h, centre, ring_r, n, w, phase, cols3, ox, oy). Returns the ring blocks (x, y, z0, h, w, angle)."""
    made = []
    for (z0, h, centre, ring_r, n, w, ph, cols, ox, oy) in layers:
        if centre:
            block(p, ox, oy, z0, centre, centre, h, cols[0], rng, taper=0.97, yaw_deg=3, jit=0.08, tint=rng.uniform(0.94, 1.02))
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-6, 6))
            rr = ring_r * rng.uniform(0.95, 1.05)
            ww = w * rng.uniform(0.9, 1.1)
            x, y, zz, hh = ox + math.cos(a) * rr, oy + math.sin(a) * rr, z0 + rng.uniform(-0.3, 0.4) * h / 4, h * rng.uniform(0.9, 1.1)
            block(p, x, y, zz, ww, ww * rng.uniform(0.92, 1.05), hh, cols[(i + 1) % 3], rng, taper=0.97, yaw_deg=4, jit=0.08, tint=rng.uniform(0.9, 1.08))
            made.append((x, y, zz, hh, ww, a))
    return made


def bark_marks(p, rng, segs, count):
    """Dark horizontal bands on the proud middle plank of the four trunk sides. segs: (z_lo, z_hi, hw_lo, hw_hi, ox, oy, yaw)."""
    for i in range(count):
        z_lo, z_hi, hw0, hw1, ox, oy, yaw = segs[i % len(segs)]
        z = rng.uniform(z_lo + 0.4, z_hi - 0.4)
        hw = hw0 + (hw1 - hw0) * (z - z_lo) / (z_hi - z_lo)
        ang = yaw + math.radians(90 * rng.randrange(4))
        rot = Matrix.Rotation(ang, 3, "Z")
        centre = Vector((ox, oy, z)) + rot @ Vector((hw + 0.16, 0, 0))
        obox(p, centre, (0.04, hw / 3 * rng.uniform(0.55, 0.9), rng.uniform(0.12, 0.26) * (1 + hw / 2)), rot, BIRCH_MARK, tint=rng.uniform(0.95, 1.05))


def birch_tree(rng, trunk_h, hw, layers, marks, flare_h=0.9, lean=0.0, stubs=()):
    p = broadleaf(rng, trunk_h, hw, flare_h, (0.55, 0.45, 0.22), [], bark=(BIRCH, BIRCH), lean=lean, stubs=stubs)
    z1 = flare_h - 0.2 * hw / 4
    zm = z1 + (trunk_h - z1) * 0.55
    bark_marks(p, rng, [(z1 + 0.3, zm, hw, hw * 0.93, 0.0, 0.0, math.radians(6)),
                        (zm + 0.2, trunk_h, hw * 0.93, hw * 0.88, lean * 0.5, -0.1, math.radians(6) + 0.05)], marks)
    crown(p, rng, layers)
    return p


def build_birch_a(rng):
    return birch_tree(rng, 20.0, 1.1, [
        (12.0, 5.0, 4.8, 2.6, 5, 3.6, 10, BIRCH_LEAF, 0, 0), (16.2, 5.0, 5.6, 2.8, 5, 3.8, 35, (BIRCH_LEAF[1], BIRCH_LEAF[2], BIRCH_LEAF[0]), 0, 0),
        (20.4, 4.4, 4.8, 2.2, 4, 3.4, 20, BIRCH_LEAF, 0, 0), (24.4, 3.6, 3.0, 1.0, 3, 2.4, 60, (BIRCH_LEAF[2], BIRCH_LEAF[0], BIRCH_LEAF[2]), 0, 0)],
        14, stubs=[(1.6, 0.1, 11.0, 0.35, 1.0, 52)])


def build_birch_b(rng):
    """Broader, leaning birch: crown pushed off the axis in two lobes, one thick side branch."""
    return birch_tree(rng, 14.0, 1.0, [
        (9.5, 4.2, 5.0, 3.4, 5, 4.4, 5, BIRCH_LEAF, 1.6, 0.0), (13.0, 3.8, 4.6, 3.0, 5, 4.2, 30, (BIRCH_LEAF[2], BIRCH_LEAF[0], BIRCH_LEAF[1]), -1.4, 1.2),
        (16.2, 3.0, 3.0, 1.2, 3, 2.8, 50, (BIRCH_LEAF[0], BIRCH_LEAF[2], BIRCH_LEAF[0]), 0.2, 0.2)],
        10, lean=1.6, stubs=[(2.8, 0.2, 9.0, 0.4, 1.4, 56), (-2.0, 0.3, 8.0, 0.3, 1.0, -50)])


def build_birch_small(rng):
    return birch_tree(rng, 7.0, 0.7, [
        (4.6, 2.4, 2.6, 1.6, 4, 2.4, 10, BIRCH_LEAF, 0, 0), (7.0, 2.2, 2.6, 1.4, 4, 2.2, 40, (BIRCH_LEAF[2], BIRCH_LEAF[1], BIRCH_LEAF[0]), 0, 0),
        (9.2, 1.8, 1.6, 0.6, 3, 1.6, 20, (BIRCH_LEAF[0], BIRCH_LEAF[2], BIRCH_LEAF[0]), 0, 0)], 5, flare_h=0.6)


def build_willow(rng):
    """Weeping willow: thick short trunk, a low domed crown and a curtain of thin hanging strands that nearly reach the ground."""
    p = broadleaf(rng, 12.0, 2.3, 2.4, (1.5, 1.1, 0.6), [], lean=0.8, stubs=[(2.6, 0.2, 9.0, 0.8, 1.8, 50)])
    ring_blocks = crown(p, rng, [(10.6, 4.6, 10.0, 6.6, 7, 8.0, 10, WILLOW_LEAF, 0, 0), (14.6, 3.6, 7.6, 3.2, 5, 5.4, 30, (WILLOW_LEAF[1], WILLOW_LEAF[2], WILLOW_LEAF[0]), 0, 0)])
    ao = ao_ground(0.25, 3.0)
    for i in range(18):                                            # outer curtain
        a = math.radians(360 / 18 * i + rng.uniform(-5, 5))
        r = 9.4 + rng.uniform(-0.5, 0.4)
        zb = rng.uniform(1.6, 3.4)
        w = rng.uniform(0.55, 0.8)
        top = rect(math.cos(a) * r, math.sin(a) * r, 11.8, w / 2, w / 2 * 0.8, a)
        bot = rect(math.cos(a) * r * 1.02, math.sin(a) * r * 1.02, zb, w / 2 * 0.6, w / 2 * 0.5, a)
        p.solid(top, bot, WILLOW_LEAF[i % 3], ao=ao, tint=rng.uniform(0.92, 1.06))
    for i in range(9):                                             # inner curtain, shorter, seen through the gaps
        a = math.radians(360 / 9 * i + 20 + rng.uniform(-8, 8))
        r = 6.6 + rng.uniform(-0.4, 0.4)
        zb = rng.uniform(5.0, 6.8)
        w = rng.uniform(0.5, 0.7)
        top = rect(math.cos(a) * r, math.sin(a) * r, 11.8, w / 2, w / 2 * 0.8, a)
        bot = rect(math.cos(a) * r, math.sin(a) * r, zb, w / 2 * 0.6, w / 2 * 0.5, a)
        p.solid(top, bot, WILLOW_LEAF[(i + 1) % 3], ao=ao, tint=rng.uniform(0.92, 1.06))
    return p


def build_fruit_tree(rng):
    """Round-crowned orchard tree: short trunk, two crown layers, 16 red and orange fruit cubes on the outer faces."""
    p = broadleaf(rng, 7.0, 1.5, 1.6, (1.0, 0.8, 0.45), [], stubs=[(2.0, 0.2, 5.4, 0.5, 1.2, 50)])
    made = crown(p, rng, [(6.0, 4.2, 7.0, 4.2, 6, 5.4, 10, FRUIT_LEAF, 0, 0), (9.4, 3.4, 5.4, 2.2, 4, 4.2, 35, (FRUIT_LEAF[1], FRUIT_LEAF[2], FRUIT_LEAF[0]), 0, 0)])
    for i in range(16):
        x, y, z0, h, w, a = made[i % len(made)]
        k = 0.5 + 0.02 * (i % 3)
        fa = a + math.radians(rng.uniform(-25, 25))
        block(p, x + math.cos(fa) * w * k, y + math.sin(fa) * w * k, z0 + h * rng.uniform(0.2, 0.62), 0.75, 0.75, 0.75, FRUIT_RED[i % 2], rng, taper=0.9, yaw_deg=20, jit=0.0, tint=1.0)
    return p


# ------------------------------------------------------------------ shrubs
def build_hazel(rng, stems=7, cols=HAZEL_LEAF, catkins=9, nuts=0):
    """Hazel: several arching brown stems from one root, broad light-green leaf blocks on their upper parts, yellow catkins hanging below."""
    p = Part()
    ao = ao_ground(0.18, 2.4)
    leaf_spots = []
    for i in range(stems):
        az = math.radians(360 / stems * i + rng.uniform(-14, 14))
        base = Vector((math.cos(az) * 0.5, math.sin(az) * 0.5, 0.0))
        h = rng.uniform(5.6, 7.6)
        mid = base + Vector((math.cos(az) * rng.uniform(0.9, 1.5), math.sin(az) * rng.uniform(0.9, 1.5), h * 0.55))
        top = mid + Vector((math.cos(az) * rng.uniform(1.2, 2.0), math.sin(az) * rng.uniform(1.2, 2.0), h * 0.4))
        seg(p, base, mid, 0.34, 0.26, HAZEL_STEM, ph=0.2, ao=ao)
        seg(p, mid, top, 0.26, 0.18, HAZEL_STEM, caps=True, ph=0.2)
        leaf_spots += [(mid, 1.9), (top, 2.4), ((mid + top) / 2, 1.6)]
    for k, (c, w) in enumerate(leaf_spots):
        block(p, c.x, c.y, c.z - 0.2 + (k % 3) * 0.15, w, w * rng.uniform(0.9, 1.1), w * 0.6, cols[k % 3], rng, taper=0.9, yaw_deg=14, jit=0.05, ao=ao, tint=rng.uniform(0.92, 1.08))
    for i in range(catkins):
        c, w = leaf_spots[(i * 2 + 1) % len(leaf_spots)]
        a = math.radians(rng.uniform(0, 360))
        x, y = c.x + math.cos(a) * w * 0.3, c.y + math.sin(a) * w * 0.3
        z0 = c.z + 0.25
        top = rect(x, y, z0, 0.1, 0.1, a)
        bot = rect(x, y, z0 - rng.uniform(0.9, 1.3), 0.075, 0.075, a)
        p.solid(top, bot, CATKIN, tint=rng.uniform(0.95, 1.06))
    for i in range(nuts):
        c, w = leaf_spots[(i * 3 + 2) % len(leaf_spots)]
        a = math.radians(rng.uniform(0, 360))
        block(p, c.x + math.cos(a) * w * 0.35, c.y + math.sin(a) * w * 0.35, c.z - 0.35, 0.42, 0.42, 0.42, ("#A8743C", "#C08A4A", "#7C5428"), rng, taper=0.85, yaw_deg=25, jit=0.0, tint=1.0)
    return p


def build_hazel_a(rng):
    return build_hazel(rng, 7, HAZEL_LEAF, 9)


def build_hazel_b(rng):
    return build_hazel(rng, 8, HAZEL_AUTUMN, 0, nuts=7)


def holly(rng, tiers, berries, cols):
    """Dense dark conical bush: stacked rings of leaf blocks, a pointed leaf spike on every outer block (base inside the block), red berry cubes on the outer faces."""
    p = Part()
    ao = ao_ground(0.2, 1.8)
    outer = []
    top_block = [None]
    k = 0

    def put(x, y, z, w, h, a=None):
        nonlocal k
        block(p, x, y, z, w, w * rng.uniform(0.9, 1.1), h, cols[k % len(cols)], rng, taper=0.8, yaw_deg=12, jit=0.05, ao=ao, tint=rng.uniform(0.9, 1.08))
        if a is not None:
            outer.append((x, y, z, w, h, a))
            spike(p, Vector((x + math.cos(a) * w * 0.15, y + math.sin(a) * w * 0.15, z + h * 0.45)), (math.cos(a) * 0.9, math.sin(a) * 0.9, -0.4), w * 0.45 + 0.7, 0.3, HOLLY[(k + 1) % 3])
        if top_block[0] is None or z + h > top_block[0][2]:
            top_block[0] = (x, y, z + h)
        k += 1
    for (z0, h, rr, n, w) in tiers:
        if rr == 0:
            put(0, 0, z0, w, h)
            continue
        for i in range(n):
            a = math.radians(360 / n * i + rng.uniform(-8, 8) + 15 * k)
            put(math.cos(a) * rr, math.sin(a) * rr, z0 + rng.uniform(-0.1, 0.2), w, h * rng.uniform(0.9, 1.05), a)
        if rr < 2.6:
            put(0, 0, z0, w * 1.1, h)
    tx, ty, tz = top_block[0]
    spike(p, Vector((tx, ty, tz - 0.3)), (0, 0, 1), 1.5, 0.4, HOLLY[0], n=4)
    for i in range(berries):
        x, y, z, w, h, a = outer[(i * 5 + 1) % len(outer)]
        a2 = a + math.radians(rng.uniform(-25, 25))
        block(p, x + math.cos(a2) * w * 0.52, y + math.sin(a2) * w * 0.52, z + h * rng.uniform(0.15, 0.55), 0.55, 0.55, 0.55, HOLLY_BERRY, rng, taper=0.85, yaw_deg=25, jit=0.0, tint=1.0)
    return p


def build_holly_a(rng):
    return holly(rng, [(0.0, 1.8, 2.2, 8, 1.9), (1.5, 1.7, 1.4, 6, 1.7), (3.0, 1.6, 0.7, 4, 1.5), (4.4, 1.4, 0, 0, 1.4)], 13, HOLLY)


def build_holly_b(rng):
    return holly(rng, [(0.0, 1.5, 1.9, 7, 1.8), (1.3, 1.5, 1.0, 5, 1.7), (2.7, 1.4, 0, 0, 1.6)], 18, HOLLY_VAR + [HOLLY[1]])


def berry_bush(rng, cols, berry_cols, nberry):
    """Round bright bush of stepped blocks with berry cubes sitting on the crown and flanks, each on a small green calyx."""
    p = Part()
    ao = ao_ground(0.2, 1.4)
    tops = []
    k = 0

    def put(x, y, z, w, h):
        nonlocal k
        block(p, x, y, z, w, w * rng.uniform(0.9, 1.1), h, cols[k % 3], rng, taper=0.9, yaw_deg=10, jit=0.05, ao=ao, tint=rng.uniform(0.9, 1.08))
        tops.append((x, y, z + h * 0.9, w))
        k += 1
    for i in range(8):
        a = math.radians(45 * i + rng.uniform(-6, 6))
        put(math.cos(a) * 1.9, math.sin(a) * 1.9, 0.0, 1.7, rng.uniform(1.2, 1.6))
    for i in range(5):
        a = math.radians(72 * i + 20 + rng.uniform(-6, 6))
        put(math.cos(a) * 0.9, math.sin(a) * 0.9, 1.0, 1.7, rng.uniform(1.3, 1.6))
    put(0.0, 0.0, 2.1, 1.5, 1.3)
    for i in range(nberry):
        x, y, z, w = tops[(i * 2 + 3) % len(tops)] if i < len(tops) // 2 + 3 else tops[i % len(tops)]
        a = math.radians(rng.uniform(0, 360))
        rr = w * rng.uniform(0.15, 0.4)
        block(p, x + math.cos(a) * rr, y + math.sin(a) * rr, z - 0.08, 0.5, 0.5, 0.45, berry_cols[i % 2], rng, taper=0.82, yaw_deg=25, jit=0.0, tint=1.0)
    return p


def build_berry_a(rng):
    return berry_bush(rng, BERRY_BUSH, BERRY_RED, 16)


def build_berry_b(rng):
    return berry_bush(rng, [BERRY_BUSH[2], BERRY_BUSH[0], BERRY_BUSH[1]], BERRY_BLUE, 14)


def bramble(rng, canes, berries):
    """Tangle of arching thorny canes: each cane rises, bends over and droops; thorns at the joints, flat leaf blocks, blackberries."""
    p = Part()
    ao = ao_ground(0.2, 1.4)
    leaves = []
    ends = []
    for i in range(canes):
        az = math.radians(360 / canes * i + rng.uniform(-18, 18))
        ca, sa = math.cos(az), math.sin(az)
        up = rng.uniform(2.4, 3.4)
        reach = rng.uniform(3.4, 4.4)
        pts = [Vector((ca * 0.3, sa * 0.3, 0.0)), Vector((ca * (0.6 + reach * 0.25), sa * (0.6 + reach * 0.25), up * 0.7)),
               Vector((ca * (0.6 + reach * 0.62), sa * (0.6 + reach * 0.62), up)), Vector((ca * (0.6 + reach), sa * (0.6 + reach), up * rng.uniform(0.35, 0.55)))]
        rs = [0.2, 0.17, 0.14, 0.1]
        for j in range(3):
            seg(p, pts[j], pts[j + 1], rs[j], rs[j + 1], CANE if (i + j) % 2 else CANE_DARK, caps=(j == 2), ph=0.2 + j, ao=ao if j == 0 else None)
            m = (pts[j] + pts[j + 1]) / 2
            side = Vector((-sa, ca, 0))
            sgn = 1 if (i + j) % 2 else -1
            spike(p, m + side * sgn * 0.1, side * sgn + Vector((0, 0, -0.3)), 0.34, 0.09, THORN)
        leaves += [(pts[1], az), (pts[2], az), ((pts[2] + pts[3]) / 2, az)]
        ends.append((pts[3], az))
    for k, (c, az) in enumerate(leaves):
        for m in range(2):
            a = az + math.radians(rng.uniform(-70, 70) + 100 * m)
            obox(p, c + Vector((math.cos(a) * 0.5, math.sin(a) * 0.5, 0.05 + 0.06 * m)), (0.8, 0.55, 0.12), Matrix.Rotation(a, 3, "Z"), BRAMBLE_LEAF[(k + m) % 2], tint=rng.uniform(0.92, 1.08), taper=0.7)
    for k in range(berries):
        c, az = ends[k % len(ends)] if k < len(ends) else leaves[(k * 2) % len(leaves)]
        sgn = 1 if k % 2 else -1
        side = Vector((-math.sin(az), math.cos(az), 0)) * sgn
        block(p, c.x + side.x * 0.35, c.y + side.y * 0.35, c.z - 0.6 if k < len(ends) else c.z - 0.7, 0.72, 0.72, 0.66, BLACKBERRY, rng, taper=0.82, yaw_deg=25, jit=0.0, tint=1.0)
    return p


def build_bramble_a(rng):
    return bramble(rng, 6, 12)


def build_bramble_b(rng):
    return bramble(rng, 5, 8)


# ------------------------------------------------------------------ flowers
def bell(p, cx, cy, ztop, w, h, cols, yaw=0.0):
    """Hanging bell: narrow top, wide open bottom (closed four-sided frustum)."""
    top = rect(cx, cy, ztop, w * 0.22, w * 0.22, yaw)
    bot = rect(cx, cy, ztop - h, w / 2, w / 2, yaw)
    p.solid(top, bot, cols, tint=1.0)


def build_bluebell(rng):
    """Three arching stems; five separate chunky blue bells hang one after another from the bent upper part of each, plus long basal leaves."""
    p = Part()
    blades(p, rng, [(30, 1.9, 20), (36, 1.7, 110), (28, 1.8, 200), (34, 1.6, 290)], "#3A8A28", "#7DBE48", 1.9, 0.14, 0.12, 0.05)
    for sx, sy, az in ((-0.55, 0.25, 200), (0.55, -0.25, 20), (0.1, 0.65, 100)):
        a = math.radians(az)
        dx, dy = math.cos(a), math.sin(a)
        pts = [Vector((sx, sy, 0)), Vector((sx + dx * 0.1, sy + dy * 0.1, 1.3)), Vector((sx + dx * 0.55, sy + dy * 0.55, 2.0)), Vector((sx + dx * 1.25, sy + dy * 1.25, 1.75))]
        for j in range(3):
            seg(p, pts[j], pts[j + 1], 0.07, 0.05, STEM, caps=(j == 2))
        side = Vector((-dy, dx, 0))
        for k in range(5):
            t = (k + 0.4) / 5.0
            q = pts[1] + (pts[2] - pts[1]) * min(1.0, t * 2.0) if t < 0.5 else pts[2] + (pts[3] - pts[2]) * ((t - 0.5) * 2.0)
            off = side * (0.2 if k % 2 == 0 else -0.2)
            bell(p, q.x + off.x, q.y + off.y, q.z - 0.04, 0.5, 0.52, BELL_BLUE if k % 2 == 0 else ("#5870DC", "#7A92F4", "#4058B4"), yaw=math.radians(20 * k + az))
    return p


def build_buttercup(rng):
    p = Part()
    for sx, sy, h, az in ((-0.55, 0.15, 1.1, 200), (0.4, -0.3, 0.85, 20), (0.35, 0.55, 0.7, 100)):
        bloom(p, rng, sx, sy, h, 5, PETAL_YELLOW, ("#5C9A2E", "#78BC40", "#427A24"), 0.06, 0.5, wscale=0.9, lean=(math.cos(math.radians(az)) * 0.1, math.sin(math.radians(az)) * 0.1))
    leaf_on(p, (-0.55, 0.15), -50, (0.08, 0.16, 0.3), STEM, rng)
    leaf_on(p, (0.4, -0.3), 55, (0.08, 0.15, 0.27), STEM, rng)
    leaf_on(p, (0.35, 0.55), 50, (0.08, 0.14, 0.25), STEM, rng, dy=0.1)
    return p


def build_daisy(rng):
    p = Part()
    for sx, sy, h, lx in ((-0.6, 0.1, 1.2, -0.08), (0.45, -0.3, 0.95, 0.07), (0.1, 0.6, 0.7, 0.0)):
        bloom(p, rng, sx, sy, h, 7, PETAL_WHITE, CENTRE_YELLOW, 0.05, 0.52, wscale=0.6, lean=(lx, 0.0))
    leaf_on(p, (-0.6, 0.1), -52, (0.07, 0.14, 0.28), STEM, rng)
    leaf_on(p, (0.45, -0.3), 52, (0.07, 0.14, 0.26), STEM, rng)
    leaf_on(p, (0.1, 0.6), 48, (0.07, 0.12, 0.22), STEM, rng)
    return p


def poppy_head(p, rng, x, y, h, lean, petals=5, tilt=38.0, size=0.7):
    """Cupped bloom: stem, then four or five broad red petals rising outwards like a bowl around a dark seed-head and a ring of stamens."""
    top = Vector((x + lean[0], y + lean[1], h))
    seg(p, (x, y, 0), top, 0.07, 0.06, STEM, caps=True)
    t = math.radians(tilt)
    for i in range(petals):
        a = 2 * math.pi * i / petals + 0.3
        rad = Vector((math.cos(a), math.sin(a), 0))
        zdir = rad * math.sin(t) + Vector((0, 0, math.cos(t)))
        xdir = Vector((-math.sin(a), math.cos(a), 0))
        ydir = zdir.cross(xdir).normalized()
        rot = Matrix((xdir, ydir, zdir)).transposed()
        base = top + rad * 0.1
        obox(p, base + zdir * size / 2, (size * 0.42, 0.04, size / 2), rot, PETAL_RED, tint=rng.uniform(0.94, 1.06), taper=0.92)
    block(p, top.x, top.y, h - 0.02, 0.34, 0.34, 0.3, ("#2A2420", "#403830", "#1A1612"), rng, taper=0.8, yaw_deg=15, jit=0.0, tint=1.0)


def build_poppy(rng):
    p = Part()
    poppy_head(p, rng, -0.7, 0.1, 1.9, (-0.08, 0.0), 5, 38, 0.72)
    poppy_head(p, rng, 0.55, -0.35, 1.4, (0.07, 0.04), 4, 34, 0.66)
    poppy_head(p, rng, 0.05, 0.6, 1.0, (0.0, -0.06), 5, 42, 0.6)
    leaf_on(p, (-0.7, 0.1), -55, (0.1, 0.18, 0.32), STEM, rng)
    leaf_on(p, (0.55, -0.35), 55, (0.1, 0.17, 0.28), STEM, rng)
    return p


def build_sunflower(rng):
    """Tall sunflower: thick stem, a disc tilted 60 degrees to face the front (-Y), centred inside a closed ring of twelve petals, two broad leaves."""
    p = Part()
    tilt = math.radians(60)
    n = Vector((0.0, -math.sin(tilt), math.cos(tilt)))
    u = Vector((1, 0, 0))
    v = n.cross(u).normalized()
    C = Vector((0.0, 0.5, 6.4))
    seg(p, (0, 0, 0), (0.0, 0.1, 3.2), 0.32, 0.27, STEM)
    seg(p, (0.0, 0.1, 3.2), C + n * 0.12, 0.27, 0.22, STEM, caps=True)

    def pt(a, r, hh):
        return C + (u * math.cos(a) + v * math.sin(a)) * r + n * hh
    m, hw = 12, math.pi / 12
    for i in range(m):
        a = 2 * math.pi * i / m
        bot = [pt(a - hw, 0.7, 0.0), pt(a + hw, 0.7, 0.0), pt(a + hw * 0.55, 1.85, 0.0), pt(a - hw * 0.55, 1.85, 0.0)]
        top = [pt(a - hw, 0.7, 0.12), pt(a + hw, 0.7, 0.12), pt(a + hw * 0.55, 1.85, 0.08), pt(a - hw * 0.55, 1.85, 0.08)]
        p.solid(bot, top, PETAL_YELLOW if i % 2 == 0 else ("#E8B21F", "#FFD83A", "#B98A1C"), hint=C + n * 0.05 + (u * math.cos(a) + v * math.sin(a)) * 1.2, tint=rng.uniform(0.96, 1.04))
    dbot = [pt(2 * math.pi * k / 10, 0.95, 0.0) for k in range(10)]
    dtop = [pt(2 * math.pi * k / 10, 0.85, 0.32) for k in range(10)]
    p.solid(dbot, dtop, DISK_BROWN, hint=C + n * 0.15, tint=1.0)
    for zc, sgn in ((1.7, 1), (2.9, -1)):
        obox(p, (sgn * 0.85, 0.0, zc), (1.0, 0.5, 0.1), Matrix.Rotation(math.radians(-sgn * 28), 3, "Y"), ("#3F8A2B", "#56A032", "#2C6A22"), taper=0.7)
    return p


def build_foxglove(rng):
    """Basal leaf rosette and one tall stem whose upper part carries eleven pink-purple bells, big ones low, small ones at the tip."""
    p = Part()
    blades(p, rng, [(48, 1.5, 15), (52, 1.5, 85), (46, 1.6, 155), (50, 1.4, 225), (54, 1.5, 300)], "#2F7A2A", "#5CA040", 1.5, 0.3, 0.22, 0.06)
    seg(p, (0, 0, 0), (0.0, 0.0, 3.4), 0.1, 0.09, STEM)
    seg(p, (0, 0, 3.4), (0.05, 0.0, 6.4), 0.09, 0.05, STEM, caps=True)
    for k in range(11):
        t = k / 10
        z = 2.5 + 3.7 * t
        a = math.radians(137 * k)
        r = 0.22 + 0.05 * (1 - t)
        w = 0.5 - 0.22 * t
        bell(p, math.cos(a) * r, math.sin(a) * r, z + 0.28, w, 0.55 - 0.2 * t, FOX_PINK if k % 2 == 0 else ("#B8509A", "#D26EB4", "#92387A"), yaw=a)
    return p


def build_lavender(rng):
    """Upright grey-green clump: eighteen thin stems, each tipped by a long violet spike of three stacked blocks."""
    p = Part()
    ao = ao_ground(0.2, 1.0)
    n = 18
    for i in range(n):
        az = math.radians(137.5 * i)
        r = 0.75 * math.sqrt((i + 0.5) / n)
        b = Vector((math.cos(az) * r * 0.5, math.sin(az) * r * 0.5, 0.0))
        el = math.radians(6 + 20 * r / 0.75 + rng.uniform(-3, 3))
        L = rng.uniform(2.6, 3.4)
        d = dirv(az, el)
        seg(p, b, b + d * L * 0.7, 0.05, 0.04, LAVENDER_STEM, ph=0.4)
        s0 = b + d * L * 0.7
        for j, (off, sr, sl) in enumerate(((0.0, 0.13, 0.36), (0.3, 0.12, 0.36), (0.6, 0.08, 0.3))):
            a0 = s0 + d * off
            if j < 2:
                p.solid(tri_ring(a0, d, sr, 0.2 + j), tri_ring(a0 + d * sl, d, sr * 0.92, 0.2 + j), LAVENDER_SPIKE, caps=True, tint=rng.uniform(0.96, 1.06))
            else:
                spike(p, a0, d, sl, sr, LAVENDER_SPIKE, tint=rng.uniform(0.96, 1.06))
    return p


def wildmix(rng, spots, tufts):
    p = Part()
    pals = [(PETAL_WHITE, CENTRE_YELLOW), (PETAL_PINK, CENTRE_YELLOW), (PETAL_BLUE, CENTRE_YELLOW), (PETAL_YELLOW, ("#C77A1A", "#E49A30", "#9A5A12")), (PETAL_PURPLE_SOFT, CENTRE_YELLOW)]
    for k, (x, y, h, n) in enumerate(spots):
        pet, cen = pals[k % len(pals)]
        bloom(p, rng, x, y, h, n, pet, cen, 0.07, 0.8, wscale=0.8, lean=(rng.uniform(-0.1, 0.1), rng.uniform(-0.1, 0.1)))
        if k % 2 == 0:
            leaf_on(p, (x, y), rng.choice((-50, 50)), (0.09, 0.16, 0.3), STEM, rng)
    blades(p, rng, tufts, "#4A8A2E", "#9CCB4C", 1.6, 0.14, 0.12, 0.05)
    return p


def build_wildmix_a(rng):
    spots = [(-3.4, -2.6, 1.3, 5), (-1.2, 2.8, 1.7, 6), (2.2, -3.0, 1.2, 5), (3.8, 1.6, 1.5, 5), (0.2, -0.4, 1.8, 6), (-4.2, 2.0, 1.1, 5),
             (-1.6, -1.4, 1.4, 5), (1.6, 0.9, 1.2, 6), (4.0, -1.4, 1.0, 5)]
    tufts = [(30, 1.5, 40, -2.2, 0.4), (-28, 1.3, 150, 1.6, 3.4), (34, 1.4, 260, 3.0, -1.2), (26, 1.2, 330, -1.6, -3.6), (-30, 1.6, 100, 0.8, 0.6)]
    return wildmix(rng, spots, tufts)


def build_wildmix_b(rng):
    spots = [(-2.6, 1.4, 1.2, 6), (1.2, 3.2, 1.6, 5), (3.0, -1.4, 1.3, 5), (-0.6, -2.8, 1.7, 6), (2.0, 0.4, 1.0, 5), (-4.0, -1.6, 1.4, 5),
             (-1.0, 0.0, 1.5, 6), (3.6, 2.8, 1.1, 5), (-3.2, 3.2, 1.0, 5)]
    tufts = [(32, 1.4, 70, 0.2, 0.6), (-26, 1.6, 190, -3.2, 3.0), (30, 1.2, 310, 3.8, 2.4), (28, 1.5, 20, -1.0, -4.0), (-32, 1.3, 240, 1.4, -2.0)]
    return wildmix(rng, spots, tufts)


# ------------------------------------------------------------------ ground plants
def frond(p, rng, base, az, L, lift, cols, leaflets):
    """Arching rachis (two prisms) with paired pointed leaflets on both sides, shrinking towards the tip."""
    a = math.radians(az)
    ca, sa = math.cos(a), math.sin(a)
    P0 = Vector(base)
    P1 = P0 + Vector((ca * L * 0.42, sa * L * 0.42, lift))
    P2 = P1 + Vector((ca * L * 0.5, sa * L * 0.5, lift * 0.25 - L * 0.12))
    seg(p, P0, P1, 0.15, 0.11, cols[0], caps=False)
    seg(p, P1, P2, 0.11, 0.06, cols[0], caps=True)
    side = Vector((-sa, ca, 0))
    for k in range(leaflets):
        t = (k + 0.5) / leaflets
        q = P0 + (P1 - P0) * min(1.0, t * 2.0) if t < 0.5 else P1 + (P2 - P1) * ((t - 0.5) * 2.0)
        fwd = ((P1 - P0) if t < 0.5 else (P2 - P1)).normalized()
        ln = L * 0.34 * (1.0 - 0.7 * t)
        for sgn in (-1, 1):
            tip = q + side * sgn * ln + fwd * ln * 0.45 + Vector((0, 0, -0.12 * ln))
            wv = ln * 0.75
            A, B = q - fwd * wv * 0.5, q + fwd * wv * 0.5
            T = q + Vector((0, 0, 0.07))
            p.solid([A, B, T + Vector((0, 0, 0.02))], tip, cols[(k + (sgn > 0)) % len(cols)], apex=True, caps=True, tint=rng.uniform(0.94, 1.06))


def build_fern_a(rng):
    """Upright fern: eight arching fronds with eight paired leaflets, dark green."""
    p = Part()
    for i in range(8):
        az = 360 / 8 * i + rng.uniform(-10, 10)
        r = 0.25
        frond(p, rng, (math.cos(math.radians(az)) * r, math.sin(math.radians(az)) * r, 0.0), az, rng.uniform(3.4, 4.4), rng.uniform(1.5, 2.2), FERN, 8)
    return p


def build_fern_b(rng):
    """Lower, wider fern: seven flatter fronds in lighter green."""
    p = Part()
    for i in range(7):
        az = 360 / 7 * i + 12 + rng.uniform(-10, 10)
        frond(p, rng, (math.cos(math.radians(az)) * 0.3, math.sin(math.radians(az)) * 0.3, 0.0), az, rng.uniform(3.2, 4.0), rng.uniform(0.6, 1.1), FERN_LIGHT, 7)
    return p


def build_tall_grass(rng):
    p = Part()
    specs = []
    for i in range(24):
        phi = 360 / 24 * i + rng.uniform(-9, 9)
        r = rng.uniform(0.0, 0.8)
        a = math.radians(phi)
        specs.append((rng.uniform(5, 24), rng.uniform(4.0, 6.8), phi, math.cos(a) * r, math.sin(a) * r))
    blades(p, rng, specs, "#4A8A26", "#B4D45A", 6.8, 0.24, 0.16, 0.06)
    return p


def build_clover(rng):
    """Low patch of ten clover leaves (three diamond leaflets on a short stem) and three small white flower heads."""
    p = Part()
    ao = ao_ground(0.2, 0.5)
    spots = [(-2.8, 1.4), (-0.6, 2.8), (1.8, 2.2), (3.0, 0.2), (2.2, -2.2), (-0.2, -2.8), (-2.6, -1.8), (-0.4, 0.2), (1.0, -0.6), (-1.6, -0.4)]
    for k, (x, y) in enumerate(spots):
        h = 0.5 + 0.12 * (k % 3)
        seg(p, (x, y, 0), (x, y, h), 0.06, 0.05, STEM)
        for j in range(3):
            a = math.radians(120 * j + 37 * k)
            lx, ly = x + math.cos(a) * 0.42, y + math.sin(a) * 0.42
            pad_slab(p, lx, ly, h - 0.02, 0.4, 0.07, CLOVER[(k + j) % 2], n=4, yaw=a, ao=ao, tint=rng.uniform(0.94, 1.06))
    for k, (x, y) in enumerate(((-1.4, 1.4), (0.8, -1.8), (2.4, 2.0))):
        hh = 0.95 + 0.12 * k
        seg(p, (x, y, 0), (x, y, hh), 0.05, 0.04, STEM)
        block(p, x, y, hh - 0.04, 0.52, 0.52, 0.4, PETAL_WHITE, rng, taper=0.7, yaw_deg=25, jit=0.0, tint=1.0)
    return p


def build_moss_patch(rng):
    """Low lumpy moss pads: seven overlapping rounded mounds in three greens, never above 0.9 studs."""
    p = Part()
    spots = [(0, 0, 3.2, 2.8, 0.85), (-3.0, 1.4, 2.2, 1.9, 0.6), (2.6, 2.0, 2.0, 1.7, 0.65), (3.0, -1.6, 2.4, 2.0, 0.6), (-2.2, -2.4, 2.0, 1.7, 0.55), (0.6, -3.4, 1.5, 1.3, 0.5), (-0.4, 3.4, 1.5, 1.2, 0.5)]
    for k, (x, y, sx, sy, sz) in enumerate(spots):
        pts = []
        for j in range(8):
            a = 2 * math.pi * j / 8 + rng.uniform(-0.12, 0.12)
            pts.append(Vector((x + math.cos(a) * sx * rng.uniform(0.9, 1.05), y + math.sin(a) * sy * rng.uniform(0.9, 1.05), 0.0)))
        for j in range(5):
            a = 2 * math.pi * j / 5 + rng.uniform(0.1, 0.6)
            pts.append(Vector((x + math.cos(a) * sx * 0.5, y + math.sin(a) * sy * 0.5, sz * rng.uniform(0.9, 1.0))))
        hull_part(p, pts, MOSS[k % 3], rng, ao=None, noise=0.05)
    return p


def litter(rng, pal, n, extent, twigs):
    """Scatter of flat leaf diamonds (slightly different heights, so no two faces share a plane) and a few twigs."""
    p = Part()
    for k in range(n):
        a = rng.uniform(0, 2 * math.pi)
        r = extent * math.sqrt(rng.uniform(0.02, 1.0))
        x, y = math.cos(a) * r, math.sin(a) * r * 0.9
        yaw = rng.uniform(0, math.pi)
        l, w = rng.uniform(0.75, 1.15), rng.uniform(0.45, 0.65)
        top = ring(x, y, 0.05 + 0.008 * k, l, w, 4, yaw)
        bot = ring(x, y, 0.0, l, w, 4, yaw)
        p.solid(bot, top, pal[k % 3], tint=rng.uniform(0.92, 1.08))
    for k in range(twigs):
        a = rng.uniform(0, 2 * math.pi)
        r = extent * rng.uniform(0.2, 0.85)
        yaw = rng.uniform(0, math.pi)
        x, y = math.cos(a) * r, math.sin(a) * r
        c, s = math.cos(yaw), math.sin(yaw)
        ln = rng.uniform(1.0, 1.6)
        top = rect(x, y, 0.2, ln / 2, 0.06, yaw)
        bot = rect(x, y, 0.0, ln / 2, 0.09, yaw)
        p.solid(bot, top, CANE_DARK, tint=1.0)
    return p


def build_litter_a(rng):
    return litter(rng, LITTER_BROWN, 20, 3.8, 2)


def build_litter_b(rng):
    return litter(rng, LITTER_AUTUMN, 20, 3.8, 1)


def build_reeds(rng):
    p = Part()
    specs = []
    for i in range(16):
        phi = 360 / 16 * i + rng.uniform(-10, 10)
        r = rng.uniform(0.2, 1.4)
        a = math.radians(phi)
        specs.append((rng.uniform(3, 14), rng.uniform(5.2, 8.0), phi, math.cos(a) * r, math.sin(a) * r))
    blades(p, rng, specs, "#4A8628", "#A8C84E", 8.0, 0.16, 0.11, 0.05)
    for k, (x, y, ang) in enumerate(((0.3, 0.2, 100), (-0.9, -0.6, 230), (1.0, -0.8, 330))):
        a = math.radians(ang)
        top = Vector((x + math.cos(a) * 0.35, y + math.sin(a) * 0.35, 6.9 + 0.4 * k))
        seg(p, (x, y, 0), top, 0.07, 0.05, STEM, caps=True)
        p.solid(rect(top.x, top.y, top.z, 0.12, 0.12, a), rect(top.x, top.y, top.z + 0.9, 0.2, 0.2, a), REED_PLUME, tint=1.0)
        p.solid(rect(top.x, top.y, top.z + 0.9, 0.2, 0.2, a), Vector((top.x, top.y, top.z + 1.3)), REED_PLUME, apex=True, caps=False, tint=1.0)
    return p


def build_cattails(rng):
    """Six straight stems with dark brown sausage heads and thin pointed tips, framed by long blade leaves."""
    p = Part()
    blades(p, rng, [(14, 5.0, 20, 0.2, -0.4), (16, 5.6, 140, -0.4, 0.3), (12, 5.2, 250, 0.3, 0.4), (18, 4.6, 80, 0.5, 0.2)], "#3F7E2A", "#8CBC48", 5.6, 0.22, 0.15, 0.05)
    for k, (x, y, h, lean) in enumerate(((0, 0, 7.6, 0.2), (-0.8, 0.4, 6.8, -0.3), (0.8, 0.3, 6.2, 0.3), (-0.3, -0.8, 7.0, -0.1), (0.6, -0.7, 5.6, 0.2), (-1.2, -0.3, 5.0, -0.2))):
        top = Vector((x + lean, y, h))
        seg(p, (x, y, 0), top, 0.1, 0.07, STEM, caps=True)
        hz = top.z - 1.6
        c0 = Vector((x + lean * (hz / h), y, hz))
        p.solid(rect(c0.x, c0.y, c0.z, 0.2, 0.2, 0.3), rect(top.x, top.y, top.z - 0.02, 0.26, 0.26, 0.3), CATTAIL, tint=1.0)
        p.solid(rect(top.x, top.y, top.z - 0.02, 0.26, 0.26, 0.3), Vector((top.x, top.y, top.z + 0.5)), CATTAIL, apex=True, caps=False, tint=1.05)
    return p


def build_lily_pads(rng):
    """Seven flat green pads of eight sides floating at z 0..0.14 and two white-pink lotus flowers sitting on the biggest pads."""
    p = Part()
    pads = [(0.0, 0.0, 2.2), (-3.4, 2.2, 1.6), (3.2, 2.6, 1.7), (3.6, -2.6, 1.5), (-2.8, -2.8, 1.8), (0.4, 4.0, 1.2), (-0.2, -4.6, 1.2)]
    for k, (x, y, r) in enumerate(pads):
        pad_slab(p, x, y, 0.0, r, 0.12, PAD[k % 3], n=8, yaw=rng.uniform(0, 1.0), tint=rng.uniform(0.94, 1.06))
    for k, (x, y, r) in enumerate((pads[0], pads[2])):
        cols = LOTUS
        bloom(p, rng, x + 0.1, y - 0.1, 0.62 - 0.1 * k, 8, cols, ("#E8B21F", "#FFD83A", "#B98A1C"), 0.05, 0.62, wscale=0.85)
    return p


# ------------------------------------------------------------------ rocks
def rock_hull(p, rng, cx, cy, sx, sy, sz, cols, n_lo=8, n_hi=5, yaw=0.0, belly=1.0, top=0.5, ao=None):
    """Rounded faceted rock: bottom ring on the ground, a wider belly ring at 55 percent height, a smaller top ring."""
    pts = []
    c, s = math.cos(yaw), math.sin(yaw)

    def put(a, rx, ry, z):
        x, y = math.cos(a) * rx, math.sin(a) * ry
        pts.append(Vector((cx + x * c - y * s, cy + x * s + y * c, z)))
    for j in range(n_lo):
        put(2 * math.pi * j / n_lo + rng.uniform(-0.1, 0.1), sx * rng.uniform(0.88, 1.02) * 0.9, sy * rng.uniform(0.88, 1.02) * 0.9, 0.0)
    for j in range(n_lo):
        put(2 * math.pi * (j + 0.5) / n_lo + rng.uniform(-0.1, 0.1), sx * belly * rng.uniform(0.92, 1.05), sy * belly * rng.uniform(0.92, 1.05), sz * 0.52)
    for j in range(n_hi):
        put(2 * math.pi * j / n_hi + rng.uniform(0.1, 0.5), sx * top * rng.uniform(0.9, 1.05), sy * top * rng.uniform(0.9, 1.05), sz * rng.uniform(0.94, 1.0))
    hull_part(p, pts, cols, rng, ao=ao, noise=0.05)


def build_rock_boulder(rng):
    """Big rounded boulder with moss on its top faces and two small satellites."""
    p = Part()
    ao = ao_ground(0.15, 1.5)
    rock_hull(p, rng, 0.0, 0.0, 4.6, 3.6, 4.6, ROCK_MOSS, 9, 6, yaw=0.3, belly=1.05, top=0.55, ao=ao)
    rock_hull(p, rng, 5.4, -1.4, 1.5, 1.2, 1.5, ROCK_MOSS, 7, 4, yaw=1.0, ao=ao)
    rock_hull(p, rng, -4.4, 2.7, 1.0, 0.85, 1.0, ROCK, 6, 4, yaw=2.0, ao=ao)
    return p


def build_rock_outcrop(rng):
    """Layered outcrop: a wide base slab, a shorter slab shifted on top, a capstone and a leaning block beside it."""
    p = Part()
    ao = ao_ground(0.15, 1.5)
    rock_hull(p, rng, 0.0, 0.0, 6.0, 3.6, 2.0, ROCK_WARM, 9, 6, yaw=0.15, belly=1.0, top=0.95, ao=ao)
    rock_hull(p, rng, -0.8, 0.2, 4.2, 2.6, 2.6, ROCK_WARM, 8, 5, yaw=0.4, belly=1.0, top=0.9, ao=ao)
    rock_hull(p, rng, -1.2, 0.0, 2.4, 1.8, 3.3, ROCK_WARM, 7, 4, yaw=0.9, belly=1.0, top=0.8, ao=ao)
    rock_hull(p, rng, 3.9, -1.6, 1.4, 1.1, 1.8, ROCK_WARM, 6, 4, yaw=1.3, ao=ao)
    return p


def build_rock_standing(rng):
    """Standing stone: tall slightly leaning faceted pillar with a rubble ring at its foot."""
    p = Part()
    ao = ao_ground(0.2, 2.5)
    pts = []
    for j in range(7):
        a = 2 * math.pi * j / 7 + rng.uniform(-0.1, 0.1)
        pts.append(Vector((math.cos(a) * 2.1 * rng.uniform(0.9, 1.05), math.sin(a) * 1.5 * rng.uniform(0.9, 1.05), 0.0)))
    for j in range(7):
        a = 2 * math.pi * (j + 0.5) / 7 + rng.uniform(-0.1, 0.1)
        pts.append(Vector((math.cos(a) * 1.9 + 0.25, math.sin(a) * 1.35, 4.2)))
    for j in range(5):
        a = 2 * math.pi * j / 5 + rng.uniform(0.1, 0.5)
        pts.append(Vector((math.cos(a) * 1.0 + 0.8, math.sin(a) * 0.8, 9.0 * rng.uniform(0.96, 1.0))))
    hull_part(p, pts, ROCK_COOL, rng, ao=ao, noise=0.05)
    rock_hull(p, rng, 2.9, -1.2, 1.2, 1.0, 0.9, ROCK_COOL, 6, 4, yaw=0.7, ao=ao)
    rock_hull(p, rng, -2.8, 1.6, 1.0, 0.9, 0.8, ROCK_COOL, 6, 4, yaw=1.6, ao=ao)
    rock_hull(p, rng, 0.6, 2.9, 0.9, 0.7, 0.6, ROCK, 6, 4, yaw=0.2, ao=ao)
    return p


STEPS = [(-5.0, 0.4, 1.7, 1.4, 0.7), (-1.7, -0.7, 1.6, 1.3, 0.62), (1.8, 0.5, 1.7, 1.4, 0.68), (5.2, -0.3, 1.5, 1.25, 0.6)]


def build_rock_stepping(rng):
    """Four flat stepping stones along a gentle curve, walkable (0.6 to 0.7 studs high)."""
    p = Part()
    for k, (x, y, sx, sy, sz) in enumerate(STEPS):
        pts = []
        for j in range(8):
            a = 2 * math.pi * j / 8 + rng.uniform(-0.08, 0.08)
            pts.append(Vector((x + math.cos(a) * sx * rng.uniform(0.92, 1.03), y + math.sin(a) * sy * rng.uniform(0.92, 1.03), 0.0)))
        for j in range(6):
            a = 2 * math.pi * (j + 0.5) / 6 + rng.uniform(-0.1, 0.1)
            pts.append(Vector((x + math.cos(a) * sx * 0.82, y + math.sin(a) * sy * 0.82, sz * rng.uniform(0.96, 1.0))))
        hull_part(p, pts, ROCK_WARM, rng, ao=None, noise=0.05)
    return p


# ------------------------------------------------------------------ table
def veg(**k):
    k.setdefault("realms", ["human"])
    return dict(cat="vegetation", **k)


def rock(**k):
    k.setdefault("realms", ["human"])
    return dict(cat="rock", **k)


def tree_col(hw, th):
    return ("Hull", "trunk", [round(2 * hw, 2), round(2 * hw, 2), th], [0, 0, round(th / 2, 2)])


ASSETS = {
    "env-toy-birch-a": veg(fn=build_birch_a, seed=201, tris=1000, collision=tree_col(1.1, 18.0), collision_note=trunk_note([2.2, 2.2, 18.0], "the root flare, branch stub and crown"),
        summary="Toy birch A: tall slim birch with a white trunk, dark horizontal bark marks and a narrow stepped crown of yellow-green blocks, about 28 studs tall.",
        tags=["toy", "tree", "birch", "white", "broadleaf", "blocky", "forest", "human"], ground="grass, forest edge, human lands", slope=25, spacing=8, with_=["env-toy-fern-a", "env-toy-bluebell-a"], density=[1, 4]),
    "env-toy-birch-b": veg(fn=build_birch_b, seed=202, tris=1000, collision=tree_col(1.0, 12.0), collision_note=trunk_note([2.0, 2.0, 12.0], "the root flare, branch stubs and crown"),
        summary="Toy birch B: medium birch with a leaning white marked trunk, two side branches and a broad off-centre crown of yellow-green blocks, about 19 studs tall.",
        tags=["toy", "tree", "birch", "white", "broadleaf", "blocky", "forest", "human"], ground="grass, forest edge, human lands", slope=25, spacing=8, with_=["env-toy-birch-a", "env-toy-hazel-a"], density=[1, 3]),
    "env-toy-birch-small-a": veg(fn=build_birch_small, seed=203, tris=600, collision=tree_col(0.7, 6.0), collision_note=trunk_note([1.4, 1.4, 6.0], "the small crown"),
        summary="Toy birch small A: young birch sapling with a thin white marked trunk and a small three-layer crown, about 11 studs tall.",
        tags=["toy", "tree", "birch", "sapling", "small", "white", "blocky", "forest", "human"], ground="grass, forest floor, human lands", slope=25, spacing=4, with_=["env-toy-fern-b", "env-toy-grass-tuft-a"], density=[2, 6]),
    "env-toy-willow-a": veg(fn=build_willow, seed=204, tris=1000, collision=tree_col(2.3, 9.0), collision_note=trunk_note([4.6, 4.6, 9.0], "the root flare, branch stub, crown and hanging strands"),
        summary="Toy willow A: weeping willow with a thick short trunk, a low domed crown and a curtain of hanging yellow-green strands reaching nearly to the ground, about 21 studs wide and 19 tall.",
        tags=["toy", "tree", "willow", "weeping", "water", "blocky", "human"], ground="river bank, pond edge, wet meadow", slope=15, spacing=14, with_=["env-toy-reeds-a", "env-toy-cattails-a", "env-toy-lily-pads-a"], density=[0, 1]),
    "env-toy-fruit-tree-a": veg(fn=build_fruit_tree, seed=205, tris=1000, collision=tree_col(1.5, 6.0), collision_note=trunk_note([3.0, 3.0, 6.0], "the root flare, branch stub, crown and fruit"),
        summary="Toy fruit tree A: round-crowned orchard tree on a short trunk with sixteen red and orange fruit cubes on its crown, about 14 studs wide and 13 tall.",
        tags=["toy", "tree", "fruit", "orchard", "apple", "red", "blocky", "human", "farm"], ground="grass, orchards, village edges", slope=15, spacing=9, with_=["env-toy-wildmix-a", "env-toy-grass-tuft-a"], density=[0, 2]),
    "env-toy-hazel-a": veg(fn=build_hazel_a, seed=206, tris=500, collision=None,
        summary="Toy hazel A: seven arching brown stems from one root with broad light-green leaf blocks and nine yellow catkins hanging below, about 8 studs tall.",
        tags=["toy", "shrub", "bush", "hazel", "catkins", "green", "blocky", "human"], ground="grass, hedgerow, forest edge", slope=30, spacing=4, with_=["env-toy-birch-b", "env-toy-fern-a"], density=[1, 3]),
    "env-toy-hazel-b": veg(fn=build_hazel_b, seed=207, tris=500, collision=None,
        summary="Toy hazel B: eight arching stems with yellow-olive autumn leaf blocks and seven brown hazelnuts, about 8 studs tall.",
        tags=["toy", "shrub", "bush", "hazel", "nuts", "autumn", "blocky", "human"], ground="grass, hedgerow, forest edge", slope=30, spacing=4, with_=["env-toy-hazel-a", "env-toy-leaf-litter-b"], density=[1, 3]),
    "env-toy-holly-a": veg(fn=build_holly_a, seed=208, tris=700, collision=None,
        summary="Toy holly A: dense dark-green conical bush of stacked leaf blocks with pointed leaf spikes on its outer blocks and thirteen red berries, about 7.8 x 7 studs and 7 tall.",
        tags=["toy", "shrub", "bush", "holly", "red", "berries", "spiky", "blocky", "human"], ground="grass, forest edge, village gardens", slope=30, spacing=3, with_=["env-toy-fern-b", "env-toy-hazel-a"], density=[1, 3]),
    "env-toy-holly-b": veg(fn=build_holly_b, seed=209, tris=700, collision=None,
        summary="Toy holly B: lower rounder holly with lighter variegated leaf blocks, pointed spikes and eighteen red berries, about 6.7 x 6.9 studs and 5.4 tall.",
        tags=["toy", "shrub", "bush", "holly", "red", "berries", "spiky", "blocky", "human"], ground="grass, forest edge, village gardens", slope=30, spacing=3, with_=["env-toy-holly-a"], density=[1, 3]),
    "env-toy-berry-bush-a": veg(fn=build_berry_a, seed=210, tris=500, collision=None,
        summary="Toy berry bush A: round bright-green stepped bush of 14 blocks with sixteen red berry cubes, about 6 x 6 x 3.5 studs.",
        tags=["toy", "shrub", "bush", "berries", "red", "blocky", "human", "forage"], ground="grass, forest edge, village gardens", slope=30, spacing=3, with_=["env-toy-hazel-a", "env-toy-wildmix-a"], density=[1, 3]),
    "env-toy-berry-bush-b": veg(fn=build_berry_b, seed=211, tris=500, collision=None,
        summary="Toy berry bush B: round bright-green stepped bush of 14 blocks with fourteen blue-violet berry cubes, about 6 x 6 x 3.5 studs.",
        tags=["toy", "shrub", "bush", "berries", "blue", "blocky", "human", "forage"], ground="grass, forest edge, village gardens", slope=30, spacing=3, with_=["env-toy-berry-bush-a", "env-toy-fern-b"], density=[1, 3]),
    "env-toy-bramble-a": veg(fn=build_bramble_a, seed=212, tris=900, collision=None,
        summary="Toy bramble A: tangle of six arching thorny red-brown canes with flat green leaves and twelve large dark blackberries, about 8 studs wide and 3.5 tall.",
        tags=["toy", "shrub", "bramble", "thorns", "blackberry", "blocky", "human"], ground="grass, hedgerow, ruin edges", slope=30, spacing=4, with_=["env-toy-hazel-a", "env-toy-rock-boulder-a"], density=[1, 3]),
    "env-toy-bramble-b": veg(fn=build_bramble_b, seed=213, tris=900, collision=None,
        summary="Toy bramble B: smaller tangle of five arching thorny canes with flat green leaves and eight large blackberries, about 8.7 x 10 studs and 3.5 tall.",
        tags=["toy", "shrub", "bramble", "thorns", "blackberry", "blocky", "human"], ground="grass, hedgerow, ruin edges", slope=30, spacing=4, with_=["env-toy-bramble-a"], density=[1, 3]),
    "env-toy-bluebell-a": veg(fn=build_bluebell, seed=214, tris=400, collision=None,
        summary="Toy bluebell A: three arching stems with five separate blue hanging bells each and four long basal leaves, about 3.6 x 3.2 x 2.1 studs.",
        tags=["toy", "flower", "bluebell", "blue", "bells", "scatter", "human"], ground="forest floor, shaded meadow", slope=25, spacing=1, with_=["env-toy-birch-a", "env-toy-fern-a"], density=[4, 14]),
    "env-toy-buttercup-a": veg(fn=build_buttercup, seed=215, tris=300, collision=None,
        summary="Toy buttercup A: three short stems with open yellow five-petal flowers and three small leaves, about 1.8 studs wide and 1.2 tall.",
        tags=["toy", "flower", "buttercup", "yellow", "scatter", "human", "meadow"], ground="grass, meadow", slope=25, spacing=1, with_=["env-toy-daisy-a", "env-toy-clover-a"], density=[4, 14]),
    "env-toy-daisy-a": veg(fn=build_daisy, seed=216, tris=350, collision=None,
        summary="Toy daisy A: three white seven-petal daisies with yellow centres on slim stems with small leaves, about 2 studs wide and 1.3 tall.",
        tags=["toy", "flower", "daisy", "white", "scatter", "human", "meadow"], ground="grass, meadow, path edges", slope=25, spacing=1, with_=["env-toy-buttercup-a", "env-toy-clover-a"], density=[4, 14]),
    "env-toy-foxglove-a": veg(fn=build_foxglove, seed=217, tris=400, collision=None,
        summary="Toy foxglove A: basal leaf rosette and one tall stem with eleven pink-purple hanging bells, about 3.4 studs wide and 6.4 tall.",
        tags=["toy", "flower", "foxglove", "pink", "purple", "tall", "bells", "scatter", "human"], ground="forest edge, clearings, hedgerow", slope=25, spacing=2, with_=["env-toy-fern-a", "env-toy-hazel-a"], density=[1, 5]),
    "env-toy-lavender-a": veg(fn=build_lavender, seed=218, tris=650, collision=None,
        summary="Toy lavender A: upright grey-green clump of eighteen thin stems tipped by long violet spikes, about 3 studs wide and tall.",
        tags=["toy", "flower", "lavender", "purple", "herb", "scatter", "human", "garden"], ground="dry meadow, village gardens, path edges", slope=30, spacing=1.5, with_=["env-toy-daisy-a", "env-toy-rock-group-a"], density=[2, 8]),
    "env-toy-poppy-a": veg(fn=build_poppy, seed=219, tris=400, collision=None,
        summary="Toy poppy A: three cupped red poppy blooms of four or five petals with dark centres at different heights on thin stems, about 2.6 x 1.9 studs and 2.5 tall.",
        tags=["toy", "flower", "poppy", "red", "scatter", "human", "field"], ground="fields, meadow, path edges", slope=25, spacing=1, with_=["env-toy-wildmix-b", "env-toy-grass-tuft-a"], density=[4, 14]),
    "env-toy-sunflower-a": veg(fn=build_sunflower, seed=220, tris=400, collision=None,
        summary="Toy sunflower A: tall sunflower on a thick stem with a brown disc tilted 60 degrees toward the front, centred in a closed ring of twelve yellow petals, and two broad leaves.",
        tags=["toy", "flower", "sunflower", "yellow", "tall", "scatter", "human", "farm"], ground="fields, village gardens, farmland", slope=15, spacing=2, with_=["env-toy-wildmix-a", "env-toy-fruit-tree-a"], density=[2, 8]),
    "env-toy-wildmix-a": veg(fn=build_wildmix_a, seed=221, tris=800, collision=None,
        summary="Toy wild mix A: patch of nine small mixed flowers (white, pink, blue, yellow, lilac) with leaves and grass blades, about 10 x 8 studs.",
        tags=["toy", "flower", "meadow", "mix", "colourful", "scatter", "human"], ground="grass, meadow", slope=25, spacing=3, with_=["env-toy-grass-tuft-a", "env-toy-daisy-a"], density=[1, 4]),
    "env-toy-wildmix-b": veg(fn=build_wildmix_b, seed=222, tris=800, collision=None,
        summary="Toy wild mix B: second patch of nine small mixed flowers with leaves and grass blades in another layout, about 10 x 8 studs.",
        tags=["toy", "flower", "meadow", "mix", "colourful", "scatter", "human"], ground="grass, meadow", slope=25, spacing=3, with_=["env-toy-wildmix-a", "env-toy-poppy-a"], density=[1, 4]),
    "env-toy-fern-a": veg(fn=build_fern_a, seed=223, tris=800, collision=None,
        summary="Toy fern A: upright dark-green fern of eight arching fronds with paired pointed leaflets, about 8 studs wide and 3 tall.",
        tags=["toy", "fern", "plant", "green", "forest", "scatter", "human"], ground="forest floor, shade", slope=30, spacing=2, with_=["env-toy-birch-a", "env-toy-bluebell-a"], density=[3, 10]),
    "env-toy-fern-b": veg(fn=build_fern_b, seed=224, tris=800, collision=None,
        summary="Toy fern B: lower wider light-green fern of seven flat fronds with paired leaflets, about 8 studs wide and 2 tall.",
        tags=["toy", "fern", "plant", "green", "forest", "scatter", "human"], ground="forest floor, shade, stream banks", slope=30, spacing=2, with_=["env-toy-fern-a", "env-toy-moss-patch-a"], density=[3, 10]),
    "env-toy-tall-grass-a": veg(fn=build_tall_grass, seed=225, tris=500, collision=None,
        summary="Toy tall grass A: dense tuft of 24 tall chunky blades fanned in all directions, dark green at the root to pale green at the tips, about 6 studs high.",
        tags=["toy", "grass", "tall", "tuft", "scatter", "human"], ground="meadow, field edges, water edges", slope=30, spacing=2, with_=["env-toy-wildmix-a", "env-toy-reeds-a"], density=[4, 14]),
    "env-toy-clover-a": veg(fn=build_clover, seed=226, tris=500, collision=None,
        summary="Toy clover A: low patch of ten three-leaflet clover leaves and three small white flower heads, about 7 x 6 studs and 1.2 tall.",
        tags=["toy", "clover", "ground-cover", "white", "scatter", "human", "meadow"], ground="grass, meadow", slope=20, spacing=3, with_=["env-toy-daisy-a", "env-toy-buttercup-a"], density=[2, 8]),
    "env-toy-moss-patch-a": veg(fn=build_moss_patch, seed=227, tris=400, collision=None,
        summary="Toy moss patch A: seven overlapping rounded moss mounds in three greens, about 10 x 9 studs and under one stud high.",
        tags=["toy", "moss", "ground-cover", "green", "scatter", "human", "forest"], ground="forest floor, stones, tree roots", slope=35, spacing=3, with_=["env-toy-fern-b", "env-toy-rock-boulder-a"], density=[1, 6]),
    "env-toy-leaf-litter-a": veg(fn=build_litter_a, seed=228, tris=400, collision=None,
        summary="Toy leaf litter A: scatter of twenty flat brown leaf diamonds and two twigs, about 8 x 7 studs, under 0.3 studs high.",
        tags=["toy", "leaf-litter", "ground-cover", "brown", "scatter", "human", "forest"], ground="forest floor, under trees", slope=35, spacing=3, with_=["env-toy-birch-a", "env-toy-fern-a"], density=[2, 8]),
    "env-toy-leaf-litter-b": veg(fn=build_litter_b, seed=229, tris=400, collision=None,
        summary="Toy leaf litter B: scatter of twenty flat orange, red and yellow autumn leaf diamonds and one twig, about 8 x 7 studs, under 0.3 studs high.",
        tags=["toy", "leaf-litter", "ground-cover", "autumn", "orange", "scatter", "human", "forest"], ground="forest floor, under trees", slope=35, spacing=3, with_=["env-toy-autumn-oak-a", "env-toy-hazel-b"], density=[2, 8]),
    "env-toy-reeds-a": veg(fn=build_reeds, seed=230, tris=500, collision=None,
        summary="Toy reeds A: clump of sixteen tall narrow blades and three stems with brown plumed heads, about 8 studs high.",
        tags=["toy", "reeds", "water", "plant", "tall", "scatter", "human"], ground="river bank, pond edge, wet meadow", slope=15, spacing=2, with_=["env-toy-cattails-a", "env-toy-lily-pads-a", "env-toy-willow-a"], density=[2, 8]),
    "env-toy-cattails-a": veg(fn=build_cattails, seed=231, tris=400, collision=None,
        summary="Toy cattails A: six straight stems with dark brown sausage heads and pointed tips among long blade leaves, about 7.6 studs high.",
        tags=["toy", "cattail", "water", "plant", "tall", "scatter", "human"], ground="pond edge, river bank, wet meadow", slope=15, spacing=2, with_=["env-toy-reeds-a", "env-toy-lily-pads-a"], density=[1, 6]),
    "env-toy-lily-pads-a": veg(fn=build_lily_pads, seed=232, tris=500, collision=None,
        summary="Toy lily pads A: seven flat green eight-sided pads and two white-pink lotus flowers, about 11 x 11 studs, floating on the water surface (z 0).",
        tags=["toy", "lily", "pads", "water", "plant", "flower", "scatter", "human"], ground="shallow water, ponds", slope=0, spacing=3, with_=["env-toy-reeds-a", "env-toy-cattails-a"], density=[1, 4]),
    "env-toy-rock-boulder-a": rock(fn=build_rock_boulder, seed=233, tris=400, collision=("Hull", "rock", [9.4, 7.4, 4.6], [0, 0, 2.3]),
        summary="Toy rock boulder A: big rounded boulder with a mossy green top and two small satellite rocks, about 11.8 x 7.5 x 4.5 studs.",
        tags=["toy", "rock", "boulder", "mossy", "grey", "faceted", "human"], ground="grass, forest floor, meadow", slope=35, spacing=6, with_=["env-toy-moss-patch-a", "env-toy-fern-b"], density=[0, 3]),
    "env-toy-rock-outcrop-a": rock(fn=build_rock_outcrop, seed=234, tris=400, collision=("Hull", "rock", [10.81, 6.84, 3.18], [-0.05, -0.02, 1.59]),
        summary="Toy rock outcrop A: layered warm-grey outcrop of two stacked slabs, about 12 x 7 x 3.3 studs.",
        tags=["toy", "rock", "outcrop", "slab", "grey", "faceted", "human"], ground="grass, hillside, river bank", slope=40, spacing=6, with_=["env-toy-bramble-a", "env-toy-grass-tuft-a"], density=[0, 2]),
    "env-toy-rock-standing-a": rock(fn=build_rock_standing, seed=235, tris=400, collision=("Hull", "rock", [4.2, 3.0, 9.0], [0, 0, 4.5]),
        summary="Toy rock standing stone A: tall slightly leaning blue-grey faceted pillar about 9 studs high with a rubble ring at its foot.",
        tags=["toy", "rock", "standing-stone", "menhir", "grey", "faceted", "human"], ground="grass, hilltop, meadow", slope=25, spacing=8, with_=["env-toy-grass-tuft-a", "env-toy-moss-patch-a"], density=[0, 1]),
    "env-toy-rock-stepping-a": rock(fn=build_rock_stepping, seed=236, tris=400,
        collision=[("Box", f"step {k + 1}", [round(2 * sx, 2), round(2 * sy, 2), sz], [x, y, round(sz / 2, 2)]) for k, (x, y, sx, sy, sz) in enumerate(STEPS)],
        collision_note="four Box proxies, one per stepping stone (about 0.6 to 0.7 studs high, walkable); the gaps between the stones are not collidable",
        summary="Toy rock stepping stones A: four flat warm-grey stepping stones along a gentle curve, about 12 x 3 x 0.7 studs, walkable.",
        tags=["toy", "rock", "stepping-stones", "path", "water", "flat", "human"], ground="stream, pond edge, wet meadow", slope=10, spacing=3, with_=["env-toy-reeds-a", "env-toy-cattails-a"], density=None),
}

for _cfg in ASSETS.values():
    _cfg.setdefault("collision_note", None)
    _cfg.setdefault("review_text", "Four-view renders (coloured with the vertex colours) reviewed in a Claude acceptance review, 2026-12-28; owner review pending.")


apply_records(ASSETS)


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
