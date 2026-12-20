---
id: "FR-043"
type: "functional-requirement"
title: "Replace backpacks without losing contents"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-129-implement-backpack-capacity-and-safe-container-replacement]]","[[FR-131-implement-equipment-slots-and-atomic-weapon-and-armor-swaps]]"]
tags: ["functional-requirement","inventory"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-017-equip-backpacks-and-manage-container-capacity]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 43
goal: ["[[GOAL-011-make-carrying-choices-meaningful]]"]
delivery: 
delivery-checked: 
---

# Replace backpacks without losing contents

Players shall replace an equipped backpack only if all items can be repacked or explicitly transferred safely.

## Acceptance criteria

- [ ] Replacing a bag with a fitting smaller bag preserves every contained item.
- [ ] If no valid plan exists, the original bag and all contents remain unchanged.

**Delivery:** [#29](https://github.com/RobWin/eldoria/issues/29), [#31](https://github.com/RobWin/eldoria/issues/31) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
