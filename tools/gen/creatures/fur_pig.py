"""Pig fur surface (creatures-pig-v1): pink skin with sparse short bristles, darker back and tail, pale belly, pink
snout, black eyes and nostrils, dark hooves, dried mud on the lower legs and belly. Own work (engine: fur_farm.py)."""
import sys

import numpy as np

import fur_farm as FF
import fur_species as FS

ASSET_ID = "creatures-pig-v1"
SRC = "assets/source/creatures-pig-v1.blend"
PREFIX = "Pig_"
MATERIAL = "Pig_Fur"
ROOT_PART = "Torso"
CHANNELS = ["skin", "belly", "dark", "snout", "feat", "hoof"]
CRISP = {"feat": (0.4, 0.8), "hoof": (0.5, 1.0)}
SIGMA = {"skin": 0.035, "belly": 0.04, "dark": 0.03, "snout": 0.02, "feat": 0.0, "hoof": 0.0}
PART_DENSITY = {"Head": 1.4, "Torso": 1.0, "Tail1": 0.8, "Tail2": 0.8}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 2.2
RAGGED = 0.3
CALM = 0.5
STRAND = (0.8, 0.8)
ST = {"clump": (30, 10), "strand": (9, 2.0), "fine": (6, 1.2), "fine2": (3.4, 0.9), "big": 0.2, "mott": 0.06,
      "gain": 0.22, "tip": 0.3, "under": 0.1}
PAL = {"skin": (226, 158, 148), "belly": (238, 186, 174), "dark": (196, 128, 120), "snout": (236, 150, 146),
       "feat": (28, 20, 18), "hoof": (62, 46, 40)}
CONSUME = "Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of assets/source/creatures-pig-v1-fur.blend (same names and positions as the flat source)"
MAT = {"Pig_Coat": "skin", "Pig_Belly": "belly", "Pig_CoatDark": "dark", "Pig_Snout": "snout", "Pig_Hoof": "hoof",
       "Pig_Black": "feat"}


def classify(part, mat, ext, cen):
    return MAT[mat]


def tint(base, c):
    P, L, pn = c["P"], c["L"], c["pn"]
    zmax = L["hi"][2]
    lowz = FS.sstep(0.42 * zmax - P[:, 2], 0.0, 0.16 * zmax)
    belly = FS.sstep(0.55 * zmax - P[:, 2], 0.0, 0.1 * zmax) * (pn == "Torso") * 0.5
    blot = 0.55 + 0.9 * FS.iso(P, 0.025, 61)
    mud = np.clip((lowz * (c["leg"] | (pn == "Head")) * 0.0 + lowz * c["leg"] + belly) * blot, 0, 1)
    mud = FS.sstep(mud + (FS.iso(P, 0.012, 62) - 0.5) * 0.4, 0.3, 0.55)
    c["mud"] = mud
    return base


def surface(col, h, r, nz, c):
    mud, P = c["mud"], c["P"]
    skin = c["fw"][:, :3].sum(1) * 0 + 1
    bri = FS.sstep(nz["fine"], 0.74, 0.9) * (0.4 + 0.6 * FS.sstep(nz["strand"], 0.35, 0.75))
    bris = np.array([196, 160, 138], np.float32) / 255
    col = col * (1 - 0.65 * bri[:, None]) + bris * 0.65 * bri[:, None]
    h = h + 0.35 * bri
    crust = 0.5 + 0.5 * FS.iso(P, 0.014, 63)
    mudc = (np.array([100, 74, 52], np.float32) / 255) * (0.7 + 0.5 * crust)[:, None]
    col = col * (1 - 0.9 * mud[:, None]) + mudc * 0.9 * mud[:, None]
    h = h * (1 - mud) + (0.45 + 0.5 * crust) * mud
    r = r * (1 - mud) + 0.92 * mud
    return col, h, r


fur_maps = FF.make_fur_maps(sys.modules[__name__])


def probes(L, tb):
    return {"dorsal": (FF.pick(tb, "Torso", "dark", CHANNELS, 0.8, lambda p: p[:, 2]), 0.06),
            "flank": (FF.pick(tb, "Torso", "skin", CHANNELS, 0.9, lambda p: np.abs(p[:, 0])), 0.06),
            "hoof": (FF.pick(tb, "LowerLeg_FL", "hoof", CHANNELS, 0.8, lambda p: -p[:, 2]), 0.07)}


def expect(p):
    if any(v["meanSrgb"] is None for v in p.values()):
        return ["a probe found no faces"]
    lum = lambda k: float(np.mean(p[k]["meanSrgb"]))  # noqa: E731
    r, g, b = p["flank"]["meanSrgb"]
    errs = []
    if lum("hoof") > 0.3:
        errs.append("hoof is not dark")
    if not (r > g > 0.15 and r - b > 0.1):
        errs.append("flank is not pink")
    return errs
