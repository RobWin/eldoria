"""Horse fur surface (creatures-horse-v1): short bay coat with black points (lower legs), black mane and tail hair that
hangs down (growth override), dark muzzle, white face marking, black eyes and nostrils, hooves. Texels are coarse
(6-7 mm): strands are thinned to about one texel. Own work (engine: fur_farm.py)."""
import sys

import numpy as np

import fur_farm as FF
import fur_species as FS

ASSET_ID = "creatures-horse-v1"
SRC = "assets/source/creatures-horse-v1.blend"
PREFIX = "Horse_"
MATERIAL = "Horse_Fur"
ROOT_PART = "Torso"
CHANNELS = ["bay", "mane", "white", "muzzle", "feat", "hoof"]
CRISP = {"feat": (0.4, 0.8), "hoof": (0.5, 1.0)}
SIGMA = {"bay": 0.05, "mane": 0.012, "white": 0.012, "muzzle": 0.012, "feat": 0.0, "hoof": 0.0}
PART_DENSITY = {"Head": 1.3, "Torso": 1.1, "Tail1": 0.9, "Tail2": 0.9}
LEG_DENSITY = 0.95
NORMAL_STRENGTH = 3.0
RAGGED = 0.12
CALM = 0.6
STRAND = (0.8, 0.6)
ST = {"clump": (36, 10), "strand": (13, 2.4), "fine": (7, 1.4), "fine2": (3.6, 0.9), "big": 0.2, "mott": 0.05,
      "gain": 0.45, "tip": 0.5, "under": 0.2}
PAL = {"bay": (128, 70, 38), "mane": (32, 26, 24), "white": (234, 228, 214), "muzzle": (88, 64, 56),
       "feat": (16, 12, 10), "hoof": (66, 56, 46)}
CONSUME = "Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of assets/source/creatures-horse-v1-fur.blend (same names and positions as the flat source)"
MAT = {"Horse_Bay": "bay", "Horse_Mane": "mane", "Horse_White": "white", "Horse_Muzzle": "muzzle",
       "Horse_Black": "feat", "Horse_Hoof": "hoof"}


def classify(part, mat, ext, cen):
    if mat == "Horse_White" and part.startswith("LowerLeg"):
        return "mane"  # leg feathering: black points, not socks
    return MAT[mat]


def growth(c):
    """Mane and tail hair hangs down (and a little back); everything else keeps the default."""
    g, pn = c["g"].copy(), c["pn"]
    m = np.clip((c["W"][:, c["ch"].index("mane")] - 0.3) / 0.4, 0, 1)
    hang = c["DOWN"] + c["BACK"] * 0.25
    hang = hang / np.linalg.norm(hang)
    tail = np.char.startswith(pn, "Tail")
    m = np.where(tail, 1.0, m) * (pn != "Torso")
    g = g * (1 - m[:, None]) + hang * m[:, None]
    return g / (np.linalg.norm(g, axis=1, keepdims=True) + 1e-9)


def strand_mul(c):
    m = c["fw"][:, 1]
    return 1 + 2.0 * m, 1.0 - 0.0 * m


def tint(base, c):
    P, pn = c["P"], c["pn"]
    # black points: bay turns to black below the knee
    pts = FS.sstep(0.62 - P[:, 2], 0.0, 0.2) * c["leg"] * c["fw"][:, 0]
    return base * (1 - 0.85 * pts[:, None]) + c["pal"]["mane"] * 0.85 * pts[:, None]


def surface(col, h, r, nz, c):
    m = c["fw"][:, 1]
    sheen = 0.5 + 0.5 * nz["fine"]
    col = col * (1 + 0.35 * m * (sheen - 0.5))[:, None]
    r = r * (1 - m) + (0.55 + 0.2 * (1 - sheen)) * m
    return col, h, r


fur_maps = FF.make_fur_maps(sys.modules[__name__])


def probes(L, tb):
    return {"body": (FF.pick(tb, "Torso", "bay", CHANNELS, 0.9, lambda p: p[:, 2]), 0.06),
            "tail": (FF.pick(tb, "Tail1", "mane", CHANNELS, 0.9, lambda p: -p[:, 2]), 0.04),
            "hoof": (FF.pick(tb, "LowerLeg_FL", "hoof", CHANNELS, 0.8, lambda p: -p[:, 2]), 0.07)}


def expect(p):
    if any(v["meanSrgb"] is None for v in p.values()):
        return ["a probe found no faces"]
    lum = lambda k: float(np.mean(p[k]["meanSrgb"]))  # noqa: E731
    r, g, b = p["body"]["meanSrgb"]
    errs = []
    if not (r > g > b and r - b > 0.12):
        errs.append("body is not bay (brown)")
    if lum("tail") > 0.2:
        errs.append("tail is not black")
    return errs
