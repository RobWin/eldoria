---
id: "FR-130"
type: "functional-requirement"
title: "Unify loot, stash and inventory transfers with durable ownership"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-018-transfer-loot-and-store-owned-items]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-124-spatial-inventory-containers-and-persistent-storage]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 30
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Unify loot, stash and inventory transfers with durable ownership

Parent epic: #24

## User story / scope
Use one server mutation boundary for pickup, drop, loot chest, crafting input/output and personal stash transfer. Distinguish item location from secured state; same-profile transfers preserve identity and use operation IDs. World pickups have a claim contract and failed placement leaves them available.

## Priority / dependencies
P0. Grid and backpack foundation; #2 owns settlement and #3 extraction; #12 owns cross-profile transactions.

## Acceptance criteria
- [ ] Two clients cannot claim the same loot; failed capacity or persistence does not silently delete items; moving loot does not change secured state; stash is authorized and inaccessible remotely unless explicitly allowed.

## Verification
Concurrent pickup, replay, full bag, unauthorized stash, save failure and extraction integration tests.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #30](https://github.com/RobWin/eldoria/issues/30)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/30#issuecomment-7882796384)
- Product requirements: [[FR-018-transfer-loot-and-store-owned-items]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-010-preserve-inventory-invariants-and-atomic-swaps]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-007](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-007)

> [!note] Open points
> Scope and implementation evidence pending review.
