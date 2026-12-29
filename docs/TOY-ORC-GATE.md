# Toy orc gate village (outer orc zone)

Fifteen modules in the toy style of [TOY-ORC-LANDSCAPE.md](TOY-ORC-LANDSCAPE.md) for the outer orc zone, the part towards the humans: warm red-brown earth, olive green, red-brown timber, grey stone. The ash, basalt and lava pieces of the landscape kit stay the inner zone near the volcano.

Status: uploaded 2026-12-29 (all 15 models, moderation Approved; ids in assets/catalog/roblox-model-ids-toyorc.md) and placed in a local test place; only the gate passage was walked, in a scratch test place; the rest is not walk-tested. No owner approval of the design is recorded.

## Modules

Ids are `env-toyorc-` plus the name. Sizes are width, depth, height in studs; exact values and triangle counts are in `assets/specs/`.

| Module | Use | Size | Joins |
| --- | --- | --- | --- |
| `gate-tusk` | arch gate with tusks, timber beam and three skull banners in front, one at the rear | 32 x 12.6 x 19.8 | `stonework` at both ends |
| `gate-ramp` | plank ramp with two chains, rises 2.4 | 15.8 x 16.6 x 11.2 | same position and yaw as the gate |
| `gate-flank` | stone flank with timber frame and open palisade | 16 x 6.1 x 15.9 | `stonework` at both ends |
| `lookout-horned` | lookout on four posts, horned roof, lantern, ladder | 11.5 x 11.5 x 23.6 | free prop |
| `banner-tall` | post with a large skull banner | 5.6 x 3.4 x 11.1 | free prop |
| `fire-plinth` | fire basket on a stone plinth | 3.7 x 3.7 x 5.8 | free prop |
| `fire-plinth-tall` | the same on a two-step plinth, beside the gate | 4 x 4 x 8.3 | free prop |
| `hut-round-thatch` | round hut, straw roof, red cloth | 20.2 x 20 x 16.8 | free prop, enterable |
| `hut-round-hide` | round hut, red hide panels, smoke stack | 22.1 x 22.1 x 16.3 | free prop, enterable |
| `ground-dirt` | red-brown earth | 16 x 16 | grid |
| `ground-dirt-edge` | earth with a green strip on +X | 16 x 16 | grid |
| `ground-dirt-corner` | green with earth in the -X -Y quarter | 16 x 16 | grid |
| `ground-green` | olive green ground | 16 x 16 | grid |
| `tuft-green-a` | one large blade tuft | 3.4 x 3.2 x 2.3 | free, no collision |
| `tuft-green-b` | three small tufts | 3.4 x 3 x 1.4 | free, no collision |

`gate-tusk` and `gate-flank` join `stonework-low`, `stonework-high` and `stonework-spiked` of the landscape kit. Rocks and trees are not built here: the compositions use ENV-601, ENV-602 and ENV-613 of the mountain kit, `env-toy-rock-*` and `env-toy-spruce-*`. Some get a cooler, darker tint (`tint` in the data, meant for `MeshPart.Color`); the source models are unchanged.

## Rules

- Frame, units, sockets and collider rules are those of the landscape kit. `tools/gen/toy_orc_gate_layout.py` is the only source of sizes and colliders; `tools/studio/toy_orc_gate_data.luau` is generated from it.
- The gate passage is 12.4 wide and 12.2 high. On flat ground use the gate without the ramp. With the ramp the ground behind the gate must be 2.4 higher; the tiles there need solid terrain below them (`terrace` in the data). A second ramp turned by 180 degrees leads down again.
- Gate colliders end at 17.8, flank colliders at 15, so they stay above a jump from the low pieces. The tall plinth stands beside the gate, not beside a flank.
- Hut doorway: 4.6 wide, 7.2 high, always open. The inside is empty except for a hide and a low hearth, so the furniture kit has room.
- The ladder of the lookout is a plain box. Climbing needs a truss or a climb script in the game. The lantern hangs 4.5 above the middle of the deck and is solid.
- Meshes named `fire` hold the glow (material Neon, vertex colours). Point lights and smoke are not part of the models.

## Compositions

- `gate_front`: the gate from the path, with ramp, terrace, huts, lookouts on rock and a generic front camera.
- `village_side`: the same parts on flat ground as a village yard, gate seen from the inside, mixed with walls and props of the landscape kit.

`--check` tests both: joints closed, passages and hut doors free, no overlapping colliders, no rock in the way through the gate. Colliders of the rocks and trees themselves are not checked against the modules.

## Commands

```
B="blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python"
$B tools/gen/toy_orc_gate.py -- --replace [--only gate-tusk]
py -I tools/gen/toy_orc_gate_layout.py --check | --selftest | --write | --check-data | --check-mesh --require-glb
$B tools/gen/toy_orc_gate_preview.py -- --views | --scene gate_front | --scene village_side
node --test tests/toy-orc-gate.test.mjs
```

The generator stops when a mesh misses its layout size, does not reach a join edge, has a corner inside a free passage or has more than 3000 triangles.

## Review record

2026-12-29, reviewed by the building agent on renders only (front, side, rear, three-quarter per module, both compositions, three rounds for `gate_front`):

1. Round 1: ground too orange and too faceted, no green visible, skull without muzzle, tusks cut by the picture, lookouts hidden behind the palisade, rocks too light, huts too close.
2. Round 2: calmer brown earth, green border moved to the path, horned skull with long muzzle, brick-red cloth, lower flank and tusks, slimmer lookout on a rock plateau, darker rocks, huts further back.
3. Round 3: more neutral stone, ivory tusks with a brown root, smaller flames, flank pieces to the picture edge, clear view between the huts. After the four-view check: closed a see-through gap between arch and masonry, moved the iron plate of the tall banner off the post, removed a checker pattern from the red cloth.

Open: owner verdict, Studio look of the vertex colours, walk test, lights and smoke in the game.
