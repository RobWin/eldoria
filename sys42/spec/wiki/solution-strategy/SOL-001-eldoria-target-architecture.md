---
id: "SOL-001"
type: "solution-strategy"
title: "Eldoria target architecture"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-001-eldoria-vision-and-prd-baseline]]"]
related: []
tags: ["solution-strategy"]
drivers: ["[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-008-safely-change-balancing-configuration]]","[[QR-009-protect-data-and-public-documentation]]","[[GOAL-002-enjoy-repeatable-expeditions]]","[[GOAL-003-develop-a-sustainable-item-economy]]","[[GOAL-004-enable-trustworthy-player-exchange]]","[[GOAL-005-earn-voluntary-fair-revenue]]","[[GOAL-006-maintain-reliable-and-extensible-gameplay]]"]
decisions: ["[[DR-001-adopt-systems42-in-the-game-repository]]"]
state: "target"
superseded-by: 
---

# Eldoria target architecture

## Strategy

## SOL-001
### Expedition, settlement and persistence
Drivers: FR-003/004/013/014, QR-001/002/005/006. Reuse existing inventory and profile. A server-owned run state machine uses stable run/operation IDs and competing terminal transitions for extraction and death. Keep secured and unsecured ownership distinct; persist checkpoints and deterministic recovery. Logout never secures loot. Per-profile mutation and deduplication commit together where supported. Preserve and migrate saves; validate session ownership; storage and upgrades consume authorized secured value only. Studio owns world and unmapped assets, Rojo owns mapped source.
Verification: transition/conservation tests, migration fixtures, failure injection, solo/two-client Studio playtests (#1–#3).

## SOL-002
### Item lifecycle, crafting and economy
Drivers: FR-005–007, QR-001/004/005. Data-driven definitions plus stable unique instances or stacks; ownership, provenance, rarity, secured and trade eligibility. One server mutation boundary validates accepted actions before decrementing durability, charge or consumable. Distinguish broken repairable, finite-use removal, rechargeable and permanent cosmetic items. Integer gold ledger distinguishes transfers and sources/sinks. Recipe inputs and outputs commit together with capacity and profession checks. Avoid duplicating current inventory and crafting.
Verification: migration, replay, invalid-action, conservation, salvage-loop and free progression tests (#4, #8–#11).

## SOL-003
### Recoverable trading and marketplace
Drivers: FR-008/009, QR-001/002/005. DataStore updates are per key, not cross-profile atomic. Define durable journal, immutable terms, reservations, per-participant deduplication, session/fencing checks and reconciliation owner. Prove commit/compensation model with failure injection before enabling trading. Direct trade requires both players confirm identical revision. Cross-server listings are durable; MemoryStore optional transient index, MessagingService notification hint; revalidate at purchase. Offline settlement and cancellation are recoverable. Earned gold only; unknown eligibility fails closed.
Verification: faults after every durable write, concurrent purchase/cancel, stale index and restart/two-server tests (#5, #12–#14).

## SOL-004
### Native Roblox commerce and fair purchases
Drivers: FR-010/011, QR-002/003/004/009. Use approved MarketplaceService, native Shop, Developer Products and passes. Show actual applicable prices and precise contents, usage and duration. Prefer cosmetics and noncompetitive benefits. Persist grant/receipt together or via recoverable journal; acknowledge only after durable grant. Never trust client purchase notifications. PolicyService gates restricted actions; transfers do not imply an approved Robux item market. Sales disabled until approved.
Verification: receipt replay/failure/reconnect, policy mocks, free progression and authorized development tests (#6, #15–#17).

## SOL-005
### Reuse, telemetry and live balancing
Drivers: FR-012, QR-006–009. Inspect official feature packages and current code; adopt only proven compatible functionality, with a single profile owner. Prefer AnalyticsService post-commit events, bounded best effort, no sensitive payloads. Evaluate ConfigService/Experiments; validate versioned bounded settings and rollback without corrupting existing entitlements. Seeded simulations and device/playtest baselines inform balance. No spending-pressure experiments.
Verification: isolated PoC, event mapping and failure, config rollback, simulations and multiplayer measurements (#7, #18–#20).

## SOL-006
### Requirements engineering and publication
Drivers: QR-007/009. Use pinned upstream Systems42 and dashboard under sys42; preserve root agent rules and Rojo boundary. Maintain a single requirement authority: existing Vision/PRD pending migration; typed draft wiki is a reviewed projection. GitHub issue comments hold mutable checklists. Validate schema and all trace links in CI. A public repository and public Pages are permitted after review of history, assets and secrets; no player data or unlicensed content. Static docs deployment is distinct from Roblox publishing.
Verification: clean checkout, upstream lint, trace checks, static export, public repository and Pages approval (#21).


See the [linked strategy document](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md).
