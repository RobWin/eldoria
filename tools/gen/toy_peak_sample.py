"""Sample scene for the toy peak castle kit: a dwarf castle built into a snowy mountain, plus coloured previews and a walk check.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_peak_sample.py -- ROCKKIT_DIR [--parts] [--scene] [--walk] [--out DIR] [--save FILE.blend]
      [--samples N] [--scale PERCENT] [--only view,view]

ROCKKIT_DIR is a checkout of the RobelioR rock kit (commit 9cd29bea of the toy-nature branch), made with
  git archive 9cd29bea tools/gen assets/specs assets/source/eldoria-robelior-rock-kit.blend | tar -x -C <dir>
Only <dir>/assets/source/eldoria-robelior-rock-kit.blend is read. Nothing in this script writes into the repository except the
default preview folder assets/previews/toypeak-sample/, which is git-ignored.

The sample reuses the rock kit's massif, ledge and stairs meshes (scaled by 1 / 0.28 from metres to studs), recoloured to toy grey
rock and snow for this scene only, and places the new env-toypeak-* modules from assets/source/. The gate is a non-exported stand-in
made of boxes (opening 14 x 18). The sample .blend embeds rock-kit meshes: save it only outside the repository (--save), never commit it.
Never calls tn.emit (it runs read_factory_settings) - the toy_nature import is only for the spruce builder.
"""
from __future__ import annotations

import contextlib
import io
import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
_argv = sys.argv
try:
    sys.argv = [_argv[0], "--", "--list"]
    with contextlib.redirect_stdout(io.StringIO()):
        import toy_nature as tn
finally:
    sys.argv = _argv

REPO = tn.REPO
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if not argv or argv[0].startswith("--"):
    raise SystemExit("usage: ... -- ROCKKIT_DIR [--parts] [--scene] [--walk] [--out DIR] [--save FILE]")
ROCK = Path(argv[0]) / "assets" / "source" / "eldoria-robelior-rock-kit.blend"


def option(name, default=None):
    return argv[argv.index(name) + 1] if name in argv else default


OUT = Path(option("--out", REPO / "assets" / "previews" / "toypeak-sample"))
SAMPLES, SCALE = int(option("--samples", 40)), int(option("--scale", 100))
ONLY = option("--only", "").split(",") if option("--only") else None
S = 1 / 0.28                                                 # metres -> studs
P = "env-toypeak-"
MATS, MODS = {}, {}

# toy grey rock and snow, sRGB; same family as the dwarf landscape palettes
ROCK_DARK, ROCK_LIGHT = np.array(tn.hx("#5C5A6C")), np.array(tn.hx("#B9B7C9"))
SNOW_DARK, SNOW_LIGHT = np.array(tn.hx("#A6B7DB")), np.array(tn.hx("#FDFEFF"))
ROCK_KEYS = {"face": "massif face", "corner": "massif corner", "cap": "massif cap", "buttress": "massif buttress", "ledge": "massif terrace ledge",
             "path": "ledge path", "peak": "rock peak", "peaktop": "peak top", "massif": "rock massif", "stairs": "rock stairs", "portal": "mine portal"}


# ------------------------------------------------------------------ rock kit
def capture(me, matrix):
    """Mesh as plain arrays (survives read_factory_settings): vertices in studs, corner vertex indices, face sizes, corner colours."""
    co = np.empty(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    vi = np.empty(len(me.loops), dtype=np.int32)
    me.loops.foreach_get("vertex_index", vi)
    lt = np.empty(len(me.polygons), dtype=np.int32)
    me.polygons.foreach_get("loop_total", lt)
    col = np.empty(len(me.loops) * 4, dtype=np.float32)
    me.color_attributes["Col"].data.foreach_get("color", col)
    m = np.array(matrix)
    co = co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
    return {"co": co, "vi": vi, "lt": lt, "col": col.reshape(-1, 4)}


def load_rock_kit():
    """Mesh data and collision proxy vertices of the reused modules, in studs, relative to the module pivot."""
    with bpy.data.libraries.load(str(ROCK), link=False) as (src, dst):
        want = [n for n in src.objects if any(n == f"ROOT | Robelior {v}" or n.startswith(f"Robelior {v} |") or n.startswith(f"COL Robelior {v} ") for v in ROCK_KEYS.values())]
        dst.objects = want
    objs = {o.name: o for o in dst.objects if o}
    for key, nm in ROCK_KEYS.items():
        root = objs[f"ROOT | Robelior {nm}"]
        rock, prox = [], []
        for o in objs.values():
            if o.parent is root and o.type == "MESH" and o.name.startswith(f"Robelior {nm} |") and "Neon" not in o.name:
                rock.append(capture(o.data, Matrix.Scale(S, 4) @ (o.matrix_parent_inverse @ o.matrix_basis)))
        for n, o in objs.items():
            if n.startswith(f"COL Robelior {nm} ") and o.type == "MESH":
                m = Matrix.Scale(S, 4) @ Matrix.Translation(-root.location) @ o.matrix_basis
                prox.append((n, [m @ v.co for v in o.data.vertices]))
        MODS[key] = {"rock": rock, "proxies": prox}


def build_mesh(d, name, matrix, col=None):
    m = np.array(matrix)
    co = d["co"] @ m[:3, :3].T + m[:3, 3]
    faces, i = [], 0
    for n in d["lt"]:
        faces.append(d["vi"][i:i + n].tolist())
        i += n
    me = bpy.data.meshes.new(name)
    me.from_pydata(co.tolist(), [], faces)
    me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER").data.foreach_set("color", (d["col"] if col is None else col).ravel())
    me.shade_flat()
    return me, co


def recolour(d, co, snow_bias=0.0, seed=1):
    """Toy grey rock and white snow from the rock kit's vertex colours: the kit's own light/shadow pattern (luminance) drives both,
    snow lies on upward facing faces and gets thicker with height. co = vertices in world studs."""
    col = d["col"].copy()
    lum = col[:, 0] * 0.30 + col[:, 1] * 0.59 + col[:, 2] * 0.11
    starts = np.concatenate([[0], np.cumsum(d["lt"])[:-1]])
    p0, p1, p2 = (co[d["vi"][starts + k]] for k in range(3))
    nrm = np.cross(p1 - p0, p2 - p0)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
    nz = np.repeat(nrm[:, 2], d["lt"])
    pos = co[d["vi"]]
    t = np.clip((lum - 0.10) / 0.55, 0.0, 1.0)
    rock = ROCK_DARK[None, :] + (ROCK_LIGHT - ROCK_DARK)[None, :] * (t[:, None] ** 0.85)
    rock *= np.where(nz < 0.25, 0.9, 1.0)[:, None]
    noise = 0.5 + 0.5 * np.sin(pos[:, 0] * 0.21 + pos[:, 1] * 0.13 + seed) * np.sin(pos[:, 1] * 0.19 - pos[:, 2] * 0.11 + 2 * seed)
    h = (pos[:, 2] - 20.0) / 50.0 + snow_bias + 0.22 * (noise - 0.5)
    w = np.clip((nz - 0.45) / 0.2, 0.0, 1.0) * np.clip(h * 1.6 + 0.2, 0.0, 1.0)
    w = np.where(nz < 0.45, np.clip((nz - 0.1) / 0.3, 0, 1) * np.clip((h - 0.8) * 1.6, 0, 1) * 0.9, w)
    snow_c = SNOW_DARK[None, :] + (SNOW_LIGHT - SNOW_DARK)[None, :] * np.clip(0.35 + t[:, None] * 0.9, 0, 1)
    col[:, :3] = np.clip(rock * (1 - w[:, None]) + snow_c * w[:, None], 0, 1)
    return col


# ------------------------------------------------------------------ materials, scene
def material(kind, colour=None):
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
            bsdf.inputs["Emission Strength"].default_value = 1.6
    else:
        bsdf.inputs["Base Color"].default_value = (*colour, 1)
    MATS[key] = m
    return m


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 4
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    return sc


def sky(sc, top, low, light):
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
    d = bpy.data.lights.new("sun", "SUN")
    d.energy, d.angle, d.color = energy, math.radians(3), colour
    o = bpy.data.objects.new("sun", d)
    sc.collection.objects.link(o)
    a, e = math.radians(azimuth), math.radians(elevation)
    o.rotation_euler = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))).to_track_quat("Z", "Y").to_euler()


def camera(sc, loc, target, lens=35.0):
    cd = bpy.data.cameras.new("cam")
    cd.lens, cd.clip_end, cd.clip_start = lens, 6000, 0.5
    o = bpy.data.objects.new("cam", cd)
    sc.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    sc.camera = o


def render(sc, name, w, h):
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = w, h, SCALE
    OUT.mkdir(parents=True, exist_ok=True)
    sc.render.filepath = str(OUT / name)
    bpy.ops.render.render(write_still=True)
    print("rendered", OUT / name, flush=True)


def link_mesh(me, name, matrix=None, mat="solid", hide=False):
    me.materials.clear()
    me.materials.append(material(mat))
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    if matrix is not None:
        o.matrix_world = matrix
    o.hide_render = hide
    return o


PLACED = []       # (key, matrix, proxy list [(name, [world verts])]) for the walk check
LIGHTS = []


def put_rock(key, x, y, z=0.0, deg=0.0, snow_bias=0.0, seed=0, scale=1.0, grow=1.0):
    """Place a reused rock module. grow widens it a little in x and y so neighbours overlap instead of leaving seams; scale is for backdrop peaks only
    (a scaled module has no collision proxy)."""
    m = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(deg), 4, "Z")
    if scale != 1.0 or grow != 1.0:
        m = m @ Matrix.Diagonal((scale * grow, scale * grow, scale, 1.0))
    for i, d in enumerate(MODS[key]["rock"]):
        me, co = build_mesh(d, f"{key} {x},{y},{z}", m)
        me.color_attributes["Col"].data.foreach_set("color", recolour(d, co, snow_bias, seed + i).ravel())
        link_mesh(me, f"{key} {x},{y},{z}", None, "solid")
    if scale == 1.0:
        mp = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(deg), 4, "Z")
        PLACED.append((key, mp, [(n, [mp @ v for v in vs]) for n, vs in MODS[key]["proxies"]]))


def own_module(aid):
    """Meshes and spec of one env-toypeak-* asset, from assets/source/<id>.blend and assets/specs/<id>.json."""
    if aid not in MODS:
        f = REPO / "assets" / "source" / f"{aid}.blend"
        with bpy.data.libraries.load(str(f), link=False) as (src, dst):
            dst.objects = list(src.objects)
        parts = [(o.name, capture(o.data, Matrix.Identity(4))) for o in dst.objects if o]
        spec = json.loads((REPO / "assets" / "specs" / f"{aid}.json").read_text(encoding="utf-8"))
        MODS[aid] = {"parts": parts, "spec": spec}
    return MODS[aid]


def put_own(name, x, y, z=0.0, deg=0.0, lights=True, collide=True):
    aid = name if name.startswith("env-") else P + name
    mod = own_module(aid)
    m = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(deg), 4, "Z")
    for pn, d in mod["parts"]:
        me, _ = build_mesh(d, pn, m)
        link_mesh(me, pn, None, "neon" if pn.endswith("_Neon") else "solid")
    if lights:
        for q in mod["spec"]["lights"]:
            LIGHTS.append((m @ Vector(q["positionStuds"]), q["rangeStuds"]))
    if collide:
        proxies = [(f"{aid} {pr['name']}", box_verts(pr["sizeStuds"], pr["centerStuds"], m)) for pr in mod["spec"]["collision"]["proxies"]]
        PLACED.append((aid, m, proxies))
    return m


def box_verts(size, centre, m):
    return [m @ Vector((centre[0] + sx * size[0] / 2, centre[1] + sy * size[1] / 2, centre[2] + sz * size[2] / 2)) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]


def stand_in_box(name, x0, x1, y0, y1, z0, z1, colour, collide=True, mat="flat"):
    """Non-exported scene dressing: one axis-aligned box in a flat colour."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector(((x0 + x1) / 2 + v.co.x * (x1 - x0), (y0 + y1) / 2 + v.co.y * (y1 - y0), (z0 + z1) / 2 + v.co.z * (z1 - z0)))
    bm.to_mesh(me)
    bm.free()
    me.materials.append(material("flat", tuple(v ** 2.2 for v in tn.hx(colour))))
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    if collide:
        PLACED.append((name, Matrix.Identity(4), [(name, [Vector((x, y, z)) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)])]))
    return o


def put_spruce(x, y, z, rng, scale=1.0):
    cfg = tn.ASSETS["env-toy-spruce-a"]
    part = cfg["fn"](random.Random(rng.randint(0, 99999)))
    verts, faces, cols = [], [], []
    for pts, cc in part.faces:
        faces.append(list(range(len(verts), len(verts) + len(pts))))
        verts += [tuple(q * scale + Vector((x, y, z))) for q in pts]
        cols += [v for c in cc for v in c]
    me = bpy.data.meshes.new("spruce")
    me.from_pydata(verts, [], faces)
    me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER").data.foreach_set("color", cols)
    link_mesh(me, "spruce")


# ------------------------------------------------------------------ views
def lights_in_scene(strength):
    for pos, rng_ in LIGHTS:
        d = bpy.data.lights.new("l", "POINT")
        d.energy = strength * rng_ ** 2
        d.color = (1.0, 0.5, 0.16)
        d.shadow_soft_size = 0.8
        o = bpy.data.objects.new("l", d)
        bpy.context.scene.collection.objects.link(o)
        o.location = pos


def ground_plane(sc, size, colour, z=0.0):
    me = bpy.data.meshes.new("ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=size / 2)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(material("flat", tuple(v ** 2.2 for v in tn.hx(colour))))
    o = bpy.data.objects.new("ground", me)
    o.location.z = z
    sc.collection.objects.link(o)


def parts_views():
    """Front, three-quarter, side and rear of every new module, and a sheet of the reused rock modules."""
    ids = [P + k for k in ("castle-wall-a", "castle-tower-a", "gate-slot-a", "hall-bay-a")]
    views = {"front": (0.0, -1.0, 0.28), "three-quarter": (0.8, -1.0, 0.5), "side": (1.0, 0.0, 0.28), "rear": (0.0, 1.0, 0.28)}
    for aid in ids:
        if ONLY and aid not in ONLY and aid.replace(P, "") not in ONLY:
            continue
        for view, d in views.items():
            sc = reset()
            sky(sc, (0.35, 0.55, 0.9), (0.85, 0.9, 1.0), 1.0)
            sun(sc, 3.2, 48, -35, (1.0, 0.95, 0.84))
            ground_plane(sc, 600, "#D5DCEA")
            LIGHTS.clear()
            PLACED.clear()
            put_own(aid, 0, 0, 0, collide=False)
            spec = own_module(aid)["spec"]
            lo, hi = spec["boundsStuds"]["min"], spec["boundsStuds"]["max"]
            c = Vector([(a + b) / 2 for a, b in zip(lo, hi)])
            r = max(hi[i] - lo[i] for i in range(3))
            lights_in_scene(0.5)
            dd = Vector(d).normalized()
            camera(sc, c + dd * r * 1.7, c, 40.0)
            render(sc, f"{aid}-{view}.png", 720, 720)


def rock_sheet():
    sc = reset()
    sky(sc, (0.35, 0.55, 0.9), (0.85, 0.9, 1.0), 1.0)
    sun(sc, 3.2, 48, -35, (1.0, 0.95, 0.84))
    ground_plane(sc, 900, "#D5DCEA")
    PLACED.clear()
    x = -330
    for key in ("face", "corner", "cap", "buttress", "ledge", "path", "stairs", "peak", "peaktop", "massif", "portal"):
        put_rock(key, x, 0, 0, snow_bias=0.5)
        x += 66
    camera(sc, (0, -700, 220), (0, 0, 30), 30.0)
    render(sc, "rock-modules-recoloured.png", 1800, 500)


# ------------------------------------------------------------------ the sample scene
SLOT_X = 0.0
PLATFORM_Z = 32.0
ROUTE = [(0, -150, 0.0), (0, -121, 0.0), (0, -88, 16.0), (0, -56, 16.0), (0, -24, 32.0), (0, 0, 32.0), (0, 24, 32.0), (16, 24, 32.0), (32, 24, 32.0)]
ROUTE_NOTE = "ground -> stairs 1 -> landing -> stairs 2 -> platform -> gate (14 x 18 stand-in) -> central hall -> doorway -> right hall bay"


def ramp_ends(key):
    """(lowest y, highest y) of the ramp proxy of a rock module in its own frame."""
    ramp = next(vs for n, vs in MODS[key]["proxies"] if n.endswith(" ramp"))
    return min(v.y for v in ramp), max(v.y for v in ramp)


def stairs_up(x, y_top, z_base):
    """Rock stairs whose ramp ends 0.4 studs inside the level above at y_top; returns the pivot y."""
    yc = y_top + 0.4 - ramp_ends("stairs")[1]
    put_rock("stairs", x, yc, z_base, snow_bias=0.62, seed=3)
    return yc


def gate_stand_in(x, y, z):
    """Non-exported stand-in for the gate of the dwarf landscape kit: 32 wide, 32 high, opening 14 x 18, 8 deep."""
    st, gold = "#8E8BA0", "#DE9C2C"
    stand_in_box("gate left", x - 16, x - 7, y - 4, y + 4, z, z + 18, st)          # boxes do not overlap: no coplanar faces
    stand_in_box("gate right", x + 7, x + 16, y - 4, y + 4, z, z + 18, st)
    stand_in_box("gate lintel", x - 16, x + 16, y - 4, y + 4, z + 18, z + 32, st)
    stand_in_box("gate trim", x - 7.4, x + 7.4, y - 4.4, y - 3.9, z + 17.2, z + 18.0, gold, collide=False)
    for s in (-1, 1):
        stand_in_box("gate door", x + s * 6.7, x + s * 7.0, y - 4.6, y + 1.0, z, z + 17.2, "#7A4A22", collide=False)


def mountain(cut):
    """Stepped massif behind and around the castle from 32 stud rock blocks, then caps, peaks and a massif on top."""
    rows = (24, 56, 88, 120, 152)
    cols = range(-128, 129, 32)

    def top_h(x, y):
        return min(214 - 0.95 * max(abs(x) - 16, 0), 98 + (y - 8) * 0.95)
    count = 0
    noise = random.Random(5)
    for r, y in enumerate(rows):
        present = {}
        for cx in cols:
            h = top_h(cx, y) + noise.uniform(-22, 22)
            zs = (0, 56, 88, 120, 152) if (r == 0 and abs(cx) <= 32) else (0, 32, 64, 96, 128, 160)
            present[cx] = [z for z in zs if z + 20 < h]
        xs = [cx for cx in cols if present[cx] and not ((abs(cx) >= 96 and r == 0) or (abs(cx) >= 128 and r <= 1))]   # recess: the castle sits in a bowl of the cliff
        for cx in xs:
            zl = present[cx]
            for i, z0 in enumerate(zl):
                edge_r, edge_l = cx == max(xs), cx == min(xs)
                last = r == len(rows) - 1
                deg = 0.0
                key = "face"
                if r == 0 and edge_r:
                    key, deg = "corner", 0.0
                elif r == 0 and edge_l:
                    key, deg = "corner", 270.0
                elif edge_r:
                    deg = 90.0
                elif edge_l:
                    deg = 270.0
                elif last:
                    deg = 180.0
                if cut and y < 8:
                    continue
                put_rock(key, cx, y, z0, deg, snow_bias=0.12, seed=count, grow=1.016)
                count += 1
            ztop = zl[-1] + 32.0 if zl else 0
            if zl and (r > 1 or abs(cx) >= 64):
                put_rock("cap", cx, y, ztop - 1.0, (r * 90 + (cx // 32) * 90) % 360, snow_bias=0.12, seed=count, grow=1.016)
    return count


def peaks():
    put_rock("massif", 0, 132, 176, 0, seed=11, grow=1.016)
    put_rock("massif", -70, 150, 120, 90, seed=19, grow=1.016)
    put_rock("peak", -20, 140, 224, 0, seed=12)
    put_rock("peaktop", -20, 140, 255, 20, seed=13)
    put_rock("peak", 70, 120, 172, 40, seed=14)
    put_rock("peaktop", 70, 120, 206, 0, seed=15)
    put_rock("peak", -92, 106, 150, 330, seed=16)
    put_rock("peak", 118, 168, 90, 10, seed=17)
    put_rock("peak", -130, 176, 80, 200, seed=18)
    for x, y, z, r in ((-72, 12, 64, 0), (72, 12, 64, 0), (-110, 8, 0, 0), (110, 8, 0, 0), (-92, 40, 70, 20), (96, 44, 60, 300)):
        put_rock("buttress", x, y, z, r, seed=21)
    for x, y, sc_, d in ((-420, 520, 3.2, 0), (-180, 640, 3.8, 90), (120, 700, 4.2, 200), (380, 560, 3.4, 40), (560, 380, 3.0, 300), (-560, 300, 3.0, 150)):
        put_rock("peak", x, y, -4, d, seed=30, scale=sc_)             # backdrop only
        put_rock("peaktop", x, y, 38.6 * sc_ - 8, d + 20, seed=31, scale=sc_)


def build_scene(cut=False):
    sc = reset()
    PLACED.clear()
    LIGHTS.clear()
    sky(sc, (0.30, 0.50, 0.88), (0.80, 0.88, 0.98), 1.15)
    sun(sc, 3.4, 42, -38, (1.0, 0.94, 0.82))
    ground_plane(sc, 2600, "#CBD6E6")
    PLACED.append(("ground", Matrix.Identity(4), [("ground", box_verts((800.0, 800.0, 1.0), (0, 0, -0.5), Matrix.Identity(4)))]))
    if not cut:
        for x in (-48, -16, 16, 48):                                  # platform: two ledge levels, y -24 .. +8
            put_rock("ledge", x, -8, 0, snow_bias=0.55, seed=x)
            put_rock("ledge", x, -8, 16, snow_bias=0.55, seed=x + 1)
            put_rock("ledge", x, -40, 0, snow_bias=0.55, seed=x + 2)
        for x in (-16, 16):
            put_rock("ledge", x, -72, 0, snow_bias=0.55, seed=x + 3)
        stairs_up(0, -88, 0.0)
        stairs_up(0, -24, 16.0)
        for x, w in ((-56, "castle-tower-a"), (-40, "castle-wall-a"), (0, "gate-slot-a"), (40, "castle-wall-a"), (56, "castle-tower-a")):
            put_own(w, x, 0, PLATFORM_Z)
        gate_stand_in(0, 0, PLATFORM_Z)
    for x in (-32, 0, 32):
        put_own("hall-bay-a", x, 24, PLATFORM_Z)
    for s in (-1, 1):                                                  # outer doorways of the end bays: stand-in plugs
        stand_in_box("doorway plug", s * 47.0, s * 48.2, 19.6, 28.4, 31.5, 44.4, "#8E8BA0")
    count = mountain(cut)
    peaks()
    rng = random.Random(7)
    for _ in range(46):                                                # spruces around the foot, not on terraces or the approach
        x, y = rng.uniform(-260, 260), rng.uniform(-260, -12)
        if (abs(x) < 78 and y > -96) or abs(x) < 20 and y > -170 or (abs(x) < 80 and y > -135 and cut is False and y > -100):
            continue
        if cut and y > -30:
            continue
        put_spruce(x, y, 0, rng, rng.uniform(0.9, 1.5))
    for _ in range(24):                                                # spruces on the lower mountain flanks
        s = rng.choice((-1, 1))
        put_spruce(s * rng.uniform(150, 215), rng.uniform(10, 150), 0, rng, rng.uniform(1.0, 1.6))
    lights_in_scene(1.6)
    return sc, count


VIEWS = {
    "front": ((0, -600, 200), (0, 0, 118), 36.0),
    "gate-close": ((0, -110, 52), (0, 0, 52), 35.0),
    "three-quarter": ((-250, -250, 150), (0, 10, 66), 36.0),
    "side": ((400, -30, 120), (0, 20, 70), 34.0),
    "rear": ((90, 420, 190), (0, 40, 80), 34.0),
    "cutaway": ((0, -150, 56), (0, 24, 46), 36.0),
}


def scene_views():
    for name, (loc, target, lens) in VIEWS.items():
        if ONLY and name not in ONLY:
            continue
        sc, n = build_scene(cut=(name == "cutaway"))
        camera(sc, loc, target, lens)
        render(sc, f"toypeak-sample-{name}.png", 1600, 900)
    return n


def save_scene():
    sc, n = build_scene()
    f = option("--save")
    bpy.ops.wm.save_as_mainfile(filepath=str(f))
    print("saved", f, "rock blocks", n)


# ------------------------------------------------------------------ walk check
def hull_planes(pts):
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in pts]
    bmesh.ops.convex_hull(bm, input=vs)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()
    planes = [(f.normal.copy(), f.verts[0].co.copy()) for f in bm.faces]
    tris = []
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.verts.index_update()
    vco = [v.co.copy() for v in bm.verts]
    idx = [tuple(v.index for v in f.verts) for f in bm.faces]
    bm.free()
    return planes, vco, idx


class World:
    """Collision proxies as convex hulls: a BVH for floor rays and sideways rays, plane sets for point-in-solid tests."""

    def __init__(self, placed):
        verts, polys, self.hulls = [], [], []
        for _key, _m, proxies in placed:
            for _n, pts in proxies:
                planes, vco, idx = hull_planes(pts)
                base = len(verts)
                verts += vco
                polys += [tuple(base + i for i in t) for t in idx]
                lo = Vector((min(v.x for v in vco), min(v.y for v in vco), min(v.z for v in vco)))
                hi = Vector((max(v.x for v in vco), max(v.y for v in vco), max(v.z for v in vco)))
                self.hulls.append((lo, hi, planes))
        self.bvh = BVHTree.FromPolygons(verts, polys)

    def floor(self, x, y, zfrom):
        h = self.bvh.ray_cast(Vector((x, y, zfrom)), Vector((0, 0, -1)), 60.0)
        return None if h[0] is None else h[0].z

    def solid(self, p):
        for lo, hi, planes in self.hulls:
            if all(lo[i] - 1e-6 <= p[i] <= hi[i] + 1e-6 for i in range(3)) and all(n.dot(p - v) < -1e-4 for n, v in planes):
                return True
        return False

    def side_gap(self, p, d, limit=14.0):
        h = self.bvh.ray_cast(p, d, limit)
        return limit if h[0] is None else h[3] if False else (h[0] - p).length


def walk(world, route, name, body=(0.7, 5.2), half_body=1.4, half_side=3.0, step=0.5, z_tol=1.0, quiet=False):
    """Walk a route over the collision proxies only (not the visual meshes).

    Every 0.5 studs along the route: the floor is the highest proxy surface under 3 studs above the previous floor; the sample FAILS when there is no floor, when the floor
    differs from the planned height (linear between the route points) by more than z_tol, when a point of a body column (heights 0.7 .. 5.2 above the floor, lateral offsets
    +-1.4 in steps of 0.7) is inside a proxy, when the floor at a lateral offset of +-3 differs from the centre floor by more than 1.5 (a drop or a wall at the side),
    when the rise between two samples exceeds 0.6 stud per 0.5 stud (slope above about 50 degrees) or when the corridor width at 2 studs above the floor is under 6.
    LIMITS: proxies only (visual meshes may differ); point probes, not a swept capsule; no jumping, no stairs between samples smaller than 0.5 stud; thin proxies below 0.2
    stud can be missed; the corridor width is the distance to the first proxy hit on both sides (up to 14 studs), so open ground reports 14 + 14."""
    pts, dist = [], 0.0
    for (ax, ay, az), (bx, by, bz) in zip(route, route[1:]):
        L = math.dist((ax, ay), (bx, by))
        n = max(1, math.ceil(L / step))
        for i in range(n):
            t = i / n
            pts.append((ax + (bx - ax) * t, ay + (by - ay) * t, az + (bz - az) * t, (bx - ax) / L, (by - ay) / L))
    pts.append((*route[-1][:2], route[-1][2], pts[-1][3], pts[-1][4]))
    res = {"name": name, "samples": len(pts), "no_floor": 0, "height_off": 0, "body_hits": 0, "side_fail": 0, "steep": 0, "narrow": 0, "max_dev": 0.0, "min_width": 99.0, "max_rise": 0.0, "first_fail": None}
    zprev, zlast = route[0][2] + 1.0, None
    for x, y, zp, dx, dy in pts:
        zc = world.floor(x, y, zprev + 3.0)
        if zc is None:
            res["no_floor"] += 1
            res["first_fail"] = res["first_fail"] or ("no floor", round(x, 1), round(y, 1))
            continue
        zprev = zc
        res["max_dev"] = max(res["max_dev"], abs(zc - zp))
        if abs(zc - zp) > z_tol:
            res["height_off"] += 1
            res["first_fail"] = res["first_fail"] or ("height", round(x, 1), round(y, 1), round(zc, 2), round(zp, 2))
        if zlast is not None:
            res["max_rise"] = max(res["max_rise"], (zc - zlast))
            if zc - zlast > 0.6:
                res["steep"] += 1
                res["first_fail"] = res["first_fail"] or ("steep", round(x, 1), round(y, 1))
        zlast = zc
        nx, ny = -dy, dx
        bad = False
        for off in [o * 0.7 for o in range(-2, 3)]:
            for hz in (body[0], 1.8, 3.2, body[1]):
                if world.solid(Vector((x + nx * off, y + ny * off, zc + hz))):
                    bad = True
        if bad:
            res["body_hits"] += 1
            res["first_fail"] = res["first_fail"] or ("body", round(x, 1), round(y, 1), round(zc, 2))
        for off in (-half_side, half_side):
            zf = world.floor(x + nx * off, y + ny * off, zc + 3.0)
            if zf is None or abs(zf - zc) > 1.5:
                res["side_fail"] += 1
                res["first_fail"] = res["first_fail"] or ("side", round(x, 1), round(y, 1), off)
                break
        pl = Vector((x, y, zc + 2.0))
        wl = world.side_gap(pl, Vector((nx, ny, 0)))
        wr = world.side_gap(pl, Vector((-nx, -ny, 0)))
        res["min_width"] = min(res["min_width"], wl + wr)
        if wl + wr < 6.0:
            res["narrow"] += 1
            res["first_fail"] = res["first_fail"] or ("narrow", round(x, 1), round(y, 1), round(wl + wr, 2))
    res["end_height"] = None if zlast is None else round(zlast, 2)
    res["end_ok"] = zlast is not None and abs(zlast - route[-1][2]) <= z_tol
    res["ok"] = res["end_ok"] and not any(res[k] for k in ("no_floor", "height_off", "body_hits", "side_fail", "steep", "narrow"))
    if not quiet:
        print("WALK", json.dumps({k: (round(v, 2) if isinstance(v, float) else v) for k, v in res.items()}), flush=True)
    return res


def walk_only():
    """Walk check on the sample's collision proxies, plus negative controls that must fail."""
    sc, n = build_scene()
    w = World(PLACED)
    ok = walk(w, ROUTE, ROUTE_NOTE)["ok"]
    # negative controls: the same route must fail when a flight is missing or the gate is closed
    no_stairs = [q for q in PLACED if not (q[0] == "stairs" and q[1].translation.z == 16.0)]
    c1 = walk(World(no_stairs), ROUTE, "CONTROL stairs 2 removed (must fail)")
    closed = PLACED + [("closed gate", Matrix.Identity(4), [("closed gate", box_verts((14.0, 8.0, 18.0), (0, 0, 41.0), Matrix.Identity(4)))])]
    c2 = walk(World(closed), ROUTE, "CONTROL gate opening closed (must fail)")
    plug = PLACED + [("plug", Matrix.Identity(4), [("plug", box_verts((1.4, 8.0, 12.0), (16.0, 24.0, 38.0), Matrix.Identity(4)))])]
    c3 = walk(World(plug), ROUTE, "CONTROL hall doorway plugged (must fail)")
    controls = (not c1["ok"]) and (not c2["ok"]) and (not c3["ok"])
    print("WALK SUMMARY route ok:", ok, "controls reject:", controls)
    out = option("--walk-json")
    if out:
        Path(out).write_text(json.dumps({"route": ROUTE_NOTE, "ok": ok, "controlsReject": controls}, indent=1), encoding="utf-8")
    if not (ok and controls):
        raise SystemExit(3)


def main():
    load_rock_kit()
    if "--parts" in argv:
        parts_views()
    if "--rocksheet" in argv:
        rock_sheet()
    if "--scene" in argv:
        scene_views()
    if "--save" in argv:
        save_scene()
    if "--walk" in argv:
        walk_only()


if __name__ == "__main__":
    main()
