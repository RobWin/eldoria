"""Wolf colour maps (creatures-wolf-v1, toy style): every triangle is painted with the flat colour of its own source
material, so the textured export looks like the faceted flat-colour source (no strands, no blending between materials,
flat normal map, one roughness per material). The intended colours are the materials of assets/specs/creatures-wolf-v1.json
(written by wolf.py, so --eyes follows). Painting is per triangle on purpose: per-vertex weights bleed across the sharp
colour borders. Used by fur_species.py (per-triangle material in S["mat"]); no side effects on import."""
import json
from pathlib import Path

import numpy as np

import fur_texture as FT

ASSET_ID = "creatures-wolf-v1"
SRC = "assets/source/eldoria-creatures-wolf-v1.blend"
SPEC = Path(__file__).resolve().parents[3] / "assets/specs/creatures-wolf-v1.json"
PREFIX = "Wolf_"
MATERIAL = "Wolf_Fur"
PARTS = ["Torso", "Head", "Tail1", "Tail2", "UpperLeg_FL", "UpperLeg_FR", "UpperLeg_BL", "UpperLeg_BR",
         "LowerLeg_FL", "LowerLeg_FR", "LowerLeg_BL", "LowerLeg_BR", "Jaw"]
PART_DENSITY = {"Head": 1.4, "Jaw": 1.4, "Torso": 1.0, "Tail1": 0.8, "Tail2": 0.8}
LEG_DENSITY = 0.9
NORMAL_STRENGTH = 3.0
# Edge padding over the whole atlas (the islands cover only a few percent): black or unfilled texels darken the wolf in
# downscaled maps. 1024 is the largest wrapped 4-neighbour distance in a 1024 px map (512 + 512).
PAD = 1024
TOLERANCE = 2.0 / 255  # painted colour against the intended material colour
CONSUME = ("Colour map = SurfaceAppearance.ColorMap (sRGB), normal map = NormalMap (OpenGL +Y), roughness map = "
           "RoughnessMap; mesh UV layer FurUV is TEXCOORD_0, one material, no vertex colours; export the objects of "
           "assets/source/creatures-wolf-v1-fur.blend (same names and positions as the flat source)")
PROVENANCE = ("procedural colour maps, own work: flat material colours of the toy-style source mesh (chosen after the "
              "owner's design sheet, nothing sampled, copied or stored). Project licence applies; no third-party rights")

MATERIALS = {m["name"]: m for m in json.loads(SPEC.read_text(encoding="utf-8"))["materials"]}
CHANNELS = sorted(MATERIALS)  # one channel per material
SIGMA = {c: 0.0 for c in CHANNELS}


def classify(part, mat, ext, cen):
    return mat  # an unknown material fails in CHANNELS.index


def wanted(name):
    return np.array(MATERIALS[name]["srgb255"], np.float32) / 255


def fur_maps(S, tm):
    n = len(S["P"])
    col = np.zeros((n, 3), np.float32)
    rough = np.zeros(n, np.float32)
    for name in CHANNELS:
        m = S["mat"] == name
        col[m] = wanted(name)
        rough[m] = MATERIALS[name]["roughness"]
    return col, np.full(n, 0.5, np.float32), rough


def probes(L, tb):
    return {}


def material_probes(tb, colour_map, size):
    """Per material: every texel owned by one of its triangles: mean colour and worst deviation from the intended
    colour. A material that owns no texel at all fails."""
    tri_id = FT.rasterise(tb, size)[0]
    owner = np.where(tri_id >= 0, tri_id, 0)
    out = {}
    for name in CHANNELS:
        sel = (tri_id >= 0) & (tb.tri_mat[owner] == name)
        got = colour_map[sel]
        out[name] = {"texels": int(sel.sum()), "faces": int(len(np.unique(tri_id[sel]))),
                     "meanSrgb": [round(float(x), 3) for x in got.mean(0)] if len(got) else None,
                     "maxError": round(float(np.abs(got - wanted(name)).max()), 4) if len(got) else None}
    return out


def expect(p):
    errs = []
    for name in CHANNELS:
        r = p.get(name)
        if not r or not r["texels"]:
            errs.append(f"{name}: no texel to check")
        elif r["maxError"] > TOLERANCE:
            errs.append(f"{name}: painted colour differs from the material by {r['maxError']}")
    return errs
