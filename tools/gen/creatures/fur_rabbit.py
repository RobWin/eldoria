"""Rabbit fur surface (creatures-rabbit-v1): soft grey-brown agouti coat, reddish nape, cream belly, white tail
underside, pink nose and ear linings, black eyes. Own palette, own work; constants derived from the mesh (nothing is
imported from rabbit.py). Used by fur_species.py (shared unwrap, noise, PNG, QA); no side effects on import."""
import numpy as np

import fur_species as FS

ASSET_ID = "creatures-rabbit-v1"
SRC = "assets/source/creatures-rabbit-v1.blend"
PREFIX = "Rabbit_"
MATERIAL = "Rabbit_Fur"
CHANNELS = ["fur", "dark", "belly", "white", "pink", "black"]
SIGMA = {"fur": 0.05, "dark": 0.03, "belly": 0.04, "white": 0.025, "pink": 0.01, "black": 0.0}
PART_DENSITY = {"Head": 1.4, "Torso": 1.0, "Tail1": 0.9, "Tail2": 0.9}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 1.8
MAT = {"Rabbit_Fur": "fur", "Rabbit_FurDark": "dark", "Rabbit_Belly": "belly", "Rabbit_White": "white",
       "Rabbit_Pink": "pink", "Rabbit_Black": "black"}
ST = {"clump": (26, 8), "strand": (9, 2.0), "fine": (5, 1.2), "fine2": (3, 0.9), "big": 0.09, "mott": 0.035,
      "gain": 0.5, "tip": 1.1, "under": 0.18}
CONSUME = ("Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = "
           "RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of "
           "assets/source/creatures-rabbit-v1-fur.blend (same names and positions as the flat source)")

C = {k: np.array(v, np.float32) / 255 for k, v in {
    "fur": (128, 106, 86), "dark": (78, 62, 50), "belly": (224, 212, 192), "white": (242, 236, 224),
    "pink": (214, 152, 150), "black": (20, 17, 16), "nape": (156, 114, 82)}.items()}


def classify(part, mat, ext, cen):
    return MAT[mat]


def fur_maps(S, tm):
    P, N, W, pn, L = S["P"], S["N"], S["W"], S["pn"].astype(str), S["L"]
    n = len(P)
    leg = np.char.startswith(pn, "UpperLeg") | np.char.startswith(pn, "LowerLeg")
    tail = np.char.startswith(pn, "Tail")
    ears = (pn == "Head") & S["other"]
    # white tail underside: facing down on the tail parts it is always white, the top keeps the fur colour
    w = W.copy()
    under = FS.sstep(-N[:, 2], -0.25, 0.35) * tail
    w[:, 3] = np.maximum(w[:, 3], under)
    w[:, 0] = w[:, 0] * (1 - under)
    fw = w[:, :4] / np.maximum(w[:, :4].sum(1, keepdims=True), 1e-6)
    fw = np.clip(fw + (FS.iso(P, 0.02, 13)[:, None] - 0.5) * 0.35, 0, None)
    fw /= fw.sum(1, keepdims=True) + 1e-9
    col = sum(fw[:, i:i + 1] * C[k] for i, k in enumerate(("fur", "dark", "belly", "white")))
    # reddish nape just behind the head, grey haunches, slow broad drift so the coat is not one flat colour
    hy = L["Head"][1][1]
    nape = FS.sstep(P[:, 1] - hy + 0.12, 0.0, 0.1) * (1 - FS.sstep(P[:, 1] - hy, 0.05, 0.22)) * FS.sstep(P[:, 2], 0.35, 0.5)
    col = col * (1 - 0.5 * nape[:, None] * fw[:, 0:1]) + C["nape"] * 0.5 * nape[:, None] * fw[:, 0:1]
    col = col * (1 + 0.14 * (FS.iso(P, 0.14, 17) - 0.5)[:, None])
    # ear linings: pale pink skin under sparse short hair
    pink = W[:, 4]
    nz = FS.strands(S, ST, tm, lg_mul=1 + 0.6 * (fw[:, 2] + fw[:, 3]), wid_mul=1.0)
    calm = 1 - 0.6 * FS.sstep(np.abs((N * S["g"]).sum(1)), 0.4, 0.9)
    soft = np.clip(fw[:, 2] + fw[:, 3], 0, 1)
    col, tips = FS.modulate(col, nz, ST, calm, soft)
    height = 0.42 * (0.5 + (nz["strand"] - 0.5) * 1.5) + 0.28 * nz["fine"] + 0.15 * nz["fine2"] + 0.15 * nz["clump"]
    rough = 0.84 + 0.10 * (nz["fine"] - 0.5) + 0.06 * (nz["strand"] - 0.5) - 0.04 * tips
    inner = pink * S["other"] * (pn == "Head")
    col = col * (1 - 0.55 * inner[:, None]) + (C["pink"] * 0.8 + C["belly"] * 0.2) * 0.55 * inner[:, None]
    height = height * (1 - 0.5 * inner) + 0.5 * 0.5 * inner
    # nose: smooth glossy pink pad with pores; eyes: black glossy
    nose = FS.sstep(pink + (FS.iso(P, 0.008, 41) - 0.5) * 0.25, 0.4, 0.6) * (1 - S["other"]) * (pn == "Head")
    pores = FS.iso(P, 3.0 * tm, 43)
    n_col = C["pink"] * (0.88 + 0.2 * pores[:, None])
    col = col * (1 - nose[:, None]) + n_col * nose[:, None]
    height = height * (1 - nose) + (0.5 + 0.3 * (pores - 0.5)) * nose
    rough = rough * (1 - nose) + (0.42 + 0.1 * (pores - 0.5)) * nose
    eye = FS.sstep(W[:, 5] + (FS.iso(P, 0.01, 44) - 0.5) * 0.2, 0.35, 0.6)
    col = col * (1 - eye[:, None]) + np.array([0.045, 0.036, 0.032], np.float32) * eye[:, None]
    height = height * (1 - eye) + 0.5 * eye
    rough = rough * (1 - eye) + 0.12 * eye
    return np.clip(col, 0, 1), np.clip(height, 0, 1), np.clip(rough, 0.04, 1)


def probes(L, tb):
    torso_lo, torso_hi = L["Torso"]
    cy = (torso_lo[1] + torso_hi[1]) / 2
    h = tb.pos[tb.part == tb.part_names.index("Head")]
    nose = h[np.argmin(h[:, 1])]
    t1 = tb.pos[tb.part == tb.part_names.index("Tail1")]
    under = t1[np.argmin(t1[:, 2])]
    top = t1[np.argmax(t1[:, 2])]
    return {"nose": (nose, 0.03), "tailUnderside": (under, 0.03), "tailTop": (top, 0.03),
            "back": ((0, cy, torso_hi[2]), 0.07), "belly": ((0, cy, torso_lo[2]), 0.06)}


def expect(p):
    lum = lambda k: None if p[k]["meanSrgb"] is None else float(np.mean(p[k]["meanSrgb"]))  # noqa: E731
    errs = []
    if any(lum(k) is None for k in p):
        return ["a probe found no faces"]
    if lum("tailUnderside") < 0.7:
        errs.append("tail underside is not white")
    if lum("tailTop") > lum("tailUnderside") - 0.1:
        errs.append("tail top is not darker than its underside")
    if lum("belly") < lum("back") + 0.15:
        errs.append("belly is not paler than the back")
    r, g, b = p["back"]["meanSrgb"]
    if not (r > b and lum("back") < 0.55):
        errs.append("back is not grey-brown")
    return errs
