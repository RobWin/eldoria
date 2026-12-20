---
id: "FR-054"
type: "functional-requirement"
title: "Record committed economy flows"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-119-instrument-economy-and-progression-with-native-roblox-analyticsservice]]","[[FR-120-implement-versioned-economy-configuration-and-deterministic-balancing-simulations]]"]
tags: ["functional-requirement","economy"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-012-measure-and-balance-the-economy]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 54
goal: ["[[GOAL-003-develop-a-sustainable-item-economy]]"]
delivery: 
delivery-checked: 
---

# Record committed economy flows

The system shall distinguish earned currency sources, sinks and transfers in analytics after authoritative commits.

## Acceptance criteria

- [ ] A trade is not counted as new gold except a defined source; a fee is recorded as a sink.
- [ ] A rejected action or duplicate operation does not intentionally emit a second committed event.

**Delivery:** [#19](https://github.com/RobWin/eldoria/issues/19), [#20](https://github.com/RobWin/eldoria/issues/20) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
