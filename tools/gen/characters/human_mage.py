"""Dark old-sorcerer clothing kit for the modular human body (human_body.py), fitted to the body type `tall`: slim
charcoal robe, narrow skirt, long draped sleeves with hanging cuff tails, an ash-grey cowl-cape (two front panels,
long back cloak, open shoulder window) with a loose torn ash over-sleeve per arm over the shoulder joint, a soft
draped cowl that slumps back (no battlements, no point) with a thin iron circlet with bone spikes, belt, plus the sorcerer's long narrow white beard, moustache, angled heavy brows and side hair.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/human_mage.py -- \
    [--out assets/source/eldoria-characters-human-mage-v1.blend] [--specs assets/specs] \
    [--render assets/previews/characters-human-mage-v1] [--threads N]

  --showcase [--staff assets/source/eldoria-weapon-staff-elf-moonwood-v1.blend] --render DIR
      previews only (never writes the kit .blend or the spec): body + all mage pieces at scale 1.0, a staff in
      the right hand, front / side / rear / three-quarter in the neutral, hold and cast poses plus the relaxed pose
      without staff (contact-sheet.png only when all four poses and 16 views were rendered).
  --export DIR     one vertex-coloured FBX per piece (tools/gen/export_vertex_colors.py), the .blend is not written
  --pieces-sheet   with --render: also the flat piece sheet
  --recipes FILE --render DIR
      renders composed casters (recipes of tools/caster-compose.mjs compose/select) to DIR/casters/ (no QA, no files
      other than the previews); with --export also: the combined beard FBX in DIR/casters/

The same run (a write run) also writes assets/specs/characters-human-casters-v1.json: the compose-compatible spec of
the caster kit (tools/caster-compose.mjs, assets/characters/human-casters.manifest.json). It reuses these pieces; it
has no pieces of its own except the merged beard+moustache mesh Mage_Beard_LongMoustache (a beard option is one mesh).

Every piece is an addon of one R15 host part (human_body.assemble places it and applies the host's body-type
scale), exactly like human_bandit.py. Cloth is a closed shell wrapped round the body mesh of its host by ray casts
(human_bandit.Wrap / Envelope / grid_shell are imported read-only). No belly variants: the kit is meant for the
reference, thin, lean, strong, tall and short body types; a fat body needs its own variants (not built). Fitted for
`tall`; every one of the six male body types is gated with the same checks (see body_gates) and recorded in the
casters spec; only the types that pass are offered by the caster manifest.
Glow (gem, rune trim) is a plain bright vertex-colour material: no Neon, no particles.
Boss scale: assemble has no uniform scale; a boss is a uniform Studio-side scale of body + staff (e.g. 1.4x).
Draft art; welding, scaling and fit are unverified in Studio. Deterministic, no randomness.
"""
import argparse
import hashlib
import json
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
MAX_MAGE_TRIS = 9800  # all mage pieces together (beard, hair and brows included); 8,800 before slice 2b, 9,200 in 2b, 9,700 with the deeper folds (2c: 40 columns, Under_Plain up the shin), 9,800 in 2d and 2e (narrow lower opening, +156 skirt triangles)
# body (12,940 with the plain head since the rounder #261 body; it was 11,068) + all mage pieces, assembled. The old
# limit of 20,000 no longer held (21,642); 24,000 is the human kit limit of the people manifest (maxTriangles), the
# mage pieces stay under MAX_MAGE_TRIS. Project target, not a verified Roblox limit.
MAX_CHARACTER_TRIS = 24000
BODY_ORDER = ("tall", "reference", "thin", "lean", "strong", "short")  # the six male body types; "tall" is the fatal one
TAU = 2 * math.pi
FRONT, BACK = hbd.FRONT, hbd.BACK
Wrap, Envelope, grid_shell, cord, ragged, noise = hbd.Wrap, hbd.Envelope, hbd.grid_shell, hbd.cord, hbd.ragged, hbd.noise
cells_of = hbd.cells_of

_COLOURS = {
    "Charcoal": (46, 40, 38), "Soot": (26, 22, 22), "Ash": (108, 108, 104), "Wine": (96, 26, 38),
    "Bone": (164, 154, 130), "Iron": (64, 66, 72), "Glow": (168, 238, 196), "Rune": (96, 214, 150),
    "HairWhite": (222, 222, 216), "HairSilver": (176, 180, 188),
}
AGED_SKIN = (150, 134, 122)  # greyer, darker aged skin; material Human_Skin_Aged (tone "aged")
cc.PALETTE["Human_Skin_Aged"] = (AGED_SKIN, 0.0, 0.62)
for _n, _rgb in _COLOURS.items():
    cc.PALETTE[PREFIX + _n] = (_rgb, 0.5 if _n == "Iron" else 0.0, 0.5 if _n == "Iron" else 0.85)
(CHARCOAL, SOOT, ASH, WINE, BONE, IRON, GLOW, RUNE, HWHITE, HSILVER) = (PREFIX + n for n in _COLOURS)
# Recolours of the caster manifest (tools/caster-compose.mjs): extra cloth colours that no piece carries, only the
# palette so a recipe's dye map can name them (they are not in the mesh hash, which uses the materials pieces use).
DYE_COLOURS = {
    "Slate": (58, 66, 80), "Plum": (72, 36, 60), "Moss": (50, 62, 44), "Umber": (84, 58, 40), "Navy": (34, 42, 72),
    "Mist": (140, 142, 146), "Linen": (176, 166, 146), "Pale": (214, 210, 198),
}
for _n, _rgb in DYE_COLOURS.items():
    cc.PALETTE[PREFIX + _n] = (_rgb, 0.0, 0.85)
# hair colour of the plain head's own brows and pupils (same values as the people kit; recipes name them)
HAIR_COLOURS = {"brown": (66, 42, 26), "black": (26, 21, 19), "grey": (128, 124, 120), "white": (208, 204, 196)}
for _n, _rgb in HAIR_COLOURS.items():
    cc.PALETTE[f"Human_Hair_{_n.title()}"] = (_rgb, 0.0, 0.8)

NOD_POSE = {"Neck": (-8, 0, 0)}  # head pitched down (Motor6D Transform, degrees); the beard is checked in it
TURN_POSE = {"Neck": (0, 20, 0)}  # and turned
# Staff poses (Motor6D Transform, degrees). The staff is CARRIED, never planted: with the arm straight the grip is
# 0.64 m above the ground on the tall body but 0.68 m above the staff foot, so the foot would be below the floor.
# Wrist <= 30 degrees; shoulder + elbow + wrist about 90 degrees stands the staff upright (it points along the hand's -Z).
CARRY_POSE = {"RightShoulder": (6, 0, 2), "RightElbow": (45, 0, 0), "RightWrist": (28, 0, 0),
              "LeftShoulder": (8, 0, -14), "LeftElbow": (20, 0, 0)}  # neutral: staff carried upright in the hand
HOLD_POSE = {"RightShoulder": (20, 0, 0), "RightElbow": (60, 0, 0), "RightWrist": (10, 0, 0),
             "LeftShoulder": (12, 0, -14), "LeftElbow": (30, 0, 0)}  # carried upright, arm bent
CAST_POSE = {"RightShoulder": (30, -70, 26), "RightElbow": (10, 0, 0), "RightWrist": (-30, 0, 0),
             "LeftShoulder": (8, 0, -16), "LeftElbow": (25, 0, 0)}  # staff held out to the side and forward
STAFF_POSES = {"neutral": CARRY_POSE, "hold": HOLD_POSE, "cast": CAST_POSE}
STAFF_DEFAULT_LENGTH = 1.82  # metres, placeholder cylinder (the archmage staff: foot -0.68 .. top +1.14 from the grip)
# archmage staff v1 in the grip frame (metres, +Z along the staff), measured on its mesh: shaft radius 0.03, orb at the top
STAFF_FOOT, STAFF_TOP, STAFF_SHAFT_R, STAFF_ORB_Z, STAFF_ORB_R = -0.68, 1.14, 0.03, 1.0, 0.16
STAFF_HEAD_MIN = 0.02  # metres: gate, the staff (shaft or orb) stays this far from head, hood, beard and hair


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


def robe_wrap(e):
    return Wrap(e, -0.93, 0.80, gap=0.03, th=0.026, segs=30, ts=V_TS, snug=True)


def robe_outer(w):
    """Outer radius of the robe shell at (angle, y), bilinear over its grid (the cowl-cape lies on it)."""
    n = len(w.angles)

    def at(a, y):
        f = (a % TAU) / TAU * n
        i0 = int(f) % n
        i1, fu = (i0 + 1) % n, f - int(f)

        def col(i):
            ys, rad = w.ys[i], w.rad[i]
            if y >= ys[-1]:
                return rad[-1]
            for j in range(len(ys) - 1):
                if y <= ys[j + 1]:
                    return rad[j] + (rad[j + 1] - rad[j]) * max(y - ys[j], 0.0) / (ys[j + 1] - ys[j])
            return rad[-1]
        return col(i0) * (1 - fu) + col(i1) * fu + w.gap + w.th
    return at


def robe_torso(e, fat):
    g = orc.Geo()
    w = robe_wrap(e)
    c = w.col(FRONT)

    def half(j):
        """Half width in cells of the ivory under-robe at row j: a V at the chest narrowing to a placket."""
        top = j / w.nv
        return 3 if top > 0.72 else 2 if top > 0.62 else 1 if top > 0.5 else 0

    def colour(i, j):
        di = min((i - c) % w.nu, (c - i - 1) % w.nu)
        if di < half(j):
            return BONE
        return WINE if j == 0 else CHARCOAL
    w.add(g, colour)
    for side in (-1, 1):  # gold edge of the V and of the placket
        pts = [w.point((c + side * half(j)) % w.nu, j, w.gap + w.th + 0.004) for j in range(w.nv, 0, -1)
               if half(j) > 0]
        if len(pts) > 1:
            cord(g, pts, 0.016, BONE, segs=3)
    cord(g, [w.point(i, w.nv, w.gap + w.th) for i in range(w.nu)], 0.022, BONE, segs=3, closed=True,
         flat_axis=(0, 1, 0))
    return g


# --------------------------------------------------------------------------- cowl-cape and back cloak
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


CLOAK_NU = 36  # columns (u = 0 right front edge .. 1 left front edge, round the back)
CLOAK_ROWS = 10
CLOAK_FOLDS = 8.0  # fold ridges round the arc
# radius tables by height y (ascending) in the upper-torso frame: half width over the shoulders and arms, depth at
# the front (hugs the chest) and at the back. The shoulder line slopes from the neck ring (y 0.80) over the arm caps.
CLOAK_RX = [(-3.5, 1.50), (-2.0, 1.46), (-1.0, 1.38), (0.0, 1.27), (0.35, 1.25), (0.5, 1.27), (0.62, 1.24),
            (0.70, 1.12), (0.76, 0.98), (0.82, 0.88), (0.90, 0.80), (1.2, 0.84), (1.6, 0.96)]
CLOAK_RZF = [(-3.5, 0.50), (-0.6, 0.46), (0.3, 0.46), (0.7, 0.52), (0.8, 0.64), (1.6, 0.80)]
CLOAK_RZB = [(-3.5, 1.85), (-3.0, 1.60), (-2.5, 1.28), (-2.0, 1.08), (-1.0, 0.98), (0.3, 0.92), (0.6, 0.88),
             (0.97, 0.88), (1.6, 1.00)]
# half angle of the open front (chest V: the beard and the placket show)
CLOAK_GAP = [(-1.0, 0.60), (0.0, 0.56), (0.8, 0.52)]
# hem height by angular distance d from the front: two hanging front panels of uneven length (the right one is
# longer), a short shoulder drape over the upper arms, then the long back cloak
CLOAK_HEM_R = [(0.3, -0.62), (0.80, -0.58), (0.92, 0.20), (1.1, 0.64), (1.45, 0.72), (1.70, 0.74), (1.95, 0.50), (2.15, -0.10),
               (2.40, -1.3), (2.55, -2.45), (2.9, -2.95), (3.15, -3.0)]
CLOAK_HEM_L = [(0.3, -0.30), (0.80, -0.22), (0.92, 0.28), (1.1, 0.62), (1.55, 0.64), (1.80, 0.60), (2.15, -0.06),
               (2.40, -1.2), (2.55, -2.35), (2.9, -2.9), (3.15, -3.0)]
CLOAK_FRAY = [0.0, -0.14, -0.30, -0.10, -0.22, -0.04, -0.26]  # torn hem: tongues of uneven length
CLOAK_TOP = [(0.0, 0.72), (1.0, 0.74), (1.6, 0.80), (2.4, 0.84), (3.15, 0.84)]
CLOAK_WINDOW = (1.12, 1.95)  # angular distance from the front (rad) of the shoulder window without cloak
CLOAK_COLLAR = 0.55  # soft standing collar behind the head, on top of CLOAK_TOP


def fold_u(u, y):
    """Fold ridge value 0 (valley) .. 1 (ridge) of the cloak: runs vertically, drifts a little with height."""
    ph = TAU * CLOAK_FOLDS * u + 0.9 * math.sin(TAU * 2 * u + 1.0) + 0.5 * y
    return 0.5 + 0.5 * math.sin(ph)


def fold_depth(u):
    return 0.70 + 0.30 * math.sin(TAU * 3 * u + 0.4)  # ridges differ in depth


def cloak_gap(y):
    return tab(CLOAK_GAP, y)


def cloak_a(u, y):
    gh = cloak_gap(y)
    return FRONT + gh + (TAU - 2 * gh) * u


def front_dist(a):
    return abs(math.remainder(a - FRONT, TAU))


def cloak_radius(a, y):
    rx = tab(CLOAK_RX, y)
    rzf, rzb = tab(CLOAK_RZF, y), tab(CLOAK_RZB, y)
    rz = rzf + (rzb - rzf) * smooth((math.sin(a) + 0.6) / 1.2)
    n = 2.3  # a little squarish cross-section: clears the sleeve corners
    return (abs(math.cos(a) / rx) ** n + abs(math.sin(a) / rz) ** n) ** (-1.0 / n)


def cloak_hem(u):
    a = cloak_a(u, -0.3)
    rem = math.remainder(a - FRONT, TAU)  # > 0: the character's right (+X) side
    d = abs(rem)
    k = round(u * CLOAK_NU)
    base = tab(CLOAK_HEM_R if rem > 0 else CLOAK_HEM_L, d)
    # tongues of the torn hem on the front panels and on the back cloak, none over the shoulders: the over-sleeve
    # swings under the shoulder hem there
    weight = (1.0 - smooth((d - 0.8) / 0.2)) * (0.6 + 0.4 * smooth((d - 0.3) / 0.6)) + smooth((d - 1.95) / 0.25)
    return base + CLOAK_FRAY[k % len(CLOAK_FRAY)] * weight


def cloak_top(u):
    a = cloak_a(u, 0.8)
    d = front_dist(a)
    return tab(CLOAK_TOP, d) + CLOAK_COLLAR * smooth(1.0 - (math.pi - d) / 1.25)


def cloak_levels(u):
    """Heights of the grid rows of column u, hem first; the rows crowd towards the top (the shoulder)."""
    hem, top = cloak_hem(u), cloak_top(u)
    n = CLOAK_ROWS
    return [top - (top - hem) * ((n - k) / n) ** 1.35 for k in range(n + 1)]


def fold_amp(y, d):
    """Fold depth: deep behind, subtle on the front panels that lie on the chest."""
    return (0.44 * smooth((1.0 - y) / 1.5) + 0.03) * (0.30 + 0.70 * smooth((d - 0.9) / 0.8))


def cloak(e, fat):
    """Cowl-cape with a long back cloak, one closed cloth: a soft standing collar behind the head, rounded sloping
    shoulders that drape over the upper arms, two hanging front panels of uneven length (torn hem) on the chest
    either side of an open V, and the long back cloak (fold ridges, wavy torn hem) behind and outside the arms."""
    g = orc.Geo()
    robe_surface = robe_outer(robe_wrap(e))
    nu = CLOAK_NU
    us = [i / nu for i in range(nu + 1)]
    nv = CLOAK_ROWS
    inner, outer = [], []
    for u in us:
        pts = []
        for y in cloak_levels(u):
            a = cloak_a(u, y)
            d = front_dist(a)
            r = max(cloak_radius(a, y), robe_surface(a, y) + 0.015)
            pts.append((a, y, r + fold_amp(y, d) * fold_depth(u) * fold_u(u, y)))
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
    def has_cloth(i, j):  # no cloth over the shoulder joints: the over-sleeves (arm pieces) cover them
        return not (CLOAK_WINDOW[0] < front_dist(cloak_a((i + 0.5) / nu, 0.8)) < CLOAK_WINDOW[1])

    grid_shell(g, nu, nv, False, lambda i, j: outer[i][j], lambda i, j: inner[i][j], has_cloth, ASH)
    return g


# --------------------------------------------------------------------------- hips and legs
SKIRT_GAP, SKIRT_TH = 0.045, 0.03
SKIRT_TS = [0, 0.08, 0.19, 0.33, 0.50, 0.70, 0.88, 1.0]
SLIT_Y = -0.45  # the front opens below this y (lower torso frame)


def skirt_wrap(e):
    def hem(a):
        return -2.20 + 0.07 * noise(a * 2.0, 4.0)

    return Wrap(e, hem, 0.12, gap=SKIRT_GAP, th=SKIRT_TH, segs=36, hang=True, ts=SKIRT_TS,
                flare=lambda a, t: 0.07 * (1 - t) ** 2.2)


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
    w.add(g, lambda i, j: WINE if j == 0 else CHARCOAL, cells=lambda i, j: not open_cell(i, j))
    lining(g, f0, e, SOOT)
    jt = min(j for j in range(w.nv) if w.ys[c % w.nu][j + 1] > SLIT_Y + 0.05)  # first closed row at the front
    edge_l, edge_r = (c - k) % w.nu, (c + k) % w.nu
    for i in (edge_l, c + k):
        cord(g, [w.point(i % w.nu, j, w.gap + w.th + 0.004) for j in range(jt, -1, -1)], 0.024, BONE, segs=3)
    cord(g, [w.point((c - k + d) % w.nu, jt, w.gap + w.th + 0.004) for d in range(2 * k + 1)], 0.024, BONE, segs=3)
    cord(g, [w.point((c + k + d) % w.nu, 0, w.gap + w.th + 0.003) for d in range(w.nu - 2 * k + 1)], 0.024,
         BONE, segs=3)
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
    w.add(g, SOOT)
    return g


def under_lower(e, fat):
    g = orc.Geo()
    w = Wrap(e, -0.60, 0.66, gap=0.05, th=0.028, segs=18, ts=[0, 0.28, 0.66, 0.92, 1.0], flare=lambda a, t: 0.10 * (1 - t) ** 2)
    for i in range(len(w.angles)):
        w.rad[i][-1] = 0.006 - w.gap
        w.rad[i][-2] += 0.02
    w.add(g, SOOT)
    cord(g, [w.point(i, 0, w.gap + w.th) for i in range(w.nu)], 0.02, BONE, segs=3, closed=True,
         flat_axis=(0, 1, 0))
    return g


# --------------------------------------------------------------------------- simple long robe (slice 2b)
# One cloth surface over two R15 parts: the torso (UpperTorso host) and the skirt (LowerTorso host). Both are built
# from ONE shared description (plain_data): the skirt has an underlap collar that runs a little way up INSIDE the torso
# hem, the torso hem is thin and ends on the skirt surface, the radius profile is continuous (radial step PL_STEP,
# same slope) and both sides use the same fold function, so the waist seam is no step and no change of shading. The
# vertex normals are set by hand (custom normals, here, not in the shared make_mesh).
WAIST_LIFT = (hb.att("LowerTorso", "WaistRigAttachment") - hb.att("UpperTorso", "WaistRigAttachment")).y  # lower-frame y = upper-frame y + lift
SEAM_YU = -0.93  # torso hem (upper-torso frame, studs)
SEAM_YL = SEAM_YU + WAIST_LIFT  # the same height in the lower-torso frame
PL_SEGS = 60  # asks for 60 columns, Wrap builds 40 (cells_of: x 0.66)
PL_FOLDS = 8  # fold ridges round the robe: 5 columns each (the spectrum measures about 6 dominant on the back arc)
PL_STEP = 0.006  # studs (1.7 mm): the skirt surface lies this far inside the torso hem surface (gate: 2 mm)
PL_TORSO_TH = [0.004, 0.012, 0.026, 0.026, 0.026, 0.026, 0.026, 0.026]  # cloth thickness per torso row: thin at the hem
PL_SKIRT_TS = [0, 0.16, 0.32, 0.48, 0.64, 0.80, 0.90, 0.93, 0.96, 1.0]  # t = 0 hem .. 1 seam
PL_SKIRT_TH = 0.024
PL_HEM_LOW = -2.215  # lowest edge of the skirt (lower-torso frame): 0.055 studs above the old lowest edge, margin for the hem gate
PL_SLIT_CLOSED = 8  # rows between the seam and the top row of the opening cells; the visible top edge is row nv - PL_SLIT_CLOSED + 1 = 2, an arch (PL_ARCH_*)
PL_ARCH_CENTRE = -1.20  # lower-torso frame, studs: height of the opening's top edge at the centre (None: the 2d edge, no arch); the lower under-robe shows from -1.15 on tall, the Under_Plain band reaches -1.11 tall and -1.06 thin
PL_ARCH_CORNER = -1.40  # the two corners of the opening (the edge falls from the centre to them, k squared)
PL_FRONT_MIX = 1.0  # share of the undamped fold amplitude the SHADING normals use in the front, from dd 0.24 (ramp 0.5), capped below
PL_FRONT_SHADE_CAP = 4.0  # shading amplitude at most this many times the geometric (damped) one
PL_SLIT_K = 2  # the front cut is 4 columns wide (2 * PL_SLIT_K, 5 edge nodes), from the arch down to the hem (the sash tails hang free in it)

PL_FLARE = 0.26  # studs of A-line flare at the hem on top of the leg clearance
_ENV = {}  # host -> envelope of the pieces being built (make_pieces); the skirt needs the torso's too
_PLAIN = {}  # cache of plain_data
PLAIN_SEAM = {}  # vertex indices at the seam (filled by plain_data users), for the seam gate


def smax(a, b, k=0.012):
    return 0.5 * (a + b + math.sqrt((a - b) ** 2 + k * k))


def plain_fold(a, yl, amp, pleat=0.0):
    """Outward fold ridge (0 .. amp) of the simple robe at angle a, lower-frame height yl: vertical ridges that drift with
    the height, differ in depth and in spacing."""
    ph = PL_FOLDS * a + 0.5 * math.sin(2 * a + 0.7) + 0.2 * math.sin(5 * a + 1.9) + 0.30 * yl
    ridge = (0.5 + 0.5 * math.sin(ph)) ** 1.3
    depth = 0.75 + 0.25 * math.sin(3 * a + 0.4) + 0.12 * math.sin(7 * a + 2.1)
    depth *= 1.0 + 0.55 * pleat * max(0.0, math.sin(2 * a + 2.3)) ** 4  # a few deeper pleats (the skirt only, from the sash down)
    return amp * depth * ridge


def torso_fold_amp(yl):
    return 0.008 * (1.0 - smooth((yl - SEAM_YL) / 1.0))  # zero over the shoulders


def skirt_fold_amp(yl):
    """Fold depth (studs): the old 0.008 down to the sash and the two rows under it (dd 0.24: waist step and normal gates), then deepening to the hem."""
    dd = max(SEAM_YL - yl, 0.0)
    return 0.008 + PL_FOLD_DEEP * (max(dd - 0.24, 0.0) / 2.0) ** 0.4


PL_FOLD_DEEP = 0.36
PL_FRONT_DAMP = 0.85  # fold damping at the front apron down to dd 0.9 (the sash tails hang there; 0.35 made the tails cut the skirt, 26 faces)
PL_SHADE = 5.0  # shading normals follow a surface whose folds are this many times deeper than the real ones (below the sash)



def skirt_hem(a):
    """Irregular lower edge: only ever UP from PL_HEM_LOW (tongues and scallops), so the hem gate margin stays."""
    return (PL_HEM_LOW + 0.15 * (0.5 + 0.5 * math.sin(3 * a + 0.4)) ** 1.5 + 0.07 * max(0.0, math.sin(11 * a + 1.3))
            + 0.04 * max(0.0, math.sin(17 * a + 0.2)))


def skirt_gap(y):
    """How far the INNER skirt surface must stay off the sampled skin so it clears the under-robe (thigh shell and shin
    shell with its flared cuff and the robe-coloured Under_Plain band)."""
    thigh = 0.126 * smooth((-0.03 - y) / 0.14)
    t = min(max((y + 2.267) * 0.74, 0.0), 1.0)  # position along the under-robe shin: 0 cuff .. 1 knee
    cuff = 0.090 + 0.040 * (1.0 - smooth((t - 0.80) / 0.12)) + 0.10 * (1.0 - t) ** 2  # Under_Plain reaches t = 0.87
    return max(thigh, cuff * smooth((-0.8 - y) / 0.3))


def grid_normals(pts, closed, sign):
    """Smooth vertex normals of a grid of points pts[i][j] (i round, j up the rows): central differences."""
    ni, nj = len(pts), len(pts[0])
    out = []
    for i in range(ni):
        row = []
        for j in range(nj):
            ia, ib = ((i - 1) % ni, (i + 1) % ni) if closed else (max(i - 1, 0), min(i + 1, ni - 1))
            di = pts[ib][j] - pts[ia][j]
            dj = pts[i][min(j + 1, nj - 1)] - pts[i][max(j - 1, 0)]
            n = di.cross(dj)
            row.append(n.normalized() * sign if n.length > 1e-12 else Vector((0, 1, 0)))
        out.append(row)
    return out


def plain_data():
    """Both pieces of the simple robe from one description: dict with torso/skirt outer and inner grids (host-frame
    studs, column i, row j; j = 0 hem .. top) and the seam normals shared by both."""
    if "data" in _PLAIN:
        return _PLAIN["data"]
    eu, el = _ENV["UpperTorso"], _ENV["LowerTorso"]
    wt = Wrap(eu, SEAM_YU, 0.80, gap=0.03, th=0.026, segs=PL_SEGS, ts=V_TS, snug=True)
    nu = wt.nu
    ys_t = wt.ys[0]
    for i, a in enumerate(wt.angles):  # the hem rows follow the body at the waist (the Wrap window would reach down into the hips)
        for j in (0, 1):
            wt.rad[i][j] = max(eu.radius(ys_t[j], a, 0.05, TAU / nu), 0.0)
    t_out, t_in, t_plain = [], [], []
    for i, a in enumerate(wt.angles):
        orow, irow, prow = [], [], []
        for j, y in enumerate(ys_t):
            plain = wt.rad[i][j] + wt.gap + wt.th
            r = plain + plain_fold(a, y + WAIST_LIFT, torso_fold_amp(y + WAIST_LIFT))
            orow.append(eu.point(y, a, r))
            irow.append(eu.point(y, a, r - PL_TORSO_TH[j]))
            prow.append(plain)
        t_out.append(orow)
        t_in.append(irow)
        t_plain.append(prow)
    r_t = lambda i, j: math.hypot(t_out[i][j].x - eu.cx, t_out[i][j].z - eu.cz)  # noqa: E731
    # skirt: rows 0 .. nv from the hem to the seam (Wrap sampling of the skin incl. the legs), plus one collar row
    ws = Wrap(el, skirt_hem, SEAM_YL, gap=0.0, th=0.0, segs=PL_SEGS, hang=True, ts=PL_SKIRT_TS)
    assert ws.nu == nu
    nv = ws.nv
    y_collar = WAIST_LIFT + ys_t[1]
    s_out, s_in, s_sho, s_shi = [], [], [], []
    c_f = ws.col(FRONT)
    ar = nv - PL_SLIT_CLOSED + 1  # the row of the visible top edge of the opening
    if PL_ARCH_CENTRE is not None:  # the edge nodes form an arch: highest at the centre, lowest at the corners; radius resampled with Wrap's own window
        for k in range(-PL_SLIT_K, PL_SLIT_K + 1):
            i = (c_f + k) % nu
            a = ws.angles[i]
            yn = PL_ARCH_CORNER + (PL_ARCH_CENTRE - PL_ARCH_CORNER) * (1.0 - (k / PL_SLIT_K) ** 2)
            assert ws.ys[i][ar - 1] < yn < ws.ys[i][ar + 1], (i, yn)
            ws.ys[i][ar] = yn
            dyw = (SEAM_YL - skirt_hem(a)) / nv
            r_arch = max(el.radius(yn, a, dyw, TAU / nu, -0.5), 0.0, ws.rad[i][ar + 1])  # never below the row above (hang)
            ws.rad[i][ar] = r_arch
            for jj in range(ar - 1, -1, -1):
                ws.rad[i][jj] = max(ws.rad[i][jj], ws.rad[i][jj + 1])
    belt_skin = [el.radius(BELT_Y, a, 0.08, TAU / 20) for a in ws.angles]  # the same sample the sash ring uses
    for i, a in enumerate(ws.angles):
        r0, r1 = t_plain[i][0], t_plain[i][1]  # the torso radius without its folds (the skirt adds the same folds)
        m = (r0 - r1) / (ys_t[1] - ys_t[0])  # growth of the torso radius per stud going down
        m = min(max(m, -0.05), 0.35)
        rows = []
        prev = None
        for j in range(nv, -1, -1):  # from the seam downwards (hang: never narrower than the row above)
            y = ws.ys[i][j]
            dd = max(SEAM_YL - y, 0.0)
            base = r0 - PL_STEP + m * dd + (PL_FLARE / 2.3 ** 2) * dd * dd + 0.07 * smooth((dd - 1.6) / 0.6)
            need = ws.rad[i][j] + skirt_gap(y) + PL_SKIRT_TH
            r = base if j == nv else smax(base, need)
            if j < nv and dd < 0.2:  # at the sash (strap down to dd 0.144): stay inside it, inner surface about 0.0865 off ITS skin sample
                r = min(r, belt_skin[i] + 0.062)
            if prev is not None and dd > 0.3:
                r = max(r, prev)
            prev = r
            rows.append((j, y, r, dd))
        rows.sort()
        outer, inner, shade_o, shade_i = [], [], [], []
        for j, y, r, dd in rows:
            amp = skirt_fold_amp(y)
            th = 0.004 + (PL_SKIRT_TH - 0.004) * smooth(dd / 0.6)
            side = math.cos(a) ** 2  # the hips and hands at the sides: shallow ridges there (the bell sleeves hang beside them)
            amp *= 1.0 - 0.75 * side * smooth((dd - 0.16) / 0.3) * (1.0 - smooth((dd - 0.8) / 0.8))
            amp_free = amp
            if dd < 1.2:  # the front apron stays smooth (the sash tails hang in front of it); the seam row keeps its folds
                amp *= 1.0 - PL_FRONT_DAMP * math.exp(-(front_d(a) / 0.6) ** 2) * smooth(dd / 0.15) * (1.0 - smooth((dd - 0.9) / 0.3))
            ro = r + plain_fold(a, y, amp, smooth(dd / 0.5))  # same fold function as the torso: equal at the seam
            outer.append(el.point(y, a, ro))
            inner.append(el.point(y, a, ro - th))
            kk = 1.0 + (PL_SHADE - 1.0) * smooth((dd - 0.24) / 0.5)  # 1 at the seam and the sash: the seam normals stay as they were
            amp_s = min(amp + PL_FRONT_MIX * (amp_free - amp) * smooth((dd - 0.24) / 0.5), PL_FRONT_SHADE_CAP * amp)  # the front shading is less damped than the geometry
            fold_s = ro - r if amp_s == amp else plain_fold(a, y, amp_s, smooth(dd / 0.5))
            shade_o.append(el.point(y, a, r + kk * fold_s))
            shade_i.append(el.point(y, a, r + kk * fold_s - th))
        # collar row: inside the torso, below its inner surface (torso row 1)
        rc = r_t(i, 1) - PL_TORSO_TH[1] - 0.002
        outer.append(el.point(y_collar, a, rc))
        inner.append(el.point(y_collar, a, rc - 0.006))
        shade_o.append(outer[-1])
        shade_i.append(inner[-1])
        s_out.append(outer)
        s_in.append(inner)
        s_sho.append(shade_o)
        s_shi.append(shade_i)
    # normals: outer faces away from the axis, inner faces towards it; the seam rows share one normal
    def sign_of(pts, cx, cz):
        mid = len(pts[0]) // 2
        votes = 0.0
        for i, col in enumerate(pts):
            n = (pts[(i + 1) % len(pts)][mid] - pts[i - 1][mid]).cross(col[min(mid + 1, len(col) - 1)] - col[mid - 1])
            votes += n.dot(Vector((col[mid].x - cx, 0.0, col[mid].z - cz)))
        return 1.0 if votes > 0 else -1.0
    sgn_t, sgn_s = sign_of(t_out, eu.cx, eu.cz), sign_of(s_out, el.cx, el.cz)
    nt_o, nt_i = grid_normals(t_out, True, sgn_t), [[-n for n in col] for col in grid_normals(t_in, True, sgn_t)]
    ns_o, ns_i = grid_normals(s_sho, True, sgn_s), [[-n for n in col] for col in grid_normals(s_shi, True, sgn_s)]
    for i in range(nu):  # one shared normal at the seam (torso hem row 0 = skirt row nv)
        n = (nt_o[i][0] + ns_o[i][nv]).normalized()
        nt_o[i][0] = ns_o[i][nv] = n
    data = {"nu": nu, "nv_skirt": nv, "t_out": t_out, "t_in": t_in, "s_out": s_out, "s_in": s_in,
            "t_nout": nt_o, "t_nin": nt_i, "s_nout": ns_o, "s_nin": ns_i, "wt": wt, "ws": ws}
    _PLAIN["data"] = data
    return data


def pos_key(v):
    return (round(v.x, 6), round(v.y, 6), round(v.z, 6))


def attach_normals(g, outer, inner, nout, nin):
    """g.vnormals: vertex index -> (side, normal) for every vertex of a grid shell (side 0 outer, 1 inner)."""
    look = {}
    for i, col in enumerate(outer):
        for j, p in enumerate(col):
            look[pos_key(p)] = (0, nout[i][j])
    for i, col in enumerate(inner):
        for j, p in enumerate(col):
            look[pos_key(p)] = (1, nin[i][j])
    g.vnormals = {k: look[pos_key(v)] for k, v in enumerate(g.verts) if pos_key(v) in look}


def plain_torso(e, fat):
    d = plain_data()
    g = orc.Geo()
    grid_shell(g, d["nu"], len(V_TS) - 1, True, lambda i, j: d["t_out"][i][j], lambda i, j: d["t_in"][i][j], None, CHARCOAL)
    attach_normals(g, d["t_out"], d["t_in"], d["t_nout"], d["t_nin"])
    PLAIN_SEAM["torso"] = {"hem": [next(k for k, v in enumerate(g.verts) if pos_key(v) == pos_key(d["t_out"][i][0])) for i in range(d["nu"])],
                           "above": [next(k for k, v in enumerate(g.verts) if pos_key(v) == pos_key(d["t_out"][i][1])) for i in range(d["nu"])]}
    return g


def plain_skirt(e, fat):
    d = plain_data()
    g = orc.Geo()
    ws = d["ws"]
    nu, nv = d["nu"], d["nv_skirt"]
    c = ws.col(FRONT)
    slit = {(c + k) % nu for k in range(-PL_SLIT_K, PL_SLIT_K)}

    def open_cell(i, j):
        return i in slit and j <= nv - PL_SLIT_CLOSED  # below the pelvis: nothing bare can show
    grid_shell(g, nu, nv + 1, True, lambda i, j: d["s_out"][i][j], lambda i, j: d["s_in"][i][j],
               lambda i, j: not open_cell(i, j), CHARCOAL)
    attach_normals(g, d["s_out"], d["s_in"], d["s_nout"], d["s_nin"])
    idx = {pos_key(v): k for k, v in enumerate(g.verts)}
    ce = ws.col(FRONT)
    PLAIN_SEAM["skirt"] = {"edge": [idx[pos_key(d["s_out"][(ce + k) % nu][nv - PL_SLIT_CLOSED + 1])] for k in range(-PL_SLIT_K, PL_SLIT_K + 1)],
                           "seam": [idx[pos_key(d["s_out"][i][nv])] for i in range(nu)],
                           "below": [idx[pos_key(d["s_out"][i][nv - 1])] for i in range(nu)]}
    return g


UNDER_PLAIN_Y = (-0.64, 0.50)  # LowerLeg frame: from just below the under-robe cuff (hem -0.60) up the shin to just under the knee (0.66)


def under_plain(e, fat):
    """Robe-coloured overlay of the under-robe cuff of the simple robe (the under-robe is black and cannot depend on the
    top): a thin flared band on the shin, a little wider than Robe_Under_Lower, ending just below its cuff."""
    g = orc.Geo()

    def flare(a, t):
        y = UNDER_PLAIN_Y[0] + (UNDER_PLAIN_Y[1] - UNDER_PLAIN_Y[0]) * t
        return 0.10 * (1.0 - (max(y, -0.60) + 0.60) / 1.26) ** 2

    w = Wrap(e, UNDER_PLAIN_Y[0], UNDER_PLAIN_Y[1], gap=0.102, th=0.016, segs=18, hang=True,
             ts=[0, 0.07, 0.22, 0.45, 0.68, 0.88, 1.0], flare=flare)
    for i in range(len(w.angles)):  # the top edge settles on the under-robe
        w.rad[i][-1] -= 0.022
        w.rad[i][-2] -= 0.012
    w.add(g, CHARCOAL)
    return g


# --------------------------------------------------------------------------- arms
UPPER_TS = [0, 0.04, 0.3, 0.58, 0.8, 0.93, 1.0]
UPPER_TOP = 0.585  # nominal apex height of the cap (arm frame); fit_dome raises it where the skin dome is higher
DOME_ROWS = 3  # rows under the apex that are fitted over the shoulder dome and offset along the surface normal
DOME_MARGIN = 0.006  # studs: the inner surface of the cap stays this far above the skin of the arm, measured vertically (a larger lift reaches the nodding beard)


class DomeWrap(Wrap):
    """A Wrap whose top rows are offset along the profile normal (the cap keeps its thickness where it runs flat)
    and fitted over the skin dome (fit_dome)."""

    def point(self, i, j, extra):
        ys, rad = self.ys[i], self.rad[i]
        out = Vector((1.0, 0.0))
        if j > self.nv - DOME_ROWS:
            lo, hi = max(j - 1, 0), min(j + 1, self.nv)
            out = Vector((ys[hi] - ys[lo], max(rad[lo] - rad[hi], 0.0))).normalized()
        return self.env.point(ys[j] + extra * out.y, self.angles[i], rad[j] + extra * out.x)


def skin_top(env, x, z):
    """Height of the highest skin surface of the envelope's meshes over (x, z), or None."""
    best = None
    for t in env.trees:
        hit = t.ray_cast(Vector((x, 9.0, z)), Vector((0.0, -1.0, 0.0)))[0]
        if hit is not None and (best is None or hit.y > best):
            best = hit.y
    return best


def fit_dome(w):
    """Raise the dome rows of a closed wrap until the inner surface of every cell clears the skin below it by
    DOME_MARGIN (samples on a 5 x 5 grid per cell). The skin dome of the upper arm peaks off the arm axis, towards the
    torso; a cap that closes on the axis leaves that flank bare. Rows only go up, never down, and stay ordered."""
    for _ in range(8):
        moved = False
        for i in range(w.nu):
            i2 = (i + 1) % w.nu
            for j in range(max(w.nv - DOME_ROWS, 0), w.nv):
                c = [w.point(i, j, w.gap), w.point(i2, j, w.gap), w.point(i, j + 1, w.gap), w.point(i2, j + 1, w.gap)]
                short = 0.0
                for u in (0.0, 0.25, 0.5, 0.75, 1.0):
                    for v in (0.0, 0.25, 0.5, 0.75, 1.0):
                        q = (c[0] * (1 - u) + c[1] * u) * (1 - v) + (c[2] * (1 - u) + c[3] * u) * v
                        h = skin_top(w.env, q.x, q.z)
                        if h is not None:
                            short = max(short, h + DOME_MARGIN - q.y)
                if short > 1e-4:
                    for ii, jj in ((i, j), (i2, j), (i, j + 1), (i2, j + 1)):
                        w.ys[ii][jj] += short
                    moved = True
        for ys in w.ys:
            for j in range(1, len(ys)):
                ys[j] = max(ys[j], ys[j - 1] + 0.004)
        if not moved:
            break


def upper_wrap(e):
    w = DomeWrap(e, -0.50, UPPER_TOP, gap=0.03, th=0.028, segs=18, ts=UPPER_TS, flare=lambda a, t: 0.02 * (1 - t) ** 2)
    for i in range(len(w.angles)):
        w.rad[i][-1] = 0.006 - w.gap  # cap over the shoulder
        w.rad[i][-2] += 0.02
        w.rad[i][0] = 0.006 - w.gap  # bag over the elbow
    fit_dome(w)
    return w


def sleeve_upper(side):
    def build(e, fat):
        g = orc.Geo()
        w = upper_wrap(e)
        w.add(g, CHARCOAL)
        cord(g, [w.point(i, 1, w.gap + w.th) for i in range(w.nu)], 0.02, BONE, segs=3, closed=True,
             flat_axis=(0, 1, 0))
        return g
    return build


CUFF_Y = {"Left": -0.54, "Right": -0.46}  # forearm-frame height of the sleeve hem: the right one ends higher so the staff hand stays free
RIGHT_TAIL = 1.0  # length of the right cuff tail below the wrist relative to the left
OVER_ARC_FRONT, OVER_ARC_BACK = 1.3, 1.6  # reach round the arm from the outside at the hem (rad); torso side open
OVER_ARC_TOP = 0.6  # and at the cap over the joint: the cloth narrows to a petal on the outer shoulder
OVER_TOP, OVER_GAP, OVER_TH, OVER_CLEAR = 0.45, 0.075, 0.026, 0.035  # top: over the dome of the shoulder joint
OVER_TEETH = [0.0, -0.11, 0.05, -0.17, -0.02, -0.14, 0.03, -0.09, -0.16, 0.0]  # torn hem: tongues of uneven length
OVER_CAP = 0.5  # radius of the top ring relative to the row below
OVER_FOLDS = 4.2  # fold ridges per radian round the sleeve
OVER_TS = [0, 0.17, 0.36, 0.56, 0.74, 0.88, 0.96, 1.0]  # dense over the shoulder dome
OVER_COLS = 9


def sleeve_over(side):
    """Loose ash over-sleeve of the upper arm: a petal of cloth over the shoulder joint falling to mid upper arm, fold
    waves and an uneven torn hem. Open on the torso side (zero overlap with the robe), so it moves with the arm and
    does not clip the cloak when the arm is raised. A separate piece per arm on the UpperArm host."""
    outer = 0.0 if side == "Right" else math.pi
    back = 1.0 if side == "Right" else -1.0  # angle step towards the back of the character

    def build(e, fat):
        g = orc.Geo()
        under = robe_outer(upper_wrap(e))  # outer surface of the charcoal sleeve below: stay clear of it
        ts, nu = OVER_TS, OVER_COLS
        last = len(ts) - 1
        inner, outr = [], []
        for k in range(nu + 1):
            frac = 2.0 * k / nu - 1.0  # -1 front edge .. +1 back edge
            d = abs(frac)
            hem = (-0.30 + OVER_TEETH[k % len(OVER_TEETH)] + 0.22 * smooth((d - 0.45) / 0.55))
            rows = []
            for j, t in enumerate(ts):
                lim = OVER_ARC_FRONT if frac < 0 else OVER_ARC_BACK
                lim = lim + (OVER_ARC_TOP - lim) * smooth((t - 0.40) / 0.60)
                a = outer + back * frac * lim
                y = hem + (OVER_TOP - hem) * t
                rows.append([a, y])
            rad = []
            for j, (a, y) in enumerate(rows):
                lo, hi = rows[max(j - 1, 0)][1], rows[min(j + 1, last)][1]
                dy = max(abs(hi - lo) / 2, 0.05)
                r = max(e.radius(y, a, dy, 0.2, -0.15 if j == last else -0.5), 0.0)
                need = max(under(a, lo + (hi - lo) * q / 6) for q in range(7))  # clear of the sleeve below
                r = max(r, need + OVER_CLEAR - OVER_GAP)
                r += 0.26 * (1 - ts[j]) ** 1.6 * (1 - 0.6 * smooth(d))  # bell flare, less at the open edges
                ridge = 0.5 + 0.5 * math.sin(OVER_FOLDS * (a - outer) + 0.6)
                r += 0.09 * (1 - ts[j]) ** 1.2 * ridge  # ridges only add: never towards the arm
                rad.append(r)
            for j in range(last - 1, -1, -1):  # loose cloth never tucks in below a wider place
                rad[j] = max(rad[j], rad[j + 1])
            a_top, y_top = rows[last]
            need_top = max(under(a_top, y_top + (rows[last - 1][1] - y_top) * q / 6) for q in range(7))
            rad[last] = max(OVER_CAP * rad[last - 1], need_top + OVER_CLEAR - OVER_GAP)  # the cap narrows over the joint
            inner.append([e.point(y, a, r + OVER_GAP) for (a, y), r in zip(rows, rad)])
            outr.append([e.point(y, a, r + OVER_GAP + OVER_TH) for (a, y), r in zip(rows, rad)])
        grid_shell(g, nu, last, False, lambda i, j: outr[i][j], lambda i, j: inner[i][j], None, ASH)
        return g
    return build


def sleeve_drape(side):
    """Long draped sleeve of the forearm: loose over the forearm from the elbow to the wrist (the hand stays free),
    with a hanging cuff tail that falls from the wrist at the outer-back side of the forearm, below the hand."""
    outer = 0.0 if side == "Right" else math.pi
    centre = BACK + (outer - BACK) * 0.40  # behind the outside of the forearm: the outer view of the hand stays free
    sgn = 1.0 if side == "Right" else -1.0  # angle step towards the back
    hems = [-1.02, -1.16, -1.08, -1.26, -1.10, -1.20, -0.98]  # uneven torn hem, longest towards the back
    tail_top = CUFF_Y[side] + 0.04  # the cuff tail starts just above the sleeve hem
    hems = [tail_top + (h + 0.50) * (RIGHT_TAIL if side == "Right" else 1.0) for h in hems]

    def build(e, fat):
        g = orc.Geo()
        w = Wrap(e, CUFF_Y[side], 0.33, gap=0.03, th=0.028, segs=18, hang=True, ts=[0, 0.07, 0.3, 0.55, 0.78, 0.95, 1.0],
                 flare=lambda a, t: 0.05 * (1 - t) ** 2.2)
        for i in range(len(w.angles)):
            w.rad[i][-1] = 0.006 - w.gap  # closed over the elbow
            w.rad[i][-2] += 0.02
        f0 = len(g.faces)
        w.add(g, lambda i, j: WINE if j == 0 else CHARCOAL)
        lining(g, f0, e, WINE)
        cord(g, [w.point(i, 0, w.gap + w.th) for i in range(w.nu)], 0.022, BONE, segs=3, closed=True,
             flat_axis=(0, 1, 0))
        angs = [centre + sgn * (k - 3) * 0.2 for k in range(len(hems))]
        index = {round(a, 6): k for k, a in enumerate(angs)}

        def prof(a, t):
            hem = hems[index[round(a, 6)]]
            return 0.34 + 0.30 * (1 - t) ** 1.5, hem + (tail_top - hem) * t

        f1 = len(g.faces)
        sheet_shell(g, e, angs, [0, 0.22, 0.5, 0.78, 1.0], prof, 0.03, False,
                    lambda i, j: WINE if j == 0 else CHARCOAL)
        lining(g, f1, e, WINE)
        return g
    return build


BELL_FLARE = 0.30  # studs the bell opens beyond the forearm at its hem
BELL_HEM_Y = {"Left": -0.56, "Right": -0.50}  # forearm-frame hem height at the front (the hand stays free)
BELL_HEM_BACK = 0.10  # the hem hangs this much lower at the back of the forearm
BELL_TS = [0, 0.07, 0.17, 0.29, 0.42, 0.56, 0.70, 0.84, 0.95, 1.0]


def sleeve_bell(side):
    """Wide open bell sleeve of the simple robe (LowerArm host): a loose tube from the elbow that opens into a wide bell
    at the wrist, with a cross-section that is not round (wider outwards and backwards), soft fold ridges along it and
    an irregular lower edge that tapers up in tongues. The hem is lifted at the front of the forearm and lower at the
    back, so the hand stays free in the front views (hand cover gate 7 percent). One cloth colour (the dye covers white)."""
    def build(e, fat):
        g = orc.Geo()

        def hem(a):  # only ever UP from the old edge (tongues), the front stays lifted
            tongue = 0.045 * max(0.0, math.sin(5 * a + 1.1)) + 0.025 * max(0.0, math.sin(9 * a + 0.3))
            base = BELL_HEM_Y[side] - BELL_HEM_BACK * smooth(front_d(a) / math.pi)
            return base + min(tongue, max(0.0, -0.475 - base))  # the forearm window of the coverage gate (down to -0.45) stays covered

        def flare(a, t):
            inward = math.cos(a) * (1.0 if side == "Left" else -1.0)  # towards the body
            width = (0.72 + 0.18 * math.sin(3 * a + 1.0) + 0.10 * math.sin(5 * a + 0.2)) * (1.0 - 0.45 * smooth((inward - 0.2) / 0.8))  # cross-section varies, narrower towards the hip
            ridge = (0.5 + 0.5 * math.sin(6 * a + 0.8 + 1.4 * t)) ** 1.3
            return BELL_FLARE * width * (1 - t) ** 1.8 + 0.060 * (1 - t) ** 1.2 * ridge  # ridges only add

        w = Wrap(e, hem, 0.33, gap=0.03, th=0.028, segs=30, hang=True, ts=BELL_TS, flare=flare)
        for i in range(len(w.angles)):
            w.rad[i][-1] = 0.006 - w.gap  # closed over the elbow
            w.rad[i][-2] += 0.02
        w.add(g, CHARCOAL)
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
    g.add(verts, faces, SOOT)
    return g


# --------------------------------------------------------------------------- head
HOOD_Y0, HOOD_APEX, HOOD_SKULL = -0.62, 1.22, 0.42  # hem, top of the unslumped cowl, where the dome begins (head frame)
# radius of the cowl above the skull relative to its base: a gentle taper to a rounded top (no point, no flat plate)
HOOD_PROFILE = [(0.42, 1.0), (0.62, 0.92), (0.80, 0.83), (0.98, 0.70), (1.10, 0.54), (1.18, 0.40), (1.22, 0.34)]
HOOD_SLUMP_Z, HOOD_SLUMP_Y = 0.55, 0.17  # the top of the cowl slumps backwards and down (studs at the apex)
HOOD_N_LOW, HOOD_N_UP = 3, 5  # rows below / above the top edge of the face opening
HOOD_OPEN_D = 0.5 * math.pi  # the face opening reaches 90 degrees to each side of the front (cell centres within)
HOOD_CIRCLET_Y = 0.40
HOOD_EDGE = []  # outer vertices along the top edge of the face opening (filled by cowl_hood, head frame studs)


def hood_open_top(d):
    """Height of the top edge of the face opening at angular distance d from the front: a smooth round arch."""
    return 0.46 - 0.62 * smooth((d - 0.1) / 1.5)


def spike(g, c, out, up, mat, base=0.04, height=0.2):
    """Small four-sided bone spike (6 triangles) standing on c, leaning a little outwards."""
    c, out, up = Vector(c), Vector(out), Vector(up)
    tan = up.cross(out).normalized()
    ring = [c + tan * base + out * base, c - tan * base + out * base, c - tan * base - out * base,
            c + tan * base - out * base]
    solid(g, ring + [c + up * height + out * 0.03], [[0, 1, 2, 3], [0, 4, 1], [1, 4, 2], [2, 4, 3], [3, 4, 0]], mat)


def hood_slump(v):
    """Shear of the soft crown: above the skull the cowl leans back and sags (apex HOOD_SLUMP_Z behind, _Y lower)."""
    s = min(max((v.y - HOOD_SKULL) / (HOOD_APEX - HOOD_SKULL), 0.0), 1.0)
    return Vector((v.x, v.y - HOOD_SLUMP_Y * s * s, v.z + HOOD_SLUMP_Z * s ** 1.7))


def cowl_hood(e, fat):
    """Hood up: a soft draped cowl. It hangs from the neck over the skull with generous cloth at the back of the neck,
    tapers slightly into a rounded crown that slumps backwards and folds over itself (fold ridges, a crease across
    the back), and has no battlements, no flat plate and no point. The face is open under a smooth round arch (the
    cut follows the arch node by node, no stair steps) with a wine-red lining; a thin dark iron circlet with three
    small bone spikes rides over the brow."""
    g = orc.Geo()

    def hem(a):
        return HOOD_Y0 - 0.20 * gauss(dist_to(a, BACK), 0.9) + 0.015 * math.sin(6 * a)

    nv = HOOD_N_LOW + HOOD_N_UP
    w = Wrap(e, hem, HOOD_APEX, gap=0.072, th=0.034, segs=30, ts=[j / nv for j in range(nv + 1)])
    da = TAU / w.nu
    for i, a in enumerate(w.angles):
        d = front_d(a)
        yo, h = hood_open_top(d), hem(a)
        ys = [h + (yo - h) * k / HOOD_N_LOW for k in range(HOOD_N_LOW + 1)]
        ys += [yo + (HOOD_APEX - yo) * k / HOOD_N_UP for k in range(1, HOOD_N_UP + 1)]
        base = max(e.radius(y, a, 0.1, da) for y in (0.2, 0.3, 0.42))
        back = smooth((d - 1.5) / 0.8)  # 0 at the sides, 1 behind the head
        ridge = 0.5 + 0.5 * math.sin(7.0 * math.remainder(a - BACK, TAU) + 0.8)
        rad = []
        for y in ys:
            if y <= HOOD_SKULL:
                t = (y - h) / (HOOD_SKULL - h)
                r = max(e.radius(y, a, 0.15, da, -0.5), 0.40) + 0.10 * (1 - t) ** 2.0 + 0.12 * back * (1 - t) ** 1.5
            else:
                r = base * tab(HOOD_PROFILE, y)
            r += back * (0.05 * ridge * smooth((y + 0.3) / 0.7) + 0.10 * gauss(y - 0.80, 0.16))  # folds + the crease
            rad.append(r)
        for j in range(len(rad) - 1, 0, -1):  # loose cloth never tucks in: below the skull it stays as wide as above
            if ys[j] <= HOOD_SKULL:
                rad[j - 1] = max(rad[j - 1], min(rad[j], rad[j - 1] + 0.12))
        w.ys[i], w.rad[i] = ys, rad

    def is_open(i, j):
        centre = w.angles[i] + 0.5 * da
        return j < HOOD_N_LOW and front_d(centre) < HOOD_OPEN_D

    f0 = len(g.faces)
    w.add(g, CHARCOAL, cells=lambda i, j: not is_open(i, j))
    lining(g, f0, e, WINE)
    # rounded cap closing the top ring (a closed lens: low cone above, shallow below; the crown stays unpointed)
    top = HOOD_APEX
    r_top = [w.rad[i][-1] + w.gap + 0.5 * w.th for i in range(w.nu)]
    ring_hi = [e.point(top, a, r_top[i]) for i, a in enumerate(w.angles)]
    ring_lo = [e.point(top - 0.07, a, r_top[i]) for i, a in enumerate(w.angles)]
    nn = len(ring_hi)
    hub_hi, hub_lo = Vector((e.cx, top + 0.09, e.cz)), Vector((e.cx, top - 0.07, e.cz))
    verts = ring_hi + ring_lo + [hub_hi, hub_lo]
    faces = [[i, (i + 1) % nn, 2 * nn] for i in range(nn)] + [[nn + (i + 1) % nn, nn + i, 2 * nn + 1] for i in range(nn)]
    faces += [[i, nn + i, nn + (i + 1) % nn, (i + 1) % nn] for i in range(nn)]
    solid(g, verts, faces, CHARCOAL)

    def surface_r(i, y):
        ys, rad = w.ys[i], w.rad[i]
        for j in range(len(ys) - 1):
            if y <= ys[j + 1]:
                return rad[j] + (rad[j + 1] - rad[j]) * max(y - ys[j], 0.0) / (ys[j + 1] - ys[j])
        return rad[-1]

    ring = [e.point(HOOD_CIRCLET_Y, a, surface_r(i, HOOD_CIRCLET_Y) + w.gap + w.th + 0.012)
            for i, a in enumerate(w.angles)]
    cord(g, ring, 0.024, IRON, segs=3, closed=True, flat_axis=(0, 1, 0))
    for d in (-0.5, 0.0, 0.5):  # three small bone spikes on the front of the circlet
        k = w.col(FRONT + d)
        base = ring[k]
        out = Vector((base.x - e.cx, 0.0, base.z - e.cz)).normalized()
        spike(g, base, out, Vector((0, 1, 0)), BONE, height=0.22 if d == 0 else 0.16)
    g.verts = [hood_slump(v) for v in g.verts]
    HOOD_EDGE[:] = [hood_slump(w.point(i, HOOD_N_LOW, w.gap + w.th)) for i in range(w.nu)
                    if front_d(w.angles[i]) <= HOOD_OPEN_D + 1e-6]  # top edge of the face opening, front to sides
    HOOD_EDGE.sort(key=lambda v: math.atan2(v.z, v.x))
    return g


# Pointed wizard hat (Head host, option hat.wizard-pointed): a tall cone that bends back and sags at the tip over a
# wide soft irregular drooping brim. Original design (no film costume): grey felt, dark band, dented front.
HAT_BAND_Y, HAT_GAP, HAT_TH = 0.40, 0.04, 0.032  # band height (above the brows, 0.07 above the white brows), gap to the skull, felt thickness (studs)
HAT_H, HAT_BEND_Z, HAT_TIP_DROP = 1.9, 1.1, 0.5  # cone height above the band, lean back at the tip, sag of the tip (studs)
HAT_BRIM = 0.60  # brim width beyond the band at its widest (limited by the shoulders: see docs/CASTER-KIT.md)
HAT_NU = 24
HAT_BRIM_S = (1.0, 0.95, 0.70, 0.44, 0.22)  # brim rows, outer edge first (the first two form the rolled edge), as a share of the brim width
HAT_CONE_TS = (0.10, 0.24, 0.40, 0.56, 0.72, 0.87, 1.0)
HAT_ROLL = 0.05  # studs: the rim curls up into a small roll in front
HAT_ROLL_BOOST = 2.0  # the roll is up to 3 times as high at the sides and the back (slice 2f)
HAT_SIDE_WIDEN = 0.22  # brim 22 percent wider at the sides and the back (the front centre also changed by the new waves: about +32 mm wide, +8 mm higher; slice 2f)
HAT_DROOP_BOOST = 0.25  # side droop 25 percent stronger (slice 2f)
HAT_FOLD = 0.07  # studs: felt fold amplitude on the cone (slice 2f)
HAT_SHADE = 3.0  # shading normals of the hat follow folds and ripples this many times deeper


def lowwave(a, ph):
    """Smooth low-frequency wave in [-1, 1] of the angle (2 to 4 cycles round the hat; the 24 columns cannot show more)."""
    return 0.55 * math.sin(2 * a + ph) + 0.30 * math.sin(3 * a + 1.9 * ph) + 0.15 * math.sin(4 * a + 0.7 * ph)


def hat_fold(a, t):
    """Radial felt fold (studs, signed) of the cone at height share t: 3, 4 and 5 waves round the cone (2 as a small lean), drifting
    up the cone, growing from the band to the middle of the cone and fading to the tip."""
    w = (0.45 * math.cos(3 * a + 0.5 + 1.1 * t) + 0.32 * math.cos(4 * a + 2.2 - 0.8 * t) + 0.15 * math.cos(5 * a + 1.0 + 0.6 * t)
         + 0.20 * math.cos(2 * a + 0.9))
    return HAT_FOLD * w * smooth(t / 0.3) * (1.0 - smooth((t - 0.62) / 0.38))


def hat_wizard(e, fat):
    """Pointed felt hat (slices 2b and 2f): a tall cone that bends back and sags at the tip, with soft low-frequency felt folds
    and a dent in the front, over a wide irregular brim that droops strongly at the sides, is turned up a little in front and
    ends in a rolled edge that curls up more at the sides and the back. 24 columns, 12 rows (1,248 triangles). The whole hat has
    custom shading normals from a surface with deeper folds (one normal per vertex: the band and the brim join smoothly)."""
    g = orc.Geo()
    da = TAU / HAT_NU
    rows_out, rows_in, sh_out, sh_in = [], [], [], []  # per column: outer / inner points (geometry and shading surface), brim edge first, cone tip last
    for i in range(HAT_NU):
        a = i * da
        d = front_d(a)
        r0 = max(e.radius(y, a, 0.08, da) for y in (0.30, 0.38, 0.46)) + HAT_GAP + HAT_TH
        side = smooth((d - 0.5) / 1.0)  # 0 in front, 1 at the sides and the back (the new waves also change the front centre: +30 percent wide, +8 mm higher)
        wd = (HAT_BRIM * (1 + 0.20 * lowwave(a, 3.1)) * (1 - 0.40 * gauss(dist_to(a, BACK), 0.9)) * (1 - 0.25 * gauss(d, 0.7))
              * (1 + HAT_SIDE_WIDEN * side))
        # the front brim is turned up a little (the face stays visible when the head nods), the sides droop strongly, the back stays clear of the collar
        droop = (-0.16 * gauss(d, 0.5) + 0.46 * (1 + HAT_DROOP_BOOST * side) * smooth((d - 0.4) / 1.3)
                 + 0.12 * lowwave(a, 1.7) * smooth(d)) * (1 - 0.55 * gauss(dist_to(a, BACK), 0.8))

        def profile(k):  # k = 1: the geometry; k > 1: the shading surface with k times deeper ripples and folds
            prof = []  # (radius, height, shift x, shift z) of the outer surface
            for n_, s_ in enumerate(HAT_BRIM_S):
                ripple = (0.07 * math.sin(3 * a + 0.6) * s_ ** 2 + 0.04 * math.sin(4 * a + 1.1) * s_ ** 3) * k
                roll = HAT_ROLL * (1 + HAT_ROLL_BOOST * side) if n_ == 0 else 0.0  # curled-up rim: the first row sits above the second
                prof.append((r0 + wd * s_, HAT_BAND_Y + 0.02 - droop * s_ ** 1.7 + ripple + roll, 0.0, 0.0))
            prof.append((r0, HAT_BAND_Y + 0.02, 0.0, 0.0))
            for t in HAT_CONE_TS:
                y = HAT_BAND_Y + 0.02 + HAT_H * t - HAT_TIP_DROP * smooth((t - 0.45) / 0.55) ** 1.4
                rho = r0 * (1 - 0.93 * t) ** 1.1
                rho *= 1 - 0.22 * gauss(t - 0.58, 0.10) * gauss(d, 0.9)  # dent in the front of the cone
                rho += k * hat_fold(a, t)
                if y < 0.80:  # last: the felt never enters the head
                    rho = max(rho, e.radius(y, a, 0.08, da) + HAT_GAP + HAT_TH)
                prof.append((max(rho, 0.03), y, 0.10 * math.sin(2.2 * t), HAT_BEND_Z * t ** 1.9))
            return prof

        def rings(prof):
            outer, inner = [], []
            for n_, (rho, y, sx, sz) in enumerate(prof):
                lo, hi = prof[max(n_ - 1, 0)], prof[min(n_ + 1, len(prof) - 1)]
                tr, ty = hi[0] - lo[0], hi[1] - lo[1]
                n = math.hypot(tr, ty) or 1.0
                nr, ny = ty / n, -tr / n  # outer normal in the (radius, height) plane
                ri, yi = max(rho - HAT_TH * nr, 0.006), y - HAT_TH * ny
                outer.append(Vector((e.cx + sx + rho * math.cos(a), y, e.cz + sz + rho * math.sin(a))))
                inner.append(Vector((e.cx + sx + ri * math.cos(a), yi, e.cz + sz + ri * math.sin(a))))
            return outer, inner
        o, n_ = rings(profile(1.0))
        rows_out.append(o)
        rows_in.append(n_)
        o, n_ = rings(profile(HAT_SHADE))
        sh_out.append(o)
        sh_in.append(n_)
    nv = len(HAT_BRIM_S) + len(HAT_CONE_TS)
    band = len(HAT_BRIM_S)
    grid_shell(g, HAT_NU, nv, True, lambda i, j: rows_out[i][j], lambda i, j: rows_in[i][j], None,
               lambda i, j: SOOT if j == band else ASH)
    sgn = 1.0 if grid_normals(sh_out, True, 1.0)[0][band + 3].dot(Vector((rows_out[0][band + 3].x - e.cx, 0.0, rows_out[0][band + 3].z - e.cz))) > 0 else -1.0
    attach_normals(g, rows_out, rows_in, grid_normals(sh_out, True, sgn), [[-n for n in col] for col in grid_normals(sh_in, True, sgn)])
    return g


def hat_grid(g):
    """Vertex index of the outer ring points of a hat built by hat_wizard (the order grid_shell hands them out): [column][row]."""
    nv = len(HAT_BRIM_S) + len(HAT_CONE_TS)
    index = {}

    def vid(side, i, j):
        index.setdefault((side, i % HAT_NU, j), len(index))
    for i, j in sorted((i, j) for i in range(HAT_NU) for j in range(nv)):
        ring = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
        for p in ring:
            vid(0, *p)
        for p in reversed(ring):
            vid(1, *p)
    return [[index[(0, i, j)] for j in range(nv + 1)] for i in range(HAT_NU)]


HAT_FOLD_ROWS = (7, 8, 9)  # cone rows at 24, 40 and 56 percent of the cone height
HAT_SHADE_ROW = 8
HAT_LIMITS = {"foldM": 0.009, "rollM": 0.012, "shadeDeg": 20.0}  # minima; the 2e hat measured 0.0037 m, 0.0024 m and 0 degrees (flat), the 2f hat 0.0132 m, 0.0196 m and 32.4 degrees


def hat_metrics(g):
    """Measured on the hat shell (host frame, metres): the felt fold depth of the cone rows (half the peak-to-peak radius about the ring's own
    centre without the harmonics 0 to 2, so lean, dent and ellipse do not count), the brim roll rise (rim row above the next row, sides and
    back) and the RMS angle between the shading normals of adjacent columns at the middle of the cone (0 without custom normals)."""
    grid = hat_grid(g)
    S = 0.28
    folds = []
    for j in HAT_FOLD_ROWS:
        pts = [g.verts[grid[i][j]] for i in range(HAT_NU)]
        cx, cz = sum(p.x for p in pts) / HAT_NU, sum(p.z for p in pts) / HAT_NU
        rr = [math.hypot(p.x - cx, p.z - cz) for p in pts]
        res = list(rr)
        for k in range(0, 3):
            ck = sum(r * math.cos(2 * math.pi * k * i / HAT_NU) for i, r in enumerate(rr)) * (1 if k == 0 else 2) / HAT_NU
            sk = sum(r * math.sin(2 * math.pi * k * i / HAT_NU) for i, r in enumerate(rr)) * (0 if k == 0 else 2) / HAT_NU
            res = [x - ck * math.cos(2 * math.pi * k * i / HAT_NU) - sk * math.sin(2 * math.pi * k * i / HAT_NU) for i, x in enumerate(res)]
        folds.append((max(res) - min(res)) / 2 * S)
    rise = min((g.verts[grid[i][0]].y - g.verts[grid[i][1]].y) * S for i in range(HAT_NU) if front_d(i * TAU / HAT_NU) > 0.8)
    vn = getattr(g, "vnormals", {})
    ang = []
    for i in range(HAT_NU):
        a, b = vn.get(grid[i][HAT_SHADE_ROW]), vn.get(grid[(i + 1) % HAT_NU][HAT_SHADE_ROW])
        ang.append(math.degrees(a[1].angle(b[1])) if a and b else 0.0)
    return {"foldM": round(min(folds), 4), "rollM": round(rise, 4), "shadeDeg": round(math.sqrt(sum(x * x for x in ang) / len(ang)), 2)}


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
BEARD_ARC, BEARD_GAP = 1.15, 0.005


def front_d(a):
    return abs(math.remainder(a - FRONT, TAU))


BEARD_BOTTOM = [(0.0, -2.4), (0.07, -2.3), (0.18, -1.92), (0.3, -1.55), (0.4, -1.22), (0.5, -0.97), (0.62, -0.74),
                (0.78, -0.56), (0.95, -0.44), (1.15, -0.34)]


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

    for dd, y1, wd, mat in ((0.0, -2.35, 0.055, HWHITE), (0.13, -1.85, 0.048, HSILVER), (-0.13, -1.9, 0.048, HSILVER),
                            (0.27, -1.4, 0.045, HWHITE), (-0.27, -1.34, 0.045, HWHITE)):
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
        pts = [Vector((x * s, y, skin_z(e, x * s, y) - 0.014))
               for x, y in ((0.03, 0.166), (0.11, 0.19), (0.19, 0.218), (0.27, 0.222), (0.325, 0.22), (0.385, 0.216))]
        cord(g, pts, [0.044, 0.052, 0.054, 0.05, 0.04, 0.01], HWHITE, segs=3, flat=0.6, flat_axis=(0, 0, 1))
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
            col = [lo + (0.34 - lo) * t for t in ts]
            ys.append(col)
            rad.append([max(e.radius(y, a, 0.06, 0.15), 0.28) for y in col])
        grid_shell(g, cols, len(ts) - 1, False, lambda i, j: e.point(ys[i][j], angs[i], rad[i][j] + 0.057),
                   lambda i, j: e.point(ys[i][j], angs[i], rad[i][j] + 0.012), None,
                   lambda i, j: HSILVER if i == 1 else HWHITE)
    return g


# --------------------------------------------------------------------------- belt, pouch, tome
def belt_ring(e, y, gap, n=20):
    return [e.point(y, a, e.radius(y, a, 0.08, TAU / n) + gap) for a in (TAU * i / n for i in range(n))]


BELT_Y, BELT_GAP = 0.06, 0.12


def belt_sash(e, fat):
    g = orc.Geo()
    ring = belt_ring(e, BELT_Y, BELT_GAP)
    hbd.strap(g, ring, e, 0.085, 0.045, SOOT)
    c = e.point(BELT_Y, FRONT, e.radius(BELT_Y, FRONT, 0.08, 0.1) + BELT_GAP + 0.06)
    orc.ellipsoid(g, c, (0.16, 0.14, 0.04), IRON, u=10, v=5, e=2.6)
    diamond(g, c + Vector((0, 0, -0.04)), Vector((0.07, 0, 0)), Vector((0, 0.09, 0)), Vector((0, 0, 0.02)), GLOW)
    for dx, l in ((-0.09, 0.78), (0.10, 0.62)):  # two sash tails with gold tips
        base = c + Vector((dx, -0.1, -0.03))
        cord(g, [base, base + Vector((dx * 0.4, -l * 0.5, -0.07)), base + Vector((dx * 0.6, -l, -0.04))],
             [0.06, 0.06, 0.05], WINE, segs=4, flat=0.35, flat_axis=(0, 0, 1))
        end = base + Vector((dx * 0.6, -l - 0.025, -0.04))
        diamond(g, end, Vector((0.055, 0, 0)), Vector((0, 0.07, 0)), Vector((0, 0, 0.03)), BONE)
    return g


# --------------------------------------------------------------------------- piece table
def pieces_table():
    t = {
        "Robe_Torso": (robe_torso, "UpperTorso"),
        "Cloak": (cloak, "UpperTorso"),
        "Robe_Skirt": (robe_skirt, "LowerTorso"),
        "Belt_Sash": (belt_sash, "LowerTorso"),
        "Cowl_Hood": (cowl_hood, "Head"),
        "Hat_Wizard": (hat_wizard, "Head"),
        "Robe_Plain_Torso": (plain_torso, "UpperTorso"),
        "Robe_Plain_Skirt": (plain_skirt, "LowerTorso"),
        "Beard_Long": (beard_long, "Head"),
        "Moustache": (moustache, "Head"),
        "Brows_White": (brows_white, "Head"),
        "Hair_Sides": (hair_sides, "Head"),
    }
    for side in ("Left", "Right"):
        t[f"Sleeve_Upper_{side}"] = (sleeve_upper(side), f"{side}UpperArm")
        t[f"Sleeve_Over_{side}"] = (sleeve_over(side), f"{side}UpperArm")
        t[f"Sleeve_Drape_{side}"] = (sleeve_drape(side), f"{side}LowerArm")
        t[f"Sleeve_Bell_{side}"] = (sleeve_bell(side), f"{side}LowerArm")
        t[f"Under_Plain_{side}"] = (under_plain, f"{side}LowerLeg")
        t[f"Robe_Under_Upper_{side}"] = (under_upper, f"{side}UpperLeg")
        t[f"Robe_Under_Lower_{side}"] = (under_lower, f"{side}LowerLeg")
        t[f"Slipper_{side}"] = (slipper, f"{side}Foot")
    return t


def make_pieces(items):
    envs = hbd.envelopes(items)
    _ENV.update({"UpperTorso": envs["UpperTorso", False], "LowerTorso": envs["LowerTorso", False]})
    _PLAIN.clear()
    out = {}
    for name, (fn, host) in pieces_table().items():
        g = fn(envs[host, False], False)
        size, centre = hb.recentre(g)
        out[PREFIX + name] = {"geo": g, "size": size, "centre": centre, "host": host, "fit": None}
    return out


# One-mesh combinations for the caster manifest (a beard option is one mesh): the same geometry as the listed pieces,
# merged in the host frame. Not a kit piece (not in the 21 FBX of the kit, not in the mesh hash, not in the mage
# triangle budget): it is exported next to them in casters/ and listed in the casters spec only.
COMPOSITES = {PREFIX + "Beard_LongMoustache": ("Beard_Long", "Moustache")}


def composite_objects(items, objs):
    """Objects of the composites (own collection, not in the kit .blend): for exports and recipe renders."""
    col = bpy.data.collections.new("Eldoria | Menschen Magier composites")
    bpy.context.scene.collection.children.link(col)
    for name in COMPOSITES:
        if name not in objs:
            objs[name] = bpy.data.objects.new(name, orc.make_mesh(name, items[name]["geo"]))
            col.objects.link(objs[name])
    return col


def make_composites(pieces):
    out = {}
    for name, parts in COMPOSITES.items():
        g = orc.Geo()
        hosts = {pieces[PREFIX + p]["host"] for p in parts}
        assert len(hosts) == 1, f"{name}: parts on different hosts"
        for p in parts:
            src = pieces[PREFIX + p]
            base, f0 = len(g.verts), len(g.faces)
            g.verts += [v + src["centre"] for v in src["geo"].verts]
            g.faces += [[base + i for i in f] for f in src["geo"].faces]
            g.mats += src["geo"].mats
            g.islands += [(a + f0, b + f0) for a, b in src["geo"].islands]
        size, centre = hb.recentre(g)
        out[name] = {"geo": g, "size": size, "centre": centre, "host": hosts.pop(), "fit": None,
                     "mergedFrom": [PREFIX + p for p in parts]}
    return out


SHOWCASE = {"body": "tall", "head": "plain", "tone": "aged"}
ALL_PIECES = [PREFIX + n for n in pieces_table()]  # every mesh of the kit (objects are built for all of them)

# The wearable loadouts of the caster manifest (top x outer x hat x belt). The assembled gates run once per VALID
# loadout and body type: never with every piece at once (two hats or two robes worn together prove nothing).
OVERS = ("Sleeve_Over_Left", "Sleeve_Over_Right")
UNDER = ("Robe_Under_Upper_Left", "Robe_Under_Upper_Right", "Robe_Under_Lower_Left", "Robe_Under_Lower_Right")
LOADOUT_ALWAYS = ("Brows_White", "Hair_Sides", "Beard_Long", "Moustache", "Sleeve_Upper_Left", "Sleeve_Upper_Right") \
    + UNDER + ("Slipper_Left", "Slipper_Right")  # hair and beard are worn in every loadout: the worst case for clearance
TOP_OPTIONS = {"robe-long": ("Robe_Torso", "Robe_Skirt", "Sleeve_Drape_Left", "Sleeve_Drape_Right"),
               "simple-long": ("Robe_Plain_Torso", "Robe_Plain_Skirt", "Under_Plain_Left", "Under_Plain_Right",
                               "Sleeve_Bell_Left", "Sleeve_Bell_Right")}
OUTER_OPTIONS = {"cloak-ragged": ("Cloak",) + OVERS, "over-sleeves": OVERS, "none": ()}
OUTER_TOPS = {"cloak-ragged": ("robe-long",), "over-sleeves": ("robe-long",)}  # manifest outer.<x>.tops
HAT_OPTIONS = {"cowl": ("Cowl_Hood",), "wizard-pointed": ("Hat_Wizard",), "none": ()}
BELT_OPTIONS = {"sash": ("Belt_Sash",), "none": ()}
ARCHMAGE = "top=robe-long outer=cloak-ragged hat=cowl belt=sash"


def valid_loadouts():
    """label -> worn mesh names, in manifest option order."""
    out = {}
    for top, worn_top in TOP_OPTIONS.items():
        for outer, worn_outer in OUTER_OPTIONS.items():
            if top not in OUTER_TOPS.get(outer, (top,)):
                continue
            for hat, worn_hat in HAT_OPTIONS.items():
                for belt, worn_belt in BELT_OPTIONS.items():
                    names = LOADOUT_ALWAYS + worn_top + worn_outer + worn_hat + worn_belt
                    out[f"top={top} outer={outer} hat={hat} belt={belt}"] = [PREFIX + n for n in names]
    return out


PIECE_NAMES = list(valid_loadouts()[ARCHMAGE])  # worn by default (showcase, spec sample); the gates swap it per loadout


def showcase_names():
    base = ["Human_" + p for p in orc.PARTS if p != "Head"]
    return base + [hb.head_name(SHOWCASE["head"])] + ALL_PIECES


# --------------------------------------------------------------------------- QA
BARE = {hb.SKIN, hb.LINEN, hb.NAIL}
SHIN_GAP = {}  # (area) -> reason it is allowed to show skin; none today


DEBUG = []
WINDOW = {}  # (body, repr(pose)) -> number of top-down rays inside the shoulder-top window (the size behind the bare count)
# Top-down shoulder window (studs, Y up): the skin of the UpperTorso and both UpperArms within CAP_STUDS (measured along
# the part's own Y axis) of the top of that part, i.e. the shoulder tops and the neck base, probed on a grid of
# STEP_STUDS from above. The neck column (lowest NECK_BAND studs of the bare head, plus NECK_MARGIN) is excluded; the
# head covers it from above anyway, so a bare head (hat none) does not fail. UpperTorso and UpperArm skin count together.
CAP_STUDS, STEP_STUDS, NECK_BAND, NECK_MARGIN = 0.6, 0.02, 0.5, 0.05
SHOULDER_HOSTS = ("UpperTorso", "LeftUpperArm", "RightUpperArm")


def shoulder_top_sample(items, pose, placed, cf, solids):
    """Rays from above over the shoulder tops: returns (bare count, window size). A ray counts when the window skin
    is what a viewer from above sees first (no cloth or other body part over it)."""
    wverts, wfaces, fcap, neck = [], [], [], []
    for name, m, verts, _s in placed:
        host = items[name]["host"]
        if name.startswith(PREFIX):
            continue
        if host == "Head":
            low = min((m @ v).y for v in verts)
            neck += [m @ v for v in verts if (m @ v).y <= low + NECK_BAND]
        if host not in SHOULDER_HOSTS:
            continue
        top = max(v.y for v in verts)
        geo = items[name]["geo"]
        base = len(wverts)
        wverts += [m @ v for v in verts]
        inv = m.inverted()
        for k, f in enumerate(geo.faces):
            if geo.mats[k] in BARE:
                wfaces.append([base + i for i in f])
                fcap.append((inv, top - CAP_STUDS))
    tree = BVHTree.FromPolygons(wverts, wfaces)
    cx = sum(v.x for v in neck) / len(neck)
    cz = sum(v.z for v in neck) / len(neck)
    radius = max(math.hypot(v.x - cx, v.z - cz) for v in neck) + NECK_MARGIN
    xs, zs = [v.x for v in wverts], [v.z for v in wverts]
    y_top = max(v.y for v in wverts) + 3.0
    down = Vector((0.0, -1.0, 0.0))
    bare = window = 0
    nx = int((max(xs) - min(xs)) / STEP_STUDS) + 1
    nz = int((max(zs) - min(zs)) / STEP_STUDS) + 1
    for i in range(nx):
        for j in range(nz):
            x, z = min(xs) + i * STEP_STUDS, min(zs) + j * STEP_STUDS
            if math.hypot(x - cx, z - cz) < radius:
                continue
            origin = Vector((x, y_top, z))
            loc, _n, face, wdist = tree.ray_cast(origin, down, 9.0)
            if loc is None or (fcap[face][0] @ loc).y < fcap[face][1]:
                continue
            window += 1
            best = None
            for host, solid, is_bare, cloth in solids:
                hit, _n2, f2, dist = solid.ray_cast(origin, down, 9.0)
                if hit is not None and (best is None or dist < best[0]):
                    best = (dist, is_bare[f2], host)
            if best and best[1] and best[2] in SHOULDER_HOSTS and abs(best[0] - wdist) < 0.02:
                bare += 1
                DEBUG.append(("shoulder-top", best[2], round(x, 2), round(z, 2), pose is not None))
    return bare, window


FRONT_STEP = 0.005  # m: spacing of the dense front rays
FRONT_WINDOW = (-0.28, 0.15)  # LowerTorso-frame studs: from below the pelvis (it ends near -0.28) up over the hips


def front_bare_rays(items, pose=None):
    """Rays from the front (Blender -y) at 5 mm spacing over the pelvis and the upper legs, x within 0.2 m: how many have bare
    skin of the LowerTorso or an UpperLeg as the FIRST hit (hands, forearms and the rest are not counted: they are bare by design)."""
    placed, cf = world_pieces(items, pose)
    scale = hb.BODY_TYPES[SHOWCASE["body"]]["LowerTorso"]
    tris, faces_bare, solids = [], [], []
    for name, m, verts, _s in placed:
        geo = items[name]["geo"]
        world = [orc.to_blender(m @ v) for v in verts]
        cloth = name.startswith(PREFIX)
        host = items[name]["host"]
        bare = [(not cloth) and mat in BARE and host in ("LowerTorso", "LeftUpperLeg", "RightUpperLeg") for mat in geo.mats]
        solids.append((BVHTree.FromPolygons(world, geo.faces), bare))
    z0 = orc.to_blender(cf["LowerTorso"] @ Vector((0.0, FRONT_WINDOW[0] * scale[1], 0.0))).z
    z1 = orc.to_blender(cf["LowerTorso"] @ Vector((0.0, FRONT_WINDOW[1] * scale[1], 0.0))).z
    down = Vector((0.0, 1.0, 0.0))
    n = 0
    for iz in range(int((z1 - z0) / FRONT_STEP) + 1):
        for ix in range(int(0.4 / FRONT_STEP) + 1):
            o = Vector((-0.2 + ix * FRONT_STEP, -3.0, z0 + iz * FRONT_STEP))
            best = None
            for tree, bare in solids:
                loc, _nrm, face, dist = tree.ray_cast(o, down, 8.0)
                if loc is not None and (best is None or dist < best[0]):
                    best = (dist, bare[face])
            if best and best[1]:
                n += 1
    return n


OPEN_STEP = 0.005  # m: ray pitch of the opening probe


def opening_rays(items):
    """Rays from the front (Blender -y, standing, pitch 0, OPEN_STEP m pitch) over the opened area of the simple skirt, from the bottom of Under_Plain (under it only the feet show) up to the top edge (linear between the edge nodes), inset 4 mm at the sides and 3 mm under the edge. Allowed first hits: Under_Plain_* and the
    skirt's inner back (y > 0). Anything else (the under-robe, a body part, a belt) or a miss is counted as forbidden."""
    placed, _cf = world_pieces(items, None)
    trees, names, worlds, skirt = [], [], [], None
    for name, m, verts, _s in placed:
        world = [orc.to_blender(m @ v) for v in verts]
        worlds.append(world)
        trees.append(BVHTree.FromPolygons(world, items[name]["geo"].faces))
        names.append(name[len(PREFIX):] if name.startswith(PREFIX) else name)
        if name == PREFIX + "Robe_Plain_Skirt":
            skirt = world
    edge = [skirt[k] for k in PLAIN_SEAM["skirt"]["edge"]]
    xs = [v.x for v in edge]
    x0, x1 = min(xs) + 0.004, max(xs) - 0.004
    order = sorted(edge, key=lambda v: v.x)
    z_lo = max(min(v.z for v in skirt), min(min(v.z for v in w) for n, w in zip(names, worlds) if n.startswith("Under_Plain")))  # under the Under_Plain bottom only the feet show, by design
    out = {"pitchM": OPEN_STEP, "underPlain": 0, "skirtInner": 0, "forbidden": 0, "miss": 0, "forbiddenPieces": []}
    ix = 0
    while x0 + ix * OPEN_STEP <= x1:
        x = x0 + ix * OPEN_STEP
        ix += 1
        for a, b in zip(order, order[1:]):
            if a.x <= x <= b.x:
                z_top = (a.z + (b.z - a.z) * (x - a.x) / max(b.x - a.x, 1e-9)) - 0.003
                break
        else:
            continue
        iz = 0
        while z_lo + iz * OPEN_STEP <= z_top:
            o = Vector((x, -3.0, z_lo + iz * OPEN_STEP))
            iz += 1
            best = None
            for tree, nm in zip(trees, names):
                loc, _n, _f, dist = tree.ray_cast(o, Vector((0.0, 1.0, 0.0)), 8.0)
                if loc is not None and (best is None or dist < best[0]):
                    best = (dist, nm, loc)
            if best is None:
                out["miss"] += 1
            elif best[1].startswith("Under_Plain"):
                out["underPlain"] += 1
            elif best[1] == "Robe_Plain_Skirt" and best[2].y > 0.0:
                out["skirtInner"] += 1
            else:
                out["forbidden"] += 1
                if best[1] not in out["forbiddenPieces"]:
                    out["forbiddenPieces"].append(best[1])
    return out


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

    out["shoulder-top"], WINDOW[(body, repr(pose))] = shoulder_top_sample(items, pose, placed, cf, solids)
    count("torso", "UpperTorso", -0.7, 0.7)
    count("hips", "LowerTorso", -0.1, 0.15)
    for side in ("Left", "Right"):
        count("upper-arm", side + "UpperArm", -0.45, 0.45)
        count("forearm", side + "LowerArm", -0.45, 0.28)
        count("thigh", side + "UpperLeg", -0.6, 0.5)
        count("shin", side + "LowerLeg", -0.5, 0.55)
    return out


# every pose the coverage rays and the clearance checks use (label -> Motor6D Transform dict or None)
# the rig's straight-down pose presses the forearm into the thigh tube (1 vertex); the relaxed rest has the arms 14 degrees off
RELAX_POSE = {"LeftShoulder": (0, 0, -14), "RightShoulder": (0, 0, 14)}
POSES = {"standing": None, "relaxed": RELAX_POSE, "bent": orc.BENT_POSE, "carry": CARRY_POSE, "hold": HOLD_POSE, "cast": CAST_POSE}
COVERAGE_LIMIT = {label: 0 for label in POSES}
BODYWEAR = ("Robe_Torso", "Sleeve_Upper_Left", "Sleeve_Upper_Right", "Sleeve_Drape_Left",
            "Sleeve_Drape_Right", "Robe_Skirt", "Belt_Sash", "Cowl_Hood", "Robe_Plain_Torso", "Robe_Plain_Skirt",
            "Sleeve_Bell_Left", "Sleeve_Bell_Right", "Hat_Wizard") + OVERS
SLEEVES = ("Sleeve_Upper_Left", "Sleeve_Upper_Right", "Sleeve_Drape_Left", "Sleeve_Drape_Right") + OVERS
TORSO_WEAR = ("Robe_Torso", "Robe_Skirt", "Belt_Sash", "Robe_Plain_Torso", "Robe_Plain_Skirt")
# (piece, pose label, pose, pieces it must not penetrate); the beard is checked nodded and turned as well
CLEARANCE = (
    ("Cloak", "neutral", None, BODYWEAR),
    ("Cowl_Hood", "neutral", None, ("Cloak",)),
    ("Cloak", "carry", CARRY_POSE, SLEEVES),
    ("Cloak", "hold", HOLD_POSE, SLEEVES),
    ("Cloak", "cast", CAST_POSE, SLEEVES),
    ("Beard_Long", "neutral", None, BODYWEAR + ("Cloak",)),
    ("Beard_Long", "nod", NOD_POSE, BODYWEAR + ("Cloak",)),
    ("Beard_Long", "turn", TURN_POSE, BODYWEAR + ("Cloak",)),
    ("Hair_Sides", "neutral", None, ("Robe_Torso", "Robe_Plain_Torso", "Cloak", "Cowl_Hood", "Hat_Wizard")),
) + tuple(
    ("Hat_Wizard", label, pose, BODYWEAR + ("Cloak", "Hair_Sides", "Beard_Long", "Moustache"))
    for label, pose in (("neutral", None), ("nod", NOD_POSE), ("turn", TURN_POSE))
) + tuple(
    (f"{sleeve}_{side}", label, pose, UNDER + TORSO_WEAR + (() if label == "bent" else ("Cloak",)))
    for sleeve in ("Sleeve_Drape", "Sleeve_Bell")
    for side in ("Left", "Right") for label, pose in POSES.items() if label != "standing"
)
# Two-way contact proof (vertex inside the other shell in BOTH directions plus triangle-triangle BVH overlap; the BVH
# alone misses full containment, the vertex test alone misses crossing faces): (piece, others, [(pose label, pose)])
ALL_POSES = list(POSES.items())
HEAD_POSES = [("neutral", None), ("nod", NOD_POSE), ("turn", TURN_POSE)]
CONTACT = tuple(
    (f"Sleeve_Over_{side}", ("Cloak", "Cowl_Hood", "Hair_Sides", "Beard_Long", "Robe_Torso", f"Sleeve_Upper_{side}"),
     ALL_POSES) for side in ("Left", "Right")
) + (
    ("Cowl_Hood", ("Cloak",), HEAD_POSES),
    ("Hat_Wizard", ("Human_Head", "Cloak", "Hair_Sides", "Beard_Long", "Robe_Torso", "Robe_Plain_Torso", "Sleeve_Upper_Left",
                    "Sleeve_Upper_Right", "Sleeve_Over_Left", "Sleeve_Over_Right"), HEAD_POSES),
    # simple robe (slice 2b): skirt against the legs and the under-robe, the sash against the robe, the bell sleeve against the skirt
    ("Robe_Plain_Skirt", ("Robe_Under_Upper_Left", "Robe_Under_Upper_Right", "Robe_Under_Lower_Left", "Robe_Under_Lower_Right",
                          "Under_Plain_Left", "Under_Plain_Right", "Slipper_Left", "Slipper_Right", "Human_LeftUpperLeg",
                          "Human_RightUpperLeg", "Human_LeftLowerLeg", "Human_RightLowerLeg"), ALL_POSES),
    ("Belt_Sash", ("Robe_Plain_Skirt", "Robe_Plain_Torso"), [("standing", None)]),
) + tuple((f"Sleeve_Bell_{side}", ("Robe_Plain_Skirt", "Belt_Sash", "Robe_Plain_Torso"), ALL_POSES) for side in ("Left", "Right"))


def contact_gated(piece, label):
    """Poses whose contact numbers are only recorded: the bent pose bends the legs (skirt), and the bell sleeves are gated
    in the relaxed and carry poses (the arm-down standing pose presses the forearm into the thigh, hold and cast are
    recorded)."""
    if piece == "Robe_Plain_Skirt":
        return label != "bent"
    if piece.startswith("Sleeve_Bell"):
        return label in ("relaxed", "carry")
    return True

FACE_OVERLAP_LIMIT = 0
HAND_COVER_LIMIT = 0.07  # share of visible hand vertices cloth may hide (front, front-outer, outer views)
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


INSIDE_DIRS = tuple(Vector(d).normalized() for d in ((0.5773, 0.5831, 0.5714), (-0.4811, 0.6203, -0.6209),
                                                      (0.3197, -0.5321, 0.7829)))


def inside_vote(solid, p):
    """Point-in-shell by ray parity along three directions, majority vote (a single ray can graze a shared edge and
    flip the parity of a vertex that is nowhere near the shell)."""
    votes = 0
    for d in INSIDE_DIRS:
        for t in solid.trees:
            hits, origin = 0, Vector(p)
            for _ in range(64):
                loc, _n, _i, _d = t.ray_cast(origin, d)
                if loc is None:
                    break
                hits += 1
                origin = loc + d * 1e-5
            if hits % 2 == 1:
                votes += 1
                break
    return votes >= 2


def world_shell(items, name, verts):
    g = orc.Geo()
    src = items[name]["geo"]
    g.verts, g.faces, g.mats, g.islands = verts, src.faces, src.mats, src.islands
    return g


def contact(items, piece, others, pose):
    """Per other piece: vertices of the piece inside it, vertices of it inside the piece, and overlapping triangle
    pairs (BVHTree.overlap) in a pose of the assembled showcase character."""
    placed, _cf = hb.assemble(items, SHOWCASE["body"], swaps=[hb.head_name(SHOWCASE["head"])], addons=PIECE_NAMES,
                              pose=pose)
    world = {name[len(PREFIX):] if name.startswith(PREFIX) else name: (name, [m @ v for v in verts])
             for name, m, verts, _s in placed}  # the mage pieces by short name, the body parts by their Human_ name
    pname, pverts = world[piece]
    pgeo = world_shell(items, pname, pverts)
    psolid = orc.Solid(pgeo)
    ptree = BVHTree.FromPolygons(pverts, pgeo.faces)
    out = {}
    for o in others:
        oname, overts = world[o]
        ogeo = world_shell(items, oname, overts)
        osolid = orc.Solid(ogeo)
        out[o] = {"pieceInOther": sum(1 for v in pverts if inside_vote(osolid, v)),
                  "otherInPiece": sum(1 for v in overts if inside_vote(psolid, v)),
                  "faceOverlaps": len(ptree.overlap(BVHTree.FromPolygons(overts, ogeo.faces)))}
    return out


def world_pieces(items, pose):
    """Assembled showcase character in a pose: placed pieces and part frames."""
    return hb.assemble(items, SHOWCASE["body"], swaps=[hb.head_name(SHOWCASE["head"])], addons=PIECE_NAMES, pose=pose)


def seg_dist(p, a, b):
    ab = b - a
    t = min(max((p - a).dot(ab) / ab.dot(ab), 0.0), 1.0)
    return (p - (a + ab * t)).length


HEAD_SET = ("Human_Head", PREFIX + "Cowl_Hood", PREFIX + "Hat_Wizard", PREFIX + "Beard_Long", PREFIX + "Hair_Sides",
            PREFIX + "Moustache", PREFIX + "Brows_White")
HOLDERS = ("Human_RightHand", "Human_RightLowerArm", PREFIX + "Sleeve_Drape_Right", PREFIX + "Sleeve_Bell_Right")


def staff_metrics(items, pose):
    """Staff carried in the right hand (grip frame of the rig, archmage staff v1 measured in STAFF_*): foot height,
    tilt, wrist angle, the smallest gap between the staff (shaft + orb) and the head/hood/beard/hair, and to the rest
    of the character (metres, Blender axes, z up)."""
    placed, cf = world_pieces(items, pose)
    frame = staff_frame(items, cf, SHOWCASE["body"])
    axis = frame.to_3x3() @ Vector((0, 0, 1))
    grip = frame.translation
    foot, top = grip + axis * STAFF_FOOT, grip + axis * STAFF_TOP
    orb = grip + axis * STAFF_ORB_Z
    head_gap, body_gap = (9.0, ""), (9.0, "")
    for name, m, verts, _s in placed:
        if name in HOLDERS:
            continue
        pts = [orc.to_blender(m @ v) for v in verts]
        gap = min(min(seg_dist(p, foot, top) - STAFF_SHAFT_R, (p - orb).length - STAFF_ORB_R) for p in pts)
        if name in HEAD_SET:
            head_gap = min(head_gap, (gap, name))
        elif gap < body_gap[0]:
            body_gap = (gap, name)
    wrist = (pose or {}).get("RightWrist", (0, 0, 0))[0]
    return {"gripHeight": round(grip.z, 3), "footHeight": round(foot.z, 3), "topHeight": round(top.z, 3),
            "tiltFromVerticalDeg": round(math.degrees(math.acos(max(-1.0, min(1.0, axis.z)))), 1),
            "wristDeg": wrist, "headGap": round(head_gap[0], 3), "headNearest": head_gap[1],
            "bodyGap": round(body_gap[0], 3), "bodyNearest": body_gap[1]}


HAND_VIEWS = {"front": (0.0, 0.0, -1.0), "front-outer": (0.7071, 0.0, -0.7071), "outer": (1.0, 0.0, 0.0),
              "above-front": (0.0, 0.7071, -0.7071)}  # Roblox world axes, mirrored for the left hand


def hand_visibility(items, pose):
    """Share of the visible hand vertices (fingers, thumb, palm) that a ray from the front, the front-outer side, the
    outer side and above-front hits CLOTH first, per hand and view. Hand self-occlusion does not count."""
    placed, _cf = world_pieces(items, pose)
    cloth, hands = [], {}
    for name, m, verts, _s in placed:
        world = [m @ v for v in verts]
        if name.startswith(PREFIX):
            cloth.append(BVHTree.FromPolygons(world, items[name]["geo"].faces))
        elif name in ("Human_LeftHand", "Human_RightHand"):
            hands[name[6:-4]] = (world, BVHTree.FromPolygons(world, items[name]["geo"].faces))
    out = {}
    for side, (world, own) in hands.items():
        for view, d in HAND_VIEWS.items():
            d = Vector((d[0] * (1 if side == "Right" else -1), d[1], d[2]))
            seen = covered = 0
            for v in world:
                o = v + d * 3.0
                hit = own.ray_cast(o, -d, 6.0)
                if hit[0] is None or (o - hit[0]).length < 3.0 - 0.02:  # the hand itself hides this vertex
                    continue
                seen += 1
                if any((lambda h: h[0] is not None and h[3] < 3.0 - 0.02)(t.ray_cast(o, -d, 6.0)) for t in cloth):
                    covered += 1
            out[f"{side}:{view}"] = round(covered / seen, 3) if seen else None
    return out


FACE_VIEWS = {"front": (0.0, -1.0, 0.0), "left30": (-0.5, -0.866, 0.0), "right30": (0.5, -0.866, 0.0),
              "above15": (0.0, -0.966, 0.259)}  # direction from the face to the camera, Blender axes (front = -y)
FACE_MIN = {"front": 0.8, "left30": 0.75, "right30": 0.75, "above15": 0.65}
FACE_BLOCKERS = ("Cowl_Hood", "Hat_Wizard", "Cloak", "Hair_Sides", "Beard_Long")  # the white brows and moustache are the face's own


def face_visibility(items, pose, blockers_only=None):
    """Share of the front-facing face-skin faces of the plain head (eyes and cheek band: brow height down to 8.5 cm
    below it, |x| < 11 cm) that a ray from the camera reaches before hood, cloak, hair or beard, per view."""
    placed, _cf = world_pieces(items, pose)
    blockers, head = [], None
    for name, m, verts, _s in placed:
        world = [orc.to_blender(m @ v) for v in verts]
        if name.startswith(PREFIX) and name[len(PREFIX):] in (blockers_only or FACE_BLOCKERS):
            blockers.append(BVHTree.FromPolygons(world, items[name]["geo"].faces))
        elif name == "Human_Head":
            head = (world, items[name]["geo"])
    world, geo = head
    cents, brow = [], []
    for f, mat in zip(geo.faces, geo.mats):
        pts = [world[i] for i in f]
        c = sum(pts, Vector()) / len(pts)
        n = (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized()
        if mat == hb.HAIR and sum((geo.verts[i].y for i in f)) / len(f) + items["Human_Head"]["centre"].y >= 0.15:
            brow.append(c.z)
        cents.append((c, n, mat))
    bz = sum(brow) / len(brow)
    out = {}
    face = [(c, n) for c, n, mat in cents if bz - 0.085 <= c.z <= bz + 0.03 and abs(c.x) < 0.11]
    for view, d in FACE_VIEWS.items():
        d = Vector(d)
        seen = tot = 0
        for c, n in face:
            if abs(n.dot(d)) < 0.2 and n.dot(d) < 0.0:
                continue
            if n.dot(d) < 0.2:
                continue
            tot += 1
            o = c + d * 3.0
            if not any((lambda h: h[0] is not None and h[3] < 3.0 - 0.004)(t.ray_cast(o, -d, 6.0)) for t in blockers):
                seen += 1
        out[view] = round(seen / tot, 3) if tot else None
    return out


def hood_matrix(placed):
    return next(m for name, m, _v, _s in placed if name == PREFIX + "Cowl_Hood")


def silhouette(items):
    """Standing, neutral: metres of the assembled showcase character (the worn mage pieces + body, Blender axes). The
    hood, cloak and hat numbers are 0.0 when that piece is not worn."""
    placed, _cf = world_pieces(items, None)
    pts = {}
    for name, m, verts, _s in placed:
        pts[name] = [orc.to_blender(m @ v) for v in verts]
    sole = min(v.z for n, vs in pts.items() if n.startswith("Human_") for v in vs)
    hood = pts.get(PREFIX + "Cowl_Hood", [])
    hat = pts.get(PREFIX + "Hat_Wizard", [])
    top = max(v.z for v in (hood or hat or pts["Human_Head"]))

    def ext(vs, axis=0):
        return (max(v[axis] for v in vs) - min(v[axis] for v in vs)) if vs else 0.0
    crown = [v for v in hood if v.z >= top - 0.04]
    below = [v for v in hood if abs(v.z - (top - 0.10)) <= 0.03]
    shoulder = [v for n in ("Cloak", "Robe_Torso", "Robe_Plain_Torso", "Sleeve_Upper_Left", "Sleeve_Upper_Right",
                            "Sleeve_Over_Left", "Sleeve_Over_Right") for v in pts.get(PREFIX + n, []) if v.z >= 1.0]
    cloak = pts.get(PREFIX + "Cloak", [])
    xmax = max((v.x for v in cloak if v.z >= 1.0), default=0.0)
    bins = {}
    for v in cloak:
        if v.z >= 1.0 and v.x >= 0.12:
            k = int(v.x / 0.02)
            bins[k] = max(bins.get(k, -9.0), v.z)
    ks = sorted(bins)
    steps = [abs(bins[a] - bins[b]) for a, b in zip(ks, ks[1:]) if b == a + 1 and b * 0.02 <= xmax - 0.03]
    sw = ext(shoulder)
    # hood outline: largest height change between neighbouring 2 cm bins of x (no battlements, no ledge), the
    # outermost 3 cm of the dome excluded (its wall is vertical by construction)
    hb_ = {}
    for v in hood:
        k = int(math.floor(v.x / 0.02))
        hb_[k] = max(hb_.get(k, -9.0), v.z)
    hx = max((abs(v.x) for v in hood), default=0.0)
    hk = sorted(k for k in hb_ if abs((k + 0.5) * 0.02) <= hx - 0.03)
    rim = max((abs(hb_[a] - hb_[b]) for a, b in zip(hk, hk[1:]) if b == a + 1), default=0.0)
    # face opening top edge (world metres): steepest rise over run and largest height change between edge vertices
    slopes, jumps = [], []
    if hood:
        edge = [orc.to_blender(hood_matrix(placed) @ v) for v in HOOD_EDGE]
        for p0, p1 in zip(edge, edge[1:]):
            run = math.hypot(p1.x - p0.x, p1.y - p0.y)
            jumps.append(abs(p1.z - p0.z))
            slopes.append(abs(p1.z - p0.z) / max(run, 1e-6))
    skirt = pts.get(PREFIX + "Robe_Skirt") or pts.get(PREFIX + "Robe_Plain_Skirt", [])
    return {"hoodRimMaxStepM": round(rim, 3), "openingEdgeMaxSlope": round(max(slopes, default=0.0), 2),
            "openingEdgeMaxStepM": round(max(jumps, default=0.0), 3), "crownWidthTop4cmM": round(ext(crown), 3),
            "heightM": round(top - sole, 3),
            "crownTopDepthM": round(ext(crown, 1), 3), "hoodWidthAt10cmBelowTopM": round(ext(below), 3),
            "hoodWidthMaxM": round(ext(hood), 3), "shoulderBlockWidthM": round(sw, 3),
            "cloakHalfWidthM": round(xmax, 3), "cloakShoulderMaxStepM": round(max(steps, default=0.0), 3),
            "hatBrimWidthM": round(ext(hat), 3), "hatHeightM": round(max((v.z for v in hat), default=sole) - sole, 3),
            "skirtWidthM": round(ext(skirt), 3),
            "aspectHeightOverShoulder": round((top - sole) / sw, 2) if sw else 0.0}  # 0.0: no shoulder piece above 1.0 m (short body)


CROWN_TOP_MIN = 0.12  # m: width of the hood in its top 4 cm (a point would be a few cm)
HOOD_RIM_STEP_MAX = 0.05  # m per 2 cm along x on the hood outline: no battlement, no ledge
OPENING_SLOPE_MAX = 1.3  # rise over run along the top edge of the face opening: no stair steps (a riser is infinite)
CLOAK_STEP_MAX = 0.05  # m per 2 cm along x: the cloak's shoulder line has no ledge (slope below 68 degrees)


def hem_height(items, digits=4):
    """Lowest cloth vertex minus the lowest sole vertex (studs of the body frame, metres): must not be negative."""
    placed, _cf = world_pieces(items, None)
    sole = min(orc.to_blender(m @ v).z for name, m, verts, _s in placed if name.startswith("Human_") for v in verts)
    cloth = min(orc.to_blender(m @ v).z for name, m, verts, _s in placed if name.startswith(PREFIX) and "Slipper" not in name for v in verts)
    return round(cloth - sole, digits)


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


def body_gates(items, body, worn):
    """Every gate that needs the assembled character, for one of the male body types and ONE wearable loadout (worn =
    the mesh names of that loadout; PIECE_NAMES and SHOWCASE["body"] are set to them meanwhile). Gates whose piece is
    not worn are skipped, absent pieces drop out of the "others" lists. Returns the measured values and the gate errors."""
    was, was_worn = SHOWCASE["body"], list(PIECE_NAMES)
    SHOWCASE["body"] = body
    PIECE_NAMES[:] = worn
    has = {n[len(PREFIX):] for n in worn}
    try:
        r = {"errors": []}
        r["coverage"] = {label: coverage_sample(items, pose) for label, pose in POSES.items()}
        for pose, areas in r["coverage"].items():
            r["errors"] += [f"{n} bare rays at {a} ({pose})" for a, n in areas.items() if n > COVERAGE_LIMIT[pose]]
        r["frontBareRays"] = front_bare_rays(items)
        if r["frontBareRays"]:
            r["errors"].append(f"{r['frontBareRays']} bare pelvis or thigh rays from the front (5 mm grid)")
        r["clearance"] = {}
        for piece, label, pose, others in CLEARANCE:
            others = [o for o in others if o in has and o != piece]
            if piece not in has or not others:
                continue
            hits = clearance(items, piece, pose, others)
            r["clearance"][f"{piece}:{label}"] = hits
            r["errors"] += [f"{piece} ({label}) has {n} vertices inside {o}" for o, n in hits.items()
                            if n > CLEARANCE_LIMIT]
        r["contact"] = {}
        for piece, others, poses in CONTACT:
            others = [o for o in others if o in has or o.startswith("Human_")]
            if piece not in has or not others:
                continue
            for label, pose in poses:
                for o, c in contact(items, piece, others, pose).items():
                    r["contact"][f"{piece}|{o}:{label}"] = c
                    if contact_gated(piece, label):
                        r["errors"] += [f"{piece} vs {o} ({label}): {k} = {n}" for k, n in c.items()
                                        if n > (FACE_OVERLAP_LIMIT if k == "faceOverlaps" else CLEARANCE_LIMIT)]
        r["staff"] = {label: staff_metrics(items, pose) for label, pose in STAFF_POSES.items()}
        for label, m in r["staff"].items():
            if m["footHeight"] < 0:
                r["errors"].append(f"staff foot below ground in {label} ({m['footHeight']} m)")
            if m["headGap"] < STAFF_HEAD_MIN:
                r["errors"].append(f"staff within {m['headGap']} m of {m['headNearest']} in {label}")
            if abs(m["wristDeg"]) > 30:
                r["errors"].append(f"wrist {m['wristDeg']} degrees in {label}")
        r["handCloth"] = {label: hand_visibility(items, pose) for label, pose in STAFF_POSES.items()}
        for label, views in r["handCloth"].items():
            r["errors"] += [f"{k} hand covered by cloth {v:.0%} in {label}" for k, v in views.items()
                            if v is not None and v > HAND_COVER_LIMIT and k.split(":")[1] in ("front", "front-outer")]
        r["faceVisible"] = {label: face_visibility(items, pose) for label, pose in (("neutral", None), ("nod", NOD_POSE),
                                                                                    ("turn", TURN_POSE))}
        for label, views in r["faceVisible"].items():
            r["errors"] += [f"face visible {v:.0%} from {k} ({label}) < {FACE_MIN[k]:.0%}" for k, v in views.items()
                            if v is not None and v < FACE_MIN[k]]
        if "Hat_Wizard" in has:  # the hat alone in front of the head (slice 2f: recorded, the gate above counts every worn piece)
            r["faceVisibleHat"] = {label: face_visibility(items, pose, ("Hat_Wizard",)) for label, pose in (("neutral", None), ("nod", NOD_POSE), ("turn", TURN_POSE))}
        r["silhouette"] = silhouette(items)
        sil = r["silhouette"]
        # the crown-width gate forbids a point: it applies to the COWL only (a pointed hat is a point by design, its
        # own gates are the clearance, contact and face-visibility checks and the brim limit in the generator notes)
        if "Cowl_Hood" in has:
            if sil["crownWidthTop4cmM"] < CROWN_TOP_MIN:
                r["errors"].append(f"hood crown only {sil['crownWidthTop4cmM']} m wide in its top 4 cm (a point)")
            if sil["hoodRimMaxStepM"] > HOOD_RIM_STEP_MAX:
                r["errors"].append(f"hood outline step {sil['hoodRimMaxStepM']} m per 2 cm")
            if sil["openingEdgeMaxSlope"] > OPENING_SLOPE_MAX:
                r["errors"].append(f"face opening edge slope {sil['openingEdgeMaxSlope']} (stair step)")
        if "Cloak" in has and sil["cloakShoulderMaxStepM"] > CLOAK_STEP_MAX:
            r["errors"].append(f"cloak shoulder ledge {sil['cloakShoulderMaxStepM']} m per 2 cm")
        if "Hat_Wizard" in has and sil["hatBrimWidthM"] > HAT_BRIM_WIDTH_MAX:
            r["errors"].append(f"hat brim {sil['hatBrimWidthM']} m wide (limit {HAT_BRIM_WIDTH_MAX})")
        if "Robe_Plain_Skirt" in has:
            r["flow"] = flow_metrics(items)
            fl = r["flow"]
            if fl["seamStepM"] > FLOW_LIMITS["seamStepM"]:
                r["errors"].append(f"waist seam step {fl['seamStepM'] * 1000:.2f} mm > {FLOW_LIMITS['seamStepM'] * 1000:.0f} mm")
            # seamTangentDeg and the fold COUNT are recorded only: they do not discriminate (2a robe about 8 degrees, 2b about 20; the leg shape gives every robe about 6 folds)
            if fl["seamNormalDeg"] > FLOW_LIMITS["seamNormalDeg"]:
                r["errors"].append(f"waist seam normal angle {fl['seamNormalDeg']} degrees > {FLOW_LIMITS['seamNormalDeg']}")
            for band in ("upper", "mid", "lower"):
                depth = FLOW_LIMITS[band]
                b = fl["bands"][band]
                if b["depthM"] < depth:
                    r["errors"].append(f"skirt {band} band: fold amplitude {b['depthM'] * 1000:.1f} mm (need >= {depth * 1000:.0f} mm)")
            if not fl["arch"]["monotonic"]:
                r["errors"].append("opening top edge is not an arch (the height does not fall monotonically from the centre to both corners)")
            if fl["arch"]["riseM"] < ARCH_RISE_MIN_M:
                r["errors"].append(f"opening arch rises only {fl['arch']['riseM'] * 1000:.1f} mm over the corners (need >= {ARCH_RISE_MIN_M * 1000:.0f} mm)")
            r["openingRays"] = opening_rays(items)
            if r["openingRays"]["forbidden"] or r["openingRays"]["miss"]:
                r["errors"].append(f"opening rays ({OPEN_STEP * 1000:.0f} mm): {r['openingRays']['forbidden']} hit {r['openingRays']['forbiddenPieces']}, {r['openingRays']['miss']} missed")
            for key, lim in SHADE_LIMITS.items():
                if fl["shadeSpreadDeg"][key] < lim:
                    r["errors"].append(f"skirt shading {key}: normals differ only {fl['shadeSpreadDeg'][key]} degrees between columns (need >= {lim})")
            if fl["bands"]["lower"]["depthM"] < fl["bands"]["upper"]["depthM"]:
                r["errors"].append("skirt folds are not deeper towards the hem")
        r["hemAboveSole"] = hem_height(items)
        r["hemAboveSoleExact"] = hem_height(items, 7)
        if r["hemAboveSole"] < HEM_MIN_M:
            r["errors"].append(f"cloth hem only {r['hemAboveSole']} m above the soles (minimum {HEM_MIN_M})")
        return r
    finally:
        SHOWCASE["body"] = was
        PIECE_NAMES[:] = was_worn


def ring_radius(tree, z, a):
    """Outermost horizontal radius (m) of a mesh at height z and Roblox angle a (Blender axes), None when missed."""
    d = Vector((-math.cos(a), math.sin(a), 0.0))
    o = Vector((0.0, 0.0, z)) + d * 1.5
    loc = tree.ray_cast(o, -d, 3.0)[0]
    return None if loc is None else math.hypot(loc.x, loc.y)


def fold_stats(rs, arc=200.0):
    """(dominant fold count per full circle among 5 to 10, its amplitude in m): Hann-windowed Fourier amplitude of the
    radius over the arc, the mean and the linear trend taken out (the leg shapes have only low harmonics; ridges are the
    higher ones)."""
    n = len(rs)
    mean = sum(rs) / n
    d = [r - mean - (rs[-1] - rs[0]) * (k / (n - 1) - 0.5) for k, r in enumerate(rs)]
    win = [0.5 - 0.5 * math.cos(TAU * k / (n - 1)) for k in range(n)]
    angs = [math.radians(arc * k / (n - 1)) for k in range(n)]
    best = (0, 0.0)
    for h in range(5, 11):
        re = sum(w * v * math.cos(h * a) for w, v, a in zip(win, d, angs))
        im = sum(w * v * math.sin(h * a) for w, v, a in zip(win, d, angs))
        amp = 2.0 * math.hypot(re, im) / sum(win)
        if amp > best[1]:
            best = (h, amp)
    return float(best[0]), best[1]


def skirt_bands(wsk, faces):
    """Fold ridges per band of a world-space skirt mesh (Blender metres): per band folds per full circle and median depth."""
    tree = BVHTree.FromPolygons(wsk, faces)
    z_seam, z_low = max(v.z for v in wsk), min(v.z for v in wsk)
    bands = {}
    for label, f in FLOW_BANDS:
        z = z_seam - f * (z_seam - z_low)
        rs = []
        for k in range(101):
            r = ring_radius(tree, z, FRONT + math.radians(80 + 2 * k))
            rs.append(rs[-1] if r is None and rs else (r if r is not None else 0.0))
        folds, depth = fold_stats(rs)
        bands[label] = {"folds": round(folds, 1), "depthM": round(depth, 4)}
    return bands


def flow_metrics(items):
    """Flow of the simple robe (standing, neutral, metres): the waist seam (radial step and tangent angle between the
    torso hem and the first skirt segment, and the angle between the hand-set normals there), the fold ridges per band
    of the skirt (count per full circle, median ridge-to-valley depth), measured on the back arc (the front is open)."""
    placed, _cf = world_pieces(items, None)
    got = {n[len(PREFIX):]: (m, verts) for n, m, verts, _s in placed if n.startswith(PREFIX)}
    scale = {n[len(PREFIX):]: s for n, _m, _v, s in placed if n.startswith(PREFIX)}
    mt, vt = got["Robe_Plain_Torso"]
    ms, vs = got["Robe_Plain_Skirt"]
    wt, wsk = [orc.to_blender(mt @ v) for v in vt], [orc.to_blender(ms @ v) for v in vs]
    seam_t, seam_s = PLAIN_SEAM["torso"], PLAIN_SEAM["skirt"]
    steps, tangents, normals = [], [], []
    gt, gs = items[PREFIX + "Robe_Plain_Torso"]["geo"], items[PREFIX + "Robe_Plain_Skirt"]["geo"]

    def world_normal(n, s, m):
        return (m.to_3x3() @ Vector((n.x / s[0], n.y / s[1], n.z / s[2]))).normalized()
    for k in range(len(seam_t["hem"])):
        a, b = wt[seam_t["hem"][k]], wsk[seam_s["seam"][k]]
        steps.append(abs(math.hypot(a.x, a.y) - math.hypot(b.x, b.y)))
        tangents.append(math.degrees((a - wt[seam_t["above"][k]]).angle(wsk[seam_s["below"][k]] - b)))
        na = world_normal(gt.vnormals[seam_t["hem"][k]][1], scale["Robe_Plain_Torso"], mt)
        nb = world_normal(gs.vnormals[seam_s["seam"][k]][1], scale["Robe_Plain_Skirt"], ms)
        normals.append(math.degrees(na.angle(nb)))
    bands = skirt_bands(wsk, gs.faces)
    zs = [wsk[k].z for k in seam_s["edge"]]
    mid = len(zs) // 2
    arch = {"riseM": round(min(zs[mid] - zs[0], zs[mid] - zs[-1]), 4),
            "monotonic": all(zs[k] < zs[k + 1] for k in range(mid)) and all(zs[k] > zs[k + 1] for k in range(mid, len(zs) - 1))}
    return {"seamStepM": round(max(steps), 5), "seamTangentDeg": round(max(tangents), 1),
            "seamNormalDeg": round(max(normals), 2), "bands": bands, "shadeSpreadDeg": shade_spread(), "arch": arch}


def shade_spread(d=None):
    """Shading visibility of the skirt folds: RMS angle (degrees) between the shading normals of adjacent columns at the three
    band heights, over the back arc and over the front apron beside the opening. Pure normals, so it is what a renderer shows."""
    d = d or plain_data()
    ws, nu, nv = d["ws"], d["nu"], d["nv_skirt"]
    c = ws.col(FRONT)
    out = {}
    for arc in ("back", "front"):
        cols = [i for i in range(nu) if (front_d(ws.angles[i]) > 2.2 if arc == "back" else PL_SLIT_K + 1 <= abs(math.remainder(i - c, nu)) <= PL_SLIT_K + 6)]
        for label, f in FLOW_BANDS:
            ang = []
            for i in cols:
                j = min(range(nv + 1), key=lambda jj: abs(max(SEAM_YL - ws.ys[i][jj], 0.0) - f * (SEAM_YL - ws.ys[i][0])))
                a, b = d["s_nout"][i][j], d["s_nout"][(i + 1) % nu][j]
                ang.append(math.degrees(a.angle(b)))
            out[f"{arc}_{label}"] = round(math.sqrt(sum(x * x for x in ang) / len(ang)), 2)
    ang = [math.degrees(d["s_nout"][i % nu][4].angle(d["s_nout"][(i + 1) % nu][4])) for i in range(c - 4, c + 4)]  # row 4 (dd about 0.8) in front of the sash tails
    out["front_centre"] = round(math.sqrt(sum(x * x for x in ang) / len(ang)), 2)
    return out


FLOW_BANDS = (("upper", 0.25), ("mid", 0.55), ("lower", 0.85))  # fraction of the skirt height below the seam
FLOW_LIMITS = {"seamStepM": 0.002, "seamTangentDeg": None, "seamNormalDeg": 1.0,
               "upper": 0.0075, "mid": 0.0150, "lower": 0.0215}  # bands: min Fourier amplitude (m); the fold count is recorded only
SHADE_LIMITS = {"back_upper": 30.0, "back_mid": 48.0, "back_lower": 50.0, "front_centre": 50.0, "front_mid": 44.0, "front_lower": 48.0}  # RMS degrees between the shading normals of adjacent columns (2c robe: 17.9 / 24.4 / 23.9 back, 21.7 / 25.7 front; 2d: 34.6 / 54.6 / 56.7 back, 49.3 / 54.1 front)
ARCH_RISE_MIN_M = 0.04  # m: the arch centre stands at least this far over both corners (2d: 0.0054 tall, 0.0049 thin; 2e: 0.0616 tall, 0.056 thin)
HEM_MIN_M = 0.0268  # cloth hem above the soles (the thin body's old minimum, now enforced)
HAT_BRIM_WIDTH_MAX = 0.70  # m: the brim of the pointed hat; the measured nearest cloth is the cloak collar (docs/CASTER-KIT.md)
GATE_CACHE = {"dir": None}  # --gate-cache DIR: per body type, the loadout results of an earlier identical build (scratch only)


def loadout_gates(items, body):
    """body_gates of every valid loadout of one body type: label -> result."""
    cache = GATE_CACHE["dir"] and Path(GATE_CACHE["dir"]) / f"gates-{body}.json"
    if cache and cache.exists():
        return json.loads(cache.read_text(encoding="utf-8"))
    out = {label: body_gates(items, body, worn) for label, worn in valid_loadouts().items()}
    if cache:
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_text(json.dumps(out), encoding="utf-8")
    return out


def body_summary(results):
    """Compact per-body record for the casters spec (the measured numbers behind pass or fail), over all loadouts."""
    show = results[ARCHMAGE]
    hand = [v for r in results.values() for views in r["handCloth"].values() for k, v in views.items()
            if v is not None and k.split(":")[1] in ("front", "front-outer")]
    errors = [f"[{k}] {e}" for k, r in results.items() for e in r["errors"]]
    mx = lambda f: max(f(r) for r in results.values())  # noqa: E731
    return {"pass": not errors, "errors": errors, "hemAboveSoleM": min(r["hemAboveSole"] for r in results.values()),
            "bareRaysAllPoses": mx(lambda r: sum(sum(a.values()) for a in r["coverage"].values())),
            "clearanceHits": mx(lambda r: sum(sum(h.values()) for h in r["clearance"].values())),
            "contactNonZero": mx(lambda r: sum(1 for k, c in r["contact"].items() if any(c.values())
                                               and contact_gated(k.split("|")[0], k.split(":")[1]))),
            "contactRecordedNonZero": mx(lambda r: sum(1 for k, c in r["contact"].items() if any(c.values())
                                                       and not contact_gated(k.split("|")[0], k.split(":")[1]))),
            "flowSimpleRobe": next((r["flow"] for r in results.values() if "flow" in r), None),
            "handCoverFrontMax": max(hand, default=0.0),
            "faceVisibleMin": {k: min(v[k] for r in results.values() for v in r["faceVisible"].values() if v[k] is not None)
                               for k in FACE_MIN},
            "faceVisibleHatOnlyMin": {k: min(v[k] for r in results.values() for v in r.get("faceVisibleHat", {}).values() if v[k] is not None)
                                      for k in FACE_MIN},
            "staffFootHeightM": {k: m["footHeight"] for k, m in show["staff"].items()},
            "staffHeadGapMinM": min(m["headGap"] for r in results.values() for m in r["staff"].values()),
            "heightM": show["silhouette"]["heightM"], "shoulderBlockWidthM": show["silhouette"]["shoulderBlockWidthM"],
            "hatHeightM": next((r["silhouette"]["hatHeightM"] for r in results.values() if r["silhouette"]["hatHeightM"]), 0.0),
            "hatBrimWidthM": next((r["silhouette"]["hatBrimWidthM"] for r in results.values() if r["silhouette"]["hatBrimWidthM"]), 0.0),
            "loadoutsGated": len(results), "loadoutNames": sorted(results)}


def qa(items, pieces, objs, bodies=BODY_ORDER):
    report = {"pieces": {}, "errors": [], "warnings": []}
    bpy.context.view_layer.update()
    for name in pieces:
        r = cc.qa_mesh(objs[name], max_tris=MAX_PIECE_TRIS)
        report["errors"] += [f"{name}: {e}" for e in r["errors"]]
        report["errors"] += [f"{name}: foreign material {m}" for m in r["material_names"] if not m.startswith(PREFIX)]
        report["pieces"][name] = r
    if "Mage_Hat_Wizard" in pieces:
        report["hat"] = hat_metrics(pieces["Mage_Hat_Wizard"]["geo"])
        for key, label in (("foldM", "felt fold depth"), ("rollM", "brim roll rise"), ("shadeDeg", "cone shading spread")):
            if report["hat"][key] < HAT_LIMITS[key]:
                report["errors"].append(f"Hat_Wizard {label} {report['hat'][key]} < {HAT_LIMITS[key]}")
    # budgets: what is WORN (the heaviest valid loadout), not the sum of every piece of the kit
    tris = {n: r["triangles"] for n, r in report["pieces"].items()}
    per_loadout = {label: sum(tris[n] for n in worn) for label, worn in valid_loadouts().items()}
    heaviest = max(per_loadout, key=per_loadout.get)
    mage = per_loadout[heaviest]
    report["mageTrianglesAllPieces"] = sum(tris.values())
    report["mageTriangles"] = mage
    report["heaviestLoadout"] = heaviest
    report["loadoutTriangles"] = per_loadout
    if mage > MAX_MAGE_TRIS:
        report["errors"].append(f"worn mage pieces {mage} tris > {MAX_MAGE_TRIS} ({heaviest})")
    body = sum(cc.triangle_count(objs[n]) for n in showcase_names() if not n.startswith(PREFIX))
    report["bodyTriangles"] = body
    report["characterTriangles"] = body + mage
    if body + mage > MAX_CHARACTER_TRIS:
        report["errors"].append(f"assembled character {body + mage} tris > {MAX_CHARACTER_TRIS}")
    # the showcase body type is fatal; the other male body types are measured with the same gates and recorded
    report["bodies"], report["loadoutGates"] = {}, {}
    for body_type in bodies:
        results = loadout_gates(items, body_type)
        report["loadoutGates"][body_type] = results
        report["bodies"][body_type] = body_summary(results)
        if body_type == SHOWCASE["body"]:
            report.update({k: results[ARCHMAGE][k] for k in ("coverage", "clearance", "contact", "staff", "handCloth",
                                                              "faceVisible", "silhouette", "hemAboveSole")})
            report["errors"] += report["bodies"][body_type]["errors"]
    shown, total = brow_cover(items, pieces)
    report["browsUncovered"] = {"brownBrowFaces": total, "notCovered": shown}
    if shown:
        report["errors"].append(f"{shown} of {total} brown brow faces are not covered by the white brows")
    report["errors"] += [f"absolute path {p}" for p in cc.qa_paths()]
    report["meshSha256"] = mesh_hash(pieces)
    return report


def mesh_hash(pieces):
    h = hashlib.sha256()
    used = sorted({m for pc in pieces.values() for m in pc["geo"].mats} | {"Human_Skin_Aged"})
    for m in used:  # the palette is part of the hash: a colour change changes it
        rgb, metal, rough = cc.PALETTE[m]
        h.update(f"{m}:{rgb[0]},{rgb[1]},{rgb[2]},{metal},{rough};".encode())
    for name in sorted(pieces):
        g = pieces[name]["geo"]
        h.update(name.encode())
        for v in g.verts:
            h.update(("%.5f,%.5f,%.5f;" % tuple(v)).encode())
        for f, m in zip(g.faces, g.mats):
            h.update((",".join(map(str, f)) + ":" + m + ";").encode())
        for k in sorted(getattr(g, "vnormals", {})):  # the hand-set vertex normals are part of the mesh
            side, n = g.vnormals[k]
            h.update(("n%d:%d:%.4f,%.4f,%.4f;" % (k, side, n.x, n.y, n.z)).encode())
    return h.hexdigest()


# --------------------------------------------------------------------------- build, specs
def apply_vertex_normals(me, geo):
    """Custom normals from geo.vnormals (smooth over the cloth surfaces, flat on the thin hem walls). Done here, not in
    the shared make_mesh. A normal is kept only when it points the same way as the polygon (make_mesh may reverse a face)."""
    table = getattr(geo, "vnormals", None)
    if not table:
        return
    out = []
    for poly in me.polygons:
        vs = [me.loops[k].vertex_index for k in poly.loop_indices]
        sides = {table[v][0] for v in vs if v in table}
        smooth_face = len(sides) == 1 and all(v in table for v in vs)
        mine = [orc.P @ table[v][1] for v in vs] if smooth_face else None
        if mine and sum((n for n in mine), Vector()).dot(poly.normal) < 0:
            mine = [-n for n in mine]
        out += [n.normalized() for n in mine] if mine else [poly.normal.copy()] * len(vs)
    me.normals_split_custom_set([tuple(n) for n in out])


def build(only_showcase=False):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    items = hb.make_geos()
    pieces = make_pieces(items)
    items.update(pieces)
    items.update(make_composites(pieces))
    used = set(showcase_names())
    library = bpy.data.collections.new("Eldoria | Menschen Magier")
    scene.collection.children.link(library)
    objs = {}
    for name in (n for n in items if n in used):
        col = bpy.data.collections.new(f"PIECE | {name}")
        library.children.link(col)
        obj = bpy.data.objects.new(name, orc.make_mesh(name, items[name]["geo"]))
        apply_vertex_normals(obj.data, items[name]["geo"])
        col.objects.link(obj)
        item = items[name]
        obj["eldoria_r15_part"] = item["host"]
        obj["eldoria_size_studs"] = [round(v, 4) for v in item["size"]]
        obj["eldoria_centre_studs"] = [round(v, 4) for v in item["centre"]]
        objs[name] = obj
    return items, pieces, objs


KNOWN_WEAKNESSES = [
    "Rigid cloth on rigid parts: robe skirt, cloak and sleeve tails do not deform. Runs, jumps and arm raises beyond the "
    "checked poses (neutral carry, hold, cast, bent, relaxed) clip; the cloak clears the sleeves only in those poses.",
    "The staff is carried, never planted: its foot floats 0.14 m (neutral), 0.27 m (hold) and 0.53 m (cast) above the "
    "ground, because the grip is 0.68 m above the foot and a straight tall-body arm holds it at 0.64 m. A grip about "
    "0.85 m above the foot is a follow-up on the staff asset (not done). The wrist is bent up to 30 degrees. The staff "
    "metrics (foot, orb) use the measured numbers of the archmage staff v1, whose .blend is on another branch (commit 52aaa5d), not on this one; the "
    "previews use that staff extracted from the commit.",
    "The sleeve cuff tails are rigid on the forearm: they hang below the wrist only with the arm down; with a raised arm "
    "they point away along the forearm and read as a flat paddle-like flap. The outer view of the hand is partly hidden "
    "by the tail (about 20 to 40 percent of visible hand vertices); front and front-outer views are gated.",
    "Fitted on the body type 'tall'; reference, lean, strong and short FAIL the gates (beard vertices inside the cloak or the raised sleeve cap, "
    "a ledge or overlap of the cloak with the over-sleeve on strong, the staff foot below the ground on short; see "
    "characters-human-casters-v1 qa), thin passes. The shoulder block is as wide as the body's arms (0.88 m incl. the over-sleeves, "
    "aspect 2.03): a narrower shoulder line needs a narrower body type, so the tall narrow read comes from the hood, "
    "the narrow skirt and the long beard; the torso is not really hollow and 'imposing' still depends on the Studio boss "
    "scale.",
    "The shoulders are a cowl-cape yoke plus one loose ash over-sleeve per arm (UpperArm host, open on the torso side, "
    "bell hem with torn tongues). The over-sleeves are a petal on the outer shoulder and upper arm, not a full sleeve: "
    "from the front part of the charcoal sleeve still shows, because a wider reach swings into the robe in the cast and "
    "bent poses (gated by face overlap). They read as a winged shoulder cape; the shoulder block grew to about 0.88 m. "
    "The torn hem is a column sawtooth (faceted). The charcoal Sleeve_Upper itself overlaps Robe_Torso at the "
    "shoulder (not gated; tall standing, left sleeve: 7 sleeve vertices inside the robe, 12 robe vertices inside the "
    "sleeve, 121 crossing triangle pairs; before the fit 10, 11 and 115). Its cap used to close on the arm axis below the skin dome, which peaks off "
    "the axis towards the torso, and left a bare-skin slit of about 1.4 x 5.6 cm per side between the robe yoke and the "
    "cap; the cap is now fitted over the dome (fit_dome) with the same triangles. Shoulder tops are covered by real "
    "cloth in all six poses on every offered body, but a rigid dome still clips in poses that were not checked.",
    "The hood is a soft cowl whose crown slumps back; seen from the side it can still read as a tall cap, and its top "
    "cap is a faceted lens. The face opening is a smooth arch cut node by node (no stair steps; gated by slope). It "
    "hides the forehead above the circlet and the face is plain (no wrinkles).",
    "The staff asset of PR #255 (gold rings, blue orb) clashes with the dark palette of this kit (staff recolour not "
    "done), and its foot floats above the ground in every pose (see the staff numbers).",
    "No fat-body variants (belly pokes through the robe); slippers are plain closed shells (skin may poke through the "
    "toes; the skin-coverage QA does not test feet).",
    "The beard, moustache, brows and side hair are rigid pieces on the Head part: clear of the robe only up to a head nod "
    "of 8 degrees and a turn of 20 degrees (checked). The face is the plain body head (no wrinkles, no sunken cheeks); "
    "age and gauntness come from the brows, the grey skin tone and the beard only.",
    "Faceted shells (12 to 36 columns): smooth shading only softens it. Colours are by material only; the exported FBX "
    "carries them as vertex colours, which are not verified in Studio.",
    "The raised Sleeve_Upper cap (shoulder seam fix) is a rounded bump with a pinched apex, visible in the shoulder"
    " close-ups; it is a stopgap that makes the shoulder tops cloth-covered, not a designed pauldron or sleeve "
    "head. The shoulder fix also pushed beard and cloak vertices into Sleeve_Upper_Right on reference, lean, short "
    "and strong (more failures than before, see the casters qa).",
    "The cloak is still the weakest piece: a rigid collar cap with a long back sheet, not the soft flowing mantle "
    "of the owner's reference images (wide drape over both arms, open front, long irregular hem). A redesign needs "
    "a torso yoke plus an overlapping bell panel per UpperArm and a higher piece budget (documented cap, planned as"
    " step B).",
    "Wizard pieces (slices 2b to 2f): the simple robe is one cloth over two rigid parts. The waist seam is hidden by an underlap "
    "collar (radial step 1.6 mm, shared fold function, hand-set shared normals), but the PROFILE still bends about 24 "
    "degrees there (recorded only). The folds are Fourier amplitude 8.6 to 10.3 mm (upper), 17.8 to 21.3 mm (mid), 23.9 to 28.6 mm (lower) on thin and tall over 40 columns "
    "(6 to 8 dominant ridges). Since 2d the shading normals follow a surface with 5 times deeper folds below the sash (the geometry is unchanged, so the shading exaggerates the pleats; "
    "per-vertex smooth normals, no hard creases). Since 2e the front shading is also less damped (up to 4 times the geometric amplitude from 0.24 studs under the seam, ramp 0.5): the front pleats read as soft shading in the renders, still weaker than the back, and the geometry of the front apron stays damped by 85 percent down to 0.9 studs under the seam because the sash tails hang there. "
    "The front cut is 4 columns wide and its top edge is an arch since 2e: centre at y -1.20, the two corners at -1.40 (centre over corners by 0.062 m tall, 0.056 m thin; gate at least 0.04 m and a monotonic fall), below the knee (-0.92), "
    "with the Under_Plain shin band (robe colour, top at y -1.11 tall, -1.06 thin) above the whole arch (the centre is 0.09 studs under the tall top, 0.14 under the thin top), so the probe of 5 mm rays over the whole opening (standing) is allowed to hit Under_Plain and the skirt inner back only (0 forbidden, 0 missed on tall and thin; a variant with the centre above the Under_Plain top is red on tall, not on thin); under the Under_Plain bottom only the feet show and are not probed. "
    "The arch is small and low (the opening is a notch with a curved top, not a wide flowing split); the rows under it were not resampled between columns. The opening is closed cloth above, so walking or a bent knee can push the legs through the "
    "closed front (recorded, not gated: the skirt vs legs gate covers five straight-leg poses). The thin body's lowest hem (robe-long) is 0.026775 m above the soles and passes "
    "the 0.0268 m minimum only by the rounding of the report; the simple robe's exact hem is 0.062614 m tall and 0.045614 m thin. "
    "Sleeve_Bell vs skirt is gated only in the relaxed and carry poses (standing, hold, cast, bent "
    "recorded), the skirt vs legs in the five straight-leg poses (bent recorded). Hat_Wizard (2f) has low-frequency felt folds on the cone "
    "(3 to 5 waves, about 13 mm deep on its own ring centre without harmonics 0 to 2), a dent, a brim about 22 percent wider at the sides and the back "
    "(the code factor; per column -15 to +50 percent, about 0 at the back; at the front centre about +30 percent, 104 to 136 mm, and 8 mm higher) with a rim roll up to 3 times as high there, and custom shading normals for the whole hat from folds and ripples 3 times "
    "deeper; the normals are one per vertex, so the band and the brim join smoothly (no hard crease at the hatband) and the hat is smooth-shaded "
    "except at its closed edges. It is still one rigid shell: from behind the tip reads as a pinched point, the folds are soft shading rather than "
    "sharp felt creases, and the look in Studio (normals, lighting) is unchecked. The hat-to-head contact gate was added in 2f (0 contact in neutral, nod and turn; "
    "hat and head share a host, so poses add nothing). On reference, lean, strong and short the gates fail (hem below the new "
    "0.0268 m minimum on strong and short, bell sleeve in skirt or sash, beard and cloak clearance as before). The crown-width gate is cowl-only. Studio look "
    "and lighting unchecked."
]


def specs(pieces, report, specs_dir, staff_info):
    def rnd(v):
        return [round(x + 0.0, 4) for x in v]

    cc.write_json(Path(specs_dir) / f"{KIT_ID}.json", {
        "id": KIT_ID, "category": "character-clothing", "race": "Human", "baseBody": hb.KIT_ID,
        "description": "Dark old-sorcerer clothing kit fitted to the tall body (charcoal slim robe, narrow skirt, draped sleeves with cuff tails, ash-grey cowl-cape with front panels, long back cloak and open shoulder window, ash over-sleeve per arm, "
                       "soft draped slumped cowl and iron circlet with bone spikes, belt, long narrow white beard, moustache, angled white brows and side hair) as closed shells, one "
                       "R15 host part each. Wear it on the plain head with skin tone 'aged'. Boss use: a Studio-side "
                       "uniform scale of body + staff. DRAFT generator output, unverified in Studio.",
        "source": SOURCE_REL, "generator": "tools/gen/characters/human_mage.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "frame": "host reference part frame, studs, Roblox axes (front -Z, left -X)",
        "placement": "addon convention of the body kit: offset from host mesh = (piece centre - host mesh centre) "
                     "* bodyType scaleXYZ; piece Size = sizeStuds * scaleXYZ",
        "bodyTypes": {"showcase": SHOWCASE["body"],
                      "gated": {b: r["pass"] for b, r in report["bodies"].items()},
                      "note": "the kit is fitted on the body type 'tall' and QA'd on it with every gate fatal; the other "
                              "male body types (reference, thin, lean, strong, short) run the same gates and are only "
                              "recorded (see characters-human-casters-v1, qa). Pieces carry the host scale of any "
                              "type; no belly variants (fat not supported)"},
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
                                 "addons": PIECE_NAMES,
                                 "triangles": report["bodyTriangles"] + report["loadoutTriangles"][ARCHMAGE]}},
        "staff": {**staff_info, "model": {"footFromGripM": STAFF_FOOT, "topFromGripM": STAFF_TOP,
                                         "shaftRadiusM": STAFF_SHAFT_R, "orbCentreM": STAFF_ORB_Z,
                                         "orbRadiusM": STAFF_ORB_R},
                  "poses": {k: {"joints": v, **report["staff"][k]} for k, v in STAFF_POSES.items()},
                  "gates": {"footHeightMin": 0.0, "headGapMinM": STAFF_HEAD_MIN, "wristMaxDeg": 30},
                  "note": "the staff is CARRIED, not planted: its foot floats above the ground in every pose (grip is "
                          "0.68 m above the foot; on the tall body a straight arm puts the grip at 0.64 m). A grip about "
                          "0.85 m above the foot is a follow-up on the staff asset and not done"},
        "handCoverByCloth": {"note": "share of visible hand vertices a ray from the view hits cloth first; gated "
                                     "front and front-outer", "limit": HAND_COVER_LIMIT, "values": report["handCloth"]},
        "hemAboveSolesM": report["hemAboveSole"],
        "silhouette": {"note": "standing neutral, metres, Blender axes; crown width = x extent of the hood vertices in "
                               "its top 4 cm (a point would be a few cm); cloak step = largest height change of the "
                               "cloak top between neighbouring 2 cm bins of x on the shoulder", "limits": {
                                   "crownWidthTop4cmMinM": CROWN_TOP_MIN, "hoodRimStepMaxM": HOOD_RIM_STEP_MAX, "openingEdgeSlopeMax": OPENING_SLOPE_MAX, "cloakShoulderStepMaxM": CLOAK_STEP_MAX},
                       "values": report["silhouette"]},
        "faceVisibility": {"note": "share of the front-facing eye and cheek band faces of the plain head (brow height "
                                   "down 8.5 cm, |x| < 11 cm) not hidden by hood, cloak, hair or beard from the camera "
                                   "direction (Blender axes, front -y)", "minimum": FACE_MIN, "values": report["faceVisible"]},
        "palette": {"note": "charcoal/black-brown robe, ash-grey cloak with wine-red lining, tarnished bone and dark "
                           "iron trim, cold sickly glow accents; the mesh hash includes these RGB values"},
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
                        "the arch-shaped front opening of the simple robe in Studio (shape, clipping when walking or bending)",
                        "the hat folds, brim roll and custom hat shading normals in Studio",
                        "custom shading normals of the simple-robe skirt in Studio (the fold shading depends on them; an FBX round trip keeps them)",
                        "layered-clothing or accessory behaviour", "Roblox limits and moderation",
                        "staff attachment in a real Tool/Motor6D chain (previews use the rig JSON frames)"],
    })


CASTERS_ID = "characters-human-casters-v1"


def casters_spec(items, pieces, objs, report, specs_dir):
    """Compose-compatible spec of the caster kit (same shape as characters-human-people-v1: meshes, fits per body
    family, headFits per head kind, triangles by mesh name incl. the base body and head names)."""
    def rnd(v):
        return [round(x + 0.0, 4) for x in v]

    composite_objects(items, objs)
    names = {**{n: p for n, p in pieces.items()}, **{n: items[n] for n in COMPOSITES}}
    tris = {n: report["pieces"][n]["triangles"] for n in pieces}
    tris.update({n: cc.triangle_count(objs[n]) for n in COMPOSITES})
    base = {n: cc.triangle_count(objs[n]) for n in showcase_names() if not n.startswith(PREFIX)}
    meshes = [{"name": n, "r15Part": p["host"], "sizeStuds": rnd(p["size"]), "centreInReferencePartStuds": rnd(p["centre"]),
               "triangles": tris[n]} for n, p in names.items()]
    fits = {"male": {n[len(PREFIX):]: n for n, p in pieces.items() if p["host"] != "Head"}}
    head_fits = {"man": {n[len(PREFIX):]: n for n, p in names.items() if p["host"] == "Head"}}
    passing = [b for b in BODY_ORDER if report["bodies"][b]["pass"]]
    failing = {b: report["bodies"][b]["errors"] for b in BODY_ORDER if not report["bodies"][b]["pass"]}
    cc.write_json(Path(specs_dir) / f"{CASTERS_ID}.json", {
        "id": CASTERS_ID, "category": "character-body", "race": "Human",
        "description": "Caster kit (human men, slices 2b to 2f): the dark sorcerer pieces of the mage kit plus a pointed wizard hat and a simple long robe with bell sleeves as options of a seeded "
                       "composer (robes, cloak with over-sleeves, cowl, hats, belt, slippers, white beard with or without "
                       "moustache, side hair, recolours) on the plain head, on the male body types that pass the mage "
                       "gates. DRAFT generator output, unverified in Studio.",
        "source": SOURCE_REL, "generator": "tools/gen/characters/human_mage.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "baseSpec": f"assets/specs/{KIT_ID}.json", "requires": "characters-human-body-v1 (limbs, plain head, pivot offsets)",
        "budgets": {"maxTrianglesPerPiece": MAX_PIECE_TRIS, "maxTrianglesMagePieces": MAX_MAGE_TRIS,
                    "maxTrianglesCharacter": MAX_CHARACTER_TRIS, "note": "project targets, not verified Roblox limits"},
        "bodyTypes": {"gated": list(BODY_ORDER), "passing": passing, "failing": list(failing),
                      "note": "the same gates as the mage (hem above soles, bare-skin coverage in six poses, clearance and "
                              "contact between pieces, staff, hand cover, face visibility, silhouette) per male body "
                              "type, run for every valid loadout (24 combinations of top, outer, hat and belt) with the full body gates"},
        "qa": report["bodies"],
        "meshes": meshes, "fits": fits, "headFits": head_fits,
        "hatMetrics": {"measured": report.get("hat"), "limitsMin": HAT_LIMITS, "note": "felt fold depth about each ring's own centre without harmonics 0 to 2, brim roll rise, shading-normal spread (slice 2f)"},
        "triangles": {**base, **tris},
        "composites": {n: {"mergedFrom": items[n]["mergedFrom"], "note": "merged geometry, exported in casters/ only"}
                       for n in COMPOSITES},
        "meshSha256": report["meshSha256"],
        "unverified": ["Studio import", "body-type scaling in Studio", "animations",
                       "clipping in motion (rigid cloth on rigid parts)", "vertex colours of the exported FBX in Studio", "the arch-shaped front opening of the simple robe in Studio (shape, clipping when walking or bending)",
                        "the hat folds, brim roll and custom hat shading normals in Studio",
                        "custom shading normals of the simple-robe skirt in Studio",
                       "Roblox limits and moderation",
                       *[f"body type {b} fails the gates: {'; '.join(e[:3])}" + (" ..." if len(e) > 3 else "")
                         for b, e in failing.items()]],
    })


# --------------------------------------------------------------------------- staff and showcase
def staff_placeholder(length=STAFF_DEFAULT_LENGTH):
    """Z-up metres, origin 0.68 m above the foot: a plain cylinder with the grip at the origin."""
    col = bpy.data.collections.new("STAFF | placeholder")
    bpy.context.scene.collection.children.link(col)
    bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=0.02, depth=length, location=(0, 0, length / 2 + STAFF_FOOT))
    o = bpy.context.active_object
    for c in o.users_collection:
        c.objects.unlink(o)
    col.objects.link(o)
    o.name = "Handle"
    o.data.materials.append(cc.material(IRON))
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
    chars = {**STAFF_POSES, "bent": orc.BENT_POSE, "relaxed": RELAX_POSE}  # bent and relaxed: no staff (clothing only)
    chosen = poses or [*STAFF_POSES, "relaxed"]
    names = showcase_names()
    tris = None
    for label in chosen:
        pose = chars[label]
        placed, cf = hb.assemble(items, SHOWCASE["body"], swaps=[hb.head_name(SHOWCASE["head"])], addons=PIECE_NAMES,
                                 pose=pose)
        char = hb.add_character(objs, placed, f"mage-{label}", tone=SHOWCASE["tone"])
        staff = None if label in ("bent", "relaxed") else clone_staff(staff_col, f"staff-{label}",
                                                         staff_frame(items, cf, SHOWCASE["body"]))
        orc.set_visible({char.name} | ({staff.name} if staff else set()))
        bpy.context.view_layer.update()
        a, b = orc.world_bounds(char)
        a2, b2 = orc.world_bounds(staff) if staff else (a, b)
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


def render_recipes(items, objs, file, out_dir, threads, per_sheet=4):
    """Sheets of composed casters (recipes of tools/caster-compose.mjs): front, three-quarter, side and back, per_sheet
    people on one sheet. Recolours come from the recipe's dye map, the plain head's hair colour from hairColour."""
    recipes = json.loads(Path(file).read_text(encoding="utf-8"))["recipes"]
    composite_objects(items, objs)
    for name in ("Eldoria | Menschen Magier", "Eldoria | Menschen Magier composites"):
        bpy.context.scene.collection.children[name].hide_render = True
    out = Path(out_dir)
    written = []
    for chunk in range(0, len(recipes), per_sheet):
        batch = recipes[chunk:chunk + per_sheet]
        for view, turn in (("front", 0), ("three-quarter", 38), ("side", 90), ("back", 180)):
            cols = []
            for i, r in enumerate(batch):
                placed = hb.assemble(items, r["body"], swaps=r["swaps"], addons=r["addons"])[0]
                col = hb.add_character(objs, placed, f"{view}-{r['id']}", tone=r["tone"])
                move = Matrix.Translation((i * 1.6, 0, 0)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
                hair = f"Human_Hair_{r['hairColour'].title()}"
                for o, (name, *_rest) in zip(col.objects, placed):
                    o.matrix_world = move @ o.matrix_world
                    remap = r["dye"].get(name, {})
                    for slot in o.material_slots:
                        m = slot.material.name if slot.material else None
                        target = hair if m == hb.HAIR else remap.get(m)
                        if target:
                            slot.link = "OBJECT"
                            slot.material = cc.material(target)
                cols.append(col)
            orc.set_visible({c.name for c in cols})
            bpy.context.view_layer.update()
            boxes = [orc.world_bounds(c) for c in cols]
            lo = Vector(tuple(min(b[0][k] for b in boxes) for k in range(3)))
            hi = Vector(tuple(max(b[1][k] for b in boxes) for k in range(3)))
            lo.z, hi.z = min(lo.z, 0.0), max(hi.z, 2.0)
            written += cc.render_views(out, f"casters-{chunk // per_sheet + 1}-{view}-", lo, hi, views=("front",),
                                       resolution=(2000, 1000), threads=threads, samples=24, margin=1.04)
            for c in cols:
                for o in list(c.objects):
                    bpy.data.objects.remove(o)
    return written


def render_recipe_heads(items, objs, file, out_dir, threads, res=(620, 700)):
    """Head close-ups (front, side, three-quarter, rear) of every composed caster, one caster at a time (hat, hair, beard,
    brows, head): DIR/casters/heads-<id>-<view>.png."""
    recipes = json.loads(Path(file).read_text(encoding="utf-8"))["recipes"]
    composite_objects(items, objs)
    for name in ("Eldoria | Menschen Magier", "Eldoria | Menschen Magier composites"):
        bpy.context.scene.collection.children[name].hide_render = True
    out, written = Path(out_dir), []
    for r in recipes:
        placed = hb.assemble(items, r["body"], swaps=r["swaps"], addons=r["addons"])[0]
        col = hb.add_character(objs, placed, f"heads-{r['id']}", tone=r["tone"])
        hair = f"Human_Hair_{r['hairColour'].title()}"
        for o, (name, *_rest) in zip(col.objects, placed):
            remap = r["dye"].get(name, {})
            for slot in o.material_slots:
                m = slot.material.name if slot.material else None
                target = hair if m == hb.HAIR else remap.get(m)
                if target:
                    slot.link = "OBJECT"
                    slot.material = cc.material(target)
        orc.set_visible({col.name})
        bpy.context.view_layer.update()
        lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
        for o in col.objects:
            n = o.name.split(" | ", 1)[1]
            if n in ("Human_Head", PREFIX + "Hat_Wizard", PREFIX + "Cowl_Hood", PREFIX + "Beard_Long", PREFIX + "Beard_LongMoustache"):
                a, b = cc.bounds(o)
                for i in range(3):
                    lo[i], hi[i] = min(lo[i], a[i]), max(hi[i], b[i])
        lo.x, hi.x = min(lo.x, -0.45), max(hi.x, 0.45)
        lo.y, hi.y = min(lo.y, -0.45), max(hi.y, 0.45)
        written += cc.render_views(out, f"heads-{r['id']}-", lo, hi, views=("front", "side", "three-quarter", "back"),
                                   resolution=res, threads=threads, samples=24, margin=1.05)
        for o in list(col.objects):
            bpy.data.objects.remove(o)
    return written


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


def export_composites(items, objs, out_dir):
    import export_vertex_colors as evc
    out = Path(out_dir).resolve() / "casters"
    out.mkdir(parents=True, exist_ok=True)
    composite_objects(items, objs)
    done = []
    for name in COMPOSITES:
        evc.export([objs[name]], out / f"{name}.fbx")
        done.append(out / f"{name}.fbx")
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
    p.add_argument("--bodies", default=None, help="comma list of body types to gate (partial run: never writes the spec)")
    p.add_argument("--gate-cache", default=None, help="scratch dir: per-body gate results of an identical build are read/written")
    p.add_argument("--recipes", default=None, help="composed casters (tools/caster-compose.mjs) to render into --render/casters")
    args = p.parse_args(argv)
    out = Path(args.out).resolve()
    writes = not (args.showcase or args.export or args.hash_only or args.recipes or args.bodies)
    if writes and out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    if args.gate_cache and writes:
        raise SystemExit("--gate-cache is for partial scratch runs only: a run that writes the .blend or the specs must gate uncached "
                         "(the cache key is the body type alone, so a stale cache could write a false PASS)")
    items, pieces, objs = build()
    if args.recipes:
        if not args.render:
            raise SystemExit("--recipes needs --render DIR")
        for f in render_recipes(items, objs, args.recipes, Path(args.render).resolve() / "casters", args.threads):
            print("RENDER", f)
        for f in render_recipe_heads(items, objs, args.recipes, Path(args.render).resolve() / "casters", args.threads):
            print("RENDER", f)
        if args.export:
            for f in export_composites(items, objs, args.export):
                print("EXPORT", f)
        return
    GATE_CACHE["dir"] = args.gate_cache
    report = qa(items, pieces, objs, tuple(args.bodies.split(",")) if args.bodies else BODY_ORDER)
    for name, r in report["pieces"].items():
        print(f"QA {name:30s} tris={r['triangles']:5d} mats={r['materials']}")
    print("TRIS worn (heaviest loadout)", report["mageTriangles"], report["heaviestLoadout"], "all pieces", report["mageTrianglesAllPieces"],
          "body", report["bodyTriangles"], "character", report["characterTriangles"])
    for label, n in report["loadoutTriangles"].items():
        print("LOADOUT", n, label)
    for key, tag in (("coverage", "COVER"), ("clearance", "CLEAR")):
        if key in report:
            print(tag, report[key])
    if "contact" in report:
        bad = {}
        for k, v in report["contact"].items():
            if any(v.values()):
                pair, pose = k.split(":")
                bad.setdefault(pair, []).append(f"{pose}={v['pieceInOther']}/{v['otherInPiece']}/{v['faceOverlaps']}")
        print("CONTACT (pieceInOther/otherInPiece/faceOverlaps, non-zero only)", bad or "all zero")
    print("BROWS", report["browsUncovered"])
    for body_type, r in report["bodies"].items():
        print("BODY", body_type, "PASS" if r["pass"] else "FAIL", {k: v for k, v in r.items() if k not in ("pass", "errors", "loadoutNames")})
        for e in r["errors"]:
            print("  BODYERR", body_type, e)
    for k in ("staff", "handCloth", "faceVisible", "silhouette", "hemAboveSole"):
        if k in report:
            print(k.upper(), report[k])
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
    staff_info = {"source": args.staff or f"placeholder cylinder {STAFF_DEFAULT_LENGTH} m", "frame": "right-hand grip, see docs/BOSS-MAGE-HUMAN.md"}
    if report["errors"]:
        print("ERRORS", len(report["errors"]), "; ".join(report["errors"][:14]))
        if not (args.showcase or args.render):
            raise SystemExit("QA failed")
    elif writes:
        out.parent.mkdir(parents=True, exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
        print(f"SAVED {out}")
        casters_spec(items, pieces, objs, report, args.specs)
        print("CASTERS-SPEC", ", ".join(b for b in BODY_ORDER if report["bodies"][b]["pass"]))
        specs(pieces, report, args.specs, {"previewStaff": "assets/source/eldoria-weapon-staff-human-archmage-v1.blend (commit 52aaa5d, not on this branch)",
                                           "grip": "RightGripAttachment of RightHand (-90 deg X), see doc"})
    if args.export:
        if report["errors"]:
            raise SystemExit("QA failed; no export")
        for f in export_fbx(objs, pieces, args.export):
            print("EXPORT", f)
        for f in export_composites(items, objs, args.export):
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
            if [label for label, _fs in shots] == ["neutral", "hold", "cast", "relaxed"] and len(flat) == 16:
                sheet = render_dir / "contact-sheet.png"
                paste_sheet(flat, sheet, 4, (620, 940))
                print("RENDER", sheet)


if __name__ == "__main__":
    main()
