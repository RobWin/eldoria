---
id: "FR-046"
type: "functional-requirement"
title: "Reference owned items in quick-access slots"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-133-implement-quick-access-hotbar-and-active-weapon-selection]]"]
tags: ["functional-requirement","inventory"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-021-select-quick-access-actions-and-expedition-loadouts]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 46
goal: ["[[GOAL-011-make-carrying-choices-meaningful]]"]
delivery: 
delivery-checked: 
---

# Reference owned items in quick-access slots

A hotbar selection shall refer to an existing owned item or selected spell without creating additional storage.

## Acceptance criteria

- [ ] Assigning a potion to a hotbar slot does not change quantity or grid occupancy.
- [ ] A sold or depleted item invalidates its reference and cannot be activated.

**Delivery:** [#33](https://github.com/RobWin/eldoria/issues/33) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
