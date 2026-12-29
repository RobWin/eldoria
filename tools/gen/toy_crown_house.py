"""Toy crown house kit (env-toycrown-house-*): 16 structure modules and 16 furniture pieces for enterable Crownguard (human) houses, blocky low-poly in the style of the toy dwarf landscape kit (its mesh helpers are reused).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_crown_house.py -- [--only key,key] [--list] [--json-only] [--no-checks]
  mise exec -- node tools/scrub-blend-paths.mjs assets/source/env-toycrown-house-*.blend
  mise exec -- node tools/assets.mjs prepare env-toycrown-house-<key>
  mise exec -- blender ... --python tools/gen/toy_crown_house_render.py          (previews outside the repo)

Single source of sizes, colliders and house plans: tools/gen/toy_crown_house_layout.py (pure). This file builds the meshes, checks them against those colliders per house
(every storey, every doorway, every leaf sweep, prisms included) and writes assets/source/<id>.blend, assets/specs/<id>.json and assets/catalog/models/<id>.json.
Meshes: <id> (solid), <id>_Neon (glow), <id>_Glass (see-through window pane, pale tint, alpha about 0.4), Leaf* (door leaves, lids, drawers; origin at the hinge, child empty "Hinge"; docs/OPENABLES.md). Units 1 = 1 stud, z up, front = -Y.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_crown_house_furn as F  # noqa: E402
import toy_crown_house_geo as G  # noqa: E402
import toy_crown_house_layout as LAY  # noqa: E402

tn, L = G.tn, G.L
REPO = tn.REPO
NEON = "Toy | neon colour"
GLASS = "Toy | glass tint"
LICENCE = "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed"
SHEETS = "buildings-human.webp"

BUILD = {
    "wall-stone": lambda r: G.build_wall_stone(r), "wall-window": lambda r: G.build_wall_stone(r, window=True), "wall-door": lambda r: G.build_wall_stone(r, door=True),
    "wall-timber": lambda r: G.build_wall_timber(r), "wall-timber-window": lambda r: G.build_wall_timber(r, window=True), "corner-post": G.build_corner_post, "floor": G.build_floor,
    "floor-stairwell": G.build_floor_stairwell, "stair": G.build_stair, "partition": lambda r: G.build_partition(r), "partition-door": lambda r: G.build_partition(r, door=True),
    "door-leaf": G.build_door_leaf, "gable-end": G.build_gable, "roof-slope": G.build_roof, "chimney": G.build_chimney, "porch": G.build_porch, **F.BUILDERS,
}


def build(key):
    return BUILD[key](random.Random(sum(ord(c) * (i + 7) for i, c in enumerate(key))))


def parts(k, aid):
    """[(object name, mesh, hinge or None, role)]"""
    out = []
    if k.body.faces:
        out.append((aid, k.body, None, "visual"))
    if k.neon.faces:
        out.append((aid + "_Neon", k.neon, None, "neon"))
    if k.glass.faces:
        out.append((aid + "_Glass", k.glass, None, "glass"))
    out += [(n, m, h, "leaf") for n, (m, h) in k.leaves.items()]
    return out


def emit(k, aid):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = tn.make_material()
    objs = []
    for name, part, hinge, role in parts(k, aid):
        me = bpy.data.meshes.new(name)
        shift = Vector(hinge or (0, 0, 0))
        bm = bmesh.new()
        for pts, _ in part.faces:
            bm.faces.new([bm.verts.new(q - shift) for q in pts])
        bm.to_mesh(me)
        bm.free()
        attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        flat = [v for _, cols in part.faces for c in cols for v in c]
        assert len(flat) == 4 * len(me.loops), name
        attr.data.foreach_set("color", flat)
        me.color_attributes.active_color = attr
        me.color_attributes.render_color_index = me.color_attributes.find("Col")
        if role == "neon":
            m = mat.copy()
            m.name = NEON
            me.materials.append(m)
        elif role == "glass":
            m = mat.copy()
            m.name = GLASS
            me.materials.append(m)
        else:
            me.materials.append(mat)
        me.shade_flat()
        me.update()
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        o.location = shift
        if role == "leaf":
            e = bpy.data.objects.new("Hinge", None)
            e.empty_display_type = "ARROWS"
            bpy.context.scene.collection.objects.link(e)
            e.parent = o
        objs.append(o)
    return objs


# ------------------------------------------------------------------ mesh versus collider checks (whole houses, every storey, every doorway)
def world_faces(k, pl, which=("body", "neon", "glass")):
    """Faces of a placed kit in the house frame: list of point lists."""
    c, s = round(math.cos(math.radians(pl.yaw))), round(math.sin(math.radians(pl.yaw)))
    M = Matrix(((c, -s, 0, pl.x), (s, c, 0, pl.y), (0, 0, 1, pl.z), (0, 0, 0, 1)))
    out = []
    for w in which:
        out += [[M @ v for v in pts] for pts, _ in getattr(k, w).faces]
    return out, M


def bvh(faces):
    """Tree over the fan-triangulated faces and the face index of every triangle."""
    vs, fs, owner = [], [], []
    for n, pts in enumerate(faces):
        base = len(vs)
        vs += pts
        for i in range(1, len(pts) - 1):
            fs.append((base, base + i, base + i + 1))
            owner.append(n)
    return BVHTree.FromPolygons(vs, fs), owner


def tri_samples(faces, step, zlo, zhi):
    for pts in faces:
        for i in range(1, len(pts) - 1):
            a, b, c = pts[0], pts[i], pts[i + 1]
            if max(a.z, b.z, c.z) < zlo or min(a.z, b.z, c.z) > zhi:
                continue
            n = max(1, math.ceil(max((b - a).length, (c - a).length, (c - b).length) / step))
            for u in range(n + 1):
                for v in range(n + 1 - u):
                    yield a + (b - a) * (u / n) + (c - a) * (v / n)


class Hull:
    def __init__(self, s):
        self.s = s
        self.planes = []
        if s.box:
            return
        bm = bmesh.new()
        for v in s.verts:
            bm.verts.new(v)
        bmesh.ops.convex_hull(bm, input=bm.verts, use_existing_faces=False)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bm.normal_update()
        cen = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
        for f in bm.faces:
            n = f.normal.copy()
            if n.dot(f.calc_center_median() - cen) < 0:
                n = -n
            self.planes.append((n, n.dot(f.calc_center_median())))
        bm.free()

    def dist(self, q):
        if self.s.box:
            lo, hi = self.s.lo(), self.s.hi()
            return math.sqrt(sum(max(0.0, lo[i] - q[i], q[i] - hi[i]) ** 2 for i in range(3)))
        return max(0.0, max(n.dot(q) - d for n, d in self.planes))


def house_checks(h, kits, tol=0.8):
    msg = []
    solids = [s for s in h.solids() if not s.removable]
    hulls = [Hull(s) for s in solids]
    static, leaves, tags = [], [], []
    for ip, pl in enumerate(h.pl):
        k = kits[pl.mod]
        f, M = world_faces(k, pl)
        if pl.mod == "door-leaf":
            leaves.append((pl, k))
            continue
        static += [(pl.mod, p) for p in f]
        tags += [(ip, None)] * len(f)
        for name, (m, hinge) in k.leaves.items():                      # lids, doors and drawers closed
            lf = [[M @ v for v in pts] for pts, _ in m.faces]
            static += [(pl.mod, p) for p in lf]
            tags += [(ip, name)] * len(lf)
    sfaces = [p for _, p in static]
    tree, tri_face = bvh(sfaces)
    # a) solid mesh that an avatar can touch must be within tol of a collider, over the full height of both storeys (roof and chimney excluded)
    worst = {}
    for mod in sorted({m for m, _ in static}):
        if mod in ("roof-slope", "chimney"):
            continue
        reach = [p for m, p in static if m == mod]
        for q in (v for lo_, hi_ in ((0.7, LAY.STOREY), (LAY.STOREY + 0.7, 2 * LAY.STOREY)) for v in tri_samples(reach, 1.2, lo_, hi_) if lo_ <= v.z <= hi_):
            if mod == "porch" and q.z >= LAY.ORC_H + 1.0 and any(abs(q.x - pp.x) < 7.0 and -7.5 < q.y - pp.y < -3.4 for pp in h.pl if pp.mod == "porch"):
                continue                                                   # the porch banners and lanterns hang under the pent roof from z 9.0 up, above the tallest avatar (8.0): no collider by design
            d = min((hl.dist(q) for hl in hulls if hl.s.zspan()[0] - tol < q.z < hl.s.zspan()[1] + tol), default=9.9)
            if d > tol and d > worst.get(mod, (0,))[0]:
                worst[mod] = (d, tuple(round(v, 1) for v in q))
    msg += [f"{h.key}: {m} mesh {d:.2f} away from every collider at {at}" for m, (d, at) in worst.items()]
    # b) a collider face that nothing draws near it is an invisible wall
    for s, hl in zip(solids, hulls):
        if s.kind == "rail" and s.owner.mod in ("stair",):
            continue
        lo, hi = s.lo(), s.hi()
        pts = []
        for ax in range(3):
            for sg in (lo, hi):
                u, v = [i for i in range(3) if i != ax]
                for i in (0.15, 0.5, 0.85):
                    for j in (0.15, 0.5, 0.85):
                        q = [0, 0, 0]
                        q[ax], q[u], q[v] = sg[ax], lo[u] + (hi[u] - lo[u]) * i, lo[v] + (hi[v] - lo[v]) * j
                        pts.append((ax, Vector(q)))
        by_face = {}
        for ax, q in pts:
            if hl.dist(q) > 0.05:
                continue
            if s.box is False and any(n.dot(q) - d > 0.05 for n, d in hl.planes):
                continue
            near = tree.find_nearest(q)
            dd = near[3] if near and near[3] is not None else 99.0
            by_face.setdefault((ax, round(q[ax], 2)), []).append(dd)
        if s.kind in ("floor", "wall", "post", "furn", "stair", "roof") and by_face and all(min(v) > 1.4 for v in by_face.values()):
            msg.append(f"{h.key}: collider {s.owner.mod} {s.name} at ({s.owner.x:g}, {s.owner.y:g}) has no mesh within 1.4 on any face")
    # c) every doorway free of mesh
    for pl in h.pl:
        if pl.mod in ("wall-door", "partition-door"):
            half = LAY.DOOR_W / 2 - 0.04
            for q in tri_samples(sfaces, 0.5, pl.z + LAY.FLOOR + 0.12, pl.z + LAY.FLOOR + LAY.DOOR_H - 0.4):
                lx, ly = LAY._rot(q.x - pl.x, q.y - pl.y, -pl.yaw)
                if abs(lx) < half and abs(ly) < LAY.DOOR_DEPTH and pl.z + LAY.FLOOR + 0.12 < q.z < pl.z + LAY.FLOOR + LAY.DOOR_H - 0.4:
                    msg.append(f"{h.key}: doorway {pl.mod} at ({pl.x:g}, {pl.y:g}) has mesh at {tuple(round(v, 2) for v in q)}")
                    break
    # d) leaf sweep against all static mesh
    for pl, k in leaves:
        m, hinge = k.leaves["Leaf"]
        vs, fs = [], []
        for pts, _ in m.faces:
            if all(math.hypot(v.x, v.y) > 0.3 for v in pts):
                fs.append(tuple(range(len(vs), len(vs) + len(pts))))
                vs += list(pts)
        side = -1 if pl.yaw % 360 in (0, 90, 180, 270) and "L" in pl.tag.split()[1] else 1
        for ang in range(0, 91, 5):
            c, s_ = round(math.cos(math.radians(pl.yaw))), round(math.sin(math.radians(pl.yaw)))
            sg = 1 if pl.tag.startswith("leaf L") else -1
            Mw = Matrix(((c, -s_, 0, pl.x), (s_, c, 0, pl.y), (0, 0, 1, pl.z), (0, 0, 0, 1))) @ Matrix.Rotation(math.radians(sg * ang), 4, "Z")
            hit = tree.overlap(BVHTree.FromPolygons([Mw @ v for v in vs], fs))
            if hit:
                msg.append(f"{h.key}: {pl.tag} at ({pl.x:g}, {pl.y:g}) cuts mesh at {ang} degrees ({len(hit)} pairs)")
                break
    # e) every Leaf* of every piece (lids, cupboard doors, drawers): opening moves it up or to the front, and its whole sweep is free of everything
    #    except the faces of its own body that it already intersects when closed (cupboard leaves and the chest lock sit inside their body)
    for ip, pl in enumerate(h.pl):
        mod = LAY.MODS[pl.mod]
        if pl.mod == "door-leaf" or not mod.leaves:
            continue
        k = kits[pl.mod]
        _, M = world_faces(k, pl)
        for lm in mod.leaves:
            mesh, hinge = k.leaves[lm["name"]]
            hv = Vector(hinge)
            if (hv - Vector(lm["hinge"])).length > 1e-6:
                msg.append(f"{h.key}: {pl.mod} {lm['name']} hinge {tuple(hinge)} differs from the layout {tuple(lm['hinge'])}")
                continue
            local = [[Vector(v) for v in pts] for pts, _ in mesh.faces]
            vs, fs = [], []
            for pts in local:
                fs.append(tuple(range(len(vs), len(vs) + len(pts))))
                vs += pts

            def pose(t, lm=lm, hv=hv):
                if lm.get("slide"):
                    return Matrix.Translation(Vector({"x": (1, 0, 0), "y": (0, 1, 0), "z": (0, 0, 1)}[lm["axis"]]) * (lm["sign"] * lm["slide"] * t))
                return Matrix.Translation(hv) @ Matrix.Rotation(math.radians(lm["sign"] * lm["openAngle"] * t), 4, lm["axis"].upper()) @ Matrix.Translation(-hv)
            cen = sum((v for v in vs), Vector()) / len(vs)
            half = [max((max(v[i] for v in vs) - min(v[i] for v in vs)) / 2, 0.25) for i in range(3)]
            shrink = [max(0.0, 1.0 - 0.05 / hf) for hf in half]            # the swept copy is 0.05 stud smaller per side: hinge edges and coplanar contact are not collisions
            svs = [cen + Vector(((v[i] - cen[i]) * shrink[i] for i in range(3))) for v in vs]
            c1 = pose(1.0) @ cen
            if not (c1.z - cen.z > 0.5 or cen.y - c1.y > 0.5):
                msg.append(f"{h.key}: {pl.mod} {lm['name']} at ({pl.x:g}, {pl.y:g}) opens the wrong way: centroid moves {tuple(round(x, 2) for x in (c1 - cen))} (needs up or to the front, -Y)")
                continue
            own = {i for i, t in enumerate(tags) if t[0] == ip and t[1] is None}
            own_closed = set()
            for step in range(0, 21):
                t = step / 20
                T = M @ pose(t)
                lt = BVHTree.FromPolygons([T @ v for v in svs], fs)
                hit = {tri_face[a] for a, b in tree.overlap(lt) if tags[tri_face[a]] != (ip, lm["name"])}
                if step == 0:
                    own_closed = hit & own
                bad_hits = hit - own_closed
                if bad_hits:
                    who = sorted({(static[b][0], b) for b in bad_hits})[0]
                    cf = sum(sfaces[who[1]], Vector()) / len(sfaces[who[1]])
                    msg.append(f"{h.key}: {pl.mod} {lm['name']} at ({pl.x:g}, {pl.y:g}) cuts {who[0]} mesh near ({cf.x:.1f}, {cf.y:.1f}, {cf.z:.1f}) at {round(t * 100)} percent of its opening ({len(bad_hits)} faces)")
                    break
    return msg


# ------------------------------------------------------------------ spec and sidecar
def spec_for(key, mod, k, objs):
    aid = mod.id
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    modules = []
    for o, (name, part, hinge, role) in zip(objs, parts(k, aid)):
        a, b = tn.bounds(o)
        lo, hi = Vector(map(min, lo, a)), Vector(map(max, hi, b))
        n = part.tris()
        if n > LAY.MAX_TRIS:
            raise SystemExit(f"{name}: {n} triangles exceed {LAY.MAX_TRIS}")
        modules.append({"name": name, "role": {"visual": "visual", "neon": "neon", "glass": "glass", "leaf": "leaf"}[role], "triangles": n, "materials": [{"neon": NEON, "glass": GLASS}.get(role, tn.MATERIAL)],
                        "extentStuds": [round(b[i] - a[i], 3) for i in range(3)],
                        "note": {"visual": "static mesh, origin of the asset", "neon": "glowing parts: set the Neon material in Studio", "glass": "see-through window pane: pale tint #AACDE1 in COLOR_0, intended alpha about 0.4 (Transparency 0.6); intended Roblox material SmoothPlastic, NOT Glass, so that things behind stay visible; CanCollide false; no light of its own (warm light inside comes from lamps or fire placed later); the wall collider is solid, so it also blocks shots through the window", "leaf": f"origin and child empty Hinge at {list(hinge or ())}; closed position"}[role]})
    dims = [round(hi[i] - lo[i], 3) for i in range(3)]
    if max(dims) >= LAY.MAX_DIM:
        raise SystemExit(f"{aid}: extent {dims}")
    is_furn = key in LAY.FURNI
    leaves = [{**lm, "mesh": lm["name"], "hingeStuds": lm["hinge"]} for lm in mod.leaves]
    fit = {"grid": "12 stud bays between wall centre lines, storey height 14, floor boards 0.6 above the storey origin; plan and rules: docs/TOY-CROWN-HOUSE-KIT.md", "kind": "furniture" if is_furn else "structure",
           "doorClear": {"width": LAY.DOOR_W, "height": LAY.DOOR_H, "fromZ": LAY.FLOOR}, "layout": "tools/gen/toy_crown_house_layout.py"}
    if leaves:
        fit["leaves"] = leaves
    if mod.search:
        d = mod.size[1]
        fit["search"] = {**mod.search, "standCellFront": [0.0, -(d / 2 + 1.4)], "note": "a free standing cell lies in front of it in every house (layout check)"}
    if key in ("wall-door", "partition-door"):
        fit["doors"] = {"collisionProxy": "COL doors", "leafModule": LAY.PREFIX + "door-leaf", "hingesStuds": [[-LAY.HINGE_X, 0.0, LAY.FLOOR + 0.05], [LAY.HINGE_X, 0.0, LAY.FLOOR + 0.05]], "leafYaw": [0, 180],
                        "openDeg": 90, "swing": "towards +Y of the module; the right leaf is turned by 180 degrees and uses HingeSign -1"}
    if key == "stair":
        fit["stair"] = {**LAY.STAIR, "lengthStuds": LAY.STAIR_LEN, "rampX": [LAY.RAMP_X0, LAY.RAMP_X1], "colliderSurface": "line half a step above the lower line through the tread noses"}
    if key == "floor-stairwell":
        fit["stairwell"] = {"holeX": [LAY.HX0, LAY.HX1], "holeY": [LAY.STAIR["y0"], LAY.STAIR["y1"]], "railHeight": LAY.RAIL_H, "basis": "head clearance of 8 studs (tallest race) under the floor above"}
    return {
        "id": aid, "category": "environment", "subcategory": "house-furniture" if is_furn else "house-structure", "realm": "human", "description": mod.summary,
        "maxTriangles": LAY.MAX_TRIS * len(modules), "maxTrianglesPerMesh": LAY.MAX_TRIS, "budgetBasis": "at most 3000 triangles per mesh; larger assets are split into meshes with one common origin",
        "dimensions": dims, "boundsStuds": {"min": [round(v, 3) for v in lo], "max": [round(v, 3) for v in hi]},
        "units": "studs (1 Blender unit = 1 stud; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer reads 1 file unit as 1 stud.", "scale": {"authoredIn": "studs", "scaledByOnSave": 1.0},
        "pivot": "floor point under the middle of the piece (x = 0, y = 0, z = 0); front = -Y" if is_furn else "bottom centre of the module on the wall or grid line (x = 0, y = 0, z = 0); outside = -Y",
        "front": "-Y in Blender (+Z in glTF); static geometry, anchored", "streaming": "extent < 64 studs (checked at generation)",
        "fit": fit, "modules": modules, "collision": {"export": None, "proxies": [s.proxy() for s in mod.solids], "note": "boxes and convex prisms from tools/gen/toy_crown_house_layout.py (single source); proxies are to be built in Studio, no collision GLB is exported"},
        "lights": [], "materials": sorted({m for q in modules for m in q["materials"]}),
        "textures": {"convention": "none: white material, colour as the vertex attribute Col (sRGB, written as COLOR_0)", "vertexColour": "Col (corner domain): palette colour x baked light from the face normal x block tint",
                     "alpha": "none", "provenance": f"procedural: {LAY.GEN}; the private design sheets ({SHEETS}) were looked at only, nothing traced, copied or embedded",
                     "license": LICENCE, "studioStatus": "not uploaded; vertex-colour use in Studio unverified"},
        "source": f"assets/source/{aid}.blend", "generator": LAY.GEN, "provenance": "procedural (generated from code; no third-party meshes or textures)", "license": LICENCE,
        "reuseDecision": "geometry helpers and the vertex-colour technique of toy_dwarf_landscape.py and toy_common.py are imported; no external asset or dependency",
        "approval": "preview candidate - not imported, not uploaded, not checked in Roblox Studio", "notes": "Own 12-stud grid; coexists with the uploaded 8-stud env-crownhouse-* kit, which stays untouched.",
    }


def sidecar_for(mod, k):
    place = {"ground": mod.place.get("ground", "flat floor"), "maxSlopeDeg": mod.place.get("maxSlopeDeg", 2), "clearanceStuds": 0,
             "goesWith": [LAY.PREFIX + w for w in (mod.with_ or ["wall-stone", "floor", "roof-slope"] if mod.cat == "structure" else mod.with_ or ["wall-stone", "floor"])]}
    return {"id": mod.id, "summary": mod.summary + ".", "category": mod.cat, "realms": ["human"], "tags": ["toy", "crownguard", *mod.tags], "ids": [], "placement": place,
            "notes": f"Own work (procedural, {LAY.GEN}; sizes, colliders and house plans in tools/gen/toy_crown_house_layout.py, rules in docs/TOY-CROWN-HOUSE-KIT.md). Renders reviewed by the implementing agent (an AI coding agent, not the owner) on 2026-12-28; owner review pending. "
                     "Not uploaded, not imported, not placed, not walk-tested in Studio."}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(LAY.ids()))
        return
    keys = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(LAY.MODS)
    kits = {}
    for key in LAY.MODS:
        kits[key] = build(key)
        for name, part, hinge, role in parts(kits[key], LAY.PREFIX + key):
            if part.tris() > LAY.MAX_TRIS:
                raise SystemExit(f"{key}/{name}: {part.tris()} triangles")
    if "--no-checks" not in argv:
        bad = []
        for h in LAY.houses().values():
            bad += house_checks(h, kits)
        if bad:
            print("MESH CHECKS\n   " + "\n   ".join(bad))
            if "--strict" in argv:
                raise SystemExit(f"{len(bad)} mesh checks failed")
        else:
            print("mesh checks: all houses clean")
    for key in keys:
        mod = LAY.MODS[key]
        objs = emit(kits[key], mod.id)
        spec = spec_for(key, mod, kits[key], objs)
        if "--json-only" not in argv:
            bpy.ops.wm.save_as_mainfile(filepath=str(REPO / "assets" / "source" / f"{mod.id}.blend"))
        tn.write_json(REPO / "assets" / "specs" / f"{mod.id}.json", spec)
        tn.write_json(REPO / "assets" / "catalog" / "models" / f"{mod.id}.json", sidecar_for(mod, kits[key]))
        print(mod.id, [(m["name"].replace(mod.id, "~"), m["triangles"]) for m in spec["modules"]], spec["dimensions"])


if __name__ == "__main__":
    main()
