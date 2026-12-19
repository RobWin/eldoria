---
id: "FR-115"
type: "functional-requirement"
title: "Integrate Roblox-native shop and transparent product catalog"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-010-offer-transparent-optional-purchases]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-009-protect-data-and-public-documentation]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-106-roblox-native-monetization-and-fair-purchases]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 15
goal: ["[[GOAL-005-earn-voluntary-fair-revenue]]"]
delivery: 
delivery-checked: 
---

# Integrate Roblox-native shop and transparent product catalog

Parent epic: #6

## User story
As a player, I want to understand exactly what optional purchases provide before paying.

## Requirements
Evaluate native Roblox Shop, developer products, passes, regional pricing and Bundles/Core. Start with cosmetic products; document price, duration, uses and earnable alternatives. Keep products disabled until configured and approved.

## Acceptance criteria
- [ ] Catalog uses actual applicable Roblox prices
- [ ] exact product benefits are displayed
- [ ] no paid random loot or purchase pressure
- [ ] core gameplay remains free.

## Testing
Mock catalog/price tests and authorized private-place UI checks.

## Priority / dependencies
P1; after core loop

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; maintain implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #15](https://github.com/RobWin/eldoria/issues/15)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/15#issuecomment-7876066048)
- Product requirements: [[FR-010-offer-transparent-optional-purchases]]
- Quality goals: [[QR-003-fulfill-purchases-exactly-once]], [[QR-004-preserve-fair-free-player-progression]], [[QR-009-protect-data-and-public-documentation]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-004](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-004)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
