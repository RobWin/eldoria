#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Re-arranges the small "Vier Reiche" map into a 2x2 layout (2D data only, no heightmap, no Studio, no upload).

  py -I tools/design/layout_2x2.py            # build docs/maps/layout2x2/world.json and run all checks (exit code != 0 on a failure)
  py -I tools/design/layout_2x2.py --check    # build in memory, run the checks, write nothing

Input  (never edited): docs/maps/masterplan/base/world.json + docs/maps/masterplan/overlay.json (merged by masterplan.Plan).
Output: docs/maps/layout2x2/world.json (schema of the base file plus the merged overlay content and the new geography).
Layout: dwarves NW, orcs NE (volcano at the north edge), humans SW, elves SE, war zone "Grenzbrand" in the middle, sea all around.
Coordinates: studs, x east, z south (z negative = north), origin = map centre, 13312 studs wide.
Standard library only, deterministic (fixed seeds).  Dry-footpath and slope checks are NOT run (no heightmap).
"""
import heapq
import itertools
import json
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import masterplan as MP  # noqa: E402  (Plan merge, geometry helpers, rule constants)

ROOT = os.path.dirname(os.path.dirname(HERE))
OUT_DIR = os.path.join(ROOT, "docs", "maps", "layout2x2")
OUT_FILE = os.path.join(OUT_DIR, "world.json")
EXT = 6656.0
RES = 50.0
NG = int(math.ceil(2 * EXT / RES))
SEED = 20261229
REALMS = ("elf", "human", "dwarf", "orc")
SECTOR = {"elf": (0, 90), "human": (90, 180), "dwarf": (180, 270), "orc": (270, 360)}  # angle: 0 east, 90 south, 180 west, 270 north
CODE = {"elf": 1, "human": 2, "dwarf": 3, "orc": 4, "war": 5}
WATER_SITES = ("res_wasserstadt", "res_hafen_spiegelsee", "res_hafen_weidensee")
CAP_ROUTE = 4000.0
CAMPS = []  # camp positions (set by build) - starts want >= 2 within 900 studs
START_GAP, EXIT_GAP = 1100.0, 520.0
START_THIN, EXIT_THIN = 80.0, 60.0  # candidate thinning (studs)
SEARCH_SEEDS = tuple(range(1, 41))  # fixed order, the first seed with a complete solution wins
SEARCH_STEPS = 40000  # annealing steps per seed
STARTS_PER_REALM = 4
EXIT_TOTAL = 30
EXIT_REALM_MIN, EXIT_REALM_MAX = 7, 8  # exits per realm
K_BASE, K_HOST = 3, 4  # road graph: nearest valid neighbours per node (sparse net = routes pass more sites)
DECK_Y = 18.0
MINOR_KINDS = ("camp", "burnt", "surprise", "reserve")  # sites that may lack a built trail
MERGE_GAP = 6.0  # road vertices closer than this become one junction
NOTE_NOT_RUN = "Dry-footpath checks and slope checks were NOT run (no heightmap for this layout)."

dist, seg_dist, in_poly, dense, locate, polyline_length = MP.dist, MP.seg_dist, MP.in_poly, MP.dense, MP.locate, MP.polyline_length


def rnd(v):
    return round(v, 1)


# ----------------------------------------------------------------------------- geography
def smooth(rng, comps):
    """Periodic smooth noise of the angle (degrees): sum of sines, comps = [(amplitude, frequency)]."""
    parts = [(a, k, rng.uniform(0, 2 * math.pi)) for a, k in comps]
    return lambda th: sum(a * math.sin(k * math.radians(th) + ph) for a, k, ph in parts)


class Geo:
    """Coast, war zone, realm polygons, borders, chains, rivers, lakes, volcano, lava and islets."""

    def __init__(self, plan):
        rng = random.Random(SEED)
        self.rng = rng
        self.plan = plan
        w = plan.world
        # coast: rounded square with noise and bays
        n_c = smooth(rng, [(0.05, 3), (0.045, 5), (0.035, 8), (0.025, 13), (0.015, 21)])
        bays = [(158, 5, 0.17), (203, 6, 0.15), (236, 4, 0.12), (338, 5, 0.17), (12, 4, 0.15), (47, 5, 0.18), (82, 6, 0.16), (121, 5, 0.19), (265, 5, 0.13)]
        self.coast_r = []
        for d in range(360):
            c, s = math.cos(math.radians(d)), math.sin(math.radians(d))
            rho = 5450.0 / ((c ** 4 + s ** 4) ** 0.25)
            f = 1.0 + n_c(d)
            for bc, bw, bd in bays:
                dd = min(abs(d - bc), 360 - abs(d - bc))
                f -= bd * math.exp(-(dd / bw) ** 2)
            r = rho * f
            lim = 6330.0 / max(abs(c), abs(s))
            self.coast_r.append(min(r, lim))
        n_w = smooth(rng, [(0.10, 2), (0.07, 3), (0.06, 5)])
        self.war_r = [1380.0 * (1.0 + n_w(5 * i)) * (1.0 + 0.12 * math.cos(math.radians(5 * i) * 2)) for i in range(72)]
        self.coast = [self.coast_pt(d) for d in range(360)]
        self.war = [self.war_pt(5 * i) for i in range(72)]
        # shared border lines between the realms (from the war zone to the coast)
        self.border = {}
        for k in (0, 90, 180, 270):
            nz = smooth(rng, [(1.0, 2), (0.6, 5)])
            a, b = self.war_pt(k), self.coast_pt(k)
            L = dist(a, b)
            nx, nzv = -(b[1] - a[1]) / L, (b[0] - a[0]) / L
            m = max(6, int(L // 170))
            pts = [a]
            for i in range(1, m):
                f = i / m
                j = 330.0 * math.sin(math.pi * f) * nz(k + 200 * f) / 1.4
                pts.append((rnd(a[0] + (b[0] - a[0]) * f + nx * j), rnd(a[1] + (b[1] - a[1]) * f + nzv * j)))
            pts.append(b)
            self.border[k] = pts
        self.poly = {}
        for realm, (a, b) in SECTOR.items():
            ba, bb = self.border[a % 360], self.border[b % 360]
            pts = list(ba) + [self.coast_pt(t % 360) for t in range(a + 1, b)] + list(reversed(bb)) + [self.war_pt(t % 360) for t in range(b - 5, a, -5)]
            self.poly[realm] = [tuple(p) for p in pts]
        # raster of labels (realm code, 0 = sea) and lakes
        self.labels = bytearray(NG * NG)
        for realm in REALMS:
            raster(self.poly[realm], CODE[realm], self.labels)
        raster(self.war, CODE["war"], self.labels)
        self.build_lakes()
        self.build_chains()
        self.build_rivers()
        self.build_volcano(w)
        self.build_islets()
        self.build_fields()

    # ---- polar helpers
    def coast_pt(self, d):
        r = self.R(d)
        return (rnd(r * math.cos(math.radians(d))), rnd(r * math.sin(math.radians(d))))

    def war_pt(self, d):
        r = self.W(d)
        return (rnd(r * math.cos(math.radians(d))), rnd(r * math.sin(math.radians(d))))

    def R(self, d):
        d %= 360
        i = int(d)
        f = d - i
        return self.coast_r[i] * (1 - f) + self.coast_r[(i + 1) % 360] * f

    def W(self, d):
        d %= 360
        i = int(d // 5)
        f = (d - 5 * i) / 5.0
        return self.war_r[i] * (1 - f) + self.war_r[(i + 1) % 72] * f

    def polar(self, d, f, lo=260.0, hi=300.0):
        """Point at angle d (degrees) and radial fraction f (0 = war zone side, 1 = coast side)."""
        w, r = self.W(d), self.R(d)
        rad = w + lo + f * (r - w - lo - hi)
        return (rnd(rad * math.cos(math.radians(d))), rnd(rad * math.sin(math.radians(d))))

    def label(self, x, z):
        c, r = int((x + EXT) // RES), int((z + EXT) // RES)
        if c < 0 or r < 0 or c >= NG or r >= NG:
            return 0
        return self.labels[r * NG + c]

    def in_lake(self, x, z, pad=0.0):
        for lk in self.lakes:
            if ((x - lk["x"]) / (lk["rx"] + pad)) ** 2 + ((z - lk["z"]) / (lk["rz"] + pad)) ** 2 < 1.0:
                return True
        return False

    def land(self, x, z, pad=0.0):
        return self.label(x, z) > 0 and not self.in_lake(x, z, pad)

    def realm_at(self, x, z):
        k = self.label(x, z)
        for name, code in CODE.items():
            if code == k:
                return name
        return None

    # ---- lakes, rivers
    def build_lakes(self):
        spec = [("lake_spiegelsee", "Spiegelsee", 128, 0.50, 707.2, 457.6), ("lake_weidensee", "Weidensee", 103, 0.62, 582.4, 374.4),
                ("lake_mondsee", "Mondsee", 48, 0.55, 640.0, 420.0), ("lake_kristallsee", "Kristallsee", 207, 0.50, 520.0, 340.0)]
        self.lakes = []
        for lid, name, d, f, rx, rz in spec:
            x, z = self.polar(d, f, lo=500, hi=700)
            self.lakes.append(dict(id=lid, name=name, x=x, z=z, rx=rx, rz=rz))
        self.lake = {lk["id"]: lk for lk in self.lakes}

    def meander(self, a, b, amp, ph, step=90.0):
        L = dist(a, b)
        m = max(4, int(L // step))
        nx, nz = -(b[1] - a[1]) / L, (b[0] - a[0]) / L
        pts = []
        for i in range(m + 1):
            f = i / m
            j = amp * math.sin(f * math.pi * 3.2 + ph) * min(1.0, 4 * f, 4 * (1 - f)) + 0.5 * amp * math.sin(f * 17 + ph) * min(1.0, 6 * f, 6 * (1 - f))
            pts.append((rnd(a[0] + (b[0] - a[0]) * f + nx * j), rnd(a[1] + (b[1] - a[1]) * f + nz * j)))
        return pts

    def build_rivers(self):
        lk = self.lake
        c = lambda d: self.coast_pt(d)  # noqa: E731
        def inside(p):
            n = math.hypot(p[0], p[1])
            return (rnd(p[0] * (n - 40) / n), rnd(p[1] * (n - 40) / n))  # the mouth reaches the shore

        def spring(p):  # a river rises in the mountains: snap the start to the nearest chain line
            best = None
            for ch in self.chains:
                for q in dense([tuple(t) for t in ch["points"]], 40.0):
                    if not self.land(q[0], q[1], 120.0):
                        continue
                    if best is None or dist(p, q) < best[0]:
                        best = (dist(p, q), q)
            return (rnd(best[1][0]), rnd(best[1][1])) if best else p
        spec = [("river_kaltwasser", "Kaltwasser", spring(self.polar(232, 0.55)), inside(c(192)), 56.0, 130),
                ("river_eisbach", "Eisbach", spring(self.polar(262, 0.5)), inside(c(268)), 48.0, 110),
                ("river_silberbach", "Silberbach", spring(self.polar(166, 0.35)), (lk["lake_spiegelsee"]["x"], lk["lake_spiegelsee"]["z"]), 48.0, 120),
                ("river_weidenbach", "Weidenbach", spring(self.polar(112, 0.2)), (lk["lake_weidensee"]["x"], lk["lake_weidensee"]["z"]), 48.0, 110),
                ("river_mondbach", "Mondbach", spring(self.polar(14, 0.4)), (lk["lake_mondsee"]["x"], lk["lake_mondsee"]["z"]), 56.0, 130),
                ("river_silberquell", "Silberquell", (lk["lake_mondsee"]["x"], lk["lake_mondsee"]["z"]), inside(c(74)), 56.0, 130),
                ("river_schwarzwasser", "Schwarzwasser", spring(self.polar(343, 0.3)), inside(c(352)), 48.0, 100)]
        self.rivers = []
        for i, (rid, name, a, b, wd, amp) in enumerate(spec):
            pts = self.meander(a, b, amp, 1.3 * i)
            self.rivers.append(dict(id=rid, name=name, width=wd, points=[list(p) for p in pts]))

    # ---- chains (mountain walls) with passes
    def build_chains(self):
        spec = [("chain_dwarf_human", "Nebelkamm", 180, (0.34, 0.74), (260, 300)), ("chain_dwarf_orc", "Eisgrat", 270, (0.30, 0.70), (280, 240)),
                ("chain_orc_elf", "Aschenwall Ost", 0, (0.36, 0.76), (300, 260)), ("chain_elf_human", "Silberkamm Sued", 90, (0.32, 0.72), (260, 300))]
        self.chains = []
        for cid, name, k, fr, pw in spec:
            pts = self.border[k]
            lo = next(i for i, p in enumerate(pts) if dist(p, pts[0]) > 330)
            line = pts[lo:-2]
            self.chains.append(self.chain_from(cid, name, line, fr, pw, 60))
        # inner range of the dwarf realm (snow mountains): an arc
        arc = [self.polar(d, 0.5) for d in range(193, 262, 4)]
        self.chains.append(self.chain_from("chain_dwarf_kamm", "Frostspitzen", arc, (0.30, 0.68), (240, 220), 60))
        self.chain = {c["id"]: c for c in self.chains}

    def chain_from(self, cid, name, line, fr, pw, width):
        pts = [list(p) for p in dense(line, 60.0)]
        pts = [[rnd(p[0]), rnd(p[1])] for p in pts]
        total = polyline_length([tuple(p) for p in pts])
        passes = []
        for f, w in zip(fr, pw):
            target, acc = f * total, 0.0
            for a, b in zip(pts, pts[1:]):
                L = dist(a, b)
                if acc + L >= target:
                    t = (target - acc) / L
                    passes.append(dict(x=rnd(a[0] + (b[0] - a[0]) * t), z=rnd(a[1] + (b[1] - a[1]) * t), width=w))
                    break
                acc += L
        return dict(id=cid, name=name, width=width, points=pts, passes=passes)

    # ---- volcano and lava
    def build_volcano(self, w):
        old = self.plan.regions["volcano"]
        d = 292.0
        r = self.R(d) - 1150.0
        x, z = rnd(r * math.cos(math.radians(d))), rnd(r * math.sin(math.radians(d)))
        self.vol = dict(old, x=x, z=z, radius=1400.0)
        self.vol_delta = (x - old["x"], z - old["z"])
        dx, dz = self.vol_delta
        lava = []
        for lv in w["lava"]:
            if lv.get("kind") == "stream":
                pts, acc = [], 0.0
                src = [tuple(p) for p in lv["points"]]
                for i, p in enumerate(src):
                    if i and acc + dist(src[i - 1], p) > 1900.0:
                        break
                    acc += dist(src[i - 1], p) if i else 0.0
                    pts.append([rnd(p[0] + dx), rnd(p[1] + dz)])
                lava.append(dict(lv, points=pts))
            else:
                lava.append(dict(lv, x=x, z=z))
        self.lava = lava

    def build_islets(self):
        rng = random.Random(SEED + 1)
        spec = [(15, 650, 330), (40, 800, 220), (68, 700, 180), (88, 900, 300), (112, 650, 240), (140, 720, 200), (168, 800, 260), (196, 700, 190),
                (222, 900, 280), (247, 650, 230), (300, 800, 250), (322, 700, 200), (350, 850, 260)]
        self.islets = []
        for i, (d, off, rad) in enumerate(spec):
            dd = d + rng.uniform(-3, 3)
            r = self.R(dd) + off
            cx, cz = r * math.cos(math.radians(dd)), r * math.sin(math.radians(dd))
            lim = EXT - rad * 1.25 - 60
            cx, cz = max(-lim, min(lim, cx)), max(-lim, min(lim, cz))
            poly = []
            for k in range(14):
                a = 2 * math.pi * k / 14
                rr = rad * (0.75 + 0.3 * rng.random())
                poly.append([rnd(cx + rr * math.cos(a)), rnd(cz + rr * math.sin(a))])
            self.islets.append(dict(id="islet_%02d" % (i + 1), x=rnd(cx), z=rnd(cz), radius=rad, polygon=poly))

    # ---- obstacle point fields for the site relaxation
    def build_fields(self):
        pts = []  # (x, z, clearance)
        for rv in self.rivers:
            for p in dense([tuple(q) for q in rv["points"]], 45.0):
                pts.append((p[0], p[1], rv["width"] / 2 + 25))
        for ch in self.chains:
            for seg in MP.chain_segments(ch):
                for p in dense(seg, 45.0):
                    pts.append((p[0], p[1], ch["width"] / 2 + 35))
            for ps in ch["passes"]:
                pts.append((ps["x"], ps["z"], ps["width"] / 2 + 60))
        for lv in self.lava:
            if lv.get("kind") == "stream":
                for p in dense([tuple(q) for q in lv["points"]], 45.0):
                    pts.append((p[0], p[1], lv["width"] / 2 + 45))
        self.field = {}
        for x, z, c in pts:
            self.field.setdefault((int(x // 400), int(z // 400)), []).append((x, z, c))

    def push_from_fields(self, x, z, r):
        """Vector that moves a circle (x, z, r) out of rivers, chains, passes, lava and the volcano core; None when free."""
        gx, gz = int(x // 400), int(z // 400)
        vx = vz = 0.0
        hit = False
        for a in (gx - 1, gx, gx + 1):
            for b in (gz - 1, gz, gz + 1):
                for px, pz, c in self.field.get((a, b), ()):
                    d = math.hypot(x - px, z - pz)
                    need = c + r
                    if d < need:
                        hit = True
                        k = (need - d) / max(d, 1e-6)
                        vx += (x - px) * k * 0.5
                        vz += (z - pz) * k * 0.5
        vcx, vcz = self.vol["x"], self.vol["z"]
        d = math.hypot(x - vcx, z - vcz)
        need = 800.0 + r
        if d < need:
            hit = True
            k = (need - d) / max(d, 1e-6)
            vx += (x - vcx) * k * 0.7
            vz += (z - vcz) * k * 0.7
        return (vx, vz) if hit else None


def raster(poly, code, labels):
    m = len(poly)
    for r in range(NG):
        z = -EXT + (r + 0.5) * RES
        xs = []
        for i in range(m):
            (x1, z1), (x2, z2) = poly[i], poly[(i + 1) % m]
            if (z1 <= z) != (z2 <= z):
                xs.append(x1 + (z - z1) * (x2 - x1) / (z2 - z1))
        xs.sort()
        for k in range(0, len(xs) - 1, 2):
            c0, c1 = max(0, math.ceil((xs[k] + EXT) / RES - 0.5)), min(NG - 1, math.floor((xs[k + 1] + EXT) / RES - 0.5))
            for c in range(c0, c1 + 1):
                labels[r * NG + c] = code


def ang(x, z):
    return math.degrees(math.atan2(z, x)) % 360.0


# ----------------------------------------------------------------------------- old positions -> new realm positions
def clip(v, lo=0.0, hi=1.0):
    return max(lo, min(hi, v))


def old_realm(plan, x, z):
    for k in ("dwarf", "elf", "human", "orc"):
        if in_poly((x, z), [tuple(q) for q in plan.regions[k]["polygon"]]):
            return k
    return "human"


def in_belt(plan, x, z):
    fr = plan.regions["front"]
    return MP.poly_dist((x, z), [tuple(p) for p in fr["polyline"]]) <= fr["width"] / 2


def warp(geo, plan, realm, x, z):
    """Old position -> new position in the quadrant of the realm (angular position from the long axis, depth from the old border)."""
    if realm == "war":
        belt = [tuple(p) for p in plan.regions["front"]["polyline"]]
        u = clip((z - belt[0][1]) / (belt[-1][1] - belt[0][1]))
        bx = belt[0][0] + (belt[-1][0] - belt[0][0]) * u
        off = clip((x - bx) / 600.0 + 0.5)
        d = 360.0 * u
        rad = geo.W(d) * (0.25 + 0.55 * off)
        return (rad * math.cos(math.radians(d)), rad * math.sin(math.radians(d)))
    a, b = SECTOR[realm]
    if realm == "dwarf":
        s, t = clip((x + EXT) / 13312.0), 1 - clip((z + EXT) / 3900.0)
    elif realm == "orc":
        s, t = clip((z + EXT) / 13312.0), clip((x - 1100.0) / 5556.0)
    elif realm == "elf":
        s, t = clip((z + EXT) / 13312.0), 1 - clip((x + EXT) / 4500.0)
    else:
        s, t = 1 - clip((z + EXT) / 10150.0), clip((x + 2700.0) / 4900.0)
    d = a + (0.07 + 0.86 * s) * (b - a)
    return geo.polar(d, t)


# ----------------------------------------------------------------------------- site placement
OVERRIDE = {  # id -> (angle, radial fraction): picture of the wanted arrangement
    "castle_eisenherz": (252, 0.55), "castle_crownkeep": (161, 0.5), "castle_lumenhold": (70, 0.55), "city_goldlaubkron": (36, 0.45),
    "surprise_ancient_tree": (22, 0.82), "castle_schwarzhauer": (326, 0.55), "fortress_nachtstollen": (214, 0.7), "fortress_kriegsfestung": (336, 0.8),
}


class Body:
    __slots__ = ("id", "kind", "x", "z", "r", "realm", "ox", "oz", "exempt")

    def __init__(self, id_, kind, x, z, r, realm, ox, oz, exempt=False):
        self.id, self.kind, self.x, self.z, self.r, self.realm, self.ox, self.oz, self.exempt = id_, kind, x, z, r, realm, ox, oz, exempt


def req_dist(a, b):
    if a.kind == "start" and b.kind == "start":
        return 640.0
    if a.kind == "start" or b.kind == "start":
        o = b if a.kind == "start" else a
        return 270.0 + o.r
    return a.r + b.r + 40.0


def inside_ok(geo, b):
    code = CODE[b.realm]
    rr = b.r + 12.0
    if geo.label(b.x, b.z) != code:
        return False
    for k in range(10):
        a = 2 * math.pi * k / 10
        if geo.label(b.x + rr * math.cos(a), b.z + rr * math.sin(a)) != code:
            return False
    if not b.exempt and geo.in_lake(b.x, b.z, b.r + 40.0):
        return False
    return True


def relax(geo, bodies, iters=500):
    anchors = {}
    for realm in list(REALMS) + ["war"]:
        pts = [((c % NG + 0.5) * RES - EXT, (c // NG + 0.5) * RES - EXT) for c in range(NG * NG) if geo.labels[c] == CODE[realm]]
        anchors[realm] = (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts)) if realm != "war" else (0.0, 0.0)
    bad = len(bodies)
    for it in range(iters):
        dx = [0.0] * len(bodies)
        dz = [0.0] * len(bodies)
        bad = 0
        for i, a in enumerate(bodies):
            hit = False
            for j in range(i + 1, len(bodies)):
                b = bodies[j]
                need = req_dist(a, b)
                ddx, ddz = b.x - a.x, b.z - a.z
                if abs(ddx) >= need or abs(ddz) >= need:
                    continue
                d = math.hypot(ddx, ddz)
                if d < need:
                    hit = True
                    if d < 1e-6:
                        ddx, ddz, d = 1.0, 0.3, 1.04
                    k = (need - d) / d * 0.55
                    dx[i] -= ddx * k
                    dz[i] -= ddz * k
                    dx[j] += ddx * k
                    dz[j] += ddz * k
            if not inside_ok(geo, a):
                hit = True
                ax, az = anchors[a.realm]
                d = math.hypot(ax - a.x, az - a.z)
                dx[i] += (ax - a.x) / max(d, 1) * 45.0
                dz[i] += (az - a.z) / max(d, 1) * 45.0
            if a.kind != "zone_free":
                v = geo.push_from_fields(a.x, a.z, a.r)
                if v:
                    hit = True
                    dx[i] += v[0]
                    dz[i] += v[1]
            for lk in geo.lakes:
                if a.exempt:
                    break
                ex, ez = (a.x - lk["x"]) / (lk["rx"] + a.r + 40.0), (a.z - lk["z"]) / (lk["rz"] + a.r + 40.0)
                e = math.hypot(ex, ez)
                if e < 1.0:
                    hit = True
                    dx[i] += ex / max(e, 1e-6) * 60.0
                    dz[i] += ez / max(e, 1e-6) * 60.0
            bad += hit
        if bad == 0:
            break
        for i, a in enumerate(bodies):
            if a.exempt:
                continue  # harbours and the water city sit at fixed spots on the lakes
            a.x += max(-70.0, min(70.0, dx[i]))
            a.z += max(-70.0, min(70.0, dz[i]))
    return bad, it


def place_all(geo, plan):
    """Every site, start and free zone gets a new position. Returns bodies and the old/new delta of the sites."""
    bodies = []
    for pid, p in plan.pois.items():
        if pid in ("res_wasserstadt", "res_hafen_spiegelsee", "res_hafen_weidensee"):
            lk = geo.lake["lake_spiegelsee" if pid != "res_hafen_weidensee" else "lake_weidensee"]
            if pid == "res_wasserstadt":
                x, z = lk["x"], lk["z"]
            else:
                phi = math.radians(300 if "spiegel" in pid else 250)
                x, z = lk["x"] + lk["rx"] * 1.1 * math.cos(phi), lk["z"] + lk["rz"] * 1.1 * math.sin(phi)
            bodies.append(Body(pid, "site", x, z, p["radius"], "human", p["x"], p["z"], exempt=True))
            continue
        if p["race"] == "bandit":
            realm = "war" if in_belt(plan, p["x"], p["z"]) else old_realm(plan, p["x"], p["z"])
        elif p["kind"] == "burnt":
            realm = "war"
        else:
            realm = p["race"]
        if pid in OVERRIDE:
            x, z = geo.polar(*OVERRIDE[pid])
        else:
            x, z = warp(geo, plan, realm, p["x"], p["z"])
        bodies.append(Body(pid, "site", x, z, p["radius"], realm, p["x"], p["z"]))
    for zn in plan.zones:
        if zn.get("base_ref") or zn.get("region_ref"):
            continue
        realm = old_realm(plan, zn["x"], zn["z"])
        x, z = warp(geo, plan, realm, zn["x"], zn["z"])
        bodies.append(Body(zn["id"], "zone", x, z, max(zn["w"], zn["d"]) * 0.5 * (1.0 if zn.get("circle") is None else 1.0) + 20.0, realm, zn["x"], zn["z"]))
    bad, it = relax(geo, bodies)
    return bodies, bad, it


# ----------------------------------------------------------------------------- zones
ROAD_HW = {"main": 14.0, "side": 10.0, "path": 7.0}  # half widths as masterplan.zone_problems counts them


class ZoneIndex:
    """The kit zones as obstacles, with the same geometry as masterplan.zone_problems."""

    def __init__(self, zones):
        self.items = []
        for z in zones:
            if z.get("region_ref"):
                continue
            if z.get("circle"):
                circ, rect = (z["x"], z["z"], z["circle"]), None
                bb = (circ[0] - circ[2] - 60, circ[1] - circ[2] - 60, circ[0] + circ[2] + 60, circ[1] + circ[2] + 60)
            else:
                circ, rect = None, MP.zone_rect(z)
                bb = (rect[0] - rect[2] / 2 - 60, rect[1] - rect[3] / 2 - 60, rect[0] + rect[2] / 2 + 60, rect[1] + rect[3] / 2 + 60)
            self.items.append((bb, rect, circ, z.get("base_ref")))

    def line(self, pts, hw, own=()):
        """True when the road polyline overlaps a zone (zones whose base_ref is in own are allowed: the road ends there)."""
        x0, x1 = min(p[0] for p in pts), max(p[0] for p in pts)
        z0, z1 = min(p[1] for p in pts), max(p[1] for p in pts)
        for bb, rect, circ, base in self.items:
            if x1 < bb[0] or x0 > bb[2] or z1 < bb[1] or z0 > bb[3] or (base and base in own):
                continue
            if rect:
                if MP.rect_polyline_gap(rect, pts) < hw + 5.5:
                    return True
            elif MP.poly_dist((circ[0], circ[1]), pts) < circ[2] + hw + 0.5:
                return True
        return False

    def spot(self, p, r=80.0):
        """True when a start/exit at p overlaps a zone."""
        for bb, rect, circ, _ in self.items:
            if p[0] < bb[0] - r or p[0] > bb[2] + r or p[1] < bb[1] - r or p[1] > bb[3] + r:
                continue
            if (MP.rect_circle_gap(rect, p, r + 0.5) < 0) if rect else (dist((circ[0], circ[1]), p) < circ[2] + r + 0.5):
                return True
        return False


# ----------------------------------------------------------------------------- roads
def crosses_solid(chains_solid, a, b, half):
    for pts, w in chains_solid:
        for p, q in zip(pts, pts[1:]):
            if MP.seg_seg_dist(a, b, p, q) < w / 2 + half:
                return True
    return False


class RoadBuilder:
    def __init__(self, geo, nodes, mission_sites, zones):
        self.geo = geo
        self.zones = zones
        self.at = {v[:2]: k for k, v in nodes.items()}  # position -> node id
        self.nodes = nodes  # id -> (x, z, kind)
        self.solid = [([tuple(p) for p in seg], ch["width"]) for ch in geo.chains for seg in MP.chain_segments(ch)]
        self.mission_sites = mission_sites
        self.edges = {}  # (a, b) -> polyline

    def half_width(self, a, b):
        return ROAD_HW[road_kind(self.nodes[a][2], self.nodes[b][2])[0]] if a in self.nodes and b in self.nodes else 7.0

    def valid(self, a, b, strict=True, own=None, hw=None):
        g = self.geo
        ka, kb = self.at.get(a), self.at.get(b)
        if self.zones and self.zones.line([a, b], self.half_width(ka, kb) if hw is None else hw, (ka, kb) if own is None else own):
            return False
        pad = 40 if strict else 10
        for p in dense([a, b], 40.0):
            if not g.land(p[0], p[1], 20.0):
                return False
        if crosses_solid(self.solid, a, b, 7.0):
            return False
        n_cross = 0
        for rv in g.rivers:
            if MP.poly_dist(a, [tuple(q) for q in rv["points"]]) < rv["width"] / 2 + pad or MP.poly_dist(b, [tuple(q) for q in rv["points"]]) < rv["width"] / 2 + pad:
                return False
        for lv in g.lava:
            if lv.get("kind") == "stream":
                pl = [tuple(q) for q in lv["points"]]
                if MP.poly_dist(a, pl) < lv["width"] / 2 + pad or MP.poly_dist(b, pl) < lv["width"] / 2 + pad:
                    return False
            elif seg_dist((lv["x"], lv["z"]), a, b) < lv["radius"] + 250:
                return False
        if seg_dist((g.vol["x"], g.vol["z"]), a, b) < 450:
            return False
        return n_cross < 3

    def build(self):
        ids = sorted(self.nodes)
        # every node: its nearest valid neighbours (k = 4), mission hosts a little more
        for a in ids:
            pa = self.nodes[a][:2]
            near = sorted(ids, key=lambda o: dist(pa, self.nodes[o][:2]))
            k = 0
            for o in near[1:16]:
                if dist(pa, self.nodes[o][:2]) > 2100:
                    break
                key = (min(a, o), max(a, o))
                if key in self.edges:
                    k += 1
                    continue
                if self.valid(pa, self.nodes[o][:2]):
                    self.edges[key] = [pa, self.nodes[o][:2]]
                    k += 1
                if k >= (K_HOST if a in self.mission_sites else K_BASE):
                    break
        # join the components (shortest valid links; river clearance at the ends relaxed when nothing else works)
        strict = True
        while True:
            comp = self.components()
            if len(comp) <= 1:
                break
            best = None
            big = comp[0]
            for other in comp[1:]:
                for a in other:
                    for b in big:
                        d = dist(self.nodes[a][:2], self.nodes[b][:2])
                        if (best is None or d < best[0]) and self.valid(self.nodes[a][:2], self.nodes[b][:2], strict):
                            best = (d, a, b)
            if best is None:
                if strict:
                    strict = False
                    continue
                if self.zones:  # last resort: a link through a zone (stays visible in meta.open_findings)
                    self.zones = None
                    continue
                break
            self.edges[(min(best[1], best[2]), max(best[1], best[2]))] = [self.nodes[best[1]][:2], self.nodes[best[2]][:2]]
        return self.edges

    def components(self):
        adj = {}
        for a, b in self.edges:
            adj.setdefault(a, []).append(b)
            adj.setdefault(b, []).append(a)
        seen, out = set(), []
        for n in sorted(self.nodes):
            if n in seen:
                continue
            st, cur = [n], []
            seen.add(n)
            while st:
                u = st.pop()
                cur.append(u)
                for v in adj.get(u, ()):
                    if v not in seen:
                        seen.add(v)
                        st.append(v)
            out.append(cur)
        out.sort(key=len, reverse=True)
        return out


def subdivide(a, b, step=230.0):
    n = max(1, int(round(dist(a, b) / step)))
    return [(rnd(a[0] + (b[0] - a[0]) * i / n), rnd(a[1] + (b[1] - a[1]) * i / n)) for i in range(n + 1)]


def add_bridges(geo, roads):
    """Bridges where a road crosses a river or a lava stream. Returns the bridge list."""
    bridges = []
    for rd in roads:
        pts = [tuple(p) for p in rd["points"]]
        for kind, objs in (("water", [(r["points"], r["width"]) for r in geo.rivers]), ("lava", [(lv["points"], lv["width"]) for lv in geo.lava if lv.get("kind") == "stream"])):
            for opts, wd in objs:
                ol = [tuple(q) for q in opts]
                lo_x, hi_x = min(q[0] for q in ol) - wd / 2 - 7, max(q[0] for q in ol) + wd / 2 + 7
                lo_z, hi_z = min(q[1] for q in ol) - wd / 2 - 7, max(q[1] for q in ol) + wd / 2 + 7
                for a, b in zip(pts, pts[1:]):
                    if max(a[0], b[0]) < lo_x or min(a[0], b[0]) > hi_x or max(a[1], b[1]) < lo_z or min(a[1], b[1]) > hi_z:
                        continue
                    run = []
                    for p in dense([a, b], 8.0):
                        if MP.poly_dist(p, ol) <= wd / 2 + 6:
                            run.append(p)
                    if run:
                        m = run[len(run) // 2]
                        L = max(60.0, dist(run[0], run[-1]) + 50.0)
                        ux, uz = (b[0] - a[0]) / max(dist(a, b), 1), (b[1] - a[1]) / max(dist(a, b), 1)
                        bridges.append(dict(road=rd["id"], kind=kind, x=rnd(m[0]), z=rnd(m[1]), length=rnd(L), deckY=DECK_Y,
                                            **{"from": [rnd(m[0] - ux * L / 2), rnd(m[1] - uz * L / 2)], "to": [rnd(m[0] + ux * L / 2), rnd(m[1] + uz * L / 2)]}))
    return bridges


# ----------------------------------------------------------------------------- crossings
def meet_points(a, b, c, d, tol=0.6):
    """Points where segment a-b meets c-d: a proper crossing, or an end of one lying on the other (T touch, collinear overlap)."""
    out = []
    den = (b[0] - a[0]) * (d[1] - c[1]) - (b[1] - a[1]) * (d[0] - c[0])
    if abs(den) > 1e-9:
        u = ((c[0] - a[0]) * (d[1] - c[1]) - (c[1] - a[1]) * (d[0] - c[0])) / den
        v = ((c[0] - a[0]) * (b[1] - a[1]) - (c[1] - a[1]) * (b[0] - a[0])) / den
        if 0.0 <= u <= 1.0 and 0.0 <= v <= 1.0:
            out.append((rnd(a[0] + (b[0] - a[0]) * u), rnd(a[1] + (b[1] - a[1]) * u)))
    for p, q, r in ((a, c, d), (b, c, d), (c, a, b), (d, a, b)):
        if seg_dist(p, q, r) <= tol:
            out.append((p[0], p[1]))
    return out


def unjoined_crossings(roads, bridges):
    """[(point, road index, segment index, road index, segment index)] where two roads meet without a shared vertex.
    Exempt: tunnel spots and bridge spans of either road."""
    segs, grid = [], {}
    for ri, rd in enumerate(roads):
        ps = [tuple(p) for p in rd["points"]]
        for si, (a, b) in enumerate(zip(ps, ps[1:])):
            if a == b:
                continue
            k = len(segs)
            segs.append((ri, si, a, b))
            for gx in range(int((min(a[0], b[0]) - 1) // 250), int((max(a[0], b[0]) + 1) // 250) + 1):
                for gz in range(int((min(a[1], b[1]) - 1) // 250), int((max(a[1], b[1]) + 1) // 250) + 1):
                    grid.setdefault((gx, gz), []).append(k)
    verts = [{MP.rkey(p) for p in rd["points"]} for rd in roads]
    spans = {}
    for br in bridges:
        spans.setdefault(br["road"], []).append((tuple(br["from"]), tuple(br["to"])))
    done, out = set(), []
    for key in sorted(grid):
        cell = grid[key]
        for x in range(len(cell)):
            for y in range(x + 1, len(cell)):
                i, j = cell[x], cell[y]
                if (i, j) in done:
                    continue
                done.add((i, j))
                (ra, sa, a, b), (rc, sc, c, d) = segs[i], segs[j]
                if ra == rc or max(a[0], b[0]) < min(c[0], d[0]) - 1 or max(c[0], d[0]) < min(a[0], b[0]) - 1 \
                        or max(a[1], b[1]) < min(c[1], d[1]) - 1 or max(c[1], d[1]) < min(a[1], b[1]) - 1:
                    continue
                for m in meet_points(a, b, c, d):
                    mk = MP.rkey(m)
                    if mk in verts[ra] and mk in verts[rc]:
                        continue
                    if any(dist(m, tuple(t)) <= r.get("tunnel_r", 0) for r in (roads[ra], roads[rc]) for t in r.get("tunnels", [])):
                        continue
                    if any(seg_dist(m, f, t) <= 12 for r in (roads[ra], roads[rc]) for f, t in spans.get(r["id"], ())):
                        continue
                    out.append((m, ra, sa, rc, sc))
    return out


def split_crossings(geo, roads):
    """Every crossing and T touch becomes a junction: the point is inserted into both roads (ids and endpoints stay). Returns (passes, inserted)."""
    total = 0
    for n_pass in range(1, 13):
        found = unjoined_crossings(roads, add_bridges(geo, roads))
        if not found:
            return n_pass - 1, total
        ins = {}
        for m, ra, sa, rc, sc in found:
            for ri, si in ((ra, sa), (rc, sc)):
                if MP.rkey(m) not in {MP.rkey(p) for p in roads[ri]["points"]}:
                    ins.setdefault(ri, {}).setdefault(si, set()).add(m)
        for ri, per in ins.items():
            pts = roads[ri]["points"]
            for si in sorted(per, reverse=True):
                a = tuple(pts[si])
                new = sorted(per[si], key=lambda m: dist(a, m))
                pts[si + 1:si + 1] = [list(m) for m in new]
                total += len(new)
            roads[ri]["length"] = rnd(polyline_length([tuple(p) for p in pts]))
    return 12, total


def merge_close(roads, gap=MERGE_GAP):
    """Road vertices closer than gap become one (road ends, i.e. the site nodes, keep their position). Returns the number of merged positions."""
    ends = {tuple(p) for rd in roads for p in (rd["points"][0], rd["points"][-1])}
    verts = sorted({tuple(p) for rd in roads for p in rd["points"]}, key=lambda p: (p not in ends, p))
    grid, to = {}, {}
    for p in verts:
        gx, gz = int(p[0] // gap), int(p[1] // gap)
        near = [q for a in (gx - 1, gx, gx + 1) for b in (gz - 1, gz, gz + 1) for q in grid.get((a, b), ()) if dist(p, q) < gap]
        if near:
            to[p] = min(near, key=lambda q: (dist(p, q), q))
        else:
            grid.setdefault((gx, gz), []).append(p)
    for rd in roads:
        pts = []
        for p in rd["points"]:
            q = list(to.get(tuple(p), tuple(p)))
            if not pts or pts[-1] != q:
                pts.append(q)
        rd["points"] = pts
        rd["length"] = rnd(polyline_length([tuple(p) for p in pts]))
    return len(to)


def join_roads(geo, roads):
    """Junctions at every crossing, then merge near vertices; repeated until both are stable. Returns (rounds, inserted, merged)."""
    inserted = merged = 0
    for n in range(1, 9):
        inserted += split_crossings(geo, roads)[1]
        m = merge_close(roads)
        merged += m
        if not m:
            break
    return n, inserted, merged


# ----------------------------------------------------------------------------- exits and routes
class Net:
    """Vertex graph over road polylines (like masterplan.RoadGraph): every vertex is a node."""

    def __init__(self, roads):
        self.adj = {}
        for rd in roads:
            pts = [MP.rkey(p) for p in rd["points"]]
            for a, b in zip(pts, pts[1:]):
                if a != b:
                    L = dist(a, b)
                    self.adj.setdefault(a, []).append((b, L))
                    self.adj.setdefault(b, []).append((a, L))

    def tree(self, src):
        src = MP.rkey(src)
        cost, prev, heap = {src: 0.0}, {}, [(0.0, src)]
        while heap:
            d, u = heapq.heappop(heap)
            if d > cost[u]:
                continue
            for v, L in self.adj.get(u, ()):
                if d + L < cost.get(v, 1e18):
                    cost[v], prev[v] = d + L, u
                    heapq.heappush(heap, (d + L, v))
        return cost, prev

    @staticmethod
    def path(prev, src, dst):
        src, dst = MP.rkey(src), MP.rkey(dst)
        out, v = [dst], dst
        while v != src:
            v = prev[v]
            out.append(v)
        return out[::-1]


def count_hits(missions, pts):
    """Counted missions near the polyline (masterplan.route_hits rule), missions = [(id, (x, z))]."""
    total = polyline_length(pts)
    if total <= 0:
        return []
    xs = [p[0] for p in pts]
    zs = [p[1] for p in pts]
    x0, x1, z0, z1 = min(xs) - MP.MISSION_NEAR, max(xs) + MP.MISSION_NEAR, min(zs) - MP.MISSION_NEAR, max(zs) + MP.MISSION_NEAR
    out = []
    for mid, q in missions:
        if q[0] < x0 or q[0] > x1 or q[1] < z0 or q[1] > z1:
            continue
        d, at = locate(pts, q)
        if d <= MP.MISSION_NEAR and MP.MISSION_FROM * total <= at <= MP.MISSION_TO * total:
            out.append(dict(id=mid, d=round(d, 1), s=round(at, 1)))
    return sorted(out, key=lambda h: h["s"])


def route_ok(hits):
    return len(hits) >= MP.MISSIONS_PER_ROUTE and hits[-1]["s"] - hits[0]["s"] >= MP.MISSION_APART


def exit_spot(geo, net, v, site_list, stub_ok):
    """The spot 60..450 studs beside road vertex v for an exit (land, clear of sites, rivers, walls; joined by a valid stub): all of them."""
    nb = net.adj[v][0][0]
    ux, uz = nb[0] - v[0], nb[1] - v[1]
    L = max(math.hypot(ux, uz), 1.0)
    for d in (60, 120, 180, 260, 350, 450):
        for sgn in (1, -1):
            e = (rnd(v[0] - uz / L * d * sgn), rnd(v[1] + ux / L * d * sgn))
            if not geo.land(e[0], e[1], 40.0) or geo.label(e[0], e[1]) == 0:
                continue
            if any(dist(e, (sx, sz)) < sr + 170 for sx, sz, sr in site_list) or geo.push_from_fields(e[0], e[1], 40.0) is not None:
                continue
            if stub_ok(v, e):
                yield e


# ----------------------------------------------------------------------------- joint start / exit search
def stub_guard(roads):
    """Function (v, e) -> True when the stub from road vertex v to e meets no road anywhere but at v."""
    grid = {}
    for rd in roads:
        ps = [tuple(p) for p in rd["points"]]
        for a, b in zip(ps, ps[1:]):
            for gx in range(int((min(a[0], b[0]) - 1) // 250), int((max(a[0], b[0]) + 1) // 250) + 1):
                for gz in range(int((min(a[1], b[1]) - 1) // 250), int((max(a[1], b[1]) + 1) // 250) + 1):
                    grid.setdefault((gx, gz), []).append((a, b))

    def clear(v, e):
        for gx in range(int(min(v[0], e[0]) // 250), int(max(v[0], e[0]) // 250) + 1):
            for gz in range(int(min(v[1], e[1]) // 250), int(max(v[1], e[1]) // 250) + 1):
                for a, b in grid.get((gx, gz), ()):
                    if any(dist(m, v) > 0.7 for m in meet_points(v, e, a, b)):
                        return False
        return True

    return clear


def start_spot(geo, net, v, site_list, stub_ok):
    """The spot 60..350 studs beside road vertex v for a start (inside one realm, clear of sites by 280): all of them."""
    nb = net.adj[v][0][0]
    ux, uz = nb[0] - v[0], nb[1] - v[1]
    L = max(math.hypot(ux, uz), 1.0)
    for d in (60, 120, 180, 260, 350):
        for sgn in (1, -1):
            e = (rnd(v[0] - uz / L * d * sgn), rnd(v[1] + ux / L * d * sgn))
            realm = geo.realm_at(e[0], e[1])
            if realm not in REALMS or any(geo.realm_at(e[0] + dx, e[1] + dz) != realm for dx, dz in ((120, 0), (-120, 0), (0, 120), (0, -120))):
                continue
            if not geo.land(e[0], e[1], 60.0) or any(dist(e, (sx, sz)) < sr + 280 for sx, sz, sr in site_list):
                continue
            if geo.push_from_fields(e[0], e[1], 60.0) is None and stub_ok(v, e):
                yield e


class Thin:
    """Keeps only points at least gap apart (first come)."""

    def __init__(self, gap):
        self.gap, self.grid = gap, {}

    def add(self, p):
        gx, gz = int(p[0] // self.gap), int(p[1] // self.gap)
        if any(dist(p, q) < self.gap for a in (gx - 1, gx, gx + 1) for b in (gz - 1, gz, gz + 1) for q in self.grid.get((a, b), ())):
            return False
        self.grid.setdefault((gx, gz), []).append(p)
        return True


def joint_search(geo, roads, sites, missions, stub_ok):
    """16 starts (4 per realm, START_GAP apart, >= 2 camps) and the exits are chosen together. An exit is only usable when no chosen start
    has it in the 1200..2500 straight band as a bad pair (shortest road route > 4000 or < 2 counted missions) or nearer than 1200.
    Seeded annealing with a fixed number of steps. Returns ({realm: [(vertex, pos)]}, [(realm, vertex, pos)], log lines)."""
    net = Net(roads)
    clear = stub_guard(roads)
    site_list = [(p["x"], p["z"], p["r"]) for p in sites]

    def ok(v, e):
        return clear(v, e) and stub_ok(v, e)

    S, E = [], []
    thin_s, thin_e = Thin(START_THIN), Thin(EXIT_THIN)
    for v in sorted(net.adj):
        for e in start_spot(geo, net, v, site_list, ok):
            if sum(1 for c in CAMPS if dist(e, c) <= 900.0) >= 2 and thin_s.add(e):
                S.append((geo.realm_at(*e), v, e))
        for x in exit_spot(geo, net, v, site_list, ok):
            if geo.realm_at(*x) in REALMS and thin_e.add(x):
                E.append((geo.realm_at(*x), v, x))
    near_e = [[j for j, (_, _, x) in enumerate(E) if dist(E[i][2], x) < EXIT_GAP or meet_points(E[i][1], E[i][2], E[j][1], x)] for i in range(len(E))]
    order = sorted(range(len(E)), key=lambda i: (len(near_e[i]), i))  # low bit = blocks few others
    E = [E[i] for i in order]
    conf = [0] * len(E)
    new_index = {old: i for i, old in enumerate(order)}
    for old, lst in enumerate(near_e):
        for j in lst:
            conf[new_index[old]] |= 1 << new_index[j]
            conf[new_index[j]] |= 1 << new_index[old]
    good, block = [], []
    for _, v, e in S:
        cost, prev = net.tree(v)
        g = b = 0
        for j, (_, w, x) in enumerate(E):
            d = dist(e, x)
            if d < MP.COUNT_MIN or meet_points(v, e, w, x):
                b |= 1 << j
            elif d <= MP.COUNT_MAX:
                fine = w in cost and dist(e, v) + cost[w] + dist(w, x) <= CAP_ROUTE and route_ok(count_hits(missions, [e] + Net.path(prev, v, w) + [x]))
                if fine:
                    g |= 1 << j
                else:
                    b |= 1 << j
        good.append(g)
        block.append(b)
    return search_sets(S, E, good, block, conf)


def bits(mask):
    while mask:
        low = mask & -mask
        yield low.bit_length() - 1
        mask ^= low


def count_bits(mask):
    return bin(mask).count("1")


def search_sets(S, E, good, block, conf):
    """The search part of joint_search (bit masks over the exit candidates): annealing over the starts, one fixed seed after the other.
    Every start set is scored by the exit set that build() makes for it, so a good score is an achievable solution."""
    RM = {r: sum(1 << j for j, x in enumerate(E) if x[0] == r) for r in REALMS}
    by_realm = {r: [i for i, x in enumerate(S) if x[0] == r] for r in REALMS}
    lines = ["candidates: %d starts %s, %d exits %s" % (len(S), {r: len(v) for r, v in by_realm.items()}, len(E), {r: count_bits(RM[r]) for r in REALMS})]
    nothing = {r: [] for r in REALMS}
    if any(len(v) < STARTS_PER_REALM for v in by_realm.values()):
        return nothing, [], lines + ["a realm has fewer than %d start candidates" % STARTS_PER_REALM]
    near = {i: sorted((j for j in by_realm[x[0]] if j != i), key=lambda j: dist(x[2], S[j][2]))[:12] for i, x in enumerate(S)}
    far = [[dist(a[2], b[2]) >= START_GAP for b in S] for a in S]
    slots = STARTS_PER_REALM * len(REALMS)

    def make(state):
        """(score, exits mask, per realm, fewest exits of a start) for these starts. All exits are picked together: no two
        conflict, each is good for one of the starts and bad for none. First 2 good exits per start (scarcest first), then each
        realm is filled greedily (low bit = blocks few others)."""
        useful, blocked = 0, 0
        for i in state:
            useful |= good[i]
            blocked |= block[i]
        a = useful & ~blocked
        m, av = 0, a
        per = dict.fromkeys(REALMS, 0)
        for _, i in sorted((count_bits(good[i] & a), i) for i in state):
            while count_bits(good[i] & m) < 2 and good[i] & av:
                j = next(bits(good[i] & av))
                m |= 1 << j
                per[E[j][0]] += 1
                av &= ~conf[j] & ~(1 << j)
        cover = m
        for r in REALMS:
            free = av & RM[r]
            while free and per[r] < EXIT_REALM_MAX:
                j = (free & -free).bit_length() - 1
                m |= 1 << j
                per[r] += 1
                free &= ~conf[j] & ~(1 << j)
        have = [min(2, count_bits(good[i] & m)) for i in state]
        low = [min(n, EXIT_REALM_MIN) for n in per.values()]
        over = sum(max(0, n - EXIT_REALM_MAX) for n in per.values())
        score = min(EXIT_TOTAL, sum(min(n, EXIT_REALM_MAX) for n in per.values())) + 2 * sum(low) + 3 * min(low) + 3 * (sum(have) - 2 * slots) - 3 * over
        return score, (m, cover), per, min(have)

    def done(res):
        per = res[2]
        return res[3] >= 2 and min(per.values()) >= EXIT_REALM_MIN and max(per.values()) <= EXIT_REALM_MAX and sum(per.values()) >= EXIT_TOTAL

    best = None
    for seed in SEARCH_SEEDS:
        rng = random.Random(seed)
        state = []
        for _ in range(500):
            state = []
            for r in REALMS:
                for _ in range(STARTS_PER_REALM):
                    c = [i for i in by_realm[r] if all(far[i][k] for k in state)]
                    if c:
                        state.append(rng.choice(c))
            if len(state) == slots:
                break
        if len(state) < slots:
            continue
        cur = make(state)
        top, temp = (cur, state), 5.0
        for _ in range(SEARCH_STEPS):
            k = rng.randrange(slots)
            i = rng.choice(near[state[k]]) if rng.random() < 0.6 else rng.choice(by_realm[REALMS[k // STARTS_PER_REALM]])
            if not all(far[i][q] for m, q in enumerate(state) if m != k):
                continue
            trial = list(state)
            trial[k] = i
            res = make(trial)
            if res[0] >= cur[0] or rng.random() < math.exp((res[0] - cur[0]) / temp):
                state, cur = trial, res
                if res[0] > top[0][0] or done(res):
                    top = (res, trial)
            temp = max(0.4, temp * 0.9999)
            if done(top[0]):
                break
        lines.append("seed %d: score %d, fewest exits of a start %d, per realm %s" % (seed, top[0][0], top[0][3], top[0][2]))
        if best is None or done(top[0]) or top[0][0] > best[0][0]:
            best = top
        if done(top[0]):
            break
    if best is None:
        return nothing, [], lines + ["no start set with %d spacing exists" % START_GAP]
    starts = {r: [(S[i][1], S[i][2]) for i in best[1] if S[i][0] == r] for r in REALMS}
    total, needed = best[0][1]
    per = dict(best[0][2])
    while count_bits(total) > EXIT_TOTAL:  # trim the fullest realm, never an exit that covers a start
        r = max(REALMS, key=lambda q: per[q])
        total &= ~(1 << max(bits(total & ~needed & RM[r])))
        per[r] -= 1
    return starts, [E[j] for j in bits(total)], lines


# ----------------------------------------------------------------------------- build
AMBUSH_PASS = {  # old ambush missions without a site -> pass of the new chain (they sat on the passes of the old chains)
    "x_ambush_elf_human_1": ("chain_elf_human", 0), "x_ambush_elf_human_2": ("chain_elf_human", 1),
    "x_ambush_front_1": ("chain_dwarf_orc", 0), "x_ambush_front_2": ("chain_orc_elf", 0), "x_ambush_front_3": ("chain_dwarf_human", 0),
    "x_ambush_dwarf_1": ("chain_dwarf_kamm", 0), "x_ambush_dwarf_2": ("chain_dwarf_kamm", 1), "x_ambush_dwarf_3": ("chain_dwarf_orc", 1),
    "x_ambush_dwarf_4": ("chain_dwarf_human", 1),
}


def road_kind(ka, kb):
    big = ("castle", "village")
    if ka in big and kb in big:
        return "main", 28.0
    if ka in big or kb in big:
        return "side", 18.0
    return "path", 14.0


def serpentine(a, b, amp=70.0, step=110.0):
    """Switchback road: the straight line with a sideways zigzag (mountain road)."""
    n = max(2, int(dist(a, b) / step))
    L = max(dist(a, b), 1.0)
    nx, nz = -(b[1] - a[1]) / L, (b[0] - a[0]) / L
    out = [a]
    for i in range(1, n):
        t = i / n
        sg = amp if i % 2 else -amp
        out.append((rnd(a[0] + (b[0] - a[0]) * t + nx * sg), rnd(a[1] + (b[1] - a[1]) * t + nz * sg)))
    out.append(b)
    return out


def trunk_links(geo, rb, nodes, edges, realm_of):
    """Loops between the settlements: every castle/village links to its 3 nearest settlements (realm-internal and across the borders). Where the line
    crosses a mountain chain it becomes a tunnel road (marked, mid point listed); dwarf links over 450 studs are switchback roads."""
    big = [k for k, v in nodes.items() if v[2] in ("castle", "village")]
    info = {}
    for a in big:
        pa = nodes[a][:2]
        cand = sorted((o for o in big if o != a), key=lambda o: dist(pa, nodes[o][:2]))
        k = 0
        for o in cand:
            pb = nodes[o][:2]
            d = dist(pa, pb)
            if d > 3200 or k >= 3:
                break
            key = (min(a, o), max(a, o))
            if key in edges:
                k += 1
                continue
            hit = None
            for pp in dense([pa, pb], 25.0):
                for pts, w in rb.solid:
                    if any(MP.seg_seg_dist(pp, pp, q, r) < w / 2 + 7 for q, r in zip(pts, pts[1:])):
                        hit = pp if hit is None else hit
            tunnel = []
            if hit:
                # tunnel: only allowed in the dwarf realm; mid point of the walled stretch
                if geo.realm_at(*pa) != "dwarf" and geo.realm_at(*pb) != "dwarf":
                    continue
                walled = [pp for pp in dense([pa, pb], 25.0) if any(MP.poly_dist(pp, pts) < w / 2 + 7 for pts, w in rb.solid)]
                tunnel = [list(walled[len(walled) // 2])]
                r = dist(walled[0], walled[-1]) / 2 + 30
            ok = True
            if not tunnel:
                ok = rb.valid(pa, pb)
            else:
                # tunnel roads still keep out of water/lava/volcano
                save = rb.solid
                rb.solid = []
                ok = rb.valid(pa, pb)
                rb.solid = save
            if not ok:
                continue
            edges[key] = [pa, pb]
            k += 1
            both_dwarf = geo.realm_at(*pa) == "dwarf" and geo.realm_at(*pb) == "dwarf"
            rec = {}
            if tunnel:
                rec["tunnels"], rec["tunnel_r"] = tunnel, rnd(r)
            if both_dwarf and d > 450 and not tunnel:
                sp = serpentine(pa, pb)
                if all(rb.valid(q, r_, own=key, hw=rb.half_width(*key)) for q, r_ in zip(sp, sp[1:])) and not any(((pp[0] - lk["x"]) / (lk["rx"] + 60)) ** 2 + ((pp[1] - lk["z"]) / (lk["rz"] + 60)) ** 2 < 1 for pp in dense(sp, 20.0) for lk in geo.lakes):
                    rec["serpentine"] = True
            if rec:
                info[key] = rec
    return info


def build(verbose=True):
    plan = MP.Plan()
    geo = Geo(plan)
    log = []
    bodies, bad, iters = place_all(geo, plan)
    log.append("site relaxation: %d bodies, %d still violating after %d iterations" % (len(bodies), bad, iters + 1))
    new = {b.id: (rnd(b.x), rnd(b.z)) for b in bodies}
    delta = {b.id: (new[b.id][0] - b.ox, new[b.id][1] - b.oz) for b in bodies}
    realm_of = {b.id: b.realm for b in bodies}
    sites = {b.id: b for b in bodies if b.kind == "site"}
    # ---- sites, loot zones
    pois = []
    for pid, p in plan.pois.items():
        q = dict(p)
        d = delta[pid]
        q["x"], q["z"] = new[pid]
        if q.get("gate"):
            q["gate"] = [rnd(q["gate"][0] + d[0]), rnd(q["gate"][1] + d[1])]
        q["padY"], q["padYValid"] = None, False
        q["realm"] = realm_of[pid]
        q.pop("src", None)
        pois.append(q)
    loot = []
    for lz in plan.world["loot_zones"]:
        d = delta[lz["poi"]]
        loot.append(dict(lz, x=rnd(lz["x"] + d[0]), z=rnd(lz["z"] + d[1])))
    # ---- missions
    vdx, vdz = geo.vol_delta
    missions = []
    for m in plan.missions:
        q = json.loads(json.dumps(m))
        if m.get("site"):
            d = delta[m["site"]]
            if m.get("at"):
                q["at"] = [rnd(m["at"][0] + d[0]), rnd(m["at"][1] + d[1])]
        elif m["id"] in AMBUSH_PASS:
            cid, k = AMBUSH_PASS[m["id"]]
            ps = geo.chain[cid]["passes"][k]
            q["at"] = [ps["x"], ps["z"]]
        elif m.get("at"):
            q["at"] = [rnd(m["at"][0] + vdx), rnd(m["at"][1] + vdz)]
        missions.append(q)
    mpos = {}
    for m in missions:
        sp = tuple(m["at"]) if m.get("at") else new[m["site"]]
        m["spot"] = list(sp)
        mpos[m["id"]] = sp
    counted = [(m["id"], mpos[m["id"]]) for m in missions if MP.is_counted(m)]
    host = {m["site"] for m in missions if m.get("site") and MP.is_counted(m)}
    # ---- volcano
    vol = json.loads(json.dumps(plan.ov["volcano"]))
    vol.update(x=geo.vol["x"], z=geo.vol["z"], radius=geo.vol["radius"], note="verschoben ins 2x2-Layout (Orks NO, am Nordrand); Spots und Pfade mit dem Vulkan verschoben")
    for sp in vol["spots"]:
        sp["at"] = [rnd(sp["at"][0] + vdx), rnd(sp["at"][1] + vdz)]
    for pa in vol["paths"]:
        pa["points"] = [[rnd(p[0] + vdx), rnd(p[1] + vdz)] for p in pa["points"]]
    # ---- zones
    zones = []
    for zn in plan.zones:
        q = dict(zn)
        if zn.get("base_ref"):
            q["x"], q["z"] = new[zn["base_ref"]]
        elif zn.get("region_ref") == "volcano":
            q["x"], q["z"], q["circle"], q["w"], q["d"] = geo.vol["x"], geo.vol["z"], geo.vol["radius"], geo.vol["radius"] * 2, geo.vol["radius"] * 2
        else:
            q["x"], q["z"] = new[zn["id"]]
        zones.append(q)
    # ---- road network
    nodes = {}
    for pid, b in sites.items():
        if pid != "res_wasserstadt":
            nodes[pid] = (new[pid][0], new[pid][1], plan.pois[pid]["kind"])
    forced = []
    for ch in geo.chains:
        for i, ps in enumerate(ch["passes"]):
            pts = [tuple(p) for p in ch["points"]]
            d, at = locate(pts, (ps["x"], ps["z"]))
            a = pts[min(range(len(pts)), key=lambda k: dist(pts[k], (ps["x"], ps["z"])))]
            j = min(range(len(pts)), key=lambda k: dist(pts[k], (ps["x"], ps["z"])))
            p0, p1 = pts[max(0, j - 1)], pts[min(len(pts) - 1, j + 1)]
            L = max(dist(p0, p1), 1.0)
            nx, nz = -(p1[1] - p0[1]) / L, (p1[0] - p0[0]) / L
            base = "pass_%s_%d" % (ch["id"], i)
            nodes[base + "_a"] = (rnd(ps["x"] + nx * 240), rnd(ps["z"] + nz * 240), "pass")
            nodes[base + "_c"] = (ps["x"], ps["z"], "pass")
            nodes[base + "_b"] = (rnd(ps["x"] - nx * 240), rnd(ps["z"] - nz * 240), "pass")
            forced += [(base + "_a", base + "_c"), (base + "_c", base + "_b")]
    zidx = ZoneIndex(zones)
    rb = RoadBuilder(geo, nodes, host, zidx)
    for a, b in forced:
        rb.edges[(min(a, b), max(a, b))] = [nodes[a][:2], nodes[b][:2]]
    edges = rb.build()
    if rb.zones is None:
        log.append("road graph: no zone-free link joined all components, zones were ignored for the last links")
        rb.zones = zidx
    extra = trunk_links(geo, rb, nodes, edges, realm_of)
    roads = []
    for n, ((a, b), pl) in enumerate(sorted(edges.items()), 1):
        kind, wd = road_kind(nodes[a][2], nodes[b][2])
        pts = subdivide(nodes[a][:2], nodes[b][:2])
        extra_info = extra.get((a, b), {})
        if extra_info.get("serpentine"):
            pts = serpentine(nodes[a][:2], nodes[b][:2])
        rd = dict(id="road2_%03d" % n, name={"main": "Hauptstrasse", "side": "Nebenstrasse", "path": "Pfad"}[kind] + " %03d" % n, kind=kind, width=wd,
                  length=rnd(polyline_length(pts)), points=[list(p) for p in pts], endpoints=[a, b])
        if extra_info:
            rd.update(extra_info)
        roads.append(rd)
    rounds, inserted, merged = join_roads(geo, roads)
    log.append("crossings: %d junction vertices inserted, %d near vertices merged in %d rounds, %d unjoined left" % (inserted, merged, rounds, len(unjoined_crossings(roads, add_bridges(geo, roads)))))
    log.append("road graph: %d nodes, %d roads, components after joining: %d" % (len(nodes), len(roads), len(rb.components())))
    # ---- starts (after the roads), exits
    wanted = []
    for sid, s0 in sorted(plan.starts.items()):
        wanted.append((sid, s0["region"], warp(geo, plan, s0["region"], s0["x"], s0["z"])))
    site_dicts = [dict(x=new[k][0], z=new[k][1], r=b.r) for k, b in sites.items()]
    CAMPS[:] = [new[k] for k, p in plan.pois.items() if p["kind"] == "camp"]
    def stub_ok(v, e):
        return not zidx.spot(e) and rb.valid(v, e, own=(), hw=7.0)

    found, picked, lines = joint_search(geo, roads, site_dicts, counted, stub_ok)
    log += ["search: " + n for n in lines]
    chosen = {}
    for realm in REALMS:  # the four ids of a realm take the spots nearest to where the old starts were warped to
        sids = [(sid, want) for sid, r, want in wanted if r == realm]
        if found[realm]:
            best = min(itertools.permutations(found[realm], len(sids)), key=lambda perm: sum(dist(p[1], w) for p, (_, w) in zip(perm, sids)))
            for (vertex, pos), (sid, _) in zip(best, sids):
                chosen[sid] = (pos, vertex)
    for sid, _, want in wanted:  # only when the search found nothing: keep the output complete, the checks fail
        chosen.setdefault(sid, (want, want))
    starts = {sid: c[0] for sid, c in chosen.items()}
    for sid in starts:
        new[sid] = starts[sid]
        realm_of[sid] = geo.realm_at(*starts[sid])
    for sid, (pos, v) in sorted(chosen.items()):
        roads.append(dict(id="road2_stub_%s" % sid, name="Zugang %s" % sid, kind="path", width=14.0, length=rnd(dist(v, pos)),
                          points=[[v[0], v[1]], [pos[0], pos[1]]], endpoints=[None, sid]))
    # exit tags: a spot takes a tag that already lay in its realm before, the rest of the tags fill the other spots; unused tags are removed
    spots = sorted(picked, key=lambda x: (x[0], x[2]))
    tags = sorted(plan.exits, key=lambda t: int(t[1:]))
    free = {r: [t for t in tags if old_realm(plan, plan.exits[t]["x"], plan.exits[t]["z"]) == r] for r in REALMS}
    given = [free[realm].pop(0) if free[realm] else None for realm, _, _ in spots]
    rest = [t for t in tags if t not in given]
    given = [t or rest.pop(0) for t in given]
    placed = {t: spot for t, spot in zip(given, spots)}
    exits = []
    for t, e in plan.exits.items():
        if t in placed:
            q = dict(e)
            q.pop("src", None)
            q.pop("planned", None)
            q["homeRealm"], _, (q["x"], q["z"]) = placed[t]
            exits.append(q)
    for tag, (_, v, e) in zip(given, spots):
        roads.append(dict(id="road2_stub_%s" % tag, name="Zugang Ausgang %s" % tag, kind="path", width=14.0, length=rnd(dist(v, e)),
                          points=[[v[0], v[1]], [e[0], e[1]]], endpoints=[None, tag]))
    bridges = add_bridges(geo, roads)
    for rd in roads:
        rd["bridges"] = sum(1 for b in bridges if b["road"] == rd["id"])
    # ---- assemble
    regions = []
    for r in REALMS[::-1]:
        base = plan.regions[r]
        regions.append(dict(base, polygon=[list(p) for p in geo.poly[r]]))
    regions.append(dict(id="war", name="Grenzbrand", race=None, kind="war", polygon=[list(p) for p in geo.war]))
    ring = [geo.war_pt(d) for d in range(0, 361, 15)]
    ring = [(rnd(p[0] * 0.6), rnd(p[1] * 0.6)) for p in ring]
    regions.append(dict(plan.regions["front"], polyline=[list(p) for p in ring], closed=True, note="Kriegsfront: Ring in der Kriegszone Grenzbrand"))
    moor = [geo.polar(d, f) for d, f in ((338, 0.45), (347, 0.4), (356, 0.5), (357, 0.95), (347, 0.97), (338, 0.92))]
    regions.append(dict(plan.regions["moor"], polygon=[list(p) for p in moor]))
    regions.append(dict(plan.regions["volcano"], x=geo.vol["x"], z=geo.vol["z"], radius=geo.vol["radius"]))
    spawns = []
    for sid, s in plan.starts.items():
        q = dict(s)
        q.pop("src", None)
        q.pop("planned", None)
        q["x"], q["z"] = new[sid]
        q["region"] = realm_of[sid]
        spawns.append(q)
    out = dict(
        realm="four", layout="2x2", extents=[-6656, 6656], spawns=spawns, extractions=exits, pois=pois, loot_zones=loot, roads=roads,
        rivers=geo.rivers, regions=regions, lava=geo.lava, lakes=geo.lakes, bridges=bridges, chains=geo.chains, zones=zones, missions=missions,
        volcano=vol, coast=[list(p) for p in geo.coast], islets=geo.islets, war_zone=dict(id="war", name="Grenzbrand", polygon=[list(p) for p in geo.war]),
        name_fixes=plan.ov.get("name_fixes", {}),
        meta=dict(source="docs/maps/masterplan/base/world.json + overlay.json, umgebaut von tools/design/layout_2x2.py", layout="2x2",
                  terrain_built=False, heightmap=False, not_run=NOTE_NOT_RUN, seed=SEED, padY="ungueltig (kein Gelaende fuer dieses Layout)",
                  walk_speed_studs_per_s=MP.WALK_SPEED, open_findings={}))
    set_build_flags(out)
    log.append("build flags: %d of %d roads, %d of %d bridges" % (sum(r["build"] for r in roads), len(roads), sum(b["build"] for b in bridges), len(bridges)))
    out["_input"] = dict(plan=plan, delta=delta)
    out["_log"] = log
    return out


# ----------------------------------------------------------------------------- which roads get built (world.json "build"; the map draws exactly these)
BAND = (1200.0, 2500.0)  # straight start-exit distance whose road routes are always built
# local path webs that are thinned out: (x, z, radius) in studs, west of Silberwurzel and around Aehrenfeld
THIN_ZONES = ((2250.0, 1560.0, 800.0), (-230.0, 4235.0, 800.0))


def edge_key(a, b):
    return frozenset((MP.rkey(a), MP.rkey(b)))


def band_edges(world):
    """Edge keys of the road routes of every start-exit pair whose straight distance lies in BAND."""
    net = Net(world["roads"])
    out = set()
    for s in world["spawns"]:
        s = (s["x"], s["z"])
        _, prev = net.tree(s)
        for e in world["extractions"]:
            e = (e["x"], e["z"])
            if BAND[0] <= math.hypot(s[0] - e[0], s[1] - e[1]) <= BAND[1] and MP.rkey(e) in prev:
                path = Net.path(prev, s, e)
                out.update(edge_key(a, b) for a, b in zip(path, path[1:]))
    return out


def quiet_realm(world, road):
    """True for camp-to-camp trails in the orc and war lands (not built unless a route needs them, else a spider web)."""
    pts = road["points"]
    if len(pts) % 2:
        mid = pts[len(pts) // 2]
    else:
        a, b = pts[len(pts) // 2 - 1], pts[len(pts) // 2]
        mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    polys = {r["id"]: r["polygon"] for r in world["regions"] if "polygon" in r}
    return any(in_poly((mid[0], mid[1]), polys[k]) for k in ("orc", "war"))


def select_build_edges(world):
    """Set of edge keys (frozenset of two vertices) of world["roads"] that get built: main and side roads,
    paths outside the orc and war lands, every start/exit stub, the road route of every start-exit pair in BAND,
    and the shortest trail that joins any remaining start, exit or road piece to the main network."""
    net = Net(world["roads"])
    drawn = set()
    for r in world["roads"]:
        if r["kind"] != "path" or r["id"].startswith("road2_stub_") or not quiet_realm(world, r):
            drawn.update(edge_key(a, b) for a, b in zip(r["points"], r["points"][1:]))
    starts = [(s["x"], s["z"]) for s in world["spawns"]]
    exits = [(e["x"], e["z"]) for e in world["extractions"]]
    routes = band_edges(world)
    drawn.update(routes)
    # thin the local path webs; main and side roads, stubs and start-exit routes stay, the loop below reconnects
    keep = set(routes)
    for r in world["roads"]:
        if r["kind"] != "path" or r["id"].startswith("road2_stub_"):
            keep.update(edge_key(a, b) for a, b in zip(r["points"], r["points"][1:]))
    for r in world["roads"]:
        for a, b in zip(r["points"], r["points"][1:]):
            mx, mz = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
            if edge_key(a, b) not in keep and any(math.hypot(mx - x, mz - z) < rad for x, z, rad in THIN_ZONES):
                drawn.discard(edge_key(a, b))
    big = [r for r in world["roads"] if r["kind"] == "main"]
    anchors = [MP.rkey(p) for p in starts + exits]
    anchors += [MP.rkey(r["points"][0]) for r in world["roads"] if r["kind"] != "path"]
    root = MP.rkey(big[0]["points"][0])
    while True:
        adj = {}
        for e in drawn:
            if len(e) == 2:
                a, b = tuple(e)
                adj.setdefault(a, []).append(b)
                adj.setdefault(b, []).append(a)
        seen, todo = {root}, [root]
        while todo:
            for v in adj.get(todo.pop(), ()):
                if v not in seen:
                    seen.add(v)
                    todo.append(v)
        lost = next((a for a in anchors if a not in seen), None) or min((v for v in adj if v not in seen), default=None)
        if lost is None:
            return drawn
        cost, prev = net.tree(lost)
        near = min((v for v in seen if v in cost), key=lambda v: (cost[v], v), default=None)
        if near is None:
            return drawn  # not reachable in the data at all; the test reports it
        path = Net.path(prev, lost, near)
        drawn.update(edge_key(a, b) for a, b in zip(path, path[1:]))


def set_build_flags(world, edges=None):
    """Writes build true/false on every road and bridge. A road with any selected edge is built as a whole,
    a bridge is built exactly when its road is."""
    edges = select_build_edges(world) if edges is None else edges
    built = {}
    for r in world["roads"]:
        r["build"] = built[r["id"]] = any(edge_key(a, b) in edges for a, b in zip(r["points"], r["points"][1:]))
    for b in world["bridges"]:
        b["build"] = built[b["road"]]


# ----------------------------------------------------------------------------- checks (work on the output data only)
def circle_in(poly, x, z, r, n=12):
    return in_poly((x, z), poly) and all(in_poly((x + r * math.cos(2 * math.pi * k / n), z + r * math.sin(2 * math.pi * k / n)), poly) for k in range(n))


class NewWorld:
    """Just enough of masterplan.Plan for zone_problems, with the wet test fed by the new geography."""

    def __init__(self, out):
        self.pois = {p["id"]: p for p in out["pois"]}
        self.starts = {s["id"]: dict(s, radius=40) for s in out["spawns"]}
        self.exits = {e["tag"]: dict(e, radius=40) for e in out["extractions"]}
        self.roads = out["roads"]
        self.chains = out["chains"]
        self.volcano = out["volcano"]
        self.coast = [tuple(p) for p in out["coast"]]
        self.lakes = out["lakes"]
        self.rivers = [([tuple(q) for q in r["points"]], r["width"]) for r in out["rivers"]]
        self.lava = [([tuple(q) for q in lv["points"]], lv["width"]) for lv in out["lava"] if lv.get("kind") == "stream"]

    def wet(self, x, z, walls=True):
        if not in_poly((x, z), self.coast):
            return True
        for lk in self.lakes:
            if ((x - lk["x"]) / lk["rx"]) ** 2 + ((z - lk["z"]) / lk["rz"]) ** 2 < 1:
                return True
        for pl, w in self.rivers + self.lava:
            if MP.poly_dist((x, z), pl) < w / 2:
                return True
        return False


def zone_conflicts(out):
    """masterplan.zone_problems on the new layout, without the roads that end at a zone's own base site (that is how the site is reached)."""
    P = NewWorld(out)
    ends = {rd["id"]: rd.get("endpoints") or [] for rd in out["roads"]}
    zp = []
    for z in out["zones"]:
        for item in MP.zone_problems(P, z, out["zones"]):
            head = "%s overlaps road " % z["id"]
            if item.startswith(head) and z.get("base_ref") and z["base_ref"] in ends.get(item[len(head):], []):
                continue
            zp.append(item)
    return sorted(set(zp))


def components_of(roads):
    net = Net(roads)
    seen, comps = set(), {}
    for n in net.adj:
        if n in seen:
            continue
        st, cur = [n], {n}
        seen.add(n)
        while st:
            u = st.pop()
            for v, _ in net.adj.get(u, ()):
                if v not in seen:
                    seen.add(v)
                    cur.add(v)
                    st.append(v)
        comps[n] = cur
    return comps


def route_results(net, starts, exits, win, counted):
    """(longest, failures, pairs, lengths, fewest missions) of the shortest road routes of all start-exit pairs in win."""
    longest, failed, pairs, lens = 0.0, [], 0, []
    mm = 99
    for s in sorted(starts):
        cost, prev = net.tree(starts[s])
        for t in win[s]:
            pairs += 1
            e = MP.rkey(exits[t])
            if e not in cost:
                failed.append("%s->%s unreachable" % (s, t))
                continue
            pts = Net.path(prev, starts[s], e)
            L = polyline_length(pts)
            lens.append(L)
            longest = max(longest, L)
            hits = count_hits(counted, pts)
            mm = min(mm, len(hits))
            if L > CAP_ROUTE:
                failed.append("%s->%s length %.0f" % (s, t, L))
            if not route_ok(hits):
                failed.append("%s->%s missions %d" % (s, t, len(hits)))
    return longest, failed, pairs, lens, mm


def run_checks(out, plan):
    fails = []
    res = {}

    def chk(name, ok, detail=""):
        print(("PASS " if ok else "FAIL ") + name + (" - " + str(detail) if detail != "" else ""), flush=True)
        if not ok:
            fails.append(name)
        res[name] = dict(ok=bool(ok), detail=str(detail))

    poly = {r["id"]: [tuple(p) for p in r["polygon"]] for r in out["regions"] if r.get("polygon") and r["id"] in ("elf", "human", "dwarf", "orc", "war")}
    coast = [tuple(p) for p in out["coast"]]
    lakes = out["lakes"]
    pois = {p["id"]: p for p in out["pois"]}
    starts = {s["id"]: (s["x"], s["z"]) for s in out["spawns"]}
    exits = {e["tag"]: (e["x"], e["z"]) for e in out["extractions"]}
    removed = sorted(set(plan.exits) - set(exits), key=lambda t: int(t[1:]))
    res["_removed_exits"] = removed  # exits that would serve no start
    # 1 nothing dropped
    miss = [k for k in plan.pois if k not in pois] + [k for k in plan.starts if k not in starts]
    miss += [m["id"] for m in plan.missions if m["id"] not in {x["id"] for x in out["missions"]}] + [z["id"] for z in plan.zones if z["id"] not in {x["id"] for x in out["zones"]}]
    chk("nothing dropped (sites, starts, missions, zones; %d exits, removed ones listed)" % EXIT_TOTAL, not miss and len(pois) == len(plan.pois) and len(exits) == EXIT_TOTAL,
        "%d sites, %d starts, %d exits, %d missions, %d zones; missing %s" % (len(pois), len(starts), len(exits), len(out["missions"]), len(out["zones"]), miss[:5]))
    # 2 nothing stale (offsets to the host are unchanged, nothing sits on an old position)
    stale = []
    delta = out["_input"]["delta"]
    for pid, p in plan.pois.items():
        n = pois[pid]
        if p.get("gate") and (abs((n["gate"][0] - n["x"]) - (p["gate"][0] - p["x"])) > 0.3 or abs((n["gate"][1] - n["z"]) - (p["gate"][1] - p["z"])) > 0.3):
            stale.append("gate " + pid)
    for lz in out["loot_zones"]:
        if abs(lz["x"] - pois[lz["poi"]]["x"]) > 0.3 or abs(lz["z"] - pois[lz["poi"]]["z"]) > 0.3:
            stale.append("loot " + lz["id"])
    om = {m["id"]: m for m in plan.missions}
    for m in out["missions"]:
        o = om[m["id"]]
        if o.get("site") and o.get("at"):
            ho, hn = plan.pois[o["site"]], pois[o["site"]]
            if abs((m["at"][0] - hn["x"]) - (o["at"][0] - ho["x"])) > 0.3 or abs((m["at"][1] - hn["z"]) - (o["at"][1] - ho["z"])) > 0.3:
                stale.append("mission at " + m["id"])
        if o.get("at") and dist(tuple(o["at"]), tuple(m["spot"])) < 1.0:
            stale.append("mission still on old spot " + m["id"])
    v = out["volcano"]
    for so, sn in zip(plan.ov["volcano"]["spots"], v["spots"]):
        if abs((sn["at"][0] - v["x"]) - (so["at"][0] - plan.ov["volcano"]["x"])) > 0.3:
            stale.append("volcano spot " + so["id"])
    for po, pn in zip(plan.ov["volcano"]["paths"], v["paths"]):
        if abs((pn["points"][0][0] - v["x"]) - (po["points"][0][0] - plan.ov["volcano"]["x"])) > 0.3:
            stale.append("volcano path " + po["id"])
    oldpos = {(round(p["x"], 1), round(p["z"], 1)) for p in plan.pois.values()} | {(round(s["x"], 1), round(s["z"], 1)) for s in plan.starts.values()}
    on_old = [k for k, p in pois.items() if (round(p["x"], 1), round(p["z"], 1)) in oldpos and k != "castle_x"]
    chk("nothing stale (gate, loot zones, mission spots, volcano spots/paths keep their offset; no site on an old position)", not stale and not on_old,
        "stale %s, on old position %s" % (stale[:5], on_old[:5]))
    chk("padY marked invalid on all sites", all(p["padY"] is None and p["padYValid"] is False for p in pois.values()), "%d sites" % len(pois))
    # 3 sites in realm and on land
    bad = []
    for pid, p in pois.items():
        if pid in WATER_SITES:
            lk = lakes[0] if "spiegel" in pid or "wasser" in pid else lakes[1]
            ok = in_poly((p["x"], p["z"]), coast) and (((p["x"] - lk["x"]) / (lk["rx"] * 1.4)) ** 2 + ((p["z"] - lk["z"]) / (lk["rz"] * 1.4)) ** 2 < 1)
        else:
            ok = circle_in(poly[p["realm"]], p["x"], p["z"], p["radius"]) and circle_in(coast, p["x"], p["z"], p["radius"]) and \
                not any(((p["x"] - lk["x"]) / (lk["rx"] + p["radius"])) ** 2 + ((p["z"] - lk["z"]) / (lk["rz"] + p["radius"])) ** 2 < 1 for lk in lakes)
        if not ok:
            bad.append(pid)
    chk("every site inside its realm polygon and on land (footprint circle; harbours/water city exempt)", not bad, "%d of %d wrong %s" % (len(bad), len(pois), bad[:6]))
    # realm of non-bandit sites = its race
    wrong = [k for k, p in pois.items() if p["race"] in REALMS and p["kind"] != "burnt" and p["realm"] != p["race"]]
    chk("non-bandit sites stay in the realm of their race (burnt villages go to the war zone)", not wrong, wrong[:5])
    # 4 overlap
    ids = sorted(pois)
    worst = (1e9, None)
    for i, a in enumerate(ids):
        for b in ids[i + 1:]:
            g = dist((pois[a]["x"], pois[a]["z"]), (pois[b]["x"], pois[b]["z"])) - pois[a]["radius"] - pois[b]["radius"]
            if g < worst[0]:
                worst = (g, (a, b))
    chk("no footprint overlap between sites", worst[0] >= 0, "smallest gap %.1f studs %s" % (worst[0], worst[1]))
    # 5 starts
    per = {}
    for sid, p in starts.items():
        r = next((k for k in REALMS if in_poly(p, poly[k])), None)
        per.setdefault(r, []).append(sid)
    gap = min(dist(starts[a], starts[b]) for a in starts for b in starts if a < b)
    edge = min(dist(starts[s], (p["x"], p["z"])) - p["radius"] for s in starts for p in pois.values() if p["kind"] in ("camp", "village", "castle", "burnt", "surprise"))
    land_ok = all(in_poly(p, coast) and not any(((p[0] - lk["x"]) / lk["rx"]) ** 2 + ((p[1] - lk["z"]) / lk["rz"]) ** 2 < 1 for lk in lakes) for p in starts.values())
    chk("starts: 4 per realm, on land, 600 apart, 220 to site edges", all(len(per.get(r, [])) == 4 for r in REALMS) and gap >= 600 and edge >= 220 and land_ok,
        "per realm %s, min spacing %.0f, min edge gap %.0f" % ({k: len(v) for k, v in per.items()}, gap, edge))
    # 6 roads connected
    net = Net(out["roads"])
    nodes = [MP.rkey((p["x"], p["z"])) for k, p in pois.items() if k != "res_wasserstadt"] + [MP.rkey(p) for p in starts.values()] + [MP.rkey(p) for p in exits.values()]
    seen, st = set(), [nodes[0]]
    seen.add(nodes[0])
    while st:
        u = st.pop()
        for v, _ in net.adj.get(u, ()):
            if v not in seen:
                seen.add(v)
                st.append(v)
    lost = [n for n in nodes if n not in seen]
    chk("road graph connected (all sites except the water city, starts, exits)", not lost and len(seen) > 0, "%d vertices, %d of %d key nodes not reached %s" % (len(seen), len(lost), len(nodes), lost[:3]))
    # 7 roads vs water, lava, walls
    solid = [([tuple(p) for p in seg], c["width"]) for c in out["chains"] for seg in MP.chain_segments(c)]
    riv = [([tuple(p) for p in r["points"]], r["width"]) for r in out["rivers"]] + [([tuple(p) for p in lv["points"]], lv["width"]) for lv in out["lava"] if lv.get("kind") == "stream"]
    spans = [(tuple(b["from"]), tuple(b["to"])) for b in out["bridges"]]
    sea = wet = wall = 0
    grid = {}
    for kind, items in (("w", riv), ("s", solid)):
        for pl, w in items:
            for q in dense(pl, 10.0):
                grid.setdefault((int(q[0] // 100), int(q[1] // 100)), []).append((q[0], q[1], w / 2 + 3, kind))
    for rd in out["roads"]:
        pts = [tuple(p) for p in rd["points"]]
        for p in dense(pts, 12.0):
            if not in_poly(p, coast) or any(((p[0] - lk["x"]) / lk["rx"]) ** 2 + ((p[1] - lk["z"]) / lk["rz"]) ** 2 < 1 for lk in lakes):
                sea += 1
            gx, gz = int(p[0] // 100), int(p[1] // 100)
            kinds = set()
            for a in (gx - 1, gx, gx + 1):
                for b in (gz - 1, gz, gz + 1):
                    for qx, qz, c, kd in grid.get((a, b), ()):
                        if math.hypot(p[0] - qx, p[1] - qz) <= c:
                            kinds.add(kd)
            if "w" in kinds and not any(seg_dist(p, a, b) <= 12 for a, b in spans):
                wet += 1
            if "s" in kinds and not any(dist(p, tuple(tp)) <= rd.get("tunnel_r", 0) for tp in rd.get("tunnels", [])):
                wall += 1
    chk("roads cross water/lava/mountain walls only at bridges/passes", sea == 0 and wet == 0 and wall == 0,
        "%d bridges, samples in sea/lake %d, in river/lava off-bridge %d, in mountain wall %d" % (len(out["bridges"]), sea, wet, wall))
    left = unjoined_crossings(out["roads"], out["bridges"])
    chk("no road crossing or T touch without a junction (tunnels and bridge spans excepted)", not left, "%d %s" % (len(left), [x[0] for x in left[:6]]))
    # 8 exits
    win = {s: [t for t, e in exits.items() if MP.COUNT_MIN <= dist(starts[s], e) <= MP.COUNT_MAX] for s in starts}
    few = {s: len(v) for s, v in win.items() if len(v) < 2}
    chk("each start has >= 2 exits at 1200..2500", not few, "min %d exits, short: %s, %d exits placed" % (min(len(v) for v in win.values()), few, len(exits)))
    dmin = min((dist(starts[s], e) for s in starts for e in exits.values()), default=0)
    emin = min((dist(exits[a], exits[b]) for a in exits for b in exits if a < b), default=0)
    chk("every exit >= 1200 from every start, exits >= 500 apart", dmin >= 1200 and emin >= 500, "nearest exit-start %.0f, nearest exit-exit %.0f" % (dmin, emin))
    bad = [t for t, e in exits.items() if not in_poly(e, coast)]
    chk("exits on land", not bad, bad)
    # 9 routes
    counted = [(m["id"], tuple(m["spot"])) for m in out["missions"] if MP.is_counted(m)]
    longest, failed, pairs, lens, mm = route_results(net, starts, exits, win, counted)
    chk("route length (start -> exit, road) <= 4000", not [f for f in failed if "length" in f or "unreach" in f], "%d pairs, longest %.0f, mean %.0f" % (pairs, longest, sum(lens) / max(1, len(lens))))
    chk("per route >= 2 counted missions within 150 studs, at 15-90%, 300 apart", not [f for f in failed if "missions" in f],
        "%d of %d pairs fail (min hits %d) %s" % (len([f for f in failed if "missions" in f]), pairs, mm, [f for f in failed if "missions" in f][:8]))
    good = {s: 0 for s in starts}
    bad_pairs = sorted({f.split()[0] for f in failed})
    for s in starts:
        good[s] = sum(1 for t in win[s] if "%s->%s" % (s, t) not in bad_pairs)
    res["_bad_pairs"] = bad_pairs
    chk("zero bad start-exit pairs (route <= 4000 and >= 2 missions) in the 1200..2500 band", not bad_pairs, "%d of %d bad" % (len(bad_pairs), pairs))
    chk("each start has >= 2 good exits", min(good.values()) >= 2, "min %d, short %s" % (min(good.values()), {k: v for k, v in good.items() if v < 2}))
    served = {t for s in starts for t in win[s] if "%s->%s" % (s, t) not in bad_pairs}
    idle = sorted(set(exits) - served)
    chk("every exit is good for >= 1 start", not idle, "%d of %d serve no start %s" % (len(idle), len(exits), idle))
    away = [e["tag"] for e in out["extractions"] if not in_poly((e["x"], e["z"]), poly[e["homeRealm"]])]
    per_home = {r: sum(1 for e in out["extractions"] if e["homeRealm"] == r) for r in REALMS}
    chk("every exit lies in the realm named as homeRealm", not away, "outside %s, per realm %s" % (away, per_home))
    per_start = {r: sum(1 for s in out["spawns"] if s["region"] == r) for r in REALMS}
    chk("%d starts per realm" % STARTS_PER_REALM, all(n == STARTS_PER_REALM for n in per_start.values()), per_start)
    chk("%d exits, %d to %d per realm" % (EXIT_TOTAL, EXIT_REALM_MIN, EXIT_REALM_MAX),
        len(exits) == EXIT_TOTAL and all(EXIT_REALM_MIN <= n <= EXIT_REALM_MAX for n in per_home.values()), per_home)
    # 10 geography on land
    bad = [r["id"] for r in out["rivers"] if not all(in_poly(tuple(p), coast) for p in r["points"])]
    bad += [lv["id"] for lv in out["lava"] if lv.get("kind") == "stream" and not all(in_poly(tuple(p), poly["orc"]) or in_poly(tuple(p), poly["war"]) for p in lv["points"])]
    bad += [lk["id"] for lk in out["lakes"] if not circle_in(coast, lk["x"], lk["z"], max(lk["rx"], lk["rz"]) + 100)]
    chk("rivers, lava streams and lakes lie on land (lava in the orc realm)", not bad, bad)
    isl = [i["id"] for i in out["islets"] if any(in_poly(tuple(p), coast) for p in i["polygon"]) or any(abs(c) > 6656 for p in i["polygon"] for c in p)]
    chk("islets are in the sea and inside the map", not isl, "%d islets %s" % (len(out["islets"]), isl))
    ex = max(abs(c) for p in coast for c in p)
    chk("coast inside the map", ex <= 6656, "max |coordinate| %.0f" % ex)
    # 11 zones against the NEW water / roads / walls
    zp = zone_conflicts(out)
    res["_zone_conflicts"] = zp
    zr = [x for x in zp if " overlaps road " in x]
    zs = [x for x in zp if " overlaps start/exit " in x]
    chk("zones: no road overlaps a zone (own base_ref roads excepted)", not zr, "%d %s" % (len(zr), zr[:6]))
    chk("zones: no start or exit overlaps a zone", not zs, "%d %s" % (len(zs), zs[:6]))
    print("OPEN zone conflicts (%d): %s" % (len(zp), zp))
    # 12 camps near every start
    camps = [(p["x"], p["z"]) for p in out["pois"] if p["kind"] == "camp"]
    nc = {sid: sum(1 for c in camps if dist(pos, c) <= 900.0) for sid, pos in starts.items()}
    low = {k: v for k, v in nc.items() if v < 2}
    res["_camp_short"] = sorted(low)
    chk("each start has >= 2 camps within 900 studs", not low, "short %s, min %d" % (low, min(nc.values())))
    # 13 connectivity
    comp = components_of(out["roads"])
    keyn = [("start " + k, v) for k, v in starts.items()] + [("exit " + k, v) for k, v in exits.items()] + \
           [("site " + k, (p["x"], p["z"])) for k, p in pois.items() if p["kind"] in ("castle", "village") and k != "res_wasserstadt"]
    main_comp = max(comp.values(), key=len) if comp else set()
    lost = [n for n, pos in keyn if MP.rkey(pos) not in main_comp and min((dist(pos, q) for q in main_comp), default=1e9) > 60.0]
    stubless = [k for k in starts if not any(rd.get("endpoints", [None, None])[1] == k for rd in out["roads"])]
    res["_connectivity"] = dict(nodes=len(keyn), unreached=len(lost), starts_without_trail=len(stubless), exceptions=["res_wasserstadt: stilt city on the lake, reached by jetties from the shore, not a road node"])
    chk("connectivity: every start, exit and settlement on one road/trail network", not lost and not stubless,
        "%d key nodes, %d unreached %s, starts without trail %s; exception: res_wasserstadt (on the lake)" % (len(keyn), len(lost), lost[:4], stubless))
    # 13b the same on the roads that get built (world.json "build")
    built = [rd for rd in out["roads"] if rd["build"]]
    bnet = Net(built)
    bcomp = components_of(built)
    bmain = max(bcomp.values(), key=len) if bcomp else set()
    blost = [n for n, pos in keyn if MP.rkey(pos) not in bmain and min((dist(pos, q) for q in bmain), default=1e9) > 60.0]
    pieces = len({frozenset(c) for c in bcomp.values()})
    chk("build roads: every start, exit and settlement on one network", not blost and pieces == 1,
        "%d of %d roads, %d pieces, unreached %s" % (len(built), len(out["roads"]), pieces, blost[:4]))
    notrail = sorted(k for k, p in pois.items() if k != "res_wasserstadt" and MP.rkey((p["x"], p["z"])) not in bmain)
    res["_sites_without_build_trail"] = notrail
    major = [k for k in notrail if pois[k]["kind"] not in MINOR_KINDS]
    chk("build roads: only camps, burnt villages, surprises and reserves lose their trail", not major,
        "%d sites without a built trail (listed in meta.open_findings), others %s" % (len(notrail), major[:4]))
    wrong = [b["road"] for b in out["bridges"] if b["build"] != any(rd["id"] == b["road"] for rd in built)]
    chk("build flags: every bridge follows its road", not wrong,
        "%d of %d bridges built" % (sum(b["build"] for b in out["bridges"]), len(out["bridges"])))
    _, bfailed, bpairs, _, _ = route_results(bnet, starts, exits, win, counted)
    chk("build roads: zero bad start-exit pairs (reachable, <= 4000, >= 2 missions)", not bfailed and bpairs == pairs,
        "%d of %d bad %s" % (len(bfailed), bpairs, bfailed[:6]))
    # 14 rivers: proper source and end
    rv_rep, rv_bad = {}, []
    chain_pl = [([tuple(q) for q in ch["points"]], ch["width"]) for ch in out["chains"]]
    for r in out["rivers"]:
        pts = [tuple(q) for q in r["points"]]
        a, b = pts[0], pts[-1]
        src = None
        for pl, w in chain_pl:
            if MP.poly_dist(a, pl) <= w / 2 + 150:
                src = "mountain chain"
        for lk in lakes:
            if ((a[0] - lk["x"]) / (lk["rx"] + 150)) ** 2 + ((a[1] - lk["z"]) / (lk["rz"] + 150)) ** 2 <= 1:
                src = "lake outflow " + lk["id"]
        for o in out["rivers"]:
            if o is not r and MP.poly_dist(a, [tuple(q) for q in o["points"]]) < 120:
                src = "branch of " + o["id"]
        end = None
        if MP.poly_dist(b, coast) < 200:
            end = "sea"
        for lk in lakes:
            if ((b[0] - lk["x"]) / (lk["rx"] + 150)) ** 2 + ((b[1] - lk["z"]) / (lk["rz"] + 150)) ** 2 <= 1:
                end = "lake " + lk["id"]
        for o in out["rivers"]:
            if o is not r and MP.poly_dist(b, [tuple(q) for q in o["points"]]) < 120:
                end = "joins " + o["id"]
        rv_rep[r["id"]] = dict(source=src, end=end, length=round(polyline_length(pts)))
        if not src or not end:
            rv_bad.append("%s source=%s end=%s" % (r["id"], src, end))
    res["_rivers"] = rv_rep
    chk("rivers: source (chain/lake/other river) and mouth (sea/lake/other river) for every river", not rv_bad, "%d rivers, bad %d: %s" % (len(rv_rep), len(rv_bad), rv_bad))
    res["_route_numbers"] = dict(pairs=pairs, longest=round(longest), too_long=len([f for f in failed if "length" in f or "unreach" in f]), few_missions=len([f for f in failed if "missions" in f]))
    print("NOT RUN: " + NOTE_NOT_RUN)
    return fails, res, dict(pairs=pairs, longest=longest)


def summary(out):
    per = {}
    for r in REALMS + ("war",):
        per[r] = dict(sites=sum(1 for p in out["pois"] if p["realm"] == r), starts=0, exits=0, missions=0)
    for s in out["spawns"]:
        per[s["region"]]["starts"] += 1
    poly = {r["id"]: [tuple(p) for p in r["polygon"]] for r in out["regions"] if r.get("polygon") and r["id"] in per}
    for e in out["extractions"]:
        for r in per:
            if in_poly((e["x"], e["z"]), poly[r]):
                per[r]["exits"] += 1
    for m in out["missions"]:
        for r in per:
            if in_poly(tuple(m["spot"]), poly[r]):
                per[r]["missions"] += 1
                break
    print("SUMMARY per realm (by position): " + json.dumps(per))
    print("SUMMARY totals: %d sites, %d starts, %d exits, %d missions, %d roads, %d bridges, %d rivers, %d lakes, %d chains, %d islets" % (
        len(out["pois"]), len(out["spawns"]), len(out["extractions"]), len(out["missions"]), len(out["roads"]), len(out["bridges"]), len(out["rivers"]), len(out["lakes"]), len(out["chains"]), len(out["islets"])))


def main(argv):
    check_only = "--check" in argv
    out = build()
    for line in out["_log"]:
        print("LOG " + line)
    plan = out["_input"]["plan"]
    fails, res, extra = run_checks(out, plan)
    summary(out)
    out["checks"] = {k: v for k, v in res.items() if not k.startswith("_")}
    out["meta"]["open_findings"] = {k[1:]: v for k, v in res.items() if k.startswith("_")}
    out["meta"]["open_findings"]["height_and_footpath_checks"] = "open: no heightmap for this layout"
    del out["_input"], out["_log"]
    if not check_only:
        os.makedirs(OUT_DIR, exist_ok=True)
        with open(OUT_FILE, "w", encoding="utf-8", newline="\n") as fh:
            json.dump(out, fh, ensure_ascii=False, indent=1)
        print("wrote " + os.path.relpath(OUT_FILE, ROOT))
    print("RESULT: %d check(s) failed %s" % (len(fails), fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
