"""Toy vegetation, batch E (building growth): replacements of the 10 old env-veg-bldg-* strips, fringes, shrub row and roof moss.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_veg_bldg.py -- [--only id,id] [--list] [--sidecars-only]
  node tools/assets.mjs prepare <id>
  docs/TOY-VEGETATION-REPLACEMENTS.md says which old id maps to which new one.

Same technique as toy_veg_orc.py (flat vertex colours, one mesh per asset, deterministic seeds) but the pivot and front differ:
  - Strips, fringes, weeds and the shrub row: the wall is the plane y = 0, growth reaches toward -Y (the front), the strip runs along +X.
    The base is 16 studs long with about 0.55 stud of spill at each end (about 1.07 stud overlap with the next tile, 4.5 m = 16 studs as in the old set).
    Place with the wall's yaw, never mirror. Pieces that climb the wall are wall-backed prisms: their back face lies exactly in y = 0.
  - Roof moss lies flat at z = 0 around the origin; the game tilts it to the roof pitch.
Look target only (nothing traced or copied): the "Natur" rows of the private race sheet and the old veg_bldg.py sizes.
Summaries are templates: {W} x {D} x {H} and the counts come from the built part (p.info), so the stated numbers are the built ones.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403
from toy_nature_races import dirv  # noqa: E402
from toy_veg_human import blades, seg  # noqa: E402,F401

GENERATOR = "tools/gen/toy_veg_bldg.py"
REALMS = []

HALF = 8.7                                   # strips: 16-stud base plus 0.55 stud spill at each end
# ------------------------------------------------------------------ palette
MOSS = [("#4E8A2A", "#6CAE38", "#386A20"), ("#5C9A32", "#7CC042", "#427A28"), ("#437A2A", "#5E9C38", "#316020")]
SOIL = ("#7A5A3C", "#8E6C4A", "#5A402A")
STONE = [("#8C8981", "#B4B0A7", "#6A6761"), ("#9A958B", "#B9B3A8", "#66625A")]
LEAF_S = [("#4FA03A", "#6AC048", "#3A7A2C"), ("#5CAE3F", "#78CC52", "#448A30"), ("#43923A", "#5CB048", "#327030")]
BERRY = ("#D02840", "#EA4A5E", "#98182C")
WHITE_P = ("#F4F0E6", "#FFFFFF", "#D6D2C6")
YELLOW_C = ("#E8B21F", "#FFD83A", "#B98A1C")
STEM_G = ("#4C7A30", "#68984A", "#365A22")
ELF_MOSS = [("#6BA8A2", "#8FCBC4", "#4B8680"), ("#7DB4B8", "#A2D2D4", "#5A8C90"), ("#8FB8B4", "#B2D6D2", "#688E8A")]
ELF_PETAL = ("#E4F0F2", "#FAFFFF", "#B4C6CA")
ELF_CENTRE = ("#9AD8C8", "#C0F0E0", "#6EA898")
FROST_MOSS = [("#7F9C8C", "#9DB8A8", "#5E7868"), ("#8AA498", "#A9C0B4", "#687F72"), ("#728F82", "#90AC9E", "#547064")]
RIME = ("#DCE8EE", "#F6FBFD", "#A8B8C2")
ASH_BANK = ("#4A4642", "#625C57", "#34302D")
SEED_TAN = [("#8A7A5E", "#A59474", "#6A5C46"), ("#7A6C52", "#968766", "#5C503C")]
ASH_STUB = ("#3B3532", "#554D48", "#272220")


def V(x, y, z):
    return Vector((x, y, z))


# ------------------------------------------------------------------ helpers
def settle(p, zmin=-0.03):
    """Clamp the few vertices that a leaning blade pushes below the ground to z = zmin (ground clearance stays within -0.05)."""
    for pts, _ in p.faces:
        for q in pts:
            if q.z < zmin:
                q.z = zmin
    return p


def lift(p, n0, dz):
    """Raise the faces collected since index n0 by dz (blades that must start inside a thin base slab)."""
    for pts, _ in p.faces[n0:]:
        for q in pts:
            q.z += dz


def wall_col(p, x, rings, cols):
    """Wall-backed column: rings are (z, half width, depth, x shift). The back of every ring lies in y = 0 (the wall), the front reaches toward -Y.
    One closed solid per segment; consecutive segments only share their ring edge, so no two back faces overlap."""
    def R(r):
        z, hw, d, dx = r
        return [V(x + dx - hw, -d, z), V(x + dx + hw, -d, z), V(x + dx + hw, 0.0, z), V(x + dx - hw, 0.0, z)]
    cen = sum((q for r in rings for q in R(r)), Vector()) / (4 * len(rings))
    for i in range(len(rings) - 1):
        p.solid(R(rings[i]), R(rings[i + 1]), cols[i % len(cols)], caps=False, tint=1.0 if i % 2 else 0.96)
    p.poly(R(rings[0]), cols[0][2], cen)
    p.poly(R(rings[-1]), cols[(len(rings) - 2) % len(cols)][1], cen)


def ring_at(rings, z):
    """(half width, depth, x shift) of a column at height z (linear between its rings)."""
    for a, b in zip(rings, rings[1:]):
        if a[0] <= z <= b[0]:
            t = (z - a[0]) / (b[0] - a[0])
            return tuple(a[i] + (b[i] - a[i]) * t for i in (1, 2, 3))
    return rings[-1][1:]


def low_rings(h, hw, d, dx=0.0):
    return [(0.0, hw, d, 0.0), (h * 0.55, hw * 0.94, d * 0.9, 0.0), (h, hw * 0.66, d * 0.66, dx)]


def creep_rings(rng, h, hw, d):
    """Lumpy column that climbs the wall: wide and deep at the foot, slim and flat at the top, the width wobbling from ring to ring."""
    zs = [0.0]
    while zs[-1] < h - 1e-6:
        zs.append(min(h, zs[-1] + rng.uniform(0.85, 1.15)))
    if len(zs) > 2 and zs[-1] - zs[-2] < 0.5:
        zs.pop(-2)
    rings = []
    for k, z in enumerate(zs):
        t = z / h
        wob = 1.0 + 0.16 * (1 if k % 2 else -1) * (1.0 if k else 0.0)
        rings.append((z, max(0.5, hw * (1 - 0.58 * t) * wob), max(0.7, d * (1 - 0.72 * t) * (1.0 + 0.08 * (1 if k % 2 else -1))), rng.uniform(-0.3, 0.3) * hw * t))
    return rings


def gblock(p, rng, cx, cy, w, d, h, cols, taper=0.82, z0=0.0, yaw=6.0):
    block(p, cx, cy, z0, w, d, h, cols, rng, taper=taper, yaw_deg=yaw, jit=0.0, tint=rng.uniform(0.96, 1.04))


def tuft_specs(rng, x, y, n, hmin, hmax, lean_lo=8, lean_hi=26):
    """Blade specs (lean, height, azimuth, ox, oy) of one tuft; blades lean toward the front (-Y) and sideways, never into the wall."""
    out = []
    for k in range(n):
        phi = 270 + (k - (n - 1) / 2) * 38 + rng.uniform(-14, 14)
        out.append((rng.uniform(lean_lo, lean_hi), rng.uniform(hmin, hmax), phi, x + rng.uniform(-0.28, 0.28), y + rng.uniform(-0.22, 0.22)))
    return out


def flower_front(p, x, y, z, s, petal, centre):
    """Front-facing star blossom (two crossed plates of different thickness, 45 degrees apart) with a centre cube; the back sits at y + 0.16 s, the front at y - 0.26 s."""
    hs = 0.45 * s
    obox(p, (x, y, z), (hs, 0.10 * s, hs), Matrix.Rotation(0.0, 3, "Y"), petal, tint=1.0)
    obox(p, (x, y, z), (hs, 0.16 * s, hs), Matrix.Rotation(math.pi / 4, 3, "Y"), petal, tint=0.97)
    obox(p, (x, y - 0.13 * s, z), (0.17 * s, 0.13 * s, 0.17 * s), Matrix.Rotation(0.0, 3, "Y"), centre, tint=1.0)


# ------------------------------------------------------------------ moss strips
def moss_strip(rng, heights, cols, decor, rowb_h=(0.55, 0.9), rowb_depth=1.8, rowb_y=-3.6, deco_cols=None):
    """Six wall-backed moss mounds or columns (back face in y = 0; the tall ones climb the wall), five low free mounds in front and a decoration:
    decor "tufts": six grass tufts in front; "blossoms": pale blossoms on the fronts; "rime": a rime cap on every mound."""
    p = Part()
    n = len(heights)
    slot = 2 * HALF / n
    ground = 5
    cols_info = []
    for i, h in enumerate(heights):
        x = -HALF + slot * (i + 0.5)
        hw = slot / 2 - 0.16
        d = rng.uniform(1.9, 2.3)
        rings = low_rings(h, hw, d, rng.uniform(-0.2, 0.2)) if h < 2.0 else creep_rings(rng, h, hw, d)
        wall_col(p, x, rings, cols)
        cols_info.append((x, rings, h))
    gx = []
    for i in range(ground):
        x = -HALF + 1.7 + (2 * HALF - 3.4) * i / (ground - 1)
        w = rng.uniform(2.5, 2.9)
        d = rowb_depth * rng.uniform(0.85, 1.1)
        h = rng.uniform(*rowb_h)
        gblock(p, rng, x, rowb_y + rng.uniform(-0.1, 0.1), w, d, h, cols[(i + 1) % len(cols)])
        gx.append((x, rowb_y, w, d, h))
    info = dict(columns=n, climbing=sum(1 for h in heights if h >= 2.0), ground=ground)
    if decor == "tufts":
        specs = []
        for i in range(6):
            specs += tuft_specs(rng, -7.3 + 2.9 * i, -5.2, 3, 0.9, 1.6)
        blades(p, rng, specs, "#3F8022", "#8BC845", 1.6, 0.17, 0.11, 0.06)
        info["tufts"] = 6
    elif decor == "blossoms":
        k = 0
        for (x, rings, h) in cols_info:
            hw, d, dx = ring_at(rings, h * 0.55)
            z = h * 0.55 + 0.1
            flower_front(p, x + dx + (0.3 if k % 2 else -0.3), -d - 0.05, z, 1.5 if h >= 2.0 else 1.2, ELF_PETAL, ELF_CENTRE)
            k += 1
        for (x, y, w, d, h) in gx[1:4]:
            flower_front(p, x, y - d / 2 * 0.86 - 0.05, max(h * 0.6, 0.7), 1.2, ELF_PETAL, ELF_CENTRE)
            k += 1
        info["blossoms"] = k
    elif decor == "rime":
        k = 0
        for (x, rings, h) in cols_info:
            hw, d, dx = rings[-1][1:]
            block(p, x + dx, -(d + 0.15) / 2 - 0.07, h - 0.14, 2 * hw + 0.3, d + 0.15, 0.36, RIME, rng, taper=0.85, yaw_deg=0, jit=0.0, tint=1.0)
            k += 1
        for (x, y, w, d, h) in gx:
            block(p, x, y, h - 0.12, w * 0.7, d * 0.62, 0.34, RIME, rng, taper=0.8, yaw_deg=0, jit=0.0, tint=1.0)
            k += 1
        info["caps"] = k
    p.info = info
    return p


def build_moss_a(rng):
    return moss_strip(rng, [0.95, 1.2, 0.8, 1.1, 1.0, 0.85], MOSS, "tufts")


def build_moss_b(rng):
    return moss_strip(rng, [4.6, 1.2, 3.4, 1.0, 4.0, 2.2], MOSS, "none", rowb_h=(0.6, 1.0))


def build_moss_elf(rng):
    return moss_strip(rng, [3.6, 1.1, 2.6, 1.0, 3.2, 1.6], ELF_MOSS, "blossoms", rowb_h=(0.55, 0.9))


def build_frost_moss(rng):
    return moss_strip(rng, [2.9, 1.0, 2.0, 0.9, 2.6, 1.4], FROST_MOSS, "rime", rowb_h=(0.5, 0.8))


# ------------------------------------------------------------------ grass, weeds
def bank(p, cols, depth, h):
    """Soil bank along the wall foot: wall-backed prism over the whole strip."""
    wall_col(p, 0.0, [(0.0, HALF - 0.15, depth, 0.0), (h, HALF - 0.4, depth - 0.2, 0.0)], [cols])


def build_grass_fringe(rng):
    p = Part()
    bank(p, SOIL, 1.4, 0.32)
    specs, heads = [], []
    for i in range(15):
        x = -8.0 + 16.0 * i / 14 + rng.uniform(-0.15, 0.15)
        y = -rng.uniform(0.5, 2.3)
        specs += tuft_specs(rng, x, y, 4, 0.9, 1.9, 6, 24)
    blades(p, rng, specs, "#3F8022", "#8BC845", 1.9, 0.22, 0.14, 0.06)
    for i in range(5):
        th, h, phi, ox, oy = specs[(i * 9 + 1) % len(specs)]
        tip = V(ox, oy, 0) + dirv(math.radians(phi), math.radians(th) * 1.5) * h
        block(p, tip.x, tip.y, tip.z - 0.2, 0.34, 0.34, 0.42, SEED_TAN[i % 2], rng, taper=0.85, yaw_deg=25, jit=0.0, tint=1.0)
        heads.append(tip)
    p.info = dict(tufts=15, blades=len(specs), heads=len(heads))
    return p


def build_ash_weeds(rng):
    p = Part()
    bank(p, ASH_BANK, 1.3, 0.28)
    specs = []
    for i in range(16):
        x = -8.1 + 16.2 * i / 15 + rng.uniform(-0.12, 0.12)
        y = -rng.uniform(0.5, 1.9)
        specs += tuft_specs(rng, x, y, 4, 0.6, 1.4, 14, 40)
    blades(p, rng, specs, "#3A3430", "#B0AAA0", 1.4, 0.2, 0.13, 0.06)
    heads = 0
    for i in range(6):                                              # tall dead stalks, each with a tan seed block
        x = -7.2 + 2.9 * i + rng.uniform(-0.3, 0.3)
        y = -rng.uniform(1.0, 2.2)
        top = V(x + rng.uniform(-0.3, 0.3), y - rng.uniform(0.1, 0.4), rng.uniform(1.3, 1.7))
        seg(p, (x, y, 0.0), top, 0.1, 0.07, ASH_STUB, caps=True, n=3, ph=0.3)
        block(p, top.x, top.y, top.z - 0.2, 0.36, 0.36, 0.55, SEED_TAN[i % 2], rng, taper=0.8, yaw_deg=25, jit=0.0, tint=1.0)
        heads += 1
    p.info = dict(tufts=16, blades=len(specs), heads=heads)
    return p


def build_wall_weeds(rng):
    p = Part()
    chips = 5
    for i in range(chips):                                          # stone footing chips along the wall foot (wall-backed)
        x = -6.8 + 3.4 * i + rng.uniform(-0.2, 0.2)
        wall_col(p, x, low_rings(rng.uniform(0.55, 0.85), rng.uniform(1.0, 1.25), rng.uniform(0.9, 1.2)), [STONE[i % 2]])
    specs = []
    for i in range(12):
        x = -7.7 + 15.4 * i / 11 + rng.uniform(-0.2, 0.2)
        specs += tuft_specs(rng, x, -rng.uniform(1.0, 2.0), 4, 1.0, 2.0, 18, 46)
    blades(p, rng, specs, "#2F5E1E", "#86B848", 2.0, 0.24, 0.15, 0.07)
    flowers = 5
    for i in range(flowers):
        x = -6.6 + 3.3 * i + rng.uniform(-0.3, 0.3)
        y = -rng.uniform(0.9, 1.5)
        h = rng.uniform(2.0, 2.8)
        seg(p, (x, y, 0.0), (x, y - 0.1, h - 0.05), 0.09, 0.07, STEM_G, caps=True, n=3, ph=0.3)
        flower_front(p, x, y - 0.1, h, 1.1, WHITE_P, YELLOW_C)
    p.info = dict(chips=chips, tufts=12, blades=len(specs), flowers=flowers)
    return p


# ------------------------------------------------------------------ shrub row
def _in_block(b, x, y, z):
    cx, cy, z0, w, d, h, tp = b
    if z < z0 or z > z0 + h:
        return False
    sc = 1 - (1 - tp) * (z - z0) / h
    return abs(x - cx) <= w / 2 * sc and abs(y - cy) <= d / 2 * sc


def part_visible(kind, b, others):
    """A clump needs two of its four outer face centres (front, left, right, top) outside every other block, a berry its front face centre."""
    cx, cy, z0, w, d, h, tp = b
    zm = z0 + h / 2
    pts = [(cx, cy - d / 2 * 0.95 - 0.04, zm)] if kind == "berry" else [(cx, cy - d / 2 * 0.95 - 0.04, zm), (cx - w / 2 * 0.95 - 0.04, cy, zm), (cx + w / 2 * 0.95 + 0.04, cy, zm), (cx, cy, z0 + h + 0.04)]
    return sum(1 for q in pts if not any(_in_block(o, *q) for _, o in others)) >= (1 if kind == "berry" else 2)


def hidden_parts(blocks):
    """Number of counted parts (clumps, berries) that are buried in other blocks."""
    return sum(1 for i, (kind, b) in enumerate(blocks) if kind != "tier" and not part_visible(kind, b, blocks[:i] + blocks[i + 1:]))


def build_shrub_row(rng):
    """Leaf clumps and berries are placed at random: draw again (deterministic seeded stream) until no two faces are coplanar and every counted clump and berry is visible (not buried in another block)."""
    for attempt in range(600):
        p = settle(shrub_row_once(rng))
        if not p.hidden and not check_planes(p, "shrub", strict=False):
            return p
    check_planes(p, "shrub")
    raise SystemExit("shrub row: no clean draw in 600 attempts (last hidden count %d)" % p.hidden)


def shrub_row_once(rng):
    p = Part()
    blocks = []
    berries = clumps = 0
    for k, (sx, hh) in enumerate(((-5.9, 4.2), (0.0, 5.0), (5.9, 4.2))):
        cy = -2.8
        cl = LEAF_S[k % 3]
        tiers = ((0.0, 4.9, 4.2, hh * 0.46), (hh * 0.34, 4.0, 3.5, hh * 0.40), (hh * 0.62, 2.7, 2.4, hh * 0.38))
        for ti, (z0, w, d, h) in enumerate(tiers):
            block(p, sx, cy, z0, w, d, h, LEAF_S[(k + ti) % 3], rng, taper=0.88, yaw_deg=0, jit=0.0, tint=1.0 if ti % 2 else 0.97)
            blocks.append(("tier", (sx, cy, z0, w, d, h, 0.88)))
        planes = [q for (z0, w, d, h) in tiers for q in (z0, z0 + h)]

        def clear(z, offs):
            """Shift z up or down (inside the shrub) until none of its horizontal planes (z + offs) lies within 0.09 of a tier plane."""
            for k in range(60):
                for zz in (z + 0.07 * k, z - 0.07 * k):
                    if 0.5 <= zz <= hh * 0.8 and not any(abs(zz + o - q) < 0.09 for o in offs for q in planes):
                        return zz
            return z
        for j in range(6):                                          # leaf clumps on the sides and the front, protruding 0.45 stud; drawn again until visible
            for attempt in range(40):
                a = math.radians(200 + 140 * j / 5 + rng.uniform(-8, 8))
                z = clear(rng.uniform(0.9, hh * 0.78), (-0.35, 0.6))
                t = 4.9 * (1 - 0.35 * z / hh) / 2
                cx, cyy = sx + math.cos(a) * (t - 0.25), cy + math.sin(a) * (t * 0.85 - 0.25)
                bx, by, bw, bd = cx + rng.uniform(-0.3, 0.3), cyy + rng.uniform(-0.35, 0.35), rng.uniform(1.0, 1.4), rng.uniform(1.0, 1.4)
                if part_visible("clump", (bx, by, z - 0.35, bw, bd, 0.95, 0.85), blocks) and not any(kk == "clump" and math.hypot(o[0] - bx, o[1] - by) < 1.8 and abs(o[2] - (z - 0.35)) < 0.25 for kk, o in blocks):
                    break
            planes += [z - 0.35, z + 0.6]
            block(p, bx, by, z - 0.35, bw, bd, 0.95, LEAF_S[(k + j + 1) % 3], rng, taper=0.85, yaw_deg=18, jit=0.0, tint=rng.uniform(0.95, 1.05))
            blocks.append(("clump", (bx, by, z - 0.35, bw, bd, 0.95, 0.85)))
            clumps += 1
        for j in range(5):                                          # red berries on the front of the lowest and middle tier; drawn again until visible
            for attempt in range(60):
                z = clear(rng.uniform(0.6, 1.9) * (hh / 4.2), (0.0, 0.5))
                z0, w, d, h = [t for t in tiers if t[0] <= min(z + 0.25, hh - 0.05) <= t[0] + t[3]][-1]
                front = cy - d / 2 * (1 - 0.12 * min(1.0, (z - z0) / h))      # the front face of the tier that carries the berry
                u = rng.uniform(-(w / 2 - 0.4), w / 2 - 0.4)
                if part_visible("berry", (sx + u, front - 0.1, z, 0.5, 0.55, 0.5, 0.8), blocks) and not any(kk == "berry" and abs(o[0] - (sx + u)) < 0.9 and abs(o[2] - z) < 0.7 for kk, o in blocks):
                    break
            planes += [z, z + 0.5]
            block(p, sx + u, front - 0.1, z, 0.5, 0.55, 0.5, BERRY, rng, taper=0.8, yaw_deg=0, jit=0.0, tint=1.0)
            blocks.append(("berry", (sx + u, front - 0.1, z, 0.5, 0.55, 0.5, 0.8)))
            berries += 1
    p.info = dict(shrubs=3, clumps=clumps, berries=berries)
    p.hidden = hidden_parts(blocks)
    return p


# ------------------------------------------------------------------ roof moss
def roof_moss(rng, rx, ry, nmound, tufts, tiers, wmin, wmax, hmin, hmax):
    """Flat moss patch: an irregular base slab on z = 0 with low blocky mounds that never touch each other (their bottoms sit 0.06 above the ground, hidden inside the slab)."""
    p = Part()
    n = 11
    rr = [rng.uniform(0.9, 1.0) for _ in range(n)]
    bot = [V(math.cos(2 * math.pi * i / n + 0.2) * rx * rr[i], math.sin(2 * math.pi * i / n + 0.2) * ry * rr[i], 0.0) for i in range(n)]
    top = [V(q.x * 0.95, q.y * 0.95, 0.16) for q in bot]
    p.solid(bot, top, MOSS[1], tint=1.0)

    def inside(x, y):
        return (x / (rx * 0.9)) ** 2 + (y / (ry * 0.9)) ** 2 <= 1.0
    placed = []
    for attempt in range(6000):
        if len(placed) >= nmound:
            break
        w, d = rng.uniform(wmin, wmax), rng.uniform(wmin * 0.85, wmax * 0.85)
        x, y = rng.uniform(-rx, rx) * 0.85, rng.uniform(-ry, ry) * 0.85
        rad = (w + d) / 4 * 1.12
        if not all(inside(x + sx * w / 2 * 1.05, y + sy * d / 2 * 1.05) for sx in (-1, 1) for sy in (-1, 1)):
            continue
        if any(math.hypot(x - qx, y - qy) < rad + qr + 0.2 for qx, qy, qr, *_ in placed):
            continue
        placed.append((x, y, rad, w, d, rng.uniform(hmin, hmax)))
    assert len(placed) == nmound, (len(placed), nmound)
    for k, (x, y, rad, w, d, h) in enumerate(placed):
        gblock(p, rng, x, y, w, d, h, MOSS[k % 3], taper=0.8, z0=0.06, yaw=10)
    for k, (x, y, rad, w, d, h) in enumerate(sorted(placed, key=lambda q: -q[3] * q[4])[:tiers]):
        block(p, x, y, 0.06 + h - 0.12, w * 0.5, d * 0.5, 0.3, MOSS[(k + 1) % 3], rng, taper=0.8, yaw_deg=0, jit=0.0, tint=1.04)
    nt = 0
    if tufts:
        n0 = len(p.faces)
        specs = []
        for attempt in range(8000):
            if nt >= tufts:
                break
            x, y = rng.uniform(-rx, rx) * 0.6, rng.uniform(-ry, ry) * 0.6
            if not inside(x, y) or any(math.hypot(x - qx, y - qy) < qr + 0.6 for qx, qy, qr, *_ in placed):
                continue
            if any(math.hypot(x - sx, y - sy) < 1.1 for (_, _, _, sx, sy) in specs):
                continue
            new = [(rng.uniform(10, 30), rng.uniform(0.8, 1.3), 40 + 90 * j + rng.uniform(-20, 20), x + 0.3 * math.cos(j * 2.1), y + 0.3 * math.sin(j * 2.1)) for j in range(3)]
            if not all((bx + sx * 0.25) ** 2 / (rx * 0.78) ** 2 + (by + sy * 0.25) ** 2 / (ry * 0.78) ** 2 <= 1.0 for (_, _, _, bx, by) in new for sx in (-1, 1) for sy in (-1, 1)):
                continue                                           # every blade base (with its width) must stand on the slab, not only the tuft centre
            specs += new
            nt += 1
        blades(p, rng, specs, "#3F8022", "#8BC845", 1.4, 0.17, 0.11, 0.06)
        lift(p, n0, 0.1)
    assert nt == tufts, (nt, tufts)
    p.info = dict(mounds=nmound, tiers=tiers, tufts=nt)
    return p


def build_roof_a(rng):
    return roof_moss(rng, 3.15, 2.6, 4, 2, 0, 1.0, 1.5, 0.5, 0.8)


def build_roof_b(rng):
    return roof_moss(rng, 5.3, 4.9, 9, 0, 5, 1.4, 2.0, 0.3, 0.5)


# ------------------------------------------------------------------ table
STRIP_PIVOT = "ground at the object centre (x = 0 is the middle of the strip, y = 0 is the wall plane, z = 0 at the ground)"
STRIP_FRONT = ("-Y in Blender (+Z in glTF); static geometry, anchored; the wall plane is y = 0 and growth reaches toward -Y; the strip runs along +X "
               "(16-stud base plus about 1.1 studs of spill; tile at a 16-stud pitch); place with the wall's yaw, never mirror")
ROOF_PIVOT = "ground at the object centre (x = 0, y = 0; the underside lies flat at z = 0)"
ROOF_FRONT = "-Y in Blender (+Z in glTF); static geometry, anchored; lies flat at z = 0 and the game tilts it to the roof pitch; any yaw is valid"


def asset(fn, seed, tris, summary, tags, ground, spacing, with_, realm, roof=False):
    return dict(fn=fn, seed=seed, tris=tris, summary=summary, tags=["toy", "building-growth"] + tags + [realm], ground=ground, slope=20 if roof else 15, spacing=spacing, with_=with_, density=0,
                realms=[realm], collision=None, collision_note=None, cat="vegetation",
                pivot=ROOF_PIVOT if roof else STRIP_PIVOT, front=ROOF_FRONT if roof else STRIP_FRONT,
                module_role="roof-patch" if roof else "wall-strip",
                module_note="single mesh object, flat roof patch at z = 0" if roof else "single mesh object, ground pivot, wall at y = 0, runs along +X")


B = "env-toy-bldg-"
ASSETS = {
    B + "moss-strip-a": asset(build_moss_a, 701, 650, "Toy building moss strip A (human): {columns} low moss mounds against the wall, {ground} more in front and {tufts} grass tufts, a 16-stud strip of about {W} x {D} studs and {H} tall; wall plane y = 0, runs along +X.",
        ["moss", "foundation", "strip", "wall-base", "scatter"], "wall foot, foundations, damp north sides", 0, [B + "grass-fringe-a", B + "moss-strip-b"], "human"),
    B + "moss-strip-b": asset(build_moss_b, 702, 700, "Toy building moss strip B (human): moss creeping up the wall in {climbing} lumpy columns, {columns} wall-side mounds in all and {ground} low mounds in front, a 16-stud strip of about {W} x {D} studs and {H} tall; wall plane y = 0, runs along +X.",
        ["moss", "creeping", "wall", "strip", "scatter"], "stone foundations, old castle walls, mills", 0, [B + "moss-strip-a", B + "wall-weeds-a"], "human"),
    B + "grass-fringe-a": asset(build_grass_fringe, 703, 1000, "Toy building grass fringe A (human): soil bank along the wall foot with {tufts} grass tufts ({blades} blades of mixed height, {heads} ending in a tan seed block), a 16-stud strip of about {W} x {D} studs and {H} tall; wall plane y = 0, runs along +X.",
        ["grass", "fringe", "foundation", "strip", "wall-base", "scatter"], "building foundations in grass land", 0, [B + "moss-strip-a", B + "wall-weeds-a"], "human"),
    B + "wall-weeds-a": asset(build_wall_weeds, 704, 1100, "Toy building wall weeds A (human): {chips} grey stone footing chips with {tufts} weed clumps ({blades} broad blades) and {flowers} white flowers with yellow centres, a 16-stud strip of about {W} x {D} studs and {H} tall; wall plane y = 0, runs along +X.",
        ["weeds", "flowers", "stone", "foundation", "strip", "scatter"], "stone bases, cracks, ruin walls, castle foot", 0, [B + "moss-strip-b", B + "grass-fringe-a"], "human"),
    B + "shrub-row-a": asset(build_shrub_row, 705, 700, "Toy building shrub row A (human): three clipped leafy shrubs in a row in front of the wall, {clumps} leaf clumps and {berries} red berries, a 16-stud row of about {W} x {D} studs and {H} tall; wall plane y = 0, runs along +X.",
        ["shrub", "row", "hedge", "berries", "foundation", "barrier"], "house fronts, manor walls, village gardens", 0, [B + "moss-strip-a", B + "grass-fringe-a"], "human"),
    B + "roof-moss-a": asset(build_roof_a, 706, 500, "Toy building roof moss A (human): flat moss patch with {mounds} low mounds and {tufts} grass tufts, about {W} x {D} studs and {H} tall; lies flat, tilt to the roof pitch.",
        ["moss", "roof", "patch", "flat", "scatter"], "old thatch and shingle roofs, barns, ruins", 0, [B + "roof-moss-b", B + "moss-strip-a"], "human", roof=True),
    B + "roof-moss-b": asset(build_roof_b, 707, 600, "Toy building roof moss B (human): large flat moss patch with {mounds} low mounds and {tiers} raised lumps, about {W} x {D} studs and {H} tall; lies flat, tilt to the roof pitch.",
        ["moss", "roof", "patch", "flat", "large", "scatter"], "old roofs, wall tops, ruin crowns", 0, [B + "roof-moss-a", B + "moss-strip-b"], "human", roof=True),
    B + "moss-strip-elf-a": asset(build_moss_elf, 708, 800, "Toy building silver moss strip (elf): silver-teal moss climbing the wall in {climbing} lumpy columns with {columns} wall-side mounds, {ground} low mounds in front and {blossoms} pale blossoms, a 16-stud strip of about {W} x {D} studs and {H} tall; wall plane y = 0, runs along +X.",
        ["moss", "silver", "teal", "creeping", "blossoms", "strip", "scatter"], "silverwood foundations and wall bases", 0, ["env-toy-elf-glow-moss-a", B + "moss-strip-b"], "elf"),
    B + "frost-moss-strip-a": asset(build_frost_moss, 709, 800, "Toy building frost moss strip (dwarf): grey-green moss with {caps} white rime caps, {columns} wall-side mounds ({climbing} of them climbing the wall) and {ground} low mounds in front, a 16-stud strip of about {W} x {D} studs and {H} tall; wall plane y = 0, runs along +X.",
        ["moss", "frost", "rime", "lichen", "creeping", "strip", "scatter"], "ironpeak foundations, stairs, forge walls", 0, ["env-toy-dwarf-lichen-patch-a", B + "moss-strip-b"], "dwarf"),
    B + "ash-weeds-strip-a": asset(build_ash_weeds, 710, 1050, "Toy building ash weeds strip (orc): charcoal soil bank with {tufts} tufts of dry weeds ({blades} charcoal and grey blades) and {heads} tall dead stalks with seed blocks, a 16-stud strip of about {W} x {D} studs and {H} tall; wall plane y = 0, runs along +X.",
        ["weeds", "ash", "dry", "charcoal", "strip", "wall-base", "scatter"], "orc camps, wall bases in ashlands", 0, ["env-toy-orc-ash-grass-a", "env-toy-orc-ash-scrub-a"], "orc"),
}


def check_planes(part, aid, tol=0.04, strict=True):
    """Fail if two faces with parallel normals lie less than `tol` apart and overlap in area (coplanar or near-coplanar)."""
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
            if abs(c) < 0.9995:
                continue
            if abs(di - (dj if c > 0 else -dj)) >= tol:
                continue
            u = (pi[1] - pi[0]).normalized()
            v = ni.cross(u)
            A = [(q.dot(u), q.dot(v)) for q in pi]
            Bp = [(q.dot(u), q.dot(v)) for q in pj]
            if _overlap(A, Bp) > 1e-3:
                bad.append((i, j))
    if bad and not strict:
        return bad
    if bad:
        raise SystemExit(f"{aid}: {len(bad)} coplanar or near-coplanar overlapping face pairs, e.g. {bad[:3]}")
    return bad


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


def _fill_summary(cfg):
    """Build once to read size and counts: the summary states the built numbers."""
    import random
    part = settle(cfg["fn"](random.Random(cfg["seed"])))
    pts = [q for f, _ in part.faces for q in f]
    size = [max(q[i] for q in pts) - min(q[i] for q in pts) for i in range(3)]
    cfg["summary"] = cfg["summary"].format(W=f"{size[0]:.1f}", D=f"{size[1]:.1f}", H=f"{size[2]:.1f}", **dict(getattr(part, "info", {})))


for _aid, _cfg in ASSETS.items():
    _fill_summary(_cfg)
    _cfg["fn"] = (lambda f, a: lambda rng: (lambda part: (check_planes(part, a), part)[1])(settle(f(rng))))(_cfg["fn"], _aid)
    _cfg.setdefault("review_text", "Four-view renders (coloured with the vertex colours) not reviewed yet; owner review pending.")


apply_records(ASSETS)


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
