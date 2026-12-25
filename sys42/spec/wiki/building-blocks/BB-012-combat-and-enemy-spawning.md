---
id: "BB-012"
type: "building-block"
title: "Combat and enemy spawning"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]","[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","combat","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-016-responsive-combat-feedback]]"]
decisions: []
uses: ["[[BB-045-adopted-melee-and-mob-simulation]]","[[BB-022-creature-model-factory-and-archetypes]]","[[BB-023-approved-asset-lookup-and-attachment-contract]]"]
location: "src/server/EldoriaServer.server.luau: onToolAdded, makeEnemy, spawnDefs"
state: "current"
superseded-by: 
---

# Combat and enemy spawning

## Purpose / Responsibility

Adopted Combat and Mobs own melee, enemy blows and damage via the port; [[BB-078-enemy-mind]] owns enemy decisions; Eldoria spawns 14 archetypes and credits loot. See BB-045; no parallel damage path.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaServer.server.luau: onToolAdded, makeEnemy, spawnDefs.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.


Current audit: [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
