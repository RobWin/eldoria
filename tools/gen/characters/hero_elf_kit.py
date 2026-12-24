"""ELF hero kit data and parts for heroes.py --race elf_m: coupled torso outfits, coupled heads and the named presets.

Loaded by hero_elf.race_row for both elf rows. The builders read every body-specific number from the fit table they are handed (FIT_M below, on
top of hero_elf.FIT_M); what else differs is in the row's "kit" entry (KIT_M below, hero_elf_f.KIT_F): fit, presets, measured caps, sheet prefix.
Outfit 1 (leaf) is the leaf armour of hero_elf_m_v1, built in hero_elf.py and unchanged; no kit preset wears it. The other four are woodland clothes made
of one building block, leaf(): no plate, tabard or robe. Original designs for this project:
  leafweave    five rows of overlapping leaves round the chest, leaf shoulders, two rows of unequal hanging leaves
  strider      soft leather jerkin closed on the slant, one great leaf on the LEFT shoulder only, leaf-edged half cloak, quiver, uneven tails
  moonweave    short woven tunic with a petal cape, leaf-pointed sleeves, long leaf tails beside and behind the legs only (mage)
  barkwarden   breast and shoulders of ridged bark grown over by leaves, belt of twisted vines, long cloak of leaves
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
    "ElfH_Fern": ((84, 106, 52), 0.0, 0.8), "ElfH_Lichen": ((118, 134, 110), 0.0, 0.85), "ElfH_Birch": ((178, 178, 160), 0.0, 0.8),
    "ElfH_Russet": ((142, 70, 36), 0.0, 0.8), "ElfH_Straw": ((162, 136, 88), 0.0, 0.8), "ElfH_Dusk": ((62, 84, 104), 0.0, 0.8),
    "ElfH_Bramble": ((84, 46, 50), 0.0, 0.8), "ElfH_Chestnut": ((104, 62, 40), 0.0, 0.75), "ElfH_PaleBark": ((150, 136, 116), 0.0, 0.85),
    "ElfH_Amber": ((158, 112, 48), 0.0, 0.8), "ElfH_BarkGrey": ((114, 100, 82), 0.0, 0.85), "ElfH_LeafGold": ((186, 158, 82), 0.2, 0.55),
}
TONES = {"elf_pale": ((232, 200, 180), (200, 160, 142)), "elf_tan": ((196, 142, 104), (158, 106, 76)),
         "elf_deep": ((126, 84, 62), (94, 60, 44))}

FIT_M = {  # what the kit adds to hero_elf.FIT_M; every number is part-local, before the body scale of the row
    "row": "elf_m",
    "top": (0.62, 0.17),  # upper edge of a chest garment, drop at the sides
    "cowl": {"gorgetDeep": {1: E.FIT_M["gorgetDeep"][1], -1: [(0.55, 0.498), (0.64, 0.460), (0.735, 0.385), (0.88, 0.315)]},
             "gorget": (0.66, 0.90, 0.12, 0.25)},
    "robeCollar": {"gorget": (0.645, 0.935, 0.12, -0.06)},
    "leafCollar": {"gorget": (0.68, 0.895, 0.10, 0.06)}, "wardenCollar": {"gorget": (0.67, 0.900, 0.06, 0.04)},
    "leafHalf": 0.205, "shoulderLeaf": 0.130,  # half width of the chest and of the shoulder leaves
    "tails": [(-1.30, 0.75, 0.52, 0.56), (-0.95, 0.70, 0.49, 0.52), (-0.42, 0.68, 0.45, 0.46)],
    "robe": [(-3.00, 0.90, 0.74, 0.70), (-2.20, 0.82, 0.60, 0.62), (-1.30, 0.745, 0.52, 0.55), (-0.95, 0.70, 0.49, 0.51), (-0.42, 0.67, 0.45, 0.46)],
    "cloak": [(-3.10, 0.74, 0.90), (-1.90, 0.68, 0.76), (-0.90, 0.62, 0.62), (0.10, 0.57, 0.535), (0.62, 0.52, 0.50)],  # height, half width, depth
    "brooch": (0.40, 0.55),
    "quiver": ((0.40, -0.66, 0.59), (0.585, 0.56, 0.62), 0.125),  # lower and upper end, radius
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


def lacing(c, mat, rows, half, ray=vc.front_rays, w=0.036):
    surf = vc.Surface(c.geo)
    for y0, y1 in zip(rows, rows[1:]):
        for s in (-1, 1):
            vc.strip(c.geo, surf, mat, ray([(-half * s, y0), (half * s, y1)], 4), width=w, height=0.026, emb=0.03)


# --------------------------------------------------------------------------- leaves: the building block of the three woodland outfits
LEAF = ((0.0, 0.50), (0.22, 0.92), (0.50, 1.0), (0.78, 0.66), (1.0, 0.05))  # way from root to tip, share of the half width
LONG_LEAF = ((0.0, 0.62), (0.12, 0.80), (0.26, 0.94), (0.42, 1.0), (0.58, 0.95), (0.74, 0.76), (0.88, 0.46), (1.0, 0.05))


def leaf(g, at, half, mat, vein, prof=LEAF, h=0.040, cup=0.9):
    """One pointed leaf as a closed solid with a raised middle vein. at(s): (point, outward normal) of the vein, s = 0 at the root, 1 at the tip;
    half: half width in studs; cup: how strongly the edges bend back (1 / (2 * radius) of what the leaf lies on). 10 triangles per section."""
    verts, faces, mats, n = [], [], [], len(prof)
    for s, f in prof:
        p, nr = at(s)
        t = (at(min(1.0, s + 0.03))[0] - at(max(0.0, s - 0.03))[0]).normalized()
        side = nr.cross(t).normalized()
        nr = t.cross(side).normalized()
        w, hh = half * f, h * (0.40 + 0.60 * f)
        v = 0.10 * w + 0.005
        drop = nr * (cup * w * w)
        verts += [p - side * w - drop, p - side * v + nr * hh, p + side * v + nr * hh, p + side * w - drop, p - nr * (0.55 * hh + 0.4 * cup * w * w)]
    for k in range(n - 1):
        a, b = 5 * k, 5 * k + 5
        for j in range(5):
            q = (j + 1) % 5
            faces.append([a + j, a + q, b + q, b + j])
            mats.append(vein if j == 1 else mat)
    e = 5 * (n - 1)
    faces += [[4, 3, 2], [4, 2, 1], [4, 1, 0], [e + 4, e + 2, e + 3], [e + 4, e + 1, e + 2], [e + 4, e, e + 1]]
    mats += [mat] * 6
    g.add(verts, faces, mats)


def slender(n):
    """LONG_LEAF in n even sections, for leaves of more than 1.2 studs (no needle-thin faces along the vein)."""
    return tuple((k / n, hp.interp(list(LONG_LEAF), k / n)) for k in range(n + 1))


def worn_radius(c, shape=None, floor=0.30):
    """Radius function of what a part wears (optionally reshaped), without gaps."""
    memo = {}

    def radius(y, a):
        k = (round(y, 3), round(a, 1))
        if k not in memo:
            r = c.surf.radius(y, a) or floor
            memo[k] = shape(y, a, r) if shape else r
        return memo[k]
    return radius


def own_radius(c):
    """Radius function of the garment as built so far: for leaves that lie on the piece itself."""
    surf, base = vc.Surface(c.geo), worn_radius(c)
    return lambda y, a: surf.radius(y, a) or base(y, a)


def on_round(R, y0, a0, y1, a1, l0, l1, cx=0.0):
    """Path of a leaf on a round surface: from height y0, azimuth a0 to y1, a1, standing off by l0 at the root and l1 at the tip."""
    def at(s):
        y, a = y0 + (y1 - y0) * s, a0 + (a1 - a0) * s
        slope = max(-0.8, min(0.8, (R(y + 0.08, a) - R(y - 0.08, a)) / 0.16))
        nr = (hoo.radial(a) - Vector((0, slope, 0))).normalized()
        return vc.pol(y, a, R(y, a), cx) + nr * (l0 + (l1 - l0) * s), nr
    return at


def leaf_ring(g, R, y0, y1, angles, half, mats, l0=0.004, l1=0.055, prof=LEAF, cx=0.0, lean=0.0, uneven=0.0, cup=0.9, h=0.040):
    """A row of leaves side by side; mats: (leaf, vein) or a list of them taken in turn; lean: degrees the tips swing away from the front;
    uneven: every second tip is that much shorter."""
    mats = mats if isinstance(mats, list) else [mats]
    for k, a in enumerate(angles):
        side = 1 if ov.adiff(a, 0) > 1 else -1 if ov.adiff(a, 0) < -1 else 0
        leaf(g, on_round(R, y0, a, y1 + uneven * (k % 2), a + lean * side, l0, l1 + 0.012 * (k % 2), cx), half, *mats[k % len(mats)], prof=prof, cup=cup, h=h)


def around(n, phase=0.0, skip=None):
    return [a for a in (360.0 * (k + phase) / n for k in range(n)) if not (skip and skip(ov.adiff(a, 0)))]


def teeth(n, depth, phase=0.0):
    """Leaf-cut edge: n pointed tips round the piece."""
    return lambda a: -depth * abs(((a / 360.0 * n + phase) % 1.0) * 2 - 1) ** 0.8


def leaf_collar(c, fit, key, cloth, trim, tips, depth, t=0.084):
    """Close cloth collar whose lower edge is cut into leaf tips (own smooth shape, clear of long hair)."""
    y0, y1, front, back = fit[key]["gorget"]
    wide, deep = fit["gorgetWide"], fit[key].get("gorgetDeep", fit["gorgetDeep"])

    def shape(y, a, r):
        si, co = math.sin(math.radians(a)), math.cos(math.radians(a))
        return 1 / math.sqrt((si / hp.interp(wide, y)) ** 2 + (co / hp.interp(deep[1 if co >= 0 else -1], y)) ** 2)

    cut = teeth(tips, depth)
    hem = lambda a: -front * E._tip(a, 0, 60) - back * E._tip(a, 180, 60) + cut(a)  # noqa: E731
    reg = c.wrap(cloth, y0, y1, hem=hem, rows=4, cols=2 * tips, t=t, emb=0.07, dilate=1, shape=shape)
    reg["mask"] = lambda y, a: y >= y0 + hem(a) and abs(math.cos(math.radians(a))) > 0.55  # the sides belong to the shoulder pieces
    c.wrap(trim, y1 - 0.028, y1 + 0.018, rows=2, cols=2 * tips, t=t + 0.018, emb=0.06, dilate=1, shape=shape, check=False)
    return worn_radius(c, shape)


SLIM = -0.040  # the woodland shoulders are this much slimmer than the pauldrons of the leaf armour


def dome(fit, extra=SLIM):
    """Radius function of the shoulder dome (see shoulder)."""
    _crown, dome_h, dome_y = fit["pauldronTop"]

    def radius(y, _a):
        up = max(0.0, (y - dome_y) / dome_h)
        return (fit["pauldron"][1] + extra) * math.sqrt(max(0.05, 1 - up * up)) + 0.05 * vc.smoothstep(dome_y, 0.0, y) + 0.045
    return radius


def clasp(c, y, a, mats, off=0.045, size=1.0, gem=True):
    """Three small leaves round a gem."""
    g = vc.Geo()
    for th in (0, 118, -118):
        d = Vector((math.sin(math.radians(th)), -math.cos(math.radians(th)), 0))
        leaf(g, lambda s, d=d: (d * (0.02 + 0.15 * s) * size + Vector((0, 0, -0.012 * s)), Vector((0, 0, -1))), 0.052 * size, *mats, h=0.030, cup=0.0)
    if gem:
        ellipsoid(g, (0, 0, -0.022), (0.040 * size, 0.040 * size, 0.030), GEM, u=8, v=4)
    mount(c, g, y, a, off)


def belt(c, mat, trim, half=0.090, cols=24):
    """Slim cord belt with a braided edge; follows what is worn below, so there is no ledge."""
    thick = lambda y, a: 0.044 - 0.024 * sin2(a)  # noqa: E731
    c.wrap(mat, -half, half, rows=3, cols=cols, emb=0.05, dilate=0, t_fn=thick)
    wave = lambda a: 0.022 * math.cos(math.radians(a * cols / 4))  # noqa: E731
    c.wrap(trim, -0.018, 0.018, rows=2, cols=3 * cols // 2, emb=0.01, dilate=0, check=False, hem=wave, top=wave, t_fn=lambda y, a: thick(y, a) + 0.014)


def short_skirt(c, fit, mat, low, cut, rows=6, cols=24):
    """Short closed skirt with a leaf-cut hem below the hanging leaves: covers the hips, ends above mid thigh."""
    sh = hull(fit["tails"], 0.0)
    H.curved_wrap(c, mat, low, 0.17, rows=rows, cols=cols, t=0.048, emb=0.04, hem=cut, shape=sh)
    return worn_radius(c, lambda y, a, r: sh(y, a, r) + 0.014)


def cloak_sheet(c, fit, mat, edge, leaves, low, u0=-1.0, u1=1.0, cols=12, rows=8, tiers=(), half=0.13, top=None):
    """Rigid cloak on the back with a leaf-cut lower edge and rows of leaves on it. low(u): lower edge at u = -1..1 across; tiers: (height above
    the lower edge at the root, length, number across). Close to the back where long hair lies on it, wider below."""
    table = fit["cloak"]
    y1 = top or table[-1][0]

    def point(u, y):
        w, z = (hp.interp([(k[0], k[n]) for k in table], y) for n in (1, 2))
        f = vc.smoothstep(0.0, -1.6, y)
        return Vector((w * u, y, z - 0.13 * u ** 4 * (1 - 0.4 * f) + 0.030 * f * math.cos(4 * math.pi * u)))

    O, I = [], []
    for i in range(rows):
        o, n = [], []
        for j in range(cols + 1):
            u = u0 + (u1 - u0) * j / cols
            y0 = low(u) - (0.20 if j % 2 else 0.0)
            p = point(u, y0 + (y1 - y0) * i / (rows - 1))
            o.append(p + Vector((0, 0, 0.018)))
            n.append(p - Vector((0, 0, 0.022)))
        O.append(o)
        I.append(n)
    start = len(c.geo.faces)
    vc.grid_solid(c.geo, mat, O, I)
    c.geo.mats[start:start + cols] = [edge] * cols
    for k, (up, length, n) in enumerate(tiers):
        for j in range(n):
            u = u0 + (u1 - u0) * (j + 0.5) / n
            if low(u) + up > -0.60 and u > -0.35 and u0 + u1 < 0:
                continue  # the half cloak stays flat below long hair

            def at(s, u=u, up=up, length=length):
                y = low(u) + up - length * s
                p, q = point(u, y), point(u, y + 0.05)
                nr = Vector((0.30 * u, 0, 1)) if abs(u) < 0.7 else Vector((0.55 * u, 0, 1))
                d = (q - p).normalized()
                nr = (nr - d * nr.dot(d)).normalized()
                return p + nr * (0.022 + 0.045 * s), nr
            leaf(c.geo, at, half, *leaves[(j + k) % len(leaves)], cup=0.5)


def shoulder_strap(c, mat, x, y, s):
    """Cloth of a cloak over one shoulder, from the chest to the back."""
    c.strip(mat, vc.front_rays([(x * s, y - 0.12), (x * s * 1.10, y + 0.06)], 4) + vc.down_rays([(x * s * 1.16, -0.18), (x * s * 1.18, 0.20)], 5)
            + back_rays([(x * s * 1.14, y + 0.06), (x * s * 1.08, y - 0.16)], 4), width=0.20, height=0.050, emb=0.05)


# --------------------------------------------------------------------------- outfit 2: leafweave
def leafweave_tunic(c, fit):
    edge, side = fit["top"]
    H.curved_wrap(c, M(SHIRT), -0.87, edge, rows=8, cols=24, t=0.045, emb=0.05, top=lambda a: -side * sin2(a))


def leafweave_leaves(c, fit):
    """Five rows of overlapping leaves round the chest, light and dark in turn, like the scales of a cone."""
    R, V = worn_radius(c), M(TRIM)
    A, B = (M(MAIN), V), (M(SECOND), V)
    arm = lambda a: 66 < abs(a) < 114  # noqa: E731  the arms hang there
    w = fit["leafHalf"]
    for k, (y0, y1, mats) in enumerate(((-0.46, -0.78, B), (-0.22, -0.57, A), (0.02, -0.33, B), (0.27, -0.09, A), (0.52, 0.16, B))):
        ring = around(10, 0.5 * (k % 2), arm if k > 2 else None)
        back = [a for a in ring if k > 2 and abs(ov.adiff(a, 180)) < 60]  # flat where long hair lies on the back
        leaf_ring(c.geo, R, y0, y1, [a for a in ring if a not in back], w * (0.86 if k < 2 else 0.94), mats, l0=0.006, l1=0.060)
        leaf_ring(c.geo, R, y0, y1, back, w * 0.94, mats, l0=0.0, l1=0.012, h=0.024)


def leafweave_collar(c, fit):
    R = leaf_collar(c, fit, "leafCollar", M(MAIN), M(TRIM), 12, 0.07)
    for s in (-1, 1):  # two long leaves meet in front
        leaf(c.geo, on_round(R, 0.80, 44 * s, 0.44, 7 * s, 0.050, 0.095), 0.088, M(MAIN), M(TRIM), cup=0.6)


def leafweave_shoulder(c, fit):
    """Shoulder of three rows of leaves falling outwards."""
    out, V, R, cx = 90.0 * c.outx, M(TRIM), dome(fit), -0.075 * c.outx
    shoulder(c, fit, ((M(MAIN), None, 0.16, fit["pauldronTop"][0], SLIM, lambda d: 0.0, True),), cols=14)
    for y0, y1, mat, spread in ((0.26, -0.14, SECOND, (-72, -36, 0, 36, 72)), (0.44, 0.08, MAIN, (-54, -18, 18, 54)), (0.645, 0.27, SECOND, (-62, 0, 62))):
        leaf_ring(c.geo, R, y0, y1, [out + d for d in spread], fit["shoulderLeaf"], (M(mat), V), l0=-0.010, l1=0.045, cx=cx, cup=1.2)


def leaf_guard(c, base, edge, mats, cols=14):
    """Soft forearm guard with a leaf that points to the elbow and one to the hand."""
    out = 90.0 * c.outx
    top = lambda a: 0.10 * E._tip(a, out, 80)  # noqa: E731
    H.curved_wrap(c, M(base), -0.49, 0.10, rows=5, cols=cols, t=0.030, emb=0.04, top=top)
    c.wrap(M(edge), -0.505, -0.455, rows=2, cols=cols, t=0.046, emb=0.05, check=False)
    R = own_radius(c)
    for a, y0, y1, w in ((out - 34, -0.34, 0.16, 0.085), (out + 34, -0.34, 0.16, 0.085), (out, -0.42, 0.24, 0.105)):
        leaf(c.geo, on_round(R, y0, a, y1, a, 0.0, 0.026), w, *mats, cup=1.6)


def leafweave_guard(c):
    leaf_guard(c, "Leather", "LeatherDark", (M(SECOND), M(TRIM)))


def leafweave_skirt(c, fit):
    """Two rows of long hanging leaves, unequal in length, over a short skirt."""
    R, V = short_skirt(c, fit, M(SHIRT), -0.42, teeth(13, 0.10), rows=5), M(TRIM)
    leaf_ring(c.geo, R, -0.10, -0.94, around(9, 0.5), 0.185, [(M(SECOND), V)], l0=0.012, l1=0.045, uneven=0.14, prof=slender(5))
    leaf_ring(c.geo, R, -0.05, -0.60, around(10, 0.0), 0.165, [(M(MAIN), V)], l0=0.030, l1=0.075, uneven=0.09)


def leafweave_belt(c, fit):
    belt(c, M("Leather"), M("LeatherDark"))
    clasp(c, 0.0, 0, (M(TRIM), M(TRIM)), off=0.055, size=1.15)


# --------------------------------------------------------------------------- outfit 3: strider
def strider_jerkin(c, fit):
    """Soft leather jerkin closed on the slant, the flap cut like a leaf edge, over a cloth shirt."""
    L, D, edge, side = M("Leather"), M("LeatherDark"), *fit["top"]
    H.curved_wrap(c, L, -0.87, edge, rows=7, cols=24, t=0.046, emb=0.046, top=lambda a: -side * sin2(a) - 0.12 * E._tip(a, 0, 34))
    surf, R = vc.Surface(c.geo), own_radius(c)
    vc.strip(c.geo, surf, D, vc.front_rays([(-0.20, 0.42), (-0.13, 0.20), (0.04, -0.20), (0.16, -0.84)], 10), width=0.055, height=0.018, emb=0.03)
    for y, x in ((0.20, -0.13), (0.00, -0.06), (-0.22, 0.05), (-0.46, 0.11), (-0.70, 0.14)):  # leaves close the flap, each on a toggle
        a = math.degrees(math.atan2(x, 0.42))
        leaf(c.geo, on_round(R, y + 0.12, a - 14, y - 0.10, a + 24, 0.010, 0.030), 0.105, M(MAIN), D, cup=0.9, h=0.036)
        ellipsoid(c.geo, tuple(vc.pol(y - 0.08, a + 20, R(y - 0.08, a + 20) + 0.050)), (0.028, 0.028, 0.024), M("LeatherTan"), u=6, v=4)
    for a in (128, 180, 232):
        vc.strip(c.geo, surf, D, vc.cyl_rays([(-0.80, a), (0.30, a)], 6), width=0.040, height=0.014, emb=0.03)


def strider_strap(c, fit):
    """Quiver strap from the right shoulder to the left hip, with a leaf buckle."""
    D = M("LeatherDark")
    H._strap(c, [(0.40, 42), (0.12, 16), (-0.30, -26), (-0.66, -70)], 14, 0.105, 0.085, 0.03, D)
    H._strap(c, fit["strapBack"], 14, 0.105, 0.028, 0.03, D)
    clasp(c, 0.08, 12, (M(TRIM), M(TRIM)), off=0.095, gem=False)


def strider_cowl(c, fit):
    leaf_collar(c, fit, "cowl", M(SECOND), M(TRIM), 12, 0.08, t=0.096)


def strider_quiver(c, fit):
    """Quiver behind the right shoulder, wrapped in two leaves, with four fletched arrows; clear of long hair."""
    D, T, W, A, B = M("LeatherDark"), M("LeatherTan"), M("Bone"), M(MAIN), M(SECOND)
    r, k = fit["quiver"][2], hbd.PROPORTIONS[fit["row"]]["bodyScale"]["UpperTorso"][1]
    a, b = (Vector((p[0], p[1] * k, p[2])) for p in fit["quiver"][:2])
    d = (b - a).normalized()
    g = vc.Geo()
    vc.tube(g, [a, a + d * 0.06, a.lerp(b, 0.28), a.lerp(b, 0.52), a.lerp(b, 0.76), b], [r * q for q in (0.55, 0.80, 0.88, 0.94, 0.97, 1.0)], D, segs=10, up=(0, 0, 1))
    for t in (0.10, 0.97):
        p = a.lerp(b, t)
        vc.tube(g, [p - d * 0.030, p + d * 0.030], [r * 1.12, r * 1.14], T, segs=10, up=(0, 0, 1))
    side = d.cross(Vector((0, 0, 1))).normalized()
    face = side.cross(d).normalized()
    face = face if face.z > 0 else -face
    for off, m, top in ((-0.75, A, 0.90), (0.75, B, 0.74)):  # leaves laid round its outer side
        nr = (face + side * off).normalized()
        leaf(g, lambda s, nr=nr, top=top: (a + (b - a) * (top - 0.72 * s) + nr * r * (1.0 - 0.05 * s), nr), r * 0.80, m, T, cup=2.6, h=0.030)
    for n, (u, v, ln) in enumerate(((-0.055, 0.02, 0.30), (0.05, 0.03, 0.38), (0.0, -0.05, 0.25), (0.0, 0.055, 0.33))):
        p = b + side * u + Vector((0, 0, v)) - d * 0.05
        q = p + d * ln
        vc.tube(g, [p, p.lerp(q, 0.5), q], [0.015] * 3, W, segs=5, up=(0, 0, 1))
        for w in (side, d.cross(side)):
            m = q - d * 0.075
            g.add([m + d * s0 * 0.075 + w * s1 * 0.042 + d.cross(w) * s2 * 0.012 for s0 in (-1, 1) for s1 in (-1, 1) for s2 in (-1, 1)],
                  [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]], A if n % 2 else B)
    for t in (0.22, 0.86):  # holders that reach into the jerkin
        p = a.lerp(b, t)
        g.add([p + Vector((x, y, z)) for x in (-0.07, 0.05) for y in (-0.045, 0.045) for z in (-0.32, -0.02)],
              [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]], D)
    final(c, fit, g)


def strider_halfcloak(c, fit):
    """Half cloak behind the left shoulder: long outside, rising towards the spine, edged with leaves."""
    V = M(TRIM)
    cloak_sheet(c, fit, M(MAIN), M(SECOND), [(M(MAIN), V), (M(SECOND), V)], lambda u: -2.25 + 1.45 * (u + 1) / 1.15, u1=0.15, cols=6, rows=12, top=0.52,
                tiers=((0.24, 0.56, 4), (0.66, 0.54, 4), (1.08, 0.54, 4)), half=0.120)


def strider_clasp(c, fit):
    """The half cloak comes over the left shoulder and is held by a leaf clasp."""
    x, y = fit["brooch"]
    shoulder_strap(c, M(MAIN), x, y, -1)
    clasp(c, y - 0.14, -math.degrees(math.atan2(x, 0.38)), (M(TRIM), M(TRIM)), off=0.075, size=1.1)


def strider_shoulder(c, fit):
    """Asymmetric: the left shoulder carries one great leaf over two others, the right one only a short leaf-cut sleeve."""
    out, L, D, V = 90.0 * c.outx, M("Leather"), M("LeatherDark"), M(TRIM)
    if c.outx > 0:
        shoulder(c, fit, ((M(SECOND), None, 0.02, 0.36, SLIM + 0.014, lambda d: -0.16 * (round(d / 22.5) % 2), False),
                         (M(MAIN), None, 0.16, fit["pauldronTop"][0], SLIM + 0.024, lambda d: -0.12 * ((round(d / 22.5) + 1) % 2), True)))
        return
    R, cx = dome(fit), -0.075 * c.outx
    shoulder(c, fit, ((M(MAIN), None, 0.12, fit["pauldronTop"][0], SLIM, lambda d: 0.0, True),), cols=14)
    for d0, d1, y0, y1, w, mat in ((-62, -58, 0.52, -0.06, 0.175, M(SECOND)), (62, 58, 0.52, -0.06, 0.175, M(SECOND)), (0, 0, 0.64, -0.24, 0.250, L)):
        big = d0 == 0
        leaf(c.geo, on_round(R, y0, out + d0, y1, out + d1, 0.0 if not big else 0.014, 0.030 if not big else 0.075, cx), w, mat, V if not big else D,
             prof=slender(7), cup=1.25, h=0.050)


def strider_guard(c):
    """Laced archer's guard with a leaf on the outside."""
    out = 90.0 * c.outx
    top = lambda a: 0.12 * E._tip(a, out, 80)  # noqa: E731
    H.curved_wrap(c, M("Leather"), -0.49, 0.14, rows=5, cols=14, t=0.034, emb=0.04, top=top)
    c.wrap(M("LeatherDark"), -0.50, -0.445, rows=2, cols=14, t=0.050, emb=0.05, check=False)
    lacing(c, M("LeatherTan"), (-0.38, -0.22, -0.06, 0.10), 20 * c.outx, lambda p, n: vc.cyl_rays([(y, a) for a, y in p], n))
    leaf(c.geo, on_round(own_radius(c), -0.42, out, 0.26, out, 0.0, 0.026), 0.110, M(SECOND), M("LeatherDark"), cup=1.6)


def strider_tails(c, fit):
    """Tunic tails like fallen leaves: long on the left, short on the right, split behind."""
    R, V, A, B = short_skirt(c, fit, M(SHIRT), -0.46, teeth(13, 0.08)), M("LeatherTan"), M(MAIN), M(SECOND)
    for a, low, w, mat, lift in ((118, -1.00, 0.20, B, 0.012), (-118, -1.28, 0.21, B, 0.012), (62, -0.72, 0.19, B, 0.012), (-66, -1.02, 0.20, B, 0.012),
                                 (152, -1.18, 0.21, A, 0.040), (-152, -1.36, 0.22, A, 0.040), (90, -0.80, 0.15, A, 0.012), (-92, -1.16, 0.16, A, 0.012),
                                 (30, -0.66, 0.185, A, 0.040), (-34, -0.94, 0.20, A, 0.040), (-4, -0.62, 0.13, B, 0.066), (180, -0.88, 0.15, B, 0.066)):
        leaf(c.geo, on_round(R, -0.04, a, low, a * 1.02, lift, lift + 0.020), w, mat, V, prof=slender(6), cup=0.8)


def strider_belt(c, fit):
    """Belt worn on the slant with a leaf clasp, a pouch and a small herb bag."""
    L, D = M("Leather"), M("LeatherDark")
    belt(c, D, M("LeatherTan"), 0.110)
    clasp(c, 0.0, 0, (M(TRIM), M(TRIM)), off=0.068, gem=False)
    for a, w in ((40, 0.105), (-44, 0.080)):
        g = vc.Geo()
        ellipsoid(g, (0, -0.02, 0), (w, 0.125, 0.075), L, u=10, v=6, e=2.6)
        leaf(g, lambda s, w=w: (Vector((0, 0.10 - 0.20 * s, -0.060 - 0.028 * math.sin(math.pi * s))), Vector((0, 0, -1))), w * 0.85, D, M("LeatherTan"), cup=1.5, h=0.022)
        mount(c, g, -0.13, a, 0.095)


# --------------------------------------------------------------------------- outfit 4: moonweave
def moonweave_tunic(c, fit):
    """Close woven tunic with two crossed leaf lapels and star stitches."""
    A, B, G = M(MAIN), M(SECOND), M(TRIM)
    edge, side = fit["top"]
    H.curved_wrap(c, A, -0.87, edge, rows=8, cols=24, t=0.045, emb=0.05, top=lambda a: -side * sin2(a))
    R = own_radius(c)
    for s, y1, a1, l in ((1, -0.66, -14, 0.010), (-1, -0.50, 12, 0.038)):  # one lapel lies over the other
        leaf(c.geo, on_round(R, 0.54, 34 * s, y1, a1, l, l + 0.012), 0.150, B, G, prof=LONG_LEAF, cup=1.0, h=0.030)
    leaf_ring(c.geo, R, -0.44, -0.80, (52, 84, -52, -84, 122, 160, -122, -160), 0.115, (B, G), l0=0.0, l1=0.016, h=0.026)


def moonweave_collar(c, fit):
    """Standing collar that opens like a calyx."""
    R = leaf_collar(c, fit, "robeCollar", M(SECOND), M(TRIM), 12, 0.05)
    leaf_ring(c.geo, R, 0.74, 0.985, (28, 56, -28, -56), 0.105, (M(SECOND), M(TRIM)), l0=0.040, l1=0.075, h=0.026, cup=1.4)


def moonweave_petals(c, fit):
    """Short shoulder cape of long petals over chest and back."""
    R, V = worn_radius(c), M(TRIM)
    leaf_ring(c.geo, R, 0.60, 0.10, (32, 60, -32, -60), 0.120, (M(SECOND), V), l0=0.020, l1=0.055, prof=LONG_LEAF, lean=6)
    leaf_ring(c.geo, R, 0.52, -0.02, (180, 146, -146, 122, -122), 0.135, (M(SECOND), V), l0=0.004, l1=0.024, prof=LONG_LEAF, h=0.026)


def moonweave_shoulder(c, fit):
    """Long petals fall from the shoulder over a loose sleeve."""
    out, inner, V = 90.0 * c.outx, 90.0 * c.outx, M(TRIM)
    c.wrap(M(MAIN), -0.50, 0.24, rows=5, cols=14, t=0.034, emb=0.05, shape=lambda y, a, r: r + 0.010 + 0.034 * vc.smoothstep(-0.05, -0.50, y))
    c.regions[-1]["mask"] = lambda y, a: abs(ov.adiff(a, -inner)) > 84.0
    shoulder(c, fit, ((M(SECOND), None, 0.16, fit["pauldronTop"][0], SLIM, lambda d: 0.0, True),), cols=14)
    R, cx = dome(fit), -0.075 * c.outx
    leaf_ring(c.geo, R, 0.52, -0.16, [out + d for d in (-76, -26, 26, 76)], 0.125, (M(MAIN), V), l0=-0.008, l1=0.045, cx=cx, cup=1.2, prof=LONG_LEAF, uneven=0.10)
    leaf_ring(c.geo, R, 0.62, 0.10, [out + d for d in (-50, 0, 50)], 0.135, (M(SECOND), V), l0=0.008, l1=0.060, cx=cx, cup=1.2)


def moonweave_sleeve(c):
    """Sleeve that opens like a hanging leaf: its point falls on the outer side of the hand."""
    A, B, G, out = M(MAIN), M(SECOND), M(TRIM), 90.0 * c.outx
    wide = lambda a: max(0.02, 0.45 + 0.55 * math.cos(math.radians(ov.adiff(a, out + 25 * c.outx))))  # noqa: E731
    sh = lambda y, a, r: r + 0.018 + 0.120 * wide(a) * vc.smoothstep(0.10, -0.52, y)  # noqa: E731
    hem = lambda a: -0.30 * E._tip(a, out + 25 * c.outx, 95)  # noqa: E731
    H.curved_wrap(c, A, -0.42, 0.40, rows=7, cols=16, t=0.034, emb=0.045, shape=sh, hem=hem)
    c.wrap(G, -0.435, -0.385, rows=2, cols=16, t=0.050, emb=0.055, shape=sh, hem=hem, top=hem, check=False)
    leaf(c.geo, on_round(own_radius(c), 0.22, out + 12 * c.outx, -0.50, out + 25 * c.outx, 0.0, 0.016), 0.105, B, G, prof=LONG_LEAF, cup=1.4, h=0.026)


def moonweave_tails(c, fit):
    """Short tunic skirt; long leaf tails only beside and behind the legs, so bent legs pass in front of them."""
    sh, V = hull(fit["robe"], 0.0), M(TRIM)
    R = short_skirt(c, fit, M(MAIN), -0.44, teeth(13, 0.12))
    long = worn_radius(c, sh)
    for a, low, w, mat, lift in ((134, -1.95, 0.24, SECOND, 0.010), (-134, -1.95, 0.24, SECOND, 0.010), (180, -2.25, 0.27, SECOND, 0.010),
                                 (157, -2.10, 0.22, MAIN, 0.050), (-157, -2.10, 0.22, MAIN, 0.050), (112, -1.55, 0.20, MAIN, 0.050), (-112, -1.55, 0.20, MAIN, 0.050)):
        leaf(c.geo, on_round(long, -0.02, a, low, a, lift, lift + 0.030), w, M(mat), V, prof=slender(9), cup=0.7)
    leaf_ring(c.geo, R, -0.03, -0.64, (0, 34, -34, 68, -68), 0.150, [(M(SECOND), V), (M(MAIN), V), (M(MAIN), V), (M(SECOND), V), (M(SECOND), V)], l0=0.026, l1=0.055)


def moonweave_belt(c, fit):
    """Slim cord with a crescent moon and two short tassels of leaves."""
    B, G = M(SECOND), M(TRIM)
    belt(c, B, G, 0.070)
    g = vc.Geo()
    pts = [Vector((0.115 * math.sin(math.radians(t)), 0.115 * math.cos(math.radians(t)), 0)) for t in range(40, 321, 28)]
    vc.tube(g, pts, [0.010, 0.022, 0.032, 0.040, 0.044, 0.044, 0.040, 0.032, 0.022, 0.012, 0.008][:len(pts)], G, segs=6, up=(0, 0, 1))
    ellipsoid(g, (0.0, 0.0, 0.015), (0.050, 0.050, 0.040), GEM, u=8, v=5)
    mount(c, g, 0.0, 0, 0.060)
    R = worn_radius(c)
    for a, low in ((9, -0.44), (17, -0.34)):
        leaf(c.geo, on_round(R, -0.02, a, low, a + 4, 0.075, 0.120), 0.050, B, G, cup=0.4, h=0.026)


# --------------------------------------------------------------------------- outfit 5: barkwarden
def bark(c, y0, y1, rows, cols, depth, arc=(0, 360), t=0.055, hem=None, top=None, shape=None):
    """Bark: upright ridges of uneven height, light and dark, with an uneven edge."""
    step = (arc[1] - arc[0]) / cols
    idx = lambda a: round((a - arc[0]) / step)  # noqa: E731
    rough = lambda y, a, r: (shape(y, a, r) if shape else r) + depth * (idx(a) % 2) * (0.70 + 0.30 * math.sin(idx(a) * 2.3 + 5.0 * y))  # noqa: E731
    start = len(c.geo.faces)
    H.curved_wrap(c, M("Leather"), y0, y1, rows=rows, cols=cols, arc=arc, t=t, emb=0.05, hem=hem, top=top, shape=rough)
    n = cols * (rows - 1)
    c.geo.mats[start:start + n] = [M("LeatherDark") if j % 6 in (1, 2) or (j % 6 == 4 and i % 4 > 1) else M("Leather") for i in range(rows - 1) for j in range(cols)]


def barkwarden_coat(c, fit):
    """Breast of living bark, its lower edge grown over by leaves."""
    edge, side = fit["top"]
    bark(c, -0.87, edge, 10, 24, 0.022, t=0.050, top=lambda a: -side * sin2(a) - 0.05 * (round(a / 15) % 2))


def barkwarden_leaves(c, fit):
    """Moss-green leaves over the chest and round the waist, and ivy climbing across the bark."""
    R, V = worn_radius(c), M(TRIM)
    A, B = (M(MAIN), V), (M(SECOND), V)
    front = lambda a: abs(a) > 128  # noqa: E731  the cloak hangs there
    leaf_ring(c.geo, R, -0.46, -0.80, around(12, 0.5, front), 0.150, [A, B], l0=0.004, l1=0.050)
    leaf_ring(c.geo, R, 0.40, 0.04, (24, 52, -24, -52), 0.140, B, l0=0.004, l1=0.045, lean=5)
    leaf_ring(c.geo, R, 0.52, 0.18, (0, 38, -38), 0.150, A, l0=0.012, l1=0.070, lean=4)
    for k in range(4):  # ivy climbing across the bark from the left hip
        leaf(c.geo, on_round(R, -0.44 + 0.13 * k, -44 + 15 * k, -0.20 + 0.13 * k, -34 + 15 * k, 0.006, 0.040), 0.088, *(A, B)[k % 2], cup=0.9, h=0.034)


def barkwarden_collar(c, fit):
    leaf_collar(c, fit, "wardenCollar", M(SECOND), M("LeatherDark"), 12, 0.08)


def barkwarden_shoulder(c, fit):
    """Curved piece of bark on the shoulder with leaves growing out below it."""
    out, V, R, cx = 90.0 * c.outx, M(TRIM), dome(fit), -0.075 * c.outx
    start = len(c.geo.faces)
    shoulder(c, fit, ((M("Leather"), None, 0.22, fit["pauldronTop"][0], SLIM + 0.010, lambda d: -0.05 * (round(d / 22.5) % 2), True),))
    c.geo.mats[start:start + 96] = [M("LeatherDark") if j % 4 == 1 or (j % 4 == 3 and i > 3) else M("Leather") for i in range(6) for j in range(16)]
    leaf_ring(c.geo, R, 0.30, -0.12, [out + d for d in (-80, -40, 0, 40, 80)], fit["shoulderLeaf"], [(M(MAIN), V), (M(SECOND), V)], l0=-0.020, l1=0.045, cx=cx, cup=1.2)
    leaf(c.geo, on_round(R, 0.62, out + 28, 0.26, out + 22, 0.020, 0.075, cx), 0.115, M(MAIN), V, cup=1.2)


def barkwarden_guard(c):
    """Bark bound to the forearm with cord, one leaf at the elbow."""
    out = 90.0 * c.outx
    bark(c, -0.48, 0.12, 5, 16, 0.016, t=0.028, top=lambda a: 0.08 * E._tip(a, out, 80))
    for y in (-0.42, -0.10):
        c.wrap(M(SECOND), y, y + 0.050, rows=2, cols=14, t=0.056, emb=0.05, check=False)
    leaf(c.geo, on_round(own_radius(c), -0.28, out, 0.26, out, 0.004, 0.032), 0.110, M(MAIN), M(TRIM), cup=1.6)


def barkwarden_skirt(c, fit):
    """Broad strips of bark over the hips between long leaves."""
    R, V, L, D = short_skirt(c, fit, M(SHIRT), -0.48, teeth(13, 0.08), rows=5), M(TRIM), M("Leather"), M("LeatherDark")
    leaf_ring(c.geo, R, 0.03, -0.98, (0, 66, -66, 114, -114, 180, 144, -144), 0.180, [(M(SECOND), V), (M(MAIN), V)], l0=0.010, l1=0.040, uneven=0.12)
    for a, low in ((36, -0.78), (-36, -0.78), (162, -0.70), (-162, -0.70)):  # bark strips
        leaf(c.geo, on_round(R, 0.04, a, low, a, 0.026, 0.066), 0.165, L, D, prof=((0.0, 0.80), (0.2, 0.95), (0.45, 1.0), (0.70, 0.92), (0.88, 0.60), (1.0, 0.10)), cup=0.8, h=0.050)


def barkwarden_belt(c, fit):
    """Two twisted vines with a knot of leaves; open behind, where the cloak hangs."""
    T, half, n = M(SECOND), 126.0, 22
    c.wrap(M("LeatherDark"), -0.085, 0.095, rows=3, cols=18, arc=(-half - 2, half + 2), emb=0.05, dilate=0, t_fn=lambda y, a: 0.046 - 0.020 * sin2(a))
    R = worn_radius(c, lambda y, a, r: r + 0.010 - 0.020 * sin2(a))
    for ph in (0, 180):
        ring = []
        for k in range(n + 1):
            a = -half + 2 * half * k / n
            w = math.radians(5.5 * 360.0 * k / n + ph)
            p, d = vc.pol(0.050 * math.sin(w), a, R(0.0, a) + 0.044 + 0.012 * math.cos(w)), hoo.radial(a)
            ring.append([p + d * 0.026, p + Vector((0, 0.026, 0)), p - d * 0.026, p - Vector((0, 0.026, 0))])
        vc.ring_loft(c.geo, ring, T)
    clasp(c, 0.0, 0, (M(MAIN), M(TRIM)), off=0.075, size=1.25)


def barkwarden_cloak(c, fit):
    """Long cloak of overlapping leaves with a leaf-cut lower edge."""
    V = M("LeatherDark")
    cloak_sheet(c, fit, M(SECOND), M(MAIN), [(M(MAIN), V), (M(SECOND), V)], lambda u: -2.35 - 0.35 * (1 - u * u), cols=10, rows=8,
                tiers=((0.36, 0.68, 5), (0.86, 0.68, 4), (1.36, 0.68, 5), (1.86, 0.68, 4)), half=0.185)


def barkwarden_clasps(c, fit):
    """The cloak comes over both shoulders and is held by two leaf clasps."""
    x, y = fit["brooch"]
    for s in (-1, 1):
        shoulder_strap(c, M(SECOND), x, y, s)
        clasp(c, y - 0.14, s * math.degrees(math.atan2(x, 0.38)), (M(TRIM), M(TRIM)), off=0.075)


# --------------------------------------------------------------------------- soft tall boots
def elf_gaiters(c):
    """Soft tall boot top on the boot shaft: loose folds up to the knee and a dark edge that rises to a leaf tip in front."""
    fold = lambda y, a, r: r + 0.006 * vc.smoothstep(0.08, 0.20, y) * math.cos(30 * y + 1.5 * math.sin(math.radians(a)))  # noqa: E731
    start = len(c.geo.faces)
    H.curved_wrap(c, M("Leather"), -0.07, 0.32, rows=6, cols=16, t=0.022, emb=0.070, shape=fold, top=lambda a: 0.10 * E._tip(a, 0, 62))
    c.geo.mats[start + 64:start + 80] = [M("LeatherDark")] * 16  # the turned edge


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
                peak = max(0.0, 1 - abs(x) / 0.62) ** 1.3 * (y > 0) * (0.17, 0.07)[i] if i < 2 else 0.0  # the brim ends in a leaf tip over the brow
                r = 0.0 if i == n - 1 else max(0.010, w - d + fold * min(1.0, w / 0.4))  # the last arch closes in one seam
                lean = 0.15 * vc.smoothstep(0.55, -0.7, y) * vc.smoothstep(0.15, -0.44, z)  # the opening slants back towards the chin
                out.append(Vector((x * r, yy - (d if y > 0.5 else 0.0) - 0.55 * peak, (z + lean - peak - 2.4 * d * (i == n - 1)) * (1 - 0.34 * tuck))))
        O.append(o)
        I.append(q)
    start = len(c.geo.faces)
    vc.grid_solid(c.geo, A, O, I)
    c.geo.mats[start:start + len(arch) - 1] = [B] * (len(arch) - 1)
    y0, y1, wide, deep = fit["hoodCowl"]
    ell = lambda y, a, r: ((abs(math.sin(math.radians(a))) / wide) ** 2.2 + (abs(math.cos(math.radians(a))) / deep) ** 2.2) ** (-1 / 2.2) * (  # noqa: E731
        1.0 - 0.10 * vc.smoothstep(y0, y1, y))
    c.wrap(A, y0, y1, rows=3, cols=22, t=0.030, emb=0.035, shape=ell, hem=lambda a: -0.07 * E._tip(a, 0, 50) + teeth(11, 0.08)(a), check=False)
    R = worn_radius(c, lambda y, a, _r, s=vc.Surface(c.geo): s.radius(y, a) or 0.5)
    for y0, y1, d in ((0.06, -0.48, 0), (0.30, -0.24, 36), (0.30, -0.24, -36), (0.54, 0.0, 0)):  # leaves laid down the back of the hood
        leaf(c.geo, on_round(R, y0, 180 + d, y1, 180 + 0.8 * d, 0.0, 0.030), 0.215, M(MAIN), B, cup=0.7)
    c.regions.append({"y0": -0.05, "y1": 0.45, "arc": [80, 280], "cx": 0.0, "cz": 0.0, "capTop": False, "capBottom": False, "mask": None})


# --------------------------------------------------------------------------- slots
SETS = {
    "leaf": ["elf_gorget", "elf_cuirass", "elf_pauldrons", "elf_bracers", "elf_skirt", "elf_tassets", "elf_belt"],
    "leafweave": ["leafweave_tunic", "leafweave_leaves", "leafweave_collar", "leafweave_shoulders", "leafweave_guards", "leafweave_skirt", "leafweave_belt"],
    "strider": ["strider_jerkin", "strider_strap", "strider_clasp", "strider_cowl", "strider_quiver", "strider_halfcloak", "strider_shoulders", "strider_guards",
                "strider_tails", "strider_belt"],
    "moonweave": ["moonweave_tunic", "moonweave_petals", "moonweave_collar", "moonweave_shoulders", "moonweave_sleeves", "moonweave_tails", "moonweave_belt"],
    "barkwarden": ["barkwarden_coat", "barkwarden_leaves", "barkwarden_clasps", "barkwarden_collar", "barkwarden_cloak", "barkwarden_shoulders",
                   "barkwarden_guards", "barkwarden_skirt", "barkwarden_belt"],
}
DESCRIPTIONS = {
    "leaf": "silver leaf armour with two-leaf pauldrons, green skirt and hip plates (hero v1 only, no kit preset)",
    "leafweave": "light armour of overlapping leaves with leaf shoulders and a skirt of hanging leaves",
    "strider": "leather ranger dress closed on the slant, one great leaf on the left shoulder, leaf-edged half cloak, quiver",
    "moonweave": "short woven mage tunic with a petal cape, leaf-pointed sleeves and long leaf tails beside and behind the legs",
    "barkwarden": "ridged bark grown over by leaves, vine belt and a long cloak of leaves",
}
SHOULDERS = ["elf_pauldrons", "leafweave_shoulders", "strider_shoulders", "moonweave_shoulders", "barkwarden_shoulders"]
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

    S("leafweave_tunic", "clothes", "shell", "close cloth tunic", "UpperTorso", "cloth", F(leafweave_tunic))
    S("leafweave_leaves", "clothes", "accessory", "five rows of overlapping leaves", "UpperTorso", "armour", F(leafweave_leaves))
    S("leafweave_collar", "clothes", "shell", "leaf-cut collar with two crossing leaves", "UpperTorso", "cape", F(leafweave_collar), "NeckAttachment")
    S("leafweave_shoulders", "clothes", "shell", "shoulders of three rows of leaves", "UpperArm", "armour", F(leafweave_shoulder))
    S("leafweave_guards", "clothes", "shell", "soft forearm guards with leaves", "LowerArm", "armour", leafweave_guard)
    S("leafweave_skirt", "clothes", "shell", "skirt of unequal hanging leaves", "LowerTorso", "cloth", F(leafweave_skirt))
    S("leafweave_belt", "clothes", "shell", "cord belt with a leaf clasp", "LowerTorso", "belt", F(leafweave_belt))
    S("strider_jerkin", "clothes", "shell", "leather jerkin with a slanting leaf-cut flap", "UpperTorso", "cloth", F(strider_jerkin))
    S("strider_strap", "clothes", "accessory", "quiver strap with a leaf buckle", "UpperTorso", "armour", F(strider_strap))
    S("strider_clasp", "clothes", "accessory", "cloak end over the left shoulder with a leaf clasp", "UpperTorso", "neck", F(strider_clasp), "NeckAttachment")
    S("strider_cowl", "clothes", "shell", "leaf-cut cloth cowl", "UpperTorso", "cape", F(strider_cowl), "NeckAttachment")
    S("strider_quiver", "clothes", "accessory", "leaf-wrapped quiver with four arrows", "UpperTorso", "sash", F(strider_quiver), "BodyBackAttachment")
    S("strider_halfcloak", "clothes", "accessory", "leaf-edged half cloak on the left", "UpperTorso", "back", F(strider_halfcloak), "BodyBackAttachment")
    S("strider_shoulders", "clothes", "shell", "one great leaf shoulder (left), short leaf-cut sleeve (right)", "UpperArm", "armour", F(strider_shoulder))
    S("strider_guards", "clothes", "shell", "laced archer guards with a leaf", "LowerArm", "armour", strider_guard)
    S("strider_tails", "clothes", "shell", "uneven leaf-shaped tunic tails", "LowerTorso", "cloth", F(strider_tails))
    S("strider_belt", "clothes", "shell", "belt with leaf clasp and two bags", "LowerTorso", "belt", F(strider_belt))
    S("moonweave_tunic", "clothes", "shell", "woven tunic with crossed leaf lapels", "UpperTorso", "cloth", F(moonweave_tunic))
    S("moonweave_petals", "clothes", "accessory", "short cape of long petals", "UpperTorso", "armour", F(moonweave_petals))
    S("moonweave_collar", "clothes", "shell", "standing calyx collar", "UpperTorso", "cape", F(moonweave_collar), "NeckAttachment")
    S("moonweave_shoulders", "clothes", "shell", "long shoulder petals over a loose sleeve", "UpperArm", "armour", F(moonweave_shoulder))
    S("moonweave_sleeves", "clothes", "shell", "sleeves that end in a leaf point", "LowerArm", "armour", moonweave_sleeve)
    S("moonweave_tails", "clothes", "shell", "short tunic skirt with leaf tails beside and behind the legs", "LowerTorso", "cloth", F(moonweave_tails))
    S("moonweave_belt", "clothes", "shell", "slim cord with a crescent moon", "LowerTorso", "belt", F(moonweave_belt))
    S("barkwarden_coat", "clothes", "shell", "breast of ridged bark", "UpperTorso", "cloth", F(barkwarden_coat))
    S("barkwarden_leaves", "clothes", "accessory", "leaves on chest and waist with climbing ivy", "UpperTorso", "armour", F(barkwarden_leaves))
    S("barkwarden_clasps", "clothes", "accessory", "cloak ends over the shoulders with two leaf clasps", "UpperTorso", "neck", F(barkwarden_clasps), "NeckAttachment")
    S("barkwarden_collar", "clothes", "shell", "leaf-cut collar", "UpperTorso", "cape", F(barkwarden_collar), "NeckAttachment")
    S("barkwarden_cloak", "clothes", "accessory", "long cloak of overlapping leaves", "UpperTorso", "back", F(barkwarden_cloak), "BodyBackAttachment")
    S("barkwarden_shoulders", "clothes", "shell", "bark shoulders with leaves below", "UpperArm", "armour", F(barkwarden_shoulder))
    S("barkwarden_guards", "clothes", "shell", "bark forearm guards bound with cord", "LowerArm", "armour", barkwarden_guard)
    S("barkwarden_skirt", "clothes", "shell", "strips of bark between long leaves", "LowerTorso", "cloth", F(barkwarden_skirt))
    S("barkwarden_belt", "clothes", "shell", "belt of twisted vines", "LowerTorso", "belt", F(barkwarden_belt))
    S("elf_gaiters", "clothes", "shell", "soft tall boot tops with a turned-down leaf cuff", "LowerLeg", "armour", elf_gaiters)
    S("elf_hood_hair", "hair", "accessory", "combed front hair under a hood", "Head", "hair", F(hood_hair), "HairAttachment")
    S("elf_hood", "clothes", "shell", "deep cloth hood with a neck piece", "Head", "headgear", F(elf_hood), "HatAttachment")
    S("elf_tied_hair", "hair", "accessory", "hair tied back into a tail", "Head", "hair", F(tied_hair), "HairAttachment")
    S("elf_braids", "hair", "accessory", "back plait and two temple plaits", "Head", "hair", F(braided_hair), "HairAttachment")
    S("elf_braid_band", "armour", "accessory", "narrow silver brow band", "Head", "headgear", braid_band, "HatAttachment")
    ov.FIT_SKIP.update(("leafweave_collar", "strider_cowl", "moonweave_collar", "barkwarden_collar", *SHOULDERS, *NEW_HEADS))  # own shapes with built-in clearance
    E.INNER_HAIR.add(("elf_hood", "elf_hood_hair"))
    floor = ov.vis_min
    ov.vis_min = lambda m: HOOD_HAIR_VISIBLE if m.style == "elf_hood_hair" else floor(m)
    lower = ov.lower_ok
    ov.lower_ok = lambda low, g: lower(low, g) and not (low.kind != "body" and low.style in NEW_HEADS and g.part != "Head")  # hair and hood hang OVER the chest pieces


# --------------------------------------------------------------------------- measured overlaps of the male (cap = largest value measured)
_RIGID = "rigid pieces without joint relief or cloth simulation"
_WAIST = "the lower edge of the chest piece lies over the waist of the leaf skirt"
_HIP = "the hanging forearm touches the hip: its guard or sleeve brushes belt and side leaves (also standing)"
_ARMHOLE = "the shoulder piece overlaps the chest piece, collar or cloak edge at the arm hole by design"
_ELBOW = f"bent elbow: the forearm sleeve swings into the upper sleeve ({_RIGID})"
_SHIN = f"rigid hanging leaves behind the legs; the bent knee moves the boot into them ({_RIGID})"
_TOP = "soft boot top worn over the boot shaft and seated in the leg, so the buried walls cross inside the solid"
_HOOD = "the neck piece of the hood is worn over the collar and the top of the chest piece and embeds in them"
_RAISED = "raised arm (bent pose): the shoulder piece moves into the side of the hood"
_WORN = "band, circlet or hood worn on the hair and seated in it"
CROSS_OK = {
    ("barkwarden_belt", "barkwarden_guards"): (62, _HIP),
    ("barkwarden_coat", "barkwarden_skirt"): (20, _WAIST),
    ("leafweave_belt", "leafweave_guards"): (10, _HIP),
    ("moonweave_belt", "moonweave_sleeves"): (22, _HIP),
    ("strider_belt", "strider_guards"): (18, _HIP),
}
KIT_PAIR_OK = {
    ("barkwarden_clasps", "barkwarden_shoulders", "cross"): (99, _ARMHOLE),
    ("barkwarden_clasps", "elf_hood", "cross"): (122, _HOOD),
    ("barkwarden_coat", "barkwarden_shoulders", "cross"): (74, _ARMHOLE),
    ("barkwarden_coat", "elf_hood", "cross"): (6, _HOOD),
    ("barkwarden_collar", "barkwarden_shoulders", "cross"): (82, _ARMHOLE),
    ("barkwarden_collar", "elf_hood", "cross"): (571, _HOOD),
    ("barkwarden_leaves", "barkwarden_shoulders", "cross"): (10, _ARMHOLE),
    ("barkwarden_shoulders", "elf_hood", "cross"): (52, _RAISED),
    ("elf_boots", "elf_gaiters", "same"): (64, _TOP),
    ("elf_braid_band", "elf_braids", "same"): (625, _WORN),
    ("elf_circlet", "elf_hair", "same"): (456, _WORN),
    ("elf_cuirass", "elf_hood", "cross"): (51, _HOOD),
    ("elf_gorget", "elf_hood", "cross"): (749, _HOOD),
    ("elf_hood", "elf_hood_hair", "same"): (4, _WORN),
    ("elf_hood", "elf_pauldrons", "cross"): (76, _RAISED),
    ("elf_hood", "leafweave_collar", "cross"): (583, _HOOD),
    ("elf_hood", "leafweave_shoulders", "cross"): (50, _RAISED),
    ("elf_hood", "leafweave_tunic", "cross"): (18, _HOOD),
    ("elf_hood", "moonweave_collar", "cross"): (543, _HOOD),
    ("elf_hood", "moonweave_petals", "cross"): (26, _HOOD),
    ("elf_hood", "moonweave_shoulders", "cross"): (50, _RAISED),
    ("elf_hood", "moonweave_tunic", "cross"): (18, _HOOD),
    ("elf_hood", "strider_clasp", "cross"): (58, _HOOD),
    ("elf_hood", "strider_cowl", "cross"): (551, _HOOD),
    ("elf_hood", "strider_jerkin", "cross"): (8, _HOOD),
    ("elf_hood", "strider_shoulders", "cross"): (52, _RAISED),
    ("leafweave_collar", "leafweave_shoulders", "cross"): (84, _ARMHOLE),
    ("leafweave_shoulders", "leafweave_tunic", "cross"): (59, _ARMHOLE),
    ("moonweave_collar", "moonweave_shoulders", "cross"): (80, _ARMHOLE),
    ("moonweave_petals", "moonweave_shoulders", "cross"): (113, _ARMHOLE),
    ("moonweave_shoulders", "moonweave_sleeves", "cross"): (89, _ELBOW),
    ("moonweave_shoulders", "moonweave_tunic", "cross"): (165, _ARMHOLE),
    ("strider_clasp", "strider_shoulders", "cross"): (70, _ARMHOLE),
    ("strider_cowl", "strider_shoulders", "cross"): (77, _ARMHOLE),
    ("strider_jerkin", "strider_shoulders", "cross"): (164, _ARMHOLE),
    ("strider_quiver", "strider_shoulders", "cross"): (17, _ARMHOLE),
}

# --------------------------------------------------------------------------- presets (plain data)
_BASE = {"OrcV_Iron": "ElfH_Silver", "OrcV_IronDark": "ElfH_Gold", "OrcV_Gold": "ElfH_Gold", "OrcV_Leather": "ElfH_Leather",
         "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_Cloth_Rag": "OrcV_LeatherTan", "OrcV_Fur_Dark": "OrcV_Fur_Tawny", "Orc_Body_Eye": "ElfH_EyeWhite"}
PALETTES = {  # base material -> material: leaves light and dark, shirt and hose, leathers (or bark), veins and clasps; forest and autumn colours
    "dawn": {"OrcV_Cloth_Red": "ElfH_Fern", "OrcV_Cloth_Green": "ElfH_Moss", "OrcV_Cloth_Dark": "ElfH_Bark", "OrcV_Leather": "ElfH_Leather",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Straw", "OrcV_Cloth_Rag": "ElfH_Leather", "OrcV_Gold": "ElfH_LeafGold", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_LeafGold", GEM: "ElfH_Ruby"},
    "frost": {"OrcV_Cloth_Red": "ElfH_Birch", "OrcV_Cloth_Green": "ElfH_Lichen", "OrcV_Cloth_Dark": "ElfH_Slate", "OrcV_Leather": "ElfH_LeatherGrey",
              "OrcV_LeatherDark": "ElfH_Slate", "OrcV_LeatherTan": "ElfH_Birch", "OrcV_Cloth_Rag": "ElfH_LeatherGrey", "OrcV_Gold": "ElfH_Silver", "OrcV_Iron": "ElfH_LeatherGrey", "OrcV_IronDark": "ElfH_Silver", GEM: "ElfH_Blue"},
    "forest": {"OrcV_Cloth_Red": "ElfH_Pine", "OrcV_Cloth_Green": "ElfH_Moss", "OrcV_Cloth_Dark": "ElfH_Under", "OrcV_Leather": "ElfH_Leather",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Straw", "OrcV_Cloth_Rag": "ElfH_Leather", "OrcV_Gold": "ElfH_Bronze", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_Bronze"},
    "autumn": {"OrcV_Cloth_Red": "ElfH_Russet", "OrcV_Cloth_Green": "ElfH_Amber", "OrcV_Cloth_Dark": "ElfH_Bark", "OrcV_Leather": "ElfH_Chestnut",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Straw", "OrcV_Cloth_Rag": "ElfH_Chestnut", "OrcV_Gold": "ElfH_Bronze", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_Bronze"},
    "stars": {"OrcV_Cloth_Red": "ElfH_Dusk", "OrcV_Cloth_Green": "ElfH_Lichen", "OrcV_Cloth_Dark": "ElfH_Night", "OrcV_Leather": "ElfH_LeatherGrey",
              "OrcV_LeatherDark": "ElfH_Night", "OrcV_LeatherTan": "ElfH_Lichen", "OrcV_Cloth_Rag": "ElfH_LeatherGrey", "OrcV_Gold": "ElfH_Silver", "OrcV_Iron": "ElfH_LeatherGrey", "OrcV_IronDark": "ElfH_Silver", GEM: "ElfH_Violet"},
    "sun": {"OrcV_Cloth_Red": "ElfH_Straw", "OrcV_Cloth_Green": "ElfH_Russet", "OrcV_Cloth_Dark": "ElfH_Bark", "OrcV_Leather": "ElfH_Chestnut",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Amber", "OrcV_Cloth_Rag": "ElfH_Chestnut", "OrcV_Gold": "ElfH_LeafGold", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_LeafGold"},
    "swan": {"OrcV_Cloth_Red": "ElfH_Fern", "OrcV_Cloth_Green": "ElfH_Lichen", "OrcV_Cloth_Dark": "ElfH_Under", "OrcV_Leather": "ElfH_PaleBark",
              "OrcV_LeatherDark": "ElfH_BarkGrey", "OrcV_LeatherTan": "ElfH_Birch", "OrcV_Cloth_Rag": "ElfH_PaleBark", "OrcV_Gold": "ElfH_LeafGold", "OrcV_Iron": "ElfH_PaleBark", "OrcV_IronDark": "ElfH_Bark", GEM: "ElfH_Blue"},
    "wine": {"OrcV_Cloth_Red": "ElfH_Rust", "OrcV_Cloth_Green": "ElfH_Bramble", "OrcV_Cloth_Dark": "ElfH_Night", "OrcV_Leather": "ElfH_Bark",
              "OrcV_LeatherDark": "ElfH_LeatherDark", "OrcV_LeatherTan": "ElfH_Straw", "OrcV_Cloth_Rag": "ElfH_Bark", "OrcV_Gold": "ElfH_Bronze", "OrcV_Iron": "ElfH_Bark", "OrcV_IronDark": "ElfH_Bronze", GEM: "ElfH_Ruby"},
}
_LIPS = {"elf_tan": "ElfH_LipTan", "elf_deep": "ElfH_LipDeep"}
# male rows: id, name, (weaponClass, weaponId), skin tone, palette, hair, head, torso, shins, footwear. WeaponDefs has no bow and no staff: the rangers
# and mages carry existing elf weapons
ROWS = [
    ("elf_m_dawnblade_v1", "Dawn Blade", ("sword", "SwordElfLeafBlade"), "elf_tan", "dawn", "Chestnut", "braids", "leafweave", "elf_gaiters", "elf_boots"),
    ("elf_m_frostwarden_v1", "Frost Warden", ("spear", "SpearElf"), "elf_pale", "frost", "Silver", "tied", "leafweave", "elf_gaiters", "elf_boots"),
    ("elf_m_pathfinder_v1", "Pathfinder", ("dagger", "DaggerElfThorn"), "elf_fair", "forest", None, "hood", "strider", "elf_gaiters", "elf_boots"),
    ("elf_m_foxrunner_v1", "Fox Runner", ("sword", "SwordElfShort"), "elf_deep", "autumn", "Copper", "tied", "strider", "elf_gaiters", "elf_boots"),
    ("elf_m_starseer_v1", "Star Seer", ("dagger", "DaggerElf"), "elf_pale", "stars", "Black", "circlet", "moonweave", "elf_gaiters", "elf_boots"),
    ("elf_m_sunscribe_v1", "Sun Scribe", ("hammer", "HammerElfOakmace"), "elf_deep", "sun", "Silver", "braids", "moonweave", "elf_gaiters", "elf_boots"),
    ("elf_m_swanguard_v1", "Swan Guard", ("sword", "SwordElfLeafBlade"), "elf_fair", "swan", None, "circlet", "barkwarden", "elf_greaves", "foot_wraps"),
    ("elf_m_duskguard_v1", "Dusk Guard", ("spear", "SpearElf"), "elf_tan", "wine", "Black", "hood", "barkwarden", "elf_gaiters", "elf_boots"),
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
        "bent hip: the thighs (body) pass through the short leaf skirts, as in the first hero; the long leaf tails and cloaks hang beside and behind the "
        "legs and are only judged by eye in the bent sheet; the overlap with shin pieces and boots is counted (kitQa.pairs)",
        "tails, plaits and the hood against a turned or tilted head: the bent pose does not move the neck",
        "every head with every outfit is checked for shell overlap (kitQa.pairs) and body pokes stand on the default outfit or a preset; the other full combinations are not built",
        "hood and new hair styles skip the displacement fit and are not treated as a layer below the collars; their overlap with collars is counted instead"]


def extend(race, row):
    """Turn the single-preset race row of hero_elf.race_row into the kit: coupled head and torso slots, eight presets, contact sheets."""
    base, finish, kit = race["register"], race["finishSpec"], row["kit"]
    race.update({
        "register": lambda helpers: (base(), register(helpers, row)),
        "slots": [head_slot(row), TORSO_SLOT, *[{**s, "options": ["elf_greaves", "elf_gaiters"]} if s["slot"] == "shins" else s
                                                     for s in race["slots"] if s["slot"] in ("shins", "footwear")]],
        "skinZoneStyle": tuple(SHOULDERS), "presets": race["presets"] + preset_rows(row),
        "crossOk": {**{k: v for k, v in race["crossOk"].items() if not set(k) & set(SHOULDERS)}, **kit["crossOk"]},
        "kitPairOk": {**race["kitPairOk"], **{(*k, "cross"): v for k, v in race["crossOk"].items() if set(k) & set(SHOULDERS)}, **kit["pairOk"]},
        "finishSpec": lambda spec: (finish(spec), finish_spec(spec, row)),
        "renderSheets": partial(hok.render_sheets, prefix=kit["sheets"], zoom=1.03, face_rows=0.62)})
    return race
