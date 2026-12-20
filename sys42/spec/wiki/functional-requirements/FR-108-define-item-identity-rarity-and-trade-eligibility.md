---
id: "FR-108"
type: "functional-requirement"
title: "Define item identity, rarity and trade eligibility"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-005-identify-and-own-equipment]]","[[QR-001-conserve-items-and-gold]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-007-reproduce-managed-source-and-builds]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-104-item-lifecycle-crafting-and-sustainable-economy]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 8
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Define item identity, rarity and trade eligibility

Parent epic: #4

## User story
As an adventurer, I want meaningful item differences and understandable ownership so I can choose, collect and exchange gear.

## Requirements
Extend existing definitions and inventory; distinguish unique instances from stackable units. Store rarity, attributes, owner, provenance, secured state and trade eligibility; coordinate with #3.

## Acceptance criteria
- [ ] Existing saves migrate without loss or duplicate IDs
- [ ] tooltips show attributes and trade eligibility
- [ ] forged IDs and unauthorized requests fail.

## Testing
Schema, migration, stacking, identity, loot/equip and reconnect tests.

## Priority / dependencies
P0

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; keep implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #8](https://github.com/RobWin/eldoria/issues/8)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/8#issuecomment-7876052650)
- Product requirements: [[FR-005-identify-and-own-equipment]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-005-reject-unauthorized-gameplay-mutations]], [[QR-007-reproduce-managed-source-and-builds]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-002](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-002)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
