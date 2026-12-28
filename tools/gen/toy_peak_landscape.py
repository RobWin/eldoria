"""Toy peak castle kit (env-toypeak-*): modules for a dwarf castle built into a mountain, blocky low-poly.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_peak_landscape.py -- [--only id,id] [--list]
  node tools/scrub-blend-paths.mjs assets/source/env-toypeak-*.blend
  node tools/assets.mjs prepare <id>

Writes assets/source/<id>.blend, assets/specs/<id>.json and assets/catalog/models/<id>.json per asset.
Units: 1 = 1 stud, z up, front = -Y, pivot = bottom centre of the footprint, grid 16. Fixed seeds, no clock.

Fit rules (asserted here, checked again from the specs in tests/toypeak-landscape.test.mjs):
- castle row pieces (wall, tower, gate slot): footprint 16 deep, back face flat at y = +8, joining side faces flat at x = +-W/2,
  front stones never reach beyond y = -8. A row of them chains on the 16 stud grid.
- gate slot: clear opening 32 wide x 32 high at the bottom centre over the whole depth (checked against the mesh).
- hall bay: floor top at z = 0 (the 1 stud slab hangs below), open front at y = -16 (checked against the mesh), doorways 8 x 12 in both side walls.

Reuse: the helpers (Part, hull_part, obox, ring, material, JSON writer) come from toy_nature.py, imported unchanged (it runs
main() on import, hence the --list argv around the import). The masonry, banner, window and snow builders were adapted from
the toy dwarf landscape kit (tools/gen/toy_dwarf_landscape.py of the dwarf session), copied here because that file lives in
another branch; palettes are the same so the kits match. The private concept sheets were looked at only.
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
BACK = 8.0
EDGE = 0.05

# ------------------------------------------------------------------ palettes (side, top, bottom), sRGB; same values as the dwarf landscape kit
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
SLATE = ("#4B4A5C", "#6A6980", "#33323F")
AMBER, FLAME, EMBER = "#FFC247", "#FFE07A", "#FF8A1F"


# ------------------------------------------------------------------ builder
class Mesh(tn.Part):
    """Part with a placement matrix, unlit colours for neon and baked warm light."""

    def __init__(self, neon=False):
        super().__init__()
        self.neon, self.M, self.glows = neon, Matrix.Identity(4), []

    def poly(self, pts, col, hint, ao=None, tint=1.0):
        pts = [self.M @ Vector(p) for p in pts]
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
    """The mesh objects of one asset: body, trim, neon; plus light hints for Studio."""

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


def plate(p, outline, yb, yf, cols, c=0.0, tint=1.0, jit=0.0, rng=None, sides=True):
    """Convex outline in (x, z), extruded from yb to the front yf (yf < yb), front edge chamfered by c.
    sides=False leaves out the faces between yb and the chamfer (for stones that sit flush on a shell)."""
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
        if sides:
            p.poly([back[i], back[k], mid[k], mid[i]], cols[0], hint, tint=tint * 0.92)
        if c:
            up = (mid[i].z + mid[k].z) / 2 - cen[1]
            p.poly([mid[i], mid[k], front[k], front[i]], cols[1] if up > -1e-3 else cols[0], hint, tint=tint * (1.2 if up > 1e-3 else 1.06))
    p.poly(front, cols[0], hint, tint=tint)


def masonry(p, x0, x1, zs, yf, rng, wmin=3.4, wmax=5.0, skip=None, c=0.16, gap=0.05, cols=None):
    """Flush running-bond masonry facing -Y: dressed stones without side faces, front plane yf, between the course heights zs."""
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
            plate(p, [(a + gap, z0 + gap), (b - gap, z0 + gap), (b - gap, z1 - gap), (a + gap, z1 - gap)], yf + c + 0.4, yf, cols or rng.choice(STONES), c,
                  rng.uniform(0.90, 1.10), 0.04, rng, sides=False)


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


def dedupe(pts):
    seen, out = set(), []
    for q in pts:
        k = tuple(round(v, 3) for v in q)
        if k not in seen:
            seen.add(k)
            out.append(q)
    return out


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


def snow(p, cx, cy, z, rx, ry, h, rng, lim=None, droop=0.5, n=8, top=0.6):
    """Snow lump with a drooping, overhanging rim."""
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
    """Gold rhomb ring with a dark field and, optionally, a glowing heart, on a wall facing -Y."""
    def d(q):
        return [(x, z - q), (x + q * 0.82, z), (x, z + q), (x - q * 0.82, z)]
    plate(p, d(r), y, y - 0.16, GOLD, 0.07, sides=False)
    plate(p, d(r * 0.62), y - 0.10, y - 0.17, DARK, sides=False)
    if gem is not None:
        plate(gem, d(r * 0.32), y - 0.10, y - 0.24, (AMBER,) * 3, sides=False)


def frieze(p, x0, x1, z0, z1, y, rng, step=8.0):
    """Carved band: dark recessed panel between two gold strips with rhomb runes."""
    plate(p, [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], y + 1.4, y + 0.12, DARK, 0, 1.1)
    for a, b in ((z0, z0 + 0.34), (z1 - 0.34, z1)):
        plate(p, [(x0, a), (x1, a), (x1, b), (x0, b)], y + 1.4, y - 0.16, GOLD, 0.09, rng.uniform(0.96, 1.04), sides=False)
    n = max(1, round((x1 - x0) / step))
    w, zc, r = (x1 - x0) / n, (z0 + z1) / 2, (z1 - z0) / 2 - 0.5
    for i in range(n):
        diamond(p, x0 + w * (i + 0.5), zc, r, y + 0.12)


def hammers(p, x, z, s, y):
    """Crossed hammers emblem in gold, about 2 * s tall."""
    for m in (-1, 1):
        rot = Matrix.Rotation(math.radians(40 * m), 3, "Y")
        c = Vector((x, y - (0.07 if m > 0 else 0.0), z))
        tn.obox(p, c, (0.13 * s, 0.08, 1.0 * s), rot, GOLD)
        tn.obox(p, c + rot @ Vector((0, 0, 0.82 * s)), (0.5 * s, 0.12, 0.26 * s), rot, GOLD, tint=1.08)


def banner(p, x, z0, z1, w, y):
    """Navy banner with gold trim, a pointed tail and the hammer emblem, on a wall facing -Y at y (the bar reaches y - 0.42)."""
    def shape(i):
        a, tip = w / 2 - i, w * 0.42
        return [(x, z0 + i * 1.3), (x + a, z0 + tip + i * 0.55), (x + a, z1 - i), (x - a, z1 - i), (x - a, z0 + tip + i * 0.55)]
    plate(p, shape(0), y, y - 0.16, GOLD, 0.05, sides=False)
    plate(p, shape(0.24), y - 0.1, y - 0.22, NAVY, sides=False)
    r = w / 2 + 0.35
    plate(p, [(x - r, z1 - 0.2), (x + r, z1 - 0.2), (x + r, z1 + 0.22), (x - r, z1 + 0.22)], y, y - 0.42, GOLD, 0.1)
    hammers(p, x, z0 + (z1 - z0) * 0.56, w * 0.38, y - 0.26)


def lantern(k, x, y, z, s=1.0):
    """Standing lantern: gold foot and collar, iron roof, glowing glass; height 2.9 * s."""
    p = k.body
    cbox(p, x - 0.62 * s, x + 0.62 * s, y - 0.62 * s, y + 0.62 * s, z, z + 0.35 * s, GOLD, 0.08 * s, bottom=False)
    a, b = tn.rect(x, y, z + 0.35 * s, 0.42 * s, 0.42 * s), tn.rect(x, y, z + 1.85 * s, 0.5 * s, 0.5 * s)
    k.neon.solid(a, b, (AMBER, FLAME, EMBER))
    p.solid(tn.rect(x, y, z + 1.85 * s, 0.74 * s, 0.74 * s), tn.rect(x, y, z + 2.1 * s, 0.74 * s, 0.74 * s), GOLD)
    p.solid(tn.rect(x, y, z + 2.1 * s, 0.66 * s, 0.66 * s), Vector((x, y, z + 2.9 * s)), IRON, apex=True, caps=False, tint=1.25)


def brazier(k, x, y, z, s, rng):
    """Iron bowl with a gold rim and a flame of four faceted tongues in the neon mesh."""
    p = k.body
    p.solid(tn.ring(x, y, z, 0.5 * s, 0.45 * s, 6), tn.ring(x, y, z + 0.55 * s, 0.4 * s, 0.4 * s, 6), IRON, caps=False)
    p.solid(tn.ring(x, y, z + 0.5 * s, 0.55 * s, 0.5 * s, 6), tn.ring(x, y, z + 1.2 * s, 1.05 * s, 0.95 * s, 6), IRON, tint=1.2)
    p.solid(tn.ring(x, y, z + 1.15 * s, 1.12 * s, 1.0 * s, 6), tn.ring(x, y, z + 1.45 * s, 1.12 * s, 1.0 * s, 6), GOLD)
    z += 1.4 * s
    for i, (dx, dy, r, h, col) in enumerate(((0, 0, 0.62, 2.3, FLAME), (-0.42, -0.1, 0.42, 1.55, AMBER), (0.45, 0.05, 0.4, 1.7, EMBER))):
        m = tn.ring(x + dx * s, y + dy * s, z + h * 0.3 * s, r * s, r * s, 5, i * 0.5)
        k.neon.solid(tn.ring(x + dx * s, y + dy * s, z, r * 0.6 * s, r * 0.6 * s, 5, i * 0.5), m, (EMBER,) * 3, caps=False)
        k.neon.solid(m, Vector((x + (dx * 1.25 + rng.uniform(-0.1, 0.1)) * s, y + dy * s, z + h * s)), (col,) * 3, apex=True, caps=False)


def window(k, p, x, z0, w, h, y):
    """Amber lattice window with a stone frame and a gold sill on a wall facing -Y at y."""
    a = w / 2
    pane = [(x - a, z0), (x + a, z0), (x + a, z0 + h * 0.7), (x + a * 0.5, z0 + h), (x - a * 0.5, z0 + h), (x - a, z0 + h * 0.7)]
    frame = [(x + (qx - x) * 1.42, z0 - 0.4 if qz == z0 else qz + (0.42 if qz > z0 + h * 0.8 else 0.18)) for qx, qz in pane]
    plate(p, frame, y + 0.6, y - 0.42, PALE, 0.16, sides=False)
    plate(k.neon, pane, y - 0.3, y - 0.46, (AMBER,) * 3, sides=False)
    for sx in (-0.34, 0.34):
        plate(p, [(x + a * sx - 0.08, z0), (x + a * sx + 0.08, z0), (x + a * sx + 0.08, z0 + h * 0.96), (x + a * sx - 0.08, z0 + h * 0.96)], y, y - 0.46, IRON, sides=False)
    plate(p, [(x - a, z0 + h * 0.45 - 0.08), (x + a, z0 + h * 0.45 - 0.08), (x + a, z0 + h * 0.45 + 0.08), (x - a, z0 + h * 0.45 + 0.08)], y, y - 0.46, IRON, sides=False)
    plate(p, [(x - a * 1.6, z0 - 0.75), (x + a * 1.6, z0 - 0.75), (x + a * 1.6, z0 - 0.35), (x - a * 1.6, z0 - 0.35)], y + 0.6, y - 0.7, GOLD, 0.1, sides=False)


def merlons(p, xs, y0, y1, z0, z1, rng, half=1.2, cols=None):
    """Row of crenellation blocks centred at xs, between y0 and y1."""
    for x in xs:
        cbox(p, x - half, x + half, y0, y1, z0, z1, cols or rng.choice(STONES), 0.18, rng.uniform(0.96, 1.08))


def quad(p, pts, cols, hint, tint=1.0):
    p.poly(pts, cols, Vector(hint), tint=tint)


# ------------------------------------------------------------------ castle wall
def build_wall(rng):
    """16 x 16 x 32 curtain wall: dressed masonry, gold cornice, crenellations with snow, three lit windows."""
    k = Kit()
    p = k.body
    sh, top = -6.0, 28.0
    k.glow(0, -7.0, 15.0, 8.0, 1.0)
    k.glow(-5.6, -7.0, 15.0, 4.0, 0.6, light=False)
    k.glow(5.6, -7.0, 15.0, 4.0, 0.6, light=False)
    hint = Vector((0, 1, 14))
    quad(p, [(-8, sh, 0), (8, sh, 0), (8, sh, top), (-8, sh, top)], SHELL[0], hint)
    quad(p, [(-8, BACK, 0), (8, BACK, 0), (8, BACK, top), (-8, BACK, top)], ROCKS[1][0], hint)
    for x in (-8, 8):
        quad(p, [(x, sh, 0), (x, BACK, 0), (x, BACK, top), (x, sh, top)], SHELL[0], hint)
    quad(p, [(-8, sh, 0), (8, sh, 0), (8, BACK, 0), (-8, BACK, 0)], SHELL[2], hint)
    quad(p, [(-8, -4.8, top), (8, -4.8, top), (8, 6.4, top), (-8, 6.4, top)], STONES[2][1], Vector((0, 0, 20)))   # wall walk
    windows = ((0.0, 12.0, 3.0, 6.0), (-5.6, 13.0, 1.7, 4.2), (5.6, 13.0, 1.7, 4.2))

    def skip(a, b, z0, z1):
        return any(a < wx + ww * 1.5 + 0.2 and b > wx - ww * 1.5 - 0.2 and z1 > wz - 1.0 and z0 < wz + wh + 0.9 for wx, wz, ww, wh in windows)
    masonry(p, -8 + EDGE, 8 - EDGE, [0, 3.2], sh - 0.5, rng, 3.6, 5.2, None, 0.28)
    masonry(p, -8 + EDGE, 8 - EDGE, [3.2, 5.6, 8.0, 10.4, 12.8, 15.2, 17.6, 20.0, 22.4, 24.4, 26.4], sh - 0.3, rng, 3.2, 4.8, skip, 0.16)
    for wx, wz, ww, wh in windows:
        window(k, p, wx, wz, ww, wh, sh - 0.3)
    for x in (-5.6, 5.6):
        diamond(p, x, 22.9, 0.9, sh - 0.35)
    cbox(p, -8, 8, -7.1, sh, 26.4, 28.0, GOLD, 0.14)                           # cornice
    cbox(p, -8, 8, -6.6, -4.8, 28.0, 29.6, STONES[0], 0.12, bottom=False)      # front parapet
    cbox(p, -8, 8, 6.4, BACK, 28.0, 30.0, STONES[0], 0.12, bottom=False)       # rear parapet
    xs = (-6.0, -2.0, 2.0, 6.0)
    merlons(p, xs, -6.6, -4.8, 29.6, 31.3, rng)
    lim = (-8, 8, -6.9, -4.5, 32.0)
    for x in xs:
        snow(p, x, -5.7, 31.2, 1.25, 1.0, 0.75, rng, (x - 1.3, x + 1.3, -6.9, -4.5, 32.0), 0.3, 6)
    snow(p, 0, 7.2, 29.9, 7.0, 0.7, 0.8, rng, (-8, 8, 6.4, BACK, 31.0), 0.2, 8, 0.8)
    del lim
    for x, y, z1, rx, ry in ((-5.6, -7.0, 2.6, 2.3, 1.0), (1.2, -7.2, 1.8, 2.0, 0.8), (6.2, -7.0, 2.3, 1.9, 0.9)):    # rock at the foot
        boulder(p, x, y, 0, z1, rx, ry, rng, (-8 + EDGE, 8 - EDGE, -8.0, -5.9, 3.0))
    snow(p, -5.6, -7.0, 2.4, 1.6, 0.8, 0.5, rng, (-7.5, -3.6, -8.0, -5.9, 3.2), 0.2, 6)
    snow(p, 6.2, -7.0, 2.1, 1.5, 0.7, 0.5, rng, (4.5, 7.9, -8.0, -5.9, 3.0), 0.2, 6)
    return k


# ------------------------------------------------------------------ castle tower
def build_tower(rng):
    """16 x 16 x 48 tower: masonry shaft, navy hammer banner, lit windows, crenellated top and a slate roof."""
    k = Kit()
    p = k.body
    fy, sx, top = -7.4, 7.6, 39.0
    for x, z in ((0.0, 29.0), (-4.0, 35.5), (4.0, 35.5)):
        k.glow(x, -8.2, z, 5.0, 0.9, light=(x == 0.0))
    k.glow(8.2, 0, 15.0, 5.0, 0.8, light=False)
    k.glow(-8.2, 0, 15.0, 5.0, 0.8, light=False)
    hint = Vector((0, 0, 20))
    quad(p, [(-sx, fy, 0), (sx, fy, 0), (sx, fy, top), (-sx, fy, top)], SHELL[0], hint)
    quad(p, [(-8, BACK, 0), (8, BACK, 0), (8, BACK, top), (-8, BACK, top)], ROCKS[1][0], hint)
    for s in (-1, 1):
        quad(p, [(s * sx, fy, 0), (s * sx, BACK, 0), (s * sx, BACK, top), (s * sx, fy, top)], SHELL[0], hint)
    quad(p, [(-sx, fy, 0), (sx, fy, 0), (sx, BACK, 0), (-sx, BACK, 0)], SHELL[2], hint)
    quad(p, [(-8, -8, top), (8, -8, top), (8, BACK, top), (-8, BACK, top)], STONES[2][1], Vector((0, 0, 20)))
    # shaft masonry on the front and, turned, on both sides
    wins = {0: ((0.0, 27.0, 2.6, 4.4), (-4.0, 34.0, 1.8, 3.0), (4.0, 34.0, 1.8, 3.0)), 1: ((1.0, 14.0, 2.2, 4.6),), 3: ((1.0, 14.0, 2.2, 4.6),)}
    zs = [3.2, 5.9, 8.6, 11.3, 14.0, 16.7, 19.4, 22.1, 24.8, 27.5, 30.2, 32.0]
    zs_up = [33.0, 36.0, 38.4]
    for face, (m, a, b) in enumerate(((Matrix.Identity(4), -sx, sx), (turn(90), fy, 7.9), (None, 0, 0), (turn(-90), fy, 7.9))):
        if m is None:
            continue
        k.place(m)
        plane = fy if face == 0 else -sx
        ws = wins.get(face, ())

        def skip(q0, q1, z0, z1, ws=ws):
            return any(q0 < wx + ww * 1.5 + 0.2 and q1 > wx - ww * 1.5 - 0.2 and z1 > wz - 1.0 and z0 < wz + wh + 0.9 for wx, wz, ww, wh in ws)
        if face == 3:                                                          # local x runs along +Y after a -90 turn: mirror the span
            a, b = -7.9, -fy
        masonry(p, a + EDGE, b - EDGE, [0, 3.2], plane - 0.4, rng, 3.8, 5.4, None, 0.3)
        masonry(p, a + EDGE, b - EDGE, zs, plane - 0.35, rng, 3.4, 5.0, skip, 0.16)
        masonry(p, a + EDGE, b - EDGE, zs_up, plane - 0.35, rng, 3.4, 5.0, skip, 0.16)
        for wx, wz, ww, wh in ws:
            window(k, p, wx, wz, ww, wh, -7.3)
    k.place(Matrix.Identity(4))
    banner(p, 0, 8.5, 22.6, 4.4, fy)
    cbox(p, -8, 8, -8, 8, 32.0, 33.0, GOLD, 0.14)                              # string course, full footprint
    cbox(p, -8, 8, -8, 8, 38.0, top, STONES[2], 0.2)                            # cornice slab
    for deg in (0, 180):                                                       # crenellations, corner blocks on the front and back edges
        k.place(turn(deg))
        merlons(p, (-6.4, -2.15, 2.15, 6.4), -7.6, -5.6, top, 42.4, rng)
    for deg in (90, 270):
        k.place(turn(deg))
        merlons(p, (-2.15, 2.15), -7.6, -5.6, top, 42.4, rng)
    k.place(Matrix.Identity(4))
    for x, y in ((-6.4, -6.6), (-2.15, -6.6), (2.15, -6.6), (6.4, -6.6)):
        snow(p, x, y, 42.3, 1.2, 1.0, 0.7, rng, (x - 1.25, x + 1.25, -7.65, -5.55, 43.2), 0.25, 6)
    # roof: eight-sided slate cap with a gold band and finial
    ring = tn.ring(0, 0, top, 5.5, 5.5, 8, math.pi / 8)
    p.solid(ring, tn.ring(0, 0, top + 1.0, 5.5, 5.5, 8, math.pi / 8), GOLD, caps=False)
    p.solid(tn.ring(0, 0, top + 1.0, 5.3, 5.3, 8, math.pi / 8), Vector((0, 0, 47.2)), SLATE, apex=True, caps=False, tint=1.05)
    cbox(p, -0.35, 0.35, -0.35, 0.35, 46.9, 48.0, GOLD, 0.08)
    for x, y, z1, rx, ry in ((-5.4, -7.5, 2.4, 2.2, 1.0), (4.8, -7.6, 2.0, 2.3, 0.9), (7.2, -3.6, 2.6, 1.0, 2.0), (-7.2, 2.8, 2.2, 1.0, 2.4)):
        boulder(p, x, y, 0, z1, rx, ry, rng, (-8 + EDGE, 8 - EDGE, -8.0, 8.0, 3.0))
    for x, y, rx, ry in ((-5.4, -7.5, 1.5, 0.7), (4.8, -7.6, 1.6, 0.6)):
        snow(p, x, y, 2.1, rx, ry, 0.5, rng, (x - rx, x + rx, -8.0, -6.4, 3.0), 0.2, 6)
    return k


# ------------------------------------------------------------------ gate slot
SLOT_W, SLOT_H = 32.0, 32.0


def build_gate_slot(rng):
    """64 x 16 x 48 gate surround with an empty 32 x 32 slot at the bottom centre: masonry piers with rock at the foot, a rune lintel with
    the hammer shield, a lit gallery and crenellations."""
    k = Kit()
    p = k.body
    sh, h, hs = -6.0, 48.0, SLOT_W / 2
    for x in (-24.0, 24.0):
        k.glow(x, -7.0, 20.0, 9.0, 0.7)
    for x in (-22.0, -11.0, 11.0, 22.0):
        k.glow(x, -7.0, 39.5, 4.0, 0.7, light=False)
    k.glow(0, -7.0, 38.0, 9.0, 0.5, light=False)
    hint = Vector((0, 0, 24))
    for s in (-1, 1):                                                          # piers: front, back, outer side, inner jamb
        x0, x1 = sorted((s * hs, s * 32.0))
        quad(p, [(x0, sh, 0), (x1, sh, 0), (x1, sh, SLOT_H), (x0, sh, SLOT_H)], SHELL[0], hint)
        quad(p, [(x0, BACK, 0), (x1, BACK, 0), (x1, BACK, SLOT_H), (x0, BACK, SLOT_H)], ROCKS[1][0], hint)
        quad(p, [(s * 32, sh, 0), (s * 32, BACK, 0), (s * 32, BACK, h), (s * 32, sh, h)], SHELL[0], hint)
        quad(p, [(x0, sh, 0), (x1, sh, 0), (x1, BACK, 0), (x0, BACK, 0)], SHELL[2], hint)
        zs = [0, 4.0, 8.0, 12.0, 16.0, 20.0, 24.0, 28.0, SLOT_H]                 # the jamb inside the slot, dressed stones
        ys = [sh, -2.0, 2.0, BACK]
        for z0, z1 in zip(zs, zs[1:]):
            for y0, y1 in zip(ys, ys[1:]):
                quad(p, [(s * hs, y0, z0), (s * hs, y1, z0), (s * hs, y1, z1), (s * hs, y0, z1)], rng.choice(STONES)[0], Vector((s * 24, 0, 16)), rng.uniform(0.66, 0.84))
    quad(p, [(-32, sh, SLOT_H), (32, sh, SLOT_H), (32, sh, h), (-32, sh, h)], SHELL[0], hint)             # lintel front
    quad(p, [(-32, BACK, SLOT_H), (32, BACK, SLOT_H), (32, BACK, h), (-32, BACK, h)], ROCKS[1][0], hint)
    quad(p, [(-hs, sh, SLOT_H), (hs, sh, SLOT_H), (hs, BACK, SLOT_H), (-hs, BACK, SLOT_H)], STONES[2][2], Vector((0, 0, 40)), 0.8)   # soffit
    quad(p, [(-32, sh, h), (32, sh, h), (32, BACK, h), (-32, BACK, h)], STONES[2][1], Vector((0, 0, 30)))
    # pier masonry: plinth course, then courses; stones leave out the banner field
    for s in (-1, 1):
        x0, x1 = sorted((s * (hs + 1.1), s * (32.0 - EDGE)))
        masonry(p, x0, x1, [0, 3.6], sh - 0.55, rng, 3.8, 5.4, None, 0.3)
        masonry(p, x0, x1, [3.6, 6.4, 9.2, 12.0, 14.8, 17.6, 20.4, 23.2, 26.0, 28.8, 31.2], sh - 0.32, rng, 3.4, 4.9,
                lambda a, b, z0, z1, s=s: False, 0.16)
        # jamb: long and short quoins in turns
        for i, (z0, z1) in enumerate(zip([0] + [3.6 + 2.8 * j for j in range(10)], [3.6 + 2.8 * j for j in range(11)])):
            q0, q1 = sorted((s * hs, s * (hs + (1.35 if i % 2 else 2.4))))
            plate(p, [(q0 + 0.03, z0 + 0.05), (q1 - 0.03, z0 + 0.05), (q1 - 0.03, z1 - 0.05), (q0 + 0.03, z1 - 0.05)], sh + 0.4, sh - 0.62, PALE if i % 2 else STONES[2], 0.18, 1.0, sides=False)
        q0, q1 = sorted((s * (hs + 0.1), s * (hs + 0.75)))                       # gold edge of the opening
        cbox(p, q0, q1, sh - 0.9, sh + 0.4, 3.6, SLOT_H, GOLD, 0.1, bottom=False)
        banner(k.trim, s * 24.0, 10.0, 24.6, 4.6, sh - 0.35)
        cbox(p, *sorted((s * 20.3, s * 22.5)), -7.6, sh - 0.4, 24.6, 25.1, GOLD, 0.08)          # lantern bracket pair beside the banner
    for s in (-1, 1):
        cbox(p, *sorted((s * 17.8, s * 19.6)), -7.4, -5.4, 0, 1.0, STONES[2], 0.12, bottom=False)    # plinth of the lantern post
        cbox(p, *sorted((s * 18.2, s * 19.2)), -6.9, -5.9, 1.0, 3.6, STONES[1], 0.08, bottom=False)
        lantern(k, s * 18.7, -6.4, 3.6, 0.9)
    # lintel: gold edge, rune frieze, lit gallery, cornice, crenellations
    cbox(p, -32, 32, -7.3, sh, SLOT_H, 33.4, GOLD, 0.16)
    frieze(p, -32 + EDGE, 32 - EDGE, 33.5, 37.7, sh - 0.2, rng, 8.0)
    wins = (-24.0, -14.0, 14.0, 24.0)
    masonry(p, -32 + EDGE, 32 - EDGE, [37.9, 40.6, 43.4], sh - 0.32, rng, 3.4, 4.9,
            lambda a, b, z0, z1: any(abs((a + b) / 2 - wx) < 2.6 for wx in wins) and z1 > 38.0 and z0 < 42.0, 0.16)
    for wx in wins:
        window(k, p, wx, 38.4, 2.2, 3.4, sh - 0.32)
    cbox(p, -32, 32, -7.2, sh + 0.1, 43.4, 44.4, GOLD, 0.14)
    xs = [-28.8 + 6.4 * i for i in range(10)]
    cbox(p, -32, 32, 5.4, BACK, 44.4, 45.6, STONES[0], 0.12, bottom=False)
    for x in xs:
        cbox(p, x - 1.5, x + 1.5, -6.7, -4.9, 44.4, 47.2, rng.choice(STONES), 0.2, rng.uniform(0.96, 1.08))
        snow(p, x, -5.8, 47.1, 1.45, 1.0, 0.7, rng, (x - 1.5, x + 1.5, -6.7, -4.9, 48.0), 0.3, 6)
    quad(p, [(-32, -4.9, 44.4), (32, -4.9, 44.4), (32, 5.4, 44.4), (-32, 5.4, 44.4)], STONES[2][1], Vector((0, 0, 30)))   # wall walk
    # emblem over the opening: gold-edged navy shield with the crossed hammers
    for i, y0, y1, col in ((0.0, sh - 0.2, sh - 1.4, GOLD), (0.5, sh - 1.3, sh - 1.55, NAVY)):
        w = 3.6 - i
        plate(k.trim, [(0, 33.6 + i * 1.6), (w, 35.4 + i * 0.5), (w, 40.2 - i), (0, 42.6 - i), (-w, 40.2 - i), (-w, 35.4 + i * 0.5)], y0, y1, col, 0 if i else 0.14, sides=False)
    hammers(k.trim, 0, 38.0, 1.5, sh - 1.7)
    # rock around the feet of the piers
    for s in (-1, 1):
        for x, y, z1, rx, ry in ((30.0, -7.0, 4.4, 2.6, 1.3), (27.0, -7.2, 2.3, 2.2, 0.9), (21.6, -7.3, 1.5, 1.8, 0.7)):
            boulder(p, s * x, y, 0, z1, rx, ry, rng, (-32 + EDGE, 32 - EDGE, -8.0, -5.9, 5.0))
        snow(p, s * 30.0, -7.0, 4.2, 2.0, 1.0, 0.6, rng, (max(s * 30 - 2.2, -31.95), min(s * 30 + 2.2, 31.95), -8.0, -5.9, 5.0), 0.2, 6)
    return k


# ------------------------------------------------------------------ hall bay
def build_hall(rng):
    """32 x 32 x 24 hall bay, open to -Y: flagged floor with a navy runner, four columns, a masonry back wall with an alcove and banners,
    doorways 8 x 12 in both side walls, a beamed ceiling and two braziers. The floor top is z = 0, the 1 stud slab hangs below."""
    k = Kit()
    p = k.body
    ceil, wy = 22.0, 15.0
    for x in (-11.5, 11.5):
        k.glow(x, 12.0, 2.5, 11.0, 1.1)
    k.glow(0, 0, 14.0, 12.0, 0.6, light=False)
    hint = Vector((0, 0, 8))
    # floor
    quad(p, [(-16, -16, -1), (16, -16, -1), (16, 16, -1), (-16, 16, -1)], SHELL[2], hint)
    for y0, y1 in ((-16, -9.5), (-9.5, -3.4), (-3.4, 3.0), (3.0, 9.4), (9.4, 16)):
        cuts = [-16.0]
        while 16.0 - cuts[-1] > 7.0:
            cuts.append(cuts[-1] + rng.uniform(4.0, 6.5))
        cuts.append(16.0)
        for a, b in zip(cuts, cuts[1:]):
            c = rng.choice(STONES)[1]
            quad(p, [(a + 0.05, y0 + 0.05, 0), (b - 0.05, y0 + 0.05, 0), (b - 0.05, y1 - 0.05, 0), (a + 0.05, y1 - 0.05, 0)], c, Vector((0, 0, -3)), rng.uniform(0.9, 1.05))
    quad(p, [(-16, -16, 0), (16, -16, 0), (16, -16, -1), (-16, -16, -1)], SHELL[0], Vector((0, 0, -3)))
    quad(p, [(-3.4, -16, 0.03), (3.4, -16, 0.03), (3.4, wy - 3.2, 0.03), (-3.4, wy - 3.2, 0.03)], GOLD[1], Vector((0, 0, -3)), 0.9)     # runner: gold edge
    quad(p, [(-2.7, -16, 0.06), (2.7, -16, 0.06), (2.7, wy - 3.2, 0.06), (-2.7, wy - 3.2, 0.06)], NAVY[1], Vector((0, 0, -3)))
    # back wall
    quad(p, [(-16, 16, 0), (16, 16, 0), (16, 16, 24), (-16, 16, 24)], ROCKS[1][0], hint)
    quad(p, [(-16, wy, 0), (16, wy, 0), (16, wy, 24), (-16, wy, 24)], SHELL[0], hint)
    alc = [(-4.4, 0.0), (4.4, 0.0), (4.4, 8.0), (3.0, 10.2), (0.0, 11.2), (-3.0, 10.2), (-4.4, 8.0)]

    def skip(a, b, z0, z1):
        return a < 5.4 and b > -5.4 and z0 < 12.0
    masonry(p, -16 + EDGE, 16 - EDGE, [0, 3.7, 7.4, 11.1, 14.8, 18.5, ceil], wy - 0.3, rng, 4.0, 6.0, skip, 0.2)
    plate(p, [(x * 1.2, z) for x, z in alc], wy + 0.3, wy - 0.42, PALE, 0.2, sides=False)
    plate(p, [(x * 1.02, z * 0.97 + 0.0) for x, z in alc], wy + 0.4, wy - 0.5, DARK, 0.0, 1.05, sides=False)
    hammers(p, 0, 6.2, 2.0, wy - 0.7)
    for x in (-10.2, 10.2):
        banner(p, x, 7.0, 19.5, 4.2, wy - 0.35)
    # side walls with a doorway each (8 wide, 12 high): pier, pier, header; inner face, outer face and jambs
    for s in (-1, 1):
        xi, xo = s * 15.0, s * 16.0
        for y0, y1, z0, z1 in ((-16, -4, 0, 24), (4, 16, 0, 24), (-4, 4, 12, 24)):
            quad(p, [(xi, y0, z0), (xi, y1, z0), (xi, y1, z1), (xi, y0, z1)], STONES[(s + y0) % 5][0], Vector((0, 0, 8)), 0.88)
            quad(p, [(xo, y0, z0), (xo, y1, z0), (xo, y1, z1), (xo, y0, z1)], SHELL[0], Vector((0, 0, 8)))
        for y in (-4, 4):
            quad(p, [(xi, y, 0), (xo, y, 0), (xo, y, 12), (xi, y, 12)], STONES[2][0], Vector((0, 0, 8)), 0.8)
        quad(p, [(xi, -4, 12), (xo, -4, 12), (xo, 4, 12), (xi, 4, 12)], STONES[2][2], Vector((0, 0, 20)))
        cbox(p, *sorted((xi - s * 0.6, xi)), -4.8, 4.8, 12.0, 13.1, GOLD, 0.1)         # gold lintel strip over the doorway
        for y in (-4.9, 4.9):
            cbox(p, *sorted((xi - s * 0.9, xi)), y - 0.9, y + 0.9, 0, 12.0, PALE, 0.1, bottom=False)
        for y in (-10.0, 10.0):                                               # pilaster strips on the pier faces
            cbox(p, *sorted((xi - s * 0.5, xi)), y - 0.7, y + 0.7, 0, 21.0, STONES[1], 0.1, 0.95, bottom=False)
    # columns
    for x in (-8.0, 8.0):
        for y in (-9.0, 8.0):
            cbox(p, x - 1.7, x + 1.7, y - 1.7, y + 1.7, 0, 1.2, STONES[4], 0.25, bottom=False)
            p.solid(tn.ring(x, y, 1.2, 1.35, 1.35, 8, math.pi / 8), tn.ring(x, y, 19.6, 1.15, 1.15, 8, math.pi / 8), STONES[1], caps=False)
            cbox(p, x - 1.45, x + 1.45, y - 1.45, y + 1.45, 6.0, 6.6, GOLD, 0.1)
            cbox(p, x - 1.95, x + 1.95, y - 1.95, y + 1.95, 19.6, 22.0, STONES[2], 0.2)
            cbox(p, x - 2.1, x + 2.1, y - 2.1, y + 2.1, 20.4, 21.0, GOLD, 0.1)
    # ceiling: underside, beams along x, rock-facing top
    quad(p, [(-16, -16, ceil), (16, -16, ceil), (16, 16, ceil), (-16, 16, ceil)], WOOD[1][2], Vector((0, 0, 30)), 0.9)
    quad(p, [(-16, -16, 24), (16, -16, 24), (16, 16, 24), (-16, 16, 24)], ROCKS[1][1], Vector((0, 0, 0)))
    quad(p, [(-16, -16, ceil), (16, -16, ceil), (16, -16, 24), (-16, -16, 24)], WOOD[1][0], Vector((0, 4, 18)))
    for y in (-8.0, 0.0, 8.0):
        cbox(p, -15.0, 15.0, y - 0.9, y + 0.9, 20.2, ceil, WOOD[0], 0.1, 1.0, bottom=False)
    brazier(k, -11.5, 12.0, 0.0, 1.5, rng)
    brazier(k, 11.5, 12.0, 0.0, 1.5, rng)
    return k


# ------------------------------------------------------------------ mountain rock: irregular faceted modules, snow part of the same mesh
class RockKit(Kit):
    col = None


def rock_mass(rng, w, d, h, prof, lean=(0.0, 0.0), n=15, spurs=2, jag=0.13, zjag=0.06, snow=0.5, crest=0.04, pal=0, spur_amp=0.4, drop=0.0, snow_nz=0.44):
    """Closed, flat-based, star-shaped rock body in rings: prof = [(t, radius scale)], t = 0 is the flat base (z = 0 exactly), the last ring is the crest.
    Spurs push ridges outwards and lower them, lean moves the upper rings sideways (an overhang where it points out of the base), faces are triangles
    with alternating diagonals so every face has its own tilt. Snow (same mesh, white vertex colours) lies on faces that look up above module height
    `snow`; the crest is capped with snow. Final x and y are scaled to exactly w and d and centred, z to exactly h."""
    k = RockKit()
    p = k.body
    ang = [2 * math.pi * (i + rng.uniform(-0.28, 0.28)) / n for i in range(n)]
    sp = [rng.uniform(0, 2 * math.pi) for _ in range(spurs)]
    base_r = [rng.uniform(0.80, 1.0) for _ in range(n)]
    boost = [sum(spur_amp * math.exp(-(((a - s + math.pi) % (2 * math.pi) - math.pi) / 0.5) ** 2) for s in sp) for a in ang]
    rings = []
    for t, sc in prof:
        ring = []
        cx, cy = lean[0] * t ** 1.4 * w * 0.5, lean[1] * t ** 1.4 * d * 0.5
        for i, a in enumerate(ang):
            r = sc * (base_r[i] + boost[i] * (1 - t) ** 0.6) * (1 + rng.uniform(-jag, jag) * (0.4 if t == 0 else 1))
            z = 0.0 if t == 0 else t * h * (1 + rng.uniform(-zjag, zjag)) * (1 - drop * boost[i] * t)
            ring.append(Vector((cx + math.cos(a) * r * w * 0.5, cy + math.sin(a) * r * d * 0.5, z)))
        rings.append(ring)
    top = rings[-1]
    apex = Vector((sum(q.x for q in top) / n, sum(q.y for q in top) / n, max(q.z for q in top) + crest * h))
    allp = [q for r in rings for q in r] + [apex]
    x0, x1 = min(q.x for q in allp), max(q.x for q in allp)
    y0, y1 = min(q.y for q in allp), max(q.y for q in allp)
    z1 = max(q.z for q in allp)
    for q in allp:
        q.x, q.y, q.z = (q.x - (x0 + x1) / 2) * w / (x1 - x0), (q.y - (y0 + y1) / 2) * d / (y1 - y0), q.z * h / z1
    pcol = ROCKS[pal % len(ROCKS)]

    def face(pts):
        nv = Vector()
        for a, b in zip(pts, pts[1:] + pts[:1]):
            nv += Vector(((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y)))
        if nv.length < 1e-6:
            return
        nv.normalize()
        c = sum(pts, Vector()) / len(pts)
        zr = c.z / h
        line = snow + rng.uniform(-0.07, 0.07)
        if (nv.z > snow_nz and zr > line) or (nv.z > 0.22 and zr > 0.93):
            col, tint = (SNOW[1] if nv.z > 0.45 else SNOW[0]), rng.uniform(0.97, 1.03)
        else:
            col = pcol[1] if nv.z > 0.5 else (pcol[2] if nv.z < -0.35 else pcol[0])
            tint = rng.uniform(0.90, 1.10) * (0.9 + 0.2 * zr)
        p.poly(pts, col, c - nv * 0.5, tint=tint)
    for j in range(len(rings) - 1):
        for i in range(n):
            m = (i + 1) % n
            a, b, c, e = rings[j][i], rings[j][m], rings[j + 1][m], rings[j + 1][i]
            if (i + j) % 2:
                face([a, b, c]), face([a, c, e])
            else:
                face([a, b, e]), face([b, c, e])
    face(list(reversed(rings[0])))
    for i in range(n):
        face([top[i], top[(i + 1) % n], apex])
    # collision: stacked boxes inside the rings (80 percent of the ring size)
    k.col = []
    bb = [(min(q.x for q in r), max(q.x for q in r), min(q.y for q in r), max(q.y for q in r), min(q.z for q in r)) for r in rings]
    r_ = len(rings) - 1
    cuts = [0, max(1, r_ // 3), max(2, 2 * r_ // 3), r_]
    for lo, hi in zip(cuts, cuts[1:]):
        a, b = bb[lo], bb[hi]
        xa, xb, ya, yb = max(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), min(a[3], b[3])
        za, zb = (0.0 if lo == 0 else a[4]), b[4]
        if xb - xa > 2 and yb - ya > 2 and zb - za > 1:
            k.col.append(box(f"rock {len(k.col) + 1}", [round((xb - xa) * 0.8, 2), round((yb - ya) * 0.8, 2), round(zb - za, 2)],
                             [round((xa + xb) / 2, 2), round((ya + yb) / 2, 2), round((za + zb) / 2, 2)]))
    return k


def build_massif_a(rng):
    """Broad foundation block with a wide, ridged shelf on top (other pieces sit on it)."""
    return rock_mass(rng, 48, 48, 48, [(0, 0.93), (0.14, 1.0), (0.4, 0.96), (0.66, 0.88), (0.86, 0.76), (1.0, 0.62)], lean=(0.08, -0.05), spurs=3, snow=0.5, pal=0, n=10, jag=0.17, zjag=0.09)


def build_massif_b(rng):
    """Rugged tapering block, leaning and jagged."""
    return rock_mass(rng, 48, 48, 48, [(0, 0.92), (0.18, 1.0), (0.46, 0.88), (0.74, 0.62), (1.0, 0.36)], lean=(-0.3, 0.14), spurs=3, jag=0.24, snow=0.42, pal=1, spur_amp=0.5, n=9, zjag=0.09)


def build_peak_a(rng):
    return rock_mass(rng, 48, 48, 48, [(0, 0.55), (0.14, 0.9), (0.38, 0.78), (0.6, 0.55), (0.82, 0.32), (1.0, 0.1)], lean=(0.1, 0.06), spurs=3, jag=0.14, zjag=0.05, snow=0.34, crest=0.0, pal=2, spur_amp=0.35, n=8)


def build_flank_a(rng):
    """Steep on the -x side (lean), a long gentle slope towards +x; broad base, flat-ish shelf on top."""
    return rock_mass(rng, 48, 48, 48, [(0, 0.96), (0.12, 1.02), (0.34, 0.9), (0.56, 0.78), (0.78, 0.62), (1.0, 0.46)], lean=(-0.5, 0.05), spurs=2, jag=0.16, snow=0.5, pal=0, drop=0.25, n=11, zjag=0.08)


def build_flank_b(rng):
    """Its own shape: broad shoulder with a terrace, ridge running front to back, steep rear face (not a mirror of flank-a)."""
    return rock_mass(rng, 48, 48, 48, [(0, 0.9), (0.1, 1.0), (0.26, 0.96), (0.4, 0.8), (0.56, 0.84), (0.78, 0.62), (1.0, 0.42)], lean=(0.1, 0.42), spurs=4, jag=0.18, snow=0.45, pal=1, drop=0.3, spur_amp=0.3, n=11, zjag=0.08)


def build_brow_a(rng):
    """Overhang: narrow base on rock, leans out to -y (towards the castle) so the upper rings hang over the base."""
    return rock_mass(rng, 48, 32, 32, [(0, 0.62), (0.2, 0.96), (0.45, 1.0), (0.7, 0.94), (0.9, 0.82), (1.0, 0.64)], lean=(0.0, -0.8), spurs=2, jag=0.14, snow=0.7, pal=2, snow_nz=0.5, n=10)


# ------------------------------------------------------------------ catalogue
def box(name, size, centre):
    return {"name": f"COL {name}", "module": "mesh", "fidelity": "Box", "sizeStuds": size, "centerStuds": centre}


WALL_COL = [box("wall", [16.0, 14.0, 28.0], [0, 1.0, 14.0]), box("parapet", [16.0, 1.8, 4.0], [0, -5.7, 30.0])]
TOWER_COL = [box("shaft", [16.0, 16.0, 39.0], [0, 0, 19.5]), box("roof", [11.0, 11.0, 9.0], [0, 0, 43.5])]
GATE_COL = [box("left pier", [16.0, 16.0, 32.0], [-24.0, 0, 16.0]), box("right pier", [16.0, 16.0, 32.0], [24.0, 0, 16.0]),
            box("lintel", [64.0, 16.0, 16.0], [0, 0, 40.0]), box("merlons", [64.0, 1.8, 3.6], [0, -5.8, 46.2])]
HALL_COL = [box("floor", [32.0, 32.0, 1.0], [0, 0, -0.5]), box("back wall", [32.0, 1.2, 24.0], [0, 15.4, 12.0]), box("ceiling", [32.0, 32.0, 2.0], [0, 0, 23.0]),
            box("left wall front", [1.2, 12.0, 22.0], [-15.4, -10.0, 11.0]), box("left wall back", [1.2, 12.0, 22.0], [-15.4, 10.0, 11.0]), box("left header", [1.2, 8.0, 10.0], [-15.4, 0, 17.0]),
            box("right wall front", [1.2, 12.0, 22.0], [15.4, -10.0, 11.0]), box("right wall back", [1.2, 12.0, 22.0], [15.4, 10.0, 11.0]), box("right header", [1.2, 8.0, 10.0], [15.4, 0, 17.0])] \
    + [box(f"column {i + 1}", [2.8, 2.8, 22.0], [x, y, 11.0]) for i, (x, y) in enumerate(((-8, -9), (8, -9), (-8, 8), (8, 8)))]

ASSETS = {
    "castle-wall-a": dict(fn=build_wall, seed=1301, cat="structure", sub="wall", grid="16-stud grid",
        summary="Toy peak castle wall A: 16 x 16 x 32 stud curtain wall of dressed grey masonry with a gold cornice, snow-capped crenellations, rock at the foot and three lit windows.",
        tags=["castle", "wall", "masonry", "battlements", "modular", "snow"], ground="flat castle platform; chains with other castle row pieces on the 16 stud grid",
        with_=["env-toypeak-castle-tower-a", "env-toypeak-gate-slot-a"], fit={"W": 16, "H": 32, "depth": 16, "backFaceY": 8, "seamFaces": ["x-", "x+"]},
        col=WALL_COL, colnote="body box to the wall walk (z 28) and a parapet strip; merlons, windows, rocks and snow are not collidable",
        bounds=((-8, -8, 0), (8, 8, 32.6))),
    "castle-tower-a": dict(fn=build_tower, seed=1302, cat="structure", sub="tower", grid="16-stud grid",
        summary="Toy peak castle tower A: 16 x 16 x 48 stud square tower with a navy hammer banner, lit windows, a gold string course, crenellations with snow and an eight-sided slate roof.",
        tags=["castle", "tower", "masonry", "banner", "battlements", "modular", "snow"], ground="flat castle platform; ends or corners the castle row",
        with_=["env-toypeak-castle-wall-a", "env-toypeak-gate-slot-a"], fit={"W": 16, "H": 48, "depth": 16, "backFaceY": 8, "seamFaces": ["x-", "x+"]},
        col=TOWER_COL, colnote="shaft box to the cornice (z 39) and a roof box; merlons, banner, windows, rocks and snow are not collidable",
        bounds=((-8, -8, 0), (8, 8, 48.2))),
    "gate-slot-a": dict(fn=build_gate_slot, seed=1303, cat="structure", sub="gate", grid="16-stud grid",
        summary="Toy peak gate slot A: 64 x 16 x 48 stud fortress front with an empty 32 x 32 stud slot at the bottom centre for a gate module, masonry piers with navy banners and rock at the foot, a rune lintel with the hammer shield, a lit gallery and snow-capped crenellations.",
        tags=["gate", "fortress", "castle", "slot", "masonry", "banner", "landmark", "modular", "snow"], ground="flat castle platform; the slot floor is the platform surface",
        with_=["env-toypeak-castle-wall-a", "env-toypeak-castle-tower-a", "env-toypeak-hall-bay-a"],
        fit={"W": 64, "H": 48, "depth": 16, "backFaceY": 8, "seamFaces": ["x-", "x+"],
             "slot": {"width": 32, "height": 32, "centre": [0, 0], "depth": "y -8 to +8", "note": "empty; a 32 x 32 gate module with a 14 x 18 opening goes in"}},
        col=GATE_COL, colnote="two pier boxes, a lintel box and a merlon strip; the slot between the piers stays free over the whole depth; banners, lanterns, windows, rocks and snow are not collidable",
        bounds=((-32, -8, 0), (32, 8, 48.6))),
    "hall-bay-a": dict(fn=build_hall, seed=1304, cat="structure", sub="interior", grid="16-stud grid",
        summary="Toy peak hall bay A: 32 x 32 x 24 stud hall of the mountain stronghold, open to the front, with a flagged floor and navy runner, four columns, a masonry back wall with an alcove and two banners, doorways in both side walls, a beamed ceiling and two braziers.",
        tags=["hall", "interior", "stronghold", "columns", "brazier", "banner", "modular"], ground="the floor top is the platform surface, z = 0 at the walking level; placed behind the facade from y = +8",
        with_=["env-toypeak-gate-slot-a", "env-toypeak-castle-wall-a"],
        fit={"W": 32, "H": 24, "depth": 32, "contactZ": 0, "floorSlab": 1.0, "openFront": {"y": -16, "clearHeight": 22},
             "doorways": {"width": 8, "height": 12, "walls": ["x-", "x+"]}, "backWallY": 15},
        col=HALL_COL, colnote="floor, back wall, ceiling, three boxes per side wall around the doorway and four column boxes; the doorway and the open front stay free; braziers, banners and beams are not collidable",
        bounds=((-16, -16, -1.0), (16, 16, 24.2))),
}
def rock_cfg(fn, seed, w, d, h, summary, tags, ground):
    return dict(fn=fn, seed=seed, cat="rock", sub="mountain", grid="16-stud grid", summary=summary, tags=["rock", "mountain", "snow", "modular", *tags], ground=ground,
                with_=["env-toypeak-castle-wall-a", "env-toypeak-gate-slot-a"],
                fit={"W": w, "H": h, "depth": d, "baseFlat": True, "embedMinStuds": 2,
                     "note": "flat base at z = 0: sink it at least 2 studs into the ground or into the piece below (the sample asserts it); snow is part of the mesh"},
                col=[], colnote="three stacked boxes inside the body (80 percent of the ring size), computed by the generator; snow and ridges are not collidable",
                bounds=((-w / 2, -d / 2, 0), (w / 2, d / 2, h)))


ASSETS.update({
    "massif-a": rock_cfg(build_massif_a, 1311, 48, 48, 48, "Toy peak massif A: 48 x 48 x 48 stud irregular faceted rock body with spurs, angled faces and a snow cap on its upward faces, flat base.",
                         ["massif"], "ground or the top of another rock piece; flat base"),
    "massif-b": rock_cfg(build_massif_b, 1312, 48, 48, 48, "Toy peak massif B: 48 x 48 x 48 stud rugged rock body, narrower and leaning, with jagged ridges and snow on its upward faces, flat base.",
                         ["massif"], "ground or the top of another rock piece; flat base"),
    "peak-a": rock_cfg(build_peak_a, 1313, 48, 48, 48, "Toy peak summit A: 48 x 48 x 48 stud pointed rock summit with three ridges and a snow cap that is part of the mesh, flat base.",
                       ["peak", "summit"], "top of massifs; flat base"),
    "flank-a": rock_cfg(build_flank_a, 1314, 48, 48, 48, "Toy peak flank A: 48 x 48 x 48 stud rock shoulder, steep on one side and sloping away on the other, snow on the upper faces, flat base.",
                        ["flank"], "ground beside the castle, steep side towards the castle; flat base"),
    "flank-b": rock_cfg(build_flank_b, 1315, 48, 48, 48, "Toy peak flank B: 48 x 48 x 48 stud rock shoulder with a terrace and a ridge running front to back; its own mesh, not a mirror of flank A, flat base.",
                        ["flank"], "ground beside the castle; flat base"),
    "brow-a": rock_cfg(build_brow_a, 1316, 48, 32, 32, "Toy peak brow A: 48 x 32 x 32 stud rock overhang that leans out to the front over a flat base, snow on top.",
                       ["brow", "overhang"], "rests on flanks or is embedded sideways, above the upper castle tier; the overhang points to -Y"),
})
ASSETS = {f"env-toypeak-{key}": cfg for key, cfg in ASSETS.items()}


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


def all_points(kit):
    return [q for part in (kit.body, kit.trim, kit.neon) for pts, _ in part.faces for q in pts]


def check_fit(aid, kit, cfg):
    """Footprint and flat back face; the opening of the slot and the open front of the hall are asserted against the mesh."""
    lo, hi = cfg["bounds"]
    pts = all_points(kit)
    for i in range(3):
        a, b = min(q[i] for q in pts), max(q[i] for q in pts)
        if a < lo[i] - 1e-3 or b > hi[i] + 1e-3:
            raise SystemExit(f"{aid}: axis {i} spans {a:.3f}..{b:.3f}, outside the module box {lo[i]}..{hi[i]}")
    fit = cfg["fit"]
    if "backFaceY" in fit:
        back = [q for q in pts if abs(q.y - BACK) < 1e-4]
        if not back:
            raise SystemExit(f"{aid}: no vertex on the flat back face y = +8")
    if "slot" in fit:
        hw, hz = fit["slot"]["width"] / 2 - 0.02, fit["slot"]["height"] - 0.02
        for part in (kit.body, kit.trim, kit.neon):
            for poly, _ in part.faces:
                for q in [*poly, *((a + b) / 2 for a, b in zip(poly, poly[1:] + poly[:1])), sum(poly, Vector()) / len(poly)]:
                    if 1e-3 < q.z < hz and abs(q.x) < hw and abs(q.y) < 7.99:
                        raise SystemExit(f"{aid}: geometry at {tuple(q)} inside the clear slot")
    if "openFront" in fit:
        for part in (kit.body, kit.trim, kit.neon):
            for poly, _ in part.faces:
                for q in [*poly, sum(poly, Vector()) / len(poly)]:
                    if q.y < -15.99 and abs(q.x) < 14.9 and 0.15 < q.z < fit["openFront"]["clearHeight"] - 0.05:
                        raise SystemExit(f"{aid}: geometry at {tuple(q)} closes the open front")
        for s in (-1, 1):                                                      # doorway: nothing across x = +-15.5, y -3.9..3.9, z < 11.9
            for part in (kit.body, kit.trim, kit.neon):
                for poly, _ in part.faces:
                    for q in [*poly, sum(poly, Vector()) / len(poly)]:
                        if abs(q.x - s * 15.5) < 0.6 and abs(q.y) < 3.9 and 0.15 < q.z < 11.9:
                            raise SystemExit(f"{aid}: geometry at {tuple(q)} blocks the doorway")


def spec_for(aid, cfg, kit, objs):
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
    if max(dims) > 64.0 + 1e-3:
        raise SystemExit(f"{aid}: extent {dims} is above 64 studs")
    if lo.z < -1e-4 and "contactZ" not in cfg["fit"]:
        raise SystemExit(f"{aid}: reaches below the ground ({lo.z})")
    fit = dict(cfg["fit"], grid=cfg["grid"])
    licence = "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed"
    return {
        "id": aid, "category": "environment", "subcategory": cfg["sub"], "realm": "dwarf", "description": cfg["summary"],
        "maxTriangles": MESH_CAP * len(modules), "maxTrianglesPerMesh": MESH_CAP, "budgetBasis": "at most 3000 triangles per mesh (task brief); larger assets are split into meshes with one common origin",
        "dimensions": dims, "boundsStuds": {"min": [round(v, 3) for v in lo], "max": [round(v, 3) for v in hi]},
        "units": "studs (1 Blender unit = 1 stud; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer reads 1 file unit as 1 stud.",
        "scale": {"authoredIn": "studs", "scaledByOnSave": 1.0},
        "pivot": "x = 0, y = 0 at the walking level z = 0; the floor slab hangs below it" if "contactZ" in cfg["fit"] else "bottom centre of the footprint (x = 0, y = 0, z = 0)",
        "front": "-Y in Blender (+Z in glTF); static geometry, anchored",
        "streaming": "extent <= 64 studs (checked at generation); the gate slot is exactly 64 wide by design",
        "fit": fit, "modules": modules, "collision": {"export": None, "proxies": getattr(kit, "col", None) or cfg["col"], "note": cfg["colnote"] + "; proxies are to be built in Studio, no collision GLB is exported"},
        "lights": kit.lights, "materials": sorted({m for q in modules for m in q["materials"]}),
        "textures": {"convention": "none: white material, colour as the vertex attribute Col (sRGB, written as COLOR_0)",
                     "vertexColour": "Col (corner domain): palette colour x baked light from the face normal x stone tint, plus a baked warm tint next to lanterns and fires",
                     "alpha": "none", "provenance": "procedural: tools/gen/toy_peak_landscape.py from fixed seeds; the private concept pictures were looked at only, nothing traced, copied or embedded",
                     "license": licence, "studioStatus": "not uploaded; vertex-colour use in Studio unverified"},
        "source": f"assets/source/{aid}.blend", "generator": "tools/gen/toy_peak_landscape.py", "provenance": "procedural (generated from code; no third-party meshes or textures)", "license": licence,
        "reuseDecision": "geometry helpers and the vertex-colour technique of tools/gen/toy_nature.py are imported; masonry, banner, window and snow builders adapted from the toy dwarf landscape kit; no external asset or dependency",
        "approval": "preview candidate - not imported, not uploaded, not checked in Roblox Studio",
        "notes": "First slice of the castle in the mountain, for the owner's design review; see docs/maps/DWARF-PEAK-CASTLE.md.",
    }


def sidecar_for(aid, cfg):
    return {
        "id": aid, "summary": cfg["summary"], "category": cfg["cat"], "realms": ["dwarf"], "tags": ["toy", "dwarf", "peak", *cfg["tags"]], "ids": [],
        "placement": {"ground": cfg["ground"], "maxSlopeDeg": 0, "clearanceStuds": 0, "goesWith": cfg["with_"]},
        "notes": "Own work (procedural, tools/gen/toy_peak_landscape.py; look, fit and collision in the spec, rules in docs/maps/DWARF-PEAK-CASTLE.md). Renders (front, side, rear, three-quarter, coloured with the vertex colours) reviewed by the implementing agent on 2026-12-28; owner review pending. Not uploaded, not imported, not verified in Studio.",
    }


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(ASSETS))
        return
    for aid in argv[argv.index("--only") + 1].split(",") if "--only" in argv else ASSETS:
        cfg = ASSETS[aid]
        kit = cfg["fn"](random.Random(cfg["seed"]))
        check_fit(aid, kit, cfg)
        objs = emit(kit, aid)
        spec = spec_for(aid, cfg, kit, objs)
        bpy.ops.wm.save_as_mainfile(filepath=str(REPO / "assets" / "source" / f"{aid}.blend"))
        tn.write_json(REPO / "assets" / "specs" / f"{aid}.json", spec)
        tn.write_json(REPO / "assets" / "catalog" / "models" / f"{aid}.json", sidecar_for(aid, cfg))
        print(aid, [m["triangles"] for m in spec["modules"]], spec["boundsStuds"])


if __name__ == "__main__":
    main()
