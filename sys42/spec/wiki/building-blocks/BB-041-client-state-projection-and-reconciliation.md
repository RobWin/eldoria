---
id: "BB-041"
type: "building-block"
title: "Client state projection and reconciliation"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: []
tags: ["building-block","network","target-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-021-select-quick-access-actions-and-expedition-loadouts]]","[[FR-023-manage-inventory-across-supported-devices]]","[[FR-049-manage-inventory-without-drag-only-controls]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]","[[QR-016-responsive-combat-feedback]]","[[QR-025-reconcile-replicated-views-after-network-disruption]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-009-replicate-authoritative-state-with-bounded-prediction]]"]
uses: ["[[BB-019-remote-and-bindable-contracts]]"]
location: "Target: client/controllers and shared/contracts"
state: "target"
superseded-by: 
---

# Client state projection and reconciliation

## Purpose / Responsibility

Owner-scoped snapshots/deltas, monotonic revisions and resync; local presentation prediction only, no client grants. Coordinate server publication contract, not a duplicate inventory. Tolerate streaming.

## Interfaces

Use the explicit dependencies in the native white-box projection. The block is a responsibility boundary, not a mandatory separate package.

## Evidence and location

Target: client/controllers and shared/contracts. Proposed, not implemented. See linked decisions and requirements.

## Quality / Performance

Verify linked quality scenarios before marking implementation current.
