# Dwarf house kit (env-dwarfhouse-*)

Rock-cut dwarf house and natural cave-wall kit for the great hall. Generator: `tools/gen/dwarf_house_kit.py` (Blender headless). Concept: `tools/gen/dwarf_rockhouse_concept.py`.
Status: built and validated locally only. Not imported, uploaded, bundled or placed; not checked in Studio.

## Axis convention

Studs. x along the wall, y into the mountain, z up, front = -y. The hall wall plane is y 0 (hall x 75); every module has max y <= 0 (asserted). Visual meshes are `CanCollide = false`; the collision GLB boxes (`COL ...`) are used where the Studio tools have no part. Limits assume a depth scale of 1.

## Modules (triangles per module as in `assets/specs`, cap 3000 per mesh)

| id (env-dwarfhouse-) | tris | dims (studs) | relief budget |
|---|---|---|---|
| rockwall-a / b / c | 2887 / 2887 / 2931 | 22 x 5.4 x 57 | <= 1.5 below z 8, overhangs above; identical borders (max 1.09 proud) |
| rockwall-calm | 1940 | 22 x 5.0 x 57 | 0.479 up to z 24, 0.950 up to z 36 |
| rockwall-door-frame | 1044 | 18 x 3.9 x 21 | <= 1.5 below z 8 |
| rock-outcrop | 1831 | 13.6 x 6.6 x 18.0 | free spur, runs out into the wall |
| house-facade-nave / court | 1590 / 982 | 24 / 18 x 0.7 x 17.5 | 0.70 |
| house-tier2-nave / court | 888 / 618 | 20 / 12 x 0.85/0.7 x 15.5 | 0.85 / 0.70 |
| house-tier3 | 664 | 16 x 0.6 x 12 | 0.60 |
| door-leaf | 880 | 8.6 x 1.6 x 12 (the court door opening) | n/a |
| terrace-parapet | 268 | 13.1 x 1.1 x 2.5 | 1.1 |
| gallery-ledge | 1188 | 17.2 x 8.2 x 6.5 | parapet inner face y -7.1 (posts -7.15) |
| craft-portal | 519 (incl. 10 glow) | 15.3 x 1 x 29.5 | <= 1.1 proud |
| stair-run | 612 | 20 x 7.2 x 19.5 | rail y -7.0..-6.5, posts y -7.2..-6.6 |

Tri counts include glow meshes of the facades/portal (small, listed in the specs).

## Clear widths (asserted in the generator)

- Stair: clear >= 6.021 at all 35 steps (rail face -6.5, calm relief 0.479). Posts stand proud outwards only (outer face -7.2) and their inner face (-6.6) is recessed inside the rail, so no face is coplanar with the rail (z-fighting fixed).
- Gallery walk: 6.100 incl. portal (parapet face -7.10, wall relief 1.00); 6.10 in front of the over-door panel.
- Court door clear 8.10 (generator assertion), and on the exported GLB nothing but one 0.25 threshold stands in the doorway (see assembly checks).
- Door leaf 8.6 x 12 (`DOOR_W`/`DOOR_H`), as wide and high as the court door opening; its collision box is the same 8.6 x 0.8 x 12. The leaf is not checked against the linings: closed, it sits in the opening, the placement is the game's.

## Stair collision

18 `COL step i` boxes (fidelity Box), each 1.11 long, 6.5 wide, solid from the floor to the tread; rise 17.5/18 = 0.972 per box (<= 0.98). Plus 18 `COL rail i` boxes (same columns, y -7.0..-6.5, from the floor up to the rail cap: nosing line + 2.0 at the uphill end of the column). The collision spec and the collision GLB are written from the same `PROXIES` list. Clear width against the collision boxes: rail face 6.5 minus the calm wall collision (0.5) = 6.0 at every step (checked on `-collision.glb`, tolerance 1e-4). The posts (outer face 7.2) have no collision box of their own; they stand outside the rail.

## Assembly checks on the exported GLBs (`tools/dwarf-house-check.mjs`)

`node tools/dwarf-house-check.mjs [id ...]` reads `assets/export/env-dwarfhouse-*.glb` (frame: x, up, proud), not the generator's pre-finish geometry, and `tests/dwarf-house-check.test.mjs` runs it in `mise run test:assets` (the integration test is skipped when `assets/export` is not built; the unit tests with synthetic GLB geometry always run).

- Coplanar overlap: two triangles facing the same way (normal cosine >= 0.9999), all vertices of each within 0.02 studs of the other's plane, whose in-plane overlap area exceeds 0.01 stud^2. Reported per plane with the summed area and the bounding box. Faces that merely touch, face opposite ways, or are more than 0.02 apart are not reported.
- Court doorway: nothing may enter |x| < 4.05 (8.1 clear), 0.3 to 8 up, proud -1 to 1 (the full depth, incl. behind the plane). Only a threshold up to 0.3 high is allowed (it is 0.25). Above 8 studs the corbel wedges narrow the head to 7.5 clear; that is not checked.
- Stair collision: 18 step boxes and 18 rail boxes must both exist and leave >= 6 between rail and calm wall collision.

Before the fixes the same check failed on 10 of the 16 modules with 44 findings (42 coplanar plane groups, 1 doorway intrusion by 26 triangles in facade-court, measured over the whole 12 high opening at that time: the plinth slab 0..1.2 across the door, a duplicate 0.45 threshold, the corbel wedges; and the stair collision without rail boxes). After: 0 findings on all 16.

Fixes: floor-level `slab` boxes drop their bottoms; facade-court plinth split at the door, one threshold slab (was two), wedge/lining and crown/band/lantern frames separated; facade-nave plinth, threshold, lintel start and sill/lantern separated; recessed glow quads moved to 0.15 proud (the rock field, up to 0.12, poked through the 0.05 ones); rune cross bars stand 0.06 proud with their own height; gallery walking surface ends at the parapet, parapet posts' inner face -7.15 (wall and cap keep -7.1), trim edge 0.05 proud of the ends; portal lintel stones and frame posts no longer share planes; stalagmites without a bottom cap; terrace parapet wall without floor bevel.

Limits: only coplanar same-facing overlaps and the court doorway are checked, not interpenetration of volumes in general, not assembly of several modules, and not near-coplanar faces beyond 0.02 studs or tilted below the 0.9999 normal cosine (the rockwalls and rock lumps showed none). Rockwall panels were rechecked unchanged.

## Validation (2026-12-25, `mise run assets prepare <id>` for all 16 ids)

All 16 reports `ok: true`, 0 errors, 0 warnings. GLB exports and renders (front, side, back, three-quarter) were produced under `assets/` (gitignored, so recorded here). `mise run test:assets`: 208 pass, 0 fail, 1 skipped (after the overlap/clearance fixes; the new check tests included).

## Render review (2026-12-25)

Viewed: stair-run three-quarter, rockwall-b front, craft-portal three-quarter, house-facade-nave front. Not every render of every module was inspected.

- Stair: steps, sloped rail and posts read cleanly, no visible z-fighting at the posts.
- Rockwall: natural strata, cleft and stalactites; surface noise is fine-grained and looks grainy at this distance.
- Portal: columns, lintel, forge glow and vent hood read; the glow quads are flat flat-colour orange; the cressets are small and look detached in the orthographic view.
- Facade: door, runes and window niches read well; glow niches are flat colour.

Honest limits:

- rockwall-b over the side door covers part of the craft portal (the squeezed over-door panel overlaps it). Use rockwall-calm in that position.
- Panel seams are only verified by identical border profiles, not visually in an assembled scene.
- Not checked in Studio: scale, materials, streaming, collision behaviour, lighting. No upload.
