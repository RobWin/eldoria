---
id: "BB-013"
type: "building-block"
title: "Legacy inventory and equipment"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","inventory","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-005-identify-and-own-equipment]]","[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-016-arrange-items-in-rectangular-inventory-grids]]","[[FR-019-equip-weapons-armor-and-accessories]]","[[QR-001-conserve-items-and-gold]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]"]
decisions: []
uses: ["[[BB-018-item-and-recipe-model]]","[[BB-019-remote-and-bindable-contracts]]","[[BB-023-approved-asset-lookup-and-attachment-contract]]"]
location: "src/server/EldoriaServer.server.luau: inventories, addItem, removeItem, makeToolInstance"
state: "current"
superseded-by: 
---

# Legacy inventory and equipment

## Purpose / Responsibility

Count-based per-player inventory plus Roblox Tool objects. SyncInventory publishes a mirror. Duplicate detection is based on tool name, not stable instance identity. Spatial packing, typed slots, durable ownership and atomic swaps remain target.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaServer.server.luau: inventories, addItem, removeItem, makeToolInstance.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
