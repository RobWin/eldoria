"""ELF hero kit data and parts for heroes.py --race elf_m: coupled torso outfits, coupled heads and the named presets.

Loaded by hero_elf.race_row for both elf rows. The builders read every body-specific number from the fit table they are handed (FIT_M below, on
top of hero_elf.FIT_M); what else differs is in the row's "kit" entry (KIT_M below, hero_elf_f.KIT_F): fit, presets, measured caps, sheet prefix.
Outfit 1 (leaf) is the leaf armour of hero_elf_m_v1, built in hero_elf.py and unchanged. Original designs for this project:
  ranger   laced leather jerkin, cloth cowl with a short drape on the back, leaf-cut shoulder caps, quiver on a chest strap, split tails
  mage     long robe with crossed lapels, high collar, full shoulders, bell sleeves, broad sash with two hanging ends, split skirt panels
  guard    cloth coat under a half breastplate, three rows of silver feathers on the shoulders, long tabard, cloak with two brooches
A head is ONE coupled option (hair together with what is worn on it), so there are no exclusions between hair and headgear:
  circlet  the long hair and circlet of hero_elf_m_v1, unchanged
  hood     deep cloth hood that covers the ears, with the front hair seen inside
  tied     combed back into a tail bound with a gold ring, ears free
  braids   one thick plait down the back, two slim plaits in front of the ears, a narrow silver band
Coordinates are part-local studs (front = -Z, +X = character right) before the part's scale (iso and final undo it).
"""
import math
from functools import partial

from mathutils import Vector

import chars_common as cc
import hero_body as hbd
import hero_dwarf_kit as hdk
import hero_elf as E
import hero_orc_kit as hok
import hero_orc_outfits as hoo
import human_body as hb
import human_people as hp
import orc_body as ob
import orc_variants as ov
import variant_common as vc
from hero_dwarf_kit import mount, studs_on
from hero_orc_outfits import back_rays, sin2
from variant_common import ellipsoid

M = ov.M
H = None  # heroes.py helpers, handed over by register()
HAIR, HAIR_DARK, GEM = E.HAIR, E.HAIR_DARK, E.GEM
MAIN, SECOND, TRIM, SHIRT = "Cloth_Red", "Cloth_Green", "Gold", "Cloth_Dark"  # garment colour roles; the shirt and hose are the cloth-coloured body

PALETTE = {
    "ElfH_HairSilver": ((178, 184, 196), 0.0, 0.6), "ElfH_HairSilverDark": ((140, 146, 160), 0.0, 0.65),
    "ElfH_HairBlack": ((44, 38, 44), 0.0, 0.5), "ElfH_HairBlackDark": ((30, 26, 32), 0.0, 0.55),
    "ElfH_HairChestnut": ((112, 66, 40), 0.0, 0.55), "ElfH_HairChestnutDark": ((84, 48, 30), 0.0, 0.6),
    "ElfH_HairCopper": ((174, 88, 42), 0.0, 0.55), "ElfH_HairCopperDark": ((138, 66, 32), 0.0, 0.6),
    "ElfH_LipDeep": ((112, 64, 56), 0.0, 0.55), "ElfH_LipTan": ((172, 104, 86), 0.0, 0.55),
    "ElfH_Moss": ((84, 98, 58), 0.0, 0.85), "ElfH_Pine": ((36, 66, 52), 0.0, 0.85), "ElfH_Bark": ((78, 62, 48), 0.0, 0.85),
    "ElfH_Rust": ((146, 74, 44), 0.0, 0.8), "ElfH_Ochre": ((178, 136, 66), 0.0, 0.8), "ElfH_LeatherGrey": ((92, 90, 88), 0.0, 0.7),
    "ElfH_Midnight": ((40, 50, 92), 0.0, 0.75), "ElfH_Sky": ((116, 158, 188), 0.0, 0.75), "ElfH_Ivory": ((226, 218, 198), 0.0, 0.75),
    "ElfH_Plum": ((98, 52, 92), 0.0, 0.75), "ElfH_Wine": ((116, 36, 48), 0.0, 0.75), "ElfH_Slate": ((66, 74, 84), 0.0, 0.85),
    "ElfH_Teal": ((32, 104, 108), 0.0, 0.75), "ElfH_Night": ((38, 40, 52), 0.0, 0.85), "ElfH_Bronze": ((158, 112, 66), 0.5, 0.4),
    "ElfH_DarkSteel": ((92, 104, 118), 0.55, 0.4), "ElfH_Violet": ((142, 92, 186), 0.2, 0.2), "ElfH_Blue": ((66, 132, 214), 0.2, 0.2),
    "ElfH_Ruby": ((186, 44, 54), 0.2, 0.2),
}
TONES = {"elf_pale": ((232, 200, 180), (200, 160, 142)), "elf_tan": ((196, 142, 104), (158, 106, 76)),
         "elf_deep": ((126, 84, 62), (94, 60, 44))}

FIT_M = {  # what the kit adds to hero_elf.FIT_M; every number is part-local, before the body scale of the row
    "row": "elf_m",
    "top": (0.62, 0.17),  # upper edge of a chest garment, drop at the sides
    "cowl": {"gorgetDeep": {1: E.FIT_M["gorgetDeep"][1], -1: [(0.55, 0.498), (0.64, 0.460), (0.735, 0.385), (0.88, 0.315)]},
             "gorget": (0.66, 0.90, 0.12, 0.25), "gorgetRims": ((0.640, 0.700), (0.875, 0.925))},
    "robeCollar": {"gorget": (0.645, 0.935, 0.12, -0.06), "gorgetRims": ((0.630, 0.675), (0.910, 0.955))},
    "guardCollar": {"gorget": (0.66, 0.900, 0.03, 0.03), "gorgetRims": ((0.645, 0.685), (0.875, 0.915))},
    "tails": [(-1.30, 0.75, 0.52, 0.56), (-0.95, 0.70, 0.49, 0.52), (-0.42, 0.68, 0.45, 0.46)],
    "robe": [(-3.00, 0.90, 0.74, 0.70), (-2.20, 0.82, 0.60, 0.62), (-1.30, 0.745, 0.52, 0.55), (-0.95, 0.70, 0.49, 0.51), (-0.42, 0.67, 0.45, 0.46)],
    "tabard": [(-1.90, 0.78, 0.58, 0.58), (-0.95, 0.70, 0.49, 0.51), (-0.42, 0.67, 0.45, 0.46)],
    "cloak": [(-3.10, 0.74, 0.90), (-1.90, 0.68, 0.76), (-0.90, 0.62, 0.62), (0.10, 0.57, 0.535), (0.62, 0.52, 0.50)],  # height, half width, depth
    "brooch": (0.40, 0.55),
    "quiver": ((0.40, -0.66, 0.59), (0.585, 0.56, 0.62), 0.125),  # lower and upper end, radius
    "sashSlit": 0.0,  # padding of the gold sash rims over the open sides of the robe near its upper edge
    "strapBack": [(0.40, 138), (-0.09, 170), (-0.44, 226), (-0.66, 286)],  # height, azimuth of the strap on the back
    "hoodSections": [(-0.44, 0.47, 0.665), (-0.30, 0.56, 0.715), (-0.10, 0.63, 0.735), (0.12, 0.675, 0.735), (0.32, 0.665, 0.715), (0.52, 0.56, 0.665),
                     (0.70, 0.36, 0.580), (0.86, 0.012, 0.440)],  # depth, half width, crown height
    "hoodLow": -0.60, "hoodCowl": (-0.75, -0.50, 0.520, 0.470),  # lower edge; neck piece: from, to, half width, depth
    "hem": E.HEM, "hairMats": (HAIR, HAIR_DARK),  # hairline and hair colour slots of the row's own hair
    "tail": [(0.20, 0.62), (0.17, 0.74), (0.02, 0.815), (-0.28, 0.815), (-0.62, 0.800), (-0.90, 0.800), (-1.04, 0.806), (-1.14, 0.815)],  # height, depth
    "backPlait": [(0.16, 0.600), (-0.02, 0.660), (-0.30, 0.755), (-0.62, 0.790), (-0.98, 0.800)],
}


# --------------------------------------------------------------------------- shared helpers
def final(c, fit, g):
    """Merge a piece that was built at final proportions: undo the part's Y scale."""
    k = 1.0 / hbd.PROPORTIONS[fit["row"]]["bodyScale"][c.gen][1]
    c.geo.merge(g.mapped(lambda v: Vector((v.x, v.y * k, v.z))))


def recolour(c, start, table):
    c.geo.mats[start:] = [table.get(m, m) for m in c.geo.mats[start:]]


def collar(c, fit, key, cloth, trim):
    """The closed collar of the leaf armour with other edges and materials (its own smooth shape, clear of long hair)."""
    start = len(c.geo.faces)
    E.elf_gorget(H, c, {**fit, **fit[key]})
    recolour(c, start, {M("Iron"): cloth, M("Gold"): trim})


def hull(table, fold=0.0, folds=9):
    """Shape function of a hanging skirt: body radius at the waist, then the superellipse of the table (height, half width, depth in
    front, depth behind); fold: depth of soft vertical folds that grow downwards."""
    def shape(y, a, r):
        w, front, back = (hp.interp([(k[0], k[i]) for k in table], y) for i in (1, 2, 3))
        si, co = abs(math.sin(math.radians(a))), math.cos(math.radians(a))
        ell = ((si / w) ** 2.2 + (abs(co) / (front if co >= 0 else back)) ** 2.2) ** (-1 / 2.2)
        f = vc.smoothstep(-0.12, -0.42, y)
        return r * (1 - f) + ell * f + fold * vc.smoothstep(-0.4, -1.4, y) * math.cos(math.radians(a * folds))
    return shape


def panel(c, cloth, trim, arc, y0, y1, shape, rows, cols, hem=None, t=0.045, side=False):
    """Hanging cloth panel with a trimmed hem; side: trimmed vertical edges too."""
    H.curved_wrap(c, cloth, y0, y1, rows=rows, cols=cols, arc=arc, t=t, emb=0.04, hem=hem, shape=shape)
    c.wrap(trim, y0 - 0.015, y0 + 0.055, rows=2, cols=cols, arc=arc, t=t + 0.017, emb=0.045, hem=hem, top=hem, shape=shape, check=False)
    for a0, a1 in ((arc[0] - 0.6, arc[0] + 2.6), (arc[1] - 2.6, arc[1] + 0.6)) if side else ():
        c.wrap(trim, y0, y1 - 0.12, rows=rows, cols=1, arc=(a0, a1), t=t + 0.017, emb=0.045, hem=hem, shape=shape, check=False)


def shoulder(c, fit, tiers, cols=16):
    """Shoulder piece of overlapping tiers round the leaning upper arm; tier: (cloth, trim or None, from, to, extra radius, hem(degrees from the
    outer side), dome?). The dome closes over the arm top; the side towards the chest is not claimed as coverage."""
    out, cx = 90.0 * c.outx, -0.075 * c.outx
    _crown, dome_h, dome_y = fit["pauldronTop"]
    for cloth, trim, y0, y1, extra, edge, dome in tiers:
        hem = lambda a, edge=edge: edge(ov.adiff(a, out))  # noqa: E731

        def shape(y, a, r, extra=extra):
            up = max(0.0, (y - dome_y) / dome_h)
            return (fit["pauldron"][1] + extra) * math.sqrt(max(0.05, 1 - up * up)) + 0.05 * vc.smoothstep(dome_y, 0.0, y)

        reg = c.wrap(cloth, y0, y1, rows=7 if dome else 3, cols=cols, t=0.045, emb=0.05, cx=cx, hem=hem, cap_top=dome, shape=shape)
        reg["mask"] = lambda y, a, y0=y0, hem=hem: y >= y0 + hem(a) and abs(ov.adiff(a, -out)) > 84.0
        if trim:
            c.wrap(trim, y0 - 0.012, y0 + 0.036, rows=2, cols=cols, t=0.064, emb=0.06, cx=cx, hem=hem, top=hem, shape=shape, check=False)


def leaf_edge(depth, width=95.0):
    return lambda d: -depth * max(0.0, 1 - abs(d) / width) ** 1.35


def feather_edge(depth, phase=0):
    """One feather tip per two columns of a 16-column tier."""
    return lambda d: -depth * ((round(d / 22.5) + phase) % 2)


def lacing(c, mat, rows, half, ray=vc.front_rays, w=0.036):
    surf = vc.Surface(c.geo)
    for y0, y1 in zip(rows, rows[1:]):
        for s in (-1, 1):
            vc.strip(c.geo, surf, mat, ray([(-half * s, y0), (half * s, y1)], 4), width=w, height=0.026, emb=0.03)


# --------------------------------------------------------------------------- outfit 2: ranger
def ranger_jerkin(c, fit):
    """Close leather jerkin, laced in front over a shirt-coloured gap, with a leaf-cut lower edge and dark seams."""
    L, D = M("Leather"), M("LeatherDark")
    edge, side = fit["top"]
    top = lambda a: -side * sin2(a) - 0.16 * E._tip(a, 0, 34)  # noqa: E731
    H.curved_wrap(c, L, -0.84, edge, rows=7, cols=24, t=0.050, emb=0.044, top=top)
    c.wrap(D, -0.875, -0.80, rows=2, cols=24, t=0.070, emb=0.05, check=False)
    surf = vc.Surface(c.geo)
    for a in (-52, 52, 128, 232):
        vc.strip(c.geo, surf, D, vc.cyl_rays([(-0.80, a), (0.24, a * 0.8 if abs(a) < 90 else a)], 6), width=0.050, height=0.016, emb=0.03)
    H.tapered_plate(c, M(SECOND), -0.80, 0.42, lambda v: 7.5, rows=8, cols=2, t=0.066, emb=0.02)
    c.regions.pop()
    lacing(c, M("LeatherTan"), (-0.70, -0.50, -0.30, -0.10, 0.10, 0.30), 0.105)


def ranger_cowl(c, fit):
    collar(c, fit, "cowl", M(SECOND), M(MAIN))


def ranger_quiver(c, fit):
    """Quiver behind the right shoulder, clear of long hair, on a strap over the chest; three fletched arrows."""
    D, T, G, W = M("LeatherDark"), M("LeatherTan"), M(TRIM), M("Bone")
    low, high, r = (Vector(fit["quiver"][0]), Vector(fit["quiver"][1]), fit["quiver"][2])
    k = hbd.PROPORTIONS[fit["row"]]["bodyScale"]["UpperTorso"][1]
    a, b = (Vector((p.x, p.y * k, p.z)) for p in (low, high))
    d = (b - a).normalized()
    g = vc.Geo()
    vc.tube(g, [a, a + d * 0.06, a.lerp(b, 0.5), b], [r * 0.62, r * 0.84, r * 0.95, r], D, segs=10, up=(0, 0, 1))
    for t in (0.10, 0.52, 0.97):
        p = a.lerp(b, t)
        vc.tube(g, [p - d * 0.035, p + d * 0.035], [r * 1.12, r * 1.14], G if t > 0.9 else T, segs=10, up=(0, 0, 1))
    side = d.cross(Vector((0, 0, 1))).normalized()
    for n, (u, v, ln) in enumerate(((-0.045, 0.02, 0.30), (0.05, 0.03, 0.36), (0.0, -0.05, 0.25))):
        p = b + side * u + Vector((0, 0, v)) - d * 0.05
        q = p + d * ln
        vc.tube(g, [p, q], [0.016, 0.016], W, segs=5, up=(0, 0, 1))
        for w in (side, d.cross(side)):
            m = q - d * 0.075
            g.add([m + d * s0 * 0.075 + w * s1 * 0.045 + d.cross(w) * s2 * 0.012 for s0 in (-1, 1) for s1 in (-1, 1) for s2 in (-1, 1)],
                  [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]], M(MAIN) if n != 1 else M(SECOND))
    for t in (0.22, 0.86):  # holders that reach into the jerkin
        p = a.lerp(b, t)
        g.add([p + Vector((x, y, z)) for x in (-0.07, 0.05) for y in (-0.045, 0.045) for z in (-0.32, -0.02)],
              [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]], D)
    final(c, fit, g)


def ranger_strap(c, fit):
    """Quiver strap from the right shoulder across chest and back to the left hip, with a leaf buckle."""
    D = M("LeatherDark")
    H._strap(c, [(0.40, 42), (0.12, 16), (-0.30, -26), (-0.66, -70)], 14, 0.125, 0.045, 0.03, D)
    H._strap(c, fit["strapBack"], 14, 0.125, 0.028, 0.03, D)
    r = c.surf.radius(0.08, 12)
    g = vc.Geo()
    ellipsoid(g, (0, 0, 0), (0.060, 0.115, 0.035), M(TRIM), u=8, v=4)
    mount(c, g.mapped(lambda v: Vector((v.x * 0.8 - v.y * 0.6, v.x * 0.6 + v.y * 0.8, v.z))), 0.08, 12, 0.055) if r else None


def ranger_shoulder(c, fit):
    """Short cloth sleeve under a leaf-cut leather cap."""
    shoulder(c, fit, ((M(MAIN), None, 0.00, 0.44, -0.030, lambda d: 0.0, False),
                      (M("Leather"), M("LeatherDark"), 0.27, fit["pauldronTop"][0], 0.0, leaf_edge(0.20), True)))


def ranger_guard(c):
    """Long laced archer's guard."""
    L, D, out = M("Leather"), M("LeatherDark"), 90.0 * c.outx
    top = lambda a: 0.10 * E._tip(a, out, 80)  # noqa: E731
    H.curved_wrap(c, L, -0.49, 0.12, rows=6, cols=16, t=0.034, emb=0.04, top=top)
    for y in (-0.50, 0.08):
        c.wrap(D, y, y + 0.055, rows=2, cols=16, t=0.052, emb=0.05, check=False, **({"hem": top, "top": top} if y > 0 else {}))
    lacing(c, M("LeatherTan"), (-0.40, -0.26, -0.12, 0.02), 24 * c.outx, lambda p, n: vc.cyl_rays([(y, out + a) for a, y in p], n))


def ranger_tails(c, fit):
    """Tunic tails: two short pointed ones in front, a long split one behind, over a short shirt-coloured hem."""
    A, B, sh = M(MAIN), M(SECOND), hull(fit["tails"], 0.012)
    panel(c, A, B, (100, 178), -1.12, 0.19, sh, 6, 7, hem=lambda a: -0.20 * E._tip(a, 150, 40))
    panel(c, A, B, (182, 260), -1.12, 0.19, sh, 6, 7, hem=lambda a: -0.20 * E._tip(a, 210, 40))
    panel(c, A, B, (-72, -3), -0.72, 0.19, sh, 6, 7, hem=lambda a: -0.24 * E._tip(a, -34, 38))
    panel(c, A, B, (3, 72), -0.72, 0.19, sh, 6, 7, hem=lambda a: -0.24 * E._tip(a, 34, 38))


def ranger_belt(c, fit):
    """Leather belt with a round buckle, two pouches and a short tool sheath behind."""
    L, D, G = M("Leather"), M("LeatherDark"), M(TRIM)
    c.wrap(D, -0.10, 0.11, rows=3, cols=26, emb=0.05, dilate=0, t_fn=lambda y, a: 0.052 - 0.018 * sin2(a))
    g = vc.Geo()
    vc.torus(g, (0, 0, 0), (0, 0, 1), 0.085, 0.024, G, major=12, minor=5)
    vc.box(g, (0, 0, 0), (0.035, 0.17, 0.035), G)
    mount(c, g, 0.01, 0, 0.055)
    for a in (-38, 40):
        g = vc.Geo()
        ellipsoid(g, (0, 0, 0), (0.105, 0.125, 0.075), L, u=10, v=6, e=2.8)
        vc.box(g, (0, 0.055, -0.012), (0.205, 0.075, 0.150), D)
        ellipsoid(g, (0, 0.02, -0.088), (0.022, 0.022, 0.020), G, u=6, v=4)
        mount(c, g, -0.13, a, 0.085)


# --------------------------------------------------------------------------- outfit 3: mage
def mage_robe(c, fit):
    """Robe bodice with crossed lapels in the second colour, edged in gold."""
    A, B, G = M(MAIN), M(SECOND), M(TRIM)
    edge, side = fit["top"]
    H.curved_wrap(c, A, -0.87, edge, rows=8, cols=26, t=0.045, emb=0.05, top=lambda a: -side * sin2(a))
    surf = vc.Surface(c.geo)
    for s in (-1, 1):  # the left lapel lies over the right one
        path = [(0.27 * s, 0.53), (0.24 * s, 0.24), (0.11 * s, -0.08), (0.0, -0.29), (-0.22 * s, -0.82)][:5 if s > 0 else 4]  # the lower one ends under it
        h = 0.022 if s > 0 else 0.042
        vc.strip(c.geo, surf, B, vc.front_rays(path, 11), width=0.215, height=h, emb=0.03)
        vc.strip(c.geo, surf, G, vc.front_rays([(x - 0.112 * s, y - 0.01) for x, y in path], 11), width=0.036, height=h + 0.012, emb=0.03)
    for s in (-1, 1):
        vc.strip(c.geo, surf, G, back_rays([(0.34 * s, 0.50), (0.02 * s, -0.10)], 6), width=0.036, height=0.014, emb=0.03)


def mage_shoulder(c, fit):
    """Full cloth shoulder over a sleeve that runs down to the elbow."""
    A, B, G = M(MAIN), M(SECOND), M(TRIM)
    c.wrap(A, -0.50, 0.20, rows=5, cols=14, t=0.040, emb=0.05, shape=lambda y, a, r: r + 0.012 + 0.040 * vc.smoothstep(-0.05, -0.50, y))
    inner = 90.0 * c.outx
    c.regions[-1]["mask"] = lambda y, a: abs(ov.adiff(a, -inner)) > 84.0
    shoulder(c, fit, ((B, G, 0.10, fit["pauldronTop"][0], 0.040, lambda d: 0.03 * math.cos(math.radians(8 * d)), True),))


def mage_sleeve(c):
    """Bell sleeve: opens towards the wrist, more on the outside and behind than towards the hip."""
    A, B, G, out = M(MAIN), M(SECOND), M(TRIM), 90.0 * c.outx
    wide = lambda a: max(0.02, 0.45 + 0.55 * math.cos(math.radians(ov.adiff(a, out + 25 * c.outx))))  # noqa: E731
    sh = lambda y, a, r: r + 0.020 + 0.155 * wide(a) * vc.smoothstep(0.10, -0.52, y)  # noqa: E731
    hem = lambda a: -0.13 * wide(a) ** 2  # noqa: E731
    H.curved_wrap(c, A, -0.44, 0.40, rows=7, cols=18, t=0.036, emb=0.045, shape=sh, hem=hem)
    c.wrap(B, -0.45, -0.33, rows=2, cols=18, t=0.050, emb=0.055, shape=sh, hem=hem, top=hem, check=False)
    c.wrap(G, -0.33, -0.30, rows=2, cols=18, t=0.054, emb=0.055, shape=sh, hem=hem, top=hem, check=False)


def mage_skirt(c, fit):
    """Ankle-long robe skirt: a front and a back panel in soft folds, open at the sides, with a broad hem."""
    A, B, G, sh = M(MAIN), M(SECOND), M(TRIM), hull(fit["robe"], 0.020)
    low = fit["robe"][0][0]
    for cen in (0, 180):
        arc = (cen - 80, cen + 80)
        H.curved_wrap(c, A, low, 0.19, rows=9, cols=12, arc=arc, t=0.045, emb=0.04, shape=sh)
        c.wrap(B, low - 0.02, low + 0.20, rows=2, cols=12, arc=arc, t=0.062, emb=0.05, shape=sh, check=False)
        c.wrap(G, low + 0.20, low + 0.25, rows=2, cols=12, arc=arc, t=0.064, emb=0.05, shape=sh, check=False)


def mage_sash(c, fit):
    """Broad wound sash, a gem clasp and two hanging ends."""
    B, G = M(SECOND), M(TRIM)
    thick = lambda y, a: 0.052 - 0.022 * sin2(a)  # noqa: E731  thinner where the arms hang
    pad = fit["sashSlit"]
    over = (lambda y, a, r: r + pad * vc.smoothstep(0.0, 0.16, y) * (abs(abs(ov.adiff(a, 0)) - 90) < 8.0)) if pad else None
    c.wrap(B, -0.20, 0.20, rows=5, cols=24, emb=0.05, dilate=0, t_fn=thick)
    for y in (-0.215, -0.02, 0.165):
        c.wrap(G, y, y + 0.036, rows=2, cols=24, emb=0.05, dilate=0, check=False, shape=over, t_fn=lambda y, a: thick(y, a) + 0.012)
    sh = hull(fit["robe"], 0.0)
    for cen, w, low in ((-7.5, 6.0, -1.72), (7.5, 6.0, -1.50)):  # the two ends hang in front of the robe
        arc, lift = (cen - w, cen + w), lambda y, a, r: sh(y, a, r) + 0.075
        c.wrap(B, low, -0.05, rows=6, cols=2, arc=arc, t=0.030, emb=0.030, shape=lift, check=False)
        c.wrap(G, low - 0.02, low + 0.09, rows=2, cols=2, arc=arc, t=0.044, emb=0.040, shape=lift, check=False)
    g = vc.Geo()
    ellipsoid(g, (0, 0, 0), (0.155, 0.150, 0.055), G, u=12, v=6)
    ellipsoid(g, (0, 0, -0.045), (0.070, 0.070, 0.040), GEM, u=8, v=6)
    mount(c, g, 0.03, 0, 0.065)


# --------------------------------------------------------------------------- outfit 4: guard
def guard_coat(c, fit):
    """Cloth coat under a silver half breastplate that ends in a point, with a gold star."""
    A, I, G = M(MAIN), M("Iron"), M(TRIM)
    edge, side = fit["top"]
    H.curved_wrap(c, A, -0.87, edge, rows=8, cols=24, t=0.036, emb=0.05, top=lambda a: -side * sin2(a))
    point = lambda a: -0.34 * E._tip(a, 0, 70)  # noqa: E731
    top = lambda a: -side * sin2(a)  # noqa: E731
    H.curved_wrap(c, I, 0.02, edge + 0.01, rows=5, cols=14, arc=(-72, 72), t=0.072, emb=0.03, hem=point, top=top)
    c.wrap(G, -0.015, 0.045, rows=2, cols=14, arc=(-72, 72), t=0.090, emb=0.03, hem=point, top=point, check=False)
    r = max(c.surf.radius(0.24, a) for a in (-6, 0, 6))
    g = vc.Geo()
    for n in range(8):  # eight-pointed star
        th, ln = math.pi * n / 4, 0.20 if n % 2 == 0 else 0.115
        d, w = Vector((math.sin(th), math.cos(th), 0)), Vector((math.cos(th), -math.sin(th), 0)) * 0.036
        z = Vector((0, 0, 0.030))
        g.add([-z, w * 1.0 + d * 0.03, d * ln, d * 0.03 - w, z + d * 0.02], [[0, 1, 2], [0, 2, 3], [4, 2, 1], [4, 3, 2], [0, 4, 1], [0, 3, 4]], G)
    ellipsoid(g, (0, 0, -0.012), (0.050, 0.050, 0.034), GEM, u=8, v=4)
    hoo.iso(c, g, (0, 0.24, -r - 0.112))


def guard_cloak(c, fit):
    """Long cloak from shoulder to shoulder; close to the back where long hair lies on it, wider below. Rigid, no cloth simulation."""
    B, G, table = M(SECOND), M(TRIM), fit["cloak"]
    rows, cols, y0, y1 = 11, 14, table[0][0], table[-1][0]
    O, I = [], []
    for i in range(rows):
        y = y0 + 0.075 * i if i < 2 else y0 + 0.075 + (y1 - 0.055 - y0 - 0.075) * (i - 1) / (rows - 3) if i < rows - 1 else y1  # narrow hem and top edge
        w, z = (hp.interp([(k[0], k[n]) for k in table], y) for n in (1, 2))
        f = vc.smoothstep(0.0, -1.6, y)
        o, n = [], []
        for j in range(cols + 1):
            u = -1 + 2 * j / cols
            p = Vector((w * u, y, z - 0.13 * u ** 4 * (1 - 0.4 * f) + 0.035 * f * math.cos(4 * math.pi * u)))
            o.append(p + Vector((0, 0, 0.020)))
            n.append(p - Vector((0, 0, 0.022)))
        O.append(o)
        I.append(n)
    start = len(c.geo.faces)
    vc.grid_solid(c.geo, B, O, I)
    c.geo.mats[start:start + cols] = [G] * cols  # gold hem
    first = start + (rows - 1) * cols
    c.geo.mats[first:first + cols] = [G] * cols


def guard_clasps(c, fit):
    """The cloak comes over both shoulders and is held on the chest by two leaf brooches."""
    B, G = M(SECOND), M(TRIM)
    x, y = fit["brooch"]
    for s in (-1, 1):
        c.strip(B, vc.front_rays([(x * s, y - 0.12), (x * s * 1.10, y + 0.06)], 4) + vc.down_rays([(x * s * 1.16, -0.18), (x * s * 1.18, 0.20)], 5)
                + back_rays([(x * s * 1.14, y + 0.06), (x * s * 1.08, y - 0.16)], 4), width=0.20, height=0.056, emb=0.05)
        h = c.surf.ray((x * s, y - 0.10, -4.0), (0, 0, 1))
        g = vc.Geo()
        ellipsoid(g, (0, 0, 0), (0.075, 0.105, 0.035), G, u=8, v=4)
        ellipsoid(g, (0, 0, -0.030), (0.034, 0.040, 0.022), GEM, u=6, v=4)
        hoo.iso(c, g, (x * s, y - 0.10, h[0].z - 0.062))


def guard_collar(c, fit):
    collar(c, fit, "guardCollar", M(MAIN), M(TRIM))


def guard_shoulder(c, fit):
    """Three rows of silver feathers below a smooth cap."""
    I, D, G = M("Iron"), M("IronDark"), M(TRIM)
    shoulder(c, fit, ((I, None, -0.02, 0.20, 0.030, feather_edge(0.13), False), (D, None, 0.12, 0.34, 0.022, feather_edge(0.13, 1), False),
                      (I, None, 0.26, 0.46, 0.012, feather_edge(0.13), False), (I, G, 0.42, fit["pauldronTop"][0], 0.0, leaf_edge(0.06), True)))


def guard_bracer(c):
    """Cloth-lined short silver guard on the back of the forearm, with a feather edge towards the elbow."""
    I, G, A, out = M("Iron"), M(TRIM), M(MAIN), 90.0 * c.outx
    c.wrap(A, -0.49, 0.10, rows=5, cols=16, t=0.026, emb=0.04)
    H.tapered_plate(c, I, -0.45, 0.20, lambda v: 62 - 40 * v, centre=out, rows=6, cols=6, t=0.052, emb=0.03, lining=G)
    c.wrap(G, -0.505, -0.455, rows=2, cols=16, t=0.050, emb=0.05, check=False)


def guard_tabard(c, fit):
    """Long tabard panels in front and behind with gold edges over a short coat skirt."""
    A, B, G = M(MAIN), M(SECOND), M(TRIM)
    sh = hull(fit["tabard"], 0.0)
    for cen in (0, 180):
        H.curved_wrap(c, B, -0.80, 0.19, rows=5, cols=14, arc=(cen - 74, cen + 74), t=0.036, emb=0.04, shape=sh)
    for cen, low in ((0, -1.72), (180, -1.50)):
        lift = lambda y, a, r: sh(y, a, r) + 0.036 * vc.smoothstep(0.1, -0.3, y)  # noqa: E731
        panel(c, A, G, (cen - 30, cen + 30), low, 0.16, lift, 8, 6, hem=lambda a, cen=cen: -0.20 * E._tip(a, cen, 34), side=True)


def guard_belt(c, fit):
    """Belt of silver plates with a star clasp."""
    L, I, G = M("Leather"), M("Iron"), M(TRIM)
    c.wrap(L, -0.10, 0.11, rows=3, cols=22, arc=(-128, 128), t=0.046, emb=0.05, dilate=0)
    for a in (-72, -51, -30, 30, 51, 72):
        r = c.surf.radius(0.015, a)
        ov.pad(c.geo, vc.pol(0.015, a, r + 0.040), hoo.radial(a), 0.066, 0.085, 0.030, 0.04, I, segs=6)
    h = c.surf.radius(0.015, 0)
    ov.pad(c.geo, vc.pol(0.015, 0, h + 0.040), Vector((0, 0, -1)), 0.125, 0.140, 0.050, 0.05, G, segs=8)
    ov.pad(c.geo, vc.pol(0.015, 0, h + 0.080), Vector((0, 0, -1)), 0.055, 0.062, 0.030, 0.03, GEM, segs=8)


# --------------------------------------------------------------------------- heads
def scalp_region(c, hem):
    def scalp(y, a):
        side = abs(ov.adiff(a, 0))
        return y >= hp.interp(hem, side) + 0.06 and not (86 < side < 135 and y < 0.42)  # not the hairline, not the ears
    c.regions.append({"y0": 0.19, "y1": 0.60, "arc": [0, 360], "cx": 0.0, "cz": 0.0, "capTop": True, "capBottom": False, "mask": scalp})


def merge_hair(c, g, fit):
    """Shared strand colours (human hair, hero_elf_f._plait) become the row's own hair slots."""
    geo, (hair, dark) = vc.Geo.adopt(g), fit["hairMats"]
    table = {hb.HAIR: hair, HAIR_DARK: dark, "ElfH_HairAuburn": hair}
    geo.mats = [table.get(m, m) for m in geo.mats]
    c.geo.merge(geo)


def swept_locks(g, hem, n, y_end, r=0.076, lift=0.094):
    """Broad flat locks combed from the hairline to one point behind (azimuth 180, height y_end): seven over the crown, n round each side.
    Every lock starts thin inside the cap, so the hairline has no blunt ends."""
    def lock(pts, w):
        p = pts[3]
        hb.sweep(g, pts, [r * w * q for q in (0.42, 0.85, 1.0, 1.08, 1.05, 1.0, 0.85)], hb.HAIR, segs=5, flat=0.45, flat_axis=(p.x, p.y * 0.8, p.z))

    end = hp.skull_pt(y_end, 180, 0.045)
    for k in range(7):
        phi = -39 + 13 * k
        x, back = 0.36 * phi / 39, hp.skull_pt(0.50, 180 - 1.1 * phi, 0.055)
        lock([hp.skull_pt(hp.interp(hem, abs(phi)) + 0.020, phi, 0.002), hp.skull_pt(0.490, phi, 0.050), Vector((x * 1.05, 0.632 - 0.55 * x * x, -0.16)),
              Vector((x * 1.05, 0.662 - 0.55 * x * x, 0.10)), Vector((x * 0.95, 0.615 - 0.45 * x * x, 0.33)), back.lerp(end, 0.25), end], 1.0)
    for s in (1, -1):
        for k in range(n):
            f = (k + 0.5) / n
            phi = 44 + 56 * f
            y = hp.interp(hem, phi) + 0.012
            pts = [hp.skull_pt(y, phi * s, 0.004)]
            for t in (0.14, 0.32, 0.5, 0.68, 0.85, 1.0):
                yy = y + 0.05 + (y_end - y - 0.05) * t + (0.24 - 0.17 * f) * math.sin(math.pi * t) * (1 - 0.25 * t)
                pts.append(hp.skull_pt(min(yy, 0.53), (phi + (176 - phi) * t) * s, lift * (0.66 + 0.34 * math.sin(math.pi * t))))
            lock(pts, 0.92)


def tied_hair(c, fit):
    """Hair combed back over the ears into a tail that a gold ring holds at the back of the head."""
    g, hem = ob.Geo(), fit["hem"]
    hp.cap(g, hem, th=0.036, mat=HAIR_DARK, rows=7, segs=30, part=None, groove=0.10)
    swept_locks(g, hem, 5, 0.20)
    ob.ellipsoid(g, (0, 0.20, 0.575), (0.120, 0.120, 0.110), hb.HAIR, u=10, v=6)
    path = fit["tail"]
    for k, (dx, dz, w) in enumerate(((0.0, 0.0, 1.0), (0.085, -0.028, 0.8), (-0.085, -0.028, 0.8), (0.045, 0.035, 0.7), (-0.045, 0.035, 0.7))):
        pts = [Vector((dx * min(1.0, j / 2.5) * (1.25 - 0.10 * j), y + (0.04 * (k % 3) if j == 7 else 0.0), z + dz * min(1.0, j / 2))) for j, (y, z) in enumerate(path)]
        hb.sweep(g, pts, [q * w for q in (0.065, 0.085, 0.105, 0.120, 0.112, 0.090, 0.066, 0.034)], (hb.HAIR, HAIR_DARK)[k in (1, 2)], segs=7, flat=0.62)
    merge_hair(c, g, fit)
    vc.torus(c.geo, (0, 0.190, 0.690), (0, -0.35, 1), 0.092, 0.030, M(TRIM), major=14, minor=6)
    scalp_region(c, hem)


def braided_hair(c, fit):
    """Close combed hair, a thick clasped plait down the back, a slim plait in front of each ear, a narrow band."""
    import hero_elf_f as F  # her plait builder; imports hero_elf only
    g, hem = ob.Geo(), fit["hem"]
    hp.cap(g, hem, th=0.036, mat=HAIR_DARK, rows=7, segs=30, part=0, groove=0.10)
    swept_locks(g, hem, 5, 0.14)
    for s in (1, -1):  # slim plaits from the temple to below the jaw
        pts = []
        for phi, y, gap in ((44, 0.33, 0.050), (54, 0.20, 0.045), (60, 0.08, 0.050), (63, -0.07, 0.050), (62, -0.23, 0.045)):
            q = hp.skull_pt(max(y, -0.10), phi * s, gap)
            pts.append((q.x, y, q.z))
        end = F._plait(g, pts, 0.042, 12, taper=0.25)[-1]
        ob.ellipsoid(g, end + Vector((0, -0.02, 0)), (0.034, 0.030, 0.034), M(TRIM), u=8, v=4)
        hb.sweep(g, [end, end + Vector((0, -0.07, 0)), end + Vector((0, -0.13, 0))], [0.018, 0.026, 0.004], hb.HAIR, segs=5)
    end = F._plait(g, [(0, y, z) for y, z in fit["backPlait"]], 0.120, 13, taper=0.35)[-1]
    ob.ellipsoid(g, end, (0.074, 0.055, 0.068), M(TRIM), u=10, v=4)
    hb.sweep(g, [end, end + Vector((0, -0.09, 0.006)), end + Vector((0, -0.22, 0.006))], [0.045, 0.066, 0.008], hb.HAIR, segs=7)
    merge_hair(c, g, fit)
    scalp_region(c, hem)


def braid_band(c):
    """Narrow silver band round the brow with a small gem."""
    dip = lambda a: 0.075 * math.cos(math.radians(a)) - 0.03  # noqa: E731
    c.wrap_noear(M("Iron"), 0.350, 0.392, rows=2, cols=40, t=0.026, emb=0.06, hem=dip, top=dip, dilate=1)
    c.regions[-1]["mask"] = lambda y, a: False  # a band on the hair: claims no coverage of its own
    c.regions.pop()
    h = vc.Surface(c.geo).ray((0.0, 0.416, -4.0), (0, 0, 1))
    if h:
        ov.pad(c.geo, h[0], Vector((0, 0, -1)), 0.040, 0.034, 0.024, 0.03, GEM, segs=8)


def hood_hair(c, fit):
    """What a hood leaves visible: combed front hair with a parting and a loose lock at each temple."""
    g, hem = ob.Geo(), fit["hem"]
    hp.cap(g, hem, th=0.046, rows=7, segs=30, part=0, groove=0.18, top=0.012)
    hp.strands(g, hem, 5, 0.066, 0.036, tail=0.0, span=(14, 80))
    hp.strands(g, hem, 5, 0.066, 0.036, tail=0.0, span=(280, 346))
    for s in (1, -1):
        for k, (p0, p1, y1, r) in enumerate(((46, 60, -0.34, 0.040), (56, 68, -0.20, 0.034))):
            pts = []
            for j in range(7):
                t = j / 6
                y = 0.29 + (y1 - 0.29) * t
                q = hp.skull_pt(max(y, -0.06), (p0 + (p1 - p0) * t) * s, 0.030 + 0.010 * math.sin(5 * t + k))
                pts.append(Vector((q.x, y, q.z)))
            hb.sweep(g, pts, [r * f for f in (0.4, 0.9, 1.05, 1.05, 0.95, 0.65, 0.12)], (hb.HAIR, HAIR_DARK)[k], segs=6)
    merge_hair(c, g, fit)
    scalp_region(c, hem)


ARCH = [(0.74, -1.0), (0.90, -0.62), (0.985, -0.25), (1.0, 0.10), (0.965, 0.42), (0.83, 0.72), (0.58, 0.91), (0.28, 0.985), (0.0, 1.0)]


def elf_hood(c, fit):
    """Deep hood: arches from the brow to a drooping point behind, wide enough for the ears, on a neck piece that lies over the collar."""
    A, B, low, mid = M(SECOND), M(TRIM), fit["hoodLow"], 0.12
    arch = ARCH[:-1] + [(-x, y) for x, y in reversed(ARCH)]
    arch = [(-x, y) for x, y in arch]
    rows = vc.spline([Vector((w, h, z)) for z, w, h in fit["hoodSections"]], per=2)
    rows = rows[:-2] + rows[-1:]
    O, I = [], []
    n = len(rows)
    for i, p in enumerate(rows):
        w, h, z = p.x, p.y, p.z
        o, q = [], []
        for x, y in arch:
            yy = mid + y * ((h - mid) if y > 0 else (mid - low))
            tuck = vc.smoothstep(0.0, -0.9, y) * vc.smoothstep(0.10, 0.80, z)  # the nape is drawn in towards the neck
            fold = 0.014 * math.sin(9 * y + 5 * x) * vc.smoothstep(-0.44, 0.1, z)
            for out, d in ((o, 0.0), (q, 0.036)):
                r = 0.0 if i == n - 1 else max(0.010, w - d + fold * min(1.0, w / 0.4))  # the last arch closes in one seam
                lean = 0.15 * vc.smoothstep(0.55, -0.7, y) * vc.smoothstep(0.15, -0.44, z)  # the opening slants back towards the chin
                out.append(Vector((x * r, yy - (d if y > 0.5 else 0.0), (z + lean - 2.4 * d * (i == n - 1)) * (1 - 0.34 * tuck))))
        O.append(o)
        I.append(q)
    start = len(c.geo.faces)
    vc.grid_solid(c.geo, A, O, I)
    c.geo.mats[start:start + len(arch) - 1] = [B] * (len(arch) - 1)
    y0, y1, wide, deep = fit["hoodCowl"]
    ell = lambda y, a, r: ((abs(math.sin(math.radians(a))) / wide) ** 2.2 + (abs(math.cos(math.radians(a))) / deep) ** 2.2) ** (-1 / 2.2) * (  # noqa: E731
        1.0 - 0.10 * vc.smoothstep(y0, y1, y))
    c.wrap(A, y0, y1, rows=3, cols=22, t=0.030, emb=0.035, shape=ell, hem=lambda a: -0.09 * E._tip(a, 0, 50), check=False)
    c.regions.append({"y0": -0.05, "y1": 0.45, "arc": [80, 280], "cx": 0.0, "cz": 0.0, "capTop": False, "capBottom": False, "mask": None})


# --------------------------------------------------------------------------- slots
SETS = {
    "leaf": ["elf_gorget", "elf_cuirass", "elf_pauldrons", "elf_bracers", "elf_skirt", "elf_tassets", "elf_belt"],
    "ranger": ["ranger_jerkin", "ranger_strap", "ranger_cowl", "ranger_quiver", "ranger_shoulders", "ranger_guards", "ranger_tails", "ranger_belt"],
    "mage": ["mage_robe", "mage_collar", "mage_shoulders", "mage_sleeves", "mage_skirt", "mage_sash"],
    "guard": ["guard_coat", "guard_clasps", "guard_collar", "guard_cloak", "guard_shoulders", "guard_bracers", "guard_tabard", "guard_belt"],
}
DESCRIPTIONS = {
    "leaf": "silver leaf armour with two-leaf pauldrons, green skirt and hip plates",
    "ranger": "laced leather jerkin, cloth cowl, leaf-cut shoulder caps, quiver on a chest strap, split tunic tails",
    "mage": "ankle-long robe with crossed lapels, high collar, bell sleeves and a broad sash with hanging ends",
    "guard": "cloth coat with a silver half breastplate, feathered shoulders, long tabard and cloak",
}
SHOULDERS = ["elf_pauldrons", "ranger_shoulders", "mage_shoulders", "guard_shoulders"]
TORSO_SLOT = {"slot": "torso", "group": "torso", "sets": SETS, "options": list(SETS), "descriptions": DESCRIPTIONS, "kitStyles": SHOULDERS,
              "bulkCap": {"UpperArm": 0.36}}
HEAD_WORDS = {"circlet": "long loose hair with a gold circlet", "hood": "deep hood over combed front hair, ears covered",
              "tied": "hair tied back into a tail with a gold ring", "braids": "thick plait down the back, slim temple plaits, silver band"}


def head_slot(row):
    """The coupled head slot; "circlet" is the row's own long hair (hero_elf.elf_hair / hero_elf_f.elf_hair_f) with the circlet."""
    own = row["hair"][0]
    sets = {"circlet": [own, "elf_circlet"], "hood": ["elf_hood_hair", "elf_hood"], "tied": ["elf_tied_hair"], "braids": ["elf_braids", "elf_braid_band"]}
    return {"slot": "head", "group": "head", "sets": sets, "options": list(sets), "descriptions": {**HEAD_WORDS, **row["kit"].get("headWords", {})},
            "kitStyles": [own, "elf_hood_hair", "elf_hood", "elf_tied_hair", "elf_braids"], "bulkCap": {"Head": 1.0}}


HOOD_HAIR_VISIBLE = 0.08  # smallest visible share of the hair under the hood (kit default 0.25): only its front is meant to be seen
NEW_HEADS = {"elf_hood_hair", "elf_hood", "elf_tied_hair", "elf_braids", "elf_braid_band"}


def register(helpers, row):
    """helpers: shared builders of heroes.py; row: the elf row (hero_elf.ROW_M, hero_elf_f.ROW_F) with its garment fit and kit."""
    global H
    H = hoo.H = helpers
    fit = {**row["fit"], **row["kit"]["fit"]}
    hoo.BODY_ROW = fit["row"]
    cc.PALETTE.update(PALETTE)
    for name, (skin, dark) in TONES.items():
        ov.TONES[name] = (skin, dark)
        cc.PALETTE[f"OrcV_Skin_{name}"] = (skin, 0.0, 0.58)
        cc.PALETTE[f"OrcV_SkinDark_{name}"] = (dark, 0.0, 0.62)

    def S(name, cat, kind, desc, gen, slot, fn, attach=None):
        ov.part(ov.style(name, cat, kind, desc), gen, slot, fn, attach)

    def F(fn):
        return partial(fn, fit=fit)

    S("ranger_jerkin", "clothes", "shell", "laced leather jerkin", "UpperTorso", "cloth", F(ranger_jerkin))
    S("ranger_strap", "clothes", "accessory", "quiver strap with a leaf buckle", "UpperTorso", "armour", F(ranger_strap))
    S("ranger_cowl", "clothes", "shell", "cloth cowl with a short drape on the back", "UpperTorso", "cape", F(ranger_cowl), "NeckAttachment")
    S("ranger_quiver", "clothes", "accessory", "quiver with three arrows", "UpperTorso", "back", F(ranger_quiver), "BodyBackAttachment")
    S("ranger_shoulders", "clothes", "shell", "short sleeves under leaf-cut leather caps", "UpperArm", "armour", F(ranger_shoulder))
    S("ranger_guards", "clothes", "shell", "long laced forearm guards", "LowerArm", "armour", ranger_guard)
    S("ranger_tails", "clothes", "shell", "split pointed tunic tails", "LowerTorso", "cloth", F(ranger_tails))
    S("ranger_belt", "clothes", "shell", "belt with round buckle and pouches", "LowerTorso", "belt", F(ranger_belt))
    S("mage_robe", "clothes", "shell", "robe bodice with crossed lapels", "UpperTorso", "cloth", F(mage_robe))
    S("mage_collar", "clothes", "shell", "high cloth collar", "UpperTorso", "cape", lambda c: collar(c, fit, "robeCollar", M(SECOND), M(TRIM)), "NeckAttachment")
    S("mage_shoulders", "clothes", "shell", "full cloth shoulders with sleeves", "UpperArm", "armour", F(mage_shoulder))
    S("mage_sleeves", "clothes", "shell", "bell sleeves", "LowerArm", "armour", mage_sleeve)
    S("mage_skirt", "clothes", "shell", "ankle-long robe skirt in two panels", "LowerTorso", "cloth", F(mage_skirt))
    S("mage_sash", "clothes", "shell", "broad sash with a gem clasp and hanging ends", "LowerTorso", "belt", F(mage_sash))
    S("guard_coat", "armour", "shell", "cloth coat with a silver half breastplate", "UpperTorso", "cloth", F(guard_coat))
    S("guard_clasps", "clothes", "accessory", "cloak ends over the shoulders with two brooches", "UpperTorso", "armour", F(guard_clasps))
    S("guard_collar", "clothes", "shell", "small cloth collar", "UpperTorso", "cape", F(guard_collar), "NeckAttachment")
    S("guard_cloak", "clothes", "accessory", "long cloak", "UpperTorso", "back", F(guard_cloak), "BodyBackAttachment")
    S("guard_shoulders", "armour", "shell", "feathered silver shoulder pieces", "UpperArm", "armour", F(guard_shoulder))
    S("guard_bracers", "armour", "shell", "cloth-lined forearm plates", "LowerArm", "armour", guard_bracer)
    S("guard_tabard", "clothes", "shell", "long tabard over a short coat skirt", "LowerTorso", "cloth", F(guard_tabard))
    S("guard_belt", "armour", "shell", "belt of silver plates", "LowerTorso", "belt", F(guard_belt))
    S("elf_hood_hair", "hair", "accessory", "combed front hair under a hood", "Head", "hair", F(hood_hair), "HairAttachment")
    S("elf_hood", "clothes", "shell", "deep cloth hood with a neck piece", "Head", "headgear", F(elf_hood), "HatAttachment")
    S("elf_tied_hair", "hair", "accessory", "hair tied back into a tail", "Head", "hair", F(tied_hair), "HairAttachment")
    S("elf_braids", "hair", "accessory", "back plait and two temple plaits", "Head", "hair", F(braided_hair), "HairAttachment")
    S("elf_braid_band", "armour", "accessory", "narrow silver brow band", "Head", "headgear", braid_band, "HatAttachment")
    ov.FIT_SKIP.update(("ranger_cowl", "mage_collar", "guard_collar", *SHOULDERS, *NEW_HEADS))  # own shapes with built-in clearance
    E.INNER_HAIR.add(("elf_hood", "elf_hood_hair"))
    floor = ov.vis_min
    ov.vis_min = lambda m: HOOD_HAIR_VISIBLE if m.style == "elf_hood_hair" else floor(m)
    lower = ov.lower_ok
    ov.lower_ok = lambda low, g: lower(low, g) and not (low.kind != "body" and low.style in NEW_HEADS and g.part != "Head")  # hair and hood hang OVER the chest pieces


# --------------------------------------------------------------------------- measured overlaps of the male (cap = largest value measured)
_RIGID = "rigid pieces without joint relief or cloth simulation"
_WAIST = "the waist of the skirt or sash lies over or under the lower edge of the chest piece"
_ARMHOLE = "the shoulder piece overlaps the chest piece, collar or cloak edge at the arm hole by design"
_ELBOW = f"bent elbow: the forearm sleeve swings into the upper sleeve ({_RIGID})"
_SHIN = f"KNOWN LIMITATION: long rigid cloth in front of the legs; bent hip and knee move shin plate and boot through it ({_RIGID})"
_HOOD = "the neck piece of the hood is worn over the collar and the top of the chest piece and embeds in them"
_RAISED = "raised arm (bent pose): the shoulder piece moves into the side of the hood"
_WORN = "band, circlet or hood worn on the hair and seated in it"
CROSS_OK = {
    ("guard_coat", "guard_tabard"): (104, _WAIST),
    ("mage_robe", "mage_sash"): (336, _WAIST),
    ("mage_robe", "mage_skirt"): (70, _WAIST),
    ("ranger_jerkin", "ranger_tails"): (116, _WAIST),
}
KIT_PAIR_OK = {
    ("elf_boots", "guard_tabard", "cross"): (66, _SHIN),
    ("elf_boots", "mage_sash", "cross"): (36, _SHIN),
    ("elf_boots", "mage_skirt", "cross"): (150, _SHIN),
    ("elf_braid_band", "elf_braids", "same"): (625, _WORN),
    ("elf_circlet", "elf_hair", "same"): (456, _WORN),
    ("elf_cuirass", "elf_hood", "cross"): (28, _HOOD),
    ("elf_gorget", "elf_hood", "cross"): (704, _HOOD),
    ("elf_greaves", "mage_skirt", "cross"): (66, _SHIN),
    ("elf_hood", "elf_hood_hair", "same"): (4, _WORN),
    ("elf_hood", "elf_pauldrons", "cross"): (58, _RAISED),
    ("elf_hood", "guard_clasps", "cross"): (124, _HOOD),
    ("elf_hood", "guard_coat", "cross"): (24, _HOOD),
    ("elf_hood", "guard_collar", "cross"): (622, _HOOD),
    ("elf_hood", "guard_shoulders", "cross"): (74, _RAISED),
    ("elf_hood", "mage_collar", "cross"): (535, _HOOD),
    ("elf_hood", "mage_robe", "cross"): (10, _HOOD),
    ("elf_hood", "mage_shoulders", "cross"): (52, _RAISED),
    ("elf_hood", "ranger_cowl", "cross"): (581, _HOOD),
    ("elf_hood", "ranger_shoulders", "cross"): (52, _RAISED),
    ("guard_clasps", "guard_shoulders", "cross"): (184, _ARMHOLE),
    ("guard_cloak", "guard_shoulders", "cross"): (28, _ARMHOLE),
    ("guard_coat", "guard_shoulders", "cross"): (258, _ARMHOLE),
    ("guard_collar", "guard_shoulders", "cross"): (236, _ARMHOLE),
    ("mage_collar", "mage_shoulders", "cross"): (156, _ARMHOLE),
    ("mage_robe", "mage_shoulders", "cross"): (170, _ARMHOLE),
    ("mage_shoulders", "mage_sleeves", "cross"): (95, _ELBOW),
    ("ranger_cowl", "ranger_shoulders", "cross"): (210, _ARMHOLE),
    ("ranger_jerkin", "ranger_shoulders", "cross"): (150, _ARMHOLE),
    ("ranger_quiver", "ranger_shoulders", "cross"): (24, _ARMHOLE),
}

# --------------------------------------------------------------------------- presets (plain data)
_BASE = {"OrcV_Iron": "ElfH_Silver", "OrcV_IronDark": "ElfH_Gold", "OrcV_Gold": "ElfH_Gold", "OrcV_Leather": "ElfH_Leather",
         "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_Cloth_Rag": "OrcV_LeatherTan", "OrcV_Fur_Dark": "OrcV_Fur_Tawny", "Orc_Body_Eye": "ElfH_EyeWhite"}
PALETTES = {  # base material -> material; main cloth, second cloth, shirt and hose, then what differs from _BASE
    "dawn": {"OrcV_Cloth_Red": "ElfH_Ivory", "OrcV_Cloth_Green": "ElfH_Rust", "OrcV_Cloth_Dark": "ElfH_Bark", "OrcV_Iron": "ElfH_Bronze", GEM: "ElfH_Ruby"},
    "frost": {"OrcV_Cloth_Red": "ElfH_Midnight", "OrcV_Cloth_Green": "ElfH_Sky", "OrcV_Cloth_Dark": "ElfH_Night", "OrcV_Gold": "ElfH_Silver",
              "OrcV_IronDark": "ElfH_Silver", "OrcV_Iron": "ElfH_DarkSteel", "OrcV_Leather": "ElfH_LeatherGrey", GEM: "ElfH_Blue"},
    "forest": {"OrcV_Cloth_Red": "ElfH_Moss", "OrcV_Cloth_Green": "ElfH_Pine", "OrcV_Cloth_Dark": "ElfH_Under", "OrcV_Gold": "ElfH_Bronze"},
    "autumn": {"OrcV_Cloth_Red": "ElfH_Rust", "OrcV_Cloth_Green": "ElfH_Ochre", "OrcV_Cloth_Dark": "ElfH_Pine", "OrcV_Leather": "ElfH_LeatherGrey",
               "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_Gold": "ElfH_Bronze"},
    "stars": {"OrcV_Cloth_Red": "ElfH_Midnight", "OrcV_Cloth_Green": "ElfH_Plum", "OrcV_Cloth_Dark": "ElfH_Night", "OrcV_Gold": "ElfH_Silver", GEM: "ElfH_Violet"},
    "sun": {"OrcV_Cloth_Red": "ElfH_Ivory", "OrcV_Cloth_Green": "ElfH_Ochre", "OrcV_Cloth_Dark": "ElfH_Slate"},
    "swan": {"OrcV_Cloth_Red": "ElfH_Ivory", "OrcV_Cloth_Green": "ElfH_Teal", "OrcV_Cloth_Dark": "ElfH_Slate", "OrcV_IronDark": "ElfH_DarkSteel", GEM: "ElfH_Blue"},
    "wine": {"OrcV_Cloth_Red": "ElfH_Wine", "OrcV_Cloth_Green": "ElfH_Night", "OrcV_Cloth_Dark": "ElfH_Slate", "OrcV_IronDark": "ElfH_DarkSteel", GEM: "ElfH_Ruby"},
}
_LIPS = {"elf_tan": "ElfH_LipTan", "elf_deep": "ElfH_LipDeep"}
# male rows: id, name, (weaponClass, weaponId), skin tone, palette, hair, head, torso, shins, footwear. WeaponDefs has no bow and no staff: the rangers
# and mages carry existing elf weapons
ROWS = [
    ("elf_m_dawnblade_v1", "Dawn Blade", ("sword", "SwordElfLeafBlade"), "elf_tan", "dawn", "Chestnut", "braids", "leaf", "elf_greaves", "elf_boots"),
    ("elf_m_frostwarden_v1", "Frost Warden", ("spear", "SpearElf"), "elf_pale", "frost", "Silver", "tied", "leaf", None, "elf_boots"),
    ("elf_m_pathfinder_v1", "Pathfinder", ("dagger", "DaggerElfThorn"), "elf_fair", "forest", None, "hood", "ranger", None, "elf_boots"),
    ("elf_m_foxrunner_v1", "Fox Runner", ("sword", "SwordElfShort"), "elf_deep", "autumn", "Copper", "tied", "ranger", None, "foot_wraps"),
    ("elf_m_starseer_v1", "Star Seer", ("dagger", "DaggerElf"), "elf_pale", "stars", "Black", "circlet", "mage", None, "elf_boots"),
    ("elf_m_sunscribe_v1", "Sun Scribe", ("hammer", "HammerElfOakmace"), "elf_deep", "sun", "Silver", "braids", "mage", None, "foot_wraps"),
    ("elf_m_swanguard_v1", "Swan Guard", ("sword", "SwordElfLeafBlade"), "elf_fair", "swan", None, "circlet", "guard", "elf_greaves", "elf_boots"),
    ("elf_m_duskguard_v1", "Dusk Guard", ("spear", "SpearElf"), "elf_tan", "wine", "Black", "hood", "guard", "elf_greaves", "elf_boots"),
]


KIT_M = {"fit": FIT_M, "crossOk": CROSS_OK, "pairOk": KIT_PAIR_OK, "rows": ROWS, "palettes": PALETTES, "sheets": "elf-m-variants"}


def preset_rows(row):
    out, kit = [], row["kit"]
    slots = kit["fit"]["hairMats"]
    for pid, name, (wclass, weapon), skin, pal, hair, head, torso, shins, footwear in kit["rows"]:
        colours = {**_BASE, **kit["palettes"][pal], "Orc_Body_Nail": f"OrcV_Skin_{skin}"}
        if hair:
            colours.update(zip(slots, (f"ElfH_Hair{hair}", f"ElfH_Hair{hair}Dark")))
        if skin in _LIPS:
            colours[E.LIP] = _LIPS[skin]
        out.append({"id": pid, "name": name, "role": "hero", "weaponClass": wclass, "weaponId": weapon, "twoHanded": False, "skin": skin, "recolor": colours,
                    "body": {"Head": row["headStyle"], "Hand": "hero_grip", "LeftHand": "hero_open"},
                    "picks": {"head": head, "torso": torso, "shins": shins, "footwear": footwear}})
    return out


def finish_spec(spec, row):
    spec["description"] = spec["description"].replace("hero on the 15-part R15 rig: a recipe", f"heroes ({row['presetId']} plus eight kit presets) on the 15-part R15 rig: a preset is a recipe")
    spec["generator"] = spec["generator"].replace(f"(+ {row['files']}", f"(+ {row['files']}, hero_elf_kit.py" + ("" if "hero_elf_f.py" in row["files"] else ", hero_elf_f.py (plait builder)"), 1)
    spec["qa"]["relaxedVisibility"] = [{"style": "elf_hood_hair", "part": "Head", "minVisibleFraction": HOOD_HAIR_VISIBLE, "kitDefault": 0.25,
                                        "reason": "the hood hides the back and the sides of this hair by design"}]
    spec["qa"]["namedExemptions"].append({
        "garment": "elf_hood", "lower": "elf_hood_hair", "rule": spec["qa"]["namedExemptions"][0]["rule"],
        "reason": "hidden inner side of the hair cap: the probe starts inside the skull and meets the inside of the loose hood. The outer side of the hair is still checked"})
    spec["qa"]["notChecked"] += [
        "bent hip and knee inside the long robe, tabard, tunic tails and cloak: thighs and shins (body) pass through the rigid cloth; only the "
        "overlap with shin plates and boots is counted (kitQa.pairs)",
        "tails, plaits and the hood against a turned or tilted head: the bent pose does not move the neck",
        "every head with every outfit is checked for shell overlap (kitQa.pairs) and body pokes stand on the default outfit or a preset; the other full combinations are not built",
        "hood and new hair styles skip the displacement fit and are not treated as a layer below the collars; their overlap with collars is counted instead"]


def extend(race, row):
    """Turn the single-preset race row of hero_elf.race_row into the kit: coupled head and torso slots, eight presets, contact sheets."""
    base, finish, kit = race["register"], race["finishSpec"], row["kit"]
    race.update({
        "register": lambda helpers: (base(), register(helpers, row)),
        "slots": [head_slot(row), TORSO_SLOT, *[s for s in race["slots"] if s["slot"] in ("shins", "footwear")]],
        "skinZoneStyle": tuple(SHOULDERS), "presets": race["presets"] + preset_rows(row),
        "crossOk": {**{k: v for k, v in race["crossOk"].items() if not set(k) & set(SHOULDERS)}, **kit["crossOk"]},
        "kitPairOk": {**race["kitPairOk"], **{(*k, "cross"): v for k, v in race["crossOk"].items() if set(k) & set(SHOULDERS)}, **kit["pairOk"]},
        "finishSpec": lambda spec: (finish(spec), finish_spec(spec, row)),
        "renderSheets": partial(hok.render_sheets, prefix=kit["sheets"], zoom=1.03, face_rows=0.62)})
    return race
