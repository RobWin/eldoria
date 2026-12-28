"""Pure-Python height field of the RobelioR volcano sample cone (no Blender needed, unit-testable).

World frame of the cone: axis at x = y = 0, z up, studs. Front (path side) is -Y (270 degrees).
The surface is a height field z = surf(r, theta): cone profile + 120-degree periodic basalt ridges/gullies/ledges,
three lava river grooves (90, 210, 330 degrees), a crater with overflow notches, and one switchback path bench
in the 120-degree sector between the rivers at 210 and 330 degrees. Everything is a global function of the
position, so neighbouring ring sectors and ring seams match by construction.
"""
from __future__ import annotations

import math

DEG = math.pi / 180.0
RING_R = [144.0, 112.0, 82.0, 56.0, 34.0]      # ring boundaries A (144-112), B, C, D (56-34)
Z_TOP = 144.0
R_FOOT = 144.0
R_RIM_OUT = 34.0
RIVERS = (90.0, 210.0, 330.0)
STEP_DEG = 1.5                                 # global angular node step (every sector edge is a multiple)
Z_MIN = 1.0
HB = 7.5                                       # path bench half width (15 studs)
WALL_UP, WALL_DN = 4.5, 4.0                    # cut wall / retaining wall slopes (rise per stud)


def ss(a, b, x):
    """smoothstep from a (0) to b (1); a > b allowed"""
    t = (x - a) / (b - a)
    t = 0.0 if t < 0 else 1.0 if t > 1 else t
    return t * t * (3 - 2 * t)


def angdiff(a, b):
    d = (a - b + 180.0) % 360.0 - 180.0
    return d


def base_cone(r):
    if r >= R_FOOT:
        return 0.0
    t = min(1.0, (R_FOOT - r) / (R_FOOT - R_RIM_OUT))
    return Z_TOP * t


def hw(r):
    """lava river half width: 4.4 at the crater, 11.2 at the foot (broad rivers)"""
    return 4.4 + 6.8 * (max(34.0, min(144.0, r)) - 34.0) / 110.0


def ell(r):
    """lateral meander (studs) of the river centre line, a function of r only (same for the three rivers)"""
    return 3.4 * math.sin(r / 11.0 + 0.7) + 1.6 * math.sin(r / 4.7 + 2.0)


def ds_braid(r, lo, hi, amp):
    return amp * math.sin(math.pi * (r - lo) / (hi - lo)) if lo < r < hi else 0.0


BRAIDS = ((44.0, 53.0, 4.0), (92.0, 103.0, 5.0))   # (r lo, r hi, max lateral offset of the two children)


def carve_hw(r):
    return hw(r) + 2.2 + 1.6 * ss(60.0, 40.0, r) + 1.2 * ss(90.0, 100.0, r) * ss(106.0, 100.0, r)


def river_carve(r, lat):
    """depth removed from the surface (positive) plus levee (negative) at lateral distance lat from the river centre"""
    a = abs(lat)
    h = carve_hw(r)
    depth = 3.2 * ss(R_FOOT, R_FOOT - 14.0, r)
    c = depth * (1.0 - ss(h, h + 4.5, a))
    lev = 0.0
    if h + 1.0 < a < h + 6.0:
        lev = 1.1 * math.sin(math.pi * (a - h - 1.0) / 5.0)
    return c - lev * ss(R_FOOT, R_FOOT - 10.0, r)


_HARM = ((3, 4.2, 0.4, 0.5), (6, 3.6, 2.1, -0.7), (9, 3.0, 4.0, 0.6), (15, 2.2, 1.1, -0.4), (21, 1.3, 5.2, 0.8), (33, 0.7, 3.3, -0.9))


def ridge_noise(r, th_deg):
    th = th_deg * DEG
    s = 0.0
    for k, a, ph, tw in _HARM:
        x = k * th + ph + tw * (r - 90.0) / 50.0
        s += a * (1.0 - 2.0 * abs(math.sin(x / 2.0)) + 0.273)
    u = (base_cone(r) + 4.0 * math.sin(9 * th + 1.0) + 2.0 * math.sin(15 * th + 0.3)) / 9.0
    f = u - math.floor(u)
    s += 3.6 * (f ** 3.0 - 0.25)
    return s


def crater_base(r, th_deg):
    if r >= 28.0:
        z = Z_TOP + 10.0 * ss(R_RIM_OUT, 28.0, r)
    elif r >= 22.0:
        z = 145.0 + 9.0 * ss(22.0, 28.0, r)
    else:
        z = 145.0
    for rv in RIVERS:
        lat = r * angdiff(th_deg, rv) * DEG - ell(r)
        if abs(lat) < 13.0:
            w = 1.0 - ss(5.5, 11.0, abs(lat))
            zn = (Z_TOP + 4.4 * ss(R_RIM_OUT, 24.0, r)) if r >= 24.0 else 145.0
            z += (min(z, zn) - z) * w
    return z


def river_lat(r, th_deg):
    """(lateral distance to the nearest river centre line, river angle) or (None, None)"""
    for rv in RIVERS:
        d = angdiff(th_deg, rv)
        if abs(d) < 70.0:
            return r * d * DEG - ell(r), rv
    return None, None


# ------------------------------------------------------------------ switchback path
# One centre line drives everything (bench, walls, visual mesh, collision prisms, route check). It is a polyline of polar
# way points with circular fillets. The heights are NOT taken from the cone: a hairpin that follows the cone rises
# 2.62 R while 45 degrees on its inner bench edge allows only pi (R - HB). So the height profile is the smallest cut and
# fill whose slope stays below SLOPE_MAX on BOTH bench edges; hairpins rise less, the legs take the rest.
SLOPE_MAX = 0.95                               # tan(43.5 deg), applied at +-HB (45 degrees is the hard limit)
STRIP = 7.0                                    # modelled wall strip outside each bench edge
HARD_SLOPE_DEG = 45.0
# (radius, theta deg, fillet radius)
WAYPOINTS = ((152.0, 314.68, 0.0), (134.05, 314.68, 17.14), (131.68, 270.29, 53.74), (127.57, 247.66, 16.1), (96.78, 254.24, 16.23),
             (94.33, 278.51, 55.57), (91.3, 308.24, 16.66), (62.51, 311.1, 17.0), (60.9, 245.03, 16.15), (31.5, 245.03, 0.0))


def centreline(wps, seg=3.0):
    """[(x, y, tx, ty, s, signed curvature radius or 0)] of the filleted way point polyline, or None if a fillet does not fit"""
    P = [(r * math.cos(t * DEG), r * math.sin(t * DEG), R) for r, t, R in wps]
    arcs = []
    for (ax, ay, _a), (bx, by, R), (cx, cy, _c) in zip(P, P[1:], P[2:]):
        l0, l1 = math.hypot(bx - ax, by - ay), math.hypot(cx - bx, cy - by)
        if l0 < 1e-6 or l1 < 1e-6:
            return None
        d0, d1 = ((bx - ax) / l0, (by - ay) / l0), ((cx - bx) / l1, (cy - by) / l1)
        cr, dt = d0[0] * d1[1] - d0[1] * d1[0], d0[0] * d1[0] + d0[1] * d1[1]
        phi = math.atan2(cr, dt)
        if abs(phi) > 2.6:
            return None
        arcs.append((R * math.tan(abs(phi) / 2), phi, R, d0, l0, l1))
    if arcs[0][0] > arcs[0][4] or arcs[-1][0] > arcs[-1][5]:
        return None
    if any(a[0] + b[0] > a[5] + 1e-9 for a, b in zip(arcs, arcs[1:])):
        return None
    out = []
    s, cur = 0.0, (P[0][0], P[0][1])

    def line(q):
        nonlocal s, cur
        L = math.dist(cur, q)
        if L < 1e-6:
            return
        n = max(1, math.ceil(L / seg - 1e-9))
        t = ((q[0] - cur[0]) / L, (q[1] - cur[1]) / L)
        for k in range(0 if not out else 1, n + 1):
            out.append((cur[0] + t[0] * L * k / n, cur[1] + t[1] * L * k / n, t[0], t[1], s + L * k / n, 0.0))
        s, cur = s + L, q

    for (tl, phi, R, d0, _l0, _l1), (bx, by, _r) in zip(arcs, P[1:]):
        line((bx - d0[0] * tl, by - d0[1] * tl))
        if abs(phi) < 1e-4:
            continue
        sg = 1.0 if phi > 0 else -1.0
        cx, cy = cur[0] - d0[1] * R * sg, cur[1] + d0[0] * R * sg
        L = R * abs(phi)
        n = max(2, math.ceil(L / (seg if R > 30.0 else 0.65 * seg)))   # finer in tight curves: less twist per ramp prism
        a0 = math.atan2(cur[1] - cy, cur[0] - cx)
        out[-1] = out[-1][:5] + (R * sg,)
        for k in range(1, n + 1):
            a = a0 + phi * k / n
            out.append((cx + R * math.cos(a), cy + R * math.sin(a), -math.sin(a) * sg, math.cos(a) * sg, s + L * k / n, R * sg))
        s, cur = s + L, (out[-1][0], out[-1][1])
    line((P[-1][0], P[-1][1]))
    return out


def height_profile(cl, slack=0.6):
    """(heights, half band e): 0 <= dz/ds and slope <= SLOPE_MAX at both bench edges, |z - cone| <= e with the smallest e + slack"""
    n = len(cl)
    c = [min(Z_TOP, max(Z_MIN, base_cone(math.hypot(q[0], q[1])))) for q in cl]
    fixed = [math.hypot(q[0], q[1]) >= R_FOOT - 1.0 or math.hypot(q[0], q[1]) <= R_RIM_OUT + 1.0 for q in cl]
    g = []
    for a, b in zip(cl, cl[1:]):
        R = min((abs(q[5]) for q in (a, b) if q[5]), default=0.0)
        g.append(SLOPE_MAX * ((R - HB) / R if R else 1.0) * (b[4] - a[4]))

    def env(e):
        U = [ci + (0.0 if f else e) for ci, f in zip(c, fixed)]
        L = [ci - (0.0 if f else e) for ci, f in zip(c, fixed)]
        for i in range(1, n):
            U[i] = min(U[i], U[i - 1] + g[i - 1])
            L[i] = max(L[i], L[i - 1])
        for i in range(n - 2, -1, -1):
            U[i] = min(U[i], U[i + 1])
            L[i] = max(L[i], L[i + 1] - g[i])
        return U, L, all(u >= l - 1e-9 for u, l in zip(U, L))
    lo, hi = 0.0, 60.0
    if not env(hi)[2]:
        return None, 1e9
    for _ in range(24):
        m = (lo + hi) / 2
        lo, hi = (lo, m) if env(m)[2] else (m, hi)
    U, L, _ok = env(hi + slack)
    return [(u + v) / 2 for u, v in zip(U, L)], hi


def edge_slopes(P, off):
    """slopes (deg) along the line `off` studs to the left (+) or right (-) of the centre line, segment by segment"""
    q = [(p[0] - p[4] * off, p[1] + p[3] * off, p[2]) for p in P]
    return [math.degrees(math.atan2(abs(b[2] - a[2]), max(1e-6, math.hypot(b[0] - a[0], b[1] - a[1])))) for a, b in zip(q, q[1:])]


def river_clear(P):
    """smallest distance between the outer wall strip edge and a lava groove (r > 34)"""
    dm = 1e9
    for p in P:
        r = math.hypot(p[0], p[1])
        if r <= R_RIM_OUT:
            continue
        lat, _rv = river_lat(r, math.degrees(math.atan2(p[1], p[0])) % 360.0)
        if lat is not None:
            dm = min(dm, abs(lat) - carve_hw(r) - HB - STRIP)
    return dm


def leg_gap(cl, arc=46.0):
    """smallest plan distance between two centre line points that are more than `arc` studs apart along the path"""
    return min((math.hypot(a[0] - b[0], a[1] - b[1]) for i, a in enumerate(cl) for b in cl[i + 1:] if b[4] - a[4] > arc), default=1e9)


def _build_path():
    """stations (x, y, z, tx, ty)"""
    cl = centreline(WAYPOINTS)
    assert cl, "path way points: a fillet does not fit"
    zs, _e = height_profile(cl)
    assert zs, "path: no height profile below the slope limit"
    return [(q[0], q[1], z, q[2], q[3]) for q, z in zip(cl, zs)]


PATH = _build_path() if WAYPOINTS else []
PATH_ROUTE = [(p[0], p[1]) for p in PATH]      # starts on the flat ground outside the foot (r 152)


def path_frame(x, y):
    """(plan distance to the centre line, bench z there, lower wall limit, upper wall limit)"""
    best, bz, lo, up = 1e18, 0.0, -1e9, 1e9
    for a, b in zip(PATH, PATH[1:]):
        dx, dy = b[0] - a[0], b[1] - a[1]
        t = ((x - a[0]) * dx + (y - a[1]) * dy) / (dx * dx + dy * dy)
        t = 0.0 if t < 0 else 1.0 if t > 1 else t
        d = math.hypot(a[0] + dx * t - x, a[1] + dy * t - y)
        z = a[2] + (b[2] - a[2]) * t
        if d < best:
            best, bz = d, z
        if d < HB + 14.0:
            u = max(0.0, d - HB)
            lo, up = max(lo, z - WALL_DN * u), min(up, z + WALL_UP * u)
    if best <= HB:
        lo = up = bz
    elif lo > up:                              # two path segments disagree by a few tenths right at the edge of a curve
        lo = up = (lo + up) / 2
    return best, bz, lo, up


def path_near(x, y):
    """(distance, bench z, uphill flag) of the nearest path point (plan view)"""
    d, z, _lo, _up = path_frame(x, y)
    return d, z, z > base_cone(math.hypot(x, y))


def path_dist(x, y):
    return path_frame(x, y)[0]


def surf(r, th_deg, path=True):
    """surface height at polar position (r studs, th_deg global degrees)"""
    z = base_cone(r) if r >= R_RIM_OUT else crater_base(r, th_deg)
    d, lo, up = 1e9, -1e9, 1e9
    if path:
        d, _zp, lo, up = path_frame(r * math.cos(th_deg * DEG), r * math.sin(th_deg * DEG))
    mask = ss(38.0, 50.0, r) * ss(HB + 2.0, HB + 8.0, d)
    lat, rv = river_lat(r, th_deg)
    if lat is not None:
        mask *= ss(carve_hw(r) + 3.0, carve_hw(r) + 9.0, abs(lat))
    z += ridge_noise(r, th_deg) * mask
    if lat is not None:
        z -= river_carve(r, lat)
    return min(max(max(z, Z_MIN), lo), up)


def surf_plain(r, th_deg):
    return surf(r, th_deg, path=False)


def path_stats():
    """Assert the layout BEFORE any mesh is built: slope of the centre line and of the +-6 (route check) and +-HB (bench) edges."""
    assert PATH, "no path layout"
    out = {f"slope_{o:+g}": round(max(edge_slopes(PATH, o)), 1) for o in (0.0, 6.0, -6.0, HB, -HB)}
    cl = centreline(WAYPOINTS)
    out["cut_fill_band"] = round(height_profile(cl)[1], 1)
    out["leg_gap"] = round(leg_gap(cl), 1)
    out["river_clearance"] = round(river_clear(PATH), 1)
    out["length"] = round(cl[-1][4], 1)
    for k, v in out.items():
        if k.startswith("slope"):
            assert v <= HARD_SLOPE_DEG, f"path layout {k} = {v} deg > {HARD_SLOPE_DEG}"
    assert out["leg_gap"] >= 2 * (HB + STRIP), "path legs too close for two walls"
    assert out["river_clearance"] >= 0.0, "path wall reaches a lava groove"
    return out


if __name__ == "__main__":
    print("path", path_stats(), "z", round(PATH[0][2], 1), "->", round(PATH[-1][2], 1))
    for q in PATH[::5]:
        print(round(math.hypot(q[0], q[1]), 1), round(math.degrees(math.atan2(q[1], q[0])) % 360, 1), round(q[2], 1), "cone", round(base_cone(math.hypot(q[0], q[1])), 1))
