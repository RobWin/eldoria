"""Gate cliffs ENV-710..715: placement tests, renders and export (Blender headless).

  mise exec -- blender --background --factory-startup --disable-autoexec \
    --python tools/gen/robelior_cliff_scene.py -- test | render <outdir> | export <upload dir>

The placements (module, position, yaw) and the scene around the gate (grey boxes) are read from
assets/placements/robelior-gate-cliffs.json, the same file tests/robelior-gate-cliffs.test.mjs reads.
Roblox (x, y, z) = Blender (x, -z, y) in studs; yaw about Y = rotation about Blender Z.
Everything is measured on the visual meshes and the collision boxes in Blender; nothing here is a Roblox walk test.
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

sys.path.insert(0, str(Path(__file__).resolve().parent))
import robelior_cliff_kit as CK  # noqa: E402
import robelior_rock as RR  # noqa: E402
import robelior_rock_preview as PV  # noqa: E402

S = RR.S
REPO = RR.REPO
PLACEMENTS = REPO / "assets/placements/robelior-gate-cliffs.json"
EPS = 0.02
FAILS = []


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        FAILS.append(msg)


def rb(p):
    """Roblox -> Blender studs."""
    return Vector((p[0], -p[2], p[1]))


def load():
    pl = json.loads(PLACEMENTS.read_text(encoding="utf-8"))
    mods = {e[1]: RR.build_module(e) for e in RR.MODULES if e[1] in CK.KEYS or e[1].startswith("snow_ridge_")}
    return pl, mods


def world_xf(p):
    return Matrix.Translation(rb(p["position"])) @ Matrix.Rotation(math.radians(p["yaw"]), 4, "Z")


def world_mesh(m, p):
    xf = world_xf(p)
    V, T = [], []
    for part in m.parts.values():
        base = len(V)
        V += [xf @ v for v in part.V]
        T += [tuple(base + i for i in t) for t in part.T]
    return V, T


def world_boxes(m, p):
    xf = world_xf(p)
    out = []
    for n, pts, _k in m.proxies:
        w = [xf @ q for q in pts]
        out.append((n, Vector((min(v.x for v in w), min(v.y for v in w), min(v.z for v in w))), Vector((max(v.x for v in w), max(v.y for v in w), max(v.z for v in w)))))
    return out


def box_tris(lo, hi):
    c = [Vector((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z, hi.z)]
    f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    return c, [t for q in f for t in ((q[0], q[1], q[2]), (q[0], q[2], q[3]))]


def to_roblox(v):
    return (v.x, v.z, -v.y)


def inside_box(p, lo, hi, tol=0.0):
    return all(lo[i] + tol < p[i] < hi[i] - tol for i in range(3))


def run_tests():
    pl, mods = load()
    items = [(mods[p["module"]], p) for p in pl["placements"]]
    for key, spec in pl["modules"].items():
        m = mods[key]
        check(m.id == spec["id"], f"{key}: id {m.id}")
        check(all(abs(m.size[i] - spec["size"][i]) < 0.05 for i in range(3)) and all(v < 64 for v in m.size), f"{key}: size {[round(v, 2) for v in m.size]} = {spec['size']} (< 64)")
        check(m.size.x < 64 and m.size.y < 64 and m.size.z < 64, f"{key}: every axis < 64")
    # keep-free boxes: visual vertices and collision boxes
    for kf in pl["keepFree"]:
        lo, hi = kf["lo"], kf["hi"]
        bad = 0
        for m, p in items:
            V, _T = world_mesh(m, p)
            bad += sum(1 for v in V if inside_box(to_roblox(v), lo, hi, EPS))
            for _n, a, b in world_boxes(m, p):
                ra, rb2 = to_roblox(a), to_roblox(b)
                l2, h2 = [min(ra[i], rb2[i]) for i in range(3)], [max(ra[i], rb2[i]) for i in range(3)]
                bad += all(l2[i] < hi[i] - EPS and h2[i] > lo[i] + EPS for i in range(3))
        check(bad == 0, f"keep free: {kf['name']} ({bad} vertices/boxes inside)")
    # visual and collision BVH of all rock
    verts, tris, cverts, ctris, owner, cowner = [], [], [], [], [], []
    for i, (m, p) in enumerate(items):
        V, T = world_mesh(m, p)
        b = len(verts)
        verts += V
        tris += [tuple(b + k for k in t) for t in T]
        owner += [i] * len(T)
        for _n, lo, hi in world_boxes(m, p):
            c, t = box_tris(lo, hi)
            b2 = len(cverts)
            cverts += c
            ctris += [tuple(b2 + k for k in q) for q in t]
            cowner += [i] * len(t)
    bv = BVHTree.FromPolygons([tuple(v) for v in verts], tris)
    cb = BVHTree.FromPolygons([tuple(v) for v in cverts], ctris)
    cam = pl["camera"]
    co = rb(cam["position"])
    wall = pl["scene"]["castleWall"]
    ys = [wall["visibleY"][0] + 3 * i for i in range(5)] + [36]
    zs = [wall["visibleZ"][0] + 5 * i for i in range(15)]
    pts = sorted({(round(y, 2), round(z, 2)) for y in ys for z in zs} | {(24, -100)})
    blocked, worst = [], 1e9
    for y, z in pts:
        t = rb((wall["hi"][0], y, z))                        # the wall face towards the camera
        d = (t - co)
        dist = d.length
        for tree, nm in ((bv, "rock"), (cb, "collision")):
            h = tree.ray_cast(co, d.normalized(), dist - 0.05)
            if h[0] is not None:
                blocked.append((nm, y, z, round(h[3], 1)))
        # clearance: distance of the ray from the rock (nearest point) for the report
        n = bv.find_nearest(co + d * 0.0)
        worst = min(worst, 0)
    check(not blocked, f"castle wall x {wall['hi'][0]}, {len(pts)} rays camera -> wall z {zs[0]}..{zs[-1]} y {ys[0]}..{ys[-1]} incl. corner z -100 y 24: {len(blocked)} occluded {blocked[:4]}")
    # support / gap: no floating module
    gate = pl["scene"]["gate"]
    gt = pl["scene"]["groundTop"]
    for i, (m, p) in enumerate(items):
        pos = p["position"]
        if pos[1] <= gt + EPS:
            check(pos[1] >= -gt - EPS, f"{m.key} at {pos}: base y {pos[1]} on or sunk into the ground (top {gt})")
            continue
        V, _T = world_mesh(m, p)
        zmin = min(v.z for v in V)
        base = [v for v in V if v.z < zmin + 0.35]
        others = [(j, q) for j, q in enumerate(items) if j != i]
        sup = 0
        for v in base:
            r = to_roblox(v)
            ok = False
            if gate["lo"][0] + 0.5 < r[0] < gate["hi"][0] - 0.5 and gate["lo"][2] + 0.5 < r[2] < gate["hi"][2] - 0.5 and gate["hi"][1] - 3 < r[1] < gate["hi"][1] + 3:
                ok = True
            for j, (mj, pj) in others:
                for _n, lo, hi in world_boxes(mj, pj):
                    if inside_box(v - Vector((0, 0, 0.4)), lo, hi):
                        ok = True
            if not ok:
                cen = rb(pos)
                inw = Vector((cen.x - v.x, cen.y - v.y, 0.0))
                inw = inw.normalized() * 0.5 if inw.length > 0.6 else Vector()
                top = Vector((v.x + inw.x, v.y + inw.y, v.z + 4.0))
                h = bv.ray_cast(top, Vector((0, 0, -1)), 7.0)
                # the first hit may be the own mesh: look at hits on other modules only
                for _ in range(6):
                    if h[0] is None:
                        break
                    if owner[h[2]] != i and zmin - 3.0 <= h[0].z <= zmin + 4.0:
                        ok = True
                        break
                    h = bv.ray_cast(h[0] + Vector((0, 0, -0.01)), Vector((0, 0, -1)), 7.0 - (top.z - h[0].z))
            sup += ok
            if not ok:
                print('  unsupported', m.key, [round(c, 1) for c in r])
        frac = sup / len(base)
        need = p.get("supportMin", 0.9)
        check(frac >= need, f"{m.key} at {pos}: {sup}/{len(base)} underside vertices rest on the gate or another module ({frac:.2f} >= {need})")
    tris_total = {m.key: sum(m.tris.values()) for m, _p in items}
    print("TRIS", tris_total)
    print("TESTS", "FAILED" if FAILS else "OK")
    return 1 if FAILS else 0


# ------------------------------------------------------------------ renders
def gbox(sc, lo, hi, colour, name="box"):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    c, d = [(lo[i] + hi[i]) / 2 for i in range(3)], [hi[i] - lo[i] for i in range(3)]
    for v in bm.verts:
        v.co = rb((c[0] + v.co.x * d[0], c[1] + v.co.z * d[1], c[2] - v.co.y * d[2])) * S
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*RR.C.rgb(colour), 1)
    mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.9
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    sc.collection.objects.link(ob)
    me.shade_flat()
    return ob


def scene_for(pl, mods, size):
    sc, co = PV.new_scene(*size)
    PV.ground(sc, 900, "#DDE5F0", pl["scene"]["groundTop"] * S)
    s = pl["scene"]
    g = s["gate"]
    o = g["opening"]
    grey = "#9AA0AC"
    gbox(sc, g["lo"], [o["lo"][0], g["hi"][1], g["hi"][2]], grey, "gate L")
    gbox(sc, [o["hi"][0], g["lo"][1], g["lo"][2]], g["hi"], grey, "gate R")
    gbox(sc, [o["lo"][0], o["hi"][1], g["lo"][2]], [o["hi"][0], g["hi"][1], g["hi"][2]], grey, "gate lintel")
    gbox(sc, s["road"]["lo"], s["road"]["hi"], "#8D8F96", "road")
    for i, st in enumerate(s["statues"]):
        gbox(sc, st["lo"], st["hi"], "#B4B6BE", f"statue {i}")
    gbox(sc, s["river"]["lo"], s["river"]["hi"], "#3A8FD8", "river")
    gbox(sc, s["castleWall"]["lo"], s["castleWall"]["hi"], "#7C8394", "castle wall")
    for p in pl["placements"]:
        PV.place(sc, mods[p["module"]], rb(p["position"]), p["yaw"])
    for key, pos, yaw, sc_f in COMPARE:                # snow ridge modules ENV-706..709 behind and beside the gate, for the colour comparison (renders only)
        for ob in PV.place(sc, mods[key], rb(pos), yaw) or []:
            ob.scale = (sc_f, sc_f, sc_f)
    return sc, co


def look(co, pos, target, fov=None, lens=None):
    co.location = rb(pos) * S
    d = (rb(target) - rb(pos)).normalized()
    co.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    co.data.clip_start, co.data.clip_end = 0.1, 4000
    if fov:
        co.data.sensor_fit = "VERTICAL"
        co.data.angle_y = math.radians(fov)
    else:
        co.data.lens = lens


COMPARE = [("snow_ridge_straight_a", (-60, 3, -205), 0, 2.2), ("snow_ridge_straight_b", (55, 3, -205), 0, 1.8),
           ("snow_ridge_bend", (140, 3, -110), 90, 1.6), ("snow_ridge_pass_flank", (-140, 3, -140), 90, 2.5)]
VIEWS = {
    "game-camera": ((12, 15, 24), (-12, 14, -60), 60, (1600, 900)),
    "game-camera-high": ((12, 40, 60), (6, 45, -76), 60, (1600, 900)),
    "side": ((300, 60, -76), (0, 50, -76), 30, (1280, 800)),
    "wide": ((90, 90, 110), (6, 45, -110), 55, (1600, 900)),
    "rear": ((6, 70, -330), (6, 58, -76), 36, (1280, 800)),
    "three-quarter": ((130, 80, 60), (6, 50, -76), 45, (1280, 800)),
}


def run_render(outdir, only=None):
    pl, mods = load()
    for name, (pos, tgt, fov, size) in VIEWS.items():
        if only and name not in only:
            continue
        sc, co = scene_for(pl, mods, size)
        look(co, pos, tgt, fov)
        PV.render(sc, Path(outdir) / f"{name}.png")
        print("RENDERED", name)


def build_assets(mods):
    """Library of the six modules (same structure as robelior_rock.run) for the .blend and the GLB export."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = RR.C.new_library()
    col_coll = bpy.data.collections.new("robelior-gate-cliffs | collision")
    bpy.context.scene.collection.children.link(col_coll)
    out = []
    for i, key in enumerate(CK.KEYS):
        m = mods[key]
        loc = Vector((i * 20.0, 0.0, 0.0))
        a = RR.C.begin_asset(lib, m.id, m.name, kind="ENV", location=loc, origin="ground", max_tris=RR.TRI_LIMIT_MESH * 2, solid=True, props={
            "eldoria_world": "robelior", "provenance": "procedural",
            "unit_scale": "authored in studs, stored in metres (1 unit = 1 m); GLB export scaled by 1/0.28 (1 unit = 1 stud)",
            "roblox_import": "GLB at stud scale, vertex colours (COLOR_0), static, anchored; use the collision GLB", "eldoria_seed": f"random.Random(crc32('{RR.KIT}:{m.key}'))"})
        visual = RR.make_objects(m, a.collection, a.root)
        a.objects += visual
        cobjs = []
        for nm, pts, kind in m.proxies:
            me = RR.hull_mesh_from_points(f"COL {m.name} {nm}", pts)
            me.transform(Matrix.Translation(loc))
            c = bpy.data.objects.new(me.name, me)
            col_coll.objects.link(c)
            c.hide_render = True
            c.display_type = "WIRE"
            c["eldoria_collision_for"] = m.id
            cobjs.append(c)
        out.append((m, a, visual, cobjs))
    col_coll.hide_render = True
    bpy.context.view_layer.update()
    return lib, out


def export(updir):
    pl, mods = load()
    lib, assets = build_assets(mods)
    up = Path(updir)
    up.mkdir(parents=True, exist_ok=True)
    rep, qa = {}, []
    for m, a, visual, cobjs in assets:
        q = RR.C.check_asset(a.collection)
        qa.append(q)
        vp, cp = up / f"{m.id}-{m.key}-gate-cliffs-v3.glb", up / f"{m.id}-{m.key}-gate-cliffs-v3-collision.glb"
        for f in (vp, cp):
            if f.exists():
                raise SystemExit(f"refusing to overwrite {f}")
        v = RR.export_glb(m, a.root, visual, vp)
        c = RR.export_collision_glb(m, a.root, cobjs, cp, visual_bounds=None)
        assert v["with_COLOR_0"] == v["primitives"], f"{m.id}: vertex colours lost"
        rep[m.id] = {"visual": vp.name, "collision": cp.name, "tris": sum(m.tris.values()), "meshes": m.tris, "extent": [round(x, 2) for x in m.size], "qa_ok": q["ok"], "qa": q["issues"]}
    print(json.dumps(rep, indent=1))
    blend = REPO / "assets/source/eldoria-robelior-gate-cliffs.blend"
    if blend.exists():
        blend.unlink()
    RR.C.save_blend(blend)
    spec = {
        "kit": "robelior-gate-cliffs", "version": 1, "source": "assets/source/eldoria-robelior-gate-cliffs.blend", "generator": "tools/gen/robelior_cliff_kit.py (modules, registered in robelior_rock.py), tools/gen/robelior_cliff_scene.py (tests, renders, export)",
        "validator": "tools/gen/validate_kit.py", "libraryCollection": RR.C.LIBRARY_COLLECTION, "rootPrefix": RR.C.ROOT_PREFIX, "provenance": "procedural",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "units": "1 Blender unit = 1 m, Z up, front -Y; the saved .blend is in metres, GLB exports are scaled by 1/0.28 (1 GLB unit = 1 stud)",
        "placements": "assets/placements/robelior-gate-cliffs.json",
        "approval": "candidate: built 2026-12-29, renders reviewed by agent only; uploaded 2026-12-29 (v3 current, v2 superseded; ids in assets/catalog/roblox-ridge-asset-ids.md); visuals placed only in a local test scene, collision not placed, not walk-tested",
        "assets": [{
            "id": m.id, "kind": "ENV", "name": m.name, "category": "environment", "status": "new-v1", "owner": "robelior (tools/gen/robelior_cliff_kit.py)", "provenance": "procedural",
            "budget": "module with up to 3000 triangles per mesh", "origin": "ground", "grid": f"nominal {m.nominal[0]}x{m.nominal[1]}x{m.nominal[2]} studs, exact; measured {', '.join(str(round(x, 2)) for x in m.size)} studs",
            "maxTriangles": 6000, "triangles": sum(m.tris.values()), "materials": len(q["materials"]), "meshes": dict(m.tris), "collisionProxies": len(m.proxies),
            "dimensions": [round(x * S, 3) for x in m.size], "dimensionsStuds": [round(x, 2) for x in m.size], "xyTol": round(0.02 * S * max(m.size[0], m.size[1]), 3), "notes": m.summary,
            "collision": {"export": "visual and collision GLB (boxes), also proxy boxes in the .blend collection 'robelior-gate-cliffs | collision'", "note": "proxies: " + RR._proxy_summary(m)},
        } for (m, _a, _v, _c), q in zip(assets, qa)],
    }
    (REPO / "assets/specs/robelior-gate-cliffs.json").write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    side = REPO / "assets/catalog/models"
    for m, _a, _v, _c in assets:
        f = side / f"{m.id}.json"
        # Roblox ids and the upload status are recorded by hand (assets/catalog/roblox-ridge-asset-ids.md): keep them, never reset to "not uploaded".
        old = json.loads(f.read_text(encoding="utf-8")) if f.exists() else {}
        ids = old.get("ids", [])
        tail = (" Uploaded 2026-12-29 as v3 (current, Approved, rock colour matched to ENV-706..709) and v2 (superseded; v1 was never uploaded). Placed in a local test scene, not a published place; 2026-12-29 local, uncommitted scene screenshots tor-szene-v11 / tor-szene-v11-weit showed rock colour matching the neighbouring rock and the owner accepted the shown scene look (not an approval of single assets, collision or production); modules not checked one by one; collision not placed; not walk-tested. Set MeshPart.Color to white."
                if ids else " Not imported into Studio, not uploaded, not placed, not walk-tested in Roblox.")
        sc = {"id": m.id, "summary": m.summary, "category": m.category, "realms": [], "tags": ["robelior"] + m.tags, "ids": ids, "placement": m.placement,
              "notes": m.built_note + " Collision: " + _proxy_summary(m) + " (boxes). Placements of the whole gate: assets/placements/robelior-gate-cliffs.json. "
              "Colours match the snow ridge modules ENV-706..709 (v3)." + tail}
        f.write_text(json.dumps(sc, indent=2) + "\n", encoding="utf-8")


def _proxy_summary(m):
    return RR._proxy_summary(m)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    mode = argv[0] if argv else "test"
    if mode == "test":
        sys.exit(run_tests())
    if mode == "render":
        run_render(argv[1], argv[2:] or None)
    elif mode == "export":
        export(argv[1])
    else:
        raise SystemExit("usage: test | render <outdir> [view ...] | export <dir>")


if __name__ == "__main__":
    main()
