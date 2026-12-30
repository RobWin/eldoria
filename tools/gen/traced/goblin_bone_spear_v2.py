"""Goblin bone toy spear (eldoria-weapon-toy-goblin-bone-spear-v2): ORIGINAL design, replaces row SpearGoblin. A thick
serrated head carved from a big bone shard, lashed with twine and dirty rag strips to a knobbly crooked haft with a rag-wrapped
grip and a small bone knob at the butt. Parts: blade = bone head, guard = twine lashings + rags, grip = haft, pommel = bone
knob. Millimetres about the grip origin; Y extents from the WeaponDefs row.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _spear as S  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-goblin-bone-spear-v2"
CONFIG = S.config(ASSET_ID, "Goblin toy bone spear v2 (traced style, original design)", "goblin", "SpearGoblin", "toy goblin-bone-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; serrated bone head, twine and rag lashings, knobbly haft, bone knob; bbox centred in X and Z")

TWINE = [(0.0, "#2A1E0E"), (0.4, "#5A4424"), (0.75, "#8E7242"), (1.0, "#B89A62")]
RAG = [(0.0, "#1E2A12"), (0.3, "#4A5A22"), (0.6, "#7C8C36"), (0.85, "#A8B454"), (1.0, "#CAD27C")]
SICK_WOOD = [(0.0, "#2A2216"), (0.3, "#4E4228"), (0.6, "#7A6A44"), (0.85, "#9E8C60"), (1.0, "#B8A678")]
# jagged outline: wide teeth alternate with narrow gaps
STATIONS = [(880, -14, 14, 13), (905, -36, 36, 15), (930, -20, 20, 13), (955, -42, 42, 15), (985, -22, 22, 13),
            (1015, -38, 38, 14), (1050, -20, 20, 12), (1095, -28, 28, 11), (1150, -17, 17, 8), (1195, -7, 7, 5)]
COLS = [(0.0, .35), (0.3, .88), (0.5, 1.0), (0.7, .88), (1.0, .35)]
TONES = [0.9, 0.55, 0.75, 0.4, 0.85]


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, B.BONE, 880, 1195, seed=7.0, grad=0.08, noise=0.10)
    with p.part("guard"):
        for v0, nm in ((852, "twineA"), (866, "twineB"), (880, "twineC")):
            S.metal_lathe(p, nm, [(21, v0, .3), (24, v0 + 3, .75), (21, v0 + 7, .4)], TWINE, sides=10, smooth=False)
        for th, nm in ((0.7853982, "ragA"), (3.9269908, "ragB"), (5.4977871, "ragC")):
            B.prism(p, [(18, 862), (44, 842), (56, 790), (40, 764), (30, 800), (14, 810)] if nm != "ragC" else
                    [(16, 862), (34, 846), (30, 800), (20, 824)], th, 3.0,
                    lambda s, v, side: ramp(RAG, B.clamp(.55 - .3 * (862 - v) / 100 + .1 * side)), nm)
    with p.part("grip"):
        def wrap(u, v, t, k):
            return mix(ramp(RAG, u * .4 + .3), rgb("#1A200C"), .55 if t and abs(u) < .7 else 0)
        S.shaft(p, SICK_WOOD, r=16.0, top=860, wrap_col=wrap, bumps=((620, 5.0), (470, 4.5), (360, 5.0)),
                bump_col=lambda u, v, t, k: ramp(SICK_WOOD, .15 + .2 * u))
    with p.part("pommel"):
        S.ferrule(p, B.BONE, [(16, -82, .5), (23, -90, .85), (24, -97, .8), (14, -105, .55)])
