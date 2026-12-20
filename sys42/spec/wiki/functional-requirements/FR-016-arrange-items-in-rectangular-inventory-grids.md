---
id: "FR-016"
type: "functional-requirement"
title: "Arrange items in rectangular inventory grids"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-128-implement-deterministic-grid-placement-rotation-and-stack-operations]]"]
tags: ["functional-requirement","inventory"]
stereotype: "prose"
level: "feature"
parent: []
building-blocks: []
priority: "Must"
lane: "backbone"
order: 16
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Arrange items in rectangular inventory grids

Place, move, rotate, split, merge and auto-place items in a bounded rectangular grid; reject overlap, invalid stacks and out-of-bounds without mutation. Auto-place deterministically.

**Delivery:** [#28](https://github.com/RobWin/eldoria/issues/28)

**Verification:** [[FR-128-implement-deterministic-grid-placement-rotation-and-stack-operations]]

> [!note] Open points
> Provisional balance values require playtests; implementation is not yet verified.
