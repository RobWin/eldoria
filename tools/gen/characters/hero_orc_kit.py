"""ORC hero kit data and parts for heroes.py: headgear, face scars, coupled torso outfits and the named presets.

Loaded by heroes.py for the orc row only. Scars are GROOVES cut into the skull (grooves.py), never raised strips: every
scarred head is a variant of the ONE uncut "brute" head and every garment is fitted on that uncut head (FACE_BASE).
Coordinates are part-local studs of the fitted head (front = -Z, +X = character right).
"""
import math

import bpy
from mathutils import Vector

import chars_common as cc
import fur
import grooves
import hero_orc_outfits as hoo
import orc_body as ob
import orc_variants as ov
import variant_common as vc
from variant_common import ellipsoid, spike

M = ov.M
HEAD = "brute"
SKULL, JAW, BROW_L = 0, 1, 18  # closed islands of the brute head, in builder order
# not used: cheek (11, 17), nose (7) and jaw corners; their coarse patches reach the silhouette and grooves.check rejects them
GROOVE_QA = {}  # head style -> measured report of grooves.check per island


def _cut(island, lines, width, depth, skin=ob.SKIN, floor=ob.DARK, steps=5):
    return island, [grooves.Groove(p, width, depth, steps) for p in lines], skin, floor


SCARS = {  # head style -> (description, cuts); a scar line that runs over several closed islands is one cut per island
    "brute_scar_slash": ("one long cut from the forehead through the left brow, ending below the cheek bone", [
        _cut(SKULL, [[(-0.205, 0.478), (-0.214, 0.415), (-0.224, 0.352)]], 0.046, 0.032),
        _cut(BROW_L, [[(-0.226, 0.304), (-0.240, 0.255), (-0.262, 0.204)]], 0.046, 0.030, ob.DARK, ob.SKIN, 5),
        _cut(SKULL, [[(-0.385, -0.068), (-0.412, -0.120), (-0.438, -0.180)]], 0.042, 0.030)]),
    "brute_scar_claw": ("three claw cuts across the jaw, one on the right forehead", [
        _cut(JAW, [[(0.030 - d, -0.258), (-0.010 - d, -0.330), (-0.065 - d, -0.402)] for d in (0.0, 0.095, 0.190)],
             0.036, 0.028),
        _cut(SKULL, [[(0.200, 0.490), (0.212, 0.425), (0.232, 0.358)]], 0.036, 0.028)]),
}
FACE_BASE = {k: HEAD for k in SCARS}  # garments of a scarred head are fitted on (and named after) the uncut one


def fitted_head():
    fit = vc.Fit(vc.Geo.adopt(ob.BUILDERS["Head"][0]()), ov.RIG.size("Head"))
    return fit.apply(ov.raw_geo("Head", HEAD))


def scarred_head(style):
    g = fitted_head()
    GROOVE_QA[style] = [{"island": isl, **grooves.carve(g, cuts, skin, floor, island=isl)}
                        for isl, cuts, skin, floor in SCARS[style][1]]
    return g


# --------------------------------------------------------------------------- garments
def orc_cap(c):
    """Light leather cap: bowl with a rolled rim, two crossed seams and a knob; brow, eyes and ears stay free."""
    L, D = M("Leather"), M("LeatherDark")
    c.wrap_noear(L, 0.27, 0.555, rows=6, cols=20, t=0.07, emb=0.05, cap_top=True)
    c.wrap_noear(D, 0.26, 0.345, rows=3, cols=20, t=0.105, emb=0.05, check=False)
    ellipsoid(c.geo, (0, 0.47, 0.02), (0.52, 0.25, 0.57), L, u=16, v=8)  # soft crown over the flat skull top
    surf = vc.Surface(c.geo)
    for path in ([(0, -0.40), (0, 0.0), (0, 0.44)], [(-0.36, 0.02), (0, 0.02), (0.36, 0.02)]):
        vc.strip(c.geo, surf, D, vc.down_rays(path, 10), width=0.06, height=0.025, emb=0.04)
    ellipsoid(c.geo, (0, 0.735, 0.02), (0.075, 0.05, 0.075), D, u=8, v=4)


def _taper(n, width):
    """Strip widths that grow from a narrow front end to the full width over the first third."""
    return [width * min(1.0, 0.45 + 1.65 * k / (n - 1)) for k in range(n)]


def orc_mohawk(c):
    """Bare head with a tapered crest strip and a row of leaning spikes."""
    H = M("Hair_Red")
    c.strip(H, vc.down_rays([(0, -0.42), (0, 0.0), (0, 0.46)], 16), height=0.07, emb=0.06, widths=_taper(16, 0.24))
    for k in range(9):
        z = -0.34 + 0.1 * k
        h = c.surf.ray((0, 4, z), (0, -1, 0))
        if h:
            lift = 0.26 + 0.24 * math.sin(math.pi * k / 8)
            spike(c.geo, h[0] - Vector((0, 0.03, 0)), h[0] + Vector((0, lift, 0.12)), 0.095, H, segs=6)


def orc_topknot(c):
    """Shaved sides, crest strip, bound knot and a short tail that ends above the mantle."""
    H, CD = M("Hair_Grey"), M("Cord")
    c.strip(H, vc.down_rays([(0, -0.34), (0, 0.0), (0, 0.46)], 14), height=0.07, emb=0.06, widths=_taper(14, 0.24))
    ellipsoid(c.geo, (0, 0.75, 0.12), (0.2, 0.2, 0.2), H, u=10, v=6)
    vc.torus(c.geo, (0, 0.61, 0.12), (0, 1, 0.0), 0.15, 0.035, CD, major=12, minor=5)
    pts = vc.spline([(0, 0.79, 0.16), (0, 0.86, 0.38), (0, 0.68, 0.62), (0, 0.32, 0.72), (0, -0.02, 0.70)], per=2)
    n = len(pts)
    vc.tube(c.geo, pts, [0.13 - 0.07 * k / n for k in range(n - 1)] + [0.0], H, segs=7)


LEATHER_LAMES = ((0.16, 0.62, 0.055, 0.12, 0.05), (-0.10, 0.26, 0.055, 0.17, 0.07))


def leather_pauldron(c):
    """Light shoulder piece: two boiled-leather lames with a dark rolled rim and three small studs."""
    L, D, I = M("Leather"), M("LeatherDark"), M("IronDark")
    ox = c.outx
    for k, (yb, yt, r0, r1, ex) in enumerate(LEATHER_LAMES):
        def shape(y, a, r, yb=yb, yt=yt, r0=r0, r1=r1, ex=ex):
            f = vc.smoothstep(yt, yb, y)
            return r + r0 + (r1 - r0) * f + ex * f * max(0.0, math.sin(math.radians(a)) * ox)
        c.wrap(L, yb, yt + (0.12 if k == 0 else 0.0), rows=5 if k == 0 else 3, cols=14, t=0.06, emb=0.08,
               cap_top=(k == 0), shape=shape)
        c.wrap(D, yb - 0.025, yb + 0.04, rows=2, cols=14, t=0.09, emb=0.06, shape=shape, check=False)
    for reg in c.regions:  # the torso side lies under mantle and cuirass, it is not claimed
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0
    surf = vc.Surface(c.geo)
    for da in (-45, 0, 45):
        a = 90 * ox + da
        d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
        h = surf.ray(vc.pol(0.24, a, 3.0), -d)
        if h:
            ellipsoid(c.geo, tuple(h[0] + h[1] * 0.005), (0.045, 0.045, 0.045), I, u=6, v=4)


def register(helpers):
    """helpers: the shared builders of heroes.py (it imports this module, so they are handed over)."""
    hoo.register(helpers)

    def S(name, cat, kind, desc, gen, slot, fn, attach=None, excludes=()):
        ov.part(ov.style(name, cat, kind, desc, excludes), gen, slot, fn, attach)

    S("orc_cap", "clothes", "shell", "light leather cap with crossed seams", "Head", "headgear", orc_cap, "HatAttachment",
      ["Head.hair"])
    S("orc_topknot", "hair", "accessory", "bare head, crest, knot and short tail", "Head", "hair", orc_topknot, "HairAttachment")
    S("orc_mohawk", "hair", "accessory", "bare head with a spiked crest", "Head", "hair", orc_mohawk, "HairAttachment")
    S("leather_pauldron", "armour", "shell", "light leather shoulder pieces, both sides", "UpperArm", "armour",
      leather_pauldron)
    for st in SCARS:
        ov.BODY_STYLES["Head"][st] = (lambda st=st: scarred_head(st))
        ov.PREFITTED.add(("Head", st))


FACE_SLOT = {"slot": "face", "body": "Head", "group": "head", "options": [HEAD, *SCARS],
             "descriptions": {HEAD: "uncut skin", **{k: v[0] for k, v in SCARS.items()}}}
HEADGEAR_SLOT = {"slot": "headgear", "group": "head", "options": ["hero_helm", "orc_cap", "orc_topknot", "orc_mohawk", None],
                 "bulkCap": {"Head": 0.62}}
_CUIRASS = ("necklace_bone", "hero_mantle", "hero_plate", "hero_harness", None, "hero_bracers", "hero_kilt", "hero_tassets",
            "hero_belt")  # None: where the shoulder piece goes


def _cuirass(*shoulder):
    return [m for e in _CUIRASS for m in (shoulder if e is None else (e,))]


# One option = one coupled outfit: chest, mantle, shoulder pieces, forearms, belt and waist flaps. The pieces of different outfits
# never mix, so an outfit is budgeted as one unit. The lists keep the assembly order of the former single slots.
TORSO_SLOT = {
    "slot": "torso", "group": "torso",
    "sets": {"cuirass_horn": _cuirass("hero_pauldron:L"), "cuirass_leather": _cuirass("leather_pauldron"),
             "cuirass_open": _cuirass(), **hoo.SETS},
    "descriptions": {"cuirass_horn": "iron cuirass, fur mantle, one horned pauldron, kilt with tassets",
                     "cuirass_leather": "iron cuirass, fur mantle, leather shoulder pieces, kilt with tassets",
                     "cuirass_open": "iron cuirass, fur mantle, bare arms, kilt with tassets", **hoo.DESCRIPTIONS},
    "kitStyles": ["hero_pauldron", "leather_pauldron", *hoo.SHOULDERS],
    "bulkCap": {"UpperArm": 0.56}, "seatGap": 0.02}  # the hero pauldron rests 0.0194 studs above the deltoid
TORSO_SLOT["options"] = list(TORSO_SLOT["sets"])

# --------------------------------------------------------------------------- presets (plain data)
IRON = {"OrcV_Iron": "OrcV_Hero_Iron", "OrcV_IronDark": "OrcV_Hero_IronBlack", "OrcV_Gold": "OrcV_Bronze"}
PALETTES = {  # base material -> material; every garment takes its colours from here
    "soot": {**IRON, "OrcV_Leather": "OrcV_LeatherDark", "OrcV_Cloth_Dark": "OrcV_Paint_Black", "OrcV_Cloth_Red": "OrcV_Cloth_Red",
             "OrcV_Cloth_Rag": "OrcV_Cloth_Dark", "OrcV_Fur_Grey": "OrcV_Fur_Dark"},
    "rawhide": {**IRON, "OrcV_Cloth_Dark": "OrcV_LeatherDark", "OrcV_Cloth_Red": "OrcV_LeatherTan",
                "OrcV_Cloth_Rag": "OrcV_Cloth_Sack", "OrcV_Fur_Grey": "OrcV_Fur_Tawny"},
    "frost": {"OrcV_Iron": "OrcV_Steel", "OrcV_IronDark": "OrcV_IronDark", "OrcV_Gold": "OrcV_Steel",
              "OrcV_Cloth_Dark": "OrcV_Cloth_Dark", "OrcV_Cloth_Red": "OrcV_Cloth_Blue", "OrcV_Cloth_Rag": "OrcV_Cloth_Rag",
              "OrcV_Fur_Grey": "OrcV_Fur_White"},
    "bronze": {"OrcV_Iron": "OrcV_Bronze", "OrcV_IronDark": "OrcV_Hero_IronBlack", "OrcV_Cloth_Dark": "OrcV_LeatherDark",
               "OrcV_Cloth_Red": "OrcV_Cloth_Ochre", "OrcV_Cloth_Rag": "OrcV_LeatherTan", "OrcV_Fur_Grey": "OrcV_Fur_Dark"},
    "pit": {"OrcV_Iron": "OrcV_Rust", "OrcV_IronDark": "OrcV_Hero_IronBlack", "OrcV_Cloth_Dark": "OrcV_LeatherTan",
            "OrcV_Cloth_Red": "OrcV_Cloth_Sack", "OrcV_Cloth_Rag": "OrcV_Cloth_Dark", "OrcV_Leather": "OrcV_LeatherDark"},
    "verdigris": {"OrcV_Iron": "OrcV_Bronze", "OrcV_IronDark": "OrcV_Hero_IronBlack", "OrcV_Gold": "OrcV_Hero_IronBlack",
                  "OrcV_Cloth_Dark": "OrcV_LeatherDark", "OrcV_Cloth_Red": "OrcV_Cloth_Green", "OrcV_Cloth_Rag": "OrcV_LeatherTan"},
}
_BLACK, _GREY, _RED, _BROWN = "OrcV_Hair_Black", "OrcV_Hair_White", "OrcV_Hair_Red", "OrcV_Hair_Brown"
# id, name, weaponClass, weaponId, twoHanded, skin tone, palette, hair, headgear, face, torso, shins, footwear
ROWS = [
    ("orc_ironjaw_v1", "Ironjaw", "hammer", "HammerOrcMaul", True, "dark_moss", "soot", _BLACK, "hero_helm", "brute_scar_claw", "warlord", "hero_greaves", "boots"),
    ("orc_redcrest_v1", "Redcrest", "axe", "AxeOrcWar", True, "olive", "soot", _RED, "orc_mohawk", "brute_scar_slash", "bare_chains", "hero_greaves", "hero_boots"),
    ("orc_topknot_v1", "Knotted Reaver", "sword", "SwordOrcSlab", True, "brown_olive", "rawhide", _BLACK, "orc_topknot", "brute_scar_claw", "ring_fur", "hero_splints", "foot_wraps"),
    ("orc_pitfighter_v1", "Pit Fighter", "hammer", "HammerOrcMaul", True, "olive", "pit", _BLACK, None, "brute_scar_slash", "bare_chains", None, "foot_wraps"),
    ("orc_scout_v1", "Trail Scout", "axe", "AxeOrcWar", True, "brown_olive", "rawhide", _BROWN, "orc_cap", "brute", "cuirass_leather", "hero_splints", "hero_boots"),
    ("orc_frostfang_v1", "Frostfang", "axe", "AxeOrcWar", True, "dark_moss", "frost", _GREY, "orc_topknot", "brute", "ring_fur", "hero_splints", "boots"),
    ("orc_bronzeguard_v1", "Bronze Guard", "sword", "SwordOrcSlab", True, "brown_olive", "verdigris", _BLACK, "hero_helm", "brute_scar_slash", "warlord", "hero_greaves", "hero_boots"),
    ("orc_brawler_v1", "Bronze Brawler", "axe", "AxeOrcWar", True, "dark_moss", "bronze", _BLACK, "orc_mohawk", "brute_scar_claw", "cuirass_open", None, "boots"),
]


def preset_rows():
    out = []
    for pid, name, wclass, weapon, two, skin, pal, hair, headgear, face, torso, shins, footwear in ROWS:
        out.append({"id": pid, "name": name, "role": "hero", "weaponClass": wclass, "weaponId": weapon, "twoHanded": two,
                    "skin": skin, "palette": pal,
                    "recolor": fur.with_shades({**PALETTES[pal], "OrcV_Hair_Red": hair, "OrcV_Hair_Grey": hair}),
                    "body": {"Head": HEAD, "Hand": "hero_grip"},
                    "picks": {"headgear": headgear, "face": face, "torso": torso, "shins": shins, "footwear": footwear}})
    return out


# --------------------------------------------------------------------------- contact sheets
def render_sheets(insts, out_dir, threads, prefix="orc-variants", zoom=1.0, face_rows=0.50):
    """All presets side by side (front, rear, side, bent pose) and their heads in close-up, 4 x 2. zoom: factor on the margin of the full figures;
    face_rows: row distance of the close-ups (long beards need more)."""
    written = []
    for name, d, cols, step, only, size, margin, pose in (
            ("sheet", (0.35, -1, 0.10), 8, (0.98, 0.0), None, (3200, 760), 0.92, None),
            ("rear", (-0.35, 1, 0.10), 8, (0.98, 0.0), None, (3200, 760), 0.92, None),
            ("side", (1, 0, 0.10), 8, (0.80, 0.0), None, (3200, 860), 1.0, None),
            ("bent", (0.35, -1, 0.10), 8, (1.10, 0.0), None, (3200, 700), 1.02, vc.BENT_POSE),
            ("faces", (0.30, -1, 0.05), 4, (0.50, face_rows), "Head", (2400, 1240), 1.03, None)):
        col = bpy.data.collections.new("SHEET")
        bpy.context.scene.collection.children.link(col)
        right = (-Vector(d)).cross(Vector((0, 0, 1))).normalized()
        objs = []
        for k, i in enumerate(insts):
            r, q = divmod(k, cols)
            origin = Vector((0.0, 80.0, 0.0)) + right * (q * step[0]) + Vector((0, 0, -r * step[1]))
            mods = [m for m in i.mods if only is None or m.part == only]
            objs += [o for o, _m in vc.instantiate(i.id, mods, ov.RIG, i.scales, origin, col, prefix="SHEET", pose=pose,
                                                   overrides=ov.skin_overrides(i.recipe), base_lift=None if pose else i.lift).objs]
        bpy.context.view_layer.update()
        vc.set_render_visible(objs)
        lo, hi = vc.objs_bounds(objs)
        written.append(vc.render_ortho(f"{out_dir}/{prefix}-{name}.png", lo, hi, d, resolution=size, samples=40, threads=threads,
                                       margin=margin if only else margin * zoom))
        for o in objs:
            bpy.data.objects.remove(o)
        bpy.data.collections.remove(col)
    return written
