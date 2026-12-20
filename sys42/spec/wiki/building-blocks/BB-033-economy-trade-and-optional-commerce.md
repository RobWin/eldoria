---
id: "BB-033"
type: "building-block"
title: "Economy trade and optional commerce"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","trading","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-007-earn-gold-and-craft-equipment]]","[[FR-008-trade-eligible-items]]","[[FR-009-buy-and-sell-items-across-servers]]","[[FR-010-offer-transparent-optional-purchases]]","[[FR-011-respect-roblox-purchase-and-trading-policies]]","[[FR-050-confirm-identical-trade-terms]]","[[FR-051-settle-a-marketplace-sale-once]]","[[FR-052-disclose-optional-purchase-terms]]","[[FR-053-fulfill-verified-purchase-receipts-once]]","[[FR-054-record-committed-economy-flows]]","[[QR-001-conserve-items-and-gold]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-019-safe-free-player-progression]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-008-keep-transient-simulation-separate-from-durable-player-state]]","[[DR-016-roblox-native-monetization-policy-and-safe-defaults]]"]
uses: ["[[BB-030-canonical-item-inventory-and-equipment-domain]]","[[BB-032-persistent-profile-and-transaction-boundary]]"]
location: "Target domain; issues #4–#17"
state: "target"
superseded-by: 
---

# Economy trade and optional commerce

## Purpose / Responsibility

Earnable gold, crafting sources/sinks, mutual trade, cross-server marketplace, transparent optional purchases. MarketplaceService, PolicyService, MemoryStore/MessagingService and AnalyticsService are proposed platform integration, not current runtime imports.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **target**. Target means a proposed responsibility, not an implemented module.
- Location: Target domain; issues #4–#17.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.


Pure PolicyGate is implemented as a server module; the commerce building block remains target until actual authorization and receipt integration are verified.
