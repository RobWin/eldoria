---
id: "FR-015"
type: "functional-requirement"
title: "Define spatial item metadata and migrate inventories"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-127-extend-item-definitions-and-migrate-existing-inventories]]"]
tags: ["functional-requirement","inventory","persistence"]
stereotype: "prose"
level: "feature"
parent: []
building-blocks: []
priority: "Must"
lane: "backbone"
order: 15
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Define spatial item metadata and migrate inventories

Preserve existing ownership while extending item definitions with positive integer width/height, rotation, stack limits, equipment compatibility and optional mass. Migrate count-based inventories and tool representations exactly once; retain overflow in recoverable storage.

**Delivery:** [#27](https://github.com/RobWin/eldoria/issues/27)

**Verification:** [[FR-127-extend-item-definitions-and-migrate-existing-inventories]]

> [!note] Open points
> Provisional balance values require playtests; implementation is not yet verified.
