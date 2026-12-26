"""Assembled previews of the dwarf kit and the peak ring (images only, nothing is saved to the kit).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/dwarf_assembly_preview.py -- fortress|hall|ring [shot ...]

The mountain side, slope and ditch around the fortress and the ground in the ring are STAND-INS for Roblox terrain; everything built of
stone and every cliff piece is a kit model. Output: assets/previews/dwarf-kit-assembled/.
"""
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import backdrop_peaks as BP  # noqa: E402
import ironpeak_mesh as IM  # noqa: E402

OUT = IM.REPO / "assets/previews/dwarf-kit-assembled"


def at(x, d, z=0.0, yaw=0.0, sx=1.0, sy=1.0, sz=1.0):
    return Matrix.Translation((x, d, z)) @ Matrix.Rotation(math.radians(yaw), 4, "Z") @ Matrix.Diagonal((sx, sy, sz, 1))


def put(key, *mats):
    IM.instance(f"env-dwarfkit-{key}", mats)


def flat(name, colour, rough=0.95):
    return IM.L.C.material(name, colour, rough)


def lamp(at_, power, colour=(1.0, 0.55, 0.22), radius=1.2):
    d = bpy.data.lights.new("fire", "POINT")
    d.energy, d.color, d.shadow_soft_size = power, colour, radius
    o = bpy.data.objects.new("fire", d)
    o.location = at_
    bpy.context.scene.collection.objects.link(o)


def ground_mesh(name, xs, ys, fn, colour):
    v = [(x, y, fn(x, y)) for x in xs for y in ys]
    n = len(ys)
    f = [(i * n + j, (i + 1) * n + j, (i + 1) * n + j + 1, i * n + j + 1) for i in range(len(xs) - 1) for j in range(n - 1)]
    me = bpy.data.meshes.new(name)
    me.from_pydata(v, [], f)
    me.materials.append(colour)
    me.shade_smooth()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def rock_ground():
    m = bpy.data.materials.new("terrain stand-in")
    m.use_nodes = True
    nt = m.node_tree
    p = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Roughness"].default_value = 0.95
    geo, sep = nt.nodes.new("ShaderNodeNewGeometry"), nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp, noise, mix = nt.nodes.new("ShaderNodeValToRGB"), nt.nodes.new("ShaderNodeTexNoise"), nt.nodes.new("ShaderNodeMath")
    noise.inputs["Scale"].default_value = 0.06
    tc = nt.nodes.new("ShaderNodeTexCoord")
    nt.links.new(tc.outputs["Object"], noise.inputs["Vector"])
    nt.links.new(geo.outputs["Normal"], sep.inputs[0])
    mix.operation = "MULTIPLY_ADD"
    mix.inputs[1].default_value = 1.0
    nt.links.new(sep.outputs["Z"], mix.inputs[0])
    sub = nt.nodes.new("ShaderNodeMath")
    sub.operation = "MULTIPLY_ADD"
    sub.inputs[1].default_value, sub.inputs[2].default_value = 0.5, -0.25
    nt.links.new(noise.outputs[0], sub.inputs[0])
    nt.links.new(sub.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], ramp.inputs[0])
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = 0.72, (0.165, 0.158, 0.148, 1)
    e[1].position, e[1].color = 0.95, (0.060, 0.075, 0.042, 1)
    nt.links.new(ramp.outputs[0], p.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump")
    crag = nt.nodes.new("ShaderNodeTexNoise")
    crag.inputs["Scale"].default_value = 0.25
    nt.links.new(tc.outputs["Object"], crag.inputs["Vector"])
    bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = 0.5, 1.5
    nt.links.new(crag.outputs[0], bump.inputs["Height"])
    nt.links.new(bump.outputs[0], p.inputs["Normal"])
    return m


def stone_standin():
    """The kit's own stone, box projected: only for the terrain stand-in."""
    m = bpy.data.materials.new("mountain stand-in")
    m.use_nodes = True
    nt = m.node_tree
    p = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Roughness"].default_value = 0.95
    tex, tc, mp = nt.nodes.new("ShaderNodeTexNoise"), nt.nodes.new("ShaderNodeTexCoord"), nt.nodes.new("ShaderNodeValToRGB")
    tex.inputs["Scale"].default_value, tex.inputs["Detail"].default_value = 0.12, 8
    nt.links.new(tc.outputs["Object"], tex.inputs["Vector"])
    nt.links.new(tex.outputs[0], mp.inputs[0])
    e = mp.color_ramp.elements
    e[0].position, e[0].color, e[1].position, e[1].color = 0.3, (0.062, 0.058, 0.053, 1), 0.7, (0.135, 0.128, 0.118, 1)
    nt.links.new(mp.outputs[0], p.inputs["Base Color"])
    return m


def fortress(shots):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    IM.cycles(s, 1600, 1000, 96)
    IM.sky(s, sun_dir=(-0.62, -0.70, 0.62), sun=3.4, strength=0.55)
    # --- first tier, 110 half width; numbers from vr_strongholds.luau
    put("gate-portal", at(0, 0))
    put("door-leaf", at(-12, 8.4, 0, 52), at(12, 8.4, 0, 180 - 52))
    put("niche", at(-34, 0), at(34, 0))
    put("wall-panel", at(-58, 0), at(58, 0), at(-89, 0, 0, 0, 28 / 22), at(89, 0, 0, 0, 28 / 22))
    put("buttress", *[at(sx * x, 0) for sx in (-1, 1) for x in (46.5, 72)])
    put("battlement-ledge", *[at(x, 0, 57 - 3.2) for x in (-84, -60, -36, 36, 60, 84)])
    # --- second tier z 56..100, half width 84, face at d = 2
    put("window-tier", *[at(x, 2, 56) for x in (-72, -48, -24, 24, 48, 72)])
    put("face-relief", at(0, 2, 56))
    put("turret", at(-60, 2.5, 56), at(60, 2.5, 56))
    put("battlement-ledge", *[at(x, 2, 100 - 3.2) for x in (-36, 36, -76, 76)])
    # --- third tier z 100..140, half width 52, face at d = 4
    put("window-tier", at(-39, 4, 100, 0, 26 / 24, 1, 40 / 44), at(39, 4, 100, 0, 26 / 24, 1, 40 / 44))
    put("crown-gable", at(0, 3, 100))
    put("battlement-ledge", at(-40, 4, 137), at(40, 4, 137))
    # --- guardians
    put("statue-warrior", at(-34, -14), at(34, -14))
    # --- forecourt x +-52, d -60..0
    put("floor-slab", *[at(-39 + 26 * i, -10 - 20 * j) for i in range(4) for j in range(3)])
    put("terrace-wall", *[at(-39 + 26 * i, -60) for i in range(4)], *[at(sg * 52, y, 0, 90 * sg, 15 / 26) for sg in (-1, 1) for y in (-52.5, -37.5, -22.5, -7.5)])
    put("terrace-wall", *[at(sg * x, 1, 0, 0, sc) for sg in (-1, 1) for x, sc in ((65, 1), (91, 1), (111, 15 / 26))])   # Fassade base, y -30..0
    put("parapet", *[at(sg * (10.6 + 5.175 + 10.35 * i), -59.0) for sg in (-1, 1) for i in range(4)],
        *[at(51.2, -53.5 + 10.35 * i, 0, 90) for i in range(5)], *[at(-51.2, -53.5 + 10.35 * i, 0, 90) for i in range(3)])
    put("brazier", at(-20, -46), at(20, -46))
    # --- bridge d -130..-60: piers at -76, -95, -114
    put("bridge-segment", at(0, -104.5), at(0, -85.5), at(0, -68, 0, 0, 1, 16 / 19), at(0, -122, 0, 0, 1, 16 / 19))
    put("lamp-post", *[at(sg * 9.4, d) for sg in (-1, 1) for d in (-128, -95, -62)])
    put("stairs", at(0, -130), at(0, -146, -8))
    # --- rock
    put("rock-postern", at(-95, 0, -0.4))
    put("terrace-corner", at(-52, -60), at(52, -60))
    put("rock-flank-a", at(-150, 4, -7), at(196, 20, -10, -14, 1.0, 1, 1.0))
    put("rock-flank-b", at(134, 6, -7), at(-206, 26, -10, 16, 1.15, 1, 1.1))
    put("rock-shoulder", at(-108, 4, 52), at(110, 6, 48, 0), at(-84, 14, 98, 0, 1.05, 1, 0.85), at(84, 14, 98, 8, 1.05, 1, 0.8))
    put("rock-brow", at(-8, 16, 138))
    put("rock-brow", at(-96, 60, 128, 6, 1.1, 1.1, 1.0), at(92, 62, 124, -8, 1.1, 1.1, 1.0))
    put("rock-flank-a", at(270, 34, -14, -18, 1.2, 1, 1.1), at(-272, 40, -14, 16, 1.2, 1, 0.95))
    put("rock-talus", at(-78, -40, -9, 20), at(82, -38, -16, 200), at(66, -74, -24, 80), at(-60, -84, -26, 150), at(34, -120, -26, 40), at(-28, -112, -28, 250))

    # --- stand-in terrain: mountain side behind, slope and ditch in front
    import dwarf_kit as DK
    xs, ys = np.linspace(-620, 620, 330), np.linspace(20, 420, 120)
    X, Y = np.meshgrid(xs, ys, indexing="ij")
    P = np.stack([X.ravel(), Y.ravel(), 0.9 * Y.ravel()], 1)
    side = np.clip(np.abs(P[:, 0] + 6) - 105, 0, None)
    n = np.array([IM.fbm(x / 95, y / 95, 0, 5, 4) for x, y, _z in P])
    rise = np.clip((P[:, 1] - 26) / 10, 0, 1)
    Z = 118 + 1.0 * (P[:, 1] - 22) - 0.40 * side - 0.0009 * side ** 2 + 62 * n + 7 * DK.facets(P, 71, 46.0) + 3 * DK.facets(P, 72, 18.0)
    Z = np.maximum(-14, np.where(P[:, 1] > 26, Z * rise, -20))
    Zg = Z.reshape(X.shape)
    hill = ground_mesh("mountain", list(range(len(xs))), list(range(len(ys))), lambda i, j: float(Zg[i, j]), stone_standin())
    for v in hill.data.vertices:
        i, j = int(v.co.x), int(v.co.y)
        v.co.x, v.co.y = xs[i], ys[j]
    hill.data.shade_flat()
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(hill.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if abs(f.calc_center_median().x) < 42 and f.calc_center_median().z < 64], context="FACES")
    bm.to_mesh(hill.data)
    bm.free()

    def meadow(x, y):
        n = 12 * IM.fbm(x / 80, y / 80, 0, 5, 4)
        side = max(0.0, abs(x) - 70)
        ditch = -22 * math.exp(-((y + 95) / 24) ** 2) * (1 if abs(x) < 90 else math.exp(-((abs(x) - 90) / 60) ** 2))
        foot = 9 * math.exp(-((y + 5) / 45) ** 2) * min(1, side / 20)
        return -9 + min(10, 0.05 * side) + ditch + foot + n * min(1, 0.35 + side / 160) - (8 if abs(x) < 54 and y > -62 else 0)
    ground_mesh("meadow", np.linspace(-620, 620, 170).tolist(), np.linspace(-620, 24, 100).tolist(), meadow, rock_ground())
    room = IM.Mesh("room")                 # gate hall stand-in behind the leaves
    room.box(-40, 40, 9.5, 120, -2, 60, "ashlar dark")
    import bmesh as _b
    _b.ops.delete(room.bm, geom=[f for f in room.bm.faces if f.normal.y < -0.9 or f.calc_center_median().y < 10], context="FACES")
    me = bpy.data.meshes.new("room")
    room.bm.to_mesh(me)
    me.materials.append(flat("hall stand-in", "#3B3A3A"))
    s.collection.objects.link(bpy.data.objects.new("room", me))
    for sg in (-1, 1):
        for d in (30, 52, 74):
            put("pillar-base", at(sg * 17, d))
            put("pillar-shaft", at(sg * 17, d, 10), at(sg * 17, d, 38))
    for x, y, z, w in ((3.5, -98, 0, 0.2), (-4, -52, 0.1, 2.6), (12, -30, 0.1, 1.2), (-6, -12, 0.1, 0.4)):
        IM.figure(s, (x, y, z), yaw=w)
    for x in (-20, 20):
        lamp((x, -46, 7), 5000)
    lamp((0, 40, 12), 60000, radius=3)
    lamp((0, 84, 14), 90000, radius=3)
    for sg in (-1, 1):
        for d in (-128, -95, -62):
            lamp((sg * 9.4, d, 8.2), 900, radius=0.6)
    views = {
        "front": ((-26, -268, 34), (0, 0, 62), 34),
        "low": ((24, -176, 7), (-2, 0, 52), 26),
        "gate": ((3, -78, 7), (0, 0, 27), 24),
        "side": ((-190, -190, 60), (0, -10, 56), 32),
        "wide": ((-240, -560, 90), (0, 0, 92), 36),
        "statue": ((8, -58, 14), (34, -10, 28), 34),
        "bridge": ((78, -140, 2), (0, -84, -2), 30),
    }
    for k in shots or views:
        e, t, f = views[k]
        IM.shoot(s, OUT / f"fortress-{k}.png", e, t, f)


def hall(shots):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    IM.cycles(s, 1600, 1000, 160)
    w = bpy.data.worlds.new("dark")
    s.world = w
    w.use_nodes = True
    next(n for n in w.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (0.02, 0.026, 0.036, 1)
    s.view_settings.view_transform = "AgX"
    s.view_settings.exposure = 0.25
    ds = (184, 199, 221, 236, 270, 285, 307, 322)
    for d in ds:
        for x in (-50, -26, 26, 50):
            put("pillar-base", at(x, d))
            put("pillar-shaft", at(x, d, 10), at(x, d, 38))
            put("pillar-capital", at(x, d, 66))
    put("floor-slab", *[at(-65 + 26 * i, 188 + 20 * j) for i in range(6) for j in range(7)])
    put("wall-panel", *[at(75, 189 + 22 * i, 0, -90) for i in range(7)], *[at(-75, 189 + 22 * i, 0, 90) for i in range(7)])
    put("niche", at(-22, 328), at(22, 328), at(-44, 328), at(44, 328), at(-66, 328), at(66, 328))
    put("gate-portal", at(0, 328, 0, 0, 0.72, 1, 0.8))
    put("statue-warrior", at(-22, 316, 0, 0, 0.8, 0.8, 0.8), at(22, 316, 0, 0, 0.8, 0.8, 0.8))
    put("brazier", *[at(sg * 13, d) for sg in (-1, 1) for d in (196, 228, 262, 296)])
    dark = flat("hall shell stand-in", "#3A3B40")
    for v in (((-77, 176, 80), (77, 176, 80), (77, 337, 80), (-77, 337, 80)), ((-77, 336, -1), (77, 336, -1), (77, 336, 80), (-77, 336, 80)),
              ((-76, 176, 57), (-76, 331, 57), (-76, 331, 80), (-76, 176, 80)), ((76, 176, 57), (76, 331, 57), (76, 331, 80), (76, 176, 80))):
        me = bpy.data.meshes.new("shell")
        me.from_pydata(v, [], [(0, 1, 2, 3)])
        me.materials.append(dark)
        s.collection.objects.link(bpy.data.objects.new("shell", me))
    for sg in (-1, 1):
        for d in (196, 228, 262, 296):
            lamp((sg * 13, d, 8.5), 9000, radius=1.4)
        for d in (223, 281):
            a = bpy.data.lights.new("shaft", "SPOT")
            a.energy, a.color, a.spot_size, a.shadow_soft_size = 700000, (0.62, 0.76, 1.0), 0.7, 3
            o = bpy.data.objects.new("shaft", a)
            o.location = (sg * 13, d, 79)
            s.collection.objects.link(o)
    IM.figure(s, (-3, 206, 0.2), yaw=3.3)
    IM.figure(s, (5, 243, 0.2), yaw=0.5)
    views = {"row": ((-6, 170, 9), (4, 300, 33), 24), "pillar": ((3, 203, 6), (27, 221, 30), 24), "base": ((10, 205, 7), (26, 221, 7), 35), "capital": ((8, 200, 58), (26, 221, 71), 35)}
    for k in shots or views:
        e, t, f = views[k]
        IM.shoot(s, OUT / f"hall-{k}.png", e, t, f)


def ring(shots):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    IM.cycles(s, 1920, 820, 64)
    IM.sky(s, sun_dir=(-0.70, 0.18, 0.52), sun=3.6, strength=0.7)
    rng = np.random.RandomState(4)
    order = "abcadbacbdcab"
    n = 0
    for side in range(4):
        rot = Matrix.Rotation(math.radians(90 * side), 4, "Z")
        for row, (dist, step, keys) in enumerate(((8850, 1180, order), (10000, 1320, "cabcacbacab"))):
            x, i = -9200.0, side * 3
            while x < 9200:
                k = keys[i % len(keys)]
                f = rng.uniform(0.95, 1.3) * (1.0 if row == 0 else 1.45)
                m = rot @ Matrix.Translation((x, dist + rng.uniform(-160, 160), -18)) @ Matrix.Rotation(rng.uniform(-0.35, 0.35), 4, "Z") @ Matrix.Diagonal(
                    (f * (1 if rng.rand() < 0.5 else 1.12), f, f * rng.uniform(0.92, 1.12), 1))
                IM.instance(f"env-peak-{k}", [m])
                x += step * rng.uniform(0.85, 1.1)
                i += 1
                n += 1
    print("ring instances", n)
    g = rock_ground()
    ground_mesh("terrain", np.linspace(-14000, 14000, 240).tolist(), np.linspace(-14000, 14000, 240).tolist(),
                lambda x, y: 26 * IM.fbm(x / 900, y / 900, 0, 3, 4) - 20, g)
    # haze like the region atmosphere: mist pass composited by distance is avoided; a thin volume is enough
    me = bpy.data.meshes.new("haze")
    h = 14500
    me.from_pydata([(sx * h, sy * h, z) for z in (-300, 2600) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [],
                   [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    v = bpy.data.materials.new("haze")
    v.use_nodes = True
    nt = v.node_tree
    nt.nodes.clear()
    out, vol = nt.nodes.new("ShaderNodeOutputMaterial"), nt.nodes.new("ShaderNodeEmission")
    ab, add = nt.nodes.new("ShaderNodeVolumeAbsorption"), nt.nodes.new("ShaderNodeAddShader")
    dens = 1 / 17000
    vol.inputs[0].default_value, vol.inputs[1].default_value = (0.55, 0.66, 0.80, 1), dens * 0.75
    ab.inputs[0].default_value, ab.inputs[1].default_value = (0, 0, 0, 1), dens
    nt.links.new(vol.outputs[0], add.inputs[0])
    nt.links.new(ab.outputs[0], add.inputs[1])
    nt.links.new(add.outputs[0], out.inputs["Volume"])
    me.materials.append(v)
    s.collection.objects.link(bpy.data.objects.new("haze", me))
    z = 26 * IM.fbm(0, 0, 0, 3, 4) + 16
    IM.figure(s, (4, 40, z - 14))
    views = {"north": ((0, 0, z), (0, 8000, 330), 28), "north-tele": ((0, 1500, z), (-1500, 9000, 420), 60), "corner": ((3000, -2000, z + 20), (9000, 8000, 420), 24), "west": ((-1500, 800, z + 10), (-9000, 0, 380), 28)}
    for k in shots or views:
        e, t, f = views[k]
        IM.shoot(s, OUT / f"ring-{k}.png", e, t, f, clip=60000)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:]
    {"fortress": fortress, "hall": hall, "ring": ring}[argv[0]](argv[1:])
