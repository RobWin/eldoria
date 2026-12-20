---
id: "BB-039"
type: "building-block"
title: "Authoritative command boundary"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: []
tags: ["building-block","security","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[FR-041-place-and-rotate-rectangular-inventory-items]]","[[FR-048-consume-spell-resources-only-on-accepted-casts]]","[[FR-050-confirm-identical-trade-terms]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-009-replicate-authoritative-state-with-bounded-prediction]]"]
uses: ["[[BB-030-canonical-item-inventory-and-equipment-domain]]","[[BB-034-ranged-combat-magic-and-ability-lifecycle]]","[[BB-032-persistent-profile-and-transaction-boundary]]","[[BB-041-client-state-projection-and-reconciliation]]"]
location: "Target: server/infrastructure/networking; shared/contracts"
state: "target"
superseded-by: 
---

# Authoritative command boundary

## Purpose / Responsibility

Accept typed intent, validate server-side, bound request rate, route to the single domain mutation owner, return rejection/result. Scope retries and revisions for critical operations. No extra gameplay state.

## Interfaces

Use the explicit dependencies in the native white-box projection. The block is a responsibility boundary, not a mandatory separate package.

## Evidence and location

Target: server/infrastructure/networking; shared/contracts. Proposed, not implemented. See linked decisions and requirements.

## Quality / Performance

Verify linked quality scenarios before marking implementation current.
