"""Gate cliff modules of the RobelioR rock kit, ENV-710..ENV-715 (sibling of robelior_ridge_kit.py).

Registered through entries(rr) at the end of robelior_rock.MODULES; built, checked and (for these six) exported by robelior_cliff_scene.py.
Dark, rugged, tall rock that frames the dwarf gate (target: concept image "dwarf gate in snow"), built like the ridge kit
(upright angular crags with a steep foot, one shoulder and a tilted top), but stacked in a few broad tiers, each tier set back from the one below,
with a snow lip on the exposed ledges and nowhere else.

Frame (modules): studs, Z up, front = -Y, pivot = middle of the bounding box on the underside; bounding box = nominal size exactly.
Scene frame (Roblox, Y up, front +Z): Roblox (x, y, z) = Blender (x, z, -y); the placements are in assets/placements/robelior-gate-cliffs.json.

Palette (sRGB, the GLB export already converts): stone dark #3B4256, mid #59627A, light #7C859C, snow #E8EEF8.
Collision: simple boxes inside the visible outline (stacked per tier).
"""
from __future__ import annotations

import math

from mathutils import Vector

import robelior_volcano_kit as VK

RR = None
FIRST_ID = 710
STONE = {"dark": "#3B4256", "mid": "#59627A", "light": "#7C859C"}
SNOW = {"dark": "#D3DCEC", "mid": "#E8EEF8", "light": "#F5F8FD"}

# key: (name, nominal w x d x h, summary, crags, cores, boxes)
# crag = (x, y, half x, half y, height, base z, top ring factor, snow lip, tilt)
# core = (x, y, half x, half y, height, base z); box = (lo, hi), both in the nominal (centred) frame
S = 1
CLIFFS = {
    "gate_cliff_left": (
        "gate cliff left", (20, 28, 60), "Tall stepped rock face left of the dwarf gate: narrow tower in three tiers with a low outer step, snow lips on the ledges; impassable",
        [(2.5, -6.5, 7.5, 7.5, 25, 0, .74, S, .12), (3.0, 7.5, 7.0, 6.5, 22, 0, .74, S, .12), (-6.5, -3.0, 3.6, 8.5, 17, 0, .70, S, .12), (-6.0, 8.5, 4.0, 5.5, 11, 0, .70, S, .12),
         (3.8, -2.5, 6.2, 8.5, 30, 16, .72, S, .12), (4.2, 8.0, 5.8, 6.0, 22, 16, .72, S, .12),
         (5.4, 0.5, 4.6, 7.2, 20, 40, .70, S, .12), (5.5, 8.0, 3.8, 4.0, 12, 40, .70, S, .12)],
        [(3.0, 0.0, 5.0, 10.0, 22, 0), (4.5, 1.0, 3.5, 6.0, 40, 10)],
        [("body-low", (-3.5, -13, 0), (10, 13, 24)), ("step", (-9.5, -10, 0), (-3, 6, 16)), ("body-mid", (0, -10.5, 24), (9.5, 12, 44)), ("body-top", (2, -6, 44), (9.5, 7, 59))]),
    "gate_cliff_right": (
        "gate cliff right", (40, 26, 60), "Broad rock face right of the dwarf gate, tallest next to the gate and stepping down away from it, snow lips on the ledges; impassable",
        [(-10, -3, 10.5, 10, 26, 0, .74, S, .12), (9, 2, 11.5, 11, 21, 0, .74, S, .12), (17, -7, 4, 5.5, 14, 0, .70, S, .12), (-14, 9, 6.5, 4.5, 22, 0, .72, S, .12),
         (-11, 0, 8.8, 10, 30, 15, .72, S, .12), (3, 3.5, 7, 8, 18, 15, .72, S, .12),
         (-12.5, 2, 6.8, 8.2, 21, 39, .70, S, .12), (-4, 6, 4.2, 4.5, 12, 39, .70, S, .12)],
        [(-8, 0, 9.0, 8.0, 40, 0), (2, 3, 7.0, 6.0, 22, 0), (-12, 2, 5.0, 6.0, 36, 20)],
        [("body-low", (-19, -12, 0), (19, 12, 21)), ("shoulder", (-3, -4, 21), (9, 10, 32)), ("body-mid", (-19, -9, 21), (2, 10, 42)), ("body-top", (-18, -6, 42), (-7, 9, 59))]),
    "gate_crown": (
        "gate crown", (60, 28, 40), "Wide rock crown that rests on the dwarf gate: three tiers and a level plateau for the summit, snow lips on the ledges; impassable",
        [(-19, -1, 11.5, 12.5, 24, 0, .76, S, .12), (0, 2, 13, 12, 20, 0, .76, S, .12), (19, -2, 11.5, 12, 26, 0, .76, S, .12),
         (-11, 0, 10.5, 10.5, 22, 16, .78, S, .12), (11, 1, 10.5, 10, 18, 16, .78, S, .12),
         (0, 3, 17, 10.5, 14, 26, .92, S, .02)],
        [(-18, 0, 9.0, 9.0, 20, 0), (0, 1, 10.0, 8.0, 20, 0), (18, 0, 9.0, 9.0, 22, 0), (0, 1, 13.0, 8.0, 26, 10)],
        [("base", (-29, -13, 0), (29, 13, 22)), ("mid", (-22, -11, 22), (22, 11, 34)), ("plateau", (-15, -7, 34), (15, 12.5, 39))]),
    "gate_summit": (
        "gate summit", (28, 18, 36), "Smaller stepped summit that stands on the gate crown (set back, no overhang), snow lips on the ledges; impassable",
        [(0, 0, 13.5, 8.6, 20, 0, .76, S, .12), (-1, 0.6, 10.0, 6.5, 18, 13, .74, S, .12), (-1.5, 1, 6, 4.2, 11, 26, .70, S, .12)],
        [(0, 0, 9.0, 5.5, 22, 0), (-1, 1, 6.0, 4.0, 24, 8)],
        [("base", (-13, -8, 0), (13, 8, 18)), ("mid", (-9, -5.5, 18), (9.5, 6.5, 30)), ("top", (-5, -3, 30), (5, 4, 35))]),
    "gate_backfill": (
        "gate backfill", (40, 32, 51), "Rock mass behind the dwarf gate front that closes the mountain on both sides of the tunnel (use twice), snow lips on the ledges; impassable",
        [(-8, -3, 11.5, 12, 50, 0, .94, S, .03), (9, 2, 11.5, 13.5, 50, 0, .94, S, .03), (-9, 10, 10.5, 6, 30, 0, .75, S, .12), (10, -11, 9.5, 5, 24, 0, .75, S, .12),
         (-6, 0, 8, 9, 24, 27, .75, S, .03)],
        [(-8, -2, 9.0, 9.0, 40, 0), (9, 2, 9.0, 10.0, 36, 0), (-6, 0, 5.0, 6.0, 26, 20)],
        [("body", (-19, -15, 0), (19, 15, 44)), ("top", (-17, -12, 44), (5, 8, 49.5))]),
    "gate_lintel": (
        "gate lintel", (24, 32, 35), "Rock bridge over the tunnel mouth of the dwarf gate: flat underside, rugged top with a snow lip, sits on the two backfills; impassable",
        [(0, 0, 11.5, 16.5, 33, 0, .84, S, .03), (-3, -7, 8, 9, 33, 0, .78, S, .03), (4, 7, 7.5, 9, 33, 0, .78, S, .03)],
        [(0, 0, 9.0, 12.0, 30, 0)],
        [("body", (-11.5, -15, 0), (11.5, 15, 32))]),
}
KEYS = list(CLIFFS)
IDS = {k: f"ENV-{FIRST_ID + i}" for i, k in enumerate(KEYS)}


def _stone(rng):
    def f(n, c):
        lum = 0.46 + 0.30 * n.z + rng.uniform(-0.15, 0.15)
        k = 0.78 + 0.22 * min(1.0, max(0.0, c.z) / 18.0)              # the foot is darker than the ledges
        return tuple(v * k for v in RR.ramp(STONE, lum))
    return f


def _snow(rng):
    def f(n, _c):
        if n.z > 0.45:
            return RR.ramp(SNOW, 0.5 + rng.uniform(-0.05, 0.08))
        return RR.ramp(SNOW, (0.35 if n.z > -0.3 else 0.2) + rng.uniform(-0.05, 0.05))
    return f


def crag(m, x, y, rs, rt, h, z0, top, snow, tilt):
    """Same construction as robelior_ridge_kit.crag (many-sided boxy plan, steep foot, shoulder, tilted top), own colours and snow lip."""
    rng, P = m.rng, m.part()
    for _ in range(14):
        n = rng.choice((5, 6, 6, 7))
        a0, ta = rng.uniform(0, math.tau), rng.uniform(0, math.tau)
        zs, sh = rng.uniform(0.62, 0.82), rng.uniform(0.90, 0.98)
        rings = [[], [], []]
        for i in range(n):
            a = a0 + math.tau * (i + rng.uniform(-0.22, 0.22)) / n
            c, d = math.cos(a), math.sin(a)
            r = (abs(c) ** 3.2 + abs(d) ** 3.2) ** (-1 / 3.2)
            for k, (q, z, mv) in enumerate(((1.0, 0.0, 0.0), (sh, zs, 0.35), (top, 1.0, 1.0))):
                q *= rng.uniform(0.95, 1.05)
                zz = z * h * (1 - (tilt * (0.5 + 0.5 * math.cos(a - ta)) if k == 2 else rng.uniform(0, 0.07) if k else 0.0))
                rings[k].append(Vector((x + rs * r * c * q, y + rt * r * d * q, z0 + zz)))
        bm = RR.hull_bm(rings[0] + rings[1] + rings[2])
        RR.bevel_bm(bm, 0.55)
        k = len(P.chunks)
        P.add_bm(bm, _stone(rng))
        if len(P.chunks) > k:
            if VK._closed(P):
                break
            t0, _t1, v0, _v1 = P.chunks.pop()
            del P.T[t0:], P.col[t0:], P.V[v0:]
        else:
            P.skipped -= 1
    else:
        raise RuntimeError(f"{m.id}: no closed crag at {x, y}")
    if snow:
        ring = rings[2]
        mid = sum(ring, Vector()) / len(ring)
        pts = [mid + (p - mid) * g + Vector((0, 0, dz)) for p in ring for g, dz in ((1.12, -0.9), (1.16, 0.9), (0.95, 2.0))]
        P.add_bm(RR.hull_bm(pts), _snow(rng))


def core(m, x, y, rs, rt, h, z0):
    pts = [Vector((x + sx * rs, y + sy * rt, z0 + z)) for sx in (-1, 1) for sy in (-1, 1) for z in (0, h)]
    m.part().add_bm(RR.hull_bm(pts), _stone(m.rng))


def fit(m):
    """Exact bounding box: each side of the middle is stretched by a few percent onto the nominal half size, the top onto the nominal height."""
    P = m.part()
    RR.req(max(v.z for v in P.V) < m.nominal[2] * 1.10, f"{m.id}: a core or crag is far taller than the nominal height")
    f = {(ax, sg): m.nominal[ax] / 2 / max(sg * v[ax] for v in P.V) for ax in (0, 1) for sg in (-1, 1)}
    fz = m.nominal[2] / max(v.z for v in P.V)
    RR.req(all(0.9 <= v <= 1.1 for v in f.values()) and 0.9 <= fz <= 1.1, f"{m.id}: footprint far from nominal {f} {fz}")
    P.V = [Vector((v.x * f[0, 1 if v.x > 0 else -1], v.y * f[1, 1 if v.y > 0 else -1], v.z * fz)) for v in P.V]


def build(m, key):
    _name, nominal, _summary, crags, cores, boxes = CLIFFS[key]
    for c in cores:
        core(m, *c)
    for x, y, rs, rt, h, z0, top, snow, tilt in crags:
        crag(m, x, y, rs, rt, h, z0, top, snow, tilt)
    fit(m)
    for name, lo, hi in boxes:
        m.box(name, lo, hi)


def entries(rr):
    """Module table entries appended to robelior_rock.MODULES."""
    global RR
    RR = rr
    rr.NO_FIT.update(KEYS)
    out = []
    for key in KEYS:
        name, nominal, summary, *_rest = CLIFFS[key]

        def fn(m, key=key):
            m.tri_limit = rr.TRI_LIMIT_MESH
            m.grey, m.stone, m.cover = True, STONE, "snow"
            m.grid_note = "gate cliff, exact box size, no grid"
            build(m, key)
            rr.req(not getattr(m.part(), "skipped", 0), f"{m.id}: chunk skipped")
            m.placement = {"ground": "against the dwarf gate; positions in assets/placements/robelior-gate-cliffs.json (studs, Y up, front +Z)",
                           "maxSlopeDeg": 10, "clearanceStuds": 0, "goesWith": [IDS[k] for k in KEYS if k != key]}
            m.built_note = ("Built 2026-12-29 by the robelior-mountains session (Claude). Front, side, rear and game-camera renders reviewed 2026-12-29 by agent only, "
                            "no owner sign-off. Pivot = middle of the footprint on the underside, front = -Y (Roblox +Z).")
        out.append((IDS[key], key, f"Robelior {name}", nominal, summary, "rock", ["mountain", "snow", "cliff", "gate"], fn))
    return out
