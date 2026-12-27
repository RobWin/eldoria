"""Elf toy shortsword v2 (eldoria-weapon-toy-elf-shortsword-v2), traced after the owner's RobelioR design sheet.

The sheet is private. The one-hand elf swords of the weapons-race-kit (elf row, "Schwert") were looked at and traced BY
EYE into the tables below; this module never reads the sheet. Frame ("trace units", 1 unit = 1 mm): u to the right and
v up as seen from the front (+X), v = 0 at the grip centre, pommel end v = -115, blade tip v = 753 (Y extents of the
replaced v3 spec).
Revision 2 (owner: the evenly curved thin blade "looks like a banana"): now a BROAD leaf blade with an essentially
straight axis (sweep 9 mm at most), pinched waist near the guard, small barbs just above it, widest in the upper third
(half width 98), straight sharp angled taper to the tip, raised midrib, painted lime ribs and dark green fullers; a chunky
sheet-like gold guard with a teal gem on each face and a round gold pommel with a gem on each face. It differs from the
elf leaf blade (waist-less long blade widest low, big diamond plate guard, tall pommel gem) in the upper-third swelling,
the pinched waist with small barbs, the straight tip taper and the plain slab guard.
Deviations from the sheet, on purpose: blade drawn slightly wider than on the sheet for readability; the guard stays
symmetric.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import traced_lib as T  # noqa: E402
from traced_lib import gem_colour, gold, mix, poly, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-elf-shortsword-v2"
V_END, V_TIP = -115.0, 753.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Elf toy shortsword v2 (traced)", weapon_type="shortsword", race="elf",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-elven-shortsword-v3", replaces_row="SwordElfShort",
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; bbox centred in X and Z (the guard is wider than the blade); broad leaf blade, almost straight axis (sweep at most 9 mm toward build -Z), waist and small barbs near the guard, widest in the upper third; guard symmetric slab with gems",
    label="toy elf-shortsword v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

V0, VT = 118.0, V_TIP
AMP = 9.0  # sagitta of the almost straight axis; the tip returns to u = 0
# half width: pinched waist, small barbs, slow swelling to the widest point in the upper third, straight sharp taper
HALF_W = [(V0, 32), (150, 26), (170, 24), (192, 62), (215, 54), (260, 48), (340, 52), (430, 68), (520, 90), (575, 98),
          (620, 92), (690, 44), (VT, 0)]
ROWS = [V0, 150, 170, 182, 192, 200, 215, 240, 270, 300, 340, 385, 430, 475, 520, 550, 575, 600, 620, 650, 690, 720, 746]
# fraction of the half width, half thickness (raised midrib, ribs, fullers), gradient stops (v, sRGB) per column
COLS = [
    ("OL", -1.00, 5, [(V0, "#C8E070"), (400, "#EEFAB0"), (VT, "#FDFEE8")]),
    ("E1", -0.80, 9, [(V0, "#9CC83A"), (300, "#BCE450"), (600, "#DCF28C"), (VT, "#F6FCD0")]),
    ("R1", -0.58, 13, [(V0, "#B8E040"), (300, "#CCEC5C"), (600, "#E4F69C"), (VT, "#F8FCD8")]),
    ("F1", -0.36, 10, [(V0, "#1C7A3C"), (300, "#26923E"), (520, "#4CA84A"), (700, "#A0D460"), (VT, "#EEFAB8")]),
    ("M1", -0.13, 21, [(V0, "#D4EEA0"), (400, "#E8F8C0"), (VT, "#FDFEE6")]),
    ("RG", 0.00, 25, [(V0, "#E0F4B0"), (400, "#F0FAD0"), (VT, "#FDFEE6")]),
    ("M2", 0.13, 21, [(V0, "#A8CC68"), (400, "#BCDC80"), (VT, "#E2F2A8")]),
    ("F2", 0.36, 10, [(V0, "#146A32"), (300, "#1E8034"), (520, "#3C9840"), (700, "#90C856"), (VT, "#E2F2A0")]),
    ("R2", 0.58, 13, [(V0, "#98C834"), (300, "#B4DC4C"), (600, "#D4EC84"), (VT, "#F0F8C0")]),
    ("E2", 0.80, 9, [(V0, "#7CAA22"), (300, "#9CCA34"), (600, "#C0E066"), (VT, "#EAF6B4")]),
    ("OR", 1.00, 5, [(V0, "#A8C84C"), (400, "#D2EC84"), (VT, "#F6FCCC")]),
]


def sweep(v):
    t = (v - V0) / (VT - V0)
    return AMP * math.sin(math.pi * t)


def taper(v):
    return 1.0 - 0.45 * (v - V0) / (VT - V0)  # the midrib flattens toward the tip


def build_blade(p):
    faces, sides = [], {}
    for side in (1, -1):
        grid = []
        for v in ROWS:
            w, s = poly(HALF_W, v), sweep(v)
            grid.append([p.v(s + f * w, v, side * x * taper(v), ramp(st, v), f"blade.{n}@{v}") for n, f, x, st in COLS])
        sides[side] = grid
        faces += p.grid(grid)
    front, back = sides[1], sides[-1]
    for i in (0, -1):
        faces += p.grid([[r[i] for r in front], [r[i] for r in back]])
    loop = front[-1] + back[-1][::-1]
    faces += p.fan(loop, p.v(0, VT, 0, rgb("#FDFEEA"), "blade.tip"))
    faces.append(p.f(*(front[0] + back[0][::-1])))
    p.finish(faces)


# guard arm: stations (u, dv, half height, half thickness); a chunky slab whose wings flare slightly up and end square.
# Below v = 77 only |u| >= 87 (fist box); the slab centre sits at GUARD_V
GUARD_V = 114.0
ARM = [(0, 0, 33, 25), (40, 0, 33, 25), (84, 0, 33, 24), (120, 2, 34, 23), (150, 8, 38, 22), (168, 14, 44, 20),
       (176, 18, 46, 17), (180, 19, 40, 11)]
ARM_TONE = (.95, .86, .52, .24, .24, .52, .86, .95)


def build_guard(p):
    rings = []
    for sign in (-1, 1):
        for u, dv, h, t in (ARM[::-1] if sign < 0 else ARM[1:]):
            c = min(7.0, t * 0.45)
            pts = [(h, t - c), (h - c, t), (-h + c, t), (-h, t - c), (-h, -(t - c)), (-h + c, -t), (h - c, -t), (h, -(t - c))]
            ring = []
            for q, (y, x) in enumerate(pts):
                lit = -0.12 * sign * (u / 180) + 0.10 * (dv / 19)
                ring.append(p.v(sign * u, GUARD_V + dv + y, x, gold(ARM_TONE[q] + lit), f"guard.{sign}.{u}.{q}"))
            rings.append(ring)
    faces = p.grid(rings, closed=True)
    faces.append(p.f(*rings[0][::-1]))
    faces.append(p.f(*rings[-1]))
    p.finish(faces)
    for side in (1, -1):
        n = 10
        rings2 = [[], [], []]
        for k in range(n):
            c, s = math.cos(2 * math.pi * k / n), math.sin(2 * math.pi * k / n)
            rings2[0].append(p.v(21 * c, GUARD_V + 25 * s, side * 25, gold(.40 - .1 * c - .1 * s), f"gem.set.{side}.{k}"))
            rings2[1].append(p.v(17 * c, GUARD_V + 21 * s, side * 30, gem_colour(stops, c, s, -.25), f"gem.mid.{side}.{k}"))
            rings2[2].append(p.v(9 * c, GUARD_V + 12 * s, side * 35, gem_colour(stops, c * .5, s * .5, .12), f"gem.hi.{side}.{k}"))
        apex = p.v(0, GUARD_V, side * 38, gem_colour(stops, 0, 0, .3), f"gem.apex.{side}")
        fs = p.grid(rings2, closed=True, smooth=True) + p.fan(rings2[2], apex, smooth=True) + [p.f(*rings2[0])]
        p.finish(fs)


stops = [(0.0, "#0C4A48"), (0.3, "#1F8C84"), (0.55, "#46C4B4"), (0.78, "#86E6D2"), (1.0, "#E4FFF6")]
GRIP_ANG = [(-1.0, "#D2DC82"), (-0.5, "#A4BC4A"), (0.1, "#6C8E2C"), (0.6, "#46661C"), (1.0, "#2E4812")]
GROOVE = "#1C2E0A"


def build(p):
    with p.part("blade"):
        build_blade(p)
    with p.part("guard"):
        build_guard(p)
    with p.part("grip"):
        prof = [(14, 84, 0)] + [(17, v, k % 2) for k, v in enumerate(range(76, -52, -14))] + [(15, -60, 0)]
        T.lathe(p, "grip", prof, lambda u, v, t, k: mix(ramp(GRIP_ANG, u), rgb(GROOVE), .7 if t and abs(u) < .6 else 0),
                groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "pommel", [(12, -58, (.6, .4, .12)), (22, -68, (.9, .6, .3)), (29, -84, (.99, .76, .52)),
                              (27, -98, (.9, .62, .3)), (15, -109, (.62, .42, .1)), (5, V_END, (.5, .34, .08))],
                lambda u, v, t, k: gold(poly([(-1, t[0]), (-.3, t[1]), (.4, t[1]), (.75, t[2]), (1, t[2] + .05)], u)),
                smooth=False, sides=12)
        for side in (1, -1):
            rs = [[], [], []]
            for k in range(10):
                c, sn = math.cos(2 * math.pi * k / 10), math.sin(2 * math.pi * k / 10)
                rs[0].append(p.v(14 * c, -84 + 16 * sn, side * 25, gold(.40 - .1 * c - .1 * sn), f"pg.set.{side}.{k}"))
                rs[1].append(p.v(11 * c, -84 + 13 * sn, side * 30, gem_colour(stops, c, sn, -.25), f"pg.mid.{side}.{k}"))
                rs[2].append(p.v(5.5 * c, -84 + 7 * sn, side * 34, gem_colour(stops, c * .5, sn * .5, .12), f"pg.hi.{side}.{k}"))
            apex = p.v(0, -84, side * 36, gem_colour(stops, 0, 0, .3), f"pg.apex.{side}")
            p.finish(p.grid(rs, closed=True, smooth=True) + p.fan(rs[2], apex, smooth=True) + [p.f(*rs[0])])
