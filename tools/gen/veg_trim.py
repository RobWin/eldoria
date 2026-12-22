"""Vegetation trim/atlas sheet `env-veg-trim` (1024 x 1024, albedo / normal / roughness, RGB, no alpha).

Same layout as docs/TRIM-SHEET-CONVENTION.md (4 x 4 cells of 256 px, 240 px core + 8 px wrapped gutter) but
the cells are *atlas* cells, not only tileable materials: leaf cells hold ONE leaf surface (u across, v along the
leaf), petal and palette cells hold swatch grids, mushroom cells hold cap/stem discs. Silhouettes come from
geometry (real leaf-shaped polygons), so no alpha channel is needed. Vertex colour `Col` multiplies the albedo
(per-instance tint and ambient occlusion); the textures must read acceptably without it (Studio use of vertex
colour next to a SurfaceAppearance is unverified).

Procedural only: numpy FFT noise, Voronoi and analytic patterns from fixed seeds (helpers reused from gv_trim);
no photo, scan, external image, generative service, concept board or Design Pack content.

    blender --background --factory-startup --disable-autoexec --python tools/gen/veg_trim.py -- --sheet
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gv_trim import (CELL, CORE, GUTTER, SHEET, check_gutters, hex_rgb, pnoise, voronoi, warp,  # noqa: E402
                     write_png, _clip, _pad)

TEX_DIR = Path(__file__).resolve().parents[2] / "assets" / "textures" / "envveg"
SHEET_NAME = "env-veg-trim"
MATERIAL_NAME = "Veg | trim sheet"
N = CORE

CELLS = ["bark oak", "bark birch", "bark conifer", "bark dead",
         "leaf oak", "leaf light", "leaf maple", "needles",
         "leaf long", "petals", "blade stem", "mushrooms",
         "mushroom red", "palette", "moss clover", "litter"]
CELL_INDEX = {n: i for i, n in enumerate(CELLS)}
ROUGH = {"bark oak": 0.92, "bark birch": 0.8, "bark conifer": 0.9, "bark dead": 0.95, "leaf oak": 0.62,
         "leaf light": 0.6, "leaf maple": 0.62, "needles": 0.75, "leaf long": 0.6, "petals": 0.7,
         "blade stem": 0.66, "mushrooms": 0.6, "mushroom red": 0.5, "palette": 0.55, "moss clover": 0.9,
         "litter": 0.88}
STRENGTH = {"bark oak": 3.2, "bark birch": 1.6, "bark conifer": 3.0, "bark dead": 2.6, "leaf oak": 1.8, "leaf light": 1.6,
            "leaf maple": 1.8, "needles": 2.0, "leaf long": 1.4, "petals": 1.0, "blade stem": 1.2, "mushrooms": 1.0,
            "mushroom red": 1.0, "palette": 0.6, "moss clover": 2.0, "litter": 2.2}

YY, XX = np.mgrid[0:N, 0:N].astype(np.float64)
YY = YY / N
XX = XX / N


def lerp(a, b, t):
    return a + (b - a) * t


def col(h):
    return hex_rgb(h)[None, None, :]


def mix(c0, c1, t):
    return c0 + (c1 - c0) * t[..., None]


def fold(a):
    return np.abs(a)


# ------------------------------------------------------------------ bark (tileable)
def cell_bark_oak(seed):
    """Deep vertical furrows with cross cracks; grey-brown ridges, near-black crevices, a little lichen."""
    big = warp(pnoise(seed, 1.1, 0.55, 3.0), seed + 10, 6.0)          # stretched along v
    mid = warp(pnoise(seed + 1, 1.0, 1.0, 4.0), seed + 12, 3.0)
    ridge = 1.0 - fold(np.sin((XX * 7.0 + 0.22 * big + 0.1 * mid) * np.pi * 2.0))
    ridge = _clip(ridge ** 1.4)
    cross = _clip(1.0 - np.abs(pnoise(seed + 2, 1.0, 3.0, 0.7)) * 1.8)
    h = _clip(0.15 + 0.75 * ridge * (0.55 + 0.45 * cross) + 0.05 * pnoise(seed + 3, 0.6))
    dark, mid_c, hi = col("#2E2118"), col("#85654A"), col("#C0A57F")
    c = mix(dark, mix(mid_c, hi, _clip(0.5 + 0.35 * big)), _clip((h - 0.1) * 1.5))
    lichen = _clip(pnoise(seed + 4, 1.4) - 0.9) * 1.2
    c = mix(c, col("#7D8C55") * 0.9, lichen * (0.5 + 0.5 * h))
    return _clip(c), h


def cell_bark_birch(seed):
    """Creamy white bark, black horizontal lenticels, grey peeling bands, faint vertical grain."""
    grain = warp(pnoise(seed, 1.0, 0.35, 3.0), seed + 5, 4.0)
    base = col("#E8E2D2") * (1.0 + 0.04 * grain)[..., None]
    rows = (pnoise(seed + 1, 1.2, 4.0, 0.25) + 0.3 * pnoise(seed + 2, 0.8))
    dash = _clip((rows - 1.1) * 3.0) * _clip(pnoise(seed + 3, 0.7, 1.0, 0.4) * 2.0 + 0.4)
    band = _clip(pnoise(seed + 4, 1.5, 3.0, 0.3) - 0.5)
    c = mix(base, col("#9A9486"), band * 0.6)
    c = mix(c, col("#2A2724"), _clip(dash * 1.2))
    h = _clip(0.6 - 0.35 * dash - 0.1 * band + 0.05 * grain)
    return _clip(c), h


def cell_bark_conifer(seed):
    """Vertically elongated bark plates split by dark fissures; red-brown with tone shift per plate."""
    pid, d1, d2 = voronoi(seed, 90)
    # stretch: re-run voronoi on a warped domain by sampling a squeezed copy
    rs = np.random.RandomState(seed + 1)
    tone = rs.uniform(-0.18, 0.18, 90)[pid]
    edge = _clip((d2 - d1) / 4.0)
    streak = warp(pnoise(seed + 2, 1.0, 0.4, 3.0), seed + 7, 4.0)
    h = _clip(0.25 + 0.7 * edge ** 0.7 + 0.04 * streak)
    base = col("#6B4430")
    c = base * (1 + tone + 0.06 * streak)[..., None]
    c = mix(col("#24150E"), c, _clip(0.2 + 0.9 * edge))
    c = mix(c, col("#A6805C"), _clip(0.25 * (tone + 0.2) + 0.2 * edge ** 3))
    return _clip(c), h


def cell_bark_dead(seed):
    """Silver-grey weathered wood: long grain, deep splits, a few pale knots."""
    gr = warp(pnoise(seed, 0.9, 0.18, 4.0), seed + 3, 5.0)
    gr2 = pnoise(seed + 1, 0.9, 0.5, 6.0)
    split = _clip(1.0 - np.abs(pnoise(seed + 2, 1.1, 0.5, 2.5)) * 2.2)
    h = _clip(0.5 + 0.18 * gr + 0.08 * gr2 - 0.5 * split ** 2)
    c = mix(col("#5A5348"), col("#B2A998"), _clip(0.5 + 0.28 * gr + 0.15 * gr2))
    c = mix(c, col("#1E1A16"), _clip(split ** 2 * 1.2))
    c = mix(c, col("#8E9B6A"), _clip(pnoise(seed + 5, 1.4) - 1.2) * 1.5)
    return _clip(c), h


# ------------------------------------------------------------------ leaves (one leaf per cell; v up = tip)
def _leaf_surface(seed, base, tip, vein, edge, nveins, sunk=0.5, mottle=0.07):
    t = 1.0 - YY                          # 0 base (bottom of image) .. 1 tip
    s = (XX - 0.5) * 2.0                  # -1 .. 1
    a = np.abs(s)
    big = warp(pnoise(seed, 1.1), seed + 3, 6.0)
    fine = pnoise(seed + 1, 0.6)
    c = mix(base, tip, _clip(t * 0.9 + 0.1 * big))
    c = c * (1 + mottle * big + 0.035 * fine)[..., None]
    rib = np.exp(-(a / 0.045) ** 2) * _clip(1.15 - t * 0.55)
    side = np.exp(-((((t * nveins - a * 1.1) % 1.0) - 0.5) / 0.09) ** 2) * _clip(1.0 - a) * _clip(1.0 - t * 0.2)
    veins = _clip(rib + 0.55 * side)
    c = mix(c, vein, veins * 0.55)
    c = mix(c, edge, _clip(a ** 4) * 0.4)
    h = _clip(0.55 - sunk * 0.35 * veins + 0.05 * fine + 0.08 * (1 - a ** 2))
    return _clip(c), h


def cell_leaf_oak(seed):
    return _leaf_surface(seed, col("#2E5224"), col("#6E9A3A"), col("#9BBE5A"), col("#1D3817"), 6, 0.6)


def cell_leaf_light(seed):
    c, h = _leaf_surface(seed, col("#5C8A34"), col("#A9C95A"), col("#D6E98A"), col("#3F6C27"), 5, 0.5, 0.09)
    return c, h


def cell_leaf_maple(seed):
    """Autumn maple: yellow-orange centre, red lobes, darker brown-red edge; palmate veins from the base."""
    big = warp(pnoise(seed, 1.0), seed + 3, 7.0)
    fine = pnoise(seed + 1, 0.6)
    dx, dy = XX - 0.5, (1.0 - YY) - 0.12
    r = np.sqrt(dx * dx + dy * dy)
    ang = np.arctan2(dx, dy)
    rad = _clip(r / 0.62)
    c = mix(col("#E1A02A"), col("#B8261B"), _clip(rad * 1.1 + 0.28 * big))
    c = mix(c, col("#8A2F14"), _clip(rad ** 5) * 0.55)
    c = c * (1 + 0.05 * fine)[..., None]
    fan = np.exp(-(((ang * 5.0 / (np.pi * 0.75)) % 1.0 - 0.5) / 0.07) ** 2) * _clip(1.0 - rad * 0.85)
    c = mix(c, col("#F0C060"), fan * 0.5)
    h = _clip(0.55 - 0.18 * fan + 0.05 * fine)
    return _clip(c), h


def cell_leaf_long(seed):
    c, h = _leaf_surface(seed, col("#4F7A2C"), col("#9DBE4D"), col("#C8DE7A"), col("#35601F"), 9, 0.3, 0.1)
    # extra streaks along the leaf
    streak = pnoise(seed + 9, 0.9, 5.0, 0.3)
    return _clip(c * (1 + 0.05 * streak)[..., None]), h


def cell_needles(seed):
    """Top half: conifer needles; bottom half: the same, dusted with snow. Each half is periodic in u."""
    out = np.zeros((N, N, 3))
    ht = np.zeros((N, N))
    half = N // 2
    for k, snow in enumerate((False, True)):
        sd = seed + 11 * k
        hh = half
        y, x = np.mgrid[0:hh, 0:N].astype(np.float64)
        stroke = np.zeros((hh, N))
        rs = np.random.RandomState(sd)
        for _ in range(520):
            px, py = rs.uniform(0, N), rs.uniform(0, hh)
            ang = rs.uniform(-0.55, 0.55) + (np.pi / 2)
            ln = rs.uniform(10, 22)
            for tt in np.linspace(0, 1, 9):
                qx = (px + np.cos(ang) * ln * tt) % N
                qy = py + np.sin(ang) * ln * tt
                if 0 <= qy < hh - 1:
                    stroke[int(qy), int(qx)] = max(stroke[int(qy), int(qx)], 0.6 + 0.4 * tt)
        # thicken strokes
        st = np.maximum(stroke, np.maximum(np.roll(stroke, 1, 1), np.roll(stroke, 1, 0)))
        big = warp(pnoise(sd + 1, 1.1)[:hh], sd + 2, 5.0)[:hh] if False else pnoise(sd + 1, 1.1)[:hh]
        base = mix(col("#17341F"), col("#2F5E34"), _clip(0.5 + 0.3 * big))
        c = mix(base, col("#6E9A4A"), _clip(st * 0.8))
        h = _clip(0.25 + 0.6 * st + 0.05 * big)
        if snow:
            cover = _clip(pnoise(sd + 3, 1.2)[:hh] * 0.9 + 0.35) * _clip(1.0 - 0.5 * st)
            cover = _clip((cover - 0.25) * 2.0)
            c = mix(c, col("#EEF3F6"), cover * 0.92)
            h = _clip(h + 0.25 * cover)
        sl = slice(k * half, (k + 1) * half)
        out[sl] = c
        ht[sl] = h
    return _clip(out), ht


# ------------------------------------------------------------------ flowers, blades, palette
PETAL_COLOURS = ["#F6F3EA", "#F2E7B0", "#F4D21E", "#F08A24",
                 "#D62A1E", "#EC7FA6", "#C2307A", "#7E3FA8",
                 "#3F58C9", "#8FB4EE", "#B79ADF", "#5B2D86"]


def _swatch_grid(seed, colours, n=4):
    """n x n swatches of CORE/n px; each a soft gradient base->tip with fine veins along v and a darker rim."""
    out = np.zeros((N, N, 3))
    ht = np.zeros((N, N))
    sz = N // n
    for k in range(n * n):
        r, cc = divmod(k, n)
        sl = (slice(r * sz, (r + 1) * sz), slice(cc * sz, (cc + 1) * sz))
        if k >= len(colours):
            out[sl], ht[sl] = col("#808080")[0], 0.5
            continue
        base = hex_rgb(colours[k])
        yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float64) / sz
        t = 1.0 - yy
        rs = pnoise(seed + k, 0.8, n=N)[:sz, :sz]
        veins = 0.5 + 0.5 * np.sin(xx * 24.0 + rs * 1.2)
        c = base[None, None, :] * (0.78 + 0.28 * t)[..., None] * (1 + 0.05 * rs)[..., None]
        c = c * (0.94 + 0.06 * veins)[..., None]
        c = mix(c, np.clip(base * 1.18, 0, 1)[None, None, :] + 0 * c, _clip((t - 0.6) * 1.5) * 0.35)
        out[sl] = c
        ht[sl] = 0.5 + 0.12 * veins
    return _clip(out), _clip(ht)


def cell_petals(seed):
    return _swatch_grid(seed, PETAL_COLOURS)


def cell_blade_stem(seed):
    """Left half: grass blade (dark base -> bright -> straw tip, centre rib); right half: stem / reed (streaky olive)."""
    out = np.zeros((N, N, 3))
    ht = np.zeros((N, N))
    hw = N // 2
    y, x = np.mgrid[0:N, 0:hw].astype(np.float64)
    t, s = 1.0 - y / N, (x / hw - 0.5) * 2.0
    streak = pnoise(seed, 0.9, 6.0, 0.4)[:, :hw]
    c = mix(col("#2C4D1B"), col("#6FA335"), _clip(t * 1.5))
    c = mix(c, col("#C8C468"), _clip((t - 0.78) * 3.0) * 0.8)
    c = c * (1 + 0.06 * streak)[..., None]
    rib = np.exp(-(s / 0.06) ** 2)
    c = mix(c, col("#A8CA6A"), rib * 0.5)
    out[:, :hw] = c
    ht[:, :hw] = 0.5 + 0.12 * rib + 0.03 * streak
    streak2 = pnoise(seed + 5, 0.9, 7.0, 0.25)[:, :hw]
    nodes = _clip(1.0 - np.abs(((t * 4.0) % 1.0) - 0.5) * 18.0)
    c2 = mix(col("#3A5A22"), col("#7B9A3E"), _clip(0.5 + 0.25 * streak2))
    c2 = mix(c2, col("#B6B572"), nodes * 0.4)
    out[:, hw:] = c2
    ht[:, hw:] = 0.5 + 0.06 * streak2 + 0.15 * nodes
    return _clip(out), _clip(ht)


def _disc(seed, size, cap_in, cap_out, spots=None, glow=None, rim=0.04):
    """Top-down mushroom cap disc in a size x size patch: radial gradient, fibres, optional spots."""
    y, x = np.mgrid[0:size, 0:size].astype(np.float64) / size
    dx, dy = x - 0.5, y - 0.5
    r = np.sqrt(dx * dx + dy * dy) * 2.0
    ang = np.arctan2(dy, dx)
    fib = 0.5 + 0.5 * np.sin(ang * 40.0 + 3.0 * pnoise(seed, 0.8, n=N)[:size, :size])
    c = mix(cap_in, cap_out, _clip(r ** 1.4))
    c = c * (0.93 + 0.07 * fib)[..., None]
    c = c * (1 + 0.06 * pnoise(seed + 1, 0.8, n=N)[:size, :size])[..., None]
    h = _clip(0.55 - 0.1 * r + 0.03 * fib)
    if spots is not None:
        rs = np.random.RandomState(seed + 2)
        for _ in range(spots):
            a, rr = rs.uniform(0, np.pi * 2), np.sqrt(rs.uniform(0.04, 0.85)) * 0.82
            cx, cy = 0.5 + 0.5 * rr * np.cos(a), 0.5 + 0.5 * rr * np.sin(a)
            rad = rs.uniform(0.04, 0.09)
            m = _clip(1.0 - np.sqrt((x - cx) ** 2 + (y - cy) ** 2) / rad * 1.0)
            m = _clip(m * 3.0)
            c = mix(c, col("#F4EEDF"), m)
            h = _clip(h + 0.12 * m)
    if glow is not None:
        rs = np.random.RandomState(seed + 7)
        for _ in range(26):
            cx, cy = rs.uniform(0.15, 0.85), rs.uniform(0.15, 0.85)
            rad = rs.uniform(0.02, 0.045)
            m = _clip(_clip(1.0 - np.sqrt((x - cx) ** 2 + (y - cy) ** 2) / rad) * 2.5)
            c = mix(c, glow, m)
    c = mix(c, c * 0.7, _clip((r - 0.93) * 12.0))
    return _clip(c), h


def _stem_patch(seed, size, base, dark):
    y, x = np.mgrid[0:size, 0:size].astype(np.float64) / size
    st = pnoise(seed, 0.9, 6.0, 0.35, n=N)[:size, :size]
    c = mix(base[None, None, :] + 0 * x[..., None], dark[None, None, :] + 0 * x[..., None], _clip(0.5 + 0.3 * st))
    c = c * (0.92 + 0.12 * (1 - np.abs(x - 0.5) * 2.0))[..., None]
    return _clip(c), _clip(0.5 + 0.08 * st)


def _compose(patches, size):
    out = np.zeros((N, N, 3))
    ht = np.full((N, N), 0.5)
    for (r, cc), (a, h) in patches.items():
        sl = (slice(r * size, (r + 1) * size), slice(cc * size, (cc + 1) * size))
        out[sl], ht[sl] = a, h
    return _clip(out), ht


def cell_mushrooms(seed):
    """2 x 2 patches: glow cap (pale cyan, bright spots), glow stem, purple-grey cap, pale stem."""
    s = N // 2
    return _compose({
        (0, 0): _disc(seed, s, col("#6FD8E8"), col("#2C8FB5"), glow=col("#E8FFFF")),
        (0, 1): _stem_patch(seed + 10, s, col("#BFE9EE"), col("#7CC4D2")),
        (1, 0): _disc(seed + 20, s, col("#8A7B93"), col("#52445E"), spots=7),
        (1, 1): _stem_patch(seed + 30, s, col("#E4DCCB"), col("#B4A98F")),
    }, s)


def cell_mushroom_red(seed):
    """2 x 2 patches: red cap with white spots, cream stem, brown cap, tan cap."""
    s = N // 2
    return _compose({
        (0, 0): _disc(seed, s, col("#E23A27"), col("#8F1713"), spots=15),
        (0, 1): _stem_patch(seed + 10, s, col("#EFE6D2"), col("#C2B496")),
        (1, 0): _disc(seed + 20, s, col("#9B6A3E"), col("#5A3921")),
        (1, 1): _disc(seed + 30, s, col("#D8C08F"), col("#A88B5A")),
    }, s)


PALETTE = ["#C42A2A", "#2E2B5A", "#E07A22", "#A81E1E",     # red berry, blue-black berry, orange hip, holly berry
           "#8A4FA6", "#D888B4", "#6B4A2D", "#3C2A1A",      # heather, heather pink, cattail head, sunflower disc
           "#E8B90E", "#18120F", "#7A55C9", "#C7B6F0",      # daisy centre, poppy centre, lavender, lavender light
           "#3E5FB5", "#B8307F", "#F3F1E8", "#2D5120"]      # bluebell, foxglove, clover flower, dark leaf


def cell_palette(seed):
    out = np.zeros((N, N, 3))
    ht = np.full((N, N), 0.5)
    sz = N // 4
    for k, hx in enumerate(PALETTE):
        r, cc = divmod(k, 4)
        sl = (slice(r * sz, (r + 1) * sz), slice(cc * sz, (cc + 1) * sz))
        nz = pnoise(seed + k, 0.8, n=N)[:sz, :sz]
        out[sl] = hex_rgb(hx)[None, None, :] * (1 + 0.07 * nz)[..., None]
        ht[sl] = 0.5 + 0.05 * nz
    return _clip(out), _clip(ht)


# ------------------------------------------------------------------ ground (tileable)
def cell_moss_clover(seed):
    big = warp(pnoise(seed, 1.2), seed + 3, 8.0)
    fine = pnoise(seed + 1, 0.55)
    mid = pnoise(seed + 2, 0.9)
    c = mix(col("#35591F"), col("#6F9B3A"), _clip(0.5 + 0.28 * big + 0.12 * mid))
    c = c * (1 + 0.07 * fine)[..., None]
    h = _clip(0.45 + 0.14 * mid + 0.12 * fine)
    rs = np.random.RandomState(seed + 4)
    for _ in range(70):
        cx, cy, rot = rs.uniform(0, N), rs.uniform(0, N), rs.uniform(0, np.pi / 3)
        sc = rs.uniform(4.5, 7.5)
        tone = rs.uniform(0.85, 1.2)
        for k in range(3):
            a = rot + k * 2 * np.pi / 3
            lx, ly = cx + np.cos(a) * sc * 0.8, cy + np.sin(a) * sc * 0.8
            dxm = np.minimum(np.abs(XX * N - lx), N - np.abs(XX * N - lx))
            dym = np.minimum(np.abs(YY * N - ly), N - np.abs(YY * N - ly))
            m = _clip(1.0 - np.sqrt(dxm ** 2 + dym ** 2) / (sc * 0.85)) ** 0.6
            c = mix(c, col("#4F8A2E") * tone, m * 0.9)
            h = np.maximum(h, 0.5 + 0.35 * m)
        if rs.uniform() < 0.25:
            dxm = np.minimum(np.abs(XX * N - cx), N - np.abs(XX * N - cx))
            dym = np.minimum(np.abs(YY * N - cy), N - np.abs(YY * N - cy))
            m = _clip(1.0 - np.sqrt(dxm ** 2 + dym ** 2) / 2.2) ** 0.5
            c = mix(c, col("#F2F0E6"), m * 0.85)
    return _clip(c), _clip(h)


def cell_litter(seed):
    """Fallen leaves in browns / ochres / dull reds over dark soil."""
    soil = mix(col("#2B2016"), col("#4A3724"), _clip(0.5 + 0.3 * warp(pnoise(seed, 1.2), seed + 3, 6.0)))
    c = soil * (1 + 0.1 * pnoise(seed + 1, 0.6))[..., None]
    h = _clip(0.3 + 0.05 * pnoise(seed + 1, 0.6))
    rs = np.random.RandomState(seed + 4)
    tones = [hex_rgb(x) for x in ("#9C5B1C", "#B87A28", "#7B3A18", "#C99A3A", "#6A4A22", "#A8431E", "#8A6B2C")]
    for _ in range(95):
        cx, cy, ang = rs.uniform(0, N), rs.uniform(0, N), rs.uniform(0, np.pi)
        ln, wd = rs.uniform(9, 17), rs.uniform(4, 7)
        tone = tones[rs.randint(len(tones))] * rs.uniform(0.85, 1.12)
        dxm = (XX * N - cx + N / 2) % N - N / 2
        dym = (YY * N - cy + N / 2) % N - N / 2
        u = dxm * np.cos(ang) + dym * np.sin(ang)
        v = -dxm * np.sin(ang) + dym * np.cos(ang)
        e = (u / ln) ** 2 + (v / wd) ** 2
        m = _clip((1.0 - e) * 4.0)
        vein = np.exp(-(v / 0.8) ** 2) * (np.abs(u) < ln)
        lc = tone[None, None, :] * (1 - 0.18 * vein)[..., None]
        c = mix(c, lc + 0 * c, m)
        h = np.maximum(h, 0.45 + 0.3 * m - 0.05 * vein)
    return _clip(c), _clip(h)


BUILDERS = {"bark oak": cell_bark_oak, "bark birch": cell_bark_birch, "bark conifer": cell_bark_conifer,
            "bark dead": cell_bark_dead, "leaf oak": cell_leaf_oak, "leaf light": cell_leaf_light,
            "leaf maple": cell_leaf_maple, "needles": cell_needles, "leaf long": cell_leaf_long,
            "petals": cell_petals, "blade stem": cell_blade_stem, "mushrooms": cell_mushrooms,
            "mushroom red": cell_mushroom_red, "palette": cell_palette, "moss clover": cell_moss_clover,
            "litter": cell_litter}


# emissive mask: only the glow mushroom spots (cell 11, patch 0,0 of the 2x2) - written as a separate greyscale PNG
def emissive_mask():
    m = np.zeros((SHEET, SHEET), dtype=np.uint8)
    i = CELL_INDEX["mushrooms"]
    c, ro = i % 4, i // 4
    s = N // 2
    a, _ = cell_mushrooms(1000 + 37 * i)
    a = a[:s, :s]
    bright = (a.min(-1) > 0.78)
    m[ro * CELL + GUTTER: ro * CELL + GUTTER + s, c * CELL + GUTTER: c * CELL + GUTTER + s] = (bright * 255).astype(np.uint8)
    return m


SHEET_KEY = "base"
SHEET_KEYS = ("base", "ash", "frost", "lumen")


def lowpass(a, sigma):
    """Periodic gaussian low-pass (FFT), so a tileable cell stays exactly tileable."""
    n = a.shape[0]
    fy = np.fft.fftfreq(n)[:, None]
    fx = np.fft.fftfreq(n)[None, :]
    g = np.exp(-2.0 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy))
    if a.ndim == 2:
        return np.real(np.fft.ifft2(np.fft.fft2(a) * g))
    return np.stack([np.real(np.fft.ifft2(np.fft.fft2(a[..., k]) * g)) for k in range(a.shape[2])], -1)


BARK_SMOOTH = {"bark oak": 3.4, "bark birch": 1.6, "bark conifer": 2.6, "bark dead": 2.6}


BARK_CALM = {"bark oak": 0.55, "bark birch": 0.9, "bark conifer": 0.85, "bark dead": 0.6}   # luminance contrast kept


def _smooth_bark(fn, sigma, calm=1.0):
    """Smooth bark: keep the large furrows, plates and bands, drop the pixel-scale noise that read as speckle."""
    def build(seed):
        a, h = fn(seed)
        a = lowpass(a, sigma)
        m = a.mean((0, 1), keepdims=True)
        return _clip(m + (a - m) * calm), _clip(lowpass(h, sigma * 0.8))
    return build


for _n, _s in BARK_SMOOTH.items():
    BUILDERS[_n] = _smooth_bark(BUILDERS[_n], _s, BARK_CALM[_n])
_BASE_BUILDERS = dict(BUILDERS)


def use(key):
    """Select the active sheet. 'base' is the Greenvale-style kit sheet; 'ash', 'frost' and 'lumen' are realm re-skins
    with the same cell names and roles (see veg_trim_realm.py), so every renderer works unchanged on any sheet."""
    global SHEET_KEY, SHEET_NAME, MATERIAL_NAME
    if key not in SHEET_KEYS:
        raise SystemExit(f"unknown sheet {key}")
    SHEET_KEY = key
    SHEET_NAME = "env-veg-trim" if key == "base" else f"env-veg-{key}-trim"
    MATERIAL_NAME = "Veg | trim sheet" if key == "base" else f"Veg {key} | trim sheet"


def _cell(name, seed):
    if SHEET_KEY == "base":
        return _BASE_BUILDERS[name](seed)
    import veg_trim_realm as R
    return R.build(SHEET_KEY, name, seed)


def build_sheet():
    alb = np.zeros((SHEET, SHEET, 3))
    rough = np.zeros((SHEET, SHEET))
    nrm = np.zeros((SHEET, SHEET, 3))
    for i, name in enumerate(CELLS):
        sd = 1000 + 37 * i
        a, h = _cell(name, sd)
        h = _clip(h + 0.02 * pnoise(sd + 500, 0.7))
        lum = a.mean(-1)
        r = _clip(ROUGH[name] - 0.08 + 0.18 * (0.5 - h) + 0.07 * pnoise(sd + 501, 0.9) + 0.1 * (0.5 - lum))
        a, h, r = _pad(a), _pad(h), _pad(r)
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
        s = STRENGTH[name] * 15.0
        nv = np.stack([-gx * s, gy * s, np.ones_like(h)], -1)
        nv /= np.linalg.norm(nv, axis=-1, keepdims=True)
        c, ro = i % 4, i // 4
        sl = (slice(ro * CELL, (ro + 1) * CELL), slice(c * CELL, (c + 1) * CELL))
        alb[sl], nrm[sl], rough[sl] = a, nv, r
    return {"albedo": (alb * 255 + 0.5).astype(np.uint8),
            "normal": ((nrm * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8),
            "roughness": (rough * 255 + 0.5).astype(np.uint8)}


def sheet_paths():
    return {k: TEX_DIR / f"{SHEET_NAME}-{k}.png" for k in ("albedo", "normal", "roughness")}


def write_sheet():
    maps = build_sheet()
    bad = check_gutters(maps)
    if bad:
        raise SystemExit(f"gutter != wrapped core in {bad}")
    for k, p in sheet_paths().items():
        write_png(p, maps[k])
    if SHEET_KEY == "base":
        write_png(TEX_DIR / f"{SHEET_NAME}-emissive.png", emissive_mask())
    return sheet_paths()


# ------------------------------------------------------------------ UV helpers (used by veg_lib)
def uv(cell, lu, lv, region=(0.0, 0.0, 1.0, 1.0), inset=0.012):
    """Map local (lu, lv) in 0..1 (lv=1 is the top of the picture) of `region` (x0, y0, x1, y1 in picture
    fractions from the top-left of the cell core) to atlas UV (v up)."""
    i = cell if isinstance(cell, int) else CELL_INDEX[cell]
    c, ro = i % 4, i // 4
    x0, y0, x1, y1 = region
    # a local coordinate outside 0..1 would sample the neighbouring cell: refuse instead of clamping silently
    # (1e-6 absorbs float noise from e.g. cos/sin; larger overshoots are generator bugs)
    if not (-1e-6 <= lu <= 1.0 + 1e-6 and -1e-6 <= lv <= 1.0 + 1e-6):
        raise ValueError(f"uv({cell!r}): local ({lu:.4f}, {lv:.4f}) outside 0..1")
    lu = min(max(lu, 0.0), 1.0)
    lv = min(max(lv, 0.0), 1.0)
    fx = x0 + (x1 - x0) * (inset + (1 - 2 * inset) * lu)
    fy = y0 + (y1 - y0) * (inset + (1 - 2 * inset) * (1.0 - lv))
    px = c * CELL + GUTTER + fx * CORE
    py = ro * CELL + GUTTER + fy * CORE
    return (px / SHEET, 1.0 - py / SHEET)


def swatch(n, k):
    """Region of swatch k in an n x n grid (row-major from the top-left)."""
    r, c = divmod(k, n)
    return (c / n, r / n, (c + 1) / n, (r + 1) / n)


def write_all():
    for key in SHEET_KEYS:
        use(key)
        for k, p in write_sheet().items():
            print("WROTE", p)
    use("base")


if __name__ == "__main__":
    print("run tools/gen/veg_sheets.py instead (this module must be imported, not run, so the realm module shares its state)")
