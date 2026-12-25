"""Trim-sheet wiring for the surprise pieces (convention: docs/TRIM-SHEET-CONVENTION.md).

Blender-embedded Python only. Replaces the flat palette materials of a piece by ONE shared realm sheet material
(albedo x vertex-colour AO -> Base Color, roughness map, normal map), with UVs, before QA, using the existing
gv_trim helpers (face cutting, UV layout, vertex-colour AO/wear) read-only. Glow (_Neon) materials stay flat and are
moved after QA into a sibling object "<object> | glow" so every mesh keeps one material (same idea as
gv_trim.split_by_sheet).

Sheets are reused, nothing new is generated here:
  exterior (16 studs per cell period): humans = greenvale-trim, elves = silverwood-trim, dwarves = ironpeak-trim,
                                       orcs = blacktusk-trim (superset of the Ashlands cells, plus plank/hide/rope)
  interior (8 studs per cell period, props and containers): <realm>-interior-trim with humans = crownguard.
Cell choice per material: explicit alias first, else nearest cell colour in CIE Lab. The mapping is written into
the asset spec ("textures.cellMap").
"""
import json
import math
import sys
import zlib
from pathlib import Path

import bpy
import bmesh

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib  # noqa: E402
import gv_trim as T  # noqa: E402
import surprises_lib  # noqa: E402
import realm_trim as R  # noqa: E402

STUD_M = 0.28
EXT_REALM = {"hum": "greenvale", "elf": "silverwood", "dwa": "ironpeak", "orc": "blacktusk"}
INT_REALM = {"hum": "crownguard", "elf": "silverwood", "dwa": "ironpeak", "orc": "blacktusk"}

# ids drawn on the 8-stud interior sheet (props, containers, furniture); everything else uses the exterior sheet
INTERIOR_NAMES = {
    "hum": {"ornate-chest", "wardrobe", "reliquary", "cottage-hearth", "inn-bar", "smithy-anvil", "barrel", "crate-stack", "cottage-bed",
            "cottage-table", "bandit-tent", "cottage-shelf", "tavern-table", "hermit-cauldron", "prisoner-cage", "sarcophagus", "captain-desk", "weapon-rack"},
    "dwa": {"rune-chest", "weapon-rack", "ore-crates", "hall-table", "vault-hoard", "hall-corner", "barrel", "tool-locker", "bunk",
            "kitchen-hearth"},
    "elf": {"root-table", "talan-bed", "carved-chest", "leaf-shelf"},
    "orc": {"armoury-rack", "loot-chest", "barrel", "war-table"},
}

# explicit material-key aliases (key = material name after " | ", lower case) -> cell label
ALIAS_EXT = {
    "hum": {"brass": "iron", "barn red": "roof red", "grass": "moss", "steel blue": "shutter blue", "steel": "iron"},
    "elf": {"wood": "warm plank", "bark silver": "root bark", "bark dark": "bark dark", "forest": "leaf shingle green",
            "canopy": "leaf shingle green", "leaf dark": "leaf shingle green", "leaf gold": "gold leaf trim",
            "moss": "moss vine", "cloth": "banner green", "stone": "ivory ashlar", "petal": "ivory ornament"},
    "dwa": {"slate": "grey ashlar", "slate dark": "ashlar dark", "snow": "snow", "iron": "iron forged",
            "steel": "iron forged", "copper": "brass copper", "brass": "gold band", "wood": "timber light",
            "stone": "grey ashlar", "leather": "oak dark"},
    "orc": {"basalt": "basalt rough", "ash": "basalt ash", "rust": "iron dull", "olive": "packed earth", "bone": "bone",
            "iron": "iron dull", "steel": "iron dull", "red cloth": "red cloth", "hide": "hide", "fur": "hide",
            "wood": "raw plank"},
}
ALIAS_INT = {
    "wood": "shelf wood", "oak": "beam light", "oak dark": "beam dark", "leather": "leather", "iron": "soot iron",
    "steel": "metal ware", "rust": "soot iron", "brass": "metal ware", "copper": "metal ware", "gold": "metal ware",
    "stone": "floor stone", "stone dark": "floor stone", "slate": "floor stone", "slate dark": "floor stone",
    "basalt": "floor stone", "plaster": "plaster wall",
    "tent canvas red": "fabric b", "tent canvas cream": "fabric c",
}
NOT_NEAREST_EXT = {"hum": {"water", "leaf", "leaf light", "leaf shade", "road"}, "elf": {"leaf litter", "blossom"},
                   "dwa": set(), "orc": {"ember", "lava crust"}}


# ------------------------------------------------------------------ colour
def _lab(hexcol):
    h = hexcol.lstrip("#")
    r, g, b = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in (r, g, b)]
    x = 0.4124 * lin[0] + 0.3576 * lin[1] + 0.1805 * lin[2]
    y = 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
    z = 0.0193 * lin[0] + 0.1192 * lin[1] + 0.9505 * lin[2]

    def f(t):
        return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116
    fx, fy, fz = f(x / 0.9505), f(y), f(z / 1.089)
    return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))


def _mat_hex(m):
    lin = list(m.diffuse_color)[:3]
    srgb = [12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055 for c in lin]
    return "#%02X%02X%02X" % tuple(max(0, min(255, round(c * 255))) for c in srgb)


def is_neon(m):
    return bool(m.get("eldoria_neon")) or m.name.endswith("_Neon")


# ------------------------------------------------------------------ sheets
class Sheet:
    def __init__(self, realm3, interior):
        self.realm3, self.interior = realm3, interior
        if interior:
            self.realm = INT_REALM[realm3]
            self.labels = list(R.INTERIOR_SLOTS)
            self.hexes = list(R._INT_HEX[self.realm])
            self.stem = f"{self.realm}-interior-trim"
            self.mat_name = R.material_name(self.realm, True)
            self.period_studs = R.INTERIOR_PERIOD_STUDS
            self.alias = ALIAS_INT
            self.skip = set()
        elif realm3 == "hum":
            self.realm = "greenvale"
            self.labels = list(T.CELLS)
            self.hexes = [T.HEX[n] for n in T.CELLS]
            self.stem = "greenvale-trim"
            self.mat_name = T.MATERIAL_NAME
            self.period_studs = 16.0
            self.alias = ALIAS_EXT["hum"]
            self.skip = NOT_NEAREST_EXT["hum"]
        else:
            self.realm = EXT_REALM[realm3]
            rows = R.EXTERIOR[self.realm]
            self.labels = [r[0] for r in rows]
            self.hexes = [r[1] for r in rows]
            self.stem = f"{self.realm}-trim"
            self.mat_name = R.material_name(self.realm)
            self.period_studs = R.EXTERIOR_PERIOD_STUDS
            self.alias = ALIAS_EXT[realm3]
            self.skip = NOT_NEAREST_EXT[realm3]
        self.period_m = self.period_studs * STUD_M
        self.labs = [_lab(h) for h in self.hexes]
        self.files = {k: f"assets/textures/{self.realm}/{self.stem}-{k}.png" for k in ("albedo", "normal", "roughness")}
        self.cache = {}

    def cell_for(self, m):
        key = m.name.split(" | ")[-1].lower()
        if key in self.cache:
            return self.cache[key]
        label = self.alias.get(key)
        how = "alias"
        if label is None or label not in self.labels:
            lab = _lab(_mat_hex(m))
            best, bd = None, 1e9
            for i, c in enumerate(self.labs):
                if self.labels[i] in self.skip:
                    continue
                d = sum((a - b) ** 2 for a, b in zip(lab, c))
                if d < bd:
                    best, bd = i, d
            label, how = self.labels[best], f"nearest (dE {math.sqrt(bd):.0f})"
        res = (self.labels.index(label), label, how)
        self.cache[key] = res
        return res

    def material(self):
        m = bpy.data.materials.get(self.mat_name)
        if m is None:
            if self.interior or self.realm3 != "hum":
                m = self._make()
            else:
                m = T.trim_material()
        for n in m.node_tree.nodes:                      # keep the images relative to assets/source/<id>.blend
            if n.type == "TEX_IMAGE" and n.image is not None:
                n.image.filepath = f"//../textures/{self.realm}/{Path(n.image.filepath).name}"
        return m

    def _make(self):
        paths = {k: Path(T.TEX_DIR).parent / self.realm / f"{self.stem}-{k}.png" for k in ("albedo", "normal", "roughness")}
        for p in paths.values():
            if not p.exists():
                raise SystemExit(f"missing {p}")
        m = bpy.data.materials.new(self.mat_name)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

        def img(kind, cs):
            node = nt.nodes.new("ShaderNodeTexImage")
            im = bpy.data.images.load(str(paths[kind]), check_existing=True)
            im.colorspace_settings.name = cs
            im.filepath = f"//../textures/{self.realm}/{paths[kind].name}"
            node.image = im
            node.interpolation = "Linear"
            node.extension = "CLIP"
            return node
        ta, tn, tr = img("albedo", "sRGB"), img("normal", "Non-Color"), img("roughness", "Non-Color")
        col = nt.nodes.new("ShaderNodeVertexColor")
        col.layer_name = "Col"
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        nt.links.new(ta.outputs["Color"], mix.inputs["A"])
        nt.links.new(col.outputs["Color"], mix.inputs["B"])
        nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
        nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
        m["eldoria_trim_sheet"] = self.stem
        return m


def sheet_for(asset_id):
    realm3 = asset_id.split("-")[2]
    name = asset_id.split("-", 3)[3]
    return Sheet(realm3, name in INTERIOR_NAMES.get(realm3, ()))


# ------------------------------------------------------------------ apply
def process_objects(objs, asset_id, sheet, rep):
    """Mirror of gv_trim.process_objects for one realm sheet plus glow passthrough."""
    from mathutils.bvhtree import BVHTree
    old = T.PERIOD_M
    T.PERIOD_M = sheet.period_m
    try:
        smat = sheet.material()
        bms = []
        for o in objs:
            bm = bmesh.new()
            bm.from_mesh(o.data)
            slots = [s.material for s in o.material_slots]
            cl = bm.faces.layers.int.new("cell")
            gl = bm.faces.layers.int.new("glow")
            glow_mats = []
            for f in bm.faces:
                m = slots[f.material_index] if f.material_index < len(slots) else None
                if m is None:
                    raise SystemExit(f"{asset_id}: face without material")
                if is_neon(m):
                    if m not in glow_mats:
                        glow_mats.append(m)
                    f[gl] = glow_mats.index(m) + 1
                    f[cl] = 0
                else:
                    f[cl] = sheet.cell_for(m)[0]
            bm.transform(o.matrix_world)
            T._cut(bm)
            bms.append((o, bm, glow_mats))
        tris, verts = [], []
        for _o, bm, _g in bms:
            base = len(verts)
            verts += [v.co.copy() for v in bm.verts]
            bm.verts.index_update()
            for f in bm.faces:
                vs = [v.index + base for v in f.verts]
                for j in range(1, len(vs) - 1):
                    tris.append((vs[0], vs[j], vs[j + 1]))
        bvh = BVHTree.FromPolygons(verts, tris, epsilon=1e-5)
        dirs = T._fib_dirs(14)
        stats = {"faces": 0, "glow_faces": 0, "moss_switched": 0, "stone_sheet_faces": 0}
        for o, bm, glow_mats in bms:
            bm.normal_update()
            bm.faces.ensure_lookup_table()
            cl = bm.faces.layers.int["cell"]
            gl = bm.faces.layers.int["glow"]
            uv = bm.loops.layers.uv.verify()
            for f in bm.faces:
                if f[gl]:
                    stats["glow_faces"] += 1
                    continue
                T._assign_uv(f, uv, f[cl], f.normal)
                stats["faces"] += 1
            T._vertex_colors(o, bm, bvh, dirs)
            bm.transform(o.matrix_world.inverted())
            slot_of = [f[gl] for f in bm.faces]
            bm.to_mesh(o.data)
            bm.free()
            o.data.materials.clear()
            o.data.materials.append(smat)
            for gm in glow_mats:
                o.data.materials.append(gm)
            for p, s in zip(o.data.polygons, slot_of):
                p.material_index = s
            o.data.update()
        rep.update(stats)
        return stats
    finally:
        T.PERIOD_M = old


def _groups(b):
    g = {"lod0": [o for o in b.a.collection.objects if o.type == "MESH"]}
    for n, (coll, _la) in sorted(b.lods.items()):
        g[f"lod{n}"] = [o for o in coll.all_objects if o.type == "MESH"]
    return g


def apply_trim_sheet(b, sheet):
    rep = {}
    for name, objs in _groups(b).items():
        rep[name] = {}
        process_objects(objs, b.id, sheet, rep[name])
    return rep


def split_glow(objs):
    """After QA: faces of each extra (glow) slot move into a sibling '<object> | glow' with that flat material."""
    n = 0
    for o in list(objs):
        mats = list(o.data.materials)
        for k in range(1, len(mats)):
            bm = bmesh.new()
            bm.from_mesh(o.data)
            gone = [f for f in bm.faces if f.material_index != k]
            if len(gone) == len(bm.faces):
                bm.free()
                continue
            bmesh.ops.delete(bm, geom=gone, context="FACES")
            me2 = bpy.data.meshes.new(f"{o.data.name} | glow{k}")
            bm.to_mesh(me2)
            bm.free()
            me2.materials.append(mats[k])
            for p in me2.polygons:
                p.material_index = 0
            sib = bpy.data.objects.new(f"{o.name} | glow{k}", me2)
            sib.parent = o.parent
            sib.matrix_parent_inverse = o.matrix_parent_inverse.copy()
            sib.rotation_mode = o.rotation_mode
            sib.location, sib.rotation_euler, sib.scale = o.location.copy(), o.rotation_euler.copy(), o.scale.copy()
            for key in o.keys():
                sib[key] = o[key]
            for coll in o.users_collection:
                coll.objects.link(sib)
            n += 1
        if len(mats) > 1:
            bm = bmesh.new()
            bm.from_mesh(o.data)
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index != 0], context="FACES")
            bm.to_mesh(o.data)
            bm.free()
            keep = mats[0]
            o.data.materials.clear()
            o.data.materials.append(keep)
            for p in o.data.polygons:
                p.material_index = 0
            o.data.update()
    return n


def _aabb(o):
    from mathutils import Vector
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    return [min(p[i] for p in pts) for i in range(3)], [max(p[i] for p in pts) for i in range(3)]


def collision_analysis(b):
    """Metres, before the stud scaling: proxy boxes, clearance volumes that must stay free, and how much of the visible
    solid surface lies within MARGIN of a proxy (area-weighted samples of non-glow faces)."""
    import random
    from mathutils import Vector
    margin = 0.35
    boxes = [(c["name"], c["fidelity"], *_aabb(c["obj"])) for c in b.collision]
    reg = surprises_lib.PASSABLE.get(b.id, {"passable": [], "nocol": []})
    free = []
    for name, size, loc in reg["passable"]:
        lo = [loc[i] - size[i] / 2 for i in range(3)]
        hi = [loc[i] + size[i] / 2 for i in range(3)]
        hit = [bn for bn, _f, blo, bhi in boxes if all(blo[i] < hi[i] - 1e-4 and bhi[i] > lo[i] + 1e-4 for i in range(3))]
        free.append({"name": name, "lo": lo, "hi": hi, "blockedBy": hit})
    rng = random.Random(b.id)
    tot = near = 0.0
    for o in b.a.collection.objects:
        if o.type != "MESH":
            continue
        neon = {i for i, sl in enumerate(o.material_slots) if sl.material is not None and is_neon(sl.material)}
        me = o.data
        me.calc_loop_triangles()
        for t in me.loop_triangles:
            if t.material_index in neon:
                continue
            v = [o.matrix_world @ me.vertices[i].co for i in t.vertices]
            area = ((v[1] - v[0]).cross(v[2] - v[0])).length / 2
            if area < 1e-6:
                continue
            n = max(1, round(area / 0.05))
            for _ in range(n):
                r1, r2 = rng.random(), rng.random()
                if r1 + r2 > 1:
                    r1, r2 = 1 - r1, 1 - r2
                p = v[0] + (v[1] - v[0]) * r1 + (v[2] - v[0]) * r2
                w = area / n
                tot += w
                if any(all(blo[i] - margin <= p[i] <= bhi[i] + margin for i in range(3)) for _n, _f, blo, bhi in boxes):
                    near += w
    return {"boxes": boxes, "free": free, "coverage": (near / tot) if tot else 1.0, "nocol": reg["nocol"]}


def auto_fill(b, col, vox=0.5, min_area=0.2, max_boxes=12):
    """Add Box proxies for visible solid surface that no proxy covers: voxelise the uncovered samples (0.5 m cells with at least
    min_area of surface, so thin spikes and small decor stay non-collidable), drop cells that touch a declared passable volume,
    merge greedily into boxes and keep the biggest max_boxes."""
    import random
    boxes = col["boxes"]
    margin = 0.35
    cells = {}
    rng = random.Random(b.id + "fill")
    for o in b.a.collection.objects:
        if o.type != "MESH":
            continue
        neon = {i for i, sl in enumerate(o.material_slots) if sl.material is not None and is_neon(sl.material)}
        me = o.data
        me.calc_loop_triangles()
        for t in me.loop_triangles:
            if t.material_index in neon:
                continue
            v = [o.matrix_world @ me.vertices[i].co for i in t.vertices]
            area = ((v[1] - v[0]).cross(v[2] - v[0])).length / 2
            if area < 1e-6:
                continue
            n = max(1, round(area / 0.05))
            for _ in range(n):
                r1, r2 = rng.random(), rng.random()
                if r1 + r2 > 1:
                    r1, r2 = 1 - r1, 1 - r2
                p = v[0] + (v[1] - v[0]) * r1 + (v[2] - v[0]) * r2
                if any(all(blo[i] - margin <= p[i] <= bhi[i] + margin for i in range(3)) for _n, _f, blo, bhi in boxes):
                    continue
                key = tuple(math.floor(p[i] / vox) for i in range(3))
                cells[key] = cells.get(key, 0.0) + area / n
    keep = set()
    for key, ar in cells.items():
        if ar < min_area or key[2] <= 0:      # ground clutter under one voxel (0.5 m) stays non-collidable: no jumpable lips on lanes
            continue
        lo = [key[i] * vox for i in range(3)]
        hi = [lo[i] + vox for i in range(3)]
        if any(all(lo[i] < x["hi"][i] and hi[i] > x["lo"][i] for i in range(3)) for x in col["free"]):
            continue
        keep.add(key)
    used, out = set(), []
    for key in sorted(keep):
        if key in used:
            continue
        ext = [1, 1, 1]
        for ax in range(3):
            while True:
                ok = True
                for a0 in range(ext[(ax + 1) % 3]):
                    for a1 in range(ext[(ax + 2) % 3]):
                        c = list(key)
                        c[ax] += ext[ax]
                        c[(ax + 1) % 3] += a0
                        c[(ax + 2) % 3] += a1
                        if tuple(c) not in keep or tuple(c) in used:
                            ok = False
                if not ok:
                    break
                ext[ax] += 1
        for i in range(ext[0]):
            for j in range(ext[1]):
                for k in range(ext[2]):
                    used.add((key[0] + i, key[1] + j, key[2] + k))
        out.append((ext[0] * ext[1] * ext[2], key, ext))
    out.sort(reverse=True)
    for n, (vol, key, ext) in enumerate(out[:max_boxes]):
        size = [ext[i] * vox for i in range(3)]
        loc = [key[i] * vox + size[i] / 2 for i in range(3)]
        b.col_box(f"auto {n}", size, loc, "mesh")
    return min(len(out), max_boxes)


class _SpecJson:
    """Replaces the Greenvale-specific textures block of the spec (written once, correct)."""

    def __init__(self, sheet, trim_report, split_report, col=None):
        self.sheet, self.rep, self.split, self.col = sheet, trim_report, split_report, col
        self.loads = json.loads

    def dumps(self, obj, **kw):
        if isinstance(obj, dict) and "maxTriangles" in obj and "provenance" in obj and obj.get("textures"):
            s = self.sheet
            obj = dict(obj)
            obj["textures"] = {
                "convention": "docs/TRIM-SHEET-CONVENTION.md",
                "sheet": f"{s.stem} (1024x1024, 4x4 cells of 256 px, 240 px periodic core + 8 px wrapped gutter), "
                         f"{'interior' if s.interior else 'exterior'} sheet reused, nothing new generated",
                "files": list(s.files.values()),
                "cellMap": {k: {"cell": v[1], "by": v[2]} for k, v in sorted(s.cache.items())},
                "uvPeriodStuds": s.period_studs,
                "texelsPerStud": round(T.CORE / s.period_studs, 1),
                "vertexColour": "Col: ambient occlusion x grime/edge wear (point domain, linear)",
                "glowFaces": {k: v.get("glow_faces", 0) for k, v in self.rep.items()},
                "glowSplitObjects": self.split,
                "provenance": "procedural, reused: sheet generated by tools/gen/gv_trim.py / realm_trim.py from fixed seeds; "
                              "no photo, scan, external image, generative service, concept board or Design Pack content",
                "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
                "studioStatus": "not uploaded; SurfaceAppearance not created; vertex-colour use in Studio unverified; "
                                "glow (_Neon) faces stay flat in a sibling mesh, emissive mask is a later step",
            }
        if isinstance(obj, dict) and self.col is not None and "maxTriangles" in obj:
            obj = dict(obj)
            k = 1.0 / STUD_M
            f = lambda v: [round(x * k, 2) for x in v]
            obj["collisionSpec"] = {
                "rule": "Proxies are separate low-poly Box/Hull meshes in <id>-collision.glb (names 'COL ...'); set MeshPart.CollisionFidelity Box/Hull "
                        "and CanCollide true on them, CanCollide false on the visual mesh. Visual and glow meshes never collide.",
                "proxies": [{"name": n, "fidelity": fd, "centerStuds": f([(lo[i] + hi[i]) / 2 for i in range(3)]),
                             "sizeStuds": f([hi[i] - lo[i] for i in range(3)])} for n, fd, lo, hi in self.col["boxes"]],
                "passable": [{"name": x["name"], "centerStuds": f([(x["lo"][i] + x["hi"][i]) / 2 for i in range(3)]),
                              "sizeStuds": f([x["hi"][i] - x["lo"][i] for i in range(3)]), "blockedBy": x["blockedBy"]} for x in self.col["free"]],
                "nonCollidable": ["banners, cloth, drapes", "flames and glow meshes (sibling '| glow' objects)", "spike tips, ropes, chains, hanging decor",
                                  "small clutter under about 0.5 m (skulls, tankards, bones, rubble stones)"] + self.col["nocol"]
                + (["WHOLE MODEL is a far-LOD silhouette: CanCollide=false and CanQuery=false, only the footprint proxy is a fallback"] if self.col.get("farLod") else []),
                "autoProxies": self.col.get("autoAdded", 0),
                "farLod": bool(self.col.get("farLod")),
                "surfaceCoverage": round(self.col["coverage"], 3),
                "coverageNote": "share of visible solid surface area within 0.35 m of a proxy box (area-weighted samples); low values mean decoration or thin parts, not gaps in walkable space",
            }
        if isinstance(obj, dict) and obj.get("id") in surprises_lib.SNAPS:
            obj = dict(obj)
            sn = surprises_lib.SNAPS[obj["id"]]
            obj["snapPoints"] = sn["snapPoints"]
            if sn["loot"]:
                obj["lootContainer"] = sn["loot"]
        return json.dumps(obj, **kw)


def finalize(b, extra, previews=True, replace=False):
    """Drop-in for gv_lib.finalize that puts the piece on its realm trim sheet."""
    sheet = sheet_for(b.id)
    state = {}
    col = collision_analysis(b)
    far = b.id.split("-", 3)[3].startswith(("far-", "path-", "village-green"))      # far-LOD horizon silhouette: never collides, no auto proxies
    col["farLod"] = far
    if col["coverage"] < 0.7 and not far:
        added = auto_fill(b, col)
        col = collision_analysis(b)
        col["autoAdded"] = added
    blocked = [x for x in col["free"] if x["blockedBy"]]
    if blocked:
        raise SystemExit(f"{b.id}: passable clearance blocked by collision proxies: {[(x['name'], x['blockedBy']) for x in blocked]}")
    print(f"COLLISION {b.id}: {len(col['boxes'])} proxies, {len(col['free'])} openings, coverage {col['coverage']:.2f}")

    def _apply(bb):
        state["rep"] = apply_trim_sheet(bb, sheet)
        return state["rep"]

    def _split(bb):
        state["split"] = {k: split_glow(v) for k, v in _groups(bb).items()}
        gv_lib.json = _SpecJson(sheet, state["rep"], state["split"], col)
        return state["split"]
    real = (gv_lib.apply_trim_sheet, gv_lib.split_trim_sheet, gv_lib.json)
    gv_lib.apply_trim_sheet, gv_lib.split_trim_sheet = _apply, _split
    try:
        return gv_lib.finalize(b, extra, previews=previews, replace=replace, trim=True)
    finally:
        gv_lib.apply_trim_sheet, gv_lib.split_trim_sheet, gv_lib.json = real
