"""The three toy bows (raw frame, mm, see rlib.py): bandit shortbow, elf yew recurve, orc horn bow. Original designs in the
accepted traced toy style (chunky shapes, painted vertex-colour gradients). One builder, one parameter table per bow.
The bow has no string in the mesh: the string points (x = 0, y = -stringZ, z = +/-stringLength/2) are real vertices of the
limb, the belly pole of the ring at the nock groove (short bow, horn bow) or at the lift-off point of the recurve (yew).
"""

import rlib as R
from rlib import B, mix, ramp, rgb, shade

HEMP = [(0.0, "#3A2C16"), (0.3, "#7A6234"), (0.6, "#B8A064"), (0.85, "#DCCB8E"), (1.0, "#F2E8BC")]
GREEN = [(0.0, "#0E2412"), (0.3, "#1E4A22"), (0.6, "#3A7C34"), (0.85, "#6CAA52"), (1.0, "#A8D888")]
HORN = [(0.0, "#120E0A"), (0.3, "#2C2218"), (0.6, "#584630"), (0.85, "#8A7450"), (1.0, "#C4B088")]
RUST = [(0.0, "#2A1208"), (0.3, "#5A2A12"), (0.6, "#8A4A22"), (0.85, "#B06E3A"), (1.0, "#D49A64")]
HIDE = [(0.0, "#2A0E0A"), (0.3, "#5C241A"), (0.6, "#8A3A28"), (0.85, "#B05C40"), (1.0, "#D48A66")]
DARKWOOD = [(0.0, "#0C0806"), (0.35, "#241810"), (0.7, "#4A3220"), (1.0, "#7A5A3A")]
DX = "#26180C"


def edge_dark(col, d, amount=0.8):
    return mix(col, rgb(DX), amount) if abs(d[0]) > 0.93 else col


# ---------------------------------------------------------------- the three parameter tables
def shortbow():
    nock = 520.0

    def limb_col(pos, d, si, k):
        z = abs(pos[2])
        if z > nock + 6:
            return shade(B.PALE_WOOD, d, 0.55, 0.3, noise=0.05, key=si)
        if abs(z - nock) < 5:  # nock groove painted darker
            return shade(B.WOOD, d, 0.25, 0.3)
        knot = 0.16 if (R.hn(si // 2, k // 2, 2.0) > 0.86) else 0.0
        return shade(B.WOOD, d, 0.46 - knot, 0.40, along=0.10 * (1 - z / 560), noise=0.07, key=si * 3 + k)

    return dict(
        H=560.0, chunk=1.45, nock=nock, sides=8, dens=3, limb_col=limb_col,
        limb=[(0, 0, 17, 15), (80, -4, 18, 15), (170, -26, 16.5, 12.5), (270, -66, 14.5, 11), (370, -113, 12.5, 9.5),
              (450, -148, 11, 8.5), (500, -160, 9.8, 8), (nock, -166, 8.8, 6.8), (540, -160, 8, 7.2), (560, -150, 6.5, 5.5)],
        grip=dict(r=21.0, hi=62.0, lo=-62.0, step=12, leather=B.LEATHER, ring=B.DULL, ring_r=23.0),
        shelf=dict(box=(-36, -8, -22, 28, 62, 74), pad=(-31, -11, -18, 24, 74, 77), wood=B.WOOD, pad_ramp=B.LEATHER),
        bindings=[(98, 122, 3.2, HEMP), (150, 160, 2.6, HEMP), (470, 484, 2.8, HEMP), (548, 553, 2.0, HEMP)],
        extras=None)


def yew():
    nock = 590.0

    def limb_col(pos, d, si, k):
        z = abs(pos[2])
        if z > 694:
            return shade(B.STEEL, d, 0.6, 0.35)
        if z > 668:
            return shade(DARKWOOD, d, 0.55, 0.3, noise=0.03, key=si)
        col = shade(B.PALE_WOOD, d, 0.60, 0.34, along=0.05 * (1 - z / 700), noise=0.04, key=si * 3 + k)
        return edge_dark(col, d, 0.75)

    return dict(
        H=700.0, chunk=1.4, nock=nock, sides=8, dens=3, limb_col=limb_col,
        limb=[(0, 0, 13, 12), (90, -4, 14, 12), (200, -30, 13, 10.5), (310, -78, 11.5, 9), (420, -132, 10.2, 8),
              (510, -168, 9, 7.2), (570, -187, 8.2, 6.6), (nock, -190, 7.8, 6.2), (620, -185, 7.2, 5.8),
              (660, -160, 6.2, 5.0), (700, -118, 5.2, 4.2)],
        grip=dict(r=19.0, hi=60.0, lo=-60.0, step=10, leather=GREEN, ring=B.STEEL, ring_r=20.6),
        shelf=dict(box=(-33, -8, -18, 26, 60, 70), pad=(-29, -11, -14, 22, 70, 73), wood=B.PALE_WOOD, pad_ramp=GREEN),
        bindings=[(96, 122, 2.8, B.STEEL), (122, 140, 2.4, GREEN), (535, 552, 2.4, B.STEEL), (632, 640, 1.8, B.STEEL)],
        extras=None)


def horn():
    nock = 507.0

    def limb_col(pos, d, si, k):
        z = abs(pos[2])
        if z > 545:
            return shade(B.BONE, d, 0.55, 0.38, noise=0.04, key=si)
        if abs(z - nock) < 5:
            return shade(HORN, d, 0.25, 0.3)
        band = 0.12 if int(z // 36) % 2 else -0.04
        return shade(HORN, d, 0.50 + band, 0.40, along=0.06 * (1 - z / 588), noise=0.06, key=si * 3 + k)

    def extras(p, P, upper):
        # skull on the riser front (+Y), ember eyes, a bone toggle on the grip end
        bone = lambda pos, d, i, k: shade(B.BONE, d, 0.55, 0.4, noise=0.04, key=i * 5 + k)  # noqa: E731
        dark = lambda pos, d, i, k: shade(HORN, d, 0.2, 0.2)  # noqa: E731
        R.block(p, "skull", -17, 17, 14, 34, 98, 138, bone, ch=5)
        R.block(p, "jaw", -12, 12, 14, 30, 82, 98, bone, ch=3)
        for sx in (-1, 1):
            R.block(p, f"eye{sx}", sx * 9 - 4.5, sx * 9 + 4.5, 33, 36, 114, 126, dark, ch=1.0)
        R.block(p, "toggle", -5, 5, 12, 30, -88, -74, bone, ch=2)

    return dict(
        H=588.0, chunk=1.18, nock=nock, sides=8, dens=3, limb_col=limb_col,
        limb=[(0, 0, 24, 18), (90, -3, 25, 18), (190, -24, 22, 15.5), (290, -62, 19, 13), (380, -104, 16.5, 11.5),
              (450, -136, 14.5, 10), (nock, -158, 12.5, 9.5), (550, -150, 9, 7.8), (572, -138, 5.5, 5), (588, -120, 2.5, 2.5)],
        grip=dict(r=27.0, hi=66.0, lo=-66.0, step=12, leather=HIDE, ring=RUST, ring_r=29.5),
        shelf=dict(box=(-40, -8, -24, 28, 66, 80), pad=(-35, -12, -20, 24, 80, 83), wood=B.BONE, pad_ramp=HIDE),
        bindings=[(140, 166, 4.2, RUST), (322, 338, 3.6, RUST), (488, 498, 3.4, B.BONE), (516, 522, 3.2, B.BONE)],
        extras=extras)


FRAME = ("limbs along Blender +Y (upper tip +Y = raw FBX +Z), string and belly on Blender -Z (raw -Y), arrow shelf on Blender +X "
         "(raw -X), grip at the origin; no string in the mesh")
TABLE = {
    "eldoria-weapon-toy-bandit-shortbow-v2": dict(make=shortbow, frame=FRAME, parts=("blade", "guard", "grip"), name="Bandit toy shortbow v2 (traced style, original design)",
                                                  race="bandit", row="Shortbow", label="toy bandit-shortbow v2",
                                                  look="rough wooden stave, slightly recurved tips, leather-wrapped grip, hemp bindings, nock grooves"),
    "eldoria-weapon-toy-elf-yew-bow-v2": dict(make=yew, frame=FRAME, parts=("blade", "guard", "grip"), name="Elf toy yew recurve v2 (traced style, original design)",
                                              race="elf", row="BowElfYew", label="toy elf-yew-bow v2",
                                              look="slender pale yew recurve with dark laminate edges, green leather grip, silver bindings, dark carved nocks with silver tips"),
    "eldoria-weapon-toy-orc-horn-bow-v2": dict(make=horn, frame=FRAME, parts=("blade", "guard", "grip"), name="Orc toy horn bow v2 (traced style, original design)",
                                               race="orc", row="BowOrcHorn", label="toy orc-horn-bow v2",
                                               look="thick banded horn bow with bone spike tips, rusty iron bands, rawhide grip, a bone skull on the riser"),
}


# ---------------------------------------------------------------- builder
def build(p, P, meta):
    # control tuples (z, y, ra, rn) -> stations (x, y, z, ra, rn)
    def fat(z):  # toy style: the limbs are chunkier than the real thing, the riser stays inside the grip wrap
        return 1.08 + (P["chunk"] - 1.08) * R.clamp(z / 250.0)
    stations = [(0.0, y, z, ra * fat(z), rn * fat(z)) for z, y, ra, rn in P["limb"]]
    upper = R.densify(stations, P["dens"])
    path = R.mirror_z(upper)[:-1] + upper
    sides = P["sides"]
    with p.part("blade"):
        rings = R.sweep(p, "limb", path, P["limb_col"], sides=sides)
    pole = 3 * sides // 4
    meta["stringPoints"] = []
    for i, q in enumerate(path):
        if abs(abs(q[2]) - P["nock"]) < 1e-9:
            meta["stringPoints"].append(R.raw_of(rings[i][pole].co))
    g = P["grip"]
    with p.part("grip"):
        prof = B.banded(g["r"], g["hi"], g["lo"], g["step"], r_end=g["r"] - 1.5)

        def gcol(u, v, tone, k):
            return mix(ramp(g["leather"], u * 0.6 - 0.1 + 0.05 * (R.hn(k, v * 0.07) - 0.5)), rgb("#140A04"),
                       0.7 if tone and abs(u) < 0.7 else 0)
        R.T.lathe(p, "grip", prof, gcol, groove=2.2, sides=12)
    with p.part("guard"):
        for sgn, name in ((1, "ringU"), (-1, "ringL")):
            z = sgn * g["hi"]
            ring_prof = [(g["ring_r"] - 1.5, z - 4 * sgn, 0.3), (g["ring_r"], z - 1 * sgn, 0.8), (g["ring_r"], z + 4 * sgn, 0.6),
                         (g["ring_r"] - 2.5, z + 7 * sgn, 0.4)]
            if sgn < 0:
                ring_prof = ring_prof[::-1]
            R.T.lathe(p, name, [(r, v, (t, t, t)) for r, v, t in ring_prof],
                      lambda u, v, t, k: ramp(g["ring"], R.clamp(t[1] + 0.3 * u - 0.1)), smooth=False, sides=10)
        for z0, z1, grow, rmp in P["bindings"]:
            for sgn in (1, -1):
                seg = R.between(upper, z0, z1, grow, ends=grow * 0.5)
                seg = seg if sgn > 0 else R.mirror_z(seg)

                def bcol(pos, d, i, k, rmp=rmp):
                    return shade(rmp, d, 0.5 + (0.1 if i % 2 == 0 else -0.05), 0.4)
                R.sweep(p, f"bind{z0:.0f}{'U' if sgn > 0 else 'L'}", seg, bcol, sides=8, smooth=False)
        s = P["shelf"]
        R.block(p, "shelf", *s["box"], lambda pos, d, i, k: shade(s["wood"], d, 0.5, 0.4, noise=0.04, key=i * 7 + k), ch=3)
        R.block(p, "pad", *s["pad"], lambda pos, d, i, k: shade(s["pad_ramp"], d, 0.5, 0.4), ch=2)
        if P["extras"]:
            P["extras"](p, P, upper)

