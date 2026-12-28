#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Master plan of the four realms: base map + overlay -> checks -> merged plan -> images.   (planning only, no Studio, no upload)

  py -I tools/design/masterplan.py            # check, write masterplan.json and the images
  py -I tools/design/masterplan.py --check    # check only (exit code != 0 on a failure)
  py -I tools/design/masterplan.py --snapshot SRC_DIR   # copy the base files from the compact map folder and write SHA256SUMS.txt

Inputs (never edited): docs/maps/masterplan/base/ (world.json, import.json, tile heightmaps and colormaps)
All additions live in docs/maps/masterplan/overlay.json. The overlay refers to base ids; when such an id is gone the run fails.
Standard library only; the base generator (compact_generator, compact_world_map) is imported, not copied.
Coordinates: studs, x east, z south, origin = map centre; the map is 13312 studs wide (-6656 .. 6656).
"""
import array
import hashlib
import heapq
import json
import math
import os
import shutil
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass
import compact_generator as CG  # noqa: E402  (Walk, constants of the base generator)

ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, "docs", "maps", "masterplan")
BASE = os.path.join(OUT, "base")
OVERLAY = os.path.join(OUT, "overlay.json")

EXT, STEP, N = CG.EXT, CG.STEP, CG.N
WALK_SPEED = 16.0  # studs per second (RealmPlan)
# RealmPlan.luau
EXTRACT_MIN, EXTRACT_MAX, EXTRACT_PER_START = 1000.0, 2500.0, 2
EXTRACT_CLEARANCE, EXTRACT_SPACING, EXTRACT_MAP_MARGIN = 150.0, 500.0, 100.0
CONTAINER_RADIUS, SAFE_RADIUS, LOOT_RADIUS, START_SPACING = 60.0, 220.0, 900.0, 600.0
EXTRACT_RINGS = (1500, 1250, 1800, 2200)
ROUTE_SAMPLES, ROUTE_MAX_WATER, ROUTE_MAX_SLOPE = 48, 1, 1.0
FLAT_SAMPLE, FLAT_SPREAD = 6.0, 5.0
# rules of this plan (task)
COUNT_MIN, COUNT_MAX = 1200.0, 2500.0  # an exit counts for a start in this straight-line window
MISSION_NEAR = 150.0  # mission site to route
MISSION_FROM, MISSION_TO, MISSION_APART = 0.15, 0.90, 300.0
MISSIONS_PER_ROUTE = 2
SNAP = 150.0
FLAT_RANGE, FLAT_DISC = 30.0, 30.0  # planned start/exit: height spread over a 30 stud disc; the generator grades a 40 stud platform flat
# rules of the base generator self-check
G_START_SPACING, G_SITE_EDGE, G_EXIT_SPACING, G_EXIT_CAMP = 600.0, 220.0, 500.0, 150.0
SPOT_R = CG.SPOT_R
COUNTED_TYPES = ("clear", "kill", "gather", "use")  # QuestDefs objective kinds that the quest system supports
ENGINE_TYPES = ("rescue", "escort", "siege", "relic", "hunt", "ambush", "defend", "scout")  # need engine work

FAILS = []


def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + (" - " + str(detail) if detail != "" else ""), flush=True)
    if not ok:
        FAILS.append(name)
    return ok


# ----------------------------------------------------------------------------- small geometry


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def seg_dist(p, a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    l2 = dx * dx + dz * dz
    t = 0.0 if l2 < 1e-9 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / l2))
    return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dz)


def poly_dist(p, pts):
    if len(pts) == 1:
        return dist(p, pts[0])
    return min(seg_dist(p, pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def in_poly(p, poly):
    x, y = p
    c, j = False, len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi + 1e-12) + xi:
            c = not c
        j = i
    return c


def dense(pts, step=40.0):
    out = [tuple(pts[0])]
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        n = max(1, int(dist(a, b) // step))
        for k in range(1, n + 1):
            out.append((a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n))
    return out


def polyline_length(pts):
    return sum(dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def locate(pts, q):
    """(distance, arc length from the start) of the point of the polyline nearest to q."""
    best, at, cum = 1e18, 0.0, 0.0
    for a, b in zip(pts, pts[1:]):
        L = dist(a, b)
        dd = seg_dist(q, a, b)
        if dd < best - 1e-9:
            k = 0.0 if L < 1e-9 else max(0.0, min(1.0, ((q[0] - a[0]) * (b[0] - a[0]) + (q[1] - a[1]) * (b[1] - a[1])) / (L * L)))
            best, at = dd, cum + k * L
        cum += L
    return best, at


def rect_circle_gap(rect, c, r):
    """Gap in studs between an axis aligned rectangle (cx, cz, w, d) and a circle; negative = overlap."""
    cx, cz, w, d = rect
    dx = max(abs(c[0] - cx) - w / 2, 0.0)
    dz = max(abs(c[1] - cz) - d / 2, 0.0)
    return math.hypot(dx, dz) - r


def rect_polyline_gap(rect, pts):
    """Smallest distance between a rectangle (cx, cz, w, d) and a polyline (0 = touching or inside)."""
    cx, cz, w, d = rect
    x0, x1, z0, z1 = cx - w / 2, cx + w / 2, cz - d / 2, cz + d / 2
    best = 1e18
    for p in dense(pts, 25.0):
        best = min(best, math.hypot(max(x0 - p[0], 0, p[0] - x1), max(z0 - p[1], 0, p[1] - z1)))
        if best == 0.0:
            break
    return best


def rects_gap(a, b):
    dx = max(abs(a[0] - b[0]) - (a[2] + b[2]) / 2, 0.0)
    dz = max(abs(a[1] - b[1]) - (a[3] + b[3]) / 2, 0.0)
    return math.hypot(dx, dz)


# ----------------------------------------------------------------------------- PNG (own reader and writer)


def read_png(path):
    """(width, height, bits, colour type, rows) of a non-interlaced PNG, grey (0), RGB (2) or RGBA (6); all filters."""
    with open(path, "rb") as fh:
        d = fh.read()
    if d[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG: " + path)
    pos, idat, w = 8, [], None
    while pos < len(d):
        n, tag = struct.unpack(">I4s", d[pos:pos + 8])
        body = d[pos + 8:pos + 8 + n]
        if tag == b"IHDR":
            w, h, bits, ct, _, _, il = struct.unpack(">IIBBBBB", body)
            if il:
                raise ValueError("interlaced PNG")
        elif tag == b"IDAT":
            idat.append(body)
        pos += 12 + n
    raw = zlib.decompress(b"".join(idat))
    ch = {0: 1, 2: 3, 6: 4}[ct]
    bpp = max(1, ch * bits // 8)
    stride = (w * ch * bits + 7) // 8
    rows, prev = [], bytearray(stride)
    for r in range(h):
        f = raw[r * (stride + 1)]
        cur = bytearray(raw[r * (stride + 1) + 1:(r + 1) * (stride + 1)])
        if f == 1:
            for i in range(bpp, stride):
                cur[i] = (cur[i] + cur[i - bpp]) & 255
        elif f == 2:
            for i in range(stride):
                cur[i] = (cur[i] + prev[i]) & 255
        elif f == 3:
            for i in range(stride):
                cur[i] = (cur[i] + (((cur[i - bpp] if i >= bpp else 0) + prev[i]) >> 1)) & 255
        elif f == 4:
            for i in range(stride):
                a = cur[i - bpp] if i >= bpp else 0
                b, c = prev[i], (prev[i - bpp] if i >= bpp else 0)
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                cur[i] = (cur[i] + (a if pa <= pb and pa <= pc else (b if pb <= pc else c))) & 255
        elif f != 0:
            raise ValueError("bad PNG filter %d" % f)
        rows.append(bytes(cur))
        prev = cur
    return w, h, bits, ct, rows


def write_png(path, w, h, rows, color_type=2, bits=8):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    with open(path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, bits, color_type, 0, 0, 0))
                 + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


# ----------------------------------------------------------------------------- base files


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for blk in iter(lambda: fh.read(1 << 20), b""):
            h.update(blk)
    return h.hexdigest()


BASE_FILES = ["world.json", "import.json"] + ["tile_%d%d_%s.png" % (a, b, k) for a in (0, 1) for b in (0, 1) for k in ("heightmap", "colormap_import")]


def snapshot(src):
    os.makedirs(BASE, exist_ok=True)
    for f in BASE_FILES:
        shutil.copyfile(os.path.join(src, f), os.path.join(BASE, f))
    write_sums()


def write_sums():
    with open(os.path.join(BASE, "SHA256SUMS.txt"), "w", newline="\n") as fh:
        for f in sorted(BASE_FILES):
            fh.write("%s *%s\n" % (sha256(os.path.join(BASE, f)), f))


def verify_sums(base=BASE):
    """The base files must be the ones that were snapshotted (hash list)."""
    bad = []
    with open(os.path.join(base, "SHA256SUMS.txt"), encoding="utf-8") as fh:
        for line in fh:
            h, f = line.strip().split(" *")
            if sha256(os.path.join(base, f)) != h:
                bad.append(f)
    return bad


def load_heights(base=BASE):
    """Height grid N x N (rows north to south, studs) stitched from the four tiles (they share their edge rows)."""
    with open(os.path.join(base, "import.json"), encoding="utf-8") as fh:
        info = json.load(fh)
    y0, y1 = info["y_min"], info["y_max"]
    k = (y1 - y0) / 65535.0
    H = [None] * N
    for t in info["tiles"]:
        w, h, bits, ct, rows = read_png(os.path.join(base, t["heightmap"]))
        if (w, h, bits, ct) != (CG.TILE, CG.TILE, 16, 0):
            raise ValueError("unexpected tile format " + t["heightmap"])
        pw = t["pixel_window"]
        for r, row in enumerate(rows):
            vals = struct.unpack(">%dH" % w, row)
            line = H[pw["row0"] + r]
            if line is None:
                line = H[pw["row0"] + r] = array.array("f", [0.0]) * N
            for c, v in enumerate(vals):
                line[pw["col0"] + c] = y0 + v * k
    return H, info


def nm(s):
    """Names in the base world.json lost their umlauts (replacement characters); repaired by overlay.name_fixes where known."""
    return s.replace("\ufffd", "?")


# ----------------------------------------------------------------------------- the map (base + overlay)


class Plan:
    """Base data and overlay merged. Everything that the checks and the drawings need."""

    def __init__(self, base=BASE, overlay=OVERLAY, quiet=False, ov=None):
        with open(os.path.join(base, "world.json"), encoding="utf-8") as fh:
            self.world = json.load(fh)
        if ov is not None:
            self.ov = ov
        else:
            with open(overlay, encoding="utf-8") as fh:
                self.ov = json.load(fh)
        self.base_dir = base
        self.H = None
        self.info = None
        self.errors = []
        self.merge()

    # ---- merge
    def ref_fail(self, text):
        self.errors.append(text)

    def merge(self):
        w, ov = self.world, self.ov
        self.pois = {p["id"]: dict(p, src="base") for p in w["pois"]}
        self.world_ids = set(self.pois)
        self.fixes = ov.get("name_fixes", {})
        for pid, name in self.fixes.items():
            if pid in self.pois:
                self.pois[pid]["name"] = name
            elif not any(e.get("id") == pid or e.get("tag") == pid for e in w["extractions"]):
                self.ref_fail("name_fixes: base id %s does not exist" % pid)
        self.starts = {s["id"]: dict(s, src="base", planned=False) for s in w["spawns"]}
        self.exits = {e["tag"]: dict(e, src="base", planned=False) for e in w["extractions"]}
        for e in self.exits.values():
            e["name"] = self.fixes.get(e["id"], e["name"])
        for s in ov.get("starts", []):
            if s["id"] in self.starts:
                self.ref_fail("starts: id %s exists in the base" % s["id"])
            self.starts[s["id"]] = dict(s, radius=40, src="overlay", planned=True)
        for e in ov.get("exits", []):
            if e["tag"] in self.exits:
                self.ref_fail("exits: tag %s exists in the base" % e["tag"])
            self.exits[e["tag"]] = dict(e, radius=40, src="overlay", planned=True)
        for p in ov.get("sites", []):
            if p["id"] in self.pois:
                self.ref_fail("sites: id %s exists in the base" % p["id"])
            self.pois[p["id"]] = dict(p, src="overlay", planned=True)
        self.regions = {r["id"]: r for r in w["regions"]}
        self.roads = [dict(r, src="base") for r in w["roads"]] + [dict(r, src="overlay") for r in ov.get("roads", [])]
        self.chains = ov.get("chains", [])
        self.zones = ov.get("zones", [])
        self.missions = ov.get("missions", [])
        self.names = ov.get("names", {})
        for m in self.missions:
            host = m.get("site")
            if host and host not in self.pois:
                self.ref_fail("mission %s: site %s does not exist" % (m["id"], host))
        for z in self.zones:
            for key in ("base_ref", "inside_region"):
                if z.get(key) and z[key] not in self.pois and z[key] not in self.regions:
                    self.ref_fail("zone %s: %s %s does not exist" % (z["id"], key, z[key]))
        for rd in ov.get("roads", []):
            for key in ("join",):
                pass
        vol = self.regions["volcano"]
        self.volcano = vol

    # ---- terrain
    def load_terrain(self):
        self.H, self.info = load_heights(self.base_dir)
        self.build_masks()

    def px(self, x, z):
        return int(round((z + EXT) / STEP)) * N + int(round((x + EXT) / STEP))

    def stamp(self, mask, x, z, rad, val=1):
        for r in range(max(0, math.ceil((z - rad + EXT) / STEP)), min(N - 1, int((z + rad + EXT) / STEP)) + 1):
            dz = r * STEP - EXT - z
            wd = math.sqrt(max(0.0, rad * rad - dz * dz))
            for c in range(max(0, math.ceil((x - wd + EXT) / STEP)), min(N - 1, int((x + wd + EXT) / STEP)) + 1):
                mask[r * N + c] = val

    def build_masks(self):
        """lava (streams at half width + the crater lake), bridge spans, planned obstacles (mountain chains, volcano interior)."""
        w = self.world
        self.lava = bytearray(N * N)
        for lv in w["lava"]:
            if lv.get("kind") == "stream":
                for p in dense([tuple(q) for q in lv["points"]], 5.0):
                    self.stamp(self.lava, p[0], p[1], lv["width"] / 2)
            else:
                self.stamp(self.lava, lv["x"], lv["z"], lv["radius"])
        self.spans = set()
        for b in w["bridges"]:
            for p in dense([tuple(b["from"]), tuple(b["to"])], 4.0):
                tmp = bytearray(0)
                for r in range(max(0, math.ceil((p[1] - 9 + EXT) / STEP)), min(N - 1, int((p[1] + 9 + EXT) / STEP)) + 1):
                    dz = r * STEP - EXT - p[1]
                    wd = math.sqrt(max(0.0, 81 - dz * dz))
                    for c in range(max(0, math.ceil((p[0] - wd + EXT) / STEP)), min(N - 1, int((p[0] + wd + EXT) / STEP)) + 1):
                        self.spans.add(r * N + c)
        self.block = bytearray(N * N)  # planned obstacles of the overlay
        for ch in self.chains:
            for seg in chain_segments(ch):
                for p in dense(seg, 6.0):
                    self.stamp(self.block, p[0], p[1], ch["width"] / 2)
        v = self.volcano
        self.stamp(self.block, v["x"], v["z"], v["craterRadius"])
        # the stuff that stops walkers: lava and planned obstacles; bridges stay open
        self.wall = bytearray(a | b for a, b in zip(self.lava, self.block))
        for k in self.spans:
            self.wall[k] = 0

    def dry_px(self, r, c):
        k = r * N + c
        return self.H[r][c] >= 0.3 and not self.wall[k]

    def height(self, x, z):
        fx, fz = (x + EXT) / STEP, (z + EXT) / STEP
        c, r = min(N - 2, max(0, int(fx))), min(N - 2, max(0, int(fz)))
        tx, tz = fx - c, fz - r
        a, b = self.H[r], self.H[r + 1]
        return (a[c] * (1 - tx) + a[c + 1] * tx) * (1 - tz) + (b[c] * (1 - tx) + b[c + 1] * tx) * tz

    def wet(self, x, z, walls=True):
        r = min(N - 1, max(0, int(round((z + EXT) / STEP))))
        c = min(N - 1, max(0, int(round((x + EXT) / STEP))))
        k = r * N + c
        if k in self.spans:
            return False
        return self.H[r][c] < 0.3 or bool(self.lava[k]) or (walls and bool(self.block[k]))


def chain_segments(ch):
    """The solid pieces of a mountain chain: its polyline cut open at every pass (centre point + half width along the line)."""
    pts = [tuple(p) for p in ch["points"]]
    gaps = []
    for ps in ch.get("passes", []):
        gaps.append((ps["x"], ps["z"], ps["width"] / 2))
    out, cur = [], []
    for p in dense(pts, 6.0):
        if any(dist(p, (gx, gz)) <= gr for gx, gz, gr in gaps):
            if len(cur) > 1:
                out.append(cur)
            cur = []
        else:
            cur.append(p)
    if len(cur) > 1:
        out.append(cur)
    return out


# ----------------------------------------------------------------------------- RealmPlan port: walkable, standable, addExtraction


def terrain_at(P, x, z):
    """Port of the probe: None on water (and on lava or a planned wall: nobody stands there), else the height."""
    if abs(x) > EXT or abs(z) > EXT or P.wet(x, z):
        return None
    return P.height(x, z)


def seg_seg_dist(a, b, c, d):
    """Smallest distance between the segments a-b and c-d (0 when they cross)."""
    def orient(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    o1, o2, o3, o4 = orient(a, b, c), orient(a, b, d), orient(c, d, a), orient(c, d, b)
    if ((o1 > 0) != (o2 > 0)) and ((o3 > 0) != (o4 > 0)) and o1 != 0 and o2 != 0 and o3 != 0 and o4 != 0:
        return 0.0
    return min(seg_dist(a, c, d), seg_dist(b, c, d), seg_dist(c, a, b), seg_dist(d, a, b))


def chain_solids(P):
    """Cached (x0, z0, x1, z1, a, b, half width) of every solid chain piece (passes stay open)."""
    if not hasattr(P, "_solids"):
        out = []
        for ch in getattr(P, "chains", []):
            for seg in chain_segments(ch):
                for u, v in zip(seg, seg[1:]):
                    out.append((min(u[0], v[0]), min(u[1], v[1]), max(u[0], v[0]), max(u[1], v[1]), u, v, ch["width"] / 2))
        P._solids = out
    return P._solids


def crosses_chain(P, a, b):
    """Geometric test: the straight line a-b touches a solid mountain chain (distance < width / 2); passes are open."""
    x0, x1, z0, z1 = min(a[0], b[0]), max(a[0], b[0]), min(a[1], b[1]), max(a[1], b[1])
    for bx0, bz0, bx1, bz1, u, v, hw in chain_solids(P):
        if bx1 + hw < x0 or bx0 - hw > x1 or bz1 + hw < z0 or bz0 - hw > z1:
            continue
        if seg_seg_dist(a, b, u, v) < hw:
            return True
    return False


def walkable(P, a, b):
    """RealmPlan.walkable: 48 samples on the straight line, a height jump over slope 1 blocks, at most 1 water sample.
    Plan addition: the line must not cross a planned mountain chain outside its passes (geometric, not sampled)."""
    ya = terrain_at(P, a[0], a[1])
    if ya is None or crosses_chain(P, a, b):
        return False
    step = dist(a, b) / ROUTE_SAMPLES
    water, last, gap = 0, ya, 1
    for i in range(1, ROUTE_SAMPLES + 1):
        t = i / ROUTE_SAMPLES
        y = terrain_at(P, a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        if y is None:
            water += 1
            gap += 1
        elif abs(y - last) > ROUTE_MAX_SLOPE * step * gap:
            return False
        else:
            last, gap = y, 1
    return water <= ROUTE_MAX_WATER


def standable(P, x, z):
    """RealmPlan.standable: dry, level within 5 studs over a 6 stud ring."""
    y = terrain_at(P, x, z)
    if y is None:
        return None
    ys = [y]
    for k in range(4):
        s = terrain_at(P, x + FLAT_SAMPLE * math.cos(k * math.pi / 2), z + FLAT_SAMPLE * math.sin(k * math.pi / 2))
        if s is None:
            return None
        ys.append(s)
    return (x, y, z) if max(ys) - min(ys) <= FLAT_SPREAD else None


def sim_add_extraction(P):
    """RealmPlan.addExtraction with the real walkable and standable probes. Returns the exits the runtime would ADD."""
    starts = [(s["x"], s["z"]) for s in P.starts.values()]
    camps = [(p["x"], p["z"]) for p in P.pois.values() if p["kind"] == "camp"]
    points = [(e["x"], e["z"]) for e in P.exits.values()]
    added = []
    for number, st in enumerate(starts, start=1):
        sy = terrain_at(P, st[0], st[1])
        spot = (st[0], st[1])
        missing = EXTRACT_PER_START - sum(1 for q in points if EXTRACT_MIN <= dist(spot, q) <= EXTRACT_MAX and sy is not None and walkable(P, spot, q))
        for rad in EXTRACT_RINGS:
            for step in range(16):
                if missing <= 0:
                    break
                ang = 2 * math.pi * ((number + step * 5) % 16) / 16
                x, z = st[0] + rad * math.cos(ang), st[1] + rad * math.sin(ang)
                if not (abs(x) <= EXT - EXTRACT_MAP_MARGIN and abs(z) <= EXT - EXTRACT_MAP_MARGIN):
                    continue
                at = (x, z)
                if (min((dist(at, c) for c in camps), default=1e9) >= EXTRACT_CLEARANCE and min(dist(at, q) for q in starts) >= EXTRACT_MIN / 2
                        and min((dist(at, q) for q in points), default=1e9) >= EXTRACT_SPACING):
                    sp = standable(P, x, z)
                    if sp and walkable(P, spot, (sp[0], sp[2])):
                        points.append((sp[0], sp[2]))
                        added.append((number, (round(sp[0]), round(sp[2]))))
                        missing -= 1
    return added


def counted_exits(P, sid):
    """Exits that count for a start: straight line 1200..2500 (RealmPlan counts 1000..2500; the plan is stricter)."""
    s = P.starts[sid]
    return sorted([t for t, e in P.exits.items() if COUNT_MIN <= dist((s["x"], s["z"]), (e["x"], e["z"])) <= COUNT_MAX],
                  key=lambda t: dist((s["x"], s["z"]), (P.exits[t]["x"], P.exits[t]["z"])))


# ----------------------------------------------------------------------------- road graph and walking routes


def rkey(p):
    return (round(p[0], 1), round(p[1], 1))


class RoadGraph:
    """Every road vertex is a node (junctions are shared end points); an edge is blocked when it lies in a planned obstacle."""

    def __init__(self, P):
        self.adj = {}
        self.cut = 0
        for rd in P.roads:
            pts = [rkey(p) for p in rd["points"]]
            for a, b in zip(pts, pts[1:]):
                if a == b:
                    continue
                if (P.block_at(a[0], a[1]) and not self.on_span(P, a)) or (P.block_at(b[0], b[1]) and not self.on_span(P, b)):
                    self.cut += 1  # a planned mountain chain or the volcano interior closes this piece
                    continue
                L = dist(a, b)
                self.adj.setdefault(a, []).append((b, L))
                self.adj.setdefault(b, []).append((a, L))

    @staticmethod
    def on_span(P, p):
        return P.px(p[0], p[1]) in P.spans

    def route(self, src, dst):
        """Polyline along the roads from src to dst (exact nodes) or None."""
        src, dst = rkey(src), rkey(dst)
        if src not in self.adj or dst not in self.adj:
            return None
        cost, prev, heap = {src: 0.0}, {}, [(0.0, src)]
        while heap:
            d, u = heapq.heappop(heap)
            if d > cost[u]:
                continue
            if u == dst:
                break
            for v, L in self.adj.get(u, ()):
                if d + L < cost.get(v, 1e18):
                    cost[v], prev[v] = d + L, u
                    heapq.heappush(heap, (d + L, v))
        if dst not in cost:
            return None
        out, v = [dst], dst
        while v != src:
            v = prev[v]
            out.append(v)
        return out[::-1]


def _block_at(self, x, z):
    r = min(N - 1, max(0, int(round((z + EXT) / STEP))))
    c = min(N - 1, max(0, int(round((x + EXT) / STEP))))
    return bool(self.block[r * N + c])


Plan.block_at = _block_at

_POOL = {}


def _pool_init(H, wall, spans):
    _POOL["walk"] = CG.Walk(H, wall, spans)


def _dry_job(job):
    p, goals = job
    w = _POOL["walk"]
    prev = w.field(p, [CG.px_of(q) for q in goals], 20000.0)
    return [w.path(prev, q) for q in goals]


def dry_routes(P, jobs, processes=None):
    """jobs: [(start xz, [exit xz...])] -> [[polyline or None]] by shortest dry walk on the 8 stud grid (lava, planned walls, water excluded)."""
    import multiprocessing
    n = processes or max(1, min(8, (os.cpu_count() or 2) - 2))
    if n == 1 or len(jobs) == 1:
        _pool_init(P.H, P.wall, P.spans)
        return [_dry_job(j) for j in jobs]
    with multiprocessing.Pool(n, _pool_init, (P.H, P.wall, P.spans)) as pool:
        return pool.map(_dry_job, jobs, chunksize=1)


# ----------------------------------------------------------------------------- missions on a route


def mission_spot(P, m):
    if m.get("at"):
        return tuple(m["at"])
    s = P.pois[m["site"]]
    return (s["x"], s["z"])


def is_counted(m):
    return m.get("type") in COUNTED_TYPES


def route_hits(P, pts):
    """Counted missions whose spot is within MISSION_NEAR of the polyline and at MISSION_FROM..MISSION_TO of its length."""
    total = polyline_length(pts)
    out = []
    for m in P.missions:
        if not is_counted(m):
            continue
        q = mission_spot(P, m)
        d, at = locate(pts, q)
        if d <= MISSION_NEAR and MISSION_FROM * total <= at <= MISSION_TO * total:
            out.append(dict(id=m["id"], d=round(d, 1), s=round(at, 1), frac=round(at / total, 3)))
    return sorted(out, key=lambda h: h["s"])


def enough_missions(hits):
    """True when two distinct counted missions lie >= MISSION_APART apart along the route."""
    if len(hits) < MISSIONS_PER_ROUTE:
        return False
    return hits[-1]["s"] - hits[0]["s"] >= MISSION_APART


# ----------------------------------------------------------------------------- generator rules for new places, zones, chains


def new_place_problems(P):
    """Self-check rules of the base generator for everything the overlay adds."""
    out = []
    starts = {k: (v["x"], v["z"]) for k, v in P.starts.items()}
    exits = {k: (v["x"], v["z"]) for k, v in P.exits.items()}
    sites = {k: (v["x"], v["z"], v["radius"], v["kind"]) for k, v in P.pois.items()}
    for k, a in starts.items():
        for k2, b in starts.items():
            if k < k2 and dist(a, b) < G_START_SPACING:
                out.append("start spacing %s %s %.0f" % (k, k2, dist(a, b)))
        for sid, (x, z, r, kind) in sites.items():
            if dist(a, (x, z)) - r < G_SITE_EDGE:
                out.append("start %s to site edge %s %.0f" % (k, sid, dist(a, (x, z)) - r))
        for t, b in exits.items():
            if dist(a, b) < EXTRACT_MIN + 200 and dist(a, b) < COUNT_MIN:
                out.append("exit %s closer than %d to start %s" % (t, COUNT_MIN, k))
    for t, a in exits.items():
        for t2, b in exits.items():
            if t < t2 and dist(a, b) < G_EXIT_SPACING:
                out.append("exit spacing %s %s %.0f" % (t, t2, dist(a, b)))
        for sid, (x, z, r, kind) in sites.items():
            if kind == "camp" and dist(a, (x, z)) - r < G_EXIT_CAMP:
                out.append("exit %s to camp edge %s %.0f" % (t, sid, dist(a, (x, z)) - r))
    for k, v in P.starts.items():
        if v.get("planned") and not P.flat_dry(v["x"], v["z"], FLAT_DISC, v.get("flat_range", FLAT_RANGE)):
            out.append("start %s not dry/flat" % k)
    for k, v in P.exits.items():
        if v.get("planned") and not P.flat_dry(v["x"], v["z"], FLAT_DISC, v.get("flat_range", FLAT_RANGE)):
            out.append("exit %s not dry/flat" % k)
    ids = list(sites)
    for i, a in enumerate(ids):
        for b in ids[:i]:
            A, B = P.pois[a], P.pois[b]
            if (A.get("planned") or B.get("planned")) and dist((A["x"], A["z"]), (B["x"], B["z"])) < A["radius"] + B["radius"] + 20:
                out.append("pads overlap %s %s" % (a, b))
    for k, v in P.pois.items():
        if v.get("planned"):
            if not P.flat_dry(v["x"], v["z"], v["radius"], v.get("flat_range", 40.0)):
                out.append("site %s not dry" % k)
            for t, b in exits.items():
                if dist((v["x"], v["z"]), b) < v["radius"] + 60:
                    out.append("site %s on exit %s" % (k, t))
    return out


def _flat_dry(self, x, z, r, rng=8.0):
    hs = []
    for rr in range(max(0, math.ceil((z - r + EXT) / STEP)), min(N - 1, int((z + r + EXT) / STEP)) + 1):
        dz = rr * STEP - EXT - z
        w = math.sqrt(max(0.0, r * r - dz * dz))
        for c in range(max(0, math.ceil((x - w + EXT) / STEP)), min(N - 1, int((x + w + EXT) / STEP)) + 1):
            k = rr * N + c
            if self.H[rr][c] < 0.3 or self.wall[k]:
                return False
            hs.append(self.H[rr][c])
    return bool(hs) and max(hs) - min(hs) <= rng


Plan.flat_dry = _flat_dry


def zone_rect(z):
    """The rectangle that must be free: the reserve when the zone has one (the kit may grow into it)."""
    res = z.get("reserve") or [z["w"], z["d"]]
    return (z["x"], z["z"], res[0], res[1])


def zone_problems(P, z, others=()):
    """A kit zone must not overlap sites, roads, starts, exits, mountain chains, water, lava or another zone."""
    out = []
    if z.get("region_ref"):
        return out  # the volcano region of the base map: its own play area, nothing to place
    if z.get("circle"):
        rect, circ = None, (z["x"], z["z"], z["circle"])
    else:
        rect, circ = zone_rect(z), None
    own = z.get("base_ref")

    def gap_circle(c, r):
        return rect_circle_gap(rect, c, r) if rect else dist((circ[0], circ[1]), c) - circ[2] - r
    for sid, p in P.pois.items():
        if sid != own and gap_circle((p["x"], p["z"]), p["radius"]) < 0:
            out.append("%s overlaps site %s" % (z["id"], sid))
    for k, p in list(P.starts.items()) + list(P.exits.items()):
        if gap_circle((p["x"], p["z"]), p["radius"] + 40) < 0:
            out.append("%s overlaps start/exit %s" % (z["id"], k))
    if not hasattr(P, "road_boxes"):
        P.road_boxes = []
        for rd in P.roads:
            pp = [tuple(q) for q in rd["points"]]
            P.road_boxes.append((min(p[0] for p in pp), min(p[1] for p in pp), max(p[0] for p in pp), max(p[1] for p in pp), rd, pp))
    if rect:
        bb = (rect[0] - rect[2] / 2 - 60, rect[1] - rect[3] / 2 - 60, rect[0] + rect[2] / 2 + 60, rect[1] + rect[3] / 2 + 60)
    else:
        bb = (circ[0] - circ[2] - 60, circ[1] - circ[2] - 60, circ[0] + circ[2] + 60, circ[1] + circ[2] + 60)
    for bx0, bz0, bx1, bz1, rd, pts in P.road_boxes:
        if bx1 < bb[0] or bx0 > bb[2] or bz1 < bb[1] or bz0 > bb[3]:
            continue
        hw = {"main": 14.0, "side": 10.0, "path": 7.0}.get(rd.get("kind"), 7.0)
        if rect:
            if rect_polyline_gap(rect, pts) < hw + 5:
                out.append("%s overlaps road %s" % (z["id"], rd["id"]))
        elif poly_dist((circ[0], circ[1]), pts) < circ[2] + hw:
            out.append("%s overlaps road %s" % (z["id"], rd["id"]))
    vol = P.volcano
    if rect and rect_circle_gap(rect, (vol["x"], vol["z"]), vol["radius"]) < 40 and not z.get("in_volcano"):
        out.append("%s inside the volcano play area" % z["id"])
    if circ and dist((circ[0], circ[1]), (vol["x"], vol["z"])) < circ[2] + vol["radius"]:
        out.append("%s inside the volcano play area" % z["id"])
    if rect:
        x0, x1, z0, z1 = rect[0] - rect[2] / 2, rect[0] + rect[2] / 2, rect[1] - rect[3] / 2, rect[1] + rect[3] / 2
        if max(abs(x0), abs(x1), abs(z0), abs(z1)) > EXT - 100:
            out.append("%s outside the map" % z["id"])
        wet = 0
        for xx in range(int(x0), int(x1) + 1, 16) if not z.get("base_ref") else ():  # a reserve of the base map may lie on water (harbour, water city)
            for zz in range(int(z0), int(z1) + 1, 16):
                if P.wet(xx, zz):
                    wet += 1
        if wet:
            out.append("%s on water, lava or a planned wall (%d samples)" % (z["id"], wet))
        for o in others:
            if o["id"] != z["id"] and not o.get("circle") and rects_gap(rect, zone_rect(o)) < 30:
                out.append("%s overlaps zone %s" % (z["id"], o["id"]))
    for ch in P.chains:
        for seg in chain_segments(ch):
            for q in dense(seg, 30.0):
                if rect and rect_circle_gap(rect, q, ch["width"] / 2) < 0:
                    out.append("%s overlaps chain %s" % (z["id"], ch["id"]))
                    break
    return sorted(set(out))


def chain_problems(P):
    out = []
    for ch in P.chains:
        if len(ch.get("passes", [])) > 2 or not ch.get("passes"):
            out.append("chain %s has %d passes (1-2 wanted)" % (ch["id"], len(ch.get("passes", []))))
        for seg in chain_segments(ch):
            for q in dense(seg, 30.0):
                for k, p in P.pois.items():
                    if dist(q, (p["x"], p["z"])) < p["radius"] + ch["width"] / 2:
                        out.append("chain %s through site %s" % (ch["id"], k))
                for k, p in list(P.starts.items()) + list(P.exits.items()):
                    if dist(q, (p["x"], p["z"])) < 40 + ch["width"] / 2:
                        out.append("chain %s through %s" % (ch["id"], k))
    return sorted(set(out))


# ----------------------------------------------------------------------------- the whole evaluation


def realm_of(P, x, z):
    for k in ("human", "elf", "dwarf", "orc"):
        if in_poly((x, z), [tuple(q) for q in P.regions[k]["polygon"]]):
            return k
    return "human"


def compute_routes(P, processes=None):
    """Counted exits of every start, walk test and both routes (road graph, shortest dry walk)."""
    G = RoadGraph(P)
    jobs, meta = [], []
    for sid, s in P.starts.items():
        ce = counted_exits(P, sid)
        meta.append((sid, ce))
        jobs.append(((s["x"], s["z"]), [(P.exits[t]["x"], P.exits[t]["z"]) for t in ce]))
    dry = dry_routes(P, jobs, processes)
    pairs = []
    for (sid, ce), ways in zip(meta, dry):
        s = P.starts[sid]
        for t, w in zip(ce, ways):
            e = P.exits[t]
            rr = G.route((s["x"], s["z"]), (e["x"], e["z"]))
            pairs.append(dict(start=sid, exit=t, line=round(dist((s["x"], s["z"]), (e["x"], e["z"])), 1),
                              walkable=walkable(P, (s["x"], s["z"]), (e["x"], e["z"])),
                              road=rr, dry=w))
    return G, pairs


def evaluate(P, processes=None, verbose=True):
    """Runs every check, returns the merged plan (dict for masterplan.json). FAILS collects failures."""
    del FAILS[:]
    check("overlay references exist", not P.errors, P.errors[:5] or "")
    bad = verify_sums(P.base_dir) if os.path.isfile(os.path.join(P.base_dir, "SHA256SUMS.txt")) else ["no SHA256SUMS.txt"]
    check("base files match their sha256 list", not bad, bad)
    ids = [m["id"] for m in P.missions]
    check("mission ids unique", len(ids) == len(set(ids)))
    bad = [m["id"] for m in P.missions if m.get("next") and m["next"] not in ids]
    check("mission chain links exist", not bad, bad)
    bad = [m["id"] for m in P.missions if m["type"] not in COUNTED_TYPES + ENGINE_TYPES]
    check("mission types known", not bad, bad)
    per = {}
    for s in P.starts.values():
        per.setdefault(realm_of(P, s["x"], s["z"]), []).append(s["id"])
    check("four starts per realm", all(len(per.get(r, [])) == 4 for r in ("human", "elf", "dwarf", "orc")) and len(P.starts) == 16,
          {r: len(v) for r, v in per.items()})
    mn = min(dist((s["x"], s["z"]), (e["x"], e["z"])) for s in P.starts.values() for e in P.exits.values())
    check("no exit closer than %d to any start" % COUNT_MIN, mn >= COUNT_MIN, "nearest %.0f" % mn)
    check("generator rules for the new places (spacing, 220 to site edges, exit spacing, exit to camp edge, dry flat)", not new_place_problems(P),
          new_place_problems(P)[:8] or "")
    check("mountain chains: 1-2 passes, no site or start in a chain", not chain_problems(P), chain_problems(P)[:6] or "%d chains" % len(P.chains))
    G, pairs = compute_routes(P, processes)
    check("roads cross the chains only through passes (no cut road piece)", G.cut == 0, "%d pieces cut" % G.cut)
    check("stub roads join the network", all(rkey(rd["points"][0]) in G.adj and rkey(rd["points"][-1]) in G.adj for rd in P.roads), "")
    added = sim_add_extraction(P)
    check("RealmPlan.addExtraction (walkable + standable probes) would add no exit", not added, added)
    probs = []
    for sid, s in P.starts.items():
        a = (s["x"], s["z"])
        good = [p for p in pairs if p["start"] == sid and p["walkable"] and p["dry"]]
        if len(good) < 2:
            probs.append("%s: %d counted walkable dry exits" % (sid, len(good)))
        near = min(P.exits, key=lambda t: dist(a, (P.exits[t]["x"], P.exits[t]["z"])))
        if not walkable(P, a, (P.exits[near]["x"], P.exits[near]["z"])):
            probs.append("%s: nearest exit %s not walkable" % (sid, near))
        camps = [k for k, p in P.pois.items() if p["kind"] == "camp" and dist(a, (p["x"], p["z"])) <= LOOT_RADIUS]
        if len(camps) < 2:
            probs.append("%s: %d camps within %d" % (sid, len(camps), LOOT_RADIUS))
        for k, p in P.pois.items():
            if p["kind"] in ("camp", "village", "castle", "burnt", "surprise") and dist(a, (p["x"], p["z"])) - p["radius"] < SAFE_RADIUS:
                probs.append("%s: %.0f studs to the edge of %s" % (sid, dist(a, (p["x"], p["z"])) - p["radius"], k))
    check("RealmPlan.findProblems mirror (exits, camps within 900, 220 to camp/site edge, walkable nearest exit)", not probs, probs[:8] or "%d starts" % len(P.starts))
    missing = []
    minroad = mindry = 10 ** 6
    for p in pairs:
        p["missions_road"] = route_hits(P, p["road"]) if p["road"] else None
        p["missions_dry"] = route_hits(P, p["dry"]) if p["dry"] else None
        for kind, hits in (("road", p["missions_road"]), ("dry", p["missions_dry"])):
            if hits is None:
                missing.append("%s->%s no %s route" % (p["start"][-2:], p["exit"], kind))
            elif not enough_missions(hits):
                missing.append("%s->%s %s %d" % (p["start"][-2:], p["exit"], kind, len(hits)))
        if p["missions_road"] is not None:
            minroad = min(minroad, len(p["missions_road"]))
        if p["missions_dry"] is not None:
            mindry = min(mindry, len(p["missions_dry"]))
        for kind, key in (("road", "road"), ("dry", "dry")):
            if p[key]:
                p[kind + "_len"] = round(polyline_length(p[key]))
                p[kind + "_min"] = round(polyline_length(p[key]) / WALK_SPEED / 60.0, 1)
    check("every counted pair has >=2 counted missions 300 apart on the road route AND on the dry route", not missing,
          missing[:10] or "%d pairs, min %d (road) / %d (dry) missions" % (len(pairs), minroad, mindry))
    zp = []
    for z in P.zones:
        zp += zone_problems(P, z, P.zones)
    check("kit zones free of sites, roads, starts, exits, chains, water and each other", not zp, zp[:8] or "%d zones" % len(P.zones))
    return dict(pairs=pairs, G=G, minroad=minroad, mindry=mindry)


# ----------------------------------------------------------------------------- merged plan (masterplan.json)

REALM_DE = {"human": "Menschenland", "elf": "Elfenwald", "dwarf": "Zwergengebirge", "orc": "Aschenmark"}
REALM_COL = {"human": (40, 90, 200), "elf": (20, 150, 60), "dwarf": (140, 80, 20), "orc": (190, 30, 30)}
TEAM_COL = {"Orks": (200, 40, 40), "Elfen": (30, 150, 70), "Zwerge": (150, 90, 30), "Menschen": (50, 100, 210), "Berge/Vulkan": (230, 120, 20), "Kulisse": (120, 120, 120)}


def numbering(P):
    """S1.. for the starts, M1.. for the missions in quest-line order (realm by realm)."""
    sno = {sid: i for i, sid in enumerate(sorted(P.starts), 1)}
    order = []
    for realm in ("human", "elf", "dwarf", "orc"):
        ms = [m for m in P.missions if m["realm"] == realm]
        ms.sort(key=lambda m: (m.get("line", ""), m.get("step", 0)))
        order += ms
    mno = {m["id"]: i for i, m in enumerate(order, 1)}
    return sno, mno


def poi_name(P, pid):
    return P.pois[pid]["name"]


def merged(P, res):
    sno, mno = numbering(P)
    pairs = res["pairs"]
    out = dict(meta=dict(map="Kompaktkarte 13312 x 13312 Studs (x Ost, z Süd, Ursprung Kartenmitte)", terrain_built=False,
                         note="Die Kompaktkarte ist NICHT im Studio-Place gebaut (der Place hat noch das alte 16000-Studs-Gelände).",
                         base_sha256=os.path.join("base", "SHA256SUMS.txt"), walk_speed_studs_per_s=WALK_SPEED),
               starts=[], exits=[], missions=[], new_sites=[], zones=P.zones, chains=P.chains, volcano=P.ov.get("volcano"), pair_routes=[])
    nonspecial = [p for p in P.pois.values() if p["kind"] in ("village", "castle", "burnt", "camp") and p["type"] != "guarded_camp" or p["kind"] in ("village", "castle")]
    for sid, s in sorted(P.starts.items()):
        near = min(nonspecial, key=lambda p: dist((s["x"], s["z"]), (p["x"], p["z"])))
        mine = [p for p in pairs if p["start"] == sid]
        out["starts"].append(dict(id=sid, no=sno[sid], name="S%d bei %s" % (sno[sid], near["name"]), realm=realm_of(P, s["x"], s["z"]), x=s["x"], z=s["z"],
                                  status="neu, geplant" if s.get("planned") else "aus der Basiskarte", exits=[dict(
                                      tag=p["exit"], line=p["line"], walkable_probe=p["walkable"], road_len=p.get("road_len"), road_min=p.get("road_min"),
                                      dry_len=p.get("dry_len"), dry_min=p.get("dry_min"),
                                      missions_road=[mno[h["id"]] for h in p["missions_road"] or []], missions_dry=[mno[h["id"]] for h in p["missions_dry"] or []]) for p in mine]))
    for t, e in P.exits.items():
        out["exits"].append(dict(tag=t, name=e["name"], x=e["x"], z=e["z"], status="neu, geplant" if e.get("planned") else "aus der Basiskarte"))
    for m in sorted(P.missions, key=lambda m: mno[m["id"]]):
        d = dict(m, no=mno[m["id"]], spot=list(mission_spot(P, m)))
        d["site_status"] = "gebaut im alten Gelände" if m.get("site") == "village_muehlfurt" and m["id"] == "m_torfestung" else (
            "geplant (Basiskarte)" if m.get("site") in P.world_ids else "geplant (neu)")
        out["missions"].append(d)
    out["new_sites"] = [p for p in P.pois.values() if p.get("planned")]
    return out


# ----------------------------------------------------------------------------- pictures


def prepare_visuals(P):
    import masterplan_draw as D
    cm = [None] * N
    for tl in P.info["tiles"]:
        w, h, bits, ct, rows = read_png(os.path.join(P.base_dir, tl["colormap"]))
        pw = tl["pixel_window"]
        for r, row in enumerate(rows):
            if cm[pw["row0"] + r] is None:
                cm[pw["row0"] + r] = bytearray(N * 3)
            cm[pw["row0"] + r][pw["col0"] * 3:(pw["col0"] + w) * 3] = row
    return D, cm


def sub2(H, lava, block):
    n2 = (N + 1) // 2
    H2 = [array.array("f", H[r][::2]) for r in range(0, N, 2)]
    l2, b2 = bytearray(n2 * n2), bytearray(n2 * n2)
    for i, r in enumerate(range(0, N, 2)):
        for j, c in enumerate(range(0, N, 2)):
            l2[i * n2 + j] = lava[r * N + c]
            b2[i * n2 + j] = block[r * N + c]
    return H2, l2, b2, n2


def layer(D, cv, view, P, res, sno, mno, detail, placer):
    """Chains, zones, roads, routes, sites, missions, starts, exits on a canvas."""
    spp = view.spp
    S = 3 if detail else 2
    # roads
    for rd in P.roads:
        pts = [tuple(q) for q in rd["points"]]
        if not any(view.inside(p[0], p[1], 50) for p in pts[::6]):
            continue
        col = {"main": (235, 220, 160), "side": (215, 195, 140), "path": (190, 170, 120)}.get(rd.get("kind"), (200, 180, 130))
        cv.poly(view.pts(pts), col, 2.0 if rd.get("kind") == "main" else 1.2, 0.9)
    # chains
    for ch in P.chains:
        for seg in chain_segments(ch):
            cv.poly(view.pts(seg), (88, 70, 62), max(3.0, ch["width"] / spp), 0.75)
        for ps in ch["passes"]:
            if view.inside(ps["x"], ps["z"], 100):
                x, y = view.to(ps["x"], ps["z"])
                cv.ring(x, y, max(7, ps["width"] / 2 / spp), (255, 235, 90), 3)
    # zones
    for z in P.zones:
        col = TEAM_COL.get(z["team"], (90, 90, 90))
        if z.get("circle") and not z.get("region_ref"):
            x, y = view.to(z["x"], z["z"])
            cv.ring(x, y, z["circle"] / spp, col, 3)
        elif z.get("region_ref"):
            x, y = view.to(z["x"], z["z"])
            cv.dashed([(x + z["circle"] / spp * math.cos(a * math.pi / 60), y + z["circle"] / spp * math.sin(a * math.pi / 60)) for a in range(121)], col, 4, 30, 14)
        else:
            rx, rz, rw, rd_ = zone_rect(z)
            a, b = view.to(rx - rw / 2, rz - rd_ / 2)
            c, d = view.to(rx + rw / 2, rz + rd_ / 2)
            if z.get("reserve"):
                cv.dashed([(a, b), (c, b), (c, d), (a, d), (a, b)], col, 2, 12, 8)
                x0, y0 = view.to(z["x"] - z["w"] / 2, z["z"] - z["d"] / 2)
                x1, y1 = view.to(z["x"] + z["w"] / 2, z["z"] + z["d"] / 2)
                cv.rect(x0, y0, x1, y1, col, 0.45)
                cv.frame(int(x0), int(y0), int(x1), int(y1), col, 3)
            else:
                cv.rect(a, b, c, d, col, 0.28)
                cv.frame(int(a), int(b), int(c), int(d), col, 3)
    # routes (dry)
    for p in res["pairs"]:
        if p["dry"]:
            col = REALM_COL[realm_of(P, P.starts[p["start"]]["x"], P.starts[p["start"]]["z"])]
            cv.poly(view.pts(p["dry"]), col, 2.0 if detail else 1.4, 0.85)
    # sites
    for pid, s in P.pois.items():
        if not view.inside(s["x"], s["z"], 200):
            continue
        x, y = view.to(s["x"], s["z"])
        cv.ring(x, y, max(3, s["radius"] / spp), (255, 255, 255) if not s.get("planned") else (255, 170, 60), 1.5, 0.9)
    # missions
    for m in P.missions:
        sp = mission_spot(P, m)
        if not view.inside(sp[0], sp[1], 30):
            continue
        x, y = view.to(*sp)
        col = REALM_COL[m["realm"]] if is_counted(m) else (150, 60, 160)
        cv.rect(x - 5, y - 5, x + 6, y + 6, (255, 255, 255))
        cv.rect(x - 4, y - 4, x + 5, y + 5, col)
        if detail:
            s = str(mno[m["id"]])
            w, h = D.text_size(s, 2)
            box = placer.place(w + 4, 16, x, y, [(7, -22), (7, 8), (-w - 11, -22), (-w - 11, 8), (7, -8), (-w - 11, -8), (-w // 2, -30), (-w // 2, 14)])
            if box:
                cv.rect(box[0], box[1], box[2], box[3], (255, 255, 245), 0.85)
                cv.text(box[0] + 2, box[1] - 1, s, col if is_counted(m) else (120, 30, 130), 2, halo=None)
    # exits and starts on top
    for t, e in P.exits.items():
        if not view.inside(e["x"], e["z"], 40):
            continue
        x, y = view.to(e["x"], e["z"])
        cv.fill_poly([(x, y - 11), (x - 10, y + 8), (x + 10, y + 8)], (230, 30, 30))
        cv.poly([(x, y - 11), (x - 10, y + 8), (x + 10, y + 8)], (255, 255, 255), 1.5, closed=True)
        w, h = D.text_size(t, S)
        box = placer.place(w + 8, 9 * S + 6, x, y, [(12, -9 * S - 6), (12, 4), (-w - 20, -9 * S - 6), (-w - 20, 4), (-w // 2, 12), (-w // 2, -9 * S - 22)])
        if box:
            cv.label_box(box[0] + 3, box[1] + 3, t, (140, 0, 0), (255, 235, 235), S, 3)
    for sid, s in P.starts.items():
        if not view.inside(s["x"], s["z"], 40):
            continue
        x, y = view.to(s["x"], s["z"])
        cv.fill_poly([(x, y - 12), (x + 12, y), (x, y + 12), (x - 12, y)], (30, 70, 230))
        cv.poly([(x, y - 12), (x + 12, y), (x, y + 12), (x - 12, y)], (255, 255, 255), 1.5, closed=True)
        t = "S%d" % sno[sid]
        w, h = D.text_size(t, S)
        box = placer.place(w + 8, 9 * S + 6, x, y, [(14, -9 * S - 8), (14, 6), (-w - 24, -9 * S - 8), (-w - 24, 6), (-w // 2, 14), (-w // 2, -9 * S - 24)])
        if box:
            cv.label_box(box[0] + 3, box[1] + 3, t, (0, 20, 140), (225, 235, 255), S, 3)
    draw_names(D, cv, view, P, placer, detail)


def label_pois(P, detail):
    """Places that get a name on the map: villages, towns, castles, forts, tree settlements, the elf city, the water city; burnt villages only in detail.
    Bandit camps and small surprise spots stay unlabelled."""
    out = []
    for pid, p in P.pois.items():
        t, k = p.get("type"), p.get("kind")
        if p.get("planned") or k == "camp":
            continue
        if k in ("village", "castle") or t in ("tree_settlement", "water_city", "fortress2") or (detail and k == "burnt"):
            out.append((pid, p["name"].replace(" (Reserve)", "")))
    return out


def draw_names(D, cv, view, P, placer, detail, S=2):
    """Names last, so that start, exit and mission labels keep their places; the first free offset around the ring wins."""
    spp, skipped = view.spp, []
    order = sorted(label_pois(P, detail), key=lambda t: -P.pois[t[0]]["radius"])
    for pid, name in order:
        p = P.pois[pid]
        if not view.inside(p["x"], p["z"], -10):
            continue
        x, y = view.to(p["x"], p["z"])
        r = max(4, p["radius"] / spp) + 3
        w, h = D.text_size(name, S)
        h = 9 * S
        offs = []
        for k in (1.0, 1.8, 2.8, 4.0):
            q = r * k
            offs += [(q, -h / 2), (-w - q, -h / 2), (-w / 2, q), (-w / 2, -h - q), (q, q * 0.7), (-w - q, q * 0.7), (q, -h - q * 0.7), (-w - q, -h - q * 0.7)]
        offs = [(dx, dy) for dx, dy in offs if x + dx >= 4 and x + dx + w + 6 <= view.w - 4 and y + dy >= 4 and y + dy + h + 2 <= view.h - 4]
        box = placer.place(w + 6, h + 2, x, y, offs)
        if not box:
            skipped.append(name)
            continue
        col = (120, 0, 0) if p["kind"] == "burnt" else ((10, 10, 90) if p["kind"] == "castle" else (0, 50, 10))
        cv.text(box[0] + 3, box[1] - S, name, col, S, halo=(255, 255, 255))
    if skipped:
        print("labels without room:", skipped)


def legend(cv, x, y, D, items, title):
    w = 20 + max(D.text_size(t, 2)[0] for t, _ in items + [(title, None)]) + 40
    h = 40 + 26 * len(items)
    cv.rect(x, y, x + w, y + h, (255, 255, 250), 0.93)
    cv.frame(x, y, x + w, y + h, (50, 50, 50), 2)
    cv.text(x + 10, y + 8, title, (0, 0, 0), 2, halo=None)
    for i, (t, how) in enumerate(items):
        yy = y + 38 + 26 * i
        how(cv, x + 22, yy + 7)
        cv.text(x + 48, yy, t, (0, 0, 0), 2, halo=None)


def std_legend(cv, x, y, D):
    def diamond(c, a, b):
        c.fill_poly([(a, b - 8), (a + 8, b), (a, b + 8), (a - 8, b)], (30, 70, 230))

    def tri(c, a, b):
        c.fill_poly([(a, b - 8), (a - 8, b + 6), (a + 8, b + 6)], (230, 30, 30))

    def sq(col):
        return lambda c, a, b: c.rect(a - 5, b - 5, a + 6, b + 6, col)

    def line(col, t):
        return lambda c, a, b: c.line(a - 14, b, a + 14, b, col, t)

    def rect(col):
        return lambda c, a, b: (c.rect(a - 12, b - 7, a + 12, b + 8, col, 0.4), c.frame(a - 12, b - 7, a + 13, b + 9, col, 2))

    items = [("S = Startpunkt", diamond), ("E = Ausgang", tri), ("Zahl = Mission (Liste im README)", sq((190, 30, 30))),
             ("lila = Extra-Mission, braucht Engine", sq((150, 60, 160))), ("Linie = trockener Weg Start-Ausgang", line((190, 30, 30), 2)),
             ("braun = geplante Bergkette", line((88, 70, 62), 6)), ("gelber Ring = Pass", lambda c, a, b: c.ring(a, b, 8, (255, 235, 90), 3)),
             ("Kasten = Bau-Zone eines Teams", rect((200, 40, 40))), ("weisser Ring = Ort der Basiskarte", lambda c, a, b: c.ring(a, b, 8, (255, 255, 255), 2)),
             ("oranger Ring = neuer geplanter Ort", lambda c, a, b: c.ring(a, b, 8, (255, 170, 60), 2)), ("beige Linie = Strasse", line((235, 220, 160), 3))]
    legend(cv, x, y, D, items, "Legende")


def realm_bbox(P, realm):
    poly = [tuple(q) for q in P.regions[realm]["polygon"]]
    xs, zs = [p[0] for p in poly], [p[1] for p in poly]
    return max(-EXT, min(xs) - 200), max(-EXT, min(zs) - 200), min(EXT, max(xs) + 200), min(EXT, max(zs) + 200)


def render_all(P, res, outdir=OUT):
    D, cm = prepare_visuals(P)
    sno, mno = numbering(P)
    print("shading ...", flush=True)
    relief = D.shade_grid(P.H, N, STEP, cm, P.lava, P.block)
    segs50 = D.contour_segments(P.H, N, STEP, EXT, 50.0, 2)
    segs100 = D.contour_segments(P.H, N, STEP, EXT, 100.0, 2)
    TOP, RIGHT = 150, 560
    # one picture per realm: 50 stud lines on the flat realms (index line every 100), 100 stud lines (index every 500) on the dwarf mountains
    for realm, fname in (("human", "menschen.png"), ("elf", "elfen.png"), ("dwarf", "zwerge.png"), ("orc", "orks.png")):
        x0, z0, x1, z1 = realm_bbox(P, realm)
        view = D.View(x0, z0, x1, z1, max(x1 - x0, z1 - z0) / 2300.0)
        cv = D.Canvas(view.w, view.h)
        D.paint_terrain(cv, view, relief, N, EXT, STEP)
        placer = D.Placer()
        poly = [tuple(q) for q in P.regions[realm]["polygon"]]
        cv.dashed(view.pts(poly + poly[:1]), (255, 255, 255), 3, 24, 12)
        fine = realm != "dwarf"
        D.draw_contours(cv, view, segs50 if fine else segs100, 100 if fine else 500, 200 if fine else 500, placer, 2, label_gap=520.0)
        layer(D, cv, view, P, res, sno, mno, True, placer)
        bx, by = 30, view.h - 40
        L = 1000.0 / view.spp
        cv.rect(bx, by, bx + L, by + 8, (0, 0, 0))
        cv.text(bx, by - 26, "1000 Studs (ca. 1 Minute Gehzeit: %d Studs = 1 s)" % 16, (0, 0, 0), 2)
        out = D.framed(cv, TOP, RIGHT)
        out.text(20, 16, REALM_DE[realm].upper(), REALM_COL[realm], 5, halo=None)
        out.text(20, 66, "Höhenlinien alle %d Studs, dicke Linie alle %d, Zahlen = Höhe (y) in Studs" % ((50, 100) if fine else (100, 500)), (0, 0, 0), 2, halo=None)
        out.text(20, 92, "Hillshade + Höhenlinien | Missionsnummern: Liste im README | Maßstab unten links", (0, 0, 0), 2, halo=None)
        std_legend(out, cv.w + 20, 14, D)
        out.save(os.path.join(outdir, fname))
        print("wrote", fname, flush=True)
    # overview
    view = D.View(-EXT, -EXT, EXT, EXT, 5.6)
    cv = D.Canvas(view.w, view.h)
    D.paint_terrain(cv, view, relief, N, EXT, STEP)
    placer = D.Placer()
    for realm in REALM_DE:
        poly = [tuple(q) for q in P.regions[realm]["polygon"]]
        cv.dashed(view.pts(poly + poly[:1]), (255, 255, 255), 3, 24, 12)
    rl = {}
    for realm, (lx, lz) in {"human": (-500, 1900), "elf": (-4300, 1400), "dwarf": (-1000, -5800), "orc": (3000, 4500)}.items():
        x, y = view.to(lx, lz)
        w, h = D.text_size(REALM_DE[realm].upper(), 5)
        placer.add((x - w / 2 - 4, y - 4, x + w / 2 + 4, y + h + 4))
        rl[realm] = (x, y)
    layer(D, cv, view, P, res, sno, mno, False, placer)
    for realm, (x, y) in rl.items():
        cv.text(x, y, REALM_DE[realm].upper(), (255, 255, 255), 5, halo=(0, 0, 0), anchor="c")
    out = D.framed(cv, 190, RIGHT)
    out.text(20, 16, "VIER REICHE - ÜBERSICHT", (0, 0, 0), 5, halo=None)
    out.text(20, 70, "16 Starts (4 je Reich), %d Ausgänge, %d Missionen, %d Zonen" % (len(P.exits), len(P.missions), len(P.zones)), (0, 0, 0), 2, halo=None)
    out.text(20, 98, "PLANUNG: die Kompaktkarte ist noch NICHT im Studio-Place gebaut.", (170, 0, 0), 2, halo=None)
    out.text(20, 126, "Einzelne Reiche mit Höhenlinien und Missionsnummern: menschen/elfen/zwerge/orks.png", (0, 0, 0), 2, halo=None)
    out.text(20, 152, "Höhenkarte der ganzen Welt: hoehenkarte.png", (0, 0, 0), 2, halo=None)
    std_legend(out, cv.w + 20, 14, D)
    out.save(os.path.join(outdir, "uebersicht.png"))
    print("wrote uebersicht.png", flush=True)
    # height map
    H2, l2, b2, n2 = sub2(P.H, P.lava, P.block)
    hrows = D.shade_grid(H2, n2, STEP * 2, None, l2, b2, mode="height")
    view = D.View(-EXT, -EXT, EXT, EXT, 5.6)
    cv = D.Canvas(view.w, view.h)
    D.paint_terrain(cv, view, hrows, n2, EXT, STEP * 2)
    placer = D.Placer()
    D.draw_contours(cv, view, segs100, 500, 500, placer, 2, label_gap=900.0)
    for realm in REALM_DE:
        poly = [tuple(q) for q in P.regions[realm]["polygon"]]
        cv.dashed(view.pts(poly + poly[:1]), (255, 255, 255), 3, 24, 12)
    out = D.framed(cv, 130, RIGHT)
    out.text(20, 16, "HÖHENKARTE", (0, 0, 0), 5, halo=None)
    out.text(20, 66, "Höhenlinien alle 100 Studs (dick alle 500), Zahlen = y in Studs", (0, 0, 0), 2, halo=None)
    out.text(20, 92, "tiefster Punkt %.0f, höchster Punkt %.0f Studs, Wasser y < 0.3" % (min(min(r) for r in P.H), max(max(r) for r in P.H)), (0, 0, 0), 2, halo=None)
    rx, ry, rw, rh = cv.w + 40, 60, 40, 520
    for i in range(rh):
        hh = 1100 - 1130 * i / rh
        out.rect(rx, ry + i, rx + rw, ry + i + 1, D.hypso(hh))
    out.frame(rx, ry, rx + rw, ry + rh, (0, 0, 0), 2)
    for hv in (1000, 800, 600, 400, 200, 0):
        yy = ry + (1100 - hv) / 1130 * rh
        out.line(rx + rw, yy, rx + rw + 10, yy, (0, 0, 0), 2)
        out.text(rx + rw + 14, yy - 8, str(hv), (0, 0, 0), 2, halo=(255, 255, 255))
    out.text(rx - 10, ry - 28, "Höhe y", (0, 0, 0), 2)
    out.save(os.path.join(outdir, "hoehenkarte.png"))
    print("wrote hoehenkarte.png", flush=True)


# ----------------------------------------------------------------------------- README tables and main


def table_starts(mp):
    rows = ["| Start | Reich | Ausgang | Luftlinie | trockener Weg (Studs / Min.) | Strasse (Studs / Min.) | Missionen trockener Weg | Missionen Strasse |", "|---|---|---|---|---|---|---|---|"]
    for s in mp["starts"]:
        for e in s["exits"]:
            rows.append("| %s | %s | %s | %d | %s / %s | %s / %s | %s | %s |" % (
                s["name"], REALM_DE[s["realm"]], e["tag"], e["line"], e["dry_len"], str(e["dry_min"]).replace(".", ","), e["road_len"], str(e["road_min"]).replace(".", ","),
                ", ".join("M%d" % i for i in e["missions_dry"]), ", ".join("M%d" % i for i in e["missions_road"])))
    return "\n".join(rows)


def table_missions(mp):
    rows = ["| Nr | Id | Reich | Questreihe (Schritt) | Titel | Ziel | Typ | Gegner | Belohnung | Ort | Status |", "|---|---|---|---|---|---|---|---|---|---|---|"]
    for m in mp["missions"]:
        rows.append("| M%d | `%s` | %s | %s (%s) | %s | %s | %s | %s | Stufe %s | (%d / %d) %s | %s; %s |" % (
            m["no"], m["id"], REALM_DE[m["realm"]], m.get("line", "-"), m.get("step", "-"), m["title"], m["story"].replace("|", "/"), m["type"], m["enemies"], m["reward_tier"],
            m["spot"][0], m["spot"][1], m.get("site") or "frei", m["site_status"], m["label"]))
    return "\n".join(rows)


def table_zones(mp):
    rows = ["| Zone | Team | Bausatz | Mitte x / z | Grösse (Breite x Tiefe) | Reserve | Anmerkung |", "|---|---|---|---|---|---|---|"]
    for z in mp["zones"]:
        if z.get("circle") and not z.get("region_ref"):
            size = "Kegel Radius %d" % z["circle"]
        elif z.get("region_ref"):
            size = "Region Radius %d (Basiskarte)" % z["circle"]
        else:
            size = "%d x %d" % (z["w"], z["d"])
        res = "%d x %d" % tuple(z["reserve"]) if z.get("reserve") else "-"
        rows.append("| %s | %s | %s | %d / %d | %s | %s | %s |" % (z["id"], z["team"], z["kit"], z["x"], z["z"], size, res, z.get("status", "")))
    return "\n".join(rows)


def table_chains(mp):
    rows = ["| Kette | Pässe (Mitte x / z, Breite) | Strasse im Pass |", "|---|---|---|"]
    for c in mp["chains"]:
        rows.append("| %s | %s | - |" % (c["name"], "; ".join("%d / %d, %d" % (p["x"], p["z"], p["width"]) for p in c["passes"])))
    return "\n".join(rows)


def table_stats(mp):
    st = mp["stats"]
    return "\n".join([
        "Ergebnis der Prüfung: %d zählende Start-Ausgang-Paare, auf jeder Route mindestens %d (Straße) bzw. %d (Fußweg) zählende Missionen." % (st["pairs"], st["min_road"], st["min_dry"]),
        "",
        "Echte Gehzeiten der %d Paare bei 16 Studs/s (Länge der berechneten Route, nicht Luftlinie):" % st["pairs"],
        "",
        "| Route | Länge (Studs) min - max | Gehzeit (Min.) min - max - Mittel |",
        "|---|---|---|",
        "| trockener Fußweg | %d - %d | %s - %s - %s |" % (st["dry_len_min"], st["dry_len_max"], st["dry_min_min"], st["dry_min_max"], st["dry_min_avg"]),
        "| Straße | %d - %d | %s - %s - %s |" % (st["road_len_min"], st["road_len_max"], st["road_min_min"], st["road_min_max"], st["road_min_avg"]),
        "",
        "Straßenstiche (Verbindung neuer Starts und Ausgänge zum Straßennetz): %d Stück, der längste ist `%s` mit %d Studs; länger als 200 Studs: %s." % (
            st["spur_count"], st["spur_max_id"], st["spur_max"], st["spur_over200"]),
        "",
        "Die Routen je Paar (ausgedünnt) stehen in `masterplan.json` unter `pair_routes`."])


def update_readme(mp, path=os.path.join(OUT, "README.md")):
    with open(path, encoding="utf-8") as fh:
        txt = fh.read()
    for key, fn in (("STARTS", table_starts), ("MISSIONEN", table_missions), ("ZONEN", table_zones), ("KETTEN", table_chains), ("STATS", table_stats)):
        a, b = "<!--%s-->" % key, "<!--/%s-->" % key
        if a in txt:
            i, j = txt.index(a) + len(a), txt.index(b)
            txt = txt[:i] + "\n" + fn(mp) + "\n" + txt[j:]
    stats = mp["stats"]
    for key in stats:
        txt = txt.replace("{{%s}}" % key, str(stats[key]))
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(txt)


def stats_extra(P, res, mp):
    """Real route times and the longest spur roads, computed from the pairs and the overlay roads (README placeholders)."""
    def rng(key):
        v = [p[key] for p in res["pairs"] if p.get(key) is not None]
        return min(v), max(v), sum(v) / len(v)

    def de(x):
        return ("%.1f" % x).replace(".", ",")
    d, r = rng("dry_min"), rng("road_min")
    dl, rl = rng("dry_len"), rng("road_len")
    stubs = sorted(((polyline_length([tuple(q) for q in rd["points"]]), rd["id"]) for rd in P.roads if rd["id"].startswith("road_stub")), reverse=True)
    over = [t for t in stubs if t[0] > 200]
    mp["stats"].update(
        dry_min_min=de(d[0]), dry_min_max=de(d[1]), dry_min_avg=de(d[2]), road_min_min=de(r[0]), road_min_max=de(r[1]), road_min_avg=de(r[2]),
        dry_len_min=round(dl[0]), dry_len_max=round(dl[1]), road_len_min=round(rl[0]), road_len_max=round(rl[1]),
        spur_max=round(stubs[0][0]), spur_max_id=stubs[0][1].replace("road_stub_", ""), spur_over200="; ".join("%s %d" % (i.replace("road_stub_", ""), round(l)) for l, i in over) or "keiner",
        spur_count=len(stubs))
    mp["pair_routes"] = [dict(start=p["start"], exit=p["exit"], line=p["line"], road_len=p.get("road_len"), dry_len=p.get("dry_len"),
                              road=thin(p["road"]), dry=thin(p["dry"])) for p in res["pairs"]]


def thin(pts, tol=25.0):
    """Douglas-Peucker thinning of a route polyline (rounded studs)."""
    if not pts:
        return None
    pts = [tuple(p) for p in pts]

    def rec(lo, hi, keep):
        far, at = 0.0, None
        for i in range(lo + 1, hi):
            dd = seg_dist(pts[i], pts[lo], pts[hi])
            if dd > far:
                far, at = dd, i
        if at is not None and far > tol:
            keep.add(at)
            rec(lo, at, keep)
            rec(at, hi, keep)
    keep = {0, len(pts) - 1}
    import sys as _s
    _s.setrecursionlimit(10000)
    rec(0, len(pts) - 1, keep)
    return [[round(pts[i][0]), round(pts[i][1])] for i in sorted(keep)]


def reproduce_base(processes=None):
    """Sanity test of the route measurement: the base map alone must give the numbers of routes-before-after.txt (01->E7 2514/1857, 01->E8 10707/2753)."""
    P = Plan(ov={})
    P.load_terrain()
    G = RoadGraph(P)
    s = P.starts["start_01"]
    goals = [P.exits["E7"], P.exits["E8"]]
    dry = dry_routes(P, [((s["x"], s["z"]), [(g["x"], g["z"]) for g in goals])], 1)[0]
    out = []
    for g, d, (er, ed) in zip(goals, dry, ((2514, 1857), (10707, 2753))):
        r = G.route((s["x"], s["z"]), (g["x"], g["z"]))
        out.append(dict(road=round(polyline_length(r)), road_expected=er, dry=round(polyline_length(d)), dry_expected=ed))
    return out


def main(argv):
    if "--snapshot" in argv:
        snapshot(argv[argv.index("--snapshot") + 1])
        print("base snapshot written")
        return 0
    quick = "--check" in argv
    P = Plan()
    P.load_terrain()
    res = evaluate(P)
    rep = reproduce_base()
    ok = all(abs(r["road"] - r["road_expected"]) <= 0.03 * r["road_expected"] and abs(r["dry"] - r["dry_expected"]) <= 0.03 * r["dry_expected"] for r in rep)
    check("route measurement reproduces routes-before-after.txt on the base map (within 3 %; the generator counts road length as spacing x points)", ok, rep)
    mp = merged(P, res)
    mp["stats"] = dict(starts=len(P.starts), exits=len(P.exits), pairs=len(res["pairs"]), min_road=res["minroad"], min_dry=res["mindry"], missions=len(P.missions),
                       counted=sum(is_counted(m) for m in P.missions), extra=sum(not is_counted(m) for m in P.missions), new_sites=len(mp["new_sites"]), zones=len(P.zones),
                       chains=len(P.chains), new_exits=sum(1 for e in P.exits.values() if e.get("planned")), new_starts=sum(1 for s in P.starts.values() if s.get("planned")),
                       reproduction=json.dumps(rep))
    stats_extra(P, res, mp)
    mp["checks"] = dict(failed=list(FAILS))
    if not quick:
        with open(os.path.join(OUT, "masterplan.json"), "w", encoding="utf-8", newline="\n") as fh:
            json.dump(mp, fh, indent=1, ensure_ascii=False)
        update_readme(mp)
        render_all(P, res)
    print("starts %d, exits %d, pairs %d, min missions per route: road %d / dry %d, missions %d, zones %d" % (
        len(P.starts), len(P.exits), len(res["pairs"]), res["minroad"], res["mindry"], len(P.missions), len(P.zones)))
    print("RESULT:", "FAILED " + str(FAILS) if FAILS else "all checks passed")
    return 1 if FAILS else 0


if __name__ == "__main__":
    if __package__ is None and sys.platform == "win32":
        import multiprocessing
        multiprocessing.freeze_support()
    sys.exit(main(sys.argv[1:]))
