"""The two toy crossbows (raw frame, mm, see rlib.py): human hunting crossbow and dwarf heavy crossbow. Redrawn after the
owner's weapons-race-kit sheet (compact crossbows: short thick orange-brown stock, thick dark prod with gold end caps, silver
lock plate and butt cap), in the accepted traced toy style. One builder, one parameter table per crossbow. Muzzle +Z, flight
groove on +Y (between two rails), prod along X (bent back toward the butt, tips canted up), modelled uncocked string straight
between the prod nocks and above the rails, steel lock below a horn roller nut, trigger and guard under the stock, foot
stirrup at the muzzle.
Parts: blade = prod and string, guard = lock, nut, trigger, rest and lashing, grip = stock, wrap and rails,
pommel = butt plate and stirrup.
"""

import math

import rlib as R
from bows import AMBER, BROWN, GOLD, HEMP, REDWOOD, SILVER
from rlib import B, mix, ramp, rgb, shade

AMBER_RUNE = [(0.0, "#4A1C04"), (0.3, "#9A4A0C"), (0.6, "#E08A1C"), (0.85, "#F8C040"), (1.0, "#FFE890")]
IRON = [(0.0, "#16181A"), (0.3, "#33383C"), (0.6, "#5C646A"), (0.85, "#8E989E"), (1.0, "#C2CCD0")]
STEELD = [(0.0, "#12161C"), (0.3, "#2C323A"), (0.6, "#525C66"), (0.85, "#8A96A0"), (1.0, "#C6D0D6")]

PROV_HUMAN_XB = ("redrawn after the owner's weapons-race-kit sheet, row Menschen (the human crossbow: short thick orange-brown "
                 "stock, thick straight dark-steel prod with gold end caps, silver lock plate and butt cap); proportions only, "
                 "the build never reads the sheet")
PROV_DWARF_XB = ("redrawn after the owner's weapons-race-kit sheet, row Zwerge (the dwarf crossbow: heavier dark prod with "
                 "bronze-gold end blocks and frame, orange-brown stock with a bronze butt cap); the rune plates with amber "
                 "inlay are kept from the first design (not on the sheet); the build never reads the sheet")


def human():
    return dict(
        FL=30.0, RT=40.0, gw=9.0, ro=36.0, rail_zs=[40, 130, 200, 260, 310, 350], gz=130.0,
        secs=[(-190, -34, 34, -74, 16, 10), (-120, -36, 36, -64, 28, 10), (-50, -36, 36, -48, 30, 9), (60, -36, 36, -48, 30, 9),
              (130, -36, 36, -40, 30, 8), (260, -34, 34, -36, 30, 8), (340, -31, 31, -32, 30, 7), (388, -26, 26, -28, 28, 6)],
        butt=(-204.0, -190.0), wrist=(-50.0, 50.0, 8.0), stock=BROWN, wrap=B.LEATHER, metal=STEELD, lash=SILVER, butt_ramp=SILVER,
        prod=[(0, 16, 262, 30, 26), (60, 17, 260, 29, 25), (130, 20, 254, 27, 23), (200, 26, 244, 25, 21),
              (260, 33, 232, 23, 19), (320, 41, 220, 21, 17.5), (360, 44, 213, 19, 16), (372, 45, 211, 17, 14.5)],
        cap_x=322.0, collar=(34.0, 58.0), nock_x=355.0, string=(45.0, 198.0, 2.6, 358.0), lash_z=[(220, 234), (290, 304)], lash_w=46.0,
        nut=(34.0, 75.0, 13.0), plate=[(-18, 36), (-18, 120), (14, 130), (30, 96), (30, 48)], plate_x=(36.0, 39.5),
        trigger=[(-44, 46), (-44, 56), (-78, 50), (-78, 41)],
        guard=[(0, -48, -14), (0, -68, -8), (0, -80, 10), (0, -80, 56), (0, -76, 92), (0, -60, 100), (0, -44, 96)],
        rest=(330.0, 368.0), stirrup=(-4.0, 400.0, 36.0, 30.0), bands=[], rune=None, prov=PROV_HUMAN_XB)


def dwarf():
    return dict(
        FL=34.0, RT=46.0, gw=10.0, ro=41.0, rail_zs=[45, 145, 230, 290, 350, 385], gz=145.0,
        secs=[(-215, -39, 39, -82, 18, 11), (-135, -41, 41, -72, 32, 11), (-55, -41, 41, -54, 34, 10), (65, -41, 41, -54, 34, 10),
              (145, -41, 41, -46, 34, 9), (290, -39, 39, -40, 34, 9), (375, -35, 35, -36, 34, 8), (432, -29, 29, -30, 32, 7)],
        butt=(-230.0, -215.0), wrist=(-55.0, 55.0, 9.0), stock=REDWOOD, wrap=B.LEATHER, metal=IRON, lash=B.BRASS, butt_ramp=GOLD,
        prod=[(0, 19, 286, 36, 31), (70, 20, 284, 35, 30), (145, 24, 277, 32, 27), (225, 31, 265, 29, 25),
              (295, 39, 252, 26, 22), (360, 47, 238, 24, 20), (405, 51, 230, 21, 18), (420, 52, 228, 19.5, 16.5)],
        cap_x=362.0, collar=(40.0, 66.0), nock_x=398.0, string=(52.0, 213.0, 2.8, 404.0), lash_z=[(240, 254), (318, 332)], lash_w=50.0,
        nut=(38.0, 85.0, 14.0), plate=[(-20, 42), (-20, 138), (16, 148), (36, 110), (36, 52)], plate_x=(41.0, 45.0),
        trigger=[(-34, 56), (-34, 68), (-88, 60), (-88, 50)],
        guard=[(0, -52, -14), (0, -76, -8), (0, -90, 12), (0, -90, 62), (0, -86, 100), (0, -68, 110), (0, -52, 106)],
        rest=(385.0, 420.0), stirrup=(-6.0, 450.0, 40.0, 30.0),
        bands=[-150, 230, 345],
        rune=dict(outline=[(-10, 60), (-10, 128), (6, 138), (22, 128), (22, 60), (6, 50)],
                  inlay=[(-3, 70), (-3, 120), (6, 128), (15, 120), (15, 70), (6, 62)]), prov=PROV_DWARF_XB)


TABLE = {
    "eldoria-weapon-toy-human-hunting-crossbow-v2": dict(
        make=human, name="Human toy hunting crossbow v2 (traced style, after the weapons-race-kit sheet)", race="human", row="HuntingCrossbow",
        label="toy human-hunting-crossbow v2", prov=PROV_HUMAN_XB,
        look="compact: short thick orange-brown stock with leather-wrapped wrist, thick straight dark-steel prod with gold end caps and collar, "
             "silver lashing, lock plates and butt cap, flight groove between two rails, horn roller nut, trigger and guard, foot stirrup"),
    "eldoria-weapon-toy-dwarf-heavy-crossbow-v2": dict(
        make=dwarf, name="Dwarf toy heavy crossbow v2 (traced style, after the weapons-race-kit sheet)", race="dwarf", row="CrossbowDwarfHeavy",
        label="toy dwarf-heavy-crossbow v2", prov=PROV_DWARF_XB,
        look="compact and heavy: short thick red-brown stock with three bronze bands and a gold butt cap, very thick dark iron prod with gold "
             "end blocks and collar, bronze lashing, rune plates with amber inlay on both sides, big horn roller nut, trigger guard, foot stirrup"),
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
    butt = lambda pos, d, i, k: shade(P["butt_ramp"], d, 0.5, 0.45, noise=0.03, key=i * 3 + k)  # noqa: E731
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
        R.sweep(p, "prod", path, lambda pos, d, i, k: (shade(GOLD, d, 0.55, 0.4, noise=0.03, key=i) if (abs(pos[0]) > P["cap_x"]
                                                                                    or P["collar"][0] < abs(pos[0]) < P["collar"][1])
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
        R.block(p, "buttplate", x0 - 1.5, x1 + 1.5, y0 - 1.5, y1 + 1.5, b0, b1, butt, ch=ch)
        cy, cz, ry, rz = P["stirrup"]
        pts = [(0.0, cy + ry * math.sin(2 * math.pi * i / 16), cz + rz * math.cos(2 * math.pi * i / 16), 5.5, 4.5) for i in range(16)]
        R.sweep(p, "stirrup", pts, metal, sides=6, axis=(1.0, 0.0, 0.0), closed=True, smooth=False)
