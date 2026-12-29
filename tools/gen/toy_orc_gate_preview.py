"""Renders of the toy orc gate village kit (reads assets/source/*.blend; writes images only, never into the tracked repo).

  B="blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_gate_preview.py --"
  $B --views [--only key,key] [--res 480]   front, side, rear, three-quarter per model -> assets/previews/<id>/ (git-ignored) and <out>/gate-views-N.png
  $B --scene gate_front [--name N]          the first composition from a generic front camera (optional --camera-script PATH, outside the repo) -> <out>/N.png
  $B --scene village_side [--name N]        the second composition
  $B --side IMAGE --name N --with N2        IMAGE | <out>/N2.png side by side -> <out>/N.png (IMAGE is a private picture path; the result stays outside the repo)
  Common: --out DIR (default <home>/Documents/EldoriaBackup/toyorc), --samples N, --width N

Picture only, no module and no layout data: the two orc-height placeholder figures (5.6 studs), smoke, clouds, sun and the point lights at the fires.
"""
from __future__ import annotations

import math
import random
import runpy
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy  # noqa: E402
import numpy as np  # noqa: E402
import toy_orc_gate_layout as LAY  # noqa: E402
import toy_orc_landscape_preview as PV  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

V, REPO = Vector, LAY.REPO
RZ = lambda a: Matrix.Rotation(math.radians(a), 4, "Z")  # noqa: E731


def load_other(ids):
    """Asset id -> rows (mesh, matrix) of toy models outside the env-toyorc prefix (studs)."""
    out = {}
    for k in ids:
        with bpy.data.libraries.load(str(REPO / "assets/source" / f"{k}.blend"), link=False) as (src, dst):
            dst.objects = list(src.objects)
        rows = []
        for o in dst.objects:
            if o and o.type == "MESH" and not o.hide_render and "COL" not in o.name:
                for s in o.material_slots:
                    PV.patch(s.material)
                rows.append((o.data, o.matrix_basis.copy()))
        out[k] = rows
    return out


def tinted(rows, tint, linear):
    out = []
    for me, m in rows:
        me = me.copy()
        a = me.color_attributes[0]
        buf = np.empty(len(a.data) * 4, dtype=np.float32)
        a.data.foreach_get("color", buf)
        buf = buf.reshape(-1, 4)
        buf[:, :3] *= np.array([t ** 2.2 if linear else t for t in tint], dtype=np.float32)
        a.data.foreach_set("color", buf.ravel())
        out.append((me, m))
    return out


def block(sc, m, c, size, col, bev=0.12, taper=1.0):
    me = bpy.data.meshes.new("b")
    x, y, z = (s / 2 for s in size)
    me.from_pydata([(sx * x * (taper if sz > 0 else 1), sy * y * (taper if sz > 0 else 1), sz * z) for sz in (-1, 1) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [], [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    me.materials.append(PV.flat_mat("fig %02x%02x%02x" % tuple(round(v * 255) for v in col), col))
    o = bpy.data.objects.new("b", me)
    o.matrix_world = m @ Matrix.Translation(c)
    md = o.modifiers.new("bev", "BEVEL")
    md.width, md.segments = bev, 2
    sc.collection.objects.link(o)


def orc(sc, x, y, z, yaw, spear=False):
    """Placeholder figure, 5.6 studs high, front -Y."""
    m = Matrix.Translation((x, y, z)) @ RZ(yaw) @ Matrix.Scale(0.91, 4)
    G, B, D, R, I = (0.50, 0.56, 0.24), (0.36, 0.25, 0.18), (0.24, 0.17, 0.13), (0.66, 0.17, 0.15), (0.45, 0.46, 0.50)
    for sg in (-1, 1):
        block(sc, m, (sg * 0.62, 0, 0.5), (1.0, 1.35, 1.0), D)
        block(sc, m, (sg * 0.62, 0, 1.45), (0.95, 1.0, 1.0), B)
        block(sc, m, (sg * 1.65, 0, 3.1), (0.85, 0.95, 1.3), G)
        block(sc, m, (sg * 1.68, 0, 2.4), (1.0, 1.1, 0.8), B)
        block(sc, m, (sg * 1.68, 0, 1.75), (0.8, 0.85, 0.6), G)
        block(sc, m, (sg * 1.55, 0, 4.0), (1.25, 1.25, 0.6), I if sg < 0 else B)
        block(sc, m, (sg * 0.82, 0, 5.1), (0.5, 0.2, 0.35), G, 0.05)
    block(sc, m, (0, 0, 3.3), (2.3, 1.25, 2.0), B)
    block(sc, m, (0, 0, 2.3), (2.45, 1.4, 0.45), D)
    for y_ in (-0.7, 0.7):
        block(sc, m, (0, y_, 1.75), (0.9, 0.12, 0.9), R, 0.03)
    block(sc, m, (0, 0, 4.25), (1.9, 1.3, 0.45), (0.72, 0.62, 0.48))
    block(sc, m, (0, 0, 5.0), (1.35, 1.3, 1.25), G, 0.25)
    block(sc, m, (0, 0.05, 5.8), (0.45, 1.2, 0.8), D, 0.1, 0.7)
    if spear:
        block(sc, m, (-2.1, -0.3, 3.6), (0.18, 0.18, 7.2), B, 0.03)
        block(sc, m, (-2.1, -0.3, 7.6), (0.5, 0.16, 1.2), I, 0.03, 0.1)


def puff(sc, c, r, col):
    me = bpy.data.meshes.new("puff")
    import bmesh
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=r)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(PV.flat_mat("puff %.2f" % col[0], col))
    o = bpy.data.objects.new("puff", me)
    o.location = c
    sc.collection.objects.link(o)


def fill(sc, x0, x1, y0, y1, z0, z1, col):
    block(sc, Matrix.Identity(4), ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - x0, y1 - y0, z1 - z0), col, 0.01)


def light(sc, c, e, r=0.6):
    d = bpy.data.lights.new("fire", "POINT")
    d.energy, d.color, d.shadow_soft_size = e, (1.0, 0.50, 0.16), r
    o = bpy.data.objects.new("fire", d)
    o.location = c
    sc.collection.objects.link(o)


def assemble(sc, name, mountain):
    ps, rocks = LAY.COMPOSITIONS[name][0](), LAY.ROCKS[name]
    lib = PV.load(sorted({p.mod for p in ps}))
    tris = 0
    for p in ps:
        m = Matrix.Translation((p.x, p.y, p.z)) @ RZ(p.yaw)
        for o in PV.put(sc, lib[p.mod], m):
            tris += sum(len(f.vertices) - 2 for f in o.data.polygons)
        if p.mod.startswith("fire-plinth"):
            light(sc, (p.x, p.y, p.z + (5.4 if p.mod == "fire-plinth" else 7.8)), 420)
        if p.mod == "lookout-horned":
            light(sc, (p.x, p.y, p.z + 16.2), 260)
    kit = PV.load_mountain(mountain, sorted({r[0] for r in rocks if r[0].startswith("ENV-")}))
    kit.update(load_other(sorted({r[0] for r in rocks if r[0].startswith("env-")})))
    for k, x, y, z, yaw, q, t in rocks:
        rows = kit.get(k)
        if not rows:
            print("MISSING", k)
            continue
        PV.put(sc, tinted(rows, t, k.startswith("ENV-")) if t else rows, Matrix.Translation((x, y, z)) @ RZ(yaw) @ Matrix.Scale(q, 4))
    print("SCENE", name, len(ps), "modules", len(rocks), "dressing", tris, "kit triangles")


def day(sc, d=(-0.55, 0.62, -0.95)):
    PV.sky(sc, top=(0.075, 0.27, 0.74), low=(0.42, 0.68, 0.95), amb=1.05, sun=3.3, warm=(1.0, 0.90, 0.76))
    s = next(o for o in sc.collection.objects if o.type == "LIGHT" and o.data.type == "SUN")
    s.rotation_euler = V(d).to_track_quat("-Z", "Y").to_euler()


def clouds(sc, items):
    for x, y, z, w in items:
        for dx, dz, k in ((0, 0, 1.0), (-0.32, -0.05, 0.6), (0.34, 0.03, 0.55)):
            block(sc, Matrix.Identity(4), (x + dx * w, y, z + dz * w), (w * k, w * 0.3, w * 0.16 * (0.7 + k * 0.4)), (0.97, 0.98, 1.0), w * 0.02)
    m = bpy.data.materials.get("fig f7faff")
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value, b.inputs["Emission Strength"].default_value = (0.86, 0.92, 1.0, 1), 0.35


def job_scene(name, out, samples, width, mountain, fname, camera_script=None):
    sc = PV.reset(samples)
    sc.cycles.max_bounces = 4
    assemble(sc, name, mountain)
    day(sc)
    soil, grass = (0.55, 0.39, 0.28), (0.45, 0.49, 0.22)
    if name == "gate_front":
        fill(sc, -40, 40, 7.9, 152, 0, LAY.T_ - 0.01, soil)
        PV.ground(sc, 600, grass, z=0.3, center=(0, 0))
        PV.ground(sc, 400, grass, z=LAY.T_ + 0.4, center=(0, 552)).name = "back"
        orc(sc, -1.3, -27.5, 0.6, 180)
        orc(sc, 13.1, -15.7, 0.6, 12, True)
        rng = random.Random(2)
        for i in range(9):
            puff(sc, (9.0 - i * 0.3 + rng.uniform(-0.5, 0.5), 138 + i * 0.4, 20.5 + i * 1.6), 0.9 + i * 0.22, (0.36 + i * 0.02,) * 3)
        clouds(sc, ((-142, 380, 127, 48), (222, 380, 127, 52), (-280, 400, 140, 40)))
        res = (width, round(width * 9 / 16))
        if camera_script:                        # optional framing from a script outside the repository: def camera(sc, res) -> None
            runpy.run_path(camera_script)["camera"](sc, res)
        else:
            PV.look(sc, (0, -40, 7.6), (0, 60, 9), res, 24)
    else:
        PV.ground(sc, 600, grass, z=0.3)
        orc(sc, -8, -18, 0.6, 180)
        orc(sc, -15.5, 33, 0.6, 20, True)
        clouds(sc, ((-90, 380, 140, 46), (120, 380, 150, 50)))
        PV.look(sc, (12, -62, 22), (-7, 24, 7.5), (width, round(width * 9 / 16)), 24)
    PV.shoot(sc, out / f"{fname}.png")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(n, d):
        return argv[argv.index(n) + 1] if n in argv else d
    out = Path(opt("--out", str(Path.home() / "Documents" / "EldoriaBackup" / "toyorc")))
    if REPO in out.resolve().parents:
        raise SystemExit("--out must be outside the repository")
    out.mkdir(parents=True, exist_ok=True)
    samples, keys = int(opt("--samples", "24")), opt("--only", ",".join(LAY.modules())).replace(LAY.PREFIX, "").split(",")
    if "--views" in argv:
        PV.job_views(keys, int(opt("--res", "420")), samples, list(PV.VIEWS))
        PV.reset(1)
        for i in range(0, len(keys), 5):
            PV.grid([(REPO / "assets/previews" / f"{LAY.PREFIX}{k}" / f"{v}.png", f"{k}: {v}") for k in keys[i:i + 5] for v in PV.VIEWS], 4, out / f"gate-views-{i // 5 + 1}.png", int(opt("--res", "420")), cap=24)
    if "--scene" in argv:
        n = opt("--scene", "")
        job_scene(n, out, samples, int(opt("--width", "1600")), opt("--mountain-blend", str(REPO / "assets/source/eldoria-robelior-rock-kit.blend")), opt("--name", f"gate-{n}"), opt("--camera-script", None))
    if "--side" in argv:
        PV.reset(1)
        a = PV.read(opt("--side", ""), w=1400)
        b = PV.read(out / f"{opt('--with', '')}.png", w=1400)
        h = min(a.shape[0], b.shape[0])
        PV.save(np.concatenate([a[:h], np.ones((h, 10, 3), dtype=np.float32), b[:h]], axis=1), out / f"{opt('--name', 'gate-side')}.png")


if __name__ == "__main__":
    main()
