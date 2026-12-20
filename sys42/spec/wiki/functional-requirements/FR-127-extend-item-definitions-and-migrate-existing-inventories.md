---
id: "FR-127"
type: "functional-requirement"
title: "Extend item definitions and migrate existing inventories"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[QR-001-conserve-items-and-gold]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-124-spatial-inventory-containers-and-persistent-storage]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 27
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Extend item definitions and migrate existing inventories

Parent epic: #24

## User story / scope
Add width, height, rotation, stack limit, category, equip compatibility and optional mass to ItemData; extend #8's versioned instance contract. Import existing count-based inventory and equipped tools without double-counting; use a recoverable overflow stash for legacy items that do not fit.

## Priority / dependencies
P0. #8 owns item identity and schema migration; coordinate rather than implement a second migration.

## Acceptance criteria
- [ ] Every existing definition has valid dimensions and stack rules; old saves preserve logical quantities and existing gear without duplication; migration is idempotent and invalid data is quarantined rather than deleted.

## Verification
Fixture-based migration, quantity conservation, schema validation and repeat migration tests.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #27](https://github.com/RobWin/eldoria/issues/27)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/27#issuecomment-7882795429)
- Product requirements: [[FR-015-define-spatial-item-metadata-and-migrate-inventories]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-007-reproduce-managed-source-and-builds]], [[QR-010-preserve-inventory-invariants-and-atomic-swaps]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-007](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-007)

> [!note] Open points
> Scope and implementation evidence pending review.
