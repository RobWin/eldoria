"""Orc toy barbed spear (eldoria-weapon-toy-orc-barbed-spear-v2), traced after the orc-sheet spear (private sheet-16, panel
"Ausruestung (Beispiele)", the upright spear between the mace and the bow). Replaces row SpearOrc.

Drawing (crop 420 x 1050 px, tip row 40, butt row 1020, axis column 205, all tables below in those pixels): a tall pale-steel
arrow head with a centre ridge, a swept hook barb on the left, a gold collar ring, a short grey steel sleeve, a plain orange-brown haft
with two gold-brown bands near the butt and a gold cone butt with a pointed finial. The drawing has no wrapped grip and no
lashing, so none is modelled. Parts: blade = head, guard = collar + sleeve, grip = haft + bands, pommel = cone butt.
Y extents from the WeaponDefs row (S.Trace maps the drawing rows onto them).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _spear as S  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-barbed-spear-v2"
CONFIG = S.config(ASSET_ID, "Orc toy barbed spear v2 (traced, orc-sheet spear)", "orc", "SpearOrc", "toy orc-barbed-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; steel arrow head with a left hook barb, gold collar, steel sleeve, plain haft with two bands, gold cone butt; bbox centred in X and Z",
                  provenance=S.traced_provenance("sheet-16 orc character sheet, panel Ausruestung, spear"))

TR = S.Trace(tip_y=40, butt_y=1020, axis_x=205)
STEEL = [(0.0, "#2E323C"), (0.3, "#6C707C"), (0.6, "#A4A6B0"), (0.85, "#C8CAD2"), (1.0, "#E2E4E8")]
HAFT = [(0.0, "#3A1808"), (0.3, "#6E3414"), (0.6, "#9A5226"), (0.85, "#B8703A"), (1.0, "#D08A52")]
LEATHER_BAND = [(0.0, "#3A2410"), (0.4, "#6E4A26"), (0.75, "#A07844"), (1.0, "#C8A266")]
# head rows (y, xl, xr, half thickness mm), bottom to top; barb tip rows 340 (left hook) and the shoulder at 288
STATIONS = [TR.st(*r) for r in [(405, 190, 222, 10), (356, 190, 222, 10), (340, 141, 236, 10), (305, 146, 262, 11),
                                 (288, 151, 269, 11), (215, 166, 249, 11), (140, 183, 230, 10), (90, 194, 217, 8)]]
COLS = [(0.0, .12), (0.25, .65), (0.5, 1.0), (0.75, .65), (1.0, .12)]
TONES = [0.82, 0.92, 0.70, 0.34, 0.22]  # left face light, right face darker (drawing: light from the left)
# gold collar ring (r px, row y, tone) and the steel sleeve below it
COLLAR = [(34, 376, .4), (46, 379, .7), (47, 392, 1.0), (45, 410, .8), (34, 414, .5)]
SLEEVE = [(25, 413, .5), (28, 418, .75), (28, 460, .6), (30, 465, .35), (30, 474, .3)]
GRIP_BAND = [(37, 96, .3), (45, 92, .8), (46, 88, .95), (46, 12, .95), (45, 8, .8), (37, 4, .3)]  # band rows 870..935 of the drawing
BUTT = [(36, -77.5, .5), (50, -80, .8), (56, -90, .9), (52, -97, .8), (30, -106, .55), (8, -111, .4)]


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, STEEL, STATIONS[0][0], S.V_TIP, seed=2.0, grad=0.08, noise=0.03)
    with p.part("guard"):
        S.metal_lathe(p, "collar", TR.prof(COLLAR), T.GOLD, sides=14)
        S.metal_lathe(p, "sleeve", TR.prof(SLEEVE), B.DULL, sides=14)
    with p.part("grip"):
        S.shaft(p, HAFT, r=TR.r(27), top=TR.v(472), plain=True, sides=14)
        S.metal_lathe(p, "band", [(r, v, t) for r, v, t in GRIP_BAND], LEATHER_BAND, sides=14)
    with p.part("pommel"):
        S.ferrule(p, T.GOLD, BUTT, sides=14)
