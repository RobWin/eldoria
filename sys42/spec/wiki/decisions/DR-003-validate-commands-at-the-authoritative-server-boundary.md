---
id: "DR-003"
type: "decision-record"
title: "Validate commands at the authoritative server boundary"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[FR-041-place-and-rotate-rectangular-inventory-items]]","[[FR-044-enforce-equipment-slot-and-hand-compatibility]]","[[FR-048-consume-spell-resources-only-on-accepted-casts]]","[[FR-050-confirm-identical-trade-terms]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
tags: ["decision-record","security"]
aliases: ["ADR-0005"]
kind: "architecture"
drivers: ["[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[FR-041-place-and-rotate-rectangular-inventory-items]]","[[FR-044-enforce-equipment-slot-and-hand-compatibility]]","[[FR-048-consume-spell-resources-only-on-accepted-casts]]","[[FR-050-confirm-identical-trade-terms]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
---

# ADR 0005: Validate commands at the authoritative server boundary

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Clients and network-owned physics can be manipulated; a typed remote alone is not trust.

## Decision drivers

FR-030, FR-031, FR-038, FR-041, FR-044, FR-048, FR-050; QR-005, QR-010, QR-021. See linked delivery issues [#9](https://github.com/RobWin/eldoria/issues/9), [#12](https://github.com/RobWin/eldoria/issues/12), [#28](https://github.com/RobWin/eldoria/issues/28), [#30](https://github.com/RobWin/eldoria/issues/30), [#31](https://github.com/RobWin/eldoria/issues/31), [#34](https://github.com/RobWin/eldoria/issues/34).

## Decision

Remote handlers accept intent, not damage, balances, ownership or final position. Validate types, bounded lengths/counts, finite numbers, identity, authorization, authoritative spatial/temporal conditions and rate limits. Derive damage, loot and prices on server. For critical mutations use scoped operation IDs, expected revisions when appropriate, bounded deduplication and a plan-then-commit non-yielding local mutation or explicit durable transaction. Publish outcomes only after acceptance. Never trust a client-supplied player ID or physics contact alone.

## Alternatives considered

Trust client values (exploitable); duplicate validations in unrelated handlers (inconsistent); send all operations through a universal bus (unnecessary).

## Consequences and verification

Use typed command contracts, rejection codes and targeted telemetry without player secrets. Test forged/stale/repeated requests and conflicting mutations. Server-side semantic validation remains required even if Roblox engine authority is enabled.

## Migration and delivery

Apply in small verified slices within [#9](https://github.com/RobWin/eldoria/issues/9), [#12](https://github.com/RobWin/eldoria/issues/12), [#28](https://github.com/RobWin/eldoria/issues/28), [#30](https://github.com/RobWin/eldoria/issues/30), [#31](https://github.com/RobWin/eldoria/issues/31), [#34](https://github.com/RobWin/eldoria/issues/34). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0005-validate-commands-at-the-authoritative-server-boundary.md)
