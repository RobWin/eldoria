"""Workbench cutaway previews of the enterable Crownkeep keep and corner tower.

  blender --background --factory-startup --disable-autoexec --python tools/gen/crownkeep_interior_preview.py [-- --only keep|tower]

Reads assets/source/env-greenvale-crownkeep-{keep-hollow,corner-tower-hollow,door-*}.blend and wall-straight (stud units),
writes assets/previews/crownkeep-interior/*.png (generated, ignored by Git): outside views, one open view per storey
(everything above hidden), long sections (camera clip plane through the building) and eye-level views.
Doors stand open; a magenta 5.2-stud figure gives the scale; translucent-coloured boxes mark propSlots (blue) and lootSpots (gold).
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
P = "env-greenvale-crownkeep-"
OUT = REPO / "assets/previews/crownkeep-interior"


def load(asset, m=Matrix()):
    with bpy.data.libraries.load(str(REPO / "assets/source" / f"{P}{asset}.blend"), link=False) as (src, dst):
        dst.objects = [n for n in src.objects if "| MOD " in n]
    out = []
    for o in dst.objects:
        bpy.context.scene.collection.objects.link(o)
        loc = o.location.copy()
        o.parent = None
        o.matrix_world = m @ Matrix.Translation(loc)
        out.append(o)
    return out


def mat(name, col):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = (*col, 1)
    return m


def cube(name, size, at, yaw, material):
    sx, sy, sz = size[0] / 2, size[1] / 2, size[2]
    me = bpy.data.meshes.new(name)
    me.from_pydata([(x * sx, y * sy, z) for z in (0, sz) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [],
                   [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    me.materials.append(material)
    o = bpy.data.objects.new(name, me)
    o.matrix_world = Matrix.Translation(at) @ Matrix.Rotation(math.radians(yaw), 4, "Z")
    bpy.context.scene.collection.objects.link(o)
    return o


def render(name, loc, target, lens=35, clip=0.1, ortho=None, res=(1280, 860)):
    sc = bpy.context.scene
    d = bpy.data.cameras.new("cam")
    d.lens, d.clip_start, d.clip_end = lens, clip, 3000
    if ortho:
        d.type, d.ortho_scale = "ORTHO", ortho
    cam = bpy.data.objects.new("cam", d)
    sc.collection.objects.link(cam)
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)


def setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sh = sc.display.shading
    sh.light, sh.color_type, sh.show_cavity, sh.show_shadows, sh.show_backface_culling = "STUDIO", "TEXTURE", True, False, True
    w = bpy.data.worlds.new("w")
    w.color = (0.55, 0.65, 0.78)
    sc.world = w


def ground(z=-0.02):
    me = bpy.data.meshes.new("g")
    me.from_pydata([(-300, -300, z), (400, -300, z), (400, 400, z), (-300, 400, z)], [], [(0, 1, 2, 3)])
    me.materials.append(mat("grass", (0.25, 0.4, 0.15)))
    bpy.context.scene.collection.objects.link(bpy.data.objects.new("ground", me))


def building(tag, asset, centre, modules, views):
    setup()
    ground()
    spec = json.loads((REPO / "assets/specs" / f"{P}{asset}.json").read_text(encoding="utf-8"))
    objs = load(asset)
    group = {m: [o for o in objs if o.get("eldoria_module") == m] for m in modules}
    blue, gold, pink = mat("prop", (0.2, 0.4, 0.8)), mat("loot", (0.95, 0.7, 0.1)), mat("fig", (0.9, 0.2, 0.9))
    for st in spec["interior"]["storeys"]:
        extra = group[st["module"]]
        for d in st["doors"]:
            m = Matrix.Translation(d["hinge"]) @ Matrix.Rotation(math.radians(d["yawOpen"]), 4, "Z")
            extra += load(d["asset"][len(P):], m)
        for s in st["propSlots"]:
            extra.append(cube("prop", s["size"], (s["x"], s["y"], st["floorZ"] + 0.03), s["yaw"], blue))
        for s in st["lootSpots"]:
            extra.append(cube("loot", s["size"], (s["x"], s["y"], st["floorZ"] + 0.03), s["yaw"], gold))
        extra.append(cube("figure", (1.8, 1.0, 5.2), (centre[0] + 0.5, centre[1] - 3.5, st["floorZ"]), 0, pink))

    def show(names):
        for m, os_ in group.items():
            for o in os_:
                o.hide_render = m not in names
    views(show, [m for m in modules])


def keep_views(show, mods):
    c = (24, 24)
    show(mods)
    render("keep-outside-front", (-35, -95, 45), (24, 22, 24), 40)
    render("keep-outside-rear", (100, 125, 60), (24, 24, 24), 40)
    render("keep-door-eye", (24, -24, 6), (19.4, 0, 8), 26)
    for k, m in enumerate(mods):
        show(mods[:k + 1])
        zf = (0.5, 14, 28, 42)[k]
        render(f"keep-open-{m}", (c[0] - 34, c[1] - 52, zf + 78), (c[0], c[1] + 1, zf), 42)
        render(f"keep-top-{m}", (c[0], c[1], zf + 120), (c[0], c[1] + 0.001, zf), ortho=54, res=(900, 900))
    show(mods)
    render("keep-section-from-south", (24, -76, 28), (24, 24, 28), clip=94.0, ortho=88)
    render("keep-section-from-east", (124, 24, 28), (24, 24, 28), clip=88.0, ortho=88)
    render("keep-section-from-west", (-76, 24, 28), (24, 24, 28), clip=87.5, ortho=88)
    render("keep-eye-hall", (12, 12, 19.5), (34, 34, 18), 18)
    render("keep-eye-chamber", (37, 12, 33.5), (18, 32, 33), 18)
    render("keep-eye-store", (36, 14, 6), (12, 30, 6), 18)
    render("keep-eye-stairhead", (25.8, 21.5, 47.5), (17, 37, 45), 18)
    render("keep-eye-roof", (32.5, 41.5, 47.5), (20, 36, 46.5), 18)
    render("keep-eye-roof-edge", (39, 24, 47.5), (18, 40, 47), 20)


def tower_views(show, mods):
    for name, m in (("x", Matrix.Translation((32, 0, 0))), ("y", None)):
        if name == "y":                          # west wall: outer face -X, joins the +Y stub at y = 32
            m = Matrix.Translation((8, 56, 0)) @ Matrix.Rotation(math.radians(-90), 4, "Z") @ Matrix.Translation((-24, -8, 0))
        load("wall-straight", m)
    show(mods)
    render("tower-outside-front", (-60, -75, 45), (22, 18, 26), 38)
    render("tower-outside-courtyard", (75, 80, 42), (18, 18, 24), 38)
    render("tower-door-eye", (42, 42, 6), (16, 16, 7), 26)
    storeys = ["storey-0", "storey-1", "storey-2"]
    for k, m in enumerate(storeys):
        show(storeys[:k + 1] + ["stubs"])
        zf = (0.5, 12.5, 25)[k]
        render(f"tower-open-{m}", (16 - 24, 16 - 30, zf + 62), (16, 16, zf), 45)
        render(f"tower-top-{m}", (16, 16, zf + 120), (16, 16.001, zf), ortho=40, res=(900, 900))
    show(mods)
    render("tower-section-from-south", (16, -84, 30), (16, 16, 30), clip=100.0, ortho=88)
    render("tower-section-from-north", (16, 116, 30), (16, 16, 30), clip=100.0, ortho=88)
    render("tower-eye-supplies", (20, 20, 6), (8, 10, 5), 18)
    render("tower-eye-guard", (14, 19, 18), (20, 8, 17), 18)
    render("tower-eye-watch", (13, 19, 30.5), (24, 8, 29.5), 18)
    render("tower-eye-walk-x", (44, 8.4, 30.5), (24, 8.4, 29), 24)
    render("tower-eye-walk-y", (8.4, 44, 30.5), (8.4, 24, 29), 24)
    render("tower-walk-above", (40, 0, 62), (27, 9, 25), 40)


OUT.mkdir(parents=True, exist_ok=True)
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
only = argv[argv.index("--only") + 1] if "--only" in argv else None
if only in (None, "keep"):
    building("keep", "keep-hollow", (24, 24), ["storey-0", "storey-1", "storey-2", "roof"], keep_views)
if only in (None, "tower"):
    building("tower", "corner-tower-hollow", (16, 16), ["storey-0", "storey-1", "storey-2", "stubs", "roof"], tower_views)
