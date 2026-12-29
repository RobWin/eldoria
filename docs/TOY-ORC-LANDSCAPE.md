# Toy orc landscape kit (env-toyorc-*)

95 modular landscape pieces for the orc realm in a blocky low-poly toy style: bevelled blocks, dark warm timber with rope bindings, pale tusks, violet-grey and basalt stone,
dark red cloth with a pale skull emblem, layered fire and lava. Built from code, no texture: the colour is the vertex attribute `Col` (exported as COLOR_0).
The style follows two private design sheets of the owner; nothing of them is copied, traced or stored in the repository.

**Status (2026-12-28): all 95 modules uploaded (ids in assets/catalog/roblox-model-ids-toyorc.md), loaded and placed in a local test place. A walk test on 2026-12-28 found gaps between colliders and meshes; the colliders were corrected afterwards and checked offline only (`--check-mesh`), not walk-tested again. Not in any published place. No owner approval of the design is recorded.**
In Studio the imported visuals need an extra yaw of 180 degrees, Anchored, CanCollide false and a white MeshPart Color.
The kit is meant to replace the look of the trim-textured `env-ashlands-*` and `env-surprise-orc-*` models later (table "Old models and their replacements"); old files, uploads and game code are untouched.

## Files and commands

| File | Content |
| --- | --- |
| `tools/gen/toy_orc_landscape_layout.py` | Single source without Blender: ids, sizes, grid cells, join sockets, colliders, compositions, sample scene, checks |
| `tools/gen/toy_orc_landscape_mesh.py` | Comparison of colliders and exported meshes behind `--check-mesh`: tolerances, raised surfaces, exemptions with reasons |
| `tools/gen/toy_orc_landscape_geo.py` | Palette and part primitives (chamfered blocks, beams, stakes, ropes, horns, cloth, fire, masonry) |
| `tools/gen/toy_orc_landscape.py` | One builder per id; writes `.blend`, GLB, collision GLB, spec and (once) the catalogue sidecar |
| `tools/gen/toy_orc_landscape_preview.py` | Renders only: views, contact sheets, compositions, scene, comparison with a sheet crop; output outside the repository |
| `tools/studio/toy_orc_landscape_data.luau` | Generated colliders, sockets and sample placements in the Roblox frame |
| `tests/toy-orc-landscape.test.mjs` | Layout check, negative selftest, barrier rule, spec and catalogue entries, GLB colours and triangles (GLB part skips without exports) |

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_landscape.py -- --replace [--only tent-small,campfire]
blender --background --factory-startup --python-exit-code 1 --python tools/gen/toy_orc_landscape_preview.py -- --views | --sheet NAME | --compose | --scene | --gorge [--mountain-blend FILE] | --drawbridge
py -I tools/gen/toy_orc_landscape_layout.py --check | --selftest | --write | --check-data | --check-mesh [--require-glb] [ids] | --mapping
node tools/scrub-blend-paths.mjs assets/source/env-toyorc-*.blend
node --test tests/toy-orc-landscape.test.mjs
```

After a layout change run `--write`, after a geometry change rebuild the ids concerned; the build fails when a mesh is over 3000 triangles, does not reach its join edge,
or differs from the layout size by more than 6 percent (at least 0.7 studs).

## Rules

- 1 Blender unit = 1 stud. Pivot = centre of the footprint on the ground (z = 0), front = -Y in Blender (Roblox front = +Z in the data file, (x, y, z) becomes (x, z, -y)).
- Grid pieces use 16 x 16 cells, turned only in steps of 90 degrees. Two pieces join when their sockets coincide and look at each other: `palisade`, `stonework`, `rampart` and `railing` (centre of the cell edge),
  `walk` (walkable edge at 16) and `lava` (channel port). `--check` fails on an open or mismatching join.
- Collision is boxes only, from the layout; the visual meshes never collide. Barrier tops are <= 3.8 or >= 15 studs, one box per fence segment (docs/CROWN-KIT.md rule).
- `--check-mesh` compares the colliders with `assets/export/*.glb` at body height, 1.5 to 6 above the ground and above every raised surface (`SURFACES` in the mesh script: ramps, decks, walkways, dais, lookouts; up to 2 studs beside it):
  no mesh point more than 1.25 outside the boxes, no upright box face more than 2.0 from the mesh. It fails for all 95 ids and prints one line for each. A module with a walkway edge or a box named like a surface must be listed in `SURFACES`.
  Exports are git-ignored: a missing GLB is a SKIP line, with `--require-glb` an error; use that flag before a delivery.
- Mesh inside a free volume (`clear`) is listed per id and volume. Beyond the 1.25 tolerance it is an error unless `CLEAR_OK` names id, volume, reason and largest distance; that table is empty at the moment.
  Walk-through on purpose, with the reason in the script: the tied-back flaps of `tent-large`, the lower end of the banner of `watchtower`, and the three flat grass ids, which have no collider.
- Not measured: stones below 1.5, mesh more than 6 above the ground or a surface, glow meshes. Stakes of barriers taller than 3.8 count at 3.8, because no barrier top may lie between 3.8 and 15.
- Many colliders were changed after the last Blender build (tables `PART_BOXES` and `LEAN_BOXES` and some main boxes in the layout). The data file and the proxy lists in the specs are current; the `.blend` sources and `*-collision.glb`
  still hold the older boxes, `debris-battle` has no collision GLB yet. Use the data file in Studio. Free volumes made smaller for visible solid parts: breach of `palisade-broken` now 3.3 wide (was 4.4), the seat at the back of `tent-large`,
  the bone heaps in `bone-pit`, and the breach of `rampart-broken`: two fallen beams are solid, the way past the rear one is about 2 wide.
- Walkways are at 16 and are reached by `rampart-stairs` (collider: ramp). No ladders. The lookouts of the two watchtowers are scenery with closed colliders.
- Lava is a non-solid hazard volume; the game must add the damage. Glow meshes are named `fire` or `lava` (material `..._Neon`): set them to Neon in Studio. Their amber tones and dark red rims are vertex colours;
  Neon kept the vertex colours on the lava tee in Studio (2026-12-28).
- The open end faces of `rampart-straight` and `rampart-broken` are plain dark infill: always join them to a tower, a gatehouse or another rampart.
- Stacks: `spire-base` (seat 32), `spire-shaft` (seat 48) and `spire-crown` stand on one another at z 0, 32 and 80, same yaw; together 116.3 high. `--check` fails on a gap, a missing or shifted module, a foot wider than
  its seat or a total height more than 5 percent off 117.5. The spire is scenery, its platform cannot be reached.
- Open lane: `iron-gate` keeps a lane 20 wide and 16 high free over its whole depth (portcullis raised, fixed). `--check` fails when a collider enters the lane.
- Walkable steps (`ground-mound`, the dais of `fire-altar`) rise by at most 1.0 each. The hanging deck of `scaffold-lift` is scenery at 16, above the highest jump.
- Alcove of `ash-cave-mouth`: open, 12 wide; the lava pool at its back is a non-solid hazard volume like the lava pieces. Its rear side is plain rock and belongs against a slope.
- `rope-bridge` hangs from walkway edges at 16, so its lowest point is above the ground on purpose.

## Dependency on the mountain kit

Not in this kit: basalt cliffs, basalt rock, basalt stairs, straight and turned lava channel, spring, pool, cascade and bridge channel. They are ENV-610, 670 to 675 of the mountain kit, which is on main (ids in
`assets/catalog/roblox-volcano-asset-ids.md`). `lava-tee` and `lava-crust-end` use the same port (bed 0.6, half width 6.2). The sample scene names ENV-610, 672, 673 and 674; `--check` knows only their footprint and ports.
The preview loads their meshes with `--mountain-blend FILE`; without it they appear as labelled placeholders. In the data file they carry `external = true`.

## Volcano gorge set

Twelve ids (`GORGE` in the layout): `lantern-post`, `crystal-red-a/b/c`, `grass-dry-a/b`, `drawbridge` with `drawbridge-deck`, `winch`, `rope-railing` with `rope-railing-end`, `sulfur-vent`. The look follows private pictures of the owner,
which are not stored or named in the catalogue. The composition `gorge` (also in the sample scene, group `gorge`) joins the bridge to ENV-672, 610 and 674.

- `drawbridge` brings its own piece of channel (bed 0.6, half width 6.2, lava ports at -X and +X); the path runs along Y, 4.4 up over steps and down again. The rope ends, the pulley ropes and the deck are not part of the frame mesh.
- `drawbridge-deck` is a separate leaf with its pivot on the hinge line. Data file: `leaves` (hinge, `axis = "x"`, `sign`, `openAngle` 78 = raised, 0 = lowered), `ropes` (anchor in the frame, point in the leaf; the game must draw them) and
  `states.lowered` / `states.raised` with one deck collider each. Use exactly one state; turning the deck and moving a player off it is game logic that does not exist yet.
- `--check` turns the deck box in steps of 2 degrees against every frame collider, walks the lowered bridge (steps at most 1.0, no gap) and requires the raised one to close all 16 studs up to the highest jump. The build repeats the turn with the
  meshes in steps of 3 degrees. The mast colliders are 3 wide, wider than the timber, so that nobody can walk round a raised deck.
- `rope-railing` joins at the cell edges (`railing`); `rope-railing-end` is needed because the rope would otherwise end in the air. Collider 3.7 high, so it can be jumped over.
- `winch` is one static mesh: the crank does not turn on its own. `sulfur-vent` has no steam, that is a particle effect for the game. The crystals and the grass do not glow; `crystal-red-*` are small accents, the large red cluster is ENV-612.
- No basalt ledges or steps were added: ENV-616 and ENV-664 to 670 of the mountain kit have them. Not covered: the flat paved stone path of the pictures (`ground-path` is trodden earth with slabs).

## Sample scene

`LAY.scene()`, 600 x 600 studs, meant for the world centre X = 6000, Z = -2000 (not placed): basalt fortress with gatehouse, one breached wall, wall walk and three stairs; camp A inside a closed palisade ring with gate
and watchtower; camp B behind a stone fence (each camp: a fire and three tents); lava channel with tee, crusted end and rope bridge crossing; war zone with broken palisade, burnt wagon and tower, catapult and debris; a path with ash tiles.
Group `landmarks`: the toy versions of the old landmarks and props, one of each, on the free ground (spire at 236, 256).
Composition proofs: `fence_run`, `stone_run`, the closed `palisade_ring` and the stacked `spire`. The scene uses flat ground; terrain, enemies and loot are not part of it.

## Modules

Sizes are width x depth x top height in studs including spikes, horns and banners. 95 ids, 306308 triangles in total.

| Id | Size | Cells | Triangles | Sockets | Colliders |
| --- | --- | --- | --- | --- | --- |
| `env-toyorc-ground-ash-a` | 16 x 16 x 1.1 | 1x1 | 390 | - | 1: ground |
| `env-toyorc-ground-ash-b` | 16 x 16 x 0.9 | 1x1 | 1180 | - | 1: ground |
| `env-toyorc-ground-cracked` | 16 x 16 x 1.4 | 1x1 | 742 (2 meshes) | - | 1: ground |
| `env-toyorc-ground-path` | 16 x 16 x 1.3 | 1x1 | 872 | - | 1: ground |
| `env-toyorc-ground-mound` | 14.1 x 14.1 x 2.3 | 1x1 | 996 | - | 3: mound 1, mound 2, mound 3 |
| `env-toyorc-rock-small` | 7.6 x 6.2 x 3.7 | free | 314 | - | 1: rocks |
| `env-toyorc-rock-spikes` | 10.1 x 8.2 x 11 | free | 314 | - | 8: spikes, spike 1, spike 2, spike 3 ... |
| `env-toyorc-tree-dead-a` | 14.4 x 9.1 x 19.4 | free | 850 | - | 2: trunk, branch 1 |
| `env-toyorc-tree-dead-b` | 9.3 x 8.1 x 15.2 | free | 796 | - | 1: trunk |
| `env-toyorc-tree-burnt` | 8.4 x 8.2 x 15.4 | free | 726 (2 meshes) | - | 1: trunk |
| `env-toyorc-stump-axe` | 6.6 x 6.4 x 6.1 | free | 603 | - | 2: stump, axe 1 |
| `env-toyorc-log-fallen` | 16.5 x 7.4 x 7.2 | free | 600 | - | 10: log, branch 2, branch 3, branch 7 ... |
| `env-toyorc-palisade-straight` | 16.4 x 4.5 x 17 | 1x1 | 1606 | palisade | 1: palisade |
| `env-toyorc-palisade-tall` | 16.4 x 6.1 x 23.2 | 1x1 | 2410 | palisade | 1: palisade |
| `env-toyorc-palisade-corner` | 10.9 x 11 x 18.6 | 1x1 | 1984 | palisade | 3: palisade left, palisade back, footing 1 |
| `env-toyorc-palisade-end` | 12.4 x 5 x 16.9 | 1x1 | 1847 | palisade | 2: palisade, footing 1 |
| `env-toyorc-palisade-gate` | 32.4 x 10.7 x 28.9 | 2x1 | 9739 (5 meshes) | palisade | 10: gate pier left, gate pier right, palisade left, palisade right ... |
| `env-toyorc-palisade-broken` | 16.4 x 9.2 x 17 | 1x1 | 1926 | palisade | 7: palisade, palisade stubs, stake 1, stake 2 ... |
| `env-toyorc-spike-row` | 16 x 6.6 x 5.4 | 1x1 | 1394 | - | 1: spikes |
| `env-toyorc-cheval` | 10.8 x 5.8 x 6 | free | 1749 | - | 1: cheval |
| `env-toyorc-stonework-low` | 16 x 5.3 x 5.2 | 1x1 | 702 | stonework | 1: stonework |
| `env-toyorc-stonework-high` | 16 x 5.5 x 17.4 | 1x1 | 1078 | stonework | 1: stonework |
| `env-toyorc-stonework-spiked` | 16 x 5.8 x 20.5 | 1x1 | 1102 | stonework | 1: stonework |
| `env-toyorc-rampart-straight` | 16 x 16.5 x 24.6 | 1x1 | 2410 | rampart, walk | 7: body, parapet, merlon 1, merlon 2 ... |
| `env-toyorc-rampart-broken` | 16 x 21.6 x 24 | 1x1 | 4394 (2 meshes) | rampart, walk | 10: body left, body right, rubble, parapet left ... |
| `env-toyorc-rampart-tower` | 21.2 x 21.2 x 38 | 1x1 | 7140 (3 meshes) | rampart, walk | 11: body, parapet front, parapet right, post 1 ... |
| `env-toyorc-rampart-gatehouse` | 53.2 x 24.2 x 35.6 | 3x1 | 17855 (7 meshes) | rampart, walk | 27: gate block left, gate block right, gate deck, parapet ... |
| `env-toyorc-rampart-stairs` | 17.3 x 33.2 x 19.5 | 1x2 | 2744 | walk | 22: ramp, kerb left, kerb right, support 1 ... |
| `env-toyorc-platform` | 17.4 x 17.4 x 21.1 | 1x1 | 3136 (2 meshes) | walk | 13: deck, leg 1, leg 2, leg 3 ... |
| `env-toyorc-rope-bridge` | 12 x 33 x 21.6 | 1x2 | 3612 (2 meshes) | walk | 24: deck 1, deck 2, deck 3, deck 4 ... |
| `env-toyorc-watchtower` | 22.6 x 22.9 x 39.1 | 1x1 | 7551 (4 meshes) | - | 27: tower base, lookout, roof eaves, roof ... |
| `env-toyorc-watchtower-stone` | 22.5 x 22.3 x 39 | 1x1 | 7417 (4 meshes) | - | 20: tower base, lookout, roof eaves, roof ... |
| `env-toyorc-watchtower-burnt` | 19 x 18.5 x 25 | 1x1 | 5151 (3 meshes) | - | 34: ruin top, charred part 1, charred part 2, charred part 3 ... |
| `env-toyorc-tent-small` | 15.6 x 15.9 x 14.2 | free | 2453 | - | 8: cloth left, cloth right, back cloth, front cloth left 1 ... |
| `env-toyorc-tent-large` | 29.8 x 28.7 x 24.9 | free | 6919 (3 meshes) | - | 10: hide 1, hide 2, hide 3, hide 4 ... |
| `env-toyorc-tent-leanto` | 14.9 x 12.4 x 11.9 | free | 2966 (2 meshes) | - | 9: hide roof, post left, post right, supplies ... |
| `env-toyorc-market-stall` | 14.4 x 10.6 x 12.8 | free | 6202 (3 meshes) | - | 15: counter, post 1, post 2, post 3 ... |
| `env-toyorc-campfire` | 8 x 8.6 x 7 | free | 1704 (2 meshes) | - | 2: stones, log 1 |
| `env-toyorc-fire-basket` | 4 x 4.4 x 8.4 | free | 1388 (2 meshes) | - | 1: basket |
| `env-toyorc-torch-post` | 2.8 x 2.8 x 11.4 | free | 1010 (2 meshes) | - | 1: post |
| `env-toyorc-totem` | 9.5 x 5.2 x 17.8 | free | 2051 | - | 1: totem |
| `env-toyorc-skull-post` | 3.4 x 3 x 9.2 | free | 941 | - | 1: post |
| `env-toyorc-bone-pile` | 6.5 x 5.1 x 3.5 | free | 3688 (2 meshes) | - | 2: bones, bones 1 |
| `env-toyorc-ribcage` | 15 x 21 x 12.3 | free | 2391 | - | 16: skull, rib 1, rib 2, rib 3 ... |
| `env-toyorc-weapon-rack` | 9.4 x 3.8 x 8.8 | free | 1611 | - | 1: rack |
| `env-toyorc-war-drum` | 5.4 x 5.4 x 6.2 | free | 2196 | - | 1: drum |
| `env-toyorc-gong` | 10.5 x 4 x 10.2 | free | 1304 | - | 1: gong |
| `env-toyorc-clan-banner` | 11.3 x 3.4 x 17.5 | free | 1401 | - | 2: pole, cloth 1 |
| `env-toyorc-pennant-string` | 18.2 x 2.8 x 13.6 | free | 1770 | - | 2: pole left, pole right |
| `env-toyorc-crate-stack` | 7.4 x 5.4 x 7 | free | 2742 | - | 2: crates low, crate top |
| `env-toyorc-barrel` | 3.9 x 3.9 x 4.6 | free | 356 | - | 1: barrel |
| `env-toyorc-sacks` | 6 x 4.4 x 4.2 | free | 789 | - | 1: sacks |
| `env-toyorc-anvil` | 5.5 x 4 x 5.4 | free | 606 | - | 1: anvil |
| `env-toyorc-cauldron` | 8.2 x 7.9 x 11.7 | free | 2064 (2 meshes) | - | 4: cauldron, tripod 1, tripod 2, tripod 3 |
| `env-toyorc-wagon-burnt` | 17.8 x 11.9 x 9.6 | free | 6874 (4 meshes) | - | 15: wagon, wagon part 1, wagon part 2, wagon part 3 ... |
| `env-toyorc-catapult-broken` | 13.5 x 21.7 x 10.1 | free | 2586 | - | 10: frame, catapult part 2, catapult part 3, catapult part 4 ... |
| `env-toyorc-debris-battle` | 12.8 x 11.1 x 6.6 | free | 3094 (2 meshes) | - | 18: debris 1, debris 5, debris 6, debris 7 ... |
| `env-toyorc-lava-tee` | 32.6 x 32.6 x 10 | 2x2 | 1853 (2 meshes) | lava | 12: bed, bank left, bank back right, bank front right ... |
| `env-toyorc-lava-crust-end` | 31 x 16.6 x 6.5 | 2x1 | 1381 (2 meshes) | lava | 15: bed, bank left, bank right, crust ... |
| `env-toyorc-spire-base` | 39.3 x 42.2 x 35.9 | free | 5034 (3 meshes) | stack | 36: crag low, crag foot 1, crag foot 2, crag foot 3 ... |
| `env-toyorc-spire-shaft` | 16.9 x 16.4 x 48.1 | free | 3856 (3 meshes) | stack | 5: shaft foot 1, shaft foot 2, shaft foot 3, shaft low ... |
| `env-toyorc-spire-crown` | 19.9 x 22.6 x 36.3 | free | 7096 (4 meshes) | stack | 15: neck, crown, claws, claw foot 4 ... |
| `env-toyorc-obsidian-shards` | 16.4 x 19.2 x 18.4 | free | 722 | - | 21: shards 1, shards 2, shard 1, shard 2 ... |
| `env-toyorc-basalt-columns` | 27.7 x 29.7 x 21.1 | free | 2336 | - | 27: columns core, columns middle 1, columns middle 2, columns foot 1 ... |
| `env-toyorc-ash-boulder` | 19 x 15.5 x 7.4 | free | 613 | - | 9: boulder 1, boulder 2, boulder foot 1, boulder foot 2 ... |
| `env-toyorc-lava-crust-rock` | 22.8 x 16.9 x 3.8 | free | 1459 (2 meshes) | - | 16: crust, crust rock 1, crust rock 2, crust rock 3 ... |
| `env-toyorc-pyre` | 15.8 x 16.6 x 12.2 | free | 3987 (3 meshes) | - | 6: logs, post, pyre part 1, pyre part 2 ... |
| `env-toyorc-war-table` | 12.5 x 4.9 x 4.8 | free | 2239 (2 meshes) | - | 4: table, bench left, bench right, goods 1 |
| `env-toyorc-siege-ram` | 11.5 x 33.6 x 14 | free | 7428 (3 meshes) | - | 26: ram chassis, ram trunk, ram roof, ram part 1 ... |
| `env-toyorc-scaffold-lift` | 17.5 x 14.1 x 39.2 | free | 8992 (4 meshes) | - | 18: post 1, post 2, post 3, post 4 ... |
| `env-toyorc-obsidian-ring` | 36.3 x 35.3 x 17 | free | 2914 (2 meshes) | - | 33: pedestal, stone 1, stone 2, stone 3 ... |
| `env-toyorc-prison-cage` | 10.6 x 11.1 x 15.8 | free | 6893 (3 meshes) | - | 1: cage |
| `env-toyorc-gibbet-cage` | 13.6 x 7.3 x 20.4 | free | 4617 (2 meshes) | - | 3: post, cairn, cage |
| `env-toyorc-iron-gate` | 62.4 x 19.6 x 39.8 | free | 20217 (8 meshes) | - | 18: gate tower left, gate tower right, stakes left, stakes right ... |
| `env-toyorc-loot-chest` | 4.8 x 3.5 x 3.2 | free | 2995 (2 meshes) | - | 1: chest |
| `env-toyorc-giant-skull` | 33.4 x 31.3 x 25.1 | free | 2095 (2 meshes) | - | 26: skull, cheekbones, skull rear, skull part 1 ... |
| `env-toyorc-fire-altar` | 20.9 x 20.6 x 13.7 | free | 5612 (3 meshes) | - | 10: dais 1, dais 2, pedestal, pillar 1 ... |
| `env-toyorc-forge-pit` | 23 x 17.3 x 10.3 | free | 6709 (4 meshes) | - | 13: pit rim, gantry left, gantry right, bellows ... |
| `env-toyorc-ash-cave-mouth` | 48.6 x 29.2 x 25 | free | 4974 (3 meshes) | - | 34: cliff left 1, cliff left 2, cliff left foot 1, cliff left foot 2 ... |
| `env-toyorc-bone-pit` | 31 x 32.8 x 15.7 | free | 10193 (4 meshes) | - | 33: pit bed, plank ramp, rim 1, rim 2 ... |
| `env-toyorc-catapult` | 10.3 x 23.5 x 20.7 | free | 4801 (2 meshes) | - | 5: frame, uprights, catapult part 1, catapult part 3 ... |
| `env-toyorc-spiked-tower` | 28.8 x 28.8 x 56.7 | free | 16004 (7 meshes) | - | 16: tower low, tower porch, tower foot, tower middle ... |
| `env-toyorc-grass-scorched` | 16.9 x 16 x 1.8 | free | 1109 | - | none |
| `env-toyorc-lantern-post` | 3.4 x 3.4 x 9.3 | free | 1366 (2 meshes) | - | 1: post |
| `env-toyorc-crystal-red-a` | 6.7 x 5.9 x 4.7 | free | 200 | - | 2: crystals, crystal 1 |
| `env-toyorc-crystal-red-b` | 6 x 4 x 5 | free | 136 | - | 2: crystals, crystal 1 |
| `env-toyorc-crystal-red-c` | 6.2 x 4.2 x 2.9 | free | 226 | - | 1: crystals |
| `env-toyorc-grass-dry-a` | 3.9 x 3.8 x 2.6 | free | 117 | - | none |
| `env-toyorc-grass-dry-b` | 6.5 x 5.1 x 2.4 | free | 453 | - | none |
| `env-toyorc-drawbridge` | 16.6 x 32 x 21.2 | 1x2 | 7237 (4 meshes) | lava | 22: bed, abutment near, deck rest, abutment far ... |
| `env-toyorc-drawbridge-deck` | 9 x 15 x 1 | leaf | 1480 | - | 1: deck |
| `env-toyorc-winch` | 8.2 x 4.2 x 6.4 | free | 1472 | - | 3: plinth, winch, crank 1 |
| `env-toyorc-rope-railing` | 16 x 2.6 x 4.6 | 1x1 | 1668 | railing | 1: railing |
| `env-toyorc-rope-railing-end` | 9.4 x 2.6 x 4.6 | 1x1 | 900 | railing | 1: railing |
| `env-toyorc-sulfur-vent` | 10.1 x 8.7 x 3.8 | free | 488 | - | 2: vent low, vent high |

## Old models and their replacements

Plant modules named here (`fungus-*`, `root-arch`, `vine-wall-*`) belong to the plant kit, [TOY-ORC-PLANTS.md](TOY-ORC-PLANTS.md).

Generated by `py -I tools/gen/toy_orc_landscape_layout.py --mapping` (data: `MAPPING` in that file). The test compares the table with that output and with all sidecars `env-ashlands-*`, `env-surprise-orc-*` and the burnt, ash and ember `env-veg-*`
(92 ids; there are no `env-bldg-ash-*` sidecars, the building plants are called `env-veg-bldg-ash-*`).

- Pivot offset: position of the new pivot in the frame of the old model (Blender x, y in studs, z = 0). New position = old position + offset turned by the old yaw; in Roblox (x, y) becomes (x, 0, -y). Fronts are the same (-Y in Blender).
- `drop-in`: same role, fits the old place without moving a neighbour, at least two thirds of the old height. It is a statement about size and pivot only; nothing has been swapped or tested in Studio. Colliders differ, so check each place.
- `needs re-layout`: other grid, length, height or walkway level; the place has to be planned again.
- `no replacement yet`, `excluded`: the owner in brackets is responsible, nothing here is forced to match.

Counts: 32 drop-in, 14 needs re-layout, 43 no replacement yet, 3 excluded.

**"All old models" is not finished.** `env-orchouse-*` (14 sidecars) and `env-furniture-orc-*` (5 sidecars) are not covered here and have no owner: the coordinator must assign them. Also open: the broken fortress gatehouse, the burnt
and ash ground vegetation (vegetation session), the volcano cone and rim (volcano session) and the lava bank (mountain kit, on main).

| Old id | Old size | New id | New size | Pivot offset (x, y) | Status | Note |
| --- | --- | --- | --- | --- | --- | --- |
| `env-ashlands-ash-boulder` | 19.1 x 16.1 x 8.1 | `env-toyorc-ash-boulder` | 19 x 15.5 x 7.4 | 0, 0 | drop-in | - |
| `env-ashlands-banner-post` | 15 x 6 x 19.1 | `env-toyorc-clan-banner` | 11.3 x 3.4 x 17.5 | 0, 0 | drop-in | 3.7 narrower |
| `env-ashlands-basalt-columns` | 29.4 x 32.2 x 24.2 | `env-toyorc-basalt-columns` | 27.7 x 29.7 x 21.1 | 0, 0 | drop-in | - |
| `env-ashlands-bone-spike-fence` | 16 x 3.9 x 8.8 | `env-toyorc-spike-row` | 16 x 6.6 x 5.4 | 8, 0 | needs re-layout | same 16 stud length but only 5.4 high; palisade-straight where a high fence is wanted |
| `env-ashlands-dead-tree-a` | 27.3 x 14.5 x 43.2 | `env-toyorc-tree-dead-a` | 14.4 x 9.1 x 19.4 | 0, 0 | needs re-layout | less than half the height; place more trees |
| `env-ashlands-dead-tree-b` | 24.1 x 15 x 26.4 | `env-toyorc-tree-burnt` | 8.4 x 8.2 x 15.4 | 0, 0 | needs re-layout | smaller, without the fallen splinter |
| `env-ashlands-fortress-corner-tower` | 36.1 x 31.9 x 63.6 | `env-toyorc-rampart-tower` | 21.2 x 21.2 x 38 | 16, 16 | needs re-layout | old walkway at 30, new at 16 |
| `env-ashlands-fortress-gatehouse` | 52.4 x 32.3 x 60.9 | `env-toyorc-rampart-gatehouse` | 53.2 x 24.2 x 35.6 | 24, 16 | needs re-layout | old walkway at 30, new at 16; new passage is open |
| `env-ashlands-fortress-gatehouse-broken` | 53.1 x 32.2 x 61.3 | - | - | - | no replacement yet (owner: this kit, not commissioned; rampart-broken covers only a breached wall cell) | - |
| `env-ashlands-fortress-palisade-corner` | 29.1 x 28.8 x 41.5 | `env-toyorc-palisade-corner` | 10.9 x 11 x 18.6 | 16, 16 | needs re-layout | one 16 stud cell instead of two |
| `env-ashlands-fortress-palisade-end` | 31.7 x 25.3 x 34.1 | `env-toyorc-palisade-end` | 12.4 x 5 x 16.9 | 8, 16 | needs re-layout | one 16 stud cell instead of two |
| `env-ashlands-fortress-spike-row` | 16 x 9.8 x 12.7 | `env-toyorc-spike-row` | 16 x 6.6 x 5.4 | 8, 5 | needs re-layout | same length, 5.4 instead of 12.5 high |
| `env-ashlands-fortress-wall` | 48 x 30 x 46.8 | `env-toyorc-rampart-straight` | 16 x 16.5 x 24.6 | 24, 16 | needs re-layout | three pieces at offsets x 8, 24, 40; walkway at 16 instead of 30 |
| `env-ashlands-fortress-wall-broken` | 48 x 33.5 x 47.3 | `env-toyorc-rampart-broken` | 16 x 21.6 x 24 | 24, 16 | needs re-layout | with rampart-straight at x 8 and 40 |
| `env-ashlands-fortress-wall-stair` | 48 x 34.2 x 46.8 | `env-toyorc-rampart-straight`, `env-toyorc-rampart-stairs` | 16 x 16.5 x 24.6; 17.3 x 33.2 x 19.5 | 24, 16 | needs re-layout | three wall pieces; the stairs dock from behind and need 32 studs of depth |
| `env-ashlands-hide-tent` | 14.3 x 14.3 x 12.7 | `env-toyorc-tent-small` | 15.6 x 15.9 x 14.2 | 0, 0 | drop-in | - |
| `env-ashlands-lava-bank` | 16.2 x 18 x 6.6 | - | - | - | excluded (mountain kit lava, ENV-610 and 672 to 675, on main: assets/catalog/roblox-volcano-asset-ids.md) | - |
| `env-ashlands-lava-crust-rock` | 21.7 x 16.7 x 4.4 | `env-toyorc-lava-crust-rock` | 22.8 x 16.9 x 3.8 | 0, 0 | drop-in | - |
| `env-ashlands-obsidian-shards` | 18.3 x 20.9 x 19.3 | `env-toyorc-obsidian-shards` | 16.4 x 19.2 x 18.4 | 0, 0 | drop-in | - |
| `env-ashlands-obsidian-spire` | 40.2 x 44.8 x 117.5 | `env-toyorc-spire-base`, `env-toyorc-spire-shaft`, `env-toyorc-spire-crown` | 39.3 x 42.2 x 35.9; 16.9 x 16.4 x 48.1; 19.9 x 22.6 x 36.3 | 24.7, 23.7 | drop-in | three modules at z 0, 32 and 80 (composition `spire`) |
| `env-ashlands-pyre` | 15.9 x 16.1 x 12.3 | `env-toyorc-pyre` | 15.8 x 16.6 x 12.2 | 0, 0 | drop-in | - |
| `env-ashlands-volcano-cone` | 114.8 x 114.4 x 60 | - | - | - | excluded (volcano session) | - |
| `env-ashlands-volcano-rim` | 50.6 x 31.3 x 17 | - | - | - | excluded (volcano session) | - |
| `env-ashlands-war-drum` | 7.6 x 7.8 x 6 | `env-toyorc-war-drum` | 5.4 x 5.4 x 6.2 | 0, 0 | drop-in | - |
| `env-ashlands-war-gate` | 148.3 x 32 x 54.9 | `env-toyorc-palisade-gate`, `env-toyorc-palisade-tall`, `env-toyorc-watchtower` | 32.4 x 10.7 x 28.9; 16.4 x 6.1 x 23.2; 22.6 x 22.9 x 39.1 | 72, 16 | needs re-layout | offset of the gate; wings from palisade pieces, watch platform as watchtower |
| `env-surprise-orc-armoury-rack` | 9.7 x 1.7 x 8.6 | `env-toyorc-weapon-rack` | 9.4 x 3.8 x 8.8 | 0, 0 | drop-in | 2 deeper: keep 1 stud from a wall behind it |
| `env-surprise-orc-ash-cave-mouth` | 46.7 x 29.4 x 24.5 | `env-toyorc-ash-cave-mouth` | 48.6 x 29.2 x 25 | 0, 0 | drop-in | alcove is now open, old collider was closed |
| `env-surprise-orc-barrel` | 3.6 x 3.5 x 3.7 | `env-toyorc-barrel` | 3.9 x 3.9 x 4.6 | 0, 0 | drop-in | - |
| `env-surprise-orc-bone-pit` | 32.9 x 34.9 x 15.8 | `env-toyorc-bone-pit` | 31 x 32.8 x 15.7 | 0, 0 | drop-in | ramp now at the front, old ramp at the left |
| `env-surprise-orc-burnt-wagon` | 17.9 x 29.9 x 9 | `env-toyorc-wagon-burnt` | 17.8 x 11.9 x 9.6 | 0, 0 | needs re-layout | long axis along x instead of y: turn by 90 degrees; shorter |
| `env-surprise-orc-catapult` | 10.7 x 22.7 x 20.7 | `env-toyorc-catapult` | 10.3 x 23.5 x 20.7 | 0, -1.3 | drop-in | arm drawn back, old arm leaned to the front |
| `env-surprise-orc-fire-altar` | 21.7 x 20.2 x 10.8 | `env-toyorc-fire-altar` | 20.9 x 20.6 x 13.7 | 0, 0 | drop-in | - |
| `env-surprise-orc-forge-pit` | 23.6 x 19.1 x 9.3 | `env-toyorc-forge-pit` | 23 x 17.3 x 10.3 | 0, 0 | drop-in | - |
| `env-surprise-orc-giant-skull` | 34.3 x 31 x 25.6 | `env-toyorc-giant-skull` | 33.4 x 31.3 x 25.1 | 0, 0 | drop-in | - |
| `env-surprise-orc-gibbet-cage` | 15.4 x 8.4 x 19.9 | `env-toyorc-gibbet-cage` | 13.6 x 7.3 x 20.4 | 3, 0 | drop-in | post stays in place |
| `env-surprise-orc-iron-gate` | 62.6 x 19.8 x 39.9 | `env-toyorc-iron-gate` | 62.4 x 19.6 x 39.8 | 0, 0 | drop-in | lane centred and always open; old lane centre about x -1.5 |
| `env-surprise-orc-loot-chest` | 4.6 x 3 x 3.1 | `env-toyorc-loot-chest` | 4.8 x 3.5 x 3.2 | 0, 0 | drop-in | - |
| `env-surprise-orc-obsidian-ring` | 39.3 x 35.3 x 17.1 | `env-toyorc-obsidian-ring` | 36.3 x 35.3 x 17 | 0, 0 | drop-in | - |
| `env-surprise-orc-prison-cage` | 10.7 x 10.7 x 15.7 | `env-toyorc-prison-cage` | 10.6 x 11.1 x 15.8 | 0, 0 | drop-in | - |
| `env-surprise-orc-raider-tent` | 26.2 x 24.2 x 15.4 | `env-toyorc-tent-small`, `env-toyorc-crate-stack`, `env-toyorc-barrel`, `env-toyorc-campfire` | 15.6 x 15.9 x 14.2; 7.4 x 5.4 x 7; 3.9 x 3.9 x 4.6; 8 x 8.6 x 7 | 0, 0 | needs re-layout | old model is a whole camp corner; set the props one by one |
| `env-surprise-orc-scaffold-lift` | 17.9 x 14.3 x 39.3 | `env-toyorc-scaffold-lift` | 17.5 x 14.1 x 39.2 | 0, 0 | drop-in | free to walk through below, old collider was closed |
| `env-surprise-orc-siege-ram` | 11.4 x 35.4 x 13.9 | `env-toyorc-siege-ram` | 11.5 x 33.6 x 14 | 0, -0.9 | drop-in | - |
| `env-surprise-orc-skull-totem` | 14.4 x 13.2 x 23.8 | `env-toyorc-totem` | 9.5 x 5.2 x 17.8 | 0, 0 | drop-in | 6 lower and narrower |
| `env-surprise-orc-spiked-tower` | 29.8 x 30.6 x 57.6 | `env-toyorc-spiked-tower` | 28.8 x 28.8 x 56.7 | 0, 0 | drop-in | - |
| `env-surprise-orc-war-brazier` | 8.9 x 9 x 11.7 | `env-toyorc-fire-basket` | 4 x 4.4 x 8.4 | 0, 0 | drop-in | smaller, 8.4 instead of 11.7 high |
| `env-surprise-orc-war-table` | 12.5 x 5.4 x 3.7 | `env-toyorc-war-table` | 12.5 x 4.9 x 4.8 | 0, 0 | drop-in | - |
| `env-veg-ash-fern` | 5.9 x 5.9 x 1.1 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ash-grass-a` | 3.1 x 3.1 x 2.2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ash-grass-b` | 2.7 x 2.9 x 2.4 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ash-grass-c` | 5.3 x 5.8 x 2.5 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ash-scrub-a` | 8.5 x 9.2 x 5.2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ash-scrub-b` | 11.5 x 12 x 8 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-bldg-ash-creeper-wall` | 20.8 x 2.2 x 13.3 | `env-toyorc-vine-wall-a` | 16.5 x 2.4 x 14.4 | 0, 0 | drop-in | 4 narrower: one 16 stud cell; no collider, hangs on the piece behind it; variant vine-wall-b |
| `env-veg-bldg-ash-weeds-strip` | 16.5 x 1.9 x 1 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-charred-roots` | 10.9 x 12.3 x 1.5 | `env-toyorc-root-arch` | 25.6 x 7.9 x 17 | 0, 0 | needs re-layout | a 17 high arch as a landmark instead of a flat root patch: not for scattering, place single ones by hand |
| `env-veg-charred-tree-a` | 20 x 18.3 x 32.4 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-charred-tree-b` | 23.8 x 26.3 x 21.9 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-cinder-litter` | 8.8 x 7.8 x 0.2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ember-bloom` | 6 x 5.3 x 2.4 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ember-crust` | 10.9 x 10.3 x 0.6 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ember-crystal` | 6.6 x 6.5 x 4.7 | `env-toyorc-crystal-red-a` | 6.7 x 5.9 x 4.7 | 0, 0 | drop-in | red and not glowing instead of orange-gold; variants crystal-red-b and crystal-red-c |
| `env-veg-ember-reeds` | 9.4 x 9.5 x 5.6 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ember-thorn-a` | 7.9 x 7.7 x 4.1 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ember-thorn-b` | 11 x 11.3 x 5.2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-ember-thorn-c` | 12.2 x 13.1 x 6.8 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-fire-cap-a` | 5 x 4.7 x 1.8 | `env-toyorc-fungus-ember-a` | 5 x 4.1 x 2.9 | 0, 0 | drop-in | 1 higher |
| `env-veg-fire-cap-b` | 5 x 4.5 x 1.8 | `env-toyorc-fungus-ember-b` | 5.6 x 4.4 x 2.1 | 0, 0 | drop-in | - |
| `env-veg-scorched-oak` | 32.5 x 37.9 x 30.7 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-thorn-tree` | 33.8 x 33.7 x 24.7 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-ash-patch` | 12 x 11.4 x 0.5 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-ash-patch-dwarf` | 11.7 x 12 x 0.5 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-ash-patch-elf` | 11.8 x 11.3 x 0.5 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-branch-pile` | 7.1 x 6.9 x 2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-burnt-bush` | 10.6 x 11.6 x 5.2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-burnt-crops` | 12 x 8.9 x 1.2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-burnt-crops-b` | 10 x 7 x 1.2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-burnt-hedge` | 18.9 x 18.1 x 4.3 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-charred-sapling` | 4 x 3.5 x 11.9 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-charred-sapling-b` | 3.8 x 3.4 x 8 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-fallen-log-a` | 17 x 11.1 x 3.3 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-fallen-log-b` | 11.7 x 7.6 x 2.5 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-fallen-log-c` | 24 x 15.9 x 3.9 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-fallen-log-dwarf` | 18.4 x 12.2 x 2.2 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-fallen-log-elf` | 15.5 x 10.2 x 3.1 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-scorched-grass` | 17.9 x 16.6 x 0.5 | `env-toyorc-grass-scorched` | 16.9 x 16 x 1.8 | 0, 0 | drop-in | adds tufts up to 1.9 |
| `env-veg-war-snapped-silverleaf` | 12.3 x 11 x 22.7 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-snapped-spruce` | 10.2 x 13.4 x 25.3 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-snapped-tree-a` | 14.6 x 12 x 22.5 | `env-toyorc-tree-burnt` | 8.4 x 8.2 x 15.4 | 0, 0 | drop-in | slimmer, 7 lower |
| `env-veg-war-snapped-tree-b` | 8.6 x 8.6 x 17.6 | `env-toyorc-tree-burnt` | 8.4 x 8.2 x 15.4 | 0, 0 | drop-in | - |
| `env-veg-war-stump-a` | 16.8 x 16 x 6 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-stump-b` | 11.9 x 9.2 x 9.4 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-stump-dwarf` | 16.4 x 19.6 x 6.8 | - | - | - | no replacement yet (vegetation session) | - |
| `env-veg-war-stump-elf` | 15.6 x 12.9 x 6.3 | - | - | - | no replacement yet (vegetation session) | - |

## Review record

Reviewed by a Claude worker on 2026-12-28 on Blender renders (front, side, rear and three-quarter of every id, both runs, the ring and the scene), next to the crops of the design sheets.
Corrected after the review: floating axe on the stump, overlapping slabs on ash tile b, floating tail bones of the ribcage, too large rope and hoop bands, hidden crate braces, a second hole in the stone watchtower, checkered tent back, dead tree a rebuilt with a forked crown.

Second round (old models redesigned, 24 ids from `spire-base` to `grass-scorched`), reviewed by a Claude worker on 2026-12-28 on front, side, rear and three-quarter renders of every new id and next to renders of the old models.
Corrected after the review: splayed lid staves of the chest, fires of the gate towers and slit embers of the spiked tower in the wrong place, hidden glow in the cave, too plain ash boulder, too tall giant skull, too wide ram roof and prison cage.

Third round (volcano gorge set, 12 ids), reviewed by a Claude worker on 2026-12-28 on front, side, rear and three-quarter renders of every id, the bridge at 0, 40 and 78 degrees and one composed gorge picture.
Corrected after the review: coil edges of the winch too sharp, loose crystal splinter, view through the joints of the bridge abutments.

Known limits:

- The sheets show more small clutter and finer rope and cloth folds than the models; the cloth is flat shaded and brighter red in daylight renders than on the sheets.
- The skulls are built from more, smaller blocks than the smooth sheet skull. War props (wagon, catapult, debris), skeleton, spike barriers and lava pieces have no direct model on the sheets; they follow the style only.
- `palisade-end` is one-handed: turned by 180 degrees for the other end it shows its rail side to the front.
- Rear sides of gate and towers are plainer than the front.
- Studio check of the 95 uploaded modules covers load, bounding box, facing and screenshots; walking and lava damage are untested. The sample scene has no terrain under it.
- Second round: the sheets show no spire, ram, cage, altar, cave or giant skull; the design crops named in the catalogue only give material and style. The rear of the cave and the sides of the giant skull are plain.
- `iron-gate` and `spiked-tower` are heavy for single props (see the table); there are no LODs.
