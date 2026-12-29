# Toy orc great hall interior (outer orc zone)

Thirteen modules in the toy style of [TOY-ORC-GATE.md](TOY-ORC-GATE.md) and [TOY-ORC-LANDSCAPE.md](TOY-ORC-LANDSCAPE.md): the walkable inside of the orc great hall. Dark stone panels, red-brown timber with iron bands and plates, a tusk door frame, a forge hearth with chimney hood, hanging lanterns, round shields, skull banners, a feast table with benches, a red rug and flagstone paving. The exterior front is a separate kit (`hall-front-door`, `-wing`, `-end-left`, `-end-right`, `hall-steps`); this kit only has the inside.

Status: uploaded 2026-12-29 (great hall interior (13 models), moderation Approved; ids in assets/catalog/roblox-model-ids-toyorc.md) and loaded by id into a disposable local test place only. Not placed in the Vier Reiche game, not walk-tested. No owner approval of the design is recorded.

## Modules

Ids are `env-toyorc-` plus the name. Sizes are width, depth, height in studs; exact values and triangle counts are in `assets/specs/`. In this kit the front (-Y) of a panel is its room side.

| Module | Use | Size | Joins |
| --- | --- | --- | --- |
| `hall-in-panel-stone` | wall panel, dark masonry, timber frame, hammer beam | 16.6 x 13.7 x 24 | `panel` at both ends |
| `hall-in-panel-shields` | the same with two round shields and a hanging lantern | 16.6 x 13.5 x 24 | `panel` |
| `hall-in-panel-banner` | the same with a long skull banner | 16.6 x 13.7 x 24 | `panel` |
| `hall-in-corner` | inside corner with a heavy corner post and a lantern | 12 x 12 x 24 | `panel` on two sides |
| `hall-in-door-frame` | entrance, passage 12.4 wide and 12.2 high, tusk horns, two lanterns | 32 x 14.1 x 24 | `panel` |
| `hall-in-hearth-forge` | forge hearth, stepped hood and chimney to the roof line, fire (glow mesh) | 28 x 11 x 24 | free prop, back to a panel |
| `hall-in-table-feast` | 24 long table, red runner, two candles | 24 x 6.4 x 6.8 | free prop |
| `hall-in-bench-long` | 24 long bench | 24 x 3.4 x 2.9 | free prop |
| `hall-in-table-small` | small work table with boxes and tools | 8 x 5.4 x 5.3 | free prop |
| `hall-in-rug-red` | flat rug, no collision | 16.8 x 12 x 0.5 | free prop |
| `hall-in-post-beam` | free post with knee braces, beam stubs and a lantern | 12.2 x 12.3 x 24 | free prop |
| `hall-in-paving-a` | 16 stud tile, big slabs | 16 x 16 x 0.6 | tile |
| `hall-in-paving-b` | 16 stud tile, long slabs, same edges | 16 x 16 x 0.6 | tile |

Reused from other kits in the composition: `anvil`, `war-table`, `weapon-rack`, `crate-stack`, `barrel` (landscape kit). `env-toy-paving-flagstone` is not used: 8 studs with small stones, too fine for orc scale. The `furn-*` containers of the building kit are 2 to 3 studs and are not placed.

## Rules

- Frame, units, sockets and collider rules are those of the landscape kit. `tools/gen/toy_orc_hall_layout.py` is the only source of sizes and colliders; `tools/studio/toy_orc_hall_data.luau` is generated from it.
- Panels are 8 thick with the centre line on the 8 stud grid; the room face is 4 off it. The composition `hall_inside`: centre lines at +-40, room 72 x 72, clear height 24 (4 orcs high, third-person camera fits under the hammer beams). Everything stands on paving; the paving top is 0.6 in the module and the composition lifts the whole hall by 3.0 (`RAISE`), so the hall floor is 3.6 above the outside ground. This matches the plinth of the market kit's `hall-front-door` (3.6); the hall must be placed with its floor at that height, the step up is outside the door.
- Entrance: 32 wide module, passage 12.4 wide and 12.2 high, which matches the opening of `hall-front-door` of the market kit.
- Barrier colliders end at 24 (rule: tops <= 3.8 or >= 15). The way from the entrance to the middle stays free (layout check `hall_errors`).
- There is no roof yet: neither this kit nor the exterior front has one. The hall is open above 24 (the top of panels, chimney, post stubs); a roof is still to be built, the previews use a stand-in plane.
- Meshes named `fire` hold the glow (Neon, vertex colours). Point lights are not part of the models; the preview places them at lanterns, hearth and candles.
- Hearth: the firebox is a 4 deep recess in the stone; collision is one solid prism (`hearth block`, 28 x 10, from the paving up to 24), so the recess cannot be entered and the stepped hood has no ledge. The mesh stays inside the block; above the base the block is wider than the narrowing hood, which is invisible volume that nothing can reach because no collider top lies between 7 and 24.
- Ceiling: the composition carries an invisible collision box over the whole interior (`ceiling` in `toy_orc_hall_data.luau`, 88 x 88, 1 thick, flush on the wall tops at 24 over the paving, covering the wall tops from the inner faces at +-36 to the outer faces at +-44). Nothing can stand or walk on the walls, hood, chimney or posts. The roof itself is still missing.
- Static climbing rule, no physics: every collider top over the paving (top 0.6 in the module, 3.6 over the outside ground in the composition) is at most 7 (props) or at least 24 (walls, post shafts, hearth, door). The check `static_errors` fails a top in between. Highest prop tops at present: crate stack 6.7, weapon rack 6.6, feast table 4.9; none needed a higher limit than 7. No jump height or jump distance is assumed anywhere in this kit.

## Commands

```
B="blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python"
$B tools/gen/toy_orc_hall.py -- --replace [--only hall-in-corner]
py -I tools/gen/toy_orc_hall_layout.py --check | --selftest | --write | --check-data | --check-mesh --require-glb
$B tools/gen/toy_orc_hall_preview.py -- --views | --scene hall --shot reference|hearth|table|overview | --side IMAGE --with N --name M
node --test tests/toy-orc-hall.test.mjs
```

## Review record

2026-12-29, reviewed by the building agent on renders only (per module front, side, rear, three-quarter; composed hall from third-person eye level, warm lantern and fire light):

1. Round 1: far too dark, only the entrance visible. Round 2: fill lights, wider lens; walls too light and violet, horns thin, timber too brown.
2. Round 3: darker wall stone with bigger blocks, redder timber, thicker inward-curving horns. Remaining: the room is large (72 inside), table and bench are plain, no roof.

Open: owner verdict, Studio look of the vertex colours, walk test, roof, placement against the exterior front in Studio.
