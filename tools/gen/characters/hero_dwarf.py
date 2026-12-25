"""DWARF hero row for heroes.py: head, braided beard, dwarf-only garments, slot table and QA tables.

Loaded only by heroes.activate_race("dwarf"); an orc run never imports it. Male only, one body shape
(hero_body.PROPORTIONS["dwarf"]). The head is the shared human head of human_people.py (heavy man) with a broad nose and
bushy brows; elf.py and dwarf.py (older kits) are not used. Everything else reuses the hero garment builders of
heroes.py, handed over as the namespace H. Skin, eye white and pupil slots keep the shared slot names of the kit
(Orc_Body_*), because the tone, eye and skin-visibility checks look for them; the recipe's tone and recolour override
them, so no orc colour reaches the character.
"""
import math
import sys

from mathutils import Vector

import chars_common as cc
import grooves
import hands
import hero_body as hbd
import hero_dwarf_kit as hdk
import human_body as hb
import human_people as hp
import orc_body as ob
import orc_variants as ov
import variant_common as vc

M = ov.M
TONE = "dwarf_ruddy"
BEARD, GREY, IRIS = "DwarfH_Beard", "DwarfH_BeardGrey", "DwarfH_Iris"
GROOVE_QA = {}  # head style -> measured report of grooves.check on that head of this run
HEAD = "dwarf_broadnose"  # the first (default) face; every garment is fitted on it
MAX_HEAD_TRIS = 3000  # the shared human head (human_body.MAX_HEAD_TRIS); every other body part stays below 2000

TROUSER_VISIBLE = 0.14  # least visible share of the lower trouser legs (kit default 0.20), see finish_spec

PALETTE = {
    BEARD: ((150, 66, 28), 0.0, 0.8), IRIS: ((44, 78, 112), 0.0, 0.35), GREY: ((138, 128, 120), 0.0, 0.8),
    "DwarfH_EyeWhite": ((226, 220, 208), 0.0, 0.35),
    "DwarfH_Steel": ((116, 124, 138), 0.5, 0.45), "DwarfH_Bronze": ((168, 116, 52), 0.5, 0.45),
    "DwarfH_Gold": ((206, 158, 58), 0.5, 0.4), "DwarfH_Cloth": ((34, 58, 98), 0.0, 0.85),
    "DwarfH_Leather": ((104, 64, 38), 0.0, 0.7),
}


# --------------------------------------------------------------------------- head
def build_head(face=HEAD):
    """Heavy human head made old and weathered: big broad nose, bushy grizzled brows, sunken cheeks, and wrinkles
    cut into the skin (forehead, frown, crow's feet, under the eyes, beside the nose); ears tagged for the helm (wrap_noear)."""
    g = hp.build_head("heavy-man")
    remap = {hb.SKIN: ob.SKIN, hb.WHITE: ob.EYE, hp.IRIS: IRIS, hb.HAIR: GREY, hb.LIP: ob.DARK}
    ears, drop = set(), []  # drop: islands that are never seen
    for isl in g.islands[1:]:
        idx, c = hp._centroid(g, isl)
        mat = g.mats[isl[0]]
        if mat == hb.MOUTH:  # nostrils and the hairline between the lips: under nose bulb and moustache
            drop.append(isl)
        elif mat == hp.IRIS:  # a little thicker, the flat disc was a sliver
            for i in idx:
                v = g.verts[i]
                g.verts[i] = Vector((v.x, v.y, c.z + (v.z - c.z) * 1.7))
        elif abs(c.x) < 0.06 and -0.12 < c.y < 0.16 and c.z < -0.40 and mat == hb.SKIN:  # nose
            for i in idx:
                v = g.verts[i]
                low = hb.g2(v.y + 0.045, 0.085)  # wide at the tip, the bridge stays narrower
                g.verts[i] = Vector((v.x * (1.30 + 0.75 * low), v.y - 0.010 * low,
                                     v.z - (0.30 + 0.95 * low) * max(0.0, -0.462 - v.z) - 0.015 * low))
        elif mat == hb.SKIN and 0.10 < abs(c.x) < 0.25 and 0.08 < c.y < 0.17:  # heavy upper lids
            for i in idx:
                v = g.verts[i]
                g.verts[i] = c + Vector(((v.x - c.x) * 1.05, (v.y - c.y) * 1.45 - 0.004, (v.z - c.z) * 1.45 - 0.006))
        elif mat == hb.HAIR and c.y > 0.17:  # brows
            for i in idx:
                v = g.verts[i]
                g.verts[i] = Vector((v.x, c.y + (v.y - c.y) * 1.5 - 0.012, c.z + (v.z - c.z) * 1.5 - 0.012))
        elif abs(c.x) > 0.40 and -0.10 < c.y < 0.20:
            if len(idx) == 35:  # rim loop; the inner ear lies under the helm and is dropped
                ears |= set(idx)
            else:
                drop.append(isl)
    skull = {i for f in g.faces[g.islands[0][0]:g.islands[0][1]] for i in f}
    for i in skull:  # sunken cheeks under the cheekbones
        v = g.verts[i]
        if v.z < 0:
            g.verts[i] = Vector((v.x * (1 - 0.05 * hb.g2(abs(v.x) - 0.36, 0.12) * hb.g2(v.y + 0.12, 0.08)), v.y,
                                 v.z + 0.030 * hb.g2(abs(v.x) - 0.30, 0.09) * hb.g2(v.y + 0.12, 0.07)))
    chin = g.islands[-1]  # double chin of the heavy head: fully inside the beard, dropped
    g.faces, g.mats, g.islands = g.faces[:chin[0]], g.mats[:chin[0]], g.islands[:-1]
    out = vc.Geo()
    used = {}
    for f0, f1 in (i for i in g.islands if i not in drop):  # compact copy without the unused vertices
        ids = sorted({i for f in g.faces[f0:f1] for i in f})
        base = len(out.verts)
        used.update({i: base + k for k, i in enumerate(ids)})
        at = {i: k for k, i in enumerate(ids)}
        out.add([g.verts[i] for i in ids], [[at[i] for i in f] for f in g.faces[f0:f1]],
                [remap.get(m, m) for m in g.mats[f0:f1]])
    tip = min((v for v in out.verts if abs(v.x) < 0.05 and -0.09 < v.y < 0.02), key=lambda v: v.z).z
    vc.ellipsoid(out, (0, -0.048, tip + 0.050), (0.082, 0.064, 0.078), ob.SKIN, u=8, v=5)  # bulbous tip and wings
    for s in (1, -1):
        vc.ellipsoid(out, (0.088 * s, -0.060, tip + 0.092), (0.044, 0.040, 0.056), ob.SKIN, u=7, v=4)
    out.tags["ear"] = {used[i] for i in ears}
    _wrinkles(out, face)
    return out


# Creases as (points on the face, width, depth, steps). The forehead lines are single, every other line is mirrored.
_FOREHEAD = [([(-0.250, 0.272), (-0.110, 0.292), (0.0, 0.288), (0.110, 0.292), (0.250, 0.272)], 0.015, 0.016, 7),
             ([(-0.160, 0.342), (0.010, 0.353), (0.180, 0.340)], 0.013, 0.014, 6)]  # seen with the helm off
_CREASES = {
    "frown": [([(0.041, 0.264), (0.031, 0.232), (0.040, 0.196)], 0.012, 0.013, 5)],
    "crow": [([(0.283, 0.112), (0.325, 0.128), (0.374, 0.160)], 0.012, 0.013, 5),
             ([(0.283, 0.086), (0.328, 0.074), (0.372, 0.044)], 0.012, 0.013, 5)],
    "eye": [([(0.110, 0.024), (0.160, 0.006), (0.220, 0.003), (0.288, 0.024)], 0.014, 0.015, 6)],  # under the eye bag
    "nose": [([(0.186, -0.022), (0.220, -0.075), (0.240, -0.160)], 0.015, 0.016, 6)],  # fold beside the nose
    "cheek": [([(0.296, -0.020), (0.316, -0.075), (0.312, -0.140)], 0.012, 0.013, 5)],
}
# face style -> (description, forehead lines, mirrored creases, one-sided scar cuts; -X = character left)
FACES = {
    HEAD: ("old and weathered, deeply creased", _FOREHEAD, ("frown", "crow", "eye", "nose", "cheek"), []),
    "dwarf_face_young": ("younger, only the folds under the eyes and beside the nose", [], ("eye", "nose"), []),
    "dwarf_face_browscar": ("a deep cut down the left forehead and one below the left eye", [], ("crow", "eye", "nose"),
                            [([(-0.205, 0.410), (-0.218, 0.350), (-0.228, 0.292)], 0.040, 0.028, 6),
                             ([(-0.322, -0.022), (-0.348, -0.076), (-0.362, -0.136)], 0.038, 0.026, 6)]),
    "dwarf_face_clawed": ("three claw cuts across the right forehead", [], ("eye", "nose", "cheek"),
                          [([(0.075 + d, 0.400), (0.095 + d, 0.345), (0.118 + d, 0.292)], 0.032, 0.024, 5)
                           for d in (0.0, 0.085, 0.170)]),
}


def _wrinkles(g, face):
    """Age and scars as geometry: cut INTO the skull skin (grooves.py; its gate rejects anything raised)."""
    _desc, forehead, creases, scars = FACES[face]
    cut = [grooves.Groove(*line) for line in forehead]
    for s in (1, -1):
        for name in creases:
            cut += [grooves.Groove([(x * s, y) for x, y in pts], w, d, n) for pts, w, d, n in _CREASES[name]]
    cut += [grooves.Groove(*line) for line in scars]
    GROOVE_QA[face] = grooves.carve(g, cut, ob.SKIN, ob.DARK)


# --------------------------------------------------------------------------- beard
def _forward(y):
    """How far the hanging beard is pushed forward at head height y, so that it lies on gorget and breastplate."""
    return hp.interp([(-1.60, 0.54), (-1.15, 0.54), (-0.90, 0.47), (-0.72, 0.34), (-0.55, 0.18), (-0.40, 0.05),
                      (-0.26, 0.0)], y)


def beard_base(length, th, moustache, gather=0.0):
    """Beard shell and moustache of the shared head with a thinner, evened lower edge, pushed forward over the collar;
    gather > 0 draws the hanging part together towards its lower end."""
    g = ob.Geo()
    hp.beard(g, length, th, 100, moustache)
    n = len(g.verts[:620]) // 2  # 31 x 10 outer points, then the inner ones: a thinner lower edge
    for k in range(n):
        if k % 10 < 2 or g.verts[n + k].y < -0.45:
            g.verts[n + k] = g.verts[n + k].lerp(g.verts[k], 0.4)
    src = [v.copy() for v in g.verts[:2 * n]]
    for k in range(2 * n):  # even out the lower rows between neighbouring columns (the ragged edge gave needle faces)
        if k % 10 < 4 and 10 <= k % n < n - 10:
            g.verts[k] = src[k] * 0.4 + (src[k - 10] + src[k + 10]) * 0.3
    g.verts = [hp.head_shape(v, False, True) for v in g.verts]
    g.verts = [Vector((v.x * (1 + 0.30 * vc.smoothstep(-0.30, -0.80, v.y)), v.y, v.z - _forward(v.y))) for v in g.verts]
    if gather:
        g.verts = [Vector((v.x * (1 - gather * vc.smoothstep(-0.60, -0.40 - length, v.y)), v.y, v.z)) for v in g.verts]
    ob.ellipsoid(g, (0, -0.142, -0.535), (0.060, 0.034, 0.060), hb.HAIR, u=8, v=5)  # joins the two halves of the moustache
    return g


def dwarf_beard(c):
    """Full beard from ear to ear with a heavy moustache, plaited into one thick middle braid and two side braids, each
    held by a gold ring."""
    g = beard_base(0.44, 0.120, 0.056)
    grey_from = []
    face = vc.Surface(vc.Geo.adopt(g))

    def root(x, y):
        h = face.ray((x, y, -4.0), (0, 0, 1))
        return Vector((x, y, h[0].z + 0.02)) if h else Vector((x, y, -0.8))

    # the lower collar rim is the most forward armour edge (head height -0.96): the braids pass in front of it
    for x, y0, y1, r, knots, z_rim, z_end in ((0.0, -0.66, -1.42, 0.135, 8, -1.05, -0.97),
                                              (0.29, -0.58, -1.16, 0.095, 6, -0.99, -0.94),
                                              (-0.29, -0.58, -1.16, 0.095, 6, -0.99, -0.94)):
        p = root(x, y0)
        end = Vector((x * 1.12, y1, z_end))
        f0 = len(g.faces)
        hp.braid(g, [p, Vector((x * 1.06, (y0 + y1) / 2, z_rim)), end], r, knots=knots)
        vc.torus(g, end + Vector((0, r * 0.55, 0)), (0, 1, 0), r * 0.62, r * 0.26, "gold", major=9, minor=4)
        if x:
            grey_from.append((f0, len(g.faces)))
    geo = vc.Geo.adopt(g)
    geo.mats = [{hb.HAIR: BEARD, hb.LEATHER: M("Gold"), "gold": M("Gold")}[m] for m in geo.mats]
    for f0, f1 in grey_from:  # grizzled side braids
        geo.mats[f0:f1] = [GREY if m == BEARD else m for m in geo.mats[f0:f1]]
    c.geo.merge(geo)
    c.regions.append({"y0": -0.55, "y1": -0.34, "arc": [-34, 34], "cx": 0.0, "cz": 0.0, "capTop": False, "capBottom": False,
                      "mask": None})  # judged from below the lip to the chin; the moustache above it is loose


# --------------------------------------------------------------------------- garments
def dwarf_helm(H, c):
    """Round steel helm: smooth dome, bronze brow band and comb, nasal bar, neck guard and two curved horns."""
    I, D, B = M("Iron"), M("IronDark"), M("Bone")
    c.wrap_noear(I, 0.26, 0.44, rows=3, cols=20, t=0.09, emb=0.05)
    c.wrap_noear(D, 0.250, 0.355, rows=2, cols=22, t=0.115, emb=0.06)
    c.wrap_noear(I, -0.30, 0.29, rows=4, arc=(78, 282), cols=14, t=0.085, emb=0.05,
                 shape=lambda y, a, r: r + 0.05 * vc.smoothstep(0.0, -0.3, y))
    H._nasal(c, D, y_stop=0.105)  # short, so the big nose stays in view
    centre, radii = (0.0, 0.31, 0.02), (0.575, 0.40, 0.615)
    dome = [vc.R(centre[1] + radii[1] * math.sin(math.radians(a)), radii[0] * math.cos(math.radians(a)),
                 radii[2] * math.cos(math.radians(a)), cz=centre[2], e=2.0) for a in (0, 18, 36, 54, 72)]
    vc.loft(c.geo, dome, I, segs=20, bottom=(0, centre[1], centre[2]), top=(0, centre[1] + radii[1], centre[2]))

    def arch(a, e):
        return Vector((0, centre[1] + (radii[1] + e) * math.cos(a), centre[2] + (radii[2] + e) * math.sin(a)))

    rings, w = [], 0.055
    for k in range(9):  # comb over the crown, front to back
        a = math.radians(-78 + 156 * k / 8)
        top, low = arch(a, 0.055 + 0.05 * math.cos(a)), arch(a, -0.05)
        rings.append([low + Vector((-w, 0, 0)), low + Vector((w, 0, 0)), top + Vector((w * 0.6, 0, 0)),
                      top - Vector((w * 0.6, 0, 0))])
    vc.ring_loft(c.geo, rings, D)
    for s in (1, -1):
        pts = vc.spline([(0.50 * s, 0.38, -0.02), (0.74 * s, 0.40, -0.04), (0.93 * s, 0.55, -0.09),
                         (0.98 * s, 0.80, -0.17), (0.90 * s, 1.02, -0.25)], per=2)
        n = len(pts)
        vc.tube(c.geo, pts, [0.125 - 0.115 * (k / n) ** 1.1 for k in range(n - 1)] + [0.0], B, segs=8, up=(0, 0, 1))
        vc.tube(c.geo, [pts[0], pts[1]], [0.17, 0.155], D, segs=10, up=(0, 0, 1))


def dwarf_gorget(c):
    """Steel collar over the trapezius and the upper chest with a bronze lower rim and a rolled neck edge."""
    I, D = M("Iron"), M("IronDark")
    reg = c.wrap(I, 0.36, 0.74, rows=5, cols=24, t=0.08, emb=0.07, dilate=1, shape=hdk.collar_shape)
    reg["mask"] = lambda y, a: abs(math.cos(math.radians(a))) > 0.45  # the sides lie under the pauldrons, not claimed
    c.wrap(D, 0.32, 0.41, rows=2, cols=22, t=0.115, emb=0.09, dilate=1, shape=hdk.collar_shape, check=False)
    c.wrap(D, 0.70, 0.78, rows=2, cols=22, t=0.105, emb=0.09, dilate=1, shape=hdk.collar_shape, check=False)


def dwarf_belt(H, c):
    """Broad belt over the lower edge of the cuirass, thinner at the sides (the hands hang there), with a round gold buckle."""
    c.wrap(M("Leather"), -0.18, 0.225, rows=4, cols=28, t=0.09, emb=0.05, dilate=1, t_fn=lambda y, a: 0.105 - 0.055 * H._sin2(a))
    h = ov.front_hit(c, 0.0, 0.02)
    if h:
        n = Vector((0, 0, -1))  # upright, the belly surface leans
        ov.pad(c.geo, h[0] + n * 0.095, n, 0.28, 0.2, 0.12, 0.24, M("Gold"))  # seated through the cuirass edge
        ov.pad(c.geo, h[0] + n * 0.145, n, 0.13, 0.09, 0.12, 0.03, M("IronDark"))


def dwarf_bracer(c):
    """Short steel vambrace: it ends well below the elbow, so that it clears the pauldron on the short arm; bronze rims."""
    taper = lambda y, a, r: r + 0.005 + 0.025 * vc.smoothstep(-0.46, 0.06, y)  # noqa: E731
    inward = -90.0 * c.outx  # open towards the hip, as the shared vambrace
    arc = (inward + 40.0, inward + 320.0)
    c.wrap(M("Iron"), -0.46, 0.06, rows=6, cols=14, arc=arc, t=0.05, emb=0.045, shape=taper)
    for y0, y1 in ((-0.50, -0.40), (-0.01, 0.09)):
        c.wrap(M("IronDark"), y0, y1, rows=2, cols=14, arc=arc, t=0.075, emb=0.06, shape=taper, check=False)


def register(H):
    def S(name, cat, kind, desc, entries, excludes=()):
        st = ov.style(name, cat, kind, desc, excludes)
        for gen, slot, fn, *att in entries:
            ov.part(st, gen, slot, fn, att[0] if att else None)

    for name, v in PALETTE.items():
        cc.PALETTE[name] = v
    ov.TONES[TONE] = ((206, 146, 112), (168, 106, 80))
    cc.PALETTE[f"OrcV_Skin_{TONE}"] = (ov.TONES[TONE][0], 0.0, 0.62)
    cc.PALETTE[f"OrcV_SkinDark_{TONE}"] = (ov.TONES[TONE][1], 0.0, 0.65)
    vc.MAX_BODY_PART_TRIS = MAX_HEAD_TRIS
    for face in FACES:
        ov.BODY_STYLES["Head"][face] = (lambda face=face: build_head(face))
        ov.PREFITTED.add(("Head", face))
    H.register_hero_styles()
    floor = ov.vis_min
    ov.vis_min = lambda m: TROUSER_VISIBLE if (m.style, m.part[-8:]) == ("hero_legs", "LowerLeg") else floor(m)
    S("dwarf_helm", "armour", "shell", "round steel helm with bronze band and comb, nasal and two horns",
      [("Head", "headgear", lambda c: dwarf_helm(H, c), "HatAttachment")], ["Head.hair"])
    S("dwarf_beard", "hair", "accessory", "big full beard with moustache, one thick and two thin braids in gold rings",
      [("Head", "beard", dwarf_beard, "FaceCenterAttachment")])
    ov.NOT_LOWER.add("beard")  # it hangs OVER the collar: gorget and plate are not fitted around it
    ov.FIT_SKIP.add("dwarf_beard")  # hangs free over the gorget; the displacement fit would crumple the braids
    ov.FIT_SKIP.add("dwarf_gorget")  # own smooth shape; its front and back stay in the layer and poke checks
    S("dwarf_gorget", "armour", "shell", "steel collar with bronze rims",
      [("UpperTorso", "cape", dwarf_gorget, "NeckAttachment")])
    S("dwarf_pauldrons", "armour", "shell", "pair of riveted three-lame pauldrons with bronze rims",
      [("UpperArm", "armour", lambda c: H.hero_pauldron(c, horn=False, rivets=(-30, 30), flare=0.55, cols=14))])
    S("dwarf_kilt", "clothes", "shell", "short war kilt with side slits and a trimmed hem",
      [("LowerTorso", "cloth", lambda c: H.hero_kilt(c, y0=-0.80))])
    S("dwarf_tassets", "armour", "shell", "three short tapered steel tassets over the kilt",
      [("LowerTorso", "armour", lambda c: H.hero_tassets(c, y0=-0.73))])
    S("dwarf_belt", "armour", "shell", "wide belt with a large gold buckle",
      [("LowerTorso", "belt", lambda c: dwarf_belt(H, c))])
    S("dwarf_bracers", "armour", "shell", "pair of short steel vambraces with bronze rims",
      [("LowerArm", "armour", dwarf_bracer)])
    hdk.register(H, sys.modules[__name__])


# --------------------------------------------------------------------------- tables
SLOTS = [
    hdk.HEADGEAR_SLOT,
    {"slot": "face", "body": "Head", "group": "head", "options": list(FACES),
     "descriptions": {k: v[0] for k, v in FACES.items()}},
    hdk.BEARD_SLOT,
    hdk.TORSO_SLOT,
    {"slot": "legs", "options": ["hero_legs"]},
    {"slot": "shins", "options": ["hero_greaves", "hero_splints", None], "bulkCap": {"LowerLeg": 0.20}},
    {"slot": "footwear", "options": ["hero_boots", "boots", "foot_wraps"], "bulkCap": {"LowerLeg": 0.16, "Foot": 0.18}},
]
_RIGID = "rigid pieces without joint relief or cloth simulation"
CROSS_OK = {  # same rules as heroes.CROSS_OK: measured overlaps, capped; unlisted, exceeded or stale entries are errors
    ("dwarf_belt", "hero_legs"): (30, f"bent hip: the thigh top moves into the belt ({_RIGID})"),
    ("dwarf_belt", "hero_plate"): (84, "the belt is worn over the cuirass lower edge"),
    ("dwarf_gorget", "dwarf_bracers"): (62, f"bent elbow: the bracer swings into the collar rim ({_RIGID})"),
    ("dwarf_kilt", "hero_legs"): (149, f"rigid cloth panel over the thighs; hip flexion moves the thigh into it ({_RIGID})"),
    ("dwarf_kilt", "hero_plate"): (200, "the kilt waist band lies under the cuirass lower lame"),
    ("dwarf_tassets", "hero_legs"): (80, "KNOWN LIMITATION (trousers pierce the tassets in the bent pose): rigid tassets hang "
                                         f"over the thighs and a 45 degree hip flexion moves the thigh into them ({_RIGID})"),
    **hdk.CROSS_OK,
}
_SEAT = "shin option over the boot shaft: both are seated in the leg, so their buried walls and rims cross inside the solid"
_TROUSER = "worn over the trouser leg and seated in the leg below it: the trouser passes through the rim"
_ANKLE = "the trouser hem ends inside the closed shoe"
_SHAFT = "the boot shaft ends inside the shoe of the same boot"
_KNEE = "knee: the thigh trouser leg overlaps the upper end of the shin option, more when bent (rigid pieces)"
KIT_PAIR_OK = {
    **hdk.KIT_PAIR_OK,
    ("boots", "boots", "cross"): (78, _SHAFT),
    ("hero_boots", "hero_boots", "cross"): (83, _SHAFT),
    ("boots", "hero_legs", "cross"): (75, _ANKLE),
    ("hero_boots", "hero_legs", "cross"): (74, _ANKLE),
    ("foot_wraps", "hero_legs", "cross"): (76, _ANKLE),
    ("boots", "hero_legs", "same"): (98, _TROUSER),
    ("hero_boots", "hero_legs", "same"): (99, _TROUSER),
    ("hero_greaves", "hero_legs", "same"): (177, _TROUSER),
    ("hero_legs", "hero_splints", "same"): (109, _TROUSER),
    ("boots", "hero_greaves", "same"): (133, _SEAT),
    ("hero_boots", "hero_greaves", "same"): (114, _SEAT),
    ("boots", "hero_splints", "same"): (287, _SEAT),
    ("hero_boots", "hero_splints", "same"): (220, _SEAT),
    ("hero_greaves", "hero_legs", "cross"): (140, _KNEE),
    ("hero_legs", "hero_splints", "cross"): (107, _KNEE),
}
_WRIST = ("dwarf-specific: the dwarf hand is built around a wrist ball of r 0.09 (hands.py wrist_ball_r), which its own check "
          "contains (handQa.ownWristBall, 0 outside); the shared 0.2 half ball reaches below the taper into the palm. The "
          "wrist joint is covered by the forearm end and the bracer. Hands stay at scale 1.")
ACCEPTED = [
    {"id": f"dwarf-hand-wrist-ball-{side.lower()}", "kind": "jointBall", "module": f"body.{side}Hand.hero_grip",
     "attachment": f"{side}WristRigAttachment", "radius": 0.2, "mode": "half-Y", "samples": 76, "maxOutside": cap,
     "reason": _WRIST} for side, cap in (("Left", 26), ("Right", 27))]
UNRESOLVED = []


def finish_spec(spec):
    """Dwarf wording for the fields the shared orc kit writes; numbers are untouched."""
    spec["race"] = "Dwarf"
    spec["description"] = ("Selectable dwarf heroes (male, one body shape; the thane plus eight kit presets) on the 15-part R15 rig: a "
                           "preset is a recipe of hero garment modules plus role, weaponClass and weaponId; the weapon is not part of the model. DRAFT "
                           "generator output, not production art; unverified in Studio.")
    spec["generator"] = ("tools/gen/characters/heroes.py --race dwarf (+ hero_dwarf.py, hero_dwarf_kit.py, fur.py, hero_body.py, human_people.py, grooves.py, "
                         "orc_variants.py, variant_common.py, hands.py)")
    spec["provenance"] = ("procedural (no external mesh or texture); body from hero_body.py (dwarf row), head and beard "
                          "from human_people.py, reshaped in hero_dwarf.py, hands from hands.py (dwarf preset)")
    spec["fitTransform"]["note"] = "not used by this kit: body, head and hands are authored in the reference part frames"
    spec["fitTransform"]["parts"] = {}
    spec["bodyTypeNote"] = ("Per-part scale table of the dwarf hero (mesh, garments and rig attachments of a part scale "
                            "together). Child origin = parent origin + S_parent*parentAttachment - "
                            "S_child*childAttachment. Studio fit is UNVERIFIED.")
    spec["budgets"]["bodyPartNote"] = f"{MAX_HEAD_TRIS} applies to the head; every other body part is checked against 2000"
    spec["qa"]["faceGrooves"] = {
        "module": f"body.Head.{HEAD}", **GROOVE_QA[HEAD], "vertexToleranceStuds": grooves.TOL,
        "otherFaces": {f"body.Head.{k}": v for k, v in GROOVE_QA.items() if k != HEAD},
        "skinFaceToleranceStuds": grooves.FACE_TOL, "minRecessStuds": grooves.MIN_RECESS,
        "note": "wrinkles are cut into the skull skin (grooves.py), measured against the uncut skin; before bodyScale"}
    spec["qa"]["relaxedVisibility"] = [{
        "style": "hero_legs", "part": "LowerLeg", "minVisibleFraction": TROUSER_VISIBLE, "kitDefault": 0.20,
        "reason": "the dwarf's shin is short: boot shaft and greave or gaiter cover most of the lower trouser leg by design"}]
    spec["qa"]["kitQa"]["detachedPieces"] = [{"style": k, "allowed": n, "reason": why} for k, (n, why) in hdk.BEARD_SLOT["pieces"].items()]
    body = spec["heroBody"]
    body["note"] = ("X/Z authored at final size, height through bodyScale (torso 0.74, upper arms 0.76, forearms 0.64, legs 0.878, feet 0.9, "
                    "head 0.938); "
                    "sizeStuds, centres and attachments in heroBody.parts are BEFORE bodyScale, the final values are "
                    "bodyTypes.hero_dwarf.scaled*; wrist and grip attachments of the hands untouched")
    P = hbd.PROPORTIONS["dwarf"]
    body["jointBallsStuds"] = {"note": "checked at final size (after bodyScale)", "unresolved": [e["id"] for e in UNRESOLVED],
                               "byPart": {g: {n: r for n, r, _m in rows} for g, rows in P["balls"].items()}}


def race_row(H):
    return {
        "kitId": "characters-hero-dwarf-v1", "source": "assets/source/eldoria-hero-dwarf-v1.blend",
        "renderPrefix": "hero_dwarf_v1-", "meshPrefix": "DwarfH_",
        "hands": dict(hands.DWARF, skin_mat=ob.SKIN, skin_tris=1200), "handPose": "grip",
        "register": lambda: register(H), "slots": SLOTS, "skinZoneStyle": tuple(hdk.SHOULDERS), "renderSheets": hdk.render_sheets,
        "bodyType": "hero_dwarf", "proportions": "dwarf",
        "bodyTable": {gen: hbd.PROPORTIONS["dwarf"]["bodyScale"].get(gen, (1.0, 1.0, 1.0)) for gen in
                      ("Head", "UpperTorso", "LowerTorso", "UpperArm", "LowerArm", "UpperLeg", "LowerLeg", "Foot")},
        "crossOk": CROSS_OK, "kitPairOk": KIT_PAIR_OK, "acceptedFindings": ACCEPTED, "unresolvedFailures": UNRESOLVED,
        "acceptedNote": "only the named, capped dwarf findings in qa.acceptedFindings; every other finding is an error",
        "finishSpec": finish_spec,
        "presets": [{
            "id": "hero_dwarf_v1", "name": "Dwarf thane", "role": "hero", "weaponClass": "axe",
            "weaponId": "AxeDwarfBearded", "twoHanded": True, "skin": TONE,
            "recolor": {"OrcV_Iron": "DwarfH_Steel", "OrcV_IronDark": "DwarfH_Bronze", "OrcV_Gold": "DwarfH_Gold",
                        "OrcV_Cloth_Red": "DwarfH_Cloth", "OrcV_Cloth_Dark": "OrcV_LeatherDark",
                        "OrcV_Leather": "DwarfH_Leather", "OrcV_Cloth_Rag": "OrcV_LeatherTan",
                        "Orc_Body_Eye": "DwarfH_EyeWhite", "Orc_Body_Nail": "OrcV_Bone"},
            "body": {"Head": "dwarf_broadnose", "Hand": "hero_grip"},
            "picks": {"shins": "hero_greaves", "footwear": "hero_boots"},  # every other slot: its first option
        }, *hdk.preset_rows()],
    }
