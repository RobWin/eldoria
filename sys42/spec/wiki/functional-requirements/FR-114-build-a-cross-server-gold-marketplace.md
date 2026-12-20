---
id: "FR-114"
type: "functional-requirement"
title: "Build a cross-server gold marketplace"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-009-buy-and-sell-items-across-servers]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-006-support-accessible-multiplayer-performance]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-105-player-trading-and-cross-server-marketplace]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 14
goal: ["[[GOAL-004-enable-trustworthy-player-exchange]]"]
delivery: 
delivery-checked: 
---

# Build a cross-server gold marketplace

Parent epic: #5

## User story
As a player, I want to discover and buy listed gear even when sellers are offline.

## Requirements
Add fixed-price listings, search by attributes, escrow, cancel, expiry, purchase and durable settlement. DataStore is authority; MemoryStore optional transient index and MessagingService invalidation hints. No Robux exchange.

## Acceptance criteria
- [ ] Offline seller gets gold exactly once
- [ ] concurrent buyers cannot double-sell
- [ ] stale listing and cancellation handled
- [ ] fees explicit
- [ ] cross-server recovery works.

## Testing
Cross-server tests, concurrent buys, stale index, cancellation and fault injection.

## Priority / dependencies
P1; direct trade and durable transactions first

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; keep implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #14](https://github.com/RobWin/eldoria/issues/14)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/14#issuecomment-7876065784)
- Product requirements: [[FR-009-buy-and-sell-items-across-servers]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-006-support-accessible-multiplayer-performance]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-003](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-003)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
