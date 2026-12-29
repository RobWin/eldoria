# Crown house kit (env-crownhouse-*)

Modular half-timbered houses with a blue shingle roof for the Crown (human) realm, in the flat-colour toy style of the Crown townhouse (docs/CROWN-KIT.md): no texture,
colour = vertex attribute `Col` (COLOR_0). Fourteen modules on an 8 stud grid, wall height 14, every wing 16 deep, length any multiple of 8. Two wings can meet in an L.

Status of the first eleven modules: uploaded 2026-12-28 (ids: assets/catalog/roblox-model-ids-crown.md) and placed as hut, smithy and barn in the Vier Reiche draft (not published). **Not walk-tested; door, collision and loot containers not checked in play.** The small barn (`barn_small`, same modules, no new upload) is **not placed anywhere and not run in Studio**. No approval of the design is recorded.

**Window panes changed 2026-12-29** (clear glass instead of amber): the new `wall-window` is uploaded as 127525579970807 (moderation Approved); seen once on a single module in a scratch Studio scene by day and night (glass properties set by hand as the tool sets them; not placed in the game, the tool itself not run in Studio). `vr_crownswap.luau`
refuses the old version 120449618281396. There is no migration code: the swap was never applied, and the old test hamlet (hut, smithy, barn) keeps its amber panes until it is placed again.

Status of `roof-corner`, `dormer`, `podest` and the L-house (`lhouse`), built 2026-12-29: **not uploaded, no asset ids, not placed, not run in Studio.** `vr_crownswap.luau` does not know them.

```
py -I tools/gen/crown_house_layout.py --check | --selftest | --write | --check-data
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_house.py -- --replace [--only wall-door]
node tools/scrub-blend-paths.mjs assets/source/env-crownhouse-*.blend
node tools/assets.mjs prepare env-crownhouse-<name>          # its own renders are plain white, the colour lives in Col
blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_house_preview.py -- [--out DIR] [--open-door] [--views houses,front,side,rear,hut,smithy,barn_small,inside,modules,l-front,l-side,l-rear,l-threequarter,l-inside,roof-corner-front,...]
node --test tests/crown-house.test.mjs
```

`crown_house_layout.py` holds every number (bpy-free); the generator, `tools/studio/crown_house_data.luau` and the tests only read it.

## Modules

| Module | Segments | Use | Triangles |
| --- | --- | --- | --- |
| `floor` | 1 x 1 (8 x 8) | boards, top at 0.6 | 348 |
| `wall-stone` | 1 | grey block courses | 616 |
| `wall-plaster` | 1 | cream plaster, one mid rail | 264 |
| `wall-timber` | 1 | boarded lower half, studs above | 516 |
| `wall-timber-brace` | 1 | crossed brace | 292 |
| `wall-window` | 1 | 4 x 5.2 opening through the wall, six clear panes (two pale blue-grey tones), dark mullions and frame | 548 |
| `wall-door` | 2 (16 wide) | clear opening 9 x 12, one leaf `Leaf1`, opens outwards by 100 degrees | 1360 |
| `wall-open` | 1 | posts and beam, 6.4 wide and 12 high clear | 176 |
| `corner-post` | grid corner | 1.6 square | 56 |
| `roof-bay` | 1 x 2 (8 x 16) | both slopes, ridge along the length | 652 |
| `gable-end` | 2 | triangle and roof overhang (1.6) | 496 |
| `roof-corner` | 3 x 3 (L-shaped) | the 16 x 16 corner and the first bay of both wings in one mitred piece | 2898 in four meshes |
| `dormer` | on one `roof-bay` | small gable with a four pane window (opaque dark blue-grey, only the roof is behind it), visual only | 614 |
| `podest` | 2, in front of `wall-door` | stone entrance step, 10.4 wide, top 0.6, 1.1 deep | 124 |

- Walls stand centred ON the grid line (thickness 1), so the inner room is length - 1 by 15. Corner posts stand on the four grid corners and hide the wall ends.
- Front = -Y in Blender, +Z in glTF and in the data. Yaw: front 0, right 90, back 180, left 270 (left gable 270, right gable 90).
- `roof-bay` and `gable-end` are placed at height 14: their local zero is the wall top. The eaves hang to 13.1, above the open door leaf (12.5).
- `roof-corner`: pivot = middle of the corner cell; the wings leave to +X and to the front (+Z in the data), other corners by yaw. It includes the first bay of each wing because the eaves (9.6)
  reach past the half depth (8): plain bays next to the corner would cross. Its open ends are made of the `roof-bay` mesh itself, so `roof-bay` or `gable-end` follow directly.
- `dormer`: same pivot and height as the `roof-bay` it sits on (yaw 180 for the back slope). No collider, and no `window` record: it is not a window of the room below.
- `podest`: same pivot as `wall-door`. It stays under the roof overhang (1.6), and its top is below the door leaf (0.68). Its box is named `entry step`, never `floor`.
- The window panes are their own mesh `panes` (4.4 x 5.6; the outer 0.2 is hidden in frame and plaster), with nothing opaque behind them. The GLB is opaque: whoever places the module sets that mesh
  to Glass, colour 170/205/225, transparency 0.6, no shadow, as `vr_crownswap.luau` does (`glass` in its table). No Neon and no light, so they do not glow at night. The glass is solid (collision box of the wall).
- The door leaf is a mesh of the `wall-door` asset with its pivot at the hinge foot (docs/OPENABLES.md); its collider is removed while open.

## The four houses

Plan seen from above, back at the top, street at the bottom. One letter group is one segment: `S` stone, `P` plaster, `T` timber, `B` brace, `W` window, `DDDD` door (two segments),
`o` open bay, `+` corner post, `C` chest spot (front to the street).

```
hut 16 x 16                smithy 24 x 16                  barn 32 x 16

+---B---+---W---+          +---S---+---W---+---S---+       +---T---+---W---+---B---+---T---+
|               |          |                       |       |                               |
P   C           B          S   C                   o       B   C                           T
|               |          |                       |       |                               |
|               |          |                       |       |                               |
W               T          W                       o       T                               W
|               |          |                       |       |                               |
+---DDDDDDDDD---+          +---DDDDDDDDD---+---o---+       +---B---+---DDDDDDDDD---+---B---+

small barn (barn_small) 24 x 16

+---T---+---W---+---B---+
|                       |
B   C                   T
|                       |
|                       |
T                       W
|                       |
+---DDDDDDDDD---+---B---+
```

| House | Room | Door | Closed |
| --- | --- | --- | --- |
| hut | 15 x 15 | 9 x 12 in the middle of the front | yes |
| smithy | 23 x 15 | 9 x 12 in the left two front segments | no: the right front segment and the whole right side are open |
| small barn (`barn_small`) | 23 x 15 | 9 x 12 in the left two front segments | yes |
| barn | 31 x 15 | 9 x 12 in the middle of the front | yes |

The smithy is not a closed room, so `HouseLayout.room` gives nil and it gets no containers. Forge and anvil are not part of the kit.

## The L-house (`lhouse`)

```
lhouse, bounding box 32 x 24, origin in the middle of the box

+---T---+---W---+---B---+---T---+
|                               |
W                           C   T
|                               |
|                               |
B...............+---W---+---B---+
|    passage    |      (dormer above the B)
W               T
|               |
+---DDDDDDDDD---+
     (podest)
```

- `l_house(main, wing, walls, chest, dormers)` in the layout script builds any size: main wing 3 segments or longer, second wing 1 segment or longer. The check also runs 3 x 1, 3 x 2 and 6 x 3.
- The main wing (31 x 15) is the room of `HouseLayout`: containers go there only. The front wing is the entrance hall; its floor box is named `boards wing`.
- The junction between the wings has no wall. It is the second entry of `doors`, marked `passage = true`, so nothing is placed in it. There is exactly one door to open (`openables`).
- Footprint 33.6 x 25.6, bounds 35.2 x 27.2, both of the bounding box; `outline` holds the two rectangles of the real plan.
- Collision of the roof corner: four rows of tilted slabs per slope on the surface of the `roof-bay` slabs. They end before the hip and the valley; one low flat box per row closes the mitre line.
  On the hip and in the valley the collision therefore lies up to 2.2 studs below that surface, so a character on the roof sinks in there.

## Data (tools/studio/crown_house_data.luau)

- `modules.<name>.boxes`: colliders of one module. `houses.<name>.boxes`: the same colliders merged for the whole house (L-house: walls and floors merged, roof slabs as placed). Use one set, never both.
- A house has exactly ONE floor box and one box per closed side wall, because `HouseLayout.room` shrinks the room to any floor box round the chest spot and skips side walls that meet at its depth.
- `doors` may hold a passage (`passage = true`, no leaf) besides the door leaf; only the L-house has one. Never read it as something to open.
- `doors`, `windows`, `leaves` (leaf in the open position) and `reserved` feed `HouseLayout`; `openables` holds the door record; `placements` lists the modules.

## Replacing the old houses (tools/studio/vr_crownswap.luau)

**Not run in Studio yet.** Only tested in Lune with stand-in uploads and a made-up village (`tests/studio-tools/crownswap.test.luau`).

| Old house | New house |
| --- | --- |
| `env-hum-village-cottage`, `env-hum-log-house`, `env-hum-stone-cottage` | hut |
| `env-hum-long-house`, `env-hum-village-storehouse`, `env-hum-village-farmhouse` | barn; too small for it: small barn; too small for that: hut |
| `placeholder-hum-smithy` | smithy (attributes `House` and `ChestSpot` left out: no room, no containers) |

- A house of `vr_woodswap.luau` counts as the house it replaced (attribute `WoodSwap`). The barn (33.6 x 17.6) fits none of them. In the test one that replaced a long house, storehouse or farmhouse becomes:
  - small barn (25.6 x 17.6): plank shack `house-b` (26.67 wide), barn-house `house-c` (26.499), timber-frame cottage `house-d` (25.9);
  - hut (17.6 x 17.6): log cabin `house-a` (24.9), woodcutter hut `house-e` (24.975), fisher hut `house-f` (20.1). On the 8 stud grid there is no size between hut and small barn: the new hut is 2.5 to 7.4 studs narrower than the old house.
- Only a too large footprint leads to the next smaller house. Any other reason (marker, unknown front, ground) keeps the old one. `report.buildings` and `report.skipped` name `mapped` (from the table) and `kind` (the chosen house, nil when none was chosen).
- Also stays, with the reason in `report.skipped`: an old footprint too small for every house of its row; a loot, camp, start, spawn or extraction marker in the house or in a prop in it; no known front; wet ground or more than 3 studs of slope. Every other building (inn, mill, walkable house, houses assembled directly by `vr_villages.luau`, castle) is not touched.
- Props and effects in a swapped house wait in the record together with it. Things in front of a new door are only listed in `report.warnings`.
- Mount in `ServerStorage._VR_Tools`: `CrownSwap`, `CrownHouseData` (`crown_house_data.luau`) and the current `Villages` and `WoodSwap`. Save a copy of the place first. In Edit mode:

```
local C = require(game.ServerStorage._VR_Tools.CrownSwap)
C.report("village_muehlfurt")    -- dry run
C.apply("village_muehlfurt")     -- loads the modules by asset id, or takes ServerStorage.VR_CrownLib when it exists
C.restore("village_muehlfurt")   -- the old houses come back from ServerStorage.VR_CrownSwap
```

- The map with all undo records must stay below the hard stop of `vr_villages.luau` (99 MB). The old houses stay in the place file, so a swap makes it larger, never smaller.
- While a village has a crown record, `vr_villages.luau` and `vr_woodswap.luau` refuse to plan, build and clear it: restore first.
- `restore` removes the new houses with everything inside them: whatever was placed by hand into a new house after the swap is lost.
- Not known to `HouseLayout`: the windows (they are no shutters), so a container may stand in front of one.

## Houses for the villages of the new small map (tools/studio/vr_crownsites.luau)

**Not placed in the real map.** Tried once in a scratch Studio scene on a flat baseplate (2026-12-29: Muehlfurt, 43 houses with the uploaded modules, `clear` removed them again; no real terrain, nothing walked or opened). Tested in Lune with stand-in uploads and stand-in ground (`tests/studio-tools/crownsites.test.luau`) and in Python against the planned height map.

The compact map (docs/maps/masterplan) has empty village pads. `tools/design/crown_sites.py` turns the plan `kirchdorf` of `settlement_plans.py` so that its entry looks to the gate of each village
(a turn, never a mirror) and writes `tools/studio/crown_sites_data.luau`. All three villages therefore have the same layout, turned.

| Village | Turn | Houses | Empty slots |
| --- | --- | --- | --- |
| `village_koenigsbruecke` | 124.59 | 51: 47 hut, 3 barn, 1 smithy | 8 |
| `village_muehlfurt` | 164.05 | 43: 40 hut, 2 barn, 1 smithy | 16 |
| `village_aehrenfeld` | 212.94 | 51: 47 hut, 3 barn, 1 smithy | 8 |

- Empty everywhere, because the kit has nothing for them: church, inn, tithe barn, parsonage, mill, three fisher huts. In Muehlfurt eight more slots stay empty for the mission `m_torfestung`.
- Mission clearance: every house keeps 80 studs (`MISSION_CLEAR`) from a mission point, measured to the edge of the house: 48 for half the gate line of the Torfestung, 32 for the bandits and the fight.
- Which old kit becomes which house comes from `KITS` and `SMALLER` in `vr_crownswap.luau`. No slot needs `barn_small` at the moment. Lanes, square, stream, walls, props and gardens of the plan are not built.
- The list has no height. The pads are flat, `padY` is their planned height; the tool finds the ground with rays, keeps a house out when it differs by more than 3 studs and warns when it is more than 3 studs from `padY`.

```
py -I tools/design/crown_sites.py [--check]     # write the list, or exit 1 when it is stale
py -I tools/design/test_crown_sites.py          # by hand, not in CI
lune run tests/studio-tools/crownsites.test.luau
```

Mount in `ServerStorage._VR_Tools`: `CrownSites` (`vr_crownsites.luau`), `CrownSitesData` (`crown_sites_data.luau`), `CrownSwap`, `CrownHouseData` and `Villages` (the current files). Save a copy of the place first. In Edit mode:

```
local S = require(game.ServerStorage._VR_Tools.CrownSites)
S.report("village_muehlfurt")    -- dry run: buildings, skipped, warnings, estimatedMB
S.apply("village_muehlfurt")
S.clear("village_muehlfurt")
-- trial in a separate scene with a baseplate whose top is at 0; the village then stands around the origin
S.apply("village_muehlfurt", { flat = 0, offset = Vector3.new(1248, 0, -2080) })
```

- Everything goes into `workspace.VR_CrownSites.<village>`. `clear` removes only that folder (and the empty parent). No terrain or other instance is changed.
- A house stays out when a part stands in its place; parts lower than 1 stud above the ground do not count. Invisible parts do count.
- The coordinates are those of the compact map. In the old 16000 map they are wrong.
- The place limit of 100 MB is not checked, only `report.estimatedMB` (without the shared meshes).

## Checked automatically

Module rules (door at least 9 x 12, walls reach 14, two glass tones, box names), every grid place filled once, no gap at six heights with the door shut (hut, both barns), chest reachable on foot
through the door, open bay leads inside (smithy), roof over the outer edge of the corner posts, nothing in the doorway. `--selftest` breaks each rule once.
L-house: walls, floors, posts, roof modules and gables against the cells of the plan, no roof slab above the roof surface, no hole in the roof slabs, passage listed and free, podest at the door and inside the bounds.
`tests/shared/CrownHouseCases.luau` runs the houses through the real `HouseLayout` (room size, containers for 12 seeds, nil for the smithy; L-house: no container in the passage for 48 seeds).

Not covered: the 0.1 stud slit between wall top and roof underside, everything in Studio (import scale, colours, collision, door movement, camera inside the room).

Renders reviewed by a Claude worker on 2026-12-27 (front, side, rear, three-quarter, cutaway without roof); no owner review yet.

Small barn, reviewed by Claude on 2026-12-28: front, rear and three-quarter renders show no visible fault. Its own right end wall was not rendered; it uses the same two modules (window, timber) as the right end of the barn, which the side view shows. No owner review.

New modules and L-house, reviewed by a Claude worker on 2026-12-29 (front, side, rear and three-quarter of each, plus valley, hip, top and underside): no visible gap or mitre error. No owner review.

Clear panes, reviewed by a Claude worker on 2026-12-29 (`wall-window` front, side, rear, three-quarter; hut; L-house front; dormer front), with the glass look imitated in Blender: a figure behind the window is visible, no gap at the pane edge. 1548 rays through the six panes hit no wall part. In Studio only one uploaded module was seen, in a scratch scene by day and night, no owner review.
