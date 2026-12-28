"""Build, check, save and render the four faceted low-poly race figures.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/lowpoly_build.py -- --race human|orc|elf|dwarf|all [--save] [--force] \
    [--render DIR] [--views front,side,back,three-quarter,bent,face] [--lineup] [--res 900] [--samples 48]

--save writes assets/source/lowpoly-<race>-v1.blend and assets/specs/lowpoly-<race>-v1.json; an existing .blend is
only replaced with --force. The .blend holds the R15 rest pose: 15 meshes with the exact Roblox part names, origin at the
R15 part centre, plus the separate weapon meshes. The posed pictures are computed by forward kinematics at the rig pivots.
Procedural own work: no external mesh or texture. Deterministic, no randomness. DRAFT concept art, not verified in Studio.
"""
import argparse
import importlib
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import lowpoly_lib as L  # noqa: E402
from lowpoly_body import GRIP, JOINTS, PARTS, REPO, RIG  # noqa: E402

V = Vector
STUD = 0.28
RACES = ["human", "orc", "elf", "dwarf"]
MAX_PART, MAX_TOTAL = 8000, 32000
BENT = {"LeftUpperArm": (-46, -38, 0), "LeftLowerArm": (-92, 0, -30), "LeftHand": (-35, 0, 0), "RightUpperArm": (25, -22, 0),
        "RightLowerArm": (-70, 0, 0), "RightHand": (35, 0, 0), "LeftUpperLeg": (-58, -5, 0), "LeftLowerLeg": (82, 0, 0),
        "LeftFoot": (-20, 0, 0), "RightUpperLeg": (18, -5, 0), "RightLowerLeg": (42, 0, 0), "RightFoot": (22, 0, 0),
        "Head": (6, 0, 22), "UpperTorso": (8, 0, -10)}


def material():
    m = bpy.data.materials.new("LowPoly_VertexColor")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = 0.72
    b.inputs["Specular IOR Level"].default_value = 0.25
    a = nt.nodes.new("ShaderNodeVertexColor")
    a.layer_name = "Color"
    nt.links.new(a.outputs["Color"], b.inputs["Base Color"])
    return m


def build(race, mat):
    F = importlib.import_module("lowpoly_" + race).build()
    rig = F["rig"]
    F["race"], F["objs"], F["dropped"] = race, {}, {}
    assert sorted(F["parts"]) == sorted(PARTS)
    root = bpy.data.objects.new(f"ROOT | lowpoly-{race}-v1", None)
    bpy.context.scene.collection.objects.link(root)
    F["root"] = root

    def obj(name, g, origin):
        me, dr = L.to_mesh(name, g, origin, STUD, mat)
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        o.parent = root
        o.location = origin * STUD
        F["objs"][name], F["dropped"][name] = o, dr
        return o
    for p in PARTS:
        obj(p, F["parts"][p], rig.centre[p])
    F["attach"] = {}
    for w in F["weapons"]:
        hp = w["hand"]
        s = 1 if hp.startswith("Left") else -1
        gp = F["wrist"] + GRIP * F["k"]
        gp = V((gp.x * s, gp.y, gp.z))
        # weapon +Z runs to the front through the fist, its X edge direction points to the knuckles
        r = Matrix.Rotation(math.radians(90 - w.get("tilt", 0)), 4, "X") @ Matrix.Rotation(math.radians(w.get("roll", 90)), 4, "Z")
        g = L.Geo().merge(w["geo"], Matrix.Translation(gp) @ r @ Matrix.Translation(V((0, 0, w.get("slide", 0)))))
        obj(w["name"], g, gp)
        F["attach"][w["name"]] = hp
    return F


def world_mats(F, pose):
    rig, M = F["rig"], {"LowerTorso": Matrix.Translation(V(pose.get("_root", (0, 0, 0)))) @ Euler([math.radians(a) for a in pose.get("LowerTorso", (0, 0, 0))]).to_matrix().to_4x4()}

    def get(p):
        if p in M:
            return M[p]
        pa = JOINTS[p][0]
        a = list(pose.get(p, (0, 0, 0)))
        if p.startswith("Right"):
            a[1], a[2] = -a[1], -a[2]
        pv = rig.pivot[p]
        M[p] = get(pa) @ Matrix.Translation(pv) @ Euler([math.radians(x) for x in a], "XYZ").to_matrix().to_4x4() @ Matrix.Translation(-pv)
        return M[p]
    for p in PARTS:
        get(p)
    return M


def set_pose(F, pose, at=(0, 0, 0), turn=0):
    M = world_mats(F, pose)
    S, Si = Matrix.Scale(STUD, 4), Matrix.Scale(1 / STUD, 4)
    T = Matrix.Translation(V(at)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    for n, o in F["objs"].items():
        p = F["attach"].get(n, n)
        c = F["rig"].centre[p] if n in PARTS else None
        rest = Matrix.Translation(F.setdefault("rest", {}).setdefault(n, o.location.copy()))
        o.matrix_world = T @ S @ M[p] @ Si @ rest
    bpy.context.view_layer.update()
    lo = min((o.matrix_world @ v.co).z for n, o in F["objs"].items() if n in PARTS for v in o.data.vertices)
    for o in F["objs"].values():
        o.matrix_world = Matrix.Translation(V((0, 0, at[2] - lo))) @ o.matrix_world
    bpy.context.view_layer.update()


def pose_worn(F, pose):
    """Like set_pose for the many meshes per part of a modular kit (export_lowpoly_kit.py): F["attach"] names their part."""
    M, S, Si = world_mats(F, pose), Matrix.Scale(STUD, 4), Matrix.Scale(1 / STUD, 4)
    for n, o in F["objs"].items():
        o.matrix_world = S @ M[F["attach"][n]] @ Si
    bpy.context.view_layer.update()
    low = min((o.matrix_world @ v.co).z for o in F["objs"].values() for v in o.data.vertices)
    for o in F["objs"].values():
        o.matrix_world = Matrix.Translation(V((0, 0, -low))) @ o.matrix_world
    bpy.context.view_layer.update()


def reset(F):
    for n, o in F["objs"].items():
        o.matrix_world = Matrix.Translation(F.get("rest", {}).get(n, o.location))


# ---------------------------------------------------------------- checks
def check(F):
    err, rep, tot = [], [], 0
    for n, o in F["objs"].items():
        me = o.data
        bm = bmesh.new()
        bm.from_mesh(me)
        nm = sum(1 for e in bm.edges if not e.is_manifold)
        inv = 0
        seen = set()
        for f0 in bm.faces:
            if f0.index in seen:
                continue
            st, vol = [f0], 0.0
            seen.add(f0.index)
            while st:
                f = st.pop()
                a, b, c = (v.co for v in f.verts)
                vol += a.dot(b.cross(c))
                for e in f.edges:
                    for q in e.link_faces:
                        if q.index not in seen:
                            seen.add(q.index)
                            st.append(q)
            inv += vol < -1e-12
        t = len(me.polygons)
        tot += t
        lo = [min(v.co[i] for v in me.vertices) / STUD for i in range(3)]
        hi = [max(v.co[i] for v in me.vertices) / STUD for i in range(3)]
        rep.append(dict(name=n, r15Part=n if n in PARTS else None, triangles=t, sizeStuds=[round(hi[0] - lo[0], 3), round(hi[2] - lo[2], 3), round(hi[1] - lo[1], 3)],
                        nonManifoldEdges=nm, inwardIslands=inv, droppedFaces=F["dropped"][n]))
        if t > MAX_PART:
            err.append(f"{n}: {t} triangles over {MAX_PART}")
        if inv:
            err.append(f"{n}: {inv} islands with inward normals")
        if len(me.materials) != 1 or not me.color_attributes.get("Color"):
            err.append(f"{n}: needs one material and the Color attribute")
        bm.free()
    if tot > MAX_TOTAL:
        err.append(f"total {tot} over {MAX_TOTAL}")
    return err, rep, tot


def save(F, rep, tot, force):
    race, rig = F["race"], F["rig"]
    aid = f"lowpoly-{race}-v1"
    blend = REPO / "assets/source" / f"{aid}.blend"
    if blend.exists() and not force:
        raise FileExistsError(f"{blend.name} exists; use --force to rebuild it")
    rob = lambda p: [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]
    allv = [(o.matrix_world @ v.co) / STUD for o in F["objs"].values() if o.name in PARTS for v in o.data.vertices]
    ext = [round(max(p[i] for p in allv) - min(p[i] for p in allv), 3) for i in (0, 2, 1)]
    mod = importlib.import_module("lowpoly_" + race)
    spec = {
        "id": aid, "category": "character-body", "race": race.capitalize(),
        "description": F.get("desc") or mod.DESC,
        "status": "concept draft; not exported to Roblox, not uploaded, not verified in Studio",
        "source": f"assets/source/{aid}.blend",
        "generator": f"tools/gen/characters/lowpoly_build.py --race {race} (+ lowpoly_{race}.py, lowpoly_body.py, lowpoly_lib.py)",
        "provenance": "procedural, own work (generated by the scripts above; no external mesh, texture or traced image). Two pictures supplied by the owner were looked at for style only (faceted flat shading; layered orc gear); their rights are unclear, so they are not in the repository and no figure was copied.",
        "license": "project licence (see LICENSE); no third-party content",
        "referenceRig": "assets/specs/r15-reference-rig.json (joint pivots = its *RigAttachment positions multiplied by partScales)",
        "units": {"blender": "metre", "studM": STUD, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
        "forwardAxisBlender": "-Y", "meshOrigin": "R15 part centre (rest pose); weapons: grip centre in the hand",
        "colouring": "vertex colours only (corner attribute 'Color', sRGB bytes), one material LowPoly_VertexColor",
        "maxTrianglesPerMesh": MAX_PART, "maxTriangles": MAX_TOTAL, "triangles": tot, "heightStuds": ext[1], "restExtentStuds": ext,
        "partScales": {p: list(rig.s[p]) for p in PARTS},
        "jointPivotsStuds": {p: rob(v) for p, v in rig.pivot.items()},
        "partCentresStuds": {p: rob(v) for p, v in rig.centre.items()},
        "collision": "none defined (visual parts only)",
        "parts": [r for r in rep if r["r15Part"]], "weapons": [dict(r, hand=F["attach"][r["name"]]) for r in rep if not r["r15Part"]],
    }
    (REPO / "assets/specs" / f"{aid}.json").write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8", newline="\n")
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(blend), compress=True, check_existing=False)


# ---------------------------------------------------------------- pictures
def stage(size, samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples, sc.cycles.use_denoising, sc.cycles.device = samples, True, "CPU"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    w = bpy.data.worlds.new("W")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (.62, .68, .80, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = .30
    out = []

    def light(n, loc, e, sz, col):
        d = bpy.data.lights.new(n, "AREA")
        d.energy, d.size, d.color = e, sz, col
        o = bpy.data.objects.new(n, d)
        sc.collection.objects.link(o)
        o.location = loc
        o.rotation_euler = (V((0, 0, .9)) - V(loc)).to_track_quat("-Z", "Y").to_euler()
        out.append(o)
    k = max(1, size)
    light("Key", (2.6 * k, -3.4 * k, 3.6 * k), 300 * k * k, 1.0, (1, .93, .82))
    light("Fill", (-3.4 * k, -2.2 * k, 1.6 * k), 55 * k * k, 2.5, (.72, .84, 1))
    light("Rim", (-1.6 * k, 3.2 * k, 3.4 * k), 150 * k * k, 1.2, (.85, .92, 1))
    # backdrop: floor with a rounded wall, follows the camera
    me = bpy.data.meshes.new("Backdrop")
    prof = [(-9, 0), (3.2, 0), (4.2, .25), (4.9, .9), (5.2, 2), (5.2, 9)]
    me.from_pydata([(x, y, z) for y, z in prof for x in (-14, 14)], [], [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(5)])
    for p in me.polygons:
        p.use_smooth = True
    m = bpy.data.materials.new("Backdrop")
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (.40, .37, .33, 1)
    m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1
    me.materials.append(m)
    o = bpy.data.objects.new("Backdrop", me)
    sc.collection.objects.link(o)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    rig = bpy.data.objects.new("Turntable", None)
    sc.collection.objects.link(rig)
    for q in out + [o, cam]:
        q.parent = rig
    return cam, rig


def shot(cam, rig, path, target, dist, az, el, lens, res):
    sc = bpy.context.scene
    rig.rotation_euler = (0, 0, math.radians(az))
    d = V((0, -math.cos(math.radians(el)), math.sin(math.radians(el))))
    cam.location = V((target[0], 0, target[2])) + d * dist
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = str(path)
    sc.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(write_still=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--race", default="all")
    ap.add_argument("--save", action="store_true")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--render")
    ap.add_argument("--views", default="front,side,back,three-quarter,bent")
    ap.add_argument("--lineup", action="store_true")
    ap.add_argument("--res", type=int, default=900)
    ap.add_argument("--samples", type=int, default=48)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:])
    races = RACES if a.race == "all" else [r for r in a.race.split(",") if r != "none"]
    figs, bad = {}, []
    for r in races:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        mat = material()
        F = build(r, mat)
        bpy.context.view_layer.update()
        err, rep, tot = check(F)
        print(f"== {r}: {tot} triangles;", ", ".join(f"{q['name']} {q['triangles']}" for q in rep))
        print("   non-manifold:", {q["name"]: q["nonManifoldEdges"] for q in rep if q["nonManifoldEdges"]}, "dropped:", {q["name"]: q["droppedFaces"] for q in rep if q["droppedFaces"]})
        print("   errors:", err)
        bad += err
        if a.save and not err:
            save(F, rep, tot, a.force)
        if a.render:
            out = Path(a.render)
            out.mkdir(parents=True, exist_ok=True)
            H = max((o.matrix_world @ v.co).z for o in F["objs"].values() if o.name in PARTS for v in o.data.vertices)
            cam, tt = stage(1, a.samples)
            for vw in a.views.split(","):
                set_pose(F, dict(BENT, **F.get("bent", {})) if vw.startswith("bent") else F["stance"])
                if vw.startswith("face"):
                    z = F["rig"].centre["Head"].z * STUD
                    shot(cam, tt, out / f"{r}-{vw}.png", (0, 0, z), 1.75, {"face": 0, "face34": 35, "faceside": 90, "faceback": 180}[vw], 2, 85, (a.res, a.res))
                    continue
                az, el = {"front": (0, 5), "side": (90, 5), "back": (180, 5), "three-quarter": (38, 9), "bent": (42, 9), "bentside": (90, 5), "bentback": (215, 9)}[vw]
                shot(cam, tt, out / f"{r}-{vw}.png", (0, 0, H * .49), H * 2.95, az, el, 85, (int(a.res * .84), a.res))
    if a.lineup:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        mat = material()
        X = {"dwarf": -1.78, "human": -.50, "orc": .68, "elf": 1.66}
        for r in RACES:
            F = build(r, mat)
            bpy.context.view_layer.update()
            set_pose(F, F["stance"], (X[r], 0, 0), 0)
        cam, tt = stage(1.35, a.samples)
        shot(cam, tt, Path(a.render) / "lineup.png", (-.14, 0, .83), 8.0, 0, 5, 62, (int(a.res * 2.1), a.res))
    if bad:
        raise SystemExit("QA failed: " + "; ".join(bad))


if __name__ == "__main__":
    main()
