"""Modular elf tree-house kit (env-elfkit-*) and neutral shared modules (env-sharedkit-*). Doc: docs/ELF-KIT.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/elf_kit.py -- \
      [--only id,id] [--replace] [--list]
  node tools/assets.mjs prepare <id>          (export GLB, validate, four renders)
  ... --python tools/gen/elf_kit_preview.py   (assembled settlement renders)

Authored in studs. The dimensions repeat the constants of tools/studio/vr_strongholds.luau (SMALL, LARGE, NEIGHBOUR), so the
models cover the invisible collision parts of that builder.

FRAMES. Angles are the builder's angles: 0 = root door, rising with the stair. Ring modules use the frame of the builder's
`outward(angle, radius, y)`: local +X = rising angle, local +Y (Blender) = -Z (glTF) = away from the trunk, z = 0 = walking
surface. Tree modules (trunk, mound) have their pivot on the tree axis at ground level and their door at -Y (glTF +Z), i.e.
`outward(0, 0, y) * CFrame.Angles(0, math.pi, 0)`.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import gv_lib as L  # noqa: E402
import gv_trim as T  # noqa: E402
from elf_kit_geo import (CELL, P, PERIOD, S, WHITE, cell_uv, curve, lerp, occluder_of, rad, smooth)  # noqa: E402

V = Vector
GEN = "tools/gen/elf_kit.py"

# ---------------------------------------------------------------- constants of vr_strongholds.luau
SMALL = dict(key="s", R=16.0, H=180.0, P=30.0, inner=29.0, outer=48.0, house=39.0)
LARGE = dict(key="l", R=20.0, H=205.0, P=36.0, inner=33.0, outer=54.0, house=45.0)
NEIGHBOUR = dict(R=9.0, H=130.0, inner=24.0, gap=58.0)
FIRST, SWEEP = 35.0, 290.0                     # stair start and total angle
DOOR_HALF, DOOR_TOP, ROOM_H = 18.0, 13.0, 22.0  # root door sector, lintel and room height
WALL_X, WALL_Y, WALL_H, OPEN_X, OPEN_H = 7.0, 6.4, 13.5, 4.2, 12.1
BRIDGE_SPAN, BRIDGE_SAG = 60.0, 10.0
for _s in (SMALL, LARGE):
    _s["count"] = int(_s["P"]) - 1
    _s["turn"] = SWEEP / _s["count"]

# tints (they multiply the sheet; the sheet alone still reads if Studio should ignore vertex colour)
SILVER = (0.98, 1.0, 1.0)
BARK2 = (0.80, 0.82, 0.86)
IVORY = (1.0, 0.98, 0.93)
OAKY = (0.80, 0.72, 0.62)
TEAL = (0.98, 0.56, 1.0)
GOLD = (1.0, 0.90, 0.72)


def pol(theta, r, z=0.0):
    """Tree space: builder angle to Blender coordinates (door at -Y)."""
    return V((-r * math.sin(rad(theta)), -r * math.cos(rad(theta)), z))


def ring_frame(theta, r, z=0.0):
    return Matrix.Translation(pol(theta, r, z)) @ Matrix.Rotation(rad(180 - theta), 4, "Z")


def arc(a, r, z, r0):
    """Ring-module space with the pivot at radius r0: angle offset a, radius r."""
    return V((r * math.sin(rad(a)), r * math.cos(rad(a)) - r0, z))


def angdiff(a, b):
    return (a - b + 180) % 360 - 180


# ================================================================ great tree
def major_roots(s):
    """(angle, height) of the builder's root wedges."""
    return [(175 + 34 * i, min((175 + 34 * i - FIRST) / s["turn"] - 5, 18.0)) for i in range(5)]


def trunk_fn(s):
    R_, H, P_ = s["R"], s["H"], s.get("P", 0)
    roots = [(a, h, 13.0, 2.6) for a, h in major_roots(s)] + [(-24, 15, 8, 1.0), (24, 11, 7, 0.7)] if P_ else []

    def rho(th, z):
        t = rad(th)
        base = R_ * (1.0 - 0.24 * smooth(P_ + 12, 0.42 * H, z) - 0.20 * smooth(0.40 * H, 0.62 * H, z))
        amp = 0.9 + 1.3 * smooth(P_ + 8, P_ + 30, z)
        ph = 0.030 * z + 0.5 * math.sin(2 * t + 0.02 * z)
        rid = abs(math.cos(5 * t + ph))
        fine = abs(math.cos(9 * t - ph * 1.7 + 1.1))
        r = base + amp * (0.75 * rid ** 0.8 + 0.35 * fine ** 0.8 - 0.78)
        r += 0.35 * amp * noise.noise(V((math.cos(t) * 2.2, math.sin(t) * 2.2, z * 0.045)))
        for a, h, w, k in roots:
            if z < h:
                r += k * (1 - z / h) ** 1.8 * math.exp(-(angdiff(th, a) / w) ** 2)
        return r

    def axis(z):
        u = max(0.0, z - (P_ + 14))
        return V((2.6 * math.sin(u * 0.038) * min(1, u / 30), 2.0 * math.sin(u * 0.05 + 0.6) * min(1, u / 30), 0))

    def at(th, z):
        return axis(z) + pol(th, rho(th, z), z)

    def normal(th, z):
        a = at(th + 1.2, z) - at(th - 1.2, z)
        b = at(th, z + 0.5) - at(th, z - 0.5)
        n = b.cross(a)
        return n.normalized() if n.dot(pol(th, 1)) > 0 else -n.normalized()
    return at, normal, rho, axis


def bark_shell(p, at, normal, zs, ns=72, tint=SILVER, periods=9, gap=None, shade=None):
    """Bark surface between the heights zs; gap(z) = half angle of the door cut (columns are squeezed beside it)."""
    zs = [float(z) for z in zs]
    per = 6
    grid = []
    for z in zs:
        g = gap(z) if gap else 0.0
        row = []
        for j in range(ns + 1):
            th = g + (360 - 2 * g) * j / ns
            c = tint
            if shade:
                k = shade(th, z)
                c = tuple(x * k for x in tint)
            row.append(p.vert(at(th, z), c, normal(th, z)) if (j < ns or g > 0.01) else row[0])
        grid.append(row)
    for i in range(len(zs) - 1):
        for j in range(ns):
            u0, v0 = (j % (ns // periods)) / (ns // periods), (i % per) / per
            u1, v1 = u0 + periods / ns, v0 + 1 / per
            q = (grid[i][j + 1], grid[i][j], grid[i + 1][j], grid[i + 1][j + 1])
            uv = tuple(cell_uv("root bark", a, b) for a, b in ((u1, v0), (u0, v0), (u0, v1), (u1, v1)))
            ids = []
            quv = []
            for k, w in zip(q, uv):
                if k not in ids:
                    ids.append(k)
                    quv.append(w)
            if len(ids) >= 3:
                p.face(ids, "root bark", quv)
    return grid


def groove(rho, s):
    """Vertex tint of the bark: dark in the furrows, moss-dark at the ground."""
    def f(th, z):
        r = rho(th, z)
        around = sum(rho(th + d, z) for d in (-9, -4, 4, 9)) / 4
        return max(0.55, min(1.0, 0.9 + 0.30 * (r - around)))
    return f


def door_gap(z):
    """Half angle of the pointed root door at height z."""
    if z <= 7.5:
        return 17.5
    if z >= DOOR_TOP:
        return 0.0
    return 17.5 * math.cos(math.pi / 2 * ((z - 7.5) / (DOOR_TOP - 7.5)) ** 1.25)


def root_path(s, a, h, rnd, reach):
    """Twisting root: along the builder's wedge under the stair, then half buried in the ground."""
    R_ = s["R"]
    w = rnd.uniform(-1, 1)
    pts = [pol(a, R_ - 1.0, h * 0.95), pol(a + w, R_ + 2.2, h * 0.60), pol(a + 3 * w, R_ + 6.5, h * 0.24),
           pol(a + 1 * w, R_ + 11.5, 0.5), pol(a - 5 * w, R_ + 16, -0.15), pol(a - 9 * w, R_ + reach - 1, -3.4)]
    return curve(pts, 15)


def make_trunk(s):
    at, normal, rho, axis = trunk_fn(s)
    sh = groove(rho, s)
    R_, H, P_ = s["R"], s["H"], s["P"]
    rnd = random.Random(11 if s["key"] == "s" else 23)
    parts = []
    # foot with the pointed door
    foot = P("foot", seed=3)
    zs = [0, 2, 4, 6, 7.5, 8.8, 10, 11, 12, 12.6, 13.0, 15, 17.5, 20, 22.5, 25]
    outer = bark_shell(foot, at, normal, zs, gap=door_gap, shade=sh)
    ri = R_ - 2.5
    # jamb: from the bark to the room wall
    inz = [z for z in zs if z <= 13.0]
    for side in (0, -1):
        for i in range(len(inz) - 1):
            zA, zB = inz[i], inz[i + 1]
            gA, gB = door_gap(zA) * (1 if side == 0 else -1), door_gap(zB) * (1 if side == 0 else -1)
            q = [at(gA, zA), at(gB, zB), pol(gB, ri - 0.1, zB), pol(gA, ri - 0.1, zA)]
            ids = [foot.vert(c, BARK2) for c in q]
            if side != 0:
                ids.reverse()
            foot.face(ids, "root bark")
    parts.append(foot)
    # hollow root room (seen from inside): wall, ribs, ceiling
    room = P("room", seed=5)
    ns = 36
    rz = [0, 3, 6, 7.5, 9, 10.5, 12, 13, 16, 19, 21.6]
    grid = []
    for z in rz:
        g = door_gap(z)
        grid.append([room.vert(pol(g + (360 - 2 * g) * j / ns, ri - 0.25 * abs(math.sin(j * 1.7 + z * 0.2)) - 3.5 * smooth(15, 23, z), z),
                               (0.74, 0.64, 0.52)) for j in range(ns + 1)])
    for i in range(len(rz) - 1):
        for j in range(ns):
            u0, v0, v1 = (j % 6) / 6, rz[i] / 22, rz[i + 1] / 22
            room.face((grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]), "birch timber",
                      [cell_uv("birch timber", a_, b_) for a_, b_ in ((u0, v0), (u0 + 1 / 6, v0), (u0 + 1 / 6, v1), (u0, v1))])
    top = room.vert((0, 0, 21.9), (0.7, 0.66, 0.6))
    for j in range(ns):
        room.face((grid[-1][j], grid[-1][j + 1], top), "root bark")
    for j in range(8):
        a = 45 * j + 22.5
        path = curve([pol(a, ri - 0.2, 0), pol(a + 3, ri - 0.5, 9), pol(a - 2, ri - 2.0, 16), pol(a, ri - 6.5, 20.4), pol(a, 1.0, 20.6)], 9)
        room.tube(path, [0.75, 0.6, 0.5, 0.5, 0.45, 0.45, 0.4, 0.4, 0.35, 0.3], 5, "birch timber", OAKY)
    room.lathe([(0.0, 17.4), (0.5, 17.6), (0.7, 20.8), (0.0, 21.0)], 6, "gold leaf trim")
    # floor: paved disc with a gold inlay star
    room.lathe([(0.0, -0.5), (ri + 0.6, -0.5), (ri + 0.6, 0.06), (0.0, 0.07)], 32, "ornament paving", (0.9, 0.9, 0.86))
    # bench and shelf where the builder has its table and shelf
    room.lathe([(0.0, 0.05), (1.3, 0.05), (0.8, 0.5), (0.7, 1.7), (2.2, 2.1), (2.35, 2.4), (0.0, 2.42)], 12, "warm plank", OAKY,
               Matrix.Translation(pol(180, R_ - 9, 0)))
    m = ring_frame(110, R_ - 4, 0)
    for z in (1.6, 3.6, 5.6):
        room.add_bm(C.bm_box((6, 1.4, 0.25)), "birch timber", OAKY, m @ Matrix.Translation((0, 0, z)), 0.06)
    for x in (-2.9, 2.9):
        room.add_bm(C.bm_box((0.3, 1.4, 6.0)), "birch timber", IVORY, m @ Matrix.Translation((x, 0, 3)), 0.06)
    parts.append(room)
    lampy = P("room lamp", glow="amber")
    lampy.lathe([(0.0, 14.9), (0.8, 16.0), (0.9, 16.9), (0.4, 17.7), (0.0, 17.8)], 8, None)
    parts.append(lampy)
    # roots
    for n, group in enumerate(((0, 1, 2), (3, 4), "door side", "stair side")):
        r = P(f"roots {n + 1}", seed=40 + n)
        if isinstance(group, str):
            spec = [(-27, 13.5, 1.25), (27, 6.0, 0.9)] if group == "door side" else \
                [(a, max(1.0, (a - FIRST) / s["turn"] - 3.2) * 0.8, 1.0) for a in (62, 88, 112, 136, 156)]
            for a, h, w in spec:
                path = root_path(s, a, h, rnd, rnd.uniform(19, 24))
                r.tube(path, [w * lerp(1.0, 0.28, i / 15) * min(1, 0.7 + 0.15 * i) for i in range(16)], 7, "root bark", SILVER, 1.5, 0.12)
                k = rnd.choice((-1, 1))
                sub = curve([path[8], path[9] + pol(a + k * 90, 2.5, 0.0), path[10] + pol(a + k * 80, 6.5, -0.4), path[11] + pol(a + k * 70, 9, -1.6)], 6)
                r.tube(sub, [w * lerp(0.6, 0.2, i / 6) for i in range(7)], 5, "root bark", BARK2, 1.5, 0.1)
        else:
            for g in group:
                a, h = major_roots(s)[g]
                path = root_path(s, a, h, rnd, 23)
                r.tube(path, [2.5 * lerp(1.0, 0.16, (i / 15) ** 0.8) * min(1, 0.5 + 0.2 * i) for i in range(16)], 9, "root bark", SILVER, 1.2, 0.10, (0.8, 1.15), side=None)
                for k in (-1, 1):          # strands that wind around the main root and part from it
                    st = [q + pol(a + 90 * k, 1.4 - 0.05 * i + 0.7 * math.sin(i * 0.9 + k), 0.6 * math.cos(i * 0.9 + k)) for i, q in enumerate(path[1:9])]
                    st += [path[9 + j] + pol(a + 90 * k, 2.0 + 2.2 * j, -0.2 - 0.35 * j) for j in range(5)]
                    r.tube(st, [0.95 * lerp(1.0, 0.25, i / 12) for i in range(13)], 6, "root bark", BARK2, 1.5, 0.12)
        parts.append(r)
    # shaft
    z0, z1, z2 = 25.0, P_ + 32, 0.62 * H
    lo = P("shaft lower", seed=7)
    bark_shell(lo, at, normal, [lerp(z0, z1, i / 18) for i in range(19)], shade=sh)
    hi = P("shaft upper", seed=8)
    bark_shell(hi, at, normal, [lerp(z1, z2, i / 18) for i in range(19)], shade=sh)
    cap = [hi.vert(at(360 * j / 36, z2), BARK2) for j in range(36)]
    mid = hi.vert(axis(z2) + V((0, 0, z2 + 3)), BARK2)
    for j in range(36):
        hi.face((cap[(j + 1) % 36], cap[j], mid), "root bark")
    knot_holes(lo, at, normal, [(200, P_ + 21), (330, P_ + 17)], 2.0)
    parts += [lo, hi]
    vines = P("climbers", seed=9)                       # old stems grown around the trunk up to the first limbs
    for k, (a0, da, z1_, w) in enumerate(((28, 60, 0.40 * H, 1.35), (118, -50, 0.42 * H, 1.25), (205, 75, 0.45 * H, 1.45), (300, -65, 0.40 * H, 1.3))):
        path = []
        for i in range(23):
            t = i / 22
            th, z = a0 + da * t + 5 * math.sin(t * 9 + k), lerp(P_ - 1.0, z1_, t)
            path.append(at(th, z) - normal(th, z) * (0.45 * w * (1 - 0.5 * t)))
        vines.tube(path, [w * lerp(1.0, 0.45, i / 22) for i in range(23)], 7, "root bark", BARK2, 1.5, 0.12)
    parts.append(vines)
    limbs, tips = make_limbs(s, axis, rnd)
    parts += limbs
    snaps = [{"name": f"canopy-{i + 1}", "use": k, "positionStuds": [round(c, 2) for c in q], "scale": round(sc, 2)} for i, (q, k, sc) in enumerate(tips)]
    return parts, dict(snaps=snaps, col=[("room and stair core", "Hull", "the builder's trunk staves, drums and root wedges are the collision")])


def knot_holes(p, at, normal, spots, r):
    """Old branch scars: a raised ring with a dark eye."""
    for th, z in spots:
        c, n = at(th, z), normal(th, z)
        a = n.cross(V((0, 0, 1))).normalized()
        b = a.cross(n)
        ring = [c + a * (r * 0.8 * math.cos(rad(t))) + b * (r * 1.15 * math.sin(rad(t))) + n * 0.1 for t in range(0, 361, 30)]
        p.tube(ring, 0.55, 5, "root bark", BARK2, 1.5, 0.1)


def limb(p, base, az, length, rise, r0, rnd, sub=2, wig=2.0, sides=10, tipk="silver", scale=1.0):
    """One swinging limb with side branches; returns the canopy points."""
    d = pol(az, 1)
    n = pol(az + 90, 1)
    w1, w2 = rnd.uniform(-wig, wig), rnd.uniform(-wig, wig)
    ctrl = [base - V((0, 0, 1.6 * r0)) - d * (0.5 * r0), base + d * (0.20 * length) + V((0, 0, 0.13 * rise)) + n * w1 * 0.4,
            base + d * (0.46 * length) + V((0, 0, 0.30 * rise)) + n * w1 * 1.6,
            base + d * (0.74 * length) + V((0, 0, 0.58 * rise)) + n * w2,
            base + d * (0.92 * length) + V((0, 0, 0.92 * rise)) + n * w2 * 2.2]
    pts = curve(ctrl, 14)
    rs = [max(0.45, r0 * (1.25 * math.exp(-i * 0.55) * 0.75 + (1 - i / 14) ** 0.85 * 0.95 + 0.07)) for i in range(15)]
    rs[0], rs[1] = 0.9 * r0, 1.35 * r0                  # the start stays inside the trunk
    p.tube(pts, rs, sides, "root bark", SILVER, 1.0, 0.07)
    # winding strands on the thick part
    for k in (0, 1):
        st = []
        for i in range(0, 9):
            t = pts[i + 1] - pts[i]
            a = t.cross(V((0, 0, 1))).normalized()
            b = a.cross(t).normalized()
            ph = 0.75 * i + math.pi * k
            st.append(pts[i] + (a * math.cos(ph) + b * math.sin(ph)) * rs[i] * 0.86)
        p.tube(st, [rs[i] * 0.33 for i in range(9)], 5, "root bark", BARK2, 1.5, 0.1)
    tips = [(pts[-1], tipk, scale)]
    for j in range(sub):
        i = 6 + 3 * j
        k = 1 if (j + int(az)) % 2 else -1
        da = pol(az + k * rnd.uniform(48, 72), 1)
        ln = length * rnd.uniform(0.38, 0.48)
        q = curve([pts[i], pts[i] + da * (0.35 * ln) + V((0, 0, 0.10 * ln)), pts[i] + da * (0.7 * ln) + V((0, 0, 0.36 * ln)) + d * (0.1 * ln),
                   pts[i] + da * ln + V((0, 0, 0.62 * ln)) + d * (0.25 * ln)], 8)
        p.tube(q, [max(0.3, rs[i] * 0.62 * (1 - u / 8.8)) for u in range(9)], 7, "root bark", BARK2, 1.4, 0.1)
        tips.append((q[-1], tipk, scale * rnd.uniform(0.72, 0.9)))
        tw = curve([q[4], q[4] + d * (0.18 * ln) + V((0, 0, 0.12 * ln)), q[4] + d * (0.38 * ln) - da * (0.05 * ln) + V((0, 0, 0.34 * ln))], 5)
        p.tube(tw, [max(0.18, rs[i] * 0.26 * (1 - u / 6)) for u in range(6)], 5, "root bark", BARK2, 1.4)
    return tips


def make_limbs(s, axis, rnd):
    k, H, P_ = s["R"] / 16.0, s["H"], s["P"]
    plan = [(40, 0.37, 46, 34, 4.4, 2, "silver", 1.0), (122, 0.41, 48, 32, 4.4, 2, "silver", 1.0), (212, 0.38, 47, 36, 4.6, 2, "gold", 0.95),
            (300, 0.43, 46, 32, 4.4, 2, "silver", 1.0),
            (8, 0.54, 44, 36, 4.8, 2, "gold", 1.0), (78, 0.57, 42, 40, 4.6, 2, "silver", 1.05), (160, 0.55, 45, 38, 4.9, 2, "silver", 1.05),
            (248, 0.58, 43, 42, 4.7, 2, "silver", 1.05), (330, 0.56, 42, 42, 4.6, 2, "silver", 1.05),
            (55, 0.60, 20, 52, 4.8, 2, "silver", 1.1), (180, 0.60, 22, 50, 4.8, 2, "gold", 1.0), (290, 0.60, 21, 51, 5.0, 2, "silver", 1.1)]
    quads = {}
    for e in plan:
        quads.setdefault((0 if e[1] < 0.5 else 1 if e[1] < 0.6 else 2, int(e[0] // 180)), []).append(e)
    parts, tips = [], []
    split = [[e] for k, g in sorted(quads.items()) for e in g] + [g for k, g in sorted(quads.items()) if k[0] > 2]
    for q, group in enumerate(split):               # one mesh per limb: streaming extent below 64 studs
        p = P(f"limb {q + 1}", seed=60 + q)
        for az, z, ln, rise, r0, sub, kind, sc in group:
            z = z * H
            inn = (0.58 if z < 0.5 * H else 0.30) * s["R"] - 0.5 * r0
            base = axis(z) + pol(az, max(2.0, inn), z)
            kl = min(k, 1.0 + 0.3 * (k - 1))             # the limbs of L stay below the 64-stud streaming extent
            tips += limb(p, base, az, ln * kl, rise * kl, r0 * k, rnd, sub, 2.2 * kl, 10, kind, sc * k)
        parts.append(p)
    # crown tufts that close the middle
    for az, r, z, kind in ((30, 20, 0.80, "silver"), (150, 22, 0.82, "silver"), (270, 21, 0.80, "silver"), (0, 4, 1.01, "silver"), (130, 11, 0.97, "silver"), (250, 12, 0.96, "silver"), (190, 14, 0.93, "silver"), (90, 16, 0.92, "silver"), (215, 30, 0.72, "silver"), (100, 30, 0.73, "silver"), (350, 27, 0.74, "silver")):
        tips.append((pol(az, r * k, z * H), kind, 1.0 * k))
    return parts, tips


def make_mound(s):
    """Quarter of the foot mound: paving, stone rim and mossy terraces on the builder's round steps."""
    p = P("mound", seed=9)
    r0 = s["inner"] + 5
    prof = [(s["R"] - 1.5, 0.05), (r0 - 9, 0.05), (r0 - 3.4, 0.05), (r0 - 3.3, 0.32), (r0 - 0.5, 0.32), (r0 - 0.1, 0.1), (r0, -0.9)]
    cells = ["ornament paving", "ornament paving", "ivory ashlar", "ivory ashlar", "ivory ashlar", "ivory ashlar"]
    r = r0
    for i in range(1, 6):
        prof += [(r + 2.4, -i + 0.06), (r + 2.95, -i - 0.12)]
        cells += ["moss vine", "moss vine"]
        r += 3
        if i < 5:
            prof.append((r + 0.1, -i - 0.9))
            cells.append("moss vine")
    prof.append((r + 0.5, -7.0))
    cells.append("moss vine")
    n = 18
    grid = []
    for i, (q, z) in enumerate(prof):
        row = []
        for j in range(n + 1):
            a = 90 * j / n
            wob = 0 if i < 7 else 0.55 * noise.noise(V((a * 0.11, i * 0.4, 3))) * (0 if j in (0, n) else 1)
            tint = (0.95, 0.95, 0.92) if i < 6 else (0.85, 0.95, 0.75)
            row.append(p.vert(pol(a, q + wob * 1.2, z + wob * 0.25), tint))
        grid.append(row)
    for i in range(len(prof) - 1):
        for j in range(n):
            p.face((grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]), cells[i])
    rnd = random.Random(4)
    for i in range(6):                                  # half-sunk edge stones
        a, q = rnd.uniform(3, 87), r0 + rnd.uniform(1, 12)
        z = -math.floor((q - r0) / 3) - 1
        size = rnd.uniform(1.0, 2.4)
        p.add_bm(C.bm_rock((size * 1.5, size, size * 0.7), i, 1, 0.22, False), "ivory ornament", (0.62, 0.66, 0.64),
                 Matrix.Translation(pol(a, q, z + 0.15)) @ Matrix.Rotation(rnd.uniform(0, 6), 4, "Z"))
    return [p], {}


# ================================================================ foliage
LEAVES = {"silver": [("ivory ornament", (0.88, 1.0, 0.84), 5), ("ivory ornament", (0.70, 0.88, 0.62), 4), ("leaf shingle light", (0.95, 0.98, 1.0), 4),
                     ("moss vine", (1.0, 1.0, 1.0), 1), ("gold leaf trim", (0.95, 0.95, 0.75), 1)],
          "gold": [("gold leaf trim", (1.0, 0.94, 0.74), 6), ("gold leaf trim", (0.95, 0.74, 0.48), 3), ("leaf litter", (1.0, 1.0, 0.9), 2),
                   ("leaf shingle light", (1.0, 0.95, 0.7), 2)]}


def make_canopy(kind, seed):
    """Leaf crown about 44 wide: folded single leaves on overlapping lobes, no smooth surface. Dark core shapes only close gaps."""
    rnd = random.Random(seed)
    lobes = [(V((0, 0, 1.5)), 11.0, 0.62)]
    for i in range(9):
        a = 40 * i + rnd.uniform(-14, 14)
        lobes.append((pol(a, rnd.uniform(10.5, 15.5), rnd.uniform(-3.6, 2.4)), rnd.uniform(5.4, 8.0), rnd.uniform(0.55, 0.72)))
    for i in range(4):
        lobes.append((pol(90 * i + rnd.uniform(-25, 25), rnd.uniform(4, 8), rnd.uniform(5.0, 7.5)), rnd.uniform(5.2, 7.0), 0.66))
    dark = (0.30, 0.42, 0.26) if kind == "silver" else (0.50, 0.40, 0.20)
    low, up = P("leaves low", ao=False, seed=seed, angle=180), P("leaves up", ao=False, seed=seed, angle=180)
    for i, (c, q, sq) in enumerate(lobes):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=2 if i == 0 else 1, radius=1.0)
        for v in bm.verts:
            d = 0.64 * (1 + 0.45 * noise.noise(v.co * 1.7 + V((seed + i, 0, 0))))
            v.co = V((v.co.x * q * d, v.co.y * q * d, v.co.z * q * sq * d))
        low.add_bm(bm, "moss vine" if kind == "silver" else "leaf litter", dark, Matrix.Translation(c))
    bag = [m[:2] for m in LEAVES[kind] for _ in range(m[2])]
    area = [q * q * (0.5 + sq) for _c, q, sq in lobes]
    cen = V((0, 0, -7))
    tries = 0
    while (low.tris() < 2980 or up.tris() < 2980) and tries < 60000:
        tries += 1
        i = rnd.choices(range(len(lobes)), area)[0]
        c, q, sq = lobes[i]
        d = V((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0.15, 1)))
        if d.length < 1e-3:
            continue
        d.normalize()
        if d.z < -0.7 and rnd.random() < 0.5:
            continue
        pos = c + V((d.x * q, d.y * q, d.z * q * sq)) * rnd.uniform(0.80, 1.06)
        if any(k != i and ((pos.x - e.x) ** 2 + (pos.y - e.y) ** 2 + ((pos.z - e.z) / z) ** 2) < (0.82 * w) ** 2 for k, (e, w, z) in enumerate(lobes)):
            continue
        p = up if pos.z > 2.6 else low
        if p.tris() >= 2980:
            continue
        out = V((d.x, d.y, d.z / sq)).normalized()
        tan = V((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1)))
        tan = (tan - out * tan.dot(out)).normalized()
        ax = tan * 0.75 + out * rnd.uniform(0.05, 0.8) + V((0, 0, -0.45)) + V((d.x, d.y, 0)) * 0.45
        nr = out * 0.8 + V((0, 0, 0.5)) + tan * rnd.uniform(-0.35, 0.35)
        ln = rnd.uniform(2.0, 3.8)
        light = max(0.42, min(1.0, 0.70 + 0.32 * d.z + 0.025 * (pos.z - 1) + rnd.uniform(-0.12, 0.12)))
        cell, tn = rnd.choice(bag)
        p.leaf(pos - ax.normalized() * ln * 0.35, ax, nr, ln, ln * rnd.uniform(0.40, 0.54), cell, tuple(x * light for x in tn), rnd.uniform(0, 0.78), rnd.uniform(0, 0.72), cen)
    return [low, up], dict(col=[])


def sprig(p, at, rnd, n, spread, size=(0.5, 0.95), kind="silver"):
    """Loose tuft of leaves around a point on a branch."""
    bag = [m[:2] for m in LEAVES[kind] for _ in range(m[2])]
    for _ in range(n):
        d = V((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1))).normalized()
        ln = rnd.uniform(*size)
        cell, tn = rnd.choice(bag)
        g = rnd.uniform(0.62, 1.0)
        p.leaf(V(at) + d * spread * rnd.uniform(0.35, 1.0), d * 0.7 + V((0, 0, -0.7)), V((d.x, d.y, 0.8)), ln, ln * 0.62, cell, tuple(c * g for c in tn),
               rnd.uniform(0, 0.85), rnd.uniform(0, 0.85), V(at) - V((0, 0, 1)), True)


def make_vine():
    """Hanging leaf strands for deck edges and limbs, pivot at the top."""
    rnd = random.Random(5)
    p = P("strands", ao=False, seed=5, angle=180)
    for i in range(7):
        x = -3.6 + 1.2 * i + rnd.uniform(-0.3, 0.3)
        ln = rnd.uniform(5, 12.5)
        ph = rnd.uniform(0, 6)
        path = [V((x + 0.25 * math.sin(ph + k * 0.8), 0.25 * math.cos(ph + k), -ln * k / 8)) for k in range(9)]
        p.tube(path, 0.07, 3, "bark dark", WHITE, 2.0)
        m = int(ln * 2.6)
        for k in range(m):
            t = k / m
            a = rnd.uniform(0, 360)
            q = path[int(t * 8)].lerp(path[min(8, int(t * 8) + 1)], t * 8 % 1)
            ax = (pol(a, 0.8) + V((0, 0, -0.8))).normalized()
            nr = (pol(a, 0.6) + V((0, 0, 0.7)))
            nr = (nr - ax * nr.dot(ax)).normalized()
            l2 = rnd.uniform(0.7, 1.3) * (1.1 - 0.4 * t)
            cell, tn = rnd.choice([m_[:2] for m_ in LEAVES["silver"] for _ in range(m_[2])])
            g = rnd.uniform(0.7, 1.0)
            p.leaf(q, ax, nr, l2, l2 * 0.6, cell, tuple(c * g for c in tn), rnd.uniform(0, 0.85), rnd.uniform(0, 0.85), None, True)
    return [p], dict(col=[])


# ================================================================ platforms
def deck_sector(name, r_in, r_out, half, r0, boards, seed, lace=True, split=None):
    """Radial boards with an inlaid band, a carved rim and joists; pivot on the deck surface at radius r0."""
    p = P(name, seed=seed)
    rnd = random.Random(seed)
    bands = [(r_in, split - 0.55), (split + 0.55, r_out - 1.3)] if split else [(r_in, r_out - (1.3 if lace else 0.0))]
    for bi, (a0, a1) in enumerate(bands):
        n = boards if bi == len(bands) - 1 or not split else max(3, round(boards * (a0 + a1) / (bands[-1][0] + bands[-1][1])))
        for i in range(n):
            x0, x1 = -half + 2 * half * i / n, -half + 2 * half * (i + 1) / n
            g0, g1 = math.degrees(0.05 / a0), math.degrees(0.05 / a1)
            zj = -rnd.uniform(0.0, 0.09)
            k = rnd.uniform(0.78, 1.0)
            e0, e1 = a0 + rnd.uniform(0, 0.12), a1 - rnd.uniform(0, 0.12)
            bm = bmesh.new()
            tp = [arc(x0 + g0, e0, zj, r0), arc(x1 - g0, e0, zj, r0), arc(x1 - g1, e1, zj, r0), arc(x0 + g1, e1, zj, r0)]
            vt = [bm.verts.new(q) for q in tp]
            vb = [bm.verts.new(q - V((0, 0, 0.55))) for q in tp]
            bm.faces.new(vt)
            bm.faces.new(list(reversed(vb)))
            for k2 in range(4):
                bm.faces.new((vt[k2], vb[k2], vb[(k2 + 1) % 4], vt[(k2 + 1) % 4]))
            cell = "warm plank" if rnd.random() < 0.22 else "birch timber"
            tone = tuple(c * k for c in ((0.92, 0.88, 0.84) if cell == "birch timber" else (0.80, 0.90, 1.0)))
            u0, u1 = p._uwin("birch timber", 2) if cell == "birch timber" else ((lambda b: ((b * 40 + 10) / 240, (b * 40 + 46) / 240))(rnd.randrange(5)))
            v0 = rnd.uniform(0, 0.25)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            C._bevel(bm, 0.05)
            bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
            bm.verts.index_update()
            base = len(p.co)
            for v in bm.verts:
                p.vert(v.co.copy(), tone)
            for f in bm.faces:                       # grain runs outwards along each board
                uv = []
                for v in f.verts:
                    ang = math.degrees(math.atan2(v.co.x, v.co.y + r0))
                    rr = math.hypot(v.co.x, v.co.y + r0)
                    uv.append(cell_uv(cell, lerp(u0, u1, max(0, min(1, (ang - x0) / (x1 - x0)))), v0 + (rr - a0) / 21.0 + (0.03 if v.co.z < zj - 0.3 else 0)))
                p.face([base + v.index for v in f.verts], cell, uv)
            bm.free()
    steps = 6
    def arcline(q, z, h=half):
        return [arc(-h + 2 * h * i / steps, q, z, r0) for i in range(steps + 1)]
    if split:
        p.sweep(arcline(split, -0.24), 1.0, 0.5, "gold leaf trim", GOLD, None, 0.12)
    for q in ([lerp(r_in, r_out, 0.18), lerp(r_in, r_out, 0.62)] if r_out - r_in > 9 else [lerp(r_in, r_out, 0.5)]):
        p.sweep(arcline(q, -1.0), 0.8, 0.9, "birch timber", OAKY, None, 0.0)
    if lace:
        p.sweep(arcline(r_out - 0.65, -0.30), 1.3, 1.25, "birch timber", IVORY, None, 0.2)
        p.sweep(arcline(r_out - 0.15, -1.15), 0.5, 0.45, "gold leaf trim", GOLD, None, 0.2)
        m = 3 if half < 12 else 3
        for i in range(m):                           # pointed lace arches with drops below the rim
            a0, a1 = -half + 2 * half * i / m, -half + 2 * half * (i + 1) / m
            am, q = (a0 + a1) / 2, r_out - 0.35
            for x, y in ((a0, am), (a1, am)):
                p.sweep([arc(lerp(x, y, t), q, z, r0) for t, z in ((0, -3.6), (0.10, -2.6), (0.38, -1.9), (0.72, -1.5), (1, -1.0))], 0.34, [0.5, 0.42, 0.38, 0.34, 0.3],
                        "birch timber", IVORY, None, 0.0)
            p.lathe([(0, -4.6), (0.16, -4.1), (0.34, -3.7), (0.12, -3.3), (0, -3.2)], 5, "gold leaf trim", GOLD, Matrix.Translation(arc(a0 + 0.01, q, 0, r0)))
    return p


def make_platform(s):
    r0 = (s["inner"] + s["outer"]) / 2
    return [deck_sector("deck", s["inner"], s["outer"], 10.0, r0, 9, 31, True, s["inner"] + 9.0)], {}


def make_inner(s):
    r0 = (s["R"] + s["inner"]) / 2
    return [deck_sector("deck", s["R"] - 0.6, s["inner"] + 0.1, 10.0, r0, 6, 33, False)], {}


def make_slim_deck():
    return [deck_sector("deck", NEIGHBOUR["R"] - 0.7, NEIGHBOUR["inner"], 15.0, 16.0, 8, 35, True, 14.5)], {}


def make_bracket(kind):
    """Curved support below the deck. Pivot: trunk surface (radius R - 1) at deck height; +Y = outwards."""
    p = P("bracket", seed=51)
    side = V((1, 0, 0))
    if kind == "slim":
        main = curve([(0, -1, -13.5), (0, 1.0, -11), (0, 4.0, -6.0), (0, 8.5, -3.2), (0, 12.8, -1.3)], 12)
        w, sc = 1.5, 0.55
    elif kind == "low":            # passes below the stair, for angles above 200
        main = curve([(0, -0.3, -24), (0, 3, -20.5), (0, 9, -18.2), (0, 16, -16.5), (0, 22, -11), (0, 26, -5), (0, 30.6, -1.2)], 18)
        w, sc = 2.3, 1.0
    else:
        main = curve([(0, -0.3, -20), (0, 1.0, -16), (0, 5.5, -9.5), (0, 13, -5.2), (0, 21, -3.1), (0, 29.0, -1.2)], 16)
        w, sc = 2.2, 1.0
    n = len(main)
    p.tube(main, [w * 0.5 * (1.15 - 0.80 * i / (n - 1)) for i in range(n)], 8, "root bark", SILVER, 1.4, 0.06, (0.85, 1.2), side)
    for k in (0, 1):               # two strands wind around the rib
        st = []
        for i in range(n):
            t = main[min(i + 1, n - 1)] - main[max(i - 1, 0)]
            b = t.cross(side).normalized()
            ph = i * 0.7 + math.pi * k
            q = w * 0.5 * (1.15 - 0.62 * i / (n - 1))
            st.append(main[i] + (side * math.cos(ph) * 0.95 + b * math.sin(ph) * 1.15) * q)
        p.tube(st, [0.30 * w * (1 - 0.5 * i / n) for i in range(n)], 5, "root bark", BARK2, 2.0)
    # tendril that leaves the rib and rolls up under the deck
    i = int(n * 0.36)
    b0, tg = main[i], (main[i + 1] - main[i]).normalized()
    top = main[-1].z - 1.6 * sc
    c = V((0, b0.y + 3.4 * sc, min(top - 2.2 * sc, b0.z + (6.2 if kind != "slim" else 3.4))))
    p.tendril(b0, tg + V((0, 0, 0.8)), c, 1.9 * sc, -1.3, (0, 1, 0), (0, 0, 1), 0.85 * sc, "birch timber", IVORY)
    j = int(n * 0.62)
    p.tendril(main[j], tg + V((0, 0, -0.6)), main[j] + V((0, 2.6 * sc, -2.4 * sc)), 1.1 * sc, 1.2, (0, 1, 0), (0, 0, 1), 0.55 * sc, "birch timber", IVORY)
    p.leaf_plate(main[-3] + V((0, 0, -0.4)), (0, 0.5, -1), (0, 1, 0.4), 2.6 * sc, 1.3 * sc, "gold leaf trim", GOLD)
    return [p], dict(col=[])


def make_hanger():
    """Twisted hanger from the trunk down to the rim, where the stair leaves no room for a bracket."""
    p = P("hanger", seed=53)
    a, b = V((0, 0, 26)), V((0, 33, -0.4))
    pts = [a.lerp(b, i / 16) + V((0, 0, -4.2 * math.sin(math.pi * i / 16) * (1 - 0.35 * i / 16))) for i in range(17)]
    for k in range(3):
        st = [q + V((math.cos(i * 0.9 + k * 2.09) * 0.36, 0, math.sin(i * 0.9 + k * 2.09) * 0.36)) for i, q in enumerate(pts)]
        p.tube(st, [lerp(0.55, 0.26, i / 16) for i in range(17)], 5, "root bark", BARK2 if k else SILVER, 2.0, 0.06)
    p.tendril(pts[13], V((0, 1, 0.3)), pts[13] + V((0, 2.2, 1.9)), 1.0, 1.2, (0, 1, 0), (0, 0, 1), 0.5, "birch timber", IVORY)
    for i in (3, 7, 11):
        p.leaf_plate(pts[i] + V((0, 0, -0.3)), (0.3 if i % 2 else -0.3, 0.3, -1), (0, 1, 0.3), 2.2, 1.0, "moss vine")
    return [p], dict(col=[])


def rail_section(p, length, y_of, z_of, bays, post=True, height=3.4, tint=IVORY):
    """Elvish railing along local X: undulating hand rail over crossing ogives. y_of(x), z_of(x) follow the edge."""
    def q(t, h, off=0.0):
        x = (t - 0.5) * length
        return V((x, y_of(x) + off, z_of(x) + h))
    n = 10
    p.sweep([q(i / n, height + 0.30 * abs(math.cos(math.pi * i / n)) ** 2 - 0.12) for i in range(n + 1)], 0.62, 0.42, "birch timber", tint, None, 0.25)
    p.sweep([q(i / 6, 0.42) for i in range(7)], 0.36, 0.34, "birch timber", tint, None, 0.0)
    w = 1.0 / bays
    for i in range(-1, bays + 1):                       # crossing curves: each spans two bays
        for d in (1, -1):
            t0 = (i + 0.5) * w
            pts = []
            for k in range(6):
                u = k / 5
                t = t0 + d * w * (u ** 1.9)
                pts.append((t, 0.35 + (height - 0.35) * math.sin(u * math.pi / 2) ** 0.95))
            pts = [(t, h) for t, h in pts if -0.001 <= t <= 1.001]
            if len(pts) >= 3:
                p.tube([q(t, h, 0.07 * d) for t, h in pts], [0.14 - 0.012 * k for k in range(len(pts))], 4, "birch timber", tint, 2.0)
    for i in range(bays):
        c = q((i + 0.5) * w, 1.55)
        p.lathe([(0, -0.42), (0.20, 0), (0, 0.42)], 4, "gold leaf trim", GOLD, Matrix.Translation(c))
    if post:
        rail_post(p, q(0, 0), tint)


def rail_post(p, at, tint=IVORY):
    m = Matrix.Translation(at)
    p.lathe([(0, 0), (0.62, 0), (0.60, 0.35), (0.34, 0.7), (0.30, 1.7), (0.44, 2.6), (0.40, 3.3), (0.58, 3.7), (0.30, 4.0), (0.0, 4.05)], 8, "birch timber", tint, m)
    for k in range(4):                                  # bud finial
        a = 90 * k + 45
        p.leaf_plate(V(at) + pol(a, 0.16, 3.85), pol(a, 0.42, 1.0), pol(a, 1, -0.3), 1.35, 0.66, "gold leaf trim", GOLD, 0.1)


def make_railing(chord, r):
    """Railing over one chord of the ring (posts at the lower angle); bulges with the deck edge. Pivot: chord middle on the deck."""
    p = P("railing", seed=61)
    sag = math.sqrt(r * r - (chord / 2) ** 2)
    rail_section(p, chord, lambda x: math.sqrt(r * r - x * x) - sag, lambda x: 0.0, max(3, round(chord / 2.6)))
    return [p], dict(col=[("rail", (chord, 0.9, 3.8), (0, 0.3, 1.9))])


# ================================================================ stair
def make_stair(s, steps):
    """`steps` treads around the trunk with stringer and rail. Pivot: lower edge of the first tread, radius R, level below it."""
    turn, r0, r1 = s["turn"], s["R"], s["inner"]
    p = P("treads", seed=71)
    rnd = random.Random(71)
    for i in range(steps):
        a0, a1 = i * turn, (i + 1) * turn
        nose = 0.35
        out = []
        for r in (r0 - 1.0, lerp(r0, r1, 0.35), lerp(r0, r1, 0.7), r1 - 0.25):
            out.append((a0 - math.degrees(nose / r), r))
        back = [(a1 + math.degrees(0.12 / r), r) for r in (r1 - 0.05, lerp(r0, r1, 0.6), r0 - 1.0)]
        k = rnd.uniform(0.88, 1.0)
        bm = bmesh.new()
        top = [bm.verts.new(arc(a, r, i + 1, r0)) for a, r in out + back]
        bot = [bm.verts.new(arc(a, r, i + 0.45, r0)) for a, r in out + back]
        bm.faces.new(top)
        bm.faces.new(list(reversed(bot)))
        n = len(top)
        for j in range(n):
            bm.faces.new((top[j], bot[j], bot[(j + 1) % n], top[(j + 1) % n]))
        p.add_bm(bm, "birch timber", tuple(c * k for c in (0.98, 0.93, 0.86)), None, 0.10)
        # carved riser: thin plate and a small console under the tread
        am = (a0 + a1) / 2
        p.sweep([arc(am, r, i + 0.05, r0) for r in (r0 - 1, lerp(r0, r1, 0.5), r1 - 1.6)], 0.35, 0.85, "birch timber", OAKY, None, 0.0)
        p.sweep(curve([arc(am, r0 - 0.6, i - 2.6, r0), arc(am, r0 + 1.6, i - 1.5, r0), arc(am, r0 + 6.5, i - 0.25, r0)], 5), 0.55, [0.9, 0.85, 0.75, 0.6, 0.45, 0.35], "root bark", BARK2, None, 0.2)
    m = steps * 3
    for r, w, dz in ((r1 - 0.75, 0.85, -0.35), (r0 + 4.4, 0.7, -0.45)):   # winding stringers
        p.tube([arc(steps * turn * i / m, r, steps * i / m + dz, r0) for i in range(m + 1)], w * 0.6, 7, "root bark", SILVER, 1.5, 0.08, (0.8, 1.15))
    rail = P("rail", seed=72)
    r = r1 - 0.6
    half = steps * turn / 2
    length = 2 * r * math.sin(rad(half))
    mid = Matrix.Translation(arc(half, 0, 0, r0)) @ Matrix.Rotation(rad(-half), 4, "Z")
    rail_section(rail, length, lambda x: math.sqrt(max(0, r * r - x * x)), lambda x: steps * (x / length + 0.5) + 0.5, max(2, round(length / 2.6)), True, 3.2)
    rail.co = [mid @ c for c in rail.co]
    return [p, rail], dict(col=[("treads", "Hull", "one box per tread as in the builder")])


# ================================================================ houses
def lancet(x0, x1, z0, spring, apex, n=5):
    """Pointed arch outline from the lower left over the apex to the lower right."""
    cx, w = (x0 + x1) / 2, (x1 - x0) / 2
    left = [(x0, z0), (x0, spring)]
    for i in range(1, n + 1):
        t = i / n
        left.append((cx - w * math.cos(t * math.pi / 2) ** 0.85 if i < n else cx, lerp(spring, apex, math.sin(t * math.pi / 2) ** 1.15)))
    return left + [(2 * cx - x, z) for x, z in reversed(left[:-1])]


def window(p, glow, m, w, z0, spring, apex, frame=0.42, mull=1, lattice=None):
    """Pointed window in front of a wall: glowing pane, carved frame, tracery and sill. m maps (x, outwards y, z)."""
    o = lancet(-w / 2, w / 2, z0, spring, apex)
    ids = [glow.vert(m @ V((x, 0.10, z))) for x, z in o]
    c = glow.vert(m @ V((0, 0.10, spring)))
    for i in range(len(ids)):
        glow.face((ids[(i + 1) % len(ids)], ids[i], c), None)
    p.sweep([m @ V((x, 0.22, z)) for x, z in o], 0.55, frame, "birch timber", IVORY, m.to_3x3() @ V((0, 1, 0)), 0.2)
    for k in range(mull):
        x = (k + 1) / (mull + 1) * w - w / 2
        p.sweep([m @ V((x, 0.18, z0)), m @ V((x, 0.18, spring - 0.1))], 0.2, 0.2, "birch timber", IVORY, None, 0.0)
        e = w / (mull + 1)
        for d in (-1, 1):
            p.sweep(curve([m @ V((x, 0.18, spring - 0.1)), m @ V((x + d * e * 0.35, 0.18, spring + 0.45 * (apex - spring))), m @ V((x + d * e * 0.72, 0.18, lerp(spring, apex, 0.55)))], 3),
                    0.18, 0.18, "birch timber", IVORY, None, 0.0)
    if lattice is not None:                              # leaded panes: crossing bars, clipped to the lancet
        def inside(x, z):
            if z < z0 or abs(x) > w / 2:
                return False
            return z <= spring or z <= lerp(spring, apex, (1 - (abs(x) / (w / 2)) ** 1.6))
        step = 1.05
        for d in (-1, 1):
            c0 = z0 - w
            while c0 < apex + w:
                pts = [(x, c0 + d * x * 1.5) for x in [(-0.5 + i / 24) * w for i in range(25)]]
                run = [q for q in pts if inside(*q)]
                if len(run) > 3:
                    lattice.tube([m @ V((run[0][0], 0.13, run[0][1])), m @ V((run[-1][0], 0.13, run[-1][1]))], 0.045, 3, "gold leaf trim", GOLD)
                c0 += step
    p.sweep([m @ V((-w / 2 - 0.45, 0.35, z0 - 0.15)), m @ V((w / 2 + 0.45, 0.35, z0 - 0.15))], 0.8, 0.35, "ivory ornament", WHITE, None, 0.2)


ROOF_TOP, ROOF_EAVE = 28.5, 12.0


def gable_z(t):
    """Swooping roof line: t = 0 ridge, 1 eave."""
    return ROOF_TOP - (ROOF_TOP - ROOF_EAVE) * (1 - (1 - t) ** 1.9) + 0.9 * smooth(0.72, 1.0, t) ** 2


def make_walls(p, win, glow, gable, lat):
    """Shell on the builder's wall boxes: 14 x 12.8 outside, 0.8 thick, 8.4 wide pointed door towards -Y."""
    T_ = 0.8
    def head(half):
        if not gable:
            return [(half, WALL_H), (-half, WALL_H)]
        xs = [half * (1 - i / 7) for i in range(8)]
        right = [(x, gable_z(x / 9.8) - 0.35) for x in xs]
        return right + [(-x, z) for x, z in reversed(right[:-1])]
    arch = lancet(-OPEN_X, OPEN_X, 0.0, 6.6, OPEN_H, 6)
    front = [(-WALL_X, 0.0)] + arch + [(WALL_X, 0.0)] + head(WALL_X)
    p.plate(front, T_, "birch timber", IVORY, Matrix.Translation((0, -WALL_Y + T_ / 2, 0)))
    p.plate([(-WALL_X, 0), (WALL_X, 0)] + head(WALL_X), T_, "birch timber", IVORY, Matrix.Translation((0, WALL_Y - T_ / 2, 0)))
    for x in (-1, 1):
        p.box((T_, 2 * WALL_Y - 2 * T_, WALL_H), (x * (WALL_X - T_ / 2), 0, WALL_H / 2), "birch timber", IVORY, bevel=0)
    # floor, sill course and a carved band
    p.box((13.0, 12.0, 0.14), (0, 0, 0.05), "ornament paving", bevel=0)
    for x in (-1, 1):
        p.box((0.5, 13.6, 1.5), (x * 7.05, 0, 0.75), "ivory ashlar", (0.86, 0.9, 0.9), bevel=0.12)
        p.box((2.7, 0.5, 1.5), (x * 5.75, -6.5, 0.75), "ivory ashlar", (0.86, 0.9, 0.9), bevel=0.12)
        p.box((0.36, 13.2, 0.8), (x * 7.02, 0, 11.6), "gold inlay", bevel=0.06)
    p.box((14.4, 0.5, 1.5), (0, 6.45, 0.75), "ivory ashlar", (0.86, 0.9, 0.9), bevel=0.12)
    p.box((14.0, 0.36, 0.8), (0, 6.42, 11.6), "gold inlay", bevel=0.06)
    # windows: two lancets per side, a wide one at the back
    for x in (-1, 1):
        for y in (-2.9, 2.9):
            m = Matrix.Translation((x * WALL_X, y, 0)) @ Matrix.Rotation(rad(-90 * x), 4, "Z")
            window(win, glow, m, 2.5, 3.0, 7.0, 10.6, lattice=lat)
    window(win, glow, Matrix.Translation((0, WALL_Y, 0)), 5.4, 2.8, 6.6, 10.9, 0.5, 3, lat)
    for x in (-5.4, 5.4):
        window(win, glow, Matrix.Translation((x, WALL_Y, 0)), 1.7, 3.4, 6.6, 9.4, 0.36, 0, lat)


def make_frame(gable):
    """Living branches around the house, door arch, open door leaves and the small cabinet of the builder."""
    p = P("frame", seed=83)
    for x in (-1, 1):
        for y in (-1, 1):
            c = V((x * 7.15, y * 6.55, 0))
            path = curve([c + V((x * 0.9, y * 0.8, -0.3)), c + V((0, 0, 2.2)), c + V((x * 0.25, y * 0.1, 7)), c + V((0, 0, 11.0)), c + V((x * 1.3, y * 1.0, 13.4))], 9)
            p.tube(path, [0.95, 0.72, 0.6, 0.55, 0.52, 0.5, 0.48, 0.45, 0.4, 0.3], 7, "root bark", SILVER, 1.6, 0.08)
            wind = [q + V((math.cos(i * 1.0) * 0.55, math.sin(i * 1.0) * 0.55, 0)) for i, q in enumerate(path)]
            p.tube(wind, [0.34 - 0.02 * i for i in range(10)], 5, "root bark", BARK2, 2.0)
            foot = curve([c + V((0, 0, 1.4)), c + V((x * 1.1, y * 0.3, 0.4)), c + V((x * 2.2, y * 1.0, -0.2))], 4)
            p.tube(foot, [0.5, 0.42, 0.34, 0.26, 0.14], 5, "root bark", BARK2, 2.0)
    # door: two interlaced branches rise to a point and curl
    for x in (-1, 1):
        a = curve([(x * 4.9, -6.75, 0), (x * 4.65, -6.85, 4), (x * 4.5, -6.95, 7.2), (x * 2.9, -7.05, 10.8), (0, -7.1, 13.0), (-x * 1.5, -7.1, 14.3)], 14)
        p.tube(a, [0.58 - 0.022 * i for i in range(15)], 7, "root bark", SILVER, 1.8, 0.06)
        w = [q + V((math.cos(i * 0.9) * 0.42, math.sin(i * 0.9) * 0.42, 0)) for i, q in enumerate(a[:12])]
        p.tube(w, 0.2, 4, "birch timber", IVORY, 2.0)
        p.tendril(a[-1], a[-1] - a[-2], a[-1] + V((-x * 1.5, 0, 0.5)), 0.75, x * 1.2, (1, 0, 0), (0, 0, 1), 0.52, "birch timber", IVORY)
        leaf = [(0, 0.15), (3.85, 0.15), (3.85, 11.2), (3.0, 10.7), (1.6, 9.2), (0.5, 7.4), (0, 6.4)]
        m = Matrix.Translation((x * 4.15, -5.7, 0)) @ Matrix.Rotation(rad(90 - x * 6), 4, "Z")
        p.plate([(u, z) for u, z in leaf], 0.32, "birch timber", (0.74, 0.86, 0.80), m, "Y", 0.05)
        for z in (2.2, 5.6):
            p.plate([(0.1, z), (3.0, z + 0.1), (3.4, z + 0.35), (3.0, z + 0.6), (0.1, z + 0.7)], 0.46, "gold leaf trim", GOLD, m)
    p.leaf_plate((0, -7.2, 12.4), (0, -0.15, 1), (0, -1, 0), 3.4, 1.7, "gold leaf trim", GOLD)
    # cabinet at the builder's plank block
    p.box((3.4, 3.0, 2.3), (4.2, 3.6, 1.2), "warm plank", OAKY, bevel=0.1)
    p.box((3.7, 3.3, 0.22), (4.2, 3.6, 2.42), "birch timber", IVORY, bevel=0.06)
    return p


def bulb(glow, trim, at, k=1.0):
    """Tear-shaped lantern: glowing drop in a gold leaf cage, hangs from `at`."""
    m = Matrix.Translation(at) @ Matrix.Scale(k, 4)
    glow.lathe([(0, -2.55), (0.30, -2.2), (0.55, -1.7), (0.52, -1.25), (0.26, -0.75), (0, -0.6)], 7, None, WHITE, m)
    trim.lathe([(0, -0.72), (0.42, -0.72), (0.30, -0.42), (0.12, -0.2), (0.09, 0.05), (0, 0.08)], 6, "gold leaf trim", GOLD, m)
    for j in range(5):
        a = 72 * j
        trim.tube([m @ (pol(a, r, z)) for r, z in ((0.34, -0.6), (0.62, -1.25), (0.68, -1.75), (0.38, -2.4), (0.05, -2.95))], [0.07 * k] * 4 + [0.03 * k], 3, "gold leaf trim", GOLD, 3.0)


def roof_grid(p, pos, nu, nv, cell, tint, lip=0.34, thick=0.55, flip=False):
    """Shingled roof skin: pos(u, v) with v = 0 at the top. Every course overlaps the next one with a lip, closed underside."""
    ed = 1e-3
    def nrm(u, v):
        a = pos(min(1, u + ed), v) - pos(max(0, u - ed), v)
        b = pos(u, min(1, v + ed)) - pos(u, max(0, v - ed))
        n = a.cross(b)
        n = n.normalized() if n.length > 1e-9 else V((0, 0, 1))
        return -n if flip else n
    rows = []
    for j in range(nv):
        for e, up in ((0.0, 0.02), (1.0, lip)):
            v = (j + e) / nv
            k = 0.80 + 0.20 * ((j * 7 + 3) % 5) / 4
            t = tuple(c * (k * (0.72 if e == 0 and j else 1.0)) for c in tint)
            rows.append([p.vert(pos(i / nu, v) + nrm(i / nu, v) * up, t) for i in range(nu + 1)])
    under = [[p.vert(pos(i / nu, v) - nrm(i / nu, v) * thick, (0.42, 0.50, 0.58)) for i in range(nu + 1)] for v in (0, 0.25, 0.5, 0.75, 1.0)]
    def quad(a, b, c, d, cl, uv=None):
        q = (a, b, c, d) if not flip else (d, c, b, a)
        if uv and flip:
            uv = tuple(reversed(uv))
        p.face(q, cl, uv)
    span = (pos(1, 1) - pos(0, 1)).length
    per = max(1, round(nu * PERIOD / max(span, 1)))
    for r in range(len(rows) - 1):
        for i in range(nu):
            if r % 2 == 0:
                j = r // 2
                u0 = (i % per) / per
                u1 = u0 + 1 / per
                b = 11 - (j * 2) % 12
                va, vb = (b + 1) / 12, (b - 1) / 12
                if vb < 0:
                    va, vb = 2 / 12, 0
                uv = (cell_uv(cell, u0, va), cell_uv(cell, u1, va), cell_uv(cell, u1, vb), cell_uv(cell, u0, vb))
                quad(rows[r][i], rows[r][i + 1], rows[r + 1][i + 1], rows[r + 1][i], cell, uv)
            else:
                quad(rows[r][i], rows[r][i + 1], rows[r + 1][i + 1], rows[r + 1][i], "bark dark")
    for r in range(len(under) - 1):
        for i in range(nu):
            quad(under[r][i + 1], under[r][i], under[r + 1][i], under[r + 1][i + 1], "warm plank")
    def plain(row):                                      # edge copies without the shingle tint
        return [p.vert(p.co[k], IVORY) for k in row]
    rows, under = [plain(q) for q in rows], [plain(q) for q in under]
    for i in range(nu):                                  # eave and top edges
        quad(rows[-1][i], rows[-1][i + 1], under[-1][i + 1], under[-1][i], "birch timber")
        quad(rows[0][i + 1], rows[0][i], under[0][i], under[0][i + 1], "birch timber")
    n = len(rows)
    for side in (0, nu):                                 # verges, fanned between the outer and the lower skin
        for r in range(4):
            a, b = r * (n - 1) // 4, (r + 1) * (n - 1) // 4
            chain = [rows[k][side] for k in range(a, b + 1)]
            lo, hi = under[r][side], under[r + 1][side]
            for x, y in zip(chain, chain[1:]):
                tri = (x, y, lo) if (side == 0) != flip else (y, x, lo)
                p.face(tri, "birch timber")
            tri = (chain[-1], hi, lo) if (side == 0) != flip else (hi, chain[-1], lo)
            p.face(tri, "birch timber")


def make_house_gable():
    walls, glow = P("walls", seed=81), P("glow", glow="amber")
    win, lat = P("windows", seed=84), P("lattice", ao=False, seed=80)
    make_walls(walls, win, glow, True, lat)
    frame = make_frame(True)
    # tall pointed window in both gables
    window(win, glow, Matrix.Translation((0, -WALL_Y, 0)) @ Matrix.Rotation(math.pi, 4, "Z"), 3.0, 15.4, 18.4, 21.8, 0.42, 1)
    window(win, glow, Matrix.Translation((0, WALL_Y, 0)), 3.0, 14.4, 17.6, 21.2, 0.42, 1)
    roof = P("roof", seed=85)
    def pos(sx):
        def f(u, v):
            y = lerp(-8.6, 8.6, u)
            e = abs(2 * u - 1)
            x = 9.8 * v * (1 + 0.10 * v * e ** 3)
            z = gable_z(v) + 4.2 * e ** 3.2 * (1 - v) ** 1.5 + 1.5 * e ** 4 * v ** 3
            y *= 1 + 0.16 * (1 - v) * e ** 2 + 0.05 * v
            return V((sx * x, y, z))
        return f
    for sx in (-1, 1):
        roof_grid(roof, pos(sx), 9, 11, "leaf shingle light", TEAL, flip=sx > 0)
    trim = P("roof trim", seed=87)
    for y0, d in ((0.0, -1), (1.0, 1)):                  # barge boards that end in volutes
        for sx in (-1, 1):
            f = pos(sx)
            line = [f(y0, v / 12) + V((0, d * 0.25, 0.10)) for v in range(13)]
            trim.sweep(line, 0.5, [0.8 + 0.5 * math.sin(math.pi * v / 12) for v in range(13)], "birch timber", IVORY, (0, 1, 0), 0.2)
            c = line[-1] + V((sx * 0.35, 0, 1.0))
            trim.scroll(c, 1.05, 1.3, 260 if sx > 0 else 280, (1, 0, 0), (0, 0, 1), 0.55, "birch timber", IVORY)
            # inner tracery: a second line that crosses the gable
            g = curve([V((sx * 7.6, d * 8.9, 12.2)), V((sx * 5.0, d * 8.9, 15.2)), V((sx * 1.7, d * 9.0, 20.0)), V((-sx * 0.7, d * 9.2, 24.8))], 8)
            trim.tube(g, [0.34 - 0.022 * i for i in range(9)], 5, "root bark", SILVER, 2.0, 0.05)
        tip = pos(1)(y0, 0.0)
        horn = curve([tip + V((0, -d * 2.0, -0.4)), tip + V((0, 0, 0.45)), tip + V((0, d * 1.7, 2.3)), tip + V((0, d * 2.0, 4.6))], 7)
        trim.tube(horn, [0.62, 0.6, 0.55, 0.48, 0.38, 0.28, 0.18, 0.06], 6, "birch timber", IVORY, 2.0)
        trim.leaf_plate((0, d * 9.3, 25.6), (0, d * 0.1, -1), (0, d, 0), 3.4, 1.5, "gold leaf trim", GOLD)
    ridge = [pos(1)(i / 12, 0.0) + V((0, 0, 0.42)) for i in range(13)]
    trim.sweep(ridge, 0.95, 0.7, "birch timber", IVORY, (1, 0, 0), 0.28)
    for i in range(1, 12, 2):
        trim.leaf_plate(ridge[i] + V((0, 0, 0.2)), (0, 0.25, 1), (1, 0, 0), 1.5, 0.7, "gold leaf trim", GOLD)
    bulb(glow, trim, V((0, 0, 13.6)), 0.9)
    trim.tube([(0, 0, 13.6), (0, 0, 27.6)], 0.09, 4, "gold leaf trim", GOLD)
    return [walls, win, lat, frame, roof, trim, glow], dict(col=house_col())


def house_col():
    return [("back wall", (14, 0.8, 13.5), (0, 6, 6.75)), ("left wall", (0.8, 11.2, 13.5), (-6.6, 0, 6.75)), ("right wall", (0.8, 11.2, 13.5), (6.6, 0, 6.75)),
            ("front left", (2.8, 0.8, 13.5), (-5.6, -6, 6.75)), ("front right", (2.8, 0.8, 13.5), (5.6, -6, 6.75)), ("lintel", (8.4, 0.8, 1.4), (0, -6, 12.8)),
            ("cabinet", (3.4, 3.0, 2.4), (4.2, 3.6, 1.2))]


def make_house_spire():
    walls, glow = P("walls", seed=82), P("glow", glow="amber")
    win, lat = P("windows", seed=84), P("lattice", ao=False, seed=80)
    make_walls(walls, win, glow, False, lat)
    frame = make_frame(False)
    roof = P("roof", seed=86)
    top = 34.0
    def shape(v):
        return 0.03 + 0.97 * (0.30 * v + 0.70 * v ** 2.6)
    def face(k):
        rot = Matrix.Rotation(rad(90 * k), 3, "Z")
        hx, hy = (9.9, 9.4) if k % 2 == 0 else (9.4, 9.9)
        def f(u, v):
            t = 2 * u - 1
            q = shape(v)
            bulge = 1 - 0.10 * (1 - t * t) * v
            z = top - (top - 12.3) * v ** 0.92 + 1.9 * abs(t) ** 4 * v ** 4
            tw = Matrix.Rotation(rad(24 * (1 - v) ** 2), 3, "Z")
            return tw @ (rot @ V((t * hx * q, -hy * q * bulge, z)))
        return f
    for k in range(4):
        roof_grid(roof, face(k), 6, 11, "leaf shingle light", (0.86, 0.60, 1.0), flip=True)
    trim, gab = P("roof trim", seed=88), P("gablets", seed=89)
    for k in range(4):
        f = face(k)
        hip = [f(1.0, v / 12) + V((0, 0, 0.25)) for v in range(13)]
        trim.tube(hip, [0.26 + 0.022 * v for v in range(13)], 5, "birch timber", IVORY, 1.5)
        tip = hip[-1]
        d = V((tip.x, tip.y, 0)).normalized()
        trim.scroll(tip + d * 0.4 + V((0, 0, 1.0)), 1.05, 1.3, 262, d, (0, 0, 1), 0.6, "birch timber", IVORY)
        eave = [f(u / 8, 1.0) + V((0, 0, 0.0)) for u in range(9)]
        trim.sweep(eave, 0.5, 0.7, "birch timber", IVORY, None, 0.2)
        # gablet with a pointed light on every side
        if k in (0, 2):
            s = -1 if k == 0 else 1
            m = Matrix.Translation((0, s * 6.9, 0)) @ Matrix.Rotation(math.pi if s < 0 else 0, 4, "Z")
            o = lancet(-2.1, 2.1, 12.6, 15.2, 19.2)
            gab.plate(o, 4.4, "birch timber", IVORY, Matrix.Translation((0, s * 4.8, 0)))
            window(gab, glow, m @ Matrix.Translation((0, 0.05, 0)), 2.5, 13.4, 15.2, 17.8, 0.36, 1)
            for x in (-1, 1):
                edge = curve([V((x * 3.3, s * 4.9, 13.4)), V((x * 2.45, s * 4.9, 15.2)), V((x * 1.45, s * 4.9, 18.0)), V((x * 0.12, s * 5.0, 20.9))], 7)
                gab.sweep(edge, 5.0, 0.4, "leaf shingle light", (0.86, 0.60, 1.0), (0, 1, 0), 0.0)
                gab.sweep([q + V((0, s * 2.5, 0.05)) for q in edge], 0.4, 0.62, "birch timber", IVORY, (0, 1, 0), 0.2)
    trim.lathe([(0, 33.0), (0.6, 33.2), (0.42, 34.2), (0.85, 34.9), (0.25, 35.7), (0.12, 38.0), (0, 38.3)], 7, "gold leaf trim", GOLD)
    for j in range(4):
        trim.leaf_plate(pol(90 * j, 0.3, 34.6), pol(90 * j, 0.6, 1), pol(90 * j, 1, -0.2), 1.9, 0.8, "gold leaf trim", GOLD)
    bulb(glow, trim, V((0, 0, 13.6)), 0.9)
    trim.tube([(0, 0, 13.6), (0, 0, 31.0)], 0.09, 4, "gold leaf trim", GOLD)
    return [walls, win, lat, frame, roof, trim, gab, glow], dict(col=house_col())


# ================================================================ bridge
def bridge_z(y):
    t = y / BRIDGE_SPAN
    return -BRIDGE_SAG * t * (1 - t)


def make_bridge():
    """Half of the 60-stud bridge on the builder's sag; place it a second time turned by 180 degrees at the far end."""
    L2 = BRIDGE_SPAN / 2
    deck = P("deck", seed=91)
    rnd = random.Random(91)
    n = 18
    for i in range(n):
        y = L2 * (i + 0.5) / n
        slope = math.degrees(math.atan2(bridge_z(y + 0.5) - bridge_z(y - 0.5), 1.0))
        k = rnd.uniform(0.80, 1.0)
        w = 9.0 + rnd.uniform(-0.1, 0.7)
        mm = Matrix.Translation((rnd.uniform(-0.1, 0.1), y, bridge_z(y) - 0.23 + rnd.uniform(-0.03, 0.02))) @ Matrix.Rotation(rad(slope), 4, "X") @ Matrix.Rotation(rad(rnd.uniform(-1, 1)), 4, "Z")
        deck.board((w, L2 / n - 0.10, 0.42), mm, "birch timber" if rnd.random() > 0.2 else "warm plank", tuple(c * k for c in (0.96, 0.92, 0.86)), 0, 0.09)
    m = 14
    for x in (-1, 1):
        base = [V((x * (4.75 + 0.25 * math.sin(i * 0.9)), L2 * i / m, bridge_z(L2 * i / m) - 0.55 + 0.12 * math.sin(i * 1.7))) for i in range(m + 1)]
        deck.tube(base, [0.70 if i < m else 0.62 for i in range(m + 1)], 8, "root bark", SILVER, 1.4, 0.07)
        wind = [q + V((math.cos(i * 1.2) * 0.72, 0, math.sin(i * 1.2) * 0.72)) for i, q in enumerate(base)]
        deck.tube(wind, 0.27, 5, "root bark", BARK2, 2.0)
        deck.tube([V((x * 2.2, L2 * i / 8, bridge_z(L2 * i / 8) - 0.75)) for i in range(9)], 0.32, 6, "root bark", BARK2, 1.5)
    rail = P("rails", seed=92)
    bays = 9
    for x in (-1, 1):
        for h, r in ((3.4, 0.27), (1.75, 0.17)):
            rail.tube([V((x * 4.65, L2 * i / 18, bridge_z(L2 * i / 18) + h - (0.22 * abs(math.sin(math.pi * i / 6)) if h > 2 else 0))) for i in range(19)], r, 5, "birch timber", IVORY, 1.6)
        w = L2 / bays
        for i in range(-1, bays + 1):
            for d in (1, -1):
                pts = []
                for k in range(6):
                    u = k / 5
                    y = (i + 0.5) * w + d * w * u ** 1.9
                    if -0.01 <= y <= L2 + 0.01:
                        pts.append(V((x * 4.65 + 0.06 * d, y, bridge_z(y) - 0.2 + 3.5 * math.sin(u * math.pi / 2))))
                if len(pts) >= 3:
                    rail.tube(pts, 0.12, 4, "birch timber", IVORY, 2.0)
    green = P("foliage", ao=False, seed=94, angle=180)
    hoop = P("bowers", seed=93)
    for y in (10.0, 20.0, 30.0):                          # living arches over the walkway; the middle one is shared
        z = bridge_z(y)
        for x in (-1, 1):
            if y > 29 and x > 0:
                continue                                  # the second half brings the other branch
            c = curve([(x * 4.9, y, z - 1.6), (x * 5.35, y, z + 2.5), (x * 5.0, y, z + 6.4), (x * 2.9, y, z + 9.8), (0, y, z + 11.9), (-x * 1.6, y, z + 13.0)], 14)
            hoop.tube(c, [0.50 - 0.024 * i for i in range(15)], 6, "root bark", SILVER, 1.6, 0.08)
            wd = [q + V((0, math.cos(i * 0.95) * 0.42, math.sin(i * 0.95) * 0.3)) for i, q in enumerate(c[:13])]
            hoop.tube(wd, 0.16, 3, "birch timber", IVORY, 2.0)
            for i in range(2, 15):
                sprig(green, c[i], rnd, 13 if i > 6 else 8, 0.62 + 0.03 * i, (0.45, 0.95), "gold" if i % 6 == 0 else "silver")
    glow = P("glow", glow="amber")
    for y in (10.0, 20.0):
        hoop.tube([(0, y, bridge_z(y) + 11.9), (0, y, bridge_z(y) + 10.6)], 0.07, 4, "gold leaf trim", GOLD)
        bulb(glow, hoop, V((0, y, bridge_z(y) + 10.6)), 0.85)
    return [deck, rail, hoop, green, glow], dict(col=[("planks", "Hull", "six 9 x 5 boxes as in the builder")])


def make_portal():
    """Gate of two trees at the bridge heads (posts at x = +-5 as in the builder)."""
    p, glow, green = P("portal", seed=95), P("glow", glow="silver"), P("foliage", ao=False, seed=96, angle=180)
    rnd = random.Random(96)
    for x in (-1, 1):
        for k, (r, ph) in enumerate(((0.75, 0.0), (0.5, 2.1), (0.42, 4.2))):
            c = curve([(x * 6.0, 0, -0.6), (x * 5.1, 0, 1.6), (x * 5.2, 0, 6.0), (x * 4.1, 0, 10.6), (x * 1.6, 0, 13.6), (-x * 0.8, 0, 16.4)], 16)
            c = [q + V((math.cos(i * 0.8 + ph), math.sin(i * 0.8 + ph), 0)) * (0.55 * (1 - i / 20)) for i, q in enumerate(c)]
            p.tube(c, [r * (1 - 0.72 * i / 16) for i in range(17)], 6, "root bark" if k < 2 else "birch timber", (SILVER, BARK2, IVORY)[k], 1.6, 0.08)
        for a, ln in ((0, 3.2), (120, 2.6), (240, 2.6)):
            b = V((x * 5.6, 0, 0.9))
            p.tube(curve([b, b + pol(a, ln * 0.5, -0.5), b + pol(a, ln, -1.2)], 4), [0.55, 0.42, 0.3, 0.22, 0.1], 5, "root bark", BARK2, 2.0)
        e = V((-x * 0.8, 0, 16.4))
        p.tendril(e, (-x * 0.6, 0, 0.8), e + V((-x * 1.6, 0, 0.5)), 0.9, x * 1.3, (1, 0, 0), (0, 0, 1), 0.5, "birch timber", IVORY)
        arm = curve([(x * 5.0, 0, 8.0), (x * 6.3, 0, 9.3), (x * 7.6, 0, 9.2), (x * 7.9, 0, 8.3)], 7)
        p.tube(arm, [0.32 - 0.03 * i for i in range(8)], 5, "birch timber", IVORY, 2.0)
        bulb(glow, p, V((x * 7.9, 0, 8.3)), 1.05)
        for i in range(9):
            sprig(green, (x * (5.2 - 0.62 * i), 0, 6.5 + 1.15 * i), rnd, 24, 1.05, (0.5, 1.0), "gold" if i % 5 == 2 else "silver")
    p.leaf_plate((0, -0.25, 13.0), (0, -0.05, 1), (0, -1, 0), 2.6, 1.4, "gold leaf trim", GOLD)
    return [p, green, glow], dict(col=[("post left", (1, 1, 5), (-5, 0, 2.5)), ("post right", (1, 1, 5), (5, 0, 2.5))])


# ================================================================ door, lamps
def make_root_door(s):
    """Arch around the root door. Pivot: tree axis distance R (bark), ground; the bark opening is 2 R sin 17.5 deg wide."""
    p, glow = P("arch", seed=101), P("glow", glow="amber")
    half = s["R"] * math.sin(rad(17.5)) + 0.4
    y = 0.6
    for x in (-1, 1):
        for k, (r, ph, out) in enumerate(((1.25, 0.0, 0.5), (0.85, 2.4, 0.9), (0.6, 4.4, 0.4))):
            c = curve([(x * (half + 4.2 - k), y + 2.2 - k * 1.6, -0.5), (x * (half + 1.0), y + 0.5, 1.8), (x * (half + 0.5), y, 6.5), (x * (half - 1.5), y - 0.2, 10.6),
                       (x * 0.6, y + 0.7, 14.0), (-x * 2.4, y + 0.6, 17.0)], 17)
            c = [q + V((math.cos(i * 0.75 + ph), math.sin(i * 0.75 + ph) * 0.8, 0)) * (0.85 * (1 - i / 22)) for i, q in enumerate(c)]
            p.tube(c, [r * (1 - 0.74 * i / 17) for i in range(18)], 7, "root bark" if k < 2 else "birch timber", (SILVER, BARK2, IVORY)[k], 1.4, 0.09)
        for a, ln in ((200 if x > 0 else 160, 6.0), (150 if x > 0 else 210, 5.0), (100 * x, 4.5)):
            b = V((x * (half + 1.8), y + 0.8, 1.2))
            p.tube(curve([b, b + pol(a, ln * 0.45, -0.6), b + pol(a + 14, ln * 0.8, -1.0), b + pol(a + 20, ln, -1.7)], 6), [0.95, 0.8, 0.66, 0.52, 0.4, 0.26, 0.1], 6, "root bark", BARK2, 1.6, 0.1)
        e = V((-x * 2.4, y + 0.75, 17.0))
        p.tendril(e, (-x * 0.6, 0, 0.8), e + V((-x * 2.0, 0.3, 0.4)), 1.1, x * 1.3, (1, 0, 0), (0, 0, 1), 0.7, "birch timber", IVORY, 4, 9)
        arm = curve([(x * (half + 0.6), y + 0.4, 9.0), (x * (half + 1.4), y + 2.2, 10.6), (x * (half + 1.5), y + 3.6, 10.4), (x * (half + 1.5), y + 3.9, 9.4)], 7)
        p.tube(arm, [0.36 - 0.03 * i for i in range(8)], 5, "birch timber", IVORY, 2.0)
        bulb(glow, p, V((x * (half + 1.5), y + 3.9, 9.4)), 1.35)
    p.leaf_plate((0, y + 1.5, 12.2), (0, -0.05, 1), (0, 1, 0), 4.4, 2.3, "gold leaf trim", GOLD, 0.2)
    for d in (-1, 1):
        p.leaf_plate((d * 0.6, y + 1.4, 12.4), (d * 0.8, -0.05, 0.8), (0, 1, 0), 3.0, 1.4, "gold leaf trim", GOLD, 0.16)
    return [p, glow], dict(col=[("left", (1.2, 1.2, 14), (-5.6, 0.6, 7)), ("right", (1.2, 1.2, 14), (5.6, 0.6, 7))])


def make_lamp_post():
    p, glow = P("post", seed=111), P("glow", glow="amber")
    for k in range(3):
        c = curve([pol(120 * k, 1.5, 0), pol(120 * k + 30, 0.5, 0.8), pol(120 * k + 130, 0.24, 3.2), pol(120 * k + 250, 0.2, 6.6), V((0, 0.35, 9.4)), V((0, 1.7, 10.7)), V((0, 2.9, 10.1)), V((0, 3.1, 9.2))], 18)
        p.tube(c, [0.30 - 0.0115 * i for i in range(19)], 5, "birch timber" if k else "root bark", IVORY if k else SILVER, 2.0)
    p.tendril((0, 0.3, 9.0), (0, -0.4, 1), (0, -0.9, 10.6), 0.6, 1.2, (0, -1, 0), (0, 0, 1), 0.32, "birch timber", IVORY)
    bulb(glow, p, V((0, 3.1, 9.2)), 1.05)
    for z in (4.2, 7.0):
        p.leaf_plate((0, 0.2, z), (0.3, 0.7, 0.8), (0, -0.6, 1), 1.3, 0.6, "gold leaf trim", GOLD)
    return [p, glow], dict(col=[("post", (1, 1, 9), (0, 0, 4.5))])


def make_lamp_hang():
    p, glow = P("chain", seed=113), P("glow", glow="silver")
    p.tube([(0.10 * math.sin(i * 1.4), 0.10 * math.cos(i * 1.4), -4.0 * i / 10) for i in range(11)], 0.08, 4, "gold leaf trim", GOLD, 2.0)
    bulb(glow, p, V((0, 0, -4.0)), 1.15)
    p.leaf_plate((0.05, 0, -2.4), (0.8, 0, -0.5), (0.4, 0, 1), 1.0, 0.45, "moss vine")
    return [p, glow], dict(col=[])


# ================================================================ neighbour tree
def slim_fn():
    s = dict(R=NEIGHBOUR["R"], H=NEIGHBOUR["H"])

    def rho(th, z):                      # z = 0 at deck height
        t = rad(th)
        k = 1.0 - 0.30 * smooth(16, 60, z)
        amp = 0.45 + 0.75 * smooth(10, 30, z)
        ph = 0.035 * z
        return s["R"] * k + amp * (0.8 * abs(math.cos(4 * t + ph + 0.4 * math.sin(2 * t))) ** 0.8 + 0.3 * abs(math.cos(7 * t - ph)) - 0.72)

    def axis(z):
        u = max(0.0, z - 14)
        return V((2.8 * math.sin(u * 0.045) * min(1, u / 25), 1.8 * math.sin(u * 0.06) * min(1, u / 25), 0))

    def at(th, z):
        return axis(z) + pol(th, rho(th, z), z)

    def normal(th, z):
        n = (at(th, z + 0.5) - at(th, z - 0.5)).cross(at(th + 2, z) - at(th - 2, z))
        return n.normalized() if n.dot(pol(th, 1)) > 0 else -n.normalized()
    return at, normal, rho, axis


def make_slim_tree():
    """Neighbour tree, pivot on its axis at deck height: the shaft runs 60 down into any ground and 70 up."""
    at, normal, rho, axis = slim_fn()
    sh = groove(rho, None)
    rnd = random.Random(77)
    lo, hi = P("shaft lower", seed=121), P("shaft upper", seed=122)
    bark_shell(lo, at, normal, [lerp(-60, 0, i / 14) for i in range(15)], 48, SILVER, 6, None, sh)
    bark_shell(hi, at, normal, [lerp(0, 56, i / 20) for i in range(21)], 48, SILVER, 6, None, sh)
    top = [hi.vert(at(360 * j / 24, 56), BARK2) for j in range(24)]
    mid = hi.vert(axis(56) + V((0, 0, 58)), BARK2)
    for j in range(24):
        hi.face((top[(j + 1) % 24], top[j], mid), "root bark")
    parts, tips = [lo, hi], []
    plan = [(20, 34, 25, 24, 2.3, "silver", 0.8), (140, 38, 26, 22, 2.4, "gold", 0.8), (260, 36, 25, 26, 2.3, "silver", 0.8),
            (80, 52, 20, 30, 2.8, "silver", 0.85), (200, 53, 21, 32, 2.9, "silver", 0.85), (320, 52, 17, 38, 2.9, "silver", 0.85)]
    for n, group in enumerate((plan[::3], plan[1::3], plan[2::3])):
        p = P(f"limbs {n + 1}", seed=124 + n)
        for az, z, ln, rise, r0, kind, sc in group:
            tips += limb(p, axis(z) + pol(az, 3.0 if z < 50 else 2.0, z), az, ln, rise, r0, rnd, 1, 1.4, 8, kind, sc)
        parts.append(p)
    tips.append((V((0, 0, 92)), "silver", 0.95))
    snaps = [{"name": f"canopy-{i + 1}", "use": k, "positionStuds": [round(c, 2) for c in q], "scale": round(sc, 2)} for i, (q, k, sc) in enumerate(tips)]
    return parts, dict(snaps=snaps, col=[("shaft", "Hull", "the builder's two drums are the collision")])


def make_slim_foot():
    """Root collar for the neighbour tree, pivot on the axis at ground height."""
    p = P("roots", seed=131)
    rnd = random.Random(131)
    R_ = NEIGHBOUR["R"]
    angs = [i * 51.4 + rnd.uniform(-9, 9) for i in range(7)]
    def at(th, z):
        r = R_ + 0.42 * (1 - z / 16)
        for a in angs:
            r += 3.0 * max(0, 1 - z / 13) ** 2.2 * math.exp(-(angdiff(th, a) / 11) ** 2)
        r += 0.5 * abs(math.cos(4 * rad(th))) - 0.35 - 1.0 * smooth(12, 16, z)
        return pol(th, r, z)
    def normal(th, z):
        n = (at(th, z + 0.3) - at(th, z - 0.3)).cross(at(th + 2, z) - at(th - 2, z))
        return n.normalized() if n.dot(pol(th, 1)) > 0 else -n.normalized()
    bark_shell(p, at, normal, [-3, -1, 0, 1.5, 3, 5, 7.5, 10, 13, 16], 48, SILVER, 6)
    for a in angs:
        w = rnd.uniform(-1, 1)
        h = rnd.uniform(4.5, 8)
        path = curve([pol(a, R_ - 1, h), pol(a + 3 * w, R_ + 2.5, h * 0.45), pol(a + 6 * w, R_ + 6, 0.6), pol(a - 4 * w, R_ + 11, 0.2), pol(a - 12 * w, R_ + 15, -1.6)], 11)
        p.tube(path, [1.65 * lerp(1, 0.16, i / 11) for i in range(12)], 7, "root bark", SILVER, 1.5, 0.1, (0.85, 1.1))
        k = 1 if w > 0 else -1
        p.tube(curve([path[5], path[6] + pol(a + 80 * k, 2.2, -0.1), path[8] + pol(a + 70 * k, 5.0, -1.4)], 5), [0.8, 0.66, 0.52, 0.4, 0.28, 0.1], 5, "root bark", BARK2, 1.6, 0.1)
    return [p], dict(col=[])


# ================================================================ shared, neutral modules
# Only cells whose index also makes sense on the Ironpeak sheet: 0 ashlar, 3 timber, 13 paving / flagstone.
def shared_post():
    p = P("post", seed=141)
    p.box((1.3, 1.3, 0.5), (0, 0, 0.25), "ivory ashlar", bevel=0.1)
    p.lathe([(0, 0.4), (0.52, 0.4), (0.52, 0.8), (0.36, 1.0), (0.34, 2.9), (0.52, 3.1), (0.52, 3.4), (0, 3.4)], 8, "birch timber", IVORY, None, 22.5)
    p.lathe([(0, 3.35), (0.62, 3.4), (0.62, 3.65), (0.30, 3.95), (0, 4.05)], 8, "ivory ashlar", WHITE, None, 22.5)
    for z in (1.25, 2.55):
        p.lathe([(0.30, z), (0.46, z + 0.08), (0.46, z + 0.2), (0.30, z + 0.28)], 8, "ivory ashlar", WHITE, None, 22.5)
    return [p], dict(col=[("post", (1.3, 1.3, 4), (0, 0, 2))])


def shared_step():
    p = P("step", seed=143)
    p.box((10, 2.9, 0.42), (0, 0, 0.79), "ornament paving", bevel=0.1)
    p.box((9.5, 2.5, 0.6), (0, 0.15, 0.30), "ivory ashlar", (0.85, 0.85, 0.85), bevel=0.06)
    for x in (-1, 1):
        p.plate([(-1.35, 0), (1.35, 0), (1.35, 1.0), (-1.2, 1.0), (-1.45, 0.75)], 0.6, "ivory ashlar", WHITE, Matrix.Translation((x * 4.95, 0, 0)), "X", 0.08)
    return [p], dict(col=[("step", (10, 3, 1), (0, 0, 0.5))])


def shared_lamp_base():
    p = P("base", seed=145)
    p.lathe([(0, 0), (1.7, 0), (1.7, 0.45), (1.35, 0.6), (1.2, 1.0), (0.62, 1.5), (0.55, 2.2), (0.85, 2.5), (0.85, 2.75), (0, 2.75)], 8, "ivory ashlar", WHITE, None, 22.5)
    for k in range(4):
        m = Matrix.Rotation(rad(90 * k + 45), 4, "Z") @ Matrix.Translation((0, 1.15, 0))
        p.plate([(-0.75, 0.4), (0.55, 0.4), (0.35, 0.8), (-0.25, 1.5), (-0.55, 2.3), (-0.75, 2.3)], 0.4, "ivory ashlar", (0.88, 0.88, 0.88), m, "X", 0.05)
    p.lathe([(0, 2.7), (0.55, 2.7), (0.55, 2.95), (0, 2.95)], 8, "birch timber", IVORY, None, 22.5)
    return [p], dict(col=[("base", (3, 3, 2.9), (0, 0, 1.45))])


# ================================================================ registry
def chord(r, deg):
    return 2 * r * math.sin(rad(deg / 2))


TREE_PIVOT = "tree axis at ground level (site.y), door at -Y (glTF +Z)"
RING = "in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk"
KIT = {
    "env-elfkit-trunk-s": ("Great tree S: silver trunk with hollow root room, pointed door cut, twisting roots and eleven limbs", lambda: make_trunk(SMALL), TREE_PIVOT, "tree"),
    "env-elfkit-trunk-l": ("Great tree L: as S for the main settlement (trunk radius 20, height 205)", lambda: make_trunk(LARGE), TREE_PIVOT, "tree"),
    "env-elfkit-mound-s": ("Quarter of the foot mound S: paving, ashlar rim, mossy terraces", lambda: make_mound(SMALL), TREE_PIVOT + "; covers builder angles 0 to 90, use four", "ground"),
    "env-elfkit-mound-l": ("Quarter of the foot mound L", lambda: make_mound(LARGE), TREE_PIVOT + "; covers builder angles 0 to 90, use four", "ground"),
    "env-elfkit-canopy-silver-a": ("Leaf pad, silver green, A: folded single leaves on flat lobes", lambda: make_canopy("silver", 5), "middle of the pad; use at the canopy snap points of the trunks", "canopy"),
    "env-elfkit-canopy-silver-b": ("Leaf pad, silver green, B", lambda: make_canopy("silver", 19), "middle of the pad; use at the canopy snap points of the trunks", "canopy"),
    "env-elfkit-canopy-gold-a": ("Leaf pad, gold", lambda: make_canopy("gold", 31), "middle of the pad; use at the canopy snap points of the trunks", "canopy"),
    "env-elfkit-vine": ("Hanging leaf strands for deck edges and limbs", make_vine, "top middle, hangs down", "canopy"),
    "env-elfkit-platform-s": ("Outer deck sector S, 20 degrees: radial boards, gold inlay, carved rim with pointed lace arches", lambda: make_platform(SMALL), RING + "; radius (inner + outer) / 2 = 38.5, deck surface", "platform"),
    "env-elfkit-platform-l": ("Outer deck sector L, 20 degrees", lambda: make_platform(LARGE), RING + "; radius 43.5, deck surface", "platform"),
    "env-elfkit-platform-inner-s": ("Inner deck sector S, 20 degrees, trunk to inner ring", lambda: make_inner(SMALL), RING + "; radius (R + inner) / 2 = 22.5, deck surface", "platform"),
    "env-elfkit-platform-inner-l": ("Inner deck sector L, 20 degrees", lambda: make_inner(LARGE), RING + "; radius 26.5, deck surface", "platform"),
    "env-elfkit-platform-slim": ("Deck sector of the neighbour tree, 30 degrees", make_slim_deck, RING + "; radius 16 from the neighbour axis, deck surface", "platform"),
    "env-elfkit-bracket": ("Curved support bracket for the outer deck, angles 25 to 100", lambda: make_bracket("high"), RING + "; radius R - 1, deck surface; L: scale 1.07", "platform"),
    "env-elfkit-bracket-low": ("Long support bracket that passes below the stair, angles 200 to 325", lambda: make_bracket("low"), RING + "; radius R - 1, deck surface; L: scale 1.07", "platform"),
    "env-elfkit-bracket-slim": ("Support bracket of the neighbour deck", lambda: make_bracket("slim"), RING + "; radius 8, deck surface", "platform"),
    "env-elfkit-hanger": ("Twisted hanger from the trunk to the deck rim, angles 100 to 200", make_hanger, RING + "; radius R - 2, deck surface; L: scale 1.06", "platform"),
    "env-elfkit-railing-s": ("Railing for one deck sector S (chord 16.3)", lambda: make_railing(chord(47, 20), 47), RING + "; chord middle, radius 47 cos 10 = 46.3", "railing"),
    "env-elfkit-railing-l": ("Railing for one deck sector L (chord 18.4)", lambda: make_railing(chord(53, 20), 53), RING + "; chord middle, radius 53 cos 10 = 52.2", "railing"),
    "env-elfkit-railing-slim": ("Railing for the neighbour deck (chord 11.9) and, scaled, the stair opening", lambda: make_railing(chord(23, 30), 23), RING + "; chord middle, radius 23 cos 15 = 22.2", "railing"),
    "env-elfkit-stair-s": ("Spiral stair S, three steps with stringer and rail", lambda: make_stair(SMALL, 3), RING + "; angle 35 + 30 k, radius R, y = 3 k (k = 0 to 8)", "stair"),
    "env-elfkit-stair-end-s": ("Spiral stair S, last two steps", lambda: make_stair(SMALL, 2), RING + "; angle 305, radius R, y = 27", "stair"),
    "env-elfkit-stair-l": ("Spiral stair L, three steps with stringer and rail", lambda: make_stair(LARGE, 3), RING + "; angle 35 + 3 k * 8.2857, radius R, y = 3 k (k = 0 to 10)", "stair"),
    "env-elfkit-stair-end-l": ("Spiral stair L, last two steps", lambda: make_stair(LARGE, 2), RING + "; angle 35 + 33 * 8.2857, radius R, y = 33", "stair"),
    "env-elfkit-house-gable": ("House with swooping gable roof, pointed windows and open arched door; hollow shell", make_house_gable, RING + "; radius shape.house, deck surface; door at -Y, towards the trunk", "house"),
    "env-elfkit-house-spire": ("House with twisted concave spire roof; same shell and door", make_house_spire, RING + "; radius shape.house, deck surface; door at -Y, towards the trunk", "house"),
    "env-elfkit-bridge-half": ("Half bridge, 30 of 60 studs, on the builder's sag, with woven rails and living arches", make_bridge, RING + "; radius outer - 1, deck surface; second half turned by 180 degrees at the far end", "bridge"),
    "env-elfkit-bridge-portal": ("Gate of two grown trees with lanterns for the bridge heads", make_portal, RING + "; bridge head, deck surface", "bridge"),
    "env-elfkit-root-door-s": ("Root arch with lanterns around the root door S", lambda: make_root_door(SMALL), RING + "; angle 0, radius R, ground", "door"),
    "env-elfkit-root-door-l": ("Root arch with lanterns around the root door L", lambda: make_root_door(LARGE), RING + "; angle 0, radius R, ground", "door"),
    "env-elfkit-lantern-post": ("Lantern post of three woven stems", make_lamp_post, "foot, arm towards +Y", "lamp"),
    "env-elfkit-lantern-hanging": ("Hanging tear-shaped lantern", make_lamp_hang, "top of the chain, hangs down", "lamp"),
    "env-elfkit-slimtree": ("Neighbour tree (radius 9) with six limbs, runs 60 studs below its deck", make_slim_tree, "tree axis at deck height", "tree"),
    "env-elfkit-slimtree-foot": ("Root collar of the neighbour tree", make_slim_foot, "tree axis at ground height", "tree"),
    "env-sharedkit-railing-post": ("Neutral railing post, stone and timber", shared_post, "foot middle", "shared"),
    "env-sharedkit-stair-step": ("Neutral straight step, 10 wide, 1 high, 3 deep", shared_step, "foot middle, nose at -Y", "shared"),
    "env-sharedkit-lamp-base": ("Neutral octagonal lamp base", shared_lamp_base, "foot middle; a post sits at z = 2.95", "shared"),
}
VIEW_TAGS = {"tree": "tree", "ground": "ground", "canopy": "foliage", "platform": "platform", "railing": "railing", "stair": "stair", "house": "house",
             "bridge": "bridge", "door": "door", "lamp": "lamp", "shared": "shared"}


def build(asset_id, replace):
    desc, fn, pivot, group = KIT[asset_id]
    parts, info = fn()
    parts = [p for p in parts if p.faces]
    total = sum(p.tris() for p in parts)
    title = asset_id.replace("env-", "").replace("-", " ").title()
    b = L.Build(asset_id, title, max_tris=3000 * len(parts), xy_tol=100.0,
                props={"eldoria_world": "silverwood", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "elf tree-house kit"})
    occ = occluder_of(parts)
    for p in parts:
        o = p.emit(b.a, occ)
        b.module(p.name, [o], (0, 0, 0), (1, 1, 1), "glow" if p.glow else group)
    boxes, text = [], []
    for name, a, c in info.get("col", []):
        if isinstance(a, str):
            text.append(f"{name}: {c}")
        else:
            boxes.append((name, a, c))
            b.col_box(name, [v * S for v in a], [v * S for v in c], parts[0].name)
    extra = dict(description=desc + ".", generator=GEN, pivot=pivot, max_triangles=3000,
                 notes="Visual only. The invisible parts of tools/studio/vr_strongholds.luau carry the collision; the proxies here repeat them for stand-alone use.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{asset_id}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["textures"] = {
        "convention": "docs/TRIM-SHEET-CONVENTION.md",
        "sheet": "silverwood-trim (exterior sheet, reused; Roblox image ids in assets/catalog/roblox-trim-sheet-ids.md)",
        "files": [f"assets/textures/silverwood/silverwood-trim-{k}.png" for k in ("albedo", "normal", "roughness")],
        "cells": sorted({f[1] for p in parts for f in p.faces if f[1]}),
        "uv": "explicit strip and grid UVs inside the cell cores (grain along beams), box projection with a 16-stud period elsewhere",
        "vertexColour": "Col: ambient occlusion x tint; whether Studio applies it is unverified",
        "glowMeshes": [p.name for p in parts if p.glow],
        "studioStatus": "not uploaded",
    }
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; owner's mood images used as style reference only, nothing copied, traced or embedded)"
    spec["collision"]["note"] = "; ".join(text + ["foliage, vines, ropes, rails above 3.8 studs and glow never collide"])
    if info.get("snaps"):
        spec["snapPoints"] = info["snaps"]
    spec["group"] = group
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep["dimensions_studs"], total


def sidecar(asset_id):
    desc, _fn, pivot, group = KIT[asset_id]
    shared = asset_id.startswith("env-sharedkit")
    path = L.REPO / "assets/catalog/models" / f"{asset_id}.json"
    if path.exists():
        return
    data = {"id": asset_id, "summary": desc + ".", "category": "vegetation" if group in ("tree", "canopy") else "terrain" if group == "ground" else "prop" if group == "lamp" else "structure",
            "realms": ["elf", "dwarf"] if shared else ["elf"], "tags": sorted({"kit", "modular", VIEW_TAGS[group], "sharedkit" if shared else "elfkit"}), "ids": [],
            "notes": f"Pivot: {pivot}. Placement rules: docs/ELF-KIT.md. Built only: not imported, uploaded or placed."}
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(KIT))
        return
    ids = list(KIT)
    if "--only" in argv:
        ids = argv[argv.index("--only") + 1].split(",")
    failed = []
    for i in ids:
        try:
            dims, tris = build(i, "--replace" in argv)
        except SystemExit as e:                     # QA stop of gv_lib: report all failing ids at the end
            failed.append(f"{i}: {e}")
            continue
        sidecar(i)
        print("KIT", i, tris, dims)
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
