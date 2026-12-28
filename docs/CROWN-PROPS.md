# Crown props (env-crown-prop-*)

Thirty-two toy-style props (all uploaded and placed in the Vier Reiche draft, none published: twelve village and interior props, plus twenty more: eight interior props, four village props, market table, rope, wall lantern and banner, and pennant, bunting, stall cover and stall sides) for the Crown (human) realm, built from code in the flat-colour style of the Crown townhouse (docs/CROWN-KIT.md): no texture,
colour = vertex attribute `Col` (COLOR_0), material "Crown | flat colour". Style reference is the owner's private design sheet (rows "Markt & Handel", "Dekoration & Innenausstattung",
"Stadt-Dekoration & Kleinteile"); nothing of it is copied, traced or stored in the repository.

These are intended replacements for the older `env-furniture-human-*`, `env-surprise-hum-*` (cottage bed, table, hearth, old well) and town kit (`env-townkit-*`) items once the owner approves.
Nothing is removed or changed in those; the new ids sit beside them. There are three groups (the eight interior props are described in "The eight interior props", the four village props in "The four village props", the next four in "Market table, rope, wall lantern and banner", the last four in "Pennant, bunting, stall cover and stall sides"):

- **The last twenty** (shelf, bookcase, barrel-rack, bench, oven, workbench, tool-set, bucket, signpost, shop-sign, notice-board, hay-bales, market-table, rope, wall-lantern, banner, pennant, bunting, stall-cover, stall-sides): built 2026-12-27/28, uploaded 2026-12-28 by the owner account 12232298137 with the owner's yes (moderation Approved), checked in a blank local test place (sizes match the specs; MeshPart.Color must be set white), then placed 2026-12-28 in the Vier Reiche draft v161 as p079..p098, not published. Checked on screenshots from the Studio edit view; no walk test. See "The last twenty props (draft v161)" under Placement.
- **Added later** (2026-12-27): handcart, street-lantern, crate-stack, goods-crate, grain-sack. Uploaded 2026-12-27 (moderation Approved) and placed in the Vier Reiche draft v141, not published; checked on screenshots only, no walk test. See "The five later props" below.
- **First seven**: bed, table, chair, fireplace, barrel, market-stall, well, placed in draft v137 (fireplace changed in v141, see Placement). The rest of this paragraph is about these seven.

Status of the seven: uploaded 2026-12-27 by the owner account 12232298137 (all moderation Approved; Model ids in assets/catalog/roblox-model-ids-crown.md and the sidecars), then placed the same day in the Vier Reiche draft (see Placement), not published. In Studio the sizes match the specs, the meshes import grey and unanchored (set MeshPart.Color white, anchor; fire-glow Neon) and the front faces -Z. The uploaded assets contain no collision (the collision GLBs were not uploaded); an earlier walk test with hand-built stand-in parts (not stored in the repo), in a blank local test place only, stopped the character at fireplace, barrel and well and let it climb onto bed, table and chair. In the draft the collision is hand-set invisible stand-in Parts; the spec collision proxies themselves are untested. No walk test in Vier Reiche. No approval of the design is recorded. A rebuild with changed geometry needs a new upload.

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_props.py -- --replace --only handcart,grain-sack      # always name the props: without --only all thirty-two .blend files and specs are rewritten
node tools/assets.mjs prepare env-crown-prop-<name>          # GLB with COLOR_0 (its own renders are plain white: the colour lives in Col)
node tools/scrub-blend-paths.mjs                             # after saving .blend files
py -I tools/gen/crown_props_defs.py --check                  # fireplace fits the townhouse main room
blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_props_preview.py -- --crop-sheet <sheet.webp> --sheet-crops <dir>   # once, private crops
blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_props_preview.py -- [--out DIR] [--only bed,well] [--samples 48] [--overview FILE.png]
node --test tests/crown-props.test.mjs
```

Files: `crown_props.py` (build, spec and sidecar), `crown_props_items.py` (the thirty-two builders), `crown_props_pal.py` (palette, registers the `cp ` keys in `crown_kit_geo.LIN` and `EG.CELL` at import), `crown_props_geo.py`
(chamfered box `bb`, revolve `rev`, cloth sheet `cloth`), `crown_props_defs.py` (item table, plan fit, bpy-free), `crown_props_preview.py`. `crown_kit*.py` are only imported, never edited.

Pivot: middle of the footprint on the floor (lowest point z = 0), front = -Y (glTF +Z); the wall props listed in `PIVOTS` in `crown_props_defs.py` have their pivot on the back face instead (see "Market table, rope, wall lantern and banner"); what the front shows is in the spec (`FRONT` for the seven, `FRONTS` for the five, in `crown_props_defs.py`). Specs: `assets/specs/<id>.json` (pivot, front, collision proxies and note); sidecars `assets/catalog/models/<id>.json`.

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

Fireplace in the townhouse: footprint x -0.7..7.7, y 12..16 against the back wall (where the old hearth stands), top z 7.7 below the ceiling beams (14.2); checked by `crown_props_defs.py --check` (which also compares the status and front and pivot strings of all thirty-two specs with `crown_props_defs.py`, the single source for `MODEL_IDS`, `approval()`, `review_status()`, `front()` and `studio_status()`; a prop is in the uploaded group exactly when it has an entry in `MODEL_IDS`).

## The five later props

Added 2026-12-27 from single drawings of the same sheet. This is a selection, not the complete sheet: other drawings of its rows have no prop here.

| Id | Sheet drawing | Front (-Y) | Target w x d x h (studs) | Built w x d x h | Triangles | Collision |
| --- | --- | --- | --- | --- | --- | --- |
| `env-crown-prop-handcart` | Wagen (Handkarren) | long side with a wheel; drawbar and open bed end at -X | 8 x 4 x 3.9 | 8.0 x 4.08 x 3.94 | 3464 (cart 1144, wheels 2320) | Box floor, 2 Box sides, Box rear, Box drawbar, 2 Hull wheels |
| `env-crown-prop-street-lantern` | Laterne (Straße) | all four sides identical | 2.1 x 2.1 x 10 | 2.1 x 2.1 x 10.0 | 652 (lantern 644, lantern-glow 8) | Box foot, Box post, Box lamp head |
| `env-crown-prop-crate-stack` | Kistenstapel | side with the small crate in front at the right | 5.2 x 4.2 x 5 | 5.21 x 4.22 x 5.0 | 3080 (crates-large 1584, crates-small 1496) | 4 Box (one per crate) |
| `env-crown-prop-goods-crate` | Warenkiste (offen) | one crate side, no functional front | 3 x 3 x 2.8 | 2.96 x 2.96 x 2.78 | 2596 (crate 748, fruit 1848) | Box crate, Hull fruit heap |
| `env-crown-prop-grain-sack` | Sack (Getreide) | broad side, pinched corners at -X and +X | 2.6 x 2.2 x 2.2 | 2.52 x 2.12 x 2.19 | 2342 | Hull |

`lantern-glow` is the glass as a separate Neon mesh (material `Crown | glow lantern_Neon`, #FFAE2B, warm orange-yellow); the asset itself carries no light source (in the draft the lantern is dressed with a light, see Placement). The crates, the goods crate and the sack are decoration: no loot container, no openable part.

Overlap with older assets. Nothing is removed or replaced; the older ones stay valid until the owner decides:

| New | Older asset | Difference |
| --- | --- | --- |
| handcart | `env-townkit-handcart` (13.6 x 5.9 x 7.95, loaded with sacks and a barrel) | textured town kit, larger, loaded, handles towards -X; the new cart is empty |
| handcart | `env-woodhouse-hay-cart` (7.2 x 11.7 x 7.0, hay load) | farm cart with a hay load, shafts towards the front; other purpose |
| street-lantern | `env-townkit-lamp-post` (5.7 x 3.0 x 13.7) | iron post with a bracket arm; the new one is a straight post lantern without an arm |
| crate-stack | `env-surprise-hum-crate-stack` (7.2 x 4.0 x 4.7, uploaded) | that one is a loot container variant with sacks; the new one is not and must not replace it as a container |
| goods-crate | `env-furniture-human-crate` (1.8 x 1.8 x 1.8) | that one has a hinged lid and is openable; the new one is an open display crate |

## The eight interior props

Added 2026-12-27 and 2026-12-28 from single drawings of the rows "Dekoration & Innenausstattung" (shelf, bookcase, barrel rack, bench, oven) and "Stadt-Dekoration & Kleinteile" (workbench, tool set, bucket). Built 2026-12-27/28, uploaded and placed 2026-12-28 (Roblox ids in assets/catalog/roblox-model-ids-crown.md, status under Placement); their specs and sidecars say so and the test asserts it. Sizes in studs, front -Y.

| Id | Sheet drawing | Front (-Y) | Target w x d x h (studs) | Built w x d x h | Triangles | Collision |
| --- | --- | --- | --- | --- | --- | --- |
| `env-crown-prop-shelf` | Regal | open shelf side, closed back at +Y | 3.4 x 1.5 x 3.8 | 3.4 x 1.5 x 3.8 | 1832 (shelf 440, goods 1392) | Box (compartments filled) |
| `env-crown-prop-bookcase` | Bücherregal | open side with the books, closed back at +Y | 3.8 x 1.6 x 4.6 | 3.84 x 1.64 x 4.6 | 1276 (bookcase 528, books 748) | Box (rows filled) |
| `env-crown-prop-barrel-rack` | Lagerregal (Fässer) | open side with the barrel ends, posts and rails at the back | 5.4 x 2.8 x 5.2 | 5.4 x 2.8 x 5.2 | 3432 (rack 616, barrels-upper 1408, barrels-lower 1408) | 2 Box (one per tier, barrels filled) |
| `env-crown-prop-bench` | Bank | long seat side, leg pairs at -X and +X | 6.4 x 1.9 x 2.1 | 6.4 x 1.9 x 2.1 | 352 | Box top + 4 Box legs |
| `env-crown-prop-oven` | Ofen (Backofen) | arched opening with the voussoir ring above the low lower alcove, chimney at the back | 7 x 5 x 6.4 | 6.96 x 4.96 x 6.4 | 4397 (stone 616, stone-dome 1165, fire 2600, fire-glow 16) | 3 Box (base, dome, chimney); no collision for fire (upper flames, embers of the lower alcove) and fire-glow (plane behind the upper flames) |
| `env-crown-prop-workbench` | Werkbank (Schmied) | long side with the shelf rail and the toolbox on the floor, anvil at -X, tongs at the back right | 7 x 3.9 x 4.85 | 7 x 3.94 x 4.85 | 1168 | Box top, 4 Box legs, Box anvil (foot, waist and face; horn and heel not boxed) |
| `env-crown-prop-tool-set` | Werkzeug-Set (Variante) | broad side, D-grip spade at -X and U-grip shovel at +X, upright on their blades | 3.2 x 0.4 x 5.8 | 3.33 x 0.4 x 5.8 | 968 | 2 thin Box (one per tool) |
| `env-crown-prop-bucket` | Eimer | round bucket, ear staves at -X and +X, no functional front | 2.4 x 2.4 x 2.45 | 2.43 x 2.43 x 2.44 | 664 | 12-gon Hull |

Refined 2026-12-28 (building agent): oven (embers with depth in the lower alcove, in the vertex-coloured mesh `fire`, instead of a flat yellow plane in `fire-glow`), workbench (anvil with tapered horn, heel, waist and dark splayed foot) and tool set (rounded D-grip and U-grip, steel sockets, no black patches). I opened the front, side, rear and three-quarter render and the compare image of each after the last geometry change. No second human review; remaining differences to the sheet are in the sidecar notes.

## The four village props

Added 2026-12-28 from single drawings of the row "Stadt-Dekoration & Kleinteile". Uploaded and placed 2026-12-28 (see Placement); decoration only (the notice board has no quest function although the sheet labels it "Quest"). The shop sign ("Ladenschild (Variante)") is drawn free-standing on two posts, not wall-bracketed, so it was built. Sizes in studs, front -Y, pivot in the middle of the footprint on the floor.

| Id | Sheet drawing | Front (-Y) | Target w x d x h (studs) | Built w x d x h | Triangles | Collision |
| --- | --- | --- | --- | --- | --- | --- |
| `env-crown-prop-signpost` | Wegweiser (Schild) | board side, arrow pointing to +X | 3.9 x 0.87 x 6.4 | 3.9 x 0.87 x 6.4 | 288 | Box post, Box boards |
| `env-crown-prop-shop-sign` | Ladenschild (Variante) | sign side with the relief beer mug | 5 x 0.8 x 5.3 | 5.0 x 0.804 x 5.3 | 1072 | 2 Box posts, Box board |
| `env-crown-prop-notice-board` | Anschlagtafel (Quest) | board side with the eight notes | 6.3 x 0.9 x 5 | 6.138 x 0.9 x 4.962 | 1280 | 2 Box posts, Box board |
| `env-crown-prop-hay-bales` | Heuballen | long side of the two-layer stack, two large bales below and two smaller ones on top | 5.7 x 3.6 x 3.4 | 5.7 x 3.6 x 3.4 | 1472 | 2 Box (one per layer) |

Reshaped 2026-12-28 (building agent): the hay bales follow the sheet drawing now (two layers of bright yellow blocks, bindings as grooves in the same hue) instead of a pyramid with twine bands. I opened the front, side, rear and three-quarter render and the compare image after the last geometry change. No second human review; remaining differences to the sheet are in the sidecar notes.

Overlap with older assets. Nothing is removed or replaced; the older ones stay valid until the owner decides:

| New | Older asset | Difference |
| --- | --- | --- |
| signpost | `ENV-109` (Greenvale signpost with three arms, 6.8 x 5.7 x 10.1) | larger Greenvale kit piece with three arms; the new one is a small two-board post in the Crown style |
| shop-sign | `env-townkit-sign-hanging` (hanging tavern sign on an oak bracket, wall plane at y = 0) | that one is wall-mounted on a bracket; the new one is a free-standing frame with a relief mug |
| hay-bales | `env-woodhouse-hay-bale` (3.7 x 2.2 x 2.0) and `env-woodhouse-hay-bales` (five bales with loose straw) | poor-farm kit, textured, other proportions; the new one is a compact toy-style stack of four bright yellow bales in two layers |

## Market table, rope, wall lantern and banner

Added 2026-12-28 from single drawings of the rows "Markt & Handel" (market table) and "Stadt-Dekoration & Kleinteile" (rope, wall lantern, banner). Uploaded and placed 2026-12-28 (see Placement). Sizes in studs, front -Y.

| Id | Sheet drawing | Front (-Y) | Target w x d x h (studs) | Built w x d x h | Triangles | Collision |
| --- | --- | --- | --- | --- | --- | --- |
| `env-crown-prop-market-table` | Tisch (Markt) | long side, pointed cloth end left of the middle | 6 x 3.7 x 2.55 | 6 x 3.68 x 2.55 | 558 (market-table 396, cloth 162) | Box top + 4 Box legs |
| `env-crown-prop-rope` | Seil | cut outer rope end from the right, no functional front | 2.9 x 2.9 x 1.2 | 2.811 x 2.839 x 1.194 | 2764 (rope-coil 2282, rope-end 482) | 12-gon Hull (hole filled) |
| `env-crown-prop-wall-lantern` | Wandlaterne (gebogen) | arm with the lantern away from the wall | 1.55 x 3.8 x 4.4 | 1.54 x 3.75 x 4.4 | 1904 (wall-lantern 1896, lantern-glow 8) | 3 Box (post, arm, lantern) |
| `env-crown-prop-banner` | Banner (Crownguard) | cloth side with the lion head, wall batten at -X | 5.5 x 0.9 x 6.5 | 5.52 x 0.885 x 6.495 | 1202 (banner 644, banner-cloth 558) | 1 thin Box |

Pivot of wall props: `PIVOTS` in `crown_props_defs.py` names the props whose pivot is not the middle of the footprint; `pivot(name)` writes the text into the spec and `--check` compares it. Wall lantern and banner: back face on the wall (y = 0, glTF min z = 0), x = 0 in the middle, z = 0 at the lowest point, so the pivot is set on the wall surface at the height of the lowest point. Their builders return `waive` ("origin off ground centre"), which `build()` passes on as `eldoria_waive` for the asset check; only the wall lantern needs it (its centre is more than 0.25 m from the pivot). The test checks both pivots in the exported GLB when it is on disk.

The wall lantern has two meshes: `wall-lantern` (wood, metal and the orange rims of the panes, vertex colours) and `lantern-glow` (only the Neon core of each pane). The asset has no light source; the placed wall lantern is dressed with a place-only light (see Placement). The banner cloth is rigid.

Review 2026-12-28 (building agent): I opened the front, side, rear and three-quarter render and the compare image of each after its last geometry change. No second human review; remaining differences to the sheet are in the sidecar notes.

Overlap with older assets. Nothing is removed or replaced; the older ones stay valid until the owner decides:

| New | Older asset | Difference |
| --- | --- | --- |
| market-table | `env-crown-prop-table` (6 x 4 x 2.8, uploaded) | interior table with a thin top and no cloth; the new one has a thick top and a cloth runner |
| market-table | `env-surprise-hum-tavern-table` (round pedestal table with stools) | inn dining set; the new one is a plain rectangular table |
| wall-lantern | `env-crown-prop-street-lantern` (2.1 x 2.1 x 10, uploaded) | stands on its own post; the new one hangs on a wall |
| wall-lantern | wall lanterns in `env-crown-townhouse-props` | part of the house dressing mesh, small iron box; the new one is a separate prop with a curved brace |
| banner | `env-townkit-banner-wall-blue` (5.7 x 5.3 x 11.2, on an iron arm) | textured town kit, sticks out from the wall; the new one lies flat on the wall |
| banner | lion banners in `env-crown-townhouse-props`, the watchtower and the castle wall kit | parts of those kits; the new one is a separate prop with its own rod, batten and lion head |

## Placement (Vier Reiche draft)

All thirty-two props are placed, none is published. The first seven in draft v137, the five later ones in draft v141, the last twenty in draft v161 (below).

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

No visible furniture stood in the house before; nothing was removed. In the place: MeshPart.Color white, fire-glow Neon orange (255,140,40) (v137; changed in v141, see below). Collision is hand-set invisible stand-in Parts, not the spec collision proxies. Checked on screenshots of a Studio playtest; there is no walk test in Vier Reiche.

Fireplace, changed in draft v141: the static PointLight `HearthLight` (colour 255,170,90, range 26, brightness 1.6; these old values are stale) was removed and the fire-glow mesh is now dark SmoothPlastic rgb(90,35,15). The invisible part `village_muehlfurt.Fx.FireAnchor_S_village_muehlfurt_b32`, tagged `EldoriaFx`, uses the existing fire kit (docs/FX-KIT.md); a playtest showed flames, embers and a flickering light.

### The five later props (draft v141)

Placed 2026-12-27 in the same place, draft version 141, not published: models p074..p078 in `village_muehlfurt.Props`, outdoors near the town house `b32_env-crown-townhouse`, same Studio frame as above, yaw 0 for all. Uploaded 2026-12-27, moderation Approved. Collision is hand-set invisible stand-in Parts in a `Collision` folder, not the spec collision proxies. Checked on screenshots: a Studio playtest for handcart, lantern, goods crate and sack; the crate stack from the Studio edit view (moved after the playtest). No walk test in Vier Reiche. No loot or container count was taken for these five.

| Prop | Model id | Placed as | Position (x, z) |
| --- | --- | --- | --- |
| handcart | 91278565464695 | p074 | (-10, 40) |
| street lantern | 114990229756773 | p075 | (6, 38) |
| crate stack | 101009175764765 | p076 | (-33, 23) |
| goods crate | 115955219263191 | p077 | (-15, 30) |
| grain sack | 70392320597886 | p078 | (-14, 19) |

Lantern p075 is place-only dressing (the asset still has no light source): glow mesh Neon rgb(255,160,50) with transparency 0.45, a small ball part Neon rgb(255,235,170) and a PointLight on it (colour 255,175,90, range 18, brightness 1.3).

Loot (first seven): `HouseContainers` skips spots under CanCollide parts and its seed is random per start. All non-door, non-window `EldoriaOpenable` instances game-wide were counted: 187 in one start without the props and 187 in one start with them; b32 had none of them in both starts. That is inconclusive (one start each): effect on b32 loot untested.

### The last twenty props (draft v161)

Uploaded 2026-12-28 by the owner account 12232298137 with the owner's yes (all moderation Approved; ids in assets/catalog/roblox-model-ids-crown.md). They were checked in a blank local test place first (sizes match the specs; MeshPart.Color must be set white), then placed 2026-12-28 in the same place (76842038277632), draft version 161, not published: models p079..p098 in `village_muehlfurt.Props`, at and in the town house `b32_env-crown-townhouse`. Positions are house-local Studio coordinates relative to the pivot of the town house (door side +Z, same frame as above), in studs; yaw in degrees. Collision is invisible anchored stand-in Parts in a `Collision` folder (not the spec collision proxies): Box = a box, post = a post, thin = a thin board; none = no collision (wall props). Checked on screenshots from the Studio edit view; no walk test in Vier Reiche. No approval of the design is recorded.

| Prop | Model id | Placed as | Position (x, z) | Yaw | Collision |
| --- | --- | --- | --- | --- | --- |
| shelf | 91637303201644 | p079 | (-10, -15.2) | 180 | Box |
| bookcase | 93203728274180 | p080 | (-5, -15.1) | 180 | Box |
| barrel rack | 128970423981262 | p081 | (13.5, -10) | 90 | Box |
| bench | 140408527497165 | p082 | (13.9, -2.5) | 90 | Box |
| oven (indoors, wing end wall) | 120299067839936 | p083 | (-36.4, 12.5) | 270 | Box |
| workbench | 127058968216312 | p084 | (-22, 0) | 180 | Box |
| tool set (on a wall) | 81902581686095 | p085 | (-28.5, -1.8) | 180 | none |
| bucket | 125709106580775 | p086 | (-2.5, -13) | 180 | Box |
| signpost | 93009385832670 | p087 | (-1, 36) | 180 | post |
| shop sign | 97631960628216 | p088 | (-15.5, 37) | 0 | thin |
| notice board | 101742378230898 | p089 | (20, 40) | 0 | thin |
| hay bales | 108794627691496 | p090 | (21, 15) | 180 | Box |
| market table | 91302648990062 | p091 | (-43, 7) | 90 | Box |
| rope | 104323577613906 | p092 | (8.5, 28) | 180 | Box |
| wall lantern (bottom 6 above the floor) | 125392120468955 | p093 | (17.9, -8) | 270 | none |
| banner (main front wall, bottom 5) | 130353706558051 | p094 | (-13, 18.15) | 180 | none |
| pennant | 83181466708703 | p095 | (21, 22) | 180 | post |
| bunting (wing front wall, bottom 7.7) | 115626928955955 | p096 | (-28, 19.2) | 180 | none |
| stall cover (two front posts only) | 83831715204342 | p097 | (-43, 7) | 90 | posts only |
| stall sides | 97733162388231 | p098 | (-43, 30) | 180 | Box |

Draft v163 (not published) nudged two props so they no longer clip into the eave or post: banner p094 z 17.5 to 18.15, bunting p096 z 17.6 to 19.2 and bottom 9 to 7.7 (x and yaw unchanged; checked on Studio edit-view screenshots).

Lighting and effects (place dressing, not part of the assets): the wall lantern p093 has its glow mesh Neon rgb(255,160,50) with transparency 0.45, a ball core Neon rgb(255,235,170) and a PointLight (colour 255,175,90, range 18, brightness 1.3). The oven p083 has its fire-glow mesh as dark SmoothPlastic rgb(90,35,15) and an invisible Fx part `FireAnchor_S_village_muehlfurt_oven` tagged `EldoriaFx` (existing fire kit, docs/FX-KIT.md); its flames were not seen running.

Loot and containers: one Studio playtest start logged "[Eldoria] House containers: 150 in 101 houses (8 guarded, 0 unreadable), 302 furnishings, seed 836037494". There were 6 containers/furnishings near b32, and one wall-hung "tools" furnishing overlaps the bounding box of the barrel rack slightly. The seed is random per start and this is one start only, so the effect of the twenty props on house loot is inconclusive (untested).

## Review

Renders (front, side, rear, three-quarter, a compare image per item with the sheet crop on the left, and `overview.png`) are written outside the repo, to
`Documents/EldoriaBackup/crown-props-review/`. All renders (four standard views and compare images) use one neutral light rig (white ambient, key and fill sun, Standard view transform, no look, exposure 0), calibrated so that an unoccluded face looking into the key light with tint 1 renders about its palette value; compare images use a camera elevation, azimuth and 85 mm lens matched to each sheet drawing and a dark navy background.
Review record 2026-12-27 (building agent Claude, final pass). All seven props were rebuilt, prepared (`assets prepare`) and re-rendered with the preview script, and I opened the front, side, rear and three-quarter render and the compare image (sheet crop left, render right) of every prop. Earlier records in this file and in the sidecars that claimed views or compare images were opened (2026-12-26 and the earlier 2026-12-27 rounds, some listed only a subset of views) are superseded and corrected by this one; their change lists (rounder shapes, palette, arched bed head, striped canopy, voussoir arch, flames in separate meshes) still describe the geometry. Changes in this pass: fireplace 8.4 x 4 x 7.2 wide and low with one row of flat slabs each for base and mantel, a lower chimney, a taller arch opening and larger flames (only in `fire`/`fire-glow`); stall canopy lower and shallower (height target 7.8); table top half as thick with legs and aprons up to z 2.4; chair slimmer (legs 0.42 wide, seat 0.5); barrel with narrow hoops and a shallow lid in a lighter wood tone with plank seams; bed with higher mattress and blanket hanging clear of the rails; well with a crown-shaped bright golden bucket. No second human review yet; the props were uploaded and placed in the Vier Reiche draft on 2026-12-27 (see the status above and Placement); the spec collision proxies are untested.

Remaining differences to the sheet (current state): flat shading with chamfers instead of painted soft shapes and no wood grain on any prop; fireplace flames are faceted red tongues instead of a soft fire, its blocks are larger than the sheet's and have no per-block colour noise; the bed has no blanket folds and a flat-faced head board; the chair legs are 0.175 of the chair width (sheet about 0.14); table legs and aprons are chunkier than the sheet's; barrel staves are facets with tint seams, its hoops are narrower than the sheet's, and the lid is only visible from above; the stall had a black patch at the left end of the valance (coplanar end caps), fixed by insetting the valance 0.05 studs at both ends; it still has boxy posts and a straight flat canopy; the well bucket is small and reads a duller gold in the roof shade, roof tiles are plain slabs; the uploaded assets were checked in a blank Studio place (size, import colour, front, stand-in collision walk test) and on screenshots of a playtest in the Vier Reiche draft (no walk test there); spec collision proxies untested.

Review record of the five later props, 2026-12-27 (building agent, second round): handcart, street lantern, crate stack and grain sack were rebuilt after a comparison with the sheet, prepared (`assets prepare`) and re-rendered; I opened the front, side, rear and three-quarter render of each of these four and the overview with the sheet crop beside a render at the sheet angle (`overview-new-five.png`, same private folder). The goods crate is unchanged since the first round. Changes in the second round: handcart with a longer, narrower bed (5.5 long, side walls 1.93 high at the post tops, 3 wide), a shorter and thicker drawbar, front posts leaning towards the drawbar and the bed underside above the wheel centre; sack squat and widest in the lower half (height 2.2 instead of 2.8) with longer foot corners; lantern head and foot wider; front crate of the stack larger and further forward. Fixed in the first round: light showing through the plank gaps of the handcart, a hovering top crate, yellowish wood, fruit covering the whole crate rim. The preview shows the lantern glass at emission strength 1 so that its own colour is visible. No second human review of the second round. They were uploaded and placed afterwards (see Placement) and checked on screenshots only.

Remaining differences of the five to the sheet: flat colours with chamfers, no wood grain, no painted edge highlights; the handcart boards show a hard dark seam instead of grain, its front posts are a little heavier than drawn and there are no bolts (the wheel is about 1.75 times the side wall height, chosen so that it looks as large as in the drawing); the sack has softer and fewer folds under the neck and a thicker, smoother rim; the lantern glass is one flat colour without the bright core and halo and its post is plainer; in the crate stack all four crates have braces on every visible side and the piece behind, unclear in the drawing, is read as a narrow crate; the fruits are plain spheres without leaves or stalks.

Budget: at most 3000 triangles per mesh, at most 6000 per prop and at most 4 meshes per prop; the spec `maxTriangles` is set to 6000 after `gv_lib.finalize` (both asserted by `tests/crown-props.test.mjs`).

## Pennant, bunting, stall cover and stall sides

Added 2026-12-28 from the sheet drawings "Fahne (Variante)", "Wimpelkette (Fest)" (row "Stadt-Dekoration & Kleinteile"), "Dach (Plane)" and "Seitenteile (Plane)" (row "Markt & Handel"). Uploaded and placed 2026-12-28 (see Placement). Front -Y. The sheet and its crops stay private (outside the repository).

| Id | Sheet drawing | Pivot | Target w x d x h (studs) | Triangles | Collision |
| --- | --- | --- | --- | --- | --- |
| `env-crown-prop-pennant` | Fahne (Variante): upright pole with a ball finial, blue pointed pennant with gold rim and a small lion head | pole foot on the floor (x = y = 0, z = 0); pennant points to +X | 6.45 x 0.98 x 6.98 | 689 (pole 476, cloth 213) | 2 Box (pole, flag) |
| `env-crown-prop-bunting` | Wimpelkette (Fest): sagging string, five pennants blue/yellow/blue/yellow/blue | middle of the line between the two end hooks (z = 0 at the hooks); everything hangs below, lowest point about -4.7 | 11.4 x 0.38 x 4.8 | 852 (string 812, flags 40) | 1 thin Box |
| `env-crown-prop-stall-cover` | Dach (Plane): red/white striped cloth, scalloped front edge, two front posts with a brace each (mesh `posts`) | cloth: market stall pivot (x = y = 0, z = 0 stall floor), floats at z 5.14 to 7.77; `posts` stand at the stall front post places (x +-4.2, y -2.3) and reach z = 0 | 10 x 5.92 x 7.77 | 916 (cloth 740, posts 176) | 1 Hull (outline of the stall awning hull), 2 Box (posts) |
| `env-crown-prop-stall-sides` | Seitenteile (Plane): freestanding A-frame wooden rack with a cream cloth draped over a round rail, small dark item on top | middle of the footprint on the floor (z = 0 lowest point); not stall-fitted | 7 x 5.06 x 5.29 | 724 (rack 604, cloth 120) | 1 Box |

Pivots: `PIVOTS` in `crown_props_defs.py` holds `POLE_PIVOT`, `HANG_PIVOT` and `STALL_PIVOT` (only the stall cover cloth; the stall sides rack uses the default floor pivot); the builders waive "origin off ground centre" (pennant) or "min Z" (bunting) for the asset check. The tests check the exported GLB bounds per pivot (pennant, bunting, stall cover cloth and posts, stall sides rack) when it is on disk; the preview ground plane is lowered to the lowest point for hanging props. The cover keeps the sheet's posts as a separate mesh `posts` (omit it, and its two post collision Boxes, when the cloth is used on the market stall, which has its own posts). Deviation from the sheet: the sheet drawing of the cover shows a single-slope roof; the kept cloth has the stall's two-slope roof.

Fit to the market stall (`env-crown-prop-market-stall`, loaded read-only by `crown_props_preview.py --with-stall`, never saved; the stall and `make_market_stall` are unchanged). The cover cloth uses the same `_awning_z` surface as the stall awning and replaces its `awning` mesh (the fit hides the cover's own `posts`). Measured: cloth underside at the post faces is 0.041 (front posts, post top z 5.814) and 0.005 (back posts, post top z 6.550) above the post tops, the same as the stall's own awning; cloth bbox x -5..5, y -3.02..2.90, z 5.14..7.77, identical to the stall awning (the scalloped edge now has the stall valance's depth). The stall sides rack is no longer fitted to the stall. `stall-cover-withstall-*.png` shows the cloth on the stall.

Review 2026-12-28 (building agent, first pass, superseded for cover and sides by the rework below; the claim that the building agent opened all four views and the compare image of pennant and bunting is replaced by the record below): No second human review; differences to the sheet are in the sidecar notes.

Rework and review truth, 2026-12-28. Stall sides rebuilt as a freestanding A-frame rack with a draped cloth (floor pivot, no longer stall-fitted) and stall cover given a scalloped front edge and the two front posts and braces (mesh `posts`) as drawn on the sheet. For these two only the new renders count: the stall rework agent opened the front, side, rear and three-quarter renders and the compare image of both after the last geometry change, and the cover's with-stall render; no defect found. Pennant and bunting are unchanged in this pass: the orchestrating session opened the bunting front, side and rear and the pennant front, side and compare renders of the current models; the stall rework agent opened the pennant rear and three-quarter and the bunting three-quarter and compare renders. Nobody opened the other views of those two. No human review.

| New | Older asset | Difference |
| --- | --- | --- |
| bunting | `env-townkit-bunting` (16.1 x 0.2 x 4, rope of 7 pennants between two houses) | textured town kit, longer and with seven pennants; the new one is an 11.4 stud flat-colour garland with five pennants and gold end hooks |
| pennant | `env-crown-prop-banner` (wall banner) | the banner lies on a wall; the pennant stands on a free pole |
| stall-cover | blue/white `awning` mesh of `env-crown-prop-market-stall` (uploaded) | same two-slope cloth and scalloped edge, red/white; plus the sheet's front posts and braces in the separate mesh `posts`; the stall is unchanged |
| stall-sides | none | freestanding drying/display rack with a draped cloth |

