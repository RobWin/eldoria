---
id: "FR-113"
type: "functional-requirement"
title: "Implement secure direct player trading"
status: "draft"
created: "2026-12-19"
updated: "2026-12-25"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-008-trade-eligible-items]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-105-player-trading-and-cross-server-marketplace]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 13
goal: ["[[GOAL-004-enable-trustworthy-player-exchange]]"]
delivery: 
delivery-checked: 
---

# Implement secure direct player trading

Parent epic: #5

## User story
As a player, I want to exchange eligible equipment and materials with another player so we can cooperate.

## Requirements
Same-server trade using earned or bought gold (ADR 0018 amendment 2026-12-25; both players need IsPaidItemTradingAllowed when paid gold or items are involved, fail closed, proposal; earned-only trade without it is unverified); both parties see and confirm identical offer revision; edits invalidate confirmation; validate ownership, secured state, reservations and PolicyService restrictions.

## Acceptance criteria
- [ ] Both parties confirm same revision and exchange exactly once
- [ ] edits reset confirmations
- [ ] restricted items rejected
- [ ] cancel/disconnect cannot lose or duplicate value.

## Testing
Two-client tests, offer revision, adversarial remote tests, transaction recovery.

## Priority / dependencies
P1; transaction and item contracts first

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; keep implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #13](https://github.com/RobWin/eldoria/issues/13)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/13#issuecomment-7876065453)
- Product requirements: [[FR-008-trade-eligible-items]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-003](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-003)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
