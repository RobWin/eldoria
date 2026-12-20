---
id: "FR-033"
type: "functional-requirement"
title: "Separate carried loot from secured property"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-103-expedition-loot-state-and-extraction-resolution]]","[[FR-130-unify-loot-stash-and-inventory-transfers-with-durable-ownership]]","[[FR-135-prepare-expedition-loadouts-and-preserve-secured-loot-semantics]]"]
tags: ["functional-requirement","extraction"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-003-secure-expedition-loot]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 33
goal: ["[[GOAL-014-let-players-resume-with-confidence]]"]
delivery: 
delivery-checked: 
---

# Separate carried loot from secured property

Every collected expedition item shall retain its unsecured or secured classification independently of location.

## Acceptance criteria

- [ ] Moving an unsecured item between equipment, backpack or another allowed container does not secure it.
- [ ] Successful extraction changes only eligible loot to secured exactly once.

**Delivery:** [#3](https://github.com/RobWin/eldoria/issues/3), [#30](https://github.com/RobWin/eldoria/issues/30), [#35](https://github.com/RobWin/eldoria/issues/35) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
