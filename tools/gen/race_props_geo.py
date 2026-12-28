"""Race-neutral container geometry for the race props (tools/gen/race_props*.py): stave barrel, plank lid disc, arched chest lid, clay jar, plank box.
Blender-embedded Python only. Every function takes the target Part and the palettes as arguments, so a dwarf or an elf file reuses it with its own colours.

Primitives and Part come read-only from toy_orc_landscape_geo.py. Authored in studs, z up, front = -Y; a function never decides where a hinge is: the item file
passes the hinge in and builds the moving part as its own Part.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_orc_landscape_geo import TAU, V, T, Rz, mul  # noqa: E402


def _ring(n, r, z, phase=0.0):
    return [V((math.cos(phase + TAU * i / n) * r, math.sin(phase + TAU * i / n) * r, z)) for i in range(n)]


def barrel_radius(profile, z01):
    """Radius factor of a barrel profile ((q, z01), ...) at the height fraction z01."""
    for (q0, z0), (q1, z1) in zip(profile, profile[1:]):
        if z0 <= z01 <= z1:
            return q0 + (q1 - q0) * (z01 - z0) / max(1e-9, z1 - z0)
    return profile[-1][0]


PROFILE = ((0.80, 0.0), (0.95, 0.20), (1.0, 0.5), (0.95, 0.80), (0.80, 1.0))


def stave_barrel(p, r, h, pal, hoops, hoop_cols, staves=12, profile=PROFILE, open_top=False, rim=0.17, depth=0.55, inner=None, floor=None, head=None, seed_tint=0.10):
    """Stave barrel standing on z = 0 (axis z). hoops: heights as fractions of h; hoop_cols: a colour per hoop.
    open_top: a thick rim, an inner wall `depth` deep and a dark floor (the lid is a separate Part); otherwise a plain head disc `head` closes it."""
    n = staves
    tn = [p.pick(pal, seed_tint) for _ in range(n)]
    pt = lambda i, q, z: V((math.cos(TAU * i / n) * r * q, math.sin(TAU * i / n) * r * q, z * h))  # noqa: E731
    out = lambda i: V((math.cos(TAU * (i + 0.5) / n), math.sin(TAU * (i + 0.5) / n), 0))           # noqa: E731
    for (q0, z0), (q1, z1) in zip(profile, profile[1:]):
        for i in range(n):
            p.poly([pt(i, q0, z0), pt(i + 1, q0, z0), pt(i + 1, q1, z1), pt(i, q1, z1)], tn[i], out(i))
    qt = profile[-1][0]
    for z, k in zip(hoops, hoop_cols):
        q = barrel_radius(profile, z) * 0.995
        loop = [(math.cos(TAU * i / n) * r * q, math.sin(TAU * i / n) * r * q) for i in range(n)]
        p.band(T(0, 0, z * h), loop, 1, th=0.15, h=0.34, col=k)
    p.poly([pt(i, profile[0][0], 0) for i in range(n)], mul(pal[0], 0.5), (0, 0, -1))
    if open_top:
        qi = qt - rim / r
        for i in range(n):
            p.poly([pt(i, qt, 1), pt(i + 1, qt, 1), pt(i + 1, qi, 1), pt(i, qi, 1)], mul(tn[i], 1.18), (0, 0, 1))
            lo = lambda j: V((math.cos(TAU * j / n) * r * qi, math.sin(TAU * j / n) * r * qi, h - depth))  # noqa: E731
            p.poly([pt(i, qi, 1), pt(i + 1, qi, 1), lo(i + 1), lo(i)], mul(inner or tn[i], 0.62), -out(i))
        p.poly([V((math.cos(TAU * i / n) * r * qi, math.sin(TAU * i / n) * r * qi, h - depth)) for i in range(n)], floor or mul(pal[0], 0.35), (0, 0, 1))
    else:
        p.poly([pt(i, qt, 1) for i in range(n)], head or mul(pal[0], 1.1), (0, 0, 1))


def _clip(poly, xa, xb):
    """Sutherland-Hodgman clip of a 2D polygon to xa <= x <= xb."""
    def cut(pts, inside, cross):
        out = []
        for i, a in enumerate(pts):
            b = pts[(i + 1) % len(pts)]
            ia, ib = inside(a), inside(b)
            if ia:
                out.append(a)
            if ia != ib:
                out.append(cross(a, b))
        return out
    def cx(x):
        return lambda a, b: (x, a[1] + (b[1] - a[1]) * (x - a[0]) / (b[0] - a[0]))
    poly = cut(poly, lambda a: a[0] >= xa, cx(xa))
    return cut(poly, lambda a: a[0] <= xb, cx(xb)) if poly else []


def lid_disc(p, r, th, planks, pal, under, n=40, batten=None, jit=0.02):
    """Round plank lid with its underside at z = 0 and its top at z = th (axis z). Planks run along x. under: colour of the underside.
    batten: (colour, half length across) adds two cross battens below the underside, which sit inside a barrel mouth."""
    ring = [(math.cos(TAU * i / n) * r, math.sin(TAU * i / n) * r) for i in range(n)]
    xs = [-r + 2 * r * i / planks for i in range(planks + 1)]
    for k in range(planks):
        col = p.pick(pal, 0.10)
        top = th + p.rng.uniform(-jit, jit)
        strip = _clip(ring, xs[k] + 0.03, xs[k + 1] - 0.03)
        if len(strip) >= 3:
            p.poly([V((x, y, top)) for x, y in strip], col, (0, 0, 1))
    for i in range(n):
        j = (i + 1) % n
        (xa, ya), (xb, yb) = ring[i], ring[j]
        c = pal[(i // 3) % len(pal)]
        p.poly([V((xa, ya, 0)), V((xb, yb, 0)), V((xb, yb, th)), V((xa, ya, th))], mul(c, 0.82), (xa + xb, ya + yb, 0))
    p.poly([V((x, y, 0)) for x, y in ring], under, (0, 0, -1))
    if batten:
        col, half = batten
        for y in (-0.55 * r, 0.55 * r):
            p.cb((0, y, -0.06), (2 * half, 0.34, 0.14), [col], b=0.04)


def arched_lid(p, w, d, hw, rise, staves, pal, under, y_back=None, seed_tint=0.10):
    """Chest lid with its underside at z = 0: straight walls `hw` high at front and back and a round arch rising by `rise`. Spans x -w/2..w/2, y -d/2..d/2
    (y_back overrides the back edge). Returns the profile [(y, z), ...] from back to front, so straps and clasps follow the same curve."""
    yb, yf = (d / 2 if y_back is None else y_back), -d / 2
    arc = 9
    prof = [(yb, 0.0), (yb, hw)]
    for i in range(1, arc):
        t = i / arc
        prof.append((yb + (yf - yb) * t, hw + rise * math.sin(math.pi * t) ** 0.85))
    prof += [(yf, hw), (yf, 0.0)]
    x0, x1 = -w / 2, w / 2
    cen = V((0, (yb + yf) / 2, 0))
    for i, ((ya, za), (yc, zc)) in enumerate(zip(prof, prof[1:])):
        if abs(zc - za) < 1e-6 and abs(yc - ya) < 1e-6:
            continue
        col = p.pick(pal, seed_tint)
        mid = V((0, (ya + yc) / 2, (za + zc) / 2))
        out = V((0, (zc - za), -(yc - ya)))                                       # perpendicular to the segment in y-z
        if out.dot(mid - cen) < 0:
            out = -out
        p.poly([V((x0, ya, za)), V((x1, ya, za)), V((x1, yc, zc)), V((x0, yc, zc))], col, out)
    p.poly([V((x0, yb, 0)), V((x1, yb, 0)), V((x1, yf, 0)), V((x0, yf, 0))], under, (0, 0, -1))
    for x, sg in ((x0, -1), (x1, 1)):
        p.poly([V((x, y, z)) for y, z in prof], mul(pal[0], 0.78), (sg, 0, 0))
    return prof


def along_profile(prof, x, w, th, z_off=0.0, first=1):
    """Segments of a lid profile for a strap of width w at x: [(centre, length, angle degrees about x)], offset outward by th (above the arch)."""
    out = []
    pts = prof[first:]
    for (ya, za), (yb, zb) in zip(pts, pts[1:]):
        dy, dz = yb - ya, zb - za
        ln = math.hypot(dy, dz)
        nrm = V((0, dz, -dy)) / ln
        if nrm.z < 0:
            nrm = -nrm
        mid = V((x, (ya + yb) / 2, (za + zb) / 2 + z_off)) + nrm * th
        out.append((mid, ln, math.degrees(math.atan2(dz, dy))))
    return out


def jar(p, c, r, h, pal, lid=None, band=None, neck=0.62, n=9, yaw=0.0):
    """Squat clay jar standing on c: a rounded belly, a narrow neck and a flat lip, optional lid disc colour and rope band colour."""
    prof = [(0.70, 0.0), (1.0, 0.22), (1.04, 0.45), (0.86, 0.68), (neck, 0.82), (neck * 1.18, 0.92), (neck * 1.18, 1.0)]
    col = p.pick(pal, 0.05)
    ph = [p.rng.uniform(0.97, 1.03) for _ in range(n)]
    with p.at(T(*c) @ Rz(yaw)):
        rs = [[V((math.cos(TAU * i / n) * r * q * ph[i], math.sin(TAU * i / n) * r * q * ph[i], z * h)) for i in range(n)] for q, z in prof]
        for a, b in zip(rs, rs[1:]):
            for i in range(n):
                j = (i + 1) % n
                o = (a[i] + a[j]) / 2
                p.poly([a[i], a[j], b[j], b[i]], mul(col, (0.92, 1.0, 1.07)[i % 3]), V((o.x, o.y, 0.1)))
        top = rs[-1]
        if lid is not None:
            p.poly([q + V((0, 0, 0.05)) for q in top], lid, (0, 0, 1))
        else:
            p.poly(top, mul(col, 0.3), (0, 0, 1))
        p.poly(rs[0], mul(col, 0.5), (0, 0, -1))
        if band is not None:
            loop = [(q.x * 1.04, q.y * 1.04) for q in rs[4]]
            p.band(T(0, 0, prof[4][1] * h), loop, 1, th=0.07, h=0.17, col=band)
