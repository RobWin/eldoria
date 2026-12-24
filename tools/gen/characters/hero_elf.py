"""ELF hero rows for heroes.py: head, pointed ears, long hair, leaf armour, body proportions, slot table and QA tables.

Loaded only by heroes.activate_race("elf_m" / "elf_f"); orc and dwarf runs never import it. The garment, ear and head builders
are shared by both sexes; what differs is read from the row of the sex being built (ROW: FACE, fit tables, slots, caps). The
male row is in this file, the female row in hero_elf_f.py. The male is a bit taller than the human body kit and slimmer; the
head is the shared "man" / "woman" head of human_people.py, reshaped (clean, no wrinkles), the older kits elf.py and dwarf.py are not used. Garments reuse the builders of heroes.py,
handed over as the namespace H. Skin, eye white and pupil slots keep the shared slot names of the kit (Orc_Body_*), because
the tone, eye and skin checks look for them; the recipe's tone and recolour override them.
"""
import math

from mathutils import Vector

import chars_common as cc
import hands
import hero_body as hbd
import human_body as hb
import human_people as hp
import orc_body as ob
import orc_variants as ov
import variant_common as vc

M = ov.M
TONE = "elf_fair"
HAIR, HAIR_DARK, BROW, IRIS, LIP = "ElfH_Hair", "ElfH_HairDark", "ElfH_Brow", "ElfH_Iris", "ElfH_Lip"
GEM, LEAF = "ElfH_Gem", "OrcV_Cloth_Green"
MAX_HEAD_TRIS = 3000  # the shared human head (human_body.MAX_HEAD_TRIS); every other body part stays below 2000

PALETTE = {
    HAIR: ((216, 184, 118), 0.0, 0.6), HAIR_DARK: ((186, 150, 88), 0.0, 0.65), BROW: ((58, 40, 28), 0.0, 0.8),
    IRIS: ((40, 104, 88), 0.0, 0.3), LIP: ((212, 150, 130), 0.0, 0.6),
    GEM: ((38, 168, 120), 0.2, 0.2), "ElfH_EyeWhite": ((240, 238, 232), 0.0, 0.35),
    "ElfH_Silver": ((184, 194, 202), 0.55, 0.35), "ElfH_Gold": ((212, 170, 78), 0.55, 0.35),
    "ElfH_Leaf": ((52, 112, 74), 0.35, 0.4), "ElfH_Green": ((44, 96, 64), 0.0, 0.8),
    "ElfH_Under": ((40, 58, 50), 0.0, 0.85), "ElfH_Leather": ((112, 82, 54), 0.0, 0.7),
    "ElfH_LeatherDark": ((70, 50, 34), 0.0, 0.7),
}

# --------------------------------------------------------------------------- body
# X/Z at final size, height through bodyScale (long legs), as the dwarf row. Arms and legs are cloth-coloured body ("sleeves", "hose"),
# there is no trouser garment.
ELF_M = {
    "skin": ob.SKIN, "dark": ob.DARK, "nail": ob.NAIL,
    "hunch": 0.0,  # upright
    "chest": {"pecs": (-0.034, 0.33, 0.27, 0.24, 0.17), "sternum": (0.018, 0.0, 0.26, 0.055, 0.20),
              "underChest": (0.012, 0.32, 0.03, 0.25, 0.06), "lineaAlba": (0.008, 0.0, -0.32, 0.035, 0.32)},
    "underlayer": ("OrcV_Cloth_Dark", 0.66), "sleeves": "OrcV_Cloth_Dark", "hose": "OrcV_Cloth_Dark",
    "pivots": {
        ("UpperTorso", "LeftShoulderRigAttachment"): (0.232, -0.178, 0.0),       # shoulder at x -0.74, y 0.42
        ("LeftUpperArm", "LeftShoulderRigAttachment"): (-0.421, -0.029, 0.0),    # local (0.08, 0.39)
        ("LeftUpperArm", "LeftElbowRigAttachment"): (-0.13, -0.115, 0.0),        # local (-0.13, -0.47)
        ("LeftLowerArm", "LeftElbowRigAttachment"): (0.0, 0.113, 0.0),           # local (0, 0.388)
        ("LowerTorso", "LeftHipRigAttachment"): (0.138, 0.0, 0.0),               # hip at x -0.36
    },
    "shoulder": (0.08, 0.39), "elbow": (-0.13, -0.47),
    "waistScale": (0.84, 0.90, 0.90),
    "torsoUpper": dict(segs=26, e=2.15, dense=0.15, bottom=-1.02, top=0.935, rows=[
        (0.90, 0.250, 0.205, 0.225), (0.849, 0.285, 0.220, 0.245), (0.76, 0.350, 0.235, 0.290),
        (0.70, 0.440, 0.255, 0.335), (0.645, 0.565, 0.280, 0.375), (0.59, 0.685, 0.310, 0.405),
        (0.53, 0.755, 0.340, 0.430), (0.45, 0.785, 0.370, 0.445), (0.34, 0.775, 0.390, 0.440),
        (0.22, 0.720, 0.395, 0.430),
        (0.08, 0.665, 0.385, 0.415), (-0.14, 0.605, 0.360, 0.385), (-0.36, 0.565, 0.340, 0.360),
        (-0.58, 0.550, 0.330, 0.345)], sub=[0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0]),
    "torsoLower": dict(segs=26, e=2.15, dense=0.15, bottom=-0.285, top=0.33, rows=[
        (0.315, 0.460, 0.260, 0.270), (-0.275, 0.490, 0.270, 0.300), (-0.23, 0.570, 0.320, 0.350),
        (-0.17, 0.620, 0.350, 0.385), (-0.10, 0.650, 0.370, 0.405)]),
    "upperArm": dict(segs=20, e=2.05, top=0.80, bottom=-0.79, sub=[0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0], rows=[
        (0.76, 0.120, 0.120, 0.120), (0.66, 0.235, 0.240, 0.240), (0.52, 0.285, 0.290, 0.290),
        (0.39, 0.295, 0.300, 0.300), (0.22, 0.280, 0.285, 0.285), (0.0, 0.248, 0.250, 0.255),
        (-0.20, 0.220, 0.228, 0.225), (-0.35, 0.200, 0.208, 0.208), (-0.47, 0.195, 0.203, 0.203),
        (-0.60, 0.168, 0.174, 0.174), (-0.70, 0.115, 0.120, 0.120), (-0.755, 0.070, 0.070, 0.070)]),
    "lowerArm": dict(segs=20, e=2.05, top=0.70, bottom=-0.585, sub=[0, 0, 0, 1, 1, 1, 1, 0, 0], rows=[
        (0.665, 0.070, 0.070, 0.070), (0.61, 0.118, 0.122, 0.122), (0.51, 0.170, 0.178, 0.178),
        (0.388, 0.198, 0.206, 0.206), (0.20, 0.218, 0.226, 0.226), (0.0, 0.212, 0.220, 0.220),
        (-0.18, 0.190, 0.200, 0.200), (-0.36, 0.162, 0.176, 0.176), (-0.46, 0.148, 0.162, 0.162),
        (-0.56, 0.140, 0.156, 0.156)]),
    "upperLeg": dict(segs=20, e=2.05, top=0.79, bottom=-0.675, sub=[0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0], rows=[
        (0.75, 0.120, 0.120, 0.125), (0.68, 0.200, 0.205, 0.210), (0.58, 0.265, 0.275, 0.280),
        (0.45, 0.292, 0.315, 0.320),
        (0.20, 0.285, 0.305, 0.310), (-0.05, 0.260, 0.270, 0.275), (-0.25, 0.235, 0.250, 0.250),
        (-0.449, 0.212, 0.225, 0.225), (-0.55, 0.178, 0.188, 0.188),
        (-0.61, 0.120, 0.126, 0.126), (-0.65, 0.060, 0.063, 0.063)]),
    "lowerLeg": dict(segs=20, e=2.05, top=0.765, bottom=-0.665, sub=[0, 0, 0, 0, 1, 1, 0, 0, 0, 0], rows=[
        (0.715, 0.080, 0.082, 0.082), (0.635, 0.140, 0.146, 0.146), (0.53, 0.190, 0.200, 0.200),
        (0.413, 0.208, 0.220, 0.220), (0.30, 0.212, 0.222, 0.226), (0.12, 0.226, 0.226, 0.272),
        (-0.10, 0.206, 0.206, 0.238), (-0.30, 0.168, 0.176, 0.184), (-0.50, 0.146, 0.160, 0.160),
        (-0.596, 0.146, 0.164, 0.160), (-0.64, 0.120, 0.136, 0.130)]),
    "foot": dict(segs=22, e=2.3, dense=0.0, bottom=-0.156, top=0.19, sub=1, rows=[
        (0.15, 0.105, 0.115, 0.115), (0.106, 0.135, 0.152, 0.152), (0.03, 0.168, 0.320, 0.230),
        (-0.04, 0.196, 0.500, 0.285), (-0.11, 0.206, 0.555, 0.310), (-0.15, 0.182, 0.520, 0.290)],
        toes=((0.158, 0.076, 0.060), (0.054, 0.055, 0.052), (-0.036, 0.050, 0.049), (-0.112, 0.044, 0.045),
              (-0.168, 0.040, 0.042)), toeSink=0.45, toeRz=0.090),
    "targets": [
        ("deltoid", "UpperArm", 0.39, 0.59, 0.60), ("biceps", "UpperArm", 0.0, 0.50, 0.545),
        ("aboveElbow", "UpperArm", -0.35, 0.40, 0.42), ("forearmBulge", "LowerArm", 0.0, 0.424, 0.465),
        ("elbow", "LowerArm", 0.388, 0.396, 0.42), ("wrist", "LowerArm", -0.532, 0.284, 0.315),
        ("thighTop", "UpperLeg", 0.45, 0.584, 0.64), ("thighMid", "UpperLeg", -0.05, 0.52, 0.57),
        ("knee", "LowerLeg", 0.413, 0.416, 0.44), ("calf", "LowerLeg", 0.12, 0.452, 0.515),
        ("ankle", "LowerLeg", -0.596, 0.292, 0.325),
        ("chest", "UpperTorso", 0.30, 1.51, 0.83), ("hips", "LowerTorso", -0.10, 1.30, 0.80)],
    "waistTarget": (1.12, 0.71),
    "collar": ("LowerArm", -0.56, -0.40, 0.275, 0.305),  # the elf hand's own collar is 0.19 x 0.22
    "neckMin": 0.55,
    "footBox": (0.43, 0.915),
    "balls": {
        "UpperArm": [("Shoulder", 0.17, "full"), ("Elbow", 0.15, "full")], "LowerArm": [("Elbow", 0.15, "full")],
        "UpperLeg": [("Hip", 0.17, "full"), ("Knee", 0.165, "full")],
        "LowerLeg": [("Knee", 0.165, "full"), ("Ankle", 0.12, "half+Y")], "Foot": [("Ankle", 0.11, "half-Y")],
        "UpperTorso": [("Waist", 0.20, "half+Y"), ("Neck", 0.16, "half-Y"), ("Shoulder", 0.13, "half+X")],
        "LowerTorso": [("Hip", 0.17, "half+Y"), ("Waist", 0.20, "half-Y")], "Head": [("Neck", 0.16, "half+Y")]},
    "ballsAtScale": True,
    "bodyScale": {"Head": (0.85, 0.93, 0.91), "UpperTorso": (1.0, 1.06, 1.0), "LowerTorso": (1.0, 1.06, 1.0),
                  "UpperArm": (1.0, 1.06, 1.0), "LowerArm": (1.0, 1.06, 1.0),
                  "UpperLeg": (1.0, 1.16, 1.0), "LowerLeg": (1.0, 1.16, 1.0)},
}


# --------------------------------------------------------------------------- head
FACE_M = {  # head builder numbers of the male; hero_elf_f.FACE_F has the same keys
    "kind": "man", "neck": 0.89, "jaw": 0.13, "jawDrop": 0.020, "chin": 0.030,
    "eye": (1.24, 1.40), "lid": (1.24, 1.40), "browDepth": 0.0, "iris": 1.0, "brow": (0.46, 0.022, 0.030, 0.004), "nose": (0.80, 0.10), "lip": (0.86, 0.78),
    "mouthY": -0.180, "mouthWidth": 1.0, "mouthLine": 1.0, "lashes": False}


def head_form(v, F):
    """Slender face: narrower cheeks and jaw, fine chin, high cheekbones. Hair does not need it (it ends behind the jaw)."""
    t = vc.smoothstep(0.06, -0.36, v.y)
    front = vc.smoothstep(0.15, -0.15, v.z)
    x = v.x * (1 - F["jaw"] * t * (0.45 + 0.55 * front))
    z = v.z
    if z < 0:
        z -= 0.014 * hb.g2(abs(v.x) - 0.29, 0.08) * hb.g2(v.y + 0.005, 0.06)  # cheekbone
        z += 0.012 * hb.g2(abs(v.x) - 0.27, 0.09) * hb.g2(v.y + 0.16, 0.08)   # below it
        z -= F["chin"] * hb.g2(v.x, 0.17) * hb.g2(v.y + 0.32, 0.075)  # chin
    return Vector((x, v.y - F["jawDrop"] * t * front, z))


def build_head(F):
    """Shared "man" or "woman" head made elven: slimmer jaw, nose and neck, larger slightly slanted eyes, thin straight brows, pointed
    ears tagged "ear" (the circlet and the hair leave them free). No creases or folds."""
    g = hp.build_head(F["kind"])
    remap = {hb.SKIN: ob.SKIN, hb.WHITE: ob.EYE, hp.IRIS: IRIS, hb.HAIR: BROW, hb.LIP: LIP, hp.ROSE: LIP}
    lips = (hb.LIP, hp.ROSE)
    mouth_y = F["mouthY"]
    drop, irises = [], []
    for n, isl in enumerate(g.islands):
        idx, c = hp._centroid(g, isl)
        mat, s = g.mats[isl[0]], 1 if c.x > 0 else -1
        if n == 1:  # neck
            for i in idx:
                v = g.verts[i]
                g.verts[i] = Vector((v.x * F["neck"], v.y, 0.03 + (v.z - 0.02) * 0.95))
            continue
        if n and abs(c.x) > 0.40 and -0.10 < c.y < 0.20:  # human ears
            drop.append(isl)
            continue
        if mat in (hb.MOUTH, hp.IRIS):  # nostril dots; mouth line and irises are rebuilt below
            drop.append(isl)
            if mat == hp.IRIS and max(g.verts[i].x for i in idx) - min(g.verts[i].x for i in idx) < 0.10:  # not the lashes
                irises.append((c, s))
            continue
        for i in idx:
            v = g.verts[i]
            if 0.03 < c.y < 0.17 and 0.10 < abs(c.x) < 0.25 and c.z < -0.25:  # eye white, iris, upper lid
                ex, ey = F["lid" if mat == hb.SKIN else "eye"]
                slant = 0.09 * (v.x - c.x) * s
                g.verts[i] = c + Vector(((v.x - c.x) * ex, (v.y - c.y) * ey + slant, v.z - c.z))
            elif mat == hb.HAIR and c.y > 0.17:  # brow: thin, calm, a light arch
                k, up, tilt, back = F["brow"]
                g.verts[i] = Vector((v.x, c.y + (v.y - c.y) * k + up - tilt * (abs(v.x) - 0.18), v.z + back + F["browDepth"] * (v.z - c.z)))
            elif n and abs(c.x) < 0.06 and -0.12 < c.y < 0.16 and c.z < -0.40 and mat not in lips:  # nose, nostrils
                low = hb.g2(v.y + 0.045, 0.07)
                g.verts[i] = Vector((v.x * (F["nose"][0] - F["nose"][1] * low), v.y + 0.004, v.z + 0.012 * low))
            elif mat in lips and c.y < -0.12:
                g.verts[i] = Vector((v.x * F["lip"][0], mouth_y + (v.y - mouth_y) * F["lip"][1], v.z))
    skin_neck = {i for f in g.faces[g.islands[1][0]:g.islands[1][1]] for i in f}
    g.verts = [v if i in skin_neck else head_form(v, F) for i, v in enumerate(g.verts)]
    out = vc.Geo()
    for f0, f1 in (i for i in g.islands if i not in drop):  # compact copy without the unused vertices
        ids = sorted({i for f in g.faces[f0:f1] for i in f})
        at = {i: k for k, i in enumerate(ids)}
        out.add([g.verts[i] for i in ids], [[at[i] for i in f] for f in g.faces[f0:f1]],
                [remap.get(m, m) for m in g.mats[f0:f1]])
    face = vc.Surface(out)
    k = F["iris"]
    for c, s in irises:
        z = face.ray((c.x, c.y, -4.0), (0, 0, 1))[0].z
        ob.ellipsoid(out, (c.x, c.y, z + 0.004), (0.035 * k, 0.039 * k, 0.016), IRIS, u=12, v=4)
        ob.ellipsoid(out, (c.x, c.y, z - 0.004), (0.017 * k, 0.019 * k, 0.015), BROW, u=8, v=4)
        if F["lashes"]:  # one thin line along the upper lid, lifted at the outer corner
            pts = []
            for dx, dy in ((-0.088, 0.008), (-0.045, 0.040), (0.005, 0.053), (0.055, 0.044), (0.092, 0.022), (0.118, 0.034)):
                x, y = 0.17 + dx, c.y + dy + 0.09 * dx
                pts.append(Vector((x * s, y, face.ray((x * s, y, -4.0), (0, 0, 1))[0].z - 0.003)))
            hb.sweep(out, pts, [0.006, 0.012, 0.014, 0.014, 0.012, 0.005], BROW, segs=4)
    line = [Vector((x * F["mouthWidth"], mouth_y + 0.004 * (x / 0.10) ** 2, 0.0)) for x in (-0.102, -0.065, -0.022, 0.022, 0.065, 0.102)]
    for p in line:  # closed mouth: one thin line between the lips
        p.z = face.ray((p.x, p.y, -4.0), (0, 0, 1))[0].z + 0.009
    hb.sweep(out, line, [r * F["mouthLine"] for r in (0.010, 0.0115, 0.0115, 0.0115, 0.0115, 0.010)], ob.DARK, segs=6)
    first = len(out.verts)
    for s in (1, -1):
        _ear(out, s)
    out.mark("ear", first)
    return out


def _ear(g, s):
    """Pointed ear: a flat leaf from the lobe up, back and out to the tip, with a darker hollow on its outer side."""
    path = [(0.425, -0.085, 0.040), (0.440, -0.040, 0.045), (0.462, 0.040, 0.070), (0.492, 0.120, 0.120),
            (0.528, 0.190, 0.190), (0.568, 0.252, 0.265), (0.605, 0.300, 0.340)]
    wide = [0.018, 0.052, 0.082, 0.080, 0.056, 0.030, 0.004]
    ax = Vector((0.86 * s, -0.28, -0.42)).normalized()
    pts = [Vector((x * s, y, z)) for x, y, z in path]
    hb.sweep(g, pts, wide, ob.SKIN, segs=8, flat=0.34, flat_axis=ax)
    hollow = [p + ax * 0.018 + Vector((0.0, 0.0, -0.004)) for p in pts[1:6]]
    hb.sweep(g, hollow, [0.012, 0.044, 0.046, 0.028, 0.006], ob.DARK, segs=6, flat=0.30, flat_axis=ax)


# --------------------------------------------------------------------------- hair
HEM = [(0, 0.415), (30, 0.385), (48, 0.315), (62, 0.225), (76, 0.185), (104, 0.185), (120, 0.06), (150, -0.12), (180, -0.16)]
# hanging hair: height, half width, depth in the middle, how much the edges lie further forward
FALL = [(-1.22, 0.33, 0.745, 0.05), (-0.90, 0.37, 0.720, 0.06), (-0.60, 0.395, 0.660, 0.09), (-0.30, 0.405, 0.590, 0.15),
        (0.0, 0.415, 0.560, 0.22), (0.20, 0.430, 0.590, 0.28), (0.34, 0.400, 0.575, 0.28)]


def _fall(y, u, gap=0.0):
    """Point of the hanging hair at head height y, u = -1..1 across; it keeps clear of collar, back plate and pauldrons."""
    w, z, d = (hp.interp([(k[0], k[i]) for k in FALL], y) for i in (1, 2, 3))
    return Vector((w * math.sin(u * 1.35) / math.sin(1.35), y, z - d * u * u + gap))


def elf_hair(c):
    """Long straight hair: middle parting, combed back behind the ears, falling between the shoulder blades; two smooth
    locks from each temple run back over the ear."""
    g = ob.Geo()
    hp.cap(g, HEM, th=0.054, rows=8, segs=34, part=0, groove=0.20, top=0.015)
    cols, rows = 18, 12
    outer, inner = [], []
    for i in range(cols):
        u = -1 + 2 * i / (cols - 1)
        low = -1.17 + 0.05 * math.sin(i * 2.4) + 0.10 * u * u
        ys = [low + (0.30 - low) * j / (rows - 1) for j in range(rows)]
        edge = min(1.0, (1 - abs(u)) * 5)
        outer.append([_fall(y, u, 0.012 + 0.020 * edge + 0.013 * math.sin(i * 1.9)) for y in ys])
        inner.append([_fall(y, u, -0.035) for y in ys])
    hp.shell(g, outer, inner, HAIR_DARK, closed=False)
    for k, u in enumerate((-0.80, -0.42, 0.0, 0.42, 0.80)):  # broad locks on top of it
        low = -1.20 - 0.05 * (k % 2)
        ys = [0.30 + (low - 0.30) * j / 10 for j in range(11)]
        hb.sweep(g, [_fall(y, u * (1 - 0.06 * j / 10), 0.028) for j, y in enumerate(ys)],
                 [0.040, 0.085, 0.10, 0.105, 0.105, 0.105, 0.105, 0.10, 0.09, 0.065, 0.015], hb.HAIR, segs=6, flat=0.35)
    hp.strands(g, HEM, 6, 0.070, 0.040, sweep_deg=0, tail=0.0, span=(18, 108))
    hp.strands(g, HEM, 6, 0.070, 0.040, sweep_deg=0, tail=0.0, span=(252, 342))
    for s in (1, -1):
        for k, path in enumerate((((46, 0.272, 0.036), (68, 0.226, 0.048), (96, 0.208, 0.060), (124, 0.120, 0.075), (142, -0.06, 0.085)),
                                  ((52, 0.226, 0.028), (74, 0.186, 0.043), (98, 0.176, 0.050), (118, 0.090, 0.060), (130, -0.10, 0.070)))):
            pts = [hp.skull_pt(max(y, -0.04), p * s, gap) for p, y, gap in path]
            pts[-1].y = path[-1][1]
            hb.sweep(g, vc.spline(pts, per=2), [0.012, 0.026, 0.034, 0.037, 0.038, 0.037, 0.034, 0.026, 0.010],
                     (hb.HAIR, HAIR_DARK)[k], segs=6)
    geo = vc.Geo.adopt(g)
    geo.mats = [HAIR if m == hb.HAIR else m for m in geo.mats]
    c.geo.merge(geo)

    def scalp(y, a):
        side = abs(ov.adiff(a, 0))
        return y >= hp.interp(HEM, side) + 0.06 and not (86 < side < 135 and y < 0.42)  # not the hairline, not the ears

    c.regions.append({"y0": 0.19, "y1": 0.60, "arc": [0, 360], "cx": 0.0, "cz": 0.0, "capTop": True, "capBottom": False,
                      "mask": scalp})  # the scalp; the hanging part is loose


# --------------------------------------------------------------------------- garments
def _tip(a, centre, width):
    """1 at the azimuth `centre`, falling in a leaf-tip shape to 0 at +-width degrees."""
    return max(0.0, 1 - abs(ov.adiff(a, centre)) / width) ** 1.35


def elf_circlet(c, tight=0.0):
    """Slim gold circlet dipping to a point over the brow, green gem, one laurel leaf at each temple."""
    G = M("Gold")
    dip = lambda a: -0.060 * _tip(a, 0, 40)  # noqa: E731
    c.wrap_noear(G, 0.325, 0.372, rows=2, cols=56, t=0.052 - tight, emb=0.06, hem=dip, top=dip, dilate=1, check=False)
    c.regions.append({"y0": 0.292, "y1": 0.395, "arc": [44, 316], "cx": 0.0, "cz": 0.0, "capTop": False, "capBottom": False,
                      "mask": None})  # the band behind the dip; judged 0.04 studs inside these limits, i.e. under the band
    surf = vc.Surface(c.geo)
    h = surf.ray((0.0, 0.288, -4.0), (0, 0, 1))
    if h:
        ov.pad(c.geo, h[0], Vector((0, 0, -1)), 0.052, 0.036, 0.030, 0.03, GEM, segs=8)
    for s in (1, -1):
        pts = []
        for a, y in ((26, 0.345), (38, 0.375), (50, 0.405), (62, 0.420)):
            pts.append(vc.pol(y, a * s, (surf.radius(0.348, a * s) or 0.5) - (0.012 if a < 60 else 0.004)))
        hb.sweep(c.geo, pts, [0.022, 0.048, 0.036, 0.005], G, segs=6, flat=0.40, flat_axis=vc.pol(0.0, 44 * s, 1.0))


def _inner_hair(low, vi, g):
    """Hair vertices that lie more than 0.01 studs below the hair's own outer side, judged for the circlet only: nobody sees
    them, but the poke probe starts 0.3 studs inside the skull and reports them. The outer side of the hair still counts."""
    if g is None or getattr(g, "style", "") != "elf_circlet" or low.style not in ("elf_hair", "elf_hair_f"):
        return False
    if not hasattr(low, "outer_side"):
        low.outer_side = vc.Surface(low.geo)
    v = low.geo.verts[vi]
    r = low.outer_side.radius(v.y, math.degrees(math.atan2(v.x, -v.z)))
    return r is not None and math.hypot(v.x, v.z) < r - 0.01


def elf_cuirass(H, c, fit):
    """Slim breast and back plate with a leaf-point lower edge, gold rims and a raised leaf-vein ornament in front."""
    I, D = M("Iron"), M("Gold")
    low, dip, rim0, rim1, vein0 = fit["cuirass"]
    for cen in (0, 180):
        arc = (cen - 80, cen + 80)
        hem = lambda a, cen=cen: -dip * _tip(a, cen, 62)  # noqa: E731
        top = lambda a: -0.17 * H._sin2(a)  # noqa: E731
        H.curved_wrap(c, I, low, 0.50, rows=7, cols=12, arc=arc, t=0.060, emb=0.05, hem=hem, top=top, dilate=1)
        c.wrap(D, rim0, rim1, rows=2, cols=12, arc=arc, t=0.082, emb=0.05, hem=hem, top=hem, check=False)
        c.wrap(D, 0.455, 0.515, rows=2, cols=12, arc=arc, t=0.082, emb=0.02, hem=top, top=top, check=False)
    surf = vc.Surface(c.geo)

    def vein(ctrl, w):
        n = 6
        vc.strip(c.geo, surf, D, vc.front_rays(ctrl, n), height=0.022, emb=0.03,
                 widths=[w * (1 - 0.72 * k / (n - 1)) for k in range(n)])

    vein([(0.0, vein0), (0.0, 0.34)], 0.070)
    for s in (1, -1):  # a large leaf: outline and two pairs of veins
        vein([(0.0, vein0 + 0.14), (0.15 * s, -0.56), (0.27 * s, -0.30), (0.29 * s, -0.06), (0.20 * s, 0.14), (0.0, 0.34)], 0.055)
        for y in (-0.46, -0.20):
            vein([(0.0, y), (0.09 * s, y + 0.09), (0.18 * s, y + 0.22)], 0.040)


FIT_M = {  # garments with their own shape (not taken from the body surface); hero_elf_f.FIT_F has the same keys
    "gorgetWide": [(0.36, 0.62), (0.59, 0.57), (0.69, 0.49), (0.84, 0.34)],
    "gorgetDeep": {1: [(0.36, 0.480), (0.52, 0.445), (0.62, 0.350), (0.70, 0.300), (0.84, 0.265)],
                   -1: [(0.50, 0.500), (0.59, 0.460), (0.69, 0.375), (0.84, 0.290)]},
    "pauldron": (0.312, 0.330),  # radius of the lower and of the upper leaf
    "skirt": (0.70, 0.44, -0.60),  # half width, depth, hem height at the sides
    "circletTight": 0.0,
    # lower edge at the sides, depth of the leaf point, gold rim from/to, lowest point of the middle vein
    "cuirass": (-0.74, 0.20, -0.765, -0.700, -0.86),
    "pauldronTop": (0.90, 0.48),  # top of the upper leaf, height of its dome
    "beltSlit": 0.0,  # belt padding over the open sides of the skirt, so that it does not step in there
}


def elf_gorget(H, c, fit):
    """Small collar with a leaf point on breast and back and a gold rim; its sides end under the pauldrons."""
    I, D = M("Iron"), M("Gold")
    wide, deep = fit["gorgetWide"], fit["gorgetDeep"]

    def shape(y, a, r):  # smooth own ellipse: the body surface jumps at the shoulder and would kink the rim
        si, co = math.sin(math.radians(a)), math.cos(math.radians(a))
        return 1 / math.sqrt((si / hp.interp(wide, y)) ** 2 + (co / hp.interp(deep[1 if co >= 0 else -1], y)) ** 2)

    hem = lambda a: -0.30 * _tip(a, 0, 56) - 0.13 * _tip(a, 180, 56)  # noqa: E731
    reg = c.wrap(I, 0.69, 0.83, hem=hem, rows=5, cols=26, t=0.070, emb=0.07, dilate=1, shape=shape)
    reg["mask"] = lambda y, a: y >= 0.69 + hem(a) and abs(math.cos(math.radians(a))) > 0.55  # the sides belong to the pauldrons
    c.wrap(D, 0.675, 0.720, rows=2, cols=26, t=0.092, emb=0.07, hem=hem, top=hem, dilate=1, shape=shape, check=False)
    c.wrap(D, 0.805, 0.850, rows=2, cols=26, t=0.086, emb=0.06, dilate=1, shape=shape, check=False)


def elf_pauldron(H, c, fit):
    """Two overlapping leaves on the shoulder: a green one below, a silver one above, gold rims and a middle vein."""
    I, L, D = M("Iron"), LEAF, M("Gold")
    out, cx = 90.0 * c.outx, -0.075 * c.outx  # the axis of the leaning upper arm at the shoulder
    r_low, r_top = fit["pauldron"]
    crown_y, dome_h = fit["pauldronTop"]
    for mat, yb, yt, rad, dip, crown in ((L, 0.12, 0.50, r_low, 0.32, False), (I, 0.33, crown_y, r_top, 0.25, True)):
        hem = lambda a, dip=dip: -dip * _tip(a, out, 95)  # noqa: E731

        def dome(y, a, r, rad=rad):
            up = max(0.0, (y - 0.44) / dome_h)
            return rad * math.sqrt(max(0.05, 1 - up * up)) + 0.05 * vc.smoothstep(0.44, 0.0, y)

        reg = c.wrap(mat, yb, yt, rows=8 if crown else 4, cols=16, t=0.045, emb=0.05, cx=cx, hem=hem, cap_top=crown, shape=dome)
        reg["mask"] = lambda y, a, yb=yb, hem=hem: y >= yb + hem(a) and abs(ov.adiff(a, -out)) > 50.0
        c.wrap(D, yb - 0.012, yb + 0.036, rows=2, cols=16, t=0.064, emb=0.06, cx=cx, hem=hem, top=hem, shape=dome, check=False)
    vc.strip(c.geo, vc.Surface(c.geo), D, vc.cyl_rays([(0.72, out), (0.12, out)], 8, cx=cx), height=0.022, emb=0.03,
             widths=[0.030, 0.042, 0.050, 0.052, 0.050, 0.044, 0.034, 0.022])


def elf_belt(c, fit):
    """Slim leather belt with a gold leaf clasp and a green gem."""
    L, G = M("Leather"), M("Gold")
    pad = fit["beltSlit"]
    over = (lambda y, a, r: r + pad * (abs(abs(ov.adiff(a, 0)) - 90) < 24.0)) if pad else None
    c.wrap(L, -0.085, 0.085, rows=3, cols=28, t=0.050, emb=0.05, dilate=0, shape=over)
    h = ov.front_hit(c, 0.0, 0.0)
    if h:
        ov.pad(c.geo, h[0] + Vector((0, 0, -0.05)), Vector((0, 0, -1)), 0.125, 0.165, 0.05, 0.07, G, segs=12)
        ov.pad(c.geo, h[0] + Vector((0, 0, -0.095)), Vector((0, 0, -1)), 0.050, 0.065, 0.035, 0.03, GEM, segs=8)


def elf_tassets(H, c):
    """Leaf-shaped silver hip plates with a gold edge, one over each thigh."""
    flare = lambda y, a, r: 0.02 + 0.03 * vc.smoothstep(-0.2, -0.7, y)  # noqa: E731
    for cen in (-50, 50):
        H.tapered_plate(c, M("Iron"), -0.60, -0.11, lambda v: 22 * (0.10 + 0.90 * math.sin(math.pi * (0.02 + 0.62 * v))),
                        centre=cen, rows=8, cols=4, t=0.045, emb=0.04, shape=flare, lining=M("Gold"))


def elf_skirt(H, c, fit):
    """Tunic skirt: front and back panel with a leaf-point hem and gold trim, open at the sides."""
    half, deep, low = fit["skirt"]

    def shape(y, a, r):
        ra = math.radians(a)
        ell = 1.0 / math.sqrt((math.sin(ra) / half) ** 2 + (math.cos(ra) / deep) ** 2)
        f = vc.smoothstep(-0.12, -0.42, y)
        return r * (1 - f) + (ell + 0.06 * vc.smoothstep(-0.2, -0.8, y)) * f

    for cen in (0, 180):
        arc, hem = (cen - 74, cen + 74), lambda a, cen=cen: -0.20 * _tip(a, cen, 66)
        H.curved_wrap(c, M("Cloth_Red"), low, 0.19, hem=hem, rows=8, cols=14, arc=arc, t=0.045, emb=0.04, shape=shape)
        c.wrap(M("Gold"), low - 0.015, low + 0.035, rows=2, cols=14, arc=arc, t=0.062, emb=0.045, hem=hem, top=hem, shape=shape,
               check=False)


def elf_bracer(c):
    """Slim silver vambrace with a leaf point towards the elbow and gold rims."""
    I, D = M("Iron"), M("Gold")
    out = 90.0 * c.outx
    top = lambda a: 0.15 * _tip(a, out, 80)  # noqa: E731
    reg = c.wrap(I, -0.48, 0.10, rows=7, cols=16, t=0.036, emb=0.04, top=top)
    reg["mask"] = lambda y, a: y <= 0.10 + top(a)
    c.wrap(D, -0.505, -0.455, rows=2, cols=16, t=0.054, emb=0.05, check=False)
    c.wrap(D, 0.075, 0.120, rows=2, cols=16, t=0.054, emb=0.05, hem=top, top=top, check=False)


def elf_greaves(H, c):
    """One leaf-shaped shin plate from above the knee to the ankle, gold edge and middle vein."""
    H.tapered_plate(c, M("Iron"), -0.44, 0.60, lambda v: 10 + 46 * math.sin(math.pi * min(1.0, 0.12 + 0.86 * v)) ** 0.8,
                    rows=11, cols=8, t=0.045, emb=H.SHIN_EMB, bot=lambda u: 0.06 * u * u, lining=M("Gold"),
                    shape=lambda y, a, r: -0.012 + 0.020 * vc.smoothstep(-0.38, -0.16, y))
    vc.strip(c.geo, vc.Surface(c.geo), M("Gold"), vc.front_rays([(0.0, 0.52), (0.0, -0.36)], 8), height=0.020, emb=0.03,
             widths=[0.020, 0.040, 0.050, 0.050, 0.046, 0.040, 0.032, 0.022])


def elf_boot_leg(c):
    """High close leather boot shaft with a pointed cuff."""
    top = lambda a: 0.10 * _tip(a, 0, 75)  # noqa: E731
    reg = c.wrap(M("Leather"), -0.64, 0.06, rows=7, cols=18, t=0.030, emb=0.045, dilate=0, top=top)
    reg["mask"] = lambda y, a: y <= 0.06 + top(a)
    c.wrap(M("LeatherDark"), 0.02, 0.085, rows=2, cols=18, t=0.048, emb=0.05, dilate=0, hem=top, top=top, check=False)


def elf_boot_foot(H, c):
    H._shoe(c, M("Leather"), 0.040, rows=12, sole=M("LeatherDark"))


def register(H, row):
    fit = row["fit"]

    def S(name, cat, kind, desc, entries, excludes=()):
        st = ov.style(name, cat, kind, desc, excludes)
        for gen, slot, fn, *att in entries:
            ov.part(st, gen, slot, fn, att[0] if att else None)

    for name, v in {**PALETTE, **row.get("palette", {})}.items():
        cc.PALETTE[name] = v
    ov.TONES[TONE] = ((238, 200, 172), (206, 158, 130))
    cc.PALETTE[f"OrcV_Skin_{TONE}"] = (ov.TONES[TONE][0], 0.0, 0.58)
    cc.PALETTE[f"OrcV_SkinDark_{TONE}"] = (ov.TONES[TONE][1], 0.0, 0.62)
    vc.MAX_BODY_PART_TRIS = MAX_HEAD_TRIS
    ov.BODY_STYLES["Head"][row["headStyle"]] = lambda: build_head(row["face"])
    ov.PREFITTED.add(("Head", row["headStyle"]))
    H.register_hero_styles()
    hair, hair_text, hair_fn = row["hair"]
    S(hair, "hair", "accessory", hair_text, [("Head", "hair", hair_fn, "HairAttachment")])
    ov.FIT_SKIP.add(hair)  # hangs free down the back; the displacement fit would crumple the strands
    exempt = ov.ear_exempt
    ov.ear_exempt = lambda low, vi, g: exempt(low, vi, g) or _inner_hair(low, vi, g)
    S("elf_circlet", "armour", "shell", "slim gold circlet with a green gem and temple leaves",
      [("Head", "headgear", lambda c: elf_circlet(c, fit["circletTight"]), "HatAttachment")])
    S("elf_gorget", "armour", "shell", "close silver collar with leaf points and gold rims",
      [("UpperTorso", "cape", lambda c: elf_gorget(H, c, fit), "NeckAttachment")])
    S("elf_cuirass", "armour", "shell", "slim silver cuirass with gold rims and leaf veins",
      [("UpperTorso", "armour", lambda c: elf_cuirass(H, c, fit))])
    S("elf_pauldrons", "armour", "shell", "pair of two-leaf pauldrons, silver over green",
      [("UpperArm", "armour", lambda c: elf_pauldron(H, c, fit))])
    S("elf_skirt", "clothes", "shell", "green tunic skirt with side slits and a gold leaf-point hem",
      [("LowerTorso", "cloth", lambda c: elf_skirt(H, c, fit))])
    S("elf_tassets", "armour", "shell", "leaf-shaped silver hip plates",
      [("LowerTorso", "armour", lambda c: elf_tassets(H, c))])
    S("elf_bracers", "armour", "shell", "slim silver vambraces with a leaf point at the elbow",
      [("LowerArm", "armour", elf_bracer)])
    S("elf_greaves", "armour", "shell", "leaf-shaped silver shin plates with a gold edge",
      [("LowerLeg", "armour", lambda c: elf_greaves(H, c))])
    S("elf_boots", "clothes", "shell", "high close leather boots with a pointed cuff",
      [("LowerLeg", "footwear", elf_boot_leg), ("Foot", "footwear", lambda c: elf_boot_foot(H, c))])
    ov.FIT_SKIP.update(("elf_gorget", "elf_circlet", "elf_pauldrons"))  # own shapes with built-in clearance
    S("elf_belt", "armour", "shell", "slim belt with a gold leaf clasp", [("LowerTorso", "belt", lambda c: elf_belt(c, fit))])


# --------------------------------------------------------------------------- tables
SLOTS = [
    {"slot": "hair", "options": ["elf_hair"]},
    {"slot": "helm", "options": ["elf_circlet"]},
    {"slot": "collar", "options": ["elf_gorget"]},
    {"slot": "chest", "options": ["elf_cuirass"]},
    {"slot": "shoulders", "options": ["elf_pauldrons"]},
    {"slot": "forearms", "options": ["elf_bracers"]},
    {"slot": "skirt", "options": ["elf_skirt"]},
    {"slot": "tassets", "options": ["elf_tassets"]},
    {"slot": "belt", "options": ["elf_belt"]},
    {"slot": "shins", "options": ["elf_greaves", None], "bulkCap": {"LowerLeg": 0.10}},
    {"slot": "footwear", "options": ["elf_boots", "foot_wraps"], "bulkCap": {"LowerLeg": 0.08, "Foot": 0.18}},
]
_RIGID = "rigid pieces without joint relief or cloth simulation"
CROSS_OK = {  # same rules as heroes.CROSS_OK: measured overlaps, capped; unlisted, exceeded or stale entries are errors
    ("elf_gorget", "elf_pauldrons"): (134, "the sides of the collar end under the pauldrons; more in the bent pose"),
    ("elf_cuirass", "elf_pauldrons"): (258, f"the pauldrons overlap the cuirass top at the arm hole by design ({_RIGID})"),
    ("elf_cuirass", "elf_skirt"): (80, "the skirt waist lies under the lower edge of the cuirass"),
    ("elf_belt", "elf_cuirass"): (21, "the leaf point of the breastplate hangs over the belt clasp"),
}
KIT_PAIR_OK = {
    ("elf_boots", "elf_greaves", "same"): (130, "shin plate over the boot shaft: both are seated in the leg, so their buried "
                                                "walls and rims cross inside the solid"),
    ("elf_boots", "elf_boots", "cross"): (64, "the boot shaft ends inside the shoe of the same boot"),
}
_WRIST = ("elf-specific: the elf hand is built around a wrist ball of r 0.075 (hands.py wrist_ball_r), which its own check "
          "contains in both poses (handQa.ownWristBall, 0 outside); the shared 0.2 half ball is wider than the whole elf "
          "wrist. The wrist joint is covered by the forearm end. Hands stay at scale 1.")
ACCEPTED = [
    {"id": f"elf-hand-wrist-ball-{side.lower()}", "kind": "jointBall", "module": f"body.{side}Hand.{style}",
     "attachment": f"{side}WristRigAttachment", "radius": 0.2, "mode": "half-Y", "samples": 76, "maxOutside": cap,
     "reason": _WRIST} for side, style, cap in (("Left", "hero_open", 67), ("Right", "hero_grip", 65))]


def finish_spec(spec, row):
    """Elf wording for the fields the shared orc kit writes; numbers are untouched."""
    spec["race"] = "Elf"
    spec["description"] = (f"Selectable {row['sexWord']} elf hero on the 15-part R15 rig: a recipe of garment modules plus role, weaponClass "
                           "and weaponId; the weapon is not part of the model. DRAFT generator output, not production art; "
                           "unverified in Studio.")
    spec["generator"] = (f"tools/gen/characters/heroes.py --race {row['proportions']} (+ {row['files']}, hero_body.py, human_people.py, "
                         "orc_variants.py, variant_common.py, hands.py)")
    spec["provenance"] = ("procedural (no external mesh or texture); body from hero_body.py (elf row in "
                          f"{row['rowFile']}), head from human_people.py, reshaped in hero_elf.py, hands from hands.py (elf preset)")
    spec["fitTransform"]["note"] = "not used by this kit: body, head and hands are authored in the reference part frames"
    spec["fitTransform"]["parts"] = {}
    spec["bodyTypeNote"] = ("Per-part scale table of the elf hero (mesh, garments and rig attachments of a part scale "
                            "together). Child origin = parent origin + S_parent*parentAttachment - "
                            "S_child*childAttachment. Studio fit is UNVERIFIED.")
    spec["budgets"]["bodyPartNote"] = f"{MAX_HEAD_TRIS} applies to the head; every other body part is checked against 2000"
    spec["unverified"] = [u.replace("pitch -70 axe grip", "pitch -70 sword grip") for u in spec["unverified"]]
    for rec in spec["recipes"]:
        rec["attachments"]["weaponGripNote"] = ("WeaponGrips sword grip in the RIGHT hand, hand-local; the left hand is open; "
                                                "the weapon is attached at runtime")
    spec["qa"]["namedExemptions"] = [{
        "garment": "elf_circlet", "lower": row["hair"][0], "rule": "hair vertices more than 0.01 studs below the outer side of the hair",
        "reason": "hidden inner side of the hair shell, which the poke probe reports because it starts 0.3 studs inside the "
                  "skull. The outer side of the hair is still checked"}]
    spec["qa"]["notChecked"] = [
        "bent hip: the thighs (cloth-coloured body, no trouser garment) pass through skirt and tassets; body against garment is "
        "only checked in the standing pose", "hanging hair against a turned or tilted head: the bent pose does not move the neck"]
    body = spec["heroBody"]
    body["note"] = (f"X/Z authored at final size, height through bodyScale ({row['scaleWords']}); sizeStuds, centres and attachments in heroBody.parts are BEFORE bodyScale, the final values are "
                    f"bodyTypes.{row['bodyType']}.scaled*; wrist and grip attachments of the hands untouched")
    body["jointBallsStuds"] = {"note": "checked at final size (after bodyScale)", "unresolved": [],
                               "byPart": {g: {n: r for n, r, _m in rows} for g, rows in row["body"]["balls"].items()}}


ROW_M = {
    "proportions": "elf_m", "bodyType": "hero_elf_m", "body": ELF_M, "face": FACE_M, "fit": FIT_M, "headStyle": "elf_man",
    "hair": ("elf_hair", "long straight hair combed behind the ears, thin temple braids", elf_hair),
    "kitId": "characters-hero-elf-m-v1", "source": "assets/source/eldoria-hero-elf-m-v1.blend",
    "presetId": "hero_elf_m_v1", "presetName": "Elf blade lord", "meshPrefix": "ElfH_",
    "hands": hands.ELF, "slots": SLOTS, "crossOk": CROSS_OK, "kitPairOk": KIT_PAIR_OK, "accepted": ACCEPTED,
    "sexWord": "male", "files": "hero_elf.py", "rowFile": "hero_elf.py",
    "scaleWords": "torso and arms 1.06, legs 1.16, head 0.85 x 0.93 x 0.91",
}


def race_row(H, sex="m"):
    if sex == "f":
        import hero_elf_f  # imports this module, so only on demand
        row = hero_elf_f.ROW_F
    else:
        row = ROW_M
    body = row["body"]
    hbd.PROPORTIONS[row["proportions"]] = body
    return {
        "kitId": row["kitId"], "source": row["source"],
        "renderPrefix": f"{row['presetId']}-", "meshPrefix": row["meshPrefix"],
        "hands": dict(row["hands"], skin_mat=ob.SKIN, skin_tris=1200), "handPose": {"Right": "grip", "Left": "open"},
        "register": lambda: register(H, row), "slots": row["slots"], "skinZoneStyle": "elf_pauldrons", "coveredArms": True,
        "bodyType": row["bodyType"], "proportions": row["proportions"],
        "bodyTable": {gen: body["bodyScale"].get(gen, (1.0, 1.0, 1.0)) for gen in
                      ("Head", "UpperTorso", "LowerTorso", "UpperArm", "LowerArm", "UpperLeg", "LowerLeg", "Foot")},
        "crossOk": row["crossOk"], "kitPairOk": row["kitPairOk"], "acceptedFindings": row["accepted"], "unresolvedFailures": [],
        "acceptedNote": "only the named, capped elf findings in qa.acceptedFindings; every other finding is an error",
        "finishSpec": lambda spec: (finish_spec(spec, row), row.get("extraSpec", lambda s: None)(spec)),
        "presets": [{
            "id": row["presetId"], "name": row["presetName"], "role": "hero", "weaponClass": "sword",
            "weaponId": "SwordElfLeafBlade", "twoHanded": False, "skin": TONE,
            "recolor": {"OrcV_Iron": "ElfH_Silver", "OrcV_IronDark": "ElfH_Gold", "OrcV_Gold": "ElfH_Gold",
                        "OrcV_Cloth_Red": "ElfH_Green", "OrcV_Cloth_Green": "ElfH_Leaf", "OrcV_Cloth_Dark": "ElfH_Under",
                        "OrcV_Leather": "ElfH_Leather", "OrcV_LeatherDark": "ElfH_LeatherDark",
                        "OrcV_Cloth_Rag": "OrcV_LeatherTan", "OrcV_Fur_Dark": "OrcV_Fur_Tawny",
                        "Orc_Body_Eye": "ElfH_EyeWhite", "Orc_Body_Nail": "OrcV_Skin_elf_fair"},
            "body": {"Head": row["headStyle"], "Hand": "hero_grip", "LeftHand": "hero_open"},
            "picks": {"shins": "elf_greaves", "footwear": "elf_boots"},
        }],
    }
