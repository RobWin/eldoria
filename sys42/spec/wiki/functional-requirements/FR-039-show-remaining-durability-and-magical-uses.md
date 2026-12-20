---
id: "FR-039"
type: "functional-requirement"
title: "Show remaining durability and magical uses"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-109-implement-equipment-durability-limited-use-items-and-magical-charges]]","[[FR-137-add-character-preview-item-tooltips-and-gear-comparison]]"]
tags: ["functional-requirement","equipment"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-006-use-equipment-with-meaningful-lifecycles]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 39
goal: ["[[GOAL-012-enable-distinct-viable-equipment-builds]]"]
delivery: 
delivery-checked: 
---

# Show remaining durability and magical uses

Players shall see the current and maximum durability or remaining charges before equipping or using applicable items.

## Acceptance criteria

- [ ] The tooltip matches authoritative state after a valid action.
- [ ] A depleted finite-use item cannot be used; durable broken gear follows its declared repair rule.

**Delivery:** [#9](https://github.com/RobWin/eldoria/issues/9), [#37](https://github.com/RobWin/eldoria/issues/37) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
