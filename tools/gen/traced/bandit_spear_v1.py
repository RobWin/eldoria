"""Bandit hunting spear, toy style (eldoria-weapon-toy-bandit-spear-v1): ORIGINAL design, replaces row SpearBandit.
A leaf-shaped steel head with a raised centre ridge on an iron socket, a short crossbar (boar-spear lugs) and two red cloth
streamers under the head, a plain wooden shaft with a leather-wrapped hand grip and an iron butt ferrule. Parts: blade =
head, guard = socket collar + lugs + streamers, grip = shaft, pommel = butt. Trace units are millimetres about the grip
origin. Y extents follow the WeaponDefs row (lengthStuds 4.8, gripOffsetStuds 2.0); bbox centred in X and Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-spear-v1"
YMIN, YTIP = B.extent(4.8, 2.0)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy hunting spear v1 (traced style, original design)", weapon_type="spear",
    race="bandit", v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), replaces_row="SpearBandit",
    provenance=B.PROVENANCE,
    frame="spear axis along Blender +Y (head up); Y extents from the WeaponDefs row (lengthStuds 4.8, gripOffsetStuds 2.0); leaf head, crossbar lugs and cloth streamers; bbox centred in X and Z",
    label="toy bandit-spear v1", extra_spec={
        "wiringNote": "width and thickness differ from the old mesh: meshSizeStuds in WeaponDefs.luau must change at wiring"})

STATIONS = [(880, -26, 26, 11), (905, -31, 31, 12), (950, -40, 40, 13), (1010, -46, 46, 13), (1070, -42, 42, 12),
            (1130, -30, 30, 10), (1190, -14, 14, 6)]
COLS = [(0.0, .15), (0.22, .65), (0.5, 1.0), (0.78, .65), (1.0, .15)]
TONES = [0.92, 0.52, 0.85, 0.34, 0.78]
PAINT = K.painter(B.STEEL, TONES, 880, 1190, grad=0.10, noise=0.05, seed=2.0)
STREAMER = [(20, 868), (46, 850), (60, 806), (48, 774), (30, 812)]


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (0, V_TIP, rgb("#F6FAFC")))
    with p.part("guard"):
        T.lathe(p, "socket", [(18, 856, (.4, .4, .4)), (26, 862, (.7, .6, .5)), (26, 886, (.8, .7, .6)), (20, 896, (.5, .4, .3))],
                lambda u, v, t, k: ramp(B.DULL, B.clamp(t[1] + .3 * u - .1)), smooth=False, sides=10)
        B.box(p, -72, 72, 866, 880, 8, lambda u, v, side: ramp(B.DULL, B.clamp(.55 - .25 * side * u / 72 + .05 * B.hn(u, v))),
              "lugs", bevel=5)
        for th, name in ((0.7853982, "tassA"), (3.9269908, "tassB")):
            B.prism(p, STREAMER, th, 3.5, lambda s, v, side: ramp(B.CLOTH, B.clamp(.62 - .3 * (868 - v) / 100 + .12 * side)), name)
    with p.part("grip"):
        def col(u, v, t, k):
            if -60 < v < 232:
                return mix(ramp(B.LEATHER, u * .6 - .1), rgb("#140A04"), .7 if t and abs(u) < .7 else 0)
            return ramp(B.PALE_WOOD, .5 + .3 * u + .06 * B.hn(k, v * .05))
        prof = [(15, 872, 0), (16, 700, 0), (17, 300, 0), (17, 236, 0)] + B.banded(19, 230, -60, 16, r_end=17) + [(17, -70, 0), (16, -88, 0)]
        T.lathe(p, "shaft", prof, col, groove=2.5, sides=12)
    with p.part("pommel"):
        T.lathe(p, "ferrule", [(17, -82, (.4, .4, .4)), (22, -90, (.7, .6, .5)), (21, -98, (.7, .6, .5)), (12, -106, (.5, .4, .3)),
                               (1.5, V_END, (.3, .3, .3))],
                lambda u, v, t, k: ramp(B.DULL, B.clamp(t[1] + .3 * u - .1)), smooth=False, sides=10)
