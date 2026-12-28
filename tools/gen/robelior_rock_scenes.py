"""Assembled sample corners (mountain, volcano) for the RobelioR rock kit; used by robelior_rock_preview.py.

Every solid object is a kit module (ENV-6xx). The only non-kit geometry is the ground plane, the sky and the
R15-sized stand-in figure, all render-only. Each scene also checks its walking route against the modules'
collision proxies (not the visual meshes): it prints the numbers and writes <outdir>/<corner>-walk.json.
"""
from __future__ import annotations

import json
import math
import random
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import robelior_rock as RR
import robelior_rock_preview as PV

S = RR.S
PLACED = []          # (module, loc studs, rot deg): collision source for the walk check


def _mod(key, **kw):
    m = RR.build_module(next(e for e in RR.MODULES if e[1] == key), **kw)
    if kw:
        m.variant = "+".join(f"{k}={'basalt' if v is RR.BASALT else v}" for k, v in sorted(kw.items()))
    return m


class Kit:
    def __init__(self, sc):
        self.sc, self.cache = sc, {}

    def get(self, key, **kw):
        k = (key, tuple(sorted((a, id(b)) for a, b in kw.items())))
        if k not in self.cache:
            self.cache[k] = _mod(key, **kw)
        return self.cache[k]

    def put(self, key, x, y, z=0.0, rot=0.0, **kw):
        m = self.get(key, **kw)
        PV.place(self.sc, m, (x, y, z), rot)
        PLACED.append((m, Vector((x, y, z)), rot))
        return m

    def stairs(self, x, y_start, z, **kw):
        """Stairs whose ramp proxy starts at y_start (low end, z) and climbs toward +y."""
        m = self.get("rock_stairs", **kw)
        ramp = next(p for n, p, _k in m.proxies if n == "ramp")
        yc = y_start - min(p.y for p in ramp)
        self.put("rock_stairs", x, yc, z, **kw)
        return yc


def _proxy_world(m, loc, rot, pts):
    rm = Matrix.Rotation(math.radians(rot), 3, "Z")
    bm = bmesh.new()
    vs = [bm.verts.new(rm @ p + loc) for p in pts]
    bmesh.ops.convex_hull(bm, input=vs)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    return bm


def _collision_bvh(placed=None):
    """BVH of the FLOOR proxies only: every proxy whose name starts with 'lava-' is a hazard volume, not a floor."""
    verts, polys = [], []
    for m, loc, rot in (PLACED if placed is None else placed):
        for n, pts, _k in m.proxies:
            if n.startswith("lava-"):
                continue
            bm = _proxy_world(m, loc, rot, pts)
            bmesh.ops.triangulate(bm, faces=bm.faces)
            base = len(verts)
            verts += [v.co.copy() for v in bm.verts]
            bm.verts.index_update()
            polys += [tuple(base + v.index for v in f.verts) for f in bm.faces]
            bm.free()
    return BVHTree.FromPolygons(verts, polys)


def _volumes(lava, placed=None):
    """convex proxy volumes as (plane list, bbox lo, bbox hi): the lava-* hazards or all solid proxies"""
    out = []
    for m, loc, rot in (PLACED if placed is None else placed):
        for n, pts, _k in m.proxies:
            if n.startswith("lava-") != lava:
                continue
            bm = _proxy_world(m, loc, rot, pts)
            bm.normal_update()
            planes = [(f.normal.copy(), f.verts[0].co.copy()) for f in bm.faces]
            co = [v.co for v in bm.verts]
            out.append((planes, Vector([min(c[i] for c in co) for i in range(3)]), Vector([max(c[i] for c in co) for i in range(3)])))
            bm.free()
    return out


def _in_hazard(haz, p):
    for planes, lo, hi in haz:
        if all(lo[i] - 0.05 <= p[i] <= hi[i] + 0.05 for i in range(3)) and all(n.dot(p - q) <= 0.05 for n, q in planes):
            return True
    return False


def _body_blocked(solid, p):
    """True if the body column 0.5 .. 5.5 studs above the floor point p is inside a solid proxy (0.02 studs tolerance)"""
    near = [pl for pl, lo, hi in solid if lo.x <= p.x <= hi.x and lo.y <= p.y <= hi.y and lo.z <= p.z + 5.5 and hi.z >= p.z + 0.5]
    for k in range(11):
        q = p + Vector((0.0, 0.0, 0.5 + 0.5 * k))
        if any(all(n.dot(q - c) < -0.02 for n, c in pl) for pl in near):
            return True
    return False


def walk_check(name, route, outdir, width=12.0, zstart=0.5, side=6.0, route_z=None, placed=None, z_tol=0.5):
    """Walk a route against the collision proxies only (not the visual meshes).

    Every 0.5 studs or less along the route the centre line and a dense lateral grid (every 0.5 studs from -`side` to +`side`,
    25 offsets for side 6) are dropped onto the floor proxies (lava-* proxies are hazards, never floors). The route FAILS when a sample has no floor, a side point is
    more than 1.5 studs off the centre height, a body-height column (0.5 .. 5.5 studs) touches a lava hazard or is inside any
    solid proxy (a ray that starts inside a hull does not see it), the height
    changes by more than 2 studs per stud, the slope over 3 studs exceeds 45 degrees or the measured clear width is below
    `width`. With `route_z` (one planned centre height per route point, None = height not compared on a segment touching it) every sample interpolates it with the same segment/t
    as its plan position and FAILS when the floor is missing or differs by more than `z_tol` (the documented visual/proxy
    deviation is 0.22), and the last sample must reach the planned end height. The height step is judged per 1 stud (every
    second sample), the slope over 3 studs (every sixth sample).
    LIMITS: 0.5 studs or thinner, and posts up to about 0.7 studs, can be missed by the grid (as can a feature that falls between two samples), the
    body column and the hazard test are point probes (not a swept body of finite radius), and the outer wedge on the outside of
    a corner (further than `side` from every sampled route point) is not sampled. Nothing is cast from above body height
    (0.5 .. 5.5), so a gallery ceiling is not mistaken for a floor. `placed` overrides PLACED. Results are printed and returned; the caller exits non-zero when any route fails."""
    bv = _collision_bvh(placed)
    haz, solid = _volumes(True, placed), _volumes(False, placed)

    def top(x, y, zfrom):
        h = bv.ray_cast(Vector((x, y, zfrom)), Vector((0, 0, -1)), 80.0)
        return None if h[0] is None else h[0].z

    # samples at an even spacing of at most 0.5 studs of arc length (per-segment rounding gave up to 1.5 studs)
    total = sum(math.dist(a, b) for a, b in zip(route, route[1:]))
    ns = math.ceil(2.0 * total - 1e-6)
    offs = [0.5 * j for j in range(-int(round(side / 0.5)), int(round(side / 0.5)) + 1)]
    pts, k, s0 = [], 0, 0.0
    for i in range(ns + 1):
        s = total * i / ns
        while k < len(route) - 2 and s > s0 + math.dist(route[k], route[k + 1]):
            s0 += math.dist(route[k], route[k + 1])
            k += 1
        (ax, ay), (bx, by) = route[k], route[k + 1]
        L = math.dist((ax, ay), (bx, by))
        t = (s - s0) / L
        ez = None if route_z is None or route_z[k] is None or route_z[k + 1] is None else route_z[k] + (route_z[k + 1] - route_z[k]) * t
        pts.append((ax + (bx - ax) * t, ay + (by - ay) * t, (bx - ax) / L, (by - ay) / L, ez))
    zs, widths, gaps, maxstep, hazard_hits, side_fail, hz_at = [], [], 0, 0.0, 0, 0, None
    body_hits, body_at = 0, None
    zprev = None
    z_bad, z_dev, z_at = 0, 0.0, []
    for x, y, dx, dy, ez in pts:
        zc = top(x, y, (zprev if zprev is not None else zstart) + 3.0)
        zprev = zc if zc is not None else zprev
        if ez is not None and (zc is None or abs(zc - ez) > z_tol):
            z_bad += 1
            z_at.append((round(x, 1), round(y, 1), None if zc is None else round(zc, 2), round(ez, 2)))
        if ez is not None and zc is not None:
            z_dev = max(z_dev, abs(zc - ez))
        if zc is None:
            gaps += 1
            zs.append(None)
            widths.append(0.0)
            continue
        zs.append(zc)
        nx, ny = -dy, dx
        for off in offs:
            px, py = x + nx * off, y + ny * off
            zf = top(px, py, zc + 3.0)
            if zf is None or abs(zf - zc) > 1.5:
                side_fail += 1
                continue
            if _body_blocked(solid, Vector((px, py, zf))):
                body_hits += 1
                body_at = body_at or (round(px, 1), round(py, 1), round(zf, 1))
            if any(_in_hazard(haz, Vector((px, py, zf + dz))) for dz in (0.3, 1.5, 3.0, 5.0)):
                hazard_hits += 1
                hz_at = hz_at or (round(px, 1), round(py, 1), round(zf, 1))
        lo = hi = 0.0
        for sgn in (1, -1):
            t = 0.0
            while t < 12.0:
                zz = top(x + nx * (t + 0.25) * sgn, y + ny * (t + 0.25) * sgn, zc + 3.0)
                if zz is None or abs(zz - zc) > 1.5:
                    break
                t += 0.25
            if sgn == 1:
                hi = t
            else:
                lo = t
        widths.append(lo + hi)
    good = [z for z in zs if z is not None]
    for a, b in zip(zs, zs[2:]):      # two samples = at most 1 stud
        if a is not None and b is not None:
            maxstep = max(maxstep, abs(b - a))
    slope = 0.0
    for i in range(len(zs)):
        j = i + 6
        if j < len(zs) and zs[i] is not None and zs[j] is not None:
            slope = max(slope, math.degrees(math.atan2(abs(zs[j] - zs[i]), 6.0 * total / ns)))
    end_ok = route_z is None or route_z[-1] is None or (zs[-1] is not None and abs(zs[-1] - route_z[-1]) <= z_tol)
    minw = min((w for w in widths if w > 0), default=0.0)
    res = {"route": name, "waypoints": [[round(a, 1), round(b, 1)] for a, b in route[::max(1, len(route) // 40)]], "samples": len(pts), "gaps": gaps,
           "z_start": round(good[0], 2) if good else None, "z_end": round(good[-1], 2) if good else None,
           "max_height_change_per_stud": round(maxstep, 2), "max_slope_deg_over_3_studs": round(slope, 1),
           "min_clear_width_studs": round(minw, 1), "side_points_tested_studs": offs, "sample_spacing_studs_max": 0.5,
           "side_points_without_floor_or_off_height": side_fail, "hazard_hits": hazard_hits, "first_hazard_hit_at": hz_at,
           "body_column_hits": body_hits, "first_body_hit_at": body_at,
           "height_mismatch_samples": z_bad, "first_height_mismatches_x_y_floor_planned": z_at[:6], "max_height_deviation": round(z_dev, 2) if route_z else None, "planned_z_end": round(route_z[-1], 2) if route_z and route_z[-1] is not None else None, "end_height_reached": bool(end_ok),
           "claim": "walkable in render only (collision proxies by ray cast), not tested in Roblox"}
    res["ok"] = bool(gaps == 0 and side_fail == 0 and hazard_hits == 0 and body_hits == 0 and maxstep <= 2.0 and slope <= 45.0 and minw >= width - 0.01 and z_bad == 0 and end_ok)
    print("WALK", json.dumps(res))
    return res


def finish_walks(res, outdir, name):
    (Path(outdir) / f"{name}-walk.json").write_text(json.dumps(res, indent=2), encoding="utf-8")
    bad = [r["route"] for r in res if not r["ok"]]
    if bad:
        print("WALK FAILED:", bad)
        raise SystemExit(2)


class _Fake:
    """proxy-only stand-in module for the self test"""
    def __init__(self, boxes):
        self.proxies = [(n, [Vector((x, y, z)) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])], "Box") for n, lo, hi in boxes]


class _Strip:
    """copy of a module whose proxy list drops every proxy for which keep(name) is false (the shared m.proxies stays untouched)"""
    def __init__(self, m, keep):
        self.proxies = [p for p in m.proxies if keep(p[0])]


def walk_selftest(outdir):
    """Deliberately failing cases: (1) a route straight through the lava of a lava channel, (2) a route inside a solid hull that
    contains every ray start, so that the ray casts alone see a perfect floor. Both must be reported as failed. Case 3 removes the cone (ground only), case 4 every path-ramp proxy (the other cone proxies go as well, the ground
    stays as continuous floor) from the real volcano and compare heights.
    Exit code 2 = every case rejected as expected, 3 = selftest broken (a bad route was accepted)."""
    PLACED.clear()
    sc, _co = PV.new_scene(64, 64, 1, sky="day")
    k = Kit(sc)
    k.put("lava_channel", 0, 0, 0)
    r = walk_check("SELFTEST 1 route across the lava of ENV-610 (must fail)", [(-14, 0), (14, 0)], outdir, zstart=0.6)
    if r["ok"] or r["hazard_hits"] == 0:
        print("SELFTEST BROKEN: the lava route was accepted")
        raise SystemExit(3)
    print("SELFTEST OK: lava route rejected,", r["hazard_hits"], "hazard hits")
    PLACED.clear()
    PLACED.append((_Fake([("floor", (-40, -40, -1), (40, 40, 0)), ("intruder", (-30, -30, -2), (30, 30, 20))]), Vector(), 0.0))
    r = walk_check("SELFTEST 2 route inside a solid hull (must fail by the body column only)", [(-10, 0), (10, 0)], outdir, zstart=0.5)
    rays_ok = r["gaps"] == 0 and r["side_points_without_floor_or_off_height"] == 0 and r["min_clear_width_studs"] >= 12.0
    if r["ok"] or not rays_ok or r["body_column_hits"] == 0:
        print("SELFTEST BROKEN: the body column test did not reject the intruding hull")
        raise SystemExit(3)
    print("SELFTEST OK: intruding hull rejected,", r["body_column_hits"], "body column hits, all ray checks were blind to it")
    # 2b: thin obstacles between the old samples (lateral 0, 3, 6; 1 stud along): control must pass, each obstacle must be
    # found by exactly the expected field
    flo = ("floor", (-40, -40, -1), (40, 40, 0))
    thin = (("control without obstacle (must pass)", [], None),
            ("full-width wall 0.5 thick at x 0.25..0.75 (must fail by body column)", [("wall", (0.25, -40, -0.5), (0.75, 40, 10))], "body_column_hits"),
            ("2x2 post at lateral 3.5..5.5 (must fail by body column)", [("post", (-0.75, 3.5, -0.5), (1.25, 5.5, 10))], "body_column_hits"),
            ("thin wall 2 long, 0.5 thick beside the centre line (must fail by body column)", [("thinwall", (-1, 0.25, -0.5), (1, 0.75, 10))], "body_column_hits"),
            ("lava strip at lateral 3.5..5.5 (must fail by hazard)", [("lava-strip", (-40, 3.5, -0.5), (40, 5.5, 6))], "hazard_hits"))
    for nm, extra, field in thin:
        PLACED.clear()
        PLACED.append((_Fake([flo] + extra), Vector(), 0.0))
        r = walk_check("SELFTEST " + nm, [(-10, 0), (10, 0)], outdir, zstart=0.5)
        other = "hazard_hits" if field == "body_column_hits" else "body_column_hits"
        if field is None:
            good = r["ok"]
        else:
            good = (not r["ok"]) and r[field] > 0 and (field is None or r[other] == 0)
        if not good:
            print("SELFTEST BROKEN:", nm, "->", "ok" if r["ok"] else "failed", field, r.get(field), "body", r["body_column_hits"], "hazard", r["hazard_hits"])
            raise SystemExit(3)
        print("SELFTEST OK:", nm, "->", "passed" if r["ok"] else f"rejected, {field} {r[field]}")
    # 3/4: the real volcano with the cone removed (ground only) and with every path-ramp proxy removed
    import robelior_cone as CN
    import robelior_cone_field as CF
    PLACED.clear()
    sc, _co = PV.new_scene(64, 64, 1, sky="day")
    k = Kit(sc)
    for key, c in CN.INSTANCES:
        put_sector(k, key, c)
    full = list(PLACED)
    ground = (_Fake([("ground", (-200, -200, -1), (200, 200, 0))]), Vector(), 0.0)
    pz = _planned_z()
    cases = (("SELFTEST 3 cone removed, ground only (must fail)", [ground]),
             ("SELFTEST 4 path-ramp proxies removed, only path-wall/landing + ground left (must fail)",
              [(_Strip(m, lambda n: n.startswith("path-") and not n.startswith("path-ramp")), loc, rot) for m, loc, rot in full] + [ground]))
    for nm, placed in cases:
        r = walk_check(nm, CF.PATH_ROUTE, outdir, zstart=1.0, route_z=pz, placed=placed)
        if r["ok"] or r["height_mismatch_samples"] == 0 or r["samples"] < 100:
            print("SELFTEST BROKEN:", nm, "was accepted or had no height mismatch")
            raise SystemExit(3)
        print("SELFTEST OK:", nm, "rejected,", r["height_mismatch_samples"], "of", r["samples"], "samples off the planned height, end height reached:", r["end_height_reached"])
    PLACED.clear()
    import robelior_ridge_scenes                             # 5: mountain chain: every crossing must fail at the barrier, the pass must be open
    robelior_ridge_scenes.selftest(outdir)
    PLACED.clear()
    raise SystemExit(2)      # a failing route always exits non-zero


def _hero(sc, co, target, direction, dist, path, lens=30):
    PV.frame(co, [v * S for v in target], direction, dist * S, lens)
    PV.render(sc, path)


def _pines(k, spots, rng):
    for x, y, z in spots:
        k.put("pine_stand", x, y, z, rng.uniform(0, 360))


def mountain(outdir):
    PLACED.clear()
    sc, co = PV.new_scene(1800, 1000, 64, sky="day")
    PV.ground(sc, 9000, "#5E9A33")
    k = Kit(sc)
    rng = random.Random(11)
    T = "terrace_tier"
    # level 1 (top z=16): front row and filler rows behind
    for x in (-64, -32, 32, 64):
        k.put(T, x, 0, 0)
    for y in (40, 88):
        for x in (-32, 0, 32):
            k.put(T, x, y, 0)
    # waterfall down the middle, bridge in front of its pool
    k.put("waterfall", 0, 0, 0)
    k.put("wooden_bridge", 0, -17.6, 0)
    # level 2 (top z=32)
    for x in (-32, 32):
        k.put(T, x, 32, 16)
    for x in (-32, 0, 32):
        k.put(T, x, 44, 16) if x == 0 else None
        k.put(T, x, 80, 16)
    # level 3 (top z=48)
    for x in (-16, 16):
        k.put(T, x, 78, 32)
    # one massive rocky snow peak instead of separate spikes
    k.put("rock_massif", 0, 96, 48, 0)
    # stairs: ground -> L1 -> L2 -> L3 (left side), cave and rocks at the ground
    k.stairs(-40, -56, 0)
    k.stairs(-40, -24, 16)
    k.stairs(-24, 22, 32)
    k.put("cave_entrance", 66, -42, 0)
    k.put("boulder_cluster", -78, -30, 0, 30)
    k.put("boulder_cluster", 34, -40, 0, 200)
    k.put("rock_block", -66, -52, 0, 20)
    k.put("rock_arch", 96, -4, 0, 90)
    k.put("organic_cliff", -100, 4, 0, 90)
    k.put("organic_cliff", 112, 30, 0, 270)
    k.put("uneven_ground", -100, 40, 0, 0)
    k.put("uneven_ground", 100, 70, 0, 0)
    k.put("stream_pool", 0, -28, 0, 0)
    k.put("grass_terrace", 24, 1, 16, 0) if False else None
    _pines(k, [(-90, -4, 0), (-92, 22, 0), (96, 34, 0), (-100, 50, 0), (80, 58, 0), (-62, -20, 16), (62, -8, 16), (50, 24, 16),
               (22, 26, 32), (-46, 28, 32), (46, 28, 32), (-12, 62, 48), (22, 62, 48), (-110, -26, 0), (108, -26, 0), (-58, 64, 16),
               (58, 62, 16), (62, 110, 0), (-62, 110, 0), (112, 20, 0), (-116, 10, 0)], rng)
    PV.figure(sc, (-40, -66, 0), 0)
    PV.figure(sc, (-24, 40, 36), 0)
    L = bpy.data.lights.new("cave glow", "POINT")      # render-only warm glow in the cave (Studio: PointLight)
    L.energy, L.color, L.shadow_soft_size = 2500, (1.0, 0.55, 0.2), 1.5 * S
    lo = bpy.data.objects.new("cave glow", L)
    lo.location = Vector((66, -48, 7)) * S
    sc.collection.objects.link(lo)
    res = [walk_check("mountain: ground -> L1 -> L2 -> L3 terrace", [(-40, -56), (-40, 8), (-40, 14), (-24, 14), (-24, 22), (-24, 54), (-24, 60)], outdir),
           walk_check("mountain: bridge across the stream at terrace level", [(-28, -17.6), (28, -17.6)], outdir, zstart=16.0)]
    _hero(sc, co, (0, 30, 56), (0.5, -1.0, 0.2), 265, Path(outdir) / "mountain-corner.png")
    finish_walks(res, outdir, "mountain")


def volcano_fx(sc, rng, lights, smoke_at, ember_box):
    """RENDER-ONLY effects, not part of any module: warm point lights next to the lava (glow on the neighbouring rock),
    smoke puffs and embers above the crater. In the game these would be PointLights/ParticleEmitters set up in Studio."""
    for (x, y, z, e, rad) in lights:
        L = bpy.data.lights.new("glow", "POINT")
        L.energy, L.color, L.shadow_soft_size = e * 0.3, (1.0, 0.42, 0.1), rad * S
        L.use_shadow = False
        o = bpy.data.objects.new("glow", L)
        o.location = Vector((x, y, z)) * S
        sc.collection.objects.link(o)
    smoke = bpy.data.materials.new("smoke")
    smoke.use_nodes = True
    bs = smoke.node_tree.nodes["Principled BSDF"]
    bs.inputs["Base Color"].default_value = (0.09, 0.08, 0.09, 1)
    bs.inputs["Roughness"].default_value = 1.0
    bs.inputs["Alpha"].default_value = 0.5
    smoke.surface_render_method = "BLENDED"
    emb = bpy.data.materials.new("ember")
    emb.use_nodes = True
    bs = emb.node_tree.nodes["Principled BSDF"]
    bs.inputs["Emission Color"].default_value = (1.0, 0.55, 0.1, 1)
    bs.inputs["Emission Strength"].default_value = 8.0
    bs.inputs["Base Color"].default_value = (1.0, 0.4, 0.05, 1)
    cx, cy, z0 = smoke_at
    for i in range(26):
        t = i / 25
        r = (5.0 + 15.0 * t) * rng.uniform(0.8, 1.2)
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=r * S)
        me = bpy.data.meshes.new("puff")
        bm.to_mesh(me)
        bm.free()
        me.materials.append(smoke)
        for pl in me.polygons:
            pl.use_smooth = False
        o = bpy.data.objects.new("puff", me)
        o.location = Vector((cx + rng.uniform(-6, 6) + 16 * t, cy + rng.uniform(-6, 6) + 10 * t, z0 + 6 + 62 * t)) * S
        sc.collection.objects.link(o)
    x0, x1, y0, y1, zb, zt = ember_box
    for _ in range(90):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=1, radius=rng.uniform(0.25, 0.55) * S)
        me = bpy.data.meshes.new("ember")
        bm.to_mesh(me)
        bm.free()
        me.materials.append(emb)
        o = bpy.data.objects.new("ember", me)
        o.location = Vector((rng.uniform(x0, x1), rng.uniform(y0, y1), rng.uniform(zb, zt))) * S
        sc.collection.objects.link(o)


def lava(outdir):
    """Lava close-up: two stacked lava tiers with the channel at the foot, next to a basalt tier."""
    PLACED.clear()
    sc, co = PV.new_scene(1800, 1000, 96, sky="dusk")
    PV.ground(sc, 9000, "#2A2830")
    k = Kit(sc)
    rng = random.Random(7)
    k.put("lava_tier", 0, 0, 0)
    k.put("lava_tier", 0, 32, 16)
    k.put("basalt_tier", -32, 0, 0)
    k.put("basalt_tier", 32, 0, 0)
    k.put("lava_channel", 0, -48, 0)
    k.put("crystal_cluster", -30, -34, 0, 10)
    PV.figure(sc, (-22, -34, 0), 20)
    volcano_fx(sc, rng, [(0, -27, 5, 9000, 6), (0, -26, 22, 5000, 5), (0, -14, 19, 4000, 5), (-6, -50, 6, 3500, 5), (0, 8, 22, 4000, 5)],
               (0, 30, 40), (-8, 8, 20, 40, 30, 50))
    _hero(sc, co, (0, -16, 11), (0.55, -1.0, 0.28), 105, Path(outdir) / "lava-closeup.png", lens=35)


def volcano_tiers(outdir):
    """the earlier stepped-tier volcano (kept for comparison); the cone sample is volcano()"""
    PLACED.clear()
    sc, co = PV.new_scene(1800, 1000, 64, sky="dusk")
    PV.ground(sc, 9000, "#2A2830")
    k = Kit(sc)
    rng = random.Random(5)
    B, L = "basalt_tier", "lava_tier"
    bas = dict(pal=RR.BASALT)
    for x in (-64, -32, 32, 64):
        k.put(B, x, 0, 0)
    k.put(L, 0, 0, 0)
    for y in (48, 96):
        for x in (-32, 0, 32):
            k.put(B, x, y, 0)
    for x in (-32, 32):
        k.put(B, x, 32, 16)
    k.put(L, 0, 32, 16)
    for x in (-32, 0, 32):
        k.put(B, x, 80, 16)
    k.put(B, -32, 78, 32)
    k.put(L, 0, 78, 32)
    k.put(B, 32, 78, 32)
    # cone with crater on the level-3 back
    k.put("cone_section", 0, 96, 48)
    k.put("crater_top", 0, 96, 48 + 29)
    k.put("lava_channel", 0, -41, 0)
    k.stairs(-40, -56, 0, **bas)
    k.stairs(-40, -24, 16, **bas)
    k.stairs(-24, 22, 32, **bas)
    k.put("cave_entrance", 66, -42, 0, pal=RR.BASALT)
    for x, y, z, r in ((-72, -36, 0, 20), (44, -62, 0, 140), (-92, 0, 0, 90), (96, -10, 0, 0), (-68, 8, 16, 60), (58, 10, 16, 160),
                       (-70, -12, 16, 10), (22, 60, 48, 0), (36, 36, 32, 70)):
        k.put("basalt_rock", x, y, z, r)
    for x, y, z, r in ((-52, -44, 0, 10), (36, -64, 0, 80), (30, 14, 32, 150), (-70, 10, 16, 40), (52, 0, 16, 0), (34, 64, 48, 120)):
        k.put("crystal_cluster", x, y, z, r)
    PV.figure(sc, (-40, -66, 0), 0)
    PV.figure(sc, (-24, 40, 36), 0)
    volcano_fx(sc, rng, [(0, -27, 5, 20000, 8), (0, -26, 21, 12000, 8), (0, -26, 37, 9000, 8), (0, -22, 53, 7000, 6), (0, 82, 82, 20000, 10),
                         (0, 40, 70, 12000, 10), (0, -50, 6, 8000, 8)], (0, 96, 90), (-14, 14, 82, 110, 80, 118))
    res = [walk_check("volcano: ground -> L1 -> L2 -> L3 terrace", [(-40, -56), (-40, 8), (-40, 14), (-24, 14), (-24, 22), (-24, 54), (-24, 60)], outdir)]
    _hero(sc, co, (0, 40, 60), (0.45, -1.0, 0.27), 285, Path(outdir) / "tiers-corner.png")
    finish_walks(res, outdir, "tiers")


def put_sector(k, key, c, origin=(0.0, 0.0, 0.0)):
    """place a cone sector module for the sector centred at c degrees around the cone axis `origin`"""
    d = k.get(key).shift
    a = math.radians(c)
    k.put(key, origin[0] - (d.x * math.cos(a) - d.y * math.sin(a)), origin[1] - (d.x * math.sin(a) + d.y * math.cos(a)), origin[2] - d.z, c)


def _planned_z():
    """planned centre height per route point: CF.PATH z on the cone. The approach stations outside the foot (r >= R_FOOT - 1) are
    None: there the route is only the flat ground meeting the foot fillet (CF.PATH holds its lower clamp Z_MIN, the ground is 0),
    so no planned height exists. Floor gaps, side, hazard, body and slope tests still apply there."""
    import robelior_cone_field as CF
    return [p[2] if math.hypot(p[0], p[1]) < CF.R_FOOT - 1.0 else None for p in CF.PATH]


def volcano(outdir):
    """THE volcano sample: a true cone of 288 studs base diameter and about 144 studs high from modular ring sectors."""
    import robelior_cone as CN
    import robelior_cone_field as CF
    PLACED.clear()
    sc, co = PV.new_scene(1800, 1000, 64, sky="dusk")
    PV.ground(sc, 9000, "#2A2830")
    k = Kit(sc)
    rng = random.Random(5)
    for key, c in CN.INSTANCES:
        put_sector(k, key, c)
    PLACED.append((_Fake([("ground", (-200, -200, -1), (200, 200, 0))]), Vector(), 0.0))     # the flat ground the cone stands on
    sx, sy = CF.PATH_ROUTE[2]
    PV.figure(sc, (sx, sy, 1.5), 40)
    ex, ey = CF.PATH_ROUTE[-1]
    PV.figure(sc, (ex, ey, CF.PATH[-1][2]), 200)
    lights = []
    for rv in CF.RIVERS:
        for r, e in ((40, 5000), (70, 9000), (100, 12000), (130, 14000), (152, 16000)):
            a = math.radians(rv)
            lights.append((r * math.cos(a) * 0.97, r * math.sin(a) * 0.97, CF.surf_plain(r, rv) + 6, e, 8))
    lights.append((0, 0, 156, 30000, 12))
    volcano_fx(sc, rng, lights, (0, 0, 150), (-14, 14, -14, 14, 150, 190))
    res = [walk_check("volcano cone: foot -> switchback path (two hairpins) -> crater rim, +-6 studs each side", CF.PATH_ROUTE, outdir, zstart=1.0,
                      route_z=_planned_z())]
    _hero(sc, co, (0, 0, 66), (0.38, -1.0, 0.2), 430, Path(outdir) / "volcano-corner.png", lens=34)
    _hero(sc, co, (0, 0, 138), (0.25, -0.55, 0.85), 190, Path(outdir) / "volcano-top.png", lens=34)
    _hero(sc, co, (0, 0, 66), (-0.45, 1.0, 0.22), 430, Path(outdir) / "volcano-rear.png", lens=34)
    finish_walks(res, outdir, "volcano")


# ------------------------------------------------------------------ volcano adventure slice (ENV-664..683)
OUTPOST, PLAZA, GALLERY = 16.0, 128.0, 128.0
SLICE_ROUTE = [  # x, y, planned floor height; x = east, y = north, 32 stud raster, slice-local origin
    (326, 16, 0), (320, 16, 0), (288, 16, 16), (96, 16, 16), (64, 16, 16), (32, 16, 16), (0, 16, 32), (-32, 16, 48), (-48, 16, 48), (-48, 32, 48),
    (-48, 64, 64), (-48, 80, 64), (-32, 80, 64), (0, 80, 80), (32, 80, 96), (48, 80, 96), (48, 96, 96), (48, 128, 112), (48, 144, 112), (32, 144, 112),
    (0, 144, 128), (-16, 144, 128), (-16, 256, 128), (-80, 256, 128), (-80, 152.9, 128), (-96, 152.9, 128), (-144, 152.9, 128)]
SLICE_BRANCH = [(-48, 256, 128), (-48, 298, 128)]
SLICE_HOUSES = [  # orc_house_kit key, x, y, rotation (0 = door to the south), pad module or None. Placeholders: the house design belongs to another team
    ("long-hut", 208, 72, 0, "house_pad"), ("loot-hut", 144, 72, 0, "house_pad_small"), ("hut-ribs", 144, -40, 180, "house_pad_small"),
    ("hut-scrap", 208, -40, 180, "house_pad_small"), ("watchtower", 264, -40, 180, None), ("palisade-gate", 280, 16, 90, None)]


class _House:
    """collision boxes of an orc_house_kit model as proxies. Openable leaves are not part of them: doors and the gate count as open."""
    def __init__(self, key, model):
        self.key = key
        self.proxies = [(f"house-{key}-{b['name']}", [b["m"] @ Vector((x * b["size"].x / 2, y * b["size"].y / 2, z * b["size"].z / 2))
                                                      for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)], "Box") for b in model.boxes]


def _slice_heights():
    """top of the rock mass per 32 stud cell (column, row): what the path pieces stand on, elsewhere a stepped mountain flank"""
    H, fixed = {}, {}
    rnd = random.Random(31)
    for (i, j), h in {(1, 0): 0, (0, 0): 16, (-1, 0): 32, (-2, 0): 32, (-2, 1): 48, (-2, 2): 48, (-1, 2): 64, (0, 2): 80, (1, 2): 80, (1, 3): 96, (1, 4): 96, (0, 4): 112,
                      (-1, 4): 112, (-2, 4): 112, (-3, 4): 112, (-1, 5): 112, (-2, 5): 112, (-3, 5): 112, (-4, 4): 112, (-5, 4): 112,
                      (2, -2): 0, (2, -1): 0, (2, 0): 0, (2, 1): 0, (2, 2): 0, (2, 3): 48, (2, 4): 96,
                      (-1, 1): 64, (0, 1): 64, (1, 1): 48, (-1, 3): 96, (0, 3): 96, (-2, 3): 96}.items():
        fixed[i, j] = h
    for i in range(-7, 10):
        for j in range(-2, 12):
            if (i, j) in fixed:
                H[i, j] = fixed[i, j]
                continue
            if 3 <= i <= 8 and j <= 2:
                H[i, j] = 0                      # the courtyard stands here
                continue
            x, y = i * 32 + 16, j * 32 + 16
            h = 272 - 0.78 * math.hypot(x + 40, (y - 330) * 0.95) + rnd.uniform(-22, 22)
            H[i, j] = max(0, 32 * round(h / 32)) if y > 0 or i < -2 else 0
    return H, fixed


def _slice_mass(k, rng, close_tops=True):
    """massif columns: only pieces with an exposed side are placed, plus the top piece of every column (without it a column whose
    neighbours are all as high is an open shaft down to z = 0; close_tops=False keeps that old fault for the self-test)"""
    H, fixed = _slice_heights()
    gallery = {(i, j) for i in (-1, -2, -3) for j in (6, 7, 8)} | {(-2, 9)}
    yaw = {(0, -1): 0, (1, 0): 90, (0, 1): 180, (-1, 0): 270}
    n = 0
    for (i, j), h in H.items():
        x, y = i * 32 + 16, j * 32 + 16
        lv, z = [], 0
        if h % 32:
            lv.append((0, 16))
            z = 16
        while z < h:
            lv.append((z, 32))
            z += 32
        if (i, j) in gallery:                     # 126 .. 152 is the gallery: rock below and above, none inside
            lv = [(0, 16), (16, 32), (48, 32), (80, 32)] + [(q, 32) for q in range(160, max(h, 192), 32)]
        for z0, hh in lv:
            nb = [d for d in yaw if H.get((i + d[0], j + d[1]), 0) < z0 + hh and not ((i + d[0], j + d[1]) in gallery and z0 < 128)]
            if not nb and not (close_tops and z0 == lv[-1][0]):
                continue
            if hh == 16:
                k.put("massif_ledge", x, y, z0, 0)
            else:
                cor = [d for d in nb if (-d[1], d[0]) in nb]          # an exposed side and the one to its left-hand turn
                key, rot = ("massif_corner", yaw[cor[0]]) if cor else ("massif_face", yaw[nb[0]] if nb else 0)
                k.put(key, x, y, z0, rot)
            n += 1
        top = lv[-1][0] + lv[-1][1] if lv else 0
        if top >= 32 and (i, j) not in fixed and rng.random() < 0.7:
            k.put("massif_cap", x, y, top, rng.choice((0, 90, 180, 270)))
            n += 1
        elif top >= 64 and (i, j) not in fixed:      # some flat tops carry a slanted pillar instead of a cap
            k.put("massif_buttress", x + rng.uniform(-6, 6), y + rng.uniform(-6, 6), top - 14, rng.uniform(0, 360))
            n += 1
    return n


GUARD_RAILS = [  # ENV-669 along an edge: x, y, floor height, yaw. The rail stands on the outer side (0 = south, 90 = east, 180 = north, 270 = west)
    (-48, 8, 48, 0),                                                # landing +48, south
    (56, 80, 96, 90),                                               # landing +96, east, above the lava cascade
    (-48, 136, 128, 0),                                             # mine plaza, open view to the south
    (-112, 136, 128, 0),                                            # fills the 16 stud notch in front of the ledge path
    (-152, 144, 128, 270),                                          # lookout, west
    (304, -8, 16.1, 0), (304, 40, 16.1, 180),                       # beside the entrance stairs
    (104, -48, 16, 270)]                                            # courtyard edge above the lava pool
GUARD_ROCK = [  # x, y, base height, pieces upward (32 = massif_face, 16 = massif_ledge), yaw of the cap on top or None
    (16, -16, 0, (32, 16), 0), (-16, -16, 0, (32, 32), 90),         # south side of the first two stairs
    (-80, 16, 32, (32,), 180), (-80, 48, 64, (32,), 0),             # west of the +48 landing and of the third stairs
    (-16, 48, 64, (32,), 90), (16, 48, 64, (32, 16), 270),          # south side of stairs 4 and 5
    (48, 48, 48, (32, 32), None),                                   # south of the +96 landing
    (16, 112, 96, (32, 16), None), (-16, 112, 96, (32, 16), None),  # between stairs 5 and 7 and the plaza: closes the way onto the +96 shelf
    (-80, 112, 96, (32, 16), 0), (-112, 112, 96, (32, 16), 90),     # south of the plaza and of the ledge path
    (-144, 112, 128, (32,), 90), (-112, 176, 128, (32,), 180),      # both sides of the lookout
    (-144, 176, 96, (32, 16), None),                                # north of the lookout
    (48, -16, 0, (16,), None),                                      # beside the foot of the first stairs
    (80, 152, 118, (16,), None)]                                    # on the lava spring
GUARD_PILLARS = [(66, 100, 52), (66, 110, 52)] + [(66, y, 90) for y in (98, 107, 116, 125, 134)]      # ENV-667 between stairs 6 and the cascade
POCKET = [(240, 208), (272, 208), (272, 240), (272, 272)]        # cells of the open bay x 224..288, y 192..288 at ground level


def _slice_guards(k):
    """Edges with a drop over 16.5 studs, above lava or without a way back (found by edge_check), and the open bay in the east."""
    for x, y in POCKET:
        k.put("massif_face", x, y, 0, 90)
    for x, y, r in ((240, 208, 0), (272, 208, 90), (272, 272, 180)):
        k.put("massif_cap", x, y, 32, r)
    for x, y, z, r in GUARD_RAILS:
        k.put("ledge_path", x, y, z - 16.1, r)                      # sunk 0.1: the floor stays the one that was there
    for x, y, z, pieces, cap in GUARD_ROCK:
        for h in pieces:
            k.put("massif_face" if h == 32 else "massif_ledge", x, y, z, 0)
            z += h
        if cap is not None:
            k.put("massif_cap", x, y, z, cap)
    for n, (x, y, z) in enumerate(GUARD_PILLARS):
        k.put("massif_buttress", x, y, z, 0)
    k.put("massif_cap", 302.8, 82.5, 19, 0)                         # cave roof: too high to jump onto from the courtyard
    k.put("massif_cap", 305.2, 82.5, 19.5, 180)
    for y, out in ((8.8, -0.1), (23.2, 0.1)):                       # bridge railing: the beams of two stacked mine supports per half
        for x in (72, 88):
            k.put("mine_support", x, y, 3.0)
            k.put("mine_support", x, y + out, 5.0)


def _slice_build(k, houses=True, guards=True):
    """houses: True = pads and house models, "pads" = only the pads (what the Studio script builds), False = neither.
    guards=False builds the faulty first layout (open shafts, no guards) for the self-test."""
    import robelior_volcano_kit as VK
    rng = random.Random(9)
    PLACED.append((_Fake([("ground", (-400, -400, -1), (500, 500, 0))]), Vector(), 0.0))
    n = _slice_mass(k, rng, close_tops=guards)
    print("SLICE massif pieces", n)
    # outpost courtyard: 192 x 160 studs, top +16
    for i in range(3, 9):
        for j in range(-2, 3):
            k.put("massif_ledge", i * 32 + 16, j * 32 + 16, 0, 90 * ((i + j) % 4))
    k.put("basalt_stairs", 304, 16, 0, 90)
    # lava river R1: spring, two cascades, channel, pier channel under the bridge, turn-free outlet and end pool
    k.put("lava_spring", 80, 144, 96)
    k.put("lava_cascade", 80, 112, 48)
    k.put("lava_cascade", 80, 80, 0)
    k.put("lava_channel", 80, 48, 0)
    k.put("lava_channel_pier", 80, 16, 0)
    k.put("lava_channel", 80, -16, 0)
    k.put("lava_pool", 80, -48, 0)
    d = k.get("wooden_bridge").shift             # the older module is centred on its bounding box: put its deck axis on the route
    k.put("wooden_bridge", 80 - d.x, 16 - d.y, 0)
    # way up: 7 stairs, landings, plaza and lookout
    for x, y, z, r in ((16, 16, 16, 90), (-16, 16, 32, 90), (-48, 48, 48, 0), (-16, 80, 64, 270), (16, 80, 80, 270), (48, 112, 96, 0), (16, 144, 112, 90)):
        k.put("basalt_stairs", x, y, z, r)
    for x, y, z in ((48, 16, 0), (-48, 16, 32), (-48, 80, 48), (48, 80, 80), (48, 144, 96), (-144, 144, 112)):
        k.put("massif_ledge", x, y, z)
    for x in (-16, -48, -80):
        for y in (144, 176):
            k.put("massif_ledge", x, y, PLAZA - 16, 90 if y > 150 else 0)
    k.put("ledge_path", -112, 152, PLAZA - 16)
    # mine gallery: loop through two portals plus a blind heading
    g = GALLERY - VK.TF
    for x in (-16, -80):
        k.put("mine_portal", x, 200, g)
        k.put("tunnel_straight", x, 224, g)
        for y in (214, 230):
            k.put("mine_support", x, y, GALLERY)
    k.put("tunnel_turn", -16, 256, g, 270)
    k.put("tunnel_turn", -80, 256, g, 0)
    k.put("tunnel_junction", -48, 256, g, 90)
    k.put("tunnel_straight", -48, 288, g)
    k.put("mine_support", -48, 280, GALLERY)
    k.put("massif_face", -48, 320, GALLERY, 0)
    k.put("massif_face", -48, 208, GALLERY, 0)
    for x, y, r in ((-128 + 8, 208, 0), (24, 208, 0)):
        k.put("massif_face", x - 8, y, GALLERY, r)
    k.put("crystal_cluster", -48, 182, PLAZA - (6.6 if guards else 0.0), 20)      # sunk: the tip stays under 16.5 studs
    k.put("basalt_cave", 304, 83, 0, 0)
    for x, y, z, r in ((52, 47, 48, 0), (4, 47, 64, 40), (-20, 112, 96, 10), (12, 118, 96, 70), (-100, 134, 112, 0), (-104, 56, 0, 15), (-24, -8, 0, 30), (24, -9, 0, 60), (108, 104, 0, 200), (226, 106, 0, 150)):
        k.put("massif_buttress", x, y, z, r)
    if guards:
        _slice_guards(k)
    if houses:
        _slice_houses(k, models=houses != "pads")


def _slice_houses(k, models=True):
    import orc_house_kit as O
    for key, x, y, rot, pad in SLICE_HOUSES:
        z = OUTPOST
        if pad:
            k.put(pad, x, y, z)
            z += 1.0
        if not models:
            continue
        model = O.make(key)
        PLACED.append((_House(key, model), Vector((x, y, z)), rot))
        mw = Matrix.Scale(S, 4) @ Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(rot), 4, "Z")
        O.W.place(key, mw, k.sc)                 # the house .blend files are in studs
        for op in model.openables if key == "palisade-gate" else ():          # gate leaves, drawn open
            for f in op["leaves"]:
                O.W.place(f["asset"], mw @ Matrix.Translation(f["at"]) @ Matrix.Rotation(math.radians(f["sign"] * op["angle"]), 4, "Z"), k.sc)


def _slice_walks(outdir, tag="slice"):
    out = []
    for name, rt in (("ground -> outpost gate -> courtyard -> bridge -> 7 stairs -> plaza +128 -> gallery loop -> plaza -> lookout", SLICE_ROUTE),
                     ("gallery junction -> blind heading", SLICE_BRANCH)):
        out.append(walk_check(f"{tag}: {name}", [p[:2] for p in rt], outdir, zstart=rt[0][2] + 1.0, route_z=[float(p[2]) for p in rt]))
    return out


EDGE_BOUNDS = (-264, 360, -104, 424)      # x0, x1, y0, y1 of the scanned area (the slice plus 40 studs of ground)


def edge_check(name, placed, outdir=None):
    """Edge scan over the collision proxies (rules and limits: robelior_edge_scan). Prints the counts and every reported edge."""
    import robelior_edge_scan as ES

    def vols(lava):
        out = []
        for m, loc, rot in placed:
            for n, pts, _k in m.proxies:
                if n.startswith("lava-") == lava:
                    bm = _proxy_world(m, loc, rot, pts)
                    bm.normal_update()
                    co = [v.co for v in bm.verts]
                    out.append((f"{n}@{getattr(m, 'key', 'ground')}", [(*f.normal, f.normal.dot(f.verts[0].co)) for f in bm.faces],
                                [min(c[i] for c in co) for i in range(3)], [max(c[i] for c in co) for i in range(3)]))
                    bm.free()
        return out
    res = {"scan": name, **ES.scan(vols(False), vols(True), EDGE_BOUNDS, SLICE_ROUTE + SLICE_BRANCH)}
    print("EDGES", json.dumps({a: b for a, b in res.items() if not isinstance(b, (list, dict))}))
    for kind in ("drop", "lava", "trap"):
        for q in res[kind]:
            print("  EDGE", kind, json.dumps(q))
    if outdir:
        (Path(outdir) / f"{name}-edges.json").write_text(json.dumps({a: b for a, b in res.items() if a != "spots"}, indent=1), encoding="utf-8")
    return res


def slice_edges(outdir):
    """preview mode slice-edges: the slice as Studio builds it, without the orc houses (their pads stay)"""
    Path(outdir).mkdir(parents=True, exist_ok=True)
    sc, _co = PV.new_scene(64, 64, 1, sky="day")
    PLACED.clear()
    _slice_build(Kit(sc), houses="pads")
    if not edge_check("slice", list(PLACED), outdir)["ok"]:
        print("EDGE SCAN FAILED")
        raise SystemExit(2)


def slice_selftest(outdir):
    """The slice route must fail without the bridge, with a house on the route, and with the gallery filled by rock. The edge scan
    must report the falls measured in Studio and the open shaft in the first layout, and one missing rail in the current one."""
    sc, _co = PV.new_scene(64, 64, 1, sky="day")
    k = Kit(sc)
    PLACED.clear()
    _slice_build(k, houses="pads", guards=False)
    first = list(PLACED)
    PLACED.clear()
    _slice_build(k, houses="pads")
    rail = [q for q in PLACED if getattr(q[0], "key", "") == "ledge_path" and tuple(q[1])[:2] == (56.0, 80.0)]
    assert len(rail) == 1
    cascade = lambda x, y, z, dz: 63 <= x <= 65 and 64 <= y <= 96 and z == 96 and dz > 60      # noqa: E731
    south = lambda x, y, z, dz: -32 <= x <= 0 and 126 <= y <= 129 and z == 128 and dz >= 32     # noqa: E731
    shaft = lambda x, y, z, dz: -97 <= x <= -63 and 126 <= y <= 129 and z == 128 and dz >= 127  # noqa: E731
    for nm, placed, want in (("first layout", first, (("drop", "from the +96 ledge to the lava cascade", cascade), ("drop", "from the plaza edge to the south", south),
                                                      ("trap", "from the plaza into the open shaft", shaft))),
                             ("rail above the cascade removed", [q for q in PLACED if q is not rail[0]], (("drop", "from the +96 ledge to the lava cascade", cascade),))):
        r = edge_check(f"SELFTEST {nm} (must fail)", placed)
        for kind, what, hit in want:
            got = [q for q in r["spots"][kind] if hit(*q[:4])]
            if r["ok"] or not got:
                print("SELFTEST BROKEN:", nm, "- edge scan does not report the fall", what)
                raise SystemExit(3)
            print("SELFTEST OK:", nm, "- edge scan reports the fall", what, f"at {len(got)} spots, deepest", max(q[3] for q in got))
    PLACED.clear()
    _slice_build(k)
    full = list(PLACED)
    rt = SLICE_ROUTE
    pz = [float(p[2]) for p in rt]
    hut = next(q for q in full if getattr(q[0], "key", "") == "long-hut")
    cases = (("bridge removed", [q for q in full if getattr(q[0], "key", "") != "wooden_bridge"], "hazard_hits"),
             ("long hut moved onto the route", full + [(hut[0], Vector((192, 16, 16)), 0.0)], "body_column_hits"),
             ("one stair removed", [q for q in full if not (getattr(q[0], "key", "") == "basalt_stairs" and q[1].x == -48)], "height_mismatch_samples"),
             ("massif block inside the gallery", full + [(k.get("massif_face"), Vector((-48, 256, 126)), 0.0)], "body_column_hits"))
    for nm, placed, field in cases:
        r = walk_check(f"SLICE SELFTEST {nm} (must fail)", [p[:2] for p in rt], outdir, zstart=1.0, route_z=pz, placed=placed)
        if r["ok"] or not r[field]:
            print("SELFTEST BROKEN:", nm, "accepted or", field, "is 0")
            raise SystemExit(3)
        print("SELFTEST OK:", nm, "rejected,", field, r[field])
    PLACED.clear()
    raise SystemExit(2)


def volcano_slice(outdir, render=True):
    """First adventure slice from catalog modules only (plus ground plane, sky and stand-in figures)."""
    PLACED.clear()
    sc, co = PV.new_scene(1600, 900, 64, sky="dusk")
    PV.ground(sc, 9000, "#3A3330")
    k = Kit(sc)
    _slice_build(k)
    res = _slice_walks(outdir)
    if render:
        lights = [(80, y, z, e, 6) for y, z, e in ((-48, 8, 16000), (-16, 8, 9000), (40, 8, 9000), (66, 14, 14000), (70, 40, 9000), (98, 62, 12000), (104, 88, 9000), (130, 104, 12000))]
        lights += [(x, y, 141, 2600, 1.5) for x, y in ((-16, 212), (-16, 240), (-48, 256), (-80, 240), (-80, 212), (-48, 288))]
        for x, y, z, e, rad in lights:               # render-only glow, in the game these would be PointLights
            li = bpy.data.lights.new("glow", "POINT")
            li.energy, li.color, li.shadow_soft_size, li.use_shadow = e * 0.3, (1.0, 0.42, 0.1), rad * S, False
            o = bpy.data.objects.new("glow", li)
            o.location = Vector((x, y, z)) * S
            sc.collection.objects.link(o)
        sc.render.image_settings.file_format = "JPEG"
        sc.render.image_settings.quality = 84
        for x, y, z, r in ((250, 16, 16, 90), (112, 20, 16, 90), (-40, 150, 128, 0), (-16, 176, 128, 180)):
            PV.figure(sc, (x, y, z), r)

        def eye(name, at, to, lens):
            sc.render.filepath = str(Path(outdir) / name)
            co.data.lens, co.data.clip_start, co.data.clip_end = lens, 0.1, 4000
            co.location = Vector(at) * S
            co.rotation_euler = (Vector(to) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
            bpy.ops.render.render(write_still=True)
            print("RENDER", name)
        eye("slice-luftbild.jpg", (350, -470, 330), (45, 110, 95), 30)
        eye("slice-westen.jpg", (-230, -400, 260), (20, 110, 100), 30)
        eye("slice-vorposten.jpg", (268, 10, 22.5), (150, 22, 27), 22)
        eye("slice-bruecke.jpg", (112, 6, 22.5), (40, 40, 42), 20)
        eye("slice-minenplatz.jpg", (-8, 134, 134), (-52, 206, 139), 20)
        eye("slice-stollen.jpg", (-16, 206, 133.5), (-20, 262, 132), 18)
    finish_walks(res, outdir, "slice")
