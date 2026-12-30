"""Human hatchet, toy style, second draft (eldoria-weapon-toy-human-hatchet-v2): ORIGINAL design (no sheet drawing), replaces the v1 mesh for
row AxeHumanHatchet (v1 stays as it is). 2.8 studs (Y -0.112 / 0.672 m). The owner found the toy axes too long with heads too small and
hafts too thin: the haft is 1.4x thicker and the head far larger (wide head from 232 mm, 56% of the length; the old clearance spans no
longer apply, the built numbers are reported in the spec as headFit). The width cap is raised from 0.448 m to 1.0 m on the owner's chat wish "da muss die Schneideklinge deutlich größer werden"; this
head is 388 mm wide, below the old cap, so it did not need the raise.
OUTLINE REDRAW 2026-12-28 (the first big head was a grey round lump): a clear bearded-axe silhouette (hooked beard with a concave
underside, flat edge 310 mm from the haft with a wide bright ground bevel, pointed toe, small square poll of 82 mm at u -74).
Cutting edge on build -Z (right in the front view), poll on +Z; one-handed. Millimetres about the grip origin, u = -build Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-hatchet-v2"
V_END, V_TIP = -112.0, 672.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Human toy hatchet v2 (traced style, original design)", weapon_type="axe", race="human",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-hatchet-v3", replaces_row="AxeHumanHatchet",
    supersedes="eldoria-weapon-toy-human-hatchet-v1",
    supersedes_note="v1 head started at 452 mm and was 154 mm wide, 220 mm long, haft radius 17-19 mm; v2 big-head rework: head starts at 232 mm, 388 mm wide, haft radius x1.4; outline redrawn as a bearded axe with a small poll and a bright flat edge; length 2.8 studs",
    provenance=B.PROVENANCE, centre_z=False, width_cap=1.0,
    frame="haft along Blender +Y (head up), width along Z, thickness along X; cutting edge (bit) on build -Z (right in the front view), flat poll on +Z; one-handed",
    label="toy human-hatchet v2", extra_spec={
        "hands": 1, "handsStatus": "as the row AxeHumanHatchet",
        "wiringNote": "width and thickness differ from v1: meshSizeStuds in WeaponDefs.luau must change at wiring",
        "widthCapNote": "width_cap raised from 0.448 m to 1.0 m on the owner's chat wish \"da muss die Schneideklinge deutlich größer werden\"; this head is 388 mm wide, below the old cap, so the raise was not needed here"})

# OUTLINE REDRAW 2026-12-28 (the first big head was a grey round lump): a clear BEARDED-AXE silhouette. Rows (v, uL, uR, h), u = -build Z,
# the edge is on the right (u > 0 = build -Z): a long beard hooking down to a point at v 232, a scooped concave underside sweeping in to the
# haft, a flat straight edge (u ~ 310, v 340..560), a pointed toe at the top and a small square poll behind the eye (u -74, 82 mm tall). h = half thickness,
# thicker (30) at the eye so that the haft (radius 27) does not poke through the faces.
STATIONS = [
    (322, 300, 328, 6), (342, 290, 344, 7), (370, 268, 356, 9), (404, 222, 362, 11), (438, 150, 364, 15),
    (466, 70, 365, 22), (492, -22, 366, 28), (508, -56, 366, 31), (528, -64, 368, 33), (588, -64, 368, 33),
    (608, -56, 366, 31), (624, -34, 362, 29), (638, 20, 358, 22), (646, 150, 352, 12), (654, 250, 346, 8), (664, 304, 340, 6),
    (672, 322, 334, 4)]
# columns: poll side thick, steel body with a stepped raised panel (thick, then a shoulder down), a crisp ground bevel at the edge
COLS = [(0.0, .88), (0.10, 1.0), (0.36, .98), (0.40, .80), (0.62, .74), (0.72, .6), (0.80, .40), (0.835, .34), (0.93, .13), (1.0, .03)]
TONES = [0.26, 0.34, 0.44, 0.30, 0.50, 0.52, 0.52, 0.90, 0.98, 1.0]
HATCHET_STEEL = [(0.0, "#1B2128"), (0.3, "#46525F"), (0.55, "#7B8997"), (0.8, "#B6C4D0"), (1.0, "#F4F9FC")]
PAINT = K.painter(HATCHET_STEEL, TONES, 322, 672, grad=0.03, noise=0.035, seed=4.0)


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (328, 672 + 1.5, rgb("#EEF4F6")))
    with p.part("guard"):
        T.lathe(p, "collar", [(30, 184, (.4, .4, .4)), (40, 194, (.7, .6, .5)), (40, 214, (.7, .6, .5)), (30, 224, (.4, .4, .4))],
                lambda u, v, t, k: ramp(B.DULL, B.clamp(t[1] + .3 * u - .15)), flat=0.85, smooth=False, sides=10)
    with p.part("guard"):
        T.lathe(p, "brass", [(30, 452, (.4, .4, .4)), (42, 462, (.7, .6, .5)), (42, 482, (.7, .6, .5)), (30, 492, (.4, .4, .4))],
                lambda u, v, t, k: ramp(B.DULL, B.clamp(t[1] + .3 * u - .15)), flat=0.85, smooth=False, sides=10)
    with p.part("grip"):
        def col(u, v, t, k):
            if -30 < v < 150:
                return A.mix(ramp(B.LEATHER, u * .6 - .1), rgb("#140A04"), .7 if t and abs(u) < .7 else 0)
            return ramp(B.WOOD, .55 + .3 * u + .05 * B.hn(k, v * .05))
        prof = [(18, 648, 0), (19, 640, 0), (19, 600, 0), (22, 470, 0), (19, 380, 0), (17, 260, 0), (17, 160, 0)] + B.banded(20, 150, -30, 15, r_end=18) + \
               [(18, -40, 0), (22, -66, 0)]
        T.lathe(p, "haft", [(r * 1.4, v, t) for r, v, t in prof], col, flat=0.82, groove=2.5, sides=12)
    A.butt(p, V_END, 20, B.WOOD, [(20, -60, .5), (30, -76, .8), (30, -92, .8), (20, -106, .6)], sides=12, thick=1.25)
    A.head_report(p, ASSET_ID, A.HARD_1H, V_END, V_TIP, CONFIG.extra_spec)
