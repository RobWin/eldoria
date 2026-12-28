"""Toy vegetation, batch B (dwarf realm): replacements of the old env-veg-* mountain pines, alpine willows, frost birch, heathers, alpine flowers, snow grass, lichen and pine litter.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_veg_dwarf.py -- [--only id,id] [--list] [--sidecars-only]
  node tools/assets.mjs prepare <id>
  docs/TOY-VEGETATION-REPLACEMENTS.md says which old id maps to which new one.

Same technique as toy_veg_human.py (flat vertex colours, studs, ground pivot, front -Y, one mesh per asset, deterministic seeds).
Pines are red-brown trunks with flat dark-green bough pads on arms; the willows are low creeping stems with silver catkins; the
birch is the white marked birch in frost-green leaves. Snow variants reuse the seed of their plain twin (pines and willows are the same shapes; the snow birch only has the identical trunk, its crown is built with the white caps) and add white caps on the leaf blocks.
Look target only (nothing traced or copied): the dwarf "Natur" row of the private race sheet.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403
from toy_nature import broadleaf, trunk_note  # noqa: E402
from toy_nature_races import SNOW, STEM, bloom, dirv, leaf_on, tri_ring  # noqa: E402
from toy_veg_human import BIRCH, BIRCH_MARK, bark_marks, blades, frond, seg, spike  # noqa: E402,F401

GENERATOR = "tools/gen/toy_veg_dwarf.py"
REALMS = ["dwarf"]

# ------------------------------------------------------------------ palette
PINE_BARK = ("#8A4A2E", "#A5603C", "#6A3A24")
PINE_NEEDLE = [("#2B5E3A", "#3F7A4A", "#1F4A2C"), ("#244F34", "#356A44", "#1A3C28"), ("#33683F", "#478556", "#254E30")]
WILLOW_ALP = [("#7E9E5E", "#9ABE72", "#617C46"), ("#6E9055", "#8AAE68", "#54703E"), ("#8DAA68", "#A8C47E", "#6E8850")]
WILLOW_STEM = ("#7A624A", "#92785C", "#5C4A38")
CATKIN_SILVER = ("#DAD7A2", "#F0EDBE", "#ABA878")
FROST_LEAF = [("#8FB8A0", "#AACFB8", "#6F9A84"), ("#7FAA94", "#9AC4AC", "#608A74"), ("#A6C9A4", "#BEDDBA", "#82A682")]
HEATH_BASE = [("#4A7A5A", "#6A9C78", "#386048"), ("#3F6E50", "#5C8E6C", "#305A40")]
HEATH_A = [("#B07AC8", "#D0A0E4", "#8A58A2"), ("#C09AD4", "#E0C0F0", "#9A74B0")]
HEATH_B = [("#8F8AD0", "#B2AEEA", "#6C68AA"), ("#A59CD8", "#C8C0F0", "#8078B4")]
CUSHION = [("#3E8A4A", "#58A85E", "#2E6E3A"), ("#4A9650", "#66B46A", "#38783E"), ("#347C42", "#4C9A58", "#286636")]
CUSHION_FLOWER = ("#E0679A", "#F58BB8", "#B84A78")
EDEL_PETAL = ("#F0EEE2", "#FAF9F1", "#C9C7B8")
EDEL_BRACT = ("#D7D8C9", "#E8E9DC", "#AEB09F")
EDEL_CENTRE = ("#C9B84A", "#E0D060", "#9C8E34")
EDEL_LEAF = ("#8CA088", "#A8BCA2", "#6A7E68")
GENTIAN_BLUE = [("#2A3FB8", "#4A62E0", "#1E2E8C"), ("#3348C4", "#566EEC", "#243594")]
GENTIAN_THROAT = ("#1B2470", "#2A3590", "#121850")
GENTIAN_LEAF = ("#2F7A3A", "#48A04C", "#22602C")
FERN_FROST = [("#4E9A86", "#6CBAA2", "#387A68"), ("#5AA890", "#78C8AE", "#42826E")]
LICHEN_GREY = ("#A3AE8C", "#BEC8A6", "#7F8A6C")
LICHEN_PALE = ("#B9BFA2", "#D2D8BC", "#92987C")
LICHEN_YELLOW = ("#D4A83A", "#EAC558", "#A8822A")
LICHEN_ORANGE = ("#D2793A", "#EA9852", "#A85A28")
NEEDLE_BROWN = [("#9A5A2C", "#B8743E", "#744420"), ("#8A4E26", "#A66636", "#683C1E"), ("#B0743A", "#C98E50", "#865828")]
CONE = ("#6A4228", "#84583A", "#4A2E1C")
CONE_RING = ("#7C5232", "#986846", "#58381F")


# ------------------------------------------------------------------ helpers
def snow_cap(p, rng, x, y, ztop, w, d, th=0.55, f=0.82):
    """White snow cap sitting on the top of a leaf block (its lower 0.2 studs overlap the block, so it never floats)."""
    block(p, x, y, ztop - 0.2, w * f, d * f, th + 0.2, SNOW, rng, taper=0.78, yaw_deg=6, jit=0.04, tint=1.0)


def pad(p, rng, x, y, z0, w, h, cols, snow, tint=None, ao=None, f=0.82):
    """Leaf pad (block); returns nothing. With snow a white cap on its top."""
    block(p, x, y, z0, w, w * rng.uniform(0.92, 1.05), h, cols, rng, taper=0.9, yaw_deg=8, jit=0.06, ao=ao, tint=tint if tint is not None else rng.uniform(0.92, 1.06))
    if snow:
        snow_cap(p, rng, x, y, z0 + h, w, w, f=f)


# ------------------------------------------------------------------ pines
def pine(rng, snow, trunk_h, hw, tiers, top, stubs=()):
    """Mountain pine: square facet trunk, tiers of flat bough pads each on its own arm, a central pad per tier, a top pad."""
    p = Part()
    ao = ao_ground(0.25, trunk_h * 0.2)
    facet_trunk(p, 0.0, trunk_h, hw * 1.25, hw * 0.85, 0.0, 0.0, math.radians(8), PINE_BARK, rng, ao, 0.12)
    k = 0
    for (z0, h, rr, n, w, ph) in tiers:
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-8, 8))
            r = rr * rng.uniform(0.95, 1.05)
            x, y = math.cos(a) * r, math.sin(a) * r
            seg(p, (0, 0, z0 + h * 0.4), (x, y, z0 + h * 0.5), 0.42, 0.34, PINE_BARK, n=4, ph=0.4)
            pad(p, rng, x, y, z0 + rng.uniform(-0.15, 0.2), w, h * rng.uniform(0.92, 1.08), PINE_NEEDLE[k % 3], snow)
            k += 1
        pad(p, rng, 0.0, 0.0, z0, w * 0.95, h, PINE_NEEDLE[k % 3], False)
        k += 1
    for (sz, az, ln, tw) in stubs:                                   # short lower branches with a needle tuft at the end
        a = math.radians(az)
        e = Vector((math.cos(a) * ln, math.sin(a) * ln, sz + 0.5))
        seg(p, (0, 0, sz), e, 0.36, 0.26, PINE_BARK, n=4, ph=0.2, caps=True)
        pad(p, rng, e.x, e.y, e.z - 0.5, tw, 1.5, PINE_NEEDLE[k % 3], snow, f=0.8)
        k += 1
    tz, tw, th = top
    pad(p, rng, 0.0, 0.0, tz, tw, th, PINE_NEEDLE[0], snow, f=0.8)
    return p


def build_pine_a(rng, snow=False):
    """Wide low mountain pine: four tiers of flat bough pads on a short red-brown trunk, about 21 wide and 23 tall."""
    return pine(rng, snow, 22.6, 1.1, [(6.0, 2.6, 7.0, 6, 7.0, 10), (9.8, 2.6, 6.0, 6, 6.4, 40), (13.6, 2.4, 4.6, 5, 5.4, 15), (17.2, 2.4, 3.0, 4, 4.2, 55)],
                (20.6, 3.4, 2.8))


def build_pine_a_snow(rng):
    return build_pine_a(rng, True)


def build_pine_b(rng, snow=False):
    """Tall slim mountain pine: bare lower trunk and a narrow crown of five tiers of small pads, about 12 wide and 32 tall."""
    return pine(rng, snow, 31.6, 1.0, [(10.0, 2.4, 3.6, 5, 4.4, 12), (13.8, 2.4, 3.6, 5, 4.4, 40), (17.6, 2.4, 3.2, 5, 4.0, 20), (21.4, 2.4, 2.8, 4, 3.8, 50), (25.2, 2.4, 2.2, 4, 3.4, 15)],
                (29.0, 3.2, 3.0))


def build_pine_b_snow(rng):
    return build_pine_b(rng, True)


# ------------------------------------------------------------------ alpine willow
def willow(rng, stems, reach, hmax, snow, catkins):
    """Dwarf alpine willow: curved woody stems creep out and arch from one root, small leaf clumps with gaps on the outer parts, big silver-yellow catkins standing on the stems."""
    p = Part()
    ao = ao_ground(0.2, 2.4)
    clumps, cats = [], []
    for i in range(stems):
        az = math.radians(360 / stems * i + rng.uniform(-10, 10))
        ca, sa = math.cos(az), math.sin(az)
        rr = reach * rng.uniform(0.9, 1.05)
        side = Vector((-sa, ca, 0)) * rng.uniform(-0.5, 0.5)
        pts = [Vector((ca * 0.3, sa * 0.3, 0.25)), Vector((ca * rr * 0.35, sa * rr * 0.35, hmax * 0.55)) + side * 0.6,
               Vector((ca * rr * 0.7, sa * rr * 0.7, hmax * 0.85)) + side, Vector((ca * rr, sa * rr, hmax * rng.uniform(0.45, 0.6))) + side * 0.8]
        rs = [0.42, 0.36, 0.3, 0.2]
        for j in range(3):
            seg(p, pts[j], pts[j + 1], rs[j], rs[j + 1], WILLOW_STEM, n=4, ph=0.3 + j, caps=(j == 2), ao=ao if j == 0 else None)
        clumps += [pts[2], pts[3]] + ([pts[1]] if i % 2 else [])
        cats += [pts[1], pts[2]]
    block(p, 0.0, 0.0, 0.0, 2.2, 2.2, 1.2, WILLOW_ALP[0], rng, taper=0.85, yaw_deg=10, jit=0.05, ao=ao)
    for k, c in enumerate(clumps):
        w = rng.uniform(1.5, 1.9)
        z0 = max(0.0, c.z - 0.45)
        block(p, c.x, c.y, z0, w, w * rng.uniform(0.9, 1.08), 1.1, WILLOW_ALP[k % 3], rng, taper=0.85, yaw_deg=12, jit=0.05, ao=ao, tint=rng.uniform(0.92, 1.08))
        if snow:
            snow_cap(p, rng, c.x, c.y, z0 + 1.1, w, w, th=0.45, f=0.8)
    for k in range(catkins):                                         # bigger silver-yellow catkins standing on the stems
        c = cats[(k * 3) % len(cats)]
        a = rng.uniform(0, 2 * math.pi)
        x, y = c.x + math.cos(a) * 0.35, c.y + math.sin(a) * 0.35
        block(p, x, y, max(0.0, c.z - 0.15), 0.7, 0.7, 1.9, CATKIN_SILVER, rng, taper=0.6, yaw_deg=20, jit=0.0, tint=1.0)
    return p


def build_willow_a(rng, snow=False):
    return willow(rng, 7, 4.2, 4.0, snow, 10)


def build_willow_a_snow(rng):
    return build_willow_a(rng, True)


def build_willow_b(rng, snow=False):
    return willow(rng, 8, 5.4, 5.2, snow, 12)


def build_willow_b_snow(rng):
    return build_willow_b(rng, True)


# ------------------------------------------------------------------ frost birch
def frost_birch(rng, snow):
    """White marked birch trunk with dark bark bands and a three-layer crown of pale frost-green leaf blocks; the snow variant has white caps on every crown block."""
    hw, trunk_h, flare_h = 0.9, 16.0, 0.7
    p = broadleaf(rng, trunk_h, hw, flare_h, (0.45, 0.38, 0.2), [], bark=(BIRCH, BIRCH), stubs=[(1.3, 0.1, 9.0, 0.3, 0.9, 52)])
    z1 = flare_h - 0.2 * hw / 4
    zm = z1 + (trunk_h - z1) * 0.55
    for i, z in enumerate((1.6, 2.7, 3.9, 5.0, 6.1, 7.2, 2.2, 4.4, 6.6, 8.0)):   # dark bark bands on the lower trunk, below the crown
        rot = Matrix.Rotation(math.radians(6) + math.radians(90) * ((i * 3 + i // 6) % 4), 3, "Z")
        hz = hw - (z - flare_h) * 0.008
        obox(p, Vector((0, 0, z)) + rot @ Vector((hz + 0.09, 0, 0)), (0.12, hz * rng.uniform(0.7, 0.9), rng.uniform(0.3, 0.5)), rot, BIRCH_MARK, tint=rng.uniform(0.95, 1.05))
    layers = [(9.0, 4.4, 4.4, 3.0, 5, 3.8, 10, FROST_LEAF, 0, 0), (12.8, 4.4, 5.0, 3.2, 5, 4.0, 35, (FROST_LEAF[1], FROST_LEAF[2], FROST_LEAF[0]), 0, 0),
              (16.6, 3.6, 3.2, 1.4, 3, 2.8, 60, (FROST_LEAF[2], FROST_LEAF[0], FROST_LEAF[2]), 0, 0)]
    for (z0, h, centre, ring_r, n, w, ph, cols, ox, oy) in layers:
        block(p, ox, oy, z0, centre, centre, h, cols[0], rng, taper=0.97, yaw_deg=3, jit=0.08, tint=rng.uniform(0.94, 1.02))
        if snow:
            snow_cap(p, rng, ox, oy, z0 + h, centre, centre, f=0.7)
        for i in range(n):
            a = math.radians(360 / n * i + ph + rng.uniform(-6, 6))
            rr = ring_r * rng.uniform(0.95, 1.05)
            ww = w * rng.uniform(0.9, 1.1)
            x, y, zz, hh = ox + math.cos(a) * rr, oy + math.sin(a) * rr, z0 + rng.uniform(-0.3, 0.4) * h / 4, h * rng.uniform(0.9, 1.1)
            block(p, x, y, zz, ww, ww * rng.uniform(0.92, 1.05), hh, cols[(i + 1) % 3], rng, taper=0.97, yaw_deg=4, jit=0.08, tint=rng.uniform(0.9, 1.08))
            if snow:
                snow_cap(p, rng, x, y, zz + hh, ww, ww, f=0.78)
    return p


def build_birch(rng):
    return frost_birch(rng, False)


def build_birch_snow(rng):
    return frost_birch(rng, True)


# ------------------------------------------------------------------ heather
def frost_heather(rng, sprigs, lmin, lmax, cols, nbase):
    """Dense low mound: a base of frosted green leaf blocks with white caps and many thin sprigs, each carrying three stacked flower buds."""
    p = Part()
    ao = ao_ground(0.2, 1.0)
    block(p, 0.0, 0.0, 0.0, 2.8, 2.8, 0.9, HEATH_BASE[0], rng, taper=0.85, yaw_deg=15, jit=0.03, ao=ao)
    snow_cap(p, rng, 0.0, 0.0, 0.9, 2.8, 2.8, th=0.3, f=0.6)
    for i in range(nbase):
        a = math.radians(360 / nbase * i + rng.uniform(-10, 10))
        x, y = math.cos(a) * 1.3, math.sin(a) * 1.3
        block(p, x, y, 0.0, 1.9, 1.9, rng.uniform(0.6, 0.85), HEATH_BASE[i % 2], rng, taper=0.85, yaw_deg=15, jit=0.03, ao=ao)
    for i in range(sprigs):
        az = math.radians(137.5 * i)
        r = 1.5 * math.sqrt((i + 0.5) / sprigs)
        b = Vector((math.cos(az) * r * 0.65, math.sin(az) * r * 0.65, 0.4))
        el = math.radians(8 + 34 * r / 1.5 + rng.uniform(-4, 4))
        L = rng.uniform(lmin, lmax)
        d = dirv(az, el)
        seg(p, b, b + d * L * 0.95, 0.09, 0.07, HEATH_BASE[0], n=3, ph=0.4)
        for j in range(3):                                           # three stacked flower buds on the outer half
            s = b + d * L * (0.4 + 0.2 * j)
            p.solid(tri_ring(s, d, 0.2 - 0.02 * j, 0.2 + j), tri_ring(s + d * 0.5, d, 0.18 - 0.02 * j, 0.2 + j), cols[(i + j) % 2], caps=True, tint=rng.uniform(0.95, 1.06))
    return p


def build_heather_a(rng):
    return frost_heather(rng, 22, 1.5, 2.0, HEATH_A, 4)


def build_heather_b(rng):
    return frost_heather(rng, 26, 1.4, 1.8, HEATH_B, 5)


# ------------------------------------------------------------------ alpine flowers and ground plants
def build_cushion(rng):
    """Cushion plant: four overlapping dense green domes studded with eighteen tiny pink flower blocks."""
    p = Part()
    spots = [(0.0, 0.0, 3.0, 2.6, 1.3), (-2.8, 1.2, 2.1, 1.9, 0.95), (2.6, 1.0, 2.2, 1.8, 1.0), (0.4, -2.6, 2.0, 1.6, 0.9)]
    dome = []
    for k, (x, y, sx, sy, sz) in enumerate(spots):
        pts = []
        for j in range(8):
            a = 2 * math.pi * j / 8 + rng.uniform(-0.1, 0.1)
            pts.append(Vector((x + math.cos(a) * sx * rng.uniform(0.92, 1.03), y + math.sin(a) * sy * rng.uniform(0.92, 1.03), 0.0)))
        for j in range(8):
            a = 2 * math.pi * (j + 0.5) / 8 + rng.uniform(-0.1, 0.1)
            pts.append(Vector((x + math.cos(a) * sx * 0.9, y + math.sin(a) * sy * 0.9, sz * 0.5)))
        for j in range(6):
            a = 2 * math.pi * j / 6 + rng.uniform(0.1, 0.5)
            pts.append(Vector((x + math.cos(a) * sx * 0.5, y + math.sin(a) * sy * 0.5, sz * rng.uniform(0.94, 1.0))))
        hull_part(p, pts, CUSHION[k % 3], rng, ao=None, noise=0.05)
        dome.append((x, y, sx, sy, sz))
    placed = []
    for i in range(400):
        x0, y0, sx, sy, sz = dome[i % len(dome)]
        a = rng.uniform(0, 2 * math.pi)
        f = rng.uniform(0.0, 0.42)                                   # inside the flat top ring: the surface height there is sz
        x, y = x0 + math.cos(a) * sx * f, y0 + math.sin(a) * sy * f
        if any(math.hypot(x - qx, y - qy) < 0.72 for qx, qy in placed):   # no overlapping flower tops
            continue
        k = len(placed)
        block(p, x, y, sz - 0.3 + 0.05 * (k % 3), 0.5, 0.5, 0.55, CUSHION_FLOWER, rng, taper=0.8, yaw_deg=30, jit=0.0, tint=1.0)
        placed.append((x, y))
        if len(placed) >= 18:
            break
    assert len(placed) == 18, len(placed)
    return p


def build_edelweiss(rng):
    """Five stems with flat woolly white star flowers (seven petals over six grey bracts, yellow centre), grey-green leaves and a basal tuft."""
    p = Part()
    blades(p, rng, [(30, 1.5, 20, 0.5, 0.3), (34, 1.4, 110, -0.4, 0.5), (28, 1.6, 200, -0.5, -0.4), (32, 1.4, 290, 0.4, -0.5), (36, 1.3, 60, 0.0, 0.0)], "#6E8A68", "#B5C7AE", 1.6, 0.16, 0.12, 0.05)
    stems = [(-1.8, 0.6, 2.4, -0.1), (1.4, -1.4, 1.8, 0.08), (0.8, 1.8, 2.1, 0.0), (-0.4, -1.9, 1.5, 0.0), (2.2, 0.8, 1.2, 0.1)]
    for sx, sy, h, lx in stems:
        bloom(p, rng, sx, sy, h, 7, EDEL_PETAL, EDEL_CENTRE, 0.07, 1.0, wscale=0.8, lean=(lx, 0.0))
        bloom(p, rng, sx, sy, h - 0.2, 6, EDEL_BRACT, EDEL_BRACT, 0.03, 1.45, wscale=0.8, lean=(lx, 0.0))
        leaf_on(p, (sx, sy), -50, (0.1, 0.18, 0.4), EDEL_LEAF, rng)
        leaf_on(p, (sx, sy), 52, (0.1, 0.18, 0.34), EDEL_LEAF, rng, dy=0.1)
    return p


def build_gentian(rng):
    """Four stems with upright deep-blue five-lobed trumpet flowers (dark throat, pointed lobes), one closed bud, paired leaves and a basal tuft."""
    p = Part()
    blades(p, rng, [(34, 1.4, 30, 0.5, 0.2), (30, 1.3, 130, -0.5, 0.4), (36, 1.4, 215, -0.4, -0.5), (32, 1.3, 310, 0.5, -0.4)], "#245E2C", "#4C9A44", 1.4, 0.15, 0.11, 0.05)
    stems = [(-1.4, 0.5, 2.5, 0.1), (1.3, -0.9, 2.0, -0.1), (0.6, 1.7, 2.3, 0.0), (-0.8, -1.7, 1.7, 0.1)]
    for k, (sx, sy, h, lx) in enumerate(stems):
        top = Vector((sx + lx, sy, h))
        seg(p, (sx, sy, 0), top - Vector((0, 0, 1.0)), 0.09, 0.08, STEM, n=3, ph=0.3)
        zb = h - 1.05
        cx = sx + lx
        bot = ring(cx, sy, zb, 0.12, 0.12, 5, 0.2)
        rim = ring(cx, sy, h, 0.55, 0.55, 5, 0.2)
        p.solid(bot, rim, (GENTIAN_BLUE[k % 2][0], GENTIAN_THROAT[1], GENTIAN_BLUE[k % 2][2]), caps=True, tint=1.0)
        for q in rim:                                                # a pointed lobe on every rim corner
            out = Vector((q.x - cx, q.y - sy, 0)).normalized()
            spike(p, q - out * 0.1, out * 0.75 + Vector((0, 0, 0.5)), 0.5, 0.17, GENTIAN_BLUE[k % 2], n=3)
        leaf_on(p, (sx, sy), -48, (0.09, 0.15, 0.3), GENTIAN_LEAF, rng)
        leaf_on(p, (sx, sy), 48, (0.09, 0.15, 0.28), GENTIAN_LEAF, rng, dy=0.08)
    bx, by = 2.3, 0.6                                                # closed bud
    seg(p, (bx, by, 0), (bx, by, 1.0), 0.08, 0.07, STEM, n=3)
    p.solid(ring(bx, by, 0.95, 0.12, 0.12, 5), ring(bx, by, 1.55, 0.24, 0.24, 5), GENTIAN_BLUE[1], caps=True)
    p.solid(ring(bx, by, 1.55, 0.24, 0.24, 5), Vector((bx, by, 1.95)), GENTIAN_BLUE[0], apex=True, caps=False)
    return p


def build_frost_fern(rng):
    """Seven arching frost-green fronds with paired leaflets, a thin white frost tip on the end of every frond and a rime tick on its crest."""
    p = Part()
    n = 7
    for i in range(n):
        az = 360 / n * i + rng.uniform(-10, 10)
        a = math.radians(az)
        L = rng.uniform(3.2, 4.0)
        lift = rng.uniform(1.0, 1.5)
        base = (math.cos(a) * 0.3, math.sin(a) * 0.3, 0.06)
        frond(p, rng, base, az, L, lift, FERN_FROST, 7)
        P1 = Vector(base) + Vector((math.cos(a) * L * 0.42, math.sin(a) * L * 0.42, lift))
        P2 = P1 + Vector((math.cos(a) * L * 0.5, math.sin(a) * L * 0.5, lift * 0.25 - L * 0.12))
        d = (P2 - P1).normalized()
        spike(p, P2 - d * 0.1, d, 1.1, 0.15, SNOW, n=3)               # thin frost tip continuing the rachis
        spike(p, P1 - Vector((0, 0, 0.1)), (0, 0, 1), 0.7, 0.12, SNOW, n=3)    # thin rime tick on the crest
    return p


def build_snow_grass(rng, n, hmin, hmax, rad, zmax, w0, w1):
    """Tuft of chunky blades, straw green at the root and snow white at the tips."""
    p = Part()
    specs = []
    for i in range(n):
        phi = 360 / n * i * 1.0 + rng.uniform(-8, 8)
        r = rng.uniform(0.0, rad)
        a = math.radians(phi)
        specs.append((rng.uniform(6, 26), rng.uniform(hmin, hmax), phi, math.cos(a) * r, math.sin(a) * r))
    blades(p, rng, specs, "#8C9A55", "#F3F7FB", zmax, w0, w1, 0.06)
    return p


def build_snow_grass_a(rng):
    return build_snow_grass(rng, 22, 3.4, 5.2, 0.7, 5.2, 0.24, 0.16)


def build_snow_grass_b(rng):
    return build_snow_grass(rng, 24, 2.2, 3.6, 1.6, 3.6, 0.28, 0.19)


def build_lichen(rng):
    """Flat crusty lichen: nine irregular grey-green patches 0.25 to 0.4 studs thick, yellow and orange rosettes on four, and ten small orange fruiting specks."""
    p = Part()
    spots = [(0.0, 0.0, 2.6, 0.36), (-3.4, 1.8, 2.0, 0.28), (3.2, 2.2, 2.2, 0.32), (3.6, -2.2, 1.8, 0.26), (-2.6, -2.6, 2.2, 0.38), (0.2, -4.0, 1.6, 0.3),
             (-4.6, -0.8, 1.4, 0.25), (1.0, 3.8, 1.5, 0.34), (5.0, 0.0, 1.3, 0.27)]
    for k, (x, y, r, h) in enumerate(spots):
        yaw = rng.uniform(0, 1.5)
        cols = (LICHEN_GREY, LICHEN_PALE)[k % 2]
        bot = [Vector((q.x, q.y, 0.0)) for q in ring(x, y, 0.0, r, r * 0.85, 7, yaw, jit=0.25, rng=rng)]
        p.solid(bot, ring(x, y, h, r * 0.88, r * 0.75, 7, yaw, jit=0.15, rng=rng), cols, tint=rng.uniform(0.94, 1.06))
        if k in (0, 2, 4, 7):
            cols2 = LICHEN_YELLOW if k in (0, 4) else LICHEN_ORANGE
            p.solid(ring(x + 0.2, y, h - 0.05, r * 0.55, r * 0.5, 6, yaw + 0.4), ring(x + 0.2, y, h + 0.2, r * 0.45, r * 0.4, 6, yaw + 0.4), cols2, tint=rng.uniform(0.96, 1.05))
    for i in range(10):
        x0, y0, r, h = spots[i % len(spots)]
        a = rng.uniform(0, 2 * math.pi)
        block(p, x0 + math.cos(a) * r * 0.5, y0 + math.sin(a) * r * 0.4, h - 0.08, 0.36, 0.36, 0.26, LICHEN_ORANGE, rng, taper=0.7, yaw_deg=40, jit=0.0, tint=1.0)
    return p


def build_pine_litter(rng):
    """Forest floor under pines: sixteen flat brown needle pairs lying every which way, five small twigs and four tapered pine cones lying on their sides, rounded by rings of scales."""
    p = Part()
    k = 0
    for i in range(16):
        a = rng.uniform(0, 2 * math.pi)
        r = 4.2 * math.sqrt(rng.uniform(0.02, 1.0))
        x, y = math.cos(a) * r, math.sin(a) * r * 0.9
        yaw = rng.uniform(0, math.pi)
        for off in (0.0, 0.16):
            l = rng.uniform(1.3, 2.0)
            c, s = math.cos(yaw + off), math.sin(yaw + off)
            cx, cy = x + c * l / 2, y + s * l / 2
            p.solid(rect(cx, cy, 0.0, l / 2, 0.08, yaw + off), rect(cx, cy, 0.07 + 0.004 * k, l / 2, 0.065, yaw + off), NEEDLE_BROWN[k % 3], tint=rng.uniform(0.92, 1.08))
            k += 1
    for j in range(5):
        a = rng.uniform(0, 2 * math.pi)
        r = 4.0 * rng.uniform(0.2, 0.9)
        yaw = rng.uniform(0, math.pi)
        ln = rng.uniform(1.0, 1.7)
        p.solid(rect(math.cos(a) * r, math.sin(a) * r, 0.0, ln / 2, 0.09, yaw), rect(math.cos(a) * r, math.sin(a) * r, 0.2, ln / 2, 0.06, yaw), PINE_BARK, tint=1.0)
    prof = [0.2, 0.42, 0.38, 0.52, 0.46, 0.42, 0.26, 0.1]   # ring radii along the cone: zigzag = rings of scales
    for (x, y, yaw) in ((1.0, 0.8, 0.5), (-2.6, -1.4, 2.0), (2.8, -2.4, 1.2), (-1.2, 2.6, 2.7)):
        ax = Vector((math.cos(yaw), math.sin(yaw), 0))
        c0 = Vector((x, y, 0.5)) - ax * 0.8
        rings = [tri_ring(c0 + ax * (1.6 * i / (len(prof) - 1)), ax, r, 0.3 * (i % 2), 6) for i, r in enumerate(prof)]
        mid = Vector((x, y, 0.5))
        for i in range(len(prof) - 2):
            p.solid(rings[i], rings[i + 1], CONE if i % 2 == 0 else CONE_RING, hint=mid, caps=False, tint=1.0)
        p.solid(rings[-2], c0 + ax * 1.7, CONE, hint=mid, apex=True, caps=False, tint=1.0)
        p.poly(rings[0], CONE[2], mid)
    return p


# ------------------------------------------------------------------ table
def veg(**k):
    k.setdefault("realms", ["dwarf"])
    return dict(cat="vegetation", **k)


def tree_col(hw, th):
    return ("Hull", "trunk", [round(2 * hw, 2), round(2 * hw, 2), th], [0, 0, round(th / 2, 2)])


P = "env-toy-dwarf-"
ASSETS = {
    P + "mountain-pine-a": veg(fn=build_pine_a, seed=301, tris=800, collision=tree_col(1.5, 22.6), collision_note=trunk_note([3.0, 3.0, 22.6], "the bough pads and their arms"),
        summary="Toy dwarf mountain pine A: wide low pine with a red-brown trunk and four tiers of flat dark-green bough pads on arms, about 21 studs wide and 23 tall.",
        tags=["toy", "tree", "pine", "conifer", "mountain", "wide", "blocky", "dwarf"], ground="mountain slope, highland foothills, dwarf lands", slope=40, spacing=10, with_=["env-toy-dwarf-mountain-pine-b", "env-toy-dwarf-heather-a"], density=[0, 2]),
    P + "mountain-pine-a-snow": veg(fn=build_pine_a_snow, seed=301, tris=1100, collision=tree_col(1.5, 22.6), collision_note=trunk_note([3.0, 3.0, 22.6], "the bough pads, their arms and the snow caps"),
        summary="Toy dwarf mountain pine A, snow: the wide low pine with a white snow cap on every outer bough pad and on the top, about 21 studs wide and 24 tall.",
        tags=["toy", "tree", "pine", "conifer", "mountain", "snow", "winter", "wide", "blocky", "dwarf"], ground="snow line, high mountain slope, dwarf lands", slope=40, spacing=10, with_=["env-toy-dwarf-snow-spruce-a", "env-toy-dwarf-snow-grass-a"], density=[0, 2]),
    P + "mountain-pine-b": veg(fn=build_pine_b, seed=302, tris=1000, collision=tree_col(1.4, 31.6), collision_note=trunk_note([2.8, 2.8, 31.6], "the bough pads and their arms"),
        summary="Toy dwarf mountain pine B: tall slim pine with a bare lower trunk and a narrow crown of five tiers of small bough pads, about 12 studs wide and 32 tall.",
        tags=["toy", "tree", "pine", "conifer", "mountain", "tall", "slim", "blocky", "dwarf"], ground="mountain slope, rocky ridge, dwarf lands", slope=40, spacing=9, with_=["env-toy-dwarf-mountain-pine-a", "env-toy-dwarf-pine-litter-a"], density=[0, 2]),
    P + "mountain-pine-b-snow": veg(fn=build_pine_b_snow, seed=302, tris=1400, collision=tree_col(1.4, 31.6), collision_note=trunk_note([2.8, 2.8, 31.6], "the bough pads, their arms and the snow caps"),
        summary="Toy dwarf mountain pine B, snow: the tall slim pine with a white snow cap on every outer bough pad and the top, about 12 studs wide and 33 tall.",
        tags=["toy", "tree", "pine", "conifer", "mountain", "snow", "winter", "tall", "slim", "blocky", "dwarf"], ground="snow line, high mountain slope, dwarf lands", slope=40, spacing=9, with_=["env-toy-dwarf-snow-spruce-a", "env-toy-dwarf-frost-birch-a-snow"], density=[0, 2]),
    P + "alpine-willow-a": veg(fn=build_willow_a, seed=303, tris=700, collision=None,
        summary="Toy dwarf alpine willow A: low creeping dwarf willow of seven curved woody stems with small grey-green leaf clumps and ten big silver-yellow catkins, about 10 studs wide and 5 tall.",
        tags=["toy", "shrub", "willow", "alpine", "catkins", "low", "blocky", "dwarf"], ground="alpine meadow, stream bank, mountain slope", slope=35, spacing=4, with_=["env-toy-dwarf-alpine-cushion-a", "env-toy-dwarf-gentian-a"], density=[1, 3]),
    P + "alpine-willow-a-snow": veg(fn=build_willow_a_snow, seed=303, tris=1000, collision=None,
        summary="Toy dwarf alpine willow A, snow: the same low willow with a white snow cap on every leaf clump, about 10 studs wide and 5 tall.",
        tags=["toy", "shrub", "willow", "alpine", "snow", "winter", "low", "blocky", "dwarf"], ground="snow line, mountain slope", slope=35, spacing=4, with_=["env-toy-dwarf-snow-grass-a", "env-toy-dwarf-mountain-pine-a-snow"], density=[1, 3]),
    P + "alpine-willow-b": veg(fn=build_willow_b, seed=304, tris=900, collision=None,
        summary="Toy dwarf alpine willow B: bigger dwarf willow of eight curved woody stems with small grey-green leaf clumps and twelve big silver-yellow catkins, about 12 studs wide and 6 tall.",
        tags=["toy", "shrub", "willow", "alpine", "catkins", "blocky", "dwarf"], ground="alpine meadow, stream bank, mountain slope", slope=35, spacing=5, with_=["env-toy-dwarf-alpine-willow-a", "env-toy-dwarf-edelweiss-a"], density=[1, 3]),
    P + "alpine-willow-b-snow": veg(fn=build_willow_b_snow, seed=304, tris=1300, collision=None,
        summary="Toy dwarf alpine willow B, snow: the bigger willow with a white snow cap on every leaf cluster, about 12 studs wide and 6 tall.",
        tags=["toy", "shrub", "willow", "alpine", "snow", "winter", "blocky", "dwarf"], ground="snow line, mountain slope", slope=35, spacing=5, with_=["env-toy-dwarf-alpine-willow-a-snow", "env-toy-dwarf-snow-grass-b"], density=[1, 3]),
    P + "frost-birch-a": veg(fn=build_birch, seed=305, tris=900, collision=tree_col(0.9, 16.0), collision_note=trunk_note([1.8, 1.8, 16.0], "the root flare, branch stub and crown"),
        summary="Toy dwarf frost birch A: white birch with dark bark bands and a three-layer crown of pale frost-green leaf blocks, about 10 studs wide and 21 tall.",
        tags=["toy", "tree", "birch", "white", "frost", "broadleaf", "blocky", "dwarf"], ground="mountain foothills, cold valley, dwarf lands", slope=30, spacing=8, with_=["env-toy-dwarf-frost-fern-a", "env-toy-dwarf-frost-heather-a"], density=[1, 3]),
    P + "frost-birch-a-snow": veg(fn=build_birch_snow, seed=305, tris=1300, collision=tree_col(0.9, 16.0), collision_note=trunk_note([1.8, 1.8, 16.0], "the root flare, branch stub, crown and snow caps"),
        summary="Toy dwarf frost birch A, snow: the same white birch with a white snow cap on every crown block, about 10 studs wide and 21 tall.",
        tags=["toy", "tree", "birch", "white", "snow", "winter", "broadleaf", "blocky", "dwarf"], ground="snow line, cold valley, dwarf lands", slope=30, spacing=8, with_=["env-toy-dwarf-snow-spruce-a", "env-toy-dwarf-snow-grass-a"], density=[1, 3]),
    P + "frost-heather-a": veg(fn=build_heather_a, seed=306, tris=900, collision=None,
        summary="Toy dwarf frost heather A: dense mound of frosted green leaf blocks with twenty-two thin sprigs, each with three stacked pink-lilac flower buds, about 5 studs wide and 2.3 tall.",
        tags=["toy", "heather", "shrub", "frost", "purple", "lilac", "low", "scatter", "dwarf"], ground="mountain meadow, rocky slope, cold heath", slope=35, spacing=3, with_=["env-toy-dwarf-frost-heather-b", "env-toy-dwarf-lichen-patch-a"], density=[2, 6]),
    P + "frost-heather-b": veg(fn=build_heather_b, seed=307, tris=1000, collision=None,
        summary="Toy dwarf frost heather B: denser mound with twenty-six sprigs of blue-lilac flower buds on a frosted green base, about 5 studs wide and 2.3 tall.",
        tags=["toy", "heather", "shrub", "frost", "blue", "lilac", "low", "scatter", "dwarf"], ground="mountain meadow, rocky slope, cold heath", slope=35, spacing=3, with_=["env-toy-dwarf-frost-heather-a", "env-toy-dwarf-snow-grass-b"], density=[2, 6]),
    P + "alpine-cushion-a": veg(fn=build_cushion, seed=308, tris=500, collision=None,
        summary="Toy dwarf alpine cushion A: four overlapping dense green domes with eighteen tiny pink flower blocks, about 9 studs wide and 1.6 tall.",
        tags=["toy", "alpine", "cushion", "flower", "pink", "ground-cover", "low", "scatter", "dwarf"], ground="scree, rocky slope, alpine meadow", slope=40, spacing=3, with_=["env-toy-dwarf-lichen-patch-a", "env-toy-dwarf-edelweiss-a"], density=[1, 5]),
    P + "edelweiss-a": veg(fn=build_edelweiss, seed=309, tris=1000, collision=None,
        summary="Toy dwarf edelweiss A: five stems with flat woolly white star flowers over grey bracts with yellow centres, grey-green leaves and a basal tuft, about 7 studs wide and 2.6 tall.",
        tags=["toy", "flower", "edelweiss", "alpine", "white", "star", "scatter", "dwarf"], ground="alpine meadow, rocky ledge, high slope", slope=40, spacing=2, with_=["env-toy-dwarf-gentian-a", "env-toy-dwarf-alpine-cushion-a"], density=[2, 8]),
    P + "gentian-a": veg(fn=build_gentian, seed=310, tris=700, collision=None,
        summary="Toy dwarf gentian A: four stems with upright deep-blue five-lobed trumpet flowers, one bud, paired leaves and a basal tuft, about 5 studs wide and 2.8 tall.",
        tags=["toy", "flower", "gentian", "alpine", "blue", "trumpet", "scatter", "dwarf"], ground="alpine meadow, rocky slope", slope=40, spacing=2, with_=["env-toy-dwarf-edelweiss-a", "env-toy-dwarf-alpine-willow-a"], density=[2, 8]),
    P + "frost-fern-a": veg(fn=build_frost_fern, seed=311, tris=900, collision=None,
        summary="Toy dwarf frost fern A: seven arching frost-green fronds with paired leaflets and a thin white frost tip on each frond end and a rime tick on its crest, about 9 studs wide and 2 tall.",
        tags=["toy", "fern", "plant", "frost", "snow", "green", "scatter", "dwarf"], ground="cold forest floor, rocky shade, stream banks", slope=30, spacing=2, with_=["env-toy-dwarf-frost-birch-a", "env-toy-dwarf-pine-litter-a"], density=[2, 8]),
    P + "snow-grass-a": veg(fn=build_snow_grass_a, seed=312, tris=500, collision=None,
        summary="Toy dwarf snow grass A: tall narrow tuft of twenty-two chunky blades, straw green at the root and snow white at the tips, about 5.4 studs wide and 4.9 tall.",
        tags=["toy", "grass", "snow", "winter", "tuft", "tall", "scatter", "dwarf"], ground="snow line, mountain meadow, rocky slope", slope=35, spacing=2, with_=["env-toy-dwarf-snow-grass-b", "env-toy-dwarf-frost-heather-a"], density=[3, 10]),
    P + "snow-grass-b": veg(fn=build_snow_grass_b, seed=313, tris=500, collision=None,
        summary="Toy dwarf snow grass B: wide low tuft of twenty-four chunky blades, straw green at the root and snow white at the tips, about 5.4 studs wide and 3.4 tall.",
        tags=["toy", "grass", "snow", "winter", "tuft", "scatter", "dwarf"], ground="snow line, mountain meadow, rocky slope", slope=35, spacing=2, with_=["env-toy-dwarf-snow-grass-a", "env-toy-dwarf-frost-heather-b"], density=[3, 10]),
    P + "lichen-patch-a": veg(fn=build_lichen, seed=314, tris=600, collision=None,
        summary="Toy dwarf lichen patch A: nine flat grey-green crust patches under 0.5 studs thick with yellow and orange rosettes and ten small orange specks, about 12.5 x 10.8 studs.",
        tags=["toy", "lichen", "ground-cover", "grey", "orange", "flat", "scatter", "dwarf"], ground="rock faces, scree, boulders, rocky slope", slope=45, spacing=3, with_=["env-toy-rock-chunk-a", "env-toy-dwarf-alpine-cushion-a"], density=[1, 6]),
    P + "pine-litter-a": veg(fn=build_pine_litter, seed=315, tris=800, collision=None,
        summary="Toy dwarf pine litter A: forest floor of sixteen flat brown needle pairs, five twigs and four tapered pine cones lying on their sides, rounded by rings of scales, about 8.5 x 7.3 studs and 1 stud high.",
        tags=["toy", "pine-litter", "needles", "cones", "ground-cover", "brown", "scatter", "dwarf", "forest"], ground="forest floor under pines, mountain slope", slope=35, spacing=3, with_=["env-toy-dwarf-mountain-pine-b", "env-toy-dwarf-frost-fern-a"], density=[2, 8]),
}

for _cfg in ASSETS.values():
    _cfg.setdefault("collision_note", None)
    _cfg.setdefault("review_text", "Four-view renders (coloured with the vertex colours) reviewed in a Claude acceptance review, 2026-12-28; owner review pending.")


apply_records(ASSETS)


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
