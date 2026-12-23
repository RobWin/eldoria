"""Realm re-skins of the vegetation trim sheet: 'ash' (orcs: ashlands, lava), 'frost' (dwarves: mountains, snow),
'lumen' (elves: Silverwood, magical glow).

Each sheet keeps the 16 cell names and roles of the base sheet (veg_trim.CELLS), so every renderer works unchanged
on any sheet. Cells are produced by running the base cell generator (same seed, therefore the same structure) and
re-colouring its luminance through a 3-stop gradient (gradient map) plus realm effects (embers, frost, glow).
Swatch cells (petals, palette) and the mushroom cells get their own colour tables. Procedural only."""
from __future__ import annotations

import numpy as np

import veg_trim as T
from veg_trim import N, XX, YY, _BASE_BUILDERS, _clip, _compose, _disc, _stem_patch, _swatch_grid, col, mix, pnoise
from gv_trim import hex_rgb, voronoi, warp

# cell -> (dark, mid, light, strength of the gradient map 0..1)
GRADES = {
    "ash": {
        "bark oak": ("#0F0D0C", "#2B2523", "#5C524B", 1.0), "bark birch": ("#4A443D", "#A39C90", "#E2DCCD", 1.0),
        "bark conifer": ("#0E0B10", "#2A2030", "#5A4560", 1.0), "bark dead": ("#242120", "#625A52", "#A89E90", 1.0),
        "leaf oak": ("#2A2412", "#5A4A22", "#8C7436", 1.0), "leaf light": ("#4A3A1A", "#8A6C2C", "#C9A650", 1.0),
        "leaf maple": ("#4A0D06", "#C13A12", "#FF9A2A", 0.9), "needles": ("#15130F", "#33291D", "#6C5A40", 1.0),
        "leaf long": ("#3A3018", "#7D6A34", "#BFA866", 1.0), "blade stem": ("#2E2820", "#6E6250", "#C2B58F", 1.0),
        "moss clover": ("#1E1A17", "#4A423B", "#8E8374", 1.0), "litter": ("#1C1816", "#4A3F37", "#9C8C78", 1.0),
    },
    "frost": {
        "bark oak": ("#2A2622", "#6B6359", "#B3AA9C", 1.0), "bark birch": ("#6E7782", "#B9C2CA", "#F0F4F7", 1.0),
        "bark conifer": ("#2B1A12", "#7B4A30", "#BD8A63", 1.0), "bark dead": ("#3A3A3C", "#8C8C8E", "#D4D6D8", 1.0),
        "leaf oak": ("#1D3B3A", "#3F7470", "#7EB5AB", 1.0), "leaf light": ("#40625A", "#8EB3A5", "#D3E6DC", 1.0),
        "leaf maple": ("#4B1018", "#B3303A", "#F08A6E", 0.9), "needles": ("#173431", "#3F6E66", "#9FC7BE", 1.0),
        "leaf long": ("#35605A", "#76A8A0", "#CFE8E4", 1.0), "blade stem": ("#3E5A55", "#8DAEA6", "#DCEBE6", 1.0),
        "moss clover": ("#3A4A3A", "#8A9A84", "#CBD3BD", 1.0), "litter": ("#2A2622", "#5E564B", "#A59C8C", 1.0),
    },
    "lumen": {
        "bark oak": ("#5A6670", "#C2CBD2", "#F6F9FB", 1.0), "bark birch": ("#9AA3B5", "#E4E7EF", "#FFFFFF", 1.0),
        "bark conifer": ("#3A2A52", "#8C6CB5", "#CDB6EE", 1.0), "bark dead": ("#A8A090", "#E4DECF", "#FFFDF4", 1.0),
        "leaf oak": ("#14504E", "#2FA392", "#9BF2D8", 1.0), "leaf light": ("#2E7C6E", "#78D9B6", "#E2FFF0", 1.0),
        "leaf maple": ("#6A1E5A", "#E0589C", "#FFD0A6", 0.9), "needles": ("#27505C", "#7FC4D0", "#E6FBFF", 1.0),
        "leaf long": ("#1F6E5C", "#5CD1A2", "#D6FFE8", 1.0), "blade stem": ("#2A6A5A", "#7BD0A8", "#E8FFE0", 1.0),
        "moss clover": ("#0F3C34", "#2FA886", "#9BFFD6", 1.0), "litter": ("#8A6C94", "#E2B6D8", "#FFF2F8", 1.0),
    },
}

PETALS = {
    "ash": ["#FF6A1A", "#FFC42E", "#E8321A", "#FF9A2A", "#B01E10", "#FFE27A", "#8A1A12", "#F2F0E6",
            "#6A2A55", "#C9461E", "#FFD24A", "#8E8478", "#FF7A5A", "#D6A63A", "#5A1A22", "#2A2422"],
    "frost": ["#F4F1E4", "#E7DFA8", "#2A4CC0", "#4D6FE0", "#F2D43A", "#FFFFFF", "#A9C8F0", "#8A5FB5",
              "#D888B4", "#F7F3E6", "#CDE4F5", "#E8B24A", "#6FA8DC", "#7B4FA0", "#F3F6FA", "#D9C45A"],
    "lumen": ["#5FE8FF", "#9B7BFF", "#FF7AD0", "#E8F7FF", "#FFD86A", "#7FFFC8", "#FF9AD5", "#B8A0FF",
              "#41B8FF", "#F5FFFB", "#FFB3E6", "#8DFFB0", "#C79BFF", "#FFE9A8", "#3FD6C0", "#FFFFFF"],
}
PALETTE = {
    "ash": ["#FF5A1A", "#FFC42E", "#3A2A2A", "#E8321A", "#6A2A55", "#B01E10", "#2A2422", "#8A8478",
            "#FFE27A", "#18120F", "#C9461E", "#F2F0E6", "#5A1A22", "#8E8478", "#FF9A2A", "#3A3018"],
    "frost": ["#CFE8FF", "#2A4CC0", "#C42A52", "#E8B24A", "#8A5FB5", "#D888B4", "#F4F1E4", "#4A3A2A",
              "#E8B90E", "#18120F", "#7FA8D8", "#F3F1E8", "#3E5FB5", "#B8307F", "#E7DFA8", "#264A44"],
    "lumen": ["#5FE8FF", "#9B5BFF", "#FF7AD0", "#FFD86A", "#7FFFC8", "#E8F7FF", "#3FD6C0", "#B8A0FF",
              "#FFE9A8", "#14303A", "#41B8FF", "#FFFFFF", "#FF9AD5", "#C79BFF", "#F5FFFB", "#1F6A58"],
}


def _lum_norm(a):
    lum = a.mean(-1)
    lo, hi = np.percentile(lum, 2), np.percentile(lum, 98)
    return _clip((lum - lo) / max(1e-4, hi - lo))


def _gmap(a, d, m, l, s):
    t = _lum_norm(a)[..., None]
    d, m, l = col(d), col(m), col(l)
    g = np.where(t < 0.5, d + (m - d) * (t * 2.0), m + (l - m) * ((t - 0.5) * 2.0))
    return _clip(a + (g - a) * s)


def _fire_mushrooms(seed):
    s = N // 2
    return _compose({
        (0, 0): _disc(seed, s, col("#FFB347"), col("#B5300C"), glow=col("#FFF2B0")),
        (0, 1): _stem_patch(seed + 10, s, col("#4A3A30"), col("#241B16")),
        (1, 0): _disc(seed + 20, s, col("#E8461E"), col("#8A1408"), spots=9),
        (1, 1): _stem_patch(seed + 30, s, col("#D8C7A8"), col("#9A8A6C")),
    }, s)


def _fire_red(seed):
    s = N // 2
    return _compose({
        (0, 0): _disc(seed, s, col("#FF5A2A"), col("#7A1008"), spots=12),
        (0, 1): _stem_patch(seed + 10, s, col("#D9CDB2"), col("#8E7F63")),
        (1, 0): _disc(seed + 20, s, col("#5A4034"), col("#2C1E18")),
        (1, 1): _disc(seed + 30, s, col("#8A8070"), col("#4E463C")),
    }, s)


def _frost_mushrooms(seed):
    s = N // 2
    return _compose({
        (0, 0): _disc(seed, s, col("#CBD8E8"), col("#7C93B2"), spots=6),
        (0, 1): _stem_patch(seed + 10, s, col("#ECECE6"), col("#B7B7AE")),
        (1, 0): _disc(seed + 20, s, col("#8A6A4A"), col("#4E3822")),
        (1, 1): _stem_patch(seed + 30, s, col("#D8CDB4"), col("#A39775")),
    }, s)


def _frost_red(seed):
    s = N // 2
    return _compose({
        (0, 0): _disc(seed, s, col("#C94A3A"), col("#701C16"), spots=10),
        (0, 1): _stem_patch(seed + 10, s, col("#EDE6D6"), col("#B9AE96")),
        (1, 0): _disc(seed + 20, s, col("#7C6C58"), col("#463A2C")),
        (1, 1): _disc(seed + 30, s, col("#B9B1A0"), col("#7C7566")),
    }, s)


def _lumen_mushrooms(seed):
    s = N // 2
    return _compose({
        (0, 0): _disc(seed, s, col("#7FFFE8"), col("#2C8FD6"), glow=col("#FFFFFF")),
        (0, 1): _stem_patch(seed + 10, s, col("#D2F8FF"), col("#7CD0E8")),
        (1, 0): _disc(seed + 20, s, col("#C79BFF"), col("#5A2FA8"), glow=col("#F0DCFF")),
        (1, 1): _stem_patch(seed + 30, s, col("#EBDCFF"), col("#A98AD8")),
    }, s)


def _lumen_red(seed):
    s = N // 2
    return _compose({
        (0, 0): _disc(seed, s, col("#FF8AD8"), col("#A82A8A"), glow=col("#FFF0FF")),
        (0, 1): _stem_patch(seed + 10, s, col("#FFEFF8"), col("#E0B0D0")),
        (1, 0): _disc(seed + 20, s, col("#FFE08A"), col("#C8902A"), glow=col("#FFFFF0")),
        (1, 1): _disc(seed + 30, s, col("#8FFFB8"), col("#2AA878"), glow=col("#F0FFF8")),
    }, s)


MUSH = {"ash": (_fire_mushrooms, _fire_red), "frost": (_frost_mushrooms, _frost_red), "lumen": (_lumen_mushrooms, _lumen_red)}


def _palette_cell(key, seed):
    out = np.zeros((N, N, 3))
    ht = np.full((N, N), 0.5)
    sz = N // 4
    for k, hx in enumerate(PALETTE[key]):
        r, cc = divmod(k, 4)
        sl = (slice(r * sz, (r + 1) * sz), slice(cc * sz, (cc + 1) * sz))
        nz = pnoise(seed + k, 0.8, n=N)[:sz, :sz]
        out[sl] = hex_rgb(hx)[None, None, :] * (1 + 0.07 * nz)[..., None]
        ht[sl] = 0.5 + 0.05 * nz
    return _clip(out), _clip(ht)


def _embers(c, h, seed, strength=1.0):
    """Glowing cracks in the lowest parts of the height field (charcoal bark, ash litter)."""
    crack = _clip((0.17 - h) * 10.0) * _clip(pnoise(seed + 77, 1.0) * 2.0 + 0.3)
    glow = mix(col("#FF5A14") + 0 * c, col("#FFC040") + 0 * c, _clip(crack * 1.4))
    return _clip(mix(c, glow, _clip(crack * strength)))


def build(key, name, seed):
    if name == "petals":
        return _swatch_grid(seed, PETALS[key])
    if name == "palette":
        return _palette_cell(key, seed)
    if name == "mushrooms":
        return MUSH[key][0](seed)
    if name == "mushroom red":
        return MUSH[key][1](seed)
    a, h = _BASE_BUILDERS[name](seed)
    d, m, l, s = GRADES[key][name]
    c = _gmap(a, d, m, l, s)
    if name in T.BARK_CALM:                    # the gradient map re-stretches contrast; keep the calm, smooth bark look
        mu = c.mean((0, 1), keepdims=True)
        c = mu + (c - mu) * (0.45 + 0.4 * T.BARK_CALM[name])
    if key == "ash":
        if name in ("bark oak", "bark conifer"):
            c = _embers(c, h, seed, 0.8 if name == "bark oak" else 0.5)
        if name == "litter":
            c = _embers(c, h, seed, 0.5)
        if name == "moss clover":
            _, d1, d2 = voronoi(seed + 9, 40)
            crack = 1.0 - _clip(((d2 - d1) / 3.0) * 3.0)
            glow = mix(col("#FF5A14") + 0 * c, col("#FFC040") + 0 * c, _clip(crack * 1.3))
            c = mix(c, glow, _clip(crack * 0.95))
    elif key == "frost":
        # frost rime on the ridges of rough cells
        if name in ("bark oak", "bark conifer", "bark dead", "moss clover", "litter", "needles", "leaf oak", "leaf light"):
            rime = _clip((h - 0.62) * 3.0) * _clip(0.5 + pnoise(seed + 55, 1.0) * 1.2)
            c = mix(c, col("#F2F8FF") + 0 * c, _clip(rime * (0.9 if name == "needles" else 0.55)))
        if name == "needles":
            c = np.where((YY > 0.5)[..., None], mix(c, col("#F6FAFF") + 0 * c, _clip(0.55 + 0.4 * pnoise(seed + 60, 1.0))), c)
    elif key == "lumen":
        if name == "bark oak":
            # elven bark: pale silver, with soft moss gathering in the furrows and toward the base
            mo = _clip(pnoise(seed + 91, 1.6, 0.5, 1.0) * 0.5 + 0.12 - 0.9 * h + 0.35 * (YY - 0.5))
            mo = T.lowpass(mo, 3.0)
            c = mix(c, col("#6E9470") + 0 * c, _clip(mo * 1.8) * 0.6)
            c = _clip(T.lowpass(c, 1.8))
        if name in ("leaf oak", "leaf light", "leaf long", "moss clover", "blade stem"):
            sp = _clip((pnoise(seed + 88, 0.5) - 0.85) * 5.0)
            c = mix(c, col("#EFFFFB") + 0 * c, sp * 0.8)
    return _clip(c), h
