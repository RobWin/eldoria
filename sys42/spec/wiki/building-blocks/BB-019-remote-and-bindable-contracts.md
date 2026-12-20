---
id: "BB-019"
type: "building-block"
title: "Remote and bindable contracts"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]","[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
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

Legacy Eldoria remotes, runtime HotbarRemotes, SurvivorCoreRemotes with selected combat and sprint paths; adopted inventory/harvest/quest input handlers disabled after startup. See guard tests. Explicit server-only boot and centralized authorization remain target.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: ReplicatedStorage.Eldoria.Remotes; ServerStorage bindable events.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.


Current audit: [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
