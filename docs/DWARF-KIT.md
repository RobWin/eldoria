# Dwarf kit and backdrop peaks

Status 2026-12-24: built, exported and validated locally. **Not imported, uploaded or placed in Studio.** Renders were reviewed only by the agent that built the models; owner review is open.

## What this replaces

- The Ironpeak blockout `ENV-3xx` and the landmark pieces `env-surprise-dwa-*` are superseded by `env-dwarfkit-*` for fortress architecture (facade, gate, hall pillars, bridge, statues). Do not place them in new dwarf strongholds. Their catalog records are unchanged. The small interior props of `env-surprise-dwa-*` (barrel, bunk and so on) have no replacement here and stay in use.
- The pyramid-shaped backdrop mountains are superseded by `env-peak-*`.

## Files

| What | Where |
|---|---|
| Kit generator | `tools/gen/dwarf_kit.py` (`-- [--only key,key] [--views]`) |
| Peak generator | `tools/gen/backdrop_peaks.py` (`-- [--only a,b] [--views]`) |
| Shared mesh, UV and render helpers | `tools/gen/ironpeak_mesh.py` |
| Assembled previews | `tools/gen/dwarf_assembly_preview.py` (`-- fortress\|hall\|ring [shot ...]`) into `assets/previews/dwarf-kit-assembled/` (not in Git) |

Run each with `blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python FILE -- ARGS`. For peaks use `assets.mjs export` and `validate`, not `prepare`: its preview camera clips at 1000 units.

## Modules (`env-dwarfkit-*`)

Dimensions are studs, width x depth x height. Every mesh has one material and at most 3000 triangles. Frame: x along the facade, y = d into the mountain, z up, front = -y (Roblox: x, z, -y).

| Module | Dimensions | Meshes | Tris | Pivot |
|---|---|---|---|---|
| `gate-portal` | 54.6 x 16.0 x 57.6 | 2 | 2044 | gate floor, centre of the opening, on the face of the first tier (d = 0) |
| `door-leaf` | 11.9 x 2.4 x 33.0 | 2 | 1132 | hinge edge at floor level, centre of the thickness; the leaf extends to +x |
| `wall-panel` | 22.0 x 4.9 x 57.0 | 2 | 920 | floor level, centre of the bay, on the wall face |
| `niche` | 22.0 x 10.3 x 58.0 | 2 | 446 | floor level, centre of the bay, on the wall face |
| `buttress` | 9.6 x 8.6 x 62.0 | 2 | 502 | floor level, centre of the pilaster, on the wall face |
| `battlement-ledge` | 24.0 x 8.0 x 13.4 | 2 | 478 | underside of the corbels, centre of the length, on the wall face |
| `window-tier` | 24.0 x 4.8 x 44.0 | 3 | 786 | bottom of the tier, centre of the width, on the wall face |
| `turret` | 20.9 x 12.4 x 72.0 | 3 | 830 | bottom centre on the wall face |
| `crown-gable` | 52.0 x 8.4 x 52.0 | 3 | 817 | bottom centre on the wall face |
| `pillar-base` | 12.0 x 12.0 x 10.0 | 2 | 470 | floor, pillar axis |
| `pillar-shaft` | 8.9 x 8.9 x 28.0 | 2 | 840 | bottom, pillar axis |
| `pillar-capital` | 13.6 x 13.6 x 14.0 | 2 | 604 | bottom, pillar axis |
| `bridge-segment` | 23.2 x 19.0 x 34.9 | 2 | 860 | deck level, centre of the bay |
| `brazier` | 6.0 x 6.0 x 7.9 | 3 | 688 | floor, centre |
| `lamp-post` | 3.3 x 3.3 x 10.9 | 3 | 450 | deck level, centre |
| `terrace-wall` | 26.0 x 6.2 x 24.1 | 2 | 254 | terrace level, centre of the width, on the terrace edge |
| `terrace-corner` | 9.4 x 9.4 x 30.4 | 2 | 378 | terrace level, corner of the terrace edges |
| `parapet` | 10.3 x 2.2 x 4.7 | 2 | 216 | floor, centre |
| `floor-slab` | 26.0 x 20.0 x 0.5 | 2 | 58 | centre, walking surface at z = 0 |
| `stairs` | 21.0 x 16.0 x 12.9 | 1 | 528 | top edge, floor level, centre; descends towards -y |
| `rock-flank-a` | 97.6 x 66.4 x 129.7 | 1 | 2900 | ground, centre of the width, y = 0 on the wall face |
| `rock-flank-b` | 82.1 x 61.4 x 108.6 | 1 | 2898 | ground, centre of the width, y = 0 on the wall face |
| `rock-shoulder` | 73.3 x 49.3 x 76.2 | 1 | 2900 | bottom, centre of the width, y = 0 on the wall face |
| `rock-brow` | 161.3 x 69.5 x 59.1 | 1 | 2900 | bottom, centre of the width, y = 0 on the wall face |
| `rock-postern` | 48.4 x 26.5 x 62.0 | 2 | 2988 | floor, centre of the side door, y = 0 on the wall face |
| `rock-talus` | 46.8 x 25.8 x 17.0 | 1 | 587 | ground, centre |
| `statue-warrior` | 29.9 x 22.3 x 53.2 | 5 | 10688 | ground, centre of the plinth |
| `face-relief` | 24.0 x 17.5 x 44.0 | 3 | 5002 | bottom of the tier, centre of the width, on the wall face |

## Placement in the fortress frame

Numbers follow `tools/studio/vr_strongholds.luau` (x, d, height above the gate floor). The exact list, including the cliff pieces, is `fortress()` and `hall()` in the preview script.

- Tier 1 (x +-110, 0..56, d 0): `gate-portal` x 0, `niche` +-34, `wall-panel` +-58 and +-89 (x scale 1.27), `buttress` +-46.5 and +-72, `battlement-ledge` at height 53.8.
- Door leaves: hinges at x +-12, d 8.4; the previews show them ajar at 52 degrees. The tool has its leaves swung open at x +-18.2, d 11.
- Tier 2 (x +-84, 56..100, d 2): six `window-tier` at +-24, +-48, +-72, `face-relief` at 0, `turret` at +-60.
- Tier 3 (x +-52, 100..140, d 4): `window-tier` at +-39 (scale 1.083, height 0.909), `crown-gable` at 0.
- `statue-warrior` at x +-34, d -14. Forecourt x +-52, d -60..0: twelve `floor-slab`, `terrace-wall`, `terrace-corner`, `parapet`; `brazier` at +-20, d -46.
- `bridge-segment` at d -85.5 and -104.5, and at -68 and -122 with depth scale 0.842; `lamp-post` at x +-9.4, d -128, -95, -62; `stairs` from d -130.
- Side door: `rock-postern` at x -95.
- Hall pillar, 80 high: `pillar-base` 0, `pillar-shaft` 10 and 38, `pillar-capital` 66. For the 50-stud pillars use one shaft, and scale base and capital by 0.857.
- `rock-flank-a/b`, `rock-shoulder`, `rock-brow`, `rock-talus` overlap the facade edge by 5 to 20 studs. Bury their open backs in terrain; they are hollow.

## Collision

Inside the fortress the tool's invisible parts stay the collision; the models are visual (`CanCollide = false`). Elsewhere use the box proxies in `assets/export/<id>-collision.glb`, listed in each spec. The statue is wider than the tool's 20 x 16 base (plinth about 21 x 21, shoulders 30), so adjust that collision when placing it. The `stairs` proxies are eight boxes (one per tread), 20 wide including cheeks (treads at x -9..9). The rock proxies are single core boxes and do not follow the ledges.

## Materials

Only the uploaded Ironpeak sheets are used (ids in `assets/catalog/roblox-trim-sheet-ids.md`). Deviations from `docs/TRIM-SHEET-CONVENTION.md`: carved stone and cliffs use the `plaster wall` cell of the **interior** sheet, because the exterior sheet has no smooth stone; plain gold and iron use clean patches inside a cell. The vertex colour `Col` carries occlusion and stone tone. Its combination with a SurfaceAppearance is unverified in Studio; the models must read without it. Glow meshes need the Neon material.

## Backdrop peaks (`env-peak-*`)

Distant silhouettes only: never walkable, no gameplay near them.

| Model | Dimensions | Meshes | Tris | Shape |
|---|---|---|---|---|
| `env-peak-a` | 1501 x 1003 x 618 | 4 | 11677 | Broad main range: one dominant off-centre summit, a lower eastern shoulder summit and long front spurs. |
| `env-peak-b` | 1343 x 861 x 486 | 4 | 11569 | Twin massifs of unequal height joined by a low saddle. |
| `env-peak-c` | 1243 x 864 x 691 | 4 | 11771 | Jagged horn group: two sharp unequal horns, a low gap between them and stepped side teeth. |
| `env-peak-d` | 1398 x 703 x 290 | 4 | 11796 | Low foothill range for gaps and for the row in front of the high peaks. |

- Anchored; `CanCollide`, `CanQuery`, `CanTouch` and `CastShadow` off; sink by about 15 studs; keep streaming persistent.
- Vertex colours only: no UVs and no SurfaceAppearance, and MeshPart colour white. Snow follows height, slope and hollows.
- Preview ring: two rows at 8850 and 10000 studs from the centre of the 16000 x 16000 map, 125 instances (about 1.5 million triangles in all), yaw within 20 degrees, scale 0.95 to 1.9. Each mesh stays below Roblox's 2048-stud limit at that scale. Use fewer in the far row if the frame budget needs it.

## Known limits

- Nothing was checked in Studio: import scale, vertex colours, normal-map strength, lighting, atmosphere and frame cost are open.
- No LODs.
- Terrain in the preview images is a stand-in. The transition from cliff pieces to real terrain has to be dressed by hand.
- Close up, the statue's hands, face and shoulder plates are simplified, and its stone grain is coarse.
