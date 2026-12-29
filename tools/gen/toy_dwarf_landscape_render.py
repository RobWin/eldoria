"""Coloured previews of the toy dwarf landscape kit: per-asset views, kit overview, assembled fortress scene, comparison.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_dwarf_landscape_render.py -- [--parts] [--overview] [--scene] [--hall] [--compare] [--only id,id]
      [--samples N] [--scale PERCENT] [--gpu] [--reference "FILE|x0,y0,x1,y1"]... [--out DIR]

Reads assets/export/<id>.glb (run `mise exec -- node tools/assets.mjs prepare <id>` first) and the light hints of the specs. Nothing is
written into the repository; default output %USERPROFILE%/Documents/EldoriaBackup/toy-dwarf-landscape-preview.
Scene-only stand-ins, NOT part of the kit: water plane, the dark tunnel behind the mine gate, the rock massif around the castle, distant peaks, clouds, player figure, and the point lights that a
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
    f"{DOCS / 'robelior-design' / 'buildings-dwarf.webp'}|{rect}" for rect in ("1088,96,1442,284", "756,96,1077,284", "188,96,505,284")]
OWN = ("szene.png", "szene-gleis.png", "szene-tor.png", "szene-statue.png", "szene-halle.png")          # one own picture per --reference, in this order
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
    if "--gpu" in argv:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        for kind in ("OPTIX", "HIP", "METAL", "ONEAPI"):
            try:
                prefs.compute_device_type = kind
            except TypeError:
                continue
            prefs.get_devices()
            if any(d.type == kind for d in prefs.devices):
                for d in prefs.devices:
                    d.use = d.type == kind
                sc.cycles.device = "GPU"
                break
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
            me.name = o.name.split(".")[0]
            out.append(me)
        bpy.data.objects.remove(o)
    MESHES[aid] = out
    return out


def put(aid, x=0.0, y=0.0, z=0.0, deg=0.0, scale=1.0, lights=0.0, doors=0.0):
    """Places one asset; doors = opening angle of the gate leaves (0 = closed, as delivered)."""
    aid = aid if aid.startswith("env-") else P + aid
    m = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(deg), 4, "Z") @ Matrix.Scale(scale, 4)
    for me in meshes(aid):
        o = bpy.data.objects.new(me.name, me)
        bpy.context.scene.collection.objects.link(o)
        o.matrix_world = m
        side = {"door-l": -1, "door-r": 1}.get(me.name.split("_")[-1].split(".")[0])
        if side and doors:
            c = Matrix.Translation((side * kit.DOOR["pivot"], kit.PORTAL_BACK, 0))
            o.matrix_world = m @ c @ Matrix.Rotation(math.radians(-side * doors), 4, "Z") @ c.inverted()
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


def pillar(x, y, z, shafts):
    """Hall pillar of base, shafts and capital: 8 * shafts + 8 high."""
    put("pillar-base", x, y, z)
    for i in range(shafts):
        put("pillar-shaft", x, y, z + 4 + 8 * i)
    put("pillar-capital", x, y, z + 4 + 8 * shafts)


def render_overview():
    board([(OUT / f"{a}-three-quarter.png", a.replace(P, "")) for a in kit.ASSETS], 8, "uebersicht.png", 480, 480, 26)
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
    for x, y, z0, z1, rx, ry in items:
        kit.snow_over(p, kit.boulder(p, x, y, z0, z1, rx, ry, rng, lim), rx * 0.22, rng, lim, 0.5)
        for i in range(16):
            a = -0.2 - 2.75 * ((i * 0.618) % 1)
            f, h = rng.uniform(0.20, 0.40), rng.uniform(0.22, 0.92)
            k = 1.0 - 0.30 * h
            bx, by, zt = x + math.cos(a) * rx * k, y + math.sin(a) * ry * k, z0 + (z1 - z0) * h
            rings = kit.boulder(p, bx, by, max(z0, zt - rx * rng.uniform(1.2, 2.4)), zt, rx * f, ry * f, rng, lim)
            if i % 3 != 2:
                kit.snow_over(p, rings, rx * f * 0.32, rng, lim, 0.35)
    o = bpy.data.objects.new("massif", part_mesh("massif", p))
    bpy.context.scene.collection.objects.link(o)


def hall(x, y, z):
    """Lit hall behind an open gate at (x, y, z): kit paving, a kit wall 16 studs behind, warm light."""
    for i in range(4):
        for j in range(4):
            put("tile-paving", x - 12 + i * 8, y - 4 + j * 8, z - 0.45, 90 * ((i + j) % 4))
    for lv in (0, 16):
        put("cliff-wall-a", x, y + 32, z + lv, lights=0.5)
    for dx in (-10.5, 10.5):
        pillar(x + dx, y + 15, z, 2)
    for dx, h, e in ((-5, 9, 9000), (5, 9, 9000), (0, 15, 7000)):
        lamp(x + dx, y + 13, z + h, e)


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


def row(names, x, y, z, lit):
    """Cliff pieces side by side from the left edge x, all looking to -Y."""
    for n in names:
        w = kit.ASSETS[P + n]["fit"]["W"]
        put(n, x + w / 2, y, z, lights=lit)
        x += w


def corner_caps(x, y, z, deg):
    """Two crossed snow caps on a corner cell."""
    put("cliff-cap-snow", x, y, z)
    put("cliff-cap-snow", x, y, z + 0.12, deg)


def lamp(x, y, z, energy):
    d = bpy.data.lights.new("l", "POINT")
    d.energy, d.color, d.shadow_soft_size = energy, (1.0, 0.45, 0.13), 1.5
    o = bpy.data.objects.new("l", d)
    bpy.context.scene.collection.objects.link(o)
    o.location = (x, y, z)


def render_scene():
    """Castle in the mountain: every module of the kit is used at least once (asserted)."""
    sc = reset()
    rng = random.Random(77)
    sky(sc, (0.06, 0.22, 0.70), (0.50, 0.73, 1.0), 0.62)
    sun(sc, 2.6, 38, -40, (1.0, 0.90, 0.74))
    lit, gx = 0.9, -48
    # --- lower terrace: court on level 1; the mine gate breaks through its front and stands one level higher, closed by two ends
    put("cliff-corner-out", -104, 0, 0, -90, lights=lit)
    row(["cliff-wall-b", "cliff-wall-a", "cliff-wall-c", "cliff-mine-gate", "cliff-corner-out"], -96, 0, 0, lit)
    row(["cliff-end-l"], -32, 0, 16, lit)
    row(["cliff-end-r"], 16, 0, 16, lit)
    caps(-32, 32, 0, 32)
    for i in range(2):
        put("cliff-wall-a", 24, 24 + 32 * i, 0, 90, lights=lit)
        put("rockwall-a" if i else "cliff-wall-b", -104, 24 + 32 * i, 0, -90, lights=lit)
    put("parapet-corner", -104, 0, 16, -90)                  # breast wall on the terrace edge, open where the landing arrives
    for x in (-88, -72):
        put("parapet-straight", x, 0, 16)
    for y in (16, 32):
        put("parapet-straight", -104, y, 16, -90)
    for x in (-62, -34):
        put("lamp-post", x, -3.5, 16, lights=lit)
    for i in range(18):                                      # court paving at z = 16
        for j in range(5):
            x, y = -108 + i * 8, 4 + j * 8
            if not (x > -34 and y < 8):
                put("tile-paving", x, y, 15.55, 90 * rng.randint(0, 3))
    # --- the castle front on levels 2 and 3, set-back terraces above
    put("cliff-hall-gate", gx, 48, 16, lights=lit)           # doors closed, as delivered
    row(["cliff-rune", "cliff-window"], gx - 48, 48, 16, lit)
    row(["cliff-window", "rock-door-frame"], gx + 16, 48, 16, lit)
    row(["cliff-wall-b"], gx - 48, 48, 32, lit)
    row(["cliff-wall-c"], gx + 16, 48, 32, lit)
    for lv in (16, 32):                                      # closes the passage behind the rock door
        put("rockwall-b", gx + 40, 72, lv)
    for s in (-1, 1):                                        # guardians and fires in front of the gate
        put("statue-guardian", gx + s * 29, 30, 16)
        put("brazier", gx + s * 13, 27, 16, lights=lit)
    for s in (-1, 1):
        for lv in (16, 32):
            put("cliff-corner-out", gx + s * 56, 48, lv, 0 if s > 0 else -90, lights=lit)
            put("cliff-wall-a" if lv == 16 else "cliff-wall-b", gx + s * 56, 72, lv, 90 * s, lights=lit)
        corner_caps(gx + s * 56, 48, 48, 90 * s)
    caps(gx - 48, gx + 48, 48, 48)
    put("cliff-hall-gate", gx, 72, 48, lights=lit, doors=70)           # upper hall, doors open
    hall(gx, 72, 48)
    for s in (-1, 1):
        for lv in (48, 64):
            put("cliff-corner-out", gx + s * 24, 72, lv, 0 if s > 0 else -90, lights=lit)
        corner_caps(gx + s * 24, 72, 80, 90 * s)
        put("cliff-corner-out", gx + s * 56, 80, 48, 0 if s > 0 else -90, lights=lit)
        caps(gx + s * 40 - 24, gx + s * 40 + 24, 80, 64)
    row(["cliff-wall-c", "cliff-window"], gx - 48, 80, 48, lit)
    row(["cliff-rune", "cliff-wall-c"], gx + 16, 80, 48, lit)
    caps(gx - 16, gx + 16, 72, 80)
    put("face-relief", gx, 92, 80, lights=lit)                 # the crown of the castle, two levels high
    for lv in (80, 96):
        row(["cliff-end-l"], gx - 32, 92, lv, lit)
        row(["cliff-end-r"], gx + 16, 92, lv, lit)
    caps(gx - 32, gx + 32, 92, 112)
    # living rock: the terraces are carved out of it
    massif([(-138, 34, 0, 62, 24, 26), (-128, 74, 10, 98, 27, 26), (-156, 0, 0, 34, 20, 20), (-166, 60, 0, 78, 30, 30), (-100, 112, 40, 128, 27, 24), (-60, 132, 60, 150, 30, 24), (-16, 118, 50, 134, 26, 22),
            (28, 112, 14, 108, 22, 20), (38, 78, 0, 58, 14, 15), (60, 124, 0, 84, 26, 24), (-112, 146, 40, 160, 34, 26), (10, 150, 40, 170, 38, 28)], 5)
    # --- way up: a flight along the wall, a landing, then the court
    put("stairs-landing", gx, -14, 0, 180, lights=lit)
    put("stairs-carved", gx - 24, -14, 0, -90, lights=lit)
    # --- viaduct over the gorge: ends meet the terrace top on the left and the cliff under the far gate on the right
    vy = 20
    put("viaduct-end", 31, vy, 0, 180, lights=lit)
    for x, aid in ((40, "viaduct-pier"), (64, "viaduct-span"), (88, "viaduct-pier"), (112, "viaduct-span"), (136, "viaduct-pier")):
        put(aid, x, vy, 0, lights=lit)
    put("viaduct-end", 145, vy, 0, 0, lights=lit)
    put("cliff-hall-gate", 152, vy, 16, -90, lights=lit)
    put("cliff-wall-a", 152, vy, 0, -90, lights=lit)
    for lv, front, side in ((0, "rockwall-a", "rockwall-a"), (16, "cliff-wall-a", "cliff-wall-a"), (32, "cliff-wall-b", "cliff-wall-b")):
        put("cliff-corner-out", 152, vy - 24, lv, -90, lights=lit)
        row([front, "cliff-window" if lv else "rockwall-b", "cliff-rune" if lv == 16 else "cliff-wall-c", "cliff-wall-a"], 160, vy - 24, lv, lit)
        put(side, 152, vy + 32, lv, -90, lights=lit)
        put("cliff-window" if lv else "cliff-wall-c", 152, vy + 56, lv, -90, lights=lit)
    for y in (vy - 8, vy + 8, vy + 24, vy + 40, vy + 56):
        put("cliff-cap-snow", 152, y, 48, -90)
    corner_caps(152, vy - 24, 48, -90)
    caps(160, 256, vy - 24, 48)
    # --- head of the gorge: a lower row that runs into the far bank with inner corners
    gy = vy + 72
    for lv, names in ((0, ("cliff-end-l", "rockwall-a", "cliff-wall-b", "rockwall-a")), (16, ("cliff-end-l", "cliff-wall-b", "cliff-window", "cliff-rune", "cliff-wall-b"))):
        row(names, 32, gy, lv, lit)
        put("cliff-corner-in", 152, gy, lv, lights=lit)
    put("cliff-end-l", 152, gy, 32, -90, lights=lit)
    caps(32, 144, gy, 32)
    put("cliff-cap-snow", 152, gy, 48, -90)
    massif([(84, 124, 10, 88, 26, 22), (122, 128, 10, 108, 30, 24), (166, 122, 10, 96, 24, 22), (200, 60, 30, 110, 30, 30), (232, 24, 0, 96, 28, 28), (184, 92, 30, 130, 24, 26), (270, -12, 0, 60, 24, 24)], 9)
    # --- valley: water in the gorge, meadow banks, rocky mine yard, snow in the shade of the walls
    plane((2000, 2000), (0, 700, -1.2), material("flat", (0.30, 0.42, 0.55)))
    plane((150, 900), (92, 200, -0.45), material("water", (0.03, 0.30, 0.46)))
    for i in range(-24, 8):
        for j in range(-15, 0):
            x, y = i * 8 + 4, j * 8 + 4
            shore = 44 + 6 * math.sin(y * 0.09) - max(0, -y - 40) * 0.35
            if x > shore:
                continue
            yard = -22 < x < 34 and -58 < y < 0
            snowy = not yard and (x < -92 or y > -12 or (x + y * 0.6) % 72 < 9)
            tile = "tile-rock" if yard else "tile-snow" if snowy else "tile-paving" if -72 < y < -56 and x < shore - 6 else "env-toy-ground-grass"
            put(tile, x, y, -0.5, 90 * rng.randint(0, 3))
            if x > shore - 9:
                put("rock-snow-small" if rng.random() < 0.4 else "env-toy-rock-chunk-a", x + rng.uniform(1, 5), y + rng.uniform(-3, 3), -0.6, rng.uniform(0, 360), rng.uniform(1.1, 1.9))
    # track out of the mine, one curve, then west; the tunnel behind the gate is a dark stand-in for a tunnel piece of the mountains kit
    dark = material("flat", (0.035, 0.032, 0.045))
    for c, size, rot in (((-8.05, 24, 8), (32, 16), (0, math.radians(90), math.radians(90))), ((8.05, 24, 8), (32, 16), (0, math.radians(90), math.radians(90))), ((0, 40, 8), (16.1, 16), (math.radians(90), 0, 0))):
        bpy.ops.mesh.primitive_plane_add(size=1, location=c)
        o = bpy.context.object
        o.data.transform(Matrix.Diagonal((*size, 1, 1)))
        o.matrix_world = Matrix.Translation(c) @ (Matrix.Rotation(math.radians(90), 4, "X") if c[0] == 0 else Matrix.Rotation(math.radians(90), 4, "Z") @ Matrix.Rotation(math.radians(90), 4, "X"))
        o.data.materials.append(dark)
    plane((16, 32), (0, 24, 0.02), dark)
    lamp(0, 18, 11, 2500)
    for y in (32, 16, 0, -16):
        put("rail-straight", 0, y, 0)
    put("rail-curve", 0, -32, 0, 180)
    for i in range(6):
        put("rail-straight", -16 - i * 16, -32, 0, 90)
    put("ore-cart", 0, -13, kit.RAIL_TOP)
    put("ore-cart", -27, -32, kit.RAIL_TOP, 90)
    put("ore-cart", -36, -32, kit.RAIL_TOP, 90)
    put("crane", 21, -31, 0, -62)
    for n, x, y, z, d, k in (("ore-iron", 18, -13, 0, 20, 0.8), ("ore-gold", 15, -47, 0, -20, 0.9), ("ore-crystal-amber", 30, -14, 0, 30, 0.85), ("ore-crystal-blue", -15, -14, 0, 10, 0.7), ("ore-iron", -14, -47, 0, 120, 0.7),
                             ("ore-crystal-blue", 34, -44, 0, 130, 0.8), ("ore-crystal-amber", 137, -10, -0.5, 60, 1.2), ("ore-crystal-blue", 134, 2, -0.5, 40, 1.2)):
        put(n, x, y, z, d, k, lights=0.35)
    for n, x, y, z, d, k in (("rock-snow-large", -112, -16, 0, 20, 1.1), ("rock-snow-large", 128, 78, -0.6, 200, 1.0), ("rock-snow-large", 52, 78, -0.6, 90, 0.9), ("rock-snow-large", 141, -24, -0.6, 10, 1.1), ("rock-snow-large", 40, 2, -0.6, 70, 0.7),
                             ("rock-snow-small", -88, -46, 0, 80, 1.3), ("rock-snow-small", -34, -14, 0, 140, 1.0), ("rock-snow-small", 100, 82, -0.6, 10, 1.6), ("rock-snow-small", -100, 12, 16, 30, 1.0), ("rock-snow-small", 12, 32, 16, 200, 1.0),
                             ("snow-mound", -30, -9.5, 0, 0, 0.8), ("snow-mound", -96, -10, 0, 160, 1.1), ("snow-mound", -98, -28, 0, 20, 1.2), ("snow-mound", -66, -42, 0, 80, 0.8), ("snow-mound", -98, 34, 16, 200, 1.1), ("snow-mound", 0, 38, 16, 200, 1.1)):
        put(n, x, y, z, d, k)
    trees = ((-84, -44, 0.95), (-104, -38, 1.15), (-70, -50, 0.8), (-40, -48, 0.7), (-52, -52, 0.95), (-110, -56, 1.2), (-92, -76, 1.0), (-28, -58, 0.6), (-12, -74, 0.8), (-22, -88, 0.7), (-60, -84, 0.9), (-74, -72, 0.7))
    for i, (x, y, s) in enumerate(trees):
        put("env-toy-spruce-b" if i % 3 == 1 else "env-toy-spruce-a", x, y, 0, rng.uniform(0, 360), s)
    for x, y, s in ((-42, -60, 1.1), (-64, -56, 1.2), (4, -62, 1.0), (-86, -60, 1.2), (-34, -66, 1.1), (-30, -78, 1.2)):
        put("env-toy-bush-a", x, y, 0, rng.uniform(0, 360), s)
    # trees on the terraces and on the far cliffs
    for x, y, z, s in ((-100, 30, 16, 0.75), (-104, 14, 16, 0.6), (8, 36, 16, 0.7), (16, 28, 16, 0.5), (-94, 60, 49.3, 0.7), (-82, 62, 49.3, 0.5), (-2, 62, 49.3, 0.65), (-14, 64, 49.3, 0.45),
                       (-98, 86, 65.3, 0.8), (-86, 88, 65.3, 0.6), (2, 88, 65.3, 0.8), (-10, 90, 65.3, 0.55), (168, -2, 49, 0.9), (184, 0, 49, 1.1), (200, -4, 49, 0.8), (212, 0, 49, 1.2), (158, 48, 49, 0.9), (76, 94, 33.2, 0.7), (92, 96, 33.2, 0.9), (128, 94, 33.2, 0.8)):
        put("env-toy-spruce-a", x, y, z, rng.uniform(0, 360), s)
    figure(10, -24, 0, 20)
    figure(gx - 3, 26, 16)
    figure(80, 16, 16, 70)
    used = {o.data.name.split(".")[0].split("_")[0] for o in sc.objects if o.type == "MESH" and o.data}
    missing = [a for a in kit.ASSETS if a not in used]
    assert not missing, f"modules missing in the sample scene: {missing}"
    # --- backdrop stand-ins
    for x, y, r, h, sd in ((-60, 420, 230, 280, 3), (-300, 420, 230, 260, 5), (170, 560, 230, 300, 8), (330, 480, 210, 250, 13), (500, 620, 260, 330, 21), (40, 760, 320, 400, 34)):
        peak(x, y, r, h, sd)
    for x, y, z, s in ((150, 380, 170, 1.0), (60, 420, 215, 0.7), (330, 400, 240, 1.1), (-210, 340, 210, 1.0)):
        cloud(x, y, z, s, rng)
    shots = {"szene.png": ((0, -168, 58), (24, 34, 30), 23), "szene-tor.png": ((-42, -72, 42), (-49, 44, 33), 25), "szene-viadukt.png": ((58, -70, 30), (92, 40, 16), 24),
             "szene-gleis.png": ((26, -82, 17), (-4, -10, 11), 27), "szene-innenecke.png": ((86, 6, 44), (128, 86, 18), 26), "szene-statue.png": ((-92, -36, 30), (-52, 40, 40), 27)}
    take(sc, shots)


def take(sc, shots):
    """Renders {file: (camera, target, lens)}; --shot FILE picks one."""
    for name, (loc, target, lens) in shots.items():
        if option("--shot", name) != name:
            continue
        for o in [q for q in sc.objects if q.type == "CAMERA"]:
            bpy.data.objects.remove(o)
        camera(sc, loc, target, lens)
        render(sc, name, 1920, 1080, SCALE)


def render_hall():
    """Open-air hall of the ancestors, a second fit test: face relief, rock doors and rock walls in one row, pillars of 24 to 56
    studs, guardians, and a gallery with parapets round an inner corner that is closed by a lamp post."""
    sc = reset()
    sky(sc, (0.05, 0.13, 0.36), (0.30, 0.42, 0.66), 0.42)
    sun(sc, 1.5, 34, -48, (1.0, 0.86, 0.68))
    lit = 1.1
    for i in range(-8, 18):
        for j in range(14):
            put("tile-paving" if i >= 0 else "tile-snow", -76 + i * 8, -76 + j * 8, -0.5, 90 * ((i * 3 + j) % 4))
    put("face-relief", 0, 40, 0, lights=lit)
    for s in (-1, 1):
        put("rock-door-frame", s * 24, 40, 0, lights=lit)
        for lv in (0, 16):
            put("rockwall-b", s * 24, 64, lv)
            put("rockwall-a" if lv == 0 else "cliff-wall-b", s * 48, 40, lv, lights=lit)
    caps(-64, 64, 40, 32)
    # gallery on the left, one level high: rock and masonry mixed; its breast wall turns with the inner corner
    put("cliff-corner-in", 72, 40, 0, lights=lit)
    put("cliff-corner-in", 72, 40, 16, lights=lit)
    for i, n in enumerate(("cliff-wall-a", "rockwall-a")):
        put(n, 72, 16 - 32 * i, 0, -90, lights=lit)
    for i in range(4):
        put("parapet-straight", 72, 24 - 16 * i, 16, -90)
    # left: a terrace whose parapets meet in an inner corner
    row(["cliff-wall-c"], -104, 8, 0, lit)
    put("cliff-corner-in", -80, 8, 0, lights=lit)
    put("rockwall-a", -80, -16, 0, -90)
    put("parapet-straight", -96, 8, 16)
    for y in (-8, -24):
        put("parapet-straight", -80, y, 16, -90)
    put("lamp-post", -86, 2, 16, lights=lit)
    for s in (-1, 1):
        for y, n in ((12, 6), (-16, 5), (-44, 2)):
            pillar(s * 38, y, 0, n)
        put("statue-guardian", s * 21, 14, 0)
        put("brazier", s * 12, 22, 0, lights=lit)
        put("brazier", s * 26, -30, 0, lights=lit)
        put("lamp-post", s * 14, -46, 0, lights=lit)
        lamp(s * 6, 16, 22, 2400)
    figure(3, 2, 0, 15)
    figure(-24, 27, 0, 200)
    take(sc, {"szene-halle.png": ((-8, -92, 24), (2, 30, 19), 26), "szene-halle-galerie.png": ((-128, -52, 40), (-84, 6, 12), 30)})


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
        for i, spec in enumerate(REFS[:len(OWN)]):
            crop(spec, Path(tmp) / f"ref{i}.png")
            cells.append((Path(tmp) / f"ref{i}.png", "Vorlage (privat)"))
        cells += [(OUT / f, "Baukasten env-toydwarf-* (Blender)") for f in OWN[:len(REFS)]]
        board(cells, len(cells) // 2, "vergleich.png", 960, 540)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    flags = [f for f in ("--parts", "--overview", "--scene", "--hall", "--compare") if f in argv]
    for flag, fn in (("--parts", render_parts), ("--overview", render_overview), ("--scene", render_scene), ("--hall", render_hall), ("--compare", render_compare)):
        if not flags or flag in flags:
            fn()


if __name__ == "__main__":
    main()
