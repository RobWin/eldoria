"""Assembled settlement renders of the elf tree-house kit (reads assets/source/env-elfkit-*.blend, writes only previews).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/elf_kit_preview.py -- [--views a,b] [--large] [--samples 64] [--scale 100]

layout(shape) repeats the placement rules of tools/studio/vr_strongholds.luau; it is the reference for a later Studio builder.
"""
import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import elf_kit as E  # noqa: E402
from elf_kit import LARGE, NEIGHBOUR, SMALL, pol, ring_frame  # noqa: E402

REPO = E.L.REPO
V = Vector
OUT = REPO / "assets/previews/elf-kit-assembly"
BRIDGES = {"s": [250], "l": [230, 290]}


def Rz(d):
    return Matrix.Rotation(math.radians(d), 4, "Z")


def canopies(asset_id, base, rnd, out):
    spec = json.loads((REPO / "assets/specs" / f"{asset_id}.json").read_text(encoding="utf-8"))
    n = 0
    for s in spec["snapPoints"]:
        if s["name"].startswith("canopy"):
            kind = "env-elfkit-canopy-gold-a" if s["use"] == "gold" else f"env-elfkit-canopy-silver-{'ab'[n % 2]}"
            n += 1
            out.append((kind, base @ Matrix.Translation(s["positionStuds"]) @ Rz(rnd.uniform(0, 360)) @ Matrix.Rotation(rnd.uniform(-0.16, 0.16), 4, "X")
                        @ Matrix.Scale(s["scale"], 4)))


def layout(s):
    k, R, P, inner, outer = s["key"], s["R"], s["P"], s["inner"], s["outer"]
    rnd = random.Random(8)
    out = [(f"env-elfkit-trunk-{k}", Matrix()), (f"env-elfkit-root-door-{k}", ring_frame(0, R))]
    out += [(f"env-elfkit-mound-{k}", Rz(-90 * i)) for i in range(4)]
    seg = s["count"] // 3
    for i in range(seg):
        out.append((f"env-elfkit-stair-{k}", ring_frame(35 + 3 * i * s["turn"], R, 3 * i)))
    out.append((f"env-elfkit-stair-end-{k}", ring_frame(35 + 3 * seg * s["turn"], R, 3 * seg)))
    rr = (outer - 1) * math.cos(math.radians(10))
    for i in range(18):
        a = 20 * i + 10
        out.append((f"env-elfkit-platform-{k}", ring_frame(a, (inner + outer) / 2, P)))
        if not any(abs(a - b) < 10 for b in BRIDGES[k]):
            out.append((f"env-elfkit-railing-{k}", ring_frame(a, rr, P)))
    for i in range(12):
        out.append((f"env-elfkit-platform-inner-{k}", ring_frame(325 + 20 * i + 10, (R + inner) / 2, P)))
    q = (inner + 0.6)
    for i in range(6):
        out.append(("env-elfkit-railing-slim", ring_frame(200 + 20 * i + 10, q * math.cos(math.radians(10)), P) @ Matrix.Diagonal((2 * q * math.sin(math.radians(10)) / 11.9, 1, 1, 1))))
    out.append(("env-elfkit-railing-slim", ring_frame(200, (R + q) / 2, P) @ Rz(90) @ Matrix.Diagonal(((q - R) / 11.9, 1, 1, 1))))
    big = 1.0 if k == "s" else 1.07
    for a in (26, 50, 74, 98):
        out.append(("env-elfkit-bracket", ring_frame(a, R - 1, P) @ Matrix.Scale(big, 4)))
    for a in (215, 240, 265, 290, 315, 340):
        out.append(("env-elfkit-bracket-low", ring_frame(a, R - 1, P) @ Matrix.Scale(big, 4)))
    for a in (120, 200):
        out.append(("env-elfkit-hanger", ring_frame(a, R - 2, P) @ Matrix.Scale(big, 4)))
    for i, a in enumerate((0, 80, 160)):
        out.append((f"env-elfkit-house-{'spire' if i == 1 else 'gable'}", ring_frame(a, s["house"], P)))
    for a in (30, 120, 220, 280, 340):
        out.append(("env-elfkit-lantern-post", ring_frame(a, outer - 2.2, P) @ Rz(180)))
    for a in (-32, 32):
        out.append(("env-elfkit-lantern-post", ring_frame(a, inner + 7, -0.8) @ Rz(90 if a < 0 else -90)))
    for i in range(9):
        out.append(("env-elfkit-vine" if i % 3 else "env-elfkit-lantern-hanging", ring_frame(40 * i + 20, outer - 0.8, P - 1.4)))
    for a, z in ((20, 24), (60, 26), (110, 22), (250, 20), (300, 25)):
        out.append(("env-elfkit-vine", ring_frame(a, outer - 0.6, P - 1.3)))
    canopies(f"env-elfkit-trunk-{k}", Matrix(), rnd, out)
    for b in BRIDGES[k]:
        head, far = ring_frame(b, outer - 1, P), ring_frame(b, outer + 59, P)
        out += [("env-elfkit-bridge-half", head), ("env-elfkit-bridge-half", far @ Rz(180)), ("env-elfkit-bridge-portal", head), ("env-elfkit-bridge-portal", far)]
        c = ring_frame(b, outer + NEIGHBOUR["gap"] + NEIGHBOUR["inner"], P)
        out += [("env-elfkit-slimtree", c), ("env-elfkit-slimtree-foot", c @ Matrix.Translation((0, 0, -P - 1)))]
        for i in range(12):
            f = c @ ring_frame(30 * i, 16)
            out.append(("env-elfkit-platform-slim", f))
            if i:
                out.append(("env-elfkit-railing-slim", c @ ring_frame(30 * i, 23 * math.cos(math.radians(15)))))
            if i % 2:
                out.append(("env-elfkit-bracket-slim", c @ ring_frame(30 * i, 8)))
        out.append(("env-elfkit-lantern-post", c @ ring_frame(180, 20)))
        canopies("env-elfkit-slimtree", c, rnd, out)
    return out


def load(ids):
    mats, cols = {}, {}
    for i in sorted(ids):
        with bpy.data.libraries.load(str(REPO / "assets/source" / f"{i}.blend"), link=False) as (src, dst):
            dst.collections = [c for c in src.collections if c.startswith("ENV | ")]
        cols[i] = dst.collections[0]
        for o in cols[i].objects:
            for sl in o.material_slots:
                n = sl.material.name.split(".")[0]
                sl.material = mats.setdefault(n, sl.material)
    for im in bpy.data.images:
        if im.source == "FILE":
            im.filepath = str(REPO / "assets/textures/silverwood" / Path(im.filepath).name)
            im.reload()
    for m in mats.values():
        if m.name.startswith("Silverwood | glow"):
            for n in m.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED":
                    n.inputs["Emission Strength"].default_value = 1.25 if "amber" in m.name else 1.0
    return cols


def flat(name, rgb, rough=0.9):
    return E.C.material(name, rgb, rough)


def figure(at, yaw=0.0):
    """Plain 5-stud figure for scale."""
    skin, cloth, dark = flat("fig skin", "#C99A78"), flat("fig cloth", "#7A2E2A"), flat("fig dark", "#2E2A33")
    m = Matrix.Translation(at) @ Rz(yaw)
    def ell(loc, sc, mat):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=1)
        o = bpy.context.object
        o.data.transform(m @ Matrix.Translation(loc) @ Matrix.Diagonal((*sc, 1)))
        o.data.materials.append(mat)
        o.data.shade_smooth()
    ell((0, 0, 4.45), (0.42, 0.45, 0.55), skin)
    ell((0, 0, 3.0), (0.78, 0.48, 1.05), cloth)
    for x in (-1, 1):
        ell((x * 0.36, 0, 1.05), (0.30, 0.34, 1.08), dark)
        ell((x * 0.92, 0, 2.9), (0.22, 0.24, 0.95), cloth)


def ground():
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=160, y_subdivisions=160, size=900)
    o = bpy.context.object
    from mathutils import noise
    for v in o.data.vertices:
        d = math.hypot(v.co.x, v.co.y)
        v.co.z = -4.4 + 2.2 * noise.noise(v.co * 0.02) + 0.05 * max(0, d - 190) + (0.4 * noise.noise(v.co * 0.12))
    o.data.shade_smooth()
    m = bpy.data.materials.new("preview ground")
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex, ramp = nt.nodes.new("ShaderNodeTexNoise"), nt.nodes.new("ShaderNodeValToRGB")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    nt.links.new(geo.outputs["Position"], tex.inputs["Vector"])
    tex.inputs["Scale"].default_value = 0.35
    tex.inputs["Detail"].default_value = 9
    nt.links.new(tex.outputs[0], ramp.inputs[0])
    ramp.color_ramp.elements[0].color, ramp.color_ramp.elements[1].color = (0.02, 0.035, 0.012, 1), (0.07, 0.10, 0.03, 1)
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = 0.35, 0.65
    nt.links.new(ramp.outputs[0], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 1.0
    o.data.materials.append(m)


def surroundings(cols, items, rnd):
    """Neighbour trees far around as backdrop, never part of the kit layout."""
    sc = bpy.context.scene
    crown = [i for i in items if i[0].startswith("env-elfkit-canopy")]
    del crown
    spec = json.loads((REPO / "assets/specs/env-elfkit-slimtree.json").read_text(encoding="utf-8"))["snapPoints"]
    for i in range(26):
        a, d = 100 + 160 * i / 25 + rnd.uniform(-4, 4), rnd.uniform(190, 420)
        k = rnd.uniform(1.0, 1.5)
        base = Matrix.Translation(pol(a, d, 26)) @ Rz(rnd.uniform(0, 360)) @ Matrix.Scale(k, 4)
        todo = [("env-elfkit-slimtree", base), ("env-elfkit-slimtree-foot", base @ Matrix.Translation((0, 0, -29 / k)))]
        todo += [(f"env-elfkit-canopy-{'gold-a' if rnd.random() < 0.2 else 'silver-b'}", base @ Matrix.Translation(s["positionStuds"]) @ Rz(rnd.uniform(0, 360)) @ Matrix.Scale(s["scale"], 4)) for s in spec]
        for name, m in todo:
            e = bpy.data.objects.new("backdrop", None)
            e.instance_type, e.instance_collection, e.matrix_world = "COLLECTION", cols[name], m
            sc.collection.objects.link(e)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    def opt(name, default):
        return argv[argv.index(name) + 1] if name in argv else default
    s = LARGE if "--large" in argv else SMALL
    bpy.ops.wm.read_factory_settings(use_empty=True)
    items = layout(s)
    cols = load({i for i, _ in items})
    sc = bpy.context.scene
    tris = 0
    count = {i: sum(len(o.data.loop_triangles) or (o.data.calc_loop_triangles() or len(o.data.loop_triangles)) for o in c.objects if o.type == "MESH") for i, c in cols.items()}
    for i, m in items:
        e = bpy.data.objects.new(i, None)
        e.instance_type, e.instance_collection = "COLLECTION", cols[i]
        e.matrix_world = m
        sc.collection.objects.link(e)
        tris += count[i]
    print("ASSEMBLY", s["key"], len(items), "placements", tris, "triangles")
    ground()
    surroundings(cols, items, random.Random(3))
    P = s["P"]
    fig = {"deck": pol(38, 41, P), "ground": pol(3, s["inner"] + 9, -1.0), "bridge": ring_frame(250, s["outer"] + 14, P) @ V((0, 0, -1.9))}
    figure(fig["deck"], 200)
    figure(fig["ground"], 180)
    figure(fig["bridge"], 40)
    w = bpy.data.worlds.new("sky")
    sc.world = w
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value, bg.inputs[1].default_value = (0.50, 0.66, 0.86, 1), 0.85
    def sun(rot, e, col, ang):
        d = bpy.data.lights.new("sun", "SUN")
        d.energy, d.color, d.angle = e, col, math.radians(ang)
        o = bpy.data.objects.new("sun", d)
        o.rotation_euler = [math.radians(r) for r in rot]
        sc.collection.objects.link(o)
    sun((52, 0, -38), 4.6, (1.0, 0.90, 0.74), 2)
    sun((60, 0, 140), 0.9, (0.65, 0.78, 1.0), 20)
    for i, m in items:                                   # stand-ins for the PointLights a builder would add
        at = {"env-elfkit-lantern-post": (0, 3.1, 6.0), "env-elfkit-lantern-hanging": (0, 0, -8), "env-elfkit-house-gable": (0, 0, 9.5),
              "env-elfkit-house-spire": (0, 0, 9.5), "env-elfkit-bridge-half": (0, 10, 6), f"env-elfkit-trunk-{s['key']}": (0, 0, 13.5)}.get(i)
        if at:
            d = bpy.data.lights.new("lamp", "POINT")
            d.energy, d.color, d.shadow_soft_size = (9000 if "house" in i or "trunk" in i else 3500), (1.0, 0.66, 0.32), 0.8
            o = bpy.data.objects.new("lamp", d)
            o.location = m @ V(at)
            sc.collection.objects.link(o)
    if "--dusk" in argv:
        bg.inputs[0].default_value, bg.inputs[1].default_value = (0.10, 0.17, 0.30, 1), 0.55
        for o in sc.objects:
            if o.type == "LIGHT" and o.data.type == "SUN":
                o.data.energy *= 0.16
                o.data.color = (0.55, 0.70, 1.0)
    sc.render.engine = "CYCLES"
    pref = bpy.context.preferences.addons["cycles"].preferences
    for dev in ("OPTIX", "CUDA", "HIP"):
        try:
            pref.compute_device_type = dev
            pref.get_devices()
            if any(d.type == dev for d in pref.devices):
                for d in pref.devices:
                    d.use = d.type == dev
                sc.cycles.device = "GPU"
                print("render device", dev)
                break
        except Exception:                          # noqa: BLE001  (device type not built in)
            continue
    sc.cycles.samples = int(opt("--samples", "64"))
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 5
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    sc.view_settings.exposure = 0.35
    H = s["H"]
    q = s["R"] / 16
    views = {
        "three-quarter": (V((-190, -255, 88)) * q, V((26, 0, 88)) * q, 40, (1500, 1300)),
        "front": (V((14, -330, 62)) * q, V((26, 0, 88)) * q, 40, (1500, 1300)),
        "deck-closeup": (pol(33, 52.5 * q, P + 6.4) + V((0, 0, 0)), pol(76, 33 * q, P + 9), 20, (1500, 1000)),
        "houses": (pol(48, 118 * q, P + 24), pol(48, 20 * q, P + 9), 30, (1500, 1100)),
        "root-door": (pol(8, 74 * q, 6.5), pol(-2, 0, 12), 28, (1500, 1200)),
        "bridge": (ring_frame(250, s["outer"] + 3, P) @ V((2.3, 0, 5.4)), ring_frame(250, s["outer"] + 60, P) @ V((-1, 0, 6)), 22, (1500, 1000)),
        "stair": (pol(292, 74 * q, 22), pol(285, 5, 21), 28, (1500, 1200)),
        "room": (pol(0, 13.0, 6.2), pol(180, 12, 7.5), 17, (1500, 1100)),
        "house-door": (pol(-14, 25.5, P + 6.2), pol(1, 35, P + 7.0), 17, (1300, 1300)),
        "below": (pol(330, 95 * q, 3.5), pol(330, 0, 52), 20, (1200, 1500)),
    }
    pick = opt("--views", ",".join(views)).split(",")
    OUT.mkdir(parents=True, exist_ok=True)
    for name in pick:
        a, b, lens, res = views[name]
        cd = bpy.data.cameras.new(name)
        cd.lens, cd.clip_end = lens, 3000
        cam = bpy.data.objects.new(name, cd)
        cam.location = a
        cam.rotation_euler = (b - a).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(cam)
        sc.camera = cam
        k = float(opt("--scale", "100")) / 100
        sc.render.resolution_x, sc.render.resolution_y = int(res[0] * k), int(res[1] * k)
        sc.render.filepath = str(OUT / f"{name}{'-l' if s is LARGE else ''}{'-dusk' if '--dusk' in argv else ''}.png")
        bpy.ops.render.render(write_still=True)
        print("RENDERED", sc.render.filepath)


if __name__ == "__main__":
    main()
