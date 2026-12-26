"""Goose fur surface (creatures-goose-v1): white-grey feathers with directional overlapping scales, barred grey
wings, pale tail, orange beak and feet (scaly), black eyes. Own work (fur_farm.py)."""
import sys

import numpy as np

import fur_farm as FF
import fur_species as FS

ASSET_ID = "creatures-goose-v1"
SRC = "assets/source/creatures-goose-v1.blend"
PREFIX = "Goose_"
MATERIAL = "Goose_Fur"
PARTS = FF.BIRD_PARTS
ROOT_PART = "Body"
PART_DENSITY = {"Body": 1.0, "Neck": 1.1, "Head": 1.5, "Tail": 1.0, "Wing_L": 1.0, "Wing_R": 1.0, "UpperLeg_L": 0.9,
                "UpperLeg_R": 0.9, "Foot_L": 1.2, "Foot_R": 1.2}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 3.0
CONSUME = "Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of assets/source/creatures-goose-v1-fur.blend (same names and positions as the flat source)"
CHANNELS = ["grey", "bar", "greydark", "pale", "orange", "pink", "feat"]
CRISP = {"orange": (0.4, 1.0), "pink": (0.4, 1.0), "feat": (0.1, 0.5)}
SIGMA = {"grey": 0.02, "bar": 0.012, "greydark": 0.012, "pale": 0.02, "orange": 0.0, "pink": 0.0, "feat": 0.0}
RAGGED = 0.3
CALM = 0.3
STRAND = (0.6, 0.7)
ST = {"clump": (24, 8), "strand": (9, 1.8), "fine": (5, 1.1), "fine2": (3, 0.8), "big": 0.15, "mott": 0.05,
      "gain": 0.25, "tip": 0.3, "under": 0.1}
PAL = {"grey": (176, 166, 152), "bar": (200, 190, 172), "greydark": (112, 100, 88), "pale": (236, 230, 218),
       "orange": (236, 124, 34), "pink": (232, 132, 60), "feat": (22, 18, 16)}
MAT = {"Goose_Grey": "grey", "Goose_Bar": "bar", "Goose_GreyDark": "greydark", "Goose_Pale": "pale",
       "Goose_Orange": "orange", "Goose_Pink": "pink", "Goose_Black": "feat"}
SIZES = {"*": (0.03, 0.028), "Neck": (0.035, 0.014), "Wing": (0.07, 0.026), "Tail": (0.06, 0.025),
         "Head": (0.014, 0.014)}


def classify(part, mat, ext, cen):
    return MAT[mat]


def growth(c):
    return FF.bird_growth(c, 0.0)


def post(col, h, r, c):
    col, h = FF.feathers(c, col, h, SIZES, 1.0)
    pn = c["pn"]
    leg = (np.char.startswith(pn, "Foot") | np.char.startswith(pn, "UpperLeg")) * 1.0
    m = leg * FS.sstep(c["W"][:, c["idx"]["pink"]], 0.3, 0.6)
    col, h = FF.leg_scales(c, col, h, m, 0.009)
    return col, h, r


fur_maps = FF.make_fur_maps(sys.modules[__name__])


def probes(L, tb):
    return {"pale": (FF.pick(tb, "Body", "pale", CHANNELS, 0.9, lambda p: p[:, 2]), 0.05),
            "wing": (FF.pick(tb, "Wing_L", "greydark", CHANNELS, 0.9, lambda p: np.abs(p[:, 0])), 0.05),
            "beak": (FF.pick(tb, "Head", "orange", CHANNELS, 0.9, lambda p: -p[:, 1]), 0.05)}


def expect(p):
    if any(v["meanSrgb"] is None for v in p.values()):
        return ["a probe found no faces"]
    errs = []
    if np.mean(p["pale"]["meanSrgb"]) < np.mean(p["wing"]["meanSrgb"]) + 0.1:
        errs.append("body is not paler than the wing")
    r, g, b = p["beak"]["meanSrgb"]
    if not (r > 0.5 and r > 1.5 * b):
        errs.append("beak is not orange")
    return errs
