"""Export every asset collection of the Eldoria environment library as one FBX.

Run with Blender's bundled Python on a copy or the tracked source, never inside
an untrusted file:

  blender --background --factory-startup --disable-autoexec \
    assets/source/eldoria-environment-library.blend \
    --python tools/export-roblox-fbx.py -- <output-dir> [<library-collection>] [<root-prefixes>]

Arguments after "--":
  <output-dir>          required; created if missing.
  <library-collection>  optional; name of the collection whose child collections
                        are the assets. Default "Eldoria | Umweltbibliothek"
                        (v1 and v2 libraries both use it).
  <root-prefixes>       optional; comma-separated name prefixes of the per-asset
                        root empty. Default "ROOT | ". The first matching object
                        in each asset collection is the root.

With only <output-dir> the behaviour is unchanged from the original script.
Adapted from the author's Eldoria-Roblox-Export.py. Each ROOT is moved to the
origin for the export and restored afterwards, so the .blend is never saved.
In Roblox Studio's importer set Mesh Scale Unit = Meter.
"""
import re
import sys
from pathlib import Path

import bpy

DEFAULT_LIBRARY = "Eldoria | Umweltbibliothek"
DEFAULT_ROOT_PREFIXES = ("ROOT | ",)

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if not 1 <= len(argv) <= 3:
    raise SystemExit("usage: ... --python tools/export-roblox-fbx.py -- <output-dir> "
                     "[<library-collection>] [<root-prefix>[,<root-prefix>...]]")
out_dir = Path(argv[0]).resolve()
library_name = argv[1] if len(argv) > 1 and argv[1] else DEFAULT_LIBRARY
root_prefixes = tuple(p for p in argv[2].split(",") if p) if len(argv) > 2 else DEFAULT_ROOT_PREFIXES
if not root_prefixes:
    raise SystemExit("root prefix list is empty")
library = bpy.data.collections.get(library_name)
if library is None:
    raise SystemExit(f"Collection '{library_name}' not found")
out_dir.mkdir(parents=True, exist_ok=True)


def include_in_view_layer(layer_collection):
    # Library collections may be excluded from the view layer; objects in them cannot be selected.
    layer_collection.exclude = False
    layer_collection.hide_viewport = False
    for child in layer_collection.children:
        include_in_view_layer(child)


def find_layer_collection(layer_collection, name):
    if layer_collection.name == name:
        return layer_collection
    for child in layer_collection.children:
        found = find_layer_collection(child, name)
        if found:
            return found
    return None


library_layer = find_layer_collection(bpy.context.view_layer.layer_collection, library.name)
if library_layer is None:
    # Not linked to the active scene: link it in memory only (the file is never saved).
    bpy.context.scene.collection.children.link(library)
    library_layer = find_layer_collection(bpy.context.view_layer.layer_collection, library.name)
if library_layer is None:
    raise SystemExit("Could not make the library collection visible in the view layer")
include_in_view_layer(library_layer)

exported = []
for asset in library.children:
    roots = [o for o in asset.objects if o.name.startswith(root_prefixes)]
    if not roots:
        continue
    root = roots[0]
    previous = root.location.copy()
    try:
        root.location = (0, 0, 0)
        bpy.ops.object.select_all(action="DESELECT")
        for obj in asset.objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = root
        name = re.sub(r"[^A-Za-z0-9_-]+", "_", asset.name.split(" | ", 1)[-1]).strip("_")
        dest = out_dir / f"{name}.fbx"
        result = bpy.ops.export_scene.fbx(
            filepath=str(dest), use_selection=True, apply_unit_scale=True,
            global_scale=1.0, axis_forward="-Z", axis_up="Y", add_leaf_bones=False,
            object_types={"EMPTY", "MESH"}, path_mode="STRIP", embed_textures=False)
        if "FINISHED" not in result or not dest.exists():
            raise SystemExit(f"FBX export failed: {asset.name}")
        exported.append(dest.name)
    finally:
        root.location = previous
print(f"EXPORTED {len(exported)} FBX files to {out_dir}")
