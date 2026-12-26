# Ashlands kit: Studio import test (checklist, NOT executed)

Status: **checklist not filled in.** Twelve of the ids (not lava-bank, volcano-rim) were later uploaded by the main session (LOD0 only; asset IDs in `assets/catalog/roblox-landscape-asset-ids.md`, built from commit 9eac9eb; the catalog states nothing had been inserted into a place when it was written; a later camp in Studio is reported by the coordinating session but not recorded here). No measured import results exist in this repository, so the table below stays empty until someone fills it. Of the uploaded ids only the obsidian-shards .blend was rebuilt after 9eac9eb (same generator and spec content), so the uploaded meshes are believed, not proven, identical to the current sources. Original wording: nothing from this kit had been uploaded or imported when this was written. The test runs later, together with Crownkeep, and needs, for ids not yet uploaded (lava-bank, volcano-rim, volcano-cone), a **fresh owner upload approval** relayed by the main session. This checklist builds on the recorded first run in [GREENVALE-STUDIO-IMPORT-TEST.md](GREENVALE-STUDIO-IMPORT-TEST.md) (1 unit = 1 stud confirmed once for default GLB import; SurfaceAppearance on textured meshes; flat colours arrive grey; parts arrive unanchored with arbitrary yaw). Do not repeat what that run already answered unless a result differs.

Rules (same as Greenvale): use a disposable local copy of a place, never the hub place (placeId 139294693100935, the game starting place and, since 2026-12-25, the hub per owner decision; do not edit it without approval) and never `Eldoria-original.rbxl`; no `execute_luau` or plugin on the published place; record asset IDs and moderation state in `assets/catalog/`; no credentials in the repo.

## 0. Prepare (local, no upload)

1. `node tools/assets.mjs prepare <id>` for the nine first-slice ids (`env-ashlands-war-gate`, `-obsidian-spire`, `-dead-tree-a`, `-dead-tree-b`, `-basalt-columns`, `-obsidian-shards`, `-ash-boulder`, `-lava-crust-rock`, `-bone-spike-fence`); the later scatter pieces `-war-drum`, `-banner-post`, `-hide-tent` are built too and can ride along. Output: `assets/export/<id>.glb`, `<id>-collision.glb`, `<id>-lod1.glb`, `<id>-lod2.glb` (LOD0/LOD1/LOD2 GLBs about 3.4 to 3.9 MB each with the embedded 1024 sheet; the collision GLBs are a few KB without materials).
2. Upload order if approved: **fence first** (smallest, textured; also shows the sheet), then **war-gate** (three modules), then **obsidian-spire**, then one scatter piece with LODs.
3. Expected MeshSize in **Studio order (X, Y = height, Z = depth)**, studs, LOD0. The extent tables in [ASHLANDS-KIT.md](ASHLANDS-KIT.md) and the specs list Blender order (x, depth, height), so height is the third number there and the second number here (the Greenvale millhouse spec [52.36, 38.82, 32.11] read as 52.357 x 32.115 x 38.821 in Studio). Modules: gate-span 52.6 x 54.9 x 31.9, wing-west 47.2 x 31.9 x 28.2, wing-east 52.0 x 35.8 x 24.9, crag-base 38.4 x 33.0 x 44.8, spire-shaft 20.4 x 48.7 x 13.2, spire-crown 22.9 x 36.4 x 22.9.

## 1. Checklist to fill in

| # | Item | How to check | Result |
| --- | --- | --- | --- |
| 1 | Studio version, place used (disposable copy) | record | |
| 2 | Scale on the new realm | MeshSize of each module against the Studio-order numbers above (X, Y height, Z depth; tolerance 0.1 stud). Only a difference from the Greenvale result needs a note | |
| 3 | Axis and front direction | find an asymmetric feature (gate: broad passage faces -Y; spire: forge platform side) and record the yaw Studio applied; compare with the Greenvale 22.29 degree yaw | |
| 4 | Pivot / module offsets | assemble the gate from its three modules at the recorded pivots (grid-cell corner); gaps or overlaps at the tower feet and the passage | |
| 5 | Module seams | look at the joints gate-span / wing-west / wing-east and crag-base / shaft / crown at 5, 20 and 80 studs | |
| 6 | Anchoring | set Anchored = true by hand; note that it arrives false | |
| 7 | CollisionFidelity | per module Box or Hull (never Default on large modules); import the `-collision.glb` proxies only if testing them | |
| 8 | Gate passage | walk the R15 avatar through the war-gate passage (3 m, about 11 studs wide): no snag on the proxy, no gap | |
| 9 | Spire climb surfaces | note whether the ledges are walkable or only visual (collision proxies are coarse hulls) | |
| 10 | Importer material result | SurfaceAppearance present (ColorMap, NormalMap, RoughnessMap, MetalnessMap)? `TextureID` empty? The MetalnessMap is importer-generated: compare look with and without it | |
| 11 | Vertex colour `Col` | import with "Ignore Vertex Colors" on and off; does the AO and wear darkening appear? Record | |
| 12 | Sheet look: cells and tiling | basalt, basalt dark, basalt blocks, ash grey, lava crust, ember orange, iron, bone, obsidian, char wood, red cloth read as intended? repetition on the long gate walls (16-stud period) | |
| 13 | Cell bleed | colour bleed from neighbouring cells at distance (mips) at 5, 20 and 80 studs; 8 px gutter sufficient? | |
| 14 | NormalMap | needs tangents (the shared exporter does not write them): only after steps 10 to 13 use a copy export with tangents; check green channel orientation | |
| 15 | Ember look in Studio lighting | does the baked lava crust / ember orange read warm enough at dusk lighting without emissive? Screenshot with and without Bloom | |
| 16 | LOD behaviour | import `-lod1` and `-lod2`, swap by hand or via RenderFidelity; judge the automatic landmark LODs (accepted for now, hand-made LODs only after this check) | |
| 17 | Performance | MeshPart count, triangle count, texture memory (one 1024 sheet shared), MicroProfiler draw calls for one gate plus one spire | |
| 18 | Screenshots saved at | front, side, rear, three-quarter, close view next to the R15 avatar | |

## 2. Out of scope for this test

- Any emissive or Neon variant (documented separately in ASHLANDS-KIT.md, built later).
- Placement in the real world; no change to Eldoria terrain or the original place.
- Publishing. The result is recorded in this file and in `GREENVALE-STUDIO-IMPORT-TEST.md`'s style, then reported by the main session.
