"""Renders for the RobelioR rock kit (Blender headless, Eevee): module views, assembled corners, contact sheet.

  mise exec -- blender --background --factory-startup --disable-autoexec \
    --python tools/gen/robelior_rock_preview.py -- <outdir> [modules [key ...]] [mountain] [volcano] [slice] [selftest] [slice-selftest] [slice-edges] [ridge] [ridge-test]

Writes <outdir>/modules/<ID>/<view>.png (front, side, rear, three-quarter), <outdir>/mountain-corner.png,
<outdir>/volcano-corner.png. The modules are rebuilt from the generator (deterministic seeds), not read from
the .blend. A blocky R15-sized stand-in figure (5.5 studs) is added for scale. Compositing into side-by-side
and contact sheets is done outside Blender (tools/gen/robelior_compose.ps1 and robelior_contact.sh), the concept sheets are never
read here.
"""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import robelior_rock as RR  # noqa: E402

S = RR.S
VIEWS = {"front": (0.0, -1.0, 0.30), "side": (1.0, 0.0, 0.30), "rear": (0.0, 1.0, 0.30), "three-quarter": (0.85, -1.0, 0.62)}
SUN_DIR = RR.LIGHT          # direction towards the sun


def new_scene(w, h, samples=48, sky="day"):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    RR._MATS.clear()
    CACHE.clear()
    sc = bpy.context.scene
    r = sc.render
    r.engine = "BLENDER_EEVEE"
    r.resolution_x, r.resolution_y = w, h
    r.resolution_percentage = 100
    r.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.view_settings.exposure = 0.0
    ee = sc.eevee
    for k, v in (("taa_render_samples", samples), ("use_shadows", True), ("use_raytracing", False), ("use_gtao", True),
                 ("gtao_distance", 2.0), ("shadow_ray_count", 2), ("shadow_step_count", 8)):
        if hasattr(ee, k):
            setattr(ee, k, v)
    world = bpy.data.worlds.new("sky")
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    mr = nt.nodes.new("ShaderNodeMapRange")
    cr = nt.nodes.new("ShaderNodeValToRGB")
    nt.links.new(tc.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
    mr.inputs["From Min"].default_value = -0.05
    mr.inputs["From Max"].default_value = 0.45
    ramp = cr.color_ramp
    if sky == "dusk":                    # painted-looking dusk: orange horizon to purple, streaky clouds (render only)
        ramp.elements[0].color = (*RR.C.rgb("#FFA24A"), 1)
        ramp.elements[1].color = (*RR.C.rgb("#4C3A7E"), 1)
        mid = ramp.elements.new(0.45)
        mid.color = (*RR.C.rgb("#C9588A"), 1)
        cloud_col, cloud_amt = "#FF8A3C", 0.75
    else:                                # day: pale horizon to blue, white clouds
        ramp.elements[0].color = (*RR.C.rgb("#D6EEFF"), 1)
        ramp.elements[1].color = (*RR.C.rgb("#2F7FDD"), 1)
        cloud_col, cloud_amt = "#FFFFFF", 0.95
    nt.links.new(mr.outputs["Result"], cr.inputs["Fac"])
    noise = nt.nodes.new("ShaderNodeTexNoise")
    mp = nt.nodes.new("ShaderNodeMapping")
    nt.links.new(tc.outputs["Generated"], mp.inputs["Vector"])
    mp.inputs["Scale"].default_value = (3.0, 3.0, 9.0) if sky == "dusk" else (4.0, 4.0, 7.0)
    nt.links.new(mp.outputs["Vector"], noise.inputs["Vector"])
    noise.inputs["Scale"].default_value = 2.2
    noise.inputs["Detail"].default_value = 6.0
    nt.links.new(noise.outputs["Fac"], nt.nodes.new("ShaderNodeValToRGB").inputs["Fac"])
    cl = nt.nodes[-1]
    cl.color_ramp.elements[0].position = 0.40
    cl.color_ramp.elements[1].position = 0.56
    cl.color_ramp.elements[0].color = (0, 0, 0, 1)
    cl.color_ramp.elements[1].color = (1, 1, 1, 1)
    hm = nt.nodes.new("ShaderNodeMapRange")          # clouds fade out at the horizon and zenith
    nt.links.new(sep.outputs["Z"], hm.inputs["Value"])
    hm.inputs["From Min"].default_value = 0.0
    hm.inputs["From Max"].default_value = 0.1
    mixc = nt.nodes.new("ShaderNodeMixRGB")
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    nt.links.new(cl.outputs["Color"], mul.inputs[0])
    nt.links.new(hm.outputs["Result"], mul.inputs[1])
    mul2 = nt.nodes.new("ShaderNodeMath")
    mul2.operation = "MULTIPLY"
    mul2.inputs[1].default_value = cloud_amt
    nt.links.new(mul.outputs["Value"], mul2.inputs[0])
    nt.links.new(mul2.outputs["Value"], mixc.inputs["Fac"])
    nt.links.new(cr.outputs["Color"], mixc.inputs["Color1"])
    mixc.inputs["Color2"].default_value = (*RR.C.rgb(cloud_col), 1)
    nt.links.new(mixc.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 0.55 if sky == "dusk" else 0.9
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 2.4
    sun.angle = math.radians(4)
    sun.color = RR.C.rgb("#FFE6CC" if sky == "dusk" else "#FFE4B8")
    so = bpy.data.objects.new("sun", sun)
    sc.collection.objects.link(so)
    so.rotation_euler = (-SUN_DIR).to_track_quat("-Z", "Y").to_euler()
    cam = bpy.data.cameras.new("cam")
    co = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(co)
    sc.camera = co
    return sc, co


def ground(sc, size=400.0, color="#C9C4B2", z=0.0):
    me = bpy.data.meshes.new("ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=size / 2)
    bm.to_mesh(me)
    bm.free()
    mat = bpy.data.materials.new("ground")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*RR.C.rgb(color), 1)
    mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    me.materials.append(mat)
    ob = bpy.data.objects.new("ground", me)
    ob.location.z = z
    sc.collection.objects.link(ob)
    return ob


def figure(sc, loc, rot=0.0):
    """Blocky R15-proportioned stand-in, 5.5 studs tall (render only)."""
    col = {"head": "#F2C98A", "torso": "#E4572E", "arm": "#F2C98A", "leg": "#2D5FA8"}
    parts = [("leg", (-0.55, 0, 0.0), (0.95, 0.9, 2.1)), ("leg", (0.55, 0, 0.0), (0.95, 0.9, 2.1)),
             ("torso", (0, 0, 2.1), (2.1, 1.0, 2.0)), ("arm", (-1.5, 0, 2.2), (0.9, 0.9, 1.8)), ("arm", (1.5, 0, 2.2), (0.9, 0.9, 1.8)),
             ("head", (0, 0, 4.1), (1.3, 1.2, 1.4))]
    ob_list = []
    for name, (x, y, z), (sx, sy, sz) in parts:
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        for v in bm.verts:
            v.co = Vector((v.co.x * sx, v.co.y * sy, v.co.z * sz + sz / 2 + 0)) * S
            v.co.x += x * S
            v.co.z += z * S - sz / 2 * S * 0 - 0
        me = bpy.data.meshes.new("fig")
        bm.to_mesh(me)
        bm.free()
        m = bpy.data.materials.new("fig " + name)
        m.use_nodes = True
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*RR.C.rgb(col[name]), 1)
        m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.8
        me.materials.append(m)
        ob = bpy.data.objects.new("fig", me)
        ob.location = Vector(loc) * S
        ob.rotation_euler.z = math.radians(rot)
        sc.collection.objects.link(ob)
        ob_list.append(ob)
    return ob_list


CACHE = {}


def place(sc, m, loc, rot=0.0, cache=CACHE):
    """Instance a module at loc (studs) rotated about Z (degrees). Mesh data is shared per module."""
    key = (id(sc), m.key, getattr(m, "variant", ""))
    meshes = cache.get(key)
    if meshes is None:
        meshes = []
        for role, part in m.parts.items():
            if part.V:
                meshes.append(RR.make_mesh(f"{m.key} {role}", part, S, RR.role_material(role)))
        cache[key] = meshes
    objs = []
    for me in meshes:
        ob = bpy.data.objects.new(me.name, me)
        ob.location = Vector(loc) * S
        ob.rotation_euler.z = math.radians(rot)
        sc.collection.objects.link(ob)
        objs.append(ob)
    return objs


def frame(co, target, direction, dist, lens=50.0):
    co.data.lens = lens
    co.data.clip_start = 0.1
    co.data.clip_end = 4000
    d = Vector(direction).normalized()
    co.location = Vector(target) + d * dist
    co.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()


def render(sc, path):
    sc.render.filepath = str(path)
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.render.render(write_still=True)


def render_module(key, outdir, size=640):
    entry = next(e for e in RR.MODULES if e[1] == key)
    m = RR.build_module(entry)
    for view, d in VIEWS.items():
        sc, co = new_scene(size, size)
        ground(sc, 300)
        place(sc, m, (0, 0, 0))
        fig = None
        lo = Vector((-m.size.x / 2, -m.size.y / 2, 0))
        hi = Vector((m.size.x / 2, m.size.y / 2, m.size.z))
        fx = hi.x + 4.5
        figure(sc, (fx if view != "rear" else -fx, -m.size.y / 2 - 3 if view in ("front", "three-quarter") else 0, 0))
        c = (lo + hi) / 2 * S
        rad = (hi - lo).length / 2 * S
        frame(co, c, d, rad * 3.0 + 3.0, 50)
        render(sc, Path(outdir) / "modules" / m.id / f"{view}.png")
    return m


def build_all():
    return {e[1]: RR.build_module(e) for e in RR.MODULES}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    outdir = Path(argv[0]).resolve()
    what = argv[1:] or ["modules", "mountain", "volcano"]
    if "modules" in what:
        keys = [a for a in what[what.index("modules") + 1:] if a not in ("mountain", "volcano", "lava", "tiers", "selftest", "slice", "slice-selftest", "slice-edges", "ridge", "ridge-test")]
        for e in RR.MODULES:
            if not keys or e[1] in keys:
                render_module(e[1], outdir)
                print("RENDERED", e[1])
    if any(w in what for w in ("mountain", "volcano", "lava", "tiers", "selftest", "slice", "slice-selftest", "slice-edges", "ridge", "ridge-test")):
        import robelior_rock_scenes as SC
        if "mountain" in what:
            SC.mountain(outdir)
        if "selftest" in what:
            SC.walk_selftest(outdir)
        if "tiers" in what:
            SC.volcano_tiers(outdir)
        if "volcano" in what:
            SC.volcano(outdir)
        if "lava" in what:
            SC.lava(outdir)
        if "slice" in what:
            SC.volcano_slice(outdir)
        if "slice-edges" in what:
            SC.slice_edges(outdir)
        if "slice-selftest" in what:
            SC.slice_selftest(outdir)
        if "ridge" in what or "ridge-test" in what:
            import robelior_ridge_scenes as RS
            RS.ridge(outdir, render="ridge" in what)


if __name__ == "__main__":
    main()
