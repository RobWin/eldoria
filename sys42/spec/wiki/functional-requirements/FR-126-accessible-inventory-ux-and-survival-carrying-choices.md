---
id: "FR-126"
type: "functional-requirement"
title: "Accessible Inventory UX and Survival Carrying Choices"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-023-manage-inventory-across-supported-devices]]","[[FR-024-evaluate-carrying-weight-and-specialty-containers]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Must"
lane: "backbone"
order: 26
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Accessible Inventory UX and Survival Carrying Choices

## Player value
Players can manage loot quickly on desktop, touch and gamepad while choosing between protection, carrying capacity and mobility.

## Scope and dependencies
Grid UI, character preview, tooltip comparisons, tap-to-act, drag/rotate, auto-placement, quick transfer, hotbar and accessible controller navigation. Weight and specialty containers are later enhancements; tune with #20 rather than adding friction to the MVP.

## Priority
P0 for UI; P2 for weight

## Acceptance criteria
- [ ] Core loot/equip/store/use loop is playable on desktop and touch without drag-only controls, with gamepad navigation verified. UI reflects authoritative state after rejections/reconnect. Carrying constraints are transparent and earnable.
- [ ] All child stories verified; relevant automated tests and disposable Studio playtests pass.

## Definition of Done
Link requirement and quality-goal IDs, target solution strategy, implementation evidence and child stories. Preserve existing source and saves. No production publishing.

## Inventory integration / dependencies
#24/#25 provide authoritative contracts; #20 owns balance configuration.

## Child stories
- [ ] #36
- [ ] #37
- [ ] #38

## Delivery trace

- [GitHub issue #26](https://github.com/RobWin/eldoria/issues/26)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/26#issuecomment-7882795043)
- Product requirements: [[FR-023-manage-inventory-across-supported-devices]], [[FR-024-evaluate-carrying-weight-and-specialty-containers]]
- Quality goals: [[QR-006-support-accessible-multiplayer-performance]], [[QR-010-preserve-inventory-invariants-and-atomic-swaps]], [[QR-011-keep-equipment-visuals-and-actions-consistent]], [[QR-012-make-inventory-interaction-accessible-and-understandable]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-009](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-009)

> [!note] Open points
> Scope and implementation evidence pending review.
