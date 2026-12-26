"""Renders of the Crown townhouse (reads assets/source/env-crown-townhouse-*.blend and a few existing furniture modules, writes only images).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_kit_preview.py -- \
      [--views crop,front,side,rear,threequarter,top,closeup] [--debug-back] [--flat] [--out DIR] [--samples 32] [--res 1284x764] [--open-door]
  blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_kit_preview.py -- \
      --compare A.png B.png OUT.png            (two images side by side, same height)

The crown materials are white and carry the colour in the vertex attribute Col (sRGB): the preview wires an Attribute node through a
gamma node into the base colour, like a viewer that honours COLOR_0 would. Furniture comes from the existing env-surprise-hum-*
modules; the plan is tools/gen/crown_kit_layout.py. `top` is a cutaway: everything above z = 12 is cut away from copies of the shell.
"""
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_kit_layout as LY  # noqa: E402
import town_kit_preview as P  # noqa: E402

REPO = P.REPO
V = Vector
IDS = ["env-crown-townhouse-shell", "env-crown-townhouse-roof", "env-crown-townhouse-props", "env-crown-townhouse-door"]
HUM = "env-surprise-hum-"
OUT = REPO / "assets/previews/crown-townhouse-assembly"


def patch_colour_materials(cols, debug_back=False, flat=False):
    seen = set()
    for c in cols.values():
        for o in c.objects:
            for sl in o.material_slots:
                m = sl.material
                if m is None or m.name in seen:
                    continue
                seen.add(m.name)
                if m.name.startswith("Crown | flat"):
                    nt = m.node_tree
                    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
                    at = nt.nodes.new("ShaderNodeAttribute")
                    at.attribute_name = "Col"
                    gm = nt.nodes.new("ShaderNodeGamma")
                    gm.inputs["Gamma"].default_value = 2.2
                    nt.links.new(at.outputs["Color"], gm.inputs["Color"])
                    nt.links.new(gm.outputs["Color"], b.inputs["Base Color"])
                    b.inputs["Roughness"].default_value = 0.78
                    if flat:                                        # unlit colour: separates geometry faults from lighting artefacts
                        nt.links.new(gm.outputs["Color"], b.inputs["Emission Color"])
                        b.inputs["Emission Strength"].default_value = 1.0
                    if debug_back:                                  # backfaces magenta: finds inverted faces and holes
                        geo = nt.nodes.new("ShaderNodeNewGeometry")
                        mx = nt.nodes.new("ShaderNodeMix")
                        mx.data_type = "RGBA"
                        mx.inputs[7].default_value = (1, 0, 1, 1)
                        nt.links.new(geo.outputs["Backfacing"], mx.inputs["Factor"])
                        nt.links.new(gm.outputs["Color"], mx.inputs[6])
                        nt.links.new(mx.outputs["Result"], b.inputs["Base Color"])
                elif m.name.endswith("_Neon"):
                    for n in m.node_tree.nodes:
                        if n.type == "BSDF_PRINCIPLED":
                            n.inputs["Emission Strength"].default_value = 4.5


def sky_world(sc, sun_az=-35, sun_el=36, energy=4.2):
    w = bpy.data.worlds.new("sky")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    mr = nt.nodes.new("ShaderNodeMapRange")
    cr = nt.nodes.new("ShaderNodeValToRGB")
    bg = nt.nodes.new("ShaderNodeBackground")
    out = nt.nodes.new("ShaderNodeOutputWorld")
    nt.links.new(tc.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
    mr.inputs["From Min"].default_value, mr.inputs["From Max"].default_value = 0.0, 0.7
    nt.links.new(mr.outputs["Result"], cr.inputs["Fac"])
    cr.color_ramp.elements[0].color = (0.30, 0.52, 0.95, 1)
    cr.color_ramp.elements[1].color = (0.04, 0.14, 0.70, 1)
    nt.links.new(cr.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 1.25
    nt.links.new(bg.outputs[0], out.inputs[0])
    for rot, e, col, ang in (((90 - sun_el, 0, sun_az), energy, (1.0, 0.76, 0.46), 2.5), ((70, 0, sun_az + 180), 0.9, (0.72, 0.78, 1.0), 25)):
        d = bpy.data.lights.new("sun", "SUN")
        d.energy, d.color, d.angle = e, col, math.radians(ang)
        o = bpy.data.objects.new("sun", d)
        o.rotation_euler = [math.radians(r) for r in rot]
        sc.collection.objects.link(o)
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 5
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.exposure = -0.1


def tree(x, y, h, rng):
    trunk = P.flat("trunk", (0.2, 0.12, 0.07, 1), 1.0)
    leaf = P.flat("tree leaf", (0.16, 0.38, 0.06, 1), 0.9)
    leaf2 = P.flat("tree leaf2", (0.30, 0.52, 0.10, 1), 0.9)
    objs = []
    bpy.ops.mesh.primitive_cylinder_add(radius=h * 0.07, depth=h * 0.6, location=(x, y, h * 0.3), vertices=10)
    bpy.context.object.data.materials.append(trunk)
    objs.append(bpy.context.object)
    for k in range(7):
        r = h * rng.uniform(0.22, 0.34)
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=r, location=(x + rng.uniform(-0.3, 0.3) * h, y + rng.uniform(-0.3, 0.3) * h, h * rng.uniform(0.62, 0.98)))
        o = bpy.context.object
        o.data.materials.append(leaf if k % 2 else leaf2)
        o.data.shade_smooth()
        objs.append(o)
    return objs


def cobble_material():
    """Procedural cobbles: Voronoi cells with dark joints, warm grey, a little random tint per stone."""
    m = bpy.data.materials.new("cobbles")
    m.use_nodes = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    ve = nt.nodes.new("ShaderNodeTexVoronoi")
    ve.feature = "DISTANCE_TO_EDGE"
    ve.inputs["Scale"].default_value = 0.42
    vc = nt.nodes.new("ShaderNodeTexVoronoi")
    vc.inputs["Scale"].default_value = 0.42
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[0].color = 0.02, (0.10, 0.09, 0.08, 1)
    ramp.color_ramp.elements[1].position, ramp.color_ramp.elements[1].color = 0.09, (0.62, 0.55, 0.45, 1)
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    tint = nt.nodes.new("ShaderNodeMix")
    tint.data_type = "RGBA"
    tint.inputs["Factor"].default_value = 0.1
    tint.inputs[6].default_value = (1, 1, 1, 1)
    for n in (ve, vc):
        nt.links.new(tc.outputs["Object"], n.inputs["Vector"])
    nt.links.new(ve.outputs["Distance"], ramp.inputs["Fac"])
    nt.links.new(vc.outputs["Color"], tint.inputs[7])
    nt.links.new(ramp.outputs["Color"], mix.inputs[6])
    nt.links.new(tint.outputs["Result"], mix.inputs[7])
    nt.links.new(mix.outputs["Result"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.95
    return m


def blocks_view(cam, tgt, x, y, h):
    """True if a tree at (x, y) of height h stands between the camera and the target (in plan, with a margin)."""
    cx, cy, tx, ty = cam.x, cam.y, tgt.x, tgt.y
    dx, dy = tx - cx, ty - cy
    u = ((x - cx) * dx + (y - cy) * dy) / (dx * dx + dy * dy)
    px, py = cx + u * dx, cy + u * dy
    return -0.05 < u < 1.0 and math.hypot(x - px, y - py) < h * 0.55 + 14


def furnish(cols):
    for items, ids in ((LY.MAIN_ITEMS, None), (LY.WING_ITEMS, None)):
        for name, x, y, yaw, k, _ in items:
            P.instance(cols, HUM + name, P.Tr(x, y, LY.FLOOR) @ P.Rz(yaw) @ Matrix.Scale(k, 4))


def cut_copy(cols, shell_id, zcut):
    """Instances cannot be bisected: link copies of the shell meshes with the part above zcut removed."""
    out = []
    for o in cols[shell_id].objects:
        if o.type != "MESH":
            continue
        me = o.data.copy()
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), plane_co=(0, 0, zcut), plane_no=(0, 0, 1), clear_outer=True)
        bm.to_mesh(me)
        bm.free()
        n = bpy.data.objects.new(o.name + ".cut", me)
        n.matrix_world = o.matrix_world
        bpy.context.scene.collection.objects.link(n)
        out.append(n)
    return out


def view_cam(az, el, dist, target, lens):
    a, e = math.radians(az), math.radians(el)
    t = V(target)
    return t + V((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))) * dist, t, lens


VIEWS = {
    # the design-sheet view: gable front, right side visible, low camera
    "crop": dict(az=40, el=0.6, dist=90, target=(-3.0, 1, 21.5), lens=32),
    "wingjoin": dict(az=-25, el=22, dist=60, target=(-22, -12, 20), lens=60),
    "closeup": dict(az=-20, el=3, dist=60, target=(-3, -19, 20.5), lens=70),
    "front": dict(az=0, el=6, dist=125, target=(-2, 0, 17), lens=34),
    "side": dict(az=90, el=6, dist=125, target=(-2, 0, 17), lens=34),
    "rear": dict(az=180, el=7, dist=125, target=(-2, 0, 17), lens=34),
    "threequarter": dict(az=-38, el=14, dist=125, target=(-2, 0, 15), lens=32),
    "top": dict(az=0, el=89, dist=100, target=(-4, -3, 7), lens=42),
}


def compare(a, b, out):
    import numpy as np
    ia, ib = bpy.data.images.load(a), bpy.data.images.load(b)
    h = min(ia.size[1], ib.size[1])
    arrs = []
    for im in (ia, ib):
        w0, h0 = im.size
        if h0 != h:
            im.scale(int(w0 * h / h0), h)
        w0, h0 = im.size
        arrs.append(np.array(im.pixels[:]).reshape(h0, w0, 4))
    gap = np.ones((h, 8, 4), dtype=np.float32)
    img = np.concatenate([arrs[0], gap, arrs[1]], axis=1)
    o = bpy.data.images.new("cmp", img.shape[1], img.shape[0], alpha=False)
    o.pixels = img.flatten().tolist()
    o.filepath_raw = out
    o.file_format = "PNG"
    o.save()
    print("COMPARE", out)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(name, default):
        return argv[argv.index(name) + 1] if name in argv else default
    if "--compare" in argv:
        i = argv.index("--compare")
        compare(argv[i + 1], argv[i + 2], argv[i + 3])
        return
    out = Path(opt("--out", str(OUT)))
    out.mkdir(parents=True, exist_ok=True)
    res = tuple(int(v) for v in opt("--res", "1284x764").split("x"))
    sc = P.setup()
    cols = P.load(IDS + [HUM + n for n in ("cottage-bed", "cottage-hearth", "cottage-shelf", "cottage-table", "crate-stack")])
    for im in bpy.data.images:                       # furniture modules of other kits: find their sheets in any texture folder
        if im.source == "FILE" and not Path(bpy.path.abspath(im.filepath)).exists():
            hit = next(iter((REPO / "assets/textures").glob(f"*/{Path(im.filepath).name}")), None)
            if hit:
                im.filepath = str(hit)
                im.reload()
    patch_colour_materials(cols, "--debug-back" in argv, "--flat" in argv)
    views = opt("--views", "crop,front,side,rear,threequarter,top").split(",")
    top_only = views == ["top"]
    door_m = P.Tr(LY.DOOR["hinge_x"], -LY.D / 2 + LY.TW / 2, LY.FLOOR)
    if "--open-door" in argv or top_only:
        door_m = door_m @ P.Rz(90)
    # one scene per kind of view: the cutaway needs different geometry, so render the normal views first, then swap
    rng = random.Random(4)
    P.plane(190, -0.02, cobble_material())
    grass = P.flat("grass", (0.2, 0.36, 0.08, 1), 1.0)
    P.plane(1400, -0.05, grass)
    sky_world(sc)
    normal = [v for v in views if v != "top"]
    objs = []
    if normal:
        for i in IDS[:3]:
            objs.append(P.instance(cols, i, Matrix.Identity(4)))
        objs.append(P.instance(cols, IDS[3], door_m))
        trees = [(x, y, h * 0.6, tree(x, y, h * 0.6, rng)) for x, y, h in ((-58, 6, 74), (50, 14, 84), (-20, 62, 70), (22, 66, 70), (-96, -10, 60), (92, -4, 70),
                                                                          (-70, -60, 70), (70, -70, 70), (0, -110, 60), (-110, 40, 70), (110, 36, 70))]
        P.figure((30, -30, 0.0), 20, 1.0)
        zr = LY.UP1 + (LY.W / 2 + 0.3) * math.tan(math.radians(LY.PITCH_MAIN))
        white = P.flat("smoke", (0.95, 0.95, 0.95, 1), 1.0)
        for k, (dx, dy, dz, r) in enumerate(((0, 0, 0, 1.6), (0.8, 0.4, 3.2, 2.1), (2.2, 0.9, 6.3, 2.6), (4.2, 1.5, 9.8, 3.0))):
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=r, location=(dx, LY.D / 2 - 7.0 + dy, zr + 11.5 + dz))
            bpy.context.object.data.materials.append(white)
            bpy.context.object.data.shade_smooth()
        furnish(cols)
        for v in normal:
            cfg = VIEWS[v]
            a, b, lens = view_cam(cfg["az"], cfg["el"], cfg["dist"], cfg["target"], cfg["lens"])
            for x, y, h, objs_ in trees:                              # no tree may stand between the camera and the house
                for o in objs_:
                    o.hide_render = blocks_view(a, b, x, y, h)
            P.shoot(sc, v, a, b, lens, res, out / f"crown-{v}.png", int(opt("--samples", "32")))
    if "top" in views:
        for o in objs:
            bpy.data.objects.remove(o)
        cut_copy(cols, IDS[0], 12.0)
        P.instance(cols, IDS[3], door_m)
        for items in (LY.MAIN_ITEMS, LY.WING_ITEMS):
            for name, x, y, yaw, k, _ in items:
                P.instance(cols, HUM + name, P.Tr(x, y, LY.FLOOR) @ P.Rz(yaw) @ Matrix.Scale(k, 4))
        P.figure((0, -9, LY.FLOOR), 0, 1.0)
        P.figure((-15, -1.5, LY.FLOOR), 90, 1.0)
        cfg = VIEWS["top"]
        a, b, lens = view_cam(cfg["az"], cfg["el"], cfg["dist"], cfg["target"], cfg["lens"])
        P.shoot(sc, "top", a, b, lens, res, out / "crown-top.png", int(opt("--samples", "32")))


if __name__ == "__main__":
    main()
