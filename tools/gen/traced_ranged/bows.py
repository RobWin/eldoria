"""The three toy bows (raw frame, mm, see rlib.py): bandit shortbow, elf yew bow, orc horn bow. Redrawn after the owner's
weapons-race-kit sheet (short, thick C-shaped bows, orange-brown painted wood, gold tip knobs and fittings), in the accepted
traced toy style (chunky shapes, painted vertex-colour gradients). One builder, one parameter table per bow.
The bow has no string in the mesh: the string points (x = 0, y = -stringZ, z = +/-stringLength/2) are real vertices of the
limb, the belly pole of the ring at the tip knob (the last station of the limb path).
"""

import math

import rlib as R
from rlib import B, mix, ramp, rgb, shade

HEMP = [(0.0, "#3A2C16"), (0.3, "#7A6234"), (0.6, "#B8A064"), (0.85, "#DCCB8E"), (1.0, "#F2E8BC")]
GREEN = [(0.0, "#0E2412"), (0.3, "#1E4A22"), (0.6, "#3A7C34"), (0.85, "#6CAA52"), (1.0, "#A8D888")]
HIDE = [(0.0, "#2A0E0A"), (0.3, "#5C241A"), (0.6, "#8A3A28"), (0.85, "#B05C40"), (1.0, "#D48A66")]
GOLD = [(0.0, "#5A3606"), (0.3, "#A86E10"), (0.6, "#E0A424"), (0.85, "#F8D458"), (1.0, "#FFF2B0")]
SILVER = [(0.0, "#262A30"), (0.3, "#5C636C"), (0.6, "#98A0A8"), (0.85, "#CBD2D8"), (1.0, "#F2F5F7")]
# painted wood of the sheet: orange-brown, light on the top edge
ORANGE = [(0.0, "#4A1E08"), (0.3, "#8E4414"), (0.6, "#C8741E"), (0.85, "#E8A040"), (1.0, "#F8D078")]
BROWN = [(0.0, "#3A1A0A"), (0.3, "#6E3612"), (0.6, "#A25A20"), (0.85, "#CC8638"), (1.0, "#EBB468")]
AMBER = [(0.0, "#6A3A06"), (0.3, "#B8741A"), (0.6, "#E8A832"), (0.85, "#F8D062"), (1.0, "#FFEEA8")]
REDWOOD = [(0.0, "#2E0E08"), (0.3, "#6A2412"), (0.6, "#A24A22"), (0.85, "#C8723A"), (1.0, "#E6A068")]
DX = "#26180C"


def arc_limb(H, D, prof, k=1.0):
    """Limb controls (z, y, ra, rn) of a C-shaped bow: circular arc of half chord H and sagitta D (grip y = 0, tips y = -D),
    prof = [(z, ra, rn)] with the last z = H (the tip knob and nock ring)."""
    rad = (H * H + D * D) / (2.0 * D)
    return [(z, -(rad - math.sqrt(rad * rad - z * z)), ra * k, rn * k) for z, ra, rn in prof]


# ---------------------------------------------------------------- the three parameter tables
def shortbow():
    H = 455.0

    def limb_col(pos, d, si, k):
        z = abs(pos[2])
        if z > H - 17:  # gold tip knob
            return shade(GOLD, d, 0.55, 0.4, noise=0.03, key=si)
        knot = 0.12 if (R.hn(si // 2, k // 2, 2.0) > 0.86) else 0.0
        return shade(BROWN, d, 0.50 - knot, 0.42, along=0.08 * (1 - z / H), noise=0.06, key=si * 3 + k)

    return dict(
        H=H, nock=H, sides=12, dens=3, limb_col=limb_col, prov=PROV_HUMAN_BOW,
        limb=arc_limb(H, 182.0, [(0, 22, 20), (110, 22, 20), (230, 19.5, 18), (340, 17, 15.5), (412, 16, 14.5), (432, 16, 14.5),
                                 (445, 21, 20), (H, 21, 20)], 1.25),
        grip=dict(r=31.0, hi=56.0, lo=-56.0, step=12, leather=B.LEATHER, ring=SILVER, ring_r=33.5),
        shelf=dict(box=(-44, -8, -24, 26, 56, 68), pad=(-38, -12, -20, 22, 68, 71), wood=BROWN, pad_ramp=B.LEATHER),
        bindings=[(268, 300, 3.2, HEMP), (330, 346, 2.6, SILVER), (150, 168, 2.8, HEMP)],
        extras=None)


def yew():
    H = 530.0

    def limb_col(pos, d, si, k):
        z = abs(pos[2])
        if z > H - 18:
            return shade(GOLD, d, 0.55, 0.4, noise=0.03, key=si)
        return shade(AMBER, d, 0.52, 0.40, along=0.05 * (1 - z / H), noise=0.04, key=si * 3 + k)

    return dict(
        H=H, nock=H, sides=12, dens=3, limb_col=limb_col, prov=PROV_ELF_BOW,
        limb=arc_limb(H, 198.0, [(0, 19, 18), (120, 19, 18), (260, 16, 15), (400, 14, 13), (480, 13.5, 12.5), (506, 13.5, 12.5),
                                 (519, 18, 17), (H, 18, 17)], 1.15),
        grip=dict(r=28.0, hi=56.0, lo=-56.0, step=10, leather=GREEN, ring=GOLD, ring_r=30.5),
        shelf=dict(box=(-41, -8, -22, 24, 56, 68), pad=(-36, -12, -18, 20, 68, 71), wood=AMBER, pad_ramp=GREEN),
        bindings=[(165, 183, 3.0, GOLD), (330, 345, 2.8, GOLD), (445, 455, 2.6, GREEN)],
        extras=None)


def horn():
    H = 470.0

    def limb_col(pos, d, si, k):
        z = abs(pos[2])
        if z > H - 20:
            return shade(B.BONE, d, 0.55, 0.38, noise=0.04, key=si)
        return shade(REDWOOD, d, 0.50, 0.42, along=0.06 * (1 - z / H), noise=0.06, key=si * 3 + k)

    def extras(p, P, upper):
        # small bone toggle on the grip end (the sheet shows no further ornament)
        bone = lambda pos, d, i, k: shade(B.BONE, d, 0.55, 0.4, noise=0.04, key=i * 5 + k)  # noqa: E731
        R.block(p, "toggle", -6, 6, 12, 32, -76, -62, bone, ch=2.5)

    return dict(
        H=H, nock=H, sides=12, dens=3, limb_col=limb_col, prov=PROV_ORC_BOW,
        limb=arc_limb(H, 198.0, [(0, 26, 23), (100, 26, 23), (230, 22, 20), (350, 19.5, 18), (418, 18.5, 17), (446, 18.5, 17),
                                 (458, 23, 22), (H, 23, 22)], 1.2),
        grip=dict(r=34.0, hi=58.0, lo=-58.0, step=12, leather=HIDE, ring=GOLD, ring_r=36.5),
        shelf=dict(box=(-48, -8, -26, 28, 58, 71), pad=(-42, -12, -22, 24, 71, 74), wood=REDWOOD, pad_ramp=HIDE),
        bindings=[(262, 318, 3.6, GOLD), (150, 164, 3.4, GOLD), (395, 408, 3.0, GOLD)],
        extras=extras)


PROV_HUMAN_BOW = ("redrawn after the owner's weapons-race-kit sheet, row Menschen (the human bow: short thick C-shaped bow, "
                  "orange-brown wood, silver clamp, gold tip knobs); the sheet has no bandit row, so the bandit shortbow takes "
                  "the human bow's shape with hemp wraps. Looked at as a crop, no pixel is used and the build never reads it")
PROV_ELF_BOW = ("redrawn after the owner's weapons-race-kit sheet, row Elfen (the elf bow: all-gold amber C-shaped bow with "
                "small gold knobs at the tips and the limb joints), proportions only; the build never reads the sheet")
PROV_ORC_BOW = ("redrawn after the owner's weapons-race-kit sheet, row Orks (the orc bow: thick C-shaped bow, wide gold wrap "
                "on the upper limb, round knob tips); the sheet shows no skull, so none is built; the build never reads the sheet")


FRAME = ("limbs along Blender +Y (upper tip +Y = raw FBX +Z), string and belly on Blender -Z (raw -Y), arrow shelf on Blender +X "
         "(raw -X), grip at the origin; no string in the mesh")
TABLE = {
    "eldoria-weapon-toy-bandit-shortbow-v2": dict(make=shortbow, frame=FRAME, parts=("blade", "guard", "grip"), name="Bandit toy shortbow v2 (traced style, after the weapons-race-kit sheet)",
                                                  race="bandit", row="Shortbow", label="toy bandit-shortbow v2",
                                                  look="short thick C-shaped brown stave, gold tip knobs, silver clamp and hemp wraps, leather grip with silver rings"),
    "eldoria-weapon-toy-elf-yew-bow-v2": dict(make=yew, frame=FRAME, parts=("blade", "guard", "grip"), name="Elf toy yew bow v2 (traced style, after the weapons-race-kit sheet)",
                                              race="elf", row="BowElfYew", label="toy elf-yew-bow v2",
                                              look="short thick C-shaped amber-gold bow, gold tip knobs and joint rings, green leather grip with gold rings"),
    "eldoria-weapon-toy-orc-horn-bow-v2": dict(make=horn, frame=FRAME, parts=("blade", "guard", "grip"), name="Orc toy horn bow v2 (traced style, after the weapons-race-kit sheet)",
                                               race="orc", row="BowOrcHorn", label="toy orc-horn-bow v2",
                                               look="thick red-brown C-shaped bow, wide gold wrap on the limbs, round bone knobs at the tips, rawhide grip with gold rings, bone toggle"),
}
for _d in TABLE.values():
    _d["prov"] = _d["make"]()["prov"]


# ---------------------------------------------------------------- builder
def build(p, P, meta):
    # control tuples (z, y, ra, rn) -> stations (x, y, z, ra, rn)
    stations = [(0.0, y, z, ra, rn) for z, y, ra, rn in P["limb"]]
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

