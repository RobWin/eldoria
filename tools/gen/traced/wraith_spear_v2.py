"""Wraith toy spear (eldoria-weapon-toy-wraith-spear-v2): ORIGINAL design, replaces row SpearWraith. A tall ragged blade of
cold grey-green steel with torn notched edges and a pale spectral ridge, flanked by two curved horn prongs, on a bone-grey socket
with a cold cyan gem and tattered shroud rags, a bleached haft with a rag-wrapped grip and a pointed grey butt. Parts: blade =
ragged head, guard = socket + horn prongs + gem + rags, grip = haft, pommel = butt. Millimetres about the grip origin.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _blade4 as K  # noqa: E402
import _bandit as B  # noqa: E402
import _spear as S  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-wraith-spear-v2"
CONFIG = S.config(ASSET_ID, "Wraith toy spear v2 (traced style, original design)", "undead", "SpearWraith", "toy wraith-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; tall ragged blade, two curved horn prongs, cyan gem, shroud rags; bbox centred in X and Z")

GHOST = [(0.0, "#141C20"), (0.25, "#34505A"), (0.5, "#66949C"), (0.75, "#A4D0CC"), (1.0, "#E6FFF4")]
BONE_GREY = [(0.0, "#2A2C2A"), (0.3, "#5C6060"), (0.6, "#8E9490"), (0.85, "#B8C0BC"), (1.0, "#DCE4DE")]
SHROUD = [(0.0, "#1A2022"), (0.3, "#3A4A4E"), (0.6, "#627A7C"), (0.85, "#8CA6A4"), (1.0, "#B8D0CC")]
CYAN = [(0.0, "#0A3C46"), (0.3, "#1496A8"), (0.6, "#46D4E0"), (0.85, "#9AF4F4"), (1.0, "#E8FFFF")]
# ragged outline: torn notches
STATIONS = [(880, -14, 14, 9), (915, -30, 30, 10), (940, -20, 20, 9), (985, -34, 34, 10), (1020, -22, 22, 8),
            (1065, -32, 32, 9), (1100, -18, 18, 7), (1145, -22, 22, 6), (1185, -9, 9, 4)]
COLS = [(0.0, .10), (0.3, .65), (0.5, 1.0), (0.7, .65), (1.0, .10)]
TONES = [0.8, 0.45, 0.9, 0.3, 0.7]
HORN = [(18, 880), (48, 886), (78, 920), (92, 976), (96, 1030), (80, 996), (60, 950), (36, 918), (20, 904)]


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, GHOST, 880, 1185, seed=11.0, grad=0.14, noise=0.07, tip_col=rgb("#F2FFF8"))
    with p.part("guard"):
        S.metal_lathe(p, "socket", [(15, 830, .4), (23, 838, .6), (23, 862, .8), (18, 880, .6), (12, 890, .5)], BONE_GREY, sides=10)
        for th, nm in ((0.0, "hornA"), (math.pi, "hornB")):
            B.prism(p, HORN, th, 3.5, lambda s, v, side: ramp(GHOST, B.clamp(.25 + .5 * (v - 880) / 150 + .12 * side)), nm)
        K.pyramid(p, (0, 852), 9, 12, 21.5, 29, ramp(CYAN, .3), ramp(CYAN, .95), "gem")
        S.tassel(p, [(16, 846), (44, 830), (54, 770), (44, 722), (34, 764), (24, 740), (14, 790)], SHROUD, "rag", v_ref=846)
    with p.part("grip"):
        def wrap(u, v, t, k):
            return mix(ramp(SHROUD, u * .4 + .3), rgb("#10181A"), .5 if t and abs(u) < .7 else 0)
        S.shaft(p, BONE_GREY, r=14.5, top=840, wrap_col=wrap)
    with p.part("pommel"):
        S.ferrule(p, BONE_GREY, [(15.5, -82, .5), (19, -88, .75), (15, -97, .6), (6, -105, .4)])
