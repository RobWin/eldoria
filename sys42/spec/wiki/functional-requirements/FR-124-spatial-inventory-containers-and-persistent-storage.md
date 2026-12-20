---
id: "FR-124"
type: "functional-requirement"
title: "Spatial Inventory, Containers and Persistent Storage"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-016-arrange-items-in-rectangular-inventory-grids]]","[[FR-017-equip-backpacks-and-manage-container-capacity]]","[[FR-018-transfer-loot-and-store-owned-items]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Must"
lane: "backbone"
order: 24
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Spatial Inventory, Containers and Persistent Storage

## Player value
Players make meaningful choices about what they carry and store, without losing items to confusing inventory mechanics.

## Scope and dependencies
Build on #8's identity/migration contract and #2's settlement storage. One authoritative inventory; rectangular grids, bounded stacks, rotation, containers, safe transfers and migration. No nested bags in MVP. Do not duplicate #3 extraction or #12 transaction recovery.

## Priority
P0

## Acceptance criteria
- [ ] A migrated player can gather, arrange, rotate, stack and move items between a backpack and personal stash. Full or invalid destinations leave source intact; capacity shrink and concurrent commands never lose or duplicate value. Desktop/mobile verification and persistence tests pass.
- [ ] All child stories verified; relevant automated tests and disposable Studio playtests pass.

## Definition of Done
Link requirement and quality-goal IDs, target solution strategy, implementation evidence and child stories. Preserve existing source and saves. No production publishing.

## Inventory integration / dependencies
#8 is the canonical item identity and migration dependency. #2 owns settlement storage; #3 owns securing loot; #12 owns cross-profile transaction recovery.

## Child stories
- [ ] #27
- [ ] #28
- [ ] #29
- [ ] #30

## Delivery trace

- [GitHub issue #24](https://github.com/RobWin/eldoria/issues/24)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/24#issuecomment-7882794411)
- Product requirements: [[FR-015-define-spatial-item-metadata-and-migrate-inventories]], [[FR-016-arrange-items-in-rectangular-inventory-grids]], [[FR-017-equip-backpacks-and-manage-container-capacity]], [[FR-018-transfer-loot-and-store-owned-items]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-010-preserve-inventory-invariants-and-atomic-swaps]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-007](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-007)

> [!note] Open points
> Scope and implementation evidence pending review.
