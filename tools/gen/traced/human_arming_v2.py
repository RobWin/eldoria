"""Human arming sword v2 (eldoria-weapon-toy-human-arming-v2), traced after the owner's RobelioR design sheets.

The sheets are private. The human one-hand swords of the weapons-race-kit (top "Menschen" row, "Schwert (1H)", the
shorter sword with the small teal gem and round pommel, also the "Menschen" detail row) were looked at on an upscaled
crop and traced BY EYE into the tables below; this module never reads them. Trace unit = 1 mm of the finished sword
(v = y in mm, u = width, x = half thickness); pommel end v = -78, blade tip v = 958 (Y extents of arming sword v3).

Design (retraced twice after review): broad blade with a clearly raised central ridge, strongly toned facets, a flared
base (ricasso shoulders) and stepped shoulders into an arrow point, chunky gold crossguard with flared up-turned ends, a
gold spike rising from the guard up the blade, a LARGE faceted blue rhombus gem (built locally here; the sheet gem is blue), a long thick
leather grip with crossed diagonal strands (about 18 percent of the length) and a flat gold pommel disc. Deviations from
the sheet, on purpose: the drawing is stretched along Y to the real length of the v3 model (guard 0.39 m wide, blade
0.18 m wide); thickness is estimated; the blade is clean (no scratches).
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import _kit_human as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import gem_colour, gold, mix, poly, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-arming-v2"
V_END, V_TIP = -78.0, 958.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Human toy arming sword v2 (traced)", weapon_type="sword", race="human",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-arming-sword-v3", replaces_row="SwordHumanArming",
    supersedes_note="candidate replacing row SwordHumanArming (arming sword v3)",
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; double-edged with a clipped point, symmetric guard, one-handed",
    label="toy human-arming v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

VC = 240  # guard centre (gem)
# ================================================================ blade
# sheet proportions (modular 1H example and the top-row 1H crop): broad blade, width about 0.2-0.4 of its length, flat
# facets around a central ridge, shoulders stepping in to an arrow point; guard about 2.2 blade widths wide, flared
ROWS = [212, 242, 272, 335, 420, 700, 860, 861, 905, 935]
EDGE_W = [(212, 104), (242, 128), (272, 128), (335, 90), (861, 90), (905, 60), (935, 26)]  # flared base, shoulders from 861
COLS = [("OL", -1.0), ("BL", -0.62), ("C", 0.0), ("BR", 0.62), ("OR", 1.0)]
H = {"OL": 4, "BL": 12, "C": 24, "BR": 12, "OR": 4}
TIP_V0 = 861
BASE = {"OL": "#F2F0FA", "BL": "#D2D0E2", "C": "#FFFFFF", "BR": "#74728A", "OR": "#4A485C"}
TIPC = {"OL": "#FFFFFF", "BL": "#EEECF8", "C": "#FFFFFF", "BR": "#9896B0", "OR": "#7A7890"}


def dark(hex_colour):
    return "#" + "".join(f"{round(c * 255):02X}" for c in mix(rgb(hex_colour), (.1, .1, .12), .22))


PAINT = {n: [(212, dark(BASE[n])), (330, BASE[n]), (860, BASE[n]), (862, TIPC[n]), (958, TIPC[n])] for n in BASE}

# ================================================================ guard: chunky bar, flared up-turned ends, diamond gem
# (u, half height up, half height down) about VC; section points at ARM_F, half thickness ARM_X
ARM = [(0, 31, 31), (40, 29, 29), (90, 22, 24), (132, 24, 26), (160, 34, 30), (178, 46, 30), (188, 50, 26), (194, 22, 10)]
ARM_F = (0.0, 0.16, 0.38, 0.62, 0.84, 1.0)
ARM_X = (11, 19, 23, 23, 19, 11)
ARM_TONE = (1.0, .86, .62, .44, .30, .06)
ARM_XM = [1.0, 1.0, .95, .95, 1.05, 1.2, 1.2, .6]


def build_arm(p, sign):
    shift = 0.06 if sign < 0 else -0.06
    stations, xs = [], []
    for (u, up, dn), xm in zip(ARM, ARM_XM):
        stations.append([(sign * u, VC + up - (up + dn) * f) for f in ARM_F])
        xs.append([x * xm for x in ARM_X])
    K.slab(p, stations, xs, lambda i, k: gold(ARM_TONE[k] + shift - 0.05 * i / len(ARM)), f"arm{'LR'[sign > 0]}")


# ================================================================ grip, collar, pommel
COLLAR = [(38, 210, .50), (42, 203, .58), (42, 192, .34), (38, 186, .10)]
GRIP = dict(r=36, v_top=188, v_bot=12, pitch=110, depth=3.6)
POMMEL = [(30, 12, (.50, .30, .10)), (44, 6, (.70, .50, .30)), (50, -2, (.80, .62, .40)), (51, -14, (.82, .62, .36)),
          (51, -60, (.76, .55, .30)), (47, -71, (.55, .38, .18)), (38, -77, (.40, .26, .08))]
SPIKE = [(26, 262, 10), (21, 305, 9), (13, 360, 7), (6, 400, 4), (1, 412, 1)]  # (half width, v, half thickness extra)
RH = dict(r=60, x0=26)

BLUE = [(0.0, "#0A2458"), (0.3, "#1A5CC0"), (0.5, "#2E86E8"), (0.7, "#6CB8FA"), (0.86, "#B4E0FF"), (1.0, "#F0FAFF")]


def rhomb_gem(p, c, r, x0, stops, name):
    """Large faceted rhombus gem in a gold diamond setting, both faces: 8-point rings (4 corners, 4 edge middles)."""
    def ring(sc, dx, kind):
        pts = []
        for k in range(8):
            a = math.pi * k / 4
            cs, sn = math.cos(a), math.sin(a)
            if k % 2:  # edge middle of the rhombus
                cs, sn = cs * math.sqrt(2) / 2, sn * math.sqrt(2) / 2
            lit = -0.10 * cs + 0.14 * sn
            if kind == "rim":
                col = gold(0.62 + 2.0 * lit)
            elif kind == "setting":
                col = gold(0.32 - .08 * cs - .10 * sn)
            elif kind == "base":
                col = gem_colour(stops, cs, sn, -0.35)
            else:
                col = gem_colour(stops, cs * 1.2, sn * 1.2, 0.02 + 0.5 * lit + (0.12 if k % 2 else -0.04))
            pts.append((c[0] + r * sc * cs, c[1] + r * sc * sn, x0 + dx, col, f"{name}.{kind}.{k}" if kind in ("base", "gem") else None))
        return pts
    faces, rims = [], []
    for side in (1, -1):
        rings = [[p.v(u, v, side * x, col, st) for u, v, x, col, st in ring(sc, dx, kind)]
                 for sc, dx, kind in ((1.0, 0, "rim"), (0.84, 7, "setting"), (0.72, 5, "base"), (0.54, 16, "gem"))]
        faces += p.grid(rings, closed=True)
        faces += p.fan(rings[-1], p.v(c[0], c[1], side * (x0 + 30), gem_colour(stops, 0, 0, .3), f"{name}.apex"))
        rims.append(rings[0])
    faces += p.grid(rims, closed=True)
    p.finish(faces)


def build(p):
    with p.part("blade"):
        def edge(v):
            w = poly(EDGE_W, v)
            return -w, w

        def height(n, v):
            return H[n] * (1.0 if v < TIP_V0 + 0.5 else 0.5 * (0.35 + 0.65 * (V_TIP - v) / (V_TIP - TIP_V0 - 1)))

        K.blade(p, ROWS, COLS, edge, height, PAINT, V_TIP, 0)
    with p.part("guard"):
        build_arm(p, -1)
        build_arm(p, 1)
        rhomb_gem(p, (0, VC), RH["r"], RH["x0"], BLUE, "gem")
        stations = [[(-w, v), (0, v), (w, v)] for w, v, _ in SPIKE]
        xs = [[3, 38 - 12 * (i / 4), 3] for i, (w, v, ex) in enumerate(SPIKE)]
        K.slab(p, stations, [[22, x[1], 22] for x in xs], lambda i, k: gold(.78 - .10 * abs(k - 1) + .02 * i), "spike")
    with p.part("grip"):
        T.lathe(p, "collar", COLLAR, lambda u, v, t, k: gold(t - .22 * u))
        K.wrap_grip(p, "grip", **GRIP)
    with p.part("pommel"):
        T.lathe(p, "pommel", POMMEL + [(1.5, V_END, (.4, .3, .1))],
                lambda u, v, t, k: gold(poly([(-1, t[0]), (-.3, t[1]), (.38, t[1]), (.71, t[2]), (1, t[2] + .06)], u)),
                1.0, smooth=False)
