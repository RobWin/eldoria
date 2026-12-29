# RobelioR ridge modules (ENV-684..691) Roblox asset ids

Uploaded 2026-12-29 with the owner's yes, creator account of the project owner, moderation Approved for all 16. Package version rim1 (tools/gen/robelior_package.py). Each module has a visual and a collision Model asset. Visual models were loaded with InsertService:LoadAsset in a test place (nothing parented or saved): one MeshPart each, no scripts, sizes match the export, origin at the base. Collision models were not loaded. Colours and yaw were not checked visually; not placed in any live place, not walk-tested.

Colour defect: the rim1 GLBs carry LINEAR vertex colours in COLOR_0, which Roblox reads as sRGB, so the rock looks far too dark. All eight are "to be superseded" by the colour-corrected -c2 export (generator fix in tools/gen/robelior_rock.py, export copies only). The -c2 files are built locally and NOT uploaded yet; until they are, the ids below stay the only ones in Roblox.

| Model | Visual asset ID | Collision asset ID | Status |
|---|---|---|---|
| ENV-684 ridge_straight_a | 97010028711680 | 73188695254589 | rim1, to be superseded (dark colours) |
| ENV-685 ridge_straight_b | 75584223755877 | 75380430074725 | rim1, to be superseded (dark colours) |
| ENV-686 ridge_bend | 106509123272247 | 115655503618601 | rim1, to be superseded (dark colours) |
| ENV-687 ridge_pass_flank | 103533751049292 | 137618181430942 | rim1, to be superseded (dark colours) |
| ENV-688 basalt_ridge_straight_a | 101472040841846 | 98572188873533 | rim1, to be superseded (dark colours) |
| ENV-689 basalt_ridge_straight_b | 80664462827038 | 138294122321158 | rim1, to be superseded (dark colours) |
| ENV-690 basalt_ridge_bend | 80917643686908 | 104299052144644 | rim1, to be superseded (dark colours) |
| ENV-691 basalt_ridge_pass_flank | 112592280335085 | 112676794632439 | rim1, to be superseded (dark colours) |

ENV-706..709 (snow-ledge variants of ENV-684..687, same geometry and collision proxies, white snow instead of grass) have no Roblox ids: built locally only, not uploaded.
