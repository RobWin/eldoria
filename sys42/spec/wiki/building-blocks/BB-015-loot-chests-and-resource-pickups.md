---
id: "BB-015"
type: "building-block"
title: "Loot chests and resource pickups"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","exploration","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-018-transfer-loot-and-store-owned-items]]","[[FR-029-discover-optional-landmarks-and-rewards]]","[[FR-033-separate-carried-loot-from-secured-property]]","[[QR-001-conserve-items-and-gold]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
decisions: []
uses: ["[[BB-013-legacy-inventory-and-equipment]]","[[BB-018-item-and-recipe-model]]","[[BB-019-remote-and-bindable-contracts]]","[[BB-005-studio-owned-world-and-runtime-objects]]"]
location: "src/server/EldoriaLootChests.server.luau; src/server/LootContainerService.luau; src/server/ContainerAccess.luau; src/server/HouseContainers.luau; src/server/ContainerUse.luau; src/server/PlacedContainers.luau; src/server/HouseLootRules.luau; src/shared/Eldoria/HouseLayout.luau; src/shared/Eldoria/HousePieces.luau; src/server/WeaponLoot.luau; src/server/ArmorLoot.luau; src/server/SupplyLoot.luau; src/server/EnemyRankLoot.luau; src/server/EldoriaPickups.server.luau; src/shared/Eldoria/ChestPlacement.luau; src/server/GroundProbe.luau"
state: "current"
superseded-by: 
---

# Loot chests and resource pickups

## Purpose / Responsibility

Procedural chest generation on uncovered, level terrain near a configured spot (ChestPlacement); in a realm place every LootContainer marker guarded by a camp of the run layout gets a chest, plus a random sample of the other markers, and the hub has none ([[BB-071-place-roles-and-realm-run-entry]]). The chest of a guarded site refuses to open, without a roll, until the server reports the guards of that site dead; other chests open at any time. If the realm layout fails, guarded chests stay locked (no camp can clear them), and if the guard links cannot be read every realm chest stays locked. LootContainerService holds the state, guard check, grant and refill of these chests and of the containers HouseContainers builds in the wooden houses at server start (layout by HouseLayout, loot by HouseLootRules; ContainerAccess allows search and container opening only with a line of sight, for house containers also only from inside and in front; at most 3 per house and 150 per server; nothing saved; Lune tests only, unverified in Studio). PlacedContainers gives hand-placed models with the tag EldoriaPlacedContainer the same behaviour through ContainerUse (front side required, counted first under the same cap; Lune tests only, unverified in Studio). Weighted loot table and timed replenishment; WeaponLoot holds the server-only weapon selection for the chest weapon group and for enemy drops ([[BB-012-combat-and-enemy-spawning]]), and in a realm place it favours the weapons of the realm's people (placeholder numbers; whether a realm has the enemies depends on its Studio camps and is unverified); ArmorLoot holds the server-only selection of the nine armor pieces (chest armor group and a separate enemy roll when no weapon dropped, placeholder weights; Lune tests only); SupplyLoot holds the server-only bandage roll of Bandit and Goblin kills (placeholder chances; Lune tests only), and the chest table has a Bandage row; pickups use raycasts and touch/collection logic and exist only in the sandbox role. Bindable bridges feed legacy inventory. These are not a durable extraction system.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaLootChests.server.luau; src/server/LootContainerService.luau; src/server/ContainerAccess.luau; src/server/HouseContainers.luau; src/server/ContainerUse.luau; src/server/PlacedContainers.luau; src/server/HouseLootRules.luau; src/shared/Eldoria/HouseLayout.luau; src/shared/Eldoria/HousePieces.luau; src/server/WeaponLoot.luau; src/server/ArmorLoot.luau; src/server/SupplyLoot.luau; src/server/EnemyRankLoot.luau; src/server/EldoriaPickups.server.luau; src/shared/Eldoria/ChestPlacement.luau; src/server/GroundProbe.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
