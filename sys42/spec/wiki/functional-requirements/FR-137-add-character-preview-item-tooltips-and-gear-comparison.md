---
id: "FR-137"
type: "functional-requirement"
title: "Add character preview, item tooltips and gear comparison"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-023-manage-inventory-across-supported-devices]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-126-accessible-inventory-ux-and-survival-carrying-choices]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 37
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Add character preview, item tooltips and gear comparison

Parent epic: #26

## User story / scope
Use ViewportFrame or supported preview; compare compatible slots, damage/protection, dimensions, rarity, charges, durability and secured/trade status. Show text/icon alongside rarity color; avoid overclaiming stats.

## Priority / dependencies
P0. #25 gear rendering, #8 definitions and #9 lifecycle.

## Acceptance criteria
- [ ] Accurate comparison for equipped and candidate gear; remaining uses, blocked equip and space requirements visible; all four races preview correctly; touch accessible, no hover-only critical detail.

## Verification
Snapshot/formatting tests, four-race screenshot review, touch usability checks.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #37](https://github.com/RobWin/eldoria/issues/37)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/37#issuecomment-7882798681)
- Product requirements: [[FR-023-manage-inventory-across-supported-devices]]
- Quality goals: [[QR-006-support-accessible-multiplayer-performance]], [[QR-011-keep-equipment-visuals-and-actions-consistent]], [[QR-012-make-inventory-interaction-accessible-and-understandable]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-009](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-009)

> [!note] Open points
> Scope and implementation evidence pending review.
