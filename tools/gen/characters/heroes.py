"""Selectable HERO presets (Eldoria), race-table driven. Slice 1: the ORC hero. Elf and dwarf are added as table rows.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/heroes.py -- \
    [--out assets/source/eldoria-race-heroes-v1.blend] [--specs assets/specs] \
    [--render assets/previews/race-heroes-v1] [--races orc] [--no-render] [--threads N] [--report-only]

What it does: reuses the orc variant assembly (orc_variants.py: module library, joint-chain instantiate, QA) and
the parametric hands (hands.py). A hero is one recipe of the variant kit plus
  - role "hero", weaponClass, weaponId (src/shared/Eldoria/WeaponDefs.luau); the weapon is NOT in the model,
  - hands from hands.py in the "grip" pose at scale 1: the RIGHT hand is hand_geo output unchanged, the LEFT hand is
    its mirror (both hold the two-handed weapon); hands bypass the per-part Fit and the Hand entry is omitted from
    the body-type scale table,
  - hero-only styles (helm, oversized pauldron) registered here, all other modules come from the variant kit.
QA is strict: orc_variants_baseline.txt (accepted findings of the enemy kit) is NOT consulted; any finding is an
error. Deterministic; refuses to overwrite an existing .blend. Studio fit is UNVERIFIED.
"""
import argparse
import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import hands  # noqa: E402
import orc_variants as ov  # noqa: E402
import variant_common as vc  # noqa: E402
from variant_common import ellipsoid, spike  # noqa: E402

REPO = vc.REPO
KIT_ID = "characters-race-heroes-v1"
SOURCE_REL = "assets/source/eldoria-race-heroes-v1.blend"
PREVIEW_REL = "assets/previews/race-heroes-v1"
M = ov.M

# triangle targets (project targets, not verified Roblox limits): per body part, per shell module, per character
vc.MAX_BODY_PART_TRIS, vc.MAX_SHELL_TRIS, vc.MAX_CHARACTER_TRIS = 2000, 1500, 30000

# dark iron without baked rust (the kit's Iron/IronDark are mapped onto these by recolour)
cc.PALETTE["OrcV_Hero_Iron"] = ((66, 68, 76), 0.5, 0.5)
cc.PALETTE["OrcV_Hero_IronBlack"] = ((34, 35, 40), 0.45, 0.55)


# --------------------------------------------------------------------------- hero-only styles
def _nasal(c, mat):
    """Rigid nasal bar: a straight faceted prism from the brow ridge that ends ABOVE the nose tip (never on it)."""
    ys = [0.12 - 0.02 * k for k in range(10)]
    pts = [(y, ov.front_hit(c, 0.0, y)) for y in ys]
    pts = [(y, h[0].z) for y, h in pts if h]
    if os.environ.get("HERO_DEBUG"):
        print("NOSE", [(round(y, 2), round(z, 2)) for y, z in pts])
    tip_y, _tip_z = min(pts, key=lambda p: p[1])
    y_top, y_end = 0.30, tip_y + 0.04
    zs = lambda y: (ov.front_hit(c, 0.0, y) or (Vector((0, 0, -0.5)),))[0].z  # noqa: E731
    gap, th, w = 0.06, 0.07, 0.06
    za, zb = zs(y_top) - gap, zs(y_end) - gap
    steps = max(3, int(abs(y_top - y_end) / 0.14) + 1)
    worst = 0.0
    for k in range(steps + 1):
        f = k / steps
        worst = max(worst, (za + (zb - za) * f) - (zs(y_top + (y_end - y_top) * f) - gap))
    za, zb = za - worst, zb - worst  # shift forward until every sample clears the face
    if os.environ.get('HERO_DEBUG'):
        print('NASAL', y_top, y_end, za, zb, steps, worst)
    rings = []
    for k in range(steps + 1):
        f = k / steps
        y, z = y_top + (y_end - y_top) * f, za + (zb - za) * f
        rings.append([Vector((x, y, z + dz)) for x, dz in ((-w, -th / 2), (w, -th / 2), (w, th / 2), (-w, th / 2))])
    vc.ring_loft(c.geo, rings, mat)


def hero_helm(c):
    """War-leader helm: iron bowl, brow ridge on the front arc only, side/back neck guard, nasal bar, crest."""
    I, D, B = M("Iron"), M("IronDark"), M("Bone")
    ov._helm_bowl(c, I, y0=0.2)
    for arc in ((-66, -6), (6, 66)):  # brow ridge, front arc only (the centre stays free for the nasal bar)
        c.wrap_noear(D, 0.18, 0.32, rows=3, arc=arc, cols=5, t=0.105, emb=0.05, dilate=2)
    c.wrap_noear(I, -0.3, 0.27, rows=5, arc=(62, 298), cols=14, t=0.085, emb=0.05,
                 shape=lambda y, a, r: r + 0.035 * vc.smoothstep(0.0, -0.3, y))  # side and back guard, straight hem
    _nasal(c, D)
    ellipsoid(c.geo, (0, 0.56, 0.02), (0.47, 0.16, 0.52), I, u=16, v=8)  # domed crown
    for k, (z, h) in enumerate(((-0.30, 0.30), (-0.15, 0.40), (0.0, 0.50), (0.15, 0.42), (0.30, 0.32))):
        spike(c.geo, (0, 0.66, z), (0, 0.66 + h, z + 0.07), 0.075, B, segs=6)


def hero_pauldron(c):
    """Oversized shoulder armour: three overlapping curved lames with rolled rims and large rivets, plus a horn."""
    I, D, B = M("Iron"), M("IronDark"), M("Bone")
    ox = c.outx

    def outer(a):
        return max(0.0, math.sin(math.radians(a)) * ox)

    def lame(y_top, y_bot, r_top, r_bot, extra):
        def shape(y, a, r):
            f = vc.smoothstep(y_top, y_bot, y)
            return r + r_top + (r_bot - r_top) * f + extra * outer(a) * f
        return shape

    specs = ((0.22, 0.64, 0.07, 0.20, 0.08), (-0.02, 0.34, 0.07, 0.26, 0.10), (-0.26, 0.10, 0.14, 0.34, 0.12))
    for k, (yb, yt, r0, r1, ex) in enumerate(specs):
        sh = lame(yt, yb, r0, r1, ex)
        c.wrap(I, yb, yt, rows=4, cols=16, t=0.09, emb=0.05, cap_top=(k == 0), shape=sh)
        if k:  # rolled rim at the lower edge of the lower lames
            c.wrap(D, yb - 0.03, yb + 0.05, rows=2, cols=16, t=0.13, emb=0.07, shape=sh, check=False)
    surf = vc.Surface(c.geo)
    for y in (0.29, 0.07, -0.17):  # three large rivets per lame, on the outer face
        for da in (-42, 0, 42):
            a = 90 * ox + da
            d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
            h = surf.ray(vc.pol(y, a, 3.0), -d)
            if h:
                p, n = h
                ellipsoid(c.geo, tuple(p + n * 0.01), (0.07, 0.07, 0.07), D, u=6, v=4)
    h = surf.ray((ox * 0.1, 3.0, 0.0), (0, -1, 0))
    if h:
        p, n = h
        spike(c.geo, p - n * 0.06, p + (n + Vector((ox * 0.5, 0.0, 0.0))).normalized() * 0.5, 0.11, B, segs=6)


def _mantle_hem(a):
    ra = math.radians(a)
    return -(0.05 + 0.10 * (0.5 + 0.5 * math.cos(14 * ra)) + 0.05 * (0.5 + 0.5 * math.sin(5 * ra + 0.7)))


def hero_mantle(c):
    """Fur mantle with a raised, strongly serrated hem (phase pi/2 so the teeth are sampled), fur tufts, extra clearance."""
    F, D = M("Fur_Grey"), M("Fur_Dark")

    def collar(y, a, r):
        return r * (1 - 0.32 * vc.smoothstep(0.30, 0.66, y)) + 0.05

    c.wrap(D, 0.16, 0.52, rows=5, cols=28, t=0.12, emb=0.08, dilate=1, shape=collar)  # straight underlayer
    c.wrap(F, 0.36, 0.66, rows=6, cols=28, t=0.19, emb=0.08, hem=_mantle_hem, dilate=1, shape=collar, check=False)
    surf = vc.Surface(c.geo)
    for k in range(0, 28, 2):
        a = k * 360 / 28
        if 70 < a < 110 or 250 < a < 290:
            continue
        y = 0.36 + _mantle_hem(a) + 0.06
        d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
        h = surf.ray(vc.pol(y, a, 3.0), -d)
        if h:
            p, n = h
            spike(c.geo, p - n * 0.05, p + Vector((0.0, -0.26, 0.0)) + n * 0.07, 0.075, F, segs=6)


def hero_plate(c):
    """Cuirass that follows the torso: breastplate over a lower lame, open sides, V-shaped lower edges (cell mask, so
    the checked region stays honest), rivets."""
    I, D = M("Iron"), M("IronDark")
    cos = lambda a: math.cos(math.radians(a))  # noqa: E731
    up = lambda a: 0.06 - 0.20 * max(0.0, cos(a)) ** 2 - 0.05 * max(0.0, -cos(a))  # noqa: E731
    lo = lambda a: -0.60 - 0.22 * max(0.0, cos(a)) ** 2 - 0.05 * max(0.0, -cos(a))  # noqa: E731
    open_side = lambda a: 76 < abs(ov.adiff(a, 0)) < 104  # noqa: E731
    c.wrap(I, -0.84, 0.14, rows=9, cols=22, t=0.07, emb=0.05, mask=lambda y, a: not open_side(a) and y > lo(a))
    c.wrap(I, -0.18, 0.50, rows=7, cols=24, t=0.11, emb=0.05, mask=lambda y, a: not open_side(a) and y > up(a),
           shape=lambda y, a, r: r + 0.02 * vc.smoothstep(0.5, 0.0, y))
    surf = vc.Surface(c.geo)
    for a, y in ((-70, 0.30), (-70, 0.08), (-70, -0.14), (70, 0.30), (70, 0.08), (70, -0.14)):  # rivets at the open sides
        d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
        h = surf.ray(vc.pol(y, a, 3.0), -d)
        if h:
            p, n = h
            ellipsoid(c.geo, tuple(p + n * 0.005), (0.05, 0.05, 0.05), D, u=6, v=4)


def _strap(c, ctrl, n, width, height, emb, mat):
    """Strap on the outermost surface, oriented by the radial direction (surface normals flip on plate edges)."""
    rings, pts = [], []
    for y, a in vc.interp_path(ctrl, n):
        rs = [c.surf.radius(y + dy, a) for dy in (-0.1, 0.0, 0.1)]
        rs = [r for r in rs if r]
        if rs:
            d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
            pts.append((vc.pol(y, a, max(rs)), d))
    for k, (p, d) in enumerate(pts):
        tg = (pts[min(k + 1, len(pts) - 1)][0] - pts[max(k - 1, 0)][0]).normalized()
        side = d.cross(tg).normalized() * width / 2
        rings.append([p + side + d * height, p - side + d * height, p - side - d * emb, p + side - d * emb])
    vc.ring_loft(c.geo, rings, mat)


def hero_harness(c):
    """Diagonal leather straps over the plate with a ring at the crossing (the sash slot of ut_harness)."""
    D, I = M("LeatherDark"), M("IronDark")
    _strap(c, [(0.18, -62), (-0.62, 62)], 16, 0.15, 0.055, 0.05, D)
    _strap(c, [(0.18, 62), (-0.62, -62)], 16, 0.15, 0.055, 0.05, D)
    r = c.surf.radius(-0.22, 0.0)
    if r:
        ov.pad(c.geo, vc.pol(-0.22, 0.0, r), Vector((0, 0, -1)), 0.15, 0.15, 0.1, 0.05, I)


def hero_belt(c):
    """Wide belt with a large bronze buckle and skull trophies."""
    L, G, D, B = M("Leather"), M("Gold"), M("IronDark"), M("Bone")
    c.wrap(L, -0.17, 0.16, rows=3, cols=28, t=0.085, emb=0.05)
    h = ov.front_hit(c, 0.0, 0.0)
    if h:
        ov.pad(c.geo, h[0], h[1], 0.27, 0.2, 0.22, 0.05, G)
        ov.pad(c.geo, h[0] + h[1] * 0.07, h[1], 0.13, 0.09, 0.2, 0.03, D)
    for x, z, y in ((0.66, -0.50, -0.36), (-0.66, -0.50, -0.30), (0.7, 0.45, -0.3)):
        ov.skull(c.geo, (x, y, z * 1.12 - 0.04), 1.0, B)


def hero_tassets(c):
    """Hanging iron plates over the kilt: three at the front, one at each hip (slot LowerTorso armour)."""
    I = M("Iron")
    flare = lambda y, a, r: r + 0.06 + 0.05 * vc.smoothstep(-0.2, -0.7, y)  # noqa: E731
    for arc in ((-66, -26), (-19, 19), (26, 66)):
        c.wrap(I, -0.62, -0.22, rows=4, arc=arc, cols=3, t=0.06, emb=0.04, shape=flare)
    for arc in ((62, 100), (-100, -62)):
        c.wrap(I, -0.54, -0.22, rows=4, arc=arc, cols=3, t=0.06, emb=0.04, shape=flare)


def hero_bracer(c):
    """Iron bracer tapering along the forearm: wide at the elbow end, snug at the wrist, rolled rims."""
    I, D = M("Iron"), M("IronDark")
    taper = lambda y, a, r: r + 0.01 + 0.025 * vc.smoothstep(-0.46, 0.14, y)  # noqa: E731
    c.wrap(I, -0.46, 0.14, rows=6, cols=16, t=0.07, emb=0.045, shape=taper)
    c.wrap(D, -0.49, -0.41, rows=2, cols=16, t=0.105, emb=0.06, shape=taper, check=False)


def hero_kilt(c):
    """War kilt: straight leather-trimmed hem, hangs on a fixed elliptical skirt (the radius below the waist does not
    follow the legs, which gave sheared hem quads)."""
    def shape(y, a, r):
        ra = math.radians(a)
        ell = 1.0 / math.sqrt((math.sin(ra) / 1.2) ** 2 + (math.cos(ra) / 0.6) ** 2)
        f = vc.smoothstep(-0.2, -0.45, y)
        return r * (1 - f) + (ell + 0.12 * vc.smoothstep(-0.2, -0.72, y)) * f

    for arc in ((-70, 70), (110, 250)):
        cols = max(4, int((arc[1] - arc[0]) / 11))
        c.wrap(M("Cloth_Red"), -0.72, 0.18, rows=7, arc=arc, cols=cols, t=0.07, emb=0.045, shape=shape, hem=lambda a: 0.0)
        c.wrap(M("LeatherDark"), -0.74, -0.64, rows=2, arc=arc, cols=cols, t=0.1, emb=0.05, shape=shape,
               hem=lambda a: 0.0, check=False)
    c.wrap(M("LeatherDark"), -0.15, 0.2, rows=3, cols=28, t=0.09, emb=0.05, check=False)


def hero_legs_upper(c):
    """Thigh trousers with real clearance (shape, not the unused grow argument)."""
    c.wrap(M("Cloth_Dark"), -0.66, 0.22, rows=5, cols=18, t=0.05, emb=0.04,
           shape=lambda y, a, r: r + 0.05 + 0.02 * vc.smoothstep(0.2, 0.64, y))


def hero_legs_lower(c):
    """Loose trouser leg tucked into the boots, with a wrapped band below the knee."""
    c.wrap(M("Cloth_Dark"), -0.6, 0.64, rows=6, cols=18, t=0.05, emb=0.04,
           shape=lambda y, a, r: r + 0.06 * vc.smoothstep(-0.5, -0.1, y),
           t_fn=lambda y, a: 0.012 + 0.038 * vc.smoothstep(-0.6, -0.2, y))  # snug at the ankle, tucked into the boots


def hero_greaves(c):
    """Shin plates over the boot top (front arc only)."""
    I, D = M("Iron"), M("IronDark")
    sh = lambda y, a, r: r + 0.02  # noqa: E731
    c.wrap(I, 0.24, 0.58, rows=5, cols=6, arc=(-60, 60), t=0.065, emb=0.045, shape=sh)


def register_hero_styles():
    def S(name, cat, desc, entries, excludes=()):
        st = ov.style(name, cat, "shell", desc, excludes)
        for gen, slot, fn, *att in entries:
            ov.part(st, gen, slot, fn, att[0] if att else None)

    S("hero_helm", "armour", "war-leader crested iron helm", [("Head", "headgear", hero_helm, "HatAttachment")],
      ["Head.hair"])
    S("hero_mantle", "clothes", "fur mantle over the shoulders (extra clearance)",
      [("UpperTorso", "cape", hero_mantle, "NeckAttachment")])
    S("hero_pauldron", "armour", "one oversized riveted iron pauldron with a bone horn",
      [("UpperArm", "armour", hero_pauldron)])
    S("hero_plate", "armour", "cuirass with lower lame, shaped edges and rivets", [("UpperTorso", "armour", hero_plate)])
    S("hero_harness", "armour", "diagonal leather straps with a ring", [("UpperTorso", "sash", hero_harness)])
    S("hero_belt", "trophy", "wide belt, large buckle, skull trophies", [("LowerTorso", "belt", hero_belt)])
    S("hero_tassets", "armour", "hanging iron tassets over the kilt", [("LowerTorso", "armour", hero_tassets)])
    S("hero_bracers", "armour", "tapered iron bracers", [("LowerArm", "armour", hero_bracer)])
    S("hero_kilt", "clothes", "war kilt with a straight trimmed hem", [("LowerTorso", "legwear", hero_kilt)])
    S("hero_legs", "clothes", "loose trousers with clearance",
      [("UpperLeg", "legwear", hero_legs_upper), ("LowerLeg", "legwear", hero_legs_lower)])
    S("hero_greaves", "armour", "iron shin plates over the boots", [("LowerLeg", "armour", hero_greaves)])


def hero_hand_builder(right):
    """Builder for ov.BODY_STYLES['Hand']['hero_grip']: returns the LEFT raw geo (ov.raw_geo mirrors it for the
    right hand), so Right = hand_geo output exactly and Left = mirrored_x of it."""
    return lambda: vc.Geo.adopt(right).mirrored_x()


# --------------------------------------------------------------------------- race table (slice 1: orc only)
RACES = {
    "orc": {
        "kit": ov,
        "hands": hands.RACES["orc"],
        "handPose": "grip",
        "register": register_hero_styles,
        "bodyType": "hero_orc",
        "bodyTable": {  # Hand omitted on purpose (hands live at scale 1)
            "Head": (1.04, 1.02, 1.04), "UpperTorso": (1.14, 1.06, 1.10), "LowerTorso": (1.10, 1.0, 1.08),
            "UpperArm": (1.18, 1.04, 1.18), "LowerArm": (1.06, 1.04, 1.06), "UpperLeg": (1.12, 1.04, 1.12),
            "LowerLeg": (1.08, 1.04, 1.08), "Foot": (1.08, 1.0, 1.10)},
        "presets": [{
            "id": "hero_orc_v1", "name": "Orc war-leader", "role": "hero", "weaponClass": "axe",
            "weaponId": "AxeOrcWar", "twoHanded": True, "skin": "olive",
            "recolor": {"OrcV_Iron": "OrcV_Hero_Iron", "OrcV_IronDark": "OrcV_Hero_IronBlack",
                        "OrcV_Cloth_Dark": "OrcV_LeatherDark", "OrcV_Cloth_Red": "OrcV_Leather",
                        "OrcV_Gold": "OrcV_Bronze", "OrcV_Cloth_Rag": "OrcV_LeatherTan",
                        "OrcV_Hair_Red": "OrcV_Hair_Black", "OrcV_Hair_Grey": "OrcV_Hair_Black",
                        "OrcV_Fur_Grey": "OrcV_Fur_Tawny"},
            "body": {"Head": "brute", "UpperTorso": "brute", "Hand": "hero_grip"},
            "mods": ["hero_helm", "tusks_short", "necklace_bone", "hero_mantle", "hero_plate",
                     "hero_harness", "hero_pauldron:L", "hero_bracers", "hero_kilt", "hero_tassets", "hero_belt",
                     "hero_legs", "hero_greaves", "boots"],
        }],
    },
}


# Explicit, heroes-only list (NOT orc_variants_baseline.txt): empty, every finding is an error.
ACCEPTED_KINDS = ()
ACCEPTED_NOTE = "none: every QA finding is an error"


def build_recipe(race, preset):
    rc = {"id": preset["id"], "name": preset["name"], "bodyType": race["bodyType"], "skin": preset["skin"],
          "recolor": preset["recolor"], "body": preset["body"], "mods": preset["mods"]}
    return rc


def rgb(name):
    return [int(v) for v in cc.PALETTE[name][0]]


def hand_checks(lib, right_hand, report_hash):
    """Right module == hand_geo output, left module == its mirror; hands carry no Fit."""
    errs = []
    r = lib.modules["body.RightHand.hero_grip"].geo
    left = lib.modules["body.LeftHand.hero_grip"].geo
    if hands.geo_hash(right_hand) != report_hash:
        errs.append("hand_geo output hash differs from the QA build")
    if [tuple(v) for v in r.verts] != [tuple(v) for v in right_hand.verts] or r.faces != right_hand.faces:
        errs.append("right hand module is not hand_geo output unchanged")
    mir = right_hand.mirrored_x()
    if [tuple(v) for v in left.verts] != [tuple(v) for v in mir.verts] or left.faces != mir.faces:
        errs.append("left hand module is not mirrored_x of the right hand")
    return errs


def render_hero(insts, lib, out_dir, threads):
    out = Path(out_dir)
    written = []
    for inst in insts:
        objs = [o for o, _m in inst.objs]
        plinth = vc.make_plinth(inst.origin, radius=0.6)
        bpy.context.view_layer.update()
        for view, d in (("front", (0, -1, 0.08)), ("side", (1, 0, 0.08)), ("rear", (0, 1, 0.08)),
                        ("three-quarter", (0.8, -1, 0.3))):
            vc.set_render_visible(objs + [plinth])
            lo, hi = vc.objs_bounds(objs + [plinth])
            written.append(vc.render_ortho(out / f"{inst.id}-{view}.png", lo, hi, d, resolution=(1500, 1500),
                                           samples=48, threads=threads, margin=1.08))
        hand_objs = [o for o, m in inst.objs if m.part in ("LeftHand", "RightHand", "LeftLowerArm", "RightLowerArm")]
        vc.set_render_visible(hand_objs)
        lo, hi = vc.objs_bounds(hand_objs)
        written.append(vc.render_ortho(out / f"{inst.id}-hands.png", lo, hi, (0.5, -1, -0.15), resolution=(1500, 1000),
                                       samples=48, threads=threads, margin=1.1))
        face_objs = [o for o, m in inst.objs if m.part == "Head"]
        vc.set_render_visible(face_objs)
        lo, hi = vc.objs_bounds(face_objs)
        written.append(vc.render_ortho(out / f"{inst.id}-face.png", lo, hi, (0.22, -1, 0.04), resolution=(1500, 1500),
                                       samples=48, threads=threads, margin=1.12))
        bpy.data.objects.remove(plinth)
    return written


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="heroes.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None, help="preview directory")
    p.add_argument("--races", default="orc")
    p.add_argument("--no-render", action="store_true")
    p.add_argument("--report-only", action="store_true", help="print QA errors and still render; saves nothing")
    p.add_argument("--threads", type=int, default=4)
    return p.parse_args(argv)


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    races = [r for r in args.races.split(",") if r]
    if races != ["orc"]:
        raise SystemExit("slice 1 builds the orc hero only")
    race = RACES["orc"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    # ---- hands (QA build once; the grip pose is hand_geo(P, "grip"))
    hand_rig, hand_report = hands.build_race(race["hands"])
    right_hand = hand_rig[race["handPose"]]
    errors = [f"hands: {e}" for e in hand_report["errors"]]
    # ---- kit hooks (default-preserving in orc_variants): hero tables replace the enemy tables in this process only
    race["register"]()
    ov.BODY_TYPES.clear()
    ov.BODY_TYPES[race["bodyType"]] = race["bodyTable"]
    assert "Hand" not in race["bodyTable"]
    ov.BODY_STYLES["Hand"]["hero_grip"] = hero_hand_builder(right_hand)
    ov.PREFITTED.add(("Hand", "hero_grip"))
    ov.KIT_ID, ov.SOURCE_REL = KIT_ID, SOURCE_REL
    ov.LIB_NAME, ov.VAR_NAME = "Eldoria | Race Heroes Modules", "Eldoria | Race Heroes"
    recipes = [build_recipe(race, p) for p in race["presets"]]
    errs = ov.validate_recipes(recipes)
    if errs:
        raise SystemExit("recipe validation failed:\n" + "\n".join(errs))
    fits = ov.build_fits()
    lib = ov.Library(fits)
    for rc in recipes:
        ov.resolve(rc, lib)
    errors += hand_checks(lib, right_hand, hand_report["poses"][race["handPose"]]["info"]["hash"])
    ov.create_library_objects(lib)
    errors += ov.module_qa(lib)
    import os
    if os.environ.get("HERO_DEBUG"):
        from variant_qa import needle_faces
        for mid, m in lib.modules.items():
            if m.kind != "body" and not mid.startswith(("necklace", "beard")):
                for fi, ln, asp in needle_faces(m.geo):
                    f = m.geo.faces[fi]
                    cen = sum((m.geo.verts[i] for i in f), Vector()) / len(f)
                    if "ellip" not in mid and fi % 1 == 0 and "NOPE" not in mid:
                        print("NEEDLE", mid[:22], round(ln, 2), asp, [[round(x, 2) for x in m.geo.verts[i]] for i in f])
    balls, ball_errors, ball_warnings = ov.joint_ball_qa(lib)
    errors += ball_errors
    insts, e2 = ov.assemble_all(lib, recipes)
    errors += e2
    poke, e3 = ov.variant_poke_qa(insts)
    errors += e3
    layer, e4 = ov.layer_qa(insts)
    errors += e4
    shape_errs, _rows = ov.module_shape_qa(lib)
    errors += shape_errs
    errors += ov.tone_selftest(insts)
    paths = cc.qa_paths()
    if paths:
        errors.append(f"absolute paths stored: {paths}")
    soft = [e for e in errors if any(k in e for k in ACCEPTED_KINDS)]
    errors = [e for e in errors if e not in soft]
    for i in insts:
        mats = sorted({n for o, _m in i.objs for n in vc.effective_material_names(o) if n})
        print(f"HERO {i.id} bodyType={i.recipe['bodyType']} tris={i.tris} height={ov.height_studs(i)} "
              f"materials({len(mats)})={mats}")
    for w in ball_warnings:
        print("WARN", w)
    for e in soft:
        print("ACCEPTED-FINDING", e)
    for e in errors:
        print("ERROR", e)
    qa = {"strict": True, "baselineNotUsed": "orc_variants_baseline.txt is not consulted for heroes; every finding "
          "is an error", "moduleErrors": [e for e in errors if "poke" not in e], "acceptedFindings": soft,
          "acceptedFindingsNote": ACCEPTED_NOTE, "pokeCheck": poke, "layerQa": layer,
          "pokeToleranceStuds": vc.POKE_TOL, "jointBalls": balls, "jointBallWarnings": ball_warnings,
          "handQa": {"race": race["hands"]["race"], "pose": race["handPose"], "errors": hand_report["errors"],
                     "warnings": hand_report["warnings"], "gripEnclosure": hand_report["poses"][race["handPose"]].get("gripEnclosure")},
          "triangleTotals": {i.id: i.tris for i in insts}}
    if errors and not args.report_only:
        raise SystemExit(f"QA failed: {len(errors)} errors")
    spec = None
    if not errors:
        spec = build_spec(lib, fits, recipes, insts, qa, race, hand_rig)
    if not args.report_only:
        out.parent.mkdir(parents=True, exist_ok=True)
        bpy.context.scene.render.filepath = "//"
        bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
        print(f"SAVED {out}")
        spec_path = Path(args.specs) / f"{KIT_ID}.json"
        vc.write_json(spec_path, spec)
        print(f"SPEC {spec_path}")
    if args.render and not args.no_render:
        for f in render_hero(insts, lib, str(Path(args.render).resolve()), args.threads):
            print("RENDER", f)


def build_spec(lib, fits, recipes, insts, qa, race, hand_rig):
    spec = ov.build_spec(lib, fits, recipes, insts, qa, None)
    used = {n.partition(":")[0] for rc in recipes for n in rc["mods"]}
    spec["id"] = KIT_ID
    spec["category"] = "character-variants"
    spec["description"] = ("Selectable hero presets on the 15-part R15 rig (slice 1: orc war-leader). Each preset is a "
                           "recipe of the orc variant module kit plus role, weaponClass and weaponId; the weapon is "
                           "not part of the model. DRAFT generator output, not production art; unverified in Studio.")
    spec["source"] = SOURCE_REL
    spec["generator"] = ("tools/gen/characters/heroes.py (+ orc_variants.py, variant_common.py, hands.py)")
    spec["provenance"] = ("procedural (no external mesh or texture); body from orc_body.py via orc_variants.py, hands "
                          "from hands.py")
    spec["styles"] = {k: v for k, v in spec["styles"].items() if k in used}
    spec["skinTones"] = {t: v for t, v in spec["skinTones"].items() if t in {r["skin"] for r in recipes}}
    spec["unverified"] = spec["unverified"] + ["weapon attachment: grip pose assumes the WeaponGrips pitch -70 axe "
                                              "grip, never tried with a Tool in Studio", "arm pose: neutral rig "
                                              "pose, the arms do not hold a weapon in the model"]
    rig_grip = {s: [round(float(x), 4) for x in vc.Rig(REPO / ov.RIG_REL).att(f"{s}Hand", f"{s}GripAttachment")]
                for s in ("Left", "Right")}
    for rec, inst, rc in zip(spec["recipes"], insts, recipes):
        preset = next(p for p in race["presets"] if p["id"] == rc["id"])
        lo, hi = vc.objs_bounds([o for o, _m in inst.objs])
        rec.update({
            "role": preset["role"], "weaponClass": preset["weaponClass"], "weaponId": preset["weaponId"],
            "twoHanded": preset["twoHanded"], "weaponInModel": False,
            "hands": {"pose": race["handPose"], "generator": "hands.py hand_geo", "scaleApplied": [1, 1, 1],
                      "fit": "bypassed (orc_variants.PREFITTED)", "right": "hand_geo output unchanged",
                      "left": "mirrored_x of the right hand", "skinMaterial": "Orc_Body_Skin (mapped to the preset skin tone)"},
            "attachments": {"weaponGrip": rig_grip, "weaponGripNote": "WeaponGrips axe grip, hand-local; the weapon "
                            "is attached at runtime", "moduleAttachments": {m.id: m.attach for m in inst.mods if m.attach}},
            "sizes": {"heightStuds": rec["heightStuds"], "bboxSizeStuds": vc.r4((hi - lo) / cc.STUD_M),
                      "bodyTypeScalesByPart": {p: vc.r4(inst.scales[p], 3) for p in vc.PARTS}},
            "colours": {"skinTone": {"name": rc["skin"], "skin": rgb(f"OrcV_Skin_{rc['skin']}"),
                                     "skinDark": rgb(f"OrcV_SkinDark_{rc['skin']}")},
                        "recolor": {k: {"to": v, "srgb": rgb(v)} for k, v in rc["recolor"].items()},
                        "materialsUsed": sorted({n for o, _m in inst.objs for n in vc.effective_material_names(o) if n})},
        })
    return spec


if __name__ == "__main__":
    main()
