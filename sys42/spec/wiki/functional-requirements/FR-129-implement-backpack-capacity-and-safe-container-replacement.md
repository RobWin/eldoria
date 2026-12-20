---
id: "FR-129"
type: "functional-requirement"
title: "Implement backpack capacity and safe container replacement"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-017-equip-backpacks-and-manage-container-capacity]]","[[QR-001-conserve-items-and-gold]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-124-spatial-inventory-containers-and-persistent-storage]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 29
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Implement backpack capacity and safe container replacement

Parent epic: #24

## User story / scope
Model base pouch, equipped backpack, personal storage and capacity rules; start with 4x3, 6x5 and 8x7 examples as provisional. No arbitrary nested bags. Explicit repacking or reject when a smaller backpack cannot contain items. Empty unequipped bags may be stored.

## Priority / dependencies
P0. Grid operations and #25 equipment integration.

## Acceptance criteria
- [ ] Changing bag never silently deletes or drops property; replacing with smaller bag succeeds only after valid repack or explicitly authorized transfer; bag cannot contain itself; capacity is derived from server-owned equipment.

## Verification
Capacity reduction, packing, replacement, ownership, self-reference and reconnect tests.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #29](https://github.com/RobWin/eldoria/issues/29)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/29#issuecomment-7882796070)
- Product requirements: [[FR-017-equip-backpacks-and-manage-container-capacity]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-010-preserve-inventory-invariants-and-atomic-swaps]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-007](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-007)

> [!note] Open points
> Scope and implementation evidence pending review.
