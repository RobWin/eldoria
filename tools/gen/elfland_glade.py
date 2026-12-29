"""Composed test render of the scene modules (path, wooden bridge, shrine, fences, lanterns, blossom trees, waterfall rims).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/elfland_glade.py -- [--out DIR] [--samples N] [--views path,oblique,gorge,plan]

Reads tools/gen/elfland_layout_shrine.json. The grass banks, the gorge floor, the water and the falls are render stand-ins:
they are not part of any module (water is terrain water and effects in Studio). Pictures are called modules-<view>.png and
go outside the repository (default: the toy-elf-preview folder). Never writes into the repo.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import elfland_render as R  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
arg = lambda k, d: argv[argv.index(k) + 1] if k in argv else d
OUT = Path(arg("--out", str(R.OUT_DEFAULT)))
SAMPLES = int(arg("--samples", "32"))
VIEWS = arg("--views", "path,oblique,gorge,plan").split(",")
LAYOUT = R.REPO / "tools" / "gen" / "elfland_layout_shrine.json"
CAMERAS = {"path": ((2.5, -52, 11), (-1, 8, 4.5), 30), "oblique": ((52, -62, 46), (-3, 4, -1), 40),
           "gorge": ((-7.6, -13.5, 4.5), (-20, 2.5, -4.5), 22), "plan": ((0, -0.1, 190), (0, 0, 0), 62)}


def mat(name, rgb, alpha=1.0, rough=1.0, emit=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Alpha"].default_value = alpha
    if emit:
        bsdf.inputs["Emission Color"].default_value = (*rgb, 1)
        bsdf.inputs["Emission Strength"].default_value = emit
    return m


def box(sc, lo, hi, material):
    pts = [(x, y, z) for z in (lo[2], hi[2]) for y in (lo[1], hi[1]) for x in (lo[0], hi[0])]
    faces = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (1, 3, 7, 5), (3, 2, 6, 7), (2, 0, 4, 6)]
    me = bpy.data.meshes.new("standin")
    me.from_pydata(pts, [], faces)
    me.materials.append(material)
    o = bpy.data.objects.new("standin", me)
    sc.collection.objects.link(o)
    return o


def stand_ins(sc, layout, rng):
    grass = [mat(f"grass{i}", c) for i, c in enumerate(((0.13, 0.30, 0.055), (0.16, 0.35, 0.065), (0.11, 0.26, 0.05)))]
    earth = mat("earth", (0.16, 0.13, 0.17))
    water = mat("water", (0.03, 0.27, 0.55), rough=0.12)
    fall = mat("fall", (0.30, 0.68, 0.95), alpha=0.8, rough=0.3, emit=0.15)
    foam = mat("foam", (0.85, 0.95, 1.0), emit=0.3)
    # two banks (z top just below the walking surface) and the gorge floor; stones of the paths lie on top of the banks
    for y0, y1 in ((-90, -14.6), (14.6, 90)):
        box(sc, (-70, y0, -12), (70, y1, -0.62), earth)
        for i in range(-14, 14):
            for j in range(int((y1 - y0) // 5.4) + 1):
                a, b = y0 + 5.4 * j, min(y0 + 5.4 * (j + 1), y1)
                if b - a > 0.1:
                    box(sc, (i * 5, a, -0.62), (i * 5 + 5, b, -0.16 + rng.uniform(-0.05, 0.02)), rng.choice(grass))
    box(sc, (-70, -14.6, -12), (70, 14.6, -10.2), earth)
    box(sc, (-70, -14.6, -10.2), (70, 14.6, -9.2), water)
    specs = {}
    for it in layout["items"]:
        aid = it["id"]
        specs.setdefault(aid, json.loads((R.REPO / "assets" / "specs" / f"{aid}.json").read_text(encoding="utf-8")))
        w = specs[aid].get("water")
        if not w:
            continue
        m = Matrix.Translation(it["pos"]) @ Matrix.Rotation(math.radians(it["yaw"]), 4, "Z")
        for f in w["falls"]:
            (_, ly, lz), (_, fy, fz), half = f["lipStuds"], f["footStuds"], f["widthStuds"] / 2
            for k in range(9):                                   # stream on the sill and a sheet of strips over the lip
                x0 = -half + 2 * half * k / 9
                jut = rng.uniform(0.0, 0.35)
                for lo, hi in (((x0, ly - 1.0 - jut, lz - 0.1), (x0 + 2 * half / 9 - 0.12, ly + 2.6, lz + 0.22 + jut * 0.2)),
                               ((x0, ly - 1.2 - jut, fz), (x0 + 2 * half / 9 - 0.2, ly - 0.7 - jut, lz))):
                    o = box(sc, lo, hi, fall)
                    o.matrix_world = m
            for _ in range(46):
                c = Vector((rng.uniform(-half, half), ly - 1.3 - rng.uniform(0, 1.6), fz + rng.uniform(0, 0.7)))
                s = rng.uniform(0.2, 0.6)
                box(sc, (c.x - s, c.y - s, c.z - s), (c.x + s, c.y + s, c.z + s), foam).matrix_world = m
        pool = w["pool"]
        box(sc, (pool["xStuds"][0], pool["yStuds"][0], 0.1), (pool["xStuds"][1], pool["yStuds"][1], pool["surfaceZ"] + 0.05), water).matrix_world = m


def main():
    layout = json.loads(LAYOUT.read_text(encoding="utf-8"))
    OUT.mkdir(parents=True, exist_ok=True)
    for view in VIEWS:
        sc = R.reset(SAMPLES)
        sc.view_settings.view_transform = R.TONE
        R.world(sc, (0.55, 0.72, 0.98), 0.85)
        R.sun(sc, 3.2, (math.radians(46), 0, math.radians(-32)))
        stand_ins(sc, layout, random.Random(5))
        for it in layout["items"]:
            R.instance(sc, it["id"], it["pos"], it["yaw"])
        loc, target, lens = CAMERAS[view]
        R.camera(sc, loc, target, lens=lens)
        R.render(sc, OUT / f"modules-{view}.png", 1600, 900)
        print("view", view)


main()
