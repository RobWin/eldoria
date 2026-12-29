# Human village look-dev scene

`tools/studio/vr_human_village_scene.luau` builds a look-development scene after the design sheet
`human-scene-village-mill-bridge-2026-12-29` (kept outside the repo): winding path, wheat field behind a fence, big oak,
cottages with the Crown house kit, signpost with banner, stream with an arched bridge, waterwheel mill with flume
waterfall, hay cart, barrels, lanterns, sheep, pines, far castle with a waterfall, sunny mood.
It is a mood study, **not game evidence**. The first version ran in Studio (look-dev only); the composition was then
retuned from its screenshots (near and large: left cottage about (-30,-40), mill with turning wheel about (52,-55), bridge at
z -35, stream between; small boulders on the banks only; dense golden wheat with a fence in the foreground left; ancient oak
scaled to 62 studs framing the top left; smithy, hut and barns with windows to the camera; hill ring with pines; second castle
waterfall; the retuned version still has to be run in Studio).

## Reuse decision
- Terrain backup/restore, real terrain water, Beam waterfalls and mood/unmood follow `elf_glade.luau` (main branch).
- Houses: `vr_crownswap.luau` now also exports `readModule` and `assemble` (no other change); houses come from
  `crown_house_data.luau` (kinds hut, barn_small, barn). Clear window upload 127525579970807 is used.
- Waterwheel: only wheel, headrace flume and tail race of `env-greenvale-willowmill` (125789794255765), found by mesh size
  (about 8.6 x 14.9 x 14.9 studs for the wheel); the build fails loudly when no wheel is found and lists the meshes.
- Props, fences, castle modules, vegetation, sheep: existing catalog ids (see `ASSETS` in the script). No new upload.

## Run (disposable LOCAL unpublished place only)
Every entry point refuses unless `game.PlaceId == 0`. Mount `vr_human_village_scene.luau` as `ServerStorage.HumanVillageScene`,
`vr_crownswap.luau` as `ServerStorage._VR_Tools.CrownSwap`, `crown_house_data.luau` as `ServerStorage._VR_Tools.CrownHouseData`.

    local V = require(game.ServerStorage.HumanVillageScene:Clone())
    return V.build()     -- terrain box backed up to ServerStorage.HumanVillage_TerrainBackup
    return V.mood()      -- then V.camera() for the reference view
    return V.clear()     -- removes the scene and restores the terrain; V.unmood() restores the lighting

## Placeholders
Villagers (block figures), wheat (stalk Parts, CanCollide off), signpost and bridge (plain Parts), block clouds, house roofs
(Crown kit colours, not verified as blue). The wheel disc is turned 20 degrees towards the camera (`T.wheel.yaw`). The wheel turns through a HingeConstraint motor in Play mode only.
All tunables live in table `T` at the top of the script.

## Terrain box
`T.box` is X -260..260, Y -24..96, Z -300..132 around the origin. The backup stores corner and size; a backup of another
corner or size (for example from the first, smaller version) stops `build`: run `V.clear()` first (it restores from the stored
corner), then build again. Hills (`hillAmount`) are masked around path, pads, stream, spawn and the sight lines to mill,
bridge and castle (`VIEW`); only unit tests check that, the look has not been verified in Studio.
