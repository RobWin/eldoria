---
id: "BB-044"
type: "building-block"
title: "Adopted SurvivorCore inventory and server port"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","inventory","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-005-identify-and-own-equipment]]","[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-018-transfer-loot-and-store-owned-items]]","[[FR-041-place-and-rotate-rectangular-inventory-items]]","[[FR-042-split-and-merge-compatible-stacks]]","[[QR-001-conserve-items-and-gold]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-018-item-and-recipe-model]]"]
location: "src/server/EldoriaSurvivorCorePort.luau; src/shared/Eldoria/SurvivorCoreAdapter.luau; src/shared/SurvivorCore/systems/Inventory.luau"
state: "current"
superseded-by: 
---

# Adopted SurvivorCore inventory and server port

## Purpose / Responsibility

Port.start registers Eldoria definitions and boots SurvivorCore Inventory. Slot state is the active server mutation owner; legacy counts are a projection. Capacity and stack settings deliberately preserve v1 quantities, overflow/quarantine are in-memory ledgers; not a real spatial grid or durable unique-item store. Root start and upstream client inventory remotes are not used; currently start wires remotes then port destroys them. Full server-only separation is pending.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/server/EldoriaSurvivorCorePort.luau; src/shared/Eldoria/SurvivorCoreAdapter.luau; src/shared/SurvivorCore/systems/Inventory.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
