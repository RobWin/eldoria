"""Toy dwarf landscape kit (env-toydwarf-*): modular mountain-fortress landscape for the Dwarf realm, blocky low-poly.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_dwarf_landscape.py -- [--only id,id] [--list] [--json-only]
  mise exec -- node tools/scrub-blend-paths.mjs assets/source/env-toydwarf-*.blend
  mise exec -- node tools/assets.mjs prepare <id>
  mise exec -- blender ... --python tools/gen/toy_dwarf_landscape_render.py      (coloured previews, not committed)

Writes assets/source/<id>.blend, assets/specs/<id>.json and assets/catalog/models/<id>.json per asset; --json-only leaves the
.blend files alone (for changes of texts and fit data, never after a change of geometry).
Units: 1 = 1 stud, z up, front = -Y, pivot = bottom centre of the footprint. Fixed seeds, no clock.

Fit rules (asserted here, checked again from the specs in tests/toy-dwarf-landscape.test.mjs):
- cliff pieces: level height 16, back flat at y = +8. Their joining side faces hold exactly the vertices of SEAM, so any
  two pieces chain; stones and rocks stop EDGE studs short of a joining face, which reads as one more masonry joint.
- viaduct pieces: both ends hold exactly the vertices of VIADUCT_END.
- hall pillar: base, shaft and capital meet in PILLAR_END; parapets meet in PARAPET_END, their line is the cliff top edge.

Reuse: Part, hull_part, obox, ring, make_material and the vertex-colour technique come from toy_common.py (shared with the
env-toy-* nature kit). The private concept sheets were looked at only.
"""
from __future__ import annotations

import math
import random
import re
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_common as tn  # noqa: E402

REPO = tn.REPO
NEON_MATERIAL = "Toy | neon colour"
MESH_CAP = 3000
LEVEL = 16.0
BACK = 8.0
TUCK = 0.03                                                  # stones end this far below a flat module top, no coplanar faces
EDGE = 0.05
# Shared vertical seam of every cliff piece: (front y, z) from the ground to the top of one level.
SEAM = [(-6.4, 0.0), (-6.4, 2.2), (-5.9, 2.6), (-5.5, 6.5), (-5.7, 11.6), (-6.4, 12.1), (-6.4, 14.2), (-6.0, 14.6), (-6.0, 16.0)]
# Shared end section of the viaduct pieces: (y, z), closed polygon.
DECK_BED = 15.86
VIADUCT_END = [(-7.2, 0.0), (-7.2, 13.6), (-8.0, 14.4), (-8.0, 18.5), (-6.8, 18.5), (-6.8, DECK_BED),
               (6.8, DECK_BED), (6.8, 18.5), (8.0, 18.5), (8.0, 14.4), (7.2, 13.6), (7.2, 0.0)]

# ------------------------------------------------------------------ palettes (side, top, bottom), sRGB
STONES = [("#9C99AB", "#BAB7C8", "#666376"), ("#918EA1", "#AFACBE", "#5F5C6F"), ("#A8A5B5", "#C4C1D0", "#706D80"),
          ("#A19BA8", "#BEB8C4", "#6B6673"), ("#888599", "#A6A3B7", "#595669")]
PALE = ("#B2AFBE", "#CFCCDA", "#7D7A8B")
ROCKS = [("#8D8B9D", "#B9B7C9", "#5C5A6C"), ("#838195", "#ACAABD", "#555365"), ("#9997A7", "#C2C0CF", "#656374")]
SHELL = ("#5C5969", "#9592A3", "#413F4D")
DARK = ("#4A4858", "#605D70", "#363443")
GOLD = ("#DE9C2C", "#F6C251", "#A36C1D")
IRON = ("#403F4A", "#5D5C69", "#292831")
WOOD = [("#925A2C", "#AE7039", "#61391A"), ("#83501F", "#9F6432", "#573316"), ("#9E6533", "#B97A42", "#6A4120")]
NAVY = ("#2D4A86", "#3A5CA0", "#1D3058")
SNOW = ("#DEE9FD", "#FCFDFF", "#A6B7DB")
CRYSTAL = [("#2F86E6", "#7CC4FF", "#1D56AE"), ("#4BA3F5", "#A5DAFF", "#2A6CC6"), ("#2470D2", "#66B2FA", "#184896")]
AMBER, FLAME, EMBER = "#FFC247", "#FFE07A", "#FF8A1F"
GLOW_BLUE = "#7FD6FF"


# ------------------------------------------------------------------ builder
class Mesh(tn.Part):
    """Part with a placement matrix, unlit colours for neon, baked warm light and removal of buried faces."""

    def __init__(self, neon=False):
        super().__init__()
        self.neon, self.M, self.glows, self.buried = neon, Matrix.Identity(4), [], None

    def poly(self, pts, col, hint, ao=None, tint=1.0):
        pts = [self.M @ Vector(p) for p in pts]
        if self.buried and all(self.buried(q) for q in pts):
            return
        n = Vector()                                         # Newell: also right for concave outlines
        for a, b in zip(pts, pts[1:] + pts[:1]):
            n += Vector(((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y)))
        if n.length < 1e-7:
            return
        c = sum(pts, Vector()) / len(pts)
        if n.dot(c - self.M @ Vector(hint)) < 0:
            pts.reverse()
            n = -n
        n.normalize()
        base = tn.hx(col) if isinstance(col, str) else col
        k = (0.9 + 0.1 * tn.lit(n) if self.neon else tn.lit(n)) * tint
        cols = []
        for q in pts:
            a = k * (ao(q) if ao else 1.0)
            rgb = [v * a for v in base]
            for centre, radius, power in self.glows:
                d = centre - q
                if d.length < radius:
                    w = power * (1 - d.length / radius) ** 2 * (0.35 + 0.65 * max(0.0, n.dot(d.normalized())))
                    rgb = [rgb[0] * (1 + w) + 0.30 * w, rgb[1] * (1 + 0.45 * w) + 0.11 * w, rgb[2] * (1 - 0.35 * w)]
            cols.append(tn.clamp(rgb) + (1.0,))
        self.faces.append((pts, cols))


class Kit:
    """The mesh objects of one asset: body, optional second body half, neon; plus light hints for Studio."""

    def __init__(self):
        self.body, self.trim, self.neon, self.lights = Mesh(), Mesh(), Mesh(neon=True), []
        self.moving = {}                                     # separate meshes that Studio moves, e.g. door-l

    def meshes(self, aid):
        return [(n, m) for n, m in ((aid, self.body), (aid + "_Trim", self.trim), (aid + "_Neon", self.neon), *((f"{aid}_{n}", m) for n, m in self.moving.items())) if m.faces]

    def place(self, m):
        for q in (self.body, self.trim, self.neon):
            q.M = m

    def glow(self, x, y, z, radius=6.0, power=0.9, light=True):
        c = self.body.M @ Vector((x, y, z))
        for q in (self.body, self.trim):
            q.glows.append((c, radius, power))
        if light:
            self.lights.append({"positionStuds": [round(v, 2) for v in c], "colour": "#FFB347", "rangeStuds": round(radius * 2.5, 1)})


def turn(deg, x=0.0, y=0.0, z=0.0):
    return Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(deg), 4, "Z")


def plate(p, outline, yb, yf, cols, c=0.0, tint=1.0, jit=0.0, rng=None):
    """Convex outline in (x, z), extruded from yb to the front yf (yf < yb), front edge chamfered by c."""
    cen = (sum(q[0] for q in outline) / len(outline), sum(q[1] for q in outline) / len(outline))
    hint = Vector((cen[0], (yb + yf) / 2, cen[1]))
    n = len(outline)
    back = [Vector((x, yb, z)) for x, z in outline]
    mid = [Vector((x, yf + c, z)) for x, z in outline]
    front = mid
    if c:
        front = []
        for x, z in outline:
            sx, sz = cen[0] - x, cen[1] - z
            fx = math.copysign(min(c, abs(sx) * 0.6), sx) if abs(sx) > 1e-6 else 0
            fz = math.copysign(min(c, abs(sz) * 0.6), sz) if abs(sz) > 1e-6 else 0
            j = [rng.uniform(-jit, jit) for _ in range(2)] if jit and rng else (0, 0)
            front.append(Vector((x + fx + j[0], yf, z + fz + j[1])))
    for i in range(n):
        k = (i + 1) % n
        p.poly([back[i], back[k], mid[k], mid[i]], cols[0], hint, tint=tint * 0.92)
        if c:
            up = (mid[i].z + mid[k].z) / 2 - cen[1]
            p.poly([mid[i], mid[k], front[k], front[i]], cols[1] if up > -1e-3 else cols[0], hint, tint=tint * (1.2 if up > 1e-3 else 1.06))
    p.poly(front, cols[0], hint, tint=tint)


def ash(p, x0, x1, z0, z1, yb, yf, rng, cols=None, c=0.17, tint=None):
    """One dressed stone of a wall facing -Y."""
    plate(p, [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], yb, yf, cols or rng.choice(STONES), c,
          tint if tint is not None else rng.uniform(0.90, 1.10), 0.05, rng)


def ashlar(p, x0, x1, zs, yb, yf, rng, wmin=2.0, wmax=3.8, skip=None, rough=0.14, gap=0.05):
    """Running-bond masonry between x0 and x1; zs are the course boundaries; skip(x0, x1, z0, z1) leaves a stone out."""
    prev = []
    for z0, z1 in zip(zs, zs[1:]):
        cuts = [x0]
        while x1 - cuts[-1] > wmax:
            for _ in range(12):
                w = min(rng.uniform(wmin, wmax), x1 - cuts[-1] - wmin * 0.7)
                if all(abs(cuts[-1] + w - q) > 0.45 for q in prev):
                    break
            cuts.append(cuts[-1] + w)
        cuts.append(x1)
        prev = cuts[1:-1]
        for a, b in zip(cuts, cuts[1:]):
            if skip and skip(a, b, z0, z1):
                continue
            inner = abs(a - x0) > 1e-6 and abs(b - x1) > 1e-6  # stones at the ends keep the standard projection
            ash(p, a + gap, b - gap, z0 + gap, z1 - gap, yb, yf - (rng.uniform(-0.6, 1) * rough if inner else 0.0), rng)


def cbox(p, x0, x1, y0, y1, z0, z1, cols, c=0.15, tint=1.0, bottom=True):
    """Block with a chamfered top edge."""
    hint = Vector(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))

    def r(z, i):
        return [Vector((x0 + i, y0 + i, z)), Vector((x1 - i, y0 + i, z)), Vector((x1 - i, y1 - i, z)), Vector((x0 + i, y1 - i, z))]
    a, b, t = r(z0, 0), r(z1 - c, 0), r(z1, c)
    for i in range(4):
        k = (i + 1) % 4
        p.poly([a[i], a[k], b[k], b[i]], cols[0], hint, tint=tint)
        p.poly([b[i], b[k], t[k], t[i]], cols[1], hint, tint=tint * 1.14)
    p.poly(t, cols[1], hint, tint=tint)
    if bottom:
        p.poly(a, cols[2], hint, tint=tint)


def boulder(p, cx, cy, z0, z1, rx, ry, rng, lim, cols=None):
    """Chunky block of living rock: widest at mid height, broad tilted top. Returns its two upper point rings for snow_over."""
    pts, h, ph = [], z1 - z0, rng.uniform(0, 6.28)
    tilt = (rng.uniform(-0.12, 0.12), rng.uniform(0.02, 0.14))
    for t, s in ((0.0, 0.86), (0.42, 1.02), (0.80, 0.90), (1.0, 0.60)):
        for i in range(7):
            a = ph + 2 * math.pi * i / 7 + rng.uniform(-0.22, 0.22)
            f = s * rng.uniform(0.90, 1.10)
            x, y = math.cos(a) * rx * f, math.sin(a) * ry * f
            z = z0 + h * t + (x * tilt[0] + y * tilt[1] if t > 0.5 else 0.0)
            pts.append(Vector((min(max(cx + x, lim[0]), lim[1]), min(max(cy + y, lim[2]), lim[3]), min(z, lim[4]))))
    tn.hull_part(p, dedupe(pts), cols or rng.choice(ROCKS), rng, noise=0.06)
    return pts[14:21], pts[21:28]


def snow_over(p, rings, h, rng, lim, hang=0.55):
    """Snow blanket that follows the top of a boulder: hangs unevenly over its shoulder and swells to a soft dome."""
    shoulder, top = rings
    c = sum(top, Vector()) / len(top)
    pts = []

    def add(q, f, z):
        q = c + (q - c) * f
        pts.append(Vector((min(max(q.x, lim[0]), lim[1]), min(max(q.y, lim[2]), lim[3]), min(z, lim[4]))))
    for a, b in zip(shoulder, top):
        t = rng.uniform(0.25, 1.0) * hang                    # how far this corner hangs down between top and shoulder
        q = b + (a - b) * t
        add(q, 1.10, q.z - 0.06)
        add(b + (a - b) * t * 0.5, 1.12, b.z + (a.z - b.z) * t * 0.5 + h * 0.5)
        add(b, 0.86, b.z + h * rng.uniform(0.85, 1.05))
        add(b, 0.40, b.z + h * 1.28)
    tn.hull_part(p, dedupe(pts), SNOW, rng, noise=0.015)


def dedupe(pts):
    seen, out = set(), []
    for q in pts:
        k = tuple(round(v, 3) for v in q)
        if k not in seen:
            seen.add(k)
            out.append(q)
    return out


def crag(p, cx, cy, z0, z1, rx, ry, rng, lim, top=0.62, n=7, cols=None, waist=0.62, lean=(0, 0)):
    """Irregular faceted rock column; lim = (x0, x1, y0, y1, zmax) cuts it flat at the module limits."""
    pts, h, ph = [], z1 - z0, rng.uniform(0, 6.28)
    for z, s, jit in ((z0, 1.0, 0.10), (z0 + h * waist, 0.93, 0.13), (z0 + h * 0.9, 0.80, 0.10), (z1, top, 0.12)):
        for i in range(n):
            a = ph + 2 * math.pi * i / n + rng.uniform(-0.2, 0.2)
            f = s * (1 + rng.uniform(-jit, jit))
            t = (z - z0) / h
            zz = z + (rng.uniform(-0.05, 0.05) * h if z > z0 else 0)
            pts.append(Vector((min(max(cx + math.cos(a) * rx * f + lean[0] * t, lim[0]), lim[1]),
                               min(max(cy + math.sin(a) * ry * f + lean[1] * t, lim[2]), lim[3]), min(zz, lim[4]))))
    tn.hull_part(p, dedupe(pts), cols or rng.choice(ROCKS), rng, noise=0.055)


def snow(p, cx, cy, z, rx, ry, h, rng, lim=None, droop=0.5, n=8, top=0.6):
    """Thick snow lump with a drooping, overhanging rim; on a narrow ledge a drift of uneven lumps instead of one long bar."""
    if rx > 1.9 * ry and ry < 0.9:
        f = rng.choice((-1, 1))
        for at, size, tall in ((-0.62, 0.36, 0.75), (0.02, 0.50, 1.25), (0.68, 0.30, 0.6)):
            snow(p, cx + f * at * rx + rng.uniform(-0.08, 0.08) * rx, cy + rng.uniform(0, 0.12), z, rx * size, min(ry, rx * size) * rng.uniform(0.85, 1.0), h * tall, rng, lim, droop * rng.uniform(0.5, 1.0), 6, 0.5)
        return
    pts, ph = [], rng.uniform(0, 1)
    for zz, s in ((-droop, 0.92), (h * 0.35, 1.06), (h * 0.95, 0.5 + top * 0.5), (h * 1.3, top * 0.62)):
        for i in range(n):
            a = ph + 2 * math.pi * i / n
            f = s * rng.uniform(0.92, 1.08)
            dz = rng.uniform(-0.55, 0.45) * droop if zz <= 0 else rng.uniform(-0.08, 0.08) * h
            q = Vector((cx + math.cos(a) * rx * f, cy + math.sin(a) * ry * f, z + zz + dz))
            if lim:
                q = Vector((min(max(q.x, lim[0]), lim[1]), min(max(q.y, lim[2]), lim[3]), min(q.z, lim[4])))
            pts.append(q)
    tn.hull_part(p, dedupe(pts), SNOW, rng, noise=0.015)


def diamond(p, x, z, r, y, gem=None):
    """Gold rhomb ring with a dark field and a gold or glowing heart, on a wall facing -Y."""
    def d(q):
        return [(x, z - q), (x + q * 0.82, z), (x, z + q), (x - q * 0.82, z)]
    plate(p, d(r), y, y - 0.16, GOLD, 0.07)
    plate(p, d(r * 0.62), y - 0.10, y - 0.17, DARK)
    plate(gem or p, d(r * 0.32), y - 0.10, y - 0.24, (AMBER,) * 3 if gem else GOLD)


def frieze(p, x0, x1, z0, z1, y, rng, step=4.0):
    """Carved band: dark recessed panel between two gold strips with rhomb runes and upright strokes."""
    plate(p, [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], y + 1.4, y + 0.12, DARK, 0, 1.1)
    for a, b in ((z0, z0 + 0.34), (z1 - 0.34, z1)):
        plate(p, [(x0, a), (x1, a), (x1, b), (x0, b)], y + 1.4, y - 0.16, GOLD, 0.09, rng.uniform(0.96, 1.04))
    n = max(1, round((x1 - x0) / step))
    w, zc, r = (x1 - x0) / n, (z0 + z1) / 2, (z1 - z0) / 2 - 0.42
    for i in range(n):
        xc = x0 + w * (i + 0.5)
        diamond(p, xc, zc, r, y + 0.12)
        for s in (-1, 1):
            if w > 2.6:
                xs, q = xc + s * w * 0.36, r * 0.72
                plate(p, [(xs - 0.13, zc - q), (xs + 0.13, zc - q), (xs + 0.13, zc + q), (xs - 0.13, zc + q)], y + 0.14, y - 0.04, PALE)


def stroke(p, a, b, y, w, cols, proud=0.12):
    """Straight carved stroke from a to b in (x, z)."""
    d = Vector((b[0] - a[0], b[1] - a[1]))
    n = Vector((-d.y, d.x)).normalized() * w / 2
    plate(p, [(a[0] - n.x, a[1] - n.y), (b[0] - n.x, b[1] - n.y), (b[0] + n.x, b[1] + n.y), (a[0] + n.x, a[1] + n.y)], y, y - proud, cols)


# invented angular signs, each a list of strokes on a 0.5 x 1 cell; not letters of a real alphabet
GLYPHS = [[((0.25, 0), (0.25, 1)), ((0, 0.75), (0.25, 0.5)), ((0.5, 0.75), (0.25, 0.5))], [((0, 0.5), (0.25, 1)), ((0.25, 1), (0.5, 0.5)), ((0.5, 0.5), (0.25, 0)), ((0.25, 0), (0, 0.5))],
          [((0, 0), (0.5, 0.5)), ((0.5, 0.5), (0, 1))], [((0, 0), (0, 1)), ((0.5, 0), (0.5, 1)), ((0, 0.3), (0.5, 0.7))],
          [((0.25, 0), (0.25, 1)), ((0, 0.25), (0.25, 0)), ((0.5, 0.25), (0.25, 0)), ((0, 0.75), (0.5, 0.75))], [((0, 0), (0.5, 1)), ((0, 1), (0.5, 0))],
          [((0.5, 0), (0, 0.5)), ((0, 0.5), (0.5, 1)), ((0.5, 0.25), (0.5, 0.75))], [((0, 1), (0.25, 0.6)), ((0.25, 0.6), (0.5, 1)), ((0.25, 0.6), (0.25, 0))]]


def rune(p, x, z, h, y, index, cols, step=0.0):
    """step raises each further stroke a little, so crossing strokes of a lit material do not share a plane."""
    for i, (a, b) in enumerate(GLYPHS[index % len(GLYPHS)]):
        stroke(p, (x + (a[0] - 0.25) * h, z + a[1] * h), (x + (b[0] - 0.25) * h, z + b[1] * h), y, h * 0.13, cols, 0.12 + i * step)


def hammers(p, x, z, s, y):
    """Crossed hammers emblem in gold, about 2 * s tall."""
    for m in (-1, 1):
        rot = Matrix.Rotation(math.radians(40 * m), 3, "Y")
        c = Vector((x, y - (0.07 if m > 0 else 0.0), z))
        tn.obox(p, c, (0.13 * s, 0.08, 1.0 * s), rot, GOLD)
        tn.obox(p, c + rot @ Vector((0, 0, 0.82 * s)), (0.5 * s, 0.12, 0.26 * s), rot, GOLD, tint=1.08)


def banner(p, x, z0, z1, w, y):
    """Navy banner with gold trim, a pointed tail and the hammer emblem, on a wall facing -Y at y."""
    def shape(i):
        a, tip = w / 2 - i, w * 0.42
        return [(x, z0 + i * 1.3), (x + a, z0 + tip + i * 0.55), (x + a, z1 - i), (x - a, z1 - i), (x - a, z0 + tip + i * 0.55)]
    plate(p, shape(0), y, y - 0.16, GOLD, 0.05)
    plate(p, shape(0.24), y - 0.1, y - 0.22, NAVY)
    r = w / 2 + 0.35
    plate(p, [(x - r, z1 - 0.2), (x + r, z1 - 0.2), (x + r, z1 + 0.22), (x - r, z1 + 0.22)], y, y - 0.42, GOLD, 0.1)
    hammers(p, x, z0 + (z1 - z0) * 0.56, w * 0.38, y - 0.26)


def lantern(k, x, y, z, s=1.0):
    """Standing lantern: gold foot and collar, iron posts and roof, glowing glass; height 2.9 * s."""
    p = k.body
    cbox(p, x - 0.62 * s, x + 0.62 * s, y - 0.62 * s, y + 0.62 * s, z, z + 0.35 * s, GOLD, 0.08 * s, bottom=False)
    a, b = tn.rect(x, y, z + 0.35 * s, 0.42 * s, 0.42 * s), tn.rect(x, y, z + 1.85 * s, 0.5 * s, 0.5 * s)
    k.neon.solid(a, b, (AMBER, FLAME, EMBER))
    for q0, q1 in zip(a, b):
        o0, o1 = q0 + (q0 - Vector((x, y, q0.z))) * 0.12, q1 + (q1 - Vector((x, y, q1.z))) * 0.12
        p.solid(tn.rect(o0.x, o0.y, o0.z, 0.09 * s, 0.09 * s), tn.rect(o1.x, o1.y, o1.z, 0.09 * s, 0.09 * s), IRON, caps=False)
    p.solid(tn.rect(x, y, z + 1.85 * s, 0.74 * s, 0.74 * s), tn.rect(x, y, z + 2.1 * s, 0.74 * s, 0.74 * s), GOLD)
    p.solid(tn.rect(x, y, z + 2.1 * s, 0.66 * s, 0.66 * s), Vector((x, y, z + 2.9 * s)), IRON, apex=True, caps=False, tint=1.25)


def brazier(k, x, y, z, s, rng):
    """Iron bowl with a gold rim and a flame of four faceted tongues in the neon mesh."""
    p = k.body
    p.solid(tn.ring(x, y, z, 0.5 * s, 0.45 * s, 6), tn.ring(x, y, z + 0.55 * s, 0.4 * s, 0.4 * s, 6), IRON, caps=False)
    p.solid(tn.ring(x, y, z + 0.5 * s, 0.55 * s, 0.5 * s, 6), tn.ring(x, y, z + 1.2 * s, 1.05 * s, 0.95 * s, 6), IRON, tint=1.2)
    p.solid(tn.ring(x, y, z + 1.15 * s, 1.12 * s, 1.0 * s, 6), tn.ring(x, y, z + 1.45 * s, 1.12 * s, 1.0 * s, 6), GOLD)
    z += 1.4 * s
    for i, (dx, dy, r, h, col) in enumerate(((0, 0, 0.62, 2.3, FLAME), (-0.42, -0.1, 0.42, 1.55, AMBER), (0.45, 0.05, 0.4, 1.7, EMBER), (0.05, -0.4, 0.36, 1.2, AMBER))):
        m = tn.ring(x + dx * s, y + dy * s, z + h * 0.3 * s, r * s, r * s, 5, i * 0.5)
        k.neon.solid(tn.ring(x + dx * s, y + dy * s, z, r * 0.6 * s, r * 0.6 * s, 5, i * 0.5), m, (EMBER,) * 3, caps=False)
        k.neon.solid(m, Vector((x + (dx * 1.25 + rng.uniform(-0.1, 0.1)) * s, y + dy * s, z + h * s)), (col,) * 3, apex=True, caps=False)


def window(k, p, x, z0, w, h, y):
    """Amber lattice window with a stone frame and a gold sill on a wall facing -Y at y."""
    a = w / 2
    pane = [(x - a, z0), (x + a, z0), (x + a, z0 + h * 0.7), (x + a * 0.5, z0 + h), (x - a * 0.5, z0 + h), (x - a, z0 + h * 0.7)]
    frame = [(x + (qx - x) * 1.42, z0 - 0.4 if qz == z0 else qz + (0.42 if qz > z0 + h * 0.8 else 0.18)) for qx, qz in pane]
    plate(p, frame, y + 0.6, y - 0.42, PALE, 0.16)
    plate(k.neon, pane, y - 0.3, y - 0.46, (AMBER,) * 3)
    for sx in (-0.34, 0.34):
        stroke(p, (x + a * sx, z0), (x + a * sx, z0 + h * 0.96), y - 0.44, 0.16, IRON)
    stroke(p, (x - a, z0 + h * 0.45), (x + a, z0 + h * 0.45), y - 0.44, 0.16, IRON)
    plate(p, [(x - a * 1.6, z0 - 0.75), (x + a * 1.6, z0 - 0.75), (x + a * 1.6, z0 - 0.35), (x - a * 1.6, z0 - 0.35)], y + 0.6, y - 0.7, GOLD, 0.1)


# ------------------------------------------------------------------ cliff pieces
COURSES = [2.45, 4.4, 6.0, 8.0, 9.9, 11.85]


def side_outline(levels):
    """(y, z) outline of a joining face: the seam per level, then the flat back."""
    out = []
    for lv in range(levels):
        out += [(y, z + LEVEL * lv) for y, z in SEAM]
    return out + [(BACK, LEVEL * levels), (BACK, 0.0)]


def rows(levels):
    """Front segments ((y0, z0), (y1, z1)) of the seam, including the ledge between two levels."""
    pts = side_outline(levels)[:-2]
    return list(zip(pts, pts[1:]))


def rough_back(p, x0, x1, z0, z1, rng, y=BACK):
    """Hewn rock on a flat back: a planar rim at y (only the four corners are on the outline), the field inside is recessed up to 0.9."""
    m = 0.8
    nx, nz = max(2, round((x1 - x0) / 3.4)), max(2, round((z1 - z0) / 3.4))
    hint = Vector(((x0 + x1) / 2, y - 6, (z0 + z1) / 2))
    g = [[Vector((x0 + m + (x1 - x0 - 2 * m) * i / nx, y, z0 + m + (z1 - z0 - 2 * m) * j / nz)) for j in range(nz + 1)] for i in range(nx + 1)]
    for i in range(1, nx):
        for j in range(1, nz):
            g[i][j] += Vector((rng.uniform(-0.7, 0.7), -rng.uniform(0.1, 0.9), rng.uniform(-0.7, 0.7)))
    a, b, c, d = ((x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1))
    for rim in ([a, b] + [q[0] for q in reversed(g)], [b, c] + list(reversed(g[-1])), [c, d] + [q[-1] for q in g], [d, a] + g[0]):
        p.poly(rim, ROCKS[1][0], hint, tint=0.9)
    for i in range(nx):
        for j in range(nz):
            col, q = rng.choice(ROCKS)[0], (g[i][j], g[i + 1][j], g[i + 1][j + 1], g[i][j + 1])
            for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])) if (i + j) % 2 else ((q[0], q[1], q[3]), (q[1], q[2], q[3])):
                p.poly(tri, col, hint, tint=rng.uniform(0.95, 1.12))


def coursed(p, at, y0, y1, z0, z1, hint, rng):
    """Recessed field of cut stones on a joining side; at(y, z) gives the 3D point. Only seen when a row is left open."""
    n = round((z1 - z0) / 2.35)
    for j in range(n):
        za, zb = z0 + (z1 - z0) * j / n, z0 + (z1 - z0) * (j + 1) / n
        ys = [y0] + sorted(y0 + (y1 - y0) * ((k + 0.5 * (j % 2) + rng.uniform(0.3, 0.6)) / 3) for k in range(3 if j % 2 == 0 else 2)) + [y1]
        for a, b in zip(ys, ys[1:]):
            p.poly([at(a, za), at(b, za), at(b, zb), at(a, zb)], rng.choice(STONES)[0], hint, tint=rng.uniform(0.9, 1.2))


def joint(p, at, hint, levels, rng):
    """Joining side of a cliff piece: at(y, z, inset). On the joining plane it has exactly the vertices of the shared seam."""
    seam, top = side_outline(levels)[:-2], LEVEL * levels
    y0, y1, z0, z1, d = -4.6, 7.0, 1.0, top - 1.0, 0.22
    lo, hi = at(y0, z0, d), at(y0, z1, d)
    half = len(seam) // 2
    for i, (a, b) in enumerate(zip(seam, seam[1:])):
        p.poly([at(*a, 0), at(*b, 0), lo if i < half else hi], SHELL[0], hint)
    p.poly([lo, at(*seam[half], 0), hi], SHELL[0], hint)
    b0, b1 = at(BACK, 0, 0), at(BACK, top, 0)
    c0, c1 = at(y1, z0, d), at(y1, z1, d)
    for q in ([at(*seam[0], 0), b0, c0, lo], [b0, b1, c1, c0], [b1, at(*seam[-1], 0), hi, c1]):
        p.poly(q, SHELL[0], hint, tint=1.1)
    coursed(p, lambda y, z: at(y, z, d), y0, y1, z0, z1, hint, rng)


def joint_x(p, x, levels, rng):
    s = math.copysign(1, x)
    joint(p, lambda y, z, d: Vector((x - s * d, y, z)), Vector((x - s * 8, 1, LEVEL * levels / 2)), levels, rng)


def cliff_shell(k, w, rng):
    """Body of a straight one-level piece with half width w; returns the limits for rocks and snow."""
    p, h, hint, own = k.body, LEVEL, Vector((0, 2, LEVEL / 2)), random.Random(w)
    for a, b in rows(1):
        p.poly([(-w, *a), (w, *a), (w, *b), (-w, *b)], SHELL[0], hint)
    for x in (-w, w):
        joint_x(p, x, 1, own)
    rough_back(p, -w, w, 0, h, own)
    y0, y1 = SEAM[0][0], SEAM[-1][0]
    p.poly([(-w, y0, 0), (w, y0, 0), (w, BACK, 0), (-w, BACK, 0)], SHELL[2], hint)
    p.poly([(-w, y1, h), (w, y1, h), (w, BACK, h), (-w, BACK, h)], ROCKS[1][1], hint)
    p.buried = lambda q: q.y > -5.4 and q.z < h - 0.01
    return (-w + EDGE, w - EDGE, -BACK, 2.0, h - TUCK)


def rocks(p, items, rng, lim, snowy=(), h=0.8):
    """Boulders (x, y, z0, z1, rx, ry); those with an index in snowy carry a snow blanket."""
    for i, q in enumerate(items):
        rings = boulder(p, *q, rng, lim)
        if i in snowy:
            snow_over(p, rings, h * min(1.25, 0.35 + q[4] * 0.25), rng, lim)


def build_cliff_wall(rng):
    """Left and right dressed masonry, in the middle the living rock breaks through all courses."""
    k = Kit()
    p = k.body
    w, h = 16.0, LEVEL
    k.glow(-10.6, -7.1, 9.6, 5.5)
    lim = cliff_shell(k, w, rng)

    def in_rock(a, b, z0, _):                                # stepped border between masonry and rock
        return -4.6 + 2.4 * math.sin(z0 * 0.9) < (a + b) / 2 < 9.4 + 1.6 * math.sin(z0 * 1.3 + 1)
    ashlar(p, -w + EDGE, w - EDGE, [0, 2.25], -5.2, -6.95, rng, 3.2, 5.0, lambda a, b, z0, z1: -3.5 < (a + b) / 2 < 8.6)
    ashlar(p, -w + EDGE, w - EDGE, COURSES, -5.2, -6.35, rng, 2.0, 3.6, in_rock, 0.32)
    frieze(p, -w + EDGE, -4.2, 11.95, 14.35, -6.75, rng)
    frieze(p, 10.2, w - EDGE, 11.95, 14.35, -6.75, rng, 5.0)
    ashlar(p, -w + EDGE, w - EDGE, [14.4, h], -5.2, -6.7, rng, 2.4, 4.2, lambda a, b, z0, z1: -2.6 < (a + b) / 2 < 8.0)
    # rock: big upper blocks first, then the lower rows in front
    rocks(p, ((-1.3, -5.2, 8.6, 16.6, 3.3, 2.3), (3.6, -5.3, 9.4, 17.0, 3.5, 2.4), (7.5, -5.2, 7.4, 13.9, 3.0, 2.3), (-3.5, -5.8, 4.2, 10.3, 2.8, 2.1), (1.2, -6.0, 4.4, 12.0, 2.9, 2.0),
              (5.5, -6.1, 3.4, 9.6, 2.7, 1.9), (9.0, -5.8, 2.4, 8.0, 2.5, 2.0), (-5.1, -6.6, 0, 4.7, 2.3, 1.4), (-1.5, -6.7, 0, 6.3, 2.6, 1.3), (2.8, -6.8, 0, 5.2, 2.5, 1.3),
              (6.7, -6.8, 0, 4.2, 2.3, 1.3), (10.2, -6.8, 0, 3.4, 2.0, 1.2), (-7.0, -7.4, 0, 1.9, 1.2, 0.7), (0.6, -7.5, 0, 2.5, 1.3, 0.6), (4.8, -7.5, 0, 1.9, 1.1, 0.6), (8.6, -7.5, 0, 1.7, 1.1, 0.6)),
          rng, lim, (2, 3, 4, 5, 6, 7, 9, 11))
    for x, y, z, rx, ry, sh in ((-9.0, -6.9, 14.4, 2.3, 0.65, 0.5), (13.4, -6.9, 14.4, 1.5, 0.6, 0.45)):
        snow(p, x, y, z, rx, ry, sh, rng, lim, 0.45, 7)
    cbox(p, -11.3, -9.9, -7.7, -5.4, 7.6, 8.1, GOLD, 0.1)    # bracket with lantern on the masonry
    lantern(k, -10.6, -7.05, 8.1, 1.05)
    return k


def build_cliff_corner(rng):
    """Outer corner: faces -Y and +X. Joins at x = -8 (wall to the left) and at y = +8 (wall turned by 90 degrees)."""
    k = Kit()
    p = k.body
    k.glow(5.4, -7.6, 9.4, 5.5)
    k.glow(7.6, -5.4, 9.4, 5.5, light=False)
    h, hint = LEVEL, Vector((-1, 1, 8))
    for (y0, z0), (y1, z1) in rows(1):
        p.poly([(-8, y0, z0), (-y0, y0, z0), (-y1, y1, z1), (-8, y1, z1)], SHELL[0], hint)
        p.poly([(-y0, y0, z0), (-y0, 8, z0), (-y1, 8, z1), (-y1, y1, z1)], SHELL[0], hint)
    own = random.Random(3)
    joint_x(p, -8.0, 1, own)
    joint(p, lambda y, z, d: Vector((-y, 8 - d, z)), Vector((-1, 0, 8)), 1, own)
    for y, z, col in ((SEAM[0][0], 0, SHELL[2]), (SEAM[-1][0], h, ROCKS[1][1])):
        p.poly([(-8, y, z), (-y, y, z), (-y, 8, z), (-8, 8, z)], col, hint)
    p.buried = lambda q: q.y > -5.4 and q.x < 5.4 and q.z < h - 0.01
    # corner pier of big alternating quoins, wrapping both faces
    cbox(p, 3.1, 8.0, -8.0, -3.1, 0, 2.3, STONES[2], 0.3, bottom=False)
    for i, (z0, z1) in enumerate(zip(COURSES, COURSES[1:])):
        lx, ly = (4.4, 2.9) if i % 2 else (2.9, 4.4)
        q = 7.45 + rng.uniform(-0.12, 0.12)
        cbox(p, q - lx, q, -q, -q + ly, z0 + 0.05, z1 - 0.05, rng.choice(STONES), 0.2, rng.uniform(0.92, 1.08))
    # the band wraps the corner: a gold-edged capital with a rune on each face
    cbox(p, 2.9, 7.75, -7.75, -2.9, 11.95, 12.35, GOLD, 0.1)
    cbox(p, 3.1, 7.45, -7.45, -3.1, 12.35, 14.0, DARK, 0.05, 1.15, bottom=False)
    cbox(p, 2.9, 7.75, -7.75, -2.9, 14.0, 14.4, GOLD, 0.1)
    cbox(p, 2.7, 8.0, -8.0, -2.7, 14.45, h - TUCK, STONES[0], 0.25, bottom=False)
    for face in (0, 1):                                      # face 1 is turned: local -x is the outer corner, local +x the joining side
        k.place(turn(90 * face))
        s = 1 if face == 0 else -1
        diamond(p, 5.25 * s, 13.18, 0.75, -7.42)
        x0, x1 = (-8 + EDGE, 3.0) if face == 0 else (-3.0, 8 - EDGE)
        ashlar(p, x0, x1, [0, 2.25], -5.2, -6.95, rng, 3.0, 4.6)
        hole = (-5.2, 0.8, 9) if face == 0 else (1.5, 6.5, 6)
        ashlar(p, x0, x1, COURSES, -5.2, -6.35, rng, 2.0, 3.4, lambda a, b, z0, z1: hole[0] < (a + b) / 2 < hole[1] and z0 < hole[2], 0.3)
        frieze(p, x0, x1, 11.95, 14.35, -6.75, rng, 5.4)
        ashlar(p, x0, x1, [14.4, h], -5.2, -6.7, rng, 2.4, 4.0)
        lim = (x0, x1, -8.0, 2.0, h)
        rock = ((-3.7, -5.6, 4.6, 10.6, 2.6, 2.0), (-0.6, -5.9, 3.0, 8.4, 2.2, 1.8), (-5.0, -6.6, 0, 5.6, 2.1, 1.3), (-1.9, -6.8, 0, 4.9, 2.3, 1.2), (1.4, -6.9, 0, 3.3, 1.6, 1.1), (-3.6, -7.5, 0, 1.9, 1.2, 0.6)) \
            if face == 0 else ((3.4, -5.6, 2.6, 7.8, 2.4, 2.0), (6.0, -6.2, 0, 5.4, 2.0, 1.6), (3.6, -6.9, 0, 3.7, 2.0, 1.1), (0.4, -7.0, 0, 2.6, 1.4, 0.9))
        rocks(p, rock, rng, lim, (0, 1, 2, 3))
        snow(p, (x0 + x1) / 2, -6.9, 14.4, 1.7, 0.6, 0.5, rng, lim, 0.4, 7)
    k.place(Matrix.Identity(4))
    cbox(p, 6.0, 8.0, -8.0, -6.0, 7.7, 8.15, GOLD, 0.1)      # corner lantern, visible from both faces
    lantern(k, 7.25, -7.25, 8.15, 1.0)
    return k


CAP_END = [(-6.75, -0.55), (-7.25, 0.35), (-6.5, 1.2), (-3.2, 1.75), (1.5, 1.55), (5.4, 1.8), (BACK, 1.3)]   # snow line (y, z) of a cap at both joining ends
CAP_SECTION = CAP_END + [(BACK, 0.0), (-6.0, 0.0)]


def cap_lip(p, side, rng):
    """Snow that rolls over the free end of a row, beyond x = 8 * side. It stays under the end section and, below z = 0, behind
    the front of the wall, so inside a row the next cap and the next cliff piece hide it."""
    def top(y):
        for (y0, z0), (y1, z1) in zip(CAP_END[1:], CAP_END[2:]):
            if y <= y1:
                return z0 + (z1 - z0) * (y - y0) / (y1 - y0)
        return CAP_END[-1][1]
    # stations along y: (y, lowest z); in front of the wall the lip ends above the lower edge of the section
    stations = [(-6.85, 0.0), (-6.4, 0.12), (-5.7, 0.06)] + [(y, -rng.uniform(*q)) for y, q in
                zip((-5.2, -3.9, -2.5, -1.0, 0.6, 2.2, 3.7, 5.2, 6.6, 7.85), ((0.5, 0.8), (1.0, 1.4), (0.4, 0.7), (0.9, 1.5), (0.5, 0.8), (1.1, 1.6), (0.4, 0.8), (0.9, 1.4), (0.5, 0.8), (0.8, 1.2)))]
    rows_ = []
    for i, (y, low) in enumerate(stations):
        t, r = top(y), rng.uniform(-0.09, 0.09)
        front = i < 2                                        # narrow nose towards the front lip
        reach = (0.42, 0.62)[i] if front else 0.88
        rows_.append([Vector((side * x, y, z)) for x, z in (
            (7.8, t - 0.12), (8 + 0.40 * reach + r * 0.5, t - 0.34 - abs(r)), (8 + 0.85 * reach + r, t * 0.55), (8 + reach + r, t * 0.12 + low * 0.25), (8 + 0.72 * reach + r, low), (7.8, low * 0.8))])
    for a, b in zip(rows_, rows_[1:]):
        inner = Vector((side * 7.85, (a[0].y + b[0].y) / 2, 0.05))
        for j in range(6):
            k = (j + 1) % 6
            for tri in ([a[j], b[j], b[k]], [a[j], b[k], a[k]]):
                n = (tri[1] - tri[0]).cross(tri[2] - tri[0])
                if n.length > 1e-6:
                    p.poly(tri, SNOW[1 if j < 5 and n.normalized().z ** 2 > 0.45 and j < 3 else 2 if j == 4 else 0], inner, tint=rng.uniform(0.975, 1.02))
    for ring_, sign in ((rows_[0], -1), (rows_[-1], 1)):
        p.poly(ring_, SNOW[0], sum(ring_, Vector()) / 6 - Vector((0, sign, 0)))
    for m, h in ((4, 0.9), (6, 1.3), (8, 0.8), (9, 1.2)):    # icicles under the lowest corners
        q = rows_[m][4]
        x, y, z = q.x - side * 0.12, q.y, q.z + 0.25
        p.solid(tn.ring(x, y, z, 0.24, 0.24, 5), Vector((x, y, z - 0.25 - h)), ("#CFE6FF", "#E6F3FF", "#9CC0EA"), apex=True, caps=False)


def build_cap(rng):
    """Snow slab for one 16 stud cell: lies on the flat top (z = 0), the front lip hangs over the edge of the wall."""
    k = Kit()
    p = k.body
    hint = Vector((0, 1, 0.4))
    end = CAP_END
    xs = [-8, -6.2, -4.3, -2.2, -0.2, 1.9, 4.1, 6.1, 8]
    grid = []
    for i, x in enumerate(xs):
        col = []
        for j, (y, z) in enumerate(end):
            if i in (0, len(xs) - 1):
                col.append(Vector((x, y, z)))
                continue
            dy = rng.uniform(-0.65, 0.45) if j < 6 else 0
            dz = rng.choice((-1.1, -0.6, -0.1, 0.2)) if j == 0 else rng.uniform(-0.3, 0.2 if j == 1 else 0.45)
            col.append(Vector((x + rng.uniform(-0.4, 0.4), max(y + dy, -8.0) if j else min(-6.75, y + dy * 0.4), min(z + dz, 2.2))))
        grid.append(col)
    for a, b in zip(grid, grid[1:]):
        for j in range(len(end) - 1):
            for tri in ([a[j], b[j], b[j + 1]], [a[j], b[j + 1], a[j + 1]]):
                steep = (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized().z ** 2 < 0.45
                p.poly(tri, SNOW[0 if steep else 1], hint if j < 2 else Vector((tri[0].x, tri[0].y, -9)), tint=rng.uniform(0.975, 1.02))
        p.poly([a[0], b[0], (b[0].x, -6.0, 0), (a[0].x, -6.0, 0)], SNOW[2], Vector((0, 1, 3)), tint=0.95)
        p.poly([a[-1], b[-1], (b[-1].x, BACK, 0), (a[-1].x, BACK, 0)], SNOW[0], hint)
    for col in (grid[0], grid[-1]):
        x = col[0].x
        p.poly(col + [(x, BACK, 0), (x, -6.0, 0)], SNOW[0], hint)
    p.poly([(-8, -6, 0), (8, -6, 0), (8, BACK, 0), (-8, BACK, 0)], SNOW[2], hint)
    lim = (-7.9, 7.9, -8.0, 7.9, 2.9)
    for x, y, rx, ry, h in ((-4.6, -3.4, 2.6, 2.0, 1.0), (3.9, -2.4, 3.0, 2.2, 1.1), (-1.0, 3.6, 3.2, 2.4, 0.9), (5.4, 4.4, 1.9, 1.8, 0.8)):
        snow(p, x, y, 1.5, rx, ry, h, rng, lim, 1.3, 9, 0.5)
    for x, y, r, h in ((0.3, -4.6, 1.15, 2.5), (1.5, -4.0, 0.8, 2.0), (-6.4, 2.0, 1.0, 2.4)):                 # rock tips through the snow
        crag(p, x, y, 0.3, h, r, r * 0.85, rng, lim, n=6)
    for x, h in ((-5.9, 1.3), (-4.9, 0.9), (-1.4, 1.5), (-0.5, 0.9), (2.7, 1.2), (5.0, 1.6), (5.8, 1.0)):     # icicles
        p.solid(tn.ring(x, -7.0, 0.1, 0.3, 0.3, 5), Vector((x, -7.02, -0.35 - h)), ("#CFE6FF", "#E6F3FF", "#9CC0EA"), apex=True, caps=False)
    for side in (-1, 1):
        cap_lip(p, side, rng)
    return k


# ------------------------------------------------------------------ gate
ARCH_N = 9
GATE_Z, GATE_H = 11.0, 18.0
GATE_R = (GATE_H - GATE_Z) / math.cos(math.pi / ARCH_N / 2)     # the flat keystone facet lies exactly at GATE_H


def arc(r, i):
    a = math.pi - math.pi * i / ARCH_N
    return (math.cos(a) * r, GATE_Z + math.sin(a) * r)


# Doors: the leaves lie in the reveal, their rear plane is the hinge plane at the back of the portal. A leaf that turns inwards
# about a pivot in that plane never touches the stone in front of it. The pivots stand PIVOT - 7 studs beside the opening, so an
# open leaf disappears behind the jamb and the full 14 studs stay clear.
PORTAL_BACK = -3.4
DOOR = {"pivot": 7.75, "front": 0.5, "proud": 0.1, "edge": 0.03, "bottom": 0.1, "open": 90}


def door_outline(x0, x1, grow=0.0):
    """Outline (x, z) of the closed door between x0 < x1 <= 0 under the arch, grow = clearance to the stone."""
    k = (GATE_R - grow) / GATE_R
    top = [(x * k, GATE_Z + (z - GATE_Z) * k) for x, z in (arc(GATE_R, i) for i in range(ARCH_N // 2 + 1))] + [(0.0, GATE_H - grow)]

    def height(x):
        for (xa, za), (xb, zb) in zip(top, top[1:]):
            if x <= xb + 1e-9:
                return za + (zb - za) * max(0.0, x - xa) / (xb - xa)
        return top[-1][1]
    inner = [q for q in top if x0 + 1e-6 < q[0] < x1 - 1e-6]
    return [(x0, DOOR["bottom"]), (x1, DOOR["bottom"]), (x1, height(x1)), *reversed(inner), (x0, height(x0))]


def door_leaf(m, rng):
    """Closed left leaf in gate coordinates: planks up to the arch, iron bands with studs, gold middle band and rhomb."""
    y, e = PORTAL_BACK, DOOR["edge"]
    x0, n = -GATE_R + e, 5
    w = (-e - x0) / n
    for j in range(n):
        q = door_outline(x0 + j * w + (0.03 if j else 0), x0 + (j + 1) * w - (0.03 if j < n - 1 else 0), e)
        c, tint = WOOD[j % 3], rng.uniform(0.95, 1.1)
        plate(m, q, y - 0.02, y - DOOR["front"], c, 0.0, tint)
        m.poly([(x, y - 0.02, z) for x, z in q], c[0], Vector((x0, y - 1, 5)), tint=tint)
    plate(m, door_outline(x0 + 0.02, -e - 0.02, e + 0.02), y - 0.05, y - DOOR["front"] + 0.05, DARK)     # dark core behind the plank joints
    plate(m, door_outline(-0.6, -0.004, e + 0.02), y - 0.03, y - 0.18, DARK)      # rear stop that closes the slit between the leaves
    f = y - DOOR["front"]
    for z0, h, cols in ((1.5, 0.8, IRON), (10.6, 0.8, IRON), (13.6, 0.7, IRON)):
        top = GATE_Z + math.sqrt(max(0.0, (GATE_R - 0.4) ** 2 - max(0.0, z0 + h - GATE_Z) ** 2)) if z0 > GATE_Z else 0
        a = -(top - GATE_Z) if z0 > GATE_Z else x0 + 0.12
        for ya, yb in ((f, f - DOOR["proud"]), (y - 0.02, y + DOOR["proud"])):
            q = [(a, z0), (-0.3, z0), (-0.3, z0 + h), (a, z0 + h)]
            plate(m, q, *sorted((ya, yb), reverse=True), cols)
            if yb > ya:
                m.poly([(x, yb, z) for x, z in q], cols[0], Vector((a, y - 1, z0)))
        for i in range(4):
            x = a + 0.5 + (-1.3 - a) * i / 3
            plate(m, [(x - 0.17, z0 + h / 2 - 0.17), (x + 0.17, z0 + h / 2 - 0.17), (x + 0.17, z0 + h / 2 + 0.17), (x - 0.17, z0 + h / 2 + 0.17)], f - 0.05, f - DOOR["proud"] - 0.05, GOLD)
    for q, d in ((2.0, 0.02), (1.25, 0.05), (0.62, 0.09)):   # large gold rhomb, flat so that nothing stands far out
        xc, zc = -3.55, 6.6
        plate(m, [(xc, zc - q), (xc + q * 0.86, zc), (xc, zc + q), (xc - q * 0.86, zc)], f, f - DOOR["proud"] - d, DARK if q == 1.25 else GOLD)
    plate(m, [(-1.0, 5.6), (-0.55, 5.6), (-0.55, 7.6), (-1.0, 7.6)], f, f - DOOR["proud"] - 0.06, GOLD)      # handle plate


def swing(mesh, side, deg):
    """Faces of a leaf turned by deg about its pivot; side -1 = left (counter-clockwise from above), +1 = right (clockwise)."""
    c = Vector((side * DOOR["pivot"], PORTAL_BACK, 0))
    rot = Matrix.Translation(c) @ Matrix.Rotation(math.radians(-side * deg), 4, "Z") @ Matrix.Translation(-c)
    return [[rot @ q for q in pts] for pts, _ in mesh.faces]


def gate_obstacles():
    """Convex stand-ins of all stone near the doors, written to the spec for the swing test; check_doors proves that they cover the mesh."""
    out = []

    def prism(name, outline, y0, y1):
        out.append(hull(name, [[round(x, 4), y, round(z, 4)] for y in (y0, y1) for x, z in outline]))
    for s, tag in ((-1, "left"), (1, "right")):
        prism(f"jamb {tag}", [(s * GATE_R, 0), (s * 10, 0), (s * 10, GATE_Z), (s * GATE_R, GATE_Z)], -8.0, PORTAL_BACK)
        prism(f"passage wall {tag}", [(s * 9.6, 0), (s * 10.6, 0), (s * 10.6, 19.4), (s * 9.6, 19.4)], PORTAL_BACK, BACK)
        for y in RIB_Y:
            for part, q in rib_outlines(s):
                prism(f"rib {part} {tag} y {y}", q, y - 0.7, y + 0.7)
        prism(f"lantern {tag}", [(s * 7.55, 8.2), (s * 8.85, 8.2), (s * 8.85, 11.0), (s * 7.55, 11.0)], RIB_Y[1] - 0.7, RIB_Y[1] + 0.7)
    for i in range(ARCH_N):
        prism(f"arch {i + 1}", [arc(GATE_R, i), arc(GATE_R, i + 1), arc(10.2, i + 1), arc(10.2, i)], -8.0, PORTAL_BACK)
    prism("ceiling", [(-9.6, 19.4), (9.6, 19.4), (9.6, 20.4), (-9.6, 20.4)], PORTAL_BACK, BACK)
    return out


RIB_Y = (0.4, 6.4)


def rib_outlines(s):
    """Post and corner strut of a passage rib; the strut starts above the top edge of an open door leaf."""
    return ("post", [(s * 8.75, 0), (s * 9.6, 0), (s * 9.6, 17.6), (s * 8.75, 17.6)]), ("strut", [(s * 8.75, 17.55), (s * 9.6, 17.55), (s * 9.6, 19.4), (s * 6.6, 19.4)])


def build_gate(rng):
    """Two levels high fortress front: portal arch, closed double doors, pillars with banners, rune lintel, lit gallery."""
    k = Kit()
    p, t = k.body, k.trim
    h, hint = 32.0, Vector((0, 2, 16))
    for s in (-1, 1):
        k.glow(s * 12.1, -7.8, 5.8, 9.0, 1.15)
        k.glow(s * 8.2, RIB_Y[1], 9.6, 10.0, 1.2)
        k.glow(s * 6.2, -7.8, 22.9, 3.4, 0.6, light=False)
    for x in (-6, 0, 6):
        k.glow(x, -7.2, 27.2, 3.6, 0.8)
    # --- body: side bays, wall above the portal, back, passage
    for a, b in rows(2):
        for s in (-1, 1):
            (p if a[1] < 16 else t).poly([(s * 16, *a), (s * 10, *a), (s * 10, *b), (s * 16, *b)], SHELL[0], hint)
    own = random.Random(4)
    for x in (-16.0, 16.0):
        joint_x(t, x, 2, own)
    t.poly([(-10, -6, 18.2), (10, -6, 18.2), (10, -6, h), (-10, -6, h)], SHELL[0], hint)
    p.poly([(-16, SEAM[-1][0], h), (16, SEAM[-1][0], h), (16, BACK, h), (-16, BACK, h)], ROCKS[1][1], hint)
    pw, pz, py = 9.6, 19.4, PORTAL_BACK                             # passage half width, ceiling, back of the portal
    ys = [py, -0.6, 2.2, 5.0, BACK]
    for s in (-1, 1):
        rough_back(p, *sorted((s * 16.0, s * pw)), 0, h, own)
        p.poly([(s * 16, SEAM[0][0], 0), (s * pw, SEAM[0][0], 0), (s * pw, BACK, 0), (s * 16, BACK, 0)], SHELL[2], hint)
        zs = [0, 2.6, 5.4, 8.2, 11, 13.8, 16.6, pz]
        for z0, z1 in zip(zs, zs[1:]):
            for y0, y1 in zip(ys, ys[1:]):
                p.poly([(s * pw, y0, z0), (s * pw, y1, z0), (s * pw, y1, z1), (s * pw, y0, z1)], rng.choice(STONES)[0], Vector((s * 12, 2, (z0 + z1) / 2)), tint=rng.uniform(0.62, 0.8))

        def out(q):                                          # fan from the arch to the passage outline, rear side of the portal
            return (s * pw, q[1]) if q[1] <= GATE_Z + 4.6 else (q[0] * 1.32, pz)
        fan = [(s * GATE_R, 0.0)] + [(s * -arc(GATE_R, i)[0], arc(GATE_R, i)[1]) for i in range(5)] + [(0, GATE_H)]
        for a, b in zip(fan, fan[1:]):
            q = [a, b, out(b), out(a)]
            p.poly([(x, py, z) for x, z in q], STONES[1][0], Vector((s * 8, py - 1, 9)), tint=0.75)
    rough_back(p, -pw, pw, pz, h, own)
    for y0, y1 in zip(ys, ys[1:]):
        p.poly([(-pw, y0, pz), (pw, y0, pz), (pw, y1, pz), (-pw, y1, pz)], rng.choice(STONES)[0], Vector((0, 2, 25)), tint=rng.uniform(0.8, 0.95))
    for y in RIB_Y:                                          # ribs of the passage
        for s in (-1, 1):
            cbox(p, *sorted((s * 8.75, s * pw)), y - 0.7, y + 0.7, 0, 17.6, STONES[2], 0.1, 0.85, bottom=False)
            q = rib_outlines(s)[1][1]
            plate(p, q, y + 0.7, y - 0.7, STONES[2], 0.0, 0.85)
            p.poly([(x, y + 0.7, z) for x, z in q], STONES[2][0], Vector((s * 8, y, 17)), tint=0.85)
    for s in (-1, 1):                                        # front backing behind jambs and voussoirs
        p.poly([(s * 9.0, -5.6, 0), (s * 10, -5.6, 0), (s * 10, -5.6, 21.3), (s * 9.0, -5.6, 21.3)], SHELL[0], hint)
    for i in range(ARCH_N):
        a, b = arc(9.0, i), arc(9.0, i + 1)
        p.poly([(a[0], -5.6, a[1]), (b[0], -5.6, b[1]), (b[0], -5.6, 21.3), (a[0], -5.6, 21.3)], SHELL[0], hint)
    # --- portal: jamb stones, imposts, voussoirs, gold ring
    zs = [0, 2.0, 3.9, 5.7, 7.6, 9.3, 10.2]
    for s in (-1, 1):
        for i, (z0, z1) in enumerate(zip(zs, zs[1:])):
            ash(p, *sorted((s * GATE_R, s * (9.75 if i % 2 else 9.35))), z0 + 0.04, z1 - 0.04, py, -7.05 if i % 2 else -6.8, rng, c=0.2)
        x0, x1 = sorted((s * GATE_R, s * 9.9))
        plate(p, [(x0, 10.2), (x1, 10.2), (x1, 11.0), (x0, 11.0)], py, -7.35, GOLD, 0.14)
    for i in range(ARCH_N):
        if i != ARCH_N // 2:
            g, r = 0.012, 9.55 if i % 2 else 9.25
            plate(p, [arc(GATE_R, i + g), arc(r, i + g), arc(r, i + 1 - g), arc(GATE_R, i + 1 - g)], py, -7.25 if i % 2 else -7.0,
                  PALE if i % 2 else STONES[2], 0.2, rng.uniform(0.95, 1.06), 0.03, rng)
            plate(p, [arc(9.5, i), arc(10.05, i), arc(10.05, i + 1), arc(9.5, i + 1)], -5.0, -6.75, GOLD, 0.1)
    m = ARCH_N // 2
    plate(p, [arc(GATE_R, m), arc(9.9, m - 0.2), arc(9.9, m + 1.2), arc(GATE_R, m + 1)], py, -7.5, PALE, 0.25)
    # --- doors: closed by default, two separate meshes
    for s, name in ((-1, "door-l"), (1, "door-r")):
        k.moving[name] = Mesh()
        k.moving[name].M = Matrix.Identity(4) if s < 0 else Matrix.Diagonal((-1, 1, 1, 1))
        door_leaf(k.moving[name], rng)
    # --- pillars
    for s in (-1, 1):
        cx = s * 12.1
        cbox(p, cx - 2.35, cx + 2.35, -8.0, -4.8, 0, 1.6, STONES[4], 0.25, bottom=False)
        cbox(p, cx - 2.1, cx + 2.1, -7.95, -4.8, 1.6, 3.2, STONES[2], 0.25)
        for i, (z0, z1) in enumerate(zip([3.25, 5.5, 7.6, 9.9], [5.5, 7.6, 9.9, 12.0])):
            cut = [cx - 1.75, cx + 1.75] if i % 2 else [cx - 1.75, cx + rng.uniform(-0.5, 0.5), cx + 1.75]
            for a, b in zip(cut, cut[1:]):
                ash(p, a + 0.03, b - 0.03, z0 + 0.04, z1 - 0.04, -4.9, -6.72, rng, c=0.22)
        ash(p, cx - 1.75, cx + 1.75, 12.0, 23.4, -4.9, -6.75, rng, STONES[1], 0.22, 1.0)
        brazier(k, cx, -6.85, 3.2, 1.14, rng)
        banner(t, cx, 9.4, 21.6, 3.3, -6.8)
        cbox(t, cx - 2.05, cx + 2.05, -7.25, -4.9, 23.2, 23.7, GOLD, 0.12)
        cbox(t, cx - 2.2, cx + 2.2, -7.5, -4.9, 23.7, 25.2, STONES[2], 0.15)
        cbox(t, cx - 2.45, cx + 2.45, -7.85, -4.9, 25.2, 25.9, GOLD, 0.12)
        for x0, x1 in ((cx - 2.3, cx - 0.05), (cx + 0.05, cx + 2.3)):
            ash(t, x0, x1, 25.95, 27.7, -4.9, -7.6, rng, c=0.2)
        ash(t, cx - 2.3, cx + 2.3, 27.75, 29.3, -4.9, -7.6, rng, c=0.2)
        diamond(t, cx, 27.6, 1.15, -7.62, k.neon)
        for x0, x1, zt in ((cx - 2.45, cx - 1.0, h - TUCK), (cx - 0.98, cx + 0.98, 30.7), (cx + 1.0, cx + 2.45, h - TUCK)):
            ash(t, x0, x1, 29.35, zt, -4.9, -8.0, rng, c=0.2)
        snow(t, cx, -7.2, 30.7, 1.0, 0.75, 0.7, rng, (cx - 1.0, cx + 1.0, -8, 0, 32), 0.3, 6)
        # outer bay to the seam: masonry and living rock
        x0, x1 = sorted((s * 14.2, s * (16 - EDGE)))
        for lv, q in ((0, p), (16, t)):
            ash(q, x0, x1, lv + 0.05, lv + 2.2, -5.2, -6.95, rng)
            for z0, z1 in zip(COURSES, COURSES[1:]):
                ash(q, x0, x1, lv + z0 + 0.05, lv + z1 - 0.05, -5.2, -6.35 - rng.uniform(0, 0.12), rng)
            frieze(q, x0, x1, lv + 11.95, lv + 14.35, -6.75, rng, 9)
            ash(q, x0, x1, lv + 14.45, lv + 16 - TUCK, -5.2, -6.7, rng)
        lim = (x0 + 0.03, x1 - 0.03, -8.0, 0.0, h)       # not coplanar with the masonry behind
        crag(p, s * 15.4, -6.6, 0, 6.8, 1.3, 1.4, rng, lim)
        crag(p, s * 14.9, -7.2, 0, 3.6, 1.0, 0.8, rng, lim)
        snow(p, s * 15.3, -6.7, 6.6, 0.95, 0.9, 0.6, rng, lim, 0.3, 6)
    # --- wall field around the arch
    ashlar(p, -10.2, 10.2, [11.05, 13.2, 15.2, 17.2, 19.2, 21.2], -5.0, -6.3, rng, 1.9, 3.2,
           lambda a, b, z0, z1: math.hypot(0 if a < 0 < b else min(abs(a), abs(b)), max(0, z0 - GATE_Z)) < 8.0, 0.1)
    # rune lintel
    plate(t, [(-10.2, 21.4), (10.2, 21.4), (10.2, 24.4), (-10.2, 24.4)], -5, -6.6, DARK, 0.05, 1.05)
    for z0, z1 in ((21.25, 21.75), (24.05, 24.55)):
        plate(t, [(-10.2, z0), (10.2, z0), (10.2, z1), (-10.2, z1)], -5, -7.15, GOLD, 0.13)
    for i, x in enumerate((-8.6, -7.0, -5.4, -3.8, 3.8, 5.4, 7.0, 8.6)):
        rune(k.neon, x, 22.15, 1.5, -6.6, i, (AMBER,) * 3)
    # shield with the hammer emblem over the keystone
    for i, y0, y1, col in ((0.0, -6.4, -7.65, GOLD), (0.42, -7.6, -7.78, NAVY)):
        w = 2.45 - i
        plate(t, [(0, 18.35 + i * 1.4), (w, 20.6 + i * 0.3), (w, 24.4 - i), (0, 25.2 - i), (-w, 24.4 - i), (-w, 20.6 + i * 0.3)], y0, y1, col, 0 if i else 0.12)
    hammers(t, 0, 22.0, 1.15, -7.8)
    # lit gallery under a battlement relief
    for x in (-6.0, 0.0, 6.0):
        window(k, t, x, 25.95, 1.9, 2.5, -6.2)
    ashlar(t, -9.7, 9.7, [24.6, 26.8, 28.9], -5.2, -6.2, rng, 1.9, 2.8, lambda a, b, z0, z1: any(abs((a + b) / 2 - x) < 1.35 for x in (-6, 0, 6)), 0.05)
    w = 19.4 / 7
    for i in range(7):
        x = -9.7 + w * (i + 0.5)
        plate(t, [(x - 0.55, 29.0), (x + 0.55, 29.0), (x + 0.75, 29.95), (x - 0.75, 29.95)], -5.2, -7.2, GOLD if i % 2 else PALE, 0.12)
        ash(t, x - w / 2 + 0.04, x + w / 2 - 0.04, 29.95, 30.9 if i % 2 else h - TUCK, -5.2, -7.6, rng, c=0.2)
        if i % 2:
            snow(t, x, -6.9, 30.9, 1.3, 0.7, 0.65, rng, (x - 1.33, x + 1.33, -8, 0, 32), 0.3, 7)
    for s in (-1, 1):                                        # passage lanterns on the rear rib, out of the swing path of the doors
        cbox(p, *sorted((s * 7.7, s * 8.8)), RIB_Y[1] - 0.45, RIB_Y[1] + 0.45, 8.2, 8.6, GOLD, 0.08)
        lantern(k, s * 8.2, RIB_Y[1], 8.6, 0.75)
    return k


# ------------------------------------------------------------------ viaduct
SPAN_N, SPAN_SPRING, SPAN_A = 11, 2.6, 13.0
SPAN_CROWN = SPAN_SPRING + 10.0 / math.cos(math.pi / SPAN_N / 2)   # the flat keystone facet lies at z = 12.6


def span_arc(i, grow=0.0):
    a = math.pi - math.pi * i / SPAN_N
    return (math.cos(a) * (SPAN_A + grow), SPAN_SPRING + math.sin(a) * (SPAN_CROWN - SPAN_SPRING + grow))


def viaduct_joint(p, x):
    """End face with exactly the vertices of VIADUCT_END; the field below the deck is a recessed bed of cut stones."""
    own, hint, d = random.Random(6), Vector((0, 0, 8)), math.copysign(0.22, x)
    p.poly([(x, y, z) for y, z in VIADUCT_END[1:-1]], SHELL[0], hint)
    o, q = [(x, -7.2, 0), (x, 7.2, 0), (x, 7.2, 13.6), (x, -7.2, 13.6)], [(x - d, -6.4, 0.8), (x - d, 6.4, 0.8), (x - d, 6.4, 12.8), (x - d, -6.4, 12.8)]
    for i in range(4):
        j = (i + 1) % 4
        p.poly([o[i], o[j], q[j], q[i]], SHELL[0], hint, tint=1.1)
    coursed(p, lambda y, z: Vector((x - d, y, z)), -6.4, 6.4, 0.8, 12.8, hint, own)


def viaduct_body(p, half):
    """Long faces of the shared section above the feet, and the two end faces."""
    n = len(VIADUCT_END)
    area = sum(VIADUCT_END[i][0] * VIADUCT_END[(i + 1) % n][1] - VIADUCT_END[(i + 1) % n][0] * VIADUCT_END[i][1] for i in range(n))
    for (y0, z0), (y1, z1) in zip(VIADUCT_END, VIADUCT_END[1:]):
        if z0 == 0 or z1 == 0:
            continue
        ny, nz = ((z1 - z0), -(y1 - y0)) if area > 0 else (-(z1 - z0), (y1 - y0))
        mid = Vector((0, (y0 + y1) / 2 - ny * 0.01, (z0 + z1) / 2 - nz * 0.01))
        p.poly([(-half, y0, z0), (half, y0, z0), (half, y1, z1), (-half, y1, z1)], SHELL[1 if z0 == z1 else 0], mid)
    for x in (-half, half):
        viaduct_joint(p, x)


def viaduct_deck(k, half, rng):
    """Paving, parapet stones, corbels and gold string course shared by span and pier. Stones stop EDGE short of the ends."""
    p = k.body
    ys = [-6.75, -4.0, -1.4, 1.3, 4.1, 6.75]
    for y0, y1 in zip(ys, ys[1:]):
        cuts = [-half + EDGE]
        cuts.append(cuts[0] + rng.uniform(1.6, 3.6))
        while half - cuts[-1] > 4.4:
            cuts.append(cuts[-1] + rng.uniform(2.6, 4.0))
        cuts.append(half - EDGE)
        for x0, x1 in zip(cuts, cuts[1:]):
            c, tint = rng.choice(STONES)[1], rng.uniform(0.92, 1.06)
            cx, cy, hx, hy = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2 - 0.06, (y1 - y0) / 2 - 0.06
            q = tn.rect(cx, cy, 16.0, hx - 0.16, hy - 0.16)
            p.solid(tn.rect(cx, cy, DECK_BED, hx, hy), q, (c, c, c), tint=tint, caps=False)
            p.poly(q, c, Vector((cx, cy, 15)), tint=tint)
    for s in (0, 180):
        k.place(turn(s))
        plate(p, [(-half + EDGE, 14.5), (half - EDGE, 14.5), (half - EDGE, 15.0), (-half + EDGE, 15.0)], -7.0, -8.3, GOLD, 0.12)
        for i in range(round(half / 2)):                     # merlon rhythm: high coping, low coping
            x0, x1 = -half + i * 4 + EDGE, -half + (i + 1) * 4 - EDGE
            cbox(p, x0, x1, -8.12, -6.68, 17.7, 18.7 if i % 2 else 19.0, rng.choice(STONES), 0.2, rng.uniform(0.95, 1.08))
            ash(p, x0, x1, 15.05, 17.65, -7.0, -8.1, rng)
            for a, b in ((x0, x0 + 1.95), (x0 + 1.95, x1)):  # inner side, towards the deck
                q = [(a + 0.03, -6.66, 16.0), (b - 0.03, -6.66, 16.0), (b - 0.03, -6.66, 17.7), (a + 0.03, -6.66, 17.7)]
                p.poly(q, rng.choice(STONES)[0], Vector((a, -7, 17)), tint=rng.uniform(1.2, 1.4))
            plate(p, [(x0 + 0.05, 13.55), (x0 + 1.0, 13.55), (x0 + 1.15, 14.45), (x0, 14.45)], -7.0, -8.05, rng.choice(STONES), 0.12)
    k.place(Matrix.Identity(4))


def build_span(rng):
    k = Kit()
    p, t = k.body, k.trim
    half = 16.0
    for s in (-1, 1):
        k.glow(0, s * 7.4, 20.1, 5.5, 0.8)
    viaduct_body(p, half)
    pts = [(-SPAN_A, 0.0)] + [span_arc(i) for i in range(SPAN_N + 1)] + [(SPAN_A, 0.0)]
    hint = Vector((0, 0, 15))
    for y in (-7.2, 7.2):
        for a, b in zip(pts[1:-1], pts[2:-1]):
            p.poly([(a[0], y, a[1]), (b[0], y, b[1]), (b[0], y, 13.6), (a[0], y, 13.6)], SHELL[0], hint)
        for s in (-1, 1):
            p.poly([(s * half, y, 0), (s * SPAN_A, y, 0), (s * SPAN_A, y, 13.6), (s * half, y, 13.6)], SHELL[0], hint)
    for i, (a, b) in enumerate(zip(pts, pts[1:])):           # soffit in painted stones
        mid = Vector(((a[0] + b[0]) / 2 * 1.3, 0, (a[1] + b[1]) / 2 + 3))
        for j, (y0, y1) in enumerate(((-7.2, -2.4), (-2.4, 2.4), (2.4, 7.2))):
            p.poly([(a[0], y0, a[1]), (b[0], y0, b[1]), (b[0], y1, b[1]), (a[0], y1, a[1])], STONES[(i + j) % 5][0], mid, tint=rng.uniform(0.85, 1.05))
    for s in (-1, 1):
        p.poly([(s * half, -7.2, 0), (s * SPAN_A, -7.2, 0), (s * SPAN_A, 7.2, 0), (s * half, 7.2, 0)], SHELL[2], hint)
    viaduct_deck(k, half, rng)

    def edge(z):                                             # outer edge of the voussoirs at height z
        return (SPAN_A + 1.95) * math.sqrt(max(0.0, 1 - ((z - SPAN_SPRING) / (SPAN_CROWN - SPAN_SPRING + 1.95)) ** 2))
    zs = [0.0, 2.3, 4.2, 6.1, 8.0, 9.9, 11.7, 13.5]
    for deg in (0, 180):
        k.place(turn(deg))
        for i in range(SPAN_N):
            if i != SPAN_N // 2:
                g, w = 0.012, 1.95 if i % 2 else 1.65
                plate(t, [span_arc(i + g), span_arc(i + g, w), span_arc(i + 1 - g, w), span_arc(i + 1 - g)], -7.0, -7.95 if i % 2 else -7.75,
                      PALE if i % 2 else STONES[2], 0.2, rng.uniform(0.95, 1.06), 0.03, rng)
        m = SPAN_N // 2
        plate(t, [span_arc(m), span_arc(m - 0.15, 2.4), span_arc(m + 1.15, 2.4), span_arc(m + 1)], -7.0, -8.35, PALE, 0.22)
        diamond(t, 0, 13.85, 0.95, -8.3)
        for s in (-1, 1):
            ash(t, *sorted((s * (SPAN_A + 0.02), s * (half - EDGE))), 0.03, 2.3, -7.0, -8.1, rng)
            for z0, z1 in zip(zs[1:], zs[2:]):
                a, b = sorted((s * (edge(z0 + 0.6) - 0.35), s * (half - EDGE)))
                if b - a > 0.9:
                    ashlar(t, a, b, [z0, z1], -7.0, -7.6, rng, 1.9, 3.4, None, 0.12)
    k.place(Matrix.Identity(4))
    for s in (-1, 1):                                        # lantern post in the middle of each parapet
        cbox(p, -0.95, 0.95, *sorted((s * 6.6, s * 8.3)), 18.4, 19.35, STONES[2], 0.18)
        lantern(k, 0, s * 7.4, 19.35, 0.72)
    return k


def build_pier(rng):
    k = Kit()
    p, t = k.body, k.trim
    half = 8.0
    for x in (-3.6, 3.6):
        for y in (-8.2, 8.2):
            k.glow(x, y, 21.0, 4.0, 0.5)
    viaduct_body(p, half)
    for y in (-7.2, 7.2):
        p.poly([(-half, y, 0), (half, y, 0), (half, y, 13.6), (-half, y, 13.6)], SHELL[0], Vector((0, 0, 8)))
    p.poly([(-half, -7.2, 0), (half, -7.2, 0), (half, 7.2, 0), (-half, 7.2, 0)], SHELL[2], Vector((0, 0, 8)))
    viaduct_deck(k, half, rng)
    for deg in (0, 180):
        k.place(turn(deg))
        for a, b in ((-half + EDGE, -4.4), (4.4, half - EDGE)):
            ash(t, a, b, 0.03, 2.3, -7.0, -8.1, rng)
            ashlar(t, a, b, [2.3, 4.2, 6.1, 8.0, 9.9, 11.7, 13.5], -7.0, -7.6, rng, 1.6, 2.6, None, 0.12)
        # projecting buttress with banner, gold bands and two lanterns
        cbox(p, -5.2, 5.2, -9.9, -7, 0, 1.7, STONES[4], 0.3, bottom=False)
        cbox(p, -4.8, 4.8, -9.6, -7, 1.7, 3.0, STONES[2], 0.35)
        for i, (z0, z1) in enumerate(zip([3.05, 5.0, 7.0, 9.0, 11.0], [5.0, 7.0, 9.0, 11.0, 13.0])):
            j = i % 2
            for a, b in ((-4.4, -1.4 + j), (-1.4 + j, 1.4 + j), (1.4 + j, 4.4)):
                ash(t, a + 0.04, b - 0.04, z0 + 0.04, z1 - 0.04, -7.0, -9.05 - rng.uniform(0, 0.1), rng, c=0.2)
        cbox(p, -4.7, 4.7, -9.35, -7, 13.0, 13.5, GOLD, 0.12)
        cbox(p, -4.9, 4.9, -9.6, -7, 13.5, 14.5, STONES[2], 0.15)
        cbox(p, -5.1, 5.1, -9.75, -7, 14.5, 15.0, GOLD, 0.12)
        cbox(p, -4.9, 4.9, -8.3, -6.6, 15.9, 18.9, STONES[1], 0.05, bottom=False)
        ashlar(p, -4.9, 4.9, [15.05, 17.1, 18.9], -8.0, -9.5, rng, 2.4, 3.6)
        cbox(p, -5.05, 5.05, -9.65, -6.6, 18.9, 19.5, PALE, 0.2)
        banner(t, 0, 4.0, 12.6, 4.2, -9.15)
        diamond(p, 0, 17.0, 1.15, -9.55)
        for x in (-3.6, 3.6):
            cbox(p, x - 0.8, x + 0.8, -9.0, -7.4, 19.4, 20.1, STONES[0], 0.15, bottom=False)
            lantern(k, x, -8.2, 20.1, 0.8)
        lim = (-7.9, 7.9, -10.4, 0, 16)
        for x, y, z1, rx, ry in ((-6.6, -8.4, 3.4, 1.4, 1.1), (6.5, -8.5, 2.6, 1.3, 1.0), (-5.0, -9.5, 1.7, 1.0, 0.8)):
            crag(p, x, y, 0, z1, rx, ry, rng, lim, n=6)
            snow(p, x, y, z1 - 0.1, rx * 0.72, ry * 0.7, 0.5, rng, lim, 0.25, 6)
    k.place(Matrix.Identity(4))
    return k


# ------------------------------------------------------------------ stairs, rail, cart, crystal, tile, mound
STEPS, RUN = 16, 32.0
CHEEK = 6.4                                                  # half width of the free flight


def build_stairs(rng):
    """Rise 16 over run 32: 16 steps of 1 x 2 studs; low end at y = -16, top flush with a cliff level at y = +16."""
    k = Kit()
    p, t = k.body, k.trim
    for x in (-7.22, 7.22):
        k.glow(x, -14.9, 5.0, 6.0)
        k.glow(x, 14.9, 21.0, 6.0)
    y0, d, g = -RUN / 2, RUN / STEPS, 0.16
    for i in range(STEPS):
        z, y = float(i), y0 + i * d
        cuts = [-CHEEK]
        while CHEEK - cuts[-1] > 4.6:
            cuts.append(cuts[-1] + rng.uniform(2.3, 4.2))
        cuts.append(CHEEK)
        for a, b in zip(cuts, cuts[1:]):
            c, tt = rng.choice(STONES), rng.uniform(0.93, 1.07)
            hint = Vector(((a + b) / 2, y + 1.2, z + 0.4))
            a, b = a + 0.04, b - 0.04
            p.poly([(a, y, z), (b, y, z), (b, y, z + 1 - g), (a, y, z + 1 - g)], c[0], hint, tint=tt * 0.92)
            p.poly([(a, y, z + 1 - g), (b, y, z + 1 - g), (b, y + g, z + 1), (a, y + g, z + 1)], PALE[1], hint, tint=tt * 1.05)
            p.poly([(a, y + g, z + 1), (b, y + g, z + 1), (b, y + d, z + 1), (a, y + d, z + 1)], c[1], hint, tint=tt)
        # dark bed behind the joints between the stones
        c = CHEEK
        p.poly([(-c, y + 0.05, max(0.0, z - 0.03)), (c, y + 0.05, max(0.0, z - 0.03)), (c, y + 0.05, z + 0.97), (-c, y + 0.05, z + 0.97)], DARK[0], Vector((0, y + 3, z)))
        ye = min(y + d + 0.05, 16.0)
        p.poly([(-c, y + 0.05, z + 0.97), (c, y + 0.05, z + 0.97), (c, ye, z + 0.97), (-c, ye, z + 0.97)], DARK[1], Vector((0, y, z - 3)))
    hint = Vector((0, 4, 4))
    p.poly([(-7.5, 16, 0), (7.5, 16, 0), (7.5, 16, 16), (-7.5, 16, 16)], ROCKS[1][0], hint)
    p.poly([(-7.5, -16, 0), (7.5, -16, 0), (7.5, 16, 0), (-7.5, 16, 0)], SHELL[2], hint)
    for s in (-1, 1):                                        # stepped cheek walls: 8 blocks of 4 studs
        for i in range(8):
            y, zt = y0 + i * 4, i * 2 + 3.4
            tt = rng.uniform(0.95, 1.06)
            cbox(p, *sorted((s * (CHEEK - 0.02), s * 7.9)), y + 0.03, y + 3.97, max(0.0, i * 2 - 0.4), zt - 0.62, STONES[(i * 2 + (s > 0)) % 5], 0.05, tt, bottom=False)
            cbox(p, *sorted((s * (CHEEK - 0.12), s * 8.0)), y, y + 4.0, zt - 0.62, zt, PALE, 0.2, tt)
            if i in (1, 3, 5):
                snow(t, s * 7.2, y + 2.3, zt, 0.75, 1.5, 0.5, rng, None, 0.3, 7)
        k.place(turn(90 * s))                                # masonry of the outer side: local x runs along the flight
        for i in range(8):
            a, b = sorted(((y0 + i * 4) * s, (y0 + i * 4 + 4) * s))
            top, z = max(0.0, i * 2 - 0.4), 0.0
            t.poly([(a, -7.45, 0), (b, -7.45, 0), (b, -7.45, top + 0.3), (a, -7.45, top + 0.3)], SHELL[0], Vector((0, 0, 3)))
            course = 0
            while z < top - 0.05:
                z1 = z + 2.0 if top - z > 2.8 else top
                m = [a, (a + b) / 2 + rng.uniform(-0.6, 0.6), b] if (course + i) % 2 else [a, b]
                for x0, x1 in zip(m, m[1:]):
                    ash(t, x0 + 0.04, x1 - 0.04, z + 0.04, z1 - 0.04, -7.3, -7.78 - rng.uniform(0, 0.12), rng)
                z, course = z1, course + 1
            if i % 2 == 0:                                   # carved rhomb on every second cheek block
                diamond(t, (a + b) / 2, i * 2 + 1.2, 0.8, -7.88)
        k.place(Matrix.Identity(4))
        for y, zb, top in ((-14.9, 0.0, 4.0), (14.9, 15.6, 19.8)):   # lantern posts at both ends
            x0, x1 = sorted((s * 6.42, s * 8.04))
            ya, yb = (-16.04, -13.7) if y < 0 else (13.7, 15.94)    # inside the cheek block, not coplanar
            cbox(p, x0, x1, ya, yb, zb, top - 0.9, STONES[1], 0.1, 1.05, bottom=False)
            cbox(p, x0, x1, ya, yb, top - 0.9, top - 0.5, GOLD, 0.1)
            cbox(p, x0, x1, ya, yb, top - 0.5, top, PALE, 0.2)
            lantern(k, s * 7.22, y, top, 0.85)
        diamond(t, s * 7.22, 1.9, 0.8, -16.02)
    return k


RAIL_TOP, GAUGE = 1.1, 4.0


def build_rail(rng):
    """Straight track along y, one 16 stud cell; rails run exactly from y = -8 to y = +8 at x = -2 and +2."""
    k = Kit()
    p = k.body
    p.solid(tn.rect(0, 0, 0, 3.7, 8), tn.rect(0, 0, 0.32, 3.1, 8), ("#5F5B62", "#6E6A71", "#3E3C44"))
    placed = 0
    for _ in range(400):                                     # ballast stones, not on the rails
        x, y = rng.uniform(-3.4, 3.4), rng.uniform(-7.4, 7.4)
        if abs(abs(x) - 2) < 0.5 or placed >= 46:
            continue
        placed += 1
        s = rng.uniform(0.25, 0.5)
        tn.block(p, x, y, 0.05 if abs(x) > 3.1 else 0.25, s * 2, s * 1.6, rng.uniform(0.25, 0.42), rng.choice(ROCKS), rng, taper=0.65, yaw_deg=80, jit=0.03)
    for i in range(6):                                       # sleepers on a 16 / 6 pitch, so the rhythm continues over the joint
        y = -8 + (i + 0.5) * 16 / 6
        k.place(turn(rng.uniform(-2.5, 2.5), rng.uniform(-0.12, 0.12), y))
        w = rng.uniform(3.15, 3.45)
        cbox(p, -w, w, -0.55, 0.55, 0.3, 0.78, WOOD[i % 3], 0.1, rng.uniform(0.92, 1.05))
        k.place(turn(0, 0, y))
        for s in (-1, 1):
            cbox(p, s * 2 - 0.62, s * 2 + 0.62, -0.4, 0.4, 0.72, 0.88, GOLD if i % 2 else IRON, 0.04, bottom=False)
    k.place(Matrix.Identity(4))
    steel = ("#6B6A78", "#B9BAC8", "#3D3C47")
    for s in (-1, 1):
        for w, z0, z1, c in ((0.34, 0.76, 0.86, IRON), (0.13, 0.86, 0.96, IRON), (0.24, 0.94, RAIL_TOP, steel)):
            p.solid(tn.rect(s * 2, 0, z0, w, 8.0), tn.rect(s * 2, 0, z1, w, 8.0), c)
    return k


def shard(p, x, y, z, r, h, lx, ly, cols, rng, n=6):
    """Leaning six-sided crystal with an off-centre point; facets alternate in brightness."""
    ph = rng.uniform(0, 1)
    lean = Vector((lx, ly, 0))
    a = tn.ring(x, y, z, r * 0.82, r * 0.82, n, ph)
    b = [q + Vector((0, 0, h * 0.68)) + lean * 0.68 for q in tn.ring(x, y, z, r, r, n, ph)]
    tip = Vector((x, y, z + h)) + lean + Vector((r * 0.2, -r * 0.15, 0))
    hint = Vector((x, y, z + h * 0.4)) + lean * 0.4
    for i in range(n):
        k = (i + 1) % n
        f = (1.0, 1.22, 0.86)[i % 3]
        p.poly([a[i], a[k], b[k], b[i]], cols[0], hint, tint=f)
        p.poly([b[i], b[k], tip], cols[1], hint, tint=f)


def build_cart(rng):
    """Ore cart; travels along y, wheels at x = -2 and +2 stand on z = 0 (place it at the rail top)."""
    k = Kit()
    p = k.body
    for s in (-1, 1):                                        # chassis and wheels
        cbox(p, s * 1.35 - 0.25, s * 1.35 + 0.25, -3.1, 3.1, 0.95, 1.5, WOOD[1], 0.08)
        for y in (-1.9, 1.9):
            for r, x0, x1, c in ((0.95, 1.72, 2.28, IRON), (0.62, 1.68, 2.36, STONES[4]), (0.26, 1.7, 2.5, GOLD)):
                a = [Vector((s * x0, y + math.sin(j * math.pi / 5) * r, 0.95 - math.cos(j * math.pi / 5) * r)) for j in range(10)]
                p.solid(a, [Vector((s * x1, q.y, q.z)) for q in a], (c[0],) * 3, tint=1.0 if r > 0.9 else 1.15)
    for y in (-3.35, 3.35):                                  # buffers and coupling
        cbox(p, -1.7, 1.7, y - 0.22, y + 0.22, 0.93, 1.44, IRON, 0.08)
        cbox(p, -0.35, 0.35, y - 0.55, y + 0.55, 1.1, 1.4, GOLD, 0.06)
    z0, z1, bx, by, tx, ty = 1.5, 4.9, 1.75, 2.65, 2.65, 3.55   # flared tub of planks
    for face in range(4):
        hw0, hw1, d0, d1 = (by, ty, bx, tx) if face % 2 else (bx, tx, by, ty)
        k.place(turn(90 * face))

        def rim(f, y_in, y_out, w=None):                     # line across the sloping side at height fraction f
            hw = hw0 + (hw1 - hw0) * f if w is None else w
            y, z = -(d0 + (d1 - d0) * f), z0 + (z1 - z0) * f
            return [Vector((-hw, y - y_out, z)), Vector((hw, y - y_out, z)), Vector((hw, y + y_in, z)), Vector((-hw, y + y_in, z))]
        for j in range(4):
            out = 0.05 * (j % 2)
            p.solid(rim(j / 4, 0.4, out), rim((j + 1) / 4 - 0.012, 0.4, out), WOOD[(j + face) % 3], tint=rng.uniform(0.92, 1.08))
        for fx in (-0.55, 0.55):                             # iron straps
            a, b = rim(0, 0.1, 0.1, 0.2), rim(1, 0.1, 0.1, 0.2)
            p.solid([q + Vector((fx * hw0 * 1.1, 0, 0)) for q in a], [q + Vector((fx * hw1 * 1.1, 0, 0)) for q in b], IRON, tint=1.1)
        cbox(p, -hw1 - 0.12, hw1 + 0.12, -d1 - 0.2, -d1 + 0.42, z1 - 0.1, z1 + 0.38, WOOD[2], 0.1)
        p.solid(tn.rect(hw0, -d0, z0, 0.24, 0.24), tn.rect(hw1, -d1, z1 + 0.45, 0.3, 0.3), GOLD)     # gold corner irons
    for deg in (0, 180):
        k.place(turn(deg))
        diamond(p, 0, 3.3, 0.85, -3.28)
    k.place(Matrix.Identity(4))
    # load: grey ore, gold nuggets, a few blue crystals
    p.poly([(-2.4, -3.3, 4.6), (2.4, -3.3, 4.6), (2.4, 3.3, 4.6), (-2.4, 3.3, 4.6)], DARK[0], Vector((0, 0, 0)))
    lim = (-2.1, 2.1, -3.0, 3.0, 9)
    for x, y, z, r, c in ((-1.4, -2.2, 4.4, 1.15, 0), (1.3, -2.1, 4.4, 1.1, 1), (0, -1.0, 4.7, 1.25, 2), (-1.5, 0.2, 4.4, 1.15, 1), (1.6, 0.3, 4.4, 1.1, 0), (0.1, 1.2, 4.8, 1.3, 0),
                          (-1.3, 2.3, 4.4, 1.1, 2), (1.3, 2.3, 4.4, 1.15, 1), (0, -2.5, 4.4, 0.9, 1)):
        crag(p, x, y, z - 0.3, z + r * 1.25, r, r, rng, lim, n=6, cols=ROCKS[c], waist=0.5, top=0.5)
    for x, y, z, r in ((-0.8, -1.6, 5.3, 0.45), (1.0, 1.4, 5.6, 0.5), (-1.0, 1.3, 5.5, 0.4), (0.9, -1.3, 5.4, 0.4)):
        crag(p, x, y, z, z + r * 1.8, r, r, rng, lim, n=5, cols=GOLD, waist=0.5, top=0.45)
    shard(p, -0.2, 0.2, 5.2, 0.42, 2.3, -0.35, -0.2, CRYSTAL[1], rng)
    for x, y, h, lx in ((0.5, -0.2, 1.8, 0.5), (-0.9, 0.0, 1.5, -0.75)):
        shard(k.neon, x, y, 5.2, 0.42, h, lx, -0.2, (GLOW_BLUE, "#B9ECFF", GLOW_BLUE), rng)
    return k


def build_crystal(rng):
    k = Kit()
    p = k.body
    k.lights.append({"positionStuds": [0, -0.5, 4.0], "colour": "#5FC4FF", "rangeStuds": 18.0})
    lim = (-4.6, 4.6, -4.0, 4.0, 4)
    for x, y, r, h in ((-2.4, 0.4, 1.9, 1.9), (1.9, 0.8, 2.1, 2.1), (0, -1.7, 1.9, 1.4), (-0.2, 1.9, 1.9, 1.6), (3.5, -0.8, 1.1, 1.0), (-3.3, -1.5, 1.1, 0.9)):
        crag(p, x, y, 0, h, r, r * 0.9, rng, lim, waist=0.45)
    for i, (x, y, r, h, lx, ly) in enumerate(((0.1, 0.2, 1.15, 9.2, 0.2, 0.2), (-1.5, 0.3, 0.92, 7.0, -1.6, 0.3), (1.6, 0.4, 0.95, 7.4, 1.6, 0.4), (-0.6, -1.0, 0.75, 5.2, -0.6, -1.0),
                                              (1.0, -1.1, 0.7, 4.6, 0.9, -1.0), (2.8, 0.2, 0.6, 4.3, 2.0, 0.1), (-2.8, 0.1, 0.6, 4.0, -1.9, -0.1), (0.4, 1.6, 0.8, 5.6, 0.4, 1.0))):
        shard(p, x, y, 0.4, r, h, lx, ly, CRYSTAL[(1, 0, 2, 0, 1, 1, 2, 0)[i]], rng)
    for x, y, r, h, lx, ly in ((0.3, -1.9, 0.42, 2.9, 0.1, -0.7), (-1.9, -1.2, 0.42, 3.0, -0.9, -0.6), (2.2, -1.0, 0.4, 2.7, 1.0, -0.6), (3.7, -0.7, 0.3, 1.7, 0.6, -0.2),
                               (-3.4, -1.3, 0.3, 1.6, -0.5, -0.3), (-1.2, 1.9, 0.4, 2.8, -0.6, 0.8), (1.9, 1.9, 0.4, 2.6, 0.7, 0.8)):
        shard(k.neon, x, y, 0.4, r, h, lx, ly, (GLOW_BLUE, "#B9ECFF", GLOW_BLUE), rng)
    for x, y in ((-1.2, -2.5), (1.6, -2.3)):
        snow(p, x, y, 0.7, 0.8, 0.6, 0.4, rng, lim, 0.3, 6)
    return k


def build_tile(rng):
    """8 x 8 dwarf paving: straight courses of chamfered granite slabs; edge joints are half joints, so tiles continue."""
    k = Kit()
    p = k.body
    a, bed = 4.0, 0.28
    p.solid(tn.rect(0, 0, 0, a, a), tn.rect(0, 0, bed, a, a), ("#5A5763", "#625F6B", "#3A3842"))
    for y0, y1, cuts in ((0, 2.1, [2.7, 5.0]), (2.1, 4.0, [1.3, 4.0, 6.5]), (4.0, 6.2, [3.2, 5.6]), (6.2, 8.0, [1.7, 4.4, 6.3])):
        xs = [0.0] + cuts + [8.0]
        for x0, x1 in zip(xs, xs[1:]):
            c, t = rng.choice(STONES), rng.uniform(0.9, 1.1)
            b = tn.rect((x0 + x1) / 2 - a, (y0 + y1) / 2 - a, bed, (x1 - x0) / 2 - 0.07, (y1 - y0) / 2 - 0.07)
            m = [q + Vector((0, 0, 0.1)) for q in b]
            u = []
            for q, sx, sy in zip(b, (1, -1, -1, 1), (1, 1, -1, -1)):
                u.append(Vector((q.x + sx * rng.uniform(0.2, 0.32), q.y + sy * rng.uniform(0.2, 0.32), 0.5)))
            p.solid(b, m, c, tint=t, caps=False)
            p.solid(m, u, (c[1],) * 3, tint=t * 1.08, caps=False)
            p.poly(u, c[1], Vector((u[0].x, u[0].y, -1)), tint=t)
    for x, y, r in ((-1.3, 0.0, 0.2), (1.0, -1.9, 0.16), (2.3, 2.2, 0.18), (-2.4, 2.2, 0.14)):    # grit in the joints
        tn.block(p, x, y, bed, r * 2, r * 1.6, 0.16, ROCKS[1], rng, taper=0.7, yaw_deg=40, jit=0.0)
    return k


def build_mound(rng):
    k = Kit()
    p = k.body
    for x, y, r, h in ((3.2, -1.4, 1.2, 1.7), (-3.4, 0.9, 1.1, 1.5)):      # granite tips
        crag(p, x, y, 0, h, r, r * 0.85, rng, (-9, 9, -9, 9, 9), n=6)
    for x, y, rx, ry, h in ((0.2, 0.4, 3.0, 2.5, 3.0), (-2.4, 0.2, 2.2, 1.9, 2.0), (2.5, 0.6, 2.1, 1.9, 2.2), (-1.0, -1.6, 2.0, 1.4, 1.5), (1.5, -1.6, 1.8, 1.3, 1.2), (-4.0, -0.7, 1.0, 0.9, 0.8), (4.2, 0.9, 1.0, 0.9, 0.9)):
        pts, ph = [], rng.uniform(0, 1)
        for z, s in ((0.0, 1.0), (h * 0.42, 0.97), (h * 0.8, 0.72), (h, 0.36)):
            for q in tn.ring(x, y, z, rx * s, ry * s, 8, ph):
                dx, dy, dz = rng.uniform(-0.09, 0.09) * rx, rng.uniform(-0.09, 0.09) * ry, rng.uniform(-0.05, 0.05) * h if z else 0
                pts.append(q + Vector((dx, dy, dz)))
        tn.hull_part(p, pts, SNOW, rng, noise=0.015)
    return k


# ------------------------------------------------------------------ further cliff pieces
def beam(p, a, b, w, d, cols, tint=1.0, twist=0.0):
    """Squared timber or bar from a to b, w x d thick."""
    a, b = Vector(a), Vector(b)
    v = b - a
    rot = (v.to_track_quat("Z", "Y").to_matrix()) @ Matrix.Rotation(math.radians(twist), 3, "Z")
    tn.obox(p, (a + b) / 2, (w / 2, d / 2, v.length / 2), rot, cols, tint=tint)


def pilaster(p, x, z1, rng, w=1.2, y=-7.35):
    """Engaged pillar in front of the masonry with foot, gold collar and head."""
    cbox(p, x - w - 0.3, x + w + 0.3, y - 0.45, -5.2, 0, 1.5, STONES[4], 0.22, bottom=False)
    zs = [1.55, 4.2, 6.6, 9.2, z1 - 1.5]
    for a, b in zip(zs, zs[1:]):
        ash(p, x - w, x + w, a + 0.04, b - 0.04, -5.2, y, rng, c=0.2)
    cbox(p, x - w - 0.15, x + w + 0.15, y - 0.2, -5.2, z1 - 1.5, z1 - 1.05, GOLD, 0.1)
    cbox(p, x - w - 0.3, x + w + 0.3, y - 0.4, -5.2, z1 - 1.05, z1, STONES[2], 0.18)


def build_cliff_wall_b(rng):
    """Mostly living rock: a high mass on the left, a lower one on the right, between them a small carved facade."""
    k = Kit()
    p = k.body
    lim = cliff_shell(k, 16.0, rng)
    x0, x1 = -3.6, 10.6

    def out(a, b, z0, z1):
        return not x0 - 0.8 * math.sin(z0) < (a + b) / 2 < x1 + 0.8 * math.sin(z0 * 1.4)
    ashlar(p, -6.4, 13.0, [0, 2.25], -5.2, -6.95, rng, 3.0, 4.6, out)
    ashlar(p, -6.4, 13.0, COURSES, -5.2, -6.35, rng, 2.0, 3.4, out, 0.3)
    frieze(p, -4.6, 11.6, 11.95, 14.35, -6.75, rng, 4.05)
    ashlar(p, -5.0, 12.4, [14.4, LEVEL], -5.2, -6.7, rng, 2.4, 4.0)
    for x in (-1.0, 8.0):
        pilaster(p, x, 11.9, rng)
    plate(p, [(1.0, 3.6), (6.0, 3.6), (6.0, 10.4), (1.0, 10.4)], -6.0, -6.75, PALE, 0.2)       # carved panel
    plate(p, [(1.5, 4.1), (5.5, 4.1), (5.5, 9.9), (1.5, 9.9)], -6.7, -6.78, DARK)
    diamond(p, 3.5, 7.0, 2.2, -6.78)
    for x, z in ((2.1, 9.3), (4.9, 9.3)):
        diamond(p, x, z, 0.42, -6.76)
    rocks(p, ((-14.3, -5.4, 8.0, 17.6, 3.0, 2.4), (-9.6, -5.2, 7.6, 17.4, 3.6, 2.4), (-5.8, -5.5, 7.0, 14.4, 2.5, 2.1), (-12.2, -6.1, 3.6, 12.2, 3.0, 1.9), (-7.8, -6.1, 3.0, 10.2, 2.8, 1.9),
              (-15.0, -6.5, 0, 6.6, 2.1, 1.4), (-10.8, -6.9, 0, 7.4, 2.6, 1.1), (-6.4, -6.9, 0, 5.0, 2.3, 1.1), (-13.2, -7.4, 0, 2.9, 1.5, 0.6),
              (13.8, -5.2, 7.5, 13.6, 2.7, 2.1), (12.4, -5.9, 0, 8.8, 2.3, 1.7), (15.2, -6.2, 0, 10.6, 1.9, 1.7), (14.2, -7.0, 0, 4.2, 1.9, 1.0), (11.2, -7.3, 0, 2.2, 1.2, 0.7)),
          rng, lim, (2, 3, 4, 5, 6, 9, 10, 12))
    snow(p, 3.5, -7.1, 14.42, 3.6, 0.75, 0.55, rng, lim, 0.45, 9)
    snow(p, 8.0, -7.3, 11.9, 1.4, 0.55, 0.45, rng, lim, 0.3, 7)
    return k


def build_cliff_wall_c(rng):
    """16 studs straight: closed masonry with a buttress and a banner, a few rocks at the foot."""
    k = Kit()
    p = k.body
    lim = cliff_shell(k, 8.0, rng)
    e = 8 - EDGE
    ashlar(p, -e, e, [0, 2.25], -5.2, -6.95, rng, 3.0, 4.6)
    ashlar(p, -e, e, COURSES, -5.2, -6.35, rng, 2.0, 3.6, lambda a, b, z0, z1: abs((a + b) / 2) < 1.2, 0.3)
    frieze(p, -e, -2.7, 11.95, 14.35, -6.75, rng, 5.2)
    frieze(p, 2.7, e, 11.95, 14.35, -6.75, rng, 5.2)
    ashlar(p, -e, e, [14.4, LEVEL], -5.2, -6.7, rng, 2.4, 4.0)
    cbox(p, -3.0, 3.0, -7.95, -5.2, 0, 1.8, STONES[4], 0.28, bottom=False)
    for i, (z0, z1) in enumerate(zip([1.85, 4.2, 6.6, 9.0, 11.3], [4.2, 6.6, 9.0, 11.3, 13.4])):
        cut = [-2.5, 2.5] if i % 2 else [-2.5, rng.uniform(-0.5, 0.5), 2.5]
        for a, b in zip(cut, cut[1:]):
            ash(p, a + 0.03, b - 0.03, z0 + 0.04, z1 - 0.04, -5.2, -7.25, rng, c=0.22)
    cbox(p, -2.7, 2.7, -7.6, -5.2, 13.4, 13.9, GOLD, 0.12)
    cbox(p, -2.95, 2.95, -7.85, -5.2, 13.9, LEVEL - TUCK, STONES[2], 0.25)
    banner(p, 0, 3.6, 12.7, 3.4, -7.33)
    rocks(p, ((-6.0, -6.7, 0, 5.4, 1.9, 1.3), (-4.0, -7.2, 0, 2.8, 1.4, 0.8), (6.3, -6.9, 0, 3.6, 1.7, 1.1), (4.2, -7.4, 0, 1.8, 1.1, 0.6)), rng, lim, (0, 1, 2))
    snow(p, -5.4, -6.9, 14.42, 1.7, 0.65, 0.5, rng, lim, 0.4, 7)
    snow(p, 5.6, -6.9, 14.42, 1.4, 0.6, 0.45, rng, lim, 0.4, 7)
    return k


def build_cliff_corner_in(rng):
    """Inner corner: joins at x = -8 (wall to the left, looks to -Y) and at y = -8 (wall turned by -90 degrees, looks to -X)."""
    k = Kit()
    p = k.body
    h, hint, own = LEVEL, Vector((2, 2, 8)), random.Random(5)
    k.glow(-7.2, -7.2, 10.2, 5.5)
    for (y0, z0), (y1, z1) in rows(1):
        p.poly([(-8, y0, z0), (y0, y0, z0), (y1, y1, z1), (-8, y1, z1)], SHELL[0], hint)
        p.poly([(y0, -8, z0), (y0, y0, z0), (y1, y1, z1), (y1, -8, z1)], SHELL[0], hint)
    joint_x(p, -8.0, 1, own)
    joint(p, lambda y, z, d: Vector((y, -8 + d, z)), Vector((1, 0, 8)), 1, own)
    rough_back(p, -8, 8, 0, h, own)
    k.place(turn(-90))                                       # the second free back at x = +8
    rough_back(p, -8, 8, 0, h, own)
    k.place(Matrix.Identity(4))
    for y, z, col in ((SEAM[0][0], 0, SHELL[2]), (SEAM[-1][0], h, ROCKS[1][1])):
        p.poly([(-8, y, z), (y, y, z), (y, -8, z), (8, -8, z), (8, 8, z), (-8, 8, z)], col, hint)
    # a pillar with a broad diagonal front fills the narrow niche and turns the band around
    e = 8 - EDGE

    def pillar(q, s, z0, z1, cols, c=0.18, tint=1.0):
        """Block with its outer faces at x = y = -q and the diagonal front at x + y = -s, chamfered top edge."""
        def ring_(i, z):
            u, d = q - i, s - 1.41 * i
            return [Vector((-4.6, -4.6, z)), Vector((-u, -4.6, z)), Vector((-u, u - d, z)), Vector((u - d, -u, z)), Vector((-4.6, -u, z))]
        low, mid, top = ring_(0, z0), ring_(0, z1 - c), ring_(c, z1)
        p.solid(low, mid, cols, caps=False, tint=tint)
        p.solid(mid, top, (cols[1],) * 3, caps=False, tint=tint * 1.12)
        p.poly(top, cols[1], Vector((-6, -6, z0)), tint=tint)
        p.poly(low, cols[2], Vector((-6, -6, z1)), tint=tint)
    pillar(e, 14.75, 0, 1.35, STONES[4], 0.25)
    pillar(e, 14.5, 1.35, 2.5, STONES[2], 0.25)
    zs = [2.55, 4.4, 6.1, 7.9, 9.9, 11.9]
    for i, (z0, z1) in enumerate(zip(zs, zs[1:])):
        pillar(e - 0.12, 14.1 + 0.12 * (i % 2), z0, z1 - 0.05, STONES[(2, 0, 2, 1, 2)[i]], 0.16, rng.uniform(1.0, 1.1))
    pillar(e - 0.02, 14.5, 11.95, 12.35, GOLD, 0.1)
    pillar(e - 0.12, 14.2, 12.35, 14.0, DARK, 0.04, 1.15)
    pillar(e - 0.02, 14.5, 14.0, 14.4, GOLD, 0.1)
    pillar(e - 0.1, 14.15, 14.45, h - TUCK, STONES[2], 0.25)
    k.glow(-7.35, -7.35, 5.2, 3.2, 0.5, light=False)         # warm shine of the signs, no extra light in Studio
    k.place(turn(-45))                                       # local -Y looks out of the corner; the cell allows |x| + |y| <= 11.24
    f = -14.1 / math.sqrt(2)
    plate(p, [(-0.88, 2.95), (0.88, 2.95), (0.88, 7.45), (-0.88, 7.45)], f + 0.3, f - 0.26, GOLD, 0.08)
    plate(p, [(-0.68, 3.15), (0.68, 3.15), (0.68, 7.25), (-0.68, 7.25)], f, f - 0.30, DARK)
    for i, z in enumerate((3.4, 4.7, 6.0)):
        rune(k.neon, 0, z, 1.0, f - 0.30, (6, 1, 5)[i], (AMBER,) * 3)
    plate(p, [(-0.3, 7.6), (0.3, 7.6), (0.62, 8.25), (-0.62, 8.25)], f + 0.3, f - 0.42, GOLD, 0.1)      # corbel of the lantern
    diamond(p, 0, 13.18, 0.78, -14.2 / math.sqrt(2), k.neon)
    snow(p, 0.1, -10.12, 14.4, 0.62, 0.3, 0.3, rng, (-0.8, 0.8, -10.36, -9.8, 15.4), 0.2, 7)
    k.place(Matrix.Identity(4))
    lim = (-e, 0, -e, 0, h - TUCK)
    rocks(p, ((-7.25, -6.75, 0, 2.5, 0.9, 0.7), (-6.85, -7.45, 0, 1.5, 0.75, 0.55)), rng, lim, (0, 1), 0.6)
    cbox(p, -7.9, -6.7, -7.9, -6.7, 8.2, 8.6, GOLD, 0.1)
    lantern(k, -7.25, -7.25, 8.6, 0.95)
    return k


def cliff_end(rng, side):
    """Closed end of a row; side = +1: the free end is at +x (joins at x = -8), side = -1: mirrored geometry."""
    k = Kit()
    k.place(Matrix.Diagonal((side, 1, 1, 1)))
    p, h, own = k.body, LEVEL, random.Random(9 + side)
    k.glow(-3.4, -7.2, 9.6, 5.0)
    w, hint = 5.6, Vector((-1, 1, 8))
    for a, b in rows(1):
        p.poly([(-8, *a), (w, *a), (w, *b), (-8, *b)], SHELL[0], hint)
    joint(p, lambda y, z, d: Vector((-8 + d, y, z)), Vector((0, 1, 8)), 1, own)
    p.poly([(w, y, z) for y, z in side_outline(1)], SHELL[0], hint)
    rough_back(p, -8, w, 0, h, own)
    y0, y1 = SEAM[0][0], SEAM[-1][0]
    p.poly([(-8, y0, 0), (w, y0, 0), (w, BACK, 0), (-8, BACK, 0)], SHELL[2], hint)
    p.poly([(-8, y1, h), (w, y1, h), (w, BACK, h), (-8, BACK, h)], ROCKS[1][1], hint)
    p.buried = lambda q: q.y > -5.4 and q.x * side < w - 0.4 and q.z < h - 0.01
    e = -8 + EDGE
    ashlar(p, e, 1.6, [0, 2.25], -5.2, -6.95, rng, 3.0, 4.4)
    ashlar(p, e, 3.4, COURSES, -5.2, -6.35, rng, 2.0, 3.2, lambda a, b, z0, z1: (a + b) / 2 > 1.6 + 1.2 * math.sin(z0 * 1.2), 0.3)
    frieze(p, e, 0.4, 11.95, 14.35, -6.75, rng, 4.0)
    ashlar(p, e, 1.4, [14.4, h], -5.2, -6.7, rng, 2.4, 4.0)
    lim = (e, BACK, -BACK, BACK, h - TUCK)
    # rock closes the end: a front group, then a row of high blocks along the free side with lower ones at their feet
    rocks(p, ((3.4, -5.0, 7.0, 17.5, 3.0, 2.6), (6.0, -3.2, 0, 17.2, 2.4, 3.0), (6.2, 1.6, 0, 17.6, 2.2, 3.2), (6.0, 5.6, 0, 17.0, 2.3, 2.8), (2.4, -6.0, 2.6, 11.0, 2.7, 1.9), (5.6, -5.6, 0, 12.4, 2.4, 2.2),
              (1.0, -6.8, 0, 6.2, 2.2, 1.2), (4.2, -7.0, 0, 7.6, 2.2, 1.0), (7.0, -5.0, 0, 6.8, 1.5, 2.0), (7.2, -1.0, 0, 9.4, 1.4, 2.2), (7.3, 3.4, 0, 7.2, 1.2, 2.2), (7.2, 6.6, 0, 4.4, 1.2, 1.6),
              (2.6, -7.5, 0, 2.6, 1.4, 0.55), (6.4, -7.2, 0, 3.0, 1.4, 0.9), (-2.0, -7.4, 0, 1.9, 1.1, 0.6)), rng, lim, (4, 5, 6, 7, 8, 9, 10, 11, 13))
    snow(p, -5.2, -6.9, 14.42, 1.8, 0.65, 0.5, rng, lim, 0.4, 7)
    cbox(p, -4.1, -2.7, -7.7, -5.4, 7.6, 8.1, GOLD, 0.1)
    lantern(k, -3.4, -7.05, 8.1, 1.0)
    return k


def build_cliff_window(rng):
    """16 studs with a lit double window between two pilasters."""
    k = Kit()
    p = k.body
    for x in (-1.9, 1.9):
        k.glow(x, -7.4, 6.4, 5.2, 0.9)
    lim = cliff_shell(k, 8.0, rng)
    e = 8 - EDGE
    ashlar(p, -e, e, [0, 2.25], -5.2, -6.95, rng, 3.0, 4.6)
    ashlar(p, -e, e, COURSES, -5.2, -6.35, rng, 1.8, 3.0, lambda a, b, z0, z1: abs((a + b) / 2) < 3.6, 0.3)
    plate(p, [(-3.9, 2.4), (3.9, 2.4), (3.9, 11.6), (-3.9, 11.6)], -5.2, -6.35, STONES[1], 0.1)
    for x in (-1.9, 1.9):
        window(k, p, x, 4.2, 2.35, 5.8, -6.45)
    cbox(p, -4.0, 4.0, -7.7, -5.2, 2.55, 3.35, PALE, 0.18)
    for x in (-3.0, 0.0, 3.0):                               # corbels below the common sill
        plate(p, [(x - 0.35, 1.5), (x + 0.35, 1.5), (x + 0.55, 2.55), (x - 0.55, 2.55)], -5.2, -7.45, GOLD if x == 0 else STONES[2], 0.12)
    for x in (-5.3, 5.3):
        pilaster(p, x, 11.9, rng, 0.95)
    frieze(p, -e, e, 11.95, 14.35, -6.75, rng, 3.97)
    ashlar(p, -e, e, [14.4, LEVEL], -5.2, -6.7, rng, 2.4, 4.0)
    snow(p, 0.9, -7.35, 3.35, 2.4, 0.42, 0.38, rng, lim, 0.3, 8)
    snow(p, -2.9, -7.4, 3.35, 0.9, 0.36, 0.32, rng, lim, 0.25, 7)
    snow(p, 5.3, -7.45, 11.9, 1.05, 0.42, 0.4, rng, lim, 0.25, 7)
    snow(p, -4.2, -6.9, 14.42, 2.1, 0.65, 0.5, rng, lim, 0.4, 7)
    rocks(p, ((-7.0, -7.3, 0, 2.2, 0.95, 0.65), (7.1, -7.2, 0, 2.9, 0.9, 0.75)), rng, lim, (1,))
    return k


def build_cliff_rune(rng):
    """16 studs with a large glowing rune tablet."""
    k = Kit()
    p = k.body
    k.glow(0, -8.2, 7.2, 7.0, 0.7)
    lim = cliff_shell(k, 8.0, rng)
    e = 8 - EDGE
    ashlar(p, -e, e, [0, 2.25], -5.2, -6.95, rng, 3.0, 4.6)
    ashlar(p, -e, e, COURSES, -5.2, -6.35, rng, 1.6, 2.6, lambda a, b, z0, z1: abs((a + b) / 2) < 4.6 and z0 > 1, 0.3)
    c = 1.5

    def tablet(i):
        x, z0, z1, q = 5.5 - i, 2.7 + i, 11.7 - i, c - i * 0.4
        return [(-x + q, z0), (x - q, z0), (x, z0 + q), (x, z1 - q), (x - q, z1), (-x + q, z1), (-x, z1 - q), (-x, z0 + q)]
    plate(p, tablet(0), -5.2, -7.3, PALE, 0.25)
    plate(p, tablet(0.55), -7.2, -7.45, GOLD, 0.08)
    plate(p, tablet(0.95), -7.4, -7.5, DARK)
    for i, (x, z) in enumerate(((-3.3, 7.6), (-1.75, 8.35), (1.75, 8.35), (3.3, 7.6), (-3.3, 4.6), (-1.75, 3.95), (1.75, 3.95), (3.3, 4.6))):
        rune(k.neon, x, z, 2.05, -7.5, i * 3 + 1, (AMBER,) * 3)
    diamond(p, 0, 7.2, 1.7, -7.5, k.neon)
    frieze(p, -e, e, 11.95, 14.35, -6.75, rng, 5.3)
    ashlar(p, -e, e, [14.4, LEVEL], -5.2, -6.7, rng, 2.4, 4.0)
    rocks(p, ((-6.6, -6.6, 0, 6.4, 1.6, 1.4), (-5.2, -7.3, 0, 2.9, 1.3, 0.7), (6.9, -6.8, 0, 4.4, 1.3, 1.2), (5.4, -7.4, 0, 2.0, 1.2, 0.6)), rng, lim, (0, 1, 2))
    snow(p, 1.2, -7.2, 11.66, 2.5, 0.45, 0.4, rng, lim, 0.25, 8)
    snow(p, 4.8, -6.9, 14.42, 2.0, 0.65, 0.5, rng, lim, 0.4, 7)
    return k


# numbers of the mountains kit (branch feat/robelior-mountains, tools/gen/robelior_volcano_kit.py), copied so that both mines fit; no geometry is shared
TUNNEL = {"portWidth": 16.0, "portHeight": 16.0, "floorZInTunnelPiece": 2.0, "passageWidth": 12.0, "passageHeight": 11.0, "betweenPosts": 13.2, "gauge": 4.0, "railTopAboveFloor": 0.45}


def build_mine_gate(rng):
    """Two levels: stone portal of the dwarves with a heavy timber frame, open into a tunnel; z = 0 is the tunnel floor."""
    k = Kit()
    p, t = k.body, k.trim
    h, hint, own, w = 32.0, Vector((0, 2, 16)), random.Random(11), TUNNEL["portWidth"] / 2
    zc = TUNNEL["portHeight"]
    for s in (-1, 1):
        k.glow(s * 13.9, -7.6, 5.4, 8.0, 1.1)
        k.glow(s * 5.0, -7.2, 13.0, 6.5, 0.9)
        k.glow(s * 5.0, 5.0, 13.0, 8.0, 1.0)
    for a, b in rows(2):
        if a[1] < zc:
            for s in (-1, 1):
                p.poly([(s * 16, *a), (s * w, *a), (s * w, *b), (s * 16, *b)], SHELL[0], hint)
        else:
            t.poly([(-16, *a), (16, *a), (16, *b), (-16, *b)], SHELL[0], hint)
    for x in (-16.0, 16.0):
        joint_x(t, x, 2, own)
    t.poly([(-16, SEAM[-1][0], h), (16, SEAM[-1][0], h), (16, BACK, h), (-16, BACK, h)], ROCKS[1][1], hint)
    rough_back(t, -w, w, zc, h, own)
    ys = [-6.0, -3.0, -0.2, 2.6, 5.4, BACK]
    for s in (-1, 1):
        rough_back(t, *sorted((s * 16.0, s * w)), 0, h, own)
        p.poly([(s * 16, SEAM[0][0], 0), (s * w, SEAM[0][0], 0), (s * w, BACK, 0), (s * 16, BACK, 0)], SHELL[2], hint)
        zs = [0, 2.8, 5.4, 8.2, 10.8, 13.4, zc]
        g = [[Vector((s * (w + (own.uniform(0.1, 0.8) if 0 < i < len(ys) - 1 and 0 < j < len(zs) - 1 else 0)), y, z)) for j, z in enumerate(zs)] for i, y in enumerate(ys)]
        for i in range(len(ys) - 1):                         # hewn tunnel walls, only recesses, so 16 studs stay clear
            for j in range(len(zs) - 1):
                col = rng.choice(ROCKS)[0]
                for tri in ((g[i][j], g[i + 1][j], g[i + 1][j + 1]), (g[i][j], g[i + 1][j + 1], g[i][j + 1])):
                    p.poly(tri, col, Vector((s * 13, 1, 8)), tint=rng.uniform(0.66, 0.86))
    for y0, y1 in zip([-6.4] + ys[1:], ys[1:]):
        p.poly([(-w, y0, zc), (w, y0, zc), (w, y1, zc), (-w, y1, zc)], rng.choice(ROCKS)[0], Vector((0, 2, 25)), tint=rng.uniform(0.9, 1.05))
    # timber sets: the front one is heavy, two lighter ones stand in the passage
    post = TUNNEL["betweenPosts"] / 2 + 0.02
    for y, d, front in ((-7.05, 0.9, True), (0.2, 0.6, False), (5.6, 0.6, False)):
        for s in (-1, 1):
            x0, x1 = sorted((s * post, s * (8.5 if front else 7.98)))
            cbox(p, x0, x1, y - d, y + d, 0 if front else 0.0, 14.4, WOOD[0 if front else 1], 0.0, rng.uniform(0.95, 1.05), bottom=False)
            for z0, z1 in ((0, 1.0), (7.0, 7.5)) if front else ((0, 0.7),):
                cbox(p, *sorted((s * (post - 0.01), s * (8.62 if front else 7.99))), y - d - 0.05, y + d + 0.12, z0, z1, IRON if z0 == 0 else GOLD, 0.08, bottom=False)
            beam(p, (s * 7.35, y, 10.3), (s * 4.5, y, 14.6), 0.95, 0.9 if front else 0.7, WOOD[2])
        a = 10.4 if front else 7.98
        cbox(p, -a, a, y - d, y + d, 14.4, 15.95, WOOD[2], 0.12, 1.0)
        for s in (-1, 1):                                    # lanterns hang below the front and the last lintel
            if y != 0.2:
                beam(p, (s * 5.0, y, 13.9), (s * 5.0, y, 14.5), 0.14, 0.14, IRON)
                lantern(k, s * 5.0, y, 11.6, 0.8)
    for s in (-1, 1):
        cbox(p, *sorted((s * 9.2, s * 10.5)), -7.98, -6.1, 14.35, 16.0, GOLD, 0.1)      # gold end caps of the lintel
        cbox(p, *sorted((s * 1.4, s * 2.6)), -7.7, -6.0, 15.95, 17.5, WOOD[1], 0.08)
        cbox(p, *sorted((s * 6.2, s * 7.4)), -7.7, -6.0, 15.95, 17.5, WOOD[1], 0.08)
    cbox(p, -9.0, 9.0, -7.9, -5.9, 17.5, 18.9, WOOD[0], 0.12)
    ashlar(p, -8.4, 8.4, [16.1, 17.45], -5.8, -6.6, rng, 2.0, 3.0)
    # stone pillars of the portal, brazier and rock beside them
    for s in (-1, 1):
        cx = s * 10.6
        cbox(p, cx - 1.95, cx + 1.95, -7.95, -5.2, 0, 2.2, STONES[4], 0.28, bottom=False)
        zs = [2.25, 4.8, 7.4, 10.0, 12.6, 14.3]
        for z0, z1 in zip(zs, zs[1:]):
            ash(p, cx - 1.65, cx + 1.65, z0 + 0.04, z1 - 0.04, -5.2, -7.4 if z0 < 14 else -7.0, rng, c=0.22)
        diamond(p, cx + s * 0.1, 8.7, 1.0, -7.4)
        ash(t, cx - 1.65, cx + 1.65, 16.1, 19.0, -5.2, -7.3, rng, c=0.22)
        x0, x1 = sorted((s * 12.6, s * (16 - EDGE)))
        ash(p, x0, x1, 0.05, 2.2, -5.2, -6.95, rng)
        ashlar(p, x0, x1, COURSES, -5.2, -6.35, rng, 1.4, 2.4, None, 0.2)
        frieze(p, x0, x1, 11.95, 14.35, -6.75, rng, 3.4)
        ash(p, x0, x1, 14.45, 16 - TUCK, -5.2, -6.7, rng)
        cbox(p, s * 13.9 - 1.05, s * 13.9 + 1.05, -7.9, -5.6, 0, 2.6, STONES[1], 0.2, bottom=False)
        brazier(k, s * 13.9, -6.95, 2.6, 0.88, rng)
    # rune lintel with the hammer shield
    plate(t, [(-12.3, 19.2), (12.3, 19.2), (12.3, 22.4), (-12.3, 22.4)], -5, -6.9, DARK, 0.05, 1.05)
    for z0, z1 in ((19.0, 19.5), (22.1, 22.6)):
        plate(t, [(-12.5, z0), (12.5, z0), (12.5, z1), (-12.5, z1)], -5, -7.4, GOLD, 0.13)
    for i, x in enumerate((-10.6, -8.8, -7.0, -5.2, 5.2, 7.0, 8.8, 10.6)):
        rune(k.neon, x, 20.05, 1.55, -6.9, i + 3, (AMBER,) * 3)
    for i, y0, y1, col in ((0.0, -6.7, -7.65, GOLD), (0.42, -7.6, -7.76, NAVY)):
        q = 2.6 - i
        plate(t, [(0, 17.4 + i * 1.4), (q, 19.7 + i * 0.3), (q, 23.6 - i), (0, 24.4 - i), (-q, 23.6 - i), (-q, 19.7 + i * 0.3)], y0, y1, col, 0 if i else 0.12)
    hammers(t, 0, 21.2, 1.2, -7.78)
    # second level: masonry on both sides, living rock breaks out above the portal
    for s in (-1, 1):
        x0, x1 = sorted((s * 12.6, s * (16 - EDGE)))
        ash(t, x0, x1, 16.05, 18.2, -5.2, -6.95, rng)
        ashlar(t, x0, x1, [18.45, 20.4, 22.6], -5.2, -6.35, rng, 1.4, 2.4, None, 0.2)
        x0, x1 = sorted((s * 6.6, s * (16 - EDGE)))
        ashlar(t, x0, x1, [22.65, 24.0, 25.9, 27.85], -5.2, -6.35, rng, 2.0, 3.4, lambda a, b, z0, z1: abs((a + b) / 2) < 8.4 - (z0 - 22) * 0.2, 0.3)
        frieze(t, x0, x1, 27.95, 30.35, -6.75, rng, 4.6)
        ashlar(t, x0, x1, [30.4, h], -5.2, -6.7, rng, 2.4, 4.0)
    lim = (-16 + EDGE, 16 - EDGE, -BACK, 2.0, h - TUCK)
    rocks(t, ((-4.6, -5.2, 24, 33.0, 3.2, 2.3), (0.4, -5.3, 24, 33.4, 3.4, 2.4), (5.0, -5.2, 24, 32.6, 3.1, 2.3), (-7.0, -5.8, 22.5, 28.2, 2.4, 1.9), (-2.6, -6.0, 22.5, 29.6, 2.7, 1.8), (2.8, -6.1, 22.5, 28.6, 2.7, 1.7),
              (7.0, -5.8, 22.5, 27.4, 2.4, 1.9), (-4.4, -6.5, 22.5, 25.6, 2.2, 1.3), (4.6, -6.5, 22.5, 25.4, 2.2, 1.3)), rng, lim, (3, 4, 5, 6, 7, 8))
    rocks(p, ((-15.3, -7.2, 0, 3.4, 0.9, 0.75), (15.2, -7.2, 0, 2.6, 0.9, 0.75)), rng, lim, (0,))
    for x, y, z, rx in ((-10.8, -7.15, 22.6, 1.5), (11.2, -7.15, 22.6, 1.1), (3.6, -6.9, 18.9, 1.5), (-5.6, -6.9, 18.9, 1.2)):
        snow(p, x, y, z, rx, 0.5, 0.45, rng, lim, 0.3, 7)
    return k


# ------------------------------------------------------------------ viaduct end, landing
def pave(p, x0, x1, y0, y1, z, rng, lengths=(2.6, 4.0), across=5, bed=None):
    """Deck stones whose outer edge lies exactly on the rectangle; joints show the bed 0.14 below."""
    d = (y1 - y0) / across
    for j in range(across):
        cuts = [x0]
        while x1 - cuts[-1] > lengths[1] + 0.4:
            cuts.append(cuts[-1] + (rng.uniform(1.4, 3.2) if len(cuts) == 1 else rng.uniform(*lengths)))
        cuts.append(x1)
        for a, b in zip(cuts, cuts[1:]):
            c, tint = rng.choice(STONES)[1], rng.uniform(0.92, 1.06)
            xa, xb = a + (0.06 if a > x0 else 0), b - (0.06 if b < x1 else 0)
            ya, yb = y0 + j * d + (0.06 if j else 0), y0 + (j + 1) * d - (0.06 if j < across - 1 else 0)
            q = [Vector((xa, ya, z)), Vector((xb, ya, z)), Vector((xb, yb, z)), Vector((xa, yb, z))]
            p.poly(q, c, Vector((xa, ya, z - 1)), tint=tint)
            low = [v - Vector((0, 0, 0.14)) for v in q]
            for m in range(4):
                n = (m + 1) % 4
                p.poly([q[m], q[n], low[n], low[m]], c, sum(q, Vector()) / 4, tint=tint * 0.9)
    if bed:
        p.poly([(x0, y0, z - 0.14), (x1, y0, z - 0.14), (x1, y1, z - 0.14), (x0, y1, z - 0.14)], bed, Vector((0, 0, 0)))


def build_viaduct_end(rng):
    """Abutment, 2 studs along x: the viaduct joins at x = -1, the flush deck edge at x = +1 meets the top edge of a cliff wall."""
    k = Kit()
    p = k.body
    for s in (-1, 1):
        k.glow(0, s * 7.4, 21.6, 5.0, 0.7)
    n = len(VIADUCT_END)
    for (y0, z0), (y1, z1) in zip(VIADUCT_END, VIADUCT_END[1:] + VIADUCT_END[:1]):
        mid = Vector((0, (y0 + y1) / 2, (z0 + z1) / 2))
        side = Vector((0, -(z1 - z0), y1 - y0)).normalized() * 0.01
        inside = _in_section(mid.y + side.y, mid.z + side.z)
        p.poly([(-1, y0, z0), (1, y0, z0), (1, y1, z1), (-1, y1, z1)], SHELL[1 if z0 == z1 and z0 else 0], mid + side * (1 if inside else -1))
    assert n == 12
    viaduct_joint(p, -1.0)
    viaduct_joint(p, 1.0)
    pave(p, -1 + EDGE, 1.0, -6.75, 6.75, 16.0, rng)
    e = 1 - EDGE
    for s in (0, 180):
        k.place(turn(s))
        m = -1 if s else 1                                   # the free side stays at world x = +1
        ash(p, *sorted((-m * e, m * 1.0)), 0.03, 2.3, -7.0, -8.6, rng)
        for z0, z1 in zip([2.3, 4.2, 6.1, 8.0, 9.9, 11.7], [4.2, 6.1, 8.0, 9.9, 11.7, 13.5]):
            ash(p, *sorted((-m * e, m * 1.0)), z0 + 0.04, z1 - 0.04, -7.0, -8.25 - rng.uniform(0, 0.12), rng, c=0.18)
        plate(p, [(-e, 13.5), (e, 13.5), (e, 14.5), (-e, 14.5)], -7.0, -8.45, STONES[2], 0.12)
        plate(p, [(-e, 14.5), (e, 14.5), (e, 15.0), (-e, 15.0)], -7.0, -8.6, GOLD, 0.12)
        cbox(p, -e, e, -8.5, -6.35, 14.95, 19.6, STONES[1], 0.1, bottom=False)          # end post of the parapet
        cbox(p, -e, e, -8.65, -6.2, 19.6, 20.05, GOLD, 0.1)
        cbox(p, -e, e, -8.75, -6.1, 20.05, 20.75, PALE, 0.2)
        diamond(p, 0, 17.3, 0.85, -8.5)
        lantern(k, 0, -7.4, 20.75, 0.85)
    k.place(Matrix.Identity(4))
    return k


def _in_section(y, z):
    """Point in the viaduct end section."""
    c = False
    for (y0, z0), (y1, z1) in zip(VIADUCT_END, VIADUCT_END[1:] + VIADUCT_END[:1]):
        if (z0 > z) != (z1 > z) and y < (y1 - y0) * (z - z0) / (z1 - z0) + y0:
            c = not c
    return c


def build_landing(rng):
    """Platform on one level, open at -Y and +X, parapets at -X and +Y; the deck edges are flush with the stairs."""
    k = Kit()
    p, t = k.body, k.trim
    k.glow(-7.1, 7.1, 21.4, 6.0)
    hint = Vector((0, 0, 8))
    for i in range(4):
        k.place(turn(90 * i))
        p.poly([(-7.4, -7.4, 0), (7.4, -7.4, 0), (7.4, -7.4, 15.5), (-7.4, -7.4, 15.5)], SHELL[0], hint)
    k.place(Matrix.Identity(4))
    p.poly([(-7.4, -7.4, 0), (7.4, -7.4, 0), (7.4, 7.4, 0), (-7.4, 7.4, 0)], SHELL[2], hint)
    cbox(p, -8, 8, -8, 8, 15.2, 15.86, STONES[1], 0.0)
    pave(p, -8, 8, -8, 8, 16.0, rng)
    for i in range(4):
        k.place(turn(90 * i))
        q = p if i % 2 else t
        cbox(q, -8, -5.6, -8, -5.6, 0, 2.3, STONES[4], 0.25, bottom=False)
        for j, (z0, z1) in enumerate(zip([2.35, 4.4, 6.4, 8.4, 10.4, 12.4], [4.4, 6.4, 8.4, 10.4, 12.4, 14.4])):
            a, b = (3.0, 2.0) if j % 2 else (2.0, 3.0)
            cbox(q, -7.95, -7.95 + a, -7.95, -7.95 + b, z0 + 0.03, z1 - 0.03, rng.choice(STONES), 0.18, rng.uniform(0.94, 1.08), bottom=False)
        ashlar(q, -5.5, 7.9, [0, 2.25], -7.2, -7.7, rng, 2.8, 4.4)
        ashlar(q, -5.6, 5.6, [2.3, 4.4, 6.4, 8.4, 10.4, 12.4, 14.4], -7.2, -7.6, rng, 2.0, 3.6, None, 0.12)
        plate(q, [(-7.99, 14.4), (7.99, 14.4), (7.99, 14.95), (-7.99, 14.95)], -7.2, -7.98, GOLD, 0.1)
        diamond(q, 0, 8.4, 1.5, -7.72)
    for deg in (180, 270):                                   # parapets at +Y and at -X
        k.place(turn(deg))
        for i in range(3):
            x0 = -5.6 + i * 3.73
            cbox(p, x0 + 0.03, x0 + 3.70, -7.9, -6.6, 15.95, 17.9, STONES[(i * 2) % 5], 0.05, rng.uniform(0.95, 1.05), bottom=False)
            cbox(p, x0, x0 + 3.73, -7.98, -6.5, 17.9, 18.7 if i % 2 else 19.0, PALE, 0.2)
        snow(p, -1.6, -7.2, 18.95, 1.5, 0.6, 0.4, rng, None, 0.25, 7)
    k.place(Matrix.Identity(4))
    for x, y, top in ((-1, 1, 20.6), (-1, -1, 19.4), (1, 1, 19.4), (1, -1, 18.4)):           # posts at the corners
        x0, x1 = sorted((x * 8.0, x * 5.9 if top > 20 else x * 6.5))
        y0, y1 = sorted((y * 8.0, y * 5.9 if top > 20 else y * 6.5))
        cbox(p, x0, x1, y0, y1, 15.9, top - 0.95, STONES[2], 0.08, bottom=False)
        cbox(p, x0, x1, y0, y1, top - 0.95, top - 0.55, GOLD, 0.1)
        cbox(p, x0, x1, y0, y1, top - 0.55, top, PALE, 0.22)
    lantern(k, -6.95, 6.95, 20.6, 0.95)
    return k


# ------------------------------------------------------------------ tiles, curve, crane, ores, rocks
def tile_grid(p, rng, n, low, cols, side, tint):
    """8 x 8 x 0.5 tile with a faceted top; every border vertex lies at 0.5, so tiles continue in any rotation."""
    a = 4.0
    g = [[Vector((-a + 2 * a * i / n, -a + 2 * a * j / n, 0.5)) for j in range(n + 1)] for i in range(n + 1)]
    for i in range(1, n):
        for j in range(1, n):
            g[i][j] += Vector((rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), -rng.uniform(0, low)))
    for i in range(n):
        for j in range(n):
            q, c = (g[i][j], g[i + 1][j], g[i + 1][j + 1], g[i][j + 1]), rng.choice(cols)
            for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])) if rng.random() < 0.5 else ((q[0], q[1], q[3]), (q[1], q[2], q[3])):
                p.poly(tri, c, Vector((tri[0].x, tri[0].y, -5)), tint=rng.uniform(1 - tint, 1 + tint))
    for m in range(4):
        rot = Matrix.Rotation(math.pi / 2 * m, 3, "Z")
        edge = [rot @ Vector((-a + 2 * a * i / n, -a, 0.5)) for i in range(n + 1)]
        p.poly([rot @ Vector((-a, -a, 0)), rot @ Vector((a, -a, 0)), *reversed(edge)], side, Vector((0, 0, 0.2)))
    p.poly([(-a, -a, 0), (a, -a, 0), (a, a, 0), (-a, a, 0)], side, Vector((0, 0, 1)), tint=0.8)


def build_tile_rock(rng):
    k = Kit()
    tile_grid(k.body, rng, 5, 0.3, [c[1] for c in ROCKS] + [ROCKS[1][0]], ROCKS[1][0], 0.09)
    for x, y, r in ((-1.9, 1.4, 0.5), (1.6, -1.2, 0.6), (2.4, 2.3, 0.4), (-2.3, -2.2, 0.38)):       # loose slabs, tops at 0.5
        crag(k.body, x, y, 0.05, 0.5, r * 1.5, r, rng, (-3.8, 3.8, -3.8, 3.8, 0.5), n=6, top=0.8)
    return k


def build_tile_snow(rng):
    k = Kit()
    tile_grid(k.body, rng, 5, 0.3, ["#DCE6F8", "#D3DFF5", "#E4ECFB"], SNOW[0], 0.02)      # around the side colour of SNOW, so mounds and caps stay the brightest snow
    return k


RAIL_END = [(s * a, z) for s in (-1, 1) for a, z in ((3.7, 0.0), (3.1, 0.32))] + \
           [(s * GAUGE / 2 + m * a, z) for s in (-1, 1) for m in (-1, 1) for a, z in ((0.34, 0.76), (0.34, 0.86), (0.13, 0.86), (0.13, 0.96), (0.24, 0.94), (0.24, RAIL_TOP))]
CURVE_R, CURVE_N = 8.0, 8


def build_rail_curve(rng):
    """Quarter turn in one 16 stud cell: from the front (0, -8) to the right (8, 0), centre line radius 8 round (8, -8)."""
    k = Kit()
    p = k.body

    def at(off, deg, z):                                     # off > 0 is the outer side of the turn
        a = math.radians(deg)
        return Vector((8 - (CURVE_R + off) * math.cos(a), -8 + (CURVE_R + off) * math.sin(a), z))

    def sweep(o, w0, z0, w1, z1, cols, tint=1.0):
        for i in range(CURVE_N):
            d0, d1 = 90 * i / CURVE_N, 90 * (i + 1) / CURVE_N
            r0, r1 = ([at(o - w0, d, z0), at(o + w0, d, z0), at(o + w1, d, z1), at(o - w1, d, z1)] for d in (d0, d1))
            mid = sum(r0 + r1, Vector()) / 8
            for m, c in ((0, cols[2]), (1, cols[0]), (2, cols[1]), (3, cols[0])):
                n = (m + 1) % 4
                p.poly([r0[m], r0[n], r1[n], r1[m]], c, mid, tint=tint)
            for end, on in ((r0, i == 0), (r1, i == CURVE_N - 1)):
                if on:
                    p.poly(end, cols[0], mid, tint=tint)
    sweep(0, 3.7, 0, 3.1, 0.32, ("#5F5B62", "#6E6A71", "#3E3C44"))
    placed = 0
    for _ in range(400):
        off, d = rng.uniform(-3.3, 3.3), rng.uniform(4, 86)
        if abs(abs(off) - 2) < 0.5 or placed >= 34:
            continue
        placed += 1
        s, q = rng.uniform(0.25, 0.5), at(off, d, 0)
        tn.block(p, q.x, q.y, 0.05 if abs(off) > 2.9 else 0.25, s * 2, s * 1.6, rng.uniform(0.25, 0.42), rng.choice(ROCKS), rng, taper=0.65, yaw_deg=80, jit=0.03)
    n = 5
    for i in range(n):
        d = 90 * (i + 0.5) / n
        c = at(0, d, 0)
        w = rng.uniform(3.1, 3.4)
        k.place(turn(-d + rng.uniform(-2, 2), c.x, c.y))
        cbox(p, -w, w, -0.55, 0.55, 0.3, 0.78, WOOD[i % 3], 0.1, rng.uniform(0.92, 1.05))
        k.place(turn(-d, c.x, c.y))
        for s in (-1, 1):
            cbox(p, s * 2 - 0.62, s * 2 + 0.62, -0.4, 0.4, 0.72, 0.88, GOLD if i % 2 else IRON, 0.04, bottom=False)
    k.place(Matrix.Identity(4))
    steel = ("#6B6A78", "#B9BAC8", "#3D3C47")
    for s in (-2, 2):
        for w, z0, z1, c in ((0.34, 0.76, 0.86, IRON), (0.13, 0.86, 0.96, IRON), (0.24, 0.94, RAIL_TOP, steel)):
            sweep(s, w, z0, w, z1, c)
    return k


ROPE = ("#C79A5B", "#DDB676", "#8F6A38")


def build_crane(rng):
    """Mine crane: stone plinth, timber mast with a slanting jib to the front (-Y), winch at the rear, crate of ore on the hook."""
    k = Kit()
    p = k.body
    cbox(p, -3.3, 3.3, -2.9, 4.3, 0, 0.9, STONES[4], 0.25, bottom=True)
    for x0, x1, y0, y1 in ((-2.9, 0.0, -2.5, 0.8), (0.06, 2.9, -2.5, 0.8), (-2.9, -0.7, 0.86, 3.9), (-0.64, 2.9, 0.86, 3.9)):
        cbox(p, x0, x1, y0, y1, 0.9, 1.6, rng.choice(STONES), 0.18, rng.uniform(0.95, 1.08), bottom=False)
    for s in (-1, 1):                                        # sledge beams and A-frame
        beam(p, (s * 1.5, -2.7, 1.95), (s * 1.5, 4.1, 1.95), 0.8, 0.75, WOOD[1])
        beam(p, (s * 1.5, -0.5, 2.2), (s * 0.75, 0.2, 11.6), 0.75, 0.75, WOOD[0], 1.04)
        beam(p, (s * 1.5, 3.7, 2.2), (s * 0.72, 0.5, 10.8), 0.6, 0.6, WOOD[2])
        for z in (4.4, 8.4):
            f = (z - 2.2) / 9.4
            cbox(p, s * (1.5 - 0.75 * f) - 0.46, s * (1.5 - 0.75 * f) + 0.46, -0.96 + 0.7 * f, -0.04 + 0.7 * f, z - 0.25, z + 0.25, GOLD if z > 5 else IRON, 0.05)
    beam(p, (-1.7, -0.1, 6.0), (1.7, -0.1, 6.0), 0.55, 0.55, WOOD[1])
    cbox(p, -1.5, 1.5, -0.35, 1.05, 11.4, 12.3, GOLD, 0.15)
    foot, tip = Vector((0, -1.4, 2.6)), Vector((0, -8.6, 14.6))
    beam(p, foot, tip, 0.95, 1.1, WOOD[0], 1.05)
    for f in (0.12, 0.5, 0.93):
        c = foot + (tip - foot) * f
        d = (tip - foot).normalized()
        beam(p, c - d * 0.28, c + d * 0.28, 1.15, 1.3, IRON if f != 0.5 else GOLD, 1.1)
    beam(p, (-1.2, -1.4, 2.55), (1.2, -1.4, 2.55), 0.6, 0.6, IRON)
    beam(p, (0, 0.3, 12.2), tip + Vector((0, 0.1, 0.3)), 0.16, 0.16, ROPE)       # stay rope and back stay
    beam(p, (0, 0.5, 12.2), (0, 3.9, 2.3), 0.16, 0.16, ROPE)

    def disc(x0, x1, y, z, rad, cols, n=10, tint=1.0):
        a = [Vector((x0, y + math.sin(j * 2 * math.pi / n) * rad, z - math.cos(j * 2 * math.pi / n) * rad)) for j in range(n)]
        p.solid(a, [Vector((x1, q.y, q.z)) for q in a], cols, tint=tint)
    disc(-1.05, 1.05, 2.5, 3.7, 0.62, ROPE)                  # winch drum with side wheels and cranks
    for s in (-1, 1):
        disc(s * 1.05, s * 1.3, 2.5, 3.7, 1.15, WOOD[1])
        disc(s * 1.3, s * 1.42, 2.5, 3.7, 0.45, GOLD)
        beam(p, (s * 1.62, 2.5, 3.7), (s * 1.62, 1.5, 4.9), 0.2, 0.28, IRON)
        beam(p, (s * 1.55, 1.5, 4.9), (s * 2.5, 1.5, 4.9), 0.24, 0.24, WOOD[2])
    beam(p, (0, 2.1, 4.2), tip + Vector((0, 0.7, 0.75)), 0.13, 0.13, ROPE)       # hoist rope over the pulley
    disc(-0.28, 0.28, tip.y - 0.1, tip.z + 0.35, 0.72, GOLD)
    disc(-0.42, 0.42, tip.y - 0.1, tip.z + 0.35, 0.24, IRON)
    y = tip.y - 0.75
    beam(p, (0, y, 14.8), (0, y, 8.9), 0.15, 0.15, ROPE)
    cbox(p, -0.4, 0.4, y - 0.3, y + 0.3, 8.2, 9.0, IRON, 0.08)
    beam(p, (0, y, 8.3), (0, y, 7.6), 0.22, 0.22, GOLD)
    for sx in (-1, 1):                                       # slings and crate
        for sy in (-1, 1):
            beam(p, (0, y, 7.7), (sx * 1.35, y + sy * 1.25, 5.7), 0.12, 0.12, ROPE)
            cbox(p, sx * 1.35 - 0.25, sx * 1.35 + 0.25, y + sy * 1.25 - 0.25, y + sy * 1.25 + 0.25, 3.3, 5.75, WOOD[2], 0.06)
    for i in range(3):
        cbox(p, -1.3, 1.3, y - 1.2, y + 1.2, 3.45 + i * 0.68, 4.08 + i * 0.68, WOOD[i % 3], 0.03, rng.uniform(0.95, 1.08))
    lim = (-1.15, 1.15, y - 1.05, y + 1.05, 9)
    for x, dy, rad, c in ((-0.55, -0.45, 0.75, ROCKS[0]), (0.6, -0.4, 0.7, ROCKS[2]), (0.0, 0.55, 0.8, ROCKS[1]), (0.55, 0.5, 0.45, GOLD), (-0.5, 0.35, 0.4, GOLD)):
        crag(p, x, y + dy, 5.2, 5.5 + rad * 0.9, rad, rad, rng, lim, n=6, cols=c, waist=0.5, top=0.5)
    snow(p, 0.0, 0.35, 12.3, 1.3, 0.65, 0.45, rng, None, 0.25, 7)
    snow(p, -2.4, 3.2, 1.6, 0.9, 0.9, 0.6, rng, None, 0.1, 7)
    return k


IRON_ORE = [("#A9532E", "#CF7646", "#6E331C"), ("#94472A", "#B9643B", "#5F2C1A"), ("#7E7C88", "#B3B2BF", "#4B4A55")]
GOLD_ORE = [GOLD, ("#EDB23A", "#FFD873", "#B07A22"), ("#CC8A22", "#E9AE43", "#8E5C16")]


def ore_block(p, rng, blocks, lumps, cols, shape, snowy=()):
    """Granite blocks (x, y, z1, rx, ry) with lumps of ore (x, y, z, size) set into their surface."""
    lim = (-20, 20, -20, 20, 30)
    for i, (x, y, z1, rx, ry) in enumerate(blocks):
        rings = boulder(p, x, y, 0, z1, rx, ry, rng, lim)
        if i in snowy:
            snow_over(p, rings, 0.55, rng, lim, 0.4)
    for i, (x, y, z, r0) in enumerate(lumps):
        c = cols[i % len(cols)]
        if shape == "cube":
            z = max(z, r0 * 1.45)                            # gold grows in stepped cubes
            for j, f in ((0, 1.0), (1, 0.62)):
                rot = Matrix.Rotation(rng.uniform(0, 1.5), 3, "Z") @ Matrix.Rotation(rng.uniform(-0.5, 0.5), 3, "X")
                tn.obox(p, (x + j * r0 * 0.7 * (1 if i % 2 else -1), y - j * r0 * 0.25, z + j * r0 * 0.45), (r0 * f, r0 * f * 0.9, r0 * f), rot, c, tint=rng.uniform(0.96, 1.08))
        else:
            z = max(z, r0 * 0.75)                            # irregular nugget, wider than high
            pts = []
            for j in range(11):
                a, h = j * 2.4 + rng.uniform(-0.3, 0.3), -0.9 + 1.8 * (j + 0.5) / 11
                f = math.sqrt(1 - h * h) * rng.uniform(0.9, 1.15)
                pts.append(Vector((x + math.cos(a) * f * r0 * 1.35, y + math.sin(a) * f * r0, z + h * r0 * 0.8)))
            tn.hull_part(p, pts, c, rng, noise=0.05)


def build_ore_iron(rng):
    k = Kit()
    ore_block(k.body, rng, ((-0.6, 0.5, 5.0, 2.9, 2.3), (2.2, 0.2, 3.6, 2.0, 1.9), (-2.7, -0.7, 2.6, 1.7, 1.5), (0.6, -1.7, 2.2, 1.9, 1.3), (3.4, -1.3, 1.3, 1.1, 0.9)),
              ((-1.7, -1.35, 3.3, 0.85), (-0.1, -1.55, 3.7, 0.75), (-0.8, -0.8, 4.7, 0.8), (1.0, -1.1, 3.0, 0.6), (2.5, -1.35, 2.5, 0.75), (2.9, -0.4, 3.4, 0.6), (-3.2, -1.7, 1.6, 0.65), (0.2, -2.75, 1.2, 0.6),
               (1.4, -2.6, 1.6, 0.5), (-1.0, 2.5, 3.0, 0.8), (1.6, 2.0, 2.2, 0.65), (-3.0, 1.4, 2.6, 0.6), (4.0, 0.7, 1.6, 0.5), (2.6, -2.9, 0.4, 0.45), (-2.2, -2.7, 0.35, 0.4)), IRON_ORE, "lump", (2,))
    return k


def build_ore_gold(rng):
    k = Kit()
    ore_block(k.body, rng, ((0.5, 0.6, 5.4, 2.6, 2.3), (-2.1, 0.3, 3.9, 2.1, 1.9), (2.8, -0.5, 2.8, 1.7, 1.6), (-0.6, -1.7, 2.0, 2.0, 1.2), (-3.6, -1.2, 1.4, 1.0, 0.9)),
              ((0.2, -1.35, 3.7, 0.62), (1.5, -1.2, 4.3, 0.5), (0.9, -0.5, 5.3, 0.52), (-1.4, -1.35, 2.9, 0.6), (-2.6, -1.2, 2.3, 0.46), (-2.4, 0.0, 3.9, 0.5), (2.6, -1.9, 1.7, 0.55), (3.4, -0.8, 2.6, 0.42),
               (-0.4, -2.7, 1.1, 0.5), (0.9, -2.5, 0.7, 0.42), (0.6, 2.8, 3.1, 0.55), (-1.7, 2.1, 2.2, 0.48), (2.9, 1.0, 2.0, 0.42), (-2.0, -2.9, 0.3, 0.32), (1.9, -2.9, 0.28, 0.3)), GOLD_ORE, "cube", (2,))
    return k


AMBER_ORE = [("#EE9A18", "#FFD166", "#B4660E"), ("#F7B02E", "#FFE08A", "#C27A16"), ("#D97F12", "#F9BC48", "#99540A")]


def build_crystal_amber(rng):
    """Broad golden crystals, a tall pair in the middle; clearly larger than the blue cluster."""
    k = Kit()
    p = k.body
    k.lights.append({"positionStuds": [0, -0.8, 5.0], "colour": "#FFB347", "rangeStuds": 22.0})
    lim = (-6.4, 6.4, -5.0, 5.0, 5)
    for x, y, h, r0 in ((-3.0, 0.4, 2.4, 2.4), (2.7, 0.8, 2.7, 2.5), (0, -2.3, 1.8, 2.2), (-0.2, 2.4, 2.1, 2.3), (4.7, -1.1, 1.3, 1.4), (-4.7, -1.4, 1.2, 1.3), (2.2, -3.0, 1.0, 1.2)):
        boulder(p, x, y, 0, h, r0, r0 * 0.88, rng, lim)
    for i, (x, y, r0, h, lx, ly) in enumerate(((-0.5, 0.4, 1.65, 11.6, -0.9, 0.3), (1.5, 0.2, 1.35, 9.4, 1.8, 0.0), (-2.7, 0.0, 1.2, 7.6, -2.4, -0.3), (3.4, 0.6, 1.0, 6.0, 2.6, 0.5), (0.3, -1.6, 1.0, 6.0, 0.3, -1.4),
                                               (-1.7, -1.7, 0.8, 4.6, -1.2, -1.3), (0.6, 2.2, 1.1, 7.0, 0.7, 1.6), (-3.9, 0.8, 0.75, 4.4, -1.9, 0.8))):
        shard(p, x, y, 0.4, r0, h, lx, ly, AMBER_ORE[(1, 0, 2, 0, 1, 0, 2, 1)[i]], rng)
    for x, y, r0, h, lx, ly in ((2.2, -1.9, 0.5, 3.6, 1.0, -1.1), (-0.6, -3.0, 0.46, 2.7, -0.3, -0.9), (-3.6, -1.5, 0.45, 2.9, -1.2, -0.6), (4.9, -0.9, 0.4, 2.3, 0.9, -0.4), (-2.0, 2.2, 0.5, 3.4, -0.9, 1.0), (3.0, 2.2, 0.45, 3.0, 1.0, 1.0)):
        shard(k.neon, x, y, 0.4, r0, h, lx, ly, (AMBER, FLAME, AMBER), rng)
    return k


def build_rock_snow_small(rng):
    k = Kit()
    lim = (-9, 9, -9, 9, 20)
    rocks(k.body, ((0.2, 0.3, 0, 3.0, 2.1, 1.7), (-1.9, -0.5, 0, 1.9, 1.3, 1.1), (1.8, -0.9, 0, 1.4, 1.1, 0.9), (0.0, -1.7, 0, 0.8, 0.8, 0.6)), rng, lim, (0, 1), 0.75)
    snow(k.body, -0.9, -1.75, 0.0, 1.0, 0.6, 0.45, rng, None, 0.0, 7)
    return k


def build_rock_snow_large(rng):
    """Group of three high blocks and their fallen pieces, about 15 studs wide."""
    k = Kit()
    p, lim = k.body, (-20, 20, -20, 20, 40)
    rocks(p, ((-0.8, 0.8, 0, 10.2, 3.9, 3.4), (3.4, 0.2, 0, 7.2, 3.1, 2.8), (-4.4, 0.0, 0, 6.0, 2.8, 2.5), (1.2, -2.6, 0, 4.6, 2.6, 1.8), (-2.4, -2.9, 0, 3.2, 2.2, 1.6), (5.8, -1.8, 0, 2.9, 1.8, 1.6), (-6.4, -1.6, 0, 2.2, 1.5, 1.3),
              (1.6, 3.6, 0, 5.0, 2.8, 1.7), (-3.4, 3.0, 0, 3.6, 2.3, 1.7), (3.6, -3.9, 0, 1.3, 1.2, 0.9), (-0.7, -4.4, 0, 1.1, 1.0, 0.8)), rng, lim, (0, 1, 2, 3, 4, 5, 7, 8), 1.0)
    for x, y, rx, ry, h in ((-4.6, -3.0, 1.7, 1.0, 0.8), (1.5, -4.4, 1.4, 0.8, 0.6), (6.2, 0.6, 1.4, 1.5, 0.8)):
        snow(p, x, y, 0.0, rx, ry, h, rng, None, 0.0, 8)
    return k


# ------------------------------------------------------------------ statue, fire bowl, lamp post, hall pillar, parapets
def octa(hx_, hy_, c, z, cx=0.0, cy=0.0):
    """Rectangle with cut corners as a ring of eight points."""
    return [Vector((cx + x, cy + y, z)) for x, y in ((-hx_ + c, -hy_), (hx_ - c, -hy_), (hx_, -hy_ + c), (hx_, hy_ - c), (hx_ - c, hy_), (-hx_ + c, hy_), (-hx_, hy_ - c), (-hx_, -hy_ + c))]


def loft(p, rings, cols, tint=1.0, bottom=True, top=True):
    """Closed body through point rings of equal length; faces that look up get the top colour."""
    for a, b in zip(rings, rings[1:]):
        hint = sum(a + b, Vector()) / (2 * len(a))
        for i in range(len(a)):
            j = (i + 1) % len(a)
            n = (a[j] - a[i]).cross(b[i] - a[i])
            up = n.length > 1e-9 and abs(n.normalized().z) > 0.55
            p.poly([a[i], a[j], b[j], b[i]], cols[1] if up else cols[0], hint, tint=tint)
    mid = sum((sum(r, Vector()) / len(r) for r in rings), Vector()) / len(rings)
    if top:
        p.poly(rings[-1], cols[1], mid, tint=tint)
    if bottom:
        p.poly(rings[0], cols[2], mid, tint=tint)


def limb(p, pts, radii, cols, tint=1.0, n=8, flat=1.0):
    """Thick faceted tube through points, one radius per point."""
    pts = [Vector(q) for q in pts]
    rings = []
    for i, (c, r) in enumerate(zip(pts, radii)):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        u = d.cross(Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))).normalized()
        v = d.cross(u)
        rings.append([c + u * math.cos(2 * math.pi * (j + 0.5) / n) * r + v * math.sin(2 * math.pi * (j + 0.5) / n) * r * flat for j in range(n)])
    loft(p, rings, cols, tint)


def lock(p, pts, cols, tint=1.0):
    """Carved strand of a beard: (x, y, z, half width, depth) stations with a sharp middle ridge to the front."""
    loft(p, [[Vector((x - w, y, z)), Vector((x - w * 0.45, y - d * 0.8, z)), Vector((x, y - d, z)), Vector((x + w * 0.45, y - d * 0.8, z)), Vector((x + w, y, z)), Vector((x, y + d * 0.5, z))] for x, y, z, w, d in pts], cols, tint)


def slab(p, outline, yb, yf, cols, c=0.0, tint=1.0):
    """plate() with a closed back, for parts that are seen from behind."""
    plate(p, outline, yb, yf, cols, c, tint)
    p.poly([(x, yb, z) for x, z in outline], cols[0], Vector((outline[0][0], yf, outline[0][1])), tint=tint * 0.92)


BEARD = ("#CFCCD9", "#E2E0EA", "#918EA0")


def build_statue(rng):
    """Colossal guardian: a stocky dwarf with a tall war hammer in the left hand and a standing shield under the right one."""
    k = Kit()
    p, t = k.body, k.trim
    # --- plinth: one 16 x 16 cell, half a level high
    cbox(p, -8, 8, -8, 8, 0, 1.5, STONES[4], 0.3)
    cbox(p, -7.45, 7.45, -7.45, 7.45, 1.5, 2.4, STONES[2], 0.25, bottom=False)
    for i in range(4):
        k.place(turn(90 * i))
        p.poly([(-6.3, -6.3, 2.3), (6.3, -6.3, 2.3), (6.3, -6.3, 6.6), (-6.3, -6.3, 6.6)], SHELL[0], Vector((0, 0, 4)))
        for z0, z1, a, b in ((2.45, 4.5, 3.0, 2.0), (4.55, 6.5, 2.0, 3.0)):
            cbox(p, -7.1, -7.1 + a, -7.1, -7.1 + b, z0, z1, rng.choice(STONES), 0.18, rng.uniform(0.95, 1.08), bottom=False)
            if i:                                            # the front carries the sign panel; elsewhere stones from quoin to quoin
                ashlar(p, -7.1 + a, 7.1 - b, [z0 - 0.03, z1 + 0.02], -6.2, -6.75, rng, 2.4, 3.6)
        if i:
            diamond(p, 0, 4.5, 1.35, -6.85)
    k.place(Matrix.Identity(4))
    plate(p, [(-5.15, 2.5), (5.15, 2.5), (5.15, 6.45), (-5.15, 6.45)], -6.2, -7.12, GOLD, 0.12)
    plate(p, [(-4.75, 2.9), (4.75, 2.9), (4.75, 6.05), (-4.75, 6.05)], -7.0, -7.14, DARK)
    for i, x in enumerate((-3.8, -2.3, 2.3, 3.8)):
        rune(p, x, 3.55, 1.85, -7.14, i * 3 + 2, GOLD, 0.02)
    diamond(p, 0, 4.48, 1.1, -7.14)
    cbox(p, -7.6, 7.6, -7.6, 7.6, 6.55, 6.95, GOLD, 0.1)
    cbox(p, -8, 8, -8, 8, 6.95, 8, STONES[2], 0.3)
    # --- boots, skirt of two rows of plates, tabard, belt
    for s in (-1, 1):
        loft(p, [octa(2.6, 3.5, 0.8, 7.95, s * 3.4, -3.3), octa(2.6, 3.5, 0.8, 9.5, s * 3.4, -3.3), octa(2.1, 2.5, 0.7, 11.2, s * 3.4, -2.6)], STONES[4], bottom=False)
        cbox(p, s * 3.4 - 2.7, s * 3.4 + 2.7, -7.0, -5.3, 7.95, 9.3, IRON, 0.35, 1.25, bottom=False)
    loft(p, [octa(6.9, 5.1, 1.6, 9.8), octa(6.0, 4.5, 1.5, 20.6)], STONES[4], 0.9)
    for deg, xs, y0, y1 in ((0, (-5.6, -3.7, -1.75, 1.75, 3.7, 5.6), -5.2, -5.55), (90, (-4.1, -1.4, 1.4, 4.1), -6.9, -7.2), (180, (-5.6, -3.7, -1.75, 1.75, 3.7, 5.6), -5.2, -5.55), (-90, (-4.1, -1.4, 1.4, 4.1), -6.9, -7.2)):
        k.place(turn(deg))
        for x0, x1 in zip(xs, xs[1:]):
            if x0 == -1.75:
                continue                                     # the tabard hangs here
            for z0, z1, y, c in ((10.0, 15.2, y1, STONES[1]), (14.7, 20.4, y0, STONES[2])):
                m = (x0 + x1) / 2
                slab(p, [(m, z0 - 0.5), (x1 - 0.06, z0 + 0.5), (x1 - 0.06, z1), (x0 + 0.06, z1), (x0 + 0.06, z0 + 0.5)], -4.2, y - (0.25 if z0 > 12 else 0), c, 0.22, rng.uniform(0.94, 1.07))
        if deg in (0, 180):
            slab(p, [(0, 9.0), (1.7, 10.4), (1.7, 20.4), (-1.7, 20.4), (-1.7, 10.4)], -4.2, -5.95, GOLD, 0.15)
            plate(p, [(0, 9.7), (1.3, 10.75), (1.3, 20.4), (-1.3, 20.4), (-1.3, 10.75)], -5.9, -6.05, NAVY)
            diamond(p, 0, 14.4, 1.5, -6.03)
    k.place(Matrix.Identity(4))
    loft(p, [octa(6.45, 5.3, 1.5, 20.3), octa(6.45, 5.3, 1.5, 22.5)], DARK, 1.1)
    for z in (20.15, 22.2):
        loft(p, [octa(6.65, 5.5, 1.5, z), octa(6.65, 5.5, 1.5, z + 0.4)], GOLD)
    slab(p, [(-1.9, 19.9), (1.9, 19.9), (2.4, 21.4), (1.9, 22.9), (-1.9, 22.9), (-2.4, 21.4)], -5.0, -6.0, GOLD, 0.25)
    diamond(p, 0, 21.4, 1.15, -6.0)
    # --- chest, shoulders
    loft(p, [octa(6.0, 4.7, 1.5, 22.4), octa(7.9, 5.4, 1.8, 28.4), octa(7.8, 5.2, 1.8, 32.2), octa(4.6, 4.0, 1.3, 34.4)], STONES[4], 1.05)
    loft(p, [octa(6.95, 5.2, 1.6, 24.6), octa(7.1, 5.27, 1.62, 25.1)], GOLD)
    for s in (-1, 1):
        x = s * 9.0
        loft(p, [octa(3.4, 4.2, 1.2, 27.6, x), octa(3.4, 4.2, 1.2, 28.2, x)], GOLD)
        loft(p, [octa(3.2, 4.0, 1.2, 28.2, x), octa(3.15, 3.9, 1.2, 30.2, x), octa(2.7, 3.4, 1.1, 30.9, x)], STONES[2])
        loft(p, [octa(3.0, 3.75, 1.2, 30.7, x - s * 0.3), octa(3.0, 3.75, 1.2, 31.2, x - s * 0.3)], GOLD)
        loft(p, [octa(2.8, 3.5, 1.1, 31.2, x - s * 0.3), octa(2.6, 3.2, 1.0, 32.9, x - s * 0.4), octa(1.5, 1.9, 0.7, 34.2, x - s * 0.7)], PALE)
        diamond(p, x, 29.2, 0.85, -3.95)
    # --- hammer: local z runs along the shaft
    foot, lean = Vector((6.9, -5.5, 8.0)), Matrix.Rotation(math.radians(5.0), 4, "Y")
    k.place(Matrix.Translation(foot) @ lean)
    loft(t, [octa(0.72, 0.72, 0.25, 0.1), octa(0.72, 0.72, 0.25, 26.0)], WOOD[1], 0.95)
    for z0, z1, r in ((0.05, 1.3, 1.0), (10.0, 10.5, 0.9), (23.6, 24.6, 1.05)):
        loft(t, [octa(r, r, 0.3, z0), octa(r, r, 0.3, z1)], GOLD)
    head = lambda x, r, c: [Vector((x, y, 27.6 + z)) for y, z in ((-r + c, -r * 1.15), (r - c, -r * 1.15), (r, -r * 1.15 + c), (r, r * 1.15 - c), (r - c, r * 1.15), (-r + c, r * 1.15), (-r, r * 1.15 - c), (-r, -r * 1.15 + c))]
    loft(t, [head(-2.3, 1.85, 0.4), head(2.3, 1.85, 0.4)], STONES[1], 1.05)
    for s in (-1, 1):
        a = [head(s * 1.7, 2.05, 0.45), head(s * 2.25, 2.05, 0.45)]
        b = [head(s * 2.25, 2.1, 0.45), head(s * 2.7, 2.45, 0.5), head(s * 3.8, 2.45, 0.5), head(s * 4.2, 2.0, 0.5)]
        loft(t, a, GOLD)
        loft(t, b, PALE)
    diamond(t, 0, 27.6, 1.35, -1.85)
    loft(t, [octa(0.9, 0.9, 0.3, 29.6), octa(0.9, 0.9, 0.3, 30.3), octa(0.2, 0.2, 0.05, 31.6)], GOLD)
    grip = Vector(foot) + (lean @ Vector((0, 0, 17.4)))
    for j in range(4):                                       # fingers round the shaft, thumb side to the body
        cbox(t, -1.2, 1.25, -1.35, -0.45, 15.7 + j * 0.86, 16.5 + j * 0.86, STONES[2], 0.2, 1.05)
    cbox(t, -1.3, 1.35, -0.6, 1.4, 15.6, 19.2, STONES[2], 0.3)
    k.place(Matrix.Identity(4))
    limb(t, [(9.1, -0.4, 29.0), (10.4, -1.2, 25.2), (10.2, -2.4, 23.6)], [2.2, 2.1, 1.9], STONES[1])
    limb(t, [(10.3, -2.0, 23.4), (9.3, -4.4, 24.7), (grip.x + 0.2, grip.y + 0.9, grip.z)], [2.05, 1.95, 1.5], STONES[2])
    limb(t, [(9.72, -3.5, 24.2), (9.2, -4.6, 24.8)], [2.2, 2.1], GOLD)
    # --- shield, standing on the plinth, right hand on its rim
    k.place(Matrix.Translation((-4.5, -6.6, 0)))
    shape = lambda i: [(-1.6 + i * 0.4, 8.0 + i), (1.6 - i * 0.4, 8.0 + i), (3.9 - i, 11.6 + i * 0.5), (3.9 - i, 20.6 - i * 0.3), (2.3 - i * 0.5, 22.8 - i), (-2.3 + i * 0.5, 22.8 - i), (-3.9 + i, 20.6 - i * 0.3), (-3.9 + i, 11.6 + i * 0.5)]
    slab(t, shape(0), 0.45, -0.75, GOLD, 0.25)
    plate(t, shape(0.6), -0.7, -0.95, STONES[1], 0.1)
    plate(t, [(-0.28, 9.0), (0.28, 9.0), (0.28, 22.0), (-0.28, 22.0)], -0.9, -1.08, GOLD, 0.06)
    diamond(t, 0, 15.8, 2.9, -0.95)
    for z in (11.0, 20.7):
        for x in (-2.3, 2.3):
            plate(t, [(x, z - 0.42), (x + 0.42, z), (x, z + 0.42), (x - 0.42, z)], -0.9, -1.2, GOLD, 0.12)
    cbox(t, -1.7, 1.7, -1.0, 1.3, 22.6, 24.0, STONES[2], 0.35)
    for j in range(4):
        cbox(t, -1.72 + j * 0.87, -0.92 + j * 0.87, -1.32, -0.5, 21.6, 23.5, STONES[2], 0.18, 1.05)
    k.place(Matrix.Identity(4))
    limb(t, [(-9.1, -0.4, 29.0), (-10.4, -1.2, 25.6), (-9.9, -2.4, 24.2)], [2.2, 2.1, 1.9], STONES[1])
    limb(t, [(-10.1, -1.9, 24.2), (-7.6, -4.6, 23.9), (-5.4, -6.2, 23.4)], [2.05, 1.9, 1.4], STONES[2])
    limb(t, [(-8.6, -3.55, 24.0), (-7.7, -4.5, 23.9)], [2.15, 2.05], GOLD)
    # --- head: face, helmet, beard
    loft(t, [octa(3.6, 3.6, 1.1, 33.4, 0, -1.0), octa(4.0, 4.0, 1.2, 36.0, 0, -1.1), octa(3.9, 3.9, 1.2, 40.6, 0, -1.0)], STONES[2], 1.04)
    for s in (-1, 1):
        plate(t, [(s * 0.75, 37.6), (s * 2.9, 37.5), (s * 2.9, 39.2), (s * 0.75, 39.2)], -4.6, -5.12, DARK)
        plate(t, [(s * 0.95, 37.85), (s * 2.5, 37.85), (s * 2.5, 38.75), (s * 0.95, 38.75)], -5.0, -5.2, PALE)
        plate(t, [(s * 1.35, 37.85), (s * 2.0, 37.85), (s * 2.0, 38.75), (s * 1.35, 38.75)], -5.1, -5.26, IRON)
        tn.obox(t, (s * 1.95, -5.35, 39.35), (1.55, 0.55, 0.5), Matrix.Rotation(math.radians(-s * 13), 3, "Y"), BEARD)
        tn.hull_part(t, [Vector(q) for q in ((s * 1.3, -4.9, 35.6), (s * 3.6, -4.2, 35.4), (s * 3.8, -4.2, 37.2), (s * 1.5, -5.0, 37.4), (s * 2.0, -5.75, 36.0), (s * 3.0, -5.5, 36.3), (s * 2.4, -5.5, 37.1))], STONES[2], rng, noise=0.01)
    tn.hull_part(t, [Vector(q) for q in ((-0.55, -5.0, 39.4), (0.55, -5.0, 39.4), (-0.5, -5.8, 38.8), (0.5, -5.8, 38.8), (-1.25, -5.0, 35.7), (1.25, -5.0, 35.7), (-1.15, -6.5, 36.0), (1.15, -6.5, 36.0), (-0.7, -7.05, 36.5), (0.7, -7.05, 36.5))], PALE, rng, noise=0.01)
    for x, w, z1, d in ((-3.5, 1.15, 28.6, 1.3), (3.5, 1.15, 28.6, 1.3), (-1.95, 1.3, 26.3, 1.6), (1.95, 1.3, 26.3, 1.6), (0, 1.5, 24.0, 1.9)):
        y = -4.6 - d * 0.35
        lock(t, [(x * 0.85, y + 0.5, 36.0, w * 0.9, d * 0.8), (x * 1.08, y - 0.6, 33.0, w * 1.12, d), (x, y - 1.0, 29.6 + (z1 - 24) * 0.25, w, d), (x * 0.8, y - 0.9, z1, w * 0.3, d * 0.35)], BEARD, rng.uniform(0.95, 1.05))
    for s in (-1, 1):                                        # moustache over two ringed braids
        limb(t, [(s * 0.3, -6.4, 35.4), (s * 2.0, -6.5, 34.7), (s * 3.9, -5.7, 33.2), (s * 4.5, -5.3, 31.9)], [0.75, 1.0, 0.75, 0.2], PALE, n=6)
        cbox(t, s * 1.75 - 0.9, s * 1.75 + 0.9, -7.95, -5.6, 27.9, 29.3, GOLD, 0.15)
    loft(t, [octa(4.75, 4.75, 1.5, 39.8, 0, -0.9), octa(4.75, 4.75, 1.5, 41.5, 0, -0.9)], IRON, 1.2)
    for z in (39.6, 41.2):
        loft(t, [octa(4.9, 4.9, 1.5, z, 0, -0.9), octa(4.9, 4.9, 1.5, z + 0.4, 0, -0.9)], GOLD)
    loft(t, [octa(4.5, 4.5, 1.5, 41.5, 0, -0.9), octa(4.1, 4.1, 1.5, 43.8, 0, -0.9), octa(2.9, 2.9, 1.2, 45.7, 0, -0.9), octa(1.3, 1.3, 0.5, 46.5, 0, -0.9)], STONES[1], 1.05)
    ridge = [(-5.55, 41.5), (-5.2, 43.9), (-3.95, 46.0), (-2.2, 46.95), (0.4, 46.95), (2.2, 46.0), (3.4, 43.9), (3.8, 41.5)]
    for (ya, za), (yb, zb) in zip(ridge, ridge[1:]):
        beam(t, (0, ya, za), (0, yb, zb), 1.1, 0.7, GOLD)
    diamond(t, 0, 42.7, 1.6, -5.75)
    loft(t, [octa(0.75, 0.75, 0.25, 46.8, 0, -0.9), octa(0.45, 0.45, 0.15, 48.0, 0, -0.9)], GOLD)
    for s in (-1, 1):                                        # cheek guards and a round boss with a stepped fin
        cbox(t, *sorted((s * 3.75, s * 4.75)), -4.9, 0.6, 34.6, 39.7, STONES[1], 0.2)
        cbox(t, *sorted((s * 4.6, s * 5.0)), -4.2, -0.2, 35.3, 35.9, GOLD, 0.08)
        for z1, a in ((43.6, 1.9), (45.2, 1.1)):
            cbox(t, *sorted((s * 4.3, s * (5.7 if a > 1.5 else 5.4))), -0.9 - a, -0.9 + a, 39.3, z1, STONES[2] if a > 1.5 else GOLD, 0.25)
    cbox(t, -3.6, 3.6, 2.4, 3.8, 34.8, 39.8, STONES[1], 0.2)
    # --- cloak in heavy folds with a fur collar; local -Y is the rear
    k.place(turn(180))
    n = 6
    for i in range(n):
        q = [(-7.4 + 14.8 * j / n, -6.0 + 12.0 * j / n) for j in (i, i + 1)]
        slab(p, [(q[0][0] + 0.04, 8.6 + 0.5 * (i % 2)), (q[1][0] - 0.04, 8.6 + 0.5 * (i % 2)), (q[1][1], 33.2), (q[0][1], 33.2)], -3.4, -7.35 if i % 2 else -6.65, STONES[(3, 1)[i % 2]], 0.45, rng.uniform(0.94, 1.04))
    for i in range(7):
        x = -6.6 + 13.2 * i / 6
        boulder(t, x, -4.4 + abs(x) * 0.22, 31.4, 35.2 - abs(x) * 0.14, 1.5, 2.6, rng, (-12, 12, -7.9, 2, 40), BEARD)
    diamond(p, 0, 22.0, 2.2, -7.3)
    k.place(Matrix.Identity(4))
    for x, y, z, rx, ry, h in ((-9.2, -0.3, 33.9, 1.9, 2.2, 0.7), (9.0, 0.5, 33.9, 1.7, 1.9, 0.6), (-5.9, 5.6, 7.9, 1.8, 1.7, 0.8), (6.3, 4.9, 7.9, 1.5, 2.0, 0.7), (-0.2, -7.1, 7.9, 1.5, 0.75, 0.5)):
        snow(t, x, y, z, rx, ry, h, rng, (-12.4, 12.4, -7.95, 7.95, 40), 0.15, 8)
    return k


def build_brazier(rng):
    """Free-standing fire bowl on a square stone foot with four gold claws."""
    k = Kit()
    p = k.body
    k.glow(0, 0, 5.8, 6.5, 0.8)
    cbox(p, -2.5, 2.5, -2.5, 2.5, 0, 0.8, STONES[4], 0.2)
    cbox(p, -2.0, 2.0, -2.0, 2.0, 0.8, 2.6, STONES[2], 0.12, bottom=False)
    cbox(p, -2.25, 2.25, -2.25, 2.25, 2.6, 3.1, GOLD, 0.12)
    for i in range(4):
        k.place(turn(90 * i))
        diamond(p, 0, 1.7, 0.72, -2.0)
        beam(p, (1.05, -1.05, 3.0), (1.5, -1.5, 5.0), 0.42, 0.42, IRON, 1.2, 45)
        beam(p, (1.5, -1.5, 4.9), (1.38, -1.38, 6.0), 0.36, 0.36, GOLD, 1.0, 45)
    k.place(Matrix.Identity(4))
    brazier(k, 0, 0, 3.0, 1.75, rng)
    for i in range(7):                                       # coals inside the rim
        a = i * 0.9
        tn.block(p, math.cos(a) * 1.25, math.sin(a) * 1.15, 5.2, 0.75, 0.6, 0.55, DARK, rng, 0.7, 60, 0.05)
    return k


def build_lamp_post(rng):
    """Stone post with a big lantern; the foot is as high as a parapet, so it also closes the inner corner of two parapets."""
    k = Kit()
    p = k.body
    k.glow(0, 0, 9.2, 5.0, 0.7)
    cbox(p, -2, 2, -2, 2, 0, 0.9, STONES[4], 0.2)
    cbox(p, -1.85, 1.85, -1.85, 1.85, 0.9, 2.6, STONES[2], 0.1, bottom=False)
    cbox(p, -2, 2, -2, 2, 2.6, 3.15, PALE, 0.22)
    for z0, z1, c in ((3.15, 4.7, 0), (4.74, 6.3, 1)):
        cbox(p, -1.2, 1.2, -1.2, 1.2, z0, z1, STONES[c], 0.14, bottom=False)
    cbox(p, -1.4, 1.4, -1.4, 1.4, 6.3, 6.7, GOLD, 0.1)
    cbox(p, -1.75, 1.75, -1.75, 1.75, 6.7, 7.5, PALE, 0.25)
    for i in range(4):
        k.place(turn(90 * i))
        diamond(p, 0, 1.75, 0.72, -1.85)
        plate(p, [(-0.32, 3.5), (0.32, 3.5), (0.32, 6.0), (-0.32, 6.0)], -1.15, -1.32, GOLD, 0.06)
    k.place(Matrix.Identity(4))
    lantern(k, 0, 0, 7.5, 1.35)
    snow(p, -1.35, 1.0, 3.1, 0.75, 0.85, 0.35, rng, (-2, 2, -2, 2, 5), 0.1, 7)
    return k


PILLAR_HALF, PILLAR_CUT = 4.0, 1.2                           # shared section of base, shaft and capital: a square with cut corners
PILLAR_END = [(q.x, q.y) for q in octa(PILLAR_HALF, PILLAR_HALF, PILLAR_CUT, 0)]


def pillar_core(p, z0, z1):
    loft(p, [octa(PILLAR_HALF, PILLAR_HALF, PILLAR_CUT, z0), octa(PILLAR_HALF, PILLAR_HALF, PILLAR_CUT, z1)], SHELL)


def build_pillar_shaft(rng):
    """One drum of the hall pillar; every 8 studs repeat the same rhomb, so any number of drums reads as one shaft."""
    k = Kit()
    p, e = k.body, EDGE
    pillar_core(p, 0, 8)
    for i in range(4):
        k.place(turn(90 * i))
        for j, (z0, z1) in enumerate(((e, 2.65), (2.7, 5.3), (5.35, 8 - e))):
            for s in (-1, 1):
                ash(p, *sorted((s * (1.55 if j % 2 else 1.75), s * 2.78)), z0, z1, -3.8, -4.38, rng, c=0.16)
        plate(p, [(-1.72, e), (1.72, e), (1.72, 8 - e), (-1.72, 8 - e)], -3.8, -4.06, DARK, 0, 1.15)
        for s in (-1, 1):
            plate(p, [(s * 1.45 - 0.13, e), (s * 1.45 + 0.13, e), (s * 1.45 + 0.13, 8 - e), (s * 1.45 - 0.13, 8 - e)], -4.0, -4.24, GOLD, 0.05)
            plate(p, [(0, s * 2.35 + 4 - 0.5), (0.42, s * 2.35 + 4), (0, s * 2.35 + 4 + 0.5), (-0.42, s * 2.35 + 4)], -4.0, -4.22, GOLD, 0.06)
        diamond(p, 0, 4.0, 1.55, -4.06)
        k.place(turn(45 + 90 * i))                           # cut corners: long upright stones, joints offset to the faces
        for z0, z1 in ((e, 4 - e / 2), (4 + e / 2, 8 - e)):
            ash(p, -0.82, 0.82, z0, z1, -4.6, -5.05, rng, c=0.16)
    k.place(Matrix.Identity(4))
    return k


def build_pillar_base(rng):
    k = Kit()
    p = k.body
    pillar_core(p, 1.0, 4.0)
    loft(p, [octa(6, 6, 1.4, 0), octa(6, 6, 1.4, 1.1), octa(5.7, 5.7, 1.3, 1.4)], STONES[4])
    loft(p, [octa(5.45, 5.45, 1.35, 1.4), octa(5.45, 5.45, 1.35, 2.3), octa(5.2, 5.2, 1.3, 2.55)], STONES[2])
    loft(p, [octa(4.95, 4.95, 1.3, 2.5), octa(4.95, 4.95, 1.3, 2.9)], GOLD)
    loft(p, [octa(4.7, 4.7, 1.28, 2.9), octa(4.45, 4.45, 1.25, 3.95)], PALE)
    for i in range(4):
        k.place(turn(90 * i))
        diamond(p, 0, 1.95, 0.5, -5.42)
        for s in (-1, 1):
            plate(p, [(s * 2.6 - 1.1, 1.62), (s * 2.6 + 1.1, 1.62), (s * 2.6 + 1.1, 2.24), (s * 2.6 - 1.1, 2.24)], -5.2, -5.56, STONES[0], 0.1, rng.uniform(0.95, 1.08))
    k.place(Matrix.Identity(4))
    return k


def build_pillar_capital(rng):
    k = Kit()
    p = k.body
    pillar_core(p, 0, 3.0)
    loft(p, [octa(4.55, 4.55, 1.25, 0.05), octa(4.55, 4.55, 1.25, 0.55)], GOLD)
    loft(p, [octa(4.45, 4.45, 1.25, 0.55), octa(5.35, 5.35, 1.35, 2.3)], STONES[2])
    loft(p, [octa(5.6, 5.6, 1.4, 2.3), octa(5.6, 5.6, 1.4, 2.65)], GOLD)
    loft(p, [octa(5.75, 5.75, 1.4, 2.65), octa(5.86, 5.86, 1.38, 2.95), octa(5.86, 5.86, 1.38, 4.0)], PALE)
    for i in range(4):
        k.place(turn(90 * i))
        for x in (-2.9, 0.0, 2.9):                           # corbels under the slab
            tn.obox(p, (x, -5.05, 1.55), (0.62 if x else 0.85, 0.6, 0.72), Matrix.Rotation(math.radians(-24), 3, "X"), STONES[0] if x else GOLD, tint=1.05)
        for x in (-2.7, 0.0, 2.7):
            plate(p, [(x - 1.2, 3.1), (x + 1.2, 3.1), (x + 1.2, 3.85), (x - 1.2, 3.85)], -5.8, -6.0, STONES[(0, 1, 0)[round(x / 2.7) + 1]], 0.08)
    k.place(Matrix.Identity(4))
    return k


PARAPET_LINE = 6.0                                           # outer face: the top edge of a cliff piece, SEAM[-1]
PARAPET_END = [(-6.0, 0.0), (-6.0, 2.6), (-4.7, 2.6), (-4.7, 0.0)]


def parapet_run(p, x0, x1, rng, first=0):
    """Stones of a parapet along x whose line is the cliff top edge y = -6; closed coping in the rhythm of the viaduct."""
    n = round((x1 - x0) / 4)
    for i in range(n):
        a, b = x0 + (x1 - x0) * i / n + EDGE, x0 + (x1 - x0) * (i + 1) / n - EDGE
        cbox(p, a, b, -6.24, -4.5, 1.95, 2.7 if (i + first) % 2 else 3.0, PALE, 0.2, rng.uniform(0.95, 1.06))
        plate(p, [(a, 1.66), (b, 1.66), (b, 1.93), (a, 1.93)], -5.9, -6.2, GOLD, 0.07)
        m = (a + b) / 2 + rng.uniform(-0.4, 0.4)
        for c, d in ((a, m - 0.03), (m + 0.03, b)):
            ash(p, c, d, 0.04, 1.62, -5.9, -6.12, rng, c=0.12)
            q = [(c, -4.62, 0.02), (d, -4.62, 0.02), (d, -4.62, 1.94), (c, -4.62, 1.94)]
            p.poly(q, rng.choice(STONES)[0], Vector((c, -5.4, 1)), tint=rng.uniform(1.15, 1.35))
        if (i + first) % 2 == 0:
            diamond(p, (a + b) / 2, 0.84, 0.6, -6.1)


def build_parapet(rng):
    k = Kit()
    p = k.body
    p.solid(*([Vector((x, y, z)) for x, y in ((-8, -6), (8, -6), (8, -4.7), (-8, -4.7))] for z in (0, 2.6)), SHELL)
    parapet_run(p, -8, 8, rng)
    for x, rx, h in ((-6.1, 1.5, 0.35), (1.7, 1.9, 0.42)):
        snow(p, x, -5.35, 2.95, rx, 0.78, h, rng, (-7.9, 7.9, -6.4, -4.4, 3.5), 0.15, 8)
    return k


def build_parapet_corner(rng):
    """Outer corner for cliff-corner-out: along y = -6 from x = -8, then along x = +6 to y = +8, with a post in the corner."""
    k = Kit()
    p = k.body
    out = [(-8, -6), (6, -6), (6, 8), (4.7, 8), (4.7, -4.7), (-8, -4.7)]
    a, b = [Vector((x, y, 0)) for x, y in out], [Vector((x, y, 2.6)) for x, y in out]
    for i, hint in enumerate(((-1, -5.35), (5.35, 1), (5.35, 7), (5.35, 1), (-1, -5.35), (-7, -5.35))):
        j = (i + 1) % 6
        p.poly([a[i], a[j], b[j], b[i]], SHELL[0], Vector((*hint, 1.3)))
    for ring_, col, z in ((a, SHELL[2], 1.0), (b, SHELL[1], 0.0)):
        for m in ((0, 1, 4, 5), (1, 2, 3, 4)):
            p.poly([ring_[q] for q in m], col, Vector((0, 0, z)))
    for deg, x0, x1, first in ((0, -8, 4.0, 0), (90, -4.0, 8, 1)):
        k.place(turn(deg))
        parapet_run(p, x0, x1, rng, first)
    k.place(turn(0, 5.35, -5.35))
    cbox(p, -1.15, 1.15, -1.15, 1.15, 0.02, 3.2, STONES[2], 0.1, bottom=False)
    cbox(p, -1.3, 1.3, -1.3, 1.3, 3.2, 3.6, GOLD, 0.1)
    cbox(p, -1.4, 1.4, -1.4, 1.4, 3.6, 4.4, PALE, 0.25)
    for deg in (0, 90):
        k.place(turn(0, 5.35, -5.35) @ turn(deg))
        diamond(p, 0, 1.75, 0.85, -1.15)
    k.place(Matrix.Identity(4))
    snow(p, -4.0, -5.35, 2.95, 1.7, 0.78, 0.4, rng, (-7.9, 4, -6.4, -4.4, 3.5), 0.15, 8)
    snow(p, 5.2, -5.4, 4.35, 1.1, 1.05, 0.45, rng, (3.9, 6.8, -6.8, -3.9, 5.2), 0.15, 7)
    return k


# ------------------------------------------------------------------ carved face, fortress rock, door in the rock
FACE_NICHE = (11.4, 2.6, 28.1, -1.2)                         # half width, floor, ceiling and back plane of the recess


def build_face_relief(rng):
    """Two levels: the face of a forefather, cut 7 studs deep into the wall, so that nothing stands out of the cliff cell."""
    k = Kit()
    p, t = k.body, k.trim
    h, hint, own = 32.0, Vector((0, 6, 16)), random.Random(21)
    w, z0, z1, yb = FACE_NICHE
    for a, b in rows(2):
        for x0, x1 in ((-16, -w), (w, 16)) if z0 - 1e-6 <= a[1] and b[1] <= z1 + 1e-6 else ((-16, 16),):
            p.poly([(x0, *a), (x1, *a), (x1, *b), (x0, *b)], SHELL[0], hint)
    for x in (-16.0, 16.0):
        joint_x(p, x, 2, own)
    rough_back(p, -16, 16, 0, h, own)
    p.poly([(-16, SEAM[0][0], 0), (16, SEAM[0][0], 0), (16, BACK, 0), (-16, BACK, 0)], SHELL[2], hint)
    p.poly([(-16, SEAM[-1][0], h), (16, SEAM[-1][0], h), (16, BACK, h), (-16, BACK, h)], ROCKS[1][1], hint)
    p.poly([(-w, yb, z0), (w, yb, z0), (w, yb, z1), (-w, yb, z1)], DARK[0], Vector((0, 5, 16)))          # recess
    for s in (-1, 1):
        zs = [z0, 6, 9.4, 12.8, 16.2, 19.6, 23, z1]
        for za, zb in zip(zs, zs[1:]):
            p.poly([(s * w, -6.4, za), (s * w, yb, za), (s * w, yb, zb), (s * w, -6.4, zb)], rng.choice(STONES)[0], Vector((s * 14, -3, za)), tint=rng.uniform(0.8, 0.95))
    p.poly([(-w, -5.9, z0), (w, -5.9, z0), (w, yb, z0), (-w, yb, z0)], STONES[1][1], Vector((0, -3, 0)))
    p.poly([(-w, -6.4, z1), (w, -6.4, z1), (w, yb, z1), (-w, yb, z1)], STONES[1][2], Vector((0, -3, 31)))
    # frame: plinth course, side piers, two chamfer stones in the upper corners, rune band of the kit
    ashlar(p, -16 + EDGE, 16 - EDGE, [0, 2.25], -5.2, -6.95, rng, 3.4, 5.0)
    cbox(t, -12.0, 12.0, -7.6, -5.0, 2.3, 3.0, GOLD, 0.15)
    for s in (-1, 1):
        x0, x1 = sorted((s * 11.5, s * (16 - EDGE)))
        ashlar(p, x0, x1, [2.45, 4.4, 6.0, 8.0, 9.9, 11.85], -5.2, -6.35, rng, 1.6, 2.7, None, 0.2)
        frieze(t, x0, x1, 11.95, 14.35, -6.75, rng, 4.4)
        ashlar(t, x0, x1, [18.45, 20.4, 22.2, 24.0, 25.9, 27.85], -5.2, -6.35, rng, 1.6, 2.7, None, 0.2)
        ashlar(p, x0, x1, [14.4, 16.0, 18.4], -5.2, -6.85, rng, 1.8, 3.0, None, 0.1)
        x0, x1 = sorted((s * 10.7, s * 12.1))
        for za, zb in zip([3.0, 7.0, 11.0, 15.0, 19.0, 23.0], [7.0, 11.0, 15.0, 19.0, 23.0, 27.9]):
            ash(p, x0, x1, za + 0.04, zb - 0.04, -4.6, -7.3, rng, PALE, 0.2)
        slab(t, [(s * 10.8, 22.6), (s * 10.8, 28.0), (s * 6.2, 28.0)], -2.0, -6.9, STONES[2], 0.2)
    frieze(t, -16 + EDGE, 16 - EDGE, 27.95, 30.35, -6.75, rng, 5.3)
    ashlar(t, -16 + EDGE, 16 - EDGE, [30.4, h - TUCK], -5.2, -6.7, rng, 2.6, 4.4)
    # --- head: skull, cheeks, nose, brows, eyes
    face, hair = STONES[2], BEARD
    loft(t, [octa(8.0, 2.6, 1.6, 9.0, 0, -1.6), octa(8.6, 3.4, 2.2, 14.0, 0, -1.6), octa(8.2, 3.6, 2.4, 20.0, 0, -1.6), octa(7.6, 3.3, 2.2, 25.0, 0, -1.6)], face)
    for s in (-1, 1):
        def q(*pts):
            return [Vector((s * x, y, z)) for x, y, z in pts]
        tn.hull_part(t, q((2.0, -5.0, 14.6), (6.9, -4.2, 14.8), (7.6, -4.2, 17.6), (6.6, -4.7, 18.8), (2.2, -5.0, 18.4), (3.2, -6.7, 16.0), (5.6, -6.3, 16.2), (5.2, -6.2, 17.7), (3.0, -6.4, 17.6)), face, rng, noise=0.015)
        plate(t, [(s * 1.5, 18.4), (s * 6.4, 18.7), (s * 6.7, 20.3), (s * 5.6, 21.3), (s * 1.5, 20.6)], -4.6, -5.3, DARK)
        tn.hull_part(t, q((1.9, -5.2, 18.8), (5.7, -5.2, 19.0), (6.0, -5.2, 20.0), (5.0, -5.2, 20.7), (1.9, -5.2, 20.3), (2.7, -5.95, 19.2), (5.0, -5.9, 19.3), (4.8, -5.9, 20.2), (2.7, -5.95, 20.0)), PALE, rng, noise=0.01)
        plate(t, [(s * 3.0, 19.0), (s * 4.3, 19.0), (s * 4.5, 19.6), (s * 4.3, 20.3), (s * 3.0, 20.3)], -5.6, -6.05, IRON)
        limb(t, q((0.9, -6.1, 20.9), (3.2, -6.7, 21.6), (6.0, -6.2, 22.6), (8.2, -4.6, 22.0)), [1.0, 1.25, 1.1, 0.35], hair, n=6)
        # helmet: cheek guard with gold edge
        slab(t, [(s * 7.3, 12.6), (s * 9.0, 11.2), (s * 10.0, 14.0), (s * 10.0, 24.0), (s * 7.9, 24.0), (s * 7.7, 18.6)], -2.0, -5.9, STONES[1], 0.3)
        for za, zb in ((14.4, 15.0), (22.4, 23.0)):
            plate(t, [(s * 7.9, za), (s * 9.95, za), (s * 9.95, zb), (s * 7.9, zb)], -5.6, -6.15, GOLD, 0.1)
        diamond(t, s * 8.95, 18.7, 1.35, -5.9)
    tn.hull_part(t, [Vector(v) for v in ((-0.95, -5.0, 21.8), (0.95, -5.0, 21.8), (-0.8, -6.6, 20.6), (0.8, -6.6, 20.6), (-2.5, -5.0, 14.6), (2.5, -5.0, 14.6), (-2.5, -6.7, 14.9), (2.5, -6.7, 14.9), (-1.9, -7.4, 16.2), (1.9, -7.4, 16.2), (-1.0, -7.95, 15.4), (1.0, -7.95, 15.4), (-0.9, -7.6, 17.2), (0.9, -7.6, 17.2))], PALE, rng, noise=0.01)
    # helmet: band with signs, facetted dome, middle ridge with a glowing stone
    loft(t, [octa(8.9, 4.4, 2.2, 22.9, 0, -1.6), octa(8.9, 4.4, 2.2, 25.3, 0, -1.6)], DARK, 1.15)
    for z in (22.7, 25.0):
        loft(t, [octa(9.2, 4.75, 2.2, z, 0, -1.6), octa(9.2, 4.75, 2.2, z + 0.5, 0, -1.6)], GOLD)
    loft(t, [octa(8.5, 4.2, 2.2, 25.4, 0, -1.6), octa(7.0, 3.6, 2.0, 27.3, 0, -1.6), octa(5.0, 2.4, 1.4, 28.0, 0, -1.6)], STONES[1], 1.05)
    for i, x in enumerate((-5.3, -3.6, 3.6, 5.3)):
        rune(t, x, 23.45, 1.35, -6.0, i * 2 + 1, GOLD, 0.02)
    slab(t, [(-1.5, 22.2), (0, 21.2), (1.5, 22.2), (1.9, 26.0), (0, 28.0), (-1.9, 26.0)], -5.0, -6.9, GOLD, 0.25)
    plate(t, [(0, 22.7), (1.05, 24.6), (0, 26.6), (-1.05, 24.6)], -6.8, -7.0, DARK)
    plate(k.neon, [(0, 23.3), (0.72, 24.6), (0, 25.9), (-0.72, 24.6)], -6.9, -7.2, (AMBER,) * 3, 0.1)
    # --- moustache, beard in nine carved strands, two braids with gold rings
    for x, bw, zt, zl, d in ((-8.0, 1.5, 12.8, 5.2, 1.6), (8.0, 1.5, 12.8, 5.2, 1.6), (-6.1, 1.6, 14.0, 4.0, 2.0), (6.1, 1.6, 14.0, 4.0, 2.0), (-2.2, 1.45, 13.4, 3.4, 2.4), (2.2, 1.45, 13.4, 3.4, 2.4), (0, 1.5, 13.0, 3.05, 2.8)):
        y = -3.6 - (1 - abs(x) / 9) * 0.9
        lock(t, [(x * 0.92, y, zt, bw, d * 0.8), (x * 1.04, y - 0.2, zt * 0.62 + zl * 0.38, bw * 1.2, d), (x, y - 0.3, zt * 0.25 + zl * 0.75, bw * 0.95, d), (x * 0.94, y - 0.1, zl, bw * 0.3, d * 0.4)], hair, rng.uniform(0.93, 1.05))
    for s in (-1, 1):
        rings = [octa(r0, r0 * 1.05, r0 * 0.4, z, s * 4.15, -5.55) for z, r0 in ((13.2, 1.1), (12.2, 1.55), (10.9, 1.0), (9.9, 1.5), (8.7, 0.95), (7.7, 1.4), (6.5, 0.9), (5.7, 1.2), (4.9, 0.85))]
        loft(t, rings, STONES[1])                            # braid
        cbox(t, *sorted((s * 3.05, s * 5.25)), -7.35, -4.8, 4.1, 5.2, GOLD, 0.2)
        lock(t, [(s * 4.15, -5.2, 4.2, 0.8, 1.6), (s * 4.15, -5.2, 3.05, 1.0, 1.7)], hair)
        limb(t, [(s * 0.2, -6.7, 14.0), (s * 2.6, -6.75, 13.5), (s * 5.6, -6.2, 12.0), (s * 7.4, -5.6, 10.6), (s * 8.0, -5.4, 9.2)], [0.95, 1.2, 1.1, 0.75, 0.2], PALE, n=6)
    lim = (-16 + EDGE, 16 - EDGE, -BACK, 2.0, h - TUCK)
    rocks(p, ((-14.4, -7.0, 0, 4.6, 1.5, 1.0), (-12.5, -7.4, 0, 2.4, 1.2, 0.6), (14.2, -7.0, 0, 3.6, 1.6, 1.0), (12.3, -7.4, 0, 1.9, 1.1, 0.6)), rng, lim, (0, 2))
    for x, y, z, rx, ry in ((-6.9, -7.15, 3.0, 1.7, 0.45), (8.8, -7.1, 3.0, 1.4, 0.45), (-3.0, -7.1, 30.4, 2.4, 0.6), (10.0, -7.1, 30.4, 1.9, 0.6), (-13.6, -7.1, 14.4, 1.6, 0.6)):
        snow(p, x, y, z, rx, ry, 0.45, rng, lim, 0.25, 7)
    return k


def slabs(p, items, rng, lim, snowy=()):
    """Broad rock slabs with an inclined break on top: (x, y, z0, z1, rx, ry, lean). Wider and calmer than boulder()."""
    full = lim
    for i, (x, y, z0, z1, rx, ry, lean) in enumerate(items):
        e = 0.012 * (i + 1)                                  # every slab is cut at its own plane, so no two cut faces coincide
        lim = (full[0] + e, full[1] - e, full[2] + e, full[3], full[4] - e)
        pts, n, ph = [], 6, rng.uniform(-0.25, 0.25)
        for f, s in ((0.0, 1.0), (0.55, 1.04), (1.0, 0.80)):
            for j in range(n):
                a = ph + 2 * math.pi * (j + 0.5) / n
                r = s * rng.uniform(0.92, 1.08)
                dx, dy = math.cos(a) * rx * r, math.sin(a) * ry * r
                pts.append(Vector((min(max(x + dx + lean * f, lim[0]), lim[1]), min(max(y + dy, lim[2]), lim[3]), min(z0 + (z1 - z0) * f + (dx / rx * 0.55 * lean - dy * 0.25 if f else 0), lim[4]))))
        tn.hull_part(p, dedupe(pts), ROCKS[i % 3], rng, noise=0.05)
        if i in snowy:
            snow_over(p, (pts[6:12], pts[12:18]), min(1.0, 0.3 + rx * 0.16), rng, lim, 0.3)


def build_rockwall_a(rng):
    """32 studs of plain rock: three big leaning slabs, a snowy ledge at half height, broken blocks at the foot."""
    k = Kit()
    p = k.body
    lim = cliff_shell(k, 16.0, rng)
    slabs(p, ((-12.4, -4.9, 6.5, 17.4, 5.0, 2.2, 0.5), (-4.4, -4.8, 7.5, 17.8, 4.8, 2.3, -0.6), (3.6, -4.9, 6.0, 17.0, 5.2, 2.2, 0.7), (10.6, -4.9, 7.0, 17.6, 4.4, 2.2, -0.5), (15.0, -4.8, 5.0, 17.2, 2.8, 2.0, 0.2),
              (-14.4, -5.7, 0, 8.6, 4.4, 2.0, 0.4), (-7.4, -5.6, 0, 7.4, 5.0, 2.1, -0.4), (0.6, -5.7, 0, 9.2, 5.0, 2.0, 0.5), (8.0, -5.6, 0, 7.0, 4.8, 2.1, -0.3), (14.2, -5.7, 0, 8.8, 4.0, 2.0, 0.4),
              (-11.4, -6.7, 0, 4.2, 3.4, 1.2, 0.3), (-3.8, -6.8, 0, 3.4, 3.2, 1.1, -0.3), (4.4, -6.8, 0, 4.8, 3.0, 1.1, 0.3), (11.2, -6.9, 0, 3.0, 3.2, 1.0, -0.2),
              (-15.0, -5.0, 5, 17.8, 2.4, 1.9, 0.0), (-8.4, -4.9, 6, 18.2, 2.7, 1.9, 0.2), (-0.2, -4.9, 7, 18.0, 2.7, 1.9, -0.2), (7.6, -4.9, 5, 18.4, 2.7, 1.9, 0.2), (13.4, -4.9, 6, 18.2, 2.6, 1.9, 0.1)),
          rng, lim, (10, 12))
    for x, z, rx, h in ((-13.6, 8.6, 2.4, 0.8), (-6.8, 7.3, 3.2, 0.9), (0.9, 9.2, 2.9, 0.8), (8.3, 6.9, 3.0, 0.9), (13.6, 8.8, 2.2, 0.8)):
        snow(p, x, -6.55, z, rx, 1.0, h, rng, lim, 0.7, 8, 0.55)     # one broken drift along the ledge
    rocks(p, ((-15.0, -7.4, 0, 1.7, 0.9, 0.55), (-7.6, -7.4, 0, 2.0, 1.2, 0.55), (0.3, -7.5, 0, 1.6, 1.2, 0.5), (7.9, -7.4, 0, 1.9, 1.1, 0.55), (14.7, -7.4, 0, 1.6, 1.0, 0.5)), rng, lim)
    return k


def build_rockwall_b(rng):
    """16 studs of plain rock with a dark cleft, a hanging block above it and icicles."""
    k = Kit()
    p = k.body
    lim = cliff_shell(k, 8.0, rng)
    slabs(p, ((-5.4, -5.0, 5.0, 17.6, 3.4, 2.3, -0.4), (5.2, -5.0, 7.0, 17.2, 3.6, 2.2, 0.4), (0.4, -5.5, 10.6, 17.8, 3.5, 2.3, 0.3), (-6.2, -5.8, 0, 9.6, 2.7, 1.9, -0.3), (-3.0, -6.3, 0, 5.6, 2.2, 1.5, -0.4),
              (4.0, -5.9, 0, 10.8, 2.5, 1.9, 0.5), (6.9, -6.0, 0, 7.0, 2.3, 1.7, 0.2), (3.2, -6.9, 0, 3.8, 1.8, 1.0, 0.3), (-6.6, -7.0, 0, 3.2, 1.9, 0.9, -0.2),
              (-7.0, -5.0, 8, 18.0, 2.2, 1.9, 0.0), (-2.4, -4.9, 9, 18.2, 2.0, 1.8, 0.1), (3.0, -4.9, 9, 18.2, 2.0, 1.8, 0.1), (7.2, -5.0, 6, 18.0, 1.8, 1.9, 0.0)), rng, lim, (4, 6, 7))
    snow(p, -6.2, -6.5, 9.4, 1.8, 1.0, 0.8, rng, lim, 0.6, 8, 0.55)
    rocks(p, ((0.3, -7.2, 0, 1.6, 1.3, 0.7), (5.8, -7.55, 0, 1.7, 1.1, 0.6)), rng, lim, (0,), 0.6)
    for x, h in ((-1.3, 1.5), (-0.3, 2.3), (0.7, 1.2), (1.8, 1.8)):
        p.solid(tn.ring(x, -7.0, 11.1, 0.3, 0.3, 5), Vector((x, -7.0, 11.1 - h)), ("#CFE6FF", "#E6F3FF", "#9CC0EA"), apex=True, caps=False)
    return k


ROCK_DOOR = {"width": 10.0, "height": 14.0}


def build_rock_door(rng):
    """Two levels of rock over a door: rough stone posts and one huge lintel, open over the whole depth."""
    k = Kit()
    p, t = k.body, k.trim
    h, hint, own, w, zc = 32.0, Vector((0, 2, 20)), random.Random(23), ROCK_DOOR["width"] / 2, ROCK_DOOR["height"]
    for s in (-1, 1):
        k.glow(s * 6.7, -7.3, 10.6, 5.5, 0.9)
    for a, b in rows(2):
        for x0, x1 in ((-8, -w), (w, 8)):
            p.poly([(x0, *a), (x1, *a), (x1, *b), (x0, *b)], SHELL[0], Vector(((x0 + x1) / 2, 2, 16)))
        if b[1] > zc:                                        # the middle field starts at the lintel
            q = (a[0], max(a[1], zc))
            p.poly([(-w, *q), (w, *q), (w, *b), (-w, *b)], SHELL[0], hint)
    for x in (-8.0, 8.0):
        joint_x(t, x, 2, own)
    rough_back(p, -w, w, zc, h, own)
    p.poly([(-8, SEAM[-1][0], h), (8, SEAM[-1][0], h), (8, BACK, h), (-8, BACK, h)], ROCKS[1][1], hint)
    ys, zs = [-6.4, -3.5, -0.6, 2.3, 5.2, BACK], [0, 2.4, 4.8, 7.2, 9.6, 11.8, zc]
    for s in (-1, 1):
        rough_back(p, *sorted((s * 8.0, s * w)), 0, h, own)
        p.poly([(s * 8, SEAM[0][0], 0), (s * w, SEAM[0][0], 0), (s * w, BACK, 0), (s * 8, BACK, 0)], SHELL[2], Vector((s * 6.5, 0, 5)))
        g = [[Vector((s * (w + (own.uniform(0.1, 0.7) if 0 < i < len(ys) - 1 and 0 < j < len(zs) - 1 else 0)), y, z)) for j, z in enumerate(zs)] for i, y in enumerate(ys)]
        for i in range(len(ys) - 1):                         # hewn passage, only recesses, so the full width stays clear
            for j in range(len(zs) - 1):
                col = rng.choice(ROCKS)[0]
                for tri in ((g[i][j], g[i + 1][j], g[i + 1][j + 1]), (g[i][j], g[i + 1][j + 1], g[i][j + 1])):
                    p.poly(tri, col, Vector((s * 12, 1, 7)), tint=rng.uniform(0.7, 0.9))
    for y0, y1 in zip(ys, ys[1:]):
        p.poly([(-w, y0, zc), (w, y0, zc), (w, y1, zc), (-w, y1, zc)], rng.choice(ROCKS)[0], Vector((0, 2, 25)), tint=rng.uniform(0.9, 1.05))
    for s in (-1, 1):                                        # posts of three rough stones
        for i, (z0, z1) in enumerate(((0, 4.4), (4.45, 8.2), (8.25, zc))):
            cbox(p, *sorted((s * w, s * (7.5 if i % 2 else 7.8))), -7.9 if i == 0 else -7.45, -5.0, z0, z1, (STONES[4], PALE, STONES[2])[i], 0.25, rng.uniform(0.96, 1.05), bottom=False)
        cbox(p, *sorted((s * 6.0, s * 7.4)), -7.95, -6.2, 8.9, 9.3, GOLD, 0.1)
        lantern(k, s * 6.7, -7.35, 9.3, 0.85)
    outline = [(-7.9, zc), (7.9, zc), (7.9, 17.0), (5.6, 18.6), (-5.6, 18.6), (-7.9, 17.0)]
    plate(p, outline, -5.0, -7.75, PALE, 0.35)               # lintel
    p.poly([(-7.9, -7.4, zc), (7.9, -7.4, zc), (7.9, -5.0, zc), (-7.9, -5.0, zc)], STONES[2][2], Vector((0, -6, 20)))
    diamond(p, 0, 16.3, 1.5, -7.75)
    for i, x in enumerate((-5.2, -3.4, 3.4, 5.2)):
        rune(p, x, 15.45, 1.7, -7.75, i + 2, GOLD, 0.02)
    lim = (-8 + EDGE, 8 - EDGE, -BACK, 2.0, h - TUCK)
    slabs(t, ((-5.6, -5.0, 22, 33.6, 3.3, 2.3, 0.4), (0.4, -4.9, 23, 33.9, 3.8, 2.4, -0.4), (6.0, -5.0, 21, 33.2, 3.2, 2.3, 0.3), (-4.8, -5.8, 17.4, 25.0, 4.0, 1.9, 0.4), (3.6, -5.8, 17.6, 26.8, 4.6, 1.9, -0.5), (-0.6, -6.5, 18.0, 22.0, 3.2, 1.3, 0.3),
              (-7.0, -5.0, 22, 34, 2.2, 1.9, 0.0), (-2.8, -4.9, 23, 34, 2.4, 1.9, 0.1), (3.2, -4.9, 23, 34, 2.4, 1.9, 0.1), (7.0, -5.0, 22, 34, 2.0, 1.9, 0.0)),
          rng, lim, (5,))
    for x, z, rx, h in ((-4.6, 25.0, 2.7, 0.8), (3.2, 26.8, 3.0, 0.9)):
        snow(t, x, -6.4, z, rx, 1.0, h, rng, lim, 0.7, 8, 0.55)
    rocks(p, ((-7.2, -7.3, 0, 2.6, 0.7, 0.65), (7.2, -7.3, 0, 1.9, 0.7, 0.65)), rng, (-8 + EDGE, 8 - EDGE, -8, 2, 32), (0,), 0.5)
    for x, rx in ((-3.4, 2.1), (3.9, 1.4)):
        snow(p, x, -6.9, 18.6, rx, 0.75, 0.55, rng, lim, 0.3, 8)
    return k


# ------------------------------------------------------------------ catalogue
def box(name, size, centre):
    return {"name": f"COL {name}", "module": "mesh", "fidelity": "Box", "sizeStuds": size, "centerStuds": centre}


def hull(name, verts):
    lo, hi = ([f(v[i] for v in verts) for i in range(3)] for f in (min, max))
    return {"name": f"COL {name}", "module": "mesh", "fidelity": "Hull", "sizeStuds": [round(b - a, 3) for a, b in zip(lo, hi)],
            "centerStuds": [round((a + b) / 2, 3) for a, b in zip(lo, hi)], "verticesStuds": [list(v) for v in verts]}


def ramp(name, x0, x1, lift):
    """Wedge along the flight, its slope parallel to the line through the step noses."""
    pts = [[-16.0, 0.0], [16.0, 0.0], [16.0, 16.0 + lift]] + ([[-16.0, lift]] if lift else [])
    return hull(name, [[x, y, z] for x in (x0, x1) for y, z in pts])


def haunches(arch, y0, y1):
    """Convex pieces above an arch; arch = [(half width, z)] from the springing to the crown, chords outside the vault."""
    out, side = [], arch[0][0]
    for i, (a, b) in enumerate(zip(arch, arch[1:])):
        for s, tag in ((-1, "left"), (1, "right")):
            pts = [(s * a[0], a[1])] + ([(s * side, a[1])] if side - a[0] > 1e-6 else []) + [(s * side, b[1]), (s * b[0], b[1])]
            out.append(hull(f"arch {tag} {i + 1}", [[x, y, z] for y in (y0, y1) for x, z in pts]))
    return out


DOOR_COL = "COL doors"
GATE_COL = [dict(box("doors", [14.2, 0.5, 18.0], [0, PORTAL_BACK - 0.25, 9.0]), removable=True), box("left bay", [9.0, 15.0, 18.0], [-11.5, 0.5, 9.0]), box("right bay", [9.0, 15.0, 18.0], [11.5, 0.5, 9.0]),
            box("upper storey", [32.0, 15.0, 14.0], [0, 0.5, 25.0])] + haunches([(7.0, 11.0), (6.3, 14.4), (4.4, 16.8), (1.5, 18.0)], -7.0, -3.4)
PARAPETS = lambda length: [box("parapet front", [length, 1.3, 3.0], [0, -7.4, 17.5]), box("parapet rear", [length, 1.3, 3.0], [0, 7.4, 17.5])]
SPAN_COL = [box("deck", [32.0, 15.4, 3.3], [0, 0, 14.35]), *PARAPETS(32.0), box("left foot", [3.0, 15.0, 12.7], [-14.5, 0, 6.35]), box("right foot", [3.0, 15.0, 12.7], [14.5, 0, 6.35])] \
    + haunches([(13.0, 2.6), (12.0, 7.0), (8.7, 10.5), (2.6, 12.7)], -7.4, 7.4)
CLIFF_WITH = ["env-toydwarf-cliff-corner-out", "env-toydwarf-cliff-cap-snow", "env-toydwarf-cliff-hall-gate", "env-toydwarf-stairs-carved"]

ASSETS = {
    "cliff-wall-a": dict(fn=build_cliff_wall, seed=1201, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf cliff wall A: long straight cliff module, dressed granite masonry with a gold rune band broken by rough living rock, snow on the ledges and one amber wall lantern.",
        tags=["cliff", "wall", "granite", "masonry", "modular", "lantern"], ground="flat ground or on top of another cliff level; back against the mountain", with_=CLIFF_WITH,
        fit={"W": 32, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "x+"]}, col=[box("cliff", [32.0, 14.6, 16.0], [0, 0.7, 8.0])],
        colnote="one box to y = -6.6; rocks and stones that stand further out are not collidable"),
    "cliff-corner-out": dict(fn=build_cliff_corner, seed=1202, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf outer cliff corner: module with big quoins, a wrapped gold rune band, rough rock and a corner lantern; joins a wall on its left and a wall turned by 90 degrees behind it.",
        tags=["cliff", "corner", "granite", "masonry", "modular", "lantern"], ground="flat ground or on top of another cliff level", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 16, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "y+"], "exposedFaces": ["-Y", "+X"]}, col=[box("corner", [14.6, 14.6, 16.0], [-0.7, 0.7, 8.0])],
        colnote="one box to 6.6 studs on both exposed faces; rocks further out are not collidable"),
    "cliff-cap-snow": dict(fn=build_cap, seed=1203, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy snow cap for one cliff cell: thick faceted snow with overhanging lips at the front and the free ends, icicles and granite tips.",
        tags=["snow", "cap", "cliff", "winter", "modular", "icicle"], ground="flat top of a cliff module; two caps per 32 studs, on an outer corner two crossed caps", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-corner-out"],
        fit={"W": 16, "depth": 16, "contactZ": 0, "sitsOnZ": 16, "freeEnds": "a snow lip hangs beyond the cell at x- and x+; the next cap and cliff piece of a row hide it"}, col=[box("snow", [16.0, 14.4, 1.6], [0, 0.8, 0.8])], colnote="walkable box; the front lip, the side lips and the icicles are not collidable"),
    "cliff-hall-gate": dict(fn=build_gate, seed=1204, cat="structure", sub="gate", grid="16-stud grid",
        summary="Toy dwarf hall gate: two-level fortress front with a tall portal arch, large closed double doors, pillars with navy hammer banners and braziers, a glowing rune lintel, a shield and a lit gallery.",
        tags=["gate", "portal", "fortress", "hall", "landmark", "banner", "rune", "modular"], ground="flat, in a two-level cliff row", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-tile-paving", "env-toydwarf-stairs-carved"],
        fit={"W": 32, "H": 32, "depth": 16, "levels": 2, "seamFaces": ["x-", "x+"], "opening": {"width": 14, "height": 18, "springingZ": 11, "shape": "round arch, through passage from y -8 to +8"},
             "doors": {"default": "closed", "collisionProxy": DOOR_COL, "leaves": [
                 {"mesh": f"env-toydwarf-cliff-hall-gate_door-{t}", "pivotStuds": [s * DOOR["pivot"], PORTAL_BACK, 0], "axis": "z", "openDeg": -s * DOOR["open"],
                  "swing": f"inwards (towards +y), {'counter-clockwise' if s < 0 else 'clockwise'} seen from above"} for s, t in ((-1, "l"), (1, "r"))]}}, col=GATE_COL,
        colnote="the passage between the bays stays free over the whole depth; arch wedges follow the vault; COL doors blocks the closed doors: remove it or switch it off while they are open; banners, braziers and lanterns are not collidable"),
    "viaduct-span": dict(fn=build_span, seed=1205, cat="structure", sub="bridge", grid="16-stud grid",
        summary="Toy dwarf viaduct span: stone arch with a broad paved deck level with one cliff level, stone parapets, gold string course and lantern posts.",
        tags=["bridge", "viaduct", "arch", "stone", "modular", "lantern"], ground="gorge floor or river bed; the deck is level with one cliff level", with_=["env-toydwarf-viaduct-pier", "env-toydwarf-cliff-wall-a"],
        fit={"L": 32, "deckWidth": 16, "deckTopZ": 16, "parapetHeight": 3, "archClear": {"width": 26, "height": 12.6}, "endFaces": ["x-", "x+"]}, col=SPAN_COL,
        colnote="deck, parapets and feet are boxes, arch wedges keep the way under the arch free; lanterns are not collidable"),
    "viaduct-pier": dict(fn=build_pier, seed=1206, cat="structure", sub="bridge", grid="16-stud grid",
        summary="Toy dwarf viaduct pier: solid pier with the same deck and parapets as the span, a buttress with a navy hammer banner on both sides and four lanterns.",
        tags=["bridge", "viaduct", "pier", "stone", "modular", "banner", "lantern"], ground="gorge floor or river bed, between two spans or at a cliff edge", with_=["env-toydwarf-viaduct-span"],
        fit={"L": 16, "deckWidth": 16, "deckTopZ": 16, "parapetHeight": 3, "endFaces": ["x-", "x+"]},
        col=[box("pier", [16.0, 15.2, 16.0], [0, 0, 8.0]), *PARAPETS(16.0), box("buttress front", [9.8, 3.0, 19.5], [0, -8.1, 9.75]), box("buttress rear", [9.8, 3.0, 19.5], [0, 8.1, 9.75])],
        colnote="lanterns, banners and foot rocks are not collidable"),
    "stairs-carved": dict(fn=build_stairs, seed=1207, cat="structure", sub="stairs", grid="16-stud grid",
        summary="Toy dwarf carved stairs: broad flight that climbs one cliff level, stepped cheek walls with gold rhombs, four lantern posts and a little snow.",
        tags=["stairs", "steps", "granite", "modular", "lantern"], ground="flat; the top end is flush with one cliff level", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-tile-paving"],
        fit={"W": 16, "rise": 16, "run": 32, "steps": 16, "slopeDeg": 26.565, "clearWidth": 12.8, "topEdge": "y = +16, z = 16"},
        col=[ramp("ramp", -6.4, 6.4, 0.0), ramp("left cheek", -8.0, -6.4, 3.0), ramp("right cheek", 6.4, 8.0, 3.0)],
        colnote="one wedge along the flight instead of stacked boxes, so walking up is smooth; cheek walls are raised wedges; lanterns are not collidable"),
    "rail-straight": dict(fn=build_rail, seed=1208, cat="structure", sub="rail", grid="16-stud grid along y",
        summary="Toy dwarf mine track, straight piece: iron rails on wooden sleepers and granite ballast.",
        tags=["rail", "track", "mine", "wood", "iron", "modular"], ground="flat floor or paving", with_=["env-toydwarf-rail-curve", "env-toydwarf-ore-cart", "env-toydwarf-tile-paving"],
        fit={"L": 16, "gauge": GAUGE, "railTopZ": RAIL_TOP, "axis": "y", "railFaces": ["y-", "y+"]}, col=[box("bed", [7.0, 16.0, 0.4], [0, 0, 0.2])], colnote="low bed only, so players do not trip over rails and sleepers"),
    "ore-cart": dict(fn=build_cart, seed=1209, cat="prop", sub="prop", grid="on the rail, travel along y",
        summary="Toy dwarf ore cart: flared plank tub with iron straps and gold corners, loaded with granite ore, gold nuggets and blue crystals; runs on the mine track.",
        tags=["cart", "ore", "mine", "wood", "crystal", "rail"], ground="rail top, or flat ground", with_=["env-toydwarf-rail-straight", "env-toydwarf-ore-crystal-blue"],
        fit={"gauge": GAUGE, "wheelContactZ": 0, "standsOnRailZ": RAIL_TOP, "axis": "y"}, col=[box("cart", [5.4, 7.4, 5.3], [0, 0, 2.65])], colnote="one box to the tub rim; the load is not collidable"),
    "ore-crystal-blue": dict(fn=build_crystal, seed=1210, cat="rock", sub="crystal", grid="free placement",
        summary="Toy blue ore crystal: cluster of fifteen leaning six-sided crystals on granite, the small ones glowing.",
        tags=["crystal", "ore", "blue", "mine", "glow"], ground="rock, cave floor, snow", with_=["env-toydwarf-ore-cart", "env-toydwarf-snow-mound"],
        fit={}, col=[hull("crystal", [[-4.4, -1.8, 0], [4.4, -1.8, 0], [2.5, 3.4, 0], [-2.5, 3.4, 0], [0.3, -2.6, 0], [-3.4, 0.4, 7.2], [3.5, 0.6, 7.6], [0.3, 0.4, 9.4]])], colnote="one hull around the cluster"),
    "tile-paving": dict(fn=build_tile, seed=1211, cat="terrain", sub="ground", grid="8-stud grid, rotate in 90 degree steps",
        summary="Toy dwarf paving tile: chamfered lavender-grey granite slabs in straight courses, continues on all sides.",
        tags=["ground", "tile", "paving", "granite", "modular"], ground="flat; tile on the 8-stud grid", with_=["env-toydwarf-cliff-hall-gate", "env-toy-ground-grass", "env-toy-ground-dirt-path"],
        fit={"W": 8, "depth": 8, "thickness": 0.5}, col=[box("tile", [8.0, 8.0, 0.5], [0, 0, 0.25])], colnote="walkable box"),
    "snow-mound": dict(fn=build_mound, seed=1212, cat="terrain", sub="snow", grid="free placement",
        summary="Toy snow mound: heap of faceted snow lumps with two granite tips.",
        tags=["snow", "mound", "winter", "scatter"], ground="snow, rock, along walls and paths", with_=["env-toydwarf-cliff-wall-a", "env-toy-spruce-a"],
        fit={}, col=[hull("mound", [[-4.2, -1.6, 0], [4.2, -1.6, 0], [3.6, 2.4, 0], [-3.6, 2.2, 0], [-1.4, -0.6, 2.5], [1.6, -0.4, 2.6], [1.4, 1.4, 2.7], [-1.0, 1.4, 2.6]])], colnote="walkable hull"),
    "cliff-wall-b": dict(fn=build_cliff_wall_b, seed=1213, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf cliff wall B: long straight cliff module of mostly living rock, a high mass on the left and a lower one on the right, between them a small carved facade with two pilasters and a gold rhomb panel; thick snow, no lantern.",
        tags=["cliff", "wall", "granite", "rock", "snow", "modular"], ground="flat ground or on top of another cliff level; back against the mountain", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-wall-c", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 32, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "x+"]}, col=[box("cliff", [32.0, 14.6, 16.0], [0, 0.7, 8.0])],
        colnote="one box to y = -6.6; rocks and stones that stand further out are not collidable"),
    "cliff-wall-c": dict(fn=build_cliff_wall_c, seed=1214, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf cliff wall C: short straight module, closed masonry with a gold rune band, a middle buttress with a navy hammer banner and a few snowy rocks at the foot; fills short gaps in a row.",
        tags=["cliff", "wall", "granite", "masonry", "banner", "modular"], ground="flat ground or on top of another cliff level; back against the mountain", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-wall-b", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 16, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "x+"]}, col=[box("cliff", [16.0, 14.6, 16.0], [0, 0.7, 8.0])],
        colnote="one box to y = -6.6; buttress, banner and rocks further out are not collidable"),
    "cliff-corner-in": dict(fn=build_cliff_corner_in, seed=1215, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf inner cliff corner: module for a concave 90 degree turn, a diagonal corner pillar with gold bands, a glowing rune panel and a lantern; joins a wall on its left and a wall turned by -90 degrees in front of it.",
        tags=["cliff", "corner", "granite", "masonry", "modular", "lantern"], ground="flat ground or on top of another cliff level", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 16, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "y-"], "exposedFaces": ["-Y", "-X"], "snowCaps": "two crossed caps: one unturned, one turned by -90 degrees and 0.12 higher"},
        col=[box("rear", [16.0, 14.6, 16.0], [0, 0.7, 8.0]), box("side", [14.6, 1.4, 16.0], [0.7, -7.3, 8.0])], colnote="two boxes that leave the niche of 1.4 studs free; the corner pillar is not collidable"),
    **{f"cliff-end-{t}": dict(fn=lambda rng, s=s: cliff_end(rng, s), seed=seed, cat="terrain", sub="cliff", grid="16-stud grid",
        summary=f"Toy dwarf cliff end, {side}: module that closes a row at its {side} end, masonry breaks up into high living rock with snow; joins only at its {other} side, one lantern.",
        tags=["cliff", "end", "granite", "rock", "snow", "modular", "lantern"], ground="flat ground or on top of another cliff level; free end of a row", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-wall-b", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 16, "H": 16, "depth": 16, "levels": 1, "seamFaces": [face], "freeEnd": free, "mirrorOf": f"env-toydwarf-cliff-end-{'l' if t == 'r' else 'r'}"},
        col=[box("end", [15.0, 14.6, 16.0], [-0.5 * s, 0.7, 8.0])], colnote="one box to 7 studs at the free end; rocks further out are not collidable")
       for t, s, seed, side, other, face, free in (("l", -1, 1216, "left", "right", "x+", "x-"), ("r", 1, 1217, "right", "left", "x-", "x+"))},
    "cliff-window": dict(fn=build_cliff_window, seed=1218, cat="structure", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf cliff window: short cliff module with a lit amber double window on a common sill between two pilasters, gold rune band and snow.",
        tags=["cliff", "window", "granite", "masonry", "modular", "light"], ground="flat ground or on top of another cliff level; back against the mountain", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-rune", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 16, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "x+"]}, col=[box("cliff", [16.0, 14.6, 16.0], [0, 0.7, 8.0])],
        colnote="one box to y = -6.6; the windows are closed, sill and pilasters further out are not collidable"),
    "cliff-rune": dict(fn=build_cliff_rune, seed=1219, cat="structure", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf rune cliff: short cliff module with a large gold-framed stone tablet, eight glowing angular signs and a glowing rhomb.",
        tags=["cliff", "rune", "granite", "masonry", "modular", "glow", "landmark"], ground="flat ground or on top of another cliff level; back against the mountain", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-window", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 16, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "x+"]}, col=[box("cliff", [16.0, 14.6, 16.0], [0, 0.7, 8.0])],
        colnote="one box to y = -6.6; the tablet further out is not collidable"),
    "cliff-mine-gate": dict(fn=build_mine_gate, seed=1220, cat="structure", sub="gate", grid="16-stud grid",
        summary="Toy dwarf mine gate: cliff front over two levels with a stone portal, a heavy timber frame, lanterns, braziers and a glowing rune lintel; an open tunnel with room for the mine track runs through.",
        tags=["gate", "mine", "portal", "tunnel", "timber", "rune", "modular", "landmark"], ground="flat, in a two-level cliff row; track gauge 4 runs through along y", with_=["env-toydwarf-rail-straight", "env-toydwarf-ore-cart", "env-toydwarf-cliff-wall-a"],
        fit={"W": 32, "H": 32, "depth": 16, "levels": 2, "seamFaces": ["x-", "x+"],
             "occupiesLevels": "two cliff levels (z 0 to 32): the opening lies in the lower one, portal head and rock in the upper one; put two stacked walls beside it",
             "opening": {"width": 12, "height": 11, "shape": "box, through passage from y -8 to +8", "betweenPostsStuds": 13.2, "underLintelStuds": 14.4}, "gauge": GAUGE,
             "tunnelPort": {**TUNNEL, "face": "y+", "source": "numbers only, from tools/gen/robelior_volcano_kit.py on branch feat/robelior-mountains; not merged, not tested against its meshes",
                            "placement": "tunnel piece behind it at this level - 2, so that its floor is level with z = 0 here",
                            "railNote": "its rail top lies about 0.45 above the floor, ours 1.1: do not mix both tracks in one line, or ramp 0.65 studs"}},
        col=[box("left bay", [8.0, 14.6, 16.0], [-12.0, 0.7, 8.0]), box("right bay", [8.0, 14.6, 16.0], [12.0, 0.7, 8.0]), box("upper storey", [32.0, 14.6, 16.0], [0, 0.7, 24.0]),
             box("left post", [2.0, 2.0, 14.4], [-7.6, -7.0, 7.2]), box("right post", [2.0, 2.0, 14.4], [7.6, -7.0, 7.2]), box("lintel", [21.0, 2.0, 4.6], [0, -7.0, 16.7])],
        colnote="passage 12 x 11 stays free; inner timber sets, braces, braziers and lanterns are not collidable"),
    "viaduct-end": dict(fn=build_viaduct_end, seed=1221, cat="structure", sub="bridge", grid="2 studs long, between a viaduct cell and a cliff cell",
        summary="Toy dwarf viaduct end: short abutment that carries the deck from the last viaduct piece to the top edge of a cliff wall, with gold-banded end posts and two lanterns.",
        tags=["bridge", "viaduct", "abutment", "stone", "modular", "lantern"], ground="foot of the cliff wall that carries the bridge head", with_=["env-toydwarf-viaduct-span", "env-toydwarf-viaduct-pier", "env-toydwarf-cliff-wall-c"],
        fit={"L": 2, "deckWidth": 16, "deckTopZ": 16, "parapetHeight": 3, "endFaces": ["x-"], "cliffEdge": {"x": 1.0, "z": 16.0, "meets": "top edge of a cliff piece (y = -6, z = 16)"},
             "placement": "in front of an unturned cliff piece at (x, y, z): put it at (x, y - 7, z), turned by +90 degrees; the viaduct cell ends at y - 8",
             "noSnowCapBehind": "leave out cliff-cap-snow on the cells behind the bridge head: the walkway is the cliff top at z = 16; lay paving there only outside the deck, flush at z = 16"},
        col=[box("abutment", [2.0, 17.2, 16.0], [0, 0, 8.0]), box("post front", [1.9, 2.4, 4.75], [0, -7.45, 18.375]), box("post rear", [1.9, 2.4, 4.75], [0, 7.45, 18.375])], colnote="lanterns are not collidable"),
    "stairs-landing": dict(fn=build_landing, seed=1222, cat="structure", sub="stairs", grid="16-stud grid",
        summary="Toy dwarf stairs landing: platform one cliff level high, paved top, open at the front and the right, stone parapets on the other two sides, one lantern.",
        tags=["stairs", "landing", "platform", "granite", "modular", "lantern"], ground="flat, at the top end of a flight", with_=["env-toydwarf-stairs-carved", "env-toydwarf-cliff-wall-a"],
        fit={"W": 16, "depth": 16, "H": 16, "topZ": 16, "openSides": ["y-", "x+"], "parapetSides": ["x-", "y+"], "parapetHeight": 3, "placement": "a flight arrives at y = -8 (stairs centre 24 studs in front); turned by -90 degrees the open sides are x- and y-"},
        col=[box("platform", [16.0, 16.0, 16.0], [0, 0, 8.0]), box("parapet left", [1.5, 16.0, 3.0], [-7.25, 0, 17.5]), box("parapet rear", [16.0, 1.5, 3.0], [0, 7.25, 17.5]), box("corner post", [1.5, 1.5, 2.4], [7.25, -7.25, 17.2])],
        colnote="the lantern is not collidable"),
    "tile-rock": dict(fn=build_tile_rock, seed=1223, cat="terrain", sub="ground", grid="8-stud grid, rotate in 90 degree steps",
        summary="Toy rock ground tile: rough faceted lavender-grey rock with loose slabs; continues in any rotation.",
        tags=["ground", "tile", "rock", "rough", "modular"], ground="flat; tile on the 8-stud grid", with_=["env-toydwarf-tile-paving", "env-toydwarf-tile-snow", "env-toydwarf-rock-snow-small"],
        fit={"W": 8, "depth": 8, "thickness": 0.5}, col=[box("tile", [8.0, 8.0, 0.5], [0, 0, 0.25])], colnote="walkable box"),
    "tile-snow": dict(fn=build_tile_snow, seed=1224, cat="terrain", sub="ground", grid="8-stud grid, rotate in 90 degree steps",
        summary="Toy snow ground tile: softly faceted snow; continues in any rotation.",
        tags=["ground", "tile", "snow", "winter", "modular"], ground="flat; tile on the 8-stud grid", with_=["env-toydwarf-tile-rock", "env-toydwarf-snow-mound", "env-toydwarf-rock-snow-large"],
        fit={"W": 8, "depth": 8, "thickness": 0.5}, col=[box("tile", [8.0, 8.0, 0.5], [0, 0, 0.25])], colnote="walkable box"),
    "rail-curve": dict(fn=build_rail_curve, seed=1225, cat="structure", sub="rail", grid="16-stud grid",
        summary="Toy dwarf mine track, curve: 90 degree turn in one cell, iron rails on wooden sleepers and granite ballast.",
        tags=["rail", "track", "mine", "curve", "wood", "iron", "modular"], ground="flat floor or paving", with_=["env-toydwarf-rail-straight", "env-toydwarf-ore-cart"],
        fit={"L": 16, "gauge": GAUGE, "railTopZ": RAIL_TOP, "radius": CURVE_R, "arcCentre": [8, -8], "railFaces": ["y-", "x+"]},
        col=[hull("bed 1", [[x, y, z] for x, y in ((-3.6, -8), (3.6, -8), (4.5, -5.4), (-2.6, -3.2)) for z in (0, 0.4)]), hull("bed 2", [[x, y, z] for x, y in ((4.5, -5.4), (-2.6, -3.2), (3.2, 2.6), (5.4, -4.5)) for z in (0, 0.4)]),
             hull("bed 3", [[x, y, z] for x, y in ((8, -3.6), (8, 3.6), (3.2, 2.6), (5.4, -4.5)) for z in (0, 0.4)])], colnote="low bed only in three flat hulls, so players do not trip over rails and sleepers"),
    "crane": dict(fn=build_crane, seed=1226, cat="structure", sub="prop", grid="free placement",
        summary="Toy dwarf mine crane: timber A-frame on a stone plinth, slanting jib to the front, winch with rope and an ore crate hanging on the hook.",
        tags=["crane", "mine", "wood", "rope", "winch", "crate", "ore"], ground="flat floor, paving, quay or mine yard", with_=["env-toydwarf-ore-cart", "env-toydwarf-rail-straight", "env-toydwarf-cliff-mine-gate"],
        fit={"hookAt": [0, -9.35, 3.3], "loadClearanceBelow": 3.3}, col=[box("plinth", [6.6, 7.2, 1.6], [0, 0.7, 0.8]), hull("frame", [[-2.0, -0.9, 1.6], [2.0, -0.9, 1.6], [-2.0, 4.0, 1.6], [2.0, 4.0, 1.6], [-1.2, -0.3, 12.3], [1.2, -0.3, 12.3], [-1.2, 1.0, 12.3], [1.2, 1.0, 12.3]])],
        colnote="plinth and frame only; jib, ropes and the hanging crate are not collidable"),
    "ore-iron": dict(fn=build_ore_iron, seed=1227, cat="rock", sub="ore", grid="free placement",
        summary="Toy iron ore: granite blocks with rust-red and steel-grey lumps of ore.",
        tags=["ore", "iron", "rock", "mine", "resource"], ground="rock, cave floor, mine yard", with_=["env-toydwarf-ore-cart", "env-toydwarf-ore-gold", "env-toydwarf-tile-rock"],
        fit={}, col=[hull("ore", [[-4.2, -1.8, 0], [4.2, -1.8, 0], [3.4, 2.0, 0], [-3.4, 2.4, 0], [0.4, -2.9, 0], [-2.2, -0.6, 4.4], [0.8, -0.6, 4.6], [-0.6, 1.8, 4.6], [3.2, 0.2, 3.4]])], colnote="one hull around the group"),
    "ore-gold": dict(fn=build_ore_gold, seed=1228, cat="rock", sub="ore", grid="free placement",
        summary="Toy gold ore: granite blocks with stepped gold cubes.",
        tags=["ore", "gold", "rock", "mine", "resource", "treasure"], ground="rock, cave floor, mine yard", with_=["env-toydwarf-ore-cart", "env-toydwarf-ore-iron", "env-toydwarf-tile-rock"],
        fit={}, col=[hull("ore", [[-4.2, -1.8, 0], [4.2, -1.6, 0], [3.4, 2.2, 0], [-3.2, 2.2, 0], [-0.4, -2.9, 0], [-0.8, -0.6, 4.9], [1.8, -0.4, 5.0], [0.6, 1.9, 4.8], [-3.0, 0.2, 3.6]])], colnote="one hull around the group"),
    "ore-crystal-amber": dict(fn=build_crystal_amber, seed=1229, cat="rock", sub="crystal", grid="free placement",
        summary="Toy amber ore crystal: large cluster of fourteen broad golden six-sided crystals on granite, the small ones glowing.",
        tags=["crystal", "ore", "amber", "gold", "mine", "glow"], ground="rock, cave floor, snow", with_=["env-toydwarf-ore-crystal-blue", "env-toydwarf-ore-gold", "env-toydwarf-tile-rock"],
        fit={}, col=[hull("crystal", [[-5.8, -2.0, 0], [5.8, -1.8, 0], [3.4, 4.0, 0], [-3.4, 4.0, 0], [0.6, -4.0, 0], [-5.0, -0.2, 7.0], [4.6, 0.4, 7.4], [-1.4, 0.7, 11.8], [1.4, 3.2, 6.4]])], colnote="one hull around the cluster"),
    "rock-snow-small": dict(fn=build_rock_snow_small, seed=1230, cat="rock", sub="rock", grid="free placement",
        summary="Toy small snowy rock: one granite block with three smaller pieces, a snow blanket on top.",
        tags=["rock", "snow", "granite", "winter", "scatter"], ground="snow, rock, along walls and paths", with_=["env-toydwarf-rock-snow-large", "env-toydwarf-snow-mound", "env-toy-spruce-a"],
        fit={}, col=[hull("rock", [[-2.8, -1.0, 0], [2.6, -1.4, 0], [1.8, 1.8, 0], [-1.6, 1.8, 0], [-1.0, -0.6, 3.0], [1.4, -0.6, 3.1], [1.0, 1.2, 3.1], [-0.8, 1.2, 3.0]])], colnote="one hull"),
    "rock-snow-large": dict(fn=build_rock_snow_large, seed=1231, cat="rock", sub="rock", grid="free placement",
        summary="Toy large snowy rock group: three high granite blocks with fallen pieces and thick snow blankets.",
        tags=["rock", "snow", "granite", "winter", "boulder", "landmark"], ground="snow, rock, foot of cliffs", with_=["env-toydwarf-rock-snow-small", "env-toydwarf-snow-mound", "env-toydwarf-cliff-wall-b"],
        fit={}, col=[hull("main block", [[-4.4, -2.4, 0], [3.0, -2.6, 0], [3.0, 4.0, 0], [-4.4, 4.0, 0], [-3.4, -1.4, 9.8], [1.8, -1.4, 9.8], [1.8, 3.0, 9.8], [-3.4, 3.0, 9.8]]), hull("right block", [[0.4, -2.6, 0], [6.6, -2.4, 0], [6.4, 3.0, 0], [1.0, 3.6, 0], [1.4, -1.6, 7.0], [5.4, -1.6, 7.0], [5.4, 2.0, 7.0], [1.4, 2.0, 7.0]]),
                      hull("left block", [[-7.2, -2.0, 0], [-1.8, -2.6, 0], [-2.0, 3.2, 0], [-6.4, 2.4, 0], [-6.2, -1.4, 5.8], [-2.8, -1.4, 5.8], [-2.8, 1.6, 5.8], [-6.2, 1.6, 5.8]])], colnote="three hulls; small pieces at the foot are not collidable"),
    "statue-guardian": dict(fn=build_statue, seed=1232, cat="structure", sub="statue", grid="16-stud grid",
        summary="Toy dwarf guardian statue: colossal stocky dwarf in stone on a rune plinth, crested helmet, broad ringed beard, tall war hammer in the left hand and a standing rhomb shield under the right one.",
        tags=["statue", "guardian", "hammer", "shield", "granite", "landmark"], ground="flat court, on both sides of a gate or at the end of a hall", with_=["env-toydwarf-cliff-hall-gate", "env-toydwarf-brazier", "env-toydwarf-tile-paving"],
        fit={"W": 16, "depth": 16, "H": 48, "levels": 3, "plinth": {"W": 16, "depth": 16, "H": 8}, "overhang": "shoulders, arms and hammer reach beyond the plinth at x- and x+ (see boundsStuds), from z 20 upwards; the shield stays above the plinth edge",
             "scaleNote": "authored for scale 1; the older statue stood at 0.8 to 0.9 of 53.2"},
        col=[box("plinth", [16.0, 16.0, 8.0], [0, 0, 4.0]), hull("legs", [[x, y, z] for x, z in ((-7.2, 8), (7.2, 8), (-6.4, 22), (6.4, 22)) for y in (-6.4, 6.4)]), box("chest and arms", [23.0, 11.5, 13.0], [0, 0, 28.0]), box("head", [10.0, 10.5, 13.0], [0, -1.0, 41.0]),
             hull("hammer", [[x, y, z] for x, z in ((6.0, 8), (7.8, 8), (5.3, 33), (13.6, 33), (5.6, 39.6), (13.4, 38.6)) for y in (-8.6, -3.6)])],
        colnote="plinth, body, head and hammer are separate; the shield in front of the legs is not collidable, it stands on the plinth"),
    "brazier": dict(fn=build_brazier, seed=1233, cat="prop", sub="light", grid="free placement",
        summary="Toy dwarf brazier: iron fire bowl with a gold rim and claws on a square stone foot, faceted flames glowing.",
        tags=["brazier", "fire", "light", "iron", "gold", "glow"], ground="flat floor, paving, beside gates, stairs and statues", with_=["env-toydwarf-statue-guardian", "env-toydwarf-cliff-hall-gate", "env-toydwarf-pillar-base"],
        fit={}, col=[box("foot", [5.0, 5.0, 3.1], [0, 0, 1.55]), box("bowl", [4.0, 3.8, 2.5], [0, 0, 4.35])], colnote="foot and bowl; the flames are not collidable"),
    "lamp-post": dict(fn=build_lamp_post, seed=1234, cat="prop", sub="light", grid="free placement; as an inner parapet post on the 16-stud grid",
        summary="Toy dwarf lamp post: square stone post with gold rhombs and a large amber lantern on top.",
        tags=["lantern", "lamp", "light", "post", "granite", "glow"], ground="flat floor, paving, along paths and stairs, inner corner of two parapets", with_=["env-toydwarf-parapet-straight", "env-toydwarf-tile-paving", "env-toydwarf-stairs-carved"],
        fit={"footWidth": 4, "innerParapetCorner": {"cell": "env-toydwarf-cliff-corner-in", "at": [-6, -6, 16], "note": "the foot fills the gap of 2 studs that two parapets leave at an inner corner"}},
        col=[box("foot", [4.0, 4.0, 3.15], [0, 0, 1.575]), box("post", [2.8, 2.8, 4.35], [0, 0, 5.325])], colnote="foot and post; the lantern is not collidable"),
    "pillar-base": dict(fn=build_pillar_base, seed=1235, cat="structure", sub="pillar", grid="8-stud grid",
        summary="Toy dwarf hall pillar, base: stepped foot with a gold ring that carries the pillar shaft.",
        tags=["pillar", "base", "hall", "granite", "gold", "modular"], ground="hall floor", with_=["env-toydwarf-pillar-shaft", "env-toydwarf-pillar-capital", "env-toydwarf-brazier"],
        fit={"W": 12, "depth": 12, "H": 4, "stackFaces": ["z+"], "stack": "base, n shafts, capital: 8 n + 8 high (2: 24, 3: 32, 5: 48, 6: 56, 8: 72, 9: 80); do not scale"}, col=[box("base", [12.0, 12.0, 4.0], [0, 0, 2.0])], colnote="one box"),
    "pillar-shaft": dict(fn=build_pillar_shaft, seed=1236, cat="structure", sub="pillar", grid="8-stud grid",
        summary="Toy dwarf hall pillar, shaft: one drum with dressed stones and a gold rhomb panel on four sides; stack as many as needed.",
        tags=["pillar", "shaft", "hall", "granite", "gold", "modular"], ground="on a pillar base or on another shaft", with_=["env-toydwarf-pillar-base", "env-toydwarf-pillar-capital"],
        fit={"W": 8, "depth": 8, "H": 8, "stackFaces": ["z-", "z+"]}, col=[box("shaft", [8.4, 8.4, 8.0], [0, 0, 4.0])], colnote="one box; the cut corners are not modelled"),
    "pillar-capital": dict(fn=build_pillar_capital, seed=1237, cat="structure", sub="pillar", grid="8-stud grid",
        summary="Toy dwarf hall pillar, capital: flaring head with gold rings and corbels under a broad slab.",
        tags=["pillar", "capital", "hall", "granite", "gold", "modular"], ground="on the last pillar shaft, under a ceiling or beam", with_=["env-toydwarf-pillar-base", "env-toydwarf-pillar-shaft"],
        fit={"W": 12, "depth": 12, "H": 4, "stackFaces": ["z-"]}, col=[box("capital", [12.0, 12.0, 4.0], [0, 0, 2.0])], colnote="one box"),
    "parapet-straight": dict(fn=build_parapet, seed=1238, cat="structure", sub="parapet", grid="16-stud grid",
        summary="Toy dwarf parapet, straight: low closed breast wall with a coping in the rhythm of the viaduct, gold rhombs and a little snow; stands on the top edge of a cliff row.",
        tags=["parapet", "railing", "terrace", "granite", "modular"], ground="top edge of a cliff piece without a snow cap, or a terrace edge", with_=["env-toydwarf-parapet-corner", "env-toydwarf-cliff-wall-a", "env-toydwarf-lamp-post"],
        pivot="centre of the 16-stud cliff cell at the contact plane z = 0, not the centre of the wall: put it at the same x and y and with the same turn as the cliff cell below",
        fit={"W": 16, "H": 3, "parapetHeight": 3, "parapetFaces": ["x-", "x+"], "line": {"outerFaceY": -PARAPET_LINE, "innerFaceY": -4.7, "meets": "top edge of a cliff piece (y = -6)"}, "sitsOnLevelZ": 16,
             "snowCaps": "never on the same cell: cliff-cap-snow would bury the wall and its front lip would hang out below it; the parapet has its own snow. Beside a capped cell the side lip of the cap overlaps the end of the parapet by less than 1.1 studs"},
        col=[box("parapet", [16.0, 1.6, 3.0], [0, -5.35, 1.5])], colnote="one box"),
    "parapet-corner": dict(fn=build_parapet_corner, seed=1239, cat="structure", sub="parapet", grid="16-stud grid",
        summary="Toy dwarf parapet, outer corner: breast wall that turns by 90 degrees around a gold-banded corner post; stands on the outer cliff corner.",
        tags=["parapet", "railing", "corner", "terrace", "granite", "modular"], ground="top of the outer cliff corner without snow caps, same place and turn", with_=["env-toydwarf-parapet-straight", "env-toydwarf-cliff-corner-out"],
        pivot="centre of the 16-stud cliff cell at the contact plane z = 0, same place and turn as cliff-corner-out below",
        fit={"W": 16, "depth": 16, "parapetHeight": 3, "parapetFaces": ["x-", "y+"], "line": {"outerFaceY": -PARAPET_LINE, "outerFaceX": PARAPET_LINE, "innerFaceY": -4.7, "innerFaceX": 4.7, "meets": "top edges of cliff-corner-out"}, "sitsOnLevelZ": 16,
             "turn": "outer corner only: the next parapet is turned by +90 degrees and stands 16 studs behind; at the left end of a row turn the corner by -90 degrees. Inner corner: lamp-post, see its spec", "snowCaps": "none on the same cell"},
        col=[box("front", [14.8, 1.6, 3.0], [-0.6, -5.35, 1.5]), box("side", [1.6, 14.8, 3.0], [5.35, 0.6, 1.5]), box("post", [2.8, 2.8, 4.4], [5.35, -5.35, 2.2])], colnote="two walls and the corner post"),
    "face-relief": dict(fn=build_face_relief, seed=1240, cat="structure", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf face relief: cliff front over two levels with the carved head of a forefather in a deep recess, helmet with gold signs, long braided beard and one small glowing stone.",
        tags=["cliff", "face", "relief", "granite", "landmark", "rune", "modular"], ground="flat, in a two-level cliff row or as the end wall of a hall", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-brazier", "env-toydwarf-statue-guardian"],
        fit={"W": 32, "H": 32, "depth": 16, "levels": 2, "seamFaces": ["x-", "x+"], "recess": {"halfWidth": FACE_NICHE[0], "z": [FACE_NICHE[1], FACE_NICHE[2]], "backY": FACE_NICHE[3], "note": "the depth of the face is cut into the wall; nothing stands further out than y = -8"}},
        col=[box("cliff", [32.0, 14.6, 32.0], [0, 0.7, 16.0])], colnote="one box to y = -6.6 over the whole front, also over the recess, so nobody can stand in the face"),
    "rockwall-a": dict(fn=build_rockwall_a, seed=1241, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf rock wall A: long straight cliff module of plain rock without masonry, broad leaning slabs, a snowy ledge and broken blocks at the foot.",
        tags=["cliff", "wall", "rock", "granite", "snow", "modular"], ground="flat ground or on top of another cliff level; back against the mountain", with_=["env-toydwarf-rockwall-b", "env-toydwarf-cliff-wall-b", "env-toydwarf-rock-door-frame", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 32, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "x+"]}, col=[box("cliff", [32.0, 14.6, 16.0], [0, 0.7, 8.0])], colnote="one box to y = -6.6; rocks further out are not collidable"),
    "rockwall-b": dict(fn=build_rockwall_b, seed=1242, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf rock wall B: short straight cliff module of plain rock without masonry, a dark cleft under a hanging block with icicles.",
        tags=["cliff", "wall", "rock", "granite", "icicle", "modular"], ground="flat ground or on top of another cliff level; back against the mountain", with_=["env-toydwarf-rockwall-a", "env-toydwarf-cliff-wall-b", "env-toydwarf-rock-door-frame", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 16, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "x+"]}, col=[box("cliff", [16.0, 14.6, 16.0], [0, 0.7, 8.0])], colnote="one box to y = -6.6; rocks and icicles further out are not collidable"),
    "rock-door-frame": dict(fn=build_rock_door, seed=1243, cat="structure", sub="gate", grid="16-stud grid",
        summary="Toy dwarf door in the rock: narrow cliff module over two levels, rough stone posts and one huge rune lintel under living rock, two lanterns, open passage without a door leaf.",
        tags=["door", "portal", "rock", "granite", "rune", "lantern", "modular"], ground="flat, in a two-level row of rock walls or cliff walls", with_=["env-toydwarf-rockwall-a", "env-toydwarf-rockwall-b", "env-toydwarf-cliff-wall-c"],
        fit={"W": 16, "H": 32, "depth": 16, "levels": 2, "seamFaces": ["x-", "x+"], "occupiesLevels": "two cliff levels: a lintel inside one level would be only 2 studs high; put two stacked walls beside it",
             "opening": {**ROCK_DOOR, "shape": "box, through passage from y -8 to +8"}},
        col=[box("left post", [3.0, 15.0, 14.0], [-6.5, 0.5, 7.0]), box("right post", [3.0, 15.0, 14.0], [6.5, 0.5, 7.0]), box("upper rock", [16.0, 15.0, 18.0], [0, 0.5, 23.0])], colnote="the passage stays free over the whole depth; lanterns and rocks further out are not collidable"),
}
ASSETS = {f"env-toydwarf-{key}": cfg for key, cfg in ASSETS.items()}


# ------------------------------------------------------------------ output
def emit(kit, aid):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = tn.make_material()
    out = []
    for name, part in kit.meshes(aid):
        me = bpy.data.meshes.new(name)
        bm = bmesh.new()
        for pts, _ in part.faces:
            bm.faces.new([bm.verts.new(q) for q in pts])
        bm.to_mesh(me)
        bm.free()
        attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        flat = [v for _, cols in part.faces for c in cols for v in c]
        assert len(flat) == 4 * len(me.loops), name
        attr.data.foreach_set("color", flat)
        me.color_attributes.active_color = attr
        me.color_attributes.render_color_index = me.color_attributes.find("Col")
        if part.neon:
            m = mat.copy()
            m.name = NEON_MATERIAL
            me.materials.append(m)
        else:
            me.materials.append(mat)
        me.shade_flat()
        me.update()
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        out.append(o)
    return out


def ordered(points):
    uniq = {tuple(round(v, 4) + 0.0 for v in q) for q in points}
    return sorted((list(q) for q in uniq), key=lambda q: (q[2], q[0], q[1]))


def joining_faces(aid, kit, fit):
    """Collects the real mesh vertices on every joining face and refuses any difference to the shared profile."""
    faces = {}
    verts = [q for part in (kit.body, kit.trim, kit.neon) for pts, _ in part.faces for q in pts]
    for face in fit.get("seamFaces", []) + fit.get("endFaces", []) + fit.get("railFaces", []):
        half = (fit.get("L") or fit["W"]) / 2
        axis, value = "xy".index(face[0]), -half if face[1] == "-" else half
        if "railFaces" in fit:
            want = [(value, u, z) if axis == 0 else (u, value, z) for u, z in RAIL_END]
        elif "L" in fit:
            want = [(value, y, z) for y, z in VIADUCT_END]
        elif face == "y+":                                   # the outer corner turns to +x
            want = [(-y, BACK, z) for y, z in side_outline(1)[:-2]] + [(-half, BACK, LEVEL), (-half, BACK, 0)]
        elif face == "y-":                                   # the inner corner turns to the front, its second wall looks to -x
            want = [(y, -half, z) for y, z in side_outline(1)]
        else:
            want = [(value, y, z) for y, z in side_outline(fit["levels"])]
        got, want = ordered(q for q in verts if abs(q[axis] - value) < 1e-4), ordered(want)
        if got != want:
            raise SystemExit(f"{aid}: face {face} differs from the shared profile: extra {[q for q in got if q not in want]}, missing {[q for q in want if q not in got]}")
        faces[face] = got
    for face in fit.get("stackFaces", []) + fit.get("parapetFaces", []):
        axis, value = "xyz".index(face[0]), (fit["H"] if face[1] == "+" else 0.0) if face[0] == "z" else -8.0 if face[1] == "-" else 8.0
        want = [(x, y, value) for x, y in PILLAR_END] if axis == 2 else [(value, y, z) if axis == 0 else (-y, value, z) for y, z in PARAPET_END]
        got, want = ordered(q for q in verts if abs(q[axis] - value) < 1e-4), ordered(want)
        if got != want:
            raise SystemExit(f"{aid}: face {face} differs from the shared section: extra {[q for q in got if q not in want]}, missing {[q for q in want if q not in got]}")
        faces[face] = got
    if fit.get("cliffEdge"):                                 # flush edge towards the cliff top, recorded for the chain test
        edge = fit["cliffEdge"]
        edge["verticesStuds"] = ordered(q for q in verts if abs(q.x - edge["x"]) < 1e-4 and abs(q.z - edge["z"]) < 1e-4)
        if not edge["verticesStuds"] or max(q.x for q in verts) > edge["x"] + 1e-4:
            raise SystemExit(f"{aid}: no flush edge at x = {edge['x']}, z = {edge['z']}")
    return faces


def check_cap(aid, kit, fit):
    """Records section and lips of the snow cap and proves on the mesh that in a row the next cap and cliff hide each lip."""
    verts = [q for pts, _ in kit.body.faces for q in pts]
    fit["endSection"] = {"outlineStuds": [list(q) for q in CAP_SECTION], "wallFront": [SEAM[-1][0], 0]}
    for side, face in ((-1, "x-"), (1, "x+")):
        want = ordered((side * 8.0, y, z) for y, z in CAP_SECTION)
        got = ordered(q for q in verts if abs(q.x - side * 8) < 1e-4)
        if got != want:
            raise SystemExit(f"{aid}: end {face} differs from the shared section")
        fit["endSection"][face] = got
        fit.setdefault("sideLips", {})[face] = ordered(q for q in verts if q.x * side > 8 + 1e-4)
    slab = [pts for pts, _ in kit.body.faces if max(abs(q.x) for q in pts) < 8 + 1e-4]
    tree = BVHTree.FromPolygons([q for pts in slab for q in pts], [tuple(range(sum(map(len, slab[:i])), sum(map(len, slab[:i + 1])))) for i in range(len(slab))])
    for pts, _ in kit.body.faces:
        side = 1 if max(q.x for q in pts) > 8 + 1e-4 else -1 if min(q.x for q in pts) < -8 - 1e-4 else 0
        if not side:
            continue
        c = sum(pts, Vector()) / len(pts)
        for q in [*pts, c, *((a + b) / 2 for a, b in zip(pts, pts[1:] + pts[:1])), *((a + c) / 2 for a in pts)]:
            if q.x * side <= 8 or q.z < 0 and q.y > SEAM[-1][0]:
                continue                                     # inside the own cell or in the next cliff piece
            for dz in (0.0, 0.12):                           # crossed caps on a corner lie 0.12 higher than the next one
                n = Vector((q.x - side * 16, q.y, q.z + dz))
                if n.y > SEAM[-1][0] and n.z < 0.01:
                    continue
                up, down = tree.ray_cast(n, (0, 0, 1))[0], tree.ray_cast(n, (0, 0, -1))[0]
                if not up or not down:
                    raise SystemExit(f"{aid}: lip point {tuple(q)} shows inside a row (cap {dz} higher)")


def check_doors(aid, kit, doors):
    """Swings the real leaves against the real gate mesh in 2 degree steps and records what the test needs in the spec."""
    def tree(polys):
        verts, faces = [], []
        for pts in polys:
            faces.append(tuple(range(len(verts), len(verts) + len(pts))))
            verts += pts
        return BVHTree.FromPolygons(verts, faces)
    gate = [pts for part in (kit.body, kit.trim, kit.neon) for pts, _ in part.faces]
    still, leaves = tree(gate), {-1: kit.moving["door-l"], 1: kit.moving["door-r"]}
    for deg in range(0, DOOR["open"] + 1, 2):
        moved = {s: tree(swing(m, s, deg)) for s, m in leaves.items()}
        if any(q.overlap(still) for q in moved.values()) or moved[-1].overlap(moved[1]):
            hit = next((gate[j] for q in moved.values() for _, j in q.overlap(still)), "the other leaf")
            raise SystemExit(f"{aid}: doors at {deg} degrees touch {hit}")
    obstacles = gate_obstacles()
    reach = DOOR["pivot"] + 0.1
    boxes = [([c - d / 2 - 0.02 for c, d in zip(o["centerStuds"], o["sizeStuds"])], [c + d / 2 + 0.02 for c, d in zip(o["centerStuds"], o["sizeStuds"])]) for o in obstacles]
    for pts in gate:                                         # stone within reach of a leaf that no stand-in covers would make the test blind
        for q in pts:
            if PORTAL_BACK - 0.7 < q.y < PORTAL_BACK + reach and 0.05 < q.z < GATE_H and abs(q.x) < 9.5 and not any(all(a <= v <= b for a, v, b in zip(lo, q, hi)) for lo, hi in boxes):
                raise SystemExit(f"{aid}: vertex {tuple(q)} near the doors is missing in gate_obstacles()")
    for leaf, s in zip(doors["leaves"], (-1, 1)):
        x0, d = -GATE_R + DOOR["edge"], [q.y for pts, _ in leaves[s].faces for q in pts]
        leaf["outlineStuds"] = [[round(-s * x, 4), round(z, 4)] for x, z in door_outline(x0, -DOOR["edge"], DOOR["edge"])]
        leaf["yRangeStuds"] = [round(min(d), 3), round(max(d), 3)]
    doors.update(gapToArchStuds=DOOR["edge"], gapToFloorStuds=DOOR["bottom"], clearWidthOpenStuds=14, meshSwingChecked=f"0 to {DOOR['open']} degrees in steps of 2", obstacles=obstacles)


def check_opening(aid, kit, opening):
    """No vertex, edge midpoint or face centre may lie inside the promised clear opening."""
    half, zs = opening["width"] / 2 - 0.02, opening.get("springingZ")
    for part in (kit.body, kit.trim, kit.neon):
        for pts, _ in part.faces:
            for q in [*pts, *((a + b) / 2 for a, b in zip(pts, pts[1:] + pts[:1])), sum(pts, Vector()) / len(pts)]:
                blocked = math.hypot(q.x, max(0.0, q.z - zs)) < half if zs else abs(q.x) < half and q.z < opening["height"] - 0.02
                if 1e-3 < q.z and abs(q.y) < 7.99 and blocked:
                    raise SystemExit(f"{aid}: geometry at {tuple(q)} inside the clear opening")


BUNDLE_ID = "125069674205374"


BUNDLE2_NAME, BUNDLE2_ID = "eldoria-kit-toydwarf2-1", "80912143831897"
# Bundle 2 has no generated manifest in the repo (assets/catalog/roblox-kit-bundle-ids.md), so its modules are listed here.
BUNDLE2_MODULES = frozenset(f"env-toydwarf-{n}" for n in ("statue-guardian", "pillar-base", "pillar-shaft", "pillar-capital", "rockwall-a", "rockwall-b", "rock-door-frame"))


BUNDLE3_NAME, BUNDLE3_ID = "eldoria-kit-toydwarf3-1", "93305345857058"


def uploaded_ids(manifest="vr_kit_manifest_toydwarf.luau"):
    """Module ids of an uploaded bundle (default: the first), read from its generated manifest (no second list)."""
    text = (REPO / "tools" / "studio" / manifest).read_text(encoding="utf-8")
    return set(re.findall(r'module = "([^"]+)"', text))


def kind_of(aid):
    if aid in BUNDLE2_MODULES:
        return "bundle2"
    if aid in uploaded_ids("vr_kit_manifest_toydwarf3.luau"):
        return "bundle3"
    return "bundle1" if aid in uploaded_ids() else "none"


STATUS = {   # (spec studioStatus, spec approval, sidecar notes ending)
    "bundle1": ("uploaded in bundle, not placed; vertex-colour use in Studio unverified", "uploaded in bundle, not placed - not checked in Roblox Studio",
                f"Uploaded in bundle {BUNDLE_ID} (2026-12-28, approved), not placed, not verified in Studio."),
    "bundle2": ("uploaded in bundle 2, placed in a local test place only; vertex-colour use in Studio unverified", "uploaded in bundle 2, placed by hand in a local test place only - collision only spot-checked",
                f"Uploaded 2026-12-28 in bundle {BUNDLE2_NAME} (asset {BUNDLE2_ID}); placed by hand in a local test place only, not in Vier Reiche, collision only spot-checked."),
    "bundle3": ("uploaded in bundle 3, loaded in a local scratch place only; no systematic colour check in Studio", "uploaded in bundle 3, loaded in a local scratch place only - no collision in Roblox, not walk-tested",
                f"Uploaded 2026-12-29 in bundle {BUNDLE3_NAME} (asset {BUNDLE3_ID}); loaded and looked at in a local scratch place only, not in Vier Reiche, no collision in Roblox, not walk-tested."),
    "none": ("not uploaded; vertex-colour use in Studio unverified", "preview candidate - not imported, not uploaded, not checked in Roblox Studio", "Not uploaded, not imported, not verified in Studio."),
}


def spec_for(aid, cfg, kit, objs, faces):
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    modules = []
    for o, (name, part) in zip(objs, kit.meshes(aid)):
        a, b = tn.bounds(o)
        lo, hi = Vector(map(min, lo, a)), Vector(map(max, hi, b))
        n = part.tris()
        if n > MESH_CAP:
            raise SystemExit(f"{name}: {n} triangles exceed {MESH_CAP}")
        modules.append({"name": name, "role": "neon" if part.neon else "door leaf" if name.split("_")[-1] in kit.moving else "visual", "triangles": n, "cell_origin_m": [0, 0, 0], "cell_modules": [1, 1, 1],
                        "materials": [NEON_MATERIAL if part.neon else tn.MATERIAL], "note": "glowing parts; set the Neon material and add the lights below in Studio" if part.neon else "closed position, origin of the asset; set the Studio pivot to fit.doors pivotStuds" if name.split("_")[-1] in kit.moving else "same origin as the other meshes of the asset",
                        "extentStuds": [round(b[i] - a[i], 3) for i in range(3)]})
    dims = [round(hi[i] - lo[i], 3) for i in range(3)]
    if max(dims) >= 64:
        raise SystemExit(f"{aid}: extent {dims} is not below 64 studs")
    if lo.z < -1e-4 and "contactZ" not in cfg["fit"]:
        raise SystemExit(f"{aid}: reaches below the ground ({lo.z})")
    fit = dict(cfg["fit"], grid=cfg["grid"])
    if faces:
        fit["joiningFaceVertices"] = faces
    licence = "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed"
    return {
        "id": aid, "category": "environment", "subcategory": cfg["sub"], "realm": "dwarf", "description": cfg["summary"],
        "maxTriangles": MESH_CAP * len(modules), "maxTrianglesPerMesh": MESH_CAP, "budgetBasis": "at most 3000 triangles per mesh (task brief); larger assets are split into meshes with one common origin",
        "dimensions": dims, "boundsStuds": {"min": [round(v, 3) for v in lo], "max": [round(v, 3) for v in hi]},
        "units": "studs (1 Blender unit = 1 stud; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer reads 1 file unit as 1 stud.",
        "scale": {"authoredIn": "studs", "scaledByOnSave": 1.0},
        "pivot": cfg["pivot"] if "pivot" in cfg else "x = 0, y = 0 at the contact plane z = 0; the front lip hangs below it" if "contactZ" in cfg["fit"] else "bottom centre of the footprint (x = 0, y = 0, z = 0)",
        "front": "-Y in Blender (+Z in glTF); static geometry, anchored", "streaming": "extent < 64 studs (checked at generation)",
        "fit": fit, "modules": modules, "collision": {"export": None, "proxies": cfg["col"], "note": cfg["colnote"] + "; proxies are to be built in Studio, no collision GLB is exported"},
        "lights": kit.lights, "materials": sorted({m for q in modules for m in q["materials"]}),
        "textures": {"convention": "none: white material, colour as the vertex attribute Col (sRGB, written as COLOR_0)",
                     "vertexColour": "Col (corner domain): palette colour x baked light from the face normal x stone tint, plus a baked warm tint next to lanterns and fires",
                     "alpha": "none", "provenance": "procedural: tools/gen/toy_dwarf_landscape.py from fixed seeds; the private design pictures were looked at only, nothing traced, copied or embedded",
                     "license": licence, "studioStatus": STATUS[kind_of(aid)][0]},
        "source": f"assets/source/{aid}.blend", "generator": "tools/gen/toy_dwarf_landscape.py", "provenance": "procedural (generated from code; no third-party meshes or textures)", "license": licence,
        "reuseDecision": "geometry helpers and the vertex-colour technique of tools/gen/toy_common.py are imported; no external asset or dependency",
        "approval": STATUS[kind_of(aid)][1],
        "notes": "For the owner's design review.",
    }


def sidecar_for(aid, cfg):
    return {
        "id": aid, "summary": cfg["summary"], "category": cfg["cat"], "realms": ["dwarf"], "tags": ["toy", "dwarf", *cfg["tags"]], "ids": [],
        "placement": {"ground": cfg["ground"], "maxSlopeDeg": 15 if cfg["grid"] == "free placement" else 0, "clearanceStuds": 0, "goesWith": cfg["with_"]},
        "notes": "Own work (procedural, tools/gen/toy_dwarf_landscape.py; look, fit and collision in the spec, rules in docs/TOY-DWARF-LANDSCAPE-KIT.md). Renders (front, side, rear, three-quarter, coloured with the vertex colours) reviewed by the implementing agent on 2026-12-28; owner review pending. " + STATUS[kind_of(aid)][2],
    }


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(ASSETS))
        return
    for aid in argv[argv.index("--only") + 1].split(",") if "--only" in argv else ASSETS:
        cfg = ASSETS[aid]
        kit = cfg["fn"](random.Random(cfg["seed"]))
        faces = joining_faces(aid, kit, cfg["fit"])
        if "opening" in cfg["fit"]:
            check_opening(aid, kit, cfg["fit"]["opening"])
            cfg["fit"]["opening"]["meshChecked"] = True
        if "sitsOnZ" in cfg["fit"]:
            check_cap(aid, kit, cfg["fit"])
        if "doors" in cfg["fit"]:
            check_doors(aid, kit, cfg["fit"]["doors"])
        objs = emit(kit, aid)
        spec = spec_for(aid, cfg, kit, objs, faces)
        if "--json-only" not in argv:
            bpy.ops.wm.save_as_mainfile(filepath=str(REPO / "assets" / "source" / f"{aid}.blend"))
        tn.write_json(REPO / "assets" / "specs" / f"{aid}.json", spec)
        tn.write_json(REPO / "assets" / "catalog" / "models" / f"{aid}.json", sidecar_for(aid, cfg))
        print(aid, [m["triangles"] for m in spec["modules"]], spec["boundsStuds"])


if __name__ == "__main__":
    main()
