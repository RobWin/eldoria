"""Roe doe fur surface (creatures-roedeer-v1): red-brown coat, pale cream belly, white rump patch, black nose and
hooves, pale ear linings. Own palette, own work; constants derived from the mesh (nothing imported from roedeer.py).
Used by fur_species.py (shared unwrap, noise, PNG, QA); no side effects on import."""
import numpy as np

import fur_species as FS

ASSET_ID = "creatures-roedeer-v1"
SRC = "assets/source/creatures-roedeer-v1.blend"
PREFIX = "RoeDeer_"
MATERIAL = "RoeDeer_Fur"
CHANNELS = ["coat", "dark", "belly", "white", "black"]
SIGMA = {"coat": 0.06, "dark": 0.045, "belly": 0.05, "white": 0.035, "black": 0.0}
PART_DENSITY = {"Head": 1.4, "Torso": 1.0, "Tail1": 0.7, "Tail2": 0.7}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 3.0
MAT = {"Roe_Coat": "coat", "Roe_CoatDark": "dark", "Roe_Belly": "belly", "Roe_White": "white", "Roe_Black": "black"}
ST = {"clump": (28, 8), "strand": (10, 2.0), "fine": (5.5, 1.25), "fine2": (3.2, 0.9), "big": 0.16, "mott": 0.06,
      "gain": 0.62, "tip": 1.0, "under": 0.3}
CONSUME = ("Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = "
           "RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of "
           "assets/source/creatures-roedeer-v1-fur.blend (same names and positions as the flat source)")

C = {k: np.array(v, np.float32) / 255 for k, v in {
    "coat": (160, 104, 64), "dark": (96, 62, 40), "belly": (214, 192, 160), "white": (232, 220, 196),
    "black": (24, 20, 19), "hoof": (40, 35, 32), "pale_leg": (160, 120, 84)}.items()}


def classify(part, mat, ext, cen):
    return MAT[mat]


def fur_maps(S, tm):
    P, N, W, pn, L = S["P"], S["N"], S["W"], S["pn"], S["L"]
    pn = pn.astype(str)
    n = len(P)
    leg = np.char.startswith(pn, "UpperLeg") | np.char.startswith(pn, "LowerLeg")
    fw = W[:, :4] / np.maximum(W[:, :4].sum(1, keepdims=True), 1e-6)
    fw = np.clip(fw + (FS.iso(P, 0.03, 13)[:, None] - 0.5) * 0.4, 0, None)  # ragged zone borders
    fw /= fw.sum(1, keepdims=True) + 1e-9
    # rump patch: a position field around the tail base so it reads as one heart-shaped patch over torso and tail
    rc = S["L"]["Tail1"][0] * 0.5 + S["L"]["Tail1"][1] * 0.5
    d = np.linalg.norm((P - rc) * np.array([1.4, 1.0, 1.0], np.float32), axis=1)
    rump = (1 - FS.sstep(d + (FS.iso(P, 0.03, 15) - 0.5) * 0.05, 0.07, 0.16)) * (P[:, 2] > 0.45 * L["hi"][2])
    fw = fw * (1 - 0.85 * rump[:, None]) + np.array([0, 0, 0.15, 0.85], np.float32) * (0.85 * rump)[:, None]
    col = sum(fw[:, i:i + 1] * C[k] for i, k in enumerate(("coat", "dark", "belly", "white")))
    # lower legs fade to a paler fawn, the flank has a slow broad light/dark drift (not a flat colour)
    zmax = L["hi"][2]
    low = FS.sstep(0.38 * zmax - P[:, 2], 0.0, 0.25 * zmax) * leg * (1 - fw[:, 2])
    col = col * (1 - 0.55 * low[:, None]) + C["pale_leg"] * 0.55 * low[:, None]
    drift = FS.iso(P, 0.22, 17) - 0.5
    col = col * (1 + 0.16 * drift[:, None])
    nz = FS.strands(S, ST, tm, lg_mul=1 + 0.5 * fw[:, 1], wid_mul=np.where(leg | np.char.startswith(pn, "Tail"), 0.8, 1.0))
    calm = 1 - 0.7 * FS.sstep(np.abs((N * S["g"]).sum(1)), 0.4, 0.9)
    soft = np.clip(fw[:, 2] + fw[:, 3], 0, 1)
    col, tips = FS.modulate(col, nz, ST, calm, soft)
    height = 0.42 * (0.5 + (nz["strand"] - 0.5) * 1.5) + 0.28 * nz["fine"] + 0.15 * nz["fine2"] + 0.15 * nz["clump"]
    rough = 0.76 + 0.14 * (nz["fine"] - 0.5) + 0.08 * (nz["strand"] - 0.5) - 0.06 * tips
    # crisp own-material features: nose pad, eyes, hooves
    blk = FS.sstep(W[:, 4] + (FS.iso(P, 0.012, 41) - 0.5) * 0.25, 0.35, 0.6)
    hoof = (P[:, 2] < 0.04).astype(np.float32)
    nose = ((pn == "Head") & (P[:, 1] < L["Head"][0][1] + 0.07) & ~S["other"]).astype(np.float32)
    eye = ((pn == "Head") & S["other"]).astype(np.float32)
    ridges = FS.aniso(P, (S["g"],) + FS.frame(S["g"]) + (np.zeros_like(P), np.zeros(n, np.float32)), 0.04, 3 * tm, 42)
    pores = FS.iso(P, 3.5 * tm, 43)
    b_col = (C["black"] * (1 - hoof[:, None]) + C["hoof"] * hoof[:, None]) * (0.85 + 0.3 * (ridges * hoof + pores * nose + 0.5 * (1 - hoof - nose))[:, None])
    b_col = b_col * (1 - eye[:, None]) + np.array([0.05, 0.04, 0.035], np.float32) * eye[:, None]
    b_h = 0.5 + 0.35 * (ridges - 0.5) * hoof + 0.4 * (pores - 0.5) * nose
    b_rough = 0.5 - 0.15 * hoof - 0.2 * nose - 0.42 * eye
    col = col * (1 - blk[:, None]) + b_col * blk[:, None]
    height = height * (1 - blk) + b_h * blk
    rough = rough * (1 - blk) + b_rough * blk
    return np.clip(col, 0, 1), np.clip(height, 0, 1), np.clip(rough, 0.04, 1)


def probes(L, tb):
    torso_lo, torso_hi = L["Torso"]
    cy = (torso_lo[1] + torso_hi[1]) / 2
    h = tb.pos[tb.part == tb.part_names.index("Head")]
    nose = h[np.argmin(h[:, 1])]
    t1 = tb.pos[tb.part == tb.part_names.index("Tail1")].mean(0)
    return {"nose": (nose, 0.035), "rump": (t1, 0.05), "back": ((0, cy, torso_hi[2]), 0.07),
            "belly": ((0, cy, torso_lo[2]), 0.07)}


def expect(p):
    lum = lambda k: None if p[k]["meanSrgb"] is None else float(np.mean(p[k]["meanSrgb"]))  # noqa: E731
    errs = []
    if any(lum(k) is None for k in p):
        return ["a probe found no faces"]
    if lum("nose") > 0.2:
        errs.append("nose is not dark")
    if lum("rump") < lum("back") + 0.15:
        errs.append("rump patch is not paler than the back")
    if lum("belly") < lum("back") + 0.1:
        errs.append("belly is not paler than the back")
    r, g, b = p["back"]["meanSrgb"]
    if not (r > g > b):
        errs.append("back is not red-brown")
    return errs
