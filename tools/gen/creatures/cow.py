"""Highland cow (Eldoria village pastures): 12 rigid mesh parts, RigKind "Quad", DRAFT.

Long shaggy ginger coat (shingled broad hair tufts lying against a stocky body), fringe over the eyes, very wide upward-curving horns,
broad muzzle, tufted tail. Same conventions and command line as deer.py; asset creatures-cow-v1. Own design.
Deterministic (fc.jitter is a fixed hash); refuses to overwrite an existing .blend or spec.
"""
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import farm_common as fc  # noqa: E402

wc, cr, cc, V = fc.wc, fc.cr, fc.cc, fc.V

cc.PALETTE.update({
    "Cow_Coat": ((180, 100, 42), 0.0, 0.95),
    "Cow_CoatLight": ((206, 128, 56), 0.0, 0.95),  # alternating locks, fringe
    "Cow_CoatDark": ((146, 76, 32), 0.0, 0.95),
    "Cow_Muzzle": ((190, 140, 120), 0.0, 0.7),
    "Cow_Horn": ((226, 210, 174), 0.0, 0.5),
    "Cow_Black": ((34, 26, 22), 0.0, 0.45),  # eyes, nostrils, hooves, horn tips
})
COAT, LIGHT, DARK, MUZZLE, HORN, BLACK = ("Cow_Coat", "Cow_CoatLight", "Cow_CoatDark", "Cow_Muzzle",
                                               "Cow_Horn", "Cow_Black")

ROOT_POS = (0.0, 2.9, 0.0)
NECK = (0.0, 3.6, -2.0)
TAIL1 = (0.0, 3.76, 2.46)
TAIL2 = (0.0, 2.9, 2.93)
TAIL_TIP = (0.0, 1.85, 2.98)
SHOULDER = (0.75, 2.6, -1.45)
CARPUS = (0.74, 1.18, -1.48)
HIP = (0.78, 2.75, 1.75)
STIFLE = (0.82, 1.8, 1.45)

BODY = wc.Body([(-2.5, 3.9, 2.4, 0.6), (-2.1, 4.35, 1.8, 1.05), (-1.3, 4.4, 1.6, 1.22), (-0.2, 4.15, 1.55, 1.25),
                (0.9, 4.1, 1.65, 1.25), (1.8, 4.2, 1.8, 1.17), (2.45, 4.05, 2.15, 0.9), (2.8, 3.7, 2.6, 0.45)], n=24)
FRONT = wc.Limb(
    [(0.72, 3.1, -1.45), SHOULDER, (0.74, 1.85, -1.45), CARPUS, (0.74, 0.65, -1.5), (0.74, 0.38, -1.55),
     (0.74, 0.04, -1.57)],
    [(0.45, 0.6), (0.5, 0.64), (0.34, 0.4), (0.26, 0.3), (0.2, 0.22), (0.23, 0.25), (0.27, 0.3)])
BACK = wc.Limb(
    [(0.75, 3.2, 1.75), HIP, (0.82, 2.2, 1.65), STIFLE, (0.82, 1.3, 1.95), (0.82, 0.95, 2.12), (0.82, 0.5, 2.0),
     (0.82, 0.04, 1.93)],
    [(0.5, 0.72), (0.56, 0.85), (0.46, 0.68), (0.34, 0.46), (0.23, 0.3), (0.21, 0.26), (0.2, 0.22), (0.27, 0.3)])
HEAD = wc.Limb(
    [(0, 3.45, -1.75), NECK, (0, 3.9, -2.6), (0, 4.0, -3.05), (0, 3.75, -3.45), (0, 3.3, -3.75), (0, 3.0, -3.9)],
    [(0.8, 0.9), (0.72, 0.82), (0.58, 0.66), (0.62, 0.62), (0.52, 0.5), (0.4, 0.36), (0.4, 0.33)])
TAIL = wc.Limb([(0, 3.9, 2.2), TAIL1, TAIL2, TAIL_TIP], [(0.2, 0.2), (0.2, 0.2), (0.13, 0.13), (0.11, 0.11)])
HORN_PTS = [(0.3, 4.45, -2.92), (0.95, 4.5, -2.95), (1.6, 4.55, -3.08), (2.15, 4.9, -3.2), (2.4, 5.5, -3.18)]
MATS = (COAT, LIGHT, COAT, DARK)


def shaggy(g, pts, width, thick, i, axis=(1, 0, 0)):
    """A broad, soft hair tuft: flat blade with a blunt rounded end (no spike)."""
    m = len(pts)
    ws = [width * f for f in ([1.0, 0.95, 0.5] if m == 3 else [1.0, 1.05, 0.95, 0.5][:m])]
    fc.blade(g, pts, ws, thick, MATS[i % 4], side_axis=axis, segs=6)


def surf(z, th, off):
    """Point on the torso surface at z, angle th (rad, from the back line), pushed out by off."""
    top, bot, hw = BODY.at(z)
    cy, hy = (top + bot) / 2, (top - bot) / 2
    return ((hw + off) * math.sin(th), cy + (hy + off) * math.cos(th))


def build_torso():
    g = cr.Geo()
    BODY.add(g, 3.0, COAT, segs=24, e=2.2)
    k = 0
    # Shingled rows of broad tufts that lie against the body (Highland skirt), right side, mirrored. Each tuft
    # follows the cross-section from th0 to th1 and lifts away slightly at its lower end.
    for row, (a0, a1) in enumerate(((12, 48), (40, 76), (68, 104), (96, 132), (122, 158), (146, 176))):
        z = -2.1 + 0.17 * (row % 2)
        while z < 2.6:
            j = fc.jitter(k)
            t0, t1 = math.radians(a0 + 4 * j), math.radians(a1 + 6 * fc.jitter(k, 1))
            pts = []
            for f, off in ((0.0, 0.06), (0.35, 0.09), (0.7, 0.13), (1.0, 0.18 + 0.05 * row / 5)):
                th = t0 + (t1 - t0) * f
                x, y = surf(z + 0.05 * f * (1 + j), th, off)
                pts.append((x, max(y, 0.9), z + 0.05 * f * (1 + j)))
            for s in (1, -1):
                shaggy(g, [V(s, p) for p in pts], 0.25, 0.055, k, axis=(0, 0, 1))
            k += 1
            z += 0.4
    return g


def build_head():
    g = cr.Geo()
    fc.swept(g, HEAD, 0, 6, 24, COAT, segs=18, cap0=0.15, cap1=0.14,
             fn=lambda s, a: MUZZLE if s >= 5.0 else None)
    cr.ellipsoid(g, (0, 2.98, -3.93), (0.47, 0.34, 0.27), MUZZLE, u=16, v=8, e=2.4)  # broad muzzle pad
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.22, 3.06, -4.17)), (0.09, 0.07, 0.06), BLACK, u=8, v=6)  # nostril
        cr.ellipsoid(g, V(s, (0.54, 4.0, -3.2)), (0.08, 0.1, 0.11), BLACK, u=10, v=6)  # eye
        a, b = V(s, (0.55, 4.15, -2.75)), V(s, (1.35, 3.92, -2.68))
        wc.leaf(g, a, b, 0.24, 0.08, COAT, segs=12)
        wc.ear_inner(g, a, b, 0.15, 0.05, MUZZLE, 0.08)
        horn = wc.Limb([V(s, p) for p in HORN_PTS], [(r, r) for r in (0.21, 0.18, 0.145, 0.1, 0.03)])
        ss = wc.sweep(g, horn, 0, 4, 21, HORN, segs=10)
        mids = wc.ring_mid(ss)
        wc.recolour_rings(g, len(g.islands) - 1, 10, lambda p, a: BLACK if mids[p] >= 3.35 else None)
    # Fringe (forelock) over brow and eyes, and a shaggy mane along the neck.
    for i, (x, ln) in enumerate(((0.0, 0.95), (0.16, 0.82), (0.31, 0.9), (0.47, 0.68))):
        for s in ((1,) if x == 0 else (1, -1)):
            shaggy(g, [V(s, p) for p in ((x * 0.6, 4.56, -2.83), (x, 4.52 - x * 0.2, -3.33),
                                         (x * 1.25, 4.56 - ln - x * 0.12, -3.62 - 0.05 * (1 - x)))], 0.17, 0.07, i + 1)
    k = 3
    for u, spread in ((1.3, 1.0), (1.8, 1.0), (2.35, 1.0), (2.9, 0.9)):
        c, (rx, rz) = HEAD.pos(u), HEAD.rad(u)
        for ang in (0, 45, 95, 140):
            a = math.radians(ang)
            x, y = rx * math.sin(a), c.y + rz * math.cos(a)
            for s in ((1,) if ang == 0 else (1, -1)):
                shaggy(g, [V(s, (x * 0.9, y - 0.05, c.z - 0.1)), V(s, (x * 1.08, y - 0.3, c.z + 0.18)),
                           V(s, (x * 1.12, y - 0.72 * spread, c.z + 0.35))], 0.2, 0.06, k,
                       axis=(1, 0, 0) if ang == 0 else (0, 0, 1))
            k += 1
    return g


def build_tail(s0, s1, tuft):
    g = cr.Geo()
    fc.swept(g, TAIL, s0, s1, 10, COAT, segs=12)
    if tuft:
        cr.ellipsoid(g, (0, 1.9, 2.98), (0.2, 0.4, 0.19), DARK, u=12, v=8)
        for i, x in enumerate((0.0, 0.12)):
            for s in ((1,) if x == 0 else (1, -1)):
                for dz in (-0.1, 0.1):
                    shaggy(g, [V(s, (x * 0.5, 2.2, 2.97 + dz * 0.5)), V(s, (x * 1.5, 1.7, 2.97 + dz)),
                               V(s, (x, 1.1 + 0.15 * i, 2.98 + dz))], 0.14, 0.09, 3)
    return g


def leg(limb, side, s0, s1, n, hoof=99, hair=()):
    g = fc.leg_part(limb, side, s0, s1, n, COAT, segs=16, fn=lambda s, a: BLACK if s >= hoof else None)
    k = 0
    for u, ln in hair:  # ring of locks around the leg at curve parameter u
        lm = fc.mirrored(limb, side)
        c, (rx, rz) = lm.pos(u), lm.rad(u)
        for i in range(8):
            a = math.radians(i * 45 + 20 * u)
            dx, dz = math.sin(a), math.cos(a)
            shaggy(g, [(c.x + dx * rx * 0.8, c.y + 0.1, c.z + dz * rz * 0.8),
                       (c.x + dx * (rx + 0.08), c.y - ln * 0.5, c.z + dz * (rz + 0.08)),
                       (c.x + dx * (rx + 0.04), c.y - ln, c.z + dz * (rz + 0.04))], 0.17, 0.05, k + i,
                   axis=(dz, 0, -dx))
        k += 1
    return g


def build_all():
    parts = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail(0, 2.3, False),
             "Tail2": build_tail(1.6, 3, True)}
    for lr, s in (("L", -1), ("R", 1)):
        parts["UpperLeg_F" + lr] = leg(FRONT, s, 0, 3.5, 14, hair=((1.7, 0.6), (2.5, 0.5)))
        parts["UpperLeg_B" + lr] = leg(BACK, s, 0, 3.7, 14, hair=((2.0, 0.65), (2.9, 0.55)))
        parts["LowerLeg_F" + lr] = leg(FRONT, s, 2.5, 6, 16, hoof=5.05, hair=((4.4, 0.45),))
        parts["LowerLeg_B" + lr] = leg(BACK, s, 2.4, 7, 20, hoof=6.15, hair=((5.6, 0.5),))
    return parts


JOINTS = fc.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)

SPECIES = wc.Species(
    name="Cow", asset_id="creatures-cow-v1",
    description="Highland cow for village pastures: long shaggy ginger coat of overlapping tufts, fringe over the eyes, very wide "
                "upward-curving horns, broad muzzle, tufted tail; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/cow.py",
    min_tris=100, max_tris=9000, max_total=24000, max_materials=6,
    withers_range=(4.2, 4.55), max_torso_top=4.65, ball_radius=0.1, root_pos=ROOT_POS,
    root_box={"sizeStuds": [2.4, 2.4, 5.4], "centreStuds": [0, 2.9, 0]}, hip_height=1.7,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=89.0, shoulder=SHOULDER, carpus=CARPUS,
    tip_checks=[("Head", (2.4, 5.5, -3.18), 0.2, BLACK)],
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"coat": "Cow_Coat with Cow_CoatLight and Cow_CoatDark hair locks and fringe",
                  "head": "Cow_Muzzle muzzle and inner ears, Cow_Horn horns with dark tips",
                  "hooves": "Cow_Black hooves, eyes and nostrils"},
    head_view_pad=0.1,
)
if __name__ == "__main__":
    fc.run(SPECIES, "cow.py")
