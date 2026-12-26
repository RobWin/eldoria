"""Cow fur surface (creatures-cow-v1): a plain ginger Highland coat without patches and with long shaggy hair; the
shingled broad tufts of the body (about 160 overlapping, rounded, lying against the surface) (and the leg and tail tufts) grow straight down (growth override), muzzle and horns keep their
own colour, black hooves, nostrils and eyes. Texels are coarse (6-7 mm): strands are thinned to about one texel.
Own work (engine: fur_farm.py)."""
import sys

import numpy as np

import fur_farm as FF
import fur_species as FS

ASSET_ID = "creatures-cow-v1"
SRC = "assets/source/creatures-cow-v1.blend"
PREFIX = "Cow_"
MATERIAL = "Cow_Fur"
ROOT_PART = "Torso"
CHANNELS = ["coat", "muzzle", "feat", "horn"]
CRISP = {"feat": (0.4, 0.8), "horn": (0.5, 1.0)}
SIGMA = {"coat": 0.05, "muzzle": 0.015, "feat": 0.0, "horn": 0.0}
PART_DENSITY = {"Head": 1.2, "Torso": 1.1, "Tail1": 0.8, "Tail2": 0.9}
LEG_DENSITY = 0.95
NORMAL_STRENGTH = 3.2
RAGGED = 0.1
CALM = 0.35
STRAND = (1.5, 0.62)
ST = {"clump": (36, 10), "strand": (13, 2.4), "fine": (7, 1.4), "fine2": (3.6, 0.9), "big": 0.2, "mott": 0.05,
      "gain": 0.75, "tip": 0.7, "under": 0.35}
PAL = {"coat": (172, 92, 40), "muzzle": (190, 140, 120), "feat": (30, 24, 20), "horn": (226, 210, 174)}
CONSUME = "Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of assets/source/creatures-cow-v1-fur.blend (same names and positions as the flat source)"
MAT = {"Cow_Coat": "coat", "Cow_CoatLight": "coat", "Cow_CoatDark": "coat", "Cow_Muzzle": "muzzle", "Cow_Black": "feat",
       "Cow_Horn": "horn"}


def classify(part, mat, ext, cen):
    return MAT[mat]


def growth(c):
    """Hanging tufts (small components of body, legs and tail) grow straight down; the body hair falls down and back."""
    g, pn, other = c["g"].copy(), c["pn"], c["other"]
    DOWN, BACK = c["DOWN"], c["BACK"]
    body = pn == "Torso"
    g[body] = BACK * 0.3 + DOWN
    lock = other & (body | np.char.startswith(pn, "UpperLeg") | np.char.startswith(pn, "LowerLeg")
                    | np.char.startswith(pn, "Tail"))
    g[lock] = DOWN
    return g / (np.linalg.norm(g, axis=1, keepdims=True) + 1e-9)


def strand_mul(c):
    shag = (c["pn"] != "Head").astype(np.float32)
    return 1 + 0.9 * shag, 1.0


def surface(col, h, r, nz, c):
    # long hair: dark gaps between the locks, lighter hair tips, no patches
    g = FS.sstep(nz["clump"], 0.55, 0.9) * c["fw"][:, 0]
    col = col * (1 - 0.18 * (1 - FS.sstep(nz["clump"], 0.2, 0.55))[:, None] * c["fw"][:, :1])
    return col * (1 + 0.1 * g)[:, None], h, r


fur_maps = FF.make_fur_maps(sys.modules[__name__])


def probes(L, tb):
    return {"back": (FF.pick(tb, "Torso", "coat", CHANNELS, 0.9, lambda p: p[:, 2]), 0.06),
            "flank": (FF.pick(tb, "Torso", "coat", CHANNELS, 0.9, lambda p: np.abs(p[:, 0])), 0.06),
            "hoof": (FF.pick(tb, "LowerLeg_FL", "feat", CHANNELS, 0.8, lambda p: -p[:, 2]), 0.07)}


def expect(p):
    if any(v["meanSrgb"] is None for v in p.values()):
        return ["a probe found no faces"]
    errs = []
    for k in ("back", "flank"):
        r, g, b = p[k]["meanSrgb"]
        if not (r > g > b and r - b > 0.25):
            errs.append(f"{k} is not ginger")
    return errs
