
# Crownkeep enterable keep and tower: floor plans

Status: plan, 2026-12-26. Units are studs. +X right, +Y back, front -Y. `R15` is about 5.2 tall
(repo figure, not measured here). Uploaded ids stay unchanged; the enterable versions are new ids.

## Shared rules

- Doors: opening 9 wide x 12 high (ground), 6 x 9 (tower to wall walk). Every outer door has an
  oak leaf as its own asset (hinge pivot), so the game door script can open it.
- Stairs: rise at most 1.0, tread at least 1.5, width at least 5. Visual steps, collision as one
  ramp per flight.
- Headroom at least 8 everywhere a character walks.
- Collision: hollow shell built from boxes only (no hull over a room). Per room one box named
  `floor` and boxes named `wall*`, so the loot placement (`HouseLayout.room`) can use it.
- Furniture is not part of the meshes. The spec lists prop slots and loot spots; the game places
  the existing human furniture there.

## Keep `env-greenvale-crownkeep-keep-hollow` (48 x 48 footprint, centre 24,24)

Shell: outer 38 x 38 (5..43), walls 4, inner 30 x 30 (9..39). Floor surfaces at 0.5, 14, 28,
roof deck 42. Slabs 1 thick. Same turrets, plinth and silhouette as the uploaded keep.

```
F0 store (door south)        F1 great hall               F2 lord's chamber
+------------------+        +------------------+        +------------------+
|LL    C C       B |        |LL     HEARTH     |        |   BED      WARD  |LL
|^^             B B|        |^^                |vv      |                  |vv
|^^                |        |^^    TABLE       |vv      |^^          CHEST*|vv
|^^      pillar    |        |^^    TABLE       |vv      |^^     TABLE      |vv
|^^                |        |^^                |vv      |^^                |vv
|                CR|        |       SHELF      |LL      |       SHELF      |
+-------DOOR-------+        +------------------+        +------------------+
```
`^^` flight going up toward +Y, `vv` going down toward -Y, `LL` landing, B barrel, CR crates,
C chest, `*` best loot.

| Flight | From -> to | x | y | Direction |
|---|---|---|---|---|
| 1 | 0.5 -> 14 | 9..16 | 13..34 | +Y |
| 2 | 14 -> 28 | 32..39 | 35..14 | -Y |
| 3 | 28 -> 42 | 9..16 | 13..34 | +Y |

Each flight has 14 steps. The slab above a flight is open from where head clearance drops
below 8 up to the top of the flight; the top step meets the upper floor. Roof: deck with
parapet (2.5 high plus merlons), flat, walkable.

## Corner tower `env-greenvale-crownkeep-corner-tower-hollow` (32 x 32 footprint, centre 16,16)

Drum: outer radius 14, wall 3, inner radius 11 (faceted, 12 sides). Floor surfaces at 0.5,
12.5 and 25 (the wall walk height), roof above 34. Same stubs and roof as the uploaded tower.

- Stair hugs the wall (radius 6..11), 13 steps per storey, about 130 degrees per flight,
  flight 2 continuing the turn of flight 1. The middle (radius 0..6) stays free.
- Ground door faces the courtyard (+X/+Y diagonal for the south-west corner).
- Level 25 has two doors, onto the +X and +Y wall walks (walk centre line at 8 from the cell
  edge, opening 6 wide, shifted inward so it opens into the room).
- Loot: ground floor supplies, level 12.5 guard room, level 25 watch post.

## Out of scope for this step

Gatehouse and other towers' interiors, courtyard buildings, placement in a world, upload.

## Corrections after plan check (these override the text above)

Angles are CCW from +X, about the tower centre.

1. Tower stubs: the uploaded tower's stubs start at the centre. In the hollow tower cut stub mesh
   and stub collision at the two planes 12 from the centre with normals -40 and 130 degrees, so
   nothing reaches into the room.
2. Keep flight 3 uses x 14..21 (not 9..16; that runs into the NW turret). The roof stair head is
   hollow, x 13..28, y 19.5..38, with a door to the north.
3. Tower spiral: flight 1 from 151 to 281 degrees, landing 25 degrees, flight 2 from 306 to
   436 degrees. All three doors stay clear.
4. Tower clear heights 11 per storey; roof starts at 33.2. Ground door 6 x 9, upper doors 6 x 8
   (the 9 x 12 door size applies to the keep only).
5. Collision for stairs: one convex hull per step, not one ramp. Turned boxes are written as
   hulls (a rotated box proxy would become its axis-aligned box).
6. Keep door centred at x = 19.36 (cell-local studs); split the forebuilding and the plinth
   around the opening.
7. Each building is split into several modules (per storey plus roof) so every module stays at
   or below 3000 triangles; the asset cap is the sum and is declared in the spec.
8. Loot integration: HouseLayout ignores height and needs a door and a box named exactly
   `floor`, while GLB export renames duplicates. So the spec exports data per storey (floor
   rectangle, walls, door, prop slots, loot spots, tower spots explicit) for the game to build
   its own proxies from.

## As built (2026-12-26; overrides the plan where it differs)

Generator `tools/gen/greenvale_crownkeep_interior.py`, check `tools/gen/crownkeep_walk_check.py`, previews
`tools/gen/crownkeep_interior_preview.py`. The authoritative room data is `interior.storeys` in the two specs.

Keep:

- Floor holes start one step earlier than planned, so that the whole foot disc keeps 8 studs of headroom: great hall
  y 17.5..34, chamber y 14..29, roof y 19..34.
- Stair-head y 18..38 instead of 19.5..38, eaves at 51.0 instead of 50.7 (same ridge height). Its door is at x 20.3..26.7,
  so that the open leaf lies along the east wall; it uses `door-tower-upper`.
- Roof deck at 42 (uploaded: 43.6). Parapet 2.6 high, so its top is at 44.6 (uploaded 46.4) and the merlons end at 48.2
  (uploaded 50.0). Turret tops, stair-head ridge and banner are unchanged.
- Chimney moved to x 27.9..30.7 (uploaded 28.3..31.1): the gap to the north-east turret was 2.7 studs, now 4.2.
- Keep door: clear width 9 in the frame, about 8.5 with the leaf open. The leaf is hinged on the east side because an open
  leaf on the west side stood in front of flight 1.
- The random corner jitter of the uploaded shaft (up to 0.2 studs) is dropped; loopholes and mottling sit elsewhere. The
  great window moved up to z 30.5..39.3, because the floor at 28 would cut through its old place.
- Outer wall proxies are hulls that follow the batter exactly, not boxes; two height bands per wall.

Corner tower:

- Walls form a 13-sided ring with three flat door facets (half angle 18 degrees); a 6-stud door does not fit into a facet of
  a regular 12-sided drum.
- Wider silhouette: outer radius 14.0 to 14.3 (uploaded about 12.1 to 12.7), foot 15.3 (14.8), head 15.0 (14.1), eaves 16.2 (15.7).
  The eaves reach 0.2 to 0.5 studs over the 32-stud cell edge. `skirt-tower` still covers the foot. Corbels, bands and loopholes
  moved out; two corbels are missing at the wall-walk doors.
- Roof starts at 33.6 instead of 33.2 (room for a lintel over the 8-high doors); clear height at level 25 is 8.6. Total
  height 63.3 (uploaded 62.9).
- Hole over flight 1 runs from 171 to 281 degrees (planned from 181). Over flight 2 it starts at 336 degrees, because an
  earlier start would remove the floor in front of the +X door: headroom there is 7.65, not 8.
- Tread depth is 1.48 on the walking line (radius 8.5), 1.05 at the inner edge.
- Stubs are cut 12 from the centre as planned, but parapet, merlons and coping start at the outer wall face (13.3) and the
  curb at 12.6; otherwise they would stand in the door passages.
- The stub parapets have a proxy (missing on the uploaded tower); curb and coping still have none, as on `wall-straight`.
- Every upper-door leaf opens inward. On the +X exit it lies on the parapet side; on the +Y exit its hinge (10.25, 27.75) is on the courtyard side (the parapet is at -X there).
- The walk check's flood fill ignores furniture slots.
