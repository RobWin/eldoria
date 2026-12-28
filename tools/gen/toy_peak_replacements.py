"""Toy-style drop-in replacements for the old mountain, fortress-rock and cave models (docs/maps/TOY-REPLACEMENTS.md).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_peak_replacements.py -- [--only id,id] [--list]

Writes per asset assets/source/<id>.blend, assets/specs/<id>.json, assets/catalog/models/<id>.json and, where proxies exist,
assets/export/<id>-collision.glb (git-ignored; `assets prepare` does not write it). Units: 1 = 1 stud, z up, front = -Y,
pivot as in the replaced model. Fixed seeds, no clock.

Fit rules (asserted here and again in tests/toypeak-replacements.test.mjs): the bounds relative to the pivot are those of the
replaced model (from tools/studio/vr_kit_manifest.luau, the cave from its old .blend); openings stay free, checked against
the VISUAL mesh (triangle/box intersection plus point-in-solid) with a negative control.

Reuse: the builder (Mesh, Kit, masonry, window, banner-style plates, snow, boulder) and palettes of toy_peak_landscape.py and
toy_nature.py, imported unchanged. Its spec_for is not used (it exits above 64 studs). The old generators are not edited.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

import toy_peak_landscape as tp  # noqa: E402

tn = tp.tn
REPO = tp.REPO
CAP = tp.MESH_CAP
LICENCE = "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed"
GENERATOR = "tools/gen/toy_peak_replacements.py"
MARGIN = 1.25                                   # studs, the 0.35 m of surprises_trim.collision_analysis

# Bounds (min, max) relative to the pivot, Blender axes: manifest parts (centre - pivot +- size/2), y = -Roblox z.
BOUNDS = {
    "crag-brow": ((-79.616, -17.445, 0), (81.715, 52.046, 59.051)),
    "crag-flank-a": ((-47.902, -40.261, 0), (49.668, 26.103, 129.718)),
    "crag-flank-b": ((-41.683, -35.292, 0), (40.37, 26.143, 108.618)),
    "crag-shoulder": ((-37.276, -15.216, 0), (36.039, 34.082, 76.2)),
    "crag-talus": ((-25.194, -13.151, 0), (21.599, 12.677, 17.011)),
    "crag-postern": ((-23.114, -12.484, 0), (25.298, 14.024, 62.005)),
    "turret-a": ((-10.45, -10.45, 0), (10.45, 2.0, 72.0)),
    "battlement-ledge-a": ((-12.0, -4.0, 0), (12.0, 4.0, 13.4)),
    "crown-gable-a": ((-26.0, -2.4, 0), (26.0, 6.0, 51.975)),
}

# Collision proxies (name, centre, size) in studs: the same boxes as the replaced models (tools/gen/dwarf_kit.py PROXIES).
PROXIES = {
    "crag-brow": [("core", (0, 26, 20), (124, 44, 40))],
    "crag-flank-a": [("core", (0, 2, 52), (62, 38, 104))],
    "crag-flank-b": [("core", (0, 2, 42), (54, 34, 84))],
    "crag-shoulder": [("core", (0, 14, 26), (50, 34, 52))],
    "crag-talus": [("mass", (-3, 4, 5), (26, 12, 10))],
    "crag-postern": [("left", (-14.5, 0, 22), (17, 20, 44)), ("right", (14.5, 0, 22), (17, 20, 44)), ("above", (0, 0, 30), (12, 20, 33))],
    "turret-a": [("shaft", (0, -4, 28), (16.8, 9, 56)), ("head", (0, -4.6, 59), (13, 9, 13))],
    "battlement-ledge-a": [("ledge", (0, 0.2, 2.6), (24, 8, 5.2)), ("parapet", (0, -2.6, 7.6), (24, 2.2, 4.8))],
    "crown-gable-a": [("lower", (0, 2, 12.5), (52, 8, 25)), ("upper", (0, 2, 32), (26, 8, 18))],
}

# Volumes that must stay free of VISUAL geometry (name, centre, size). The postern volume is the old declared passable one
# (10 wide, 12 high, 14 deep in front of y = 0), extended to y = 1.0, just before the old back of the mouth at y = 1.2.
CLEAR = {
    "crag-postern": [("side door", (0.0, -6.5, 6.0), (10.0, 15.0, 12.0))],
}


# ------------------------------------------------------------------ builder
class Set_(tp.Kit):
    """Kit that also remembers the closed solids (for point-in-solid checks)."""

    def __init__(self):
        super().__init__()
        self.solids = []

    def solid(self, mesh, start):
        self.solids.append([pts for pts, _ in mesh.faces[start:]])


def lerp(a, b, t):
    return a + (b - a) * t


def crag(k, rng, x, y, tiers, z0=0.0, n=14, flute=0.13, lean=(0.0, 0.0), clip=None, cols=None, cap=None, mesh=None, peak=0.0):
    """One closed, fluted rock column with terraces. tiers = [(height, rx0, ry0, rx1, ry1, capped)]: radii at the foot and at
    the top of the tier; capped tiers end in a thick overhanging cap (snow, or moss with `cap`), the next tier starts on it.
    lean = total sideways shift of the top. clip(point) -> point keeps the column out of an opening."""
    p = mesh or k.body
    start = len(p.faces)
    cols = cols or tp.ROCKS
    cap = cap or tp.SNOW
    ang = [2 * math.pi * (i + rng.uniform(-0.22, 0.22)) / n for i in range(n)]
    base = [1 + (flute if i % 2 else -flute) * rng.uniform(0.3, 1.0) + rng.uniform(-0.06, 0.06) for i in range(n)]
    ccol = [rng.choice(cols) for _ in range(n)]
    total = sum(t[0] for t in tiers)
    rings, z = [], z0                                        # (points, kind of the band that ENDS at this ring)

    def ring(cz, rx, ry, dz, kind, wob=0.0, scale=1.0):
        f = (cz - z0) / total
        cx, cy = x + lean[0] * f, y + lean[1] * f
        pts = []
        for i in range(n):
            r = base[i] * scale * (1 + rng.uniform(-wob, wob))
            q = Vector((cx + math.cos(ang[i]) * rx * r, cy + math.sin(ang[i]) * ry * r, max(z0, cz + dz[i])))
            pts.append(clip(q) if clip else q)
        rings.append((pts, kind))

    flat = [0.0] * n
    dz = flat
    for j, (h, rx0, ry0, rx1, ry1, capped) in enumerate(tiers):
        ring(z, rx0, ry0, dz, "ledge" if not j or not tiers[j - 1][5] else "captop", 0.0 if not j else 0.05)
        top = [rng.uniform(-0.07, 0.07) * h for _ in range(n)]
        m = rng.uniform(0.42, 0.62)
        mid = [lerp(dz[i], top[i], m) + rng.uniform(-0.08, 0.08) * h for i in range(n)]
        ring(z + h * m, lerp(rx0, rx1, m), lerp(ry0, ry1, m), mid, "wall", 0.07, rng.uniform(0.98, 1.08))
        ring(z + h, rx1, ry1, top, "wall", 0.05)
        z += h
        dz = top
        if capped:
            t = min(3.2, max(0.9, min(rx1, ry1) * 0.13))
            ring(z - t * 0.3, rx1, ry1, dz, "under", 0.0, 1.09)
            ring(z + t * 0.8, rx1, ry1, dz, "capside", 0.0, 1.07)
            ring(z + t * 1.25, rx1, ry1, dz, "captop", 0.0, 0.88)
            z += t * 1.25
    last = rings[-1][0]
    apex = Vector((sum(q.x for q in last) / n, sum(q.y for q in last) / n, max(q.z for q in last) + peak))
    apex = clip(apex) if clip else apex

    def face(pts, kind, i, zr):
        nv = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        if nv.length < 1e-6:
            return
        nv.normalize()
        c = sum(pts, Vector()) / 3
        pal = ccol[i % n]
        tint = rng.uniform(0.92, 1.08) * (0.90 + 0.18 * zr)
        if kind in ("capside", "captop", "apexcap"):
            col, tint = (cap[1] if nv.z > 0.45 else cap[0]), rng.uniform(0.97, 1.03)
        elif kind == "under":
            col = cap[2]
        else:
            col = pal[1] if nv.z > 0.55 else (pal[2] if nv.z < -0.4 else pal[0])
        p.poly(pts, col, c - nv * 0.5, tint=tint)

    for j in range(len(rings) - 1):
        a, (b, kind) = rings[j][0], rings[j + 1]
        zr = min(1.0, (sum(q.z for q in b) / n - z0) / max(total, 1))
        for i in range(n):
            m = (i + 1) % n
            if (i + j) % 2:
                face([a[i], a[m], b[m]], kind, i, zr), face([a[i], b[m], b[i]], kind, i, zr)
            else:
                face([a[i], a[m], b[i]], kind, i, zr), face([a[m], b[m], b[i]], kind, i, zr)
    bottom = rings[0][0]
    centre = sum(bottom, Vector()) / n
    for i in range(n):
        face([bottom[(i + 1) % n], bottom[i], centre], "wall", i, 0.0)
        face([last[i], last[(i + 1) % n], apex], "apexcap" if tiers[-1][5] else "ledge", i, 1.0)
    k.solid(p, start)


def rock(k, rng, x, y, w, h, capped=True, z0=0.0, lim=None, cols=None, cap=None):
    """One chunky fallen block with its snow cap."""
    lim = lim or (-1e4, 1e4, -1e4, 1e4, 1e4)
    start = len(k.body.faces)
    tp.boulder(k.body, x, y, z0, z0 + h, w / 2, w * 0.44, rng, lim, cols)
    k.solid(k.body, start)
    if capped:
        start = len(k.body.faces)
        if cap:
            pts = tn.ring(x, y, z0 + h * 0.86, w * 0.33, w * 0.29, 7, 0.3) + tn.ring(x, y, z0 + h * 1.06, w * 0.2, w * 0.17, 7, 0.3)
            tn.hull_part(k.body, pts, cap, rng, noise=0.02)
        else:
            tp.snow(k.body, x, y, z0 + h * 0.9, w * 0.32, w * 0.27, h * 0.16, rng, None, h * 0.07, 7)
        k.solid(k.body, start)


def back_face(p, outline, y, cols, tint=1.0):
    """tp.plate has no back: close it where the back can be seen."""
    cx, cz = sum(q[0] for q in outline) / len(outline), sum(q[1] for q in outline) / len(outline)
    p.poly([(x, y, z) for x, z in outline], cols[0], Vector((cx, y - 1, cz)), tint=tint)


def beam(p, a, b, w, y0, y1, cols, tint=1.0):
    """Flat bar from a = (x, z) to b on a wall facing -Y, between the planes y1 (front) and y0."""
    ax, az, bx, bz = *a, *b
    ln = math.hypot(bx - ax, bz - az)
    ox, oz = -(bz - az) / ln * w / 2, (bx - ax) / ln * w / 2
    outline = [(ax - ox, az - oz), (bx - ox, bz - oz), (bx + ox, bz + oz), (ax + ox, az + oz)]
    tp.plate(p, outline, y0, y1, cols, min(0.25, w * 0.2), tint)
    back_face(p, outline, y0, cols, tint)


# ------------------------------------------------------------------ crags
def build_brow(rng):
    """150-wide overhanging ridge: a row of fused columns, narrow at the foot and leaning out to -y."""
    k = Set_()
    for x, y, h, r, ry in ((-62, 28, 36, 19, 19), (-41, 24, 46, 21, 22), (-17, 25, 55, 22, 24), (8, 27, 44, 21, 22),
                           (31, 23, 50, 21, 23), (52, 27, 37, 20, 20), (68, 30, 27, 15, 17)):
        a = h * 0.42
        crag(k, rng, x, y + 4, [(a, r * 0.62, ry * 0.55, r, ry, True), (h - a - 6, r * 0.82, ry * 0.78, r * 0.55, ry * 0.5, True)],
             n=12, lean=(rng.uniform(-3, 3), -13), peak=4)
    for x, y, w, h in ((-70, 26, 17, 12), (70, 22, 15, 9), (-28, 40, 22, 17), (20, 41, 24, 15)):
        rock(k, rng, x, y, w, h)
    return k


def build_flank_a(rng):
    """Tall buttress leaning back in terraces, with two lower shoulders."""
    k = Set_()
    crag(k, rng, 0, -2, [(34, 31, 27, 27, 23, True), (34, 24, 20, 20, 16, True), (30, 17, 14, 13, 11, True), (16, 11, 9, 4, 4, True)],
         n=16, lean=(3, 14), peak=7)
    crag(k, rng, -29, 2, [(30, 19, 20, 15, 16, True), (26, 12, 13, 7, 8, True)], n=11, lean=(3, 6), peak=6)
    crag(k, rng, 30, 0, [(24, 19, 21, 16, 17, True), (22, 13, 14, 11, 11, True), (20, 8, 9, 4, 5, True)], n=11, lean=(-4, 8), peak=7)
    crag(k, rng, 9, -27, [(20, 14, 12, 10, 9, True), (14, 7, 6, 3, 3, True)], n=9, lean=(0, 4), peak=4)
    for x, y, w, h in ((-22, -28, 17, 13), (33, -23, 13, 9), (-40, -14, 13, 10)):
        rock(k, rng, x, y, w, h)
    return k


def build_flank_b(rng):
    """Split head: two summits of different height over one foot."""
    k = Set_()
    crag(k, rng, 0, 3, [(34, 33, 23, 28, 20, True)], n=18, lean=(0, 3), peak=3)
    crag(k, rng, -16, 2, [(44, 21, 22, 18, 18, False), (24, 18, 17, 15, 14, True), (22, 12, 11, 8, 8, True), (10, 7, 7, 3, 3, True)],
         n=13, lean=(-3, 8), peak=6)
    crag(k, rng, 19, 5, [(38, 18, 20, 15, 16, True), (24, 13, 13, 10, 10, True), (14, 7, 7, 3, 3, True)], n=11, lean=(4, 7), peak=5)
    crag(k, rng, 2, -20, [(18, 15, 13, 11, 9, True), (12, 7, 6, 4, 4, True)], n=9, lean=(0, 4), peak=3)
    for x, y, w, h in ((-31, -20, 15, 11), (29, -18, 14, 12), (18, -28, 9, 7)):
        rock(k, rng, x, y, w, h)
    return k


def build_shoulder(rng):
    """Broad stepped shoulder between two facade tiers."""
    k = Set_()
    crag(k, rng, -2, 12, [(24, 33, 24, 30, 21, True), (22, 25, 18, 21, 15, True), (20, 17, 13, 9, 8, True)], n=16, lean=(-4, 4), peak=6)
    crag(k, rng, 22, 10, [(20, 14, 18, 12, 15, True), (18, 9, 11, 6, 7, True)], n=10, lean=(1, 4), peak=5)
    crag(k, rng, -26, 8, [(16, 11, 15, 9, 12, True), (14, 7, 9, 3, 5, True)], n=9, peak=4)
    crag(k, rng, 6, -5, [(14, 14, 10, 11, 8, True)], n=9, peak=3)
    for x, y, w, h in ((-18, -8, 11, 8), (27, -6, 9, 7)):
        rock(k, rng, x, y, w, h)
    return k


def build_talus(rng):
    """Scree tongue: one low fan that carries fallen blocks, largest at the back."""
    k = Set_()
    crag(k, rng, -4, 2, [(3.0, 21, 12, 17, 9, False)], n=16, flute=0.16, peak=1.2)
    for x, y, w, h, capped in ((-12, 3, 14, 13, True), (3, 4, 15, 15, True), (13, 1, 10, 10, True), (-3, -4, 9, 8, True), (-18, -4, 7, 5.5, False),
                               (9, -7, 7, 5, False), (-9, -9, 6, 4, False), (2, -10, 4.2, 3, False), (18, -6, 5, 3.6, False),
                               (-19, 5, 8, 8, True), (14, 7, 8, 9, True), (-4, 9, 7, 7, False)):
        rock(k, rng, x, y, w, h, capped, z0=0.6 if h > 6 else 0.0)
    return k


def build_postern(rng):
    """Cliff with the side door: two flanking buttresses, a rock mass over the lintel, masonry frame and a dark passage wall."""
    k = Set_()

    def left(q):
        q.x = min(q.x, -6.7)
        return q

    def right(q):
        q.x = max(q.x, 6.7)
        return q

    def over(q):
        q.z, q.y = max(q.z, 14.6), max(q.y, -8.0)
        return q

    def behind(q):
        q.y = max(q.y, 1.7)
        return q
    crag(k, rng, -13, 1, [(20, 11, 12, 10, 11, True), (18, 9, 10, 7.5, 8, True), (16, 6, 7, 2.5, 3, True)], n=12, lean=(2, 2), clip=left, peak=3)
    crag(k, rng, 14, 1, [(17, 11, 12, 10, 11, True), (16, 9, 9, 7, 7, True), (12, 6, 6, 3, 3, True)], n=12, lean=(-1, 3), clip=right, peak=3)
    crag(k, rng, 0, 3, [(17, 13, 10, 12, 9, True), (15, 9, 8, 7, 6, True), (10, 6, 5, 2, 2, True)], z0=14.6, n=13, clip=over, peak=3)
    crag(k, rng, 0, 7, [(16, 12, 6, 12, 6, False)], n=10, clip=behind, peak=1, cols=[tp.DARK])
    crag(k, rng, -18, -6, [(9, 6, 5.5, 4.5, 4, True)], n=8, clip=left, peak=1.5)
    rock(k, rng, 18, -7, 9, 7, lim=(7.0, 30, -12.4, 10, 1e4))
    p = k.body
    k.glow(0, -2.5, 11.0, 7.0, 0.8)
    for s in (-1, 1):
        for i, (z0, z1) in enumerate(((0.0, 2.4), (2.4, 5.2), (5.2, 8.0), (8.0, 10.8), (10.8, 12.4))):
            a, b = sorted((s * 5.2, s * (6.9 if i % 2 else 6.5)))
            tp.cbox(p, a, b, -1.6, 1.6, z0 + 0.04, z1 - 0.04, tp.STONES[i % 5], 0.2)
    tp.cbox(p, -7.2, 7.2, -1.8, 1.6, 12.4, 14.0, tp.PALE, 0.25)
    tp.cbox(p, -6.6, 6.6, -1.9, -1.4, 14.0, 14.7, tp.GOLD, 0.12)
    tp.diamond(p, 0, 13.2, 0.75, -1.85)
    tp.plate(p, [(-5.3, 0.0), (5.3, 0.0), (5.3, 12.5), (-5.3, 12.5)], 2.4, 1.5, tp.DARK)      # the door wall behind the passage
    for x in (-3.2, -1.1, 1.0, 3.1):
        tp.plate(p, [(x - 0.98, 0.0), (x + 0.98, 0.0), (x + 0.98, 10.2), (x - 0.98, 10.2)], 1.6, 1.3, tp.WOOD[int(abs(x)) % 3], 0.12, sides=False)
    for z in (2.4, 8.0):
        tp.plate(p, [(-4.3, z), (4.3, z), (4.3, z + 0.6), (-4.3, z + 0.6)], 1.3, 1.1, tp.IRON, 0.08)
    tp.cbox(p, -8.2, -7.6, -9.4, -5.0, 10.9, 11.2, tp.IRON, 0.08)
    tp.lantern(k, -7.9, -9.4, 11.2, 0.9)
    return k


# ------------------------------------------------------------------ masonry modules
def build_turret(rng):
    """Half-octagonal engaged turret: coursed stones, lit slits, gold string courses, corbelled fighting top, slate roof."""
    k = Set_()
    p = k.body
    K = math.tan(math.radians(22.5))
    back = 2.0

    def half(r, z):
        return [Vector((x, y, z)) for x, y in ((-r, back), (-r, -r * K), (-r * K, -r), (r * K, -r), (r, -r * K), (r, back))]

    def prism(r0, r1, z0, z1, cols, tint=1.0):
        start = len(p.faces)
        p.solid(half(r0, z0), half(r1, z1), cols, hint=Vector((0, -2, (z0 + z1) / 2)), tint=tint)
        k.solid(p, start)

    def courses(r, zs, windows=()):
        for deg in (-90, -45, 0, 45, 90):
            k.place(tp.turn(deg))
            x0, x1 = -r * K, r * K
            if deg == 90:
                x1 = back
            if deg == -90:
                x0 = -back
            ws = [w for w in windows if w[0] == deg]

            def skip(a, b, z0, z1, ws=ws):
                return any(z1 > wz - 0.9 and z0 < wz + wh + 0.8 and a < 1.7 and b > -1.7 for _, wz, wh in ws)
            for z0, z1 in zip(zs, zs[1:]):
                if ws and any(z1 > wz - 0.9 and z0 < wz + wh + 0.8 for _, wz, wh in ws):
                    for a, b in ((x0 + 0.05, -1.75), (1.75, x1 - 0.05)):
                        if b - a > 0.8:
                            tp.plate(p, [(a, z0 + 0.05), (b, z0 + 0.05), (b, z1 - 0.05), (a, z1 - 0.05)], -r + 0.4, -r, rng.choice(tp.STONES), 0.16, sides=False)
                    continue
                tp.masonry(p, x0 + 0.05, x1 - 0.05, [z0, z1], -r, rng, 2.6, 4.2, skip, 0.18)
            for _, wz, wh in ws:
                tp.window(k, p, 0, wz, 1.5, wh, -r + 0.25)
        k.place(Matrix.Identity(4))

    for x in (-6.0, 0.0, 6.0):
        k.glow(x, -10.0, 34.0, 5.0, 0.7, light=(x == 0))
    prism(10.45, 10.0, 0.0, 3.6, tp.ROCKS[0])
    prism(8.45, 8.45, 3.6, 25.8, tp.SHELL)
    courses(8.75, [3.6, 6.4, 9.2, 12.0, 14.8, 17.6, 20.4, 23.2, 25.8], windows=[(0, 10.0, 7.0), (-45, 13.0, 6.0), (45, 13.0, 6.0)])
    prism(9.3, 9.3, 25.8, 27.4, tp.GOLD)
    prism(7.85, 7.85, 27.4, 47.0, tp.SHELL)
    courses(8.15, [27.4, 30.2, 33.0, 35.8, 38.6, 41.4, 44.2, 47.0], windows=[(0, 33.0, 6.5), (-45, 30.6, 5.5), (45, 30.6, 5.5)])
    prism(8.3, 9.9, 47.0, 50.4, tp.STONES[1])
    prism(10.1, 10.1, 50.4, 51.4, tp.GOLD)
    prism(9.7, 9.7, 51.4, 57.0, tp.STONES[0])
    courses(9.9, [51.6, 54.2, 56.8])
    for deg in (-90, -45, 0, 45, 90):
        k.place(tp.turn(deg))
        tp.diamond(p, 0, 54.2, 1.6, -10.22)
        tp.cbox(p, -2.1, 2.1, -10.15, -8.2, 57.0, 60.4, rng.choice(tp.STONES), 0.25, bottom=False)
        tp.snow(p, 0, -9.15, 60.3, 2.2, 1.0, 0.9, rng, (-2.25, 2.25, -10.3, -8.0, 62.0), 0.3, 7)
    k.place(Matrix.Identity(4))
    for z, r in ((3.6, 9.4),):
        for x, y in ((-7.0, -7.0), (6.2, -7.8)):
            rock(k, rng, x, y, 4.2, 3.4, lim=(-10.45, 10.45, -10.45, 2.0, 1e4), z0=1.6)
    prism(7.9, 7.9, 57.0, 58.4, tp.GOLD)
    start = len(p.faces)
    base, mid = half(7.7, 58.4), half(5.0, 63.6)
    p.solid(base, mid, tp.SLATE, hint=Vector((0, -1, 60)), caps=False)
    tip = Vector((0, -0.6, 70.4))
    p.solid(mid, tip, tp.SLATE, hint=Vector((0, -1, 63)), apex=True, caps=False, tint=1.12)
    k.solid(p, start)
    tp.snow(p, 0, -0.9, 66.6, 2.3, 2.1, 1.0, rng, None, 0.8, 8, 0.35)
    tp.cbox(p, -0.5, 0.5, -1.1, -0.1, 69.6, 72.0, tp.GOLD, 0.2)
    return k


def build_ledge(rng):
    """24-long battlement piece: corbels, string slab with the walk on top, parapet with three merlons under snow."""
    k = Set_()
    p = k.body
    for i in range(6):
        x = -10 + i * 4
        start = len(p.faces)
        pts = [Vector((x + sx * 0.7, y, 0.0)) for sx in (-1, 1) for y in (-1.0, 0.4)]
        pts += [Vector((x + sx * 1.0, y, 3.4)) for sx in (-1, 1) for y in (-3.6, 0.4)]
        pts += [Vector((x + sx * 1.0, -3.6, 2.0)) for sx in (-1, 1)]
        tn.hull_part(p, pts, tp.STONES[3], rng, noise=0.03)
        k.solid(p, start)
    start = len(p.faces)
    tp.cbox(p, -12, 12, -3.6, 4.0, 3.2, 5.2, tp.STONES[2], 0.25)
    k.solid(p, start)
    tp.cbox(p, -12, 12, -4.0, -3.5, 3.4, 4.3, tp.GOLD, 0.15)
    start = len(p.faces)
    tp.cbox(p, -12, 12, -3.3, -1.7, 5.2, 8.4, tp.SHELL, 0.1)
    k.solid(p, start)
    tp.masonry(p, -12, 12, [5.2, 8.4], -3.7, rng, 3.4, 5.0, None, 0.2)
    for x in (-8, 0, 8):
        start = len(p.faces)
        tp.cbox(p, x - 2.7, x + 2.7, -3.9, -1.5, 8.4, 11.8, rng.choice(tp.STONES), 0.35)
        k.solid(p, start)
        tp.diamond(p, x, 10.1, 0.95, -3.9)
        tp.snow(p, x, -2.7, 11.75, 2.6, 1.25, 1.65, rng, (x - 2.8, x + 2.8, -4.0, -1.3, 13.4), 0.35, 8)
    for x in (-4, 4):
        tp.snow(p, x, -2.6, 8.4, 1.1, 0.9, 0.55, rng, (x - 1.2, x + 1.2, -3.8, -1.6, 9.4), 0.2, 6)
    return k


def build_gable(rng):
    """52 x 52 crown gable: stepped coursed front, gold copings with snow, lit diamond window, two lancets, hammer crest."""
    k = Set_()
    p = k.body
    start = len(p.faces)
    tp.plate(p, [(-26, 0), (26, 0), (26, 29), (-26, 29)], 6.0, 0.0, tp.STONES[1])
    tp.plate(p, [(-19, 29), (19, 29), (19, 34), (0, 48), (-19, 34)], 6.0, 0.0, tp.STONES[1])
    back_face(p, [(-26, 0), (26, 0), (26, 29), (-26, 29)], 6.0, tp.STONES[1])
    back_face(p, [(-19, 29), (19, 29), (19, 34), (0, 48), (-19, 34)], 6.0, tp.STONES[1])
    k.solid(p, start)
    k.glow(0, -3.0, 24.0, 14.0, 0.8)
    for x in (-19.0, 19.0):
        k.glow(x, -2.0, 12.0, 7.0, 0.7, light=False)

    def skip(a, b, z0, z1):
        c = (a + b) / 2
        return (z1 > 13.0 and z0 < 37.0 and a < 11.0 and b > -11.0) or (z1 > 2.0 and z0 < 16.0 and a < abs(c) + 9 and abs(abs(c) - 19) < 4.6)
    zs = [2.4 + 2.66 * i for i in range(11)]                              # up to 29.0
    tp.masonry(p, -25.9, 25.9, zs, -0.35, rng, 3.6, 5.6, skip, 0.2)
    for z0, z1 in ((29.0, 31.5), (31.5, 34.0), (34.0, 36.6), (36.6, 39.2), (39.2, 41.8)):
        half = min(18.9, 19.0 * (48.0 - z1) / 14.0)
        tp.masonry(p, -half, half, [z0, z1], -0.35, rng, 3.4, 5.0, skip, 0.18)
    tp.masonry(p, -25.9, 25.9, [0.0, 2.4], -0.8, rng, 4.2, 6.2, None, 0.35)
    outline = [(-26, 29), (-19, 29), (-19, 34), (0, 48), (19, 34), (19, 29), (26, 29)]
    for i, (a, b) in enumerate(zip(outline, outline[1:])):                     # alternating depths: no coplanar overlaps at the joints
        beam(p, a, b, 1.6, 4.0 - 0.07 * (i % 2), -1.6 - 0.09 * (i % 2), tp.PALE)
        beam(p, (a[0], a[1] - 1.05), (b[0], b[1] - 1.05), 0.6, 0.0, -2.0 - 0.12 * (i % 2), tp.GOLD)
    for s in (-1, 1):
        for x, z in ((s * 22.6, 29.7), (s * 15.5, 37.3), (s * 8.0, 42.8)):
            tp.snow(p, x, 1.0, z, 3.6, 2.6, 1.3, rng, None, 0.5, 8)
        a, b = sorted((s * 26.0, s * 21.0))                                 # pinnacles
        tp.cbox(p, a, b, -1.9, 5.0, 29.0, 34.4, tp.STONES[0], 0.4)
        start = len(p.faces)
        p.solid(tn.rect(s * 23.5, 1.5, 34.4, 2.3, 3.0), Vector((s * 23.5, 1.5, 39.0)), tp.SLATE, apex=True)
        k.solid(p, start)
        tp.window(k, p, s * 19.0, 6.0, 4.0, 8.5, -0.7)
        tp.cbox(p, *sorted((s * 25.95, s * 23.6)), -1.5, 0.2, 0.0, 29.0, tp.STONES[2], 0.3)
    cz, r = 24.5, 9.0

    def dia(q):
        return [(0, cz - q * 1.12), (q, cz), (0, cz + q * 1.12), (-q, cz)]
    tp.plate(p, dia(r + 1.8), 0.6, -1.1, tp.PALE, 0.4)
    tp.plate(p, dia(r + 0.5), -0.6, -1.35, tp.GOLD, 0.2, sides=False)
    tp.plate(k.neon, dia(r - 0.5), -1.0, -1.5, (tp.AMBER,) * 3, sides=False)
    for s in (-1, 1):
        beam(p, (-r / 2, cz - s * r * 0.56), (r / 2, cz + s * r * 0.56), 0.8, -1.0, -1.75, tp.STONES[4])
    beam(p, (0, cz - r * 1.05), (0, cz + r * 1.05), 0.7, -1.0, -1.7, tp.STONES[4])
    tp.plate(p, [(-3.4, 36.4), (3.4, 36.4), (3.4, 41.0), (0, 43.6), (-3.4, 41.0)], 0.0, -1.2, tp.NAVY, 0.25)
    tp.hammers(p, 0, 39.6, 2.3, -1.4)
    tp.frieze(p, -12.0, 12.0, 3.4, 10.4, -0.9, rng, 8.0)
    tp.cbox(p, -2.2, 2.2, -1.9, 4.0, 46.0, 49.6, tp.STONES[0], 0.4)
    tp.snow(p, 0, 1.0, 49.5, 2.4, 2.8, 1.2, rng, None, 0.4, 8)
    tp.cbox(p, -0.5, 0.5, 0.0, 1.0, 50.0, 51.975, tp.GOLD, 0.2)
    return k


# ------------------------------------------------------------------ catalogue
def cfg(fn, key, seed, cat, sub, summary, tags, replaces, ground, **kw):
    return dict(fn=fn, key=key, seed=seed, cat=cat, sub=sub, realm="dwarf", summary=summary, tags=tags, replaces=replaces, ground=ground, **kw)


ASSETS = {}
for _key, _fn, _old, _seed, _sum, _tags, _ground in (
    ("crag-brow", build_brow, "rock-brow", 2101, "Toy crag brow: 161-stud overhanging rock ridge of fused fluted columns with thick snow caps, closes a dwarf facade at the top.",
     ["brow", "overhang"], "above the upper facade tier, pivot on the wall face"),
    ("crag-flank-a", build_flank_a, "rock-flank-a", 2102, "Toy crag flank A: 130-stud tall rock buttress leaning back in snowy terraces with two lower shoulders.",
     ["flank", "cliff"], "ground beside a facade"),
    ("crag-flank-b", build_flank_b, "rock-flank-b", 2103, "Toy crag flank B: 109-stud rock buttress with a split head of two snowy summits over one foot.",
     ["flank", "cliff"], "ground beside a facade"),
    ("crag-shoulder", build_shoulder, "rock-shoulder", 2104, "Toy crag shoulder: 73 x 76 stud broad stepped rock shoulder with snow ledges between facade tiers.",
     ["shoulder"], "steps between facade tiers"),
    ("crag-talus", build_talus, "rock-talus", 2105, "Toy crag talus: low scree fan carrying chunky fallen blocks, some snow-capped, 47 x 26 studs.",
     ["talus", "boulders", "scree"], "foot of cliffs and terrace corners"),
    ("crag-postern", build_postern, "rock-postern", 2106, "Toy crag postern: 62-stud rock cliff around a 10 x 12 side door with a masonry frame, gold trim, a dark plank door wall and a lantern.",
     ["postern", "door", "cliff"], "in front of the side door, pivot at the door centre on the floor"),
):
    ASSETS[f"env-toypeak-{_key}"] = cfg(_fn, _key, _seed, "rock", "mountain", _sum, _tags, f"env-dwarfkit-{_old}", _ground)
for _key, _fn, _old, _seed, _sum, _tags, _ground, _sub in (
    ("turret-a", build_turret, "turret", 2111, "Toy engaged turret: 72-stud half-octagonal masonry tower with lit slits, gold string courses, a snow-capped fighting top and a slate roof.",
     ["turret", "tower", "masonry", "slate"], "on the facade wall face", "tower"),
    ("battlement-ledge-a", build_ledge, "battlement-ledge", 2112, "Toy battlement ledge: 24-stud corbelled walk with a coursed parapet, three merlons with snow and gold diamonds; repeats end to end.",
     ["battlement", "parapet", "masonry", "modular"], "along the edge of a facade tier", "wall"),
    ("crown-gable-a", build_gable, "crown-gable", 2113, "Toy crown gable: 52 x 52 stud stepped masonry gable with a lit diamond window, two lancets, gold copings, snow and the hammer crest.",
     ["gable", "crown", "masonry", "window"], "centre top of a facade", "gable"),
):
    ASSETS[f"env-toypeak-{_key}"] = cfg(_fn, _key, _seed, "structure", _sub, _sum, _tags, f"env-dwarfkit-{_old}", _ground)


# ------------------------------------------------------------------ fit, checks
def parts_of(kit):
    return [part for part in (kit.body, kit.trim, kit.neon) if part.faces]


def fit_bounds(kit, aid, lo, hi, keep=None):
    """Move the outer vertices so that the bounds are exactly lo..hi. keep = per axis (a, b): values inside stay (openings)."""
    verts = {id(q): q for part in kit.all_parts() for pts, _ in part.faces for q in pts}
    for ax in range(3):
        cur0, cur1 = min(q[ax] for q in verts.values()), max(q[ax] for q in verts.values())
        if keep:
            a, b = keep[ax]
        else:
            a = b = 0.0 if ax == 2 else (cur0 + cur1) / 2
        want0, want1 = lo[ax], hi[ax]
        if not keep and ax != 2:
            for q in verts.values():
                q[ax] = want0 + (q[ax] - cur0) * (want1 - want0) / (cur1 - cur0)
            continue
        for q in verts.values():
            v = q[ax]
            if v > b and cur1 > b:
                q[ax] = b + (v - b) * (want1 - b) / (cur1 - b)
            elif v < a and cur0 < a:
                q[ax] = a + (v - a) * (want0 - a) / (cur0 - a)
    del aid


def tri_box(tri, lo, hi):
    """Separating axis test of one triangle against an open box."""
    c = [(lo[i] + hi[i]) / 2 for i in range(3)]
    h = [(hi[i] - lo[i]) / 2 - 1e-3 for i in range(3)]
    v = [Vector((q[0] - c[0], q[1] - c[1], q[2] - c[2])) for q in tri]
    for i in range(3):
        if min(q[i] for q in v) > h[i] or max(q[i] for q in v) < -h[i]:
            return False
    edges = [v[1] - v[0], v[2] - v[1], v[0] - v[2]]
    axes = [Vector(a).cross(e) for a in ((1, 0, 0), (0, 1, 0), (0, 0, 1)) for e in edges]
    axes.append(edges[0].cross(edges[1]))
    for a in axes:
        if a.length < 1e-9:
            continue
        d = [q.dot(a) for q in v]
        r = sum(h[i] * abs(a[i]) for i in range(3))
        if min(d) > r or max(d) < -r:
            return False
    return True


def triangles(faces):
    return [(pts[0], pts[i], pts[i + 1]) for pts in faces for i in range(1, len(pts) - 1)]


def obstructions(kit, lo, hi, extra=()):
    """Number of visual triangles that enter the box, plus sample points of the box that lie inside a closed solid."""
    faces = [pts for part in kit.all_parts() for pts, _ in part.faces] + [f for s in extra for f in s]
    crossing = sum(1 for t in triangles(faces) if tri_box(t, lo, hi))
    inside = 0
    trees = []
    for solid in [*kit.solids, *extra]:
        tris = triangles(solid)
        verts = [q for t in tris for q in t]
        trees.append(BVHTree.FromPolygons(verts, [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(tris))]))
    ray = Vector((0.0137, 0.0071, 1.0)).normalized()
    for fx in (0.2, 0.5, 0.8):
        for fy in (0.2, 0.5, 0.8):
            for fz in (0.2, 0.5, 0.8):
                q = Vector((lerp(lo[0], hi[0], fx), lerp(lo[1], hi[1], fy), lerp(lo[2], hi[2], fz)))
                for tree in trees:
                    hits, o = 0, q
                    while True:
                        loc = tree.ray_cast(o, ray)[0]
                        if loc is None:
                            break
                        hits, o = hits + 1, loc + ray * 1e-4
                    if hits % 2:
                        inside += 1
                        break
    return crossing, inside


def box_faces(lo, hi):
    v = [Vector((x, y, z)) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]
    return [[v[i] for i in f] for f in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))]


def clearance(aid, kit, volumes):
    out = []
    for name, c, s in volumes:
        lo = [c[i] - s[i] / 2 for i in range(3)]
        hi = [c[i] + s[i] / 2 for i in range(3)]
        crossing, inside = obstructions(kit, lo, hi)
        if crossing or inside:
            raise SystemExit(f"{aid}: {name} is obstructed by the visual mesh ({crossing} triangles, {inside} inside points)")
        # negative controls: a block standing in the middle, and a solid that swallows the whole volume, must both be reported
        mid = [(lo[i] + hi[i]) / 2 for i in range(3)]
        block = obstructions(kit, lo, hi, [box_faces([m - 1 for m in mid], [m + 1 for m in mid])])
        shell = obstructions(kit, lo, hi, [box_faces([v - 3 for v in lo], [v + 3 for v in hi])])
        if not block[0] or not shell[1]:
            raise SystemExit(f"{aid}: negative control for {name} did not fail")
        out.append({"name": name, "centerStuds": [round(v, 2) for v in c], "sizeStuds": [round(v, 2) for v in s], "blockedBy": [],
                    "visualTriangles": 0, "negativeControl": {"blockTriangles": block[0], "enclosedPoints": shell[1]}})
    return out


def coverage(kit, boxes, rng):
    """Share of the visible non-glow surface within MARGIN of a proxy box (method of surprises_trim.collision_analysis)."""
    tot = near = 0.0
    for part in (kit.body, kit.trim):
        for part_faces in [part.faces]:
            for a, b, c in triangles([pts for pts, _ in part_faces]):
                area = (b - a).cross(c - a).length / 2
                if area < 1e-4:
                    continue
                n = max(1, min(40, round(area / 2)))
                for _ in range(n):
                    r1, r2 = rng.random(), rng.random()
                    if r1 + r2 > 1:
                        r1, r2 = 1 - r1, 1 - r2
                    q = a + (b - a) * r1 + (c - a) * r2
                    tot += area / n
                    if any(all(ce[i] - s[i] / 2 - MARGIN <= q[i] <= ce[i] + s[i] / 2 + MARGIN for i in range(3)) for _n, ce, s in boxes):
                        near += area / n
    return near / tot if tot else 1.0


# ------------------------------------------------------------------ output
def export_collision(aid, boxes):
    """COL boxes in their own collection (hidden from render and from `assets prepare`) and as <id>-collision.glb."""
    coll = bpy.data.collections.new(f"{aid} | collision")
    bpy.context.scene.collection.children.link(coll)
    bpy.ops.object.select_all(action="DESELECT")
    objs = []
    for name, c, s in boxes:
        me = bpy.data.meshes.new(f"COL {name}")
        faces = box_faces([c[i] - s[i] / 2 for i in range(3)], [c[i] + s[i] / 2 for i in range(3)])
        verts = [q for f in faces for q in f]
        me.from_pydata(verts, [], [list(range(4 * i, 4 * i + 4)) for i in range(6)])
        o = bpy.data.objects.new(f"COL {name}", me)
        coll.objects.link(o)
        o.select_set(True)
        objs.append(o)
    path = REPO / "assets" / "export" / f"{aid}-collision.glb"
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_materials="NONE")
    for o in objs:
        o.hide_render = True
        o.hide_set(True)


def spec_for(aid, c, kit, objs, boxes, extra):
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    modules = []
    for o, (name, part) in zip(objs, kit.meshes(aid)):
        a, b = tn.bounds(o)
        lo, hi = Vector(map(min, lo, a)), Vector(map(max, hi, b))
        n = part.tris()
        if n > CAP:
            raise SystemExit(f"{name}: {n} triangles exceed {CAP}")
        if max(b[i] - a[i] for i in range(3)) > 2048:
            raise SystemExit(f"{name}: mesh larger than 2048 studs")
        role = "neon" if part.neon else extra.get("role", "visual")
        modules.append({"name": name, "role": role, "triangles": n, "materials": [tp.NEON_MATERIAL if part.neon else tn.MATERIAL],
                        "note": "glowing parts; set the Neon material in Studio" if part.neon else "same origin as the other meshes of the asset",
                        "extentStuds": [round(b[i] - a[i], 3) for i in range(3)]})
    proxies = [{"name": f"COL {n}", "module": "mesh", "fidelity": "Box", "centerStuds": [round(v, 2) for v in ce], "sizeStuds": [round(v, 2) for v in s]}
               for n, ce, s in boxes]
    spec = {
        "id": aid, "category": "environment", "subcategory": c["sub"], "realm": c["realm"], "description": c["summary"],
        "maxTriangles": CAP * len(modules), "maxTrianglesPerMesh": CAP, "budgetBasis": "at most 3000 triangles per mesh (task brief)",
        "dimensions": [round(hi[i] - lo[i], 3) for i in range(3)], "boundsStuds": {"min": [round(v, 3) for v in lo], "max": [round(v, 3) for v in hi]},
        "units": "studs (1 Blender unit = 1 stud; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer reads 1 file unit as 1 stud.",
        "scale": {"authoredIn": "studs", "scaledByOnSave": 1.0},
        "pivot": f"same as the replaced model {c['replaces']}: {c['ground']}",
        "front": "-Y in Blender (+Z in glTF); static geometry, anchored",
        "replaces": c["replaces"], "modules": modules,
        "collision": {"export": f"assets/export/{aid}-collision.glb" if boxes else None, "proxies": proxies,
                      "note": "same Box proxies as the replaced model; visual meshes CanCollide = false" if boxes else "none by design: distant silhouette outside the playable area"},
        "materials": sorted({m for q in modules for m in q["materials"]}), "lights": kit.lights,
        "textures": {"convention": "none: white material, colour as the vertex attribute Col (sRGB, written as COLOR_0)",
                     "vertexColour": "Col (corner domain): palette colour x baked light from the face normal x tint", "alpha": "none",
                     "provenance": f"procedural: {GENERATOR} from fixed seeds; no concept board, photo or external mesh copied or embedded",
                     "license": LICENCE, "studioStatus": "not uploaded; vertex-colour use in Studio unverified"},
        "source": f"assets/source/{aid}.blend", "generator": GENERATOR, "provenance": "procedural (generated from code; no third-party meshes or textures)", "license": LICENCE,
        "reuseDecision": "builders and palettes of tools/gen/toy_peak_landscape.py and toy_nature.py imported unchanged; no external asset or dependency",
        "approval": "preview candidate - not imported, not uploaded, not checked in Roblox Studio",
        "notes": "Toy-style replacement, see docs/maps/TOY-REPLACEMENTS.md.",
    }
    spec.update(extra.get("spec", {}))
    return spec


def sidecar_for(aid, c):
    return {
        "id": aid, "summary": c["summary"], "category": c["cat"], "realms": [c["realm"]], "tags": sorted({"toy", "replacement", "peak", *c["tags"]}), "ids": [],
        "placement": {"ground": c["ground"], "maxSlopeDeg": 0, "clearanceStuds": 0},
        "notes": f"Own work (procedural, {GENERATOR}); replaces {c['replaces']}, see docs/maps/TOY-REPLACEMENTS.md. Front, side, rear and three-quarter renders reviewed by the implementing agent on 2026-12-28; owner review pending. Not uploaded, not imported, not verified in Studio.",
    }


def emit(kit, aid):
    return tp.emit(kit, aid)


Set_.all_parts = lambda self: parts_of(self)


def build(aid):
    c = ASSETS[aid]
    rng = random.Random(c["seed"])
    kit = c["fn"](rng)
    extra = {}
    boxes = PROXIES.get(c["key"], [])
    if "post" in c:
        extra = c["post"](aid, c, kit)
        boxes = extra.get("boxes", boxes)
    else:
        lo, hi = BOUNDS[c["key"]]
        keep = ((-7.0, 7.0), (-2.0, 2.5), (0.0, 15.0)) if c["key"] == "crag-postern" else None
        fit_bounds(kit, aid, lo, hi, keep)
    cleared = clearance(aid, kit, extra.get("clear", CLEAR.get(c["key"], [])))
    cover = coverage(kit, boxes, random.Random(aid)) if boxes else None
    for name, ce, s in boxes:                                                  # no proxy may stand in an opening
        for q in cleared:
            if all(ce[i] - s[i] / 2 < q["centerStuds"][i] + q["sizeStuds"][i] / 2 - 0.02 and ce[i] + s[i] / 2 > q["centerStuds"][i] - q["sizeStuds"][i] / 2 + 0.02 for i in range(3)):
                q["blockedBy"].append(f"COL {name}")
    if any(q["blockedBy"] for q in cleared):
        raise SystemExit(f"{aid}: proxy blocks an opening: {cleared}")
    objs = emit(kit, aid)
    spec = spec_for(aid, c, kit, objs, boxes, extra)
    if cleared:
        spec["visualClearance"] = cleared
    if boxes:
        spec["surfaceCoverage"] = round(cover, 3)
        export_collision(aid, boxes)
    if "finish" in extra:
        extra["finish"](spec, cleared, cover)
    bpy.ops.wm.save_as_mainfile(filepath=str(REPO / "assets" / "source" / f"{aid}.blend"), compress=True)
    tn.write_json(REPO / "assets" / "specs" / f"{aid}.json", spec)
    tn.write_json(REPO / "assets" / "catalog" / "models" / f"{aid}.json", sidecar_for(aid, c))
    print(aid, [m["triangles"] for m in spec["modules"]], spec["boundsStuds"], "coverage", cover and round(cover, 3))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(ASSETS))
        return
    for aid in argv[argv.index("--only") + 1].split(",") if "--only" in argv else ASSETS:
        build(aid)


if __name__ == "__main__":
    main()
