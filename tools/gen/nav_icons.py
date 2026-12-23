"""Eldoria navigation race icons: flat 2D emblems (human shield+sword, elf leaf, orc double axe, dwarf hammer on hex).
Run: blender --background --python tools/gen/nav_icons.py -- <out_dir> [size]
Writes <out_dir>/nav-<race>.png (transparent, square) and <out_dir>/nav-race-icons.blend. Original shapes, no external references."""
import math
import sys
import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
out_dir = argv[0] if argv else "."
size = int(argv[1]) if len(argv) > 1 else 256
style = argv[2] if len(argv) > 2 else "3d"  # "3d" (extruded, bevelled, lit) or "flat"

DARK = (0.05, 0.04, 0.04)


def rot(pts, deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return [(x * c - y * s, x * s + y * c) for x, y in pts]


def rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def scale(pts, k):
    return [(x * k, y * k) for x, y in pts]


def circle(cx, cy, r, n=28):
    return [(cx + r * math.cos(2 * math.pi * i / n), cy + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def hexagon(r):
    return [(r * math.cos(math.radians(60 * i + 30)), r * math.sin(math.radians(60 * i + 30))) for i in range(6)]


def leaf():
    right, left = [], []
    n = 14
    for i in range(n + 1):
        t = i / n
        y = -0.92 + 1.84 * t
        w = 0.62 * math.sin(math.pi * t) ** 0.8
        right.append((w, y))
        left.append((-w, y))
    return rot(right + left[::-1][1:-1], 28)


def line(x0, y0, x1, y1, w=0.035):
    dx, dy = x1 - x0, y1 - y0
    n = math.hypot(dx, dy)
    nx, ny = -dy / n * w, dx / n * w
    return [(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)]


def blade(side):
    return [(side * 0.07, 0.05), (side * 0.6, -0.15), (side * 0.72, 0.25), (side * 0.6, 0.65), (side * 0.07, 0.5)][:: int(side)]


def crescent(side):
    # axe blade: outer arc, inner arc; side = +1 right, -1 left
    pts = []
    for i in range(9):
        a = math.radians(-60 + 120 * i / 8)
        pts.append((side * (0.12 + 0.62 * math.cos(a)), 0.45 + 0.5 * math.sin(a)))
    for i in range(9):
        a = math.radians(60 - 120 * i / 8)
        pts.append((side * (0.12 + 0.22 * math.cos(a)), 0.45 + 0.34 * math.sin(a)))
    return pts if side > 0 else pts[::-1]


def eagle():
    right = [(0.0, 0.66), (0.09, 0.58), (0.11, 0.46), (0.2, 0.46), (0.45, 0.66), (0.74, 0.6), (0.68, 0.44), (0.76, 0.3), (0.62, 0.22), (0.66, 0.06), (0.5, 0.0), (0.5, -0.14), (0.3, -0.12), (0.16, -0.2), (0.24, -0.5), (0.12, -0.6), (0.0, -0.74)]
    left = [(-x, y) for x, y in right[1:-1]][::-1]
    return right + left


SHIELD = [(-0.8, 0.8), (0.8, 0.8), (0.8, 0.0), (0.55, -0.45), (0.0, -0.95), (-0.55, -0.45), (-0.8, 0.0)]

# race -> list of (polygon, rgb, z). The first layer is the dark outline of the silhouette (scaled copy).
BLADE = [(-0.08, -0.55), (0.08, -0.55), (0.08, 0.5), (0.0, 0.66), (-0.08, 0.5)]
ICONS = {
    "human": [
        (SHIELD, (0.16, 0.30, 0.74), 1, True),
        (scale(eagle(), 0.95), (0.96, 0.80, 0.28), 2, False),
        ([(-0.07, 0.5), (0.07, 0.5), (0.0, 0.36)], (0.92, 0.45, 0.12), 3, False),
        (circle(0.0, 0.54, 0.035, 12), (0.1, 0.08, 0.06), 3, False),
    ],
    "elf": [
        (leaf(), (0.22, 0.66, 0.33), 1, True),
        (rot(line(0, -0.8, 0, 0.8), 28), (0.80, 0.95, 0.72), 2, False),
        (rot(line(0, -0.25, 0.36, 0.05), 28), (0.80, 0.95, 0.72), 2, False),
        (rot(line(0, -0.25, -0.36, 0.05), 28), (0.80, 0.95, 0.72), 2, False),
        (rot(line(0, 0.2, 0.26, 0.42), 28), (0.80, 0.95, 0.72), 2, False),
        (rot(line(0, 0.2, -0.26, 0.42), 28), (0.80, 0.95, 0.72), 2, False),
    ],
    "orc": [
        (circle(0, 0, 0.98, 32), (0.38, 0.12, 0.10), 1, True),
        (rect(-0.07, -0.85, 0.07, 0.75), (0.80, 0.76, 0.66), 2, False),
        (blade(1), (0.86, 0.33, 0.20), 2, False),
        (blade(-1), (0.86, 0.33, 0.20), 2, False),
        ([(-0.07, 0.75), (0.07, 0.75), (0.0, 0.95)], (0.80, 0.76, 0.66), 2, False),
    ],
    "dwarf": [
        (hexagon(0.98), (0.80, 0.50, 0.12), 1, True),
        (rect(-0.07, -0.72, 0.07, 0.3), (0.45, 0.30, 0.16), 2, False),
        (rect(-0.5, 0.06, 0.5, 0.46), (0.72, 0.74, 0.78), 2, False),
        (rect(-0.5, 0.06, -0.36, 0.46), (0.50, 0.52, 0.58), 3, False),
        (rect(0.36, 0.06, 0.5, 0.46), (0.50, 0.52, 0.58), 3, False),
    ],
}


def material(name, rgb):
    m = bpy.data.materials.new(name)
    # Workbench shows diffuse_color through the sRGB transform: pre-linearise so the PNG matches the intended colour.
    m.diffuse_color = (rgb[0] ** 2.2, rgb[1] ** 2.2, rgb[2] ** 2.2, 1.0)
    return m


def poly_object(name, pts, rgb, z):
    mesh = bpy.data.meshes.new(name)
    verts = [(x, y, z * 0.01) for x, y in pts]
    mesh.from_pydata(verts, [], [list(range(len(verts)))])
    mesh.update()
    ob = bpy.data.objects.new(name, mesh)
    ob.data.materials.append(material(name, rgb))
    bpy.context.scene.collection.objects.link(ob)
    return ob


def solid_object(name, pts, rgb, z0, depth, metal):
    import bmesh

    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    verts = [bm.verts.new((x, y, z0)) for x, y in pts]
    face = bm.faces.new(verts)
    if face.normal.z < 0:
        face.normal_flip()
    res = bmesh.ops.extrude_face_region(bm, geom=[face])
    moved = [v for v in res["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=(0, 0, depth), verts=moved)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    ob = bpy.data.objects.new(name, mesh)
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (rgb[0] ** 2.2, rgb[1] ** 2.2, rgb[2] ** 2.2, 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = 0.38
    ob.data.materials.append(m)
    bpy.context.scene.collection.objects.link(ob)
    bev = ob.modifiers.new("bevel", "BEVEL")
    bev.width = min(0.035, depth * 0.45)
    bev.segments = 3
    bev.limit_method = "ANGLE"
    for poly in ob.data.polygons:
        poly.use_smooth = True
    return ob


def build3d(race):
    import mathutils

    clear()
    sc = bpy.context.scene
    for i, (pts, rgb, z, outline) in enumerate(ICONS[race]):
        if outline:
            solid_object(f"{race}_outline", scale(pts, 1.07), DARK, 0.0, 0.12, 0.1)
        z0 = 0.0 if outline else 0.12 + 0.05 * (z - 2) if z >= 2 else 0.0
        depth = 0.18 if z == 1 else 0.07 + 0.03 * (z - 2)
        solid_object(f"{race}_{i}", pts, rgb, z0 if z >= 2 else 0.0, depth if z == 1 else depth, 0.55 if z >= 2 else 0.05)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 2.5
    cam.location = (0.0, 0.0, 6.0)
    cam.rotation_euler = (math.radians(0), 0, 0)
    sc.collection.objects.link(cam)
    sc.camera = cam
    for name, loc, energy, kind in (("key", (-2.5, 3.0, 4.0), 4.0, "SUN"), ("fill", (3.0, -2.0, 3.0), 1.4, "SUN")):
        ld = bpy.data.lights.new(name, kind)
        ld.energy = energy
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        direction = mathutils.Vector((0, 0, 0)) - mathutils.Vector(loc)
        lo.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(lo)
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.75, 0.78, 0.85, 1)
    bg.inputs["Strength"].default_value = 0.9
    sc.world = world
    sc.render.engine = "BLENDER_EEVEE"
    sc.eevee.taa_render_samples = 64
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x = sc.render.resolution_y = size
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.filepath = f"{out_dir}/nav-{race}.png"
    bpy.ops.render.render(write_still=True)


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def build(race):
    clear()
    sc = bpy.context.scene
    for i, (pts, rgb, z, outline) in enumerate(ICONS[race]):
        if outline:
            poly_object(f"{race}_outline", scale(pts, 1.07), DARK, 0)
        poly_object(f"{race}_{i}", pts, rgb, z)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 2.3
    cam.location = (0, 0, 5)
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "FLAT"
    sc.display.shading.color_type = "MATERIAL"
    sc.display.render_aa = "16"
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x = sc.render.resolution_y = size
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.filepath = f"{out_dir}/nav-{race}.png"
    bpy.ops.render.render(write_still=True)
    return sc


for race in ICONS:
    if style == "flat":
        build(race)
    else:
        build3d(race)
bpy.ops.wm.save_as_mainfile(filepath=f"{out_dir}/nav-race-icons.blend")
