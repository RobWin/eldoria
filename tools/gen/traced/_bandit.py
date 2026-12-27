"""Shared helpers of the bandit weapons (Blender's bundled Python only; the leading underscore keeps the driver from
treating this file as a weapon). Original designs in the traced, painted toy style: chunky shapes, vertex-colour
gradients, no textures. Trace units are millimetres about the grip origin (see _blade4.py), so a CONFIG with
V_END = ymin * 1000 and V_TIP = ytip * 1000 maps one unit to exactly 1 mm.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

PROVENANCE = ("original design in the owner-accepted traced toy style (chunky, painted vertex-colour gradients); "
              "not redrawn after any design sheet, no sheet was consulted for its shape")

STEEL = [(0.0, "#1E262C"), (0.25, "#4A5862"), (0.5, "#7E8E99"), (0.75, "#B6C3CB"), (1.0, "#F0F5F7")]
DULL = [(0.0, "#201E1C"), (0.25, "#4C4944"), (0.5, "#7C776E"), (0.75, "#ABA698"), (1.0, "#DAD4C2")]
BRASS = [(0.0, "#3A2008"), (0.25, "#7A4A12"), (0.5, "#B98022"), (0.75, "#E4B848"), (1.0, "#FBEBA0")]
WOOD = [(0.0, "#241206"), (0.25, "#4A2A12"), (0.5, "#7A4A22"), (0.75, "#A8703A"), (1.0, "#D0A068")]
PALE_WOOD = [(0.0, "#3A2A16"), (0.3, "#6E5230"), (0.6, "#A88A58"), (0.85, "#D2B882"), (1.0, "#EBD9AE")]
LEATHER = [(0.0, "#1E1008"), (0.3, "#3E2412"), (0.6, "#66401E"), (0.85, "#8E5E30"), (1.0, "#B28650")]
BONE = [(0.0, "#4A3E2C"), (0.3, "#8A7A5A"), (0.6, "#C8B890"), (0.85, "#E6DABA"), (1.0, "#F8F0DA")]
CLOTH = [(0.0, "#3A0C0C"), (0.3, "#7A1C1A"), (0.6, "#B02E26"), (0.85, "#D8584A"), (1.0, "#F08C76")]

clamp = K.clamp
hn = K.hn


def banded(r, v_hi, v_lo, step, r_end=None, groove=1):
    """Profile of a wrapped grip from v_hi down to v_lo: ring every `step`, every second ring is a binding groove
    (tone 1 sinks the ring with lathe(..., groove=)). r_end narrows both ends."""
    r_end = r if r_end is None else r_end
    out, v, k = [(r_end, v_hi, 0)], v_hi - step / 2, 0
    while v > v_lo + step / 2:
        out.append((r, v, groove if k % 2 else 0))
        v -= step
        k += 1
    out.append((r_end, v_lo, 0))
    return out


def lathe2(p, name, profile, colour, sides=12, flat=1.0, wobble=None, smooth=True):
    """Surface of revolution about the blade axis with optional per-direction radius: profile [(r, v, tone)],
    colour(u, v, tone, k) -> sRGB, wobble(k, v) -> radius factor (flutes, bark knots). A first or last radius of 0 closes
    in a single apex vertex instead of a cap. Returns the rings."""
    rings, faces = [], []
    for pi, (r, v, tone) in enumerate(profile):
        if r <= 0:
            rings.append([p.v(0, v, 0, colour(0.0, v, tone, 0), f"{name}.apex{pi}")])
            continue
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            rr = r * (wobble(k, v) if wobble else 1.0)
            u = math.sin(a)
            ring.append(p.v(rr * u, v, rr * flat * math.cos(a), colour(u, v, tone, k), f"{name}.{k}@{pi}"))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        if len(a) == 1:
            faces += [p.f(b[(i + 1) % sides], b[i], a[0], smooth=smooth) for i in range(sides)]
        elif len(b) == 1:
            faces += [p.f(a[i], a[(i + 1) % sides], b[0], smooth=smooth) for i in range(sides)]
        else:
            faces += p.grid([a, b], closed=True, smooth=smooth)
    for end in (rings[0], rings[-1]):
        if len(end) > 1:
            faces.append(p.f(*end))
    p.finish(faces)
    return rings


def prism(p, pts, theta, half_t, colour, name):
    """Flat convex plate extruded to +/- half_t. pts = [(s, v)] outline (s along the direction at angle theta in the u/x
    plane, 0 = along the width u, pi/2 = toward the viewer x), colour(s, v, side) -> sRGB."""
    d = (math.cos(theta), math.sin(theta))
    n = (-math.sin(theta), math.cos(theta))
    faces, sides = [], []
    for side in (1, -1):
        ring = [p.v(s * d[0] + side * half_t * n[0], v, s * d[1] + side * half_t * n[1], colour(s, v, side),
                    f"{name}.{side}.{i}") for i, (s, v) in enumerate(pts)]
        sides.append(ring)
    faces.append(p.f(*sides[0]))
    faces.append(p.f(*sides[1][::-1]))
    m = len(pts)
    for i in range(m):
        j = (i + 1) % m
        faces.append(p.f(sides[0][i], sides[1][i], sides[1][j], sides[0][j]))
    p.finish(faces)


def box(p, u0, u1, v0, v1, h, colour, name, bevel=0.0):
    """Block |x| <= h, optionally with chamfered u-v corners; colour(u, v, side)."""
    b = bevel
    pts = [(u0 + b, v0), (u1 - b, v0), (u1, v0 + b), (u1, v1 - b), (u1 - b, v1), (u0 + b, v1), (u0, v1 - b), (u0, v0 + b)]
    if not b:
        pts = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
    prism(p, pts, 0.0, h, colour, name)


def rivet(p, c, x0, r, col_base, col_top, name, sides=(1, -1)):
    """Small round-headed rivet on the faces x = +/- x0."""
    K.pyramid(p, c, r, r, x0, x0 + r * 0.8, col_base, col_top, name, sides)


def metal_col(metal, tone, lit=0.0):
    return ramp(metal, clamp(tone + lit))


def extent(length_studs, grip_studs):
    """(ymin, ytip) in metres of a WeaponDefs row: y_extent = (-(L/2 - g) * 0.28, (L/2 + g) * 0.28)."""
    return (round(-(length_studs / 2 - grip_studs) * 0.28, 5), round((length_studs / 2 + grip_studs) * 0.28, 5))
