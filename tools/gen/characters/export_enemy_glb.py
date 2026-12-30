"""Static GLB per enemy preset (orc and skeleton warriors, minotaur, cave troll, goblin, kobold, zombie, skeleton archer, bandit, orc shaman, shadow cultist, necromancer, demon, treant) for a Roblox upload. Builds every preset of the presets files through the
generators' own build_meshes / check; never opens or saves a .blend of the repository for writing and never overwrites a file.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python <this> -- [--family orc|skeleton|minotaur|cave-troll|goblin|kobold|zombie|skeleton-archer|bandit|orc-shaman|shadow-cultist|necromancer|demon|treant] [--preset ID] [--version N] [--out DIR]

Output: DIR/enemy-<preset id>-v<N>.glb, DIR defaults to %USERPROFILE%/Documents/EldoriaUpload.

SCALE: 1 stud = 1 unit in the file (the numbers in the GLB are studs). The .blend files and export_human_glb.py use metres instead
(1 stud = 0.28 m). glTF nominally counts metres, so if the Studio importer converts units, set its scale so that the model height equals the
height printed here. AXES: glTF +Y up, feet at y = 0, the character faces +Z; how Studio orients it has to be checked there.
COLOUR: COLOR_0 holds the final on-screen colour as sRGB numbers (Roblox reads it that way, see srgb() in export_human_glb.py): the baked
ratio colour with the skin / hair tint multiplied in, so MeshPart.Color stays white. No materials, no textures, no rig.
GLOW: parts for the Neon material are separate meshes with "glow" in the mesh name (eyes__skel_glow / eyes__mino_glow / eyes__troll_glow / eyes__cultist_glow __Head__fixed).

Every GLB is written to a temporary folder, read back and checked, and only then copied to DIR.
"""
import argparse
import hashlib
import importlib
import json
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
FAMILIES = {"orc": "enemy_orc_warrior", "skeleton": "enemy_skeleton_warrior", "minotaur": "enemy_minotaur", "cave-troll": "enemy_cave_troll",
            "goblin": "enemy_goblin", "kobold": "enemy_kobold", "zombie": "enemy_zombie", "skeleton-archer": "enemy_skeleton_archer",
            "bandit": "enemy_bandit", "orc-shaman": "enemy_orc_shaman", "shadow-cultist": "enemy_shadow_cultist", "necromancer": "enemy_necromancer",
            "demon": "enemy_demon", "treant": "enemy_treant"}
ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
TOL = 1.5 / 255
# palette entries that must show up unshaded or nearly so: (slot, kind, palette key); only the eyes slot may be absent (Common skeleton)
SAMPLES = {
    "orc": [("body", "skin", "skin"), ("legs", "fixed", "trousers"), ("outfit", "fixed", "cloth"), ("face", "fixed", "bone"), ("shoulders", "fixed", "pauld")],
    "skeleton": [("body", "fixed", "bone"), ("torso", "fixed", "steel"), ("cape", "fixed", "cloth"), ("eyes", "fixed", "eye")],
    "minotaur": [("body", "fixed", "skin"), ("horns", "fixed", "horn"), ("shoulders", "fixed", "steel"), ("accessory", "fixed", "cloth"), ("eyes", "fixed", "eye")],
    "cave-troll": [("body", "fixed", "skin"), ("tusks", "fixed", "tusk"), ("torso", "fixed", "leather"), ("accessory", "fixed", "hide"), ("eyes", "fixed", "eye")],
    "goblin": [("body", "fixed", "skin"), ("torso", "fixed", "leather"), ("belt", "fixed", "gold"), ("boots", "fixed", "boot")],
    "kobold": [("body", "fixed", "skin"), ("torso", "fixed", "leather"), ("belt", "fixed", "gold"), ("boots", "fixed", "boot")],
    "zombie": [("body", "fixed", "skin"), ("torso", "fixed", "leather"), ("belt", "fixed", "gold"), ("boots", "fixed", "boot")],
    "skeleton-archer": [("body", "fixed", "bone"), ("torso", "fixed", "cloth"), ("accessory", "fixed", "leather"), ("belt", "fixed", "gold")],
    "bandit": [("body", "fixed", "skin"), ("mantle", "fixed", "scarf"), ("torso", "fixed", "cloth"), ("belt", "fixed", "gold"), ("boots", "fixed", "boot")],
    "orc-shaman": [("body", "fixed", "skin"), ("cape", "fixed", "robe"), ("belt", "fixed", "gold"), ("boots", "fixed", "boot")],
    "shadow-cultist": [("torso", "fixed", "robe"), ("tasset", "fixed", "robe"), ("eyes", "fixed", "glow"), ("belt", "fixed", "gold"), ("boots", "fixed", "boot")],
    "necromancer": [("body", "fixed", "glove"), ("torso", "fixed", "robe"), ("tasset", "fixed", "robe"), ("belt", "fixed", "gold"), ("boots", "fixed", "boot")],
    "demon": [("body", "fixed", "glove"), ("cape", "fixed", "trim"), ("horns", "fixed", "horn_dk"), ("belt", "fixed", "gold"), ("boots", "fixed", "boot")],
    "treant": [("tasset", "fixed", "wood"), ("belt", "fixed", "leather"), ("belt", "fixed", "emblem"), ("boots", "fixed", "gold")],
}


def read_glb(np, path):
    """Mesh name -> (positions, colours) per triangle corner, straight from the file and independent of Blender's importer."""
    data = path.read_bytes()
    n = struct.unpack_from("<I", data, 12)[0]
    g, blob = json.loads(data[20:20 + n]), data[28 + n:]
    assert not g.get("materials") and not g.get("images"), "materials in the GLB"
    types = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}

    def read(i):
        a = g["accessors"][i]
        view = g["bufferViews"][a["bufferView"]]
        width = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[a["type"]]
        dt = np.dtype(types[a["componentType"]])
        assert view.get("byteStride", dt.itemsize * width) == dt.itemsize * width, "interleaved buffer"
        arr = np.frombuffer(blob, dt, a["count"] * width, view.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, width)
        return arr / np.iinfo(dt).max if a.get("normalized") else arr

    out = {}
    for node in g["nodes"]:
        prims = g["meshes"][node["mesh"]]["primitives"]
        assert len(prims) == 1, (node["name"], "split into several primitives")
        idx = read(prims[0]["indices"]).reshape(-1)
        at = prims[0]["attributes"]
        out[node["name"]] = read(at["POSITION"])[idx].astype(float), read(at["COLOR_0"])[idx][:, :3].astype(float)
    return out


def final_colours(gen, np, meshes, skin, hair):
    """Mesh name -> on-screen sRGB numbers per triangle corner: the same product save_blend puts (linearised) into 'Color'."""
    out = {}
    for name, m in meshes.items():
        tint = {"skin": skin, "hair": hair}.get(m["key"][3], np.ones(3))
        out[name] = (gen.X.stored_colour(m) * tint)[m["f"].reshape(-1)]
    return out


def write(bpy, np, eh, meshes, colours, path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objects = []
    for name, m in sorted(meshes.items()):
        me = bpy.data.meshes.new(name)
        me.from_pydata(m["v"].tolist(), [], m["f"].tolist())       # studs, 1 unit = 1 stud
        me.polygons.foreach_set("use_smooth", np.ones(len(m["f"]), bool))
        me.normals_split_custom_set(m["loops"].tolist())
        col = np.ones((m["f"].size, 4), np.float32)
        col[:, :3] = colours[name]
        me.color_attributes.new(eh.ATTR, "FLOAT_COLOR", "CORNER").data.foreach_set("color", col.reshape(-1))
        me.color_attributes.active_color_index = me.color_attributes.render_color_index = 0
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        assert o.name == name, (o.name, name)
        objects.append(o)
    eh.write_glb(path, objects)


def check_blend(bpy, np, blend, colours):
    """The committed .blend of the default preset: its active linear 'Color', encoded with srgb() of export_human_glb.py, must be what we export."""
    import export_human_glb as human
    with bpy.data.libraries.load(str(blend)) as (src, dst):
        dst.meshes = [n for n in src.meshes if n in colours]
    got = {me.name.split(".")[0]: me for me in dst.meshes}
    assert set(got) == set(colours), "meshes of the .blend differ from the build"
    worst = 0.0
    for name, me in got.items():
        assert me.color_attributes.active_color.name == "Color"
        raw = np.zeros(len(me.loops) * 4, np.float32)
        me.color_attributes["Color"].data.foreach_get("color", raw)
        want = np.array([human.srgb(c) for c in raw.reshape(-1, 4).tolist()])[:, :3]
        worst = max(worst, float(np.abs(want - colours[name]).max()))
    assert worst < TOL, f"colours differ from the .blend by {worst:.4f}"
    return worst


def verify(bpy, np, gen, family, meshes, colours, path):
    gen.X.eh.check_glb(path, {n: len(m["f"]) for n, m in meshes.items()})   # names, triangles, identity nodes, COLOR_0, 20000 per mesh
    raw = read_glb(np, path)
    pos_err = col_err = 0.0
    for name, m in meshes.items():
        v = m["v"][m["f"].reshape(-1)]
        pos, col = raw[name]
        pos_err = max(pos_err, float(np.abs(pos - np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1)).max()))
        col_err = max(col_err, float(np.abs(col - colours[name]).max()))
    assert pos_err < 1e-3 and col_err < TOL, f"file differs from the build: position {pos_err}, colour {col_err}"

    samples = []
    for slot, kind, key in SAMPLES[family]:
        cols = [raw[n][1] for n, m in meshes.items() if m["key"][0] == slot and m["key"][3] == kind]
        if not cols and slot == "eyes":
            continue
        want = np.array([int(gen.P[key][i:i + 2], 16) for i in (1, 3, 5)]) / 255
        cols = np.vstack(cols)
        near = cols[np.abs(cols - want).max(1).argmin()]
        samples.append((f"{slot}/{key}", gen.P[key], "#" + "".join(f"{round(c * 255):02x}" for c in near), float(np.abs(near - want).max())))
        assert samples[-1][3] < 3 / 255, f"palette colour not in the file: {samples[-1]}"

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path))
    objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    assert {o.name for o in objs} == set(meshes), "re-imported mesh names differ"
    z = [(o.matrix_world @ v.co).z for o in objs for v in o.data.vertices]
    tri = sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)
    assert tri == sum(len(m["f"]) for m in meshes.values()), "re-imported triangle count differs"
    assert abs(min(z)) < 2e-3, f"feet at {min(z)}"
    return len(objs), tri, max(z) - min(z), pos_err, col_err, samples


def run(family, a, out):
    import bpy
    import numpy as np
    sys.path.insert(0, str(HERE))
    gen = importlib.import_module(FAMILIES[family])
    kit = gen.load_kit_data() if family == "orc" else gen.EC.load_kit_data(gen.PARTS_REL, gen.PRESETS_REL)
    ids = [p for p in kit[1] if a.preset in (None, p)]
    if not ids:
        raise SystemExit(f"unknown preset {a.preset}; known: {sorted(kit[1])}")
    targets = {pid: out / f"enemy-{pid}-v{a.version}.glb" for pid in ids}
    taken = [t.name for t in targets.values() if t.exists()]
    if taken:
        raise SystemExit(f"already there, nothing written (use --version): {taken}")
    for pid, target in targets.items():
        rig, meshes, preset = gen.build_meshes(pid)
        gen.check(rig, meshes, preset)
        if family == "orc":
            skin, hair = np.array(gen.ORC_SKIN, float) / 255, np.array(gen.X.hex_rgb(gen.T.rgb(gen.HAIR_TINT)), float) / 255
        else:
            skin = hair = np.ones(3)
            assert {m["key"][3] for m in meshes.values()} == {"fixed"}, f"{family} mesh with a tint kind"
        colours = final_colours(gen, np, meshes, skin, hair)
        with tempfile.TemporaryDirectory() as tmp:
            draft = Path(tmp) / target.name
            write(bpy, np, gen.X.eh, meshes, colours, draft)
            count, tri, height, pos_err, col_err, samples = verify(bpy, np, gen, family, meshes, colours, draft)
            blend = check_blend(bpy, np, gen.REPO / gen.BLEND_REL, colours) if pid == gen.DEFAULT_PRESET else None
            data = draft.read_bytes()
        worst = max(meshes, key=lambda n: len(meshes[n]["f"]))
        with open(target, "xb") as f:        # x: never overwrite
            f.write(data)
        print(f"GLB {target.name}: sha256 {hashlib.sha256(target.read_bytes()).hexdigest()}, {len(data)} bytes, {count} meshes, {tri} triangles "
              f"(largest {len(meshes[worst]['f'])} {worst}), height {height:.3f} studs, glow {[n for n in sorted(meshes) if 'glow' in n]}")
        print(f"  file against build: position {pos_err:.6f} studs, colour {col_err * 255:.3f}/255"
              + (f"; colour against .blend 'Color' {blend * 255:.3f}/255" if blend is not None else ""))
        for label, want, got, d in samples:
            print(f"  sample {label}: palette {want}, nearest in file {got}, off by {d * 255:.1f}/255")


def main():
    ap = argparse.ArgumentParser(prog="export_enemy_glb.py")
    ap.add_argument("--family", choices=FAMILIES)
    ap.add_argument("--preset")
    ap.add_argument("--version", type=int, default=1)
    ap.add_argument("--out")
    ap.add_argument("--deps")            # read by the generators at import
    ap.add_argument("--head-deps")
    a = ap.parse_args(ARGV)
    if a.preset and not a.family:
        ap.error("--preset needs --family")
    if not a.family:                     # the generators patch shared modules at import: one Blender process per family
        import bpy
        for family in FAMILIES:
            subprocess.run([bpy.app.binary_path, "--background", "--factory-startup", "--disable-autoexec", "--python-exit-code", "1",
                            "--python", str(Path(__file__).resolve()), "--", "--family", family, *ARGV], check=True)
        return
    out = Path(a.out).resolve() if a.out else Path(os.environ["USERPROFILE"]) / "Documents" / "EldoriaUpload"
    out.mkdir(parents=True, exist_ok=True)
    run(a.family, a, out)


if __name__ == "__main__":
    main()
