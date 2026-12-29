# Kit bundle asset ids (Vier Reiche)

Uploaded 2026-12-24 by the place owner's account (12232298137) with the owner's approval; all moderation: Approved.
Source: own Blender kits (tools/gen/bundle_kit.py), manifest tools/studio/vr_kit_manifest.luau.

| Bundle | Asset id |
| --- | --- |
| eldoria-kit-test (import measurement) | 104068756951663 |
| eldoria-kit-elf-1 (includes sharedkit) | 92903223834380 |
| eldoria-kit-dwarf-1 | 85496227800475 |
| eldoria-kit-peak-1 | 133336613222056 |

## Wave 2 (manifest tools/studio/vr_kit_manifest2.luau), moderation: Approved

| Bundle | Asset id |
| --- | --- |
| eldoria-kit-town-1 | 105223193449473 |
| eldoria-kit-fort-1 | 119211914576119 |
| eldoria-kit-mark-1 | 76783637632513 |

## Wave 3 (dwarf houses, 2026-12-25)

Manifest: `tools/studio/vr_kit_manifest_house.luau`. Import as `ServerStorage.KitDwarfhouse1`; do not run `KitPlace.prepare` on it.

| Bundle | Asset id |
| --- | --- |
| eldoria-kit-dwarfhouse-1 | 98732688455702 |

## Wave 4 (wooden houses, 2026-12-25)

Manifest: `tools/studio/vr_kit_manifest_wood.luau`. Import as `ServerStorage.KitWoodhouse1`.

| Bundle | Asset id |
| --- | --- |
| eldoria-kit-woodhouse-1 | 94100296112642 |

## Wave 5 (toy dwarf landscape, 2026-12-28)

Manifest: `tools/studio/vr_kit_manifest_toydwarf.luau`. Import as `ServerStorage.KitToydwarf1`, or pass the id as `assetId` to `tools/studio/vr_toydwarf.luau`. Uploaded by creator user 12232298137, moderation: Approved. Not yet placed.

| Bundle | Asset id |
| --- | --- |
| eldoria-kit-toydwarf-1 | 125069674205374 |
| eldoria-kit-toydwarf2-1 (statue, pillar parts, rock walls, rock door frame; no generated manifest in the repo, not handled by vr_toydwarf.luau) | 80912143831897 |
| eldoria-kit-toydwarf3-1 (uploaded 2026-12-29: brazier, face relief, lamp post, straight and corner parapet) | 93305345857058 |

Bundle 3: manifest `tools/studio/vr_kit_manifest_toydwarf3.luau`, assembled by `tools/studio/vr_dwarf_kit_library.luau`. Every mesh, neon and trim too, lies in its own grid cell and must be moved by minus its own pivot. The modules have no collision, are not walk-tested and were only looked at in a local scratch place; they are not in Vier Reiche.
