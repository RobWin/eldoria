"""Hen fur surface (creatures-hen-v1): brown feathers with directional overlapping scales, buff neck and head, dark
layered wing and tail feathers, red comb and wattle, yellow beak and scaly legs, black eyes. Own work (fur_farm.py)."""
import sys

import numpy as np

import fur_farm as FF
import fur_species as FS

ASSET_ID = "creatures-hen-v1"
SRC = "assets/source/creatures-hen-v1.blend"
PREFIX = "Hen_"
MATERIAL = "Hen_Fur"
PARTS = FF.BIRD_PARTS
ROOT_PART = "Body"
PART_DENSITY = {"Body": 1.0, "Neck": 1.1, "Head": 1.5, "Tail": 1.0, "Wing_L": 1.0, "Wing_R": 1.0, "UpperLeg_L": 0.9,
                "UpperLeg_R": 0.9, "Foot_L": 1.2, "Foot_R": 1.2}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 3.0
CONSUME = "Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of assets/source/creatures-hen-v1-fur.blend (same names and positions as the flat source)"
CHANNELS = ["coat", "light", "dark", "red", "yellow", "feat"]
CRISP = {"red": (0.45, 1.0), "yellow": (0.4, 1.0), "feat": (0.1, 0.5)}
SIGMA = {"coat": 0.02, "light": 0.02, "dark": 0.012, "red": 0.0, "yellow": 0.0, "feat": 0.0}
RAGGED = 0.3
CALM = 0.3
STRAND = (0.6, 0.7)
ST = {"clump": (24, 8), "strand": (9, 1.8), "fine": (5, 1.1), "fine2": (3, 0.8), "big": 0.15, "mott": 0.05,
      "gain": 0.3, "tip": 0.3, "under": 0.1}
PAL = {"coat": (150, 84, 46), "light": (196, 134, 76), "dark": (84, 48, 34), "red": (196, 40, 36),
       "yellow": (222, 170, 62), "feat": (22, 16, 14)}
MAT = {"Hen_Coat": "coat", "Hen_Light": "light", "Hen_Dark": "dark", "Hen_Red": "red", "Hen_Yellow": "yellow",
       "Hen_Black": "feat"}
SIZES = {"*": (0.024, 0.022), "Wing": (0.05, 0.02), "Tail": (0.06, 0.02), "Head": (0.012, 0.012)}


def classify(part, mat, ext, cen):
    return MAT[mat]


def growth(c):
    return FF.bird_growth(c, 0.3)


def post(col, h, r, c):
    col, h = FF.feathers(c, col, h, SIZES, 1.0)
    leg = (np.char.startswith(c["pn"], "Foot") | np.char.startswith(c["pn"], "UpperLeg")) * 1.0
    return (*FF.leg_scales(c, col, h, leg * FS.sstep(c["W"][:, c["idx"]["yellow"]], 0.3, 0.6)), r)


fur_maps = FF.make_fur_maps(sys.modules[__name__])


def probes(L, tb):
    return {"back": (FF.pick(tb, "Body", "coat", CHANNELS, 0.9, lambda p: p[:, 2]), 0.05),
            "comb": (FF.pick(tb, "Head", "red", CHANNELS, 0.9, lambda p: p[:, 2]), 0.05),
            "beak": (FF.pick(tb, "Head", "yellow", CHANNELS, 0.9, lambda p: -p[:, 1]), 0.05)}


def expect(p):
    if any(v["meanSrgb"] is None for v in p.values()):
        return ["a probe found no faces"]
    errs = []
    r, g, b = p["comb"]["meanSrgb"]
    if not (r > 0.4 and r > 2 * g):
        errs.append("comb is not red")
    r, g, b = p["back"]["meanSrgb"]
    if not (r > g > b):
        errs.append("back is not brown")
    return errs
