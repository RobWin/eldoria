---
id: "FR-044"
type: "functional-requirement"
title: "Enforce equipment slot and hand compatibility"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-131-implement-equipment-slots-and-atomic-weapon-and-armor-swaps]]"]
tags: ["functional-requirement","equipment"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-019-equip-weapons-armor-and-accessories]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 44
goal: ["[[GOAL-012-enable-distinct-viable-equipment-builds]]"]
delivery: 
delivery-checked: 
---

# Enforce equipment slot and hand compatibility

Players shall equip compatible armor and weapons with the correct hand occupancy.

## Acceptance criteria

- [ ] A one-handed sword and shield can be equipped together.
- [ ] Equipping a two-handed bow requires displaced hand items to fit storage; otherwise the whole swap is rejected.

**Delivery:** [#31](https://github.com/RobWin/eldoria/issues/31) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
