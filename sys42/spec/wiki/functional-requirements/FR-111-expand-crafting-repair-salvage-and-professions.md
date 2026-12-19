---
id: "FR-111"
type: "functional-requirement"
title: "Expand crafting, repair, salvage and professions"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-007-earn-gold-and-craft-equipment]]","[[QR-001-conserve-items-and-gold]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-104-item-lifecycle-crafting-and-sustainable-economy]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 11
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Expand crafting, repair, salvage and professions

Parent epic: #4

## User story
As a crafter, I want to specialize in useful recipes and turn gathered resources into valuable equipment.

## Requirements
Extend current crafting with smithing, woodworking, alchemy and enchanting incrementally; data-driven recipes, stations, progression, repair/recharge and salvage.

## Acceptance criteria
- [ ] One complete recipe per initial profession
- [ ] exact input consumption, no double-spend
- [ ] no profitable unintended salvage loop
- [ ] desktop/touch UI works.

## Testing
Recipe validation, inventory conservation, concurrent crafting, repair and Studio gathering-to-crafting tests.

## Priority / dependencies
P1; lifecycle and gold first

## Definition of Done
Acceptance criteria and automated tests pass; document contracts and limitations; keep implementation plan and verified task checklist in an issue comment. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #11](https://github.com/RobWin/eldoria/issues/11)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/11#issuecomment-7876064794)
- Product requirements: [[FR-007-earn-gold-and-craft-equipment]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-004-preserve-fair-free-player-progression]], [[QR-005-reject-unauthorized-gameplay-mutations]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-002](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-002)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
