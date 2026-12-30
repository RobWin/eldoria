# Toy vegetation replacements

The game's vegetation is rebuilt in the blocky toy style (flat vertex colours, one white material, one mesh per asset, ground-centre pivot,
ids `env-toy-*`; see [MODEL-CATALOG.md](MODEL-CATALOG.md) and the generators under `tools/gen/toy_*.py`). This page says which new asset replaces
which old one, so a realm session can swap them without guessing. A new asset exists as a spec, a sidecar and a source .blend. All 74 replacement assets of batches A to C (and the 38 first toy assets) are **uploaded** (moderation Approved, ids in `assets/catalog/roblox-vegetation-asset-ids.md` and in the sidecars) but **not loaded, placed or walk-tested in Studio by the generating session**; the realm sessions wire them in. The 26 assets of batch D1 (orc plants and war damage pieces) and the 10 assets of batch E (building growth) are **not uploaded** (no Roblox id yet, sidecars not reviewed).

How to read the replacement column:

- `env-toy-...`: the new asset (batch A, human realm, `tools/gen/toy_veg_human.py`; batch B, dwarf realm, `tools/gen/toy_veg_dwarf.py`; batch C, elf realm, `tools/gen/toy_veg_elf.py`; or an existing toy asset that already fits).
- `owned elsewhere (session)`: another session builds it (orc landscape: dead and burnt trees, stumps, fallen logs, snapped and charred trees; dwarf: crystals and snow piles;
  elf: giant trees, heart tree, ancient oak, roots, giant mushrooms and mushrooms, ivy, vines, creeper and rose walls; mountains: cliffs and boulders).
- `not yet (batch X)`: planned, no asset yet. (Batches B dwarf and C elf are built, and D1 orc and burnt plants, `tools/gen/toy_veg_orc.py`: 26 assets, realm orc for the plants and the realm of the old asset for the war patches, human for the farm and hedge pieces.) Batch E building growth is built too: `tools/gen/toy_veg_bldg.py`, 10 assets listed at the end of this page (not uploaded). Wall pieces keep the old convention: the wall is the plane y = 0, growth reaches toward -Y, strips run along +X on a 16-stud base with about 1 stud of spill at the ends (tile at a 16-stud pitch, never mirror); roof moss lies flat at z = 0 and the game tilts it.

Several old variants map to one new asset (for example three hazel bushes to two). Sizes follow the old assets only roughly; the toy kit is chunkier.
Collision of the trees is a trunk-only proxy, see the spec of each asset.

## Old vegetation ids (186)

Interim (2026-12-30): the orc ash scrub and ember thorn targets of the table are not uploaded. Until they are, the swap tool (`tools/studio/vr_toytrees.luau`) and `ForestScatterRules` put `env-toy-orc-thorn-bush-a` for ash scrub and ember thorn (a grey tint on the green bush looked green).

| old id | replacement |
|---|---|
| env-veg-alpine-cushion | `env-toy-dwarf-alpine-cushion-a` |
| env-veg-alpine-willow-a | `env-toy-dwarf-alpine-willow-a` |
| env-veg-alpine-willow-a-snow | `env-toy-dwarf-alpine-willow-a-snow` |
| env-veg-alpine-willow-b | `env-toy-dwarf-alpine-willow-b` |
| env-veg-alpine-willow-b-snow | `env-toy-dwarf-alpine-willow-b-snow` |
| env-veg-ash-fern | `env-toy-orc-ash-fern-a` |
| env-veg-ash-grass-a | `env-toy-orc-ash-grass-a` |
| env-veg-ash-grass-b | `env-toy-orc-ash-grass-b` |
| env-veg-ash-grass-c | `env-toy-orc-ash-grass-c` |
| env-veg-ash-scrub-a | `env-toy-orc-ash-scrub-a` |
| env-veg-ash-scrub-b | `env-toy-orc-ash-scrub-b` |
| env-veg-berry-bush-a | `env-toy-berry-bush-a` |
| env-veg-berry-bush-b | `env-toy-berry-bush-b` |
| env-veg-berry-bush-c | `env-toy-berry-bush-a` |
| env-veg-birch-a | `env-toy-birch-a` |
| env-veg-birch-b | `env-toy-birch-b` |
| env-veg-bldg-ash-creeper-wall | owned elsewhere (session): env-toyorc-vine-wall-a |
| env-veg-bldg-ash-weeds-strip | `env-toy-bldg-ash-weeds-strip-a` |
| env-veg-bldg-frost-creeper-wall | owned elsewhere (session) |
| env-veg-bldg-frost-moss-strip | `env-toy-bldg-frost-moss-strip-a` |
| env-veg-bldg-grass-fringe | `env-toy-bldg-grass-fringe-a` |
| env-veg-bldg-ivy-wall-a | owned elsewhere (session): elf |
| env-veg-bldg-ivy-wall-b | owned elsewhere (session): elf |
| env-veg-bldg-moss-strip-a | `env-toy-bldg-moss-strip-a` |
| env-veg-bldg-moss-strip-b | `env-toy-bldg-moss-strip-b` |
| env-veg-bldg-moss-strip-elf | `env-toy-bldg-moss-strip-elf-a` |
| env-veg-bldg-roof-moss-a | `env-toy-bldg-roof-moss-a` |
| env-veg-bldg-roof-moss-b | `env-toy-bldg-roof-moss-b` |
| env-veg-bldg-rose-wall | owned elsewhere (session): elf |
| env-veg-bldg-shrub-row | `env-toy-bldg-shrub-row-a` |
| env-veg-bldg-starvine-wall-large | owned elsewhere (session): elf |
| env-veg-bldg-vine-curtain | owned elsewhere (session): elf |
| env-veg-bldg-wall-weeds | `env-toy-bldg-wall-weeds-a` |
| env-veg-blossom-tree | `env-toy-elf-blossom-tree-a` |
| env-veg-bluebell | `env-toy-bluebell-a` |
| env-veg-bone-thorns | `env-toy-orc-bone-thorns-a` |
| env-veg-bramble-a | `env-toy-bramble-a` |
| env-veg-bramble-b | `env-toy-bramble-b` |
| env-veg-bramble-c | `env-toy-bramble-a` |
| env-veg-buttercup | `env-toy-buttercup-a` |
| env-veg-cattails | `env-toy-cattails-a` |
| env-veg-charred-roots | owned elsewhere (session): env-toyorc-root-arch, a tall landmark arch, not for scattering |
| env-veg-charred-tree-a | owned elsewhere (session) |
| env-veg-charred-tree-b | owned elsewhere (session) |
| env-veg-cinder-litter | `env-toy-orc-cinder-litter-a` |
| env-veg-clover-patch | `env-toy-clover-a` |
| env-veg-daisy | `env-toy-daisy-a` |
| env-veg-dead-tree-a | owned elsewhere (session) |
| env-veg-dead-tree-b | owned elsewhere (session) |
| env-veg-edelweiss | `env-toy-dwarf-edelweiss-a` |
| env-veg-ember-bloom | `env-toy-orc-ember-bloom-a` |
| env-veg-ember-crust | `env-toy-orc-ember-crust-a` |
| env-veg-ember-crystal | owned elsewhere (session) |
| env-veg-ember-reeds | `env-toy-orc-ember-reeds-a` |
| env-veg-ember-thorn-a | `env-toy-orc-ember-thorn-a` |
| env-veg-ember-thorn-b | `env-toy-orc-ember-thorn-b` |
| env-veg-ember-thorn-c | `env-toy-orc-ember-thorn-c` |
| env-veg-fern-a | `env-toy-fern-a` |
| env-veg-fern-b | `env-toy-fern-b` |
| env-veg-fern-c | `env-toy-fern-a` |
| env-veg-fire-cap-a | owned elsewhere (session): env-toyorc-fungus-ember-a |
| env-veg-fire-cap-b | owned elsewhere (session): env-toyorc-fungus-ember-b |
| env-veg-fire-poppy | `env-toy-orc-fire-poppy-a` |
| env-veg-foxglove | `env-toy-foxglove-a` |
| env-veg-frost-birch | `env-toy-dwarf-frost-birch-a` |
| env-veg-frost-birch-snow | `env-toy-dwarf-frost-birch-a-snow` |
| env-veg-frost-fern | `env-toy-dwarf-frost-fern-a` |
| env-veg-frost-heather-a | `env-toy-dwarf-frost-heather-a` |
| env-veg-frost-heather-b | `env-toy-dwarf-frost-heather-b` |
| env-veg-fruit-tree | `env-toy-fruit-tree-a` |
| env-veg-gentian | `env-toy-dwarf-gentian-a` |
| env-veg-giant-lumen-tree | owned elsewhere (session) |
| env-veg-giant-mushroom-a | owned elsewhere (session) |
| env-veg-giant-mushroom-b | owned elsewhere (session) |
| env-veg-giant-mushroom-stone | owned elsewhere (session) |
| env-veg-glow-fern | `env-toy-elf-glow-fern-a` |
| env-veg-glow-moss | `env-toy-elf-glow-moss-a` |
| env-veg-grass-tuft-a | `env-toy-grass-tuft-a` |
| env-veg-grass-tuft-b | `env-toy-grass-tuft-a` |
| env-veg-grass-tuft-c | `env-toy-grass-tuft-a` |
| env-veg-hazel-a | `env-toy-hazel-a` |
| env-veg-hazel-b | `env-toy-hazel-b` |
| env-veg-hazel-c | `env-toy-hazel-b` |
| env-veg-heart-tree | owned elsewhere (session) |
| env-veg-heather-a | `env-toy-dwarf-heather-a` |
| env-veg-heather-b | `env-toy-dwarf-heather-a` |
| env-veg-heather-c | `env-toy-dwarf-heather-a` |
| env-veg-holly-a | `env-toy-holly-a` |
| env-veg-holly-b | `env-toy-holly-b` |
| env-veg-holly-c | `env-toy-holly-b` |
| env-veg-ice-crystal-a | owned elsewhere (session) |
| env-veg-ice-crystal-b | owned elsewhere (session) |
| env-veg-ivy-a | owned elsewhere (session): elf |
| env-veg-ivy-b | owned elsewhere (session): elf |
| env-veg-lavender | `env-toy-lavender-a` |
| env-veg-leaf-litter-a | `env-toy-leaf-litter-a` |
| env-veg-leaf-litter-b | `env-toy-leaf-litter-b` |
| env-veg-lichen-patch | `env-toy-dwarf-lichen-patch-a` |
| env-veg-lily-pads | `env-toy-lily-pads-a` |
| env-veg-lumen-blossom-tree | `env-toy-elf-lumen-blossom-tree-a` |
| env-veg-lumen-hazel | `env-toy-elf-lumen-hazel-a` |
| env-veg-maple-autumn-a | `env-toy-autumn-oak-a` |
| env-veg-maple-autumn-b | `env-toy-autumn-oak-a` |
| env-veg-moon-lily-pads | `env-toy-elf-moon-lily-pads-a` |
| env-veg-moon-willow | `env-toy-elf-moon-willow-a` |
| env-veg-moonbell | `env-toy-elf-moonbell-a` |
| env-veg-moonstone-crystal | owned elsewhere (session) |
| env-veg-moss-patch | `env-toy-moss-patch-a` |
| env-veg-mountain-pine-a | `env-toy-dwarf-mountain-pine-a` |
| env-veg-mountain-pine-a-snow | `env-toy-dwarf-mountain-pine-a-snow` |
| env-veg-mountain-pine-b | `env-toy-dwarf-mountain-pine-b` |
| env-veg-mountain-pine-b-snow | `env-toy-dwarf-mountain-pine-b-snow` |
| env-veg-mushroom-brown | owned elsewhere (session) |
| env-veg-mushroom-cluster | owned elsewhere (session) |
| env-veg-mushroom-glow | owned elsewhere (session) |
| env-veg-mushroom-red | owned elsewhere (session) |
| env-veg-oak-a | `env-toy-oak-a` |
| env-veg-oak-ancient | owned elsewhere (session) |
| env-veg-oak-b | `env-toy-oak-b` |
| env-veg-oak-c | `env-toy-oak-large-a` |
| env-veg-petal-litter | `env-toy-elf-petal-litter-a` |
| env-veg-pine-litter | `env-toy-dwarf-pine-litter-a` |
| env-veg-poppy | `env-toy-poppy-a` |
| env-veg-reeds | `env-toy-reeds-a` |
| env-veg-root-patch | owned elsewhere (session) |
| env-veg-sapling-birch | `env-toy-birch-small-a` |
| env-veg-sapling-oak | `env-toy-oak-small-a` |
| env-veg-sapling-pine | `env-toy-spruce-small-a` |
| env-veg-sapling-silver | `env-toy-elf-silver-sapling-a` |
| env-veg-sapling-spruce | `env-toy-spruce-small-a` |
| env-veg-scorched-oak | owned elsewhere (session) |
| env-veg-silver-grass-a | `env-toy-elf-silver-grass-a` |
| env-veg-silver-grass-b | `env-toy-elf-silver-grass-b` |
| env-veg-silver-reeds | `env-toy-elf-silver-reeds-a` |
| env-veg-silver-roots | owned elsewhere (session) |
| env-veg-silverleaf-tree-a | `env-toy-elf-silverleaf-tree-a` |
| env-veg-silverleaf-tree-b | `env-toy-elf-silverleaf-tree-b` |
| env-veg-snow-grass-a | `env-toy-dwarf-snow-grass-a` |
| env-veg-snow-grass-b | `env-toy-dwarf-snow-grass-b` |
| env-veg-snow-pile-a | owned elsewhere (session) |
| env-veg-snow-pile-b | owned elsewhere (session) |
| env-veg-spirit-lily | `env-toy-elf-spirit-lily-a` |
| env-veg-spore-cap-a | owned elsewhere (session) |
| env-veg-spore-cap-b | owned elsewhere (session) |
| env-veg-spruce-large | `env-toy-spruce-a` |
| env-veg-spruce-large-snow | `env-toy-dwarf-snow-spruce-a` |
| env-veg-spruce-small | `env-toy-spruce-small-a` |
| env-veg-spruce-small-snow | `env-toy-dwarf-snow-spruce-a` |
| env-veg-starberry-bush-a | `env-toy-elf-starberry-bush-a` |
| env-veg-starberry-bush-b | `env-toy-elf-starberry-bush-b` |
| env-veg-starflower | `env-toy-elf-starflower-a` |
| env-veg-starlight-vine-a | owned elsewhere (session): elf |
| env-veg-starlight-vine-b | owned elsewhere (session): elf |
| env-veg-stone-cap | owned elsewhere (session) |
| env-veg-sunflower | `env-toy-sunflower-a` |
| env-veg-tall-grass | `env-toy-tall-grass-a` |
| env-veg-thorn-tree | `env-toy-orc-thorn-tree-a` |
| env-veg-war-ash-patch | `env-toy-war-ash-patch-human-a` |
| env-veg-war-ash-patch-dwarf | `env-toy-war-ash-patch-dwarf-a` |
| env-veg-war-ash-patch-elf | `env-toy-war-ash-patch-elf-a` |
| env-veg-war-branch-pile | `env-toy-war-branch-pile-a` |
| env-veg-war-burnt-bush | `env-toy-war-burnt-bush-a` |
| env-veg-war-burnt-crops | `env-toy-war-burnt-crops-a` |
| env-veg-war-burnt-crops-b | `env-toy-war-burnt-crops-b` |
| env-veg-war-burnt-hedge | `env-toy-war-burnt-hedge-a` |
| env-veg-war-charred-sapling | owned elsewhere (session) |
| env-veg-war-charred-sapling-b | owned elsewhere (session) |
| env-veg-war-fallen-log-a | owned elsewhere (session) |
| env-veg-war-fallen-log-b | owned elsewhere (session) |
| env-veg-war-fallen-log-c | owned elsewhere (session) |
| env-veg-war-fallen-log-dwarf | owned elsewhere (session) |
| env-veg-war-fallen-log-elf | owned elsewhere (session) |
| env-veg-war-scorched-grass | owned elsewhere (session): env-toyorc-grass-scorched |
| env-veg-war-snapped-silverleaf | owned elsewhere (session) |
| env-veg-war-snapped-spruce | owned elsewhere (session) |
| env-veg-war-snapped-tree-a | owned elsewhere (session) |
| env-veg-war-snapped-tree-b | owned elsewhere (session) |
| env-veg-war-stump-a | owned elsewhere (session) |
| env-veg-war-stump-b | owned elsewhere (session) |
| env-veg-war-stump-dwarf | owned elsewhere (session) |
| env-veg-war-stump-elf | owned elsewhere (session) |
| env-veg-war-trampled-crops | `env-toy-war-trampled-crops-a` |
| env-veg-war-trampled-crops-b | `env-toy-war-trampled-crops-b` |
| env-veg-wildmix-a | `env-toy-wildmix-a` |
| env-veg-wildmix-b | `env-toy-wildmix-b` |
| env-veg-willow | `env-toy-willow-a` |

## Greenvale rocks, bush and fern (9)

| old id | replacement |
|---|---|
| env-greenvale-rock-a | `env-toy-rock-boulder-a` |
| env-greenvale-rock-b | `env-toy-rock-outcrop-a` |
| env-greenvale-rock-c | `env-toy-rock-standing-a` |
| env-greenvale-rock-d | `env-toy-rock-group-a` |
| env-greenvale-rock-e | owned elsewhere (session): cliff slab, mountains |
| env-greenvale-rock-f | `env-toy-rock-chunk-a` |
| env-greenvale-rock-g | `env-toy-rock-stepping-a` |
| env-greenvale-bush | `env-toy-berry-bush-a` |
| env-greenvale-fern | `env-toy-fern-a` |

## New batch A assets (36)

- `env-toy-berry-bush-a`
- `env-toy-berry-bush-b`
- `env-toy-birch-a`
- `env-toy-birch-b`
- `env-toy-birch-small-a`
- `env-toy-bluebell-a`
- `env-toy-bramble-a`
- `env-toy-bramble-b`
- `env-toy-buttercup-a`
- `env-toy-cattails-a`
- `env-toy-clover-a`
- `env-toy-daisy-a`
- `env-toy-fern-a`
- `env-toy-fern-b`
- `env-toy-foxglove-a`
- `env-toy-fruit-tree-a`
- `env-toy-hazel-a`
- `env-toy-hazel-b`
- `env-toy-holly-a`
- `env-toy-holly-b`
- `env-toy-lavender-a`
- `env-toy-leaf-litter-a`
- `env-toy-leaf-litter-b`
- `env-toy-lily-pads-a`
- `env-toy-moss-patch-a`
- `env-toy-poppy-a`
- `env-toy-reeds-a`
- `env-toy-rock-boulder-a`
- `env-toy-rock-outcrop-a`
- `env-toy-rock-standing-a`
- `env-toy-rock-stepping-a`
- `env-toy-sunflower-a`
- `env-toy-tall-grass-a`
- `env-toy-wildmix-a`
- `env-toy-wildmix-b`
- `env-toy-willow-a`

## New batch B assets, dwarf realm (20)

- `env-toy-dwarf-alpine-cushion-a`
- `env-toy-dwarf-alpine-willow-a`
- `env-toy-dwarf-alpine-willow-a-snow`
- `env-toy-dwarf-alpine-willow-b`
- `env-toy-dwarf-alpine-willow-b-snow`
- `env-toy-dwarf-edelweiss-a`
- `env-toy-dwarf-frost-birch-a`
- `env-toy-dwarf-frost-birch-a-snow`
- `env-toy-dwarf-frost-fern-a`
- `env-toy-dwarf-frost-heather-a`
- `env-toy-dwarf-frost-heather-b`
- `env-toy-dwarf-gentian-a`
- `env-toy-dwarf-lichen-patch-a`
- `env-toy-dwarf-mountain-pine-a`
- `env-toy-dwarf-mountain-pine-a-snow`
- `env-toy-dwarf-mountain-pine-b`
- `env-toy-dwarf-mountain-pine-b-snow`
- `env-toy-dwarf-pine-litter-a`
- `env-toy-dwarf-snow-grass-a`
- `env-toy-dwarf-snow-grass-b`

## New batch C assets, elf realm (18)

- `env-toy-elf-glow-fern-a`
- `env-toy-elf-glow-moss-a`
- `env-toy-elf-lumen-blossom-tree-a`
- `env-toy-elf-lumen-hazel-a`
- `env-toy-elf-moon-lily-pads-a`
- `env-toy-elf-moon-willow-a`
- `env-toy-elf-moonbell-a`
- `env-toy-elf-petal-litter-a`
- `env-toy-elf-silver-grass-a`
- `env-toy-elf-silver-grass-b`
- `env-toy-elf-silver-reeds-a`
- `env-toy-elf-silver-sapling-a`
- `env-toy-elf-silverleaf-tree-a`
- `env-toy-elf-silverleaf-tree-b`
- `env-toy-elf-spirit-lily-a`
- `env-toy-elf-starberry-bush-a`
- `env-toy-elf-starberry-bush-b`
- `env-toy-elf-starflower-a`

## New batch E assets, building growth (10, not uploaded)

- `env-toy-bldg-moss-strip-a`, `env-toy-bldg-moss-strip-b`, `env-toy-bldg-grass-fringe-a`, `env-toy-bldg-wall-weeds-a`, `env-toy-bldg-shrub-row-a` (human)
- `env-toy-bldg-roof-moss-a`, `env-toy-bldg-roof-moss-b` (human, flat roof patches)
- `env-toy-bldg-moss-strip-elf-a` (elf, silver-teal), `env-toy-bldg-frost-moss-strip-a` (dwarf, rime caps), `env-toy-bldg-ash-weeds-strip-a` (orc, charcoal and grey)

## New tree set (30, uploaded 2026-12-29)

Thirty toy trees (broadleaf and conifer, small, medium and large, five seasons each), generated by `tools/gen/toy_trees.py` in the shapes of the owner-approved concept sheet. This is the future replacement set for the old tree ids above; it was uploaded on 2026-12-29 with the owner's approval (moderation Approved; the asset ids are in `assets/catalog/roblox-vegetation-asset-ids.md` and in each sidecar), but it is not placed in a game place and not checked in Studio, and the four-view renders have not been reviewed yet (owner review pending). Each id has a single trunk box proxy (visual mesh is not collidable).

- `env-toy-broadleaf-small-summer`
- `env-toy-broadleaf-small-spring`
- `env-toy-broadleaf-small-autumn`
- `env-toy-broadleaf-small-snow`
- `env-toy-broadleaf-small-burnt`
- `env-toy-broadleaf-medium-summer`
- `env-toy-broadleaf-medium-spring`
- `env-toy-broadleaf-medium-autumn`
- `env-toy-broadleaf-medium-snow`
- `env-toy-broadleaf-medium-burnt`
- `env-toy-broadleaf-large-summer`
- `env-toy-broadleaf-large-spring`
- `env-toy-broadleaf-large-autumn`
- `env-toy-broadleaf-large-snow`
- `env-toy-broadleaf-large-burnt`
- `env-toy-conifer-small-summer`
- `env-toy-conifer-small-spring`
- `env-toy-conifer-small-autumn`
- `env-toy-conifer-small-snow`
- `env-toy-conifer-small-burnt`
- `env-toy-conifer-medium-summer`
- `env-toy-conifer-medium-spring`
- `env-toy-conifer-medium-autumn`
- `env-toy-conifer-medium-snow`
- `env-toy-conifer-medium-burnt`
- `env-toy-conifer-large-summer`
- `env-toy-conifer-large-spring`
- `env-toy-conifer-large-autumn`
- `env-toy-conifer-large-snow`
- `env-toy-conifer-large-burnt`
