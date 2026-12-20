---
id: "FR-036"
type: "functional-requirement"
title: "Store and retrieve property at a personal settlement"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-102-persistent-settlement-and-progression]]","[[FR-130-unify-loot-stash-and-inventory-transfers-with-durable-ownership]]"]
tags: ["functional-requirement","settlement"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-004-build-a-persistent-settlement]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 36
goal: ["[[GOAL-013-reward-crafting-and-settlement-progression]]"]
delivery: 
delivery-checked: 
---

# Store and retrieve property at a personal settlement

Players shall deposit and withdraw eligible items in authorized persistent storage.

## Acceptance criteria

- [ ] Deposit then withdraw retains the item identity and quantity.
- [ ] Unauthorized or capacity-exceeding transfer leaves both source and destination unchanged.

**Delivery:** [#2](https://github.com/RobWin/eldoria/issues/2), [#30](https://github.com/RobWin/eldoria/issues/30) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
