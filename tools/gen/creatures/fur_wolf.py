"""Wolf fur surface (creatures-wolf-v1, source eldoria-creatures-wolf-v1.blend with 117 components): grey coat, darker
saddle, pale chest/cheeks/ear linings, black nose, lips, claws and pupils, ivory teeth, amber eyes. Own palette, own
work; constants derived from the mesh (nothing is imported from wolf.py).

The body is a union of many blob components, so colour is a smooth field of WORLD POSITION: the flat material zones are
smoothed over position across parts and components (fur_species.gauss_smooth), and Wolf_FurDark is split by component
(torso/tail blobs = soft saddle colour, large head blobs = soft dark fur, small thin ones = crisp nose/lips/claws/
pupils). Used by fur_species.py; no side effects on import."""
import numpy as np

import fur_species as FS

ASSET_ID = "creatures-wolf-v1"
SRC = "assets/source/eldoria-creatures-wolf-v1.blend"
PREFIX = "Wolf_"
MATERIAL = "Wolf_Fur"
CHANNELS = ["fur", "saddle", "dark", "light", "feat", "tooth", "eye"]
SIGMA = {"fur": 0.05, "saddle": 0.04, "dark": 0.02, "light": 0.045, "feat": 0.0, "tooth": 0.0, "eye": 0.0}
PART_DENSITY = {"Head": 1.4, "Torso": 1.0, "Tail1": 0.8, "Tail2": 0.8}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 3.0
ST = {"clump": (36, 10), "strand": (13, 2.4), "fine": (7, 1.4), "fine2": (3.6, 0.9), "big": 0.18, "mott": 0.06,
      "gain": 0.6, "tip": 0.9, "under": 0.3}
CONSUME = ("Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = "
           "RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of "
           "assets/source/creatures-wolf-v1-fur.blend (same names and positions as the flat source)")

C = {k: np.array(v, np.float32) / 255 for k, v in {
    "fur": (118, 111, 100), "saddle": (50, 46, 42), "dark": (70, 64, 58), "light": (222, 212, 192),
    "feat": (22, 19, 18), "tooth": (228, 216, 188), "eye": (206, 150, 38), "leg": (138, 118, 92)}.items()}


def classify(part, mat, ext, cen):
    if mat == "Wolf_Fur":
        return "fur"
    if mat == "Wolf_FurLight":
        return "light"
    if mat == "Wolf_Tooth":
        return "tooth"
    if mat == "Wolf_Eye":
        return "eye"
    # Wolf_FurDark is used for three different things: split by part and component size
    if part == "Torso" or part.startswith("Tail"):
        return "saddle"
    if part == "Head" and ext[0] > 0.1 and ext[1] > 0.05:
        return "dark"
    return "feat"  # nose, lips, pupils, claws: small or thin components


def fur_maps(S, tm):
    P, N, W, pn, L = S["P"], S["N"], S["W"], S["pn"].astype(str), S["L"]
    n = len(P)
    leg = np.char.startswith(pn, "UpperLeg") | np.char.startswith(pn, "LowerLeg")
    low = np.char.startswith(pn, "LowerLeg")
    # saddle: the dorsal blobs are the mesh's own hint; a position field over the back (between the shoulders and the
    # hips, facing up) widens it into a saddle with a ragged border instead of a thin ridge line
    ty0, ty1 = L["Torso"][0][1], L["Torso"][1][1]
    zt = L["Torso"][1][2]
    sad = FS.sstep(P[:, 1], ty0 + 0.22 * (ty1 - ty0), ty0 + 0.38 * (ty1 - ty0)) * (1 - FS.sstep(P[:, 1], ty0 + 0.72 * (ty1 - ty0), ty0 + 0.88 * (ty1 - ty0)))
    sad = sad * FS.sstep(P[:, 2] + 0.12 * N[:, 2] + (FS.iso(P, 0.05, 14) - 0.5) * 0.12, zt - 0.2, zt - 0.06) * (pn == "Torso")
    W = W.copy()
    W[:, 1] = np.maximum(W[:, 1], 0.9 * sad)
    W[:, 0] = W[:, 0] * (1 - 0.9 * sad)
    W[:, 3] = W[:, 3] * 1.5
    fw = W[:, :4] / np.maximum(W[:, :4].sum(1, keepdims=True), 1e-6)
    fw = np.clip(fw + (FS.iso(P, 0.03, 13)[:, None] - 0.5) * 0.4, 0, None)  # ragged zone borders
    fw /= fw.sum(1, keepdims=True) + 1e-9
    col = sum(fw[:, i:i + 1] * C[k] for i, k in enumerate(("fur", "saddle", "dark", "light")))
    # buff-tan lower legs, a darker mask over the muzzle bridge, slow broad light/dark drift
    zmax = L["hi"][2]
    tan = FS.sstep(0.55 * zmax - P[:, 2], 0.0, 0.3 * zmax) * leg * (1 - fw[:, 3]) * (1 - fw[:, 1])
    col = col * (1 - 0.5 * tan[:, None]) + C["leg"] * 0.5 * tan[:, None]
    col = col * (1 + 0.2 * (FS.iso(P, 0.2, 17) - 0.5)[:, None])
    # longer, shaggier hair on the ruff (shoulders, neck, cheeks) and the tail
    ty = L["Torso"][0][1]
    ruff = FS.sstep(P[:, 1], ty - 0.3, ty + 0.05) * (1 - FS.sstep(P[:, 1], ty + 0.2, ty + 0.5)) * (P[:, 2] > 0.5 * zmax)
    cheek = (pn == "Head") * fw[:, 3]
    longh = np.clip(ruff + cheek * 0.7 + np.char.startswith(pn, "Tail") * 0.6, 0, 1)
    nz = FS.strands(S, ST, tm, lg_mul=1 + 1.1 * longh, wid_mul=np.where(leg, 0.85, 1.0))
    calm = 1 - 0.7 * FS.sstep(np.abs((N * S["g"]).sum(1)), 0.4, 0.9)
    col, tips = FS.modulate(col, nz, ST, calm, np.clip(fw[:, 3], 0, 1) * 0.7)
    height = 0.42 * (0.5 + (nz["strand"] - 0.5) * 1.5) + 0.28 * nz["fine"] + 0.15 * nz["fine2"] + 0.15 * nz["clump"]
    rough = 0.78 + 0.14 * (nz["fine"] - 0.5) + 0.08 * (nz["strand"] - 0.5) - 0.06 * tips
    # crisp own-material features
    fr_ = (S["g"],) + FS.frame(S["g"]) + (np.zeros_like(P), np.zeros(n, np.float32))
    ridges = FS.aniso(P, fr_, 0.04, 3 * tm, 42)
    pores = FS.iso(P, 3.5 * tm, 43)
    feat = FS.sstep(W[:, 4] + (FS.iso(P, 0.01, 41) - 0.5) * 0.2, 0.35, 0.6)
    claw = (low & (P[:, 2] < 0.05)).astype(np.float32)
    nose = ((pn == "Head") & (P[:, 1] < L["Head"][0][1] + 0.07)).astype(np.float32)
    f_col = C["feat"] * (0.85 + 0.3 * (ridges * claw + pores * nose + 0.5 * (1 - claw - nose))[:, None])
    f_h = 0.5 + 0.35 * (ridges - 0.5) * claw + 0.4 * (pores - 0.5) * nose
    f_rough = 0.5 - 0.12 * claw - 0.22 * nose
    col = col * (1 - feat[:, None]) + f_col * feat[:, None]
    height = height * (1 - feat) + f_h * feat
    rough = rough * (1 - feat) + f_rough * feat
    tooth = FS.sstep(W[:, 5], 0.35, 0.6)
    col = col * (1 - tooth[:, None]) + C["tooth"] * (0.9 + 0.2 * ridges[:, None]) * tooth[:, None]
    height = height * (1 - tooth) + 0.5 * tooth
    rough = rough * (1 - tooth) + 0.35 * tooth
    eye = FS.sstep(W[:, 6], 0.35, 0.6)
    e_col = C["eye"] * (0.8 + 0.4 * FS.iso(P, 0.004, 45))[:, None]
    col = col * (1 - eye[:, None]) + e_col * eye[:, None]
    height = height * (1 - eye) + 0.5 * eye
    rough = rough * (1 - eye) + 0.12 * eye
    return np.clip(col, 0, 1), np.clip(height, 0, 1), np.clip(rough, 0.04, 1)


def _pick(tb, part, ch, thr, key):
    pi = tb.part_names.index(part)
    m = (tb.part == pi) & (tb.raw[:, CHANNELS.index(ch)] > thr)
    p = tb.pos[m]
    return p[np.argmax(key(p))]


def probes(L, tb):
    h = tb.pos[tb.part == tb.part_names.index("Head")]
    nose = h[np.argmin(h[:, 1])]
    return {"nose": (nose, 0.03),
            "saddle": (_pick(tb, "Torso", "saddle", 0.9, lambda p: p[:, 2]), 0.06),
            "flank": (_pick(tb, "Torso", "fur", 0.9, lambda p: np.abs(p[:, 0])), 0.06),
            "chest": (_pick(tb, "Torso", "light", 0.9, lambda p: -p[:, 1]), 0.06),
            "cheek": (_pick(tb, "Head", "light", 0.9, lambda p: np.abs(p[:, 0])), 0.04)}


def expect(p):
    lum = lambda k: None if p[k]["meanSrgb"] is None else float(np.mean(p[k]["meanSrgb"]))  # noqa: E731
    errs = []
    if any(lum(k) is None for k in p):
        return ["a probe found no faces"]
    if lum("nose") > 0.2:
        errs.append("nose is not dark")
    if lum("saddle") > lum("flank") - 0.08:
        errs.append("saddle is not darker than the flank")
    if lum("chest") < lum("flank") + 0.12:
        errs.append("chest is not paler than the flank")
    if lum("cheek") < lum("flank") + 0.08:
        errs.append("cheek is not paler than the flank")
    r, g, b = p["flank"]["meanSrgb"]
    if not (abs(r - b) < 0.12 and 0.25 < lum("flank") < 0.6):
        errs.append("flank is not grey")
    return errs
