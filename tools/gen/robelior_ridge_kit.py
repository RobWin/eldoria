"""Mountain chain modules of the RobelioR rock kit, ENV-684..ENV-691 (sibling of robelior_rock.py, like robelior_volcano_kit.py).

Registered through entries(rr) at the end of robelior_rock.MODULES; built, checked and exported by robelior_rock.py.
Four pieces, each in grey stone (snow, grass ledges) and in basalt (bare): ridge straight A and B, ridge bend, pass flank.
They are barriers between the realms, not walkable.

Frame: studs, the chain runs along X, sides at -Y / +Y, pivot = middle of the bounding box on the underside.
Joint: a joint plane is a vertical plane across the chain with its middle on the ground (SOCKETS: x, y, heading in degrees).
  Every joint has the same profile, built from the same slots mirrored at the middle line, so a module may be turned by 180
  degrees and grey and basalt fit each other. The mesh and the collision run OVER studs past the joint plane into the neighbour.
  Straight pieces: joint planes 48 studs apart. Bend: BEND_DEG degrees on a 40 stud arc (a 48 stud arc would be wider than 64).
Turning a chain: two neighbours may meet at an angle of up to JOINT_TOL_DEG either way (the overlap still closes the outer
  side); a bend adds BEND_DEG to the right, walked from its other end (turned by 180 degrees) to the left. compose(turn) returns
  the number of bends and the angle at each joint: 0..8 no bend, 8..40 one bend, 40..72 two bends.
Pass flank: joint at x = -24, foot at x = +28; turned by 180 degrees it is the other side of the pass.
Collision: vertical prisms only (90 degrees, above the largest possible MaxSlopeAngle of 89), the lowest top is WALL_MIN studs up.
"""
from __future__ import annotations

import math

from mathutils import Vector

import robelior_volcano_kit as VK

RR = None
FIRST_ID = 684
PITCH, OVER = 48.0, 4.0
HALF = 28.0                               # half width of the visible foot
BEND_DEG, BEND_ARC, JOINT_TOL_DEG = 24.0, 40.0, 8.0
WALL_MIN = 16.0                           # lowest collision top (Roblox default jump height 7.2)
BEND_R = BEND_ARC / math.radians(BEND_DEG)
BEND_Y = 1.2                              # shift that centres the bounding box of the bend
STONE = {"dark": "#39414F", "mid": "#6B7584", "light": "#B0B8C3"}
DARK = {"dark": "#17181D", "mid": "#383A43", "light": "#71737D"}
ASH = {"dark": "#39332F", "mid": "#5F564D", "light": "#857A6C"}

_h = math.radians(BEND_DEG / 2)
_sx, _sy = BEND_R * math.sin(_h), BEND_R * math.cos(_h) - BEND_R + BEND_Y
SOCKETS = {                               # entry and exit (x, y, heading) when the chain is walked towards +X; the foot of a flank counts as exit
    "ridge_straight": ((-24.0, 0.0, 0.0), (24.0, 0.0, 0.0)),
    "ridge_bend": ((-_sx, _sy, BEND_DEG / 2), (_sx, _sy, -BEND_DEG / 2)),
    "ridge_pass_flank": ((-24.0, 0.0, 0.0), (28.0, 0.0, 0.0)),
}


def sockets(key):
    return next(v for k, v in SOCKETS.items() if k in key)


def compose(turn):
    """(number of bends, angle at each of the bends + 1 joints) for a chain that turns by `turn` degrees at one point."""
    a = abs(turn)
    n = 0
    while a > n * BEND_DEG + (n + 1) * JOINT_TOL_DEG:
        n += 1
    return n, (a - n * BEND_DEG) / (n + 1) * (1 if turn >= 0 else -1)          # the joints may turn against the bends (turn 10: +24 -7 -7)


# ------------------------------------------------------------------ frames: (s along the chain, t across it) -> x, y, yaw
def _line(s, t):
    return s, t, 0.0


def _arc(s, t):
    lim = BEND_ARC / 2
    c = max(-lim, min(lim, s))
    a, rest = c / BEND_R, s - c           # past the joint planes the chain runs on straight
    r = BEND_R + t
    return r * math.sin(a) + rest * math.cos(a), r * math.cos(a) - BEND_R + BEND_Y - rest * math.sin(a), -a


# ------------------------------------------------------------------ rock pieces
def _lum(n, rng, noise):
    """Baked light from above only, not from the fixed sun of facet_colfn: these pieces are turned freely, and a sun from the side in the
    vertex colours would make a turned piece dark beside its neighbour. The random share per face keeps the facets apart."""
    return 0.55 + 0.34 * n.z + rng.uniform(-noise, noise)


def _colour(rng, pal, zsnow):
    def f(n, c):
        if zsnow is not None and n.z > 0.27 and c.z > zsnow:
            return RR.ramp(RR.SNOW, 0.45 + 0.4 * n.z + rng.uniform(-0.12, 0.12))
        k = 0.74 + 0.26 * min(1.0, c.z / 14.0)              # the foot is darker than the ledges
        return tuple(v * k for v in RR.ramp(pal, _lum(n, rng, 0.15)))
    return f


def _grass(rng):
    def f(n, _c):
        if n.z > 0.45:
            return RR.mix(RR._srgb(rng.choice(RR.GRASS_TOP)), (1, 1, 0.7), 0.04 * rng.random())
        return RR.ramp(RR.GRASS_SIDE, _lum(n, rng, 0.12))
    return f


def _snow(rng):
    """Same random draws as _grass (so the geometry and every later draw stay identical), white snow instead of grass."""
    def f(n, _c):
        if n.z > 0.45:
            i = RR.GRASS_TOP.index(rng.choice(RR.GRASS_TOP))
            return RR.ramp(RR.SNOW, 0.62 + 0.12 * i + 0.1 * rng.random())
        return RR.ramp(RR.SNOW, _lum(n, rng, 0.12))
    return f


def crag(m, F, s, t, rs, rt, h, top=0.72, lean=0.0, cover=None, zsnow=None, bevel=0.55, z0=0.0, tilt=0.12, pal=None):
    """Upright angular rock: many-sided plan, steep lower wall, one shoulder, tilted top. `lean` moves the top towards the crest.
    cover = 'grass' or 'ash' puts a thin overhanging slab with the outline of the top on it."""
    rng, P = m.rng, m.part()
    for _ in range(14):
        n = rng.choice((5, 6, 6, 7))
        a0, ta = rng.uniform(0, math.tau), rng.uniform(0, math.tau)
        zs, sh = rng.uniform(0.62, 0.82), rng.uniform(0.90, 0.98)
        rings = [[], [], []]
        for i in range(n):
            a = a0 + math.tau * (i + rng.uniform(-0.22, 0.22)) / n
            c, d = math.cos(a), math.sin(a)
            r = (abs(c) ** 3.2 + abs(d) ** 3.2) ** (-1 / 3.2)          # boxy instead of round
            for k, (q, z, mv) in enumerate(((1.0, 0.0, 0.0), (sh, zs, 0.35), (top, 1.0, 1.0))):
                q *= rng.uniform(0.95, 1.05)
                zz = z * h * (1 - (tilt * (0.5 + 0.5 * math.cos(a - ta)) if k == 2 else rng.uniform(0, 0.07) if k else 0.0))
                x, y, _yaw = F(s + rs * r * c * q, t + rt * r * d * q + lean * mv)
                rings[k].append(Vector((x, y, z0 + zz)))
        bm = RR.hull_bm(rings[0] + rings[1] + rings[2])
        RR.bevel_bm(bm, bevel)
        k = len(P.chunks)
        P.add_bm(bm, _colour(rng, pal or m.stone, zsnow))
        if len(P.chunks) > k:
            if VK._closed(P):
                break
            t0, _t1, v0, _v1 = P.chunks.pop()
            del P.T[t0:], P.col[t0:], P.V[v0:]
        else:
            P.skipped -= 1
    else:
        raise RuntimeError(f"{m.id}: no closed crag at {s, t}")
    if cover:
        ring = rings[2]
        mid = sum(ring, Vector()) / len(ring)
        th = 1.5 if cover in ("grass", "snow") else 0.8
        pts = [mid + (p - mid) * g + Vector((0, 0, dz)) for p in ring for g, dz in ((1.10, -0.7), (1.13, th * 0.45), (0.94, th))]
        P.add_bm(RR.hull_bm(pts), _grass(rng) if cover == "grass" else _snow(rng) if cover == "snow" else _colour(rng, ASH, None))


def rubble(m, F, spots):
    """Low broken pieces that lean on the foot of the wall."""
    for s, t, r, h in spots:
        crag(m, F, s, t, r, r * m.rng.uniform(0.8, 1.0), h, top=0.6, bevel=0.35, tilt=0.35)


def core(m, F, s0, s1, tiers):
    """Plain filling inside the rocks so that no gap shows light through."""
    for w, h in tiers:
        n = 1 if F is _line else 2
        for i in range(n):
            p, q = s0 + (s1 - s0) * i / n, s0 + (s1 - s0) * (i + 1) / n
            pts = [Vector((*F(s, t)[:2], z)) for s in (p, q) for t in (-w, w) for z in (0, h)]
            m.part().add_bm(RR.hull_bm(pts), _colour(m.rng, m.stone, None))


def fit(m):
    """Exact bounding box: each side of the middle is stretched by a few percent onto the nominal half size."""
    P = m.part()
    f = {}
    for ax in (0, 1):
        for sg in (-1, 1):
            f[ax, sg] = m.nominal[ax] / 2 / max(sg * v[ax] for v in P.V)
    m.fit_xy = {f"{'xy'[ax]}{'-+'[sg > 0]}": round(v, 3) for (ax, sg), v in f.items()}
    RR.req(all(0.9 <= v <= 1.1 for v in f.values()), f"{m.id}: footprint far from nominal {m.fit_xy}")
    P.V = [Vector((v.x * f[0, 1 if v.x > 0 else -1], v.y * f[1, 1 if v.y > 0 else -1], v.z)) for v in P.V]


# ------------------------------------------------------------------ collision
def wall(m, F, name, s0, s1, half, h, parts=1, taper=None):
    """Vertical prism(s) from the ground to h. taper = half width at s1. Neighbouring prisms of one module overlap by 1 stud."""
    end = half if taper is None else taper
    for i in range(parts):
        a, b = s0 + (s1 - s0) * i / parts, s0 + (s1 - s0) * (i + 1) / parts
        a, b = (a - 1.0 if i else a), (b + 1.0 if i < parts - 1 else b)
        w = lambda s: half + (end - half) * (s - s0) / (s1 - s0)      # noqa: E731
        plan = [F(a, -w(a))[:2], F(a, w(a))[:2], F(b, w(b))[:2], F(b, -w(b))[:2]]
        nm = name if parts == 1 else f"{name}-{i + 1}"
        pts = [(x, y, z) for x, y in plan for z in (0.0, h)]
        if F is _line and taper is None:
            m.box(nm, (s0, -half, 0.0), (s1, half, h))
        else:
            m.hull(nm, pts)


# ------------------------------------------------------------------ the pieces
END = ((20.5, 8.4, 8.4, 21.0), (9.5, 9.0, 8.6, 32.0), (0.0, 8.5, 8.0, 40.0))       # joint slots: |t|, half length, half depth, height


def _joint(m, F, s):
    """The rocks at a joint plane; same slots for every module and mirrored at the middle line."""
    g = m.rng
    snow = 33.0 if m.grey else None
    for t, rs, rt, h in END:
        for sg in ((-1, 1) if t else (1,)):
            hh = h * g.uniform(0.95, 1.05)
            crag(m, F, s, sg * t, rs, rt, hh, lean=-sg * 1.2 if t else 0.0, zsnow=snow if t < 9 else None,
                 cover=m.cover if t > 15 or (t > 5 and g.random() < 0.5) else None, top=0.7 if t else 0.5)


def _straight(m, low, mid, crest, foot):
    F, snow = _line, (36.0 if m.grey else None)
    for s in (-20.0, 20.0):
        _joint(m, F, s)
    for s, t, rs, rt, h, cov in low:
        crag(m, F, s, t, rs, rt, h, lean=-math.copysign(1.4, t), cover=m.cover if cov else None)
    for s, t, rs, rt, h, cov in mid:
        crag(m, F, s, t, rs, rt, h, lean=-math.copysign(1.4, t), cover=m.cover if cov else None, zsnow=snow, top=0.62)
    for s, t, rs, rt, h, top in crest:
        crag(m, F, s, t, rs, rt, h, top=top, zsnow=snow, tilt=0.13)
    rubble(m, F, foot)
    core(m, F, -26.0, 26.0, ((19.0, 16.0), (11.0, 27.0)))
    fit(m)
    wall(m, F, "wall", -28.0, 28.0, 26.5, 22.0)
    wall(m, F, "wall-mid", -28.0, 28.0, 17.0, 33.0)
    wall(m, F, "wall-crest", -26.0, 26.0, 7.0, 42.0)


def m_ridge_a(m):
    """One main summit left of the middle."""
    _straight(m,
              [(-7.0, -21.0, 9.2, 8.0, 25.0, 1), (7.5, -20.0, 6.2, 8.2, 17.5, 1), (-8.0, 20.0, 6.0, 8.4, 17.5, 1), (5.5, 21.0, 9.6, 7.6, 27.0, 1)],
              [(-2.0, -11.0, 9.6, 8.0, 38.0, 0), (4.0, 10.5, 9.6, 8.4, 36.0, 0), (9.5, -10.0, 6.5, 7.0, 30.0, 1)],
              [(-4.0, 0.5, 11.5, 10.5, 57.0, 0.46), (-10.5, -3.0, 7.0, 7.0, 46.0, 0.6), (8.5, -1.0, 8.6, 8.4, 47.0, 0.58)],
              [(-13.0, -24.4, 4.0, 7.5), (13.6, -24.8, 3.4, 5.5), (0.5, 25.0, 3.2, 5.0), (15.0, 24.4, 3.8, 7.5)])


def m_ridge_b(m):
    """A saddle between two blunt summits, broken front wall."""
    _straight(m,
              [(-7.5, -20.0, 6.8, 8.4, 17.5, 1), (4.5, -21.0, 8.6, 7.6, 27.0, 0), (-4.0, 21.0, 9.0, 7.8, 23.0, 1), (9.0, 20.0, 6.6, 8.2, 17.5, 1)],
              [(-8.0, -10.0, 8.0, 7.6, 34.0, 0), (6.0, -10.5, 8.4, 8.0, 40.0, 0), (0.0, 10.0, 9.8, 8.2, 31.0, 1)],
              [(-9.0, 1.5, 9.0, 9.4, 48.0, 0.6), (8.0, 0.0, 10.5, 9.8, 53.0, 0.5)],
              [(-14.0, -24.6, 3.6, 6.0), (13.8, -24.2, 4.0, 8.0), (-13.8, 24.4, 3.8, 7.0), (3.0, 25.4, 2.8, 4.5)])


def m_ridge_bend(m):
    F, snow = _arc, (36.0 if m.grey else None)
    for s in (-17.0, 17.0):
        _joint(m, F, s)
    crag(m, F, -6.0, 20.5, 6.6, 8.0, 25.0, lean=-1.4, cover=m.cover)               # outer side: longer, so one rock more
    crag(m, F, 5.0, 20.5, 6.8, 7.8, 19.0, lean=-1.4, cover=m.cover)
    crag(m, F, 0.0, -21.0, 9.5, 7.8, 23.0, lean=1.4, cover=m.cover)
    crag(m, F, 1.0, 11.0, 8.2, 8.2, 36.0, lean=-1.4, zsnow=snow, top=0.62)
    crag(m, F, -2.0, -10.0, 9.4, 8.0, 33.0, lean=1.4, cover=m.cover, top=0.62)
    crag(m, F, -2.0, 0.0, 11.0, 10.0, 53.0, top=0.48, zsnow=snow, tilt=0.13)
    crag(m, F, 7.0, 1.0, 7.0, 7.5, 44.0, top=0.6, zsnow=snow, tilt=0.2)
    rubble(m, F, [(0.5, 25.0, 3.2, 6.5), (-10.5, 24.6, 3.4, 7.5), (9.0, -25.0, 3.4, 6.0), (-10.0, -25.0, 3.0, 5.0)])
    core(m, F, -22.0, 22.0, ((19.0, 16.0), (11.0, 27.0)))
    fit(m)
    wall(m, F, "wall", -24.0, 24.0, 26.5, 22.0, parts=2)
    wall(m, F, "wall-mid", -24.0, 24.0, 17.0, 33.0, parts=2)
    wall(m, F, "wall-crest", -22.0, 22.0, 7.0, 42.0, parts=2)


def m_ridge_pass_flank(m):
    F, snow = _line, (36.0 if m.grey else None)
    _joint(m, F, -20.0)
    crag(m, F, -7.0, -19.0, 7.8, 8.2, 24.0, lean=1.4, cover=m.cover)
    crag(m, F, -7.5, 19.0, 7.6, 8.4, 19.5, lean=-1.4, cover=m.cover)
    crag(m, F, -5.0, -6.5, 9.0, 8.8, 37.0, lean=1.0, zsnow=snow and 31.0, top=0.55)
    crag(m, F, -4.0, 8.0, 8.8, 8.2, 31.0, lean=-1.0, cover=m.cover, top=0.62)
    crag(m, F, 6.5, -14.0, 7.4, 8.0, 18.5, lean=1.4, cover=m.cover)
    crag(m, F, 6.0, 14.0, 7.4, 8.2, 22.0, lean=-1.4, cover=m.cover)
    crag(m, F, 8.0, 0.0, 8.0, 8.4, 27.0, cover=m.cover, top=0.62)
    crag(m, F, 17.0, -7.0, 7.4, 7.0, 17.5, lean=0.8, cover=m.cover)
    crag(m, F, 17.5, 6.0, 7.2, 7.2, 20.5, lean=-0.8, top=0.62)
    rubble(m, F, [(25.0, -2.5, 3.4, 9.0), (23.6, 9.0, 3.6, 7.0), (22.5, -11.4, 3.2, 5.5), (13.0, -19.6, 3.6, 8.0), (13.5, 19.6, 3.2, 6.0), (0.5, 24.6, 3.6, 7.0), (1.0, -24.2, 3.4, 5.5)])
    core(m, F, -26.0, 4.0, ((19.0, 16.0), (10.0, 26.0)))
    core(m, F, 2.0, 21.0, ((8.0, 15.0),))
    fit(m)
    wall(m, F, "wall", -28.0, 2.0, 26.5, 20.0)
    wall(m, F, "wall-step", 0.0, 26.5, 25.0, WALL_MIN, taper=10.5)
    wall(m, F, "wall-mid", -28.0, 2.0, 16.0, 30.0)
    wall(m, F, "wall-mid-step", 0.0, 14.0, 9.0, 22.0)
    wall(m, F, "wall-crest", -26.0, -4.0, 7.0, 38.0)


# ------------------------------------------------------------------ registration
_CHAIN = "flat ground or sunk by up to 6 studs on uneven ground; joint planes 48 studs apart along the chain line (down to 42 to fit a length), any joint may turn by up to 8 degrees either way"
_T = [  # key, name, nominal, tags, fn, summary, ground rule
    ("ridge_straight_a", "ridge straight A", (56, 56, 57), ["ridge", "chain"], m_ridge_a, "Straight piece of a mountain chain, 48 studs pitch, one main summit; impassable barrier", _CHAIN),
    ("ridge_straight_b", "ridge straight B", (56, 56, 53), ["ridge", "chain"], m_ridge_b, "Straight piece of a mountain chain, 48 studs pitch, two blunt summits with a saddle; impassable barrier", _CHAIN),
    ("ridge_bend", "ridge bend", (59, 58.4, 53), ["ridge", "chain", "bend"], m_ridge_bend, "Bend of a mountain chain, 24 degrees on a 40 stud arc, turned by 180 degrees it bends the other way; impassable barrier",
     "joint middles at (-19.9, -0.9) heading +12 and (19.9, -0.9) heading -12 degrees; turns of 8 to 40 degrees use one bend, 40 to 72 two, the rest is spread over the joints (up to 8 degrees each); " + _CHAIN.split(";")[0]),
    ("ridge_pass_flank", "ridge pass flank", (56, 56, 40), ["ridge", "chain", "pass"], m_ridge_pass_flank, "End of a mountain chain that steps down to the ground beside a pass, turned by 180 degrees it is the other side; impassable barrier",
     "joint plane at x = -24, foot at x = +28: for a pass of width W put the two feet W studs apart; " + _CHAIN.split(";")[0]),
]
KEYS = [p + t[0] for p in ("", "basalt_") for t in _T]
IDS = {k: f"ENV-{FIRST_ID + i}" for i, k in enumerate(KEYS)}
SNOW_FIRST_ID = 706                       # ENV-706..709: snow-ledge variants of the grey ENV-684..687 (same geometry and collision)
SNOW_KEYS = ["snow_" + t[0] for t in _T]
for _i, _k in enumerate(SNOW_KEYS):
    IDS[_k] = f"ENV-{SNOW_FIRST_ID + _i}"


def entries(rr):
    """Module table entries appended to robelior_rock.MODULES."""
    global RR
    RR = rr
    rr.NO_FIT.update(KEYS + SNOW_KEYS)
    rr.FIXED_XY.update(KEYS + SNOW_KEYS)
    out = []
    for pre, grey in (("", True), ("basalt_", False), ("snow_", True)):
        for key, name, nominal, tags, fn, summary, ground in _T:
            k = pre + key
            snow = pre == "snow_"

            def build(m, fn=fn, ground=ground, grey=grey, k=k, pre=pre, snow=snow, key=key):
                m.tri_limit = rr.TRI_LIMIT_MESH                     # whole module, not only each mesh
                m.grey, m.stone, m.cover = grey, (STONE if grey else DARK), ("snow" if snow else "grass" if grey else "ash")
                if snow:                                            # same random stream as the grass original: identical geometry and collision
                    m.rng = rr.random.Random(rr.zlib.crc32(f"{rr.KIT}:{key}".encode()))
                m.sockets = sockets(k)
                m.grid_note = "joint profile 56 wide; joint planes 48 apart" if "bend" not in k else "joint profile 56 wide; 24 degree arc of 40"
                fn(m)
                rr.req(not getattr(m.part(), "skipped", 0), f"{m.id}: chunk skipped")
                near = [IDS[pre + t[0]] for t in _T if pre + t[0] != k] + (["ENV-622"] if grey and "straight" in k else [])
                m.placement = {"ground": ground, "maxSlopeDeg": 10, "clearanceStuds": 0, "goesWith": near}
                day = "2026-12-29" if snow else "2026-12-28"
                variant = f"Snow-ledge variant of {IDS[key]} (same geometry and collision, white snow instead of grass on the ledges). " if snow else ""
                m.built_note = (f"Built {day} by the robelior-mountains session (Claude). {variant}Front, side, rear and three-quarter renders reviewed {day} "
                                "by agent only, no owner sign-off. Chain along X, sides -Y and +Y, pivot = middle of the footprint on the underside.")
            head = "Grey stone with snow on the ledges instead of grass" if snow else "Grey stone" if grey else "Basalt"
            out.append((IDS[k], k, f"Robelior {pre.replace('_', ' ')}{name}", nominal, f"{head}: {summary[0].lower()}{summary[1:]}", "rock",
                        (["mountain", "snow"] if grey else ["volcano", "basalt"]) + tags, build))
    return out


def check_snow(specs):
    """Generator assertion: ENV-706..709 have exactly the vertices, faces and collision proxies of ENV-684..687."""
    by = {m.key: m for m, _r in specs}
    for key in SNOW_KEYS:
        a, b = by[key], by[key[len("snow_"):]]
        assert a.geom_hash == b.geom_hash, f"{a.id} geometry differs from {b.id}"
        assert a.parts.keys() == b.parts.keys(), (a.id, b.id)
        for role in a.parts:
            pa, pb = a.parts[role], b.parts[role]
            assert [tuple(v) for v in pa.V] == [tuple(v) for v in pb.V] and [tuple(t) for t in pa.T] == [tuple(t) for t in pb.T], f"{a.id} {role}: vertices or faces differ from {b.id}"
        assert [(n, [tuple(q) for q in pts], k) for n, pts, k in a.proxies] == [(n, [tuple(q) for q in pts], k) for n, pts, k in b.proxies], f"{a.id} collision differs from {b.id}"
    print("SNOW OK: ENV-706..709 equal ENV-684..687 in vertices, faces, collision proxies")
