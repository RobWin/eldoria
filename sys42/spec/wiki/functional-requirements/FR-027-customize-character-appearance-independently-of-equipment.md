---
id: "FR-027"
type: "functional-requirement"
title: "Customize character appearance independently of equipment"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-131-implement-equipment-slots-and-atomic-weapon-and-armor-swaps]]","[[FR-132-render-equipped-gear-on-all-playable-races]]"]
tags: ["functional-requirement","character"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-001-customize-fantasy-characters]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 27
goal: ["[[GOAL-012-enable-distinct-viable-equipment-builds]]"]
delivery: 
delivery-checked: 
---

# Customize character appearance independently of equipment

Players shall select supported appearance variants without restricting combat style or profession by race.

## Acceptance criteria

- [ ] Changing hair or supported appearance does not remove owned equipment.
- [ ] Each race can equip the same compatible starter weapon categories.

**Delivery:** [#31](https://github.com/RobWin/eldoria/issues/31), [#32](https://github.com/RobWin/eldoria/issues/32) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
