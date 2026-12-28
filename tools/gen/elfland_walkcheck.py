"""Walk check for the elf landscape kit: raycasts the walking surfaces of stairs, bridges, platforms and walk-under gaps.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/elfland_walkcheck.py -- [--only id,id] [--layout tools/gen/elfland_layout.json] [--self-test]

For every module with `walkPaths` in assets/specs/<id>.json the check opens assets/source/<id>.blend, casts rays straight
down along the path (three lateral lines across the walking width, every 0.25 stud) against the render-visible meshes and
reports: gaps (no surface), rise per step (<= maxRise), slope of ramps (<= maxSlopeDeg), flatness of decks, and headroom
(>= 5.5 studs above the surface, or the stated minHeadroom for walk-under paths). --layout also walks the paths of the
assembled sample settlement (headroom across stacked stair turns, ring platforms, bridges). All rays
use one merged tree in WORLD space; `clearance` paths (walk-under) are checked per module only, not in the layout.
--self-test builds good stairs (at the origin, and moved plus rotated) and deliberately broken ones (a 1.6 stud riser, a
missing tread, a low ceiling, a low ceiling in a later object than a high one) and fails unless every verdict is right. Exit code 1 on any failure. Never writes into the repo.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

REPO = Path(__file__).resolve().parents[2]
DS = 0.25
HEAD = 5.5
TOP = 400.0
PROBE = ((0.0, 0.0), (0.01, 0.004), (-0.004, -0.01))    # a lone ray can slip through the seam of two touching modules; 0.01 stud is no gap


def bvh(objects):
    """ONE tree over all visible meshes in WORLD space (BVHTree.FromObject would be object-local and ignore matrix_world)."""
    verts, polys = [], []
    for o in objects:
        if o.type != "MESH" or o.hide_render:
            continue
        base, m = len(verts), o.matrix_world
        verts.extend(m @ v.co for v in o.data.vertices)
        polys.extend([base + i for i in p.vertices] for p in o.data.polygons)
    return BVHTree.FromPolygons(verts, polys)


def down(tree, x, y, zstart=TOP):
    """Highest surface z at (x, y) at or below zstart, or None (zstart keeps stacked levels apart)."""
    hits = [tree.ray_cast(Vector((x + dx, y + dy, zstart)), Vector((0, 0, -1)), 2 * TOP)[0] for dx, dy in PROBE]
    return max((h.z for h in hits if h is not None), default=None)


def up(tree, x, y, z, dist):
    """Distance to the NEAREST surface above (x, y, z) within dist, or None."""
    hits = [tree.ray_cast(Vector((x + dx, y + dy, z)), Vector((0, 0, 1)), dist) for dx, dy in PROBE]
    return min((h[3] for h in hits if h[0] is not None), default=None)


def resample(points, ds):
    pts = [Vector((p[0], p[1], 0)) for p in points]
    out = []
    for a, b in zip(pts, pts[1:]):
        n = max(1, int(round((b - a).length / ds)))
        for i in range(n):
            out.append(a + (b - a) * (i / n))
    out.append(pts[-1])
    return out


def check_path(tree, path, xf=Matrix.Identity(4), name=""):
    """Returns (ok, [messages]); `xf` maps module space to world (assembled check)."""
    msgs = []
    kind = path["kind"]
    w = path["widthStuds"]
    pts = resample([(xf @ Vector((p[0], p[1], 0))).to_2d() for p in path["points"]], DS)
    hw = max(0.0, w / 2 - 1.0)
    lat_offsets = [-hw, 0.0, hw] if hw > 0.2 else [0.0]
    ok = True
    for lat in lat_offsets:
        zs, miss_run, worst_miss = [], 0, 0
        prev = (xf @ Vector((0, 0, path.get("z0", 0.0)))).z
        for i, p in enumerate(pts):
            t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)])
            t.normalize()
            nrm = Vector((-t.y, t.x, 0))
            q = p + nrm * lat
            if kind == "clearance":
                zs.append(0.0)
                h = up(tree, q.x, q.y, path.get("zStart", 0.6), path.get("minHeadroom", HEAD) + 0.001)
                if h is not None:
                    ok = False
                    msgs.append(f"{name} {path['name']}: blocked {h:.2f} above the ground at lateral {lat:+.1f}, need {path.get('minHeadroom', HEAD)}")
                    break
                continue
            z = down(tree, q.x, q.y, prev + 1.6)
            if z is None:
                miss_run += 1
                worst_miss = max(worst_miss, miss_run)
            else:
                miss_run = 0
                prev = z
            zs.append(z)
        if kind == "clearance":
            continue
        if worst_miss * DS > path.get("gapTolerance", 0.3) + 1e-9:
            ok = False
            msgs.append(f"{name} {path['name']}: gap of {worst_miss * DS:.2f} studs in the surface at lateral {lat:+.1f}")
        vals = [z for z in zs if z is not None]
        if not vals:
            ok = False
            msgs.append(f"{name} {path['name']}: no surface at all")
            continue
        seq = [(i, z) for i, z in enumerate(zs) if z is not None]
        if kind == "flat":
            if max(vals) - min(vals) > 0.15:
                ok = False
                msgs.append(f"{name} {path['name']}: deck not flat ({max(vals) - min(vals):.2f} studs)")
        elif kind == "ramp":
            lim = math.tan(math.radians(path.get("maxSlopeDeg", 40)))
            for (i0, z0), (i1, z1) in zip(seq, seq[1:]):
                s = abs(z1 - z0) / ((i1 - i0) * DS)
                if s > lim + 1e-6:
                    ok = False
                    msgs.append(f"{name} {path['name']}: slope {math.degrees(math.atan(s)):.1f} degrees at sample {i1}")
                    break
        elif kind == "stair":
            maxrise = path.get("maxRise", 1.0)
            events, last_event = 0, None
            for (i0, z0), (i1, z1) in zip(seq, seq[1:]):
                dz = z1 - z0
                if abs(dz) > 0.05:
                    events += 1
                    if dz > maxrise + 0.05:
                        ok = False
                        msgs.append(f"{name} {path['name']}: riser of {dz:.2f} studs (max {maxrise}) at sample {i1}")
                    if dz < 0:
                        ok = False
                        msgs.append(f"{name} {path['name']}: step down of {dz:.2f} at sample {i1}")
                    if last_event is not None and (i1 - last_event) * DS < 1.0:
                        ok = False
                        msgs.append(f"{name} {path['name']}: tread shorter than 1 stud at sample {i1}")
                    last_event = i1
                elif last_event is None:
                    last_event = i0
            steps = path.get("steps")
            if steps and not (steps - 2 <= events <= steps):
                ok = False
                msgs.append(f"{name} {path['name']}: {events} risers seen, expected about {steps - 1}")
        if kind in ("flat", "ramp", "stair") and lat == 0.0:
            for i in range(0, len(zs), 2):
                if zs[i] is None:
                    continue
                q = pts[i]
                h = up(tree, q.x, q.y, zs[i] + 0.05, HEAD)
                if h is not None:
                    ok = False
                    msgs.append(f"{name} {path['name']}: headroom {h:.2f} < {HEAD} at sample {i}")
                    break
    return ok, msgs


def check_module(aid):
    spec = json.loads((REPO / "assets" / "specs" / f"{aid}.json").read_text(encoding="utf-8"))
    paths = spec.get("walkPaths") or []
    if not paths:
        return None
    bpy.ops.wm.open_mainfile(filepath=str(REPO / "assets" / "source" / f"{aid}.blend"))
    tree = bvh(bpy.context.scene.objects)
    res = [check_path(tree, p, name=aid) for p in paths]
    return all(r[0] for r in res), [m for r in res for m in r[1]]


# ------------------------------------------------------------------ assembled layout
def check_layout(layout_path):
    layout = json.loads(Path(layout_path).read_text(encoding="utf-8"))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    specs, proto = {}, {}
    objs, placed = [], []
    for it in layout["items"]:
        aid = it["id"]
        if not aid.startswith("env-elfland-"):
            continue
        if aid not in specs:
            specs[aid] = json.loads((REPO / "assets" / "specs" / f"{aid}.json").read_text(encoding="utf-8"))
            with bpy.data.libraries.load(str(REPO / "assets" / "source" / f"{aid}.blend"), link=False) as (src, dst):
                dst.objects = list(src.objects)
            proto[aid] = [o for o in dst.objects if o is not None and o.type == "MESH" and not o.hide_render]
        m = Matrix.Translation(it["pos"]) @ Matrix.Rotation(math.radians(it.get("yaw", 0)), 4, "Z")
        for o in proto[aid]:
            c = bpy.data.objects.new(o.name, o.data)
            sc.collection.objects.link(c)
            c.matrix_world = m
            objs.append(c)
        placed.append((it, m))
    bpy.context.view_layer.update()
    tree = bvh(objs)
    results = []
    for it, m in placed:
        for path in specs[it["id"]].get("walkPaths", []):
            if path["kind"] == "clearance":
                continue
            ok, msgs = check_path(tree, path, m, it["name"])
            results.append((it["name"], path["name"], ok, msgs))
    return results


# ------------------------------------------------------------------ self test
def _box(x0, y0, z0, x1, y1, z1, name="b"):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((x0 if v.co.x < 0 else x1, y0 if v.co.y < 0 else y1, z0 if v.co.z < 0 else z1))
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def _stair(rises, missing=(), ceilings=(), xf=Matrix.Identity(4)):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    z = 0.0
    for k, r in enumerate(rises):
        z += r
        if k in missing:
            continue
        _box(-5, 2 * k, z - 2.4, 5, 2 * k + 2, z, f"step{k}")
    for i, c in enumerate(ceilings):
        _box(-6, 4, c, 6, 12, c + 0.5, f"ceiling{i}")
    for o in bpy.context.scene.objects:
        o.matrix_world = xf
    bpy.context.view_layer.update()
    return bvh(bpy.context.scene.objects)


def self_test():
    path = {"name": "stair", "kind": "stair", "points": [[0, 0.1], [0, 15.9]], "widthStuds": 10, "maxRise": 1.0, "steps": 8, "z0": 1.0}
    moved = Matrix.Translation((120, -45, 32)) @ Matrix.Rotation(math.radians(37), 4, "Z")
    good, same = [1.0] * 8, Matrix.Identity(4)
    # (name, rises, missing treads, ceilings in object order, world matrix of the meshes, world matrix of the path, expected)
    cases = [("good stair", good, (), (), same, same, True),
             ("riser of 1.6", [1.0, 1.0, 1.0, 1.0, 1.6, 1.0, 1.0, 1.0], (), (), same, same, False),
             ("missing tread", good, (5,), (), same, same, False),
             ("low ceiling", good, (), (8.0,), same, same, False),
             ("moved and rotated stair (fails when matrix_world is ignored)", good, (), (), moved, moved, True),
             ("moved stair, path left at the origin", good, (), (), moved, same, False),
             ("moved stair with a riser of 1.6", [1.0, 1.0, 1.0, 1.0, 1.6, 1.0, 1.0, 1.0], (), (), moved, moved, False),
             ("moved stair with a low ceiling in a later object than the high one", good, (), (30.0, 8.0), moved, moved, False)]
    bad = 0
    for name, rises, missing, ceilings, mesh_xf, path_xf, expect_ok in cases:
        tree = _stair(rises, missing, ceilings, mesh_xf)
        ok, msgs = check_path(tree, path, path_xf, name)
        verdict = "as expected" if ok == expect_ok else "WRONG"
        print(f"self-test {name}: walk check says {'OK' if ok else 'FAIL'} ({verdict}) {msgs[:2]}")
        bad += ok != expect_ok
    # both ceilings in reach of the ray, the LOW one in the later object: up() must return the nearest hit
    tree = _stair(good, (), (9.0, 8.0))
    h = up(tree, 0, 5, 3.05, HEAD + 1)
    near = h is not None and abs(h - 4.95) < 0.01
    print(f"self-test nearest ceiling wins, low one in the later object: {h} ({'as expected' if near else 'WRONG'})")
    bad += not near
    if bad:
        print("SELF-TEST FAILED: the walk check did not behave as expected")
        raise SystemExit(1)
    print("SELF-TEST OK: the good stairs pass (also moved and rotated), all broken stairs are rejected")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--self-test" in argv:
        self_test()
        return
    ids = sorted(p.stem for p in (REPO / "assets" / "specs").glob("env-elfland-*.json"))
    if "--only" in argv:
        ids = [i if i.startswith("env-elfland-") else "env-elfland-" + i for i in argv[argv.index("--only") + 1].split(",")]
    failed = 0
    checked = 0
    for aid in ids:
        r = check_module(aid)
        if r is None:
            continue
        checked += 1
        print(f"{'OK  ' if r[0] else 'FAIL'} {aid}")
        for m in r[1]:
            print("     ", m)
        failed += not r[0]
    if "--layout" in argv:
        res = check_layout(argv[argv.index("--layout") + 1])
        for name, pname, ok, msgs in res:
            checked += 1
            print(f"{'OK  ' if ok else 'FAIL'} layout {name} / {pname}")
            for m in msgs:
                print("     ", m)
            failed += not ok
    print(f"walk check: {checked} walk paths checked, {failed} failed")
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
