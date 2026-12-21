# Greenvale trim-sheet kit: Studio import test (procedure, not executed)

Status: **written, not run.** No Studio import, no upload happened. This is a script-free manual procedure for a disposable test place. It needs explicit owner approval (via the main session) for **any upload** of the three PNGs or any mesh. Never use the published place named "Eldoria" (placeId 139294693100935); use a fresh unsaved or local-file place (for example a copy of `eldoria-landscape-test.rbxl`). Do not run `execute_luau` or any plugin on the Eldoria place.

## 0. Prepare (local only)

1. `node tools/assets.mjs prepare env-greenvale-willowmill` (also `-kingsbridge`, `-sunken-abbey`, `-rock-b`): produces `assets/export/<id>.glb` with embedded albedo, normal and roughness (about 4.5 MB). Collision GLBs are `<id>-collision.glb` (no materials).
2. Optional, for the normal-map step only: re-export with tangents. In the generated `.blend` run Blender's glTF exporter with "Tangents" enabled, or temporarily add `export_tangents=True` to a **copy** of the export call; do not edit `tools/blender_asset.py`.

## 1. Unit scale (the open question)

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

Record the setting that produced the expected sizes in `docs/GREENVALE-HERO-KIT.md` ("Scale"), then update both conventions (stud GLB vs metre FBX). Until then, two scale conventions coexist.

## 2. Orientation and pivots

- Front of every module is Blender -Y (glTF +Z). Record which Roblox direction the Willowmill door faces after import; if it is rotated by 180 degrees, record it and decide in Studio (do not rotate the source).
- Each module's pivot should be its grid-cell minimum corner (forward-most lower corner). Check `PrimaryPart`/pivot offsets with Model > Pivot display. Snapping two Kingsbridge ramps to a pier at 16-stud steps must leave no visible gaps or overlaps.

## 3. Part structure and properties (set after import)

- One MeshPart per module (`MOD ...`); put them in a Model. Anchored = true, CanCollide as needed, `CollisionFidelity` Box or Hull (never Default on large modules), CanQuery/CastShadow per `docs/GREENVALE-HERO-KIT.md`, RenderFidelity Automatic. Import the `-collision.glb` boxes/hulls only if you test hand-made proxies.
- Check each module is under 64 studs in every axis (largest 52.4) and note the MeshPart count.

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

Nothing here was executed. glTF-to-Studio behaviour for materials and vertex colour is documented only generally; treat every expected value above as a hypothesis until measured.
