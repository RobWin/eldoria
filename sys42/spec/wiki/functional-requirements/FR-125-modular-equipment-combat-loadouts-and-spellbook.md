---
id: "FR-125"
type: "functional-requirement"
title: "Modular Equipment, Combat Loadouts and Spellbook"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-019-equip-weapons-armor-and-accessories]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-021-select-quick-access-actions-and-expedition-loadouts]]","[[FR-022-learn-select-and-cast-spells]]","[[QR-001-conserve-items-and-gold]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Must"
lane: "backbone"
order: 25
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Modular Equipment, Combat Loadouts and Spellbook

## Player value
Players visibly customize and equip any race for different combat and exploration strategies.

## Scope and dependencies
Typed armor, hand, back, belt, jewelry and quiver slots; two-handed rules; visually attached equipment; hotbar references; learned spells and bounded spell loadouts. Reuse #9 for charges/durability and #1/#3 for expedition rules. No race/class lock-in.

## Priority
P0 for equipment; P1 for magic

## Acceptance criteria
- [ ] A player can equip armor, one-handed weapon/shield or two-handed weapon, see correct visuals for all four races, select quick actions and prepare a valid expedition loadout. Invalid swaps are atomic; spells and charges remain authoritative.
- [ ] All child stories verified; relevant automated tests and disposable Studio playtests pass.

## Definition of Done
Link requirement and quality-goal IDs, target solution strategy, implementation evidence and child stories. Preserve existing source and saves. No production publishing.

## Inventory integration / dependencies
#24 provides authoritative inventory; #9 owns durability/charges, #1/#3 own expedition lifecycle.

## Child stories
- [ ] #31
- [ ] #32
- [ ] #33
- [ ] #34
- [ ] #35

## Delivery trace

- [GitHub issue #25](https://github.com/RobWin/eldoria/issues/25)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/25#issuecomment-7882794736)
- Product requirements: [[FR-019-equip-weapons-armor-and-accessories]], [[FR-020-display-modular-equipment-on-every-playable-race]], [[FR-021-select-quick-access-actions-and-expedition-loadouts]], [[FR-022-learn-select-and-cast-spells]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-004-preserve-fair-free-player-progression]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-011-keep-equipment-visuals-and-actions-consistent]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-008](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-008)

> [!note] Open points
> Scope and implementation evidence pending review.
