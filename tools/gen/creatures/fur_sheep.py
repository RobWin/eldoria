"""Sheep fur surface (creatures-sheep-v1): cream wool curls on body, tail and upper legs; face, muzzle and lower legs keep
their own dark colour with short hair; amber eyes, dark hooves. Own work (engine: fur_farm.py)."""
import sys

import numpy as np

import fur_farm as FF
import fur_species as FS

ASSET_ID = "creatures-sheep-v1"
SRC = "assets/source/creatures-sheep-v1.blend"
PREFIX = "Sheep_"
MATERIAL = "Sheep_Fur"
ROOT_PART = "Torso"
CHANNELS = ["wool", "face", "muzzle", "eye", "feat", "hoof"]
CRISP = {"eye": (0.15, 0.3), "feat": (0.4, 0.7), "hoof": (0.5, 1.0)}
SIGMA = {"wool": 0.03, "face": 0.012, "muzzle": 0.012, "eye": 0.0, "feat": 0.0, "hoof": 0.0}
PART_DENSITY = {"Head": 1.5, "Torso": 1.1, "Tail1": 0.8, "Tail2": 0.8}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 3.4
RAGGED = 0.15
CALM = 0.2
STRAND = (0.8, 0.8)
ST = {"clump": (30, 10), "strand": (10, 2.2), "fine": (6, 1.3), "fine2": (3.4, 0.9), "big": 0.2, "mott": 0.06,
      "gain": 0.18, "tip": 0.15, "under": 0.1}
PAL = {"wool": (232, 220, 194), "face": (78, 62, 52), "muzzle": (108, 88, 74), "eye": (206, 152, 48),
       "feat": (20, 16, 14), "hoof": (38, 32, 28)}
CONSUME = "Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of assets/source/creatures-sheep-v1-fur.blend (same names and positions as the flat source)"
MAT = {"Sheep_Wool": "wool", "Sheep_Face": "face", "Sheep_Muzzle": "muzzle", "Sheep_Eye": "eye",
       "Sheep_Black": "feat", "Sheep_Hoof": "hoof"}


def classify(part, mat, ext, cen):
    return MAT[mat]


def surface(col, h, r, nz, c):
    P, w = c["P"], c["fw"][:, 0]
    r1 = 1 - np.abs(2 * FS.iso(P, 0.034, 51) - 1)
    r2 = 1 - np.abs(2 * FS.iso(P, 0.019, 52) - 1)
    r3 = 1 - np.abs(2 * FS.iso(P, 0.010, 53) - 1)
    curl = np.clip(0.5 * r1 + 0.32 * r2 + 0.18 * r3, 0, 1) ** 1.6
    shade = 0.8 + 0.26 * curl
    warm = np.array([196, 170, 132], np.float32) / 255
    cv = (1 - FS.sstep(curl, 0.15, 0.6))[:, None] * w[:, None]
    col = col * (1 - w[:, None] + w[:, None] * shade[:, None])
    col = col * (1 - 0.2 * cv) + warm * 0.2 * cv * col.mean(1, keepdims=True)
    h = h * (1 - w) + (0.15 + 0.85 * curl) * w
    r = r * (1 - w) + (0.9 - 0.12 * curl) * w
    return col, h, r


fur_maps = FF.make_fur_maps(sys.modules[__name__])


def probes(L, tb):
    return {"wool": (FF.pick(tb, "Torso", "wool", CHANNELS, 0.9, lambda p: p[:, 2]), 0.06),
            "leg": (FF.pick(tb, "LowerLeg_FL", "face", CHANNELS, 0.9, lambda p: p[:, 2]), 0.03),
            "hoof": (FF.pick(tb, "LowerLeg_FL", "hoof", CHANNELS, 0.8, lambda p: -p[:, 2]), 0.07)}


def expect(p):
    if any(v["meanSrgb"] is None for v in p.values()):
        return ["a probe found no faces"]
    lum = lambda k: float(np.mean(p[k]["meanSrgb"]))  # noqa: E731
    errs = []
    if lum("wool") < lum("leg") + 0.2:
        errs.append("wool is not much paler than the legs")
    if lum("hoof") > 0.25:
        errs.append("hoof is not dark")
    return errs
