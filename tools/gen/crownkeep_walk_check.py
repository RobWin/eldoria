"""Walkability check of the enterable Crownkeep keep and corner tower (geometry only, not a Roblox physics test).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crownkeep_walk_check.py

Reads the saved .blend files (stud units), places door leaves at the hinges of spec.interior and chains wall-straight to
both tower stubs. A capsule (2.0 wide, 5.5 tall) is moved along fixed routes in 0.1-stud steps, up and down:
  - it stands on the highest surface below its foot disc, may step up at most 1.0 and may not drop more than 1.0;
  - nothing may come closer than 1.0 to its axis between foot + 1.0 (step height) and the top, headroom at least 5.5.
Runs: collision proxies with all doors open; the VISUAL meshes with all doors open (proxies leave out curb, coping, merlons,
trim); and the same doors closed, which must block. A flood fill on the proxies (0.5-stud grid, 8 directions) then proves
that every storey and the front of every loot spot can be reached from outside, and that no slot overlaps a wall or stair.
Writes assets/reports/crownkeep-walk-check.json and exits with an error if any check fails.
"""
import json
import math
import sys
from collections import deque
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

REPO = Path(__file__).resolve().parents[2]
P = "env-greenvale-crownkeep-"
R, H, STEP_UP, EPS = 1.0, 5.5, 1.0, 1e-3
DS = 0.1
TOL = 0.02                                   # allowed penetration of the capsule radius (studs)


def load(asset, prefix, m=Matrix()):
    """Triangles of all objects whose name contains prefix: list of (name, [Vector], [tri])."""
    with bpy.data.libraries.load(str(REPO / "assets/source" / f"{P}{asset}.blend"), link=False) as (src, dst):
        dst.objects = [n for n in src.objects if prefix in n]
    out = []
    for o in dst.objects:
        o.data.calc_loop_triangles()
        mw = m @ Matrix.Translation(o.location)
        out.append((f"{asset}: {o.name}", [mw @ v.co for v in o.data.vertices], [tuple(t.vertices) for t in o.data.loop_triangles]))
    return out


def ground(size=400.0):
    c = [Vector((x, y, 0.0)) for x, y in ((-size, -size), (size, -size), (size, size), (-size, size))]
    return [("ground", c, [(0, 1, 2), (0, 2, 3)])]


class World:
    def __init__(self, parts):
        self.names, verts, tris, self.owner = [], [], [], []
        for name, v, t in parts:
            b = len(verts)
            verts += v
            tris += [tuple(i + b for i in f) for f in t]
            self.owner += [len(self.names)] * len(t)
            self.names.append(name)
        self.bvh = BVHTree.FromPolygons(verts, tris, epsilon=0.0)
        self.foot = [(0.0, 0.0)] + [(0.6 * math.cos(math.radians(a)), 0.6 * math.sin(math.radians(a))) for a in range(0, 360, 45)]

    def support(self, x, y, z, reach=STEP_UP):
        """Highest upward-facing surface below the foot disc, not higher than z + reach."""
        best, who = None, None
        for dx, dy in self.foot:
            org, left = Vector((x + dx, y + dy, z + reach + EPS)), 60.0
            while True:                      # skip undersides (a ray that starts inside a solid)
                hit, n, i, d = self.bvh.ray_cast(org, Vector((0, 0, -1)), left)
                if hit is None or n.z > 0.5:
                    break
                org, left = hit - Vector((0, 0, 1e-3)), left - d - 1e-3
            if hit is not None and (best is None or hit.z > best):
                best, who = hit.z, self.names[self.owner[i]]
        return best, who

    def clearance(self, x, y, foot):
        """(smallest distance to the capsule axis above step height, name)."""
        best, who = 9.0, None
        z, top = foot + STEP_UP + R, foot + H - R
        while True:
            _, _, i, d = self.bvh.find_nearest(Vector((x, y, z)), 4.0)
            if i is not None and d < best:
                best, who = d, self.names[self.owner[i]]
            if z >= top - 1e-6:
                return best, who
            z = min(top, z + 0.25)

    def headroom(self, x, y, foot):
        best, who = 99.0, None
        for dx, dy in self.foot:
            hit, _, i, d = self.bvh.ray_cast(Vector((x + dx, y + dy, foot + STEP_UP + EPS)), Vector((0, 0, 1)), 60.0)
            if hit is not None and hit.z - foot < best:
                best, who = hit.z - foot, self.names[self.owner[i]]
        return best, who


def walk(world, route, z0):
    """Move along the (label, x, y) route. Returns a report with the first failures and extreme values."""
    rep = {"ok": True, "failures": [], "maxStepUp": 0.0, "minClearRadius": 9.0, "minHeadroom": 99.0, "waypoints": []}
    z = z0
    x, y = route[0][1:3]
    fails = 0

    def fail(kind, value, who):
        nonlocal fails
        fails += 1
        if len(rep["failures"]) < 12:
            rep["failures"].append({"kind": kind, "at": [round(x, 2), round(y, 2), round(z, 2)], "value": round(value, 3), "by": who})
    for label, tx, ty in route:
        d = math.hypot(tx - x, ty - y)
        n = max(1, math.ceil(d / DS))
        sx, sy = x, y
        for k in range(1, n + 1):
            x, y = sx + (tx - sx) * k / n, sy + (ty - sy) * k / n
            nz, who = world.support(x, y, z)
            if nz is None or nz < z - STEP_UP - 0.01:
                fail("drop", (nz if nz is not None else -99) - z, who)
            if nz is not None:
                rep["maxStepUp"] = max(rep["maxStepUp"], nz - z)
                z = nz
            c, who = world.clearance(x, y, z)
            rep["minClearRadius"] = min(rep["minClearRadius"], c)
            if c < R - TOL:
                fail("blocked", c, who)
            h, who = world.headroom(x, y, z)
            if h < rep["minHeadroom"]:
                rep["minHeadroom"], rep["minHeadroomAt"] = h, [round(x, 1), round(y, 1), round(z, 1)]
            if h < H:
                fail("headroom", h, who)
        rep["waypoints"].append([label, round(x, 2), round(y, 2), round(z, 2)])
    rep["failureCount"], rep["ok"] = fails, fails == 0
    for k in ("maxStepUp", "minClearRadius", "minHeadroom"):
        rep[k] = round(rep[k], 3)
    return rep, z


def flood(world, start, z0, cell=0.5, limit=((-20, 100), (-20, 100))):
    """Every (cell, height) the capsule can reach. Also steps down at most 1.0, so no jumping and no falling."""
    seen, todo = {}, deque()
    key = (round(start[0] / cell), round(start[1] / cell))
    seen[(*key, round(z0 * 2))] = z0
    todo.append((*key, z0))
    while todo:
        i, j, z = todo.popleft()
        for di in (-1, 0, 1):
            for dj in (-1, 0, 1):
                if not (di or dj):
                    continue
                a, b = i + di, j + dj
                x, y = a * cell, b * cell
                if not (limit[0][0] <= x <= limit[0][1] and limit[1][0] <= y <= limit[1][1]):
                    continue
                nz, _ = world.support(x, y, z)
                if nz is None or nz < z - STEP_UP - 0.01 or (a, b, round(nz * 2)) in seen:
                    continue
                if world.clearance(x, y, nz)[0] < R - TOL or world.headroom(x, y, nz)[0] < H:
                    continue
                # no diagonal squeeze: the half-way point must be free as well
                if world.clearance(x - di * cell / 2, y - dj * cell / 2, max(z, nz))[0] < R - TOL:
                    continue
                seen[(a, b, round(nz * 2))] = nz
                todo.append((a, b, nz))
    return seen


def spec_of(asset):
    return json.loads((REPO / "assets/specs" / f"{P}{asset}.json").read_text(encoding="utf-8"))


def leaves(spec, state, prefix):
    out = []
    for st in spec["interior"]["storeys"]:
        for d in st["doors"]:
            m = Matrix.Translation(d["hinge"]) @ Matrix.Rotation(math.radians(d[state]), 4, "Z")
            out += [(f"{d['name']} {n}", v, t) for n, v, t in load(d["asset"][len(P):], prefix, m)]
    return out


def arc(name, r, t0, t1, n):
    return [(name, 16 + r * math.cos(math.radians(t0 + (t1 - t0) * k / n)), 16 + r * math.sin(math.radians(t0 + (t1 - t0) * k / n))) for k in range(n + 1)]


KEEP_ROUTE = [("outside", 19.6, -12.0), ("keep door", 19.6, 4.0), ("store", 19.6, 11.0), ("foot of flight 1", 12.5, 11.2), ("great hall", 12.5, 36.0), ("hall north side", 24.0, 34.0), ("hall north-east", 30.0, 37.0),
              ("foot of flight 2", 35.5, 37.0), ("lord's chamber", 35.5, 11.5), ("chamber south side", 18.0, 11.2), ("foot of flight 3", 17.5, 12.0), ("stair-head", 17.3, 35.0),
              ("stair-head room", 23.5, 35.3),
              ("roof door", 23.5, 40.2), ("roof north", 32.8, 40.2), ("chimney", 32.8, 32.0), ("roof east", 38.5, 24.0), ("roof south", 24.0, 10.0), ("stair-head corner", 18.0, 15.8), ("roof west", 9.5, 15.8), ("roof west end", 9.5, 32.0)]


def tower_routes():
    c = math.cos(math.radians(45))
    up = [("outside", 16 + 28 * c, 16 + 28 * c), ("courtyard door", 16 + 13 * c, 16 + 13 * c), ("supplies", 17.0, 17.0), ("foot of flight 1", *arc("", 8.5, 146, 146, 1)[0][1:])] + arc("flight 1", 8.5, 150, 290, 28) + \
         [("guard room", *arc("", 8.5, 303, 303, 1)[0][1:])] + arc("flight 2", 8.5, 306, 440, 27) + [("watch post", 16.0, 21.8), ("middle", 14.5, 17.5)]

    def out(t, s=0.35, r0=8.5):
        a, b = math.cos(math.radians(t)), math.sin(math.radians(t))
        return [(16 + r * a - s * b * k, 16 + r * b + s * a * k) for r, k in ((r0, 1), (12.8, 1))]
    ex = [("facing the door +X", *out(-40, -0.55, 3.0)[0]), ("door +X inside", *out(-40, -0.5)[0]), ("door +X", *out(-40)[1]), ("stub +X", 28.6, 8.4), ("wall-straight +X", 34.0, 8.4), ("wall end +X", 78.0, 8.4)]
    # the +Y side mirrors the +X side about the tower diagonal
    ey = [(n.replace("+X", "+Y"), y, x) for n, x, y in ex]
    return up, ex, ey


def main():
    result = {"capsule": {"width": 2 * R, "height": H, "stepUp": STEP_UP, "sample": DS}, "routes": {}, "reach": {}, "slots": {}}
    ok = True

    def run(name, world, route, z0, expect=True):
        nonlocal ok
        rep, z = walk(world, route, z0)
        rep["expected"] = "free" if expect else "blocked"
        good = rep["ok"] == expect
        ok &= good
        result["routes"][name] = rep
        print(f"{'PASS' if good else 'FAIL'} {name}: free={rep['ok']} step<={rep['maxStepUp']} radius>={rep['minClearRadius']} headroom>={rep['minHeadroom']} at {rep.get('minHeadroomAt')} end z={z:.2f}")
        if not good:
            for f in rep["failures"][:8]:
                print("    ", f)
        return z

    keep, tower = spec_of("keep-hollow"), spec_of("corner-tower-hollow")
    m_x = Matrix.Translation((32, 0, 0))
    m_y = Matrix.Translation((8, 56, 0)) @ Matrix.Rotation(math.radians(-90), 4, "Z") @ Matrix.Translation((-24, -8, 0))
    worlds = {}
    for kind, prefix in (("proxies", "COL "), ("visual", "| MOD ")):
        g = ground()
        kb = load("keep-hollow", prefix)
        tb = load("corner-tower-hollow", prefix) + load("wall-straight", prefix, m_x) + load("wall-straight", prefix, m_y)
        worlds[kind] = {"keep": World(g + kb + leaves(keep, "yawOpen", prefix)), "tower": World(g + tb + leaves(tower, "yawOpen", prefix)),
                        "keep closed": World(g + kb + leaves(keep, "yawClosed", prefix)), "tower closed": World(g + tb + leaves(tower, "yawClosed", prefix))}
    up, ex, ey = tower_routes()
    for kind, w in worlds.items():
        z = run(f"keep up ({kind})", w["keep"], KEEP_ROUTE, 0.0)
        run(f"keep down ({kind})", w["keep"], KEEP_ROUTE[::-1], z)
        z = run(f"tower up ({kind})", w["tower"], up, 0.0)
        run(f"tower to wall +X ({kind})", w["tower"], up[-1:] + ex, z)
        run(f"tower to wall +Y ({kind})", w["tower"], up[-1:] + ey, z)
        run(f"tower from wall +X, down and out ({kind})", w["tower"], ex[::-1] + up[::-1], 25.0)
        run(f"tower from wall +Y ({kind})", w["tower"], ey[::-1] + up[-1:], 25.0)
        run(f"keep door closed ({kind})", w["keep closed"], KEEP_ROUTE[:3], 0.0, False)
        run(f"stair-head door closed ({kind})", w["keep closed"], KEEP_ROUTE[12:14], 42.0, False)
        run(f"courtyard door closed ({kind})", w["tower closed"], up[:3], 0.0, False)
        run(f"wall doors closed +X ({kind})", w["tower closed"], up[-1:] + ex[:4], 25.0, False)
        run(f"wall doors closed +Y ({kind})", w["tower closed"], up[-1:] + ey[:4], 25.0, False)

    for kind in ("proxies", "visual"):
        for name, spec, start, lim in (("keep", keep, (19.5, -4.0), ((-6, 54), (-6, 50))), ("tower", tower, (36.0, 36.0), ((-4, 84), (-4, 84)))):
            seen = flood(worlds[kind][name], start, 0.0, limit=lim)
            if name == "tower":
                far = {"+X": any(x / 2 > 78 and abs(z - 25) < 0.5 for (x, y, _), z in seen.items()), "+Y": any(y / 2 > 78 and abs(z - 25) < 0.5 for (x, y, _), z in seen.items())}
                ok &= all(far.values())
                result["reach"][f"wall ends ({kind})"] = far
                print(f"{'PASS' if all(far.values()) else 'FAIL'} reach far ends of the chained walls ({kind}): {far}")
            pts = {}
            for (i, j, _), z in seen.items():
                pts.setdefault(round(z, 1), set()).add((i / 2, j / 2))
            for st in spec["interior"]["storeys"]:
                near = [(x, y) for z, s in pts.items() if abs(z - st["floorZ"]) < 0.3 for x, y in s]
                fr = st["floorRect"]
                inside = [p for p in near if 0 < p[0] < 48 and 0 < p[1] < 48 and (name == "keep" and fr["x0"] <= p[0] <= fr["x1"] and fr["y0"] <= p[1] <= fr["y1"] or name == "tower" and math.hypot(p[0] - 16, p[1] - 16) < 11)]
                rec = {"standableArea": len(inside) * 0.25, "loot": {}}
                for s in st["lootSpots"]:
                    a = math.radians(s["yaw"])           # front of a piece at yaw 0 is -Y
                    d = s["size"][1] / 2 + 1.6
                    fx, fy = s["x"] + math.sin(a) * d, s["y"] - math.cos(a) * d
                    hit = min((math.hypot(fx - x, fy - y) for x, y in inside), default=99)
                    rec["loot"][f"{s['kind']} {s['x']},{s['y']}"] = round(hit, 2)
                    ok &= hit <= 0.75
                ok &= bool(inside)
                result["reach"][f"{name} {st['name']} ({kind})"] = rec
                print(f"{'PASS' if inside and all(v <= 0.75 for v in rec['loot'].values()) else 'FAIL'} reach {name} {st['name']} ({kind}): area {rec['standableArea']} loot front distance {rec['loot']}")

    # slots against walls, stairs, rails, doors and each other (proxies; a slot may touch the wall behind it)
    def samples(s, z):
        a = math.radians(s["yaw"])
        hx, hy = s["size"][0] / 2 - 0.05, s["size"][1] / 2 - 0.05
        nx, ny, nz = max(2, math.ceil(hx * 2 / 0.7)), max(2, math.ceil(hy * 2 / 0.7)), max(2, math.ceil(s["size"][2] / 0.7))
        for i in range(nx + 1):
            for j in range(ny + 1):
                for k in range(nz + 1):
                    u, v = -hx + 2 * hx * i / nx, -hy + 2 * hy * j / ny
                    yield Vector((s["x"] + u * math.cos(a) - v * math.sin(a), s["y"] + u * math.sin(a) + v * math.cos(a), z + 0.1 + (s["size"][2] - 0.15) * k / nz))

    def inside_part(pts, planes):
        return any(all((p - c).dot(n) < -0.02 for c, n in planes) for p in pts)
    for name, spec, asset in (("keep", keep, "keep-hollow"), ("tower", tower, "corner-tower-hollow")):
        hulls = []
        for nm, v, t in load(asset, "COL ") + leaves(spec, "yawOpen", "COL ") + leaves(spec, "yawClosed", "COL "):
            ctr = sum(v, Vector()) / len(v)
            pl = []
            for f in t:
                n = (v[f[1]] - v[f[0]]).cross(v[f[2]] - v[f[0]])
                if n.length > 1e-9:
                    n.normalize()
                    pl.append((v[f[0]], n if (v[f[0]] - ctr).dot(n) > 0 else -n))
            hulls.append((nm, pl))
        for st in spec["interior"]["storeys"]:
            slots = st["propSlots"] + st["lootSpots"]
            for q, s in enumerate(slots):
                pts = list(samples(s, st["floorZ"]))
                hit = [nm for nm, pl in hulls if inside_part(pts, pl)]
                for o in slots[:q]:
                    a = math.radians(o["yaw"])
                    if any(abs((p.x - o["x"]) * math.cos(a) + (p.y - o["y"]) * math.sin(a)) < o["size"][0] / 2 and abs(-(p.x - o["x"]) * math.sin(a) + (p.y - o["y"]) * math.cos(a)) < o["size"][1] / 2 for p in pts):
                        hit.append(f"slot {o['kind']}")
                if hit:
                    ok = False
                    result["slots"][f"{name} {st['name']} {s['kind']} {s['x']},{s['y']}"] = hit
                    print(f"FAIL slot {name} {st['name']} {s['kind']} {s['x']},{s['y']} overlaps {hit[:4]}")
    if not result["slots"]:
        print("PASS slots: no prop slot or loot spot overlaps a proxy, a door leaf (open or closed) or another slot")
    result["ok"] = ok
    out = REPO / "assets/reports/crownkeep-walk-check.json"
    out.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print("WALK CHECK", "OK" if ok else "FAILED", "->", out.relative_to(REPO).as_posix())
    if not ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
