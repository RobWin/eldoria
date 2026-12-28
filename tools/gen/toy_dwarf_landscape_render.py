"""Coloured previews of the toy dwarf landscape kit: per-asset views, kit overview, assembled fortress scene, comparison.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_dwarf_landscape_render.py -- [--parts] [--overview] [--scene] [--compare] [--only id,id]
      [--samples N] [--scale PERCENT] [--reference "FILE|x0,y0,x1,y1"]... [--out DIR]

Reads assets/export/<id>.glb (run `node tools/assets.mjs prepare <id>` first) and the light hints of the specs. Nothing is
written into the repository; default output %USERPROFILE%/Documents/EldoriaBackup/toy-dwarf-landscape-preview.
Scene-only stand-ins, NOT part of the kit: water plane, the rock massif around the castle, distant peaks, clouds, player figure, and the point lights that a
Studio place would need. Spruces, rocks, bushes and grass tiles are the env-toy-* builders of toy_nature.py and toy_nature_ground.py.
"""
from __future__ import annotations

import json
import math
import os
import random
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_dwarf_landscape as kit  # noqa: E402
import toy_nature  # noqa: E402
import toy_nature_ground  # noqa: E402

tn = kit.tn
NATURE = {**toy_nature.ASSETS, **toy_nature_ground.ASSETS}
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def option(name, default=None):
    return argv[argv.index(name) + 1] if name in argv else default


DOCS = Path(os.path.expanduser("~/Documents/EldoriaBackup"))
OUT = Path(option("--out", DOCS / "toy-dwarf-landscape-preview"))
SAMPLES, SCALE = int(option("--samples", 48)), int(option("--scale", 100))
IDS = option("--only", ",".join(kit.ASSETS)).split(",")
REFS = [argv[i + 1] for i, a in enumerate(argv) if a == "--reference"] or [
    f"{DOCS / 'robelior-design' / 'buildings-dwarf.webp'}|1088,96,1442,284", f"{DOCS / 'robelior-design' / 'buildings-dwarf.webp'}|756,96,1077,284"]
P = "env-toydwarf-"
MESHES, MATS = {}, {}


# ------------------------------------------------------------------ set-up
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MESHES.clear()
    MATS.clear()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 5
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    return sc


def material(kind, colour=None):
    """kind: solid / neon read the vertex colour (sRGB numbers), flat and emit use the given linear colour."""
    key = (kind, colour)
    if key in MATS:
        return MATS[key]
    m = bpy.data.materials.new(kind)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.92
    if kind in ("solid", "neon"):
        attr, gamma = nt.nodes.new("ShaderNodeAttribute"), nt.nodes.new("ShaderNodeGamma")
        attr.attribute_name, gamma.inputs["Gamma"].default_value = "Col", 2.2
        nt.links.new(attr.outputs["Color"], gamma.inputs["Color"])
        nt.links.new(gamma.outputs["Color"], bsdf.inputs["Emission Color" if kind == "neon" else "Base Color"])
        if kind == "neon":
            bsdf.inputs["Base Color"].default_value = (0, 0, 0, 1)
            bsdf.inputs["Emission Strength"].default_value = 1.35
    elif kind == "emit":
        bsdf.inputs["Base Color"].default_value = (0, 0, 0, 1)
        bsdf.inputs["Emission Color"].default_value = (*colour, 1)
        bsdf.inputs["Emission Strength"].default_value = 1.0
    else:
        bsdf.inputs["Base Color"].default_value = (*colour, 1)
        if kind == "water":
            bsdf.inputs["Roughness"].default_value = 0.12
    MATS[key] = m
    return m


def part_mesh(name, part, mat="solid"):
    me = bpy.data.meshes.new(name)
    verts, faces, cols = [], [], []
    for pts, cc in part.faces:
        faces.append(list(range(len(verts), len(verts) + len(pts))))
        verts += [tuple(q) for q in pts]
        cols += [v for c in cc for v in c]
    me.from_pydata(verts, [], faces)
    me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER").data.foreach_set("color", cols)
    me.materials.append(material(mat))
    return me


def meshes(aid):
    """Meshes of an asset: kit assets from the exported GLB, env-toy-* straight from their builder."""
    if aid in MESHES:
        return MESHES[aid]
    if aid in NATURE:
        cfg = NATURE[aid]
        MESHES[aid] = [part_mesh(aid, cfg["fn"](random.Random(cfg["seed"])))]
        return MESHES[aid]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(kit.REPO / "assets" / "export" / f"{aid}.glb"))
    out = []
    for o in [q for q in bpy.data.objects if q not in before]:
        if o.type == "MESH":
            me = o.data
            me.transform(o.matrix_world)
            assert me.color_attributes, f"{aid}: COLOR_0 missing in the GLB"
            me.color_attributes[0].name = "Col"
            me.materials.clear()
            me.materials.append(material("neon" if o.name.split(".")[0].endswith("_Neon") else "solid"))
            me.shade_flat()
            out.append(me)
        bpy.data.objects.remove(o)
    MESHES[aid] = out
    return out


def put(aid, x=0.0, y=0.0, z=0.0, deg=0.0, scale=1.0, lights=0.0):
    aid = aid if aid.startswith("env-") else P + aid
    m = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(deg), 4, "Z") @ Matrix.Scale(scale, 4)
    for me in meshes(aid):
        o = bpy.data.objects.new(me.name, me)
        bpy.context.scene.collection.objects.link(o)
        o.matrix_world = m
    if lights and aid.startswith(P):
        for q in json.loads((kit.REPO / "assets" / "specs" / f"{aid}.json").read_text(encoding="utf-8"))["lights"]:
            d = bpy.data.lights.new("l", "POINT")
            d.energy = lights * q["rangeStuds"] ** 2
            d.color = (1.0, 0.5, 0.16) if q["colour"] == "#FFB347" else (0.15, 0.5, 1.0)
            d.shadow_soft_size = 0.5
            o = bpy.data.objects.new("l", d)
            bpy.context.scene.collection.objects.link(o)
            o.location = m @ Vector(q["positionStuds"])


def sky(sc, top, low, light):
    """Vertical gradient for the camera, plain bluish light of the given strength for the scene."""
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    new, link = nt.nodes.new, nt.links.new
    geo, sep, ramp = new("ShaderNodeTexCoord"), new("ShaderNodeSeparateXYZ"), new("ShaderNodeValToRGB")
    link(geo.outputs["Generated"], sep.inputs[0])
    link(sep.outputs["Z"], ramp.inputs[0])
    ramp.color_ramp.elements[0].color, ramp.color_ramp.elements[1].color = (*low, 1), (*top, 1)
    ramp.color_ramp.elements[1].position = 0.45
    cam, amb, path, mix, out = new("ShaderNodeBackground"), new("ShaderNodeBackground"), new("ShaderNodeLightPath"), new("ShaderNodeMixShader"), new("ShaderNodeOutputWorld")
    link(ramp.outputs[0], cam.inputs[0])
    amb.inputs[0].default_value, amb.inputs[1].default_value = (0.72, 0.82, 1.0, 1), light
    link(path.outputs["Is Camera Ray"], mix.inputs[0])
    link(amb.outputs[0], mix.inputs[1])
    link(cam.outputs[0], mix.inputs[2])
    link(mix.outputs[0], out.inputs[0])


def sun(sc, energy, elevation, azimuth, colour=(1.0, 0.93, 0.8)):
    """Sun from azimuth (degrees, 0 = from the front / -Y, positive = from the right)."""
    d = bpy.data.lights.new("sun", "SUN")
    d.energy, d.angle, d.color = energy, math.radians(3), colour
    o = bpy.data.objects.new("sun", d)
    sc.collection.objects.link(o)
    a, e = math.radians(azimuth), math.radians(elevation)
    o.rotation_euler = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))).to_track_quat("Z", "Y").to_euler()


def camera(sc, loc, target, lens=35.0, ortho=None):
    cd = bpy.data.cameras.new("cam")
    cd.lens, cd.clip_end = lens, 6000
    if ortho:
        cd.type, cd.ortho_scale = "ORTHO", ortho
    o = bpy.data.objects.new("cam", cd)
    sc.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    sc.camera = o


def render(sc, name, w, h, scale=100):
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = w, h, scale
    sc.render.filepath = str(OUT / name)
    bpy.ops.render.render(write_still=True)
    print("rendered", name, flush=True)


def plane(size, loc, mat, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.scale = (*size, 1)
    o.data.materials.append(mat)
    return o


def figure(x, y, z, deg=0.0):
    """Blocky five stud player stand-in for scale."""
    m = kit.turn(deg, x, y, z)
    for c, s, col in (((0, 0, 3.0), (2, 1, 2), (0.10, 0.16, 0.42)), ((0, 0, 4.6), (1.2, 1.2, 1.2), (0.75, 0.45, 0.28)), ((-1.5, 0, 3), (1, 1, 2), (0.75, 0.45, 0.28)),
                      ((1.5, 0, 3), (1, 1, 2), (0.75, 0.45, 0.28)), ((-0.5, 0, 1), (0.96, 1, 2), (0.12, 0.07, 0.04)), ((0.5, 0, 1), (0.96, 1, 2), (0.12, 0.07, 0.04))):
        bpy.ops.mesh.primitive_cube_add(size=1)
        o = bpy.context.object
        o.matrix_world = m @ Matrix.Translation(c) @ Matrix.Diagonal((*s, 1))
        o.data.materials.append(material("flat", col))


# ------------------------------------------------------------------ per asset and overview
VIEWS = {"front": (0, -1, 0.1), "side": (1, 0, 0.1), "rear": (0, 1, 0.1), "three-quarter": (0.75, -1, 0.5)}


def render_parts():
    for aid in IDS:
        sc = reset()
        sky(sc, (0.55, 0.62, 0.72), (0.72, 0.77, 0.84), 0.75)
        spec = json.loads((kit.REPO / "assets" / "specs" / f"{aid}.json").read_text(encoding="utf-8"))
        lo, hi = Vector(spec["boundsStuds"]["min"]), Vector(spec["boundsStuds"]["max"])
        put(aid, lights=0.35)
        size, mid = (hi - lo).length, (lo + hi) / 2
        plane((size * 8, size * 8), (0, 0, lo.z - 0.02), material("flat", (0.52, 0.56, 0.62)))
        for name, v in VIEWS.items():
            for o in [q for q in sc.objects if q.type == "CAMERA" or q.name.startswith("sun")]:
                bpy.data.objects.remove(o)
            yaw = {"side": 90, "rear": 180}.get(name, 0)
            sun(sc, 2.6, 48, yaw - 35)
            camera(sc, mid + Vector(v).normalized() * size * 2.5, mid, ortho=size * (1.02 if name == "three-quarter" else 1.1))
            render(sc, f"{aid}-{name}.png", 700, 700)


def board(cells, cols, name, w, h, title_size=30):
    """Contact sheet; cells = [(image file, label)] fitted into w x h."""
    sc = reset()
    sc.cycles.samples, sc.cycles.use_denoising = 1, False
    sky(sc, (0.012, 0.018, 0.035), (0.012, 0.018, 0.035), 0)
    rows, bar = math.ceil(len(cells) / cols), title_size * 2
    for i, (file, label) in enumerate(cells):
        cx, cy = (i % cols + 0.5) * w, -((i // cols) * (h + bar) + h / 2)
        img = bpy.data.images.load(str(file))
        f = min((w - 12) / img.size[0], (h - 12) / img.size[1])
        m = bpy.data.materials.new("img")
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        tex, em, out = nt.nodes.new("ShaderNodeTexImage"), nt.nodes.new("ShaderNodeEmission"), nt.nodes.new("ShaderNodeOutputMaterial")
        tex.image = img
        nt.links.new(tex.outputs[0], em.inputs[0])
        nt.links.new(em.outputs[0], out.inputs[0])
        plane((img.size[0] * f, img.size[1] * f), (cx, 0, cy), m, (math.radians(90), 0, 0))
        d = bpy.data.curves.new("t", "FONT")
        d.body, d.size, d.align_x = label, title_size, "CENTER"
        d.materials.append(material("emit", (0.95, 0.75, 0.35)))
        o = bpy.data.objects.new("t", d)
        sc.collection.objects.link(o)
        o.location, o.rotation_euler = (cx, -1, cy - h / 2 - title_size * 1.1), (math.radians(90), 0, 0)
    W, H = cols * w, rows * (h + bar)
    camera(sc, (W / 2, -1000, -H / 2), (W / 2, 0, -H / 2), ortho=max(W, H))
    render(sc, name, W, H)


def render_overview():
    board([(OUT / f"{a}-three-quarter.png", a.replace(P, "")) for a in kit.ASSETS], 4, "uebersicht.png", 560, 560)
    for a in IDS:
        board([(OUT / f"{a}-{v}.png", v) for v in VIEWS], 4, f"{a}-sheet.png", 480, 480, 22)


# ------------------------------------------------------------------ the fortress scene
def peak(x, y, r, h, seed, snowline=0.5):
    """Scene-only distant mountain: faceted cone with ridges, snow above the snow line."""
    rng, p, n = random.Random(seed), tn.Part(), 15
    radii = [(0, 1.0), (0.17, 0.80), (0.34, 0.62), (snowline, 0.45), (0.66, 0.31), (0.84, 0.15)]
    ph = rng.uniform(0, 6)
    rings = []
    for f, s in radii:
        rings.append([Vector((math.cos(ph + 2 * math.pi * i / n) * r * s * rng.uniform(0.8, 1.22), math.sin(ph + 2 * math.pi * i / n) * r * s * rng.uniform(0.8, 1.22),
                              h * f * rng.uniform(0.86, 1.14))) for i in range(n)])
    tip, hint = Vector((0, 0, h)), Vector((0, 0, h * 0.2))
    rock, white = "#7488AE", "#EAF1FF"
    for a, b, f in zip(rings, rings[1:], range(5)):
        for i in range(n):
            j = (i + 1) % n
            c = white if f == 4 or f == 3 and i % 4 else rock
            p.poly([a[i], a[j], b[j]], c, hint, tint=rng.uniform(0.9, 1.1))
            p.poly([a[i], b[j], b[i]], white if f == 2 and i % 3 == 0 else c, hint, tint=rng.uniform(0.9, 1.1))
    for i in range(n):
        p.poly([rings[-1][i], rings[-1][(i + 1) % n], tip], white, hint)
    o = bpy.data.objects.new("peak", part_mesh("peak", p))
    bpy.context.scene.collection.objects.link(o)
    o.location = (x, y, -10)


def massif(items, seed):
    """Scene-only living rock around the castle: big boulders (x, y, z0, z1, rx, ry) with smaller ones at the foot and snow."""
    rng, p = random.Random(seed), kit.Mesh()
    lim = (-1e4, 1e4, -1e4, 1e4, 1e4)
    def drift(x, y, z, r):                                   # two uneven lumps instead of one lid
        for dx, dy, f in ((-0.16, -0.12, 0.50), (0.24, -0.05, 0.38)):
            kit.snow(p, x + dx * r, y + dy * r, z - r * 0.03, r * f, r * f, r * rng.uniform(0.16, 0.26), rng, None, r * 0.10, 9, 0.45)
    for x, y, z0, z1, rx, ry in items:
        kit.boulder(p, x, y, z0, z1, rx, ry, rng, lim)
        drift(x, y, z1, rx)
        for i in range(16):
            a = -0.2 - 2.75 * ((i * 0.618) % 1)
            f, h = rng.uniform(0.20, 0.40), rng.uniform(0.22, 0.92)
            k = 1.0 - 0.30 * h
            bx, by, zt = x + math.cos(a) * rx * k, y + math.sin(a) * ry * k, z0 + (z1 - z0) * h
            kit.boulder(p, bx, by, max(z0, zt - rx * rng.uniform(1.2, 2.4)), zt, rx * f, ry * f, rng, lim)
            if i % 3 != 2:
                drift(bx, by, zt, rx * f)
    o = bpy.data.objects.new("massif", part_mesh("massif", p))
    bpy.context.scene.collection.objects.link(o)


def hall(x, y, z):
    """Lit hall behind an open gate at (x, y, z): kit paving, a kit wall 16 studs behind, warm light."""
    for i in range(4):
        for j in range(4):
            put("tile-paving", x - 12 + i * 8, y - 4 + j * 8, z - 0.45, 90 * ((i + j) % 4))
    for lv in (0, 16):
        put("cliff-wall-a", x, y + 32, z + lv, lights=0.5)
    for dx, h, e in ((-5, 9, 9000), (5, 9, 9000), (0, 15, 7000)):
        d = bpy.data.lights.new("l", "POINT")
        d.energy, d.color, d.shadow_soft_size = e, (1.0, 0.45, 0.13), 1.5
        o = bpy.data.objects.new("l", d)
        bpy.context.scene.collection.objects.link(o)
        o.location = (x + dx, y + 13, z + h)


def cloud(x, y, z, s, rng):
    for _ in range(5):
        bpy.ops.mesh.primitive_cube_add(size=1, location=(x + rng.uniform(-30, 30) * s, y + rng.uniform(-6, 6), z + rng.uniform(-3, 5) * s))
        o = bpy.context.object
        o.scale = (rng.uniform(22, 40) * s, 14 * s, rng.uniform(8, 13) * s)
        o.data.materials.append(material("emit", (0.86, 0.92, 1.0)))
        o.visible_shadow = False


def caps(x0, x1, y, z, deg=0):
    """One snow cap per 16 studs from x0 to x1."""
    for i in range(round((x1 - x0) / 16)):
        put("cliff-cap-snow", x0 + 8 + i * 16, y, z, deg)


def terrace(x0, x1, y, z, depth, lit, skip=(), snow=True):
    """Terrace of one cliff level: corner, 32 stud walls, corner; side walls run back into the mountain. skip = x centres left out."""
    put("cliff-corner-out", x0 + 8, y, z, -90, lights=lit)
    put("cliff-corner-out", x1 - 8, y, z, lights=lit)
    x = x0 + 32
    while x < x1 - 16:
        if x not in skip:
            put("cliff-wall-a", x, y, z, lights=lit)
        x += 32
    for i in range(depth):
        put("cliff-wall-a", x1 - 8, y + 24 + 32 * i, z, 90, lights=lit)
        put("cliff-wall-a", x0 + 8, y + 24 + 32 * i, z, -90, lights=lit)
    if snow:
        caps(x0 + 16, x1 - 16, y, z + 16)
        for cx, d in ((x0 + 8, -90), (x1 - 8, 90)):
            put("cliff-cap-snow", cx, y, z + 16)
            put("cliff-cap-snow", cx, y, z + 16.12, d)


def render_scene():
    sc = reset()
    rng = random.Random(77)
    sky(sc, (0.06, 0.22, 0.70), (0.50, 0.73, 1.0), 0.62)
    sun(sc, 2.6, 38, -46, (1.0, 0.90, 0.74))
    lit = 0.9
    # --- the mountain castle: court on level 1, gate on levels 2 and 3, set-back terraces above
    terrace(-96, 32, 0, 0, 2, lit, snow=False)
    for i in range(16):                                      # court paving at z = 16 (tile tops flush with stairs and viaduct deck)
        for j in range(5):
            put("tile-paving", -92 + i * 8, 4 + j * 8, 15.55, 90 * rng.randint(0, 3))
    gx = -32
    put("cliff-hall-gate", gx, 48, 16, lights=lit)
    for s in (-1, 1):
        for lv in (16, 32):
            put("cliff-wall-a", gx + s * 32, 48, lv, lights=lit)
            put("cliff-corner-out", gx + s * 56, 48, lv, 0 if s > 0 else -90, lights=lit)
            put("cliff-wall-a", gx + s * 56, 72, lv, 90 * s, lights=lit)
    caps(gx - 48, gx + 48, 48, 48)
    for s in (-1, 1):
        put("cliff-cap-snow", gx + s * 56, 48, 48)
        put("cliff-cap-snow", gx + s * 56, 48, 48.12, 90 * s)
    put("cliff-hall-gate", gx, 72, 48, lights=lit)           # upper hall
    for s in (-1, 1):
        for lv in (48, 64):
            put("cliff-corner-out", gx + s * 24, 72, lv, 0 if s > 0 else -90, lights=lit)
        put("cliff-cap-snow", gx + s * 24, 72, 80)
        put("cliff-cap-snow", gx + s * 24, 72, 80.12, 90 * s)
        put("cliff-corner-out", gx + s * 56, 80, 48, 0 if s > 0 else -90, lights=lit)
        put("cliff-wall-a", gx + s * 32, 80, 48, lights=lit)
        caps(gx + s * 40 - 24, gx + s * 40 + 24, 80, 64)
    caps(gx - 16, gx + 16, 72, 80)
    put("cliff-wall-a", gx, 92, 80, lights=lit)
    caps(gx - 16, gx + 16, 92, 96)
    hall(gx, 48, 16)
    hall(gx, 72, 48)
    # living rock: the terraces are carved out of it
    massif([(-122, 34, 0, 62, 24, 26), (-112, 74, 10, 98, 27, 26), (-140, 0, 0, 34, 20, 20), (-150, 60, 0, 78, 30, 30), (-84, 112, 40, 128, 27, 24), (-44, 128, 60, 150, 30, 24), (0, 116, 50, 134, 26, 22),
            (42, 104, 14, 104, 20, 20), (50, 70, 0, 60, 14, 17), (60, 116, 0, 84, 26, 24), (-96, 146, 40, 160, 34, 26), (24, 150, 40, 170, 38, 28)], 5)
    # --- stairs to the court
    put("stairs-carved", gx, -22.2, 0, lights=lit)
    # --- viaduct over the gorge, into a second gate on the far side
    vy = 20
    for x, aid in ((40, "viaduct-pier"), (64, "viaduct-span"), (88, "viaduct-pier"), (112, "viaduct-span"), (136, "viaduct-pier")):
        put(aid, x, vy, 0, lights=lit)
    put("cliff-hall-gate", 152, vy, 16, -90, lights=lit)
    put("cliff-wall-a", 152, vy, 0, -90, lights=lit)
    for lv in (0, 16, 32):
        put("cliff-corner-out", 152, vy - 24, lv, -90, lights=lit)
        put("cliff-wall-a", 176, vy - 24, lv, lights=lit)
        put("cliff-wall-a", 208, vy - 24, lv, lights=lit)
        put("cliff-wall-a", 152, vy + 32, lv, -90, lights=lit)
    for y in (vy - 8, vy + 8):
        put("cliff-cap-snow", 152, y, 48, -90)
    put("cliff-cap-snow", 152, vy - 24, 48)
    put("cliff-cap-snow", 152, vy - 24, 48.12, -90)
    caps(160, 224, vy - 24, 48)
    d = bpy.data.lights.new("l", "POINT")                    # glow of the hall behind the far gate
    d.energy, d.color, d.shadow_soft_size = 12000, (1.0, 0.45, 0.13), 1.5
    o = bpy.data.objects.new("l", d)
    sc.collection.objects.link(o)
    o.location = (168, vy, 28)
    put("cliff-wall-a", 174, vy, 16, -90)
    for x in (72, 104, 136):                                 # head of the gorge
        for lv in (0, 16):
            put("cliff-wall-a", x, 104, lv, lights=lit)
    caps(56, 152, 104, 32)
    massif([(84, 134, 10, 88, 26, 22), (122, 136, 10, 108, 30, 24), (160, 112, 10, 92, 24, 26), (196, 60, 30, 110, 30, 30), (232, 24, 0, 96, 28, 28), (176, 90, 30, 130, 26, 26), (250, -20, 0, 60, 24, 24)], 9)
    # --- valley: water in the gorge, meadow banks with paving, track, crystals, snow
    plane((2000, 2000), (0, 700, -1.2), material("flat", (0.30, 0.42, 0.55)))
    plane((150, 900), (92, 200, -0.45), material("water", (0.03, 0.30, 0.46)))
    for i in range(-20, 8):
        for j in range(-12, 0):
            x, y = i * 8 + 4, j * 8 + 4
            shore = 40 + 6 * math.sin(y * 0.09) - max(0, -y - 40) * 0.35
            if x > shore:
                continue
            paved = abs(x - gx) < 12 or (-62 < y < -46 and x < shore - 6)
            put("tile-paving" if paved else "env-toy-ground-grass", x, y, -0.5, 90 * rng.randint(0, 3))
            if not paved and x > shore - 9:
                put("env-toy-rock-chunk-a", x + rng.uniform(1, 5), y + rng.uniform(-3, 3), -0.6, rng.uniform(0, 360), rng.uniform(1.1, 2.0))
    for i in range(6):
        put("rail-straight", -78 + i * 16, -52, 0, 90)
    put("ore-cart", 2, -52, kit.RAIL_TOP, 90)
    put("ore-cart", -10.5, -52, kit.RAIL_TOP, 90)
    for x, y, d, s in ((18, -39, 10, 1.0), (25, -34, 130, 0.7), (-64, -14, 60, 1.0), (132, -4, 40, 1.4), (139, -16, 0, 1.0)):
        put("ore-crystal-blue", x, y, 0 if x < 100 else -0.5, d, s, lights=0.4)
    for x, y, d, s in ((-16, -14, 0, 1.0), (-50, -13, 160, 1.1), (8, -13, 20, 1.2), (30, -20, 80, 0.9), (-78, -36, 10, 1.3), (-14, -40, 200, 0.7), (32, -58, 50, 1.0), (-84, -14, 30, 1.2)):
        put("snow-mound", x, y, 0, d, s)
    for x, y, s in ((-76, -20, 0.95), (-88, -30, 1.15), (-60, -34, 0.7), (-10, -22, 0.6), (4, -24, 0.8), (18, -18, 0.95), (28, -10, 0.7), (-100, -14, 1.2), (-108, -40, 1.3), (-92, -56, 1.0), (12, -30, 0.5), (36, -44, 0.6)):
        put("env-toy-spruce-a", x, y, 0, rng.uniform(0, 360), s)
    for x, y, s in ((-22, -34, 1.1), (-46, -40, 1.2), (6, -40, 1.0), (-70, -44, 1.2), (24, -48, 1.1)):
        put("env-toy-bush-a", x, y, 0, rng.uniform(0, 360), s)
    # trees on the terraces and on the far cliffs
    for x, y, z, s in ((-84, 30, 16, 0.75), (-88, 14, 16, 0.6), (24, 36, 16, 0.7), (18, 30, 16, 0.5), (-78, 60, 49.3, 0.7), (-66, 62, 49.3, 0.5), (14, 62, 49.3, 0.65), (4, 64, 49.3, 0.45),
                       (-82, 86, 65.3, 0.8), (-70, 88, 65.3, 0.6), (18, 88, 65.3, 0.8), (6, 90, 65.3, 0.55), (168, -2, 49, 0.9), (184, 0, 49, 1.1), (200, -4, 49, 0.8), (212, 0, 49, 1.2), (158, 48, 49, 0.9), (76, 106, 33.2, 0.7), (92, 108, 33.2, 0.9), (128, 106, 33.2, 0.8)):
        put("env-toy-spruce-a", x, y, z, rng.uniform(0, 360), s)
    figure(gx + 2, -44, 0, 20)
    figure(gx - 3, 26, 16)
    figure(80, 16, 16, 70)
    # --- backdrop stand-ins
    for x, y, r, h, sd in ((-60, 420, 230, 280, 3), (-300, 420, 230, 260, 5), (170, 560, 230, 300, 8), (330, 480, 210, 250, 13), (500, 620, 260, 330, 21), (40, 760, 320, 400, 34)):
        peak(x, y, r, h, sd)
    for x, y, z, s in ((150, 380, 170, 1.0), (60, 420, 215, 0.7), (330, 400, 240, 1.1), (-210, 340, 210, 1.0)):
        cloud(x, y, z, s, rng)
    shots = {"szene.png": ((46, -156, 50), (28, 34, 31), 25), "szene-tor.png": ((-10, -64, 30), (-33, 40, 32), 26), "szene-viadukt.png": ((44, -58, 24), (92, 24, 14), 26), "szene-gleis.png": ((26, -78, 10), (-12, -30, 9), 28)}
    for name, (loc, target, lens) in shots.items():
        if option("--shot", name) != name:
            continue
        for o in [q for q in sc.objects if q.type == "CAMERA"]:
            bpy.data.objects.remove(o)
        camera(sc, loc, target, lens)
        render(sc, name, 1920, 1080, SCALE)


# ------------------------------------------------------------------ comparison with the private sheets
def crop(spec, target):
    file, rect = spec.rsplit("|", 1)
    x0, y0, x1, y1 = map(int, rect.split(","))
    img = bpy.data.images.load(file)
    w, h = img.size
    px = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    cut = np.ascontiguousarray(px.reshape(h, w, 4)[h - y1:h - y0, x0:x1])
    new = bpy.data.images.new("crop", x1 - x0, y1 - y0)
    new.pixels.foreach_set(cut.ravel())
    new.filepath_raw, new.file_format = str(target), "PNG"
    new.save()


def render_compare():
    """Sheet crops above, own renders below. The crops only pass through a temporary folder."""
    with tempfile.TemporaryDirectory() as tmp:
        reset()
        cells = []
        for i, spec in enumerate(REFS[:2]):
            crop(spec, Path(tmp) / f"ref{i}.png")
            cells.append((Path(tmp) / f"ref{i}.png", "Vorlage (privat)"))
        cells += [(OUT / "szene.png", "Baukasten env-toydwarf-* (Blender)"), (OUT / "szene-tor.png", "Baukasten env-toydwarf-* (Blender)")]
        board(cells, 2, "vergleich.png", 1200, 675)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    flags = [f for f in ("--parts", "--overview", "--scene", "--compare") if f in argv]
    for flag, fn in (("--parts", render_parts), ("--overview", render_overview), ("--scene", render_scene), ("--compare", render_compare)):
        if not flags or flag in flags:
            fn()


if __name__ == "__main__":
    main()
