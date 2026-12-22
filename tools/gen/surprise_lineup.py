"""Side-by-side consistency lineup: existing realm kit pieces (left) vs new surprise pieces (right).

  blender --background --factory-startup --python tools/gen/surprise_lineup.py -- <realm> <outdir>

Appends meshes from the source .blends (read-only), normalises metre-scale library kits to studs
(1 unit = 1 stud; library kits are 1 unit = 1 m so x 3.5714), lays them on a row, renders Workbench
front and three-quarter views with a 5.2-stud figure for scale. Nothing is saved to the sources.
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

REPO = Path(__file__).resolve().parents[2]
SRC = REPO / "assets/source"
K = 1 / 0.28

# (file, root-name-fragment or None for the single ROOT, metre-scale?)
EXISTING = {
    "humans": [("env-greenvale-wall-ruin", None, False), ("env-greenvale-oak-a", None, False), ("env-greenvale-rock-a", None, False),
               ("env-greenvale-fence-wood", None, False), ("env-greenvale-log", None, False)],
    "elves": [("eldoria-silverwood-kit", "elven gate", True), ("eldoria-silverwood-kit", "moon temple arch", True), ("eldoria-silverwood-kit", "treehouse hut", True),
              ("eldoria-silverwood-kit", "giant trunk module", True), ("eldoria-silverwood-kit", "rope bridge segment", True), ("eldoria-silverwood-kit", "spiral trunk stair", True)],
    "dwarves": [("eldoria-ironpeak-kit", "mountain fortress front", True), ("eldoria-ironpeak-kit", "great hall door", True), ("eldoria-ironpeak-kit", "dwarven king statue pillar", True),
                ("eldoria-ironpeak-kit", "forge", True), ("eldoria-ironpeak-kit", "mine cart with ore", True), ("eldoria-ironpeak-kit", "rune brazier", True)],
    "orcs": [("env-ashlands-war-gate", None, False), ("env-ashlands-hide-tent", None, False), ("env-ashlands-obsidian-spire", None, False), ("env-ashlands-bone-spike-fence", None, False),
             ("env-ashlands-war-drum", None, False), ("env-ashlands-banner-post", None, False)],
}
NEW = {
    "humans": ["hum-ruin-chapel", "hum-wayshrine", "hum-crypt-entrance", "hum-standing-stones", "hum-hermit-hut", "hum-old-well", "hum-cellar-hatch", "hum-bandit-watch", "hum-giant-ribcage", "hum-ornate-chest", "hum-wardrobe", "hum-reliquary"],
    "elves": ["elf-hollow-tree-door", "elf-canopy-platform", "elf-moon-shrine", "elf-ruined-moon-arch", "elf-spirit-totem", "elf-fairy-ring", "elf-crystal-vault-door", "elf-root-portal"],
    "dwarves": ["dwa-gate-portal", "dwa-cliff-facade", "dwa-king-statue", "dwa-forge-furnace", "dwa-hall-column", "dwa-mine-cart", "dwa-vault-door", "dwa-rune-chest", "dwa-switchback-landing", "dwa-great-throne", "dwa-hall-table", "dwa-vault-hoard"],
    "orcs": ["orc-fire-altar", "orc-skull-totem", "orc-bone-pit", "orc-raider-tent", "orc-burnt-wagon", "orc-ash-cave-mouth", "orc-gibbet-cage", "orc-spiked-tower", "orc-iron-gate", "orc-siege-ram", "orc-catapult", "orc-prison-cage", "orc-forge-pit", "orc-scaffold-lift", "orc-war-brazier"],
}

# interior props and loot containers (batch 3 plus the earlier chests/racks); rendered by "<realm>:props"
PROPS = {
    "humans": ["hum-ornate-chest", "hum-wardrobe", "hum-reliquary", "hum-cottage-hearth", "hum-inn-bar", "hum-smithy-anvil", "hum-barrel", "hum-crate-stack", "hum-cottage-bed"],
    "elves": ["elf-root-table", "elf-talan-bed", "elf-carved-chest", "elf-leaf-shelf"],
    "dwarves": ["dwa-rune-chest", "dwa-weapon-rack", "dwa-ore-crates", "dwa-hall-corner", "dwa-barrel", "dwa-tool-locker", "dwa-bunk", "dwa-kitchen-hearth"],
    "orcs": ["orc-armoury-rack", "orc-loot-chest", "orc-barrel", "orc-war-table"],
}


def fix_images():
    """Appended images keep '//'-relative paths that point nowhere in an unsaved session: make them absolute."""
    for im in bpy.data.images:
        if im.source == "FILE" and im.filepath.startswith("//"):
            im.filepath = str((SRC / im.filepath[2:]).resolve())
            im.reload()


def load_root(blend, frag, metric):
    with bpy.data.libraries.load(str(SRC / f"{blend}.blend"), link=False) as (src, dst):
        dst.objects = list(src.objects)
    objs = [o for o in dst.objects if o is not None]
    roots = [o for o in objs if o.name.startswith("ROOT | ")]
    root = next((r for r in roots if frag is None or frag.lower() in r.name.lower()), roots[0] if roots else None)
    keep = []
    for o in objs:
        p = o
        while p.parent is not None:
            p = p.parent
        if p is root and o.type in ("MESH", "EMPTY") and not o.name.startswith("COL ") and not o.get("eldoria_lod") and not o.hide_render:
            keep.append(o)
    return root, keep, metric


def extent(keep):
    pts = [o.matrix_world @ Vector(c) for o in keep if o.type == "MESH" for c in o.bound_box]
    lo = Vector([min(p[i] for p in pts) for i in range(3)])
    hi = Vector([max(p[i] for p in pts) for i in range(3)])
    return lo, hi


def main():
    realm, outdir = sys.argv[sys.argv.index("--") + 1:][:2]
    props = realm.endswith(":props")
    realm = realm.split(":")[0]
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    coll = bpy.data.collections.new("lineup")
    scene.collection.children.link(coll)
    items = [] if props else [load_root(f, fr, m) for f, fr, m in EXISTING[realm]]
    sep = len(items)
    for n in (PROPS if props else NEW)[realm]:
        items.append(load_root(f"env-surprise-{n}", None, False))
    fix_images()
    x = 0.0
    hi_z = 0.0
    labels = []
    for idx, (root, keep, metric) in enumerate(items):
        if idx == sep:
            x += 14.0  # visual gap between existing and new
        for o in keep:
            coll.objects.link(o)
        # unparent-free scaling: put everything under one empty
        holder = bpy.data.objects.new("holder", None)
        coll.objects.link(holder)
        for o in keep:
            if o.parent is None:
                o.parent = holder
        holder.scale = (K, K, K) if metric else (1, 1, 1)
        bpy.context.view_layer.update()
        lo, hi = extent(keep)
        holder.location = (x - lo.x, -(lo.y + hi.y) / 2, -lo.z)
        bpy.context.view_layer.update()
        lo, hi = extent(keep)
        x = hi.x + 5.0
        hi_z = max(hi_z, hi.z)
        labels.append((root.name if root else "?", lo.x, hi.x, idx >= sep))
    # scale figure
    fig = bpy.data.meshes.new("fig")
    import bmesh
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = (v.co.x * 2.0, v.co.y * 1.2, (v.co.z + 0.5) * 5.2)
    bm.to_mesh(fig)
    bm.free()
    fo = bpy.data.objects.new("figure", fig)
    fo.location = (-4.0, 0, 0)
    coll.objects.link(fo)
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = "TEXTURE"
    sh.show_shadows = True
    sh.show_cavity = False
    scene.display.render_aa = "8"
    world = bpy.data.worlds.new("w")
    world.color = (0.2, 0.21, 0.23)
    scene.world = world
    scene.view_settings.view_transform = "Standard"
    cam_d = bpy.data.cameras.new("cam")
    cam_d.type = "ORTHO"
    cam = bpy.data.objects.new("cam", cam_d)
    scene.collection.objects.link(cam)
    scene.camera = cam
    width = x + 6.0
    scene.render.image_settings.file_format = "PNG"
    for name, dirn, resx in (("front", Vector((0, -1, 0)), 2600), ("three-quarter", Vector((0.55, -1, 0.5)).normalized(), 2600)):
        cam_d.ortho_scale = max(width, hi_z * 2.6) if name == "front" else width * 0.82
        ctr = Vector((width / 2 - 4.0, 0, hi_z * 0.5))
        cam.location = ctr + dirn * 400
        cam.rotation_euler = (-dirn).to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x = resx
        scene.render.resolution_y = int(resx * (hi_z * 1.25 + 4) / (cam_d.ortho_scale)) if name == "front" else 900
        scene.render.resolution_y = max(scene.render.resolution_y, 500)
        scene.render.filepath = str(out / f"lineup-{realm}{'-props' if props else ''}-{name}.png")
        bpy.ops.render.render(write_still=True)
    (out / f"lineup-{realm}{'-props' if props else ''}.txt").write_text("\n".join(f"{'NEW ' if n else 'OLD '}{nm}: x {a:.0f}..{b:.0f}" for nm, a, b, n in labels), encoding="utf-8")


main()
