---
id: "FR-042"
type: "functional-requirement"
title: "Split and merge compatible stacks"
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
order: 42
goal: ["[[GOAL-011-make-carrying-choices-meaningful]]"]
delivery: 
delivery-checked: 
---

# Split and merge compatible stacks

Players shall split or merge compatible stackable items within configured stack limits.

## Acceptance criteria

- [ ] Splitting 10 ore into 4 and 6 preserves a total of 10.
- [ ] Merging incompatible stacks or exceeding the maximum is rejected or explicitly limited without loss.

**Delivery:** [#28](https://github.com/RobWin/eldoria/issues/28) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
