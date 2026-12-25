# Hideout models (campfire, tent, house, cottage)

Blender models meant to replace the plain-Part Hub hideout of `src/shared/Eldoria/HideoutBuild.luau`.
Status: **uploaded (2026-12-25, approved Model assets) and wired into the server runtime; house door walked in Studio play.**
The runtime keeps the Part recipe as fallback. See section 6 for what the code does and what is unverified.
The half-size `hideout-cottage` is **built only: not uploaded, not wired into the runtime, not seen in Studio** (section 9).

Style: lively wooden medieval, neutral for all players, with one quiet mark per race: human timber framing,
elf leaf carving, dwarf dressed stone with a rune frieze, orc hide and horned skull.

## 1. House floor plan (made before the model)

1 character = 1 stud across, 1 line = 2 studs. Top = back (game z -20), bottom = door side (game z +20).

```
      x -24       -14          0          +10  +15    +24
z -20  P=========[chimney]===================WWWWWW===P
       |        HHHHHHHHHH                   [CHST]   |   CHST stash (15, -15.5)
       |        H  fire  H                            |   fire (-14, -14.5)
z -12  W        hearthstone            rrrrrrrrr      W
       W          pelt                 r  rug  r      W   window z -11..-5
       W                    (chandelier)       r      W
z  -4  | BB                            rrrrrrrrr     S|   BB barrels, S wall shelf
       | BB                            -bench-       S|
z   0  |                    :     :    [TABLE]       S|   table (11, 1)
       |                    :     :    -bench-       S|
z  +4  W [bed foot]         :     :                   W
       W [   BED  ]         : free:                   W   window z 5..11
       W [        ]         :     :                   W
z +12  | [ pillow ]         :     :                   |   bed (-17.5, 9), head at z 14
       |                   D       D                  |   D open door leaves
z +20  P====WWWWWW=========/       \=======WWWWWW=====P   door x -4..4, windows x -17..-11 and 11..17
             [flowers]   o [ steps ] o L  [flowers]       o porch posts, L lantern (7, 21.1)
            [log bench]                   [hay][barrel]
z +34                       landing
```

Walls 2 studs thick, floor at y 1.4, wall top at y 15.2, ridge at about y 32, windows y 5.2..11.2. Woodpile outside the west wall.
Open roof frame: no ceiling, the tie beams are at y 15.

Campfire: fire in the centre, seats at (5.7, 2.6) and (-3.6, 5.45), stash (-5.6, -4.4), firewood (5, -5), skull stake (6.2, -0.9).
Tent: ridge along z, entrance at z +7, bedroll left at the back, stool and pack right, lantern post (-3.6, 10), stash (3.4, 10).

## 2. Runtime contract

Read from `HideoutBuild.luau` and `tests/shared/HideoutBuildCases.luau`. Studs, game axes (x, y up, z towards the door).
Blender axes: `x = game x`, `-Y = game +z` (door side), `Z = game y`. Pivot of the whole model: plot centre on the ground.

| | campfire | tent | house |
| --- | --- | --- | --- |
| `footprint` half x, z (model must stay inside) | 9, 8 | 8, 13 | 28, 25 (outer walls 48 x 40) |
| stash chest, bottom centre, size | (-5.6, 0, -4.4), 4 x 2.5 x 2.5 | (3.4, 0, 10), quarter turn | (15, 1.4, -15.5) |
| light points (at most 2 / 2 / 3) | flame (0, 1.3, 0) | lantern (-3.6, 5.15, 10) | ember (-14, 2.45, -14.5), lantern (7, 9, 21.1) |
| must stay free | landing (0, 0, 34) | entrance | corridor x +-3, y 2.2..7.5, z -8..34; door gap 8 x 10 |

- Own meshes, so that the runtime can tag, light or animate them: `chest`, `flame`, `flame-core`, `ember`, `lantern-glow`,
  `candles`, `glass`, `door-left`, `door-right`.
- The door leaves are baked **open**; each has its pivot on the hinge. The turn that closes it is in the module note of the spec.
- Every visual mesh is `CanCollide = false`; players collide with the `COL ...` boxes of `<id>-collision.glb` only.
- Collision shapes: an axis-aligned proxy is a `Box`; a rotated one is a `Hull` of its 8 rotated corners (tent canvas, roofs,
  campfire seats and firewood), never its world AABB. `collisionSpec.proxies` stores `sizeStuds` = the **unrotated** size,
  `centerStuds`, `rotationDeg` (Blender x, y, z in degrees, applied as Rz * Ry * Rx; Blender axes, z up, door side -Y) and
  `fidelity`. A rotated Hull is therefore the oriented box of that size.
- The generator stops when a mesh or a collision proxy (effective shape: Box = AABB, Hull = convex hull, tested with SAT, so a
  volume wholly inside a proxy counts) enters a free volume, or when the model leaves the footprint. The tent entrance is a
  stepped volume: body x +-1.2, y 0.4..3.2, and head x +-0.6, y 3.2..5.0 (only the non-colliding `flaps` module is exempt
  in the head). Numbers for the runtime are in `runtimeContract` and `collisionSpec` of `assets/specs/hideout-*.json`.
- `tests/hideout-collision.test.mjs` recomputes the shapes from those specs (it does not read `blockedBy`) and also detects
  the old tent canvas stored as a world AABB. Walkability is **not tested in Studio**; the checks are geometric only.
- Differs from the Parts: two steps lead to the plinth, there is a porch (posts at x +-5.9), tent bedroll and stool stand aside.

## 3. Reuse decision

| Existing | Decision |
| --- | --- |
| `gv_lib` Build/module/col_box/finalize, `common` shapes | reused unchanged |
| `surprises_trim.Sheet`, `process_objects` | reused through a wrapper (`hideout_lib.finalize`); `sheet_for`/`finalize` parse surprise ids and are not called. `split_glow` is not needed: glow is modelled as its own modules |
| `greenvale-trim`, `crownguard-interior-trim` textures | reused, nothing new generated |
| `env-surprise-hum-inn-house` | mesh not reused: about 29 x 21 studs, one mesh, no door leaf, slab roof. Its wall-with-openings function `surprises_hum3.run` is reused |
| `env-surprise-hum-bandit-tent` | not reused: other size and stash/lantern places, stiff canvas |
| `cottage-bed`, `cottage-table`, `cottage-hearth` | not reused: single meshes with other sizes than the contract places; the bed, table and hearth here carry the race marks. They remain usable as extra furniture |

## 4. Modules

At most 3000 triangles each; one sheet per module (`ext` = greenvale-trim, `int` = crownguard-interior-trim, `flat` = no sheet).

- **hideout-campfire**: ext `fire-ring`, `logs`, `seats`; int `camp-gear`, `chest`; flat `flame`, `flame-core`.
- **hideout-tent**: int `canvas`, `flaps`, `frame`, `stones`, `interior`, `lantern-post`, `chest`; flat `lantern-glow`.
- **hideout-house**: ext `foundation`, `steps`, `wall-*`, `windows-*`, `corner-posts`, `gable-*`, `roof-frame`, `roof-front`,
  `roof-back`, `roof-ridge`, `porch`, `chimney`, `yard-front`, `yard-store`, `woodpile`, `creeper`; int `floor`, `door-left`,
  `door-right`, `hearth`, `table`, `bed`, `shelf`, `fittings`, `chest`; flat `glass`, `ember`, `lantern-glow`, `candles`.

Thatch exists only on the exterior sheet and cloth only on the interior sheet, which decides the sheet of those modules.

## 5. Build and look

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/hideout.py -- --only hideout-house --replace
mise run assets prepare hideout-house
blender --background --factory-startup --disable-autoexec assets/source/hideout-house.blend --python tools/gen/hideout.py -- --beauty
```

`--beauty` writes perspective and interior views to `assets/previews/<id>/` (ignored by Git) and does not save the file.

Render review: front, side, rear, three-quarter, perspective and interior views looked at by the building agent (Claude) on
2026-12-25. The owner's review is still open.

## 6. Runtime status (server wiring)

Studio play 2026-12-25 (local file): all three stages swapped in, house door walked through, camera stayed inside. Open: tent entrance walk, two players, live-server LoadAsset.

Asset ids (Model, owner userId 12232298137, moderation Approved, sha256 of the uploaded GLBs): `assets/catalog/roblox-landscape-asset-ids.md`
and the sidecars `assets/catalog/models/hideout-*.json`.

- **Data**: `src/shared/Eldoria/HideoutModels.luau` is GENERATED by `node tools/hideout-models.mjs` from the specs, the sidecars and
  the flat colours in `tools/gen/hideout*.py` (asset ids, module names and extents, flat colours, collision proxies converted to
  Roblox axes, light points). `tests/hideout-models.test.mjs` (`mise run test:assets`) fails when it is stale; the Lune cases
  recheck it against the specs.
- **Loading**: `src/server/HideoutModelLibrary.luau`, started from `EldoriaSettlement` after its realm early return, loads each
  asset once with the bounded wait, retry and late-result cleanup of `FigureLibrary.loadAsset`. Scripts are stripped. It checks
  every module name (`Hideout <stage> | MOD <module>`) and MeshPart size against the spec, then aligns the model on the chest
  module (turn of 180 degrees about Y, the loaded door faces -Z) and cross-checks the yaw with the light modules (2 studs).
  Any failure keeps the Part recipe and warns once. Rules: `src/shared/Eldoria/HideoutModelRules.luau` (pure).
- **Build**: `HideoutBuilder` builds the Part recipe at once. When the models are ready they replace the Parts in one frame
  (Stash part kept invisible with its prompt, StashBand removed, no duplicate chest box); players inside a new solid go to the
  landing point; a late result never touches a replaced, removed or left building. A stage that is already ready is built
  with the models directly.
- **Look and collision**: visual meshes are anchored, `CanCollide/CanQuery/CanTouch = false`; flat modules get their colour
  (flames, embers, glow Neon; glass Glass at 0.6). Collision boxes are anchored Parts from the specs (Hull = rotated box).
  Wall, roof, gable and tent-canvas boxes stay Transparency 0 with a zero-scale BlockMesh so the camera collides with them;
  other boxes are invisible. Lights and fire sit at the contract light points.
- **Not verified**: InsertService on a real server, mesh pivot = bounding-box centre, the 180-degree assumption, Neon/Glass
  look, camera collision, walking through the house and tent, draw cost of the house (36 modules), player moves on a swap.

## 7. Open points before Studio

- Normal map strength is 0.35 in Blender, because at full strength the shared sheets make beams and floor boards look like bark.
  A Roblox `SurfaceAppearance` has no strength setting: Studio needs a softened normal map, or none. Not decided.
- Vertex-colour shading (`Col`) in Studio is unverified, as for the other trim-sheet models.
- No LODs. The house has 36 modules; draw cost next to other plots is unmeasured.
- Upload was approved and done (see section 6); the tent entrance walk test is still open.

## 8. Scenery on the normal maps (WorldCamps)

The same three models also stand on the realm and sandbox maps (not the hub), purely as decoration you can walk into: no loot,
no prompt, and the chest module and chest collision are left out of every placed copy. `src/server/WorldCamps.server.luau`
reads the world and places; `src/shared/Eldoria/WorldCampRules.luau` (pure, tested) chooses the sites.

- **Camps**: tent + campfire on a ring of five steps of 10 studs around enemy camps: 55-95 studs, but from max(55, guard radius + 13) for a realm camp that guards a radius (default 90: 103-143) (realm: `RealmLayout.get()`; sandbox: the authored
  `SandboxSpawns.list`, clustered), clear of spawns, patrol segments, round radius, starts, extractions, chests, markers,
  HomePlots and pickups. Cap 12.
- **Houses**: only at real `workspace.LootChests` chests with no enemy spawn within 75 studs, cap 4. The house is turned so its
  chest spot lands on the chest, the floor is the highest footprint ground + 0.2 (spread at most 4, door step at most 1.5, else
  the house is skipped), a skirt reaches down to the ground, and the chest is raised onto the floor. Without the chests signal
  (`ServerStorage.EldoriaChestsDone`, 90 s) no house is placed.
- **Grass**: decoration grass (Terrain.Decoration, `Enum.Material.Grass`) grew through house floors. After parenting, the
  server calls `Terrain:ReplaceMaterial(region, 4, Grass, LeafyGrass)` under every built house, tent and the Hub hideout
  (own pcall; `src/shared/Eldoria/HouseGrassRegion.luau` computes the region: footprint with plinth about 50 x 42, yaw, X/Z
  rounded outward to the 4-grid, Y from skirt bottom -4 to floor top +4; on the Hub origin -8 .. +8). Runtime only: nothing
  is restored when the building goes, custom terrain slots are ignored. Seen in a local Studio playtest under the four WorldCamps houses (grass-terrain test place); tents and the Hub hideout are not verified in Studio.
- `HideoutModelLibrary.instantiate` got `options.yaw` and `options.skipModules`; the hub defaults are unchanged (tests).
- One log line `[Eldoria] WorldCamps: ...` gives counts and the reasons for skipped sites.
- **Not verified**: everything in Studio (terrain probes, obstacle queries, door reach, walking in), second asset load next to
  the hub-style settlement in the sandbox, all numbers are placeholders.

## 9. Cottage (half-size variant of the house)

`hideout-cottage`: outer walls 34 x 28 studs (952 square studs, half of the 1920 of the house). Same style, door (8 x 10), floor (y 1.4),
wall top (y 15.2), window height and roof pitch; an own layout, not a scaled copy. The roof is lower because the span is shorter
(ridge at about y 27, chimney pots y 30.7). Five narrower windows instead of seven, two-board shutters, three tie beams.

1 character = 1 stud across, 1 line = 2 studs, as in section 1.

```
      x -17       -7           0       +8       +17
z -14  P======[chimney]=================WWWW=====P
       |    HHHHHHHHHHH                [CHST]    |   CHST stash (10.5, -9.5)
       |    H  fire   H                         S|   fire (-7, -8.5), S wall shelf z -7.8..-1.4
z  -6  |    hearthstone             rrrrrrrr    S|
       |       pelt                 r  rug r    S|
       |BB                          rrrrrrrr     |   BB barrel (-13.7, -1.3)
z   0  |               (chandelier)    -bench-   |
       W [bed foot]       :     :     [ TABLE ]  W   table (10.5, 4), window west z 3, east z 5
       W [  BED  ]        :free:       -bench-   W   bed (-12, 6.8), head towards the door wall
       | [       ]     D  :     :  D             |   D open door leaves
z +12  | [pillow ]     D  :     :  D             |
z +14  P===WWWW======/           \======WWWW====P   door x -4..4, windows x -12.3..-7.9 and 7.9..12.3
          [flowers]  o [ steps ] o   [flowers]       o porch posts, lantern under the porch beam (0, 16.9)
          [log bench]                [hay][barrel]
z +28                  landing
```

| | cottage |
| --- | --- |
| `footprint` half x, z | 21, 19 |
| stash chest, bottom centre, size | (10.5, 1.4, -9.5), 4 x 2.5 x 2.5 |
| light points | ember (-7, 2.45, -8.5), lantern (0, 10.8, 16.9) |
| must stay free (checked by the generator) | corridor x +-3, y 2.2..7.5, z -5..28; door gap; way to the chest; way to the hearth |

- Modules: the same 36 names and sheets as the house (section 4). The `window`, `wall`, `roof`, `porch`, `door`, `hearth`, `table`, `bed` and
  `shelf` functions of `tools/gen/hideout.py` are shared; the sizes are in the `HOUSE` and `COTTAGE` layouts. The house keeps its
  order of random numbers: a rebuild gives a byte-identical `assets/specs/hideout-house.json` and the same vertices.
- The hearth has cheek stones between piers and hood; the uploaded house has a small gap there, only visible from the side.
- `tools/hideout-models.mjs` still generates only the three runtime stages. A runtime stage or a choice between house and cottage is
  not decided and not built; `runtimeContract.stage` is `cottage`.
- `tests/hideout-collision.test.mjs` checks door, corridor, roof and gables, the heights against the house, and walks a 2 x 2 x 5
  stud body from the porch to chest, hearth, table and bed. This is geometry only: **not walk-tested in Studio**.
- Render review: front, side, rear, three-quarter, perspective and two interior views looked at by the building agent (Claude) on
  2026-12-25. The owner's review is open.
