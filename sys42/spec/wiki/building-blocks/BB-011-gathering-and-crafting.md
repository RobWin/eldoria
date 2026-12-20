---
id: "BB-011"
type: "building-block"
title: "Gathering and crafting"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","crafting","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-007-earn-gold-and-craft-equipment]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[QR-001-conserve-items-and-gold]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
decisions: []
uses: ["[[BB-013-legacy-inventory-and-equipment]]","[[BB-018-item-and-recipe-model]]","[[BB-019-remote-and-bindable-contracts]]"]
location: "src/server/EldoriaServer.server.luau: setupNode, CraftRequest, UseItemRequest"
state: "current"
superseded-by: 
---

# Gathering and crafting

## Purpose / Responsibility

Resource node harvesting, recipe checks and consumable handling use ItemData and shared inventory state. No production profession or gold-ledger service exists yet.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaServer.server.luau: setupNode, CraftRequest, UseItemRequest.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
