---
id: "FR-131"
type: "functional-requirement"
title: "Implement equipment slots and atomic weapon and armor swaps"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-019-equip-weapons-armor-and-accessories]]","[[QR-001-conserve-items-and-gold]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-125-modular-equipment-combat-loadouts-and-spellbook]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 31
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Implement equipment slots and atomic weapon and armor swaps

Parent epic: #25

## User story / scope
Define head/chest/legs/hands/feet, main/off hand, back/belt, neck/rings/trinket/quiver; stage core armor/hands/back first. Validate one- vs two-handed rules; compute stats from equipped instances. Move displaced items into valid inventory locations or reject entire swap.

## Priority / dependencies
P0. #8 and grid inventory foundation; #9 lifecycle remains separate.

## Acceptance criteria
- [ ] Bow/two-handed weapons occupy both hands; sword plus shield works; armor slots reject incompatible items; full bag cannot cause loss; race does not lock professions; server derives stats and validates requests.

## Verification
Equipment compatibility matrix, atomic swap, full-grid, replay, stat and migration tests.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #31](https://github.com/RobWin/eldoria/issues/31)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/31#issuecomment-7882796684)
- Product requirements: [[FR-019-equip-weapons-armor-and-accessories]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-011-keep-equipment-visuals-and-actions-consistent]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-008](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-008)

> [!note] Open points
> Scope and implementation evidence pending review.
