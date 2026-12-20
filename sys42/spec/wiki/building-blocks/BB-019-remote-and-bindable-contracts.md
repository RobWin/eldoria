---
id: "BB-019"
type: "building-block"
title: "Remote and bindable contracts"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","network","current-architecture"]
parent: "[[BB-004-shared-definitions-and-procedural-models]]"
drivers: ["[[FR-013-adventure-alone-or-cooperatively]]","[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
decisions: []
uses: ["[[EIF-001-roblox-game-engine-and-player-platform]]"]
location: "ReplicatedStorage.Eldoria.Remotes; ServerStorage bindable events"
state: "current"
superseded-by: 
---

# Remote and bindable contracts

## Purpose / Responsibility

Observed code references CraftRequest, UseItemRequest, SelectRace, SyncInventory, Notify and WeatherChanged. Server bridges include EldoriaLootBridge, EldoriaPickupCollected, EldoriaInventoryChanged and EldoriaRaceChanged. Remotes live in the Studio snapshot; exact live instance types and hierarchy need audit.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: ReplicatedStorage.Eldoria.Remotes; ServerStorage bindable events.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
