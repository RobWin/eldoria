---
id: "FR-104"
type: "functional-requirement"
title: "Item Lifecycle, Crafting and Sustainable Economy"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-005-identify-and-own-equipment]]","[[FR-006-use-equipment-with-meaningful-lifecycles]]","[[FR-007-earn-gold-and-craft-equipment]]","[[QR-001-conserve-items-and-gold]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Must"
lane: "backbone"
order: 4
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Item Lifecycle, Crafting and Sustainable Economy

## Player value
Players discover, use, craft and exchange valuable equipment, with meaningful preparation choices and recurring demand created by enjoyable gameplay rather than forced purchases.

## Requirements
- Extend existing item definitions, inventory, gathering, crafting and combat with instance identity, rarity, attributes, durability, consumables, charges, repair and salvage.
- Include limited-use equipment and spell scrolls alongside durable, repairable gear; disclose lifetime before use and retain meaningful permanent progression.
- Establish earnable gold, material sources/sinks and profession-based production; all essential combat gear must be earnable.
- Preserve secured/unsecured loot rules in #1 and #3 and settlement spending in #2.
- Keep gameplay server-authoritative; migrate existing saves without item loss.
## Acceptance criteria
- A player can craft, use, deplete, repair or replace equipment and earn/spend gold without Robux.
- Resource, charge and item conservation hold under retries, concurrent actions and reconnects.
- Early-game equipment remains accessible and durability is balanced by playtests rather than purchase conversion.
## Testing / DoD
Deterministic unit/integration tests, migration tests and a desktop/mobile Studio expedition playtest pass; document item lifecycle and economy rules.
## Priority
P0 for core lifecycle; P1 for professions and balancing.

## Child stories
- [ ] #8
- [ ] #9
- [ ] #10
- [ ] #11

## Delivery trace

- [GitHub issue #4](https://github.com/RobWin/eldoria/issues/4)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/4#issuecomment-7876050910)
- Product requirements: [[FR-005-identify-and-own-equipment]], [[FR-006-use-equipment-with-meaningful-lifecycles]], [[FR-007-earn-gold-and-craft-equipment]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-004-preserve-fair-free-player-progression]], [[QR-005-reject-unauthorized-gameplay-mutations]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-002](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-002)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
