# Toy orc landscape kit (env-toyorc-*)

59 modular landscape pieces for the orc realm in a blocky low-poly toy style: bevelled blocks, dark warm timber with rope bindings, pale tusks, violet-grey and basalt stone,
dark red cloth with a pale skull emblem, layered fire and lava. Built from code, no texture: the colour is the vertex attribute `Col` (exported as COLOR_0).
The style follows two private design sheets of the owner; nothing of them is copied, traced or stored in the repository.

**Status: built and rendered only. Not uploaded, not imported into Studio, not placed, not walk-tested. No owner approval of the design is recorded.**
The kit is meant to replace the look of the trim-textured `env-ashlands-*` pieces later; those are untouched.

## Files and commands

| File | Content |
| --- | --- |
| `tools/gen/toy_orc_landscape_layout.py` | Single source without Blender: ids, sizes, grid cells, join sockets, colliders, compositions, sample scene, checks |
| `tools/gen/toy_orc_landscape_geo.py` | Palette and part primitives (chamfered blocks, beams, stakes, ropes, horns, cloth, fire, masonry) |
| `tools/gen/toy_orc_landscape.py` | One builder per id; writes `.blend`, GLB, collision GLB, spec and (once) the catalogue sidecar |
| `tools/gen/toy_orc_landscape_preview.py` | Renders only: views, contact sheets, compositions, scene, comparison with a sheet crop; output outside the repository |
| `tools/studio/toy_orc_landscape_data.luau` | Generated colliders, sockets and sample placements in the Roblox frame |
| `tests/toy-orc-landscape.test.mjs` | Layout check, negative selftest, barrier rule, spec and catalogue entries, GLB colours and triangles (GLB part skips without exports) |

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_landscape.py -- --replace [--only tent-small,campfire]
blender --background --factory-startup --python-exit-code 1 --python tools/gen/toy_orc_landscape_preview.py -- --views | --sheet NAME | --compose | --scene [--mountain-blend FILE]
py -I tools/gen/toy_orc_landscape_layout.py --check | --selftest | --write | --check-data
node tools/scrub-blend-paths.mjs assets/source/env-toyorc-*.blend
node --test tests/toy-orc-landscape.test.mjs
```

After a layout change run `--write`, after a geometry change rebuild the ids concerned; the build fails when a mesh is over 3000 triangles, does not reach its join edge,
or differs from the layout size by more than 6 percent (at least 0.7 studs).

## Rules

- 1 Blender unit = 1 stud. Pivot = centre of the footprint on the ground (z = 0), front = -Y in Blender (Roblox front = +Z in the data file, (x, y, z) becomes (x, z, -y)).
- Grid pieces use 16 x 16 cells, turned only in steps of 90 degrees. Two pieces join when their sockets coincide and look at each other: `palisade`, `stonework`, `rampart` (centre of the cell edge),
  `walk` (walkable edge at 16) and `lava` (channel port). `--check` fails on an open or mismatching join.
- Collision is boxes only, from the layout; the visual meshes never collide. Barrier tops are <= 3.8 or >= 15 studs, one box per fence segment (docs/CROWN-KIT.md rule).
- Walkways are at 16 and are reached by `rampart-stairs` (collider: ramp). No ladders. The lookouts of the two watchtowers are scenery with closed colliders.
- Lava is a non-solid hazard volume; the game must add the damage. Glow meshes are named `fire` or `lava` (material `..._Neon`): set them to Neon in Studio. Their amber tones and dark red rims are vertex colours;
  how Neon shows vertex colours in Studio has not been checked for this kit.
- The open end faces of `rampart-straight` and `rampart-broken` are plain dark infill: always join them to a tower, a gatehouse or another rampart.
- `rope-bridge` hangs from walkway edges at 16, so its lowest point is above the ground on purpose.

## Dependency on the mountain kit

Not in this kit: basalt cliffs, basalt rock, basalt stairs, straight and turned lava channel, spring, pool, cascade and bridge channel. They are ENV-609, 610, 670 to 675 of the unmerged branch
`feat/robelior-mountains`. `lava-tee` and `lava-crust-end` use the same port (bed 0.6, half width 6.2). The sample scene names ENV-610, 672, 673 and 674; `--check` knows only their footprint and ports.
The preview loads their meshes with `--mountain-blend FILE`; without it they appear as labelled placeholders. In the data file they carry `external = true`.

## Sample scene

`LAY.scene()`, 600 x 600 studs, meant for the world centre X = 6000, Z = -2000 (not placed): basalt fortress with gatehouse, one breached wall, wall walk and three stairs; camp A inside a closed palisade ring with gate
and watchtower; camp B behind a stone fence (each camp: a fire and three tents); lava channel with tee, crusted end and rope bridge crossing; war zone with broken palisade, burnt wagon and tower, catapult and debris; a path with ash tiles.
Composition proofs: `fence_run`, `stone_run` and the closed `palisade_ring`. The scene uses flat ground; terrain, enemies and loot are not part of it.

## Modules

Sizes are width x depth x top height in studs including spikes, horns and banners. 59 ids, 157670 triangles in total.

| Id | Size | Cells | Triangles | Sockets | Colliders |
| --- | --- | --- | --- | --- | --- |
| `env-toyorc-ground-ash-a` | 16 x 16 x 1.1 | 1x1 | 390 | - | 1: ground |
| `env-toyorc-ground-ash-b` | 16 x 16 x 0.9 | 1x1 | 1180 | - | 1: ground |
| `env-toyorc-ground-cracked` | 16 x 16 x 1.4 | 1x1 | 742 (2 meshes) | - | 1: ground |
| `env-toyorc-ground-path` | 16 x 16 x 1.3 | 1x1 | 872 | - | 1: ground |
| `env-toyorc-ground-mound` | 14.1 x 14.1 x 2.3 | 1x1 | 996 | - | 3: mound 1, mound 2, mound 3 |
| `env-toyorc-rock-small` | 7.6 x 6.2 x 3.7 | free | 314 | - | 1: rocks |
| `env-toyorc-rock-spikes` | 10.1 x 8.2 x 11 | free | 314 | - | 1: spikes |
| `env-toyorc-tree-dead-a` | 14.4 x 9.1 x 19.4 | free | 850 | - | 1: trunk |
| `env-toyorc-tree-dead-b` | 9.3 x 8.1 x 15.2 | free | 796 | - | 1: trunk |
| `env-toyorc-tree-burnt` | 8.4 x 8.2 x 15.4 | free | 726 (2 meshes) | - | 1: trunk |
| `env-toyorc-stump-axe` | 6.6 x 6.4 x 6.1 | free | 603 | - | 1: stump |
| `env-toyorc-log-fallen` | 16.5 x 7.4 x 7.2 | free | 600 | - | 1: log |
| `env-toyorc-palisade-straight` | 16.4 x 4.5 x 17 | 1x1 | 1606 | palisade | 1: palisade |
| `env-toyorc-palisade-tall` | 16.4 x 6.1 x 23.2 | 1x1 | 2410 | palisade | 1: palisade |
| `env-toyorc-palisade-corner` | 10.9 x 11 x 18.6 | 1x1 | 1984 | palisade | 2: palisade left, palisade back |
| `env-toyorc-palisade-end` | 12.4 x 5 x 16.9 | 1x1 | 1847 | palisade | 1: palisade |
| `env-toyorc-palisade-gate` | 32.4 x 10.7 x 28.9 | 2x1 | 9739 (5 meshes) | palisade | 5: gate pier left, gate pier right, palisade left, palisade right ... |
| `env-toyorc-palisade-broken` | 16.4 x 9.2 x 17 | 1x1 | 1926 | palisade | 2: palisade, palisade stubs |
| `env-toyorc-spike-row` | 16 x 6.6 x 5.4 | 1x1 | 1394 | - | 1: spikes |
| `env-toyorc-cheval` | 10.8 x 5.8 x 6 | free | 1749 | - | 1: cheval |
| `env-toyorc-stonework-low` | 16 x 5.3 x 5.2 | 1x1 | 702 | stonework | 1: stonework |
| `env-toyorc-stonework-high` | 16 x 5.5 x 17.4 | 1x1 | 1078 | stonework | 1: stonework |
| `env-toyorc-stonework-spiked` | 16 x 5.8 x 20.5 | 1x1 | 1102 | stonework | 1: stonework |
| `env-toyorc-rampart-straight` | 16 x 16.5 x 24.6 | 1x1 | 2410 | rampart, walk | 4: body, parapet, merlon 1, merlon 2 |
| `env-toyorc-rampart-broken` | 16 x 21.6 x 24 | 1x1 | 4394 (2 meshes) | rampart, walk | 5: body left, body right, rubble, parapet left ... |
| `env-toyorc-rampart-tower` | 21.2 x 21.2 x 38 | 1x1 | 7140 (3 meshes) | rampart, walk | 8: body, parapet front, parapet right, post 1 ... |
| `env-toyorc-rampart-gatehouse` | 53.2 x 24.2 x 35.6 | 3x1 | 17855 (7 meshes) | rampart, walk | 14: gate block left, gate block right, gate deck, parapet ... |
| `env-toyorc-rampart-stairs` | 17.3 x 33.2 x 19.5 | 1x2 | 2744 | walk | 6: ramp, kerb left, kerb right, support 1 ... |
| `env-toyorc-platform` | 17.4 x 17.4 x 21.1 | 1x1 | 3136 (2 meshes) | walk | 9: deck, leg 1, leg 2, leg 3 ... |
| `env-toyorc-rope-bridge` | 12 x 33 x 21.6 | 1x2 | 3612 (2 meshes) | walk | 16: deck 1, deck 2, deck 3, deck 4 ... |
| `env-toyorc-watchtower` | 22.6 x 22.9 x 39.1 | 1x1 | 7551 (4 meshes) | - | 3: tower base, lookout, roof |
| `env-toyorc-watchtower-stone` | 22.5 x 22.3 x 39 | 1x1 | 7417 (4 meshes) | - | 3: tower base, lookout, roof |
| `env-toyorc-watchtower-burnt` | 19 x 18.5 x 25 | 1x1 | 5151 (3 meshes) | - | 1: ruin base |
| `env-toyorc-tent-small` | 15.6 x 15.9 x 14.2 | free | 2453 | - | 3: cloth left, cloth right, back cloth |
| `env-toyorc-tent-large` | 29.8 x 28.7 x 24.9 | free | 6919 (3 meshes) | - | 8: hide 1, hide 2, hide 3, hide 4 ... |
| `env-toyorc-tent-leanto` | 14.9 x 12.4 x 11.9 | free | 2966 (2 meshes) | - | 4: hide roof, post left, post right, supplies |
| `env-toyorc-market-stall` | 14.4 x 10.6 x 12.8 | free | 6202 (3 meshes) | - | 6: counter, post 1, post 2, post 3 ... |
| `env-toyorc-campfire` | 8 x 8.6 x 7 | free | 1704 (2 meshes) | - | 1: stones |
| `env-toyorc-fire-basket` | 4 x 4.4 x 8.4 | free | 1388 (2 meshes) | - | 1: basket |
| `env-toyorc-torch-post` | 2.8 x 2.8 x 11.4 | free | 1010 (2 meshes) | - | 1: post |
| `env-toyorc-totem` | 9.5 x 5.2 x 17.8 | free | 2051 | - | 1: totem |
| `env-toyorc-skull-post` | 3.4 x 3 x 9.2 | free | 941 | - | 1: post |
| `env-toyorc-bone-pile` | 6.5 x 5.1 x 3.5 | free | 3688 (2 meshes) | - | 1: bones |
| `env-toyorc-ribcage` | 15 x 21 x 12.3 | free | 2391 | - | 9: skull, rib 1, rib 2, rib 3 ... |
| `env-toyorc-weapon-rack` | 9.4 x 3.8 x 8.8 | free | 1611 | - | 1: rack |
| `env-toyorc-war-drum` | 5.4 x 5.4 x 6.2 | free | 2196 | - | 1: drum |
| `env-toyorc-gong` | 10.5 x 4 x 10.2 | free | 1304 | - | 1: gong |
| `env-toyorc-clan-banner` | 11.3 x 3.4 x 17.5 | free | 1401 | - | 1: pole |
| `env-toyorc-pennant-string` | 18.2 x 2.8 x 13.6 | free | 1770 | - | 2: pole left, pole right |
| `env-toyorc-crate-stack` | 7.4 x 5.4 x 7 | free | 2742 | - | 2: crates low, crate top |
| `env-toyorc-barrel` | 3.9 x 3.9 x 4.6 | free | 356 | - | 1: barrel |
| `env-toyorc-sacks` | 6 x 4.4 x 4.2 | free | 789 | - | 1: sacks |
| `env-toyorc-anvil` | 5.5 x 4 x 5.4 | free | 606 | - | 1: anvil |
| `env-toyorc-cauldron` | 8.2 x 7.9 x 11.7 | free | 2064 (2 meshes) | - | 1: cauldron |
| `env-toyorc-wagon-burnt` | 17.8 x 11.9 x 9.6 | free | 6874 (4 meshes) | - | 1: wagon |
| `env-toyorc-catapult-broken` | 13.5 x 21.7 x 10.1 | free | 2586 | - | 1: frame |
| `env-toyorc-debris-battle` | 12.8 x 11.1 x 6.6 | free | 3094 (2 meshes) | - | none |
| `env-toyorc-lava-tee` | 32.6 x 32.6 x 10 | 2x2 | 1853 (2 meshes) | lava | 6: bed, bank left, bank back right, bank front right ... |
| `env-toyorc-lava-crust-end` | 31 x 16.6 x 6.5 | 2x1 | 1381 (2 meshes) | lava | 5: bed, bank left, bank right, crust ... |

## Review record

Reviewed by a Claude worker on 2026-12-28 on Blender renders (front, side, rear and three-quarter of every id, both runs, the ring and the scene), next to the crops of the design sheets.
Corrected after the review: floating axe on the stump, overlapping slabs on ash tile b, floating tail bones of the ribcage, too large rope and hoop bands, hidden crate braces, a second hole in the stone watchtower, checkered tent back, dead tree a rebuilt with a forked crown.

Known limits:

- The sheets show more small clutter and finer rope and cloth folds than the models; the cloth is flat shaded and brighter red in daylight renders than on the sheets.
- The skulls are built from more, smaller blocks than the smooth sheet skull. War props (wagon, catapult, debris), skeleton, spike barriers and lava pieces have no direct model on the sheets; they follow the style only.
- `palisade-end` is one-handed: turned by 180 degrees for the other end it shows its rail side to the front.
- Rear sides of gate and towers are plainer than the front.
- No check in Studio: scale, vertex colours, Neon, collision import and walking are untested. The sample scene has no terrain under it.
