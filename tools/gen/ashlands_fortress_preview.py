"""Cycles preview of the assembled Ashlands fortress (docs/ASHLANDS-KIT.md) seen from afar behind a dead forest.

  blender --background --factory-startup --disable-autoexec --python tools/gen/ashlands_fortress_preview.py -- [--samples 48] [--only name,...]

Reads the LOD0 GLBs written by `node tools/assets.mjs prepare env-ashlands-fortress-*` (assets/export, stud units) and writes
assets/previews/ashlands-fortress-assembly/*.png (generated, ignored by Git). Layout in studs (16-stud cells, see the docs table).
The dead trees here are throw-away stand-ins (tapered cones) so the silhouette against a forest can be judged; they are not kit assets.
"""
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "assets/previews/ashlands-fortress-assembly"
P = "env-ashlands-fortress-"
C = 16.0


def piece(name, pos, rot=0.0, scale=1.0):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(REPO / "assets/export" / f"{P}{name}.glb"))
    new = [o for o in bpy.data.objects if o not in before]
    m = Matrix.Translation((pos[0], pos[1], 0.0)) @ Matrix.Rotation(math.radians(rot), 4, "Z")
    for o in new:
        if o.parent is None:
            o.matrix_world = m @ o.matrix_world
    return new


def layout():
    # west front corner tower at the origin (stubs east and north), wall run east with the gate in the middle, east tower rotated 90 degrees
    piece("corner-tower", (0, 0))
    seq = ["wall", "wall-stair", "gatehouse", "wall", "wall-broken", "wall"]
    x = 2 * C
    for s in seq:
        piece(s, (x, 0))
        x += 3 * C
    ex = x                                   # 320
    piece("corner-tower", (ex + 2 * C, 0), 90)
    # side walls to the north (rotated 90 degrees about their origin: centre line x = 16 / ex + 16)
    for k in range(2):
        piece("wall", (2 * C, 2 * C + 3 * C * k), 90)
        piece("wall-broken" if k == 1 else "wall", (ex + 2 * C, 2 * C + 3 * C * k), 90)
    yb = 2 * C + 6 * C                       # end of the side walls = 128
    piece("corner-tower", (0, yb + 2 * C + 0), -90)
    piece("corner-tower", (ex + 2 * C, yb + 2 * C), 180)
    for k in range(6):
        piece("wall", (2 * C + 3 * C * (k + 1), yb + 2 * C + 0), 180)
    # approach: spike rows and a palisade outwork
    for k in range(int((ex + 4 * C) / C)):
        if 16 < k < 21:
            continue
        piece("spike-row", (k * C, -5 * C))
    piece("palisade-end", (-9 * C, -3 * C))
    piece("palisade-corner", (ex + 4 * C, -6 * C), 90)
    return ex


def tree_variants(n=10):
    out = []
    for v in range(n):
        rnd = random.Random(100 + v)
        bm = bmesh.new()
        h = rnd.uniform(26, 52)
        bmesh.ops.create_cone(bm, cap_ends=False, segments=5, radius1=rnd.uniform(1.6, 2.6), radius2=0.2, depth=h,
                              matrix=Matrix.Translation((0, 0, h / 2)))
        for _ in range(rnd.randint(5, 9)):
            z = rnd.uniform(0.3, 0.9) * h
            ang = rnd.uniform(0, math.tau)
            ln = rnd.uniform(6, 15) * (1.2 - z / h * 0.6)
            tilt = rnd.uniform(0.5, 1.1)
            m = (Matrix.Translation((0, 0, z)) @ Matrix.Rotation(ang, 4, "Z") @ Matrix.Rotation(tilt + math.pi / 2, 4, "Y")
                 @ Matrix.Translation((0, 0, ln / 2)))
            bmesh.ops.create_cone(bm, cap_ends=False, segments=4, radius1=0.7, radius2=0.1, depth=ln, matrix=m)
        me = bpy.data.meshes.new(f"deadtree{v}")
        bm.to_mesh(me)
        bm.free()
        out.append(me)
    return out


def forest(ex):
    mat = bpy.data.materials.new("dead wood")
    mat.diffuse_color = (0.03, 0.025, 0.022, 1)
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.035, 0.03, 0.028, 1)
    mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    vs = tree_variants()
    for me in vs:
        me.materials.append(mat)
    rnd = random.Random(7)
    n = 0
    for _ in range(700):
        x = rnd.uniform(-420, ex + 520)
        y = rnd.uniform(-520, -150) if rnd.random() < 0.85 else rnd.uniform(-150, 40)
        if -40 < y < 40 and -40 < x < ex + 120:
            continue
        if -150 < y < -80 and 280 < x < 400:
            continue                                         # leave the approach to the gate open
        o = bpy.data.objects.new("tree", rnd.choice(vs))
        o.location = (x, y, -1)
        o.rotation_euler = (0, 0, rnd.uniform(0, math.tau))
        s = rnd.uniform(0.75, 1.3)
        o.scale = (s, s, s * rnd.uniform(0.9, 1.2))
        bpy.context.scene.collection.objects.link(o)
        n += 1
    return n


def environment(samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.render.resolution_x, sc.render.resolution_y = 1280, 720
    sc.view_settings.view_transform = "Standard"
    gm = bpy.data.meshes.new("ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=2, y_segments=2, size=6000)
    bm.to_mesh(gm)
    bm.free()
    g = bpy.data.objects.new("ground", gm)
    mat = bpy.data.materials.new("ash ground")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.045, 0.04, 0.038, 1)
    mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    gm.materials.append(mat)
    sc.collection.objects.link(g)
    world = bpy.data.worlds.new("dusk")
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Color"].default_value = (0.42, 0.24, 0.17, 1)     # ember dusk sky (flat; the Sky texture rendered black here)
    bg.inputs["Strength"].default_value = 0.9
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])
    sun = bpy.data.lights.new("dusk sun", "SUN")
    sun.energy = 4.0
    sun.color = (1.0, 0.62, 0.38)
    sun.angle = math.radians(4)
    so = bpy.data.objects.new("dusk sun", sun)
    so.rotation_euler = (math.radians(68), 0, math.radians(-35))
    sc.collection.objects.link(so)
    sky = None
    return sky


def camera(name, loc, target, lens=35):
    sc = bpy.context.scene
    d = bpy.data.cameras.new(name)
    d.lens, d.clip_end = lens, 20000
    cam = bpy.data.objects.new(name, d)
    sc.collection.objects.link(cam)
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    return cam


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    samples = int(argv[argv.index("--samples") + 1]) if "--samples" in argv else 48
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else None
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ex = layout()
    n = forest(ex)
    environment(samples)
    OUT.mkdir(parents=True, exist_ok=True)
    cx = ex / 2 + 16
    views = {
        "far-front": ((cx, -900, 70), (cx, 60, 45), 35),
        "far-left": ((-650, -650, 80), (cx, 60, 45), 35),
        "far-right": ((ex + 700, -600, 60), (cx, 60, 45), 35),
        "mid-gate": ((cx + 70, -300, 26), (cx, 0, 34), 35),
        "three-quarter": ((-120, -230, 60), (cx - 40, 40, 30), 28),
        "rear": ((cx, 700, 120), (cx, 60, 40), 35),
        "close-gate": ((cx - 60, -190, 18), (cx, 0, 34), 28),
    }
    sc = bpy.context.scene
    for name, (loc, tgt, lens) in views.items():
        if only and name not in only:
            continue
        sc.camera = camera(name, loc, tgt, lens)
        sc.render.filepath = str(OUT / f"{name}.png")
        bpy.ops.render.render(write_still=True)
        print("wrote", sc.render.filepath, "trees", n)


main()
