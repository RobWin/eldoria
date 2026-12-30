"""The cape of a figure as ONE skinned mesh (flex_cloak) on a small bone chain, as GLB + JSON at stud scale: elf man, human lion knight or human in leather armour.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_robelior_cloak.py -- --out DIR [--figure elf|human_m_knight|human_m_leather] [--preview DIR] [--version vN] [--date YYYYMMDD] [--res N] [--samples N]

Every mesh of slot "cape" (cloth, gold border, emblem, hem leaves; UpperTorso and LowerTorso pieces) is joined into one mesh named flex_cloak
with its vertex colours, so nothing splits at the waist. The figure to wear the elf cloak on: export_robelior_race_figure.py --without-cape.
The cape of the knight replaces the two rigid cape meshes of the modular kit (cloth entry of KitManifestRobeliorHumanMKnight.luau, written by
export_robelior_kit.py), the plain brown cape of the leather armour those of KitManifestRobeliorHumanMLeather.luau (export_robelior_leather.py).
Both are measured from the UpperTorso centre of the kit rig, and the rolled collar hangs on CloakRoot alone.
Bones: CloakRoot at the shoulder line, Cloak_{L,M,R}{1,2,3} chains (L = character's left = +x Blender = -X Roblox). Weights are a function of
(x, z) only, so the emblem and leaves follow the cloth under them; they start at the top edge of the cloth.
STUD SCALE: 1 exported unit = 1 stud. Resizing an imported skinned MeshPart does not move its bones, so the game never resizes it.
The JSON of the elf is an input of export_race_figure_manifest.py. Pictures: the caped figure (front, side, back, three-quarter) and the cloak alone at rest
and bent. Output files are created exclusively. Until 2026-12-29 this was the spike spike_flex_cloak.py (test asset spike_flexcloak_elf_v3).
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Quaternion, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_hero as eh  # noqa: E402
import export_robelior_figure as F  # noqa: E402
import export_robelior_kit as K  # noqa: E402
import export_robelior_race_figure as X  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_human as R  # noqa: E402
import robelior_leather as L  # noqa: E402
from export_lowpoly_kit import linear  # noqa: E402

STUD = 1.0  # exported 1 unit = 1 stud: resizing an imported skinned mesh does not rescale its bones
DATE = "20261229"
COLS = (("L", 1.0), ("M", 0.0), ("R", -1.0))     # name, sign of x in Blender axes (+x = character's left)
XC = 0.9                                         # column centre distance (studs)
BEND = 25.0


# ---------------------------------------------------------------- figures: rig, meshes with final colours, height of the floor, collar
def elf():
    q = X.RACES["elf"]()
    ref = lambda slot, option: (X.T.rgb(q["hairs"][option][2]),) * 2  # noqa: E731
    meshes = X.bake_colours(X.pick(q["meshes"], q["look"], q["worn"]), q["skin"], ref)
    return dict(name="elf", race="elf_m", preview="elf-cloak", rig=q["rig"], meshes=meshes, floor=float(min(m["v"][:, 2].min() for m in meshes.values())), cfg=None,
                units="in figure space, Y=0 on the floor of the full figure")


def kit_cape(name, preview, cfg, option):
    """The cape option of an outfit of the modular human kit, joined from its two rigid pieces, on the figure that wears that outfit."""
    base, rig = R.base_rig(), R.Rig(R.fit_scales(cfg["fit"]))
    f = R.Frame(base, rig)
    meshes, top = {}, None
    for build in cfg["builders"]:
        kit = build(f)
        kit.rows = {k: v for k, v in kit.rows.items() if F.wanted(k, cfg)}
        meshes.update(K.bake_kit(kit, base, rig))                 # places the components on the race rig, their order stays
        top = kit.rows.get(("cape", option, "UpperTorso", "fixed"), top)
    edge = float(top[0].v[:, 2].max())                            # the first component is the cloth
    rolls = [float(q.v[:, 2].max()) > edge + .05 for q in top]
    assert sum(rolls) == 2 and rolls[-2:] == [True, True], ("the rolled collar (hood and lining) is not found", rolls)
    meshes[K.ks.mesh_name("cape", option, "UpperTorso", "fixed", None)]["root"] = np.repeat(rolls, [len(q.v) for q in top])
    # the joined cape must fill exactly the box of the two rigid pieces of the manifest
    pieces = [K.part_info(rig, m, n) for n, m in meshes.items() if m["key"][0] == "cape"]
    assert sorted(p["part"] for p in pieces) == ["LowerTorso", "UpperTorso"]
    centre = [np.array(F.rob(np.array(rig.centre[p["part"]][:]))) + p["offset"] for p in pieces]
    half = [np.array(p["size"]) / 2 for p in pieces]
    lo, hi = np.min([c - h for c, h in zip(centre, half)], 0), np.max([c + h for c, h in zip(centre, half)], 0)
    cloth = K.cape_cloth(rig, meshes, 0)                          # only its box is used
    assert np.abs(hi - lo - cloth["size"]).max() < .0005, ("size", hi - lo, cloth)
    assert np.abs((hi + lo) / 2 - F.rob(np.array(rig.centre["UpperTorso"][:])) - cloth["offset"]).max() < .0005, ("offset", (hi + lo) / 2, cloth)
    return dict(name=name, race="human_m", preview=preview, rig=rig, meshes=meshes, floor=0.0, cfg=cfg, edge=edge, cloth=cloth,
                units="in the space of the kit rig, Y=0 on its floor")


def human_m_knight():
    return kit_cape("human_m_knight", "human-knight-cape", F.human(), "lion_blue")


def human_m_leather():
    return kit_cape("human_m_leather", "human-leather-cape", dict(F.human(), builders=(R.build_base, L.build), knight=L.OPTIONS), L.CAPE["option"])


FIGURES = {"elf": elf, "human_m_knight": human_m_knight, "human_m_leather": human_m_leather}


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def join(meshes):
    v, c, f, loops, off = [], [], [], [], 0
    for n in sorted(meshes):
        m = meshes[n]
        v.append(m["v"])
        c.append(F.final_colour(m, None))
        f.append(m["f"] + off)
        loops.append(np.asarray(m["loops"]))
        off += len(m["v"])
    f, loops = np.vstack(f), np.vstack(loops)
    assert len(loops) == 3 * len(f)
    root = np.concatenate([meshes[n].get("root", np.zeros(len(meshes[n]["v"]), bool)) for n in sorted(meshes)])
    return dict(v=np.vstack(v), c=np.vstack(c), f=f, loops=loops, root=root)


def weights(v, ztop, zhem, root):
    """(n, 10) weights: column 0 = CloakRoot, then L1..L3, M1..M3, R1..R3. Smooth in x and z only; root: vertices of CloakRoot alone."""
    t = np.maximum((ztop - v[:, 2]) / (ztop - zhem) * 3, 0)       # 0 top edge of the cloth and above .. 3 hem
    t[root] = 0
    wz = np.zeros((len(v), 4))                                    # nodes at t = 0 (root), 1, 2, 3
    for i in range(4):
        wz[:, i] = np.clip(1 - np.abs(t - i), 0, 1)
        wz[:, i] = smooth(wz[:, i])
    wz /= wz.sum(1, keepdims=True)
    xs = np.clip(v[:, 0], -XC, XC)                                # outside the outer columns: fully L / R
    wx = np.stack([smooth(np.clip(1 - np.abs(xs - XC) / XC, 0, 1)), smooth(np.clip(1 - np.abs(xs) / XC, 0, 1)), smooth(np.clip(1 - np.abs(xs + XC) / XC, 0, 1))], 1)
    wx /= wx.sum(1, keepdims=True)
    w = np.zeros((len(v), 10))
    w[:, 0] = wz[:, 0]
    for ci in range(3):
        for r in range(1, 4):
            w[:, 1 + ci * 3 + r - 1] = wx[:, ci] * wz[:, r]
    # at most four influences, normalised
    for i in range(len(w)):
        row = w[i]
        keep = np.argsort(row)[-4:]
        mask = np.zeros(10, bool)
        mask[keep] = True
        row[~mask] = 0
        row[row < 1e-3] = 0
        row /= row.sum()
    return w


def build_rig(m, ztop, zhem):
    v = m["v"][~m["root"]]
    names = ["CloakRoot"] + [f"Cloak_{c}{r}" for c, _ in COLS for r in (1, 2, 3)]
    arm = bpy.data.armatures.new("flex_cloak_armature")
    ao = bpy.data.objects.new("flex_cloak_armature", arm)
    bpy.context.scene.collection.objects.link(ao)
    bpy.context.view_layer.objects.active = ao
    ao.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    zs = [ztop - (ztop - zhem) * i / 3 for i in range(4)]

    def ymean(x0, z0, z1):
        sel = (np.abs(v[:, 0] - x0) < .5) & (v[:, 2] <= z0 + .05) & (v[:, 2] >= z1 - .05)
        return float(v[sel, 1].mean()) if sel.any() else float(v[:, 1].mean())
    heads = {}
    y_top = ymean(0, zs[0], zs[1])
    eb = arm.edit_bones.new("CloakRoot")
    heads["CloakRoot"] = (0.0, y_top, ztop)
    eb.head, eb.tail = Vector((0, y_top, ztop)) * STUD, Vector((0, y_top, ztop - .3)) * STUD
    root = eb
    for cn, sign in COLS:
        x = sign * XC
        parent = root
        for r in (1, 2, 3):
            n = f"Cloak_{cn}{r}"
            y0, y1 = ymean(x, zs[r - 1], zs[r]), ymean(x, zs[r], zs[r] - .01) if r < 3 else ymean(x, zs[2], zs[3])
            b = arm.edit_bones.new(n)
            b.head, b.tail = Vector((x, y0, zs[r - 1])) * STUD, Vector((x, y1, zs[r])) * STUD
            b.parent = parent
            b.roll = 0
            heads[n] = (x, y0, zs[r - 1])
            parent = b
    bpy.ops.object.mode_set(mode="OBJECT")
    return ao, names, heads


def make_mesh_object(m):
    o = F.make_object("flex_cloak", dict(m, v=m["v"] * (STUD / eh.STUD)))  # make_object scales by eh.STUD
    return o


def apply_weights(o, ao, names, w):
    for n in names:
        o.vertex_groups.new(name=n)
    for j, n in enumerate(names):
        idx = np.nonzero(w[:, j] > 0)[0]
        # group-wise, one weight value at a time is slow; add per vertex
        vg = o.vertex_groups[n]
        for i in idx:
            vg.add([int(i)], float(w[i, j]), "REPLACE")
    o.parent = ao
    mod = o.modifiers.new("Armature", "ARMATURE")
    mod.object = ao


def pose(ao, deg):
    bpy.context.view_layer.objects.active = ao
    bpy.ops.object.mode_set(mode="POSE")
    for pb in ao.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion((1, 0, 0, 0))
        if pb.name != "CloakRoot" and deg:
            axis = pb.bone.matrix_local.to_3x3().inverted() @ Vector((1, 0, 0))     # armature +X in the bone's rest frame
            pb.rotation_quaternion = Quaternion(axis.normalized(), math.radians(deg))
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.context.view_layer.update()


def export_glb(o, ao, glb):
    assert not glb.exists(), f"{glb} exists; never overwrite"
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    ao.select_set(True)
    bpy.context.view_layer.objects.active = ao
    bpy.ops.export_scene.gltf(filepath=str(glb), export_format="GLB", use_selection=True, export_apply=False, export_yup=True, export_normals=True,
                              export_materials="NONE", export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True,
                              export_animations=False, export_skins=True, export_cameras=False, export_lights=False)


def glb_summary(path):
    data = path.read_bytes()
    n = int.from_bytes(data[12:16], "little")
    doc = json.loads(data[20:20 + n])
    prim = doc["meshes"][0]["primitives"][0]["attributes"]
    return {"attributes": sorted(prim), "skins": len(doc.get("skins", [])), "joints": [doc["nodes"][j]["name"] for j in doc["skins"][0]["joints"]],
            "meshNames": [mm["name"] for mm in doc["meshes"]]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--figure", default="elf", choices=sorted(FIGURES))
    ap.add_argument("--preview", help="default: assets/previews/characters-robelior-<figure>-<version> (ignored by git)")
    ap.add_argument("--version", default="v1")
    ap.add_argument("--date", default=DATE)
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=40)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:])
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    stem = f"robelior_cloak_{a.figure}-{a.version}-{a.date}"
    glb, js = out / f"{stem}.glb", out / f"{stem}.json"
    for p in (glb, js):
        assert not p.exists(), f"{p} exists; never overwrite"
    bpy.ops.wm.read_factory_settings(use_empty=True)
    q = FIGURES[a.figure]()
    preview = Path(a.preview or X.PREVIEWS / f"characters-robelior-{q['preview']}-{a.version}").resolve()
    baked, floor = q["meshes"], q["floor"]
    cape = {n: dict(m, v=m["v"] - np.array([0, 0, floor])) for n, m in baked.items() if m["key"][0] == "cape"}
    log = [f"CAPE {n} part={m['key'][2]} tris={len(m['f'])}" for n, m in sorted(cape.items())]
    m = join(cape)
    tris = len(m["f"])
    log.append(f"JOINED triangles {tris}, vertices {len(m['v'])}")
    assert tris <= F.HARD_LIMIT, ("over the triangle limit", tris)
    v = m["v"]
    ztop, zhem = q.get("edge", float(v[:, 2].max())), float(v[:, 2].min())
    mn, mx = v.min(0), v.max(0)
    centre = F.rob((mn + mx) / 2)
    ut = F.rob(np.array(q["rig"].centre["UpperTorso"][:]) - np.array([0, 0, floor]))
    w = weights(v, ztop, zhem, m["root"])
    assert (np.count_nonzero(w, 1) <= 4).all() and np.allclose(w.sum(1), 1)
    top_edge = (v[:, 2] > ztop - .02) | m["root"]
    assert (w[top_edge, 0] > .999).all(), "top edge and collar must be fully CloakRoot"
    assert not w[m["root"], 1:].any(), "the collar must not follow the chains"
    o = make_mesh_object(m)
    ao, names, heads = build_rig(m, ztop, zhem)
    apply_weights(o, ao, names, w)
    export_glb(o, ao, glb)
    summ = glb_summary(glb)
    log.append(f"GLB {summ}")
    rel = lambda p: [round(float(c1 - c2), 4) for c1, c2 in zip(F.rob(np.array(p)), centre)]  # noqa: E731
    relu = lambda p: [round(float(c1 - c2), 4) for c1, c2 in zip(F.rob(np.array(p)), ut)]  # noqa: E731
    doc = {
        "id": stem, "race": q["race"], "kind": "cloak", "hostPart": "UpperTorso", "glb": glb.name, "meshName": "flex_cloak", "triangles": tris, "vertices": int(len(v)),
        "units": "studs; Roblox axes (X wide, character-left = -X, Y up, Z depth) " + q["units"],
        "sizeStuds": [round(float(q_), 4) for q_ in (mx - mn)[[0, 2, 1]]], "centreStuds": centre,
        "offsetFromUpperTorsoCentreStuds": [round(a_ - b_, 4) for a_, b_ in zip(centre, ut)],
        "boneHeadsRelativeToMeshCentreStuds": {n: rel(h) for n, h in heads.items()},
        "boneHeadsRelativeToUpperTorsoCentreStuds": {n: relu(h) for n, h in heads.items()},
        "bones": {"root": "CloakRoot", "chains": {c: [f"Cloak_{c}{r}" for r in (1, 2, 3)] for c, _ in COLS}, "left": "L = character's left = -X Roblox = +x Blender"},
        "weights": f"smooth in (x, z); max 4 influences; top edge{' and collar' if m['root'].any() else ''} fully CloakRoot", "glbCheck": summ,
        "glbAxes": "glTF Y up, 1 unit = 1 stud (not metres), front +Z, vertex positions in figure space; never resize the imported part",
        "fileBytes": glb.stat().st_size,
    }
    if "cloth" in q:                                              # what the game reads from the manifest
        gap = np.abs(np.subtract(doc["sizeStuds"] + doc["offsetFromUpperTorsoCentreStuds"], q["cloth"]["size"] + q["cloth"]["offset"])).max()
        assert gap < .0005 and doc["meshName"] == q["cloth"]["mesh"], ("the kit manifest describes another cape", gap)
    with open(js, "x", encoding="utf-8", newline="\n") as fh:
        fh.write(json.dumps(doc, indent=1) + "\n")
    # ---- the figure without its rigid cape, with the cloak at rest in its place
    worn = X.without_cape({n: dict(mm, v=mm["v"] - np.array([0, 0, floor])) for n, mm in baked.items()})
    if q["cfg"] is None:                                          # measured on its own floor
        assert abs(min(mm["v"][:, 2].min() for mm in worn.values())) < 1e-6, "the figure without the cape stands lower"
    merged = F.merge(worn, q["cfg"])
    top_z = float(max(mm["v"][:, 2].max() for mm in merged.values()))
    o.hide_render = True
    F.render({**merged, "flex_cloak": m}, top_z, preview, a.res, a.samples)
    o.hide_render = False
    # ---- previews (after export; adds a linear "Color" layer and a material for the render only)
    me = o.data
    lin = np.vectorize(linear)(m["c"])
    col = np.ones((m["f"].size, 4), np.float32)
    col[:, :3] = lin[m["f"].reshape(-1)]
    me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER").data.foreach_set("color", col.reshape(-1))
    me.materials.append(lb.material())
    for other in list(bpy.data.objects):                          # the stage of the figure pictures
        if other not in (o, ao):
            bpy.data.objects.remove(other)
    ao.scale = (eh.STUD,) * 3                                     # the stage is built for metres
    cam, tt = lb.stage(1, a.samples)
    ctr = ((mn + mx) / 2 * eh.STUD).tolist()
    ext = float((mx - mn).max() * eh.STUD)
    for label, deg in (("rest", 0), ("bent", BEND)):
        pose(ao, deg)
        for view, az in (("back", 180), ("side", 90)):
            path = preview / f"cloak_{label}_{view}.png"
            lb.shot(cam, tt, path, ctr, (ext + .1) * 3.0, az, 5, 85, (int(a.res * .84), a.res))
    print("\n".join(log))
    print(f"CLOAK {stem}: triangles {tris}, bones {len(names)}")


if __name__ == "__main__":
    main()
