# RobelioR volcano kit Roblox asset ids

The 23 modules ENV-607, 610, 612 and 664..683 were uploaded 2026-12-28, the ridge visuals ENV-684..687 on 2026-12-29; moderation approved. Not placed in any live place, not walk-tested. Of the 23, only ENV-664 and ENV-607 were import-checked in Studio (see Evidence); the other 21 were not. The ridges were loaded and looked at in a local scratch place only. Each of the 23 modules has a visual and a collision Model asset; for the four ridges only the visual is recorded here, their collision is not ("-"). (GLB origin = module pivot, 1:1 studs; LoadAsset yaws the geometry 180 degrees against glTF: Blender (x,y,z) appears at Roblox (-x, z, y)).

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
| ENV-684 | 97010028711680 | - |
| ENV-685 | 75584223755877 | - |
| ENV-686 | 106509123272247 | - |
| ENV-687 | 103533751049292 | - |

## Evidence (LoadAsset check, ENV-664 and ENV-607 only)

2026-12-28, place 139294693100935 (nothing saved there), `InsertService:LoadAsset` on ids 92921938740894, 77164228387566 (ENV-664 visual, collision), 119670025234967, 103093152467821 (ENV-607 visual, collision).

- ENV-664: visual centre (0, 16.25, 0), size (32, 32.49, 32); collision centre (0, 16, 0), size 32 x 32 x 32; pivot (0, 0, 0); part rotation 0.
- ENV-607: collision post named "-13,6.3" (Blender coordinates) appears at (13.1, 6.85, 5.37), i.e. the 180 degree yaw.

The other 21 modules of 2026-12-28 were not loaded or measured. ENV-684..687 were loaded for the dwarf gate scene in a local scratch place; no measurements are recorded here.
