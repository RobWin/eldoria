---
id: "FR-041"
type: "functional-requirement"
title: "Place and rotate rectangular inventory items"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-128-implement-deterministic-grid-placement-rotation-and-stack-operations]]"]
tags: ["functional-requirement","inventory"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-016-arrange-items-in-rectangular-inventory-grids]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 41
goal: ["[[GOAL-011-make-carrying-choices-meaningful]]"]
delivery: 
delivery-checked: 
---

# Place and rotate rectangular inventory items

Players shall place items only within a permitted grid footprint and rotate eligible items in 90-degree increments.

## Acceptance criteria

- [ ] A 1×4 rotatable sword can occupy a free 4×1 footprint.
- [ ] An overlapping or out-of-bounds placement leaves the item in its original location.

**Delivery:** [#28](https://github.com/RobWin/eldoria/issues/28) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
