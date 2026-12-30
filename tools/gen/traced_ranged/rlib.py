"""Geometry kit, raw-frame helpers, wiring formulas and gates of the traced toy bows and crossbows (Blender's bundled
Python only, PYTHONDONTWRITEBYTECODE=1). Reuses Painter, lathe, build_blend, export_fbx and colour_gate of
tools/gen/traced_lib.py and changes nothing in it (no new part tags: blade = limbs / prod, guard = bindings, shelf, lock,
grip = wrap and stock, pommel = butt plate and stirrup).

All shapes are written in the RAW FBX frame in millimetres about the grip origin:
  bows       X lateral (arrow shelf on -X), Y depth (string and belly on -Y, arrow flies toward +Y), Z limb axis (upper tip +Z)
  crossbows  X prod axis, Y up (flight groove on +Y), Z stock axis (muzzle +Z, butt -Z)
`V` maps a raw point to the trace frame of the Painter: vertex (x, v, -u) with u = -rawY, v = rawZ, x = -rawX, which the
export recipe of traced_lib (rotate 180 degrees about Z, Y-up axis conversion) turns back into the raw FBX axes.
"""

import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE.parent / "traced"))
import _bandit as B  # noqa: E402  (ramps, hn, banded)
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

STUD_MM = 280.0
clamp, hn = B.clamp, B.hn


# ================================================================ vectors and colour
def add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def mul(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def norm(a):
    n = math.sqrt(dot(a, a)) or 1.0
    return (a[0] / n, a[1] / n, a[2] / n)


LIGHT = norm((-0.45, -0.5, 0.74))  # painted light: from the visible rest side, the belly and above


def shade(stops, d, base=0.5, k=0.42, along=0.0, noise=0.0, key=0.0):
    """Painted gradient colour: ramp position from the surface direction d against LIGHT, plus a slow term and blotches."""
    t = base + k * dot(d, LIGHT) + along
    if noise:
        t += noise * (hn(key, key * 1.7 + 3.1, 5.0) - 0.5) * 2
    return ramp(stops, clamp(t))


def V(p, c, col, stop):
    return p.v(-c[1], c[2], -c[0], col, stop)


def raw_of(co):
    """Raw point (mm) of a Painter vertex (trace units are millimetres): co = (x, v, -u)."""
    return (-co.x, co.z, co.y)


# ================================================================ curves
def densify(pts, n):
    """Catmull-Rom through all control tuples (any length), n points per segment; the controls are kept exactly."""
    if n <= 1:
        return list(pts)
    P = [pts[0]] + list(pts) + [pts[-1]]
    out = []
    for i in range(len(pts) - 1):
        p0, p1, p2, p3 = P[i], P[i + 1], P[i + 2], P[i + 3]
        for j in range(n):
            t = j / n
            out.append(tuple(0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3)
                             for a, b, c, d in zip(p0, p1, p2, p3)))
    out.append(tuple(pts[-1]))
    return out


def mirror_z(pts):
    """Mirror of a limb path about z = 0, ordered so that z still increases along the path."""
    return [(x, y, -z, ra, rn) for x, y, z, ra, rn in reversed(pts)]


def at(pts, z):
    """Linear interpolation of a z-increasing list of (x, y, z, ra, rn) at height z."""
    for a, b in zip(pts, pts[1:]):
        if a[2] <= z <= b[2]:
            t = 0.0 if b[2] == a[2] else (z - a[2]) / (b[2] - a[2])
            return tuple(u + (w - u) * t for u, w in zip(a, b))
    raise ValueError(z)


def between(pts, z0, z1, grow=0.0, ends=0.0, step=5.0, ridge=0.9):
    """A binding: part of a limb path from z0 to z1 sampled every `step` mm, ra and rn enlarged by `grow` (the two end
    stations by `ends` less); every second station is `ridge` larger, so the turns of a wrap show."""
    n = max(2, round((z1 - z0) / step))
    out = []
    for i in range(n + 1):
        x, y, z, ra, rn = at(pts, z0 + (z1 - z0) * i / n)
        g = grow - (ends if i in (0, n) else 0.0) + (ridge if i % 2 == 0 and i not in (0, n) else 0.0)
        out.append((x, y, z, ra + g, rn + g))
    return out


# ================================================================ solids
def sweep(p, name, pts, colour, sides=8, axis=(1.0, 0.0, 0.0), closed=False, caps=True, smooth=True):
    """Elliptic tube along the path pts = [(x, y, z, ra, rn)] (raw mm). Semi-axis ra lies along `axis` (made
    perpendicular to the path), rn along N = tangent x axis. colour(pos, outward_dir, station, k) -> sRGB.
    Vertex k = 3 * sides / 4 is the pole on -N. Returns the rings."""
    n, rings = len(pts), []
    for i, (x, y, z, ra, rn) in enumerate(pts):
        a = pts[(i - 1) % n] if closed else pts[max(i - 1, 0)]
        b = pts[(i + 1) % n] if closed else pts[min(i + 1, n - 1)]
        t = norm(sub(b[:3], a[:3]))
        nn = norm(cross(t, axis))
        aa = norm(cross(nn, t))
        ring = []
        for k in range(sides):
            ang = 2 * math.pi * k / sides
            ca, sa = math.cos(ang), math.sin(ang)
            d = add(mul(aa, ca), mul(nn, sa))
            pos = add((x, y, z), add(mul(aa, ra * ca), mul(nn, rn * sa)))
            ring.append(V(p, pos, colour(pos, d, i, k), f"{name}.{i}.{k}"))
        rings.append(ring)
    faces = p.grid(rings + [rings[0]] if closed else rings, closed=True, smooth=smooth)
    if caps and not closed:
        faces.append(p.f(*rings[0][::-1]))
        faces.append(p.f(*rings[-1]))
    p.finish(faces)
    return rings


def loft(p, name, rings3, colour, caps=True, smooth=False):
    """Skin over closed rings of raw points (same count each). colour(pos, outward_dir, ring, k) -> sRGB."""
    rings = []
    for i, pts in enumerate(rings3):
        cen = mul(tuple(map(sum, zip(*pts))), 1.0 / len(pts))
        rings.append([V(p, q, colour(q, norm(sub(q, cen)) if sub(q, cen) != (0, 0, 0) else (0, 0, 1), i, k), f"{name}.{i}.{k}")
                      for k, q in enumerate(pts)])
    faces = p.grid(rings, closed=True, smooth=smooth)
    if caps:
        faces.append(p.f(*rings[0][::-1]))
        faces.append(p.f(*rings[-1]))
    p.finish(faces)
    return rings


def rbox(z, x0, x1, y0, y1, ch=0.0):
    """Ring of a (chamfered) rectangle at height z along Z, counter-clockwise seen from +Z."""
    if ch <= 0:
        return [(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)]
    return [(x0 + ch, y0, z), (x1 - ch, y0, z), (x1, y0 + ch, z), (x1, y1 - ch, z), (x1 - ch, y1, z), (x0 + ch, y1, z),
            (x0, y1 - ch, z), (x0, y0 + ch, z)]


def block(p, name, x0, x1, y0, y1, z0, z1, colour, ch=0.0):
    return loft(p, name, [rbox(z0, x0, x1, y0, y1, ch), rbox(z1, x0, x1, y0, y1, ch)], colour)


def stock(p, name, secs, colour):
    """secs = [(z, x0, x1, y0, y1, chamfer)] lofted along Z."""
    return loft(p, name, [rbox(z, x0, x1, y0, y1, ch) for z, x0, x1, y0, y1, ch in secs], colour)


def extrude(p, name, outline, plane, lo, hi, colour):
    """Convex outline extruded: plane 'yz' outline (y, z) between x = lo..hi; 'xz' outline (x, z) between y; 'xy' (x, y) between z."""
    def pt(o, w):
        return {"yz": (w, o[0], o[1]), "xz": (o[0], w, o[1]), "xy": (o[0], o[1], w)}[plane]
    return loft(p, name, [[pt(o, lo) for o in outline], [pt(o, hi) for o in outline]], colour)


def wedge_blocks(p, name, boxes, colour):
    for i, b in enumerate(boxes):
        block(p, f"{name}{i}", *b, colour)


# ================================================================ spec numbers (wiring formulas)
def bow_entry(lo, hi, zs, ys):
    """CodeWeaponMeshes entry numbers of a bow from the raw FBX bbox (cm) and the string points (mm: |z| = zs, y = ys).
    Mesh part CFrame = Handle * fromMatrix(position, (-1,0,0), (0,0,-1), (0,-1,0)) and a MeshPart pivots on its bbox centre,
    so the grip (raw origin) is the Handle centre when position = (cx, cz, -cy) in studs of the raw bbox centre."""
    c = [(a + b) / 2 / 28.0 for a, b in zip(lo, hi)]
    size = [(b - a) / 28.0 for a, b in zip(lo, hi)]
    return {"size": {"x": round(size[0], 4), "y": round(size[1], 4), "z": round(size[2], 4)},
            "expectedMeshSize": {"x": round(hi[0] - lo[0], 4), "y": round(hi[1] - lo[1], 4), "z": round(hi[2] - lo[2], 4)},
            "position": {"x": round(c[0] + 0.0, 4), "y": round(c[2] + 0.0, 4), "z": round(-c[1] + 0.0, 4)},
            "stringZ": round(-ys / STUD_MM, 4), "stringLength": round(2 * zs / STUD_MM, 4)}


def crossbow_entry(lo, hi):
    """gripPosY / gripPosZ of a crossbow from the raw FBX bbox (cm): the grip (raw origin) in Roblox part axes (y same,
    z = -rawZ) relative to the bbox centre."""
    c = [(a + b) / 2 / 28.0 for a, b in zip(lo, hi)]
    size = [(b - a) / 28.0 for a, b in zip(lo, hi)]
    return {"size": {"x": round(size[0], 4), "y": round(size[1], 4), "z": round(size[2], 4)},
            "expectedMeshSize": {"x": round(hi[0] - lo[0], 4), "y": round(hi[1] - lo[1], 4), "z": round(hi[2] - lo[2], 4)},
            "gripPosY": round(-c[1] + 0.0, 3), "gripPosZ": round(c[2] + 0.0, 3)}


def raw_vertices(fbx):
    """Vertices (cm) of the first geometry of an FBX file."""
    from io_scene_fbx import parse_fbx
    tree, _ = parse_fbx.parse(str(fbx))
    objects = next(e for e in tree.elems if e.id == b"Objects")
    geom = next(e for e in objects.elems if e.id == b"Geometry")
    raw = list(next(e for e in geom.elems if e.id == b"Vertices").props[0])
    return [(raw[i], raw[i + 1], raw[i + 2]) for i in range(0, len(raw), 3)]


def nearest(points, q):
    return min(math.dist(pt, q) for pt in points)
