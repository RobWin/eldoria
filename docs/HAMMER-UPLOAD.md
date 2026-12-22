# Hammer set: upload package and routes (nothing uploaded)

Status: prepared only. No upload, no Studio import, no asset id. The owner gives the go per batch.

## Package

`assets/upload/hammer-set-manifest.json` (written by `py -I tools/gen/make_hammer_upload_manifest.py`) lists for all 8
hammers: textured FBX (and vertex-colour FBX), the four PBR maps with SHA-256, expected MeshSize in studs (+ the 28x
unscaled size), triangles/vertices, `weaponType` (`hammer`, the key from open PR #99), the grip candidate, icons.
The FBX, texture and icon files are git-ignored and live only in the worktree that built them
(`assets/export/...`, `assets/previews/...`); copy them somewhere durable before that worktree is cleaned up.
There is no GLB (the generator exports FBX only).

Owner decision (relayed by the session that started this work): built lengths 2.5-3.3 studs and the grip at 0.55 studs
from the butt (per spec `grip.interpretation`; implied `gripPosZ` of the mesh 0.7-1.1 from the bbox centre (per asset, see the manifest), PR #99
uses 0.55 for its assumed 1.7 prototype haft) are "confirmed for first test", to be judged in the game. The `Tool.Grip`
for an imported mesh must be set per asset and checked in Studio.

## Which upload route is feasible

Sources: Roblox docs pages fetched 2026-12-22 by a research agent (some answers came from a summarizer, so verify before
relying on them). The `rbx-import-asset` and `rbx-open-cloud-usage` skills could NOT be loaded: loading needs a connected
Studio, and this session has no own scratch place (the open Studios are the production place and other sessions' files,
which were not touched). Their content below is therefore from the docs only.

| Route | Feasible? | Needs | Open points |
| --- | --- | --- | --- |
| Manual 3D Importer in Studio (owner) | Yes, simplest, no key | Studio, owner account, a test place | whether SurfaceAppearance is created automatically (check on the first import); scale unit setting |
| Studio MCP `open_cloud_invoke` (rbx-import-asset) | Likely, not tried | Place published to Roblox (unpublished places cannot use it), asset permission (docs name `asset:read` + `asset:write`; unconfirmed here) for that experience, an approved upload folder, owner confirmation per upload | exact flow of the skill unread; uploads are permanent assets (no delete through Open Cloud) |
| Open Cloud Assets API (own key) | Possible | API key with the Assets API (Read + Write), creator user or group id; `POST /assets/v1/assets` with assetType `Model` (accepts .fbx/.gltf/.glb, 20 MB), poll the operation, then `Image` uploads for textures | MeshId of the model's MeshParts is not returned by the API (insert the model in Studio to read it); whether embedded textures are extracted is undocumented; key scope strings not confirmed; do not paste keys into chat |

Recommendation: manual 3D Importer for the first hammer (warhammer) in a disposable test place, to settle the open
points (scale, SurfaceAppearance, orientation, grip), then decide on automation.

## Manual route: owner steps (first hammer)

1. Open a new disposable place in Roblox Studio (not the production place `Eldoria (placeId 139294693100935)`). Do not save it over anything.
2. Home > Import 3D (or Asset Manager > Bulk Import). Choose
   `assets/export/handoff/eldoria-weapon-hammer-human-warhammer-v1/eldoria-weapon-hammer-human-warhammer-v1-textured.fbx`.
3. In the importer settings: set the Scale Unit so the model is in the unit the FBX uses (centimetres in this export); leave the World Up / World Forward
   at their defaults first and only change them if the orientation check in step 5 fails; keep "Upload to Roblox" only if you want a real asset (it is permanent and moderated);
   for a first look turn it off.
4. Import. Select the MeshPart and read its Size. It must be about 0.33 x 0.95 x 3.10 studs (the spec value
   `expectedMeshSizeStuds`). A size 28 times larger (about 9 x 27 x 87) means the scale unit is wrong: re-import. Any other mismatch (for example 3.57x or 1/100) also means a wrong unit setting: do not continue, re-import and tell the Eldoria session the measured Size.
5. Check the orientation (this is only PREDICTED from an earlier measurement, `orientation.status` in the spec; if it differs, do not fix it by rotating the part, report it so the export can be corrected): the striking head must point toward the part's -Z (front in the Front face), the butt toward +Z, the
   long axis of the head along Y.
6. Textures: if the importer did not add a SurfaceAppearance, add one and set ColorMap, NormalMap (OpenGL), RoughnessMap and
   MetalnessMap from the four PNGs (they must be uploaded as images first; each gets its own asset id). Files:
   `assets/export/textures/<id>/<id>_{color,normal,roughness,metalness}.png`.
7. Note the MeshId/TextureIds and screenshots, then tell the Eldoria session to wire the item (weaponType `hammer`, grip
   from the manifest, tested in play mode of the disposable place).
8. Repeat for the other seven only after the first one is accepted.

Do not upload or publish the production place; an upload is a permanent, moderated asset (it can only be removed manually in the Creator Dashboard).
