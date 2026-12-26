"""Elf leaf blade v2 (eldoria-weapon-toy-elf-leafblade-v2), traced after the owner's RobelioR design sheet.

The sheet is private. It was looked at and the shapes were traced BY EYE into the numeric tables below; this module
never reads it. Table frame ("trace units"): u to the right and v up as seen from the front (+X), guard gem at (0, 0),
pommel end v = -365, blade tip v = 742. One trace unit = (tip - pommel end) / 1107 metres, about 1.09 mm.
Y extents are those of the replaced v3 spec. Light and shade of the artwork are painted into the vertex colours.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import traced_lib as T  # noqa: E402
from traced_lib import gem_colour, gold, mix, poly, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-elf-leafblade-v2"
V_END, V_TIP = -365.0, 742.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Elf toy leaf blade v2 (traced)", weapon_type="leaf blade", race="elf",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-leaf-blade-sword-v3", replaces_row="SwordElfLeafBlade",
    supersedes="eldoria-weapon-toy-elf-leafblade-v1",
    supersedes_note="candidate replacing row SwordElfLeafBlade; the local v1 candidate is superseded by this one",
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; bbox centred in X and Z; double-edged, blade outline deliberately asymmetric as drawn",
    label="toy elf-leafblade v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# ================================================================ blade tables (trace units)
# Rows of the blade grid. A dict gives single columns another v: the diagonal step from fuller to point facet.
STEP_LO = {"RL": 545, "RR": 549, "F3": 558, "F4": 533, "R1": 528, "R2": 527, "OR": 526}
STEP_HI = {"RL": 555, "RR": 558, "F3": 566, "F4": 540, "R1": 534, "R2": 533, "OR": 532}
BLADE_ROWS = [(20, {}), (62, {}), (84, {}), (102, {}), (118, {}), (131, {}), (141, {}), (152, {}), (172, {}), (225, {}),
              (300, {}), (375, {}), (440, {}), (480, {}), (492, {}), (503, {}), (516, {}), (534, STEP_LO),
              (541, STEP_HI), (572, {}), (600, {}), (640, {}), (690, {}), (730, {})]
OUTLINE_L = [(20, -50), (50, -62), (84, -80), (102, -87), (131, -91), (141, -104), (152, -80), (172, -77), (300, -77),
             (480, -75), (492, -81), (503, -89), (514, -95), (526, -94), (541, -87), (572, -76), (600, -67), (640, -50),
             (690, -27), (730, -6), (742, 0)]
OUTLINE_R = [(20, 80), (50, 82), (62, 82), (84, 87), (95, 97), (106, 97), (118, 89), (131, 75), (141, 71), (225, 70),
             (300, 67), (375, 62), (440, 58), (480, 52), (492, 50), (503, 58), (516, 69), (526, 72), (534, 68),
             (572, 58), (600, 50), (640, 40), (690, 20), (730, 5), (742, 0)]
# inner drawn lines: L1 rim/fuller left, RL/RR ridge, R1 fuller/rim right, R2 groove inside the right rim
LINE = {
    "L1": [(20, -28), (62, -40), (84, -46), (102, -53), (118, -53), (131, -45), (152, -36), (172, -36), (225, -42),
           (375, -42), (440, -42), (480, -38), (503, -50), (518, -58), (534, -53), (572, -35), (600, -25), (640, -20),
           (690, -11), (730, -2.4)],
    "RL": [(20, -13), (102, -12), (300, -13), (440, -15), (516, -16), (572, -15), (600, -14), (640, -13), (690, -8), (730, -1.6)],
    "RR": [(20, 2), (131, 1), (225, -1), (375, -3), (516, -5), (600, -2), (690, 0), (730, 0)],
    "R1": [(20, 38), (62, 43), (102, 45), (131, 40), (225, 36), (300, 33), (375, 31), (440, 28), (480, 25), (492, 27),
           (503, 32), (516, 42), (530, 49), (545, 49), (572, 44), (600, 37), (640, 26), (690, 13), (730, 2.4)],
    "R2": [(20, 60), (62, 63), (102, 71), (118, 64), (131, 57), (225, 53), (375, 47), (440, 43), (480, 38), (492, 39),
           (503, 45), (516, 55), (530, 60), (572, 51), (600, 44), (640, 33), (690, 17), (730, 3.6)],
}
# half thickness (X) per column, trace units
HEIGHT = {
    "OL": [(20, 9), (742, 6)], "ML": [(20, 19), (600, 18), (742, 8)], "L1": [(20, 22), (600, 21), (742, 9)],
    "F1": [(20, 12), (560, 12), (600, 20), (742, 9)], "F2": [(20, 12), (560, 12), (600, 22), (742, 10)],
    "RL": [(20, 26), (600, 25), (742, 10)], "RR": [(20, 26), (600, 25), (742, 10)],
    "F3": [(20, 12), (559, 12), (565, 20), (640, 21), (742, 9)],
    "F4": [(20, 12), (533, 12), (539, 17), (640, 17), (742, 8)],
    "R1": [(20, 22), (516, 21), (600, 17), (742, 8)], "R2": [(20, 16), (516, 16), (742, 7)],
    "OR": [(20, 9), (742, 6)],
}
BLADE_COLS = ("OL", "ML", "L1", "F1", "F2", "RL", "RR", "F3", "F4", "R1", "R2", "OR")
# gradient stops per column: (v, sRGB)
PAINT = {
    "OL": [(20, "#DCEB9C"), (102, "#F2FACC"), (141, "#FAFBEC"), (172, "#EEF2CC"), (300, "#F0F0DC"), (480, "#F6F6E0"),
           (516, "#FDFDEE"), (600, "#FBFCE8"), (742, "#FAFCE4")],
    "ML": [(20, "#9CB440"), (84, "#B2C454"), (118, "#D8E694"), (152, "#C8CA6C"), (225, "#CED6A0"), (300, "#D2D8B4"),
           (440, "#CEDAB4"), (492, "#D2D488"), (516, "#E0E098"), (541, "#F2F6C4"), (572, "#E6EC94"), (640, "#EEF4B0"),
           (742, "#FBFCE6")],
    "L1": [(20, "#C4DE84"), (102, "#D2F2A4"), (152, "#C0EED0"), (225, "#AEE0A0"), (440, "#AEE8AA"), (503, "#CCEEA4"),
           (572, "#DCF2A2"), (600, "#E8F6A0"), (742, "#F8FBDC")],
    "F1": [(20, "#2F8C50"), (118, "#1E9464"), (172, "#30986C"), (225, "#2F8E3E"), (300, "#2C8438"), (440, "#3C9444"),
           (516, "#4CB252"), (555, "#62BC54"), (572, "#92CC60"), (600, "#DCEA8C"), (742, "#F6FAD0")],
    "F2": [(20, "#28844A"), (118, "#188A58"), (172, "#2A8C66"), (225, "#308A40"), (300, "#2A8236"), (440, "#38903F"),
           (516, "#4AAC52"), (572, "#58B050"), (600, "#B4D668"), (640, "#EAF498"), (742, "#F6FAD0")],
    "RL": [(20, "#D8F0B0"), (118, "#E4F8D0"), (225, "#CEF6C2"), (375, "#D6F6BA"), (516, "#DCFABC"), (600, "#E8F6A0"),
           (742, "#FAFCE0")],
    "RR": [(20, "#F8F4B0"), (102, "#F4FAD6"), (225, "#E4FAD0"), (375, "#D8F4AC"), (516, "#E2F6A2"), (600, "#EEF488"),
           (742, "#FAFCDC")],
    "F3": [(20, "#7C9A14"), (70, "#4C9420"), (110, "#3C9420"), (172, "#1E7A10"), (250, "#2C7A0C"), (320, "#4C8E14"),
           (410, "#7A9410"), (480, "#5C7606"), (520, "#768406"), (558, "#6E7604"), (566, "#E6E838"), (600, "#C2CA10"),
           (690, "#CCD820"), (742, "#F0F6A0")],
    "F4": [(20, "#4C9C18"), (110, "#207C0C"), (172, "#1A6C08"), (250, "#267006"), (320, "#4A8210"), (410, "#6C860A"),
           (480, "#788C08"), (516, "#989E0E"), (533, "#949A0C"), (540, "#DCE030"), (572, "#B2BC06"), (640, "#BAC60E"),
           (690, "#CAD824"), (742, "#F0F6A0")],
    "R1": [(20, "#98CC18"), (70, "#A4D81C"), (102, "#C4EE3C"), (131, "#DCF860"), (225, "#CCEC44"), (300, "#D8EC48"),
           (400, "#DCE63C"), (480, "#DEEA3C"), (516, "#D2DC28"), (534, "#C2CA14"), (572, "#C2CC18"), (640, "#CCDA2C"),
           (742, "#F4F8B0")],
    "R2": [(20, "#98CC18"), (62, "#98CC14"), (100, "#88B010"), (118, "#DAF864"), (131, "#CCEE44"), (200, "#98B80C"),
           (300, "#98B00A"), (400, "#A6BC14"), (450, "#AACE34"), (492, "#CCE444"), (520, "#D2DE30"), (572, "#D4E444"),
           (690, "#E8F490"), (742, "#F8FAC8")],
    "OR": [(20, "#C0E84C"), (102, "#E0FC80"), (131, "#DCF668"), (225, "#CCEC48"), (300, "#C8E848"), (400, "#CDE856"),
           (480, "#CCEC70"), (526, "#EAF68C"), (600, "#E0F07C"), (690, "#F0F8B0"), (742, "#FAFCE0")],
}

# guard arm, one half, mirrored: per station 8 points (u, v) from the top outline to the bottom outline:
# top outline, top rim (2), inlay or horn facet (2), bottom rim (2), bottom outline (the dark underside)
ARM = [
    [(28, 37), (28, 28), (28, 20), (28, 12), (28, -13), (28, -20), (28, -30), (28, -56)],
    [(62, 33), (62, 27), (62, 19), (62, 11), (62, -13), (62, -20), (62, -30), (62, -55)],
    [(98, 31), (98, 26), (98, 18), (98, 11), (98, -13), (98, -20), (98, -30), (98, -55)],
    [(126, 34), (126, 29), (128, 19), (130, 11), (130, -13), (128, -21), (125, -32), (122, -58)],
    [(147, 45), (148, 39), (150, 25), (151, 11), (151, -13), (149, -27), (146, -41), (140, -66)],
    [(153, 49), (155, 43), (156, 28), (157, 12), (157, -14), (155, -30), (151, -46), (147, -70)],
    [(176, 71), (180, 60), (184, 40), (186, 12), (185, -12), (181, -33), (174, -53), (166, -75)],
    [(197, 95), (202, 66), (204, 46), (204, 22), (203, -4), (199, -28), (192, -50), (180, -79)],
]
ARM_X = [(22, 40, 41, 31, 31, 41, 40, 24)] * 4 + [(21, 39, 40, 31, 31, 40, 39, 23), (21, 38, 39, 39, 39, 39, 38, 22),
         (18, 31, 33, 34, 34, 33, 31, 20), (12, 18, 21, 23, 23, 21, 19, 13)]
INLAY_COLS = (0, 1, 2, 3, 4)  # stations whose two middle points are the sunk inlay floor
# gold ramp value per point; left arm (u < 0) is in the light, right arm warmer
ARM_TONE_L = [(.70, .80, .50, .12, .36, .84, .36, .02), (.96, .86, .54, .14, .42, .92, .38, .02),
              (1.0, .86, .52, .18, .50, .92, .36, .02), (1.0, .86, .50, .20, .48, .90, .34, .03),
              (.98, .86, .46, .14, .24, .82, .36, .06), (.97, .86, .54, .42, .44, .74, .40, .12),
              (.99, .90, .76, .56, .54, .66, .60, .36), (1.0, 1.0, .97, .95, .95, .96, .97, .72)]
ARM_TONE_R = [(.60, .74, .48, .10, .26, .80, .32, .01), (.80, .80, .48, .10, .28, .88, .30, .01),
              (.90, .82, .46, .12, .30, .88, .28, .01), (.96, .82, .46, .12, .28, .88, .28, .02),
              (.99, .82, .42, .08, .16, .80, .30, .03), (1.0, .80, .46, .26, .28, .74, .34, .06),
              (1.0, .74, .50, .60, .56, .42, .66, .22), (1.0, .82, .56, .42, .40, .48, .74, .58)]
INLAY_TINT = {-1: "#A89C70", 1: "#B07C24"}  # greyish inlay on the lit arm, bronze on the other
# centre plate outline, clockwise from the top (right half, mirrored)
PLATE = [(0, 89), (15, 69), (30, 51), (46, 32), (57, -3), (47, -38), (32, -58), (17, -78), (0, -96)]
GEM = dict(c=(0, -4), r=(32, 40))
GEM_STOPS = [(0.0, "#0C4A38"), (0.3, "#1F8C6A"), (0.5, "#43C096"), (0.7, "#6EDDB4"), (0.86, "#A2F0D2"), (1.0, "#E6FFF4")]
# lathed parts: (radius, v, gold tone)
COLLAR = [(34, -60, .5), (41, -72, .52), (39, -85, .22), (33, -97, .04)]
GRIP = [(35, -92, 2), (37, -112, 0), (37, -148, 0), (37, -153, 1), (37, -158, 0), (37, -188, 0), (37, -193, 1),
        (37, -198, 0), (37, -222, 0), (36, -244, 1)]  # 1 = dark wrap groove between the gold side rails, 2 = shade only
GROOVE_DEPTH = 4
GRIP_ANG = [(-1.0, "#E8D888"), (-0.92, "#FBF4C4"), (-0.71, "#C6CC66"), (-0.38, "#C2D070"), (0.0, "#8CA436"),
            (0.38, "#4E7016"), (0.71, "#A8761C"), (0.92, "#DC9C2C"), (1.0, "#8A4A10")]
GROOVE = "#26390C"
# radius, v, gold tone at the left silhouette, centre, right silhouette
POMMEL = [(35, -236, (.90, .60, .24)), (48, -252, (.97, .80, .54)), (69, -281, (.99, .72, .50)),
          (70, -293, (1.0, .76, .62)), (42, -335, (.70, .46, .12)), (15, -359, (.52, .38, .08))]
POMMEL_FLAT = 0.84
PGEM = dict(c=(0, -281), r=(25, 18), x=(42, 55, 56, 61, 63))
PGEM_STOPS = [(0.0, "#22500E"), (0.35, "#4E9C30"), (0.6, "#86D060"), (0.82, "#B6F090"), (1.0, "#F0FFE0")]
SIDES = 16


# ================================================================ parts
def column_u(name, v):
    if name == "OL":
        return poly(OUTLINE_L, v)
    if name == "OR":
        return poly(OUTLINE_R, v)
    if name == "ML":
        return poly(OUTLINE_L, v) * 0.55 + poly(LINE["L1"], v) * 0.45
    if name in ("F1", "F2"):
        a, b = poly(LINE["L1"], v), poly(LINE["RL"], v)
        pad = min(4.0, (b - a) * 0.3)
        return a + pad if name == "F1" else b - pad
    if name in ("F3", "F4"):
        a, b = poly(LINE["RR"], v), poly(LINE["R1"], v)
        pad = min(4.0, (b - a) * 0.3)
        return a + pad if name == "F3" else b - pad
    return poly(LINE[name], v)



def build_blade(p):
    faces, sides = [], {}
    for side in (1, -1):
        rows = []
        for v0, over in BLADE_ROWS:
            row = []
            for c in BLADE_COLS:
                v = over.get(c, v0)
                row.append(p.v(column_u(c, v), v, side * poly(HEIGHT[c], v), ramp(PAINT[c], v), f"blade.{c}@{v}"))
            rows.append(row)
        sides[side] = rows
        faces += p.grid(rows)
    front, back = sides[1], sides[-1]
    for i in (0, -1):  # rim walls
        faces += p.grid([[r[i] for r in front], [r[i] for r in back]])
    loop = front[-1] + back[-1][::-1]
    faces += p.fan(loop, p.v(0, V_TIP, 0, ramp(PAINT["OL"], V_TIP), "blade.tip"))
    faces.append(p.f(*(front[0] + back[0][::-1])))
    p.finish(faces)


def build_arm(p, sign):
    tones = ARM_TONE_L if sign < 0 else ARM_TONE_R
    faces, sides = [], {}
    for side in (1, -1):
        cols = []
        for i, pts in enumerate(ARM):
            col = []
            for k, (u, v) in enumerate(pts):
                x, c = ARM_X[i][k], gold(tones[i][k])
                if i in INLAY_COLS and k in (3, 4):
                    c = mix(c, rgb(INLAY_TINT[sign]), 0.25 if k == 3 else 0.7)
                col.append(p.v(sign * u, v, side * x, c, f"arm{'LR'[sign > 0]}.{i}.{k}"))
            cols.append(col)
        sides[side] = cols
        faces += p.grid(cols)
    a, b = sides[1], sides[-1]
    for k in (0, -1):
        faces += p.grid([[c[k] for c in a], [c[k] for c in b]])
    for i in (0, -1):
        faces += p.grid([a[i], b[i]])
    p.finish(faces)


def build_plate(p):
    """Diamond plate with crest, setting and domed gem on both faces."""
    out = PLATE + [(-u, v) for u, v in reversed(PLATE[1:-1])]
    cu, cv = GEM["c"]
    ru, rv = GEM["r"]
    n = len(out)
    faces, rims = [], []
    for side in (1, -1):
        ell = []
        for u, v in out:
            a = math.atan2((v - cv) / rv, (u - cu) / ru)
            ell.append((math.cos(a), math.sin(a)))
        rings = [[], [], [], [], [], []]
        for (u, v), (c, s) in zip(out, ell):
            lit = -0.10 * (u / 53) + 0.12 * (v / 90)
            gu, gv = cu + ru * c, cv + rv * s
            rings[0].append(p.v(u, v, side * 42, gold(0.60 + 2.4 * lit), f"plate.rim.{round(u)}.{round(v)}"))
            rings[1].append(p.v(u * .62 + gu * .38, v * .62 + gv * .38, side * 51, gold(0.72 + 0.9 * lit)))
            rings[2].append(p.v(cu + (ru + 5) * c, cv + (rv + 5) * s, side * 49, gold(0.36 - .08 * c - .10 * s)))
            rings[3].append(p.v(gu, gv, side * 47, gem_colour(GEM_STOPS, c, s, -0.30), f"gem.base.{c:.2f}.{s:.2f}"))
            rings[4].append(p.v(cu + ru * .74 * c, cv + rv * .74 * s, side * 57,
                                gem_colour(GEM_STOPS, c * 1.1, s * .8, .02 + .10 * abs(s))))
            rings[5].append(p.v(cu + ru * .34 * c, cv + rv * .34 * s, side * 62,
                                gem_colour(GEM_STOPS, c * .5, s * .4, .16)))
        faces += p.grid(rings, closed=True, smooth=True)
        faces += p.fan(rings[5], p.v(cu, cv, side * 63, gem_colour(GEM_STOPS, 0, 0, .22), "gem.apex"), smooth=True)
        rims.append(rings[0])
    assert n == 16
    faces += p.grid(rims, closed=True)
    p.finish(faces)


def build_pommel_gem(p, side):
    cu, cv = PGEM["c"]
    ru, rv = PGEM["r"]
    n, x = 12, PGEM["x"]
    rings = [[] for _ in range(5)]
    for k in range(n):
        c, s = math.cos(2 * math.pi * k / n), math.sin(2 * math.pi * k / n)
        for i, (e, h) in enumerate(((8, x[0]), (6, x[1]), (0, x[2]))):
            col = gold(.84 - .10 * c + .12 * s) if i == 0 else rgb("#3C5210") if i == 1 else gem_colour(PGEM_STOPS, c, s, -.34)
            rings[i].append(p.v(cu + (ru + e) * c, cv + (rv + e) * s, side * h, col))
        rings[3].append(p.v(cu + ru * .66 * c, cv + rv * .66 * s, side * x[3],
                            gem_colour(PGEM_STOPS, c * .8, s * .8, .10), f"pgem.{k}"))
    faces = p.grid(rings[:4], closed=True, smooth=True)
    faces += p.fan(rings[3], p.v(cu, cv, side * x[4], gem_colour(PGEM_STOPS, 0, 0, .40), "pgem.apex"), smooth=True)
    faces.append(p.f(*rings[0]))
    p.finish(faces)


def build(p):
    with p.part("blade"):
        build_blade(p)
    with p.part("guard"):
        build_arm(p, -1)
        build_arm(p, 1)
        build_plate(p)
        T.lathe(p, "collar", COLLAR, lambda u, v, t, k: gold(t - .22 * u), sides=SIDES)
    with p.part("grip"):
        T.lathe(p, "grip", GRIP, lambda u, v, t, k: mix(ramp(GRIP_ANG, u), rgb(GROOVE), .8 if t and abs(u) < .5 else 0),
                groove=GROOVE_DEPTH, sides=SIDES)
    with p.part("pommel"):
        T.lathe(p, "pommel", POMMEL + [(1.5, V_END, (.4, .3, .1))],
                lambda u, v, t, k: gold(poly([(-1, t[0]), (-.3, t[1]), (.38, t[1]), (.71, t[2]), (1, t[2] + .06)], u)),
                POMMEL_FLAT, smooth=False, sides=SIDES)
        for side in (1, -1):
            build_pommel_gem(p, side)
