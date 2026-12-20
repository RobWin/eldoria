---
id: "FR-133"
type: "functional-requirement"
title: "Implement quick-access hotbar and active weapon selection"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-021-select-quick-access-actions-and-expedition-loadouts]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-125-modular-equipment-combat-loadouts-and-spellbook]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 33
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Implement quick-access hotbar and active weapon selection

Parent epic: #25

## User story / scope
Use six configurable quick-access references to owned instances/stacks or learned active spells. Bind actions to desktop keys, touch and gamepad; active weapon must obey hand rules. Clear or repair invalid references deterministically when item consumed, moved or sold.

## Priority / dependencies
P0. Equipment foundation; coordinate UI epic #26.

## Acceptance criteria
- [ ] Hotbar creates no storage or copies; depleted consumables cannot be used; stale/forged reference rejected; swapping and action feedback consistent on all supported inputs.

## Verification
Reference invalidation, repeated activation, server cooldown, ownership and device playtests.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #33](https://github.com/RobWin/eldoria/issues/33)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/33#issuecomment-7882797300)
- Product requirements: [[FR-021-select-quick-access-actions-and-expedition-loadouts]]
- Quality goals: [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-006-support-accessible-multiplayer-performance]], [[QR-011-keep-equipment-visuals-and-actions-consistent]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-008](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-008)

> [!note] Open points
> Scope and implementation evidence pending review.
