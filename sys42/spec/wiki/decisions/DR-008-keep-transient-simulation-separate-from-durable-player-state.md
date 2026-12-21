---
id: "DR-008"
type: "decision-record"
title: "Keep transient simulation separate from durable player state"
status: "draft"
created: "2026-12-20"
updated: "2026-12-21"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-003-secure-expedition-loot]]","[[FR-005-identify-and-own-equipment]]","[[FR-008-trade-eligible-items]]","[[FR-009-buy-and-sell-items-across-servers]]","[[FR-014-resume-saved-progression]]","[[FR-033-separate-carried-loot-from-secured-property]]","[[FR-035-resume-after-a-normal-disconnection]]","[[FR-050-confirm-identical-trade-terms]]","[[FR-051-settle-a-marketplace-sale-once]]","[[FR-053-fulfill-verified-purchase-receipts-once]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-018-durable-recovery-of-confirmed-progress]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
tags: ["decision-record","persistence"]
aliases: ["ADR-0010"]
kind: "architecture"
drivers: ["[[FR-003-secure-expedition-loot]]","[[FR-005-identify-and-own-equipment]]","[[FR-008-trade-eligible-items]]","[[FR-009-buy-and-sell-items-across-servers]]","[[FR-014-resume-saved-progression]]","[[FR-033-separate-carried-loot-from-secured-property]]","[[FR-035-resume-after-a-normal-disconnection]]","[[FR-050-confirm-identical-trade-terms]]","[[FR-051-settle-a-marketplace-sale-once]]","[[FR-053-fulfill-verified-purchase-receipts-once]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-018-durable-recovery-of-confirmed-progress]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
---

# ADR 0010: Keep transient simulation separate from durable player state

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Current direct GetAsync/SetAsync profile path lacks proven session fencing and cross-profile recovery.

## Decision drivers

FR-003, FR-005, FR-008, FR-009, FR-014, FR-033, FR-035, FR-050, FR-051, FR-053; QR-001, QR-002, QR-003, QR-018, QR-021. See linked delivery issues [#3](https://github.com/RobWin/eldoria/issues/3), [#8](https://github.com/RobWin/eldoria/issues/8), [#12](https://github.com/RobWin/eldoria/issues/12), [#14](https://github.com/RobWin/eldoria/issues/14), [#16](https://github.com/RobWin/eldoria/issues/16), [#27](https://github.com/RobWin/eldoria/issues/27), [#30](https://github.com/RobWin/eldoria/issues/30).

## Decision

Maintain active authoritative state in memory and persist versioned serializable profiles with one session ownership/fencing scheme. ProfileStore is selected as the persistence store and its code is adopted unwired ([ADR 0019](0019-profilestore-adopted-as-eldoria-code.md), 2026-12-21); Lyra is not selected as primary store. Wiring it still requires the same fault matrix, which is a #12 gate and not yet met. Use bounded autosave/checkpoints for noncritical progress; critical acknowledged ownership, trade and receipt transitions must be durably committed or recoverable before confirmation. Explicit transaction states, reservations, idempotency and reconciliation for multi-profile changes. MemoryStore is temporary index/coordination, MessagingService hints only. Never persist Instances or every simulation tick.

## Alternatives considered

Save per frame/action indiscriminately (quota/latency); cache as durable authority (loss); two profile frameworks (split ownership); generic event sourcing for all state (complexity).

## Consequences and verification

Distinguish local acceptance from durable confirmation. Test session conflict, throttling, retry, crash at each transition, schema migration and offline recovery. Preserve legacy saves; never test production data.

## Migration and delivery

Apply in small verified slices within [#3](https://github.com/RobWin/eldoria/issues/3), [#8](https://github.com/RobWin/eldoria/issues/8), [#12](https://github.com/RobWin/eldoria/issues/12), [#14](https://github.com/RobWin/eldoria/issues/14), [#16](https://github.com/RobWin/eldoria/issues/16), [#27](https://github.com/RobWin/eldoria/issues/27), [#30](https://github.com/RobWin/eldoria/issues/30). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0010-keep-transient-simulation-separate-from-durable-player-state.md)
