"""Selectable HERO presets (Eldoria), race-table driven: ORC (row below), DWARF (hero_dwarf.py), ELF, male and female (hero_elf.py, hero_elf_f.py).

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/heroes.py -- \
    [--out FILE.blend] [--specs assets/specs] \
    [--render assets/previews/race-heroes-v1] [--race orc|dwarf|elf_m|elf_f] [--no-render] [--threads N] [--report-only]

One race per process (the rig, style and palette hooks are process-global): every race has its own .blend, spec and
sidecar (race row: kitId, source). What it does: reuses the orc variant assembly (orc_variants.py: module library, joint-chain instantiate, QA) and
the parametric hands (hands.py). A hero is one recipe of the variant kit plus
  - role "hero", weaponClass, weaponId (src/shared/Eldoria/WeaponDefs.luau); the weapon is NOT in the model,
  - hands from hands.py in the "grip" pose at scale 1: the RIGHT hand is hand_geo output unchanged, the LEFT hand is
    its mirror (both hold the two-handed weapon); a race row may name one pose per side instead (hand_poses), the left
    hand is then the mirror of its own pose. Hands bypass the per-part Fit and the Hand entry is omitted from the
    body-type scale table,
  - hero-only styles registered here, a few modules come from the variant kit,
  - the SLOT TABLE (ORC_SLOTS): one row per character slot with its options. Open slots (more than one option)
    are built once per option by HeroLibrary; kit_qa checks every combination inside a part group (legs, head, torso)
    and every option pair across groups. The orc's headgear, face scars, coupled torso outfits and preset rows: hero_orc_kit.py,
    hero_orc_outfits.py; the dwarf's: hero_dwarf_kit.py,
  - the BODY (14 non-hand parts, race head kept) is hero_body.py: rounder and slimmer than the enemy body, authored at
    final size (body X/Z scales 1.0, head 1.04), own pivots through HeroRig (assigned to ov.RIG and patched into
    ob.att in this process only), strict joint coverage check per part. The enemy kit does not use any of it.
QA is strict: orc_variants_baseline.txt (accepted findings of the enemy kit) is NOT consulted; any finding that is not
a named, capped entry of ACCEPTED_FINDINGS / UNRESOLVED_FAILURES (heroes.py) is an error. Deterministic; refuses to overwrite an existing .blend. Studio fit is UNVERIFIED.
"""
import argparse
import importlib
import itertools
import math
import os
import sys
import zlib
from pathlib import Path
from types import SimpleNamespace

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import fur  # noqa: E402
import hands  # noqa: E402
import hero_body as hbd  # noqa: E402
import hero_orc_kit as hok  # noqa: E402
import orc_body as ob  # noqa: E402
import orc_variants as ov  # noqa: E402
import variant_common as vc  # noqa: E402
import variant_qa as vc_qa  # noqa: E402
from variant_common import ellipsoid, spike  # noqa: E402

REPO = vc.REPO
KIT_ID = "characters-race-heroes-v1"  # orc values; activate_race() replaces them for the other races
SOURCE_REL = "assets/source/eldoria-race-heroes-v1.blend"
PREVIEW_REL = "assets/previews/race-heroes-v1"
M = ov.M

# triangle targets (project targets, not verified Roblox limits): per body part, per shell module, per character
vc.MAX_BODY_PART_TRIS, vc.MAX_SHELL_TRIS, vc.MAX_CHARACTER_TRIS = 2000, 1500, 30000

# dark iron without baked rust (the kit's Iron/IronDark are mapped onto these by recolour)
cc.PALETTE["OrcV_Hero_Iron"] = ((66, 68, 76), 0.5, 0.5)
cc.PALETTE["OrcV_Hero_IronBlack"] = ((34, 35, 40), 0.45, 0.55)


# --------------------------------------------------------------------------- hero-only styles
def _nasal(c, mat, y_stop=None):
    """Rigid nasal bar: a straight faceted prism from the brow ridge that ends ABOVE the nose tip (never on it)."""
    ys = [0.12 - 0.02 * k for k in range(10)]
    pts = [(y, ov.front_hit(c, 0.0, y)) for y in ys]
    pts = [(y, h[0].z) for y, h in pts if h]
    tip_y, _tip_z = min(pts, key=lambda p: p[1])
    y_top, y_end = 0.30, tip_y + 0.04 if y_stop is None else y_stop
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


PAULDRON_LAMES = ((0.22, 0.74, 0.07, 0.20, 0.08), (-0.02, 0.34, 0.07, 0.26, 0.10), (-0.26, 0.10, 0.14, 0.34, 0.12))
# the orc's shoulder joint sits high (4.0 studs) and its deltoid dome is low (arm top y 0.70): a lower top lame keeps clear of the jaw
ORC_LAMES = ((0.20, 0.64, 0.07, 0.20, 0.08), (0.00, 0.32, 0.07, 0.25, 0.10), (-0.19, 0.12, 0.14, 0.30, 0.12))


def hero_pauldron(c, horn=True, rivets=(-42, 0, 42), flare=1.0, cols=16, specs=PAULDRON_LAMES, t=0.09, rim_t=0.13, rivet_r=0.07):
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

    for k, (yb, yt, r0, r1, ex) in enumerate(specs):
        sh = lame(yt, yb, r0, r1 * flare, ex * flare)
        # the top lame runs 0.12 above its shape top so it (and its declared region, which the poke check honours up
        # to y1 when capped) covers the dome of the upper arm (arm top y 0.80) instead of stopping at 0.74
        c.wrap(I, yb, yt + (PAULDRON_CROWN if k == 0 else 0.0), rows=4 + (1 if k == 0 else 0), cols=cols, t=t,
               emb=0.05, cap_top=(k == 0), shape=sh)
        if k:  # rolled rim at the lower edge of the lower lames
            c.wrap(D, yb - 0.03, yb + 0.05, rows=2, cols=cols, t=rim_t, emb=0.07, shape=sh, check=False)
    for reg in c.regions:  # the torso side is covered by the torso/mantle layers, not claimed by the pauldron
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0
    surf = vc.Surface(c.geo)
    for y in (0.29, 0.07, specs[2][0] + 0.09):  # three large rivets per lame, on the outer face
        for da in rivets:
            a = 90 * ox + da
            d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
            h = surf.ray(vc.pol(y, a, 3.0), -d)
            if h:
                p, n = h
                ellipsoid(c.geo, tuple(p + n * 0.01), (rivet_r, rivet_r, rivet_r), D, u=6, v=4)
    h = surf.ray((ox * 0.1, 3.0, 0.0), (0, -1, 0)) if horn else None
    if h:
        p, n = h
        spike(c.geo, p - n * 0.06, p + (n + Vector((ox * 0.5, 0.0, 0.0))).normalized() * 0.5, 0.11, B, segs=6)


MANTLE_WIDE = [(0.20, 1.12), (0.45, 1.08), (0.60, 0.97), (0.70, 0.78), (0.80, 0.56)]
MANTLE_FRONT = [(0.20, 0.89), (0.45, 0.81), (0.60, 0.65), (0.70, 0.49), (0.80, 0.36)]
MANTLE_BACK = [(0.20, 0.84), (0.45, 0.81), (0.60, 0.70), (0.70, 0.57), (0.80, 0.44)]


def _lerp_table(table, y):
    for (y0, v0), (y1, v1) in zip(table, table[1:]):
        if y <= y1:
            return v0 + (v1 - v0) * max(0.0, y - y0) / (y1 - y0)
    return table[-1][1]


def hero_mantle(c):
    """Fur mantle: uneven base shell under six rows of overlapping locks. Own smooth superellipse over the cuirass top: following the
    shoulder, which is almost flat, would fold the fur. The sides end inside the deltoids and are not claimed."""

    def collar(y, a, r):
        si, co = abs(math.sin(math.radians(a))), math.cos(math.radians(a))
        deep = _lerp_table(MANTLE_FRONT if co >= 0 else MANTLE_BACK, y)
        return ((si / _lerp_table(MANTLE_WIDE, y)) ** 2.2 + (abs(co) / deep) ** 2.2) ** (-1 / 2.2)

    reg = c.wrap(fur.UNDER, 0.20, 0.74, rows=5, cols=20, t=0.09, emb=0.08, dilate=1, shape=fur.uneven("hero_mantle", 0.03, collar))
    reg["mask"] = lambda y, a: abs(math.cos(math.radians(a))) > 0.52
    fur.two_tone(c, 0, 0.32)
    fur.pelt(c, "hero_mantle", [
        (fur.ring(0.23), 1.2, 0.38, 0.19, 0.06), (fur.ring(0.35), 1.1, 0.42, 0.20, 0.09), (fur.ring(0.47), 1.0, 0.42, 0.20, 0.10),
        (fur.ring(0.57), 1.0, 0.40, 0.20, 0.10), (fur.ring(0.65), 0.9, 0.35, 0.19, 0.10), (fur.ring(0.72), 0.7, 0.28, 0.18, 0.10)], 1352)


# --------------------------------------------------------------------------- kit options: outer = envelope, inner = body
class WideSurface(vc.Surface):
    """Surface whose radius() is the largest one in a small window, so a narrow cuff between two grid rows is not missed."""

    def radius(self, y, a_deg, cx=0.0, cz=0.0):
        rs = [vc.Surface.radius(self, y + dy, a_deg + da, cx, cz) for dy in (-0.05, 0.0, 0.05) for da in (-7, 0, 7)]
        return max((r for r in rs if r is not None), default=None)


class HeroCtx(vc.ShellCtx):
    """ShellCtx for the options of an OPEN kit slot. self.surf (the outer probe) is the fixed envelope of the slot, i.e.
    the body plus every option of every lower-ranked slot, while the INNER surface of each shell follows the bare body.
    vc.wrap derives the inner surface from the outer one, which would leave a gap over a thin or empty lower pick."""

    def __init__(self, *a, **kw):
        super().__init__(*a, **kw)
        self.surf = self.surf_noear = WideSurface(kw["layers_geo"])
        self.body_surf = vc.Surface(self.body)
        self.inner = {}  # vertex index -> (position, cx, cz); restored after the fit pass

    def seat_inner(self, base, rows, ncol, emb, cx=0.0, cz=0.0):
        """Move the inner grid (second half of the grid_solid vertices that start at `base`) to body radius - emb."""
        n = rows * ncol
        pos = [[self.geo.verts[base + n + i * ncol + j] for j in range(ncol)] for i in range(rows)]
        for j in range(ncol):
            angs = [math.degrees(math.atan2(pos[i][j].x - cx, -(pos[i][j].z - cz))) for i in range(rows)]
            rad = [self.body_surf.radius(pos[i][j].y, angs[i], cx, cz) for i in range(rows)]
            for i in list(range(1, rows)) + list(range(rows - 2, -1, -1)):  # rows the body does not reach: taper off
                if rad[i] is None:
                    near = rad[i - 1] if i and rad[i - 1] is not None else rad[i + 1] if i + 1 < rows else None
                    rad[i] = near * 0.9 if near is not None else None
            for i in range(rows):
                cur = math.hypot(pos[i][j].x - cx, pos[i][j].z - cz)
                r = cur if rad[i] is None else max(0.03, min(cur, rad[i] - emb))
                v = vc.pol(pos[i][j].y, angs[i], r, cx, cz)
                idx = base + n + i * ncol + j
                self.geo.verts[idx] = v
                self.inner[idx] = (v.copy(), cx, cz)

    def wrap(self, mat, y0, y1, check=True, **kw):
        base = len(self.geo.verts)
        reg = super().wrap(mat, y0, y1, check=check, **kw)
        if not check:
            return reg  # a band (cuff, strap) sits on this option's own main shell, which is already seated in the body
        arc, cols = kw.get("arc", (0, 360)), kw.get("cols", 24)
        ncol = cols if abs((arc[1] - arc[0]) - 360) < 1e-6 else cols + 1
        self.seat_inner(base, kw.get("rows", 6), ncol, kw.get("emb", 0.04), kw.get("cx", 0.0), kw.get("cz", 0.0))
        return reg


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


def tapered_plate(c, mat, y0, y1, half, centre=0.0, rows=7, cols=10, t=0.06, emb=0.045, shape=None, bot=None,
                  lining=None):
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
    for i in range(rows if not isinstance(c, HeroCtx) else 0):  # HeroCtx.surf already takes the maximum of a window
        for j in range(cols + 1):
            rad[i][j] = max(src[ii][jj] for ii in range(max(0, i - 1), min(rows, i + 2))
                            for jj in range(max(0, j - 1), min(cols + 1, j + 2)))
    O = [[vc.pol(ys[i][j], angs[i][j], rad[i][j] + t + (shape(ys[i][j], angs[i][j], rad[i][j]) if shape else 0.0))
          for j in range(cols + 1)] for i in range(rows)]
    I = [[vc.pol(ys[i][j], angs[i][j], rad[i][j] - emb) for j in range(cols + 1)] for i in range(rows)]
    base, f0 = len(c.geo.verts), len(c.geo.faces)
    vc.grid_solid(c.geo, mat, O, I)
    if isinstance(c, HeroCtx):
        c.seat_inner(base, rows, cols + 1, emb)
    if lining:  # inner faces and rim: a padded edge instead of a slab of iron
        first = f0 + (rows - 1) * cols
        c.geo.mats[first:] = [lining] * (len(c.geo.faces) - first)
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
        rs = [c.surf.radius(y + dy, a + da) for dy in (-0.1, 0.0, 0.1) for da in (-5, 0, 5)]
        rs = [r for r in rs if r]
        if rs:
            d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
            pts.append([y, a, max(rs), d])
    pts = [(vc.pol(y, a, max(q[2] for q in pts[max(0, k - 1):k + 2])), d) for k, (y, a, _r, d) in enumerate(pts)]
    for k, (p, d) in enumerate(pts):
        tg = (pts[min(k + 1, len(pts) - 1)][0] - pts[max(k - 1, 0)][0]).normalized()
        side = d.cross(tg).normalized() * width / 2
        rings.append([p + side + d * height, p - side + d * height, p - side - d * emb, p + side - d * emb])
    vc.ring_loft(c.geo, rings, mat)


def hero_harness(c):
    """Diagonal leather straps over the plate with a ring at the crossing (the sash slot of ut_harness)."""
    D, I = M("LeatherDark"), M("IronDark")
    _strap(c, [(0.19, -41), (-0.42, 40)], 16, 0.15, 0.065, 0.07, D)
    _strap(c, [(0.19, 41), (-0.42, -40)], 16, 0.15, 0.065, 0.07, D)
    r = c.surf.radius(-0.11, 0.0)
    if r:
        ov.pad(c.geo, vc.pol(-0.11, 0.0, r + 0.08), Vector((0, 0, -1)), 0.15, 0.15, 0.1, 0.05, I)


def hero_belt(c, trophies=True):
    """Wide belt, thinner at the sides (the forearms hang 0.05 studs from the hips), large bronze buckle and skull
    trophies hung from it at angles on the worn surface."""
    L, G, D, B = M("Leather"), M("Gold"), M("IronDark"), M("Bone")
    c.wrap(L, -0.17, 0.16, rows=3, cols=28, t=0.085, emb=0.05, t_fn=lambda y, a: 0.095 - 0.060 * _sin2(a))
    h = ov.front_hit(c, 0.0, 0.0)
    if h:
        ov.pad(c.geo, h[0], h[1], 0.27, 0.2, 0.22, 0.05, G)
        ov.pad(c.geo, h[0] + h[1] * 0.07, h[1], 0.13, 0.09, 0.2, 0.03, D)
    for a, y in ((50, -0.36), (-50, -0.30), (136, -0.34)) if trophies else ():
        r = c.surf.radius(y, a)
        if r:
            p = vc.pol(y, a, r + 0.05)
            g = vc.Geo()
            ov.skull(g, (0, 0, 0), 0.9, B)
            k = 1.0 / hbd.PROPORTIONS["orc"]["bodyScale"]["LowerTorso"][1]  # undo the part's Y scale: round skulls
            c.geo.merge(g.mapped(lambda v: Vector((p.x + v.x, p.y + v.y * k, p.z + v.z))))


def hero_tassets(c, y0=-0.66):
    """Three tapered iron plates hang over the front of the kilt (no side plates: the forearms hang there)."""
    I = M("Iron")
    flare = lambda y, a, r: 0.05 + 0.04 * vc.smoothstep(-0.2, -0.7, y)  # noqa: E731
    for cen, w in ((-46, 22), (0, 22), (46, 22)):
        tapered_plate(c, I, y0, -0.20, lambda v, w=w: w * (0.55 + 0.45 * v), centre=cen, rows=5, cols=3, t=0.05,
                      emb=0.04, shape=flare, bot=lambda u: -0.07 * (1 - u * u))


def hero_bracer(c, y1=0.14):
    """Iron vambrace tapering from the elbow end to the wrist, rolled rims."""
    I, D = M("Iron"), M("IronDark")
    taper = lambda y, a, r: r + 0.005 + 0.03 * vc.smoothstep(-0.46, 0.14, y)  # noqa: E731
    inward = -90.0 * c.outx  # the torso side of the forearm hangs 0.05 studs from the hip: open vambrace, 280 deg
    arc = (inward + 40.0, inward + 320.0)
    c.wrap(I, -0.46, y1, rows=6, cols=14, arc=arc, t=0.05, emb=0.045, shape=taper)
    c.wrap(D, -0.49, -0.41, rows=2, cols=14, arc=arc, t=0.075, emb=0.06, shape=taper, check=False)
    c.wrap(D, y1 - 0.06, y1 + 0.02, rows=2, cols=14, arc=arc, t=0.075, emb=0.06, shape=taper, check=False)


def hero_kilt(c, y0=-0.72):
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
        c.wrap(M("Cloth_Red"), y0, 0.18, rows=7, arc=arc, cols=cols, t=0.06, emb=0.045, shape=shape)
        c.wrap(M("LeatherDark"), y0 - 0.02, y0 + 0.08, rows=2, arc=arc, cols=cols, t=0.085, emb=0.05, shape=shape, check=False)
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


SHIN_EMB = 0.047  # shin options reach deeper into the leg than footwear shafts (0.045), so no buried faces coincide


def hero_greaves(c, knee=1.0):
    """Tapered shin plate (wide below the knee, narrow at the ankle, curved lower edge) over the boot shaft, plus a
    knee plate centred on y 0.413 (the knee target row of the proportion table); knee = height factor of that plate."""
    I, D = M("Iron"), M("IronDark")
    tapered_plate(c, I, -0.40, 0.38, lambda v: 40 + 24 * vc.smoothstep(0.0, 0.9, v), rows=9, cols=9, t=0.045, emb=SHIN_EMB,
                  shape=lambda y, a, r: -0.012 + 0.035 * vc.smoothstep(-0.38, -0.16, y),
                  bot=lambda u: -0.07 * u * u, lining=M("LeatherDark"))
    h = ov.front_hit(c, 0.0, 0.413)
    if h:
        ov.pad(c.geo, h[0], h[1], 0.30 * knee, 0.25, 0.05, 0.07, D)
        ov.pad(c.geo, h[0] + h[1] * 0.03, h[1], 0.25 * knee, 0.20, 0.11, 0.05, I)


def hero_splints(c):
    """Leather gaiter around the calf (open on the inner side) with three iron splints in front, held by two straps (no knee plate)."""
    L, I, D = M("Leather"), M("Iron"), M("LeatherDark")
    inward = -90.0 * c.outx
    arc = (inward + 50.0, inward + 310.0)  # open towards the other leg: the boots there leave no room for a third layer
    c.wrap(L, -0.32, 0.24, rows=6, cols=13, arc=arc, t=0.05, emb=SHIN_EMB, dilate=0)
    surf = vc.Surface(c.geo)
    for a in (-38, 0, 38):
        rings = []
        for y in (-0.30, -0.10, 0.02, 0.18):
            r = max(surf.radius(y, a + da) or 0.0 for da in (-6, 0, 6))
            d = vc.pol(0.0, a, 1.0)
            side = Vector((d.z, 0.0, -d.x)) * 0.05
            p = vc.pol(y, a, r)
            rings.append([p + side + d * 0.03, p - side + d * 0.03, p - side - d * 0.045, p + side - d * 0.045])
        vc.ring_loft(c.geo, rings, I)
    for y in (-0.25, -0.02):
        c.wrap(D, y, y + 0.07, rows=2, cols=13, arc=arc, t=0.09, emb=0.05, dilate=0, check=False)


def hero_boot_leg(c):
    """Hero boot shaft: plain leather with a rolled leather cuff (no fur cuff; the shared boots keep theirs)."""
    L, D = M("Leather"), M("LeatherDark")
    c.wrap(L, -0.64, 0.0, rows=6, cols=18, t=0.06, emb=0.045)
    c.wrap(D, -0.06, 0.02, rows=2, cols=18, t=0.085, emb=0.05, check=False)


def _shoe(c, mat, t, rows=9, cols=18, ridge=0.0, sole=None, toe=None):
    """Closed SOLID shoe around the foot: rings around the foot's LONG axis (toe to heel), closed at both ends, so there is
    no inner surface that could stand off the foot. A wrap around the vertical axis cannot follow the sloping instep and
    needed large fit pushes. Ring radius = largest foot radius in the window around the vertex + t, flattened at the
    sole. The leg enters through the closed top."""
    yc, floor, step = -0.05, -0.168, 360.0 / cols
    tree, lo, hi = c.body_surf.tree, c.lo, c.hi

    def rad(z, a):
        d = Vector((math.sin(math.radians(a)), math.cos(math.radians(a)), 0.0))
        loc, _n, _i, dist = tree.ray_cast(Vector((0.0, yc, z)) + d * 3.0, -d)
        return 3.0 - dist if loc is not None and dist < 3.0 else None

    dz = (hi.z - lo.z) / (rows - 3)
    # (z, foot section it follows, radius factor): a rounded end ring, then rows from toe tip to heel, then the end ring
    spec = [(lo.z - t, lo.z, 0.72)] + [(lo.z - 0.3 * t + (hi.z - lo.z + 0.6 * t) * k / (rows - 3), lo.z + dz * k, 1.0)
                                       for k in range(rows - 2)] + [(hi.z + t, hi.z, 0.72)]
    O, R = [], []
    for z, zf, f in spec:
        R.append([])
        for j in range(cols):
            a = j * step
            near = [rad(min(hi.z - 0.005, max(lo.z + 0.005, zf + dz * u)), a + step * g)
                    for u in (-0.7, -0.35, 0.0, 0.35, 0.7) for g in (-0.6, 0.0, 0.6)]
            R[-1].append(max((x for x in near if x is not None), default=0.1) * 1.02)
    for _ in range(3):  # fill the dents between the toes (outward only)
        R = [[max(R[i][j], (R[max(i - 1, 0)][j] + R[min(i + 1, rows - 1)][j] + R[i][j - 1] + R[i][(j + 1) % cols]) / 4)
              for j in range(cols)] for i in range(rows)]
    for k, (z, zf, f) in enumerate(spec):
        row = []
        for j in range(cols):
            a, r = j * step, (R[k][j] + t + ridge * (k % 2)) * f
            p = Vector((r * math.sin(math.radians(a)), yc + r * math.cos(math.radians(a)), z))
            p.y = max(p.y, floor)
            if sole and 90 < a < 270:
                p.x *= 1.06  # welt: the sole stands out a little
            row.append(p)
        O.append(row)
    verts = [p for row in O for p in row] + [Vector((0, yc, lo.z - t * 1.15)), Vector((0, yc, hi.z + t * 1.15))]
    faces, mats, n = [], [], rows * cols
    for i in range(rows - 1):
        for j in range(cols):
            k = (j + 1) % cols
            faces.append([i * cols + j, i * cols + k, (i + 1) * cols + k, (i + 1) * cols + j])
            mats.append(sole if sole and 90 < (j + 0.5) * step < 270 else toe if toe and i < 3 else mat)
    for j in range(cols):
        k, e = (j + 1) % cols, (rows - 1) * cols
        faces += [[k, j, n], [e + j, e + k, n + 1]]
        mats += [toe or mat, mat]
    c.geo.add(verts, faces, mats)
    c.regions.append({"y0": -0.17, "y1": 0.10, "arc": [0, 360], "cx": 0.0, "cz": -0.12, "capTop": False, "capBottom": True,
                      "mask": None})


def hero_boot_foot(c):
    _shoe(c, M("Leather"), 0.055, rows=12, sole=M("LeatherDark"))


def fur_boot_leg(c):
    """Shaft and fur cuff of the kit's boots; the cuff is flatter towards the other leg so the two cuffs do not touch."""
    inward = -90.0 * c.outx
    c.wrap(M("Leather"), -0.64, -0.02, rows=6, cols=18, t=0.07, emb=0.045)
    c.wrap(M("Fur_Dark"), -0.1, 0.02, rows=3, cols=18, emb=0.06, hem=ov.jag(9, 0.04), check=False,
           t_fn=lambda y, a: 0.13 - 0.05 * max(0.0, math.cos(math.radians(a - inward))))


def fur_boot_foot(c):
    _shoe(c, M("Leather"), 0.065, rows=12, sole=M("LeatherDark"), toe=M("LeatherDark"))


def foot_wrap_shoe(c):
    _shoe(c, M("Cloth_Rag"), 0.04, rows=13, ridge=0.014)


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
    S("hero_splints", "armour", "leather gaiter with iron splints and two straps",
      [("LowerLeg", "armour", hero_splints)])
    # the enemy kit's fur boots and foot wraps do not fit the hero foot: same style names, heroes-only builders
    ov.part(ov.STYLES["boots"], "LowerLeg", "footwear", fur_boot_leg)
    ov.part(ov.STYLES["boots"], "Foot", "footwear", fur_boot_foot)
    ov.part(ov.STYLES["foot_wraps"], "Foot", "footwear", foot_wrap_shoe)
    S("hero_boots", "clothes", "leather boots with a rolled cuff, no fur",
      [("LowerLeg", "footwear", hero_boot_leg), ("Foot", "footwear", hero_boot_foot)])


def register_orc_styles():
    """The shared hero styles, with the orc's own fit where its proportions need one (the other races keep the shared one)."""
    register_hero_styles()
    for style, gen, slot, fn in (
            ("hero_pauldron", "UpperArm", "armour", lambda c: hero_pauldron(c, specs=ORC_LAMES)),
            ("hero_tassets", "LowerTorso", "armour", lambda c: hero_tassets(c, y0=-0.85)),
            ("hero_kilt", "LowerTorso", "cloth", lambda c: hero_kilt(c, y0=-0.92)),
            ("hero_bracers", "LowerArm", "armour", lambda c: hero_bracer(c, y1=0.03)),
            ("hero_greaves", "LowerLeg", "armour", lambda c: hero_greaves(c, knee=0.85))):
        ov.part(ov.STYLES[style], gen, slot, fn)
    hok.register(SimpleNamespace(**globals()))
    fur.register_shades()
    ov.FIT_SKIP |= {"hero_mantle", "hero_harness"}  # own smooth shapes; both stay in the layer and poke checks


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
    ("hero_plate", "hero_kilt"): (206, "the kilt waist band lies under the cuirass lower lame"),
    ("hero_plate", "hero_belt"): (16, "the belt is worn over the cuirass lower edge"),
    ("hero_kilt", "hero_legs"): (134, f"the kilt is a rigid cloth panel over the thighs; hip flexion moves the thigh "
                                      f"into it ({_RIGID})"),
    ("hero_tassets", "hero_legs"): (92, f"KNOWN LIMITATION (trousers pierce the tassets in the bent pose): rigid "
                                         f"tassets hang over the front of the thighs and a 45 degree hip flexion moves "
                                         f"the thigh into them; no articulated tasset or skinning ({_RIGID})"),
    ("hero_belt", "hero_legs"): (34, f"bent hip: the thigh top moves into the belt skull trophies ({_RIGID})"),
    # outfits 2-4 (hero_orc_outfits.py), measured maxima
    ("warlord_cuirass", "warlord_tabard"): (84, "the hip band lies under the lowest waist lame"),
    ("warlord_cuirass", "warlord_belt"): (40, "the belt is worn over the lowest waist lame"),
    ("warlord_faulds", "hero_legs"): (140, f"KNOWN LIMITATION: rigid waist flaps; a 45 degree hip flexion moves the thigh into them ({_RIGID})"),
    ("warlord_tabard", "hero_legs"): (108, f"KNOWN LIMITATION: rigid waist flaps; a 45 degree hip flexion moves the thigh into them ({_RIGID})"),
    ("warlord_belt", "hero_legs"): (4, f"bent hip: the thigh top touches the belt ({_RIGID})"),
    ("hide_loin", "hero_legs"): (140, f"KNOWN LIMITATION: rigid waist flaps; a 45 degree hip flexion moves the thigh into them ({_RIGID})"),
    ("skull_belt", "hero_legs"): (82, f"bent hip: the thigh top moves into the chain swags ({_RIGID})"),
    ("hide_girdle", "fur_skirt"): (130, "the waist band of the skirt lies under the girdle"),
    ("fur_cuffs", "ring_belt"): (10, "the cuff brushes the belt"),
    ("fur_skirt", "hero_legs"): (267, f"KNOWN LIMITATION: rigid waist flaps; a 45 degree hip flexion moves the thigh into them ({_RIGID})"),
    ("ring_belt", "hero_legs"): (40, f"bent hip: the thigh top moves into the pouches ({_RIGID})"),
}.items()}


def _cross_poses(insts):
    """Standing (the assembled instance) and bent (vc.BENT_POSE joint chain, same scales) pose stand-ins."""
    out = []
    for inst in insts:
        out.append(("standing", inst))
        out.append(("bent", SimpleNamespace(id=inst.id, mods=inst.mods, scales=inst.scales,
                                            cf=vc.chain_cframes(ov.RIG, inst.scales, vc.BENT_POSE))))
    return out


def hero_cross_qa(insts, kit_styles, report=False):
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
                if a.part == b.part or a.style in kit_styles or b.style in kit_styles:
                    continue  # pairs with an open-slot module: kit_pair_qa (same part included)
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
    right hand), so Right = hand_geo output exactly and Left = mirrored_x of it. With one pose per side the same builder
    makes the 'hero_open' style from the left hand's pose."""
    return lambda: vc.Geo.adopt(right).mirrored_x()


def hand_poses(race):
    """(pose of the right hand, pose of the left hand). handPose is one pose name (both hands, the default) or
    {"Right": pose, "Left": pose}."""
    p = race["handPose"]
    return (p, p) if isinstance(p, str) else (p["Right"], p["Left"])


def hand_style(pose):
    return f"hero_{pose}"


# --------------------------------------------------------------------------- slot table (the modular kit)
# One row per character slot, in assembly order. options: module styles (":L"/":R" = one side) or None (nothing worn).
# A slot with more than one option is OPEN: its options are built ONCE, over the envelope of ALL options of the
# lower-ranked slots, with the inner surface on the bare body, so every option fits every pick of the other slots.
# bulkCap: studs an option may add on top of that envelope, per body part (ornaments not counted, see ORNAMENT_MATS).
# To open another slot, add options here; the kit QA then demands caps and pair entries for them.
# group: the open slots of one part group (KIT_GROUPS, default "legs") are checked in every combination, options of different
# groups pair by pair. body: the options are body styles of that part (same base mesh), not garments.
# sets: {option: list of styles}: a COUPLED slot, one option puts on the whole list (an outfit); its triangles count as one
# unit. Only its kitStyles (shoulder pieces) are judged as kit options (bulk, seat, pair table); the other pieces of an outfit
# never meet another outfit, so their mutual overlaps are judged on the presets by hero_cross_qa / CROSS_OK, and every set must
# therefore be worn by a preset (outfit_errors).
ORC_SLOTS = [
    hok.HEADGEAR_SLOT,
    hok.FACE_SLOT,
    {"slot": "tusks", "options": ["tusks_short"]},
    hok.TORSO_SLOT,
    {"slot": "legs", "options": ["hero_legs"]},
    {"slot": "shins", "options": ["hero_greaves", "hero_splints", None], "bulkCap": {"LowerLeg": 0.20}},
    {"slot": "footwear", "options": ["hero_boots", "boots", "foot_wraps"], "bulkCap": {"LowerLeg": 0.16, "Foot": 0.18}},
]
ORNAMENT_MATS = {*fur.MATS, "OrcV_Fur_Dark", "OrcV_Fur_Tawny", "OrcV_Bone"}  # fur, spikes, skulls: never in the envelope


KIT_GROUPS = {  # part group -> generic body parts its QA instances consist of
    "legs": ("UpperLeg", "LowerLeg", "Foot"),
    "head": ("Head", "UpperTorso"),
    "torso": ("UpperTorso", "UpperArm", "LowerArm"),
}


def group_of(slot):
    return slot.get("group", "legs")


def garment_slots(slots):
    return [s for s in slots if "body" not in s]


def open_slots(slots):
    return [s for s in slots if len(s["options"]) > 1]


def option_mods(slot, option):
    """Module entries ("style" or "style:L") one option puts on: nothing, one style, or the whole set of a coupled slot."""
    return [] if option is None else list(slot["sets"][option]) if "sets" in slot else [option]


def slot_styles(slot):
    """Style names of all options of a slot, in option order."""
    return list(dict.fromkeys(m.partition(":")[0] for o in slot["options"] for m in option_mods(slot, o)))


def open_styles(slots):
    return {n: s for s in open_slots(garment_slots(slots)) for n in s.get("kitStyles", slot_styles(s))}


def outfit_errors(race):
    """Every set of a coupled slot must be worn by a preset: that is where its pieces are checked against each other."""
    return [f"{s['slot']}={o}: no preset wears this set, so its pieces were never checked against each other"
            for s in race["slots"] if "sets" in s for o in s["options"]
            if not any(p["picks"].get(s["slot"], s["options"][0]) == o for p in race["presets"])]


def open_groups(slots):
    """{group: its open slots}, in slot order; the legs come first."""
    out = {}
    for s in sorted(open_slots(slots), key=lambda s: group_of(s) != "legs"):
        out.setdefault(group_of(s), []).append(s)
    return out


def mods_for(slots, picks):
    """Module entries of one character; picks = {slot: option}, slots left out take their first option (the default)."""
    for name, opt in picks.items():
        row = next((s for s in slots if s["slot"] == name), None)
        if row is None or opt not in row["options"]:
            raise SystemExit(f"unknown kit pick {name}={opt}")
    return [m for s in garment_slots(slots) for m in option_mods(s, picks.get(s["slot"], s["options"][0]))]


def body_for(slots, picks):
    """{generic part: body style} of the body slots."""
    return {s["body"]: picks.get(s["slot"], s["options"][0]) for s in slots if "body" in s}


def all_picks(rows):
    """Every combination of the given open slots."""
    return [dict(zip((s["slot"] for s in rows), c)) for c in itertools.product(*(s["options"] for s in rows))]


def cross_picks(slots):
    """A small set of full picks in which every pair of options from two DIFFERENT groups occurs (greedy, deterministic)."""
    rows = open_slots(slots)
    grp = {s["slot"]: group_of(s) for s in rows}
    pairs = lambda p: {(a, p[a], b, p[b]) for a, b in itertools.combinations(p, 2) if grp[a] != grp[b]}  # noqa: E731
    every = all_picks(rows)
    todo, out = set().union(*(pairs(p) for p in every)), []
    n = len(todo)
    while todo:
        best = max(every, key=lambda p: len(pairs(p) & todo))  # the first one wins a tie
        out.append(best)
        todo -= pairs(best)
    return out, n


class HeroLibrary(ov.Library):
    """ov.Library whose open-slot options do not depend on what a recipe wears: one mesh per option and body part."""

    def __init__(self, fits, slots, body_base=None):
        super().__init__(fits)
        self.slots, self.open = slots, open_styles(slots)
        self.options = {}  # (style, part) -> Module
        # styles of the head and shoulder groups touch no other open slot below them: they keep the plain fit (ov.Library)
        self.solo = {n for n, s in self.open.items() if group_of(s) != "legs"}
        self.base_of = {o: s["options"][0] for s in slots if "body" in s for o in s["options"][1:]}
        self.base_of.update(body_base or {})  # paint variants of a body (same mesh, other materials): garments fit the base
        self.fixed, self.seen_env = {}, {}

    def uncut(self, items):
        """The QA items with every body variant (scarred head) replaced by its base mesh: garments are fitted on that."""
        return [it if it.mod.kind != "body" or it.mod.style not in self.base_of else
                vc_qa.Item(self.body(it.mod.part, self.base_of[it.mod.style]), it.cf, it.scale, it.rank) for it in items]

    def one_mesh(self, name, part, body_style, env):
        """Plain fit, but one mesh per style and part: a build over other picks must be identical to the first one."""
        key = (name, part, *sorted(it.mod.id for it in env[3]))
        if key in self.seen_env:
            return self.seen_env[key]
        m = super().styled(name, part, body_style, env)
        first = self.fixed.setdefault((name, part), m)
        if m is not first:
            if (m.geo.verts, m.geo.faces, m.geo.mats) != (first.geo.verts, first.geo.faces, first.geo.mats):
                raise SystemExit(f"{name} on {part}: the mesh depends on the picks ({m.id} is not {first.id})")
            del self.modules[m.id]
        elif name in self.solo:
            m.inner, m.envelope = None, self.body(part, body_style).geo
            self.options[(name, part)] = m
        self.seen_env[key] = first
        return first

    def lower_options(self, name, part):
        """[(slot row, [(style, part), ...])] of every option ranked below `name`, on `part` or a joint-adjacent part."""
        gen, side = vc.split_part(part)
        rk = ov.SLOT_RANK[ov.STYLES[name]["parts"][gen]["slot"]]
        out = []
        for s in garment_slots(self.slots):
            per = []
            for o in s["options"]:
                mods = []
                for st, _, only in (m.partition(":") for m in option_mods(s, o)):
                    for g, sd in ov.STYLES[st]["parts"].items():
                        for sside in ([None] if g in vc.CENTRE_PARTS else [only] if only else ["L", "R"]):
                            p = vc.full_part(g, sside)
                            if (ov.SLOT_RANK[sd["slot"]] < rk and p in ov.ADJ[part] and sside in (None, side)
                                    and sd["slot"] not in ov.NOT_LOWER):
                                mods.append((st, p))
                per.append((o, mods))
            if any(m for _o, m in per):
                out.append((s, per))
        return out

    def styled(self, name, part, body_style, env=None):
        if self.base_of and env is not None:
            body_style, env = self.base_of.get(body_style, body_style), (*env[:3], self.uncut(env[3]))
        if self.solo and (name not in self.open or name in self.solo):
            return self.one_mesh(name, part, body_style, env)
        if name not in self.open:
            return super().styled(name, part, body_style, env)
        if (name, part) in self.options:
            m = self.options[(name, part)]
            assert m.base_style == body_style and m.notes["bodyType"] == env[0], "one body per kit"
            return m
        bt, scales, cf, items = env
        gen, side = vc.split_part(part)
        sd = ov.STYLES[name]["parts"][gen]
        body = self.body(part, body_style)
        bodies = [it for it in items if it.mod.kind == "body"]
        body_env = (bt, scales, cf, bodies)
        style_of = {it.mod.part: it.mod.style for it in bodies}
        lower, item_of = self.lower_options(name, part), {}
        for _s, per in lower:
            for _o, mods in per:
                for st, p in mods:
                    m = self.styled(st, p, style_of[p], body_env)
                    item_of[(st, p)] = vc_qa.Item(m, cf[p], scales[p], ov.rank_of(m))
        base_low = [it for it in bodies if it.mod.part in ov.ADJ[part]]
        envelope = vc.Geo()
        envelope.merge(body.geo)
        for (_st, p), it in item_of.items():
            if p == part:
                envelope.merge(structural(it.mod.geo))
        atts = {k: Vector(v[:3]) for k, v in ov.RIG.attachments(part).items()}
        ctx = HeroCtx(part, body.geo, ov.RIG.size(part), atts, layers_geo=envelope)
        sd["fn"](ctx)
        # fit against every combination of the lower slots in turn, until one pass over all of them moves nothing
        combos = [[item_of[k] for mods in c for k in mods]
                  for c in itertools.product(*([m for _o, m in per] for _s, per in lower))]
        rec = {"lowerCombinations": len(combos), "passes": 0, "iterations": 0, "initialPokes": 0, "remaining": 0, "maxPush": 0.0}
        region_ok = vc_qa.make_region_ok(ctx.regions, cf[part], scales[part])
        for _pass in range(6 if name not in ov.FIT_SKIP else 0):
            found = 0
            for low in combos:
                verts, st = vc_qa.fit_shell(ctx.geo.verts, ctx.geo.faces, cf[part], scales[part], base_low + low,
                                            region_ok=region_ok)
                for i, (v, _cx, _cz) in ctx.inner.items():
                    verts[i] = v.copy()
                ctx.geo.verts = verts
                found += st["initialPokes"]
                rec["iterations"] += st["iterations"]
                rec["maxPush"] = max(rec["maxPush"], st["maxPush"])
            rec["passes"] += 1
            rec["initialPokes"] = rec["initialPokes"] or found
            rec["remaining"] = found
            if not found:
                break
        attach = sd["attach"].replace("{S}", "Left" if side == "L" else "Right")
        worn = sorted(it.mod.id for it in item_of.values())
        sig = zlib.crc32("|".join(worn).encode()) & 0xFFFFFF
        mid = f"{name}.{part}.{body_style}@{bt}~{sig:06x}"
        mod = vc.Module(mid, ov.STYLES[name]["kind"], part, f"{part}.{sd['slot']}", name, ctx.geo, attach=attach,
                        attach_pos=atts[attach], regions=ctx.regions, base_style=body_style,
                        notes={"layersWorn": worn, "fit": rec, "bodyType": bt})
        mod.inner, mod.envelope = ctx.inner, envelope
        self.modules[mid] = self.options[(name, part)] = mod
        return mod


def structural(geo):
    """Copy of geo without ornament faces (fur, bone): what the envelope and the bulk cap count."""
    g = vc.Geo()
    g.verts = [v.copy() for v in geo.verts]
    keep = [i for i, m in enumerate(geo.mats) if m not in ORNAMENT_MATS]
    g.faces, g.mats = [list(geo.faces[i]) for i in keep], [geo.mats[i] for i in keep]
    g.islands = [(0, len(g.faces))]
    return g


# Overlaps of open-slot modules, per option pair and scope: "same" = both on one body part, "cross" = different parts,
# "legs" = left against right.
# (cap on triangle pairs per module pair, reason). Checked over all combinations, standing and bent; an unlisted overlap,
# an exceeded cap and a stale entry are errors. Whether a lower layer SHOWS through is judged by kit_visibility_qa.
_SEAT = "shin option over the boot shaft: both are seated in the leg, so their buried walls and rims cross inside the solid"
_TROUSER = "worn over the trouser leg and seated in the leg below it: the trouser passes through the rim"
_ANKLE = "the trouser hem ends inside the closed shoe"
_SHAFT = "the boot shaft ends inside the shoe of the same boot"
_KNEE = "knee: the thigh trouser leg overlaps the upper end of the shin option, more when bent (rigid pieces)"
_FUR = "the shoulder piece is worn over the fur mantle; its inner lames embed in the fur"
_ARMHOLE = "the lames overlap the cuirass top at the arm hole by design"
_ELBOW = f"bent elbow: the bracer swings into the lames ({_RIGID})"
_TEETH = "bone pendants hang on the shoulder where the inner lame sits"
KIT_PAIR_OK = {
    ("hero_mantle", "hero_pauldron", "cross"): (444, _FUR),
    ("hero_mantle", "leather_pauldron", "cross"): (382, _FUR),
    ("hero_pauldron", "hero_plate", "cross"): (363, _ARMHOLE),
    ("hero_plate", "leather_pauldron", "cross"): (232, _ARMHOLE),
    ("hero_bracers", "hero_pauldron", "cross"): (100, _ELBOW),
    ("hero_bracers", "leather_pauldron", "cross"): (58, _ELBOW),
    ("hero_pauldron", "necklace_bone", "cross"): (32, _TEETH),
    ("leather_pauldron", "necklace_bone", "cross"): (24, _TEETH),
    ("fur_cuffs", "fur_shoulders", "cross"): (832, f"bent elbow: the fur cuff swings into the shoulder pelt ({_RIGID})"),
    ("fur_shoulders", "ring_harness", "cross"): (78, "the straps run under the pelt"),
    ("skull_chains", "spiked_pauldron", "cross"): (246, "baldric and chain run under the inner side of the shoulder armour, which hangs on them"),
    ("spiked_pauldron", "wrapped_bracers", "cross"): (85, _ELBOW),
    ("warlord_cuirass", "warlord_pauldrons", "cross"): (308, _ARMHOLE),
    ("warlord_gorget", "warlord_pauldrons", "cross"): (292, "the shoulder armour sits on the yoke and overlaps it by design"),
    ("warlord_pauldrons", "warlord_vambraces", "cross"): (108, _ELBOW),
    ("boots", "boots", "cross"): (77, _SHAFT),
    ("hero_boots", "hero_boots", "cross"): (74, _SHAFT),
    ("boots", "hero_legs", "cross"): (63, _ANKLE),
    ("hero_boots", "hero_legs", "cross"): (62, _ANKLE),
    ("foot_wraps", "hero_legs", "cross"): (69, _ANKLE),
    ("boots", "hero_legs", "same"): (102, _TROUSER),
    ("hero_boots", "hero_legs", "same"): (101, _TROUSER),
    ("hero_greaves", "hero_legs", "same"): (180, _TROUSER),
    ("hero_legs", "hero_splints", "same"): (110, _TROUSER),
    ("boots", "hero_greaves", "same"): (112, _SEAT),
    ("hero_boots", "hero_greaves", "same"): (102, _SEAT),
    ("boots", "hero_splints", "same"): (251, _SEAT),
    ("hero_boots", "hero_splints", "same"): (206, _SEAT),
    ("hero_greaves", "hero_legs", "cross"): (132, _KNEE),
    ("hero_legs", "hero_splints", "cross"): (75, _KNEE),
}


def kit_recipes(race, preset):
    """One recipe per combination of the open slots of one part group (all other slots keep the preset's picks), then the
    cross-group set: every pair of options from two different groups at least once."""
    out, groups = [], open_groups(race["slots"])

    def add(rid, group, picks):
        rc = build_recipe(race, dict(preset, picks={**preset["picks"], **picks}))
        rc["id"], rc["picks"], rc["group"] = rid, picks, group
        out.append(rc)

    for group, rows in groups.items():
        for picks in all_picks(rows):
            add("kit-" + ("" if group == "legs" else group + "-") + "-".join(str(p or "none") for p in picks.values()),
                group, picks)
    if len(groups) > 1:
        for k, picks in enumerate(cross_picks(race["slots"])[0]):
            add(f"kit-cross-{k + 1:02d}", "cross", picks)
    return out


def kit_instances(lib, recipes):
    """QA stand-ins (no scene objects) of every combination."""
    out = []
    for rc in recipes:
        mods = ov.resolve(rc, lib)
        scales = vc.scales_for(rc["bodyType"], ov.BODY_TYPES)
        cf = vc.chain_cframes(ov.RIG, scales)
        lift = vc.Matrix.Translation((0, vc.ground_lift(cf, scales, mods), 0))
        out.append(SimpleNamespace(id=rc["id"], recipe=rc, mods=mods, scales=scales, cf={p: lift @ m for p, m in cf.items()},
                                   tris=sum(m.geo.tris() for m in mods)))
    return out


def kit_pair_qa(lib, insts, report=False):
    """Overlap of every pair that has an open-slot module, same body part included, in all combinations and both poses."""
    errors, rows, seen = [], {}, {}
    for pose, inst in _cross_poses(insts):
        shells = [m for m in inst.mods if m.kind != "body"]
        trees = {}
        for a, b in itertools.combinations(shells, 2):
            if a.style not in lib.open and b.style not in lib.open:
                continue
            key = (pose, *sorted((a.id, b.id)))
            if key in rows:
                continue
            for m in (a, b):
                if m.id not in trees:
                    trees[m.id] = _world_tree(inst, m)[1]
            n = len(trees[a.id].overlap(trees[b.id]))
            sides = {vc.split_part(m.part)[1] for m in (a, b)}
            scope = "same" if a.part == b.part else "legs" if sides == {"L", "R"} else "cross"
            rows[key] = {"pose": pose, "styles": sorted((a.style, b.style)), "scope": scope, "parts": sorted((a.part, b.part)),
                         "triangles": n}
            if n:
                k = (*sorted((a.style, b.style)), scope)
                if report and scope != "same" and n > seen.get(k, 0):
                    print("KITPARTS", pose, k, a.part, b.part, n)
                seen[k] = max(seen.get(k, 0), n)
    for k, n in sorted(seen.items()):
        ok = KIT_PAIR_OK.get(k)
        if report:
            print("KITPAIR", k, "max", n, "cap", ok and ok[0])
        if ok is None:
            errors.append(f"kit: {k} overlap ({n} triangle pairs, not in KIT_PAIR_OK)")
        elif n > ok[0]:
            errors.append(f"kit: {k} overlap {n} triangle pairs > cap {ok[0]}")
    errors += [f"KIT_PAIR_OK entry {k} never overlaps: remove it" for k in KIT_PAIR_OK if k not in seen]
    return errors, {"poses": ["standing", "bent"], "modulePairsChecked": len(rows),
                    "allowed": [{"styles": list(k[:2]), "scope": k[2], "capPerModulePair": v[0], "reason": v[1]}
                                for k, v in sorted(KIT_PAIR_OK.items())],
                    "overlaps": [r for _k, r in sorted(rows.items()) if r["triangles"]]}


def _in_region(regs, y, a, border=True):
    for r in regs:
        if not (r["y0"] + 0.04 <= y <= r["y1"] - 0.04):
            continue
        a0, a1 = r["arc"]
        if a1 - a0 < 360 and abs(ov.adiff(a, (a0 + a1) / 2)) > (a1 - a0) / 2 - 4:
            continue
        if r["mask"] and not all(r["mask"](y + dy, a + da) for dy in (-0.04, 0, 0.04) for da in (-6, 0, 6)):
            continue
        return r
    return None


def _view_parts(lib):
    """Body parts seen together by kit_visibility_qa: one leg, the head, one shoulder."""
    out = [tuple(f"{side}{g}" for g in KIT_GROUPS["legs"]) for side in ("Left", "Right")]
    groups = {group_of(s) for s in lib.open.values()}
    if "head" in groups:
        out.append(KIT_GROUPS["head"])
    if "torso" in groups:
        out += [("UpperTorso", f"{side}UpperArm", f"{side}LowerArm") for side in ("Left", "Right")]
    return out


def _ear_faces(items):
    """Polygon numbers (in the Soup of these items) of the ears."""
    out, base = set(), 0
    for it in items:
        ear = it.mod.geo.tags.get("ear", ()) if it.mod.kind == "body" else ()
        out |= {base + k for k, f in enumerate(it.faces) if ear and all(i in ear for i in f)}
        base += len(it.faces)
    return out


def kit_visibility_qa(lib, insts, report=False):
    """What a viewer sees, without the 0.12 stud depth window of find_pokes: on a 3 degree x 0.02 stud lattice over the
    declared coverage of every open-slot module a ray from 1 stud outside towards the part axis must meet that module (or
    a higher-ranked one) before any lower layer or skin of the same leg. Hits on a DIFFERENT body part are
    counted per pose (joint motion, judged by the pair caps), hits on the same part are errors."""
    errors, out = [], {}
    for pose, inst in _cross_poses(insts):
        for parts in _view_parts(lib):
            items = [vc_qa.Item(m, inst.cf[m.part], inst.scales[m.part], ov.rank_of(m)) for m in inst.mods if m.part in parts]
            soup = vc_qa.Soup(items)
            ears = _ear_faces(items)
            for g in items:
                if g.mod.style not in lib.open or not g.mod.regions:  # hair without declared coverage: nothing to hide
                    continue
                ys = (min(r["y0"] for r in g.mod.regions), max(r["y1"] for r in g.mod.regions))
                rays = same = other = 0
                worst = 0.0
                hits = {}
                for i in range(int((ys[1] - ys[0]) / 0.02) + 1):
                    for a in range(0, 360, 3):
                        y = ys[0] + 0.02 * i
                        r = _in_region(g.mod.regions, y, a)
                        if r is None:
                            continue
                        d = vc.pol(0.0, a, 1.0)
                        o = g.cf @ vc.vmul(g.scale, vc.pol(y, a, 1.0, r["cx"], r["cz"]))
                        h = soup.ray(o, -(g.cf.to_3x3() @ d), 1.0)
                        rays += 1
                        if h is None or items[h[2]].rank >= g.rank:
                            continue
                        low = items[h[2]].mod
                        if low.part != g.mod.part:
                            other += 1
                            continue
                        if ears and soup.tree.ray_cast(o, -(g.cf.to_3x3() @ d), 1.0)[2] in ears:
                            continue  # ears stick out of headgear by design (ov.ear_exempt)
                        same += 1
                        hits[low.style] = hits.get(low.style, 0) + 1
                        own = lib_surface(g.mod).radius(y, a, r["cx"], r["cz"])
                        low_r = lib_surface(low).radius(y, a, r["cx"], r["cz"])
                        worst = max(worst, (low_r or 0.0) - (own or 0.0))
                row = {"pose": pose, "module": g.key, "rays": rays, "lowerLayerSeen": same, "otherPartSeen": other}
                out[f"{inst.id}|{pose}|{g.key}"] = row
                if same:
                    errors.append(f"{inst.id} ({pose}): {same}/{rays} rays see {hits} through {g.key} (worst {worst:.3f})")
                if not rays:
                    errors.append(f"{inst.id}: no coverage rays for {g.key}")
    return errors, out


def lib_surface(m):
    if not hasattr(m, "surface"):
        m.surface = vc.Surface(m.geo)
    return m.surface


def kit_skin_qa(insts):
    """Visible skin faces per lower leg and foot (any of 160 directions not steeper than 12 degrees below the horizon)."""
    dirs = [d for d in ob.sphere_points(160) if d.y >= -0.2]
    out = {}
    for inst in insts:
        items = [vc_qa.Item(m, inst.cf[m.part], inst.scales[m.part], ov.rank_of(m)) for m in inst.mods
                 if vc.split_part(m.part)[0] in ("UpperLeg", "LowerLeg", "Foot")]
        soup, row = vc_qa.Soup(items), {}
        for it in items:
            if it.mod.kind != "body" or it.mod.part.endswith("UpperLeg"):
                continue
            n_vis, ys = 0, []
            for f, mat in zip(it.faces, it.mod.geo.mats):
                if mat.startswith("OrcV_Cloth"):
                    continue  # cloth-coloured leg (body row "hose"), not skin
                vs = [it.verts[i] for i in f]
                c = sum(vs, Vector((0, 0, 0))) / len(vs)
                n = (vs[1] - vs[0]).cross(vs[2] - vs[0])
                if n.length > 1e-12 and vc_qa.face_visible(soup, c, [d for d in dirs if d.dot(n.normalized()) > 0.05]):
                    n_vis += 1
                    ys.append(c.y)
            row[it.mod.part] = {"visibleFaces": n_vis, "faces": len(it.faces),
                                "yWorld": [round(min(ys), 3), round(max(ys), 3)] if ys else None}
        out[inst.id] = row
    return out


def body_box(lib, part, m):
    return lib.body(part, m.base_style).geo.bbox()


def shoe_gap(body, shoe):
    """Largest free distance between the foot and the shoe's inner side: from points just outside the foot skin the way back
    along the outward normal must already be inside the shoe solid. Returns (gap, samples)."""
    tree = BVHTree.FromPolygons([tuple(v) for v in shoe.verts], [tuple(f) for f in shoe.faces])
    gap, n = -9.0, 0
    for f in body.faces:
        vs = [body.verts[i] for i in f]
        c = sum(vs, Vector((0, 0, 0))) / len(vs)
        nr = (vs[1] - vs[0]).cross(vs[2] - vs[0])
        if nr.length < 1e-12 or c.y > 0.10:
            continue
        nr.normalize()
        loc, hn, _i, dist = tree.ray_cast(c, nr)
        n += 1
        # first surface met going out: a face pointing the same way = we were inside the solid (no gap)
        gap = max(gap, 0.0 if loc is not None and hn.dot(nr) > 0 else dist if loc is not None else 9.0)
    return gap, n


def bulk_over(envelope, geo):
    """Largest distance of a vertex outside the envelope surface."""
    tree = BVHTree.FromPolygons([tuple(v) for v in envelope.verts], [tuple(f) for f in envelope.faces])
    out = 0.0
    for i in {i for f in geo.faces for i in f}:
        v = geo.verts[i]
        loc, n, _i, dist = tree.find_nearest(v)
        if (v - loc).dot(n) > 0:
            out = max(out, dist)
    return out


def seat_offset(body, geo):
    """Signed distance to the body surface of the most deeply seated vertex (negative = inside the body)."""
    tree = BVHTree.FromPolygons([tuple(v) for v in body.verts], [tuple(f) for f in body.faces])
    out = 9.0
    for v in geo.verts:
        loc, n, _i, dist = tree.find_nearest(v)
        out = min(out, dist if (v - loc).dot(n) > 0 else -dist)
    return out


def kit_module_qa(lib):
    """Per option module: inner surface seated in the body (no gap over thin picks), one connected piece, bulk within the cap."""
    errors, rows = [], []
    for (name, part), m in sorted(lib.options.items()):
        gen = vc.split_part(part)[0]
        body = vc.Surface(lib.body(part, m.base_style).geo)
        gap, tested = -9.0, 0
        blo, bhi = body_box(lib, part, m)
        if m.inner is None:  # head and shoulder pieces hang free at the rim: they must be seated in the body somewhere
            gap, tested = seat_offset(m.envelope, m.geo), len(m.geo.verts)
        for i, (_v, cx, cz) in (m.inner or {}).items():
            v = m.geo.verts[i]
            if not blo.y + 0.01 < v.y < bhi.y - 0.01:
                continue  # the flat end planes of the part: a radial ray in the plane is undefined
            rb = body.radius(v.y, math.degrees(math.atan2(v.x - cx, -(v.z - cz))), cx, cz)
            if rb is not None:
                tested += 1
                gap = max(gap, math.hypot(v.x - cx, v.z - cz) - rb)
        if gen == "Foot":  # shoe: no vertical-axis grid; the innermost layer must lie inside the foot everywhere
            gap, tested = shoe_gap(lib.body(part, m.base_style).geo, m.geo)
        if not tested or gap > lib.open[name].get("seatGap", 0.0):
            errors.append(f"{m.id}: {'inner surface' if m.inner is not None else 'whole piece'} stands {gap:.3f} studs off "
                          f"the body ({tested} samples)")
        comps = vc_qa.island_components(m.geo)
        pieces = lib.open[name].get("pieces", {}).get(name, (1, None))  # {style: (allowed detached pieces, reason)}
        if len(comps) > pieces[0]:
            errors.append(f"{m.id}: {len(comps)} detached pieces")
        bulk, orn = bulk_over(m.envelope, structural(m.geo)), bulk_over(m.envelope, m.geo)
        cap = lib.open[name]["bulkCap"][gen]
        if bulk > cap:
            errors.append(f"{m.id}: bulk {bulk:.3f} studs over the envelope > cap {cap}")
        rows.append({"module": m.id, "triangles": m.geo.tris(), "bulkStuds": round(bulk, 3), "bulkCapStuds": cap,
                     "withOrnamentsStuds": round(orn, 3),
                     ("innerSurfaceMaxOffBodyStuds" if m.inner is not None else "deepestVertexOffBodyStuds"): round(gap, 4)})
    return errors, rows


def _sub(inst, group):
    return SimpleNamespace(id=inst.id, scales=inst.scales, cf=inst.cf, group=group,
                           mods=[m for m in inst.mods if vc.split_part(m.part)[0] in KIT_GROUPS[group]])


def slot_maximum(lib, race, inst):
    """Triangles of the heaviest character the slot table allows: fixed modules plus the heaviest option of every open slot
    (an outfit of a coupled slot counts as the sum of its pieces)."""
    worn = {n for s in open_slots(garment_slots(race["slots"])) for n in slot_styles(s)}
    swap = {vc.full_part(s["body"], None) for s in race["slots"] if "body" in s}
    fixed = sum(m.geo.tris() for m in inst.mods if not (m.style in worn if m.kind != "body" else m.part in swap))
    rows = {}
    for s in open_slots(race["slots"]):
        per = {}
        for o in s["options"]:
            per[o or "none"] = sum(m.geo.tris() for st, _, side in (e.partition(":") for e in option_mods(s, o))
                                   for m in lib.modules.values() if m.style == st and
                                   (m.kind == "body") == ("body" in s) and (not side or vc.split_part(m.part)[1] == side))
        rows[s["slot"]] = per
    return {"fixed": fixed, "bySlot": rows, "maximum": fixed + sum(max(r.values()) for r in rows.values())}


def kit_qa(lib, race, preset, report=False):
    """Per part group: all combinations of its open slots plus every option alone on the bare body; across groups every pair
    of options (kit_pair_qa). Returns (errors, record, leg instances)."""
    every = kit_instances(lib, kit_recipes(race, preset))
    insts = [i for i in every if i.recipe["group"] == "legs"]
    more = [i for i in every if i.recipe["group"] not in ("legs", "cross")]
    crossed = [i for i in every if i.recipe["group"] == "cross"]
    errors, modules = kit_module_qa(lib)
    alone = []
    for name, slot in lib.open.items():
        base = insts[0]
        mods = [m for m in base.mods if m.kind == "body"] + [m for (n, _p), m in sorted(lib.options.items()) if n == name]
        alone.append(SimpleNamespace(id=f"alone-{name}", mods=mods, scales=base.scales, cf=base.cf, group=group_of(slot)))
    subs = [_sub(i, i.recipe["group"]) for i in insts + more]
    combos = []
    for i in every:
        if i.tris > vc.MAX_CHARACTER_TRIS:
            errors.append(f"{i.id}: {i.tris} tris > {vc.MAX_CHARACTER_TRIS}")
        combos.append({"picks": i.recipe["picks"], "triangles": i.tris, **({"group": i.recipe["group"]} if more else {})})
    poke, e = ov.variant_poke_qa(alone + subs)
    errors += e
    pokes = {}
    for i in alone + subs:
        rep, e = vc_qa.assembled_qa(i, ov.rank_of, ov.is_fitted, ov.lower_ok, ov.ear_exempt, ov.vis_min,
                                    ov.eye_check if i.group == "head" else None)
        pokes[i.id] = {"pokes": rep["pokes"], "visible": rep["visible"], "eyes": rep.get("eyes")}
        errors += e
    pair_errs, pairs = kit_pair_qa(lib, every, report)
    vis_errs, vis = kit_visibility_qa(lib, alone + subs, report)
    skin = kit_skin_qa([i for i in alone + subs if i.group == "legs"])
    errors += pair_errs + vis_errs
    for i in insts:
        shod = i.recipe["picks"].get("footwear") != "foot_wraps" and not race.get("bareLegs", lambda picks: False)(i.recipe["picks"])
        n = sum(r["visibleFaces"] for r in skin[i.id].values())
        if shod and n:
            errors.append(f"{i.id}: {n} skin faces visible on lower legs/feet although boots are worn: {skin[i.id]}")
    if report:
        for r in modules:
            print("KITMODULE", r)
        for i in insts:
            print("KITCOMBO", i.id, i.tris, skin[i.id])
        for i in more + crossed:
            print("KITCOMBO", i.id, i.tris, i.recipe["picks"])
    rec = {"combinations": combos, "modules": modules, "pairs": pairs,
           "bodyPokes": {k: {"checked": sum(r["checkedVertices"] for r in v), "poking": sum(r["poking"] for r in v)}
                         for k, v in poke.items()},
           "layerPokes": {k: v["pokes"] for k, v in pokes.items()},
           "visibility": {"note": kit_visibility_qa.__doc__.split(". Hits")[0].replace("\n   ", ""), "rows": len(vis),
                          "rays": sum(r["rays"] for r in vis.values()),
                          "lowerLayerSeen": sum(r["lowerLayerSeen"] for r in vis.values()),
                          "otherPartSeen": [{"case": k, "rays": r["otherPartSeen"]} for k, r in vis.items() if r["otherPartSeen"]]},
           "skinVisible": {k: {p: r["visibleFaces"] for p, r in v.items()} for k, v in skin.items()}}
    if more:
        shoulders = [i for i in more if i.recipe["group"] == "torso"]
        skin_rep, e = hero_skin_qa(shoulders, race["skinZoneStyle"], race.get("coveredArms", False), race.get("bareTorso", {}))
        errors += e
        top = slot_maximum(lib, race, insts[0])
        if top["maximum"] > vc.MAX_CHARACTER_TRIS:
            errors.append(f"slot maxima add up to {top['maximum']} tris > {vc.MAX_CHARACTER_TRIS}")
        total = math.prod(len(s["options"]) for s in open_slots(race["slots"]))
        rec.update({
            "coverage": {"note": "every combination inside a part group; across groups every pair of options is worn "
                                 "together at least once (shell pair overlap only); the other full combinations are not built",
                         "byGroup": {g: sum(1 for i in every if i.recipe["group"] == g) for g in (*open_groups(race["slots"]), "cross")},
                         "crossGroupOptionPairs": cross_picks(race["slots"])[1], "fullCombinations": total},
            "triangleMaximum": top, "shoulderSkin": skin_rep,
            "eyes": {k: v["eyes"] for k, v in pokes.items() if v["eyes"]}})
        if report:
            print("KITMAX", top)
            print("KITCOVER", rec["coverage"])
            print("KITSHOULDER", skin_rep)
    return errors, rec, insts


def kit_spec(lib, race):
    """The slot table as data: what may be picked, and which module goes on which body part."""
    slots = []
    for s in race["slots"]:
        opts = []
        if "body" in s:
            opts = [{"option": o, "description": s["descriptions"][o], "excludesSlots": [],
                     "modules": {s["body"]: f"body.{s['body']}.{o}"}} for o in s["options"]]
        if "sets" in s:  # several modules per body part: keyed by part AND module slot
            for o in s["options"]:
                mods = {}
                for st, _, side in (e.partition(":") for e in option_mods(s, o)):
                    mods.update({m.slot: m.id for m in sorted(lib.modules.values(), key=lambda m: m.id) if m.style == st
                                 and m.kind != "body" and (not side or vc.split_part(m.part)[1] == side)})
                opts.append({"option": o or "none", "description": s["descriptions"][o], "styles": option_mods(s, o),
                             "excludesSlots": [], "modules": mods})
        for o in s["options"] if not opts else ():
            if o is None:
                opts.append({"option": "none", "modules": {}})
                continue
            st, _, side = o.partition(":")
            opts.append({"option": o, "description": ov.STYLES[st]["desc"], "excludesSlots": ov.STYLES[st]["excludes"],
                         "modules": {m.part: m.id for m in sorted(lib.modules.values(), key=lambda m: m.id)
                                     if m.style == st and m.kind != "body"
                                     and (not side or vc.split_part(m.part)[1] == side)}})
        slots.append({"slot": s["slot"], "open": len(s["options"]) > 1, "default": s["options"][0] or "none",
                      "bulkCapStuds": s.get("bulkCap"), "options": opts, **({"group": s["group"]} if "group" in s else {}),
                      **({"coupled": True} if "sets" in s else {})})
    n = 1
    for s in slots:
        n *= len(s["options"])
    return {"note": "Pick one option per slot; any combination is valid. Options of an open slot are single meshes: outer "
                    "surface over the envelope of all options of lower-ranked slots, inner surface on the bare body, so "
                    "they do not change with the other picks. layersWorn of such a module lists every layer it was "
                    "fitted over, not what one character wears. Fur and bone are ornaments: outside envelope and bulk cap.",
            "slots": slots, "combinations": n,
            "presetPicks": {p["id"]: {s["slot"]: p["picks"].get(s["slot"], s["options"][0]) or "none" for s in race["slots"]}
                            for p in race["presets"]}}


def render_kit(insts, out_dir, threads, prefix=""):
    """Contact sheets of all combinations (thigh to foot): columns = shins, rows = footwear."""
    out, written = Path(out_dir), []
    shins = list(dict.fromkeys(i.recipe["picks"]["shins"] for i in insts))
    feet = list(dict.fromkeys(i.recipe["picks"]["footwear"] for i in insts))
    for name, d, pose in (("front", (0, -1, 0.12), None), ("side", (1, 0, 0.12), None), ("rear", (0, 1, 0.12), None),
                          ("three-quarter", (0.8, -1, 0.3), None), ("bent", (0.8, -1, 0.2), vc.BENT_POSE)):
        col = bpy.data.collections.new("KIT")
        bpy.context.scene.collection.children.link(col)
        right = (-Vector(d)).cross(Vector((0, 0, 1))).normalized()
        objs = []
        for i in insts:
            p = i.recipe["picks"]
            step = 1.0 if pose else 0.62
            origin = Vector((0.0, 60.0, 0.0)) + right * (shins.index(p["shins"]) * step) + \
                Vector((0, 0, -feet.index(p["footwear"]) * (0.95 if pose else 0.72)))
            mods = [m for m in i.mods if vc.split_part(m.part)[0] in ("UpperLeg", "LowerLeg", "Foot")]
            inst = vc.instantiate(i.id, mods, ov.RIG, i.scales, origin, col, prefix="KIT", pose=pose,
                                  overrides=ov.skin_overrides(i.recipe))
            objs += [o for o, _m in inst.objs]
        bpy.context.view_layer.update()
        vc.set_render_visible(objs)
        lo, hi = vc.objs_bounds(objs)
        written.append(vc.render_ortho(out / f"{prefix}kit-{name}.png", lo, hi, d, resolution=(1800, 1800), samples=48,
                                       threads=threads, margin=1.05))
        for o in objs:
            bpy.data.objects.remove(o)
        bpy.data.collections.remove(col)
    return written


def finish_orc_spec(spec):
    spec["description"] = spec["description"].replace("(slice 1: orc war-leader)", "(orc war-leader plus eight kit presets)")
    spec["generator"] = spec["generator"].replace("hero_body.py,", "hero_body.py, hero_orc_kit.py, hero_orc_outfits.py, fur.py, grooves.py,", 1)
    spec["qa"]["faceGrooves"] = {
        "byHead": {f"body.Head.{k}": v for k, v in hok.GROOVE_QA.items()}, "vertexToleranceStuds": hok.grooves.TOL,
        "skinFaceToleranceStuds": hok.grooves.FACE_TOL, "minRecessStuds": hok.grooves.MIN_RECESS,
        "note": "scars are cut into the closed islands of the uncut brute head (grooves.py), one row per island; before bodyScale"}
    spec["heroBody"]["note"] = (
        "X/Z authored at final size, height through bodyScale (torso 0.838, upper arms 0.98, forearms 0.91, legs 1.176, feet 1.0, "
        "head 1.04 on all axes); sizeStuds, centres and attachments in heroBody.parts are BEFORE bodyScale, the final values are "
        "bodyTypes.hero_orc.scaled*; joint balls are checked at final size; wrist and grip attachments of the hands untouched")


# --------------------------------------------------------------------------- race table (others: RACE_MODULES)
RACES = {
    "orc": {
        "skinZoneStyle": tuple(hok.TORSO_SLOT["kitStyles"]),
        "bareTorso": hok.hoo.BARE_TORSO,
        "renderSheets": hok.render_sheets,
        "kit": ov,
        "hands": hands.RACES["orc"],
        "handPose": "grip",
        "register": register_orc_styles, "finishSpec": finish_orc_spec,
        "slots": ORC_SLOTS,
        "bodyType": "hero_orc",
        "proportions": "orc",  # hero_body.PROPORTIONS row: rounder, slimmer body, authored at final size
        "bodyTable": {  # Hand omitted on purpose (hands live at scale 1); body parts are authored at final size
            gen: hbd.PROPORTIONS["orc"]["bodyScale"].get(gen, (1.0, 1.0, 1.0))
            for gen in ("Head", "UpperTorso", "LowerTorso", "UpperArm", "LowerArm", "UpperLeg", "LowerLeg", "Foot")},
        "presets": [{
            "id": "hero_orc_v1", "name": "Orc war-leader", "role": "hero", "weaponClass": "axe",
            "weaponId": "AxeOrcWar", "twoHanded": True, "skin": "olive",
            "recolor": fur.with_shades({"OrcV_Iron": "OrcV_Hero_Iron", "OrcV_IronDark": "OrcV_Hero_IronBlack",
                        "OrcV_Cloth_Dark": "OrcV_LeatherDark", "OrcV_Cloth_Red": "OrcV_Leather",
                        "OrcV_Gold": "OrcV_Bronze", "OrcV_Cloth_Rag": "OrcV_LeatherTan",
                        "OrcV_Hair_Red": "OrcV_Hair_Black", "OrcV_Hair_Grey": "OrcV_Hair_Black",
                        "OrcV_Fur_Grey": "OrcV_Fur_Tawny"}),
            "body": {"Head": "brute", "Hand": "hero_grip"},  # the other parts get the hero_body style
            "picks": {"shins": "hero_greaves", "footwear": "hero_boots"},  # every other slot: its first option
        }, *hok.preset_rows()],
    },
}


# Explicit, heroes-only, named and capped findings (NOT orc_variants_baseline.txt). A finding is accepted only when it
# matches module + attachment + radius + sample count exactly and its outside count stays within maxOutside; everything
# else is an error. The hand wrist ball is the kit's 0.2 half ball (orc_body.JOINT_BALLS-style), which the orc hand does
# not contain: hands.py (scale 1, authored for the orc wrist) checks its own wrist_ball_r 0.12 half ball and passes it.
_WRIST_REASON = ("orc-specific: the orc hand is built around a wrist ball of r 0.12 (hands.py wrist_ball_r), which "
                 "hands.py's own check contains (handQa.ownWristBall, 0 outside); the shared 0.2 half ball reaches below "
                 "the taper from the wrist into the palm, so the hand does not contain all of it. Hands stay at scale 1, so it is not changed.")
ACCEPTED_FINDINGS = [
    {"id": "orc-hand-wrist-ball-left", "kind": "jointBall", "module": "body.LeftHand.hero_grip",
     "attachment": "LeftWristRigAttachment", "radius": 0.2, "mode": "half-Y", "samples": 76, "maxOutside": 20,
     "reason": _WRIST_REASON},
    {"id": "orc-hand-wrist-ball-right", "kind": "jointBall", "module": "body.RightHand.hero_grip",
     "attachment": "RightWristRigAttachment", "radius": 0.2, "mode": "half-Y", "samples": 76, "maxOutside": 20,
     "reason": _WRIST_REASON},
]
# Failures that could not be fixed: named, capped, listed in the spec as unresolved (never dropped). None for the orc.
UNRESOLVED_FAILURES = []


RACE_MODULES = {"dwarf": ("hero_dwarf", ()), "elf_m": ("hero_elf", ("m",)), "elf_f": ("hero_elf", ("f",)),  # module, race_row args
                "human_m": ("hero_human_kit", ("m",)), "human_f": ("hero_human_kit", ("f",))}


def activate_race(key):
    """The race row; for every race but the orc the module-level tables are REPLACED (one race per process), so no orc
    exception or overlap cap can carry over."""
    global KIT_ID, SOURCE_REL, CROSS_OK, KIT_PAIR_OK, ACCEPTED_FINDINGS, UNRESOLVED_FAILURES, ACCEPTED_NOTE
    if key == "orc":
        return RACES["orc"]
    name, args = RACE_MODULES[key]
    race = importlib.import_module(name).race_row(SimpleNamespace(**globals()), *args)
    KIT_ID, SOURCE_REL = race["kitId"], race["source"]
    CROSS_OK = {frozenset(k): v for k, v in race["crossOk"].items()}
    KIT_PAIR_OK = race["kitPairOk"]
    ACCEPTED_FINDINGS, UNRESOLVED_FAILURES = race["acceptedFindings"], race["unresolvedFailures"]
    ACCEPTED_NOTE = race["acceptedNote"]
    return race


ACCEPTED_NOTE = ("only the named, capped findings in qa.acceptedFindings (orc hand wrist ball); every other finding "
                 "is an error")


def build_recipe(race, preset, bare=False):
    body = {gen: hbd.style_name(race["proportions"]) for gen in hbd.BUILDERS}
    body.update(preset["body"])
    body.update(body_for(race["slots"], preset["picks"]))
    if "bodyFor" in race:  # paint variants of the body that follow other picks (the human underwear base)
        body.update(race["bodyFor"](preset["picks"]))
    rc = {"id": preset["id"] + ("_bare" if bare else ""), "name": preset["name"], "bodyType": race["bodyType"],
          "skin": preset["skin"], "recolor": preset["recolor"], "body": body, "mods": [] if bare else mods_for(race["slots"], preset["picks"])}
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


def check_balls(race_key, m, table):
    """ob.check_joint_balls for one body module; races with ballsAtScale are measured at final size."""
    s, att, saved = hbd.ball_scale(race_key, m.part), ob.att, ob.JOINT_BALLS
    geo = m.geo if s is None else m.geo.mapped(lambda v: vc.vmul(s, v))
    try:
        ob.JOINT_BALLS = table
        if s is not None:
            ob.att = lambda part, name: vc.vmul(s, att(part, name))
        return ob.check_joint_balls({m.part: ob.Solid(geo)})
    finally:
        ob.att, ob.JOINT_BALLS = att, saved


def hero_joint_ball_qa(lib, race_key):
    """Heroes-only coverage check for EVERY body part (ov.joint_ball_qa skips arms, legs and feet, heads): full balls
    with X stretch 1.0 (shoulder 0.22, elbow 0.20, knee 0.21, hip 0.19), half balls on torsos (waist, neck, both
    shoulders, hips), heads (neck) and ankles, the hand wrist. A non-covered ball is an ERROR unless it matches an
    ACCEPTED_FINDINGS or UNRESOLVED_FAILURES entry exactly (module, attachment, radius, samples) and stays within its
    cap on the outside count. Returns (results, errors, accepted, unresolved)."""
    results, errors, accepted, unresolved = [], [], [], []
    st = hbd.style_name(race_key)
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
        for r in check_balls(race_key, m, table):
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
    return results, errors, accepted, unresolved


# --------------------------------------------------------------------------- forearm to hand transition
WRIST_MIN_COVER = 0.90      # hand width and depth at the arm end, as a share of the forearm end
WRIST_NECK_DROP = 0.90      # a section below this share of BOTH sides' maxima is a neck
WRIST_NECK_REACH = 0.14     # studs below the arm end that are searched for a neck
WRIST_BENDS = (-76, -35, 35, 76)
WRIST_TOL = 0.004           # studs a resting hand vertex may stand off the forearm
WRIST_BENT_TOL = 0.02       # the same for the joint region of a bent wrist
WRIST_NOTCH = 0.80          # reach on the outer side of the bend, as a share of the smaller of its two ends
# outline in 0.02 slices below the arm end (hands.wrist_profile); the bounding-box checks cannot see these
WRIST_FLANK = 0.60          # grip, wide wrists: rear depth beside the handle channel, share of the depth at the arm end
WRIST_FLANK_MIN_A = 0.20    # below this wrist half X (elves) the channel leaves no flank to measure
WRIST_LIP = 0.015           # the rear-most point recedes at most this much per slice (ledge, chopped stump)
WRIST_STEP = 0.0165         # the +X outline grows at most this much per slice (slab, knob)


def _reach(solids, origin, d, step=0.004, limit=0.6):
    r = 0.0
    while r < limit and any(s.inside(origin + d * (r + step)) for s in solids):
        r += step
    return r


def wrist_fit_qa(lib, race_key, poses, wrist_end):
    """Per side at final size, in the hand part frame: at the arm end (last full ring of the forearm) the hand covers the
    forearm and does not stand outside it, its sections have no neck below, and with the wrist bent (about X and Z) the
    carpal end neither leaves the forearm nor opens a notch on the outer side. Returns (rows, errors)."""
    rows, errors = [], []
    row = hbd.PROPORTIONS[race_key]["lowerArm"]
    st = hbd.style_name(race_key)
    for side, pose in zip(("Right", "Left"), poses):
        arm_mod = next(m for m in lib.modules.values() if m.kind == "body" and m.part == f"{side}LowerArm" and m.style == st)
        hand = lib.modules[f"body.{side}Hand.{hand_style(pose)}"].geo
        # always the final size: the hand is not scaled, the forearm is (bodyScale), also without ballsAtScale
        scale = Vector(hbd.PROPORTIONS[race_key]["bodyScale"].get("LowerArm", (1.0, 1.0, 1.0)))
        att = f"{side}WristRigAttachment"
        pivot = ov.RIG.att(f"{side}Hand", att)
        shift = pivot - vc.vmul(scale, ov.RIG.att(arm_mod.part, att))
        arm = arm_mod.geo.mapped(lambda v: vc.vmul(scale, v) + shift)
        end = row["rows"][-1][0] * scale.y + shift.y
        bottom = row["bottom"] * scale.y + shift.y
        label = f"wrist fit {side}Hand.{pose}"
        a_w, a_d = hbd.size_at(arm, end)
        cover = []
        for y in (end, bottom):
            size = hbd.size_at(hand, y) or (0.0, 0.0)
            cover.append((size[0] / a_w, size[1] / a_d))
        cover_w, cover_d = min(c[0] for c in cover), min(c[1] for c in cover)
        if min(cover_w, cover_d) < WRIST_MIN_COVER:
            errors.append(f"{label}: covers only {cover_w:.3f} x {cover_d:.3f} of the forearm end (< {WRIST_MIN_COVER})")
        arm_solid = ob.Solid(arm)
        arm_tree = BVHTree.FromPolygons([tuple(v) for v in arm.verts], [tuple(f) for f in arm.faces])
        off = lambda v: 0.0 if arm_solid.inside(v) else arm_tree.find_nearest(v)[3]  # noqa: E731
        outside = max((off(v) for v in hand.verts if v.y >= end), default=0.0)
        if outside > WRIST_TOL:
            errors.append(f"{label}: hand stands {outside:.4f} studs outside the forearm above the arm end")
        secs = []
        for k in range(int(WRIST_NECK_REACH / 0.01) + 1):
            secs.append(hbd.size_at(hand, end - 0.01 * k) or (0.0, 0.0))
        necks = []
        for axis, name in ((0, "width"), (1, "depth")):
            vals = [q[axis] for q in secs]
            for k in range(1, len(vals) - 1):
                if vals[k] < WRIST_NECK_DROP * min(max(vals[:k]), max(vals[k + 1:])):
                    necks.append((name, round(end - 0.01 * k, 3), round(vals[k], 3)))
        if necks:
            errors.append(f"{label}: neck below the arm end {necks[:4]}")
        joint = [v for v in hand.verts if (v - pivot).length <= min(wrist_end) + 0.01]  # the carpal end
        worst_out, worst_notch = 0.0, 9.0
        for axis in ("X", "Z"):
            for deg in WRIST_BENDS:
                rot = Matrix.Rotation(math.radians(deg), 3, axis)
                bent = hand.mapped(lambda v: pivot + rot @ (v - pivot))
                for v in joint:
                    q = pivot + rot @ (v - pivot)
                    if q.y > end:
                        worst_out = max(worst_out, off(q))
                swing = rot @ Vector((0.0, -1.0, 0.0))
                outer = -Vector((swing.x, 0.0, swing.z)).normalized()
                solids = (arm_solid, ob.Solid(bent))
                reach = [_reach(solids, pivot, Matrix.Rotation(math.radians(deg * k / 8), 3, axis) @ outer)
                         for k in range(9)]
                worst_notch = min(worst_notch, min(reach) / max(min(reach[0], reach[-1]), 1e-6))
        if worst_out > WRIST_BENT_TOL:
            errors.append(f"{label}: bent wrist pokes {worst_out:.4f} studs through the forearm")
        if worst_notch < WRIST_NOTCH:
            errors.append(f"{label}: bent wrist opens a notch (reach {worst_notch:.3f} of the sides)")
        profile = hands.wrist_profile(hand, end, wrist_end[0])
        if pose == "grip" and wrist_end[0] >= WRIST_FLANK_MIN_A and profile["flank"] < WRIST_FLANK:
            errors.append(f"{label}: hollow beside the handle channel (flank {profile['flank']:.3f} < {WRIST_FLANK})")
        if profile["lip"] > WRIST_LIP:
            errors.append(f"{label}: ledge or lip at the rear (recedes {profile['lip']:.4f} per slice)")
        if profile["step"] > WRIST_STEP:
            errors.append(f"{label}: step in the back-of-hand outline (+X grows {profile['step']:.4f} per slice)")
        rows.append({"part": f"{side}Hand", "pose": pose, "armEndY": round(end, 4), "forearmEndStuds": vc.r4((a_w, a_d)),
                     "cover": vc.r4((cover_w, cover_d), 3), "outsideStuds": round(outside, 4), "necks": len(necks),
                     "bentOutsideStuds": round(worst_out, 4), "bentNotchRatio": round(worst_notch, 3),
                     "rearLipStuds": round(profile["lip"], 4), "plusXStepStuds": round(profile["step"], 4),
                     **({"flankRatio": round(profile["flank"], 3)}
                        if pose == "grip" and wrist_end[0] >= WRIST_FLANK_MIN_A else {})})
    return rows, errors


def kit_relaxation_report(lib, race_key):
    """Every hero joint ball smaller or less X-stretched than the shared kit's (orc_body.JOINT_BALLS), with what the
    KIT value would measure on the hero's own part (outside/samples), plus the rows the hero adds."""
    st = hbd.style_name(race_key)
    relaxed, added = hbd.kit_relaxations(race_key, ob.JOINT_BALLS)
    for r in relaxed:
        m = next(m for m in lib.modules.values() if m.kind == "body" and m.part == r["part"] and
                 (m.style == st or m.part == "Head"))
        res = check_balls(race_key, m, [(r["part"], r["attachment"], r["kit"][0], r["kit"][1], r["kitMode"])])[0]
        r["kitValuesMeasured"] = {"outside": res["outside"], "samples": res["samples"]}
    return relaxed, added


SKIN_MATS = ("Orc_Body_Skin", "Orc_Body_SkinDark")  # skin SLOT names shared by all hero races (overridden by the tone)
SKIN_ZONE_REACH = 0.30  # studs from the pauldron shell surface
SKIN_RIM_BAND = 0.12    # studs above the pauldron's lowest edge that are not judged (the bare arm continues there)


def _open_at(soup, o, d):
    """True when the four rays 0.01 studs beside the ray from o along -d meet a back face too: one ray alone along a silhouette
    edge is rounding, not an opening."""
    near = [soup.ray(o + s * 0.01, -d) for t in (d.orthogonal().normalized(),) for q in (t, d.cross(t)) for s in (q, -q)]
    return all(h is not None and h[1].dot(d) < -1e-6 for h in near)


def bare_shoulder_rows(inst, items, soup, sides=("Left", "Right")):
    """Shoulders without any pauldron: the arm is bare by design, so what must hold is that the shoulder is closed. Rays from
    160 directions on a 7 x 7 lattice (0.09 studs) around the shoulder joint must first meet the FRONT of a face (never
    look into an open or hollow part, see _open_at), and arm skin must really be seen. Returns (rows, errors)."""
    rows, errors = [], []
    dirs = [d for d in ob.sphere_points(160) if d.y >= -0.2]
    for side in sides:
        part = f"{side}UpperArm"
        p = inst.cf[part] @ vc.vmul(inst.scales[part], ov.RIG.att(part, f"{side}ShoulderRigAttachment"))
        rays = back = bare = 0
        for d in dirs:
            u = d.orthogonal().normalized()
            v = d.cross(u)
            for i in range(-3, 4):
                for j in range(-3, 4):
                    o = p + (u * i + v * j) * 0.09 + d * 4.0
                    h = soup.ray(o, -d)
                    if h is None:
                        continue
                    rays += 1
                    back += h[1].dot(d) < -1e-6 and _open_at(soup, o, d)
                    bare += items[h[2]].mod.part == part and items[h[2]].mod.kind == "body"
        rows.append({"part": part, "zone": None, "rays": rays, "backFacesSeen": back, "bareArmSeen": bare,
                     "checkedFaces": 0, "visibleFaces": 0})
        if back or not bare:
            errors.append(f"{inst.id}: bare {part}: {back}/{rays} rays look into a back face, {bare} see the arm")
    return rows, errors


def bare_torso_row(inst, items, soup):
    """The bare-chest counterpart of bare_shoulder_rows: rays from the same directions on an 11 x 15 lattice (0.12 studs) around
    the centre of the upper torso must meet the FRONT of a face, and torso skin must really be seen. A back face
    counts only when the four rays 0.01 studs beside it see one too: a single ray along a silhouette edge is rounding."""
    centre = inst.cf["UpperTorso"].translation
    rays = back = bare = 0
    for d in (d for d in ob.sphere_points(160) if d.y >= -0.2):
        u = Vector((0, 1, 0)).cross(d)
        u = u.normalized() if u.length > 1e-3 else Vector((1, 0, 0))
        v = d.cross(u)
        for i in range(-5, 6):
            for j in range(-7, 8):
                o = centre + (u * i + v * j) * 0.12 + d * 6.0
                h = soup.ray(o, -d)
                if h is None:
                    continue
                rays += 1
                back += h[1].dot(d) < -1e-6 and _open_at(soup, o, d)
                bare += items[h[2]].mod.part == "UpperTorso" and items[h[2]].mod.kind == "body"
    row = {"part": "UpperTorso", "zone": None, "rays": rays, "backFacesSeen": back, "bareTorsoSeen": bare, "checkedFaces": 0,
           "visibleFaces": 0}
    return row, [f"{inst.id}: bare torso: {back}/{rays} rays look into a back face, {bare} see the chest"] if back or not bare else []


def hero_skin_qa(insts, zone_style, covered_arms=False, bare_torso=None):
    """No skin may be VISIBLE in the shoulder zone: every skin face of a body part (head and hands excepted) whose
    centre lies within SKIN_ZONE_REACH studs of a pauldron module's shell and at least SKIN_RIM_BAND above its lowest edge
    (arm top, arm sides, torso side under the arm; the open rim band is where the bare arm continues) must be hidden: no
    ray from the face centre along any of 160 lattice directions on its outer side that are not steeper than 12 degrees
    below the horizon (every camera the previews use sits level or above) may leave the assembled character. Looking up
    from below under the flared lower rim is NOT judged. covered_arms: the race's arms are cloth (body row "sleeves"), so
    having no skin face to test is the expected result (a function of the instance for a race whose arms are bare under
    some picks: a character with no shoulder piece goes through bare_shoulder_rows, which demands arm skin).
    bare_torso {style: reason}: RULE FOR A BARE CHEST. A character wearing one of these styles shows torso skin by design, so
    (1) the torso faces are not required to be hidden, (2) the arm faces under each worn shoulder piece still are, exactly as
    above, and (3) what stays bare must be closed and really bare: every shoulder without a piece passes bare_shoulder_rows and
    the torso passes bare_torso_row (no ray may look into a back face, skin must be seen). Returns (report, errors)."""
    rep, errors = {}, []
    bare_torso = bare_torso or {}
    dirs = [d for d in ob.sphere_points(160) if d.y >= -0.2]
    for inst in insts:
        items = vc_qa.build_items(inst, ov.rank_of)
        soup = vc_qa.Soup(items)
        zones = [it for it in items if it.mod.style in ((zone_style,) if isinstance(zone_style, str) else zone_style)]
        rows, bare = [], any(m.style in bare_torso for m in inst.mods)
        if bare:
            sides = [s for s in ("Left", "Right") if not any(z.mod.part.startswith(s) for z in zones)]
            shoulder_rows, e1 = bare_shoulder_rows(inst, items, soup, sides)
            torso_row, e2 = bare_torso_row(inst, items, soup)
            rows += shoulder_rows + [torso_row]
            errors += e1 + e2
        elif not zones and not isinstance(zone_style, str):  # pauldron slot is open and empty
            rep[inst.id], e = bare_shoulder_rows(inst, items, soup)
            errors += e
            continue
        for zone in zones:
            lo, _hi = zone.bounds()
            ztree = BVHTree.FromPolygons([tuple(v) for v in zone.verts], [tuple(f) for f in zone.faces])
            by_part = {}
            for it in items:
                if it.mod.kind != "body" or vc.split_part(it.mod.part)[0] in ("Head", "Hand"):
                    continue
                if bare and "Torso" in it.mod.part:
                    continue  # rule (1) of the bare chest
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
            if bare and not by_part.get(zone.mod.part, {}).get("checkedFaces"):
                errors.append(f"{inst.id}: no arm skin face tested under {zone.key}")
            for part, row in sorted(by_part.items()):
                rows.append(dict(row, zone=zone.key, part=part))
                if row["visibleFaces"]:
                    errors.append(f"{inst.id}: {row['visibleFaces']}/{row['checkedFaces']} skin faces of {part} are "
                                  f"visible in the {zone.key} zone (e.g. {row['visibleAt'][:3]})")
        covered = covered_arms(inst) if callable(covered_arms) else covered_arms
        if not (zones or bare) or not (rows or covered):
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
        if m.kind == "body" and gen != "Head" and m.geo.tris() > 2000:  # a race may raise the shared cap for its head only
            errors.append(f"{mid}: {m.geo.tris()} tris > 2000")
    t_errs, rows = hbd.check_targets(race_key, geos)
    return errors + t_errs, rows


def rgb(name):
    return [int(v) for v in cc.PALETTE[name][0]]


def hand_checks(lib, hand_rig, hand_report, poses):
    """Right module == hand_geo output, left module == the mirror of its own pose; hands carry no Fit."""
    errs = []
    right_hand, left_src = hand_rig[poses[0]], hand_rig[poses[1]]
    r = lib.modules[f"body.RightHand.{hand_style(poses[0])}"].geo
    left = lib.modules[f"body.LeftHand.{hand_style(poses[1])}"].geo
    for pose in dict.fromkeys(poses):
        if hands.geo_hash(hand_rig[pose]) != hand_report["poses"][pose]["info"]["hash"]:
            errs.append(f"hand_geo output hash differs from the QA build ({pose})")
    if [tuple(v) for v in r.verts] != [tuple(v) for v in right_hand.verts] or r.faces != right_hand.faces:
        errs.append("right hand module is not hand_geo output unchanged")
    mir = left_src.mirrored_x()
    if [tuple(v) for v in left.verts] != [tuple(v) for v in mir.verts] or left.faces != mir.faces:
        errs.append(f"left hand module is not mirrored_x of the {poses[1]} hand")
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


def render_bare(inst, lib, rc, out_dir, threads, prefix=""):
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
        written.append(vc.render_ortho(out / f"{prefix}body-{view}.png", lo, hi, d, resolution=(1200, 1200), samples=32,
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
        written.append(vc.render_ortho(out / f"{prefix}body-bent-{view}.png", lo, hi, d, resolution=(1200, 1200), samples=32,
                                       threads=threads, margin=1.06))
    return written


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="heroes.py")
    p.add_argument("--out", default=None, help="default: the race's own source file")
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None, help="preview directory")
    p.add_argument("--race", "--races", dest="race", default="orc", choices=["orc", *RACE_MODULES])
    p.add_argument("--bare-body", action="store_true",
                   help="render the BARE body (body + head + hands, no garments) standing and bent to --render "
                        "(default assets/previews/race-heroes-v1) as body-*.png; saves nothing")
    p.add_argument("--kit-only", action="store_true", help="with --render: only the kit-*.png contact sheets")
    p.add_argument("--sheets-only", action="store_true", help="with --render: only the preset contact sheets of the race")
    p.add_argument("--no-render", action="store_true")
    p.add_argument("--report-only", action="store_true", help="print QA errors and still render; saves nothing")
    p.add_argument("--threads", type=int, default=4)
    return p.parse_args(argv)


def main():
    args = parse_args()
    race = activate_race(args.race)
    out = Path(args.out or REPO / SOURCE_REL).resolve()
    if out.exists() and not args.bare_body:
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    # ---- hands (QA build once; a pose is hand_geo(P, pose), always a right hand)
    hand_rig, hand_report = hands.build_race(race["hands"])
    poses = hand_poses(race)
    errors = [f"hands: {e}" for e in hand_report["errors"]]
    # ---- kit hooks (default-preserving in orc_variants): hero tables replace the enemy tables in this process only
    race["register"]()
    install_hero_rig(race["proportions"])  # after the hands: hands.py reads the unchanged wrist through ob.att
    register_hero_body(race["proportions"])
    ov.BODY_TYPES.clear()
    ov.BODY_TYPES[race["bodyType"]] = race["bodyTable"]
    assert "Hand" not in race["bodyTable"]
    for pose in dict.fromkeys(poses):
        ov.BODY_STYLES["Hand"][hand_style(pose)] = hero_hand_builder(hand_rig[pose])
        ov.PREFITTED.add(("Hand", hand_style(pose)))
    ov.KIT_ID, ov.SOURCE_REL = KIT_ID, SOURCE_REL
    ov.LIB_NAME, ov.VAR_NAME = "Eldoria | Race Heroes Modules", "Eldoria | Race Heroes"
    ov.MESH_PREFIX = race.get("meshPrefix", ov.MESH_PREFIX)
    recipes = [build_recipe(race, p, bare=args.bare_body) for p in race["presets"]]
    errs = ov.validate_recipes(recipes)
    if errs:
        raise SystemExit("recipe validation failed:\n" + "\n".join(errs))
    fits = ov.build_fits()
    lib = HeroLibrary(fits, race["slots"], race.get("bodyBase"))
    kit_rcs = [] if args.bare_body else kit_recipes(race, race["presets"][0])
    kit_errs = ov.validate_recipes(kit_rcs)
    if kit_errs:
        raise SystemExit("kit validation failed:\n" + "\n".join(kit_errs))
    for rc in recipes + kit_rcs:
        ov.resolve(rc, lib)
    errors += hand_checks(lib, hand_rig, hand_report, poses)
    ov.create_library_objects(lib)
    errors += ov.module_qa(lib)
    balls, ball_errors, accepted, unresolved = hero_joint_ball_qa(lib, race["proportions"])
    errors += ball_errors
    own_wrists = {pose: hand_report["poses"][pose]["wristBall"] for pose in dict.fromkeys(poses)}
    for pose, w in own_wrists.items():
        if w["outside"]:
            errors.append(f"hands.py own wrist ball {w['radius']} ({pose}) not contained ({w['outside']}): the "
                          "accepted wrist findings would lose their reason")
    wrist_fit, wrist_errors = wrist_fit_qa(lib, race["proportions"], poses, race["hands"]["wrist_end"])
    errors += wrist_errors
    for r in wrist_fit:
        print("WRIST-FIT", r)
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
        for f in render_bare(insts[0], lib, recipes[0], args.render or str(REPO / PREVIEW_REL), args.threads,
                             race.get("renderPrefix", "")):
            print("RENDER", f)
        return
    insts, e2 = ov.assemble_all(lib, recipes)
    errors += e2
    poke, e3 = ov.variant_poke_qa(insts)
    errors += e3
    layer, e4 = ov.layer_qa(insts)
    errors += e4
    cross_errs, cross_rec = hero_cross_qa(insts, lib.open, report=args.report_only)
    errors += cross_errs
    kit_errs, kit_rec, kit_insts = kit_qa(lib, race, race["presets"][0], report=args.report_only)
    errors += kit_errs
    skin_rep, skin_errs = hero_skin_qa(insts, race["skinZoneStyle"], race.get("coveredArms", False), race.get("bareTorso", {}))
    errors += skin_errs + outfit_errors(race) + (fur.shade_errors(race["presets"]) if fur.UNDER in cc.PALETTE else [])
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
          "layerQa": layer, "crossQa": cross_rec, "kitQa": kit_rec, "skinVisibleInShoulderZone": {"directions": "160 lattice directions, none steeper than 12 deg below horizon",
                                        "perInstance": skin_rep},
          "pokeToleranceStuds": vc.POKE_TOL, "jointBalls": balls,
          "jointBallRelaxationsVsKit": relaxed, "jointBallsAddedByHero": added,
          "wristFit": {"minCover": WRIST_MIN_COVER, "bendsDeg": list(WRIST_BENDS), "sides": wrist_fit},
          "handQa": {"race": race["hands"]["race"], "pose": race["handPose"], "errors": hand_report["errors"],
                     "warnings": hand_report["warnings"],
                     "ownWristBall": own_wrists[poses[0]] if poses[0] == poses[1] else own_wrists,
                     "gripEnclosure": hand_report["poses"][poses[0]].get("gripEnclosure")},
          "triangleTotals": {i.id: i.tris for i in insts}}
    if errors and not args.report_only:
        raise SystemExit(f"QA failed: {len(errors)} errors")
    spec = None
    if not errors or args.report_only:  # report-only builds the spec too (to exercise it) but never writes it
        spec = build_spec(lib, fits, recipes, insts, qa, race, hand_rig)
        qa["heroBodyTargets"] = body_rows
        spec["heroBody"]["targets"] = body_rows
        spec["kit"] = kit_spec(lib, race)
        spec["heroBody"]["jointBallRelaxationsVsKit"] = {
            "note": "hero joint balls smaller or less X-stretched than the shared kit's (orc_body.JOINT_BALLS); the "
                    "rounder, slimmer hero limbs cannot hold the kit values. kitValuesMeasured is what the KIT ball "
                    "measures on the hero's own part (outside/samples); no further loosening beyond this list",
            "relaxed": relaxed, "addedByHero": added}
        spec["heroBody"]["jointBallsStuds"] = {
            "shoulderArm": 0.22, "elbow": 0.20, "knee": 0.21, "hip": 0.19, "xStretch": 1.0,
            "torsoShoulderHalf": 0.15, "headNeckHalf": 0.20, "torsoWaistNeckHalf": 0.20,
            "unresolved": [e["id"] for e in unresolved]}
        if "finishSpec" in race:
            race["finishSpec"](spec)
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
    if args.render and not args.no_render and "renderSheets" in race:
        for f in race["renderSheets"](insts[1:], str(Path(args.render).resolve()), args.threads):
            print("RENDER", f)
    if args.render and not args.no_render and not args.sheets_only:
        kit_files = render_kit(kit_insts, str(Path(args.render).resolve()), args.threads, race.get("renderPrefix", ""))
        for f in kit_files + ([] if args.kit_only else render_hero(insts[:1], lib, str(Path(args.render).resolve()), args.threads)):
            print("RENDER", f)


def hero_body_spec(spec, lib, insts, race, rc):
    """Own size, centre and attachments (relative to that centre) per part, as human_body writes them, instead of the
    reference part box: patches the module rows and the body-type table, adds spec['heroBody']."""
    parts = {}
    for part in vc.PARTS:
        mods = [m for m in lib.modules.values() if m.kind == "body" and m.part == part]
        m = next((m for m in mods if m.style == hbd.style_name(race["proportions"])), mods[0]) if race.get("bodyBase") else mods[0]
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
    used = {n for s in garment_slots(race["slots"]) for n in slot_styles(s)}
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
                      "left": "mirrored_x of the right hand" if len(set(hand_poses(race))) == 1 else
                      f"mirrored_x of the hand_geo {hand_poses(race)[1]} pose", "skinMaterial": "Orc_Body_Skin (mapped to the preset skin tone)"},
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
