# RobelioR volcano kit Roblox asset ids

The 23 modules ENV-607, 610, 612 and 664..683 were uploaded 2026-12-28; moderation approved. The ridges ENV-684..691 and snow ridges ENV-706..709 (2026-12-29) have their own table below. Not placed in any live place, not walk-tested. Of the 23, only ENV-664 and ENV-607 were import-checked in Studio (see Evidence); the other 21 were not. Each of the 23 modules has a visual and a collision Model asset. (GLB origin = module pivot, 1:1 studs; LoadAsset yaws the geometry 180 degrees against glTF: Blender (x,y,z) appears at Roblox (-x, z, y)).

| Model | Visual asset ID | Collision asset ID |
|---|---|---|
| ENV-664 | 92921938740894 | 77164228387566 |
| ENV-665 | 133249649547518 | 100816428635707 |
| ENV-666 | 118137283431540 | 122933812028845 |
| ENV-667 | 102044672591642 | 111049512954696 |
| ENV-668 | 108222950250744 | 137696684122083 |
| ENV-669 | 97007475555481 | 116068201364451 |
| ENV-670 | 78877761519400 | 94842127490369 |
| ENV-671 | 121302780567694 | 86764411624183 |
| ENV-672 | 126075574075593 | 95163934856615 |
| ENV-673 | 112368680796133 | 111063265367759 |
| ENV-674 | 94640235233769 | 105218396609544 |
| ENV-675 | 87523518696581 | 123410195698908 |
| ENV-676 | 122139271162251 | 78923322848957 |
| ENV-677 | 74898784527492 | 119710974481858 |
| ENV-678 | 131333772204472 | 131808700923669 |
| ENV-679 | 71153425476054 | 81104467157471 |
| ENV-680 | 110326970366329 | 77188159094547 |
| ENV-681 | 116306283069675 | 117544417742707 |
| ENV-682 | 106414074913139 | 88831985469249 |
| ENV-683 | 107655066540692 | 140553062731830 |
| ENV-607 | 119670025234967 | 103093152467821 |
| ENV-610 | 91319969206158 | 135682041899199 |
| ENV-612 | 79859196168983 | 123725747919488 |

## Mountain ridges, c2 (colour fix and snow)

Uploaded 2026-12-29, moderation approved. The c2 visuals replace the rim1 visuals, whose vertex colours were too dark; the rim1 visuals are superseded. The geometry is unchanged, so the collision models stay the rim1 ones and are current. The snow ridges ENV-706..709 use the collision of ENV-684..687. Not placed in any live place, not walk-tested.

| Model | Visual asset ID (c2, current) | Collision asset ID (current) | Visual asset ID (rim1, superseded) |
|---|---|---|---|
| ENV-684 ridge_straight_a | 106488153800295 | 73188695254589 | 97010028711680 |
| ENV-685 ridge_straight_b | 89932604387947 | 75380430074725 | 75584223755877 |
| ENV-686 ridge_bend | 117583628819483 | 115655503618601 | 106509123272247 |
| ENV-687 ridge_pass_flank | 132866822766767 | 137618181430942 | 103533751049292 |
| ENV-688 basalt_ridge_straight_a | 99870895549679 | 98572188873533 | 101472040841846 |
| ENV-689 basalt_ridge_straight_b | 82997722857949 | 138294122321158 | 80664462827038 |
| ENV-690 basalt_ridge_bend | 72125837583688 | 104299052144644 | 80917643686908 |
| ENV-691 basalt_ridge_pass_flank | 70702981139791 | 112676794632439 | 112592280335085 |
| ENV-706 snow_ridge_straight_a | 72058334050157 | 73188695254589 | - |
| ENV-707 snow_ridge_straight_b | 87289802036224 | 75380430074725 | - |
| ENV-708 snow_ridge_bend | 91997393184823 | 115655503618601 | - |
| ENV-709 snow_ridge_pass_flank | 139353437960604 | 137618181430942 | - |

The sidecars of ENV-706..709 are in this repo (`assets/catalog/models/ENV-706.json` to `ENV-709.json`); the generator is `tools/gen/robelior_rock.py`. `assets/catalog/roblox-ridge-asset-ids.md` is authoritative for the ids of ENV-684..691 and ENV-706..715; the rows here are kept for the volcano table and match it and the sidecars.

## Gate cliffs ENV-710..715

Uploaded 2026-12-29, moderation Approved (creator 12232298137). The ids are the v3 ids of `assets/catalog/roblox-ridge-asset-ids.md` (authoritative) and of the sidecars `assets/catalog/models/ENV-710.json` to `ENV-715.json`; the source is `assets/source/eldoria-robelior-gate-cliffs.blend` and the placements are `assets/placements/robelior-gate-cliffs.json`. Pivot = middle of the footprint on the underside. Set MeshPart.Color to white. Status as in the sidecars: placed in a local test scene (not a published place, not a live place); the scene-level look was accepted by the owner on 2026-12-29, which is not an approval of single assets, collision or production; modules not checked one by one; collision not placed; not walk-tested. The collision ids are not wired into `tools/studio/vr_dwarf_gate_scene.luau`. Size is width x depth x height in studs (712, 713, 715 measured from v3).

### Current: v3

| Model | Visual asset ID (v3, current) | Collision asset ID (v3, current) | Size |
|---|---|---|---|
| ENV-710 left cliff | 101208276334443 | 94337464046665 | 20x28x60 |
| ENV-711 right cliff | 93737300522578 | 139715761856790 | 40x26x60 |
| ENV-712 crown | 82937033451029 | 108667552959176 | 63x28x30 |
| ENV-713 summit | 133986453894361 | 114153190516811 | 24x20x12 |
| ENV-714 backfill | 75672342232156 | 100246175744615 | 40x32x51 |
| ENV-715 lintel | 136743908321484 | 80464705052982 | 30x32x35 |

Placement in the dwarf gate scene (x, y, z; world X = 3000 + x): ENV-710 -33.5, 0, -76; ENV-711 54, 0, -75; ENV-714 at -21, 0, -94 and at 33, 0, -94 (yaw 180); ENV-715 6, 16, -90; ENV-712 5, 50, -76; ENV-713 15, 79, -79.

### Superseded: v2 (commit 659735a7)

| Model | Visual asset ID (v2, superseded) | Collision asset ID (v2, superseded) |
|---|---|---|
| ENV-710 | 108564073568343 | 107673974782580 |
| ENV-711 | 119113314385764 | 93961745822622 |
| ENV-712 | 95912898370090 | 83485818515862 |
| ENV-713 | 88499950644487 | 89386943730600 |
| ENV-714 | 114362264943627 | 83514841002173 |
| ENV-715 | 80552546115796 | 110058920415509 |

## Evidence

LoadAsset check of ENV-664 and ENV-607 only: 2026-12-28, place 139294693100935 (nothing saved there), `InsertService:LoadAsset` on ids 92921938740894, 77164228387566 (ENV-664 visual, collision), 119670025234967, 103093152467821 (ENV-607 visual, collision).

- ENV-664: visual centre (0, 16.25, 0), size (32, 32.49, 32); collision centre (0, 16, 0), size 32 x 32 x 32; pivot (0, 0, 0); part rotation 0.
- ENV-607: collision post named "-13,6.3" (Blender coordinates) appears at (13.1, 6.85, 5.37), i.e. the 180 degree yaw.

The other 21 modules of 2026-12-28 were not loaded or measured.

Ridges:

- c2: only the vertex colours of ENV-684 were checked in Roblox (mean about twice as bright as rim1). No c2 module was checked visually, the collision models were not loaded or checked.
- rim1 (superseded): the visuals ENV-684..687 were loaded and looked at in a local scratch place; this says nothing about c2.
