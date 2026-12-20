---
id: "FR-030"
type: "functional-requirement"
title: "Resolve melee attacks on the server"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-109-implement-equipment-durability-limited-use-items-and-magical-charges]]","[[FR-131-implement-equipment-slots-and-atomic-weapon-and-armor-swaps]]","[[FR-140-evaluate-pinned-survivorcore-with-an-isolated-vertical-slice]]"]
tags: ["functional-requirement","combat"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-002-explore-connected-fantasy-regions]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 30
goal: ["[[GOAL-009-enjoy-responsive-skill-based-combat]]"]
delivery: 
delivery-checked: 
---

# Resolve melee attacks on the server

A melee attack shall apply damage only after authoritative validation of the equipped weapon, timing, target and range.

## Acceptance criteria

- [ ] A valid in-range attack applies the configured damage once.
- [ ] An invalid, repeated or out-of-range request applies no damage and consumes no item use.

**Delivery:** [#9](https://github.com/RobWin/eldoria/issues/9), [#31](https://github.com/RobWin/eldoria/issues/31), [#40](https://github.com/RobWin/eldoria/issues/40) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
