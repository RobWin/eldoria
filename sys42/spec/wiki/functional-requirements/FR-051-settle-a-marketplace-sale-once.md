---
id: "FR-051"
type: "functional-requirement"
title: "Settle a marketplace sale once"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[FR-114-build-a-cross-server-gold-marketplace]]"]
tags: ["functional-requirement","trading"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-009-buy-and-sell-items-across-servers]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 51
goal: ["[[GOAL-016-keep-item-trading-trustworthy]]"]
delivery: 
delivery-checked: 
---

# Settle a marketplace sale once

A marketplace listing shall have one authoritative buyer and recoverable settlement even if its seller is offline.

## Acceptance criteria

- [ ] Two concurrent buyers cannot both receive the listed item.
- [ ] After an interrupted sale, the seller receives the agreed net gold once or the transaction follows the documented compensation path.

**Delivery:** [#12](https://github.com/RobWin/eldoria/issues/12), [#14](https://github.com/RobWin/eldoria/issues/14) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
