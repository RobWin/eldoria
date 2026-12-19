---
id: "FR-120"
type: "functional-requirement"
title: "Implement versioned economy configuration and deterministic balancing simulations"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-012-measure-and-balance-the-economy]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-008-safely-change-balancing-configuration]]","[[QR-009-protect-data-and-public-documentation]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-107-economy-analytics-live-balancing-and-native-feature-reuse]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 20
goal: ["[[GOAL-006-maintain-reliable-and-extensible-gameplay]]"]
delivery: 
delivery-checked: 
---

# Implement versioned economy configuration and deterministic balancing simulations

Parent epic: #7

## User story
As a player, I want stable item values and fair progression as the game evolves.

## Requirements
Evaluate ConfigService and Experiments; validate bounded durability, charges, repair costs, loot rates and fees. Use config versions and rollback, preserve existing item contracts; simulate supply/sinks and playtest before changes. No experiments designed to pressure purchases.

## Acceptance criteria
- [ ] Invalid config falls back safely
- [ ] rollback and version compatibility tested
- [ ] repeatable simulation detects excess inflation and resource loops
- [ ] balance decisions use fun and fairness metrics.

## Testing
Deterministic simulation, config validation, rollback, migration and playtest.

## Priority / dependencies
P1

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; maintain implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #20](https://github.com/RobWin/eldoria/issues/20)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/20#issuecomment-7876067732)
- Product requirements: [[FR-012-measure-and-balance-the-economy]]
- Quality goals: [[QR-004-preserve-fair-free-player-progression]], [[QR-008-safely-change-balancing-configuration]], [[QR-009-protect-data-and-public-documentation]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-005](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-005)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
