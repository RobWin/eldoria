"""Coloured previews of the toy crown houses (assembled straight from the builders and the layout placements, closed doors, lids shut).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_crown_house_render.py -- [--only lager,wohnhaus,schmiede] [--samples N] [--out DIR] [--sheet]

Nothing is written into the repository; default output %USERPROFILE%/Documents/EldoriaBackup/toy-crown-house-preview. Views per house: front, side, rear, three-quarter, cutaway (roof and
front wall removed, seen from above) and furniture contact sheets. `--modules` renders front, side, rear and three-quarter of every one of the 32 modules into <out>/modules/<key>/. Ground plane and sky are scene stand-ins, not part of the kit.
"""
from __future__ import annotations

import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_crown_house as H  # noqa: E402

LAY = H.LAY
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def option(name, default=None):
    return argv[argv.index(name) + 1] if name in argv else default


OUT = Path(option("--out", Path(os.path.expanduser("~/Documents/EldoriaBackup")) / "toy-crown-house-preview"))
SAMPLES = int(option("--samples", 40))
MATS = {}


def mat(kind):
    if kind in MATS:
        return MATS[kind]
    m = bpy.data.materials.new(kind)
    m.use_nodes = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Roughness"].default_value = 0.92
    if kind == "glass":
        a, g = nt.nodes.new("ShaderNodeAttribute"), nt.nodes.new("ShaderNodeGamma")
        a.attribute_name, g.inputs["Gamma"].default_value = "Col", 2.2
        nt.links.new(a.outputs["Color"], g.inputs["Color"])
        nt.links.new(g.outputs["Color"], b.inputs["Base Color"])
        b.inputs["Alpha"].default_value = 0.4
        b.inputs["Roughness"].default_value = 0.1
    elif kind in ("solid", "neon"):
        a, g = nt.nodes.new("ShaderNodeAttribute"), nt.nodes.new("ShaderNodeGamma")
        a.attribute_name, g.inputs["Gamma"].default_value = "Col", 2.2
        nt.links.new(a.outputs["Color"], g.inputs["Color"])
        nt.links.new(g.outputs["Color"], b.inputs["Emission Color" if kind == "neon" else "Base Color"])
        if kind == "neon":
            b.inputs["Base Color"].default_value = (0, 0, 0, 1)
            b.inputs["Emission Strength"].default_value = 1.4
    else:
        b.inputs["Base Color"].default_value = (0.16, 0.2, 0.12, 1)
    MATS[kind] = m
    return m


def add(name, part, M, kind="solid"):
    me = bpy.data.meshes.new(name)
    verts, faces, cols = [], [], []
    for pts, cc in part.faces:
        faces.append(list(range(len(verts), len(verts) + len(pts))))
        verts += [tuple(M @ q) for q in pts]
        cols += [v for c in cc for v in c]
    me.from_pydata(verts, [], faces)
    me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER").data.foreach_set("color", cols)
    me.materials.append(mat(kind))
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)


def setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 5
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    sc.render.resolution_x, sc.render.resolution_y = 1280, 880
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.55, 0.66, 0.8, 1)
    bg.inputs["Strength"].default_value = 0.9
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.angle = 3.2, 0.12
    sun.rotation_euler = (math.radians(52), 0, math.radians(-35))
    bpy.context.scene.collection.objects.link(sun)
    return sc


def ground(r=90):
    me = bpy.data.meshes.new("ground")
    me.from_pydata([(-r, -r, -0.02), (r, -r, -0.02), (r, r, -0.02), (-r, r, -0.02)], [], [(0, 1, 2, 3)])
    me.materials.append(mat("ground"))
    bpy.context.scene.collection.objects.link(bpy.data.objects.new("ground", me))


def shoot(path, eye, target, lens=40, ortho=None):
    sc = bpy.context.scene
    cam = bpy.data.objects.get("cam") or bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    if cam.name not in sc.collection.objects:
        sc.collection.objects.link(cam)
    cam.data.lens = lens
    cam.data.clip_end = 600
    cam.location = Vector(eye)
    cam.rotation_euler = (Vector(target) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    sc.camera = cam
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    print("saved", path)


def put(h, kits, skip=lambda pl: False):
    for pl in h.pl:
        if skip(pl):
            continue
        c, s = round(math.cos(math.radians(pl.yaw))), round(math.sin(math.radians(pl.yaw)))
        M = Matrix(((c, -s, 0, pl.x), (s, c, 0, pl.y), (0, 0, 1, pl.z), (0, 0, 0, 1)))
        k = kits[pl.mod]
        add(pl.mod, k.body, M)
        if k.neon.faces:
            add(pl.mod + "_n", k.neon, M, "neon")
        if k.glass.faces:
            add(pl.mod + "_g", k.glass, M, "glass")
        for _, (m, hinge) in k.leaves.items():
            add(pl.mod + "_l", m, M)


def house_views(key, h, kits):
    d = OUT / key
    d.mkdir(parents=True, exist_ok=True)
    W, D = 40, 28
    for name, eye in (("front", (4, -78, 22)), ("side", (82, -6, 22)), ("rear", (-4, 76, 22)), ("three-quarter", (62, -58, 34))):
        setup()
        ground()
        put(h, kits)
        shoot(d / f"{name}.png", eye, (0, 0, 10), 36)
    setup()                                                                              # cutaway: no roof, gables, chimneys and no front wall row
    ground()
    put(h, kits, lambda pl: pl.mod in ("roof-slope", "gable-end", "chimney", "porch") or (pl.y < -11 and pl.mod.startswith(("wall", "corner")) and pl.z > 0.1)
        or (pl.mod in ("wall-stone", "wall-window", "wall-door", "wall-timber", "wall-timber-window") and pl.y < -11 and pl.z < 0.1))
    shoot(d / "cutaway.png", (10, -52, 52), (0, 0, 6), 34)
    setup()
    ground()
    put(h, kits, lambda pl: pl.mod in ("roof-slope", "gable-end", "chimney", "porch") or pl.storey > 0)
    shoot(d / "cutaway-ground-top.png", (0, -30, 72), (0, 0, 2), 34)


def module_views(kits, keys):
    for key in keys:
        k = kits[key]
        pts = [q for part in [k.body, k.neon, k.glass, *[m for m, _ in k.leaves.values()]] for f, _ in part.faces for q in f]
        lo = Vector(map(min, *[tuple(q) for q in pts]))
        hi = Vector(map(max, *[tuple(q) for q in pts]))
        c, r = (lo + hi) / 2, max((hi - lo).length / 2, 2.0)
        d = OUT / "modules" / key
        d.mkdir(parents=True, exist_ok=True)
        setup()
        bpy.context.scene.render.resolution_x, bpy.context.scene.render.resolution_y = 800, 600
        ground(60)
        add(key, k.body, Matrix.Identity(4))
        if k.neon.faces:
            add(key + "_n", k.neon, Matrix.Identity(4), "neon")
        if k.glass.faces:
            add(key + "_g", k.glass, Matrix.Identity(4), "glass")
        for _, (m, hinge) in k.leaves.items():
            add(key + "_l", m, Matrix.Identity(4))
        dist = r * 3.0
        for name, off in (("front", (0, -1, 0.35)), ("side", (1, 0, 0.35)), ("rear", (0, 1, 0.35)), ("three-quarter", (0.7, -0.7, 0.5))):
            shoot(d / f"{name}.png", c + Vector(off).normalized() * dist, c, 40)


def sheet(kits, keys, name, cols=6):
    setup()
    ground(200)
    x = y = 0
    for i, key in enumerate(keys):
        k = kits[key]
        ex = 15 if key not in ("stair", "floor-stairwell", "gable-end") else 26
        M = Matrix.Translation((i % cols * 22, -(i // cols) * 22, 0))
        add(key, k.body, M)
        if k.neon.faces:
            add(key + "_n", k.neon, M, "neon")
        if k.glass.faces:
            add(key + "_g", k.glass, M, "glass")
        for _, (m, hinge) in k.leaves.items():
            add(key + "_l", m, M)
    rows = (len(keys) + cols - 1) // cols
    cx, cy = (cols - 1) * 11, -(rows - 1) * 11
    shoot(OUT / name, (cx + 20, cy - 95, 70), (cx, cy, 4), 36)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    kits = {k: H.build(k) for k in LAY.MODS}
    houses = LAY.houses()
    if "--modules" in argv:
        module_views(kits, option("--keys", ",".join(LAY.MODS)).split(","))
        return
    for key in option("--only", ",".join(houses)).split(","):
        house_views(key, houses[key], kits)
    if "--sheet" in argv or "--only" not in argv:
        sheet(kits, [k for k in LAY.MODS if k in LAY.FURNI][:8], "furniture-1.png", 4)
        sheet(kits, [k for k in LAY.MODS if k in LAY.FURNI][8:], "furniture-2.png", 4)
        sheet(kits, [k for k in LAY.MODS if k not in LAY.FURNI][:8], "structure-1.png", 4)
        sheet(kits, [k for k in LAY.MODS if k not in LAY.FURNI][8:], "structure-2.png", 4)


if __name__ == "__main__":
    main()
