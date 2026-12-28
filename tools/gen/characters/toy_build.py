"""Build, check, save and render the toy-brick style human knight (concept).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/toy_build.py -- [--save] [--force] [--render DIR] [--views front,three-quarter,title,side,back,bent,face,empty,sword]
    [--compare HERO.glb] [--res 1200] [--samples 64]

--save writes assets/source/toy-human-v1.blend and assets/specs/toy-human-v1.json (an existing .blend only with --force).
--compare renders toy figure | low-poly human | kit hero human with one pose, camera, light and scale; HERO.glb and the
.json beside it come from export_hero.py --recipe human_m_hero_v1. title is the waist-up camera from below at his right side. Posing, light and camera: lowpoly_build.py.
Procedural own work, deterministic; DRAFT concept art, not verified in Studio.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import lowpoly_build as lb  # noqa: E402
import toy_human as H  # noqa: E402
import toy_lib as T  # noqa: E402
from lowpoly_body import JOINTS, PARTS, REPO  # noqa: E402

V, STUD, AID = Vector, lb.STUD, "toy-human-v1"
MAX_PART, MAX_TOTAL = 20000, 90000
WEAPON = "Weapon_LionSword"
AO = {"Head": (.45, .22)}                                   # strength, reach
STANCE = {"LeftUpperArm": (4, -12, 0), "LeftLowerArm": (-16, 0, 0), "LeftHand": (0, 0, 0), "RightUpperArm": (-14, -14, -8),
          "RightLowerArm": (-38, 0, -40), "RightHand": (66, 0, 0), "LeftUpperLeg": (-3, -5, 7), "RightUpperLeg": (2, -5, 10),
          "LeftFoot": (2, 5, 0), "RightFoot": (-2, 5, 0), "Head": (0, 0, 6)}
BENT = {"LeftUpperArm": (-50, -34, 0), "LeftLowerArm": (-85, 0, -25), "LeftHand": (-20, 0, 0), "RightUpperArm": (-95, -26, 0),
        "RightLowerArm": (-50, 0, 0), "RightHand": (10, 0, 0), "LeftUpperLeg": (-68, -12, 0), "LeftLowerLeg": (82, 0, 0), "LeftFoot": (-8, 0, 0),
        "RightUpperLeg": (14, -8, 0), "RightLowerLeg": (16, 0, 0), "RightFoot": (-32, 8, 0), "Head": (4, 0, 18), "UpperTorso": (8, 0, -10)}
# neutral pose for the comparison: the weapons differ, so the right arm hangs a little forward for all three
SAME = {"LeftUpperArm": (6, -12, 0), "LeftLowerArm": (-18, 0, 0), "RightUpperArm": (-6, -18, 26), "RightLowerArm": (-66, 0, 12), "RightHand": (-4, 10, 0),
        "LeftUpperLeg": (-2, -5, 6), "RightUpperLeg": (2, -5, 6), "LeftFoot": (0, 5, 0), "RightFoot": (0, 5, 0), "Head": (0, 0, 5)}


def material():
    """Glossy plastic. The Color attribute holds sRGB numbers: Cycles shows them through a gamma node, while the other output
    links them directly, because the glTF exporter writes COLOR_0 only from an attribute that feeds Base Color itself."""
    m = bpy.data.materials.new("Toy_VertexColor")
    m.use_nodes = True
    nt = m.node_tree
    a, g = nt.nodes.new("ShaderNodeVertexColor"), nt.nodes.new("ShaderNodeGamma")
    a.layer_name = "Color"
    g.inputs["Gamma"].default_value = 2.2
    nt.links.new(a.outputs["Color"], g.inputs["Color"])
    first = nt.nodes["Principled BSDF"]
    second = nt.nodes.new("ShaderNodeBsdfPrincipled")
    second.name = "Cycles BSDF"
    for b, colour in ((first, a), (second, g)):
        b.inputs["Roughness"].default_value = .58
        b.inputs["Specular IOR Level"].default_value = .5
        b.inputs["Coat Weight"].default_value = .06
        b.inputs["Coat Roughness"].default_value = .18
        nt.links.new(colour.outputs["Color"], b.inputs["Base Color"])
    export, cycles = nt.nodes["Material Output"], nt.nodes.new("ShaderNodeOutputMaterial")
    export.target, cycles.target = "ALL", "CYCLES"        # the exporter overlooks an EEVEE output
    nt.links.new(second.outputs["BSDF"], cycles.inputs["Surface"])
    cycles.is_active_output, export.is_active_output = False, True
    return m


def build(mat):
    F = H.build()
    rig = F["rig"]
    assert sorted(F["parts"]) == sorted(PARTS)
    root = bpy.data.objects.new(f"ROOT | {AID}", None)
    bpy.context.scene.collection.objects.link(root)
    F["objs"], F["attach"] = {}, {}

    def add(name, comps, origin):
        o = T.to_object(name, comps, origin, STUD, mat, *AO.get(name, ()))
        o.parent, o.location = root, origin * STUD
        F["objs"][name] = o
    for p in PARTS:
        add(p, F["parts"][p], rig.centre[p])
    name, comps, origin, hand = F["weapon"]
    add(name, comps, origin)
    F["attach"][name] = hand
    bpy.context.view_layer.update()
    return F


def check(F):
    err, rep = [], []
    for n, o in F["objs"].items():
        me = o.data
        v = np.array([q.co[:] for q in me.vertices]) / STUD
        t = len(me.polygons)
        bad = sum(1 for p in me.polygons if p.area < 1e-12)
        c = np.empty(len(me.loops) * 4, np.float32)
        me.color_attributes["Color"].data.foreach_get("color", c)
        sz = v.max(0) - v.min(0)
        bm = bmesh.new()
        bm.from_mesh(me)
        nm = sum(1 for e in bm.edges if not e.is_manifold)
        bm.free()
        rep.append(dict(name=n, triangles=t, sizeStuds=[round(float(sz[i]), 3) for i in (0, 2, 1)], nonManifoldEdges=nm))
        if t > MAX_PART:
            err.append(f"{n}: {t} triangles over {MAX_PART}")
        if bad or not np.isfinite(v).all():
            err.append(f"{n}: {bad} empty triangles or broken points")
        if c.min() < 0 or c.max() > 1 or len(me.materials) != 1:
            err.append(f"{n}: colours outside 0..1 or not one material")
        # corner normals must look to the outside of their triangle
        wrong = sum(1 for p in me.polygons if all(me.corner_normals[i].vector.dot(p.normal) < 0 for i in p.loop_indices))
        if wrong:
            err.append(f"{n}: {wrong} triangles with reversed normals")
    # joints: each pivot must lie inside both parts' boxes
    for ch, (pa, _) in JOINTS.items():
        for p in (ch, pa):
            q = (F["rig"].pivot[ch] - F["rig"].centre[p]) * STUD
            b = [V(c) for c in F["objs"][p].bound_box]
            if any(q[i] < min(c[i] for c in b) - .01 or q[i] > max(c[i] for c in b) + .01 for i in range(3)):
                err.append(f"{p}: does not reach the joint of {ch}")
    tot = sum(r["triangles"] for r in rep)
    if tot > MAX_TOTAL:
        err.append(f"total {tot} over {MAX_TOTAL}")
    return err, rep, tot


def save(F, rep, tot, force):
    blend = REPO / "assets/source" / f"{AID}.blend"
    if blend.exists() and not force:
        raise FileExistsError(f"{blend.name} exists; use --force to rebuild it")
    rig = F["rig"]
    rob = lambda p: [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]  # noqa: E731
    p = np.array([(o.matrix_world @ v.co)[:] for n, o in F["objs"].items() if n in PARTS for v in o.data.vertices]) / STUD
    ext = [round(float(q), 3) for q in (p.max(0) - p.min(0))[[0, 2, 1]]]
    spec = {
        "id": AID, "category": "character-body", "race": "Human", "description": H.DESC,
        "status": "concept draft for a style comparison; not exported to Roblox, not uploaded, not verified in Studio",
        "source": f"assets/source/{AID}.blend",
        "generator": "tools/gen/characters/toy_build.py (+ toy_human.py, toy_lib.py; rig, posing and light from lowpoly_body.py and lowpoly_build.py)",
        "provenance": "procedural, own work (generated by the scripts above; no external mesh, texture or traced image). Style and outfit follow the owner's own game title art (boxy head, tiny face, steel pauldrons with gold rims, blue scarf, lion tabard, broad sword); head shape, wig, face and fists follow the owner's own character design sheets. Both were looked at while modelling. One owner-supplied screenshot of someone else's 3D figure was looked at for the general toy look only. The title art and the design sheets are not in this repository (they are kept outside it, in the owner's design folder), and neither is the screenshot of someone else's 3D figure. Nothing was traced or projected.",
        "license": "project licence (see LICENSE); no third-party content",
        "referenceRig": "assets/specs/r15-reference-rig.json (joint pivots = its *RigAttachment positions multiplied by partScales)",
        "units": {"blender": "metre", "studM": STUD, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
        "forwardAxisBlender": "-Y", "meshOrigin": "R15 part centre (rest pose); weapon: grip centre in the hand",
        "colouring": "vertex colours only (corner attribute 'Color', FLOAT_COLOR holding sRGB numbers, soft occlusion baked in), one material Toy_VertexColor",
        "gloss": "render material only (roughness 0.58 with a very thin coat); in Roblox gloss has to come from the MeshPart material",
        "maxTrianglesPerMesh": MAX_PART, "maxTriangles": MAX_TOTAL, "triangles": tot, "heightStuds": ext[1], "restExtentStuds": ext,
        "partScales": {q: list(rig.s[q]) for q in PARTS},
        "jointPivotsStuds": {q: rob(v) for q, v in rig.pivot.items()}, "partCentresStuds": {q: rob(v) for q, v in rig.centre.items()},
        "collision": "none defined (visual parts only)",
        "parts": [r for r in rep if r["name"] in PARTS], "weapons": [dict(r, hand=F["attach"][r["name"]]) for r in rep if r["name"] not in PARTS],
    }
    (REPO / "assets/specs" / f"{AID}.json").write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8", newline="\n")
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(blend), compress=True, check_existing=False)


class HeroRig:
    def __init__(self, doc):
        rob = lambda q: V((-q[0], q[2], q[1]))  # noqa: E731
        self.centre = {p: rob(m["centreStudsRoblox"]) + rob(m["bodyModuleCentreOffsetFromMeshCentreStudsRoblox"]) for p, m in doc["meshes"].items()}
        self.pivot = {ch: self.centre[ch] + rob(doc["meshes"][ch]["attachmentsRelativeToCentre"][att + "RigAttachment"]) for ch, (_, att) in JOINTS.items()}


def hero(glb):
    """The exported kit hero as a posable figure like the others; its vertex colours are sRGB numbers too."""
    rig = HeroRig(json.loads(Path(glb).with_suffix(".json").read_text(encoding="utf-8")))
    old = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(glb))
    mat = material()
    mat.name = "Hero"
    b = mat.node_tree.nodes["Cycles BSDF"]
    b.inputs["Roughness"].default_value, b.inputs["Coat Weight"].default_value, b.inputs["Specular IOR Level"].default_value = .72, 0, .25
    F = {"rig": rig, "objs": {}, "attach": {}}
    for o in [o for o in bpy.data.objects if o not in old]:
        if o.type != "MESH":
            continue
        name = next(p for p in PARTS if o.name.split(".")[0].endswith(p))
        assert name not in F["objs"], name
        w = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = w
        mat.node_tree.nodes["Color Attribute"].layer_name = o.data.color_attributes[0].name
        o.data.materials.clear()
        o.data.materials.append(mat)
        F["objs"][name] = o
    assert len(F["objs"]) == 15
    bpy.context.view_layer.update()
    return F


def pose_hero(F, pose, at):
    M, S, Si = lb.world_mats(F, pose), Matrix.Scale(STUD, 4), Matrix.Scale(1 / STUD, 4)
    for n, o in F["objs"].items():
        o.matrix_world = Matrix.Translation(V(at)) @ S @ M[n] @ Si @ o.matrix_world
    bpy.context.view_layer.update()
    low = min((o.matrix_world @ v.co).z for o in F["objs"].values() for v in o.data.vertices)
    for o in F["objs"].values():
        o.matrix_world = Matrix.Translation(V((0, 0, -low))) @ o.matrix_world


def label(cam, text, x, y=-.165):
    c = bpy.data.curves.new("Label", "FONT")
    c.body, c.align_x, c.size = text, "CENTER", .022
    m = bpy.data.materials.new("Label")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0, 0, 0, 1)
    b.inputs["Emission Color"].default_value = (1, 1, 1, 1)
    b.inputs["Emission Strength"].default_value = 1
    c.materials.append(m)
    o = bpy.data.objects.new("Label", c)
    bpy.context.scene.collection.objects.link(o)
    o.parent, o.location = cam, (x, y, -1)
    o.visible_shadow = o.visible_diffuse = o.visible_glossy = False


def main():
    ap = argparse.ArgumentParser(prog="toy_build.py")
    ap.add_argument("--save", action="store_true")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--render")
    ap.add_argument("--views", default="front,three-quarter,title,side,back,bent,face,empty,sword")
    ap.add_argument("--compare")
    ap.add_argument("--res", type=int, default=1200)
    ap.add_argument("--samples", type=int, default=64)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    F = build(material())
    err, rep, tot = check(F)
    print(f"== {tot} triangles;", ", ".join(f"{q['name']} {q['triangles']}" for q in rep))
    print("   non-manifold edges:", {q["name"]: q["nonManifoldEdges"] for q in rep if q["nonManifoldEdges"]}, "errors:", err)
    if a.save and not err:
        save(F, rep, tot, a.force)
    if a.render:
        out = Path(a.render).resolve()
        out.mkdir(parents=True, exist_ok=True)
        cam, tt = lb.stage(1, a.samples)
        top = max((o.matrix_world @ v.co).z for n, o in F["objs"].items() if n in PARTS for v in o.data.vertices)
        for vw in [q for q in a.views.split(",") if q]:
            lb.set_pose(F, BENT if vw.startswith("bent") else STANCE)
            if vw.startswith("face"):
                z = F["rig"].centre["Head"].z * STUD
                lb.shot(cam, tt, out / f"toy-{vw}.png", (0, 0, z), 2.15, {"face": 12, "face34": -32, "facefront": 0, "faceback": 180, "faceside": -90, "facetop": 20, "faceleft": 90}[vw], 3, 85, (a.res, a.res))
                continue
            if vw == "sword":
                o = F["objs"][WEAPON]
                lb.reset(F)
                c = o.matrix_world @ (sum((V(b) for b in o.bound_box), V()) / 8)
                for n, q in F["objs"].items():
                    q.hide_render = n != WEAPON
                o.matrix_world = Matrix.Translation(V((0, 0, .75))) @ Matrix.Rotation(math.radians(90), 4, "Z") @ Matrix.Rotation(math.radians(-90), 4, "X") @ Matrix.Translation(-c) @ o.matrix_world
                o.matrix_world = Matrix.Translation(V((0, 0, .75))) @ Matrix.Rotation(math.radians(52), 4, "Y") @ Matrix.Translation(V((0, 0, -.75))) @ o.matrix_world
                lb.shot(cam, tt, out / "toy-sword.png", (0, 0, .75), 2.35, 15, 3, 85, (a.res, a.res))
                for q in F["objs"].values():
                    q.hide_render = False
                continue
            if vw == "title":
                lb.shot(cam, tt, out / "toy-title.png", (-.02, 0, top * .62), 2.25, -30, -5, 50, (int(a.res * .646), a.res))
                continue
            F["objs"][WEAPON].hide_render = vw.startswith("empty")
            az, el = {"front": (0, 3), "side": (90, 4), "sider": (-90, 4), "back": (180, 5), "three-quarter": (-32, 3), "threeleft": (35, 6), "bent": (-35, 8), "bentleft": (35, 8),
                      "empty": (-32, 3), "emptyfront": (0, 3)}[vw]
            lb.shot(cam, tt, out / f"toy-{vw}.png", (0, 0, top * .50), top * 3.05, az, el, 85, (int(a.res * .84), a.res))
            F["objs"][WEAPON].hide_render = False
    if a.compare:
        out = Path(a.render).resolve()
        lb.set_pose(F, SAME, (-1.18, 0, 0))
        G = lb.build("human", lb.material())
        bpy.context.view_layer.update()
        lb.set_pose(G, SAME, (0, 0, 0))
        K = hero(a.compare)
        pose_hero(K, SAME, (1.05, 0, 0))
        for o in [o for o in bpy.data.objects if o.name in ("Backdrop", "Cam", "Turntable", "Key", "Fill", "Rim")]:
            bpy.data.objects.remove(o)
        cam, tt = lb.stage(1.3, a.samples)
        d, lens = 6.6, 62
        lb.shot(cam, tt, out / "_x.png", (0, 0, .80), d, 0, 4, lens, (64, 40))
        (out / "_x.png").unlink()
        for t, x in (("Spielzeug-Stil", -1.18), ("Low-Poly", 0), ("Bisher im Spiel", 1.05)):
            label(cam, t, x / d * 1.0)
        lb.shot(cam, tt, out / "vergleich.png", (0, 0, .72), d, 0, 4, lens, (int(a.res * 1.65), a.res))
    if err:
        raise SystemExit("QA failed: " + "; ".join(err))


if __name__ == "__main__":
    main()
