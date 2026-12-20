---
id: "FR-050"
type: "functional-requirement"
title: "Confirm identical trade terms"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[FR-113-implement-secure-direct-player-trading]]"]
tags: ["functional-requirement","trading"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-008-trade-eligible-items]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 50
goal: ["[[GOAL-016-keep-item-trading-trustworthy]]"]
delivery: 
delivery-checked: 
---

# Confirm identical trade terms

A direct trade shall settle only when both participants explicitly confirm the same immutable offer revision.

## Acceptance criteria

- [ ] Editing an accepted offer clears both confirmations.
- [ ] An expired, unauthorized or mismatched offer cannot transfer items or gold.

**Delivery:** [#12](https://github.com/RobWin/eldoria/issues/12), [#13](https://github.com/RobWin/eldoria/issues/13) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
