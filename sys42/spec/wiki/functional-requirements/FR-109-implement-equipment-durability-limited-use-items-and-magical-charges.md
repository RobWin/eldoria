---
id: "FR-109"
type: "functional-requirement"
title: "Implement equipment durability, limited-use items and magical charges"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-006-use-equipment-with-meaningful-lifecycles]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-004-preserve-fair-free-player-progression]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-104-item-lifecycle-crafting-and-sustainable-economy]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 9
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Implement equipment durability, limited-use items and magical charges

Parent epic: #4

## User story
As an adventurer, I want to choose between durable and powerful limited-use gear so preparation matters.

## Requirements
Support repairable swords, bows and armor, limited-use weapons, rechargeable special abilities, arrows, scrolls and potions. Only accepted server actions consume resources. Disclose lifetime; preserve permanent progression and cosmetic ownership.

## Acceptance criteria
- [ ] Charges decrement exactly once and never below zero
- [ ] limited-use gear disappears at zero
- [ ] repairable gear follows documented broken-state rules
- [ ] remaining uses and repair cost are visible
- [ ] retry/reconnect cannot restore charges
- [ ] basic equipment is readily earnable.

## Testing
Lifecycle, duplicate/concurrent requests, persistence and Studio melee/ranged/magic tests.

## Priority / dependencies
P0; item identity first

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; keep implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #9](https://github.com/RobWin/eldoria/issues/9)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/9#issuecomment-7876053142)
- Product requirements: [[FR-006-use-equipment-with-meaningful-lifecycles]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-004-preserve-fair-free-player-progression]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-002](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-002)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
