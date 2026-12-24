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
  - hero-only styles (helm, oversized pauldron) registered here, all other modules come from the variant kit,
  - the BODY (14 non-hand parts, race head kept) is hero_body.py: rounder and slimmer than the enemy body, authored at
    final size (body X/Z scales 1.0, head 1.04), own pivots through HeroRig (assigned to ov.RIG and patched into
    ob.att in this process only), strict joint coverage check per part. The enemy kit does not use any of it.
QA is strict: orc_variants_baseline.txt (accepted findings of the enemy kit) is NOT consulted; any finding that is not
a named, capped entry of ACCEPTED_FINDINGS / UNRESOLVED_FAILURES (heroes.py) is an error. Deterministic; refuses to overwrite an existing .blend. Studio fit is UNVERIFIED.
"""
import argparse
import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import hands  # noqa: E402
import hero_body as hbd  # noqa: E402
import orc_body as ob  # noqa: E402
import orc_variants as ov  # noqa: E402
import variant_common as vc  # noqa: E402
import variant_qa as vc_qa  # noqa: E402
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


PAULDRON_CROWN = 0.12  # studs the first lame extends above its shape top (0.74 -> 0.86, above the arm top 0.80)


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

    specs = ((0.22, 0.74, 0.07, 0.20, 0.08), (-0.02, 0.34, 0.07, 0.26, 0.10), (-0.26, 0.10, 0.14, 0.34, 0.12))
    for k, (yb, yt, r0, r1, ex) in enumerate(specs):
        sh = lame(yt, yb, r0, r1, ex)
        # the top lame runs 0.12 above its shape top so it (and its declared region, which the poke check honours up
        # to y1 when capped) covers the dome of the upper arm (arm top y 0.80) instead of stopping at 0.74
        c.wrap(I, yb, yt + (PAULDRON_CROWN if k == 0 else 0.0), rows=4 + (1 if k == 0 else 0), cols=16, t=0.09,
               emb=0.05, cap_top=(k == 0), shape=sh)
        if k:  # rolled rim at the lower edge of the lower lames
            c.wrap(D, yb - 0.03, yb + 0.05, rows=2, cols=16, t=0.13, emb=0.07, shape=sh, check=False)
    for reg in c.regions:  # the torso side is covered by the torso/mantle layers, not claimed by the pauldron
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0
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
    return -(0.05 + 0.055 * (0.5 + 0.5 * math.cos(14 * ra)) + 0.025 * (0.5 + 0.5 * math.sin(5 * ra + 0.7)))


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
            spike(c.geo, p - n * 0.05, p + Vector((0.0, -0.26, 0.0)) + n * 0.07, 0.09, F, segs=6)


# --------------------------------------------------------------------------- shared garment helpers
def _cos3(a):
    return abs(math.cos(math.radians(a))) ** 3


def _sin2(a):
    return math.sin(math.radians(a)) ** 2


def curved_wrap(c, mat, y0, y1, hem=None, top=None, **kw):
    """c.wrap with ragged/curved edges whose declared coverage uses the SAME hem/top functions (set after the wrap, so
    the region mask can never disagree with the geometry). No cells are dropped by a mask."""
    reg = c.wrap(mat, y0, y1, hem=hem, top=top, **kw)
    reg["mask"] = lambda y, a: (y0 + (hem(a) if hem else 0.0)) <= y <= (y1 + (top(a) if top else 0.0))
    return reg


def tapered_plate(c, mat, y0, y1, half, centre=0.0, rows=7, cols=10, t=0.06, emb=0.045, shape=None, bot=None):
    """Plate whose angular width narrows with height (vc.grid_solid, no 360 wrap): half(v) = half angle in degrees at
    the normalised height v (0 = lower edge, 1 = upper edge); bot(u) offsets the lower edge by u = -1..1 across the
    plate (curved lower edge, zero at the top). Radii come from the layered body surface (3x3 max filter), so
    fit_shell has nothing to push. The declared region is the plate's own taper (the QA samples +-8 deg / +-0.06 studs around each vertex)."""
    bot = bot or (lambda u: 0.0)
    ys, angs = [], []
    for i in range(rows):
        v = i / (rows - 1)
        h = half(v)
        ys.append([y0 + bot(-1 + 2 * j / cols) * (1 - v) + (y1 - y0 - 0.0) * v for j in range(cols + 1)])
        angs.append([centre - h + 2 * h * j / cols for j in range(cols + 1)])
    rad = [[c.surf.radius(ys[i][j], angs[i][j]) for j in range(cols + 1)] for i in range(rows)]
    known = [r for row in rad for r in row if r]
    fall = max(known) if known else 0.4
    for i in range(rows):
        for j in range(cols + 1):
            if rad[i][j] is None:
                near = [rad[ii][j] for ii in range(rows) if rad[ii][j]]
                rad[i][j] = min(near, key=lambda r: abs(r - fall)) if near else fall
    src = [row[:] for row in rad]
    for i in range(rows):
        for j in range(cols + 1):
            rad[i][j] = max(src[ii][jj] for ii in range(max(0, i - 1), min(rows, i + 2))
                            for jj in range(max(0, j - 1), min(cols + 1, j + 2)))
    O = [[vc.pol(ys[i][j], angs[i][j], rad[i][j] + t + (shape(ys[i][j], angs[i][j], rad[i][j]) if shape else 0.0))
          for j in range(cols + 1)] for i in range(rows)]
    I = [[vc.pol(ys[i][j], angs[i][j], rad[i][j] - emb) for j in range(cols + 1)] for i in range(rows)]
    vc.grid_solid(c.geo, mat, O, I)
    hmax = max(half(k / (rows - 1)) for k in range(rows))

    def mask(y, a):
        v = (y - y0) / (y1 - y0)
        return y >= y0 and abs(ov.adiff(a, centre)) <= half(min(1.0, max(0.0, v)))

    c.regions.append({"y0": y0 + min(0.0, bot(-1.0), bot(1.0)), "y1": y1, "arc": [centre - hmax, centre + hmax],
                      "cx": 0.0, "cz": 0.0, "capTop": False, "capBottom": False, "mask": mask})


# --------------------------------------------------------------------------- garments
def hero_plate(c):
    """Cuirass over the torso, sized from the proportion table (chest 0.30 half width 0.95, waist -0.85): breast and
    back plates over a lower lame, open sides, smooth curved top (arm holes) and curved lower edges."""
    I, D = M("Iron"), M("IronDark")
    for arc in ((-72, 72), (108, 252)):
        cols = 10
        curved_wrap(c, I, -0.86, 0.14, rows=5, cols=cols, arc=arc, t=0.07, emb=0.05,
                    hem=lambda a: -0.10 * _cos3(a))
        curved_wrap(c, I, -0.18, 0.52, rows=7, cols=cols + 2, arc=arc, t=0.11, emb=0.05, dilate=1,
                    hem=lambda a: -0.20 * _cos3(a), top=lambda a: -0.30 * _sin2(a),
                    shape=lambda y, a, r: r + 0.02 * vc.smoothstep(0.5, 0.0, y))
    surf = vc.Surface(c.geo)
    for a, y in ((-70, 0.16), (-70, -0.04), (-70, -0.24), (70, 0.16), (70, -0.04), (70, -0.24)):  # rivets at the open sides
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
    _strap(c, [(0.12, -40), (-0.42, 40)], 16, 0.15, 0.055, 0.05, D)
    _strap(c, [(0.12, 40), (-0.42, -40)], 16, 0.15, 0.055, 0.05, D)
    r = c.surf.radius(-0.15, 0.0)
    if r:
        ov.pad(c.geo, vc.pol(-0.15, 0.0, r), Vector((0, 0, -1)), 0.15, 0.15, 0.1, 0.05, I)


def hero_belt(c):
    """Wide belt, thinner at the sides (the forearms hang 0.05 studs from the hips), large bronze buckle and skull
    trophies hung from it at angles on the worn surface."""
    L, G, D, B = M("Leather"), M("Gold"), M("IronDark"), M("Bone")
    c.wrap(L, -0.17, 0.16, rows=3, cols=28, t=0.085, emb=0.05, t_fn=lambda y, a: 0.095 - 0.060 * _sin2(a))
    h = ov.front_hit(c, 0.0, 0.0)
    if h:
        ov.pad(c.geo, h[0], h[1], 0.27, 0.2, 0.22, 0.05, G)
        ov.pad(c.geo, h[0] + h[1] * 0.07, h[1], 0.13, 0.09, 0.2, 0.03, D)
    for a, y in ((50, -0.36), (-50, -0.30), (136, -0.34)):
        r = c.surf.radius(y, a)
        if r:
            p = vc.pol(y, a, r + 0.05)
            ov.skull(c.geo, (p.x, p.y, p.z), 0.9, B)


def hero_tassets(c):
    """Three tapered iron plates hang over the front of the kilt (no side plates: the forearms hang there)."""
    I = M("Iron")
    flare = lambda y, a, r: 0.05 + 0.04 * vc.smoothstep(-0.2, -0.7, y)  # noqa: E731
    for cen, w in ((-46, 22), (0, 22), (46, 22)):
        tapered_plate(c, I, -0.66, -0.20, lambda v, w=w: w * (0.55 + 0.45 * v), centre=cen, rows=5, cols=3, t=0.05,
                      emb=0.04, shape=flare, bot=lambda u: -0.07 * (1 - u * u))


def hero_bracer(c):
    """Iron vambrace tapering from the elbow end to the wrist, rolled rims."""
    I, D = M("Iron"), M("IronDark")
    taper = lambda y, a, r: r + 0.005 + 0.03 * vc.smoothstep(-0.46, 0.14, y)  # noqa: E731
    inward = -90.0 * c.outx  # the torso side of the forearm hangs 0.05 studs from the hip: open vambrace, 280 deg
    arc = (inward + 40.0, inward + 320.0)
    c.wrap(I, -0.46, 0.14, rows=6, cols=14, arc=arc, t=0.05, emb=0.045, shape=taper)
    c.wrap(D, -0.49, -0.41, rows=2, cols=14, arc=arc, t=0.075, emb=0.06, shape=taper, check=False)
    c.wrap(D, 0.08, 0.16, rows=2, cols=14, arc=arc, t=0.075, emb=0.06, shape=taper, check=False)


def hero_kilt(c):
    """War kilt: front and back panels on a fixed elliptical skirt (half width 0.90 at the hem, below the thigh
    clearance of the trousers), open slits over the legs' sides, straight leather-trimmed hem. The kilt is a cloth
    layer above the trousers, so the fit pushes it clear of the legs."""
    def shape(y, a, r):
        ra = math.radians(a)
        ell = 1.0 / math.sqrt((math.sin(ra) / 0.90) ** 2 + (math.cos(ra) / 0.60) ** 2)
        f = vc.smoothstep(-0.2, -0.45, y)
        return r * (1 - f) + (ell + 0.05 * vc.smoothstep(-0.2, -0.72, y)) * f

    for arc in ((-68, 68), (112, 248)):
        cols = max(4, int((arc[1] - arc[0]) / 10))
        c.wrap(M("Cloth_Red"), -0.72, 0.18, rows=7, arc=arc, cols=cols, t=0.06, emb=0.045, shape=shape)
        c.wrap(M("LeatherDark"), -0.74, -0.64, rows=2, arc=arc, cols=cols, t=0.085, emb=0.05, shape=shape, check=False)
    c.wrap(M("LeatherDark"), -0.15, 0.2, rows=3, cols=28, t=0.07, emb=0.05, check=False,
           t_fn=lambda y, a: 0.07 - 0.05 * _sin2(a))


def hero_legs_upper(c):
    """Thigh trousers, at most 0.06 studs off the thigh per side (shape + thickness)."""
    c.wrap(M("Cloth_Dark"), -0.66, 0.22, rows=5, cols=18, t=0.03, emb=0.04,
           shape=lambda y, a, r: r + 0.02 + 0.005 * vc.smoothstep(0.2, 0.64, y))


def hero_legs_lower(c):
    """Loose trouser leg tucked into the boots, at most 0.06 studs off the shin (0.02 shape + 0.03 thickness)."""
    c.wrap(M("Cloth_Dark"), -0.6, 0.64, rows=6, cols=18, t=0.03, emb=0.04,
           shape=lambda y, a, r: r + 0.02 * vc.smoothstep(-0.5, -0.1, y),
           t_fn=lambda y, a: 0.012 + 0.018 * vc.smoothstep(-0.6, -0.2, y))


def hero_greaves(c):
    """Tapered shin plate (wide below the knee, narrow at the ankle, curved lower edge) over the boot shaft, plus a
    knee plate centred on y 0.413 (the knee target row of the proportion table)."""
    I, D = M("Iron"), M("IronDark")
    tapered_plate(c, I, -0.45, 0.38, lambda v: 40 + 24 * vc.smoothstep(0.0, 0.9, v), rows=9, cols=12, t=0.06, emb=0.045,
                  shape=lambda y, a, r: 0.015, bot=lambda u: -0.07 * u * u)
    h = ov.front_hit(c, 0.0, 0.413)
    if h:
        ov.pad(c.geo, h[0], h[1], 0.30, 0.25, 0.05, 0.07, D)
        ov.pad(c.geo, h[0] + h[1] * 0.03, h[1], 0.25, 0.20, 0.11, 0.05, I)


def hero_boot_leg(c):
    """Hero boot shaft: plain leather with a rolled leather cuff (no fur cuff; the shared boots keep theirs)."""
    L, D = M("Leather"), M("LeatherDark")
    c.wrap(L, -0.64, 0.0, rows=6, cols=18, t=0.06, emb=0.045)
    c.wrap(D, -0.06, 0.02, rows=2, cols=18, t=0.085, emb=0.05, check=False)


def hero_boot_foot(c):
    c.wrap(M("Leather"), -0.156, 0.12, rows=6, cols=26, t=0.07, emb=0.045, cz=-0.12, dilate=2)
    c.wrap(M("LeatherDark"), -0.156, -0.09, rows=2, cols=26, t=0.09, emb=0.05, check=False, cz=-0.12, dilate=2)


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
    S("hero_plate", "armour", "cuirass with lower lame, curved edges and rivets", [("UpperTorso", "armour", hero_plate)])
    S("hero_harness", "armour", "diagonal leather straps with a ring", [("UpperTorso", "sash", hero_harness)])
    S("hero_belt", "trophy", "wide belt, large buckle, skull trophies", [("LowerTorso", "belt", hero_belt)])
    S("hero_tassets", "armour", "three tapered iron tassets over the kilt", [("LowerTorso", "armour", hero_tassets)])
    S("hero_bracers", "armour", "tapered iron vambraces", [("LowerArm", "armour", hero_bracer)])
    S("hero_kilt", "clothes", "war kilt with side slits and a straight trimmed hem", [("LowerTorso", "cloth", hero_kilt)])
    S("hero_legs", "clothes", "close trousers (0.06 studs clearance)",
      [("UpperLeg", "legwear", hero_legs_upper), ("LowerLeg", "legwear", hero_legs_lower)])
    S("hero_greaves", "armour", "tapered iron shin plates and knee plate", [("LowerLeg", "armour", hero_greaves)])
    S("hero_boots", "clothes", "leather boots with a rolled cuff, no fur",
      [("LowerLeg", "footwear", hero_boot_leg), ("Foot", "footwear", hero_boot_foot)])


def _world_tree(inst, m):
    mat, sc = inst.cf[m.part], inst.scales[m.part]
    verts = [mat @ vc.vmul(sc, v) for v in m.geo.verts]
    from mathutils.bvhtree import BVHTree
    return verts, BVHTree.FromPolygons([tuple(v) for v in verts], [tuple(f) for f in m.geo.faces])


# Shell pairs on DIFFERENT body parts that really overlap in the standing and/or bent pose and are meant to: style pair ->
# (cap on triangle-pair overlaps per module pair, reason). Anything else that overlaps is an error; an entry that never
# overlaps in either pose is stale and is an error too. Filled from the measured overlaps (report-only prints them).
_RIGID = "rigid pieces without joint relief or cloth simulation"
CROSS_OK = {frozenset(k): v for k, v in {
    ("necklace_bone", "hero_pauldron"): (40, "bone pendants hang on the shoulder where the inner pauldron lame sits"),
    ("necklace_bone", "hero_bracers"): (60, f"bent elbow: the forearm bracer swings into the hanging pendants ({_RIGID})"),
    ("hero_mantle", "hero_pauldron"): (340, "the pauldron is worn over the fur mantle; its inner lames embed in the fur"),
    ("hero_mantle", "hero_bracers"): (40, f"bent elbow: the bracer swings into the mantle hem ({_RIGID})"),
    ("hero_plate", "hero_pauldron"): (400, "pauldron lames overlap the cuirass top at the arm hole by design"),
    ("hero_plate", "hero_kilt"): (230, "the kilt waist band lies under the cuirass lower lame"),
    ("hero_plate", "hero_belt"): (40, "the belt is worn over the cuirass lower edge"),
    ("hero_pauldron", "hero_bracers"): (100, f"bent elbow: the bracer swings into the pauldron lames ({_RIGID})"),
    ("hero_kilt", "hero_legs"): (160, f"the kilt is a rigid cloth panel over the thighs; hip flexion moves the thigh "
                                      f"into it ({_RIGID})"),
    ("hero_tassets", "hero_legs"): (100, f"KNOWN LIMITATION (trousers pierce the tassets in the bent pose): rigid "
                                         f"tassets hang over the front of the thighs and a 45 degree hip flexion moves "
                                         f"the thigh into them; no articulated tasset or skinning ({_RIGID})"),
    ("hero_belt", "hero_legs"): (50, f"bent hip: the thigh top moves into the belt skull trophies ({_RIGID})"),
    ("hero_legs", "hero_greaves"): (180, "the greave knee plate overlaps the trouser leg at the knee by design"),
    ("hero_legs", "hero_boots"): (25, "the trouser leg is tucked into the boot cuff"),
}.items()}


def _cross_poses(insts):
    """Standing (the assembled instance) and bent (vc.BENT_POSE joint chain, same scales) pose stand-ins."""
    from types import SimpleNamespace
    out = []
    for inst in insts:
        out.append(("standing", inst))
        out.append(("bent", SimpleNamespace(id=inst.id, mods=inst.mods, scales=inst.scales,
                                            cf=vc.chain_cframes(ov.RIG, inst.scales, vc.BENT_POSE))))
    return out


def hero_cross_qa(insts, report=False):
    """Shell-vs-shell overlap across DIFFERENT body parts (the layer QA only compares a garment with the layers below it on
    the same or an adjacent part), in the standing AND the bent pose. Returns (errors, record). Pairs of different styles
    overlap only when listed in CROSS_OK, within the listed cap per module pair; pairs of the SAME style on adjacent parts
    (trouser leg halves, boot shaft and foot, bracer/greave joints) are not judged here but their overlaps are recorded."""
    errors = []
    rec = {"poses": ["standing", "bent"], "overlaps": [], "skippedSameStyle": [], "unused": []}
    seen = set()
    for pose, inst in _cross_poses(insts):
        shells = [(m, *_world_tree(inst, m)) for m in inst.mods if m.kind != "body"]
        for i, (a, va, ta) in enumerate(shells):
            for b, vb, tb in shells[i + 1:]:
                if a.part == b.part:
                    continue
                n = len(ta.overlap(tb))
                if report and n:
                    print("CROSS", pose, a.id[:30], b.id[:30], "overlap", n)
                if not n:
                    continue
                pair = frozenset((a.style, b.style))
                row = {"pose": pose, "styles": sorted(pair), "parts": sorted((a.part, b.part)), "triangles": n}
                if a.style == b.style:
                    rec["skippedSameStyle"].append(row)
                    continue
                ok = CROSS_OK.get(pair)
                seen.add(pair)
                if ok is None:
                    errors.append(f"{inst.id} ({pose}): {a.id} intersects {b.id} ({n} triangle pairs, not in CROSS_OK)")
                elif n > ok[0]:
                    errors.append(f"{inst.id} ({pose}): {a.id} / {b.id} overlap {n} triangle pairs > cap {ok[0]}")
                row["cap"] = None if ok is None else ok[0]
                rec["overlaps"].append(row)
    for pair in sorted(CROSS_OK, key=sorted):
        if pair not in seen:
            rec["unused"].append(sorted(pair))
            errors.append(f"CROSS_OK entry {sorted(pair)} never overlaps (standing or bent): remove it")
    rec["allowed"] = [{"styles": sorted(p), "capPerModulePair": v[0], "reason": v[1]}
                      for p, v in sorted(CROSS_OK.items(), key=lambda kv: sorted(kv[0]))]
    return errors, rec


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
        "proportions": "orc",  # hero_body.PROPORTIONS row: rounder, slimmer body, authored at final size
        "bodyTable": {  # Hand omitted on purpose (hands live at scale 1); body parts are authored at final size
            gen: hbd.PROPORTIONS["orc"]["bodyScale"].get(gen, (1.0, 1.0, 1.0))
            for gen in ("Head", "UpperTorso", "LowerTorso", "UpperArm", "LowerArm", "UpperLeg", "LowerLeg", "Foot")},
        "presets": [{
            "id": "hero_orc_v1", "name": "Orc war-leader", "role": "hero", "weaponClass": "axe",
            "weaponId": "AxeOrcWar", "twoHanded": True, "skin": "olive",
            "recolor": {"OrcV_Iron": "OrcV_Hero_Iron", "OrcV_IronDark": "OrcV_Hero_IronBlack",
                        "OrcV_Cloth_Dark": "OrcV_LeatherDark", "OrcV_Cloth_Red": "OrcV_Leather",
                        "OrcV_Gold": "OrcV_Bronze", "OrcV_Cloth_Rag": "OrcV_LeatherTan",
                        "OrcV_Hair_Red": "OrcV_Hair_Black", "OrcV_Hair_Grey": "OrcV_Hair_Black",
                        "OrcV_Fur_Grey": "OrcV_Fur_Tawny"},
            "body": {"Head": "brute", "Hand": "hero_grip"},  # the other parts get the hero_body style
            "mods": ["hero_helm", "tusks_short", "necklace_bone", "hero_mantle", "hero_plate",
                     "hero_harness", "hero_pauldron:L", "hero_bracers", "hero_kilt", "hero_tassets", "hero_belt",
                     "hero_legs", "hero_greaves", "hero_boots"],
        }],
    },
}


# Explicit, heroes-only, named and capped findings (NOT orc_variants_baseline.txt). A finding is accepted only when it
# matches module + attachment + radius + sample count exactly and its outside count stays within maxOutside; everything
# else is an error. The hand wrist ball is the kit's 0.2 half ball (orc_body.JOINT_BALLS-style), which the orc hand does
# not contain: hands.py (scale 1, authored for the orc wrist) checks its own wrist_ball_r 0.12 half ball and passes it.
_WRIST_REASON = ("orc-specific: the orc hand is built around a wrist ball of r 0.12 (hands.py wrist_ball_r), which "
                 "hands.py's own check contains (handQa.ownWristBall, 0 outside); the shared 0.2 half ball is wider "
                 "than the orc wrist, so the hand does not contain it. Hands stay at scale 1, so it is not changed.")
ACCEPTED_FINDINGS = [
    {"id": "orc-hand-wrist-ball-left", "kind": "jointBall", "module": "body.LeftHand.hero_grip",
     "attachment": "LeftWristRigAttachment", "radius": 0.2, "mode": "half-Y", "samples": 76, "maxOutside": 41,
     "reason": _WRIST_REASON},
    {"id": "orc-hand-wrist-ball-right", "kind": "jointBall", "module": "body.RightHand.hero_grip",
     "attachment": "RightWristRigAttachment", "radius": 0.2, "mode": "half-Y", "samples": 76, "maxOutside": 37,
     "reason": _WRIST_REASON},
]
# Failures that could not be fixed in this slice: named, capped, listed in the spec as unresolved (never dropped).
_SHOULDER_REASON = ("UNRESOLVED: the hero shoulder pivot (kept) sits at x 1.08, y 0.42 in the upper torso frame; the "
                    "kit's 0.15 half ball reaches down to y 0.27 and out to x 1.07, but the chest target row pins "
                    "the torso at half width 0.95 at y 0.30. The torso is widened to 1.12 at y 0.45 (shoulder row) "
                    "so the upper part is covered; the part of the ball below y 0.35 stays outside and the arm "
                    "joint relies on the 0.22 ball of the upper arm there.")
UNRESOLVED_FAILURES = [
    {"id": "orc-torso-shoulder-ball-left", "kind": "jointBall", "module": "body.UpperTorso.hero_orc",
     "attachment": "LeftShoulderRigAttachment", "radius": 0.15, "mode": "half+X", "samples": 76, "maxOutside": 19,
     "reason": _SHOULDER_REASON},
    {"id": "orc-torso-shoulder-ball-right", "kind": "jointBall", "module": "body.UpperTorso.hero_orc",
     "attachment": "RightShoulderRigAttachment", "radius": 0.15, "mode": "half-X", "samples": 76, "maxOutside": 19,
     "reason": _SHOULDER_REASON},
]
ACCEPTED_NOTE = ("only the named, capped findings in qa.acceptedFindings (orc hand wrist ball); every other finding "
                 "is an error")


def build_recipe(race, preset, bare=False):
    body = {gen: hbd.style_name(race["proportions"]) for gen in hbd.BUILDERS}
    body.update(preset["body"])
    rc = {"id": preset["id"] + ("_bare" if bare else ""), "name": preset["name"], "bodyType": race["bodyType"],
          "skin": preset["skin"], "recolor": preset["recolor"], "body": body, "mods": [] if bare else preset["mods"]}
    return rc


class HeroRig(vc.Rig):
    """Reference rig plus the hero pivot offsets (human_body.PIVOT_OFFSETS style). Wrist and grip are untouched."""

    def __init__(self, base, offsets):
        self.path, self.data, self.offsets = base.path, base.data, offsets

    def att(self, part, name):
        return super().att(part, name) + Vector(self.offsets.get((part, name), (0.0, 0.0, 0.0)))

    def attachments(self, part):
        out = {k: list(v) for k, v in self.data["parts"][part]["attachments"].items()}
        for (p, name), o in self.offsets.items():
            if p == part and name in out:
                out[name] = [out[name][i] + o[i] if i < 3 else out[name][i] for i in range(len(out[name]))]
        return out


_ORIG_ATT = ob.att


def install_hero_rig(race_key):
    """Heroes process only: ov.RIG becomes the hero rig and orc_body.att (read by check_joint_balls) follows it."""
    off = hbd.pivot_offsets(race_key)
    ov.RIG = HeroRig(ov.RIG, off)
    ob.att = lambda part, name: _ORIG_ATT(part, name) + Vector(off.get((part, name), (0.0, 0.0, 0.0)))


def register_hero_body(race_key):
    st = hbd.style_name(race_key)
    for gen, fn in hbd.BUILDERS.items():
        ov.BODY_STYLES[gen][st] = (lambda fn=fn: fn(race_key))
        ov.PREFITTED.add((gen, st))  # authored at final size in the reference part frame: no fit transform


def _named(entries, mid, r):
    """The entry of `entries` that names exactly this finding (module + attachment + radius + sample count)."""
    for e in entries:
        if (e["module"], e["attachment"], e["radius"], e["samples"]) == (mid, r["attachment"], r["radius"],
                                                                         r["samples"]):
            return e
    return None


def hero_joint_ball_qa(lib, race_key):
    """Heroes-only coverage check for EVERY body part (ov.joint_ball_qa skips arms, legs and feet, heads): full balls
    with X stretch 1.0 (shoulder 0.22, elbow 0.20, knee 0.21, hip 0.19), half balls on torsos (waist, neck, both
    shoulders, hips), heads (neck) and ankles, the hand wrist. A non-covered ball is an ERROR unless it matches an
    ACCEPTED_FINDINGS or UNRESOLVED_FAILURES entry exactly (module, attachment, radius, samples) and stays within its
    cap on the outside count. Returns (results, errors, accepted, unresolved)."""
    results, errors, accepted, unresolved = [], [], [], []
    saved = ob.JOINT_BALLS
    st = hbd.style_name(race_key)
    try:
        for mid, m in sorted(lib.modules.items()):
            if m.kind != "body":
                continue
            gen, _side = vc.split_part(m.part)
            if gen == "Hand":
                table = [(m.part, m.part.replace("Hand", "") + "WristRigAttachment", 0.2, 1.0, "half-Y")]
            elif gen == "Head" or m.style == st:
                table = hbd.ball_table(race_key, m.part)
            else:
                continue
            ob.JOINT_BALLS = table
            for r in ob.check_joint_balls({m.part: ob.Solid(m.geo)}):
                r = dict(r, module=mid)
                results.append(r)
                if not r["outside"]:
                    continue
                for entries, bucket in ((ACCEPTED_FINDINGS, accepted), (UNRESOLVED_FAILURES, unresolved)):
                    e = _named(entries, mid, r)
                    if e is not None and r["outside"] <= e["maxOutside"]:
                        bucket.append(dict(e, outside=r["outside"]))
                        break
                else:
                    errors.append(f"{mid}: {r['mode']} joint ball at {r['attachment']} r={r['radius']} not contained "
                                  f"({r['outside']}/{r['samples']} outside, no matching named finding or over its cap)")
        for e in ACCEPTED_FINDINGS + UNRESOLVED_FAILURES:
            if not any(x["id"] == e["id"] for x in accepted + unresolved):
                errors.append(f"named finding {e['id']} no longer occurs: remove it")
    finally:
        ob.JOINT_BALLS = saved
    return results, errors, accepted, unresolved


def kit_relaxation_report(lib, race_key):
    """Every hero joint ball smaller or less X-stretched than the shared kit's (orc_body.JOINT_BALLS), with what the
    KIT value would measure on the hero's own part (outside/samples), plus the rows the hero adds."""
    st = hbd.style_name(race_key)
    relaxed, added = hbd.kit_relaxations(race_key, ob.JOINT_BALLS)
    saved = ob.JOINT_BALLS
    try:
        for r in relaxed:
            m = next(m for m in lib.modules.values() if m.kind == "body" and m.part == r["part"] and m.style == st)
            ob.JOINT_BALLS = [(r["part"], r["attachment"], r["kit"][0], r["kit"][1], r["kitMode"])]
            res = ob.check_joint_balls({m.part: ob.Solid(m.geo)})[0]
            r["kitValuesMeasured"] = {"outside": res["outside"], "samples": res["samples"]}
    finally:
        ob.JOINT_BALLS = saved
    return relaxed, added


SKIN_MATS = ("Orc_Body_Skin", "Orc_Body_SkinDark")
SKIN_ZONE_REACH = 0.30  # studs from the pauldron shell surface
SKIN_RIM_BAND = 0.12    # studs above the pauldron's lowest edge that are not judged (the bare arm continues there)


def hero_skin_qa(insts):
    """No skin may be VISIBLE in the shoulder zone: every skin face of a body part (head and hands excepted) whose
    centre lies within SKIN_ZONE_REACH studs of a pauldron module's shell and at least SKIN_RIM_BAND above its lowest edge
    (arm top, arm sides, torso side under the arm; the open rim band is where the bare arm continues) must be hidden: no
    ray from the face centre along any of 160 lattice directions on its outer side that are not steeper than 12 degrees
    below the horizon (every camera the previews use sits level or above) may leave the assembled character. Looking up
    from below under the flared lower rim is NOT judged. Returns (report, errors)."""
    rep, errors = {}, []
    dirs = [d for d in ob.sphere_points(160) if d.y >= -0.2]
    for inst in insts:
        items = vc_qa.build_items(inst, ov.rank_of)
        soup = vc_qa.Soup(items)
        zones = [it for it in items if it.mod.style == "hero_pauldron"]
        rows = []
        for zone in zones:
            lo, _hi = zone.bounds()
            ztree = BVHTree.FromPolygons([tuple(v) for v in zone.verts], [tuple(f) for f in zone.faces])
            by_part = {}
            for it in items:
                if it.mod.kind != "body" or vc.split_part(it.mod.part)[0] in ("Head", "Hand"):
                    continue
                for fi, f in enumerate(it.faces):
                    if it.mod.geo.mats[fi] not in SKIN_MATS:
                        continue
                    vs = [it.verts[i] for i in f]
                    c = sum(vs, Vector((0, 0, 0))) / len(vs)
                    if c.y < lo.y + SKIN_RIM_BAND or ztree.find_nearest(c, SKIN_ZONE_REACH)[0] is None:
                        continue
                    n = (vs[1] - vs[0]).cross(vs[2] - vs[0])
                    if n.length < 1e-12:
                        continue
                    n.normalize()
                    if "Torso" in it.mod.part and (abs(n.x) < 0.5 or abs(c.x) < 0.7):
                        continue  # torso: only the SIDE faces (normal >= 30 deg sideways, 0.7+ studs off the centre line); the neck base is bare by design
                    row = by_part.setdefault(it.mod.part, {"checkedFaces": 0, "visibleFaces": 0, "visibleAt": []})
                    row["checkedFaces"] += 1
                    if vc_qa.face_visible(soup, c, [d for d in dirs if d.dot(n) > 0.05]):
                        row["visibleFaces"] += 1
                        if len(row["visibleAt"]) < 6:
                            row["visibleAt"].append(vc.r4(c, 3))
            for part, row in sorted(by_part.items()):
                rows.append(dict(row, zone=zone.key, part=part))
                if row["visibleFaces"]:
                    errors.append(f"{inst.id}: {row['visibleFaces']}/{row['checkedFaces']} skin faces of {part} are "
                                  f"visible in the {zone.key} zone (e.g. {row['visibleAt'][:3]})")
        if not zones or not rows:
            errors.append(f"{inst.id}: skin visibility check had no pauldron zone or no skin face to test")
        rep[inst.id] = rows
    return rep, errors


def hero_body_qa(lib, race_key):
    """Targets (hero_body table), limb triangle budget 500-750 per arm/leg part, joint balls."""
    st = hbd.style_name(race_key)
    geos = {}
    errors = []
    for mid, m in lib.modules.items():
        gen, side = vc.split_part(m.part)
        if m.kind == "body" and m.style == st:
            if side in (None, "L"):
                geos[gen] = m.geo
            if gen in ("UpperArm", "LowerArm", "UpperLeg", "LowerLeg") and not \
                    hbd.BUDGET_LIMB[0] <= m.geo.tris() <= hbd.BUDGET_LIMB[1]:
                errors.append(f"{mid}: {m.geo.tris()} tris outside the limb budget {hbd.BUDGET_LIMB}")
    t_errs, rows = hbd.check_targets(race_key, geos)
    return errors + t_errs, rows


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
        # the dressed hero with bent elbows and knees (garments follow the joint chain; stiff plates overlap there)
        bcol = bpy.data.collections.new("BENT")
        bpy.context.scene.collection.children.link(bcol)
        origin = Vector((0.0, 40.0, 0.0))
        bent = vc.instantiate(inst.id, inst.mods, ov.RIG, inst.scales, origin, bcol, prefix="BENT", pose=vc.BENT_POSE,
                              overrides=ov.skin_overrides(inst.recipe))
        bplinth = vc.make_plinth(origin, radius=0.6)
        bobjs = [o for o, _m in bent.objs]
        bpy.context.view_layer.update()
        for view, d in (("front", (0, -1, 0.08)), ("side", (1, 0, 0.08)), ("three-quarter", (0.8, -1, 0.3))):
            vc.set_render_visible(bobjs + [bplinth])
            lo, hi = vc.objs_bounds(bobjs + [bplinth])
            written.append(vc.render_ortho(out / f"{inst.id}-bent-{view}.png", lo, hi, d, resolution=(1500, 1500),
                                           samples=48, threads=threads, margin=1.08))
        for o in bobjs + [bplinth]:
            bpy.data.objects.remove(o)
    return written


def render_bare(inst, lib, rc, out_dir, threads):
    """Bare body (body parts + race head + hands): standing in four views, bent elbows/knees in three."""
    out = Path(out_dir).resolve()
    written = []
    views = (("front", (0, -1, 0.08)), ("side", (1, 0, 0.08)), ("rear", (0, 1, 0.08)),
             ("three-quarter", (0.8, -1, 0.3)))
    plinth = vc.make_plinth(inst.origin, radius=0.6)
    objs = [o for o, _m in inst.objs]
    bpy.context.view_layer.update()
    for view, d in views:
        vc.set_render_visible(objs + [plinth])
        lo, hi = vc.objs_bounds(objs + [plinth])
        written.append(vc.render_ortho(out / f"body-{view}.png", lo, hi, d, resolution=(1200, 1200), samples=32,
                                       threads=threads, margin=1.06))
    bcol = bpy.data.collections.new("BENT")
    bpy.context.scene.collection.children.link(bcol)
    origin = Vector((0.0, 40.0, 0.0))
    bent = vc.instantiate(rc["id"], inst.mods, ov.RIG, inst.scales, origin, bcol, prefix="BENT", pose=vc.BENT_POSE,
                          overrides=ov.skin_overrides(rc))
    bplinth = vc.make_plinth(origin, radius=0.6)
    bobjs = [o for o, _m in bent.objs]
    bpy.context.view_layer.update()
    for view, d in (("front", (0, -1, 0.08)), ("side", (1, 0, 0.08)), ("three-quarter", (0.8, -1, 0.3))):
        vc.set_render_visible(bobjs + [bplinth])
        lo, hi = vc.objs_bounds(bobjs + [bplinth])
        written.append(vc.render_ortho(out / f"body-bent-{view}.png", lo, hi, d, resolution=(1200, 1200), samples=32,
                                       threads=threads, margin=1.06))
    return written


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="heroes.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None, help="preview directory")
    p.add_argument("--races", default="orc")
    p.add_argument("--bare-body", action="store_true",
                   help="render the BARE body (body + head + hands, no garments) standing and bent to --render "
                        "(default assets/previews/race-heroes-v1) as body-*.png; saves nothing")
    p.add_argument("--no-render", action="store_true")
    p.add_argument("--report-only", action="store_true", help="print QA errors and still render; saves nothing")
    p.add_argument("--threads", type=int, default=4)
    return p.parse_args(argv)


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    if out.exists() and not args.bare_body:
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
    install_hero_rig(race["proportions"])  # after the hands: hands.py reads the unchanged wrist through ob.att
    register_hero_body(race["proportions"])
    ov.BODY_TYPES.clear()
    ov.BODY_TYPES[race["bodyType"]] = race["bodyTable"]
    assert "Hand" not in race["bodyTable"]
    ov.BODY_STYLES["Hand"]["hero_grip"] = hero_hand_builder(right_hand)
    ov.PREFITTED.add(("Hand", "hero_grip"))
    ov.KIT_ID, ov.SOURCE_REL = KIT_ID, SOURCE_REL
    ov.LIB_NAME, ov.VAR_NAME = "Eldoria | Race Heroes Modules", "Eldoria | Race Heroes"
    recipes = [build_recipe(race, p, bare=args.bare_body) for p in race["presets"]]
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
    balls, ball_errors, accepted, unresolved = hero_joint_ball_qa(lib, race["proportions"])
    errors += ball_errors
    own_wrist = hand_report["poses"][race["handPose"]]["wristBall"]
    if own_wrist["outside"]:
        errors.append(f"hands.py own wrist ball {own_wrist['radius']} not contained ({own_wrist['outside']}): the "
                      "accepted wrist findings would lose their reason")
    relaxed, added = kit_relaxation_report(lib, race["proportions"])
    body_errs, body_rows = hero_body_qa(lib, race["proportions"])
    errors += body_errs
    if args.bare_body:
        for e in errors:
            print("ERROR", e)
        for r in body_rows:
            print("TARGET", r)
        insts, e2 = ov.assemble_all(lib, recipes)
        for e in e2:
            print("ERROR", e)
        print(f"BARE tris={insts[0].tris} height={ov.height_studs(insts[0])}")
        for f in render_bare(insts[0], lib, recipes[0], args.render or str(REPO / PREVIEW_REL), args.threads):
            print("RENDER", f)
        return
    insts, e2 = ov.assemble_all(lib, recipes)
    errors += e2
    poke, e3 = ov.variant_poke_qa(insts)
    errors += e3
    layer, e4 = ov.layer_qa(insts)
    errors += e4
    cross_errs, cross_rec = hero_cross_qa(insts, report=args.report_only)
    errors += cross_errs
    skin_rep, skin_errs = hero_skin_qa(insts)
    errors += skin_errs
    shape_errs, _rows = ov.module_shape_qa(lib)
    errors += shape_errs
    errors += ov.tone_selftest(insts)
    paths = cc.qa_paths()
    if paths:
        errors.append(f"absolute paths stored: {paths}")
    for i in insts:
        mats = sorted({n for o, _m in i.objs for n in vc.effective_material_names(o) if n})
        print(f"HERO {i.id} bodyType={i.recipe['bodyType']} tris={i.tris} height={ov.height_studs(i)} "
              f"materials({len(mats)})={mats}")
    for e in accepted:
        print("ACCEPTED-FINDING", e["id"], e["outside"], "/", e["samples"], "cap", e["maxOutside"])
    for e in unresolved:
        print("UNRESOLVED-FAILURE", e["id"], e["outside"], "/", e["samples"], "cap", e["maxOutside"])
    for r in relaxed:
        print("RELAXED", r)
    for e in errors:
        print("ERROR", e)
    qa = {"strict": True, "baselineNotUsed": "orc_variants_baseline.txt is not consulted for heroes; a finding is "
          "accepted only as a named, capped entry of qa.acceptedFindings, everything else is an error",
          "moduleErrors": [e for e in errors if "poke" not in e], "acceptedFindings": accepted,
          "acceptedFindingsNote": ACCEPTED_NOTE, "unresolvedFailures": unresolved, "pokeCheck": poke,
          "layerQa": layer, "crossQa": cross_rec, "skinVisibleInShoulderZone": {"directions": "160 lattice directions, none steeper than 12 deg below horizon",
                                        "perInstance": skin_rep},
          "pokeToleranceStuds": vc.POKE_TOL, "jointBalls": balls,
          "jointBallRelaxationsVsKit": relaxed, "jointBallsAddedByHero": added,
          "handQa": {"race": race["hands"]["race"], "pose": race["handPose"], "errors": hand_report["errors"],
                     "warnings": hand_report["warnings"], "ownWristBall": own_wrist,
                     "gripEnclosure": hand_report["poses"][race["handPose"]].get("gripEnclosure")},
          "triangleTotals": {i.id: i.tris for i in insts}}
    if errors and not args.report_only:
        raise SystemExit(f"QA failed: {len(errors)} errors")
    spec = None
    if not errors or args.report_only:  # report-only builds the spec too (to exercise it) but never writes it
        spec = build_spec(lib, fits, recipes, insts, qa, race, hand_rig)
        qa["heroBodyTargets"] = body_rows
        spec["heroBody"]["targets"] = body_rows
        spec["heroBody"]["jointBallRelaxationsVsKit"] = {
            "note": "hero joint balls smaller or less X-stretched than the shared kit's (orc_body.JOINT_BALLS); the "
                    "rounder, slimmer hero limbs cannot hold the kit values. kitValuesMeasured is what the KIT ball "
                    "measures on the hero's own part (outside/samples); no further loosening beyond this list",
            "relaxed": relaxed, "addedByHero": added}
        spec["heroBody"]["jointBallsStuds"] = {
            "shoulderArm": 0.22, "elbow": 0.20, "knee": 0.21, "hip": 0.19, "xStretch": 1.0,
            "torsoShoulderHalf": 0.15, "headNeckHalf": 0.20, "torsoWaistNeckHalf": 0.20,
            "unresolved": [e["id"] for e in unresolved]}
        if args.report_only:
            print("SPEC-HEROBODY", {p: (v["sizeStuds"], v["centreInReferencePartStuds"])
                                    for p, v in spec["heroBody"]["parts"].items()})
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


def hero_body_spec(spec, lib, insts, race, rc):
    """Own size, centre and attachments (relative to that centre) per part, as human_body writes them, instead of the
    reference part box: patches the module rows and the body-type table, adds spec['heroBody']."""
    parts = {}
    for part in vc.PARTS:
        m = next(m for m in lib.modules.values() if m.kind == "body" and m.part == part)
        lo, hi = m.geo.bbox()
        centre, size = (lo + hi) / 2, hi - lo
        atts = {k: Vector(v[:3]) for k, v in ov.RIG.attachments(part).items()}
        parts[part] = {"module": m.id, "sizeStuds": vc.r4(size), "centreInReferencePartStuds": vc.r4(centre),
                       "rigAttachmentsInReferenceFrame": {k: vc.r4(v) for k, v in atts.items()},
                       "attachmentsRelativeToCentre": {k: vc.r4(v - centre) for k, v in atts.items()}}
    for row in spec["modules"]:
        if row["kind"] == "body":
            row["partSizeStuds"] = row["bboxSizeStuds"]
            row["meshOriginNote"] = "own bounding-box size; mesh in the reference part frame (see heroBody)"
    scales = vc.scales_for(rc["bodyType"], ov.BODY_TYPES)
    bt = spec["bodyTypes"][rc["bodyType"]]
    bt["scaledSizesStuds"] = {p: vc.r4(vc.vmul(scales[p], parts[p]["sizeStuds"])) for p in vc.PARTS}
    # ONE frame for origins, attachments and the weapon grip: the REFERENCE part frame (origin = centre of the
    # reference part box, the frame the meshes are authored in), so bodyTypeNote's formula reproduces heroBody
    bt["scaledAttachmentsStuds"] = {p: {k: vc.r4(vc.vmul(scales[p], v))
                                        for k, v in parts[p]["rigAttachmentsInReferenceFrame"].items()}
                                    for p in vc.PARTS}
    bt["scaledMeshCentreInReferencePartStuds"] = {p: vc.r4(vc.vmul(scales[p], parts[p]["centreInReferencePartStuds"]))
                                                  for p in vc.PARTS}
    bt["approxStandingHeightStuds"] = ov.height_studs(insts[0])
    bt["note"] = ("one frame: partOriginsStuds, scaledAttachmentsStuds and recipes[].attachments.weaponGrip are all in "
                  "the REFERENCE part frame (origin = centre of the reference part box; front -Z). Child origin = "
                  "parent origin + S_parent*parentAttachment - S_child*childAttachment holds exactly with these "
                  "attachments. scaledSizesStuds is the part's OWN bounding-box size; its centre is the part origin + "
                  "scaledMeshCentreInReferencePartStuds. Attachments relative to the own bbox centre are in "
                  "heroBody.parts[].attachmentsRelativeToCentre")
    spec["heroBody"] = {
        "generator": "tools/gen/characters/hero_body.py", "proportions": race["proportions"],
        "note": "rounder, slimmer body authored at final size (body X/Z scales 1.0, head 1.04), heads and hands "
                "unchanged; every part declares its own size/centre; rig pivots moved by pivotOffsets (left side, "
                "right mirrored in X); wrist and grip attachments untouched",
        "pivotOffsetsLeftStuds": {f"{p}.{n}": list(o) for (p, n), o in
                                  hbd.PROPORTIONS[race["proportions"]]["pivots"].items()},
        "parts": parts,
        "limbTriangleBudget": list(hbd.BUDGET_LIMB),
    }


def build_spec(lib, fits, recipes, insts, qa, race, hand_rig):
    spec = ov.build_spec(lib, fits, recipes, insts, qa, None)
    hero_body_spec(spec, lib, insts, race, recipes[0])
    used = {n.partition(":")[0] for rc in recipes for n in rc["mods"]}
    spec["id"] = KIT_ID
    spec["category"] = "character-variants"
    spec["description"] = ("Selectable hero presets on the 15-part R15 rig (slice 1: orc war-leader). Each preset is a "
                           "recipe of the orc variant module kit plus role, weaponClass and weaponId; the weapon is "
                           "not part of the model. DRAFT generator output, not production art; unverified in Studio.")
    spec["source"] = SOURCE_REL
    spec["generator"] = ("tools/gen/characters/heroes.py (+ hero_body.py, orc_variants.py, variant_common.py, "
                         "hands.py)")
    spec["provenance"] = ("procedural (no external mesh or texture); body from hero_body.py (human_body.py loft "
                          "tools, per-race proportion table), orc head from orc_variants.py, hands from hands.py")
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
