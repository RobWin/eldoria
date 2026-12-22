# Spear set: upload package and owner import steps (nothing uploaded)

Status: prepared only. No upload, no Studio import, no asset id. The owner gives the go per batch.
The route assessment (manual 3D Importer vs Studio MCP vs Open Cloud) is the same as for the hammers: see
`docs/HAMMER-UPLOAD.md` on branch `claude/model-hammer-a63811`; the manual 3D Importer in a disposable place is recommended
for the first asset.

## Package

- `assets/upload/spear-set-manifest.json` (written by `py -I tools/gen/make_spear_upload_manifest.py`): for all 8 spears the
  textured FBX and vertex-colour FBX, four PBR maps with SHA-256, expected MeshSize in studs (+ the 28x unscaled size),
  triangles/vertices, `weaponType` `spear` (key from open PR #100), grip candidate, icons 256/128/64. No GLB exists.
- FBX, textures and icons are git-ignored and live in the worktree that built them. A durable copy is made with
  `py -I tools/gen/make_spear_upload_manifest.py --copy-to C:\Users\Anwender\Documents\EldoriaUpload\weapons\spears`
  (one folder per asset id).

## Owner steps (first spear: `eldoria-weapon-spear-human-v1`)

1. Open a new disposable place in Roblox Studio (never the production place). Do not save it over anything.
2. Home > Import 3D, choose `<id>-textured.fbx`. Set the scale unit so the model is in the unit the FBX uses (centimetres);
   leave world up/forward at their defaults; turn "Upload to Roblox" off for the first look (uploads are permanent and moderated).
3. Select the MeshPart and read its Size. Human spear: about 0.21 x 0.21 x 4.8 studs (`expectedMeshSizeStuds` in the manifest,
   tolerance 0.05). About 28 times larger (Z near 134) means a wrong unit: re-import. Any other mismatch: stop and report the measured Size.
4. Orientation (only predicted): the spear tip toward part-local -Z, butt +Z, flats +/-X, blade width along Y. If different, do not fix by rotating; report it.
5. Textures: if no SurfaceAppearance was created, add one and set ColorMap, NormalMap (OpenGL), RoughnessMap, MetalnessMap from the four PNGs (each uploaded as an image first).
6. Note MeshId/TextureIds and screenshots; the Eldoria session then wires the item (weaponType `spear`, grip from the manifest) and tests it in play mode of the disposable place. The pose numbers come from PR #100 (pitch -20, gripPosZ 2.0).
7. Repeat for the other seven only after the first one is accepted.
