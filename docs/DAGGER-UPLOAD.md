# Dagger set: upload package and owner steps (nothing uploaded)

Status: prepared only. No upload, no Studio import, no asset id. The owner imports by hand with the 3D Importer.

## Package

`assets/upload/dagger-set-manifest.json` (written by `py -I tools/gen/make_dagger_upload_manifest.py`) lists all 20
daggers: textured FBX, vertex-colour FBX, the four PBR maps with SHA-256, expected MeshSize in studs (plus the
unscaled size, 28x too large), triangles/vertices, `weaponType` `dagger` (exists on main in
`src/shared/Eldoria/WeaponGrips.luau`: `gripPitchDeg = -70`, `gripPos* = 0`), the grip candidate and icons.
The FBX, texture and icon files are git-ignored (`assets/export/...`, `assets/previews/...`). A copy for the owner is
staged by `--stage` into `C:\Users\Anwender\Documents\EldoriaUpload\weapons\daggers\`: one folder per asset id
(both FBX, four maps, three icons) plus `first-test\` (textured FBX and maps of H17 only) plus the manifest.
There is no GLB; FBX is the handoff format.

Grip candidate per dagger: `Tool.Grip` pitch -70 (main), `gripPosZ` = the manifest's `gripOffsetFromBboxCentreStuds[2]`
(grip middle relative to the mesh bbox centre, toward the pommel; main's default is 0). Check it in Studio per asset.

Lengths: owner decision 2026-12-22 (relayed): orient to the arsenal rows. human-v1 (H16) and bandit-v1 (B11) at 2.2
studs stay as long variants; H17 human-short (1.80) and B12 bandit-short (1.70) are the shortened ones. Open: the
goblin-hook (G04) hooked-blade shape; the +/-0.30 studs tolerance is the builder's interpretation.

## Owner steps: ONE dagger first (human-short, H17)

1. Open a new, disposable place in Roblox Studio (not the production place). Do not save it over anything.
2. Home > Import 3D. Choose `first-test\eldoria-weapon-dagger-human-short-v1-textured.fbx`.
3. Importer settings: the FBX is in centimetres and the importer reads cm as studs. Set the scale so the result is
   1/28 of the raw size (0.0357), or fix the size after import. Leave World Up / Forward at their defaults first.
   Keep "Upload to Roblox" off for a first look (an upload is permanent and moderated).
4. Select the MeshPart and read Size. Expected about 0.175 x 0.343 x 1.80 studs (tolerance 0.05). Raw import is about
   4.9 x 9.6 x 50.4: that means the scale is wrong, re-import. Any other mismatch: stop and report the measured Size.
5. Orientation (only PREDICTED): tip toward part-local -Z, flats +/-X, guard axis along Y, pommel +Z. If it differs,
   do not rotate the part, report it so the export can be corrected.
6. Textures: if no SurfaceAppearance was created, add one and set ColorMap, NormalMap (OpenGL), RoughnessMap and
   MetalnessMap from the four PNGs in `first-test\` (each must be uploaded as an image first; it gets its own id).
7. Optional: make it the Handle of a Tool with Grip pitch -70 and gripPosZ 0.489 and look at it in play mode.
8. Note MeshId/TextureIds and screenshots and report them. Repeat for the other 19 only after this one is accepted.

Do not upload or publish the production place. An upload is a permanent, moderated asset.

## Not verified

Studio import, scale, orientation, grip fit, SurfaceAppearance look. Checks that did run are in each spec's `testStatus`.
