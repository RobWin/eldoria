"""Greenvale trim sheet: procedural texture set, face cutting, UV layout, vertex-colour AO/wear.

Executed by Blender's bundled Python (numpy is bundled). Convention: docs/TRIM-SHEET-CONVENTION.md.
Everything here is generated from code and fixed seeds; no external image, generative service,
concept board or Design Pack content is read or derived.

Sheet: 1024 x 1024, 4 x 4 cells of 256 px. Each cell holds one tileable material: a 240 px periodic
core plus an 8 px wrapped gutter on every side (so bilinear filtering and the first mip levels never
read the neighbouring cell). One cell period covers PERIOD_STUDS (16, the module grid) studs = 15 px per stud.
Maps: albedo (sRGB), normal (OpenGL tangent space, flat = 127,127,255), roughness (grey).
A second, separate sheet (INTERIOR_*, greenvale-interior-trim) uses the same layout for interiors; CLI: -- --sheet | --interior.
"""
from __future__ import annotations

import math
import struct
import sys
import zlib
from pathlib import Path

import numpy as np

SHEET = 1024
CELL = 256
GUTTER = 8
CORE = CELL - 2 * GUTTER          # 240 px periodic core
PERIOD_STUDS = float(__import__('os').environ.get('GV_PERIOD', '16'))
STUD_M = 0.28
PERIOD_M = PERIOD_STUDS * STUD_M  # 4.48 m at the default 16 studs = one module grid cell
TEX_DIR = Path(__file__).resolve().parents[2] / "assets" / "textures" / "greenvale"
SHEET_NAME = "greenvale-trim"

# Palette-material name -> cell index. Names are those produced by common.pmat / gv_lib.X.
CELLS = ["oak", "oak dark", "plaster", "stone", "stone dark", "roof red", "moss", "iron",
         "thatch", "leaf", "leaf light", "leaf shade", "road", "water", "shutter blue", "rock"]
CELL_OF = {f"Greenvale | {n}": i for i, n in enumerate(CELLS)}
HEX = {"oak": "#8A5A34", "oak dark": "#5A3A24", "plaster": "#E6D6B0", "stone": "#9A958A",
       "stone dark": "#6B675F", "roof red": "#A8462F", "moss": "#6F8F3A", "iron": "#3A3B3F",
       "thatch": "#C9A45A", "leaf": "#4E7D2E", "leaf light": "#79A345", "leaf shade": "#36592A",
       "road": "#B89A62", "water": "#3C6E85", "shutter blue": "#2C4F8C", "rock": "#8D8A82"}
ROUGH = {"oak": 0.82, "oak dark": 0.85, "plaster": 0.92, "stone": 0.88, "stone dark": 0.9, "roof red": 0.78,
         "moss": 0.95, "iron": 0.5, "thatch": 0.95, "leaf": 0.8, "leaf light": 0.8, "leaf shade": 0.85,
         "road": 0.95, "water": 0.25, "shutter blue": 0.7, "rock": 0.9}
MATERIAL_NAME = "Greenvale | trim sheet"


def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


# ------------------------------------------------------------------ periodic noise
def pnoise(seed, beta=1.5, ax=1.0, ay=1.0, n=CORE):
    """Periodic (tileable) noise via FFT filtering of white noise; zero mean, unit variance.
    ax/ay scale the frequency response per axis (a small ax gives vertical streaks, i.e. features stretched along y; a small ay gives horizontal streaks)."""
    rng = np.random.RandomState(seed)
    f = np.fft.fft2(rng.standard_normal((n, n)))
    fx = np.fft.fftfreq(n)[None, :] * ax
    fy = np.fft.fftfreq(n)[:, None] * ay
    r = np.sqrt(fx * fx + fy * fy)
    r[0, 0] = 1.0
    amp = 1.0 / (r * n) ** beta
    amp[0, 0] = 0.0
    out = np.fft.ifft2(f * amp).real
    out -= out.mean()
    return out / (out.std() + 1e-9)


def voronoi(seed, count, n=CORE):
    """Periodic Voronoi: returns (cell id, distance to nearest, distance to second nearest)."""
    rng = np.random.RandomState(seed)
    pts = rng.uniform(0, n, size=(count, 2))
    y, x = np.mgrid[0:n, 0:n].astype(np.float64)
    d = np.empty((count, n, n))
    for i, (px, py) in enumerate(pts):
        dx = np.abs(x - px)
        dy = np.abs(y - py)
        dx = np.minimum(dx, n - dx)
        dy = np.minimum(dy, n - dy)
        d[i] = np.sqrt(dx * dx + dy * dy)
    order = np.argsort(d, axis=0)
    d1 = np.take_along_axis(d, order[:1], 0)[0]
    d2 = np.take_along_axis(d, order[1:2], 0)[0]
    return order[0], d1, d2


def _clip(a):
    return np.clip(a, 0.0, 1.0)


def warp(a, seed, amp=6.0, beta=1.4):
    """Periodic domain warp (wraparound bilinear sampling): breaks up the grid-aligned look of noise
    and Voronoi cells while keeping the cell exactly tileable. numpy only (Blender has no scipy)."""
    n = a.shape[0]
    dx = pnoise(seed, beta, n=n) * amp
    dy = pnoise(seed + 1, beta, n=n) * amp
    yy, xx = np.mgrid[0:n, 0:n]
    xs, ys = (xx + dx) % n, (yy + dy) % n
    x0, y0 = np.floor(xs).astype(int), np.floor(ys).astype(int)
    fx, fy = xs - x0, ys - y0
    x1, y1 = (x0 + 1) % n, (y0 + 1) % n
    if a.ndim == 3:
        fx, fy = fx[..., None], fy[..., None]
    return (a[y0, x0] * (1 - fx) * (1 - fy) + a[y0, x1] * fx * (1 - fy)
            + a[y1, x0] * (1 - fx) * fy + a[y1, x1] * fx * fy)


# ------------------------------------------------------------------ material cells
# each returns (albedo HxWx3 in 0..1 sRGB, height HxW in 0..1)
def cell_timber(name, seed):
    base = hex_rgb(HEX[name])
    n = CORE
    x = np.arange(n)[None, :].repeat(n, 0)
    npl = 8
    pw = n // npl
    plank = x // pw
    tone = np.random.RandomState(seed).uniform(-0.13, 0.12, npl)[plank]
    grain = pnoise(seed + 1, 1.7, 0.07, 1.0)          # streaks run along v (up)
    fine = pnoise(seed + 2, 0.8)
    seam = (x % pw < 3) | (x % pw > pw - 2)
    knot = np.zeros((n, n))
    rng = np.random.RandomState(seed + 3)
    yy, xx = np.mgrid[0:n, 0:n]
    for _ in range(3):
        kx, ky = rng.randint(0, n), rng.randint(0, n)
        dx = np.minimum(np.abs(xx - kx), n - np.abs(xx - kx))
        dy = np.minimum(np.abs(yy - ky), n - np.abs(yy - ky))
        knot += np.exp(-((dx / 5.0) ** 2 + (dy / 12.0) ** 2))
    k = 1 + tone + 0.20 * grain + 0.05 * fine - 0.28 * knot
    k = np.where(seam, k * 0.55, k)
    alb = _clip(base[None, None, :] * k[..., None])
    h = _clip(0.55 + 0.08 * grain + 0.03 * fine - 0.35 * seam - 0.15 * knot)
    return alb, h


def cell_plaster(name, seed):
    """Lime plaster: trowel mottling, hairline cracks, flaked patches that expose the warm underlayer,
    damp staining (a periodic vertical gradient, so it is darkest at the period seam)."""
    base = hex_rgb(HEX[name])
    n = CORE
    coarse = pnoise(seed, 1.0)
    trowel = pnoise(seed + 5, 1.1, 1.0, 0.35) * 0.6 + pnoise(seed + 6, 1.1, 0.35, 1.0) * 0.6
    fine = pnoise(seed + 1, 0.5)
    ridge = np.abs(warp(pnoise(seed + 2, 1.9), seed + 20, 10.0))
    crack = np.exp(-(ridge / 0.045) ** 2)
    k = 1 + 0.05 * coarse + 0.05 * trowel + 0.035 * fine - 0.30 * crack
    yy = np.arange(n)[:, None].repeat(n, 1) / n
    stain = _clip(0.45 + 0.4 * pnoise(seed + 4, 2.0, 0.6, 1.0) + 0.25 * np.cos(2 * math.pi * yy))   # periodic in y
    k *= 1 - 0.18 * stain
    flake = _clip((warp(pnoise(seed + 7, 1.3), seed + 30, 8.0) - 1.45) / 0.4)    # sparse flaked patches
    under = hex_rgb("#B9906A")
    col = base[None, None, :] * k[..., None]
    col = col * (1 - 0.7 * flake[..., None]) + under[None, None, :] * (0.7 * flake[..., None]) * (0.85 + 0.15 * fine)[..., None]
    h = _clip(0.62 + 0.05 * coarse + 0.04 * trowel + 0.03 * fine - 0.4 * crack - 0.25 * flake)
    return _clip(col), h


def cell_stone(name, seed, dark=False):
    """Ashlar: per-block tone and warm/cool hue shift, lit top bevel, chipped arrises, pitting,
    sandy dark mortar and vertical damp streaks."""
    base = hex_rgb(HEX[name])
    n = CORE
    rng = np.random.RandomState(seed)
    rows = 8
    rh = n // rows
    alb = np.zeros((n, n, 3))
    h = np.zeros((n, n))
    edgemap = np.zeros((n, n))
    spec = pnoise(seed + 1, 0.9)
    coarse = pnoise(seed + 2, 1.3)
    warm = np.array([0.07, 0.015, -0.06])
    mortar_col = base * 0.40 + np.array([0.05, 0.04, 0.02])
    for r in range(rows):
        widths, pos = [], 0
        while pos < n:
            w = int(rng.choice([30, 40, 50, 60]))
            if n - pos - w < 20:
                w = n - pos
            widths.append(w)
            pos += w
        row_a = np.zeros((rh, n, 3))
        row_h = np.zeros((rh, n))
        row_e = np.zeros((rh, n))
        x0 = 0
        for w in widths:
            tone = rng.uniform(-0.22, 0.20)
            hue = rng.uniform(-1.0, 1.0)
            xs = np.arange(w)[None, :]
            ys = np.arange(rh)[:, None]
            edge = np.minimum(np.minimum(xs, w - 1 - xs), np.minimum(ys, rh - 1 - ys)).astype(float)
            mortar = edge < 2.0
            bev = _clip(edge / 5.0)
            top_lit = 1.0 + 0.16 * _clip(1.0 - ys / (rh * 0.5)) - 0.10 * _clip((ys / rh - 0.6) / 0.4)
            tint = base[None, None, :] * (1 + tone) + hue * warm[None, None, :] * (1 + tone)
            col = tint * (top_lit * (0.78 + 0.22 * bev))[..., None]
            col = np.where(mortar[..., None], mortar_col[None, None, :], col)
            row_a[:, x0:x0 + w] = np.broadcast_to(col, (rh, w, 3))
            row_h[:, x0:x0 + w] = np.where(mortar, 0.0, bev ** 0.6)
            row_e[:, x0:x0 + w] = edge
            x0 += w
        sh = int(rng.randint(0, n))
        alb[r * rh:(r + 1) * rh] = np.roll(row_a, sh, axis=1)
        h[r * rh:(r + 1) * rh] = np.roll(row_h, sh, axis=1)
        edgemap[r * rh:(r + 1) * rh] = np.roll(row_e, sh, axis=1)
    chip = (warp(pnoise(seed + 5, 0.9), seed + 40, 5.0) > 1.0) & (edgemap < 7) & (edgemap >= 2)
    pits = pnoise(seed + 6, 0.35) > 1.8
    streak = _clip(warp(pnoise(seed + 7, 1.8, 0.45, 1.0), seed + 50, 6.0) - 0.4)
    k = 1 + 0.10 * coarse + 0.07 * spec
    alb = alb * k[..., None]
    alb = np.where(chip[..., None], alb * 0.72, alb)
    alb = np.where(pits[..., None], alb * 0.72, alb)
    alb = alb * (1 - 0.16 * streak)[..., None]
    h = h * 0.8 + 0.03 * spec + 0.2
    h = np.where(chip, h - 0.22, h)
    h = np.where(pits, h - 0.12, h)
    return _clip(alb), _clip(h)


def cell_tiles(name, seed):
    """Clay roof tiles: strong per-tile tone and hue variation, scalloped shadowed lower edge,
    soot/lichen speckle on the exposed edge."""
    base = hex_rgb(HEX[name])
    n = CORE
    rng = np.random.RandomState(seed)
    rows, per = 12, 8
    rh, tw = n // rows, n // per
    yy, xx = np.mgrid[0:n, 0:n]
    row = yy // rh
    ly = (yy % rh).astype(float)
    off = (row % 2) * (tw // 2)
    xs = (xx + off) % n
    col_i = xs // tw
    lx = (xs % tw).astype(float)
    tone = rng.uniform(-0.17, 0.15, (rows, per))[row, col_i]
    hue = rng.uniform(-1, 1, (rows, per))[row, col_i]
    edge_y = rh * 0.78 + 3.0 * (1 - ((lx - tw / 2) / (tw / 2)) ** 2)
    body = ly < edge_y
    shade = 0.74 + 0.34 * _clip(1.0 - ly / (edge_y + 1e-6)) ** 0.7
    side = _clip(np.minimum(lx, tw - 1 - lx) / 3.0)
    wear = pnoise(seed + 1, 1.1)
    soot = _clip((pnoise(seed + 2, 0.8) - 0.8) / 0.6) * _clip((ly - rh * 0.45) / (rh * 0.4))
    k = np.where(body, (shade + tone) * (0.82 + 0.18 * side) + 0.06 * wear, 0.36)
    col = base[None, None, :] * k[..., None] + hue[..., None] * np.array([0.05, 0.02, -0.01])[None, None, :]
    col = col * (1 - 0.35 * soot[..., None]) + hex_rgb("#6E7448")[None, None, :] * (0.18 * soot[..., None])
    h = _clip(np.where(body, 0.45 + 0.45 * _clip(1.0 - ly / (edge_y + 1e-6)), 0.0) * (0.7 + 0.3 * side) + 0.03 * wear)
    return _clip(col), h


def cell_moss(name, seed):
    """Moss: low large-scale amplitude (the 4.48 m period must not read as a stamp), warped mid and fine
    octaves, many small clumps, short fibre strokes and a yellow-green drift."""
    base = hex_rgb(HEX[name])
    coarse = pnoise(seed, 1.1)
    mid = warp(pnoise(seed + 8, 0.8), seed + 60, 9.0)
    fine = pnoise(seed + 1, 0.4)
    fibre = pnoise(seed + 9, 0.6, 1.0, 0.25) * 0.5 + pnoise(seed + 10, 0.6, 0.25, 1.0) * 0.5
    id_, d1, d2 = voronoi(seed + 2, 320)
    clump = _clip((warp(d2 - d1, seed + 71, 5.0)) / 3.5)
    ctone = warp(np.random.RandomState(seed + 4).uniform(-0.07, 0.07, 320)[id_], seed + 70, 6.0)
    k = 0.86 + 0.045 * coarse + 0.10 * mid + 0.07 * fine + 0.06 * fibre + 0.12 * (clump - 0.5) + ctone
    yel = _clip(0.5 + 0.3 * pnoise(seed + 3, 1.5))
    col = base[None, None, :] * k[..., None] + (hex_rgb("#93A64A") - base)[None, None, :] * (0.25 * yel)[..., None]
    return _clip(col), _clip(0.5 + 0.07 * fine + 0.25 * clump + 0.08 * fibre)


def cell_iron(name, seed):
    base = hex_rgb(HEX[name])
    fine = pnoise(seed, 0.7)
    scratch = np.abs(pnoise(seed + 1, 1.2, 0.04, 1.0))
    sc = np.exp(-(scratch / 0.05) ** 2)
    rust_n = pnoise(seed + 2, 1.6)
    rust = _clip((rust_n - 0.9) / 0.6)
    col = base[None, None, :] * (0.9 + 0.12 * fine + 0.35 * sc)[..., None]
    col = col * (1 - rust[..., None]) + hex_rgb("#6A3A22")[None, None, :] * rust[..., None]
    return _clip(col), _clip(0.55 + 0.05 * fine - 0.1 * sc + 0.1 * rust)


def cell_thatch(name, seed):
    base = hex_rgb(HEX[name])
    n = CORE
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    twist = np.sin(2 * math.pi * (xx + yy * 0.5) * 40 / n)       # 6 px diagonal rope twist
    stripe = np.sin(2 * math.pi * xx * 20 / n)
    fine = pnoise(seed, 0.8)
    k = 0.88 + 0.07 * twist + 0.03 * stripe + 0.05 * fine
    return _clip(base[None, None, :] * k[..., None]), _clip(0.5 + 0.25 * twist + 0.05 * fine)


def cell_leaf(name, seed):
    """Foliage: two Voronoi scales with small tone ranges plus warp, so no single large leaf cluster repeats."""
    base = hex_rgb(HEX[name])
    id1, d1, d2 = voronoi(seed, 70)
    id2, e1, e2 = voronoi(seed + 5, 190)
    t1 = np.random.RandomState(seed + 1).uniform(-0.09, 0.09, 70)[id1]
    t2 = np.random.RandomState(seed + 6).uniform(-0.07, 0.07, 190)[id2]
    edge1 = _clip((d2 - d1) / 6.0)
    edge2 = _clip((e2 - e1) / 3.0)
    fine = pnoise(seed + 2, 0.6)
    mid = warp(pnoise(seed + 7, 0.9), seed + 80, 8.0)
    k = 1 + t1 + t2 + 0.05 * fine + 0.05 * mid - 0.10 * (1 - edge1) - 0.06 * (1 - edge2)
    k = warp(k, seed + 81, 4.0)
    sun = _clip(0.5 + 0.5 * mid) * edge2
    col = base[None, None, :] * k[..., None] + (hex_rgb("#B5C860") - base)[None, None, :] * (0.07 * sun)[..., None]
    return _clip(col), _clip(0.4 + 0.35 * edge1 + 0.2 * edge2 + 0.04 * fine)


def cell_ground(name, seed):
    """Packed earth road: pebble Voronoi, warped, speckle, subtle wheel-rut-free mottling."""
    base = hex_rgb(HEX[name])
    id_, d1, d2 = voronoi(seed, 260)
    tone = np.random.RandomState(seed + 1).uniform(-0.12, 0.12, 260)[id_]
    coarse = pnoise(seed + 2, 1.2)
    mid = warp(pnoise(seed + 3, 0.8), seed + 90, 8.0)
    speck = (pnoise(seed + 4, 0.3) > 1.5)
    k = 1 + tone + 0.035 * coarse + 0.06 * mid - 0.20 * (1 - _clip((d2 - d1) / 2.5))
    col = base[None, None, :] * k[..., None]
    col = np.where(speck[..., None], col * 0.7, col)
    return _clip(warp(col, seed + 91, 3.0)), _clip(0.4 + 0.4 * _clip((d2 - d1) / 3.0) + 0.03 * mid)


def cell_water(name, seed):
    base = hex_rgb(HEX[name])
    n = CORE
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    rip = np.sin(2 * math.pi * (xx * 6 + yy * 2) / n + 2.0 * pnoise(seed, 1.4))
    k = 0.95 + 0.07 * rip + 0.04 * pnoise(seed + 1, 1.0)
    return _clip(base[None, None, :] * k[..., None]), _clip(0.5 + 0.15 * rip)


def cell_rock(name, seed):
    """Natural (non-masonry) stone for boulders and outcrops: strata, cracks, lichen speckle."""
    base = hex_rgb(HEX[name])
    coarse = pnoise(seed, 1.3)
    strata = pnoise(seed + 1, 1.6, 6.0, 1.0)     # horizontal bands
    fine = pnoise(seed + 2, 0.7)
    ridge = np.abs(pnoise(seed + 3, 1.8))
    crack = np.exp(-(ridge / 0.05) ** 2)
    k = 1 + 0.09 * coarse + 0.06 * strata + 0.05 * fine - 0.35 * crack
    lich = _clip((pnoise(seed + 4, 1.0) - 1.3) / 0.5)
    col = base[None, None, :] * k[..., None]
    col = col * (1 - 0.35 * lich[..., None]) + hex_rgb("#A7B070")[None, None, :] * (0.35 * lich[..., None])
    return _clip(col), _clip(0.6 + 0.12 * coarse + 0.05 * fine - 0.5 * crack)


def cell_paint(name, seed):
    base = hex_rgb(HEX[name])
    brush = pnoise(seed, 1.5, 1.0, 0.1)
    fine = pnoise(seed + 1, 0.6)
    k = 1 + 0.05 * brush + 0.025 * fine
    return _clip(base[None, None, :] * k[..., None]), _clip(0.55 + 0.05 * brush)


BUILDERS = {
    "oak": lambda s: cell_timber("oak", s), "oak dark": lambda s: cell_timber("oak dark", s),
    "plaster": lambda s: cell_plaster("plaster", s), "stone": lambda s: cell_stone("stone", s),
    "stone dark": lambda s: cell_stone("stone dark", s), "roof red": lambda s: cell_tiles("roof red", s),
    "moss": lambda s: cell_moss("moss", s), "iron": lambda s: cell_iron("iron", s),
    "thatch": lambda s: cell_thatch("thatch", s), "leaf": lambda s: cell_leaf("leaf", s),
    "leaf light": lambda s: cell_leaf("leaf light", s), "leaf shade": lambda s: cell_leaf("leaf shade", s),
    "road": lambda s: cell_ground("road", s), "water": lambda s: cell_water("water", s),
    "shutter blue": lambda s: cell_paint("shutter blue", s), "rock": lambda s: cell_rock("rock", s),
}


def _pad(a):
    pw = [(GUTTER, GUTTER), (GUTTER, GUTTER)] + [(0, 0)] * (a.ndim - 2)
    return np.pad(a, pw, mode="wrap")


# normal-map strength (before STRENGTH_GAIN), fine height detail, and roughness variation per cell
STRENGTH_GAIN = 1.5
STRENGTH = {"stone": 3.0, "stone dark": 3.0, "roof red": 3.0, "oak": 2.0, "oak dark": 2.0,
            "plaster": 1.4, "moss": 1.6, "iron": 1.2, "thatch": 1.1, "leaf": 2.0, "leaf light": 2.0,
            "leaf shade": 2.0, "road": 1.8, "water": 0.5, "shutter blue": 0.5, "rock": 3.0}
MICRO = {"stone": 0.05, "stone dark": 0.05, "rock": 0.06, "plaster": 0.03, "moss": 0.05, "road": 0.05,
         "roof red": 0.03, "oak": 0.03, "oak dark": 0.03}
RVAR = {"stone": 0.12, "stone dark": 0.12, "rock": 0.12, "plaster": 0.09, "iron": 0.16, "water": 0.05,
        "roof red": 0.10, "moss": 0.07, "road": 0.09, "shutter blue": 0.06}


def _build(cells, builders, strength, micro, rvar, seed0):
    alb = np.zeros((SHEET, SHEET, 3))
    rough = np.zeros((SHEET, SHEET))
    nrm = np.zeros((SHEET, SHEET, 3))
    for i, name in enumerate(cells):
        sd = seed0 + 37 * i
        a, h = builders[name](sd)
        h = _clip(h + micro.get(name, 0.02) * pnoise(sd + 500, 0.7))
        rn = pnoise(sd + 501, 0.9)
        lum = a.mean(-1)
        r = _clip(ROUGH[name] - 0.14 + 0.22 * (0.5 - h) + rvar.get(name, 0.06) * rn + 0.16 * (0.5 - lum))
        a, h, r = _pad(a), _pad(h), _pad(r)
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5     # d/d(row); v points up = -row
        s = strength.get(name, 2.0) * STRENGTH_GAIN * 10.0
        nv = np.stack([-gx * s, gy * s, np.ones_like(h)], -1)
        nv /= np.linalg.norm(nv, axis=-1, keepdims=True)
        c, ro = i % 4, i // 4
        sl = (slice(ro * CELL, (ro + 1) * CELL), slice(c * CELL, (c + 1) * CELL))
        alb[sl] = a
        nrm[sl] = nv
        rough[sl] = r
    return {
        "albedo": (alb * 255 + 0.5).astype(np.uint8),
        "normal": ((nrm * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8),
        "roughness": (rough * 255 + 0.5).astype(np.uint8),
    }


def check_gutters(maps):
    """Every cell's 8 px gutter must equal the wrapped periodic core (albedo, roughness)."""
    G = GUTTER
    bad = []
    for key in ("albedo", "roughness"):
        m = maps[key]
        for i in range(16):
            c, ro = i % 4, i // 4
            cell = m[ro * CELL:(ro + 1) * CELL, c * CELL:(c + 1) * CELL]
            core = cell[G:G + CORE, G:G + CORE]
            ok = (np.array_equal(cell[:G, G:G + CORE], core[-G:]) and np.array_equal(cell[G + CORE:, G:G + CORE], core[:G])
                  and np.array_equal(cell[G:G + CORE, :G], core[:, -G:]) and np.array_equal(cell[G:G + CORE, G + CORE:], core[:, :G]))
            if not ok:
                bad.append((key, i))
    return bad


def build_sheet():
    """Returns dict of uint8 arrays: albedo (H,W,3), normal (H,W,3), roughness (H,W)."""
    return _build(CELLS, BUILDERS, STRENGTH, MICRO, RVAR, 1000)


# ------------------------------------------------------------------ interior sheet
# Separate set (greenvale-interior-trim-*): same 1024 / 4x4 / 240+8 layout, own cell list, NOT mixed into the
# exterior sheet. Planned period 8 studs (2.24 m = 30 px/stud) because rooms are small; no interior geometry exists
# yet, so nothing in gv_lib / Blender applies it (see docs/TRIM-SHEET-CONVENTION.md).
INTERIOR_NAME = "greenvale-interior-trim"
INTERIOR_CELLS = ["floor oak", "floor dark", "plaster warm", "plaster cool", "beam oak", "beam dark",
                  "flagstone", "flagstone dark", "panelling", "ceiling planks", "fabric red", "fabric blue",
                  "fabric green", "rug weave", "leather", "soot iron"]
HEX.update({"floor oak": "#9A6A3C", "floor dark": "#5E3F27", "plaster warm": "#E9DCBD", "plaster cool": "#CFD2C6",
            "beam oak": "#6E4528", "beam dark": "#402B1C", "flagstone": "#8D8B84", "flagstone dark": "#5F5E5A",
            "panelling": "#7A4E2E", "ceiling planks": "#4C3623", "fabric red": "#A3302A", "fabric blue": "#2F4C8A",
            "fabric green": "#3C6B3A", "rug weave": "#8A3A2C", "leather": "#5B3A22", "soot iron": "#2B2B2E"})
ROUGH.update({"floor oak": 0.62, "floor dark": 0.7, "plaster warm": 0.93, "plaster cool": 0.93, "beam oak": 0.8,
              "beam dark": 0.82, "flagstone": 0.78, "flagstone dark": 0.82, "panelling": 0.6, "ceiling planks": 0.85,
              "fabric red": 0.96, "fabric blue": 0.96, "fabric green": 0.96, "rug weave": 0.97, "leather": 0.55,
              "soot iron": 0.45})


def _boards(name, seed, rows, tone_amp, horizontal=True, nails=True):
    """Wooden boards with staggered butt joints, grain along the board, gaps and nail heads."""
    base = hex_rgb(HEX[name])
    n = CORE
    rng = np.random.RandomState(seed)
    bh = n // rows
    yy, xx = np.mgrid[0:n, 0:n]
    row = yy // bh
    ly = yy % bh
    joint_x = rng.randint(0, n, rows)
    lx = (xx - joint_x[row]) % n
    seg = (lx // (n // 2 if rows > 3 else n))
    tone = rng.uniform(-tone_amp, tone_amp, (rows, 2))[row, np.clip(seg, 0, 1)]
    grain = pnoise(seed + 1, 1.7, 1.0, 0.08)                 # small ay => streaks run along x
    grain2 = pnoise(seed + 2, 0.9, 1.0, 0.3)
    fine = pnoise(seed + 3, 0.6)
    gap = (ly < 2) | (ly > bh - 2)
    joint = (lx < 2) | ((lx > n // 2 - 2) & (lx < n // 2) & (rows > 3))
    wear = _clip(0.5 + 0.5 * pnoise(seed + 4, 1.8))
    k = 1 + tone + 0.10 * grain + 0.05 * grain2 + 0.04 * fine + 0.05 * wear
    k = np.where(gap | joint, k * 0.45, k)
    col = base[None, None, :] * k[..., None]
    if nails:
        for r in range(rows):
            for jx in (joint_x[r] + 6, joint_x[r] + n // 2 + 6 if rows > 3 else joint_x[r] + 6):
                for ny in (bh * 0.25, bh * 0.75):
                    d = np.hypot(((xx - jx + n // 2) % n) - n // 2, yy - (r * bh + ny))
                    col = np.where((d < 1.8)[..., None], col * 0.4, col)
    h = _clip(0.6 + 0.05 * grain + 0.03 * fine - 0.4 * (gap | joint))
    return _clip(col), h


def cell_floor(name, seed):
    return _boards(name, seed, 6, 0.12)


def cell_ceiling(name, seed):
    alb, h = _boards(name, seed, 4, 0.10)
    return alb, h


def cell_beam(name, seed):
    """Hewn beam: strong grain along u, long drying checks, and adze scallops."""
    base = hex_rgb(HEX[name])
    n = CORE
    grain = pnoise(seed, 1.8, 1.0, 0.05)
    fine = pnoise(seed + 1, 0.7)
    ridge = np.abs(warp(pnoise(seed + 2, 1.9, 1.0, 0.12), seed + 20, 5.0))
    check = np.exp(-(ridge / 0.04) ** 2)
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    adze = np.sin(2 * math.pi * (xx * 9 + 6 * pnoise(seed + 3, 1.4)) / n) * 0.5 + 0.5
    k = 1 + 0.14 * grain + 0.05 * fine + 0.05 * adze - 0.35 * check
    return _clip(base[None, None, :] * k[..., None]), _clip(0.6 + 0.08 * grain + 0.05 * adze - 0.35 * check)


def cell_panelling(name, seed):
    """Wall panelling: three framed raised panels (stiles and rails darker, panel field lighter)."""
    base = hex_rgb(HEX[name])
    n = CORE
    yy, xx = np.mgrid[0:n, 0:n]
    cw = n // 3
    lx = xx % cw
    frame = (lx < 12) | (lx > cw - 13) | (yy < 14) | (yy > n - 15)
    inner = (lx >= 12) & (lx <= cw - 13) & (yy >= 14) & (yy <= n - 15)
    bevel = _clip(np.minimum(np.minimum(lx - 12, cw - 13 - lx), np.minimum(yy - 14, n - 15 - yy)) / 6.0)
    grain = pnoise(seed, 1.7, 0.08, 1.0)
    fine = pnoise(seed + 1, 0.6)
    tone = np.random.RandomState(seed).uniform(-0.1, 0.1, 3)[xx // cw]
    k = 1 + tone + 0.16 * grain + 0.04 * fine
    k = np.where(frame, k * 0.8, k * (0.9 + 0.2 * bevel))
    gapline = ((lx < 2) | (lx > cw - 3))
    k = np.where(gapline, k * 0.45, k)
    h = np.where(inner, 0.45 + 0.25 * bevel, 0.7) - 0.3 * gapline
    return _clip(base[None, None, :] * k[..., None]), _clip(h + 0.03 * grain)


def cell_flagstone(name, seed):
    """Irregular flagstones: jittered Voronoi slabs, recessed grout, per-slab tone and hue, wear polish."""
    base = hex_rgb(HEX[name])
    id_, d1, d2 = voronoi(seed, 26)
    rs = np.random.RandomState(seed + 1)
    tone = rs.uniform(-0.18, 0.16, 26)[id_]
    hue = rs.uniform(-1, 1, 26)[id_]
    coarse = pnoise(seed + 2, 1.2)
    fine = pnoise(seed + 3, 0.5)
    wd = warp(d2 - d1, seed + 30, 2.0)
    grout = wd < 2.2
    bev = _clip(wd / 9.0)
    k = (1 + tone + 0.07 * coarse + 0.05 * fine) * (0.8 + 0.2 * bev)
    col = base[None, None, :] * k[..., None] + hue[..., None] * np.array([0.05, 0.01, -0.04])[None, None, :]
    col = np.where(grout[..., None], base[None, None, :] * 0.55, col)
    return _clip(col), _clip(np.where(grout, 0.0, 0.3 + 0.6 * bev ** 0.6) + 0.03 * fine)


def cell_weave(name, seed, stripe=True):
    """Plain-weave cloth: alternating over/under threads (3 px), thread noise, gold trim stripes (banners)."""
    base = hex_rgb(HEX[name])
    n = CORE
    t = 3
    yy, xx = np.mgrid[0:n, 0:n]
    over = ((xx // t) + (yy // t)) % 2 == 0
    lxp, lyp = (xx % t) / t, (yy % t) / t
    thread = np.where(over, 0.5 + 0.5 * np.sin(math.pi * lyp), 0.5 + 0.5 * np.sin(math.pi * lxp))
    fib = pnoise(seed, 0.5)
    slub = pnoise(seed + 1, 1.2, 1.0, 0.05)
    k = 0.82 + 0.16 * thread + 0.05 * fib + 0.05 * slub
    col = base[None, None, :] * k[..., None]
    if stripe:
        yf = yy / n
        band = ((yf > 0.06) & (yf < 0.10)) | ((yf > 0.90) & (yf < 0.94))
        col = np.where(band[..., None], hex_rgb("#C9A45A")[None, None, :] * k[..., None], col)
    return _clip(col), _clip(0.5 + 0.3 * thread + 0.05 * fib)


def cell_rug(name, seed):
    """Woven rug: diamond lattice in four wool colours over a plain weave."""
    n = CORE
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    u, v = xx / n, yy / n
    d = np.abs(((u * 4) % 1.0) - 0.5) + np.abs(((v * 4) % 1.0) - 0.5)       # diamond distance per 1/4 period
    pal = [hex_rgb("#8A3A2C"), hex_rgb("#C7A266"), hex_rgb("#2F3F6B"), hex_rgb("#E2D3B0")]
    idx = np.digitize(d, [0.12, 0.28, 0.40])
    col = np.zeros((n, n, 3))
    for i in range(4):
        col[idx == i] = pal[i]
    t = 3
    over = ((xx.astype(int) // t) + (yy.astype(int) // t)) % 2 == 0
    thread = np.where(over, 0.5 + 0.5 * np.sin(math.pi * ((yy % t) / t)), 0.5 + 0.5 * np.sin(math.pi * ((xx % t) / t)))
    fib = pnoise(seed, 0.5)
    k = 0.8 + 0.2 * thread + 0.06 * fib + 0.04 * pnoise(seed + 1, 1.4)
    return _clip(col * k[..., None]), _clip(0.5 + 0.3 * thread)


def cell_leather(name, seed):
    base = hex_rgb(HEX[name])
    id_, d1, d2 = voronoi(seed, 700)
    grain = _clip((d2 - d1) / 2.0)
    scuff = _clip((pnoise(seed + 1, 1.3) - 0.7) / 0.7)
    fine = pnoise(seed + 2, 0.5)
    k = 0.80 + 0.20 * grain + 0.05 * fine + 0.12 * scuff
    return _clip(base[None, None, :] * k[..., None]), _clip(0.4 + 0.4 * grain - 0.1 * scuff)


INTERIOR_BUILDERS = {
    "floor oak": lambda s: cell_floor("floor oak", s), "floor dark": lambda s: cell_floor("floor dark", s),
    "plaster warm": lambda s: cell_plaster("plaster warm", s), "plaster cool": lambda s: cell_plaster("plaster cool", s),
    "beam oak": lambda s: cell_beam("beam oak", s), "beam dark": lambda s: cell_beam("beam dark", s),
    "flagstone": lambda s: cell_flagstone("flagstone", s), "flagstone dark": lambda s: cell_flagstone("flagstone dark", s),
    "panelling": lambda s: cell_panelling("panelling", s), "ceiling planks": lambda s: cell_ceiling("ceiling planks", s),
    "fabric red": lambda s: cell_weave("fabric red", s), "fabric blue": lambda s: cell_weave("fabric blue", s),
    "fabric green": lambda s: cell_weave("fabric green", s), "rug weave": lambda s: cell_rug("rug weave", s),
    "leather": lambda s: cell_leather("leather", s), "soot iron": lambda s: cell_iron("soot iron", s),
}
INTERIOR_STRENGTH = {"floor oak": 2.0, "floor dark": 2.0, "plaster warm": 1.4, "plaster cool": 1.4, "beam oak": 2.2,
                     "beam dark": 2.2, "flagstone": 3.0, "flagstone dark": 3.0, "panelling": 2.5, "ceiling planks": 2.0,
                     "fabric red": 2.0, "fabric blue": 2.0, "fabric green": 2.0, "rug weave": 2.2, "leather": 1.8, "soot iron": 1.2}
INTERIOR_RVAR = {"floor oak": 0.12, "floor dark": 0.12, "flagstone": 0.12, "flagstone dark": 0.12, "leather": 0.12,
                 "soot iron": 0.16, "panelling": 0.1}


def build_interior_sheet():
    return _build(INTERIOR_CELLS, INTERIOR_BUILDERS, INTERIOR_STRENGTH, {"flagstone": 0.05, "flagstone dark": 0.05},
                  INTERIOR_RVAR, 5000)


def write_png(path, arr):
    """Minimal deterministic PNG writer (8-bit grey or RGB), no external dependency."""
    arr = np.ascontiguousarray(arr)
    h, w = arr.shape[:2]
    ctype = 0 if arr.ndim == 2 else 2
    raw = b"".join(b"\x00" + arr[y].tobytes() for y in range(h))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ctype, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_bytes(png)


def sheet_paths(name=SHEET_NAME):
    return {k: TEX_DIR / f"{name}-{k}.png" for k in ("albedo", "normal", "roughness")}


def write_sheet(interior=False):
    maps = build_interior_sheet() if interior else build_sheet()
    bad = check_gutters(maps)
    if bad:
        raise SystemExit(f"gutter != wrapped core in {bad}")
    paths = sheet_paths(INTERIOR_NAME if interior else SHEET_NAME)
    for k, p in paths.items():
        write_png(p, maps[k])
    return paths


# ------------------------------------------------------------------ Blender side
def _bpy():
    import bpy
    return bpy


def trim_material():
    """One shared material: albedo x vertex-colour AO -> Base Color, roughness map, normal map."""
    bpy = _bpy()
    m = bpy.data.materials.get(MATERIAL_NAME)
    if m is not None:
        return m
    paths = sheet_paths()
    for p in paths.values():
        if not p.exists():
            raise SystemExit(f"missing {p}; run: blender --background --python tools/gen/gv_trim.py -- --sheet")
    m = bpy.data.materials.new(MATERIAL_NAME)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    def img(kind, colorspace):
        node = nt.nodes.new("ShaderNodeTexImage")
        im = bpy.data.images.load(str(paths[kind]), check_existing=True)
        im.colorspace_settings.name = colorspace
        im.filepath = "//../textures/greenvale/" + paths[kind].name   # relative to assets/source/<id>.blend
        node.image = im
        node.interpolation = "Linear"
        node.extension = "CLIP"
        return node
    ta, tn, tr = img("albedo", "sRGB"), img("normal", "Non-Color"), img("roughness", "Non-Color")
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    nt.links.new(ta.outputs["Color"], mix.inputs["A"])
    nt.links.new(col.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    m["eldoria_trim_sheet"] = SHEET_NAME
    return m


def _fib_dirs(n):
    out = []
    for i in range(n):
        z = 1 - (i + 0.5) / n                     # cosine-ish weighting: more samples near the normal
        r = math.sqrt(max(0.0, 1 - z * z))
        a = i * 2.399963229728653
        out.append((r * math.cos(a), r * math.sin(a), z))
    return out


def process_objects(objs, asset_id, report):
    """Map every face of objs onto the sheet. objs share one world (AO occluders are all of them)."""
    import bmesh
    import bpy
    from mathutils import Matrix, Vector
    from mathutils.bvhtree import BVHTree

    K = 1.0 / STUD_M
    mat = trim_material()
    # 1. world-space bmeshes, cut, classify
    bms = []
    for o in objs:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        names = [s.material.name if s.material else "" for s in o.material_slots]
        cl0 = bm.faces.layers.int.new("cell")
        for f in bm.faces:
            nm = names[f.material_index] if f.material_index < len(names) else ""
            if nm not in CELL_OF:
                raise SystemExit(f"{asset_id}: material {nm!r} has no trim-sheet cell (add it to gv_trim.CELLS)")
            f[cl0] = CELL_OF[nm]
        bm.transform(o.matrix_world)
        _cut(bm)
        bms.append((o, bm))
    # 2. occluder BVH from all objects (world space, final geometry)
    tris, verts, idx = [], [], 0
    for _o, bm in bms:
        base = len(verts)
        verts += [v.co.copy() for v in bm.verts]
        bm.verts.index_update()
        for f in bm.faces:
            vs = [v.index + base for v in f.verts]
            for j in range(1, len(vs) - 1):
                tris.append((vs[0], vs[j], vs[j + 1]))
    bvh = BVHTree.FromPolygons(verts, tris, epsilon=1e-5)
    dirs = _fib_dirs(14)
    stats = {"faces": 0, "moss_switched": 0}
    for o, bm in bms:
        bm.normal_update()
        bm.faces.ensure_lookup_table()
        cl = bm.faces.layers.int["cell"]
        uv = bm.loops.layers.uv.verify()
        for f in bm.faces:
            cell = f[cl]
            n = f.normal
            c = f.calc_center_median()
            if "-rock-" in asset_id and CELLS[cell] in ("stone", "stone dark"):
                cell = CELLS.index("rock")          # boulders use natural rock, not ashlar masonry
            nm_cell = CELLS[cell]
            if nm_cell.startswith("stone") or nm_cell == "rock":
                # moss on upward faces and damp bases (seeded by face position, not face order)
                top = n.z > 0.72 and _hash(asset_id, c) % 100 < 45
                damp = abs(n.z) < 0.5 and c.z < 0.9 and _hash(asset_id, c, 7) % 100 < 22
                if top or damp:
                    cell = CELLS.index("moss")
                    stats["moss_switched"] += 1
            f[cl] = cell
            _assign_uv(f, uv, cell, n)
            stats["faces"] += 1
        _vertex_colors(o, bm, bvh, dirs)
        bm.transform(o.matrix_world.inverted())
        bm.to_mesh(o.data)
        bm.free()
        o.data.materials.clear()
        o.data.materials.append(mat)
        for p in o.data.polygons:
            p.material_index = 0
        o.data.update()
    report.update(stats)
    return stats


def _hash(asset_id, c, salt=0):
    return zlib.crc32(f"{asset_id}:{salt}:{c.x:.2f},{c.y:.2f},{c.z:.2f}".encode())


import os
CUT_FACTOR = float(os.environ.get('GV_CUTF', '1.5'))
DEBUG = bool(os.environ.get("GV_TRIM_DEBUG"))
MIN_CUT_WIDTH_M = 1.0     # faces thinner than this (beams, coping, rails) are stretched along their length, not cut


def _width(f):
    """Second largest bounding-box extent of a face: thin strips have a small value."""
    ext = sorted(max(v.co[a] for v in f.verts) - min(v.co[a] for v in f.verts) for a in range(3))
    return ext[1]


def _cut(bm):
    """Bisect faces that are longer than CUT_FACTOR periods (1.5) along an axis at the period planes."""
    import bmesh
    from mathutils import Vector
    half = CUT_FACTOR * PERIOD_M
    for axis in range(3):
        lo = min(v.co[axis] for v in bm.verts)
        hi = max(v.co[axis] for v in bm.verts)
        for k in range(math.floor(lo / PERIOD_M) + 1, math.ceil(hi / PERIOD_M)):
            pl = k * PERIOD_M
            sel = []
            for f in bm.faces:
                cs = [v.co[axis] for v in f.verts]
                mn, mx = min(cs), max(cs)
                if mn < pl - 1e-4 and mx > pl + 1e-4 and (mx - mn) > half and _width(f) > MIN_CUT_WIDTH_M:
                    sel.append(f)
            if not sel:
                continue
            if DEBUG:
                print('CUT axis', axis, 'plane', k, 'faces', len(sel), 'avg width', round(sum(_width(f) for f in sel)/len(sel),2))
            geom = []
            for f in sel:
                geom += [f] + list(f.edges) + list(f.verts)
            geom = list({id(g): g for g in geom}.values())
            no = Vector((0, 0, 0))
            no[axis] = 1
            bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=no * pl, plane_no=no)
    big = [f for f in bm.faces if len(f.verts) > 4]
    if big:
        bmesh.ops.triangulate(bm, faces=big)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)


def _assign_uv(f, uv, cell, n):
    from mathutils import Vector
    up = Vector((0, 0, 1))
    if abs(n.z) > 0.9:
        t = Vector((1, 0, 0))
    else:
        t = up.cross(n).normalized()
    bt = n.cross(t).normalized()
    K = 1.0 / PERIOD_M
    us = [(l.vert.co.dot(t)) * K for l in f.loops]
    vs = [(l.vert.co.dot(bt)) * K for l in f.loops]

    def fit(a):
        mn, mx = min(a), max(a)
        span = mx - mn
        if span > 1.0:
            s = 1.0 / span
            return [(x - mn) * s for x in a]
        d = -math.floor(mn + 1e-4)
        if mx + d > 1.0:
            d = 1.0 - mx
        return [x + d for x in a]
    us, vs = fit(us), fit(vs)
    col, row = cell % 4, cell // 4
    x0 = col * CELL + GUTTER
    y0 = row * CELL + GUTTER
    for l, u, v in zip(f.loops, us, vs):
        px = x0 + u * CORE
        py = y0 + (1.0 - v) * CORE
        l[uv].uv = (px / SHEET, 1.0 - py / SHEET)


def _vertex_colors(obj, bm, bvh, dirs):
    """Point-domain float colour 'Col': ambient occlusion x edge-wear/grime (multiplies the albedo)."""
    import math as m
    from mathutils import Vector
    maxd = 3.0
    layer = bm.verts.layers.float_color.get("Col") or bm.verts.layers.float_color.new("Col")
    for v in bm.verts:
        n = v.normal
        if n.length < 1e-6:
            n = Vector((0, 0, 1))
        org = v.co + n * 0.03
        # frame around n
        a = Vector((0, 0, 1)) if abs(n.z) < 0.9 else Vector((1, 0, 0))
        t = n.cross(a).normalized()
        b = n.cross(t)
        occ = 0.0
        for dx, dy, dz in dirs:
            d = (t * dx + b * dy + n * dz).normalized()
            hit = bvh.ray_cast(org, d, maxd)
            if hit[0] is not None:
                occ += 1.0 - hit[3] / maxd
        ao = 1.0 - 0.8 * (occ / len(dirs))
        convex = False
        for e in v.link_edges:
            if len(e.link_faces) == 2 and e.calc_face_angle_signed(0.0) > 0.35:
                convex = True
                break
        low = min(1.0, max(0.0, v.co.z / 2.5))
        grime = 0.80 + 0.20 * low
        wear = 1.0 if convex else 0.0
        val = ao * (grime + (1.0 - grime) * wear * 0.85)
        val = max(0.25, min(1.0, val))
        v[layer] = (val, val * 0.99, val * 0.96, 1.0)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for flag, interior in (("--sheet", False), ("--interior", True)):
        if flag in argv:
            for k, p in write_sheet(interior).items():
                print("wrote", p, p.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
