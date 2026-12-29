# Toy orc asset ids

Uploaded 2026-12-28 and 2026-12-29 by the owner account (12232298137) at the owner's request. Sources: tools/gen/toy_orc_landscape.py (95 modules) and tools/gen/toy_orc_buildings.py (20 models), tools/gen/toy_orc_gate.py (15 gate village modules) and tools/gen/toy_orc_plants.py (16 plant modules).

State: all 146 models uploaded in three batches (59, 56, then 31: gate village 15 and plants 16, 2026-12-29); moderation Approved for each.

Studio check in a local test place (orc-testszene.rbxl, outside the repository, never published):
- The 115 models of the first two batches loaded here (the third batch was checked in a scratch test place, see below). Their bounding boxes match the GLB files within 0.06 studs, turned by 180 degrees about Y: place the visual model with an extra yaw of 180 degrees on top of the layout data. Pivot = module pivot.
- MeshParts arrive unanchored, colliding and with a grey Color: set Anchored, CanCollide false and Color white; vertex colours then show.
- Meshes named fire or lava were set to Material Neon and keep their vertex colours.
- First batch: 218 placements of the sample scene and 473 invisible collision boxes.
- Second batch: a village (8 houses with closed door leaves, 5 containers, the broken gatehouse), the gorge group with the lowered drawbridge, and the 24 replacements in rows, with 437 collision boxes. The lava channel is continued by plain placeholder parts that are not kit pieces.
- Third batch (31): all placed in a separate scratch test place; bounding boxes were not measured. Only the gate passage was walked. Hut doors, fire plinths, hedges and mushroom farms are not tried.
- Apart from that gate passage, nothing is walk-tested. Doors, containers, drawbridge movement and lava damage are not tried.

| Module | Asset id | Moderation | Studio |
| --- | --- | --- | --- |
| env-toyorc-anvil | 72211810973556 | Approved | placed in test place |
| env-toyorc-ash-boulder | 93725594146915 | Approved | placed in test place |
| env-toyorc-ash-cave-mouth | 89964865245686 | Approved | placed in test place |
| env-toyorc-barrel | 131412808113295 | Approved | placed in test place |
| env-toyorc-basalt-columns | 139008905468138 | Approved | placed in test place |
| env-toyorc-bone-pile | 124263502039612 | Approved | placed in test place |
| env-toyorc-bone-pit | 117382626046906 | Approved | placed in test place |
| env-toyorc-campfire | 121601682370749 | Approved | placed in test place |
| env-toyorc-catapult | 109950036083096 | Approved | placed in test place |
| env-toyorc-catapult-broken | 136637596775377 | Approved | placed in test place |
| env-toyorc-cauldron | 119769229248663 | Approved | placed in test place |
| env-toyorc-cheval | 89279246012518 | Approved | placed in test place |
| env-toyorc-clan-banner | 98812465481795 | Approved | placed in test place |
| env-toyorc-crate-stack | 81373902172544 | Approved | placed in test place |
| env-toyorc-crystal-red-a | 107261847984291 | Approved | placed in test place |
| env-toyorc-crystal-red-b | 112263138558346 | Approved | placed in test place |
| env-toyorc-crystal-red-c | 126327688220534 | Approved | placed in test place |
| env-toyorc-debris-battle | 101940846202157 | Approved | placed in test place |
| env-toyorc-door-gate-l | 112840137226551 | Approved | placed in test place |
| env-toyorc-door-gate-r | 89497845841233 | Approved | placed in test place |
| env-toyorc-door-hide | 98061009726764 | Approved | placed in test place |
| env-toyorc-door-iron | 87683180971490 | Approved | placed in test place |
| env-toyorc-door-l | 138135385434290 | Approved | placed in test place |
| env-toyorc-door-r | 96563832506842 | Approved | placed in test place |
| env-toyorc-drawbridge | 136450304568528 | Approved | placed in test place |
| env-toyorc-drawbridge-deck | 106589406822947 | Approved | placed in test place |
| env-toyorc-fire-altar | 135781343342560 | Approved | placed in test place |
| env-toyorc-fire-basket | 72823140576123 | Approved | placed in test place |
| env-toyorc-forge-pit | 107480388549030 | Approved | placed in test place |
| env-toyorc-furn-barrel | 97203074602978 | Approved | placed in test place |
| env-toyorc-furn-chest | 126009958471614 | Approved | placed in test place |
| env-toyorc-furn-crate | 119822830441530 | Approved | placed in test place |
| env-toyorc-furn-cupboard | 119146034674777 | Approved | placed in test place |
| env-toyorc-furn-drawers | 100577593299552 | Approved | placed in test place |
| env-toyorc-giant-skull | 140007273123555 | Approved | placed in test place |
| env-toyorc-gibbet-cage | 93634214254141 | Approved | placed in test place |
| env-toyorc-gong | 86761518955027 | Approved | placed in test place |
| env-toyorc-grass-dry-a | 80085393597990 | Approved | placed in test place |
| env-toyorc-grass-dry-b | 76537382976874 | Approved | placed in test place |
| env-toyorc-grass-scorched | 90189448753076 | Approved | placed in test place |
| env-toyorc-ground-ash-a | 113527033335191 | Approved | placed in test place |
| env-toyorc-ground-ash-b | 110641323960457 | Approved | placed in test place |
| env-toyorc-ground-cracked | 117527288523574 | Approved | placed in test place |
| env-toyorc-ground-mound | 108586856976971 | Approved | placed in test place |
| env-toyorc-ground-path | 133628127442998 | Approved | placed in test place |
| env-toyorc-house-chief-hall | 83190032255482 | Approved | placed in test place |
| env-toyorc-house-hut-ribs | 140399815842009 | Approved | placed in test place |
| env-toyorc-house-hut-scrap | 132922541858658 | Approved | placed in test place |
| env-toyorc-house-hut-steep | 112360940589369 | Approved | placed in test place |
| env-toyorc-house-long-hut | 87343963262174 | Approved | placed in test place |
| env-toyorc-house-loot-hut | 115604451632242 | Approved | placed in test place |
| env-toyorc-house-palisade-gate | 138713078009360 | Approved | placed in test place |
| env-toyorc-house-watchtower | 80402774722848 | Approved | placed in test place |
| env-toyorc-iron-gate | 101354305719959 | Approved | placed in test place |
| env-toyorc-lantern-post | 125875470816863 | Approved | placed in test place |
| env-toyorc-lava-crust-end | 74817050107158 | Approved | placed in test place |
| env-toyorc-lava-crust-rock | 115963432973542 | Approved | placed in test place |
| env-toyorc-lava-tee | 104149199783760 | Approved | placed in test place |
| env-toyorc-log-fallen | 104137515884078 | Approved | placed in test place |
| env-toyorc-loot-chest | 83692815131958 | Approved | placed in test place |
| env-toyorc-market-stall | 91008854045720 | Approved | placed in test place |
| env-toyorc-obsidian-ring | 118804558517298 | Approved | placed in test place |
| env-toyorc-obsidian-shards | 110742780066098 | Approved | placed in test place |
| env-toyorc-palisade-broken | 95788676251231 | Approved | placed in test place |
| env-toyorc-palisade-corner | 101595285741040 | Approved | placed in test place |
| env-toyorc-palisade-end | 118525387323653 | Approved | placed in test place |
| env-toyorc-palisade-gate | 137600224195562 | Approved | placed in test place |
| env-toyorc-palisade-straight | 128818810680307 | Approved | placed in test place |
| env-toyorc-palisade-tall | 119560709566967 | Approved | placed in test place |
| env-toyorc-pennant-string | 96006767030050 | Approved | placed in test place |
| env-toyorc-platform | 100499683256960 | Approved | placed in test place |
| env-toyorc-prison-cage | 95093953369014 | Approved | placed in test place |
| env-toyorc-pyre | 107472926431161 | Approved | placed in test place |
| env-toyorc-rampart-broken | 109914156964869 | Approved | placed in test place |
| env-toyorc-rampart-gatehouse | 113775807099427 | Approved | placed in test place |
| env-toyorc-rampart-gatehouse-broken | 96064541077123 | Approved | placed in test place |
| env-toyorc-rampart-stairs | 102787526293704 | Approved | placed in test place |
| env-toyorc-rampart-straight | 76552418618715 | Approved | placed in test place |
| env-toyorc-rampart-tower | 93352761939125 | Approved | placed in test place |
| env-toyorc-ribcage | 93955975787840 | Approved | placed in test place |
| env-toyorc-rock-small | 115552879409657 | Approved | placed in test place |
| env-toyorc-rock-spikes | 98321235636276 | Approved | placed in test place |
| env-toyorc-rope-bridge | 138097235871224 | Approved | placed in test place |
| env-toyorc-rope-railing | 127757600775863 | Approved | placed in test place |
| env-toyorc-rope-railing-end | 105505392041381 | Approved | placed in test place |
| env-toyorc-sacks | 120772264013235 | Approved | placed in test place |
| env-toyorc-scaffold-lift | 102802118142371 | Approved | placed in test place |
| env-toyorc-siege-ram | 84992018409791 | Approved | placed in test place |
| env-toyorc-skull-post | 113807443984250 | Approved | placed in test place |
| env-toyorc-spike-row | 122135476268348 | Approved | placed in test place |
| env-toyorc-spiked-tower | 104119171627580 | Approved | placed in test place |
| env-toyorc-spire-base | 72036557256949 | Approved | placed in test place |
| env-toyorc-spire-crown | 109354876577546 | Approved | placed in test place |
| env-toyorc-spire-shaft | 137217132174327 | Approved | placed in test place |
| env-toyorc-stonework-high | 90611387819767 | Approved | placed in test place |
| env-toyorc-stonework-low | 74736031069052 | Approved | placed in test place |
| env-toyorc-stonework-spiked | 71225515274266 | Approved | placed in test place |
| env-toyorc-stump-axe | 130426818397626 | Approved | placed in test place |
| env-toyorc-sulfur-vent | 97592812875410 | Approved | placed in test place |
| env-toyorc-tent-large | 71126475704493 | Approved | placed in test place |
| env-toyorc-tent-leanto | 133052270471099 | Approved | placed in test place |
| env-toyorc-tent-small | 132687674463557 | Approved | placed in test place |
| env-toyorc-torch-post | 101449256777576 | Approved | placed in test place |
| env-toyorc-totem | 122406413085158 | Approved | placed in test place |
| env-toyorc-tree-burnt | 116745210685005 | Approved | placed in test place |
| env-toyorc-tree-dead-a | 127651410363964 | Approved | placed in test place |
| env-toyorc-tree-dead-b | 108562868939091 | Approved | placed in test place |
| env-toyorc-wagon-burnt | 129153507343908 | Approved | placed in test place |
| env-toyorc-war-drum | 77307938833557 | Approved | placed in test place |
| env-toyorc-war-table | 87018311820858 | Approved | placed in test place |
| env-toyorc-watchtower | 129672604914577 | Approved | placed in test place |
| env-toyorc-watchtower-burnt | 131436959247663 | Approved | placed in test place |
| env-toyorc-watchtower-stone | 115569538265626 | Approved | placed in test place |
| env-toyorc-weapon-rack | 91949824661162 | Approved | placed in test place |
| env-toyorc-winch | 87968211127471 | Approved | placed in test place |
| env-toyorc-gate-tusk | 93434678144253 | Approved | placed in test place |
| env-toyorc-gate-ramp | 93359600576894 | Approved | placed in test place |
| env-toyorc-gate-flank | 123008641364468 | Approved | placed in test place |
| env-toyorc-lookout-horned | 132286543901805 | Approved | placed in test place |
| env-toyorc-banner-tall | 105640519937692 | Approved | placed in test place |
| env-toyorc-fire-plinth | 136822745128713 | Approved | placed in test place |
| env-toyorc-fire-plinth-tall | 74088923064420 | Approved | placed in test place |
| env-toyorc-hut-round-thatch | 133575316845100 | Approved | placed in test place |
| env-toyorc-hut-round-hide | 74799387394221 | Approved | placed in test place |
| env-toyorc-ground-dirt | 82623319543825 | Approved | placed in test place |
| env-toyorc-ground-dirt-edge | 138708194250648 | Approved | placed in test place |
| env-toyorc-ground-dirt-corner | 109417825507252 | Approved | placed in test place |
| env-toyorc-ground-green | 75422619575355 | Approved | placed in test place |
| env-toyorc-tuft-green-a | 131618620911226 | Approved | placed in test place |
| env-toyorc-tuft-green-b | 126086218266196 | Approved | placed in test place |
| env-toyorc-fungus-ember-a | 112164665052320 | Approved | placed in test place |
| env-toyorc-fungus-ember-b | 88107157081981 | Approved | placed in test place |
| env-toyorc-fungus-ash-cluster | 71393435467602 | Approved | placed in test place |
| env-toyorc-fungus-giant | 134354314729967 | Approved | placed in test place |
| env-toyorc-thorn-hedge-straight | 92380792173717 | Approved | placed in test place |
| env-toyorc-thorn-hedge-corner | 87576693921828 | Approved | placed in test place |
| env-toyorc-thorn-hedge-end | 112131780593150 | Approved | placed in test place |
| env-toyorc-thorn-hedge-arch | 132408201732628 | Approved | placed in test place |
| env-toyorc-root-arch | 92677940567000 | Approved | placed in test place |
| env-toyorc-vine-wall-a | 132691770636998 | Approved | placed in test place |
| env-toyorc-vine-wall-b | 134709654764446 | Approved | placed in test place |
| env-toyorc-trophy-tree | 121148158534420 | Approved | placed in test place |
| env-toyorc-pod-plant-a | 107295871036365 | Approved | placed in test place |
| env-toyorc-pod-plant-b | 139706717161649 | Approved | placed in test place |
| env-toyorc-mushroom-farm-a | 137173357263163 | Approved | placed in test place |
| env-toyorc-mushroom-farm-b | 76248928190439 | Approved | placed in test place |
