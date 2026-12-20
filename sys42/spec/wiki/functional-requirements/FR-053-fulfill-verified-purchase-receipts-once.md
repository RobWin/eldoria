---
id: "FR-053"
type: "functional-requirement"
title: "Fulfill verified purchase receipts once"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-116-implement-idempotent-roblox-purchase-receipt-fulfillment]]"]
tags: ["functional-requirement","monetization"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-010-offer-transparent-optional-purchases]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 53
goal: ["[[GOAL-018-keep-essential-progression-free]]"]
delivery: 
delivery-checked: 
---

# Fulfill verified purchase receipts once

The system shall grant the documented entitlement only after a verified receipt can be durably processed.

## Acceptance criteria

- [ ] Replaying the same receipt does not grant another entitlement.
- [ ] Failed persistence produces a retryable result without falsely acknowledging fulfillment.

**Delivery:** [#16](https://github.com/RobWin/eldoria/issues/16) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
