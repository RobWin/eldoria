"""Export Eldoria kit meshes to FBX with material base colours as vertex colours.

Roblox's importer ignores material colours, so the colour is carried per corner.

Fix for the earlier scratchpad exporter: it converted the linear base colour to sRGB
itself and then wrote it into a BYTE_COLOR attribute. Blender encodes BYTE_COLOR to
sRGB again on export (colors_type='SRGB'), so every colour came out too light
(linear 0.2 exported as 0.7255 instead of 0.4845). Here the LINEAR base colour is
written straight into the BYTE_COLOR attribute and Blender does the single encoding.

Usage (headless, never saves the .blend):
  blender --background --factory-startup --disable-autoexec FILE.blend \
      --python tools/gen/export_vertex_colors.py -- [--textured] [--tangents] [--maps DIR] OUT_DIR [ROOT_NAME ...]
  blender --background --factory-startup --disable-autoexec \
      --python tools/gen/export_vertex_colors.py -- --self-test

Verified in Blender only (self-test round trip). How Roblox itself reads FBX vertex
colours is NOT verified yet; --textured exports UV + material without the colour layer (fur pilot), --tangents
writes tangent space (off by default, the defaults are unchanged); test with a swatch in Studio before re-importing kits.
"""

import sys
import tempfile
from pathlib import Path

import bpy

ATTR = "EldoriaBake"
DEFAULT = [0.8, 0.8, 0.8, 1.0]


def base_colour(mat):
    """Linear base colour of a material (Principled BSDF, else viewport colour)."""
    if mat is None:
        return list(DEFAULT)
    if mat.use_nodes and mat.node_tree:
        bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf:
            return list(bsdf.inputs["Base Color"].default_value)[:3] + [1.0]
    return list(mat.diffuse_color)[:3] + [1.0]


def bake(obj, keep_authored=False):
    """Return a temp mesh copy of obj carrying only the EldoriaBake colour attribute.

    keep_authored=True (opt-in) keeps the one authored BYTE_COLOR/CORNER layer of the mesh (linear values, per-corner
    gradients) instead of writing the flat material base colours; anything else than exactly one such layer is an error."""
    if keep_authored:
        found = [(a.data_type, a.domain) for a in obj.data.color_attributes]
        if found != [("BYTE_COLOR", "CORNER")]:
            raise ValueError(f"{obj.name}: keep_authored needs exactly one BYTE_COLOR/CORNER layer, found {found}")
    name = obj.name
    obj.name = name + "__src"  # free the name so the copy keeps it exactly
    tmp = obj.copy()
    tmp.data = obj.data.copy()
    tmp.name = name
    bpy.context.scene.collection.objects.link(tmp)
    me = tmp.data
    if keep_authored:
        me.color_attributes[0].name = ATTR
        return tmp
    for attr in list(me.color_attributes):
        me.color_attributes.remove(attr)
    ca = me.color_attributes.new(ATTR, "BYTE_COLOR", "CORNER")
    cols = [base_colour(s.material) for s in tmp.material_slots]
    data = []
    for poly in me.polygons:
        col = cols[poly.material_index] if poly.material_index < len(cols) else DEFAULT
        for _ in poly.loop_indices:
            data.extend(col)
    ca.data.foreach_set("color", data)  # linear in, Blender encodes once on export
    return tmp


def export(objs, path, bake_space_transform=False, tangents=False, keep_authored=False):
    """bake_space_transform=True bakes the axis conversion into the vertices (the FBX
    Model then carries no Lcl Rotation/Scaling); the default keeps the old behaviour.
    keep_authored=True exports the authored corner colours instead of flat material colours (see bake)."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temps = []
    originals = [(o, o.name) for o in objs]
    try:
        temps = [bake(o, keep_authored) for o in objs]
        bpy.ops.object.select_all(action="DESELECT")
        for t in temps:
            t.select_set(True)
        bpy.context.view_layer.objects.active = temps[0]
        bpy.ops.export_scene.fbx(
            filepath=str(path), use_selection=True, apply_unit_scale=True, global_scale=1.0,
            axis_forward="-Z", axis_up="Y", add_leaf_bones=False, object_types={"MESH"},
            path_mode="STRIP", embed_textures=False, use_mesh_modifiers=True, colors_type="SRGB",
            bake_space_transform=bake_space_transform, use_tspace=tangents,
        )
    finally:
        for t in temps:
            data = t.data
            bpy.data.objects.remove(t, do_unlink=True)
            bpy.data.meshes.remove(data)
        for o, name in originals:
            o.name = name


def export_textured(objs, path, bake_space_transform=False, tangents=False, maps_dir=None):
    """Textured path: the meshes keep their UVs and material and carry NO vertex-colour layer (colors_type NONE);
    the maps travel next to the FBX for Roblox SurfaceAppearance. tangents=True writes tangent space (opt-in)."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.fbx(
        filepath=str(path), use_selection=True, apply_unit_scale=True, global_scale=1.0,
        axis_forward="-Z", axis_up="Y", add_leaf_bones=False, object_types={"MESH"},
        path_mode="STRIP", embed_textures=False, use_mesh_modifiers=True, colors_type="NONE",
        bake_space_transform=bake_space_transform, use_tspace=tangents,
    )
    if maps_dir:  # deliver the maps next to the FBX (SurfaceAppearance slots); byte copies
        import shutil
        for png in sorted(Path(maps_dir).glob("*.png")):
            shutil.copyfile(png, path.parent / png.name)


def export_roots(out_dir, only, textured=False, tangents=False, maps_dir=None):
    out = Path(out_dir)
    for root in [o for o in bpy.data.objects if o.name.startswith("ROOT | ")]:
        name = root.name.split(" | ", 1)[1]
        if only and name not in only:
            continue
        meshes = [c for c in root.children if c.type == "MESH"]
        if not meshes:
            continue
        prev = root.location.copy()
        root.location = (0, 0, 0)
        bpy.context.view_layer.update()
        try:
            if textured:
                export_textured(meshes, out / f"{name}.fbx", tangents=tangents, maps_dir=maps_dir)
            else:
                export(meshes, out / f"{name}.fbx", tangents=tangents)
        finally:
            root.location = prev
        print("EXPORTED", name, len(meshes))


def self_test():
    """Linear 0.2 must survive export -> import as 0.2 (single encoding, not 0.7255 twice)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.mesh.primitive_cube_add()
    cube = bpy.context.active_object
    mat = bpy.data.materials.new("t")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.2, 0.2, 0.2, 1)
    cube.data.materials.append(mat)
    with tempfile.TemporaryDirectory() as d:
        fbx = Path(d) / "t.fbx"
        export([cube], fbx)
        assert cube.name == "Cube", cube.name
        for o in list(bpy.data.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        bpy.ops.import_scene.fbx(filepath=str(fbx), colors_type="SRGB")
    imported = next(o for o in bpy.data.objects if o.type == "MESH")
    if imported.name != "Cube":
        print("SELFTEST FAIL name", imported.name)
        sys.exit(1)
    mesh = imported.data
    vals = [c.color[0] for c in mesh.color_attributes[0].data]
    worst = max(abs(v - 0.2) for v in vals)
    print("SELFTEST first", vals[0], "worst deviation from 0.2:", worst)
    if worst > 0.01:
        print("SELFTEST FAIL")
        sys.exit(1)
    print("SELFTEST OK")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if args[:1] == ["--self-test"]:
        self_test()
    elif args:
        maps = None
        if "--maps" in args:
            i = args.index("--maps")
            maps = args[i + 1]
            args = args[:i] + args[i + 2:]
        flags = {a for a in args if a.startswith("--")}
        pos = [a for a in args if not a.startswith("--")]
        export_roots(pos[0], set(pos[1:]), textured="--textured" in flags, tangents="--tangents" in flags,
                     maps_dir=maps)
    else:
        sys.exit("usage: -- OUT_DIR [ROOT_NAME ...] | --self-test")
