# Toy dwarf landscape kit in Roblox

Status 2026-12-28: bundle, data and Studio tool are built and tested outside Studio. **Uploaded, not yet placed, not walked.** Bundle `eldoria-kit-toydwarf-1` = asset id `125069674205374` (uploaded 2026-12-28, moderation Approved, creator user 12232298137; also in `assets/catalog/roblox-kit-bundle-ids.md`). The kit itself: `docs/TOY-DWARF-LANDSCAPE-KIT.md`. This covers the 31 modules of commit `1f0728bd`; later modules are not in the bundle.

Test place 2026-12-28: built at the origin in a local file (`%USERPROFILE%\Documents\EldoriaBackup\zwergenburg-testplatz.rbxl`, not in Git): 574 placements, colours imported correctly, a playtest character reached the upper terrace and was stopped at the shut hall gate. Door opening, lights and full collision coverage are not verified. Nothing is placed in Vier Reiche. The three modules were loaded from the private asset `eldoria-toydwarf-scripts-1` = `92876614327802` (moderation Approved). Second bundle `eldoria-kit-toydwarf2-1` = `80912143831897` (7 of the later modules, moderation Approved) was placed into the same test place by a one-off command, not by the Studio tool; a playtest character passed the rock door and was stopped by rock wall, pillar and statue.

## Files

| What | Where |
|---|---|
| Bundle (60 meshes with 4 position markers, 4.6 MB) | `assets/export/bundles/toydwarf/eldoria-kit-toydwarf-1.glb` (git-ignored), copy in `%USERPROFILE%\Documents\EldoriaUpload` |
| Bundle manifest, generated | `tools/studio/vr_kit_manifest_toydwarf.luau` |
| Collision and frozen sample layout, generated | `tools/studio/vr_toydwarf_data.luau` by `tools/gen/toydwarf_place_data.py` |
| Studio tool | `tools/studio/vr_toydwarf.luau` |
| Tests | `tests/toydwarf-roblox.test.mjs`, `tests/studio-tools/toydwarf.test.luau` |

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/bundle_kit.py -- --toydwarf --out assets/export/bundles/toydwarf
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toydwarf_place_data.py --
```

The first command needs the exports of the kit and an `--out` folder without a bundle. The second one reads the commit with `git archive`, so that commit must be in the clone; after a squash merge pass the new one with `--rev`.

## Load order

1. Owner's yes, then upload the GLB from the shared folder. Import in studs, without anchoring or merging; mesh names must stay. Save it as one Model asset and note its id.
2. In the disposable test place, Edit mode, create three ModuleScripts below `ServerStorage._VR_Tools`: `ToyDwarfData` (`vr_toydwarf_data.luau`), `KitManifestToyDwarf` (`vr_kit_manifest_toydwarf.luau`), `ToyDwarf` (`vr_toydwarf.luau`). Studio caches `require`: after a change replace the ModuleScript by a new one.
3. Run through the Studio MCP tool `execute_luau` with the real asset id:

```lua
local T = require(game.ServerStorage._VR_Tools.ToyDwarf)
return game:GetService("HttpService"):JSONEncode(T.build({ assetId = 1234567890 }))
```

`T.ground()` only measures. `T.build()` without an id builds again from the library. `T.remove()` deletes the build, `T.remove({ library = true })` also the library. Options: `yaw` (0 default, or 180: layout, measured footprint and fills turn together about the centre; other values are refused), `x`, `z` (default 4500, -6000), `tolerance` (default 1.5, at most 2.5 studs). `ground()` and `build()` return the footprint of the layout as `minX`, `maxX`, `minZ`, `maxZ` (for cutting a terrace). A bundle imported by hand works as `ServerStorage.KitToydwarf1` without `assetId`.

## What it builds

- `workspace.ToyDwarfLandscape`, 574 placements, about 449 x 232 studs, inside 600 x 600 around the centre. The library is `ServerStorage.VR_ToyDwarfLib`; `VR_KitLib` of the other kits stays. Do not pass this manifest to `KitPlace.prepare()`.
- One ground height for everything: the highest of the ray hits on a 16 stud grid, water ignored. Uneven ground or a hole is refused with the places in the message. Objects in the way are not reliably noticed: rays miss parts with `CanQuery = false`, anything between the 16 stud rays, and objects up to 1.5 studs high only count as ground. So list the existing parts of the area first and require `water == 0` in the result (`water` = rays that met water first). Terrain is never changed.
- Meshes: white part colour (the look is in the vertex colours), anchored, no collision. Names with `__neon` get the Neon material.
- Collision: invisible parts. Boxes, stairs, cheeks and arches are exact; the 13 rock, ore, crystal, crane and rail curve hulls are stacks of boxes that contain the hull, so they block slightly more than is visible.
- Added plain parts (`Fills`), because the kit has no module for them: foundations down to 2.5 studs below the ground, floor and closed room behind the court gate and the far gate, terrace, sides and roof of the upper hall, court rim, mine tunnel.
- Three hall gates tagged `EldoriaOpenable` (`docs/OPENABLES.md`), shut at the start, one `Collider` each. The prompt range is 18, because it sits about 9 studs up in the leaf.

## To verify in Studio

- Vertex colours: visible at all, and not too bright or too dark (the file holds sRGB numbers). A completely white kit means that the import dropped them. Also on the Neon parts.
- Scale and pivots: the tool refuses another scale, mirroring or offsets above 0.5 studs; still compare a gate (32 wide, 32 high) with a player.
- Seams between cliff pieces, single-sided meshes, snow caps, the foundations against the real ground.
- Walk: stairs from the yard to the landing and the court, viaduct, all three gates open and shut, both rooms, mine tunnel.
- Load: about 3300 instances; frame time and streaming.

## Known limits

- The rock massif, trees, grass, water and peaks of the preview are left out. From behind, the castle is an open shell, and the ground between the yard tiles shows the terrain.
- The upper hall has no way up in this layout.
- No point lights: the positions are in the specs under `lights`.
