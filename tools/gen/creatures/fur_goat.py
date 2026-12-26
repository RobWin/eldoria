"""Goat fur surface (creatures-goat-v1): short brown coat, white patches and belly, dark dorsal/leg zones, pale horns
with growth rings, pink ear lining, amber eyes. Own work (engine: fur_farm.py)."""
import sys

import numpy as np

import fur_farm as FF
import fur_species as FS

ASSET_ID = "creatures-goat-v1"
SRC = "assets/source/creatures-goat-v1.blend"
PREFIX = "Goat_"
MATERIAL = "Goat_Fur"
ROOT_PART = "Torso"
CHANNELS = ["brown", "white", "dark", "pink", "eye", "feat", "horn"]
CRISP = {"eye": (0.15, 0.3), "feat": (0.4, 0.7), "horn": (0.55, 1.0)}
SIGMA = {"brown": 0.035, "white": 0.03, "dark": 0.025, "pink": 0.015, "eye": 0.0, "feat": 0.0, "horn": 0.0}
PART_DENSITY = {"Head": 1.4, "Torso": 1.0, "Tail1": 0.8, "Tail2": 0.8}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 2.6
RAGGED = 0.35
CALM = 0.6
STRAND = (0.9, 0.85)
ST = {"clump": (30, 10), "strand": (11, 2.0), "fine": (6, 1.2), "fine2": (3.4, 0.9), "big": 0.2, "mott": 0.06,
      "gain": 0.55, "tip": 0.7, "under": 0.25}
PAL = {"brown": (140, 90, 52), "white": (238, 230, 214), "dark": (74, 48, 34), "pink": (200, 138, 128),
       "eye": (214, 164, 40), "feat": (28, 22, 18), "horn": (172, 152, 120)}
CONSUME = "Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of assets/source/creatures-goat-v1-fur.blend (same names and positions as the flat source)"
MAT = {"Goat_Brown": "brown", "Goat_White": "white", "Goat_Dark": "dark", "Goat_Pink": "pink", "Goat_Eye": "eye",
       "Goat_Horn": "horn"}


def classify(part, mat, ext, cen):
    if mat == "Goat_Black":
        return "dark" if ext[0] > 0.1 and ext[1] > 0.04 else "feat"  # leg socks are soft, nose/pupils crisp
    return MAT[mat]


def surface(col, h, r, nz, c):
    P = c["P"]
    i = c["idx"]["horn"]
    w = FS.sstep(c["W"][:, i], 0.35, 0.6)
    ring = 0.5 + 0.5 * np.sin(P[:, 2] * 150 + P[:, 1] * 60 + (FS.iso(P, 0.02, 71) - 0.5) * 3)
    col = col * (1 - 0.0 * w[:, None])
    h = h * (1 - w) + (0.3 + 0.6 * ring) * w
    return col * (1 - 0.18 * (1 - ring) * w)[:, None], h, r


fur_maps = FF.make_fur_maps(sys.modules[__name__])


def probes(L, tb):
    return {"coat": (FF.pick(tb, "Torso", "brown", CHANNELS, 0.9, lambda p: p[:, 2]), 0.06),
            "belly": (FF.pick(tb, "Torso", "white", CHANNELS, 0.9, lambda p: -p[:, 2]), 0.06),
            "horn": (FF.pick(tb, "Head", "horn", CHANNELS, 0.9, lambda p: p[:, 2]), 0.03)}


def expect(p):
    if any(v["meanSrgb"] is None for v in p.values()):
        return ["a probe found no faces"]
    lum = lambda k: float(np.mean(p[k]["meanSrgb"]))  # noqa: E731
    errs = []
    if lum("belly") < lum("coat") + 0.15:
        errs.append("white zone is not paler than the coat")
    if lum("horn") < 0.3:
        errs.append("horn is too dark")
    return errs
