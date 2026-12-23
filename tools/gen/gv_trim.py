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


def _build(cells, builders, strength, micro, rvar, seed0, rough_off=0.14):
    alb = np.zeros((SHEET, SHEET, 3))
    rough = np.zeros((SHEET, SHEET))
    nrm = np.zeros((SHEET, SHEET, 3))
    for i, name in enumerate(cells):
        sd = seed0 + 37 * i
        a, h = builders[name](sd)
        h = _clip(h + micro.get(name, 0.02) * pnoise(sd + 500, 0.7))
        rn = pnoise(sd + 501, 0.9)
        lum = a.mean(-1)
        r = _clip(ROUGH[name] - rough_off + 0.22 * (0.5 - h) + rvar.get(name, 0.06) * rn + 0.16 * (0.5 - lum))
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


# ------------------------------------------------------------------ stone sheet (separate, greenvale-stone-trim)
# Second exterior sheet, same 1024 / 4x4 / 240+8 layout and the same 16 stud period as the trim sheet. Roblox caps PBR
# maps at 1024, so more masonry variants need their own sheet (and a second material on the mesh). Cell indices of the
# first sheet are untouched. Names here are palette-material names ("Greenvale | <name>") used by the generators.
STONE_NAME = "greenvale-stone-trim"
STONE_CELLS = ["ashlar large", "rubble small", "mossy stone", "castle dark", "limestone", "plinth", "brick", "ruin cracked",
               "slate", "cobble", "sandstone", "dressed", "brick dark", "tile aged", "rubble ruin", "stone soot"]
STONE_CELL_OF = {f"Greenvale | {n}": i for i, n in enumerate(STONE_CELLS)}
HEX.update({"ashlar large": "#A39E92", "rubble small": "#908B7E", "mossy stone": "#8A9170", "castle dark": "#585A62",
            "limestone": "#CFC6AE", "plinth": "#7D786C", "brick": "#9A4A33", "ruin cracked": "#8C887C",
            "slate": "#4F5660", "cobble": "#8E8A80", "sandstone": "#B08A5E", "dressed": "#B7B2A4",
            "brick dark": "#6A3A2E", "tile aged": "#8E4A34", "rubble ruin": "#7A7A70", "stone soot": "#4A4744"})
ROUGH.update({"ashlar large": 0.86, "rubble small": 0.9, "mossy stone": 0.92, "castle dark": 0.84, "limestone": 0.8,
              "plinth": 0.93, "brick": 0.85, "ruin cracked": 0.92, "slate": 0.6, "cobble": 0.82, "sandstone": 0.9,
              "dressed": 0.7, "brick dark": 0.8, "tile aged": 0.82, "rubble ruin": 0.93, "stone soot": 0.9})
MOSS_COL = hex_rgb("#5F7F32")


def _courses(rng, rows_h, widths, tone, hue, mortar, bevel_w, base, warm, mortar_col):
    """Running-bond masonry with per-course heights: returns albedo, height, edge distance (px) and the mortar mask."""
    n = CORE
    alb = np.zeros((n, n, 3))
    h = np.zeros((n, n))
    edgemap = np.zeros((n, n))
    y0 = 0
    for rh in rows_h:
        ws, pos = [], 0
        while pos < n:
            w = int(rng.choice(widths))
            if n - pos - w < min(widths) * 0.6:
                w = n - pos
            ws.append(w)
            pos += w
        ra = np.zeros((rh, n, 3))
        rhh = np.zeros((rh, n))
        re = np.zeros((rh, n))
        x0 = 0
        for w in ws:
            t = rng.uniform(-tone, tone * 0.9)
            hu = rng.uniform(-1.0, 1.0)
            xs = np.arange(w)[None, :]
            ys = np.arange(rh)[:, None]
            edge = np.minimum(np.minimum(xs, w - 1 - xs), np.minimum(ys, rh - 1 - ys)).astype(float)
            mort = edge < mortar
            bev = _clip(edge / bevel_w)
            lit = 1.0 + 0.14 * _clip(1.0 - ys / (rh * 0.5)) - 0.09 * _clip((ys / rh - 0.6) / 0.4)
            tint = base[None, None, :] * (1 + t) + hu * warm[None, None, :] * (1 + t)
            col = tint * (lit * (0.76 + 0.24 * bev))[..., None]
            col = np.where(mort[..., None], mortar_col[None, None, :], col)
            ra[:, x0:x0 + w] = np.broadcast_to(col, (rh, w, 3))
            rhh[:, x0:x0 + w] = np.where(mort, 0.0, bev ** 0.6)
            re[:, x0:x0 + w] = edge
            x0 += w
        sh = int(rng.randint(0, n))
        alb[y0:y0 + rh] = np.roll(ra, sh, axis=1)
        h[y0:y0 + rh] = np.roll(rhh, sh, axis=1)
        edgemap[y0:y0 + rh] = np.roll(re, sh, axis=1)
        y0 += rh
    return alb, h, edgemap


def _weather(alb, h, edgemap, seed, p):
    """Shared weathering passes for masonry cells: strata, cracks, chips, pits, lichen, moss, soot, damp streaks."""
    n = CORE
    yy = np.arange(n)[:, None].repeat(n, 1) / n
    coarse, spec = pnoise(seed + 2, 1.3), pnoise(seed + 1, 0.9)
    k = 1 + p.get("var", 0.09) * coarse + p.get("spec", 0.06) * spec
    if p.get("strata"):
        k = k + p["strata"] * pnoise(seed + 3, 1.5, 1.0, 0.12)
    alb = alb * k[..., None]
    if p.get("crack"):
        ridge = np.abs(warp(pnoise(seed + 9, 1.9), seed + 20, 10.0))
        crack = np.exp(-(ridge / p.get("crack_w", 0.05)) ** 2)
        alb = alb * (1 - p["crack"] * crack)[..., None]
        h = h - 0.4 * crack
    if p.get("chip"):
        chip = (warp(pnoise(seed + 5, 0.9), seed + 40, 5.0) > p["chip"]) & (edgemap < 7) & (edgemap >= 2)
        alb = np.where(chip[..., None], alb * 0.7, alb)
        h = np.where(chip, h - 0.22, h)
    if p.get("pits"):
        pit = pnoise(seed + 6, 0.35) > p["pits"]
        alb = np.where(pit[..., None], alb * 0.7, alb)
        h = np.where(pit, h - 0.12, h)
    if p.get("lichen"):
        li = _clip((warp(pnoise(seed + 4, 1.0), seed + 52, 6.0) - p.get("lichen_thr", 1.1)) / 0.5)
        alb = alb * (1 - 0.5 * li[..., None]) + hex_rgb(p.get("lichen_col", "#A7B070"))[None, None, :] * (0.5 * li[..., None])
    if p.get("moss"):
        grav = 0.5 + 0.5 * np.cos(2 * math.pi * yy)          # periodic: strongest at the period seam
        mm = _clip((warp(pnoise(seed + 8, 1.0), seed + 60, 8.0) + p.get("moss_bias", 0.0) + 0.8 * grav - p.get("moss_thr", 0.9)) / 0.5)
        mm = np.maximum(mm, 0.65 * (edgemap < 2.5) * (mm > 0.15))   # moss collects in the joints
        mcol = MOSS_COL[None, None, :] * (0.85 + 0.25 * pnoise(seed + 10, 0.6))[..., None]
        alb = alb * (1 - p["moss"] * mm[..., None]) + mcol * (p["moss"] * mm[..., None])
        h = h + 0.12 * p["moss"] * mm
    if p.get("soot"):
        so = _clip(warp(pnoise(seed + 7, 1.6, 0.4, 1.0), seed + 50, 6.0) * 0.6 + 0.3 + 0.35 * np.cos(2 * math.pi * yy))
        alb = alb * (1 - p["soot"] * so)[..., None]
    if p.get("streak"):
        st_ = _clip(warp(pnoise(seed + 12, 1.8, 0.45, 1.0), seed + 54, 6.0) - 0.4)
        alb = alb * (1 - p["streak"] * st_)[..., None]
    h = h * 0.8 + 0.03 * spec + 0.2
    return _clip(alb), _clip(h)


# per-cell parameters: course heights (sum 240), block widths, tone/hue spread, joint width, bevel, base shift, mortar, weathering
MASONRY = {
    "ashlar large": dict(rows=[48, 36, 48, 36, 36, 36], widths=[60, 80, 100, 120], tone=0.14, mortar=2.0, bevel=7.0, mm=0.48,
                         var=0.07, chip=1.1, pits=2.0, streak=0.12, lichen=0.4, lichen_thr=1.3),
    "limestone": dict(rows=[40] * 6, widths=[60, 80, 120], tone=0.06, mortar=1.5, bevel=5.0, mm=0.82, var=0.05, strata=0.05,
                      pits=2.1, streak=0.1, chip=1.3),
    "castle dark": dict(rows=[30] * 8, widths=[40, 50, 60, 80], tone=0.20, mortar=2.5, bevel=6.0, mm=0.28, hue=-1.0,
                        chip=0.95, pits=1.8, streak=0.2, lichen=0.3, lichen_thr=1.35, lichen_col="#7E8F73"),
    "plinth": dict(rows=[60, 60, 60, 60], widths=[70, 90, 120], tone=0.16, mortar=3.2, bevel=11.0, mm=0.42, var=0.1, spec=0.1,
                   pits=1.3, chip=0.9, moss=0.5, moss_thr=1.0),
    "dressed": dict(rows=[24] * 10, widths=[36, 48, 60], tone=0.05, mortar=1.2, bevel=3.0, mm=0.7, var=0.04, spec=0.04,
                    chip=1.5, streak=0.07),
    "sandstone": dict(rows=[30] * 8, widths=[40, 60, 80], tone=0.12, mortar=2.0, bevel=5.0, mm=0.6, var=0.07, strata=0.09,
                      pits=1.2, chip=1.0, streak=0.1),
    "ruin cracked": dict(rows=[40] * 6, widths=[50, 70, 90], tone=0.2, mortar=3.5, bevel=6.0, mm=0.22, var=0.1, crack=0.55,
                         crack_w=0.06, chip=0.7, pits=1.2, lichen=0.55, lichen_thr=0.9, lichen_col="#B4AE62", streak=0.15),
    "mossy stone": dict(rows=[40, 30, 40, 30, 50, 50], widths=[50, 70, 90], tone=0.16, mortar=2.5, bevel=6.0, mm=0.4,
                        var=0.08, chip=1.0, moss=0.85, moss_thr=0.55, moss_bias=0.25, streak=0.1),
    "stone soot": dict(rows=[30] * 8, widths=[40, 60, 80], tone=0.1, mortar=2.0, bevel=5.0, mm=0.5, soot=0.55, chip=1.1,
                       pits=1.9, streak=0.2),
}


def cell_masonry(name, seed):
    p = MASONRY[name]
    base = hex_rgb(HEX[name])
    rng = np.random.RandomState(seed)
    warm = np.array([0.045, 0.012, -0.04]) * p.get("hue", 1.0)
    mortar_col = base * p["mm"] + np.array([0.05, 0.04, 0.02])
    alb, h, edge = _courses(rng, p["rows"], p["widths"], p["tone"], 1.0, p["mortar"], p["bevel"], base, warm, mortar_col)
    return _weather(alb, h, edge, seed, p)


def cell_fieldstone(name, seed):
    """Irregular fieldstone/cobble in mortar: warped Voronoi stones, per-stone tone/hue and slope, sandy joints."""
    cfg = {"rubble small": dict(cnt=120, tone=0.2, mort=2.4, rnd=7.0, moss=0.0, mortcol="#7A6F5A", w=3.0),
           "rubble ruin": dict(cnt=60, tone=0.22, mort=3.0, rnd=9.0, moss=0.7, mortcol="#4E4A3E", w=4.0),
           "cobble": dict(cnt=75, tone=0.13, mort=2.2, rnd=6.0, moss=0.0, mortcol="#4B4034", w=3.0)}[name]
    base = hex_rgb(HEX[name])
    n = CORE
    id_, d1, d2 = voronoi(seed, cfg["cnt"])
    rs = np.random.RandomState(seed + 1)
    tone = rs.uniform(-cfg["tone"], cfg["tone"], cfg["cnt"])[id_]
    hue = rs.uniform(-1, 1, cfg["cnt"])[id_]
    slope = rs.uniform(-1, 1, (cfg["cnt"], 2))
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    d = _clip((d2 - d1) / (cfg["rnd"]))
    d = warp(d, seed + 30, cfg["w"])
    mort = warp(((d2 - d1) < cfg["mort"]).astype(float), seed + 32, cfg["w"]) > 0.5
    coarse, spec = pnoise(seed + 2, 1.2), pnoise(seed + 3, 0.7)
    warm = np.array([0.04, 0.012, -0.03])
    col = base[None, None, :] * (1 + tone)[..., None] + hue[..., None] * warm[None, None, :]
    col = col * (0.72 + 0.28 * d ** 0.6)[..., None] * (1 + 0.07 * coarse + 0.06 * spec)[..., None]
    mcol = hex_rgb(cfg["mortcol"]) * (1 + 0.1 * spec)[..., None]
    col = np.where(mort[..., None], mcol, col)
    if cfg["moss"]:
        grav = 0.5 + 0.5 * np.cos(2 * math.pi * yy / n)
        mm = _clip((warp(pnoise(seed + 8, 1.0), seed + 60, 8.0) + 0.8 * grav - 0.5) / 0.5)
        mm = np.maximum(mm, 0.6 * mort)
        col = col * (1 - cfg["moss"] * mm[..., None]) + MOSS_COL[None, None, :] * (cfg["moss"] * mm[..., None])
    h = np.where(mort, 0.0, d ** 0.55) * 0.8 + 0.2 + 0.03 * spec
    pits = pnoise(seed + 6, 0.35) > 1.8
    col = np.where(pits[..., None], col * 0.75, col)
    return _clip(col), _clip(h)


def cell_brick(name, seed):
    """Stretcher-bond brick (stylised: 10 px courses = about 19 cm, so the brick is chunky at 15 px/stud):
    per-brick tone/hue, rare overburnt clinker, light lime mortar, chipped corners, salt streaks."""
    dark = name == "brick dark"
    base = hex_rgb(HEX[name])
    n = CORE
    rng = np.random.RandomState(seed)
    rows, per = 24, 10
    rh, bw = n // rows, n // per
    yy, xx = np.mgrid[0:n, 0:n]
    row = yy // rh
    ly = (yy % rh).astype(float)
    xs = (xx + (row % 2) * (bw // 2)) % n
    ci = xs // bw
    lx = (xs % bw).astype(float)
    tone = rng.uniform(-0.13, 0.12, (rows, per))[row, ci]
    hue = rng.uniform(-1, 1, (rows, per))[row, ci]
    clinker = (rng.uniform(0, 1, (rows, per)) < 0.07)[row, ci]
    edge = np.minimum(np.minimum(lx, bw - 1 - lx), np.minimum(ly, rh - 1 - ly))
    mort = edge < 1.5
    spec = pnoise(seed + 1, 0.8)
    coarse = pnoise(seed + 2, 1.2)
    col = base[None, None, :] * (1 + tone + 0.07 * spec + 0.05 * coarse)[..., None] + hue[..., None] * np.array([0.07, 0.0, -0.03])[None, None, :]
    col = np.where(clinker[..., None], col * np.array([0.55, 0.55, 0.65])[None, None, :], col)
    col = col * (0.82 + 0.18 * _clip(edge / 3.0))[..., None]
    chip = (warp(pnoise(seed + 5, 0.9), seed + 40, 3.0) > 1.15) & (edge < 3.5) & ~mort
    col = np.where(chip[..., None], col * 0.7, col)
    streak = _clip(warp(pnoise(seed + 7, 1.8, 0.45, 1.0), seed + 50, 6.0) - 0.5)
    salt = hex_rgb("#C9C2B0")
    col = col * (1 - 0.28 * streak)[..., None] + salt[None, None, :] * (0.28 * streak * (0.2 if dark else 0.3))[..., None]
    mcol = hex_rgb("#A39B88" if not dark else "#7C7566") * (1 + 0.1 * spec)[..., None]
    col = np.where(mort[..., None], mcol, col)
    h = np.where(mort, 0.0, _clip(edge / 3.0) ** 0.6) * 0.8 + 0.2 + 0.04 * spec - np.where(chip, 0.2, 0.0)
    return _clip(col), _clip(h)


def cell_slate(name, seed):
    """Slate shingles: straight-cut overlapping courses, blue-grey per-slate tone and sheen streaks, dark gap under
    each course, pale lichen specks."""
    base = hex_rgb(HEX[name])
    n = CORE
    rng = np.random.RandomState(seed)
    rows, per = 16, 10
    rh, sw = n // rows, n // per
    yy, xx = np.mgrid[0:n, 0:n]
    row = yy // rh
    ly = (yy % rh).astype(float)
    xs = (xx + (row % 2) * (sw // 2)) % n
    ci = xs // sw
    lx = (xs % sw).astype(float)
    tone = rng.uniform(-0.12, 0.10, (rows, per))[row, ci]
    hue = rng.uniform(-1, 1, (rows, per))[row, ci]
    sheen = pnoise(seed + 1, 1.2, 0.15, 1.0)
    fine = pnoise(seed + 2, 0.7)
    gap = (ly >= rh - 2.0) | (lx < 1.0)
    body = 0.84 + 0.2 * (ly / rh)
    col = base[None, None, :] * ((body + tone + 0.05 * sheen + 0.04 * fine))[..., None] + hue[..., None] * np.array([-0.02, 0.0, 0.03])[None, None, :]
    col = np.where(gap[..., None], col * 0.45, col)
    li = (pnoise(seed + 3, 0.5) > 1.7)
    col = np.where(li[..., None], col * 0.6 + hex_rgb("#A9B58A")[None, None, :] * 0.4, col)
    h = np.where(gap, 0.0, 0.45 + 0.45 * (ly / rh)) + 0.03 * fine
    return _clip(col), _clip(h)


def cell_tile_aged(name, seed):
    """Weathered clay tile: the roof-tile pattern with a dull, sun-bleached tone and moss gathering in the laps."""
    alb, h = cell_tiles(name, seed)
    n = CORE
    yy = np.arange(n)[:, None].repeat(n, 1) / n
    mm = _clip((warp(pnoise(seed + 8, 1.0), seed + 60, 8.0) + 0.8 * (0.5 + 0.5 * np.cos(2 * math.pi * yy)) - 0.7) / 0.5)
    alb = alb * (1 - 0.7 * mm[..., None]) + MOSS_COL[None, None, :] * (0.7 * mm[..., None])
    bleach = _clip(0.5 + 0.4 * pnoise(seed + 9, 1.4))
    alb = alb * (1 - 0.18 * bleach[..., None]) + hex_rgb("#B79C86")[None, None, :] * (0.18 * bleach[..., None])
    return _clip(alb), _clip(h + 0.06 * mm)


STONE_BUILDERS = {n: (lambda s, n=n: cell_masonry(n, s)) for n in MASONRY}
STONE_BUILDERS.update({n: (lambda s, n=n: cell_fieldstone(n, s)) for n in ("rubble small", "rubble ruin", "cobble")})
STONE_BUILDERS.update({"brick": lambda s: cell_brick("brick", s), "brick dark": lambda s: cell_brick("brick dark", s),
                       "slate": lambda s: cell_slate("slate", s), "tile aged": lambda s: cell_tile_aged("tile aged", s)})
STONE_STRENGTH = {"ashlar large": 3.0, "rubble small": 3.0, "mossy stone": 2.8, "castle dark": 3.0, "limestone": 2.4,
                  "plinth": 3.2, "brick": 2.8, "ruin cracked": 3.2, "slate": 2.4, "cobble": 3.0, "sandstone": 2.8,
                  "dressed": 2.0, "brick dark": 2.8, "tile aged": 2.8, "rubble ruin": 3.2, "stone soot": 3.0}
STONE_MICRO = {n: 0.05 for n in STONE_CELLS}
STONE_RVAR = {n: 0.12 for n in STONE_CELLS}
STONE_RVAR.update({"slate": 0.14, "dressed": 0.08, "mossy stone": 0.14})


def build_stone_sheet():
    # rough_off 0.22 (first sheet and interior keep 0.14, their uploaded images must not change): fewer pixels clipped at 255
    return _build(STONE_CELLS, STONE_BUILDERS, STONE_STRENGTH, STONE_MICRO, STONE_RVAR, 7000, rough_off=0.22)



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


def write_sheet(interior=False, stone=False):
    maps = build_interior_sheet() if interior else build_stone_sheet() if stone else build_sheet()
    bad = check_gutters(maps)
    if bad:
        raise SystemExit(f"gutter != wrapped core in {bad}")
    paths = sheet_paths(INTERIOR_NAME if interior else STONE_NAME if stone else SHEET_NAME)
    for k, p in paths.items():
        write_png(p, maps[k])
    return paths


# ------------------------------------------------------------------ Blender side
def _bpy():
    import bpy
    return bpy


STONE_MATERIAL_NAME = "Greenvale | stone sheet"


def trim_material(stone=False):
    """One shared material per sheet: albedo x vertex-colour AO -> Base Color, roughness map, normal map."""
    bpy = _bpy()
    mname = STONE_MATERIAL_NAME if stone else MATERIAL_NAME
    m = bpy.data.materials.get(mname)
    if m is not None:
        return m
    paths = sheet_paths(STONE_NAME if stone else SHEET_NAME)
    for p in paths.values():
        if not p.exists():
            raise SystemExit(f"missing {p}; run: blender --background --python tools/gen/gv_trim.py -- --sheet | --stone")
    m = bpy.data.materials.new(mname)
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
    m["eldoria_trim_sheet"] = STONE_NAME if stone else SHEET_NAME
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
    mat0 = trim_material()
    mat1 = None
    # 1. world-space bmeshes, cut, classify
    bms = []
    for o in objs:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        names = [s.material.name if s.material else "" for s in o.material_slots]
        cl0 = bm.faces.layers.int.new("cell")
        sh0 = bm.faces.layers.int.new("sheet")
        for f in bm.faces:
            nm = names[f.material_index] if f.material_index < len(names) else ""
            if nm in CELL_OF:
                f[cl0], f[sh0] = CELL_OF[nm], 0
            elif nm in STONE_CELL_OF:
                f[cl0], f[sh0] = STONE_CELL_OF[nm], 1
            else:
                raise SystemExit(f"{asset_id}: material {nm!r} has no trim-sheet cell (add it to gv_trim.CELLS or STONE_CELLS)")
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
    stats = {"faces": 0, "moss_switched": 0, "stone_sheet_faces": 0}
    for o, bm in bms:
        bm.normal_update()
        bm.faces.ensure_lookup_table()
        cl = bm.faces.layers.int["cell"]
        shl = bm.faces.layers.int["sheet"]
        uv = bm.loops.layers.uv.verify()
        for f in bm.faces:
            cell = f[cl]
            n = f.normal
            c = f.calc_center_median()
            if f[shl] == 1:
                stats["stone_sheet_faces"] += 1
                # masonry on the stone sheet also gets moss on upward faces / damp bases (switches to the first sheet's moss)
                if STONE_CELLS[cell] in MOSS_SWITCH:
                    top = n.z > 0.72 and _hash(asset_id, c, 3) % 100 < 30
                    damp = abs(n.z) < 0.5 and c.z < 0.9 and _hash(asset_id, c, 9) % 100 < 15
                    if top or damp:
                        f[cl], f[shl] = CELLS.index("moss"), 0
                        stats["moss_switched"] += 1
                        _assign_uv(f, uv, f[cl], n)
                        continue
                _assign_uv(f, uv, cell, n)
                stats["faces"] += 1
                continue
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
            axis = BARK_AXIS.get(asset_id)
            if axis and nm_cell == "oak dark" and abs(n.dot(Vector(axis))) < 0.7:
                _assign_bark_uv(f, uv, cell, n, axis)
            else:
                _assign_uv(f, uv, cell, n)
            stats["faces"] += 1
        _vertex_colors(o, bm, bvh, dirs)
        bm.transform(o.matrix_world.inverted())
        has1 = any(f[shl] == 1 for f in bm.faces)
        has0 = any(f[shl] == 0 for f in bm.faces)
        if has1 and mat1 is None:
            mat1 = trim_material(stone=True)
        sheet_of = [f[shl] for f in bm.faces]
        bm.to_mesh(o.data)
        bm.free()
        # slot 0 = first sheet, slot 1 = stone sheet (split into a sibling object by split_by_sheet, after QA)
        o.data.materials.clear()
        if has0:
            o.data.materials.append(mat0)
        if has1:
            o.data.materials.append(mat1)
        for p, sh in zip(o.data.polygons, sheet_of):
            p.material_index = sh if has0 else 0
        o.data.update()
    report.update(stats)
    return stats


def split_by_sheet(objs):
    """One material per mesh (convention rules 5/8, Studio import step 3): objects that carry both sheets get their
    stone-sheet faces moved into a sibling object with the same pivot, transform, parent, collections and custom
    properties (name suffix ' | stone'). Runs after QA, because the split boundary is an open edge by construction.
    Returns the number of split objects."""
    import bmesh
    import bpy
    n = 0
    for o in list(objs):
        if len(o.data.materials) < 2 or o.data.materials[1].name != STONE_MATERIAL_NAME:
            continue
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bm2 = bm.copy()
        bmesh.ops.delete(bm2, geom=[f for f in bm2.faces if f.material_index == 0], context="FACES")
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index == 1], context="FACES")
        me2 = bpy.data.meshes.new(o.data.name + " | stone")
        bm2.to_mesh(me2)
        bm2.free()
        bm.to_mesh(o.data)
        bm.free()
        mat0, mat1 = o.data.materials[0], o.data.materials[1]
        o.data.materials.clear()
        o.data.materials.append(mat0)
        for p in o.data.polygons:
            p.material_index = 0
        me2.materials.append(mat1)
        sib = bpy.data.objects.new(o.name + " | stone", me2)
        sib.parent = o.parent
        sib.matrix_parent_inverse = o.matrix_parent_inverse.copy()
        sib.rotation_mode = o.rotation_mode
        sib.location, sib.rotation_euler, sib.scale = o.location.copy(), o.rotation_euler.copy(), o.scale.copy()
        for k in o.keys():
            sib[k] = o[k]
        for coll in o.users_collection:
            coll.objects.link(sib)
        o.data.update()
        me2.update()
        n += 1
    return n


MOSS_SWITCH = {"ashlar large", "rubble small", "castle dark", "limestone", "plinth", "sandstone", "dressed",
               "ruin cracked", "rubble ruin", "stone soot"}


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


# assets whose 'oak dark' side faces are bark: grain (v) follows the trunk axis and u stays inside one plank of the
# timber cell, so its plank seams never appear as rings or stripes on the trunk.
BARK_AXIS = {"env-greenvale-stump": (0.0, 0.0, 1.0), "env-greenvale-log": (1.0, 0.0, 0.0)}
PLANK_PX = CORE // 8


def _assign_bark_uv(f, uv, cell, n, axis):
    from mathutils import Vector
    ax = Vector(axis)
    c = f.calc_center_median()
    if ax.z > 0.5 and math.hypot(c.x, c.y) > 0.6:
        ax = Vector((c.x, c.y, 0.0)).normalized()      # stump root flares: grain runs outwards
    t = ax.cross(n)
    t = t.normalized() if t.length > 1e-4 else n.orthogonal().normalized()
    K = 1.0 / PERIOD_M
    us = [l.vert.co.dot(t) * K * CORE for l in f.loops]
    vs = [l.vert.co.dot(ax) * K for l in f.loops]
    lo, span = min(us), max(us) - min(us)
    room = PLANK_PX - 8
    k = min(1.0, room / span) if span > 0 else 1.0
    h = int(abs(c.x * 71.0 + c.y * 37.0 + c.z * 53.0) * 10.0)
    start = (h % 8) * PLANK_PX + 4 + (room - span * k) / 2
    mn, mx = min(vs), max(vs)
    s_v = 1.0 / (mx - mn) if mx - mn > 1.0 else 1.0
    col, row = cell % 4, cell // 4
    for l, u, v in zip(f.loops, us, vs):
        px = col * CELL + GUTTER + start + (u - lo) * k
        py = row * CELL + GUTTER + (1.0 - (v - mn) * s_v) * CORE if s_v != 1.0 else row * CELL + GUTTER + (1.0 - (v - mn)) * CORE
        l[uv].uv = (px / SHEET, 1.0 - py / SHEET)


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
    for flag, interior, stone in (("--sheet", False, False), ("--interior", True, False), ("--stone", False, True)):
        if flag in argv:
            for k, p in write_sheet(interior, stone).items():
                print("wrote", p, p.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
