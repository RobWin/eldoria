"""One human knight (male reference body, full armour, weathered man head, winged helmet) as a GLB for a Roblox
test upload: 15 R15-named meshes with sRGB vertex colours plus "Helmet" with its palette UVs. Never saves a .blend.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python <this> -- [export|verify] [--out DIR]

export writes GLB, sidecar JSON and the two helmet textures to OUT; verify re-imports the GLB into an empty scene
and renders it to assets/previews/test-export/.
--out DIR writes and reads there instead (renders in DIR/previews), leaving an earlier export alone."""
import hashlib
import json
import math
import shutil
import sys
from pathlib import Path

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
OUT = Path.home() / "Documents" / "EldoriaUpload" / "characters"
PREVIEW = REPO / "assets" / "previews" / "test-export"
NAME = "human_test_knight_v1"
TEXTURES = ("steel_new.png", "steel_battered.png")
STUD = 0.28
BODY, TONE, HELM = "reference", "medium", "Armour_Helm_Winged"
ATTR = "EldoriaBake"
PARTS = ["Head", "UpperTorso", "LowerTorso", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm",
         "RightLowerArm", "RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg",
         "RightLowerLeg", "RightFoot"]


def srgb(c):
    # Roblox reads COLOR_0 as sRGB, not linear as glTF says
    return [12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055 for v in c[:3]] + [1.0]


def base_colour(mat, warn):
    if mat is None:
        warn.add("no material")
        return [0.8, 0.8, 0.8, 1.0]
    if mat.use_nodes and mat.node_tree:
        b = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if b:
            if b.inputs["Base Color"].is_linked:
                warn.add(mat.name + " base colour linked")
            return list(b.inputs["Base Color"].default_value)[:3] + [1.0]
    return list(mat.diffuse_color)[:3] + [1.0]


def rbx(v):  # Blender (x,y,z) m -> Roblox studs: X=-bx, Y=bz, Z=by (left = -X, front -Z)
    return [round(-v.x / STUD, 4), round(v.z / STUD, 4), round(v.y / STUD, 4)]


def size_rbx(mn, mx):
    d = mx - mn
    return [round(d.x / STUD, 4), round(d.z / STUD, 4), round(d.y / STUD, 4)]


def bbox(points):
    return (Vector(tuple(min(p[i] for p in points) for i in range(3))),
            Vector(tuple(max(p[i] for p in points) for i in range(3))))


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def export():
    sys.path.insert(0, str(HERE))
    import human_people as hp
    hb, orc, cc, hbn = hp.hb, hp.orc, hp.cc, hp.hbn
    items, objs = hp.build()
    swaps, under, armour = hp.armoured(BODY, (HELM,))
    placed, frames = hb.assemble(items, hp.table(BODY), swaps=swaps, addons=[*under, *armour])
    col = hb.add_character(objs, placed, "knight", tone=TONE)
    bpy.context.view_layer.update()

    # recolours as render_helmets.column / render_armour do: hair slot brown, shirt and trousers in armour colours
    colours = hp.PEOPLE["armourColours"]
    remap = {hbn.PREFIX + hp.PEOPLE["dye"]["top"]["shirt"]["material"]: hbn.PREFIX + colours["top"],
             hbn.PREFIX + hp.PEOPLE["dye"]["legwear"]["material"]: hbn.PREFIX + colours["legwear"]}
    helmets = set(hp.helmet_meshes())  # the body armour has look UVs too, but goes out with vertex colours
    warn, groups, helmet_names = set(), {p: [] for p in [*PARTS, "Helmet"]}, []
    for name, *_rest in placed:
        o = col.objects[f"knight | {name}"]
        worn = name.startswith(hbn.PREFIX) and any(k in name for k in ("Shirt", "Sleeve", "Trousers"))
        for slot in o.material_slots:
            m = slot.material.name if slot.material else None
            target = remap.get(m) if worn else "Human_Hair_Brown" if m == hb.HAIR else None
            if target:
                slot.link, slot.material = "OBJECT", cc.material(target)
        if name in helmets:
            helmet_names.append(name)
            groups["Helmet"].append((name, o))
        else:
            groups[items[name]["host"]].append((name, o))
    assert len(helmet_names) == 1 and all(groups.values()), (helmet_names, {k: len(v) for k, v in groups.items()})

    temps, info, contents = {}, {}, {}
    for part, members in groups.items():
        copies = []
        for name, o in members:
            assert o.matrix_world.determinant() > 0, (name, "mirrored")
            me = o.data.copy()
            cols = [srgb(base_colour(s.material, warn)) for s in o.material_slots]
            me.transform(o.matrix_world)
            for a in list(me.color_attributes):
                me.color_attributes.remove(a)
            if part != "Helmet":
                ca = me.color_attributes.new(ATTR, "FLOAT_COLOR", "CORNER")
                data = []
                for poly in me.polygons:
                    c = cols[poly.material_index] if poly.material_index < len(cols) else [0.8, 0.8, 0.8, 1.0]
                    for _ in poly.loop_indices:
                        data.extend(c)
                ca.data.foreach_set("color", data)
                for uv in list(me.uv_layers):  # no textures on these parts
                    me.uv_layers.remove(uv)
            me.materials.clear()
            t = bpy.data.objects.new(f"{part}__tmp{len(copies)}", me)
            bpy.context.scene.collection.objects.link(t)
            copies.append(t)
        bpy.ops.object.select_all(action="DESELECT")
        for t in copies:
            t.select_set(True)
        bpy.context.view_layer.objects.active = copies[0]
        if len(copies) > 1:
            bpy.ops.object.join()
        t = copies[0]
        t.name = part
        t.data.name = part
        mod = t.modifiers.new("tri", "TRIANGULATE")
        mod.keep_custom_normals = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
        assert t.name == part, t.name
        temps[part] = t
        contents[part] = [n for n, _o in members]
        mn, mx = bbox([v.co for v in t.data.vertices])
        info[part] = dict(tri=len(t.data.polygons), verts=len(t.data.vertices), mn=mn, mx=mx)

    meshes = {}
    for part, i in info.items():
        meshes[part] = {
            "triangles": i["tri"], "vertices": i["verts"], "vertexColours": part != "Helmet",
            "uvs": part == "Helmet", "centreStudsRoblox": rbx((i["mn"] + i["mx"]) / 2),
            "sizeStudsRoblox": size_rbx(i["mn"], i["mx"]), "modules": contents[part],
        }

    # attachments and joints: body module frames of the standing pose
    scale = hb.BODY_TYPES[BODY]
    base = {p: hb.PREFIX + p for p in PARTS}
    base["Head"] = hb.head_name("plain")
    for n in swaps:
        base[items[n]["host"]] = n

    def world(part, attachment):
        rel = hb.att(part, attachment) - items[base[part]]["centre"]
        m = frames[part] @ orc.translation(tuple(rel[k] * scale[part][k] for k in range(3)))
        return orc.blender_matrix(m).translation

    def sub(a, b):
        return [round(x - y, 4) for x, y in zip(a, b)]

    for part in PARTS:
        body_centre = rbx(orc.blender_matrix(frames[part]).translation)
        mesh_centre = meshes[part]["centreStudsRoblox"]
        points = {a: rbx(world(part, a)) for a in orc.RIG["parts"][part]["attachments"]}
        meshes[part]["bodyCentreStudsRoblox"] = body_centre
        meshes[part]["bodyModuleCentreOffsetFromMeshCentreStudsRoblox"] = sub(body_centre, mesh_centre)
        meshes[part]["attachmentsRelativeToCentre"] = {a: sub(p, body_centre) for a, p in points.items()}
        meshes[part]["attachmentsRelativeToMeshCentre"] = {a: sub(p, mesh_centre) for a, p in points.items()}
    meshes["Helmet"]["host"] = "Head"
    meshes["Helmet"]["centreRelativeToHeadMeshCentreStudsRoblox"] = sub(
        meshes["Helmet"]["centreStudsRoblox"], meshes["Head"]["centreStudsRoblox"])

    joints = {}
    for joint, p0, p1, a in orc.JOINTS:
        w0, w1 = world(p0, a), world(p1, a)
        joints[joint] = {"part0": p0, "part1": p1, "attachment": a, "positionStudsRoblox": rbx(w0),
                         "mismatchStuds": round((w0 - w1).length / STUD, 5)}

    left = info["LeftUpperArm"]["mn"] + info["LeftUpperArm"]["mx"]
    right = info["RightUpperArm"]["mn"] + info["RightUpperArm"]["mx"]
    face = world("Head", "FaceFrontAttachment")
    checks = {"leftArmIsRobloxNegativeX": rbx(left)[0] < 0 < rbx(right)[0],
              "faceFrontIsRobloxNegativeZ": rbx(face)[2] < meshes["Head"]["bodyCentreStudsRoblox"][2]}
    assert all(checks.values()), checks
    over = {p: i["tri"] for p, i in info.items() if i["tri"] >= 20000}
    assert not over, over

    OUT.mkdir(parents=True, exist_ok=True)
    glb = OUT / f"{NAME}.glb"
    bpy.ops.object.select_all(action="DESELECT")
    for t in temps.values():
        t.select_set(True)
    bpy.context.view_layer.objects.active = temps["Head"]
    bpy.ops.export_scene.gltf(
        filepath=str(glb), export_format="GLB", use_selection=True, export_apply=False, export_yup=True,
        export_normals=True, export_texcoords=True, export_materials="NONE", export_vertex_color="ACTIVE",
        export_active_vertex_color_when_no_material=True, export_animations=False, export_skins=False,
        export_cameras=False, export_lights=False)
    textures = {}
    for tex in TEXTURES:
        shutil.copyfile(REPO / "assets" / "characters" / "human-armour-looks" / tex, OUT / tex)
        textures[tex] = sha256(OUT / tex)

    mn, mx = bbox([p for i in info.values() for p in (i["mn"], i["mx"])])
    doc = {
        "id": NAME, "glb": glb.name, "script": "tools/gen/characters/export_human_glb.py",
        "body": BODY, "head": "weathered man", "skinTone": TONE, "helmet": helmet_names[0],
        "stud": "1 stud = 0.28 m", "meshCount": len(info),
        "totalTriangles": sum(i["tri"] for i in info.values()),
        "axes": "positions in studs as X=-BlenderX, Y=BlenderZ, Z=BlenderY: character faces -Z, left = -X, floor Y=0."
                " The GLB itself is glTF +Y up in metres (character faces +Z). How Roblox's importer orients it is"
                " NOT verified.",
        "helmetTexture": "apply one of the PNGs to the MeshPart 'Helmet' (TextureID / SurfaceAppearance ColorMap);"
                         " it has no vertex colour",
        "boundingBoxStudsRoblox": {"size": size_rbx(mn, mx), "centre": rbx((mn + mx) / 2)},
        "meshes": meshes, "joints": joints, "checks": checks,
        "colourBake": "per-corner sRGB-encoded material base colour in COLOR_0; no materials",
        "sha256": {glb.name: sha256(glb), **textures}, "glbBytes": glb.stat().st_size,
        "warnings": sorted(warn),
    }
    (OUT / f"{NAME}.json").write_text(json.dumps(doc, indent=1))
    print("SUMMARY", json.dumps({"parts": {p: [i["tri"], meshes[p]["sizeStudsRoblox"]] for p, i in info.items()},
                                 "total": doc["totalTriangles"], "bbox": doc["boundingBoxStudsRoblox"],
                                 "bytes": doc["glbBytes"], "warnings": doc["warnings"],
                                 "maxJointMismatch": max(j["mismatchStuds"] for j in joints.values())}))


def verify():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    bpy.ops.import_scene.gltf(filepath=str(OUT / f"{NAME}.glb"))
    meshes = [o for o in scene.objects if o.type == "MESH"]
    assert sorted(o.name for o in meshes) == sorted([*PARTS, "Helmet"]), [o.name for o in meshes]

    def material(name, image=None, attribute=None):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        tree = mat.node_tree
        bsdf = tree.nodes.get("Principled BSDF")
        bsdf.inputs["Roughness"].default_value = 0.6
        if image:
            tex = tree.nodes.new("ShaderNodeTexImage")
            tex.image = bpy.data.images.load(str(image))
            tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        else:  # decode the sRGB-encoded vertex colour, as Roblox shows it
            att = tree.nodes.new("ShaderNodeAttribute")
            att.attribute_name = attribute
            gamma = tree.nodes.new("ShaderNodeGamma")
            gamma.inputs["Gamma"].default_value = 2.2
            tree.links.new(att.outputs["Color"], gamma.inputs["Color"])
            tree.links.new(gamma.outputs["Color"], bsdf.inputs["Base Color"])
        return mat

    helmet = None
    for o in meshes:
        o.data.materials.clear()
        if o.name == "Helmet":
            helmet = o
            assert o.data.uv_layers and not o.data.color_attributes, "Helmet needs UVs and no vertex colour"
            o.data.materials.append(material("helm", image=OUT / "steel_battered.png"))
        else:
            assert o.data.color_attributes, (o.name, "no vertex colour")
            o.data.materials.append(material(o.name, attribute=o.data.color_attributes[0].name))

    bpy.context.view_layer.update()
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 32
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("w")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.22, 0.24, 0.27, 1.0)
    bg.inputs["Strength"].default_value = 1.4
    for rot, power in (((50, 0, -35), 3.0), ((60, 0, 60), 1.2), ((50, 0, 180), 1.5)):
        light = bpy.data.lights.new("sun", "SUN")
        light.energy = power
        lo = bpy.data.objects.new("sun", light)
        lo.rotation_euler = tuple(math.radians(a) for a in rot)
        scene.collection.objects.link(lo)
    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    co = bpy.data.objects.new("cam", cam)
    scene.collection.objects.link(co)
    scene.camera = co

    def shot(file, objects, turn, resolution):
        pts = [o.matrix_world @ v.co for o in objects for v in o.data.vertices]
        mn, mx = bbox(pts)
        centre = (mn + mx) / 2
        a = math.radians(turn)
        direction = Vector((math.sin(a), -math.cos(a), 0.0))  # turn 0: from the front (-Y)
        right = Vector((math.cos(a), math.sin(a), 0.0))
        width = max((p - centre).dot(right) for p in pts) - min((p - centre).dot(right) for p in pts)
        height = mx.z - mn.z
        w, h = resolution
        cam.ortho_scale = 1.1 * (max(width, height * w / h) if w >= h else max(height, width * h / w))
        co.location = centre + direction * 6
        co.rotation_euler = (math.radians(90), 0, a)
        scene.render.resolution_x, scene.render.resolution_y = resolution
        scene.render.filepath = str(PREVIEW / file)
        bpy.ops.render.render(write_still=True)

    PREVIEW.mkdir(parents=True, exist_ok=True)
    shot("front.png", meshes, 0, (900, 1300))
    shot("three-quarter.png", meshes, 35, (900, 1300))
    helmet.hide_render = True
    shot("face.png", [o for o in meshes if o.name == "Head"], 0, (900, 900))
    shot("face-three-quarter.png", [o for o in meshes if o.name == "Head"], 35, (900, 900))
    print("VERIFY OK", PREVIEW)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--out" in args:
        OUT = Path(args.pop(args.index("--out") + 1)).resolve()
        args.remove("--out")
        PREVIEW = OUT / "previews"
    {"export": export, "verify": verify}[args[0] if args else "export"]()
