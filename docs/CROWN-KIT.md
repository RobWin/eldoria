# Crown townhouse (env-crown-townhouse-*)

Two-storey half-timbered town house with a low left wing and an open right porch, flat toy colours (no texture). Uploaded 2026-12-26 (ids: assets/catalog/roblox-model-ids-crown.md) and
walked in an unpublished Studio test place; placed in the Vier Reiche draft v110 (not published). Generator `tools/gen/crown_kit.py` (+ `crown_kit_geo.py`, `crown_kit_layout.py`, `crown_kit_preview.py`).

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_kit.py -- --replace
mise exec -- node tools/assets.mjs prepare env-crown-townhouse-<shell|roof|props|door>
py -I tools/gen/crown_kit_layout.py --check        # door swing, passage, headroom, collider and dressing volumes (also exit code)
py -I tools/gen/crown_kit_layout.py --selftest     # the same check must FAIL for the old porch x0 = 13.5 and the old wing roof hull
mise exec -- blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_kit_preview.py -- --views crop,front,side,rear,threequarter,top --out DIR
```

## 2D floor plan, ground floor (studs, +Y up, door gable at the bottom, origin = middle of the main body)

```
y=+17 +--------------------------------------------------------+   walls 1 thick, ceiling beams hang 0.8
      |                      HEARTH x0.8 (3.5,13.5)            |
      |  WING (x -40..-16, y -17..+3)    |                SHELF |  shelf (14.3,7) faces west   (loot)
y=+3  +----------------------------+     |    TABLE x0.9 (4.5,2)|
      | SHELF(-29.5,1.3)  (loot)   |     |                      |
      |  BED (-34,-9)              | PASSAGE  y -9..0, 9 x 12    |   open archway in the wall x = -16
y=-9  |                            |=====+                      |
      |  TABLE x0.8   CRATES x0.8  |  landing 6 deep each side   |
      |  (-29,-13)    (-23,-13.9)  |      +-----(door swing)--+  |
y=-17 +---------win-----------------+-----[ DOOR 10 wide ]-----+  CRATES x0.7 (11.5,-14.4) (loot)
      x=-40                      x=-16   hinge x=-5  x=+5   x=+16        PORCH x 16..26.5, y 4..17 on the right wall:
                                                                          posts on stone footings, counter, bench (props)
```

- Main body 32 x 34, wing 24 x 20 (wall top 14.4, roof pitch 46, flush with the door gable) with a lit dormer 9.4 wide on its front slope, porch lean-to 10.5 x 13 on the +X wall, stone pillar at the front-right corner. Upper floor is sealed (one solid box), jettied 2 at the front.
- Door: arched opening 10 wide, straight sides to z = 10.5, arch top 13.0 (clear 12.5, 9.17 wide at z = 11); the leaf module `env-crown-townhouse-door` has its pivot at the
  hinge (x = -5, y = -16.5, z = 0.5 of the house), swings inward 90 deg about it; no collider in the doorway (the Studio model adds the `Collider` of docs/OPENABLES.md).
- Passage main -> wing: 9 wide x 12 high in the wall x = -16, y -9..0; wing headroom under the beams 11.7, main room 13.7.
- Furniture and loot spots are the existing `env-surprise-hum-*` modules (cottage-bed/hearth/shelf/table, crate-stack), placed unchanged except a uniform scale; coordinates in
  `crown_kit_layout.py` (single source: plan, meshes and check share the numbers).
- Collision: one box per wall and floor (shell), porch posts and counter, two convex hulls (main roof, wing roof) and one box for the porch roof; none in door or passage, none on
  dressing (banner, lanterns, barrel, planters, bench, stone pillar, dormer). All boxes, hulls and the dressing volumes are defined in the bpy-free `crown_kit_layout.py` (the generator
  only consumes them). `check()` verifies that no collider (hull AABBs, conservative) and no dressing volume intrudes into the main room (floor to ceiling), the wing room, the passage or
  the doorway. The porch starts at the outer face of the main right wall (x = 16, derived from the house width); the wing roof hull starts at the wing wall top (z 14.4, above
  the wing ceiling) and stops at the main wall plane (x = -16), so it leaves the passage and the 11 stud R15 headroom free. `tests/crown-kit.test.mjs` runs `--check` and `--selftest`
  (the real `check()` with the old porch and the old wing hull injected must report errors) with `py -I` / `python3 -I`; it needs no GLB and no Blender and does not skip.

## Modules

| Id | Content | Pivot |
| --- | --- | --- |
| `env-crown-townhouse-shell` | walls, plinth, timber, windows (`_Neon` panes), interior, porch | middle of the main body, z = 0 |
| `env-crown-townhouse-roof` | blue chunky tiles, ridge/verge beams, gables, chimney, wing roof, dormer, porch roof | same |
| `env-crown-townhouse-props` | banner with lion, lanterns (`_Neon`), barrel, bench, planters | same |
| `env-crown-townhouse-door` | arched plank leaf with iron straps | hinge |

Colour: face cell name -> flat palette (`PAL`), vertex attribute `Col` = sRGB(colour x AO x tint), exported as COLOR_0 (default glTF export; test `tests/crown-kit.test.mjs`).
Black notches at window-frame corners and beam joints (Cycles) were caused by coplanar faces of overlapping beams (jamb and lintel fronts, studs against plates): the shadow ray of the
visible face started inside the other beam. `cbeam` now adds a tiny deterministic per-beam offset (<= 0.07 stud) so no two faces are coplanar; flat (unlit) renders were used to prove it
was lighting, not geometry or vertex colour.

Preview (`crown_kit_preview.py`): warm low sun, procedural cobbled ground, trees hidden when they stand between camera and house, `crop` view framed like the design sheet,
`closeup`/`wingjoin` detail views, `--flat` (unlit colour) and `--debug-back` (back faces magenta) debug switches. Furniture of other kits (`env-surprise-hum-*`) renders dark in the preview:
their texture sheets are not found by the preview loader (preview only, not part of the kit).

## Review record

- Reviewer: Claude worker (automated renders opened and looked at), 2026-12-26. Views: crop (design-sheet angle), front, side, rear, three-quarter, top cutaway (z > 12 removed);
  none blocked by trees. Compared side by side with the owner's design sheet crop (private, not in the repo).
- Remaining differences to the sheet: flat toy shading instead of painted texture; roof tiles are chunkier and more regular; the wing roof is smaller than on the sheet; the dormer
  is a plain gable (no wide eaves); smoke is two spheres; flower boxes are low-poly blobs; no rear/side view exists on the sheet, so those are free design.
- Catalog state: `placed` (draft only). Imported and walk-tested (main room, wing) in an unpublished test place with collision parts from `crown_kit_layout.colliders()`; placed in the Vier Reiche draft v110 as `village_muehlfurt/Buildings/b32_env-crown-townhouse` (door tagged EldoriaOpenable; HouseContainers adds containers at server start; no furniture of its own in the house itself, the Crown props now stand in it, see docs/CROWN-PROPS.md). Terrain under the house repainted Grass to Ground; a few blades may still show at the back wall. Two play starts only, no seed sweep; containers vary per start (server cap 150). An enemy can stand in the wing passage.

Limits (2026-12-26): vertex colours and 1:1 import scale were confirmed in Studio; MeshPart.Color must be set to white.

## Watchtower (env-crown-watchtower-*)

Square grey stone-block tower on a rocky footing with an overhanging wooden lookout platform under a steep blue shingled pyramid roof, modelled on the panel "Wachturm (Beispiel)" of the private design sheet (nothing copied). Generator `tools/gen/crown_tower.py` (+ `crown_tower_layout.py`, bpy-free single source of plan, collision and data; `crown_tower_preview.py`). State: uploaded, placed in the Vier Reiche draft (v114) and walk-tested, not published; NPCs cannot reach the platform. The ladder collision volume (TrussPart) ends at y 35.5, 0.5 above the deck, so a player cannot climb over the railing (top 38.5); walk-tested in Studio 2026-12-27 in the Vier Reiche draft (door opens, climb up and down, railings hold on three sides).

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_tower.py -- --replace
mise exec -- node tools/assets.mjs prepare env-crown-watchtower-<shell|top|yard|door>
py -I tools/gen/crown_tower_layout.py --check | --selftest | --write | --check-data
```

Floor plan (studs, +Y up, door at the bottom, origin = tower centre, Roblox data frame is (x, y, z) -> (x, z, -y)):

```
y=+11 +--- platform 22 x 22 at z 34..35, railing 3.5 ---+     y=+9  wall back (2 thick)
      |   y=+7 inner face      TRUSS 2x2 (x -1..1, y 6..8, half in the wall)
      |   +-----------------------------+  ladder foot marker "nocontainer_ladder" (x -2..2, y 2.4..7)
      |   | CHEST SPOT (-4.4, 3.8)      |  hatch 6 x 5 (x -3..3, y 2..7), climb column x +-1.5, y 3..6
      |   |      room 14 x 14           |
y=-7  |   +----[ DOOR 9 wide ]----------+  walls x +-7..9; door opening x +-4.5, clear 12.2 (arch top 12.8)
      |        hinge x -3.95, leaf opens OUTWARD (sweeps x -4.4..4.5, y -15.9..-7.1)
y=-9        flagstones, torches (+-7.6, -12.8); palisade x = +-15 (y -12.5..15), y = 15, front wings y = -12.5 (|x| 6.5..20): 13 wide path to the door
```

- Tower: outer 18 x 18 (collider straight; visible faces taper from 9 at z 4 to 7.7 at z 34), interior 14 x 14, walls 2, floor top 0.6 (a 0.6 step, no ramp needed), stone top 34, nine courses of large facing stones with colour variation, footing ring 10 half width up to z 4. Front: arrow slit (visual only) and a large lion banner 7 x 14; the lit window is in the +X face.
- Door: arched opening 9 wide, straight sides to 11.2, arch top 12.8 (clear 12.2, 9 wide at z 11). Leaf module pivot at the hinge, mount (-3.95, -7.5, 0.6); hingeSign -1 = outward, the open leaf lies outside the room.
- Platform: 22 x 22, deck z 34..35, hatch 6 x 5 at the back with deck on both sides, 2 x 1 notch for the truss, railing 3.5 high with solid plank panels, 8 thick posts, chunky knee braces, roof eave half width 12.6 at z 45.6 (collider underside 45.15) with a flat flare skirt to half 10.9, main slope to a truncated top, large gold finial, top at z 58.7.
- Climb: invisible 2 x 2 `TrussPart` (data field `ladders`, same shape as `vr_orchouse_data.luau`) half sunk into the back wall, z 0.6..35.5 (0.5 above the deck, so a player cannot climb over the railing), while the visual ladder mesh behind the climb column reaches z 38.9 (LADDER_TOP + 0.4). Not a collision box.
- Collision data (`tools/studio/crown_tower_data.luau`, generated, "Do not edit by hand"): exactly one box `floor`; the only boxes starting with `wall` are the four sides (front in two pieces); `lintel front`, `deck ...`, `railing ...`, `roof ...` (12 tilted slabs), `palisade ...` never start with `wall`; `nocontainer_ladder` has canCollide = false and canQuery = false; door collider, leaf hinge/hingeSign, chestSpot, footprint from the generated data (yard wings included). `--check` asserts that no solid collider or dressing volume stands in the climb column, hatch, doorway, inside door apron or the outward door swing, plus dimensions and naming; `--selftest` must fail for six broken variants (including a truss that reaches the railing). `tests/crown-tower.test.mjs` also fails when the data file is stale; `tests/shared/CrownTowerCases.luau` (own subject key, not `s.houses`) places containers over 24 seeds and checks the open leaf lies outside the room.

| Id | Content | Pivot |
| --- | --- | --- |
| `env-crown-watchtower-shell` | stone body, footing, door frame, window (`_Neon` pane), banner, interior, ladder | base centre, z = 0 |
| `env-crown-watchtower-top` | deck, joists, posts, braces, railing, roof tiles, trim, finial | same |
| `env-crown-watchtower-yard` | palisade (pale-tipped stakes, two rails; sides, back, front wings), boulders incl. one large at the front left, grass tufts, two torches (`_Neon` flames; left one prominent), flagstones | same |
| `env-crown-watchtower-door` | arched plank leaf with iron straps | hinge |

Review record: Claude worker, 2026-12-26, two passes; the front render of that run was black (camera inside a preview tree), re-rendered and reviewed by Claude on 2026-12-27. Renders opened and looked at (front, side, rear, three-quarter, crop at the sheet angle with the tower filling the frame, door close-up, lookout without roof, flat top cutaway, side-by-side with a crop of the sheet panel; kept outside git). Pass 2 moved the design closer to the sheet: front palisade wings with pale pointed stakes and two rails, large boulder at the front left, tufts, stronger taper, larger stones, plank-panel railing, flared roof eaves, arrow slit on the front, lit window on the +X face, larger banner, prominent left torch. Remaining differences to the sheet: tower is slimmer (18 x 34 as specified) and its taper is milder, flat toy shading instead of painted texture, the sheet's boulder is bigger, the palisade keeps a 13 wide path to the door, our banner hangs on the front face while the sheet's hangs on the side face. Limits: collision wall outer face stays at 9 while the visible top is 7.7; roof slabs are inscribed rectangles; furniture-free room.

## Castle walls (env-crownwall-*)

Modular castle pieces on a 16 stud grid, meant as the common grid for later kits of the other races: crenellated wall, corner, double-cell gate, stair and a stackable square tower. Modelled on the sections "Zäune & Mauern", "Türme & Burgmodule" and the example "Burgtor" of the private design sheet (nothing copied). Generator `tools/gen/crown_wall.py`, single source of grid, collision and composition rules `crown_wall_layout.py` (bpy-free), composed renders `crown_wall_preview.py`.
**State: built, checked offline and uploaded 2026-12-27 (ids: assets/catalog/roblox-model-ids-crown.md). Six modules (wall, gate, tower-base, tower-mid, tower-crown, tower-roof) placed 2026-12-27 as the gate line in the Vier Reiche draft v121 (VierReiche/village_muehlfurt/Buildings/b34_env-crownwall-gateline, not published) and partly walk-tested; corner and stair were only viewed in a blank Studio place, not placed or walk-tested.**
Walk test (Claude buildings session, 2026-12-27, default-size character): tower A door (reused `env-crown-watchtower-door`) opens, the character walks in, the ladder climbs. **Open defect:** stepping off the ladder needs a jump; walking away climbs down. By jumping the walkway is reached; the walkway across the gate into tower B works; the front parapet holds; walking under the gate works. In tower B the ladder was climbed but the crown deck was **not** reached by a player in the real module (only a synthetic test rig reached such a deck by jumping). Not tested: tower B door, containers, Orc body size, ring composition.

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_wall.py -- --replace
mise exec -- node tools/assets.mjs prepare env-crownwall-<wall|corner|gate|stair|tower-base|tower-mid|tower-crown|tower-roof|round-base|round-mid|round-crown|round-roof|keep-base|keep-mid|keep-crown|keep-turret|keep-plinth|keep-stair|keep-front-turret>
py -I tools/gen/crown_wall_layout.py --check | --selftest | --write | --check-data
mise exec -- blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_wall_preview.py -- --views front,threequarter,rear,ring,inside,gate,walk,parts --out DIR
                                                                 (round towers: --views round,round-front,round-inside,round-corner,round-gate,round-room,round-deck,round-top,round-parts; keep: --views castle,castle-front,castle-rear,castle-court,keep,keep-front,keep-side,keep-rear,keep-door,keep-hall,keep-stair,keep-top,keep-parts;
                                                                 raised keep: --views raised,raised-front,raised-side,raised-rear,raised-stair,raised-eye,raised-top,raised-roof,court,court-side)
mise exec -- blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_wall_preview.py -- --modules   # after prepare: coloured views per module (the prepare renders ignore the vertex colour)
```

Grid: cell 16 x 16, storey 16, walkway top at 16 (Roblox y). Outside of the castle = -Y in Blender (+Z in Roblox). The pivot of a module is the centre of the bounding rectangle of its occupied cells, so `position = pivot(cells, yaw)` stays on the grid for every multiple of 90 degrees; other angles are rejected.

| Id | Cells | Content | Walkway edges (yaw 0) |
| --- | --- | --- | --- |
| `env-crownwall-wall` | 1 | strip 12 deep (y +-6), walkway 9 wide, front parapet 3 with merlons to 5.5, rear parapet 2 | -X, +X |
| `env-crownwall-corner` | 1 | turns the walkway, outer sides -Y and +X | -X, +Y |
| `env-crownwall-gate` | 2 along x | arched passage 12 wide, 14 clear in the collision data; deck slab y 14..16; portcullis lattice is visual only (no collider), tips at 9, so jumping in the passage clips it | -X, +X |
| `env-crownwall-stair` | 2 along y | wall cell in front, stair cell behind it (courtyard); ramp collider 9 wide, 16 up over 18 (41.6 degrees), foot on the cell border | -X, +X |
| `env-crownwall-tower-base` | 1 | 0..16, room 13 x 13, doorway 9 x 12.2 in front for `env-crown-watchtower-door` (opens outward) | none (closed) |
| `env-crownwall-tower-mid` | 1 | 16 high, own slab with hatch, lion banners; doorways 6 wide x 12 on both sides | -X, +X (first mid only) |
| `env-crownwall-tower-crown` | 1 | 16 high, lookout on corbels (19 x 19), parapet 3, merlons 5.6, timber lantern storey, clear height 11.6 | none |
| `env-crownwall-tower-roof` | 1 | pyramid roof, finial, pennant, two banners | none |

Rules (all enforced by `check_composition`, every rule has a negative selftest):

- Towers are inline only: the walkway passes through the side doorways of the first mid. A walkway edge that meets a tower's front or back is an error; use the corner wall for turns.
- A tower is base (0..16) + first mid (16..32) + any number of further mids + crown + roof, one yaw for the whole stack. Base + roof or a missing crown is rejected.
- `tower-mid` is one asset with two uses: for the first mid (`first = true` in the placement list) delete the mesh parts `doorway-plugs` and `doorway-plug-windows`; further mids keep them and add `plugBoxes`.
- Each segment above the ground owns its floor slab (1 thick, inside the walls of the segment below, hatch 6 x 4.5 at the back wall). The walk lane beside the hatch is solid over the full doorway width.
- Climb column: one 2 x 2 TrussPart per segment at the same place, half sunk into the back wall, ending 0.5 above the deck it serves. At the walkway storey the next truss continues, so a climber must step or jump off sideways. Studio walk test 2026-12-27: stepping off needs a jump and walking away climbs down (open defect).
- The cell in front of the tower door, both sides of the gate passage and the cell at the stair foot must stay empty.
- Open walkway ends are counted. The ring example has none; the gate line has two, and `endcaps` in the data gives the position and size of a plain stone Part (4 high) for each. There is no mesh for it.
- Only `tower-base` and `keep-base` are Houses (one box `floor`, five boxes `wall*`, `nocontainer_ladder` or `nocontainer_stair`, `chestSpot`, `footprint`). Boxes of all other modules never start with `wall` or `floor`, so `HouseLayout` cannot read them as a room.
- These modules do **not** join the `env-greenvale-crownkeep-*` modules: those have a walk height of 7.0 m, this kit has 16 studs. Do not mix them in one wall.
- Default Roblox jump height (7.2 studs) clears the merlons; the battlement is not a barrier against jumping off.

`tools/studio/crown_wall_data.luau` (generated) holds per module the boxes, ladders and openables and four placement lists (`position`, `yaw`, `cell`, `level`): `round_ring` (see Round towers), `castle` (see Keep), `gate_line` (tower, wall, gate, wall, tower) and `ring` (5 x 5 cells, gate in the east side, inline tower, stair). The `yaw` is only the module yaw; a GLB import can carry its own part yaw (townhouse: 180 degrees).
Tests: `tests/crown-wall.test.mjs`, `tests/shared/CrownWallCases.luau`.

Review record: Claude worker, 2026-12-27, two passes. Opened and looked at: front, side, rear and three-quarter of all eight modules; the gate line from the front, three-quarter, rear, gate close-up and side doorway; the ring from outside and inside (kept outside git). Pass 2 fixed hidden arrow slits, daylight through parapet joints, holes in the doorway plugs, open post tops, floating roof banners and gate banners behind the braziers.
Remaining differences to the sheet: the example "Burgtor" has round towers without roofs, ours are square with the blue lantern roof; its corbels are larger; the portcullis lattice hangs in the arch like the sheet, tips at 9 studs, visual only (a jump in the passage, 14 clear, clips it; `PORTCULLIS_TIP_MIN` 8.5 in `crown_wall_layout.py` guards the lowest tip); braziers burn orange (own glow material); flat toy shading instead of painted texture. Open in Studio: stair ramp, hatch step-off (defect above), tower B door, containers, Orc body size, ring composition, import scale and part yaw, look of the glow parts. Walked 2026-12-27: tower A door swing, ladder, walkway via jump, gate walkway into tower B, front parapet, passage under the gate.

### Round towers (env-crownwall-round-*)

Round enterable towers for the same grid, walls and gate: `round-base`, `round-mid`, `round-crown`, `round-roof`. Same generator, layout file, preview and data file as above.
**State: built and checked offline 2026-12-29; uploaded 2026-12-29 (ids in assets/catalog/roblox-model-ids-crown.md); tried in a scratch Studio scene 2026-12-29, not placed in any real map.** Claude walked it with a default R15 player avatar and the generated collision boxes, from the ground door up both flights to the crown deck and along the wall walk both ways, without jumping. Visual parts need a 180 degree turn at placement (GLB import yaw).

- **Body.** Centred on one cell, outer radius 11 (3 more than the cell), clear inner radius 8, 24 facets of 15 degrees, storey 16. A wall ends at 8 studs from the tower centre, inside the shell, so it never reaches into the room.
- **Sides.** Openings (6 wide, 12 high) exist only at the module angles 0 (+X), 90 (+Y) and 180 (-X); 270 (-Y, outside of the castle at yaw 0) is the stair side. Every placement of `round-base` / `round-mid` carries `sides`: `wall`, `door` or `closed` per angle, the same for the whole tower. Straight tower: walls 0 and 180, door 90 (into the castle). Corner tower: walls 90 and 180, turned by the yaw; the free side looks out of the castle, so it is closed and the tower is entered from the wall walk.
- **Openings in the asset.** `plug-<angle>` + `plug-panes-<angle>` wall an opening up (blind arch with a slit window); `door-<angle>` (base only) is the sill with an oak leaf that stands open. The placing tool removes the parts a side does not use and adds `plugBoxes` or `doorBoxes` (rules in the header of the data file). A fresh import shows all plugs **and** all three doors. The leaf is fixed: it is no openable. In the first mid (`first = true`) a `wall` side is the walkway doorway; all other sides and all higher mids stay walled up.
- **Stair.** No ladder. One flight per storey at the same place, 197.5 to 342.5 degrees counter-clockwise, 3 wide (radius 5 to 8), twelve tilted boxes. Slope 44.3 degrees measured on the centre line (radius 6.46); along the inner edge the height gain corresponds to 51.6 degrees, there the boxes form steps of 0.3. The top box ends about 0.55 below the deck (one small step up). The deck opening runs from 262.5 to 342.5 degrees; from the arrival you walk past the sides 0, 90 and 180 to the next flight. A 3 high rail (with collision) guards the opening; the open side of the flight itself has no rail.
- **Lane.** The straight way 0 to 180 is 6 wide (module y -1.5 to 4.5) with solid deck; in front of a doorway the shell narrows the 9 wide walkway to those 6.
- **Crown and roof.** Crown: overhanging deck, parapet 3, twelve merlons to 5.6; it is a complete open lookout, a round tower may end with it. `round-roof` (pivot 16 above the crown deck, as in the square tower) brings its own six posts, which stand on merlons; eave 9 above the deck, cone 15 high, gold finial, pennant.
- **Windows.** Slits 1.4 wide are real openings with panes in the two glass tones of the crown house kit; the placing tool sets the meshes in `glassParts` to Glass, colour 170/205/225, transparency 0.6, no light. The GLB itself is opaque. The panes are solid (shell box).
- **Not a House.** `HouseLayout.room` reads a rectangle from boxes named `wall*`; a round room with a stair along the wall is none, so `round-base` has no containers and no box is named `wall*` or `floor*`. Loot in round towers needs its own rule.
- **Checks** (each with a negative selftest): slope, headroom 7 over the whole flight and the way to the next one, steps and gaps of the flight, doorways free, solid deck and free lane (now over yawed and tilted boxes, for all modules), door zone free of neighbour boxes, no gap between wall end and shell, side flags. Overlaps use an oriented-box test. A wall may enter the shell only at a side flagged `wall`, and only boxes named `shell ...` are exempt.
- **Example** `round_ring`: 8 x 5 cells, four corner towers (one without a roof), two straight towers beside the gate (one with two mids), stair in the north side.

Review record: Claude worker, 2026-12-29, three passes. Opened and looked at: front, side, rear and three-quarter of all four modules, the round ring from outside, inside, corner, gate, crown without a roof, the ground room and the view through the walkway doorways (kept outside git; the two interior views have a fill light, without it the closed room is almost black). Fixed on the way: planks showing between the roof tiles, black deck tiles from faces in one plane, a dark slot under the walled-up doorways. Compared with the reference picture, the roof stands on posts with an open gap above the merlons, and the towers are wider.
Open: Orc size and camera inside the room not tested, no tool applies `sides` yet, glass look, streaming, placement in a real map, loot.

### Keep (env-crownwall-keep-*)

Free-standing main tower (Bergfried) on 2 x 2 cells of the same grid: `keep-base`, `keep-mid`, `keep-crown`, `keep-turret`. Same generator, layout file, preview and data file as above. Modelled on the keep front of the private courtyard picture (nothing copied).
**State: built and checked offline 2026-12-29, uploaded 2026-12-29 (moderation Approved). Tried in a scratch Studio scene 2026-12-29 with the default R15 avatar and the generated collision boxes: walked from outside through the portal (leaves posed open by the test script, door collider left out) up three flights through two mids to the roof deck at 48 studs without jumping; glass panes looked clear on screenshots; the visual parts need a 180 degree turn at placement. Not placed in a real map.**

| Id | Cells | Content |
| --- | --- | --- |
| `env-crownwall-keep-base` | 2 x 2 | 0..16, outer 32 x 32, hall 28 x 28 (clear height 15, 14.2 under the joists), portal 10 wide and 12.6 clear in front (-Y), stair, six arched windows, three lion banners |
| `env-crownwall-keep-mid` | 2 x 2 | 16 high, own deck with stairwell, stair, eight arched windows, a large banner in front and at the back; may be repeated |
| `env-crownwall-keep-crown` | 2 x 2 | flat roof, overhang 1.5 on corbels, parapet 3, five merlons to 5.6 per side, rail around the stairwell |
| `env-crownwall-keep-turret` | 1 | round corner turret (about 6.3 wide), body 9 high, blue cone to 17.5, finial and pennant to about 22; decorative, not enterable |

- **Stack.** base + 1 or more mids + crown + four turrets, one yaw for base, mids and crown. The turrets stand on the four cells of the crown level; the yaw of a turret picks its corner (cell offset 0,0 = 0; 1,0 = 90; 1,1 = 180; 0,1 = 270, whatever the yaw of the keep). The parapet ends at the turrets, so a crown without all four is rejected. The pennants therefore point away from the keep in four directions.
- **Portal.** One openable record `door-1` with the meshes `Leaf1` / `Leaf2` of the asset (pivot at the hinge foot, both open outward by 90 degrees, 8.5 clear between the open leaves). It must be a tagged openable named `door*`: `HouseContainers` finds houses only through their openables, and `HouseLayout` places nothing without a door. The two cells in front must stay empty.
- **House.** `keep-base` is a House (`floor`, five `wall*` boxes, `chestSpot`). `CrownWallCases` runs `HouseLayout.plan` over 24 seeds: three containers every time, none on the stair, at its foot (`nocontainer_stair`) or in the entrance, no shelf or cupboard in front of a window or the hall banner (`nocontainer_window ...`, `nocontainer_banner`; markers without collision). The upper storeys are no Houses and get no containers.
- **Stair.** No ladder. One straight flight per storey against the +X wall, 4 wide, from y -9.5 (foot, front) to 7.5, slope 43.3 degrees, one thin tilted box (0.5) without supports, so the flight below stays open. It is on the same side in every storey: you arrive at the back, walk forward beside the stairwell and turn into the next flight. The box ends about 0.5 below the deck (one small step). Lowest headroom 7.47, at the edge of the stairwell. Banister and deck rail have collision.
- **Windows.** Arched, 2.8 wide, real openings with clear panes in the two glass tones, no glow; `glassParts` as for the round towers. Collision is the solid wall box.
- **Free-standing.** The keep has no walkway edges; a wall walk or a round tower side flagged `wall` that meets it is an error. It stands on the ground or, with podium and outer stair, 6 studs higher (see Raised front).
- **Checks** (`keep_door_errors`, `keep_walk_errors`, `keep_stack_errors`; each with a negative selftest): slope, headroom 7, gaps and steps of every flight, arrival, lane beside the stairwell and way to the next foot solid and free (with the turrets in place), doorway, leaves (names, outward, fill the opening, no fixed leaf), chest spot, marker, box names, no ladder, stack grammar, turret corners, neighbours. One, two and three mids at all four yaws are checked.
- **Example** `castle`: the ring with round towers, 8 x 8 cells, with a raised keep of two mids (roof deck at 54) and the central front turret on the axis of the gate.

Review record: Claude worker, 2026-12-29, two passes on offline renders (kept outside git). Opened and looked at: front, side, rear and three-quarter of all four modules, the assembled keep from the same four sides, portal, hall, stair in the middle storey, roof, and the castle from the front, outside, behind and the courtyard. Fixed on the way: black strips on the wall tops of the roof (faces in one plane), a black rail post, the upper banner behind the corbels, gaps between the closed leaves and the arch. The interior views have a fill light. Differences to the picture (before the raised front below was added): one square body instead of a stepped front with a central turret, no outer stair, no ivy, no lanterns, windows clear instead of lit.
Open: door swing through the game's openable system, loot in Studio (only the Lune test), Orc size, camera, streaming, hall light (dark without fill light in Blender; in Studio it was readable in daylight), placement in a real map.

#### Raised front (keep-plinth, keep-stair, keep-front-turret)

Podium, outer stair and central turret for the same keep, after the private courtyard picture (nothing copied). The four keep modules above are unchanged; a keep without these parts is valid as before.
**State: built and checked offline 2026-12-29, uploaded 2026-12-29 (moderation Approved). Tried in a scratch Studio scene 2026-12-29 with the default R15 avatar and the generated collision boxes: walked on foot from the courtyard up the front stair through the portal (leaves posed open by the test script) into the hall, up the first hall flight, and from the hall back down to the courtyard, without jumping; the roof deck was not walked on the raised keep. Not placed in a real map.**

| Id | Cells | Content |
| --- | --- | --- |
| `env-crownwall-keep-plinth` | 2 x 2 | solid podium 32 x 32 x 6; foot course and cap band stand out up to 0.75 (visual) |
| `env-crownwall-keep-stair` | 2 along x, 1 deep | run 10 deep rising 6 (31.0 degrees), 16 wide, eight steps over one ramp collider; landing 6 deep; cheek walls 2.2 wide and 2.2 above the ramp; foot piers with a lantern (iron, clear panes in `glassParts`, no light); two tall stepped buttresses beside the portal, two low ones at the corners |
| `env-crownwall-keep-front-turret` | 2 x 2 (pivot of the keep) | turret over the middle of the front parapet, 8.5 wide, body 15 high, cone to 26.5, pennant to about 33, lion banner; decorative, not enterable |

- **Together or not at all.** A raised keep needs `keep-plinth` (cell and yaw of the keep) **and** `keep-stair` (exactly the two cells in front of the portal, same yaw). Either one alone, or both at a keep on the ground, is an error.
- **Lift.** Every storey and every turret of a raised keep is placed 6 higher. The placement list says so with `lift = 6`; `position` already contains it (`position.y = level * 16 + lift`). Only 0 and 6 are accepted, the same for the whole stack; no other module can be raised.
- **Cells.** The two cells in front of the portal must stay empty except for that stair, and the two cells in front of the stair foot must stay empty too.
- **Leaf swing.** The arc of both leaves is tested every 2 degrees (0.1 margin) against the colliders of all other placements. The open leaves reach 4.47 onto the landing: 1.53 stays free in front of them, 1.40 beside them to the buttresses.
- **Way up.** `keep_front_errors` walks from the ground over run and landing to the sill of the portal: slope, headroom 7, no gap, no step above 0.75. The sill is one step of 0.6, as on the ground.
- **Front turret.** Optional, at most one, yaw, level and lift of the crown. Its mesh swallows the middle merlon of the front; its collider stays behind the parapet up to the merlon tops (5.6) and is a full octagon only above them, so it never overlaps the crown. The walk check of the keep includes it.
- **Flight foot.** The cut end of the hall flight sinks 0.4 below the floor (into the ground, or into the podium); this one pair of boxes is exempt from the overlap test.
- **House.** `CrownWallCases` runs the container layout of the hall a second time with the podium and stair boxes of the `castle` example around it: three containers for all 24 seeds.

Review record: Claude worker, 2026-12-29, on offline renders (kept outside git): front, side, rear and three-quarter of the three modules and of the assembled raised keep, stair close-up, roof, and the castle courtyard. Differences to the picture: the keep keeps its narrow square body (no wide wings and no stepped upper block), the lanterns are unlit and stand only on the foot piers, no ivy, planters or trees.
Open: door swing via the openable system, loot in Studio, roof walk on the raised keep, Orc size, camera, real map. Visual parts need a 180 degree turn at placement.

## Fences and walls (env-crownfence-*)

Low and high stone wall, wall corner, low post-and-rail fence, high plank fence, simple arched gate and large arched double gate on an **8 stud segment** (half the 16 stud castle cell). Modelled on the row "Zäune & Mauern" of the private design sheet (nothing copied). Chunky pale grey blocks, warm orange-brown wood, flat toy colours as vertex colour. Generator `tools/gen/crown_fence.py`, single source of dimensions, collision, rules and data `crown_fence_layout.py` (bpy-free).
**State: built, checked offline and uploaded 2026-12-27 (ids: assets/catalog/roblox-model-ids-crown.md). fence-high-half and fence-corner (added 2026-12-27) were uploaded 2026-12-28. The first seven models were only viewed in a blank Studio place for the catalog pictures (colours and size correct); not placed and not walk-tested.**

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_fence.py -- --replace
mise exec -- node tools/assets.mjs prepare env-crownfence-<wall-low|wall-high|wall-corner|fence|fence-high|fence-high-half|fence-corner|gate|gate-arched>
py -I tools/gen/crown_fence_layout.py --check | --selftest | --write | --check-data
```

| Id | Segments | Collision (Blender frame, studs) | Look |
| --- | --- | --- | --- |
| `env-crownfence-wall-low` | 1 | body 8 x 3 x 2.8 plus two end blocks to 3.6 | two block courses, raised end blocks |
| `env-crownfence-wall-high` | 2 along x | one box 16 x 4 x 15 | five courses of big blocks (3 high), raised end blocks to 16.5 (visual) |
| `env-crownfence-wall-corner` | 3 in a 2 x 2 footprint (L) | two boxes 4 thick, 15 high: arm centrelines y = -4 (to the -X edge) and x = +4 (to the +Y edge); cells (-4,-4), (+4,-4), (+4,+4), the fourth empty | raised blocks at both arm ends and the outer corner (+X, -Y) |
| `env-crownfence-fence` | 1 | ONE box 8 x 1.2 x 3.6 | two posts, two rails |
| `env-crownfence-fence-high` | 2 along x | ONE box 16 x 1.6 x 15 | vertical boards, two rails, pointed posts (tips to 16.6, visual) |
| `env-crownfence-fence-high-half` | 1 | ONE box 8 x 1.6 x 15 | short high piece, so high wooden lines go in 8 stud steps |
| `env-crownfence-fence-corner` | 2x2 L | two boxes, 15 high | wooden replacement for wall-corner; same cells, pivot and edges |
| `env-crownfence-gate` | 2 along x | thick posts (2.6 wide, 2.4 deep) and narrow side panels 15 high, closed leaf 8 x 15 | arched plank leaf, rails, brace, iron straps, ring handle |
| `env-crownfence-gate-arched` | 2 along x | posts 2 wide, 3.4 deep, 15 high, closed leaf 12 x 15 | two leaves under one arch, two iron bands, two ring handles |

Rules (enforced by `crown_fence_layout.py`, each with a negative selftest):

- **Grid and pivot.** Pivot = centre of the occupied segments at y = 0, yaw only in multiples of 90 degrees. The low wall and the low fence take one segment; the high wall, the high fence and both gates two along x (16 wide, roughly square next to 15 high); the corner is an L of three segments in a 2 x 2 footprint with the pivot at the footprint centre. Every collider must stay inside the bounding rectangle of its segments and must not reach into an empty segment (the corner's fourth). Every declared edge names its segment explicitly, and a solid collider must reach that footprint edge on the segment's centreline (`edge_errors`).
- **Jump heights are derived, not typed.** `RaceData.luau` gives the slowest multiplier (Dwarf 0.85, height 7.2 x 0.85^2 = 5.2); the server caps multipliers at 1.2 (7.2 x 1.2^2 = 10.37). Low pieces (wall-low, fence): every collider top <= 3.8 (and <= 75 percent of the slowest jump), so every race can jump them. High pieces (wall-high, corner, fence-high, fence-high-half, fence-corner, both closed gates): every collider top >= 15 = ceil to 0.5 of (10.37 + 3.8 + 0.5), so they cannot be cleared even from an adjoining low piece (3.8 + 10.4 < 15). Raising the cap or adding a poorer jumper changes the derived limits and fails the check. The 7.2 base is Roblox's JumpHeight default; the server actually sets JumpPower 50 (`SurvivorCoreAdapter.luau`), about 6.4 studs at default gravity (Dwarf about 4.6). The high limit (15) still holds. The low limit does not meet the 75 percent rule with these real values (3.8 is 83 percent of 4.6): the Dwarf still clears 3.8 on paper, but with less margin than intended, and jump tests in Studio are still open.
- **A fence is ONE solid box per segment**, never one per rail (rails would be climbable). No box of the kit is named `wall*` or `floor*`, so `HouseLayout` cannot read it as a room.
- **Gates have exactly ONE openable record** (pattern `vr_orchouse_data.luau` and `EldoriaDoors.server.luau`): the collider is the closed leaf (15 high) and is removed while open. The leaves are meshes **inside the gate asset**: modules `Leaf1` (and `Leaf2` for the double gate) with their pivot at the hinge foot, outer face to -Y, as the crown watchtower door; `Leaf1` runs +X from its hinge (hingeSign -1), `Leaf2` runs -X from its hinge (hingeSign +1, mirrored like the orc double door); both open outward. In the data file the leaf record carries `asset` (= the gate id), `mesh` (= `Leaf1` / `Leaf2`), `position` (hinge), `runsX`, `leafLength`, `leafBack`. Clear width: 8 (simple gate) and 12 (double gate), no lintel and no collider above the opening; the leaves must close the opening.
- **Compositions.** `check_composition` rejects overlapping segments, colliders outside their segments, overlapping colliders and open ends (counted). `yardWood` is the same kind of closed yard with wooden pieces only (fence-corner, fence-high, fence-high-half, one gate). Examples in the data: `yard` (closed 6 x 6 segment ring of 48 x 48 studs: four 2 x 2 corners, high wall twice, high fence, double gate; it must also close with 0 open ends turned by 90, 180 and 270 degrees) and `line` (low wall, low fence, high fence, simple gate, high wall; two open ends).
- Not joined with the 16 stud castle wall kit: a piece of this kit is half a castle cell; combine them only on a common 8 stud grid.

`tools/studio/crown_fence_data.luau` (generated) holds the jump limits, per module the boxes, edges and openables, and the two placement lists. Tests: `tests/crown-fence.test.mjs`, `tests/shared/CrownFenceCases.luau`.
Review record (fence-high-half, fence-corner): Claude, 2026-12-27. Coloured renders front, side, rear and three-quarter of both pieces opened and looked at (kept outside git): boards, two rails and pointed posts match fence-high; thin slits between boards are visual only, the collision is solid. Studio view still open.

Review record: Claude worker, 2026-12-27. Renders (front, side, rear, three-quarter per module plus two line-ups; kept outside git) opened and compared with the sheet. Rework 2026-12-27 (second pass, closer to the sheet): 16 wide high pieces, L corner, five big courses on the high stone, two on the low wall, thicker gate posts and narrow panels. Remaining differences to the sheet: the high pieces are 15 high because of the jump rule, so they stay taller than the sheet's squat ones (16 x 15 is roughly square); the sheet's crenellated wall (Zinnmauer) is not part of the kit; the sheet's high wall has a stepped top, ours two raised end blocks; the simple gate sits between wide plank panels so that it fills its two segments; flat toy shading instead of painted texture. Open in Studio: import, scale and part yaw, Leaf pivots at the hinge, swing direction, walk and jump test with every race, adjacency to low pieces.
