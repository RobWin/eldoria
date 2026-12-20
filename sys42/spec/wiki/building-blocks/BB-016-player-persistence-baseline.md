---
id: "BB-016"
type: "building-block"
title: "Player persistence baseline"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","persistence","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-014-resume-saved-progression]]","[[FR-035-resume-after-a-normal-disconnection]]","[[QR-002-recover-interrupted-transactions]]","[[QR-018-durable-recovery-of-confirmed-progress]]"]
decisions: []
uses: ["[[BB-013-legacy-inventory-and-equipment]]","[[BB-014-race-application]]","[[EIF-002-roblox-datastoreservice]]"]
location: "src/server/EldoriaPersistence.server.luau"
state: "current"
superseded-by: 
---

# Player persistence baseline

## Purpose / Responsibility

Direct DataStoreService GetDataStore, GetAsync/SetAsync path stores Inventory, Race, EquippedTools, Position, SavedAt. Event bridges capture state. No session-locking, durable multi-key trade or proven crash-recovery guarantee; evaluate ProfileStore OR Lyra.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaPersistence.server.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
