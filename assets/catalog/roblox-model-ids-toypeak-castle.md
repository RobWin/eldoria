# Toy peak castle asset ids

Models for the dwarf castle, creator user 12232298137. Their generator, specs and sidecars are **not on this branch**: they are in the open PR #504 (first four: commit 921597c5). This table only records the ids that `tools/studio/vr_dwarf_kit_library.luau` loads; do not create sidecars for them here.

| Model | Asset id | Moderation | Uploaded | Pivot used by the library |
|---|---|---|---|---|
| env-toypeak-castle-wall-a | 72263900052106 | Approved | 2026-12-29 | floor centre of the module |
| env-toypeak-castle-tower-a | 84945935328810 | Approved | 2026-12-29 | floor centre of the module |
| env-toypeak-gate-slot-a | 140514538336432 | Approved | 2026-12-29 | floor centre of the module |
| env-toypeak-hall-bay-a | 134432342523762 | Approved | 2026-12-29 | module origin; the floor reaches one stud below it |
| env-toypeak-turret-a | 102078184208353 | see PR #504 | see PR #504 | floor centre of the main mesh, not the authored origin |
| env-toypeak-battlement-ledge-a | 71337465691389 | see PR #504 | see PR #504 | floor centre of the main mesh |

State: visual models only, no collision, not walk-tested, looked at only in a local scratch place, not in Vier Reiche. LoadAsset delivers the geometry turned by 180 degrees against the glTF axes, unanchored, colliding and with a grey colour: set Anchored, CanCollide false and MeshPart.Color white (the library script does). The meshes named `_Neon` (windows) are shown as see-through glass, not as glowing panes.
