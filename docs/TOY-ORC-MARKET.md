# Toy orc market square (outer orc zone)

Fourteen modules in the toy style of [TOY-ORC-GATE.md](TOY-ORC-GATE.md) for a village square in front of a great hall: brick-red and sandy awnings, dark red-brown timber with iron bands, ivory horns, skull banners, warm amber lights. The square reuses the ground tiles, fire plinths, tall banner and tufts of the gate kit and the horned lookout.

Status: uploaded 2026-12-29 (market (14 models), moderation Approved; ids in assets/catalog/roblox-model-ids-toyorc.md) and loaded by id into a disposable local test place only. Not placed in the Vier Reiche game, not walk-tested. No owner approval of the design is recorded.

## Modules

Ids are `env-toyorc-` plus the name. Exact sizes and triangle counts are in `assets/specs/`.

| Module | Use | Joins |
| --- | --- | --- |
| `stall-awning-red` | open stall, brick-red awning, counter, pot shelf, lantern | free prop, open side -Y |
| `stall-awning-tan` | open stall, sandy canvas, sacks, baskets, fruit | free prop |
| `smithy-wagon` | wagon with lit forge box, anvil, tool rail, red awning, barrel, crate | free prop |
| `forge-stall` | smithy shed, plank roof, front horns, stone furnace with glowing mouth, chimney | free prop |
| `hall-front-door` | walkable hall portal, two cells, stone plinth 3.6 high, arch, three banners, horns | `stonework` at both ends |
| `hall-front-wing` | wall piece, block masonry, timber storey, stake crest | `stonework` at both ends |
| `hall-front-end-left`, `hall-front-end-right` | corner tower with fire basket, horns, banner | `stonework` on the inner side |
| `hall-steps` | four broad steps, 0.9 each, to the plinth | stands against the plinth |
| `lantern-hook-post` | post with hook arm and lantern | free prop |
| `goods-table-pots`, `goods-barrels`, `goods-crates` | table with pots, barrel group, iron-cornered crates | free props |
| `anvil-stone-block` | anvil on a stepped stone block | free prop |

## Rules

- Frame, units, sockets and collider rules are those of the landscape kit; `tools/gen/toy_orc_market_layout.py` is the only source of sizes and colliders, `tools/studio/toy_orc_market_data.luau` is generated from it.
- The hall door passage is 12.4 wide, free up to 6.4 above the floor at 3.6 (the lanterns hang below the arch from 6.95 above it). The steps must stand against the plinth; the check reports a missing wing, end or steps next to a door.
- Barrier colliders (door, wing, ends) end at 3.8 or below (plinth) or at 15 or above.
- Awnings are out of reach and have no collider; posts, counters, shelves and furnace do.
- Meshes named `fire` hold the glow (Neon in Studio). Point lights are not part of the models. The hall interior behind the door is not modelled.

## Composition

`market_square`: the hall front with door, steps, braziers, four wings and two ends; a smith wagon, tan stall and goods on the left; a red stall, lantern post, forge shed with anvil block on the right. Lanes: nothing stands in the way between the start and the steps.

## Commands

```
B="blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python"
$B tools/gen/toy_orc_market.py -- --replace [--only gate-key] [--draft]
py -I tools/gen/toy_orc_market_layout.py --check | --selftest | --write | --check-data | --check-mesh --require-glb
$B tools/gen/toy_orc_market_preview.py -- --views | --scene market_square | --side IMAGE --with NAME
node --test tests/toy-orc-market.test.mjs
```

## Review record

2026-12-29, building agent, renders only (four views per module, composition from third-person eye level, three rounds):
1. Round 1: stalls too far from the camera, banners and plinths blocking the view, black rear boards on stall and furnace, rafters through the cloth.
2. Round 2: closer layout with stalls and wagon beside the path, hall interior light behind the door, awning lifted over the rafters, rear boards and stone added.
3. Round 3: camera moved back, foreground brazier removed, composition reads as a square in front of a hall.

Open: owner verdict, Studio look, walk test, lights, hall interior, doors of the hall, richer ground (stones, green edge tiles) and distant mountains.
