---
id: "FR-138"
type: "functional-requirement"
title: "Evaluate weight, encumbrance and specialty containers"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-024-evaluate-carrying-weight-and-specialty-containers]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-008-safely-change-balancing-configuration]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-126-accessible-inventory-ux-and-survival-carrying-choices]]"]
building-blocks: []
priority: "Could"
lane: "backbone"
order: 38
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Evaluate weight, encumbrance and specialty containers

Parent epic: #26

## User story / scope
Design optional weight computed from actual gear plus carried quantities, configurable thresholds and explicit movement/stamina effects. Evaluate quiver, herb/ore bag with category rules only after base grid is fun. Prototype before adoption; no paid exclusive capacity advantage.

## Priority / dependencies
P2. Core grid UX and equipment verified; #20 balance simulations.

## Acceptance criteria
- [ ] Same item counted exactly once; configured capacity and thresholds validated; no hard lock that prevents returning to safety; playtests justify adoption or record rejection; core grid works without weight feature.

## Verification
Deterministic weight/threshold tests, config rollback, mobility playtests and documented design decision.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #38](https://github.com/RobWin/eldoria/issues/38)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/38#issuecomment-7882799037)
- Product requirements: [[FR-024-evaluate-carrying-weight-and-specialty-containers]]
- Quality goals: [[QR-004-preserve-fair-free-player-progression]], [[QR-008-safely-change-balancing-configuration]], [[QR-012-make-inventory-interaction-accessible-and-understandable]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-009](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-009)

> [!note] Open points
> Scope and implementation evidence pending review.
