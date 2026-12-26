# Mountain terrain spike (Terrain instead of meshes for the landform)

Status 2026-12-23: **code unit-tested in Lune and run once in Studio (see "Studio run" below).**

## What exists
- `tools/studio/mountain-terrain/TerrainMath.luau`: pure Luau (no Instances): seeded noise, soft-capped summit heightfield with ridged detail, slope, surface material rules (grass, ground, rock, dark rock, snow with noise-broken borders), voxel occupancy and a deterministic FNV hash. Preset `greenvaleRidge(seed)` is comparable to `env-mtn-greenvale-ridge-b` (600 studs wide, about 220 high).
- `tools/studio/mountain-terrain/MountainTerrain.plugin.luau`: Studio plugin (not in the Rojo tree). Sets custom material slots 40-44 with `Terrain:SetMaterialSlot` (tinted Grass/Ground/Rock/Slate/Snow), writes `SolidMaterialIndex` and `SolidOccupancy` with `Terrain:WriteVoxelChannels` at resolution 4 in 25-column chunks, one undo step. Fractional occupancy at the surface gives a smooth top instead of stair steps; material below 8 studs depth is rock.
- `tests/mountain-terrain.test.luau`: 12 checks (same seed gives same hash, different seed differs, grid size, height range, base at the footprint edge, material mix, no snow far below the snow line, occupancy clamp, noise range). Run: `lune run tests/mountain-terrain.test.luau`. Not part of `tests/run.luau`.

## Numbers (Lune, 150 x 150 columns)
- Max height 220 studs; surface mix about 56% grass, 23% ground, 18% rock/dark rock, 3% snow.
- Column generation takes about 3 s in Lune; the plugin computes it twice (second time for the printed hash), so expect a few seconds more in Studio. Voxel volume per write: 25 x 65 x 150, far below the 4,194,304 limit.

## Documented API facts (create.roblox.com Terrain reference)
- `WriteVoxelChannels(region, 4, channels)`: region must be grid-aligned, resolution must be 4, at most 4,194,304 voxels; custom slots are referenced through `SolidMaterialIndex`; slots 2-63 writable.
- Custom materials left early access 2026-10-22 (62 slots, 250 MB terrain limit; DevForum). Terrain thinner than 16 voxels can vanish on clients with a small streaming radius.

## Not verified
Everything that needs Studio: that the arrays are accepted as written (indexing [x][y][z]), slot indices 30-34 being free, real generation time, memory, appearance versus the mesh ridge, client streaming. Run it only in a disposable copy (`builds/eldoria-mountain-test.rbxl`) or the human-realm test place, then record screenshot, time and terrain memory here. Rock meshes for peaks and walls are meant to be buried into this terrain; that combination is untested too.

## Studio run (2026-12-23, one run)
- Place: the cloud place "Zentrum" (placeId 88476492267325, the former hub, since 2026-12-25 the hub is 139294693100935; owner said "du kannst es machen"), Edit DataModel, via `execute_luau` with the same code as the plugin (module inlined). Footprint x 11700-12300, z 11700-12300 (hub parts span about -5950..6700; terrain there was empty), base y = 0. Written as one undo step (ChangeHistoryService recording "Mountain terrain").
- Slots: 23-30 are already custom slots in this place (30 = Cobblestone), so the plugin now uses 40-44 (checked free; it asserts that they are).
- Numbers: column generation 0.6 s, whole run 1.6 s, 150 x 89 x 150 voxels in six chunks, no error. Voxels written (all depths): Rock 288,512 (deep interior), Grass 49,968, Ground 9,081, RockDark 2,802, Snow 1,089.
- Look (screenshots in the shared folder `previews/terrain-studio-*.jpg`): smooth surface and soft, blended material borders (no triangle edges, no sheet texel limit): clearly more natural than the mesh massif. Problems seen: (1) too much grey rock and brown "Ground" blotches on the flanks for a Greenvale mountain, so raise `rockSlope` (about 2.0) and the Ground threshold; (2) the 600 x 600 footprint is filled as a flat plate up to y = 0, so the foot of the mountain is a slab; (3) the write replaces voxels in the whole region (air included): on real terrain it would erase existing ground, so the real tool must read the region first and merge (max occupancy), and fade the foot into existing ground; (4) lighting in this place is tinted pink/orange (Zentrum's atmosphere), not a Greenvale look.
- Not measured: terrain memory, client streaming, performance, interaction with buried rock meshes.
- Cleanup: the test terrain remains in "Zentrum" at x/z 11700-12300 (not published; Team Create draft). Remove by Undo or by writing zero occupancy over that region.

## Round 2 (2026-12-23): rock share, merge with existing ground, foot
Run in the disposable local copy `builds/eldoria-mountain-test.rbxl` (PlaceId 0, no custom slots, Studio reopened after "Zentrum" had been closed): slots 40-44, origin x/z 12000, a flat grass slab as stand-in for existing ground. The first test terrain in "Zentrum" (x/z 11700-12300) was not removed by me; Studio closed that place before I could.
- **Rock:** thresholds changed (`rockSlope` 1.75, rock above the tree line only on slopes above 0.55 x `rockSlope`, Ground only on 0.85 x `rockSlope` and noise). Surface share in Lune: 80% grass, 14% rock, 5% ground, 2% snow. Cause of the grey look found in Studio: interior voxels were assigned Rock below 8 studs depth, but on a slope of 1.75 that interior is exposed within one voxel, so grey leaked through; interior rock now starts at 40 studs depth (surface materials in Studio: Grass 26.0k, Rock 2.3k, Ground 1.3k, RockDark 1.3k, Snow 0.5k voxels).
- **Merge:** the plugin reads each chunk with `ReadVoxelChannels` and keeps the denser voxel (never erases existing terrain); in the test 312,295 voxels came from the mountain and 5,946 stayed from the existing slab. Total time 0.6 s.
- **Foot:** the solid skirt below the base plane tapers to zero where the mountain height is 0 (`skirtDepth`, `columnOccupancy`), so the foot meets existing ground without a plate; the screenshots show the foot blending into the slab.
- **Tests:** `lune run tests/mountain-terrain.test.luau` now 16 checks (foot and rock-share checks added), all passing.
- **Seen in the screenshots** (`previews/terrain-v2-*.jpg`): much greener, soft material blends, no sheet limit. Remaining: the 4-stud voxel meshing gives broad, smooth facets and little fine relief (rock detail should come from buried rock meshes, see MOUNTAIN-MODULAR-SPIKE.md), the haze is the test place's Atmosphere, and the Ground blotches are still a little large.

## Round 3 (2026-12-23): mountain grounded on uneven terrain
- Reich-Menschen ground in the planned footprint (centre 5200, -700) is 2-74 studs high, so a fixed base plane does not fit. The plugin now measures the existing ground per column first (`measureGround`, `TerrainMath.columnSurface`) and builds the mountain on top of it (`TerrainMath.groundedOccupancy`): occupancy = ground + mountain height. Columns where the mountain height is 0.5 studs or less are left untouched, including their materials, and the merge keeps the denser voxel (strict `>`), so it never erases or recolours existing terrain. `ORIGIN` in the plugin is now (5200, 0, -700) for Reich-Menschen (footprint x 4900-5500, z -1000..-400, chosen by the realm-humans session); change it for other places.
- Test (cloud place "Zentrum", test area x/z 12000, own region only, after clearing it): uneven ground made of a slab plus 40 random hills (ground 24-120 studs, steeper than the real site), mountain top 323 studs, whole run 0.7 s, 268,163 voxels added. Screenshot `previews/terrain-v3-on-uneven-ground.jpg`: the mountain sits on the hills, its foot blends in, rock, meadow and snow read well. Voxel facets and thin relief remain; buried rock modules are meant to add detail.
- Tests: 18 Lune checks pass (`lune run tests/mountain-terrain.test.luau`).
- Not yet done: the actual run in Reich-Menschen (the realm-humans session holds the area until told), placing the modular rock meshes (needs their upload, which the realm-humans session wants the owner to approve in its own chat), terrain memory and streaming measurements.

> Hinweis (2026-12-23): Der Plugin-Code ist in `tools/studio/eldoria-tools/` aufgegangen (Modul `mountain`); siehe `docs/ELDORIA-TOOLS.md`. Die Pfade `tools/studio/mountain-terrain/` in den Abschnitten oben sind historisch.
