---
id: "FR-119"
type: "functional-requirement"
title: "Instrument economy and progression with native Roblox AnalyticsService"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-012-measure-and-balance-the-economy]]","[[QR-008-safely-change-balancing-configuration]]","[[QR-009-protect-data-and-public-documentation]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-107-economy-analytics-live-balancing-and-native-feature-reuse]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 19
goal: ["[[GOAL-006-maintain-reliable-and-extensible-gameplay]]"]
delivery: 
delivery-checked: 
---

# Instrument economy and progression with native Roblox AnalyticsService

Parent epic: #7

## User story
As a game designer, I want to detect economic imbalance and gameplay friction so I can improve player experience.

## Requirements
Emit committed sources/sinks, item creation/consumption, market activity, progression funnels and aggregate fairness metrics. Use native analytics where possible; distinguish transfers from sinks; no sensitive data or spending-targeted player profiling.

## Acceptance criteria
- [ ] Events emitted only for authoritative committed actions
- [ ] retries do not inflate metrics where deduplication is supported
- [ ] schema and dashboard verification documented
- [ ] telemetry failure does not block gameplay.

## Testing
Mock event mapping, retry/failure tests, isolated dashboard verification where available.

## Priority / dependencies
P0 contracts; P1 rollout

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; maintain implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #19](https://github.com/RobWin/eldoria/issues/19)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/19#issuecomment-7876067326)
- Product requirements: [[FR-012-measure-and-balance-the-economy]]
- Quality goals: [[QR-008-safely-change-balancing-configuration]], [[QR-009-protect-data-and-public-documentation]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-005](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-005)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
