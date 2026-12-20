---
id: "FR-135"
type: "functional-requirement"
title: "Prepare expedition loadouts and preserve secured loot semantics"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-003-secure-expedition-loot]]","[[FR-014-resume-saved-progression]]","[[FR-021-select-quick-access-actions-and-expedition-loadouts]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-125-modular-equipment-combat-loadouts-and-spellbook]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 35
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Prepare expedition loadouts and preserve secured loot semantics

Parent epic: #25

## User story / scope
Provide preparation view in settlement, validate loadout (gear, backpack, consumables, spell slots), create run snapshot/reference without copying inventory, optionally save templates that reference owned items. Do not allow gear swaps to bypass risk rules or secure loot by moving it.

## Priority / dependencies
P0. Equipment and containers; #1/#3 own expedition lifecycle and extraction resolution.

## Acceptance criteria
- [ ] A legal loadout can deploy; missing or invalid references clearly reported; extraction secures only eligible loot exactly once; disconnect does not duplicate items or erase permanent gear.

## Verification
End-to-end prepare/deploy/loot/extract/return and reconnect tests, including stale loadout and capacity constraints.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #35](https://github.com/RobWin/eldoria/issues/35)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/35#issuecomment-7882797989)
- Product requirements: [[FR-003-secure-expedition-loot]], [[FR-014-resume-saved-progression]], [[FR-021-select-quick-access-actions-and-expedition-loadouts]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-010-preserve-inventory-invariants-and-atomic-swaps]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-008](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-008)

> [!note] Open points
> Scope and implementation evidence pending review.
