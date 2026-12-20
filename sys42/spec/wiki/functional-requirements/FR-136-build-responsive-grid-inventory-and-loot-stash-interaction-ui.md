---
id: "FR-136"
type: "functional-requirement"
title: "Build responsive grid inventory and loot/stash interaction UI"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-023-manage-inventory-across-supported-devices]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-126-accessible-inventory-ux-and-survival-carrying-choices]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 36
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Build responsive grid inventory and loot/stash interaction UI

Parent epic: #26

## User story / scope
Create desktop grid/character/details layout and mobile tabs; preview fit/rotation, drag, tap Move/Equip/Use/Drop, stack split, deterministic auto-sort and quick transfer. Use client prediction only for visual feedback, server revisions reconcile authoritative result. Explicit confirmation for destructive drop when appropriate.

## Priority / dependencies
P0. Grid and transfer contracts; #24/#25.

## Acceptance criteria
- [ ] All essential actions work without dragging on touch and gamepad; rejected/stale actions restore correct state and show reason; no UI-only item copies; full bag offers understandable options.

## Verification
Interaction tests, mocked remote rejection/out-of-order updates and desktop/mobile/gamepad Studio screenshots.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #36](https://github.com/RobWin/eldoria/issues/36)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/36#issuecomment-7882798348)
- Product requirements: [[FR-023-manage-inventory-across-supported-devices]]
- Quality goals: [[QR-006-support-accessible-multiplayer-performance]], [[QR-010-preserve-inventory-invariants-and-atomic-swaps]], [[QR-012-make-inventory-interaction-accessible-and-understandable]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-009](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-009)

> [!note] Open points
> Scope and implementation evidence pending review.
