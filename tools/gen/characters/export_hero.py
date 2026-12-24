"""Export one assembled hero (collection 'VARIANT | <recipe id>') as a 15-mesh GLB plus JSON for a Roblox test upload.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_hero.py -- --recipe hero_dwarf_v1 [--spec FILE] [--blend FILE] [--out DIR]

The recipe is looked up in assets/specs (role "hero"); the .blend is the spec's own source and is never saved. Colours are
baked per corner as sRGB, because Roblox reads COLOR_0 as sRGB. Attachments and sizes in the JSON are final studs (after
the recipe's per-part body scale).
"""
import argparse
import json
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[3]
ap = argparse.ArgumentParser(prog="export_hero.py")
ap.add_argument("--recipe", required=True)
ap.add_argument("--spec")
ap.add_argument("--blend")
ap.add_argument("--out", default=str(REPO / "assets/export/race-heroes-v1"))
args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
RID = args.recipe
STUD = 0.28
COLL = f"VARIANT | {RID}"
PARTS = ["Head", "UpperTorso", "LowerTorso", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm",
         "RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]
ATTR = "EldoriaBake"


def find_spec():
    for f in [Path(args.spec)] if args.spec else sorted((REPO / "assets/specs").glob("*hero*.json")):
        s = json.loads(f.read_text(encoding="utf-8"))
        for rec in s.get("recipes", []):
            if rec["id"] == RID and rec.get("role") == "hero":
                return s, rec
    raise SystemExit(f"no hero recipe {RID} found")


spec, recipe = find_spec()
blend = Path(args.blend) if args.blend else REPO / spec["source"]
bpy.ops.wm.open_mainfile(filepath=str(blend))
out = Path(args.out).resolve()
out.mkdir(parents=True, exist_ok=True)
scales = spec["bodyTypes"][recipe["bodyType"]]["scalesByPart"]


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

coll = bpy.data.collections[COLL]
src = [o for o in coll.all_objects if o.type == "MESH"]
groups = {p: [] for p in PARTS}
for o in src:
    groups[o.name.split(" | ")[2]].append(o)
assert all(groups[p] for p in PARTS) and len(groups) == 15, groups.keys()
bpy.context.view_layer.update()
warn = set()
def bbox(objs_or_mesh_world):  # list of Vector
    xs = [v for v in objs_or_mesh_world]
    mn = Vector((min(v.x for v in xs), min(v.y for v in xs), min(v.z for v in xs)))
    mx = Vector((max(v.x for v in xs), max(v.y for v in xs), max(v.z for v in xs)))
    return mn, mx
def world_pts(o):
    return [o.matrix_world @ v.co for v in o.data.vertices]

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
        t = bpy.data.objects.new(part + "__tmp" + str(len(copies)), me)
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
    tgt.name = part; tgt.data.name = part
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

def rbx(v):  # Blender (x,y,z) m -> Roblox studs: X=-bx, Y=bz, Z=by  (proper rotation, left = -X, front -Z)
    return [round(-v.x / STUD, 4), round(v.z / STUD, 4), round(v.y / STUD, 4)]
def glb(v):  # Blender -> glTF (+Y up export): (x, z, -y), metres
    return [round(v.x, 5), round(v.z, 5), round(-v.y, 5)]
def size_rbx(mn, mx): d = mx - mn; return [round(d.x / STUD, 4), round(d.z / STUD, 4), round(d.y / STUD, 4)]
def size_glb(mn, mx): d = mx - mn; return [round(d.x, 5), round(d.z, 5), round(d.y, 5)]

hb = spec["heroBody"]["parts"]
def mul(a, b): return [round(x * y, 4) for x, y in zip(a, b)]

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
    "id": RID, "source": f"{spec['source']}, collection '{COLL}'",
    "glb": f"{RID}.glb", "script": "tools/gen/characters/export_hero.py",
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
(out / f"{RID}.json").write_text(json.dumps(doc, indent=1), encoding="utf-8", newline="\n")

bpy.ops.object.select_all(action="DESELECT")
for p in PARTS: temps[p].select_set(True)
bpy.context.view_layer.objects.active = temps[PARTS[0]]
bpy.ops.export_scene.gltf(filepath=str(out / f"{RID}.glb"), export_format="GLB", use_selection=True,
    export_apply=False, export_yup=True, export_normals=True, export_materials="NONE",
    export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True,
    export_animations=False, export_skins=False, export_cameras=False, export_lights=False)
print("EXPORT DONE", out)
