# Toy dwarf home kit (layout)

**Status: layout only: no meshes, specs, uploads or Studio test yet.** This page and `tools/gen/toy_dwarf_home_layout.py` fix the grid, the module list, the colliders, the furniture
placements and a two-level sample quarter of dwarf homes around an open cavern. Nothing here is built, catalogued, uploaded or walk-tested. The kill zone below is recorded data only and
is **not active in the game**. Design targets (not committed): `ironpeak-designs-2026-12-29/1.webp`, `2.webp` (open cavern with terraces, balconies, bridges, pillars, vaults), `3.webp`.

Style: blocky low-poly toy style like the toy dwarf landscape kit. Owner rules: floor plans first, every home has a door, furniture in dwarf style and searchable only from in front,
navy banners (never red), windows are see-through glass (not glowing), a jumpable edge means death.

## Contract

- Stud units, z up. Grid 8, level height 16 (same as `tools/gen/toy_dwarf_landscape.py`: `LEVEL = 16.0`, floor tile 8 x 8, stairs rise 16 / run 32 / width 16).
- Walkable surface of level n at z = 16 n. Floor slabs are sunk 0.5 (15.5..16 under the next level; that slab is also the ceiling of the level below). Walls and the ceiling underside end at 16 n + 15.5.
- Walls are 2 thick and stay inside one 8 cell (the thin axis never crosses a grid line); wall long edges start on the 8 grid.
- Ceilings are separate tiles (`ceiling-tile-16`, `ceiling-tile-8x16`, `vault-tile-16`), placed only where no upper floor exists: a ceiling over an upper floor would be a coplanar slab and is an error.
  There are no thresholds and no `drop=`: a wall is present or absent by placing or not placing its module. `floor-rune` and `floor-grate` are thin inlays (0.1 high, no collider) on a floor.
- Doorways are 9 wide x 12 high clear. The head is a stepped corbel (12..13.5) plus a flat lintel (13.5..15.5), all within 15.5. Door leaves are 4.6 wide, the hinge is sunk 0.25 into the jamb (x 4.75),
  and an opened leaf rests in a recess pocket (4.5..5.1) so the opening stays 9 clear (checked by sweeping every leaf to 90 degrees).
- Dwelling fronts: `front-wide` is 24 wide (jambs 7.5) for 24 wide shells and carries the window slit (plus lantern and navy banner modules); `front-simple` is 16 wide for 16 wide shells, no window.
  Windows (`front-wide`, `wall-window`) must face a corridor or the cavern, never a void.
- Furniture: pivot on the floor under the middle, front = -Y, back at +y; searchable pieces need a reachable standing cell of orc radius 1.25 IN FRONT of them (front half plane, 1.25..3 from the face,
  within the width plus 0.5, clear line to the face).

## Cavern, kill zone and rails

The sample quarter is a ring of terraces around a central open two-level cavern (the abyss): plan x -16..16, y -24..40, cavern floor at z = -96. Level 0 (z 0) and level 1 (z 16) are flush at the abyss
edge; balconies at level 1 stand in front of the east rim over the cavern. The north side lies at y 40 (it was y 24): the north strip and gallery moved 16 studs north, so the bridge (y 8..24) stands
free over the chasm with a gap of 16 to the north gallery; the west and east galleries and strips were extended to y 40 to keep the ring closed.

- Kill zone (recorded data, **not active in the game**, no script reads it): box x -16..16, y -24..40, z -96..12 (up to just under the bridge deck at 12.7), damage from 10 studs, death at 64.
  Elves (FallMult 0.75) die only at 64 studs, so the cavern floor lies at -96: 96 below level 0 and 112 below level 1. The check demands: a recorded zone, plan covering the whole cavern plan,
  depth beyond 64 under the lowest walkable surface, no walkable floor inside it.
- Rails are at least 3 high (the bridge parapets are exactly 3). Low rail: 4.2. High rail: 11. The measured elf jump is 9.59 (`docs/RACE-MOTION.md`), so a 9 high rail can be jumped and an 11 high rail cannot.
- Jump rule (owner rule: a jumpable edge means death). Reach comes from the drop: a sprinting elf (30 studs/s, JumpPower 57.5) lands about 18 studs away on the same level and about 24 studs away 16 lower
  (capped at 30). The check models the arc as a parabola of height 9.59 (take-off 3 studs before the rail), starts at the far face of every low rail next to a reachable cell and jumps in 16 directions
  (22.5 degree steps, diagonals included) that lead away from the rail. The arc stops at the side of any solid that rises above it (walls, rails of 11 or more, bridge feet, the flight, rock, slabs) and then
  falls straight down. It lands on the highest surface at or under it; every landing height is judged on its own: floors, the bridge deck, ceiling tops (for example the roof of the south passage at z 16),
  rock and floors hidden under the same x/y. Allowed: a reachable walkable surface at the take-off height or higher, a flight, the cavern floor of the kill zone. Everything else is an error
  (lower terrace, roof, unreachable surface, nothing below).
- What closes the survivable landings: a closure wall along the south rim of level 1 (the diagonal from the balconies onto the south passage roof) and arcades with see-through grilles (`arcade`) along
  the whole level 0 rim under the galleries (south, north, east, west). A rail cannot stop an arc that passes under the gallery edge above the rail; the wall reaches up to the slab. The balcony south rail
  stays an 11 high rail.
- Bridge: the existing `env-toydwarf-viaduct-span` colliders are read from `assets/specs/env-toydwarf-viaduct-span.json` (deck 12.7..16 and 15.4 wide, parapets 3 high, 13.5 clear between them, feet 3 x 15 x 12.7 at x +-13..16,
  six arch wedges). It spans the cavern at y 16 from the west to the east level 1 gallery and touches nothing else: the check demands a gap of at least 8 to the north gallery and a walkable cell on both sides of both ends.
  The feet stand on layout-only rock buttresses from the cavern floor and are checked not to stand on any terrace.
- Cavern shell: the floor (rock), side walls below z 0 on all four sides (rock, 2 thick, under the floor slabs of the rim), the south closure wall of level 1 (`wall-plain` x 6, reused id), the level 0 rim walls
  and a cavern roof of eight `ceiling-tile-16` (reused id) at level 1 (underside 31.5). `--check` floods the air of the model (2 stud voxels) from every reachable cell; a hole to the outside is an error
  (negative cases: cavern roof missing, south closure wall missing).

## Stairs

One flight (rise 16 over run 32, 16 wide, stone rails both sides) in the west strip from the south-west corner (level 0) up to the west gallery (level 1), in an open shaft closed by an outer wall and a roof tile.
The check walks the real flight step by step (0.5 studs, three lanes): the collider must exist, the surface must be continuous (no step above 1), nothing may block the lanes up to the orc height plus margin,
both sides must be guarded by a wall or rail of at least 3 over the whole run, and foot and top need a floor. Only a flight that passes links the two levels for the reachability search.

## Modules (32 ids, 22 structure and 10 furniture; the existing viaduct span is reused, not counted)

| id | title | size (studs) | colliders | summary |
|---|---|---|---|---|
| `env-toydwarf-home-walkway-16` | walkway tile 16 x 16 | 16x16x0.5 | 1 | Floor slab 16 x 16 (terrace, street, landing); walls, rails and ceiling are separate modules |
| `env-toydwarf-home-ceiling-tile-16` | ceiling tile 16 x 16 | 16x16x0.5 | 1 | Flat rock ceiling tile 16 x 16, underside 15.5; placed only where no upper floor exists |
| `env-toydwarf-home-ceiling-tile-8x16` | ceiling tile 8 x 16 | 8x16x0.5 | 1 | Flat rock ceiling tile 8 x 16 (completes a 24 wide room); placed only where no upper floor exists |
| `env-toydwarf-home-vault-tile-16` | vaulted ceiling tile 16 x 16 | 16x16x4 | 3 | Vaulted ceiling tile 16 x 16 with stone haunches along both long sides; the collider is a flat slab under 15.5 plus the haunches above 12 |
| `env-toydwarf-home-wall-plain` | plain wall | 8x2x16 | 1 | Plain rock wall strip 8 x 2 |
| `env-toydwarf-home-wall-window` | window wall | 16x2x16 | 1 | Wall strip 16 x 2 with see-through glass windows (clear pane, not glowing) facing a corridor or the cavern; the collider is solid |
| `env-toydwarf-home-arcade` | open arcade | 16x2x16 | 1 | Open arcade strip 16 x 2 on the level 0 rim facing the cavern: stone pillars, a low rail look and a see-through iron grille up to the slab above; the collider is solid and identical to the window wall |
| `env-toydwarf-home-wall-niche` | niche wall | 16x2x16 | 1 | Wall strip 16 x 2 with a carved niche for a lantern or banner |
| `env-toydwarf-home-pillar` | stone pillar | 2x2x16 | 1 | Stone pillar 2 x 2 carrying the upper terrace at the cavern edge |
| `env-toydwarf-home-gallery-railing` | gallery railing | 8x0.5x4.2 | 1 | Low railing section 8 long, 4.2 high (can be jumped: only where the fall lands in the abyss); stone posts and iron bars |
| `env-toydwarf-home-gallery-railing-high` | high railing | 8x0.5x11 | 1 | High railing section 8 long, 11.0 high, cannot be jumped (the elf jump is 9.59): used where the fall would land on a lower terrace |
| `env-toydwarf-home-balcony` | balcony 8 x 8 | 8x8x4.2 | 2 | Balcony slab 8 x 8 over the cavern with a low rail on its far (+y) side; side rails are separate modules |
| `env-toydwarf-home-stairs-flight` | stairs flight | 16x32x20.2 | 3 | Stairs: flight rising 16 over 32 along +y, 16 wide, stone rail on both sides; foot and top are floor tiles of the levels |
| `env-toydwarf-home-front-simple` | simple dwelling front | 16x2x16 | 8 | Dwelling front 16 x 2 for a 16 wide room: bare stone, plain door, no window; 9 x 12 doorway, stepped corbel head, recess pockets for opened leaves; leaves are a separate module |
| `env-toydwarf-home-front-wide` | wide dwelling front | 24x2x16 | 8 | Dwelling front 24 x 2 for a 24 wide room (jambs 7.5): see-through window slit, carved frame, 9 x 12 doorway, stepped corbel head, recess pockets; lantern and navy banner are separate modules |
| `env-toydwarf-home-room-16x16` | room shell 16 x 16 | 16x16x16 | 4 | Dwelling room 16 x 16: floor and rock walls west, east and north; the front closes it, a ceiling tile covers it where no room lies above |
| `env-toydwarf-home-room-24x16` | room shell 24 x 16 | 24x16x16 | 4 | Dwelling room 24 x 16: floor and rock walls west, east and north; the 24 wide front closes it, ceiling tiles cover it where no room lies above |
| `env-toydwarf-home-door-leaf` | door leaf | 4.6x0.5x11.8 | 0 | Door leaf 4.6 x 11.8: use two per front, the right one turned by 180 degrees; hinge sunk into the jamb pocket, opens into the room and rests in the pocket (opening stays 9 clear) |
| `env-toydwarf-home-wall-lantern` | wall lantern | 1.2x0.7x2 | 1 | Iron wall lantern with a warm glass, mounted high on a wall face |
| `env-toydwarf-home-banner-navy` | navy banner | 3x0.3x8 | 1 | Navy cloth banner 3 x 8 with a gold hammer, hung on a wall face |
| `env-toydwarf-home-floor-rune` | rune floor inlay | 8x8x0.1 | 1 | Thin inlay 8 x 8 with a rune (0.1 high on a floor slab, no collider, no glow plate) |
| `env-toydwarf-home-floor-grate` | grate floor inlay | 8x8x0.1 | 1 | Thin inlay 8 x 8 with an iron drain grate (0.1 high on a floor slab, no collider) |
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

Sizes are x by y by z in the module frame. Colliders are boxes, the flight is a convex prism, door leaves and inlays have none. The window wall has a solid collider.

## Sample quarter

288 placements, 15 dwellings (15 rooms: north 3 + 3 on two levels, east 2 + 2, west 1 + 1, south 3), 30 door leaves, one flight, one bridge, two balconies, a vaulted south passage. Level 0:
a ring walkway around the cavern (south strip with vaulted ceiling, east and north strips under the level 1 gallery, west strip with the flight), dwellings on the outer flank, walls with windows and corner
pillars at the rim. Level 1: north gallery (y 40..56, free of the bridge), east gallery, west gallery, the bridge, two balconies over the cavern, the cavern roof and the dwellings above the level 0 ones.
Start: south strip at (0, -30). Three furniture pieces were added to the dwellings: oven (variant C, a hearth), chair (C and D), storage rack (D, searchable from the front).

Plans below are the output of `py -I tools/gen/toy_dwarf_home_layout.py --plans` (a test compares them with this page).

```text
== level 0 (walkable surface z 0; ~ cavern abyss, # wall, + pillar, | rail, . floor, = bridge deck, S flight, d door leaf hinge, N banner, L lantern, letters furniture)
x -49..48 (column 0 is x -49), y 71..-56 (first row is y 71)
                 ################################################################
                 ################################################################
                 ##BBBBBB.UUUU..OOOOOOO####BBBBBB.UUUUU####KKKKKK.UUUU.RRRRRRR.##
                 ##BBBBBB.UUUU..OOOOOOO####BBBBBB.UUUUU####KKKKKK.UUUU.RRRRRRR.##
                 ##BBBBBB.......OOOOOOO####BBBBBB......####KKKKKK......RRRRRRR.##
                 ##BBBBBB.......OOOOOOO####BBBBBB......####KKKKKK..............##
                 ##BBBBBB..............####BBBBBB......####KKKKKK..............##
                 ##BBBBBB..............####BBBBBB,,,CCC####KKKKKK.ccc..........##
                 ##BBBBBB...TTTTTTTTccc####BBBBBB,,,CCC####KKKKKK.ccc..........##
                 ##BBBBBB,,,TTTTTTTTccc####BBBBBB,,,CCC####KKKKKK,ccc..........##
                 ##BBBBBB,,,TTTTTTTT...####BBBBBB,,,CCC####KKKKKK,,,,..........##
                 ##BBBBBB,,,TTTTTTTTCCC####BBBBBB,,,CCC####KKKKKK,,,,.......CCC##
                 ##..,,,,,,,,.......CCC####............####..,,,,,,,,.......CCC##
                 ##..,,,,,,,,.......CCC####............####..,,,,,,,,.......CCC##
                 ##..,,,,,,,,.......CCC####............####..,,,,,,,,.......CCC##
                 ##.................CCC####............####.................CCC##
                 #######d........d##########d........d##########d........d#######
                 ########........############........############........########
                 ##NNN...............L.....................NNN...............L.##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............++################################++............##
                 ##............++################################++............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
                 ##............##~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##
 ##################............##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##............##################
 ##################............##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##............##################
 ##UU...CCCCC....##............##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##...........N##....KKKKKKKKKK##
 ##UU...CCCCC.....d............##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##...........N##....KKKKKKKKKK##
 ##UU...CCCCC..................##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##...........N##.,,,KKKKKKKKKK##
 ##UU...,,,,,..................##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##............##.,,,KKKKKKKKKK##
 ##UU...,,,,,..................##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##............##.,,,KKKKKKKKKK##
 ##.....,,,,,..................##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##............#d.,,,KKKKKKKKKK##
 ##BBBBBBBBBB..................##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##...............,,,,,,.......##
 ##BBBBBBBBBB..................##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##...............,,,,,ccc...UU##
 ##BBBBBBBBBB..................##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##...............,,,,,ccc...UU##
 ##BBBBBBBBBB..................##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##...............,,,,,ccc...UU##
 ##BBBBBBBBBB.....d............##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##..........................UU##
 ##BBBBBBBBBB....##............##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##............................##
 ##################............##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##.........................RRR##
 ##################............##===~~~~~~~~~~~~~~~~~~~~~~~~~~===##.........................RRR##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............#d...........RRR##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##...........RRR##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##...........RRR##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##CCCCC......RRR##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...........L##CCCCC......RRR##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##CCCCC.........##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##################
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##################
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##################
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##################
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...........N##....BBBBBBBBBB##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...........N##....BBBBBBBBBB##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...........N##.,,,BBBBBBBBBB##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##.,,,BBBBBBBBBB##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##.,,,BBBBBBBBBB##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............#d.,,,BBBBBBBBBB##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...............,,,,,,.......##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...............,,,,,,.....UU##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...............,,,,,,.....UU##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...............,,,TTTT....UU##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##..................TTTT....UU##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##..................TTTT......##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##..................TTTT....FF##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##..................TTTT....FF##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............#d....TTTT....FF##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##....TTTT....FF##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##....TTTT....FF##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##CCCCC.......FF##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##...........L##CCCCC.......FF##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##CCCCC.........##
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##################
                 |#SSSSSSSSSSSSS|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~##............##################
                 ##............++################################++............##
                 ##............++################################++............##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##.L...............NNN.....................L...............NNN##
                 #######d........d##########d........d##########d........d#######
                 #######..........##########..........##########..........#######
                 ##CCC.................####............####CCC.................##
                 ##CCC.......,,,,,,,,..####............####CCC.......,,,,,,,,..##
                 ##CCC.......,,,,,,,,..####............####CCC.......,,,,,,,,..##
                 ##CCC.......,,,,,,,,..####............####CCC.......,,,,,,,,..##
                 ##CCC.......,,,,KKKKKK####CCC,,,KKKKKK####CCCTTTTTTTT,,,BBBBBB##
                 ##..........,,,,KKKKKK####CCC,,,KKKKKK####...TTTTTTTT,,,BBBBBB##
                 ##..........ccc,KKKKKK####CCC,,,KKKKKK####cccTTTTTTTT,,,BBBBBB##
                 ##..........ccc.KKKKKK####CCC,,,KKKKKK####cccTTTTTTTT...BBBBBB##
                 ##..........ccc.KKKKKK####CCC,,,KKKKKK####..............BBBBBB##
                 ##..............KKKKKK####......KKKKKK####..............BBBBBB##
                 ##..............KKKKKK####......KKKKKK####OOOOOOO.......BBBBBB##
                 ##.RRRRRRR......KKKKKK####......KKKKKK####OOOOOOO.......BBBBBB##
                 ##.RRRRRRR.UUUU.KKKKKK####FFFFFFKKKKKK####OOOOOOO..UUUU.BBBBBB##
                 ##.RRRRRRR.UUUU.KKKKKK####FFFFFFKKKKKK####OOOOOOO..UUUU.BBBBBB##
                 ################################################################
                 ################################################################
== level 1 (walkable surface z 16; ~ cavern abyss, # wall, + pillar, | rail, . floor, = bridge deck, S flight, d door leaf hinge, N banner, L lantern, letters furniture)
x -49..48 (column 0 is x -49), y 71..-26 (first row is y 71)
                 ################################################################
                 ################################################################
                 ##KKKKKK.UUUU.FFFFFFF.####KKKKKKFFFFFF####BBBBBB.UUUU.FFFFFFF.##
                 ##KKKKKK.UUUU.FFFFFFF.####KKKKKKFFFFFF####BBBBBB.UUUU.FFFFFFF.##
                 ##KKKKKK..............####KKKKKK......####BBBBBB..............##
                 ##KKKKKK..............####KKKKKK......####BBBBBB..............##
                 ##KKKKKK..............####KKKKKK......####BBBBBB..............##
                 ##KKKKKK..............####KKKKKK,,,CCC####BBBBBB..............##
                 ##KKKKKK...TTTTTTTT...####KKKKKK,,,CCC####BBBBBB...TTTTTTTT...##
                 ##KKKKKK,,,TTTTTTTT...####KKKKKK,,,CCC####BBBBBB,,,TTTTTTTT...##
                 ##KKKKKK,,,TTTTTTTT...####KKKKKK,,,CCC####BBBBBB,,,TTTTTTTT...##
                 ##KKKKKK,,,TTTTTTTTCCC####KKKKKK,,,CCC####BBBBBB,,,TTTTTTTTCCC##
                 ##..,,,,,,,,.......CCC####............####..,,,,,,,,.......CCC##
                 ##..,,,,,,,,.......CCC####............####..,,,,,,,,.......CCC##
                 ##..,,,,,,,,.......CCC####............####..,,,,,,,,.......CCC##
                 ##.................CCC####............####.................CCC##
                 #######d........d##########d........d##########d........d#######
                 ########........############........############........########
                 ##NNN...............L.....................NNN...............L.##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##............................................................##
                 ##..............||||||||||||||||||||||||||||||||..............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##L............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##L............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
                 ##.............|~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##
 ##################N.............||||||||||||||||||||||||||||||||..............##################
 ##################N.............||||||||||||||||||||||||||||||||..............##################
 ##FF...CCCCC....##N.............================================.............N##....BBBBBBBBBB##
 ##FF...CCCCC.....dN.............================================.............N##....BBBBBBBBBB##
 ##FF...CCCCC....................================================.............N##.,,,BBBBBBBBBB##
 ##FF...,,,,,....................================================..............##.,,,BBBBBBBBBB##
 ##FF...,,,,,....................================================..............##.,,,BBBBBBBBBB##
 ##FF...,,,,,....................================================..............#d.,,,BBBBBBBBBB##
 ##KKKKKKKKKK....................================================.................,,,,,,.......##
 ##KKKKKKKKKK....................================================.................,,,,,,.....UU##
 ##KKKKKKKKKK....................================================.................,,,,,,.....UU##
 ##KKKKKKKKKK....................================================.................,,,TTTT....UU##
 ##KKKKKKKKKK.....d..............================================....................TTTT....UU##
 ##KKKKKKKKKK....##..............================================....................TTTT......##
 ##################..............||||||||||||||||||||||||||||||||....................TTTT....FF##
 ##################..............||||||||||||||||||||||||||||||||....................TTTT....FF##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............#d....TTTT....FF##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##....TTTT....FF##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##....TTTT....FF##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##CCCCC.......FF##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|............L##CCCCC.......FF##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##CCCCC.........##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##################
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|.............##################
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~||||||||..............##################
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|.....................##################
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|....................N##....BBBBBBBBBB##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|....................N##....BBBBBBBBBB##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|....................N##.,,,BBBBBBBBBB##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|.....................##.,,,BBBBBBBBBB##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|.....................##.,,,BBBBBBBBBB##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~||||||||..............#d.,,,BBBBBBBBBB##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|................,,,,,,.......##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|................,,,,,,.....UU##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|................,,,,,,.....UU##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|................,,,TTTT....UU##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|...................TTTT....UU##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|...................TTTT......##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|...................TTTT......##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~|...................TTTT..OOOO##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~||||||||..............#d....TTTT..OOOO##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|.....................##....TTTT..OOOO##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|.....................##....TTTT..OOOO##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|.....................##CCCCC.cc..OOOO##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|....................L##CCCCC.cc..OOOO##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|.....................##CCCCC.cc..OOOO##
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~|.......################################
                 |#             |~~~~~~~~~~~~~~~~~~~~~~~~||||||||################################
                 ################################################
                 ################################################
```

## Checks (`--check`, negative cases in `--selftest`)

Module contracts (counts, doorway and head, jambs, window only on the wide front, rails at least 3, the high rail module at least 11, the jump arc model, the elf fall death of 64, inlays thin, viaduct span numbers),
grid contracts of every collider, duplicate placements, overlapping slabs, dwelling with front and two door leaves of the right width, kill zone (depth beyond 64), bridge feet, bridge freestanding (gap of 8 to the
north gallery, both ends connected), furniture overlaps, doorway volume, door leaf sweeps and the 9 clear opening, windows, the real flight walk, reachability of every room and the level change, fall edges,
the jump landing check (16 directions from every low rail, each landing height on its own), roof over every walkable cell outside the cavern, headroom, the front access of every searchable piece, and the airtight
shell (no void visible from any walkable cell). 45 negative cases in `--selftest`, among them a 9 high rail, the balcony diagonal onto the south passage roof, the jump over the bridge parapet onto the level 0
strip, a hidden floor in the chasm, a 64 deep cavern, a missing cavern roof and a missing closure wall.

## Missing

No meshes, no specs, no catalog entries, no Studio test, no real kill-zone script (data only), no collision proxies built, no review of the look against the design sheets. The cavern shell is layout only: rock
walls, floor and roof are plain boxes with no art and no module of their own (the roof reuses `ceiling-tile-16`, the south closure `wall-plain`, the level 0 rim `arcade`). The void check sees no gap
smaller than 2 studs and does not look at the outside of the quarter (the outer flanks of the dwellings, other levels, terrain). The jump model is a parabola, not a Studio measurement of this place: reach,
rail contact and the stand-on-a-rail-top case are not walk-tested, and jumps from the flight rails and from furniture are not tested. The flight side towards the cavern keeps its 4.2 stair rail; arcs
from level 1 onto the flight are accepted as landing on a walkable stair. The cavern floor is not walkable and no kill-zone script exists.
