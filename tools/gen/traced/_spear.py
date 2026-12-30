"""Shared helpers of the toy spears v2 (Blender's bundled Python only; the leading underscore keeps the driver from
treating this file as a weapon). Trace units are millimetres about the grip origin (see _blade4.py / _bandit.py); the
Y extents are those of every WeaponDefs spear row (lengthStuds 4.8, gripOffsetStuds 2.0): -0.112 .. 1.232 m.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

YMIN, YTIP = B.extent(4.8, 2.0)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
SECOND_HAND_Y = 308.0  # mm, 1.1 studs ahead of the grip (docs/MELEE-ANIMATION.md, spear2h)

clamp, hn = B.clamp, B.hn


def provenance(note=""):
    return ("original design in the owner-accepted traced toy style (chunky shapes, painted vertex-colour gradients); "
            "not redrawn after one design sheet: the owner's weapons-race-kit sheet was looked at only for the general "
            "idea of a race spear (plain leaf head for humans, leaf-green head for elves, rugged for dwarves, crude for "
            "orcs); no pixel of it is used" + note)


def config(asset_id, name, race, row, label, frame, extra=None, **kw):
    ex = {"hands": 1, "arsenalIdNote": "no arsenalId: the arsenal spear rows are claimed elsewhere",
          "wiringNote": "width and thickness differ from the old mesh: meshSizeStuds in WeaponDefs.luau must change at wiring"}
    ex.update(extra or {})
    kw.setdefault("provenance", provenance())
    return T.Config(asset_id=asset_id, name=name, weapon_type="spear", race=race, v_end=V_END, v_tip=V_TIP,
                    y_extent=(YMIN, YTIP), replaces_row=row, frame=frame, label=label, extra_spec=ex, **kw)


def head(p, stations, cols, tones, metal, v0, v1, tip_col=None, grad=0.10, noise=0.05, seed=1.0, fixed=None, name="blade"):
    """Pointed head: the blade solid with its tip exactly at V_TIP."""
    paint = K.painter(metal, tones, v0, v1, grad=grad, noise=noise, seed=seed)
    K.blade(p, stations, cols, paint, (0, V_TIP, tip_col or ramp(metal, 1.0)), name=name, fixed=fixed)


def shaft(p, wood, r=16.0, top=872.0, grip_hi=232.0, grip_lo=-60.0, bottom=-88.0, leather=None, wrap_col=None, sides=12,
          bumps=(), bump_col=None, plain=False):
    """Plain wooden haft of constant radius r above the wrapped hand grip (grip_hi .. grip_lo); optional `bumps` =
    [(v, dr)] knots. plain=True: no wrapped grip, the haft runs on at radius r down to `bottom` (the drawn spears have
    none). Part grip."""
    leather = leather or B.LEATHER

    def col(u, v, t, k):
        if not plain and grip_lo < v < grip_hi:
            if wrap_col:
                return wrap_col(u, v, t, k)
            return mix(ramp(leather, u * .6 - .1), rgb("#140A04"), .7 if t and abs(u) < .7 else 0)
        if bump_col and any(abs(v - bv) < 16 for bv, _ in bumps):
            return bump_col(u, v, t, k)
        return ramp(wood, .5 + .3 * u + .06 * hn(k, v * .05))

    prof = [(r - 1, top, 0), (r, top - 30, 0)]
    for bv, dr in sorted(bumps, reverse=True):
        prof += [(r, bv + 14, 0), (r + dr, bv, 0), (r, bv - 14, 0)]
    if plain:
        prof += [(r, bottom, 0)]
    else:
        prof += [(r, grip_hi + 4, 0)]
        prof += B.banded(r + 3, grip_hi - 2, grip_lo, 16, r_end=r + 1) + [(r + 1, grip_lo - 10, 0), (r, bottom, 0)]
    T.lathe(p, "shaft", prof, col, groove=2.5, sides=sides)


def metal_lathe(p, name, prof, metal, sides=10, smooth=False):
    """prof = [(radius, v, tone)] with tone a number 0..1; metal ramp; part chosen by the caller."""
    T.lathe(p, name, [(r, v, (t, t, t)) for r, v, t in prof],
            lambda u, v, t, k: ramp(metal, clamp(t[1] + .3 * u - .1)), smooth=smooth, sides=sides)


def ferrule(p, metal, prof=None, sides=10):
    """Butt end; the last ring sits exactly at V_END. Part pommel."""
    prof = prof or [(17, -82, .4), (22, -90, .7), (21, -98, .7), (12, -106, .5)]
    metal_lathe(p, "ferrule", prof + [(1.5, V_END, .3)], metal, sides=sides)


def tassel(p, outline, colours, name, half_t=3.5, angles=(0.7853982, 3.9269908), v_ref=868):
    """Two cloth streamers (plates at +/-45 degrees about the axis); outline = [(s, v)]; part guard."""
    for th, nm in zip(angles, ("A", "B")):
        B.prism(p, outline, th, half_t,
                lambda s, v, side: ramp(colours, clamp(.62 - .3 * (v_ref - v) / 100 + .12 * side)), name + nm)


class Trace:
    """Maps pixels of a cropped drawing to build millimetres: the drawing's spear tip row maps to V_TIP, the butt end row
    to V_END, one scale for both axes, axis_x = the haft axis column. The tables of each weapon module are therefore
    plain pixel readings of the crop, side by side with the render in the scratchpad comparison image."""

    def __init__(self, tip_y, butt_y, axis_x):
        self.tip_y, self.axis_x = tip_y, axis_x
        self.k = (V_TIP - V_END) / (butt_y - tip_y)

    def v(self, y):
        return V_TIP - (y - self.tip_y) * self.k

    def u(self, x):
        return (x - self.axis_x) * self.k

    def r(self, px):
        return px * self.k

    def st(self, y, xl, xr, h):
        """Head station (v, uL, uR, half thickness mm) from a pixel row and the left/right edge columns."""
        return (self.v(y), self.u(xl), self.u(xr), h)

    def prof(self, rows):
        """Lathe profile [(radius px, row y, tone)] -> [(radius mm, v mm, tone)]."""
        return [(self.r(r), self.v(y), t) for r, y, t in rows]

    def pts(self, rows):
        """Plate outline [(x px, y px)] -> [(u mm, v mm)]."""
        return [(self.u(x), self.v(y)) for x, y in rows]


def traced_provenance(source, note=""):
    return ("traced BY EYE after a drawing on the owner's private RobelioR design sheets (" + source + "); the module never "
            "reads the sheet: the outline and colour regions were read as pixel positions of a crop (kept outside the "
            "repository) into the numeric tables of this module (Trace in _spear.py) and painted as vertex colours; "
            "the sheet and the crop are not part of the repository" + note)


def original_provenance(why):
    return ("original design in the owner-accepted traced toy style (painted vertex-colour gradients); " + why +
            "; no drawing of the owner's sheets shows this weapon, so none was followed and no pixel of any sheet is used")
