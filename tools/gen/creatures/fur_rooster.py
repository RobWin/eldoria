"""Rooster fur surface (creatures-rooster-v1): chestnut-red body, golden hackle on neck and head, dark green-black
iridescent breast, tail and wing bars, red comb, yellow beak and scaly legs. Directional overlapping feather scales and
layered long wing/tail feathers. Own work (fur_farm.py)."""
import sys

import numpy as np

import fur_farm as FF
import fur_species as FS

ASSET_ID = "creatures-rooster-v1"
SRC = "assets/source/creatures-rooster-v1.blend"
PREFIX = "Rooster_"
MATERIAL = "Rooster_Fur"
PARTS = FF.BIRD_PARTS
ROOT_PART = "Body"
PART_DENSITY = {"Body": 1.0, "Neck": 1.1, "Head": 1.5, "Tail": 1.0, "Wing_L": 1.0, "Wing_R": 1.0, "UpperLeg_L": 0.9,
                "UpperLeg_R": 0.9, "Foot_L": 1.2, "Foot_R": 1.2}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 3.0
CONSUME = "Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of assets/source/creatures-rooster-v1-fur.blend (same names and positions as the flat source)"
CHANNELS = ["coat", "gold", "dark", "red", "yellow", "feat"]
CRISP = {"red": (0.45, 1.0), "yellow": (0.4, 1.0), "feat": (0.1, 0.5)}
SIGMA = {"coat": 0.02, "gold": 0.015, "dark": 0.012, "red": 0.0, "yellow": 0.0, "feat": 0.0}
RAGGED = 0.3
CALM = 0.3
STRAND = (0.6, 0.7)
ST = {"clump": (24, 8), "strand": (9, 1.8), "fine": (5, 1.1), "fine2": (3, 0.8), "big": 0.15, "mott": 0.05,
      "gain": 0.3, "tip": 0.3, "under": 0.1}
PAL = {"coat": (140, 48, 28), "gold": (228, 142, 38), "dark": (28, 54, 46), "red": (200, 34, 30),
       "yellow": (222, 170, 62), "feat": (20, 14, 12)}
MAT = {"Rooster_Coat": "coat", "Rooster_Gold": "gold", "Rooster_Dark": "dark", "Rooster_Red": "red",
       "Rooster_Yellow": "yellow", "Rooster_Black": "feat"}
SIZES = {"*": (0.026, 0.024), "Neck": (0.03, 0.01), "Wing": (0.055, 0.02), "Tail": (0.09, 0.022),
         "Head": (0.012, 0.012)}


def classify(part, mat, ext, cen):
    return MAT[mat]


def growth(c):
    return FF.bird_growth(c, 0.45)


def post(col, h, r, c):
    col, h = FF.feathers(c, col, h, SIZES, 1.0)
    pn, P = c["pn"], c["P"]
    d = c["fw"][:, 2]
    sheen = np.clip(0.5 + 0.5 * np.sin(P[:, 2] * 40 + P[:, 1] * 25), 0, 1)  # green-blue iridescence on the dark parts
    irid = np.array([34, 96, 80], np.float32) / 255 * sheen[:, None] + np.array([24, 40, 70], np.float32) / 255 * (1 - sheen)[:, None]
    col = col * (1 - 0.55 * d[:, None]) + irid * 0.55 * d[:, None] * (1 + 0.8 * (col.mean(1, keepdims=True) * 3))
    r = r * (1 - 0.4 * d)
    leg = (np.char.startswith(pn, "Foot") | np.char.startswith(pn, "UpperLeg")) * 1.0
    col, h = FF.leg_scales(c, col, h, leg * FS.sstep(c["W"][:, c["idx"]["yellow"]], 0.3, 0.6))
    return col, h, r


fur_maps = FF.make_fur_maps(sys.modules[__name__])


def probes(L, tb):
    return {"tail": (FF.pick(tb, "Tail", "dark", CHANNELS, 0.9, lambda p: p[:, 1]), 0.05),
            "hackle": (FF.pick(tb, "Neck", "gold", CHANNELS, 0.9, lambda p: p[:, 2]), 0.05),
            "comb": (FF.pick(tb, "Head", "red", CHANNELS, 0.9, lambda p: p[:, 2]), 0.05)}


def expect(p):
    if any(v["meanSrgb"] is None for v in p.values()):
        return ["a probe found no faces"]
    errs = []
    t = p["tail"]["meanSrgb"]
    if not (np.mean(t) < 0.3 and t[1] >= t[0]):
        errs.append("tail is not dark green-black")
    r, g, b = p["hackle"]["meanSrgb"]
    if not (r > g > b and r > 0.5):
        errs.append("hackle is not golden")
    if not p["comb"]["meanSrgb"][0] > 0.4:
        errs.append("comb is not red")
    return errs
