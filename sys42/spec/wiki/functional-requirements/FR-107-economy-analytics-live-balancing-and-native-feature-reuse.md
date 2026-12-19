---
id: "FR-107"
type: "functional-requirement"
title: "Economy Analytics, Live Balancing and Native Feature Reuse"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-012-measure-and-balance-the-economy]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-008-safely-change-balancing-configuration]]","[[QR-009-protect-data-and-public-documentation]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Should"
lane: "backbone"
order: 7
goal: ["[[GOAL-006-maintain-reliable-and-extensible-gameplay]]"]
delivery: 
delivery-checked: 
---

# Economy Analytics, Live Balancing and Native Feature Reuse

## Player value
Players experience a stable, rewarding economy and understandable progression as Eldoria evolves.

## Requirements
- Evaluate Roblox official feature packages (Core, Bundles, Missions, Season Passes, Engagement Rewards) against existing source; adopt only useful components without a second conflicting persistence system.
- Prefer AnalyticsService, ConfigService and Experiments where supported; no unnecessary external analytics or feature flag backend.
- Record committed gold sources/sinks, item creation/consumption, market health, progression, satisfaction and purchase fairness.
- Version and validate balancing configuration, define safe defaults and rollback, simulate economy before changing live values.
- No experiments targeting children or vulnerable users with pressure or spending manipulation.
## Acceptance criteria
- Economy and progression telemetry is emitted after successful authoritative operations and contains no sensitive player data.
- Invalid config cannot break existing items or transactions; versioned changes can be rolled back.
- A build-vs-reuse decision and proof of concept document actual package coverage and constraints.
## Testing / DoD
Unit tests for event/config mapping, deterministic economy simulations and documented isolated playtests pass; dashboards and platform limitations verified where accessible.
## Priority
P0 for evaluation and instrumentation contracts; P1 for live balancing.

## Child stories
- [ ] #18
- [ ] #19
- [ ] #20

## Delivery trace

- [GitHub issue #7](https://github.com/RobWin/eldoria/issues/7)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/7#issuecomment-7876052195)
- Product requirements: [[FR-012-measure-and-balance-the-economy]]
- Quality goals: [[QR-006-support-accessible-multiplayer-performance]], [[QR-007-reproduce-managed-source-and-builds]], [[QR-008-safely-change-balancing-configuration]], [[QR-009-protect-data-and-public-documentation]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-005](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-005)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
