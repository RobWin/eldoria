"""Toy vegetation, batch C (elf realm): replacements of the old env-veg-* silverleaf and lumen trees, moon willow, glow plants, silver grass and reeds, starflowers and berries.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_veg_elf.py -- [--only id,id] [--list] [--sidecars-only]
  node tools/assets.mjs prepare <id>
  docs/TOY-VEGETATION-REPLACEMENTS.md says which old id maps to which new one.

Same technique as toy_veg_human.py and toy_veg_dwarf.py (flat vertex colours, studs, ground pivot, front -Y, one mesh per asset, deterministic seeds).
Look: silver bark, teal and mint leaves, lilac blossoms, soft gold accents. "Glow-coloured" only means pale mint, cyan or cream colours:
the one white material has no emission, nothing in these assets gives light.
Look target only (nothing traced or copied): the elf "Natur" row of the private race sheet.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403
from toy_nature import broadleaf, trunk_note  # noqa: E402
from toy_nature_races import PETAL_LILAC, STEM, bloom, dirv, leaf_on, tri_ring  # noqa: E402
from toy_veg_human import PETAL_PURPLE_SOFT, blades, crown, frond, pad_slab, seg, spike  # noqa: E402,F401

GENERATOR = "tools/gen/toy_veg_elf.py"
REALMS = ["elf"]

# ------------------------------------------------------------------ palette
SILVER = ("#B4BCC4", "#D2D9DF", "#868E96")
SILVER_D = ("#A3ADB6", "#C2CBD3", "#78828C")
TEAL = [("#2E8F8C", "#4AB3AE", "#1F6E6C"), ("#3AA39A", "#60C8BC", "#2A807A"), ("#27807E", "#3FA29E", "#196260")]
TEAL_LIGHT = [("#47B5A5", "#78DCC6", "#339286"), ("#3AA39A", "#60C8BC", "#2A807A"), ("#52BFAE", "#86E6D2", "#3C9A8C")]
MINT = [("#7ED8B4", "#A6F0D0", "#5CB08E"), ("#6CCDA8", "#92E8C4", "#4EA282"), ("#92E0C0", "#B8F6DC", "#6CB896")]
GOLD = ("#E8C86A", "#F8E294", "#BE9C46")
CREAM = ("#F2E8B0", "#FFF6CC", "#C9BC84")
AMETHYST = ("#8A66B0", "#A688CC", "#654888")
AMETHYST_D = ("#7A58A0", "#9878BE", "#5A3E7C")
BL_PINK = ("#E88AC0", "#F8B0DC", "#BE6896")
BL_CYAN = ("#6FD8E8", "#9CEEF8", "#4AAEC0")
BL_WHITE = ("#F2F0F6", "#FFFFFF", "#CFCBD8")
DARKLEAF = [("#235A5E", "#368086", "#18444A"), ("#2A6A66", "#3E9090", "#1E5052"), ("#1F5662", "#33808C", "#164250")]
BERRY_CYAN = [("#4FD8EA", "#8CF0F8", "#2EA8BC"), ("#62E0F0", "#A0F6FC", "#38B4C8")]
BERRY_VIOLET = [("#9A64E0", "#BE90F6", "#7444B4"), ("#A878EC", "#CAA0FA", "#8052C0")]
STEM_S = ("#6FA6A0", "#8CC4BC", "#4E827C")
STEM_SILVER = ("#A9B6BC", "#C6D2D6", "#7F8C92")
HAZEL_STEM_E = ("#8E9FB4", "#AAB9CC", "#68788C")
BELL_CYAN = ("#58D8EC", "#8CF0FA", "#38AAC0")
BELL_VIOLET = ("#9A72E4", "#BE9CFA", "#7650B8")
PLUME = ("#D4C8E4", "#ECE4F6", "#A89CC0")
GLOW_FERN = [("#58D6B0", "#8CF2CE", "#3AA888"), ("#3CBFA0", "#6EE0BE", "#2A9078")]
GLOW_MOSS = [("#3FA79A", "#62CDBE", "#2C8478"), ("#4CB8A0", "#74DCC0", "#348E7C"), ("#36957F", "#56B89C", "#277062")]
SPORE = ("#B8FFE8", "#E4FFF6", "#8CD8C0")
PAD_M = [("#2A7C7C", "#40A0A0", "#1E6064"), ("#348C86", "#50B0A8", "#266E6A"), ("#2F6C86", "#4890AE", "#22506A")]
LOTUS_M = ("#E9DCF6", "#F8F0FF", "#BFAED0")
STAR_VIOLET = ("#9A74D8", "#BA98F0", "#7852B0")
PETAL_LITTER = [("#F0C4D8", "#FAE0EC", "#C898AE"), ("#E8B4D0", "#F6D4E6", "#BE8CA6"), ("#F6DCE8", "#FFF0F6", "#CDB0BE")]
LEAF_LITTER_M = [("#6CCDA8", "#92E8C4", "#4EA282"), ("#47B5A5", "#78DCC6", "#339286")]
LILY_WHITE = ("#F4F0FA", "#FFFFFF", "#CFC8DC")
LILY_STREAK = ("#B58AD8", "#D2B0F0", "#8C64B0")
STAMEN = ("#E8B82A", "#FFD84A", "#B98C20")


# ------------------------------------------------------------------ helpers
def settle(p, zmin=-0.03):
    """Clamp the few vertices that the block jitter pushed below the ground to z = zmin (ground clearance stays within -0.05)."""
    for pts, _ in p.faces:
        for q in pts:
            if q.z < zmin:
                q.z = zmin
    return p


# ------------------------------------------------------------------ trees
def sparkles(p, rng, made, layers, n):
    """Small cream cubes standing proud on the outer side faces of crown blocks. Each candidate is accepted only if its outer half lies outside every
    other crown block (so the cube is really visible) and it keeps 1.2 studs from the other cubes."""
    boxes = [(x - w / 2 * 1.04, x + w / 2 * 1.04, y - w / 2 * 1.04, y + w / 2 * 1.04, z0 - 0.3, z0 + h + 0.3, k) for k, (x, y, z0, h, w, a) in enumerate(made)]
    for (z0, h, centre, ring_r, nn, w, ph, cols, ox, oy) in layers:
        if centre:
            boxes.append((ox - centre / 2 * 1.04, ox + centre / 2 * 1.04, oy - centre / 2 * 1.04, oy + centre / 2 * 1.04, z0 - 0.3, z0 + h + 0.3, -1))
    placed = []
    for i in range(n):
        for attempt in range(400):
            k = (i * 3 + 1 + attempt) % len(made)
            x, y, z0, h, w, a = made[k]
            dx, dy = (1, 0) if abs(math.cos(a)) >= abs(math.sin(a)) else (0, 1)
            dx, dy = dx * (1 if math.cos(a) >= 0 else -1), dy * (1 if math.sin(a) >= 0 else -1)
            lat = rng.uniform(-0.25, 0.25) * w
            cx, cy = x + dx * w / 2 + (-dy) * lat, y + dy * w / 2 + dx * lat
            cz = z0 + h * rng.uniform(0.3, 0.6)
            probes = [(cx + dx * 0.5 + (-dy) * t, cy + dy * 0.5 + dx * t, cz + u) for t in (-0.55, -0.35, 0.0, 0.35, 0.55) for u in (-0.55, -0.35, 0.0, 0.35, 0.55)]
            if any(bx0 <= px <= bx1 and by0 <= py <= by1 and bz0 <= pz <= bz1 for (px, py, pz) in probes for (bx0, bx1, by0, by1, bz0, bz1, bk) in boxes):
                continue
            if any(math.hypot(cx - qx, cy - qy) < 1.2 and abs(cz - qz) < 1.2 for qx, qy, qz in placed):
                continue
            block(p, cx, cy, cz - 0.35, 0.7, 0.7, 0.7, CREAM, rng, taper=0.85, yaw_deg=0, jit=0.0, tint=1.0)
            placed.append((cx, cy, cz))
            break
        else:
            raise SystemExit(f"no visible spot for sparkle cube {i}")


def silver_tree(rng, trunk_h, hw, flare_h, layers, stubs, nsparkle, bark=(SILVER, SILVER_D)):
    p = broadleaf(rng, trunk_h, hw, flare_h, (hw * 0.6, hw * 0.45, hw * 0.3), [], bark=bark, stubs=stubs)
    made = crown(p, rng, layers)
    sparkles(p, rng, made, layers, nsparkle)
    return p


def build_silverleaf_a(rng):
    """Round-crowned silverleaf tree: pale silver trunk under three stepped layers of teal and mint leaf blocks with a few cream sparkle cubes."""
    T, M, L = TEAL, MINT, TEAL_LIGHT
    return silver_tree(rng, 21.0, 2.0, 2.4, [
        (17.5, 8.0, 16.0, 9.6, 9, 10.2, 10, (T[0], T[1], M[0]), 0, 0), (24.5, 6.4, 13.0, 6.0, 6, 8.4, 30, (M[1], L[0], T[2]), 0, 0),
        (29.8, 5.8, 9.0, 3.0, 4, 5.6, 60, (M[2], M[0], L[2]), 0, 0)],
        [(2.6, 0.2, 7.0, 0.55, 2.0, 50), (-2.5, 0.3, 9.5, 0.5, 1.6, -50)], 10)


def build_silverleaf_b(rng):
    """Slender silverleaf tree: a tall pale silver trunk and a narrow crown of four stacked leaf layers."""
    T, M, L = TEAL, MINT, TEAL_LIGHT
    return silver_tree(rng, 28.0, 1.5, 2.0, [
        (22.0, 6.5, 9.0, 5.4, 7, 6.4, 10, (T[0], M[0], T[1]), 0, 0), (28.0, 6.0, 8.0, 4.4, 6, 5.8, 35, (M[1], L[0], T[2]), 0, 0),
        (33.5, 5.5, 6.4, 3.2, 5, 4.6, 60, (L[1], T[0], M[2]), 0, 0), (38.0, 4.0, 3.8, 1.2, 3, 2.8, 20, (M[0], M[2], L[2]), 0, 0)],
        [(2.0, 0.2, 6.0, 0.45, 1.8, 50), (-1.9, 0.3, 11.0, 0.4, 1.5, -50)], 8)


def build_silver_sapling(rng):
    """Young silverleaf tree: a slim silver trunk, two small leaf layers and a few sparkle cubes."""
    T, M, L = TEAL, MINT, TEAL_LIGHT
    return silver_tree(rng, 6.4, 0.75, 0.8, [
        (5.4, 3.6, 5.2, 2.6, 5, 3.6, 10, (T[1], M[0], L[0]), 0, 0), (8.4, 3.2, 4.2, 1.6, 4, 3.0, 40, (M[1], L[1], T[0]), 0, 0),
        (11.3, 2.0, 2.6, 0.0, 0, 1.8, 20, (M[2], M[0], L[2]), 0, 0)],
        [(1.2, 0.1, 3.0, 0.3, 0.8, 50)], 4)


def build_lumen_blossom(rng):
    """Lumen blossom tree: an amethyst trunk under a wide crown of cyan, pink and white petal blocks."""
    p = broadleaf(rng, 12.0, 1.6, 1.8, (1.0, 0.7, 0.4), [
        (9.5, 4.8, 15.0, 9.0, 8, 8.4, 10, (BL_PINK, BL_CYAN, BL_WHITE), 0, 0), (13.2, 4.2, 12.0, 5.6, 6, 6.8, 30, (BL_CYAN, BL_WHITE, BL_PINK), 0, 0),
        (16.4, 3.0, 7.0, 2.4, 4, 4.4, 60, (BL_WHITE, BL_PINK, BL_CYAN), 0, 0)],
        bark=(AMETHYST, AMETHYST_D), stubs=[(2.2, 0.2, 6.0, 0.5, 1.5, 50)])
    return p


def build_moon_willow(rng):
    """Moon willow: a thick silver trunk, a wide domed crown of mint blocks and two curtains of hanging mint strands that nearly reach the ground."""
    p = broadleaf(rng, 17.0, 2.4, 2.6, (1.5, 1.1, 0.7), [], bark=(SILVER, SILVER_D), lean=0.8, stubs=[(3.4, 0.2, 7.0, 0.7, 2.2, 50)])
    made = crown(p, rng, [(16.0, 6.0, 17.0, 11.0, 10, 10.0, 10, (MINT[0], MINT[1], MINT[2]), 0, 0), (21.0, 4.6, 12.0, 5.6, 6, 7.2, 30, (MINT[1], MINT[2], TEAL_LIGHT[2]), 0, 0)])
    ao = ao_ground(0.25, 3.0)
    ring1 = [m for m in made if m[2] < 18.5]
    k = 0
    for (x, y, z0, h, w, a) in ring1:                                 # outer curtain: three strands under every lower crown block, rooted inside it
        for off in (-0.28, 0.0, 0.28):
            ca, sa = math.cos(a), math.sin(a)
            r = w * (0.42 - 0.08 * abs(off) / 0.28)
            px = x + ca * r - sa * w * off
            py = y + sa * r + ca * w * off
            zb = rng.uniform(1.4, 4.2)
            wd = rng.uniform(0.7, 0.95)
            top = rect(px, py, z0 + h * 0.55, wd / 2, wd / 2 * 0.8, a)
            bot = rect(px, py, zb, wd / 2 * 0.6, wd / 2 * 0.5, a)
            p.solid(top, bot, MINT[k % 3], ao=ao, tint=rng.uniform(0.92, 1.06))
            k += 1
    for (x, y, z0, h, w, a) in [m for m in made if m[2] >= 18.5][:4]:  # inner curtain, shorter, rooted in the upper layer
        px, py = x + math.cos(a) * w * 0.2, y + math.sin(a) * w * 0.2
        zb = rng.uniform(9.0, 11.0)
        top = rect(px, py, z0 + h * 0.3, 0.3, 0.25, a)
        bot = rect(px, py, zb, 0.2, 0.17, a)
        p.solid(top, bot, TEAL_LIGHT[k % 3], ao=ao, tint=rng.uniform(0.92, 1.06))
        k += 1
    return p


def build_lumen_hazel(rng):
    """Lumen hazel: ten arching silver-blue stems with big mint leaf blocks on their upper parts and gold catkins hanging below the leaves."""
    p = Part()
    ao = ao_ground(0.18, 2.4)
    spots = []
    stems = 10
    for i in range(stems):
        az = math.radians(360 / stems * i + rng.uniform(-10, 10))
        base = Vector((math.cos(az) * 0.5, math.sin(az) * 0.5, 0.0))
        h = rng.uniform(8.0, 10.8)
        mid = base + Vector((math.cos(az) * rng.uniform(1.9, 2.6), math.sin(az) * rng.uniform(1.9, 2.6), h * 0.55))
        top = mid + Vector((math.cos(az) * rng.uniform(2.4, 3.2), math.sin(az) * rng.uniform(2.4, 3.2), h * 0.4))
        seg(p, base, mid, 0.4, 0.3, HAZEL_STEM_E, ph=0.2, ao=ao)
        seg(p, mid, top, 0.3, 0.2, HAZEL_STEM_E, caps=True, ph=0.2)
        spots += [(mid, 2.4), (top, 3.0), ((mid + top) / 2, 2.2)]
    for k, (c, w) in enumerate(spots):
        block(p, c.x, c.y, c.z - 0.3 + (k % 3) * 0.15, w, w * rng.uniform(0.9, 1.1), w * 0.6, MINT[k % 3], rng, taper=0.9, yaw_deg=14, jit=0.05, ao=ao, tint=rng.uniform(0.92, 1.08))
    for i in range(12):
        c, w = spots[(i * 2 + 1) % len(spots)]
        a = rng.uniform(0, 2 * math.pi)
        x, y = c.x + math.cos(a) * w * 0.3, c.y + math.sin(a) * w * 0.3
        z0 = c.z + 0.1
        top = rect(x, y, z0, 0.12, 0.12, a)
        bot = rect(x, y, z0 - rng.uniform(1.4, 1.9), 0.09, 0.09, a)
        p.solid(top, bot, GOLD, tint=rng.uniform(0.95, 1.06))
    return p


# ------------------------------------------------------------------ bushes
def starberry(rng, scale, cols_berry, nberry, nouter):
    """Dense round bush of dark teal leaf blocks with glow-coloured berry cubes standing proud on the outer ring, the inner ring and the crown."""
    p = Part()
    ao = ao_ground(0.2, 1.4 * scale)
    tops = []
    k = 0

    def put(x, y, z, w, h):
        nonlocal k
        block(p, x, y, z, w, w * rng.uniform(0.9, 1.1), h, DARKLEAF[k % 3], rng, taper=0.9, yaw_deg=10, jit=0.05, ao=ao, tint=rng.uniform(0.9, 1.08))
        tops.append((x, y, z + h * 0.9, w))
        k += 1
    for i in range(nouter):
        a = math.radians(360 / nouter * i + rng.uniform(-6, 6))
        put(math.cos(a) * 2.5 * scale, math.sin(a) * 2.5 * scale, 0.0, 2.2 * scale, rng.uniform(1.6, 2.1) * scale)
    for i in range(6):
        a = math.radians(60 * i + 20 + rng.uniform(-6, 6))
        put(math.cos(a) * 1.3 * scale, math.sin(a) * 1.3 * scale, (1.3 + 0.07 * i) * scale, 2.2 * scale, rng.uniform(1.8, 2.1) * scale)
    put(0.0, 0.0, 2.85 * scale, 2.0 * scale, 1.7 * scale)
    inner = tops[nouter:nouter + 6]
    for i in range(nberry):                                          # outer ring tops first, then inner ring tops, the last two on the crown block
        if i >= nberry - 2:
            x, y, z, w = tops[-1]
            a = math.radians(180 * (i - (nberry - 2)) + 40)
            rr = w * 0.22
        else:
            x, y, z, w = tops[i] if i < nouter else inner[(i - nouter) % len(inner)]
            a = math.atan2(y, x) + math.radians(rng.uniform(-20, 20))
            rr = w * (0.28 if i < nouter else 0.18)
        block(p, x + math.cos(a) * rr, y + math.sin(a) * rr, z - 0.1 - 0.03 * (i % 5), 0.8, 0.8, 0.6 + 0.1 * (i % 5), cols_berry[i % 2], rng, taper=0.82, yaw_deg=25, jit=0.0, tint=1.0)
    return p


def build_starberry_a(rng):
    return starberry(rng, 1.2, BERRY_CYAN, 14, 8)


def build_starberry_b(rng):
    return starberry(rng, 1.6, BERRY_VIOLET, 17, 9)


# ------------------------------------------------------------------ flowers
def bell_hung(p, cx, cy, ztop, w, h, cols, yaw):
    top = rect(cx, cy, ztop, w * 0.22, w * 0.22, yaw)
    bot = rect(cx, cy, ztop - h, w / 2, w / 2, yaw)
    p.solid(top, bot, cols, tint=1.0)


def build_moonbell(rng):
    """Four arching silver-green stems, each with four hanging glow-coloured cyan or violet bells on short stalks, plus a tuft of basal leaves."""
    p = Part()
    blades(p, rng, [(30, 1.9, 20), (36, 1.7, 110), (28, 1.8, 200), (34, 1.6, 290), (24, 1.5, 60), (30, 1.6, 245)], "#3F8E80", "#9AD8C4", 1.9, 0.14, 0.12, 0.05)
    for n, (sx, sy, az) in enumerate(((-0.6, 0.3, 200), (0.6, -0.3, 20), (0.2, 0.7, 100), (-0.2, -0.7, 290))):
        a = math.radians(az)
        dx, dy = math.cos(a), math.sin(a)
        pts = [Vector((sx, sy, 0)), Vector((sx + dx * 0.15, sy + dy * 0.15, 1.4)), Vector((sx + dx * 1.0, sy + dy * 1.0, 2.2)), Vector((sx + dx * 2.2, sy + dy * 2.2, 1.9))]
        for j in range(3):
            seg(p, pts[j], pts[j + 1], 0.08, 0.06, STEM_S, caps=(j == 2))
        side = Vector((-dy, dx, 0))
        for k in range(4):
            t = (k + 0.5) / 4.0
            q = pts[1] + (pts[2] - pts[1]) * min(1.0, t * 2.0) if t < 0.5 else pts[2] + (pts[3] - pts[2]) * ((t - 0.5) * 2.0)
            off = side * (0.18 if k % 2 == 0 else -0.18)
            top_z = q.z - 0.22
            seg(p, q, (q.x + off.x, q.y + off.y, top_z - 0.05), 0.04, 0.04, STEM_S)      # short stalk from the stem into the bell
            bell_hung(p, q.x + off.x, q.y + off.y, top_z, 0.55, 0.55, BELL_CYAN if (k + n) % 2 == 0 else BELL_VIOLET, math.radians(20 * k + az))
    return p


def trumpet(p, cx, cy, zb, h, rb, rt, n, cols, throat, lobe_len, lobe_r):
    bot = ring(cx, cy, zb, rb, rb, n, 0.2)
    rim = ring(cx, cy, zb + h, rt, rt, n, 0.2)
    p.solid(bot, rim, (cols[0], throat[1], cols[2]), caps=True, tint=1.0)
    for q in rim:
        out = Vector((q.x - cx, q.y - cy, 0)).normalized()
        spike(p, q - out * 0.1, out * 0.8 + Vector((0, 0, 0.5)), lobe_len, lobe_r, cols, n=3)


def build_spirit_lily(rng):
    """Three tall stems each with an upright white six-lobed trumpet lily (gold throat and stamens), two leaves per stem and a basal tuft."""
    p = Part()
    blades(p, rng, [(34, 1.8, 30, 0.5, 0.2), (30, 1.7, 130, -0.5, 0.4), (36, 1.8, 215, -0.4, -0.5), (32, 1.6, 310, 0.5, -0.4)], "#2F7E6E", "#7ACDB0", 1.8, 0.16, 0.12, 0.05)
    for k, (sx, sy, h, lx) in enumerate(((-0.9, 0.3, 4.0, 0.1), (0.9, -0.4, 3.5, -0.1), (0.1, 1.3, 3.0, 0.1))):
        cx = sx + lx
        zb = h - 1.2
        seg(p, (sx, sy, 0), (cx, sy, zb + 0.06), 0.1, 0.09, STEM_S, n=3, ph=0.3)
        trumpet(p, cx, sy, zb, 1.2, 0.14, 0.52, 6, LILY_WHITE, STAMEN, 0.7, 0.2)
        for j in range(3):                                           # stamens standing in the mouth, base sunk below the mouth disc
            aj = math.radians(120 * j + 30 * k)
            spike(p, (cx + math.cos(aj) * 0.2, sy + math.sin(aj) * 0.2, h - 0.12), (math.cos(aj) * 0.2, math.sin(aj) * 0.2, 1.0), 0.55, 0.07, STAMEN, n=3)
        leaf_on(p, (sx, sy), -52, (0.1, 0.2, 0.6), STEM, rng)
        leaf_on(p, (sx, sy), 52, (0.1, 0.2, 0.5), STEM, rng, dy=0.1)
    return p


def build_starflower(rng):
    """Patch of nine stems with eleven-petal daisy-like blooms in white, pink and violet, yellow centres, leaves on every stem and a low leaf tuft."""
    p = Part()
    spots = [(-2.2, 2.4, 1.9, PETAL_WHITE), (0.6, 3.0, 2.2, PETAL_PINK_E), (2.4, 1.4, 1.6, STAR_VIOLET), (1.6, -1.2, 2.0, PETAL_WHITE), (-1.0, -0.2, 1.5, PETAL_PINK_E),
             (-2.6, -1.8, 1.7, STAR_VIOLET), (0.4, -2.8, 1.4, PETAL_WHITE), (2.7, -2.9, 1.8, PETAL_PINK_E), (-0.4, 1.2, 2.3, STAR_VIOLET)]
    for k, (x, y, h, pc) in enumerate(spots):
        bloom(p, rng, x, y, h, 11, pc, CENTRE_YELLOW, 0.07, 0.85, wscale=0.8, lean=(0.1 * (1 if k % 2 else -1), 0.0))
        leaf_on(p, (x, y), -55, (0.1, 0.22, 0.42), STEM, rng)
        leaf_on(p, (x, y), 55, (0.1, 0.22, 0.36), STEM, rng, dy=0.1)
    blades(p, rng, [(40, 0.9, 20, -1.6, 1.0), (40, 0.9, 140, 1.4, 2.2), (40, 0.9, 260, 0.2, -1.6), (40, 0.9, 90, -2.4, -0.4), (40, 0.9, 200, 2.2, -0.8)], "#3F8E80", "#86D0B4", 0.9, 0.2, 0.14, 0.05)
    return p


PETAL_PINK_E = ("#EE8FC4", "#FDB4DC", "#C66C9C")


# ------------------------------------------------------------------ ground plants
def build_glow_fern(rng):
    """Seven arching glow-coloured mint fronds with paired leaflets and a small pale tip on every frond end."""
    p = Part()
    n = 7
    for i in range(n):
        az = 360 / n * i + rng.uniform(-10, 10)
        a = math.radians(az)
        L = rng.uniform(2.4, 2.8)
        lift = rng.uniform(1.0, 1.3)
        base = (math.cos(a) * 0.3, math.sin(a) * 0.3, 0.06)
        frond(p, rng, base, az, L, lift, GLOW_FERN, 7)
        P1 = Vector(base) + Vector((math.cos(a) * L * 0.42, math.sin(a) * L * 0.42, lift))
        P2 = P1 + Vector((math.cos(a) * L * 0.5, math.sin(a) * L * 0.5, lift * 0.25 - L * 0.12))
        d = (P2 - P1).normalized()
        spike(p, P2 - d * 0.1, d, 0.9, 0.14, SPORE, n=3)
    return p


def build_glow_moss(rng):
    """Low lumpy moss pads: eight overlapping teal mounds under 0.6 studs and eleven pale glow-coloured spore cubes standing on them."""
    p = Part()
    spots = [(0, 0, 3.4, 3.0, 0.55), (-3.6, 1.6, 2.4, 2.1, 0.45), (3.2, 2.2, 2.2, 1.9, 0.5), (3.8, -1.8, 2.6, 2.1, 0.45), (-2.6, -2.8, 2.2, 1.9, 0.4),
             (0.6, -3.8, 1.7, 1.4, 0.38), (-0.4, 3.8, 1.7, 1.3, 0.4), (-4.4, -0.8, 1.2, 1.1, 0.35)]
    for k, (x, y, sx, sy, sz) in enumerate(spots):
        pts = []
        for j in range(8):
            a = 2 * math.pi * j / 8 + rng.uniform(-0.12, 0.12)
            pts.append(Vector((x + math.cos(a) * sx * rng.uniform(0.9, 1.05), y + math.sin(a) * sy * rng.uniform(0.9, 1.05), 0.0)))
        for j in range(5):
            a = 2 * math.pi * j / 5 + rng.uniform(0.1, 0.6)
            pts.append(Vector((x + math.cos(a) * sx * 0.5, y + math.sin(a) * sy * 0.5, sz * rng.uniform(0.9, 1.0))))
        hull_part(p, pts, GLOW_MOSS[k % 3], rng, ao=None, noise=0.05)
    placed = []
    for i in range(300):
        x0, y0, sx, sy, sz = spots[i % len(spots)]
        a = rng.uniform(0, 2 * math.pi)
        f = rng.uniform(0.0, 0.3)
        x, y = x0 + math.cos(a) * sx * f, y0 + math.sin(a) * sy * f
        if any(math.hypot(x - qx, y - qy) < 0.8 for qx, qy in placed):
            continue
        block(p, x, y, sz * 0.8 - 0.1, 0.34, 0.34, 0.3, SPORE, rng, taper=0.8, yaw_deg=30, jit=0.0, tint=1.0)
        placed.append((x, y))
        if len(placed) >= 11:
            break
    assert len(placed) == 11, len(placed)
    return p


def build_moon_lily_pads(rng):
    """Seven flat teal eight-sided pads floating at z 0 to 0.12 and two white-lilac moon lilies with gold centres standing on the biggest pads."""
    p = Part()
    pads = [(0.0, 0.0, 2.2), (-3.4, 2.2, 1.6), (3.2, 2.6, 1.7), (3.6, -2.6, 1.5), (-2.8, -2.8, 1.8), (0.4, 4.0, 1.2), (-0.2, -4.6, 1.2)]
    for k, (x, y, r) in enumerate(pads):
        pad_slab(p, x, y, 0.0, r, 0.12, PAD_M[k % 3], n=8, yaw=rng.uniform(0, 1.0), tint=rng.uniform(0.94, 1.06))
    for k, (x, y, r) in enumerate((pads[0], pads[2])):
        bloom(p, rng, x + 0.1, y - 0.1, 0.5 - 0.06 * k, 8, LOTUS_M, GOLD, 0.05, 0.62, wscale=0.85)
    return p


def build_petal_litter(rng):
    """Fallen petals: forty flat pale pink and white petal diamonds, six small mint leaves and two twigs lying under the trees, all under 0.3 studs high (0.28 built)."""
    p = Part()
    n = 0

    def flat(x, y, yaw, l, w, cols):
        nonlocal n
        top = ring(x, y, 0.05 + 0.0045 * n, l, w, 4, yaw)
        bot = ring(x, y, -0.0015 * n, l, w, 4, yaw)
        p.solid(bot, top, cols, tint=rng.uniform(0.94, 1.06))
        n += 1
    for k in range(40):
        a = rng.uniform(0, 2 * math.pi)
        r = (rng.uniform(0.0, 1.4) if k < 10 else 4.4 * math.sqrt(rng.uniform(0.1, 1.0)))     # ten petals fill the middle, the rest scatter outwards
        flat(math.cos(a) * r, math.sin(a) * r * 0.95, rng.uniform(0, math.pi), rng.uniform(0.6, 0.95), rng.uniform(0.4, 0.6), PETAL_LITTER[k % 3])
    for k in range(6):
        a = rng.uniform(0, 2 * math.pi)
        r = 4.2 * math.sqrt(rng.uniform(0.1, 1.0))
        flat(math.cos(a) * r, math.sin(a) * r * 0.9, rng.uniform(0, math.pi), rng.uniform(0.8, 1.1), rng.uniform(0.35, 0.5), LEAF_LITTER_M[k % 2])
    for k in range(2):
        a = rng.uniform(0, 2 * math.pi)
        r = 3.0 * rng.uniform(0.3, 0.9)
        yaw = rng.uniform(0, math.pi)
        x, y = math.cos(a) * r, math.sin(a) * r
        top = rect(x, y, 0.2, 0.7, 0.06, yaw)
        bot = rect(x, y, -0.05 - 0.003 * k, 0.7, 0.09, yaw)
        p.solid(bot, top, STEM_SILVER, tint=1.0)
    return p


# ------------------------------------------------------------------ grass and reeds
def build_silver_grass(rng, n, hmin, hmax, rad, zmax, w0, w1, lean_lo, lean_hi, nspark):
    """Tuft of chunky blades, teal-silver at the root and pale white-silver at the tips, with a few small cream sparkle cubes at blade tips."""
    p = Part()
    specs = []
    for i in range(n):
        phi = 360 / n * i + rng.uniform(-8, 8)
        r = rng.uniform(0.0, rad)
        a = math.radians(phi)
        specs.append((rng.uniform(lean_lo, lean_hi), rng.uniform(hmin, hmax), phi, math.cos(a) * r, math.sin(a) * r))
    blades(p, rng, specs, "#4F8C84", "#EAF4F4", zmax, w0, w1, 0.06)
    for i in range(nspark):                                          # sparkle cube centred on the tip of a blade (the tip pyramid ends inside it)
        th, h, phi, ox, oy = specs[(i * 5 + 2) % len(specs)]
        tip = Vector((ox, oy, 0)) + dirv(math.radians(phi), math.radians(th) * 1.5) * h
        block(p, tip.x, tip.y, tip.z - 0.14, 0.22, 0.22, 0.24, CREAM, rng, taper=0.85, yaw_deg=25, jit=0.0, tint=1.0)
    return p


def build_silver_grass_a(rng):
    return build_silver_grass(rng, 16, 1.8, 2.5, 0.7, 2.5, 0.2, 0.14, 10, 34, 4)


def build_silver_grass_b(rng):
    return build_silver_grass(rng, 18, 4.0, 5.0, 0.5, 5.0, 0.24, 0.16, 8, 24, 5)


def build_silver_reeds(rng):
    """Clump of eighteen tall silver-green strap leaves and four stems with pale lilac plumed heads."""
    p = Part()
    specs = []
    for i in range(18):
        phi = 360 / 18 * i + rng.uniform(-10, 10)
        r = rng.uniform(0.2, 1.6)
        a = math.radians(phi)
        specs.append((rng.uniform(4, 30), rng.uniform(6.4, 9.6), phi, math.cos(a) * r, math.sin(a) * r))
    blades(p, rng, specs, "#4E8C84", "#C8E4DC", 9.6, 0.2, 0.14, 0.05)
    for k, (x, y, ang, hh) in enumerate(((0.3, 0.2, 100, 8.6), (-1.0, -0.6, 230, 7.8), (1.1, -0.8, 330, 7.2), (-0.4, 1.0, 170, 6.6))):
        a = math.radians(ang)
        top = Vector((x + math.cos(a) * 0.5, y + math.sin(a) * 0.5, hh))
        seg(p, (x, y, 0), top, 0.08, 0.06, STEM_SILVER, caps=True)
        p.solid(rect(top.x, top.y, top.z - 0.05, 0.14, 0.14, a), rect(top.x, top.y, top.z + 1.1, 0.26, 0.26, a), PLUME, tint=1.0)
        p.solid(rect(top.x, top.y, top.z + 1.1, 0.26, 0.26, a), Vector((top.x, top.y, top.z + 1.6)), PLUME, apex=True, caps=False, tint=1.0)
    return p


# ------------------------------------------------------------------ table
def veg(**k):
    k.setdefault("realms", ["elf"])
    return dict(cat="vegetation", **k)


def tree_col(width, th):
    return ("Hull", "trunk", [width, width, th], [0, 0, round(th / 2, 2)])


P = "env-toy-elf-"
ASSETS = {
    P + "silverleaf-tree-a": veg(fn=build_silverleaf_a, seed=401, tris=750, collision=tree_col(4.4, 21.0), collision_note=trunk_note([4.4, 4.4, 21.0], "the root flare, roots, branch stubs and crown"),
        summary="Toy elf silverleaf tree A: round-crowned tree with a pale silver trunk and three stepped layers of 22 teal and mint leaf blocks with ten small cream cubes, about 29 studs wide and 36 tall.",
        tags=["toy", "tree", "silverleaf", "silver", "teal", "broadleaf", "round", "blocky", "elf"], ground="grass, forest floor, elf settlements", slope=25, spacing=12, with_=["env-toy-elf-silverleaf-tree-b", "env-toy-elf-silver-grass-a"], density=[0, 2]),
    P + "silverleaf-tree-b": veg(fn=build_silverleaf_b, seed=402, tris=750, collision=tree_col(3.4, 28.0), collision_note=trunk_note([3.4, 3.4, 28.0], "the root flare, roots, branch stubs and crown"),
        summary="Toy elf silverleaf tree B: slender tree with a tall pale silver trunk and a narrow crown of four stacked layers of 25 teal and mint leaf blocks with eight small cream cubes, about 17 studs wide and 43 tall.",
        tags=["toy", "tree", "silverleaf", "silver", "teal", "broadleaf", "tall", "slender", "blocky", "elf"], ground="grass, forest floor, elf settlements", slope=25, spacing=10, with_=["env-toy-elf-silverleaf-tree-a", "env-toy-elf-silver-reeds-a"], density=[0, 2]),
    P + "silver-sapling-a": veg(fn=build_silver_sapling, seed=403, tris=500, collision=tree_col(1.9, 6.4), collision_note=trunk_note([1.9, 1.9, 6.4], "the root flare, branch stub and crown"),
        summary="Toy elf silver sapling A: young silverleaf tree with a slim silver trunk, 12 teal and mint leaf blocks in three small layers and four small cream cubes, about 9 studs wide and 13 tall.",
        tags=["toy", "tree", "sapling", "silverleaf", "silver", "teal", "small", "blocky", "elf"], ground="grass, forest floor, elf settlements", slope=30, spacing=5, with_=["env-toy-elf-silverleaf-tree-a", "env-toy-elf-silver-grass-b"], density=[1, 3]),
    P + "lumen-blossom-tree-a": veg(fn=build_lumen_blossom, seed=404, tris=550, collision=tree_col(3.6, 12.0), collision_note=trunk_note([3.6, 3.6, 12.0], "the root flare, roots, branch stub and crown"),
        summary="Toy elf lumen blossom tree A: amethyst trunk under a wide crown of 21 cyan, pink and white petal blocks in three layers, about 27 studs wide and 20 tall.",
        tags=["toy", "tree", "blossom", "lumen", "amethyst", "pink", "cyan", "white", "blocky", "elf"], ground="grass, elf settlements, sanctuary", slope=25, spacing=14, with_=["env-toy-elf-starflower-a", "env-toy-elf-petal-litter-a"], density=[0, 1]),
    P + "moon-willow-a": veg(fn=build_moon_willow, seed=405, tris=1000, collision=tree_col(5.3, 17.0), collision_note=trunk_note([5.3, 5.3, 17.0], "the root flare, roots, branch stub, crown and hanging strands"),
        summary="Toy elf moon willow A: thick silver trunk, a wide domed crown of 18 mint blocks and 34 hanging mint strands (30 outer, four inner) that nearly reach the ground, about 33 studs wide and 26 tall.",
        tags=["toy", "tree", "willow", "moon", "silver", "mint", "weeping", "wide", "blocky", "elf"], ground="stream bank, pond edge, elf settlements", slope=15, spacing=16, with_=["env-toy-elf-moon-lily-pads-a", "env-toy-elf-silver-reeds-a"], density=[0, 1]),
    P + "lumen-hazel-a": veg(fn=build_lumen_hazel, seed=406, tris=800, collision=None,
        summary="Toy elf lumen hazel A: ten arching silver-blue stems with 30 big mint leaf blocks and twelve gold catkins hanging below the leaves, about 14 studs wide and 12 tall.",
        tags=["toy", "hazel", "shrub", "lumen", "mint", "gold", "catkins", "blocky", "elf"], ground="forest floor, forest edge, elf settlements", slope=30, spacing=6, with_=["env-toy-elf-glow-fern-a", "env-toy-elf-starberry-bush-a"], density=[1, 3]),
    P + "starberry-bush-a": veg(fn=build_starberry_a, seed=407, tris=450, collision=None,
        summary="Toy elf starberry bush A: dense round bush of 15 dark teal leaf blocks with 14 glow-coloured cyan berry cubes (eight on the outer ring, four on the inner ring, two on the crown), about 9 studs wide and 6 tall.",
        tags=["toy", "bush", "shrub", "berries", "cyan", "teal", "dark", "blocky", "elf"], ground="forest floor, forest edge, elf settlements", slope=30, spacing=5, with_=["env-toy-elf-starberry-bush-b", "env-toy-elf-glow-fern-a"], density=[1, 4]),
    P + "starberry-bush-b": veg(fn=build_starberry_b, seed=408, tris=550, collision=None,
        summary="Toy elf starberry bush B: bigger dense bush of 16 dark teal leaf blocks with 17 glow-coloured violet berry cubes (nine on the outer ring, six on the inner ring, two on the crown), about 12 studs wide and 8 tall.",
        tags=["toy", "bush", "shrub", "berries", "violet", "teal", "dark", "large", "blocky", "elf"], ground="forest floor, forest edge, elf settlements", slope=30, spacing=7, with_=["env-toy-elf-starberry-bush-a", "env-toy-elf-lumen-hazel-a"], density=[1, 3]),
    P + "moonbell-a": veg(fn=build_moonbell, seed=409, tris=550, collision=None,
        summary="Toy elf moonbell A: four arching silver-green stems with 16 hanging glow-coloured cyan and violet bells on short stalks and a tuft of six basal leaves, about 6 studs wide and 2.3 tall.",
        tags=["toy", "flower", "moonbell", "bell", "cyan", "violet", "arching", "scatter", "elf"], ground="forest floor, meadow, elf settlements", slope=30, spacing=2, with_=["env-toy-elf-starflower-a", "env-toy-elf-glow-moss-a"], density=[2, 8]),
    P + "spirit-lily-a": veg(fn=build_spirit_lily, seed=410, tris=400, collision=None,
        summary="Toy elf spirit lily A: three tall stems with upright white six-lobed trumpet lilies with gold throats and stamens, leaves on each stem and a basal tuft, about 3.7 studs wide and 4.5 tall.",
        tags=["toy", "flower", "lily", "spirit", "white", "trumpet", "tall", "scatter", "elf"], ground="forest floor, stream bank, elf settlements", slope=25, spacing=2, with_=["env-toy-elf-moonbell-a", "env-toy-elf-moon-lily-pads-a"], density=[1, 6]),
    P + "starflower-a": veg(fn=build_starflower, seed=411, tris=1250, collision=None,
        summary="Toy elf starflower A: patch of nine stems with eleven-petal daisy-like blooms in white, pink and violet with yellow centres, two leaves per stem and a low leaf tuft, about 7.6 studs wide and 2.5 tall.",
        tags=["toy", "flower", "starflower", "daisy", "white", "pink", "violet", "scatter", "elf"], ground="meadow, forest floor, elf settlements", slope=30, spacing=2, with_=["env-toy-elf-moonbell-a", "env-toy-elf-flower-a"], density=[2, 8]),
    P + "glow-fern-a": veg(fn=build_glow_fern, seed=412, tris=650, collision=None,
        summary="Toy elf glow fern A: seven arching glow-coloured mint fronds with seven pairs of leaflets and a pale tip on every frond end, about 6.7 studs wide and 1.5 tall.",
        tags=["toy", "fern", "plant", "glow", "mint", "green", "scatter", "elf"], ground="forest floor, shade, stream banks", slope=30, spacing=2, with_=["env-toy-elf-glow-moss-a", "env-toy-elf-lumen-hazel-a"], density=[2, 8]),
    P + "glow-moss-a": veg(fn=build_glow_moss, seed=413, tris=400, collision=None,
        summary="Toy elf glow moss A: eight overlapping teal moss mounds under 0.6 studs high with eleven pale glow-coloured spore cubes on them, about 12 x 10 studs, 0.64 tall.",
        tags=["toy", "moss", "ground-cover", "glow", "teal", "flat", "scatter", "elf"], ground="forest floor, stones, tree roots", slope=35, spacing=3, with_=["env-toy-elf-glow-fern-a", "env-toy-elf-moonbell-a"], density=[1, 6]),
    P + "moon-lily-pads-a": veg(fn=build_moon_lily_pads, seed=414, tris=450, collision=None,
        summary="Toy elf moon lily pads A: seven flat teal eight-sided pads floating at water level and two white-lilac moon lilies with gold centres, about 10 x 11 studs, 0.7 tall.",
        tags=["toy", "lily", "pads", "water", "moon", "teal", "flower", "scatter", "elf"], ground="shallow water, ponds", slope=0, spacing=3, with_=["env-toy-elf-silver-reeds-a", "env-toy-elf-moon-willow-a"], density=[1, 4]),
    P + "petal-litter-a": veg(fn=build_petal_litter, seed=415, tris=700, collision=None,
        summary="Toy elf petal litter A: 40 flat pale pink and white petals, six small mint leaves and two silver twigs lying under the trees, about 9.2 x 9.4 studs, 0.28 tall.",
        tags=["toy", "petal-litter", "petals", "ground-cover", "pink", "flat", "scatter", "elf"], ground="forest floor, under blossom trees", slope=35, spacing=3, with_=["env-toy-elf-lumen-blossom-tree-a", "env-toy-elf-starflower-a"], density=[2, 8]),
    P + "silver-grass-a": veg(fn=build_silver_grass_a, seed=416, tris=300, collision=None,
        summary="Toy elf silver grass A: medium tuft of 16 chunky blades, teal-silver at the root and pale silver-white at the tips, with four small cream cubes at blade tips, about 3.5 studs wide and 2.3 tall.",
        tags=["toy", "grass", "silver", "tuft", "sparkle", "scatter", "elf"], ground="grass, meadow, elf settlements", slope=30, spacing=2, with_=["env-toy-elf-silver-grass-b", "env-toy-elf-starflower-a"], density=[3, 10]),
    P + "silver-grass-b": veg(fn=build_silver_grass_b, seed=417, tris=350, collision=None,
        summary="Toy elf silver grass B: tall arching tuft of 18 chunky blades, teal-silver at the root and pale silver-white at the tips, with five small cream cubes at blade tips, about 5 studs wide and 4.7 tall.",
        tags=["toy", "grass", "silver", "tuft", "tall", "arching", "sparkle", "scatter", "elf"], ground="grass, meadow, forest edge", slope=30, spacing=2, with_=["env-toy-elf-silver-grass-a", "env-toy-elf-silverleaf-tree-a"], density=[3, 10]),
    P + "silver-reeds-a": veg(fn=build_silver_reeds, seed=418, tris=400, collision=None,
        summary="Toy elf silver reeds A: tall clump of 18 silver-green strap leaves and four stems with pale lilac plumed heads, about 9 studs wide and 10 tall.",
        tags=["toy", "reeds", "silver", "water", "plant", "tall", "scatter", "elf"], ground="stream bank, pond edge, wet meadow", slope=15, spacing=3, with_=["env-toy-elf-moon-lily-pads-a", "env-toy-elf-moon-willow-a"], density=[2, 6]),
}

for _cfg in ASSETS.values():
    _cfg["fn"] = (lambda f: lambda rng: settle(f(rng)))(_cfg["fn"])
    _cfg.setdefault("collision_note", None)
    _cfg.setdefault("review_text", "Four-view renders (coloured with the vertex colours) not reviewed yet; owner review pending.")


apply_records(ASSETS)


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
