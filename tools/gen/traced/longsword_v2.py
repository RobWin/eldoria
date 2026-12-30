"""Human longsword v2 (eldoria-weapon-toy-longsword-v2), traced after the owner's RobelioR design sheets.

The sheets are private. The one-hand sword of the human panel (weapons-race-kit "Beispiel: Einhandschwert", front view)
and the "Mensch" longsword variants (weapons-rarity-kit) were looked at and traced BY EYE into the tables below; this
module never reads them. Table frame ("trace units"): u to the right and v up as seen from the front (+X), guard gem
at (0, 0), pommel end v = -270, blade tip v = 607; 1 unit = 1.3150 m / 877 = 1.4994 mm. Y extents are those of
longsword v3 / toy longsword v1 (-0.240 / +1.075 m).

Revision 2026-12-26: blade base sunk into the guard (no gap), chunkier guard ends, crossed diagonal grip strands.
Deviations from the sheet, on purpose: the guard is compressed to 80 % of its drawn width (cap 0.448 m); the sheet
sword is short and squat, here the same drawing is stretched along Y to the real length; thickness is estimated
from the sheet side view (the sheet does not give metres).
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import _kit_human as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import gem_colour, gold, mix, poly, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-longsword-v2"
V_END, V_TIP = -270.0, 607.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Human toy longsword v2 (traced)", weapon_type="longsword", race="human",
    v_end=V_END, v_tip=V_TIP, y_extent=(-0.240, 1.075), supersedes="eldoria-weapon-toy-longsword-v1",
    supersedes_note="the flat-colour v1 candidate is superseded by this traced, gradient-painted v2",
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; pommel end y=-0.240, tip y=1.075 (same as longsword v3 and toy longsword v1); double-edged, symmetric in X and Z, one-handed",
    label="toy longsword v2")

# ================================================================ blade
# outline half width per v (trace units): ricasso flare at the base, straight edge, pyramid tip from v = TIP_V0
OUTLINE = [(0, 92), (36, 98), (62, 100), (100, 78), (118, 74), (485, 74)]
TIP_V0 = 485
BLADE_ROWS = [0, 36, 62, 100, 118, 300, 485, 560]
# columns: (name, fraction of the outline half width, half thickness x)
COLS = [("OL", -1.0, 8), ("BL", -0.675, 13), ("RL", -0.04, 18), ("RR", 0.04, 18), ("BR", 0.675, 13), ("OR", 1.0, 8)]
PAINT = {
    "OL": [(36, "#7A7886"), (100, "#B0AEBA"), (130, "#D0CEDA"), (485, "#DEDCE6"), (607, "#F6F6FA")],
    "BL": [(36, "#85838F"), (100, "#A8A6B2"), (130, "#BAB8C4"), (300, "#C0BEC9"), (485, "#CAC8D4"), (607, "#E6E4EE")],
    "RL": [(36, "#A09EAA"), (130, "#CCCAD6"), (300, "#E0DFE8"), (485, "#EAE9F2"), (607, "#FAFAFD")],
    "RR": [(36, "#6C6A78"), (130, "#8C8A98"), (300, "#9E9CAA"), (485, "#A6A4B4"), (607, "#C6C4D4")],
    "BR": [(36, "#5E5C6A"), (100, "#7C7A88"), (130, "#908E9C"), (300, "#9694A2"), (485, "#9E9CAC"), (607, "#BEBCCE")],
    "OR": [(36, "#4E4C5A"), (100, "#6E6C7A"), (130, "#A2A0AE"), (300, "#A8A6B4"), (485, "#B2B0C0"), (607, "#D2D0E0")],
}

# ================================================================ guard (gold), one arm half, mirrored
# stations (u, top v, bottom v); the section has 6 points top to bottom at these fractions with these half thicknesses
ARM = [(36, 24, -26), (70, 19, -22), (100, 18, -21), (118, 22, -26), (130, 32, -37), (140, 46, -52), (146, 44, -49),
       (148, 34, -39)]
ARM_HM = [1.0, 1.0, 1.0, 1.0, 1.1, 1.25, 1.2, 0.9]
ARM_F = (0.0, 0.14, 0.34, 0.62, 0.86, 1.0)
ARM_X = (14, 24, 28, 28, 22, 12)
ARM_TONE = (1.0, .88, .62, .42, .30, .04)
SPIKE = [[(-26, 50), (0, 50), (26, 50)], [(-14, 105), (0, 105), (14, 105)], [(-3, 165), (0, 165), (3, 165)]]
SPIKE_X = [(16, 25, 16), (17, 23, 17), (19, 22, 19)]
SPIKE_TONE = [(.82, .98, .50), (.90, 1.0, .62), (1.0, 1.0, 1.0)]
PLATE = dict(c=(0, 3), hw=56, hh=60)
GEM_STOPS = [(0.0, "#0A2E7A"), (0.3, "#1E62C8"), (0.5, "#3C8EEA"), (0.7, "#66B4FA"), (0.86, "#A4DAFF"), (1.0, "#E8F8FF")]
# rings: (scale of the plate size, x, kind)
PLATE_RINGS = [(1.0, 30, "rim"), (0.89, 36, "bevel"), (0.75, 33, "setting"), (0.68, 34, "gembase"), (0.46, 44, "gem")]
GEM_APEX_X = 50

# ================================================================ grip, collar, pommel
COLLAR = [(30, -40, .50), (37, -52, .56), (36, -62, .30), (31, -70, .08)]
GRIP = [(29, -68, 0), (32, -78, 0), (32, -97, 0), (32, -101, 1), (32, -105, 0), (32, -124, 0), (32, -128, 1), (32, -132, 0),
        (32, -151, 0), (32, -155, 1), (32, -159, 0), (32, -178, 0), (32, -182, 1), (32, -186, 0), (32, -200, 0),
        (29, -208, 0)]
GROOVE_DEPTH = 3
GRIP_ANG = [(-1.0, "#C89560"), (-0.7, "#B27C48"), (-0.3, "#9A6636"), (0.0, "#86552C"), (0.4, "#6E421F"),
            (0.8, "#53301A"), (1.0, "#3E2412")]
GROOVE = "#2A180C"
POMMEL = [(32, -204, (.80, .50, .20)), (43, -211, (.95, .74, .50)), (47, -218, (.99, .84, .60)),
          (47, -240, (.92, .68, .42)), (42, -252, (.74, .50, .22)), (33, -263, (.56, .38, .10))]
POMMEL_FLAT = 0.85
PGEM = dict(c=(0, -232), hw=17, hh=17, x=(38, 39.5, 45))


# ================================================================ helpers
def rhombus(c, hw, hh, k, n=8):
    """k-th of n points on a rhombus (corners at 0, 90, 180, 270 degrees) with half sizes hw, hh about c."""
    a = 2 * math.pi * k / n
    cs, sn = math.cos(a), math.sin(a)
    d = abs(cs) + abs(sn)
    return c[0] + hw * cs / d, c[1] + hh * sn / d, cs, sn


def slab(p, stations, xs, tones, colour, name, caps=True):
    """Pillow solid: stations = list of columns of (u, v) points, xs = half thickness per point, colour(i, k)."""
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


def outline(v):
    if v >= TIP_V0:
        return poly(OUTLINE, TIP_V0) * (V_TIP - v) / (V_TIP - TIP_V0)
    return poly(OUTLINE, v)


def height(h, v):
    return h * (1.0 if v <= TIP_V0 else 0.35 + 0.65 * (V_TIP - v) / (V_TIP - TIP_V0))


def build_blade(p):
    faces, sides = [], {}
    for side in (1, -1):
        rows = []
        for v in BLADE_ROWS:
            rows.append([p.v(f * outline(v), v, side * height(h, v), ramp(PAINT[n], v), f"blade.{n}@{v}")
                         for n, f, h in COLS])
        sides[side] = rows
        faces += p.grid(rows)
    front, back = sides[1], sides[-1]
    for i in (0, -1):
        faces += p.grid([[r[i] for r in front], [r[i] for r in back]])
    loop = front[-1] + back[-1][::-1]
    faces += p.fan(loop, p.v(0, V_TIP, 0, rgb("#FFFFFF"), "blade.tip"))
    faces.append(p.f(*(front[0] + back[0][::-1])))
    p.finish(faces)


def build_arm(p, sign):
    shift = 0.06 if sign < 0 else -0.06  # the left arm is in the light
    stations, xs = [], []
    for (u, vt, vb), hm in zip(ARM, ARM_HM):
        stations.append([(sign * u, vt + (vb - vt) * f) for f in ARM_F])
        xs.append([x * hm for x in ARM_X])
    slab(p, stations, xs, None, lambda i, k: gold(ARM_TONE[k] + shift - 0.05 * i / len(ARM)),
         f"arm{'LR'[sign > 0]}")


def build_spike(p):
    slab(p, SPIKE, SPIKE_X, None, lambda i, k: gold(SPIKE_TONE[i][k]), "spike")


def build_plate(p):
    """Rhombus plate with a faceted blue gem on both faces."""
    cu, cv = PLATE["c"]
    faces, rims = [], []
    for side in (1, -1):
        rings = []
        for sc, x, kind in PLATE_RINGS:
            ring = []
            for k in range(8):
                u, v, c, s = rhombus((cu, cv), PLATE["hw"] * sc, PLATE["hh"] * sc, k)
                lit = -0.10 * (u / 56) + 0.12 * (v / 60)
                if kind == "rim":
                    col = gold(0.62 + 2.2 * lit)
                elif kind == "bevel":
                    col = gold(0.76 + 1.0 * lit)
                elif kind == "setting":
                    col = gold(0.30 - .08 * c - .10 * s)
                elif kind == "gembase":
                    col = gem_colour(GEM_STOPS, c, s, -0.30)
                else:
                    col = gem_colour(GEM_STOPS, c * 1.1, s * .9, .06 + .10 * abs(s))
                ring.append(p.v(u, v, side * x, col, f"plate.{kind}.{k}" if kind in ("gembase", "gem") else None))
            rings.append(ring)
        faces += p.grid(rings, closed=True)
        faces += p.fan(rings[-1], p.v(cu, cv, side * GEM_APEX_X, gem_colour(GEM_STOPS, 0, 0, .24), "gem.apex"))
        rims.append(rings[0])
    faces += p.grid(rims, closed=True)
    p.finish(faces)


def build_pommel_gem(p, side):
    cu, cv = PGEM["c"]
    rings = []
    for scale, x, base in ((1.0, PGEM["x"][0], 0), (0.72, PGEM["x"][1], 1)):
        ring = []
        for k in range(8):
            u, v, c, s = rhombus((cu, cv), PGEM["hw"] * scale, PGEM["hh"] * scale, k)
            col = gold(.80 - .10 * c + .12 * s) if not base else gem_colour(GEM_STOPS, c, s, -.30)
            ring.append(p.v(u, v, side * x, col, f"pgem.{base}.{k}" if base else None))
        rings.append(ring)
    faces = p.grid(rings, closed=True)
    faces += p.fan(rings[1], p.v(cu, cv, side * PGEM["x"][2], gem_colour(GEM_STOPS, 0, 0, .30), "pgem.apex"))
    faces.append(p.f(*rings[0]))
    p.finish(faces)


def build(p):
    with p.part("blade"):
        build_blade(p)
    with p.part("guard"):
        build_arm(p, -1)
        build_arm(p, 1)
        build_spike(p)
        build_plate(p)
    with p.part("grip"):
        T.lathe(p, "collar", COLLAR, lambda u, v, t, k: gold(t - .22 * u))
        K.wrap_grip(p, "grip", r=32, v_top=-68, v_bot=-208, pitch=210, depth=4.0, ends=0.9)  # crossed diagonal strands
    with p.part("pommel"):
        T.lathe(p, "pommel", POMMEL + [(1.5, V_END, (.4, .3, .1))],
                lambda u, v, t, k: gold(poly([(-1, t[0]), (-.3, t[1]), (.38, t[1]), (.71, t[2]), (1, t[2] + .06)], u)),
                POMMEL_FLAT, smooth=False)
        for side in (1, -1):
            build_pommel_gem(p, side)
