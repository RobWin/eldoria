# Crown props (env-crown-prop-*)

Seven toy-style village and interior props for the Crown (human) realm, built from code in the flat-colour style of the Crown townhouse (docs/CROWN-KIT.md): no texture,
colour = vertex attribute `Col` (COLOR_0), material "Crown | flat colour". Style reference is the owner's private design sheet (rows "Markt & Handel", "Dekoration & Innenausstattung",
"Stadt-Dekoration & Kleinteile"); nothing of it is copied, traced or stored in the repository.

These are intended replacements for the older `env-furniture-human-*`, `env-surprise-hum-*` (cottage bed, table, hearth, old well) and town kit (`env-townkit-*`) items once the owner approves.
Nothing is removed or changed in those; the new ids sit beside them. Status of every prop: uploaded 2026-12-27 by the owner account 12232298137 (all moderation Approved; Model ids in assets/catalog/roblox-model-ids-crown.md and the sidecars), then placed the same day in the Vier Reiche draft (see Placement), not published. In Studio the sizes match the specs, the meshes import grey and unanchored (set MeshPart.Color white, anchor; fire-glow Neon) and the front faces -Z. The uploaded assets contain no collision (the collision GLBs were not uploaded); an earlier walk test with hand-built stand-in parts (not stored in the repo), in a blank local test place only, stopped the character at fireplace, barrel and well and let it climb onto bed, table and chair. In the draft the collision is hand-set invisible stand-in Parts; the spec collision proxies themselves are untested. No walk test in Vier Reiche. No approval of the design is recorded. A rebuild with changed geometry needs a new upload.

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_props.py -- --replace [--only bed,well]
node tools/assets.mjs prepare env-crown-prop-<name>          # GLB with COLOR_0 (its own renders are plain white: the colour lives in Col)
node tools/scrub-blend-paths.mjs                             # after saving .blend files
py -I tools/gen/crown_props_defs.py --check                  # fireplace fits the townhouse main room
blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_props_preview.py -- --crop-sheet <sheet.webp> --sheet-crops <dir>   # once, private crops
blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_props_preview.py -- [--out DIR] [--only bed,well] [--samples 48]
node --test tests/crown-props.test.mjs
```

Files: `crown_props.py` (build, spec and sidecar), `crown_props_items.py` (the seven builders), `crown_props_pal.py` (palette, registers the `cp ` keys in `crown_kit_geo.LIN` and `EG.CELL` at import), `crown_props_geo.py`
(chamfered box `bb`, revolve `rev`, cloth sheet `cloth`), `crown_props_defs.py` (item table, plan fit, bpy-free), `crown_props_preview.py`. `crown_kit*.py` are only imported, never edited.

Pivot: middle of the footprint on the floor (lowest point z = 0), front = -Y (glTF +Z). Specs: `assets/specs/<id>.json` (pivot, front, collision proxies and note); sidecars `assets/catalog/models/<id>.json`.

| Id | Target w x d x h (studs) | Built w x d x h | Triangles | Collision |
| --- | --- | --- | --- | --- |
| `env-crown-prop-bed` | 4.6 x 8 x 3 | 4.68 x 8.08 x 3.0 | 932 | Box frame (4.6 x 7.4 x 2.4) + Box head board (arch boxed) + Box foot board |
| `env-crown-prop-table` | 6 x 4 x 2.8 | 6.0 x 4.0 x 2.8 | 396 | Box top (0.4 thick) + 4 Box legs (0.8 x 0.8 x 2.4) |
| `env-crown-prop-chair` | 2.4 x 2.4 x 4.1 | 2.4 x 2.4 x 4.1 | 352 | Box seat/legs (2.05 high) + Box back (gap filled) |
| `env-crown-prop-fireplace` | 8.4 x 4 x 7.2 | 8.36 x 3.98 x 7.18 | 3981 (stone 1540, stone-chimney 1253, fire 1170, fire-glow 18) | Box body (5.1 high) + Box chimney |
| `env-crown-prop-barrel` | 2.8 x 2.8 x 3.1 | 2.8 x 2.8 x 3.1 | 2616 | Hull |
| `env-crown-prop-market-stall` | 10 x 6 x 7.8 | 10.0 x 6.01 x 7.77 | 1552 (stall 748, awning 804) | 4 Box posts, Box counter, Hull shallow two-slope canopy |
| `env-crown-prop-well` | 8 x 8 x 8.7 | 8.08 x 8.11 x 8.7 | 4276 (well-stone 2052, well-wood 992, well-roof 1232) | Hull ring, 2 Box posts, Hull low gable roof |

The targets and the 8 percent tolerance are asserted by the test. The targets are the original brief adjusted to the design sheet on 2026-12-27 (fireplace 8.4 x 4 x 7.2, wide and low, market stall height 7.8 for the lower canopy, well ring diameter about 0.9 of its height, table 6 x 4 x 2.8, chair 2.4 x 2.4 x 4.1, barrel 2.8 x 2.8 x 3.1); the barrel's bulge reaches radius 1.40, so the hoops stay inside it.

Fireplace in the townhouse: footprint x -0.7..7.7, y 12..16 against the back wall (where the old hearth stands), top z 7.7 below the ceiling beams (14.2); checked by `crown_props_defs.py --check` (which also compares the status strings of the seven specs with `crown_props_defs.py`, the single source for `APPROVAL`, `REVIEW_STATUS`, `studio_status()` and `MODEL_IDS`).

## Placement (Vier Reiche draft)

Placed 2026-12-27 in the place "Vier Reiche" 76842038277632, draft version 137, not published: village Muehlfurt, models p067..p073 in `village_muehlfurt.Props`. Positions are Studio coordinates relative to the pivot of the town house `b32_env-crown-townhouse` (door side +Z). This frame differs from the Blender plan frame above (+y = north): z = -plan_y.

| Prop | Position (x, z) | Yaw |
| --- | --- | --- |
| fireplace (in the house) | (3.5, -13.9) | 180 |
| table (in the house) | (8, 3) | 0 |
| chair (in the house) | (8, 6.3) | 0 |
| bed (in the house, in the wing) | (-34, 2.3) | 180 |
| barrel (outdoors) | (-10, 19) | 0 |
| market stall (outdoors) | (-22, 30) | 180 |
| well (outdoors) | (14, 30) | 0 |

No visible furniture stood in the house before; nothing was removed. In the place: MeshPart.Color white, fire-glow Neon orange (255,140,40), a PointLight on the fireplace (colour 255,170,90, range 26, brightness 1.6). Collision is hand-set invisible stand-in Parts, not the spec collision proxies. Checked on screenshots of a Studio playtest; there is no walk test in Vier Reiche.

Loot: `HouseContainers` skips spots under CanCollide parts and its seed is random per start. All non-door, non-window `EldoriaOpenable` instances game-wide were counted: 187 in one start without the props and 187 in one start with them; b32 had none of them in both starts. That is inconclusive (one start each): effect on b32 loot untested.

## Review

Renders (front, side, rear, three-quarter, a compare image per item with the sheet crop on the left, and `overview.png`) are written outside the repo, to
`Documents/EldoriaBackup/crown-props-review/`. All renders (four standard views and compare images) use one neutral light rig (white ambient, key and fill sun, Standard view transform, no look, exposure 0), calibrated so that an unoccluded face looking into the key light with tint 1 renders about its palette value; compare images use a camera elevation, azimuth and 85 mm lens matched to each sheet drawing and a dark navy background.
Review record 2026-12-27 (building agent Claude, final pass). All seven props were rebuilt, prepared (`assets prepare`) and re-rendered with the preview script, and I opened the front, side, rear and three-quarter render and the compare image (sheet crop left, render right) of every prop. Earlier records in this file and in the sidecars that claimed views or compare images were opened (2026-12-26 and the earlier 2026-12-27 rounds, some listed only a subset of views) are superseded and corrected by this one; their change lists (rounder shapes, palette, arched bed head, striped canopy, voussoir arch, flames in separate meshes) still describe the geometry. Changes in this pass: fireplace 8.4 x 4 x 7.2 wide and low with one row of flat slabs each for base and mantel, a lower chimney, a taller arch opening and larger flames (only in `fire`/`fire-glow`); stall canopy lower and shallower (height target 7.8); table top half as thick with legs and aprons up to z 2.4; chair slimmer (legs 0.42 wide, seat 0.5); barrel with narrow hoops and a shallow lid in a lighter wood tone with plank seams; bed with higher mattress and blanket hanging clear of the rails; well with a crown-shaped bright golden bucket. No second human review yet; the props were uploaded and placed in the Vier Reiche draft on 2026-12-27 (see the status above and Placement); the spec collision proxies are untested.

Remaining differences to the sheet (current state): flat shading with chamfers instead of painted soft shapes and no wood grain on any prop; fireplace flames are faceted red tongues instead of a soft fire, its blocks are larger than the sheet's and have no per-block colour noise; the bed has no blanket folds and a flat-faced head board; the chair legs are 0.175 of the chair width (sheet about 0.14); table legs and aprons are chunkier than the sheet's; barrel staves are facets with tint seams, its hoops are narrower than the sheet's, and the lid is only visible from above; the stall had a black patch at the left end of the valance (coplanar end caps), fixed by insetting the valance 0.05 studs at both ends; it still has boxy posts and a straight flat canopy; the well bucket is small and reads a duller gold in the roof shade, roof tiles are plain slabs; the uploaded assets were checked in a blank Studio place (size, import colour, front, stand-in collision walk test) and on screenshots of a playtest in the Vier Reiche draft (no walk test there); spec collision proxies untested.

Budget: at most 3000 triangles per mesh, at most 6000 per prop and at most 4 meshes per prop; the spec `maxTriangles` is set to 6000 after `gv_lib.finalize` (both asserted by `tests/crown-props.test.mjs`).
