# Crown props (env-crown-prop-*)

Seven toy-style village and interior props for the Crown (human) realm, built from code in the flat-colour style of the Crown townhouse (docs/CROWN-KIT.md): no texture,
colour = vertex attribute `Col` (COLOR_0), material "Crown | flat colour". Style reference is the owner's private design sheet (rows "Markt & Handel", "Dekoration & Innenausstattung",
"Stadt-Dekoration & Kleinteile"); nothing of it is copied, traced or stored in the repository.

These are intended replacements for the older `env-furniture-human-*`, `env-surprise-hum-*` (cottage bed, table, hearth, old well) and town kit (`env-townkit-*`) items once the owner approves.
Nothing is removed or changed in those; the new ids sit beside them. Status of every prop: built only, not uploaded, not placed, not walk-tested.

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
| `env-crown-prop-bed` | 4.6 x 8 x 3 | 4.6 x 8.0 x 3.0 | 976 | Box frame + Box head board + Box foot board |
| `env-crown-prop-table` | 6 x 4 x 3.2 | 6.0 x 4.0 x 3.2 | 396 | Box top + 4 Box legs (0.6 x 0.6) |
| `env-crown-prop-chair` | 2.2 x 2.2 x 4.4 | 2.2 x 2.2 x 4.4 | 352 | Box seat/legs + Box back (gap filled) |
| `env-crown-prop-fireplace` | 7 x 2.6 x 8 | 6.96 x 2.6 x 8.0 | 1968 | Box body + Box chimney |
| `env-crown-prop-barrel` | 2.6 x 2.6 x 3.4 | 2.8 x 2.8 x 3.14 | 2528 | Hull |
| `env-crown-prop-market-stall` | 10 x 6 x 9 | 10.0 x 5.92 x 9.02 | 1520 | 4 Box posts, Box low shelf, Hull draped awning |
| `env-crown-prop-well` | 6 x 6 x 9 | 6.08 x 6.29 x 8.95 | 3852 | Hull ring, 2 Box posts, Hull low gable roof |

The targets and the 8 percent tolerance are frozen (asserted by the test). The barrel (2.6 x 3.4 target) sits at the tolerance limits (max width 2.808, min height 3.128), so it cannot get much stubbier.

Fireplace in the townhouse: footprint x 0..7, y 13.4..16 against the back wall (where the old hearth stands), top z 8.5 below the ceiling beams (14.2); checked by `crown_props_defs.py --check`.

## Review

Renders (front, side, rear, three-quarter, a compare image per item with the sheet crop on the left, and `overview.png`) are written outside the repo, to
`Documents/EldoriaBackup/crown-props-review/`. Compare images use a camera elevation, azimuth and 85 mm lens matched to each sheet drawing, a brighter warm light and a dark navy background; the four standard views keep their lighting.
Reviewed by the building agent (Claude) on 2026-12-26 (visual fix round: larger chamfers, barrel stubbier with a fat bulge, fireplace with few big blocks and a large arch, draped sagging awning with valance and a low shelf,
low wide well roof and stone ring, slim chair/table legs, plank bed ends with capped posts); second pass 2026-12-27 (stone palette darkened to a bluer grey, dark slits above the fireplace arch removed).
Acceptance fix round 2026-12-27 (building agent, all seven re-rendered, compare images for barrel, bed and fireplace opened): barrel hoops thinned to 0.18 (a third of the old height) with dark stave seams and 2.8 x 2.8 x 3.14;
bed with flush square post caps, deep side boards plus a closed underside and a narrower blanket (white mattress edge visible); fireplace with one continuous solid stone arch ring 0.2 proud of the fill panel. No second human review yet.
Remaining differences to the sheet: flat shading with chamfers instead of painted soft shapes, no wood grain; barrel is less stubby than the sheet (limited by the frozen size tolerance), its staves are flat facets with tint seams (no real grooves) and the top is a plain recessed ring;
bed has chamfered pyramid-like post caps, straight boards without the sheet's curved head board and no blanket folds; fireplace has simpler flames, an arch ring without individual voussoir joints, fewer and larger blocks and a plain front over the arch;
stone (fireplace, well) is still slightly lighter and less blue than the sheet; no sheet-style post braces on the stall; all wood is lighter and more orange than the sheet's brown;
the well ring is clearly taller and narrower than the sheet's low wide ring, with deep gaps between the courses, and its barge boards are orange; the stall awning is a single-slope drape instead of the sheet's pitched awning, above a thin unframed shelf;
the table legs are taller and slimmer; the fireplace body is far shallower than the sheet's and the arch ends stand proud of the pillars; everything is unverified in Studio (not uploaded, not placed, not walk-tested).

Budget: at most 3000 triangles per mesh, at most 6000 per prop and at most 4 meshes per prop; the spec `maxTriangles` is set to 6000 after `gv_lib.finalize` (both asserted by `tests/crown-props.test.mjs`).
