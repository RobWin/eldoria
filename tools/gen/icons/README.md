# UI item icons (Blender)

Procedural, own-work 3D icons for inventory, shop and emblems. No external models, textures or
downloads. The 256 px renders of every
item in `ItemIcons.luau` are committed as `assets/ui/item-icons/<ItemId>.png` and were uploaded on
2026-12-25 by the owner (ids in `ItemIconImages.luau` and `assets/catalog/roblox-asset-ids.md`, status
"Loaded in Studio 98/98 on 2026-12-25; moderation checked: Arrow only"). `UiKit.drawIcon` shows the image; the code-drawn Frame icons stay the
fallback for unmapped ids. Any new upload needs explicit approval.

| File | Content |
| --- | --- |
| `icon_studio.py` | rig (camera auto-fit, lights, AgX, Cycles CPU seed 7, 96 samples), materials, mesh helpers, downsample, contact sheet |
| `fam_consumables.py` | healing-salve, bread |
| `fam_armor.py` | iron-helm, leather-jerkin, travellers-cape |
| `fam_materials.py` | wood, wolf-pelt |
| `fam_materials2.py`, `fam_materials3.py` | stone, iron-ore, herb, goblin-trinket, elderwood, moonpetal, glowcap, boar-hide, bandit-coin, bone-shard, spider-silk, rat-tail, slime-gel, stone-shard, imp-ash, wyvern-scale |
| `fam_gear.py`, `fam_gear2.py` | old/wooden/iron sword, stone axe and pickaxe, elder-staff, shortbow, arrow, wooden-shield, moon-salve, water-flask, wildberries, leather cap and gloves, padded-trousers, travel-boots, copper-ring, ward-amulet |
| `fam_emblems.py`, `fam_emblems2.py` | emblem-human; emblem-elf, -dwarf, -orc, -neutral |
| `fam_symbols.py` | shop-potion, shop-gate-key, the nine slot-empty-* silhouettes |
| `fam_supplies.py` | hunting-crossbow, crossbow-bolt, war-arrow, fire-arrow, repair-kit, bandage |
| `fam_weapons.py`, `run_weapons.py` | the weapon icons, see below |
| `build_icons.py` | entry point over all families: render, `assets/specs/ui-icons.json`, contact sheets |
| `run_batch_a.py`, `_b.py`, `_c.py` | render a subset with its own sheet, manifest untouched |

Weapon icons (all `WeaponDefs` weapons) come from `fam_weapons.py` through `run_weapons.py`, which
needs the git-ignored textured FBXs and four maps of the modelling checkouts (defaults: the sibling
worktrees `weapon-export`, `model-dagger-8f252a`, `model-hammer-a63811`, `model-spear-68757f`;
override with `--export`, `--dagger`, `--hammer`, `--spear`). Missing inputs skip that weapon. For
legibility the mesh is distorted for the icon only: blades and heads wider and thicker, hafts
shorter and thicker. Output is `assets/previews/icons/<assetKey>/` with `provenance.json`; the
manifest records it and keeps the committed row where the render is not on disk.

    PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec \
      --python-exit-code 1 --python tools/gen/icons/run_weapons.py -- [--only key,key] [--sheet name]

Render (from the repository root; mise's pinned Blender 5.2.5 did not start on the authoring
machine, so Blender 5.3 was used):

    PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec \
      --python-exit-code 1 --python tools/gen/icons/build_icons.py -- [--only bread,wood]

Render in chunks of about four icons (`--only`); a full run takes much longer than ten minutes.
`--no-render` only rewrites the manifest and the sheets. `build_icons.py` fails if an icon with a
generator (weapons excepted) has no 512 px PNG on disk.

Output (git-ignored): `assets/previews/icons/<id>/icon-<id>-{512,256,128,64}.png` (transparent RGBA,
premultiplied area downsample) and `assets/previews/icons/_contact/all-<n>.png` (every icon with a
picture on disk, weapons included, at most 20 per file, at 256 and 48 px on dark and parchment).

A new icon: add a builder to a family module (model Z up, front towards -Y, about 4 units), register
it in that module's `ICONS` with its view (`yaw`, `elevation`, `roll`); add a new module to
`FAMILIES`. Look at the render at 48 px before accepting it.
