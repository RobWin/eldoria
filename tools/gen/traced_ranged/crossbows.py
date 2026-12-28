"""The two toy crossbows (raw frame, mm, see rlib.py): human hunting crossbow and dwarf heavy crossbow. Original designs in
the accepted traced toy style. One builder, one parameter table per crossbow. Muzzle +Z, flight groove on +Y (between two
rails), prod along X (bent back toward the butt, tips canted up), modelled uncocked string straight between the prod nocks
and above the rails, steel lock below a horn roller nut, trigger and guard under the stock, foot stirrup at the muzzle.
Parts: blade = prod and string, guard = lock, nut, trigger, rest and lashing, grip = stock, wrap and rails,
pommel = butt plate and stirrup.
"""

import rlib as R
from bows import HEMP
from rlib import B, mix, ramp, rgb, shade

AMBER = [(0.0, "#4A1C04"), (0.3, "#9A4A0C"), (0.6, "#E08A1C"), (0.85, "#F8C040"), (1.0, "#FFE890")]
DARKOAK = [(0.0, "#0E0A08"), (0.3, "#2A1C12"), (0.6, "#4E3622"), (0.85, "#7A5A3A"), (1.0, "#A88A5E")]
IRON = [(0.0, "#16181A"), (0.3, "#33383C"), (0.6, "#5C646A"), (0.85, "#8E989E"), (1.0, "#C2CCD0")]


def human():
    return dict(
        FL=30.0, RT=39.0, gw=9.0, ro=22.0, rail_zs=[70, 120, 200, 300, 430, 480], gz=300.0,
        secs=[(-296, -26, 26, -86, 8, 8), (-250, -27, 27, -74, 18, 8), (-150, -25, 25, -52, 28, 8), (-60, -22, 22, -31, 31, 7),
              (60, -22, 22, -31, 31, 7), (120, -24, 24, -30, 30, 6), (300, -23, 23, -26, 30, 6), (430, -22, 22, -22, 30, 6),
              (505, -17, 17, -16, 28, 5)],
        butt=(-305.0, -296.0), wrist=(-50.0, 50.0, 8.0), stock=B.WOOD, wrap=B.LEATHER, metal=B.STEEL, lash=B.LEATHER,
        prod=[(0, 8, 424, 14, 10), (60, 9, 421, 13.5, 9.5), (120, 13, 409, 12.5, 8.5), (180, 20, 390, 11, 7.5),
              (240, 30, 362, 9.5, 6.5), (285, 41.5, 334, 8, 5.5), (293, 42.5, 330, 6, 4.5), (299, 43, 327, 3, 2.5)],
        nock_x=282.0, string=(42.0, 334.0, 2.4, 288.0), lash_z=[(398, 420), (436, 452)], lash_w=58.0,
        nut=(33.0, 100.0, 11.0), plate=[(-16, 62), (-16, 148), (12, 156), (30, 120), (30, 70)], plate_x=(24.5, 27.5),
        trigger=[(-28, 48), (-28, 58), (-66, 52), (-66, 43)],
        guard=[(0, -30, -12), (0, -52, -8), (0, -64, 10), (0, -64, 60), (0, -62, 98), (0, -48, 106), (0, -30, 102)],
        rest=(468.0, 500.0), stirrup=(-4.0, 497.0, 38.0, 33.0), bands=[], rune=None)


def dwarf():
    return dict(
        FL=34.0, RT=45.0, gw=10.0, ro=26.0, rail_zs=[75, 130, 210, 330, 470, 545], gz=330.0,
        secs=[(-330, -30, 30, -92, 10, 9), (-280, -31, 31, -80, 22, 9), (-170, -29, 29, -56, 32, 9), (-65, -26, 26, -34, 34, 8),
              (65, -26, 26, -34, 34, 8), (130, -28, 28, -34, 34, 7), (330, -27, 27, -30, 34, 7), (470, -26, 26, -26, 34, 7),
              (550, -20, 20, -18, 32, 6)],
        butt=(-339.0, -330.0), wrist=(-55.0, 55.0, 9.0), stock=DARKOAK, wrap=B.LEATHER, metal=IRON, lash=B.BRASS,
        prod=[(0, 10, 462, 17, 12), (70, 11, 459, 16.5, 11.5), (140, 15, 446, 15, 10.5), (205, 22, 426, 13.5, 9.5),
              (262, 33, 398, 12, 8.5), (306, 47.5, 366, 10, 7), (315, 48.5, 362, 7.5, 5.5), (322, 49, 359, 3.8, 3)],
        nock_x=312.0, string=(48.0, 362.0, 2.6, 316.0), lash_z=[(430, 452), (472, 490)], lash_w=66.0,
        nut=(37.0, 112.0, 13.0), plate=[(-18, 70), (-18, 158), (14, 168), (36, 130), (36, 78)], plate_x=(27.5, 31.0),
        trigger=[(-30, 54), (-30, 66), (-72, 58), (-72, 48)],
        guard=[(0, -34, -14), (0, -58, -8), (0, -70, 12), (0, -70, 66), (0, -68, 108), (0, -52, 118), (0, -34, 112)],
        rest=(520.0, 556.0), stirrup=(-6.0, 523.0, 40.0, 30.0),
        bands=[-250, -120, 190, 420],
        rune=dict(outline=[(-12, 190), (-12, 262), (8, 276), (26, 262), (26, 190), (8, 176)],
                  inlay=[(-4, 200), (-4, 254), (8, 264), (20, 254), (20, 200), (8, 190)]))


TABLE = {
    "eldoria-weapon-toy-human-hunting-crossbow-v2": dict(
        make=human, name="Human toy hunting crossbow v2 (traced style, original design)", race="human", row="HuntingCrossbow",
        label="toy human-hunting-crossbow v2",
        look="oiled wooden stock with leather-wrapped wrist, steel prod bent back and lashed with leather, flight groove between two rails, "
             "horn roller nut, steel lock plates, trigger and guard, foot stirrup"),
    "eldoria-weapon-toy-dwarf-heavy-crossbow-v2": dict(
        make=dwarf, name="Dwarf toy heavy crossbow v2 (traced style, original design)", race="dwarf", row="CrossbowDwarfHeavy",
        label="toy dwarf-heavy-crossbow v2",
        look="dark oak stock with four bronze bands, heavy iron prod with bronze lashing, rune plates with amber inlay on both sides, "
             "big horn roller nut, trigger guard, broad foot stirrup"),
}
FRAME = ("stock along Blender +Y (muzzle +Y = raw FBX +Z), flight groove on Blender +Z (raw +Y), prod along Blender X, grip (wrist) at the "
         "origin; the string is modelled (uncocked)")
for _d in TABLE.values():
    _d.update(frame=FRAME, parts=("blade", "guard", "grip", "pommel"))


def sec_at(secs, z):
    for a, b in zip(secs, secs[1:]):
        if a[0] <= z <= b[0]:
            t = (z - a[0]) / (b[0] - a[0])
            return tuple(u + (w - u) * t for u, w in zip(a, b))
    raise ValueError(z)


def build(p, P, meta):
    FL, RT, gw, ro = P["FL"], P["RT"], P["gw"], P["ro"]
    wood = lambda pos, d, i, k: shade(P["stock"], d, 0.5, 0.42, along=0.05 * pos[2] / 500, noise=0.06, key=i * 9 + k)  # noqa: E731
    metal = lambda pos, d, i, k: shade(P["metal"], d, 0.5, 0.45, noise=0.04, key=i * 3 + k)  # noqa: E731
    dull = lambda pos, d, i, k: shade(B.DULL if P["metal"] is B.STEEL else IRON, d, 0.45, 0.4)  # noqa: E731
    horn = lambda pos, d, i, k: shade(B.BONE, d, 0.55, 0.4, noise=0.04, key=i * 5 + k)  # noqa: E731
    lash = lambda pos, d, i, k: shade(P["lash"], d, 0.5, 0.42, noise=0.04, key=i * 7 + k)  # noqa: E731
    with p.part("grip"):
        R.stock(p, "stock", P["secs"], wood)
        z0, z1, g = P["wrist"]
        x0, x1, y0, y1, ch = sec_at(P["secs"], 0.0)[1:6]
        rings, z, i = [], z0, 0
        while z <= z1 + 1e-6:
            e = g * 0.3 if i % 2 else g * 0.75
            rings.append(R.rbox(z, x0 - e, x1 + e, y0 - e, y1 + e, ch + e * 0.5))
            z += 8.0
            i += 1
        R.loft(p, "wrap", rings, lambda pos, d, i, k: shade(P["wrap"], d, 0.5 + (0.08 if i % 2 else -0.04), 0.42, noise=0.05, key=i * 3 + k))
        for s in (-1, 1):
            R.loft(p, f"rail{s}", [R.rbox(z, *( (gw, ro) if s > 0 else (-ro, -gw)), FL - 6, RT, 2.5) for z in P["rail_zs"]], wood)
    with p.part("blade"):
        half = R.densify(P["prod"][:], 3)
        path = [(-x, y, z, ra, rn) for x, y, z, ra, rn in reversed(half)][:-1] + half
        R.sweep(p, "prod", path, lambda pos, d, i, k: (shade(B.BONE, d, 0.4, 0.35) if abs(pos[0]) > P["nock_x"] + 9
                                                       else shade(P["metal"], d, 0.5, 0.45, noise=0.04, key=i * 3 + k)),
                sides=8, axis=(0.0, 1.0, 0.0))
        sy, sz, sr, sx = P["string"]
        rings = R.sweep(p, "string", [(-sx, sy, sz, sr, sr), (0.0, sy, sz, sr, sr), (sx, sy, sz, sr, sr)],
                        lambda pos, d, i, k: shade(HEMP, d, 0.6, 0.3), sides=6, axis=(0.0, 1.0, 0.0), smooth=False)
        meta["stringVertices"] = [R.raw_of(v.co) for ring in rings for v in ring]
        meta.update(stringY=sy, stringZ=sz, stringR=sr, railTop=RT, railOuter=ro, grooveZ=P["gz"], grooveFloor=FL)
    with p.part("guard"):
        for a, b in P["lash_z"]:
            R.block(p, f"lash{a}", -P["lash_w"], P["lash_w"], -24, FL + 1, a, b, lash, ch=6)
        ny, nz, nr = P["nut"]
        for s, (xa, xb) in ((-1, (-8.0, -1.5)), (1, (1.5, 8.0))):
            xa, xb = (xa, xb)
            R.sweep(p, f"nut{s}", [(xa, ny, nz, nr, nr), (xb, ny, nz, nr, nr)], horn, sides=10, axis=(0.0, 1.0, 0.0), smooth=False)
        for s in (-1, 1):
            xa, xb = P["plate_x"]
            R.extrude(p, f"plate{s}", P["plate"], "yz", *((xa, xb) if s > 0 else (-xb, -xa)), metal)
        R.extrude(p, "trigger", P["trigger"], "yz", -3, 3, dull)
        R.sweep(p, "tguard", [(x, y, z, 4.0, 4.0) for x, y, z in R.densify(P["guard"], 2)], dull, sides=6, axis=(1.0, 0.0, 0.0), smooth=False)
        r0, r1 = P["rest"]
        R.block(p, "boltrest", -10, 10, FL - 4, RT + 3, r0, r1, horn, ch=3)
        for zc in P["bands"]:
            rings = [R.rbox(zc + dz, *(lambda s: (s[0] - 3, s[1] + 3, s[2] - 3, s[3] + 3, s[4]))(sec_at(P["secs"], zc + dz)[1:6]))
                     for dz in (-8, -5, 5, 8)]
            R.loft(p, f"band{zc}", rings, lash)
        if P["rune"]:
            xa, xb = P["plate_x"]
            amber = lambda pos, d, i, k: shade(AMBER, d, 0.62, 0.3, noise=0.04, key=i)  # noqa: E731
            for s in (-1, 1):
                R.extrude(p, f"rune{s}", P["rune"]["outline"], "yz", *((xb, xb + 1.8) if s > 0 else (-xb - 1.8, -xb)), dull)
                R.extrude(p, f"amber{s}", P["rune"]["inlay"], "yz", *((xb + 1.8, xb + 2.8) if s > 0 else (-xb - 2.8, -xb - 1.8)), amber)
    with p.part("pommel"):
        b0, b1 = P["butt"]
        x0, x1, y0, y1, ch = P["secs"][0][1:6]
        R.block(p, "buttplate", x0 - 1.5, x1 + 1.5, y0 - 1.5, y1 + 1.5, b0, b1, metal, ch=ch)
        cy, cz, ry, rz = P["stirrup"]
        import math
        pts = [(0.0, cy + ry * math.sin(2 * math.pi * i / 16), cz + rz * math.cos(2 * math.pi * i / 16), 5.5, 4.5) for i in range(16)]
        R.sweep(p, "stirrup", pts, metal, sides=6, axis=(1.0, 0.0, 0.0), closed=True, smooth=False)
