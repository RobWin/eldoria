---
id: "BB-005"
type: "building-block"
title: "Studio-owned world and runtime objects"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","world","current-architecture"]
parent: "[[BB-001-eldoria-game-and-engineering]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-004-build-a-persistent-settlement]]","[[FR-029-discover-optional-landmarks-and-rewards]]","[[QR-007-reproduce-managed-source-and-builds]]"]
decisions: []
uses: ["[[EIF-001-roblox-game-engine-and-player-platform]]","[[EIF-003-roblox-asset-service]]"]
location: "Eldoria-original.rbxl; Workspace; unmapped Studio descendants"
state: "current"
superseded-by: 
---

# Studio-owned world and runtime objects

## Purpose / Responsibility

The binary place snapshot preserves the Studio baseline. Rojo uses ignoreUnknownInstances and does not manage Workspace terrain or all descendants. The snapshot contents and current live Studio place were not independently enumerated in this audit.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: Eldoria-original.rbxl; Workspace; unmapped Studio descendants.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
