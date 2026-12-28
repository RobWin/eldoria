#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Compact world map: planning drawing of a smaller, denser Vier Reiche (no Studio, no game data is changed).

Reads world.json (read only, UTF-8, path is the first argument), builds a compact variant of the same world
(uniform scale, then a minimal overlap relaxation, a smooth warp of roads/rivers/lava, spread-out starts, exits that keep a
minimum distance from every start), prints checks for both maps and draws them with the Blender renderer of
tools/design/settlement_plans.py (own Canvas, no PIL/numpy needed).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/design/compact_world_map.py -- WORLD_JSON [--out DIR] [--scale 0.837] [--fast] [--check-only]

Outside Blender (no bpy) it only prints the checks:  py -I tools/design/compact_world_map.py WORLD_JSON --check-only
Output: assets/previews/world/{weltkarte-vergleich,weltkarte-kompakt}.png (gitignored).
Frame: x east, z south as in world.json; the drawing puts north up (y = -z).  Unit = stud.

Footprints are ESTIMATES: radii of the planned settlement/fortress plans (settlement_plans.py PLANS, fortress_plans.py
PLANS; built here unless --fast) where a plan exists, otherwise the world.json radius or an own guess (marked ~).
Elements that do not exist in world.json (second orc and dwarf fortress, water city, two harbours, their connector roads)
are PROPOSALS and drawn as reserved areas.  Walk speed 16 studs/s is the figure of src/server/RealmPlan.luau.
"""
import sys
import os
import math
import json
import heapq
import random

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

import settlement_plans as SP  # noqa: E402

WALK = 16.0            # studs per second (RealmPlan.luau comment)
STUD_M = 0.28          # metres per stud (Roblox convention, assumption)
EXIT_MIN_START = 1200.0  # explicit minimum: no exit closer than this to ANY start (straight line and along roads)
EXTRACT_MIN, EXTRACT_MAX, EXTRACT_PER_START = 1000.0, 2500.0, 2   # src/server/RealmPlan.luau lines 67-69
EXTRACT_CLEARANCE, EXTRACT_SPACING, EXTRACT_MARGIN = 150.0, 500.0, 100.0
EXTRACT_RINGS = (1500.0, 1250.0, 1800.0, 2200.0)                  # line 75
EXIT_ROAD_MAX = 450.0  # every original exit must lie within this of the main road network
ROAD_CLEAR = 40.0      # a road must stay this far outside a reserve circle
AUTH_MIN, AUTH_MAX = 1200.0, 2500.0   # authored exits: >= EXIT_MIN_START from every start, 2 per start inside this window
GAP = 40.0             # clear gap between two footprints
START_CLEAR = 120.0    # start/exit distance to a footprint edge

# ----------------------------------------------------------------------------- small geometry


def d2(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def seg_dist(p, a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    l2 = dx * dx + dz * dz
    t = 0.0 if l2 < 1e-9 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / l2))
    return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dz)


def poly_dist(p, pts):
    return min(seg_dist(p, pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def in_poly(p, poly):
    x, y = p
    c = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi + 1e-12) + xi:
            c = not c
        j = i
    return c


def in_ell(p, lk, grow=0.0):
    return ((p[0] - lk["x"]) / (lk["rx"] + grow)) ** 2 + ((p[1] - lk["z"]) / (lk["rz"] + grow)) ** 2 < 1.0


def dense(pts, step=40.0):
    out = [pts[0]]
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        n = max(1, int(d2(a, b) // step))
        for k in range(1, n + 1):
            out.append((a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n))
    return out


class RoadIdx:
    """Spatial hash of densified road samples (every <= 50 studs)."""

    def __init__(s, roads, skip=None):
        s.c = 200.0
        s.g = {}
        for r in roads:
            if skip and r["id"] == skip:
                continue
            for q in dense(r["pts"], 50.0):
                s.g.setdefault((int(q[0] // s.c), int(q[1] // s.c)), []).append(q)

    def near(s, p, rad):
        k = int(rad // s.c) + 1
        cx, cz = int(p[0] // s.c), int(p[1] // s.c)
        for ax in range(-k, k + 1):
            for az in range(-k, k + 1):
                for q in s.g.get((cx + ax, cz + az), ()):
                    if d2(p, q) < rad:
                        return True
        return False


# ----------------------------------------------------------------------------- footprints


def plan_radii(fast):
    """Plan radii (studs, half-size of the plan frame) from the settlement/fortress plan modules, else documented values."""
    r = {"burg_dorf": 360.0, "kirchdorf": 270.0, "elbendorf": 280.0, "orklager": 270.0, "orc_fort": 520.0, "dwarf_fort": 480.0}
    src = "Konstanten (--fast)"
    if not fast:
        try:
            for k, fn in SP.PLANS.items():
                r[k] = float(fn().R)
            import fortress_plans as FP
            r["orc_fort"] = float(FP.PLANS["orc"]()[0].R)
            r["dwarf_fort"] = float(FP.PLANS["dwarf"]()[0].R)
            src = "gebaute Plaene (settlement_plans.PLANS, fortress_plans.PLANS)"
        except Exception as e:  # noqa: BLE001
            src = "Konstanten (Plaene nicht baubar: %s)" % e
    return r, src


def footprint(p, R):
    """(radius, estimated?) per site; plan radius where a plan of that kind exists."""
    t, race = p["type"], p["race"]
    if t == "fortress":
        return {"human": (R["burg_dorf"], False), "orc": (R["orc_fort"], False), "dwarf": (R["dwarf_fort"], False),
                "elf": (R["elbendorf"], True)}[race]
    if t == "village":
        return {"human": (R["kirchdorf"], False), "elf": (R["elbendorf"], False), "orc": (R["orklager"], False),
                "dwarf": (240.0, True)}[race]
    if t == "burnt_village":
        return (200.0, True)
    if t in ("guarded_camp", "orcCampSmall"):
        return (60.0, True)
    return (40.0, True)


# ----------------------------------------------------------------------------- load


def load_world(path):
    if not os.path.isfile(path):
        sys.exit("FEHLER: world.json nicht gefunden: %s" % path)
    with open(path, encoding="utf-8") as f:
        d = json.load(f)
    for k in ("spawns", "extractions", "pois", "roads", "rivers", "lakes", "lava", "bridges", "regions", "extents"):
        if k not in d:
            sys.exit("FEHLER: world.json hat kein Feld '%s'" % k)
    return d


def current_model(d, R):
    sites = []
    for p in d["pois"]:
        r, est = footprint(p, R)
        g = p.get("gate")
        sites.append(dict(id=p["id"], name=p["name"], x=p["x"], z=p["z"], kind=p["kind"], type=p["type"], race=p["race"],
                          r=r, est=est, new=False, gate=(g[0], g[1]) if g else None))
    roads = []
    for r in d["roads"]:
        roads.append(dict(id=r["id"], kind=r["kind"], pts=[tuple(q) for q in r["points"]], h=r.get("heights"), new=False))
    ext = d["extents"][1]
    vol = [r for r in d["regions"] if r["kind"] == "volcano"][0]
    return dict(
        name="Aktuell", ext=float(ext), sites=sites, roads=roads,
        starts=[dict(id=s["id"], name=s["name"], x=s["x"], z=s["z"], region=s["region"]) for s in d["spawns"]],
        exits=[dict(tag=e["tag"], name=e["name"], x=e["x"], z=e["z"], new=False) for e in d["extractions"]],
        lakes=[dict(l) for l in d["lakes"]],
        rivers=[dict(id=r["id"], name=r["name"], width=r["width"], pts=[tuple(q) for q in r["points"]]) for r in d["rivers"]],
        lava=[dict(id=l["id"], name=l["name"], width=l["width"], pts=[tuple(q) for q in l["points"]]) for l in d["lava"] if l.get("kind") == "stream"],
        regions=[dict(id=r["id"], name=r["name"], kind=r["kind"], race=r.get("race"), poly=[tuple(q) for q in r.get("polygon", [])],
                      line=[tuple(q) for q in r.get("polyline", [])], width=r.get("width")) for r in d["regions"] if r["kind"] != "volcano"],
        volcano=dict(x=vol["x"], z=vol["z"], r=vol["radius"], crater=vol["craterRadius"]),
        bridges=[dict(x=b["x"], z=b["z"], a=tuple(b["from"]), b=tuple(b["to"]), length=b["length"], new=False) for b in d["bridges"]],
        scale=1.0)


# ----------------------------------------------------------------------------- compact variant


def keepouts(m, s, grow=0.0):
    """Push vector (dx, dz) that moves site s out of lakes (not for its own lake sites), crater and lava, else None."""
    out = None
    p = (s["x"], s["z"])
    for lk in m["lakes"]:
        if s.get("lake") == lk["id"]:
            continue
        g = s["r"] * 0.5 + 40
        if in_ell(p, lk, g):
            dx, dz = p[0] - lk["x"], p[1] - lk["z"]
            n = math.hypot(dx, dz) or 1.0
            ux, uz = dx / n, dz / n
            # point on the grown ellipse along the ray
            t = 1.0 / math.sqrt((ux / (lk["rx"] + g)) ** 2 + (uz / (lk["rz"] + g)) ** 2)
            out = (ux * t + lk["x"] - p[0], uz * t + lk["z"] - p[1])
    v = m["volcano"]
    need = v["crater"] + s["r"] * 0.5 + 40
    dd = d2(p, (v["x"], v["z"]))
    if dd < need:
        u = ((p[0] - v["x"]) / (dd or 1), (p[1] - v["z"]) / (dd or 1))
        out = (u[0] * (need - dd), u[1] * (need - dd))
    for lv in m["lava"]:
        need = lv["width"] / 2 + s["r"] * 0.4 + 30
        best, bi = 1e18, 0
        for i in range(len(lv["pts"]) - 1):
            dd = seg_dist(p, lv["pts"][i], lv["pts"][i + 1])
            if dd < best:
                best, bi = dd, i
        if best < need:
            a, b = lv["pts"][bi], lv["pts"][bi + 1]
            dx, dz = b[0] - a[0], b[1] - a[1]
            l = math.hypot(dx, dz) or 1.0
            nx, nz = -dz / l, dx / l
            if (p[0] - a[0]) * nx + (p[1] - a[1]) * nz < 0:
                nx, nz = -nx, -nz
            out = (nx * (need - best), nz * (need - best))
    return out


def relax(m, pinned, iters=700):
    S = m["sites"]
    lim = m["ext"] - 80
    for it in range(iters):
        moved = 0.0
        for i in range(len(S)):
            a = S[i]
            for j in range(i + 1, len(S)):
                b = S[j]
                need = a["r"] + b["r"] + GAP
                dx, dz = b["x"] - a["x"], b["z"] - a["z"]
                if abs(dx) > need or abs(dz) > need:
                    continue
                dd = math.hypot(dx, dz)
                if dd >= need:
                    continue
                if dd < 1e-6:
                    dx, dz, dd = 1.0, 0.0, 1.0
                push = (need - dd) * 0.5
                wa = 0.0 if a["id"] in pinned else 1.0 / a["r"]
                wb = 0.0 if b["id"] in pinned else 1.0 / b["r"]
                if wa + wb == 0:
                    continue
                fa, fb = wa / (wa + wb), wb / (wa + wb)
                a["x"] -= dx / dd * push * 2 * fa
                a["z"] -= dz / dd * push * 2 * fa
                b["x"] += dx / dd * push * 2 * fb
                b["z"] += dz / dd * push * 2 * fb
                moved += push
        for s in S:
            if s["id"] in pinned:
                continue
            k = keepouts(m, s)
            if k:
                s["x"] += k[0]
                s["z"] += k[1]
                moved += math.hypot(*k)
            lm = lim - s["r"]
            s["x"] = max(-lm, min(lm, s["x"]))
            s["z"] = max(-lm, min(lm, s["z"]))
        if moved < 0.5:
            break


def shepard(p, src, k=6):
    """Smooth displacement of point p from (position, displacement) samples (exact at the samples)."""
    cand = sorted(((d2(p, q), dv) for q, dv in src), key=lambda t: t[0])[:k]
    sx = sz = sw = 0.0
    for dd, dv in cand:
        w = 1.0 / (dd + 50.0) ** 2.5
        sx += w * dv[0]
        sz += w * dv[1]
        sw += w
    return (sx / sw, sz / sw)


def lake_shore(lk, ang):
    return (lk["x"] + lk["rx"] * math.cos(ang), lk["z"] + lk["rz"] * math.sin(ang))


def compact_model(cur, f, R):
    m = dict(name="Kompakt", scale=f, ext=cur["ext"] * f)
    # sites: scaled, relaxed
    S = [dict(s, x=s["x"] * f, z=s["z"] * f, gate=None) for s in cur["sites"]]
    m["sites"] = S
    # lakes scale like the land (a reserved water city of radius ~300 still fits Spiegelsee: 640 x 410)
    m["lakes"] = [dict(l, x=l["x"] * f, z=l["z"] * f, rx=l["rx"] * f, rz=l["rz"] * f) for l in cur["lakes"]]
    v = cur["volcano"]
    m["volcano"] = dict(x=v["x"] * f, z=v["z"] * f, r=v["r"] * f, crater=v["crater"] * f)
    m["lava"] = [dict(l, pts=[(q[0] * f, q[1] * f) for q in l["pts"]]) for l in cur["lava"]]
    # pinned reserve: water city on Spiegelsee, harbours on both lakes
    sp = [l for l in m["lakes"] if l["id"] == "lake_spiegelsee"][0]
    wd = [l for l in m["lakes"] if l["id"] == "lake_weidensee"][0]
    res = [
        dict(id="res_wasserstadt", name="Wasserstadt (Reserve)", x=sp["x"], z=sp["z"], kind="reserve", type="water_city", race="human",
             r=300.0, est=True, new=True, lake=sp["id"]),
        dict(id="res_hafen_spiegelsee", name="Hafen Spiegelsee (Reserve)", x=lake_shore(sp, math.radians(300))[0] + 60,
             z=lake_shore(sp, math.radians(300))[1] - 40, kind="reserve", type="harbour", race="human", r=150.0, est=True, new=True, lake=sp["id"]),
        dict(id="res_hafen_weidensee", name="Hafen Weidensee (Reserve)", x=lake_shore(wd, math.radians(250))[0],
             z=lake_shore(wd, math.radians(250))[1] - 60, kind="reserve", type="harbour", race="human", r=150.0, est=True, new=True, lake=wd["id"]),
    ]
    S.extend(res)
    pinned = {r["id"] for r in res} | set(cur.get("pinned", ()))
    relax(m, pinned)
    # displacement of every original site -> warp field for roads, rivers, regions
    disp = []
    for s0, s1 in zip(cur["sites"], S):
        disp.append(((s0["x"] * f, s0["z"] * f), (s1["x"] - s0["x"] * f, s1["z"] - s0["z"] * f)))
    for s0, s1 in zip(cur["sites"], S):
        # the gate follows its site rigidly
        if s0["gate"]:
            s1["gate"] = (s0["gate"][0] * f + s1["x"] - s0["x"] * f, s0["gate"][1] * f + s1["z"] - s0["z"] * f)

    def warp(q):
        p = (q[0] * f, q[1] * f)
        dv = shepard(p, disp)
        return (p[0] + dv[0], p[1] + dv[1])
    m["warp"] = warp
    m["roads"] = [dict(r, pts=[warp(q) for q in r["pts"]]) for r in cur["roads"]]
    m["rivers"] = [dict(r, pts=[warp(q) for q in r["pts"]]) for r in cur["rivers"]]
    m["lava"] = [dict(l, pts=[warp(q) for q in l["pts"]]) for l in cur["lava"]]
    m["bridges"] = [dict(b, x=warp((b["x"], b["z"]))[0], z=warp((b["x"], b["z"]))[1], a=warp(b["a"]), b=warp(b["b"])) for b in cur["bridges"]]
    m["regions"] = [dict(r, poly=[(q[0] * f, q[1] * f) for q in r["poly"]], line=[(q[0] * f, q[1] * f) for q in r["line"]],
                         width=(r["width"] * f if r["width"] else None)) for r in cur["regions"]]
    # second fortresses: free space in the own realm
    ext = m["ext"]
    ridx = RoadIdx(m["roads"])
    regs = {r["id"]: [(q[0] * f, q[1] * f) for q in r["poly"]] for r in cur["regions"] if r["kind"] == "realm"}
    for rid, nid, nm, rad in (("orc", "res_orkfestung2", "Orkfestung II (Reserve)", R["orc_fort"]),
                              ("dwarf", "res_zwergenfestung2", "Zwergenfestung II (Reserve)", R["dwarf_fort"])):
        first = [s for s in S if s["type"] == "fortress" and s["race"] == rid][0]
        best, bs = None, -1
        step = 100.0
        x = -ext
        while x <= ext:
            z = -ext
            while z <= ext:
                z += step
                p = (x, z)
                if not in_poly(p, regs[rid]) or abs(x) > ext - rad - 100 or abs(z) > ext - rad - 100:
                    continue
                tmp = dict(id="t", x=x, z=z, r=rad)
                if keepouts(m, tmp):
                    continue
                if d2(p, (first["x"], first["z"])) < 2600 or d2(p, (m["volcano"]["x"], m["volcano"]["z"])) < 1100:
                    continue
                if ridx.near(p, rad + ROAD_CLEAR):
                    continue
                if any(poly_dist(p, lv["pts"]) < rad + lv["width"] / 2 + 40 for lv in m["lava"]):
                    continue
                gap = min(d2(p, (s["x"], s["z"])) - s["r"] - rad for s in S)
                if gap < 120:
                    continue
                sc = min(gap, 1600) + 0.05 * d2(p, (first["x"], first["z"]))
                if sc > bs:
                    best, bs = p, sc
            x += step
        if best is None:
            sys.exit("FEHLER: kein Platz fuer " + nm)
        S.append(dict(id=nid, name=nm, x=best[0], z=best[1], kind="reserve", type="fortress2", race=rid, r=rad, est=True, new=True))
        m["sites"] = S
    m["exits"] = [dict(e, x=e["x"] * f, z=e["z"] * f) for e in cur["exits"]]
    m["starts"] = [dict(s, x=s["x"] * f, z=s["z"] * f) for s in cur["starts"]]
    connect_reserve(m)
    place_starts(m, regs)
    seed_exits(m)
    repair_exits(m)
    add_authored_exits(m)
    return m


def road_points(m):
    return [q for r in m["roads"] for q in r["pts"]]


def hard_block(m, pp):
    """Point blocked for a connector road: crater, lava stream or river (no bridge is invented for connectors)."""
    v = m["volcano"]
    if d2(pp, (v["x"], v["z"])) < v["crater"] + 30:
        return True
    for lv in m["lava"]:
        if poly_dist(pp, lv["pts"]) < lv["width"] / 2 + 20:
            return True
    for rv in m["rivers"]:
        if poly_dist(pp, rv["pts"]) < rv["width"] / 2 + 15:
            return True
    return False


def seg_clear(m, a, q, me, lakes=True):
    """Straight connector a->q stays out of every lake (unless lakes=False), crater, lava and river and out of EVERY site
    footprint except the own one (me); no exemption for the destination: the end point q must lie outside all footprints."""
    n = max(2, int(d2(a, q) // 25))
    for k in range(n + 1):
        pp = (a[0] + (q[0] - a[0]) * k / n, a[1] + (q[1] - a[1]) * k / n)
        if lakes and any(in_ell(pp, lk, 20) for lk in m["lakes"]):
            return False
        if hard_block(m, pp):
            return False
        for o in m["sites"]:
            if o is me:
                continue
            if d2(pp, (o["x"], o["z"])) < o["r"] + (ROAD_CLEAR if o["new"] else 15.0):
                return False
    return True


def outside_sites(m, t, me=None):
    return all(o is me or d2(t, (o["x"], o["z"])) >= o["r"] + 15.0 for o in m["sites"])


def route_to_road(m, a, me, pts, lakes=True, limit=4000):
    """Nearest road point t (outside every footprint) reachable from a by a clear straight connector, or None."""
    cand = sorted((t for t in pts if outside_sites(m, t, me)), key=lambda t: d2(a, t))
    for t in cand[:limit]:
        if d2(a, t) > 1.0 and seg_clear(m, a, t, me, lakes):
            return t
    return None


def connect_reserve(m):
    """Proposed connector roads from every reserved site to the nearest existing road point that can be reached without
    crossing a lake or another reserve (harbours route around the lake); the water city gets a bridge."""
    pts = [q for r in m["roads"] if not r["new"] for q in r["pts"]]
    for s in [s for s in m["sites"] if s["new"]]:
        c = (s["x"], s["z"])
        cand = sorted((t for t in pts if outside_sites(m, t, s)), key=lambda t: d2(c, t))
        q = a = None
        for t in cand[:4000]:
            dd = d2(c, t)
            if dd <= s["r"] * 0.9:
                continue
            ux, uz = (t[0] - c[0]) / dd, (t[1] - c[1]) / dd
            g = (c[0] + ux * s["r"] * 0.9, c[1] + uz * s["r"] * 0.9)
            if seg_clear(m, g, t, s, lakes=s["type"] != "water_city"):
                q, a = t, g
                break
        if q is None:
            m.setdefault("unroutable", []).append(s["name"])
            continue
        dd = d2(c, q)
        ux, uz = (q[0] - c[0]) / dd, (q[1] - c[1]) / dd
        mid = ((a[0] + q[0]) / 2, (a[1] + q[1]) / 2)
        m["roads"].append(dict(id="neu_" + s["id"], kind="main", pts=[a, mid, q], h=None, new=True))
        s["gate"] = a
        if s["type"] == "water_city":
            lk = [l for l in m["lakes"] if l["id"] == s["lake"]][0]
            # bridge where the connector leaves the lake
            bp = a
            for i in range(0, 40):
                pp = (a[0] + (q[0] - a[0]) * i / 40.0, a[1] + (q[1] - a[1]) * i / 40.0)
                if not in_ell(pp, lk):
                    bp = pp
                    break
            m["bridges"].append(dict(x=bp[0], z=bp[1], a=(bp[0] - ux * 60, bp[1] - uz * 60), b=(bp[0] + ux * 60, bp[1] + uz * 60),
                                     length=120.0, new=True))


def place_starts(m, regs):
    """Spread the 12 starts (same race counts) with a maximin search; hard rules: inside the realm, clear of footprints,
    >= EXIT_MIN_START from every exit."""
    rnd = random.Random(7)
    ext = m["ext"]
    S = m["sites"]
    st = m["starts"]

    def ok(p, race):
        if abs(p[0]) > ext - 350 or abs(p[1]) > ext - 350:
            return False
        if not in_poly(p, regs[race]):
            return False
        for lk in m["lakes"]:
            if in_ell(p, lk, 60):
                return False
        for s in S:
            if d2(p, (s["x"], s["z"])) < s["r"] + START_CLEAR:
                return False
        for e in m["exits"]:
            if d2(p, (e["x"], e["z"])) < EXIT_MIN_START + 60:
                return False
        return True

    home = [(s0["x"], s0["z"]) for s0 in st]

    def score(i, p):
        o = min(d2(p, (b["x"], b["z"])) for j, b in enumerate(st) if j != i)
        return min(o, 2200.0) - 0.08 * d2(p, home[i])

    for i, s in enumerate(st):
        if not ok((s["x"], s["z"]), s["region"]):
            best = None
            for _ in range(4000):
                p = (s["x"] + rnd.uniform(-1500, 1500), s["z"] + rnd.uniform(-1500, 1500))
                if ok(p, s["region"]) and (best is None or d2(p, (s["x"], s["z"])) < d2(best, (s["x"], s["z"]))):
                    best = p
            if best:
                s["x"], s["z"] = best
    for rounds in range(60):
        for i, s in enumerate(st):
            cur = (s["x"], s["z"])
            bp, bsc = cur, score(i, cur)
            for _ in range(160):
                rad = rnd.choice((150, 400, 900, 1600))
                p = (cur[0] + rnd.uniform(-rad, rad), cur[1] + rnd.uniform(-rad, rad))
                if not ok(p, s["region"]):
                    continue
                sc = score(i, p)
                if sc > bsc + 1.0:
                    bp, bsc = p, sc
            s["x"], s["z"] = bp


def seed_exits(m):
    """Provisional exits of the planning drawing only; compact_generator.py replaces them with place_exits. Move the exits (outer band only, <=1500 from the scaled original) so the starts get closer exits, while every exit keeps
    >= EXIT_MIN_START + 100 from every start and clear of footprints and lakes."""
    rnd = random.Random(11)
    ext = m["ext"]
    sts = [(s["x"], s["z"]) for s in m["starts"]]
    home = [(e["x"], e["z"]) for e in m["exits"]]

    def ok(p, i):
        if max(abs(p[0]), abs(p[1])) < ext - 450 or max(abs(p[0]), abs(p[1])) > ext - 150:
            return False
        if d2(p, home[i]) > 1500:
            return False
        if min(d2(p, q) for q in sts) < EXIT_MIN_START + 100:
            return False
        if any(in_ell(p, lk, 60) for lk in m["lakes"]):
            return False
        if any(d2(p, (s["x"], s["z"])) < s["r"] + START_CLEAR for s in m["sites"]):
            return False
        if any(d2(p, (o["x"], o["z"])) < EXTRACT_SPACING for j, o in enumerate(m["exits"]) if j != i):
            return False
        return True

    def cost():
        return sum(min(d2(q, (e["x"], e["z"])) for e in m["exits"]) for q in sts)

    for _ in range(60):
        for i, e in enumerate(m["exits"]):
            base = cost()
            bp = (e["x"], e["z"])
            for _ in range(120):
                rad = rnd.choice((100, 300, 700, 1200))
                p = (e["x"] + rnd.uniform(-rad, rad), e["z"] + rnd.uniform(-rad, rad))
                if not ok(p, i):
                    continue
                keep = (e["x"], e["z"])
                e["x"], e["z"] = p
                c = cost()
                if c < base - 1.0:
                    base, bp = c, p
                e["x"], e["z"] = keep
            e["x"], e["z"] = bp


# Start -> exit rule (owner: adventures must lie between start and extraction). A site is passed when the path comes within its
# radius + ROUTE_PASS. The two nearest camps within ROUTE_CAMPS of a start only count for the first third of its road.
ROUTE_PASS, ROUTE_SITES, ROUTE_MIN, ROUTE_CAMPS = 200.0, 3, 2500.0, 900.0
ROUTE_WEAK = 30  # search only: value of a pair whose dry path passes no big site


def route_site(s):
    return s["kind"] != "reserve"


def route_big(s):
    """Village, castle, fortress or landmark. Burnt villages, special places and the small tree settlements do not count."""
    return s["kind"] in ("castle", "village", "landmark")


def near_camps(sites, p):
    c = sorted((d2(p, (s["x"], s["z"])), s["id"]) for s in sites if s["kind"] == "camp")
    return {i for d, i in c[:2] if d <= ROUTE_CAMPS}


def passed(pts, sites):
    """(length, {site id: position 0..1 of the closest point}) of a path."""
    cum = [0.0]
    for a, b in zip(pts, pts[1:]):
        cum.append(cum[-1] + d2(a, b))
    out = {}
    for s in sites:
        q, best, at = (s["x"], s["z"]), 1e18, 0.0
        for i, (a, b) in enumerate(zip(pts, pts[1:])):
            dd = seg_dist(q, a, b)
            if dd < best - 1e-6:
                l2 = max(d2(a, b) ** 2, 1e-9)
                k = max(0.0, min(1.0, ((q[0] - a[0]) * (b[0] - a[0]) + (q[1] - a[1]) * (b[1] - a[1])) / l2))
                best, at = dd, cum[i] + k * d2(a, b)
        if best <= s["r"] + ROUTE_PASS:
            out[s["id"]] = at / max(cum[-1], 1e-9)
    return cum[-1], out


def route_gaps(road, walk, big, own):
    """What is missing on one start-exit pair. road, walk = results of passed() (None = no way), own = near_camps of the start."""
    if road is None or walk is None:
        return ["no road" if road is None else "no dry path"]
    gaps = []
    if road[0] < ROUTE_MIN:
        gaps.append("road short")
    thirds = {min(2, int(f * 3)) for i, f in road[1].items() if i not in own or f < 1 / 3}
    for name, ids in (("road", road[1]), ("dry", walk[1])):
        if not big & set(ids):
            gaps.append(name + " big")
        if len(set(ids) - own) < ROUTE_SITES:
            gaps.append(name + " sites")
    return gaps + ["road third %d" % (k + 1) for k in range(3) if k not in thirds]


def two_nearest(keys):
    """Exits that count for a start: its two nearest by straight line and its two nearest by road. keys: {exit: (line, road)}."""
    return set(sorted(keys, key=lambda e: keys[e][0])[:2]) | set(sorted(keys, key=lambda e: keys[e][1])[:2])


def place_exits(spots, table, seed, steps=60000):
    """Search of the exits. table[start][spot] = (straight line, road length, missing small sites or None when the pair breaks
    a rule that camps cannot repair). The cost no longer rewards short ways: it counts broken pairs among the two nearest exits,
    exits outside AUTH_MIN..AUTH_MAX, neighbours closer than EXTRACT_SPACING, then missing sites, very long roads and exits.
    State = one pair of exits per start; annealing, then greedy removal, addition and replacement. Returns (cost, spot numbers)."""
    rnd = random.Random(seed)
    n = len(table)
    ok = [c for c in range(len(spots)) if all(c in row for row in table)]
    per = [[c for c in ok if row[c][2] is not None and row[c][0] <= AUTH_MAX] for row in table]
    for i, row in enumerate(table):  # spots that only miss the big site on the dry path stay in play where nothing better exists
        best = [e for e in per[i] if row[e][2] < ROUTE_WEAK]
        if any(d2(spots[a], spots[b]) >= EXTRACT_SPACING for a in best for b in best):
            per[i] = best
    use = [i for i in range(n) if len(per[i]) > 1]

    def cost(E):
        c = 4.0 * len(E)
        for i, row in enumerate(table):
            keys = {e: row[e] for e in E}
            c += 200 * sum(row[e][0] > AUTH_MAX for e in sorted(E, key=lambda e: row[e][0])[:2])
            for e in two_nearest(keys):
                c += 100 if row[e][2] is None else 2.5 * row[e][2]
            c += sum(max(0.0, row[e][1] - 5000) / 1000 for e in sorted(E, key=lambda e: row[e][1])[:2])
        for i, a in enumerate(E):
            for b in E[:i]:
                q = d2(spots[a], spots[b])
                c += 300 if q < EXTRACT_SPACING else max(0.0, 900 - q) / 20
        return c

    def pair(i, E):
        own = [e for e in E if table[i][e][2] is not None and table[i][e][0] <= AUTH_MAX]
        for _ in range(60):
            p, q = [rnd.choice(own) if own and rnd.random() < 0.55 else rnd.choice(per[i]) for _ in (0, 1)]
            if d2(spots[p], spots[q]) >= EXTRACT_SPACING:
                return (p, q)
        return (p, p)

    def union(P):
        return sorted({e for p in P.values() for e in p})
    P = {i: pair(i, []) for i in use}
    cur = cost(union(P))
    best = (cur, union(P))
    for it in range(steps):
        t = 60.0 * 0.01 ** (it / steps)
        if rnd.random() < 0.25:
            e = rnd.choice(union(P))
            z = [q for q in rnd.sample(ok, min(80, len(ok))) if d2(spots[q], spots[e]) < 500]
            if not z:
                continue
            Q = {i: tuple(z[0] if x == e else x for x in p) for i, p in P.items()}
        else:
            i = rnd.choice(use)
            Q = dict(P)
            Q[i] = pair(i, union(P))
        c = cost(union(Q))
        if c < cur or rnd.random() < math.exp((cur - c) / t):
            P, cur = Q, c
        if cur < best[0]:
            best = (cur, union(P))
    cur, E = best
    pool = sorted({c for p in per for c in p})
    better = True
    while better:
        better = False
        for k in range(len(E) - 1, -1, -1):
            c = cost(E[:k] + E[k + 1:])
            if c < cur - 1e-9:
                E, cur, better = E[:k] + E[k + 1:], c, True
        for k in range(len(E) + 1):
            rest = E[:k] + E[k + 1:]
            c, q = min((cost(rest + [q]), q) for q in pool if q not in rest)
            if c < cur - 1e-9:
                E, cur, better = rest + [q], c, True
    return cur, E


def repair_exits(m):
    """Every exit within EXIT_ROAD_MAX of the road network: first move violators (same rules as place_exits, window to starts
    kept), else add a connector road under the connector rules (no footprint/lake/lava/crater/river crossing)."""
    rnd = random.Random(13)
    ext = m["ext"]
    sts = [(s["x"], s["z"]) for s in m["starts"]]
    net = Net(m["roads"])

    def rd(p):
        return net.nearest(p, 1e9)[1]

    def ok(p, e):
        if max(abs(p[0]), abs(p[1])) > ext - 150:
            return False
        if min(d2(p, q) for q in sts) < EXIT_MIN_START + 100:
            return False
        if any(in_ell(p, lk, 60) for lk in m["lakes"]) or keepouts(m, dict(x=p[0], z=p[1], r=40.0)):
            return False
        if any(d2(p, (s["x"], s["z"])) < s["r"] + START_CLEAR for s in m["sites"]):
            return False
        return not any(d2(p, (o["x"], o["z"])) < EXTRACT_SPACING for o in m["exits"] if o is not e)

    def window(p):
        return sum(1 for q in sts if AUTH_MIN <= d2(p, q) <= AUTH_MAX)
    moved, conn = [], []
    for e in m["exits"]:
        if rd((e["x"], e["z"])) <= EXIT_ROAD_MAX - 50:
            continue
        w0 = window((e["x"], e["z"]))
        best = None
        for _ in range(3000):
            r = rnd.choice((150, 300, 600, 1000))
            p = (e["x"] + rnd.uniform(-r, r), e["z"] + rnd.uniform(-r, r))
            if rd(p) <= EXIT_ROAD_MAX - 100 and ok(p, e) and window(p) >= w0:
                if best is None or d2(p, (e["x"], e["z"])) < d2(best, (e["x"], e["z"])):
                    best = p
        if best:
            moved.append((e["tag"], round(d2(best, (e["x"], e["z"])))))
            e["x"], e["z"] = best
    for e in m["exits"]:
        p = (e["x"], e["z"])
        if rd(p) <= EXIT_ROAD_MAX - 50:
            continue
        t = route_to_road(m, p, None, [q for r in m["roads"] for q in r["pts"]])
        if t is None:
            m.setdefault("unroutable", []).append("Exit " + e["tag"])
            continue
        m["roads"].append(dict(id="neu_exit_" + e["tag"], kind="main", pts=[p, ((p[0] + t[0]) / 2, (p[1] + t[1]) / 2), t], h=None, new=True))
        conn.append((e["tag"], round(d2(p, t))))
    m["exit_repair"] = (moved, conn)


def add_authored_exits(m):
    """Add authored exits so that every start has 2 exits at AUTH_MIN..AUTH_MAX (greedy, most deficient starts covered per exit).
    Candidate rules: on land (no lake/crater/lava/footprint), inside the map margin, >= EXIT_MIN_START+60 from every start,
    >= EXTRACT_SPACING from other exits, within 450 studs of a road of the main network (reachable on foot)."""
    ext = m["ext"]
    sts = [(s["x"], s["z"]) for s in m["starts"]]
    net = Net(m["roads"])
    cands = []
    step = 100.0
    x = -ext + 200
    while x <= ext - 200:
        z = -ext + 200
        while z <= ext - 200:
            p = (x, z)
            z += step
            if min(d2(p, q) for q in sts) < EXIT_MIN_START + 60:
                continue
            if any(in_ell(p, lk, 60) for lk in m["lakes"]):
                continue
            if any(d2(p, (q["x"], q["z"])) < q["r"] + START_CLEAR for q in m["sites"]):
                continue
            if keepouts(m, dict(x=p[0], z=p[1], r=40.0)):
                continue
            i, dd = net.nearest(p, 450)
            if i < 0 or dd > 450 or net.comp[i] != net.main:
                continue
            cov = frozenset(k for k, q in enumerate(sts) if AUTH_MIN <= d2(p, q) <= AUTH_MAX)
            if cov:
                cands.append((p, cov, dd))
        x += step

    def need():
        return [sum(1 for e in m["exits"] if AUTH_MIN <= d2(q, (e["x"], e["z"])) <= AUTH_MAX) for q in sts]
    n = len([e for e in m["exits"] if not e.get("new")])
    while True:
        have = need()
        defi = {k for k, c in enumerate(have) if c < 2}
        if not defi:
            break
        best, bs = None, 0.0
        for p, cov, dd in cands:
            if any(d2(p, (e["x"], e["z"])) < EXTRACT_SPACING for e in m["exits"]):
                continue
            gain = sum(2 - have[k] for k in cov if k in defi)
            if gain <= 0:
                continue
            sc = gain * 1000 - dd
            if sc > bs:
                best, bs = (p, cov, dd), sc
        if best is None:
            break
        n += 1
        m["exits"].append(dict(tag="E%d" % n, name="neu", x=best[0][0], z=best[0][1], new=True))


# ----------------------------------------------------------------------------- road network


class Net:
    def __init__(s, roads, tol=30.0):
        s.pts, s.rid, s.adj = [], [], []
        for ri, r in enumerate(roads):
            base = len(s.pts)
            for k, q in enumerate(r["pts"]):
                s.pts.append(q)
                s.rid.append(ri)
                s.adj.append([])
                if k:
                    w = d2(q, r["pts"][k - 1])
                    s.adj[base + k].append((base + k - 1, w))
                    s.adj[base + k - 1].append((base + k, w))
        cell = tol
        g = {}
        for i, q in enumerate(s.pts):
            g.setdefault((int(q[0] // cell), int(q[1] // cell)), []).append(i)
        for i, q in enumerate(s.pts):
            cx, cz = int(q[0] // cell), int(q[1] // cell)
            for ax in (-1, 0, 1):
                for az in (-1, 0, 1):
                    for j in g.get((cx + ax, cz + az), ()):
                        if j > i and s.rid[j] != s.rid[i]:
                            w = d2(q, s.pts[j])
                            if w <= tol:
                                s.adj[i].append((j, w))
                                s.adj[j].append((i, w))
        s.grid = {}
        c2 = 200.0
        s.c2 = c2
        for i, q in enumerate(s.pts):
            s.grid.setdefault((int(q[0] // c2), int(q[1] // c2)), []).append(i)
        s.comp = [-1] * len(s.pts)
        n = 0
        for i in range(len(s.pts)):
            if s.comp[i] >= 0:
                continue
            stack = [i]
            s.comp[i] = n
            while stack:
                u = stack.pop()
                for v, _ in s.adj[u]:
                    if s.comp[v] < 0:
                        s.comp[v] = n
                        stack.append(v)
            n += 1
        s.ncomp = n
        s.comp_size = [0] * n
        for c in s.comp:
            s.comp_size[c] += 1
        s.main = max(range(n), key=lambda c: s.comp_size[c]) if n else -1

    def nearest(s, p, maxd=1e9):
        best, bi = maxd, -1
        r = 1
        while True:
            cx, cz = int(p[0] // s.c2), int(p[1] // s.c2)
            for ax in range(-r, r + 1):
                for az in range(-r, r + 1):
                    if max(abs(ax), abs(az)) != r:
                        continue
                    for i in s.grid.get((cx + ax, cz + az), ()):
                        dd = d2(p, s.pts[i])
                        if dd < best:
                            best, bi = dd, i
            if bi >= 0 and best <= r * s.c2:
                return bi, best
            r += 1
            if r * s.c2 > maxd + s.c2 or r > 80:
                return (bi, best) if bi >= 0 else (-1, 1e18)

    def dijkstra(s, src):
        dist = {src: 0.0}
        prev = {}
        pq = [(0.0, src)]
        while pq:
            dd, u = heapq.heappop(pq)
            if dd > dist.get(u, 1e18):
                continue
            for v, w in s.adj[u]:
                nd = dd + w
                if nd < dist.get(v, 1e18):
                    dist[v] = nd
                    prev[v] = u
                    heapq.heappush(pq, (nd, v))
        return dist, prev


# ----------------------------------------------------------------------------- analysis


def overlaps(m):
    S = m["sites"]
    res = []
    for i in range(len(S)):
        for j in range(i + 1, len(S)):
            a, b = S[i], S[j]
            if d2((a["x"], a["z"]), (b["x"], b["z"])) < a["r"] + b["r"]:
                if a.get("lake") and a.get("lake") == b.get("lake"):
                    continue  # harbour on the water city's lake shore is designed adjacency only if it really overlaps
                res.append((a["name"], b["name"]))
    # starts and exits inside a footprint, sites in keep-outs
    for s in m["starts"]:
        for q in S:
            if d2((s["x"], s["z"]), (q["x"], q["z"])) < q["r"]:
                res.append((s["name"], q["name"]))
    for e in m["exits"]:
        for q in S:
            if d2((e["x"], e["z"]), (q["x"], q["z"])) < q["r"]:
                res.append((e["tag"] + " " + e["name"], q["name"]))
    ko = 0
    for q in S:
        if q.get("lake"):
            continue
        for lk in m["lakes"]:
            if in_ell((q["x"], q["z"]), lk):
                ko += 1
        if d2((q["x"], q["z"]), (m["volcano"]["x"], m["volcano"]["z"])) < m["volcano"]["crater"]:
            ko += 1
        for lv in m["lava"]:
            if poly_dist((q["x"], q["z"]), lv["pts"]) < lv["width"] / 2:
                ko += 1
    return res, ko


def empty_gap(m, step=80.0):
    S = m["sites"]
    ext = m["ext"]
    best, bp = 0.0, None
    x = -ext + 150
    while x <= ext - 150:
        z = -ext + 150
        while z <= ext - 150:
            p = (x, z)
            if not any(in_ell(p, lk) for lk in m["lakes"]):
                g = min(d2(p, (s["x"], s["z"])) - s["r"] for s in S)
                if g > best:
                    best, bp = g, p
            z += step
        x += step
    return best, bp


def bridge_check(m):
    """Road samples (every <= 40 studs, new roads included) lying in a river and not within 150 of a bridge, and road samples
    in lakes (not within 200 of a bridge)."""
    bad_river, runs = 0, 0
    bpts = [(b["x"], b["z"]) for b in m["bridges"]]
    cells = {}
    for rv in m["rivers"]:
        for q in dense(rv["pts"], 40.0):
            cells.setdefault((int(q[0] // 100), int(q[1] // 100)), []).append((q, rv["width"]))
    lake_pts = 0
    for r in m["roads"]:
        inr = False
        for q in dense(r["pts"], 40.0):
            hit = False
            cx, cz = int(q[0] // 100), int(q[1] // 100)
            for ax in (-1, 0, 1):
                for az in (-1, 0, 1):
                    for qq, w in cells.get((cx + ax, cz + az), ()):
                        if d2(q, qq) < w / 2 + 6:
                            hit = True
            if hit and not any(d2(q, b) < 150 for b in bpts):
                bad_river += 1
                if not inr:
                    runs += 1
                inr = True
            else:
                inr = False
            if any(in_ell(q, lk) for lk in m["lakes"]) and not any(d2(q, b) < 200 for b in bpts):
                lake_pts += 1
    return runs, bad_river, lake_pts


def reserve_road_hits(m):
    """(reserve, road id) pairs where a road passes through a reserve circle; a reserve's own connector is exempt."""
    hits = []
    for s in m["sites"]:
        if not s["new"]:
            continue
        for r in m["roads"]:
            if r["id"] == "neu_" + s["id"]:
                continue
            if any(d2((s["x"], s["z"]), q) < s["r"] for q in dense(r["pts"], 40.0)):
                hits.append((s["name"], r["id"], round(min(d2((s["x"], s["z"]), q) for q in dense(r["pts"], 40.0)))))
    return hits


def connector_hits(m):
    """(connector, site, samples) where a proposed connector road has samples (every <= 40 studs) inside ANY site footprint
    other than its own; no exemption for the destination."""
    hits = []
    for r in m["roads"]:
        if not r["new"]:
            continue
        pts = dense(r["pts"], 40.0)
        for o in m["sites"]:
            if "neu_" + o["id"] == r["id"]:
                continue
            n = sum(1 for q in pts if d2(q, (o["x"], o["z"])) < o["r"])
            if n:
                hits.append((r["id"], o["name"], n))
    return hits


def mountain(m, r, regs):
    if r["new"]:
        return False
    mid = r["pts"][len(r["pts"]) // 2]
    if regs and in_poly(mid, regs):
        return True
    if r["h"]:
        return max(r["h"]) - min(r["h"]) >= 80
    return False


def sim_extraction(m, start_idx=None):
    """Port of RealmPlan addExtraction without terrain/walkable probes (straight-line only); returns the added exits."""
    pts = [(e["x"], e["z"]) for e in m["exits"] if not e.get("new")]   # only the originally authored exits, like the runtime
    camps = [(s["x"], s["z"]) for s in m["sites"] if s["kind"] == "camp"]
    sts = [(s["x"], s["z"]) for s in m["starts"]]
    ext = m["ext"]
    added = []
    for number, st in enumerate(sts, start=1):
        missing = EXTRACT_PER_START - sum(1 for p in pts if EXTRACT_MIN <= d2(st, p) <= EXTRACT_MAX)
        for rad in EXTRACT_RINGS:
            for step in range(16):
                if missing <= 0:
                    break
                ang = 2 * math.pi * ((number + step * 5) % 16) / 16
                x, z = st[0] + rad * math.cos(ang), st[1] + rad * math.sin(ang)
                if not (abs(x) <= ext - EXTRACT_MARGIN and abs(z) <= ext - EXTRACT_MARGIN):
                    continue
                at = (x, z)
                if (min((d2(at, c) for c in camps), default=1e9) >= EXTRACT_CLEARANCE
                        and min(d2(at, q) for q in sts) >= EXTRACT_MIN / 2
                        and min((d2(at, q) for q in pts), default=1e9) >= EXTRACT_SPACING):
                    pts.append(at)
                    added.append((at, number))
                    missing -= 1
    return added


def analyse(m, regs_dwarf, label):
    out = {"label": label}
    R = lambda v: round(v)  # noqa: E731
    ov, ko = overlaps(m)
    out["overlaps"] = ov
    out["keepout_viol"] = ko
    net = Net(m["roads"])
    out["net"] = net
    out["road_len"] = sum(sum(d2(r["pts"][i], r["pts"][i + 1]) for i in range(len(r["pts"]) - 1)) for r in m["roads"])
    out["comps"] = [(c, n) for c, n in enumerate(net.comp_size)]
    # sites attach by gate (fallback centre) to nearest road point within 160
    att = {}
    far = []
    for s in m["sites"]:
        g = s.get("gate") or (s["x"], s["z"])
        i, dd = net.nearest(g, 400)
        if i >= 0 and dd <= 160:
            att[s["id"]] = i
        else:
            far.append((s["name"], round(dd)))
    out["att"] = att
    out["unattached"] = far
    out["unreach"] = [s["name"] for s in m["sites"] if s["id"] in att and net.comp[att[s["id"]]] != net.main]
    # all-pairs road distance among sites in the main component
    ids = [s["id"] for s in m["sites"] if s["id"] in att and net.comp[att[s["id"]]] == net.main]
    dm = {}
    for a in ids:
        dist, _ = net.dijkstra(att[a])
        for b in ids:
            if a < b and att[b] in dist:
                dm[(a, b)] = dist[att[b]]
    out["pair"] = dm
    # start -> exit: three exit sets per map, identical rule in both maps
    ex = m["exits"]
    orig = [e for e in ex if not e.get("new")]
    added = sim_extraction(m)
    run = orig + [dict(tag="R%d" % k, name="Lauf", x=p[0], z=p[1], new=True) for k, (p, _) in enumerate(added, 1)]
    rows = []

    def best_road(dist, dl, p, exits):
        b = None
        for e in exits:
            q = (e["x"], e["z"])
            j, dl2 = net.nearest(q)
            if j in dist:
                r_ = dist[j] + dl + dl2
                if b is None or r_ < b[2]:
                    b = (e, j, r_, d2(p, q), dl, dl2)
        return b
    for s in m["starts"]:
        p = (s["x"], s["z"])
        i, dl = net.nearest(p)
        dist, prev = net.dijkstra(i)
        for e in ex:
            q = (e["x"], e["z"])
            j, dl2 = net.nearest(q)
            rows.append((s["id"], e["tag"], d2(p, q), dist[j] + dl + dl2 if j in dist else None))
        s["_best"] = best_road(dist, dl, p, ex)
        bo = best_road(dist, dl, p, orig)
        br = best_road(dist, dl, p, run)
        s["_best0"] = bo[2] if bo else None
        s["_bestR"] = br[2] if br else None
        s["_prev"] = prev
        s["_i"] = i
    out["added"] = added
    out["rows"] = rows
    # sites per route
    per = []
    for s in m["starts"]:
        b = s.get("_best")
        if not b:
            per.append((s["id"], None, None, 0))
            continue
        e, j, road, line, dl, dl2 = b
        path, u = [], j
        prev = s["_prev"]
        while u != s["_i"] and u in prev:
            path.append(net.pts[u])
            u = prev[u]
        path.append(net.pts[s["_i"]])
        path = path[::2] or path
        cnt = 0
        for q in m["sites"]:
            if q.get("new"):
                continue
            if min(d2((q["x"], q["z"]), pp) for pp in path) <= q["r"] + 250:
                cnt += 1
        per.append((s["id"], e["tag"], road, cnt))
    out["per"] = per
    out["gap"] = empty_gap(m)
    out["bridge"] = bridge_check(m)
    out["mountain_roads"] = sum(1 for r in m["roads"] if mountain(m, r, regs_dwarf))
    out["conn_hits"] = connector_hits(m)
    out["unroutable"] = list(m.get("unroutable", []))
    out["res_hits"] = reserve_road_hits(m)
    return out


def starts_min_pair(m):
    st = m["starts"]
    return min(d2((a["x"], a["z"]), (b["x"], b["z"])) for i, a in enumerate(st) for b in st[i + 1:])


def exit_stats(m, key):
    """(mean, max, starts without a road path) of the start->nearest exit road distance for one exit set (_best0/_bestR)."""
    v = [s[key] for s in m["starts"] if s.get(key) is not None]
    return (sum(v) / len(v), max(v), len(m["starts"]) - len(v)) if v else (0.0, 0.0, len(m["starts"]))


def exit_road_info(m, a):
    """(max, mean) road distance start->nearest placed exit, (min, max) straight line to that exit, max distance original exit ->
    road network, number of exit connectors."""
    best = [s["_best"] for s in m["starts"] if s.get("_best")]
    rd = [b[2] for b in best]
    ln = [b[3] for b in best]
    net = a["net"]
    ed = [net.nearest((e["x"], e["z"]), 1e9)[1] for e in m["exits"] if not e.get("new")]
    return (max(rd), sum(rd) / len(rd), min(ln), max(ln), max(ed) if ed else 0.0,
            sum(1 for r in m["roads"] if r["id"].startswith("neu_exit_")))


def report(m, a, ref=None):
    print("=" * 78)
    print("%s  (Skalierung %.3f, Karte +-%d, %d Orte)" % (a["label"], m["scale"], m["ext"], len(m["sites"])))
    print("  Flaeche der Karte: %.1f Mio studs^2 (%.1f km^2 bei %.2f m/stud)" % ((2 * m["ext"]) ** 2 / 1e6,
          (2 * m["ext"] * STUD_M) ** 2 / 1e6, STUD_M))
    print("  Ueberlappungen (Footprint-Kreise Ort/Ort, Start/Ort, Exit/Ort): %d%s" % (len(a["overlaps"]),
          "" if not a["overlaps"] else " z.B. " + "; ".join("%s x %s" % t for t in a["overlaps"][:4])))
    print("  Ort in See/Krater/Lava: %d" % a["keepout_viol"])
    net = a["net"]
    print("  Strassen: %d Strecken, %.0f studs, %d Zusammenhangskomponenten (Hauptnetz %d von %d Punkten)" % (
        len(m["roads"]), a["road_len"], net.ncomp, net.comp_size[net.main], len(net.pts)))
    print("  Orte mit Strassenanschluss (<=160 studs): %d/%d; ohne: %s" % (len(a["att"]), len(m["sites"]),
          ", ".join("%s(%d)" % t for t in a["unattached"][:8]) or "-"))
    print("  Orte im Nebennetz (nicht erreichbar vom Hauptnetz): %d %s" % (len(a["unreach"]), ", ".join(a["unreach"][:6])))
    runs, bad, lp = a["bridge"]
    print("  Bruecken: %d (neu %d); Fluss-Kreuzungen ohne Bruecke: %d (%d Punkte); Strassenpunkte im See: %d; Bergstrassen: %d" % (
        len(m["bridges"]), sum(1 for b in m["bridges"] if b["new"]), runs, bad, lp, a["mountain_roads"]))
    print("  Kleinster Abstand Start-Start (Luftlinie): %.0f" % starts_min_pair(m))
    rows = a["rows"]
    mn_line = min(r[2] for r in rows)
    mn_road = min((r[3] for r in rows if r[3] is not None), default=None)
    print("  Start->Exit: kleinste Luftlinie %.0f (Regel >= %d: %s); kleinste Strassenstrecke %s" % (
        mn_line, EXIT_MIN_START, "OK" if mn_line >= EXIT_MIN_START else "VERLETZT", "%.0f" % mn_road if mn_road else "-"))
    best = [s["_best"] for s in m["starts"] if s.get("_best")]
    if best:
        rd = [b[2] for b in best]
        print("  Naechster Exit je Start entlang Strasse (+Luftlinie-Zubringer): min %.0f / Mittel %.0f / max %.0f studs = %.1f / %.1f / %.1f min" % (
            min(rd), sum(rd) / len(rd), max(rd), min(rd) / WALK / 60, sum(rd) / len(rd) / WALK / 60, max(rd) / WALK / 60))
    ri = exit_road_info(m, a)
    print("  START->NAECHSTER EXIT: Strasse max %.0f / Mittel %.0f studs (%.1f / %.1f min); Luftlinie zum Exit %.0f..%.0f (Fenster %d-%d); urspr. Exit -> Strasse max %.0f (Regel <= %d), Exit-Zubringer %d" % (
        ri[0], ri[1], ri[0] / WALK / 60, ri[1] / WALK / 60, ri[2], ri[3], AUTH_MIN, AUTH_MAX, ri[4], EXIT_ROAD_MAX, ri[5]))
    er = m.get("exit_repair")
    if er:
        print("    Exit-Reparatur: verschoben %s; Zubringer %s" % (er[0] or "-", er[1] or "-"))
    for key, lab in (("_best0", "6 urspruengliche Exits"), ("_bestR", "urspruengliche + %d simulierte Laufzeit-Exits" % len(a["added"]))):
        mean_, mx_, nn = exit_stats(m, key)
        print("  Start->naechster Exit [%s]: Mittel %.0f studs = %.1f min / laengster %.0f studs = %.1f min (Starts ohne Weg: %d)" % (
            lab, mean_, mean_ / WALK / 60, mx_, mx_ / WALK / 60, nn))
    print("  Zubringer-Strassen durch fremde Footprints: %d Treffer %s; nicht routbare Zubringer: %d %s" % (
        sum(h[2] for h in a["conn_hits"]), "; ".join("%s x %s (%d)" % h for h in a["conn_hits"][:5]),
        len(a["unroutable"]), ", ".join(a["unroutable"]) or "-"))
    inwin = [sum(1 for r in rows if r[0] == s["id"] and EXTRACT_MIN <= r[2] <= EXTRACT_MAX) for s in m["starts"]]
    print("  Starts mit >=2 gesetzten Exits im Fenster %d-%d: %d/12; RealmPlan.addExtraction setzt %d zusaetzliche Exits" % (
        EXTRACT_MIN, EXTRACT_MAX, sum(1 for c in inwin if c >= 2), len(a["added"])))
    sts = [(s["x"], s["z"]) for s in m["starts"]]
    print("  Reserven von Strassen durchquert (ausser eigener Zubringer): %d%s" % (len(a["res_hits"]),
          "" if not a["res_hits"] else " " + "; ".join("%s x %s (min %d)" % h for h in a["res_hits"][:5])))
    print("  Exits gesamt %d (davon authored neu %d), Abstand je Exit zum naechsten Start: %s" % (
        len(m["exits"]), sum(1 for e in m["exits"] if e.get("new")),
        ", ".join("%s %.0f%s" % (e["tag"], min(d2((e["x"], e["z"]), q) for q in sts), "*" if e.get("new") else "") for e in m["exits"])))
    print("    kleinster Abstand Exit->Start aller gesetzten Exits: %.0f (Regel >= %d)" % (
        min(d2((e["x"], e["z"]), q) for e in m["exits"] for q in sts), EXIT_MIN_START))
    miss = [s["id"] for s, c in zip(m["starts"], [sum(1 for r in rows if r[0] == s["id"] and AUTH_MIN <= r[2] <= AUTH_MAX) for s in m["starts"]]) if c < 2]
    print("    Starts ohne 2 gesetzte Exits im Fenster %d-%d: %d %s" % (AUTH_MIN, AUTH_MAX, len(miss), ", ".join(miss) or "-"))
    if a["added"]:
        dd = [min(d2(p, q) for q in sts) for p, _ in a["added"]]
        bad_n = sum(1 for x in dd if x < EXIT_MIN_START)
        print("    zur Laufzeit zusaetzliche Exits (NAEHERUNG von RealmPlan.addExtraction, ohne Gelaende-/Begehbarkeitspruefung, Ringe %s, Abstand %d, Rand %d): %d; Abstand zum naechsten Start min %.0f / Mittel %.0f; unter %d: %d (Code prueft nur >= %d)" % (
            "/".join("%d" % r for r in EXTRACT_RINGS), EXTRACT_SPACING, EXTRACT_MARGIN, len(dd), min(dd), sum(dd) / len(dd),
            EXIT_MIN_START, bad_n, EXTRACT_MIN / 2))
    else:
        print("    zur Laufzeit zusaetzliche Exits (Naeherung von RealmPlan.addExtraction): 0")
    pc = [p for p in a["per"] if p[1]]
    if pc:
        cs = [p[3] for p in pc]
        print("  Orte entlang der Route Start->naechster Exit (Korridor: Footprint+250): min %d / Mittel %.1f / max %d; je 1000 studs %.2f" % (
            min(cs), sum(cs) / len(cs), max(cs), sum(p[3] for p in pc) / (sum(p[2] for p in pc) / 1000.0)))
    g, gp = a["gap"]
    print("  Groesste Leerstelle (freier Radius bis zum naechsten Footprint-Rand): %.0f studs bei (%.0f, %.0f) = %.0f s Gehzeit" % (
        g, gp[0], gp[1], g / WALK))
    pr = list(a["pair"].values())
    print("  Mittlere Strassenstrecke zwischen allen verbundenen Ort-Paaren: %.0f studs (%d Paare)" % (sum(pr) / len(pr), len(pr)))
    if ref:
        common = [k for k in a["pair"] if k in ref["pair"]]
        r1 = sum(a["pair"][k] for k in common) / sum(ref["pair"][k] for k in common)
        lin = 0.0
        sa = {s["id"]: s for s in m["sites"]}
        print("  Vergleich gleiche Paare (%d): Strassenweg Kompakt/Aktuell = %.3f -> %.0f%% kuerzer" % (len(common), r1, (1 - r1) * 100))
        print("  GEHWEG-ERSPARNIS (a) Ort-zu-Ort entlang Strassen, gleiche Paare: Mittel %.0f -> %.0f studs (%.0f%% kuerzer), Maximum %.0f -> %.0f" % (
            sum(ref["pair"][k] for k in common) / len(common), sum(a["pair"][k] for k in common) / len(common), (1 - r1) * 100,
            max(ref["pair"][k] for k in common), max(a["pair"][k] for k in common)))
        for key, lab in (("_best0", "urspruengliche Exits"), ("_bestR", "urspruengliche + simulierte Laufzeit-Exits")):
            c_, b_ = exit_stats(ref["_m"], key), exit_stats(m, key)
            print("  GEHWEG-ERSPARNIS (b) Start->naechster Exit entlang Strasse, gleiche Exit-Basis (%s): Aktuell Mittel %.0f / laengster %.0f; Kompakt Mittel %.0f (%.0f%% kuerzer) / laengster %.0f (%.0f%% kuerzer)" % (
                lab, c_[0], c_[1], b_[0], (1 - b_[0] / c_[0]) * 100, b_[1], (1 - b_[1] / c_[1]) * 100))
        print("  Flaechenverhaeltnis Kompakt/Aktuell: %.3f (Kante %.3f)" % ((m["ext"] / ref["_m"]["ext"]) ** 2, m["ext"] / ref["_m"]["ext"]))
        print("  Seitenlaenge: %.0f -> %.0f studs = %.2f -> %.2f km; Randzeit %.1f -> %.1f min bei %.0f studs/s" % (
            2 * ref["_m"]["ext"], 2 * m["ext"], 2 * ref["_m"]["ext"] * STUD_M / 1000, 2 * m["ext"] * STUD_M / 1000,
            2 * ref["_m"]["ext"] / WALK / 60, 2 * m["ext"] / WALK / 60, WALK))


# ----------------------------------------------------------------------------- drawing

COL = dict(
    sea="#6f8ea8", bg="#f4efe3", frame="#2e2a24", ink="#1f1b16",
    reg_human="#efe6c6", reg_elf="#d8e8c8", reg_dwarf="#dfd9d3", reg_orc="#e6cfc0", reg_front="#d7bba0", reg_moor="#c9cdb3",
    fp_human="#d9c375", fp_elf="#8fc474", fp_dwarf="#a89a8c", fp_orc="#c88868", fp_bandit="#b5a3cf",
    lake="#7bb0d8", river="#5f9bd1", lava="#e0501c", crater="#8a2a10", volc="#d99a74",
    road_main="#8c6a33", road_side="#a98a50", road_path="#bca77a", road_mtn="#5b3d22", road_new="#c2185b",
    bridge="#ffffff", bridge_new="#ffd24a", start="#1f9d3a", exit="#d62828", ring="#e8888a",
    reserve="#c9a0e0", reserve_line="#6a2c91", water="#7bb0d8",
)
RACE_REG = {"human": "reg_human", "elf": "reg_elf", "dwarf": "reg_dwarf", "orc": "reg_orc"}


def fp_col(s):
    if s["new"]:
        return COL["reserve"]
    return COL.get("fp_" + (s["race"] or "bandit"), COL["fp_bandit"])


def draw_map(cv, m, a, ox, oy, regs_dwarf, big):
    """x east, y = -z north up; (ox, oy) is the canvas position of the world centre."""
    def T(p):
        return (ox + p[0], oy - p[1])
    ext = m["ext"]
    cv.rect(COL["frame"], ox, oy, 2 * ext + 90, 2 * ext + 90)
    cv.rect(COL["bg"], ox, oy, 2 * ext, 2 * ext)
    for r in m["regions"]:
        if r["kind"] == "realm":
            col = COL[RACE_REG[r["race"]]]
        elif r["id"] == "moor":
            col = COL["reg_moor"]
        else:
            continue
        cv.poly(col, [T(q) for q in r["poly"]])
    for r in m["regions"]:
        if r["id"] == "front":
            cv.line(COL["reg_front"], [T(q) for q in r["line"]], r["width"], joints=True)
    # clip the front belt to the map frame by painting a frame ring (outside the map)
    v = m["volcano"]
    cv.circle(COL["volc"], T((v["x"], v["z"])), v["r"] * 0.5 if m["scale"] != 1.0 else v["r"] * 0.5, 60)
    for lk in m["lakes"]:
        cv.poly(COL["lake"], [T((lk["x"] + lk["rx"] * math.cos(t * math.pi / 30), lk["z"] + lk["rz"] * math.sin(t * math.pi / 30))) for t in range(60)])
    # footprints (estimates) under roads
    for s in m["sites"]:
        cv.circle(COL["frame"] if not s["new"] else COL["reserve_line"], T((s["x"], s["z"])), s["r"] + 10, 40)
        c = fp_col(s)
        if s["type"] == "water_city":
            c = "#9bc9ea"
        cv.circle(c, T((s["x"], s["z"])), s["r"] - 4, 40)
    for rv in m["rivers"]:
        cv.line(COL["river"], [T(q) for q in rv["pts"]], max(rv["width"], 40), joints=False)
    for lv in m["lava"]:
        cv.line(COL["lava"], [T(q) for q in lv["pts"]], max(lv["width"], 60), joints=False)
    cv.circle(COL["crater"], T((v["x"], v["z"])), v["crater"], 40)
    # roads
    for r in m["roads"]:
        if r["new"]:
            col, w = COL["road_new"], 46
        elif mountain(m, r, regs_dwarf):
            col, w = COL["road_mtn"], 38
        else:
            col, w = COL["road_" + r["kind"]], {"main": 46, "side": 34, "path": 22}[r["kind"]]
        cv.line(col, [T(q) for q in r["pts"]], w, joints=False)
    for b in m["bridges"]:
        cv.line(COL["frame"], [T(b["a"]), T(b["b"])], 130, joints=False)
        cv.line(COL["bridge_new"] if b["new"] else COL["bridge"], [T(b["a"]), T(b["b"])], 90, joints=False)
    cv.rect(COL["sea"], ox, oy - (ext + 300), 2 * ext + 1200, 600)
    cv.rect(COL["sea"], ox, oy + (ext + 300), 2 * ext + 1200, 600)
    cv.rect(COL["sea"], ox - (ext + 300), oy, 600, 2 * ext + 1200)
    cv.rect(COL["sea"], ox + (ext + 300), oy, 600, 2 * ext + 1200)
    # site centres and labels
    for s in m["sites"]:
        c = T((s["x"], s["z"]))
        if s["type"] in ("fortress", "fortress2"):
            cv.rect(COL["ink"], c[0], c[1], 90, 90)
        elif s["type"] in ("village", "burnt_village", "water_city", "harbour"):
            cv.circle(COL["ink"], c, 48, 16)
        elif s["kind"] == "camp":
            cv.circle(COL["ink"], c, 24, 10)
        else:
            cv.rect(COL["ink"], c[0], c[1], 40, 40, 45)
    ex = m["ext"]
    if big:
        for st in m["starts"]:
            c = T((st["x"], st["z"]))
            ring = [T((st["x"] + EXIT_MIN_START * math.cos(t * math.pi / 36), st["z"] + EXIT_MIN_START * math.sin(t * math.pi / 36))) for t in range(73)]
            cv.line(COL["ring"], ring, 9, joints=False)
    for st in m["starts"]:
        c = T((st["x"], st["z"]))
        cv.circle(COL["frame"], c, 96, 20)
        cv.circle(COL["start"], c, 76, 20)
    for e in m["exits"]:
        c = T((e["x"], e["z"]))
        cv.poly(COL["frame"], [(c[0], c[1] + 120), (c[0] + 105, c[1]), (c[0], c[1] - 120), (c[0] - 105, c[1])])
        cv.poly(COL["exit"], [(c[0], c[1] + 96), (c[0] + 82, c[1]), (c[0], c[1] - 96), (c[0] - 82, c[1])])
    # labels
    sz = 118 if big else 130
    for s in m["sites"]:
        c = T((s["x"], s["z"]))
        if s["kind"] == "camp":
            continue
        if s["type"] in ("fortress", "fortress2", "water_city"):
            cv.text(s["name"] + (" ~" if s["est"] else ""), c[0], c[1] - s["r"] - 70, sz * 1.15, COL["ink"])
        elif s["type"] in ("village", "burnt_village", "harbour"):
            cv.text(s["name"], c[0], c[1] - s["r"] - 50 if s["type"] != "harbour" else c[1] - s["r"] - 60, sz * 0.9, COL["ink"])
        elif big:
            cv.text(s["name"], c[0], c[1] - 70, sz * 0.62, "#4a4338")
    for st in m["starts"]:
        c = T((st["x"], st["z"]))
        cv.text(st["id"].replace("start_", "S"), c[0], c[1], sz * 0.75, "#ffffff")
    for e in m["exits"]:
        c = T((e["x"], e["z"]))
        cv.text(e["tag"] + " " + e["name"], c[0], c[1] - 230, sz * 0.9, "#8a0f0f")
    for r in m["regions"]:
        if r["kind"] == "realm":
            cx = sum(q[0] for q in r["poly"]) / len(r["poly"])
            cz = sum(q[1] for q in r["poly"]) / len(r["poly"])
            c = T((cx, cz))
            cv.text(r["name"].upper(), c[0], c[1], sz * 2.0, "#b3ab9a")


def legend(cv, x, y, size):
    items = [("Start (S1-S12) + Ring %d studs" % EXIT_MIN_START, COL["start"]), ("Exit (E1-E6 gesetzt, E7+ authored neu)", COL["exit"]),
             ("Hauptstrasse / Nebenstrasse / Pfad", COL["road_main"]), ("Bergstrasse (Zwergengebirge/steil)", COL["road_mtn"]),
             ("Bruecke (weiss), neu vorgeschlagen (gelb)", COL["bridge"]), ("neue Verbindung (Vorschlag)", COL["road_new"]),
             ("Footprint (~ Schaetzung, Planradius)", COL["fp_human"]), ("Reservierte Flaeche (Vorschlag)", COL["reserve"]),
             ("See / Fluss", COL["lake"]), ("Lava / Krater", COL["lava"])]
    for i, (t, c) in enumerate(items):
        yy = y - i * size * 1.7
        cv.rect(COL["frame"], x, yy, size * 1.5 + 12, size * 1.1 + 12)
        cv.rect(c, x, yy, size * 1.5, size * 1.1)
        cv.text(t, x + size * 1.3, yy, size, COL["ink"], align="LEFT")


def stat_lines(m, a, ref=None):
    runs, bad, lp = a["bridge"]
    g, gp = a["gap"]
    o, r = exit_stats(m, "_best0"), exit_stats(m, "_bestR")
    ri = exit_road_info(m, a)
    L = ["Kantenlaenge %d studs (%.2f km), Flaeche %.1f Mio studs^2, Massstab %.3f" % (
            2 * m["ext"], 2 * m["ext"] * STUD_M / 1000, (2 * m["ext"]) ** 2 / 1e6, m["scale"]),
         "Orte %d, Strassen %.0f studs, Bruecken %d, Ueberlappungen %d, Zubringer-Treffer %d, nicht routbar %d" % (
             len(m["sites"]), a["road_len"], len(m["bridges"]), len(a["overlaps"]), sum(h[2] for h in a["conn_hits"]), len(a["unroutable"])),
         "Start->naechster Exit (Strasse), 6 urspr. Exits: Mittel %.0f / max %.0f studs = %.1f / %.1f min" % (
             o[0], o[1], o[0] / WALK / 60, o[1] / WALK / 60),
         "dito urspr. + %d simulierte Laufzeit-Exits: Mittel %.0f / max %.0f studs = %.1f / %.1f min; groesste Leerstelle %.0f" % (
             len(a["added"]), r[0], r[1], r[0] / WALK / 60, r[1] / WALK / 60, g),
         "Start->naechster gesetzter Exit: Strasse max %.0f / Mittel %.0f studs (%.1f / %.1f min); Luftlinie %.0f-%.0f (Fenster %d-%d); Exit->Strasse max %.0f" % (
             ri[0], ri[1], ri[0] / WALK / 60, ri[1] / WALK / 60, ri[2], ri[3], AUTH_MIN, AUTH_MAX, ri[4])]
    return L


def render_all(cur, cmp_, acur, acmp, regs_cur, regs_cmp, outdir, px_side, px_big):
    os.makedirs(outdir, exist_ok=True)
    # side by side: same scale (1 stud = same canvas unit); every position derived from the two extents
    ec, ek = cur["ext"], cmp_["ext"]
    cv = SP.Canvas()
    cv.rect("#ffffff", 0, 0, 80000, 60000)
    oxc = -(ec + 600.0)
    oxk = oxc + ec + ek + 1800.0
    draw_map(cv, cur, acur, oxc, 0, regs_cur, False)
    draw_map(cv, cmp_, acmp, oxk, 0, regs_cmp, False)
    cv.text("AKTUELL (%d x %d studs, Massstab 1.000)" % (2 * ec, 2 * ec), oxc, ec + 1100, 380, COL["ink"])
    cv.text("KOMPAKT (%d x %d studs, Massstab %.3f, Flaeche %.0f%%)" % (2 * ek, 2 * ek, cmp_["scale"], 100 * (ek / ec) ** 2), oxk, ek + 1000, 380, COL["ink"])
    sl, sk = stat_lines(cur, acur), stat_lines(cmp_, acmp)
    for i, t in enumerate(sl):
        cv.text(t, oxc, -ec - 700 - i * 230, 150, COL["ink"])
    for i, t in enumerate(sk):
        cv.text(t, oxk, -ek - 700 - i * 230, 150, COL["ink"])
    b1 = (oxc - ec - 800, -ec - 700 - len(sl) * 230 - 300, oxk + ek + 900, ec + 2000)
    SP.render(cv, b1, os.path.join(outdir, "weltkarte-vergleich.png"), px_side)
    cv2 = SP.Canvas()
    e = cmp_["ext"]
    cv2.rect("#ffffff", 0, 0, 40000, 40000)
    draw_map(cv2, cmp_, acmp, 0, 0, regs_cmp, True)
    cv2.text("KOMPAKTE WELTKARTE (Planung, Schaetzung ~, Massstab %.3f)" % cmp_["scale"], 0, e + 1000, 300, COL["ink"])
    sl2 = stat_lines(cmp_, acmp)
    for i, t in enumerate(sl2):
        cv2.text(t, 0, -e - 900 - i * 200, 120, COL["ink"])
    legend(cv2, e + 900, e - 200, 90)
    SP.render(cv2, (-e - 700, -e - 900 - len(sl2) * 200 - 300, e + 4900, e + 1400), os.path.join(outdir, "weltkarte-kompakt.png"), px_big)


# ----------------------------------------------------------------------------- main


def main(argv):
    pos = [x for x in argv if not x.startswith("--")]
    opt = {}
    for i, x in enumerate(argv):
        if x in ("--out", "--scale", "--px"):
            opt[x] = argv[i + 1]
            if argv[i + 1] in pos:
                pos.remove(argv[i + 1])
    if not pos:
        sys.exit("Aufruf: compact_world_map.py WORLD_JSON [--out DIR] [--scale 0.837] [--fast] [--check-only] [--px N]")
    d = load_world(pos[0])
    f = float(opt.get("--scale", math.sqrt(0.70)))
    out = opt.get("--out", os.path.join(os.path.dirname(HERE), "..", "assets", "previews", "world"))
    out = os.path.normpath(os.path.join(HERE, "..", "..", "assets", "previews", "world")) if "--out" not in opt else opt["--out"]
    R, src = plan_radii("--fast" in argv)
    print("Footprint-Radien (Schaetzung ~): %s" % src)
    print("  Burg+Dorf %.0f, Kirchdorf %.0f, Elbendorf %.0f, Orklager %.0f, Orkfestung %.0f, Zwergenfestung %.0f" % (
        R["burg_dorf"], R["kirchdorf"], R["elbendorf"], R["orklager"], R["orc_fort"], R["dwarf_fort"]))
    print("  geschaetzt (~): Elfenburg=Elbendorf-Radius, Zwergendorf 240, Brandruine 200, Lager 60, Besonderes 40, Wasserstadt 300, Hafen 150")
    cur = current_model(d, R)
    cmp_ = compact_model(cur, f, R)
    dw_c = [q for r in d["regions"] if r["id"] == "dwarf" for q in [r["polygon"]]][0]
    regs_cur = [tuple(q) for q in dw_c]
    regs_cmp = [(q[0] * f, q[1] * f) for q in dw_c]
    acur = analyse(cur, regs_cur, "AKTUELL")
    acmp = analyse(cmp_, regs_cmp, "KOMPAKT")
    acur["_m"] = cur
    report(cur, acur)
    report(cmp_, acmp, acur)
    print("=" * 78)
    print("Neue Reserveflaechen (Vorschlag): " + "; ".join("%s (%.0f, %.0f) r~%.0f" % (s["name"], s["x"], s["z"], s["r"]) for s in cmp_["sites"] if s["new"]))
    mv = [(s0["name"], d2((s0["x"] * f, s0["z"] * f), (s1["x"], s1["z"]))) for s0, s1 in zip(cur["sites"], cmp_["sites"])]
    mv.sort(key=lambda t: -t[1])
    print("Verschiebung durch Entzerrung (gegen reine Skalierung): groesste %s; Orte > 50 studs: %d" % (
        ", ".join("%s %.0f" % t for t in mv[:3]), sum(1 for t in mv if t[1] > 50)))
    if "--check-only" in argv or not SP.HAVE_BPY:
        if not SP.HAVE_BPY and "--check-only" not in argv:
            print("Hinweis: kein Blender (bpy) - nur Pruefungen, keine PNGs.")
        return
    render_all(cur, cmp_, acur, acmp, regs_cur, regs_cmp, out, int(opt.get("--px", 7000)), 5200)
    print("PNG: %s" % out)


if __name__ == "__main__":
    main(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:])
