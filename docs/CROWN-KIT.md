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
- Catalog state: `placed` (draft only). Imported and walk-tested (main room, wing) in an unpublished test place with collision parts from `crown_kit_layout.colliders()`; placed in the Vier Reiche draft v110 as `village_muehlfurt/Buildings/b32_env-crown-townhouse` (door tagged EldoriaOpenable; HouseContainers adds containers at server start; no own furniture). Terrain under the house repainted Grass to Ground; a few blades may still show at the back wall. Two play starts only, no seed sweep; containers vary per start (server cap 150). An enemy can stand in the wing passage.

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
