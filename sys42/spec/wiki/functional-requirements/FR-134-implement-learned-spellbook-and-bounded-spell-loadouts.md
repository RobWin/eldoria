---
id: "FR-134"
type: "functional-requirement"
title: "Implement learned spellbook and bounded spell loadouts"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-022-learn-select-and-cast-spells]]","[[QR-001-conserve-items-and-gold]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-125-modular-equipment-combat-loadouts-and-spellbook]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 34
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Implement learned spellbook and bounded spell loadouts

Parent epic: #25

## User story / scope
Distinguish permanently learned spells, selected spell slots, mana, finite scrolls and rechargeable abilities. Start with four selected slots and a few representative spells; server validates spell eligibility, targeting, cooldown, resource and accepted action. Do not equate scroll use with permanent learning unless explicit.

## Priority / dependencies
P1. #9 owns charge consumption; #25 equipment and quick access first.

## Acceptance criteria
- [ ] Player can learn/select/cast supported spells; exceeding slot limit fails; invalid cast consumes nothing; valid finite use consumes once via #9; learned spell survives reconnect; no exclusive paid power.

## Verification
Selection, cast validation, cooldown, charge replay, persistence and combat playtests.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #34](https://github.com/RobWin/eldoria/issues/34)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/34#issuecomment-7882797642)
- Product requirements: [[FR-022-learn-select-and-cast-spells]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-004-preserve-fair-free-player-progression]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-011-keep-equipment-visuals-and-actions-consistent]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-008](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-008)

> [!note] Open points
> Scope and implementation evidence pending review.
