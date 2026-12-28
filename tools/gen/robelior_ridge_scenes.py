"""Chain with a pass from the mountain chain modules ENV-684..691: assembly, barrier and pass tests, renders.
Used by robelior_rock_preview.py ("ridge" = tests + renders, "ridge-test" = tests only) and by the walk_check self test.

Everything is measured on the collision proxies and the meshes in Blender; nothing here is a Roblox walk test.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import robelior_ridge_kit as RK
import robelior_rock_preview as PV
import robelior_rock_scenes as SC

PASS_MIN = 168.0
# (piece, walked from its other end, angle at the joint before it). Positive angles turn left. The narrowest planned pass (168) is in the middle.
# Together: a bend to the left and to the right, joint angles of +8 and -8, and a turn of 56 degrees at one point (two bends, compose(-56)).
CHAIN = [("ridge_straight_a", False, 0.0), ("ridge_bend", True, 0.0), ("ridge_straight_b", False, 8.0), ("ridge_pass_flank", False, 0.0),
         ("pass", False, 0.0),
         ("ridge_pass_flank", True, 0.0), ("ridge_straight_a", True, -8.0), ("ridge_bend", False, -8 / 3), ("ridge_bend", False, -8 / 3), ("ridge_straight_b", False, -8 / 3)]


def _turn(v, deg):
    return Matrix.Rotation(math.radians(deg), 2) @ Vector(v[:2])


def layout(chain=CHAIN, pass_width=PASS_MIN):
    """[(key, origin, yaw)], centre line samples [(point, heading, label)] and the pass (left foot, right foot, heading)."""
    pos, head, out, line, gap = Vector((0.0, 0.0)), 0.0, [], [], None
    for key, rev, joint in chain:
        head += joint
        if key == "pass":
            q = pos + _turn((pass_width, 0), head)
            gap, pos = (pos.copy(), q, head), q
            continue
        (ax, ay, ah), (bx, by, bh) = RK.sockets(key)
        if rev:
            (ax, ay, ah), (bx, by, bh) = (bx, by, bh + 180), (ax, ay, ah + 180)
        yaw = head - ah
        org = pos - _turn((ax, ay), yaw)
        out.append((key, org, yaw))
        end, h1 = org + _turn((bx, by), yaw), yaw + bh
        mid = org + _turn((0.0, RK.BEND_Y if "bend" in key else 0.0), yaw)
        turn = (h1 - head + 180) % 360 - 180
        pts = [pos, mid, end]
        for i in range(13):                          # every 4.4 studs or less, joints included
            if "flank" in key and i == (0 if rev else 12):
                continue                         # the toe itself (last 3 studs) belongs to the edge of the pass
            t = i / 12 * 2
            a, b = pts[int(min(t, 1.999))], pts[int(min(t, 1.999)) + 1]
            line.append((a.lerp(b, t - int(min(t, 1.999))), head + turn * i / 12, f"{key} {'joint' if i in (0, 12) else 'centre' if i == 6 else 'body'}"))
        pos, head = end, h1
    return out, line, gap


def put(k, prefix, items):
    return [(k.get(prefix + key), Vector((o.x, o.y, 0.0)), yaw) for key, o, yaw in items]


def _ground(size=900.0):
    return (SC._Fake([("ground", (-size, -size, -1), (size, size, 0))]), Vector(), 0.0)


def _prisms(placed):
    """vertical proxies as (plan planes, top, name); refuses anything a player could climb or slip under"""
    out, worst = [], 0.0
    for (planes, lo, hi), nm in zip(SC._volumes(False, placed), [f"{m.id} {n}" for m, _l, _r in placed for n, _p, _k in m.proxies]):
        side = [(n, c) for n, c in planes if abs(n.z) < 0.9]
        worst = max(worst, max(abs(n.z) for n, _c in side))
        out.append((side, lo, hi, nm))
    return out, 90.0 - math.degrees(math.asin(min(1.0, worst)))


def flood(prisms, line, y_lo, y_hi, x_lo, x_hi, plug=None, step=1.0):
    """Fill the ground from the +Y side with a point sized walker in 8 directions. Returns True when the -Y side is reached."""
    nx, ny = int((x_hi - x_lo) / step) + 1, int((y_hi - y_lo) / step) + 1
    solid = bytearray(nx * ny)
    for side, lo, hi, _nm in prisms:
        for i in range(max(0, int((lo.x - x_lo) / step)), min(nx, int((hi.x - x_lo) / step) + 2)):
            for j in range(max(0, int((lo.y - y_lo) / step)), min(ny, int((hi.y - y_lo) / step) + 2)):
                x, y = x_lo + i * step, y_lo + j * step
                if all(n.x * (x - c.x) + n.y * (y - c.y) <= 0.0 for n, c in side):
                    solid[i * ny + j] = 1
    if plug:
        a, b, h = plug
        d = _turn((1, 0), h)
        for i in range(nx):
            for j in range(ny):
                p = Vector((x_lo + i * step, y_lo + j * step)) - a
                if -4 <= p.dot(d) <= (b - a).length + 4 and abs(p.dot(Vector((-d.y, d.x)))) < 1.5:
                    solid[i * ny + j] = 1
    todo = [(i, ny - 1) for i in range(nx) if not solid[i * ny + ny - 1]]
    for i, j in todo:
        solid[i * ny + j] = 2
    while todo:
        i, j = todo.pop()
        if j == 0:
            return True
        for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            a, b = i + di, j + dj
            if 0 <= a < nx and 0 <= b < ny and not solid[a * ny + b]:
                solid[a * ny + b] = 2
                todo.append((a, b))
    return False


def _visual_bvh(placed):
    V, T = [], []
    for m, loc, rot in placed:
        rm = Matrix.Rotation(math.radians(rot), 3, "Z")
        for p in getattr(m, "parts", {}).values():
            b = len(V)
            V += [rm @ v + loc for v in p.V]
            T += [tuple(b + i for i in t) for t in p.T]
    return BVHTree.FromPolygons(V, T)


def profile_check(k, prefixes=("", "basalt_")):
    """Height of the visible outline at every joint plane, both ends of every module, against the mean mirrored profile."""
    ys = [2.0 * i for i in range(-11, 12)]
    rows = {}
    for pre in prefixes:
        for t in RK._T:
            m = k.get(pre + t[0])
            bv = _visual_bvh([(m, Vector(), 0.0)])
            ends = RK.sockets(m.key)[:1] if "flank" in m.key else RK.sockets(m.key)
            for e, (x, y, h) in enumerate(ends):
                row = []
                for t_ in ys:
                    d = _turn((0.0, t_), h)
                    hit = bv.ray_cast(Vector((x + d.x, y + d.y, 200.0)), Vector((0, 0, -1)))[0]
                    row.append(hit.z if hit else 0.0)
                rows[f"{m.id} {'entry' if e == 0 else 'exit'}"] = row
    n = len(ys)
    mean = [sum((r[i] + r[n - 1 - i]) / 2 for r in rows.values()) / len(rows) for i in range(n)]

    def off(r):                  # height outside the mean profile when it may be shifted sideways by up to 4 studs (steep steps)
        near = [mean[max(0, i - 2):i + 3] for i in range(n)]
        return max(max(min(q) - v, v - max(q), 0.0) for v, q in zip(r, near))
    dev = {nm: round(off(r), 1) for nm, r in rows.items()}
    low = {nm: round(min(r), 1) for nm, r in rows.items()}
    res = {"offsets": ys, "mean_mirrored_profile": [round(v, 1) for v in mean], "max_deviation_studs_with_4_sideways": dev, "lowest": low}
    print("RIDGE joint profile", json.dumps(res))
    return res


def tests(k, outdir, prefix="", quick=False):
    """All checks for one stone version. quick = only the cases for the self test (barrier from both sides, pass, removed barrier)."""
    items, line, gap = layout()
    placed = put(k, prefix, items)
    world, ground = placed + [_ground()], [_ground()]
    prisms, steep = _prisms(placed)
    fails, res = [], {"stone": prefix or "grey", "modules": [[m.id, round(l.x, 2), round(l.y, 2), round(r, 2)] for m, l, r in placed]}

    def need(ok, msg):
        print("RIDGE", "ok  " if ok else "FAIL", prefix or "grey", msg)
        if not ok:
            fails.append(msg)
    tops = min(hi.z for _s, _l, hi, _n in prisms)
    low = max(lo.z for _s, lo, _h, _n in prisms)
    need(steep > 89.9 and tops >= RK.WALL_MIN and low <= 0.0, f"proxies: steepest climb angle {steep:.2f} deg, lowest top {tops:.1f}, highest underside {low:.1f} studs")
    # pass width: distance of the two feet along the pass axis, over all proxies of each side
    a, b, h = gap
    d = _turn((1, 0), h)
    cut = next(i for i, (key, _o, _y) in enumerate(items) if key == "ridge_pass_flank") + 1

    def reach(mods, pick):
        rm = [(Matrix.Rotation(math.radians(r), 3, "Z"), l, m) for m, l, r in mods]
        prox = pick(((R @ q + l).to_2d() - a).dot(d) for R, l, m in rm for _n, pts, _k in m.proxies for q in pts)
        vis = pick(((R @ v + l).to_2d() - a).dot(d) for R, l, m in rm for p in m.parts.values() for v in p.V)
        return prox, vis
    (pl, vl), (pr, vr) = reach(placed[:cut], max), reach(placed[cut:], min)
    res["pass"] = {"foot_to_foot_proxy_studs": round(pr - pl, 2), "foot_to_foot_visual_studs": round(vr - vl, 2)}
    need(pr - pl >= PASS_MIN and vr - vl >= PASS_MIN - 0.01, f"pass clear width: proxies {pr - pl:.2f}, visible rock {vr - vl:.2f} studs (needed {PASS_MIN:.0f})")
    # lanes through the pass from foot to foot
    nrm, mid = Vector((-d.y, d.x)), (a + b) / 2
    lanes = [0.0] if quick else [-78, -65, -52, -39, -26, -13, 0, 13, 26, 39, 52, 65, 78]
    ok = []
    for o in lanes:
        p = mid + d * o
        r = SC.walk_check(f"ridge pass lane {o:+.0f}", [tuple(p + nrm * 70), tuple(p - nrm * 70)], outdir, placed=world)
        ok.append(r["ok"])
    res["pass"]["lanes_ok"] = f"{sum(ok)} of {len(ok)}"
    need(all(ok), f"walk_check through the pass: {sum(ok)} of {len(ok)} lanes pass (12 studs wide each, together from foot to foot)")
    # over the ridge
    picks = [q for q in line if not quick or q[2].endswith(("joint", "centre"))]
    picks = picks[::3] if quick else picks
    bad, only, n, hits = [], [], 0, {}
    for i, (p, hd, lab) in enumerate(picks):
        v = _turn((0, 1), hd)
        for sg in ((1,) if quick else (1, -1)):
            rt = [tuple(p + v * 45 * sg), tuple(p - v * 45 * sg)]
            r = SC.walk_check(f"ridge crossing {lab} {i} (must fail)", rt, outdir, width=0.0, side=0.0, placed=world)          # the centre line alone
            n += 1
            if r["ok"] or not r["body_column_hits"]:
                bad.append((lab, i))
            elif r["gaps"] or r["hazard_hits"] or r["side_points_without_floor_or_off_height"] or r["max_height_change_per_stud"] > 0.01:
                only.append((lab, i))
            hits[lab.rsplit(" ", 1)[1]] = min(hits.get(lab.rsplit(" ", 1)[1], 999), r["body_column_hits"])
    need(not bad, f"crossings over the ridge: {n - len(bad)} of {n} rejected by the body column; fewest hits per place {hits} {bad[:4]}")
    need(not only, f"no other reason than the barrier in {n - len(only)} of {n} {only[:4]}")
    p, hd, _l = line[6]
    v = _turn((0, 1), hd)
    r = SC.walk_check("ridge crossing with the barrier removed (must pass)", [tuple(p + v * 45), tuple(p - v * 45)], outdir, placed=ground)
    need(r["ok"], "the same crossing on the bare ground passes")
    r = SC.walk_check("ridge crossing 12 wide (must fail)", [tuple(p + v * 45), tuple(p - v * 45)], outdir, placed=world)
    need(not r["ok"] and r["body_column_hits"] > 0, f"12 stud wide crossing rejected, {r['body_column_hits']} body column hits")
    res["crossings"] = {"count": n, "rejected": n - len(bad)}
    if not quick:
        xs, ys = [p.x for p, _h, _l in line], [p.y for p, _h, _l in line]
        box = (min(ys) - 60, max(ys) + 60, line[6][0].x, line[-7][0].x)
        closed, opened = flood(prisms, line, *box, plug=gap), flood(prisms, line, *box)
        hole = [q for q in prisms if not q[3].startswith(placed[2][0].id)]
        need(not closed, "flood fill, pass plugged: the other side is not reached (1 stud grid)")
        need(opened, "flood fill, pass open: the other side is reached")
        need(flood(hole, line, *box, plug=gap), "flood fill control, one module removed: the hole is found")
        bv, dark, cnt = _visual_bvh(placed), [], 0
        for p, hd, lab in line[1:-1]:
            v = _turn((0, 1), hd)
            for z in (0.5, 3.0, 6.0, 10.0, 14.0):
                cnt += 1
                o = Vector((*(p + v * 60), z))
                if bv.ray_cast(o, Vector((-v.x, -v.y, 0.0)), 120.0)[0] is None:
                    dark.append((lab, round(p.x), round(p.y), z))
        need(not dark, f"no light through the rock: {cnt - len(dark)} of {cnt} horizontal rays stopped {dark[:4]}")
    for t in range(4, 57):
        for s in (1, -1):
            nb, j = RK.compose(s * t)
            assert abs(j) <= RK.JOINT_TOL_DEG + 1e-9 and nb <= 2 and abs(s * nb * RK.BEND_DEG + (nb + 1) * j - s * t) < 1e-9, (t, nb, j)
    res["failed"] = fails
    return res


def selftest(outdir):
    """Cheap part for walk_selftest: exit code 3 when a crossing is accepted or the pass is closed."""
    PV.new_scene(64, 64, 1, sky="day")
    r = tests(SC.Kit(None), outdir, "", quick=True)
    if r["failed"]:
        print("SELFTEST BROKEN: ridge", r["failed"])
        raise SystemExit(3)
    print("SELFTEST OK: ridge crossings rejected by the barrier", r["crossings"], "pass", r["pass"])


def ridge(outdir, render=True):
    """Chain with one pass: tests for both stones, then the renders."""
    outdir = Path(outdir)
    outdir.mkdir(parents=True, exist_ok=True)
    k = SC.Kit(None)
    PV.new_scene(64, 64, 1, sky="day")
    res = {"joint_profile": profile_check(k), "chains": [tests(k, outdir, pre) for pre in ("", "basalt_")]}
    (outdir / "ridge-tests.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
    if render:
        for pre, ground in (("", "#5E9A33"), ("basalt_", "#4A423C")):
            tag = pre.rstrip("_") or "stone"
            sc, co = PV.new_scene(1800, 900, 48, sky="dusk" if pre else "day")
            PV.ground(sc, 9000, ground)
            items, _line, (a, b, h) = layout()
            for m, loc, rot in put(k, pre, items):
                PV.place(sc, m, loc, rot)
            mid = (a + b) / 2
            for o in (-30, 0, 34):
                p = mid + _turn((o, 0), h)
                PV.figure(sc, (p.x, p.y, 0), 0)
            if not pre:                              # tall accent test: the existing massif ENV-622 raised on the crest of a straight piece
                m, loc, rot = put(k, pre, items)[2]
                PV.place(sc, k.get("rock_massif"), (loc.x, loc.y, 14.0), rot)
            for nm, dr, dist, lens, at in (("chain", (0.12, -1.0, 0.42), 610, 34, (mid.x + 15, mid.y, 0)), ("chain-top", (0.0, -0.02, 1.0), 640, 34, (mid.x, mid.y, 0)),
                                           ("pass", (0.10, -1.0, 0.16), 250, 28, (mid.x, mid.y, 18)), ("joints", (-0.35, -1.0, 0.30), 190, 34, (items[1][1].x + 10, items[1][1].y, 20))):
                SC._hero(sc, co, at, dr, dist, outdir / f"{nm}-{tag}.png", lens)
                print("RENDER", nm, tag)
    bad = [f for c in res["chains"] for f in c["failed"]]
    if bad:
        print("RIDGE FAILED:", bad)
        raise SystemExit(2)
