---
id: "FR-048"
type: "functional-requirement"
title: "Consume spell resources only on accepted casts"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-109-implement-equipment-durability-limited-use-items-and-magical-charges]]","[[FR-134-implement-learned-spellbook-and-bounded-spell-loadouts]]"]
tags: ["functional-requirement","magic"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-022-learn-select-and-cast-spells]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 48
goal: ["[[GOAL-012-enable-distinct-viable-equipment-builds]]"]
delivery: 
delivery-checked: 
---

# Consume spell resources only on accepted casts

A spell cast shall consume its configured mana, charge or scroll only after authoritative acceptance.

## Acceptance criteria

- [ ] A valid finite-use spell consumes exactly one configured use.
- [ ] An invalid target, cooldown failure or replay does not consume resources.

**Delivery:** [#9](https://github.com/RobWin/eldoria/issues/9), [#34](https://github.com/RobWin/eldoria/issues/34) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
