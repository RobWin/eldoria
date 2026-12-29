# Crownguard town house asset ids

Uploaded 2026-12-26 by the owner account (12232298137) with the owner's approval; all moderation: Approved. Source: tools/gen/crown_kit.py.
Assembled and walked (main room and wing) in an unpublished Studio test place; placed in the Vier Reiche draft v110 (not published).
Import notes: MeshPart.Color must be white for the vertex colours; module positions come from the GLB node bounds, part yaw 180 degrees.

| Module | Asset id |
| --- | --- |
| env-crown-townhouse-shell | 106670873452245 |
| env-crown-townhouse-roof | 125178249828138 |
| env-crown-townhouse-props | 111493865883006 |
| env-crown-townhouse-door | 109270508349922 |

## Watchtower (uploaded 2026-12-27, moderation Approved; placed in the Vier Reiche draft v114, village_muehlfurt, not published)

| Module | Asset id |
| --- | --- |
| env-crown-watchtower-shell | 121960955206407 |
| env-crown-watchtower-top | 124923720992064 |
| env-crown-watchtower-yard | 106377449866331 |
| env-crown-watchtower-door | 138416260148182 |

## Castle modules (uploaded 2026-12-27, moderation Approved; wall, gate and the four tower modules placed in the Vier Reiche draft v121 as b34_env-crownwall-gateline, not published, partly walk-tested; corner and stair viewed in a blank Studio place only, not placed or walk-tested)

| Module | Asset id |
| --- | --- |
| env-crownwall-wall | 76627094273104 |
| env-crownwall-corner | 76229370948156 |
| env-crownwall-gate | 109552535963752 |
| env-crownwall-stair | 135120439331268 |
| env-crownwall-tower-base | 131776719458081 |
| env-crownwall-tower-mid | 107484724777992 |
| env-crownwall-tower-crown | 121278465452980 |
| env-crownwall-tower-roof | 85272304693235 |

## Props (uploaded 2026-12-27 (first twelve) and 2026-12-28 (last twenty), moderation Approved; owner account 12232298137, at the owner's request; placed in the Vier Reiche draft (village_muehlfurt, not published; first seven v137, next five v141, last twenty v161), no walk test in Vier Reiche)

Import notes: the meshes import grey and unanchored (set MeshPart.Color to white, anchor; the fire-glow part is dark SmoothPlastic since draft v141 (the fire comes from the game fire kit)); sizes match the specs (1 unit = 1 stud); the front faces -Z in Studio after import.
The uploaded assets contain NO collision (assets/export/*-collision.glb was not uploaded). Placed 2026-12-27 in the Vier Reiche draft (place 76842038277632, v137, not published) as models p067..p073 in village_muehlfurt.Props: MeshPart.Color white, fire-glow Neon (v137), collision as hand-set invisible stand-in Parts (not the spec collision proxies). Checked on screenshots of a Studio playtest; no walk test in Vier Reiche (an earlier walk test with hand-built stand-in parts, not stored in the repo, was done in a blank local test place only). The five later props (handcart, street-lantern, crate-stack, goods-crate, grain-sack) were placed the same day in draft v141 as p074..p078 in the same folder, outdoors near b32, with hand-set invisible stand-in collision Parts; no walk test. The fireplace changed in v141 (PointLight removed, fire from the fire kit). The other twenty (shelf to stall-sides, rows from env-crown-prop-shelf down) were uploaded 2026-12-28 with the owner's yes, checked in a blank local test place (sizes match the specs, MeshPart.Color must be set white) and placed 2026-12-28 in draft v161 as p079..p098 in the same folder, in and around b32; collision is hand-set invisible stand-in Parts in a Collision folder except for the wall-hung tool-set, wall-lantern, banner and bunting (none) and the stall-cover (its two front posts only); screenshots from the Studio edit view, no walk test. Positions and loot note: docs/CROWN-PROPS.md.

| Prop | Asset id |
| --- | --- |
| env-crown-prop-bed | 92474509391989 |
| env-crown-prop-table | 137188061709943 |
| env-crown-prop-chair | 70954399715413 |
| env-crown-prop-fireplace | 117113786569609 |
| env-crown-prop-barrel | 97523117695885 |
| env-crown-prop-market-stall | 73308315382660 |
| env-crown-prop-well | 120875780891149 |
| env-crown-prop-handcart | 91278565464695 |
| env-crown-prop-street-lantern | 114990229756773 |
| env-crown-prop-crate-stack | 101009175764765 |
| env-crown-prop-goods-crate | 115955219263191 |
| env-crown-prop-grain-sack | 70392320597886 |
| env-crown-prop-shelf | 91637303201644 |
| env-crown-prop-bookcase | 93203728274180 |
| env-crown-prop-barrel-rack | 128970423981262 |
| env-crown-prop-bench | 140408527497165 |
| env-crown-prop-oven | 120299067839936 |
| env-crown-prop-workbench | 127058968216312 |
| env-crown-prop-tool-set | 81902581686095 |
| env-crown-prop-bucket | 125709106580775 |
| env-crown-prop-signpost | 93009385832670 |
| env-crown-prop-shop-sign | 97631960628216 |
| env-crown-prop-notice-board | 101742378230898 |
| env-crown-prop-hay-bales | 108794627691496 |
| env-crown-prop-market-table | 91302648990062 |
| env-crown-prop-rope | 104323577613906 |
| env-crown-prop-wall-lantern | 125392120468955 |
| env-crown-prop-banner | 130353706558051 |
| env-crown-prop-pennant | 83181466708703 |
| env-crown-prop-bunting | 115626928955955 |
| env-crown-prop-stall-cover | 83831715204342 |
| env-crown-prop-stall-sides | 97733162388231 |

## Fences, walls and fence gates (uploaded 2026-12-27, moderation Approved; only viewed in a blank Studio place, not placed or walk-tested)

| Module | Asset id |
| --- | --- |
| env-crownfence-wall-low | 73813410032773 |
| env-crownfence-wall-high | 117279037409363 |
| env-crownfence-wall-corner | 133738334098059 |
| env-crownfence-fence | 132056274952668 |
| env-crownfence-fence-high | 135576968242739 |
| env-crownfence-gate | 110935792106982 |
| env-crownfence-gate-arched | 81060795506343 |
| env-crownfence-fence-corner | 117762765776193 |
| env-crownfence-fence-high-half | 115272375054291 |

## House kit (uploaded 2026-12-28, moderation Approved; hut, smithy and barn placed in the Vier Reiche draft, not walk-tested)

| Module | Asset id |
| --- | --- |
| env-crownhouse-corner-post | 135556602600212 |
| env-crownhouse-floor | 128116800319606 |
| env-crownhouse-gable-end | 112484873632852 |
| env-crownhouse-roof-bay | 100030088347436 |
| env-crownhouse-wall-door | 93453882807976 |
| env-crownhouse-wall-open | 91594027688556 |
| env-crownhouse-wall-plaster | 122257012023530 |
| env-crownhouse-wall-stone | 120867865858240 |
| env-crownhouse-wall-timber-brace | 122939851389148 |
| env-crownhouse-wall-timber | 110413479514199 |
| env-crownhouse-wall-window | 127525579970807 |

`env-crownhouse-wall-window`: the current id is the upload of 2026-12-29 (clear panes, moderation Approved); it supersedes 120449618281396.

## Round tower kit (uploaded 2026-12-29, account 12232298137, owner's standing yes for building assets, moderation Approved; uploaded assets carry no collision, the boxes come from tools/studio/crown_wall_data.luau; tried in a scratch Studio scene, not placed in a real map)

| Module | Asset id |
| --- | --- |
| env-crownwall-round-base | 130433406076006 |
| env-crownwall-round-mid | 93773972715908 |
| env-crownwall-round-crown | 77338665551655 |
| env-crownwall-round-roof | 87459132726264 |

## Keep kit (uploaded 2026-12-29, account 12232298137, owner's standing yes for building assets, moderation Approved; uploaded assets carry no collision, the boxes come from tools/studio/crown_wall_data.luau; tried in a scratch Studio scene, not in a real map)

| Module | Asset id |
| --- | --- |
| env-crownwall-keep-base | 78595596394766 |
| env-crownwall-keep-mid | 84277756013822 |
| env-crownwall-keep-crown | 131290702288142 |
| env-crownwall-keep-turret | 101080655197726 |

## Raised keep front (uploaded 2026-12-29, account 12232298137, owner's standing yes for building assets, moderation Approved; uploaded assets carry no collision, the boxes come from tools/studio/crown_wall_data.luau; tried in a scratch Studio scene, not in a real map)

| Module | Asset id |
| --- | --- |
| env-crownwall-keep-plinth | 85763307087922 |
| env-crownwall-keep-stair | 82356516014898 |
| env-crownwall-keep-front-turret | 135912547312717 |
