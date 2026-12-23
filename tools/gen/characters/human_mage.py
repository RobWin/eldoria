"""Archmage clothing kit for the modular human body (human_body.py): robe, bell sleeves, cowl, flowing cloak, belt, tome, plus the old
wizard's long white beard, moustache, brows and side hair.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/human_mage.py -- \
    [--out assets/source/eldoria-characters-human-mage-v1.blend] [--specs assets/specs] \
    [--render assets/previews/characters-human-mage-v1] [--threads N]

  --showcase [--staff assets/source/eldoria-weapon-staff-elf-moonwood-v1.blend] --render DIR
      previews only (never writes the kit .blend or the spec): body + all mage pieces at scale 1.0, a staff in
      the right hand, front / side / rear / three-quarter in the neutral, the bent test and a staff-holding pose.
  --export DIR     one vertex-coloured FBX per piece (tools/gen/export_vertex_colors.py), the .blend is not written
  --pieces-sheet   with --render: also the flat piece sheet

Every piece is an addon of one R15 host part (human_body.assemble places it and applies the host's body-type
scale), exactly like human_bandit.py. Cloth is a closed shell wrapped round the body mesh of its host by ray casts
(human_bandit.Wrap / Envelope / grid_shell are imported read-only). No belly variants: the kit is meant for the
reference, thin, lean, strong, tall and short body types; a fat body needs its own variants (not built).
Glow (gem, rune trim, tome rune) is a plain bright vertex-colour material: no Neon, no particles.
Boss scale: assemble has no uniform scale; a boss is a uniform Studio-side scale of body + staff (e.g. 1.4x).
Draft art; welding, scaling and fit are unverified in Studio. Deterministic, no randomness.
"""
import argparse
import hashlib
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent))
import chars_common as cc  # noqa: E402
import orc_body as orc  # noqa: E402
import human_body as hb  # noqa: E402
import human_bandit as hbd  # noqa: E402  (read-only: Wrap, Envelope, grid_shell, cord, noise)

KIT_ID = "characters-human-mage-v1"
REPO = HERE.parents[2]
SOURCE_REL = f"assets/source/eldoria-{KIT_ID}.blend"
PREFIX = "Mage_"
MAX_PIECE_TRIS = 4000
MAX_MAGE_TRIS = 8800  # all mage pieces together (beard, hair and brows included)
MAX_CHARACTER_TRIS = 20000  # body (11,172) + all pieces, assembled
TAU = 2 * math.pi
FRONT, BACK = hbd.FRONT, hbd.BACK
Wrap, Envelope, grid_shell, cord, ragged, noise = hbd.Wrap, hbd.Envelope, hbd.grid_shell, hbd.cord, hbd.ragged, hbd.noise

_COLOURS = {
    "Midnight": (26, 34, 88), "Violet": (74, 40, 126), "VioletDeep": (38, 22, 70), "Gold": (222, 176, 70),
    "Ivory": (236, 228, 204), "Glow": (178, 250, 255), "Rune": (96, 226, 255), "Leather": (66, 44, 36),
    "HairWhite": (240, 240, 236), "HairSilver": (206, 210, 220), "HairShade": (168, 174, 190),
    "VioletShade": (58, 30, 104),
}
AGED_SKIN = (214, 172, 146)  # paler, slightly greyed fair skin of an old man; material Human_Skin_Aged (tone "aged")
cc.PALETTE["Human_Skin_Aged"] = (AGED_SKIN, 0.0, 0.62)
for _n, _rgb in _COLOURS.items():
    cc.PALETTE[PREFIX + _n] = (_rgb, 0.4 if _n == "Gold" else 0.0, 0.45 if _n == "Gold" else 0.85)
(MIDNIGHT, VIOLET, VIOLETDEEP, GOLD, IVORY, GLOW, RUNE, LEATHER, HWHITE, HSILVER, HSHADE,
 VSHADE) = (
    PREFIX + n for n in _COLOURS)

NOD_POSE = {"Neck": (-8, 0, 0)}  # head pitched down (Motor6D Transform, degrees); the beard is checked in it
TURN_POSE = {"Neck": (0, 20, 0)}  # and turned
HOLD_POSE = {"RightShoulder": (25, 0, 0), "RightElbow": (55, 0, 0), "RightWrist": (10, 0, 0),
             "LeftShoulder": (10, 0, 0), "LeftElbow": (25, 0, 0)}
STAFF_DEFAULT_LENGTH = 1.7  # metres, placeholder cylinder


# --------------------------------------------------------------------------- small helpers
def gauss(d, s):
    return math.exp(-(d / s) ** 2)


def dist_to(a, centre):
    """Absolute angular distance of a to a centre angle."""
    return abs(math.remainder(a - centre, TAU))


def solid(g, verts, faces, mat):
    """Closed island with outward faces: flips every face when the signed volume is negative."""
    vs = [Vector(v) for v in verts]
    vol = 0.0
    for f in faces:
        for k in range(1, len(f) - 1):
            vol += vs[f[0]].dot(vs[f[k]].cross(vs[f[k + 1]])) / 6.0
    if vol < 0:
        faces = [list(reversed(f)) for f in faces]
    g.add(vs, faces, mat)


def slab(g, c, ax, ay, az, mat):
    """Box centred at c with half-extent vectors ax, ay, az."""
    verts = [Vector(c) + sx * Vector(ax) + sy * Vector(ay) + sz * Vector(az)
             for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    faces = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
    solid(g, verts, faces, mat)


def diamond(g, c, ax, ay, az, mat):
    """Flat octahedron (8 triangles) with half-extent vectors ax, ay, az."""
    c, ax, ay, az = Vector(c), Vector(ax), Vector(ay), Vector(az)
    verts = [c + ax, c - ax, c + ay, c - ay, c + az, c - az]
    faces = [[0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4], [2, 0, 5], [1, 2, 5], [3, 1, 5], [0, 3, 5]]
    solid(g, verts, faces, mat)


def lining(g, f0, e, mat):
    """Re-colour the inner cell faces of the shell added since face f0 (the inside of a sleeve or hood). The
    face lists wind the outer faces inward and the inner faces outward (make_mesh recalculates the normals)."""
    for k in range(f0, len(g.faces)):
        f = g.faces[k]
        vs = [g.verts[i] for i in f]
        if len(vs) < 4 or g.mats[k] == mat:
            continue
        n = (vs[2] - vs[0]).cross(vs[3] - vs[1])
        c = sum(vs, Vector()) / len(vs)
        out = Vector((c.x - e.cx, 0.0, c.z - e.cz))
        if n.length > 1e-9 and out.length > 1e-9 and n.dot(out) > 0.5 * n.length * out.length:
            g.mats[k] = mat


def runes(g, w, row, cols, scale=1.0, lift=0.0):
    """Glowing diamonds on the outside of a Wrap row, one per listed column."""
    for i in cols:
        i0, i1 = i % len(w.angles), (i + 1) % len(w.angles)
        a = w.point(i0, row, w.gap + w.th + lift)
        b = w.point(i1, row, w.gap + w.th + lift)
        c = (a + b) / 2
        t = (b - a)
        out = Vector((c.x - w.env.cx, 0.0, c.z - w.env.cz)).normalized()
        c = c + out * 0.004
        diamond(g, c, t * 0.30 * scale, Vector((0, 0.075 * scale, 0)), out * 0.014, RUNE if i % 2 else GLOW)


def bar(g, c, tangent, height, length, mat):
    """Flat rune bar lying on a surface (box)."""
    t = Vector(tangent).normalized()
    slab(g, c, t * length / 2, Vector((0, height / 2, 0)), t.cross(Vector((0, 1, 0))) * 0.012, mat)


def sheet_shell(g, e, angles, ts, prof, th, closed, mat, cells=None):
    """Thick panel from a profile: prof(a, t) -> (radius, y) of the inner surface (t = 0 hem .. 1 top); the
    thickness goes along the profile normal in the (radial, vertical) plane, so near-horizontal parts keep it."""
    n = len(angles)
    nu = n if closed else n - 1
    inner, outer = [], []
    for a in angles:
        prow = [prof(a, t) for t in ts]
        irow, orow = [], []
        for j, (r, y) in enumerate(prow):
            r0, y0 = prow[max(j - 1, 0)]
            r1, y1 = prow[min(j + 1, len(prow) - 1)]
            dr, dy = r1 - r0, y1 - y0
            ln = math.hypot(dr, dy) or 1.0
            nr, ny = dy / ln, -dr / ln
            irow.append(e.point(y, a, r))
            orow.append(e.point(y + ny * th, a, r + nr * th))
        inner.append(irow)
        outer.append(orow)
    grid_shell(g, nu, len(ts) - 1, closed, lambda i, j: outer[i][j], lambda i, j: inner[i][j], cells, mat)
    return inner, outer


def ellipse_r(a, rx, rz):
    """Radius of an axis-aligned ellipse (half-width rx along x, half-depth rz along z) in direction a."""
    return 1.0 / math.sqrt((math.cos(a) / rx) ** 2 + (math.sin(a) / rz) ** 2)


# --------------------------------------------------------------------------- torso
V_TS = [0, 0.1, 0.32, 0.52, 0.68, 0.82, 0.92, 1.0]  # dense over the shoulder dome


def robe_torso(e, fat):
    g = orc.Geo()
    w = Wrap(e, -0.93, 0.80, gap=0.04, th=0.03, segs=30, ts=V_TS, snug=True, hang=True)
    c = w.col(FRONT)

    def half(j):
        """Half width in cells of the ivory under-robe at row j: a V at the chest narrowing to a placket."""
        top = j / w.nv
        return 3 if top > 0.72 else 2 if top > 0.62 else 1 if top > 0.5 else 0

    def colour(i, j):
        di = min((i - c) % w.nu, (c - i - 1) % w.nu)
        if di < half(j):
            return IVORY
        return VIOLET if j == 0 else MIDNIGHT
    w.add(g, colour)
    for side in (-1, 1):  # gold edge of the V and of the placket
        pts = [w.point((c + side * half(j)) % w.nu, j, w.gap + w.th + 0.004) for j in range(w.nv, 0, -1)
               if half(j) > 0]
        if len(pts) > 1:
            cord(g, pts, 0.016, GOLD, segs=3)
    cord(g, [w.point(i, w.nv, w.gap + w.th) for i in range(w.nu)], 0.022, GOLD, segs=3, closed=True,
         flat_axis=(0, 1, 0))
    return g


# --------------------------------------------------------------------------- cloak
def tab(table, x):
    """Piecewise-linear lookup in a table of (x, value) with ascending x, clamped at both ends."""
    if x <= table[0][0]:
        return table[0][1]
    for (x0, v0), (x1, v1) in zip(table, table[1:]):
        if x <= x1:
            return v0 + (v1 - v0) * (x - x0) / (x1 - x0)
    return table[-1][1]


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


CLOAK_NU = 30  # columns (u = 0 left front edge .. 1 right front edge, round the back)
CLOAK_FOLDS = 8.0  # fold ridges round the arc
# radius tables by height y (ascending): half width over the shoulders/arms, depth at the front and at the back.
# Above y 0.97 they form the soft standing collar (it flares a little and is tallest behind the head).
CLOAK_RX = [(-3.5, 2.15), (-1.0, 2.15), (-0.6, 1.98), (0.0, 1.90), (0.40, 1.88), (0.64, 1.80), (0.74, 1.70), (0.84, 1.40),
            (0.97, 0.90), (1.2, 0.95), (1.6, 1.08)]
CLOAK_RZF = [(-3.5, 0.82), (0.3, 0.82), (0.84, 0.80), (0.97, 0.80), (1.6, 0.92)]
CLOAK_RZB = [(-3.5, 1.85), (-3.0, 1.60), (-2.5, 1.28), (-2.0, 1.08), (-1.0, 0.96), (0.3, 0.90), (0.6, 0.86),
             (0.97, 0.86), (1.6, 1.00)]
# hem height by angular distance from the back: long behind, swept up at the sides
CLOAK_HEM = [(0.0, -3.0), (0.4, -2.95), (0.8, -2.45), (1.1, -1.6), (1.4, -1.05), (1.8, -0.8)]


def fold_u(u, y):
    """Fold ridge value 0 (valley) .. 1 (ridge) of the cloak: runs vertically, drifts a little with height."""
    ph = TAU * CLOAK_FOLDS * u + 0.9 * math.sin(TAU * 2 * u + 1.0) + 0.5 * y
    return 0.5 + 0.5 * math.sin(ph)


def fold_depth(u):
    return 0.70 + 0.30 * math.sin(TAU * 3 * u + 0.4)  # ridges differ in depth


def open_half(y, right):
    """Half angle of the open front at height y: narrow at the neck, sweeping back behind the arms below the
    shoulders (the right front edge farther back than the left one)."""
    s = smooth((0.55 - y) / 0.80)
    return 0.80 + (1.26 if right else 1.14) * s


def cloak_radius(a, y):
    rx = tab(CLOAK_RX, y)
    rzf, rzb = tab(CLOAK_RZF, y), tab(CLOAK_RZB, y)
    rz = rzf + (rzb - rzf) * smooth((math.sin(a) + 0.6) / 1.2)
    n = 2.3  # a little squarish cross-section: clears the sleeve corners
    return (abs(math.cos(a) / rx) ** n + abs(math.sin(a) / rz) ** n) ** (-1.0 / n)


def cloak_hem(u):
    a = FRONT + open_half(-2.0, False) + (TAU - open_half(-2.0, False) - open_half(-2.0, True)) * u
    d = dist_to(a, BACK)
    return tab(CLOAK_HEM, d) + 0.16 * (fold_u(u, -1.5) - 0.5) * smooth(d / 0.8)


def cloak_top(u):
    a = FRONT + open_half(1.0, False) + (TAU - open_half(1.0, False) - open_half(1.0, True)) * u
    return 1.05 + 0.42 * smooth(1.0 - dist_to(a, BACK) / 1.5)


def cloak_levels(u):
    """Heights of the grid rows of column u, hem first."""
    hem, top = cloak_hem(u), cloak_top(u)
    fixed = [-0.22, 0.12, 0.40, 0.64, 0.74, 0.84, 0.97]
    low = [hem, hem + (-0.22 - hem) * 0.30, hem + (-0.22 - hem) * 0.62]
    return low + fixed + [top]


def cloak(e, fat):
    """One flowing cloak with a soft standing collar: hangs from the neck, rounds the shoulders only over the torso
    and the shoulder joint, falls behind and outside the arms in fold ridges to the ankles with a deep wavy hem; the
    front is open and its edges sweep back from the neck so the chest and beard stay free."""
    g = orc.Geo()
    nu = CLOAK_NU
    us = [i / nu for i in range(nu + 1)]
    nv = len(cloak_levels(0.0)) - 1
    inner, outer = [], []
    for u in us:
        ys = cloak_levels(u)
        pts = []
        for y in ys:
            a = FRONT + open_half(y, False) + (TAU - open_half(y, False) - open_half(y, True)) * u
            amp = (0.44 * smooth((1.0 - y) / 1.5) + 0.03) * fold_depth(u)
            bump = 0.11 * smooth((y - 0.5) / 0.2) * (1 - smooth((y - 0.9) / 0.1)) * smooth(min(u, 1 - u) / 0.35)  # ridges lift the shoulder cloth
            pts.append((a, y + bump * fold_depth(u) * fold_u(u, 0.3), cloak_radius(a, y) + amp * fold_u(u, y)))
        irow, orow = [], []
        for j, (a, y, r) in enumerate(pts):
            _a0, y0, r0 = pts[max(j - 1, 0)]
            _a1, y1, r1 = pts[min(j + 1, len(pts) - 1)]
            dr, dy = r1 - r0, y1 - y0
            ln = math.hypot(dr, dy) or 1.0
            irow.append(e.point(y, a, r))
            orow.append(e.point(y + (-dr / ln) * 0.04, a, r + (dy / ln) * 0.04))
        inner.append(irow)
        outer.append(orow)

    # one colour: the folds are geometry, not paint (no trim, no painted bands)
    grid_shell(g, nu, nv, False, lambda i, j: outer[i][j], lambda i, j: inner[i][j], None, VIOLET)
    return g


# --------------------------------------------------------------------------- hips and legs
SKIRT_GAP, SKIRT_TH = 0.12, 0.03
SKIRT_TS = [0, 0.08, 0.19, 0.33, 0.50, 0.70, 0.88, 1.0]
SLIT_Y = -0.45  # the front opens below this y (lower torso frame)


def skirt_wrap(e):
    def hem(a):
        return -2.20 + 0.07 * noise(a * 2.0, 4.0)

    return Wrap(e, hem, 0.12, gap=SKIRT_GAP, th=SKIRT_TH, segs=36, hang=True, ts=SKIRT_TS,
                flare=lambda a, t: 0.60 * (1 - t) ** 2.4)


def robe_skirt(e, fat):
    """Outer robe below the belt, open at the front from SLIT_Y down so the legs and the under-robe show."""
    g = orc.Geo()
    w = skirt_wrap(e)
    c = w.col(FRONT)
    k = 4
    slit = {(c + d) % w.nu for d in range(-k, k)}

    def open_cell(i, j):
        return i in slit and w.ys[i][j + 1] <= SLIT_Y + 0.05

    f0 = len(g.faces)
    w.add(g, lambda i, j: VIOLET if j == 0 else MIDNIGHT, cells=lambda i, j: not open_cell(i, j))
    lining(g, f0, e, VIOLETDEEP)
    jt = min(j for j in range(w.nv) if w.ys[c % w.nu][j + 1] > SLIT_Y + 0.05)  # first closed row at the front
    edge_l, edge_r = (c - k) % w.nu, (c + k) % w.nu
    for i in (edge_l, c + k):
        cord(g, [w.point(i % w.nu, j, w.gap + w.th + 0.004) for j in range(jt, -1, -1)], 0.024, GOLD, segs=3)
    cord(g, [w.point((c - k + d) % w.nu, jt, w.gap + w.th + 0.004) for d in range(2 * k + 1)], 0.024, GOLD, segs=3)
    cord(g, [w.point((c + k + d) % w.nu, 0, w.gap + w.th + 0.003) for d in range(w.nu - 2 * k + 1)], 0.024,
         GOLD, segs=3)
    runes(g, w, 1, [i for i in range(w.nu) if i % 2 == 0 and i not in slit and (i - 1) % w.nu not in slit],
          scale=1.15)
    return g


def under_upper(e, fat):
    g = orc.Geo()
    w = Wrap(e, -0.72, 0.60, gap=0.04, th=0.028, segs=18, ts=[0, 0.03, 0.34, 0.66, 0.9, 1.0])
    for i in range(len(w.angles)):
        w.rad[i][-1] = 0.006 - w.gap  # closed over the hip
        w.rad[i][-2] += 0.02
        w.rad[i][0] = 0.006 - w.gap  # and a bag over the knee
    w.add(g, VIOLETDEEP)
    return g


def under_lower(e, fat):
    g = orc.Geo()
    w = Wrap(e, -0.60, 0.66, gap=0.05, th=0.028, segs=18, ts=[0, 0.28, 0.66, 0.92, 1.0], flare=lambda a, t: 0.10 * (1 - t) ** 2)
    for i in range(len(w.angles)):
        w.rad[i][-1] = 0.006 - w.gap
        w.rad[i][-2] += 0.02
    w.add(g, VIOLETDEEP)
    cord(g, [w.point(i, 0, w.gap + w.th) for i in range(w.nu)], 0.02, GOLD, segs=3, closed=True,
         flat_axis=(0, 1, 0))
    return g


# --------------------------------------------------------------------------- arms
def sleeve_upper(side):
    def build(e, fat):
        g = orc.Geo()
        w = Wrap(e, -0.50, 0.585, gap=0.05, th=0.034, segs=18, ts=[0, 0.04, 0.3, 0.58, 0.8, 0.93, 1.0],
                 flare=lambda a, t: 0.05 * (1 - t) ** 2)
        for i in range(len(w.angles)):
            w.rad[i][-1] = 0.006 - w.gap  # cap over the shoulder
            w.rad[i][-2] += 0.02
            w.rad[i][0] = 0.006 - w.gap  # bag over the elbow
        w.add(g, lambda i, j: VIOLET if j == 0 else MIDNIGHT)
        cord(g, [w.point(i, 1, w.gap + w.th) for i in range(w.nu)], 0.02, GOLD, segs=3, closed=True,
             flat_axis=(0, 1, 0))
        return g
    return build


def sleeve_bell(side):
    outer = 0.0 if side == "Right" else math.pi

    def build(e, fat):
        g = orc.Geo()

        def hem(a):
            return -0.64 - 0.16 * gauss(dist_to(a, outer), 1.1) + 0.02 * noise(a * 2, 5.0)

        w = Wrap(e, hem, 0.33, gap=0.05, th=0.03, segs=24, hang=True, ts=[0, 0.1, 0.26, 0.48, 0.74, 0.96, 1.0],
                 flare=lambda a, t: 0.40 * (1 - t) ** 2.2)
        for i in range(len(w.angles)):
            w.rad[i][-1] = 0.006 - w.gap  # closed over the elbow
            w.rad[i][-2] += 0.02
        f0 = len(g.faces)
        w.add(g, lambda i, j: VIOLET if j == 0 else MIDNIGHT)
        lining(g, f0, e, IVORY)
        cord(g, [w.point(i, 0, w.gap + w.th) for i in range(w.nu)], 0.024, GOLD, segs=3, closed=True,
             flat_axis=(0, 1, 0))
        runes(g, w, 1, range(0, w.nu, 3), scale=1.1)
        return g
    return build


# --------------------------------------------------------------------------- feet
def slipper(e, fat):
    """Closed soft shoe over the whole foot with a flat sole."""
    g = orc.Geo()
    ys = [-0.175, -0.09, 0.02, 0.12, 0.185]
    segs = 10
    rows = []
    for y in ys:
        sy = min(max(y, -0.145), 0.13)
        rows.append([max(e.radius(sy, TAU * i / segs, 0.04, TAU / segs), 0.13) + 0.035 for i in range(segs)])
    verts, faces = [], []
    for y, row in zip(ys, rows):
        verts += [e.point(y, TAU * i / segs, r) for i, r in enumerate(row)]
    for j in range(len(ys) - 1):
        for i in range(segs):
            k = (i + 1) % segs
            faces.append([j * segs + i, j * segs + k, (j + 1) * segs + k, (j + 1) * segs + i])
    for j, y, rev in ((0, -0.18, True), (len(ys) - 1, 0.20, False)):
        p = len(verts)
        verts.append(Vector((e.cx, y, e.cz)))
        for i in range(segs):
            a, b = j * segs + i, j * segs + (i + 1) % segs
            faces.append([b, a, p] if rev else [a, b, p])
    g.add(verts, faces, VIOLETDEEP)
    return g


# --------------------------------------------------------------------------- head
HOOD_Y0, HOOD_Y1, HOOD_CAP = -0.62, 1.62, 0.50
HOOD_YS = [-0.62, -0.30, 0.0, 0.26, 0.46, 0.60, 0.82, 1.12, 1.62]
OPEN_TOPS = {0: 0.46, 1: 0.45, 2: 0.30, 3: 0.10, 4: -0.15}  # face opening arch: y of the top edge by cells from the front


def cowl_hood(e, fat):
    """Hood up: one skin from the neck drape over the skull into a tall point that leans back; the face is open
    under a stepped arch; a gold circlet with a brow gem."""
    g = orc.Geo()

    def hem(a):
        return HOOD_Y0 - 0.10 * gauss(dist_to(a, BACK), 0.9) + 0.015 * math.sin(6 * a)

    ts = [(y - HOOD_Y0) / (HOOD_Y1 - HOOD_Y0) for y in HOOD_YS]
    w = Wrap(e, hem, HOOD_Y1, gap=0.065, th=0.034, segs=30, ts=ts, floor=0.36,
             flare=lambda a, t: 0.12 * (1 - t) ** 3 if t < 0.5 else 0.0)
    for i in range(len(w.angles)):
        j0 = max(j for j in range(w.nv + 1) if w.ys[i][j] <= HOOD_CAP)
        base = w.rad[i][j0]
        for j in range(j0 + 1, w.nv + 1):
            s = min((w.ys[i][j] - w.ys[i][j0]) / (HOOD_Y1 - w.ys[i][j0]), 1.0)
            w.rad[i][j] = max(base * (1 - s) ** 0.85 - w.gap * s, 0.006 - w.gap)
    c = w.col(FRONT)

    def top_of(i):
        di = min((i - c) % w.nu, (c - i - 1) % w.nu)
        return OPEN_TOPS.get(di, -9.0)

    def opening(i, j):
        return w.ys[i][j + 1] < top_of(i)

    K = len(OPEN_TOPS)
    n = {d: sum(1 for j in range(w.nv) if w.ys[(c + d) % w.nu][j + 1] < OPEN_TOPS[d]) for d in range(K)}
    open_cells = {(i, j) for i in range(w.nu) for j in range(w.nv) if opening(i, j)}  # before the arch is shaped
    shaped = set()
    for d in OPEN_TOPS:  # round the arch: the top edge of each opening cell slopes down towards the sides
        n_d = n[d]
        for i in ((c + d) % w.nu, (c + d + 1) % w.nu, (c - 1 - d) % w.nu, (c - d) % w.nu):
            if (i, n_d) in shaped:
                continue
            shaped.add((i, n_d))
            k = min((i - c) % w.nu, (c - i) % w.nu)
            lo, hi = w.ys[i][n_d - 1] + 0.05, w.ys[i][n_d + 1] - 0.04
            w.ys[i][n_d] = min(max(w.ys[i][n_d] + 0.16 - 0.08 * k, lo), hi)
    f0 = len(g.faces)
    w.add(g, lambda i, j: VIOLET if j == 0 else MIDNIGHT, cells=lambda i, j: (i, j) not in open_cells)
    lining(g, f0, e, VIOLETDEEP)
    for v in g.verts:  # the point leans back
        if v.y > HOOD_CAP:
            s = (v.y - HOOD_CAP) / (HOOD_Y1 - HOOD_CAP)
            v.z += 0.85 * s ** 2.2
    # thin cloth edge (same violet as the hood trim colour, no gold) round the face opening along the cell edges
    path = [(c - K, 0)]
    for d in range(K - 1, -1, -1):
        path += [(c - 1 - d, n[d]), (c - d, n[d])]
    for d in range(1, K):
        path += [(c + d, n[d - 1]), (c + d, n[d])]
    path += [(c + K, n[K - 1]), (c + K, 0)]
    cord(g, [w.point(i % w.nu, j, w.gap + w.th + 0.004) for i, j in path], 0.014, VIOLET, segs=3)
    h = n
    jt = max(h.values())
    ring = [w.point(i, jt, w.gap + w.th + 0.012) for i in range(w.nu)]
    cord(g, ring, 0.028, GOLD, segs=3, closed=True, flat_axis=(0, 1, 0))
    gem = w.point(c, jt, w.gap + w.th + 0.05)
    diamond(g, gem, Vector((0.075, 0, 0)), Vector((0, 0.11, 0)), Vector((0, 0, -0.05)), GLOW)
    return g


# --------------------------------------------------------------------------- old wizard: beard, moustache, brows, side hair
def skin_z(e, x, y):
    """Front (-Z) surface of the plain head at (x, y)."""
    best = None
    for t in e.trees:
        hit = t.ray_cast(Vector((x, y, -3.0)), Vector((0, 0, 1)), 6.0)[0]
        if hit is not None and (best is None or hit.z < best):
            best = hit.z
    return best if best is not None else -0.4


HEAD_CZ = 0.03  # the head envelope axis (human_bandit.envelopes)
# beard inner surface z at the front by height: hangs forward of the chest (nod clearance), tip well in front
BEARD_Z_IN = [(-2.0, -0.93), (-1.4, -0.88), (-1.0, -0.84), (-0.7, -0.725), (-0.45, -0.54), (-0.3, -0.495)]
BEARD_TOP = [(0.0, -0.235), (0.3, -0.235), (0.55, -0.19), (0.9, -0.06), (1.2, 0.03), (1.3, 0.05)]
BEARD_ARC, BEARD_GAP = 1.3, 0.005


def front_d(a):
    return abs(math.remainder(a - FRONT, TAU))


BEARD_BOTTOM = [(0.0, -2.0), (0.085, -1.97), (0.25, -1.62), (0.4, -1.3), (0.5, -1.1), (0.6, -0.92), (0.7, -0.62),
                (0.8, -0.5), (1.0, -0.42), (1.25, -0.34), (1.3, -0.32)]


def beard_bottom(d):
    return tab(BEARD_BOTTOM, d)


def beard_inner(y, d, ray):
    """Radius of the inner surface: the ray-cast head below the cheeks, the hanging curve under the chin."""
    wt = smooth((-0.12 - y) / 0.3) * (1 - smooth((d - 0.5) / 0.5))
    z = tab(BEARD_Z_IN, y) + 0.05 * smooth(d / 0.7)  # flat at the front, the edges a little behind it
    target = (HEAD_CZ - z) / max(math.cos(d), 0.5) - BEARD_GAP
    return ray + wt * (target - ray)


def beard_th(y, d, tip=1.0):
    return (0.055 + 0.055 * smooth((-0.45 - y) / 0.55)) * (1 - 0.45 * smooth((d - 0.2) / 1.0)) * tip


def beard_long(e, fat):
    """Long white beard: a shell from the cheeks over the chin to the chest with a pointed tip, layered locks on it."""
    g = orc.Geo()
    ts = [0, 0.1, 0.23, 0.38, 0.55, 0.75, 1.0]
    w = Wrap(e, lambda a: beard_bottom(front_d(a)), lambda a: tab(BEARD_TOP, front_d(a)), gap=BEARD_GAP, th=0.055,
             segs=20, arc=(FRONT - BEARD_ARC, FRONT + BEARD_ARC), hang=True, floor=0.3, ts=ts)
    for i, a in enumerate(w.angles):
        for j in range(w.nv + 1):
            w.rad[i][j] = beard_inner(w.ys[i][j], front_d(a), w.rad[i][j])

    def outer(i, j):
        return w.point(i, j, w.gap + beard_th(w.ys[i][j], front_d(w.angles[i]), 0.6 + 0.4 * min(j / 2, 1.0)))

    grid_shell(g, w.nu, w.nv, False, outer, lambda i, j: w.point(i, j, w.gap), None,
               lambda i, j: HSILVER if (i % 3 == 1 and j >= 1) else HWHITE)

    def pt(y, dd, push):
        a = FRONT + dd
        d = abs(dd)
        return e.point(y, a, beard_inner(y, d, max(e.radius(y, a, 0.05, 0.1), 0.3)) + BEARD_GAP + beard_th(y, d) + push)

    for dd, y1, wd, mat in ((0.0, -2.0, 0.06, HWHITE), (0.17, -1.74, 0.052, HSILVER), (-0.17, -1.82, 0.052, HSILVER),
                            (0.36, -1.40, 0.048, HWHITE), (-0.36, -1.32, 0.048, HWHITE)):
        pts = []
        for k in range(4):
            u = k / 3
            pts.append(pt(-0.32 + (y1 + 0.32) * u, dd * (1 - 0.5 * u), 0.006 + 0.012 * math.sin(math.pi * u)))
        cord(g, pts, [wd * 0.7, wd, wd * 0.8, 0.006], mat, segs=3, flat=0.45, flat_axis=(0, 0, 1))
    return g


def moustache(e, fat):
    g = orc.Geo()
    for s in (-1, 1):
        pts = [Vector((x * s, y, skin_z(e, x * s, y) - 0.03))
               for x, y in ((0.0, -0.105), (0.07, -0.12), (0.15, -0.155), (0.225, -0.215), (0.265, -0.29))]
        cord(g, pts, [0.05, 0.056, 0.05, 0.032, 0.008], HWHITE, segs=3, flat=0.8, flat_axis=(0, 0, 1))
    return g


def brows_white(e, fat):
    """Bushy white brows lying over the plain head's brown ones (QA checks that none of the brown shows)."""
    g = orc.Geo()
    for s in (-1, 1):
        pts = [Vector((x * s, y, skin_z(e, x * s, y) - 0.012))
               for x, y in ((0.03, 0.19), (0.12, 0.216), (0.22, 0.228), (0.31, 0.202), (0.375, 0.17))]
        cord(g, pts, [0.036, 0.042, 0.04, 0.034, 0.008], HWHITE, segs=3, flat=0.55, flat_axis=(0, 0, 1))
    return g


HAIR_LOW = [(0.95, -0.06), (1.2, 0.02), (1.45, 0.05), (1.6, -0.15), (1.8, -0.30)]


def hair_sides(e, fat):
    """White hair over the temples and ears, from the hood edge down to the beard."""
    g = orc.Geo()
    cols, ts = 2, [0, 0.35, 0.7, 1.0]
    for s in (-1, 1):
        angs = [FRONT + s * (1.0 + 0.8 * i / cols) for i in range(cols + 1)]
        ys, rad = [], []
        for a in angs:
            lo = tab(HAIR_LOW, front_d(a))
            col = [lo + (0.40 - lo) * t for t in ts]
            ys.append(col)
            rad.append([max(e.radius(y, a, 0.06, 0.15), 0.28) for y in col])
        grid_shell(g, cols, len(ts) - 1, False, lambda i, j: e.point(ys[i][j], angs[i], rad[i][j] + 0.057),
                   lambda i, j: e.point(ys[i][j], angs[i], rad[i][j] + 0.012), None,
                   lambda i, j: HSILVER if i == 1 else HWHITE)
    return g


# --------------------------------------------------------------------------- belt, pouch, tome
def belt_ring(e, y, gap, n=20):
    return [e.point(y, a, e.radius(y, a, 0.08, TAU / n) + gap) for a in (TAU * i / n for i in range(n))]


BELT_Y, BELT_GAP = 0.06, 0.20


def belt_sash(e, fat):
    g = orc.Geo()
    ring = belt_ring(e, BELT_Y, BELT_GAP)
    hbd.strap(g, ring, e, 0.085, 0.045, VIOLETDEEP)
    hbd.strap(g, [p + Vector((0, 0.0, 0.0)) for p in belt_ring(e, BELT_Y, BELT_GAP + 0.03)], e, 0.022, 0.03, GOLD)
    c = e.point(BELT_Y, FRONT, e.radius(BELT_Y, FRONT, 0.08, 0.1) + BELT_GAP + 0.06)
    orc.ellipsoid(g, c, (0.16, 0.14, 0.04), GOLD, u=10, v=5, e=2.6)
    diamond(g, c + Vector((0, 0, -0.04)), Vector((0.07, 0, 0)), Vector((0, 0.09, 0)), Vector((0, 0, 0.02)), GLOW)
    for dx, l in ((-0.09, 0.78), (0.10, 0.62)):  # two sash tails with gold tips
        base = c + Vector((dx, -0.1, -0.03))
        cord(g, [base, base + Vector((dx * 0.4, -l * 0.5, -0.07)), base + Vector((dx * 0.6, -l, -0.04))],
             [0.06, 0.06, 0.05], VIOLET, segs=4, flat=0.35, flat_axis=(0, 0, 1))
        end = base + Vector((dx * 0.6, -l - 0.025, -0.04))
        diamond(g, end, Vector((0.055, 0, 0)), Vector((0, 0.07, 0)), Vector((0, 0, 0.03)), GOLD)
    return g


def pouch_right(e, fat):
    g = orc.Geo()
    a = FRONT + 0.95
    y = -0.12
    r = max(e.radius(yy, a, 0.1, 0.3) for yy in (y - 0.15, y, y + 0.15)) + 0.30
    c = e.point(y, a, r)
    turn = math.degrees(math.atan2(math.cos(a), math.sin(a)))
    size = (0.15, 0.19, 0.09)
    orc.ellipsoid(g, c, size, LEATHER, rot=(0, turn, 0), u=8, v=5, e=3.2)
    orc.ellipsoid(g, c + Vector((0, size[1] * 0.6, 0)), (size[0] * 1.1, size[1] * 0.45, size[2] * 1.15), VIOLETDEEP,
                  rot=(0, turn, 0), u=8, v=4, e=3.2)
    out = Vector((math.cos(a), 0, math.sin(a)))
    diamond(g, c + out * size[2] * 1.2 + Vector((0, size[1] * 0.35, 0)), Vector((0.03, 0, 0)), Vector((0, 0.045, 0)),
            out * 0.014, GOLD)
    top = e.point(BELT_Y - 0.02, a, e.radius(BELT_Y, a, 0.1, 0.3) + BELT_GAP + 0.02)
    cord(g, [top, c + Vector((0, size[1] + 0.02, 0))], 0.03, LEATHER, segs=4)
    return g


def tome_left(e, fat):
    """Spellbook on a short chain at the left hip: violet cover, ivory pages, gold corners, a glowing rune."""
    g = orc.Geo()
    a = math.pi
    y = -0.70
    r = e.radius(y, a, 0.1, 0.3) + 0.44
    c = e.point(y, a, r)
    turn = Matrix.Rotation(math.radians(-38), 3, "Y")  # the cover faces forward and out
    out = turn @ Vector((-1, 0, 0))
    up = Vector((0, 1, 0))
    fwd = turn @ Vector((0, 0, -1))
    hh, hw, th = 0.50, 0.36, 0.15  # half height, half width, half thickness
    slab(g, c + out * (th - 0.03), out * 0.03, up * hh, fwd * hw, VIOLETDEEP)  # outer cover
    slab(g, c - out * (th - 0.03), out * 0.03, up * hh, fwd * hw, VIOLETDEEP)  # inner cover
    slab(g, c + fwd * 0.02, out * (th - 0.065), up * (hh - 0.035), fwd * (hw - 0.03), IVORY)  # pages
    slab(g, c - fwd * (hw - 0.01), out * th, up * hh, fwd * 0.045, VIOLET)  # spine
    for sy in (-1, 1):  # gold corners on the open side
        for sz in (1,):
            slab(g, c + up * sy * (hh - 0.04) + fwd * (hw * sz - 0.0), out * (th + 0.012), up * 0.08, fwd * 0.055,
                 GOLD)
    cover = c + out * (th + 0.004)
    diamond(g, cover, Vector((0, 0, 0.0)) + fwd * 0.13, up * 0.17, out * 0.016, GLOW)  # glowing rune
    diamond(g, cover + up * 0.0, fwd * 0.05, up * 0.07, out * 0.02, GOLD)
    top = e.point(BELT_Y - 0.02, a, e.radius(BELT_Y, a, 0.1, 0.3) + BELT_GAP + 0.02)
    cord(g, [top, top + (c + up * hh - top) * 0.5 + out * 0.04, c + up * (hh + 0.02) + fwd * 0.12], 0.016, GOLD, segs=3)
    return g


# --------------------------------------------------------------------------- piece table
def pieces_table():
    t = {
        "Robe_Torso": (robe_torso, "UpperTorso"),
        "Cloak": (cloak, "UpperTorso"),
        "Robe_Skirt": (robe_skirt, "LowerTorso"),
        "Belt_Sash": (belt_sash, "LowerTorso"),
        "Pouch_Right": (pouch_right, "LowerTorso"),
        "Tome_Left": (tome_left, "LowerTorso"),
        "Cowl_Hood": (cowl_hood, "Head"),
        "Beard_Long": (beard_long, "Head"),
        "Moustache": (moustache, "Head"),
        "Brows_White": (brows_white, "Head"),
        "Hair_Sides": (hair_sides, "Head"),
    }
    for side in ("Left", "Right"):
        t[f"Sleeve_Upper_{side}"] = (sleeve_upper(side), f"{side}UpperArm")
        t[f"Sleeve_Bell_{side}"] = (sleeve_bell(side), f"{side}LowerArm")
        t[f"Robe_Under_Upper_{side}"] = (under_upper, f"{side}UpperLeg")
        t[f"Robe_Under_Lower_{side}"] = (under_lower, f"{side}LowerLeg")
        t[f"Slipper_{side}"] = (slipper, f"{side}Foot")
    return t


def make_pieces(items):
    envs = hbd.envelopes(items)
    out = {}
    for name, (fn, host) in pieces_table().items():
        g = fn(envs[host, False], False)
        size, centre = hb.recentre(g)
        out[PREFIX + name] = {"geo": g, "size": size, "centre": centre, "host": host, "fit": None}
    return out


SHOWCASE = {"body": "reference", "head": "plain", "tone": "aged"}
PIECE_NAMES = [PREFIX + n for n in pieces_table()]


def showcase_names():
    base = ["Human_" + p for p in orc.PARTS if p != "Head"]
    return base + [hb.head_name(SHOWCASE["head"])] + PIECE_NAMES


# --------------------------------------------------------------------------- QA
BARE = {hb.SKIN, hb.LINEN, hb.NAIL}
SHIN_GAP = {}  # (area) -> reason it is allowed to show skin; none today


DEBUG = []


def coverage_sample(items, pose):
    """Bare-ray counts per body area for the showcase character: rays from outside at the windows the kit claims
    to cover; a ray whose first hit is bare body counts."""
    body = SHOWCASE["body"]
    placed, cf = hb.assemble(items, body, swaps=[hb.head_name(SHOWCASE["head"])], addons=PIECE_NAMES, pose=pose)
    scale = hb.BODY_TYPES[body]
    solids = []
    for name, m, verts, _s in placed:
        geo = items[name]["geo"]
        world = [m @ v for v in verts]
        bare = [not name.startswith(PREFIX) and mat in BARE for mat in geo.mats]
        solids.append((items[name]["host"], BVHTree.FromPolygons(world, geo.faces), bare, name.startswith(PREFIX)))
    out = {}

    def count(area, part, y0, y1, step=0.04, turns=48):
        n = 0
        s = scale[part]
        for k in range(int((y1 - y0) / step) + 1):
            y = y0 + k * step
            axis = cf[part] @ Vector((0.0, y * s[1], 0.0))
            for i in range(turns):
                a = TAU * (i + 0.5) / turns
                d = cf[part].to_3x3() @ Vector((math.cos(a), 0.0, math.sin(a)))
                best = None
                for host, tree, bare, cloth in solids:
                    if not cloth and host != part:  # other body parts (a hand beside the thigh) are not this window
                        continue
                    loc, _n, face, dist = tree.ray_cast(axis + d * 4.0, -d, 8.0)
                    if loc is not None and (best is None or dist < best[0]):
                        best = (dist, bare[face], host)
                if best and best[1]:
                    n += 1
                    DEBUG.append((area, part + '>' + best[2], round(y, 2), round(math.degrees(a)), pose is not None))
        out[area] = out.get(area, 0) + n

    count("torso", "UpperTorso", -0.7, 0.7)
    count("hips", "LowerTorso", -0.1, 0.15)
    for side in ("Left", "Right"):
        count("upper-arm", side + "UpperArm", -0.45, 0.45)
        count("forearm", side + "LowerArm", -0.45, 0.28)
        count("thigh", side + "UpperLeg", -0.6, 0.5)
        count("shin", side + "LowerLeg", -0.5, 0.55)
    return out


COVERAGE_LIMIT = {"standing": 0, "bent": 0}
BODYWEAR = ("Robe_Torso", "Sleeve_Upper_Left", "Sleeve_Upper_Right", "Sleeve_Bell_Left",
            "Sleeve_Bell_Right", "Robe_Skirt", "Belt_Sash", "Tome_Left", "Pouch_Right", "Cowl_Hood")
# (piece, pose label, pose, pieces it must not penetrate); the beard is checked nodded and turned as well
CLEARANCE = (
    ("Cloak", "neutral", None, BODYWEAR),
    ("Cloak", "hold", HOLD_POSE, ("Sleeve_Upper_Left", "Sleeve_Upper_Right", "Sleeve_Bell_Left", "Sleeve_Bell_Right")),
    ("Beard_Long", "neutral", None, BODYWEAR + ("Cloak",)),
    ("Beard_Long", "nod", NOD_POSE, BODYWEAR + ("Cloak",)),
    ("Beard_Long", "turn", TURN_POSE, BODYWEAR + ("Cloak",)),
    ("Hair_Sides", "neutral", None, ("Robe_Torso", "Cloak", "Cowl_Hood")),
)
CLEARANCE_LIMIT = 0  # vertices of the piece inside another closed shell


def clearance(items, piece, pose, others):
    """Vertices of a piece that lie inside another worn piece in a pose (assembled showcase character)."""
    placed, _cf = hb.assemble(items, SHOWCASE["body"], swaps=[hb.head_name(SHOWCASE["head"])], addons=PIECE_NAMES,
                              pose=pose)
    world = {}
    for name, m, verts, _s in placed:
        if name.startswith(PREFIX):
            world[name[len(PREFIX):]] = (name, [m @ v for v in verts])
    solids = []
    for o in others:
        name, vs = world[o]
        g = orc.Geo()
        src = items[name]["geo"]
        g.verts, g.faces, g.mats, g.islands = vs, src.faces, src.mats, src.islands
        solids.append((o, orc.Solid(g)))
    hits = {}
    for v in world[piece][1]:
        for o, sol in solids:
            if sol.inside(v):
                hits[o] = hits.get(o, 0) + 1
    return hits


def brow_cover(items, pieces):
    """Centroids of the plain head's brown brow faces whose front ray reaches the head before the white brows."""
    head = items["Human_Head"]
    hc = head["centre"]
    geo = head["geo"]
    white = pieces[PREFIX + "Brows_White"]
    wg = orc.Geo()
    wg.verts = [v + white["centre"] for v in white["geo"].verts]
    wg.faces, wg.mats, wg.islands = white["geo"].faces, white["geo"].mats, white["geo"].islands
    wsol = orc.Solid(wg)
    hsol = orc.Solid(orc.Geo())
    hg = orc.Geo()
    hg.verts = [v + hc for v in geo.verts]
    hg.faces, hg.mats, hg.islands = geo.faces, geo.mats, geo.islands
    hsol = orc.Solid(hg)
    shown = 0
    total = 0
    for f, mat in zip(geo.faces, geo.mats):
        if mat != hb.HAIR:
            continue
        c = sum((geo.verts[i] + hc for i in f), Vector()) / len(f)
        if c.y < 0.15:  # pupils are the other Human_Hair faces
            continue
        total += 1
        o = Vector((c.x, c.y, -3.0))
        dw = min((t.ray_cast(o, Vector((0, 0, 1)), 6.0)[3] for t in wsol.trees if t.ray_cast(o, Vector((0, 0, 1)), 6.0)[0]),
                 default=None)
        dh = min((t.ray_cast(o, Vector((0, 0, 1)), 6.0)[3] for t in hsol.trees if t.ray_cast(o, Vector((0, 0, 1)), 6.0)[0]),
                 default=None)
        if dw is None or (dh is not None and dh < dw - 1e-4):
            shown += 1
    return shown, total


def qa(items, pieces, objs):
    report = {"pieces": {}, "errors": [], "warnings": []}
    bpy.context.view_layer.update()
    for name in pieces:
        r = cc.qa_mesh(objs[name], max_tris=MAX_PIECE_TRIS)
        report["errors"] += [f"{name}: {e}" for e in r["errors"]]
        report["errors"] += [f"{name}: foreign material {m}" for m in r["material_names"] if not m.startswith(PREFIX)]
        report["pieces"][name] = r
    mage = sum(r["triangles"] for r in report["pieces"].values())
    report["mageTriangles"] = mage
    if mage > MAX_MAGE_TRIS:
        report["errors"].append(f"mage pieces {mage} tris > {MAX_MAGE_TRIS}")
    body = sum(cc.triangle_count(objs[n]) for n in showcase_names() if not n.startswith(PREFIX))
    report["bodyTriangles"] = body
    report["characterTriangles"] = body + mage
    if body + mage > MAX_CHARACTER_TRIS:
        report["errors"].append(f"assembled character {body + mage} tris > {MAX_CHARACTER_TRIS}")
    report["coverage"] = {"standing": coverage_sample(items, None), "bent": coverage_sample(items, orc.BENT_POSE)}
    for pose, areas in report["coverage"].items():
        report["errors"] += [f"{n} bare rays at {a} ({pose})" for a, n in areas.items() if n > COVERAGE_LIMIT[pose]]
    report["clearance"] = {}
    for piece, label, pose, others in CLEARANCE:
        hits = clearance(items, piece, pose, others)
        report["clearance"][f"{piece}:{label}"] = hits
        report["errors"] += [f"{piece} ({label}) has {n} vertices inside {o}" for o, n in hits.items()
                             if n > CLEARANCE_LIMIT]
    shown, total = brow_cover(items, pieces)
    report["browsUncovered"] = {"brownBrowFaces": total, "notCovered": shown}
    if shown:
        report["errors"].append(f"{shown} of {total} brown brow faces are not covered by the white brows")
    report["errors"] += [f"absolute path {p}" for p in cc.qa_paths()]
    report["meshSha256"] = mesh_hash(pieces)
    return report


def mesh_hash(pieces):
    h = hashlib.sha256()
    for name in sorted(pieces):
        g = pieces[name]["geo"]
        h.update(name.encode())
        for v in g.verts:
            h.update(("%.5f,%.5f,%.5f;" % tuple(v)).encode())
        for f, m in zip(g.faces, g.mats):
            h.update((",".join(map(str, f)) + ":" + m + ";").encode())
    return h.hexdigest()


# --------------------------------------------------------------------------- build, specs
def build(only_showcase=False):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    items = hb.make_geos()
    pieces = make_pieces(items)
    items.update(pieces)
    used = set(showcase_names())
    library = bpy.data.collections.new("Eldoria | Menschen Magier")
    scene.collection.children.link(library)
    objs = {}
    for name in (n for n in items if n in used):
        col = bpy.data.collections.new(f"PIECE | {name}")
        library.children.link(col)
        obj = bpy.data.objects.new(name, orc.make_mesh(name, items[name]["geo"]))
        col.objects.link(obj)
        item = items[name]
        obj["eldoria_r15_part"] = item["host"]
        obj["eldoria_size_studs"] = [round(v, 4) for v in item["size"]]
        obj["eldoria_centre_studs"] = [round(v, 4) for v in item["centre"]]
        objs[name] = obj
    return items, pieces, objs


KNOWN_WEAKNESSES = [
    "Rigid cloth on rigid parts: robe skirt and cloak do not deform. Runs, jumps and large arm raises clip (a "
    "raised arm goes through the cloak; shins swung backward more than the bent test pose touch the back of the "
    "skirt).",
    "The skirt is outer-robe only: the legs and the front are covered by separate leg tubes that move with the "
    "legs, so in a wide stride the under-robe tubes show between the open skirt edges (intended 'open robe' read).",
    "No fat-body variants: the belly shell pokes through the robe; the kit targets reference, thin, lean, strong, "
    "tall and short.",
    "Slippers are plain closed shells over the foot (no sole detail, no toe curl); they are the roughest piece.",
    "The beard, moustache, brows and side hair are rigid pieces on the Head part: the beard hangs forward of the "
    "chest and is clear of the robe only up to a head nod of 8 degrees and a turn of 20 degrees (checked); a deeper "
    "nod pushes its lower end into the robe. The face is the plain body head (bald, no wrinkles; age is the aged "
    "skin tone, white brows and beard).",
    "The cloak (30 columns, 8 fold ridges, one colour, no trim) reads as flowing cloth from the back and side but is "
    "still the stiffest from the front and three-quarter: the sleeve caps fix a gentle shoulder line, so the shoulders "
    "look like a rounded capelet or soft pauldron; below them it falls only behind and outside the arms (the front "
    "is open to the hem); folds are faceted. It clears the sleeves in the neutral and hold poses only; an arm raised "
    "further clips. The beard hides the robe's ivory placket and its V trim.",
    "The hood's face opening is a stepped arch (5 cells per side) with a thin violet cloth edge; with the gold circlet "
    "it can still read as a cap or helmet from the front.",
    "Bell sleeves are closed at the elbow (bag) and fixed in shape; the hand sits at the sleeve mouth, so the staff "
    "grip overlaps the sleeve hem when the wrist bends a lot.",
    "Faceted shells (12 to 24 columns): smooth shading only softens it; silhouettes are low-poly polygons.",
    "Colours are by material only; the exported FBX carries them as vertex colours, which are not verified in Studio.",
    "Skin-coloured spots can poke through the slipper toes (seen in neutral-front and hold-three-quarter previews); the skin-coverage QA does not test feet.",
    "The ivory chest placket is stair-stepped (faceted).",
]


def specs(pieces, report, specs_dir, staff_info):
    def rnd(v):
        return [round(x + 0.0, 4) for x in v]

    cc.write_json(Path(specs_dir) / f"{KIT_ID}.json", {
        "id": KIT_ID, "category": "character-clothing", "race": "Human", "baseBody": hb.KIT_ID,
        "description": "Old, wise archmage clothing kit (robe, bell sleeves, cowl, one flowing cloak with a soft standing collar, belt with "
                       "pouch and tome, long white beard, moustache, white brows and side hair) as closed shells, one "
                       "R15 host part each. Wear it on the plain head with skin tone 'aged'. Boss use: a Studio-side "
                       "uniform scale of body + staff. DRAFT generator output, unverified in Studio.",
        "source": SOURCE_REL, "generator": "tools/gen/characters/human_mage.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "frame": "host reference part frame, studs, Roblox axes (front -Z, left -X)",
        "placement": "addon convention of the body kit: offset from host mesh = (piece centre - host mesh centre) "
                     "* bodyType scaleXYZ; piece Size = sizeStuds * scaleXYZ",
        "bodyTypes": "reference, thin, lean, strong, tall, short; no belly variants (fat body type not supported)",
        "budgets": {"maxTrianglesPerPiece": MAX_PIECE_TRIS, "maxTrianglesMagePieces": MAX_MAGE_TRIS,
                    "maxTrianglesCharacter": MAX_CHARACTER_TRIS,
                    "note": "project targets, not verified Roblox limits"},
        "triangles": {"magePieces": report["mageTriangles"], "bodyPlainHead": report["bodyTriangles"],
                      "assembledCharacter": report["characterTriangles"]},
        "pieces": [{"name": n, "r15Part": p["host"], "sizeStuds": rnd(p["size"]),
                    "centreInReferencePartStuds": rnd(p["centre"]),
                    "triangles": report["pieces"][n]["triangles"],
                    "materials": report["pieces"][n]["material_names"]} for n, p in pieces.items()],
        "materials": {PREFIX + k: list(v) for k, v in _COLOURS.items()},
        "skinTones": {"aged": {"material": "Human_Skin_Aged", "srgb": list(AGED_SKIN),
                               "note": "added by this kit; the body kit has fair/medium/tan/brown/dark"}},
        "headPieces": {"host": "Head", "note": "Beard_Long, Moustache, Brows_White, Hair_Sides sit on the plain "
                                               "(bald) head; Brows_White covers the plain head's brown brows (QA)",
                       "checkedPoses": {"nod": NOD_POSE, "turn": TURN_POSE}},
        "samples": {"archmage": {"bodyType": SHOWCASE["body"], "head": hb.head_name(SHOWCASE["head"]),
                                 "skinTone": SHOWCASE["tone"], "swaps": [hb.head_name(SHOWCASE["head"])],
                                 "addons": PIECE_NAMES, "triangles": report["characterTriangles"]}},
        "staff": staff_info,
        "boss": {"scale": "not built. assemble has no uniform scale. A boss is the assembled character plus the "
                          "staff scaled uniformly in Studio (for example 1.4x); gameplay hitbox and animation "
                          "rate are separate decisions."},
        "clearance": {"note": "vertices of a piece inside another worn piece (closed shells, assembled showcase)",
                      "hits": report["clearance"], "limit": CLEARANCE_LIMIT,
                      "browsNotCovered": report["browsUncovered"]},
        "skinCoverage": {"note": "bare-body rays at the windows the pieces claim to cover (torso, hips, arms, legs)",
                         "bareRays": report["coverage"], "limit": COVERAGE_LIMIT},
        "meshSha256": report["meshSha256"],
        "knownWeaknesses": KNOWN_WEAKNESSES,
        "notVerified": ["welding / attachment of every piece", "Studio import", "body-type scaling in Studio",
                        "fit and clipping in real animations (walk, run, jump, attack)",
                        "uniform boss scale in Studio (hitbox, welds, joint offsets)",
                        "vertex colours of the exported FBX in Studio (glow reads as bright colour only)",
                        "layered-clothing or accessory behaviour", "Roblox limits and moderation",
                        "staff attachment in a real Tool/Motor6D chain (previews use the rig JSON frames)"],
    })


# --------------------------------------------------------------------------- staff and showcase
def staff_placeholder(length=STAFF_DEFAULT_LENGTH):
    """Z-up metres, origin 0.45 m above the foot: a plain cylinder with the grip at the origin."""
    col = bpy.data.collections.new("STAFF | placeholder")
    bpy.context.scene.collection.children.link(col)
    bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=0.02, depth=length, location=(0, 0, length / 2 - 0.45))
    o = bpy.context.active_object
    for c in o.users_collection:
        c.objects.unlink(o)
    col.objects.link(o)
    o.name = "Handle"
    o.data.materials.append(cc.material(LEATHER))
    return col


def load_staff(path):
    """Append the staff's collection (ROOT + Handle) from a staff generator's .blend; Z-up metres, origin = grip."""
    path = Path(path)
    path = path if path.is_absolute() else (Path.cwd() / path if (Path.cwd() / path).exists() else REPO / path)
    with bpy.data.libraries.load(str(path.resolve()), link=False) as (src, dst):
        names = [n for n in src.collections if n.startswith("WEAPON | ")]
        if len(names) != 1:
            raise SystemExit(f"{path}: expected exactly one 'WEAPON | ' collection, found {names}")
        dst.collections = names
    col = dst.collections[0]
    col.name = "STAFF | " + col.name.split(" | ", 1)[1]
    return col


def staff_frame(items, cf, body="reference"):
    """Blender world matrix of the right-hand grip frame (grip attachment incl. its -90 deg X rotation)."""
    s = hb.BODY_TYPES[body]["RightHand"]
    grip = orc.att("RightHand", "RightGripAttachment")
    rel = grip - items["Human_RightHand"]["centre"]
    g = cf["RightHand"] @ orc.translation(Vector((rel.x * s[0], rel.y * s[1], rel.z * s[2]))) @ orc.rot4((-90, 0, 0))
    return orc.blender_matrix(g)


def clone_staff(col_src, label, matrix):
    """Linked copy of the staff meshes in a new preview collection (the staff has Z up, origin at the grip: a
    mesh in grip-frame Blender axes, so blender_matrix(grip frame) is its world matrix)."""
    col = bpy.data.collections.new(f"PREVIEW | {label}")
    bpy.context.scene.collection.children.link(col)
    for o in col_src.all_objects:
        if o.type != "MESH":
            continue
        c = bpy.data.objects.new(f"{label} | {o.name}", o.data)
        col.objects.link(c)
        c.matrix_world = matrix @ o.matrix_world
    return col


def paste_sheet(files, out_path, ncols, cell):
    """Contact sheet: PNG files in row-major order, each fitted into a cell (w, h) by centre-cropping."""
    import numpy as np
    rows = math.ceil(len(files) / ncols)
    W, H = cell
    sheet = np.zeros((rows * H, ncols * W, 4), dtype=np.float32)
    sheet[..., 3] = 1.0
    for k, f in enumerate(files):
        img = bpy.data.images.load(str(f))
        w, h = img.size
        px = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(h, w, 4)
        bpy.data.images.remove(img)
        y0, x0 = max((h - H) // 2, 0), max((w - W) // 2, 0)
        crop = px[y0:y0 + H, x0:x0 + W]
        r, c = divmod(k, ncols)
        top = (rows - 1 - r) * H  # image rows are bottom-up
        sheet[top:top + crop.shape[0], c * W:c * W + crop.shape[1]] = crop
    img = bpy.data.images.new("contact", ncols * W, rows * H, alpha=False)
    img.pixels.foreach_set(sheet.reshape(-1))
    img.filepath_raw = str(out_path)
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def showcase(items, objs, staff_col, out_dir, threads, views=None, poses=None, res=(620, 940)):
    out = Path(out_dir)
    files = []
    chars = {"neutral": None, "bent": orc.BENT_POSE, "hold": HOLD_POSE}
    chosen = poses or list(chars)
    names = showcase_names()
    tris = None
    for label in chosen:
        pose = chars[label]
        placed, cf = hb.assemble(items, SHOWCASE["body"], swaps=[hb.head_name(SHOWCASE["head"])], addons=PIECE_NAMES,
                                 pose=pose)
        char = hb.add_character(objs, placed, f"mage-{label}", tone=SHOWCASE["tone"])
        staff = clone_staff(staff_col, f"staff-{label}", staff_frame(items, cf))
        orc.set_visible({char.name, staff.name})
        bpy.context.view_layer.update()
        a, b = orc.world_bounds(char)
        a2, b2 = orc.world_bounds(staff)
        lo = Vector(tuple(min(a[i], a2[i]) for i in range(3)))
        hi = Vector(tuple(max(b[i], b2[i]) for i in range(3)))
        # one common frame for all poses so the figure keeps its size across the sheet (metres)
        lo.x, hi.x = min(lo.x, -0.85), max(hi.x, 0.85)
        lo.y, hi.y = min(lo.y, -0.85), max(hi.y, 0.85)
        lo.z, hi.z = min(lo.z, 0.0), max(hi.z, 2.05)
        files.append((label, cc.render_views(out, f"mage-{label}-", lo, hi,
                                             views=views or ("front", "side", "back", "three-quarter"),
                                             resolution=res, threads=threads, samples=24, margin=1.05)))
    return files


HEAD_PARTS = ("Human_Head", PREFIX + "Cowl_Hood", PREFIX + "Beard_Long", PREFIX + "Hair_Sides")


def head_closeups(items, objs, out_dir, threads, res=(620, 700)):
    """Head and beard close-ups (no staff): front, side and three-quarter in the neutral pose, side and
    three-quarter with the head nodded and front with the head turned; head-closeups.png is the contact sheet."""
    out = Path(out_dir)
    plan = (("neutral", None, ("front", "side", "three-quarter")), ("nod", NOD_POSE, ("side", "three-quarter")),
            ("turn", TURN_POSE, ("front",)))
    files = {}
    for label, pose, views in plan:
        placed, cf = hb.assemble(items, SHOWCASE["body"], swaps=[hb.head_name(SHOWCASE["head"])], addons=PIECE_NAMES,
                                 pose=pose)
        char = hb.add_character(objs, placed, f"head-{label}", tone=SHOWCASE["tone"])
        orc.set_visible({char.name})
        bpy.context.view_layer.update()
        lo = Vector((1e9, 1e9, 1e9))
        hi = Vector((-1e9, -1e9, -1e9))
        for o in char.all_objects:
            if o.type == "MESH" and o.name.split(" | ", 1)[1] in HEAD_PARTS:
                a, b = cc.bounds(o)
                for i in range(3):
                    lo[i], hi[i] = min(lo[i], a[i]), max(hi[i], b[i])
        lo.x, hi.x = min(lo.x, -0.42), max(hi.x, 0.42)
        lo.y, hi.y = min(lo.y, -0.42), max(hi.y, 0.42)
        lo.z -= 0.05
        files[label] = cc.render_views(out, f"head-{label}-", lo, hi, views=views, resolution=res, threads=threads,
                                       samples=24, margin=1.05)
    flat = files["neutral"] + files["nod"] + files["turn"]
    sheet = out / "head-closeups.png"
    paste_sheet(flat, sheet, 3, res)
    return flat + [sheet]


def render_pieces(items, pieces, objs, out_dir, threads):
    out = Path(out_dir)
    sheet = bpy.data.collections.new("PREVIEW | sheet")
    bpy.context.scene.collection.children.link(sheet)
    per_row = 6
    for i, name in enumerate(pieces):
        o = bpy.data.objects.new(f"sheet | {name}", objs[name].data)
        sheet.objects.link(o)
        o.matrix_world = (Matrix.Translation(((i % per_row) * 1.1, 0, -(i // per_row) * 1.1))
                          @ Matrix.Rotation(math.radians(25), 4, "Z"))
    orc.set_visible({sheet.name})
    bpy.context.view_layer.update()
    lo, hi = orc.world_bounds(sheet)
    return cc.render_views(out, "pieces-", lo, hi, views=("front", "back"), resolution=(2000, 1300),
                           threads=threads, samples=24, margin=1.04)


# --------------------------------------------------------------------------- main
def export_fbx(objs, pieces, out_dir):
    import export_vertex_colors as evc  # tools/gen/export_vertex_colors.py (vertex colours from material colours)
    out = Path(out_dir).resolve()
    out.mkdir(parents=True, exist_ok=True)
    done = []
    for name in pieces:
        path = out / f"{name}.fbx"
        evc.export([objs[name]], path)
        done.append(path)
    return done


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="human_mage.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--threads", type=int, default=8)
    p.add_argument("--showcase", action="store_true", help="previews only; never writes the .blend or the spec")
    p.add_argument("--staff", default=None, help="staff .blend (collection 'WEAPON | ...'); default placeholder")
    p.add_argument("--export", default=None, help="write one vertex-coloured FBX per piece into this folder")
    p.add_argument("--pieces-sheet", action="store_true")
    p.add_argument("--views", default=None)
    p.add_argument("--poses", default=None)
    p.add_argument("--heads", action="store_true", help="with --showcase --render: only the head close-ups")
    p.add_argument("--hash-only", action="store_true")
    p.add_argument("--debug-cover", action="store_true")
    args = p.parse_args(argv)
    out = Path(args.out).resolve()
    writes = not (args.showcase or args.export or args.hash_only)
    if writes and out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    items, pieces, objs = build()
    report = qa(items, pieces, objs)
    for name, r in report["pieces"].items():
        print(f"QA {name:30s} tris={r['triangles']:5d} mats={r['materials']}")
    print("TRIS pieces", report["mageTriangles"], "body", report["bodyTriangles"], "character",
          report["characterTriangles"])
    print("COVER", report["coverage"])
    print("CLEAR", report["clearance"])
    print("BROWS", report["browsUncovered"])
    if args.debug_cover:
        from collections import defaultdict
        agg = defaultdict(list)
        for area, part, y, a, bent in DEBUG:
            agg[(area, part, bent)].append((y, a))
        for k, v in sorted(agg.items()):
            ys = sorted({y for y, _a in v})
            angs = sorted({a for _y, a in v})
            print("BARE", k, len(v), "y", ys[0], ys[-1], "deg", angs[:6], "..", angs[-3:])
    print("MESHHASH", report["meshSha256"])
    staff_info = {"source": args.staff or "placeholder cylinder 1.7 m", "frame": "right-hand grip, see docs/BOSS-MAGE-HUMAN.md"}
    if report["errors"]:
        print("ERRORS", "; ".join(report["errors"]))
        if not (args.showcase or args.render):
            raise SystemExit("QA failed")
    elif writes:
        out.parent.mkdir(parents=True, exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
        print(f"SAVED {out}")
        specs(pieces, report, args.specs, {"previewStaff": "assets/source/eldoria-weapon-staff-elf-moonwood-v1.blend",
                                           "grip": "RightGripAttachment of RightHand (-90 deg X), see doc"})
    if args.export:
        if report["errors"]:
            raise SystemExit("QA failed; no export")
        for f in export_fbx(objs, pieces, args.export):
            print("EXPORT", f)
    if args.hash_only:
        return
    if args.render:
        render_dir = Path(args.render).resolve()
        if args.pieces_sheet:
            for f in render_pieces(items, pieces, objs, render_dir, args.threads):
                print("RENDER", f)
        if args.showcase:
            if args.heads or not args.poses:
                for f in head_closeups(items, objs, render_dir, args.threads):
                    print("RENDER", f)
            if args.heads:
                return
            staff_col = load_staff(args.staff) if args.staff else staff_placeholder()
            shots = showcase(items, objs, staff_col, render_dir, args.threads,
                             views=args.views.split(",") if args.views else None,
                             poses=args.poses.split(",") if args.poses else None)
            flat = []
            for label, fs in shots:
                for f in fs:
                    print("RENDER", f)
                flat += fs
            if len(shots) == 3 and len(flat) == 12:
                sheet = render_dir / "contact-sheet.png"
                paste_sheet(flat, sheet, 4, (620, 940))
                print("RENDER", sheet)


if __name__ == "__main__":
    main()
