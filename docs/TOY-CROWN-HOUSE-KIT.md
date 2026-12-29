# Toy crown house kit (`env-toycrown-house-*`)

Enterable Crownguard (human) houses in the blocky low-poly toy style of the [toy dwarf landscape kit](TOY-DWARF-LANDSCAPE-KIT.md) (its mesh helpers are reused, its generator is not changed): stone ground floor on a plinth, timber upper storey, slate roof with gold trim, royal blue banners with a gold lion, warm windows. The owner decided to reuse the houses first drawn for the dwarves (ids `env-toydwarf-house-*`, never uploaded) for the humans; geometry, floor plans and door sizes are unchanged, the dwarf runes, the dwarf frieze and the hammer banners were replaced by neutral gold studs, gold diamonds and a local lion banner. Realm: `human`. Design sheet (private, never committed): `buildings-human`; the pieces were drawn by eye, nothing traced.

**Coexistence with `env-crownhouse-*`:** the already uploaded textured Crownguard house kit `env-crownhouse-*` uses an 8 stud grid. This kit has its own 12 stud grid (bays 12, storey 14, door 9 x 12) and its own ids; the two are not mixed on one wall line, and neither replaces the other. The old `env-dwarfhouse-*` facade models stay untouched.

Status: **not uploaded, not imported, not placed, not walk-tested in Studio.** Nothing is wired into the game.

## Files

- `tools/gen/toy_crown_house_layout.py` - pure Python, the single source of sizes, colliders, leaf data and the three house plans. `--list`, `--plans`, `--check`, `--selftest`.
- `tools/gen/toy_crown_house_geo.py`, `toy_crown_house_furn.py` - structure and furniture builders (Blender).
- `tools/gen/toy_crown_house.py` - emits the 32 `.blend` sources, specs and sidecars and runs the mesh-versus-collider checks.
- `tools/gen/toy_crown_house_render.py` - previews (outside the repo, `%USERPROFILE%/Documents/EldoriaBackup/toy-crown-house-preview`).
- `tests/toycrown-house.test.mjs`.

Regenerate: `mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_crown_house.py -- --strict`, then `mise exec -- node tools/scrub-blend-paths.mjs assets/source/env-toycrown-house-*.blend` and `mise exec -- node tools/assets.mjs prepare <id>`.

## Grid and contracts

Units are studs, z up, front = -Y; Roblox frame (x, y, z) -> (x, z, -y). Bays are 12 studs between wall centre lines, storey height 14, boards 0.6 above the storey origin, walls 2 thick (partitions 1.2). Doors have a clear opening of 9 x 12 from the boards; two leaves (4.1 x 11.8, hinges at x = +-4.14) swing towards +Y of the module, the right leaf is the same asset turned by 180 degrees. Roof rise 9 over a half span of 12; the gable end sits 1 stud inside the roof end. The stair is 24 long (4 landing, 16 run, 4 landing), 6 wide, rise 14; the stairwell hole is sized for 8 studs of head clearance (tallest race) and guarded by rails.

Openable pieces follow `docs/OPENABLES.md`: meshes named `Leaf*` with the origin at the hinge and a child empty `Hinge` (chest, crate and barrel-rack: `LeafLid`; cupboard: `LeafL`, `LeafR`; drawers: `LeafA..C` sliding; door-leaf: `Leaf`). Searchable furniture has a free standing cell in front in every house; shelves and racks are search-only (no Leaf parts). Colliders are boxes and convex prisms owned by the layout (`collision.proxies` of each spec); door bodies are marked removable.

## Houses

- **lager** (storage hall, 24 x 24, one storey): porch door, chests, crates, barrel racks, a shelf and a rack.
- **wohnhaus** (dwelling, 36 x 24, two storeys): kitchen/hall with table, hearth and stair along the north wall; bedrooms upstairs.
- **schmiede** (smithy, 36 x 24, one storey): forge room with forge, anvil and workbench, storage room, back door.

```
== lager, storey 0 (# wall, + post, d door leaf hinge, . floor, S stair, | rail, letters furniture)

 ++++                    ++++
 ++++####################++++
 ++++####################++++
 +++RRRRRRRXXXXXXXXFFFFFFF+++
  ##RRRRRRRXXXXXXXXFFFFFFF##
  ##RRRRRRRXXXXXXXX.......##
  ##RRRRRRRXXXXXXXX.......##
  ##.......XXXXXXXX.......##
  ##......................##
  ##.CCCC..............UUU##
  ##.CCCC..............UUU##
  ##.CCCC..............UUU##
  ##.CCCC..............UUU##
  ##.CCCC.....RRRRRRRR.UUU##
  ##WW........RRRRRRRR.UUU##
  ##WW........RRRRRRRR.DDD##
  ##WW........RRRRRRRR.DDD##
  ##WW.................DDD##
  ##WW.................DDD##
  ##WW.................DDD##
  ##WW.............XXXXXDD##
  ##...............XXXXX..##
  ##...............XXXXX..##
  ##...............XXXXX..##
 ++++....................++++
 +++d........d###########++++
 ++++........############++++
 ++++..........          ++++
   ............
== wohnhaus, storey 0 (# wall, + post, d door leaf hinge, . floor, S stair, | rail, letters furniture)

 ++++                                ++++
 ++++#######################d........d+++
 ++++########################........++++
 ++++...SSSSSSSSSSSSSSSSSSSS.........++++
  ##....SSSSSSSSSSSSSSSSSSSS..........##
  ##....SSSSSSSSSSSSSSSSSSSS..........##
  ##....SSSSSSSSSSSSSSSSSSSS.......UUU##
  ##....SSSSSSSSSSSSSSSSSSSS.......UUU##
  ##....||||||||||||||||SSSS.......UUU##
  ##...............................UUU##
  ##...............................UUU##
  ##...............................UUU##
  ##..................................##
  ##############d........d##############
  ###KKKKKKKK####........##WWWWWWWYYYY##
  ##.KKKKKKKK..............WWWWWWWYYYY##
  ##.KKKKKKKK..............WWWWWWWYYYY##
  ##..............................YYYY##
  ##..............................YYYY##
  ##.TTTTTTTTT....................YYYY##
  ##.TTTTTTTTccc..................YYYY##
  ##.TTTTTTTTccc..................YYYY##
  ##.TTTTTTTTccc..........DDDDDD..YYYY##
  ##.TbbbbbbbT............DDDDDD......##
 ++++.bbbbbbb.............DDDDDD.....++++
 ++++###########d........d###########++++
 ++++############........############++++
 ++++          ............          ++++
               ............
== wohnhaus, storey 1 (# wall, + post, d door leaf hinge, . floor, S stair, | rail, letters furniture)

 ++++                                ++++
 ++++################################++++
 ++++################################++++
 ++++.......|           ...KKKKKKK...++++
  ##.CCCCC..|           ...KKKKKKK....##
  ##.CCCCC..|           ...........DDD##
  ##.CCCCC..|           ...........DDD##
  ##.CCCCC..|           ...........DDD##
  ##....||||||||||||||||...........DDD##
  ##........||||||||||||...........DDD##
  ##...............................DDD##
  ##..................................##
  ##..................................##
  ##d........d##############d........d##
  ###........###BBBBBBBBBBBB#........###
  ##..........##BBBBBBBBBBBB..........##
  ##..........##BBBBBBBBBBBB..........##
  ##..........##BBBBBBBBBBBB..........##
  ##..........##BBBBBBBBBBBB..........##
  ##BBBBBBBBBBB#BBBBBBBBBBBB..........##
  ##BBBBBBBBBBB#BBBBBBBBBBBB.....CCCCC##
  ##BBBBBBBBBBB#BBBBBBBBBBBB.....CCCCC##
  ##BBBBBBBBBBB#BBBBBBBBBBBUUUUUUCCCCC##
  ##BBBBBBBBBBB#BBBBBBBBBBBUUUUUUCCCCC##
 +++BBBBBBBBBBB#BBBBBBBBBBBUUUUUU....++++
 ++++################################++++
 ++++################################++++
 ++++                                ++++
== schmiede, storey 0 (# wall, + post, d door leaf hinge, . floor, S stair, | rail, letters furniture)

 ++++                                ++++
 ++++#######################d........d+++
 ++++########################........++++
 +++FFFFFFF...#d.....MMMMMMM.........++++
  ##FFFFFFF..........MMMMMMM..........##
  ##.................MMMMMMM..........##
  ##..................................##
  ##..................................##
  ##..................................##
  ##DDD...............................##
  ##DDD..........................QQQQQ##
  ##DDD..........................QQQQQ##
  ##DDD.......#d...........AAAAA.QQQQQ##
  ##DDD.......##...........AAAAA.QQQQQ##
  ##DDD..CCCC.#WWW.........AAAAA.QQQQQ##
  ##.....CCCC.#WWW.........AAAAA.QQQQQ##
  ##.....CCCC.#WWW...............QQQQQ##
  ##.....CCCC.#WWW...............QQQFF##
  ##.....CCCC.#WWW..................FF##
  ##.....CCCC.#WWW..................FF##
  ##..........#WWW..................FF##
  ##.RRRRRRR..##..........RRRRRRRR..FF##
  ##.RRRRRRR..##..........RRRRRRRR..FF##
  ##.RRRRRRR..##..........RRRRRRRR..FF##
 ++++RRRRRRR..##..........RRRRRRRR..FF+++
 ++++###########d........d###########++++
 ++++############........############++++
 ++++          ............          ++++
               ............
```

## Modules (triangles per mesh, extent in studs)

| id | kind | meshes | extent |
|---|---|---|---|
| `env-toycrown-house-anvil` | furniture | main:148 | 2.4x3.7x3.6 |
| `env-toycrown-house-barrel-rack` | furniture | main:512, LeafLid:48 | 7.248x3.62x5.6 |
| `env-toycrown-house-bed` | furniture | main:512 | 6x10x5.95 |
| `env-toycrown-house-bench` | furniture | main:128 | 6.5x1.9x2.2 |
| `env-toycrown-house-bookshelf` | furniture | main:766 | 6.8x2.24x8.4 |
| `env-toycrown-house-chair` | furniture | main:202 | 2.6x2.5x5 |
| `env-toycrown-house-chest` | furniture | main:188, LeafLid:104 | 4.8x4.6x2.8 |
| `env-toycrown-house-chimney` | structure | main:492 | 4.2x4.2x11 |
| `env-toycrown-house-corner-post` | structure | main:180 | 3.1x3.1x14 |
| `env-toycrown-house-crate` | furniture | main:170, LeafLid:56 | 3.7x5.54x3.2 |
| `env-toycrown-house-cupboard` | furniture | main:140, LeafL:122, LeafR:122 | 5.2x2.2x7 |
| `env-toycrown-house-door-leaf` | structure | Leaf:464 | 4.35x1.1x11.8 |
| `env-toycrown-house-drawers` | furniture | main:130, LeafA:68, LeafB:68, LeafC:68 | 5.4x3.22x3.8 |
| `env-toycrown-house-fireplace` | furniture | main:298, _Neon:27 | 8x3.35x9.6 |
| `env-toycrown-house-floor-stairwell` | structure | main:1244 | 24x12x5.05 |
| `env-toycrown-house-floor` | structure | main:320 | 12x12x0.63 |
| `env-toycrown-house-forge` | furniture | main:260, _Neon:32 | 7.4x5.15x12.8 |
| `env-toycrown-house-forged-shelf` | furniture | main:576 | 6.56x1.9x8 |
| `env-toycrown-house-gable-end` | structure | main:458 | 24x2.69x9 |
| `env-toycrown-house-partition-door` | structure | main:592 | 12x1.956x14 |
| `env-toycrown-house-partition` | structure | main:444 | 12x1.956x14 |
| `env-toycrown-house-porch` | structure | main:772, _Neon:24 | 13.6x6.746x14.867 |
| `env-toycrown-house-roof-slope` | structure | main:672 | 12x13.756x12.478 |
| `env-toycrown-house-stair` | structure | main:856 | 24x6.02x18.45 |
| `env-toycrown-house-table` | furniture | main:448 | 8.2x4.34x3.8 |
| `env-toycrown-house-wall-door` | structure | main:524 | 12x3.05x14 |
| `env-toycrown-house-wall-stone` | structure | main:894 | 12x2.81x14 |
| `env-toycrown-house-wall-timber-window` | structure | main:720, _Glass:10 | 12x3.25x14 |
| `env-toycrown-house-wall-timber` | structure | main:636 | 12x2.725x14 |
| `env-toycrown-house-wall-window` | structure | main:522, _Glass:10 | 12x3.25x14 |
| `env-toycrown-house-weapon-rack` | furniture | main:392 | 6.9x2x6.6 |
| `env-toycrown-house-workbench` | furniture | main:232 | 7.5x3x3.9 |

## Window glass

The window walls (`wall-window`, `wall-timber-window`) have a thin see-through pane as its own mesh `<id>_Glass` (not Neon, no glow). The wall is cut open; lattice bars, sill and surround stay. Vertex colour (`COLOR_0`) is the pale tint `#AACDE1`; documented alpha about 0.4 (Roblox Transparency 0.6). Intended Roblox material: SmoothPlastic, not Glass, so that things behind the window stay visible; CanCollide false. The pane has no light of its own: warm light inside comes from lamps or fire placed later. In the timber wall the centre post, the mid rail and the gold studs no longer cross the opening on either face. The round gable ornament is solid masonry behind, so it is a dark non-glowing ornament, not glass.
The wall collider of a window module is solid and not walkable, so it also blocks shots through the window (no arrow or spell passes a window).

Follow-up (not done here, outside this change): `tools/studio/vr_toydwarf.luau` (lines 207-211) forces Transparency 0 on every part, and `tools/studio/bundle_kit.py` (line 134) does not list `_Glass`; the Studio placement must set Transparency 0.6, SmoothPlastic and CanCollide false for `_Glass` meshes.

Limits: at most 3000 triangles per mesh, every axis below 64 studs (checked at generation and in the test).

## Checks that ran

- Layout (`--check`): closed walls, roofs, floor coverage, furniture overlaps, door clearance, leaf sweeps (0 to 90 degrees), reachability on a 0.25 stud grid with an avatar of radius 1.25 (orc width scale) for every house, headroom (8 studs), container fronts, stair headroom, hole guard rails, upstairs reachability. Every ground-floor door except the entrance is also plugged for one flood (the rooms and container fronts must be reachable through the front door alone), and every such back door is flooded from outside. Doorways are kept free 3 studs to both sides of the wall (the leaf sweep included). `--selftest` proves 26 broken variants are reported (the last five must name their cause: radius 1.25 passage, sealed kitchen, drawers over a door, crate inside the doorway depth, back door blocked from outside).
- Mesh versus collider (`toy_crown_house.py`, `--strict`): sampled at 1.2 stud spacing over the full height of both storeys (z 0.7 to 14 and 14.7 to 28; roof slopes and chimneys excluded; the porch banners and lanterns above z 9 are exempt, they hang above the tallest avatar and have no collider by design), prisms included; every collider needs visible mesh; every doorway free of mesh 3 studs to both sides (the upper 0.4 studs under the lintel are excluded because the lintel stones are jittered); every door leaf swept against the assembled mesh.
- Leaf sweep (every `Leaf*`: lids, cupboard doors, drawers): opening must move the leaf centroid up or to the front (-Y), and the whole opening (20 steps; the swept copy is 0.05 stud smaller per side so hinge edges and coplanar contact are not collisions) must not cut any house mesh, except the faces of its own body that it already cuts when closed (cupboard leaves and the chest lock sit inside their body). Hinge signs: lids -1 about x, cupboard `LeafL` -1 and `LeafR` +1 about z, drawers slide -1 along y (towards the front); the barrel lid is hinged at its back rim. Opened lids and doors therefore do not enter walls, partitions or other furniture; lid pieces stand 0.5 to 1.0 stud off the wall for that reason.
- `assets prepare` ran for all 32 modules (GLB export, validation, previews).

## Not verified

- Window glass in Studio: not checked, and not wired yet (see "Window glass").
- Nothing in Roblox Studio: scale (1 stud = 1 file unit assumed), vertex colours, Neon material, collision proxies, hinge behaviour, walking through the houses.
- Renders were reviewed by the implementing agent only (front, side, rear, three-quarter, cutaway of each house and contact sheets); owner review pending. Several fine details (banners on side walls, roof edges) are plain; wall-top corner caps show dark squares in the cutaway.
- Design crops in `catalog-pictures.json` use the whole sheet, not a per-piece crop.
- Colliders for roofs, chimneys and the porch roof are coarse.
