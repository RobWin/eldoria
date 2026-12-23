"""Per-realm trim sheets for the modular kit (env-mod): crownguard, blacktusk, silverwood, ironpeak.

Cell order follows docs/MODULAR-KIT-SPEC.md section 8; layout and convention follow docs/TRIM-SHEET-CONVENTION.md
(1024, 4x4, 240 px periodic core + 8 px wrapped gutter; albedo, OpenGL normal, roughness). Exterior period 16 studs,
interior period 8 studs (a UV property of the consumer; the images are the same size). Everything is generated from
code and fixed seeds: no external image, generative service, concept board or Design Pack content is read or derived.

Reuses gv_trim (noise, masonry, boards, timber, tiles, moss, ...) without changing it; palette keys are namespaced
'<realm>:<label>' so nothing in gv_trim's tables is overwritten.

CLI: blender --background --factory-startup --python tools/gen/realm_trim.py -- [--realm <key>] [--exterior] [--interior]
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import numpy as np  # noqa: E402

import ashlands_trim as A  # noqa: E402  (read-only reuse: basalt, blocks, ash, lava, ember, bone, cloth)
import gv_trim as T  # noqa: E402

CORE = T.CORE
ROOT_TEX = Path(__file__).resolve().parents[2] / "assets" / "textures"
EXTERIOR_PERIOD_STUDS = 16.0
INTERIOR_PERIOD_STUDS = 8.0


def _grid():
    yy, xx = np.mgrid[0:CORE, 0:CORE].astype(float)
    return yy, xx


def _rgb(base, k):
    return base[None, None, :] * k[..., None]


# ------------------------------------------------------------------ cell families missing from gv_trim
def f_angular(key, seed, count=40, tone=0.18, joint=2.0, moss=0.0, vein=None):
    """Angular rock/basalt blocks: warped Voronoi facets with a per-facet slope, dark fissures, optional ore veins."""
    base = T.hex_rgb(T.HEX[key])
    id_, d1, d2 = T.voronoi(seed, count)
    rs = np.random.RandomState(seed + 1)
    t = rs.uniform(-tone, tone, count)[id_]
    sl = rs.randint(-4, 5, (count, 2))[id_]                        # integer frequencies keep the facet shading periodic
    yy, xx = _grid()
    facet = np.sin(2 * math.pi * (xx * sl[..., 0] + yy * sl[..., 1]) / CORE)
    d = T.warp(d2 - d1, seed + 30, 5.0)
    fis = d < joint
    bev = T._clip(d / 8.0)
    coarse, spec = T.pnoise(seed + 2, 1.3), T.pnoise(seed + 3, 0.6)
    k = (1 + t + 0.07 * coarse + 0.07 * spec + 0.05 * facet) * (0.7 + 0.3 * bev)
    col = _rgb(base, k)
    col = np.where(fis[..., None], col * 0.45, col)
    if vein:
        ridge = np.abs(T.warp(T.pnoise(seed + 4, 1.8), seed + 40, 12.0))
        v = np.exp(-(ridge / 0.05) ** 2) * (T.pnoise(seed + 5, 1.4) > 0.2)
        col = col * (1 - v[..., None]) + T.hex_rgb(vein)[None, None, :] * v[..., None]
    if moss:
        m = T._clip((T.warp(T.pnoise(seed + 8, 1.0), seed + 60, 8.0) - 0.6) / 0.5)
        col = col * (1 - moss * m[..., None]) + T.MOSS_COL[None, None, :] * (moss * m[..., None])
    return T._clip(col), T._clip(np.where(fis, 0.1, 0.35 + 0.5 * bev + 0.08 * facet) + 0.03 * spec)


def f_cobble(key, seed, count=75, tone=0.14, joint=2.2, mortar="#4B4034"):
    base = T.hex_rgb(T.HEX[key])
    id_, d1, d2 = T.voronoi(seed, count)
    t = np.random.RandomState(seed + 1).uniform(-tone, tone, count)[id_]
    d = T.warp(d2 - d1, seed + 30, 3.0)
    mort = d < joint
    bev = T._clip(d / 7.0)
    spec = T.pnoise(seed + 3, 0.7)
    col = _rgb(base, (1 + t + 0.07 * spec) * (0.72 + 0.28 * bev ** 0.6))
    col = np.where(mort[..., None], _rgb(T.hex_rgb(mortar), 1 + 0.1 * spec), col)
    return T._clip(col), T._clip(np.where(mort, 0.0, bev ** 0.55) * 0.8 + 0.2 + 0.03 * spec)


def f_bark(key, seed, furrow=0.5, warp_amp=7.0, moss=0.0):
    """Bark / root wood: vertical furrows from warped anisotropic noise."""
    base = T.hex_rgb(T.HEX[key])
    ridge = np.abs(T.warp(T.pnoise(seed, 1.6, 0.12, 1.0), seed + 20, warp_amp))
    fur = np.exp(-(ridge / 0.22) ** 2)
    fine, mid = T.pnoise(seed + 1, 0.7, 0.3, 1.0), T.pnoise(seed + 2, 1.2, 0.3, 1.0)
    k = 1 - furrow * fur + 0.09 * mid + 0.08 * fine
    col = _rgb(base, k)
    if moss:
        m = T._clip((T.pnoise(seed + 8, 1.1) - 0.9) / 0.6)
        col = col * (1 - moss * m[..., None]) + T.MOSS_COL[None, None, :] * (moss * m[..., None])
    return T._clip(col), T._clip(0.65 - 0.45 * fur + 0.06 * mid + 0.03 * fine)


def f_rope(key, seed, coils=10):
    """Lashing rope: horizontal coils with a diagonal twist."""
    base = T.hex_rgb(T.HEX[key])
    yy, xx = _grid()
    ph = (yy * coils / CORE) % 1.0
    round_ = np.sin(math.pi * ph)
    twist = 0.5 + 0.5 * np.sin(2 * math.pi * (xx * 20 / CORE + ph * 1.5))
    fine = T.pnoise(seed, 0.6)
    k = 0.45 + 0.45 * round_ + 0.18 * twist * round_ + 0.06 * fine
    return T._clip(_rgb(base, k)), T._clip(0.15 + 0.65 * round_ + 0.15 * twist * round_)


def f_hide(key, seed):
    """Hide: leather grain, large dark patches and two stitched seams."""
    alb, h = T.cell_leather(key, seed)
    yy, xx = _grid()
    patch = T._clip((T.pnoise(seed + 5, 1.8) - 0.3) / 0.8)
    alb = alb * (1 - 0.25 * patch)[..., None]
    for off in (60, 180):
        d = np.abs(xx - (off + 3 * T.pnoise(seed + off, 1.6)))
        seam = d < 2
        stitch = (d < 7) & ((yy % 16) < 3) & ~seam
        alb = np.where(seam[..., None], alb * 0.55, alb)
        alb = np.where(stitch[..., None], T.hex_rgb("#C9B48A")[None, None, :], alb)
        h = np.where(seam, h - 0.2, np.where(stitch, h + 0.2, h))
    return T._clip(alb), T._clip(h)


def f_shingle(key, seed, rows=12, per=10, tone=0.14, tip=0.45):
    """Leaf-shaped (pointed) shingles in offset courses with a midrib."""
    base = T.hex_rgb(T.HEX[key])
    rng = np.random.RandomState(seed)
    rh, sw = CORE // rows, CORE // per
    yy, xx = np.mgrid[0:CORE, 0:CORE]
    row = yy // rh
    ly = (yy % rh).astype(float) / rh
    xs = (xx + (row % 2) * (sw // 2)) % CORE
    ci = xs // sw
    lx = ((xs % sw).astype(float) + 0.5) / sw * 2 - 1          # -1..1 across the leaf
    t = rng.uniform(-tone, tone, (rows, per))[row, ci]
    edge = 1.0 - tip * np.abs(lx) ** 1.4                         # pointed lower edge
    body = ly < edge
    rib = np.abs(lx) < 0.09
    fine = T.pnoise(seed + 1, 0.8)
    k = np.where(body, 0.72 + 0.4 * T._clip(1 - ly / (edge + 1e-6)) ** 0.6 + t + 0.05 * fine - 0.1 * np.abs(lx), 0.38)
    k = np.where(rib & body, k * 1.15, k)
    h = np.where(body, 0.4 + 0.5 * (1 - ly), 0.0) - 0.05 * np.abs(lx)
    return T._clip(_rgb(base, k)), T._clip(h)


def f_metal(key, seed, bands=0, brush=0.06, tarnish=0.25, rivets=False):
    """Brushed metal (gold, brass, iron), optional horizontal mouldings with rivets."""
    base = T.hex_rgb(T.HEX[key])
    yy, xx = _grid()
    br = T.pnoise(seed, 1.3, 0.05, 1.0)
    fine = T.pnoise(seed + 1, 0.5)
    tar = T._clip((T.pnoise(seed + 2, 1.6) - 0.6) / 0.8)
    k = 1 + brush * br + 0.04 * fine
    h = 0.55 + 0.03 * br
    if bands:
        ph = (yy * bands / CORE) % 1.0
        prof = np.where(ph < 0.12, 0.25, np.where(ph < 0.22, 0.75, np.where(ph < 0.80, 0.5 + 0.35 * np.sin(math.pi * (ph - 0.22) / 0.58), 0.75)))
        k = k * (0.6 + 0.62 * prof)
        h = prof
    if rivets and bands:
        ph = (yy * bands / CORE) % 1.0
        r = np.hypot((xx % 30) - 15, (ph - 0.5) * (CORE / bands))
        riv = r < 4
        k = np.where(riv, k * (1.35 - r / 9), k)
        h = np.where(riv, 1.0 - r / 10, h)
    col = _rgb(base, k) * (1 - tarnish * tar)[..., None]
    return T._clip(col), T._clip(h)


def _rosette_height():
    """Own procedural ornament: per 60 px tile a petal rosette inside a diamond lattice."""
    yy, xx = _grid()
    u, v = (xx % 60) - 30, (yy % 60) - 30
    r, a = np.hypot(u, v), np.arctan2(v, u)
    petal = T._clip((18 + 6 * np.cos(6 * a) - r) / 4.0) * T._clip((r - 4) / 3.0)
    centre = T._clip((5 - r) / 2.0)
    lattice = T._clip(1 - np.abs(np.abs(u) + np.abs(v) - 30) / 3.0)
    return T._clip(petal * 0.8 + centre + lattice * 0.7)


def f_carved(key, seed, gold=None):
    """Carved (or gold-inlaid) stone: rosette lattice; with gold the pattern is flat metal inlay."""
    base = T.hex_rgb(T.HEX[key])
    o = _rosette_height()
    coarse, spec = T.pnoise(seed, 1.3), T.pnoise(seed + 1, 0.6)
    k = 1 + 0.04 * coarse + 0.035 * spec
    if gold:
        col = _rgb(base, k)
        m = T._clip((o - 0.35) / 0.3)
        col = col * (1 - m[..., None]) + T.hex_rgb(gold)[None, None, :] * (m * (0.9 + 0.1 * spec))[..., None]
        return T._clip(col), T._clip(0.6 - 0.08 * m + 0.02 * spec)
    gy = np.roll(o, 1, 0) - o                                       # top-lit relief
    col = _rgb(base, k * (0.82 + 0.18 * o) + 0.45 * gy)
    return T._clip(col), T._clip(0.3 + 0.6 * o + 0.02 * spec)


def f_rune(key, seed, line="#D0A02C"):
    """Stone plate with a chiselled, gold-filled angular line pattern (invented glyph strokes, no real script)."""
    base = T.hex_rgb(T.HEX[key])
    rng = np.random.RandomState(seed)
    yy, xx = _grid()
    lines = np.zeros((CORE, CORE), bool)
    for gy in range(4):
        for gx in range(4):
            pts = [(rng.choice([14, 30, 46]), rng.choice([10, 22, 38, 50])) for _ in range(5)]
            for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
                px, py = xx - gx * 60 - x0, yy - gy * 60 - y0
                dx, dy = x1 - x0, y1 - y0
                t = np.clip((px * dx + py * dy) / max(dx * dx + dy * dy, 1), 0, 1)
                lines |= np.hypot(px - t * dx, py - t * dy) < 1.8
    border = ((xx % 60) < 3) | ((yy % 60) < 3)
    spec = T.pnoise(seed + 1, 0.7)
    col = _rgb(base, 1 + 0.07 * T.pnoise(seed + 2, 1.2) + 0.05 * spec)
    col = np.where(border[..., None], col * 0.6, col)
    col = np.where(lines[..., None], _rgb(T.hex_rgb(line), 0.95 + 0.08 * spec), col)
    return T._clip(col), T._clip(np.where(border, 0.2, np.where(lines, 0.35, 0.7)) + 0.03 * spec)


def f_stripes(key, seed, other="#E8E1CC", stripes=6):
    """Canvas awning: vertical two-colour stripes over a weave."""
    alb, h = T.cell_weave(key, seed, stripe=False)
    yy, xx = _grid()
    second = ((xx * stripes * 2 // CORE) % 2) == 1
    base = T.hex_rgb(T.HEX[key])
    alb = np.where(second[..., None], alb / np.maximum(base, 0.05)[None, None, :] * T.hex_rgb(other)[None, None, :], alb)
    sag = 0.06 * np.sin(2 * math.pi * yy * 2 / CORE + 2 * T.pnoise(seed + 5, 1.8))
    return T._clip(alb * (1 + sag)[..., None]), T._clip(h + sag)


def f_crystal(key, seed, glow="#BFF4EC"):
    base = T.hex_rgb(T.HEX[key])
    id_, d1, d2 = T.voronoi(seed, 45)
    t = np.random.RandomState(seed + 1).uniform(-0.3, 0.35, 45)[id_]
    edge = np.exp(-((d2 - d1) / 2.0) ** 2)
    col = _rgb(base, 0.95 + t - 0.01 * d1)
    col = col * (1 - edge[..., None]) + T.hex_rgb(glow)[None, None, :] * edge[..., None]
    return T._clip(col), T._clip(0.7 - 0.02 * d1 - 0.2 * edge)


def f_noise(key, seed, amp=0.08, sparkle=None, beta=1.4, speck=0.0):
    """Soft grain: snow, ash, soot."""
    base = T.hex_rgb(T.HEX[key])
    a, b = T.warp(T.pnoise(seed, beta), seed + 20, 8.0), T.pnoise(seed + 1, 0.5)
    col = _rgb(base, 1 + amp * a + amp * 0.5 * b)
    if speck:
        col = np.where((T.pnoise(seed + 2, 0.3) > 2.0)[..., None], col * (1 - speck), col)
    if sparkle:
        col = np.where((T.pnoise(seed + 3, 0.2) > 2.6)[..., None], T.hex_rgb(sparkle)[None, None, :], col)
    return T._clip(col), T._clip(0.5 + 0.12 * a + 0.05 * b)


def f_cracks(key, seed, glow="#FF8A2A", count=30, width=3.0):
    """Ember accent / lava crust / amber: dark crust plates with baked (non-emissive) hot seams."""
    base = T.hex_rgb(T.HEX[key])
    id_, d1, d2 = T.voronoi(seed, count)
    d = T.warp(d2 - d1, seed + 30, 5.0)
    hot = np.exp(-(d / width) ** 2)
    t = np.random.RandomState(seed + 1).uniform(-0.2, 0.2, count)[id_]
    col = _rgb(base, 1 + t + 0.12 * T.pnoise(seed + 2, 0.7))
    col = col * (1 - hot[..., None]) + T.hex_rgb(glow)[None, None, :] * hot[..., None]
    return T._clip(col), T._clip(T._clip(d / 8.0) * 0.6 + 0.2)


def f_blossom(key, seed, leaf="#4E7D2E"):
    """Planter foliage with small five-petal blossoms."""
    old = T.HEX[key]
    T.HEX[key] = leaf
    alb, h = T.cell_leaf(key, seed)
    T.HEX[key] = old
    rng = np.random.RandomState(seed + 9)
    yy, xx = _grid()
    for x, y in rng.uniform(0, CORE, (110, 2)):
        dx = (xx - x + CORE / 2) % CORE - CORE / 2
        dy = (yy - y + CORE / 2) % CORE - CORE / 2
        r = np.hypot(dx, dy)
        petal = r < 3.5 + 2.0 * np.cos(5 * np.arctan2(dy, dx) + x)
        alb = np.where(petal[..., None], T.hex_rgb(old) * rng.uniform(0.85, 1.12), alb)
        alb = np.where((r < 1.5)[..., None], T.hex_rgb("#F2D56B"), alb)
        h = np.where(petal, 0.85, h)
    return T._clip(alb), T._clip(h)


def f_boards(key, seed, rows=6, tone=0.12, nails=True, vertical=False, moss=0.0):
    alb, h = T._boards(key, seed, rows, tone, nails=nails)
    if vertical:
        alb, h = np.transpose(alb, (1, 0, 2)), h.T
    return alb, h


def _mason(rows, widths, tone, **kw):
    p = dict(rows=rows, widths=widths, tone=tone, mortar=2.0, bevel=6.0, mm=0.5, var=0.07, chip=1.1, pits=1.8, streak=0.1)
    p.update(kw)
    return p


def f_mason(key, seed, params):
    T.MASONRY[key] = params            # namespaced key: never collides with gv_trim's own entries
    return T.cell_masonry(key, seed)


def ashlands(name, seed=None):
    """Table row taken from the Ashlands sheet (same seed as there unless given): builder, roughness and normal
    strength come from ashlands_trim; its strength is applied without gv_trim's 1.5 gain."""
    fixed = 2000 + 37 * A.CELLS.index(name) if seed is None else seed
    return (A.HEX[name], A.ROUGH[name], A.NORMAL_STRENGTH[name] / T.STRENGTH_GAIN, lambda _k, _s: A.BUILDERS[name](fixed))


# ------------------------------------------------------------------ tables: (label, hex, roughness, normal strength, builder)
def _g(fn, **kw):
    return lambda k, s: fn(k, s, **kw)


TIMBER, PLASTER, TILES, SLATE = T.cell_timber, T.cell_plaster, T.cell_tiles, T.cell_slate
MOSS, LEAF, GROUND, PAINT, IRON, WEAVE = T.cell_moss, T.cell_leaf, T.cell_ground, T.cell_paint, T.cell_iron, T.cell_weave

EXTERIOR = {
    "crownguard": [
        ("ashlar grey", "#8E8A84", .86, 3.0, _g(f_mason, params=_mason([48, 36, 48, 36, 36, 36], [60, 80, 100, 120], .13))),
        ("ashlar dark", "#6F6C68", .9, 3.2, _g(f_mason, params=_mason([60] * 4, [70, 90, 120], .15, mortar=3.0, bevel=10.0, pits=1.4))),
        ("plaster cream", "#E6D6B0", .92, 1.4, PLASTER), ("oak", "#8A5A34", .82, 2.0, TIMBER),
        ("oak dark", "#5A3A24", .85, 2.0, TIMBER), ("slate blue", "#3B5B9A", .6, 3.0, TILES),
        ("slate grey", "#5C6470", .62, 2.4, SLATE), ("shutter blue", "#2C4F8C", .7, .5, PAINT),
        ("gold trim", "#C9A227", .38, 1.8, _g(f_metal, bands=4, tarnish=.07)), ("iron", "#3A3B3F", .5, 1.2, IRON),
        ("canvas blue", "#2F55A0", .9, 1.4, f_stripes), ("canvas red", "#A8332B", .9, 1.4, f_stripes),
        ("banner blue", "#2C4A90", .9, 1.2, WEAVE),
        ("cobble", "#8E8A80", .82, 3.0, f_cobble),
        ("gravel", "#A8977A", .95, 2.2, _g(f_cobble, count=420, tone=.2, joint=1.2, mortar="#7C6C52")),
        ("moss", "#6F8F3A", .95, 1.6, MOSS),
    ],
    "blacktusk": [
        ("basalt blocks", *ashlands("basalt blocks")),
        ("basalt rough", *ashlands("basalt")),
        ("basalt ash", *ashlands("basalt dark")),
        ("raw plank", "#7A5A38", .88, 2.6, _g(f_boards, rows=6, tone=.22, vertical=True)),
        ("plank weathered", "#6A5B49", .93, 2.8, _g(f_boards, rows=8, tone=.2, vertical=True)),
        ("plank roof red", "#8A3426", .85, 2.6, _g(f_boards, rows=10, tone=.18, nails=True)),
        ("hide", "#8A6A48", .8, 2.0, f_hide), ("lashing rope", "#A58B5C", .95, 2.6, f_rope),
        ("log bark", "#4B3623", .95, 3.2, f_bark),
        ("red cloth", *ashlands("red cloth")),
        ("bone", *ashlands("bone")), ("iron dull", "#4A4440", .65, 1.4, IRON),
        ("packed earth", "#7B5E3E", .95, 1.8, GROUND), ("ash light", *ashlands("ash light")),
        ("ember", *ashlands("ember orange")),
        ("lava crust", *ashlands("lava crust", 2185)),
    ],
    "silverwood": [
        ("ivory ashlar", "#E6DFC8", .72, 2.2, _g(f_mason, params=_mason([40] * 6, [60, 80, 120], .05, mortar=1.4, mm=.82, chip=1.5, pits=2.2))),
        ("ivory ornament", "#DDD5BC", .7, 3.0, f_carved), ("gold inlay", "#E2DAC2", .5, 1.6, _g(f_carved, gold="#D4AF37")),
        ("birch timber", "#CDBB98", .8, 1.8, TIMBER), ("warm plank", "#A9774A", .8, 2.0, _g(f_boards, rows=6, tone=.12, vertical=True, nails=False)),
        ("leaf shingle green", "#3F7D3A", .78, 3.0, f_shingle), ("leaf shingle light", "#6AA84F", .78, 3.0, f_shingle),
        ("root bark", "#9A9484", .9, 3.0, _g(f_bark, furrow=.38, warp_amp=18.0, moss=.5)),
        ("bark dark", "#4A3A2C", .95, 3.2, f_bark),
        ("moss vine", "#4F7F36", .95, 1.8, MOSS), ("crystal teal", "#3FB8B0", .2, 2.0, f_crystal),
        ("banner green", "#2F6B45", .9, 1.2, WEAVE),
        ("gold leaf trim", "#D4AF37", .35, 2.4, _g(f_metal, bands=5, brush=.1, tarnish=.05)),
        ("ornament paving", "#C9C1A8", .78, 2.6, f_carved),
        ("leaf litter", "#7A6A38", .95, 2.4, LEAF), ("blossom", "#9A6FC4", .85, 2.0, f_blossom),
    ],
    "ironpeak": [
        ("grey ashlar", "#77797C", .84, 3.2, _g(f_mason, params=_mason([48, 48, 36, 60, 48], [60, 80, 100], .14, mortar=2.5, bevel=8.0, hue=-1.0))),
        ("ashlar dark", "#58595C", .86, 3.2, _g(f_mason, params=_mason([30] * 8, [40, 60, 80], .18, mortar=2.5, hue=-1.0))),
        ("slate grey blue", "#4A5868", .58, 2.4, SLATE), ("oak dark", "#4A3222", .85, 2.0, TIMBER),
        ("timber light", "#8F6B45", .85, 2.0, TIMBER), ("slate dark", "#33414F", .55, 2.4, SLATE),
        ("rune plate", "#62656A", .7, 2.6, f_rune),
        ("gold band", "#D0A02C", .36, 2.6, _g(f_metal, bands=3, rivets=True, tarnish=.07)),
        ("iron forged", "#3C3D42", .48, 2.2, _g(f_metal, bands=2, brush=.1, tarnish=.3, rivets=True)),
        ("brass copper", "#B0703A", .42, 1.4, _g(f_metal, brush=.1, tarnish=.35)),
        ("raw rock", "#5E5A55", .9, 3.4, _g(f_angular, count=30, vein="#B08A45")),
        ("banner navy", "#1F2D55", .9, 1.2, WEAVE),
        ("snow", "#E9EEF2", .65, 1.0, _g(f_noise, amp=.04, sparkle="#FFFFFF")),
        ("flagstone", "#6E6F70", .82, 3.0, T.cell_flagstone),
        ("soot", "#252322", .95, 1.2, _g(f_noise, amp=.18, speck=.3)),
        ("ember amber", "#4A2A14", .5, 2.0, _g(f_cracks, glow="#E08A1E", count=45, width=4.0)),
    ],
}

# interior slot layout shared by all realms (8 stud period)
INTERIOR_SLOTS = ["floor planks", "floor stone", "plaster wall", "beam dark", "beam light", "panelling", "ceiling planks",
                  "fabric a", "fabric b", "fabric c", "rug", "leather", "soot iron", "shelf wood", "tabletop", "metal ware"]
_INT_STYLE = [  # (roughness, normal strength, builder) per slot
    (.75, 2.0, T.cell_floor), (.85, 3.0, T.cell_flagstone), (.92, 1.4, PLASTER), (.82, 2.2, T.cell_beam),
    (.82, 2.2, T.cell_beam), (.72, 2.4, T.cell_panelling), (.85, 2.0, T.cell_ceiling), (.9, 1.2, WEAVE),
    (.9, 1.2, WEAVE), (.9, 1.2, WEAVE), (.95, 1.4, None), (.65, 1.8, T.cell_leather), (.55, 1.2, IRON),
    (.8, 2.0, _g(f_boards, rows=8, tone=.14)), (.6, 1.8, _g(f_boards, rows=4, tone=.1, nails=False)),
    (.3, 1.0, _g(f_metal, brush=.08, tarnish=.08)),
]
_INT_HEX = {
    "crownguard": ["#9A6A3C", "#8E8A84", "#E9DCBD", "#5A3A24", "#8A5A34", "#7A5230", "#8F6A42", "#2C4A90", "#A8332B", "#E6DCC0", "#8A3A2C", "#6E4326", "#3A3B3F", "#80582F", "#9C7042", "#B7A06A"],
    "blacktusk": ["#5E452C", "#4A4743", "#8C7A62", "#3A2A1C", "#6A4A2E", "#553A26", "#4B3623", "#A12A22", "#6E1B17", "#7A5C40", "#6E2A20", "#8A6A48", "#2F2D2B", "#5E452C", "#705236", "#6A625A"],
    "silverwood": ["#C4A172", "#CFC7AC", "#EAE4D0", "#8A6A48", "#CDBB98", "#B38E62", "#D2BC92", "#2F6B45", "#D4AF37", "#E6DFC8", "#2F6B45", "#7A5C38", "#4A4A48", "#B99668", "#C9A679", "#D4AF37"],
    "ironpeak": ["#4E3826", "#6E6F70", "#8D8A84", "#3A281C", "#7A5A3A", "#4A3222", "#5A3F2A", "#1F2D55", "#D0A02C", "#77797C", "#6A2A24", "#5A3A24", "#33343A", "#55402C", "#664A30", "#B0703A"],
}

REALMS = sorted(EXTERIOR)
EXTERIOR_CELLS = {r: [row[0] for row in EXTERIOR[r]] for r in REALMS}


def material_name(realm, interior=False):
    return f"{realm.capitalize()} | {'interior ' if interior else ''}trim sheet"


def cell_index(realm, label, interior=False):
    """Cell index of a palette label on a realm sheet (raises ValueError for unknown labels)."""
    return (INTERIOR_SLOTS if interior else EXTERIOR_CELLS[realm]).index(label)


def build(realm, interior=False):
    if interior:
        rows = [(f"int {slot}", _INT_HEX[realm][i], *_INT_STYLE[i]) for i, slot in enumerate(INTERIOR_SLOTS)]
    else:
        rows = EXTERIOR[realm]
    keys, builders, strength, rvar = [], {}, {}, {}
    for label, hexcol, rough, strg, fn in rows:
        key = f"{realm}:{label}"
        T.HEX[key], T.ROUGH[key] = hexcol, rough
        keys.append(key)
        if interior and realm == "blacktusk" and fn is WEAVE:
            fn = _g(WEAVE, stripe=False)                  # orc wool carries no gold trim
        if fn is None:                                   # rug: diamond lattice in the realm's three textile colours
            fn = lambda k, s, c=_INT_HEX[realm]: f_rug(s, (c[7], c[8], c[9], c[10]))
        builders[key] = (lambda s, k=key, f=fn: f(k, s))
        strength[key], rvar[key] = strg, 0.1
    seed0 = 11000 + 1000 * REALMS.index(realm) + (500 if interior else 0)
    return T._build(keys, builders, strength, {k: 0.03 for k in keys}, rvar, seed0)


def f_rug(seed, colours):
    yy, xx = _grid()
    d = np.abs(((xx / CORE * 4) % 1.0) - 0.5) + np.abs(((yy / CORE * 4) % 1.0) - 0.5)
    idx = np.digitize(d, [0.12, 0.28, 0.40])
    col = np.zeros((CORE, CORE, 3))
    for i, c in enumerate(colours):
        col[idx == i] = T.hex_rgb(c)
    thread = 0.5 + 0.5 * np.sin(2 * math.pi * xx / 6) * np.sin(2 * math.pi * yy / 6)
    k = 0.82 + 0.16 * thread + 0.06 * T.pnoise(seed, 0.5) + 0.04 * T.pnoise(seed + 1, 1.4)
    return T._clip(col * k[..., None]), T._clip(0.5 + 0.3 * thread)


def sheet_paths(realm, interior=False):
    name = f"{realm}-{'interior-' if interior else ''}trim"
    return {k: ROOT_TEX / realm / f"{name}-{k}.png" for k in ("albedo", "normal", "roughness")}


def write(realm, interior=False):
    maps = build(realm, interior)
    bad = T.check_gutters(maps)
    if bad:
        raise SystemExit(f"{realm}: gutter != wrapped core in {bad}")
    for k, p in sheet_paths(realm, interior).items():
        T.write_png(p, maps[k])
        print("wrote", p, p.stat().st_size, "bytes, rough255", round(float((maps["roughness"] == 255).mean()), 4) if k == "roughness" else "")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    realms = [argv[argv.index("--realm") + 1]] if "--realm" in argv else REALMS
    kinds = [False] * ("--interior" not in argv) + [True] * ("--exterior" not in argv)
    for realm in realms:
        for interior in kinds:
            write(realm, interior)


if __name__ == "__main__":
    main()
