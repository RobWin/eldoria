---
id: "BB-025"
type: "building-block"
title: "World props and pickup visuals"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","assets","current-architecture"]
parent: "[[BB-006-visual-asset-intake-and-model-library]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-018-transfer-loot-and-store-owned-items]]","[[FR-029-discover-optional-landmarks-and-rewards]]","[[QR-007-reproduce-managed-source-and-builds]]"]
decisions: []
uses: ["[[BB-018-item-and-recipe-model]]","[[BB-005-studio-owned-world-and-runtime-objects]]"]
location: "src/server/EldoriaLootChests.server.luau; src/server/EldoriaPickups.server.luau"
state: "current"
superseded-by: 
---

# World props and pickup visuals

## Purpose / Responsibility

Source creates chests and pickup parts for Wood, Stone, Herb, IronOre, Moonpetal, Glowcap. Named areas include HomeBase, Greenvale, Goblin Camp, Old Watchtower, Moon Temple and Silverwood; names and spawn positions do not prove individually inspected castle or terrain assets. Studio world models need a separate inventory.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaLootChests.server.luau; src/server/EldoriaPickups.server.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
