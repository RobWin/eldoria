# Toy dwarf home kit (layout)

**Status: layout only: no meshes, specs, uploads or Studio test yet.** This page and `tools/gen/toy_dwarf_home_layout.py` fix the grid, the module list, the colliders, the furniture
placements and a two-level sample quarter of dwarf homes inside a mountain. Nothing here is built, catalogued, uploaded or walk-tested. Design targets (not committed):
`ironpeak-designs-2026-12-29/1.webp`, `2.webp`, `3.webp`.

Style: blocky low-poly toy style like the toy dwarf landscape kit. Owner rules: floor plans first, every home has a door, furniture in dwarf style and searchable only from in front,
navy banners (never red), windows are see-through glass (not glowing).

## Contract

- Stud units, z up. Grid 8, level height 16 (same as `tools/gen/toy_dwarf_landscape.py`: `LEVEL = 16.0`, floor tile 8 x 8, stairs rise 16 / run 32 / width 16, landing 16 x 16).
- Walkable surface of level n at z = 16 n. Floor slabs are sunk 0.5 (15.5..16 under the next level; that slab is also the ceiling of the level below). Walls and the ceiling underside end at 16 n + 15.5.
- Walls are 2 thick and stay inside one 8 cell (the thin axis never crosses a grid line); wall and rail long edges start on the 8 grid. Corridors are 16 wide (clear 12 between inherent walls).
- Doorways are 9 wide x 12 high clear (doors and the small arch), the large arch is 12 x 14. Door leaves are two per front, 4.1 wide, hinged on the jambs, opening into the room.
- A dwelling front stands in the corridor strip (inside the corridor cell), the room shell behind it is open on its front side. Corridors keep their rock flank unless a front, wall, window or niche module takes the flank.
- The stair hall derives its own numbers: flight rise 16 over run 32 (slope 1:2), the level 1 slab ends where the flight is low enough for the tallest race (head 8 plus margin 0.6 under the 15.5 slab), rounded down to the grid (local y -8, 24 studs of open shaft remain). The crown stair (rise 14, run 16) was not copied.
- Furniture: pivot on the floor under the middle, front = -Y, back at +y; searchable pieces carry `front_only`, a free standing cell of orc radius 1.25 is required in front.

## Modules (36 ids, 26 structure and 10 furniture)

| id | title | size (studs) | colliders | summary |
|---|---|---|---|---|
| `env-toydwarf-home-corridor-straight-short` | short corridor | 16x16x16 | 4 | Corridor cell 16 x 16, run along x, rock walls on both flanks (a flank can be left to a wall-line module) |
| `env-toydwarf-home-corridor-straight-long` | long corridor | 32x16x16 | 4 | Corridor cell 32 x 16, run along x, rock walls on both flanks |
| `env-toydwarf-home-corridor-corner` | corridor corner | 16x16x16 | 4 | Corridor corner 16 x 16: open to west and south, walls north and east at yaw 0 |
| `env-toydwarf-home-corridor-t` | corridor T | 16x16x16 | 3 | Corridor T 16 x 16: open to west, east and south, wall north at yaw 0 |
| `env-toydwarf-home-corridor-cross` | corridor cross | 16x16x16 | 6 | Corridor cross 16 x 16: open to all four sides, rock pier in each corner |
| `env-toydwarf-home-passage-wide` | wide passage | 16x32x16 | 4 | Market passage 16 long x 32 wide, run along x, walls on both long flanks, both ends open |
| `env-toydwarf-home-arch-small` | small arch | 16x2x16 | 4 | Wall strip 16 x 2 with a 9 x 12 stone arch opening, no door |
| `env-toydwarf-home-arch-large` | large arch | 16x2x16 | 4 | Wall strip 16 x 2 with a 12 x 14 stone arch opening, no door |
| `env-toydwarf-home-front-simple` | simple dwelling front | 16x2x16 | 5 | Dwelling front wall strip 16 x 2 with a 9 x 12 doorway: bare stone with a plain door; the door leaves are a separate module |
| `env-toydwarf-home-front-standard` | standard dwelling front | 16x2x16 | 5 | Dwelling front wall strip 16 x 2 with a 9 x 12 doorway: carved door frame, two wall lanterns and see-through window slits; the door leaves are a separate module |
| `env-toydwarf-home-front-comfort` | comfort dwelling front | 16x2x16 | 5 | Dwelling front wall strip 16 x 2 with a 9 x 12 doorway: carved frame, lanterns, window slits and a navy banner; the door leaves are a separate module |
| `env-toydwarf-home-room-16x16` | room shell 16 x 16 | 16x16x16 | 5 | Dwelling room 16 x 16: floor, ceiling and rock walls west, east and north; the front side is closed by a dwelling front |
| `env-toydwarf-home-room-24x16` | room shell 24 x 16 | 24x16x16 | 5 | Dwelling room 24 x 16: floor, ceiling and rock walls west, east and north; the front side is closed by a front and a plain wall |
| `env-toydwarf-home-wall-plain` | plain wall | 8x2x16 | 1 | Plain rock wall strip 8 x 2 |
| `env-toydwarf-home-door-leaf` | door leaf | 4.1x0.5x11.8 | 0 | Door leaf 4.1 x 11.8: use two per front, the right one turned by 180 degrees; hinge on the jamb, opens into the room |
| `env-toydwarf-home-wall-window` | window wall | 16x2x16 | 1 | Wall strip 16 x 2 with see-through glass windows (clear pane, not glowing); the collider is solid |
| `env-toydwarf-home-wall-niche` | niche wall | 16x2x16 | 1 | Wall strip 16 x 2 with a carved niche for a lantern or banner |
| `env-toydwarf-home-floor-rune` | rune floor tile | 8x8x0.5 | 1 | Floor tile 8 x 8 with an inlaid rune (flat, no glow plate) |
| `env-toydwarf-home-floor-grate` | grate floor tile | 8x8x0.5 | 1 | Floor tile 8 x 8 with an iron drain grate (flat, walkable) |
| `env-toydwarf-home-gallery-railing` | gallery railing | 8x0.5x4.2 | 1 | Railing section 8 long, 4.2 high, stone posts and iron bars; guards an open edge |
| `env-toydwarf-home-stairs-flight` | stairs flight | 16x32x20.2 | 3 | Stairs without snow: flight rising 16 over 32 along +y, 16 wide, stone rail on both sides |
| `env-toydwarf-home-stairs-landing` | stairs landing | 16x16x16 | 4 | Landing 16 x 16 with floor, ceiling and stone rails west and east |
| `env-toydwarf-home-stairs-landing-corner` | stairs landing corner | 16x16x16 | 5 | Landing 16 x 16 with rails west and east and a wall north (turning landing) |
| `env-toydwarf-home-stair-hall` | open stair hall | 16x64x32 | 10 | Open two-level hall 16 x 64: foot landing, flight rising 16 over 32 under a slab and then an open shaft, top landing on level 1; wall or railing on the shaft sides |
| `env-toydwarf-home-wall-lantern` | wall lantern | 1.2x0.7x2 | 1 | Iron wall lantern with a warm glass, mounted high on a wall face |
| `env-toydwarf-home-banner-navy` | navy banner | 3x0.3x8 | 1 | Navy cloth banner 3 x 8 with a gold hammer, hung on a wall face |
| `env-toydwarf-home-bed` | bed | 5.6x9.6x5.6 | 2 | Dwarf bed with carved posts, navy blanket and a rune headboard |
| `env-toydwarf-home-bunk-bed` | bunk bed | 5.6x9.6x11 | 3 | Dwarf bunk bed: two sleeping places over each other with a ladder at the foot |
| `env-toydwarf-home-table` | table | 8x4x3.8 | 1 | Dwarf table with a thick plank top and an iron rim |
| `env-toydwarf-home-chair` | chair | 2.4x2.4x5 | 1 | Dwarf chair with a tall carved back |
| `env-toydwarf-home-cupboard` | cupboard | 4.8x2.2x7 | 1 | Dwarf cupboard to search: two doors with iron hinges |
| `env-toydwarf-home-shelf` | shelf | 6.4x1.8x8.4 | 1 | Dwarf shelf to search: carved oak frame with books, jars and tools |
| `env-toydwarf-home-chest` | chest | 4.6x2.8x3.4 | 1 | Dwarf chest to search: iron bands and a rounded lid |
| `env-toydwarf-home-storage-rack` | storage rack | 7x3.4x5.6 | 1 | Dwarf storage rack to search: timber frame with barrels and sacks |
| `env-toydwarf-home-oven` | oven | 6x3.6x8 | 1 | Dwarf stone oven with an iron door and a short flue |
| `env-toydwarf-home-rug` | rug | 8x5.6x0.2 | 1 | Woven rug, flat and walkable |

Sizes are x by y by z in the module frame (hall: 16 x 64 over two levels). Colliders are boxes, the flight is a convex prism. The window wall has a solid collider.

## Sample quarter

146 placements, 8 dwellings on level 0 and 2 on level 1, 20 door leaves, one open stair hall, one gallery. Level 0: entry stub with small arch, main street (two straight corridors, T junction with the large arch
to the stair hall, short corridor, corner), six dwellings along the street (N1, N2, N3 north; S1, S2, S3 south, simple/standard/comfort fronts, 16 and 24 wide shells), north branch with dwellings E1 (24 wide) and N4,
and a wide plaza with a storage rack, chest, table and chairs, niche, window, banner and lanterns. Level 1: top landing of the hall, west wing with dwelling W1 and a window at the end, corner, and a gallery over the stair shaft
(gallery railing instead of the east shaft wall) leading to dwelling D2. Start: entry stub at (-52, 0).

Plans below are the output of `py -I tools/gen/toy_dwarf_home_layout.py --plans` (a test compares them with this page).

```text
== level 0 (walkable surface z 0; # wall, + pier, | rail, . floor, S flight, d door leaf hinge, N banner, L lantern, letters furniture)
x -65..64 (column 0 is x -65), y 55..-24 (first row is y 55)
                                                                 ##SSSSSSSSSSSS##        ################################
                                                                 ##SSSSSSSSSSSS##        ################################
                                                                 ##SSSSSSSSSSSS##        ##....NNNN.........LL.........##
                                                                 ##SSSSSSSSSSSS##        ##............................##
                                                                 ##SSSSSSSSSSSS##        ##RRR.......TTTTTTTT..........##
                                                                 ##SSSSSSSSSSSS##        ##RRR.......TTTTTTTT..........##
                                                                 ##SSSSSSSSSSSS##        ##RRR.......TTTTTTTT.......CCC##
                                                                 ##SSSSSSSSSSSS##        ##RRR.......TTTTTTTT.......CCC##
                                                                 ##SSSSSSSSSSSS##        ##RRR..........cc..........CCC##
                                                                 ##SSSSSSSSSSSS##        ##RRR..........cc..........CCC##
                                                                 ##SSSSSSSSSSSS##        ##RRR.........................##
                                                                 ##SSSSSSSSSSSS##        ##RRR.........................##
                                                                 ##SSSSSSSSSSSS##        ##............................##
                                                                 ##SSSSSSSSSSSS##        ##............................##
                                                                 ##SSSSSSSSSSSS##        ########................########
                                                                 ##SSSSSSSSSSSS##        ########................########
                                                                 ##SSSSSSSSSSSS####################............##
                                                                 ##SSSSSSSSSSSS####################............##
                                                                 ##SSSSSSSSSSSS####UU...CCCCC....##............##
                                                                 ##SSSSSSSSSSSS####UU...CCCCC....#d............##
                                                                 ##SSSSSSSSSSSS####UU...CCCCC..................##
                                                                 ##SSSSSSSSSSSS####UU...,,,,,..................##
                                                                 ##SSSSSSSSSSSS####UU...,,,,,..................##
                                                                 ##SSSSSSSSSSSS####.....,,,,,..................##
                                                                 ##SSSSSSSSSSSS####BBBBBBBBBB..................##################
                                                                 ##SSSSSSSSSSSS####BBBBBBBBBB..................##################
                                                                 ##SSSSSSSSSSSS####BBBBBBBBBB..................##CCCCCOOOOOO...##
                                                                 ##SSSSSSSSSSSS####BBBBBBBBBB..................##CCCCCOOOOOO...##
                                                                 ##SSSSSSSSSSSS####BBBBBBBBBB....#d............##CCCCCOOOOOO.FF##
                                                                 ##SSSSSSSSSSSS####BBBBBBBBBB....##............##.....OOOOOO.FF##
                                                                 ##SSSSSSSSSSSS####################............##....TTTT....FF##
                                                                 ##SSSSSSSSSSSS####################............##....TTTT....FF##
                 ########################################        ##............####################...........N##....TTTT....FF##
                 ########################################        ##............####################...........N##....TTTT....FF##
                 ##BBBBBB.UUUUU####BBBBBBUUUUU.FFFFFF..##        ##............####KKKKKKFFFFFF####...........N##....TTTT......##
                 ##BBBBBB.UUUUU####BBBBBBUUUUU.FFFFFF..##        ##............####KKKKKKFFFFFF####...........N#d....TTTT....UU##
                 ##BBBBBB......####BBBBBB..............##        ##............####KKKKKK......####...............,,,TTTT....UU##
                 ##BBBBBB......####BBBBBB..........OOOO##        ##............####KKKKKK......####...............,,,TTTT....UU##
                 ##BBBBBB......####BBBBBB..........OOOO##        ##............####KKKKKK......####...............,,,,,,.....UU##
                 ##BBBBBB,,,CCC####BBBBBB..........OOOO##        ##............####KKKKKK,,,CCC####...............,,,,,,.....UU##
                 ##BBBBBB,,,CCC####BBBBBB..TTTTTTTTOOOO##        ##............####KKKKKK,,,CCC####...............,,,KKKKKKKKKK##
                 ##BBBBBB,,,CCC####BBBBBB,,TTTTTTTTOOOO##        ##............####KKKKKK,,,CCC####...............,,,KKKKKKKKKK##
                 ##BBBBBB,,,CCC####BBBBBB,,TTTTTTTTOOOO##        ##............####KKKKKK,,,CCC####...............,,,KKKKKKKKKK##
                 ##BBBBBB,,,CCC####BBBBBB,,TTTTTTTT.CCC##        ##............####KKKKKK,,,CCC####...............,,,KKKKKKKKKK##
                 ##............####..,,,,,,,,.......CCC##        ##............####............####............#d....KKKKKKKKKK##
                 ##............####..,,,,,,,,.......CCC##        ##............####............####...........L##....KKKKKKKKKK##
                 ##............####..,,,,,,,,.......CCC##        ##............####............####...........L##################
                 ##............####.................CCC##        ##............####............####............##################
 ###################d........d######d........d#####################............#####d........d###..............##
 ####################........########........######################............######........####..............##
 ##..............##...........................LL.................................NNNN.........LL...............##
 ##..............##............................................................................................##
 ##............................................................................................................##
 ##............................................................................................................##
 ##............................................................................................................##
 ##............................................................................................................##
 ##............................................................................................................##
 ##............................................................................................................##
 ##............................................................................................................##
 ##............................................................................................................##
 ##..............##............................................................................................##
 ##..............##...............LL..............................................LL.........NNNN..............##
 ###################d........d######d........d######################################d........d###################
 ####################........########........########################################........####################
                 ##............####.................CCC##                        ##............##
                 ##............####..,,,,,,,,.......CCC##                        ##............##
                 ##............####..,,,,,,,,.......CCC##                        ##............##
                 ##............####..,,,,,,,,.......CCC##                        ##............##
                 ##CCC,,,KKKKKK####BBBBBB,,TTTTTTTT.CCC##                        ##CCC,,,BBBBBB##
                 ##CCC,,,KKKKKK####BBBBBB,,TTTTTTTTOOOO##                        ##CCC,,,BBBBBB##
                 ##CCC,,,KKKKKK####BBBBBB,,TTTTTTTTOOOO##                        ##CCC,,,BBBBBB##
                 ##CCC,,,KKKKKK####BBBBBB..TTTTTTTTOOOO##                        ##CCC,,,BBBBBB##
                 ##CCC,,,KKKKKK####BBBBBB..........OOOO##                        ##CCC,,,BBBBBB##
                 ##......KKKKKK####BBBBBB..........OOOO##                        ##......BBBBBB##
                 ##......KKKKKK####BBBBBB..........OOOO##                        ##......BBBBBB##
                 ##......KKKKKK####BBBBBB..............##                        ##......BBBBBB##
                 ##FFFFFFKKKKKK####BBBBBBUUUUU.FFFFFF..##                        ##UUUUU.BBBBBB##
                 ##FFFFFFKKKKKK####BBBBBBUUUUU.FFFFFF..##                        ##UUUUU.BBBBBB##
                 ########################################                        ################
                 ########################################                        ################
== level 1 (walkable surface z 16; # wall, + pier, | rail, . floor, S flight, d door leaf hinge, N banner, L lantern, letters furniture)
x -65..64 (column 0 is x -65), y 87..8 (first row is y 87)
                                                 ################
                                                 ################
                                                 ##KKKKKKFFFFFF##
                                                 ##KKKKKKFFFFFF##
                                                 ##KKKKKK......##
                                                 ##KKKKKK......##
                                                 ##KKKKKK......##
                                                 ##KKKKKK,,,CCC##
                                                 ##KKKKKK,,,CCC##
                                                 ##KKKKKK,,,CCC##
                                                 ##KKKKKK,,,CCC##
                                                 ##KKKKKK,,,CCC##
                                                 ##............##
                                                 ##............##
                                                 ##............##
                                                 ##............##
                                                 ###d........d###################################
                                                 ####........####################################
                                                 ##...........LL...............................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##............................................##
                                                 ##....NNNN....................................##
                                                 ################..............................##
                                                 ################..............................##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||...........L##
                                                                 ##              ||...........L##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                 ##              ||............##
                                                                                 ##............##
                                                                                 ##............##
                                                                                 ##............##
                                                                                 ##............##
                                                                                 ##............##
                                                                                 #LL...........##
                                                                                 ###d........d###
                                                                                 ####........####
                                                                                 ##............##
                                                                                 ##............##
                                                                                 ##............##
                                                                                 ##............##
                                                                                 ##CCC,,,BBBBBB##
                                                                                 ##CCC,,,BBBBBB##
                                                                                 ##CCC,,,BBBBBB##
                                                                                 ##CCC,,,BBBBBB##
                                                                                 ##CCC,,,BBBBBB##
                                                                                 ##......BBBBBB##
                                                                                 ##......BBBBBB##
                                                                                 ##......BBBBBB##
                                                                                 ##UUUUU.BBBBBB##
                                                                                 ##UUUUU.BBBBBB##
                                                                                 ################
                                                                                 ################
```

## Checks

`py -I tools/gen/toy_dwarf_home_layout.py --check` and `--selftest`; `node --test tests/toydwarf-home-layout.test.mjs`.

- Module contracts: 36 distinct ids, doorway sizes, stairs rise/run/width, hole start for the tallest race, grid and z span of every wall, floor and ceiling.
- Flood fill at player radius 1.25 (orc) on a 0.5 stud grid over both levels, joined by the stair link; every room anchor and every searchable furniture front must be reached.
- Fall edges: a reachable cell next to a cell without floor (except the stair mouths) is an error; the same at the open stair shaft is reported as a missing hole guard.
- Doorway volume (3 studs both sides), door leaf sweeps every 5 degrees, furniture overlaps, hanging solids below 8 over walkable cells, ceiling over every walkable sample, head room along the flight.
- 24 negative variants each assert their own error text.

## Not done

No Blender meshes, no specs or catalog sidecars, no renders, no upload, no Roblox Studio test, no walk-through with a real avatar; the furniture sizes follow the earlier dwarf house kit and are not yet judged
against the design images. Colliders of the three fronts are identical (they differ only visually later). Fronts, banner and lantern placement is a first guess.
