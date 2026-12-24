"""DWARF hero kit data and parts for heroes.py --race dwarf: coupled torso outfits, headgear, beards and the named presets.

Loaded by hero_dwarf.py only. Outfit 1 (thane) is the plate harness of hero_dwarf_v1, built in hero_dwarf.py and unchanged. Original
designs for this project:
  smith    leather apron over the undershirt, BARE arms, flared work cuffs, belt with hammer, tongs and pouch
  ranger   miner and ranger: laced leather jerkin, wide fur mantle, sleeved fur shoulders, split coat, lantern, rope, bed roll
  mail     chain mail hauberk with sleeves and collar, domed shoulder caps, long cloth tabard with a hammer sign
The undershirt is no garment: the dwarf body is cloth-coloured up to y 0.60 (hero_body "underlayer"). The face has one option:
the creased head is 22 triangles below its cap, which leaves no room for a scar cut (grooves.py).
Coordinates are part-local studs (front = -Z, +X = character right); torso and limb parts are scaled in Y afterwards (iso).
"""
import math
from functools import partial

from mathutils import Vector

import chars_common as cc
import fur
import hero_orc_kit as hok
import hero_orc_outfits as hoo
import human_people as hp
import orc_body as ob
import orc_variants as ov
import variant_common as vc
from hero_orc_outfits import back_rays, crown, iso, radial, sin2, skirt_shape
from variant_common import ellipsoid, spike

M = ov.M
H = None  # heroes.py helpers, handed over by register()
MAIL, MAIL_DARK, WAX, GLOW, BEARD, GREY = "DwarfH_Mail", "DwarfH_MailDark", "DwarfH_Wax", "DwarfH_Glow", "DwarfH_Beard", "DwarfH_BeardGrey"

PALETTE = {
    MAIL: ((120, 126, 136), 0.5, 0.5), MAIL_DARK: ((92, 98, 108), 0.5, 0.55), WAX: ((226, 214, 184), 0.0, 0.6), GLOW: ((255, 190, 84), 0.0, 0.4),
    "DwarfH_HairBlack": ((40, 34, 34), 0.0, 0.8), "DwarfH_HairBrown": ((92, 58, 36), 0.0, 0.8),
    "DwarfH_HairBlond": ((164, 122, 64), 0.0, 0.8), "DwarfH_HairWhite": ((170, 166, 158), 0.0, 0.8),
    "DwarfH_HairCopper": ((146, 70, 34), 0.0, 0.8),
    "DwarfH_ClothRed": ((122, 34, 32), 0.0, 0.85), "DwarfH_ClothGreen": ((56, 84, 56), 0.0, 0.85),
    "DwarfH_ClothTeal": ((36, 92, 96), 0.0, 0.85), "DwarfH_ClothOchre": ((176, 124, 48), 0.0, 0.85),
    "DwarfH_MailBlack": ((46, 49, 58), 0.5, 0.55), "DwarfH_FurPale": ((176, 172, 162), 0.0, 0.95),
    "DwarfH_Linen": ((150, 134, 106), 0.0, 0.9), "DwarfH_WoolGrey": ((84, 84, 88), 0.0, 0.9),
    "DwarfH_LeatherRed": ((122, 58, 36), 0.0, 0.7), "DwarfH_BlackSteel": ((62, 66, 76), 0.5, 0.45),
}
TONES = {"dwarf_fair": ((222, 172, 144), (186, 130, 106)), "dwarf_tan": ((168, 112, 78), (130, 82, 56)),
         "dwarf_dark": ((112, 74, 54), (80, 50, 38))}

# collar surface of the dwarf (half widths, half depths): shared by the steel gorget, the mail collar and the fur mantle
COLLAR_WIDE = [(0.32, 1.230), (0.53, 1.200), (0.59, 1.150), (0.645, 0.990), (0.70, 0.760), (0.78, 0.520)]
COLLAR_DEEP = {1: [(0.32, 0.725), (0.52, 0.670), (0.60, 0.530), (0.70, 0.410), (0.78, 0.340)],  # front, over the cuirass top
               -1: [(0.32, 0.785), (0.52, 0.750), (0.60, 0.650), (0.70, 0.520), (0.78, 0.410)]}


def collar_shape(y, a, r):
    """Smooth own superellipse: the body surface jumps at the shoulder and would dent the collar."""
    si, co = abs(math.sin(math.radians(a))), math.cos(math.radians(a))
    return ((si / hp.interp(COLLAR_WIDE, y)) ** 2.2 + (abs(co) / hp.interp(COLLAR_DEEP[1 if co >= 0 else -1], y)) ** 2.2) ** (-1 / 2.2)


# --------------------------------------------------------------------------- shared helpers
def mount(c, g, y, a, off):
    """Merge a piece built round about the origin (facing -Z) at azimuth a, off studs outside the worn surface at height y."""
    r = c.surf.radius(y, a)
    ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
    iso(c, g.mapped(lambda v: Vector((v.x * ca - v.z * sa, v.y, v.x * sa + v.z * ca))), vc.pol(y, a, r + off))


def open_arc(c, half=140.0):
    """Forearm pieces are open towards the hip: the arms hang there."""
    inward = -90.0 * c.outx
    return inward + 180.0 - half, inward + 180.0 + half


def cuff(c, mat, trim, y0, y1, flare, cols=14, rims=True):
    """Leather forearm piece that widens towards the elbow, with two rims."""
    shape = lambda y, a, r: r + 0.005 + flare * vc.smoothstep(y0, y1, y)  # noqa: E731
    c.wrap(mat, y0, y1, rows=5, cols=cols, arc=open_arc(c), t=0.05, emb=0.045, shape=shape)
    for y in (y0 - 0.03, y1 - 0.05) if rims else ():
        c.wrap(trim, y, y + 0.09, rows=2, cols=cols, arc=open_arc(c), t=0.075, emb=0.06, shape=shape, check=False)
    return shape


def studs_on(c, mat, spots, r=0.045):
    surf = vc.Surface(c.geo)
    for y, a in spots:
        h = surf.ray(vc.pol(y, a, 3.0), -radial(a))
        if h:
            ellipsoid(c.geo, tuple(h[0]), (r, r, r), mat, u=6, v=4)


def ringed(y0, y1, rows, a0, step, depth, base=None):
    """Mail relief: neighbouring grid points stand out in turn, offset from row to row like interlocked rings."""
    def shape(y, a, r):
        k = round((y - y0) / (y1 - y0) * (rows - 1)) + round((a - a0) / step)
        return (base(y, a, r) if base else r) + depth * (k % 2)
    return shape


def mail(c, rows, cols, start, count=1):
    """Two steel tones in a brick pattern on the outer faces of the wrap(s) added since face number `start`."""
    n = (len(c.geo.faces) - start) // count
    for w in range(count):
        for k in range((rows - 1) * cols):
            c.geo.mats[start + w * n + k] = MAIL if (k // cols + k % cols) % 2 else MAIL_DARK


def belt_band(c, mat, y0=-0.15, y1=0.20, dilate=1):
    """Belt band, thinner at the sides where the hands hang."""
    c.wrap(mat, y0, y1, rows=3, cols=28, t=0.09, emb=0.05, dilate=dilate, t_fn=lambda y, a: 0.105 - 0.055 * sin2(a))


def armhole(c):
    """The chest sides above y -0.30 lie inside the arms: not claimed as coverage, so the fit does not dent the garment there."""
    mask = c.regions[-1]["mask"]
    c.regions[-1]["mask"] = lambda y, a: mask(y, a) and (y < -0.30 or abs(math.cos(math.radians(a))) > 0.5)


# --------------------------------------------------------------------------- outfit 2: smith
def smith_apron(c):
    """Leather bib with dark edge and corner studs, a chest pocket, and straps that cross on the back; the arms are bare."""
    L, D, I = M("Leather"), M("LeatherDark"), M("Iron")
    half = lambda v: 66 - 34 * vc.smoothstep(0.35, 0.95, v)  # noqa: E731
    for s in (-1, 1):
        c.strip(D, vc.front_rays([(0.30 * s, 0.24), (0.42 * s, 0.52), (0.50 * s, 0.64)], 6)
                + vc.down_rays([(0.52 * s, -0.24), (0.54 * s, 0.0), (0.52 * s, 0.26)], 5)
                + back_rays([(0.50 * s, 0.62), (0.28 * s, 0.34), (0.0, 0.0), (-0.42 * s, -0.55), (-0.50 * s, -0.80)], 12),
                width=0.17, height=0.06, emb=0.05)
    H.tapered_plate(c, L, -0.88, 0.40, half, rows=9, cols=12, t=0.075, emb=0.05)
    reg = c.regions[-1]
    H.tapered_plate(c, D, 0.30, 0.43, lambda v: 33.5, rows=2, cols=8, t=0.105, emb=0.04)
    H.tapered_plate(c, D, -0.62, -0.20, lambda v: 21.0, rows=4, cols=6, t=0.115, emb=0.0, bot=lambda u: 0.07 * u * u)
    H.tapered_plate(c, L, -0.28, -0.16, lambda v: 22.5, rows=2, cols=6, t=0.145, emb=0.0)
    c.regions[:] = [reg]
    studs_on(c, I, [(0.365, -29), (0.365, 29), (-0.22, -20), (-0.22, 20)], 0.05)


def smith_skirt(c):
    """Apron skirt to the knees, open at the back, with a stitched hem and a hip band."""
    L, D = M("Leather"), M("LeatherDark")
    c.wrap(D, -0.24, 0.20, rows=3, cols=24, t=0.045, emb=0.045)
    hem = lambda a: 0.16 * (abs(a) / 62.0) ** 2  # noqa: E731
    c.wrap(L, -1.24, 0.12, rows=8, arc=(-62, 62), cols=12, t=0.075, emb=0.04, shape=skirt_shape, hem=hem)
    c.wrap(D, -1.27, -1.14, rows=2, arc=(-62, 62), cols=12, t=0.10, emb=0.055, shape=skirt_shape, hem=hem, top=hem, check=False)


def smith_belt(c):
    """Tool belt: iron buckle, forge hammer and pouch in front, tongs and a second pouch behind."""
    L, D, I, K, W = M("LeatherDark"), M("Leather"), M("Iron"), M("IronDark"), "OrcV_Wood"
    belt_band(c, L)
    g = vc.Geo()
    vc.box(g, (0, 0, 0), (0.36, 0.28, 0.13), K)
    vc.box(g, (0, 0, -0.05), (0.22, 0.15, 0.07), L)
    vc.box(g, (0.03, 0, -0.08), (0.24, 0.04, 0.05), I)
    mount(c, g, 0.02, 0, 0.165)
    g = vc.Geo()  # forge hammer, head up, hung in a loop
    vc.box(g, (0, 0.17, 0), (0.40, 0.17, 0.18), I)
    vc.box(g, (0.215, 0.17, 0), (0.06, 0.21, 0.22), K)
    vc.box(g, (-0.215, 0.17, 0), (0.06, 0.13, 0.20), K)
    vc.tube(g, [(0, 0.26, 0), (0, 0.05, 0), (0, -0.14, 0), (0.005, -0.31, 0), (0.01, -0.47, 0), (0.01, -0.62, 0)],
            [0.045, 0.045, 0.045, 0.047, 0.05, 0.054], W, segs=5, up=(0, 0, 1))
    vc.box(g, (0, -0.02, -0.01), (0.15, 0.09, 0.17), D)
    mount(c, g, -0.02, -40, 0.19)
    g = vc.Geo()  # tongs
    for s in (-1, 1):
        vc.tube(g, [(0.055 * s, 0.24, 0.02 * s), (0.012 * s, 0.05, 0.02 * s), (-0.02 * s, -0.12, 0.02 * s), (-0.045 * s, -0.28, 0.02 * s),
                    (-0.075 * s, -0.42, 0.02 * s)], [0.036, 0.040, 0.036, 0.036, 0.034], K, segs=4, up=(0, 0, 1))
    ellipsoid(g, (0, 0.03, 0), (0.05, 0.05, 0.06), I, u=6, v=4)
    vc.box(g, (0, -0.10, 0), (0.17, 0.10, 0.14), D)
    mount(c, g, 0.0, 146, 0.17)
    for a in (38, 214):
        g = vc.Geo()
        ellipsoid(g, (0, 0, 0), (0.16, 0.17, 0.11), D, u=10, v=6, e=2.8)
        vc.box(g, (0, 0.07, -0.02), (0.31, 0.10, 0.22), L)
        ellipsoid(g, (0, 0.03, -0.13), (0.03, 0.03, 0.03), I, u=6, v=4)
        mount(c, g, -0.16, a, 0.17)


def smith_cuff(c):
    """Flared work cuff of thick leather with two straps."""
    sh = cuff(c, M("Leather"), M("LeatherDark"), -0.50, 0.12, 0.075)
    c.wrap(M("LeatherDark"), -0.26, -0.17, rows=2, cols=14, arc=open_arc(c), t=0.075, emb=0.06, shape=sh, check=False)
    ox = 90 * c.outx
    studs_on(c, M("Iron"), [(-0.215, ox - 35), (-0.215, ox + 35)], 0.045)


# --------------------------------------------------------------------------- outfit 3: ranger and miner
def ranger_jerkin(c):
    """Leather jerkin with a dark overlapping front, bone toggles and a bandolier with three pouches."""
    L, D, B, T = M("Leather"), M("LeatherDark"), M("Bone"), M("LeatherTan")
    H.curved_wrap(c, L, -0.87, 0.36, rows=7, cols=24, t=0.075, emb=0.05, top=lambda a: -0.30 * sin2(a) ** 2)
    armhole(c)
    H.tapered_plate(c, D, -0.86, 0.18, lambda v: 11.0, rows=6, cols=3, t=0.115, emb=0.02)
    c.regions.pop()
    for y in (-0.66, -0.40, -0.14, 0.12):
        r = c.surf.radius(y, 0)
        g = vc.Geo()
        vc.tube(g, [(-0.12, 0, 0), (0, 0, -0.012), (0.12, 0, 0)], [0.024, 0.036, 0.024], B, segs=6)
        iso(c, g, (0, y, -r - 0.135))
    H._strap(c, [(0.20, -56), (0.05, -30), (-0.42, 24), (-0.74, 62)], 14, 0.17, 0.115, 0.04, D)
    for y, a in ((0.02, -27), (-0.24, 3), (-0.49, 32)):
        g = vc.Geo()
        vc.box(g, (0, 0, 0), (0.21, 0.19, 0.13), T, taper=(0.9, 0.9))
        vc.box(g, (0, 0.06, -0.01), (0.23, 0.09, 0.15), L)
        mount(c, g, y, a, 0.14)


def ranger_mantle(c):
    """Wide fur mantle over chest, back and shoulder tops: uneven under-fur and five rows of long locks."""
    reg = c.wrap(fur.UNDER, 0.24, 0.80, rows=4, cols=16, t=0.14, emb=0.11, dilate=1, shape=fur.uneven("ranger_mantle", 0.035, collar_shape))
    reg["mask"] = lambda y, a: abs(math.cos(math.radians(a))) > 0.52
    reg["y1"] = 0.60  # the neck edge above lies open around the neck and is not claimed as coverage
    fur.two_tone(c, 0, 0.35)
    low = [(fur.ring(y, a, a + 136), 0.42 * w, 0.44, 0.20, lift) for y, w, lift in ((0.27, 1.2, 0.06), (0.39, 1.15, 0.10), (0.51, 1.1, 0.10))
           for a in (-68, 112)]  # the sides lie under the shoulder furs
    fur.pelt(c, "ranger_mantle", [*low, (fur.ring(0.60), 1.05, 0.46, 0.22, 0.10), (fur.ring(0.67), 1.0, 0.44, 0.22, 0.10),
                                  (fur.ring(0.735), 0.9, 0.38, 0.21, 0.10), (fur.ring(0.79), 0.7, 0.31, 0.19, 0.09)], 1120)


def ranger_roll(c):
    """Rolled blanket across the back below the mantle, held by two straps."""
    G, D = "DwarfH_Cloth", M("LeatherDark")
    zs = [c.surf.ray((x, -0.16, 4.0), (0, 0, -1)) for x in (-0.4, 0.0, 0.4)]
    z = max(h[0].z for h in zs if h) + 0.17
    k = 1.0 / hoo.y_scale(c)
    g = vc.Geo()
    vc.tube(g, [(-0.66, 0, 0), (-0.62, 0, 0), (0, 0.012, 0), (0.62, 0, 0), (0.66, 0, 0)], [0.15, 0.19, 0.20, 0.19, 0.15], G, segs=12)
    for s in (-1, 1):
        vc.tube(g, [(0.40 * s, 0.004, 0), (0.50 * s, 0.004, 0)], [0.215, 0.215], D, segs=12)
        vc.box(g, (0.45 * s, 0, -0.17), (0.10, 0.12, 0.20), D)
    c.geo.merge(g.mapped(lambda v: Vector((v.x, -0.16 + v.y * k, z + v.z))))


def ranger_furs(c):
    """Leather sleeve to the elbow under a shaggy fur cap."""
    ox = c.outx
    c.wrap(M("Leather"), -0.44, 0.30, rows=3, cols=12, t=0.045, emb=0.05, dilate=1)
    c.wrap(M("LeatherDark"), -0.47, -0.37, rows=2, cols=12, t=0.075, emb=0.06, check=False)
    c.wrap(fur.UNDER, 0.06, 0.66, rows=3, cols=12, t=0.09, emb=0.06, cap_top=True,
           shape=fur.uneven("ranger_furs", 0.04, lambda y, a, r: r + 0.04 * vc.smoothstep(0.62, 0.2, y)))
    for reg in c.regions:
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0
    ellipsoid(c.geo, (-0.09 * ox, 0.65, 0.0), (0.45, 0.21, 0.45), fur.MID, u=10, v=4)
    fur.two_tone(c, 0, 0.15)
    arc = (90 * ox - 135, 90 * ox + 135)
    fur.pelt(c, "ranger_furs", [(fur.ring(0.12, *arc), 1.05, 0.44, 0.20, 0.06), (fur.ring(0.28, *arc), 1.0, 0.50, 0.21, 0.09),
                                (fur.ring(0.46, *arc), 1.0, 0.52, 0.22, 0.10), (fur.ring(0.62, *arc), 1.05, 0.50, 0.22, 0.10),
                                (fur.dome(46), 0.95, 0.50, 0.23, 0.10), (fur.dome(70), 0.5, 0.42, 0.23, 0.08)], 950)


def ranger_bracer(c):
    """Leather bracer with cross lacing."""
    cuff(c, M("LeatherDark"), M("Leather"), -0.46, 0.06, 0.03)
    surf, ox = vc.Surface(c.geo), 90 * c.outx
    for y0, y1 in ((-0.36, -0.22), (-0.22, -0.08)):
        for s in (-1, 1):
            vc.strip(c.geo, surf, M("LeatherTan"), vc.cyl_rays([(y0, ox - 24 * s), (y1, ox + 24 * s)], 4), width=0.045, height=0.03, emb=0.03)


def ranger_coat(c):
    """Coat tails split in front, with a thick fur edge along the hem."""
    L, D = M("Leather"), M("LeatherDark")
    c.wrap(D, -0.24, 0.20, rows=3, cols=24, t=0.045, emb=0.045)
    rows, arcs = [], ((9, 66, 6), (-66, -9, 6), (114, 246, 11))
    for a0, a1, cols in arcs:
        c.wrap(L, -1.00, -0.05, rows=6, arc=(a0, a1), cols=cols, t=0.065, emb=0.04, shape=skirt_shape)
    for y, w, ln, lift in ((-0.95, 1.1, 0.30, 0.08), (-0.86, 1.0, 0.30, 0.14)):
        rows += [(fur.ring(y, a0, a1), w * (a1 - a0), ln, 0.24, lift) for a0, a1, _c in arcs]
    fur.pelt(c, "ranger_coat", rows, 1200)


def ranger_belt(c):
    """Belt with a miner's lantern on one side of the buckle and a coil of rope on the other."""
    L, I, K, G = M("LeatherDark"), M("Iron"), M("IronDark"), M("Gold")
    belt_band(c, L, dilate=2)
    g = vc.Geo()
    vc.box(g, (0, 0, 0), (0.30, 0.26, 0.13), G)
    vc.box(g, (0, 0, -0.05), (0.18, 0.14, 0.06), L)
    mount(c, g, 0.02, 0, 0.16)
    g = vc.Geo()  # lantern
    vc.tube(g, [(0, -0.17, 0), (0, -0.10, 0)], [0.135, 0.135], K, segs=8, up=(0, 0, 1))
    vc.tube(g, [(0, -0.12, 0), (0, 0.13, 0)], [0.095, 0.095], GLOW, segs=8, up=(0, 0, 1))
    vc.tube(g, [(0, 0.11, 0), (0, 0.16, 0), (0, 0.25, 0)], [0.14, 0.135, 0.04], K, segs=8, up=(0, 0, 1))
    for a in (45, 135, 225, 315):
        vc.box(g, (0.115 * math.sin(math.radians(a)), 0.0, 0.115 * math.cos(math.radians(a))), (0.05, 0.24, 0.05), K)
    vc.torus(g, (0, 0.29, 0), (0, 0, 1), 0.06, 0.016, I, major=8, minor=4)
    mount(c, g, -0.30, -39, 0.20)
    g = vc.Geo()  # rope coil
    for k, (big, z) in enumerate(((0.17, 0.02), (0.145, -0.045), (0.185, -0.01))):
        vc.torus(g, (0.01 * k, -0.02 * k, z), (0.05 * k, 0, 1), big, 0.036, M("LeatherTan"), major=12, minor=5)
    vc.box(g, (0, 0.17, -0.01), (0.08, 0.17, 0.16), L)
    mount(c, g, -0.24, 39, 0.15)


# --------------------------------------------------------------------------- outfit 4: mail and tabard
def mail_hauberk(c):
    """Chain mail shirt: ring relief over the whole torso."""
    rows, cols = 11, 24
    H.curved_wrap(c, MAIL, -0.87, 0.42, rows=rows, cols=cols, t=0.06, emb=0.05, top=lambda a: -0.30 * sin2(a) ** 2,
                  shape=ringed(-0.87, 0.42, rows, 0, 360 / cols, 0.024))
    armhole(c)
    mail(c, rows, cols, 0)


def mail_tabard(c):
    """Cloth panels on chest and back with trimmed sides and a hammer sign."""
    R, G = M("Cloth_Red"), M("Gold")
    for cen in (0, 180):
        H.tapered_plate(c, R, -0.88, 0.33, lambda v: 33 - 3 * v, centre=cen, rows=7, cols=6, t=0.065, emb=0.03)
        for s in (-1, 1):
            H.tapered_plate(c, G, -0.88, 0.33, lambda v: 3.6, centre=cen + 32 * s, rows=7, cols=1, t=0.09, emb=0.03)
            c.regions.pop()
    g = vc.Geo()
    for (x, y), size in (((-0.115, 0.105), (0.23, 0.20)), ((0.115, 0.105), (0.23, 0.20)), ((0, -0.06), (0.10, 0.20)), ((0, -0.23), (0.10, 0.20)), ((0, -0.35), (0.17, 0.07))):
        vc.box(g, (x, y, 0), (*size, 0.12), G)
    r = max(c.surf.radius(y, a) for y in (-0.62, -0.45, -0.30, -0.15) for a in (-12, 0, 12))
    iso(c, g, (0, -0.36, -r - 0.08))


def mail_collar(c):
    """Mail collar over the trapezius with a rolled leather neck edge."""
    rows, cols = 6, 24
    reg = c.wrap(MAIL, 0.32, 0.76, rows=rows, cols=cols, t=0.085, emb=0.10, dilate=1,
                 shape=ringed(0.32, 0.76, rows, 0, 360 / cols, 0.024, collar_shape))
    mail(c, rows, cols, 0)
    reg["mask"] = lambda y, a: abs(math.cos(math.radians(a))) > 0.45
    c.wrap(M("Leather"), 0.71, 0.80, rows=2, cols=22, t=0.12, emb=0.09, dilate=1, shape=collar_shape, check=False)


def mail_sleeves(c):
    """Mail sleeve to the elbow under a domed steel shoulder cap with a rolled rim."""
    I, D, ox = M("Iron"), M("IronDark"), c.outx
    rows, cols = 7, 14
    ring = ringed(-0.44, 0.36, rows, 0, 360 / cols, 0.024, lambda y, a, r: r + 0.045 * vc.smoothstep(-0.05, -0.44, y))
    c.wrap(MAIL, -0.44, 0.36, rows=rows, cols=cols, t=0.055, emb=0.06, shape=ring)
    mail(c, rows, cols, 0)
    plate = lambda y, a, r: r + 0.03 + 0.09 * vc.smoothstep(0.74, 0.22, y)  # noqa: E731
    c.wrap(I, 0.24, 0.74, rows=3, cols=14, t=0.07, emb=0.05, cap_top=True, shape=plate)
    c.wrap(D, 0.20, 0.30, rows=2, cols=14, t=0.105, emb=0.07, shape=plate, check=False)
    for reg in c.regions:
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0
    crown(c, I, 0.72, 0.40, 0.14)
    studs_on(c, D, [(0.36, 90 * ox + da) for da in (-40, 40)], 0.055)
    crown(c, MAIL, 0.64, 0.38, 0.17)


def mail_vambrace(c):
    """Leather forearm guard with three steel splints."""
    cuff(c, M("Leather"), M("LeatherDark"), -0.46, 0.06, 0.03)
    surf, I = vc.Surface(c.geo), M("Iron")
    for da in (-46, 0, 46):
        vc.strip(c.geo, surf, I, vc.cyl_rays([(-0.38, 90 * c.outx + da), (0.0, 90 * c.outx + da)], 4), width=0.13, height=0.035, emb=0.04)


def mail_skirt(c):
    """Mail skirt with side slits under long cloth panels in front and behind."""
    R, G = M("Cloth_Red"), M("Gold")
    c.wrap(M("LeatherDark"), -0.24, 0.20, rows=3, cols=18, t=0.04, emb=0.045)
    rows, cols, step = 7, 12, 136 / 12
    start = len(c.geo.faces)
    for a0 in (-68, 112):
        c.wrap(MAIL, -0.82, 0.10, rows=rows, arc=(a0, a0 + 136), cols=cols, t=0.06, emb=0.045,
               shape=ringed(-0.82, 0.10, rows, a0, step, 0.024, skirt_shape))
    mail(c, rows, cols, start, 2)
    for cen in (0, 180):
        arc = (cen - 27, cen + 27)
        c.wrap(R, -1.20, 0.12, rows=6, arc=arc, cols=5, t=0.115, emb=-0.06, shape=skirt_shape)
        c.wrap(G, -1.23, -1.12, rows=2, arc=arc, cols=5, t=0.135, emb=-0.04, shape=skirt_shape, check=False)


def mail_belt(c):
    """Sword belt with a square buckle and a long strap end."""
    L, I, D = M("LeatherDark"), M("Iron"), M("IronDark")
    belt_band(c, L, -0.13, 0.19)
    g = vc.Geo()
    vc.box(g, (0, 0, 0), (0.34, 0.32, 0.13), D)
    vc.box(g, (0, 0, -0.05), (0.20, 0.18, 0.07), I)
    mount(c, g, 0.03, 0, 0.16)
    g = vc.Geo()
    for y in (-0.06, -0.21, -0.36):
        vc.box(g, (0, y, 0), (0.13, 0.155, 0.055), L)
    vc.box(g, (0, -0.45, 0), (0.15, 0.09, 0.07), I)
    mount(c, g, -0.08, 15, 0.17)
    for a in (-42, 42, 138, 222):
        r = c.surf.radius(0.03, a)
        ov.pad(c.geo, vc.pol(0.03, a, r + 0.065), radial(a), 0.10, 0.075, 0.05, 0.04, I, segs=8)


# --------------------------------------------------------------------------- headgear
def miner_cap(c):
    """Miner's leather cap: crossed seams, fur brim, ear and neck flaps, and a candle in an iron holder on the forehead."""
    L, D, I = M("Leather"), M("LeatherDark"), M("IronDark")
    c.wrap_noear(L, 0.27, 0.46, rows=3, cols=20, t=0.075, emb=0.05)
    H_wrap = lambda a: 0.17 * vc.smoothstep(118, 142, abs(ov.adiff(a, 0)))  # noqa: E731  short over the neck, long at the ears
    reg = c.wrap_noear(L, -0.26, 0.30, rows=4, arc=(82, 278), cols=14, t=0.125, emb=0.05, hem=H_wrap)
    reg["mask"] = lambda y, a: y >= -0.26 + H_wrap(a)
    c.wrap_noear(fur.MID, 0.26, 0.38, rows=2, cols=18, t=0.10, emb=0.06, check=False, shape=fur.uneven("miner_cap", 0.03))
    centre, radii = Vector((0.0, 0.31, 0.02)), (0.565, 0.37, 0.605)
    dome = [vc.R(centre.y + radii[1] * math.sin(math.radians(a)), radii[0] * math.cos(math.radians(a)),
                 radii[2] * math.cos(math.radians(a)), cz=centre.z, e=2.0) for a in (0, 18, 36, 54, 72)]
    vc.loft(c.geo, dome, L, segs=16, bottom=tuple(centre), top=(0, centre.y + radii[1], centre.z))
    for rx, rz in ((0.0, radii[2]), (radii[0], 0.0)):
        rings = []
        for k in range(8):
            a = math.radians(-74 + 148 * k / 7)
            d = Vector((rx * math.sin(a), radii[1] * math.cos(a), rz * math.sin(a)))
            side = Vector((0.035, 0, 0)) if rz else Vector((0, 0, 0.035))
            rings.append([centre + d * 0.94 - side, centre + d * 0.94 + side, centre + d * 1.06 + side, centre + d * 1.06 - side])
        vc.ring_loft(c.geo, rings, D)
    z = -0.70
    vc.box(c.geo, (0, 0.36, z + 0.06), (0.20, 0.22, 0.12), I)
    vc.tube(c.geo, [(0, 0.36, z - 0.05), (0, 0.44, z - 0.05)], [0.085, 0.085], I, segs=8, up=(0, 0, 1))
    vc.tube(c.geo, [(0, 0.38, z - 0.05), (0, 0.60, z - 0.05)], [0.055, 0.050], WAX, segs=8, up=(0, 0, 1))
    vc.tube(c.geo, [(0, 0.57, z - 0.05), (0, 0.65, z - 0.05), (0, 0.76, z - 0.04)], [0.018, 0.040, 0.0], GLOW, segs=6, up=(0, 0, 1))
    # one fur shade only: the cap already fills all six material slots
    fur.pelt(c, "miner_cap", [(fur.ring(0.31), 1.0, 0.17, 0.20, 0.15), (fur.ring(0.36), 0.9, 0.17, 0.20, 0.25)], 1292, shades=False)


def hair_topknot(c):
    """Shaved sides, a broad strip over the crown, a bound knot and a plaited tail with a gold ring."""
    n = 8
    c.strip(BEARD, vc.down_rays([(0, -0.40), (0, 0.0), (0, 0.42)], n), height=0.085, emb=0.06,
            widths=[0.30 * min(1.0, 0.42 + 1.6 * k / (n - 1)) for k in range(n)])
    c.strip(BEARD, back_rays([(0, 0.52), (0, 0.10), (0, -0.16)], 6), height=0.080, emb=0.06, widths=[0.30, 0.30, 0.29, 0.27, 0.24, 0.20])
    ellipsoid(c.geo, (0, 0.76, 0.14), (0.185, 0.17, 0.185), BEARD, u=10, v=6)
    vc.torus(c.geo, (0, 0.67, 0.13), (0, 1, 0), 0.145, 0.040, M("Gold"), major=12, minor=5)
    g = ob.Geo()
    hp.braid(g, [(0, 0.80, 0.20), (0, 0.72, 0.56), (0, 0.10, 0.80), (0, -0.30, 0.86)], 0.125, mat=BEARD, knots=10)
    g.mats = [M("Gold") if m == hp.hb.LEATHER else m for m in g.mats]
    c.geo.merge(vc.Geo.adopt(g))


# --------------------------------------------------------------------------- beards
CHIN = {"y0": -0.55, "y1": -0.34, "arc": [-34, 34], "cx": 0.0, "cz": 0.0, "capTop": False, "capBottom": False, "mask": None}


def beard_full(D, c):
    """Broad unbraided beard down to the chest that ends in one bound point, grizzled towards the ears."""
    g = D.beard_base(0.62, 0.135, 0.062, gather=0.55)
    g.verts = [Vector((v.x, v.y, v.z - 0.05 * vc.smoothstep(-0.58, -0.86, v.y))) for v in g.verts]  # clear of every collar
    geo = vc.Geo.adopt(g)
    geo.mats = [GREY if m == hp.hb.HAIR and abs(sum(geo.verts[i].x for i in f) / len(f)) > 0.36 else BEARD
                for m, f in zip(geo.mats, geo.faces)]
    low = min((v for v in geo.verts if abs(v.x) < 0.10), key=lambda v: v.y)
    vc.torus(geo, (0, low.y + 0.10, low.z + 0.02), (0, 1, 0), 0.115, 0.035, M("Gold"), major=10, minor=5)
    ellipsoid(geo, (0, low.y + 0.01, low.z + 0.02), (0.10, 0.13, 0.085), BEARD, u=8, v=6)
    c.geo.merge(geo)
    c.regions.append(dict(CHIN))


def moustache_braids(D, c):
    """Short beard under a huge moustache whose two ends hang to the chest as thick plaits with bronze rings."""
    g = D.beard_base(0.20, 0.115, 0.070)
    for s in (1, -1):
        hp.braid(g, [(0.17 * s, -0.24, -0.60), (0.30 * s, -0.46, -0.70), (0.40 * s, -0.80, -0.92), (0.40 * s, -1.22, -1.00)], 0.115, knots=9)
        vc.torus(g, (0.40 * s, -0.86, -0.945), (0, 1, 0.2), 0.105, 0.032, "ring", major=9, minor=4)
        vc.torus(g, (0.40 * s, -1.16, -0.995), (0, 1, 0), 0.085, 0.030, "ring", major=9, minor=4)
    geo = vc.Geo.adopt(g)
    geo.mats = [M("Gold") if m in (hp.hb.LEATHER, "ring") else BEARD for m in geo.mats]
    c.geo.merge(geo)
    c.regions.append(dict(CHIN))


# --------------------------------------------------------------------------- slots
THANE = ["dwarf_gorget", "hero_plate", "dwarf_pauldrons", "dwarf_bracers", "dwarf_kilt", "dwarf_tassets", "dwarf_belt"]
SETS = {
    "thane": THANE,
    "smith": ["smith_apron", "smith_cuffs", "smith_skirt", "smith_belt"],
    "ranger": ["ranger_jerkin", "ranger_mantle", "ranger_roll", "ranger_furs", "ranger_bracers", "ranger_coat", "ranger_belt"],
    "mail": ["mail_hauberk", "mail_tabard", "mail_collar", "mail_sleeves", "mail_vambraces", "mail_skirt", "mail_belt"],
}
DESCRIPTIONS = {
    "thane": "steel plate harness with collar, lamed pauldrons, kilt and tassets",
    "smith": "leather apron over the undershirt, bare arms, flared cuffs, belt with hammer and tongs",
    "ranger": "leather jerkin with bandolier, fur mantle and fur shoulders, split coat, lantern, rope and bed roll",
    "mail": "chain mail with sleeves and collar, domed shoulder caps, long tabard with a hammer sign",
}
SHOULDERS = ["dwarf_pauldrons", "ranger_furs", "mail_sleeves"]  # the smith's arms are bare
HEADGEAR_SLOT = {"slot": "headgear", "group": "head", "options": ["dwarf_helm", "miner_cap", "dwarf_topknot", None], "bulkCap": {"Head": 0.62}}
BEARD_SLOT = {"slot": "beard", "group": "head", "options": ["dwarf_beard", "beard_full", "moustache_braids"], "bulkCap": {"Head": 1.25},
              "pieces": {"dwarf_beard": (2, "the upper beads of one side braid hang free in front of the beard shell, more than the 0.03 "
                                                "studs the piece check bridges; one mesh, mesh unchanged since hero_dwarf_v1")}}
TORSO_SLOT = {"slot": "torso", "group": "torso", "sets": SETS, "options": list(SETS), "descriptions": DESCRIPTIONS, "kitStyles": SHOULDERS,
              "bulkCap": {"UpperArm": 0.45}, "seatGap": 0.02}  # the pauldron of hero_dwarf_v1 rests 0.0193 studs above the deltoid


def register(helpers, D):
    """helpers: shared builders of heroes.py; D: the module hero_dwarf (beard base)."""
    global H
    H = hoo.H = helpers
    hoo.BODY_ROW = "dwarf"
    cc.PALETTE.update(PALETTE)
    fur.register_shades()
    for name, (skin, dark) in TONES.items():
        ov.TONES[name] = (skin, dark)
        cc.PALETTE[f"OrcV_Skin_{name}"] = (skin, 0.0, 0.62)
        cc.PALETTE[f"OrcV_SkinDark_{name}"] = (dark, 0.0, 0.65)

    def S(name, cat, kind, desc, gen, slot, fn, attach=None, excludes=()):
        ov.part(ov.style(name, cat, kind, desc, excludes), gen, slot, fn, attach)

    S("smith_apron", "clothes", "shell", "leather bib with pocket and crossed straps", "UpperTorso", "armour", smith_apron)
    S("smith_cuffs", "clothes", "shell", "flared leather work cuffs", "LowerArm", "armour", smith_cuff)
    S("smith_skirt", "clothes", "shell", "apron skirt to the knees", "LowerTorso", "cloth", smith_skirt)
    S("smith_belt", "clothes", "shell", "tool belt with hammer, tongs and pouches", "LowerTorso", "belt", smith_belt)
    S("ranger_jerkin", "clothes", "shell", "leather jerkin with toggles and bandolier", "UpperTorso", "armour", ranger_jerkin)
    S("ranger_mantle", "clothes", "shell", "wide fur mantle", "UpperTorso", "cape", ranger_mantle, "NeckAttachment")
    S("ranger_roll", "clothes", "accessory", "rolled blanket on the back", "UpperTorso", "back", ranger_roll, "BodyBackAttachment")
    S("ranger_furs", "clothes", "shell", "leather sleeves with fur shoulder caps", "UpperArm", "armour", ranger_furs)
    S("ranger_bracers", "clothes", "shell", "laced leather bracers", "LowerArm", "armour", ranger_bracer)
    S("ranger_coat", "clothes", "shell", "split coat tails with a fur hem", "LowerTorso", "cloth", ranger_coat)
    S("ranger_belt", "clothes", "shell", "belt with lantern and rope", "LowerTorso", "belt", ranger_belt)
    S("mail_hauberk", "armour", "shell", "chain mail shirt", "UpperTorso", "armour", mail_hauberk)
    S("mail_tabard", "clothes", "shell", "cloth tabard with a hammer sign", "UpperTorso", "sash", mail_tabard)
    S("mail_collar", "armour", "shell", "mail collar", "UpperTorso", "cape", mail_collar, "NeckAttachment")
    S("mail_sleeves", "armour", "shell", "mail sleeves with domed shoulder caps", "UpperArm", "armour", mail_sleeves)
    S("mail_vambraces", "armour", "shell", "splinted leather vambraces", "LowerArm", "armour", mail_vambrace)
    S("mail_skirt", "armour", "shell", "mail skirt under long tabard panels", "LowerTorso", "cloth", mail_skirt)
    S("mail_belt", "clothes", "shell", "sword belt with a hanging strap end", "LowerTorso", "belt", mail_belt)
    S("miner_cap", "clothes", "shell", "leather cap with fur brim, ear flaps and a candle", "Head", "headgear", miner_cap, "HatAttachment", ["Head.hair"])
    S("dwarf_topknot", "hair", "accessory", "shaved sides, crown strip, knot and plaited tail", "Head", "hair", hair_topknot, "HairAttachment")
    S("beard_full", "hair", "accessory", "broad unbraided beard with one bound point", "Head", "beard", partial(beard_full, D), "FaceCenterAttachment")
    S("moustache_braids", "hair", "accessory", "short beard under two long plaited moustache ends", "Head", "beard", partial(moustache_braids, D), "FaceCenterAttachment")
    ov.FIT_SKIP |= {"beard_full", "moustache_braids",}  # hang free, as dwarf_beard
    ov.FIT_SKIP |= {"mail_collar", "ranger_mantle"}  # own smooth shape, as dwarf_gorget


# --------------------------------------------------------------------------- measured overlaps (cap = largest value measured)
_RIGID = "rigid pieces without joint relief or cloth simulation"
_THIGH = f"KNOWN LIMITATION: rigid waist flaps lie on the thighs, trousers cross them standing and more in the bent pose ({_RIGID})"
_HIP = f"bent hip: the thigh top moves into the belt and what hangs on it ({_RIGID})"
_WAIST = "the waist band of the skirt lies under the lower edge of the chest piece"
_OVER = "the belt is worn over the lower edge of the chest piece"
_KNEE = f"bent hip and knee: the shin piece moves into the skirt hem ({_RIGID})"
_ELBOW = f"bent elbow: the forearm piece swings into the shoulder piece ({_RIGID})"
_LIES = "the beard lies on the chest piece or collar and touches it"
_FLAP = "the sideburns run under the cheek or ear flap"
_ARMHOLE = "the shoulder piece overlaps the chest piece at the arm hole by design"
_COLLAR = "the shoulder piece is worn over or under the collar and embeds in its shoulder edge"
CROSS_OK = {
    ("hero_legs", "mail_belt"): (22, _HIP),
    ("hero_legs", "mail_skirt"): (185, _THIGH),
    ("hero_legs", "ranger_belt"): (96, _HIP),
    ("hero_legs", "ranger_coat"): (245, _THIGH),
    ("hero_legs", "smith_belt"): (40, _HIP),
    ("hero_legs", "smith_skirt"): (176, _THIGH),
    ("mail_belt", "mail_hauberk"): (28, _OVER),
    ("mail_belt", "mail_tabard"): (115, _OVER),
    ("mail_collar", "mail_vambraces"): (32, _ELBOW),
    ("mail_hauberk", "mail_skirt"): (83, _WAIST),
    ("mail_skirt", "mail_tabard"): (72, _WAIST),
    ("ranger_belt", "ranger_jerkin"): (28, _OVER),
    ("ranger_bracers", "ranger_mantle"): (66, _ELBOW),
    ("ranger_coat", "ranger_jerkin"): (79, _WAIST),
    ("smith_apron", "smith_belt"): (26, _OVER),
    ("smith_apron", "smith_skirt"): (44, _WAIST),
}
KIT_PAIR_OK = {
    ("beard_full", "dwarf_gorget", "cross"): (73, _LIES),
    ("beard_full", "dwarf_helm", "same"): (122, _FLAP),
    ("beard_full", "mail_collar", "cross"): (64, _LIES),
    ("beard_full", "miner_cap", "same"): (50, _FLAP),
    ("beard_full", "ranger_mantle", "cross"): (363, _LIES),
    ("dwarf_beard", "dwarf_gorget", "cross"): (10, _LIES),
    ("dwarf_beard", "dwarf_helm", "same"): (118, _FLAP),
    ("dwarf_beard", "mail_collar", "cross"): (18, _LIES),
    ("dwarf_beard", "mail_tabard", "cross"): (36, _LIES),
    ("dwarf_beard", "miner_cap", "same"): (50, _FLAP),
    ("dwarf_beard", "ranger_mantle", "cross"): (658, _LIES),
    ("dwarf_bracers", "dwarf_pauldrons", "cross"): (200, _ELBOW),
    ("dwarf_gorget", "dwarf_pauldrons", "cross"): (276, _COLLAR),
    ("dwarf_helm", "moustache_braids", "same"): (116, _FLAP),
    ("dwarf_pauldrons", "hero_plate", "cross"): (372, _ARMHOLE),
    ("hero_greaves", "mail_skirt", "cross"): (37, _KNEE),
    ("hero_greaves", "ranger_coat", "cross"): (23, _KNEE),
    ("hero_greaves", "smith_skirt", "cross"): (42, _KNEE),
    ("hero_splints", "ranger_coat", "cross"): (14, _KNEE),
    ("hero_splints", "smith_skirt", "cross"): (11, _KNEE),
    ("mail_collar", "mail_sleeves", "cross"): (321, _COLLAR),
    ("mail_collar", "moustache_braids", "cross"): (4, _LIES),
    ("mail_hauberk", "mail_sleeves", "cross"): (180, _ARMHOLE),
    ("mail_sleeves", "mail_vambraces", "cross"): (107, _ELBOW),
    ("miner_cap", "moustache_braids", "same"): (50, _FLAP),
    ("moustache_braids", "ranger_mantle", "cross"): (410, _LIES),
    ("ranger_bracers", "ranger_furs", "cross"): (227, _ELBOW),
    ("ranger_furs", "ranger_jerkin", "cross"): (234, _ARMHOLE),
    ("ranger_furs", "ranger_mantle", "cross"): (711, _COLLAR),
}


# --------------------------------------------------------------------------- presets (plain data)
_FIX = {"Orc_Body_Eye": "DwarfH_EyeWhite", "Orc_Body_Nail": "OrcV_Bone"}
PALETTES = {  # base material -> material; every garment takes its colours from here
    "forge": {"OrcV_Iron": "DwarfH_BlackSteel", "OrcV_IronDark": "OrcV_Hero_IronBlack", "OrcV_Gold": "DwarfH_Bronze",
              "OrcV_Leather": "DwarfH_LeatherRed", "OrcV_Cloth_Dark": "DwarfH_Linen", "OrcV_Cloth_Rag": "OrcV_LeatherTan",
              "OrcV_Fur_Grey": "OrcV_Fur_Dark"},
    "coal": {"OrcV_Iron": "DwarfH_Steel", "OrcV_IronDark": "DwarfH_Bronze", "OrcV_Gold": "DwarfH_Gold", "OrcV_Leather": "OrcV_LeatherTan",
             "OrcV_Cloth_Dark": "DwarfH_WoolGrey", "OrcV_Cloth_Rag": "OrcV_Cloth_Sack", "OrcV_Fur_Grey": "OrcV_Fur_Dark"},
    "pine": {"OrcV_Iron": "DwarfH_Steel", "OrcV_IronDark": "OrcV_Hero_IronBlack", "OrcV_Gold": "DwarfH_Bronze", "OrcV_Leather": "DwarfH_Leather",
             "OrcV_Cloth_Dark": "DwarfH_ClothGreen", "DwarfH_Cloth": "DwarfH_ClothRed", "OrcV_Fur_Grey": "OrcV_Fur_Tawny"},
    "snow": {"OrcV_Iron": "DwarfH_Steel", "OrcV_IronDark": "DwarfH_BlackSteel", "OrcV_Gold": "DwarfH_Gold", "OrcV_Leather": "DwarfH_WoolGrey", "DwarfH_Cloth": "DwarfH_ClothRed",
             "OrcV_LeatherTan": "DwarfH_Linen", "OrcV_Cloth_Dark": "DwarfH_Cloth", "OrcV_Fur_Grey": "DwarfH_FurPale"},
    "crimson": {"OrcV_Iron": "DwarfH_Steel", "OrcV_IronDark": "DwarfH_Bronze", "OrcV_Gold": "DwarfH_Gold", "OrcV_Leather": "DwarfH_Leather",
                "OrcV_Cloth_Dark": "DwarfH_WoolGrey", "OrcV_Cloth_Red": "DwarfH_ClothRed", "OrcV_Fur_Grey": "OrcV_Fur_Dark"},
    "deepmine": {"OrcV_Iron": "DwarfH_Bronze", "OrcV_IronDark": "OrcV_Hero_IronBlack", "OrcV_Gold": "DwarfH_Steel", MAIL: "DwarfH_BlackSteel", MAIL_DARK: "DwarfH_MailBlack",
                 "OrcV_Leather": "OrcV_LeatherDark", "OrcV_Cloth_Dark": "OrcV_Cloth_Dark", "OrcV_Cloth_Red": "DwarfH_ClothTeal"},
    "brass": {"OrcV_Iron": "DwarfH_Bronze", "OrcV_IronDark": "DwarfH_BlackSteel", "OrcV_Gold": "DwarfH_Steel", "OrcV_Cloth_Red": "DwarfH_ClothGreen",
              "OrcV_Cloth_Dark": "OrcV_LeatherDark", "OrcV_Leather": "DwarfH_LeatherRed", "OrcV_Cloth_Rag": "OrcV_LeatherTan"},
    "night": {"OrcV_Iron": "DwarfH_BlackSteel", "OrcV_IronDark": "DwarfH_Steel", "OrcV_Gold": "DwarfH_Steel", "OrcV_Cloth_Red": "DwarfH_ClothOchre",
              "OrcV_Cloth_Dark": "OrcV_Cloth_Dark", "OrcV_Leather": "OrcV_LeatherDark"},
}
_AXE, _HAMMER = ("axe", "AxeDwarfBearded"), ("hammer", "HammerDwarfGreathammer")  # both two-handed, as the grip of both hands
# id, name, weapon, skin tone, palette, (beard and hair, side and brow hair), headgear, beard, torso, shins, footwear
ROWS = [
    ("dwarf_forgemaster_v1", "Forgemaster", _HAMMER, "dwarf_ruddy", "forge", ("DwarfH_HairBlack", GREY), None, "moustache_braids", "smith", None, "boots"),
    ("dwarf_journeyman_v1", "Journeyman Smith", _HAMMER, "dwarf_dark", "coal", ("DwarfH_HairBrown", "DwarfH_HairBlack"), "dwarf_topknot", "beard_full", "smith", "hero_splints", "hero_boots"),
    ("dwarf_prospector_v1", "Prospector", _HAMMER, "dwarf_tan", "pine", ("DwarfH_HairCopper", "DwarfH_HairBrown"), "miner_cap", "moustache_braids", "ranger", "hero_splints", "foot_wraps"),
    ("dwarf_snowranger_v1", "Snow Ranger", _AXE, "dwarf_fair", "snow", ("DwarfH_HairBlond", "DwarfH_HairWhite"), "dwarf_topknot", "beard_full", "ranger", "hero_splints", "boots"),
    ("dwarf_hearthguard_v1", "Hearthguard", _AXE, "dwarf_fair", "crimson", ("DwarfH_HairBlond", "DwarfH_HairBlond"), "dwarf_helm", "dwarf_beard", "mail", "hero_greaves", "hero_boots"),
    ("dwarf_deepwarden_v1", "Deep Warden", _HAMMER, "dwarf_tan", "deepmine", ("DwarfH_HairBlack", "DwarfH_HairBlack"), None, "beard_full", "mail", "hero_splints", "hero_boots"),
    ("dwarf_elder_v1", "Bronze Elder", _AXE, "dwarf_ruddy", "brass", ("DwarfH_HairWhite", "DwarfH_HairWhite"), "dwarf_topknot", "dwarf_beard", "thane", "hero_greaves", "boots"),
    ("dwarf_ironwatch_v1", "Iron Watch", _HAMMER, "dwarf_dark", "night", ("DwarfH_HairCopper", "DwarfH_HairBlack"), "dwarf_helm", "moustache_braids", "thane", None, "hero_boots"),
]


def preset_rows():
    return [{"id": pid, "name": name, "role": "hero", "weaponClass": weapon[0], "weaponId": weapon[1], "twoHanded": True, "skin": skin,
             "recolor": fur.with_shades({**_FIX, **PALETTES[pal], BEARD: hair[0], GREY: hair[1]}),
             "body": {"Head": "dwarf_broadnose", "Hand": "hero_grip"},
             "picks": {"headgear": headgear, "beard": beard, "torso": torso, "shins": shins, "footwear": footwear}}
            for pid, name, weapon, skin, pal, hair, headgear, beard, torso, shins, footwear in ROWS]


render_sheets = partial(hok.render_sheets, prefix="dwarf-variants", zoom=1.17, face_rows=0.68)
