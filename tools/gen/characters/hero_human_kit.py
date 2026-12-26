"""HUMAN hero kits (male "human_m", female "human_f") for heroes.py: the player picks face, hair, beard (men), skin tone,
headgear, torso outfit, shins and footwear separately.

Loaded only by heroes.activate_race("human_m" / "human_f"). Body: the adult base bodies (the meshes of human_body.py and,
for women, of human_people.py), with their rig pivots and body-type scales; clothing colour is painted on torso, upper arms
and legs, as the elf row does, forearms and neck stay skin. Heads: the shared "man" / "woman" head of human_people.py with
grooves cut INTO the skin (grooves.py; never raised strips, never hb.weather). Hair and beards: the builders of
human_people.py. Hands: hands.py with a human preset defined here. Proportion rows, hands preset, kit groups and the
"a hat replaces the hair" rule are registered at run time in this process only.

Draft generator output, not production art; unverified in Studio.
"""
import math
import os
import sys
from functools import partial
from pathlib import Path

import bpy
from mathutils import Vector

import chars_common as cc
import fur
import grooves
import hands
import hero_body as hbd
import human_base as hbase
import human_body as hb
import human_people as hp
import orc_body as ob
import orc_variants as ov
import variant_common as vc
import variant_qa as vc_qa
from variant_common import ellipsoid

M = ov.M
H = None  # heroes.py helpers, handed over by register()
HAIR, BROW, IRIS, LIP, EYE = "HumanH_Hair", "HumanH_Brow", "HumanH_Iris", "HumanH_Lip", "HumanH_EyeWhite"
# "OrcV_Cloth_" prefix: the kit skin check reads it as cloth, not skin
SHIRT, TROUSERS = "OrcV_Cloth_HumanShirt", "OrcV_Cloth_HumanTrousers"
# the underwear base (a torso none / legs none body): undershirt or top, underpants or briefs; colours of human_base.py
UNDERSHIRT, UNDERPANTS = "OrcV_Cloth_HumanUndershirt", "OrcV_Cloth_HumanUnderpants"
MAX_HEAD_TRIS = hb.MAX_WEATHERED_HEAD_TRIS  # the grooves are the folds of an aged face: the project's limit for such a head
GROOVE_QA = {}

PALETTE = {
    HAIR: ((76, 50, 32), 0.0, 0.8), BROW: ((58, 40, 28), 0.0, 0.8), IRIS: ((62, 48, 36), 0.0, 0.35),
    LIP: ((160, 98, 86), 0.0, 0.55), EYE: ((214, 206, 194), 0.0, 0.35),
    SHIRT: ((150, 136, 108), 0.0, 0.9), TROUSERS: ((76, 62, 48), 0.0, 0.9),
    UNDERSHIRT: ((188, 182, 168), 0.0, 0.9), UNDERPANTS: ((98, 100, 104), 0.0, 0.9),
}
# muted medieval wood, leather and wool: earth, rust, slate and ochre, no leaf greens (those belong to the elves)
COLOURS = {
    "HairBlack": (32, 26, 23), "HairBrown": (78, 50, 30), "HairChestnut": (108, 58, 34), "HairAsh": (126, 104, 78),
    "HairBlond": (172, 136, 80), "HairRed": (138, 66, 32), "HairGrey": (132, 128, 122),
    "Linen": (158, 144, 116), "Undyed": (128, 116, 94), "Rust": (128, 62, 40), "Madder": (112, 44, 40),
    "Slate": (68, 78, 92), "Woad": (58, 74, 100), "Ochre": (158, 116, 54), "Bark": (78, 58, 42), "Charcoal": (58, 54, 52),
    "Plum": (92, 60, 70), "Wool": (108, 96, 82), "Oak": (116, 82, 50), "Hide": (142, 108, 74), "Tanned": (92, 60, 38),
    "DarkHide": (60, 42, 30), "Steel": (122, 126, 134), "BlackSteel": (66, 68, 76), "Bronze": (156, 112, 58),
}
_METAL = {"Steel", "BlackSteel", "Bronze"}
TONES = {f"human_{n}": (rgb, tuple(round(c * 0.80) for c in rgb)) for n, rgb in hb.SKIN_TONES.items()}


def _c(name):
    return f"HumanH_{name}"


for _n, _rgb in COLOURS.items():
    PALETTE[_c(_n)] = (_rgb, 0.5, 0.45) if _n in _METAL else (_rgb, 0.0, 0.8 if _n.startswith("Hair") else 0.85)


# --------------------------------------------------------------------------- hands (hands.py has no human row)
HUMAN_HANDS = dict(
    hands.DWARF, race="human", label="MENSCH", prefix="Human_Hand_", source="assets/source/eldoria-human-hands-v1.blend",
    collection="Eldoria | Human Hands v1", skin_mat=ob.SKIN, skin_tris=1200, collar=hands.HUMAN_ARM_END, palm_root=0.072,
    finger_radii=[0.045, 0.048, 0.045, 0.039], finger_gap=0.020, finger_length=0.46, joint_bulge=(0.10, 0.09, 0.07),
    taper=0.88, thumb_radius=0.052, voxel=0.008, wrist_ball_r=0.08, gates={"lengthOverWidth": (0.80, 1.30), "indexOverPalm": (0.90, 1.30)},
    # carpal end about 0.008 inside the widened forearm end (FOREARM_END times bodyScale), heel and saddle for it
    wrist_end=(0.142, 0.157), heel_gap=0.02, heel_round=0.04, heel_depth=0.6, heel_tau=20.0, saddle=0.0, flare=1.15, heel_end=0.8, heel_x=0.0,
    clamp_fade=0.1, clamp_c=0.3,
    cmc=dict(hands.DWARF["cmc"], grip=(0.04, -0.02, 0.9)))
HANDS = {
    "m": HUMAN_HANDS,
    "f": dict(HUMAN_HANDS, collar=(0.086, 0.100), palm_root=0.064, finger_radii=[0.039, 0.042, 0.039, 0.034],
              finger_gap=0.017, finger_length=0.445, thumb_radius=0.045, thumb_segments=(0.16, 0.125, 0.105), wrist_ball_r=0.07,
              wrist_end=(0.122, 0.137), clamp_fade=0.12,
              cmc=dict(hands.DWARF["cmc"], grip=(0.04, 0.0, 0.9))),
}


# --------------------------------------------------------------------------- body: the base-body meshes
_BALLS = {  # radii of the base body's own joint check (human_body.JOINT_BALLS)
    "UpperArm": [("Shoulder", 0.15, "full"), ("Elbow", 0.15, "full")], "LowerArm": [("Elbow", 0.15, "full")],
    "UpperLeg": [("Hip", 0.19, "full"), ("Knee", 0.18, "full")], "LowerLeg": [("Knee", 0.18, "full")],
    "UpperTorso": [("Waist", 0.20, "half+Y"), ("Neck", 0.20, "half-Y"), ("Shoulder", 0.15, "half+X")],
    "LowerTorso": [("Hip", 0.19, "half+Y"), ("Waist", 0.20, "half-Y")], "Head": [("Neck", 0.20, "half+Y")],
}
# measured on the base meshes (regression pins, not design targets)
MEASURED = {
    "m": {"collar": ("LowerArm", -0.50, -0.40, 0.0, 0.0), "waistTarget": (1.37, 0.783), "neckMin": 0.0, "footBox": (0.481, 0.823)},
    "f": {"collar": ("LowerArm", -0.50, -0.40, 0.0, 0.0), "waistTarget": (1.574, 0.827), "neckMin": 0.0, "footBox": (0.481, 0.823)},
}
SCALES = {"m": "reference", "f": "female"}


def _scale_table(sex):
    table = hb.BODY_TYPES[hp.table(SCALES[sex])]
    return {gen: tuple(table[gen if gen in table else f"Left{gen}"]) for gen in
            ("Head", "UpperTorso", "LowerTorso", "UpperArm", "LowerArm", "UpperLeg", "LowerLeg", "Foot")}


# Final full wrist width (studs): 0.30 man, 0.26 woman (the base forearm ends at 0.20 / 0.16, far narrower than any
# hand). Half X / Z of the end ring BEFORE bodyScale (female forearm X/Z 0.82); only the hero kit copy is widened.
FOREARM_END = {"m": (0.150, 0.165), "f": (0.158, 0.177)}
FOREARM_END_Y, FOREARM_BOTTOM = -0.532, -0.56


def widen_forearm(g, sex):
    """Add the missing wrist girth to every ring: all of it at the wrist, faded out below the elbow (y 0.02)."""
    end = [v for v in g.verts if abs(v.y - FOREARM_END_Y) < 0.002]
    dx = FOREARM_END[sex][0] - max(abs(v.x) for v in end)
    dz = FOREARM_END[sex][1] - max(abs(v.z) for v in end)
    for i, v in enumerate(g.verts):
        r = math.hypot(v.x, v.z)
        if r < 1e-6:
            continue  # poles
        t = min(1.0, max(0.0, (0.02 - v.y) / 0.52))
        w = t * t * (3.0 - 2.0 * t)
        a = math.atan2(v.z, v.x)
        g.verts[i] = Vector((v.x + dx * w * math.cos(a), v.y, v.z + dz * w * math.sin(a)))


def _raw_body(sex, gen):
    """LEFT or centre mesh of the base body, in the reference part frame (forearm widened towards the wrist)."""
    if gen == "Foot":
        g = hb.build_foot()
    elif sex == "m":
        g = hb.BASE_BUILDERS[gen if gen.endswith("Torso") else f"Left{gen}"][0]()
    elif gen.endswith("Torso"):
        g = hp.build_torso("female", gen)
    else:
        g = hp.build_limb("female", gen, False)
    g = vc.Geo.adopt(g)
    if gen == "LowerArm":
        widen_forearm(g, sex)
    return g


BODY_KIND = {"m": "male", "f": "female"}
_CUT = {}


def _cut_body(sex, gen):
    """The base mesh cut ONCE along the underwear lines of human_base.paint() (waist, neckline and armholes of the torso,
    the leg hems), with a zone per face: 'skin' (outside every line), 'tank' (the undershirt, upper torso only) or
    'pants' (below the waist line / above the leg hem). Every paint variant of a part is this one mesh with other
    materials, so all variants share the same vertices, faces and triangles. Returns (geo, zones), a fresh copy each time."""
    if (sex, gen) not in _CUT:
        g = _raw_body(sex, gen)
        zones = ["skin"] * len(g.faces)
        kind = BODY_KIND[sex]
        if gen.endswith("Torso"):
            waist, tank = hbase.torso_fields(kind, {"host": gen, "centre": Vector()})
            fields = [(waist, "pants")] + ([(tank, "tank")] if gen == "UpperTorso" else [])
        elif gen == "UpperLeg":
            hem = hbase.CUT[kind]["leg_hem"]
            fields = [(lambda v, hem=hem: v.y - hem, "pants")]
        else:
            fields = []
        mats = [f"{m}|skin" for m in g.mats]
        for field, name in fields:
            g.verts, g.faces, mats, g.islands, inside = hbase.cut_faces(g.verts, g.faces, mats, g.islands, field)
            if name == "pants":  # above the waist line / hem is what the line leaves free; below it, or above the hem, is pants
                mats = [m if up == (gen != "UpperLeg") else m.rsplit("|", 1)[0] + "|pants" for m, up in zip(mats, inside)]
            else:
                mats = [m.rsplit("|", 1)[0] + "|tank" if up and m.endswith("|skin") else m for m, up in zip(mats, inside)]
        g.mats, zones = [m.rsplit("|", 1)[0] for m in mats], [m.rsplit("|", 1)[1] for m in mats]
        _CUT[(sex, gen)] = (g, zones)
    g, zones = _CUT[(sex, gen)]
    out = vc.Geo()
    out.verts, out.faces, out.mats, out.islands = [Vector(v) for v in g.verts], [list(f) for f in g.faces], list(g.mats), list(g.islands)
    return out, list(zones)


def body_geo(sex, gen, shirt=False, trousers=False):
    """LEFT or centre mesh of the base body, in the reference part frame, with paint only: the default is skin plus
    underwear (undershirt and underpants: men undershirt and shorts, women top and briefs). shirt = a torso set is worn, so
    the shirt colour covers upper torso and upper arms; trousers = a legs pick is worn, so the trouser colour covers
    the lower torso and legs. Nothing but materials changes between the variants."""
    g, zones = _cut_body(sex, gen)
    for k, (f, mat, zone) in enumerate(zip(g.faces, g.mats, zones)):
        if mat == hb.NAIL:
            g.mats[k] = ob.NAIL
        elif mat not in (hb.SKIN, hb.LINEN):
            continue
        elif gen == "UpperTorso":
            y = sum(g.verts[i].y for i in f) / len(f)
            neck = y > 0.70
            if zone == "pants":
                g.mats[k] = SHIRT if shirt else TROUSERS if trousers else UNDERPANTS
            elif shirt:
                g.mats[k] = ob.SKIN if neck else SHIRT
            else:
                g.mats[k] = UNDERSHIRT if zone == "tank" else ob.SKIN
        elif gen == "LowerTorso":
            if zone == "pants":
                g.mats[k] = TROUSERS if trousers else UNDERPANTS
            else:  # the band above the waist line, under the hem of the shirt
                g.mats[k] = TROUSERS if trousers and shirt else SHIRT if shirt else UNDERSHIRT
        elif gen == "UpperArm":
            g.mats[k] = SHIRT if shirt else ob.SKIN
        elif gen in ("UpperLeg", "LowerLeg"):
            g.mats[k] = TROUSERS if trousers else UNDERPANTS if zone == "pants" else ob.SKIN
        else:
            g.mats[k] = ob.SKIN
    return g


# paint variants of a part: (style suffix, shirt, trousers); "" is the underwear base. All share one mesh topology
BODY_VARIANTS = {
    "UpperTorso": [("", 0, 0), ("+shirt", 1, 0), ("+trousers", 0, 1), ("+shirt+trousers", 1, 1)],
    "LowerTorso": [("", 0, 0), ("+shirt", 1, 0), ("+trousers", 0, 1), ("+shirt+trousers", 1, 1)],
    "UpperArm": [("", 0, 0), ("+shirt", 1, 0)],
    "UpperLeg": [("", 0, 0), ("+trousers", 0, 1)],
    "LowerLeg": [("", 0, 0), ("+trousers", 0, 1)],
}


def body_styles(key):
    """{part: {style: (shirt, trousers)}} of one race key; the first style of every part is the underwear base."""
    base = hbd.style_name(key)
    return {gen: {f"{base}{suffix}": (s, t) for suffix, s, t in rows} for gen, rows in BODY_VARIANTS.items()}


def body_for_picks(key, picks):
    """{part: style} of the paint variants a pick set selects: a torso set puts on the shirt, any legs pick the trousers."""
    shirt, trousers = picks.get("torso") is not None, picks.get("legs") is not None
    out = {}
    for gen, styles in body_styles(key).items():
        out[gen] = next(st for st, (s, t) in styles.items()
                        if (s == shirt or gen in ("UpperLeg", "LowerLeg")) and (t == trousers or gen == "UpperArm"))
    return out


def register_proportions(key, sex):
    row = {"skin": ob.SKIN, "dark": ob.DARK, "nail": ob.NAIL, "pivots": dict(hb._LEFT_OFFSETS_FLAT), "balls": _BALLS,
           "targets": [], "ballsAtScale": False, "bodyScale": _scale_table(sex), **MEASURED[sex],
           # arm end for the wrist gate (heroes.wrist_fit_qa), before bodyScale
           "lowerArm": {"rows": [(FOREARM_END_Y,)], "bottom": FOREARM_BOTTOM}}
    hbd.PROPORTIONS[key] = row
    for gen, fn in list(hbd.BUILDERS.items()):
        hbd.BUILDERS[gen] = lambda race, gen=gen, fn=fn: body_geo(sex, gen) if race == key else fn(race)
    return row


hb._LEFT_OFFSETS_FLAT = {(p, n): o for p, atts in hb._LEFT_OFFSETS.items() for n, o in atts.items()}


# --------------------------------------------------------------------------- faces
def _lines(*paths):
    return [list(p) for p in paths]


def _mirror(*paths):
    return [p for path in paths for p in (list(path), [(-x, y) for x, y in path])]


def _cut(lines, width, depth, floor=None):
    return [grooves.Groove(p, width, depth, 5) for p in lines], floor or ob.DARK


FOREHEAD = _lines([(-0.17, 0.395), (0.0, 0.405), (0.17, 0.395)], [(-0.13, 0.335), (0.0, 0.340), (0.13, 0.335)])
CROW = _mirror([(0.325, 0.115), (0.375, 0.130)], [(0.325, 0.075), (0.370, 0.060)])
NASOLABIAL = _mirror([(0.115, -0.085), (0.160, -0.145), (0.180, -0.215)])
# (widths, depths) stay above grooves.MIN_RECESS; a scar is a wider and deeper cut than a fold
FACES = {
    "m": {
        "plain": ("clear skin", []),
        "weathered": ("weathered: folds on the forehead, at the eyes and beside the mouth",
                      [(FOREHEAD + CROW + NASOLABIAL, 0.018, 0.016)]),
        "scarred": ("an old cut from the forehead towards the left brow and one across the left cheek",
                    [(_lines([(-0.165, 0.455), (-0.205, 0.375), (-0.235, 0.285)], [(-0.345, -0.005), (-0.300, -0.085), (-0.235, -0.145)]),
                      0.040, 0.028), (NASOLABIAL, 0.018, 0.016)]),
        "veteran": ("broken nose, three cuts on the right cheek, deep folds",
                    [(_lines(*[[(x, -0.03), (x - 0.030, -0.095), (x - 0.065, -0.155)] for x in (0.245, 0.300, 0.355)]), 0.030, 0.022),
                     (FOREHEAD, 0.020, 0.018)]),
    },
    "f": {
        "plain": ("clear skin", []),
        "weathered": ("weathered: fine folds on the forehead and at the eyes", [(FOREHEAD + CROW, 0.015, 0.012)]),
        "scarred": ("an old cut across the left cheek", [
            (_lines([(-0.335, 0.005), (-0.285, -0.075), (-0.215, -0.140)]), 0.034, 0.024)]),
        "browcut": ("a cut above the right brow and one on the chin side of the right cheek", [
            (_lines([(0.150, 0.445), (0.195, 0.370), (0.225, 0.285)], [(0.305, -0.080), (0.250, -0.165)]), 0.032, 0.022)]),
    },
}
HEAD_KIND = {"m": "man", "f": "woman"}


def build_face(sex, key):
    """The shared head of human_people.py with slot materials, tagged ears and the grooves of this face cut into the skull."""
    g = hp.build_head(HEAD_KIND[sex])
    if key == "veteran":  # broken nose: the nose islands are bent sideways, nothing is added on top
        for isl in g.islands[1:]:
            idx, c = hp._centroid(g, isl)
            if abs(c.x) < 0.06 and -0.12 < c.y < 0.16 and c.z < -0.40 and g.mats[isl[0]] == hb.SKIN:
                for i in idx:
                    v = g.verts[i]
                    g.verts[i] = Vector((v.x + 0.040 * hb.g2(v.y - 0.04, 0.07) - 0.022 * hb.g2(v.y + 0.05, 0.05), v.y, v.z))
    brow = {i for isl in g.islands[1:] for i in range(*isl) if g.mats[isl[0]] == hb.HAIR and hp._centroid(g, isl)[1].y > 0.17}
    remap = {hb.SKIN: ob.SKIN, hb.WHITE: ob.EYE, hp.IRIS: IRIS, hb.LIP: LIP, hp.ROSE: LIP, hb.MOUTH: ob.DARK}
    g.mats = [(BROW if k in brow else IRIS) if m == hb.HAIR else remap.get(m, m) for k, m in enumerate(g.mats)]
    out = vc.Geo.adopt(g)
    reports = []
    for lines, width, depth in FACES[sex][key][1]:
        cuts, floor = _cut(lines, width, depth)
        reports.append(grooves.carve(out, cuts, ob.SKIN, floor, island=0))
    GROOVE_QA[f"{sex}_{key}"] = reports
    ears = set()  # after the cuts, which renumber the vertices
    for f0, f1 in out.islands:
        idx = {i for f in out.faces[f0:f1] for i in f}
        c = sum((out.verts[i] for i in idx), Vector()) / len(idx)
        if abs(c.x) > 0.40 and -0.10 < c.y < 0.20:
            ears |= idx
    out.tags["ear"] = ears
    return out


def face_style(sex, key):
    return f"human_{sex}_{key}"


# --------------------------------------------------------------------------- hair, beards, headgear
def _region(y0, y1, arc=(0, 360), cap=False):
    return {"y0": y0, "y1": y1, "arc": list(arc), "cx": 0.0, "cz": 0.0, "capTop": cap, "capBottom": False, "mask": None}


def _from_people(c, fn, region=None):
    """A builder of human_people.py (writes into orc_body.Geo) with the kit's recolourable slots."""
    g = ob.Geo()
    fn(g)
    geo = vc.Geo.adopt(g)
    geo.mats = [{hb.HAIR: HAIR, hb.LEATHER: M("LeatherDark")}[m] for m in geo.mats]
    c.geo.merge(geo)
    if region:
        c.regions.append(region)


CROWN = _region(0.44, 0.59, cap=True)  # what a hair style must cover: the crown above the hairline
HAIRS = {
    "m": {"crop": "short cropped hair", "side-part": "side parting", "swept": "swept back to the neck",
          "shoulder": "shoulder-length hair"},
    "f": {"braids": "two long plaits", "bun": "knot at the neck with loose strands", "ponytail": "high tail",
          "wavy": "long wavy hair"},
}
HAIR_PIECES = {"m": {}, "f": {"braids": 5, "bun": 4, "ponytail": 4}}  # tail ties and braid ends sit a little apart
BEARDS = {"boxed": "short boxed beard", "full": "full beard", "long": "long beard", "goatee": "goatee"}


def _under_hair(c):
    """What shows below a hat: a light band round the neck (the under-hat idea of human_people.py with fewer columns,
    to keep the hat inside the shell budget). No tail for women: a loose one floated below the band."""
    n, rows, outer, inner = 17, 5, [], []
    for i in range(n):
        phi = 78 + 204 * i / (n - 1)
        a = phi if phi <= 180 else 360 - phi
        y0, y1 = hp.interp(hp.NAPE, a), hp.interp([(70, 0.24), (80, 0.31), (180, 0.31)], a)
        ys = [y0 + (y1 - y0) * j / (rows - 1) for j in range(rows)]
        outer.append([hp.skull_pt(y, phi, 0.014 if j in (0, rows - 1) else 0.046) for j, y in enumerate(ys)])
        inner.append([hp.skull_pt(y, phi, 0.003) for y in ys])
    g = ob.Geo()
    hp.shell(g, outer, inner, HAIR, closed=False)
    c.geo.merge(vc.Geo.adopt(g))


def _dome(c, mat, band_top, top, segs=32):
    """Crown of a hat that starts INSIDE the band built before it: per azimuth its lower rings are pulled in from the
    measured band surface, so no dome triangle can pass through the band. Returns the profile point (azimuth, angle)."""
    band = vc.Surface(c.geo)
    y0 = band_top - 0.01
    radius = [band.radius(band_top - 0.02, 360 * k / segs) - 0.02 for k in range(segs)]
    low = [band.radius(band_top - 0.06, 360 * k / segs) - 0.035 for k in range(segs)]

    def point(a, t, r=None):
        r = radius[round(a * segs / 360) % segs] if r is None else r
        t = math.radians(t)
        return vc.pol(y0 + (top - y0) * math.sin(t), a, r * math.cos(t))

    rings = [[vc.pol(band_top - 0.06, 360 * k / segs, low[k]) for k in range(segs)]]
    rings += [[point(360 * k / segs, t) for k in range(segs)] for t in (0, 20, 40, 58, 74)]
    verts = [v for ring in rings for v in ring] + [Vector((0, band_top - 0.06, 0)), Vector((0, top, 0))]
    a, b = len(verts) - 2, len(verts) - 1
    faces = []
    for k in range(segs):
        n = (k + 1) % segs
        faces.append([a, n, k])
        faces += [[j * segs + k, j * segs + n, (j + 1) * segs + n, (j + 1) * segs + k] for j in range(len(rings) - 1)]
        faces.append([(len(rings) - 1) * segs + k, (len(rings) - 1) * segs + n, b])
    if vc.signed_volume(verts, faces) < 0:
        faces = [f[::-1] for f in faces]
    c.geo.add(verts, faces, mat)
    return point


def _brim(c, mat, y, inner, outer, drop, segs=18):
    """Flat ring round the head (a hat brim), closed."""
    rings = []
    for k in range(segs):
        a = 2 * math.pi * k / segs
        d = Vector((math.sin(a), 0.0, -math.cos(a)))
        i = Vector((d.x * inner[0], 0, d.z * inner[1])) + Vector((0, y, 0.02))
        o = Vector((d.x * outer[0], 0, d.z * outer[1])) + Vector((0, y - drop, 0.02))
        rings.append([i + Vector((0, -0.02, 0)), o + Vector((0, -0.02, 0)), o + Vector((0, 0.025, 0)), i + Vector((0, 0.045, 0))])
    verts = [v for ring in rings for v in ring]  # a torus: no end caps, so no needle fan at the seam
    faces = [[k * 4 + i, k * 4 + (i + 1) % 4, (k + 1) % segs * 4 + (i + 1) % 4, (k + 1) % segs * 4 + i]
             for k in range(segs) for i in range(4)]
    if vc.signed_volume(verts, faces) < 0:
        faces = [f[::-1] for f in faces]
    c.geo.add(verts, faces, mat)


def hat_hood(c, sex):
    """Soft wool hood as one shell: rounded over the crown, open at the face, gathered under the ears, rolled edge."""
    W, D = M("Cloth_Dark"), M("LeatherDark")
    # per row: height, half width, depth in front, depth behind, half opening at the face (degrees from the front)
    rows = [(-0.54, 0.58, 0.56, 0.60, 58), (-0.38, 0.50, 0.53, 0.50, 52), (-0.16, 0.56, 0.58, 0.55, 50),
            (0.08, 0.61, 0.63, 0.62, 49), (0.28, 0.61, 0.65, 0.68, 47), (0.44, 0.55, 0.62, 0.70, 40),
            (0.53, 0.45, 0.54, 0.62, 26), (0.595, 0.31, 0.41, 0.49, 12), (0.62, 0.16, 0.20, 0.30, 6)]
    n = 19

    def pt(row, i, shrink):
        y, rx, front, back, a0 = row
        a = math.radians(a0 + (360 - 2 * a0) * i / (n - 1))
        rz = front if math.cos(a) >= 0 else back  # a soft point behind the crown
        return Vector((max(rx - shrink, 0.006) * math.sin(a), y - shrink * (y > 0.55),
                       0.03 - max(rz - shrink, 0.006) * math.cos(a)))

    outer = [[pt(r, i, 0.0) for r in rows] for i in range(n)]
    inner = [[pt(r, i, 0.05) for r in rows] for i in range(n)]
    g = ob.Geo()
    hp.shell(g, outer, inner, W, closed=False)
    c.geo.merge(vc.Geo.adopt(g))
    ellipsoid(c.geo, (0, 0.595, -0.02), (0.20, 0.035, 0.27), W, u=10, v=4)  # closes the crown
    for col in (outer[0], outer[-1]):
        edge = vc.spline([tuple(v) for v in col], per=2)
        vc.tube(c.geo, edge, [0.040] * len(edge), D, segs=6)
    c.regions.append(_region(-0.40, 0.40, (75, 285)))


def hat_cap(c, sex):
    """Felt-and-leather cap with a narrow turned-up brim."""
    L, D = M("Leather"), M("LeatherDark")
    c.wrap_noear(D, 0.255, 0.40, rows=3, cols=16, t=0.095, emb=0.05)
    _dome(c, L, 0.40, 0.69)
    _brim(c, D, 0.30, (0.54, 0.58), (0.66, 0.73), -0.05)
    ellipsoid(c.geo, (0, 0.69, 0.02), (0.07, 0.05, 0.07), D, u=8, v=4)
    _under_hair(c)


def hat_kettle(c, sex):
    """Plain iron kettle helmet with a riveted band and a wide sloping brim."""
    I, D = M("Iron"), M("IronDark")
    c.wrap_noear(D, 0.255, 0.39, rows=3, cols=16, t=0.10, emb=0.05)
    point = _dome(c, I, 0.39, 0.75)
    _brim(c, I, 0.31, (0.54, 0.58), (0.82, 0.88), 0.11, segs=22)
    for k in range(6):
        a = 2 * math.pi * (k + 0.5) / 6
        h = vc.Surface(c.geo).ray((3 * math.sin(a), 0.36, 0.02 - 3 * math.cos(a)), (-math.sin(a), 0, math.cos(a)))
        if h:
            ellipsoid(c.geo, tuple(h[0]), (0.030, 0.030, 0.030), D, u=5, v=3)
    comb = vc.spline([tuple(v) for v in (point(0, 4), point(0, 48), Vector((0, 0.755, 0)), point(180, 48), point(180, 4))], per=3)
    vc.tube(c.geo, comb, [0.030] * len(comb), D, segs=5, up=(1, 0, 0))
    _under_hair(c)


# --------------------------------------------------------------------------- outfits
def _ring_shape(half_x, half_z, y_from, y_to):
    """Skirt ellipse below the hips (clear of the thighs)."""
    def shape(y, a, r):
        ra = math.radians(a)
        ell = 1.0 / math.sqrt((math.sin(ra) / half_x) ** 2 + (math.cos(ra) / half_z) ** 2)
        f = vc.smoothstep(y_from, y_from - 0.22, y)
        return r * (1 - f) + (ell + 0.06 * vc.smoothstep(y_from - 0.2, y_to, y)) * f
    return shape


SKIRT = {"m": (0.90, 0.54), "f": (0.97, 0.60)}


def _skirt(c, sex, mat, trim, y_low, arcs, rows=7, t=0.05, zig=0.0, waist=0.16):
    shape = _ring_shape(*SKIRT[sex], -0.10, y_low)
    c.wrap(mat, -0.20, waist, rows=3, cols=24, t=0.04, emb=0.045)
    for a0, a1, cols in arcs:
        hem = (lambda a, a0=a0, a1=a1, cols=cols: -zig * (round((a - a0) / (a1 - a0) * cols) % 2)) if zig else None
        c.wrap(mat, y_low, 0.02, rows=rows, arc=(a0, a1), cols=cols, t=t, emb=0.04, shape=shape, hem=hem)
        if trim:
            c.wrap(trim, y_low - 0.03, y_low + 0.08, rows=2, arc=(a0, a1), cols=cols, t=t + 0.022, emb=0.05, shape=shape,
                   hem=hem, top=hem, check=False)


BELT_HI_RES = [False]


def _belt(c, mat, buckle, y0=-0.12, y1=0.15, t=0.09):
    c.hi_res = BELT_HI_RES[0]  # the narrow female hips need finer columns (no needle faces on the rims)
    c.wrap(mat, y0, y1, rows=3, cols=52 if c.hi_res else 28, t=t, emb=0.05, dilate=1, t_fn=lambda y, a: t + 0.015 - 0.055 * math.sin(math.radians(a)) ** 2)
    r = c.surf.radius((y0 + y1) / 2, 0)
    if r:
        g = vc.Geo()
        vc.box(g, (0, 0, 0), (0.24, 0.22, 0.09), buckle)
        vc.box(g, (0, 0, -0.04), (0.12, 0.11, 0.05), mat)
        c.geo.merge(g.mapped(lambda v: Vector((v.x, (y0 + y1) / 2 + v.y, v.z - r - t - 0.02))))


def _pouch(c, a, y, mat, flap):
    r = c.surf.radius(y + 0.12, a)
    if not r:
        return
    ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
    g = vc.Geo()
    ellipsoid(g, (0, 0, 0), (0.14, 0.17, 0.09), mat, u=10, v=6, e=2.8)
    vc.box(g, (0, 0.08, -0.015), (0.27, 0.09, 0.18), flap)
    vc.box(g, (0, 0.17, 0.03), (0.07, 0.20, 0.07), flap)
    off = r + 0.13
    c.geo.merge(g.mapped(lambda v: Vector(((v.x * ca) + (-v.z + off) * sa, y + v.y, v.x * sa - (-v.z + off) * ca))))


def _cuff(c, mat, trim, y0, y1, flare=0.04):
    """Forearm piece that widens towards the elbow, open towards the hip."""
    inward = -90.0 * c.outx
    arc = (inward + 35.0, inward + 325.0)
    shape = lambda y, a, r: r + 0.004 + flare * vc.smoothstep(y0, y1, y)  # noqa: E731
    c.wrap(mat, y0, y1, rows=5, cols=14, arc=arc, t=0.04, emb=0.045, shape=shape)
    for y in (y0 - 0.02, y1 - 0.05):
        c.wrap(trim, y, y + 0.07, rows=2, cols=14, arc=arc, t=0.062, emb=0.055, shape=shape, check=False)


def _lacing(c, mat, y0, y1, n=5, w=0.085):
    surf = vc.Surface(c.geo)
    for k in range(n):
        y = y0 + (y1 - y0) * k / n
        for s in (-1, 1):
            vc.strip(c.geo, surf, mat, vc.front_rays([(-w * s, y), (w * s, y + (y1 - y0) / n)], 4), width=0.030, height=0.022, emb=0.03)


def _armhole(c):
    mask = c.regions[-1]["mask"]
    c.regions[-1]["mask"] = lambda y, a: (mask is None or mask(y, a)) and (y < -0.30 or abs(math.cos(math.radians(a))) > 0.5)


def _shoulder_cap(c, mat, rim, y0=0.05, y1=0.50, t=0.055, lift=0.0):
    ox = c.outx
    shape = lambda y, a, r: r + 0.01 + lift * vc.smoothstep(y1, y0, y)  # noqa: E731
    c.wrap(mat, y0, y1, rows=4, cols=14, t=t, emb=0.05, cap_top=True, shape=shape)
    c.wrap(rim, y0 - 0.03, y0 + 0.05, rows=2, cols=14, t=t + 0.025, emb=0.06, shape=shape, check=False)
    for reg in c.regions:
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0


# -- wayfarer: linen tunic, belt and pouch, plain cuffs
def way_tunic(c, sex):
    C, D = M("Cloth_Red"), M("LeatherDark")
    H.curved_wrap(c, C, -0.88, 0.50, rows=8, cols=24, t=0.04, emb=0.045, top=lambda a: -0.34 * math.sin(math.radians(a)) ** 4)
    _armhole(c)
    c.wrap(M("Cloth_Rag"), 0.44, 0.60, rows=2, cols=22, t=0.05, emb=0.05, check=False)
    _lacing(c, D, 0.14, 0.46, 4, 0.075)


def way_skirt(c, sex):
    _skirt(c, sex, M("Cloth_Red"), M("Cloth_Rag"), -0.82 if sex == "m" else -1.02, ((4, 176, 16), (-176, -4, 16)))


def way_belt(c, sex):
    _belt(c, M("Leather"), M("Gold"))
    _pouch(c, 42, -0.16, M("LeatherDark"), M("Leather"))


def way_sleeve(c, sex):
    c.wrap(M("Cloth_Red"), -0.12, 0.44, rows=5, cols=14, t=0.038, emb=0.045, cap_top=True)
    c.wrap(M("Cloth_Rag"), -0.17, -0.07, rows=2, cols=14, t=0.06, emb=0.055, check=False)
    ox = c.outx
    for reg in c.regions:
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0


def way_wristband(c, sex):
    _cuff(c, M("Cloth_Rag"), M("Leather"), -0.48, -0.14, 0.02)


# -- militia: quilted gambeson, padded shoulders, leather bracers, sword belt
def _quilt(base=None, ribs=12, depth=0.022):
    def shape(y, a, r):
        return (base(y, a, r) if base else r) + depth * abs(math.sin(math.radians(a) * ribs / 2))
    return shape


def mil_gambeson(c, sex):
    C, D = M("Cloth_Dark"), M("Leather")
    H.curved_wrap(c, C, -0.89, 0.54, rows=8, cols=36, t=0.055, emb=0.045, shape=_quilt(ribs=18),
                  top=lambda a: -0.30 * math.sin(math.radians(a)) ** 4)
    _armhole(c)
    for y in (-0.62, -0.30, 0.02, 0.30):
        g = vc.Geo()
        vc.tube(g, [(-0.10, 0, 0), (0, 0, -0.012), (0.10, 0, 0)], [0.018, 0.030, 0.018], D, segs=6)
        r = c.surf.radius(y, 0)
        c.geo.merge(g.mapped(lambda v: Vector((v.x, v.y + y, v.z - r - 0.02))))


def mil_collar(c, sex):
    reg = c.wrap(M("Cloth_Dark"), 0.52, 0.76, rows=3, cols=24, t=0.07, emb=0.07, dilate=1, shape=_quilt(ribs=12, depth=0.015))
    reg["mask"] = lambda y, a: abs(math.cos(math.radians(a))) > 0.55
    c.wrap(M("Leather"), 0.73, 0.80, rows=2, cols=24, t=0.10, emb=0.08, dilate=1, check=False)


def mil_shoulder(c, sex):
    _shoulder_cap(c, M("Leather"), M("LeatherDark"), 0.06, 0.50, 0.075, 0.03)
    surf = vc.Surface(c.geo)
    for da in (-40, 0, 40):
        a = 90 * c.outx + da
        d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
        h = surf.ray(vc.pol(0.22, a, 3.0), -d)
        if h:
            ellipsoid(c.geo, tuple(h[0]), (0.040, 0.040, 0.040), M("Iron"), u=6, v=4)


def mil_bracer(c, sex):
    _cuff(c, M("Leather"), M("LeatherDark"), -0.48, 0.14, 0.03)
    surf = vc.Surface(c.geo)
    for da in (-40, 0, 40):
        vc.strip(c.geo, surf, M("Iron"), vc.cyl_rays([(-0.38, 90 * c.outx + da), (0.04, 90 * c.outx + da)], 5),
                 width=0.065, height=0.028, emb=0.03)


def mil_skirt(c, sex):
    _skirt(c, sex, M("Cloth_Dark"), M("Leather"), -0.74, ((5, 85, 7), (95, 175, 7), (-175, -95, 7), (-85, -5, 7)), t=0.065, rows=6)


def mil_belt(c, sex):
    _belt(c, M("LeatherDark"), M("Iron"), -0.10, 0.17, 0.11)
    g = vc.Geo()  # scabbard frog with a knife
    vc.box(g, (0, -0.02, 0), (0.15, 0.20, 0.10), M("Leather"))
    vc.box(g, (0, -0.27, 0), (0.10, 0.34, 0.07), M("LeatherDark"), taper=(1.0, 1.0))
    vc.box(g, (0, 0.14, 0), (0.07, 0.17, 0.07), M("Iron"))
    r = c.surf.radius(0.0, -38) or 0.7
    a = math.radians(-38)
    c.geo.merge(g.mapped(lambda v: Vector((v.x * math.cos(a) + (r + 0.13 - v.z) * math.sin(a), v.y,
                                           v.x * math.sin(a) - (r + 0.13 - v.z) * math.cos(a)))))


# -- trapper: leather jerkin, fur mantle, split coat, rope
def trap_jerkin(c, sex):
    L, D = M("Leather"), M("LeatherDark")
    H.curved_wrap(c, L, -0.88, 0.46, rows=8, cols=24, t=0.05, emb=0.045, top=lambda a: -0.32 * math.sin(math.radians(a)) ** 4)
    _armhole(c)
    H.tapered_plate(c, D, -0.86, 0.30, lambda v: 9.0, rows=6, cols=2, t=0.085, emb=0.02)
    c.regions.pop()
    _lacing(c, M("LeatherTan"), -0.55, 0.25, 5, 0.09)
    H._strap(c, [(0.34, -56), (0.05, -30), (-0.42, 22), (-0.74, 60)], 14, 0.15, 0.085, 0.04, D)


def trap_mantle(c, sex):
    reg = c.wrap(fur.UNDER, 0.42, 0.70, rows=4, cols=18, t=0.09 if sex == "m" else 0.13, emb=0.09, dilate=1, shape=fur.uneven("human_mantle", 0.030))
    reg["mask"] = lambda y, a: abs(math.cos(math.radians(a))) > 0.55
    reg["y1"] = 0.60
    fur.two_tone(c, 0, 0.48)
    fur.pelt(c, "human_mantle", [(fur.ring(0.47), 1.1, 0.28, 0.17, 0.08), (fur.ring(0.56), 1.05, 0.28, 0.17, 0.08),
                                 (fur.ring(0.65), 0.9, 0.24, 0.16, 0.08), (fur.ring(0.71), 0.7, 0.20, 0.15, 0.08)], 1150)


def trap_shoulder(c, sex):
    _shoulder_cap(c, M("LeatherDark"), M("LeatherTan"), -0.02, 0.48, 0.05, 0.0)


def trap_bracer(c, sex):
    _cuff(c, M("LeatherDark"), M("Leather"), -0.48, 0.02, 0.02)
    surf, ox = vc.Surface(c.geo), 90 * c.outx
    for y0, y1 in ((-0.38, -0.23), (-0.23, -0.08)):
        for s in (-1, 1):
            vc.strip(c.geo, surf, M("LeatherTan"), vc.cyl_rays([(y0, ox - 24 * s), (y1, ox + 24 * s)], 4), width=0.040,
                     height=0.028, emb=0.03)


def trap_coat(c, sex):
    _skirt(c, sex, M("Leather"), None, -0.98, ((12, 82, 8), (-82, -12, 8), (108, 252, 16)), zig=0.10,
           waist=0.16 if sex == "m" else 0.11)


def trap_belt(c, sex):
    _belt(c, M("LeatherDark"), M("Bone"), -0.10, 0.14, 0.095 if sex == "m" else 0.114)
    r = c.surf.radius(-0.12, 40) or 0.7
    a = math.radians(40)
    g = vc.Geo()
    for k, (big, z) in enumerate(((0.15, 0.02), (0.125, -0.04), (0.165, -0.01))):
        vc.torus(g, (0.01 * k, -0.02 * k, z), (0.05 * k, 0, 1), big, 0.030, M("LeatherTan"), major=12, minor=5)
    vc.box(g, (0, 0.17, -0.01), (0.07, 0.19, 0.13), M("Leather"))
    c.geo.merge(g.mapped(lambda v: Vector((v.x * math.cos(a) + (r + 0.16 - v.z) * math.sin(a), v.y - 0.20,
                                           v.x * math.sin(a) - (r + 0.16 - v.z) * math.cos(a)))))


# -- craftsman: leather apron over the shirt, rolled sleeves, bare forearms, tool belt
def smith_bib(c, sex):
    L, D = M("Leather"), M("LeatherDark")
    for s in (-1, 1):
        c.strip(D, vc.front_rays([(0.20 * s, 0.22), (0.30 * s, 0.50), (0.36 * s, 0.62)], 6)
                + vc.down_rays([(0.37 * s, -0.20), (0.39 * s, 0.0), (0.37 * s, 0.22)], 5), width=0.11, height=0.045, emb=0.04)
    H.tapered_plate(c, L, -0.88, 0.36, lambda v: 62 - 32 * vc.smoothstep(0.35, 0.95, v), rows=9, cols=12, t=0.06, emb=0.045)
    reg = c.regions[-1]
    H.tapered_plate(c, D, 0.27, 0.39, lambda v: 30.0, rows=2, cols=8, t=0.085, emb=0.03)
    H.tapered_plate(c, D, -0.55, -0.18, lambda v: 19.0, rows=4, cols=6, t=0.095, emb=0.0)
    c.regions[:] = [reg]


def smith_apron(c, sex):
    L, D = M("Leather"), M("LeatherDark")
    shape = _ring_shape(*SKIRT[sex], -0.10 if sex == "m" else -0.16, -1.15)
    c.wrap(D, -0.20, 0.16 if sex == "m" else 0.11, rows=3, cols=24, t=0.04, emb=0.045)
    hem = lambda a: 0.14 * (abs(a) / 60.0) ** 2  # noqa: E731
    c.wrap(L, -1.12, 0.10 if sex == "m" else 0.04, rows=8, arc=(-60, 60), cols=12, t=0.06, emb=0.04, shape=shape, hem=hem)
    c.wrap(D, -1.15, -1.04, rows=2, arc=(-60, 60), cols=12, t=0.082, emb=0.05, shape=shape, hem=hem, top=hem, check=False)


def smith_belt(c, sex):
    _belt(c, M("LeatherDark"), M("Iron"), -0.08, 0.14, 0.085 if sex == "m" else 0.11)
    g = vc.Geo()  # hammer in a loop, head up
    vc.box(g, (0, 0.14, 0), (0.30, 0.14, 0.14), M("Iron"))
    vc.tube(g, [(0, 0.12, 0), (0, -0.12, 0), (0, -0.36, 0)], [0.035, 0.036, 0.044], "OrcV_Wood", segs=6, up=(0, 0, 1))
    vc.box(g, (0, 0.0, -0.01), (0.12, 0.08, 0.14), M("Leather"))
    r = c.surf.radius(-0.02, -48) or 0.7
    a = math.radians(-48)
    c.geo.merge(g.mapped(lambda v: Vector((v.x * math.cos(a) + (r + 0.15 - v.z) * math.sin(a), v.y - 0.06,
                                           v.x * math.sin(a) - (r + 0.15 - v.z) * math.cos(a)))))
    _pouch(c, 44, -0.14, M("Leather"), M("LeatherDark"))


def smith_roll(c, sex):
    """Rolled-up shirt sleeve above the elbow."""
    ox = c.outx
    c.wrap(M("Cloth_Red"), -0.06, 0.44, rows=4, cols=14, t=0.036, emb=0.045, cap_top=True)
    for y0, y1, t in ((-0.20, -0.09, 0.075), (-0.11, -0.01, 0.062)):
        c.wrap(M("Cloth_Rag"), y0, y1, rows=3, cols=14, t=t, emb=0.055, check=False)
    for reg in c.regions:
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0


# -- plate: cuirass with pauldrons and bracers (torso "plate"), thigh plates (legs "plate"), greaves (shins "greaves")
def plate_cuirass(c, sex):
    """heroes.hero_plate with finer rows and columns (smooth top edge) and a keel-free curved breast."""
    I, D = M("Iron"), M("IronDark")
    for arc in ((-72, 72), (108, 252)):
        cols = 10
        H.curved_wrap(c, I, -0.86, 0.14, rows=5, cols=cols, arc=arc, t=0.07, emb=0.05,
                      hem=lambda a: -0.10 * H._cos3(a))
        H.curved_wrap(c, I, -0.18, 0.54, rows=7, cols=cols + 2, arc=arc, t=0.11, emb=0.05, dilate=1,
                      hem=lambda a: -0.20 * H._cos3(a), top=lambda a: -0.34 * H._sin2(a),
                      shape=lambda y, a, r: r + 0.02 * vc.smoothstep(0.5, 0.0, y))
    surf = vc.Surface(c.geo)
    for a, y in ((-70, 0.16), (-70, -0.04), (-70, -0.24), (70, 0.16), (70, -0.04), (70, -0.24)):  # rivets at the open sides
        d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
        h = surf.ray(vc.pol(y, a, 3.0), -d)
        if h:
            p, n = h
            vc.ellipsoid(c.geo, tuple(p + n * 0.005), (0.05, 0.05, 0.05), D, u=6, v=4)


# three lames sized for the human arm (heroes.PAULDRON_LAMES are the reference body's: too wide by 0.14 studs here)
HUMAN_LAMES = ((0.12, 0.46, 0.025, 0.05, 0.015), (-0.08, 0.22, 0.03, 0.06, 0.02), (-0.28, 0.02, 0.04, 0.07, 0.02))


def plate_pauldron(c, sex):
    H.hero_pauldron(c, horn=False, specs=HUMAN_LAMES, cols=14, t=0.055, rim_t=0.085, rivet_r=0.04)


def plate_bracer(c, sex):
    H.hero_bracer(c)


def plate_cuisse(c, sex):
    """Iron thigh plate on the front of the thigh with a leather lining and a small knee wing."""
    H.tapered_plate(c, M("Iron"), -0.34, 0.40, lambda v: 74 - 16 * v, rows=5, cols=8, t=0.04, emb=0.045,
                    shape=lambda y, a, r: 0.03 * math.cos(math.radians(a) * 1.1) ** 2,  # a keel down the front of the thigh
                    bot=lambda u: -0.05 * u * u, lining=M("LeatherDark"))


def plate_greaves(c, sex):
    """heroes.hero_greaves with a plate that is 14 degrees wider at the lower edge: the corner of the boot cuff pokes through the orc proportion."""
    I, D = M("Iron"), M("IronDark")
    H.tapered_plate(c, I, -0.40, 0.38, lambda v: 54 + 16 * vc.smoothstep(0.0, 0.9, v), rows=9, cols=9, t=0.05, emb=H.SHIN_EMB,
                    shape=lambda y, a, r: -0.004 + 0.027 * vc.smoothstep(-0.38, -0.16, y),
                    bot=lambda u: -0.07 * u * u, lining=M("LeatherDark"))
    h = ov.front_hit(c, 0.0, 0.413)
    if h:
        ov.pad(c.geo, h[0], h[1], 0.30, 0.25, 0.05, 0.07, D)
        ov.pad(c.geo, h[0] + h[1] * 0.03, h[1], 0.25, 0.20, 0.11, 0.05, I)


OUTFITS = {
    "wayfarer": ("wool tunic with laced neck, short sleeves, wrist wraps, belt and pouch", [
        ("way_tunic", "UpperTorso", "armour", way_tunic), ("way_sleeves", "UpperArm", "armour", way_sleeve),
        ("way_wraps", "LowerArm", "armour", way_wristband), ("way_skirt", "LowerTorso", "cloth", way_skirt),
        ("way_belt", "LowerTorso", "belt", way_belt)]),
    "militia": ("quilted gambeson with standing collar, leather shoulders, splinted bracers, sword belt", [
        ("mil_gambeson", "UpperTorso", "armour", mil_gambeson), ("mil_collar", "UpperTorso", "cape", mil_collar),
        ("mil_shoulders", "UpperArm", "armour", mil_shoulder), ("mil_bracers", "LowerArm", "armour", mil_bracer),
        ("mil_skirt", "LowerTorso", "cloth", mil_skirt), ("mil_belt", "LowerTorso", "belt", mil_belt)]),
    "trapper": ("leather jerkin with fur mantle, laced bracers, split coat and rope", [
        ("trap_jerkin", "UpperTorso", "armour", trap_jerkin), ("trap_mantle", "UpperTorso", "cape", trap_mantle),
        ("trap_shoulders", "UpperArm", "armour", trap_shoulder), ("trap_bracers", "LowerArm", "armour", trap_bracer),
        ("trap_coat", "LowerTorso", "cloth", trap_coat), ("trap_belt", "LowerTorso", "belt", trap_belt)]),
    "craftsman": ("leather apron, rolled sleeves and bare forearms, tool belt with hammer", [
        ("smith_bib", "UpperTorso", "armour", smith_bib), ("smith_sleeves", "UpperArm", "armour", smith_roll),
        ("smith_apron", "LowerTorso", "cloth", smith_apron), ("smith_belt", "LowerTorso", "belt", smith_belt)]),
    "plate": ("iron cuirass with riveted pauldrons and bracers, over a shirt",
              [("plate_cuirass", "UpperTorso", "armour", plate_cuirass), ("plate_pauldrons", "UpperArm", "armour", plate_pauldron),
               ("plate_bracers", "LowerArm", "armour", plate_bracer)]),
}
_ATTACH = {"cape": "NeckAttachment"}


def leg_wraps(c, sex):
    """Wool leg wraps bound with leather cords, above the boot shaft."""
    W, D = M("Cloth_Rag"), M("LeatherDark")
    c.wrap(W, 0.05, 0.42, rows=6, cols=14, t=0.04, emb=0.045, shape=lambda y, a, r: r + 0.012 * (round((y - 0.05) / 0.074) % 2))
    for y in (0.07, 0.21, 0.34):
        c.wrap(D, y, y + 0.045, rows=2, cols=14, t=0.052, emb=0.05, check=False)


def shin_guards(c, sex):
    """Boiled-leather shin guard over the front of the upper shin, with an iron spine and two straps."""
    L, D = M("Leather"), M("LeatherDark")
    H.tapered_plate(c, L, 0.05, 0.48, lambda v: 52 + 14 * v, rows=6, cols=8, t=0.085, emb=0.045)
    vc.strip(c.geo, vc.Surface(c.geo), M("Iron"), vc.cyl_rays([(0.09, 0), (0.44, 0)], 5), width=0.07, height=0.028, emb=0.03)
    for y in (0.11, 0.36):
        c.wrap(D, y, y + 0.06, rows=2, cols=14, t=0.05, emb=0.05, check=False)


# --------------------------------------------------------------------------- presets (plain data)
_FIX = {"Orc_Body_Eye": EYE, "Orc_Body_Nail": "OrcV_Bone"}
# base material -> colour name: garment cloth, under cloth, rag, leathers, metals, fur; shirt and trousers of the body
_PAL_KEYS = ("OrcV_Cloth_Red", "OrcV_Cloth_Dark", "OrcV_Cloth_Rag", "OrcV_Leather", "OrcV_LeatherDark", "OrcV_LeatherTan",
             "OrcV_Iron", "OrcV_IronDark", "OrcV_Gold", SHIRT, TROUSERS)
_PALS = {
    "earth": ("Rust", "Wool", "Linen", "Tanned", "DarkHide", "Hide", "Steel", "BlackSteel", "Bronze", "Linen", "Bark"),
    "slate": ("Slate", "Charcoal", "Undyed", "Oak", "DarkHide", "Hide", "Steel", "BlackSteel", "Steel", "Linen", "Charcoal"),
    "ochre": ("Ochre", "Bark", "Linen", "Tanned", "DarkHide", "Hide", "BlackSteel", "Steel", "Bronze", "Undyed", "Wool"),
    "madder": ("Madder", "Undyed", "Linen", "Oak", "Tanned", "Hide", "Steel", "BlackSteel", "Bronze", "Linen", "Charcoal"),
    "woad": ("Woad", "Wool", "Undyed", "Tanned", "DarkHide", "Hide", "Steel", "BlackSteel", "Steel", "Undyed", "Bark"),
    "plum": ("Plum", "Charcoal", "Linen", "Oak", "DarkHide", "Hide", "BlackSteel", "Steel", "Bronze", "Linen", "Wool"),
    "undyed": ("Undyed", "Linen", "Wool", "Hide", "Tanned", "Linen", "Steel", "BlackSteel", "Bronze", "Linen", "Tanned"),
    "soot": ("Charcoal", "Bark", "Wool", "DarkHide", "Charcoal", "Tanned", "BlackSteel", "Steel", "Bronze", "Wool", "Charcoal"),
}
_FUR = {"earth": "OrcV_Fur_Tawny", "slate": "OrcV_Fur_Grey", "soot": "OrcV_Fur_Dark"}
# id, name, skin, palette, hair colour, face, hair, beard, headgear, torso, shins, footwear
ROWS = {
    "m": [
        ("wayfarer", "Wayfarer", "medium", "earth", "Brown", "weathered", "side-part", "boxed", None, "wayfarer", "wraps", "hero_boots"),
        ("militiaman", "Militiaman", "fair", "slate", "Blond", "scarred", "crop", "goatee", "kettle", "militia", "guards", "hero_boots"),
        ("trapper", "Trapper", "tan", "ochre", "Black", "veteran", "shoulder", "full", "hood", "trapper", "wraps", "boots"),
        ("smith", "Village Smith", "brown", "soot", "Black", "weathered", "crop", "full", None, "craftsman", None, "hero_boots"),
        ("carter", "Carter", "medium", "madder", "Chestnut", "plain", "swept", None, "cap", "wayfarer", None, "foot_wraps"),
        ("gatewarden", "Gate Warden", "dark", "woad", "Ash", "veteran", "swept", "boxed", "kettle", "militia", "guards", "hero_boots"),
        ("elder", "Old Hunter", "fair", "undyed", "Grey", "weathered", "shoulder", "long", None, "trapper", "wraps", "foot_wraps"),
        ("cooper", "Cooper", "tan", "plum", "Red", "scarred", "side-part", "goatee", "cap", "craftsman", "wraps", "boots"),
        # torso, shins, footwear None = nothing worn (the underwear base); the last entry is the legs pick (default trousers)
        ("underwear", "Bather", "medium", "undyed", "Chestnut", "plain", "swept", "boxed", None, None, None, None, None),
        ("leather", "Leather Scout", "brown", "earth", "Brown", "weathered", "side-part", None, "cap", "trapper", "guards", "boots"),
        ("plate", "Man-at-arms", "fair", "slate", "Ash", "veteran", "crop", "full", "kettle", "plate", "greaves", "hero_boots", "plate"),
    ],
    "f": [
        ("wayfarer", "Wayfarer", "medium", "earth", "Brown", "weathered", "braids", None, None, "wayfarer", "wraps", "hero_boots"),
        ("militia", "Militia Sister", "fair", "slate", "Blond", "scarred", "bun", None, "kettle", "militia", "guards", "hero_boots"),
        ("trapper", "Trapper", "tan", "ochre", "Black", "browcut", "ponytail", None, "hood", "trapper", "wraps", "boots"),
        ("smith", "Village Smith", "brown", "soot", "Black", "weathered", "bun", None, None, "craftsman", None, "hero_boots"),
        ("herbwife", "Herb Wife", "medium", "madder", "Chestnut", "plain", "wavy", None, "cap", "wayfarer", None, "foot_wraps"),
        ("gatewarden", "Gate Warden", "dark", "woad", "Ash", "browcut", "braids", None, "kettle", "militia", "guards", "boots"),
        ("huntress", "Old Huntress", "fair", "undyed", "Grey", "weathered", "wavy", None, None, "trapper", "wraps", "foot_wraps"),
        ("cooper", "Cooper", "tan", "plum", "Red", "scarred", "ponytail", None, "cap", "craftsman", "wraps", "boots"),
        ("underwear", "Bather", "medium", "undyed", "Chestnut", "plain", "wavy", None, None, None, None, None, None),
        ("leather", "Leather Scout", "brown", "earth", "Brown", "weathered", "ponytail", None, "cap", "trapper", "guards", "boots"),
        ("plate", "Woman-at-arms", "fair", "slate", "Ash", "browcut", "braids", None, "kettle", "plate", "greaves", "hero_boots", "plate"),
    ],
}
WEAPONS = (("sword", "SwordHumanArming", False), ("spear", "SpearHuman", True), ("axe", "AxeHumanHatchet", False),
           ("hammer", "HammerHumanFlangedmace", False))


def style_id(sex, name):
    return f"human_{sex}_{name}"


def _colours(pal, hair, sex):
    out = {**_FIX, **{k: _c(v) for k, v in zip(_PAL_KEYS, _PALS[pal])}, HAIR: _c(f"Hair{hair}"), BROW: _c(f"Hair{hair}"),
           "OrcV_Fur_Grey": _FUR.get(pal, "OrcV_Fur_Tawny")}
    return fur.with_shades(out)


def _preset(sex, pid, name, skin, pal, hair_colour, face, hair, beard, headgear, torso, shins, footwear, weapon, legs="trousers"):
    s = partial(style_id, sex)
    picks = {"face": face_style(sex, face), "hair": s(hair), "headgear": s(headgear) if headgear else None, "torso": torso,
             "legs": legs, "shins": s(shins) if shins else None, "footwear": footwear}
    if sex == "m":
        picks["beard"] = s(f"beard_{beard}") if beard else None
    return {"id": pid, "name": name, "role": "hero", "weaponClass": weapon[0], "weaponId": weapon[1], "twoHanded": weapon[2],
            "skin": f"human_{skin}", "recolor": _colours(pal, hair_colour, sex),
            "body": {"Head": face_style(sex, face), "Hand": "hero_grip", "LeftHand": "hero_open"}, "picks": picks}


def presets(sex):
    """The default hero (first: the kit checks build on its picks) and the named presets. A row's last entry is the legs pick
    (trousers unless given); the underwear row wears nothing."""
    hero = ROWS[sex][0]
    out = [_preset(sex, f"human_{sex}_hero_v1", "Human hero", *hero[2:12], WEAPONS[0])]
    for k, (key, name, *rest) in enumerate(ROWS[sex]):
        legs = rest[10] if len(rest) > 10 else "trousers"
        out.append(_preset(sex, f"human_{sex}_{key}_v1", name, *rest[:10], WEAPONS[k % len(WEAPONS)], legs))
    return out


# --------------------------------------------------------------------------- registration
def register(helpers, sex):
    global H
    H = helpers
    cc.PALETTE.update(PALETTE)
    for tone, (skin, dark) in TONES.items():
        ov.TONES[tone] = (skin, dark)
        cc.PALETTE[f"OrcV_Skin_{tone}"] = (skin, 0.0, 0.62)
        cc.PALETTE[f"OrcV_SkinDark_{tone}"] = (dark, 0.0, 0.65)
    fur.register_shades()
    vc.MAX_BODY_PART_TRIS = MAX_HEAD_TRIS
    for gen, styles in body_styles(f"human_{sex}").items():  # paint variants of the body; the base style is registered by heroes.py
        for st, (shirt, trousers) in list(styles.items())[1:]:
            ov.BODY_STYLES[gen][st] = partial(body_geo, sex, gen, bool(shirt), bool(trousers))
            ov.PREFITTED.add((gen, st))
    for key in FACES[sex]:
        ov.BODY_STYLES["Head"][face_style(sex, key)] = partial(build_face, sex, key)
        ov.PREFITTED.add(("Head", face_style(sex, key)))
    H.register_hero_styles()

    def S(name, cat, kind, desc, gen, slot, fn, attach=None, excludes=()):
        ov.part(ov.style(style_id(sex, name), cat, kind, desc, excludes), gen, slot, partial(fn, sex=sex), attach)

    for key, desc in HAIRS[sex].items():
        S(key, "hair", "accessory", desc, "Head", "hair", lambda c, sex, k=key: _from_people(c, (hp.HAIR_M if sex == "m" else hp.HAIR_F)[k], dict(CROWN)),
          "HairAttachment")
        ov.FIT_SKIP.add(style_id(sex, key))
    if sex == "m":
        for key, desc in BEARDS.items():
            S(f"beard_{key}", "hair", "accessory", desc, "Head", "beard", lambda c, sex, k=key: _from_people(c, hp.BEARDS[k], _region(-0.42, -0.26, (-20, 20) if k == "goatee" else (-34, 34))),
              "FaceCenterAttachment")
            ov.FIT_SKIP.add(style_id(sex, f"beard_{key}"))
    for key, fn, cat, desc in (("hood", hat_hood, "clothes", "deep wool hood with a leather edge"),
                               ("cap", hat_cap, "clothes", "leather cap with a narrow brim"),
                               ("kettle", hat_kettle, "armour", "iron kettle helmet with a wide brim")):
        S(key, cat, "shell", desc, "Head", "headgear", fn, "HatAttachment", ["Head.hair"])
        ov.FIT_SKIP.add(style_id(sex, key))
    for _title, (_desc, pieces) in OUTFITS.items():
        for name, gen, slot, fn in pieces:
            S(name, "clothes", "shell", name.replace("_", " "), gen, slot, fn, _ATTACH.get(slot))
    ov.FIT_SKIP.update(style_id(sex, n) for n in ("mil_collar", "trap_mantle"))  # own smooth shapes
    S("wraps", "clothes", "shell", "wool leg wraps with leather cords", "LowerLeg", "armour", leg_wraps)
    S("guards", "armour", "shell", "leather shin guards with an iron spine", "LowerLeg", "armour", shin_guards)
    S("greaves", "armour", "shell", "tapered iron shin plates with a knee plate", "LowerLeg", "armour", plate_greaves)
    # thigh plates: a slot of their own below the cloth rank and no lower layer of anything, so skirts, coats and aprons are
    # sculpted over the bare thigh (one mesh whatever else is worn) and only meet the plates under overlap caps
    ov.SLOT_RANK["cuisses"] = 1.6
    ov.NOT_LOWER.add("cuisses")
    S("cuisses", "armour", "shell", "iron thigh plates", "UpperLeg", "cuisses", plate_cuisse)
    list_exemptions(sex)
    BELT_HI_RES[0] = sex == "f"
    ov.NOT_LOWER.add("beard")  # it hangs over the collar: nothing is fitted around it


# --------------------------------------------------------------------------- accepted exemptions (named, counted, capped)
EXEMPT_REASONS = {
    "headSlivers": "iris, lash and mouth discs of the reviewed human_people.py head are thinner than the kit's sliver limit; "
                   "thickening them would change the face",
    "hairNeedles": "the locks of human_people.py taper to a point by design",
    "peltPokes": "loose pelt tufts: long hair falls over them and the jerkin shows between them, as on a real pelt",
}
FOUND = {}  # (list name, key) -> count measured where the finding is filtered


def list_exemptions(sex):
    """Filters exactly the listed findings (hero_human_overlaps.EXEMPT) up to their cap; over the cap the finding stays an
    error, and finish_spec fails on a listed entry that no longer occurs."""
    import hero_human_overlaps as hho
    caps = hho.EXEMPT[sex]
    shape_qa, assembled = ov.module_shape_qa, vc_qa.assembled_qa

    def accepted(name, key, count):
        FOUND[(name, key)] = max(FOUND.get((name, key), 0), count)
        return count <= caps[name].get(key, 0)

    def shape_listed(lib):
        errs, rows = shape_qa(lib)
        drop = []
        for mid, m in lib.modules.items():
            mine = [r for r in rows if r["module"] == mid]
            slivers = sum("thickness" in r for r in mine)
            needles = sum(r.get("needleFaces", 0) for r in mine)
            if slivers and mid.startswith("body.Head.human_") and accepted("headSlivers", mid, slivers):
                drop.append((mid, "thickness", "is a sliver"))
            if needles and m.kind != "body" and ov.slot_name(m) == "hair" and accepted("hairNeedles", m.style, needles):
                drop.append((mid, "needleFaces", "needle-thin faces"))
        errs = [e for e in errs if not any(e.startswith(mid + ":") and text in e for mid, _k, text in drop)]
        rows = [r for r in rows if not any(r["module"] == mid and key in r for mid, key, _t in drop)]
        return errs, rows

    def assembled_listed(inst, *args, **kw):
        rep, errs = assembled(inst, *args, **kw)
        style = {m.id: m.style for m in inst.mods}
        for row in list(rep["pokes"]):
            pair = (style[row["lower"]], style[row["garment"]])
            if pair in caps["peltPokes"] and accepted("peltPokes", pair, row["vertices"]):
                rep["pokes"].remove(row)
                text = f"{inst.id}: {row['vertices']} vertices of {row['lower']} poke through {row['garment']} "
                errs = [e for e in errs if not e.startswith(text)]
        return rep, errs

    ov.module_shape_qa, vc_qa.assembled_qa = shape_listed, assembled_listed


def exemption_record(sex):
    import hero_human_overlaps as hho
    caps = hho.EXEMPT[sex]
    for name, key in FOUND:
        print("EXEMPT", name, key, "measured", FOUND[(name, key)], "cap", caps[name].get(key))
    stale = [f"{name}: {key}" for name, rows in caps.items() for key in rows if (name, key) not in FOUND]
    if stale:
        raise SystemExit(f"stale accepted exemptions (remove them): {stale}")
    out = {}
    for name, rows in caps.items():
        out[name] = [{**({"lower": key[0], "garment": key[1]} if name == "peltPokes" else {"style" if name == "hairNeedles" else "module": key}),
                      "measured": FOUND[(name, key)], "cap": cap, "reason": EXEMPT_REASONS[name]}
                     for key, cap in sorted(rows.items())]
    return out


def slots(sex):
    s = partial(style_id, sex)
    sets = {None: [], **{k: [s(p[0]) for p in pieces] for k, (_d, pieces) in OUTFITS.items()}}
    shoulders = [s("way_sleeves"), s("mil_shoulders"), s("trap_shoulders"), s("smith_sleeves"), s("plate_pauldrons")]
    legs = {None: [], "trousers": [], "plate": [s("cuisses")]}
    out = [
        {"slot": "face", "body": "Head", "group": "face", "options": [face_style(sex, k) for k in FACES[sex]],
         "descriptions": {face_style(sex, k): v[0] for k, v in FACES[sex].items()}},
        {"slot": "hair", "group": "head", "options": [s(k) for k in HAIRS[sex]], "bulkCap": {"Head": 0.72},  # waist-length hair hangs behind the back
         "pieces": {s(k): (n, "tail ties and braid ends sit a little apart from the cap; one mesh") for k, n in HAIR_PIECES[sex].items()}},
        {"slot": "headgear", "group": "head", "options": [None, s("hood"), s("cap"), s("kettle")], "bulkCap": {"Head": 0.62}},
    ]
    if sex == "m":
        out.append({"slot": "beard", "group": "beard", "options": [s(f"beard_{k}") for k in BEARDS] + [None],
                    "bulkCap": {"Head": 0.75}, "pieces": {}})
    out += [
        {"slot": "torso", "group": "torso", "sets": sets, "options": list(sets), "kitStyles": shoulders,
         "descriptions": {None: "nothing: the undershirt of the base body", **{k: d for k, (d, _p) in OUTFITS.items()}},
         "bulkCap": {"UpperArm": 0.45}, "seatGap": 0.02},
        {"slot": "legs", "sets": legs, "options": list(legs), "bulkCap": {"UpperLeg": 0.20},
         "descriptions": {None: "nothing: the underpants of the base body", "trousers": "trousers painted on the lower torso "
                          "and legs (no triangles of their own)", "plate": "trouser paint plus iron thigh plates"}},
        {"slot": "shins", "options": [None, s("wraps"), s("guards"), s("greaves")], "bulkCap": {"LowerLeg": 0.20}},
        {"slot": "footwear", "options": [None, "hero_boots", "boots", "foot_wraps"], "bulkCap": {"LowerLeg": 0.16, "Foot": 0.20}},
    ]
    return out, shoulders


def patch_heroes(main):
    """heroes.py run-time rules of this kit: its own part groups, and a hat that excludes the hair drops the hair."""
    main.KIT_GROUPS.update({"face": ("Head",), "beard": ("Head", "UpperTorso")})
    mods_for = main.mods_for

    def with_hats(rows, picks):
        mods = mods_for(rows, picks)
        if any("Head.hair" in ov.STYLES[m.partition(":")[0]]["excludes"] for m in mods):
            mods = [m for m in mods if ov.STYLES[m.partition(":")[0]]["category"] != "hair" or "_beard_" in m]
        return mods
    main.mods_for = with_hats


# --------------------------------------------------------------------------- review sheets
CAPTURED = []  # the kit QA instances of this run (every option of every group), for the option sheets


def _sheet(out_dir, name, rows, direction, threads, step, row_step, only, size, margin=1.04, pose=None):
    """rows: list of lists of instances; only: part names shown (None = all)."""
    col = bpy.data.collections.new("SHEET")
    bpy.context.scene.collection.children.link(col)
    right = (-Vector(direction)).cross(Vector((0, 0, 1))).normalized()
    objs = []
    for r, row in enumerate(rows):
        for q, i in enumerate(row):
            origin = Vector((0.0, 80.0, 0.0)) + right * (q * step) + Vector((0, 0, -r * row_step))
            mods = [m for m in i.mods if only is None or m.part in only]
            objs += [o for o, _m in vc.instantiate(i.id, mods, ov.RIG, i.scales, origin, col, prefix="SHEET", pose=pose,
                                                   overrides=ov.skin_overrides(i.recipe),
                                                   base_lift=None if pose else getattr(i, "lift", None)).objs]
    bpy.context.view_layer.update()
    vc.set_render_visible(objs)
    lo, hi = vc.objs_bounds(objs)
    path = vc.render_ortho(f"{out_dir}/{name}.png", lo, hi, direction, resolution=size, samples=32, threads=threads, margin=margin)
    for o in objs:
        bpy.data.objects.remove(o)
    bpy.data.collections.remove(col)
    return path


VIEWS = (("front", (0, -1, 0.08)), ("side", (1, 0, 0.08)), ("rear", (0, 1, 0.08)), ("three-quarter", (0.7, -1, 0.22)))


def render_sheets(insts, out_dir, threads, sex):
    """The eleven presets in four views and bent, their heads, and every head option (face, hair, headgear, beard) and torso
    outfit side by side."""
    prefix, out = f"human-{sex}", []
    by_preset = {i.id: i for i in insts}
    for key in ("underwear", "leather", "plate", "smith"):  # one character per image: the modular cases of this slice
        for view, d in VIEWS:
            out.append(_sheet(out_dir, f"{prefix}-modular-{key}-{view}", [[by_preset[f"human_{sex}_{key}_v1"]]], d, threads, 1.0,
                              0, None, (1600, 1600), margin=1.12))
    thighs = {i.recipe["picks"]["torso"]: i for i in CAPTURED  # thigh plates under every skirt, coat and apron, standing and bent
              if i.recipe["picks"].get("legs") == "plate" and i.recipe["picks"].get("torso") not in (None, "plate")}
    rows = [[thighs[k] for k in sorted(thighs, key=str)]]
    out.append(_sheet(out_dir, f"{prefix}-cuisses-skirts-front", rows, (0, -1, 0.08), threads, 1.0, 0, None, (2400, 1000)))
    out.append(_sheet(out_dir, f"{prefix}-cuisses-skirts-side", rows, (1, 0, 0.08), threads, 1.0, 0, None, (2400, 1000)))
    out.append(_sheet(out_dir, f"{prefix}-cuisses-skirts-bent", rows, (0.6, -1, 0.2), threads, 1.0, 0, None, (2400, 1000),
                      pose=vc.BENT_POSE))
    if os.environ.get("HEROES_MODULAR_ONLY"):  # review switch: only the single characters and the thigh plates
        return out
    for view, d in VIEWS:
        out.append(_sheet(out_dir, f"{prefix}-sheet-{view}", [insts], d, threads, 0.86, 0, None, (3200, 900)))
    out.append(_sheet(out_dir, f"{prefix}-sheet-bent", [insts], (0.6, -1, 0.2), threads, 1.0, 0, None, (3200, 800), pose=vc.BENT_POSE))
    for view, d in VIEWS:
        out.append(_sheet(out_dir, f"{prefix}-heads-{view}", [insts[:4], insts[4:]], d, threads, 0.56, 0.62,
                          ("Head",), (2400, 1300)))
    slot_rows = []
    by_id = {i.id: i for i in CAPTURED}
    base = dict(by_id and next(iter(by_id.values())).recipe["picks"])
    names = ["face", "hair", "headgear"] + (["beard"] if sex == "m" else [])
    for name in names:
        seen = {}
        for i in CAPTURED:
            p = i.recipe.get("picks", {})
            if name in p and i.recipe["group"] == {"face": "face", "beard": "beard"}.get(name, "head") \
                    and (name != "hair" or p.get("headgear") is None) and p[name] not in seen:
                seen[p[name]] = i
        if seen:
            slot_rows.append(list(seen.values()))
    for view, d in VIEWS:
        out.append(_sheet(out_dir, f"{prefix}-options-{view}", slot_rows, d, threads, 0.62, 0.66, ("Head",), (2200, 2000)))
    torso = {}
    for i in CAPTURED:
        if i.recipe.get("group") == "torso":
            torso.setdefault(i.recipe["picks"]["torso"], i)
    if torso:
        for view, d in VIEWS:
            out.append(_sheet(out_dir, f"{prefix}-outfits-{view}", [list(torso.values())], d, threads, 0.95, 0, None, (2200, 1100)))
    return out


# --------------------------------------------------------------------------- measured overlaps and findings
def measured(sex):
    import hero_human_overlaps as hho
    return hho.CROSS[sex], hho.PAIRS[sex], hho.WRIST[sex]


def finish_spec(spec, sex):
    word = "male" if sex == "m" else "female"
    spec["race"] = "Human"
    spec["description"] = (f"Selectable {word} human heroes (human_{sex}_hero_v1 plus eight kit presets) on the 15-part R15 rig: face, "
                           "hair, skin tone, headgear, torso outfit, shins and footwear (men also the beard) are separate picks; "
                           "a preset adds role, weaponClass and weaponId; the weapon is not part of the model. DRAFT generator "
                           "output, not production art; unverified in Studio.")
    spec["generator"] = (f"tools/gen/characters/heroes.py --race human_{sex} (+ hero_human_kit.py, hero_human_overlaps.py, "
                         "human_body.py, human_people.py, grooves.py, fur.py, orc_variants.py, variant_common.py, hands.py)")
    spec["provenance"] = ("procedural (no external mesh or texture); body meshes of the base bodies (human_body.py; women: "
                          "human_people.py; hero kit copy of the forearm widened towards the wrist), head, hair and beards from human_people.py, hands from hands.py (human preset)")
    spec["fitTransform"]["note"] = "not used by this kit: body, head and hands are authored in the reference part frames"
    spec["fitTransform"]["parts"] = {}
    spec["bodyTypeNote"] = ("Per-part scale table of the base body (mesh, garments and rig attachments of a part scale together). "
                            "Child origin = parent origin + S_parent*parentAttachment - S_child*childAttachment. Studio fit is "
                            "UNVERIFIED.")
    spec["budgets"]["bodyPartNote"] = f"{MAX_HEAD_TRIS} applies to the head; every other body part is checked against 2000"
    spec["qa"]["faceGrooves"] = {"byFace": GROOVE_QA, "vertexToleranceStuds": grooves.TOL, "skinFaceToleranceStuds": grooves.FACE_TOL,
                                 "minRecessStuds": grooves.MIN_RECESS,
                                 "note": "folds and scars are cut into the skull skin (grooves.py), before bodyScale"}
    spec["qa"]["acceptedExemptions"] = exemption_record(sex)
    spec["qa"]["acceptedFindingsNote"] = (
        "accepted: the named joint balls in qa.acceptedFindings, the named and capped entries of qa.acceptedExemptions "
        "(sliver islands of the reused heads, needle-thin hair locks, pelt tufts poked by hair or jerkin; measured = vertices, "
        "islands or faces, per pair the worst instance) and the capped overlaps in qa.crossQa and qa.kitQa.pairs; every "
        "other finding is an error")
    spec["qa"]["notChecked"] = [
        "beards: the slot is not treated as a lower layer (NOT_LOWER), so nothing is fitted or poke-checked over a beard",
        "bent hip: the thighs (painted body, no trouser garment) pass through skirts, coats and aprons; body against garment is "
        "only checked in the standing pose",
        "hair, plaits and long beards against a turned or tilted head: the bent pose does not move the neck",
        "across part groups only every pair of options is built together, not every full combination"]
    body = spec["heroBody"]
    body["generator"] = "tools/gen/characters/hero_human_kit.py (base-body meshes)"
    body["note"] = (f"the adult base body ({word}), rig pivots unchanged and meshes unchanged except the forearm widened towards the wrist, body-type table '{SCALES[sex]}'; only the "
                    "face materials are replaced by clothing colour on torso, upper arms and legs; sizeStuds, centres and "
                    "attachments in heroBody.parts are BEFORE bodyScale; hands: hands.py human preset at scale 1")
    body["jointBallsStuds"] = {"note": "radii of the base body's own joint check, on the unscaled part", "unresolved": [],
                               "byPart": {g: {n: r for n, r, _m in rows} for g, rows in _BALLS.items()}}


def covered_arms(inst):
    """The arms are painted cloth (no skin face to test) only while a shoulder piece is worn; a character without one has bare
    arms under the undershirt, and heroes.hero_skin_qa then runs bare_shoulder_rows, which needs arm skin and a closed shoulder."""
    return any(m.kind != "body" and m.part.endswith("UpperArm") for m in inst.mods)


TORSO_BALL = {"m": {"Left": 44, "Right": 42}, "f": {"Left": 44, "Right": 42}}


def race_row(helpers, sex):
    key = f"human_{sex}"
    main = sys.modules["__main__"]
    patch_heroes(main)
    register_proportions(key, sex)
    kit_instances = main.kit_instances

    def capture(lib, recipes):
        out = kit_instances(lib, recipes)
        CAPTURED[:] = out
        return out
    main.kit_instances = capture
    cross, pairs, wrist = measured(sex)
    rows, shoulders = slots(sex)
    reason = ("human-specific: the hand is built around the wrist ball of its hands.py preset (contained by that check, "
              "handQa.ownWristBall); the shared 0.2 half ball is wider than the human wrist. Hands stay at scale 1.")
    accepted = [{"id": f"{key}-hand-wrist-ball-{side.lower()}", "kind": "jointBall", "module": f"body.{side}Hand.{style}",
                 "attachment": f"{side}WristRigAttachment", "radius": 0.2, "mode": "half-Y", "samples": 76, "maxOutside": wrist[side],
                 "reason": reason} for side, style in (("Left", "hero_open"), ("Right", "hero_grip"))]
    accepted += [{"id": f"{key}-torso-shoulder-ball-{side.lower()}", "kind": "jointBall", "module": f"body.UpperTorso.hero_{key}",
                  "attachment": f"{side}ShoulderRigAttachment", "radius": 0.15, "mode": mode, "samples": 76,
                  "maxOutside": TORSO_BALL[sex][side],
                  "reason": "known warning of the base body itself (human_body.py reports half balls as warnings): the torso "
                            "slopes to the arm and the upper arm's full ball closes this joint"}
                 for side, mode in (("Left", "half+X"), ("Right", "half-X"))]
    if sex == "f":
        accepted += [{"id": f"{key}-head-neck-ball-{face}", "kind": "jointBall", "module": f"body.Head.{key}_{face}",
                      "attachment": "NeckRigAttachment", "radius": 0.2, "mode": "half+Y", "samples": 76, "maxOutside": 14,
                      "reason": "the narrow female base head (human_body.py reports half balls as warnings); the collar "
                                "of the torso closes the neck joint"} for face in FACES[sex]]
    return {
        "kitId": f"characters-hero-human-{sex}-v1", "source": f"assets/source/eldoria-hero-human-{sex}-v1.blend",
        "renderPrefix": f"{key}_", "meshPrefix": f"HumanH{sex.upper()}_",
        "hands": HANDS[sex], "handPose": {"Right": "grip", "Left": "open"},
        "bodyFor": lambda picks: body_for_picks(key, picks),
        "bodyBase": {st: hbd.style_name(key) for styles in body_styles(key).values() for st in list(styles)[1:]},
        "register": lambda: register(helpers, sex), "slots": rows, "skinZoneStyle": tuple(shoulders), "coveredArms": covered_arms,
        "bareLegs": lambda picks: picks.get("legs") is None or picks.get("footwear") is None,
        "renderSheets": lambda insts, out, threads: render_sheets(insts, out, threads, sex),
        "bodyType": f"hero_{key}", "proportions": key, "bodyTable": _scale_table(sex),
        "crossOk": cross, "kitPairOk": pairs, "acceptedFindings": accepted, "unresolvedFailures": [],
        "acceptedNote": "only the named, capped human findings in qa.acceptedFindings and qa.acceptedExemptions and the capped overlaps; every "
                        "other finding is an error",
        "finishSpec": lambda spec: finish_spec(spec, sex),
        "presets": presets(sex),
    }
