"""Old-versus-new preview renders of the toy replacements and one assembled fortress with a keep-out check.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_peak_replacements_render.py -- [--only id,id] [--scene]

Output (git-ignored): assets/previews/toypeak-replacements/<new id>-compare.png (top row old, bottom row new; front, side,
rear, three-quarter), assets/previews/<new id>/front.png and three-quarter.png (new model only, for the asset catalogue),
fortress-old.png / fortress-new.png and their keep-out report on stdout. The fortress uses the placements of
placeFortress in tools/studio/vr_kitplace.luau (copied below; Blender x = facade, y = depth into the mountain, z = up).

The toy models store sRGB numbers in the float attribute Col (Roblox is assumed to read COLOR_0 as sRGB); Blender treats a
float attribute as linear, so the previews convert it (gamma 2.2) and light it neutrally. The files are not changed.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import toy_peak_replacements as R  # noqa: E402

REPO = R.REPO
OUT = REPO / "assets" / "previews" / "toypeak-replacements"
SIZE = 460


def old_id(aid):
    return R.ASSETS[aid]["replaces"]


def load(aid):
    """Visible mesh objects of assets/source/<aid>.blend, appended into the current scene (no collision boxes, no LODs)."""
    with bpy.data.libraries.load(str(REPO / "assets" / "source" / f"{aid}.blend"), link=False) as (src, dst):
        dst.objects = list(src.objects)
    out = []
    for o in dst.objects:
        if o is None or o.type != "MESH" or o.name.startswith("COL ") or o.hide_render or "LOD" in o.name:
            continue
        m = o.matrix_world.copy()
        bpy.context.scene.collection.objects.link(o)
        bpy.context.view_layer.update()
        m = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = m
        out.append(o)
    for m in {s.material for o in out for s in o.material_slots if s.material and s.material.name.startswith("Toy |")}:
        nt = m.node_tree                                # sRGB -> linear, preview only
        b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        link = next((l for l in nt.links if l.to_socket == b.inputs["Base Color"]), None)
        if link and link.from_node.type != "GAMMA":
            g = nt.nodes.new("ShaderNodeGamma")
            g.inputs["Gamma"].default_value = 2.2
            nt.links.new(link.from_socket, g.inputs["Color"])
            nt.links.new(g.outputs["Color"], b.inputs["Base Color"])
    for o in out:                                       # neon meshes glow, as they would with the Neon material in Studio
        for slot in o.material_slots:
            m = slot.material
            if m and m.name.startswith("Toy | neon"):
                b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
                src = next((l.from_socket for l in m.node_tree.links if l.to_socket == b.inputs["Base Color"]), None)
                if src:
                    m.node_tree.links.new(src, b.inputs["Emission Color"])
                    b.inputs["Emission Strength"].default_value = 1.0
    return out


def stage():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device, s.cycles.samples = "CPU", 12
    s.view_settings.view_transform = "Standard"
    s.render.image_settings.file_format = "PNG"
    w = bpy.data.worlds.new("w")
    s.world = w
    w.use_nodes = True
    nt = w.node_tree                                    # the camera sees a blue sky, the models get neutral ambient light
    bg = nt.nodes["Background"]
    bg.inputs[0].default_value = (0.8, 0.8, 0.82, 1)
    bg.inputs[1].default_value = 0.75
    sky, mix, path = nt.nodes.new("ShaderNodeBackground"), nt.nodes.new("ShaderNodeMixShader"), nt.nodes.new("ShaderNodeLightPath")
    sky.inputs[0].default_value = (0.20, 0.30, 0.48, 1)
    nt.links.new(path.outputs["Is Camera Ray"], mix.inputs[0])
    nt.links.new(bg.outputs[0], mix.inputs[1])
    nt.links.new(sky.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], nt.nodes["World Output"].inputs["Surface"])
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 1.6
    sun.rotation_euler = Vector((0.45, 0.55, -0.70)).to_track_quat("-Z", "Y").to_euler()
    s.collection.objects.link(sun)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    s.collection.objects.link(cam)
    s.camera = cam
    cam.data.clip_end = 40000
    return s, cam


def corners(objs):
    bpy.context.view_layer.update()
    return [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]


def read_png(path):
    img = bpy.data.images.load(str(path))
    w, h = img.size
    a = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    return a.reshape(h, w, 4)


def write_png(path, a):
    h, w = a.shape[:2]
    img = bpy.data.images.new("sheet", w, h, alpha=True)
    img.pixels.foreach_set(np.ascontiguousarray(a, np.float32).ravel())
    img.filepath_raw, img.file_format = str(path), "PNG"
    img.save()
    bpy.data.images.remove(img)


def sheet(aid):
    rows = []
    tmp = OUT / "_tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    span = None
    for which in (old_id(aid), aid):
        s, cam = stage()
        objs = load(which)
        pts = corners(objs)
        lo = Vector(map(min, *pts))
        hi = Vector(map(max, *pts))
        span = span or (lo, hi)
        lo, hi = span                                   # both rows share the frame of the old model
        c, d = (lo + hi) / 2, (hi - lo).length
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = max((hi - lo).z, math.hypot((hi - lo).x, (hi - lo).y) * 0.82) * 1.12
        s.render.resolution_x = s.render.resolution_y = SIZE
        cells = []
        for n, v in enumerate(((0, -1, 0.12), (1, 0, 0.12), (0, 1, 0.12), (0.8, -1, 0.55))):
            cam.location = c + Vector(v).normalized() * d * 2
            cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
            s.render.filepath = str(tmp / f"{which}-{n}.png")
            bpy.ops.render.render(write_still=True)
            cells.append(read_png(s.render.filepath))
        rows.append(np.concatenate(cells, 1))
    gap = np.ones((6, rows[0].shape[1], 4), np.float32)
    write_png(OUT / f"{aid}-compare.png", np.concatenate([rows[1], gap, rows[0]], 0))     # pixel rows run bottom-up: old on top
    (OUT / f"{aid}.png").unlink(missing_ok=True)                                  # the former sheet name
    print("SHEET", OUT / f"{aid}-compare.png")


def catalogue(aid):
    """front.png and three-quarter.png of the new model alone, the names tools/asset-pictures.mjs picks."""
    s, cam = stage()
    pts = corners(load(aid))
    lo, hi = Vector(map(min, *pts)), Vector(map(max, *pts))
    c, d = (lo + hi) / 2, (hi - lo).length
    cam.data.type = "ORTHO"
    s.render.resolution_x = s.render.resolution_y = 640
    s.cycles.samples = 16
    for name, v in (("front", (0, -1, 0.12)), ("three-quarter", (0.8, -1, 0.55))):
        cam.location = c + Vector(v).normalized() * d * 2
        cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
        bpy.context.view_layer.update()
        inv = cam.matrix_world.inverted()
        seen = [inv @ q for q in pts]
        cam.data.ortho_scale = 2.16 * max(max(abs(q.x), abs(q.y)) for q in seen)
        s.render.filepath = str(REPO / "assets" / "previews" / aid / f"{name}.png")
        bpy.ops.render.render(write_still=True)


# ------------------------------------------------------------------ assembled fortress
def placements():
    out = []

    def put(name, x, d, z=0.0, yaw=0.0, sx=1.0, sd=1.0, sz=1.0):
        out.append((name, x, d, z, yaw, sx, sd, sz))

    def parapet(xa, da, xb, db):
        del xa, da, xb, db

    put("gate-portal", 0, 0)
    put("door-leaf", -12.2, 11.3, 0, 180)
    put("door-leaf", 12.2, 11.3)
    put("wall-panel", 89, 0, 0, 0, 28 / 22)
    put("wall-panel", -80.5, 0, 0, 0, 11 / 22)
    put("wall-panel", -90, 4.5, 0, -90, 9 / 22, 0.15)
    for side in (-1, 1):
        put("niche", side * 34, 0)
        put("wall-panel", side * 58, 0)
        put("buttress", side * 46.5, 0)
        put("buttress", side * 72, 0)
        put("statue-warrior", side * 34, -14)
        put("turret", side * 60, 2.5, 56)
        put("window-tier", side * 39, 4, 100, 0, 26 / 24, 1, 40 / 44)
        put("battlement-ledge", side * 40, 4, 137)
        put("brazier", side * 20, -46)
        put("terrace-corner", side * 52, -60)
        for x in (36, 60, 84):
            put("battlement-ledge", side * x, 0, 53.8)
        for x in (24, 48, 72):
            put("window-tier", side * x, 2, 56)
        for x in (36, 76):
            put("battlement-ledge", side * x, 2, 96.8)
        for d in (-52.5, -37.5, -22.5, -7.5):
            put("terrace-wall", side * 52, d, 0, 90 * side, 15 / 26)
        put("terrace-wall", side * 65, 1)
        put("terrace-wall", side * 91, 1)
        put("terrace-wall", side * 111, 1, 0, 0, 15 / 26)
        for index in range(4):
            put("parapet", side * (15.775 + 10.35 * index), -59)
        for d in (-128, -95, -62):
            put("lamp-post", side * 9.4, d)
    put("face-relief", 0, 2, 56)
    put("crown-gable", 0, 3, 100)
    for index in range(4):
        put("terrace-wall", -39 + 26 * index, -60)
        for row in range(3):
            put("floor-slab", -39 + 26 * index, -10 - 20 * row)
    for index in range(5):
        put("parapet", 51.2, -53.5 + 10.35 * index, 0, 90)
        if index < 3:
            put("parapet", -51.2, -53.5 + 10.35 * index, 0, 90)
    put("bridge-segment", 0, -104.5)
    put("bridge-segment", 0, -85.5)
    put("bridge-segment", 0, -68, 0, 0, 1, 16 / 19)
    put("bridge-segment", 0, -122, 0, 0, 1, 16 / 19)
    put("rock-postern", -95, 0, -0.4)
    put("rock-flank-a", -150, 4, -7)
    put("rock-flank-a", 196, 20, -10, -14)
    put("rock-flank-a", 270, 34, -14, -18, 1.2, 1, 1.1)
    put("rock-flank-a", -272, 40, -14, 16, 1.2, 1, 0.95)
    put("rock-flank-b", 134, 6, -7)
    put("rock-flank-b", -206, 26, -10, 16, 1.15, 1, 1.1)
    put("rock-shoulder", -108, 4, 52)
    put("rock-shoulder", 110, 6, 48)
    put("rock-shoulder", -84, 14, 98, 0, 1.05, 1, 0.85)
    put("rock-shoulder", 84, 14, 98, 8, 1.05, 1, 0.8)
    put("rock-brow", -8, 16, 138)
    put("rock-brow", -96, 60, 128, 6, 1.1, 1.1)
    put("rock-brow", 92, 62, 124, -8, 1.1, 1.1)
    put("rock-talus", -78, -40, -9, 20)
    put("rock-talus", 82, -38, -16, 200)
    put("rock-talus", 66, -74, -24, 80)
    put("rock-talus", -60, -84, -26, 150)
    put("rock-talus", 34, -120, -26, 40)
    put("rock-talus", -28, -112, -28, 250)
    return out


# openings that the rock and crown pieces must leave free (name, lo, hi) in fortress coordinates
KEEPOUT = [("gate opening", (-12, -12, 0.5), (12, 6, 33)), ("bridge and forecourt walk", (-9, -128, 0.5), (9, -6, 10)),
           ("side door (postern)", (-100, -14.5, 0.1), (-90, 0.6, 11.4)), ("way to the side door", (-90, -22, 0.5), (-60, -6, 9))]
REPLACED = {old.split("env-dwarfkit-")[1]: new for new, old in ((n, c["replaces"]) for n, c in R.ASSETS.items()) if old.startswith("env-dwarfkit-")}


def fortress(label):
    s, cam = stage()
    cache, placed, hits = {}, [], {}
    for name, x, d, z, yaw, sx, sd, sz in placements():
        aid = REPLACED.get(name) if label == "new" else None
        aid = aid or f"env-dwarfkit-{name}"
        if aid not in cache:
            cache[aid] = load(aid)
            for o in cache[aid]:
                s.collection.objects.unlink(o)
        m = Matrix.Translation((x, d, z)) @ Matrix.Rotation(math.radians(yaw), 4, "Z") @ Matrix.Diagonal((sx, sd, sz, 1))
        for o in cache[aid]:
            n = o.copy()
            n.matrix_world = m @ o.matrix_world
            s.collection.objects.link(n)
            placed.append(n)
            if name in REPLACED:
                me = o.data
                me.calc_loop_triangles()
                vs = [n.matrix_world @ v.co for v in me.vertices]
                for kname, lo, hi in KEEPOUT:
                    k = sum(1 for t in me.loop_triangles if R.tri_box([vs[i] for i in t.vertices], lo, hi))
                    if k:
                        hits[(kname, name, x)] = hits.get((kname, name, x), 0) + k
    print(f"KEEPOUT {label}: {len(hits)} placements enter an opening", dict(hits))
    g = bpy.data.meshes.new("ground")
    g.from_pydata([(-420, -200, -30), (420, -200, -30), (420, 140, -30), (-420, 140, -30)], [], [(0, 1, 2, 3)])
    gm = bpy.data.materials.new("g")
    gm.diffuse_color = (0.09, 0.13, 0.08, 1)
    g.materials.append(gm)
    s.collection.objects.link(bpy.data.objects.new("ground", g))
    s.cycles.samples = 16
    s.render.resolution_x, s.render.resolution_y = 1600, 900
    cam.data.type, cam.data.lens = "PERSP", 45
    for view, pos, aim in (("", (170, -520, 190), (-5, 0, 62)), ("-side-door", (-190, -130, 55), (-95, 0, 22))):
        cam.location = Vector(pos)
        cam.rotation_euler = (Vector(aim) - cam.location).to_track_quat("-Z", "Y").to_euler()
        s.render.filepath = str(OUT / f"fortress-{label}{view}.png")
        bpy.ops.render.render(write_still=True)
    print("SCENE", label, len(placed))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    OUT.mkdir(parents=True, exist_ok=True)
    ids = argv[argv.index("--only") + 1].split(",") if "--only" in argv else ([] if "--scene" in argv else list(R.ASSETS))
    for aid in ids:
        sheet(aid)
        catalogue(aid)
    if "--scene" in argv:
        fortress("old")
        fortress("new")


if __name__ == "__main__":
    main()
