#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Builds the additions of docs/maps/masterplan/overlay.json into the compact terrain data: pads and road stubs of the new
starts, exits and sites, then the mountain chains with their passes.   (files only, no Studio, no upload)

  py -I tools/design/masterplan_terrain.py [OUT_DIR]     # default ~/Documents/EldoriaBackup/compact-masterplan

Reads docs/maps/masterplan/base and never writes there. OUT_DIR gets the 8 tile PNGs, import.json, world.json (changed road
heights only, no overlay ids), overlay_heights.json (heights of the new pads and stubs), SHA256SUMS.txt and lua/ (output of
terrain_pack.py). Exit code 1 and OUT_DIR/CHECKS_FAILED.txt when a check fails: do not import such a folder.

Order: 1. pads, stubs and the base roads near them get one joint height solution; base pads, bridges and every road sample
outside the zone keep their height. 2. The chains are raised on the finished ground.
Standard library only, same input gives the same files.
"""
import array
import heapq
import json
import math
import os
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import compact_generator as CG  # noqa: E402
import masterplan as M  # noqa: E402

GRADE = 0.22  # the solver keeps this grade; below CG.ROAD_GRADE (0.25), because blending on the pixel grid makes single segments steeper
GRADE_LIMIT = 0.27  # checked on the ground, with room for the pixel grid
ZONE = 320.0  # base road samples this close to a new pad edge or stub may move (reach of the pad batter)
ROAD_REACH = 150.0  # reach of the road batter
INFLUENCE = 500.0  # no pixel further from a new pad edge or stub may change (chains apart)
RIDGE_HW, RIDGE_EDGE, RIDGE_TOP = 30.0, 16.0, 60.0
MIN_PAD_Y = 6.0
EXTRA_FILE = "overlay_heights.json"
DEFAULT_OUT = os.path.join(os.path.expanduser("~"), "Documents", "EldoriaBackup", "compact-masterplan")


def ground(H, lava):
    """The helpers of CG.Terrain (disc, at, wet_px) on given heights, without generating a relief."""
    t = CG.Terrain.__new__(CG.Terrain)
    t.H, t.lava = H, lava
    return t


def disc_mask(t, discs):
    mask = bytearray(CG.N * CG.N)
    for x, z, rad in discs:
        for r, c, _ in t.disc(x, z, rad):
            mask[r * CG.N + c] = 1
    return mask


# ----------------------------------------------------------------------------- input


def base_pads(world, t):
    """Pads of the base map as (id, x, z, flat, y). The water city and the troll bridge have none."""
    out = [(p["id"], p["x"], p["z"], p["radius"] + CG.PAD_EDGE, p["padY"]) for p in world["pois"] if p["type"] not in ("water_city", "troll_bridge")]
    return out + [(p["id"], p["x"], p["z"], CG.SPOT_R, t.at(p["x"], p["z"])) for p in world["spawns"] + world["extractions"]]


def new_pads(ov, t):
    pads = []
    for s in ov.get("sites", []):
        ys = [t.H[r][c] for r, c, _ in t.disc(s["x"], s["z"], s["radius"]) if not t.wet_px(r, c)]
        pads.append(dict(id=s["id"], x=s["x"], z=s["z"], flat=s["radius"] + CG.PAD_EDGE, paint=float(s["radius"]), want=max(8.0, sum(ys) / len(ys))))
    for s in ov.get("starts", []) + ov.get("exits", []):
        pads.append(dict(id=s["id"], x=s["x"], z=s["z"], flat=CG.SPOT_R, paint=30.0, want=max(8.0, t.at(s["x"], s["z"]))))
    return pads


def base_roads(world):
    """Roads with y per point; deck = points of a bridge including both ends, span = its points without the ends."""
    roads = []
    for rd in world["roads"]:
        pts = [tuple(p) for p in rd["points"]]
        roads.append(dict(id=rd["id"], kind=rd["kind"], pts=pts, y=list(rd["heights"]), deck=set(), span=set(), stub=False))
    by_id = {rd["id"]: rd for rd in roads}
    for b in world["bridges"]:
        rd = by_id[b["road"]]
        i, j = sorted((rd["pts"].index(tuple(b["from"])), rd["pts"].index(tuple(b["to"]))))
        rd["deck"] |= set(range(i, j + 1))
        rd["span"] |= set(range(i + 1, j))
    return roads


def stub_roads(ov, t):
    roads = []
    for rd in ov.get("roads", []):
        ends = [tuple(p) for p in rd["points"]]
        pts = [tuple(p) for p in CG.resample(ends, 8.0)[0]]
        pts[0], pts[-1] = ends[0], ends[-1]
        z = [t.at(*p) for p in pts]
        y = [max(MIN_PAD_Y, sum(z[max(0, i - 5):i + 6]) / len(z[max(0, i - 5):i + 6])) for i in range(len(z))]
        roads.append(dict(id=rd["id"], kind=rd["kind"], pts=pts, y=y, deck=set(), span=set(), stub=True))
    return roads


# ----------------------------------------------------------------------------- joint heights


def spread(val, adj):
    """min over all nodes u of val[u] + GRADE * way(u, v)."""
    val = list(val)
    heap = [(v, i) for i, v in enumerate(val) if v < math.inf]
    heapq.heapify(heap)
    while heap:
        v, u = heapq.heappop(heap)
        if v > val[u]:
            continue
        for w, length in adj[u]:
            nv = v + GRADE * length
            if nv < val[w] - 1e-9:
                val[w] = nv
                heapq.heappush(heap, (nv, w))
    return val


def solve(want, pin, adj):
    """CG.solve_heights with fixed nodes: wishes are moved into the range the fixed nodes allow, then the mean of the two Lipschitz
    envelopes is taken. Fixed nodes keep their height exactly. Returns the heights and the nodes without a legal height."""
    hi = spread([w if p else math.inf for w, p in zip(want, pin)], adj)
    lo = [-v for v in spread([-w if p else math.inf for w, p in zip(want, pin)], adj)]
    clash = [i for i in range(len(want)) if not pin[i] and lo[i] > hi[i] + 0.05]
    wish = [w if p else ((a + b) / 2 if a > b else min(b, max(a, w))) for w, p, a, b in zip(want, pin, lo, hi)]
    up = spread(wish, adj)
    dn = [-v for v in spread([-w for w in wish], adj)]
    return [w if p else (a + b) / 2 for w, p, a, b in zip(want, pin, up, dn)], clash


def solve_all(roads, pads, old_pads, pinned):
    """Sets y of every free road sample and new pad; the edges are those of CG.solve_heights. An edge between two places of the base map
    is never shorter than their present difference needs, so the base map is a valid solution and moves only where something new pulls."""
    want, pin, adj, old = [], [], [], []

    def node(y, fixed, is_old):
        want.append(y)
        pin.append(fixed)
        adj.append([])
        old.append(is_old)
        return len(want) - 1

    def edge(a, b, length):
        if pin[a] and pin[b]:
            return
        if old[a] and old[b]:
            length = max(length, abs(want[a] - want[b]) / GRADE)
        adj[a].append((b, length))
        adj[b].append((a, length))
    cell = 60.0
    anchors = [(p["x"], p["z"], p["flat"]) for p in pads] + [(q[0], q[1], 0.0) for rd in roads if rd["stub"] for q in rd["pts"]]
    where, ends = {}, {}
    for rd in roads:
        hw = CG.ROAD_HW[rd["kind"]]
        rd["node"] = []
        for i, p in enumerate(rd["pts"]):
            fixed = not rd["stub"] and (i in rd["deck"] or bool(pinned[CG.px_of(p)]) or all(M.dist(p, a) > a[2] + ZONE for a in anchors))
            k = node(rd["y"][i], fixed, not rd["stub"])
            rd["node"].append(k)
            if i:
                edge(k - 1, k, M.dist(rd["pts"][i - 1], p))
            for ax in (-1, 0, 1):
                for az in (-1, 0, 1):
                    for q, hw2, o in where.get((int(p[0] // cell) + ax, int(p[1] // cell) + az), ()):
                        dd = M.dist(p, q)
                        if dd < hw + hw2 + 18:
                            edge(k, o, dd)
            ends.setdefault(M.rkey(p), []).append(k)  # the stubs join at inner points, too
        for p, k in zip(rd["pts"], rd["node"]):
            where.setdefault((int(p[0] // cell), int(p[1] // cell)), []).append((p, hw, k))
    for same in ends.values():
        for k in same[1:]:
            edge(same[0], k, 0.0)

    side = {}  # new pad -> edges to roads that only pass it

    def tie(k, x, z, flat, soft=None):
        for q in range(int((x - flat - 120) // cell), int((x + flat + 120) // cell) + 1):
            for r in range(int((z - flat - 120) // cell), int((z + flat + 120) // cell) + 1):
                for p, _, o in where.get((q, r), ()):
                    gap = M.dist(p, (x, z)) - flat
                    if gap < 16:
                        edge(k, o, 0.0 if gap <= 0 else max(gap, 1.0))
                    elif gap < 120:  # may differ by what the pad batter builds (the generator allows 2 * gap)
                        if soft is None:
                            edge(k, o, batter(gap) / GRADE)
                        else:
                            soft.append((k, o, batter(gap) / GRADE))
    for _, x, z, flat, y in old_pads:  # no edge to the new pads: a fixed neighbour would drag them off their ground
        tie(node(y, True, True), x, z, flat)
    for i, a in enumerate(pads):
        a["node"] = node(a["want"], False, False)
        tie(a["node"], a["x"], a["z"], a["flat"], side.setdefault(a["node"], []))
        for b in pads[:i]:
            gap = M.dist((a["x"], a["z"]), (b["x"], b["z"])) - a["flat"] - b["flat"]
            if gap < 200:
                edge(a["node"], b["node"], max(gap, 1.0) * 2.4)
    loose = []
    while True:  # on a mountain side a pad can lie between a low and a high road: then the slope beside the pad gives way, not a road
        now = [list(q) for q in adj]
        for a, b, length in (e for k, lst in side.items() if k not in loose for e in lst):
            now[a].append((b, length))
            now[b].append((a, length))
        y, clash = solve(want, pin, now)
        more = [k for k in clash if side.get(k) and k not in loose]
        if not more:
            break
        loose += more
    names = {rd["node"][i]: rd["id"] for rd in roads for i in range(len(rd["pts"]))}
    names.update({a["node"]: a["id"] for a in pads})
    for rd in roads:
        rd["y0"] = rd["y"]
        rd["y"] = [want[k] if pin[k] else y[k] for k in rd["node"]]
    for a in pads:
        a["y"] = max(MIN_PAD_Y, y[a["node"]])
    return dict(free=sum(not p for p in pin), clash=sorted({names[i] for i in clash}), loose=sorted(names[k] for k in loose))


# ----------------------------------------------------------------------------- cut and fill


def batter(e):
    """Height a pad slope may gain over e studs: the road batter of CG.grade, but never steeper than 0.95, so that a pad can be
    walked to from every side (the pad batter of the generator gets steeper than the walk model allows and closed the line start_04 - E23)."""
    return 0.6 * e + e * e / 150.0 if e <= 26.25 else 20.34375 + 0.95 * (e - 26.25)


def stamp_pads_and_roads(t, roads, pads, old_pads, pinned, newpad):
    """CG.grade for the new pads and the road samples that moved or whose ground was cut by a pad. Never touches pinned or wet pixels."""
    N = CG.N
    touched = set()
    for a in pads:
        close = [(o[1], o[2], o[3], o[4]) for o in old_pads if M.dist((a["x"], a["z"]), (o[1], o[2])) < a["flat"] + o[3] + ZONE]
        for r, c, d in t.disc(a["x"], a["z"], a["flat"] + ZONE):
            k = r * N + c
            if d <= a["flat"] or pinned[k] or t.wet_px(r, c):
                continue
            e = d - a["flat"]
            h = min(a["y"] + batter(e), max(a["y"] - batter(e), t.H[r][c]))
            if h == t.H[r][c]:
                continue
            for ox, oz, of, oy in close:  # between a new and a base pad of different height: a ramp, not a cliff at the base pad
                e2 = max(0.0, math.hypot(c * CG.STEP - CG.EXT - ox, r * CG.STEP - CG.EXT - oz) - of)
                if abs(h - oy) > batter(e2):
                    h = a["y"] + (oy - a["y"]) * e / (e + e2)
            t.H[r][c] = h
            touched.add(k)

    samples, dirty = [], []
    for rd in roads:
        hw = CG.ROAD_HW[rd["kind"]]
        flat = max(hw + 2, 12.0)
        for i, p in enumerate(rd["pts"]):
            if i in rd["span"]:
                continue
            new = rd["stub"] or abs(rd["y"][i] - rd["y0"][i]) > 0.04 or any(r * N + c in touched for r, c, _ in t.disc(p[0], p[1], flat + 14))
            samples.append((p, rd["y"][i], flat, new))
            if new:
                dirty.append((p, flat))
    in_core, in_reach = set(), set(touched)
    for p, flat in dirty:
        for r, c, d in t.disc(p[0], p[1], ROAD_REACH):
            in_reach.add(r * N + c)
            if d < flat + 14:
                in_core.add(r * N + c)
    cells = {(int(p[0] // 160), int(p[1] // 160)) for p, _ in dirty}
    cells = {(a + i, b + j) for a, b in cells for i in range(-2, 3) for j in range(-2, 3)}
    near, core = {}, {}
    for p, y, flat, new in samples:
        if (int(p[0] // 160), int(p[1] // 160)) not in cells:
            continue
        for r, c, d in t.disc(p[0], p[1], ROAD_REACH):
            k = r * N + c
            if k not in in_reach:
                continue
            if d < flat + 14 and k in in_core:
                a = core.setdefault(k, [0.0, 0.0, 1e9])
                w = 1.0 / (d * d + 25.0) ** 2
                a[0] += w
                a[1] += w * y
                a[2] = min(a[2], d - flat)
            e = d - flat
            if e > 0 and e < near.get(k, (1e9,))[0]:
                near[k] = (e, y, new)
    for k, (e, y, new) in near.items():
        r, c = divmod(k, N)
        if pinned[k] or newpad[k] or t.wet_px(r, c) or (k in core and core[k][2] <= 0) or not (new or k in touched):
            continue
        lim = 0.6 * e + e * e / 150.0
        t.H[r][c] = min(y + lim, max(y - lim, t.H[r][c]))
    for k, (w, wy, e) in core.items():
        r, c = divmod(k, N)
        if e <= 0 and not pinned[k] and not newpad[k] and not t.wet_px(r, c):
            t.H[r][c] = wy / w
    for a in pads:
        for r, c, _ in t.disc(a["x"], a["z"], a["flat"]):
            if not pinned[r * N + c] and not t.wet_px(r, c):
                t.H[r][c] = a["y"]
    return len(dirty)


def road_mask(t, roads, extra=0.0):
    return disc_mask(t, [(p[0], p[1], CG.ROAD_HW[rd["kind"]] + extra) for rd in roads for p in rd["pts"]])


def paint(t, mats, roads, pads, pinned, roadpx):
    """Pads and stubs are Ground, like the camps and paths of the base map; base roads keep their colour."""
    g = CG.MID["Ground"]
    for x, z, rad in [(a["x"], a["z"], a["paint"]) for a in pads] + [(p[0], p[1], CG.ROAD_HW[rd["kind"]]) for rd in roads if rd["stub"] for p in rd["pts"]]:
        for r, c, _ in t.disc(x, z, rad):
            k = r * CG.N + c
            if not pinned[k] and not roadpx[k] and not t.wet_px(r, c):
                mats[r][c] = g


# ----------------------------------------------------------------------------- mountain chains


def nearest_on(seg, reach, t):
    """pixel -> (distance, side, beyond an end) for the pixels within reach of a chain piece."""
    best = {}
    for i, (a, b) in enumerate(zip(seg, seg[1:])):
        dx, dz = b[0] - a[0], b[1] - a[1]
        l2 = dx * dx + dz * dz
        if l2 < 1e-9:
            continue
        for r, c, _ in t.disc((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, reach + math.sqrt(l2) / 2):
            px, pz = c * CG.STEP - CG.EXT - a[0], r * CG.STEP - CG.EXT - a[1]
            s = (px * dx + pz * dz) / l2
            q = max(0.0, min(1.0, s))
            d = math.hypot(px - q * dx, pz - q * dz)
            k = r * CG.N + c
            if d <= reach and d < best.get(k, (1e9,))[0]:
                best[k] = (d, 1 if dx * pz - dz * px >= 0 else -1, (i == 0 and s < 0) or (i == len(seg) - 2 and s > 1))
    return best


def raise_chains(t, mats, chains, keep, y_max):
    """Cliffs: every pixel of a chain stands RIDGE_EDGE to RIDGE_TOP above the highest ground within two pixels, so no step from the
    ground onto the chain is walkable, also on a slope. Full height up to the pass cut. keep = pixels that must not rise."""
    N, H = CG.N, t.H
    foot = {}
    for ch in chains:
        for seg in M.chain_segments(ch):
            for k, (d, _, _) in nearest_on(seg, RIDGE_HW, t).items():
                foot[k] = min(d, foot.get(k, 1e9))
    new, skipped = {}, 0
    for k, d in foot.items():
        r, c = divmod(k, N)
        if keep[k] or t.wet_px(r, c):
            skipped += 1
            continue
        top = max(max(H[rr][max(0, c - 2):c + 3]) for rr in range(max(0, r - 2), min(N, r + 3)))
        new[k] = min(y_max, top + RIDGE_EDGE + (RIDGE_TOP - RIDGE_EDGE) * (1 - (d / RIDGE_HW) ** 2))
    rise = [h - H[k // N][k % N] for k, h in new.items()]
    for k, h in new.items():
        H[k // N][k % N] = h
        mats[k // N][k % N] = CG.MID["Rock"]
    return foot, dict(pixels=len(new), skipped=skipped, rise_min=round(min(rise, default=0), 1), rise_max=round(max(rise, default=0), 1),
                      top=round(max(new.values(), default=0), 1))


def flood(walk, sources, area):
    """Pixels of area that the walk model reaches; the same steps as CG.Walk.field."""
    N = CG.N
    seen = set(sources)
    todo = list(seen)
    while todo:
        u = todo.pop()
        r, c = divmod(u, N)
        for dr, dc, _ in walk.OFF:
            rr, cc = r + dr, c + dc
            v = rr * N + cc
            if not (0 <= rr < N and 0 <= cc < N) or v in seen or v not in area or not walk.step(u, v):
                continue
            if dr and dc and not (walk.step(u, r * N + cc) and walk.step(u, rr * N + c)):
                continue
            seen.add(v)
            todo.append(v)
    return seen


def dry(walk, k):
    return k in walk.spans or walk.dry(k)


def leaks(walk, t, seg, reach=90.0):
    """Pixels on the far side of a chain piece reached from the near side in its corridor; the ends (passes) are closed."""
    area = {k: v for k, v in nearest_on(seg, reach, t).items() if not v[2]}
    got = flood(walk, [k for k, (d, side, _) in area.items() if side > 0 and d > RIDGE_HW and dry(walk, k)], area)
    return sum(1 for k in got if area[k][1] < 0 and area[k][0] > RIDGE_HW)


def pass_open(walk, t, ch, ps):
    """(far pixels reached, dry far pixels) for a walk straight through the cut of a pass, 100 studs to both sides."""
    line = M.dense([tuple(p) for p in ch["points"]], 6.0)
    at = (ps["x"], ps["z"])
    i = min(range(len(line)), key=lambda j: M.dist(line[j], at))
    a, b = line[max(0, i - 10)], line[min(len(line) - 1, i + 10)]
    L = M.dist(a, b)
    ux, uz = (b[0] - a[0]) / L, (b[1] - a[1]) / L
    area = {}
    for r, c, _ in t.disc(at[0], at[1], math.hypot(ps["width"] / 2, 100.0)):
        x, z = c * CG.STEP - CG.EXT - at[0], r * CG.STEP - CG.EXT - at[1]
        along, across = x * ux + z * uz, z * ux - x * uz
        if abs(along) <= ps["width"] / 2 - RIDGE_HW and abs(across) <= 100.0:
            area[r * CG.N + c] = across
    got = flood(walk, [k for k, v in area.items() if v > 60 and dry(walk, k)], area)
    far = [k for k, v in area.items() if v < -60 and dry(walk, k)]
    return sum(k in got for k in far), len(far)


# ----------------------------------------------------------------------------- files


def load_colours(base, info):
    """Material id per pixel, N x N."""
    of = {p: i for i, p in enumerate(CG.PAL)}
    mats = [bytearray(CG.N) for _ in range(CG.N)]
    for tl in info["tiles"]:
        w, _, bits, ct, rows = M.read_png(os.path.join(base, tl["colormap"]))
        if (bits, ct) != (8, 2):
            raise ValueError("unexpected colormap format " + tl["colormap"])
        pw = tl["pixel_window"]
        for r, row in enumerate(rows):
            mats[pw["row0"] + r][pw["col0"]:pw["col0"] + w] = bytes(of[row[c:c + 3]] for c in range(0, 3 * w, 3))
    return mats


def quantize(H, info):
    k = 65535.0 / (info["y_max"] - info["y_min"])
    return [array.array("H", [min(65535, max(0, int((h - info["y_min"]) * k + 0.5))) for h in row]) for row in H]


def write_all(out, Q, mats, info, world, extra, H):
    os.makedirs(out, exist_ok=True)
    hrows = [struct.pack(">%dH" % len(row), *row) for row in Q]
    crows = [b"".join([CG.PAL[v] for v in row]) for row in mats]
    for tl in info["tiles"]:
        pw = tl["pixel_window"]
        r0, c0, w, h = pw["row0"], pw["col0"], pw["width"], pw["height"]
        CG.write_png(os.path.join(out, tl["heightmap"]), w, h, [q[c0 * 2:(c0 + w) * 2] for q in hrows[r0:r0 + h]], 0, 16)
        CG.write_png(os.path.join(out, tl["colormap"]), w, h, [q[c0 * 3:(c0 + w) * 3] for q in crows[r0:r0 + h]], 2, 8)
    info = dict(info, actual_min_y=round(min(map(min, H)), 1), actual_max_y=round(max(map(max, H)), 1))
    with open(os.path.join(out, "import.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(info, fh, indent=1)
    CG.write_world(os.path.join(out, "world.json"), world)
    with open(os.path.join(out, EXTRA_FILE), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(extra, fh, indent=1, ensure_ascii=False)
        fh.write("\n")
    with open(os.path.join(out, "SHA256SUMS.txt"), "w", newline="\n") as fh:
        for f in sorted(M.BASE_FILES + [EXTRA_FILE]):
            fh.write("%s *%s\n" % (M.sha256(os.path.join(out, f)), f))


def edges_shared(folder, info):
    ims = {}
    for tl in info["tiles"]:
        for key in ("heightmap", "colormap"):
            ims[tl["name"][-2:], key] = M.read_png(os.path.join(folder, tl[key]))[4]
    ok = True
    for key, b in (("heightmap", 2), ("colormap", 3)):
        for a, c in (("00", "01"), ("10", "11")):
            ok &= all(p[-b:] == q[:b] for p, q in zip(ims[a, key], ims[c, key]))
        for a, c in (("00", "10"), ("01", "11")):
            ok &= ims[a, key][-1] == ims[c, key][0]
    return ok


# ----------------------------------------------------------------------------- checks


def steep_segments(t0, t1, roads):
    """((road, index, grade before, grade now) above the limit and worse than before, count above the limit in the base, worst grade now of all moved or new)."""
    bad, before, worst = [], 0, 0.0
    for rd in roads:
        pts = rd["pts"]
        for i in range(1, len(pts)):
            L = M.dist(pts[i - 1], pts[i])
            if L < 1e-6 or (i in rd["deck"] and i - 1 in rd["deck"]):
                continue
            g1 = max(abs(t1.at(*pts[i]) - t1.at(*pts[i - 1])), abs(rd["y"][i] - rd["y"][i - 1])) / L
            g0 = 0.0 if rd["stub"] else max(abs(t0.at(*pts[i]) - t0.at(*pts[i - 1])), abs(rd["y0"][i] - rd["y0"][i - 1])) / L
            before += g0 > GRADE_LIMIT
            if abs(g1 - g0) > 0.005:
                worst = max(worst, g1)
                if g1 > GRADE_LIMIT and g1 > g0:
                    bad.append((rd["id"], i, round(g0, 3), round(g1, 3)))
    return bad, before, worst


def inside_dir(path, folder):
    path, folder = (os.path.normcase(os.path.realpath(p)) for p in (path, folder))
    return path == folder or path.startswith(folder + os.sep)


def build(out):
    N = CG.N
    if inside_dir(out, M.OUT):
        sys.exit("the output folder must not lie in docs/maps/masterplan")
    results = []

    def check(name, ok, detail=""):
        results.append((name, bool(ok)))
        M.check(name, ok, detail)
    CG.log("load the base map")
    bad = M.verify_sums()
    if bad:
        sys.exit("base files differ from SHA256SUMS.txt: %s" % bad)
    P = M.Plan()
    if P.errors:
        sys.exit("overlay does not fit the base: %s" % P.errors[:5])
    P.load_terrain()
    world, ov, info = P.world, P.ov, P.info
    mats = load_colours(M.BASE, info)
    lava = bytearray(a or m == CG.MID["CrackedLava"] for a, m in zip(P.lava, b"".join(mats)))
    H0, mats0 = P.H, [bytes(row) for row in mats]
    t0, t = ground(H0, lava), ground([array.array("f", row) for row in H0], lava)

    CG.log("solve heights")
    old, pads = base_pads(world, t0), new_pads(ov, t0)
    pinned = disc_mask(t, [o[1:4] for o in old])
    newpad = disc_mask(t, [(a["x"], a["z"], a["flat"]) for a in pads])
    roads = base_roads(world) + stub_roads(ov, t0)
    sol = solve_all(roads, pads, old, pinned)
    base = [rd for rd in roads if not rd["stub"]]
    stubs = [rd for rd in roads if rd["stub"]]
    moved = [abs(y - y0) for rd in base for y, y0 in zip(rd["y"], rd["y0"]) if abs(y - y0) > 0.04]
    print("     %d base road samples moved, most %.1f studs; %d free heights" % (len(moved), max(moved, default=0.0), sol["free"]))
    print("     no height within the grade (mean of the limits used): %s" % (sol["clash"] or "none"))
    print("     pads without a slope limit to the roads beside them: %s" % (sol["loose"] or "none"))
    print("     pads off their mean ground: " + ", ".join("%s %+.1f" % (a["id"], a["y"] - a["want"]) for a in sorted(pads, key=lambda a: -abs(a["y"] - a["want"]))[:8]))

    CG.log("cut and fill")
    n = stamp_pads_and_roads(t, roads, pads, old, pinned, newpad)
    paint(t, mats, roads, pads, pinned, road_mask(t, base))
    print("     %d road samples stamped again" % n)
    CG.log("mountain chains")
    keep = road_mask(t, roads, 2.0)
    keep = bytearray(a | b | c for a, b, c in zip(keep, pinned, newpad))
    before_chains = [array.array("f", row) for row in t.H]
    foot, st = raise_chains(t, mats, P.chains, keep, info["y_max"] - 1.0)
    print("     chains: %s" % st)

    CG.log("write " + out)
    Q0, Q = quantize(H0, info), quantize(t.H, info)
    for rw, rd in zip(world["roads"], base):
        rw["heights"] = [y0 if abs(y - y0) <= 0.04 else round(y, 1) for y, y0 in zip(rd["y"], rd["y0"])]
    # the ends of every bridge are fixed nodes, so every deckY stays valid
    decks = [rd["id"] for rd in base for i in rd["deck"] if rd["y"][i] != rd["y0"][i]]
    extra = dict(note="Heights of the overlay places on the terrain of this folder (tools/design/masterplan_terrain.py). Kept out of world.json: Plan.merge refuses overlay ids there.",
                 pads=[dict(id=a["id"], x=a["x"], z=a["z"], flat=a["flat"], padY=round(a["y"], 1), ground=round(a["want"], 1)) for a in pads],
                 roads=[dict(id=rd["id"], kind=rd["kind"], points=[[round(v, 1) for v in p] for p in rd["pts"]], heights=[round(y, 1) for y in rd["y"]]) for rd in stubs])
    write_all(out, Q, mats, info, world, extra, t.H)

    CG.log("checks")
    del M.FAILS[:]
    check("tiles share their edges (read back)", edges_shared(out, info))
    zone = disc_mask(t, [(a["x"], a["z"], a["flat"] + INFLUENCE) for a in pads] + [(p[0], p[1], INFLUENCE) for rd in stubs for p in rd["pts"][::4]])
    for k in foot:
        zone[k] = 1
    changed = [r * N + c for r in range(N) if Q[r] != Q0[r] or mats[r] != mats0[r] for c in range(N) if Q[r][c] != Q0[r][c] or mats[r][c] != mats0[r][c]]
    check("pixels outside the influence unchanged", all(zone[k] for k in changed), "%d of %d pixels changed" % (len(changed), N * N))
    check("base pads, starts and exits unchanged", not any(pinned[k] for k in changed), "%d pads" % len(old))
    check("water and lava unchanged", not any(t0.wet_px(k // N, k % N) for k in changed))
    H1, _ = M.load_heights(out)
    t1 = ground(H1, lava)
    uneven, wet = [], []
    for a in pads:
        cells = [(r, c) for r, c, _ in t.disc(a["x"], a["z"], a["flat"]) if not pinned[r * N + c]]
        hs = [H1[r][c] for r, c in cells if not t1.wet_px(r, c)]
        if max(hs) - min(hs) > 0.05:
            uneven.append((a["id"], round(max(hs) - min(hs), 2)))
        if len(hs) < len(cells):
            wet.append((a["id"], len(cells) - len(hs)))
    check("new pads flat and above sea level", not uneven and min(a["y"] for a in pads) > 0.3, uneven or "%d pads, y %.1f .. %.1f, wet pixels %s" % (
        len(pads), min(a["y"] for a in pads), max(a["y"] for a in pads), wet or "none"))
    steep, before, worst = steep_segments(t0, t1, roads)
    check("road grade: no new or worse segment above %.2f" % GRADE_LIMIT, not steep, steep[:8] or "%d in the base already, worst changed or new %.3f" % (before, worst))
    check("bridge decks unchanged", not decks, decks[:5])
    rose = [k for k in foot if keep[k] and t.H[k // N][k % N] != before_chains[k // N][k % N]]
    check("chains raise no road, pad or water pixel and stay in the import range", not rose and st["top"] < info["y_max"] and st["rise_min"] >= RIDGE_EDGE, st)
    walk0, walk = CG.Walk(H0, lava, P.spans), CG.Walk(H1, lava, P.spans)
    shut, control, pieces = [], 0, 0
    for ch in P.chains:
        for i, seg in enumerate(M.chain_segments(ch)):
            pieces += 1
            control += leaks(walk0, t, seg) > 0
            n = leaks(walk, t, seg)
            if n:
                shut.append((ch["id"], i, n))
    check("chains block the walk model by height alone, passes closed", not shut, shut or "%d pieces; the base map leaks in %d of them" % (pieces, control))
    res = [(ch["id"], round(ps["x"]), round(ps["z"])) + pass_open(walk, t, ch, ps) for ch in P.chains for ps in ch["passes"]]
    check("passes walkable", all(q[3] > 0 for q in res), [q for q in res if not q[3]] or "%d passes, least share of the far side reached %.0f %%" % (
        len(res), 100 * min(q[3] / q[4] for q in res)))
    lab = CG.components(t1, P.spans)
    home = lab[CG.px_of((world["spawns"][0]["x"], world["spawns"][0]["z"]))]
    cut = [a["id"] for a in pads if lab[CG.px_of((a["x"], a["z"]))] != home]
    check("every new pad can be walked to from start_01", not cut, cut or "%d pads" % len(pads))
    r = subprocess.run([sys.executable, "-I", os.path.join(HERE, "terrain_pack.py"), out], capture_output=True, text=True, encoding="utf-8", errors="replace")
    print("     " + (r.stdout + r.stderr).strip().replace("\n", "\n     "))
    check("terrain_pack.py accepts the folder", r.returncode == 0)
    CG.log("masterplan checks on the new data")
    P1 = M.Plan(base=out)
    P1.load_terrain()
    M.evaluate(P1)  # clears M.FAILS first
    fails = [name for name, ok in results if not ok] + ["masterplan: " + f for f in M.FAILS]
    flag = os.path.join(out, "CHECKS_FAILED.txt")
    if fails:
        with open(flag, "w", encoding="utf-8", newline="\n") as fh:
            fh.write("\n".join(fails) + "\n")
    elif os.path.exists(flag):
        os.remove(flag)
    return fails


def main(argv):
    began = time.time()
    fails = build(os.path.abspath(argv[0]) if argv else DEFAULT_OUT)
    print("RESULT: %s (%.0f s)" % ("FAILED %s" % fails if fails else "all checks passed", time.time() - began))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
