# Toy dwarf landscape kit (`env-toydwarf-*`)

Status 2026-12-29: 43 modules (12 pilot, 19 in wave 2, 12 in wave 3), built and validated in Blender. The first 31 are in an uploaded bundle that is not placed yet (see `docs/TOY-DWARF-ROBLOX.md`); **of the 12 modules of wave 3, seven are uploaded in bundle 2 (statue-guardian, pillar-base, pillar-shaft, pillar-capital, rockwall-a, rockwall-b, rock-door-frame) and five in bundle 3 (brazier, face-relief, lamp-post, parapet-straight, parapet-corner). Bundles 2 and 3 were only placed in local test places; the five modules of bundle 3 have no collision in Roblox and are not walk-tested.** Renders were reviewed only by the agent that built the kit; the owner review is open.

Modular mountain-fortress landscape for the dwarf realm in the blocky toy style of the `env-toy-*` nature kit: lavender-grey granite with chamfered stones, living rock between dressed masonry, gold rune bands, navy hammer banners, amber lanterns, snow. The private concept sheets were looked at only; nothing from them is in the repository.

## Files

| What | Where |
|---|---|
| Generator | `tools/gen/toy_dwarf_landscape.py` (`-- [--only id,id] [--list] [--json-only]`) |
| Coloured previews and sample scene | `tools/gen/toy_dwarf_landscape_render.py` (output outside the repository) |
| Per asset | `assets/source/<id>.blend`, `assets/specs/<id>.json`, `assets/catalog/models/<id>.json` |
| Test | `tests/toy-dwarf-landscape.test.mjs` |

## Modules

One unit is one stud, z up, front = -Y, pivot at the bottom centre of the footprint. Sizes, triangles, collision proxies and light positions are in the specs.

| Id `env-toydwarf-...` | Fit | Use |
|---|---|---|
| `cliff-wall-a` | 32 wide, 16 high, 16 deep | straight cliff, masonry broken by living rock |
| `cliff-wall-b` | 32 wide, 16 high, 16 deep | straight cliff, mostly living rock, small carved facade, thick snow |
| `cliff-wall-c` | 16 wide, 16 high, 16 deep | straight cliff for 16 stud gaps, buttress with banner |
| `cliff-window`, `cliff-rune` | 16 wide, 16 high, 16 deep | lit double window; glowing rune tablet |
| `cliff-corner-in` | 16 x 16, 16 high | inner corner, open faces -Y and -X, diagonal pillar with rune panel and lantern |
| `cliff-end-l`, `cliff-end-r` | 16 wide, 16 high, 16 deep | left and right end of a row, one joining side each |
| `cliff-mine-gate` | 32 wide, 32 high (two levels), 16 deep | mine portal, passage 12 x 11, 13.2 between the posts, gauge 4 |
| `cliff-corner-out` | 16 x 16, 16 high | outer corner, open faces -Y and +X |
| `cliff-cap-snow` | 16 x 16 cell, about 2 high | snow on the flat top of any cliff piece |
| `cliff-hall-gate` | 32 wide, 32 high, 16 deep | fortress gate, arch opening 14 wide and 18 high, closed double doors as separate meshes |
| `viaduct-span` | 32 long, deck 16 wide at z 16 | arch, 26 clear, parapets 3 high |
| `viaduct-pier` | 16 long, same deck | solid pier with banners, between spans or at a cliff edge |
| `viaduct-end` | 2 long, same deck | abutment between the last viaduct piece and a cliff top edge |
| `stairs-landing` | 16 x 16, top at z 16 | landing, open at -Y and +X, parapets on the other sides |
| `stairs-carved` | 16 wide, rise 16, run 32 | 16 steps from one level to the next |
| `rail-straight` | 16 long along y, gauge 4 | mine track, rail top at z 1.1 |
| `rail-curve` | 16 x 16 cell, radius 8 | quarter turn from -Y to +X |
| `crane` | free | mine crane, jib to -Y, crate on the hook |
| `ore-cart` | gauge 4, along y | stands on the rail: place it at rail z + 1.1 |
| `ore-crystal-blue` | free | crystal cluster, small ones glow |
| `ore-crystal-amber` | free | large golden cluster, small ones glow |
| `ore-iron`, `ore-gold` | free | granite with ore |
| `tile-paving` | 8 x 8 x 0.5 | paving on the 8-stud grid |
| `tile-rock`, `tile-snow` | 8 x 8 x 0.5 | rough rock and snow ground, edges at 0.5, any rotation |
| `snow-mound` | free | snow heap |
| `rock-snow-small`, `rock-snow-large` | free | granite with a snow blanket |
| `rockwall-a` | 32 wide, 16 high, 16 deep | plain rock without masonry, snowy ledge |
| `rockwall-b` | 16 wide, 16 high, 16 deep | plain rock with a dark cleft and icicles |
| `rock-door-frame` | 16 wide, 32 high (two levels), 16 deep | door in the rock, opening 10 wide and 14 high through the full depth, no door leaf |
| `face-relief` | 32 wide, 32 high (two levels), 16 deep | carved dwarf face, cut into the wall |
| `statue-guardian` | plinth 16 x 16, 48 high (three levels) | guardian with war hammer and shield |
| `pillar-base`, `pillar-shaft`, `pillar-capital` | 4, 8 and 4 high; foot and slab 12 x 12, shaft 8 x 8 | hall pillar |
| `parapet-straight` | 16 long, 3 high | breast wall on a cliff top edge |
| `parapet-corner` | 16 x 16 cell, 3 high, post 4.4 | the same round an outer corner |
| `brazier` | free, foot 5 x 5 | fire bowl |
| `lamp-post` | free, foot 4 x 4 | stone post with lantern; also the post of an inner parapet corner |

## Fit rules

- Cliff level and grid are 16 studs. The back of a cliff piece is flat at y = +8, its top is flat, so levels stack.
- **Shared seam:** every joining side face of a cliff piece has exactly the vertices of `SEAM` in the generator; the field inside is recessed. Any two pieces chain without gap or step. The generator refuses a piece that differs, and the test repeats the check from the specs.
- `cliff-hall-gate` and `cliff-mine-gate` are two levels high and carry the seam on both. Put two stacked pieces beside them.
- A row to the right ends with `cliff-corner-out` unturned; the next wall is turned by +90 degrees and stands 24 studs behind the corner. A row to the left ends with the same corner turned by -90 degrees.
- `cliff-corner-in`: the row to the left ends at it; the second wall comes forward, turned by -90 degrees, 24 studs in front of the corner (for a 32 stud wall).
- `cliff-end-l` joins at its right side, `cliff-end-r` at its left side. A turned right end is not a left end, because rotation does not mirror the seam.
- Snow caps chain at exactly x = -8 and +8. A snow lip hangs up to one stud beyond both ends; in a row the next cap and cliff piece hide it (checked on the mesh by the generator, from the spec by the test).
- Two snow caps cover one wall. On an outer corner lay two caps, the second turned by 90 degrees (-90 on an inner corner) and 0.12 higher, so both open faces get an overhang.
- `viaduct-span` and `viaduct-pier` share the end section `VIADUCT_END` and chain in any order along x. The deck is level with one cliff level: the gorge floor is z = 0, the court is z = 16.
- `viaduct-end` closes the 2 studs between the viaduct cell (y = -8 in front of a cliff) and the cliff top edge (y = -6, z = 16). For a cliff piece at (x, y, z) put it at (x, y - 7, z), turned by +90 degrees. Leave out the snow cap on the cells behind the bridge head.
- Track pieces share `RAIL_END` at their ends; eight pieces close a loop (tested).
- `stairs-landing`: the flight arrives at y = -8, so the stairs centre stands 24 studs in front of the landing centre.
- `stairs-carved` ends flush at y = +16, z = 16. Walk on the ramp proxy, not on the visual steps.
- Lay paving tops flush with a cliff top by sinking the tile 0.45 to 0.5.
- `rock-door-frame` and `face-relief` are two levels high like the gates: put two stacked pieces beside them. The door needs two levels because an opening 14 high would leave a lintel of only 2 studs in one level.
- **Hall pillar:** base, n shafts and capital share the section `PILLAR_END` and are 8 n + 8 high: 2 shafts give 24, 3 give 32, 5 give 48, 6 give 56, 8 give 72, 9 give 80. Do not scale the shaft to other heights.
- **Parapets** have their pivot in the centre of the cliff cell, not of the wall: same x, y and turn as the cliff piece, z + 16. The outer face lies on the cliff top edge (y = -6), the wall is 1.3 thick, the coping alternates 3.0 and 2.7 high as on the viaduct. No crenellations.
- `parapet-corner` stands on `cliff-corner-out`; the next parapet is turned by +90 degrees and stands 16 studs behind. At the left end of a row turn the corner by -90 degrees. On `cliff-corner-in` two parapets leave a gap of 2 x 2 studs: put `lamp-post` at (-6, -6, 16) of that cell, its foot fills the gap and is as high as the parapet.
- **Parapet or snow cap, never both on one cell:** the cap is thick enough to bury the wall and its front lip would hang out in front of it. The parapets carry their own snow. Beside a capped cell the side lip of the cap overlaps the end of the parapet by up to one stud.
- `statue-guardian`: shoulders and hammer reach about 4.5 to 5.7 studs beyond the plinth at both sides, from z 20 upwards. Keep the neighbouring cell free at that height. The hammer is always in the same hand; a mirrored partner does not exist.
- `*_Neon` meshes need the Neon material and the lights listed under `lights` in the spec; both are set in Studio.

## Doors of the hall gate

- Closed is the default. The leaves are the meshes `..._door-l` and `..._door-r`; pivots, axis and swing direction are in the spec under `fit.doors`. They open inwards by 90 degrees and then leave the full 14 studs.
- `COL doors` blocks the closed gate. Remove it, or switch it off while the doors are open.
- The generator turns the real leaves against the real gate mesh in steps of 2 degrees. The test repeats it with the stand-in bodies in the spec, and the generator refuses a gate whose stone near the doors is not covered by them.

## Mine gate and the mountains kit

The port numbers are copied from `tools/gen/robelior_volcano_kit.py` on the branch `feat/robelior-mountains`: tunnel port 16 x 16, floor at z = 2 in the tunnel piece, passage 12 x 11, 13.2 between the posts, gauge 4. Put a tunnel piece behind the gate at this level - 2. Its rail top is about 0.45 above the floor, ours 1.1; do not mix both tracks in one line, or ramp 0.65 studs. The two kits have not been put together yet.

## Successors of the old dwarf kits

The textured kits `env-dwarfkit-*` and `env-dwarfhouse-*` **were uploaded and approved** (bundles `eldoria-kit-dwarf-1` and `eldoria-kit-dwarfhouse-1` in `assets/catalog/roblox-kit-bundle-ids.md`; the status lines of `docs/DWARF-KIT.md` and `docs/DWARF-HOUSE-KIT.md` are out of date on this). `tools/studio/vr_dwarfcity.luau` and `tools/studio/vr_dwarfhalls.luau` place them by name. "Successor model built" therefore means only that a toy-style model exists: **nothing is swapped in the game**, sizes and pivots differ, and the old sources and records stay.

"Sibling session" = the peaks session that owns towers, battlements, the crown gable, the rock flanks and the peaks.

| Old id | State | Successor `env-toydwarf-...` |
|---|---|---|
| `env-dwarfkit-battlement-ledge` | sibling session | |
| `env-dwarfkit-brazier` | successor model built | `brazier` |
| `env-dwarfkit-bridge-segment` | successor model built | `viaduct-span`, `viaduct-pier`, `viaduct-end` |
| `env-dwarfkit-buttress` | successor model built | `cliff-wall-c` (buttress is part of the wall) |
| `env-dwarfkit-crown-gable` | sibling session | |
| `env-dwarfkit-door-leaf` | successor model built | door meshes of `cliff-hall-gate`, smaller |
| `env-dwarfkit-face-relief` | successor model built | `face-relief` |
| `env-dwarfkit-floor-slab` | successor model built | `tile-paving` |
| `env-dwarfkit-gate-portal` | successor model built | `cliff-hall-gate`, smaller |
| `env-dwarfkit-lamp-post` | successor model built | `lamp-post` |
| `env-dwarfkit-niche` | no successor yet | |
| `env-dwarfkit-parapet` | successor model built | `parapet-straight` |
| `env-dwarfkit-pillar-base` | successor model built | `pillar-base` |
| `env-dwarfkit-pillar-capital` | successor model built | `pillar-capital` |
| `env-dwarfkit-pillar-shaft` | successor model built | `pillar-shaft` |
| `env-dwarfkit-rock-brow` | sibling session | |
| `env-dwarfkit-rock-flank-a` | sibling session | |
| `env-dwarfkit-rock-flank-b` | sibling session | |
| `env-dwarfkit-rock-postern` | sibling session | |
| `env-dwarfkit-rock-shoulder` | sibling session | |
| `env-dwarfkit-rock-talus` | sibling session | |
| `env-dwarfkit-stairs` | successor model built | `stairs-carved`, `stairs-landing` |
| `env-dwarfkit-statue-warrior` | successor model built | `statue-guardian` |
| `env-dwarfkit-terrace-corner` | successor model built | `cliff-corner-out` with `parapet-corner` |
| `env-dwarfkit-terrace-wall` | successor model built | `cliff-wall-a`, `-b`, `-c` with `parapet-straight` |
| `env-dwarfkit-turret` | sibling session | |
| `env-dwarfkit-wall-panel` | successor model built | `cliff-wall-a`, `-b`, `-c` |
| `env-dwarfkit-window-tier` | successor model built | `cliff-window` |
| `env-dwarfhouse-craft-portal` | no successor yet | |
| `env-dwarfhouse-door-leaf` | no successor yet | |
| `env-dwarfhouse-gallery-ledge` | no successor yet | |
| `env-dwarfhouse-house-facade-court` | no successor yet | |
| `env-dwarfhouse-house-facade-nave` | no successor yet | |
| `env-dwarfhouse-house-tier2-court` | no successor yet | |
| `env-dwarfhouse-house-tier2-nave` | no successor yet | |
| `env-dwarfhouse-house-tier3` | no successor yet | |
| `env-dwarfhouse-rock-outcrop` | successor model built | `rock-snow-large` (no own module, see below) |
| `env-dwarfhouse-rockwall-a` | successor model built | `rockwall-a` |
| `env-dwarfhouse-rockwall-b` | successor model built | `rockwall-b` |
| `env-dwarfhouse-rockwall-c` | successor model built | `rockwall-a`, `rockwall-b` |
| `env-dwarfhouse-rockwall-calm` | no successor yet | the new rock walls stand out too far beside a narrow stair |
| `env-dwarfhouse-rockwall-door-frame` | successor model built | `rock-door-frame` |
| `env-dwarfhouse-stair-run` | no successor yet | `stairs-carved` is a broad flight, not a narrow wall stair |
| `env-dwarfhouse-terrace-parapet` | successor model built | `parapet-straight` |

## What not to build again

`rockwall-a`, `rockwall-b` and `rock-door-frame` are not a second set of natural rocks: they are fortress modules with the shared seam, a flat back and a flat top, so plain rock can stand inside a cliff row, under it and on it. The rocks of the mountains kit have no such joint, and `cliff-wall-b` always shows a facade. Use them only in cliff rows; free rocks and whole mountains still come from the other kits.

Natural caves, rocks, the waterfall and the wooden bridge come from the mountains kit (`ENV-6xx`; do not use that number range here), trees, bushes, grass and dirt from `env-toy-*`. Towers, battlements and mountain peaks are made elsewhere.

| Planned piece | Decision |
|---|---|
| `cliff-wall-low` | dropped: a lower wall cannot carry the 16 stud seam |
| `tile-cobble`, `tile-slab`, `tile-dirt` | reuse `env-toy-paving-cobble`, `env-toy-paving-stone-slab`, `env-toy-ground-dirt-path` |
| `tile-rock`, `tile-snow` | built: the nature kit has no equal tile |
| `rock-outcrop` | dropped: a free spur in front of a wall is `rock-snow-large` or `-small`, the end of a row is `cliff-end-l` or `-r`, larger masses come from the mountains kit |
| `cliff-ledge`, `terrace-edge`, `trestle` | dropped: covered by the mountains kit (`ENV-6xx`) |

 In the sample scene the rock massif, the dark tunnel behind the mine gate, peaks, water and clouds are stand-ins, not kit pieces.

## Commands

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_dwarf_landscape.py --
mise exec -- node tools/scrub-blend-paths.mjs assets/source/env-toydwarf-*.blend
mise exec -- node tools/assets.mjs prepare env-toydwarf-cliff-wall-a          # per id: export, validate, plain renders
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_dwarf_landscape_render.py --
mise exec -- node --test tests/toy-dwarf-landscape.test.mjs tests/model-catalog.test.mjs tests/blend-paths.test.mjs
```

The generator uses fixed seeds and no clock. `--json-only` rewrites specs and sidecars without touching the `.blend` files; use it only when no geometry changed. The renderer accepts `--parts`, `--overview`, `--scene`, `--hall` (second assembly: hall with pillars, statues and parapets), `--compare`, `--samples N` and `--reference "FILE|x0,y0,x1,y1"`.

## Kit library and gate scene in Studio (test place only)

- `tools/studio/vr_dwarf_kit_library.luau` builds `ServerStorage.ZwergenBaukasten`: the modules of all three bundles, the castle modules `env-toypeak-*` (`assets/catalog/roblox-model-ids-toypeak-castle.md`) and four snow ridges, sorted into folders, each with its pivot at the floor centre and its front at +Z. It names missing sources, swaps the folder only when everything worked and replaces a folder it did not create only with `replace = true`.
- `tools/studio/vr_dwarf_gate_scene.luau` builds the gate scene from that library. Without the library parapets, lamps, brazier, gate slot and castle are left out and only listed as fallbacks in the report.
- Water, fire and smoke move: the falls, the beacon and the gate fires are particle emitters, the river is Terrain water. The still flame mesh of the brazier is invisible in the library, so add particle fire wherever a brazier is placed.
- The ridges are the snow ridges ENV-706..709 of the rock session (branch `fix/rock-colour-snow`); their ids are in `assets/catalog/roblox-volcano-asset-ids.md`, their sidecars and sources only on that branch, which is not pushed yet.
- The gate rock replaces the `env-toydwarf-cliff-wall`/`-cap-snow` flanks of the gate scene: the gate rock modules ENV-710..715 (left and right cliff, two backfills, lintel, crown, summit; v3 ids and sizes in `assets/catalog/roblox-volcano-asset-ids.md`; the ids come from the upload record, the commit f2b6036f of the local, unpushed branch `feat/gate-cliffs-match` holds geometry only) are loaded with `InsertService:LoadAsset` and cached in `ServerStorage.RidgeLib`; a module that does not load becomes a box of the listed size. Six more ridge placements were added to the range. The visible gate rock has `CanCollide = false`; each placement also gets the uploaded v3 collision model at the same position, invisible and solid, or an invisible solid box of the listed size when it does not load. The lintel ENV-715 moved from z = -78 (asset-id file) to z = -90 in the scene; the summit ENV-713 stands at 15, 79, -79.
- `tools/studio/vr_dwarf_bridge_scene.luau` builds a second scene at X = 5000: the viaduct bridge with rune shrine, far gate, crag castle and two falls (`build()`, `shot()`, `restoreCamera()`, `remove()`; it uses the same library and ridges and its own terrain marker). It has no lighting of its own; use `mood()` of the gate tool. **Status:** the cc1c49e9 version built in a throwaway scratch place on 2026-12-29 (deleted afterwards) with ok=true, no errors or fallbacks; not walk-tested. The newest edit (shrine landing and six steps, parapet opening, hero yaw) was not run in Studio.
- **What was checked:** on 2026-12-29 the cc1c49e9 versions of the gate and bridge tools were built in a throwaway scratch place (deleted afterwards): ok=true, no errors or fallbacks, 17 gate collision MeshParts present, a blockcast through the tunnel z -60..-130 hit no rock. Not walk-tested; the newest edit was not run in Studio. Bundle 3, the castle modules and the ridges have no collision here; nothing is in Vier Reiche.
- **What the tests prove:** `tests/studio-tools/dwarf-kit-library.test.luau`, `dwarf-gate-scene.test.luau` and `dwarf-bridge-scene.test.luau` use stubs. They check the offsets against the bundle manifest, the fallbacks, the clean-up and that a `DwarfGateScene` or `DwarfBridgeScene` without its terrain marker is left alone. They cannot prove `LoadAsset`, its 180 degree turn, or the look.

## Limits

- The large rows still repeat when only one variant is used; mix `cliff-wall-a`, `-b`, `-c`, `-window` and `-rune`.
- `cliff-corner-in` shows only its diagonal pillar, about 2 studs wide: the fronts of the joining walls leave no more of the cell open. Tall rocks of the neighbours can cover its foot.
- `cliff-cap-snow`: a step of about 0.2 studs stays between the end section and the side lip, so that crossed caps (0.12 higher) still hide the lip. The lips have no collision. The rear edge at y = +8 is still a straight cut.
- Two crossed snow caps on `cliff-corner-out` leave a small notch at the outermost corner tip, because each cap ends straight at its cell edge there. Cover it with a small `snow-mound` or `rock-snow-small` where it is seen from close by.
- `rockwall-*`: the rocks of two neighbours are cut at the joint, so a fine upright line stays visible every 16 or 32 studs. Mix a and b and put free rocks in front of the foot.
- `rock-door-frame` has no door leaf, and its passage ends at the back of the module: whatever lies behind it has to be built.
- `statue-guardian`: nothing under the skirt but the boots; seen from straight below the figure is closed but plain.
- `tile-snow` is slightly darker than caps and mounds on purpose; in full sun the previews still show snow close to white. The Studio look is unverified.
- Collision is a list of simple proxies in the spec. No collision GLB is exported and nothing was walked in Studio.
- Light on stone next to lanterns is baked into the vertex colours and does not react to the time of day.
- Import scale, vertex colours, Neon look and lights in Studio are unverified.
