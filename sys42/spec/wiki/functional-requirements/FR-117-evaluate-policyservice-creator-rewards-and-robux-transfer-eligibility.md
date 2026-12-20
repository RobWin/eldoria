---
id: "FR-117"
type: "functional-requirement"
title: "Evaluate PolicyService, Creator Rewards and Robux transfer eligibility"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-011-respect-roblox-purchase-and-trading-policies]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-009-protect-data-and-public-documentation]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-106-roblox-native-monetization-and-fair-purchases]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 17
goal: ["[[GOAL-005-earn-voluntary-fair-revenue]]"]
delivery: 
delivery-checked: 
---

# Evaluate PolicyService, Creator Rewards and Robux transfer eligibility

Parent epic: #6

## User story
As a player, I want fair and compliant purchase and trade options.

## Requirements
Verify current official rules and APIs for paid-item trading, regional/age restrictions, native transfers, creator revenue share, Creator Rewards, subscriptions and private servers. Robux transfer is not presumed to authorize an item marketplace. Keep gold separate and no paid-item exchange unless explicitly permitted.

## Acceptance criteria
- [ ] ADR cites current official docs and records eligibility, restrictions, failure modes and approved scope
- [ ] policy failures default to safe behavior
- [ ] no unapproved transfer integration.

## Testing
Mock restricted/unknown policy cases; verify platform capabilities in authorized development environment.

## Priority / dependencies
P0 research gate

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; maintain implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #17](https://github.com/RobWin/eldoria/issues/17)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/17#issuecomment-7876066689)
- Product requirements: [[FR-011-respect-roblox-purchase-and-trading-policies]]
- Quality goals: [[QR-003-fulfill-purchases-exactly-once]], [[QR-004-preserve-fair-free-player-progression]], [[QR-009-protect-data-and-public-documentation]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-004](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-004)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.


## Current implementation evidence

Pure server PolicyGate and Lune cases in PR #53; no runtime purchase flow or platform call wired. [[DR-016-roblox-native-monetization-policy-and-safe-defaults]]. All sales remain disabled until product-level review and durable fulfillment (#12/#16).
