---
id: "FR-128"
type: "functional-requirement"
title: "Implement deterministic grid placement, rotation and stack operations"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-016-arrange-items-in-rectangular-inventory-grids]]","[[QR-001-conserve-items-and-gold]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-124-spatial-inventory-containers-and-persistent-storage]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 28
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Implement deterministic grid placement, rotation and stack operations

Parent epic: #24

## User story / scope
Implement engine-independent rectangular grid fit, collision, bounds, 90-degree rotation, deterministic auto-placement, move, split and merge. Model each item or stack once with a stable location; all commands validated server-side.

## Priority / dependencies
P0. #8 and item-definition extension.

## Acceptance criteria
- [ ] Valid move/rotate/split/merge preserves quantity; overlaps, out-of-bounds, nonrotatable items and overstacking reject atomically; full-grid pickup leaves loot at source; fragmented space is handled correctly.

## Verification
Table-driven and seeded randomized invariant tests including rectangular rotation, exact fits and full grids.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #28](https://github.com/RobWin/eldoria/issues/28)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/28#issuecomment-7882795768)
- Product requirements: [[FR-016-arrange-items-in-rectangular-inventory-grids]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-010-preserve-inventory-invariants-and-atomic-swaps]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-007](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-007)

> [!note] Open points
> Scope and implementation evidence pending review.
