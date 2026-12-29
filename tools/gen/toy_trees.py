"""Toy trees: 30 replacement-set trees (broadleaf and conifer, three sizes, five seasons) in the shapes of the owner-approved concept sheet.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_trees.py -- [--only id,id] [--list] [--sidecars-only]
  node tools/assets.mjs prepare <id>          (never `assets build`)

Ids: env-toy-{broadleaf|conifer}-{small|medium|large}-{summer|spring|autumn|snow|burnt}. Uploaded 2026-12-29 (ids from tools/gen/toy_upload_records.py TREES), see docs/TOY-VEGETATION-REPLACEMENTS.md.
Shapes (looked at and ported, nothing traced): broadleaf = forked faceted trunk with four root blocks, five main and three upward limbs with side
twigs, hexagonal rounded leaf lumps (one jitter per lump shared by all seasons); conifer = seven-sided stacked tiers on a tall trunk with an apex cone.
One skeleton per kind: the three sizes are the same geometry scaled to the brief heights (broadleaf 13 / 27 / 38, conifer 14 / 26 / 45 studs), the
five seasons only change colour and season parts, so the trunk (and its box proxy, computed from the built trunk faces) is identical across the
seasons of one size. The burnt trees (stronger than the concept): broken limbs with splintered tips and forks, stubs, a splintered snag top,
charred leaf remnants (broadleaf) or tattered tier sectors with bare limbs between them (conifer), ember paint spots (colour only, no light).
Pivot: ground centre, nothing below z = 0. Summaries are templates filled with counts and the size of the built geometry.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403
from toy_nature import trunk_note  # noqa: E402
from toy_nature_races import BLOSSOM, BLOSSOM_DARK, BLOSSOM_LIGHT, SNOW  # noqa: E402

GENERATOR = "tools/gen/toy_trees.py"
REALMS = []

# ------------------------------------------------------------------ palettes (sRGB hex)
CHAR = [("#2B2523", "#3A322F", "#1E1A19"), ("#352D2A", "#463C38", "#241E1C")]
CHAR_CROWN = [("#2E2B2A", "#47413E", "#222020"), ("#4A4542", "#625C58", "#33302E")]
EMBER = ("#FF7A1F", "#FFC15A", "#D94F10")
SPLINT = ("#8A7357", "#A58C6B", "#665440")                       # pale scorched wood at a break
WINTER_LEAF = [("#4B6A47", "#5E7F58", "#3A5438"), ("#56704A", "#6C8860", "#41573C"), ("#5F6E4A", "#76865A", "#48553A")]
SPRING_GREEN = [("#7CC04A", "#98DA5E", "#5F9E38"), ("#68B040", "#86CC52", "#4E8A30")]
PINK = [BLOSSOM, BLOSSOM_LIGHT, BLOSSOM_DARK, ("#F6D2E6", "#FFF0F8", "#D2A6C0")]
FRESH = ("#9ADB52", "#B8F070", "#76B03C")
CONE = ("#7A4A2A", "#93613A", "#5A3620")
SEASONS = ["summer", "spring", "autumn", "snow", "burnt"]
SIZES = ["small", "medium", "large"]
HEIGHT = {"broadleaf": {"small": 13.0, "medium": 27.0, "large": 38.0}, "conifer": {"small": 14.0, "medium": 26.0, "large": 45.0}}


def V(x, y, z):
    return Vector((x, y, z))


# ------------------------------------------------------------------ shapes
def blob(p, idx, cx, cy, z0, w, h, cols, snow=False, scale=1.0):
    """Rounded leaf lump: hexagonal stacked frusta, jitter per lump index so every season has the same shape."""
    r = random.Random(1000 + idx)
    n = 6
    start = r.uniform(0, 1.0)
    mult = [r.uniform(0.88, 1.12) for _ in range(n)]
    tint = r.uniform(0.93, 1.07)
    w *= scale
    h *= scale
    prof = [(0.0, 0.74), (0.34, 1.0), (0.72, 0.95), (1.0, 0.60)]

    def rg(z, f, extra=1.0):
        out = []
        for i in range(n):
            a = start + 2 * math.pi * i / n
            rr = w / 2 * f * mult[i] * extra
            out.append(V(cx + math.cos(a) * rr, cy + math.sin(a) * rr * 0.95, z))
        return out
    rings = [rg(z0 + h * t, f) for t, f in prof]
    cen = V(cx, cy, z0 + h * 0.5)
    p.poly(rings[0], cols[2], cen, tint=tint)
    for a, b in ((0, 1), (1, 2), (2, 3)):
        if snow and a == 2:
            break
        for i in range(n):
            j = (i + 1) % n
            p.poly([rings[a][i], rings[a][j], rings[b][j], rings[b][i]], cols[0], cen, tint=tint * (1.0 if a != 1 else 1.03))
    if not snow:
        p.poly(rings[3], cols[1], cen, tint=tint)
    else:
        lip = rg(z0 + h * 0.72, 0.95, 1.12)                     # snow lip wider than the body, its top rises above the block top
        top = rg(z0 + h + 0.28, 0.5)
        p.poly(rings[3], cols[1], cen)
        for i in range(n):
            j = (i + 1) % n
            p.poly([rings[2][i], rings[2][j], rings[3][j], rings[3][i]], cols[0], cen, tint=tint)
            p.poly([lip[i], lip[j], top[j], top[i]], SNOW[0], cen)
            p.poly([lip[i], lip[j], rings[2][j], rings[2][i]], SNOW[2], V(cx, cy, z0 + h * 0.95))      # underside: hint above the lip so it faces down
        p.poly(top, SNOW[1], cen)


def branch(p, base, az, tilt, L, hw, cols, taper=0.55):
    """Tilted tapered beam from base; returns the tip."""
    rot = Matrix.Rotation(math.radians(az), 3, "Z") @ Matrix.Rotation(math.radians(tilt), 3, "Y")
    d = rot @ V(0, 0, 1)
    a0 = len(p.faces)
    obox(p, Vector(base) + d * L / 2, (hw, hw, L / 2), rot, cols, tint=1.0, taper=taper)
    mark(p, "limbs", a0)
    return Vector(base) + d * L


def limb(p, base, az, tilt, L, hw0, hw1, cols, rng, broken=True, tint=1.0):
    """Tapered four-sided beam; broken=True ends in a splintered snap (chisel gable plus a thin splinter). Returns (tip centre, rot, ring_top)."""
    rot = Matrix.Rotation(math.radians(az), 3, "Z") @ Matrix.Rotation(math.radians(tilt), 3, "Y")
    d, u, v = rot @ V(0, 0, 1), rot @ V(1, 0, 0), rot @ V(0, 1, 0)
    base = Vector(base)

    def rg(c, hw):
        return [c + u * sx * hw + v * sy * hw for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    b, c_t = rg(base, hw0), base + d * L
    t = rg(c_t, hw1)
    hint = base + d * L * 0.5
    p.solid(b, t, cols, hint=hint, tint=tint, caps=not broken)
    if not broken:
        return c_t, rot, t
    p.poly(b, cols[2], hint)
    big, small = hw1 * rng.uniform(2.6, 4.0), hw1 * rng.uniform(0.5, 1.2)
    a_pt = (t[0] + t[3]) / 2 + d * big
    b_pt = (t[1] + t[2]) / 2 + d * small
    p.poly([t[0], t[1], b_pt, a_pt], SPLINT[0], hint)
    p.poly([t[3], t[2], b_pt, a_pt], SPLINT[1], hint)
    p.poly([t[0], t[3], a_pt], SPLINT[0], hint)
    p.poly([t[1], t[2], b_pt], SPLINT[2], hint)
    s = hw1 * 0.34
    c2 = c_t + d * hw1 * 0.15
    ring2 = [c2 + u * sx * s + v * sy * s for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    p.solid(ring2, a_pt + d * big * 0.55 - u * hw1 * 0.1, SPLINT, apex=True, caps=True, hint=c_t + d * big * 0.3)
    return c_t + d * big * 0.5, rot, t


def mark(p, kind, a):
    """Remember that faces a..now are one counted part of this kind (the exposure pruning keeps the summary counts honest)."""
    if not hasattr(p, "marks"):
        p.marks = []
    p.marks.append((kind, a, len(p.faces)))


def ember_spot(p, centre, rot, half=(0.22, 0.42, 0.5)):
    """Ember paint spot: a small flat box half sunk in a charred surface (colour only, it gives no light)."""
    a = len(p.faces)
    obox(p, centre, half, rot, EMBER, tint=1.0)
    mark(p, "embers", a)


def scaled(part, s, s_trunk=None):
    """Scale about the ground centre; the first `part.ntrunk` faces (trunk and root blocks) take s_trunk so the trunk is the same in every season."""
    out = Part()
    nt = getattr(part, "ntrunk", 0)
    for fi, (pts, cols) in enumerate(part.faces):
        k = s_trunk if (s_trunk is not None and fi < nt) else s
        out.faces.append(([q * k for q in pts], cols))
    return out


# ------------------------------------------------------------------ broadleaf (one skeleton, five seasons)
BR_MAIN = [(9.0, 20, 52, 9.0), (11.5, 95, 40, 8.0), (10.2, 165, 55, 9.0), (12.4, 235, 38, 8.0), (13.4, 310, 46, 7.5)]
BR_UP = [(14.8, 60, 26, 5.5), (15.2, 190, 28, 5.5), (14.6, 290, 24, 5.5)]
BR_HCOL = 9.0                                                    # the trunk proxy reaches the first main limb


def broad_tree(season):
    p = Part()
    burnt = season == "burnt"
    rng = random.Random(5)
    bark = CHAR if burnt else (BARK, BARK_DARK)
    yaw = math.radians(6)
    facet_trunk(p, 0.0, 3.4, 3.3, 2.5, 0, 0, yaw, bark[1], rng, None, 0.3)
    facet_trunk(p, 3.2, 10.0, 2.5, 2.1, 0.0, 0.0, yaw, bark[0], rng, None)
    facet_trunk(p, 9.8, 17.5, 2.1, 1.6, 0.2, -0.1, yaw + 0.05, bark[1], rng, None)
    tv = [q for f, _ in p.faces for q in f if q.z <= BR_HCOL + 1e-6]                    # the three trunk segments built so far
    p.proxy = (max(q.x for q in tv) - min(q.x for q in tv), max(q.y for q in tv) - min(q.y for q in tv), BR_HCOL)
    for k, ang in enumerate((15, 105, 195, 285)):                                      # root blocks, resting on z = 0
        a = math.radians(ang + 7 * (k - 1.5))
        tl = math.radians(3.0)                                                          # tilted 3 degrees about its width: the bottom is not coplanar with the trunk base
        obox(p, (math.cos(a) * 3.4, math.sin(a) * 3.4, 1.1 * math.cos(tl) + 2.5 * math.sin(tl) + 1e-4), (2.5, 1.5, 1.1),
             Matrix.Rotation(a, 3, "Z") @ Matrix.Rotation(tl, 3, "Y"), bark[k % 2], tint=1.0)
    if burnt:
        for (x, y, z, hz) in ((0.0, -2.9, 5.0, 1.5), (0.7, -2.5, 9.6, 1.1), (0.4, -2.1, 13.8, 0.9)):    # ember cracks on the trunk front (part of the trunk group)
            ember_spot(p, V(x, y, z), Matrix.Rotation(0.0, 3, "Z"), (0.32, 0.3, hz))
    p.ntrunk = len(p.faces)                                                              # trunk and root blocks: scaled with the same factor in every season
    info = dict(lumps=0, blossoms=0, limbs=0, stubs=0, remnants=0, embers=3 if burnt else 0, splinters=0)
    tips = []
    if not burnt:
        for i, (zb, az, tilt, L) in enumerate(BR_MAIN):
            a = math.radians(az)
            base = (math.cos(a) * 1.0, math.sin(a) * 1.0, zb)
            tips.append(branch(p, base, az, tilt, L, 0.95, bark[i % 2]))
            mid = Vector(base) + (tips[-1] - Vector(base)) * 0.55
            branch(p, mid, az + 40 * (1 if i % 2 else -1), tilt + 22, 4.2, 0.45, bark[(i + 1) % 2], 0.5)
        ups = [branch(p, (math.cos(math.radians(az)) * 0.6, math.sin(math.radians(az)) * 0.6, zb), az, tilt, L, 0.7, bark[i % 2])
               for i, (zb, az, tilt, L) in enumerate(BR_UP)]
        info["limbs"] = len(BR_MAIN) * 2 + len(BR_UP)
        lumps = []
        for k, t in enumerate(tips):
            a = math.atan2(t.y, t.x)
            out = V(math.cos(a), math.sin(a), 0)
            side = V(-out.y, out.x, 0)
            lumps.append((t.x, t.y, t.z - 2.6, 8.8, 6.4))
            lumps.append((t.x + side.x * 4.6 + out.x * 1.0, t.y + side.y * 4.6 + out.y * 1.0, t.z - 3.8, 5.6, 4.6))
            lumps.append((t.x - side.x * 4.2 + out.x * 2.0, t.y - side.y * 4.2 + out.y * 2.0, t.z - 4.6, 5.0, 4.2))
        for u in ups:
            lumps.append((u.x, u.y, u.z - 2.0, 7.4, 5.6))
        lumps += [(0.6, -0.4, 17.6, 8.6, 5.4), (-1.6, 1.4, 21.4, 6.0, 4.4), (1.8, 2.2, 14.2, 7.0, 4.4), (-2.4, -2.6, 13.4, 6.4, 4.2)]
        if season == "summer":
            pal = [LEAF_DARK, LEAF, LEAF_LIGHT, LEAF]
        elif season == "spring":
            pal = [PINK[0], PINK[1], SPRING_GREEN[0], PINK[2], PINK[3], SPRING_GREEN[1]]
        elif season == "autumn":
            pal = [LEAF_AUTUMN[0], LEAF_AUTUMN[2], LEAF_AUTUMN[1], LEAF_AUTUMN[0], LEAF_AUTUMN[2]]
        else:
            pal = WINTER_LEAF
        groups = []
        r2 = random.Random(77)
        for i, (cx, cy, z0, w, h) in enumerate(lumps):
            g0 = len(p.faces)
            blob(p, i, cx, cy, z0, w, h, pal[i % len(pal)], snow=(season == "snow"))
            mark(p, "lumps", g0)
            if season == "spring":                                                      # blossom clusters: three white and pink blocks sitting on every lump
                a0 = r2.uniform(0, 6.28)
                for k, (sz, hz) in enumerate(((1.35, 0.95), (1.0, 0.75), (0.75, 0.6))):
                    a = a0 + k * 2.1
                    rr = 0.17 * w if k else 0.0
                    b0 = len(p.faces)
                    block(p, cx + math.cos(a) * rr, cy + math.sin(a) * rr, z0 + h * 0.95 - 0.3 - 0.13 * k, sz, sz, hz + 0.3 + 0.13 * k,
                          PETAL_WHITE if (i + k) % 2 else PINK[3], r2, taper=0.8, jit=0.0)
                    mark(p, "blossoms", b0)
                    info["blossoms"] += 1
            groups.append((g0, len(p.faces)))
        info["lumps"] = len(lumps)
        p.groups = groups
        return finish(p, info, season, "broadleaf")
    # ---- burnt: broken limbs with splintered tips, forks, stubs, a splintered snag top, charred remnants, ember paint spots
    rb = random.Random(31)
    facet_trunk(p, 16.0, 20.8, 1.55, 1.1, 0.2, -0.1, yaw + 0.05, bark[0], random.Random(6), None, 0.12)       # the snag continues above the old fork
    for (x, y, h0, s0), yw in zip(((0.0, 0.0, 2.6, 0.62), (0.62, 0.32, 1.6, 0.5), (-0.45, 0.35, 1.1, 0.45)), (0.0, 0.6, 1.2)):      # three splinters on the snag top, turned against each other
        cw, sw = math.cos(yw), math.sin(yw)
        ring = [V(0.2 + x + (sx * cw - sy * sw) * s0, -0.1 + y + (sx * sw + sy * cw) * s0, 20.5 - 0.15 * h0) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        p.solid(ring, V(0.2 + x * 0.6, -0.1 + y * 0.6, 20.8 + h0), SPLINT, apex=True, caps=True, hint=V(0.2 + x * 0.8, -0.1 + y * 0.8, 20.5 + 0.4 * h0))
        info["splinters"] += 1
    fracs = [1.0, 0.8, 0.95, 0.72, 1.0]
    remnant_at = []
    for i, (zb, az, tilt, L) in enumerate(BR_MAIN):
        a = math.radians(az)
        base = (math.cos(a) * 1.0, math.sin(a) * 1.0, zb)
        f = fracs[i]
        tip, rot, _ = limb(p, base, az, tilt, L * f, 1.2, 1.2 * (1 - 0.45 * f), bark[i % 2], rb)
        info["limbs"] += 1
        info["splinters"] += 2
        d = rot @ V(0, 0, 1)
        mid = Vector(base) + d * L * f * 0.55                                           # fork: a second, shorter broken limb
        _, rot2, _ = limb(p, mid, az + 55 * (1 if i % 2 else -1), tilt + 22, L * f * 0.7, 0.75, 0.45, bark[(i + 1) % 2], rb)
        info["limbs"] += 1
        info["splinters"] += 2
        ember_spot(p, Vector(base) + d * L * f * 0.82 + (rot @ V(1, 0, 0)) * 0.95 * (1 - 0.45 * f * 0.82), rot)
        info["embers"] += 1
        if i in (0, 2, 4):
            remnant_at.append(Vector(base) + d * L * f * 0.9)
    for i, (zb, az, tilt, L) in enumerate(BR_UP):
        f = (0.8, 1.0, 0.6)[i]
        a = math.radians(az)
        tip, rot, _ = limb(p, (math.cos(a) * 0.6, math.sin(a) * 0.6, zb), az, tilt, L * f, 0.7, 0.7 * (1 - 0.4 * f), bark[i % 2], rb)
        info["limbs"] += 1
        info["splinters"] += 2
        if i == 1:
            remnant_at.append(tip - rot @ V(0, 0, 1) * 1.0)
    for (zb, az, tilt, L) in ((4.6, 40, 70, 3.9), (6.4, 150, 75, 3.5), (7.8, 262, 68, 4.1), (12.0, 330, 72, 3.4), (13.5, 130, 70, 3.2)):
        a = math.radians(az)
        tip, rot, _ = limb(p, (math.cos(a) * 0.3, math.sin(a) * 0.3, zb), az, tilt, L, 0.65, 0.42, bark[1], rb)
        info["stubs"] += 1
        info["splinters"] += 2
    for k, c in enumerate(remnant_at):                                                  # small charred leaf remnants hugging the limb ends
        sc = 0.4 if k % 2 == 0 else 0.34
        r0 = len(p.faces)
        blob(p, 100 + k, c.x, c.y, c.z - 0.5 * 6.4 * sc, 8.8, 6.4, CHAR_CROWN[k % 2], scale=sc)
        mark(p, "remnants", r0)
        info["remnants"] += 1
        ember_spot(p, c + V(0.5 * (k - 1), 0.4, 6.4 * sc * 0.45 + 0.25), Matrix.Rotation(0.5 * k, 3, "Z"), (0.4, 0.4, 0.3))
        info["embers"] += 1
    return finish(p, info, season, "broadleaf")


# ------------------------------------------------------------------ conifer
CO_TIERS = [(4.0, 8.8, 6.0), (6.9, 7.6, 5.6), (10.9, 6.5, 5.2), (14.6, 5.4, 4.8), (17.9, 4.2, 4.4)]
CO_APEX = (20.6, 3.1, 28.0)
TT = 24.4                                                       # burnt conifer: top of the broken snag piece
CO_HCOL = 6.2                                                   # the trunk proxy reaches the first tier


def tring(z, r, n, yaw, mult, scale=1.0):
    return [V(math.cos(yaw + 2 * math.pi * i / n) * r * mult[i] * scale, math.sin(yaw + 2 * math.pi * i / n) * r * mult[i] * scale, z) for i in range(n)]


def conifer(season):
    p = Part()
    burnt = season == "burnt"
    n = 7
    rng = random.Random(9)
    facet_trunk(p, 0.0, 22.6 if burnt else 25.0, 1.9, 1.05 if burnt else 0.8, 0, 0, 0.0, CHAR[0] if burnt else BARK, rng, None, 0.1)
    tv = [q for f, _ in p.faces for q in f if q.z <= CO_HCOL + 1e-6]
    zlo = min(q.z for q in tv)
    tv = [q for q in tv if q.z <= zlo + 1e-6]                                          # the base ring of the trunk (widest part below the first tier)
    p.proxy = (max(q.x for q in tv) - min(q.x for q in tv), max(q.y for q in tv) - min(q.y for q in tv), CO_HCOL)
    p.ntrunk = len(p.faces)
    info = dict(tiers=0, blossoms=0, cones=0, limbs=0, sectors=0, splinters=0, embers=0)
    f = 0.42
    rb = random.Random(41)
    for i, (z0, r, h) in enumerate(CO_TIERS):
        rr = random.Random(300 + i)
        mult = [rr.uniform(0.86, 1.1) for _ in range(n)]
        yaw = math.radians(25.7 * (i % 2) + 8 * i)
        if burnt:
            tattered_tier(p, info, i, z0, r, h, n, yaw, mult, rb)
            continue
        info["tiers"] += 1
        bot = tring(z0, r, n, yaw, mult)
        midr = r * (1 - 0.55 * f)
        mid = tring(z0 + h * f, midr, n, yaw, mult)
        top = tring(z0 + h, r * 0.45, n, yaw, mult)
        if season == "summer":
            skirt, body = SPRUCE_DARK, SPRUCE
        elif season == "spring":
            skirt, body = FRESH, SPRUCE
        elif season == "autumn":
            skirt = ("#E0A42A", "#F2C440", "#B07A1C") if i % 2 == 0 else ("#C8601E", "#DD7C30", "#98441A")
            body = ("#5C7030", "#78903C", "#485A26") if i % 3 != 1 else ("#8A7A2C", "#A8963A", "#6C5E22")
        else:
            skirt, body = ("#2B6A3A", "#3C8238", "#205A2C"), SPRUCE_DARK
        hint = V(0, 0, z0 + h * 0.3)
        p.solid(bot, mid, skirt, hint=hint, caps=False)
        p.poly(bot, skirt[2], hint)
        if season == "snow":
            lip = tring(z0 + h * f, midr, n, yaw, mult, 1.07)
            stop = tring(z0 + h + 0.18, r * 0.45, n, yaw, mult, 1.04)
            sh = V(0, 0, z0 + h * 0.7)
            for k in range(n):
                j = (k + 1) % n
                p.poly([lip[k], lip[j], stop[j], stop[k]], SNOW[0], sh)
                p.poly([lip[k], lip[j], mid[j], mid[k]], SNOW[2], sh)
            p.poly(stop, SNOW[1], sh)
        else:
            p.solid(mid, top, body, hint=V(0, 0, z0 + h * 0.6), caps=True)
        if season == "spring":                                                          # blossom clusters (two blocks) on every second skirt corner
            rs = random.Random(40 + i)
            for k in range(0, n, 2):
                fac = lambda dz: 1 - 0.55 * dz / h                                   # skirt surface radius factor at height dz above the tier base
                v = V(bot[k].x * (fac(0.75) + 0.1 / r), bot[k].y * (fac(0.75) + 0.1 / r), z0 + 0.75)
                if (k // 2 + i) % 2 == 0:
                    b0 = len(p.faces)
                    block(p, v.x, v.y, v.z - 0.15, 1.2, 1.2, 0.9, PINK[0], rs, taper=0.7, jit=0.0)
                    mark(p, "blossoms", b0)
                    w2 = V(bot[(k + 1) % n].x * (fac(0.95) + 0.05 / r), bot[(k + 1) % n].y * (fac(0.95) + 0.05 / r), z0 + 0.95)
                    b0 = len(p.faces)
                    block(p, w2.x, w2.y, w2.z - 0.15, 0.85, 0.85, 0.7, PINK[3], rs, taper=0.7, jit=0.0)
                    mark(p, "blossoms", b0)
                    info["blossoms"] += 2
    if not burnt:
        z0, r, top_z = CO_APEX
        mult = [1.0] * n
        yaw = math.radians(4)
        bot = tring(z0, r, n, yaw, mult)
        c = FRESH if season == "spring" else (SPRUCE if season in ("summer", "snow") else ("#C8A02E", "#E0BA48", "#98781E"))
        if season == "snow":
            p.solid(bot, V(0, 0, top_z), SPRUCE_DARK, apex=True, hint=V(0, 0, z0 + 2), caps=True)
            sb = tring(z0 + 2.4, r * (1 - 2.4 / (top_z - z0)) * 1.12, n, yaw, mult)
            p.solid(sb, V(0, 0, top_z + 0.4), SNOW, apex=True, hint=V(0, 0, z0 + 4), caps=False)
            p.poly(sb, SNOW[2], V(0, 0, z0 + 4))
        else:
            p.solid(bot, V(0, 0, top_z), c, apex=True, caps=True, hint=V(0, 0, z0 + 2))
    else:                                                                               # broken snag top: a short trunk piece and splinters, not a clean spire
        facet_trunk(p, 20.0, TT, 1.0, 0.75, 0.0, 0.0, 0.0, CHAR[0], random.Random(8), None, 0.06)
        for (x, y, hh, s0), yw in zip(((0.0, 0.0, 3.6, 0.55), (0.45, 0.3, 2.0, 0.45), (-0.4, 0.35, 1.4, 0.4)), (0.0, 0.6, 1.2)):
            cw, sw = math.cos(yw), math.sin(yw)
            ring = [V(x + (sx * cw - sy * sw) * s0, y + (sx * sw + sy * cw) * s0, TT - 0.1 - 0.15 * hh) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            p.solid(ring, V(x * 0.6, y * 0.6, TT + 0.3 + hh), SPLINT, apex=True, caps=True, hint=V(x * 0.8, y * 0.8, TT - 0.1 + 0.4 * hh))
            info["splinters"] += 1
    return finish(p, info, season, "conifer")


def tattered_tier(p, info, i, z0, r, h, n, yaw, mult, rb):
    """Burnt tier: only some of the seven sectors survive (each a narrow wedge with ragged rim), bare broken limbs poke out where one is gone."""
    sec = 2 * math.pi / n
    present = [j for j in range(n) if rb.random() < 0.62]
    while len(present) < 3:
        present = sorted(set(present) | {rb.randrange(n)})
    cols = CHAR_CROWN[i % 2]
    for j in present:
        ac = yaw + sec * (j + 0.5)
        a0, a1 = ac - 0.4 * sec, ac + 0.4 * sec
        rad = r * mult[j] * rb.uniform(0.62, 1.0)
        ra, rb2 = rad, rad * rb.uniform(0.72, 1.0)
        dz0, dz1 = rb.uniform(0.0, 0.5), rb.uniform(0.0, 0.7)

        def P(a, rr, z):
            return V(math.cos(a) * rr, math.sin(a) * rr, z)
        bot = [P(a0, ra, z0 + dz0), P(a1, rb2, z0 + dz1), P(a1, 0.5, z0 + h * 0.3), P(a0, 0.5, z0 + h * 0.3)]
        top = [P(a0, ra * 0.56, z0 + h * 0.42 + dz0), P(a1, rb2 * 0.5, z0 + h * 0.42 + dz1), P(a1, 0.5, z0 + h * 0.85), P(a0, 0.5, z0 + h * 0.85)]
        p.solid(bot, top, cols, hint=(sum(bot, V(0, 0, 0)) + sum(top, V(0, 0, 0))) / 8)
        info["sectors"] += 1
        if (j + i) % 3 == 0:
            ember_spot(p, (bot[0] + bot[1] + top[0] + top[1]) / 4, Matrix.Rotation(0.4 * j, 3, "Z"), (0.3, 0.3, 0.3))
            info["embers"] += 1
    gone = [j for j in range(n) if j not in present]
    for j in gone[:2]:
        az = math.degrees(yaw + sec * (j + 0.5))
        limb(p, V(0, 0, z0 + h * 0.4), az, 72, r * rb.uniform(0.55, 0.85), 0.42, 0.24, CHAR[(i + j) % 2], rb)
        info["limbs"] += 1
        info["splinters"] += 2
    info["tiers"] += 1


def finish(p, info, season, kind):
    assert min(q.z for f, _ in p.faces for q in f) >= -1e-6, "a part reaches below the ground"
    p.info = info
    return p


# ------------------------------------------------------------------ scaling to the brief heights, checks
_BASE = {}


def _tri_list(pts):
    return [(pts[0], pts[i], pts[i + 1]) for i in range(1, len(pts) - 1)]


def _components(part):
    """Solids = connected components of faces sharing a vertex (the same rule the tests use)."""
    key = lambda q: (round(q.x, 3), round(q.y, 3), round(q.z, 3))
    parent = {}

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    for pts, _ in part.faces:
        for q in pts:
            parent.setdefault(key(q), key(q))
    for pts, _ in part.faces:
        r = find(key(pts[0]))
        for q in pts[1:]:
            parent[find(key(q))] = r
    comps = {}
    for fi, (pts, _) in enumerate(part.faces):
        comps.setdefault(find(key(pts[0])), []).append(fi)
    return list(comps.values())


def _inside(pt, tris):
    d = (1.0, 0.0137, 0.0291)
    hits = 0
    for a, b, c in tris:
        e1, e2 = b - a, c - a
        h = Vector(d).cross(e2)
        det = e1.dot(h)
        if abs(det) < 1e-12:
            continue
        f = 1 / det
        sv = pt - a
        u = f * sv.dot(h)
        if u < 0 or u > 1:
            continue
        q = sv.cross(e1)
        v = f * Vector(d).dot(q)
        if v < 0 or u + v > 1:
            continue
        if f * e2.dot(q) > 1e-9:
            hits += 1
    return hits % 2 == 1


def _exposure(part, comps):
    """Share of every solid's non-underside surface (four samples per triangle, 0.03 off the face) that lies outside all other solids."""
    boxes, tris = [], []
    for fis in comps:
        pts = [q for fi in fis for q in part.faces[fi][0]]
        boxes.append((min(q.x for q in pts), max(q.x for q in pts), min(q.y for q in pts), max(q.y for q in pts), min(q.z for q in pts), max(q.z for q in pts)))
        tris.append([t for fi in fis for t in _tri_list(part.faces[fi][0])])
    out = []
    for si, fis in enumerate(comps):
        total = openv = 0.0
        for fi in fis:
            for a, b, c in _tri_list(part.faces[fi][0]):
                n = (b - a).cross(c - a)
                area = n.length / 2
                if area < 1e-9:
                    continue
                n = n / (2 * area)
                if n.z < -0.7:
                    continue
                for w in ((1 / 3, 1 / 3, 1 / 3), (0.7, 0.15, 0.15), (0.15, 0.7, 0.15), (0.15, 0.15, 0.7)):
                    total += area / 4
                    q = a * w[0] + b * w[1] + c * w[2] + n * 0.03
                    hit = False
                    for oi, bx in enumerate(boxes):
                        if oi != si and bx[0] <= q.x <= bx[1] and bx[2] <= q.y <= bx[3] and bx[4] <= q.z <= bx[5] and _inside(q, tris[oi]):
                            hit = True
                            break
                    if not hit:
                        openv += area / 4
        out.append(openv / total if total else 1.0)
    return out


def prune_buried(part, limit=0.2):
    """Drop counted solids that are (nearly) hidden inside others, worst first, and fix the counts in part.info (limit is above the 15 percent the test wants: scaling moves the margin)."""
    marks = list(getattr(part, "marks", []))
    removed_total = {}
    for _ in range(60):
        comps = _components(part)
        ex = _exposure(part, comps)
        cand = sorted((e, i) for i, e in enumerate(ex) if e < limit)
        if not cand:
            break
        drop = {cand[0][1]}
        if cand[0][0] < 0.05:
            drop |= {i for e, i in cand if e < 0.05}
        dead = {fi for i in drop for fi in comps[i]}
        for kind, a, b in marks:
            if a in dead:
                removed_total[kind] = removed_total.get(kind, 0) + 1
        keep = [fi for fi in range(len(part.faces)) if fi not in dead]
        part.ntrunk = sum(1 for fi in keep if fi < part.ntrunk)
        remap = {old: new for new, old in enumerate(keep)}
        part.faces = [part.faces[fi] for fi in keep]
        marks = [(k, remap[a], remap[b - 1] + 1) for k, a, b in marks if a not in dead]
    for kind, c in removed_total.items():
        part.info[kind] = part.info.get(kind, 0) - c


def base_build(kind, season):
    k = (kind, season)
    if k not in _BASE:
        part = (broad_tree if kind == "broadleaf" else conifer)(season)
        resolve(part)
        prune_buried(part)
        _BASE[k] = part
    return _BASE[k]


def top_of(part):
    return max(q.z for f, _ in part.faces for q in f)


def build_tree(kind, size, season):
    part = base_build(kind, season)
    s = HEIGHT[kind][size] / top_of(base_build(kind, season if season in ("burnt", "snow") else "summer"))      # one factor per size (burnt and snow: their own height; snow lips lift the lumps apart, so snow was 7 percent too tall)
    ps = HEIGHT[kind][size] / top_of(base_build(kind, "summer"))          # trunk, root blocks and proxy keep the summer factor: identical across all five seasons
    out = scaled(part, s, ps)
    out.proxy = tuple(v * ps for v in part.proxy)
    out.info = dict(part.info)
    out.info["scale"] = s
    return out


def plane_pairs(part, tol):
    """Pairs of faces with parallel normals less than `tol` apart that overlap in area (coplanar or near-coplanar)."""
    fs = []
    for pts, _ in part.faces:
        n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        if n.length < 1e-9:
            continue
        n.normalize()
        fs.append((pts, n, n.dot(pts[0])))
    bad = []
    for i in range(len(fs)):
        pi, ni, di = fs[i]
        for j in range(i + 1, len(fs)):
            pj, nj, dj = fs[j]
            c = ni.dot(nj)
            if abs(c) < 0.9995 or abs(di - (dj if c > 0 else -dj)) >= tol:
                continue
            u = (pi[1] - pi[0]).normalized()
            v = ni.cross(u)
            if _overlap([(q.dot(u), q.dot(v)) for q in pi], [(q.dot(u), q.dot(v)) for q in pj]) > 1e-3:
                bad.append((i, j))
    return fs, bad


def resolve(part, tol=0.1, step=0.11):
    """Lift whole leaf lumps (with their blossoms) that share a near-coplanar horizontal plane with another solid, until none is left (tol is wider than the final one: scaling down shrinks gaps)."""
    groups = getattr(part, "groups", [])
    for _ in range(80):
        fs, bad = plane_pairs(part, tol)
        if not bad:
            return
        moved = set()
        for i, j in bad:
            g = next((k for k, (a, b) in enumerate(groups) if a <= max(i, j) < b), None)
            if g is None:
                g = next((k for k, (a, b) in enumerate(groups) if a <= min(i, j) < b), None)
            gi = next((k for k, (a, b) in enumerate(groups) if a <= min(i, j) < b), None)
            if g is None or g in moved or gi == g:
                continue
            moved.add(g)
            for pts, _ in part.faces[groups[g][0]:groups[g][1]]:
                for q in pts:
                    q.z += step
        if not moved:
            break


def check_planes(part, aid, tol=0.04):
    fs, bad = plane_pairs(part, tol)
    if bad:
        cen = lambda q: tuple(round(v, 2) for v in sum(q, Vector()) / len(q))
        raise SystemExit(f"{aid}: {len(bad)} coplanar or near-coplanar overlapping face pairs, e.g. {[(cen(fs[i][0]), len(fs[i][0]), tuple(round(v, 2) for v in fs[i][1]), cen(fs[j][0]), len(fs[j][0]), tuple(round(v, 2) for v in fs[j][1])) for i, j in bad[:3]]}")


def _overlap(A, Bp):
    """Area of the intersection of two convex polygons (Sutherland-Hodgman); the corner order may be either way round."""
    def area(P):
        return sum(P[i][0] * P[(i + 1) % len(P)][1] - P[(i + 1) % len(P)][0] * P[i][1] for i in range(len(P))) / 2
    if area(A) < 0:
        A = A[::-1]
    if area(Bp) < 0:
        Bp = Bp[::-1]
    out = A
    for i in range(len(Bp)):
        a, b = Bp[i], Bp[(i + 1) % len(Bp)]
        inp, out = out, []
        if not inp:
            break
        side = lambda q: (b[0] - a[0]) * (q[1] - a[1]) - (b[1] - a[1]) * (q[0] - a[0])
        for k in range(len(inp)):
            p1, p2 = inp[k], inp[(k + 1) % len(inp)]
            s1, s2 = side(p1), side(p2)
            if s1 >= 0:
                out.append(p1)
            if (s1 >= 0) != (s2 >= 0):
                t = s1 / (s1 - s2)
                out.append((p1[0] + (p2[0] - p1[0]) * t, p1[1] + (p2[1] - p1[1]) * t))
    return abs(area(out)) if len(out) >= 3 else 0.0


# ------------------------------------------------------------------ table
P = "env-toy-"
# triangle caps per asset, set from the estimate (broadleaf 1600-2400) and checked at generation: kind, season -> cap
CAPS = {("broadleaf", "summer"): 1450, ("broadleaf", "spring"): 2300, ("broadleaf", "autumn"): 1450, ("broadleaf", "snow"): 2100, ("broadleaf", "burnt"): 1050,
        ("conifer", "summer"): 300, ("conifer", "spring"): 700, ("conifer", "autumn"): 300, ("conifer", "snow"): 500, ("conifer", "burnt"): 750}
LOOK = {
    "broadleaf": {"summer": "green leaf lumps", "spring": "pink and green leaf lumps with white and pink blossom clusters", "autumn": "orange, red and gold leaf lumps",
                  "snow": "dull green leaf lumps", "burnt": "a charred forked trunk"},
    "conifer": {"summer": "dark green tiers", "spring": "fresh light-green tiers with pink blossom clusters", "autumn": "gold, orange and olive tiers",
                "snow": "green tiers with white snow lips and a snow-capped tip", "burnt": "a charred trunk"},
}


def summary(kind, size, season):
    if kind == "broadleaf":
        if season == "burnt":
            return ("Toy burnt broadleaf tree ({size}): charred forked trunk about {trunk} studs wide at the ground with {limbs} broken limbs (forks included) and {stubs} stubs, "
                    "{splinters} splintered break tips, {remnants} small charred leaf remnants and {embers} orange ember paint spots (colour only, no light), about {W} x {D} studs and {H} tall.")
        tail = {"summer": "", "spring": " and {blossoms} white and pink blossom blocks in clusters", "autumn": "", "snow": " with white snow caps"}[season]
        return ("Toy " + season + " broadleaf tree ({size}): faceted forked trunk about {trunk} studs wide at the ground with four root blocks, {limbs} limbs and {lumps} hexagonal "
                + LOOK[kind][season].split(" with ")[0] + tail + ", about {W} x {D} studs and {H} tall.")
    if season == "burnt":
        return ("Toy burnt conifer ({size}): charred trunk about {trunk} studs wide at the ground, five tattered tiers of {sectors} surviving charred sector wedges, {limbs} broken bare limbs, "
                "{splinters} splintered break tips (snag top included) and {embers} orange ember paint spots (colour only, no light), about {W} x {D} studs and {H} tall.")
    tail = {"summer": "", "spring": " with {blossoms} blossom blocks", "autumn": "", "snow": " with white snow lips"}[season]
    return ("Toy " + season + " conifer ({size}): {tiers} stacked seven-sided tiers (" + LOOK[kind][season] + ")" + tail
            + " and a seven-sided apex cone on a trunk about {trunk} studs wide at the ground, about {W} x {D} studs and {H} tall.")


def make_fn(kind, size, season, aid):
    def fn(rng):
        part = build_tree(kind, size, season)
        check_planes(part, aid)
        return part
    return fn


def asset(kind, size, season):
    aid = f"{P}{kind}-{size}-{season}"
    part = build_tree(kind, size, season)
    w, d, h = (round(v, 2) for v in part.proxy)
    col = ("Box", "trunk", [w, d, h], [0, 0, round(h / 2, 2)])
    pts = [q for f, _ in part.faces for q in f]
    size_xyz = [max(q[i] for q in pts) - min(q[i] for q in pts) for i in range(3)]
    info = dict(part.info)
    info.update(size=size, trunk=f"{max(w, d):.1f}")
    text = summary(kind, size, season).format(W=f"{size_xyz[0]:.1f}", D=f"{size_xyz[1]:.1f}", H=f"{size_xyz[2]:.1f}", **info)
    sib = [f"{P}{kind}-{size}-{s}" for s in SEASONS if s != season][:2]
    other = f"{P}{'conifer' if kind == 'broadleaf' else 'broadleaf'}-{size}-{season}"
    tags = ["toy", "tree", kind, size, season, "forest", "scatter"] + (["burnt", "charred", "ember", "war"] if season == "burnt" else []) + (["winter"] if season == "snow" else []) \
        + (["blossom"] if season == "spring" else [])
    tags = list(dict.fromkeys(tags))                                              # no tag twice (the season word repeats)
    return dict(fn=make_fn(kind, size, season, aid), seed=800 + SIZES.index(size) * 10 + SEASONS.index(season) + (100 if kind == "conifer" else 0), tris=CAPS[(kind, season)],
                summary=text, tags=tags, ground="snow, ice" if season == "snow" else "ash, dirt, ashlands" if season == "burnt" else "grass, forest floor",
                slope=25, spacing=round({"small": 6, "medium": 11, "large": 16}[size] * (1.0 if kind == "broadleaf" else 0.7), 2), with_=sib + [other],
                density={"small": [2, 6], "medium": [1, 4], "large": [0, 2]}[size], realms=[], collision=col,
                collision_note=trunk_note([w, d, h], "the root blocks, limbs, leaf lumps and tiers" if season != "burnt" else "the root blocks, limbs, stubs, splinters and charred remnants"),
                cat="vegetation", review_text="Four-view renders (coloured with the vertex colours) not reviewed yet; owner review pending.")


ASSETS = {f"{P}{kind}-{size}-{season}": asset(kind, size, season) for kind in ("broadleaf", "conifer") for size in SIZES for season in SEASONS}
apply_records(ASSETS)
import toy_upload_records as _rec  # noqa: E402
for _aid, _cfg in ASSETS.items():                                # uploaded ids survive every regeneration (like the other toy generators)
    _cfg["roblox_ids"] = [{"type": "Model", "id": _rec.TREES[_aid], "state": "current"}]
    _cfg["status_note"], _cfg["studio_status"], _cfg["approval"] = _rec.tree_status_note(_aid), _rec.tree_studio_status(_aid), _rec.tree_approval(_aid)


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
