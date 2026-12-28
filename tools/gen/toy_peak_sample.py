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
    if kind == "glow":
        bsdf.inputs["Base Color"].default_value = (0, 0, 0, 1)
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.62, 0.2, 1)
        bsdf.inputs["Emission Strength"].default_value = 5.0
    elif kind in ("solid", "neon"):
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
        prox = [(n, [mp @ v for v in vs]) for n, vs in MODS[key]["proxies"]]
        PLACED.append((key, mp, prox))
        register_kit(key, x, y, z, prox)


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
    me.materials.append(material(mat, tuple(v ** 2.2 for v in tn.hx(colour))) if mat == "flat" else material(mat))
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
    ids = [P + k for k in ("castle-wall-a", "castle-tower-a", "gate-slot-a", "hall-bay-a", "massif-a", "massif-b", "peak-a", "flank-a", "flank-b", "brow-a")]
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
PLATFORM_Z = 27.8                       # castle row 1 and lower hall floor (walkable)
UPPER_Z = PLATFORM_Z + 25.0             # upper hall floor top (decor only, not in the walk route)
ROW2_Z, ROW2_Y = UPPER_Z + 24.0, 14.0   # second castle tier on the roof of the upper halls
ROUTE = [(0, -150, 0.0), (0, -116, 0.0), (0, -88, 14.0), (0, -52, 14.0), (0, -24, 27.8), (0, 0, 27.8), (0, 24, 27.8), (16, 24, 27.8), (32, 24, 27.8)]
ROUTE_NOTE = "ground -> stairs 1 -> landing -> stairs 2 -> platform -> gate (14 x 18 stand-in) -> central hall -> doorway -> right hall bay"
EMBED = 2.0
SAMPLE_R = 0.6                            # base sample points: the flat base's corners pulled to 60 percent towards its centre, plus the centre
PIECES = []                              # every placed rock piece: own massifs and reused kit ledges/stairs, with base samples for the support check


def ramp_ends(key):
    """(lowest y, highest y) of the ramp proxy of a rock module in its own frame."""
    ramp = next(vs for n, vs in MODS[key]["proxies"] if n.endswith(" ramp"))
    return min(v.y for v in ramp), max(v.y for v in ramp)


def stairs_up(x, y_top, z_base):
    """Rock stairs whose ramp ends 0.4 studs inside the level above at y_top; returns the pivot y."""
    yc = y_top + 0.4 - ramp_ends("stairs")[1]
    put_rock("stairs", x, yc, z_base, snow_bias=0.62, seed=3)
    return yc


def arch_stand_in(x, y, z):
    """Gate stand-in, non-exported: 32 wide, 32 high, opening 14 x 18 with a stepped arch, 8 deep, warm glow inside."""
    st, gold = "#8E8BA0", "#DE9C2C"
    stand_in_box("gate left", x - 16, x - 7, y - 4, y + 4, z, z + 18, st)          # boxes do not overlap: no coplanar faces
    stand_in_box("gate right", x + 7, x + 16, y - 4, y + 4, z, z + 18, st)
    stand_in_box("gate lintel", x - 16, x + 16, y - 4, y + 4, z + 18, z + 32, st)
    for s in (-1, 1):                                                                # arch: three steps that round the top corners, gold on their lower edges
        for a, b, h in ((7.0, 5.4, 14.8), (5.4, 3.8, 16.2), (3.8, 2.2, 17.2)):
            stand_in_box("gate arch", *sorted((x + s * a, x + s * b)), y - 4.0, y + 4.0, z + h, z + 18, st, collide=False)
            stand_in_box("gate arch gold", *sorted((x + s * a, x + s * b)), y - 4.5, y - 3.9, z + h - 0.5, z + h, gold, collide=False)
    stand_in_box("gate arch gold", x - 2.2, x + 2.2, y - 4.5, y - 3.9, z + 17.5, z + 18.0, gold, collide=False)
    for s in (-1, 1):
        stand_in_box("gate door", x + s * 6.7, x + s * 7.0, y - 4.6, y + 1.0, z, z + 14.8, "#7A4A22", collide=False)
        stand_in_box("gate jamb gold", *sorted((x + s * 7.0, x + s * 7.5)), y - 4.5, y - 3.9, z, z + 14.8, gold, collide=False)
    stand_in_box("gate glow", x - 2.2, x + 2.2, y - 3.0, y + 3.0, z + 17.55, z + 17.9, "#FFC247", collide=False, mat="glow")
    LIGHTS.append((Vector((x, y - 1.0, z + 9.0)), 50.0))


def kit_samples(proxies):
    """Base sample points of a reused kit piece from its proxy hulls: lowest vertices pulled 20 percent towards their centre, plus the centre."""
    pts = [v for _n, vs in proxies for v in vs]
    zmin = min(v.z for v in pts)
    low = [v for v in pts if v.z < zmin + 0.05]
    cen = sum(low, Vector()) / len(low)
    return [cen] + [cen + (v - cen) * 0.8 for v in low]


def register_kit(key, x, y, z, proxies):
    PIECES.append({"kind": "kit", "aid": key, "x": x, "y": y, "z0": z, "proxies": proxies, "samples": kit_samples(proxies), "group": "kit"})


def top_at(px, py):
    best = 0.0
    for pc in PIECES:
        if pc["kind"] == "own":
            h = pc["bvh"].ray_cast(Vector((px, py, 900.0)), Vector((0, 0, -1)))
            if h[0] is not None:
                best = max(best, h[0].z)
    return best


def rock_piece(name, x, y, deg=0.0, z=None, group="mountain", snap=0):
    """Place an own mountain module with a flat base. z=None: sink it so that its lowest base sample point lies EMBED + 0.3 studs below the highest surface
    under that point (ground z = 0 or a piece below), i.e. every base sample is embedded at least 2 studs. snap > 0 first searches +-snap studs around (x, y) for
    the spot with the best support (highest z), but not inside the zone in front of / above the halls; z given: placed as is (checked afterwards)."""
    aid = name if name.startswith("env-") else P + name
    mod = own_module(aid)
    d = mod["parts"][0][1]
    base = d["co"][d["co"][:, 2] < 1e-4]
    cen = base.mean(axis=0)
    rot = Matrix.Rotation(math.radians(deg), 3, "Z")
    loc = [Vector(cen)] + [Vector(cen + (b - cen) * SAMPLE_R) for b in base]
    rl = [rot @ q for q in loc]

    def zat(cx, cy):
        """Highest z whose base samples all lie inside the ground or inside a piece below at EMBED studs above the base (searched downwards from the lowest top)."""
        zz = min(top_at(cx + q.x, cy + q.y) for q in rl) - EMBED - 0.3
        for _ in range(90):
            if all(zz + EMBED <= 1e-6 or any(inside_piece(o, Vector((cx + q.x, cy + q.y, zz + EMBED))) for o in PIECES if o["kind"] == "own") for q in rl):
                return zz
            zz -= 1.0
        return None
    if z is None:
        best = (zat(x, y), x, y)
        if snap:
            best = None
            for dx in range(-snap, snap + 1, 3):
                for dy in range(-snap, snap + 1, 3):
                    cx, cy = x + dx, y + dy
                    zc = zat(cx, cy)
                    if zc is None or (abs(cx) < 70 and cy < 58 and zc < ROW2_Z + 40):
                        continue
                    sc_ = zc - 0.06 * math.hypot(dx, dy)
                    if best is None or sc_ > best[0]:
                        best = (sc_, cx, cy)
            if best is None:
                return None
            z = zat(best[1], best[2])
            x, y = best[1], best[2]
        else:
            z = best[0]
        if z is None:
            return None
    xy = [(x + q.x, y + q.y) for q in rl]
    m = put_own(aid, x, y, z, deg, lights=False, collide=True)
    mm = np.array(m)
    co = d["co"] @ mm[:3, :3].T + mm[:3, 3]
    tris, i = [], 0
    for n in d["lt"]:
        f = d["vi"][i:i + n].tolist()
        tris += [(f[0], f[j], f[j + 1]) for j in range(1, n - 1)]
        i += n
    PIECES.append({"kind": "own", "aid": aid, "x": x, "y": y, "z0": z, "deg": deg, "group": group, "bvh": BVHTree.FromPolygons([tuple(v) for v in co.tolist()], tris),
                   "co": co, "tris": tris, "samples": [Vector((a, b, z)) for a, b in xy], "lo": Vector(co.min(axis=0)), "hi": Vector(co.max(axis=0))})
    return z


def inside_bvh(bvh, p):
    d = Vector((0, 0, 1))
    for ox, oy in ((0.0137, 0.0071), (-0.0113, 0.0089), (0.0041, -0.0127)):
        q, n = Vector((p.x + ox, p.y + oy, p.z)), 0
        while n < 60:
            h = bvh.ray_cast(q, d)
            if h[0] is None:
                break
            n += 1
            q = h[0] + d * 1e-4
        if n % 2 == 1:
            return True
    return False


def hulls_of(pc):
    if "hulls" not in pc:
        pc["hulls"] = [hull_planes(vs)[0] for _n, vs in pc["proxies"]] if pc["kind"] == "kit" else []
    return pc["hulls"]


def inside_piece(pc, p):
    if pc["kind"] == "own":
        return all(pc["lo"][i] <= p[i] <= pc["hi"][i] for i in range(3)) and inside_bvh(pc["bvh"], p)
    return any(all(n.dot(p - v) < -1e-4 for n, v in planes) for planes in hulls_of(pc))


def support_failures(lift=None):
    """Every base sample point of every rock piece must lie inside the ground (z <= 0) or inside another piece at 2 studs above the base. lift = (piece index, dz)."""
    bad, n = [], 0
    for i, pc in enumerate(PIECES):
        dz = lift[1] if lift and lift[0] == i else 0.0
        for s in pc["samples"]:
            n += 1
            probe = Vector((s.x, s.y, pc["z0"] + dz + EMBED))
            if probe.z <= 1e-6 or any(inside_piece(o, probe) for j, o in enumerate(PIECES) if j != i):
                continue
            bad.append((pc["aid"].replace(P, ""), round(pc["x"]), round(pc["y"]), round(pc["z0"], 1), round(s.x, 1), round(s.y, 1), round(top_at(s.x, s.y), 1)))
            break
    return bad, n


def keep_boxes():
    hall_lo = PLATFORM_Z - 0.6
    boxes = {"hall levels": ((-48, 8, hall_lo), (48, 40, ROW2_Z - 2.4)), "castle tier 2": ((-48, 6.2, ROW2_Z), (48, 22, ROW2_Z + 49.0)),
             "gate passage": ((-16, -8, PLATFORM_Z), (16, 8, PLATFORM_Z + 32)), "facade front": ((-64, -32, PLATFORM_Z + 0.4), (64, 8, PLATFORM_Z + 60))}
    for (ax, ay, az), (bx, by, bz) in zip(ROUTE, ROUTE[1:]):
        L = max(math.dist((ax, ay), (bx, by)), 1e-6)
        for i in range(int(L // 4) + 1):
            t = min(1.0, i * 4 / L)
            cx, cy, cz = ax + (bx - ax) * t, ay + (by - ay) * t, az + (bz - az) * t
            boxes[f"route {len(boxes)}"] = ((cx - 4, cy - 4, cz + 1.6), (cx + 4, cy + 4, cz + 8.0))
    return boxes


def keepout_hits(extra=None):
    """Visual rock meshes (vertices, edge midpoints, face centres; and a 3 stud grid inside the box for closed own meshes) against the keep-out boxes."""
    hits, tested, probes = [], 0, 0
    pcs = PIECES + (extra or [])
    for bn, (lo, hi) in keep_boxes().items():
        for pc in pcs:
            if pc["kind"] != "own":
                continue
            if any(pc["hi"][i] < lo[i] or pc["lo"][i] > hi[i] for i in range(3)):
                continue
            tested += 1
            co = pc["co"]
            pts = [Vector(v) for v in co.tolist()] + [Vector((co[a] + co[b]) / 2) for a, b, c in pc["tris"] for a, b in ((a, b), (b, c), (c, a))]
            pts += [Vector((co[a] + co[b] + co[c]) / 3) for a, b, c in pc["tris"]]
            if any(all(lo[i] + 0.3 < v[i] < hi[i] - 0.3 for i in range(3)) for v in pts):
                hits.append((bn, pc["aid"].replace(P, ""), round(pc["x"]), round(pc["y"])))
                continue
            grid = [Vector((gx, gy, gz)) for gx in np.arange(lo[0] + 0.3, hi[0], 3.0) for gy in np.arange(lo[1] + 0.3, hi[1], 3.0) for gz in np.arange(lo[2] + 0.3, hi[2], 3.0)]
            probes += len(grid)
            if any(inside_piece(pc, g) for g in grid):
                hits.append((bn, pc["aid"].replace(P, ""), round(pc["x"]), round(pc["y"])))
    return hits, tested, probes


# own mountain layout: (module, x, y, deg); z follows from the support. Irregular on purpose: main summit right of the castle axis, a lower right ridge,
# a broad left shoulder, no mirrored pairs and no rows at equal height.
def allowed(x, y):
    """Where rock may stand: behind the halls, or beside the castle clear of the towers (the keep-out assertion checks the meshes)."""
    return y >= 66 or (abs(x) >= 76 and y >= 32) or abs(x) >= 94


def height_at(x, y):
    """Target mountain height: main summit right of the axis, a second one far left, a lower right ridge, shoulders beside the castle."""
    bumps = ((40, 104, 236, 150), (-72, 96, 190, 120), (104, 52, 150, 100), (-104, 28, 138, 100), (-10, 132, 168, 110), (0, 78, 142, 90), (98, -2, 98, 60), (-96, 2, 120, 70))
    return max(h * max(0.0, 1 - math.hypot(x - cx, y - cy) / r) ** 0.75 for cx, cy, h, r in bumps)


def grow(pts, rng, group="mountain", passes=9, slack=22, peaks=True):
    """Greedy build-up: every pass puts one more piece on each spot (x, y, target height) that is still below its target; z comes from the support."""
    for k in range(passes):
        n = 0
        for x, y, h in pts:
            top = top_at(x, y)
            if top >= h - slack:
                continue
            if k == 0:
                name = rng.choice(("massif-a", "massif-a", "flank-b", "flank-a"))
            elif peaks and h - top < 62 and h > 150:
                name = "peak-a"
            else:
                name = rng.choice(("massif-b", "massif-b", "massif-a", "flank-b", "flank-a"))
            if rock_piece(name, x + rng.uniform(-9, 9), y + rng.uniform(-9, 9), rng.uniform(0, 360), group=group) is not None:
                n += 1
        if not n:
            break


def mountain(cut):
    rng = random.Random(41)
    pts = []
    for gx in (-110, -66, -22, 22, 66, 110):
        for gy in (-8, 32, 72, 112):
            x, y = gx + rng.uniform(-8, 8), gy + rng.uniform(-8, 8)
            if allowed(x, y) and height_at(x, y) > 40 and not (cut and y < 8):
                pts.append((x, y, height_at(x, y) + rng.uniform(-14, 14)))
    for x, y, h in ((-92, 0, 130), (94, 0, 100), (-86, 38, 146), (88, 36, 122)):     # shoulders right beside the castle towers
        if not (cut and y < 8):
            pts.append((x + rng.uniform(-3, 3), y + rng.uniform(-3, 3), h))
    grow(pts, rng, passes=12)
    rock_piece("brow-a", 0, 54, 0, snap=14)
    for cx, cy, h in ((-420, 540, 150), (380, 570, 130), (560, 380, 100)):             # distant mountains from the same pieces
        grow([(cx + dx, cy + dy, h * f) for dx, dy, f in ((0, 0, 1.0), (36, 10, 0.75), (-30, 22, 0.6))], rng, group="backdrop", slack=20, passes=6)


def build_scene(cut=False):
    sc = reset()
    PLACED.clear()
    LIGHTS.clear()
    PIECES.clear()
    sky(sc, (0.07, 0.20, 0.55), (0.46, 0.62, 0.88), 0.75)
    sun(sc, 5.4, 34, -52, (1.0, 0.92, 0.78))
    ground_plane(sc, 2600, "#BCC8DC")
    PLACED.append(("ground", Matrix.Identity(4), [("ground", box_verts((800.0, 800.0, 1.0), (0, 0, -0.5), Matrix.Identity(4)))]))
    if not cut:
        for x in (-48, -16, 16, 48):                                  # platform: two ledge levels (the upper one sunk 2 studs into the lower), y -24 .. +8
            put_rock("ledge", x, -8, -2.0, snow_bias=0.55, seed=x)
            put_rock("ledge", x, -8, PLATFORM_Z - 16.0, snow_bias=0.55, seed=x + 1)
            put_rock("ledge", x, -40, -2.0, snow_bias=0.55, seed=x + 2)
        for x in (-16, 16):
            put_rock("ledge", x, -72, -2.0, snow_bias=0.55, seed=x + 3)
        stairs_up(0, -88, -2.0)
        stairs_up(0, -24, PLATFORM_Z - 16.0)
        for x, w in ((-56, "castle-tower-a"), (-40, "castle-wall-a"), (0, "gate-slot-a"), (40, "castle-wall-a"), (56, "castle-tower-a")):
            put_own(w, x, 0, PLATFORM_Z)
        arch_stand_in(0, 0, PLATFORM_Z)
        stand_in_box("upper hall front plug", -48, -32, 7.0, 8.0, PLATFORM_Z + 32, UPPER_Z + 24.4, "#8E8BA0", collide=False)
        stand_in_box("upper hall front plug", 32, 48, 7.0, 8.0, PLATFORM_Z + 32, UPPER_Z + 24.4, "#8E8BA0", collide=False)
    for x in (-48, -16, 16, 48):                                       # foundation of the halls: two kit ledges, the top one flush with the hall slab bottom (z 27)
        put_rock("ledge", x, 24, -2.0, snow_bias=0.3, seed=x + 5)
        put_rock("ledge", x, 24, PLATFORM_Z - 17.0, snow_bias=0.3, seed=x + 6)
    for x in (-32, 0, 32):
        put_own("hall-bay-a", x, 24, PLATFORM_Z)
        put_own("hall-bay-a", x, 24, UPPER_Z, collide=False)
    for s in (-1, 1):                                                  # outer doorways of the end bays: stand-in plugs, both levels
        for z0 in (PLATFORM_Z, UPPER_Z):
            stand_in_box("doorway plug", s * 47.0, s * 48.2, 19.6, 28.4, z0 - 0.5, z0 + 12.4, "#8E8BA0")
    if not cut:                                                        # tier 2: terrace with towers and walls on the roofs of the upper halls
        for x, w in ((-40, "castle-tower-a"), (-24, "castle-wall-a"), (-8, "castle-wall-a"), (8, "castle-tower-a"), (24, "castle-wall-a"), (40, "castle-tower-a")):
            put_own(w, x, ROW2_Y, ROW2_Z, collide=False)
    mountain(cut)
    rng = random.Random(7)
    for _ in range(46):                                                # spruces around the foot, not on terraces or the approach
        x, y = rng.uniform(-300, 300), rng.uniform(-300, -12)
        if abs(x) < 80 and y > -160 or abs(x) < 24 and y > -200:
            continue
        if cut and y > -30:
            continue
        put_spruce(x, y, 0, rng, rng.uniform(0.9, 1.5))
    lights_in_scene(3.6 if cut else 1.6)
    return sc, len(PIECES)


VIEWS = {
    "front": ((14, -470, 150), (0, 24, 112), 30.0),
    "gate-close": ((0, -96, PLATFORM_Z + 16), (0, 0, PLATFORM_Z + 18), 35.0),
    "three-quarter": ((-330, -310, 150), (0, 20, 104), 30.0),
    "side": ((500, -40, 140), (0, 40, 100), 30.0),
    "rear": ((130, 500, 230), (0, 30, 110), 30.0),
    "cutaway": ((0, -190, 64), (0, 24, 52), 36.0),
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
    print("saved", f, "rock pieces", n)


def check_scene():
    """Support, keep-out and ratio assertions on the full scene, each with a negative control."""
    build_scene()
    mt = [p for p in PIECES if p["kind"] == "own" and p["group"] == "mountain"]
    for p in PIECES:
        if p["kind"] == "own":
            print("PIECE", p["group"], p["aid"].replace(P, ""), round(p["x"]), round(p["y"]), "base z", round(p["z0"], 1), "top z", round(p["hi"].z, 1))
    bad, n = support_failures()
    print("SUPPORT pieces", len(PIECES), "own", sum(p["kind"] == "own" for p in PIECES), "kit", sum(p["kind"] == "kit" for p in PIECES), "backdrop", sum(p["group"] == "backdrop" for p in PIECES),
          "sample points", n, "failures", len(bad), bad[:6], flush=True)
    top = max((i for i, p in enumerate(PIECES) if p["kind"] == "own" and p["group"] == "mountain"), key=lambda i: PIECES[i]["z0"])
    bl, _ = support_failures(lift=(top, 6.0))
    print("SUPPORT control: piece", PIECES[top]["aid"].replace(P, ""), "lifted by 6 studs fails:", bool(bl), flush=True)
    hits, tested, probes = keepout_hits()
    print("KEEPOUT boxes", len(keep_boxes()), "piece/box overlaps tested", tested, "grid probes", probes, "intersections", len(hits), hits[:6], flush=True)
    rock_piece("massif-a", 0, 24, 0, z=PLATFORM_Z - 1.0, group="control")   # a massif dropped into the hall must be caught
    ctl = PIECES.pop()
    ch, _, _ = keepout_hits([ctl])
    print("KEEPOUT control: massif inside the halls detected:", bool([h for h in ch if h[2] == 0 and h[3] == 24]), flush=True)
    lo = Vector((min(p["lo"].x for p in mt), min(p["lo"].y for p in mt), 0.0))
    hi = Vector((max(p["hi"].x for p in mt), max(p["hi"].y for p in mt), max(p["hi"].z for p in mt)))
    cw, ch_ = 128.0, ROW2_Z + 48.2
    print("RATIO castle width", cw, "height", round(ch_, 1), "mountain x", round(lo.x), round(hi.x), "width", round(hi.x - lo.x), "top z", round(hi.z),
          "width ratio", round(cw / (hi.x - lo.x), 3), "height ratio", round(ch_ / hi.z, 3), flush=True)
    if bad or not bl or hits or not [h for h in ch if h[2] == 0 and h[3] == 24]:
        raise SystemExit(4)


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
    no_stairs = [q for q in PLACED if not (q[0] == "stairs" and abs(q[1].translation.z - (PLATFORM_Z - 16.0)) < 0.01)]
    c1 = walk(World(no_stairs), ROUTE, "CONTROL stairs 2 removed (must fail)")
    closed = PLACED + [("closed gate", Matrix.Identity(4), [("closed gate", box_verts((14.0, 8.0, 18.0), (0, 0, PLATFORM_Z + 9.0), Matrix.Identity(4)))])]
    c2 = walk(World(closed), ROUTE, "CONTROL gate opening closed (must fail)")
    plug = PLACED + [("plug", Matrix.Identity(4), [("plug", box_verts((1.4, 8.0, 12.0), (16.0, 24.0, PLATFORM_Z + 6.0), Matrix.Identity(4)))])]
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
    if "--check" in argv:
        check_scene()
    if "--walk" in argv:
        walk_only()


if __name__ == "__main__":
    main()
