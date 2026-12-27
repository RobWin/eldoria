"""Shared building blocks of the chunky hand-traced swords orc_slab_v2, goblin_rusty_v2, goblin_scrap_v2 and
undead_grave_v2 (Blender's bundled Python only; the leading underscore keeps the driver from treating it as a sword).

Trace units here are MILLIMETRES about the grip origin (u right, v up as seen from the front, x thickness), so that a
CONFIG with V_END = ymin * 1000 and V_TIP = ytip * 1000 maps one unit to exactly 1 mm.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402


def hn(a, b, seed=0.0):
    """Deterministic pseudo noise 0..1 (cell-wise blotches)."""
    s = math.sin(a * 12.9898 + b * 78.233 + seed * 37.719) * 43758.5453
    return s - math.floor(s)


def clamp(t):
    return min(max(t, 0.0), 1.0)


def painter(metal, tones, v0, v1, grad=0.16, noise=0.08, seed=0.0, rust=None, patch=None):
    """Colour function (ci, f, v, u, si) -> sRGB for blade(): tone per column + gradient along v + blotch noise on a
    metal ramp; optional rust = (colour, strength, threshold) and patch(ci, f, v, u, si, col) -> col."""
    def fn(ci, f, v, u, si):
        t = tones[ci] + grad * (v - v0) / (v1 - v0) + noise * (hn(ci, si, seed) - 0.5) * 2
        col = ramp(metal, clamp(t))
        if rust:
            rc, k, thr = rust
            r = hn(ci + 3.0, si * 1.7, seed + 1.0)
            if r > thr:
                col = mix(col, rgb(rc), clamp(k * (0.35 + 0.65 * (r - thr) / (1 - thr))))
        if patch:
            col = patch(ci, f, v, u, si, col)
        return col
    return fn


def blade(p, stations, cols, paint, tip, name="blade", fixed=None):
    """stations = [(v, uL, uR, h)] bottom to top; cols = [(f, hk)] across from left to right (f 0..1 of the width,
    hk thickness factor of h); tip = (u, v, colour). fixed = (uL, uR): the inner columns use these constants, only
    the two outer columns follow the station edges (barbs without bending the fuller). Closed pillow solid with a fan to the tip apex."""
    faces, sides = [], {}
    for side in (1, -1):
        rows = []
        for si, (v, ul, ur, h) in enumerate(stations):
            row = []
            for ci, (f, hk) in enumerate(cols):
                u = ul + f * (ur - ul) if fixed is None or ci in (0, len(cols) - 1) else fixed[0] + f * (fixed[1] - fixed[0])
                row.append(p.v(u, v, side * h * hk, paint(ci, f, v, u, si), f"{name}.{ci}@{si}"))
            rows.append(row)
        sides[side] = rows
        faces += p.grid(rows)
    front, back = sides[1], sides[-1]
    for i in (0, -1):
        faces += p.grid([[r[i] for r in front], [r[i] for r in back]])
    loop = front[-1] + back[-1][::-1]
    faces += p.fan(loop, p.v(tip[0], tip[1], 0, tip[2], f"{name}.tip"))
    faces.append(p.f(*(front[0] + back[0][::-1])))
    p.finish(faces)


def slab(p, stations, xs, colour, name):
    """Pillow solid: stations = columns of (u, v) points, xs[i][k] half thickness, colour(i, k) -> sRGB."""
    sides, faces = {}, []
    for side in (1, -1):
        cols = [[p.v(u, v, side * xs[i][k], colour(i, k), f"{name}.{i}.{k}") for k, (u, v) in enumerate(col)]
                for i, col in enumerate(stations)]
        sides[side] = cols
        faces += p.grid(cols)
    a, b = sides[1], sides[-1]
    for k in (0, -1):
        faces += p.grid([[c[k] for c in a], [c[k] for c in b]])
    for i in (0, -1):
        faces += p.grid([a[i], b[i]])
    p.finish(faces)


def arm(p, sign, rows, xs, tones, metal, name, shift=0.0):
    """One guard arm. rows = [(u, v_top, v_bottom, hscale)] from the centre outwards, section of len(xs) points from
    the top to the bottom at even fractions; tones = tone per section point (top lit, underside dark)."""
    n = len(xs)
    stations = [[(sign * u, vt + (vb - vt) * k / (n - 1)) for k in range(n)] for u, vt, vb, _ in rows]
    xx = [[x * hs for x in xs] for *_, hs in rows]
    slab(p, stations, xx,
         lambda i, k: ramp(metal, clamp(tones[k] + shift - 0.05 * i / len(rows) + 0.06 * (hn(i, k, sign) - .5))), name)


def pyramid(p, c, hw, hh, x0, x1, base_col, apex_col, name, sides=(1, -1)):
    """Rhombus pyramid (rivet, gem, stud) standing on the faces x = +/- x0 with its apex at x1; base ring sits in
    the host surface so it touches it."""
    faces = []
    for side in sides:
        ring = []
        for k in range(4):
            a = math.pi / 2 * k
            ring.append(p.v(c[0] + hw * math.cos(a), c[1] + hh * math.sin(a), side * x0,
                            mix(base_col, apex_col, 0.0 if k < 2 else 0.12), f"{name}.{side}.{k}"))
        faces += p.fan(ring, p.v(c[0], c[1], side * x1, apex_col, f"{name}.{side}.apex"))
        faces.append(p.f(*ring))
    p.finish(faces)
