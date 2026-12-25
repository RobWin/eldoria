"""Female ELF hero row for heroes.py --race elf_f: body, face, hair, fit, kit and QA tables. The builders are in hero_elf.py and hero_elf_kit.py.

All numbers are her own (frozen); only the builders come from the male module. An adult woman, slender
and noble: shorter than the male elf (skull top about 5.5 studs), narrower shoulders and waist, hips wider than
the waist, a modest bust in the chest relief. Proportions follow a slim adult human (final studs above the sole): hip joint 2.80
(0.51 of the height), knee 1.59, shoulder joint 4.28, open finger tips 1.86. Caps are measured on this row; nothing is shared with the male caps.
"""
import math

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

import hands
import hero_body as hbd
import hero_elf as E
import hero_elf_kit as K
import human_body as hb
import human_people as hp
import orc_body as ob
import orc_variants as ov
import variant_common as vc

STUD = vc.STUD_M  # metres per stud in the built scene

HAIR, HAIR_DARK = "ElfH_HairAuburn", "ElfH_HairAuburnDark"
PALETTE = {HAIR: ((150, 66, 34), 0.0, 0.55), HAIR_DARK: ((122, 52, 28), 0.0, 0.6), "ElfH_Brow": ((74, 36, 24), 0.0, 0.8),
           "ElfH_Lip": ((206, 126, 114), 0.0, 0.55),
           # garment colours of her own presets; the shared kit colours are in hero_elf_kit.PALETTE
           "ElfH_Rose": ((170, 86, 98), 0.0, 0.75), "ElfH_Lilac": ((150, 128, 182), 0.0, 0.75), "ElfH_Sage": ((134, 152, 116), 0.0, 0.8),
           "ElfH_Pearl": ((164, 168, 184), 0.0, 0.8), "ElfH_Honey": ((206, 160, 84), 0.0, 0.55), "ElfH_Sea": ((58, 128, 134), 0.0, 0.75),
           "ElfH_HairHoney": ((196, 146, 78), 0.0, 0.55), "ElfH_HairHoneyDark": ((160, 114, 58), 0.0, 0.6),
           "ElfH_Berry": ((94, 40, 62), 0.0, 0.75)}


# --------------------------------------------------------------------------- body
ELF_F = {  # complete own table: nothing is read from ELF_M, so the male can change without touching her
    "skin": ob.SKIN, "dark": ob.DARK, "nail": ob.NAIL,
    "hunch": 0.0,
    "chest": {
        "pecs": (-0.12, 0.23, 0.21, 0.15, 0.18), "sternum": (0.012, 0.0, 0.28, 0.05, 0.19),
        "underChest": (0.012, 0.23, -0.05, 0.17, 0.06), "lineaAlba": (0.004, 0.0, -0.4, 0.035, 0.25)},
    "underlayer": ("OrcV_Cloth_Dark", 0.80),
    "sleeves": "OrcV_Cloth_Dark",
    "hose": "OrcV_Cloth_Dark",
    "pivots": {  # shoulder at x -0.61, y 0.562; arm-local shoulder (0.08, 0.39), elbow (-0.19, -0.47) and (0, 0.388); hip x -0.335
        ("UpperTorso", "LeftShoulderRigAttachment"): (0.362, -0.036, 0.0),
        ("LeftUpperArm", "LeftShoulderRigAttachment"): (-0.421, -0.029, 0.0),
        ("LeftUpperArm", "LeftElbowRigAttachment"): (-0.19, -0.115, 0.0),
        ("LeftLowerArm", "LeftElbowRigAttachment"): (0.0, 0.113, 0.0), ("LowerTorso", "LeftHipRigAttachment"): (0.163, 0.0, 0.0)},
    "shoulder": (0.08, 0.39),
    "elbow": (-0.19, -0.47),
    "waistScale": (0.64, 0.73, 0.74),
    "torsoUpper": dict(segs=26, e=2.15, dense=0.15, bottom=-1.02, top=0.935, sub=[0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0], rows=[
        (0.9, 0.212, 0.18, 0.2), (0.849, 0.245, 0.19, 0.22), (0.8, 0.365, 0.205, 0.255), (0.76, 0.49, 0.225, 0.29),
        (0.715, 0.62, 0.255, 0.325), (0.66, 0.65, 0.282, 0.355), (0.58, 0.655, 0.308, 0.372), (0.47, 0.644, 0.312, 0.38),
        (0.34, 0.622, 0.322, 0.376), (0.2, 0.585, 0.322, 0.363), (0.04, 0.536, 0.31, 0.343), (-0.16, 0.493, 0.287, 0.315),
        (-0.36, 0.452, 0.272, 0.294), (-0.58, 0.43, 0.27, 0.282)]),
    "torsoLower": dict(segs=26, e=2.15, dense=0.15, bottom=-0.285, top=0.33, rows=[
        (0.315, 0.37, 0.225, 0.235), (-0.275, 0.48, 0.255, 0.3), (-0.23, 0.555, 0.305, 0.355), (-0.17, 0.595, 0.33, 0.388),
        (-0.1, 0.607, 0.343, 0.402)]),
    "upperArm": dict(segs=20, e=2.05, top=0.585, bottom=-0.768, sub=[0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0], rows=[
        (0.56, 0.0936, 0.0936, 0.0936), (0.522, 0.1583, 0.1622, 0.1622), (0.468, 0.2073, 0.2112, 0.2112),
        (0.39, 0.2301, 0.234, 0.234), (0.22, 0.216, 0.2198, 0.2198), (0.0, 0.1885, 0.19, 0.1938),
        (-0.2, 0.1725, 0.1788, 0.1764), (-0.35, 0.1604, 0.1668, 0.1668), (-0.47, 0.1592, 0.1657, 0.1657),
        (-0.591, 0.1378, 0.1427, 0.1427), (-0.684, 0.0943, 0.0984, 0.0984), (-0.735, 0.0574, 0.0574, 0.0574)]),
    "lowerArm": dict(segs=20, e=2.05, top=0.772, bottom=-0.585, sub=[0, 0, 0, 1, 1, 1, 1, 0, 0], rows=[
        (0.729, 0.0574, 0.0574, 0.0574), (0.661, 0.0968, 0.1, 0.1), (0.538, 0.1394, 0.146, 0.146),
        (0.388, 0.1624, 0.1689, 0.1689), (0.2, 0.1766, 0.1831, 0.1831), (0.0, 0.1696, 0.176, 0.176),
        (-0.18, 0.1569, 0.1651, 0.1651), (-0.36, 0.1379, 0.1499, 0.1499), (-0.46, 0.1281, 0.1402, 0.1402),
        (-0.56, 0.1232, 0.1373, 0.1373)]),
    "upperLeg": dict(segs=20, e=2.05, top=0.738, bottom=-0.638, sub=[0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0], rows=[
        (0.704, 0.114, 0.1164, 0.1212), (0.645, 0.19, 0.1988, 0.2037), (0.565, 0.2517, 0.2667, 0.2716),
        (0.45, 0.2774, 0.3055, 0.3104), (0.2, 0.2707, 0.2925, 0.2973), (-0.05, 0.2456, 0.255, 0.2597),
        (-0.25, 0.2167, 0.2305, 0.2305), (-0.449, 0.1908, 0.2025, 0.2025), (-0.533, 0.1602, 0.1692, 0.1692),
        (-0.584, 0.108, 0.1134, 0.1134), (-0.617, 0.054, 0.0567, 0.0567)]),
    "lowerLeg": dict(segs=20, e=2.05, top=0.707, bottom=-0.654, sub=[0, 0, 0, 0, 1, 1, 0, 0, 0, 0], rows=[
        (0.665, 0.072, 0.0738, 0.0738), (0.598, 0.126, 0.1314, 0.1314), (0.511, 0.171, 0.18, 0.18),
        (0.413, 0.1872, 0.198, 0.198), (0.3, 0.1908, 0.1998, 0.2034), (0.12, 0.2034, 0.2034, 0.2448),
        (-0.1, 0.1841, 0.1841, 0.2127), (-0.3, 0.1492, 0.1563, 0.1634), (-0.5, 0.1289, 0.1412, 0.1412),
        (-0.596, 0.1285, 0.1443, 0.1408), (-0.633, 0.1056, 0.1197, 0.1144)]),
    "foot": dict(segs=22, e=2.3, dense=0.0, bottom=-0.156, top=0.19, sub=1, toeSink=0.45, toeRz=0.08, rows=[
        (0.15, 0.0945, 0.1035, 0.1035), (0.106, 0.1211, 0.1359, 0.1359), (0.03, 0.1499, 0.2829, 0.2033),
        (-0.04, 0.1739, 0.4373, 0.2493), (-0.11, 0.1818, 0.4803, 0.2683), (-0.15, 0.1602, 0.4472, 0.2494)],
        toes=((0.13904, 0.06688, 0.056999999999999995), (0.04752, 0.0484, 0.04939999999999999),
            (-0.03168, 0.044000000000000004, 0.04655), (-0.09856000000000001, 0.03872, 0.042749999999999996),
            (-0.14784, 0.0352, 0.0399))),
    "targets": [
        ("deltoid", "UpperArm", 0.39, 0.46, 0.47), ("biceps", "UpperArm", 0.0, 0.377, 0.43),
        ("aboveElbow", "UpperArm", -0.35, 0.32, 0.34), ("forearmBulge", "LowerArm", 0.0, 0.34, 0.38),
        ("elbow", "LowerArm", 0.388, 0.325, 0.345), ("wrist", "LowerArm", -0.532, 0.25, 0.277),
        ("thighTop", "UpperLeg", 0.45, 0.555, 0.62), ("thighMid", "UpperLeg", -0.05, 0.49, 0.54),
        ("knee", "LowerLeg", 0.413, 0.375, 0.4), ("calf", "LowerLeg", 0.12, 0.407, 0.47),
        ("ankle", "LowerLeg", -0.596, 0.257, 0.285), ("chest", "UpperTorso", 0.21, 1.175, 0.75),
        ("hips", "LowerTorso", -0.1, 1.214, 0.745)],
    "waistTarget": (0.85, 0.574),
    "collar": ("LowerArm", -0.56, -0.4, 0.24, 0.268),
    "neckMin": 0.47,
    "footBox": (0.38, 0.79),
    "balls": {
        "UpperArm": [("Shoulder", 0.15, "full"), ("Elbow", 0.125, "full")], "LowerArm": [("Elbow", 0.125, "full")],
        "UpperLeg": [("Hip", 0.16, "full"), ("Knee", 0.15, "full")],
        "LowerLeg": [("Knee", 0.15, "full"), ("Ankle", 0.105, "half+Y")], "Foot": [("Ankle", 0.1, "half-Y")],
        "UpperTorso": [("Waist", 0.18, "half+Y"), ("Neck", 0.14, "half-Y"), ("Shoulder", 0.12, "half+X")],
        "LowerTorso": [("Hip", 0.16, "half+Y"), ("Waist", 0.18, "half-Y")], "Head": [("Neck", 0.119, "half+Y")]},
    "ballsAtScale": True,
    "bodyScale": {
        "Head": (0.77, 0.8455, 0.8265), "UpperTorso": (1.0, 0.817, 1.0), "LowerTorso": (1.0, 0.817, 1.0),
        "UpperArm": (1.0, 1.055, 1.0), "LowerArm": (1.0, 0.797, 1.0), "UpperLeg": (1.0, 1.316, 1.0), "LowerLeg": (1.0, 1.316, 1.0)},
}

FACE_F = {
    "kind": "woman", "neck": 1.105, "jaw": 0.05, "jawDrop": 0.022, "chin": 0.022,
    "eye": (1.14, 1.32), "lid": (1.00, 1.30), "browDepth": 1.15, "iris": 1.16, "brow": (0.80, -0.004, 0.0, -0.012), "nose": (0.90, 0.04), "lip": (1.02, 0.72),
    "mouthY": -0.171, "mouthWidth": 0.96, "mouthLine": 0.88, "lashes": True}

# --------------------------------------------------------------------------- hair
HEM = [(0, 0.430), (24, 0.400), (46, 0.300), (62, 0.225), (76, 0.185), (104, 0.185), (120, 0.06), (150, -0.12), (180, -0.16)]
# hanging hair: height, half width, depth in the middle, how much the edges lie further forward
FALL = [(-1.50, 0.27, 0.705, 0.02), (-1.20, 0.35, 0.722, 0.05), (-0.90, 0.410, 0.712, 0.07), (-0.60, 0.430, 0.678, 0.09),
        (-0.30, 0.425, 0.632, 0.15), (0.0, 0.425, 0.575, 0.22), (0.20, 0.430, 0.590, 0.28), (0.34, 0.400, 0.575, 0.28)]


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
    "gorgetWide": [(0.44, 0.52), (0.64, 0.47), (0.735, 0.40), (0.88, 0.275)],
    "gorgetDeep": {1: [(0.44, 0.462), (0.58, 0.420), (0.67, 0.347), (0.745, 0.285), (0.88, 0.240)],
                   -1: [(0.55, 0.455), (0.64, 0.425), (0.735, 0.355), (0.88, 0.275)]},
    "gorget": (0.735, 0.870, 0.26, 0.16), "gorgetRims": ((0.720, 0.768), (0.843, 0.892)),
    "pauldron": (0.252, 0.260), "pauldronTop": (0.645, 0.30, 0.36), "pauldronLeaves": ((0.10, 0.44, 0.24), (0.29, 0.21)),
    "pauldronVein": 0.56, "skirt": (0.63, 0.42, -1.00), "tassets": (-0.86, -0.13), "circletTight": 0.014,
    "cuirass": (-0.72, 0.16, -0.750, -0.678, -0.83), "cuirassTop": (0.60, 0.18, 0.550, 0.617), "leaf": (1.05, 0.045),
    "beltHalf": 0.103, "clasp": ((0.151, 0.155), (0.061, 0.062)), "beltSlit": 0.018,
}
SLOTS = [
    {"slot": "hair", "options": ["elf_hair_f"]},
    {"slot": "helm", "options": ["elf_circlet"]},
    {"slot": "collar", "options": ["elf_gorget"]},
    {"slot": "chest", "options": ["elf_cuirass"]},
    {"slot": "shoulders", "options": ["elf_pauldrons"]},
    {"slot": "forearms", "options": ["elf_bracers"]},
    {"slot": "skirt", "options": ["elf_skirt"]},
    {"slot": "tassets", "options": ["elf_tassets"]},
    {"slot": "belt", "options": ["elf_belt"]},
    {"slot": "shins", "options": ["elf_greaves", None], "bulkCap": {"LowerLeg": 0.1}},
    {"slot": "footwear", "options": ["elf_boots", "foot_wraps"], "bulkCap": {"LowerLeg": 0.08, "Foot": 0.18}},
]
_RIGID = "rigid pieces without joint relief or cloth simulation"
CROSS_OK = {  # measured on the female build (standing and bent maximum), not taken from the male
    ("elf_gorget", "elf_pauldrons"): (130, "the sides of the collar end under the pauldrons; more with a raised arm (bent pose)"),
    ("elf_cuirass", "elf_pauldrons"): (240, f"the pauldrons overlap the cuirass top at the arm hole by design ({_RIGID})"),
    ("elf_cuirass", "elf_skirt"): (10, "the leaf points of breast and back plate reach the skirt waist"),
}
KIT_PAIR_OK = {
    ("elf_boots", "elf_greaves", "same"): (125, "shin plate over the boot shaft: both are seated in the leg, so their buried "
                                                "walls and rims cross inside the solid"),
    ("elf_boots", "elf_boots", "cross"): (58, "the boot shaft ends inside the shoe of the same boot"),
}
HANDS_F = dict(hands.ELF, collar=tuple(round(v * 0.94, 4) for v in hands.ELF["collar"]),
               finger_radii=[0.034, 0.036, 0.034, 0.029], finger_length=0.42, thumb_radius=0.038, wrist_end=(0.116, 0.130),
               clamp_fade=0.12)  # margin under heroes.WRIST_STEP
ACCEPTED = [dict(a, maxOutside=cap) for a, cap in zip(E.ACCEPTED, (63, 60))]

SHOULDER_Y = round(0.598 + ELF_F["pivots"]["UpperTorso", "LeftShoulderRigAttachment"][1], 4)  # 0.598: reference rig


def chest_coverage(spec):
    """Lowest skin height, measured on the built torso: everything below the neck base is cloth, so neither plate edge nor waist can show skin."""
    lowest = {}
    low, _top, tip, back = FIT_F["gorget"]
    for part, geo in (("UpperTorso", hbd.build_upper_torso("elf_f")), ("LowerTorso", hbd.build_lower_torso("elf_f"))):
        ys = [min(geo.verts[i].y for i in f) for f, m in zip(geo.faces, geo.mats) if m == ELF_F["skin"]]
        lowest[part] = round(min(ys), 4) if ys else None
    spec["qa"]["chestCoverage"] = {
        "note": "part-local studs before bodyScale; lowest edge of a skin-coloured torso face (None: no skin face on the part). "
                "The plate edges and the pivot are read from FIT_F and the pivot table",
        "lowestSkinY": lowest, "shoulderPivotY": SHOULDER_Y, "cuirassTopY": FIT_F["cuirassTop"][0],
        "gorgetLowerEdgeY": {"front": round(low - tip, 4), "back": round(low - back, 4), "sides": low},
        "outfitNote": f"measured on the built scene, one preset per outfit: level rays from all sides to the torso axis, hips to neck base (y {NECK_BASE}); "
                      "what is hit first (back pieces, arms and head left out). ClothBody is the cloth-coloured torso, not skin",
        "outfits": outfit_coverage(spec)}


NECK_BASE = 0.80  # part-local height up to which every outfit must hide torso skin (the lowest collar ends at 0.87)


def outfit_coverage(spec):
    """Looks at the built torso of one preset per outfit from all sides, level, from the hips to the neck base: what is seen first?"""
    rows, picks = {}, spec["kit"]["presetPicks"]
    for rid, p in picks.items():
        col = bpy.data.collections.get(f"VARIANT | {rid}")
        if p["torso"] in rows or col is None:
            continue
        verts, faces, kind = [], [], []
        for o in col.objects:
            if o["eldoria_part"] not in ("UpperTorso", "LowerTorso") or o["eldoria_slot"] == "back":
                continue
            n, body = len(verts), o["eldoria_module"].startswith("body.")
            verts += [o.matrix_world @ v.co for v in o.data.vertices]
            faces += [[n + i for i in f.vertices] for f in o.data.polygons]
            kind += [("skin" if o.data.materials[f.material_index].name in (ELF_F["skin"], ELF_F["dark"]) else "cloth") if body else "garment"
                     for f in o.data.polygons]
        tree = BVHTree.FromPolygons(verts, faces)
        upper = next(o for o in col.objects if o["eldoria_module"].startswith("body.UpperTorso"))
        axis, k = upper.matrix_world.translation, upper.matrix_world.to_scale().z * STUD
        top = max((upper.matrix_world @ v.co).z for v in upper.data.vertices)  # the upper edge of the torso loft
        lo, hi = top - (ELF_F["torsoUpper"]["top"] + 1.20) * k, top - (ELF_F["torsoUpper"]["top"] - NECK_BASE) * k
        seen = {"garment": 0, "cloth": 0, "skin": 0}
        for i in range(40):
            z = lo + (hi - lo) * i / 39
            for a in range(0, 360, 6):
                d = Vector((math.sin(math.radians(a)), -math.cos(math.radians(a)), 0.0))
                hit = tree.ray_cast(Vector((axis.x, axis.y, z)) + d * 2.0, -d)
                if hit[2] is not None:
                    seen[kind[hit[2]]] += 1
        rows[p["torso"]] = {"preset": rid, "raysGarment": seen["garment"], "raysClothBody": seen["cloth"], "raysSkin": seen["skin"]}
    return rows


# --------------------------------------------------------------------------- kit (outfits, heads and presets; builders in hero_elf_kit.py)
KIT_FIT = {  # same keys as hero_elf_kit.FIT_M, on top of FIT_F
    "row": "elf_f",
    "top": (0.60, 0.21),
    "cowl": {"gorgetDeep": {1: FIT_F["gorgetDeep"][1], -1: [(0.55, 0.440), (0.64, 0.405), (0.735, 0.340), (0.88, 0.275)]},
             "gorget": (0.66, 0.90, 0.12, 0.25)},
    "robeCollar": {"gorget": (0.645, 0.935, 0.12, -0.06)},
    "leafCollar": {"gorget": (0.68, 0.895, 0.10, 0.06)}, "wardenCollar": {"gorget": (0.67, 0.900, 0.06, 0.04)},
    "leafHalf": 0.180, "shoulderLeaf": 0.108,
    "tails": [(-1.30, 0.72, 0.50, 0.55), (-0.95, 0.675, 0.475, 0.51), (-0.42, 0.66, 0.44, 0.46)],
    "robe": [(-3.00, 0.86, 0.71, 0.68), (-2.20, 0.79, 0.58, 0.61), (-1.30, 0.72, 0.50, 0.545), (-0.95, 0.68, 0.475, 0.51), (-0.42, 0.655, 0.44, 0.46)],
    "cloak": [(-3.10, 0.70, 0.87), (-1.90, 0.64, 0.74), (-0.90, 0.57, 0.61), (0.10, 0.52, 0.500), (0.62, 0.465, 0.450)],
    "brooch": (0.36, 0.53),
    "quiver": ((0.37, -0.66, 0.550), (0.54, 0.56, 0.580), 0.115),
    "strapBack": [(0.40, 136), (0.08, 147), (-0.24, 174), (-0.48, 232), (-0.66, 286)],  # steeper than his: passes below the wavy hair
    "hoodSections": K.FIT_M["hoodSections"], "hoodLow": -0.60, "hoodCowl": (-0.75, -0.50, 0.500, 0.450),
    "hem": HEM, "hairMats": (HAIR, HAIR_DARK),
    "tail": K.FIT_M["tail"], "backPlait": K.FIT_M["backPlait"],
}
# caps: the largest value measured on her own build, standing or bent (heroes.py --race elf_f --report-only)
KIT_CROSS_OK = {
    ("barkwarden_belt", "barkwarden_guards"): (66, K._HIP),
    ("barkwarden_guards", "barkwarden_skirt"): (4, K._HIP),
    ("leafweave_belt", "leafweave_guards"): (10, K._HIP),
    ("moonweave_belt", "moonweave_sleeves"): (22, K._HIP),
    ("moonweave_sleeves", "moonweave_tails"): (18, K._HIP),
    ("strider_belt", "strider_guards"): (18, K._HIP),
    ("strider_guards", "strider_tails"): (30, K._HIP),
}
KIT_PAIRS = {
    ("barkwarden_clasps", "barkwarden_shoulders", "cross"): (85, K._ARMHOLE),
    ("barkwarden_clasps", "elf_hood", "cross"): (130, K._HOOD),
    ("barkwarden_coat", "barkwarden_shoulders", "cross"): (46, K._ARMHOLE),
    ("barkwarden_coat", "elf_hood", "cross"): (6, K._HOOD),
    ("barkwarden_collar", "barkwarden_shoulders", "cross"): (69, K._ARMHOLE),
    ("barkwarden_collar", "elf_hood", "cross"): (516, K._HOOD),
    ("barkwarden_leaves", "barkwarden_shoulders", "cross"): (12, K._ARMHOLE),
    ("barkwarden_shoulders", "elf_hood", "cross"): (68, K._RAISED),
    ("elf_boots", "elf_gaiters", "same"): (64, K._TOP),
    ("elf_braid_band", "elf_braids", "same"): (614, K._WORN),
    ("elf_circlet", "elf_hair_f", "same"): (383, K._WORN),
    ("elf_cuirass", "elf_hood", "cross"): (47, K._HOOD),
    ("elf_gorget", "elf_hood", "cross"): (715, K._HOOD),
    ("elf_hood", "elf_hood_hair", "same"): (4, K._WORN),
    ("elf_hood", "elf_pauldrons", "cross"): (66, K._RAISED),
    ("elf_hood", "leafweave_collar", "cross"): (555, K._HOOD),
    ("elf_hood", "leafweave_shoulders", "cross"): (58, K._RAISED),
    ("elf_hood", "leafweave_tunic", "cross"): (10, K._HOOD),
    ("elf_hood", "moonweave_collar", "cross"): (585, K._HOOD),
    ("elf_hood", "moonweave_petals", "cross"): (29, K._HOOD),
    ("elf_hood", "moonweave_shoulders", "cross"): (58, K._RAISED),
    ("elf_hood", "moonweave_tunic", "cross"): (18, K._HOOD),
    ("elf_hood", "strider_clasp", "cross"): (76, K._HOOD),
    ("elf_hood", "strider_cowl", "cross"): (510, K._HOOD),
    ("elf_hood", "strider_shoulders", "cross"): (66, K._RAISED),
    ("leafweave_collar", "leafweave_shoulders", "cross"): (84, K._ARMHOLE),
    ("leafweave_leaves", "leafweave_shoulders", "cross"): (4, K._ARMHOLE),
    ("leafweave_shoulders", "leafweave_tunic", "cross"): (40, K._ARMHOLE),
    ("moonweave_collar", "moonweave_shoulders", "cross"): (71, K._ARMHOLE),
    ("moonweave_petals", "moonweave_shoulders", "cross"): (106, K._ARMHOLE),
    ("moonweave_shoulders", "moonweave_sleeves", "cross"): (87, K._ELBOW),
    ("moonweave_shoulders", "moonweave_tunic", "cross"): (132, K._ARMHOLE),
    ("strider_clasp", "strider_shoulders", "cross"): (59, K._ARMHOLE),
    ("strider_cowl", "strider_shoulders", "cross"): (70, K._ARMHOLE),
    ("strider_jerkin", "strider_shoulders", "cross"): (108, K._ARMHOLE),
    ("strider_quiver", "strider_shoulders", "cross"): (16, K._ARMHOLE),
}
KIT_PALETTES = {**K.PALETTES,
    "moon": {"OrcV_Cloth_Red": "ElfH_Lichen", "OrcV_Cloth_Green": "ElfH_Lilac", "OrcV_Cloth_Dark": "ElfH_Night", "OrcV_Leather": "ElfH_LeatherGrey",
              "OrcV_LeatherDark": "ElfH_Slate", "OrcV_LeatherTan": "ElfH_Birch", "OrcV_Cloth_Rag": "ElfH_LeatherGrey", "OrcV_Gold": "ElfH_Silver", "OrcV_Iron": "ElfH_LeatherGrey", "OrcV_IronDark": "ElfH_Silver", E.GEM: "ElfH_Violet"},
    "rose": {"OrcV_Cloth_Red": "ElfH_Rose", "OrcV_Cloth_Green": "ElfH_Bramble", "OrcV_Cloth_Dark": "ElfH_Bark", "OrcV_Leather": "ElfH_Chestnut",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Straw", "OrcV_Cloth_Rag": "ElfH_Chestnut", "OrcV_Gold": "ElfH_LeafGold", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_Bronze", E.GEM: "ElfH_Ruby"},
    "sage": {"OrcV_Cloth_Red": "ElfH_Sage", "OrcV_Cloth_Green": "ElfH_Pine", "OrcV_Cloth_Dark": "ElfH_Under", "OrcV_Leather": "ElfH_Leather",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Straw", "OrcV_Cloth_Rag": "ElfH_Leather", "OrcV_Gold": "ElfH_Bronze", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_Bronze"},
    "heath": {"OrcV_Cloth_Red": "ElfH_Amber", "OrcV_Cloth_Green": "ElfH_Berry", "OrcV_Cloth_Dark": "ElfH_Bark", "OrcV_Leather": "ElfH_LeatherDark",
              "OrcV_LeatherDark": "ElfH_Bark", "OrcV_LeatherTan": "ElfH_Straw", "OrcV_Cloth_Rag": "ElfH_LeatherDark", "OrcV_Gold": "ElfH_Bronze", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_Bronze"},
    "tide": {"OrcV_Cloth_Red": "ElfH_Sea", "OrcV_Cloth_Green": "ElfH_Lichen", "OrcV_Cloth_Dark": "ElfH_Night", "OrcV_Leather": "ElfH_LeatherGrey",
              "OrcV_LeatherDark": "ElfH_Slate", "OrcV_LeatherTan": "ElfH_Birch", "OrcV_Cloth_Rag": "ElfH_LeatherGrey", "OrcV_Gold": "ElfH_Silver", "OrcV_Iron": "ElfH_LeatherGrey", "OrcV_IronDark": "ElfH_Silver", E.GEM: "ElfH_Blue"},
    "ember": {"OrcV_Cloth_Red": "ElfH_Russet", "OrcV_Cloth_Green": "ElfH_Amber", "OrcV_Cloth_Dark": "ElfH_Berry", "OrcV_Leather": "ElfH_Chestnut",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Straw", "OrcV_Cloth_Rag": "ElfH_Chestnut", "OrcV_Gold": "ElfH_LeafGold", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_LeafGold", E.GEM: "ElfH_Ruby"},
    "dove": {"OrcV_Cloth_Red": "ElfH_Birch", "OrcV_Cloth_Green": "ElfH_Sage", "OrcV_Cloth_Dark": "ElfH_Slate", "OrcV_Leather": "ElfH_PaleBark",
              "OrcV_LeatherDark": "ElfH_BarkGrey", "OrcV_LeatherTan": "ElfH_Lichen", "OrcV_Cloth_Rag": "ElfH_PaleBark", "OrcV_Gold": "ElfH_LeafGold", "OrcV_Iron": "ElfH_PaleBark", "OrcV_IronDark": "ElfH_Bark", E.GEM: "ElfH_Violet"},
    "ivy": {"OrcV_Cloth_Red": "ElfH_Fern", "OrcV_Cloth_Green": "ElfH_Pine", "OrcV_Cloth_Dark": "ElfH_Under", "OrcV_Leather": "ElfH_Bark",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Sage", "OrcV_Cloth_Rag": "ElfH_Bark", "OrcV_Gold": "ElfH_LeafGold", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_Bronze"},
}
KIT_ROWS = [  # columns as hero_elf_kit.ROWS; every head and outfit twice, no combination of the two twice
    ("elf_f_moonblade_v1", "Moon Blade", ("sword", "SwordElfLeafBlade"), "elf_pale", "moon", "Black", "braids", "leafweave", "elf_gaiters", "elf_boots"),
    ("elf_f_rosethorn_v1", "Rose Thorn", ("dagger", "DaggerElfThorn"), "elf_tan", "rose", "Chestnut", "hood", "leafweave", "elf_gaiters", "elf_boots"),
    ("elf_f_wildwalker_v1", "Wild Walker", ("sword", "SwordElfShort"), "elf_fair", "sage", None, "tied", "strider", "elf_gaiters", "elf_boots"),
    ("elf_f_sparrowhawk_v1", "Sparrowhawk", ("spear", "SpearElf"), "elf_deep", "heath", "Black", "braids", "strider", "elf_gaiters", "elf_boots"),
    ("elf_f_tidecaller_v1", "Tide Caller", ("dagger", "DaggerElf"), "elf_tan", "tide", "Silver", "circlet", "moonweave", "elf_gaiters", "elf_boots"),
    ("elf_f_embersage_v1", "Ember Sage", ("hammer", "HammerElfOakmace"), "elf_pale", "ember", "Copper", "hood", "moonweave", "elf_gaiters", "elf_boots"),
    ("elf_f_doveguard_v1", "Dove Guard", ("spear", "SpearElf"), "elf_deep", "dove", "Silver", "circlet", "barkwarden", "elf_greaves", "foot_wraps"),
    ("elf_f_ivyguard_v1", "Ivy Guard", ("sword", "SwordElfLeafBlade"), "elf_fair", "ivy", "Honey", "tied", "barkwarden", "elf_gaiters", "elf_boots"),
]
KIT_F = {"fit": KIT_FIT, "crossOk": KIT_CROSS_OK, "pairOk": KIT_PAIRS, "rows": KIT_ROWS, "palettes": KIT_PALETTES, "sheets": "elf-f-variants",
         "headWords": {"circlet": "long wavy hair with a plaited crown and a gold circlet"}}


ROW_F = {
    "extraSpec": chest_coverage,
    "proportions": "elf_f", "bodyType": "hero_elf_f", "body": ELF_F, "face": FACE_F, "fit": FIT_F, "headStyle": "elf_woman",
    "hair": ("elf_hair_f", "long wavy auburn hair with a plaited crown and a clasped plait, ears free", elf_hair_f),
    "palette": PALETTE,
    "kitId": "characters-hero-elf-f-v1", "source": "assets/source/eldoria-hero-elf-f-v1.blend",
    "presetId": "hero_elf_f_v1", "presetName": "Elf blade lady", "meshPrefix": "ElfHF_",
    "hands": HANDS_F, "slots": SLOTS, "crossOk": CROSS_OK, "kitPairOk": KIT_PAIR_OK, "accepted": ACCEPTED,
    "sexWord": "female", "files": "hero_elf_f.py, hero_elf.py", "rowFile": "hero_elf_f.py",
    "scaleWords": "torso 0.817, upper arms 1.055, forearms 0.797, legs 1.316, head 0.77 x 0.8455 x 0.8265",
}
