"""Elf toy shortsword v2 (eldoria-weapon-toy-elf-shortsword-v2), traced after the owner's RobelioR design sheet.

The sheet is private. The slender one-hand elf swords of the weapons-race-kit (elf row, "Schwert") were looked at and
traced BY EYE into the tables below; this module never reads the sheet. Frame ("trace units", 1 unit = 1 mm): u to the
right and v up as seen from the front (+X), v = 0 at the grip centre, pommel end v = -115, blade tip v = 753 (Y
extents of the replaced v3 spec).
Drawing, as read: a clearly curved scimitar-like blade (convex cutting edge toward trace +u = build -Z, the tip bends
back toward the spine; retraced after review as a circular-style arc, tip back on the grip axis) with lime edges around dark green fullers, a small
gold guard whose wings droop toward the grip and end in round knobs, one teal gem in the guard, a thin green grip with wrap bands, a round gold pommel.
It differs from the elf leaf blade (broad barbed blade, wide winged guard) in the curved blade and the small drooping guard.
Deviations from the sheet, on purpose: blade drawn slightly wider than on the sheet for readability; the curve is a
smooth arc (the sheet sword is tilted and blurred); the guard stays symmetric; no pommel gem.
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
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; bbox centred in X and Z (the guard is wider than the curved blade); curved blade, convex edge toward trace +u = build -Z, tip back on the grip axis; guard symmetric with drooping wings",
    label="toy elf-shortsword v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

V0, VT = 118.0, V_TIP
AMP = 54.0  # sagitta of the arc: the blade bulges toward +u (convex edge), tip returns to u = 0
HALF_W = [(V0, 38), (160, 42), (172, 52), (300, 64), (430, 68), (550, 60), (650, 42), (710, 22), (VT, 0)]
ROWS = [V0, 150, 168, 176, 210, 245, 280, 315, 350, 385, 420, 455, 490, 525, 560, 595, 630, 665, 700, 730, 746]
# fraction of the half width, half thickness, gradient stops (v, sRGB) per column
COLS = [
    ("OL", -1.00, 5, [(V0, "#C8E070"), (400, "#EEFAB0"), (VT, "#FDFEE8")]),
    ("E1", -0.70, 9, [(V0, "#9CC83A"), (300, "#BCE450"), (600, "#DCF28C"), (VT, "#F6FCD0")]),
    ("F1", -0.34, 11, [(V0, "#1C7A3C"), (300, "#26923E"), (520, "#58B450"), (700, "#B2DE6C"), (VT, "#EEFAB8")]),
    ("RG", 0.00, 15, [(V0, "#D4EEA0"), (400, "#E8F8C0"), (VT, "#FDFEE6")]),
    ("F2", 0.34, 11, [(V0, "#146A32"), (300, "#1E8034"), (520, "#46A044"), (700, "#98CC58"), (VT, "#E2F2A0")]),
    ("E2", 0.70, 9, [(V0, "#7CAA22"), (300, "#9CCA34"), (600, "#C0E066"), (VT, "#EAF6B4")]),
    ("OR", 1.00, 5, [(V0, "#A8C84C"), (400, "#D2EC84"), (VT, "#F6FCCC")]),
]


def sweep(v):
    t = (v - V0) / (VT - V0)
    return AMP * math.sin(math.pi * t ** 0.9)


def build_blade(p):
    faces, sides = [], {}
    for side in (1, -1):
        grid = []
        for v in ROWS:
            w, s = poly(HALF_W, v), sweep(v)
            grid.append([p.v(s + f * w, v, side * x, ramp(st, v), f"blade.{n}@{v}") for n, f, x, st in COLS])
        sides[side] = grid
        faces += p.grid(grid)
    front, back = sides[1], sides[-1]
    for i in (0, -1):
        faces += p.grid([[r[i] for r in front], [r[i] for r in back]])
    loop = front[-1] + back[-1][::-1]
    faces += p.fan(loop, p.v(0, VT, 0, rgb("#FDFEEA"), "blade.tip"))
    faces.append(p.f(*(front[0] + back[0][::-1])))
    p.finish(faces)


# guard arm: stations (u, dv, half height, half thickness); wings droop toward the grip and end in a knob. Everything
# below v = 77 stays outboard of |u| >= 87 (fist box)
GUARD_V = 101.0
ARM = [(0, 0, 24, 20), (34, -1, 22, 18), (72, 0, 21, 17), (96, -3, 20, 15), (116, -14, 18, 13), (134, -32, 16, 12),
       (148, -52, 15, 11), (156, -62, 22, 19), (164, -68, 26, 23), (172, -72, 22, 19), (177, -74, 12, 10)]
ARM_TONE = (.95, .86, .52, .24, .24, .52, .86, .95)


def build_guard(p):
    rings = []
    for sign in (-1, 1):
        for u, dv, h, t in (ARM[::-1] if sign < 0 else ARM[1:]):
            c = min(4.0, t * 0.45)
            pts = [(h, t - c), (h - c, t), (-h + c, t), (-h, t - c), (-h, -(t - c)), (-h + c, -t), (h - c, -t), (h, -(t - c))]
            ring = []
            for q, (y, x) in enumerate(pts):
                lit = -0.12 * sign * (u / 177) + 0.08 * (dv / 74)
                ring.append(p.v(sign * u, GUARD_V + dv + y, x, gold(ARM_TONE[q] + lit), f"guard.{sign}.{u}.{q}"))
            rings.append(ring)
    faces = p.grid(rings, closed=True)
    faces.append(p.f(*rings[0][::-1]))
    faces.append(p.f(*rings[-1]))
    p.finish(faces)
    stops = [(0.0, "#0C4A48"), (0.3, "#1F8C84"), (0.55, "#46C4B4"), (0.78, "#86E6D2"), (1.0, "#E4FFF6")]
    for side in (1, -1):
        n = 10
        rings2 = [[], [], []]
        for k in range(n):
            c, s = math.cos(2 * math.pi * k / n), math.sin(2 * math.pi * k / n)
            rings2[0].append(p.v(17 * c, GUARD_V + 23 * s, side * 20, gold(.40 - .1 * c - .1 * s), f"gem.set.{side}.{k}"))
            rings2[1].append(p.v(14 * c, GUARD_V + 19 * s, side * 25, gem_colour(stops, c, s, -.25), f"gem.mid.{side}.{k}"))
            rings2[2].append(p.v(7 * c, GUARD_V + 11 * s, side * 30, gem_colour(stops, c * .5, s * .5, .12), f"gem.hi.{side}.{k}"))
        apex = p.v(0, GUARD_V, side * 32, gem_colour(stops, 0, 0, .3), f"gem.apex.{side}")
        fs = p.grid(rings2, closed=True, smooth=True) + p.fan(rings2[2], apex, smooth=True) + [p.f(*rings2[0])]
        p.finish(fs)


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
