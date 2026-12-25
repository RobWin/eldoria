# Greenvale trim-sheet kit: Studio import test (procedure, not executed)

Status: **partly executed once (2026-12-21, by the main "Landschaft" session; results below, reported to this session, not re-measured here).** The procedure below is script-free and manual. Any upload needs explicit owner approval via the main session.

## Result of the first run (2026-12-21)

Run by the main session in a local disposable copy of a place (nothing in the published place), measured through Studio (Edit DataModel). Uploaded with Open Cloud to the owner's user account, both moderation **Approved**: the flat fence `env-greenvale-fence-wood.glb` = asset `87116552935586`; the textured `env-greenvale-willowmill.glb` (trim-sheet build, 4.76 MB) = asset `91419017468959`. Only the meshes were uploaded through the importer; the PNGs were not uploaded separately. Both uploaded assets carry the **v1** trim-sheet textures; the v2 content pass (2026-12-21) changes the PNG content only, so a v2 import needs a new upload (new asset ids), not a re-point of UVs.

| Item | Result |
| --- | --- |
| Importer setting | default GLB import, **no scale setting changed: 1 file unit = 1 stud**. Confirmed for GLB default import (this one test, one asset family). |
| Fence segment | MeshSize 16.0 x 4.93 x 1.01, two MeshParts |
| millhouse | 52.357 x 32.115 x 38.821 (expected 52.4 x 32.1 x 38.8) |
| waterwheel / headrace-flume / tail-race | 8.607 x 14.908 x 14.908 / 7.5 x 21 x 26.125 / 8.885 x 3.893 x 32 |
| Assembled Willowmill bounding box | 59.42 x 32.11 x 52.20 (Roblox X, Y up, Z depth) |
| Material | all four Willowmill MeshParts got a **SurfaceAppearance** with ColorMap, NormalMap, RoughnessMap and MetalnessMap non-empty; `MeshPart.TextureID` empty. The MetalnessMap was **not authored by us** (importer-generated, content not checked). |
| Flat-colour fence | no SurfaceAppearance, Color default grey (0.639, 0.635, 0.647): **flat palette colours do not survive import**, which is why textured ids need the trim sheet. |
| Parts on arrival | Anchored = false; the model arrived with an arbitrary yaw (millhouse 22.29 degrees about Y, LookVector -0.379, 0, -0.925); models arrive as packages (`isPackage` true). Repairs exist only in the local copy. |
| Look | one screenshot in Studio lighting: timber frame, plaster, stone, tile and blue shutters read well. Still blockout-plus, not production art. |

**Not checked (still open):** front direction against a recorded asymmetric feature (the yaw above is unexplained), collision fidelity with the `-collision.glb` proxies, pivot semantics, seams and cell bleed, vertex-colour behaviour (applied or not), tangents for normal maps, performance, a second realm. Anchoring and yaw must be set on import by hand until a post-import step exists.

The sections below are the original procedure; where the result above answers them, the result wins. Never use the published place named "Eldoria" (placeId 139294693100935, since 2026-12-25 the hub place per owner decision; do not edit it without approval); use a fresh unsaved or local-file place (for example a copy of `eldoria-landscape-test.rbxl`). Do not run `execute_luau` or any plugin on the Eldoria place.

## 0. Prepare (local only)

1. `node tools/assets.mjs prepare env-greenvale-willowmill` (also `-kingsbridge`, `-sunken-abbey`, `-rock-b`): produces `assets/export/<id>.glb` with embedded albedo, normal and roughness (about 4.5 MB). Collision GLBs are `<id>-collision.glb` (no materials).
2. Optional, for the normal-map step only: re-export with tangents. In the generated `.blend` run Blender's glTF exporter with "Tangents" enabled, or temporarily add `export_tangents=True` to a **copy** of the export call; do not edit `tools/blender_asset.py`.

## 1. Unit scale (confirmed for default GLB import by the first run; this one test)

Facts: the GLB holds stud numbers (1 file unit = 1 stud = 0.28 m; the fence segment is 16.0 wide, Kingsbridge collision 176.0). glTF itself is defined in metres. The 3D Importer (docs, 2026-12) has **General > File geometry > Scale Unit, default "Studs"**. The older ENV kit uses metre FBX with Scale Unit = Meter.

Procedure:
1. Open Asset Manager > Bulk Import (or Home > Import 3D), pick `env-greenvale-willowmill.glb`.
2. In the importer's **File geometry** panel set **Scale Unit = Studs** (our file is already in studs). Do **not** pick Meter: that multiplies by 3.571.
3. Leave Merge Meshes **off**, Invert Negative Faces **off**, Make Double Sided **off**, and **Ignore Vertex Colors off** for the first import (see step 4).
4. Import, then select the imported model and read each part's `Size` in Properties.

What to measure and expected values (Roblox Y is up; Blender y becomes Roblox Z):

| Part | Expected Size (X, Y, Z) studs | If you read |
| --- | --- | --- |
| millhouse | 52.4, 32.1, 38.8 | 3.571x larger (187, 115, 139): the importer read the file as metres; re-import with the other Scale Unit and record which setting was right |
| kingsbridge assembled | 176.2 long (X), 24.1 high (Y), 24.0 deep (Z) | |
| pier | 16.4, 24.1, 24.0 | |
| fence-wood segment (flat kit) | 16.0 wide | the cleanest scale check, a 16-stud module |

Also measure with a 16-stud Part next to it (`Part.Size = 16,16,16`) and the R15 avatar (about 5.2 studs tall) as a human reference: the millhouse front door should be about 2 x 4.4 studs.

The first run read the expected sizes with the default import (no Scale Unit change), so stud GLBs import 1:1. The metre-FBX route of the older ENV kit is a different pipeline and was not tested; two conventions still coexist for those assets.

## 2. Orientation and pivots

- Front of every module is Blender -Y (glTF +Z). Record which Roblox direction the Willowmill door faces after import; if it is rotated by 180 degrees, record it and decide in Studio (do not rotate the source).
- Each module's pivot should be its grid-cell minimum corner (forward-most lower corner). Check `PrimaryPart`/pivot offsets with Model > Pivot display. Snapping two Kingsbridge ramps to a pier at 16-stud steps must leave no visible gaps or overlaps.

## 3. Part structure and properties (set after import)

- One MeshPart per module (`MOD ...`); put them in a Model. Anchored = true, CanCollide as needed, `CollisionFidelity` Box or Hull (never Default on large modules), CanQuery/CastShadow per `docs/GREENVALE-HERO-KIT.md`, RenderFidelity Automatic. Import the `-collision.glb` boxes/hulls only if you test hand-made proxies.
- Check each module is under 64 studs in every axis (largest 52.4) and note the MeshPart count.

> Stone sheet update: willowmill, kingsbridge and sunken-abbey now also use `greenvale-stone-trim-*`. Each module with both sheets is two objects with the same pivot (`<module> | stone` sibling, one material each), so expect two MeshParts per such module; the importer behaviour is not verified. New images and new asset IDs are needed for upload; the IDs recorded for the first sheet do not cover it.

## 4. Material and textures

What to see and decide, in order (stop at the first failure and record it):

1. **Importer material result.** Does the importer create a `SurfaceAppearance` under each MeshPart (ColorMap from the glTF base colour, maybe Normal and Roughness), or a plain `TextureID`? Record exactly.
2. **Vertex colour.** The mesh carries a point colour `Col` (AO and wear, values 0.25 to 1.0, darkening only). Compare the same part imported with "Ignore Vertex Colors" on and off. Record whether the AO darkening appears with a SurfaceAppearance. If it does not, the sheet alone still reads (no AO) and the AO would have to be baked into a per-asset texture instead (decision for a later slice).
3. **Maps.** The v1 check uses ColorMap and RoughnessMap. Only after step 2: enable the NormalMap (needs tangents, OpenGL format: if bumps look inverted the green channel is wrong, which our generator does not do) and compare.
4. **UV bounds and seams.** The sheet cells are padded; look for seams at 16-stud period borders on large walls and at moss/stone switching, and for bleed from neighbouring cells at distance (mips). Check at 5, 20 and 80 studs.
5. **Look.** Screenshots (front, side, rear, three-quarter, and a 3 m / 20 stud close view) next to the R15 avatar; compare with the review in `docs/GREENVALE-HERO-KIT.md`. 15 px/stud is expected to look soft close up.

Uploads: textures must be uploaded as images to be used in a SurfaceAppearance. **Do not upload without the owner's approval relayed by the main session.** If approved: use the owner's own test account, record asset IDs and moderation state in `assets/catalog/`, and keep the sheet and meshes in the test place only.

## 5. Checklist to fill in

| Item | Result |
| --- | --- |
| Studio version, place used (must not be the published Eldoria place) | |
| Importer Scale Unit that gave expected sizes | |
| Measured Size of millhouse / pier / ramp | |
| Front direction, pivot offsets | |
| Importer created SurfaceAppearance or TextureID | |
| Vertex colour applied (on/off comparison) | |
| NormalMap / RoughnessMap effect | |
| Seams, bleed, stretching on roof, stone, moss | |
| MeshPart count, draw calls (MicroProfiler), memory (texture) | |
| Collision fidelity behaviour (walk the bridge deck, door, abbey arch) | |
| Screenshots saved at | |

## 6. Limits

Only the first run above was executed, once, by the main session, on one textured asset and one flat asset. Everything marked "not checked" remains a hypothesis; the Crownkeep and Ashlands kits may cite the unit-scale and SurfaceAppearance results, not the rest.
