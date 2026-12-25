"""Shire draught horse (Eldoria villages): 12 rigid mesh parts, RigKind "Quad", DRAFT.

Tall massive bay horse with an arched neck, flowing black mane and tail, black lower legs turning into white
feathered hair over the hooves and a white blaze. Same conventions and command line as deer.py; asset
creatures-horse-v1. Own design. Deterministic (fc.jitter is a fixed hash); refuses to overwrite.
"""
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import farm_common as fc  # noqa: E402

wc, cr, cc, V = fc.wc, fc.cr, fc.cc, fc.V

cc.PALETTE.update({
    "Horse_Bay": ((122, 66, 36), 0.0, 0.7),
    "Horse_Mane": ((38, 28, 24), 0.0, 0.75),  # mane, tail, lower legs
    "Horse_White": ((238, 232, 218), 0.0, 0.85),  # blaze, feathering
    "Horse_Muzzle": ((84, 60, 52), 0.0, 0.7),
    "Horse_Hoof": ((74, 62, 50), 0.0, 0.5),
    "Horse_Black": ((18, 14, 12), 0.0, 0.3),  # eyes, nostrils
})
BAY, MANE, WHITE, MUZZLE, HOOF, BLACK = ("Horse_Bay", "Horse_Mane", "Horse_White", "Horse_Muzzle", "Horse_Hoof",
                                         "Horse_Black")

ROOT_POS = (0.0, 4.3, 0.0)
NECK = (0.0, 5.1, -2.05)
TAIL1 = (0.0, 5.55, 2.5)
TAIL2 = (0.0, 4.55, 3.22)
TAIL_TIP = (0.0, 3.05, 3.38)
SHOULDER = (0.72, 3.9, -1.6)
CARPUS = (0.7, 1.8, -1.62)
HIP = (0.75, 4.1, 1.8)
STIFLE = (0.8, 2.8, 1.45)

BODY = wc.Body([(-2.6, 5.45, 3.9, 0.55), (-2.15, 6.02, 3.25, 1.15), (-1.4, 6.08, 3.0, 1.28),
                (-0.4, 5.6, 3.1, 1.15), (0.7, 5.62, 3.25, 1.14), (1.7, 6.0, 3.35, 1.3), (2.4, 5.8, 3.75, 0.98),
                (2.85, 5.25, 4.3, 0.45)], n=26)
FRONT = wc.Limb(
    [(0.68, 4.5, -1.6), SHOULDER, (0.7, 2.85, -1.55), CARPUS, (0.7, 1.0, -1.66), (0.7, 0.55, -1.73),
     (0.7, 0.04, -1.78)],
    [(0.45, 0.66), (0.47, 0.64), (0.33, 0.43), (0.25, 0.3), (0.19, 0.22), (0.21, 0.24), (0.3, 0.34)])
BACK = wc.Limb(
    [(0.72, 4.75, 1.8), HIP, (0.8, 3.35, 1.72), STIFLE, (0.8, 2.0, 2.0), (0.8, 1.55, 2.2), (0.8, 0.75, 2.02),
     (0.8, 0.04, 1.94)],
    [(0.52, 0.82), (0.57, 0.92), (0.42, 0.64), (0.3, 0.42), (0.22, 0.3), (0.2, 0.26), (0.19, 0.23), (0.3, 0.35)])
NECKL = wc.Limb(
    [(0, 4.7, -1.65), NECK, (0, 6.3, -2.48), (0, 7.14, -2.85), (0, 7.45, -3.38)],
    [(1.0, 1.2), (0.92, 1.14), (0.72, 0.98), (0.55, 0.76), (0.42, 0.54)])
FACE = wc.Limb(
    [(0, 7.5, -3.1), (0, 7.5, -3.65), (0, 6.9, -4.15), (0, 6.2, -4.6), (0, 5.75, -4.82)],
    [(0.42, 0.5), (0.58, 0.66), (0.46, 0.56), (0.38, 0.42), (0.37, 0.36)])
TAIL = wc.Limb([(0, 5.5, 2.2), TAIL1, (0, 5.25, 3.08), TAIL2, (0, 3.8, 3.34), TAIL_TIP],
               [(0.26, 0.26), (0.29, 0.29), (0.34, 0.32), (0.38, 0.33), (0.34, 0.29), (0.22, 0.2)])


def hair(g, pts, width, thick, mat, axis=(1, 0, 0)):
    """A broad soft hair clump: flat blade with a blunt rounded end (no spike)."""
    m = len(pts)
    ws = [width * f for f in ([1.0, 0.95, 0.55] if m == 3 else [1.0, 1.05, 0.95, 0.55][:m])]
    fc.blade(g, pts, ws, thick, mat, side_axis=axis, segs=6)


def build_torso():
    g = cr.Geo()
    BODY.add(g, 4.5, BAY, segs=26, e=2.2, cap0=0.12, cap1=0.12)
    return g


def build_head():
    g = cr.Geo()
    fc.swept(g, NECKL, 0, 4, 20, BAY, segs=18, cap0=0.15, cap1=0.2)
    zs = fc.swept(g, FACE, 0, 4, 18, BAY, segs=18, cap0=0.18, cap1=0.14,
                  fn=lambda s, a: MUZZLE if s >= 3.3 else (WHITE if s >= 0.8 and wc.near(a, 270, 30) else None))
    assert zs
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.5, 7.5, -3.8)), (0.085, 0.11, 0.13), BLACK, u=10, v=6)  # eye
        cr.ellipsoid(g, V(s, (0.22, 5.85, -4.8)), (0.07, 0.11, 0.07), BLACK, u=8, v=6)  # nostril
        a, b = V(s, (0.3, 8.0, -3.25)), V(s, (0.5, 8.75, -3.2))
        wc.leaf(g, a, b, 0.2, 0.08, BAY, segs=12)
        wc.ear_inner(g, a, b, 0.11, 0.045, MANE, 0.08)
    # Mane: two shingled rows of broad clumps lying against the neck side (right side, mirrored), crest to side.
    # Clumps follow the neck cross-section, so no tip can end inside the torso (checked: u >= 1.0, short drop).
    for row, (th0, th1, u0, du, n) in enumerate(((5, 66, 1.0, 0.2, 14), (50, 104, 1.7, 0.2, 10))):
        for i in range(n):
            u = u0 + i * du + 0.1 * row
            c, (rx, rz) = NECKL.pos(u), NECKL.rad(u)
            t = NECKL.tangent(u)
            up = t.cross(V(1, (1, 0, 0)))
            if up.z < 0:
                up = -up
            up = up.normalized()
            e0, e1 = math.radians(th0 + 4 * fc.jitter(i, row)), math.radians(th1 + 6 * fc.jitter(i, row + 2))
            for s in (1, -1):
                pts = []
                for f, off in ((0.0, 0.05), (0.35, 0.08), (0.7, 0.12), (1.0, 0.15 + 0.04 * row)):
                    th = e0 + (e1 - e0) * f
                    q = c + up * (rz * math.cos(th) + off * math.cos(th)) + t * (0.3 * f)
                    pts.append((s * (rx * math.sin(th) + off * math.sin(th) + 0.02), q.y, q.z))
                hair(g, pts, 0.27, 0.05, MANE, axis=(t.x, t.y, t.z))
    for x in (0.0, 0.15):
        for s in ((1,) if x == 0 else (1, -1)):
            hair(g, [V(s, (x * 0.5, 8.1, -3.3)), V(s, (x, 8.12 - x, -3.95)), V(s, (x * 1.4, 7.6 - x, -4.25))],
                 0.15, 0.06, MANE)
    return g


def build_tail(s0, s1, k0):
    g = cr.Geo()
    fc.swept(g, TAIL, s0, s1, 12, MANE, segs=12)
    for i, u in enumerate((s0 + 0.35, (s0 + s1) / 2, s1 - 0.6)):  # flowing strands around the tail
        c, (rx, rz) = TAIL.pos(u), TAIL.rad(u)
        for j, x in enumerate((0.0, 0.7, 1.0)):
            for s in ((1,) if x == 0 else (1, -1)):
                y_end = max(c.y - 1.35 - 0.2 * fc.jitter(k0 + i + j), 2.0)
                z = c.z + rz * (0.8 if x < 0.9 else 0.1)
                hair(g, [(s * x * rx * 0.6, c.y + 0.15, z - 0.2), (s * x * rx * 1.1, (c.y + y_end) / 2, z + 0.15),
                         (s * x * rx * 0.8, y_end, z + 0.06)], 0.19, 0.08, MANE)
    return g


def leg(limb, side, s0, s1, n, dark_from, hoof=99):
    def zone(s, a):
        if s >= hoof:
            return HOOF
        if s >= hoof - 2.2:
            return WHITE  # white socks and feathering (Shire)
        return MANE if s >= dark_from else None
    return fc.leg_part(limb, side, s0, s1, n, BAY, segs=16, fn=zone)


def feather(g, limb, side, u):
    """White feathering: two rings of locks flaring out over the hoof."""
    lm = fc.mirrored(limb, side)
    c, (rx, rz) = lm.pos(u), lm.rad(u)
    for ring, (dy, flare, count) in enumerate(((0.35, 0.07, 9), (0.0, 0.1, 10))):
        for i in range(count):
            a = 2 * math.pi * (i + 0.5 * ring) / count
            dx, dz = math.sin(a), math.cos(a)
            top = c.y + 0.3 + dy
            hair(g, [(c.x + dx * rx * 0.8, top, c.z + dz * rz * 0.8),
                     (c.x + dx * (rx + flare * 0.6), top - 0.3, c.z + dz * (rz + flare * 0.6)),
                     (c.x + dx * (rx + flare), max(top - 0.62, 0.1), c.z + dz * (rz + flare))], 0.16, 0.05, WHITE,
                 axis=(dz, 0, -dx))


def build_all():
    parts = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail(0, 3.4, 0),
             "Tail2": build_tail(2.6, 5, 7)}
    for lr, s in (("L", -1), ("R", 1)):
        parts["UpperLeg_F" + lr] = leg(FRONT, s, 0, 3.5, 14, 2.6)
        parts["UpperLeg_B" + lr] = leg(BACK, s, 0, 3.7, 14, 3.4)
        parts["LowerLeg_F" + lr] = leg(FRONT, s, 2.5, 6, 16, 2.6, hoof=5.25)
        parts["LowerLeg_B" + lr] = leg(BACK, s, 2.4, 7, 20, 3.4, hoof=6.3)
        feather(parts["LowerLeg_F" + lr], FRONT, s, 4.9)
        feather(parts["LowerLeg_B" + lr], BACK, s, 6.0)
    return parts


JOINTS = fc.quad_joints(ROOT_POS, NECK, TAIL1, TAIL2, SHOULDER, HIP, CARPUS, STIFLE)

SPECIES = wc.Species(
    name="Horse", asset_id="creatures-horse-v1",
    description="Shire draught horse for the villages: tall and massive bay with an arched neck, long black mane "
                "and tail, white feathered lower legs (soft clumps) and a white blaze; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/horse.py",
    min_tris=100, max_tris=9000, max_total=24000, max_materials=6,
    withers_range=(5.9, 6.2), max_torso_top=6.3, ball_radius=0.1, root_pos=ROOT_POS,
    root_box={"sizeStuds": [2.3, 3.0, 5.6], "centreStuds": [0, 4.3, 0]}, hip_height=2.8,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=89.0, shoulder=SHOULDER, carpus=CARPUS,
    tip_checks=[("Head", (0.39, 5.9, -4.74), 0.12, MUZZLE)],
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"coat": "Horse_Bay body, neck, head and upper legs",
                  "points": "Horse_Mane mane, forelock, tail and lower legs; Horse_White blaze and feathering",
                  "face": "Horse_Muzzle nose, Horse_Black eyes and nostrils", "hooves": "Horse_Hoof"},
    head_view_pad=0.1,
)
if __name__ == "__main__":
    fc.run(SPECIES, "horse.py")
