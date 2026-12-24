"""Hero body kit: rounder, slimmer 15-part R15 body built from human_body.py's loft tools, per-race proportion tables.

Used only by heroes.py (orc_variants.py and the enemy kit never import it). Pure geometry plus tables: no bpy
scene access beyond mathutils. Everything is authored at FINAL size in part-local studs of the REFERENCE part frame
(origin = centre of the reference part box, front -Z, character's left = -X, left limbs have the torso on +X), so the
body-type X/Z scales are 1.0 (lengths, Y, come from bodyScale) and the kit's fit transform is bypassed (ov.PREFITTED). Hands are NOT part of this
module (hands.py, scale 1). The head stays the race head.

A race row (PROPORTIONS[race]) holds: pivots (offsets on top of the reference rig, Left side, Right is mirrored),
per-part ring tables (y, half width, front depth, back depth), the chest relief ("chest", defaults CHEST) and the
measurable targets the QA checks. Rows here: orc, dwarf; hero_elf.py adds its own. The builders are shared.
"""
import math
import sys
from pathlib import Path

from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402,F401
import human_body as hb  # noqa: E402
import orc_body as orc  # noqa: E402

PARTS = orc.PARTS
WAIST_INSET = 0.03
HUNCH = 0.07  # default: studs the neck end of the upper torso leans forward (race row "hunch")
WAIST_Y, NECK_Y = -0.849, 0.849  # waist and neck pivots in the reference upper-torso frame (before bodyScale), all races
BUDGET_LIMB = (500, 750)  # triangles per arm/leg part
# Front relief of the upper torso: (z offset, x, y, sigma x, sigma y), negative = forward; x is mirrored for pecs and
# underChest. A race row overrides single entries with "chest": {...} (a female bust goes into "pecs"/"underChest").
CHEST = {"pecs": (-0.060, 0.39, 0.26, 0.28, 0.18), "sternum": (0.034, 0.0, 0.26, 0.055, 0.20),
         "underChest": (0.030, 0.36, 0.02, 0.28, 0.05), "lineaAlba": (0.018, 0.0, -0.32, 0.035, 0.32),
         "throat": (0.030, 0.0, 0.70, 0.070, 0.050)}
LEAN = (0.0, 0.85)  # the hunch grows from the first to the second height (race row "lean")


# --------------------------------------------------------------------------- race rows
def _up(rows, sub):
    """Rows are written top-down (readable); the loft wants ascending y."""
    return list(reversed(rows)), list(reversed(sub))


# Length comes from bodyScale (Y only), as in the dwarf row: long legs, a shorter torso, slightly shorter arms.
ORC = {
    # Final studs above the sole: hip joint 2.53, knee 1.45, shoulder joint 4.00, elbow 3.16, finger tips 1.70, skull top 5.50.
    "skin": orc.SKIN, "dark": orc.DARK, "nail": orc.NAIL,
    # Left-side offsets on top of the reference rig (studs); right = (-x, y, z). Wrist and grip stay untouched.
    "pivots": {
        ("UpperTorso", "LeftShoulderRigAttachment"): (-0.108, -0.093, 0.0),      # shoulder at x -1.08, y 0.505
        ("LeftUpperArm", "LeftShoulderRigAttachment"): (-0.411, -0.029, 0.0),    # local (0.09, 0.39)
        ("LeftUpperArm", "LeftElbowRigAttachment"): (-0.09, -0.115, 0.0),        # local (-0.09, -0.47): 0.86 long
        ("LeftLowerArm", "LeftElbowRigAttachment"): (0.0, 0.113, 0.0),           # local (0, 0.388): wrist stays -0.532
        ("LowerTorso", "LeftHipRigAttachment"): (0.018, 0.0, 0.0),               # hip at x -0.48
    },
    "shoulder": (0.09, 0.39), "elbow": (-0.09, -0.47),  # upper-arm local pivots (axis leans outward by 0.18)
    # waist profile (human_body.WAIST) scaled per axis: half width, front, back
    "waistScale": (1.018, 1.122, 1.192),
    "torsoUpper": dict(segs=26, e=2.15, dense=0.15, bottom=-1.02, top=0.935, rows=[
        (0.90, 0.355, 0.250, 0.285), (0.849, 0.410, 0.268, 0.310), (0.805, 0.520, 0.300, 0.390),
        (0.775, 0.710, 0.335, 0.450), (0.735, 0.960, 0.370, 0.505), (0.69, 1.090, 0.410, 0.550),
        (0.62, 1.105, 0.450, 0.585), (0.52, 1.130, 0.495, 0.610), (0.42, 1.120, 0.520, 0.600),
        (0.33, 1.085, 0.530, 0.585),
        (0.22, 0.950, 0.520, 0.565), (0.10, 0.890, 0.510, 0.555), (-0.12, 0.810, 0.480, 0.520), (-0.36, 0.725, 0.450, 0.470),
        (-0.58, 0.690, 0.430, 0.450)], sub=[0, 0, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0]),
    "torsoLower": dict(segs=26, e=2.15, dense=0.15, bottom=-0.285, top=0.33, rows=[
        (0.315, 0.560, 0.330, 0.330), (-0.275, 0.600, 0.330, 0.350), (-0.23, 0.690, 0.390, 0.410),
        (-0.17, 0.765, 0.430, 0.455), (-0.10, 0.820, 0.460, 0.490)]),
    "upperArm": dict(segs=20, e=2.05, top=0.70, bottom=-0.73, sub=[0, 0, 1, 1, 1, 1, 1, 1, 0, 0], rows=[
        (0.67, 0.160, 0.160, 0.160), (0.60, 0.290, 0.290, 0.290), (0.50, 0.365, 0.370, 0.370),
        (0.39, 0.390, 0.390, 0.390), (0.22, 0.375, 0.380, 0.380), (0.0, 0.330, 0.320, 0.335),
        (-0.20, 0.300, 0.310, 0.305), (-0.35, 0.270, 0.280, 0.280), (-0.47, 0.270, 0.280, 0.280),
        (-0.58, 0.215, 0.225, 0.225), (-0.66, 0.140, 0.145, 0.145)]),
    "lowerArm": dict(segs=20, e=2.05, top=0.64, bottom=-0.585, sub=[0, 1, 1, 1, 1, 1, 1, 0], rows=[
        (0.60, 0.165, 0.170, 0.170), (0.53, 0.235, 0.245, 0.245), (0.388, 0.270, 0.280, 0.280), (0.20, 0.320, 0.335, 0.335),
        (0.0, 0.330, 0.334, 0.334), (-0.18, 0.305, 0.325, 0.325), (-0.36, 0.270, 0.305, 0.305),
        (-0.46, 0.258, 0.302, 0.302), (-0.56, 0.256, 0.302, 0.302)]),
    "upperLeg": dict(segs=20, e=2.05, top=0.69, bottom=-0.675, sub=[0, 0, 1, 1, 1, 1, 1, 1, 0, 0], rows=[
        (0.64, 0.240, 0.250, 0.260), (0.58, 0.280, 0.295, 0.300), (0.52, 0.330, 0.345, 0.355),
        (0.45, 0.360, 0.375, 0.385),
        (0.20, 0.345, 0.365, 0.370), (-0.05, 0.310, 0.305, 0.315), (-0.25, 0.285, 0.300, 0.300),
        (-0.38, 0.270, 0.280, 0.280), (-0.449, 0.270, 0.280, 0.280), (-0.55, 0.220, 0.230, 0.230),
        (-0.62, 0.150, 0.155, 0.155)]),
    "lowerLeg": dict(segs=20, e=2.05, top=0.645, bottom=-0.665, sub=[0, 1, 1, 1, 1, 1, 1, 0, 0], rows=[
        (0.59, 0.190, 0.200, 0.200), (0.50, 0.250, 0.260, 0.260), (0.413, 0.260, 0.270, 0.270),
        (0.30, 0.275, 0.285, 0.290), (0.12, 0.300, 0.300, 0.360), (-0.10, 0.270, 0.265, 0.310),
        (-0.30, 0.220, 0.225, 0.235), (-0.50, 0.175, 0.190, 0.190), (-0.596, 0.170, 0.190, 0.190),
        (-0.64, 0.130, 0.140, 0.140)]),
    "foot": dict(segs=22, e=2.3, dense=0.0, bottom=-0.156, top=0.19, sub=1, rows=[
        (0.15, 0.140, 0.150, 0.150), (0.106, 0.170, 0.190, 0.190), (0.03, 0.225, 0.360, 0.280),
        (-0.04, 0.270, 0.560, 0.340), (-0.11, 0.285, 0.620, 0.370), (-0.15, 0.250, 0.580, 0.345)],
        toes=((0.220, 0.105, 0.066), (0.075, 0.076, 0.058), (-0.050, 0.070, 0.054), (-0.165, 0.064, 0.050),
              (-0.255, 0.060, 0.046)), toeSink=0.45, toeRz=0.100),
    # (name, generic part, y, width, depth) measured on the part's own geometry; tolerance 0.03 studs
    "targets": [
        ("deltoid", "UpperArm", 0.39, 0.78, 0.78), ("biceps", "UpperArm", 0.0, 0.66, 0.70),
        ("aboveElbow", "UpperArm", -0.35, 0.54, 0.56), ("forearmBulge", "LowerArm", 0.0, 0.66, 0.70),
        ("elbow", "LowerArm", 0.388, 0.54, 0.56), ("wrist", "LowerArm", -0.532, 0.50, 0.60),
        ("thighTop", "UpperLeg", 0.45, 0.72, 0.76), ("thighMid", "UpperLeg", -0.05, 0.62, 0.66),
        ("aboveKnee", "UpperLeg", -0.38, 0.54, 0.56), ("knee", "LowerLeg", 0.413, 0.52, 0.54),
        ("calf", "LowerLeg", 0.12, 0.60, 0.66), ("ankle", "LowerLeg", -0.596, 0.34, 0.38),
        ("chest", "UpperTorso", 0.22, 1.90, 1.10), ("hips", "LowerTorso", -0.10, 1.64, 0.95)],
    "waistTarget": (1.36, 0.90),
    "collar": ("LowerArm", -0.56, -0.40, 0.50, 0.60),   # width/depth must stay >= these over the y range
    "neckMin": 0.76,
    "footBox": (0.62, 1.05),
    "balls": {  # (part, attachment, radius, mode); X stretch 1.0 everywhere
        "UpperArm": [("Shoulder", 0.22, "full"), ("Elbow", 0.20, "full")], "LowerArm": [("Elbow", 0.20, "full")],
        "UpperLeg": [("Hip", 0.19, "full"), ("Knee", 0.21, "full")], "LowerLeg": [("Knee", 0.21, "full"),
                                                                                   ("Ankle", 0.15, "half+Y")],
        "Foot": [("Ankle", 0.14, "half-Y")],
        "UpperTorso": [("Waist", 0.20, "half+Y"), ("Neck", 0.20, "half-Y"),
                       ("Shoulder", 0.15, "half+X")],  # expanded Left (half+X) / Right (half-X), the kit's 0.15
        "LowerTorso": [("Hip", 0.19, "half+Y"), ("Waist", 0.20, "half-Y")],
        "Head": [("Neck", 0.20, "half+Y")]},
    "ballsAtScale": True,
    "bodyScale": {"Head": (1.04, 1.04, 1.04), "UpperTorso": (1.0, 0.838, 1.0), "LowerTorso": (1.0, 0.838, 1.0),
                  "UpperArm": (1.0, 0.98, 1.0), "LowerArm": (1.0, 0.91, 1.0),
                  "UpperLeg": (1.0, 1.176, 1.0), "LowerLeg": (1.0, 1.176, 1.0)},  # foot 1.0; hands are not scaled
}
# Same reference part frames as every race; the shorter dwarf comes from bodyScale (Y only on torso and limbs), which
# scales meshes, garments AND rig attachments of a part together, so knee, ankle, elbow, waist and neck pivots are the
# dwarf's own. Both parts of a joint pair share one factor. X/Z are authored at final size. Limb ends reach further past
# the pivots than the orc's, because the joint balls are checked at final size (ballsAtScale).
DWARF = {
    # Final studs above the sole: hip joint 1.93, knee 1.12, shoulder joint 3.11, elbow 2.46, finger tips 1.30, skull top 4.58.
    "skin": orc.SKIN, "dark": orc.DARK, "nail": orc.NAIL,  # shared skin SLOT names, overridden by the recipe's tone
    "hunch": 0.02, "chest": {"lineaAlba": (0.0, 0.0, -0.32, 0.035, 0.32)},
    "underlayer": ("OrcV_Cloth_Dark", 0.60),  # cloth instead of skin: upper torso up to this y, lower torso, thighs
    "pivots": {
        ("UpperTorso", "LeftShoulderRigAttachment"): (-0.158, -0.248, 0.0),      # shoulder at x -1.13, y 0.35
        ("LeftUpperArm", "LeftShoulderRigAttachment"): (-0.411, -0.029, 0.0),    # local (0.09, 0.39)
        ("LeftUpperArm", "LeftElbowRigAttachment"): (-0.09, -0.115, 0.0),        # local (-0.09, -0.47)
        ("LeftLowerArm", "LeftElbowRigAttachment"): (0.0, 0.113, 0.0),           # local (0, 0.388)
        ("LowerTorso", "LeftHipRigAttachment"): (0.010, 0.0, 0.0),               # hip at x -0.488
    },
    "shoulder": (0.09, 0.39), "elbow": (-0.09, -0.47),
    "waistScale": (1.08, 1.38, 1.22),  # barrel belly
    "torsoUpper": dict(segs=26, e=2.15, dense=0.15, bottom=-1.02, top=0.935, rows=[
        (0.90, 0.380, 0.270, 0.300), (0.849, 0.430, 0.290, 0.320), (0.76, 0.520, 0.310, 0.390),
        (0.70, 0.700, 0.335, 0.450), (0.645, 0.980, 0.375, 0.505), (0.59, 1.150, 0.420, 0.550),
        (0.53, 1.190, 0.465, 0.590), (0.45, 1.200, 0.505, 0.610), (0.32, 1.215, 0.530, 0.600),
        (0.14, 1.170, 0.545, 0.580),
        (0.00, 1.010, 0.550, 0.560), (-0.18, 0.870, 0.565, 0.530), (-0.38, 0.785, 0.570, 0.500),
        (-0.58, 0.750, 0.560, 0.480)], sub=[0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0]),
    "torsoLower": dict(segs=26, e=2.15, dense=0.15, bottom=-0.285, top=0.33, rows=[
        (0.315, 0.580, 0.400, 0.340), (-0.275, 0.620, 0.370, 0.370), (-0.23, 0.715, 0.450, 0.430),
        (-0.17, 0.790, 0.510, 0.480), (-0.10, 0.835, 0.550, 0.515)]),
    "upperArm": dict(segs=20, e=2.05, top=0.82, bottom=-0.815, sub=[0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0], rows=[
        (0.78, 0.170, 0.170, 0.170), (0.68, 0.330, 0.330, 0.330), (0.52, 0.395, 0.395, 0.395),
        (0.39, 0.405, 0.405, 0.405), (0.22, 0.395, 0.400, 0.400), (0.0, 0.360, 0.355, 0.365),
        (-0.20, 0.325, 0.335, 0.330), (-0.35, 0.295, 0.305, 0.305), (-0.47, 0.290, 0.300, 0.300),
        (-0.61, 0.250, 0.260, 0.260), (-0.718, 0.170, 0.175, 0.175), (-0.777, 0.100, 0.100, 0.100)]),
    "lowerArm": dict(segs=20, e=2.05, top=0.788, bottom=-0.585, sub=[0, 0, 0, 1, 1, 1, 1, 0, 0], rows=[
        (0.743, 0.100, 0.100, 0.100), (0.672, 0.175, 0.180, 0.180), (0.544, 0.255, 0.265, 0.265),
        (0.388, 0.295, 0.305, 0.305), (0.20, 0.325, 0.335, 0.335), (0.0, 0.325, 0.330, 0.330),
        (-0.18, 0.295, 0.312, 0.312), (-0.36, 0.255, 0.280, 0.280), (-0.46, 0.235, 0.262, 0.262),
        (-0.56, 0.230, 0.258, 0.258)]),
    "upperLeg": dict(segs=20, e=2.05, top=0.733, bottom=-0.733, sub=[0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0], rows=[
        (0.700, 0.150, 0.155, 0.160), (0.642, 0.250, 0.260, 0.265), (0.560, 0.330, 0.345, 0.350),
        (0.45, 0.375, 0.395, 0.400),
        (0.20, 0.365, 0.385, 0.390), (-0.05, 0.335, 0.335, 0.345), (-0.25, 0.310, 0.325, 0.325),
        (-0.449, 0.295, 0.305, 0.305), (-0.540, 0.265, 0.275, 0.275),
        (-0.630, 0.190, 0.195, 0.195), (-0.696, 0.105, 0.110, 0.110)]),
    "lowerLeg": dict(segs=20, e=2.05, top=0.702, bottom=-0.665, sub=[0, 0, 0, 0, 1, 1, 0, 0, 0, 0], rows=[
        (0.661, 0.105, 0.110, 0.110), (0.595, 0.190, 0.195, 0.195), (0.509, 0.260, 0.270, 0.270),
        (0.413, 0.285, 0.295, 0.295), (0.30, 0.295, 0.305, 0.310), (0.12, 0.315, 0.315, 0.370),
        (-0.10, 0.290, 0.285, 0.325), (-0.30, 0.245, 0.250, 0.260), (-0.50, 0.235, 0.255, 0.250),
        (-0.596, 0.235, 0.265, 0.250), (-0.64, 0.190, 0.215, 0.200)]),
    "foot": dict(segs=22, e=2.3, dense=0.0, bottom=-0.156, top=0.19, sub=1, rows=[
        (0.15, 0.140, 0.150, 0.150), (0.106, 0.170, 0.190, 0.190), (0.03, 0.225, 0.360, 0.280),
        (-0.04, 0.270, 0.560, 0.340), (-0.11, 0.285, 0.620, 0.370), (-0.15, 0.250, 0.580, 0.345)],
        toes=((0.220, 0.105, 0.066), (0.075, 0.076, 0.058), (-0.050, 0.070, 0.054), (-0.165, 0.064, 0.050),
              (-0.255, 0.060, 0.046)), toeSink=0.45, toeRz=0.100),
    "targets": [
        ("deltoid", "UpperArm", 0.39, 0.81, 0.81), ("biceps", "UpperArm", 0.0, 0.72, 0.76),
        ("aboveElbow", "UpperArm", -0.35, 0.59, 0.61), ("forearmBulge", "LowerArm", 0.0, 0.65, 0.68),
        ("elbow", "LowerArm", 0.388, 0.59, 0.61), ("wrist", "LowerArm", -0.532, 0.46, 0.52),
        ("thighTop", "UpperLeg", 0.45, 0.75, 0.80), ("thighMid", "UpperLeg", -0.05, 0.67, 0.71),
        ("knee", "LowerLeg", 0.413, 0.57, 0.59),
        ("calf", "LowerLeg", 0.12, 0.63, 0.70), ("ankle", "LowerLeg", -0.596, 0.47, 0.51),
        ("chest", "UpperTorso", 0.30, 2.42, 1.17), ("hips", "LowerTorso", -0.10, 1.67, 1.09)],
    "waistTarget": (1.44, 1.04),
    "collar": ("LowerArm", -0.56, -0.40, 0.44, 0.50),  # the dwarf hand's own collar is 0.22 x 0.26
    "neckMin": 0.82,
    "footBox": (0.62, 1.05),
    "balls": {  # (part, attachment, radius, mode); X stretch 1.0 everywhere
        "UpperArm": [("Shoulder", 0.22, "full"), ("Elbow", 0.20, "full")], "LowerArm": [("Elbow", 0.20, "full")],
        "UpperLeg": [("Hip", 0.19, "full"), ("Knee", 0.21, "full")], "LowerLeg": [("Knee", 0.21, "full"),
                                                                                   ("Ankle", 0.15, "half+Y")],
        "Foot": [("Ankle", 0.14, "half-Y")],
        "UpperTorso": [("Waist", 0.20, "half+Y"), ("Neck", 0.20, "half-Y"),
                       ("Shoulder", 0.15, "half+X")],  # expanded Left (half+X) / Right (half-X), the kit's 0.15
        "LowerTorso": [("Hip", 0.19, "half+Y"), ("Waist", 0.20, "half-Y")],
        "Head": [("Neck", 0.20, "half+Y")]},
    "ballsAtScale": True,
    "bodyScale": {"Head": (0.938, 0.938, 0.938), "UpperTorso": (1.0, 0.74, 1.0), "LowerTorso": (1.0, 0.74, 1.0),
                  "UpperArm": (1.0, 0.76, 1.0), "LowerArm": (1.0, 0.64, 1.0),
                  "UpperLeg": (1.0, 0.878, 1.0), "LowerLeg": (1.0, 0.878, 1.0),
                  "Foot": (1.0, 0.9, 1.0)},
}
PROPORTIONS = {"orc": ORC, "dwarf": DWARF}


def ball_scale(race, part):
    """Factors that bring a part's geometry and pivots to final size for the joint-ball check (None = check as authored)."""
    R = PROPORTIONS[race]
    gen = part.replace("Left", "").replace("Right", "")
    return Vector(R["bodyScale"].get(gen, (1.0, 1.0, 1.0))) if R.get("ballsAtScale") else None


# --------------------------------------------------------------------------- rig offsets
def pivot_offsets(race):
    """{(part, attachment): (dx, dy, dz)} for both sides (right mirrored in X)."""
    out = {}
    for (part, name), o in PROPORTIONS[race]["pivots"].items():
        out[part, name] = o
        out[part.replace("Left", "Right"), name.replace("Left", "Right")] = (-o[0], o[1], o[2])
    return out


def _sstep(e0, e1, x):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


# --------------------------------------------------------------------------- builders (LEFT or centre geometry)
def _rows(spec, y_cx=None):
    sub = spec["sub"]
    rows, sub = _up([tuple(r) for r in spec["rows"]], sub if isinstance(sub, list) else [])
    if y_cx:
        rows = [r + (y_cx(r[0]),) for r in rows]
    return rows, sub


def _tube(race, spec, mat, deform=None, y_cx=None, mat_fn=None, cz=0.0):
    g = orc.Geo()
    rows, sub = _rows(spec, y_cx)
    if isinstance(spec["sub"], int):
        sub = spec["sub"]
    hb.tube(g, rows, mat, segs=spec["segs"], sub=sub, e=spec["e"], bottom=spec["bottom"], top=spec["top"],
            deform=deform, mat_fn=mat_fn, dense=spec.get("dense", 0.0), cz=cz)
    return g


def _waist_ring(race, h, depth):
    """Shared waist profile; the part that is NOT the owner of this height is drawn in by up to WAIST_INSET studs
    (human_body uses 0.012, which z-fought on the rounder hero torso)."""
    kx, kf, kb = PROPORTIONS[race]["waistScale"]
    w, f, b = hb._waist_ring(h, 0.0)
    k = max(0.0, min(1.0, depth / 0.14))
    inset = WAIST_INSET * k * k * (3 - 2 * k)
    return ((w - inset) * kx, (f - inset) * kf, (b - inset) * kb)


def build_upper_torso(race):
    R = PROPORTIONS[race]
    spec = dict(R["torsoUpper"])
    waist_y, hunch, lean = WAIST_Y, R.get("hunch", HUNCH), R.get("lean", LEAN)
    relief = {**CHEST, **R.get("chest", {})}
    pecs, sternum, under_chest, linea, throat = (relief[k] for k in ("pecs", "sternum", "underChest", "lineaAlba", "throat"))
    over = [(waist_y + h, *_waist_ring(race, h, -h)) for h in hb.WAIST_OVERLAP]
    asc = list(reversed([tuple(r) for r in spec["rows"]]))  # table is written top-down
    assert asc[0][0] > over[-1][0], "table must start above the waist overlap"
    keys = over + asc
    sub_list = [0] * len(over) + list(reversed(spec["sub"]))  # overlap rows are dense already
    assert len(sub_list) == len(keys) - 1
    def deform(p):
        p = Vector((p.x, p.y, p.z - hunch * _sstep(*lean, p.y)))  # forward lean of the shoulders, slight hunch
        ax = Vector((abs(p.x), p.y, p.z))
        if p.z < 0:
            dz = (pecs[0] * hb.bump(ax, *pecs[1:]) + sternum[0] * hb.bump(p, *sternum[1:])
                  + under_chest[0] * hb.bump(ax, *under_chest[1:]) + linea[0] * hb.bump(p, *linea[1:])
                  + throat[0] * hb.bump(p, *throat[1:]))
            return Vector((p.x, p.y, p.z + dz))
        dz = (-0.030 * hb.bump(ax, 0.46, 0.26, 0.24, 0.24) + 0.030 * hb.bump(ax, 0.39, 0.34, 0.20, 0.18)
              - 0.045 * hb.bump(ax, 0.0, 0.05, 0.050, 0.55) + 0.05 * hb.bump(ax, 0.30, 0.66, 0.26, 0.12))  # trapezius
        return Vector((p.x, p.y, p.z + dz))

    under = R.get("underlayer")
    g = orc.Geo()
    hb.tube(g, keys, R["skin"], segs=spec["segs"], sub=sub_list, e=spec["e"], bottom=spec["bottom"],
            top=spec["top"], deform=deform, dense=spec["dense"],
            mat_fn=(lambda c: under[0] if c.y < under[1] else None) if under else None)
    return g


def build_lower_torso(race):
    R = PROPORTIONS[race]
    spec = R["torsoLower"]
    low = [tuple(r) for r in spec["rows"][1:]]  # table rows 1.. are already ascending (-0.275 .. -0.10)
    over = [(h + 0.2, *_waist_ring(race, h, h + 0.07)) for h in hb.WAIST_OVERLAP[:-1]]
    first = _waist_ring(race, -0.18, 0.0)  # hips join the waist profile
    rows = low + [(0.02, *first)] + over + [(0.315, *spec["rows"][0][1:])]
    g = orc.Geo()
    hb.tube(g, rows, R["underlayer"][0] if "underlayer" in R else R["skin"], segs=spec["segs"], sub=[0, 1] + [0] * (len(rows) - 3), e=spec["e"],
            bottom=spec["bottom"], top=spec["top"], dense=spec["dense"],
            deform=lambda p: Vector((p.x, p.y, p.z - 0.04 * hb.bump(Vector((abs(p.x), p.y, p.z)), 0.40, -0.08, 0.22,
                                                                     0.2) * (p.z > 0))))
    return g


def build_upper_arm(race):
    R = PROPORTIONS[race]
    (sx, sy), (ex, ey) = R["shoulder"], R["elbow"]
    slope = (ex - sx) / (ey - sy)

    def axis_x(y):
        return sx + (y - sy) * slope

    def deform(p):
        if p.z < 0:
            return Vector((p.x, p.y, p.z - 0.025 * hb.bump(p, axis_x(0.0) - 0.0, -0.02, 0.20, 0.17)))  # biceps
        return Vector((p.x, p.y, p.z + 0.020 * hb.bump(p, axis_x(0.0), 0.02, 0.20, 0.20)))  # triceps

    return _tube(race, R["upperArm"], R.get("sleeves", R["skin"]), deform=deform, y_cx=axis_x)


def build_lower_arm(race):
    R = PROPORTIONS[race]

    def deform(p):
        if p.z < 0:
            return Vector((p.x, p.y, p.z - 0.018 * hb.bump(p, -0.03, 0.12, 0.20, 0.20)))  # extensor belly
        return Vector((p.x, p.y, p.z + 0.014 * hb.bump(p, 0.0, 0.1, 0.20, 0.22)))

    return _tube(race, R["lowerArm"], R.get("sleeves", R["skin"]), deform=deform)


def build_upper_leg(race):
    R = PROPORTIONS[race]

    def deform(p):
        if p.z < 0:
            dz = -0.018 * hb.bump(p, -0.04, 0.05, 0.2, 0.3) - 0.006 * hb.bump(p, 0.0, -0.45, 0.09, 0.07)
        else:
            dz = 0.016 * hb.bump(p, 0.0, 0.1, 0.22, 0.3)
        return Vector((p.x, p.y, p.z + dz))

    return _tube(race, R["upperLeg"], R["underlayer"][0] if "underlayer" in R else R["skin"], deform=deform)


def build_lower_leg(race):
    R = PROPORTIONS[race]

    def deform(p):
        if p.z > 0:
            return Vector((p.x, p.y, p.z + 0.016 * hb.bump(Vector((abs(p.x), p.y, p.z)), 0.10, 0.08, 0.10, 0.14)))
        return Vector((p.x, p.y, p.z - 0.008 * hb.bump(p, 0.0, -0.1, 0.06, 0.45)))  # shin bone

    return _tube(race, R["lowerLeg"], R.get("hose", R["skin"]), deform=deform)


def build_foot(race):
    R = PROPORTIONS[race]
    spec = R["foot"]

    def deform(p):
        t_ = max(0.0, min(1.0, (0.20 - p.z) / 0.5))  # narrow heel, broad ball
        return Vector((p.x * (0.74 + 0.26 * t_), p.y, p.z))

    g = _tube(race, spec, R["skin"], deform=deform)
    for x, rx, ry in spec["toes"]:
        zf = _front_z(g, x, -0.156 + ry)  # toe centre sits on the foot's own front contour at this x and height
        tz = zf + spec["toeRz"] * spec["toeSink"]
        orc.ellipsoid(g, (x, -0.156 + ry, tz), (rx, ry, spec["toeRz"]), R["skin"], u=6, v=3)
        orc.ellipsoid(g, (x, -0.156 + ry * 1.7, tz - spec["toeRz"] * 0.8), (rx * 0.55, 0.012, 0.035),
                      R["nail"], rot=(14, 0, 0), u=5, v=3)
    return g


def _front_z(geo, x, y):
    """Most forward (min z) point of the section y = const of `geo` at the given x (linear along the section)."""
    best = None
    v = geo.verts
    for f in geo.faces:
        n = len(f)
        pts = []
        for i in range(n):
            a, b = v[f[i]], v[f[(i + 1) % n]]
            if (a.y - y) * (b.y - y) < 0:
                pts.append(a.lerp(b, (y - a.y) / (b.y - a.y)))
        if len(pts) == 2 and (pts[0].x - x) * (pts[1].x - x) <= 0 and pts[0].x != pts[1].x:
            z = pts[0].z + (pts[1].z - pts[0].z) * (x - pts[0].x) / (pts[1].x - pts[0].x)
            best = z if best is None else min(best, z)
    assert best is not None, f"no foot contour at x {x}, y {y}"
    return best


BUILDERS = {"UpperTorso": build_upper_torso, "LowerTorso": build_lower_torso, "UpperArm": build_upper_arm,
            "LowerArm": build_lower_arm, "UpperLeg": build_upper_leg, "LowerLeg": build_lower_leg,
            "Foot": build_foot}


def style_name(race):
    return f"hero_{race}"


# --------------------------------------------------------------------------- measurements and QA
def section(geo, y):
    """(x lo, x hi, z lo, z hi) of the plane y = const through a mesh (all islands), or None."""
    xs, zs = [], []
    v = geo.verts
    for f in geo.faces:
        n = len(f)
        for i in range(n):
            a, b = v[f[i]], v[f[(i + 1) % n]]
            if (a.y - y) * (b.y - y) < 0:
                p = a.lerp(b, (y - a.y) / (b.y - a.y))
                xs.append(p.x)
                zs.append(p.z)
    return (min(xs), max(xs), min(zs), max(zs)) if xs else None


def size_at(geo, y):
    s = section(geo, y + 0.0007)  # off the ring rows (a row exactly at y has no strict crossing)
    return None if s is None else (s[1] - s[0], s[3] - s[2])


def check_targets(race, geos, tol=0.03):
    """geos: generic part -> LEFT/centre geometry. Returns (errors, measured rows)."""
    R = PROPORTIONS[race]
    errs, rows = [], []
    for name, gen, y, w, d in R["targets"]:
        m = size_at(geos[gen], y)
        rows.append({"target": name, "part": gen, "y": y, "want": [w, d], "got": None if m is None else
                     [round(m[0], 3), round(m[1], 3)]})
        if m is None or abs(m[0] - w) > tol or abs(m[1] - d) > tol:
            errs.append(f"hero body target {name}: want {w}x{d} at y {y}, got "
                        f"{None if m is None else (round(m[0], 3), round(m[1], 3))}")
    gen, y0, y1, w, d = R["collar"]
    worst = (9.0, 9.0)
    k = 0
    while y0 + 0.02 * k <= y1 + 1e-9:
        m = size_at(geos[gen], y0 + 0.02 * k)
        if m:
            worst = (min(worst[0], m[0]), min(worst[1], m[1]))
        k += 1
    rows.append({"target": "wristCollar", "want": [w, d], "got": [round(worst[0], 3), round(worst[1], 3)]})
    if worst[0] < w - 0.005 or worst[1] < d - 0.005:
        errs.append(f"hero body wrist collar cover {tuple(round(v, 3) for v in worst)} < {(w, d)} over y "
                    f"{y0}..{y1}")
    ws = size_at(geos["UpperTorso"], WAIST_Y)
    rows.append({"target": "waist", "want": list(R["waistTarget"]), "got": None if ws is None else
                 [round(ws[0], 3), round(ws[1], 3)]})
    if ws is None or abs(ws[0] - R["waistTarget"][0]) > 0.04 or abs(ws[1] - R["waistTarget"][1]) > 0.04:
        errs.append(f"hero body waist {ws} != {R['waistTarget']}")
    nk = size_at(geos["UpperTorso"], NECK_Y)
    rows.append({"target": "neckRing", "want": [R["neckMin"], None], "got": None if nk is None else
                 [round(nk[0], 3), round(nk[1], 3)]})
    if nk is None or nk[0] < R["neckMin"]:
        errs.append(f"hero body neck ring {nk} < {R['neckMin']}")
    lo = Vector(tuple(min(v[i] for v in geos["Foot"].verts) for i in range(3)))
    hi = Vector(tuple(max(v[i] for v in geos["Foot"].verts) for i in range(3)))
    rows.append({"target": "foot", "want": list(R["footBox"]), "got": [round(hi.x - lo.x, 3), round(hi.z - lo.z, 3)]})
    if abs((hi.x - lo.x) - R["footBox"][0]) > tol or abs((hi.z - lo.z) - R["footBox"][1]) > tol:
        errs.append(f"hero body foot {round(hi.x - lo.x, 3)}x{round(hi.z - lo.z, 3)} != {R['footBox']}")
    return errs, rows


def ball_table(race, part, att_fn_unused=None):
    """Joint-ball rows for one R15 part (orc_body.JOINT_BALLS layout): X stretch 1.0 everywhere."""
    gen = part.replace("Left", "").replace("Right", "")
    side = "Left" if part.startswith("Left") else "Right" if part.startswith("Right") else ""
    rows = []
    for joint, radius, mode in PROPORTIONS[race]["balls"].get(gen, []):
        if gen in ("UpperTorso", "LowerTorso") and joint == "Hip":
            for s in ("Left", "Right"):
                rows.append((part, f"{s}HipRigAttachment", radius, 1.0, mode))
            continue
        if gen == "UpperTorso" and joint == "Shoulder":  # both shoulders sit on the torso; Left holds the +X half
            for s in ("Left", "Right"):
                rows.append((part, f"{s}ShoulderRigAttachment", radius, 1.0,
                             mode if s == "Left" else mode.replace("+", "-")))
            continue
        rows.append((part, f"{side}{joint}RigAttachment", radius, 1.0, mode))
    return rows


def kit_relaxations(race, kit_balls):
    """Hero joint balls that are smaller or less stretched than the shared kit's (orc_body.JOINT_BALLS), as
    records {part, attachment, hero: [radius, xStretch], kit: [radius, xStretch]} (full rows only, both sides).
    Rows the hero adds (no kit row) are stricter and listed under 'added'."""
    kit = {(p, a): (r, xs, md) for p, a, r, xs, md in kit_balls}
    relaxed, added = [], []
    for part in PARTS:
        for p, a, r, xs, md in ball_table(race, part):
            k = kit.get((p, a))
            if k is None:
                added.append({"part": p, "attachment": a, "radius": r, "xStretch": xs, "mode": md})
            elif r < k[0] - 1e-9 or xs < k[1] - 1e-9:
                relaxed.append({"part": p, "attachment": a, "mode": md, "hero": [r, xs], "kit": [k[0], k[1]],
                                "kitMode": k[2]})
    return relaxed, added
