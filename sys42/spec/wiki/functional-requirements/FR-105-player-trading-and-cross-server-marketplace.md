---
id: "FR-105"
type: "functional-requirement"
title: "Player Trading and Cross-Server Marketplace"
status: "draft"
created: "2026-12-19"
updated: "2026-12-25"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-008-trade-eligible-items]]","[[FR-009-buy-and-sell-items-across-servers]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Should"
lane: "backbone"
order: 5
goal: ["[[GOAL-004-enable-trustworthy-player-exchange]]"]
delivery: 
delivery-checked: 
---

# Player Trading and Cross-Server Marketplace

## Player value
Players specialize, exchange useful loot and materials, and find desirable equipment through a fair player-driven market.

## Requirements
- Direct trade with both players explicitly confirming identical terms.
- Gold-based marketplace listings, purchases, cancellations and searchable attributes; extend to cross-server discovery after direct trading is safe.
- Durable ownership, escrow/reservation, transaction journal and crash recovery; MemoryStore only for ephemeral indexes, MessagingService for hints.
- Separate Robux from earned gold. Owner (2026-12-25, [[DR-016-roblox-native-monetization-policy-and-safe-defaults]]): bought gold may be used in player trade and the marketplace; keep earned and bought gold as separate balances, sale proceeds keep their origin, items bought with bought gold are marked paid items (proposal). Every trade involving paid gold or paid items requires IsPaidItemTradingAllowed for both players, fail closed (proposal); that players without it can still trade earned gold and earned items is UNVERIFIED. No Robux-priced listings, no real-money trade, no Robux-based item exchange until separately verified against current platform rules.
- Enforce applicable PolicyService eligibility, clear item descriptions, anti-fraud controls and rate limits.
## Dependencies
Item lifecycle and currency contracts; #1, #2 and #3 for loot eligibility and persistence.
## Acceptance criteria
- Two players can exchange eligible items exactly once; concurrent purchases cannot double-sell.
- Disconnect or server crash never creates or destroys items or gold outside published fees.
- Marketplace works across servers and rejects invalid, restricted or unsecured items.
## Testing / DoD
Fault-injection, concurrency and two-client/cross-server tests pass in isolated environments. Document transaction invariants and recovery.
## Priority
P1.

## Child stories
- [ ] #12
- [ ] #13
- [ ] #14

## Delivery trace

- [GitHub issue #5](https://github.com/RobWin/eldoria/issues/5)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/5#issuecomment-7876051352)
- Product requirements: [[FR-008-trade-eligible-items]], [[FR-009-buy-and-sell-items-across-servers]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-003](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-003)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
