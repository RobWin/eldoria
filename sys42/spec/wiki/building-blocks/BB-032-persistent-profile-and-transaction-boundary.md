---
id: "BB-032"
type: "building-block"
title: "Persistent profile and transaction boundary"
status: "draft"
created: "2026-12-20"
updated: "2026-12-21"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","persistence","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-008-trade-eligible-items]]","[[FR-009-buy-and-sell-items-across-servers]]","[[FR-014-resume-saved-progression]]","[[FR-035-resume-after-a-normal-disconnection]]","[[FR-050-confirm-identical-trade-terms]]","[[FR-051-settle-a-marketplace-sale-once]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-018-durable-recovery-of-confirmed-progress]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-008-keep-transient-simulation-separate-from-durable-player-state]]","[[DR-017-profilestore-adopted-as-eldoria-code-unwired]]"]
uses: ["[[BB-030-canonical-item-inventory-and-equipment-domain]]","[[EIF-002-roblox-datastoreservice]]"]
location: "Target replacement boundary for EldoriaPersistence"
state: "target"
superseded-by: 
---

# Persistent profile and transaction boundary

## Purpose / Responsibility

ProfileStore is selected (ADR-0019, 2026-12-21) and its code is present, modified with an explicit `Start()` lifecycle, and unwired in `src/server/ProfileStore.luau`; Lyra is not selected. Wiring it needs migration and fault-injection proof (#12). Durable ownership, trade and receipt recovery remain Eldoria rules. No wiring or multi-record atomicity inferred; this block stays target.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **target**. Target means a proposed responsibility, not an implemented module.
- Location: Target replacement boundary for EldoriaPersistence.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
