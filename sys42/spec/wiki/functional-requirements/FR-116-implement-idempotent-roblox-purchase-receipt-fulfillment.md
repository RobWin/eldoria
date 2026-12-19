---
id: "FR-116"
type: "functional-requirement"
title: "Implement idempotent Roblox purchase receipt fulfillment"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-010-offer-transparent-optional-purchases]]","[[FR-011-respect-roblox-purchase-and-trading-policies]]","[[QR-002-recover-interrupted-transactions]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-009-protect-data-and-public-documentation]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-106-roblox-native-monetization-and-fair-purchases]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 16
goal: ["[[GOAL-005-earn-voluntary-fair-revenue]]"]
delivery: 
delivery-checked: 
---

# Implement idempotent Roblox purchase receipt fulfillment

Parent epic: #6

## User story
As a buyer, I want purchases delivered reliably without duplicates.

## Requirements
Use documented MarketplaceService receipt APIs and a durable grant/receipt contract integrated with the existing player profile. Do not grant via client notifications; handle retry, offline player and failures.

## Acceptance criteria
- [ ] Same receipt delivered twice grants once
- [ ] failed persistence returns retryable outcome
- [ ] reconnect resolves pending grant
- [ ] unknown IDs fail safely
- [ ] no real purchases in automated tests.

## Testing
Mock receipt, concurrent replay, failure and recovery tests; authorized platform sandbox checks where supported.

## Priority / dependencies
P0 prerequisite for enabling sales

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; maintain implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #16](https://github.com/RobWin/eldoria/issues/16)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/16#issuecomment-7876066322)
- Product requirements: [[FR-010-offer-transparent-optional-purchases]], [[FR-011-respect-roblox-purchase-and-trading-policies]]
- Quality goals: [[QR-002-recover-interrupted-transactions]], [[QR-003-fulfill-purchases-exactly-once]], [[QR-009-protect-data-and-public-documentation]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-004](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-004)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
