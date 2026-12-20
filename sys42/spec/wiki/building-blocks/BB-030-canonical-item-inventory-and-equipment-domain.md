---
id: "BB-030"
type: "building-block"
title: "Canonical item inventory and equipment domain"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","inventory","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-016-arrange-items-in-rectangular-inventory-grids]]","[[FR-017-equip-backpacks-and-manage-container-capacity]]","[[FR-018-transfer-loot-and-store-owned-items]]","[[FR-019-equip-weapons-armor-and-accessories]]","[[FR-021-select-quick-access-actions-and-expedition-loadouts]]","[[FR-041-place-and-rotate-rectangular-inventory-items]]","[[FR-042-split-and-merge-compatible-stacks]]","[[FR-043-replace-backpacks-without-losing-contents]]","[[FR-044-enforce-equipment-slot-and-hand-compatibility]]","[[FR-046-reference-owned-items-in-quick-access-slots]]","[[QR-001-conserve-items-and-gold]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-008-keep-transient-simulation-separate-from-durable-player-state]]"]
uses: ["[[BB-018-item-and-recipe-model]]","[[BB-023-approved-asset-lookup-and-attachment-contract]]","[[EIF-001-roblox-game-engine-and-player-platform]]"]
location: "Target extraction from EldoriaServer; no separate module yet"
state: "target"
superseded-by: 
---

# Canonical item inventory and equipment domain

## Purpose / Responsibility

Stable item instances, spatial containers, transactional moves, typed equipment and charge lifecycle. One authority; migrate existing counts and tools, do not introduce a parallel inventory. Candidate GridPack reference / SurvivorCore / Stoway / InventoryMaker only after evaluation.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **target**. Target means a proposed responsibility, not an implemented module.
- Location: Target extraction from EldoriaServer; no separate module yet.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
