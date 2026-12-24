"""Female ELF hero row for heroes.py --race elf_f: body, face, hair, fit and QA tables. The builders are in hero_elf.py.

An adult woman, slender and noble: shorter than the male elf (skull top about 5.5 studs), narrower shoulders and waist, hips
wider than the waist, a modest bust in the chest relief. Caps are measured on this row; nothing is shared with the male caps.
"""
import math

from mathutils import Vector

import hands
import hero_body as hbd
import hero_elf as E
import human_body as hb
import human_people as hp
import orc_body as ob
import orc_variants as ov
import variant_common as vc

HAIR, HAIR_DARK = "ElfH_HairAuburn", "ElfH_HairAuburnDark"
PALETTE = {HAIR: ((150, 66, 34), 0.0, 0.55), HAIR_DARK: ((122, 52, 28), 0.0, 0.6), "ElfH_Brow": ((74, 36, 24), 0.0, 0.8),
           "ElfH_Lip": ((206, 126, 114), 0.0, 0.55)}


# --------------------------------------------------------------------------- body
def _slim(spec, keys, **more):
    """A male ring table with its widths and depths scaled: keys = (y, width factor, depth factor)."""
    w, d = ([(k[0], k[i]) for k in sorted(keys)] for i in (1, 2))
    rows = [(y, round(x * hp.interp(w, y), 4), round(f * hp.interp(d, y), 4), round(b * hp.interp(d, y), 4))
            for y, x, f, b in spec["rows"]]
    return dict(spec, rows=rows, **more)


_M = E.ELF_M
ELF_F = dict(
    _M,
    chest={"pecs": (-0.120, 0.235, 0.13, 0.150, 0.150), "sternum": (0.012, 0.0, 0.20, 0.050, 0.16),
           "underChest": (0.012, 0.235, -0.09, 0.17, 0.05), "lineaAlba": (0.004, 0.0, -0.40, 0.035, 0.25)},
    pivots={
        ("UpperTorso", "LeftShoulderRigAttachment"): (0.347, -0.178, 0.0),       # shoulder at x -0.625, y 0.42
        ("LeftUpperArm", "LeftShoulderRigAttachment"): (-0.421, -0.029, 0.0),    # local (0.08, 0.39)
        ("LeftUpperArm", "LeftElbowRigAttachment"): (-0.170, -0.115, 0.0),       # local (-0.170, -0.47)
        ("LeftLowerArm", "LeftElbowRigAttachment"): (0.0, 0.113, 0.0),           # local (0, 0.388)
        ("LowerTorso", "LeftHipRigAttachment"): (0.163, 0.0, 0.0),               # hip at x -0.335
    },
    elbow=(-0.170, -0.47),
    waistScale=(0.67, 0.75, 0.76),
    torsoUpper=dict(_M["torsoUpper"], rows=[
        (0.90, 0.215, 0.180, 0.200), (0.849, 0.245, 0.195, 0.220), (0.76, 0.300, 0.205, 0.255),
        (0.70, 0.375, 0.225, 0.295), (0.645, 0.475, 0.245, 0.330), (0.59, 0.585, 0.270, 0.355),
        (0.53, 0.650, 0.295, 0.375), (0.45, 0.668, 0.315, 0.385), (0.34, 0.658, 0.325, 0.380),
        (0.22, 0.613, 0.325, 0.370),
        (0.08, 0.562, 0.315, 0.350), (-0.14, 0.520, 0.290, 0.320), (-0.36, 0.470, 0.275, 0.298),
        (-0.58, 0.448, 0.275, 0.285)]),
    torsoLower=dict(_M["torsoLower"], rows=[
        (0.315, 0.390, 0.230, 0.240), (-0.275, 0.480, 0.255, 0.300), (-0.23, 0.565, 0.305, 0.355),
        (-0.17, 0.612, 0.335, 0.395), (-0.10, 0.628, 0.350, 0.410)]),
    upperArm=_slim(_M["upperArm"], [(-0.5, 0.82, 0.82), (0.0, 0.76, 0.76), (0.39, 0.78, 0.78)]),
    lowerArm=_slim(_M["lowerArm"], [(-0.56, 0.88, 0.88), (0.0, 0.80, 0.80), (0.388, 0.82, 0.82)]),
    upperLeg=_slim(_M["upperLeg"], [(-0.449, 0.90, 0.90), (0.0, 0.95, 0.95), (0.45, 0.95, 0.97)]),
    lowerLeg=_slim(_M["lowerLeg"], [(-0.596, 0.88, 0.88), (0.12, 0.90, 0.90), (0.413, 0.90, 0.90)]),
    foot=_slim(_M["foot"], [(-0.15, 0.88, 0.86), (0.15, 0.90, 0.90)],
               toes=tuple((x * 0.88, rx * 0.88, ry * 0.95) for x, rx, ry in _M["foot"]["toes"]), toeRz=0.080),
    targets=[
        ("deltoid", "UpperArm", 0.39, 0.46, 0.47), ("biceps", "UpperArm", 0.0, 0.377, 0.43),
        ("aboveElbow", "UpperArm", -0.35, 0.32, 0.34), ("forearmBulge", "LowerArm", 0.0, 0.34, 0.38),
        ("elbow", "LowerArm", 0.388, 0.325, 0.345), ("wrist", "LowerArm", -0.532, 0.25, 0.277),
        ("thighTop", "UpperLeg", 0.45, 0.555, 0.62), ("thighMid", "UpperLeg", -0.05, 0.49, 0.54),
        ("knee", "LowerLeg", 0.413, 0.375, 0.40), ("calf", "LowerLeg", 0.12, 0.407, 0.47),
        ("ankle", "LowerLeg", -0.596, 0.257, 0.285),
        ("chest", "UpperTorso", 0.13, 1.16, 0.735), ("hips", "LowerTorso", -0.10, 1.255, 0.76)],
    waistTarget=(0.89, 0.59),
    collar=("LowerArm", -0.56, -0.40, 0.240, 0.268),
    neckMin=0.47,
    footBox=(0.38, 0.79),
    balls={
        "UpperArm": [("Shoulder", 0.15, "full"), ("Elbow", 0.125, "full")], "LowerArm": [("Elbow", 0.125, "full")],
        "UpperLeg": [("Hip", 0.16, "full"), ("Knee", 0.15, "full")],
        "LowerLeg": [("Knee", 0.15, "full"), ("Ankle", 0.105, "half+Y")], "Foot": [("Ankle", 0.10, "half-Y")],
        "UpperTorso": [("Waist", 0.18, "half+Y"), ("Neck", 0.14, "half-Y"), ("Shoulder", 0.12, "half+X")],
        "LowerTorso": [("Hip", 0.16, "half+Y"), ("Waist", 0.18, "half-Y")], "Head": [("Neck", 0.125, "half+Y")]},
    bodyScale={"Head": (0.81, 0.89, 0.87), "UpperTorso": (1.0, 0.99, 1.0), "LowerTorso": (1.0, 0.99, 1.0),
               "UpperArm": (1.0, 0.98, 1.0), "LowerArm": (1.0, 0.98, 1.0),
               "UpperLeg": (1.0, 1.10, 1.0), "LowerLeg": (1.0, 1.10, 1.0)},
)

FACE_F = {
    "kind": "woman", "neck": 1.05, "jaw": 0.05, "jawDrop": 0.022, "chin": 0.022,
    "eye": (1.14, 1.32), "lid": (1.00, 1.30), "browDepth": 1.15, "iris": 1.16, "brow": (0.80, -0.004, 0.0, -0.012), "nose": (0.90, 0.04), "lip": (1.02, 0.72),
    "mouthY": -0.171, "mouthWidth": 0.96, "mouthLine": 0.88, "lashes": True}

# --------------------------------------------------------------------------- hair
HEM = [(0, 0.430), (24, 0.400), (46, 0.300), (62, 0.225), (76, 0.185), (104, 0.185), (120, 0.06), (150, -0.12), (180, -0.16)]
# hanging hair: height, half width, depth in the middle, how much the edges lie further forward
FALL = [(-1.50, 0.27, 0.655, 0.02), (-1.20, 0.35, 0.675, 0.05), (-0.90, 0.410, 0.660, 0.07), (-0.60, 0.430, 0.625, 0.09),
        (-0.30, 0.425, 0.600, 0.15), (0.0, 0.425, 0.565, 0.22), (0.20, 0.430, 0.590, 0.28), (0.34, 0.400, 0.575, 0.28)]


def _fall(y, u, gap=0.0):
    """Point of the hanging hair (see hero_elf._fall), here in soft waves that grow towards the ends."""
    w, z, d = (hp.interp([(k[0], k[i]) for k in FALL], y) for i in (1, 2, 3))
    wave = 0.020 * vc.smoothstep(0.10, -0.60, y)
    return Vector((w * math.sin(u * 1.35) / math.sin(1.35) + wave * math.sin(y * 9.0 + u * 2.0), y,
                   z - d * u * u + gap + 0.6 * wave * math.sin(y * 9.0 + 1.6 + u * 3.0)))


def _plait(g, pts, r, knots, taper=0.0):
    """Plaited strand: plump overlapping locks laid slantwise, alternating left and right of the path."""
    path = [Vector(p) for p in hb._catmull([tuple(p) for p in pts], 4)]
    for k in range(knots):
        t = k / (knots - 1) * (len(path) - 1)
        i = min(int(t), len(path) - 2)
        along = (path[i + 1] - path[i]).normalized()
        p = path[i].lerp(path[i + 1], t - i)
        side = along.cross(Vector((p.x, 0.0, p.z)).normalized()) * (-1) ** k
        rr = r * (1 - taper * k / knots)
        d = along * 1.35 - side * 0.75
        p = p + side * rr * 0.40
        hb.sweep(g, [p - d * rr, p, p + d * rr], [rr * 0.30, rr * 0.82, rr * 0.30], HAIR, segs=6)
    return path


def elf_hair_f(c):
    """Long wavy auburn hair: a plaited crown above the circlet, loose waves to a pointed end between the shoulder blades, one
    plait with a gold clasp down the middle, two soft strands in front of each ear. The ears stay free."""
    g = ob.Geo()
    hp.cap(g, HEM, th=0.056, mat=HAIR, rows=7, segs=26, part=0, groove=0.16, top=0.020)
    low = lambda u: -1.36 + 0.24 * u * u  # noqa: E731
    cols, rows = 11, 9
    outer, inner = [], []
    for i in range(cols):
        u = -1 + 2 * i / (cols - 1)
        y0 = low(u) + 0.012 * math.sin(i * 2.4)
        ys = [y0 + (0.30 - y0) * j / (rows - 1) for j in range(rows)]
        edge = min(1.0, (1 - abs(u)) * 5)
        outer.append([_fall(y, u, 0.012 + 0.022 * edge + 0.010 * math.sin(i * 1.9)) for y in ys])
        inner.append([_fall(y, u, -0.035) for y in ys])
    hp.shell(g, outer, inner, HAIR_DARK, closed=False)
    for k, u in enumerate((-0.86, -0.56, -0.24, 0.24, 0.56, 0.86)):  # broad waves on top of it
        y0 = low(u) - 0.07 - 0.03 * (k % 2)
        ys = [0.30 + (y0 - 0.30) * j / 8 for j in range(9)]
        hb.sweep(g, [_fall(y, u * (1 - 0.10 * j / 8), 0.026) for j, y in enumerate(ys)],
                 [0.040, 0.095, 0.115, 0.120, 0.120, 0.115, 0.095, 0.070, 0.022], HAIR, segs=5, flat=0.38)
    hp.strands(g, HEM, 3, 0.105, 0.028, sweep_deg=0, tail=0.0, span=(20, 112), mat=HAIR)
    hp.strands(g, HEM, 3, 0.105, 0.028, sweep_deg=0, tail=0.0, span=(248, 340), mat=HAIR)
    for s in (1, -1):  # plaited crown, from the parting round to the back
        _plait(g, [hp.skull_pt(y, p * s, 0.106) for p, y in ((6, 0.500), (40, 0.490), (80, 0.480), (125, 0.475), (178, 0.470))],
               0.057, 11)
        for k, (p0, p1, y1, r) in enumerate(((50, 63, -0.40, 0.034), (58, 72, -0.27, 0.026))):  # in front of the ear
            pts = []
            for j in range(8):
                t = j / 7
                y = 0.285 + (y1 - 0.285) * t
                q = hp.skull_pt(max(y, -0.04), (p0 + (p1 - p0) * min(1.0, 2 * t)) * s, 0.030 + 0.008 * math.sin(6 * t + k))
                pts.append(Vector((q.x * (1 - 0.10 * t * t), y, q.z)))
            hb.sweep(g, pts, [r * f for f in (0.4, 0.85, 1.0, 1.05, 1.0, 0.85, 0.60, 0.25)], (HAIR, HAIR_DARK)[k], segs=5)
    path = _plait(g, [_fall(y, 0.0, 0.070) for y in (0.27, 0.05, -0.20, -0.50, -0.80)], 0.074, 10, taper=0.35)
    end = path[-1]
    ob.ellipsoid(g, end, (0.050, 0.045, 0.040), "ElfH_Gold", u=8, v=4)
    hb.sweep(g, [end, end + Vector((0, -0.10, 0.004)), end + Vector((0, -0.22, 0.004))], [0.030, 0.042, 0.006], HAIR, segs=6)
    c.geo.merge(vc.Geo.adopt(g))

    def scalp(y, a):
        side = abs(ov.adiff(a, 0))
        return y >= hp.interp(HEM, side) + 0.06 and not (86 < side < 135 and y < 0.42)  # not the hairline, not the ears

    c.regions.append({"y0": 0.19, "y1": 0.60, "arc": [0, 360], "cx": 0.0, "cz": 0.0, "capTop": True, "capBottom": False,
                      "mask": scalp})  # the scalp; the hanging part is loose


# --------------------------------------------------------------------------- tables
FIT_F = {
    "gorgetWide": [(0.36, 0.53), (0.59, 0.47), (0.69, 0.40), (0.84, 0.285)],
    "gorgetDeep": {1: [(0.36, 0.420), (0.52, 0.375), (0.62, 0.305), (0.70, 0.260), (0.84, 0.225)],
                   -1: [(0.50, 0.435), (0.59, 0.400), (0.69, 0.325), (0.84, 0.250)]},
    "pauldron": (0.244, 0.258), "pauldronTop": (0.85, 0.44), "skirt": (0.64, 0.42, -0.70), "circletTight": 0.014,
    "cuirass": (-0.67, 0.18, -0.695, -0.635, -0.77), "beltSlit": 0.018,
}
SLOTS = [dict(s, options=["elf_hair_f"]) if s["slot"] == "hair" else s for s in E.SLOTS]
_RIGID = "rigid pieces without joint relief or cloth simulation"
CROSS_OK = {  # measured on the female build (standing and bent maximum), not taken from the male
    ("elf_gorget", "elf_pauldrons"): (100, "the sides of the collar end under the pauldrons; more in the bent pose"),
    ("elf_cuirass", "elf_pauldrons"): (199, f"the pauldrons overlap the cuirass top at the arm hole by design ({_RIGID})"),
    ("elf_cuirass", "elf_skirt"): (14, "the leaf points of breast and back plate reach the skirt waist"),
}
KIT_PAIR_OK = {
    ("elf_boots", "elf_greaves", "same"): (124, "shin plate over the boot shaft: both are seated in the leg, so their buried "
                                                "walls and rims cross inside the solid"),
    ("elf_boots", "elf_boots", "cross"): (59, "the boot shaft ends inside the shoe of the same boot"),
}
HANDS_F = dict(hands.ELF, collar=tuple(round(v * 0.94, 4) for v in hands.ELF["collar"]),
               finger_radii=[0.034, 0.036, 0.034, 0.029], finger_length=0.42, thumb_radius=0.038)
ACCEPTED = [dict(a, maxOutside=cap) for a, cap in zip(E.ACCEPTED, (67, 63))]



def chest_coverage(spec):
    """Lowest skin height, measured on the built torso: everything below the neck base is cloth, so neither plate edge nor waist can show skin."""
    lowest = {}
    for part, geo in (("UpperTorso", hbd.build_upper_torso("elf_f")), ("LowerTorso", hbd.build_lower_torso("elf_f"))):
        ys = [min(geo.verts[i].y for i in f) for f, m in zip(geo.faces, geo.mats) if m == ELF_F["skin"]]
        lowest[part] = round(min(ys), 4) if ys else None
    spec["qa"]["chestCoverage"] = {
        "note": "part-local studs before bodyScale; lowest edge of a skin-coloured torso face (None: no skin face on the part). "
                "The plate edges are the declared ones of the builders",
        "lowestSkinY": lowest, "shoulderPivotY": 0.42, "cuirassTopY": 0.50,
        "gorgetLowerEdgeY": {"front": 0.39, "back": 0.56, "sides": 0.69}}


ROW_F = {
    "extraSpec": chest_coverage,
    "proportions": "elf_f", "bodyType": "hero_elf_f", "body": ELF_F, "face": FACE_F, "fit": FIT_F, "headStyle": "elf_woman",
    "hair": ("elf_hair_f", "long wavy auburn hair with a plaited crown and a clasped plait, ears free", elf_hair_f),
    "palette": PALETTE,
    "kitId": "characters-hero-elf-f-v1", "source": "assets/source/eldoria-hero-elf-f-v1.blend",
    "presetId": "hero_elf_f_v1", "presetName": "Elf blade lady", "meshPrefix": "ElfHF_",
    "hands": HANDS_F, "slots": SLOTS, "crossOk": CROSS_OK, "kitPairOk": KIT_PAIR_OK, "accepted": ACCEPTED,
    "sexWord": "female", "files": "hero_elf_f.py, hero_elf.py", "rowFile": "hero_elf_f.py",
    "scaleWords": "torso 0.99, arms 0.98, legs 1.10, head 0.81 x 0.89 x 0.87",
}
