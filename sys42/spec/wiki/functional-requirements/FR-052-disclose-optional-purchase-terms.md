---
id: "FR-052"
type: "functional-requirement"
title: "Disclose optional purchase terms"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-115-integrate-roblox-native-shop-and-transparent-product-catalog]]","[[FR-117-evaluate-policyservice-creator-rewards-and-robux-transfer-eligibility]]"]
tags: ["functional-requirement","monetization"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-010-offer-transparent-optional-purchases]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 52
goal: ["[[GOAL-018-keep-essential-progression-free]]"]
delivery: 
delivery-checked: 
---

# Disclose optional purchase terms

Before consent, a purchase shall display its applicable Robux price, exact benefit, duration and usage limits.

## Acceptance criteria

- [ ] A repeatable consumable offer identifies its quantity and uses; a permanent cosmetic is identified as permanent.
- [ ] If price or applicable eligibility cannot be established, the purchase is not offered as available.

**Delivery:** [#15](https://github.com/RobWin/eldoria/issues/15), [#17](https://github.com/RobWin/eldoria/issues/17) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
