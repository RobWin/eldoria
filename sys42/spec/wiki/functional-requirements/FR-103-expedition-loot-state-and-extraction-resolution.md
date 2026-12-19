---
id: "FR-103"
type: "functional-requirement"
title: "Expedition loot state and extraction resolution"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-003-secure-expedition-loot]]","[[FR-014-resume-saved-progression]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "feature"
parent: ["[[FR-101-expedition-and-extraction-loop]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 3
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Expedition loot state and extraction resolution

Parent epic: #1

## Description and player value
Players understand what they risk and can make a meaningful choice about when to leave with their loot.

## Requirements
- Track run-only loot separately from secured inventory.
- Resolve extraction, death, timeout and disconnect on the server.
- Make repeated or concurrent extraction requests idempotent.
- Show a clear extraction timer, contest state and outcome to nearby players.

## Dependencies
- Parent epic #1. Existing inventory/save contract.

## Acceptance criteria
- Successful extraction transfers run loot exactly once into secured storage.
- Failed extraction applies the published loss rule and preserves protected loadout.
- Disconnect/reconnect follows a deterministic recovery rule.
- Two players cannot duplicate a shared reward or extraction payout.

## Testing requirements
- Unit tests for extraction state transitions and item conservation.
- Studio two-client tests for contest, death, duplicate request and reconnect.

## Definition of Done
Rules are documented, server validation is in place, and the acceptance scenarios pass in a disposable place.

## Delivery trace

- [GitHub issue #3](https://github.com/RobWin/eldoria/issues/3)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/3#issuecomment-7876050498)
- Product requirements: [[FR-003-secure-expedition-loot]], [[FR-014-resume-saved-progression]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-001](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-001)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
