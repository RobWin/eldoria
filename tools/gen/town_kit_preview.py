"""Renders of the town kit (reads assets/source/env-townkit-*.blend and a few existing modules, writes only previews).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/town_kit_preview.py -- \
      --single env-townkit-house-ground-m [--az 35,215] [--el 22] [--samples 32] [--out dir]
  blender ... --python tools/gen/town_kit_preview.py -- --square [--views overview,street,tower,water] [--samples 48]

--single frames one module from the given azimuths (0 = looking along +Y from the front, i.e. the street side at -Y).
--square assembles the town square: the layout() list is also the reference for a later Studio builder.
"""
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
V = Vector
OUT = REPO / "assets/previews/town-kit-assembly"
SHEET = REPO / "assets/textures/greenvale"
NORMAL_STRENGTH = 0.22


def Rz(d):
    return Matrix.Rotation(math.radians(d), 4, "Z")


def Tr(x, y, z):
    return Matrix.Translation((x, y, z))


def blend_of(asset_id):
    return REPO / "assets/source" / f"{asset_id}.blend"


def load(ids):
    mats, cols = {}, {}
    for i in sorted(set(ids)):
        with bpy.data.libraries.load(str(blend_of(i)), link=False) as (src, dst):
            dst.collections = [c for c in src.collections if c.startswith("ENV | ")]
        cols[i] = dst.collections[0]
        for o in cols[i].objects:
            for sl in o.material_slots:
                n = sl.material.name.split(".")[0]
                sl.material = mats.setdefault(n, sl.material)
    for im in bpy.data.images:
        if im.source == "FILE":
            name = Path(im.filepath).name
            for d in ("greenvale", "silverwood", "crownguard", "ironpeak", "blacktusk"):
                if (REPO / "assets/textures" / d / name).exists():
                    im.filepath = str(REPO / "assets/textures" / d / name)
                    break
            im.reload()
    for m in mats.values():
        for n in m.node_tree.nodes:
            if n.type == "NORMAL_MAP":
                n.inputs["Strength"].default_value = NORMAL_STRENGTH       # the sheet's map is strong in Cycles; Studio shows it milder
        if m.name.endswith("_Neon"):
            for n in m.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED":
                    n.inputs["Emission Strength"].default_value = 2.0
    return cols


def instance(cols, i, m):
    e = bpy.data.objects.new(i, None)
    e.instance_type, e.instance_collection = "COLLECTION", cols[i]
    e.matrix_world = m
    bpy.context.scene.collection.objects.link(e)
    return e


def flat(name, rgb, rough=0.9):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = rgb
    b.inputs["Roughness"].default_value = rough
    return m


def plane(size, z, mat, loc=(0, 0)):
    bpy.ops.mesh.primitive_plane_add(size=size, location=(loc[0], loc[1], z))
    o = bpy.context.object
    o.data.materials.append(mat)
    return o


def figure(at, yaw=0.0, k=1.0):
    """Plain 5-stud figure for scale."""
    skin, cloth, dark = flat("fig skin", (0.8, 0.6, 0.47, 1)), flat("fig cloth", (0.48, 0.18, 0.16, 1)), flat("fig dark", (0.18, 0.16, 0.2, 1))
    m = Tr(*at) @ Rz(yaw) @ Matrix.Scale(k, 4)

    def ell(loc, sc, mat):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=1)
        o = bpy.context.object
        o.data.transform(m @ Tr(*loc) @ Matrix.Diagonal((*sc, 1)))
        o.data.materials.append(mat)
        o.data.shade_smooth()
    ell((0, 0, 4.45), (0.42, 0.45, 0.55), skin)
    ell((0, 0, 3.0), (0.78, 0.48, 1.05), cloth)
    for x in (-1, 1):
        ell((x * 0.36, 0, 1.05), (0.30, 0.34, 1.08), dark)
        ell((x * 0.92, 0, 2.9), (0.22, 0.24, 0.95), cloth)


def sky(sc, strength=0.9, sun_energy=4.5, az=-40):
    w = bpy.data.worlds.new("sky")
    sc.world = w
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value, bg.inputs[1].default_value = (0.52, 0.68, 0.88, 1), strength
    for rot, e, col, ang in (((50, 0, az), sun_energy, (1.0, 0.92, 0.78), 2), ((62, 0, az + 180), 0.9, (0.65, 0.78, 1.0), 20)):
        d = bpy.data.lights.new("sun", "SUN")
        d.energy, d.color, d.angle = e, col, math.radians(ang)
        o = bpy.data.objects.new("sun", d)
        o.rotation_euler = [math.radians(r) for r in rot]
        sc.collection.objects.link(o)
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 5
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    sc.view_settings.exposure = 0.3


def shoot(sc, name, a, b, lens, res, path, samples):
    cd = bpy.data.cameras.new(name)
    cd.lens, cd.clip_end = lens, 4000
    cam = bpy.data.objects.new(name, cd)
    cam.location = a
    cam.rotation_euler = (b - a).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.cycles.samples = samples
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    print("RENDERED", path)


def setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    return sc


def bbox_of(cols, i):
    pts = []
    for o in cols[i].objects:
        if o.type == "MESH":
            pts += [o.matrix_world @ V(c) for c in o.bound_box]
    lo = V((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = V((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def single(argv, opt):
    stack = "--stack" in argv
    ids = opt("--single", opt("--stack", "")).split(",")
    zoff = {}
    for n_, i_ in enumerate(ids):
        if "@" in i_:
            ids[n_], z_ = i_.split("@")
            zoff[ids[n_]] = float(z_)
    sc = setup()
    cols = load(ids)
    x = 0.0
    boxes = []
    for i in ids:
        lo, hi = bbox_of(cols, i)
        w = hi.x - lo.x
        instance(cols, i, Tr(0 if stack else x - (lo.x + hi.x) / 2, 0, zoff.get(i, 0.0)))
        lo, hi = lo + V((0, 0, zoff.get(i, 0.0))), hi + V((0, 0, zoff.get(i, 0.0)))
        boxes.append((x, lo, hi))
        if not stack:
            x += w + 8
    if stack:
        lo = V((min(b[1].x for b in boxes), min(b[1].y for b in boxes), min(b[1].z for b in boxes)))
        hi = V((max(b[2].x for b in boxes), max(b[2].y for b in boxes), max(b[2].z for b in boxes)))
        boxes = [(0.0, lo, hi)]
        ids = [opt("--name", "stack")]
    ground = flat("ground", (0.18, 0.2, 0.12, 1), 1.0)
    plane(4000, -0.02, ground)
    sky(sc)
    k = 0
    for x, lo, hi in boxes:
        size = max((hi - lo).length * 0.5, 10)
        mid = V((x, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2))
        for az in [float(a) for a in opt("--az", "35,215").split(",")]:
            el = math.radians(float(opt("--el", "20")))
            d = size * float(opt("--dist", "2.3"))
            cam = mid + V((math.sin(math.radians(az)) * math.cos(el), -math.cos(math.radians(az)) * math.cos(el), math.sin(el))) * d
            out = Path(opt("--out", str(REPO / "assets/previews/town-kit-assembly/single")))
            out.mkdir(parents=True, exist_ok=True)
            res = [int(v) for v in opt("--res", "1100x900").split("x")]
            shoot(sc, f"c{k}", cam, mid, 40, tuple(res), out / f"{ids[boxes.index((x, lo, hi))]}-{int(az)}.png", int(opt("--samples", "32")))
            k += 1


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(name, default):
        return argv[argv.index(name) + 1] if name in argv else default
    if "--single" in argv or "--stack" in argv:
        single(argv, opt)
    elif "--square" in argv:
        import town_kit_layout as TL  # noqa: F401  (written once the modules exist)
        TL.square(argv, opt)


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    main()
