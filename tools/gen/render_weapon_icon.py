"""Render inventory icons for one weapon from its textured FBX and baked PBR maps.

Local files only: nothing is uploaded and nothing is wired to the game UI.

Run with Blender's bundled Python (headless, from the repo root):

    PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec \
      --python-exit-code 1 --python tools/gen/render_weapon_icon.py -- \
      --fbx assets/export/handoff/<id>/<id>-textured.fbx \
      --textures assets/export/textures/<id> --asset-id <id> [--spin 90] [--tilt 38]

Outputs go only to the git-ignored ``assets/previews/icons/<asset-id>/`` (this script
never touches ``assets/previews/<asset-id>/``):

- ``icon-<id>-1024.png``  RGBA, transparent background (rendered once)
- ``icon-<id>-256.png`` / ``-128.png`` / ``-64.png``  premultiplied box downsample of it
- ``preview-dark-1024.png``  RGB on a dark backdrop (review/acceptance preview)

The rig is fixed (three area lights, world colour/strength, Cycles CPU seed 7, 96 samples,
no denoise, AgX). The look was derived from a scratch prototype and approved by the owner
for the longsword v3. Quirks of that prototype are kept on purpose (rotation zeroed after
import, origin to bounds centre, matrix_basis based bbox fit): changing the maths changes
the pixels.
"""
import argparse
import math
import os
import re
import sys

import bpy
import numpy as np
from mathutils import Vector

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
ICONS_ROOT = os.path.join(REPO, "assets", "previews", "icons")
RENDER_SIZE = 1024
ICON_SIZES = (256, 128, 64)
ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--fbx", required=True, help="textured FBX (one mesh, no colour layer)")
    p.add_argument("--textures", required=True, help="dir with <id>_{color,normal,roughness,metalness}.png")
    p.add_argument("--asset-id", required=True, help="weapon asset id, e.g. eldoria-weapon-longsword-v3")
    p.add_argument("--spin", type=float, default=90.0, help="degrees about world Z (default 90)")
    p.add_argument("--tilt", type=float, default=38.0, help="degrees about world Y (default 38)")
    return p.parse_args(argv)


def confined_out_dir(asset_id):
    if not ID_RE.match(asset_id):
        raise SystemExit(f"bad asset id: {asset_id!r}")
    out = os.path.realpath(os.path.join(ICONS_ROOT, asset_id))
    root = os.path.realpath(ICONS_ROOT)
    if os.path.commonpath([out, root]) != root or out == root:
        raise SystemExit(f"output path escapes {root}: {out}")
    os.makedirs(out, exist_ok=True)
    return out


def build_scene(fbx, tex, asset_id, spin, tilt_deg):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=fbx)
    meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    if len(meshes) != 1:
        raise SystemExit(f"expected exactly one mesh in the FBX, found {len(meshes)}")
    ob = meshes[0]
    print("dims", tuple(ob.dimensions), "rot", tuple(ob.rotation_euler), "scale", tuple(ob.scale))

    # material from the four maps
    mat = bpy.data.materials.new("weapon")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    outn = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(bsdf.outputs[0], outn.inputs[0])

    def img(name, cs):
        path = os.path.join(tex, f"{asset_id}_{name}.png")
        if not os.path.isfile(path):
            raise SystemExit(f"missing texture {path}")
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(path)
        n.image.colorspace_settings.name = cs
        return n

    c = img("color", "sRGB")
    r = img("roughness", "Non-Color")
    m = img("metalness", "Non-Color")
    nrm = img("normal", "Non-Color")
    nt.links.new(c.outputs[0], bsdf.inputs["Base Color"])
    nt.links.new(r.outputs[0], bsdf.inputs["Roughness"])
    nt.links.new(m.outputs[0], bsdf.inputs["Metallic"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(nrm.outputs[0], nm.inputs["Color"])
    nt.links.new(nm.outputs[0], bsdf.inputs["Normal"])
    ob.data.materials.clear()
    ob.data.materials.append(mat)

    # orient (prototype quirks kept: zero the import rotation, spin about Z, origin to bounds centre)
    ob.rotation_mode = 'XYZ'
    bpy.context.view_layer.update()
    ob.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    ob.rotation_euler[2] += math.radians(spin)
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.origin_set(type='ORIGIN_GEOMETRY', center='BOUNDS')
    ob.location = (0, 0, 0)
    tilt = bpy.data.objects.new("tilt", None)
    bpy.context.scene.collection.objects.link(tilt)
    ob.parent = tilt
    tilt.rotation_euler = (0, math.radians(tilt_deg), 0)
    bpy.context.view_layer.update()

    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 96
    sc.cycles.device = 'CPU'
    sc.cycles.use_denoising = False
    sc.cycles.seed = 7
    sc.cycles.use_adaptive_sampling = True
    sc.cycles.adaptive_threshold = 0.01
    sc.render.resolution_x = sc.render.resolution_y = RENDER_SIZE
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = False
    vs = sc.view_settings
    vs.view_transform = 'AgX'
    vs.look = 'None'
    vs.exposure = 0.0
    vs.gamma = 1.0
    sc.render.dither_intensity = 1.0

    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.55, 0.65, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 1.3

    # dark backdrop plane (camera-hidden for the transparent render)
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 6, 0), rotation=(math.radians(90), 0, 0))
    bg = bpy.context.active_object
    bm = bpy.data.materials.new("bg")
    bm.use_nodes = True
    bm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.085, 0.07, 0.06, 1)
    bm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    bg.data.materials.append(bm)

    def light(name, loc, energy, color, size):
        l = bpy.data.lights.new(name, 'AREA')
        l.energy = energy
        l.color = color
        l.size = size
        o = bpy.data.objects.new(name, l)
        sc.collection.objects.link(o)
        o.location = loc
        dirv = Vector((0, 0, 0)) - Vector(loc)
        o.rotation_euler = dirv.to_track_quat('-Z', 'Y').to_euler()

    light("key", (-3, -4, 4), 450, (1.0, 0.88, 0.72), 3)
    light("fill", (4, -4, 1), 120, (0.7, 0.8, 1.0), 4)
    light("rim", (3, 3, 3), 300, (1.0, 0.85, 0.6), 2)

    cam = bpy.data.cameras.new("cam")
    cam.lens = 85
    co = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(co)
    sc.camera = co
    co.location = (0, -14, 0)
    co.rotation_euler = (math.radians(90), 0, 0)
    # fit (prototype maths kept as is)
    cs = [tilt.matrix_world @ ob.matrix_basis @ Vector(cc) for cc in ob.bound_box]
    ext = max(max(abs(cc.x) for cc in cs), max(abs(cc.z) for cc in cs))
    cam.lens = 36 * 14 / (ext * 2 * 1.15) * 1.0
    print("ext", ext)
    return sc, bg


def render_to(sc, path, rgba):
    sc.render.filepath = path
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA' if rgba else 'RGB'
    sc.render.image_settings.color_depth = '8'
    sc.render.film_transparent = rgba
    bpy.ops.render.render(write_still=True)


def load_rgba(path):
    im = bpy.data.images.load(path)
    w, h = im.size
    a = np.empty(w * h * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    a = a.reshape(h, w, 4)
    bpy.data.images.remove(im)
    return a


def downsample_premultiplied(a, size):
    """Box filter in premultiplied space; un-premultiply afterwards (no dark fringe)."""
    h = a.shape[0]
    f = h // size
    assert f * size == h
    pm = a.copy()
    pm[..., :3] *= pm[..., 3:4]
    small = pm.reshape(size, f, size, f, 4).mean(axis=(1, 3))
    al = small[..., 3:4]
    rgb = np.where(al > 0, small[..., :3] / np.maximum(al, 1e-8), 0.0)
    return np.concatenate([np.clip(rgb, 0, 1), al], axis=-1).astype(np.float32)


def save_rgba(arr, path):
    h, w = arr.shape[:2]
    im = bpy.data.images.new("tmp", w, h, alpha=True, float_buffer=False)
    im.colorspace_settings.name = 'Non-Color'  # values are already display-encoded: no conversion
    im.alpha_mode = 'STRAIGHT'
    im.pixels.foreach_set(arr.reshape(-1))
    im.filepath_raw = path
    im.file_format = 'PNG'
    im.save()
    bpy.data.images.remove(im)


def main():
    args = parse_args()
    fbx = os.path.abspath(args.fbx)
    tex = os.path.abspath(args.textures)
    if not os.path.isfile(fbx):
        raise SystemExit(f"missing FBX {fbx}")
    out_dir = confined_out_dir(args.asset_id)
    sc, bg = build_scene(fbx, tex, args.asset_id, args.spin, args.tilt)

    dark = os.path.join(out_dir, "preview-dark-1024.png")
    render_to(sc, dark, rgba=False)  # backdrop visible, opaque film

    bg.visible_camera = False  # still lights the scene, no longer seen by the camera
    full = os.path.join(out_dir, f"icon-{args.asset_id}-1024.png")
    render_to(sc, full, rgba=True)  # the one transparent render

    a = load_rgba(full)
    for size in ICON_SIZES:
        small = downsample_premultiplied(a, size)
        save_rgba(small, os.path.join(out_dir, f"icon-{args.asset_id}-{size}.png"))
    print("icons written to", out_dir)


main()
