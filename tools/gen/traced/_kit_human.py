"""Shared helpers of the traced human swords arming v2 and bastard v2 (not a sword module: the driver skips `_` files).

Pure geometry/paint helpers on top of traced_lib.Painter; every sword module owns its own tables.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import traced_lib as T  # noqa: E402
from traced_lib import gem_colour, gold, mix, ramp, rgb  # noqa: E402

GRIP_ANG = [(-1.0, "#C89560"), (-0.7, "#B27C48"), (-0.3, "#9A6636"), (0.0, "#86552C"), (0.4, "#6E421F"),
            (0.8, "#53301A"), (1.0, "#3E2412")]
GROOVE = "#2A180C"
TEAL = [(0.0, "#06343C"), (0.3, "#12707E"), (0.5, "#2AA6B4"), (0.7, "#62D2DC"), (0.86, "#A8F0F2"), (1.0, "#EAFFFF")]
RED = [(0.0, "#4A0A10"), (0.3, "#8E1620"), (0.5, "#D02A34"), (0.7, "#F0606A"), (0.86, "#FFA8AA"), (1.0, "#FFF0F0")]


def slab(p, stations, xs, colour, name, caps=True):
    """Pillow solid: stations = list of columns of (u, v) points, xs[i][k] = half thickness, colour(i, k)."""
    sides, faces = {}, []
    for side in (1, -1):
        cols = [[p.v(u, v, side * xs[i][k], colour(i, k), f"{name}.{i}.{k}") for k, (u, v) in enumerate(col)]
                for i, col in enumerate(stations)]
        sides[side] = cols
        faces += p.grid(cols)
    a, b = sides[1], sides[-1]
    for k in (0, -1):
        faces += p.grid([[c[k] for c in a], [c[k] for c in b]])
    if caps:
        for i in (0, -1):
            faces += p.grid([a[i], b[i]])
    p.finish(faces)


def blade(p, rows, cols, edge, height, paint, v_tip, tip_u):
    """Faceted blade: rows = list of v, cols = [(name, fraction -1..1 between the edges)], edge(v) -> (uL, uR),
    height(name, v) -> half thickness, paint[name] = ramp stops over v. Closed by a pyramid to (tip_u, v_tip)."""
    faces, sides = [], {}
    for side in (1, -1):
        grid = []
        for v in rows:
            ul, ur = edge(v)
            grid.append([p.v(ul + (ur - ul) * (f + 1) / 2, v, side * height(n, v), ramp(paint[n], v), f"blade.{n}@{v}")
                         for n, f in cols])
        sides[side] = grid
        faces += p.grid(grid)
    front, back = sides[1], sides[-1]
    for i in (0, -1):
        faces += p.grid([[r[i] for r in front], [r[i] for r in back]])
    loop = front[-1] + back[-1][::-1]
    faces += p.fan(loop, p.v(tip_u, v_tip, 0, rgb("#FFFFFF"), "blade.tip"))
    faces.append(p.f(*(front[0] + back[0][::-1])))
    p.finish(faces)


def gem(p, c, r, x0, stops, name, kind_rim=True):
    """Round faceted gem on a gold setting, on both faces. Octagon rings; x0 = thickness of the outer rim."""
    rings_def = [(1.0, 0, "rim"), (0.86, 6, "bevel"), (0.72, 3, "setting"), (0.64, 4, "gembase"), (0.44, 14, "gem")]
    faces, rims = [], []
    for side in (1, -1):
        rings = []
        for sc, dx, kind in rings_def:
            ring = []
            for k in range(8):
                a = 2 * math.pi * k / 8 + math.pi / 8
                cs, sn = math.cos(a), math.sin(a)
                u, v = c[0] + r * sc * cs, c[1] + r * sc * sn
                lit = -0.10 * cs + 0.12 * sn
                if kind == "rim":
                    col = gold(0.62 + 2.2 * lit)
                elif kind == "bevel":
                    col = gold(0.76 + 1.0 * lit)
                elif kind == "setting":
                    col = gold(0.30 - .08 * cs - .10 * sn)
                elif kind == "gembase":
                    col = gem_colour(stops, cs, sn, -0.30)
                else:
                    col = gem_colour(stops, cs * 1.1, sn * .9, .06 + .10 * abs(sn))
                ring.append(p.v(u, v, side * (x0 + dx), col, f"{name}.{kind}.{k}" if kind in ("gembase", "gem") else None))
            rings.append(ring)
        faces += p.grid(rings, closed=True)
        faces += p.fan(rings[-1], p.v(c[0], c[1], side * (x0 + 20), gem_colour(stops, 0, 0, .24), f"{name}.apex"))
        rims.append(rings[0])
    faces += p.grid(rims, closed=True)
    p.finish(faces)


def wrap_grip(p, name, r, v_top, v_bot, pitch, depth, strands=8, ends=0.92):
    """Leather grip with two families of crossed diagonal strands (grooves along the 16 x N vertex lattice)."""
    count = max(2, round((v_top - v_bot) / (pitch / 16)))
    rings = []
    for i in range(count + 1):
        v = v_top + (v_bot - v_top) * i / count
        ring = []
        for k in range(16):
            a = 2 * math.pi * k / 16
            u = math.sin(a)
            groove = 0 < i < count and ((i + k) % strands == 0 or (i - k) % strands == 0)
            rr = r * (ends if i in (0, count) else 1.0) - (depth if groove else 0)
            col = mix(ramp(GRIP_ANG, u), rgb(GROOVE), .78 if groove else 0)
            ring.append(p.v(rr * u, v, rr * math.cos(a), col, f"{name}.{k}@{i}"))
        rings.append(ring)
    faces = p.grid(rings, closed=True, smooth=False)
    faces.append(p.f(*rings[0]))
    faces.append(p.f(*rings[-1]))
    p.finish(faces)
