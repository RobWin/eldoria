---
id: "BB-004"
type: "building-block"
title: "Shared definitions and procedural models"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","models","current-architecture"]
parent: "[[BB-001-eldoria-game-and-engineering]]"
drivers: ["[[FR-001-customize-fantasy-characters]]","[[FR-005-identify-and-own-equipment]]","[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-005-prefer-component-composition-before-adopting-ecs]]","[[DR-010-treat-assets-as-replaceable-prefabs-with-reviewed-provenance]]"]
uses: ["[[EIF-001-roblox-game-engine-and-player-platform]]"]
location: "src/shared/Eldoria/"
state: "current"
superseded-by: 
---

# Shared definitions and procedural models

## Purpose / Responsibility

Shared Luau modules RaceData, ItemData and CreatureFactory supply catalogs and procedural visual builders. These are source-owned modules, not external packages.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/shared/Eldoria/.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
