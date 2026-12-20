---
id: "BB-008"
type: "building-block"
title: "Inventory and crafting UI"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","inventory","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-023-manage-inventory-across-supported-devices]]","[[FR-049-manage-inventory-without-drag-only-controls]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
decisions: []
uses: ["[[BB-013-legacy-inventory-and-equipment]]","[[BB-018-item-and-recipe-model]]","[[BB-019-remote-and-bindable-contracts]]"]
location: "src/client/EldoriaClient.client.luau"
state: "current"
superseded-by: 
---

# Inventory and crafting UI

## Purpose / Responsibility

Local inventory mirror, crafting panel, notifications and toggle controls; sends CraftRequest and UseItemRequest. Grid layout, equipment preview and touch/gamepad acceptance remain target work.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/client/EldoriaClient.client.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
