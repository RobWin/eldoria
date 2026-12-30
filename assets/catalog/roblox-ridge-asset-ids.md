# RobelioR ridge modules (ENV-684..691, 706..709) and gate cliffs (ENV-710..715), Roblox asset ids

Uploaded 2026-12-29 with the owner's yes, creator account of the project owner (12232298137), moderation Approved for every id below. Every module has a visual and a collision Model asset. Set MeshPart.Color to white on every visual.

Status, honestly: uploaded. For ENV-706..715. Placed in a local test scene, not a published place; 2026-12-29 local, uncommitted scene screenshots tor-szene-v11 / tor-szene-v11-weit showed rock colour matching the neighbouring rock and the owner accepted the shown scene look (not an approval of single assets, collision or production); modules not checked one by one; collision not placed; not walk-tested. Nothing is placed in a live place. In Roblox itself only ENV-684 (c2) was colour-checked (mean vertex colour about twice as bright as rim1); rim1 visuals were LoadAsset-checked in a test place (one MeshPart, size and origin ok, nothing parented or saved).

## Ridge modules, current: c2 visuals (colour fix, source commit b37768a1)

The rim1 GLBs carried LINEAR vertex colours in COLOR_0 that Roblox reads as sRGB (rock far too dark). c2 fixes this in tools/gen/robelior_rock.py. Collisions are the rim1 collision assets (geometry unchanged). Snow ENV-706..709 use the collisions of ENV-684..687, same geometry.

| Model | Visual asset ID (c2, current) | Collision asset ID (current) |
|---|---|---|
| ENV-684 ridge_straight_a | 106488153800295 | 73188695254589 |
| ENV-685 ridge_straight_b | 89932604387947 | 75380430074725 |
| ENV-686 ridge_bend | 117583628819483 | 115655503618601 |
| ENV-687 ridge_pass_flank | 132866822766767 | 137618181430942 |
| ENV-688 basalt_ridge_straight_a | 99870895549679 | 98572188873533 |
| ENV-689 basalt_ridge_straight_b | 82997722857949 | 138294122321158 |
| ENV-690 basalt_ridge_bend | 72125837583688 | 104299052144644 |
| ENV-691 basalt_ridge_pass_flank | 70702981139791 | 112676794632439 |
| ENV-706 snow_ridge_straight_a | 72058334050157 | 73188695254589 |
| ENV-707 snow_ridge_straight_b | 87289802036224 | 75380430074725 |
| ENV-708 snow_ridge_bend | 91997393184823 | 115655503618601 |
| ENV-709 snow_ridge_pass_flank | 139353437960604 | 137618181430942 |

## Ridge modules, superseded: rim1 visuals (dark colours)

| Model | Visual asset ID (rim1, superseded) |
|---|---|
| ENV-684 ridge_straight_a | 97010028711680 |
| ENV-685 ridge_straight_b | 75584223755877 |
| ENV-686 ridge_bend | 106509123272247 |
| ENV-687 ridge_pass_flank | 103533751049292 |
| ENV-688 basalt_ridge_straight_a | 101472040841846 |
| ENV-689 basalt_ridge_straight_b | 80664462827038 |
| ENV-690 basalt_ridge_bend | 80917643686908 |
| ENV-691 basalt_ridge_pass_flank | 112592280335085 |

## Gate cliffs ENV-710..715, current: v3 (commit f2b6036f, rock colour matched to ENV-706..709)

Pivot = middle of the footprint on the underside. Scene coordinates of the dwarf gate scene (world X = 3000 + x); placements in assets/placements/robelior-gate-cliffs.json. ENV-714 is used twice (backfill A at -21, 0, -94, backfill B at 33, 0, -94 with yaw 180) with the same ids.

| Model | Visual (v3, current) | Collision (v3, current) |
|---|---|---|
| ENV-710 | 101208276334443 | 94337464046665 |
| ENV-711 | 93737300522578 | 139715761856790 |
| ENV-712 | 82937033451029 | 108667552959176 |
| ENV-713 | 133986453894361 | 114153190516811 |
| ENV-714 | 75672342232156 | 100246175744615 |
| ENV-715 | 136743908321484 | 80464705052982 |

## Gate cliffs, superseded: v2 (commit 659735a7; v1 was never uploaded)

| Model | Visual (v2) | Collision (v2) |
|---|---|---|
| ENV-710 | 108564073568343 | 107673974782580 |
| ENV-711 | 119113314385764 | 93961745822622 |
| ENV-712 | 95912898370090 | 83485818515862 |
| ENV-713 | 88499950644487 | 89386943730600 |
| ENV-714 | 114362264943627 | 83514841002173 |
| ENV-715 | 80552546115796 | 110058920415509 |
