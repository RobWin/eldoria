"""Toy dwarf landscape kit (env-toydwarf-*): modular mountain-fortress landscape for the Dwarf realm, blocky low-poly.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_dwarf_landscape.py -- [--only id,id] [--list]
  node tools/scrub-blend-paths.mjs assets/source/env-toydwarf-*.blend
  node tools/assets.mjs prepare <id>
  mise exec -- blender ... --python tools/gen/toy_dwarf_landscape_render.py      (coloured previews, not committed)

Writes assets/source/<id>.blend, assets/specs/<id>.json and assets/catalog/models/<id>.json per asset.
Units: 1 = 1 stud, z up, front = -Y, pivot = bottom centre of the footprint. Fixed seeds, no clock.

Fit rules (asserted here, checked again from the specs in tests/toy-dwarf-landscape.test.mjs):
- cliff pieces: level height 16, back flat at y = +8. Their joining side faces hold exactly the vertices of SEAM, so any
  two pieces chain; stones and rocks stop EDGE studs short of a joining face, which reads as one more masonry joint.
- viaduct pieces: both ends hold exactly the vertices of VIADUCT_END.

Reuse: Part, hull_part, obox, ring and the vertex-colour technique come from toy_nature.py, which is imported unchanged. It
runs main() on import, hence the --list argv around the import. The private concept sheets were looked at only.
"""
from __future__ import annotations

import contextlib
import io
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
_argv = sys.argv
try:
    sys.argv = [_argv[0], "--", "--list"]
    with contextlib.redirect_stdout(io.StringIO()):
        import toy_nature as tn
finally:
    sys.argv = _argv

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

    def meshes(self, aid):
        return [(n, m) for n, m in ((aid, self.body), (aid + "_Trim", self.trim), (aid + "_Neon", self.neon)) if m.faces]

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
    """Chunky block of living rock: widest at mid height, broad tilted top."""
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
    """Thick snow lump with a drooping, overhanging rim."""
    pts, ph = [], rng.uniform(0, 1)
    for zz, s in ((-droop, 1.0), (h * 0.45, 1.05), (h, top)):
        for i in range(n):
            a = ph + 2 * math.pi * i / n
            f = s * rng.uniform(0.92, 1.08)
            dz = rng.uniform(-0.3, 0.3) * droop if zz < 0 else rng.uniform(-0.08, 0.08) * h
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


def rune(p, x, z, h, y, index, cols):
    for a, b in GLYPHS[index % len(GLYPHS)]:
        stroke(p, (x + (a[0] - 0.25) * h, z + a[1] * h), (x + (b[0] - 0.25) * h, z + b[1] * h), y, h * 0.13, cols)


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


def build_cliff_wall(rng):
    """Left and right dressed masonry, in the middle the living rock breaks through all courses."""
    k = Kit()
    p = k.body
    w, h = 16.0, LEVEL
    k.glow(-10.6, -7.1, 9.6, 5.5)
    hint = Vector((0, 2.0, h / 2))
    for a, b in rows(1):
        p.poly([(-w, *a), (w, *a), (w, *b), (-w, *b)], SHELL[0], hint)
    for x in (-w, w):
        p.poly([(x, y, z) for y, z in side_outline(1)], SHELL[0], hint)
    y0, y1 = SEAM[0][0], SEAM[-1][0]
    p.poly([(-w, BACK, 0), (w, BACK, 0), (w, BACK, h), (-w, BACK, h)], ROCKS[1][0], hint)
    p.poly([(-w, y0, 0), (w, y0, 0), (w, BACK, 0), (-w, BACK, 0)], SHELL[2], hint)
    p.poly([(-w, y1, h), (w, y1, h), (w, BACK, h), (-w, BACK, h)], ROCKS[1][1], hint)
    p.buried = lambda q: q.y > -5.4 and q.z < h - 0.01
    lim = (-w + EDGE, w - EDGE, -BACK, 2.0, h - TUCK)

    def in_rock(a, b, z0, _):                                # stepped border between masonry and rock
        return -4.6 + 2.4 * math.sin(z0 * 0.9) < (a + b) / 2 < 9.4 + 1.6 * math.sin(z0 * 1.3 + 1)
    ashlar(p, -w + EDGE, w - EDGE, [0, 2.25], -5.2, -6.95, rng, 3.2, 5.0, lambda a, b, z0, z1: -3.5 < (a + b) / 2 < 8.6)
    ashlar(p, -w + EDGE, w - EDGE, COURSES, -5.2, -6.35, rng, 2.0, 3.6, in_rock, 0.32)
    frieze(p, -w + EDGE, -4.2, 11.95, 14.35, -6.75, rng)
    frieze(p, 10.2, w - EDGE, 11.95, 14.35, -6.75, rng, 5.0)
    ashlar(p, -w + EDGE, w - EDGE, [14.4, h], -5.2, -6.7, rng, 2.4, 4.2, lambda a, b, z0, z1: -2.6 < (a + b) / 2 < 8.0)
    # rock: big upper blocks first, then the lower rows in front
    for q in ((-1.3, -5.2, 8.6, 16.6, 3.3, 2.3), (3.6, -5.3, 9.4, 17.0, 3.5, 2.4), (7.5, -5.2, 7.4, 13.9, 3.0, 2.3), (-3.5, -5.8, 4.2, 10.3, 2.8, 2.1), (1.2, -6.0, 4.4, 12.0, 2.9, 2.0),
              (5.5, -6.1, 3.4, 9.6, 2.7, 1.9), (9.0, -5.8, 2.4, 8.0, 2.5, 2.0), (-5.1, -6.6, 0, 4.7, 2.3, 1.4), (-1.5, -6.7, 0, 6.3, 2.6, 1.3), (2.8, -6.8, 0, 5.2, 2.5, 1.3),
              (6.7, -6.8, 0, 4.2, 2.3, 1.3), (10.2, -6.8, 0, 3.4, 2.0, 1.2), (-7.0, -7.4, 0, 1.9, 1.2, 0.7), (0.6, -7.5, 0, 2.5, 1.3, 0.6), (4.8, -7.5, 0, 1.9, 1.1, 0.6), (8.6, -7.5, 0, 1.7, 1.1, 0.6)):
        boulder(p, *q, rng, lim)
    for x, y, z, rx, ry, sh in ((7.6, -6.1, 13.7, 2.3, 1.5, 0.9), (-4.0, -6.4, 10.1, 2.0, 1.3, 0.8), (5.7, -6.7, 9.4, 1.9, 1.2, 0.8), (9.4, -6.4, 7.8, 1.7, 1.3, 0.8),
                                (-1.6, -7.0, 6.2, 1.7, 0.9, 0.6), (10.4, -7.0, 3.3, 1.3, 0.9, 0.55), (-5.4, -6.9, 4.6, 1.5, 0.95, 0.55), (-9.0, -6.9, 14.4, 2.3, 0.65, 0.55), (13.4, -6.9, 14.4, 1.5, 0.6, 0.5)):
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
    side = side_outline(1)
    p.poly([(-8, y, z) for y, z in side], SHELL[0], hint)
    p.poly([(-y, 8, z) for y, z in side[:-2]] + [(-8, 8, h), (-8, 8, 0)], SHELL[0], hint)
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
        for q in rock:
            boulder(p, *q, rng, lim)
        for x, y, _, z1, rx, ry in rock[:4]:
            snow(p, x, y - 0.15, z1 - 0.15, rx * 0.72, ry * 0.7, 0.65, rng, lim, 0.4, 7)
        snow(p, (x0 + x1) / 2, -6.9, 14.4, 1.7, 0.6, 0.5, rng, lim, 0.4, 7)
    k.place(Matrix.Identity(4))
    cbox(p, 6.0, 8.0, -8.0, -6.0, 7.7, 8.15, GOLD, 0.1)      # corner lantern, visible from both faces
    lantern(k, 7.25, -7.25, 8.15, 1.0)
    return k


def build_cap(rng):
    """Snow slab for one 16 stud cell: lies on the flat top (z = 0), the front lip hangs over the edge of the wall."""
    k = Kit()
    p = k.body
    hint = Vector((0, 1, 0.4))
    end = [(-6.75, -0.55), (-7.25, 0.35), (-6.5, 1.2), (-3.2, 1.75), (1.5, 1.55), (5.4, 1.8), (BACK, 1.3)]   # section (y, z) at both joining ends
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
        snow(p, x, y, 1.6, rx, ry, h, rng, lim, 0.5, 8, 0.62)
    for x, y, r, h in ((0.3, -4.6, 1.15, 2.5), (1.5, -4.0, 0.8, 2.0), (-6.4, 2.0, 1.0, 2.4)):                 # rock tips through the snow
        crag(p, x, y, 0.3, h, r, r * 0.85, rng, lim, n=6)
    for x, h in ((-5.9, 1.3), (-4.9, 0.9), (-1.4, 1.5), (-0.5, 0.9), (2.7, 1.2), (5.0, 1.6), (5.8, 1.0)):     # icicles
        p.solid(tn.ring(x, -7.0, 0.1, 0.3, 0.3, 5), Vector((x, -7.02, -0.35 - h)), ("#CFE6FF", "#E6F3FF", "#9CC0EA"), apex=True, caps=False)
    return k


# ------------------------------------------------------------------ gate
ARCH_N = 9
GATE_Z, GATE_H = 11.0, 18.0
GATE_R = (GATE_H - GATE_Z) / math.cos(math.pi / ARCH_N / 2)     # the flat keystone facet lies exactly at GATE_H


def arc(r, i):
    a = math.pi - math.pi * i / ARCH_N
    return (math.cos(a) * r, GATE_Z + math.sin(a) * r)


def build_gate(rng):
    """Two levels high fortress front: portal arch, open double doors, pillars with banners, rune lintel, lit gallery."""
    k = Kit()
    p, t = k.body, k.trim
    h, hint = 32.0, Vector((0, 2, 16))
    for s in (-1, 1):
        k.glow(s * 12.1, -7.8, 5.8, 9.0, 1.15)
        k.glow(s * 8.2, 0.45, 9.6, 10.0, 1.2)
        k.glow(s * 6.2, -7.8, 22.9, 3.4, 0.6, light=False)
    for x in (-6, 0, 6):
        k.glow(x, -7.2, 27.2, 3.6, 0.8)
    # --- body: side bays, wall above the portal, back, passage
    for a, b in rows(2):
        for s in (-1, 1):
            (p if a[1] < 16 else t).poly([(s * 16, *a), (s * 10, *a), (s * 10, *b), (s * 16, *b)], SHELL[0], hint)
    for x in (-16, 16):
        p.poly([(x, y, z) for y, z in side_outline(2)], SHELL[0], hint)
    t.poly([(-10, -6, 18.2), (10, -6, 18.2), (10, -6, h), (-10, -6, h)], SHELL[0], hint)
    p.poly([(-16, SEAM[-1][0], h), (16, SEAM[-1][0], h), (16, BACK, h), (-16, BACK, h)], ROCKS[1][1], hint)
    pw, pz, py = 9.6, 19.4, -3.4                             # passage half width, ceiling, back of the portal
    ys = [py, -0.6, 2.2, 5.0, BACK]
    for s in (-1, 1):
        p.poly([(s * 16, BACK, 0), (s * pw, BACK, 0), (s * pw, BACK, h), (s * 16, BACK, h)], ROCKS[1][0], hint)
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
    p.poly([(-pw, BACK, pz), (pw, BACK, pz), (pw, BACK, h), (-pw, BACK, h)], ROCKS[1][0], hint)
    for y0, y1 in zip(ys, ys[1:]):
        p.poly([(-pw, y0, pz), (pw, y0, pz), (pw, y1, pz), (-pw, y1, pz)], rng.choice(STONES)[0], Vector((0, 2, 25)), tint=rng.uniform(0.8, 0.95))
    for y in (0.4, 6.4):                                     # ribs of the passage
        for s in (-1, 1):
            cbox(p, *sorted((s * 8.75, s * pw)), y - 0.7, y + 0.7, 0, 15.6, STONES[2], 0.1, 0.85, bottom=False)
            q = [(s * 8.75, 15.5), (s * pw, 15.5), (s * pw, pz), (s * 5.6, pz)]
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
    # --- doors: leaves hinged behind the portal, swung in and slightly outwards, so the 14 studs stay clear
    for s in (-1, 1):
        # local x runs from the hinge into the passage; mirroring y for the right leaf turns its decorated side inwards
        base = turn(90 - 14 * s, s * 7.35, py + 0.1)
        k.place(base)
        for j in range(5):
            x0, x1 = j * 1.36 + 0.05, (j + 1) * 1.36
            zt = [11.2 + 5.6 * math.sin(min(1, x / 6.8) * math.pi / 2) for x in (x0, x1)]
            pts = [(x0, 0.15), (x1, 0.15), (x1, zt[1]), (x0, zt[0])]
            plate(p, pts, 0.25, -0.25, WOOD[j % 3], 0.0, rng.uniform(0.95, 1.1))
            p.poly([(x, 0.25, z) for x, z in pts], WOOD[j % 3][0], Vector((x0, 0, 5)))
        for zb in (2.2, 6.6, 11.0):
            cbox(p, 0.0, 6.8, -0.38, 0.38, zb, zb + 0.75, GOLD if zb == 6.6 else IRON, 0.05)
        k.place(base if s < 0 else base @ Matrix.Translation((6.8, 0, 0)) @ Matrix.Rotation(math.pi, 4, "Z"))
        diamond(p, 3.4, 7.0, 1.6, -0.36)
        k.place(Matrix.Identity(4))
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
    for s in (-1, 1):                                        # passage lanterns
        cbox(p, *sorted((s * 7.9, s * 8.8)), 0.0, 0.9, 8.2, 8.6, GOLD, 0.08)
        lantern(k, s * 8.2, 0.45, 8.6, 0.75)
    return k


# ------------------------------------------------------------------ viaduct
SPAN_N, SPAN_SPRING, SPAN_A = 11, 2.6, 13.0
SPAN_CROWN = SPAN_SPRING + 10.0 / math.cos(math.pi / SPAN_N / 2)   # the flat keystone facet lies at z = 12.6


def span_arc(i, grow=0.0):
    a = math.pi - math.pi * i / SPAN_N
    return (math.cos(a) * (SPAN_A + grow), SPAN_SPRING + math.sin(a) * (SPAN_CROWN - SPAN_SPRING + grow))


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
        p.poly([(x, y, z) for y, z in VIADUCT_END], SHELL[0], Vector((0, 0, 8)))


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


GATE_COL = [box("left bay", [9.0, 15.0, 18.0], [-11.5, 0.5, 9.0]), box("right bay", [9.0, 15.0, 18.0], [11.5, 0.5, 9.0]),
            box("upper storey", [32.0, 15.0, 14.0], [0, 0.5, 25.0])] + haunches([(7.0, 11.0), (6.3, 14.4), (4.4, 16.8), (1.5, 18.0)], -7.0, -3.4)
PARAPETS = lambda length: [box("parapet front", [length, 1.3, 3.0], [0, -7.4, 17.5]), box("parapet rear", [length, 1.3, 3.0], [0, 7.4, 17.5])]
SPAN_COL = [box("deck", [32.0, 15.4, 3.3], [0, 0, 14.35]), *PARAPETS(32.0), box("left foot", [3.0, 15.0, 12.7], [-14.5, 0, 6.35]), box("right foot", [3.0, 15.0, 12.7], [14.5, 0, 6.35])] \
    + haunches([(13.0, 2.6), (12.0, 7.0), (8.7, 10.5), (2.6, 12.7)], -7.4, 7.4)
CLIFF_WITH = ["env-toydwarf-cliff-corner-out", "env-toydwarf-cliff-cap-snow", "env-toydwarf-cliff-hall-gate", "env-toydwarf-stairs-carved"]

ASSETS = {
    "cliff-wall-a": dict(fn=build_cliff_wall, seed=1201, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf cliff wall A: straight 32 x 16 stud cliff module, dressed granite masonry with a gold rune band broken by rough living rock, snow on the ledges and one amber wall lantern.",
        tags=["cliff", "wall", "granite", "masonry", "modular", "lantern"], ground="flat ground or on top of another cliff level; back against the mountain", with_=CLIFF_WITH,
        fit={"W": 32, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "x+"]}, col=[box("cliff", [32.0, 14.6, 16.0], [0, 0.7, 8.0])],
        colnote="one box to y = -6.6; rocks and stones that stand further out are not collidable"),
    "cliff-corner-out": dict(fn=build_cliff_corner, seed=1202, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy dwarf outer cliff corner: 16 x 16 stud module with big quoins, a wrapped gold rune band, rough rock and a corner lantern; joins a wall on its left and a wall turned by 90 degrees behind it.",
        tags=["cliff", "corner", "granite", "masonry", "modular", "lantern"], ground="flat ground or on top of another cliff level", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-cap-snow"],
        fit={"W": 16, "H": 16, "depth": 16, "levels": 1, "seamFaces": ["x-", "y+"], "exposedFaces": ["-Y", "+X"]}, col=[box("corner", [14.6, 14.6, 16.0], [-0.7, 0.7, 8.0])],
        colnote="one box to 6.6 studs on both exposed faces; rocks further out are not collidable"),
    "cliff-cap-snow": dict(fn=build_cap, seed=1203, cat="terrain", sub="cliff", grid="16-stud grid",
        summary="Toy snow cap for one 16 stud cliff cell: thick faceted snow with an overhanging lip, icicles and granite tips.",
        tags=["snow", "cap", "cliff", "winter", "modular", "icicle"], ground="flat top of a cliff module; two caps per 32 studs, on an outer corner two crossed caps", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-cliff-corner-out"],
        fit={"W": 16, "depth": 16, "contactZ": 0, "sitsOnZ": 16}, col=[box("snow", [16.0, 14.4, 1.6], [0, 0.8, 0.8])], colnote="walkable box; the front lip and the icicles are not collidable"),
    "cliff-hall-gate": dict(fn=build_gate, seed=1204, cat="structure", sub="gate", grid="16-stud grid",
        summary="Toy dwarf hall gate: 32 x 32 stud fortress front with a 14 x 18 stud portal arch, open double doors, pillars with navy hammer banners and braziers, a glowing rune lintel, a shield and a lit gallery.",
        tags=["gate", "portal", "fortress", "hall", "landmark", "banner", "rune", "modular"], ground="flat, in a two-level cliff row", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-tile-paving", "env-toydwarf-stairs-carved"],
        fit={"W": 32, "H": 32, "depth": 16, "levels": 2, "seamFaces": ["x-", "x+"], "opening": {"width": 14, "height": 18, "springingZ": 11, "shape": "round arch, through passage from y -8 to +8"}}, col=GATE_COL,
        colnote="the passage between the bays stays free over the whole depth; arch wedges follow the vault; doors, banners, braziers and lanterns are not collidable"),
    "viaduct-span": dict(fn=build_span, seed=1205, cat="structure", sub="bridge", grid="16-stud grid",
        summary="Toy dwarf viaduct span: 32 stud stone arch with a 16 stud wide paved deck at z 16, stone parapets, gold string course and lantern posts.",
        tags=["bridge", "viaduct", "arch", "stone", "modular", "lantern"], ground="gorge floor or river bed; the deck is level with one cliff level", with_=["env-toydwarf-viaduct-pier", "env-toydwarf-cliff-wall-a"],
        fit={"L": 32, "deckWidth": 16, "deckTopZ": 16, "parapetHeight": 3, "archClear": {"width": 26, "height": 12.6}, "endFaces": ["x-", "x+"]}, col=SPAN_COL,
        colnote="deck, parapets and feet are boxes, arch wedges keep the way under the arch free; lanterns are not collidable"),
    "viaduct-pier": dict(fn=build_pier, seed=1206, cat="structure", sub="bridge", grid="16-stud grid",
        summary="Toy dwarf viaduct pier: 16 stud long solid pier with the same deck and parapets as the span, a buttress with a navy hammer banner on both sides and four lanterns.",
        tags=["bridge", "viaduct", "pier", "stone", "modular", "banner", "lantern"], ground="gorge floor or river bed, between two spans or at a cliff edge", with_=["env-toydwarf-viaduct-span"],
        fit={"L": 16, "deckWidth": 16, "deckTopZ": 16, "parapetHeight": 3, "endFaces": ["x-", "x+"]},
        col=[box("pier", [16.0, 15.2, 16.0], [0, 0, 8.0]), *PARAPETS(16.0), box("buttress front", [9.8, 3.0, 19.5], [0, -8.1, 9.75]), box("buttress rear", [9.8, 3.0, 19.5], [0, 8.1, 9.75])],
        colnote="lanterns, banners and foot rocks are not collidable"),
    "stairs-carved": dict(fn=build_stairs, seed=1207, cat="structure", sub="stairs", grid="16-stud grid",
        summary="Toy dwarf carved stairs: 16 studs wide, 16 steps rising 16 studs over 32, stepped cheek walls with gold rhombs, four lantern posts and a little snow.",
        tags=["stairs", "steps", "granite", "modular", "lantern"], ground="flat; the top end is flush with one cliff level", with_=["env-toydwarf-cliff-wall-a", "env-toydwarf-tile-paving"],
        fit={"W": 16, "rise": 16, "run": 32, "steps": 16, "slopeDeg": 26.565, "clearWidth": 12.8, "topEdge": "y = +16, z = 16"},
        col=[ramp("ramp", -6.4, 6.4, 0.0), ramp("left cheek", -8.0, -6.4, 3.0), ramp("right cheek", 6.4, 8.0, 3.0)],
        colnote="one wedge along the flight instead of stacked boxes, so walking up is smooth; cheek walls are raised wedges; lanterns are not collidable"),
    "rail-straight": dict(fn=build_rail, seed=1208, cat="structure", sub="rail", grid="16-stud grid along y",
        summary="Toy dwarf mine track, straight: 16 studs long, gauge 4, iron rails on wooden sleepers and granite ballast.",
        tags=["rail", "track", "mine", "wood", "iron", "modular"], ground="flat floor or paving", with_=["env-toydwarf-ore-cart", "env-toydwarf-tile-paving"],
        fit={"L": 16, "gauge": GAUGE, "railTopZ": RAIL_TOP, "axis": "y"}, col=[box("bed", [7.0, 16.0, 0.4], [0, 0, 0.2])], colnote="low bed only, so players do not trip over rails and sleepers"),
    "ore-cart": dict(fn=build_cart, seed=1209, cat="prop", sub="prop", grid="on the rail, travel along y",
        summary="Toy dwarf ore cart: flared plank tub with iron straps and gold corners, loaded with granite ore, gold nuggets and blue crystals; gauge 4.",
        tags=["cart", "ore", "mine", "wood", "crystal", "rail"], ground="rail top, or flat ground", with_=["env-toydwarf-rail-straight", "env-toydwarf-ore-crystal-blue"],
        fit={"gauge": GAUGE, "wheelContactZ": 0, "standsOnRailZ": RAIL_TOP, "axis": "y"}, col=[box("cart", [5.4, 7.4, 5.3], [0, 0, 2.65])], colnote="one box to the tub rim; the load is not collidable"),
    "ore-crystal-blue": dict(fn=build_crystal, seed=1210, cat="rock", sub="crystal", grid="free placement",
        summary="Toy blue ore crystal: cluster of fifteen leaning six-sided crystals on granite, the small ones glowing.",
        tags=["crystal", "ore", "blue", "mine", "glow"], ground="rock, cave floor, snow", with_=["env-toydwarf-ore-cart", "env-toydwarf-snow-mound"],
        fit={}, col=[hull("crystal", [[-4.4, -1.8, 0], [4.4, -1.8, 0], [2.5, 3.4, 0], [-2.5, 3.4, 0], [0.3, -2.6, 0], [-3.4, 0.4, 7.2], [3.5, 0.6, 7.6], [0.3, 0.4, 9.4]])], colnote="one hull around the cluster"),
    "tile-paving": dict(fn=build_tile, seed=1211, cat="terrain", sub="ground", grid="8-stud grid, rotate in 90 degree steps",
        summary="Toy dwarf paving tile: 8 x 8 studs, 0.5 thick, chamfered lavender-grey granite slabs in straight courses, continues on the 8 stud grid.",
        tags=["ground", "tile", "paving", "granite", "modular"], ground="flat; tile on the 8-stud grid", with_=["env-toydwarf-cliff-hall-gate", "env-toy-ground-grass", "env-toy-ground-dirt-path"],
        fit={"W": 8, "depth": 8, "thickness": 0.5}, col=[box("tile", [8.0, 8.0, 0.5], [0, 0, 0.25])], colnote="walkable box"),
    "snow-mound": dict(fn=build_mound, seed=1212, cat="terrain", sub="snow", grid="free placement",
        summary="Toy snow mound: heap of faceted snow lumps with two granite tips, about 10 x 6 x 3 studs.",
        tags=["snow", "mound", "winter", "scatter"], ground="snow, rock, along walls and paths", with_=["env-toydwarf-cliff-wall-a", "env-toy-spruce-a"],
        fit={}, col=[hull("mound", [[-4.2, -1.6, 0], [4.2, -1.6, 0], [3.6, 2.4, 0], [-3.6, 2.2, 0], [-1.4, -0.6, 2.5], [1.6, -0.4, 2.6], [1.4, 1.4, 2.7], [-1.0, 1.4, 2.6]])], colnote="walkable hull"),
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
    for face in fit.get("seamFaces", []) + fit.get("endFaces", []):
        half = (fit.get("L") or fit["W"]) / 2
        axis, value = (1, BACK) if face == "y+" else (0, -half if face == "x-" else half)
        if "L" in fit:
            want = [(value, y, z) for y, z in VIADUCT_END]
        elif face == "y+":
            want = [(-y, BACK, z) for y, z in side_outline(1)[:-2]] + [(-half, BACK, LEVEL), (-half, BACK, 0)]
        else:
            want = [(value, y, z) for y, z in side_outline(fit["levels"])]
        got, want = ordered(q for q in verts if abs(q[axis] - value) < 1e-4), ordered(want)
        if got != want:
            raise SystemExit(f"{aid}: face {face} differs from the shared profile: extra {[q for q in got if q not in want]}, missing {[q for q in want if q not in got]}")
        faces[face] = got
    return faces


def check_opening(aid, kit, opening):
    """No vertex, edge midpoint or face centre may lie inside the promised clear opening."""
    half, zs = opening["width"] / 2 - 0.02, opening["springingZ"]
    for part in (kit.body, kit.trim, kit.neon):
        for pts, _ in part.faces:
            for q in [*pts, *((a + b) / 2 for a, b in zip(pts, pts[1:] + pts[:1])), sum(pts, Vector()) / len(pts)]:
                if 1e-3 < q.z and abs(q.y) < 7.99 and math.hypot(q.x, max(0.0, q.z - zs)) < half:
                    raise SystemExit(f"{aid}: geometry at {tuple(q)} inside the clear opening")


def spec_for(aid, cfg, kit, objs, faces):
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    modules = []
    for o, (name, part) in zip(objs, kit.meshes(aid)):
        a, b = tn.bounds(o)
        lo, hi = Vector(map(min, lo, a)), Vector(map(max, hi, b))
        n = part.tris()
        if n > MESH_CAP:
            raise SystemExit(f"{name}: {n} triangles exceed {MESH_CAP}")
        modules.append({"name": name, "role": "neon" if part.neon else "visual", "triangles": n, "cell_origin_m": [0, 0, 0], "cell_modules": [1, 1, 1],
                        "materials": [NEON_MATERIAL if part.neon else tn.MATERIAL], "note": "glowing parts; set the Neon material and add the lights below in Studio" if part.neon else "same origin as the other meshes of the asset",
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
        "pivot": "x = 0, y = 0 at the contact plane z = 0; the front lip hangs below it" if "contactZ" in cfg["fit"] else "bottom centre of the footprint (x = 0, y = 0, z = 0)",
        "front": "-Y in Blender (+Z in glTF); static geometry, anchored", "streaming": "extent < 64 studs (checked at generation)",
        "fit": fit, "modules": modules, "collision": {"export": None, "proxies": cfg["col"], "note": cfg["colnote"] + "; proxies are to be built in Studio, no collision GLB is exported"},
        "lights": kit.lights, "materials": sorted({m for q in modules for m in q["materials"]}),
        "textures": {"convention": "none: white material, colour as the vertex attribute Col (sRGB, written as COLOR_0)",
                     "vertexColour": "Col (corner domain): palette colour x baked light from the face normal x stone tint, plus a baked warm tint next to lanterns and fires",
                     "alpha": "none", "provenance": "procedural: tools/gen/toy_dwarf_landscape.py from fixed seeds; the private design pictures were looked at only, nothing traced, copied or embedded",
                     "license": licence, "studioStatus": "not uploaded; vertex-colour use in Studio unverified"},
        "source": f"assets/source/{aid}.blend", "generator": "tools/gen/toy_dwarf_landscape.py", "provenance": "procedural (generated from code; no third-party meshes or textures)", "license": licence,
        "reuseDecision": "geometry helpers and the vertex-colour technique of tools/gen/toy_nature.py are imported; no external asset or dependency",
        "approval": "preview candidate - not imported, not uploaded, not checked in Roblox Studio",
        "notes": "Pilot for the owner's design review.",
    }


def sidecar_for(aid, cfg):
    return {
        "id": aid, "summary": cfg["summary"], "category": cfg["cat"], "realms": ["dwarf"], "tags": ["toy", "dwarf", *cfg["tags"]], "ids": [],
        "placement": {"ground": cfg["ground"], "maxSlopeDeg": 15 if cfg["grid"] == "free placement" else 0, "clearanceStuds": 0, "goesWith": cfg["with_"]},
        "notes": "Own work (procedural, tools/gen/toy_dwarf_landscape.py; look, fit and collision in the spec, rules in docs/TOY-DWARF-LANDSCAPE-KIT.md). Renders (front, side, rear, three-quarter, coloured with the vertex colours) reviewed by the implementing agent on 2026-12-27; owner review pending. Not uploaded, not imported, not verified in Studio.",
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
        objs = emit(kit, aid)
        spec = spec_for(aid, cfg, kit, objs, faces)
        bpy.ops.wm.save_as_mainfile(filepath=str(REPO / "assets" / "source" / f"{aid}.blend"))
        tn.write_json(REPO / "assets" / "specs" / f"{aid}.json", spec)
        tn.write_json(REPO / "assets" / "catalog" / "models" / f"{aid}.json", sidecar_for(aid, cfg))
        print(aid, [m["triangles"] for m in spec["modules"]], spec["boundsStuds"])


if __name__ == "__main__":
    main()
