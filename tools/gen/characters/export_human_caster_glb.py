"""The three colourway casters (assets/characters/human-caster-presets.json) as ONE roster GLB for a Roblox test import:
45 R15-named meshes `<presetId>__<Part>` (3 presets x 15 parts) with sRGB vertex colours, identity nodes, no materials,
no UVs, no skins, no animations. Never saves a .blend; never uploads. Local export only.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python <this> -- export --out DIR
  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python <this> -- verify --out DIR

export builds the mage kit (tools/gen/characters/human_mage.py, imported, not changed), refuses to go on when its mesh hash is
not the one of assets/specs/characters-human-casters-v1.json, composes the three presets exactly as `--recipes ... --render`
does (assemble, add_character with the tone, hair colour and the colourway dye through object-linked material slots), bakes
the colours per corner as sRGB, joins the pieces per R15 host and writes DIR/roster_human_caster.glb, roster_human_caster.json
and RosterManifest.luau (the shape tools/roblox/test-roster/BuildRoster.luau and RosterRules.luau read, race id human_caster).
Every check below is fatal; the JSON and the manifest are written only after all of them passed.
verify re-imports the GLB into an empty scene and renders every preset (front, three-quarter, side, back) into DIR/previews.
"""
import argparse
import hashlib
import json
import math
import struct
import subprocess
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.kdtree import KDTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import human_mage as hm  # noqa: E402

hb, orc, cc = hm.hb, hm.orc, hm.cc
REPO = HERE.parents[2]
PRESETS = REPO / "assets" / "characters" / "human-caster-presets.json"
SPEC = REPO / "assets" / "specs" / "characters-human-casters-v1.json"
RACE_ID, RACE_LABEL = "human_caster", "Human caster"
GLB_NAME, JSON_NAME, LUAU_NAME = "roster_human_caster.glb", "roster_human_caster.json", "RosterManifest.luau"
STUD = 0.28
ATTR = "EldoriaBake"
PARTS = list(orc.PARTS)
MAX_FILE_BYTES = 20_000_000  # Roblox import limits
MAX_MESH_TRIANGLES = 20_000
MAX_CHARACTER_TRIANGLES = hm.MAX_CHARACTER_TRIS  # 24000
MAX_MAGE_TRIANGLES = hm.MAX_MAGE_TRIS  # 9800
MAX_PIECE_TRIANGLES = hm.MAX_PIECE_TRIS  # 4000
JOINT_GAP_WARN = 0.05  # studs
COLOUR_TOLERANCE = 1  # 8-bit steps
FORBIDDEN = tuple(hm.PREFIX + n for n in ("Wine", "Glow", "Rune", "Bone"))  # the old accents the colourways replace
NORMAL_MATCH_RADIUS = 1e-5  # m
# BuildRoster.luau: Motor6D name, parent part, child part; the Motor needs <name>RigAttachment on both parts
BUILD_ROSTER_JOINTS = [
    ("Root", "HumanoidRootPart", "LowerTorso"), ("Waist", "LowerTorso", "UpperTorso"), ("Neck", "UpperTorso", "Head"),
    ("LeftShoulder", "UpperTorso", "LeftUpperArm"), ("LeftElbow", "LeftUpperArm", "LeftLowerArm"),
    ("LeftWrist", "LeftLowerArm", "LeftHand"), ("RightShoulder", "UpperTorso", "RightUpperArm"),
    ("RightElbow", "RightUpperArm", "RightLowerArm"), ("RightWrist", "RightLowerArm", "RightHand"),
    ("LeftHip", "LowerTorso", "LeftUpperLeg"), ("LeftKnee", "LeftUpperLeg", "LeftLowerLeg"),
    ("LeftAnkle", "LeftLowerLeg", "LeftFoot"), ("RightHip", "LowerTorso", "RightUpperLeg"),
    ("RightKnee", "RightUpperLeg", "RightLowerLeg"), ("RightAnkle", "RightLowerLeg", "RightFoot"),
]


# --------------------------------------------------------------------------- helpers
def srgb(c):
    # Roblox reads COLOR_0 as sRGB, not linear as glTF says
    return [12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055 for v in c[:3]] + [1.0]


def base_colour(mat):
    assert mat is not None, "slot without material"
    assert mat.use_nodes and mat.node_tree, (mat.name, "no node tree")
    b = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    assert b is not None and not b.inputs["Base Color"].is_linked, (mat.name, "no plain Principled base colour")
    return list(b.inputs["Base Color"].default_value)[:3] + [1.0]


def rbx(v):  # Blender (x,y,z) m -> Roblox studs: X=-bx, Y=bz, Z=by (left = -X, front -Z)
    return [round(-v.x / STUD, 4), round(v.z / STUD, 4), round(v.y / STUD, 4)]


def size_rbx(mn, mx):
    d = mx - mn
    return [round(d.x / STUD, 4), round(d.z / STUD, 4), round(d.y / STUD, 4)]


def bbox(points):
    return (Vector(tuple(min(p[i] for p in points) for i in range(3))),
            Vector(tuple(max(p[i] for p in points) for i in range(3))))


def sub(a, b):
    return [round(x - y, 4) for x, y in zip(a, b)]


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def mesh_name(pid, part):
    return f"{pid}__{part}"


def load_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def git(*args):
    return subprocess.run(["git", "-C", str(REPO), *args], capture_output=True, text=True, check=True).stdout.strip()


def resolved_material(name, mat, r):
    """The material a piece's slot ends up with in render_recipes: hair colour, skin tone, then the recipe's dye map."""
    if mat == hb.HAIR:
        return f"Human_Hair_{r['hairColour'].title()}"
    if mat in (hb.SKIN, hb.STUBBLE):
        return f"{mat}_{r['tone'].title()}"
    return r["dye"].get(name, {}).get(mat, mat)


def colours8(materials):
    return {tuple(cc.PALETTE[m][0]) for m in materials}


def expected_colours(items, r, base_names):
    """Palette colours (8 bit) a preset may carry: every material of every worn piece after hair, tone and dye."""
    used = set()
    for name in [*base_names, *r["addons"]]:
        for m in set(items[name]["geo"].mats):
            used.add(resolved_material(name, m, r))
    return colours8(used), used


def base_names_of(items, r):
    base = {p: hb.PREFIX + p for p in PARTS}
    base["Head"] = hb.head_name("plain")
    for n in r["swaps"]:
        base[items[n]["host"]] = n
    return base


def spec_part_triangles(spec, items, r):
    """Triangles per R15 part from the spec's per-piece counts: the base mesh of the part plus the addons on that host."""
    base = base_names_of(items, r)
    out = {p: spec["triangles"][base[p]] for p in PARTS}
    for n in r["addons"]:
        out[items[n]["host"]] += spec["triangles"][n]
    return out


# --------------------------------------------------------------------------- GLB reading
def read_glb(path):
    data = Path(path).read_bytes()
    assert data[:4] == b"glTF", "not a GLB"
    jlen = struct.unpack_from("<I", data, 12)[0]
    g = json.loads(data[20:20 + jlen])
    off = 20 + jlen
    blen, btype = struct.unpack_from("<II", data, off)
    assert btype == 0x004E4942, "no BIN chunk"
    return data, g, data[off + 8:off + 8 + blen]


_COMPONENT = {5126: ("f", 4), 5121: ("B", 1), 5123: ("H", 2), 5125: ("I", 4), 5120: ("b", 1), 5122: ("h", 2)}
_WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def accessor(g, binary, index):
    acc = g["accessors"][index]
    fmt, size = _COMPONENT[acc["componentType"]]
    n = _WIDTH[acc["type"]]
    view = g["bufferViews"][acc["bufferView"]]
    stride = view.get("byteStride", size * n)
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    scale = {5121: 255.0, 5123: 65535.0}.get(acc["componentType"], 1.0) if acc.get("normalized") else 1.0
    out = []
    for i in range(acc["count"]):
        row = struct.unpack_from("<" + fmt * n, binary, start + i * stride)
        out.append(tuple(v / scale for v in row) if scale != 1.0 else tuple(row))
    return out


def check_glb(path, expected_tris):
    """Structure of the written file. expected_tris: mesh name -> triangles. Returns (bytes, {name: decoded info})."""
    data, g, binary = read_glb(path)
    assert len(data) <= MAX_FILE_BYTES, f"{len(data)} bytes is over the {MAX_FILE_BYTES} byte limit"
    for key in ("materials", "skins", "animations", "images", "textures", "samplers", "cameras"):
        assert key not in g, f"GLB has {key}"
    assert len(g["nodes"]) == len(expected_tris) == 45, (len(g["nodes"]), len(expected_tris))
    assert len(g["scenes"]) == 1 and sorted(g["scenes"][0]["nodes"]) == list(range(len(g["nodes"]))), "scene roots"
    names = [n["name"] for n in g["nodes"]]
    assert len(set(names)) == 45 and set(names) == set(expected_tris), sorted(set(names) ^ set(expected_tris))
    info = {}
    for node in g["nodes"]:
        assert not {"rotation", "scale", "translation", "matrix", "children", "skin"} & set(node), (node["name"], "node is not plain")
        assert g["meshes"][node["mesh"]].get("name") == node["name"], (node["name"], "mesh data name differs from the node")
        prims = g["meshes"][node["mesh"]]["primitives"]
        tris, colours, positions, normals = 0, [], [], []
        for p in prims:
            assert "COLOR_0" in p["attributes"], (node["name"], "no COLOR_0")
            assert not any(k.startswith("TEXCOORD") for k in p["attributes"]), (node["name"], "has UVs")
            assert "JOINTS_0" not in p["attributes"] and p.get("mode", 4) == 4, (node["name"], "joints or non-triangles")
            tris += g["accessors"][p["indices"]]["count"] // 3
            colours += accessor(g, binary, p["attributes"]["COLOR_0"])
            positions += accessor(g, binary, p["attributes"]["POSITION"])
            normals += accessor(g, binary, p["attributes"]["NORMAL"]) if "NORMAL" in p["attributes"] else []
        assert tris == expected_tris[node["name"]], (node["name"], tris, expected_tris[node["name"]])
        assert tris <= MAX_MESH_TRIANGLES, (node["name"], tris, "over the per-mesh limit")
        assert normals, (node["name"], "no normals")
        info[node["name"]] = {"triangles": tris, "colours": colours, "positions": positions, "vertices": len(positions)}
    return len(data), info


def decoded_palette(colours):
    return {tuple(int(round(max(0.0, min(1.0, v)) * 255)) for v in c[:3]) for c in colours}


def near(a, b, tol=COLOUR_TOLERANCE):
    return all(abs(x - y) <= tol for x, y in zip(a, b))


# --------------------------------------------------------------------------- export
def corner_data(obj):
    """[(world position, world normal, smooth vertex normal)] of every corner of a library object. Normals follow the inverse
    transpose of the object matrix (the body scale is not uniform)."""
    d, m = obj.data, obj.matrix_world
    n3 = m.to_3x3().inverted().transposed()
    return [(m @ d.vertices[loop.vertex_index].co, (n3 @ Vector(cn.vector)).normalized(),
             (n3 @ Vector(d.vertices[loop.vertex_index].normal)).normalized())
            for loop, cn in zip(d.loops, d.corner_normals)]


def export(out):
    out.mkdir(parents=True, exist_ok=True)
    presets_text = PRESETS.read_bytes()
    recipes = json.loads(presets_text)["recipes"]
    spec = load_json(SPEC)
    ids = [r["id"] for r in recipes]
    assert len(ids) == 3 and len(set(ids)) == 3, ids
    items, pieces, objs = hm.build()
    got_hash = hm.mesh_hash(pieces)
    assert got_hash == spec["meshSha256"], f"mesh hash {got_hash} differs from the casters spec {spec['meshSha256']}: STOP"
    hm.composite_objects(items, objs)
    bpy.context.view_layer.update()

    expected_names = {mesh_name(i, p): None for i in ids for p in PARTS}
    assert len(expected_names) == 45
    temps, docs, source_normals, shared_body = [], [], {}, None
    all_tris = {}
    colour_union = {}
    for r in recipes:
        pid = r["id"]
        placed, frames = hb.assemble(items, r["body"], swaps=r["swaps"], addons=r["addons"])
        col = hb.add_character(objs, placed, pid, tone=r["tone"])
        hair = f"Human_Hair_{r['hairColour'].title()}"
        for o, (name, *_rest) in zip(col.objects, placed):
            assert o.name == f"{pid} | {name}", (o.name, name)
            remap = r["dye"].get(name, {})
            for slot in o.material_slots:
                m = slot.material.name if slot.material else None
                target = hair if m == hb.HAIR else remap.get(m)
                if target:
                    slot.link = "OBJECT"
                    slot.material = cc.material(target)
        bpy.context.view_layer.update()
        base = base_names_of(items, r)
        scale = hb.BODY_TYPES[r["body"]]

        groups = {p: [] for p in PARTS}
        for name, *_rest in placed:
            groups[items[name]["host"]].append((name, col.objects[f"{pid} | {name}"]))
        assert all(groups.values()), {k: len(v) for k, v in groups.items()}
        assert sum(len(v) for v in groups.values()) == len(placed)

        exp_colours, used_materials = expected_colours(items, r, list(base.values()))
        info, contents, body_bbox_centre = {}, {}, {}
        for part, members in groups.items():
            copies = []
            for name, o in members:
                assert o.matrix_world.determinant() > 0, (name, "mirrored")
                if o.data.has_custom_normals:
                    source_normals[pid, part, name] = corner_data(o)
                me = o.data.copy()
                cols = [srgb(base_colour(s.material)) for s in o.material_slots]
                me.transform(o.matrix_world)
                if o.data.has_custom_normals:
                    # Mesh.transform leaves the custom normals (stored relative to the old surface) off by up to 5 degrees
                    # on the non-uniformly scaled robe; set the inverse-transpose normals of the source explicitly.
                    me.normals_split_custom_set([tuple(n) for _p, n, _s in source_normals[pid, part, name]])
                if name == base[part]:
                    mn, mx = bbox([v.co for v in me.vertices])
                    body_bbox_centre[part] = (mn + mx) / 2
                for a in list(me.color_attributes):
                    me.color_attributes.remove(a)
                ca = me.color_attributes.new(ATTR, "FLOAT_COLOR", "CORNER")
                data = []
                for poly in me.polygons:
                    assert poly.material_index < len(cols), (name, "polygon without slot")
                    for _ in poly.loop_indices:
                        data.extend(cols[poly.material_index])
                ca.data.foreach_set("color", data)
                for uv in list(me.uv_layers):  # vertex colours only
                    me.uv_layers.remove(uv)
                me.materials.clear()
                t = bpy.data.objects.new(f"__tmp_{pid}_{part}_{len(copies)}", me)
                bpy.context.scene.collection.objects.link(t)
                copies.append(t)
            bpy.ops.object.select_all(action="DESELECT")
            for t in copies:
                t.select_set(True)
            bpy.context.view_layer.objects.active = copies[0]
            if len(copies) > 1:
                bpy.ops.object.join()
            t = copies[0]
            final = mesh_name(pid, part)
            t.name = final
            t.data.name = final
            mod = t.modifiers.new("tri", "TRIANGULATE")
            mod.keep_custom_normals = True
            bpy.ops.object.modifier_apply(modifier=mod.name)
            assert t.name == t.data.name == final, (t.name, t.data.name, final)
            assert not t.data.uv_layers and t.data.color_attributes.get(ATTR) is not None
            temps.append(t)
            contents[part] = [n for n, _o in members]
            mn, mx = bbox([v.co for v in t.data.vertices])
            info[part] = dict(tri=len(t.data.polygons), verts=len(t.data.vertices), mn=mn, mx=mx)
            all_tris[final] = len(t.data.polygons)
        assert all(len(p.vertices) == 3 for t in temps if t.name.startswith(pid) for p in t.data.polygons)

        # triangle counts against the recipe and the spec
        part_tris = {p: info[p]["tri"] for p in PARTS}
        total = sum(part_tris.values())
        assert total == r["triangles"], (pid, total, r["triangles"])
        assert part_tris == spec_part_triangles(spec, items, r), (pid, part_tris, spec_part_triangles(spec, items, r))
        mage = {n: spec["triangles"][n] for n in r["addons"] if n.startswith(hm.PREFIX)}
        assert sum(mage.values()) <= MAX_MAGE_TRIANGLES and max(mage.values()) <= MAX_PIECE_TRIANGLES, (pid, sum(mage.values()))
        assert total <= MAX_CHARACTER_TRIANGLES, (pid, total)

        # rig numbers: the body module frames of the standing pose
        def world(part, attachment):
            rel = hb.att(part, attachment) - items[base[part]]["centre"]
            m = frames[part] @ orc.translation(tuple(rel[k] * scale[part][k] for k in range(3)))
            return orc.blender_matrix(m).translation

        meshes = {}
        for part in PARTS:
            i = info[part]
            mesh_centre = rbx((i["mn"] + i["mx"]) / 2)
            body_centre = rbx(orc.blender_matrix(frames[part]).translation)
            assert max(abs(a - b) for a, b in zip(body_centre, rbx(body_bbox_centre[part]))) < 0.002, (pid, part, "body centre")
            atts = {a: rbx(world(part, a)) for a in orc.RIG["parts"][part]["attachments"]}
            meshes[part] = {
                "meshName": mesh_name(pid, part), "sourcePieces": contents[part], "triangles": i["tri"], "vertices": i["verts"],
                "vertexColours": True, "uvs": False, "centreStudsRoblox": mesh_centre,
                "sizeStudsRoblox": size_rbx(i["mn"], i["mx"]),
                "bodyPartSizeStuds": [round(items[base[part]]["size"][k] * scale[part][k], 4) for k in range(3)],
                "bodyCentreStudsRoblox": body_centre,
                "bodyModuleCentreOffsetFromMeshCentreStudsRoblox": sub(body_centre, mesh_centre),
                "attachmentsRelativeToCentre": {a: sub(p, body_centre) for a, p in atts.items()},
            }
        # joints, hip height, largest gap (the authored rest pose against the attachments the rig is built from)
        body = {p: Vector(meshes[p]["centreStudsRoblox"]) + Vector(meshes[p]["bodyModuleCentreOffsetFromMeshCentreStudsRoblox"])
                for p in PARTS}
        at = lambda p, n: body[p] + Vector(meshes[p]["attachmentsRelativeToCentre"][n + "RigAttachment"])
        gaps = {j: (at(c, j) - at(p, j)).length for j, p, c, _a in orc.JOINTS}
        worst = max(gaps, key=gaps.get)
        floor = min(meshes[p]["centreStudsRoblox"][1] - meshes[p]["sizeStudsRoblox"][1] / 2 for p in ("LeftFoot", "RightFoot"))
        hip = round(at("LowerTorso", "Root").y - floor, 4)
        assert 0 < hip < 20, hip

        # orientation: left arm on Roblox -X, the eyes in front (-Z)
        left = info["LeftUpperArm"]["mn"] + info["LeftUpperArm"]["mx"]
        right = info["RightUpperArm"]["mn"] + info["RightUpperArm"]["mx"]
        head_obj = col.objects[f"{pid} | {base['Head']}"]
        eyes = [head_obj.matrix_world @ pl.center for pl in head_obj.data.polygons
                if head_obj.material_slots[pl.material_index].material
                and head_obj.material_slots[pl.material_index].material.name == hb.WHITE]
        assert eyes, "no eye faces on the head: orientation cannot be checked"
        eye_z = rbx(sum(eyes, Vector()) / len(eyes))[2]
        orient = {"leftUpperArmCentreStudsRoblox": rbx(left / 2), "rightUpperArmCentreStudsRoblox": rbx(right / 2),
                  "leftArmIsRobloxNegativeX": bool(rbx(left / 2)[0] < 0 < rbx(right / 2)[0]),
                  "eyesMeanZStudsRoblox": eye_z, "headBodyCentreZStudsRoblox": meshes["Head"]["bodyCentreStudsRoblox"][2]}
        orient["faceFrontIsRobloxNegativeZ"] = bool(eye_z < orient["headBodyCentreZStudsRoblox"] - 0.2)
        assert orient["leftArmIsRobloxNegativeX"] and orient["faceFrontIsRobloxNegativeZ"], orient
        docs.append({
            "id": pid, "name": f"{RACE_LABEL} ({r['colourway']})", "recipeId": pid, "colourway": r["colourway"], "body": r["body"],
            "skinTone": r["tone"], "hairColour": r["hairColour"], "slots": r["slots"], "totalTriangles": total,
            "mageTriangles": sum(mage.values()), "hipHeightStuds": hip,
            "largestJointGapStuds": {"joint": worst, "studs": round(gaps[worst], 4)},
            "boundingBoxStudsRoblox": None, "orientationCheck": orient, "meshes": meshes,
            "expectedColours8bit": sorted(exp_colours), "_exp": exp_colours, "_materials": sorted(used_materials)})
        if gaps[worst] > JOINT_GAP_WARN:
            docs[-1]["warning"] = f"joint {worst}: attachments are {gaps[worst]:.3f} studs apart in the authored pose"
        mn, mx = bbox([p for i in info.values() for p in (i["mn"], i["mx"])])
        docs[-1]["boundingBoxStudsRoblox"] = {"size": size_rbx(mn, mx), "centre": rbx((mn + mx) / 2)}
        assert abs(mn.z) < 1e-4, (pid, "feet not on the floor", mn.z)
        # the body (rig) must be the same for all presets: size and attachments
        bodies = {p: (meshes[p]["bodyPartSizeStuds"], meshes[p]["attachmentsRelativeToCentre"]) for p in PARTS}
        shared_body = shared_body or bodies
        assert bodies == shared_body, (pid, "body differs from the first preset")
        print("PRESET", pid, "tris", total, "mage", sum(mage.values()), "hip", hip, "joint gap", docs[-1]["largestJointGapStuds"])

    # rig attachments BuildRoster needs
    body = shared_body
    for joint, parent, child in BUILD_ROSTER_JOINTS:
        need = joint + "RigAttachment"
        if parent != "HumanoidRootPart":
            assert need in body[parent][1], (joint, parent, "attachment missing")
        assert need in body[child][1], (joint, child, "attachment missing")
    assert "RootRigAttachment" in body["LowerTorso"][1]
    assert [(j, p, c) for j, p, c, _a in orc.JOINTS] == BUILD_ROSTER_JOINTS[1:] or \
        sorted((j, p, c) for j, p, c, _a in orc.JOINTS) == sorted(BUILD_ROSTER_JOINTS[1:]), "orc.JOINTS differs from BuildRoster JOINTS"

    # write the GLB
    glb = out / GLB_NAME
    bpy.ops.object.select_all(action="DESELECT")
    for t in temps:
        t.select_set(True)
    bpy.context.view_layer.objects.active = temps[0]
    bpy.ops.export_scene.gltf(
        filepath=str(glb), export_format="GLB", use_selection=True, export_apply=False, export_yup=True,
        export_normals=True, export_texcoords=False, export_materials="NONE", export_vertex_color="ACTIVE",
        export_active_vertex_color_when_no_material=True, export_animations=False, export_skins=False,
        export_cameras=False, export_lights=False)
    size, decoded = check_glb(glb, all_tris)

    # decoded colours: only the palette colours of the preset, none of the old accents
    forbidden = colours8(FORBIDDEN)
    for doc in docs:
        pid = doc["id"]
        seen = set()
        for part in PARTS:
            got = decoded_palette(decoded[mesh_name(pid, part)]["colours"])
            seen |= got
            for c in got:
                assert any(near(c, e) for e in doc["_exp"]), (pid, part, c, "colour not in the preset palette")
                assert not any(near(c, f) for f in forbidden if not any(near(f, e) for e in doc["_exp"])), (pid, part, c, "old accent")
        assert not any(near(f, c) for f in forbidden for c in seen), (pid, "an old accent colour is in the GLB")
        doc["decodedColours8bit"] = sorted(seen)
        doc["colourwayColours8bit"] = {k: list(cc.PALETTE[hm.PREFIX + hm_manifest()["colourways"]["ways"][doc["colourway"]][k]][0])
                                       for k in ("base", "shade", "trim")}
        for k, rgb in doc["colourwayColours8bit"].items():
            assert any(near(c, rgb) for c in seen), (pid, k, rgb, "colourway colour is not in the GLB")
        del doc["_exp"]
        del doc["_materials"]
    # left arm on -X in the file itself (glTF -> Roblox: X = -gx)
    for doc in docs:
        pid = doc["id"]
        centre = lambda part: sum(p[0] for p in decoded[mesh_name(pid, part)]["positions"]) / decoded[mesh_name(pid, part)]["vertices"]
        assert -centre("LeftUpperArm") < 0 < -centre("RightUpperArm"), (pid, "left arm is not on Roblox -X in the GLB")

    # custom normals survive: re-import the file and compare with the source (inverse transpose of the object matrix)
    for t in temps:
        me = t.data
        bpy.data.objects.remove(t)
        bpy.data.meshes.remove(me)
    bpy.ops.import_scene.gltf(filepath=str(glb))
    imported = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH" and o.name in all_tris}
    assert set(imported) == set(all_tris), sorted(set(all_tris) ^ set(imported))
    normal_report = []
    for (pid, part, piece), rows in sorted(source_normals.items()):
        o = imported[mesh_name(pid, part)]
        me, m = o.data, o.matrix_world
        n3 = m.to_3x3().inverted().transposed()
        tree = KDTree(len(me.vertices))
        for i, v in enumerate(me.vertices):
            tree.insert(m @ v.co, i)
        tree.balance()
        per_vertex = {}
        for loop, cn in zip(me.loops, me.corner_normals):
            per_vertex.setdefault(loop.vertex_index, []).append((n3 @ Vector(cn.vector)).normalized())
        angles, base_angles, missing = [], [], 0
        for pos, normal, smooth in rows:
            found = [vi for _co, vi, _d in tree.find_range(pos, NORMAL_MATCH_RADIUS)]
            if not found:
                missing += 1
                continue
            cand = [n for vi in found for n in per_vertex[vi]]
            angles.append(min(math.degrees(normal.angle(n, 0.0)) for n in cand))
            base_angles.append(math.degrees(normal.angle(smooth, 0.0)))
        assert missing == 0, (pid, piece, missing, "source corners without a vertex in the GLB")
        stat = {"preset": pid, "piece": piece, "part": part, "corners": len(angles),
                "importedVsSourceMaxDeg": round(max(angles), 3), "importedVsSourceMeanDeg": round(sum(angles) / len(angles), 4),
                "sourceCustomVsSmoothVertexMaxDeg": round(max(base_angles), 2),
                "sourceCustomVsSmoothVertexMeanDeg": round(sum(base_angles) / len(base_angles), 2)}
        normal_report.append(stat)
        print("NORMALS", json.dumps(stat))
        assert stat["importedVsSourceMaxDeg"] < 1.0, (stat, "custom normals did not survive")
    assert {s["piece"] for s in normal_report} >= {"Mage_Hat_Wizard", "Mage_Robe_Plain_Torso", "Mage_Robe_Plain_Skirt"}, \
        [s["piece"] for s in normal_report]

    glb_bytes = glb.read_bytes()
    doc = {
        "id": RACE_ID, "label": RACE_LABEL, "script": "tools/gen/characters/export_human_caster_glb.py",
        "status": "exported locally; not uploaded, not in Studio, not walk-tested",
        "glb": GLB_NAME, "fileBytes": len(glb_bytes), "glbSha256": sha256(glb_bytes), "meshCount": len(all_tris),
        "meshSha256": got_hash, "specMeshSha256": spec["meshSha256"], "presetsFile": "assets/characters/human-caster-presets.json",
        "presetsSha256": sha256(presets_text.replace(b"\r\n", b"\n")), "blender": bpy.app.version_string, "gitCommit": git("rev-parse", "HEAD"),
        "worktreeDirty": bool(git("status", "--porcelain")),
        "stud": "1 stud = 0.28 m",
        "axes": "positions in studs as X=-BlenderX, Y=BlenderZ, Z=BlenderY: character faces -Z, left = -X, floor Y=0. The GLB itself "
                "is glTF +Y up in metres (character faces +Z, left = +X); nodes have identity transforms, the presets overlap at the "
                "origin. How Roblox's importer orients it is NOT verified (BuildRoster measures the turn from where left and right lie).",
        "colourBake": "per-corner sRGB-encoded material base colour in COLOR_0 (object-linked hair, tone and colourway materials "
                      "resolved); no materials, no UVs, no skins, no animations; custom normals kept",
        "limits": {"maxTrianglesPerMesh": MAX_MESH_TRIANGLES, "maxTrianglesPerCharacter": MAX_CHARACTER_TRIANGLES,
                   "maxMageTriangles": MAX_MAGE_TRIANGLES, "maxTrianglesPerPiece": MAX_PIECE_TRIANGLES, "maxFileBytes": MAX_FILE_BYTES},
        "maxTrianglesPerMesh": max(({"mesh": n, "triangles": t} for n, t in all_tris.items()), key=lambda d: d["triangles"]),
        "glbVertices": {n: d["vertices"] for n, d in sorted(decoded.items())},
        "normalCheck": normal_report, "presets": docs,
    }
    (out / JSON_NAME).write_text(json.dumps(doc, indent=1) + "\n", encoding="utf-8", newline="\n")
    write_manifest(out, doc)
    print("EXPORT DONE", out, "bytes", len(glb_bytes), "sha256", doc["glbSha256"])


_MANIFEST = {}


def hm_manifest():
    if not _MANIFEST:
        _MANIFEST.update(load_json(REPO / "assets" / "characters" / "human-casters.manifest.json"))
    return _MANIFEST


def lua(v):
    if isinstance(v, str):
        return json.dumps(v)  # plain ASCII ids and names
    if isinstance(v, list):
        return "{ " + ", ".join(lua(x) for x in v) + " }"
    return repr(round(v, 4) + 0)


def write_manifest(out, doc):
    """RosterManifest.luau in the shape tools/roblox/test-roster/BuildRoster.luau and RosterRules.luau read."""
    first = doc["presets"][0]["meshes"]
    body = {p: (first[p]["bodyPartSizeStuds"], first[p]["attachmentsRelativeToCentre"]) for p in PARTS}
    lines = ["--!strict", "-- Generated by tools/gen/characters/export_human_caster_glb.py. Studs, Roblox axes (front -Z, left -X).",
             "-- body: transparent R15 part size and attachments, shared by the race. mesh: { centre relative to the body part, size }.",
             "return {", "\traces = {", "\t\t{", f"\t\t\tid = {lua(RACE_ID)},", f"\t\t\tlabel = {lua(RACE_LABEL)},", "\t\t\tbody = {"]
    for p, (size, atts) in body.items():
        inner = ", ".join(f"{k} = {lua(v)}" for k, v in atts.items())
        lines.append(f"\t\t\t\t{p} = {{ size = {lua(size)}, attachments = {{ {inner} }} }},")
    lines += ["\t\t\t},", "\t\t\tpresets = {"]
    for d in doc["presets"]:
        assert body == {p: (d["meshes"][p]["bodyPartSizeStuds"], d["meshes"][p]["attachmentsRelativeToCentre"]) for p in PARTS}, d["id"]
        lines += ["\t\t\t\t{", f"\t\t\t\t\tid = {lua(d['id'])},", f"\t\t\t\t\tname = {lua(d['name'])},",
                  f"\t\t\t\t\thipHeight = {lua(d['hipHeightStuds'])},", "\t\t\t\t\tmesh = {"]
        for p in PARTS:
            m = d["meshes"][p]
            off = [-v for v in m["bodyModuleCentreOffsetFromMeshCentreStudsRoblox"]]
            lines.append(f"\t\t\t\t\t\t{p} = {{ {lua(off)}, {lua(m['sizeStudsRoblox'])} }},")
        lines += ["\t\t\t\t\t},", "\t\t\t\t},"]
    text = "\n".join(lines + ["\t\t\t},", "\t\t},", "\t},", "}"]) + "\n"
    assert len(text) < 200_000, "manifest is over the 200000 character limit of Script.Source"
    (out / LUAU_NAME).write_text(text, encoding="utf-8", newline="\n")
    print(f"MANIFEST {len(doc['presets'])} presets, {len(text)} characters")


# --------------------------------------------------------------------------- verify
def verify(out):
    doc = load_json(out / JSON_NAME)
    glb = out / GLB_NAME
    assert sha256(glb.read_bytes()) == doc["glbSha256"], "GLB differs from its JSON"
    expected = {m["meshName"]: m["triangles"] for d in doc["presets"] for m in d["meshes"].values()}
    check_glb(glb, expected)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    bpy.ops.import_scene.gltf(filepath=str(glb))
    meshes = [o for o in scene.objects if o.type == "MESH"]
    assert sorted(o.name for o in meshes) == sorted(expected), "re-imported mesh names differ"

    def material(name, attribute):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        tree = mat.node_tree
        bsdf = tree.nodes.get("Principled BSDF")
        bsdf.inputs["Roughness"].default_value = 0.7
        att = tree.nodes.new("ShaderNodeAttribute")  # decode the sRGB-encoded vertex colour, as Roblox shows it
        att.attribute_name = attribute
        gamma = tree.nodes.new("ShaderNodeGamma")
        gamma.inputs["Gamma"].default_value = 2.2
        tree.links.new(att.outputs["Color"], gamma.inputs["Color"])
        tree.links.new(gamma.outputs["Color"], bsdf.inputs["Base Color"])
        return mat

    for o in meshes:
        assert o.data.color_attributes and not o.data.uv_layers, (o.name, "vertex colour or UVs")
        o.data.materials.clear()
        o.data.materials.append(material(o.name, o.data.color_attributes[0].name))
    bpy.context.view_layer.update()
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.device = "CPU"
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
    pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    mn, mx = bbox(pts)
    centre = (mn + mx) / 2
    preview = out / "previews"
    preview.mkdir(parents=True, exist_ok=True)
    resolution = (800, 1250)
    written = []
    for d in doc["presets"]:  # one preset at a time: they overlap at the origin
        for o in meshes:
            o.hide_render = o.hide_viewport = not o.name.startswith(d["id"] + "__")
        for view, turn in (("front", 0), ("three-quarter", 38), ("side", 90), ("back", 180)):
            a = math.radians(turn)
            direction = Vector((math.sin(a), -math.cos(a), 0.0))  # turn 0: from the front (-Y)
            right = Vector((math.cos(a), math.sin(a), 0.0))
            width = max((p - centre).dot(right) for p in pts) - min((p - centre).dot(right) for p in pts)
            cam.ortho_scale = 1.1 * max(mx.z - mn.z, width * resolution[1] / resolution[0])
            co.location = centre + direction * 6
            co.rotation_euler = (math.radians(90), 0, a)
            scene.render.resolution_x, scene.render.resolution_y = resolution
            scene.render.filepath = str(preview / f"{d['id']}-{view}.png")
            bpy.ops.render.render(write_still=True)
            written.append(scene.render.filepath)
    print("VERIFY OK", json.dumps(written))


if __name__ == "__main__":
    ap = argparse.ArgumentParser(prog="export_human_caster_glb.py")
    ap.add_argument("mode", choices=("export", "verify"))
    ap.add_argument("--out", required=True)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    {"export": export, "verify": verify}[a.mode](Path(a.out).resolve())
