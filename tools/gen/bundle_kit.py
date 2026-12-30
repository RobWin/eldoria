"""Merge the architecture kits into a few upload bundles (Blender headless).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/bundle_kit.py -- [--verify] [--out DIR] [--manifest FILE]

Source: assets/export/<id>.glb of env-sharedkit-*, env-elfkit-*, env-dwarfkit-* and env-peak-* (visual meshes only).
Output: eldoria-kit-<kit>-<n>.glb and eldoria-kit-test.glb in DIR (default ~/Documents/EldoriaUpload), plus the
manifest tools/studio/vr_kit_manifest.luau. Existing bundles are never overwritten: the script stops instead.
Mode --house (wave 3): the 16 env-dwarfhouse-* ids -> eldoria-kit-dwarfhouse-1.glb and tools/studio/vr_kit_manifest_house.luau;
needs a fresh --out, refuses the old folder and old manifests, cannot be combined with --select.
Mode --wood (wave 4): the 23 env-woodhouse-* ids -> eldoria-kit-woodhouse-<n>.glb and tools/studio/vr_kit_manifest_wood.luau; same rules
as --house (fresh --out, no old manifest, no other mode).
Mode --orc (wave 5): the 14 env-orchouse-* ids -> eldoria-kit-orchouse-<n>.glb and tools/studio/vr_kit_manifest_orc.luau.
Mode --furniture (wave 5): the 20 env-furniture-<race>-<piece> ids -> eldoria-kit-furniture-<n>.glb and
tools/studio/vr_kit_manifest_furniture.luau. Their nodes are Body and Leaf*: FURNITURE_NODES maps them to part names, any other name stops
the script. A leaf row also holds hinge = the leaf origin in module space (hinge in the bundle = pivot + hinge) and motion = "rotate" or
"slide"; axis, sign, angle and slide distance: tools/studio/vr_furniture_data.luau. Both modes need an --out folder below
~/Documents/EldoriaUpload without bundles and stop when a trim sheet has no ids.
Mode --toydwarf (wave 6): the 31 env-toydwarf-* ids of commit 1f0728bd -> eldoria-kit-toydwarf-1.glb and
tools/studio/vr_kit_manifest_toydwarf.luau; same rules as --house. No trim sheets: the look is COLOR_0 on a white material. Node names are
<id>[_door-l|_door-r|_Trim|_Neon]; the last one becomes the part name ...__neon. It KEEPS its vertex colours (manifest neon = false, the
source has no emission); tools/studio/vr_toydwarf.luau sets Material Neon from the name.
Mode --toydwarf3 (wave 6b): only env-toydwarf-parapet-straight, -parapet-corner, -lamp-post, -brazier, -face-relief ->
eldoria-kit-toydwarf3-1.glb and tools/studio/vr_kit_manifest_toydwarf3.luau; same rules as --toydwarf (fresh --out below
~/Documents/EldoriaUpload, never the root). --toydwarf and --toydwarf3 refuse each other's manifest.
--verify only re-imports the bundles named in the manifest and compares them with the manifest and the sources.

Every mesh is laid out on its own grid cell (also the parts of one module), with identity node transforms. To
rebuild a module, move each mesh by minus its own pivot. Textures are stripped, UVs and vertex colours kept.
Only leaf meshes are double-sided (docs/ELF-KIT.md); the source GLBs flag every material as double-sided.
"""
import argparse
import json
import math
import re
import struct
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

ROOT = Path(__file__).resolve().parents[2]
KITS = {
    "elf": ("env-sharedkit-", "env-elfkit-"),
    "dwarf": ("env-dwarfkit-",),
    "peak": ("env-peak-",),
}
# Wave 2 selector mode (--select): explicit ids, exact stem equality, no prefix matching.
SELECT = {
    "town": (
        "env-townkit-banner-pole-blue", "env-townkit-banner-pole-red", "env-townkit-banner-wall-blue",
        "env-townkit-banner-wall-red", "env-townkit-bollard", "env-townkit-bunting", "env-townkit-clock-tower-base",
        "env-townkit-clock-tower-clock", "env-townkit-clock-tower-shaft", "env-townkit-clock-tower-spire",
        "env-townkit-fountain", "env-townkit-handcart", "env-townkit-house-ground-l", "env-townkit-house-ground-m",
        "env-townkit-house-ground-s", "env-townkit-house-roof-l", "env-townkit-house-roof-m",
        "env-townkit-house-roof-s", "env-townkit-house-upper-l", "env-townkit-house-upper-m",
        "env-townkit-house-upper-s", "env-townkit-ladder", "env-townkit-lamp-post", "env-townkit-low-wall",
        "env-townkit-paving-tile", "env-townkit-pier-deck", "env-townkit-pile", "env-townkit-sign-hanging",
        "env-townkit-stall-cloth", "env-townkit-stall-produce", "env-townkit-stilt-platform",
    ),
    "fort": (
        "env-ashlands-fortress-corner-tower", "env-ashlands-fortress-gatehouse-broken",
        "env-ashlands-fortress-gatehouse", "env-ashlands-fortress-palisade-corner",
        "env-ashlands-fortress-palisade-end", "env-ashlands-fortress-spike-row", "env-ashlands-fortress-wall-broken",
        "env-ashlands-fortress-wall-stair", "env-ashlands-fortress-wall",
    ),
    "mark": (
        "env-markkit-cliff-niche", "env-markkit-plinth-a", "env-markkit-plinth-b", "env-markkit-warden-shield-body",
        "env-markkit-warden-shield-head", "env-markkit-warden-shield-robe", "env-markkit-warden-shield-shield",
        "env-markkit-warden-spear-body", "env-markkit-warden-spear-head", "env-markkit-warden-spear-lantern",
        "env-markkit-warden-spear-robe", "env-markkit-warden-spear-spear",
    ),
}
# Wave 3 house mode (--house): the 16 dwarf house modules, explicit ids, one bundle. Not part of KITS or SELECT.
HOUSE = {
    "dwarfhouse": (
        "env-dwarfhouse-craft-portal",
        "env-dwarfhouse-door-leaf",
        "env-dwarfhouse-gallery-ledge",
        "env-dwarfhouse-house-facade-court",
        "env-dwarfhouse-house-facade-nave",
        "env-dwarfhouse-house-tier2-court",
        "env-dwarfhouse-house-tier2-nave",
        "env-dwarfhouse-house-tier3",
        "env-dwarfhouse-rock-outcrop",
        "env-dwarfhouse-rockwall-a",
        "env-dwarfhouse-rockwall-b",
        "env-dwarfhouse-rockwall-c",
        "env-dwarfhouse-rockwall-calm",
        "env-dwarfhouse-rockwall-door-frame",
        "env-dwarfhouse-stair-run",
        "env-dwarfhouse-terrace-parapet",
    ),
}
# Wave 4 wood mode (--wood): six wooden houses, their door and shutter leaves, hay props (tools/gen/wood_house_kit.py).
WOOD = {
    "woodhouse": (
        "env-woodhouse-barn-leaf-l", "env-woodhouse-barn-leaf-r", "env-woodhouse-door-raw", "env-woodhouse-door-weath",
        "env-woodhouse-flap-raw", "env-woodhouse-flap-weath", "env-woodhouse-hay-bale", "env-woodhouse-hay-bales",
        "env-woodhouse-hay-cart", "env-woodhouse-haystack", "env-woodhouse-house-a", "env-woodhouse-house-b",
        "env-woodhouse-house-c", "env-woodhouse-house-d", "env-woodhouse-house-e", "env-woodhouse-house-f",
        "env-woodhouse-shutter-raw-l", "env-woodhouse-shutter-raw-r", "env-woodhouse-shutter-red-l",
        "env-woodhouse-shutter-red-r", "env-woodhouse-stable-lower", "env-woodhouse-stable-upper",
        "env-woodhouse-straw-patch",
    ),
}
# Wave 5 orc mode (--orc): orc buildings with their door and gate leaves (tools/gen/orc_house_kit.py).
ORC = {
    "orchouse": (
        "env-orchouse-chief-hall", "env-orchouse-door-hide", "env-orchouse-door-iron", "env-orchouse-door-l",
        "env-orchouse-door-r", "env-orchouse-gate-leaf-l", "env-orchouse-gate-leaf-r", "env-orchouse-hut-ribs",
        "env-orchouse-hut-scrap", "env-orchouse-hut-steep", "env-orchouse-long-hut", "env-orchouse-loot-hut",
        "env-orchouse-palisade-gate", "env-orchouse-watchtower",
    ),
}
# Wave 5 furniture mode (--furniture): five openable containers per race (tools/gen/furniture_kit.py).
FURNITURE_PREFIX = "env-furniture-"
FURNITURE = {
    "furniture": tuple(
        f"{FURNITURE_PREFIX}{race}-{piece}" for race in ("dwarf", "elf", "human", "orc")
        for piece in ("barrel", "chest", "crate", "cupboard", "drawers")
    ),
}
# Wave 6 toy dwarf mode (--toydwarf): the landscape kit of tools/gen/toy_dwarf_landscape.py as of commit 1f0728bd.
TOYDWARF_PREFIX = "env-toydwarf-"
TOYDWARF = {
    "toydwarf": tuple(TOYDWARF_PREFIX + name for name in (
        "cliff-cap-snow", "cliff-corner-in", "cliff-corner-out", "cliff-end-l", "cliff-end-r", "cliff-hall-gate", "cliff-mine-gate",
        "cliff-rune", "cliff-wall-a", "cliff-wall-b", "cliff-wall-c", "cliff-window", "crane", "ore-cart", "ore-crystal-amber",
        "ore-crystal-blue", "ore-gold", "ore-iron", "rail-curve", "rail-straight", "rock-snow-large", "rock-snow-small", "snow-mound",
        "stairs-carved", "stairs-landing", "tile-paving", "tile-rock", "tile-snow", "viaduct-end", "viaduct-pier", "viaduct-span",
    )),
}
TOYDWARF3 = {
    "toydwarf3": tuple(TOYDWARF_PREFIX + name for name in (
        "parapet-straight", "parapet-corner", "lamp-post", "brazier", "face-relief",
    )),
}
TOYDWARF_NODES = {"": "body", "_Trim": "trim", "_Neon": "neon", "_door-l": "door l", "_door-r": "door r"}
# Node name in the GLB -> (part name after " | MOD ", motion of the leaf).
FURNITURE_NODES = {
    "Body": ("body", None),
    "LeafLid": ("leaf lid", "rotate"), "LeafLeft": ("leaf left", "rotate"), "LeafRight": ("leaf right", "rotate"),
    "LeafLow": ("leaf low", "slide"), "LeafMiddle": ("leaf middle", "slide"), "LeafTop": ("leaf top", "slide"),
    "LeafTray": ("leaf tray", "slide"),
}
SELECT_MODE = False
OLD_MANIFEST = ROOT / "tools/studio/vr_kit_manifest.luau"
OLD_MANIFEST2 = ROOT / "tools/studio/vr_kit_manifest2.luau"
HOUSE_MANIFEST = ROOT / "tools/studio/vr_kit_manifest_house.luau"
WOOD_MANIFEST = ROOT / "tools/studio/vr_kit_manifest_wood.luau"
ORC_MANIFEST = ROOT / "tools/studio/vr_kit_manifest_orc.luau"
FURNITURE_MANIFEST = ROOT / "tools/studio/vr_kit_manifest_furniture.luau"
TOYDWARF_MANIFEST = ROOT / "tools/studio/vr_kit_manifest_toydwarf.luau"
TOYDWARF3_MANIFEST = ROOT / "tools/studio/vr_kit_manifest_toydwarf3.luau"
MAX_BYTES, SPLIT_BYTES = 20_000_000, 17_000_000
MAX_MESHES, MARKERS, MAX_STUDS = 250, 4, 2048
LEAF = re.compile(r"^(leaves|strands|foliage)")
DOUBLE = " (double-sided)"                               # material name suffix, so that the two variants stay apart
# Marker leg lengths (Blender x, y, z) relative to the marker unit. Legs and distances between markers all differ,
# so axis swaps and mirroring can be told apart.
MARKER_SIZES = ((1.0, 0.7, 0.4), (0.5, 1.1, 0.8), (0.9, 0.3, 1.2), (0.6, 1.3, 0.35))
COORDINATES = (
    "glTF/Roblox axes: right-handed, Y up, 1 unit = 1 stud as authored. From Blender (x, y, z), Z up: (x, z, -y). "
    "Module front is Blender -Y = +Z here. Studio scale, yaw and mirroring are unverified: solve them with the markers."
)


def fail(message):
    raise SystemExit(f"bundle_kit: {message}")


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    bpy.context.view_layer.update()
    return sorted((o for o in bpy.data.objects if o not in before and o.type == "MESH"), key=lambda o: o.name)


def srgb(c):
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def coords(mesh):
    out = np.empty(len(mesh.vertices) * 3, dtype=np.float32)
    mesh.vertices.foreach_get("co", out)
    return out.reshape(-1, 3).astype(np.float64)


def bounds(mesh):
    co = coords(mesh)
    return co.min(axis=0), co.max(axis=0)


def triangles(mesh):
    return sum(len(p.vertices) - 2 for p in mesh.polygons)


def to_gltf(v):
    return (v[0], v[2], -v[1])


def size_gltf(v):
    return (v[0], v[2], v[1])


def principled(material):
    return next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")


def slug(text):
    return re.sub(r"[^a-z0-9]+", "_", text.lower()).strip("_")


def base_name(name):
    return re.sub(r"\.\d{3}$", "", name).removesuffix(DOUBLE)


def base_colors(path):
    """Mesh name -> base colour factor, read from the file: Blender's importer hides it behind vertex colours."""
    data = path.read_bytes()
    gltf = json.loads(data[20:20 + struct.unpack("<I", data[12:16])[0]])
    factors = [m["pbrMetallicRoughness"].get("baseColorFactor", [1, 1, 1, 1])[:3] for m in gltf["materials"]]
    return {m["name"]: factors[m["primitives"][0]["material"]] for m in gltf["meshes"]}


def furniture_node(module, node):
    """(part name, motion) of a furniture node; Blender numbers equal names of several files (Body.001)."""
    key = re.sub(r"\.\d{3}$", "", node)
    if key not in FURNITURE_NODES:
        fail(f"{module}: unknown furniture node {node}")
    return FURNITURE_NODES[key]


def furniture_leaf(module, obj):
    """Manifest fields of a furniture leaf ({} for the body): hinge = node translation in module space, glTF axes."""
    motion = furniture_node(module, obj.name)[1]
    hinge = obj.matrix_world.translation.copy()
    if any(abs(a - b) > 1e-6 for row, one in zip(obj.matrix_world.to_3x3(), Matrix.Identity(3)) for a, b in zip(row, one)):
        fail(f"{module}: node {obj.name} is rotated or scaled")
    if motion is None:
        if hinge.length > 1e-6:
            fail(f"{module}: node {obj.name} is not at the origin")
        return {}
    if hinge.length < 1e-6:
        fail(f"{module}: leaf {obj.name} has no hinge translation")
    return {"hinge": to_gltf(hinge), "motion": motion}


def mesh_name(module, node):
    if module.startswith(FURNITURE_PREFIX):
        node = f"{module} | MOD {furniture_node(module, node)[0]}"
    if module.startswith(TOYDWARF_PREFIX):
        key = re.sub(r"\.\d{3}$", "", node).removeprefix(module)
        if key not in TOYDWARF_NODES:
            fail(f"{module}: unknown toy dwarf node {node}")
        node = f"{module} | MOD {TOYDWARF_NODES[key]}"
    if " | MOD " not in node:
        fail(f"{module}: unexpected node name {node}")
    part = node.split(" | MOD ", 1)[1]
    if SELECT_MODE:                      # "cheek -1" and "cheek 1" must stay apart (wave 2 only: old names stay as they are)
        part = re.sub(r"(?<!\w)-(?=\d)", "neg ", part)
    return f"{slug(module.removeprefix('env-'))}__{slug(part)}"


def load_kit(prefixes, ids=None):
    """Import the visual GLBs; return part records with geometry in module space (pivot = origin).
    With ids: exactly those modules (collision and LOD files are never listed, so never loaded)."""
    if ids is None:
        files = sorted(p for p in (ROOT / "assets/export").glob("env-*.glb") if p.stem.startswith(prefixes))
        files = [p for p in files if not re.search(r"-(collision|lod\d*)$", p.stem, re.I)]
        sources = {p.stem for p in (ROOT / "assets/source").glob("env-*.blend") if p.stem.startswith(prefixes)}
        if {p.stem for p in files} != sources:
            fail(f"exports and sources differ: {sorted(sources ^ {p.stem for p in files})}")
    else:
        files = [ROOT / "assets/export" / f"{i}.glb" for i in sorted(ids)]
        lacking = [i for i in ids if not (ROOT / "assets/export" / f"{i}.glb").is_file()
                   or not (ROOT / "assets/source" / f"{i}.blend").is_file()]
        if lacking:
            fail(f"listed ids without export or .blend: {lacking}")
    parts = []
    for path in files:
        module = path.stem
        for obj in import_glb(path):
            mesh = obj.data
            if len(mesh.materials) != 1:
                fail(f"{module}: mesh {obj.name} has {len(mesh.materials)} materials")
            leaf = furniture_leaf(module, obj) if module.startswith(FURNITURE_PREFIX) else {}
            mesh.transform(obj.matrix_world)
            name = mesh_name(module, obj.name)
            source = mesh.materials[0]
            mat_name = base_name(source.name)
            neon = mat_name.endswith("_Neon")
            color = tuple(principled(source).inputs["Emission Color"].default_value[:3]) if neon else (1.0, 1.0, 1.0)
            if module.startswith(TOYDWARF_PREFIX) and mesh.color_attributes.active_color is None:
                fail(f"{name} has no vertex colours")
            lo, hi = bounds(mesh)
            if max(hi - lo) > MAX_STUDS:
                fail(f"{name} is larger than {MAX_STUDS} studs")
            parts.append({
                "name": name, "module": module, "mesh": mesh, "material": mat_name, "neon": neon, "linear": color,
                "vertexColor": not neon and mesh.color_attributes.active_color is not None,
                "sheet": mat_name if "trim sheet" in mat_name else None,
                "doubleSided": bool(LEAF.match(name.split("__")[1])), "lo": lo, "hi": hi, "triangles": triangles(mesh),
                "leaf": leaf,
            })
    names = [p["name"] for p in parts]
    if len(set(names)) != len(names):
        fail(f"names are not unique: {sorted({n for n in names if names.count(n) > 1})}")
    return parts


def split(parts):
    """Greedy split by module so that a module never spans two bundles."""
    modules = {}
    for p in parts:
        modules.setdefault(p["module"], []).append(p)
    bundles, size = [[]], 0
    for group in modules.values():
        cost = sum(len(p["mesh"].vertices) * 48 + p["triangles"] * 12 for p in group)
        if bundles[-1] and (size + cost > SPLIT_BYTES or len(bundles[-1]) + len(group) > MAX_MESHES - MARKERS):
            bundles.append([])
            size = 0
        bundles[-1] += group
        size += cost
    return bundles


def layout(parts):
    """Shelf-pack the bounding boxes on the ground (Blender z = 0). Returns the extent and the gap."""
    spans = [p["hi"] - p["lo"] for p in parts]
    gap = max(4.0, 0.02 * max(max(s[:2]) for s in spans))
    width = max(max(s[0] for s in spans), 1.2 * math.sqrt(sum((s[0] + gap) * (s[1] + gap) for s in spans)))
    x = y = row = right = 0.0
    for p, s in zip(parts, spans):
        if x > 0 and x + s[0] > width:
            x, y, row = 0.0, y + row + gap, 0.0
        p["offset"] = np.round(np.array((x, y, 0.0)) - p["lo"], 3)
        x, row = x + s[0] + gap, max(row, s[1])
        right = max(right, x - gap)
    return np.array((right, y + row, max(s[2] for s in spans))), gap


def make_material(name, linear, neon, double_sided):
    material = bpy.data.materials.new(name + DOUBLE if double_sided else name)
    material.use_nodes = True
    material.use_backface_culling = not double_sided
    shader = principled(material)
    shader.inputs["Base Color"].default_value = (*linear, 1)
    shader.inputs["Metallic"].default_value = 0
    shader.inputs["Roughness"].default_value = 0.8
    if neon:
        shader.inputs["Emission Color"].default_value = (*linear, 1)
        shader.inputs["Emission Strength"].default_value = 1
    return material


def make_markers(extent, gap):
    """Four right-angled tetrahedra (chiral, three different legs) outside the grid."""
    unit = max(4.0, 0.02 * max(extent))
    low = -(gap + 2 * unit)
    spots = (
        (low, low, 0.0),
        (extent[0] + gap + unit, low - 0.5 * unit, 0.0),
        (low - 1.5 * unit, extent[1] + gap + unit, 0.0),
        (low + 0.25 * unit, low - 2.5 * unit, 0.5 * max(extent) + unit),
    )
    markers = []
    for i, (spot, rel) in enumerate(zip(spots, MARKER_SIZES), 1):
        a, b, c = (unit * r for r in rel)
        mesh = bpy.data.meshes.new(f"marker_{i}")
        mesh.from_pydata([(0, 0, 0), (a, 0, 0), (0, b, 0), (0, 0, c)], [], [(0, 2, 1), (0, 1, 3), (0, 3, 2), (1, 2, 3)])
        mesh.transform(Matrix.Translation(spot))
        markers.append({"name": f"marker_{i}", "mesh": mesh})
    return markers


def export_bundle(file_name, kit, parts, out_dir, temp_dir):
    extent, gap = layout(parts)
    collection = bpy.data.collections.new(file_name)
    bpy.context.scene.collection.children.link(collection)
    materials, objects = {}, []

    def add(name, mesh, key):
        if key not in materials:
            materials[key] = make_material(*key)
        mesh.materials.clear()
        mesh.materials.append(materials[key])
        mesh.name = name
        obj = bpy.data.objects.new(name, mesh)
        collection.objects.link(obj)
        if obj.name != name or mesh.name != name:
            fail(f"name {name} is already taken")
        objects.append(obj)

    markers = make_markers(extent, gap)
    for m in markers:
        add(m["name"], m["mesh"], ("marker", (1.0, 0.0, 1.0), False, False))
    for p in parts:
        mesh = p["mesh"].copy()
        mesh.transform(Matrix.Translation(p["offset"]))
        if p["neon"]:                # flat colour only: the source exports white here plus an unused occlusion set
            while mesh.color_attributes:
                mesh.color_attributes.remove(mesh.color_attributes[0])
        add(p["name"], mesh, (p["material"], p["linear"], p["neon"], p["doubleSided"]))
    boxes = [(o.name, *bounds(o.data)) for o in objects]
    for i, (first, lo, hi) in enumerate(boxes):
        for second, lo2, hi2 in boxes[i + 1:]:
            if (lo < hi2).all() and (lo2 < hi).all():
                fail(f"{first} overlaps {second}")

    for obj in bpy.context.scene.objects:
        obj.select_set(obj in objects)
    temp = Path(temp_dir) / file_name
    bpy.ops.export_scene.gltf(
        filepath=str(temp), export_format="GLB", use_selection=True, export_apply=False, export_yup=True,
        export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_image_format="NONE",
        export_animations=False, export_skins=False, export_morph=False, export_cameras=False, export_lights=False,
    )
    data = temp.read_bytes()
    if len(data) >= MAX_BYTES or len(objects) > MAX_MESHES:
        fail(f"{file_name} has {len(data)} bytes and {len(objects)} meshes")
    with open(out_dir / file_name, "xb") as handle:      # exclusive: never replaces a file
        handle.write(data)

    record = {
        "name": Path(file_name).stem, "kit": kit, "bytes": len(data), "meshCount": len(objects),
        "triangles": sum(p["triangles"] for p in parts) + 4 * MARKERS, "markers": [], "meshes": [],
    }
    for name, lo, hi in boxes[:MARKERS]:
        record["markers"].append({"name": name, "center": to_gltf((lo + hi) / 2), "size": size_gltf(hi - lo)})
    for p, (name, lo, hi) in zip(parts, boxes[MARKERS:]):
        record["meshes"].append({
            "name": name, "module": p["module"], "center": to_gltf((lo + hi) / 2), "size": size_gltf(hi - lo),
            "pivot": to_gltf(p["offset"]), "sheet": p["sheet"], "color": tuple(srgb(c) for c in p["linear"]),
            "neon": p["neon"], "vertexColor": p["vertexColor"], "doubleSided": p["doubleSided"],
            **p["leaf"],
        })
    for obj in objects:                                   # free the names for the next bundle
        mesh = obj.data
        bpy.data.objects.remove(obj)
        bpy.data.meshes.remove(mesh)
    for material in materials.values():
        bpy.data.materials.remove(material)
    return record


def luau(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, str):
        return '"' + value + '"'
    if isinstance(value, int):
        return str(value)
    return "{ " + ", ".join(f"{round(float(v), 4) + 0.0:.4f}" for v in value) + " }"


def write_manifest(path, records):
    def row(r):
        return "{ " + ", ".join(f"{k} = {luau(v)}" for k, v in r.items() if v is not None) + " }"

    lines = [
        "-- Generated by tools/gen/bundle_kit.py. Do not edit by hand.",
        "-- Per mesh, in bundle space: center and size = axis-aligned bounding box, pivot = origin of its module.",
        "-- sheet = trim sheet material name (ids: assets/studio/trim-sheet-ids.json); without a sheet use color only.",
        "-- color = Color3.new(r, g, b) values (sRGB, 0 to 1). Vectors are { x, y, z } in studs.",
        "-- Every mesh has its own grid cell: to assemble a module, move each mesh by minus its own pivot.",
        "-- stylua: ignore",
        "local manifest = {",
        "\tversion = 1,",
        f"\tcoordinates = {luau(COORDINATES)},",
        "\tbundles = {",
    ]
    for r in records:
        lines.append("\t\t{")
        lines += [f"\t\t\t{k} = {luau(r[k])}," for k in ("name", "kit", "bytes", "meshCount", "triangles")]
        for key in ("markers", "meshes"):
            lines.append(f"\t\t\t{key} = {{")
            lines += [f"\t\t\t\t{row(m)}," for m in r[key]]
            lines.append("\t\t\t},")
        lines.append("\t\t},")
    lines += ["\t},", "}", "", "return manifest", ""]
    path.write_text("\n".join(lines), encoding="ascii", newline="\n")


def read_manifest(path):
    bundles, target = [], None
    for line in path.read_text(encoding="ascii").splitlines():
        head = re.match(r'^\t\t\t(\w+) = (?:"([^"]*)"|(\d+)),$', line)
        if line == "\t\t{":
            bundles.append({"markers": [], "meshes": []})
        elif head:
            bundles[-1][head[1]] = head[2] if head[2] is not None else int(head[3])
        elif re.match(r"^\t\t\t(markers|meshes) = \{$", line):
            target = bundles[-1][line.split()[0]]
        elif line.startswith("\t\t\t\t{"):
            row = {}
            for k, s, v, b in re.findall(r'(\w+) = (?:"([^"]*)"|\{ ([^}]*) \}|(true|false))', line):
                row[k] = tuple(float(n) for n in v.split(",")) if v else (b == "true" if b else s)
            target.append(row)
    if not bundles:
        fail(f"no bundles in {path}")
    return bundles


def corner_data(mesh):
    """Per triangle corner: position, normal, UV and colour, in polygon order; and a mask of the slivers' corners."""
    n = len(mesh.loops)
    index = np.empty(n, dtype=np.int32)
    mesh.loops.foreach_get("vertex_index", index)
    data = {"position": coords(mesh)[index]}
    normal = np.empty(n * 3, dtype=np.float32)
    mesh.corner_normals.foreach_get("vector", normal)
    data["normal"] = normal.reshape(-1, 3)
    if mesh.uv_layers:
        uv = np.empty(n * 2, dtype=np.float32)
        mesh.uv_layers.active.uv.foreach_get("vector", uv)
        data["uv"] = uv.reshape(-1, 2)
    attr = mesh.color_attributes.active_color
    if attr:
        color = np.empty(len(attr.data) * 4, dtype=np.float32)
        attr.data.foreach_get("color", color)
        color = color.reshape(-1, 4)[:, :3]
        data["color"] = color[index] if attr.domain == "POINT" else color
    area = np.empty(len(mesh.polygons), dtype=np.float32)
    mesh.polygons.foreach_get("area", area)
    return data, np.repeat(area < 1e-5, n // len(area))


def verify(manifest, out_dir):
    limits = {"position": 0.002, "normal": 0.01, "uv": 1e-4, "color": 0.005}
    worst = dict.fromkeys(["box", *limits], 0.0)
    problems, slivers = [], 0
    for r in read_manifest(manifest):
        path = out_dir / f"{r['name']}.glb"
        colors = base_colors(path)
        reset()
        found = {o.name: o for o in import_glb(path)}
        want = {m["name"]: m for m in r["markers"] + r["meshes"]}
        if set(found) != set(want) or len(want) != r["meshCount"] or len(r["markers"]) != MARKERS:
            problems.append(f"{r['name']}: names or counts differ {sorted(set(found) ^ set(want))}")
        if path.stat().st_size != r["bytes"] or r["bytes"] >= MAX_BYTES or len(found) > MAX_MESHES:
            problems.append(f"{r['name']}: file size or mesh limit")
        if sum(triangles(o.data) for o in found.values()) != r["triangles"]:
            problems.append(f"{r['name']}: triangle count differs")
        if [i for i in bpy.data.images if i.type == "IMAGE"]:
            problems.append(f"{r['name']}: contains images")
        got = {}
        for name, m in want.items():
            if name not in found:
                continue
            mesh = found[name].data
            mesh.transform(found[name].matrix_world)
            lo, hi = bounds(mesh)
            box = np.abs(np.subtract((*to_gltf((lo + hi) / 2), *size_gltf(hi - lo)), (*m["center"], *m["size"]))).max()
            worst["box"] = max(worst["box"], float(box))
            if box > 0.002 or mesh.name != name or max(hi - lo) > MAX_STUDS:
                problems.append(f"{name}: box or mesh name differs ({mesh.name}, {box})")
            if len(mesh.materials) != 1:
                problems.append(f"{name}: {len(mesh.materials)} materials")
                continue
            if "module" not in m:
                continue
            material = mesh.materials[0]
            base = base_name(material.name)
            flags = (base.endswith("_Neon"), len(mesh.color_attributes) > 0, not material.use_backface_culling)
            if flags != (m["neon"], m["vertexColor"], m["doubleSided"]) or m.get("sheet", base) != base:
                problems.append(f"{name}: material {base} or flags {flags} differ")
            color = [srgb(c) for c in colors[name]]
            if np.abs(np.subtract(color, m["color"])).max() > 0.002:
                problems.append(f"{name}: colour {color}")
            got[name] = corner_data(mesh)
        reset()
        compared = set()
        for module in sorted({m["module"] for m in r["meshes"]}):
            for obj in import_glb(ROOT / "assets/export" / f"{module}.glb"):
                name = mesh_name(module, obj.name)
                if name not in got:
                    if r["kit"] != "test":
                        problems.append(f"{name}: missing in {r['name']}")
                    continue
                compared.add(name)
                if module.startswith(FURNITURE_PREFIX):
                    leaf = furniture_leaf(module, obj)
                    if want[name].get("motion") != leaf.get("motion") or ("hinge" in want[name]) != ("hinge" in leaf):
                        problems.append(f"{name}: motion or hinge missing or different")
                    elif leaf and np.abs(np.subtract(want[name]["hinge"], leaf["hinge"])).max() > 1e-4:
                        problems.append(f"{name}: hinge {want[name]['hinge']} differs from {leaf['hinge']}")
                obj.data.transform(obj.matrix_world)
                (source, thin), (new, thin_new), pivot = corner_data(obj.data), got[name], want[name]["pivot"]
                if module.startswith(FURNITURE_PREFIX):   # Blender reads a few source normals shorter than 1; the bundle must hold unit normals
                    length = np.linalg.norm(source["normal"], axis=1, keepdims=True)
                    source["normal"] = source["normal"] / np.where(length > 0, length, 1)
                if len(thin) == len(thin_new):   # the normal of a sliver without area is arbitrary after import
                    source["normal"][thin | thin_new] = new["normal"][thin | thin_new] = 0
                    slivers += int((thin | thin_new).sum()) // 3
                new["position"] = new["position"] - np.array((pivot[0], -pivot[2], pivot[1]))
                if want[name]["neon"]:
                    source.pop("color", None)
                for key in sorted(set(source) | set(new)):
                    if key not in source or key not in new or source[key].shape != new[key].shape:
                        problems.append(f"{name}: {key} missing or of another length")
                        continue
                    delta = float(np.abs(source[key] - new[key]).max())
                    worst[key] = max(worst[key], delta)
                    if delta > limits[key]:
                        problems.append(f"{name}: {key} differs by {delta}")
        if compared != set(got):
            problems.append(f"{r['name']}: not compared with a source: {sorted(set(got) - compared)}")
        print(f"VERIFY {r['name']}: {r['bytes']} bytes, {r['meshCount']} meshes, {r['triangles']} triangles")
    print("VERIFY largest deviations:", {k: round(v, 6) for k, v in worst.items()}, f"(normals of {slivers} slivers skipped)")
    if problems:
        fail(f"{len(problems)} problems:\n  " + "\n  ".join(problems[:40]))
    print("VERIFY OK")


def build(manifest, out_dir):
    out_dir.mkdir(parents=True, exist_ok=True)
    existing = sorted(p.name for p in out_dir.glob("eldoria-kit-*.glb"))
    if existing:
        fail(f"{out_dir} already holds {existing}; nothing written (choose another --out)")
    reset()
    kits = {kit: load_kit(prefixes) for kit, prefixes in KITS.items()}
    everything = {p["name"]: p for parts in kits.values() for p in parts}
    peak = min(kits["peak"], key=lambda p: float(np.prod((p["hi"] - p["lo"])[:2])))
    test = [
        everything["dwarfkit_door_leaf__metal_and_masonry"], everything["elfkit_vine__strands"],
        everything["dwarfkit_lamp_post__glow"], peak,
    ]
    for p in everything.values():                          # keep the meshes, free the names
        p["mesh"].use_fake_user = True
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    for i, p in enumerate(everything.values()):
        p["mesh"].name = f"source {i}"
    for i, material in enumerate(list(bpy.data.materials)):
        material.name = f"source {i}"
    with tempfile.TemporaryDirectory() as temp:
        records = [export_bundle("eldoria-kit-test.glb", "test", test, out_dir, temp)]
        for kit, parts in kits.items():
            for n, group in enumerate(split(parts), 1):
                records.append(export_bundle(f"eldoria-kit-{kit}-{n}.glb", kit, group, out_dir, temp))
    write_manifest(manifest, records)


def build_select(manifest, out_dir, groups=None, need_ids=False):
    if manifest.resolve() == OLD_MANIFEST.resolve():
        fail("refusing to write an old manifest path")
    if out_dir.resolve() == (Path.home() / "Documents/EldoriaUpload").resolve():
        fail("refusing the old bundle folder as --out")
    out_dir.mkdir(parents=True, exist_ok=True)
    existing = sorted(p.name for p in out_dir.glob("eldoria-kit-*.glb"))
    if existing:
        fail(f"{out_dir} already holds {existing}; nothing written (choose another --out)")
    reset()
    kits = {kit: load_kit(None, ids) for kit, ids in (groups or SELECT).items()}
    names = [p["name"] for parts in kits.values() for p in parts]
    if len(set(names)) != len(names):
        fail(f"mesh names are not unique across kits: {sorted({n for n in names if names.count(n) > 1})}")
    ids = json.loads((ROOT / "assets/studio/trim-sheet-ids.json").read_text(encoding="utf8"))
    missing = sorted({p["sheet"] for parts in kits.values() for p in parts if p["sheet"] and p["sheet"] not in ids})
    print("TRIM SHEETS NOT IN trim-sheet-ids.json:", missing or "none")
    if need_ids and missing:
        fail("trim sheets without ids; nothing written")
    for parts in kits.values():
        for p in parts:
            p["mesh"].use_fake_user = True
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    for i, p in enumerate(p for parts in kits.values() for p in parts):
        p["mesh"].name = f"source {i}"
    for i, material in enumerate(list(bpy.data.materials)):
        material.name = f"source {i}"
    with tempfile.TemporaryDirectory() as temp:
        records = [
            export_bundle(f"eldoria-kit-{kit}-{n}.glb", kit, group, out_dir, temp)
            for kit, parts in kits.items() for n, group in enumerate(split(parts), 1)
        ]
    write_manifest(manifest, records)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(prog="bundle_kit.py")
    parser.add_argument("--out", type=Path, default=Path.home() / "Documents/EldoriaUpload")
    parser.add_argument("--manifest", type=Path, default=ROOT / "tools/studio/vr_kit_manifest.luau")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("--select", action="store_true", help="wave 2: town, fort and mark bundles from explicit ids")
    parser.add_argument("--house", action="store_true", help="wave 3: one dwarfhouse bundle from 16 explicit ids")
    parser.add_argument("--wood", action="store_true", help="wave 4: woodhouse bundles from 23 explicit ids")
    parser.add_argument("--orc", action="store_true", help="wave 5: orchouse bundles from 14 explicit ids")
    parser.add_argument("--furniture", action="store_true", help="wave 5: furniture bundles from 20 explicit ids")
    parser.add_argument("--toydwarf", action="store_true", help="wave 6: one toydwarf bundle from 31 explicit ids")
    parser.add_argument("--toydwarf3", action="store_true", help="wave 6b: one toydwarf3 bundle from 5 explicit ids")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.house and args.select:
        fail("--house cannot be combined with --select")
    if args.wood and (args.house or args.select):
        fail("--wood cannot be combined with --house or --select")
    if args.orc + args.furniture + args.wood + args.house + args.select + args.toydwarf + args.toydwarf3 > 1:
        fail("--orc, --furniture, --toydwarf and --toydwarf3 cannot be combined with another mode")
    SELECT_MODE = args.select or args.house or args.wood or args.orc or args.furniture or args.toydwarf or args.toydwarf3
    if args.toydwarf or args.toydwarf3:
        own = TOYDWARF3_MANIFEST if args.toydwarf3 else TOYDWARF_MANIFEST
        if args.manifest == ROOT / "tools/studio/vr_kit_manifest.luau":
            args.manifest = own
        others = {OLD_MANIFEST, OLD_MANIFEST2, HOUSE_MANIFEST, WOOD_MANIFEST, ORC_MANIFEST, FURNITURE_MANIFEST,
                  TOYDWARF_MANIFEST, TOYDWARF3_MANIFEST} - {own}
        if args.manifest.resolve() in {p.resolve() for p in others}:
            fail("refusing the manifest of another mode")
        if args.out.resolve() == (Path.home() / "Documents/EldoriaUpload").resolve():
            fail("--toydwarf and --toydwarf3 need their own --out folder, e.g. assets/export/bundles/toydwarf")
        if args.toydwarf3 and (Path.home() / "Documents/EldoriaUpload").resolve() not in args.out.resolve().parents:
            fail("--toydwarf3 needs an --out folder below ~/Documents/EldoriaUpload")
    if args.orc or args.furniture:
        own = ORC_MANIFEST if args.orc else FURNITURE_MANIFEST
        if args.manifest == ROOT / "tools/studio/vr_kit_manifest.luau":
            args.manifest = own
        others = {OLD_MANIFEST, OLD_MANIFEST2, HOUSE_MANIFEST, WOOD_MANIFEST, ORC_MANIFEST, FURNITURE_MANIFEST} - {own}
        if args.manifest.resolve() in {p.resolve() for p in others}:
            fail("refusing the manifest of another mode")
        if (Path.home() / "Documents/EldoriaUpload").resolve() not in args.out.resolve().parents:
            fail("--out must be a folder below ~/Documents/EldoriaUpload")
    if args.wood:
        if args.manifest == ROOT / "tools/studio/vr_kit_manifest.luau":
            args.manifest = WOOD_MANIFEST
        if args.manifest.resolve() in (OLD_MANIFEST.resolve(), OLD_MANIFEST2.resolve(), HOUSE_MANIFEST.resolve()):
            fail("refusing an old manifest path")
        if args.out.resolve() == (Path.home() / "Documents/EldoriaUpload").resolve():
            fail("refusing the old bundle folder as --out")
    if args.house:
        if args.manifest == ROOT / "tools/studio/vr_kit_manifest.luau":
            args.manifest = HOUSE_MANIFEST
        if args.manifest.resolve() in (OLD_MANIFEST.resolve(), OLD_MANIFEST2.resolve()):
            fail("refusing an old manifest path")
        if args.out.resolve() == (Path.home() / "Documents/EldoriaUpload").resolve():
            fail("refusing the old bundle folder as --out")
    if args.select and args.manifest == ROOT / "tools/studio/vr_kit_manifest.luau":
        args.manifest = ROOT / "tools/studio/vr_kit_manifest2.luau"
    if not args.verify:
        if args.house:
            build_select(args.manifest, args.out, HOUSE)
        elif args.wood:
            build_select(args.manifest, args.out, WOOD)
        elif args.orc or args.furniture:
            build_select(args.manifest, args.out, ORC if args.orc else FURNITURE, need_ids=True)
        elif args.toydwarf:
            build_select(args.manifest, args.out, TOYDWARF)
        elif args.toydwarf3:
            build_select(args.manifest, args.out, TOYDWARF3)
        else:
            (build_select if args.select else build)(args.manifest, args.out)
    verify(args.manifest, args.out)
