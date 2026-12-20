---
id: "BB-002"
type: "building-block"
title: "Roblox client presentation"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","client","current-architecture"]
parent: "[[BB-001-eldoria-game-and-engineering]]"
drivers: ["[[FR-023-manage-inventory-across-supported-devices]]","[[FR-026-choose-a-playable-fantasy-race]]","[[FR-049-manage-inventory-without-drag-only-controls]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
decisions: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]","[[DR-009-replicate-authoritative-state-with-bounded-prediction]]"]
uses: ["[[BB-004-shared-definitions-and-procedural-models]]","[[BB-003-roblox-server-gameplay]]"]
location: "src/client/"
state: "current"
superseded-by: 
---

# Roblox client presentation

## Purpose / Responsibility

Three LocalScripts render UI and local weather; the server remains gameplay authority. No reactive UI library is installed.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/client/.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
