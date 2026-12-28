"""Renders of the toy orc landscape kit (reads assets/source/env-toyorc-*.blend; writes images only, never into the tracked repo).

  B="blender --background --factory-startup --python-exit-code 1 --python tools/gen/toy_orc_landscape_preview.py --"
  $B --views [--only key,key] [--res 640]          front, side, rear, three-quarter per model -> assets/previews/<id>/ (git-ignored)
  $B --sheet NAME [--only key,key] [--cols 6]      contact sheet of the three-quarter renders with id captions -> <out>/NAME.png
  $B --contact4 NAME --only key,key                contact sheet with all four views per model
  $B --scene [--shots overview,fortress,camp,lava,war,gate,landmarks,ritual] [--mountain-blend FILE]    the composed 600 x 600 sample scene
  $B --compose [--shots fence_run,stone_run,palisade_ring,spire]      join proofs
  $B --compare KEY=SHEET:x0,y0,x1,y1[@az,el] ...   "sheet crop | render" pairs; SHEET is a private image path
  $B --gorge [--shots raised,lowered] [--mountain-blend FILE]         volcano gorge with the drawbridge -> <out>/gorge-scene-*.png
  $B --drawbridge                                  frame with the deck at 0, 40 and 78 degrees, front and rear -> <out>/gorge-drawbridge-states.png
  Common: --out DIR (default <home>/Documents/EldoriaBackup/toyorc), --samples N, --width N

The design sheets are private: crops are only read from the path given on the command line and only written below --out, outside the repository.
--mountain-blend: the .blend of the sibling mountain kit (eldoria-robelior-rock-kit.blend, branch feat/robelior-mountains, in metres). Without it the scene shows
labelled grey placeholders for ENV-610, 672, 673 and 674.
"""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_layout as LAY  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
V = Vector
STUD = 0.28
VIEWS = {"front": (0, 10), "side": (90, 10), "rear": (180, 10), "three-quarter": (-36, 24)}


def reset(samples):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 3
    sc.cycles.use_adaptive_sampling = True
    sc.render.use_persistent_data = True
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    return sc


def sky(sc, top=(0.36, 0.55, 0.85), low=(0.80, 0.84, 0.88), amb=0.85, sun=3.6, rot=(48, 0, -34), warm=(1.0, 0.93, 0.82), flat=None):
    w = bpy.data.worlds.new("sky")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    out, mixn, lp = nt.nodes.new("ShaderNodeOutputWorld"), nt.nodes.new("ShaderNodeMixShader"), nt.nodes.new("ShaderNodeLightPath")
    a, b = nt.nodes.new("ShaderNodeBackground"), nt.nodes.new("ShaderNodeBackground")
    a.inputs[0].default_value, a.inputs[1].default_value = (0.80, 0.86, 1.0, 1), amb
    if flat:
        b.inputs[0].default_value = (*flat, 1)
    else:
        tc, sep, rmp = nt.nodes.new("ShaderNodeTexCoord"), nt.nodes.new("ShaderNodeSeparateXYZ"), nt.nodes.new("ShaderNodeValToRGB")
        rmp.color_ramp.elements[0].color, rmp.color_ramp.elements[1].color = (*low, 1), (*top, 1)
        rmp.color_ramp.elements[1].position = 0.45
        nt.links.new(tc.outputs["Generated"], sep.inputs[0])
        nt.links.new(sep.outputs["Z"], rmp.inputs[0])
        nt.links.new(rmp.outputs[0], b.inputs[0])
    nt.links.new(lp.outputs["Is Camera Ray"], mixn.inputs[0])
    nt.links.new(a.outputs[0], mixn.inputs[1])
    nt.links.new(b.outputs[0], mixn.inputs[2])
    nt.links.new(mixn.outputs[0], out.inputs[0])
    d = bpy.data.lights.new("sun", "SUN")
    d.energy, d.color, d.angle = sun, warm, math.radians(3)
    o = bpy.data.objects.new("sun", d)
    o.rotation_euler = [math.radians(v) for v in rot]
    sc.collection.objects.link(o)


def flat_mat(name, col, rough=0.95):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*[c ** 2.2 for c in col], 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Specular IOR Level"].default_value = 0.1
    return m


def patch(m, vcol="Col", srgb=True, glow=1.0):
    """Wire the vertex colour into the white kit material (Col holds sRGB values)."""
    if m is None or m.get("patched"):
        return
    m["patched"] = True
    m.use_nodes = True
    nt = m.node_tree
    b = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if b is None:
        return
    at = nt.nodes.new("ShaderNodeAttribute")
    at.attribute_name = vcol
    src = at.outputs["Color"]
    if srgb:
        gm = nt.nodes.new("ShaderNodeGamma")
        gm.inputs["Gamma"].default_value = 2.2
        nt.links.new(src, gm.inputs["Color"])
        src = gm.outputs["Color"]
    if m.name.split(".")[0].endswith("_Neon"):
        nt.links.new(src, b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = glow
        for ln in list(b.inputs["Base Color"].links):
            nt.links.remove(ln)
        b.inputs["Base Color"].default_value = (0, 0, 0, 1)
    else:
        nt.links.new(src, b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = 0.8
        b.inputs["Specular IOR Level"].default_value = 0.18
        b.inputs["Emission Strength"].default_value = 0.0


def load(keys):
    """key -> list of (mesh, local matrix) of the visual meshes."""
    out = {}
    for k in keys:
        f = REPO / "assets/source" / f"{LAY.PREFIX}{k}.blend"
        if not f.exists():
            print("MISSING", f.name)
            continue
        with bpy.data.libraries.load(str(f), link=False) as (src, dst):
            dst.collections = [c for c in src.collections if c.startswith("ENV | ")]
        rows = []
        for c in dst.collections:
            for o in c.all_objects:
                if o.type == "MESH" and not o.hide_render:
                    rows.append((o.data, Matrix.Translation(o.location)))
                    for s in o.material_slots:
                        patch(s.material)
        out[k] = rows
    return out


def load_mountain(path, more=()):
    """ENV-6xx -> rows of the mountain kit blend (metres -> studs), matched by the catalog id on its ROOT empties."""
    out = {}
    if not path:
        return out
    with bpy.data.libraries.load(str(path), link=False) as (src, dst):
        dst.objects = list(src.objects)
    want = set(LAY.EXTERNAL) | set(more)
    for o in dst.objects:
        if o is None or o.type != "MESH" or o.hide_render:
            continue
        r = o
        while r.parent is not None:
            r = r.parent
        cid = r.get("catalog_id")
        if cid not in want or "COL " in o.name or o.name.startswith("COL"):
            continue
        for s in o.material_slots:
            m = s.material
            if m:
                patch(m, o.data.color_attributes[0].name if len(o.data.color_attributes) else "Col", srgb=False)
        loc = Matrix.Scale(1 / STUD, 4) @ Matrix.Translation(-r.location) @ o.matrix_basis if o.parent is None else Matrix.Scale(1 / STUD, 4) @ o.matrix_basis
        out.setdefault(cid, []).append((o.data, loc))
    print("MOUNTAIN", {k: len(v) for k, v in out.items()})
    return out


def put(sc, rows, m):
    obs = []
    for me, loc in rows:
        o = bpy.data.objects.new(me.name, me)
        o.matrix_world = m @ loc
        sc.collection.objects.link(o)
        obs.append(o)
    return obs


def ground(sc, half, col, z=-0.02, center=(0, 0)):
    me = bpy.data.meshes.new("gnd")
    x, y = center
    me.from_pydata([(x - half, y - half, z), (x + half, y - half, z), (x + half, y + half, z), (x - half, y + half, z)], [], [(0, 1, 2, 3)])
    me.materials.append(flat_mat("gnd", col))
    o = bpy.data.objects.new("gnd", me)
    sc.collection.objects.link(o)
    return o


def corners(obs):
    bpy.context.view_layer.update()
    return [o.matrix_world @ V(c) for o in obs for c in o.bound_box]


def camera(sc, pts, az, el, res, lens=60, fill=0.90):
    cd = bpy.data.cameras.new("cam")
    cd.lens, cd.clip_end = lens, 8000
    cam = bpy.data.objects.new("cam", cd)
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = res
    lo, hi = V([min(p[i] for p in pts) for i in range(3)]), V([max(p[i] for p in pts) for i in range(3)])
    ctr = (lo + hi) / 2
    a, e = math.radians(az), math.radians(el)
    d = V((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    dist = (hi - lo).length * 2 + 1
    cx = cy = 0.5
    for _ in range(9):
        cam.location = ctr + d * dist
        cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
        bpy.context.view_layer.update()
        pr = [world_to_camera_view(sc, cam, p) for p in pts]
        xs, ys = [p.x for p in pr], [p.y for p in pr]
        dist *= max(max(xs) - min(xs), max(ys) - min(ys)) / fill
        cx, cy = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
    cd.shift_x = (cx - 0.5) * res[0] / max(res)
    cd.shift_y = (cy - 0.5) * res[1] / max(res)
    return cam


def look(sc, eye, to, res, lens=32):
    cd = bpy.data.cameras.new("cam")
    cd.lens, cd.clip_end = lens, 8000
    cam = bpy.data.objects.new("cam", cd)
    sc.collection.objects.link(cam)
    cam.location = eye
    cam.rotation_euler = (V(to) - V(eye)).to_track_quat("-Z", "Y").to_euler()
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = res


def shoot(sc, path):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    print("RENDERED", path.name)


# ------------------------------------------------------------------ images
def read(path, h=None, w=None):
    im = bpy.data.images.load(str(path), check_existing=False)
    if h or w:
        a, b = im.size
        im.scale(w or round(a * h / b), h or round(b * w / a))
    a, b = im.size
    out = np.array(im.pixels[:], dtype=np.float32).reshape(b, a, 4)[::-1][..., :3].copy()
    bpy.data.images.remove(im)
    return out


def save(arr, path):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    h, w = arr.shape[:2]
    im = bpy.data.images.new("out", w, h, alpha=False)
    im.pixels = np.concatenate([arr[::-1], np.ones((h, w, 1), dtype=np.float32)], axis=2).astype(np.float32).ravel().tolist()
    im.filepath_raw = str(path)
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)
    print("SAVED", path)


FONT = {}


def text_img(lines, w, h):
    """Captions rendered once per sheet with a small orthographic text scene (no external image library)."""
    key = (tuple(lines), w, h)
    if key in FONT:
        return FONT[key]
    sc = bpy.data.scenes.new("txt")
    win = sc
    win.render.engine = "BLENDER_WORKBENCH"
    win.display.shading.light = "FLAT"
    win.display.shading.color_type = "SINGLE"
    win.display.shading.single_color = (1, 1, 1)
    win.view_settings.view_transform = "Standard"
    wd = bpy.data.worlds.new("w")
    wd.color = (0.02, 0.02, 0.03)
    win.world = wd
    n = len(lines)
    for i, t in enumerate(lines):
        cu = bpy.data.curves.new("t", "FONT")
        cu.body, cu.size, cu.align_x, cu.align_y = t, 0.62 * h, "CENTER", "CENTER"
        o = bpy.data.objects.new("t", cu)
        o.location = (w * (i + 0.5), 0, 0)
        win.collection.objects.link(o)
    cd = bpy.data.cameras.new("c")
    cd.type, cd.ortho_scale = "ORTHO", max(w * n, h)
    c = bpy.data.objects.new("c", cd)
    c.location = (w * n / 2, 0, 100)
    win.collection.objects.link(c)
    win.camera = c
    win.render.resolution_x, win.render.resolution_y = w * n, h
    f = Path(bpy.app.tempdir) / f"txt{len(FONT)}.png"
    win.render.filepath = str(f)
    bpy.ops.render.render(write_still=True, scene=win.name)
    a = read(f)
    bpy.data.scenes.remove(win)
    FONT[key] = a
    return a


def grid(cells, cols, path, size, cap=26):
    """cells: (image path or array, caption)."""
    rows = []
    for r in range(0, len(cells), cols):
        row = cells[r:r + cols]
        ims = []
        for f, _c in row:
            a = read(f, h=size) if not isinstance(f, np.ndarray) else f
            w = a.shape[1]
            if w != size:
                a = a[:, max(0, (w - size) // 2):max(0, (w - size) // 2) + size] if w > size else np.pad(a, ((0, 0), (0, size - w), (0, 0)))
            ims.append(a)
        while len(ims) < cols:
            ims.append(np.full((size, size, 3), 0.03, dtype=np.float32))
        rows.append(np.concatenate(ims, axis=1))
        t = text_img([c for _f, c in row] + [""] * (cols - len(row)), size, cap)
        rows.append(t)
    save(np.concatenate(rows, axis=0), path)


# ------------------------------------------------------------------ jobs
def job_views(keys, res, samples, views):
    for k in keys:
        sc = reset(samples)
        rows = load([k]).get(k)
        if not rows:
            continue
        sky(sc)
        obs = put(sc, rows, Matrix.Identity(4))
        pts = corners(obs)
        ground(sc, 400, (0.40, 0.42, 0.40), z=min(-0.02, min(q.z for q in pts) - 0.02))
        for v in views:
            az, el = VIEWS[v]
            camera(sc, pts, az, el, (res, res))
            shoot(sc, REPO / "assets/previews" / f"{LAY.PREFIX}{k}" / f"{v}.png")


def external_rows(sc, mid, mountain):
    if mid in mountain:
        return mountain[mid]
    nx, ny = LAY.EXTERNAL[mid]["cells"]
    me = bpy.data.meshes.new(mid)
    x, y, z = 8 * nx - 0.3, 8 * ny - 0.3, 3.0
    vs = [(sx * x, sy * y, sz) for sz in (0, z) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    me.from_pydata(vs, [], [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    me.materials.append(flat_mat("placeholder", (0.55, 0.55, 0.60)))
    cu = bpy.data.curves.new("lab", "FONT")
    cu.body, cu.size, cu.align_x, cu.align_y = f"PLACEHOLDER\n{mid}\n{LAY.EXTERNAL[mid]['title']}", 4.0, "CENTER", "CENTER"
    cu.materials.append(flat_mat("label", (0.95, 0.2, 0.2)))
    mountain[mid] = [(me, Matrix.Identity(4)), (cu, Matrix.Translation((0, 0, z + 0.1)))]
    return mountain[mid]


def rope(sc, a, b, r=0.24):
    """Straight two-strand rope between two points (the game draws these ropes, they are not part of a model)."""
    a, b = V(a), V(b)
    d = (b - a).normalized()
    u = d.cross(V((1, 0, 0))).normalized()
    w = d.cross(u)
    n = max(8, round((b - a).length / 0.28))
    for h in (0, 1):
        cu = bpy.data.curves.new("rope", "CURVE")
        cu.dimensions, cu.bevel_depth, cu.bevel_resolution = "3D", r * 0.62, 1
        sp = cu.splines.new("POLY")
        sp.points.add(n)
        for i in range(n + 1):
            t = math.tau * i / 5 + math.pi * h
            sp.points[i].co = (*(a.lerp(b, i / n) + (u * math.cos(t) + w * math.sin(t)) * r * 0.52), 1)
        cu.materials.append(flat_mat(f"rope{h}", ((0.85, 0.68, 0.40), (0.70, 0.54, 0.30))[h]))
        sc.collection.objects.link(bpy.data.objects.new("rope", cu))


def put_deck(sc, m, mod, ang):
    """Deck leaf of a drawbridge at the given angle, with its two ropes."""
    d = LAY.modules()[mod]["draw"]
    lm = m @ Matrix.Translation((0, d["y"], d["z"])) @ Matrix.Rotation(math.radians(ang), 4, "X")
    for a, b in d["ropes"]:
        rope(sc, m @ V(a), lm @ V(b))
    return put(sc, load([d["leaf"]])[d["leaf"]], lm)


def assemble(sc, ps, mountain, ang=0.0):
    lib = load(sorted({p.mod for p in ps if p.mod not in LAY.EXTERNAL}))
    groups = {}
    for p in ps:
        rows = external_rows(sc, p.mod, mountain) if p.mod in LAY.EXTERNAL else lib.get(p.mod)
        if rows:
            m = Matrix.Translation((p.x, p.y, p.z)) @ Matrix.Rotation(math.radians(p.yaw), 4, "Z")
            groups.setdefault(p.group, []).extend(put(sc, rows, m))
            if p.mod not in LAY.EXTERNAL and LAY.modules()[p.mod]["draw"]:
                groups[p.group].extend(put_deck(sc, m, p.mod, ang))
    return groups


SHOTS = {  # eye, target, lens
    "overview": ((60, -560, 380), (-20, -10, 0), 38),
    "fortress": ((-15, -95, 62), (-98, 100, 12), 34),
    "gate": ((-95, -14, 8), (-97, 72, 17), 30),
    "yard": ((-50, 100, 30), (-110, 140, 8), 26),
    "camp": ((150, -250, 62), (66, -130, 6), 36),
    "camp-b": ((-150, -120, 40), (-222, -8, 6), 32),
    "lava": ((236, -20, 62), (142, 84, 8), 34),
    "war": ((-130, -286, 42), (-214, -178, 5), 32),
    "landmarks": ((60, 40, 74), (150, 236, 24), 26),
    "ritual": ((-170, 176, 44), (-236, 256, 4), 26),
}


def job_scene(out, shots, samples, width, mountain_blend):
    sc = reset(samples)
    mountain = load_mountain(mountain_blend)
    groups = assemble(sc, LAY.scene(), mountain)
    sky(sc, top=(0.30, 0.28, 0.36), low=(0.86, 0.60, 0.44), amb=0.75, sun=3.9, rot=(52, 0, -38), warm=(1.0, 0.88, 0.72))
    ground(sc, 300, (0.40, 0.36, 0.335))
    ground(sc, 4000, (0.33, 0.30, 0.285), z=-0.3).name = "far"
    print("SCENE OBJECTS", sum(len(g) for g in groups.values()), "TRIS", sum(len(o.data.polygons) for g in groups.values() for o in g if o.type == "MESH"))
    for s in shots:
        e, t, lens = SHOTS[s]
        look(sc, e, t, (width, round(width * 9 / 16)), lens)
        shoot(sc, out / f"scene-{s}.png")


# picture only: mountain kit pieces and rocks of this kit round the gorge (id, x, y, z, yaw, scale); no layout data
BACK = [("ENV-667", -48, 36, 0, 20, 0.9), ("ENV-616", -46, 64, 0, 90, 1.0), ("ENV-664", -78, 92, 0, 0, 1.2), ("ENV-671", -84, 40, -14, 40, 1.0), ("ENV-616", 46, 48, 0, 90, 0.8), ("ENV-616", 58, 76, 4, 90, 1.0), ("ENV-664", 104, 66, 0, -20, 1.2),
        ("ENV-691", 150, 260, 0, 180, 1.5), ("ENV-688", -260, 230, 0, 30, 1.5), ("ENV-689", 230, 190, 0, -30, 1.3), ("ENV-620", -84, 420, 0, 0, 4.2), ("ENV-621", -84, 420, 122, 0, 4.2),
        ("ENV-616", 58, -50, -8, 8, 1.0), ("ENV-616", -60, -62, -8, -6, 1.0),
        ("rock-small", -18, -42, 0, 30, 1.3), ("rock-small", 21, -41, 0, 160, 1.3), ("ash-boulder", -26, -51, 0, 200, 0.8), ("rock-small", 16, -49, 0, 250, 1.2), ("rock-spikes", 26, 24, 0, 0, 1.0), ("rock-small", -13, 34, 0, 0, 1.3), ("basalt-columns", 28, 40, 0, 40, 0.8), ("basalt-columns", -26, 34, 0, 100, 0.7),
        ("ground-path", 5, 88, 0, -12, 1.0), ("ground-path", 9, 103, 0, -20, 1.0), ("ground-path", 15, 118, 0, -24, 1.0), ("grass-dry-b", -12, 44, 0, 90, 1.0), ("grass-dry-b", 13, 62, 0, 0, 1.0), ("crystal-red-c", -13, 58, 0, 0, 1.3),
        ("grass-dry-a", 10.4, -44, 0, 60, 0.9), ("grass-dry-b", -12.5, -50, 0, 0, 0.9), ("lantern-post", 11, 52, 0, 0, 1.0)]
GORGE_SHOTS = {"raised": (LAY.DRAW["up"], (-5.0, -76, 22.0), (0.5, 0, 6.0), 26), "lowered": (0.0, (-5.0, -76, 22.0), (0.5, 0, 6.0), 26), "side": (LAY.DRAW["up"], (46, -58, 34), (0, -8, 5), 32)}


def job_gorge(out, shots, samples, width, mountain_blend):
    for s in shots:
        ang, eye, to, lens = GORGE_SHOTS[s]
        sc = reset(samples)
        mountain = load_mountain(mountain_blend, [b[0] for b in BACK if b[0].startswith("ENV-")])
        assemble(sc, LAY.gorge(), mountain, ang)
        lib = load(sorted({b[0] for b in BACK if not b[0].startswith("ENV-")}))
        for k, x, y, z, yaw, q in BACK:
            rows = mountain.get(k) or lib.get(k)
            if rows:
                put(sc, rows, Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(yaw), 4, "Z") @ Matrix.Scale(q, 4))
        sky(sc, top=(0.10, 0.30, 0.80), low=(0.50, 0.68, 0.95), amb=0.95, sun=3.6, rot=(48, 0, 38), warm=(1.0, 0.92, 0.80))
        ground(sc, 5000, (0.47, 0.41, 0.37))
        look(sc, eye, to, (width, round(width * 852 / 1846)), lens)
        shoot(sc, out / f"gorge-scene-{s}.png")


def job_drawbridge(out, samples, res=620):
    cells = []
    for az, nm in ((-32, "front"), (148, "rear")):
        for ang in (0.0, 40.0, LAY.DRAW["up"]):
            sc = reset(samples)
            obs = put(sc, load(["drawbridge"])["drawbridge"], Matrix.Identity(4))
            pts = corners(obs)
            put_deck(sc, Matrix.Identity(4), "drawbridge", ang)
            sky(sc)
            ground(sc, 400, (0.40, 0.42, 0.40))
            camera(sc, pts, az, 22, (res, res))
            f = Path(bpy.app.tempdir) / f"draw-{nm}-{ang:g}.png"
            shoot(sc, f)
            cells.append((read(f), f"{nm}, deck at {ang:g} degrees"))
    grid(cells, 3, out / "gorge-drawbridge-states.png", res)


def job_compose(out, shots, samples, width):
    view = {"fence_run": (-18, 14), "stone_run": (-18, 14), "palisade_ring": (-32, 34), "spire": (-28, 8)}
    for s in shots:
        sc = reset(samples)
        ps = LAY.COMPOSITIONS[s][0]()
        obs = [o for g in assemble(sc, ps, {}).values() for o in g]
        sky(sc)
        pts = corners(obs)
        ground(sc, 600, (0.40, 0.42, 0.40))
        camera(sc, pts, *view[s], (width, round(width * (0.32 if "run" in s else 1.5 if s == "spire" else 0.62))), fill=0.94)
        shoot(sc, out / f"compose-{s}.png")


def job_compare(items, out, samples, name, h=460, cols=2):
    cells = []
    for it in items:
        key, rest = it.split("=", 1)
        rest, _, view = rest.partition("@")
        az, el = (float(v) for v in view.split(",")) if view else (-30.0, 12.0)
        path, _, box = rest.rpartition(":")
        x0, y0, x1, y1 = (int(v) for v in box.split(","))
        im = read(path)[y0:y1, x0:x1]
        t = bpy.data.images.new("t", im.shape[1], im.shape[0])
        t.pixels = np.concatenate([im[::-1], np.ones((*im.shape[:2], 1), dtype=np.float32)], axis=2).astype(np.float32).ravel().tolist()
        w = round(im.shape[1] * h / im.shape[0])
        t.scale(w, h)
        left = np.array(t.pixels[:], dtype=np.float32).reshape(h, w, 4)[::-1][..., :3].copy()
        sc = reset(samples)
        rows = load([key])[key]
        sky(sc, flat=(0.012, 0.02, 0.045))
        obs = put(sc, rows, Matrix.Identity(4))
        camera(sc, corners(obs), az, el, (max(w, round(h * 0.8)), h), lens=80, fill=0.92)
        f = Path(bpy.app.tempdir) / f"cmp-{key}.png"
        shoot(sc, f)
        cells.append(np.concatenate([left, np.ones((h, 6, 3), dtype=np.float32), read(f), np.zeros((h, 18, 3), dtype=np.float32)], axis=1))
    rows = []
    for r in range(0, len(cells), cols):
        rows.append(np.concatenate(cells[r:r + cols], axis=1))
    W = max(a.shape[1] for a in rows)
    save(np.concatenate([np.pad(a, ((0, 12), (0, W - a.shape[1]), (0, 0))) for a in rows], axis=0), out / f"{name}.png")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(n, d):
        return argv[argv.index(n) + 1] if n in argv else d
    out = Path(opt("--out", str(Path.home() / "Documents" / "EldoriaBackup" / "toyorc")))
    if REPO in out.resolve().parents:
        raise SystemExit("--out must be outside the repository")
    out.mkdir(parents=True, exist_ok=True)
    keys = [k.replace(LAY.PREFIX, "") for k in opt("--only", ",".join(LAY.modules())).split(",")]
    samples = int(opt("--samples", "24"))
    width = int(opt("--width", "1600"))
    random.seed(1)
    if "--views" in argv:
        vs = argv[argv.index("--views") + 1:]
        job_views(keys, int(opt("--res", "560")), samples, vs[0].split(",") if vs and not vs[0].startswith("--") else list(VIEWS))
    if "--sheet" in argv:
        reset(1)
        cells = [(REPO / "assets/previews" / f"{LAY.PREFIX}{k}" / "three-quarter.png", k) for k in keys]
        grid([c for c in cells if c[0].exists()], int(opt("--cols", "6")), out / f"{opt('--sheet', 'sheet')}.png", int(opt("--cell", "340")))
    if "--contact4" in argv:
        reset(1)
        cells = [(REPO / "assets/previews" / f"{LAY.PREFIX}{k}" / f"{v}.png", f"{k}: {v}") for k in keys for v in VIEWS]
        grid([c for c in cells if c[0].exists()], int(opt("--cols", "4")), out / f"{opt('--contact4', 'contact')}.png", int(opt("--cell", "340")), cap=22)
    if "--compose" in argv:
        job_compose(out, opt("--shots", "fence_run,stone_run,palisade_ring").split(","), samples, width)
    if "--scene" in argv:
        job_scene(out, opt("--shots", ",".join(SHOTS)).split(","), samples, width, opt("--mountain-blend", None))
    if "--gorge" in argv:
        job_gorge(out, opt("--shots", "raised,lowered").split(","), samples, int(opt("--width", "1846")), opt("--mountain-blend", None))
    if "--drawbridge" in argv:
        job_drawbridge(out, samples)
    if "--compare" in argv:
        i = argv.index("--compare") + 1
        items = []
        while i < len(argv) and not argv[i].startswith("--"):
            items.append(argv[i])
            i += 1
        job_compare(items, out, samples, opt("--name", "compare"), cols=int(opt("--cols", "2")))


if __name__ == "__main__":
    main()
