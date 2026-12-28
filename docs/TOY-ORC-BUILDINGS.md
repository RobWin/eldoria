# Toy orc buildings (env-toyorc-house-*, -door-*, -furn-*)

20 models that restyle the old orc settlement in the look of the [toy orc landscape kit](TOY-ORC-LANDSCAPE.md): six enterable houses, a climbable watchtower, a palisade gate, six door leaves, five searchable
containers and the broken gatehouse. Dark beams tied with rope, grey stone feet, blood-red cloth roofs with ragged edges, big tusks and skulls. Same palette, primitives, vertex colours and export rules as the landscape kit.
The style follows private design sheets of the owner; nothing of them is copied, traced or stored in the repository.

**Status (2026-12-28): all 20 models uploaded (ids in assets/catalog/roblox-model-ids-toyorc.md), loaded and placed in a local test place. Not walk-tested, not in any published place. No owner approval is recorded.** In Studio the imported visuals need an extra yaw of 180 degrees, Anchored, CanCollide false and a white MeshPart Color. Old models, uploads and game code are untouched.

## Files and commands

| File | Content |
| --- | --- |
| `tools/gen/toy_orc_buildings_layout.py` | Single source without Blender: reads the old contracts, own roofs, walls and collision boxes, checks, mapping, floor plans |
| `tools/gen/toy_orc_buildings_geo.py` | Building parts: walls, doorways, roofs, fringes, trophies, interior furniture |
| `tools/gen/toy_orc_buildings.py` | One builder per id and the comparison of mesh and collision; writes `.blend`, GLB, spec and (once) the catalogue sidecar |
| `tools/gen/toy_orc_buildings_preview.py` | Renders only; output outside the repository |
| `tools/studio/toy_orc_buildings_data.luau` | Generated data, same schema as the old data files |
| `docs/maps/toy-orc/*.svg` | Generated floor plans of the six houses |
| `tests/toy-orc-buildings.test.mjs` | Layout check, negative selftest, specs, sidecars, design entries, GLB colours and triangles (GLB part skips without exports) |

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_buildings.py -- --replace [--only house-hut-ribs,door-iron]
blender --background --factory-startup --python-exit-code 1 --python tools/gen/toy_orc_buildings_preview.py -- --views | --contact NAME | --inside | --open | --oldnew | --village
py -I tools/gen/toy_orc_buildings_layout.py --check | --selftest | --write | --check-data | --mapping
node tools/scrub-blend-paths.mjs assets/source/env-toyorc-house-*.blend
node --test tests/toy-orc-buildings.test.mjs
```

After a layout change run `--write`, after a geometry change rebuild the ids concerned and renew the table below with `--mapping`.

## What stays the same (contract)

Read from `tools/studio/vr_orchouse_data.luau` and `tools/studio/vr_furniture_data.luau`, so the exchange is meant to be a data swap:

- plot, pivot (middle of the plot, on the ground), front, door points; doorway clear 9 x 11.4 (palisade gate 13 x 13.4);
- `Leaf1` / `Leaf2`, `Body`, `LeafLeft`, `LeafRight`, `LeafLid`, `LeafLow`, `LeafMiddle`, `LeafTop`, hinge points and signs, open angles, slides;
- loot spots, `chestSpot`, ladder and decks of the watchtower, positions and boxes of the fixed furniture.

New: wall, gable, roof, tusk and rib boxes. They belong to the new meshes, so meshes and boxes must be swapped together.

## Rules that are checked

- `--check` (no Blender): doorway free; every leaf sweeps its whole angle without touching a box; loot spots free to 1.3 above in a radius of 1.2 and reachable from the door with a body 5.5 high; outer walls closed;
  headroom; containers open to the front only. `--selftest` breaks these rules on purpose and must be told so each time.
- The build: footprint and height; no solid mesh between 1 and 8.2 above the ground further than 0.62 from a box (1.35 for the broken gatehouse); no box face without a mesh near it; the leaf mesh itself is turned
  through its angle against the house mesh; furniture leaves against body and envelope.
- At most 3000 triangles per mesh, under 64 studs in every direction.
- Meshes named `cloth`, `goods` (small things on tables and shelves) and `fire` have no collision on purpose. `fire` is meant for Neon in Studio.

## Broken gatehouse

`env-toyorc-rampart-gatehouse-broken` does **not** keep the old contract. It has the grid of `env-toyorc-rampart-gatehouse`: three cells, walkway at 16, the same sockets and pivot, so the two can be exchanged for each other.
The old model stands on a 30 high walkway with a corner pivot. Before a swap these need a new layout: the collision entry in `tools/studio/vr_kit_collision.luau:27` and the placement in `tools/studio/vr_realmplace.luau:1609`.
It supersedes the row "none" for `env-ashlands-fortress-gatehouse-broken` in the mapping of docs/TOY-ORC-LANDSCAPE.md; that generated table is left as it is, because it describes the landscape kit alone.

## Old models and their replacements

Sizes are width x depth x height in studs, from the specs of both models.

| Old id | Old size | New id | New size | Triangles | Status | Note |
| --- | --- | --- | --- | --- | --- | --- |
| `env-orchouse-long-hut` | 42 x 21.3 x 30 | `env-toyorc-house-long-hut` | 41.7 x 21.2 x 27.2 | 26159 (17 meshes) | data-only swap | same plot, pivot, door, loot spots and furniture boxes; new wall and roof boxes |
| `env-orchouse-loot-hut` | 21 x 17.5 x 26.7 | `env-toyorc-house-loot-hut` | 21 x 17.2 x 22.6 | 12215 (11 meshes) | data-only swap | same plot, pivot, door, loot spots and furniture boxes; new wall and roof boxes |
| `env-orchouse-chief-hall` | 29.4 x 25.8 x 35.1 | `env-toyorc-house-chief-hall` | 29.3 x 25.5 x 33.8 | 23001 (14 meshes) | data-only swap | same plot, pivot, door, loot spots and furniture boxes; new wall and roof boxes |
| `env-orchouse-watchtower` | 17.9 x 18.8 x 41.2 | `env-toyorc-house-watchtower` | 17.6 x 17.5 x 39.7 | 7373 (6 meshes) | data-only swap | same deck, ladder, parapet and chest spot; new legs, sides and roof boxes |
| `env-orchouse-palisade-gate` | 33.2 x 8.7 x 23.2 | `env-toyorc-house-palisade-gate` | 33.1 x 6.2 x 24.3 | 7163 (5 meshes) | data-only swap | same passage, leaves and door points; palisade now 15 high |
| `env-orchouse-hut-ribs` | 18.7 x 17.8 x 21.3 | `env-toyorc-house-hut-ribs` | 18.6 x 17.5 x 21.9 | 11730 (10 meshes) | data-only swap | same plot, pivot, door, loot spots and furniture boxes; new wall and roof boxes |
| `env-orchouse-hut-steep` | 19.2 x 17.6 x 32.4 | `env-toyorc-house-hut-steep` | 18.4 x 17.5 x 30 | 9536 (10 meshes) | data-only swap | same plot, pivot, door, loot spots and furniture boxes; new wall and roof boxes |
| `env-orchouse-hut-scrap` | 21.4 x 17.3 x 22.5 | `env-toyorc-house-hut-scrap` | 21.2 x 17 x 22.7 | 15423 (10 meshes) | data-only swap | same plot, pivot, door, loot spots and furniture boxes; new wall and roof boxes |
| `env-orchouse-door-l` | 4.5 x 1.8 x 11 | `env-toyorc-door-l` | 4.4 x 0.9 x 11.2 | 1305 (1 mesh) | data-only swap | same hinge line, size and side |
| `env-orchouse-door-r` | 4.5 x 1.8 x 11 | `env-toyorc-door-r` | 4.4 x 0.9 x 11.2 | 1305 (1 mesh) | data-only swap | same hinge line, size and side |
| `env-orchouse-door-iron` | 8.9 x 1.7 x 11.2 | `env-toyorc-door-iron` | 8.8 x 1 x 11.2 | 2539 (1 mesh) | data-only swap | same hinge line, size and side |
| `env-orchouse-door-hide` | 8.9 x 1.6 x 11.2 | `env-toyorc-door-hide` | 8.8 x 1 x 11.2 | 1651 (1 mesh) | data-only swap | same hinge line, size and side |
| `env-orchouse-gate-leaf-l` | 6.5 x 1.8 x 13.3 | `env-toyorc-door-gate-l` | 6.3 x 1 x 13.4 | 1690 (1 mesh) | data-only swap | same hinge line, size and side |
| `env-orchouse-gate-leaf-r` | 6.5 x 1.8 x 13.3 | `env-toyorc-door-gate-r` | 6.3 x 1 x 13.4 | 1690 (1 mesh) | data-only swap | same hinge line, size and side |
| `env-furniture-orc-cupboard` | 3.2 x 1.7 x 5.1 | `env-toyorc-furn-cupboard` | 3.2 x 1.8 x 5.1 | 3841 (3 meshes) | data-only swap | same envelope, leaf names, hinges, angles and slides |
| `env-furniture-orc-chest` | 2.6 x 1.7 x 1.6 | `env-toyorc-furn-chest` | 2.6 x 1.6 x 1.6 | 3131 (2 meshes) | data-only swap | same envelope, leaf names, hinges, angles and slides |
| `env-furniture-orc-crate` | 1.8 x 1.9 x 1.8 | `env-toyorc-furn-crate` | 1.8 x 1.8 x 1.8 | 2088 (2 meshes) | data-only swap | same envelope, leaf names, hinges, angles and slides |
| `env-furniture-orc-barrel` | 1.7 x 1.8 x 2.4 | `env-toyorc-furn-barrel` | 1.7 x 1.7 x 2.4 | 1044 (2 meshes) | data-only swap | same envelope, leaf names, hinges, angles and slides |
| `env-furniture-orc-drawers` | 2.8 x 1.7 x 2.6 | `env-toyorc-furn-drawers` | 2.8 x 1.7 x 2.6 | 3884 (4 meshes) | data-only swap | same envelope, leaf names, hinges, angles and slides |
| `env-ashlands-fortress-gatehouse-broken` | 53.1 x 32.2 x 61.3 | `env-toyorc-rampart-gatehouse-broken` | 50.7 x 25.1 x 35.7 | 14622 (7 meshes) | needs re-layout | 3 cells of 16, walkway 16 instead of 30, pivot in the middle instead of the corner (offset 24, 16) |

## Review record

2026-12-28, building agent, renders only (no Studio): front, side, rear and three-quarter views of all 20 models, houses without roof, cut open and from the door, containers open and closed, a composed village, old beside new,
the chief hall beside the private sheet. Corrected on the way: roof cloth looked like clay tiles, posts pierced the eaves, light showed through door joints, tusks stood in the door sweep. The owner has not reviewed them. Later corrected: see-through gap between the top drawer and the top of the drawers and light through the rear board joints (new deck board, front rail and backing in `Body`).

## Known limits

- The plots are kept, so the houses are narrower and steeper than the clan house of the sheet, and the doorway is square instead of an arch.
- The loot hut has no hearth and is dark inside; it needs a light in Studio.
- In Studio, vertex colours and Neon on `fire` were checked by screenshot. Collision boxes were placed but not walked; door and container movement has not been tried.
- Two layers of `cloth` may be walked through where the ragged edge hangs lower than the eaves box.
- The village of the preview is a composition for judging the style, not a placement plan.
