"""Export assembled heroes (collection 'VARIANT | <recipe id>') as GLB plus JSON for a Roblox test upload.

One hero, 15 meshes named after the R15 part:

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_hero.py -- --recipe hero_dwarf_v1 [--spec FILE] [--blend FILE] [--out DIR]

All kit presets (ids orc_*, dwarf_*, elf_m_*, elf_f_*; the hero_* prototypes are left out), one GLB per race with meshes
named <presetId>__<Part>, one JSON per race and one RosterManifest.luau over every roster_*.json in the output folder:

  ... --python tools/gen/characters/export_hero.py -- --all [--race orc,dwarf] [--spec FILE] [--out DIR]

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

REPO = Path(__file__).resolve().parents[3]
ap = argparse.ArgumentParser(prog="export_hero.py")
mode = ap.add_mutually_exclusive_group(required=True)
mode.add_argument("--recipe")
mode.add_argument("--all", action="store_true", help="every kit preset, one GLB per race")
ap.add_argument("--race", help="with --all: comma list of orc, dwarf, elf_m, elf_f")
ap.add_argument("--spec")
ap.add_argument("--blend")
ap.add_argument("--out")
args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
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


out = Path(args.out).resolve() if args.out else REPO / "assets/export/race-heroes-v1" / ("roster" if args.all else "")
out.mkdir(parents=True, exist_ok=True)
if args.all:
    export_races(out)
else:
    export_one(out)
