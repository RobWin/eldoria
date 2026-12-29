#!/usr/bin/env python3
"""Two elf tree-city layouts from the existing env-elfland-* modules (plain Python, no Blender, no new module).

  py -I tools/gen/elfland_city.py [--out DIR]        (CI: python3 -I; default folder: tools/gen)

Writes elfland_city_baum1.json (ring of eight giant trees around a heart tree) and elfland_city_baum2.json (elongated chain
of seven giant trees on both sides of a moon-water glade). Same input, same bytes: tests/elfland.test.mjs runs it again and compares.

Inputs, never edited: zones z_elf_baum1 / z_elf_baum2 of docs/maps/masterplan/overlay.json, the PLANNED heights of the compact
map (tools/design/masterplan.py load_heights; that terrain is not built yet) and the sockets in assets/specs/env-elfland-*.json.

Layout coordinates: studs, x east, y north, z up, origin = zone centre, z = 0 at `transform.datum` map height. The map is x east,
y up, z south, so map = (zone.x + x, datum + z, zone.z - y); a yaw (counter clockwise seen from above) keeps its value as a
rotation about the map's up axis. That is a proper rotation, nothing is mirrored.
Everything is designed in its own frame (centre 0/0) and then turned by 0/90/180/270 degrees and shifted by multiples of 8 studs onto
the flattest window of the zone. Ring edges only open every 90 degrees, so all links run along the two axes of that frame.
Importing this module has no side effect.
"""
import json
import math
import random
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
P = "env-elfland-"
LIFT = 0.5                      # finished ground above the graded pad (thickness of the ground tiles)
STEP = 8                        # tree bases and platform levels, studs
LEVEL = 32                      # between two platform levels = one full spiral turn
ROOT_H, SEG_H, FORK_H = 24, 32, 24
RING_OUT = 25.5
TREE_PAD, STAIR_PAD = 34.0, 40.0      # radius of the graded pad under a giant tree (with a ground stair: 40)
E_, N_, W_, S_ = 0, 90, 180, 270      # ring openings (directions in the design frame)
CELL = 8                        # grid of the recorded planned heights


def rot(x, y, deg):
    k = round(deg) % 360
    if k % 90 == 0:                                   # exact quarter turns, no 6e-17 noise
        return ((x, y), (-y, x), (-x, -y), (y, -x))[k // 90]
    a = math.radians(deg)
    return x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)


def polar(r, deg):
    return r * math.cos(math.radians(deg)), r * math.sin(math.radians(deg))


def r3(v):
    return round(v, 3) + 0.0


def load_specs():
    return {p.stem: json.loads(p.read_text(encoding="utf-8")) for p in sorted((REPO / "assets" / "specs").glob(P + "*.json"))}


def planned_at(lay, x, y):
    """Planned (ungraded) height at a layout position, bilinear from the recorded grid, relative to the datum."""
    t = lay["terrain"]
    n, c, o = t["count"], t["cellStuds"], t["originStuds"]
    fx, fy = min(max((x - o) / c, 0), n - 1.001), min(max((y - o) / c, 0), n - 1.001)
    i, j = int(fx), int(fy)
    u, v, g = fx - i, fy - j, t["plannedZ"]
    return (g[j][i] * (1 - u) + g[j][i + 1] * u) * (1 - v) + (g[j + 1][i] * (1 - u) + g[j + 1][i + 1] * u) * v


def ground_at(lay, x, y, blend=16.0):
    """Requested ground: flat pads, a short blend around them, the planned height elsewhere."""
    h, best = planned_at(lay, x, y), None
    for p in lay["pads"]:
        d = math.hypot(x - p["pos"][0], y - p["pos"][1]) - p["radius"]
        if d < blend and (best is None or d < best[0]):
            best = (d, p["z"] + LIFT)
    if best is None:
        return h
    t = max(0.0, best[0]) / blend
    return best[1] * (1 - t) + h * t


class City:
    def __init__(self, sp, planned, half, turn, shift):
        self.sp, self.planned, self.half, self.turn, self.shift = sp, planned, half, turn, shift
        self.items, self.by, self.joints, self.trees = [], {}, [], {}
        self.pads, self.huts, self.districts, self.under = [], [], {}, set()
        self.loot, self.enemies, self.entries, self.paths, self.views = [], [], [], [], {}

    # ---- frame
    def at(self, x, y):
        a, b = rot(x, y, self.turn)
        return a + self.shift[0], b + self.shift[1]

    def h(self, x, y):
        return self.planned(*self.at(x, y))

    # ---- items and sockets (design frame)
    def add(self, name, mod, x, y, z, yaw=0.0, **kw):
        assert name not in self.by, name
        assert P + mod in self.sp, mod
        it = {"name": name, "id": P + mod, "pos": [x, y, z], "yaw": yaw % 360, **kw}
        self.items.append(it)
        self.by[name] = it
        return name

    def sock(self, mod, s):
        return next(k for k in self.sp[mod]["sockets"] if k["name"] == s)

    def world(self, name, s):
        it = self.by[name]
        k = self.sock(it["id"], s)
        dx, dy = rot(k["position"][0], k["position"][1], it["yaw"])
        return it["pos"][0] + dx, it["pos"][1] + dy, it["pos"][2] + k["position"][2], (k.get("yawDeg") or 0) + it["yaw"]

    def join(self, a, sa, b, sb):
        pa, pb = self.world(a, sa), self.world(b, sb)
        d = math.dist(pa[:3], pb[:3])
        assert d <= 0.05, f"{a}.{sa} / {b}.{sb} off by {d:.2f}"
        self.joints.append([a, sa, b, sb])

    def attach(self, name, mod, a, sa, sb, facing=True, yaw=0.0):
        """Place `mod` so that its socket sb meets socket sa of item a (facing it) and join the two."""
        x, y, z, dr = self.world(a, sa)
        k = self.sock(P + mod, sb)
        yw = dr + 180 - (k.get("yawDeg") or 0) if facing else yaw
        dx, dy = rot(k["position"][0], k["position"][1], yw)
        self.add(name, mod, x - dx, y - dy, z - k["position"][2], yw)
        self.join(a, sa, name, sb)
        return name

    # ---- trees
    def tree(self, t, x, y, n, crown, ground_yaw=None):
        """Giant tree (same recipe as giant_tree_items in elfland_kit.py, which needs Blender): root, n trunks, fork, crowns."""
        rng = random.Random(f"tree {t}")
        base = STEP * round(self.h(x, y) / STEP)
        yaw = 0.0 if ground_yaw is None else ground_yaw
        rad = TREE_PAD if ground_yaw is None else STAIR_PAD
        self.trees[t] = {"x": x, "y": y, "base": base, "n": n, "yaw": yaw}
        pad = self.pad(f"{t}.pad", x, y, rad, base, "tree")
        z = base + LIFT
        self.add(f"{t}.root", "tree-root-base", x, y, z, yaw, grounded=True, pad=pad)
        prev, pz = f"{t}.root", z + ROOT_H
        for i in range(n):
            self.add(f"{t}.t{i}", "tree-trunk-" + "ab"[i % 2], x, y, pz, yaw)
            self.join(prev, "top", f"{t}.t{i}", "bottom")
            prev, pz = f"{t}.t{i}", pz + SEG_H
        self.add(f"{t}.fork", "tree-fork-top", x, y, pz, yaw)
        self.join(prev, "top", f"{t}.fork", "bottom")
        self.add(f"{t}.crown", f"tree-crown-{crown}", x, y, pz + FORK_H, 90 * rng.randrange(4))
        self.join(f"{t}.fork", "crown", f"{t}.crown", "base")
        lobes = ("green", "gold", "blossom", "green")
        for ri, dz in enumerate((48, 24)):
            for k in range(4):
                ln = f"{t}.l{ri}{k}"
                tn, m = self.mount(t, pz - dz)
                self.add(ln, "tree-limb-b", x, y, pz - dz, 90 * k + (22 if ri == 0 else 67) + rng.uniform(-6, 6))
                self.join(tn, m, ln, "mount")
                big = ri == 0 and k % 2 == 0
                self.attach(ln + ".c", "tree-crown-" + (("green" if k == 0 else crown) if big else "lobe-" + lobes[(k + ri) % 4]), ln, "crown", "base", False, 90 * rng.randrange(4))

    def mount(self, t, z):
        """Trunk item and socket name at height z."""
        rel = z - self.trees[t]["base"] - LIFT - ROOT_H
        i, m = int(rel // SEG_H), int(round(rel % SEG_H))
        assert rel >= 0 and i < self.trees[t]["n"] and m % STEP == 0, f"{t}: no trunk socket at {z}"
        return f"{t}.t{i}", f"mount-{m}"

    def pad(self, name, x, y, radius, z, kind):
        """Grading request: a flat circle at height z."""
        hs = [self.h(x + a * radius / 4, y + b * radius / 4) for a in range(-4, 5) for b in range(-4, 5) if a * a + b * b <= 16]
        for p in self.pads:
            assert math.hypot(p["x"] - x, p["y"] - y) >= p["radius"] + radius - 0.01, f"pad {name} overlaps {p['name']}"
        self.pads.append({"name": name, "x": x, "y": y, "radius": radius, "z": z, "kind": kind, "planned": self.h(x, y), "lo": min(hs), "hi": max(hs)})
        return name

    # ---- platforms
    def ring(self, t, lv, z, missing=(), arrive=None):
        """Ring quarters on tree t; `missing` = opening directions left out (a stair passes there)."""
        c = self.trees[t]
        names = {}
        for d in (E_, N_, W_, S_):
            if d in missing:
                continue
            nm = self.add(f"{t}.{lv}.{'ENWS'[d // 90]}", "platform-ring-quarter", c["x"], c["y"], z, d - 45)
            self.join(*self.mount(t, z), nm, "mount")
            names[d] = nm
        for d, nm in names.items():
            if (d + 90) % 360 in names:
                self.join(nm, "end", names[(d + 90) % 360], "start")
        self.districts[f"{t}.{lv}"] = {"kind": "tree", "level": lv, "items": list(names.values())}
        return names

    def stairs(self, t, tag, z0, start, count, a=None, b=None, grounded=False):
        """`count` spiral quarters from angle `start` at z0, from ring quarter a (end) to ring quarter b (start)."""
        c, prev = self.trees[t], None
        for k in range(count):
            z = z0 + STEP * k
            nm = self.add(f"{t}.{tag}{k}", "stair-spiral-quarter", c["x"], c["y"], z, start + 90 * k, **({"grounded": True, "pad": f"{t}.pad"} if grounded and k == 0 else {}))
            self.under.add((t, (start + 90 * k + 45) % 360, z))
            if z - c["base"] - LIFT >= ROOT_H:
                self.join(*self.mount(t, z), nm, "mount")
            if prev:
                self.join(prev, "end", nm, "start")
            elif a:
                self.join(a, "end", nm, "start")
            prev = nm
        self.join(prev, "end", b, "start")

    def edge_rail(self, t, lv, z, angle, side):
        """Railing on an open radial ring edge (side +1: beyond the end of a quarter, -1: before its start)."""
        c = self.trees[t]
        dx, dy = rot(17.2, 0.6 * side, angle)
        self.add(f"{t}.{lv}.edgerail", "platform-railing-16", c["x"] + dx, c["y"] + dy, z - 0.4, angle - 180)

    def run(self, tag, a, parts, b=None):
        """Chain of modules from (item, socket) a to b; each part is (module, in socket, out socket[, name])."""
        cur, names = a, []
        for i, part in enumerate(parts):
            mod, si, so = part[:3]
            nm = self.attach(part[3] if len(part) > 3 else f"{tag}.{i}", mod, cur[0], cur[1], si)
            names.append(nm)
            if mod.startswith("platform-deck"):
                self.districts[nm] = {"kind": "junction", "level": tag.split(".")[0], "items": [nm]}
            cur = (nm, so)
        if b:
            self.join(cur[0], cur[1], b[0], b[1])
        return names

    def supports(self, t, deck, zc):
        for lab, sx in (("L", -1), ("R", 1)):
            wx, wy, _, _ = self.world(deck, "support" + lab)
            c = self.trees[t]
            ln = self.add(f"{deck}.limb{lab}", "tree-limb-a", c["x"], c["y"], zc - 8, math.degrees(math.atan2(wy - c["y"], wx - c["x"])))
            self.join(*self.mount(t, zc - 8), ln, "mount")
            self.join(ln, "tip", deck, "support" + lab)
            dx, dy = rot(32, 0, self.by[ln]["yaw"])
            self.add(f"{ln}.lamp", "lantern-hanging", c["x"] + dx, c["y"] + dy, zc - 10.8)

    def on(self, name, x, y):
        it = self.by[name]
        dx, dy = rot(x, y, it["yaw"])
        return it["pos"][0] + dx, it["pos"][1] + dy, it["pos"][2]

    def hut_deck(self, t, lv, ring, d, tier=2):
        """Walkway and deck-32 on two limbs with a house pad; the hut is a placeholder outside `items`."""
        nm = f"{t}.{lv}.hut{'ENWS'[d // 90]}"
        wk = self.attach(nm + ".walk", "walkway-straight-16", ring[d], "out", "s")
        deck = self.attach(nm + ".deck", "platform-deck-32", wk, "n", "walk-s")
        z = self.by[deck]["pos"][2]
        self.supports(t, deck, z)
        self.districts[f"{t}.{lv}"]["items"] += [wk, deck]
        for i, (x, y) in enumerate(((-13.7, 2), (13.7, 2))):
            px, py, _ = self.on(deck, x, y)
            self.add(f"{deck}.post{i}", "lantern-post", px, py, z, self.by[deck]["yaw"])
        for i, (x, y) in enumerate(((-13.6, -13.6), (13.6, -13.6))):
            px, py, _ = self.on(deck, x, y)
            self.add(f"{deck}.banner{i}", "banner-leaf", px, py, z, self.by[deck]["yaw"])
        px, py, pz, _ = self.world(deck, "pad")
        self.huts.append({"name": nm, "deck": deck, "socket": "pad", "pos": [px, py, pz], "yaw": self.by[deck]["yaw"], "placeholder": True})
        self.loot.append({"name": nm + ".loot", "on": deck, "pos": [px, py, pz + 1.0], "tier": tier, "where": "inside the house on this pad"})

    def balcony(self, ring, d, tier=1):
        """Closes a free ring opening with a short closed landing (lookout with loot)."""
        nm = self.attach(ring[d] + ".balcony", "stair-landing-end", ring[d], "out", "in")
        t, lv = ring[d].split(".")[:2]
        self.districts[f"{t}.{lv}"]["items"].append(nm)
        x, y, z = self.on(nm, 0, 1.0)
        self.loot.append({"name": nm + ".loot", "on": nm, "pos": [x, y, z], "tier": tier, "where": "lookout at the end of the landing"})

    def dress_rings(self):
        """Lanterns under ring edges where no stair turn passes below."""
        for it in list(self.items):
            if it["id"] != P + "platform-ring-quarter":
                continue
            t, d, z = it["name"].split(".")[0], (it["yaw"] + 45) % 360, it["pos"][2]
            if any(u[0] == t and round(u[1] - d) % 360 == 0 and z - 24 <= u[2] < z for u in self.under):
                continue
            for da in (22, 68):
                dx, dy = polar(RING_OUT - 0.5, it["yaw"] + da)
                self.add(f"{it['name']}.lamp{da}", "lantern-hanging", it["pos"][0] + dx, it["pos"][1] + dy, z - 2.6)

    def dress_decks(self):
        """Railings on every deck edge without a walk joint, short ones beside the openings of a deck-32."""
        used = {(j[i], j[i + 1]) for j in self.joints for i in (0, 2)}
        for it in list(self.items):
            for e in "senw":
                if it["id"] == P + "platform-deck-16":
                    socks = [] if (it["name"], "walk-" + e) in used else [f"rail16-{e}+0"]
                elif it["id"] == P + "platform-deck-32":
                    socks = [f"rail8-{e}{o}" for o in (("-12", "+12") if (it["name"], "walk-" + e) in used else ("-12", "-4", "+4", "+12"))]
                else:
                    continue
                for s in socks:
                    x, y, z, _ = self.world(it["name"], s)
                    yaw = it["yaw"] + (90 if e in "ew" else 0)
                    nm = self.add(f"{it['name']}.{s}", "platform-railing-16" if "16" in s else "platform-railing-8", x, y, z, yaw)
                    self.join(it["name"], s, nm, "mount")

    # ---- ground
    def site(self, name, mod, x, y, radius, yaw=0.0):
        """Free standing ground piece on its own small graded pad."""
        pad = self.pad(name + ".pad", x, y, radius, round(self.h(x, y)), "site")
        self.add(name, mod, x, y, round(self.h(x, y)) + LIFT, yaw, grounded=True, pad=pad)

    def on_pad(self, name, mod, t, r, ang, yaw=0.0):
        c = self.trees[t]
        dx, dy = polar(r, ang)
        self.add(name, mod, c["x"] + dx, c["y"] + dy, c["base"] + LIFT, yaw, grounded=True, pad=f"{t}.pad")

    def foot(self, t):
        """Signs of life at a ground stair: lanterns, banner, signpost, guard; returns the point in front of the first step."""
        c, a = self.trees[t], self.trees[t]["yaw"]
        for i, (r, da) in enumerate(((31, -16), (35, 14))):
            self.on_pad(f"{t}.foot.lantern{i}", "lantern-post", t, r, a + da)
        self.on_pad(f"{t}.foot.banner", "banner-leaf", t, 35, a + 26, a)
        self.on_pad(f"{t}.foot.sign", "signpost", t, 35, a - 30, a + 90)
        dx, dy = polar(36, a - 6)
        self.enemies.append({"name": f"{t}.foot.guard", "on": f"{t}.pad", "pos": [c["x"] + dx, c["y"] + dy, c["base"] + LIFT], "kind": "stair guard", "count": 3})
        return c["x"] + dx, c["y"] + dy

    def view(self, name, item, x, y, target):
        """Player height camera: 5 studs above a point on an item, looking at another item's origin (dz added)."""
        px, py, pz = self.on(item, x, y)
        tx, ty, tz = self.by[target[0]]["pos"]
        self.views[name] = {"eye": [px, py, pz + 5], "target": [tx, ty, tz + target[1]]}

    def guard(self, name, item, kind, count, x=0.0, y=0.0):
        px, py, pz = self.on(item, x, y)
        self.enemies.append({"name": name, "on": item, "pos": [px, py, pz], "kind": kind, "count": count})


BR, RO, WK, PO = ("bridge-arched-32", "s", "n"), ("bridge-rope-32", "s", "n"), ("walkway-straight-16", "s", "n"), ("bridge-portal", "s", "n")
LEFT, RIGHT, AHEAD = ("platform-deck-16", "walk-s", "walk-w"), ("platform-deck-16", "walk-s", "walk-e"), ("platform-deck-16", "walk-s", "walk-n")
PLAZA = ("platform-deck-32", "walk-s", "walk-n")


def trunks(base, top_level, minimum=4):
    """Trunk count so that the lowest limbs (fork - 54.6) stay clear of everything on the highest level near the tree."""
    return max(minimum, math.ceil((top_level + 62 - base - ROOT_H) / SEG_H))


# ------------------------------------------------------------------ city 1: ring around a heart tree
R1, D1 = 131.0, 97.5            # axis trees at 131 studs, diagonal trees at 97.5 / 97.5: links 25.5 + 64 + 8 and 25.5 + 8
TREES1 = {"heart": (0, 0), "east": (R1, 0), "north": (0, R1), "west": (-R1, 0), "south": (0, -R1),
          "ne": (D1, D1), "nw": (-D1, D1), "sw": (-D1, -D1), "se": (D1, -D1)}
LOW1 = ("south", "sw", "se")    # trees with the lower ring: should stand on the lowest ground


def levels1(base):
    low = max(max(base[t] for t in LOW1) + 32, max(base.values()) + 32 - LEVEL, max(base[t] for t in ("east", "west")) + 24 - LEVEL)
    return low


def city1(c, base):
    low = levels1(base) + LIFT
    up, top = low + LEVEL, low + 2 * LEVEL
    q = lambda t, z: int(round((z - LIFT - base[t]) / STEP))
    # arrival angle of the ground stair at its first ring; the tree is turned so that the first step lies in the free root quadrant
    arrive = {"sw": (-135, low), "se": (45, low), "ne": (225, up)}
    crown = {"heart": "gold", "east": "green", "north": "blossom", "west": "gold", "south": "green", "ne": "gold", "nw": "green", "sw": "blossom", "se": "green"}
    for t, (x, y) in TREES1.items():
        tl = top if t in ("heart", "east", "west") else up
        gy = (arrive[t][0] - 90 * q(t, arrive[t][1])) % 360 if t in arrive else None
        c.tree(t, x, y, trunks(base[t], tl), crown[t], gy)
    # main level: all nine trees
    U = {t: c.ring(t, "main", up, m) for t, m in (("heart", ()), ("north", ()), ("south", ()), ("nw", ()), ("east", (E_,)), ("west", (W_,)), ("sw", (E_,)), ("se", (W_,)), ("ne", (W_,)))}
    # low level: the three trees on the lowest ground; top level: heart, east and west
    L = {t: c.ring(t, "low", low, m) for t, m in (("south", ()), ("sw", (N_, W_)), ("se", (E_, S_)))}
    T = {t: c.ring(t, "top", top, m) for t, m in (("heart", ()), ("east", (S_,)), ("west", (N_,)))}
    # stairs
    c.stairs("sw", "ground", base["sw"] + LIFT, c.trees["sw"]["yaw"], q("sw", low), None, L["sw"][S_], True)
    c.stairs("sw", "up", low, 45, 4, L["sw"][E_], U["sw"][N_])
    c.stairs("se", "ground", base["se"] + LIFT, c.trees["se"]["yaw"], q("se", low), None, L["se"][N_], True)
    c.stairs("se", "up", low, 225, 4, L["se"][W_], U["se"][S_])
    c.stairs("ne", "ground", base["ne"] + LIFT, c.trees["ne"]["yaw"], q("ne", up), None, U["ne"][S_], True)
    c.stairs("east", "up", up, -45, 4, U["east"][S_], T["east"][E_])
    c.stairs("west", "up", up, 135, 4, U["west"][N_], T["west"][W_])
    for t, lv, z, ang, side in (("sw", "main", up, -45, 1), ("se", "main", up, 135, 1), ("ne", "main", up, 135, 1), ("east", "main", up, 45, -1), ("west", "main", up, 225, -1),
                                ("east", "top", top, 225, 1), ("west", "top", top, 45, 1)):
        c.edge_rail(t, lv, z, ang, side)
    # main level: spokes (80 studs) and the outer loop (64 studs, corner deck, diagonal tree)
    c.run("main.spokeE", (U["heart"][E_], "out"), [PO, BR, BR, PO], (U["east"][W_], "out"))
    c.run("main.spokeW", (U["heart"][W_], "out"), [PO, BR, BR, PO], (U["west"][E_], "out"))
    c.run("main.spokeN", (U["heart"][N_], "out"), [WK, PLAZA + ("main.marketN",), BR], (U["north"][S_], "out"))
    c.run("main.spokeS", (U["heart"][S_], "out"), [WK, PLAZA + ("main.marketS",), BR], (U["south"][N_], "out"))
    c.supports("heart", "main.marketN", up)
    c.supports("heart", "main.marketS", up)
    A, B, C = [BR, BR], [WK, RO, WK], [RO, RO]
    for tag, t, d, parts, turn, dt, dd in (("E.ne", "east", N_, B, LEFT, "ne", E_), ("E.se", "east", S_, A, RIGHT, "se", E_), ("N.ne", "north", E_, A, RIGHT, "ne", N_), ("N.nw", "north", W_, B, LEFT, "nw", N_),
                                           ("W.nw", "west", N_, A, RIGHT, "nw", W_), ("W.sw", "west", S_, C, LEFT, "sw", W_), ("S.sw", "south", W_, B, RIGHT, "sw", S_), ("S.se", "south", E_, C, LEFT, "se", S_)):
        c.run("main." + tag, (U[t][d], "out"), parts + [turn + (f"main.{tag}.corner",)], (U[dt][dd], "out"))
    # low level: south to sw on the outer side, south to se on the inner side
    c.run("low.S.sw", (L["south"][W_], "out"), C + [RIGHT + ("low.S.sw.corner",)], (L["sw"][S_], "out"))
    c.run("low.S.se", (L["south"][N_], "out"), [RIGHT + ("low.S.se.corner",)] + A, (L["se"][W_], "out"))
    # top level: rope bridges with a lookout deck in the middle
    c.run("top.E", (T["heart"][E_], "out"), [RO, AHEAD + ("top.E.lookout",), RO], (T["east"][W_], "out"))
    c.run("top.W", (T["heart"][W_], "out"), [RO, AHEAD + ("top.W.lookout",), RO], (T["west"][E_], "out"))
    # house pads and closed ends
    for t, lv, r, d, tier in (("north", "main", U, N_, 2), ("south", "main", U, S_, 2), ("nw", "main", U, E_, 2), ("sw", "main", U, N_, 1), ("ne", "main", U, S_, 1), ("se", "low", L, N_, 1),
                              ("east", "top", T, E_, 3), ("west", "top", T, W_, 3), ("heart", "top", T, N_, 4), ("heart", "top", T, S_, 4)):
        c.hut_deck(t, lv, r[t], d, tier)
    for r, d in ((U["nw"], S_), (U["se"], N_), (L["south"], E_), (L["south"], S_), (L["sw"], E_), (T["east"], N_), (T["west"], S_)):
        c.balcony(r, d, 2 if ".top." in r[d] else 1)
    # doors in the trunks, hanger over the heart ring
    for t, z, yaw in (("heart", up, 45), ("heart", top, 135), ("north", up, 45), ("south", low, 45), ("nw", up, 225)):
        nm = c.add(f"{t}.door{int(z - low) // LEVEL}", "hollow-door", c.trees[t]["x"], c.trees[t]["y"], z, yaw)
        c.join(*c.mount(t, z), nm, "mount")
    for i, yaw in enumerate((45, 225)):
        nm = c.add(f"heart.hanger{i}", "hanger", 0, 0, up + 16, yaw)
        c.join(*c.mount("heart", up + 16), nm, "mount")
        for s in ("seat-15", "seat-22", "seat-29"):
            c.attach(f"{nm}.{s}", "lantern-hanging", nm, s, "hang", False)
    # ground sites between heart and ring
    c.site("shrine", "moon-shrine", 56, 52, 13)
    c.site("fairy", "fairy-ring", -56, 52, 13)
    c.site("ruin", "moon-ruin-arch", -52, -56, 14, 45)
    c.site("pool", "moon-pool", 52, -56, 15)
    c.site("warden", "statue-warden", 0, -66, 9)
    c.site("totem", "spirit-totem", 0, 66, 9)
    for nm, x, y, tier in (("shrine", 56, 52, 2), ("fairy", -56, 52, 1), ("ruin", -52, -56, 2), ("pool", 52, -56, 1)):
        z = c.by[nm]["pos"][2]
        c.loot.append({"name": nm + ".loot", "on": nm, "pos": [x, y, z], "tier": tier, "where": "ground site"})
        c.enemies.append({"name": nm + ".pack", "on": nm, "pos": [x + 11, y, z], "kind": "ground pack", "count": 4})
    for nm, it, kind, n in (("marketN", "main.marketN", "market raiders", 4), ("marketS", "main.marketS", "market raiders", 4), ("lookoutE", "top.E.lookout", "archers", 2), ("lookoutW", "top.W.lookout", "archers", 2),
                            ("cornerNE", "main.E.ne.corner", "patrol", 2), ("cornerSW", "main.W.sw.corner", "patrol", 2), ("lowS", "low.S.sw.corner", "patrol", 3), ("cornerNW", "main.N.nw.corner", "archers", 2)):
        c.guard(nm, it, kind, n)
    for i, y in enumerate((-9, 9)):
        c.guard(f"heart.hall{i}", c.huts[8 + i]["deck"], "heart wardens (elite)", 3, 0, -13)
        for m in ("N", "S"):
            x, yy, z = c.on(f"main.market{m}", 9 * (-1) ** i, 9)
            c.loot.append({"name": f"market{m}.loot{i}", "on": f"main.market{m}", "pos": [x, yy, z], "tier": 2, "where": "market stall"})
    c.view("ground", "pool", 0, 14, ("heart.root", 48))
    c.view("canopy", "main.marketS", 5, 13, ("heart.root", 77))
    c.entry("southwest", "sw", (-215, -215))
    c.entry("southeast", "se", (215, -215))
    c.entry("northeast", "ne", (215, 215))


# ------------------------------------------------------------------ city 2: chain over the moon-water glade
DX, DY = 57.5, 48.75            # half spacing along a row (115 = 51 + 64) and half distance of the two rows (97.5 = 25.5 + 64 + 8)
TREES2 = {"a1": (-3 * DX, DY), "a2": (-DX, DY), "a3": (DX, DY), "a4": (3 * DX, DY), "b1": (-2 * DX, -DY), "b2": (0, -DY), "b3": (2 * DX, -DY)}


def levels2(base):
    return max(base.values()) + 32


def city2(c, base):
    main = levels2(base) + LIFT
    top = main + LEVEL
    arrive = {"a1": 225, "a4": -45, "b1": 225}          # missing quarter: west, south, west
    crown = {"a1": "green", "a2": "blossom", "a3": "gold", "a4": "green", "b1": "gold", "b2": "blossom", "b3": "green"}
    q = lambda t: int(round((main - LIFT - base[t]) / STEP))
    for t, (x, y) in TREES2.items():
        gy = (arrive[t] - 90 * q(t)) % 360 if t in arrive else None
        c.tree(t, x, y, trunks(base[t], top if t in ("a3", "b2", "b3") else main), crown[t], gy)
    M = {t: c.ring(t, "main", main, m) for t, m in (("a1", (W_,)), ("a2", ()), ("a3", (N_,)), ("a4", (S_,)), ("b1", (W_,)), ("b2", (S_,)), ("b3", ()))}
    T = {t: c.ring(t, "top", top, m) for t, m in (("a3", (E_,)), ("b2", (W_,)))}
    for t, first in (("a1", S_), ("a4", E_), ("b1", S_)):
        c.stairs(t, "ground", base[t] + LIFT, c.trees[t]["yaw"], q(t), None, M[t][first], True)
        c.edge_rail(t, "main", main, arrive[t] - 90, 1)
    c.stairs("a3", "up", main, 45, 4, M["a3"][E_], T["a3"][N_])
    c.stairs("b2", "up", main, 225, 4, M["b2"][W_], T["b2"][S_])
    c.edge_rail("a3", "main", main, 135, -1)
    c.edge_rail("b2", "main", main, 315, -1)
    c.edge_rail("a3", "top", top, -45, 1)
    c.edge_rail("b2", "top", top, 135, 1)
    # rows: 64 studs with a junction deck in the middle, cross bridges over the glade end on that deck
    for a, b in (("a1", "a2"), ("a2", "a3"), ("a3", "a4"), ("b1", "b2"), ("b2", "b3")):
        c.run(f"main.{a}{b}", (M[a][E_], "out"), [PO, WK, AHEAD + (f"main.{a}{b}.deck",), WK, PO], (M[b][W_], "out"))
    for t, d, deck, side, parts in (("b1", N_, "a1a2", "walk-s", [RO, RO]), ("b2", N_, "a2a3", "walk-s", [BR, BR]), ("b3", N_, "a3a4", "walk-s", [RO, RO]), ("a2", S_, "b1b2", "walk-n", [BR, BR]), ("a3", S_, "b2b3", "walk-n", [WK, RO, WK])):
        dk = f"main.{deck}.deck"
        # rows run west to east, so a deck's local axes are turned by -90: its left side is north, its right side south
        c.run(f"main.cross.{t}", (M[t][d], "out"), parts, (dk, "walk-e" if side == "walk-s" else "walk-w"))
    # top level: a loop of two corner links between a3 and b2
    c.run("top.inner", (T["b2"][N_], "out"), [RO, RO, RIGHT + ("top.inner.corner",), WK, PO], (T["a3"][W_], "out"))
    c.run("top.outer", (T["a3"][S_], "out"), [BR, BR, RIGHT + ("top.outer.corner",), PO, WK], (T["b2"][E_], "out"))
    for t, lv, r, d, tier in (("a1", "main", M, S_, 1), ("a2", "main", M, N_, 2), ("a4", "main", M, N_, 1), ("b1", "main", M, S_, 1), ("b3", "main", M, S_, 2), ("a3", "top", T, N_, 4), ("b2", "top", T, S_, 4)):
        if (t, lv) == ("a1", "main"):
            c.balcony(M[t], N_)
        c.hut_deck(t, lv, r[t], d, tier)
    c.balcony(M["a4"], E_)
    c.balcony(M["b3"], E_)
    for t, z, yaw in (("a2", main, 45), ("b3", main, 135), ("a4", main, 135)):
        nm = c.add(f"{t}.door", "hollow-door", c.trees[t]["x"], c.trees[t]["y"], z, yaw)
        c.join(*c.mount(t, z), nm, "mount")
    # the glade: four moon pools (rims only), spring, shrine
    for i, x in enumerate((-1.5 * DX, -0.5 * DX, 0.5 * DX, 1.5 * DX)):
        c.site(f"glade.pool{i}", "moon-pool", x, 0, 14)
        z = c.by[f"glade.pool{i}"]["pos"][2]
        c.enemies.append({"name": f"glade.pack{i}", "on": f"glade.pool{i}", "pos": [x, 13, z], "kind": "glade pack", "count": 3})
        c.loot.append({"name": f"glade.loot{i}", "on": f"glade.pool{i}", "pos": [x, 0, z + 0.3], "tier": 2, "where": "on the pool floor, dive for it"})
    c.site("glade.shrine", "moon-shrine", 2.55 * DX, 0, 11)
    c.site("glade.ruin", "moon-ruin-arch", -2.5 * DX - 3, 0, 11, 90)
    for nm, it, kind, n in (("junctionA1", "main.a1a2.deck", "patrol", 2), ("junctionA2", "main.a2a3.deck", "bridge raiders", 4), ("junctionA3", "main.a3a4.deck", "patrol", 2), ("junctionB1", "main.b1b2.deck", "archers", 2),
                            ("junctionB2", "main.b2b3.deck", "bridge raiders", 3), ("topInner", "top.inner.corner", "archers", 2), ("topOuter", "top.outer.corner", "archers", 2)):
        c.guard(nm, it, kind, n)
        x, y, z = c.on(it, 5, 5)
        c.loot.append({"name": nm + ".loot", "on": it, "pos": [x, y, z], "tier": 3 if nm.startswith("top") else 1, "where": "crate on the junction deck"})
    for hut in c.huts[-2:]:
        c.guard(hut["name"] + ".wardens", hut["deck"], "moon wardens (elite)", 3, 0, -13)
    c.view("ground", "glade.pool0", -18, 0, ("glade.shrine", 36))
    c.view("canopy", "main.a2a3.deck", -4, 4, ("b2.main.N", 6))
    c.entry("west", "a1", (-248, 100))
    c.entry("east", "a4", (248, -20))
    c.entry("southwest", "b1", (-200, -120))


def _entry(self, name, t, xy):
    """Ground entry near the zone edge with a cleared lane to the foot of a stair (lane = `paths`, no tiles on the slope)."""
    x, y = xy
    fx, fy = self.foot(t)
    bx, by = self.at(x, y)                    # keep the entry inside the zone after the shift
    lim = self.half - 8
    bx, by = max(-lim, min(lim, bx)), max(-lim, min(lim, by))
    ex, ey = rot(bx - self.shift[0], by - self.shift[1], -self.turn)
    self.entries.append({"name": f"entry.{name}", "pos": [ex, ey, None], "leadsTo": f"{t}.ground0"})
    self.paths.append({"name": f"lane.{name}", "width": 12, "points": [[ex, ey], [fx, fy]]})


City.entry = _entry


# ------------------------------------------------------------------ assembly
CITIES = {"baum1": ("z_elf_baum1", TREES1, city1, levels1), "baum2": ("z_elf_baum2", TREES2, city2, levels2)}


def pick_window(trees, planned, half, low_trees):
    """Flattest window: smallest spread of the planned height over the rectangle of the tree centres, then the turn that puts the trees with
    the lower ring on the lowest ground, then the smallest grading. Crowns (76 studs around a tree) stay inside the zone."""
    ex, ey = max(abs(x) for x, _ in trees.values()), max(abs(y) for _, y in trees.values())
    best = None
    for turn in (0, 90, 180, 270):
        wx, wy = (ex, ey) if turn % 180 == 0 else (ey, ex)
        mx, my = int((half - 77 - wx) // STEP), int((half - 77 - wy) // STEP)
        for i in range(-mx, mx + 1):
            for j in range(-my, my + 1):
                sx, sy = i * STEP, j * STEP
                hs = [planned(sx + wx * a / 8, sy + wy * b / 8) for a in range(-8, 9) for b in range(-8, 9)]
                spread = max(hs) - min(hs)
                tr = {t: planned(rot(x, y, turn)[0] + sx, rot(x, y, turn)[1] + sy) for t, (x, y) in trees.items()}
                key = (round(spread, 2), round(sum(tr[t] for t in low_trees), 2), round(sum(abs(v - STEP * round(v / STEP)) for v in tr.values()), 2), turn, sx, sy)
                if best is None or key < best:
                    best = key
    return {"spread": best[0], "turn": best[3], "shift": (best[4], best[5]), "rect": (ex, ey) if best[3] % 180 == 0 else (ey, ex)}


def bounds_of(sp, it):
    """World box (x0, y0, z0, x1, y1, z1) of a placed module from the measured bounds in its spec."""
    lo = [min(m["boundsStuds"]["min"][i] for m in sp[it["id"]]["modules"]) for i in range(3)]
    hi = [max(m["boundsStuds"]["max"][i] for m in sp[it["id"]]["modules"]) for i in range(3)]
    pts = [rot(x, y, it["yaw"]) for x in (lo[0], hi[0]) for y in (lo[1], hi[1])]
    x, y, z = it["pos"]
    return min(p[0] for p in pts) + x, min(p[1] for p in pts) + y, lo[2] + z, max(p[0] for p in pts) + x, max(p[1] for p in pts) + y, hi[2] + z


def build(tag, sp, zones, height):
    zid, trees, make, levels = CITIES[tag]
    zone = next(z for z in zones if z["id"] == zid)
    w, d = zone.get("reserve") or (zone["w"], zone["d"])
    half = min(w, d) / 2
    raw = lambda x, y: height(zone["x"] + x, zone["z"] - y)
    win = pick_window(trees, raw, half, LOW1 if tag == "baum1" else ("a3", "b2"))
    place = lambda xy: tuple(a + b for a, b in zip(rot(*xy, win["turn"]), win["shift"]))
    datum = STEP * math.floor(min(raw(*place(xy)) for xy in trees.values()) / STEP)
    planned = lambda x, y: raw(x, y) - datum
    base = {t: STEP * round(planned(*place(xy)) / STEP) for t, xy in trees.items()}
    c = City(sp, planned, half, win["turn"], win["shift"])
    make(c, base)
    c.dress_decks()
    c.dress_rings()

    # ---- design frame -> zone frame
    def move(p):
        x, y = c.at(p[0], p[1])
        return [r3(x), r3(y)] + ([r3(p[2])] if len(p) > 2 and p[2] is not None else [])
    for group in (c.items, c.huts):
        for it in group:
            it["pos"], it["yaw"] = move(it["pos"]), r3((it["yaw"] + win["turn"]) % 360) % 360
    pads = []
    for p in c.pads:
        x, y = c.at(p["x"], p["y"])
        pads.append({"name": p["name"], "kind": p["kind"], "pos": [r3(x), r3(y)], "radius": p["radius"], "z": p["z"], "plannedZ": round(p["planned"], 1), "deltaStuds": round(p["z"] - p["planned"], 1),
                     "maxCutStuds": round(max(0.0, p["hi"] - p["z"]), 1), "maxFillStuds": round(max(0.0, p["z"] - p["lo"]), 1)})
    n = int(2 * half // CELL) + 1
    o = -(n - 1) * CELL / 2
    lay = {"terrain": {"note": "PLANNED heights of the compact map relative to the datum; this terrain is not built yet. Rows south to north, columns west to east.", "cellStuds": CELL, "originStuds": o, "count": n,
                       "plannedZ": [[round(planned(o + CELL * i, o + CELL * j), 1) for i in range(n)] for j in range(n)]}, "pads": pads}
    for m in c.loot + c.enemies:
        m["pos"] = move(m["pos"])
    for e in c.entries:
        x, y = move(e["pos"][:2])
        e["pos"] = [x, y, r3(ground_at(lay, x, y))]
    for v in c.views.values():
        v["eye"], v["target"] = move(v["eye"]), move(v["target"])
    for pth in c.paths:
        pth["points"] = [move(q) for q in pth["points"]]
    # ---- ground tiles on the pads (8 stud grid of the zone)
    for p in pads:
        if p["kind"] != "tree":
            continue
        k = int(p["radius"] // 8) + 2
        gi, gj = math.floor(p["pos"][0] / 8), math.floor(p["pos"][1] / 8)
        for i in range(gi - k, gi + k + 1):
            for j in range(gj - k, gj + k + 1):
                x, y = 8 * i + 4, 8 * j + 4
                r = math.hypot(x - p["pos"][0], y - p["pos"][1])
                if r > p["radius"] - 5.7:              # the whole tile lies on the pad
                    continue
                mod = "ground-roots" if (i + j) % 3 == 0 and r < 22 else "ground-leaf-litter" if r < 18 or (i * 7 + j * 5) % 6 == 0 else "ground-moss"
                nm = f"{p['name'][:-4]}.tile{i}_{j}"
                c.items.append({"name": nm, "id": P + mod, "pos": [x, y, p["z"]], "yaw": 90 * ((i * 3 + j * 5) % 4), "pad": p["name"]})
    # ---- undergrowth and forest ring on the planned ground
    boxes = [bounds_of(sp, it) for it in c.items if "ground-" not in it["id"] and not any(k in it["id"] for k in ("crown", "limb-b", "fork", "trunk"))]
    boxes += [(h["pos"][0] - 11, h["pos"][1] - 11, 0, h["pos"][0] + 11, h["pos"][1] + 11, 0) for h in c.huts]

    def seg(px, py, a, b):
        vx, vy = b[0] - a[0], b[1] - a[1]
        t = max(0.0, min(1.0, ((px - a[0]) * vx + (py - a[1]) * vy) / (vx * vx + vy * vy)))
        return math.hypot(px - a[0] - t * vx, py - a[1] - t * vy)

    def lanes_free(x, y, r):
        return all(seg(x, y, *pth["points"]) > r + pth["width"] / 2 for pth in c.paths)

    def pads_free(x, y, r):
        return all(math.hypot(x - p["pos"][0], y - p["pos"][1]) > p["radius"] + r for p in pads)
    rng = random.Random(zid)
    placed, k = [], 0
    core = [(p["pos"][0], p["pos"][1]) for p in pads if p["kind"] == "tree"]
    for _ in range(1200):
        if k >= 48:
            break
        x, y, yaw = rng.uniform(-half + 14, half - 14), rng.uniform(-half + 14, half - 14), rng.uniform(0, 360)
        mod, rad = (("fern-giant", 11), ("mushroom-glow-a", 7), ("mushroom-glow-b", 7), ("rune-stone", 5), ("fern-giant", 11), ("root-ground-a", 13))[k % 6]
        hs = [planned_at(lay, x + a * rad, y + b * rad) for a in (-1, 0, 1) for b in (-1, 0, 1)]
        if min(math.hypot(x - a, y - b) for a, b in core) > 90 or max(hs) - min(hs) > 5 or not lanes_free(x, y, rad) or not pads_free(x, y, rad + 16) or any(math.hypot(x - a, y - b) < rad + r for a, b, r in placed):
            continue
        c.items.append({"name": f"wild{k}", "id": P + mod, "pos": [r3(x), r3(y), r3(planned_at(lay, x, y))], "yaw": r3(yaw), "grounded": True, "slope": True})
        placed.append((x, y, rad))
        k += 1
    sight = []                                            # keep the first 45 studs in front of the preview cameras open
    for v in c.views.values():
        (ex, ey, _), (tx, ty, _) = v["eye"], v["target"]
        f = min(1.0, 45 / max(1.0, math.hypot(tx - ex, ty - ey)))
        sight.append(((ex, ey), (ex + (tx - ex) * f, ey + (ty - ey) * f)))
    forest, cell, edge = [], 18, half - 10
    m = int(edge // cell) + 1
    spots = [(i * cell + rng.uniform(-5, 5), j * cell + rng.uniform(-5, 5)) for i in range(-m, m + 1) for j in range(-m, m + 1)]
    spots += [(rng.uniform(-edge, edge), rng.uniform(-edge, edge)) for _ in range(2500)]          # fills the holes of the first pass
    for x, y in spots:
        if max(abs(x), abs(y)) > edge or any(math.hypot(x - f["pos"][0], y - f["pos"][1]) < 13 for f in forest):
            continue
        if not lanes_free(x, y, 7) or not pads_free(x, y, 5) or any(math.hypot(x - a, y - b) < r + 4 for a, b, r in placed) or any(seg(x, y, *q) < 13 for q in sight):
            continue
        if any(b[0] - 9 < x < b[3] + 9 and b[1] - 9 < y < b[4] + 9 for b in boxes):
            continue
        kind, tall, yaw = "spruce" if rng.random() < 0.55 else "broadleaf", rng.uniform(34, 62), rng.uniform(0, 360)
        forest.append({"name": f"forest{len(forest)}", "kind": kind, "pos": [r3(x), r3(y), r3(ground_at(lay, x, y))], "yaw": round(yaw, 1), "heightStuds": round(tall, 1), "placeholder": True})
    # ---- clearance of the walkways above the requested ground
    clear = min(b[2] - max(ground_at(lay, x, y) for x in (b[0], (b[0] + b[3]) / 2, b[3]) for y in (b[1], (b[1] + b[4]) / 2, b[4]))
                for it, b in ((it, bounds_of(sp, it)) for it in c.items) if any(s in it["id"] for s in ("bridge", "walkway", "platform-deck", "landing")))
    assert clear >= 7, f"{tag}: a walkway is only {clear:.1f} studs above the ground"
    box = [bounds_of(sp, it) for it in c.items]
    lv = sorted({round(it["pos"][2], 3) for it in c.items if it["id"] == P + "platform-ring-quarter"})
    return {
        "version": 1, "city": tag,
        "note": "Generated by tools/gen/elfland_city.py, do not edit. items: existing env-elfland-* modules only (translate x Rz(yaw)); joints: [itemA, socketA, itemB, socketB]; huts, forest and markers are placeholders for other work and never part of items. Heights are planned, the terrain is not built.",
        "zone": {"id": zid, "x": zone["x"], "z": zone["z"], "w": zone["w"], "d": zone["d"], "reserve": zone.get("reserve")},
        "transform": {"note": "map x = originMap.x + x; map y (up) = originMap.y + z; map z (south) = originMap.z - y; yaw unchanged about map up (counter clockwise seen from above)", "originMap": [zone["x"], datum, zone["z"]], "datum": datum,
                      "matrixRows": [[1, 0, 0], [0, 0, 1], [0, -1, 0]], "yawSign": 1},
        "window": {"turnDeg": win["turn"], "shift": list(win["shift"]), "halfSize": list(win["rect"]), "plannedSpreadStuds": win["spread"]},
        "bounds": {"min": [r3(min(b[i] for b in box)) for i in range(3)], "max": [r3(max(b[i + 3] for b in box)) for i in range(3)]},
        "levels": lv, "minWalkwayClearanceStuds": round(clear, 1),
        "items": c.items, "joints": c.joints, "external": [],
        "districts": [{"name": k, **v} for k, v in c.districts.items()],
        "pads": pads, "huts": c.huts, "forest": forest, "markers": {"loot": c.loot, "enemies": c.enemies, "entries": c.entries}, "paths": c.paths, "playerViews": c.views, "terrain": lay["terrain"]}


def dump(lay):
    """One list entry per line: small diffs, small file."""
    enc = lambda v: json.dumps(v, ensure_ascii=True, separators=(",", ":"))
    out = []
    for k, v in lay.items():
        if isinstance(v, list) and v and isinstance(v[0], (dict, list)):
            out.append(f'"{k}":[\n' + ",\n".join(enc(e) for e in v) + "\n]")
        else:
            out.append(f'"{k}":{enc(v)}')
    return "{\n" + ",\n".join(out) + "\n}\n"


def main():
    argv = sys.argv[1:]
    out = Path(argv[argv.index("--out") + 1]) if "--out" in argv else Path(__file__).resolve().parent
    sys.path.insert(0, str(REPO / "tools" / "design"))
    import masterplan as mp
    H, _ = mp.load_heights()

    def height(x, z):
        fx, fz = (x + mp.EXT) / mp.STEP, (z + mp.EXT) / mp.STEP
        i, j = int(fx), int(fz)
        u, v = fx - i, fz - j
        return (H[j][i] * (1 - u) + H[j][i + 1] * u) * (1 - v) + (H[j + 1][i] * (1 - u) + H[j + 1][i + 1] * u) * v
    zones = json.loads(Path(mp.OVERLAY).read_text(encoding="utf-8"))["zones"]
    sp = load_specs()
    for tag in CITIES:
        lay = build(tag, sp, zones, height)
        (out / f"elfland_city_{tag}.json").write_bytes(dump(lay).encode("utf-8"))
        trees = [p for p in lay["pads"] if p["kind"] == "tree"]
        print(f"{tag}: {len(trees)} giant trees, levels {lay['levels']}, {len(lay['items'])} items, {len(lay['joints'])} joints, {len(lay['huts'])} huts, {len(lay['forest'])} forest placeholders, "
              f"{len(lay['markers']['loot'])} loot, {len(lay['markers']['enemies'])} enemy, {len(lay['markers']['entries'])} entry markers; window {lay['window']}, datum {lay['transform']['datum']}, "
              f"bases {[p['z'] for p in trees]}, deltas {[p['deltaStuds'] for p in trees]}, bounds {lay['bounds']}, clearance {lay['minWalkwayClearanceStuds']}")


if __name__ == "__main__":
    main()
