"""Toy vegetation, batch D1 (orc and burnt plants): replacements of 26 old env-veg-* ash, ember, thorn and war-damage assets.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_veg_orc.py -- [--only id,id] [--list] [--sidecars-only]
  node tools/assets.mjs prepare <id>
  docs/TOY-VEGETATION-REPLACEMENTS.md says which old id maps to which new one.

Same technique as toy_veg_human.py, toy_veg_dwarf.py and toy_veg_elf.py (flat vertex colours, ground pivot, front -Y, one mesh per asset, deterministic seeds).
Look: charcoal, ash grey, dry yellow-brown, dark purple bark and a few ember accents. "Glow-coloured" only means orange and red-orange colours:
the one white material has no emission, nothing in these assets gives light.
The orc plants are realm orc; the war-damage patches keep the realm of the old asset (ash patch human, dwarf, elf; farm and hedge pieces human).
Look target only (nothing traced or copied): the orc "Natur" row of the private race sheet.
Summaries are templates: {W} x {D} x {H} and the counts come from the built part (p.info), so the stated numbers are the built ones.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403
from toy_nature import trunk_note  # noqa: E402
from toy_nature_races import dirv, leaf_on  # noqa: E402
from toy_veg_human import blades, frond, seg, spike  # noqa: E402,F401

GENERATOR = "tools/gen/toy_veg_orc.py"
REALMS = ["orc"]

# ------------------------------------------------------------------ palette
ASH = ("#8C8782", "#B2ADA6", "#69655F")
ASH_D = ("#6E6A66", "#8E8984", "#54504C")
CHAR = ("#3B3532", "#554D48", "#272220")
CHAR_L = ("#4A423D", "#645A54", "#302A27")
SOOT = ("#2A2624", "#3A3532", "#1C1917")
BONE = ("#D8CCAE", "#EFE6CC", "#A89C7E")
EMBER = ("#E8631A", "#FF8A30", "#B8440F")
EMBER_R = ("#C73A16", "#E5582A", "#962A0E")
GOLDP = ("#E8B02A", "#FFD04A", "#B88A1C")
DRYLEAF = [("#8A7446", "#A58E58", "#6A5834"), ("#7A663C", "#957E4C", "#5C4C2C"), ("#9A8450", "#B49C62", "#756238")]
DRY_DARK = [("#5E5038", "#7A6A4C", "#44382A"), ("#6A5A40", "#867656", "#4C4030")]
STEM_GREY = ("#6A645E", "#857F78", "#4C4742")
CANE_D = ("#4A3A3C", "#62504F", "#32272A")
PURPLE_BARK = [("#4A2E58", "#664078", "#34203E"), ("#3E274A", "#583568", "#2C1B36")]
POPPY_R = ("#D6301E", "#F04A30", "#A01E12")
POPPY_DR = ("#8E1620", "#AC2A36", "#62101A")
ASHFERN = [("#7A7468", "#968F80", "#5C574D"), ("#6C675C", "#88826F", "#514D44")]
LEAF_DK = ("#2E3A2A", "#445A3C", "#202A1E")
SOIL = ("#4A3626", "#5E4632", "#34261A")
STALK_C = ("#2E2826", "#4A403A", "#1E1A18")
CROP_G = [("#6E7A3A", "#8A9A4A", "#525C2C"), ("#7E7A3C", "#9A965A", "#5E5A2C"), ("#62703A", "#7C8C48", "#485428")]
SNOW_SOOT = ("#C4C8CC", "#E4E8EC", "#9498A0")
MOSS_ASH = ("#6A7E78", "#86A09A", "#4E6058")


# ------------------------------------------------------------------ helpers
def settle(p, zmin=-0.03):
    """Clamp the few vertices that the block jitter pushed below the ground to z = zmin (ground clearance stays within -0.05)."""
    for pts, _ in p.faces:
        for q in pts:
            if q.z < zmin:
                q.z = zmin
    return p


def flat(p, x, y, yaw, l, w, zb, zt, cols, tint=1.0):
    p.solid(ring(x, y, zb, l, w, 4, yaw), ring(x, y, zt, l, w, 4, yaw), cols, tint=tint)


def bloom2(p, rng, cx, cy, h, n, petal, centre, stem_cols, stem_r, r1, wscale=0.85, lean=(0.0, 0.0)):
    """Open stem (3 sides, own colour), n flat wedge petals and a centre block (pattern of toy_nature_races.bloom with a free stem colour)."""
    top_c = Vector((cx + lean[0], cy + lean[1], h))
    d = (top_c - Vector((cx, cy, 0))).normalized()
    from toy_nature_races import tri_ring
    p.solid(tri_ring((cx, cy, 0), d, stem_r, 0.3), tri_ring(top_c, d, stem_r * 0.9, 0.3), stem_cols, caps=False)
    half = math.pi / n
    w = r1 * math.tan(half) * wscale
    for i in range(n):
        a = 2 * math.pi * i / n + math.radians(10)
        ca, sa = math.cos(a), math.sin(a)

        def pt(u, v, z):
            return Vector((top_c.x + ca * u - sa * v, top_c.y + sa * u + ca * v, z))
        z0, z1 = h - 0.07, h + 0.09 + (0.04 if i % 2 else 0.0)
        bot = [pt(0.12, 0, z0), pt(r1, -w, z0), pt(r1, w, z0)]
        top = [pt(0.15, 0, z1), pt(r1 - 0.05, -w * 0.82, z1 - 0.03), pt(r1 - 0.05, w * 0.82, z1 - 0.03)]
        cen = (sum(bot, Vector()) + sum(top, Vector())) / 6
        p.solid(bot, top, petal, hint=cen, caps=False, tint=rng.uniform(0.96, 1.04))
        p.poly(top, petal[1], cen)
    bot = rect(top_c.x, top_c.y, h - 0.04, 0.15, 0.15, math.radians(20))
    top = rect(top_c.x, top_c.y, h + 0.2, 0.12, 0.12, math.radians(20))
    p.solid(bot, top, centre, caps=False)
    p.poly(top, centre[1], Vector((top_c.x, top_c.y, h + 0.08)))


# ------------------------------------------------------------------ grass and fern
def ash_grass(rng, n, hmin, hmax, rad, w0, w1, lean_lo, lean_hi, heads):
    """Tuft of chunky grey-brown blades (dark root, pale ash tip); `heads` of the blades end in a small tan seed block."""
    p = Part()
    specs = []
    for i in range(n):
        phi = 360 / n * i + rng.uniform(-8, 8)
        r = rng.uniform(0.0, rad)
        a = math.radians(phi)
        specs.append((rng.uniform(lean_lo, lean_hi), rng.uniform(hmin, hmax), phi, math.cos(a) * r, math.sin(a) * r))
    blades(p, rng, specs, "#4E463E", "#B2A88E", hmax, w0, w1, 0.06)
    for i in range(heads):
        th, h, phi, ox, oy = specs[(i * 3 + 1) % len(specs)]
        tip = Vector((ox, oy, 0)) + dirv(math.radians(phi), math.radians(th) * 1.5) * h
        block(p, tip.x, tip.y, tip.z - 0.2, 0.34, 0.34, 0.42, DRYLEAF[i % 3], rng, taper=0.85, yaw_deg=25, jit=0.0, tint=1.0)
    p.info = dict(blades=n, heads=heads)
    return p


def build_ash_grass_a(rng):
    return ash_grass(rng, 16, 1.5, 2.3, 0.7, 0.2, 0.14, 8, 32, 0)


def build_ash_grass_b(rng):
    return ash_grass(rng, 13, 1.2, 1.9, 0.6, 0.18, 0.13, 4, 24, 6)


def build_ash_grass_c(rng):
    return ash_grass(rng, 17, 3.0, 4.2, 0.7, 0.36, 0.24, 30, 56, 0)


def build_ash_fern(rng):
    p = Part()
    n = 7
    for i in range(n):
        az = 360 / n * i + rng.uniform(-10, 10)
        a = math.radians(az)
        L = rng.uniform(2.4, 2.9)
        lift = rng.uniform(0.8, 1.1)
        base = (math.cos(a) * 0.3, math.sin(a) * 0.3, 0.06)
        frond(p, rng, base, az, L, lift, ASHFERN, 7)
        P1 = Vector(base) + Vector((math.cos(a) * L * 0.42, math.sin(a) * L * 0.42, lift))
        P2 = P1 + Vector((math.cos(a) * L * 0.5, math.sin(a) * L * 0.5, lift * 0.25 - L * 0.12))
        d = (P2 - P1).normalized()
        spike(p, P2 - d * 0.1, d, 0.8, 0.14, DRYLEAF[i % 3], n=3)
    p.info = dict(fronds=n, leaflets=n * 14)
    return p


# ------------------------------------------------------------------ woody plants
def branchy(rng, n, hmin, hmax, reach, stem_r, stem_cols, leaf_cols, leaf_w, leaf_keep, twigs, ember, row=0.0, ridge=None):
    """Upright grey or charred stems, each in two bent prisms with `twigs` side twigs and dry leaf blocks at joints and twig tips (every `leaf_keep`-th spot).
    row > 0 lines the stems up along x (hedge); `ember` twig tips carry a small orange cube."""
    p = Part()
    spots = []
    tips = []
    if ridge:
        block(p, 0, 0, 0, row + 1.2, ridge[0], ridge[1], SOIL, rng, taper=0.85, yaw_deg=1, jit=0.04)
    for i in range(n):
        if row:
            x0 = -row / 2 + row * i / (n - 1)
            y0 = (0.5 if i % 2 else -0.5) * (ridge[0] * 0.35 if ridge else 0.6)
            az = math.radians((90 if i % 2 else -90) + rng.uniform(-25, 25))
            base = Vector((x0, y0, ridge[1] * 0.5 if ridge else 0.0))
        else:
            az = math.radians(360 / n * i + rng.uniform(-10, 10))
            base = Vector((math.cos(az) * 0.4, math.sin(az) * 0.4, 0.0))
        h = rng.uniform(hmin, hmax)
        mid = base + Vector((math.cos(az) * rng.uniform(0.5, 1.0) * reach, math.sin(az) * rng.uniform(0.5, 1.0) * reach, h * 0.55))
        top = mid + Vector((math.cos(az + 0.3) * rng.uniform(0.5, 1.0) * reach, math.sin(az + 0.3) * rng.uniform(0.5, 1.0) * reach, h * 0.45))
        seg(p, base, mid, stem_r, stem_r * 0.75, stem_cols, ph=0.2)
        seg(p, mid, top, stem_r * 0.75, stem_r * 0.5, stem_cols, caps=True, ph=0.2)
        spots += [(mid, leaf_w * 0.85), (top, leaf_w)]
        for t in range(twigs):
            ta = az + math.radians((1 if (i + t) % 2 else -1) * rng.uniform(40, 70))
            q = mid + (top - mid) * (0.3 + 0.35 * t)
            tt = q + Vector((math.cos(ta) * reach * 0.7, math.sin(ta) * reach * 0.7, h * 0.25))
            seg(p, q, tt, stem_r * 0.5, stem_r * 0.35, stem_cols, caps=True, ph=0.4)
            spots.append((tt, leaf_w * 0.7))
            tips.append((tt, len(spots) - 1))
    kept = [s for k, s in enumerate(spots) if k % leaf_keep == 0]
    for k, (c, w) in enumerate(kept):
        block(p, c.x, c.y, c.z - 0.3, w, w * rng.uniform(0.9, 1.1), w * 0.55, leaf_cols[k % len(leaf_cols)], rng, taper=0.9, yaw_deg=14, jit=0.05, tint=rng.uniform(0.92, 1.08))
    ec = 0
    bare = [t for t, idx in tips if idx % leaf_keep != 0]                       # twig tips without a leaf block: the ember cube stands free there
    assert len(bare) >= ember, (len(bare), ember)
    for k in range(ember):
        tt = bare[(k * max(len(bare) // max(ember, 1), 1)) % len(bare)]
        block(p, tt.x, tt.y, tt.z - 0.15, 0.55, 0.55, 0.6, EMBER, rng, taper=0.8, yaw_deg=25, jit=0.0, tint=1.0)
        ec += 1
    p.info = dict(stems=n, leaves=len(kept), embers=ec)
    return p


def build_ash_scrub_a(rng):
    return branchy(rng, 8, 3.4, 4.4, 1.7, 0.34, STEM_GREY, DRYLEAF, 2.2, 1, 0, 0)


def build_ash_scrub_b(rng):
    return branchy(rng, 11, 5.4, 7.0, 2.2, 0.46, STEM_GREY, DRYLEAF, 2.8, 1, 0, 0)


def build_burnt_bush(rng):
    return branchy(rng, 9, 3.4, 4.4, 1.6, 0.34, CHAR, DRY_DARK, 1.6, 2, 2, 3)


def build_burnt_hedge(rng):
    return branchy(rng, 15, 2.8, 3.6, 0.8, 0.3, CHAR, DRY_DARK, 1.6, 2, 2, 4, row=15.0, ridge=(2.4, 0.5))


def ember_thorn(rng, canes, scale, nthorn, pods, flowers, leaf_n):
    """Tangle of dark bent canes with side thorns, dry leaf blocks at the joints, orange-red ember pods at the cane tips and orange flowers inside."""
    p = Part()
    pod_pos, leaf_pos = [], []
    for i in range(canes):
        az = math.radians(360 / canes * i + rng.uniform(-10, 10))
        base = Vector((math.cos(az) * 0.35 * scale, math.sin(az) * 0.35 * scale, 0.0))
        e1 = math.radians(rng.uniform(20, 36))
        d1 = dirv(az, e1)
        L1 = rng.uniform(1.8, 2.2) * scale
        j1 = base + d1 * L1
        az2 = az + math.radians(rng.choice((-1, 1)) * rng.uniform(15, 30))
        d2 = dirv(az2, e1 + math.radians(rng.uniform(14, 26)))
        L2 = rng.uniform(1.6, 1.9) * scale
        j2 = j1 + d2 * L2
        r0, r1, r2 = 0.24 * scale ** 0.7, 0.17 * scale ** 0.7, 0.12 * scale ** 0.7
        seg(p, base, j1, r0, r1, CANE_D, ph=0.1)
        seg(p, j1, j2, r1, r2, CANE_D, caps=True, ph=0.1)
        pod_pos.append(j2)
        leaf_pos.append(j1)
        for s in range(nthorn):
            t = 0.25 + 0.5 * (s % 2) + 0.12 * s
            c = base + (j1 - base) * min(t, 0.9) if s < nthorn // 2 + 1 else j1 + (j2 - j1) * (0.2 + 0.2 * s)
            sd = dirv(az + math.radians((1 if (i + s) % 2 else -1) * rng.uniform(55, 95)), math.radians(rng.uniform(40, 70)))
            spike(p, c, sd, rng.uniform(0.9, 1.3) * scale ** 0.6, 0.13 * scale ** 0.6, BONE, n=3)
    for k in range(leaf_n):
        c = leaf_pos[k % len(leaf_pos)]
        w = 0.9 * scale ** 0.8
        block(p, c.x, c.y, c.z - 0.1, w, w, w * 0.5, DRY_DARK[k % 2], rng, taper=0.9, yaw_deg=20, jit=0.04, tint=rng.uniform(0.92, 1.06))
    for k in range(pods):
        c = pod_pos[(k * 2) % len(pod_pos)]
        block(p, c.x, c.y, c.z - 0.2 * scale ** 0.5, 0.62 * scale ** 0.5, 0.62 * scale ** 0.5, 0.6 * scale ** 0.5, EMBER_R if k % 2 else EMBER, rng, taper=0.8, yaw_deg=25, jit=0.0, tint=1.0)
    ztop = max(c.z for c in leaf_pos) + 0.45 * scale ** 0.8 + 0.3
    for k in range(flowers):                                         # orange flowers on tall stems in the middle, clear of every leaf block (they ring the middle at 1.8 studs and more)
        a = 2 * math.pi * k / flowers + 0.6
        bloom2(p, rng, math.cos(a) * 0.5 * scale, math.sin(a) * 0.5 * scale, ztop + 0.45 * (k % 2) + 0.3 * k / max(flowers, 1), 6, EMBER, CHAR, CANE_D, 0.1, 0.6 * scale ** 0.5)
    p.info = dict(canes=canes, thorns=canes * nthorn, pods=pods, flowers=flowers, leaves=leaf_n)
    return p


def build_ember_thorn_a(rng):
    return ember_thorn(rng, 9, 1.0, 3, 5, 2, 8)


def build_ember_thorn_b(rng):
    return ember_thorn(rng, 11, 1.4, 3, 7, 3, 10)


def build_ember_thorn_c(rng):
    return ember_thorn(rng, 13, 1.8, 3, 9, 4, 12)


# ------------------------------------------------------------------ bone thorns, thorn tree
def build_bone_thorns(rng):
    """Dark ash mound (hull) with thirteen pale bone spikes: three tall in the middle, six on the shoulder and four low on the rim."""
    p = Part()
    pts = [Vector((math.cos(2 * math.pi * j / 10 + 0.2) * 3.4 * rng.uniform(0.92, 1.05), math.sin(2 * math.pi * j / 10 + 0.2) * 3.2 * rng.uniform(0.92, 1.05), 0.0)) for j in range(10)]
    pts += [Vector((math.cos(2 * math.pi * j / 8) * 2.0, math.sin(2 * math.pi * j / 8) * 1.9, 1.2)) for j in range(8)] + [Vector((0, 0, 1.5))]
    hull_part(p, pts, CHAR_L, rng, noise=0.05)
    for (x, y, az, el, L, r) in ((0.0, 0.1, 40, 7, 6.4, 0.62), (-0.9, 0.6, 130, 24, 5.2, 0.56), (0.8, -0.7, 320, 22, 5.0, 0.56)):
        spike(p, (x, y, 1.0), dirv(math.radians(az), math.radians(el)), L, r, BONE, n=4)
    for i in range(6):
        a = math.radians(60 * i + 15 + rng.uniform(-8, 8))
        spike(p, (math.cos(a) * 1.6, math.sin(a) * 1.6, 0.95), dirv(a, math.radians(rng.uniform(28, 36))), rng.uniform(3.4, 4.4), 0.5, BONE, n=4)
    for i in range(4):
        a = math.radians(90 * i + 50 + rng.uniform(-8, 8))
        spike(p, (math.cos(a) * 2.7, math.sin(a) * 2.6, 0.3), dirv(a, math.radians(rng.uniform(50, 60))), rng.uniform(2.2, 2.7), 0.4, BONE, n=4)
    p.info = dict(spikes=13)
    return p


def star(p, cx, cy, cz, r, cols, tint=1.0):
    """Flat eight-pointed leaf star from two crossed square slabs of different thickness (no shared faces)."""
    p.solid(rect(cx, cy, cz - 0.14, r, r, 0.0), rect(cx, cy, cz + 0.12, r * 0.9, r * 0.9, 0.0), cols, tint=tint)
    p.solid(rect(cx, cy, cz - 0.18, r, r, math.pi / 4), rect(cx, cy, cz + 0.17, r * 0.9, r * 0.9, math.pi / 4), cols, tint=tint * 0.96)


def build_thorn_tree(rng):
    """Thorn tree: a twisting, leaning dark purple trunk (4.6 studs wide at the ground), four forked branches with bone thorns and ember-red star leaves."""
    p = Part()
    ao = ao_ground(0.10, 2.0)
    path = [(0.0, 0.0, 0.0), (0.3, -0.2, 3.4), (0.7, 0.0, 6.8), (1.8, 1.3, 10.2), (1.0, 2.0, 13.2), (-0.2, 1.9, 15.6)]
    wid = [4.6, 3.9, 3.4, 2.8, 2.2, 1.7]
    for i in range(5):
        a, b = path[i], path[i + 1]
        bot = rect(a[0], a[1], a[2], wid[i] / 2, wid[i] / 2 * 0.92, math.radians(9 * i))
        top = rect(b[0], b[1], b[2], wid[i + 1] / 2, wid[i + 1] / 2 * 0.92, math.radians(9 * (i + 1)))
        hint = (Vector(a) + Vector(b)) / 2
        p.solid(bot, top, PURPLE_BARK[i % 2], hint=hint, caps=False, ao=ao, tint=1.0 if i % 2 else 0.96)
        if i == 0:
            p.poly(bot, PURPLE_BARK[0][2], hint, ao)
        if i == 4:
            p.poly(top, PURPLE_BARK[0][1], hint, ao)
    for k, ang in enumerate((20, 110, 200, 290)):
        a = math.radians(ang + rng.uniform(-8, 8))
        obox(p, (math.cos(a) * 2.8, math.sin(a) * 2.8, 0.45), (1.5, 0.8, 0.5), Matrix.Rotation(a, 3, "Z"), PURPLE_BARK[k % 2], tint=rng.uniform(0.95, 1.05), ao=ao)
    stars = 0
    thorns = 0
    solids_ = [(Vector(path[i]), Vector(path[i + 1]), max(wid[i], wid[i + 1]) * 0.56, -1) for i in range(5)]
    tips_ = []

    def thorn(base, d, L, rr, own):
        d = Vector(d).normalized()
        tips_.append((Vector(base), d, L, rr, own))

    def seg_dist(q, a, b):
        v = b - a
        t = max(0.0, min(1.0, (q - a).dot(v) / v.dot(v)))
        return (q - (a + v * t)).length
    for bi, (pi, az, L, up1, up2) in enumerate(((3, 20, 7.0, 3.0, 2.0), (2, 140, 7.0, 2.6, 1.8), (4, 255, 6.4, 2.8, 1.6), (3, 320, 6.2, 2.4, 2.2))):
        s = Vector(path[pi])
        a = math.radians(az)
        d = Vector((math.cos(a), math.sin(a), 0))
        mid = s + d * L * 0.55 + Vector((0, 0, up1))
        d2 = Vector((math.cos(a + 0.45), math.sin(a + 0.45), 0))
        tip = mid + d2 * L * 0.45 + Vector((0, 0, up2))
        seg(p, s, mid, 1.15, 0.8, PURPLE_BARK[0], n=4, ph=0.78, caps=False)
        seg(p, mid, tip, 0.8, 0.4, PURPLE_BARK[1], n=4, ph=0.78, caps=True)
        solids_.append((s, mid, 1.15, bi))
        solids_.append((mid, tip, 0.8, bi))
        star(p, tip.x, tip.y, tip.z, 1.0, EMBER_R if az % 2 else EMBER)
        star(p, mid.x + d2.x * 1.0, mid.y + d2.y * 1.0, mid.z + 0.55, 0.8, EMBER if az % 2 else EMBER_R)
        h2 = (mid + tip) / 2
        star(p, h2.x, h2.y, h2.z + 0.5, 0.9, EMBER_R if az % 2 == 0 else EMBER)
        stars += 3
        for t in (0.35, 0.7):
            q = s + (mid - s) * t
            seg_dir = (mid - s).normalized()
            side = seg_dir.cross(Vector((0, 0, 1))).normalized()
            thorn(q + Vector((0, 0, 0.1)), side + Vector((0, 0, 0.9)), 1.5, 0.3, bi)
            thorn(q + Vector((0, 0, 0.1)), -side + Vector((0, 0, 0.7)), 1.3, 0.28, bi)
    star(p, path[5][0], path[5][1], path[5][2] + 0.2, 1.1, EMBER)
    star(p, path[5][0] + 1.5, path[5][1] - 0.6, path[5][2] - 0.6, 0.8, EMBER_R)
    stars += 2
    for z, ang in ((1.6, 20), (3.2, 120), (4.8, 215), (6.4, 300), (8.2, 230), (9.6, 80)):
        for pi in range(5):
            if path[pi][2] <= z <= path[pi + 1][2]:
                t = (z - path[pi][2]) / (path[pi + 1][2] - path[pi][2])
                c = Vector(path[pi]) + (Vector(path[pi + 1]) - Vector(path[pi])) * t
                w = wid[pi] + (wid[pi + 1] - wid[pi]) * t
                a = math.radians(ang)
                thorn(c + Vector((math.cos(a), math.sin(a), 0)) * (w * 0.5 - 0.35), (math.cos(a), math.sin(a), 0.35), 1.7, 0.34, -1)
    for base, d, L, rr, own in tips_:                                # a thorn is built only if its tip stands at least 0.3 outside every other solid of the tree
        tip = base + d * L
        if any(o != own and seg_dist(tip, a, b) < r_ + 0.3 for a, b, r_, o in solids_):
            continue
        spike(p, base, d, L, rr, BONE, n=4)
        thorns += 1
    p.info = dict(stars=stars, thorns=thorns, branches=4)
    return p


# ------------------------------------------------------------------ flowers, reeds, ground
def build_ember_bloom(rng):
    p = Part()
    spots = [(-1.9, 1.5, 2.2), (0.4, 2.1, 1.6), (2.0, 0.7, 2.4), (1.2, -1.6, 1.4), (-0.7, -0.4, 1.9), (-2.2, -1.5, 1.2), (0.3, 0.5, 1.0)]
    for k, (x, y, h) in enumerate(spots):
        bloom2(p, rng, x, y, h, 6, (EMBER, GOLDP)[k % 2], CHAR, STALK_C, 0.1, 0.7, wscale=0.9, lean=(0.1 * (1 if k % 2 else -1), 0.0))
        leaf_on(p, (x, y), -55, (0.1, 0.22, 0.45), LEAF_DK, rng)
        leaf_on(p, (x, y), 55, (0.1, 0.22, 0.38), LEAF_DK, rng, dy=0.1)
    blades(p, rng, [(30, 1.0, 20, -1.2, 0.0), (34, 1.0, 140, 1.4, 0.2), (28, 1.0, 260, 0.2, -1.2), (32, 0.9, 80, -0.4, 1.3)], "#2E2826", "#6A4A38", 1.0, 0.16, 0.12, 0.05)
    p.info = dict(blooms=len(spots), petals=len(spots) * 6)
    return p


def build_fire_poppy(rng):
    p = Part()
    spots = [(-2.0, 1.4, 2.4), (0.2, 2.2, 1.7), (2.1, 0.9, 2.1), (1.4, -1.5, 1.5), (-0.6, -0.5, 2.6), (-2.2, -1.6, 1.3), (0.4, 0.9, 1.1)]
    for k, (x, y, h) in enumerate(spots):
        lx, ly = 0.15 * (1 if k % 2 else -1), 0.1
        zc = h - 0.55
        seg(p, (x, y, 0), (x + lx, y + ly, zc + 0.05), 0.1, 0.09, STALK_C, n=3, ph=0.3)
        cx, cy = x + lx, y + ly
        p.solid(ring(cx, cy, zc, 0.2, 0.2, 6, 0.2), ring(cx, cy, h, 0.65, 0.65, 6, 0.2), (POPPY_R[0], POPPY_DR[1], POPPY_DR[2]), caps=True, tint=1.0)
        block(p, cx, cy, h - 0.02, 0.36, 0.36, 0.18, EMBER, rng, taper=0.8, yaw_deg=20, jit=0.0, tint=1.0)
    for k in range(6):
        a = 2 * math.pi * k / 6 + 0.3
        leaf_on(p, (math.cos(a) * 0.9, math.sin(a) * 0.9), -50 + 100 * (k % 2), (0.12, 0.3, 0.7), DRYLEAF[k % 3], rng)
    blades(p, rng, [(40, 1.5, 10, 1.6, 2.0), (36, 1.4, 130, -1.6, 2.0), (40, 1.5, 250, 0.2, -2.4), (38, 1.3, 200, -2.6, 0.2)], "#4E463E", "#8A7446", 1.5, 0.2, 0.14, 0.06)
    p.info = dict(poppies=len(spots))
    return p


def build_ember_reeds(rng):
    p = Part()
    specs = []
    for i in range(16):
        phi = 360 / 16 * i + rng.uniform(-10, 10)
        r = rng.uniform(0.3, 1.8)
        a = math.radians(phi)
        specs.append((rng.uniform(4, 28), rng.uniform(3.8, 5.6), phi, math.cos(a) * r, math.sin(a) * r))
    blades(p, rng, specs, "#2C2624", "#B8561E", 5.6, 0.22, 0.15, 0.06)
    for k, (x, y, ang, hh) in enumerate(((0.3, 0.2, 100, 4.6), (-1.0, -0.6, 230, 4.2), (1.1, -0.8, 330, 3.9), (-0.4, 1.0, 170, 3.5))):
        a = math.radians(ang)
        top = Vector((x + math.cos(a) * 0.4, y + math.sin(a) * 0.4, hh))
        seg(p, (x, y, 0), top, 0.1, 0.07, STALK_C, caps=True)
        p.solid(rect(top.x, top.y, top.z - 0.05, 0.18, 0.18, a), rect(top.x, top.y, top.z + 0.9, 0.3, 0.3, a), EMBER_R, tint=1.0)
        p.solid(rect(top.x, top.y, top.z + 0.9, 0.3, 0.3, a), Vector((top.x, top.y, top.z + 1.4)), EMBER, apex=True, caps=False, tint=1.0)
    p.info = dict(blades=16, pods=4)
    return p


def build_cinder_litter(rng):
    p = Part()
    p.solid(ring(0, 0, 0.0, 3.5, 3.3, 10, 0.2), ring(0, 0, 0.14, 3.3, 3.1, 10, 0.2), ASH, tint=1.0)
    n = 0
    for k in range(22):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.0, 3.0) if k < 16 else rng.uniform(3.7, 4.2)
        on = r < 3.0
        zb, zt = (0.10, 0.22 + 0.045 * (k % 3)) if on else (0.0, 0.10 + 0.045 * (k % 3))
        flat(p, math.cos(a) * r, math.sin(a) * r * 0.95, rng.uniform(0, math.pi), rng.uniform(0.5, 0.9), rng.uniform(0.3, 0.5), zb, zt, (CHAR, CHAR_L, ASH_D)[k % 3])
        n += 1
    for k in range(4):
        a = 2 * math.pi * k / 4 + 0.5
        r = rng.uniform(0.6, 2.4)
        flat(p, math.cos(a) * r, math.sin(a) * r, rng.uniform(0, math.pi), 0.34, 0.26, 0.10, 0.36 + 0.045 * (k % 2), EMBER if k % 2 else EMBER_R)
    p.info = dict(cinders=n, embers=4)
    return p


def build_ember_crust(rng):
    p = Part()
    p.solid(ring(0, 0, 0.0, 7.0, 6.6, 12, 0.1), ring(0, 0, 0.16, 6.7, 6.3, 12, 0.1), EMBER_R, tint=1.0)
    plates = [(0, 0, 3.8, 3.6, 0.5), (-4.4, 0.6, 3.2, 2.8, 0.42), (4.2, -0.6, 3.2, 3.0, 0.45), (-1.6, -3.9, 3.0, 2.6, 0.38), (2.0, 3.8, 3.2, 2.6, 0.4), (-3.6, 3.6, 2.4, 2.0, 0.32)]
    for k, (x, y, w, d, h) in enumerate(plates):
        block(p, x, y, 0.06, w, d, h - 0.06, (CHAR, CHAR_L, SOOT)[k % 3], rng, taper=0.9, yaw_deg=6, jit=0.04, tint=rng.uniform(0.94, 1.04))
    cracks = 0
    for k, (x, y, w, d, h) in enumerate(plates[:4]):
        for s in range(2):
            ox, oy = (-0.5, 0.35) if s else (0.55, -0.3)
            block(p, x + ox * w * 0.3, y + oy * d * 0.3, h - 0.02, 0.3, 1.5, 0.12, EMBER if (k + s) % 2 else EMBER_R, rng, taper=0.9, yaw_deg=70, jit=0.0, tint=1.0)
            cracks += 1
    p.info = dict(plates=len(plates), cracks=cracks)
    return p


# ------------------------------------------------------------------ war damage
def war_patch(rng, base, mid, spots, nspot, sticks, ember):
    """Flat irregular patch (two slabs), dark flat chips and charred sticks lying on it; `ember` orange flecks standing above the sticks.
    Chips keep 1.2 studs from each other and from every stick, and sit clearly on the upper or the lower slab (tops differ by at least 0.045)."""
    p = Part()
    p.solid(ring(0, 0, 0.0, 5.7, 5.4, 10, 0.3, 0.3, rng), ring(0, 0, 0.18, 5.4, 5.1, 10, 0.3), base, tint=1.0)
    p.solid(ring(0.5, -0.3, 0.12, 3.4, 3.1, 9, 0.8), ring(0.5, -0.3, 0.26, 3.2, 2.9, 9, 0.8), mid, tint=1.0)
    stick_lines = []
    for k in range(sticks):
        a = rng.uniform(0, 2 * math.pi)
        cx, cy = rng.uniform(-1.6, 1.6), rng.uniform(-1.6, 1.6)
        L = rng.uniform(2.2, 3.2)
        dx, dy = math.cos(a) * L / 2, math.sin(a) * L / 2
        seg(p, (cx - dx, cy - dy, 0.30 + 0.01 * k), (cx + dx, cy + dy, 0.30 + 0.01 * k), 0.26, 0.2, (CHAR, CHAR_L)[k % 2], n=4, ph=0.78, caps=True)
        stick_lines.append((cx - dx, cy - dy, cx + dx, cy + dy))

    def near_stick(x, y, lim):
        for (x0, y0, x1, y1) in stick_lines:
            vx, vy = x1 - x0, y1 - y0
            t = max(0.0, min(1.0, ((x - x0) * vx + (y - y0) * vy) / (vx * vx + vy * vy)))
            if math.hypot(x - (x0 + vx * t), y - (y0 + vy * t)) < lim:
                return True
        return False
    placed = []
    k = 0
    for attempt in range(4000):
        if k >= nspot:
            break
        a = rng.uniform(0, 2 * math.pi)
        r = 5.0 * math.sqrt(rng.uniform(0.0, 1.0))
        x, y = math.cos(a) * r, math.sin(a) * r * 0.95
        dm = math.hypot(x - 0.5, y + 0.3)
        if 2.6 <= dm <= 3.7:                                         # too close to the rim of the upper slab: skip
            continue
        if any(math.hypot(x - qx, y - qy) < 1.2 for qx, qy in placed) or near_stick(x, y, 0.9):
            continue
        zb, zt = (0.2, 0.3 + 0.045 * (k % 3)) if dm < 2.6 else (0.12, 0.22 + 0.045 * (k % 3))
        flat(p, x, y, rng.uniform(0, math.pi), rng.uniform(0.5, 0.9), rng.uniform(0.3, 0.5), zb, zt, spots[k % len(spots)])
        placed.append((x, y))
        k += 1
    assert k == nspot, (k, nspot)
    for k in range(ember):
        for attempt in range(400):
            a = rng.uniform(0, 2 * math.pi)
            r = rng.uniform(0.3, 2.3)
            x, y = 0.5 + math.cos(a) * r, -0.3 + math.sin(a) * r
            if not any(math.hypot(x - qx, y - qy) < 0.9 for qx, qy in placed):
                break
        placed.append((x, y))
        block(p, x, y, 0.2, 0.34, 0.34, 0.44, EMBER if k % 2 else EMBER_R, rng, taper=0.8, yaw_deg=25, jit=0.0, tint=1.0)   # top at 0.64, above the sticks (0.56)
    p.info = dict(chips=nspot, sticks=sticks, embers=ember)
    return p


def build_ash_patch_human(rng):
    return war_patch(rng, ASH, ASH_D, (CHAR, CHAR_L, SOOT), 18, 7, 4)


def build_ash_patch_dwarf(rng):
    return war_patch(rng, SNOW_SOOT, ASH, (CHAR, SOOT, ASH_D), 16, 6, 0)


def build_ash_patch_elf(rng):
    return war_patch(rng, MOSS_ASH, ASH_D, (CHAR, SOOT, CHAR_L), 16, 6, 2)


def build_branch_pile(rng):
    p = Part()
    layers = ((0.5, 6, 6.4, 0), (1.12, 4, 5.4, 30), (1.7, 2, 4.2, 15))
    ends = []
    axes = []
    logs = 0
    for li, (zc, n, L, off) in enumerate(layers):
        for i in range(n):
            a = math.radians(360 / n * i / (2 if li == 0 else 1) + off + rng.uniform(-6, 6))
            d = Vector((math.cos(a), math.sin(a), 0))
            o = Vector((-math.sin(a), math.cos(a), 0)) * rng.uniform(-0.5, 0.5)
            c = o + Vector((0, 0, zc))
            A = c - d * L / 2 + Vector((0, 0, rng.uniform(-0.1, 0.1)))
            B = c + d * L / 2 + Vector((0, 0, rng.uniform(-0.1, 0.2)))
            seg(p, A, B, 0.52 - 0.04 * li, 0.42 - 0.04 * li, (CHAR, CHAR_L)[(i + li) % 2], n=4, ph=0.5, caps=True, tint=rng.uniform(0.95, 1.05))
            logs += 1
            if li == 0:
                ends.append((c + d * L / 2, d))
            else:
                axes.append((A, B))
    for k in range(3):
        e, d = ends[k * 2]
        block(p, e.x + d.x * 0.1, e.y + d.y * 0.1, e.z - 0.4, 0.8, 0.8, 0.8, EMBER if k % 2 else EMBER_R, rng, taper=0.8, yaw_deg=20, jit=0.0, tint=1.0)
    tw = 0
    for k in range(8):                                               # twigs sprout from the axis of the upper logs (base inside the log, tip standing proud)
        A, B = axes[k % len(axes)]
        t = 0.25 + 0.5 * ((k // len(axes)) * 0.5 + (k % 3) * 0.2)
        q = A + (B - A) * min(t, 0.85)
        a = math.atan2((B - A).y, (B - A).x) + math.radians(90 * (1 if k % 2 else -1) + rng.uniform(-25, 25))
        spike(p, q, dirv(a, math.radians(rng.uniform(40, 55))), rng.uniform(1.2, 1.6), 0.14, CHAR_L, n=3)
        tw += 1
    p.info = dict(logs=logs, twigs=tw, embers=3)
    return p


def crop_rows(rng, nrows, length, per_row, pitch, mode):
    """Soil ridges. mode burnt: charred broken stalks (every 4th ends in an orange cube). mode trampled: flat green-brown stalk bundles and a few bent upright stalks."""
    p = Part()
    cnt = ember = 0
    for j in range(nrows):
        y = (j - (nrows - 1) / 2) * pitch
        block(p, 0, y, 0, length, 1.6, 0.4, SOIL, rng, taper=0.85, yaw_deg=1.5, jit=0.04, tint=rng.uniform(0.95, 1.04))
        for i in range(per_row):
            x = -length / 2 + 0.7 + (length - 1.4) * i / (per_row - 1)
            yy = y + rng.uniform(-0.3, 0.3)
            if mode == "burnt":
                h1, h2 = rng.uniform(0.45, 0.75), rng.uniform(0.25, 0.45)
                lx = rng.uniform(-0.1, 0.1)
                m = Vector((x + lx, yy, 0.3 + h1))
                seg(p, (x, yy, 0.3), m, 0.14, 0.11, STALK_C, n=3, ph=0.3 * (i % 3))
                t = m + Vector((rng.uniform(0.2, 0.45) * (1 if i % 2 else -1), rng.uniform(-0.1, 0.1), h2))
                seg(p, m, t, 0.11, 0.07, CHAR_L, caps=True, n=3)
                cnt += 1
                if (i + j) % 4 == 0 and ember < 3 + nrows:
                    block(p, t.x, t.y, t.z - 0.15, 0.34, 0.34, 0.34, EMBER if ember % 2 else EMBER_R, rng, taper=0.8, yaw_deg=25, jit=0.0, tint=1.0)
                    ember += 1
            else:
                a = math.radians(rng.uniform(-35, 35) + (90 if i % 3 == 0 else 0))
                zc = 0.42 + (0.07 if i % 2 else 0.0)
                rot = Matrix.Rotation(a, 3, "Z") @ Matrix.Rotation(math.radians(rng.uniform(-5, 5)), 3, "Y")
                obox(p, (x, yy, zc), (rng.uniform(0.75, 1.0), rng.uniform(0.2, 0.3), 0.12), rot, CROP_G[(i + j) % 3], tint=rng.uniform(0.92, 1.06))
                cnt += 1
                if i % 4 == 2:
                    seg(p, (x + 0.2, yy, 0.35), (x + 0.5, yy, 0.35 + 0.9), 0.1, 0.08, CROP_G[1], n=3, ph=0.3)
                    seg(p, (x + 0.5, yy, 1.25), (x + 1.1, yy + 0.1, 1.35), 0.08, 0.06, CROP_G[0], n=3, caps=True)
                    ember += 1
    info = dict(rows=nrows, stalks=cnt, embers=ember) if mode == "burnt" else dict(rows=nrows, bundles=cnt, upright=ember)
    p.info = info
    return p


def build_burnt_crops_a(rng):
    return crop_rows(rng, 4, 11.0, 11, 2.7, "burnt")


def build_burnt_crops_b(rng):
    return crop_rows(rng, 3, 8.6, 9, 2.6, "burnt")


def build_trampled_a(rng):
    return crop_rows(rng, 4, 12.0, 12, 2.8, "trampled")


def build_trampled_b(rng):
    return crop_rows(rng, 3, 10.0, 10, 2.8, "trampled")


# ------------------------------------------------------------------ table
def tree_col(width, th):
    return ("Hull", "trunk", [width, width, th], [0, 0, round(th / 2, 2)])


def asset(fn, seed, tris, summary, tags, ground, slope, spacing, with_, density, realm="orc", collision=None, note=None, cat="vegetation"):
    return dict(fn=fn, seed=seed, tris=tris, summary=summary, tags=["toy"] + tags + [realm], ground=ground, slope=slope, spacing=spacing, with_=with_, density=density,
                realms=[realm], collision=collision, collision_note=note, cat=cat)


O = "env-toy-orc-"
W = "env-toy-war-"
ASSETS = {
    O + "ash-grass-a": asset(build_ash_grass_a, 501, 250, "Toy orc ash grass A: medium tuft of {blades} chunky grey-brown blades, dark at the root and pale ash at the tips, about {W} x {D} studs and {H} tall.",
        ["grass", "ash", "tuft", "dry", "burnt", "scatter"], "ash, dirt, ashlands", 35, 1.5, [O + "ash-grass-b", O + "ash-scrub-a"], [4, 14]),
    O + "ash-grass-b": asset(build_ash_grass_b, 502, 300, "Toy orc ash grass B: short tuft of {blades} grey-brown blades, {heads} of them ending in a small tan seed block, about {W} x {D} studs and {H} tall.",
        ["grass", "ash", "tuft", "seed", "dry", "burnt", "scatter"], "ash, dirt, ashlands", 35, 1.5, [O + "ash-grass-a", O + "ash-fern-a"], [4, 14]),
    O + "ash-grass-c": asset(build_ash_grass_c, 503, 250, "Toy orc ash grass C: long lazy tuft of {blades} leaning grey-brown blades, about {W} x {D} studs and {H} tall.",
        ["grass", "ash", "tuft", "long", "lazy", "burnt", "scatter"], "ash, dirt, ashlands", 35, 2, [O + "ash-grass-a", O + "ember-reeds-a"], [3, 10]),
    O + "ash-fern-a": asset(build_ash_fern, 504, 600, "Toy orc ash fern A: withered fern of {fronds} arching dry grey-brown fronds with {leaflets} leaflets and a dry tan tip on every frond, about {W} x {D} studs and {H} tall.",
        ["fern", "withered", "ash", "dry", "burnt", "scatter"], "ash, dirt, ashlands", 30, 2, [O + "ash-grass-b", O + "ash-scrub-a"], [2, 8]),
    O + "ash-scrub-a": asset(build_ash_scrub_a, 505, 350, "Toy orc ash scrub A: {stems} grey bent stems with {leaves} dry yellow-brown leaf blocks, about {W} x {D} studs and {H} tall.",
        ["scrub", "bush", "shrub", "ash", "dry", "burnt"], "ash, dirt, ashlands", 30, 5, [O + "ash-scrub-b", O + "ash-grass-a"], [1, 4]),
    O + "ash-scrub-b": asset(build_ash_scrub_b, 506, 500, "Toy orc ash scrub B: bigger scrub of {stems} grey bent stems with {leaves} dry yellow-brown leaf blocks, about {W} x {D} studs and {H} tall.",
        ["scrub", "bush", "shrub", "ash", "dry", "burnt", "large"], "ash, dirt, ashlands", 30, 7, [O + "ash-scrub-a", O + "ember-thorn-b"], [1, 3]),
    O + "bone-thorns-a": asset(build_bone_thorns, 507, 150, "Toy orc bone thorns A: a dark ash mound with {spikes} pale bone spikes (three tall ones in the middle, six on the shoulder, four low on the rim), about {W} x {D} studs and {H} tall.",
        ["thorns", "bone", "spikes", "dark", "decorative"], "ash, dirt, ashlands, orc settlements", 25, 4, [O + "thorn-tree-a", O + "ember-crust-a"], [1, 3]),
    O + "cinder-litter-a": asset(build_cinder_litter, 508, 450, "Toy orc cinder litter A: low ash disc with {cinders} flat charcoal cinder leaves and {embers} orange-red ember flecks, about {W} x {D} studs and {H} tall.",
        ["litter", "cinder", "ash", "ground-cover", "flat", "burnt", "scatter"], "ash, dirt, ashlands", 35, 3, [O + "ash-grass-a", O + "ember-crust-a"], [2, 8]),
    O + "ember-bloom-a": asset(build_ember_bloom, 509, 750, "Toy orc ember bloom A: patch of {blooms} six-petal orange and gold flowers ({petals} petals) on dark stems with dark leaves and four low charcoal blades, about {W} x {D} studs and {H} tall.",
        ["flower", "ember", "orange", "gold", "burnt", "scatter"], "ash, dirt, lava margins", 30, 2, [O + "fire-poppy-a", O + "ember-thorn-a"], [2, 6]),
    O + "ember-crust-a": asset(build_ember_crust, 510, 250, "Toy orc ember crust A: {plates} low charcoal crust plates on a red-orange slab with {cracks} orange crack strips on the plates, about {W} x {D} studs and {H} tall (glow-coloured, gives no light).",
        ["crust", "ember", "lava", "cracks", "ground-cover", "flat", "scatter"], "ash, lava margins", 20, 6, [O + "ember-reeds-a", O + "cinder-litter-a"], [1, 3]),
    O + "ember-reeds-a": asset(build_ember_reeds, 511, 350, "Toy orc ember reeds A: clump of {blades} tall dark strap leaves with orange tips and {pods} stems with ember-red pods, about {W} x {D} studs and {H} tall.",
        ["reeds", "ember", "dark", "dry", "lava", "scatter"], "lava margins, ash marsh", 15, 3, [O + "ember-crust-a", O + "ash-grass-c"], [1, 4]),
    O + "ember-thorn-a": asset(build_ember_thorn_a, 512, 600, "Toy orc ember thorn A: tangle of {canes} dark bent canes with {thorns} bone thorns, {leaves} dry leaf blocks, {pods} ember pods and {flowers} orange flowers, about {W} x {D} studs and {H} tall.",
        ["thorn", "bush", "shrub", "ember", "dark", "pods"], "ash, dirt, ashlands", 30, 4, [O + "ember-bloom-a", O + "ember-thorn-b"], [1, 4]),
    O + "ember-thorn-b": asset(build_ember_thorn_b, 513, 800, "Toy orc ember thorn B: bigger tangle of {canes} dark bent canes with {thorns} bone thorns, {leaves} dry leaf blocks, {pods} ember pods and {flowers} orange flowers, about {W} x {D} studs and {H} tall.",
        ["thorn", "bush", "shrub", "ember", "dark", "pods", "large"], "ash, dirt, ashlands", 30, 6, [O + "ember-thorn-a", O + "ash-scrub-b"], [1, 3]),
    O + "ember-thorn-c": asset(build_ember_thorn_c, 514, 950, "Toy orc ember thorn C: big tangle of {canes} dark bent canes with {thorns} bone thorns, {leaves} dry leaf blocks, {pods} ember pods and {flowers} orange flowers, about {W} x {D} studs and {H} tall.",
        ["thorn", "bush", "shrub", "ember", "dark", "pods", "large"], "ash, dirt, ashlands", 30, 8, [O + "ember-thorn-b", O + "thorn-tree-a"], [0, 2]),
    O + "fire-poppy-a": asset(build_fire_poppy, 515, 450, "Toy orc fire poppy A: patch of {poppies} red cups with dark-red insides and orange centres on dark stems over a ring of dry yellow-brown leaves, about {W} x {D} studs and {H} tall.",
        ["flower", "poppy", "red", "fire", "burnt", "scatter"], "ash, dirt, ashlands", 30, 2, [O + "ember-bloom-a", O + "ash-grass-b"], [2, 6]),
    O + "thorn-tree-a": asset(build_thorn_tree, 516, 750, "Toy orc thorn tree A: twisting dark purple trunk {trunk} studs wide at the ground with four forked branches, {thorns} bone thorns and {stars} ember-red star leaves, about {W} x {D} studs and {H} tall.",
        ["tree", "thorn", "purple", "twisted", "ember", "bare"], "ash, dirt, ashlands, orc settlements", 25, 14, [O + "bone-thorns-a", O + "ember-thorn-c"], [0, 1],
        collision=tree_col(4.4, 6.8), note=trunk_note([4.4, 4.4, 6.8], "the root flare, upper trunk, branches, thorns and star leaves")),
    W + "ash-patch-human-a": asset(build_ash_patch_human, 521, 500, "Toy war ash patch (human land) A: flat ash-grey patch with {chips} charcoal chips, {sticks} charred sticks and {embers} orange-red ember flecks, about {W} x {D} studs and {H} tall.",
        ["patch", "ash", "burnt", "war", "flat", "sticks", "scatter"], "grass, dirt, human land", 35, 4, [W + "branch-pile-a", W + "burnt-bush-a"], [1, 4], realm="human"),
    W + "ash-patch-dwarf-a": asset(build_ash_patch_dwarf, 522, 400, "Toy war ash patch (dwarf land) A: flat sooty snow patch with {chips} charcoal chips and {sticks} charred sticks, about {W} x {D} studs and {H} tall.",
        ["patch", "ash", "snow", "soot", "burnt", "war", "flat", "sticks", "scatter"], "snow, mountain slope, dwarf land", 35, 4, ["env-toy-dwarf-snow-grass-a", "env-toy-dwarf-pine-litter-a"], [1, 4], realm="dwarf"),
    W + "ash-patch-elf-a": asset(build_ash_patch_elf, 523, 450, "Toy war ash patch (elf land) A: flat ashen moss patch with {chips} charcoal chips, {sticks} charred sticks and {embers} orange-red ember flecks, about {W} x {D} studs and {H} tall.",
        ["patch", "ash", "moss", "burnt", "war", "flat", "sticks", "scatter"], "forest floor, elf land", 35, 4, ["env-toy-elf-silver-grass-a", "env-toy-elf-glow-moss-a"], [1, 4], realm="elf"),
    W + "branch-pile-a": asset(build_branch_pile, 524, 250, "Toy war branch pile A: heap of {logs} charred logs in three layers with {twigs} twigs and {embers} orange-red ember ends, about {W} x {D} studs and {H} tall.",
        ["branches", "pile", "charred", "burnt", "war", "scatter"], "grass, dirt, ash", 25, 4, [W + "ash-patch-human-a", W + "burnt-bush-a"], [0, 2], realm="human"),
    W + "burnt-bush-a": asset(build_burnt_bush, 525, 550, "Toy war burnt bush A: {stems} blackened forked stems with {leaves} dry dark leaf blocks and {embers} orange ember tips, about {W} x {D} studs and {H} tall.",
        ["bush", "shrub", "burnt", "charred", "war", "blackened"], "grass, dirt, human land", 30, 5, [W + "burnt-hedge-a", W + "ash-patch-human-a"], [1, 3], realm="human"),
    W + "burnt-crops-a": asset(build_burnt_crops_a, 526, 900, "Toy war burnt crops A: {rows} soil rows with {stalks} charred broken stalks, {embers} ending in an orange ember cube, about {W} x {D} studs and {H} tall.",
        ["crops", "burnt", "stubble", "farm", "war", "rows"], "farmland, human land", 10, 6, [W + "burnt-crops-b", W + "trampled-crops-a"], [0, 1], realm="human"),
    W + "burnt-crops-b": asset(build_burnt_crops_b, 527, 600, "Toy war burnt crops B: shorter patch of {rows} soil rows with {stalks} charred broken stalks, {embers} ending in an orange ember cube, about {W} x {D} studs and {H} tall.",
        ["crops", "burnt", "stubble", "farm", "war", "rows", "short"], "farmland, human land", 10, 6, [W + "burnt-crops-a", W + "trampled-crops-b"], [0, 1], realm="human"),
    W + "burnt-hedge-a": asset(build_burnt_hedge, 528, 1050, "Toy war burnt hedge A: row of {stems} blackened forked stems on a soil ridge with {leaves} dry dark leaf blocks and {embers} orange ember tips, about {W} x {D} studs and {H} tall.",
        ["hedge", "burnt", "charred", "war", "blackened", "row"], "farmland edge, human land", 15, 6, [W + "burnt-bush-a", W + "burnt-crops-a"], [0, 1], realm="human"),
    W + "trampled-crops-a": asset(build_trampled_a, 529, 950, "Toy war trampled crops A: {rows} soil rows with {bundles} flattened green-brown stalk bundles and {upright} bent upright stalks, about {W} x {D} studs and {H} tall.",
        ["crops", "trampled", "flattened", "farm", "war", "rows"], "farmland, human land", 10, 6, [W + "trampled-crops-b", W + "burnt-crops-a"], [0, 1], realm="human"),
    W + "trampled-crops-b": asset(build_trampled_b, 530, 600, "Toy war trampled crops B: shorter patch of {rows} soil rows with {bundles} flattened green-brown stalk bundles and {upright} bent upright stalks, about {W} x {D} studs and {H} tall.",
        ["crops", "trampled", "flattened", "farm", "war", "rows", "short"], "farmland, human land", 10, 6, [W + "trampled-crops-a", W + "burnt-crops-b"], [0, 1], realm="human"),
}


def _fill_summary(cfg):
    """Build once to read size and counts: the summary states the built numbers."""
    import random
    part = settle(cfg["fn"](random.Random(cfg["seed"])))
    pts = [q for f, _ in part.faces for q in f]
    size = [max(q[i] for q in pts) - min(q[i] for q in pts) for i in range(3)]
    info = dict(getattr(part, "info", {}))
    if "trunk" not in info and cfg["collision"]:
        info["trunk"] = "4.6"
    cfg["summary"] = cfg["summary"].format(W=f"{size[0]:.1f}", D=f"{size[1]:.1f}", H=f"{size[2]:.1f}", **info)


for _cfg in ASSETS.values():
    _fill_summary(_cfg)
    _cfg["fn"] = (lambda f: lambda rng: settle(f(rng)))(_cfg["fn"])
    _cfg.setdefault("collision_note", None)
    _cfg.setdefault("review_text", "Four-view renders (coloured with the vertex colours) not reviewed yet; owner review pending.")


apply_records(ASSETS)


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
