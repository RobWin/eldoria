---
id: "FR-038"
type: "functional-requirement"
title: "Craft items with explicit recipe inputs"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-111-expand-crafting-repair-salvage-and-professions]]"]
tags: ["functional-requirement","crafting"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-007-earn-gold-and-craft-equipment]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 38
goal: ["[[GOAL-013-reward-crafting-and-settlement-progression]]"]
delivery: 
delivery-checked: 
---

# Craft items with explicit recipe inputs

Players shall view recipe requirements and craft only when required inputs and output capacity are available.

## Acceptance criteria

- [ ] A valid recipe removes the exact inputs and grants the output once.
- [ ] Insufficient materials or capacity causes no inventory mutation.

**Delivery:** [#11](https://github.com/RobWin/eldoria/issues/11) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
