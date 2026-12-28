"""Export assembled heroes (collection 'VARIANT | <recipe id>') as GLB plus JSON for a Roblox test upload.

One hero, 15 meshes named after the R15 part:

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_hero.py -- --recipe hero_dwarf_v1 [--spec FILE] [--blend FILE] [--out DIR]

All kit presets (ids orc_*, dwarf_*, elf_m_*, elf_f_*; the hero_* prototypes are left out), one GLB per race with meshes
named <presetId>__<Part>, one JSON per race and one RosterManifest.luau over every roster_*.json in the output folder:

  ... --python tools/gen/characters/export_hero.py -- --all [--race orc,dwarf] [--spec FILE] [--out DIR]

The modular parts of one race (dwarf), for players who pick face, beard, headgear, outfit and colours separately: one
kit_<race>.glb with meshes <slot>__<option>__<Part>__<skin|hair|fixed> (rules in kit_split.py) and a KitManifest.luau. Every
preset is rebuilt from the parts and compared with its baked roster meshes (triangles and colours) before anything counts:

  ... --python tools/gen/characters/export_hero.py -- --kit [--race dwarf] [--spec FILE] [--out DIR]

The recipe is looked up in assets/specs (role "hero"); the .blend is the spec's own source and is never saved. Colours are
baked per corner as sRGB, because Roblox reads COLOR_0 as sRGB. Attachments and sizes in the JSON are final studs (after
the recipe's per-part body scale).
"""
import argparse
import json
import struct
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import kit_split as ks  # noqa: E402

REPO = Path(__file__).resolve().parents[3]
ap = argparse.ArgumentParser(prog="export_hero.py")
mode = ap.add_mutually_exclusive_group(required=True)
mode.add_argument("--recipe")
mode.add_argument("--all", action="store_true", help="every kit preset, one GLB per race")
mode.add_argument("--kit", action="store_true", help="modular parts of one race plus KitManifest.luau")
ap.add_argument("--race", help="with --all: comma list of orc, dwarf, elf_m, elf_f; with --kit: dwarf (default)")
ap.add_argument("--spec")
ap.add_argument("--blend")
ap.add_argument("--out")
if __name__ == "__main__":
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
else:  # imported for its helpers (export_human_kit.py): defaults only, nothing is exported
    args = ap.parse_args(["--kit"])
STUD = 0.28
PARTS = ["Head", "UpperTorso", "LowerTorso", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm",
         "RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]
ATTR = "EldoriaBake"
RACES = {"orc": "Orc", "dwarf": "Dwarf", "elf_m": "Elf (man)", "elf_f": "Elf (woman)"}  # id prefix -> label, list order
MAX_FILE_BYTES = 20_000_000  # Roblox import limits
MAX_MESH_TRIANGLES = 20_000
# child part, parent part, rig attachment: the R15 Motor6D joints
JOINTS = [("UpperTorso", "LowerTorso", "Waist"), ("Head", "UpperTorso", "Neck")]
for S in ("Left", "Right"):
    JOINTS += [(S + "UpperArm", "UpperTorso", S + "Shoulder"), (S + "LowerArm", S + "UpperArm", S + "Elbow"),
               (S + "Hand", S + "LowerArm", S + "Wrist"), (S + "UpperLeg", "LowerTorso", S + "Hip"),
               (S + "LowerLeg", S + "UpperLeg", S + "Knee"), (S + "Foot", S + "LowerLeg", S + "Ankle")]
JOINT_GAP_WARN = 0.05  # studs


def spec_files():
    return [Path(args.spec)] if args.spec else sorted((REPO / "assets/specs").glob("*hero*.json"))


def find_spec(rid):
    for f in spec_files():
        s = json.loads(f.read_text(encoding="utf-8"))
        for rec in s.get("recipes", []):
            if rec["id"] == rid and rec.get("role") == "hero":
                return s, rec
    raise SystemExit(f"no hero recipe {rid} found")


def srgb(c):
    # Roblox reads COLOR_0 as sRGB, not linear as glTF says
    return [12.92*v if v <= 0.0031308 else 1.055*v**(1/2.4)-0.055 for v in c[:3]] + [1.0]

def base_colour(mat, warn):
    if mat is None:
        warn.add("no material"); return [0.8, 0.8, 0.8, 1.0]
    if mat.use_nodes and mat.node_tree:
        b = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if b:
            if b.inputs["Base Color"].is_linked: warn.add(mat.name + " base colour linked")
            return list(b.inputs["Base Color"].default_value)[:3] + [1.0]
    return list(mat.diffuse_color)[:3] + [1.0]


def bbox(objs_or_mesh_world):  # list of Vector
    xs = [v for v in objs_or_mesh_world]
    mn = Vector((min(v.x for v in xs), min(v.y for v in xs), min(v.z for v in xs)))
    mx = Vector((max(v.x for v in xs), max(v.y for v in xs), max(v.z for v in xs)))
    return mn, mx
def world_pts(o):
    return [o.matrix_world @ v.co for v in o.data.vertices]

def rbx(v):  # Blender (x,y,z) m -> Roblox studs: X=-bx, Y=bz, Z=by  (proper rotation, left = -X, front -Z)
    return [round(-v.x / STUD, 4), round(v.z / STUD, 4), round(v.y / STUD, 4)]
def glb(v):  # Blender -> glTF (+Y up export): (x, z, -y), metres
    return [round(v.x, 5), round(v.z, 5), round(-v.y, 5)]
def size_rbx(mn, mx): d = mx - mn; return [round(d.x / STUD, 4), round(d.z / STUD, 4), round(d.y / STUD, 4)]
def size_glb(mn, mx): d = mx - mn; return [round(d.x, 5), round(d.z, 5), round(d.y, 5)]


def mul(a, b): return [round(x * y, 4) for x, y in zip(a, b)]


def build(spec, recipe, prefix=""):
    """Merge and bake one hero into 15 temporary objects named prefix + part; returns (JSON document, objects)."""
    scales = spec["bodyTypes"][recipe["bodyType"]]["scalesByPart"]
    coll = bpy.data.collections[f"VARIANT | {recipe['id']}"]
    src = [o for o in coll.all_objects if o.type == "MESH"]
    groups = {p: [] for p in PARTS}
    for o in src:
        groups[o.name.split(" | ")[2]].append(o)
    assert all(groups[p] for p in PARTS) and len(groups) == 15, groups.keys()
    bpy.context.view_layer.update()
    warn = set()
    # character x offset: UpperTorso body bbox centre
    tb = next(o for o in groups["UpperTorso"] if o.name.endswith(".body"))
    mn, mx = bbox(world_pts(tb)); OX = (mn.x + mx.x) / 2
    shift = Matrix.Translation((-OX, 0, 0))

    temps = {}; info = {}; bodyc = {}
    for part in PARTS:
        copies = []
        for o in groups[part]:
            det = o.matrix_world.determinant()
            assert det > 0, (o.name, "negative scale/mirror", det)
            me = o.data.copy()
            cols = [srgb(base_colour(s.material, warn)) for s in o.material_slots]  # object-linked resolved
            me.transform(shift @ o.matrix_world)  # bakes scale/rotation/location, normals follow
            for a in list(me.color_attributes): me.color_attributes.remove(a)
            ca = me.color_attributes.new(ATTR, "FLOAT_COLOR", "CORNER")
            data = []
            for poly in me.polygons:
                c = cols[poly.material_index] if poly.material_index < len(cols) else [0.8,0.8,0.8,1]
                for _ in poly.loop_indices: data.extend(c)
            ca.data.foreach_set("color", data)  # already sRGB
            me.materials.clear()
            t = bpy.data.objects.new("__tmp" + part + str(len(copies)), me)
            bpy.context.scene.collection.objects.link(t)
            copies.append((o, t))
            if o.name.endswith(".body"):
                pts = [v.co.copy() for v in me.vertices]
                bodyc[part] = bbox(pts)
        # join
        bpy.ops.object.select_all(action="DESELECT")
        tgt = copies[0][1]
        for _, t in copies: t.select_set(True)
        bpy.context.view_layer.objects.active = tgt
        bpy.ops.object.join()
        tgt.data.name = tgt.name = prefix + part
        assert tgt.name == tgt.data.name == prefix + part, (tgt.name, tgt.data.name, "name already taken")
        me = tgt.data
        me.calc_loop_triangles()
        temps[part] = tgt
        allp = [v.co.copy() for v in me.vertices]
        mn, mx = bbox(allp)
        info[part] = dict(tri=len(me.loop_triangles), mn=mn, mx=mx, nverts=len(me.vertices), hasCol=ATTR in me.color_attributes)

    total = sum(i["tri"] for i in info.values())
    print("TOTAL TRIANGLES", total)
    assert total == recipe["triangles"], (total, recipe["triangles"])
    for p in PARTS: assert info[p]["tri"] == recipe["trianglesByPart"][p], (p, info[p]["tri"])

    hb = spec["heroBody"]["parts"]
    meshes = {}
    for p in PARTS:
        i = info[p]; c = (i["mn"] + i["mx"]) / 2
        bmn, bmx = bodyc[p]; bc = (bmn + bmx) / 2
        off = bc - c
        h = hb[p]
        meshes[p] = {
            "triangles": i["tri"], "vertices": i["nverts"], "vertexColours": i["hasCol"],
            "centreStudsRoblox": rbx(c), "sizeStudsRoblox": size_rbx(i["mn"], i["mx"]),
            "centreMetresGlb": glb(c), "sizeMetresGlb": size_glb(i["mn"], i["mx"]),
            "bodyModuleCentreOffsetFromMeshCentreStudsRoblox": [round(-off.x / STUD, 4), round(off.z / STUD, 4), round(off.y / STUD, 4)],
            "heroBodyPartSizeStuds": mul(h["sizeStuds"], scales[p]),
            "attachmentsRelativeToCentre": {k: mul(v, scales[p]) for k, v in h["attachmentsRelativeToCentre"].items()},
            "attachmentsNote": "final size (body scale applied), relative to the centre of the BODY module of this part (spec heroBody), Roblox axes, studs; the exported mesh also holds clothes/armour, so its own bbox centre differs by bodyModuleCentreOffsetFromMeshCentreStudsRoblox (body centre minus mesh centre)",
        }
    allmn = Vector((min(i["mn"].x for i in info.values()), min(i["mn"].y for i in info.values()), min(i["mn"].z for i in info.values())))
    allmx = Vector((max(i["mx"].x for i in info.values()), max(i["mx"].y for i in info.values()), max(i["mx"].z for i in info.values())))

    # orientation check: left arm on Roblox -X, eyes in front (-Z); one-sided armour is listed with its side
    ua = (info["LeftUpperArm"]["mn"] + info["LeftUpperArm"]["mx"]) / 2
    ra = (info["RightUpperArm"]["mn"] + info["RightUpperArm"]["mx"]) / 2
    hd = next(o for o in groups["Head"] if o.name.endswith(".body"))
    eyes = [shift @ hd.matrix_world @ pl.center for pl in hd.data.polygons
            if hd.material_slots[pl.material_index].material and "Eye" in hd.material_slots[pl.material_index].material.name]
    assert eyes, "no eye faces on the head: orientation cannot be checked"
    eye_z = rbx(sum(eyes, Vector()) / len(eyes))[2]
    head_z = rbx((bodyc["Head"][0] + bodyc["Head"][1]) / 2)[2]
    slots = lambda side: {o.name.split(" | ")[3].split(".", 1)[1] for o in groups[side + "UpperArm"]}
    orient = {
        "leftUpperArmCentreStudsRoblox": rbx(ua), "rightUpperArmCentreStudsRoblox": rbx(ra),
        "leftArmIsRobloxNegativeX": bool(rbx(ua)[0] < 0 < rbx(ra)[0]),
        "eyesMeanZStudsRoblox": eye_z, "headBodyCentreZStudsRoblox": head_z, "faceFrontIsRobloxNegativeZ": bool(eye_z < head_z - 0.2),
        "upperArmSlotsOnlyLeft": sorted(slots("Left") - slots("Right")), "upperArmSlotsOnlyRight": sorted(slots("Right") - slots("Left")),
    }
    orient["pass"] = orient["leftArmIsRobloxNegativeX"] and orient["faceFrontIsRobloxNegativeZ"]
    print("ORIENTATION", json.dumps(orient))
    assert orient["pass"], "exported character is mirrored or turned"

    grip = recipe["attachments"]["weaponGrip"]
    doc = {
        "id": recipe["id"], "source": f"{spec['source']}, collection '{coll.name}'",
        "glb": f"{recipe['id']}.glb", "script": "tools/gen/characters/export_hero.py",
        "totalTriangles": total, "meshCount": len(PARTS),
        "stud": "1 stud = 0.28 m", "characterOriginShift": "Blender X shifted by %.4f m so the UpperTorso centre is at X=0; floor at Z=0 (Blender) / Y=0" % OX,
        "axes": {
            "blender": "X right-of-viewer when seen from front, Y depth (character faces -Y), Z up; character's left = +X",
            "glb": "glTF +Y up as written by the Blender exporter: (x, z, -y) of Blender, metres; character faces +Z, left = +X; nodes have identity transform, vertices are in this frame",
            "roblox": "studs, derived by proper rotation from Blender: X=-bx, Y=bz, Z=by (= -glbX, glbY, -glbZ, a 180 deg turn about Y); character faces -Z, left = -X. How Roblox's importer actually orients a glTF is NOT verified.",
        },
        "boundingBoxStudsRoblox": {"size": size_rbx(allmn, allmx), "centre": rbx((allmn + allmx) / 2)},
        "meshes": meshes,
        "weaponGrip": {"Left": grip["Left"], "Right": grip["Right"], "note": "hand-local studs on LeftGripAttachment/RightGripAttachment (spec attachments.weaponGrip, WeaponGrips axe grip), Roblox axes; weapon not in the model; attachmentsRelativeToCentre.LeftGripAttachment/RightGripAttachment give the same point relative to the hand body centre"},
        "orientationCheck": orient,
        "colourBake": "per-corner FLOAT_COLOR 'EldoriaBake' = Principled base colour of obj.material_slots (object-linked recolours resolved) converted to sRGB, exported as COLOR_0 (Roblox reads it as sRGB, unlike the glTF definition); no materials, UVs/normals kept",
        "warnings": sorted(warn),
    }
    return doc, [temps[p] for p in PARTS]


def write_glb(path, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects: o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
        export_apply=False, export_yup=True, export_normals=True, export_materials="NONE",
        export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True,
        export_animations=False, export_skins=False, export_cameras=False, export_lights=False)


def open_blend(spec):
    bpy.ops.wm.open_mainfile(filepath=str(Path(args.blend) if args.blend else REPO / spec["source"]))


def write_json(path, doc):
    path.write_text(json.dumps(doc, indent=1), encoding="utf-8", newline="\n")


def export_one(out):
    spec, recipe = find_spec(args.recipe)
    open_blend(spec)
    doc, objects = build(spec, recipe)
    write_json(out / f"{recipe['id']}.json", doc)
    write_glb(out / f"{recipe['id']}.glb", objects)
    print("EXPORT DONE", out)


def race_of(rid):
    return next((k for k in RACES if rid.startswith(k + "_")), None)


def check_glb(path, expected):
    """Read the written file back: size, node names, triangles and COLOR_0 per mesh. expected: mesh name -> triangles."""
    data = path.read_bytes()
    assert len(data) <= MAX_FILE_BYTES, f"{path.name}: {len(data)} bytes is over the {MAX_FILE_BYTES} byte limit"
    g = json.loads(data[20:20 + struct.unpack_from("<I", data, 12)[0]])
    found = {}
    for n in g["nodes"]:
        assert not {"rotation", "scale", "translation", "matrix"} & set(n), (n["name"], "node is not at identity")
        prims = g["meshes"][n["mesh"]]["primitives"]
        assert all("COLOR_0" in p["attributes"] for p in prims), (n["name"], "no COLOR_0")
        found[n["name"]] = sum(g["accessors"][p["indices"]]["count"] for p in prims) // 3
    assert found == expected, "mesh names or triangle counts in the GLB differ from the scene"
    worst = max(found, key=found.get)
    assert found[worst] <= MAX_MESH_TRIANGLES, (worst, found[worst], "triangles, over the limit")
    return len(data), worst, found[worst]


def rig_checks(doc):
    """Hip height, and how far the attachment-built rest pose is from the authored one (largest joint gap), in studs."""
    m = doc["meshes"]
    body = {p: Vector(m[p]["centreStudsRoblox"]) + Vector(m[p]["bodyModuleCentreOffsetFromMeshCentreStudsRoblox"]) for p in PARTS}
    at = lambda p, name: body[p] + Vector(m[p]["attachmentsRelativeToCentre"][name + "RigAttachment"])
    gaps = {j: (at(c, j) - at(p, j)).length for c, p, j in JOINTS}
    worst = max(gaps, key=gaps.get)
    floor = min(m[p]["centreStudsRoblox"][1] - m[p]["sizeStudsRoblox"][1] / 2 for p in ("LeftFoot", "RightFoot"))
    doc["hipHeightStuds"] = round(at("LowerTorso", "Root").y - floor, 4)
    doc["largestJointGapStuds"] = {"joint": worst, "studs": round(gaps[worst], 4)}
    if gaps[worst] > JOINT_GAP_WARN:
        doc["warnings"].append(f"joint {worst}: attachments are {gaps[worst]:.3f} studs apart in the authored pose")


def export_races(out):
    wanted = set(args.race.split(",")) if args.race else set(RACES)
    assert wanted <= set(RACES), f"unknown race in {sorted(wanted)}, known: {list(RACES)}"
    done = set()
    for f in spec_files():
        spec = json.loads(f.read_text(encoding="utf-8"))
        recipes = [r for r in spec.get("recipes", []) if r.get("role") == "hero" and race_of(r["id"]) in wanted]
        if not recipes:
            continue
        keys = {race_of(r["id"]) for r in recipes}
        assert len(keys) == 1 and not keys & done, (f.name, keys, "one spec per race expected")
        key = keys.pop()
        done.add(key)
        open_blend(spec)
        presets, objects, expected = [], [], {}
        for r in recipes:
            doc, objs = build(spec, r, r["id"] + "__")
            doc["glb"] = f"roster_{key}.glb"
            doc["name"], doc["weaponId"] = r.get("name", r["id"]), r.get("weaponId", "")
            for p in PARTS:
                doc["meshes"][p]["meshName"] = f"{r['id']}__{p}"
                expected[f"{r['id']}__{p}"] = doc["meshes"][p]["triangles"]
            rig_checks(doc)
            presets.append(doc)
            objects += objs
        glb_path = out / f"roster_{key}.glb"
        write_glb(glb_path, objects)
        size, worst, tris = check_glb(glb_path, expected)
        write_json(out / f"roster_{key}.json", {
            "race": key, "label": RACES[key], "glb": glb_path.name, "fileBytes": size, "meshCount": len(expected),
            "maxTrianglesPerMesh": {"mesh": worst, "triangles": tris}, "presets": presets})
        gap = max((d["largestJointGapStuds"]["studs"], d["id"], d["largestJointGapStuds"]["joint"]) for d in presets)
        print(f"ROSTER {key}: {len(presets)} presets, {len(expected)} meshes, {size} bytes, max {tris} triangles ({worst}), "
              f"largest joint gap {gap}, warnings {sorted({w for d in presets for w in d['warnings']})}")
    assert done == wanted, f"no presets found for {sorted(wanted - done)}"
    write_manifest(out)


def lua(v):
    if isinstance(v, str): return json.dumps(v)  # plain ASCII ids and names
    if isinstance(v, list): return "{ " + ", ".join(lua(x) for x in v) + " }"
    return repr(round(v, 4) + 0)


def write_manifest(out):
    """RosterManifest.luau for tools/roblox/test-roster, over every race exported into this folder so far."""
    lines = ["--!strict", "-- Generated by tools/gen/characters/export_hero.py --all. Studs, Roblox axes (front -Z, left -X).",
             "-- body: transparent R15 part size and attachments, shared by the race. mesh: { centre relative to the body part, size }.",
             "return {", "\traces = {"]
    count = 0
    for key, label in RACES.items():
        f = out / f"roster_{key}.json"
        if not f.exists():
            continue
        presets = json.loads(f.read_text(encoding="utf-8"))["presets"]
        body = {p: (presets[0]["meshes"][p]["heroBodyPartSizeStuds"], presets[0]["meshes"][p]["attachmentsRelativeToCentre"]) for p in PARTS}
        lines += ["\t\t{", f"\t\t\tid = {lua(key)},", f"\t\t\tlabel = {lua(label)},", "\t\t\tbody = {"]
        for p, (size, atts) in body.items():
            inner = ", ".join(f"{k} = {lua(v)}" for k, v in atts.items())
            lines.append(f"\t\t\t\t{p} = {{ size = {lua(size)}, attachments = {{ {inner} }} }},")
        lines += ["\t\t\t},", "\t\t\tpresets = {"]
        for d in presets:
            assert body == {p: (d["meshes"][p]["heroBodyPartSizeStuds"], d["meshes"][p]["attachmentsRelativeToCentre"]) for p in PARTS}, d["id"]
            lines += ["\t\t\t\t{", f"\t\t\t\t\tid = {lua(d['id'])},", f"\t\t\t\t\tname = {lua(d['name'])},",
                      f"\t\t\t\t\thipHeight = {lua(d['hipHeightStuds'])},", "\t\t\t\t\tmesh = {"]
            for p in PARTS:
                m = d["meshes"][p]
                off = [-v for v in m["bodyModuleCentreOffsetFromMeshCentreStudsRoblox"]]
                lines.append(f"\t\t\t\t\t\t{p} = {{ {lua(off)}, {lua(m['sizeStudsRoblox'])} }},")
            lines += ["\t\t\t\t\t},", "\t\t\t\t},"]
            count += 1
        lines += ["\t\t\t},", "\t\t},"]
    text = "\n".join(lines + ["\t},", "}"]) + "\n"
    assert len(text) < 200_000, "manifest is over the 200000 character limit of Script.Source"
    (out / "RosterManifest.luau").write_text(text, encoding="utf-8", newline="\n")
    print(f"MANIFEST {count} presets, {len(text)} characters")


# --------------------------------------------------------------------------- modular kit
KIT_RACES = ("dwarf",)  # hair channels and options are declared for the dwarf only (kit_split.HAIR_CHANNELS)


def faces_of(obj, matrix, mapping):
    """[(base material, effective material, positions, corner normals)] of one module object placed by matrix.
    mapping: overrides for objects that carry none themselves (library meshes), else {}."""
    me = obj.data.copy()
    me.transform(matrix)
    base = [m.name for m in obj.data.materials]
    eff = [mapping.get(s.material.name, s.material.name) for s in obj.material_slots]
    normals = [c.vector.copy() for c in me.corner_normals]
    out = []
    for poly in me.polygons:
        i = poly.material_index
        out.append((base[i], eff[i], [(obj.data.name, v, me.vertices[v].co.copy()) for v in poly.vertices],
                    [normals[l] for l in poly.loop_indices]))
    bpy.data.meshes.remove(me)
    return out


def sorted_into(rows, slot, option, part, faces, tints, warn):
    """Add faces to rows[(slot, option, part, kind, channel)] with the colour as it is baked into the kit mesh."""
    for base, eff, verts, normals in faces:
        kind, channel = ks.classify(base, eff)
        colour = srgb(base_colour(bpy.data.materials[eff], warn))[:3]
        if channel:
            colour = ks.ratio(colour, tints[channel])
        positions = tuple((mesh, v) for mesh, v, _co in verts)  # identity by source mesh: exact across presets
        rows.setdefault((slot, option, part, kind, channel), []).append(
            (positions, tuple(round(c, 4) for c in colour), (verts, normals, colour)))


def kit_object(name, faces):
    """A mesh object of the faces, keeping the split normals of the source module and the baked colour per corner."""
    index, verts, polys, normals, colours = {}, [], [], [], []
    for _p, _c, (corners, nrm, colour) in faces:
        poly = []
        for obj, v, co in corners:
            if (obj, v) not in index:
                index[obj, v] = len(verts)
                verts.append(co)
            poly.append(index[obj, v])
        polys.append(poly)
        normals += nrm
        colours += [*colour, 1.0] * len(poly)
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], polys)
    for poly in me.polygons:
        poly.use_smooth = True
    me.normals_split_custom_set(normals)
    me.color_attributes.new(ATTR, "FLOAT_COLOR", "CORNER").data.foreach_set("color", colours)
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    assert obj.name == me.name == name, (obj.name, me.name, name, "name taken or too long")
    me.calc_loop_triangles()
    return obj


def mesh_triangles(obj, tint, move=None):
    """[(corner positions, colour)] of every triangle, colour = baked vertex colour x tint (None = as baked)."""
    me = obj.data
    me.calc_loop_triangles()
    col = me.color_attributes[ATTR].data
    out = []
    for tri in me.loop_triangles:
        c = col[tri.loops[0]].color
        pts = [move @ me.vertices[v].co if move else me.vertices[v].co.copy() for v in tri.vertices]
        out.append((pts, [c[i] * (tint[i] if tint else 1.0) for i in range(3)]))
    return out


def check_recomposed(pid, baked, meshes, names, objects, tints, move):
    """Parts of a preset together = its baked roster meshes: the same triangles (corners within 0.01 mm) with the same
    colours (within 0.002), each matched exactly once. move: baked frame -> kit frame."""
    total = 0
    for part, obj in zip(PARTS, baked):
        got = []
        for n in names:
            (_slot, _option, p, _kind, channel), _faces = meshes[n]
            if p == part:
                got += mesh_triangles(objects[n], tints[channel] if channel else None)
        want = mesh_triangles(obj, None, move)
        assert len(got) == len(want), (pid, part, "triangles", len(got), len(want))
        tree = KDTree(len(got))
        for i, (pts, _c) in enumerate(got):
            tree.insert(sum(pts, Vector()) / 3, i)
        tree.balance()
        used = set()
        for pts, colour in want:
            for _co, i, _d in tree.find_range(sum(pts, Vector()) / 3, 2e-5):
                gp, gc = got[i]
                if i not in used and max(abs(a - b) for a, b in zip(gc, colour)) <= 0.002 \
                        and all(min((a - b).length for b in gp) <= 1e-5 for a in pts):
                    used.add(i)
                    break
            else:
                raise AssertionError((pid, part, "no part triangle matches the baked one", [tuple(v) for v in pts], colour))
        total += len(want)
    return total


def export_kit(out):
    key = args.race or "dwarf"
    assert key in KIT_RACES, f"no modular kit for {key}, known: {list(KIT_RACES)}"
    found = [(f, json.loads(f.read_text(encoding="utf-8"))) for f in spec_files()]
    found = [(s, [r for r in s.get("recipes", []) if r.get("role") == "hero" and race_of(r["id"]) == key]) for _f, s in found]
    (spec, recipes), = [(s, r) for s, r in found if r]
    open_blend(spec)
    slots = {s["slot"]: s for s in spec["kit"]["slots"]}
    options = {n: [o["option"] for o in slots[n]["options"] if o["option"] != "none"] for n in ("face", "headgear", "beard")}
    warn, presets, rows_by, docs, baked, tints_by, overrides = set(), [], {}, {}, {}, {}, set()
    ref, origin, moves = None, None, {}
    tint = lambda name: srgb(base_colour(bpy.data.materials[name], warn))[:3]  # noqa: E731
    for r in recipes:
        pid = r["id"]
        doc, objs = build(spec, r, f"baked_{ks.short_id(pid)}_")
        rig_checks(doc)
        docs[pid], baked[pid] = doc, objs
        src = [o for o in bpy.data.collections[f"VARIANT | {pid}"].all_objects if o.type == "MESH"]
        # the presets stand at different places of the .blend (rows, footwear lift): one common frame for all parts
        lo, hi = bbox(world_pts(next(o for o in src if o.name.split(" | ")[2] == "UpperTorso" and o.name.endswith(".body"))))
        c = (lo + hi) / 2
        origin = origin or Vector((0, c.y, c.z))
        shift = Matrix.Translation(origin - c)
        moves[pid] = Matrix.Translation(origin - Vector((0, c.y, c.z)))  # build() has centred X already
        head = next(o for o in src if o.name.split(" | ")[2] == "Head" and o.name.endswith(".body"))
        eff = {m.name: s.material.name for m, s in zip(head.data.materials, head.material_slots)}
        eff.update({k: v for k, v in r["recolor"].items()})
        tone = r["skinTone"]
        tints = tints_by[pid] = {"skin": tint(eff.get("Orc_Body_Skin", f"OrcV_Skin_{tone}")),
                                 "skinShade": tint(eff.get("Orc_Body_SkinDark", f"OrcV_SkinDark_{tone}")),
                                 "hair": tint(r["recolor"].get("DwarfH_Beard", "DwarfH_Beard")),
                                 "hairSide": tint(r["recolor"].get("DwarfH_BeardGrey", "DwarfH_BeardGrey"))}
        overrides |= {(pid, p) for p in r.get("skinOverrides", {})}
        rows = rows_by[pid] = {}
        for o in src:
            part, mid = o.name.split(" | ")[2], o["eldoria_module"]
            style = None if mid.startswith("body.") else mid.split(".")[0]
            slot, option = ks.slot_of(part, style, options)
            if slot == "face":
                option = mid.split(".")[2]
                ref = ref or (shift @ o.matrix_world, eff, tints)
            elif slot == "body":
                option = key
            elif slot == "outfit":
                option = ks.short_id(pid)
            sorted_into(rows, slot, option, part, faces_of(o, shift @ o.matrix_world, {}), tints, warn)
        presets.append(r)

    meshes, names = ks.partition(rows_by, overrides)
    # faces no preset wears: the library meshes of the .blend, placed and coloured like the default face
    matrix, eff, tints = ref
    face_names = {}
    for face in options["face"]:
        rows = {}
        sorted_into(rows, "face", face, "Head", faces_of(bpy.data.objects[f"DwarfH_body.Head.{face}"], matrix, eff), tints, warn)
        face_names[face] = []
        for k, faces in rows.items():
            name = ks.mesh_name(*k)
            old = meshes.get(name)
            assert old is None or ks.content_key(old[1]) == ks.content_key(faces), (name, "library mesh differs from the preset")
            meshes[name] = (k, faces)
            face_names[face].append(name)

    order = {n: i for i, n in enumerate(("body", "face", "beard", "headgear", "outfit"))}
    ordered = sorted(meshes, key=lambda n: (order[meshes[n][0][0]], PARTS.index(meshes[n][0][2]), n))
    objects = {n: kit_object(n, meshes[n][1]) for n in ordered}
    for r in presets:
        pid = r["id"]
        total = check_recomposed(pid, baked[pid], meshes, names[pid], objects, tints_by[pid], moves[pid])
        assert total == docs[pid]["totalTriangles"], (pid, total)
    print(f"RECOMPOSED {len(presets)} presets equal their baked meshes (triangles and colours)")

    glb_path = out / f"kit_{key}.glb"
    write_glb(glb_path, [objects[n] for n in ordered])
    expected = {n: len(objects[n].data.loop_triangles) for n in ordered}
    size, worst, tris = check_glb(glb_path, expected)

    # ---- manifest
    body = docs[recipes[0]["id"]]["meshes"]
    centre = {p: Vector(body[p]["centreStudsRoblox"]) + Vector(body[p]["bodyModuleCentreOffsetFromMeshCentreStudsRoblox"])
              for p in PARTS}
    mesh_rows = {}
    for n in ordered:
        (_slot, _option, part, kind, channel), _faces = meshes[n]
        mn, mx = bbox([v.co.copy() for v in objects[n].data.vertices])
        row = {"part": part, "kind": kind}
        if channel:
            row["tint"] = channel
        row.update(offset=list(Vector(rbx((mn + mx) / 2)) - centre[part]), size=size_rbx(mn, mx), triangles=expected[n])
        mesh_rows[n] = row
    in_slot = lambda pid, slot: [n for n in names[pid] if meshes[n][0][0] == slot]  # noqa: E731

    def worn(slot, option):
        """Meshes of a head option: those every colourway shares, and the fixed colourway per outfit that wears it."""
        ways = {ks.short_id(r["id"]): [n for n in in_slot(r["id"], slot) if meshes[n][0][1] == option] for r in recipes}
        ways = {k: v for k, v in ways.items() if v}
        common = [n for n in ordered if all(n in v for v in ways.values())]
        return {"meshes": common, "byOutfit": {k: [n for n in v if n not in common] for k, v in ways.items()},
                "defaultOutfit": next(iter(ways))}

    common_body = [n for n in ordered if all(n in in_slot(r["id"], "body") for r in recipes if r["id"] not in
                                             {pid for pid, _p in overrides})]
    hex3 = lambda c: [round(x * 255) for x in c]  # noqa: E731
    descriptions = {o["option"]: o.get("description", "") for n in ("face", "beard", "headgear") for o in slots[n]["options"]}
    outfit_of = {ks.short_id(r["id"]): {"name": r.get("name", r["id"]), "hipHeight": docs[r["id"]]["hipHeightStuds"],
                                        "replacesBody": sorted(p for pid, p in overrides if pid == r["id"]),
                                        "meshes": in_slot(r["id"], "outfit")} for r in recipes}
    manifest = {
        "race": key, "label": RACES[key], "glb": glb_path.name, "triangleMax": {"mesh": worst, "triangles": tris},
        "body": {p: {"size": body[p]["heroBodyPartSizeStuds"], "attachments": body[p]["attachmentsRelativeToCentre"]} for p in PARTS},
        "meshes": mesh_rows,
        "slots": {
            "body": {"meshes": common_body},
            "face": {"default": slots["face"]["default"], "order": options["face"],
                     "options": {f: {"description": descriptions[f], "meshes": face_names[f]} for f in options["face"]}},
            "hair": {"inSlot": "headgear", "options": ["dwarf_topknot"]},  # a helmet or cap replaces the hair
            "beard": {"default": slots["beard"]["default"], "order": options["beard"],
                      "options": {o: worn("beard", o) for o in options["beard"]}},
            "headgear": {"default": slots["headgear"]["default"], "order": [*options["headgear"], "none"],
                         "options": {**{o: worn("headgear", o) for o in options["headgear"]},
                                     "none": {"meshes": [], "byOutfit": {}}}},
            "outfit": {"default": ks.short_id(recipes[0]["id"]), "order": list(outfit_of), "options": outfit_of},
        },
        "skinTones": {r["skinTone"]: {"skin": hex3(tints_by[r["id"]]["skin"]), "skinShade": hex3(tints_by[r["id"]]["skinShade"])}
                      for r in recipes},
        "presets": [{"id": r["id"], "outfit": ks.short_id(r["id"]), "face": slots["face"]["default"],
                     "beard": next(meshes[n][0][1] for n in in_slot(r["id"], "beard")),
                     "headgear": next((meshes[n][0][1] for n in in_slot(r["id"], "headgear")), "none"),
                     "skinTone": r["skinTone"], "hair": hex3(tints_by[r["id"]]["hair"]),
                     "hairSide": hex3(tints_by[r["id"]]["hairSide"])} for r in recipes],
    }
    text = ("--!strict\n-- Generated by tools/gen/characters/export_hero.py --kit. Studs, Roblox axes (front -Z, left -X).\n"
            "-- body: transparent R15 part size and attachments. meshes: offset = mesh centre relative to the body part centre.\n"
            "-- MeshPart.Color: tint skin/skinShade from skinTones, hair/hairSide in RGB 0-255, white for fixed meshes.\n"
            "-- byOutfit: fixed colourway of a beard or headgear under that outfit, else the one of defaultOutfit.\n"
            f"return {ks.lua(manifest)}\n")
    assert len(text) < 200_000, "manifest is over the 200000 character limit of Script.Source"
    (out / "KitManifest.luau").write_text(text, encoding="utf-8", newline="\n")
    print(f"KIT {key}: {len(ordered)} meshes, {size} bytes, max {tris} triangles ({worst}), "
          f"{sum(expected.values())} triangles in all, manifest {len(text)} characters, warnings {sorted(warn)}")


if __name__ == "__main__":
    default_sub = "kit" if args.kit else "roster" if args.all else ""
    out = Path(args.out).resolve() if args.out else REPO / "assets/export/race-heroes-v1" / default_sub
    out.mkdir(parents=True, exist_ok=True)
    if args.kit:
        export_kit(out)
    elif args.all:
        export_races(out)
    else:
        export_one(out)
