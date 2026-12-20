---
id: "BB-003"
type: "building-block"
title: "Roblox server gameplay"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","server","current-architecture"]
parent: "[[BB-001-eldoria-game-and-engineering]]"
drivers: ["[[FR-005-identify-and-own-equipment]]","[[FR-007-earn-gold-and-craft-equipment]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-014-resume-saved-progression]]","[[QR-001-conserve-items-and-gold]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
decisions: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]","[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-005-prefer-component-composition-before-adopting-ecs]]","[[DR-006-use-engine-scheduling-with-bounded-simulation-work]]","[[DR-008-keep-transient-simulation-separate-from-durable-player-state]]"]
uses: ["[[BB-004-shared-definitions-and-procedural-models]]","[[BB-005-studio-owned-world-and-runtime-objects]]","[[BB-006-visual-asset-intake-and-model-library]]","[[EIF-001-roblox-game-engine-and-player-platform]]","[[EIF-002-roblox-datastoreservice]]"]
location: "src/server/"
state: "current"
superseded-by: 
---

# Roblox server gameplay

## Purpose / Responsibility

Six scripts implement the legacy gameplay baseline. Inventory, combat, spawning and harvesting are coupled inside EldoriaServer; child blocks represent responsibilities, not already-extracted services.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
