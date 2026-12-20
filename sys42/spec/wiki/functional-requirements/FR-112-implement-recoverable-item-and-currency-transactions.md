---
id: "FR-112"
type: "functional-requirement"
title: "Implement recoverable item and currency transactions"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-008-trade-eligible-items]]","[[FR-009-buy-and-sell-items-across-servers]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-105-player-trading-and-cross-server-marketplace]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 12
goal: ["[[GOAL-004-enable-trustworthy-player-exchange]]"]
delivery: 
delivery-checked: 
---

# Implement recoverable item and currency transactions

Parent epic: #5

## User story
As a player, I want my property protected during trades even if the server fails.

## Requirements
Define durable transaction journal/state machine, item reservation/escrow, idempotent per-profile operations, reconciliation and safe cancellation. DataStore updates are per key, not cross-profile atomic; integrate existing session ownership.

## Acceptance criteria
- [ ] Every transition can be replayed
- [ ] failure between debit and credit converges to one committed or compensated outcome
- [ ] no double-spend
- [ ] restart recovery works
- [ ] audit identifies stuck transactions.

## Testing
Fault injection after each durable write, concurrent operations, restart and invariant tests in isolated stores.

## Priority / dependencies
P0 prerequisite for trading

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; keep implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #12](https://github.com/RobWin/eldoria/issues/12)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/12#issuecomment-7876065101)
- Product requirements: [[FR-008-trade-eligible-items]], [[FR-009-buy-and-sell-items-across-servers]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-003](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-003)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
