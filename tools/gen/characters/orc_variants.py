"""Orc character VARIANT portfolio for enemy rigs (Eldoria): modules + recipes + renders.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/orc_variants.py -- \
    [--out assets/source/eldoria-characters-orc-variants-v1.blend] [--specs assets/specs] \
    [--render assets/previews/characters-orc-variants-v1] [--only id,id] [--no-render] [--threads N]

What it makes (see docs/CHARACTER-PIPELINE.md):
- a MODULE LIBRARY, one Blender mesh per module (identity local transform under a 'ROOT | ...' empty):
  body modules (head faces, torso shapes, hook hand, peg leg ...) and closed per-body-part clothing/armour
  shells and accessories (hair, helmets, tusks, scars, paint ...), all sculpted against the real body module;
- ASSEMBLED VARIANTS ('VARIANT | ...' objects sharing the module mesh data) built by the R15 joint chain with a
  per-part scale table per body type, object-linked skin-tone/recolour material overrides;
- a spec JSON (modules, slots, attachments, tris, bounding boxes, body types, recipes, QA) and preview renders.

Rules baked in: one fixed fit transform per R15 part derived from the BASE orc part (never fit per variant);
accessory origins are measured rig attachments (r15-reference-rig.json); no weapons; deterministic; refuses to
overwrite an existing .blend. The per-part body-type scales are for ENEMY RIGS only (they differ from the
player's Humanoid BODY_SCALES); Studio fit is UNVERIFIED.
"""
import argparse
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import orc_body as ob  # noqa: E402  (guarded by __main__: import has no side effects beyond palette/rig load)
import variant_common as vc  # noqa: E402
import variant_qa as vc_qa  # noqa: E402
from variant_common import (Geo, R, aligned, box, ellipsoid, loft, ring_loft, spike, spline, torus,  # noqa: E402
                            tube, vmul)

KIT_ID = "characters-orc-variants-v1"
SOURCE_REL = "assets/source/eldoria-characters-orc-variants-v1.blend"
RIG_REL = "assets/specs/r15-reference-rig.json"
LIB_NAME = "Eldoria | Orc Variants Modules"
VAR_NAME = "Eldoria | Orc Variants"
MESH_PREFIX = "OrcV_"  # names of the library meshes and objects
REPO = vc.REPO
RIG = vc.Rig(REPO / RIG_REL)

# --------------------------------------------------------------------------- palette
TONES = {  # skin, dark skin (sRGB)
    "olive": ((104, 130, 70), (66, 88, 46)),
    "grey_green": ((112, 130, 106), (72, 86, 70)),
    "dark_moss": ((64, 92, 52), (38, 58, 34)),
    "brown_olive": ((124, 116, 70), (84, 76, 46)),
    "pale_ash": ((152, 160, 134), (106, 114, 94)),
    "ember_brown": ((130, 94, 64), (90, 62, 42)),
    "bog_teal": ((80, 120, 104), (50, 80, 70)),
}
for _t, (_s, _d) in TONES.items():
    cc.PALETTE[f"OrcV_Skin_{_t}"] = (_s, 0.0, 0.65)
    cc.PALETTE[f"OrcV_SkinDark_{_t}"] = (_d, 0.0, 0.7)

_PAL = {  # name: (sRGB, metallic, roughness)
    "Cloth_Sack": ((172, 150, 108), 0.0, 0.9), "Cloth_Rag": ((116, 108, 92), 0.0, 0.9),
    "Cloth_Dark": ((50, 46, 50), 0.0, 0.9), "Cloth_Red": ((128, 34, 28), 0.0, 0.85),
    "Cloth_Blue": ((44, 62, 104), 0.0, 0.85), "Cloth_Ochre": ((170, 126, 58), 0.0, 0.85),
    "Cloth_Green": ((66, 82, 50), 0.0, 0.85), "Bandage": ((206, 196, 172), 0.0, 0.9),
    "Leather": ((98, 64, 40), 0.0, 0.7), "LeatherDark": ((56, 38, 28), 0.0, 0.7),
    "LeatherTan": ((142, 104, 64), 0.0, 0.7),
    "Fur_Grey": ((150, 142, 126), 0.0, 0.95), "Fur_Dark": ((72, 56, 44), 0.0, 0.95),
    "Fur_Tawny": ((152, 110, 62), 0.0, 0.95), "Fur_White": ((214, 208, 194), 0.0, 0.95),
    "Iron": ((84, 86, 94), 0.4, 0.55), "IronDark": ((50, 52, 58), 0.35, 0.6),
    "Rust": ((128, 68, 38), 0.15, 0.8), "Bronze": ((150, 110, 56), 0.4, 0.5),
    "Steel": ((150, 156, 166), 0.45, 0.45), "Gold": ((186, 148, 52), 0.5, 0.4),
    "Bone": ((218, 204, 170), 0.0, 0.7), "BoneDark": ((166, 148, 110), 0.0, 0.75),
    "Wood": ((112, 78, 46), 0.0, 0.8), "WoodDark": ((70, 50, 34), 0.0, 0.8),
    "Hair_Black": ((28, 24, 24), 0.0, 0.75), "Hair_Brown": ((72, 46, 30), 0.0, 0.75),
    "Hair_Grey": ((122, 120, 116), 0.0, 0.75), "Hair_White": ((208, 206, 198), 0.0, 0.75),
    "Hair_Red": ((122, 48, 28), 0.0, 0.75), "Hair_Blond": ((176, 144, 86), 0.0, 0.75),
    "Paint_Red": ((150, 30, 26), 0.0, 0.8), "Paint_White": ((222, 220, 208), 0.0, 0.8),
    "Paint_Blue": ((40, 70, 140), 0.0, 0.8), "Paint_Black": ((20, 20, 22), 0.0, 0.8),
    "Paint_Yellow": ((200, 160, 40), 0.0, 0.8),
    "Cord": ((90, 64, 42), 0.0, 0.8), "Scar": ((156, 164, 130), 0.0, 0.7),
    "Eye_Red": ((200, 50, 30), 0.0, 0.3), "Eye_Pale": ((214, 204, 150), 0.0, 0.3),
    "Eye_Amber": ((214, 160, 40), 0.0, 0.3),
}
for _n, _v in _PAL.items():
    cc.PALETTE[f"OrcV_{_n}"] = _v


def M(name):
    return f"OrcV_{name}"


SKIN, DARK, BONE_B, EYE_B, MOUTH, NAIL = (ob.SKIN, ob.DARK, ob.BONE, ob.EYE, ob.MOUTH, ob.NAIL)

# --------------------------------------------------------------------------- body modules (raw, builder units)


def prof(pts, y):
    """Piecewise-linear profile through (y, value) points (clamped)."""
    if y <= pts[0][0]:
        return pts[0][1]
    for (y0, v0), (y1, v1) in zip(pts, pts[1:]):
        if y <= y1:
            return v0 + (v1 - v0) * (y - y0) / (y1 - y0)
    return pts[-1][1]


FLAT1 = [(-1.0, 1.0), (1.0, 1.0)]

HEAD_DEF = dict(w=1.0, wj=1.0, zf=1.0, zb=1.0, jaw=(1.0, 1.0, 1.0), jaw_dy=0.0, jaw_dz=0.0, muzzle=1.0,
                nose="flat", nose_s=1.0, brow=1.0, brow_tilt=16, cheek=1.0, cheek_dy=0.0, eye=1.0,
                eye_dx=0.0, eye_dy=0.0, ears=("full", "full"), ear_len=1.0, ear_w=1.0, ear_droop=0.0,
                teeth=1.0, lip=1.0, wrinkles=False, bags=False, lash=False)


def _nose(g, kind, k):
    if kind == "flat":
        ellipsoid(g, (0, 0.03, -0.49), (0.13 * k, 0.095 * k, 0.10 * k), SKIN, u=10, v=6)
        ellipsoid(g, (0, 0.15, -0.47), (0.075 * k, 0.11 * k, 0.06 * k), SKIN, rot=(18, 0, 0), u=8, v=5)
        dx = 0.06 * k
    elif kind == "broad":
        ellipsoid(g, (0, 0.03, -0.49), (0.19 * k, 0.10 * k, 0.10 * k), SKIN, u=10, v=6)
        ellipsoid(g, (0, 0.14, -0.46), (0.10 * k, 0.10 * k, 0.05 * k), SKIN, rot=(14, 0, 0), u=8, v=5)
        dx = 0.09 * k
    elif kind == "narrow":
        ellipsoid(g, (0, 0.03, -0.50), (0.09 * k, 0.085 * k, 0.10 * k), SKIN, u=10, v=6)
        ellipsoid(g, (0, 0.16, -0.48), (0.05 * k, 0.13 * k, 0.055 * k), SKIN, rot=(22, 0, 0), u=8, v=5)
        dx = 0.04 * k
    elif kind == "broken":
        ellipsoid(g, (0.03, 0.03, -0.49), (0.13 * k, 0.095 * k, 0.10 * k), SKIN, u=10, v=6)
        ellipsoid(g, (0.06, 0.15, -0.47), (0.075 * k, 0.11 * k, 0.06 * k), SKIN, rot=(18, 0, -16), u=8, v=5)
        ellipsoid(g, (-0.05, 0.12, -0.485), (0.05, 0.055, 0.04), DARK, u=6, v=4)  # healed knuckle
        dx = 0.06 * k
    elif kind == "hook":
        ellipsoid(g, (0, -0.02, -0.52), (0.11 * k, 0.10 * k, 0.12 * k), SKIN, u=10, v=6)
        ellipsoid(g, (0, 0.14, -0.48), (0.065 * k, 0.16 * k, 0.07 * k), SKIN, rot=(25, 0, 0), u=8, v=5)
        dx = 0.05 * k
    else:  # snub
        ellipsoid(g, (0, 0.045, -0.475), (0.10 * k, 0.08 * k, 0.085 * k), SKIN, u=10, v=6)
        ellipsoid(g, (0, 0.14, -0.45), (0.06 * k, 0.09 * k, 0.05 * k), SKIN, rot=(10, 0, 0), u=8, v=5)
        dx = 0.045 * k
    ny = {"hook": -0.07, "snub": -0.01}.get(kind, -0.035)
    for s in (1, -1):
        ellipsoid(g, (dx * s + (0.03 if kind == "broken" else 0.0), ny, -0.545), (0.032, 0.02, 0.03), MOUTH, u=6, v=4)


def _ear(g, s, kind, length, width, droop):
    v0 = len(g.verts)
    if kind == "missing":
        ellipsoid(g, (0.43 * s, 0.08, 0.09), (0.045, 0.07, 0.07), SKIN, u=6, v=4)
        ellipsoid(g, (0.47 * s, 0.09, 0.10), (0.02, 0.05, 0.045), DARK, u=6, v=4)  # scar tissue
    else:
        if kind == "torn":
            length *= 0.55
        d = Vector((0.45 * s * (1 + droop), 0.55 * (1 - droop * 0.6), 0.70))
        loft(g, [R(0.0, 0.04 * width, 0.12 * width, 0.10 * width, e=2.0),
                 R(0.11 * length, 0.045 * width, 0.14 * width, 0.10 * width, e=2.0),
                 R(0.22 * length, 0.035 * width, 0.08 * width, 0.06 * width, e=2.0)], SKIN, segs=8,
             bottom=(0, -0.03, 0.0), top=(0, 0.34 * length, 0.03), rot=aligned(d), offset=(0.41 * s, 0.07, 0.08))
        ellipsoid(g, (0.47 * s, 0.07 + 0.08 * length, 0.13), (0.03, 0.11 * length, 0.07), DARK,
                  rot=(-40, 0, -35 * s), u=6, v=4)
        if kind == "torn":  # ragged notch
            ellipsoid(g, (0.55 * s, 0.17, 0.17), (0.03, 0.05, 0.04), DARK, u=6, v=4)
    g.mark("ear", v0)


def head(**kw):
    p = dict(HEAD_DEF)
    p.update(kw)
    g = Geo()

    def mw(y):
        if y <= -0.32:
            return p["wj"]
        if y >= 0.05:
            return p["w"]
        return p["wj"] + (p["w"] - p["wj"]) * (y + 0.32) / 0.37

    defs = [(-0.585, 0.36, 0.30, 0.36, 0.05), (-0.45, 0.40, 0.33, 0.40, 0.05), (-0.32, 0.47, 0.42, 0.42, 0.02),
            (-0.15, 0.52, 0.47, 0.46, 0.0), (0.05, 0.50, 0.48, 0.52, 0.0), (0.22, 0.47, 0.49, 0.55, 0.0),
            (0.38, 0.42, 0.42, 0.53, 0.0), (0.50, 0.32, 0.30, 0.42, 0.04), (0.565, 0.17, 0.15, 0.24, 0.05)]
    rings = [R(y, rx * mw(y), zf * p["zf"], zb * p["zb"], cz=cz) for y, rx, zf, zb, cz in defs]
    loft(g, rings, SKIN, segs=20, bottom=(0, -0.591, 0.05), top=(0, 0.591, 0.05))
    jw, jh, jd = p["jaw"]
    mwid = p["muzzle"]
    ellipsoid(g, (0, -0.30 + p["jaw_dy"], -0.17 + p["jaw_dz"]), (0.45 * jw, 0.17 * jh, 0.36 * jd), SKIN, u=12, v=7,
              e=3.0)
    ellipsoid(g, (0, -0.075, -0.40), (0.30 * mwid, 0.11, 0.15), SKIN, u=12, v=7)
    ellipsoid(g, (0, -0.195, -0.47), (0.27 * mwid, 0.05 * p["lip"], 0.07), DARK, u=10, v=5)
    ellipsoid(g, (0, -0.15, -0.49), (0.23 * mwid, 0.022, 0.05), MOUTH, u=10, v=4)
    t = p["teeth"]
    for s in (1, -1):
        ellipsoid(g, (0.12 * s, -0.12, -0.525), (0.035 * t, 0.055 * t, 0.03 * t), BONE_B, rot=(0, 0, -8 * s), u=6,
                  v=4)
    _nose(g, p["nose"], p["nose_s"])
    for s in (1, -1):
        ch = p["cheek"]
        ellipsoid(g, (0.30 * s, 0.03 + p["cheek_dy"], -0.33), (0.16 * ch, 0.10 * ch, 0.12 * ch), SKIN, u=8, v=5)
        br = p["brow"]
        ellipsoid(g, (0.20 * s, 0.245, -0.455), (0.20, 0.06 * br, 0.08 * br), DARK, rot=(0, 0, p["brow_tilt"] * s),
                  u=10, v=5)
        e = p["eye"]
        ex, ey = 0.20 * s + p["eye_dx"] * s, 0.145 + p["eye_dy"]
        ellipsoid(g, (ex, ey, -0.445), (0.075 * e, 0.045 * e, 0.045 * e), EYE_B, u=8, v=5)
        ellipsoid(g, (ex, ey, -0.487), (0.022 * e, 0.032 * e, 0.012), MOUTH, u=6, v=4)
        if p["bags"]:  # sunken eye bags (old / tired)
            ellipsoid(g, (ex, ey - 0.075, -0.435), (0.085, 0.035, 0.04), DARK, u=6, v=3)
        if p["lash"]:  # darker lid line above the eye
            ellipsoid(g, (ex, ey + 0.055, -0.45), (0.085, 0.015, 0.03), MOUTH, rot=(0, 0, 8 * s), u=8, v=4)
        # ears: character left = Roblox -X
        _ear(g, s, p["ears"][1] if s > 0 else p["ears"][0], p["ear_len"], p["ear_w"], p["ear_droop"])
    if p["wrinkles"]:  # forehead and cheek creases as shallow dark bars
        for y in (0.33, 0.40, 0.47):
            ellipsoid(g, (0, y, -0.42 + (y - 0.33) * 0.35), (0.22, 0.012, 0.05), DARK, u=6, v=3)
        for s in (1, -1):
            ellipsoid(g, (0.28 * s, -0.06, -0.43), (0.015, 0.09, 0.04), DARK, rot=(0, 0, 18 * s), u=6, v=3)
    return g


HEADS = {
    "base": dict(),
    "brute": dict(w=1.08, wj=1.12, zf=1.02, jaw=(1.14, 1.2, 1.14), jaw_dz=-0.03, muzzle=1.1, brow=1.35, cheek=1.1,
                  nose_s=1.1, nose="flat", ear_len=0.9),
    "sharp": dict(w=0.9, wj=0.84, jaw=(0.72, 0.9, 0.88), muzzle=0.85, nose="narrow", brow=0.9, brow_tilt=22,
                  cheek=0.9, eye=1.05, ear_len=1.15, ear_w=0.9, teeth=0.85),
    "flatnose": dict(w=1.04, wj=1.06, jaw=(1.04, 1.0, 1.0), nose="broad", nose_s=1.12, cheek=1.2, brow=1.1,
                     brow_tilt=12, muzzle=1.06, lip=1.3),
    "broken": dict(nose="broken", brow=1.2, jaw=(1.0, 1.05, 1.0), cheek=1.05, teeth=1.2, eye=0.95, eye_dy=-0.01),
    "noear": dict(ears=("missing", "full"), brow=1.1, jaw=(1.05, 1.05, 1.02), nose="broad", nose_s=0.95),
    "female_a": dict(w=0.92, wj=0.86, zf=0.97, jaw=(0.8, 0.82, 0.86), muzzle=0.8, nose="snub", nose_s=1.0,
                     brow=0.7, brow_tilt=10, cheek=1.0, cheek_dy=0.03, eye=1.2, eye_dy=0.01, lip=1.5, teeth=0.6,
                     ear_len=1.1, ear_w=0.85, lash=True),
    "female_b": dict(w=0.9, wj=0.8, zb=0.95, jaw=(0.72, 0.78, 0.8), muzzle=0.78, nose="narrow", nose_s=0.95,
                     brow=0.6, brow_tilt=24, cheek=0.85, cheek_dy=0.05, eye=1.3, eye_dy=0.015, eye_dx=0.01, lip=1.4,
                     teeth=0.55, ear_len=1.45, ear_w=0.85, ear_droop=0.0, lash=True),
    "elder": dict(w=0.98, wj=0.95, jaw=(0.95, 1.0, 1.0), nose="hook", nose_s=1.05, brow=1.5, brow_tilt=8,
                  cheek=0.65, cheek_dy=-0.04, eye=0.85, eye_dy=-0.012, ear_len=1.25, ear_droop=0.55, teeth=0.8,
                  wrinkles=True, bags=True),
    "grunt": dict(w=0.9, wj=0.9, zf=0.94, zb=0.94, jaw=(0.82, 0.8, 0.8), muzzle=0.85, nose="snub", nose_s=1.15,
                  brow=0.95, eye=1.25, eye_dy=-0.01, ear_len=1.3, ear_w=1.1, teeth=1.3),
    "hawk": dict(w=0.94, wj=0.9, jaw=(0.85, 0.95, 0.95), nose="hook", nose_s=1.15, brow=1.2, brow_tilt=20, cheek=0.8,
                 eye=0.9, eye_dy=-0.005, ear_len=1.1, bags=True),
}

UT_RINGS = [(-0.849, 0.86, 0.45, 0.43, 2.2), (-0.62, 0.88, 0.50, 0.42, 2.2), (-0.30, 0.87, 0.48, 0.44, 2.2),
            (0.0, 0.91, 0.44, 0.48, 2.2), (0.30, 0.95, 0.44, 0.49, 2.2), (0.52, 0.965, 0.42, 0.48, 2.6),
            (0.70, 0.95, 0.38, 0.44, 2.6), (0.80, 0.70, 0.33, 0.38, 2.2), (0.849, 0.40, 0.29, 0.33, 2.2)]


def upper_torso(wx=FLAT1, zf=FLAT1, zb=FLAT1, pec=(1.0, 0.0, 0.0), trap=1.0, ribs=False, bust=None, lats=False,
                hump=False, clav=False):
    g = Geo()
    rings = [R(y, rx * prof(wx, y), f * prof(zf, y), b * prof(zb, y), e=e) for y, rx, f, b, e in UT_RINGS]
    loft(g, rings, SKIN, segs=24, bottom=(0, -0.849, 0), top=(0, 0.849, 0.02))
    ps, pdy, pdz = pec
    for s in (1, -1):
        ellipsoid(g, (0.42 * s, 0.30 + pdy, -0.22 + pdz), (0.46 * ps, 0.27 * ps, 0.28 * ps), SKIN,
                  rot=(-8, 0, 8 * s), u=12, v=8, e=2.4)
        ellipsoid(g, (0.48 * s, 0.67, 0.05), (0.52 * trap, 0.15 * trap, 0.34 * trap), SKIN, rot=(0, 0, -20 * s),
                  u=12, v=7)
        if ribs:  # visible rib lines (dark) on the flanks
            for k, y in enumerate((-0.52, -0.30, -0.08, 0.14)):
                ellipsoid(g, (0.40 * s, y, -0.30 - 0.0 * k), (0.34, 0.024, 0.08), DARK, rot=(0, 0, 14 * s), u=8, v=4)
        if bust:
            bs, by = bust
            ellipsoid(g, (0.26 * s, by, -0.36), (0.27 * bs, 0.25 * bs, 0.2 * bs), SKIN, rot=(-10, 0, 6 * s), u=10,
                      v=7)
        if lats:
            ellipsoid(g, (0.62 * s, -0.05, 0.22), (0.30, 0.55, 0.22), SKIN, rot=(0, 0, 10 * s), u=10, v=7)
        if clav:
            ellipsoid(g, (0.34 * s, 0.62, -0.30), (0.34, 0.03, 0.05), DARK, rot=(0, 0, -14 * s), u=8, v=4)
    if hump:
        ellipsoid(g, (0, 0.36, 0.40), (0.62, 0.42, 0.34), SKIN, u=12, v=7)
    return g


LT_RINGS = [(-0.2005, 0.98, 0.46, 0.47), (-0.10, 0.99, 0.48, 0.49), (0.08, 0.94, 0.48, 0.48), (0.2005, 0.86, 0.45, 0.43)]


def lower_torso(wx=FLAT1, zf=FLAT1, zb=FLAT1, glute=1.0):
    g = Geo()
    rings = [R(y, rx * prof(wx, y), f * prof(zf, y), b * prof(zb, y)) for y, rx, f, b in LT_RINGS]
    loft(g, rings, SKIN, segs=28, bottom=(0, -0.2005, 0), top=(0, 0.2005, 0))
    for s in (1, -1):
        ellipsoid(g, (0.44 * s, -0.04, 0.24), (0.42 * glute, 0.15 * glute, 0.26 * glute), SKIN, u=12, v=8)
    return g


UPPER_TORSOS = {
    "base": dict(),
    "fat": dict(wx=[(-0.85, 1.14), (-0.6, 1.24), (-0.3, 1.28), (0.0, 1.2), (0.3, 1.1), (0.55, 1.0), (0.85, 1.0)],
                zf=[(-0.85, 1.72), (-0.6, 1.82), (-0.3, 1.62), (0.0, 1.28), (0.3, 1.05), (0.55, 1.0), (0.85, 1.0)],
                zb=[(-0.85, 1.15), (-0.3, 1.2), (0.3, 1.1), (0.85, 1.0)], pec=(1.1, -0.12, 0.02), trap=1.05),
    "gaunt": dict(wx=[(-0.85, 0.84), (-0.3, 0.8), (0.3, 0.86), (0.55, 0.94), (0.85, 1.0)],
                  zf=[(-0.85, 0.78), (0.0, 0.76), (0.4, 0.84), (0.85, 1.0)], zb=[(-0.85, 0.82), (0.4, 0.86),
                                                                                 (0.85, 1.0)],
                  pec=(0.78, 0.0, 0.0), trap=0.95, ribs=True, clav=True),
    "brute": dict(wx=[(-0.85, 1.04), (-0.3, 1.1), (0.3, 1.1), (0.55, 1.06), (0.85, 1.0)],
                  zf=[(-0.85, 1.02), (0.3, 1.14), (0.85, 1.0)], zb=[(-0.85, 1.05), (0.3, 1.12), (0.85, 1.0)],
                  pec=(1.22, 0.02, -0.03), trap=1.3, lats=True),
    "female": dict(wx=[(-0.85, 0.9), (-0.55, 0.78), (-0.3, 0.8), (0.0, 0.88), (0.3, 0.94), (0.55, 0.97),
                       (0.85, 1.0)],
                   zf=[(-0.85, 0.86), (-0.3, 0.84), (0.2, 0.96), (0.85, 1.0)], zb=[(-0.85, 0.9), (0.85, 1.0)],
                   pec=(0.72, -0.05, 0.0), trap=0.85, bust=(1.0, 0.16), clav=True),
    "hunch": dict(wx=[(-0.85, 0.94), (0.2, 1.0), (0.85, 1.0)],
                  zf=[(-0.85, 0.9), (0.3, 0.92), (0.6, 0.86), (0.85, 0.9)],
                  zb=[(-0.85, 1.05), (0.0, 1.2), (0.3, 1.45), (0.52, 1.55), (0.7, 1.4), (0.85, 1.1)],
                  trap=1.2, hump=True, ribs=True),
}
LOWER_TORSOS = {
    "base": dict(),
    "fat": dict(wx=[(-0.2, 1.2), (0.2, 1.24)], zf=[(-0.2, 1.38), (0.2, 1.72)], zb=[(-0.2, 1.2), (0.2, 1.15)],
                glute=1.2),
    "gaunt": dict(wx=[(-0.2, 0.9), (0.2, 0.84)], zf=[(-0.2, 0.82), (0.2, 0.78)], zb=[(-0.2, 0.86), (0.2, 0.84)],
                  glute=0.8),
    "female": dict(wx=[(-0.2, 1.1), (0.0, 1.08), (0.2, 0.9)], zf=[(-0.2, 0.9), (0.2, 0.86)],
                   zb=[(-0.2, 1.15), (0.2, 0.95)], glute=1.15),
}


def hand_hook():
    """LeftHand module 'hook': bound stump, leather cuff, iron socket and a J-shaped hook. Wrist/grip unchanged."""
    g = Geo()
    L, LD, IR, IRD = M("Leather"), M("LeatherDark"), M("Iron"), M("IronDark")
    loft(g, [R(0.13, 0.34, 0.30, 0.32, cz=0.0), R(0.05, 0.42, 0.38, 0.40), R(-0.04, 0.38, 0.34, 0.36),
             R(-0.10, 0.28, 0.25, 0.26)], SKIN, segs=20, bottom=(0, -0.13, 0.0), top=(0, 0.158, 0.0))
    loft(g, [R(0.15, 0.46, 0.42, 0.43), R(0.04, 0.50, 0.46, 0.47), R(-0.08, 0.44, 0.40, 0.41)], LD, segs=20,
         bottom=(0, -0.08, 0.0), top=(0, 0.15, 0.0))
    loft(g, [R(0.12, 0.505, 0.465, 0.475), R(0.095, 0.505, 0.465, 0.475)], L, segs=20, bottom=(0, 0.09, 0.0),
         top=(0, 0.125, 0.0))  # strap
    loft(g, [R(-0.07, 0.34, 0.31, 0.32), R(-0.17, 0.30, 0.27, 0.28)], IRD, segs=16, bottom=(0, -0.19, 0.0),
         top=(0, -0.05, 0.0))
    ctrl = [(0, -0.15, 0.0), (0, -0.40, 0.0), (0, -0.60, -0.10), (0, -0.62, -0.34), (0, -0.46, -0.52),
            (0, -0.24, -0.50), (0, -0.14, -0.42)]
    pts = spline(ctrl, per=3)
    n = len(pts)
    radii = [0.12 - 0.07 * (k / (n - 1)) ** 1.5 for k in range(n - 1)] + [0.0]
    tube(g, pts, radii, IR, segs=8, up=(1, 0, 0))
    return g


def leg_peg():
    """LeftLowerLeg module 'peg': calf stump above the knee, leather socket with straps, wooden peg."""
    g = Geo()
    WD, W, L, LD, IRD = M("WoodDark"), M("Wood"), M("Leather"), M("LeatherDark"), M("IronDark")
    loft(g, [R(-0.05, 0.28, 0.26, 0.27), R(0.06, 0.37, 0.34, 0.35), R(0.20, 0.48, 0.48, 0.47),
             R(0.413, 0.42, 0.40, 0.40), R(0.54, 0.36, 0.34), R(0.62, 0.25, 0.23)],
         SKIN, segs=28, bottom=(0, -0.09, 0), top=(0, 0.6505, 0), e=2.0)
    ellipsoid(g, (0.0, 0.2, 0.22), (0.38, 0.26, 0.24), SKIN, u=10, v=6)  # shortened calf
    loft(g, [R(0.12, 0.40, 0.38, 0.38), R(0.02, 0.45, 0.42, 0.42), R(-0.14, 0.38, 0.35, 0.36),
             R(-0.27, 0.27, 0.25, 0.25)], L, segs=24, bottom=(0, -0.31, 0), top=(0, 0.15, 0))
    for y, r in ((0.09, 0.445), (-0.02, 0.485), (-0.13, 0.425)):  # straps around the socket
        loft(g, [R(y + 0.025, r, r * 0.93, r * 0.93), R(y - 0.025, r, r * 0.93, r * 0.93)], LD, segs=24,
             bottom=(0, y - 0.025, 0), top=(0, y + 0.025, 0))
    loft(g, [R(-0.22, 0.22, 0.22, 0.22), R(-0.40, 0.19, 0.19, 0.19), R(-0.60, 0.18, 0.18, 0.18)], W, segs=14,
         bottom=(0, -0.2, 0), top=(0, -0.6505, 0))
    loft(g, [R(-0.33, 0.235, 0.235, 0.235), R(-0.37, 0.235, 0.235, 0.235)], IRD, segs=14, bottom=(0, -0.375, 0),
         top=(0, -0.325, 0))
    # grain notches
    ellipsoid(g, (0.07, -0.48, -0.15), (0.03, 0.09, 0.03), WD, u=6, v=4)
    return g


def foot_peg():
    """LeftFoot module 'peg': peg tip with an iron ferrule; bottom at the standard foot bottom (y = -0.156)."""
    g = Geo()
    W, IRD = M("Wood"), M("IronDark")
    loft(g, [R(-0.07, 0.165, 0.165, 0.165), R(0.06, 0.17, 0.17, 0.17)], W, segs=14, bottom=(0, -0.08, 0),
         top=(0, 0.156, 0))
    loft(g, [R(-0.06, 0.20, 0.20, 0.20), R(-0.10, 0.2, 0.2, 0.2)], IRD, segs=14, bottom=(0, -0.156, 0),
         top=(0, -0.06, 0))
    loft(g, [R(0.12, 0.215, 0.215, 0.215), R(0.075, 0.215, 0.215, 0.215)], IRD, segs=14, bottom=(0, 0.07, 0),
         top=(0, 0.125, 0))  # joint ring over the step
    return g


def _sided(fn):
    return lambda: fn()


def base_builder(part):
    gen, _ = vc.split_part(part)
    return {"UpperArm": ob.build_upper_arm, "LowerArm": ob.build_lower_arm, "Hand": ob.build_hand,
            "UpperLeg": ob.build_upper_leg, "LowerLeg": ob.build_lower_leg, "Foot": ob.build_foot}[gen]


# generic part -> style -> builder returning the raw LEFT (or centre) geometry in builder units
BODY_STYLES = {
    "Head": {k: (lambda kw=kw: head(**kw)) for k, kw in HEADS.items()},
    "UpperTorso": {k: (lambda kw=kw: upper_torso(**kw)) for k, kw in UPPER_TORSOS.items()},
    "LowerTorso": {k: (lambda kw=kw: lower_torso(**kw)) for k, kw in LOWER_TORSOS.items()},
    "UpperArm": {"base": ob.build_upper_arm},
    "LowerArm": {"base": ob.build_lower_arm},
    "Hand": {"base": ob.build_hand, "hook": hand_hook},
    "UpperLeg": {"base": ob.build_upper_leg},
    "LowerLeg": {"base": ob.build_lower_leg, "peg": leg_peg},
    "Foot": {"base": ob.build_foot, "peg": foot_peg},
}


def raw_geo(part, style):
    gen, side = vc.split_part(part)
    g = Geo.adopt(BODY_STYLES[gen][style]()) if gen not in ("Head", "UpperTorso", "LowerTorso") and \
        style == "base" else BODY_STYLES[gen][style]()
    if not isinstance(g, Geo):
        g = Geo.adopt(g)
    return g.mirrored_x() if side == "R" else g


# (generic part, style) pairs whose raw geometry is already in fitted part-local studs (e.g. hero hands); empty by default
PREFITTED = set()


def build_fits():
    """One fit transform per R15 part from the BASE orc part (orc_body builders, mirrored for the right side)."""
    fits = {}
    for part in vc.PARTS:
        fn, mirror = ob.BUILDERS[part]
        base = Geo.adopt(fn())
        if mirror:
            base = base.mirrored_x()
        fits[part] = vc.Fit(base, RIG.size(part))
    return fits


# =========================================================================== styles (shells + accessories)
# A style is a named set of per-part modules sculpted against the real body module of that part.
# slot = '<generic part>.<slot name>'; attach = measured rig attachment ('{S}' = Left/Right) that becomes the origin.
STYLES = {}
DEFAULT_ATTACH = {"Head": "HatAttachment", "UpperTorso": "BodyFrontAttachment", "LowerTorso": "WaistCenterAttachment",
                  "UpperArm": "{S}ShoulderAttachment", "LowerArm": "{S}ElbowRigAttachment",
                  "Hand": "{S}GripAttachment", "UpperLeg": "{S}HipRigAttachment",
                  "LowerLeg": "{S}KneeRigAttachment", "Foot": "{S}FootAttachment"}


def style(name, category, kind, desc, excludes=()):
    """Decorator-free registration: returns a dict the part builders are added to with part()."""
    STYLES[name] = {"category": category, "kind": kind, "desc": desc, "parts": {}, "excludes": list(excludes)}
    return STYLES[name]


def part(st, gen, slot, fn, attach=None):
    st["parts"][gen] = {"slot": slot, "fn": fn, "attach": attach or DEFAULT_ATTACH[gen]}


def adiff(a, b):
    return (a - b + 180.0) % 360.0 - 180.0


def jag(n, amp, phase=0.0):
    """Ragged hem: offsets in [-amp, 0]."""
    return lambda a: -amp * (0.5 + 0.5 * math.sin(math.radians(a) * n + phase))


def pad(geo, p, n, rx, ry, height, emb, mat, up=(0, 1, 0), segs=14):
    """Closed rounded disc lying on a surface point p with normal n (patches, plates, buckles)."""
    n = Vector(n).normalized()
    u = (Vector(up) - n * Vector(up).dot(n)).normalized()
    v = n.cross(u)

    def ring(sc, off):
        return [p + u * math.cos(2 * math.pi * k / segs) * rx * sc + v * math.sin(2 * math.pi * k / segs) * ry * sc +
                n * off for k in range(segs)]

    ring_loft(geo, [ring(1.0, -emb), ring(1.0, height * 0.55), ring(0.8, height)], mat)


def hit(c, origin, direction):
    h = c.surf.ray(origin, direction)
    return h


def front_hit(c, x, y):
    return c.surf.ray((x, y, -4.0), (0, 0, 1))


def skull(geo, p, s=1.0, mat=None, facing=(0, 0, -1)):
    """Small trophy skull (cranium, jaw, eye sockets) centred at p, facing -Z."""
    B, D = mat or M("Bone"), M("Paint_Black")
    ellipsoid(geo, (p[0], p[1] + 0.03 * s, p[2]), (0.12 * s, 0.11 * s, 0.12 * s), B, u=8, v=5)
    box(geo, (p[0], p[1] - 0.09 * s, p[2] - 0.025 * s), (0.12 * s, 0.07 * s, 0.1 * s), B)
    for sx in (1, -1):
        ellipsoid(geo, (p[0] + 0.05 * s * sx, p[1] + 0.02 * s, p[2] - 0.095 * s), (0.034 * s, 0.04 * s, 0.03 * s), D,
                  u=6, v=3)


# ------------------------------------------------------------------ Head: hair
def _hair_cap(c, mat, y0=0.15, t=0.06, rows=6, hem=None, mask=None, cap=True):
    return c.wrap_noear(mat, y0, 0.55, rows=rows, cols=20, t=t, cap_top=cap, hem=hem, mask=mask)


def _hairline(a_front=44, y_line=0.36):
    return lambda y, a: not (abs(adiff(a, 0)) < a_front and y < y_line)


def hair_topknot(c):
    H, CD = M("Hair_Grey"), M("Cord")
    c.strip(H, vc.down_rays([(0, -0.30), (0, 0.0), (0, 0.46)], 14), width=0.2, height=0.07, emb=0.06)
    ellipsoid(c.geo, (0, 0.74, 0.12), (0.2, 0.2, 0.2), H, u=10, v=6)
    torus(c.geo, (0, 0.6, 0.12), (0, 1, 0.0), 0.15, 0.03, CD, major=12, minor=5)
    pts = spline([(0, 0.78, 0.15), (0, 0.84, 0.36), (0, 0.66, 0.60), (0, 0.25, 0.68), (0, -0.2, 0.64),
                  (0, -0.55, 0.60)], per=2)
    n = len(pts)
    tube(c.geo, pts, [0.12 - 0.07 * k / n for k in range(n - 1)] + [0.0], H, segs=7)


def hair_braids(c):
    H, B, I = M("Hair_Brown"), M("Bone"), M("IronDark")
    _hair_cap(c, H, y0=0.2, t=0.045, rows=5, mask=_hairline(46, 0.34))
    for s in (1, -1):
        pts = spline([(0.34 * s, 0.14, 0.36), (0.45 * s, -0.25, 0.52), (0.55 * s, -0.7, 0.62),
                      (0.58 * s, -1.15, 0.66), (0.56 * s, -1.5, 0.64)], per=3)
        n = len(pts)
        tube(c.geo, pts, [0.095 - 0.03 * k / n for k in range(n - 1)] + [0.0], H, segs=7)
        for k in (n // 3, 2 * n // 3):
            tube(c.geo, [pts[k] - Vector((0, 0.04, 0)), pts[k] + Vector((0, 0.04, 0))], [0.12, 0.12], I, segs=8)
        ellipsoid(c.geo, tuple(pts[-4]), (0.05, 0.05, 0.05), B, u=6, v=4)


def hair_mohawk(c):
    H = M("Hair_Red")
    c.strip(H, vc.down_rays([(0, -0.40), (0, 0.0), (0, 0.46)], 14), width=0.2, height=0.08, emb=0.06)
    for k in range(9):
        z = -0.36 + 0.105 * k
        h = c.surf.ray((0, 4, z), (0, -1, 0))
        if not h:
            continue
        p = h[0]
        lift = 0.34 + 0.16 * math.sin(math.pi * k / 8)
        spike(c.geo, p - Vector((0, 0.03, 0)), p + Vector((0, lift, 0.10)), 0.085, H, segs=6)


def hair_bald_locks(c):
    H, B = M("Hair_Grey"), M("Bone")
    for s in (1, -1):
        c.wrap_noear(H, 0.12, 0.38, rows=3, arc=(62, 118) if s > 0 else (-118, -62), cols=5, t=0.05)
        pts = spline([(0.36 * s, 0.20, 0.22), (0.50 * s, -0.10, 0.34), (0.56 * s, -0.55, 0.40),
                      (0.58 * s, -1.0, 0.36), (0.58 * s, -1.3, 0.30)], per=3)
        n = len(pts)
        tube(c.geo, pts, [0.075 - 0.03 * k / n for k in range(n - 1)] + [0.0], H, segs=7)
        tube(c.geo, [pts[n // 2] - Vector((0, 0.04, 0)), pts[n // 2] + Vector((0, 0.04, 0))], [0.1, 0.1], B, segs=8)


def hair_mane(c):
    H = M("Hair_Blond")
    _hair_cap(c, H, y0=0.12, t=0.07, rows=5, mask=_hairline(52, 0.38))

    def shape(y, a, r):
        f = vc.smoothstep(-0.30, -0.75, y)
        back = max(0.0, -math.cos(math.radians(a)))
        return max(r, r + f * (0.70 - r) * min(1.0, 0.25 + back * 1.1))

    def tz(y, a):
        return 0.09 + 0.05 * vc.smoothstep(0.0, -1.2, y)

    c.wrap(H, -1.45, 0.20, rows=12, arc=(100, 260), cols=16, t_fn=tz, emb=0.05, shape=shape, dilate=1,
           hem=jag(11, 0.22), check=False, cap_bottom=False)


def hair_crop(c):
    _hair_cap(c, M("Hair_Brown"), y0=0.2, t=0.045, rows=5, mask=_hairline(48, 0.36))


def hair_ponytail(c):
    H, I = M("Hair_Black"), M("IronDark")
    _hair_cap(c, H, y0=0.2, t=0.05, rows=5, mask=_hairline(46, 0.35))
    pts = spline([(0, 0.34, 0.50), (0, 0.46, 0.72), (0, 0.18, 0.86), (0, -0.30, 0.82), (0, -0.85, 0.74),
                  (0, -1.1, 0.7)], per=2)
    n = len(pts)
    tube(c.geo, pts, [0.11 - 0.06 * k / n for k in range(n - 1)] + [0.0], H, segs=7)
    tube(c.geo, [pts[1] - Vector((0, 0.04, 0.0)), pts[1] + Vector((0, 0.04, 0.0))], [0.14, 0.14], I, segs=8)


def hair_wild(c):
    H = M("Hair_Black")
    _hair_cap(c, H, y0=0.1, t=0.1, rows=6, hem=jag(9, 0.08), mask=_hairline(38, 0.34))
    for k, a in enumerate(range(-150, 151, 45)):
        r = c.surf_noear.radius(0.4, a)
        if r is None:
            continue
        p = vc.pol(0.40, a, r)
        d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
        spike(c.geo, p - d * 0.04, p + d * 0.28 + Vector((0, 0.34, 0.12)), 0.1, H, segs=6)


def hair_dreads(c):
    H, B = M("Hair_Brown"), M("Bone")
    _hair_cap(c, H, y0=0.16, t=0.06, rows=5, mask=_hairline(46, 0.35))
    for k, a in enumerate(range(100, 261, 26)):
        r = c.surf_noear.radius(0.1, a) or 0.5
        p = vc.pol(0.08, a, r * 0.92)
        d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
        ln = 1.0 + 0.35 * ((k * 7) % 3) / 2
        pts = spline([p, p + d * 0.12 + Vector((0, -0.2, 0)), p + d * 0.25 + Vector((0, -0.6, 0)),
                      p + d * 0.28 + Vector((0, -ln, 0))], per=3)
        pts = [Vector((q.x, q.y, max(q.z, 0.0) if abs(a) > 100 else q.z)) for q in pts]
        n = len(pts)
        tube(c.geo, pts, [0.07 - 0.03 * j / n for j in range(n - 1)] + [0.0], H, segs=6)


# ------------------------------------------------------------------ Head: beards
def _beard_shape(y, a, r):
    f = vc.smoothstep(-0.45, -0.95, y)
    return max(r * (1 - 0.1 * f), 0.52 - 0.08 * f)


def beard_goatee(c):
    H = M("Hair_Black")
    c.wrap(H, -0.92, -0.18, rows=7, arc=(-30, 30), cols=8, mask=lambda y, a: abs(a) < 30 * (0.2 + 0.8 * vc.smoothstep(-0.9, -0.4, y)), t_fn=lambda y, a: 0.07 + 0.06 * vc.smoothstep(-0.9, -0.3, y),
           emb=0.05, shape=lambda y, a, r: max(r, 0.5 - 0.1 * vc.smoothstep(-0.5, -0.92, y)) * (1.0 if y > -0.5 else 0.94),
           cap_bottom=True, check=True, hem=lambda a: 0.0)


def beard_full(c, mat=None):
    H = mat or M("Hair_Grey")
    c.wrap(H, -0.85, -0.10, rows=8, arc=(-62, 62), cols=10,
           mask=lambda y, a: abs(a) < 62 * (0.25 + 0.75 * vc.smoothstep(-0.85, -0.3, y)),
           t_fn=lambda y, a: 0.04 + 0.07 * vc.smoothstep(-0.85, -0.35, y), emb=0.05,
           shape=_beard_shape, cap_bottom=True, hem=lambda a: -0.08 * (abs(a) / 62.0))


def beard_braids(c):
    H, B = M("Hair_Red"), M("Bone")
    for k, x in enumerate((-0.2, 0.0, 0.2)):
        h = front_hit(c, x, -0.40)
        if not h:
            continue
        p = h[0] + Vector((0, 0, 0.05))
        end = p + Vector((x * 0.5, -0.9 - 0.1 * (1 - abs(x) * 4), -0.12))
        pts = spline([p, p + Vector((x * 0.2, -0.3, -0.12)), p + Vector((x * 0.35, -0.6, -0.12)), end], per=3)
        n = len(pts)
        tube(c.geo, pts, [0.06 - 0.02 * j / n for j in range(n - 1)] + [0.0], H, segs=6)
        tube(c.geo, [pts[n // 2], pts[n // 2] + Vector((0, -0.07, 0))], [0.09, 0.09], B, segs=7)


# ------------------------------------------------------------------ Head: face marks, eyewear, jewellery
def _scar_mat():
    return M("Scar")


def mark_scar_diag(c):
    c.strip(_scar_mat(), vc.front_rays([(-0.30, 0.46), (-0.05, 0.16), (0.12, -0.02), (0.30, -0.22)], 16),
            width=0.05, height=0.03, emb=0.05)


def mark_scar_claw(c):
    for dx in (-0.1, 0.0, 0.1):
        c.strip(_scar_mat(), vc.front_rays([(0.08 + dx, 0.45), (0.0 + dx, 0.18), (-0.12 + dx, -0.12),
                                            (-0.2 + dx, -0.30)], 14), width=0.04, height=0.03, emb=0.05)


def mark_scar_brow(c):
    c.strip(_scar_mat(), vc.front_rays([(0.24, 0.42), (0.22, 0.28), (0.20, 0.10), (0.19, -0.02)], 12), width=0.05,
            height=0.03, emb=0.05)


def mark_paint_bar(c):
    c.strip(M("Paint_Red"), vc.cyl_rays([(0.34, -88), (0.34, 0), (0.34, 88)], 22), width=0.12, height=0.02,
            emb=0.05)


def mark_paint_chin(c):
    for x in (-0.16, 0.0, 0.16):
        c.strip(M("Paint_White"), vc.front_rays([(x, -0.06), (x * 1.05, -0.5)], 8), width=0.06, height=0.02, emb=0.05)


def mark_paint_skull(c):
    c.strip(M("Paint_White"), vc.cyl_rays([(-0.16, -70), (-0.16, 0), (-0.16, 70)], 16), width=0.1, height=0.02,
            emb=0.05)
    for x in (-0.18, -0.06, 0.06, 0.18):
        c.strip(M("Paint_White"), vc.front_rays([(x, -0.08), (x, -0.32)], 6), width=0.035, height=0.02, emb=0.05)
    for s in (1, -1):
        c.strip(M("Paint_Black"), vc.front_rays([(0.2 * s, 0.06), (0.2 * s, -0.10)], 6), width=0.07, height=0.02,
                emb=0.05)


def mark_paint_half(c):
    c.strip(M("Paint_Blue"), vc.front_rays([(-0.52, 0.06), (-0.32, -0.04), (-0.12, -0.22), (0.04, -0.36)], 14),
            width=0.12, height=0.02, emb=0.05)


def eye_centre(c, sd):
    """Centroid of the eyeball faces on side sd (-1 = character left) in head-local studs."""
    pts = []
    for f, mat in zip(c.body.faces, c.body.mats):
        if mat == EYE_B:
            p = sum((c.body.verts[i] for i in f), Vector((0, 0, 0))) / len(f)
            if p.x * sd > 0:
                pts.append(p)
    return sum(pts, Vector((0, 0, 0))) / len(pts)


def _eyepatch(c, side):
    sd = -1 if side == "L" else 1
    e = eye_centre(c, sd)
    h = front_hit(c, e.x, e.y)
    if not h:
        return
    p, n = h
    pad(c.geo, p, n, 0.2, 0.17, 0.06, 0.05, M("Leather"))
    c.strip(M("LeatherDark"), vc.front_rays([(e.x * 1.0, e.y + 0.1), (e.x * 1.6, e.y + 0.17), (e.x * 2.3, e.y + 0.2)], 8),
            width=0.035, height=0.02, emb=0.04)


def eyepatch_L(c):
    _eyepatch(c, "L")


def eyepatch_R(c):
    _eyepatch(c, "R")


def bandage_head(c):
    B = M("Bandage")
    e = eye_centre(c, -1)
    c.wrap_noear(B, 0.30, 0.52, rows=4, cols=22, t=0.04, hem=jag(5, 0.03), cap_top=True)
    h = front_hit(c, e.x, e.y)
    if h:
        pad(c.geo, h[0], h[1], 0.23, 0.2, 0.07, 0.05, B)
    c.strip(B, vc.front_rays([(e.x * 0.75, 0.42), (e.x * 0.9, e.y + 0.2), (e.x, e.y + 0.02)], 12), width=0.16,
            height=0.03, emb=0.05)
    pts = spline([(0.30, 0.46, 0.45), (0.46, 0.2, 0.6), (0.54, -0.1, 0.62), (0.5, -0.3, 0.6)], per=2)
    n = len(pts)
    tube(c.geo, pts, [0.06 - 0.02 * k / n for k in range(n - 1)] + [0.0], B, segs=6)


def _earring(c, s):
    torus(c.geo, (0.58 * s, -0.02, 0.10), (0.6 * s, 0, 1.0), 0.075, 0.016, M("Gold"), major=12, minor=5)
    ellipsoid(c.geo, (0.52 * s, 0.07, 0.10), (0.03, 0.03, 0.03), M("Gold"), u=6, v=3)


def earring_L(c):
    _earring(c, -1)


def earring_R(c):
    _earring(c, 1)


def earrings(c):
    _earring(c, 1)
    _earring(c, -1)


def nose_ring(c):
    torus(c.geo, (0, -0.11, -0.55), (1, 0, 0), 0.06, 0.013, M("Gold"), major=12, minor=5)


# ------------------------------------------------------------------ Head: tusks
def _tusk(c, s, rise, out, radius, mat, broken=False, curl=0.12, ring=False, forward=0.04, x0=0.27, y0=-0.20):
    h = front_hit(c, x0 * s, y0)
    z0 = (h[0].z if h else -0.49) - 0.01
    p0 = Vector((x0 * s, y0, z0 + 0.06))
    ctrl = [p0, Vector((x0 * s + out * 0.2 * s, y0 + rise * 0.3, z0 - forward)),
            Vector((x0 * s + out * 0.65 * s, y0 + rise * 0.65, z0 - forward * 1.6)),
            Vector((x0 * s + out * s - curl * s, y0 + rise, z0 - forward * 1.2))]
    pts = spline(ctrl, per=3)
    n = len(pts)
    if broken:
        pts = pts[: int(n * 0.55)]
        n = len(pts)
        radii = [radius * (1 - 0.35 * k / n) for k in range(n)]
        tube(c.geo, pts, radii, mat, segs=7)
        sp = pts[-1]
        spike(c.geo, sp - Vector((0.0, 0.02, 0)), sp + Vector((0.03 * s, 0.07, 0.0)), radius * 0.4, mat, segs=4)
    else:
        radii = [radius * (1 - k / n) ** 0.8 for k in range(n)] + [0.0]
        pts.append(pts[-1] + (pts[-1] - pts[-2]) * 0.5)
        tube(c.geo, pts, radii, mat, segs=7)
    if ring:
        k = n // 3
        tube(c.geo, [pts[k] - Vector((0, 0.035, 0)), pts[k] + Vector((0, 0.035, 0))], [radius * 1.5, radius * 1.5],
             M("Gold"), segs=8)


def tusks_std(c):
    for s in (1, -1):
        _tusk(c, s, 0.46, 0.14, 0.075, M("Bone"))


def tusks_short(c):
    for s in (1, -1):
        _tusk(c, s, 0.28, 0.07, 0.07, M("Bone"))


def tusks_long(c):
    for s in (1, -1):
        _tusk(c, s, 0.72, 0.2, 0.07, M("Bone"), curl=0.13)


def tusks_broken_R(c):
    _tusk(c, -1, 0.46, 0.14, 0.075, M("Bone"))
    _tusk(c, 1, 0.50, 0.14, 0.078, M("BoneDark"), broken=True)


def tusks_ringed(c):
    for s in (1, -1):
        _tusk(c, s, 0.48, 0.14, 0.075, M("Bone"), ring=True)


def tusks_boar(c):
    for s in (1, -1):
        _tusk(c, s, 0.5, 0.42, 0.10, M("Bone"), curl=0.0, forward=0.14, x0=0.3)


def tusks_small(c):
    for s in (1, -1):
        _tusk(c, s, 0.17, 0.04, 0.045, M("Bone"))


# ------------------------------------------------------------------ Head: headgear
def _helm_bowl(c, mat, y0=0.0, t=0.09, rows=7, cap_t=True):
    return c.wrap_noear(mat, y0, 0.555, rows=rows, cols=20, t=t, cap_top=cap_t, emb=0.05)


def _brow_band(c, mat, y0=-0.02, y1=0.12, t=0.12):
    c.wrap_noear(mat, y0, y1, rows=3, cols=20, t=t, emb=0.06)


def helm_cap(c):
    I, D = M("Iron"), M("IronDark")
    _helm_bowl(c, I, y0=0.22)
    _brow_band(c, D, 0.2, 0.34, 0.125)
    c.strip(D, vc.front_rays([(0, 0.36), (0, 0.22), (0, 0.02), (0, -0.04)], 10), width=0.11, height=0.05, emb=0.06)
    spike(c.geo, (0, 0.58, 0.05), (0, 0.78, 0.05), 0.06, D, segs=6)


def helm_horned(c):
    I, D, B, Br = M("Iron"), M("IronDark"), M("Bone"), M("Bronze")
    _helm_bowl(c, I, y0=0.22)
    _brow_band(c, Br, 0.2, 0.34, 0.13)
    for s in (1, -1):
        pts = spline([(0.48 * s, 0.26, 0.0), (0.72 * s, 0.30, -0.02), (0.92 * s, 0.50, -0.06), (0.96 * s, 0.82, -0.14),
                      (0.88 * s, 1.0, -0.2)], per=3)
        n = len(pts)
        tube(c.geo, pts, [0.12 - 0.11 * (k / n) ** 0.9 for k in range(n - 1)] + [0.0], B, segs=8, up=(0, 0, 1))
        tube(c.geo, [pts[1] - Vector((0.03 * s, 0.0, 0)), pts[1] + Vector((0.03 * s, 0.0, 0))], [0.15, 0.15], D, segs=8)
    c.strip(D, vc.front_rays([(0, 0.34), (0, 0.2), (0, 0.04)], 8), width=0.1, height=0.045, emb=0.06)


def helm_spiked(c):
    I, D = M("Iron"), M("IronDark")
    _helm_bowl(c, I, y0=0.22)
    _brow_band(c, D, 0.2, 0.34, 0.13)
    spike(c.geo, (0, 0.55, 0.05), (0, 0.98, 0.05), 0.1, D, segs=6)
    for s in (1, -1):  # cheek guards
        a0, a1 = (62, 118) if s > 0 else (-118, -62)
        c.wrap(I, -0.48, 0.02, rows=5, arc=(a0, a1), cols=6, t=0.075, emb=0.05, hem=jag(5, 0.05))
    c.strip(D, vc.front_rays([(0, 0.34), (0, 0.18), (0, -0.0), (0, -0.10)], 8), width=0.09, height=0.045, emb=0.06)


def helm_great(c):
    S, D, K = M("Steel"), M("IronDark"), M("Paint_Black")
    c.wrap(S, -0.52, 0.555, rows=10, cols=22, t=0.12, emb=0.06, cap_top=True)
    c.wrap(D, 0.30, 0.40, rows=3, cols=22, t=0.15, emb=0.08, check=False)  # reinforcing brow band
    surf = vc.Surface(c.geo)
    h = surf.ray((0, 0.15, -4.0), (0, 0, 1))
    if h:
        p = h[0]
        box(c.geo, (0, 0.15, p.z + 0.02), (0.62, 0.065, 0.07), K)
        for x in (-0.18, -0.06, 0.06, 0.18):
            hb = surf.ray((x, -0.18, -4.0), (0, 0, 1))
            if hb:
                box(c.geo, (x, -0.18, hb[0].z + 0.015), (0.045, 0.045, 0.05), K)
    c.strip(D, vc.front_rays([(0, 0.46), (0, 0.15), (0, -0.30)], 12), width=0.07, height=0.05, emb=0.08)


def helm_skull(c):
    B, F = M("Bone"), M("Fur_Dark")
    c.wrap_noear(B, 0.24, 0.555, rows=6, cols=20, t=0.1, emb=0.05, cap_top=True)
    c.wrap_noear(F, 0.2, 0.34, rows=3, cols=20, t=0.17, emb=0.06, hem=jag(10, 0.05))
    for s in (1, -1):
        pts = spline([(0.46 * s, 0.30, -0.02), (0.60 * s, 0.34, -0.06), (0.66 * s, 0.50, -0.1)], per=3)
        n = len(pts)
        tube(c.geo, pts, [0.08 - 0.07 * k / n for k in range(n - 1)] + [0.0], B, segs=6)
    h = front_hit(c, 0.0, 0.40)
    if h:
        skull(c.geo, (0, 0.40, h[0].z - 0.14), 0.7, B)


def cap_leather(c):
    L, D = M("Leather"), M("LeatherDark")
    c.wrap(L, 0.27, 0.555, rows=6, cols=20, t=0.07, emb=0.05, cap_top=True, hem=jag(5, 0.04),
           mask=lambda y, a: not (abs(adiff(a, 0)) < 40 and y < 0.30))
    c.wrap_noear(D, 0.27, 0.36, rows=3, cols=20, t=0.095, emb=0.05, check=False)


def bandana(c):
    R_, D = M("Cloth_Red"), M("Cloth_Dark")
    c.wrap_noear(R_, 0.32, 0.555, rows=5, cols=20, t=0.05, emb=0.05, cap_top=True,
                 hem=lambda a: -0.05 * math.cos(math.radians(a) / 2) ** 2)
    ellipsoid(c.geo, (0, 0.24, 0.62), (0.13, 0.11, 0.1), R_, u=8, v=5)
    for s in (1, -1):
        pts = spline([(0.04 * s, 0.22, 0.66), (0.14 * s, 0.0, 0.72), (0.22 * s, -0.3, 0.7)], per=3)
        n = len(pts)
        tube(c.geo, pts, [0.07 - 0.04 * k / n for k in range(n - 1)] + [0.0], R_, segs=6)


def hood(c):
    CL = M("Cloth_Green")

    def shape(y, a, r):
        f = vc.smoothstep(-0.2, -0.75, y)
        back = 0.5 + 0.5 * math.cos(math.radians(a) - math.pi)
        return r + 0.30 * f * (0.4 + 0.6 * back) + 0.06 * (1 if y > -0.2 else 0)

    c.wrap(CL, -0.78, 0.555, rows=11, arc=(48, 312), cols=18, t=0.09, emb=0.05, cap_top=True, shape=shape,
           hem=jag(7, 0.05))
    pts = spline([(0, 0.40, 0.55), (0, 0.38, 0.8), (0, 0.15, 0.98)], per=3)
    n = len(pts)
    tube(c.geo, pts, [0.2 - 0.17 * k / n for k in range(n - 1)] + [0.0], CL, segs=8)


def horns_bone(c):
    B, L, D = M("Bone"), M("LeatherDark"), M("Paint_Black")
    c.wrap_noear(L, 0.26, 0.40, rows=3, cols=20, t=0.07, emb=0.05)
    for s in (1, -1):
        pts = spline([(0.40 * s, 0.34, 0.0), (0.62 * s, 0.42, -0.02), (0.74 * s, 0.70, -0.04), (0.64 * s, 1.0, -0.06),
                      (0.52 * s, 1.18, -0.06)], per=3)
        n = len(pts)
        tube(c.geo, pts, [0.10 - 0.09 * (k / n) ** 0.9 for k in range(n - 1)] + [0.0], B, segs=7)
    h = front_hit(c, 0.0, 0.34)
    if h:
        skull(c.geo, (0, 0.38, h[0].z - 0.1), 0.75, B)


# ------------------------------------------------------------------ UpperTorso
def _hem_small(n=7, amp=0.05):
    return jag(n, amp)


def ut_jerkin(c):
    L, D = M("Leather"), M("LeatherDark")
    c.wrap(L, -0.80, 0.62, rows=10, cols=26, t=0.07, emb=0.045, hem=jag(7, 0.05),
           mask=lambda y, a: not (abs(adiff(a, 0)) < 9 and y > -0.6))
    c.wrap(D, -0.80, -0.66, rows=2, cols=26, t=0.09, emb=0.05, hem=jag(7, 0.05), check=False)
    for k in range(4):  # lacing bars
        y = 0.45 - 0.28 * k
        h = front_hit(c, 0.0, y)
        if h:
            box(c.geo, (0, y, h[0].z - 0.01), (0.22, 0.03, 0.04), M("Cord"))


def ut_tunic(c):
    CL, D = M("Cloth_Sack"), M("LeatherDark")
    c.wrap(CL, -0.84, 0.72, rows=10, cols=26, t=0.07, emb=0.045, hem=lambda a: 0.0,
           mask=None)  # closed neckline: the old front notch showed pale chest skin below the mantle
    c.wrap(D, -0.58, -0.44, rows=2, cols=26, t=0.1, emb=0.05, check=False)  # rope belt


def ut_wraps(c):
    W = M("Cloth_Rag")
    for y0, y1, n in ((-0.72, -0.42, 5), (-0.36, -0.08, 7), (0.0, 0.30, 6)):
        c.wrap(W, y0, y1, rows=3, cols=26, t=0.055, emb=0.04, hem=jag(n, 0.07))
    c.strip(W, vc.cyl_rays([(0.62, -74), (0.0, 0), (-0.66, 74)], 22), width=0.2, height=0.06, emb=0.05)


def ut_bandages(c):
    B = M("Bandage")
    for y0, y1, n in ((-0.60, -0.30, 5), (-0.16, 0.14, 6)):
        c.wrap(B, y0, y1, rows=3, cols=26, t=0.04, emb=0.04, hem=jag(n, 0.04))
    c.strip(B, vc.cyl_rays([(0.55, 70), (0.0, 0), (-0.6, -70)], 22), width=0.17, height=0.045, emb=0.05)


def ut_apron(c):
    L, D = M("Leather"), M("LeatherDark")
    c.wrap(L, -0.84, 0.52, rows=9, arc=(-50, 50), cols=12, t=0.07, emb=0.05, hem=lambda a: 0.0)
    for s in (1, -1):
        c.strip(D, vc.down_rays([(0.30 * s, -0.40), (0.34 * s, 0.0), (0.38 * s, 0.4)], 14, 5.0), width=0.12,
                height=0.05, emb=0.06)
    c.wrap(D, -0.60, -0.48, rows=2, cols=26, t=0.1, emb=0.05, check=False)


def ut_fur_mantle(c):
    F, D = M("Fur_Grey"), M("Fur_Dark")
    def collar(y, a, r):
        return r * (1 - 0.32 * vc.smoothstep(0.30, 0.66, y))

    c.wrap(F, 0.10, 0.64, rows=6, cols=28, t=0.15, emb=0.08, hem=jag(14, 0.13), dilate=1, shape=collar)
    c.wrap(D, 0.38, 0.68, rows=4, cols=28, t=0.19, emb=0.1, hem=jag(9, 0.07, 1.0), shape=collar)


def ut_plate_chest(c):
    I, D = M("Iron"), M("LeatherDark")
    lames = [(0.34, 0.62), (0.07, 0.38), (-0.20, 0.11), (-0.47, -0.16)]
    for k, (y0, y1) in enumerate(lames):
        c.wrap(I, y0, y1, rows=3, cols=28, t=0.085 + 0.01 * k, emb=0.05,
               mask=lambda y, a: not (66 < abs(adiff(a, 0)) < 114), shape=lambda y, a, r: r + 0.03 * (1 - (y - y0) /
                                                                                                  (y1 - y0 + 1e-6)))
    for s in (1, -1):
        c.strip(D, vc.down_rays([(0.45 * s, -0.4), (0.45 * s, 0.0), (0.45 * s, 0.4)], 12, 5.0), width=0.1,
                height=0.05, emb=0.06)


def ut_bone_ribs(c):
    B = M("Bone")
    for y in (-0.5, -0.25, 0.0, 0.25, 0.5):
        c.strip(B, vc.cyl_rays([(y, -78), (y + 0.05, 0), (y, 78)], 18), width=0.11, height=0.07, emb=0.05)
    c.strip(B, vc.front_rays([(0, 0.6), (0, -0.7)], 12), width=0.1, height=0.08, emb=0.05)


def ut_harness(c):
    D, I = M("LeatherDark"), M("IronDark")
    c.strip(D, vc.cyl_rays([(0.62, -72), (-0.62, 72)], 20), width=0.17, height=0.055, emb=0.05)
    c.strip(D, vc.cyl_rays([(0.62, 72), (-0.62, -72)], 20), width=0.17, height=0.055, emb=0.05)
    h = front_hit(c, 0.0, 0.0)
    if h:
        pad(c.geo, h[0], h[1], 0.16, 0.16, 0.1, 0.05, I)


def ut_bandolier(c):
    L, D, I = M("Leather"), M("LeatherDark"), M("IronDark")
    rays = vc.cyl_rays([(0.64, -74), (-0.64, 74)], 20)
    c.strip(L, rays, width=0.17, height=0.055, emb=0.05)
    for k in (5, 8, 11, 14):
        h = c.surf.ray(*rays[k])
        if h:
            p, n = h
            box(c.geo, tuple(p + n * 0.075), (0.11, 0.15, 0.09), D, rot=(0, 0, 0))
            pad(c.geo, p + n * 0.1, n, 0.032, 0.032, 0.03, 0.01, I, segs=8)


def ut_necklace_bone(c):
    _necklace(c, M("Bone"), skull_pendant=False)


def ut_necklace_skull(c):
    _necklace(c, M("BoneDark"), skull_pendant=True)


def _necklace(c, tooth_mat, skull_pendant):
    CD = M("Cord")
    pts, base = [], []
    for k in range(25):
        a = -172 + 344 * k / 24
        yy = 0.80 - 0.52 * (0.5 + 0.5 * math.cos(math.radians(a)))
        r = c.surf.radius(yy, a)
        if r is None:
            continue
        p = vc.pol(yy, a, r + 0.035)
        pts.append(p)
        base.append((a, p))
    tube(c.geo, pts, [0.022] * len(pts), CD, segs=5)
    for a, p in base:
        if abs(a) < 62 and abs(a) % 1 < 0.9:
            ln = 0.2 - 0.1 * abs(a) / 62
            d = Vector((math.sin(math.radians(a)), 0, -math.cos(math.radians(a))))
            spike(c.geo, p - d * 0.01, p + Vector((0, -ln, 0)) + d * 0.04, 0.045, tooth_mat, segs=5)
    if skull_pendant:
        a, p = min(base, key=lambda q: abs(q[0]))
        skull(c.geo, (p.x, p.y - 0.18, p.z - 0.08), 0.8, M("Bone"))


def ut_banner(c):
    W, R_, B, L = M("Wood"), M("Cloth_Red"), M("Bone"), M("LeatherDark")
    tube(c.geo, [(0, -0.45, 0.82), (0, 2.45, 0.82)], [0.05, 0.05], W, segs=7)
    tube(c.geo, [(-0.55, 2.22, 0.82), (0.55, 2.22, 0.82)], [0.04, 0.04], W, segs=6, cap0=0.04, cap1=0.04)
    for y in (-0.2, 0.55):
        c.strip(L, vc.cyl_rays([(y, 120), (y, 180), (y, 240)], 12), width=0.14, height=0.05, emb=0.05)
        tube(c.geo, [(0, y, 0.72), (0, y, 0.86)], [0.075, 0.075], M("IronDark"), segs=6)
    spike(c.geo, (0, 2.45, 0.82), (0, 2.75, 0.82), 0.07, M("Iron"), segs=6)
    cols, rows = 7, 6  # cloth panel with swallowtail hem (rows bottom to top)
    w, top, ln, tk = 0.46, 2.16, 1.45, 0.025
    O, I = [], []
    for i in range(rows):
        v = i / (rows - 1)
        orow, irow = [], []
        for j in range(cols):
            u = j / (cols - 1) * 2 - 1
            yy = (top - ln) + ln * v + (0.28 * (1 - abs(u)) * (1 - v) ** 2)
            fold = 0.04 * math.sin(u * 5.0) * (1 - v)
            orow.append(Vector((u * w, yy, 0.89 + fold + tk)))
            irow.append(Vector((u * w, yy, 0.89 + fold - tk)))
        O.append(orow)
        I.append(irow)
    vc.grid_solid(c.geo, R_, O, I)
    ellipsoid(c.geo, (0, 1.62, 0.93), (0.14, 0.16, 0.05), B, u=8, v=5)  # emblem skull plate


def ut_pack(c):
    L, D, R_, CD = M("Leather"), M("LeatherDark"), M("Cloth_Rag"), M("Cord")
    loft(c.geo, [R(-0.50, 0.34, 0.2, 0.2, cz=0.78), R(-0.2, 0.44, 0.28, 0.28, cz=0.78),
                 R(0.25, 0.46, 0.3, 0.3, cz=0.78), R(0.55, 0.36, 0.24, 0.24, cz=0.78)], L, segs=20,
         bottom=(0, -0.54, 0.78), top=(0, 0.59, 0.78))
    loft(c.geo, [R(0.40, 0.38, 0.27, 0.27, cz=0.8), R(0.62, 0.34, 0.24, 0.24, cz=0.8)], D, segs=18,
         bottom=(0, 0.36, 0.8), top=(0, 0.65, 0.8))
    tube(c.geo, [(-0.50, 0.78, 0.86), (0.50, 0.78, 0.86)], [0.17, 0.17], R_, segs=10, cap0=0.05, cap1=0.05)
    for x in (-0.25, 0.25):
        tube(c.geo, [(x, 0.7, 0.86), (x, 0.86, 0.86)], [0.2, 0.2], CD, segs=10)
    for s in (1, -1):
        c.strip(D, vc.down_rays([(0.5 * s, -0.40), (0.5 * s, 0.0), (0.5 * s, 0.45)], 12, 5.0), width=0.13,
                height=0.05, emb=0.06)
        c.strip(D, vc.cyl_rays([(0.45, 90 * s), (0.45, 130 * s)], 6), width=0.12, height=0.05, emb=0.05)


def ut_cloak(c):
    CL, F = M("Cloth_Dark"), M("Fur_Dark")

    def shape(y, a, r):
        f = vc.smoothstep(0.5, -0.8, y)
        return r + 0.05 + 0.28 * f

    c.wrap(CL, -0.95, 0.80, rows=9, arc=(105, 255), cols=14, t=0.05, emb=0.05, shape=shape, hem=jag(8, 0.12))
    c.wrap(F, 0.60, 0.84, rows=3, cols=26, t=0.15, emb=0.07, hem=jag(12, 0.05), check=False)


def ut_rack(c):
    B, L, W = M("Bone"), M("LeatherDark"), M("WoodDark")
    for s in (1, -1):
        tube(c.geo, [(0.3 * s, -0.45, 0.72), (0.5 * s, 0.9, 0.78), (0.6 * s, 1.9, 0.8)], [0.045] * 3, W, segs=6)
        for k in range(5):
            y = 0.0 + 0.45 * k
            x = 0.38 * s + 0.05 * s * k
            spike(c.geo, (x, y, 0.77), (x + 0.14 * s, y + 0.18, 1.1 + 0.04 * k), 0.07, B, segs=6)
    for y in (0.0, 0.9):
        c.strip(L, vc.cyl_rays([(y, 120), (y, 180), (y, 240)], 12), width=0.14, height=0.05, emb=0.05)
    skull(c.geo, (0, 0.5, 0.95), 0.9, B)


# ------------------------------------------------------------------ LowerTorso
def lt_belt(c):
    L, I = M("Leather"), M("Gold")
    c.wrap(L, -0.17, 0.16, rows=3, cols=28, t=0.085, emb=0.05)
    h = front_hit(c, 0.0, 0.0)
    if h:
        pad(c.geo, h[0], h[1], 0.18, 0.15, 0.1, 0.05, I)


def lt_belt_trophy(c):
    L, CD, B = M("Leather"), M("Cord"), M("Bone")
    c.wrap(L, -0.17, 0.16, rows=3, cols=28, t=0.085, emb=0.05)
    h = front_hit(c, 0.0, 0.0)
    if h:
        pad(c.geo, h[0], h[1], 0.16, 0.14, 0.1, 0.05, M("Iron"))
    for x, z, y in ((0.62, -0.50, -0.36), (-0.62, -0.50, -0.30), (0.7, 0.45, -0.3)):
        r = c.surf.radius(0.0, math.degrees(math.atan2(x, -z)))
        if r:
            tube(c.geo, [(x * 0.9, 0.0, z * 0.95), (x, y + 0.1, z * 1.1)], [0.02, 0.02], CD, segs=5)
        skull(c.geo, (x, y, z * 1.12 - 0.04), 1.0, B)


def lt_belt_pouches(c):
    L, D, CD = M("Leather"), M("LeatherDark"), M("Cord")
    c.wrap(L, -0.17, 0.16, rows=3, cols=28, t=0.085, emb=0.05)
    for a in (-52, 50, 140):
        r = c.surf.radius(0.0, a)
        if not r:
            continue
        p = vc.pol(-0.12, a, r + 0.12)
        ellipsoid(c.geo, tuple(p), (0.16, 0.2, 0.12), D, u=8, v=5)
        tube(c.geo, [vc.pol(0.1, a, r + 0.02), p + Vector((0, 0.1, 0))], [0.02, 0.02], CD, segs=5)


def _skirt(c, mats, arcs, y_bot, hem_amp=0.1, hem_n=9, flare=0.14, t=0.07, rows=7):
    def shape(y, a, r):
        f = vc.smoothstep(-0.2, y_bot, y)
        return r + flare * f

    for arc, mat in zip(arcs, mats):
        cols = max(4, int((arc[1] - arc[0]) / 11))
        c.wrap(mat, y_bot, 0.18, rows=rows, arc=arc, cols=cols, t=t, emb=0.045, shape=shape, hem=jag(hem_n, hem_amp))


def lt_kilt(c):
    _skirt(c, [M("Cloth_Red"), M("Cloth_Red")], [(-70, 70), (110, 250)], -1.0, 0.12, 9)
    c.wrap(M("LeatherDark"), -0.15, 0.2, rows=3, cols=28, t=0.09, emb=0.05, check=False)


def lt_loincloth(c):
    _skirt(c, [M("Leather"), M("Leather")], [(-24, 24), (156, 204)], -1.1, 0.16, 3, flare=0.1, t=0.055, rows=7)
    c.wrap(M("Cord"), -0.12, 0.14, rows=3, cols=28, t=0.075, emb=0.05, check=False)


def lt_tunic_skirt(c):
    CL = M("Cloth_Sack")
    c.wrap(CL, -1.05, 0.2, rows=8, cols=24, t=0.07, emb=0.045, hem=jag(10, 0.08),
           shape=lambda y, a, r: r + 0.2 * vc.smoothstep(-0.2, -1.05, y))
    c.wrap(M("Cord"), -0.12, 0.1, rows=3, cols=26, t=0.1, emb=0.05, check=False)


def lt_apron(c):
    L = M("Leather")

    def shape(y, a, r):
        return r + 0.1 * vc.smoothstep(-0.2, -1.1, y)

    c.wrap(L, -1.1, 0.2, rows=7, arc=(-50, 50), cols=10, t=0.07, emb=0.05, shape=shape, hem=lambda a: 0.0)


def lt_fur_skirt(c):
    F = M("Fur_Tawny")
    c.wrap(F, -0.95, 0.18, rows=7, cols=24, t=0.15, emb=0.06, hem=jag(11, 0.13),
           shape=lambda y, a, r: r + 0.14 * vc.smoothstep(-0.2, -0.95, y))
    c.wrap(M("LeatherDark"), -0.15, 0.16, rows=3, cols=26, t=0.1, emb=0.05, check=False)


def lt_trousers(c):
    c.wrap(M("Cloth_Dark"), -0.2, 0.2, rows=3, cols=28, t=0.055, emb=0.04)


def lt_pelvis_plate(c):
    c.wrap(M("Iron"), -0.2, 0.2, rows=3, cols=28, t=0.08, emb=0.05, mask=lambda y, a: not (70 < abs(adiff(a, 0)) < 110))


# ------------------------------------------------------------------ arms
def ua_pauldron(c, fur=False, spikes=0, mat=None, rim=None):
    I = mat or M("Iron")
    if fur:
        c.wrap(M("Fur_Grey"), -0.02, 0.60, rows=6, cols=18, t=0.16, emb=0.06, cap_top=True, hem=jag(9, 0.1),
               shape=lambda y, a, r: r + 0.04 * vc.smoothstep(0.3, 0.0, y))
        return
    c.wrap(I, 0.02, 0.60, rows=6, cols=18, t=0.10, emb=0.05, cap_top=True,
           shape=lambda y, a, r: r + 0.06 * vc.smoothstep(0.35, 0.02, y))
    c.wrap(rim or M("IronDark"), 0.0, 0.1, rows=3, cols=18, t=0.15, emb=0.07, check=False)
    if spikes:
        surf = vc.Surface(c.geo)
        for k in range(spikes):
            ang = -60 + 120 * k / max(1, spikes - 1)
            z = 0.28 * math.sin(math.radians(ang))
            x = c.outx * 0.28 + 0.18 * c.outx * math.cos(math.radians(ang))
            h = surf.ray((x, 3.0, z), (0, -1, 0))
            if h:
                p, n = h
                spike(c.geo, p - n * 0.04, p + (n + Vector((c.outx * 0.4, 0.2, 0))).normalized() * 0.42, 0.085,
                      M("IronDark"), segs=6)


def ua_pauldron_iron(c):
    ua_pauldron(c)


def ua_pauldron_spiked(c):
    ua_pauldron(c, spikes=3)


def ua_pauldron_fur(c):
    ua_pauldron(c, fur=True)


def ua_sleeve(c):
    c.wrap(M("Cloth_Sack"), -0.58, 0.55, rows=7, cols=18, t=0.06, emb=0.04, cap_top=True, hem=jag(6, 0.05))


def la_bracer(c, mat=None, spikes=False, leather=False):
    m = mat or (M("Leather") if leather else M("Iron"))
    c.wrap(m, -0.48, -0.04, rows=5, cols=18, t=0.075, emb=0.045)
    rim = M("LeatherDark") if leather else M("IronDark")
    c.wrap(rim, -0.5, -0.4, rows=2, cols=18, t=0.1, emb=0.05, check=False)
    c.wrap(rim, -0.12, -0.04, rows=2, cols=18, t=0.1, emb=0.05, check=False)
    if leather:
        c.strip(M("Cord"), vc.cyl_rays([(-0.46, c.outx * 90 * -1 + 0), (-0.1, c.outx * 90 * -1)], 7), width=0.05,
                height=0.04, emb=0.04)
    if spikes:
        for k, y in enumerate((-0.36, -0.24, -0.12)):
            r = c.surf.radius(y, 90 * c.outx)
            if r:
                p = vc.pol(y, 90 * c.outx, r + 0.075)
                spike(c.geo, p - Vector((0.03 * c.outx, 0, 0)), p + Vector((0.3 * c.outx, 0.1, 0)), 0.075,
                      M("IronDark"), segs=6)


def la_bracer_iron(c):
    la_bracer(c)


def la_bracer_spiked(c):
    la_bracer(c, spikes=True)


def la_bracer_leather(c):
    la_bracer(c, leather=True)


def la_wraps(c):
    B = M("Cloth_Rag")
    for y0, y1, n in ((-0.50, -0.30, 5), (-0.26, -0.06, 6), (0.0, 0.2, 7)):
        c.wrap(B, y0, y1, rows=3, cols=18, t=0.05, emb=0.04, hem=jag(n, 0.04), grow=0.04)


def la_fur_cuff(c):
    c.wrap(M("Fur_Dark"), -0.5, -0.26, rows=4, cols=18, t=0.14, emb=0.06, hem=jag(8, 0.07))


def la_sleeve(c):
    c.wrap(M("Cloth_Sack"), -0.5, 0.52, rows=7, cols=18, t=0.06, emb=0.04, hem=jag(6, 0.06))


def hand_gauntlet(c):
    c.wrap(M("Iron"), -0.14, 0.15, rows=3, cols=16, t=0.07, emb=0.045)
    c.wrap(M("IronDark"), -0.14, -0.05, rows=2, cols=16, t=0.09, emb=0.05, check=False)
    for k, x in enumerate((-0.36, -0.12, 0.12, 0.35)):
        h = c.surf.ray((x, 0.06, -4.0), (0, 0, 1))
        if h:
            spike(c.geo, h[0] + Vector((0, 0, 0.03)), h[0] + Vector((0, 0.04, -0.17)), 0.05, M("IronDark"), segs=5)


def hand_wraps(c):
    c.wrap(M("Bandage"), -0.12, 0.15, rows=5, cols=18, t=0.04, emb=0.035, hem=jag(5, 0.03), grow=0.04)


# ------------------------------------------------------------------ legs
def ul_trousers(c):
    c.wrap(M("Cloth_Dark"), -0.66, 0.64, rows=6, cols=18, t=0.05, emb=0.04, grow=0.09)


def ul_shorts(c):
    c.wrap(M("Cloth_Rag"), -0.05, 0.64, rows=5, cols=18, t=0.055, emb=0.04, hem=jag(6, 0.09))


def ul_knee(c):
    I = M("Iron")
    c.wrap(I, -0.64, -0.20, rows=5, cols=10, arc=(-75, 75), t=0.08, emb=0.05)
    h = front_hit(c, 0.0, -0.45)
    if h:
        spike(c.geo, h[0], h[0] + Vector((0, -0.04, -0.28)), 0.08, M("IronDark"), segs=6)


def ll_trousers(c):
    c.wrap(M("Cloth_Dark"), -0.52, 0.62, rows=6, cols=18, t=0.05, emb=0.04, hem=jag(6, 0.05), grow=0.07)


def ll_trousers_cut(c):
    c.wrap(M("Cloth_Dark"), 0.0, 0.62, rows=5, cols=18, t=0.05, emb=0.04, hem=jag(6, 0.07), grow=0.07)


def ll_wraps(c):
    B = M("Cloth_Rag")
    for y0, y1, n in ((-0.60, -0.40, 5), (-0.34, -0.14, 6), (-0.06, 0.12, 7)):
        c.wrap(B, y0, y1, rows=3, cols=18, t=0.05, emb=0.04, hem=jag(n, 0.04), grow=0.04)


def ll_greaves(c):
    I = M("Iron")
    c.wrap(I, -0.5, 0.34, rows=7, cols=12, arc=(-85, 85), t=0.075, emb=0.05, grow=0.04)
    c.wrap(M("LeatherDark"), -0.52, -0.40, rows=2, cols=18, t=0.09, emb=0.05, check=False)


def ll_boot(c):
    L, F = M("Leather"), M("Fur_Dark")
    c.wrap(L, -0.64, -0.02, rows=6, cols=18, t=0.07, emb=0.045)
    c.wrap(F, -0.1, 0.02, rows=3, cols=18, t=0.13, emb=0.06, hem=jag(9, 0.04), check=False)


def foot_boot(c):
    c.wrap(M("Leather"), -0.156, 0.12, rows=5, cols=22, t=0.07, emb=0.045, cap_bottom=True)
    c.wrap(M("LeatherDark"), -0.156, -0.09, rows=2, cols=22, t=0.09, emb=0.05, check=False)


def foot_wraps(c):
    c.wrap(M("Cloth_Rag"), -0.156, 0.12, rows=5, cols=22, t=0.05, emb=0.04, hem=jag(5, 0.03), cap_bottom=True, grow=0.04)


def foot_peg_cover(c):
    pass


# ------------------------------------------------------------------ registration
def reg_all():
    def S(name, cat, kind, desc, entries, excludes=()):
        st = style(name, cat, kind, desc, excludes)
        for gen, slot, fn, *att in entries:
            part(st, gen, slot, fn, att[0] if att else None)

    # hair / beards (accessories on the Head)
    for nm, fn, d, ex in (
            ("hair_topknot", hair_topknot, "shaved sides, crest, knot and tail", ()),
            ("hair_braids", hair_braids, "cropped cap with two beaded braids", ()),
            ("hair_mohawk", hair_mohawk, "tall spiked mohawk", ()),
            ("hair_bald_locks", hair_bald_locks, "bald crown, two side locks", ()),
            ("hair_mane", hair_mane, "long mane down the back", ()),
            ("hair_crop", hair_crop, "short crop", ()),
            ("hair_ponytail", hair_ponytail, "high ponytail", ()),
            ("hair_wild", hair_wild, "wild spiky hair", ()),
            ("hair_dreads", hair_dreads, "dreadlocks", ())):
        S(nm, "hair", "accessory", d, [("Head", "hair", fn, "HairAttachment")], ex)
    for nm, fn, d in (("beard_goatee", beard_goatee, "pointed goatee"), ("beard_full", beard_full, "full beard"),
                      ("beard_braids", beard_braids, "three chin braids")):
        S(nm, "hair", "accessory", d, [("Head", "beard", fn, "FaceFrontAttachment")])
    # face marks, injuries, jewellery
    for nm, fn, d in (("scar_diag", mark_scar_diag, "raised diagonal scar across the face"),
                      ("scar_claw", mark_scar_claw, "three claw scars"),
                      ("scar_brow", mark_scar_brow, "scar through the brow"),
                      ("paint_bar", mark_paint_bar, "red war-paint bar over the eyes"),
                      ("paint_chin", mark_paint_chin, "white chin stripes"),
                      ("paint_skull", mark_paint_skull, "white skull paint with black eye marks"),
                      ("paint_half", mark_paint_half, "blue diagonal face paint")):
        S(nm, "injury" if nm.startswith("scar") else "paint", "accessory", d,
          [("Head", "facemark", fn, "FaceFrontAttachment")])
    S("eyepatch_L", "injury", "accessory", "eyepatch over the left eye (character left)",
      [("Head", "eyewear", eyepatch_L, "FaceFrontAttachment")])
    S("eyepatch_R", "injury", "accessory", "eyepatch over the right eye",
      [("Head", "eyewear", eyepatch_R, "FaceFrontAttachment")])
    S("bandage_head", "injury", "accessory", "head bandage across one eye", [("Head", "eyewear", bandage_head,
                                                                           "HatAttachment")],
      excludes=["Head.headgear"])
    S("earring_L", "jewellery", "accessory", "gold ring in the left ear", [("Head", "ears", earring_L,
                                                                          "FaceCenterAttachment")])
    S("earring_R", "jewellery", "accessory", "gold ring in the right ear", [("Head", "ears", earring_R,
                                                                          "FaceCenterAttachment")])
    S("earrings", "jewellery", "accessory", "gold rings in both ears", [("Head", "ears", earrings,
                                                                       "FaceCenterAttachment")])
    S("nose_ring", "jewellery", "accessory", "gold nose ring", [("Head", "nosering", nose_ring,
                                                                "FaceFrontAttachment")])
    for nm, fn, d in (("tusks_std", tusks_std, "standard upswept tusks"), ("tusks_short", tusks_short, "short tusks"),
                      ("tusks_long", tusks_long, "long curved tusks"),
                      ("tusks_broken_R", tusks_broken_R, "right tusk snapped off"),
                      ("tusks_ringed", tusks_ringed, "tusks with gold rings"),
                      ("tusks_boar", tusks_boar, "heavy boar tusks, forward-out"),
                      ("tusks_small", tusks_small, "small tusks")):
        S(nm, "injury" if "broken" in nm else "tusks", "accessory", d, [("Head", "tusks", fn, "FaceFrontAttachment")])
    # headgear
    for nm, cat, kind, fn, d, ex in (
            ("helm_cap", "armour", "shell", helm_cap, "iron cap with nasal bar", ["Head.hair"]),
            ("helm_horned", "armour", "shell", helm_horned, "horned iron helm", ["Head.hair"]),
            ("helm_spiked", "armour", "shell", helm_spiked, "spiked helm with cheek guards", ["Head.hair"]),
            ("helm_great", "armour", "shell", helm_great, "closed great helm", ["Head.hair", "Head.beard",
                                                                                "Head.facemark", "Head.eyewear",
                                                                                "Head.tusks"]),
            ("helm_skull", "armour", "shell", helm_skull, "bone skull helm with fur trim", ["Head.hair"]),
            ("cap_leather", "clothes", "shell", cap_leather, "leather cap with ear flaps", ["Head.hair"]),
            ("bandana", "clothes", "shell", bandana, "red bandana with knot", ["Head.hair"]),
            ("hood", "clothes", "shell", hood, "hood with pointed tip", ["Head.hair"]),
            ("horns_bone", "armour", "shell", horns_bone, "shaman horn band with skull", [])):
        S(nm, cat, kind, d, [("Head", "headgear", fn, "HatAttachment")], ex)
    # torso clothing and armour
    for nm, cat, slot, fn, d in (
            ("jerkin", "clothes", "cloth", ut_jerkin, "laced leather jerkin"),
            ("tunic", "clothes", "cloth", ut_tunic, "long cloth tunic with rope belt"),
            ("wraps", "clothes", "cloth", ut_wraps, "ragged chest wraps with diagonal strap"),
            ("bandages", "clothes", "cloth", ut_bandages, "bandaged torso"),
            ("apron", "clothes", "cloth", ut_apron, "leather apron")):
        entries = [("UpperTorso", slot, fn)]
        if nm == "tunic":
            entries.append(("LowerTorso", "legwear", lt_tunic_skirt))
        if nm == "apron":
            entries.append(("LowerTorso", "legwear", lt_apron))
        S(nm, cat, "shell", d, entries)
    S("fur_mantle", "clothes", "shell", "fur mantle over the shoulders", [("UpperTorso", "cape", ut_fur_mantle,
                                                                          "NeckAttachment")])
    S("plate_chest", "armour", "shell", "overlapping iron lames over chest and back",
      [("UpperTorso", "armour", ut_plate_chest)])
    S("bone_ribs", "armour", "shell", "ribcage armour from bone bars", [("UpperTorso", "armour", ut_bone_ribs)])
    S("harness", "armour", "shell", "crossed leather harness with ring", [("UpperTorso", "sash", ut_harness)])
    S("bandolier", "armour", "shell", "bandolier with pouches", [("UpperTorso", "sash", ut_bandolier)])
    S("necklace_bone", "trophy", "accessory", "tooth necklace", [("UpperTorso", "neck", ut_necklace_bone,
                                                                 "NeckAttachment")])
    S("necklace_skull", "trophy", "accessory", "tooth necklace with skull pendant",
      [("UpperTorso", "neck", ut_necklace_skull, "NeckAttachment")])
    S("banner_back", "trophy", "accessory", "back banner on a pole", [("UpperTorso", "back", ut_banner,
                                                                      "BodyBackAttachment")])
    S("pack_back", "trophy", "accessory", "rucksack with bedroll", [("UpperTorso", "back", ut_pack,
                                                                    "BodyBackAttachment")])
    S("cloak", "clothes", "shell", "short cloak with fur collar", [("UpperTorso", "back", ut_cloak,
                                                                    "BodyBackAttachment")])
    S("rack_back", "trophy", "accessory", "bone-spike trophy rack", [("UpperTorso", "back", ut_rack,
                                                                      "BodyBackAttachment")])
    # lower torso
    S("belt", "clothes", "shell", "leather belt with buckle", [("LowerTorso", "belt", lt_belt)])
    S("belt_trophy", "trophy", "shell", "belt with skull trophies", [("LowerTorso", "belt", lt_belt_trophy)])
    S("belt_pouches", "clothes", "shell", "belt with pouches", [("LowerTorso", "belt", lt_belt_pouches)])
    S("kilt", "clothes", "shell", "war kilt (front and back panels)", [("LowerTorso", "legwear", lt_kilt)])
    S("loincloth", "clothes", "shell", "loincloth", [("LowerTorso", "legwear", lt_loincloth)])
    S("fur_skirt", "clothes", "shell", "fur skirt", [("LowerTorso", "legwear", lt_fur_skirt)])
    S("trousers", "clothes", "shell", "cloth trousers",
      [("LowerTorso", "legwear", lt_trousers), ("UpperLeg", "legwear", ul_trousers),
       ("LowerLeg", "legwear", ll_trousers)])
    S("trousers_cut", "clothes", "shell", "trousers cut off above a peg or stump",
      [("LowerTorso", "legwear", lt_trousers), ("UpperLeg", "legwear", ul_trousers),
       ("LowerLeg", "legwear", ll_trousers_cut)])
    S("trousers_legs", "clothes", "shell", "cloth trouser legs without waist piece",
      [("UpperLeg", "legwear", ul_trousers), ("LowerLeg", "legwear", ll_trousers)])
    S("shorts_rag", "clothes", "shell", "ragged shorts", [("LowerTorso", "legwear", lt_trousers),
                                                          ("UpperLeg", "legwear", ul_shorts)])
    S("pelvis_plate", "armour", "shell", "iron hip plates", [("LowerTorso", "armour", lt_pelvis_plate)])
    # arms
    S("pauldron_iron", "armour", "shell", "iron pauldrons", [("UpperArm", "armour", ua_pauldron_iron)])
    S("pauldron_spiked", "armour", "shell", "spiked iron pauldrons", [("UpperArm", "armour", ua_pauldron_spiked)])
    S("pauldron_fur", "armour", "shell", "fur shoulder pads", [("UpperArm", "armour", ua_pauldron_fur)])
    S("sleeves", "clothes", "shell", "cloth sleeves", [("UpperArm", "cloth", ua_sleeve), ("LowerArm", "cloth",
                                                                                         la_sleeve)])
    S("bracers_iron", "armour", "shell", "iron bracers", [("LowerArm", "armour", la_bracer_iron)])
    S("bracers_spiked", "armour", "shell", "spiked iron bracers", [("LowerArm", "armour", la_bracer_spiked)])
    S("bracers_leather", "clothes", "shell", "laced leather bracers", [("LowerArm", "armour", la_bracer_leather)])
    S("arm_wraps", "clothes", "shell", "ragged forearm wraps", [("LowerArm", "armour", la_wraps)])
    S("fur_cuffs", "clothes", "shell", "fur cuffs", [("LowerArm", "armour", la_fur_cuff)])
    S("gauntlets", "armour", "shell", "iron gauntlets with knuckle spikes", [("Hand", "armour", hand_gauntlet)])
    S("hand_wraps", "clothes", "shell", "hand wraps", [("Hand", "armour", hand_wraps)])
    # legs
    S("knee_guards", "armour", "shell", "iron knee guards with spike", [("UpperLeg", "armour", ul_knee)])
    S("greaves", "armour", "shell", "iron greaves", [("LowerLeg", "armour", ll_greaves)])
    S("leg_wraps", "clothes", "shell", "ragged shin wraps", [("LowerLeg", "armour", ll_wraps)])
    S("boots", "clothes", "shell", "leather boots with fur cuff", [("LowerLeg", "footwear", ll_boot),
                                                                  ("Foot", "footwear", foot_boot)])
    S("foot_wraps", "clothes", "shell", "cloth foot wraps", [("Foot", "footwear", foot_wraps)])


reg_all()


# =========================================================================== body types and recipes
# Per-part (x, y, z) scale tables, ENEMY RIGS ONLY (they differ from the player's Humanoid BODY_SCALES).
# Scaling is applied per part to the body module, its shells and accessories and to the rig attachments.
BODY_TYPES = {
    "normal": {},
    "tall": {"UpperTorso": (0.96, 1.10, 0.96), "LowerTorso": (0.96, 1.0, 0.96), "UpperArm": (0.92, 1.14, 0.92),
             "LowerArm": (0.92, 1.14, 0.92), "Hand": (0.94, 1.0, 0.94), "UpperLeg": (0.94, 1.18, 0.94),
             "LowerLeg": (0.94, 1.18, 0.94), "Foot": (0.96, 1.0, 0.98), "Head": (0.97, 1.0, 0.97)},
    "short": {"Head": (1.06, 1.04, 1.06), "UpperTorso": (1.0, 0.9, 1.0), "UpperArm": (1.0, 0.88, 1.0),
              "LowerArm": (1.0, 0.88, 1.0), "UpperLeg": (1.0, 0.82, 1.0), "LowerLeg": (1.0, 0.82, 1.0)},
    "fat": {"Head": (1.06, 1.0, 1.06), "UpperTorso": (1.04, 1.0, 1.02), "LowerTorso": (1.04, 1.0, 1.02),
            "UpperArm": (1.2, 1.0, 1.2), "LowerArm": (1.16, 0.98, 1.16), "Hand": (1.1, 1.0, 1.1),
            "UpperLeg": (1.14, 0.96, 1.14), "LowerLeg": (1.1, 0.94, 1.1), "Foot": (1.08, 1.0, 1.08)},
    "thin": {"Head": (0.96, 1.0, 0.96), "UpperTorso": (0.9, 1.03, 0.9), "LowerTorso": (0.9, 1.0, 0.9),
             "UpperArm": (0.72, 1.06, 0.72), "LowerArm": (0.7, 1.06, 0.7), "Hand": (0.86, 1.0, 0.86),
             "UpperLeg": (0.72, 1.04, 0.74), "LowerLeg": (0.7, 1.04, 0.72), "Foot": (0.86, 1.0, 0.9)},
    "lean": {"UpperTorso": (0.95, 1.03, 0.93), "LowerTorso": (0.94, 1.0, 0.92), "UpperArm": (0.88, 1.05, 0.88),
             "LowerArm": (0.86, 1.05, 0.86), "Hand": (0.94, 1.0, 0.94), "UpperLeg": (0.88, 1.05, 0.88),
             "LowerLeg": (0.86, 1.05, 0.86), "Foot": (0.94, 1.0, 0.96)},
    "strong": {"UpperTorso": (1.1, 1.03, 1.08), "LowerTorso": (1.08, 1.0, 1.06), "UpperArm": (1.2, 1.0, 1.2),
               "LowerArm": (1.16, 1.0, 1.16), "Hand": (1.1, 1.0, 1.1), "UpperLeg": (1.1, 1.02, 1.1),
               "LowerLeg": (1.06, 1.02, 1.06), "Foot": (1.06, 1.0, 1.06), "Head": (1.02, 1.0, 1.02)},
    "runt": {"Head": (1.0, 0.98, 1.0), "UpperTorso": (0.84, 0.82, 0.84), "LowerTorso": (0.84, 0.84, 0.84),
             "UpperArm": (0.82, 0.8, 0.82), "LowerArm": (0.8, 0.8, 0.8), "Hand": (0.9, 0.86, 0.9),
             "UpperLeg": (0.8, 0.76, 0.8), "LowerLeg": (0.8, 0.76, 0.8), "Foot": (0.88, 0.9, 0.88)},
    "huge": {"Head": (1.1, 1.08, 1.1), "UpperTorso": (1.2, 1.14, 1.16), "LowerTorso": (1.18, 1.1, 1.14),
             "UpperArm": (1.24, 1.14, 1.24), "LowerArm": (1.2, 1.14, 1.2), "Hand": (1.16, 1.1, 1.16),
             "UpperLeg": (1.16, 1.14, 1.16), "LowerLeg": (1.12, 1.14, 1.12), "Foot": (1.12, 1.0, 1.12)},
}

PEG_BAD = {"boots", "foot_wraps", "trousers", "trousers_legs", "leg_wraps", "greaves"}
HOOK_BAD = {"gauntlets", "hand_wraps"}

RECIPES = [
    {"id": "runt_scrapper", "name": "Runt scrapper", "bodyType": "runt", "skin": "grey_green",
     "recolor": {"OrcV_Cloth_Rag": "OrcV_Cloth_Sack"},
     "body": {"Head": "grunt", "UpperTorso": "base"},
     "mods": ["helm_cap", "tusks_small", "paint_chin", "wraps", "shorts_rag", "leg_wraps", "foot_wraps",
              "arm_wraps", "hand_wraps", "belt_pouches"]},
    {"id": "brute_crusher", "name": "Brute crusher", "bodyType": "huge", "skin": "dark_moss", "recolor": {},
     "body": {"Head": "brute", "UpperTorso": "brute"},
     "mods": ["hair_mohawk", "tusks_boar", "paint_bar", "pauldron_spiked", "bracers_spiked", "loincloth", "knee_guards",
              "belt_trophy", "necklace_bone", "boots"]},
    {"id": "fat_butcher", "name": "Fat butcher (hook)", "bodyType": "fat", "skin": "brown_olive",
     "recolor": {"OrcV_Leather": "OrcV_LeatherDark"},
     "body": {"Head": "flatnose", "UpperTorso": "fat", "LowerTorso": "fat", "LeftHand": "hook"},
     "mods": ["cap_leather", "tusks_std", "apron", "belt", "boots", "bracers_leather:R", "scar_brow"]},
    {"id": "lean_berserker", "name": "Lean berserker", "bodyType": "lean", "skin": "ember_brown",
     "recolor": {"Orc_Body_Eye": "OrcV_Eye_Red"},
     "body": {"Head": "sharp", "UpperTorso": "base"},
     "mods": ["hair_dreads", "paint_skull", "tusks_ringed", "bandages", "shorts_rag", "hand_wraps", "foot_wraps",
              "leg_wraps", "arm_wraps"]},
    {"id": "shaman_hunch", "name": "Hunched shaman", "bodyType": "thin", "skin": "pale_ash",
     "recolor": {"OrcV_Cloth_Sack": "OrcV_Cloth_Blue", "Orc_Body_Eye": "OrcV_Eye_Pale"},
     "body": {"Head": "elder", "UpperTorso": "hunch"},
     "mods": ["horns_bone", "beard_full", "fur_mantle", "tunic", "necklace_skull", "earrings", "tusks_short",
              "sleeves", "belt_pouches", "foot_wraps"]},
    {"id": "veteran_oneeye", "name": "One-eyed veteran", "bodyType": "strong", "skin": "olive", "recolor": {},
     "body": {"Head": "base", "UpperTorso": "base"},
     "mods": ["hair_topknot", "eyepatch_L", "scar_diag", "tusks_broken_R", "jerkin", "pauldron_iron:L", "belt",
              "bracers_leather", "trousers", "boots"]},
    {"id": "peg_raider", "name": "Peg-leg raider (left)", "bodyType": "normal", "skin": "brown_olive",
     "recolor": {},
     "body": {"Head": "broken", "LeftLowerLeg": "peg", "LeftFoot": "peg"},
     "mods": ["bandana", "earrings", "eyepatch_R", "tusks_std", "jerkin", "bandolier", "belt", "trousers_cut:L",
              "trousers_legs:R", "boots:R", "hand_wraps"]},
    {"id": "hook_raider", "name": "Hook-hand raider (right)", "bodyType": "lean", "skin": "dark_moss",
     "recolor": {"OrcV_Leather": "OrcV_LeatherDark"},
     "body": {"Head": "hawk", "RightHand": "hook"},
     "mods": ["hair_bald_locks", "beard_goatee", "jerkin", "trousers", "boots", "bandolier", "tusks_std",
              "earring_L", "scar_brow"]},
    {"id": "iron_guard", "name": "Iron guard", "bodyType": "strong", "skin": "grey_green", "recolor": {},
     "body": {"Head": "brute", "UpperTorso": "brute"},
     "mods": ["helm_great", "plate_chest", "pauldron_iron", "bracers_iron", "gauntlets", "greaves", "kilt",
              "belt", "pelvis_plate", "banner_back", "boots"]},
    {"id": "chieftain", "name": "Chieftain", "bodyType": "huge", "skin": "olive",
     "recolor": {"OrcV_Cloth_Red": "OrcV_Cloth_Dark"},
     "body": {"Head": "brute", "UpperTorso": "brute"},
     "mods": ["helm_horned", "beard_braids", "tusks_ringed", "fur_mantle", "harness", "pauldron_spiked",
              "bracers_spiked", "gauntlets", "fur_skirt", "belt_trophy", "necklace_bone", "rack_back", "boots"]},
    {"id": "hooded_scout", "name": "Hooded scout", "bodyType": "tall", "skin": "grey_green",
     "recolor": {"OrcV_Leather": "OrcV_LeatherTan"},
     "body": {"Head": "sharp", "UpperTorso": "base"},
     "mods": ["hood", "cloak", "tusks_small", "jerkin", "bracers_leather", "trousers", "boots", "belt_pouches",
              "scar_brow"]},
    {"id": "warrior_woman", "name": "Female warrior", "bodyType": "lean", "skin": "brown_olive",
     "recolor": {"OrcV_Cloth_Red": "OrcV_Cloth_Blue"},
     "body": {"Head": "female_a", "UpperTorso": "female", "LowerTorso": "female"},
     "mods": ["hair_braids", "tusks_small", "earrings", "plate_chest", "pauldron_iron:R", "bracers_iron",
              "kilt", "belt", "boots", "scar_brow"]},
    {"id": "elder_orc", "name": "Elder", "bodyType": "short", "skin": "pale_ash",
     "recolor": {"OrcV_Hair_Blond": "OrcV_Hair_White", "OrcV_Hair_Grey": "OrcV_Hair_White",
                 "Orc_Body_Eye": "OrcV_Eye_Pale"},
     "body": {"Head": "elder", "UpperTorso": "gaunt", "LowerTorso": "gaunt"},
     "mods": ["hair_mane", "beard_full", "tunic", "fur_cuffs", "necklace_bone", "earrings", "tusks_short",
              "sleeves", "belt", "foot_wraps"]},
    {"id": "witch_orc", "name": "Orc witch", "bodyType": "thin", "skin": "bog_teal",
     "recolor": {"OrcV_Cloth_Sack": "OrcV_Cloth_Dark", "Orc_Body_Eye": "OrcV_Eye_Amber"},
     "body": {"Head": "female_b", "UpperTorso": "female", "LowerTorso": "female"},
     "mods": ["hair_dreads", "paint_half", "tusks_small", "earrings", "nose_ring", "necklace_skull", "sleeves",
              "tunic", "belt_pouches", "foot_wraps"]},
    {"id": "scavenger_junk", "name": "Scavenger (peg right)", "bodyType": "normal", "skin": "dark_moss",
     "recolor": {},
     "body": {"Head": "noear", "RightLowerLeg": "peg", "RightFoot": "peg"},
     "mods": ["bandage_head", "earring_R", "tusks_std", "wraps", "pauldron_iron:L",
              "pauldron_fur:R", "belt_pouches", "bracers_leather:L", "hand_wraps", "trousers_cut:R",
              "trousers_legs:L", "boots:L"]},
    {"id": "fat_warlord", "name": "Fat warlord", "bodyType": "fat", "skin": "ember_brown",
     "recolor": {"OrcV_Cloth_Red": "OrcV_Cloth_Green"},
     "body": {"Head": "brute", "UpperTorso": "fat", "LowerTorso": "fat"},
     "mods": ["helm_spiked", "beard_braids", "tusks_boar", "plate_chest", "pauldron_spiked", "kilt", "belt_trophy",
              "bracers_iron", "boots"]},
    {"id": "ranger_archer", "name": "Ranger", "bodyType": "lean", "skin": "olive",
     "recolor": {"OrcV_Leather": "OrcV_Cloth_Green"},
     "body": {"Head": "female_b", "UpperTorso": "base"},
     "mods": ["hair_ponytail", "tusks_small", "scar_diag", "jerkin", "bracers_leather", "trousers", "boots",
              "bandolier", "pack_back", "earring_L"]},
    {"id": "bone_priest", "name": "Bone priest", "bodyType": "thin", "skin": "pale_ash",
     "recolor": {"OrcV_Cloth_Red": "OrcV_Cloth_Dark"},
     "body": {"Head": "hawk", "UpperTorso": "gaunt", "LowerTorso": "gaunt"},
     "mods": ["helm_skull", "bone_ribs", "paint_skull", "tusks_long", "kilt", "arm_wraps", "leg_wraps",
              "foot_wraps", "hand_wraps", "belt"]},
]


def part_style(recipe, part):
    gen, _ = vc.split_part(part)
    return recipe["body"].get(part) or recipe["body"].get(gen) or "base"


def expand_mods(recipe):
    """[(style, part)] for every recipe module entry (centre parts once, sided parts per side filter)."""
    out = []
    for item in recipe["mods"]:
        name, _, sidef = item.partition(":")
        for gen in STYLES[name]["parts"]:
            sides = [None] if gen in vc.CENTRE_PARTS else ([sidef] if sidef else ["L", "R"])
            for sd in sides:
                out.append((name, vc.full_part(gen, sd)))
    return out


def validate_recipes(recipes):
    errors = []
    ids = set()
    for rc in recipes:
        rid = rc["id"]
        if rid in ids:
            errors.append(f"{rid}: duplicate recipe id")
        ids.add(rid)
        if rc["bodyType"] not in BODY_TYPES:
            errors.append(f"{rid}: unknown body type {rc['bodyType']}")
        if rc["skin"] not in TONES:
            errors.append(f"{rid}: unknown skin tone {rc['skin']}")
        for key, st in rc["body"].items():
            gen, _ = vc.split_part(key)
            if gen not in BODY_STYLES or st not in BODY_STYLES[gen]:
                errors.append(f"{rid}: unknown body style {key}={st}")
        for item in rc["mods"]:
            name, _, sidef = item.partition(":")
            if name not in STYLES:
                errors.append(f"{rid}: unknown module style {name}")
            if sidef not in ("", "L", "R"):
                errors.append(f"{rid}: bad side filter {item}")
        for old, new in rc["recolor"].items():
            if new not in cc.PALETTE:
                errors.append(f"{rid}: recolour target {new} not in palette")
        if errors and any(e.startswith(rid) for e in errors):
            continue
        slots = {}
        for part in vc.PARTS:
            slots[f"{part}.body"] = "body"
        entries = expand_mods(rc)
        for name, part in entries:
            gen, _ = vc.split_part(part)
            key = f"{part}.{STYLES[name]['parts'][gen]['slot']}"
            if key in slots:
                errors.append(f"{rid}: slot {key} occupied twice ({slots[key]}, {name})")
            slots[key] = name
        for name, part in entries:
            for ex in STYLES[name]["excludes"]:
                if ex in slots:
                    errors.append(f"{rid}: {name} excludes {ex}, which is occupied by {slots[ex]}")
            gen, side = vc.split_part(part)
            if name in PEG_BAD and part_style(rc, part) == "peg":
                errors.append(f"{rid}: {name} cannot cover a peg ({part})")
            if name in PEG_BAD and gen == "Foot" and part_style(rc, part) == "peg":
                errors.append(f"{rid}: {name} cannot cover a peg foot")
            if name in HOOK_BAD and part_style(rc, part) == "hook":
                errors.append(f"{rid}: {name} cannot cover a hook hand ({part})")
    return errors


# =========================================================================== library
class Library:
    def __init__(self, fits):
        self.fits = fits
        self.modules = {}

    def body(self, part, style):
        mid = f"body.{part}.{style}"
        if mid not in self.modules:
            geo = raw_geo(part, style)
            if (vc.split_part(part)[0], style) not in PREFITTED:
                geo = self.fits[part].apply(geo)
            self.modules[mid] = vc.Module(mid, "body", part, f"{part}.body", style, geo, base_style=style)
        return self.modules[mid]

    def styled(self, name, part, body_style, env=None):
        """env = (bodyType, scales, cf, items): assembled context; the garment is sculpted over body + the lower
        layers actually worn and then fitted in assembled space. The layer stack is part of the cache key."""
        import types
        import zlib
        gen, side = vc.split_part(part)
        sd = STYLES[name]["parts"][gen]
        body = self.body(part, body_style)
        low, bt, scales, cf = [], "none", None, None
        if env is not None:
            bt, scales, cf, items = env
            gm = types.SimpleNamespace(part=part, kind="x")
            rk = SLOT_RANK[sd["slot"]]
            low = [it for it in items if it.rank < rk and lower_ok(it.mod, gm)]
        sig = zlib.crc32("|".join(sorted(it.mod.id for it in low)).encode()) & 0xFFFFFF
        mid = f"{name}.{part}.{body_style}@{bt}~{sig:06x}"
        if mid in self.modules:
            return self.modules[mid]
        atts = {k: Vector(v[:3]) for k, v in RIG.attachments(part).items()}
        layers = None
        if env is not None:
            layers = Geo()
            layers.merge(body.geo)
            inv_s = Vector((1 / scales[part][0], 1 / scales[part][1], 1 / scales[part][2]))
            cfi = cf[part].inverted()
            for it in low:
                if it.mod is body:
                    continue
                if it.mod.part == part:
                    layers.merge(it.mod.geo)
                elif gen == "LowerTorso" and vc.split_part(it.mod.part)[0] == "UpperLeg":
                    og = Geo()
                    og.verts = [vc.vmul(inv_s, cfi @ w) for w in it.verts]
                    og.faces = [list(f) for f in it.faces]
                    og.mats = ["x"] * len(og.faces)
                    layers.merge(og)
        ctx = vc.ShellCtx(part, body.geo, RIG.size(part), atts, layers_geo=layers)
        sd["fn"](ctx)
        fit_stats = None
        if env is not None and FIT_ENABLED and name not in FIT_SKIP and (STYLES[name]["kind"] == "shell" or sd["slot"] in ("hair", "beard")):
            gm = types.SimpleNamespace(part=part)
            verts, fit_stats = vc_qa.fit_shell(ctx.geo.verts, ctx.geo.faces, cf[part], scales[part], low,
                                               lambda l, vi: not ear_exempt(l.mod, vi, gm),
                                               region_ok=vc_qa.make_region_ok(ctx.regions, cf[part], scales[part]))
            ctx.geo.verts = verts
        attach = sd["attach"].replace("{S}", "Left" if side == "L" else "Right")
        if attach not in atts:
            raise SystemExit(f"{mid}: attachment {attach} missing on {part}")
        mod = vc.Module(mid, STYLES[name]["kind"], part, f"{part}.{sd['slot']}", name, ctx.geo, attach=attach,
                        attach_pos=atts[attach], regions=ctx.regions, base_style=body_style,
                        notes={"layersWorn": sorted(it.mod.id for it in low if it.mod.kind != "body"),
                               "fit": fit_stats, "bodyType": bt})
        self.modules[mid] = mod
        return mod


def resolve(recipe, lib):
    bodies = [lib.body(p, part_style(recipe, p)) for p in vc.PARTS]
    scales = vc.scales_for(recipe["bodyType"], BODY_TYPES)
    cf = vc.chain_cframes(RIG, scales)
    items = [vc_qa.Item(m, cf[m.part], scales[m.part], 0) for m in bodies]
    env = (recipe["bodyType"], scales, cf, items)
    entries = expand_mods(recipe)
    order = sorted(range(len(entries)),
                   key=lambda i: (SLOT_RANK[STYLES[entries[i][0]]["parts"][vc.split_part(entries[i][1])[0]]["slot"]], i))
    built = {}
    for i in order:
        name, part = entries[i]
        m = lib.styled(name, part, part_style(recipe, part), env)
        built[i] = m
        items.append(vc_qa.Item(m, cf[m.part], scales[m.part], rank_of(m)))
    return bodies + [built[i] for i in range(len(entries))]


def skin_overrides(recipe):
    t = recipe["skin"]
    ov = {"Orc_Body_Skin": f"OrcV_Skin_{t}", "Orc_Body_SkinDark": f"OrcV_SkinDark_{t}"}
    ov.update(recipe["recolor"])
    return ov


def budget_for(m):
    return {"body": vc.MAX_BODY_PART_TRIS, "shell": vc.MAX_SHELL_TRIS, "accessory": vc.MAX_ACCESSORY_TRIS}[m.kind]


def create_library_objects(lib):
    scene = bpy.context.scene
    root_col = bpy.data.collections.new(LIB_NAME)
    scene.collection.children.link(root_col)
    cats = {}
    for i, mid in enumerate(sorted(lib.modules)):
        m = lib.modules[mid]
        m.mesh = vc.make_mesh(f"{MESH_PREFIX}{mid}", m.geo, origin=m.attach_pos)
        cat = m.part if m.kind == "body" else m.style
        col = cats.get(cat)
        if col is None:
            col = bpy.data.collections.new(f"MODULES | {cat}")
            root_col.children.link(col)
            cats[cat] = col
        root = bpy.data.objects.new(f"ROOT | {MESH_PREFIX}{mid}", None)
        root.empty_display_type = "ARROWS"
        root.empty_display_size = 0.08
        root.location = ((i % 20) * 1.8 - 18.0, 14.0 + (i // 20) * 1.8, 0.0)
        col.objects.link(root)
        obj = bpy.data.objects.new(f"{MESH_PREFIX}{mid}", m.mesh)
        col.objects.link(obj)
        obj.parent = root
        obj.matrix_parent_inverse = Matrix.Identity(4)
        root["eldoria_module"] = mid
        root["eldoria_r15_part"] = m.part
        root["eldoria_slot"] = m.slot
        root["eldoria_kind"] = m.kind
        if m.attach:
            root["eldoria_attachment"] = m.attach
        m.obj = obj
    return root_col


def module_qa(lib):
    errors = []
    bpy.context.view_layer.update()
    for mid, m in lib.modules.items():
        r = cc.qa_mesh(m.obj, max_tris=budget_for(m), max_materials=vc.MAX_MATERIALS)
        if r["triangles"] != m.geo.tris():
            r["errors"].append(f"tri mismatch {r['triangles']} vs {m.geo.tris()}")
        if m.obj.data.color_attributes:
            r["errors"].append("has colour attributes")
        for mname in r["material_names"]:
            if mname not in cc.PALETTE:
                r["errors"].append(f"unknown material {mname}")
        m.qa = r
        errors += [f"{mid}: {e}" for e in r["errors"]]
    return errors


def joint_ball_qa(lib):
    """orc_body.check_joint_balls on newly sculpted torsos, peg lower legs and hook hands (unscaled rig)."""
    results, errors, warnings = [], [], []
    wrist = lambda p: [(p, p.replace("Hand", "") + "WristRigAttachment", 0.2, 1.0, "half-Y")]  # noqa: E731
    saved = ob.JOINT_BALLS
    try:
        for mid, m in sorted(lib.modules.items()):
            if m.kind != "body":
                continue
            gen, side = vc.split_part(m.part)
            if not ((gen in ("UpperTorso", "LowerTorso") and m.style != "base") or
                    (gen == "LowerLeg" and m.style == "peg") or gen == "Hand"):
                continue
            solid = ob.Solid(m.geo)
            if gen == "Hand":
                table = wrist(m.part)
            else:
                table = [e for e in saved if e[0] == m.part]
            ob.JOINT_BALLS = table
            res = ob.check_joint_balls({m.part: solid})
            for r in res:
                r = dict(r, module=mid)
                results.append(r)
                if r["outside"] and r["mode"] == "full":
                    errors.append(f"{mid}: joint ball at {r['attachment']} not contained "
                                  f"({r['outside']}/{r['samples']} outside)")
                elif r["outside"]:
                    warnings.append(f"{mid}: half joint ball at {r['attachment']} partly uncovered "
                                    f"({r['outside']}/{r['samples']})")
    finally:
        ob.JOINT_BALLS = saved
    return results, errors, warnings


# =========================================================================== assembly, QA, spec
PER_ROW = 6
ROW_DX = 1.3
ROW_DY = 2.6


def variant_origin(idx):
    row, col = divmod(idx, PER_ROW)
    return Vector(((col - (PER_ROW - 1) / 2) * ROW_DX, row * ROW_DY, 0.0))


COVER_PARTS = {"trousers": {"UpperLeg", "LowerLeg", "LowerTorso"}, "trousers_cut": {"UpperLeg", "LowerTorso"},
               "trousers_legs": {"UpperLeg", "LowerLeg"}, "sleeves": {"UpperArm", "LowerArm"}, "tunic": {"UpperTorso"}}


def cover_map(recipe, mods):
    """{part: cloth material} for body parts whose whole visible surface lies under a cloth garment (base body only)."""
    out = {}
    for m in mods:
        if m.kind != "shell" or m.style not in COVER_PARTS:
            continue
        gen, _ = vc.split_part(m.part)
        if gen not in COVER_PARTS[m.style] or (m.base_style != "base" and m.style != "tunic"):
            continue
        mat = m.geo.mats[0]
        out[m.part] = recipe["recolor"].get(mat, mat)
    return out


def apply_cover(inst):
    ov = cover_map(inst.recipe, inst.mods)
    inst.skin_cover = ov
    t = inst.recipe["skin"]
    for obj, m in inst.objs:
        if m.kind == "body" and m.part in ov:
            vc.apply_overrides(obj, {f"OrcV_Skin_{t}": ov[m.part], f"OrcV_SkinDark_{t}": ov[m.part]})


def assemble_all(lib, recipes):
    scene = bpy.context.scene
    var_col = bpy.data.collections.new(VAR_NAME)
    scene.collection.children.link(var_col)
    insts, errors = [], []
    for idx, rc in enumerate(recipes):
        mods = resolve(rc, lib)
        scales = vc.scales_for(rc["bodyType"], BODY_TYPES)
        inst = vc.instantiate(rc["id"], mods, RIG, scales, variant_origin(idx), var_col, prefix="VARIANT",
                              overrides=skin_overrides(rc))
        inst.recipe, inst.mods, inst.index = rc, mods, idx
        apply_cover(inst)
        tris = sum(m.geo.tris() for m in mods)
        if tris > vc.MAX_CHARACTER_TRIS:
            errors.append(f"{rc['id']}: {tris} tris > {vc.MAX_CHARACTER_TRIS}")
        inst.tris = tris
        for obj, m in inst.objs:
            errors += [f"{rc['id']}/{m.id}: {e}" for e in vc.check_object_materials(obj)]
        parts = [m.part for m in mods if m.kind == "body"]
        if sorted(parts) != sorted(vc.PARTS):
            errors.append(f"{rc['id']}: body slots {len(parts)} != 15")
        insts.append(inst)
    return insts, errors


def variant_poke_qa(insts):
    out, errors = {}, []
    for inst in insts:
        body = {m.part: m for m in inst.mods if m.kind == "body"}
        rows = []
        for m in inst.mods:
            if m.kind == "body" or not m.regions:
                continue
            checked, fails, worst = vc.poke_check(body[m.part].geo, m.geo, m.regions, inst.scales[m.part])
            rows.append({"module": m.id, "checkedVertices": checked, "poking": fails,
                         "worstStuds": round(worst, 4)})
            if fails:
                errors.append(f"{inst.id}/{m.id}: {fails}/{checked} body vertices poke through (worst "
                              f"{worst:.3f} studs)")
        out[inst.id] = rows
    return out, errors


# =========================================================================== layering QA (assembled space)
SLOT_RANK = {"body": 0, "facemark": 1, "legwear": 1.5, "cloth": 2, "footwear": 2.5, "eyewear": 3, "tusks": 3,
             "nosering": 3, "hair": 4, "beard": 4, "armour": 4, "headgear": 5, "belt": 5, "sash": 5, "cape": 6,
             "back": 6, "ears": 6, "neck": 7}
# slots whose pieces are deliberately NOT wrapped over what lies below (they poke out or hang free)
NOT_LOWER = {"tusks", "nosering", "ears", "neck", "back"}
FIT_SLOTS_ACC = {"hair", "beard"}


def slot_name(m):
    return m.slot.split(".", 1)[1]


def rank_of(m):
    return SLOT_RANK[slot_name(m)]


def is_fitted(m):
    return m.kind == "shell" or (m.kind == "accessory" and slot_name(m) in FIT_SLOTS_ACC)


ADJ = {p: {p} for p in vc.PARTS}
for _j, _a, _b, _att in vc.JOINTS:
    ADJ[_a].add(_b)
    ADJ[_b].add(_a)


def lower_ok(low, g):
    """A layer counts as "below" g only when it is on the same part or on a joint-adjacent part."""
    if low.kind != "body" and slot_name(low) in NOT_LOWER:
        return False
    return low.part in ADJ[g.part]


def ear_exempt(low, vi, g):
    return low.kind == "body" and g.part == "Head" and vi in low.geo.tags.get("ear", ())


def vis_min(m):
    s = slot_name(m)
    if m.part == "LowerTorso" and s in ("legwear", "armour"):
        return 0.01  # waist pieces lie under belt, jerkin and kilt by design
    if m.part.endswith("LowerLeg") and s == "footwear":
        return 0.15
    if s in ("belt", "sash"):
        return 0.5
    if s == "ears":
        return 0.4
    if m.kind == "accessory":
        return 0.25
    return 0.2


COVERS = {"eyepatch_L": {-1}, "eyepatch_R": {1}, "bandage_head": {-1}, "helm_great": {-1, 1}}
FRONT = [Vector(d).normalized() for d in ((0, 0, -1), (0.35, 0, -1), (-0.35, 0, -1), (0, 0.35, -1), (0, -0.35, -1))]


def eye_check(inst, items, soup, rep):
    errs = []
    k_head = next(k for k, it in enumerate(items) if it.mod.kind == "body" and it.mod.part == "Head")
    head = items[k_head]
    covered = set()
    for it in items:
        covered |= COVERS.get(it.mod.style, set()) if it.mod.kind != "body" else set()
    sides = {-1: [], 1: []}
    for f, mat in zip(head.faces, head.mod.geo.mats):
        pts = [head.mod.geo.verts[i] for i in f]
        c = sum(pts, Vector((0, 0, 0))) / len(pts)
        if mat == EYE_B or (mat == MOUTH and c.y > 0.05):
            if c.z < -0.4:
                sides[1 if c.x > 0 else -1].append(sum((head.verts[i] for i in f), Vector((0, 0, 0))) / len(f))
    rep["eyes"] = {}
    for sd, cs in sides.items():
        if not cs:
            errs.append(f"{inst.id}: no eye faces found on side {sd}")
            continue
        vis = sum(1 for c in cs if vc_qa.face_visible(soup, c, FRONT, ignore={k_head})) / len(cs)
        rep["eyes"]["R" if sd > 0 else "L"] = {"visibleFraction": round(vis, 3), "covered": sd in covered}
        if sd in covered and vis > 0.1:
            errs.append(f"{inst.id}: covered eye {'R' if sd > 0 else 'L'} still {vis * 100:.0f}% visible")
        if sd not in covered and vis < 0.3:
            errs.append(f"{inst.id}: eye {'R' if sd > 0 else 'L'} hidden by headwear/hair ({vis * 100:.0f}% visible)")
    return errs


def tone_check(inst):
    errs = []
    want, want_d = f"OrcV_Skin_{inst.recipe['skin']}", f"OrcV_SkinDark_{inst.recipe['skin']}"
    cover = getattr(inst, "skin_cover", {})
    for obj, m in inst.objs:
        names = vc.effective_material_names(obj)
        if m.kind == "body" and m.part in cover:
            if cover[m.part] not in names or any(n.startswith("OrcV_Skin") for n in names):
                errs.append(f"{inst.id}/{m.id}: declared cloth cover {cover[m.part]} not applied")
            continue
        for n in names:
            if n in ("Orc_Body_Skin", "Orc_Body_SkinDark"):
                errs.append(f"{inst.id}/{m.id}: skin slot not overridden ({n})")
            elif n.startswith("OrcV_Skin_") and n != want or n.startswith("OrcV_SkinDark_") and n != want_d:
                errs.append(f"{inst.id}/{m.id}: wrong skin tone {n} (expected {want})")
        base = m.geo.material_names()
        if "Orc_Body_Skin" in base and want not in names:
            errs.append(f"{inst.id}/{m.id}: expected skin {want} missing from the object's material slots")
        if "Orc_Body_SkinDark" in base and want_d not in names:
            errs.append(f"{inst.id}/{m.id}: expected dark skin {want_d} missing from the object's material slots")
    return errs



def tone_selftest(insts):
    """Negative control of the material QA: swap one skin slot to another tone and demand an error."""
    inst = insts[0]
    other = next(t for t in TONES if t != inst.recipe["skin"])
    for obj, m in inst.objs:
        for slot in obj.material_slots:
            if slot.link == "OBJECT" and slot.material and slot.material.name.startswith("OrcV_Skin_"):
                keep = slot.material
                slot.material = cc.material(f"OrcV_Skin_{other}")
                caught = bool(tone_check(inst))
                slot.material = keep
                return [] if caught else ["tone self-test: a wrong skin tone was NOT detected"]
    return ["tone self-test: no object-linked skin slot found"]

FIT_ENABLED = True
FIT_SKIP = {"bone_ribs", "hand_wraps", "foot_wraps", "leg_wraps", "arm_wraps", "greaves", "trousers", "trousers_cut", "trousers_legs", "shorts_rag"}  # hand-built clearance (grow), the displacement fit crumpled them
NEEDLE_OK = {"back", "neck"}  # long thin parts by design (banner pole, rack spikes, pendant strings)
ONE_PIECE = {"bandage_head", "eyepatch_L", "eyepatch_R"}
MIN_THICK = 0.012  # studs: 3 * volume / area of every closed island of every module


def module_shape_qa(lib):
    """Sliver and connectivity checks on the library modules (all kinds)."""
    errs, rows = [], []
    for mid, m in sorted(lib.modules.items()):
        for k, ((f0, f1), vol, area) in enumerate(vc_qa.island_stats(m.geo)):
            th = 3 * vol / area if area > 0 else 0.0
            if th < MIN_THICK:
                errs.append(f"{mid}: island {k} is a sliver (thickness {th:.4f} studs, volume {vol:.5f})")
                rows.append({"module": mid, "island": k, "thickness": round(th, 4)})
        if m.kind != "body" and slot_name(m) not in NEEDLE_OK:
            nd = vc_qa.needle_faces(m.geo)
            if nd:
                errs.append(f"{mid}: {len(nd)} needle-thin faces (stray fin or cap fan, longest {max(x[1] for x in nd)} studs)")
                rows.append({"module": mid, "needleFaces": len(nd)})
        if m.style in ONE_PIECE and m.kind != "body":
            comps = vc_qa.island_components(m.geo)
            if len(comps) != 1:
                errs.append(f"{mid}: {len(comps)} detached pieces (must be one connected piece)")
    return errs, rows


def layer_qa(insts):
    out, errors = {}, []
    for inst in insts:
        rep, errs = vc_qa.assembled_qa(inst, rank_of, is_fitted, lower_ok, ear_exempt, vis_min, eye_check)
        errs += tone_check(inst)
        out[inst.id] = rep
        errors += errs
    return out, errors


def height_studs(inst):
    hi = -1e9
    for m in inst.mods:
        mat, s = inst.cf[m.part], inst.scales[m.part]
        for v in m.geo.verts:
            hi = max(hi, (mat @ vmul(s, v)).y)
    return round(hi, 3)


def body_type_spec():
    out = {}
    for bt in BODY_TYPES:
        scales = vc.scales_for(bt, BODY_TYPES)
        cf = vc.chain_cframes(RIG, scales)
        low = min((cf[p] @ vmul(scales[p], v)).y for p in vc.PARTS for v in
                  [Vector((0, -RIG.size(p).y / 2, 0))])
        out[bt] = {
            "scalesByPart": {p: vc.r4(scales[p], 3) for p in vc.PARTS},
            "scaledSizesStuds": {p: vc.r4(vmul(scales[p], RIG.size(p))) for p in vc.PARTS},
            "scaledAttachmentsStuds": {p: {k: vc.r4(vmul(scales[p], Vector(v[:3]))) for k, v in
                                           RIG.attachments(p).items()} for p in vc.PARTS},
            "partOriginsStuds": {p: vc.r4(cf[p].translation) for p in vc.PARTS},
            "approxStandingHeightStuds": round(max((cf[p] @ vmul(scales[p], Vector((0, RIG.size(p).y / 2, 0)))).y
                                                   for p in vc.PARTS) - low, 3),
        }
    return out


def build_spec(lib, fits, recipes, insts, qa, args):
    mods = []
    for mid in sorted(lib.modules):
        m = lib.modules[mid]
        bb = m.bbox()
        mods.append({
            "id": mid, "kind": m.kind, "r15Part": m.part, "slot": m.slot, "style": m.style,
            "bodyStyle": m.base_style, "attachment": m.attach,
            "attachmentPositionStuds": vc.r4(m.attach_pos) if m.attach else None,
            "triangles": m.geo.tris(), "materials": m.geo.material_names(),
            "layersWorn": m.notes.get("layersWorn"), "fitPass": m.notes.get("fit"), "fittedForBodyType": m.notes.get("bodyType"),
            "coverage": [{"yRange": [round(r["y0"], 3), round(r["y1"], 3)], "arcDeg": r["arc"], "hasOpenings": r["mask"] is not None, "checked": r.get("check", True)} for r in m.regions],
            "bboxSizeStuds": bb["sizeStuds"], "bboxCentreOffsetStuds": bb["centreOffsetStuds"],
            "bboxCentreInPartStuds": bb["centreInPartStuds"], "partSizeStuds": vc.r4(RIG.size(m.part)),
            "meshOriginNote": "part centre" if m.kind == "body" else "measured rig attachment "
                                                                    f"{m.attach}",
        })
    styles = {}
    for name, st in sorted(STYLES.items()):
        styles[name] = {"category": st["category"], "kind": st["kind"], "description": st["desc"],
                        "excludesSlots": st["excludes"],
                        "parts": {g: {"slot": f"{g}.{pd['slot']}", "attachment": pd["attach"]} for g, pd in
                                  st["parts"].items()}}
    recs = []
    for inst in insts:
        rc = inst.recipe
        recs.append({
            "id": rc["id"], "name": rc["name"], "bodyType": rc["bodyType"], "skinTone": rc["skin"],
            "recolor": rc["recolor"], "bodyStyles": {p: part_style(rc, p) for p in vc.PARTS},
            "moduleIds": [m.id for m in inst.mods], "triangles": inst.tris,
            "trianglesByPart": {p: sum(m.geo.tris() for m in inst.mods if m.part == p) for p in vc.PARTS},
            "heightStuds": height_studs(inst), "layoutIndex": inst.index,
            "skinOverrides": {p: {"material": mat, "reason": "whole visible part lies under this cloth garment"} for p, mat in sorted(inst.skin_cover.items())},
        })
    return {
        "id": KIT_ID, "category": "character-variants", "race": "Orc",
        "description": "Orc enemy variant portfolio: module library (body modules, closed clothing/armour shells, "
                       "accessories) plus assembled variants on the 15-part R15 rig. DRAFT generator output, "
                       "not production art; unverified in Studio.",
        "source": SOURCE_REL, "generator": "tools/gen/characters/orc_variants.py (+ variant_common.py)",
        "provenance": "procedural (no external mesh or texture); body modules derive from tools/gen/characters/"
                      "orc_body.py",
        "referenceRig": RIG_REL + " (measured in Studio 2026-12-20)",
        "units": {"blender": "metre", "studM": cc.STUD_M,
                  "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
        "forwardAxisBlender": "-Y",
        "fitTransform": {"note": "ONE fixed per-part transform (v' = (v - centre) * scale) derived from the BASE orc "
                                 "part and applied unchanged to every variant of that part and to the shells "
                                 "sculpted on it; variants are NOT re-fitted, so their bounding boxes differ from "
                                 "the part Size (see bboxSizeStuds / bboxCentreOffsetStuds per module).",
                         "parts": {p: fits[p].info() for p in vc.PARTS}},
        "meshOrigin": "body modules: part centre; shells/accessories: the measured rig attachment named per module "
                      "(position only, attachment rotations are not applied)",
        "colouring": "by material only; skin tones and recolours are object-linked material overrides on shared "
                     "mesh data (a per-tone mesh copy or an atlas is needed before Roblox shows them)",
        "budgets": {"maxBodyPartTriangles": vc.MAX_BODY_PART_TRIS, "maxShellTriangles": vc.MAX_SHELL_TRIS,
                    "maxAccessoryTriangles": vc.MAX_ACCESSORY_TRIS, "maxCharacterTriangles": vc.MAX_CHARACTER_TRIS,
                    "maxMaterialsPerMesh": vc.MAX_MATERIALS, "note": "project targets, not verified Roblox limits"},
        "bodyTypes": body_type_spec(),
        "bodyTypeNote": "Per-part scale tables for ENEMY RIGS only; they differ from the player's Humanoid "
                        "BODY_SCALES. Child origin = parent origin + S_parent*parentAttachment - "
                        "S_child*childAttachment. Studio fit (MeshPart sizes, hitbox, animation) is UNVERIFIED.",
        "skinTones": {t: {"skin": list(v[0]), "skinDark": list(v[1])} for t, v in TONES.items()},
        "slotsPerCharacter": 15,
        "styles": styles,
        "modules": mods,
        "recipes": recs,
        "qa": qa,
        "unverified": ["Studio import / ApplyMesh and MeshPart sizing for modules whose bbox differs from the part "
                       "Size", "enemy-rig animation seams and hitboxes", "per-tone atlas or mesh copies",
                       "Roblox triangle and moderation limits", "rigid kilts/skirts/hair clipping during animation"],
    }


# =========================================================================== renders
def render_all(insts, lib, out_dir, threads, only_rows=None):
    out = Path(out_dir)
    written = []
    scene = bpy.context.scene
    # hide the module library from renders
    lib_objs = [m.obj for m in lib.modules.values()]
    all_inst_objs = [o for i in insts for o, _m in i.objs]
    rows = {}
    for inst in insts:
        rows.setdefault(inst.index // PER_ROW, []).append(inst)

    def labels_for(row_insts, facing):
        labs = []
        for inst in row_insts:
            o = inst.origin
            name = f"{inst.index + 1:02d} {inst.recipe['id']}\n{inst.recipe['bodyType']} / {inst.recipe['skin']}"
            labs.append(vc.make_label(name, (o.x, o.y - (0.55 if facing == 'front' else -0.55), -0.02), size=0.09, facing=facing))
        return labs

    for r, row_insts in sorted(rows.items()):
        if only_rows is not None and r not in only_rows:
            continue
        plinths = [vc.make_plinth(i.origin) for i in row_insts]
        objs = [o for i in row_insts for o, _m in i.objs]
        for view, direction, facing in (("front", (0, -1, 0.10), "front"), ("three-quarter", (0.8, -1, 0.32), "front"),
                                        ("rear", (0, 1, 0.10), "back")):
            labs = labels_for(row_insts, facing)
            vc.set_render_visible(objs + plinths + labs)
            lo, hi = vc.objs_bounds(objs + plinths + labs)
            written.append(vc.render_ortho(out / f"lineup-row{r + 1}-{view}.png", lo, hi, direction,
                                           resolution=(2600, 1000), samples=24, threads=threads, margin=1.04))
            for lb in labs:
                bpy.data.objects.remove(lb)
        for pl in plinths:
            bpy.data.objects.remove(pl)
    return written


def extra_renders(insts, lib, out_dir, threads):
    out = Path(out_dir)
    written = []
    by_id = {i.id: i for i in insts}
    # head sheets (linked duplicates of every Head-part object on a grid)
    for sheet, chunk in enumerate([insts[k:k + 9] for k in range(0, len(insts), 9)]):
        dups, labs = [], []
        col = bpy.data.collections.new("HEADSHEET")
        bpy.context.scene.collection.children.link(col)
        for k, inst in enumerate(chunk):
            gx, gz = (k % 3 - 1) * 0.8, -(k // 3) * 0.78
            delta = Vector((gx, 30.0, gz + 2.0)) - inst.head_world_bl()
            for obj, m in inst.objs:
                if m.part == "Head":
                    d = obj.copy()
                    d.matrix_world = Matrix.Translation(delta) @ obj.matrix_world
                    col.objects.link(d)
                    dups.append(d)
            labs.append(vc.make_label(f"{inst.index + 1:02d} {inst.recipe['id']}",
                                      (gx, 30.0, gz + 2.0 - 0.45), size=0.055))
        for view, dirn in (("front", (0, -1, 0.05)), ("three-quarter", (0.7, -1, 0.25))):
            vc.set_render_visible(dups + labs)
            lo, hi = vc.objs_bounds(dups + labs)
            written.append(vc.render_ortho(out / f"heads-sheet{sheet + 1}-{view}.png", lo, hi, dirn,
                                           resolution=(1800, 1800), samples=32, threads=threads, margin=1.04))
        for o in dups + labs:
            bpy.data.objects.remove(o)
    # injury close-ups
    legs = {"LowerTorso", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"}
    cases = [("peg-leg-left", "peg_raider", legs, ("front", "side")),
             ("peg-leg-right", "scavenger_junk", legs, ("front", "side")),
             ("hook-hand-right", "hook_raider", {"RightUpperArm", "RightLowerArm", "RightHand"}, ("front", "three")),
             ("hook-hand-left", "fat_butcher", {"LeftUpperArm", "LeftLowerArm", "LeftHand"}, ("front", "three")),
             ("eyepatch-broken-tusk", "veteran_oneeye", {"Head"}, ("front", "three")),
             ("broken-nose", "peg_raider", {"Head"}, ("front", "three")),
             ("missing-ear", "scavenger_junk", {"Head"}, ("front", "side-left")),
             ("scars-paint-berserker", "lean_berserker", {"Head"}, ("front", "three")),
             ("scar-goatee-hook-raider", "hook_raider", {"Head"}, ("front", "three"))]
    dirs = {"front": (0, -1, 0.06), "side": (1, 0, 0.06), "three": (0.8, -1, 0.25), "side-left": (1, -0.15, 0.08)}
    for name, vid, parts, views in cases:
        objs = [o for o, m in by_id[vid].objs if m.part in parts]
        vc.set_render_visible(objs)
        lo, hi = vc.objs_bounds(objs)
        for v in views:
            written.append(vc.render_ortho(out / f"injury-{name}-{v}.png", lo, hi, dirs[v], resolution=(1000, 1000),
                                           samples=32, threads=threads, margin=1.12))
    # bent poses (scaled rig attachments)
    bcol = bpy.data.collections.new("BENT POSES")
    bpy.context.scene.collection.children.link(bcol)
    for k, vid in enumerate(("fat_butcher", "lean_berserker", "iron_guard", "peg_raider", "hooded_scout", "elder_orc", "warrior_woman", "shaman_hunch")):
        inst = by_id[vid]
        b = vc.instantiate(vid, inst.mods, RIG, inst.scales, Vector((0, 40.0 + 4 * k, 0)), bcol, prefix="BENT",
                           pose=vc.BENT_POSE, overrides=skin_overrides(inst.recipe))
        for obj, m in b.objs:
            if m.kind == "body" and m.part in inst.skin_cover:
                t = inst.recipe["skin"]
                vc.apply_overrides(obj, {f"OrcV_Skin_{t}": inst.skin_cover[m.part], f"OrcV_SkinDark_{t}": inst.skin_cover[m.part]})
        objs = [o for o, _m in b.objs]
        vc.set_render_visible(objs)
        lo, hi = vc.objs_bounds(objs)
        for v, d in (("front", (0, -1, 0.08)), ("three-quarter", (0.8, -1, 0.3)), ("side", (1, 0, 0.08)),
                     ("rear", (0, 1, 0.08))):
            written.append(vc.render_ortho(out / f"bent-{vid}-{v}.png", lo, hi, d, resolution=(900, 900),
                                           samples=24, threads=threads, margin=1.1))
    return written


# =========================================================================== main
def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="orc_variants.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None, help="preview directory (ignored by git)")
    p.add_argument("--only", default=None, help="comma separated recipe ids (debug)")
    p.add_argument("--no-render", action="store_true")
    p.add_argument("--strict", action="store_true", help="treat known layering findings as errors")
    p.add_argument("--rows", default=None, help="comma separated line-up rows to render (debug)")
    p.add_argument("--threads", type=int, default=4)
    return p.parse_args(argv)


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    recipes = RECIPES if not args.only else [r for r in RECIPES if r["id"] in args.only.split(",")]
    errs = validate_recipes(RECIPES)
    if errs:
        raise SystemExit("recipe validation failed:\n" + "\n".join(errs))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    fits = build_fits()
    lib = Library(fits)
    for rc in recipes:
        resolve(rc, lib)
    create_library_objects(lib)
    errors = module_qa(lib)
    balls, ball_errors, ball_warnings = joint_ball_qa(lib)
    errors += ball_errors
    insts, e2 = assemble_all(lib, recipes)
    errors += e2
    poke, e3 = variant_poke_qa(insts)
    errors += e3
    layer, e4 = layer_qa(insts)
    errors += e4
    shape_errs, shape_rows = module_shape_qa(lib)
    errors += shape_errs
    errors += tone_selftest(insts)
    paths = cc.qa_paths()
    if paths:
        errors.append(f"absolute paths stored: {paths}")
    qa = {"moduleErrors": [e for e in errors if "poke" not in e], "pokeCheck": poke, "layerQa": layer,
          "pokeToleranceStuds": vc.POKE_TOL,
          "pokeCheckNote": "body vertices inside a shell region (height margin 0.1 stud at open rims, arcs +-4 deg, "
                           "region mask honoured, ear islands exempt) must be inside the outer shell surface within "
                           "the tolerance, tested in body-type scaled space; part ends and masked openings are exempt",
          "jointBalls": balls, "jointBallWarnings": ball_warnings,
          "jointBallNote": "orc_body.check_joint_balls on the unscaled rig for sculpted torsos, peg lower legs and "
                           "hands (wrist half ball added for hands, base hand listed for comparison)",
          "triangleTotals": {i.id: i.tris for i in insts}}
    # report
    for mid in sorted(lib.modules):
        m = lib.modules[mid]
        if m.kind != "body":
            print(f"MOD {mid:44s} {m.kind:9s} tris={m.geo.tris():5d} mats={len(m.geo.material_names())}")
    for i in insts:
        print(f"VAR {i.id:18s} {i.recipe['bodyType']:7s} tris={i.tris:6d} height={height_studs(i)}")
    for w in ball_warnings:
        print("WARN", w)
    for e in errors:
        print("ERROR", e)
    cats = {}
    for e in errors:
        key = next((k for k in ("poke through", "verified zero", "visible", "eye", "skin", "sliver", "detached", "tri ", "joint ball") if k in e), "other")
        cats[key] = cats.get(key, 0) + 1
    print("ERROR-CATEGORIES", cats)
    import re
    base = set((HERE / "orc_variants_baseline.txt").read_text(encoding="utf-8").splitlines())
    norm = lambda e: re.sub(r"[0-9]+(\.[0-9]+)?", "#", re.sub(r"@[a-z]+~[0-9a-f]+", "", e))  # noqa: E731
    soft = [e for e in errors if norm(e) in base and " eye " not in e]  # only the accepted baseline; new findings and every eye failure stay errors
    errors = [e for e in errors if e not in soft]
    if args.strict and soft:
        errors += soft
        soft = []
    for e in soft:
        print("KNOWN-FINDING", e)
    qa["knownFindings"] = soft
    qa["knownFindingsNote"] = "layering findings the fit pass could not clear; named warnings, listed in docs/CHARACTER-VARIANTS.md; --strict makes them errors"
    if errors:
        raise SystemExit(f"QA failed: {len(errors)} errors")
    spec = build_spec(lib, fits, recipes, insts, qa, args)
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    spec_path = Path(args.specs) / f"{KIT_ID}.json"
    vc.write_json(spec_path, spec)
    print(f"SPEC {spec_path}")
    if args.render and not args.no_render:
        rows = None if args.rows is None else {int(x) - 1 for x in args.rows.split(",")}
        render_dir = str(Path(args.render).resolve())
        for f in render_all(insts, lib, render_dir, args.threads, rows):
            print("RENDER", f)
        if rows is None:
            for f in extra_renders(insts, lib, render_dir, args.threads):
                print("RENDER", f)


if __name__ == "__main__":
    main()
