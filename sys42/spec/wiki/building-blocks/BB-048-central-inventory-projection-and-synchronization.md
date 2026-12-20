---
id: "BB-048"
type: "building-block"
title: "Central inventory projection and synchronization"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","network","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-018-transfer-loot-and-store-owned-items]]","[[FR-023-manage-inventory-across-supported-devices]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]","[[QR-025-reconcile-replicated-views-after-network-disruption]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-019-remote-and-bindable-contracts]]"]
location: "Port.onInventoryChanged, notePushed, replace, forget; Adapter.newInventorySync; EldoriaServer.syncInventory"
state: "current"
superseded-by: 
---

# Central inventory projection and synchronization

## Purpose / Responsibility

Deferred inventory:changed hook batches dirty players; legacy counts projected for UI. Repeated and replacement updates suppressed. This is not a second mutation store; snapshot revisions and gap recovery remain target BB-041. Confirm overflow is not treated as spendable until recovered.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: Port.onInventoryChanged, notePushed, replace, forget; Adapter.newInventorySync; EldoriaServer.syncInventory. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
