"""Shared builder for the two dwarf toy swords (broadsword v2, shortsword v2); not a sword module itself.

Traced BY EYE from the dwarf sword of the owner's RobelioR sheets (weapons-rarity-kit "Rassen-Designvarianten", Zwerg;
the dwarf row of weapons-race-kit carries no sword). The sheets are private and never read. Drawing, as read: short
squat blade with parallel edges, a small ricasso shoulder at the guard, an arrowhead step before a short pyramid tip,
lavender lit bevel on the left, warm shaded bevel on the right, a wide dark inlay channel with angular orange rune glyphs (closed prisms standing proud of the floor); flat gold
bar guard with flared ends and a steel rivet; wrapped leather grip; flat gold cap pommel.
Trace unit = 1 mm: each sword's v_end / v_tip are its v3 Y extents in millimetres (scale 0.001), v = 0 is the grip
centre, u to the right as seen from the front.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import traced_lib as T  # noqa: E402
from traced_lib import gold, mix, poly, ramp, rgb  # noqa: E402

# fractions of the blade half width: outer edge, bevel, inlay border, inlay floor (mirrored)
COLS = [("OL", -1.0, 6), ("BL", -0.62, 12), ("IL", -0.36, 16), ("C1", -0.30, 13), ("C2", 0.30, 13), ("IR", 0.36, 16),
        ("BR", 0.62, 12), ("OR", 1.0, 6)]
INLAY = {"IL", "C1", "C2", "IR"}
LEFT_PAINT = {  # lit lavender bevel, shaded warm bevel; top of each list = guard end, bottom = tip
    "OL": [(0.0, "#C9C6DE"), (0.5, "#E4E2F2"), (1.0, "#F6F4FC")],
    "BL": [(0.0, "#9B97BC"), (0.5, "#B7B4D4"), (1.0, "#D6D3EA")],
    "IL": [(0.0, "#8A4E14"), (0.5, "#C47A1C"), (1.0, "#E6A83A")],
    "C1": [(0.0, "#3A1806"), (0.5, "#4E220A"), (1.0, "#66300E")],  # dark channel floor: the glyphs stand out in orange
    "C2": [(0.0, "#331506"), (0.5, "#461E08"), (1.0, "#5C2A0C")],
    "IR": [(0.0, "#6E3C12"), (0.5, "#A8601C"), (1.0, "#CC8A2A")],
    "BR": [(0.0, "#7A6A6E"), (0.5, "#9A8A8C"), (1.0, "#BAA9A8")],
    "OR": [(0.0, "#8E7E80"), (0.5, "#B4A3A0"), (1.0, "#D6C6C0")],
}
RUNE = [(0.0, "#E8661A"), (0.5, "#FF9A24"), (1.0, "#FFD050")]  # glyph strokes: orange, brighter towards the tip
# angular rune glyphs: strokes (u0, v0, u1, v1) in a unit box u -1..1 (half width), v 0..1 (height)
GLYPHS = [
    [(0, 0, 0, 1), (0, 1, .9, .68), (.9, .68, 0, .36)],                      # stem with a pennant
    [(-.9, 1, 0, .5), (.9, 1, 0, .5), (0, .5, 0, 0)],                        # Y
    [(-.5, 0, -.5, 1), (-.5, .82, .8, .56), (.8, .56, -.5, .3)],             # thorn
    [(0, 0, .85, .5), (.85, .5, 0, 1), (0, 1, -.85, .5), (-.85, .5, 0, 0)],  # diamond
    [(0, 0, 0, 1), (-.85, 1, 0, .42), (.85, 1, 0, .42)],                     # trident
    [(-.5, 0, -.5, 1), (-.5, 1, .7, .74), (.7, .74, -.5, .48), (-.5, .48, .8, 0)],  # angular R
]
STROKE_W, STROKE_LIFT, STROKE_SINK = 4.6, 2.4, 1.5
LEATHER = [(-1.0, "#C9894C"), (-0.7, "#B87438"), (-0.3, "#9A5C28"), (0.2, "#7A4418"), (0.7, "#5A300E"), (1.0, "#43230A")]
GROOVE = "#2E1606"


def hw_at(P, v):
    return poly(P["hw"], v)


def blade(p, P):
    v0, v_tip, t0 = P["blade_v0"], P["v_tip"], P["tip_v0"]
    W = P["W"]
    k = lambda v: poly([(t0 - P["inlay_stop"], 1.0), (t0 - 6, 0.45)], v)
    rows_v = sorted(set(P["rows"]))

    def col_u(c, f, v):
        w = hw_at(P, v)
        return f * (w if c in ("OL", "OR", "BL", "BR") else min(w, W) * k(v))

    def col_paint(c, v, side, rowi):
        s = (v - v0) / (v_tip - v0)
        return ramp(LEFT_PAINT[c], s)

    faces, sides = [], {}
    for side in (1, -1):
        grid = []
        for i, v in enumerate(rows_v):
            row = []
            for c, f, x in COLS:
                vv = v
                row.append(p.v(col_u(c, f, vv), vv, side * x, col_paint(c, vv, side, i), f"blade.{c}@{vv}"))
            grid.append(row)
        # barb row at the tip shoulder
        row = []
        for c, f, x in COLS:
            row.append(p.v(col_u(c, f, t0), t0, side * x * (0.9 if c in INLAY else 1.0), col_paint(c, t0, side, 0), f"blade.{c}@{t0}"))
        grid.append(row)
        sides[side] = grid
        faces += p.grid(grid)
    front, back = sides[1], sides[-1]
    for i in (0, -1):
        faces += p.grid([[r[i] for r in front], [r[i] for r in back]])
    loop = front[-1] + back[-1][::-1]
    apex = p.v(0, v_tip, 0, ramp([(0, "#E8DCE2"), (1, "#F6EEF2")], 0.5), "blade.tip")
    faces += p.fan(loop, apex)
    faces.append(p.f(*(front[0] + back[0][::-1])))
    p.finish(faces)
    glyphs(p, P, hw_at, k)


def box(p, quad, x0, x1, c0, c1, name):
    """Closed prism over a 4-point (u, v) quad from x0 (inside the floor) to x1 (stands proud); c0 / c1 colours."""
    bot = [p.v(u, v, x0, c0, f"{name}.b{i}") for i, (u, v) in enumerate(quad)]
    top = [p.v(u, v, x1, mix(c1, c0, 0.0), f"{name}.t{i}") for i, (u, v) in enumerate(quad)]
    faces = p.grid([bot, top], closed=True) + [p.f(*top), p.f(*bot[::-1])]
    p.finish(faces)


def glyphs(p, P, hw_at, k):
    """Angular orange rune strokes as closed prisms standing slightly proud of the dark inlay floor, on both faces."""
    pitch, height = 3 * P["rune_step"], 2.1 * P["rune_step"]
    vc, n = P["rune_from"] + height / 2, 0
    while vc + height / 2 < P["tip_v0"] - P["inlay_stop"] - 4:
        g = 0.78 * 0.30 * min(hw_at(P, vc), P["W"]) * k(vc)
        for si, (ua, va, ub, vb) in enumerate(GLYPHS[n % len(GLYPHS)]):
            a = (g * ua, vc - height / 2 + height * va)
            b = (g * ub, vc - height / 2 + height * vb)
            dx, dy = b[0] - a[0], b[1] - a[1]
            ln = math.hypot(dx, dy)
            dx, dy = dx / ln, dy / ln
            e, h = 0.7 * STROKE_W / 2, STROKE_W / 2
            a = (a[0] - dx * e, a[1] - dy * e)
            b = (b[0] + dx * e, b[1] + dy * e)
            quad = [(a[0] - dy * h, a[1] + dx * h), (a[0] + dy * h, a[1] - dx * h), (b[0] + dy * h, b[1] - dx * h),
                    (b[0] - dy * h, b[1] + dx * h)]
            for side in (1, -1):
                s = (vc - P["rune_from"]) / (P["tip_v0"] - P["rune_from"])
                box(p, quad, side * (13 - STROKE_SINK), side * (13 + STROKE_LIFT), ramp(RUNE, s * 0.6),
                    ramp(RUNE, 0.35 + s * 0.65), f"rune.{n}.{si}.{side}")
        vc += pitch
        n += 1


def guard(p, P):
    """Flat bar with flared ends and a centre rivet; octagonal cross sections along u."""
    v0, U, t = P["guard_v"], P["guard_u"], P["guard_t"]
    stations = [(0, 1.0, 1.0), (.2, .94, 1.0), (.5, .96, 1.0), (.72, 1.0, 1.0), (.88, 1.18, 1.05), (1.0, 1.3, 1.0)]
    hh = P["guard_h"]
    chamfer = 6
    tones = (.96, .88, .58, .26, .26, .58, .88, .96)
    rings_all = []
    for sign in (-1, 1):
        rings = []
        for s, fh, ft in stations[::-1] if sign < 0 else stations[1:]:
            h, th = hh * fh, t * ft
            end_in = 5.0 if s == 1.0 else 0.0
            pts = [(h - end_in, th - chamfer - end_in), (h - chamfer - end_in, th - end_in), (-h + chamfer, th - end_in),
                   (-h + end_in, th - chamfer - end_in), (-h + end_in, -(th - chamfer - end_in)), (-h + chamfer, -(th - end_in)),
                   (h - chamfer - end_in, -(th - end_in)), (h - end_in, -(th - chamfer - end_in))]
            ring = []
            for q, (dv, x) in enumerate(pts):
                lit = 0.12 * (-sign * s)
                ring.append(p.v(sign * U * s, v0 + dv, x, gold(tones[q] + lit - 0.06 * (s > 0.8)), f"guard.{sign}.{s}.{q}"))
            rings.append(ring)
        rings_all.append(rings)
    rings = rings_all[0] + rings_all[1]
    faces = p.grid(rings, closed=True)
    faces.append(p.f(*rings[0][::-1]))
    faces.append(p.f(*rings[-1]))
    p.finish(faces)
    # rivet domes on both faces
    for side in (1, -1):
        ring = [p.v(15 * math.cos(2 * math.pi * k / 8), v0 + 15 * math.sin(2 * math.pi * k / 8), side * t,
                    rgb("#9AA2AC"), f"rivet.{side}.{k}") for k in range(8)]
        top = [p.v(8 * math.cos(2 * math.pi * k / 8), v0 + 8 * math.sin(2 * math.pi * k / 8), side * (t + 9),
                   mix(rgb("#B8C0CA"), rgb("#EEF2F6"), 0.5 + 0.4 * math.cos(2 * math.pi * k / 8) * -1), f"rivet.top.{side}.{k}")
               for k in range(8)]
        apex = p.v(0, v0, side * (t + 12), rgb("#F4F8FC"), f"rivet.apex.{side}")
        fs = p.grid([ring, top], closed=True, smooth=True) + p.fan(top, apex, smooth=True) + [p.f(*ring)]
        p.finish(fs)


def grip(p, P):
    r = P["grip_r"]
    prof = [(r - 3, P["grip_top"], 0)]
    v = P["grip_top"] - 8
    k = 0
    while v > P["grip_bot"]:
        prof.append((r, v, 0 if k % 2 == 0 else 1))
        v -= P["grip_step"]
        k += 1
    prof.append((r - 2, P["grip_bot"], 0))
    T.lathe(p, "grip", prof, lambda u, v, t, k: mix(ramp(LEATHER, u), rgb(GROOVE), 0.7 if t == 1 and abs(u) < .6 else 0),
            groove=3, sides=P["sides"])


def pommel(p, P):
    prof = P["pommel"]
    T.lathe(p, "pommel", prof, lambda u, v, t, k: gold(poly([(-1, t[0]), (-.3, t[1]), (.4, t[1]), (.75, t[2]), (1, t[2] + .05)], u)),
            P.get("pommel_flat", 0.9), smooth=False, sides=P["sides"])


def build(p, P):
    with p.part("blade"):
        blade(p, P)
    with p.part("guard"):
        guard(p, P)
    with p.part("grip"):
        grip(p, P)
    with p.part("pommel"):
        pommel(p, P)
