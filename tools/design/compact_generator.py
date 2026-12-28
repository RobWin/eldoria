#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Terrain data of the compact Vier Reiche (13312 x 13312 studs, scale 0.832). Touches neither Studio nor the repository.

  py -I tools/design/compact_generator.py WORLD_JSON OUT_DIR
  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/design/compact_generator.py -- --draw OUT_DIR

WORLD_JSON is the old docs/maps/four-realms/world.json (read only). The first call writes the four Terrain Editor tiles
(heightmap and colormap), import.json, world.json, nav/ and preview_relief.png, then runs the self-check and
exits non-zero when a check fails. The second call draws karte-kompakt.png from the written world.json (needs Blender).

How the terrain is made
  1. Geometry (sites, starts, exits, lakes, rivers, lava, regions) comes from compact_world_map.compact_model at SCALE.
     Two landmarks that the old world.json does not know are added first and pinned (LANDMARKS).
  2. The dry relief is the height loop of the old generator (scripts/design/gen_four_realms.py), sampled at old
     coordinates and scaled by SCALE, WITHOUT the volcano, the river valleys and the lakes.
  3. Volcano, valleys, lakes, river beds and lava are applied from the geometry of step 1.
  4. Exits stand where a start passes adventures on the way (EXITS, rule in compact_world_map.route_gaps); small camps fill gaps.
  5. Roads are routed again with foreign sites as obstacles; the roads of the drawing are the cheap corridor. Heights of
     roads and pads are solved together so that no road is steeper than ROAD_GRADE, then cut and filled at real widths.
Coordinates: x east, z south, studs, origin = map centre. Standard library only, deterministic.
"""
import array
import heapq
import json
import math
import multiprocessing
import os
import random
import struct
import sys
import time
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import compact_world_map as CW  # noqa: E402
import settlement_plans as SP  # noqa: E402

SIDE = 13312.0
OLD_SIDE = 16000.0
SCALE = SIDE / OLD_SIDE  # 0.832
EXT = SIDE / 2
STEP = 8.0  # studs per pixel
N = 1665  # pixels of the whole map; a tile has TILE pixels and shares its edge rows with the neighbours
TILE = 833
G = 513  # coarse grid of the old height loop
GSTEP = SIDE / (G - 1)
GN = 257  # route grid
GS = SIDE / (GN - 1)
Y_MIN = -100.0

# Missing in the old world.json. Radius of the war fortress: half diagonal of FORT_RECT in tools/studio/vr_realmplace.luau
# (358 x 168 studs, 198) plus its ramp; position = first entry of SITES.fortress there. Neither radius is scaled.
LANDMARKS = [
    dict(id="city_goldlaubkron", name="Goldlaubkron", x=-5920.0, z=-1960.0, type="elf_city", race="elf", r=500.0),
    dict(id="fortress_kriegsfestung", name="Kriegsfestung", x=6500.0, z=4200.0, type="war_fortress", race="orc", r=220.0),
]
# Built by tools/studio but unknown to the old world.json. They are set after the relaxation, on the free place nearest to
# their scaled old position, so that they move nothing else. old x, z: first usable entry of FORTRESS_SITES / ELF_SITES
# (vr_strongholds.luau) and SITES.town (vr_realmplace.luau). Radii are real sizes: fortress = half diagonal of its 282 x 566
# studs; town = half diagonal of TOWN_RECT; tree settlement = main tree, bridge and neighbour tree.
# "at" = other place than the scaled old one, chosen so that starts 8 and 9 have a site on their way (map coordinates).
BUILT = [
    dict(id="fortress_nachtstollen", name="Nachtstollen", x=1300.0, z=-4400.0, kind="landmark", type="dwarf_fortress", race="dwarf", r=320.0),
    dict(id="town_marktstadt", name="Marktstadt", x=1075.0, z=6650.0, kind="village", type="market_town", race="human", r=140.0,
         at=(-2275.0, 5595.0)),
    dict(id="tree_silberrast", name="Silberrast", x=-4360.0, z=740.0, kind="surprise", type="tree_settlement", race="elf", r=160.0),
    dict(id="tree_lichtwipfel", name="Lichtwipfel", x=-2740.0, z=20.0, kind="surprise", type="tree_settlement", race="elf", r=160.0),
    dict(id="tree_hainstern", name="Hainstern", x=-3880.0, z=3760.0, kind="surprise", type="tree_settlement", race="elf", r=160.0),
    dict(id="tree_wisperkron", name="Wisperkron", x=-6880.0, z=6260.0, kind="surprise", type="tree_settlement", race="elf", r=160.0,
         at=(-4650.0, 5060.0)),
    dict(id="tree_taublick", name="Taublick", x=-4960.0, z=-580.0, kind="surprise", type="tree_settlement", race="elf", r=160.0),
]
BUILT_REACH = 400.0  # a built site is reported as not placeable when no free place lies this close
# Small moves of existing sites (studs, map coordinates) after the relaxation. An exit keeps START_CLEAR from a site edge and
# lies at most 2500 from its start, so the path to it can only pass a village that is near enough to the start.
NUDGE = {
    "village_hammerfurt": (-90.0, 270.0),
    "village_tiefader": (-95.0, -98.0),
    "castle_lumenhold": (-116.0, 155.0),
    "village_nebelwacht": (-260.0, -60.0),
    "village_mondquell": (-194.0, 49.0),
    "village_aehrenfeld": (71.0, 131.0),
    "camp_54": (140.0, -216.0),
}
# Exits found by the search of this file (--search-exits), map coordinates; two were then set by hand: (244, -4256), because the
# found place needed a detour that the final ground does not have, and (3894, -4456), whose road is not on the way of start 12.
# The self-check measures all of them on the final map.
EXITS = [
    (-4706.0, -3756.0), (-4706.0, -2856.0), (-4556.0, 594.0), (-3756.0, 1844.0), (-3056.0, 4294.0), (-1006.0, -3856.0),
    (-6.0, 3994.0), (244.0, -4256.0), (794.0, 3494.0), (3894.0, 4744.0), (4894.0, 3094.0), (3894.0, -4456.0),
    (-3756.0, 4844.0), (3844.0, -3956.0), (3494.0, -2306.0), (-2656.0, -3306.0), (3794.0, -6.0), (3994.0, -906.0),
]
START_EXIT_MIN = 1200.0
SAFE_RADIUS, LOOT_RADIUS, START_SPACING = 220.0, 900.0, 600.0  # src/server/RealmPlan.luau
EXTRACT_CLEARANCE, EXTRACT_SPACING = 150.0, 500.0
MAX_SLOPE = math.tan(math.radians(25.0))
ROAD_GRADE = 0.25
ROAD_HW = {"main": 14.0, "side": 10.0, "path": 7.0}  # real half widths, not scaled
ROAD_CODE = {"path": 1, "side": 2, "main": 3}
ROAD_NAME = {"main": "Hauptstraße", "side": "Nebenstraße", "path": "Pfad"}
PAD_EDGE = 10.0  # flat ground beyond the site radius
ROUTE_MARGIN = 35.0
SPOT_R = 40.0  # flat disc of a start or an exit

# ---- constants of the old height loop, old coordinates
O_ZB = [(-8000, -3200), (-5200, -3900), (-2200, -3500), (1200, -4200), (4200, -3600), (8000, -4300)]
O_XF = [(-4200, 1200), (-1500, 2000), (1200, 1200), (3600, 2600), (8000, 2000)]
O_XE = [(-3500, -2200), (-800, -1800), (1800, -2600), (4400, -1900), (8000, -3200)]
O_MOOR = [(2800, 3500), (8000, 3500), (8000, 8000), (2300, 8000)]
O_FORESTS = [(100, -2800, 700), (-200, 3200, 850), (900, -600, 500)]

PALETTE = {"Grass": "6A7F3F", "Ground": "665C3B", "LeafyGrass": "73844A", "Rock": "666C6F", "Snow": "C3C7DA", "Basalt": "1E1E25",
           "Sandstone": "895A47", "Sand": "8F7E5F", "Mud": "3A2E24", "Slate": "3F7F6B", "CrackedLava": "E89C4A"}
MATS = list(PALETTE)
MID = {k: i for i, k in enumerate(MATS)}
PAL = [bytes.fromhex(v) for v in PALETTE.values()]
CLASS_OF = {"Grass": "g", "LeafyGrass": "f", "Ground": "d", "Mud": "d", "Sand": "s", "Sandstone": "s", "Rock": "r", "Slate": "r",
            "Basalt": "a", "CrackedLava": "l", "Snow": "n"}

T0 = time.time()
FAILS = []


def log(msg):
    print("[%6.1fs] %s" % (time.time() - T0, msg), flush=True)


def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + (" - " + str(detail) if detail != "" else ""), flush=True)
    if not ok:
        FAILS.append(name)


def sstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def interp(pts, t):
    if t <= pts[0][0]:
        return pts[0][1]
    for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
        if t <= t1:
            return v0 + (v1 - v0) * (t - t0) / (t1 - t0)
    return pts[-1][1]


dist = CW.d2


# ----------------------------------------------------------------------------- geometry


def geometry(world_path):
    d = CW.load_world(world_path)
    if d["extents"] != [-8000, 8000]:
        sys.exit("unexpected extents in the old world.json: %s" % d["extents"])
    R, src = CW.plan_radii(False)
    log("footprints: " + src)
    if src.startswith("Konstanten"):
        sys.exit("the settlement plans cannot be built; their radii are needed")
    cur = CW.current_model(d, R)
    for lm in LANDMARKS:
        cur["sites"].append(dict(lm, kind="landmark", est=False, new=False, gate=None))
    cur["pinned"] = tuple(lm["id"] for lm in LANDMARKS)
    CW.START_CLEAR = SAFE_RADIUS + 10  # the drawing uses 120, but RealmPlan.SAFE_RADIUS is 220
    m = CW.compact_model(cur, SCALE, R)
    for s in m["sites"]:
        if s["id"] in NUDGE:
            s["x"], s["z"] = s["x"] + NUDGE[s["id"]][0], s["z"] + NUDGE[s["id"]][1]
    add_built_sites(m, {r["id"]: r["poly"] for r in m["regions"]})
    dwarf = [(q[0] * SCALE, q[1] * SCALE) for r in d["regions"] if r["id"] == "dwarf" for q in r["polygon"]]
    a = CW.analyse(m, dwarf, "KOMPAKT")
    CW.report(m, a)
    check("drawing: no overlapping footprints", not a["overlaps"], a["overlaps"][:4] or "")
    check("drawing: no site in lake, crater or lava", a["keepout_viol"] == 0)
    check("drawing: roads connected, connectors clear", a["net"].ncomp == 1 and not a["conn_hits"] and not a["unroutable"] and not a["res_hits"])
    check("drawing: river crossings bridged, no road in a lake", a["bridge"] == (0, 0, 0), a["bridge"])
    check("drawing: two exits per start in the window", all(
        sum(1 for r in a["rows"] if r[0] == s["id"] and CW.AUTH_MIN <= r[2] <= CW.AUTH_MAX) >= 2 for s in m["starts"]))
    # The region terms of the height loop are sampled at old coordinates: right only while the regions are purely scaled.
    regs = {r["id"]: r["poly"] for r in m["regions"]}

    def scaled_in(pts, poly):
        return all(any(dist((x * SCALE, z * SCALE), q) < 0.5 for q in poly) for x, z in pts)
    check("region terms: mountain edge = drawing", scaled_in(O_ZB, regs["dwarf"]))
    check("region terms: south-east lowland = drawing", scaled_in(O_MOOR, regs["moor"]))
    front = [r for r in m["regions"] if r["id"] == "front"][0]["line"]
    off = max(abs(interp([(z * SCALE, x * SCALE) for z, x in O_XF], q[1]) - q[0]) for q in front)
    check("region terms: front line inside the front belt of the drawing", off <= 350 * SCALE, "largest offset %.0f studs" % off)
    out = [s["name"] for s in m["sites"] if s["race"] in ("dwarf", "elf", "orc", "human") and s["r"] >= 200
           and not CW.in_poly((s["x"], s["z"]), regs[s["race"]])]
    log("large sites whose centre is outside their own realm: %s" % (out or "none"))
    return d, m


def add_built_sites(m, regs):
    """BUILT sites on the free place nearest to their scaled old position: own realm, no pad overlap, clear of starts,
    lakes, crater and lava."""
    missing = []
    for b in BUILT:
        x0, z0 = b.get("at") or (b["x"] * SCALE, b["z"] * SCALE)
        rad = b["r"]
        spots = sorted((math.hypot(i, j) * 20.0, x0 + i * 20.0, z0 + j * 20.0) for i in range(-20, 21) for j in range(-20, 21))
        for off, x, z in spots:
            if off > BUILT_REACH or max(abs(x), abs(z)) + rad > EXT - 60 or not CW.in_poly((x, z), regs[b["race"]]):
                continue
            if any(dist((x, z), (o["x"], o["z"])) < rad + o["r"] + CW.GAP for o in m["sites"]):
                continue
            if any(dist((x, z), (o["x"], o["z"])) < rad + SAFE_RADIUS + 10 for o in m["starts"]) or CW.keepouts(m, dict(x=x, z=z, r=rad)):
                continue
            m["sites"].append(dict({k: v for k, v in b.items() if k != "at"}, x=x, z=z, est=False, new=False, gate=None))
            log("built site %s at (%.0f, %.0f), %.0f studs from its scaled old position" % (
                b["name"], x, z, dist((x, z), (b["x"] * SCALE, b["z"] * SCALE))))
            break
        else:
            missing.append(b["name"])
    check("built sites placed", not missing, missing or len(BUILT))


def camps_for_starts(m, t):
    """RealmPlan wants two camps within 900 studs of a start. Starts moved, so spare camps follow them, to the flattest place."""
    camps = [s for s in m["sites"] if s["type"] == "guarded_camp"]
    moved = []

    def near(st):
        return [c for c in camps if dist((c["x"], c["z"]), (st["x"], st["z"])) <= LOOT_RADIUS]
    for st in m["starts"]:
        while len(near(st)) < 2:
            spare = [c for c in camps if all(c not in near(o) or len(near(o)) > 2 for o in m["starts"]) and c not in near(st)]
            found = []
            for rad in (520, 600, 680, 760, 840):
                for k in range(24):
                    x, z = st["x"] + rad * math.cos(k * math.pi / 12), st["z"] + rad * math.sin(k * math.pi / 12)
                    if max(abs(x), abs(z)) > EXT - 200:
                        continue
                    if any(dist((x, z), (o["x"], o["z"])) < o["r"] + 60 + (120 if o["type"] != "guarded_camp" else 280) for o in m["sites"]):
                        continue
                    if any(dist((x, z), (o["x"], o["z"])) < SAFE_RADIUS + 70 for o in m["starts"] + m["exits"]):
                        continue
                    if CW.keepouts(m, dict(x=x, z=z, r=60.0)) or any(CW.poly_dist((x, z), rv["pts"]) < 200 for rv in m["rivers"] + m["lava"]):
                        continue
                    ys = [t.at(x + a * math.cos(q * math.pi / 4), z + a * math.sin(q * math.pi / 4)) for a in (0, 35, 70) for q in range(8)]
                    found.append((max(ys) - min(ys) + 0.3 * abs(sum(ys) / len(ys) - t.at(st["x"], st["z"])), x, z))
            if not found or not spare:
                break
            got = min(found)[1:]
            c = min(spare, key=lambda q: dist((q["x"], q["z"]), got))
            moved.append((c["name"], st["name"], round(dist((c["x"], c["z"]), got))))
            c["x"], c["z"] = got
    log("camps moved to a start that had fewer than two: %s" % (moved or "none"))


def bend_streams(m):
    """Rivers and lava keep clear of every pad: points inside are pushed out, then smoothed."""
    for rv in m["rivers"] + m["lava"]:
        pts = resample(rv["pts"], 30.0)[0]
        near = [s for s in m["sites"] if not s.get("lake") and s["type"] != "troll_bridge"
                and CW.poly_dist((s["x"], s["z"]), pts) < s["r"] + PAD_EDGE + rv["width"] / 2 + 45]
        rv["_bent"] = [(s["name"], round(s["r"] + PAD_EDGE + rv["width"] / 2 + 45 - CW.poly_dist((s["x"], s["z"]), pts))) for s in near]
        ends = (pts[0], pts[-1])

        def push(p):
            for s in near:
                need = s["r"] + PAD_EDGE + rv["width"] / 2 + 50
                dd = dist(p, (s["x"], s["z"]))
                if dd < need:
                    p = (s["x"] + (p[0] - s["x"]) / dd * need, s["z"] + (p[1] - s["z"]) / dd * need)
            return p
        for it in range(80 if near else 0):
            pts = [push(p) for p in pts]
            if it < 79:
                pts = [pts[0]] + [((a[0] + 2 * b[0] + c[0]) / 4, (a[1] + 2 * b[1] + c[1]) / 4) for a, b, c in zip(pts, pts[1:], pts[2:])] + [pts[-1]]
        # a stream that ended at the old map edge must still reach it, a tributary must still end in the main river
        for k in (0, -1):
            e = ends[k]
            if abs(e[1]) > EXT - 60:
                pts[k] = (e[0], math.copysign(EXT, e[1]))
        rv["pts"] = pts
    main, trib = m["rivers"][0]["pts"], m["rivers"][1]["pts"]
    trib.append(min(main, key=lambda p: dist(p, trib[-1])))
    for rv in m["rivers"] + m["lava"]:
        log("%s bent around: %s" % (rv["name"], rv.pop("_bent") or "nothing"))


# ----------------------------------------------------------------------------- noise and grids (old generator)


def noise_grid(seed, wl, octaves, ridged=False, persistence=0.5):
    step = OLD_SIDE / (G - 1)
    acc = [[0.0] * G for _ in range(G)]
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        w = wl / (2 ** o)
        k = int(OLD_SIDE / w) + 3
        rnd = random.Random(seed * 131 + o)
        lat = [[rnd.random() for _ in range(k)] for _ in range(k)]
        idx, fr = [], []
        for i in range(G):
            u = i * step / w
            iu = int(u)
            f = u - iu
            idx.append(iu)
            fr.append(f * f * (3 - 2 * f))
        for j in range(G):
            r0, r1, fy = lat[idx[j]], lat[idx[j] + 1], fr[j]
            row = [(r0[a] * (1 - fx) + r0[a + 1] * fx) * (1 - fy) + (r1[a] * (1 - fx) + r1[a + 1] * fx) * fy for a, fx in zip(idx, fr)]
            if ridged:
                row = [(1 - abs(2 * min(1.0, max(0.0, (v - 0.5) * 2.4 + 0.5)) - 1)) ** 2 for v in row]
            acc[j] = [p + amp * v for p, v in zip(acc[j], row)]
        tot += amp
        amp *= persistence
    return [[v / tot for v in row] for row in acc]


def distance_field(points):
    """Two-pass chamfer distance (studs) on the coarse grid."""
    d = [[1e18] * G for _ in range(G)]
    for x, z in points:
        i, j = int(round((x + EXT) / GSTEP)), int(round((z + EXT) / GSTEP))
        if 0 <= i < G and 0 <= j < G:
            d[j][i] = 0.0
    q = math.sqrt(2)
    for rows, cols, dj, di in ((range(G), range(G), -1, -1), (range(G - 1, -1, -1), range(G - 1, -1, -1), 1, 1)):
        for j in rows:
            row = d[j]
            up = d[j + dj] if 0 <= j + dj < G else None
            for i in cols:
                v = row[i]
                if 0 <= i + di < G:
                    v = min(v, row[i + di] + 1)
                if up:
                    v = min(v, up[i] + 1)
                    if i > 0:
                        v = min(v, up[i - 1] + q)
                    if i < G - 1:
                        v = min(v, up[i + 1] + q)
                row[i] = v
    return [[v * GSTEP for v in row] for row in d]


def upsample(grid):
    """513 -> N with the eased weights of the old generator (smoothstep between the coarse nodes)."""
    pos = []
    for i in range(N):
        k, rem = divmod(i * (G - 1), N - 1)
        t = rem / (N - 1)
        if k == G - 1:
            k, t = G - 2, 1.0
        pos.append((k, t * t * (3 - 2 * t)))
    out = []
    for j, w in pos:
        vals = [p + (q - p) * w for p, q in zip(grid[j], grid[j + 1])]
        out.append(array.array("f", [vals[k] + (vals[k + 1] - vals[k]) * t for k, t in pos]))
    return out


def resample(pts, ds):
    cum = [0.0]
    for a, b in zip(pts, pts[1:]):
        cum.append(cum[-1] + dist(a, b))
    n = max(1, int(round(cum[-1] / ds)))
    out, k = [], 0
    for i in range(n + 1):
        s = cum[-1] * i / n
        while k < len(pts) - 2 and cum[k + 1] < s:
            k += 1
        seg = cum[k + 1] - cum[k]
        t = 0.0 if seg <= 0 else (s - cum[k]) / seg
        out.append((pts[k][0] + (pts[k + 1][0] - pts[k][0]) * t, pts[k][1] + (pts[k + 1][1] - pts[k][1]) * t))
    return out, cum[-1] / n


def chaikin(pts, it):
    for _ in range(it):
        if len(pts) < 3:
            break
        new = [pts[0]]
        for (x0, z0), (x1, z1) in zip(pts, pts[1:]):
            new.append((0.75 * x0 + 0.25 * x1, 0.75 * z0 + 0.25 * z1))
            new.append((0.25 * x0 + 0.75 * x1, 0.25 * z0 + 0.75 * z1))
        new.append(pts[-1])
        pts = new
    return pts


# ----------------------------------------------------------------------------- terrain


class Terrain:
    def __init__(s, m):
        s.m = m
        s.lava = bytearray(N * N)
        log("noise fields")
        nA, nB = noise_grid(11, 3200, 4), noise_grid(12, 1400, 4)
        nR, nM = noise_grid(13, 2400, 4, ridged=True), noise_grid(14, 2200, 5, ridged=True)
        nD, nF, nP = noise_grid(15, 160, 3), noise_grid(16, 900, 3), noise_grid(17, 420, 3)
        log("relief")
        droot = distance_field([p for r in m["rivers"] for p in CW.dense(r["pts"], 15.0)])
        vol = m["volcano"]
        cone = 1150.0 * SCALE
        ostep = OLD_SIDE / (G - 1)
        zbx = [interp(O_ZB, -8000 + i * ostep) for i in range(G)]
        grid = []
        for j in range(G):
            oz, z = -8000 + j * ostep, -EXT + j * GSTEP
            xfz = interp(O_XF, oz)
            row = []
            for i in range(G):
                # dry relief, old coordinates (ox, oz)
                ox, x = -8000 + i * ostep, -EXT + i * GSTEP
                mt = sstep(zbx[i] + 300, zbx[i] - 1500, oz)
                of = sstep(xfz - 300, xfz + 700, ox)
                h = 35 + (nA[j][i] - 0.5) * 5 * (120 + 100 * of) + (nB[j][i] - 0.5) * 5 * 35 + nR[j][i] * 240 * (0.5 + 0.8 * of)
                h += mt * (180 + 1000 * nM[j][i])
                h += (nD[j][i] - 0.5) * 5 * (4 + 14 * mt + 6 * of)
                h += (nP[j][i] - 0.5) * 70 * math.exp(-((ox - xfz) / 600.0) ** 2)
                low = sstep(2700, 3300, ox) * sstep(3300, 4000, oz)  # south-east lowland (moor)
                r = dist((x, z), (vol["x"], vol["z"]))
                h *= SCALE
                if r < vol["r"]:  # volcano, new geometry; like before the lowland wins over its foot
                    if r >= vol["crater"]:
                        h += cone * (1 - r / vol["r"]) ** 1.7
                    else:
                        h += cone * (1 - vol["crater"] / vol["r"]) ** 1.7 - 300 * SCALE * (1 - (r / vol["crater"]) ** 2)
                h = h * (1 - low) + SCALE * (22 + (nP[j][i] - 0.5) * 30) * low
                h = max(h, 6.0)
                cap = 14 * SCALE + 0.42 * droot[j][i]  # river valleys, new geometry
                k = 80.0 * SCALE
                h = max(4.0, min(h, cap) - max(k - abs(h - cap), 0.0) ** 2 / (4 * k))
                for lk in m["lakes"]:
                    nd = math.hypot((x - lk["x"]) / lk["rx"], (z - lk["z"]) / lk["rz"]) * (1 + (nP[j][i] - 0.5) * 0.5)
                    if nd < 1.7:
                        prof = -22 * (1 - nd * nd) if nd < 1 else 2 + 12 * (nd - 1)
                        h = prof + (h - prof) * sstep(1.0, 1.7, nd)
                row.append(h)
            grid.append(row)
        log("upsample to %d" % N)
        s.H = upsample(grid)
        s.F, s.P = upsample(nF), upsample(nP)
        for rv in m["rivers"]:
            s.channel(rv["pts"], rv["width"] / 2)
        for lv in m["lava"]:
            s.stream(lv["pts"], lv["width"] / 2)
        for r, c, d in s.disc(vol["x"], vol["z"], 150.0 * SCALE):
            s.lava[r * N + c] = 1

    def disc(s, x, z, rad):
        """(row, column, distance) of the pixels within rad."""
        for r in range(max(0, math.ceil((z - rad + EXT) / STEP)), min(N - 1, int((z + rad + EXT) / STEP)) + 1):
            dz = r * STEP - EXT - z
            w = math.sqrt(max(0.0, rad * rad - dz * dz))
            for c in range(max(0, math.ceil((x - w + EXT) / STEP)), min(N - 1, int((x + w + EXT) / STEP)) + 1):
                yield r, c, math.hypot(c * STEP - EXT - x, dz)

    def nearest(s, pts, reach):
        """pixel -> smallest distance to a line."""
        best = {}
        for x, z in CW.dense(pts, 5.0):
            for r, c, d in s.disc(x, z, reach):
                k = r * N + c
                if d < best.get(k, 1e9):
                    best[k] = d
        return best

    def channel(s, pts, hw, bank=120.0):
        for k, d in s.nearest(pts, hw + bank).items():
            r, c = divmod(k, N)
            prof = -10 * (1 - (d / hw) ** 2) if d <= hw else 0.35 * (d - hw)
            t = prof + (s.H[r][c] - prof) * sstep(hw + 8, hw + bank, d)
            s.H[r][c] = min(s.H[r][c], t)

    def stream(s, pts, hw):
        reach = hw + 50
        for k, d in s.nearest(pts, reach).items():
            r, c = divmod(k, N)
            s.H[r][c] -= 12 * (1 - (d / reach) ** 2) ** 2
            if d <= hw:
                s.lava[k] = 1

    def at(s, x, z):
        fx, fz = (x + EXT) / STEP, (z + EXT) / STEP
        c, r = min(N - 2, max(0, int(fx))), min(N - 2, max(0, int(fz)))
        tx, tz = fx - c, fz - r
        a, b = s.H[r], s.H[r + 1]
        return (a[c] * (1 - tx) + a[c + 1] * tx) * (1 - tz) + (b[c] * (1 - tx) + b[c + 1] * tx) * tz

    def wet_px(s, r, c):
        return s.H[r][c] < 0.3 or s.lava[r * N + c] != 0

    def wet(s, x, z):
        return s.wet_px(min(N - 1, max(0, int(round((z + EXT) / STEP)))), min(N - 1, max(0, int(round((x + EXT) / STEP)))))

    def clamp_around(s, x, z, flat, y, reach=320.0):
        """Cut and fill around a pad: the ground may leave the pad height only with a batter that gets steeper outwards."""
        for r, c, d in s.disc(x, z, flat + reach):
            if d > flat and not s.wet_px(r, c):
                e = d - flat
                lim = 0.5 * e + e * e / 300.0
                s.H[r][c] = min(y + lim, max(y - lim, s.H[r][c]))

    def flatten(s, x, z, flat, y):
        for r, c, d in s.disc(x, z, flat):
            if not s.wet_px(r, c):
                s.H[r][c] = y


# ----------------------------------------------------------------------------- roads


class Roads:
    """Router of the old generator on a finer grid. Every foreign site is a hard obstacle; ground within 80 studs of a road of
    the drawing is cheap, so the network follows the drawing where that is legal."""

    def __init__(s, t, m, entries):
        s.t = t
        s.net, s.pieces, s.gate = {}, [], {}
        s.h, s.pen = [], []
        for j in range(GN):
            for i in range(GN):
                r, c = min(N - 1, round(j * GS / STEP)), min(N - 1, round(i * GS / STEP))
                w, acc, cnt = 0.0, 0.0, 0
                for dr in (-5, -2, 0, 2, 5):
                    for dc in (-5, -2, 0, 2, 5):
                        rr, cc = r + dr, c + dc
                        if 0 <= rr < N and 0 <= cc < N:
                            acc += t.H[rr][cc]
                            cnt += 1
                            w = max(w, 6000.0 if t.lava[rr * N + cc] else (450.0 if t.H[rr][cc] < 0.3 else 0.0))
                s.h.append(acc / cnt)
                s.pen.append(w)
        s.mult = [1.0] * (GN * GN)
        for rd in m["roads"]:
            for q in CW.dense(rd["pts"], 40.0):
                for n in s.nodes(q[0], q[1], 0, 80):
                    s.mult[n] = 0.45
        for b in m["bridges"]:  # the crossings of the drawing are the cheap ones
            for n in s.nodes(b["x"], b["z"], 0, 130):
                if 0 < s.pen[n] < 6000:
                    s.pen[n] = 60.0
        s.block = {}
        for e in entries:
            if e["R"]:
                for n in s.nodes(e["x"], e["z"], 0, e["R"] + 14 + ROUTE_MARGIN + 130):
                    s.block.setdefault(n, []).append(e)
        s.off = [(dx, dy, math.hypot(dx, dy) * GS) for dx in range(-2, 3) for dy in range(-2, 3) if math.gcd(dx, dy) == 1]

    @staticmethod
    def xz(n):
        return -EXT + (n % GN) * GS, -EXT + (n // GN) * GS

    def nodes(s, x, z, rin, rout):
        out = []
        for j in range(max(0, int((z - rout + EXT) / GS)), min(GN - 1, int((z + rout + EXT) / GS) + 1) + 1):
            for i in range(max(0, int((x - rout + EXT) / GS)), min(GN - 1, int((x + rout + EXT) / GS) + 1) + 1):
                if rin <= math.hypot(-EXT + i * GS - x, -EXT + j * GS - z) <= rout:
                    out.append(j * GN + i)
        return out

    def path(s, src, goals, own, hw):
        cost = {n: 0.0 for n in src}
        prev = {n: -1 for n in src}
        heap = [(0.0, n) for n in src]
        heapq.heapify(heap)
        while heap:
            d, u = heapq.heappop(heap)
            if d > cost[u]:
                continue
            if u in goals:
                out = []
                while u != -1:
                    out.append(u)
                    u = prev[u]
                return out[::-1]
            ux, uy = u % GN, u // GN
            a = s.xz(u)
            for dx, dy, L in s.off:
                vx, vy = ux + dx, uy + dy
                if not (1 <= vx < GN - 1 and 1 <= vy < GN - 1):
                    continue
                v = vy * GN + vx
                g = abs(s.h[v] - s.h[u]) / L
                if g > 0.9:
                    continue
                nd = d + L * (1 + 14 * g * g + 150 * max(0.0, g - 0.2) ** 2) * (s.mult[u] + s.mult[v]) * 0.5 + (s.pen[u] + s.pen[v]) * 0.5 * L / GS
                if nd >= cost.get(v, 1e18):
                    continue
                lst = s.block.get(u, []) + s.block.get(v, [])
                if lst:
                    b = s.xz(v)
                    if any(CW.seg_dist((e["x"], e["z"]), a, b) < e["R"] + hw + (12 if e["id"] in own else ROUTE_MARGIN) for e in lst):
                        continue
                cost[v], prev[v] = nd, u
                heapq.heappush(heap, (nd, v))
        return None

    def ring(s, e, hw):
        if not e["R"]:
            near = [n for n in s.nodes(e["x"], e["z"], 0, 130) if s.pen[n] == 0]
        else:
            near = [n for n in s.nodes(e["x"], e["z"], e["R"] + hw + 12, e["R"] + hw + 110) if s.pen[n] == 0]
            if e.get("water"):
                near = s.nodes(e["x"], e["z"], e["R"] + hw + 12, e["R"] + hw + 110)
        clear = [n for n in near if all(o is e or dist(s.xz(n), (o["x"], o["z"])) >= o["R"] + hw + ROUTE_MARGIN for o in s.block.get(n, []))]
        return clear

    def connect(s, e, kind, anchor=None):
        hw = ROAD_HW[kind]
        goals = set(s.ring(anchor, hw)) if anchor else set(s.net)
        own = {e["id"]} | ({anchor["id"]} if anchor else set())
        way = s.path(s.ring(e, hw), goals, own, hw)
        if way is None:
            sys.exit("FAIL no route for " + e["id"])

        def gate(o, n):
            q = s.xz(n)
            dd = dist(q, (o["x"], o["z"]))
            g = (o["x"] + o["R"] * (q[0] - o["x"]) / dd, o["z"] + o["R"] * (q[1] - o["z"]) / dd) if o["R"] else (o["x"], o["z"])
            s.gate[o["id"]] = g
            return (g[0], g[1], -1)
        raw = [gate(e, way[0])] + [s.xz(n) + (n,) for n in way]
        if anchor:
            raw.append(gate(anchor, way[-1]))
        else:
            s.split(way[-1])
        s.pieces.append({"raw": raw, "kind": kind, "order": len(s.pieces)})
        for v in raw:
            if v[2] >= 0:
                s.net.setdefault(v[2], len(s.pieces) - 1)

    def split(s, n):
        pi = s.net[n]
        raw = s.pieces[pi]["raw"]
        k = next(i for i, v in enumerate(raw) if v[2] == n)
        if 0 < k < len(raw) - 1:
            s.pieces.append({"raw": raw[k:], "kind": s.pieces[pi]["kind"], "order": s.pieces[pi]["order"]})
            s.pieces[pi]["raw"] = raw[:k + 1]
            for v in raw[k + 1:]:
                if v[2] >= 0 and s.net.get(v[2]) == pi:
                    s.net[v[2]] = len(s.pieces) - 1


GROUPS = [("castle", "main"), ("village", "main"), ("reserve", "main"), ("burnt", "side"), ("start", "side"), ("extraction", "side"),
          ("camp", "path"), ("surprise", "path")]


def route_all(t, m, entries, skip=()):
    net = Roads(t, m, entries)
    anchor = next(e for e in entries if e["id"] == "castle_crownkeep")
    done = [anchor]
    for grp, kind in GROUPS:
        if grp in skip:
            continue
        todo = [e for e in entries if e["grp"] == grp and e is not anchor and e["road"]]
        while todo:
            e = todo[0] if kind == "path" else min(todo, key=lambda q: min(dist((q["x"], q["z"]), (o["x"], o["z"])) for o in done))
            todo.remove(e)
            net.connect(e, kind, None if net.net else anchor)
            done.append(e)
    roads = []
    for pc in sorted(net.pieces, key=lambda p: (-ROAD_CODE[p["kind"]], p["order"])):
        pts, ds = resample(chaikin([(v[0], v[1]) for v in pc["raw"]], 2), 8.0)
        roads.append({"kind": pc["kind"], "pts": pts, "ds": ds})
    return net, roads


def solve_heights(t, roads, entries):
    """One height per road sample and pad. All of them are nodes of a graph; |dy| <= ROAD_GRADE * edge length holds on every
    edge because the result is the mean of the two Lipschitz envelopes of the wished heights."""
    want, adj = [], []

    def node(y):
        want.append(y)
        adj.append([])
        return len(want) - 1

    def edge(a, b, length):
        adj[a].append((b, length))
        adj[b].append((a, length))
    cell = 60.0
    where = {}
    ends = {}
    for rd in roads:
        pts = rd["pts"]
        n = len(pts)
        wet = [t.wet(*p) for p in pts]
        span = [any(wet[max(0, i - 2):i + 3]) for i in range(n)]
        z = [t.at(*p) for p in pts]
        rd["spans"] = []
        i = 0
        while i < n:
            if span[i]:
                j = i
                while j + 1 < n and span[j + 1]:
                    j += 1
                ia, ib = max(i - 1, 0), min(j + 1, n - 1)
                za = z[ia] if not span[ia] else 8.0
                zb = z[ib] if not span[ib] else 8.0
                for k in range(ia, ib + 1):
                    z[k] = za + (zb - za) * (k - ia) / max(1, ib - ia)
                rd["spans"].append((i, j))
                i = j
            i += 1
        rd["node"] = []
        for i, p in enumerate(pts):
            lo, hi = max(0, i - 5), min(n, i + 6)
            k = node(max(6.0, sum(z[lo:hi]) / (hi - lo)))
            rd["node"].append(k)
            if i:
                edge(k - 1, k, rd["ds"])
            for ax in (-1, 0, 1):  # roads that run close to each other or cross
                for az in (-1, 0, 1):
                    for q, hw, o in where.get((int(p[0] // cell) + ax, int(p[1] // cell) + az), ()):
                        dd = dist(p, q)
                        if dd < hw + ROAD_HW[rd["kind"]] + 18:
                            edge(k, o, dd)
        for p, k in zip(pts, rd["node"]):
            where.setdefault((int(p[0] // cell), int(p[1] // cell)), []).append((p, ROAD_HW[rd["kind"]], k))
        for i in (0, -1):
            ends.setdefault((round(pts[i][0], 1), round(pts[i][1], 1)), []).append(rd["node"][i])
    for same in ends.values():
        for k in same[1:]:
            edge(same[0], k, 0.0)
    for e in entries:
        e["node"] = node(e["want"])
        for q in range(int((e["x"] - e["flat"] - 120) // cell), int((e["x"] + e["flat"] + 120) // cell) + 1):
            for r in range(int((e["z"] - e["flat"] - 120) // cell), int((e["z"] + e["flat"] + 120) // cell) + 1):
                for p, hw, k in where.get((q, r), ()):
                    gap = dist(p, (e["x"], e["z"])) - e["flat"]
                    if gap <= 0:
                        edge(e["node"], k, 0.0)
                    elif gap < 120:
                        edge(e["node"], k, max(gap - 0.0, 1.0) * (1.0 if gap < 16 else 2.0))
    for i, a in enumerate(entries):
        for b in entries[:i]:
            gap = dist((a["x"], a["z"]), (b["x"], b["z"])) - a["flat"] - b["flat"]
            if gap < 200:
                edge(a["node"], b["node"], max(gap, 1.0) * 2.4)

    def envelope(sign):
        val = [sign * w for w in want]
        heap = [(v, i) for i, v in enumerate(val)]
        heapq.heapify(heap)
        while heap:
            v, u = heapq.heappop(heap)
            if v > val[u]:
                continue
            for w, length in adj[u]:
                nv = v + ROAD_GRADE * length
                if nv < val[w] - 1e-9:
                    val[w] = nv
                    heapq.heappush(heap, (nv, w))
        return [sign * v for v in val]
    y = [(a + b) / 2 for a, b in zip(envelope(1), envelope(-1))]
    for rd in roads:
        rd["y"] = [y[k] for k in rd["node"]]
        for i, j in rd["spans"]:
            ia, ib = max(i - 1, 0), min(j + 1, len(rd["y"]) - 1)
            for k in range(ia, ib + 1):
                rd["y"][k] = rd["y"][ia] + (rd["y"][ib] - rd["y"][ia]) * (k - ia) / max(1, ib - ia)
    for e in entries:
        e["y"] = y[e["node"]]
    cut = sorted(abs(y[k] - want[k]) for rd in roads for k in rd["node"])
    log("road height against the smoothed ground: median %.1f, p95 %.1f, max %.1f studs" % (cut[len(cut) // 2], cut[int(len(cut) * 0.95)], cut[-1]))
    worst = sorted(entries, key=lambda e: -abs(e["y"] - e["want"]))[:4]
    log("pads moved most by the road grade: " + ", ".join("%s %+.0f" % (e["id"], e["y"] - e["want"]) for e in worst))


def grade(t, roads, entries, pad):
    """Stamps pads and roads into the ground. pad marks the flat pixels of every site; roads never change them."""
    road = bytearray(N * N)
    for e in entries:
        if not e.get("water"):
            t.clamp_around(e["x"], e["z"], e["flat"], e["y"])
    reach = 150.0
    near, core = {}, {}
    for rd in roads:
        hw = ROAD_HW[rd["kind"]]
        flat = max(hw + 2, 12.0)
        code = ROAD_CODE[rd["kind"]]
        spans = set(k for i, j in rd["spans"] for k in range(i, j + 1))
        for i, (p, y) in enumerate(zip(rd["pts"], rd["y"])):
            if i in spans:
                continue
            for r, c, d in t.disc(p[0], p[1], reach if i % 2 == 0 else flat + 14):
                k = r * N + c
                if d < flat + 14:
                    a = core.get(k)
                    if a is None:
                        a = core[k] = [0.0, 0.0, 1e9]
                    w = 1.0 / (d * d + 25.0) ** 2
                    a[0] += w
                    a[1] += w * y
                    a[2] = min(a[2], d - flat)
                    if d <= hw:
                        road[k] = max(road[k], code)
                e = d - flat
                if e > 0 and e < near.get(k, (1e9,))[0]:
                    near[k] = (e, y)
    deep = 0.0
    for k, (e, y) in near.items():
        r, c = divmod(k, N)
        if pad[k] or t.wet_px(r, c) or (k in core and core[k][2] <= 0):
            continue
        lim = 0.6 * e + e * e / 150.0
        t.H[r][c] = min(y + lim, max(y - lim, t.H[r][c]))
    for k, (w, wy, e) in core.items():
        r, c = divmod(k, N)
        if e <= 0 and not pad[k] and not t.wet_px(r, c):
            deep = max(deep, abs(t.H[r][c] - wy / w))
            t.H[r][c] = wy / w
    for e in entries:
        if not e.get("water"):
            t.flatten(e["x"], e["z"], e["flat"], e["y"])
    for k in range(N * N):
        if road[k] and t.wet_px(k // N, k % N):
            road[k] = 0
    log("deepest single cut or fill on a road pixel: %.0f studs" % deep)
    return road


# ----------------------------------------------------------------------------- start to exit: adventures on the way


def pad_entries(m, t, oext):
    """Every site, start and exit as a pad; the troll bridge has none."""
    entries = []
    troll = None
    for s in m["sites"]:
        if s["type"] == "troll_bridge":
            troll = s
            continue
        s["okind"] = {"landmark": "castle"}.get(s["kind"], s["kind"])
        e = dict(id=s["id"], x=s["x"], z=s["z"], R=s["r"], flat=s["r"] + PAD_EDGE, grp=s["okind"], road=s["type"] != "orcCampSmall", site=s)
        if s["type"] == "water_city":
            e.update(water=True, want=8.0, flat=s["r"])
        else:
            ys = [t.H[r][c] for r, c, _ in t.disc(s["x"], s["z"], s["r"]) if not t.wet_px(r, c)]
            e["want"] = 6.0 if s["type"] == "harbour" else max(8.0, sum(ys) / len(ys))
        entries.append(e)
    for grp, lst in (("start", m["starts"]), ("extraction", m["exits"])):
        for i, s in enumerate(lst, 1):
            s["oid"] = s["id"] if grp == "start" else (oext[s["tag"]]["id"] if s["tag"] in oext else "ext_neu_%02d" % i)
            entries.append(dict(id=s["oid"], x=s["x"], z=s["z"], R=0.0, flat=SPOT_R, grp=grp, road=True, want=max(8.0, t.at(s["x"], s["z"]))))
    return entries, troll


def provisional_pads(t, entries):
    """Pads for the route search only; the caller restores the heights."""
    for e in entries:
        if not e.get("water"):
            t.clamp_around(e["x"], e["z"], e["flat"], e["want"])
            t.flatten(e["x"], e["z"], e["flat"], e["want"])


def span_pixels(t, roads):
    spans = set()
    for rd in roads:
        for a, b in rd["spans"]:
            for p in CW.dense(rd["pts"][max(0, a - 1):b + 2], 4.0):
                for r, c, _ in t.disc(p[0], p[1], 9.0):
                    spans.add(r * N + c)
    return spans


def settle_exits(m, t, oext):
    """EXITS replace the provisional exits; the six old ones keep their tag and name on the nearest new place."""
    free = list(EXITS)
    old = [e for e in m["exits"] if not e.get("new")]
    out = []
    for e in old:
        p = min(free, key=lambda q: dist(q, (oext[e["tag"]]["x"] * SCALE, oext[e["tag"]]["z"] * SCALE)))
        free.remove(p)
        out.append(dict(tag=e["tag"], name=e["name"], x=p[0], z=p[1], new=False))
    out += [dict(tag="E%d" % k, name="neu", x=p[0], z=p[1], new=True) for k, p in enumerate(free, len(out) + 1)]
    m["exits"] = out


def plan_network(m, t, oext, skip):
    """Network without the groups in skip on graded ground: (heights, roads, router, bridge pixels). The terrain is restored."""
    base = [array.array("f", row) for row in t.H]
    entries, _ = pad_entries(m, t, oext)
    entries = [e for e in entries if e["grp"] not in skip or "site" in e]
    provisional_pads(t, entries)
    net, roads = route_all(t, m, entries, skip)
    t.H = [array.array("f", row) for row in base]
    solve_heights(t, roads, entries)
    pad = bytearray(N * N)
    for e in entries:
        if not e.get("water"):
            for r, c, _ in t.disc(e["x"], e["z"], e["flat"]):
                pad[r * N + c] = 1
    grade(t, roads, entries, pad)
    H, t.H = t.H, base
    return H, roads, net, span_pixels(t, roads)


def px_of(p):
    return int(round((p[1] + EXT) / STEP)) * N + int(round((p[0] + EXT) / STEP))


class Walk:
    """Shortest dry paths on the flood-fill grid: same steps as components(), plus diagonals between two free neighbours."""
    OFF = [(-1, 0, 1.0), (1, 0, 1.0), (0, -1, 1.0), (0, 1, 1.0)] + [(a, b, math.sqrt(2)) for a in (-1, 1) for b in (-1, 1)]

    def __init__(s, H, lava, spans):
        s.H, s.lava, s.spans = H, lava, spans

    def dry(s, k):
        return s.H[k // N][k % N] >= 0.3 and not s.lava[k]

    def step(s, u, v):
        if v in s.spans or u in s.spans:
            return v in s.spans or s.dry(v)
        return s.dry(v) and abs(s.H[v // N][v % N] - s.H[u // N][u % N]) <= STEP

    def field(s, p, goals, limit):
        """Predecessors of the shortest paths from p, until every goal pixel is reached or the way is longer than limit."""
        u = px_of(p)
        cost, prev, heap, done, open_ = {u: 0.0}, {u: -1}, [(0.0, u)], set(), set(goals)
        while heap and open_:
            d, u = heapq.heappop(heap)
            if u in done:
                continue
            done.add(u)
            open_.discard(u)
            if d > limit:
                break
            r, c = divmod(u, N)
            for dr, dc, L in s.OFF:
                rr, cc = r + dr, c + dc
                v = rr * N + cc
                if not (0 <= rr < N and 0 <= cc < N) or v in done or d + L * STEP >= cost.get(v, 1e18) or not s.step(u, v):
                    continue
                if dr and dc and not (s.step(u, r * N + cc) and s.step(u, rr * N + c)):
                    continue
                cost[v], prev[v] = d + L * STEP, u
                heapq.heappush(heap, (d + L * STEP, v))
        return {k: v for k, v in prev.items() if k in done}

    def sees(s, a, b):
        r0, c0 = divmod(a, N)
        r1, c1 = divmod(b, N)
        n = max(abs(r1 - r0), abs(c1 - c0))
        u = a
        for k in range(1, n + 1):
            v = round(r0 + (r1 - r0) * k / n) * N + round(c0 + (c1 - c0) * k / n)
            if not s.step(u, v):
                return False
            u = v
        return True

    def path(s, prev, p):
        """Grid path to p, pulled straight wherever the straight line can be walked; None = not reached."""
        v = px_of(p)
        if v not in prev:
            return None
        way = []
        while v != -1:
            way.append(v)
            v = prev[v]
        way.reverse()
        out, i = [way[0]], 0
        while i < len(way) - 1:
            n = len(way) - 1 - i
            while n > 1 and not s.sees(way[i], way[i + n]):
                n = n * 3 // 4 if n > 4 else n - 1
            i += max(1, n)
            out.append(way[i])
        return [(-EXT + (q % N) * STEP, -EXT + (q // N) * STEP) for q in out]


POOL = {}


def pool_init(H, lava, spans, extra=None):
    POOL.update(walk=Walk(H, lava, spans), extra=extra)


def dry_paths(job):
    p, goals = job
    prev = POOL["walk"].field(p, [px_of(q) for q in goals], 20000.0)
    return [POOL["walk"].path(prev, q) for q in goals]


def workers():
    return max(1, min(12, (os.cpu_count() or 2) - 2))


def road_paths(roads, start, exits):
    """{exit number: polyline} along the network; junctions are common end points of the pieces."""
    def key(p):
        return (round(p[0], 1), round(p[1], 1))
    adj = {}
    for rd in roads:
        a, b, L = key(rd["pts"][0]), key(rd["pts"][-1]), rd["ds"] * (len(rd["pts"]) - 1)
        adj.setdefault(a, []).append((b, L, rd["pts"]))
        adj.setdefault(b, []).append((a, L, rd["pts"][::-1]))
    src = key(start)
    cost, prev, heap = {src: 0.0}, {}, [(0.0, src)]
    while heap:
        d, u = heapq.heappop(heap)
        if d > cost[u]:
            continue
        for v, L, pts in adj.get(u, ()):
            if d + L < cost.get(v, 1e18):
                cost[v], prev[v] = d + L, (u, pts)
                heapq.heappush(heap, (d + L, v))
    out = {}
    for i, e in enumerate(exits):
        v, parts = key(e), []
        if v in cost and v != src:
            while v != src:
                v, pts = prev[v]
                parts.append(pts)
            out[i] = [p for pts in reversed(parts) for p in pts]
    return out


def measure_routes(m, H, lava, spans, roads):
    """One record per start and exit that counts for it, for the exits of m and those the runtime would add to them."""
    exits = [(e["tag"], (e["x"], e["z"])) for e in m["exits"]]
    given = dict(m, exits=[dict(e, new=False) for e in m["exits"]])  # in the place all exits of world.json are authored markers
    exits += [("R%d" % k, p) for k, (p, _) in enumerate(CW.sim_extraction(given), 1)]
    sites = [s for s in m["sites"] if CW.route_site(s)]
    big = {s["id"] for s in sites if CW.route_big(s)}
    recs, jobs = [], []
    for st in m["starts"]:
        p = (st["x"], st["z"])
        ways = road_paths(roads, p, [q for _, q in exits])
        road = {i: CW.passed(w[::4] + [w[-1]], sites) for i, w in ways.items()}
        keys = {i: (dist(p, q), road[i][0] if i in road else 1e9) for i, (_, q) in enumerate(exits)}
        chosen = sorted(CW.two_nearest(keys), key=lambda i: keys[i])
        jobs.append((p, [exits[i][1] for i in chosen]))
        for i in chosen:
            recs.append(dict(start=st["id"], p=p, exit=exits[i][0], q=exits[i][1], line=keys[i][0], road=road.get(i), road_pts=ways.get(i),
                             own=CW.near_camps(sites, p)))
    with multiprocessing.Pool(workers(), pool_init, (H, lava, spans)) as pool:
        dry = [w for lst in pool.map(dry_paths, jobs, chunksize=1) for w in lst]
    for r, w in zip(recs, dry):
        r["dry_pts"], r["dry"] = w, CW.passed(w, sites) if w else None
        r["gaps"] = CW.route_gaps(r["road"], r["dry"], big, r["own"])
    return recs


def adventure_camps(m, t, oext):
    """Small camps where a path between a start and one of its exits passes too few sites. They stay off the roads, farther
    from a start than its own two camps, and keep the distances of RealmPlan."""
    total = 0
    for turn in range(4):
        H, roads, _, spans = plan_network(m, t, oext, ("camp", "surprise"))
        recs = measure_routes(m, H, t.lava, spans, roads)
        big = {s["id"] for s in m["sites"] if CW.route_big(s)}

        def lacking(r, road, dry):
            """Number of missing small sites of one record."""
            g = CW.route_gaps(road, dry, big, r["own"])
            if g and g[0].startswith("no "):
                return 0
            return sum(x.startswith("road third") for x in g) + sum(max(0, CW.ROUTE_SITES - len(set(q[1]) - r["own"])) for q in (road, dry))
        need = sum(lacking(r, r["road"], r["dry"]) for r in recs)
        log("camps on the way, turn %d: %d sites missing, %d camps added so far" % (turn + 1, need, total))
        if not need:
            break
        idx = CW.RoadIdx(roads)
        spots = {}
        for r in recs:
            for pts in (r["road_pts"], r["dry_pts"]):
                for x, z in CW.dense(pts[::12] + [pts[-1]] if pts is r["road_pts"] else pts, 80.0) if pts else ():
                    for i in range(-5, 6):
                        for j in range(-5, 6):
                            q = (round(x / 50) * 50.0 + i * 50, round(z / 50) * 50.0 + j * 50)
                            spots[q] = None
        # an added camp must never become one of the two nearest camps of a start
        near = [(o, max(SAFE_RADIUS + 80, 20 + sorted(dist((o["x"], o["z"]), (s["x"], s["z"])) for s in m["sites"] if s["kind"] == "camp")[1]))
                for o in m["starts"]]
        good = []
        for q in sorted(spots):
            if max(abs(q[0]), abs(q[1])) > EXT - 200 or any(dist(q, (o["x"], o["z"])) < d for o, d in near):
                continue
            if any(dist(q, (o["x"], o["z"])) < 60 + EXTRACT_CLEARANCE + 20 for o in m["exits"]):
                continue
            if any(dist(q, (o["x"], o["z"])) < o["r"] + 60 + (80 if o["kind"] != "camp" else 120) for o in m["sites"]):
                continue
            if idx.near(q, 140.0) or CW.keepouts(m, dict(x=q[0], z=q[1], r=60.0)):
                continue
            if any(CW.poly_dist(q, rv["pts"]) < 125 + rv["width"] / 2 for rv in m["rivers"] + m["lava"]):
                continue
            ys = [t.at(q[0] + a * math.cos(k * math.pi / 4), q[1] + a * math.sin(k * math.pi / 4)) for a in (0, 35, 70) for k in range(8)]
            if min(ys) > 3 and max(ys) - min(ys) < 80:
                good.append((q, max(ys) - min(ys)))
        def reach(rad):
            return {q: [tuple(CW.passed(pts, [dict(id="?", x=q[0], z=q[1], r=rad)])[1].get("?") if pts else None
                              for pts in (r["road_pts"] and r["road_pts"][::8] + [r["road_pts"][-1]], r["dry_pts"])) for r in recs] for q, _ in good}
        # first with 20 studs less than the real radius, so that a small shift of the final path does not lose the camp
        hits, tight = reach(40.0), True
        added = 0
        while need:
            best = None
            for q, slope in good:
                if any(dist(q, (o["x"], o["z"])) < 240 for o in m["sites"] if o.get("way")):
                    continue
                gain = 0
                for r, (a, b) in zip(recs, hits[q]):
                    if a is None and b is None or r["road"] is None or r["dry"] is None:
                        continue
                    road = (r["road"][0], dict(r["road"][1], **({"?": a} if a is not None else {})))
                    dry = (r["dry"][0], dict(r["dry"][1], **({"?": b} if b is not None else {})))
                    gain += lacking(r, r["road"], r["dry"]) - lacking(r, road, dry)
                if gain > 0 and (best is None or (-gain, slope) < best[0]):
                    best = ((-gain, slope), q)
            if best is None and tight:
                hits, tight = reach(60.0), False
                continue
            if best is None:
                break
            q = best[1]
            total += 1
            added += 1
            cid = "camp_weg_%02d" % total
            m["sites"].append(dict(id=cid, name="Wegelager %d" % total, x=q[0], z=q[1], kind="camp", type="guarded_camp", race="bandit", r=60.0,
                                   est=False, new=False, gate=None, way=True))
            for r, (a, b) in zip(recs, hits[q]):
                if a is not None:
                    r["road"][1][cid] = a
                if b is not None:
                    r["dry"][1][cid] = b
            need = sum(lacking(r, r["road"], r["dry"]) for r in recs)
        if not added:
            break
    log("camps added on the way from start to exit: %d" % total)


def spot_rows(i):
    """Search table of one start: {spot number: (line, road, missing small sites or None)}."""
    m, spots, spur, prev, adj, xz, gate = POOL["extra"]
    walk = POOL["walk"]
    st = m["starts"][i]
    p = (st["x"], st["z"])
    sites = [s for s in m["sites"] if CW.route_site(s)]
    big = {s["id"] for s in sites if CW.route_big(s)}
    own = CW.near_camps(sites, p)
    src = gate[st["id"]]
    cost, back, heap = {src: 0.0}, {src: None}, [(0.0, str(src), src)]
    while heap:
        d, _, u = heapq.heappop(heap)
        if d > cost[u]:
            continue
        for v, L in adj[u]:
            if d + L < cost.get(v, 1e18):
                cost[v], back[v] = d + L, u
                heapq.heappush(heap, (d + L, str(v), v))
    field = walk.field(p, [px_of(q) for q in spots if dist(p, q) <= 4300], 6500.0)
    rows = {}
    for k, q in enumerate(spots):
        if spur[k] is None:
            continue
        tail, n = [q], spur[k]
        while n != -1:
            tail.append(xz[n])
            last, n = n, prev[n]
        L = cost[last] + sum(dist(a, b) for a, b in zip(tail, tail[1:]))
        miss = None
        if dist(p, q) <= 4300 and L >= CW.ROUTE_MIN + 100:
            way, n = [], last
            while n is not None:
                way.append(xz[n] if n in xz else n)
                n = back[n]
            road = CW.passed(way[::-1] + tail[::-1][1:], sites)
            pts = walk.path(field, q) if big & set(road[1]) else None
            if pts:
                g = CW.route_gaps(road, CW.passed(pts, sites), big, own)
                if "road big" not in g:
                    miss = len(g) + (CW.ROUTE_WEAK if "dry big" in g else 0)
        rows[k] = (dist(p, q), L, miss)
    return rows


def search_job(job):
    return CW.place_exits(*job)


def search_exits(m, t, oext, seeds=36, step=50.0):
    """Prints a new EXITS list. Slow (about eleven minutes); needed only after a change of sites, starts or terrain."""
    H, roads, net, spans = plan_network(m, t, oext, ("extraction", "camp", "surprise"))
    spots = []
    n = int((2 * EXT - 400) // step)
    for i in range(n + 1):
        for j in range(n + 1):
            p = (-EXT + 200 + i * step, -EXT + 200 + j * step)
            if min(dist(p, (s["x"], s["z"])) for s in m["starts"]) < START_EXIT_MIN or any(
                    dist(p, (s["x"], s["z"])) < s["r"] + CW.START_CLEAR for s in m["sites"]):
                continue
            if any(CW.in_ell(p, lk, 60) for lk in m["lakes"]) or CW.keepouts(m, dict(x=p[0], z=p[1], r=40.0)) or any(
                    t.wet_px(r, c) for r, c, _ in t.disc(p[0], p[1], 48.0)):
                continue
            spots.append(p)
    # cheapest side road from the network to every node of the route grid
    hw = ROAD_HW["side"]
    cost, prev, heap = {k: 0.0 for k in net.net}, {k: -1 for k in net.net}, [(0.0, k) for k in net.net]
    heapq.heapify(heap)
    while heap:
        d, u = heapq.heappop(heap)
        if d > cost[u]:
            continue
        a = net.xz(u)
        for dx, dy, L in net.off:
            vx, vy = u % GN + dx, u // GN + dy
            v = vy * GN + vx
            if not (1 <= vx < GN - 1 and 1 <= vy < GN - 1):
                continue
            g = abs(net.h[v] - net.h[u]) / L
            nd = d + L * (1 + 14 * g * g + 150 * max(0.0, g - 0.2) ** 2) * (net.mult[u] + net.mult[v]) * 0.5 + (net.pen[u] + net.pen[v]) * 0.5 * L / GS
            if g > 0.9 or nd >= cost.get(v, 1e18):
                continue
            if any(CW.seg_dist((e["x"], e["z"]), a, net.xz(v)) < e["R"] + hw + ROUTE_MARGIN for e in net.block.get(u, []) + net.block.get(v, [])):
                continue
            cost[v], prev[v] = nd, u
            heapq.heappush(heap, (nd, v))
    spur = []
    for p in spots:
        near = [k for k in net.nodes(p[0], p[1], 0, 130) if net.pen[k] == 0 and k in cost]
        spur.append(min(near, key=lambda k: cost[k]) if near else None)
    adj = {}
    for pc in net.pieces:
        ks = [v[2] if v[2] >= 0 else (v[0], v[1]) for v in pc["raw"]]
        for a, b, p, q in zip(ks, ks[1:], pc["raw"], pc["raw"][1:]):
            adj.setdefault(a, []).append((b, dist(p, q)))
            adj.setdefault(b, []).append((a, dist(p, q)))
    small = dict(starts=[dict(id=s["id"], x=s["x"], z=s["z"]) for s in m["starts"]],
                 sites=[dict(id=s["id"], x=s["x"], z=s["z"], r=s["r"], kind=s["kind"]) for s in m["sites"]])
    extra = (small, spots, spur, prev, adj, {k: net.xz(k) for k in cost}, net.gate)
    log("search: %d exit places" % len(spots))
    with multiprocessing.Pool(workers(), pool_init, (H, t.lava, spans, extra)) as pool:
        table = pool.map(spot_rows, range(len(m["starts"])), chunksize=1)
    log("search: usable places per start: %s" % [sum(v[2] is not None and v[0] <= CW.AUTH_MAX for v in row.values()) for row in table])
    # a spot whose neighbours fail is fragile: the final ground and the added camps shift the paths a little
    number = {p: k for k, p in enumerate(spots)}
    for i, row in enumerate(table):
        good = {k for k, v in row.items() if v[2] is not None and v[2] < CW.ROUTE_WEAK}
        for k in good:
            x, z = spots[k]
            firm = sum(number.get((x + a * step, z + b * step)) in good for a in (-1, 0, 1) for b in (-1, 0, 1))
            if firm < 7:
                row[k] = (row[k][0], row[k][1], row[k][2] + 7 - firm)
    with multiprocessing.Pool(workers()) as pool:
        value, best = min(pool.map(search_job, [(spots, table, k) for k in range(seeds)], chunksize=1))
    log("search: cost %.1f" % value)
    print("EXITS = [%s]" % ", ".join("(%.1f, %.1f)" % spots[k] for k in best))


# ----------------------------------------------------------------------------- colours


def colours(t, m, road, ground):
    log("colormap")
    vol = m["volcano"]
    zbc = [interp(O_ZB, -8000 + c * OLD_SIDE / (N - 1)) for c in range(N)]
    rows = []
    for r in range(N):
        z = r * STEP - EXT
        oz = z / SCALE
        xfz, xez = interp(O_XF, oz), interp(O_XE, oz)
        hr, hu, hd = t.H[r], t.H[max(0, r - 1)], t.H[min(N - 1, r + 1)]
        row = bytearray(N)
        for c in range(N):
            x = c * STEP - EXT
            ox, h, k = x / SCALE, hr[c], r * N + c
            hv = ((r * 73856093) ^ (c * 19349663)) & 255
            jit = (hv / 255.0 - 0.5) * 0.08
            f, pp = t.F[r][c] + jit, t.P[r][c] + jit
            oh = h / SCALE  # the height thresholds belong to the old relief
            s = math.hypot(hr[min(N - 1, c + 1)] - hr[max(0, c - 1)], hd[c] - hu[c]) / (2 * STEP)
            g = ground[k]
            if t.lava[k]:
                a = "CrackedLava"
            elif h < 0.3:  # bed colours of the import: lake = Sand, river = Mud (water itself is not a colour)
                a = "Sand" if any(((x - lk["x"]) / (lk["rx"] * 1.25)) ** 2 + ((z - lk["z"]) / (lk["rz"] * 1.25)) ** 2 <= 1 for lk in m["lakes"]) else "Mud"
            elif road[k]:
                a = "Sand" if road[k] == 3 else "Ground"
            elif g:
                a = {1: "Ground", 2: "Rock", 3: "Basalt" if hv < 150 else "Mud", 4: "Ground", 5: "LeafyGrass"}[g]
            elif h < 3.0:
                a = "Sand"
            elif oz < zbc[c]:
                if oh > 640 + (pp - 0.5) * 200 and s < 1.2:
                    a = "Snow"
                elif oh > 150 + pp * 150 or s > 0.55:
                    a = "Slate" if pp > 0.68 and oh < 520 else "Rock"
                else:
                    a = "Grass" if f > 0.5 else "Ground"
            elif ox > xfz + 150 + (pp - 0.5) * 200:
                if dist((x, z), (vol["x"], vol["z"])) < vol["r"] * 1.05:
                    a = "Rock" if s > 0.7 else ("Sandstone" if pp > 0.72 else "Basalt")
                elif ox > 2800 + (pp - 0.5) * 300 and oz > 3500 + (pp - 0.5) * 300:
                    a = "Mud" if f < 0.58 else ("Grass" if pp > 0.5 else "LeafyGrass")
                else:
                    a = "Rock" if s > 0.6 else ("Basalt" if pp > 0.5 else ("Sandstone" if f > 0.66 else "Ground"))
            elif abs(ox - xfz) < 350 + (pp - 0.5) * 300:
                a = "Basalt" if hv < 100 else ("Mud" if hv < 190 else "Ground")
            elif ox < xez + jit * 400:
                a = "Rock" if s > 0.7 else ("LeafyGrass" if f > 0.40 else "Grass")
            elif s > 0.75:
                a = "Rock"
            elif f > 0.62 or any((ox - q[0]) ** 2 + (oz - q[1]) ** 2 < (q[2] * (0.8 + pp * 0.4)) ** 2 for q in O_FORESTS):
                a = "LeafyGrass"
            else:
                a = "Ground" if pp > 0.8 else "Grass"
            row[c] = MID[a]
        rows.append(row)
    return rows


# ----------------------------------------------------------------------------- files


def write_png(path, w, h, rows, color_type, bits):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    with open(path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, bits, color_type, 0, 0, 0))
                 + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def read_own_png(path):
    """Pixel rows of a PNG written by write_png (filter 0 only)."""
    with open(path, "rb") as fh:
        d = fh.read()
    w, h, bits, ct = struct.unpack(">IIBB", d[16:26])
    n = struct.unpack(">I", d[33:37])[0]
    raw = zlib.decompress(d[41:41 + n])
    stride = w * (3 if ct == 2 else 1) * bits // 8 + 1
    assert len(raw) == h * stride and all(raw[k * stride] == 0 for k in range(h))
    return w, h, bits, ct, [raw[k * stride + 1:(k + 1) * stride] for k in range(h)]


def write_world(path, world):
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("{\n")
        for i, (key, val) in enumerate(world.items()):
            if isinstance(val, list) and val and isinstance(val[0], dict):
                fh.write(' "%s": [\n' % key + ",\n".join("  " + json.dumps(v, separators=(",", ":"), ensure_ascii=False) for v in val) + "\n ]")
            else:
                fh.write(' "%s": ' % key + json.dumps(val, ensure_ascii=False))
            fh.write(",\n" if i < len(world) - 1 else "\n")
        fh.write("}\n")


def write_nav(path, t, mats, roads, pois):
    size, cell = 256, SIDE / 256
    abc = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
    rc = {(int((z + EXT) / cell), int((x + EXT) / cell)) for rd in roads if rd["kind"] != "path" for x, z in rd["pts"]}
    cls, ys = [], []
    for j in range(size):
        z = -EXT + (j + 0.5) * cell
        a, b = "", []
        for i in range(size):
            x = -EXT + (i + 0.5) * cell
            r, c = int(round((z + EXT) / STEP)), int(round((x + EXT) / STEP))
            q = "w" if t.H[r][c] < 0.3 and not t.lava[r * N + c] else CLASS_OF[MATS[mats[r][c]]]
            a += "d" if (j, i) in rc and q not in "wl" else q
            b.append(t.at(x, z))
        cls.append(a)
        ys.append(b)
    lo, hi = min(map(min, ys)), max(map(max, ys))
    hs = ["".join(abc[int((y - lo) / (hi - lo) * 63 + 0.5)] for y in b) for b in ys]
    e = int(EXT)
    out = ["--!strict", "--[[", "\tEldoria compact four-realms navigation entry (output of tools/design/compact_generator.py, not yet in the game).",
           "\tReplaces the table NavRealmData.realms.four. Grid 256 x 256 over -%d..%d, row 1 = north (minZ)." % (e, e),
           "\tOnly public landmarks are listed (castles, cities, villages, burnt villages).",
           "\tHeight index 0 = %.1f studs, 63 = %.1f studs. Roads of kind main/side are drawn as class d." % (lo, hi), "]]", "", "return {",
           '\tid = "four",', '\ttitle = "Die vier Reiche",', "\textents = { minX = -%d, maxX = %d, minZ = -%d, maxZ = %d }," % (e, e, e, e),
           "\tgridWidth = 256,", "\tgridHeight = 256,", "\tclasses = {"]
    out += ['\t\t"%s",' % r for r in cls] + ["\t},", "\theights = {"] + ['\t\t"%s",' % r for r in hs] + ["\t},", "\tpois = {"]
    for p in pois:
        if p["kind"] in ("castle", "village", "burnt"):
            out.append('\t\t{ id = "%s", name = "%s", x = %.0f, z = %.0f, discovery = "known", radius = %d, landmark = true },' % (
                p["id"], p["name"], p["x"], p["z"], p["radius"]))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out + ["\t},", "}", ""]))
    return cls, hs


def relief(path, t, mats, roads, sites, starts, exits):
    img = []
    for r in range(N):
        row = bytearray(N * 3)
        a, b, h = t.H[max(0, r - 2)], t.H[min(N - 1, r + 2)], t.H[r]
        for c in range(N):
            dx = (h[min(N - 1, c + 2)] - h[max(0, c - 2)]) / 30.0
            dz = (b[c] - a[c]) / 30.0
            sh = 0.62 + 1.1 * (-dx * 0.6 - dz * 0.8) / math.sqrt(1 + dx * dx + dz * dz)
            sh = min(1.35, max(0.45, sh * (0.9 + min(0.35, max(0.0, h[c]) / 1500.0))))
            rgb = PAL[mats[r][c]]
            if h[c] < 0.3 and not t.lava[r * N + c]:
                rgb, sh = (50, 110, 160), 0.95
            row[c * 3:c * 3 + 3] = bytes(min(255, int(v * sh * 1.05 + 10)) for v in rgb)
        img.append(row)

    def ring(x, z, rad, col):
        for r, c, d in t.disc(x, z, rad + 8):
            if d > rad - 8:
                img[r][c * 3:c * 3 + 3] = bytes(col)
    for s in sites:
        ring(s["x"], s["z"], s["r"], (250, 210, 60))
    for s in starts:
        ring(s["x"], s["z"], 70, (60, 110, 255))
    for s in exits:
        ring(s["x"], s["z"], 70, (255, 40, 40))
    for rd in roads:
        spans = {k for i, j in rd["spans"] for k in range(i, j + 1)}
        for i, (x, z) in enumerate(rd["pts"]):
            r, c = int(round((z + EXT) / STEP)), int(round((x + EXT) / STEP))
            img[r][c * 3:c * 3 + 3] = bytes((255, 0, 200) if i in spans else (245, 225, 160))
    write_png(path, N, N, img, 2, 8)


# ----------------------------------------------------------------------------- generate


def generate(world_path, out, search=False):
    os.makedirs(out, exist_ok=True)
    if os.path.abspath(out).lower().startswith(os.path.dirname(os.path.abspath(world_path)).lower()):
        sys.exit("the output folder must not be the folder of the old data")
    old, m = geometry(world_path)
    bend_streams(m)
    opoi = {p["id"]: p for p in old["pois"]}
    oext = {e["tag"]: e for e in old["extractions"]}
    t = Terrain(m)
    camps_for_starts(m, t)
    settle_exits(m, t, oext)
    if search:
        return search_exits(m, t, oext)
    adventure_camps(m, t, oext)
    base = [array.array("f", row) for row in t.H]

    entries, troll = pad_entries(m, t, oext)
    provisional_pads(t, entries)
    log("route roads")
    net, roads = route_all(t, m, entries)
    t.H = [array.array("f", row) for row in base]
    log("solve heights of %d roads and %d pads" % (len(roads), len(entries)))
    solve_heights(t, roads, entries)
    pad, ground = bytearray(N * N), bytearray(N * N)
    CODE = {"castle": 2, "village": 1, "burnt": 3, "camp": 4, "surprise": 4, "reserve": 4, "start": 4, "extraction": 4}
    for e in entries:
        if e.get("water"):
            continue
        for r, c, d in t.disc(e["x"], e["z"], e["flat"]):
            pad[r * N + c] = 1
        typ = e["site"]["type"] if "site" in e else ""
        code = {"elf_city": 5, "tree_settlement": 5, "fortress2": 2}.get(typ, CODE[e["grp"]])
        for r, c, d in t.disc(e["x"], e["z"], e["R"] * (1.35 if e["grp"] == "burnt" else 1.0) or 30.0):
            ground[r * N + c] = ground[r * N + c] or code
    log("cut and fill")
    road = grade(t, roads, entries, pad)
    mats = colours(t, m, road, ground)

    # ---- bridges
    bridges = []
    for i, rd in enumerate(roads, 1):
        rd["id"] = "road_%03d" % i
        for a, b in rd["spans"]:
            ia, ib = max(a - 1, 0), min(b + 1, len(rd["pts"]) - 1)
            p, q = rd["pts"][ia], rd["pts"][ib]
            lava = any(t.lava[int(round((v[1] + EXT) / STEP)) * N + int(round((v[0] + EXT) / STEP))] for v in rd["pts"][a:b + 1])
            bridges.append(dict(road=rd["id"], kind="lava" if lava else "water", x=round((p[0] + q[0]) / 2, 1), z=round((p[1] + q[1]) / 2, 1),
                                length=round(dist(p, q), 1), deckY=round((rd["y"][ia] + rd["y"][ib]) / 2, 1),
                                **{"from": [round(v, 1) for v in p], "to": [round(v, 1) for v in q]}))
    free = [b for b in bridges if b["kind"] == "water" and b["length"] < 200 and all(
        dist((b["x"], b["z"]), (s["x"], s["z"])) >= 40 + s["r"] + 30 for s in m["sites"] if s is not troll)]
    if not free:
        sys.exit("FAIL no bridge for the troll bridge")
    tb = min(free, key=lambda b: dist((b["x"], b["z"]), (troll["x"], troll["z"])))
    log("troll bridge: %.0f studs from its place in the drawing" % dist((tb["x"], tb["z"]), (troll["x"], troll["z"])))
    troll["x"], troll["z"] = tb["x"], tb["z"]

    # ---- records
    starts = [(s["x"], s["z"]) for s in m["starts"]]
    pad_y = {e["id"]: e["y"] for e in entries}
    pois = []
    for s in m["sites"]:
        o = opoi.get(s["id"])
        tier = o["tier"] if o else 3
        if s["type"] == "guarded_camp":
            dd = min(dist((s["x"], s["z"]), q) for q in starts)
            tier = 1 if dd < 1800 * SCALE else (3 if dd > 3200 * SCALE else 2)
        if s is troll:
            yaw = math.atan2(tb["to"][0] - tb["from"][0], tb["to"][1] - tb["from"][1])
            y = tb["deckY"]
        elif s["id"] in net.gate:
            g = net.gate[s["id"]]
            yaw, y = math.atan2(g[0] - s["x"], g[1] - s["z"]), pad_y[s["id"]]
        else:
            yaw, y = math.radians(o["yawDeg"]), pad_y[s["id"]]
        pois.append(dict(id=s["id"], name=s["name"], x=round(s["x"], 1), z=round(s["z"], 1), kind=s.get("okind", s["kind"]), race=s["race"],
                         tier=tier, radius=int(round(s["r"])), yawDeg=round(math.degrees(yaw) % 360, 1), type=s["type"],
                         gate=[round(s["x"] + s["r"] * math.sin(yaw), 1), round(s["z"] + s["r"] * math.cos(yaw), 1)], padY=round(y, 1)))
    exits = []
    for s in m["exits"]:
        o = oext.get(s["tag"])
        exits.append(dict(tag=s["tag"], id=s["oid"], name=o["name"] if o else "Neuer Ausgang " + s["tag"][1:], x=round(s["x"], 1), z=round(s["z"], 1),
                          radius=40, kind=o["kind"] if o else "neu (Entwurf)"))
    world = {
        "realm": "four", "extents": [-int(EXT), int(EXT)],
        "spawns": [dict(id=s["id"], name=s["name"], x=round(s["x"], 1), z=round(s["z"], 1), radius=40, region=s["region"]) for s in m["starts"]],
        "extractions": exits, "pois": pois,
        "loot_zones": [dict(id="loot_" + p["id"], poi=p["id"], x=p["x"], z=p["z"], radius=p["radius"], tier=p["tier"])
                       for p in pois if p["type"] != "troll_bridge" and p["kind"] != "reserve"],
        "roads": [dict(id=rd["id"], name="%s %s" % (ROAD_NAME[rd["kind"]], rd["id"][-3:]), kind=rd["kind"], width=ROAD_HW[rd["kind"]] * 2,
                       length=round(rd["ds"] * (len(rd["pts"]) - 1), 1), points=[[round(p[0], 1), round(p[1], 1)] for p in rd["pts"]],
                       heights=[round(y, 1) for y in rd["y"]],
                       bridges=[{k: b[k] for k in ("x", "z", "kind", "length", "deckY")} for b in bridges if b["road"] == rd["id"]]) for rd in roads],
        "rivers": [dict(id=r["id"], name=r["name"], width=r["width"], points=[[round(x, 1), round(z, 1)] for x, z in resample(r["pts"], 50.0)[0]]) for r in m["rivers"]],
        "regions": [dict(r) for r in old["regions"]],
        "lava": [dict(id=v["id"], name=v["name"], kind="stream", width=v["width"], points=[[round(x, 1), round(z, 1)] for x, z in resample(v["pts"], 50.0)[0]]) for v in m["lava"]],
        "lakes": [{k: (round(v, 1) if isinstance(v, float) else v) for k, v in lk.items()} for lk in m["lakes"]],
        "bridges": bridges,
    }
    vol = m["volcano"]
    for r in world["regions"]:
        for key in ("polygon", "polyline"):
            if key in r:
                r[key] = [[round(v * SCALE, 1) for v in q] for q in r[key]]
        for key in ("width", "x", "z", "radius", "craterRadius"):
            if key in r:
                r[key] = round(r[key] * SCALE, 1)
    world["lava"].append(dict(id="lava_krater", name="Aschenkrone-Krater", kind="crater", x=round(vol["x"], 1), z=round(vol["z"], 1), radius=150.0 * SCALE))

    # ---- files
    lo, hi = min(map(min, t.H)), max(map(max, t.H))
    y_max = math.ceil(hi / 50.0) * 50.0 + 50.0
    span = y_max - Y_MIN
    log("write files; heights %.1f .. %.1f, Y range %.0f .. %.0f" % (lo, hi, Y_MIN, y_max))
    k = 65535.0 / span
    hrows = [struct.pack(">%dH" % N, *[min(65535, max(0, int((h - Y_MIN) * k + 0.5))) for h in row]) for row in t.H]
    crows = [b"".join([PAL[v] for v in row]) for row in mats]
    tiles = []
    size = (TILE - 1) * STEP
    for ty in (0, 1):
        for tx in (0, 1):
            r0, c0, nm = ty * (TILE - 1), tx * (TILE - 1), "tile_%d%d" % (ty, tx)
            write_png(os.path.join(out, nm + "_heightmap.png"), TILE, TILE, [q[c0 * 2:(c0 + TILE) * 2] for q in hrows[r0:r0 + TILE]], 0, 16)
            write_png(os.path.join(out, nm + "_colormap_import.png"), TILE, TILE, [q[c0 * 3:(c0 + TILE) * 3] for q in crows[r0:r0 + TILE]], 2, 8)
            x0, z0 = -EXT + c0 * STEP, -EXT + r0 * STEP
            tiles.append({"name": nm, "heightmap": nm + "_heightmap.png", "colormap": nm + "_colormap_import.png",
                          "pixel_window": {"col0": c0, "row0": r0, "width": TILE, "height": TILE},
                          "studio_import": {"size_studs": [size, span, size], "center_studs": [x0 + size / 2, (Y_MIN + y_max) / 2, z0 + size / 2],
                                            "min_corner_xz": [x0, z0], "max_corner_xz": [x0 + size, z0 + size]},
                          "note": "row 0 = north (tile_0x), col 0 = west (tile_x0)"})
    sea = int(round((0 - Y_MIN) * k))
    info = {"mapping": "x=-6656+c*8, z=-6656+r*8 (row 0 north); y=%.0f+value/65535*%.0f; region size = (pixels-1)*8, corner aligned" % (Y_MIN, span),
            "sea_level_y": 0, "sea_level_value": sea, "y_min": Y_MIN, "y_max": y_max, "actual_min_y": round(lo, 1), "actual_max_y": round(hi, 1),
            "bed_rule": "The maps hold no water: lake beds are Sand, river beds Mud. Water has to be filled up to y = 0.", "tiles": tiles}
    with open(os.path.join(out, "import.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(info, fh, indent=1)
    write_world(os.path.join(out, "world.json"), world)
    cls, hs = write_nav(os.path.join(out, "nav", "four-realms-NavRealmData.luau"), t, mats, roads, pois)
    relief(os.path.join(out, "preview_relief.png"), t, mats, roads, m["sites"], m["starts"], m["exits"])
    self_check(out, t, m, world, roads, entries, troll, road, info, cls, hs)


# ----------------------------------------------------------------------------- self-check


def components(t, spans):
    """Labels of the ground that can be walked: dry, no lava, no step steeper than 45 degrees; spans = bridge pixels."""
    lab = array.array("i", [0]) * (N * N)
    n = 0
    for s in range(N * N):
        if lab[s] or (s not in spans and t.wet_px(s // N, s % N)):
            continue
        n += 1
        lab[s] = n
        stack = [s]
        while stack:
            u = stack.pop()
            r, c = divmod(u, N)
            for rr, cc in ((r - 1, c), (r + 1, c), (r, c - 1), (r, c + 1)):
                if 0 <= rr < N and 0 <= cc < N:
                    v = rr * N + cc
                    if lab[v]:
                        continue
                    if v in spans or u in spans:
                        ok = v in spans or not t.wet_px(rr, cc)
                    else:
                        ok = not t.wet_px(rr, cc) and abs(t.H[rr][cc] - t.H[r][c]) <= STEP
                    if ok:
                        lab[v] = n
                        stack.append(v)
    return lab


def self_check(out, t, m, world, roads, entries, troll, road, info, cls, hs):
    log("self-check")
    pois, starts, exits = world["pois"], world["spawns"], world["extractions"]

    def xz(p):
        return (p["x"], p["z"])
    ids = [p["id"] for p in pois + starts + exits]
    check("unique ids", len(ids) == len(set(ids)), len(ids))
    old_ids = {s["id"] for s in m["sites"]}
    kinds = {}
    for p in pois:
        kinds[p["kind"]] = kinds.get(p["kind"], 0) + 1
    check("every site of the drawing is in world.json", old_ids == {p["id"] for p in pois}, kinds)

    # pads
    over = [(a["id"], b["id"]) for i, a in enumerate(pois) for b in pois[:i] if dist(xz(a), xz(b)) < a["radius"] + b["radius"]
            and not (a["type"] in ("water_city", "harbour") and b["type"] in ("water_city", "harbour"))]
    check("no overlapping pads", not over, over[:5] or "%d sites" % len(pois))
    lake = [(a["id"], b["id"]) for i, a in enumerate(pois) for b in pois[:i] if {a["type"], b["type"]} == {"water_city", "harbour"}
            and dist(xz(a), xz(b)) < a["radius"] + b["radius"]]
    print("     water city and harbour circles that overlap (planned adjacency of the drawing): %s" % (lake or "none"))
    flat_bad, wet_bad = [], []
    for e in entries:
        if e.get("water"):
            continue
        cells = [(r, c) for r, c, _ in t.disc(e["x"], e["z"], max(e["R"], SPOT_R))]
        dry = [t.H[r][c] for r, c in cells if not t.wet_px(r, c)]
        if max(dry) - min(dry) > 0.05:
            flat_bad.append((e["id"], round(max(dry) - min(dry), 1)))
        if len(dry) < len(cells) and not ("site" in e and e["site"]["type"] == "harbour"):
            wet_bad.append((e["id"], len(cells) - len(dry)))
    check("pads are flat (dry part of the two harbours; water city and troll bridge have no pad)", not flat_bad, flat_bad[:6] or "%d pads" % (len(entries) - 1))
    check("no water or lava on a pad, start or exit", not wet_bad, wet_bad[:6])
    lim = EXT - 40
    bad = [p["id"] for p in pois if max(abs(p["x"]), abs(p["z"])) + p["radius"] > lim] + [
        p["id"] for p in starts + exits if max(abs(p["x"]), abs(p["z"])) + SPOT_R > lim]
    check("sites, starts and exits inside the map", not bad, bad)

    # roads
    worst, at, viol, steps, wet, crossing = 0.0, None, 0, [], 0, []
    for rd in roads:
        pts, n = rd["pts"], len(rd["pts"])
        skip = [False] * n
        for a, b in rd["spans"]:
            ia, ib = max(a - 1, 0), min(b + 1, n - 1)
            for i in range(a, ib + 1):
                skip[i] = True
            sl = abs(rd["y"][ib] - rd["y"][ia]) / max(1.0, dist(pts[ia], pts[ib]))
            viol += sl > MAX_SLOPE
            worst = max(worst, sl)
        h = [t.at(*p) for p in pts]
        for i in range(n):
            if not skip[i] and t.wet(*pts[i]):
                wet += 1
            if i and not skip[i]:
                sl = abs(h[i] - h[i - 1]) / dist(pts[i], pts[i - 1])
                steps.append(sl)
                viol += sl > MAX_SLOPE
                if sl > worst:
                    worst, at = sl, [round(v) for v in pts[i]]
        for p in pois:
            if p["id"] != troll["id"] and any(dist(q, xz(p)) < p["radius"] + ROAD_HW[rd["kind"]] for q in pts):
                g = p["gate"]
                if min(dist(pts[0], g), dist(pts[-1], g)) > 1.0:
                    crossing.append((rd["id"], p["id"]))
    steps.sort()

    def deg(v):
        return math.degrees(math.atan(v))
    check("road slope <= 25 deg on the final heightmap, bridges by deck line", viol == 0, "max %.1f deg at %s, p50 %.1f, p95 %.1f, p99 %.1f, %d steps over" % (
        deg(worst), at, deg(steps[len(steps) // 2]), deg(steps[int(len(steps) * 0.95)]), deg(steps[int(len(steps) * 0.99)]), viol))
    check("no road through a foreign site", not crossing, crossing[:6])
    lavab = [b["road"] for b in world["bridges"] if b["kind"] == "lava"]
    check("roads are dry except on bridges, none over lava", wet == 0 and not lavab, "%d wet samples, %d bridges, longest %.0f" % (
        wet, len(world["bridges"]), max(b["length"] for b in world["bridges"])))
    parent = {}

    def find(a):
        while parent.setdefault(a, a) != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    for rd in roads:
        a, b = [(round(q[0], 1), round(q[1], 1)) for q in (rd["pts"][0], rd["pts"][-1])]
        parent[find(a)] = find(b)
    need = [(p["id"], tuple(p["gate"])) for p in pois if p["type"] not in ("troll_bridge", "orcCampSmall")] + [(p["id"], xz(p)) for p in starts + exits]
    ends = list(parent)
    roots, loose = set(), []
    for pid, g in need:
        q = min(ends, key=lambda v: dist(v, g))
        if dist(q, g) > 0.5:
            loose.append(pid)
        else:
            roots.add(find(q))
    check("one road network reaches every site, start and exit", not loose and len(roots) == 1, loose[:6] or "%d places, %d roads, %.0f km" % (
        len(need), len(roads), sum(r["length"] for r in world["roads"]) / 1000))
    idx = CW.RoadIdx(m["roads"])
    pts = [p for rd in roads for p in rd["pts"][::4]]
    print("     share of the new road network within 150 studs of a road of the drawing: %.0f %%" % (100 * sum(idx.near(p, 150.0) for p in pts) / len(pts)))

    # starts and exits
    mn = min(dist(xz(a), xz(b)) for a in starts for b in exits)
    check("no exit within 1200 studs of a start", mn >= START_EXIT_MIN, "nearest %.0f" % mn)
    spans = span_pixels(t, roads)

    def px(p):
        return int(round((p["z"] + EXT) / STEP)) * N + int(round((p["x"] + EXT) / STEP))
    near = {s["id"]: min(exits, key=lambda e: dist(xz(s), xz(e))) for s in starts}
    lab = components(t, spans)
    miss = [s["id"] for s in starts if lab[px(s)] == 0 or lab[px(s)] != lab[px(near[s["id"]])]]
    check("nearest exit of every start reachable on a dry way (flood fill, <= 45 deg, bridges count as dry)", not miss, miss or ", ".join(
        "%s->%s %.0f" % (s["id"][-2:], near[s["id"]]["tag"], dist(xz(s), xz(near[s["id"]]))) for s in starts))
    lab = components(t, set())
    print("     the same without any bridge: %d of %d starts; needs a bridge: %s" % (
        sum(lab[px(s)] == lab[px(near[s["id"]])] for s in starts), len(starts), [s["id"] for s in starts if lab[px(s)] != lab[px(near[s["id"]])]]))
    bad = [(s["id"], p["id"]) for s in starts for p in pois if dist(xz(s), xz(p)) - p["radius"] < SAFE_RADIUS]
    check("start to site edge >= %d" % SAFE_RADIUS, not bad, bad[:5])
    mn = min(dist(xz(a), xz(b)) for i, a in enumerate(starts) for b in starts[:i])
    check("start spacing >= %d" % START_SPACING, mn >= START_SPACING, "%.0f" % mn)
    bad = [s["id"] for s in starts if sum(p["kind"] == "camp" and dist(xz(s), xz(p)) <= LOOT_RADIUS for p in pois) < 2]
    check("two camps within %d of every start" % LOOT_RADIUS, not bad, bad)
    mn = min(dist(xz(a), xz(b)) for i, a in enumerate(exits) for b in exits[:i])
    check("exit spacing >= %d" % EXTRACT_SPACING, mn >= EXTRACT_SPACING, "%.0f" % mn)
    bad = [(e["id"], p["id"]) for e in exits for p in pois if p["kind"] == "camp" and dist(xz(e), xz(p)) - p["radius"] < EXTRACT_CLEARANCE]
    check("exit to camp edge >= %d" % EXTRACT_CLEARANCE, not bad, bad[:5])

    # adventures between start and exit, measured on the final roads and the final ground
    bad = [s["id"] for s in starts if sum(CW.AUTH_MIN <= dist(xz(s), xz(e)) <= CW.AUTH_MAX for e in exits) < 2]
    check("two exits per start at %.0f-%.0f straight line" % (CW.AUTH_MIN, CW.AUTH_MAX), not bad, bad)
    final = dict(m, sites=[dict(id=p["id"], x=p["x"], z=p["z"], r=float(p["radius"]), kind=p["kind"], type=p["type"]) for p in pois],
                 starts=[dict(s) for s in starts], exits=[dict(tag=e["tag"], x=e["x"], z=e["z"]) for e in exits])
    ends = {(round(p[0], 1), round(p[1], 1)) for rd in roads for p in (rd["pts"][0], rd["pts"][-1])}
    for s in final["starts"] + final["exits"]:  # exact end point of its road
        s["x"], s["z"] = min(ends, key=lambda q: dist(q, (s["x"], s["z"])))
    recs = measure_routes(final, t.H, t.lava, spans, roads)
    print("     start->exit | line | road | sites on the road (position %) | dry path | sites on the dry path | missing")
    for r in recs:
        lists = [" ".join("%s@%d" % (i, round(100 * f)) for i, f in sorted(q[1].items(), key=lambda v: v[1])) if q else "-" for q in (r["road"], r["dry"])]
        print("     %s->%s | %.0f | %.0f | %s | %.0f | %s | %s" % (r["start"][-2:], r["exit"], r["line"], r["road"][0] if r["road"] else -1, lists[0],
              r["dry"][0] if r["dry"] else -1, lists[1], ", ".join(r["gaps"]) or "ok"))
    print("     exits the runtime would add to these: %d" % sum(r["exit"].startswith("R") for r in recs))
    broken = {}
    for r in recs:
        if r["gaps"]:
            broken.setdefault(r["start"], []).append("%s: %s" % (r["exit"], ", ".join(r["gaps"])))
    check("adventures between every start and its nearest exits (>=%d sites, a village/castle/fortress/landmark, every third, road >= %d)" % (
        CW.ROUTE_SITES, CW.ROUTE_MIN), not broken, broken or "%d pairs" % len(recs))

    # water
    bad = [(r["id"], [round(v) for v in p]) for r in m["rivers"] for p in r["pts"][3:-3:5] if t.at(*p) >= 0]
    check("river centre lines below y 0", not bad, bad[:5])

    # files, read back from disk
    ims = {}
    for tl in info["tiles"]:
        for key, fmt in (("heightmap", (TILE, TILE, 16, 0)), ("colormap", (TILE, TILE, 8, 2))):
            w, h, bits, ct, rows = read_own_png(os.path.join(out, tl[key]))
            ims[tl["name"], key] = rows
            if (w, h, bits, ct) != fmt:
                check("tile format", False, tl[key])
    same = True
    for key, b in (("heightmap", 2), ("colormap", 3)):
        for a, c in (("tile_00", "tile_01"), ("tile_10", "tile_11")):
            same &= all(p[-b:] == q[:b] for p, q in zip(ims[a, key], ims[c, key]))
        for a, c in (("tile_00", "tile_10"), ("tile_01", "tile_11")):
            same &= ims[a, key][-1] == ims[c, key][0]
    check("quadrant edges identical (read back from the files)", same)
    err = 0.0
    for r in range(0, N, 37):
        for c in range(0, N, 41):
            ty, tx = int(r >= TILE), int(c >= TILE)
            v = struct.unpack_from(">H", ims["tile_%d%d" % (ty, tx), "heightmap"][r - ty * (TILE - 1)], (c - tx * (TILE - 1)) * 2)[0]
            err = max(err, abs(info["y_min"] + v / 65535 * (info["y_max"] - info["y_min"]) - t.H[r][c]))
    check("height values survive the 16 bit files", err < 0.02, "largest error %.3f studs" % err)
    check("height range fits", info["y_min"] <= info["actual_min_y"] and info["actual_max_y"] <= info["y_max"])
    check("nav grid 256 x 256", len(cls) == len(hs) == 256 and all(len(r) == 256 for r in cls + hs))
    print("counts: %s, starts %d, exits %d, bridges %d" % (kinds, len(starts), len(exits), len(world["bridges"])))
    log("done" if not FAILS else "FAILED: %s" % FAILS)
    sys.exit(1 if FAILS else 0)


# ----------------------------------------------------------------------------- labelled map (Blender)


def draw(out):
    with open(os.path.join(out, "world.json"), encoding="utf-8") as fh:
        d = json.load(fh)
    m = CW.current_model(d, dict.fromkeys(("burg_dorf", "kirchdorf", "elbendorf", "orklager", "orc_fort", "dwarf_fort"), 1.0))
    m["scale"] = SCALE
    for s, p in zip(m["sites"], d["pois"]):
        s.update(r=float(p["radius"]), est=False, new=p["kind"] == "reserve")
        if p["type"] in ("elf_city", "war_fortress", "dwarf_fortress"):
            s["type"] = "fortress"
        elif p["type"] == "market_town":
            s["type"] = "village"
    for e in m["exits"]:
        e["name"] = e["name"].replace("Neuer Ausgang ", "neu ")
    cv = SP.Canvas()
    cv.rect("#ffffff", 0, 0, 40000, 40000)
    dwarf = [r["poly"] for r in m["regions"] if r["id"] == "dwarf"][0]
    CW.draw_map(cv, m, None, 0, 0, dwarf, True)
    for s in m["sites"]:
        if s["kind"] == "camp":
            cv.text(s["name"], s["x"], -s["z"] - 95, 58, "#5a2a1a")
    cv.text("VIER REICHE KOMPAKT (%d x %d Studs, Massstab %.3f, erzeugtes Gelaende)" % (SIDE, SIDE, SCALE), 0, EXT + 700, 260, CW.COL["ink"])
    for i, (lab, col) in enumerate([("Start mit Ring 1200 Studs", CW.COL["start"]), ("Ausgang (E7+ neu)", CW.COL["exit"]), ("Hauptstrasse", CW.COL["road_main"]),
                                    ("Nebenstrasse", CW.COL["road_side"]), ("Pfad", CW.COL["road_path"]), ("Bergstrasse", CW.COL["road_mtn"]), ("Bruecke", CW.COL["bridge"]),
                                    ("Menschen", CW.COL["fp_human"]), ("Elfen", CW.COL["fp_elf"]), ("Zwerge", CW.COL["fp_dwarf"]), ("Orks", CW.COL["fp_orc"]),
                                    ("Banditen", CW.COL["fp_bandit"]), ("Reservierte Flaeche", CW.COL["reserve"]), ("Wasser", CW.COL["lake"]), ("Lava", CW.COL["lava"])]):
        y = EXT - 200 - i * 190
        cv.rect(CW.COL["frame"], EXT + 400, y, 172, 132)
        cv.rect(col, EXT + 400, y, 160, 120)
        cv.text(lab, EXT + 540, y, 110, CW.COL["ink"], align="LEFT")
    path = os.path.join(out, "karte-kompakt.png")
    SP.render(cv, (-EXT - 300, -EXT - 300, EXT + 2300, EXT + 1100), path, 6000)
    print("PNG: " + path)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    if len(args) == 2 and args[0] == "--draw":
        draw(args[1])
    elif len(args) == 3 and args[2] == "--search-exits":
        generate(args[0], args[1], True)
    elif len(args) == 2:
        generate(args[0], args[1])
    else:
        sys.exit("usage: compact_generator.py WORLD_JSON OUT_DIR [--search-exits] | --draw OUT_DIR (in Blender)")
