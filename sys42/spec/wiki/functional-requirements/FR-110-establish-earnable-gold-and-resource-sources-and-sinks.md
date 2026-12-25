---
id: "FR-110"
type: "functional-requirement"
title: "Establish earnable gold and resource sources and sinks"
status: "draft"
created: "2026-12-19"
updated: "2026-12-25"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-007-earn-gold-and-craft-equipment]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-104-item-lifecycle-crafting-and-sustainable-economy]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 10
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Establish earnable gold and resource sources and sinks

Parent epic: #4

## User story
As a player, I want to earn and spend gold through adventures so I can progress without Robux.

## Requirements
Server-owned integer gold balance, configurable reward/cost rules, NPC purchases/sales, repair and crafting sinks. Record committed ledger entries and operation IDs; distinguish transfers from creation/destruction. Track earned and bought gold separately (sale proceeds keep their origin; items bought with bought gold are marked paid items, proposal); Robux to bought gold is one-way ([[DR-016-roblox-native-monetization-policy-and-safe-defaults]]) and disabled.

## Acceptance criteria
- [ ] Rewards and purchases produce correct balances
- [ ] negative amounts, insufficient funds, replay and overflow fail
- [ ] reconnect preserves balance
- [ ] no mandatory premium gate.

## Testing
Arithmetic, conservation, retry, failed save and economy simulation tests.

## Priority / dependencies
P0; coordinate with #2

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; keep implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #10](https://github.com/RobWin/eldoria/issues/10)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/10#issuecomment-7876053669)
- Product requirements: [[FR-007-earn-gold-and-craft-equipment]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-004-preserve-fair-free-player-progression]], [[QR-005-reject-unauthorized-gameplay-mutations]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-002](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-002)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
