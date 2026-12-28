"""Shared helpers of the v2 toy axes (Blender's bundled Python only; the leading underscore keeps the driver from treating
this file as a weapon). Trace units are millimetres about the grip origin (u right in the front view, v up, x thickness;
build Z = -u), so a CONFIG with V_END = ymin * 1000 and V_TIP = ytip * 1000 maps one unit to exactly 1 mm.

Head = part "blade" (a wedge: thick pillow near the haft, tapering to a sharp cutting bit on the edge side), langets and
collars = part "guard", haft = part "grip", butt cap = part "pommel".
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

def provenance(drawing):
    """Provenance sentence of an axe redrawn after one drawing of the owner's private RobelioR design sheets."""
    return (f"redrawn in the owner-accepted traced toy style after {drawing}; the head outline (both bits, horns, concave "
            "inner arcs), the centre block and the colour regions were traced by eye from a zoomed crop into numeric "
            "tables (source pixels, converted at a fixed mm per pixel), the private sheet is never read by the build and no "
            "pixel of it is in the repo; the long haft with its hand bands, the pommel cap and the Y extents follow the "
            "arsenal row, they are not drawn on the sheet at that length")


IRON = [(0.0, "#1C2026"), (0.25, "#454D58"), (0.5, "#76818D"), (0.75, "#A9B4BE"), (1.0, "#EEF3F6")]
DARK_IRON = [(0.0, "#14161A"), (0.25, "#30343C"), (0.5, "#555B66"), (0.75, "#82899A"), (1.0, "#C9D0DA")]
SILVER = [(0.0, "#2A3038"), (0.25, "#5C6672"), (0.5, "#9AA6B2"), (0.75, "#D2DCE4"), (1.0, "#FAFDFF")]
LEAF = [(0.0, "#0E2A12"), (0.3, "#2A6A2A"), (0.6, "#5AA03C"), (0.85, "#9ED05E"), (1.0, "#DCF4A0")]
BIT_COLS = [(0.0, .62), (0.10, .50), (0.80, .46), (0.86, .74), (0.93, .60), (1.0, .04)]  # inner -> outer edge: (f, thickness factor)
BIT_TONES = [0.16, 0.30, 0.34, 0.80, 0.92, 1.0]  # tone per column, inner -> outer: dark dished face, bright rim, sharp edge
SECOND_HAND_Y = 228.0  # v3 buildPoints.gripBandHigh (m 0.228) of the two-handed axes, in mm
FIST = (T.FIST_HALF_Y * 1000, T.FIST_HALF_Z * 1000)


def mm_rows(rows, ax, y0, v0, k, sx=1.0, min_w=3.0):
    """Trace rows [(y, xa, xb)] in source pixels of the zoomed crop -> stations [(v, ua, ub)] in mm, ascending v.
    u = (x - ax) * k * sx (sx squeezes the width about the haft axis), v = v0 - (y - y0) * k (y grows downward in the crop);
    rows narrower than min_w mm are widened about their middle so that no face degenerates."""
    out = []
    for y, xa, xb in rows:
        ua, ub = (xa - ax) * k * sx, (xb - ax) * k * sx
        if ub - ua < min_w:
            c = (ua + ub) / 2
            ua, ub = c - min_w / 2, c + min_w / 2
        out.append((v0 - (y - y0) * k, ua, ub))
    return sorted(out)


def bit(p, rows, side, h, metal, v0, v1, seed, tones=None, cols=None, patch=None, noise=0.03, grad=0.0, name="bit",
        tip_colour="#EEF0F2", lift=1.5):
    """One bit of the head as a pillow solid (part blade). rows = mm_rows(...): the band between the inner arc (toward the
    haft) and the cutting edge at every height, so horns, concave arcs and sloped top edges come from the rows alone.
    side +1 = right bit (inner at the left of each row), -1 = left bit. cols/tones are given inner -> outer; patch gets the
    same logical column index, whatever the side."""
    cols = list(cols or BIT_COLS)
    tones = list(tones or BIT_TONES)
    n = len(cols)
    if side < 0:
        cols = [(1 - f, hk) for f, hk in reversed(cols)]
        tones = tones[::-1]
    pat = None if patch is None else (lambda ci, f, v, u, si, col: patch(n - 1 - ci if side < 0 else ci, f, v, u, si, col))
    paint = K.painter(metal, tones, v0, v1, grad=grad, noise=noise, seed=seed, patch=pat)
    top = rows[-1]
    with p.part("blade"):
        K.blade(p, [(v, ua, ub, h) for v, ua, ub in rows], cols, paint, ((top[1] + top[2]) / 2, top[0] + lift, rgb(tip_colour)), name=name)


def head(p, stations, cols, tones, metal, v0, v1, tip, seed, grad=0.10, noise=0.06, patch=None, rust=None):
    """Wedge head via K.blade: cols = [(f, thickness factor)] from the left (poll) to the right edge (f=1, hk ~ 0.04)."""
    paint = K.painter(metal, tones, v0, v1, grad=grad, noise=noise, seed=seed, patch=patch, rust=rust)
    with p.part("blade"):
        K.blade(p, stations, cols, paint, tip)


def langets(p, u_in, u_out, v0, v1, h, metal=IRON, tone=0.5):
    """Two straps along the haft, one each side (u = +/-u_in..u_out), pointed lower ends; part guard."""
    with p.part("guard"):
        for sgn in (1, -1):
            pts = [(u_in, v1), (u_out, v1), (u_out, v0 + 16), ((u_in + u_out) / 2, v0), (u_in, v0 + 16)]
            pts = [(sgn * s, v) for s, v in pts][::sgn]
            B.prism(p, pts, 0.0, h, lambda s, v, side: ramp(metal, B.clamp(tone + .25 * (1 if sgn * s > 0 else 0) - .1 * (v1 - v) / (v1 - v0)
                                                                          + .06 * B.hn(s, v))), f"langet{sgn}")


def collar(p, v, r, height, metal, name="collar", tone=0.55, sides=10):
    with p.part("guard"):
        T.lathe(p, name, [(r - 5, v, (.4, .4, .4)), (r, v + 3, (.7, .6, .5)), (r, v + height - 3, (.7, .6, .5)),
                          (r - 5, v + height, (.4, .4, .4))],
                lambda u, vv, t, k: ramp(metal, B.clamp(t[1] * .5 + tone * .6 + .3 * u - .15)), flat=0.88, smooth=False, sides=sides)


def haft(p, profile, wraps, wood=B.WOOD, wrap=B.LEATHER, flat=0.82, groove=2.5, sides=12, seed=0):
    """Wooden haft; wraps = [(v_lo, v_hi)] painted as dark leather wrap (grooved rings come from B.banded in `profile`)."""
    def col(u, v, t, k):
        if any(lo < v < hi for lo, hi in wraps):
            return mix(ramp(wrap, u * .6 - .1), rgb("#140A04"), .7 if t and abs(u) < .7 else 0)
        return ramp(wood, .55 + .3 * u + .05 * B.hn(k, v * .05 + seed))
    with p.part("grip"):
        T.lathe(p, "haft", profile, col, flat=flat, groove=groove, sides=sides)


def butt(p, v_end, r, metal, rings, sides=10, smooth=False):
    """Butt cap, part pommel. rings = [(radius, v, tone)] descending to the end; the last ring is closed at v_end."""
    with p.part("pommel"):
        prof = [(rr, vv, (tt, tt, tt)) for rr, vv, tt in rings] + [(1.5, v_end, (.4, .4, .4))]
        T.lathe(p, "cap", prof, lambda u, v, t, k: ramp(metal, B.clamp(t[1] + .3 * u)), flat=0.85, smooth=smooth, sides=sides)


def points(p):
    """[(u, v, z-free, tag)] of every vertex in trace units (u = -z)."""
    return [(-v.co.z, v.co.y, v.co.x, p.tags[v]) for v in p.bm.verts]


def check_envelope(p, u_lo, u_hi, tol=0.10, label="v3"):
    """Outline within +/- tol of the v3 envelope: the left and right extreme of the whole mesh (mm, u = -build Z) may deviate
    by at most tol * the v3 width from the v3 bbox. Raises SystemExit otherwise; returns (lo, hi, v3 lo, v3 hi)."""
    pts = points(p)
    lo, hi = min(q[0] for q in pts), max(q[0] for q in pts)
    span = u_hi - u_lo
    if abs(lo - u_lo) > tol * span or abs(hi - u_hi) > tol * span:
        raise SystemExit(f"outline u {lo:.1f}..{hi:.1f} mm outside +/-{tol:.0%} of the {label} envelope {u_lo}..{u_hi} mm")
    print(f"ENVELOPE u {lo:.1f}..{hi:.1f} mm vs {label} {u_lo}..{u_hi} mm (tolerance {tol * span:.1f} mm)")
    return lo, hi, u_lo, u_hi


def check_second_hand(p, band_y=SECOND_HAND_Y):
    """Two-handed haft: the second hand (fist box band_y +/- 77 mm, |z| < 87 mm) must find nothing but haft: no head, langet
    or pommel vertex in that box, and the haft has rings below and above the band."""
    pts = points(p)
    y0, y1 = band_y - FIST[0], band_y + FIST[0]
    bad = [q for q in pts if q[3] != "grip" and y0 < q[1] < y1 and abs(q[0]) < FIST[1]]
    if bad:
        raise SystemExit(f"second-hand band {y0:.0f}..{y1:.0f} mm holds {len(bad)} non-haft vertices (e.g. {bad[0]})")
    g = [q[1] for q in pts if q[3] == "grip"]
    if min(g) > y0 or max(g) < y1:
        raise SystemExit(f"haft {min(g):.0f}..{max(g):.0f} mm does not span the second-hand band {y0:.0f}..{y1:.0f}")
    print(f"SECOND HAND band {y0:.0f}..{y1:.0f} mm centre {band_y} mm (v3 gripBandHigh): haft only")


def second_hand_spec(band_y=SECOND_HAND_Y):
    return {"hands": 2, "handsStatus": "predicted", "secondHandBand": {
        "centreYM": band_y / 1000, "halfYM": FIST[0] / 1000, "source": "v3 spec buildPoints.gripBandHigh (m 0.228)",
        "content": "haft only (no head, langet, collar or pommel inside, asserted in the module at build time)"}}


def hands_note(n):
    return {"hands": n, "handsStatus": "predicted (docs/WEAPON-ARSENAL.md gives no hand count)"}
