---
id: "FR-031"
type: "functional-requirement"
title: "Resolve ranged attacks with ammunition"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-109-implement-equipment-durability-limited-use-items-and-magical-charges]]","[[FR-133-implement-quick-access-hotbar-and-active-weapon-selection]]","[[FR-140-evaluate-pinned-survivorcore-with-an-isolated-vertical-slice]]"]
tags: ["functional-requirement","combat"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-002-explore-connected-fantasy-regions]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 31
goal: ["[[GOAL-009-enjoy-responsive-skill-based-combat]]"]
delivery: 
delivery-checked: 
---

# Resolve ranged attacks with ammunition

The server shall validate ranged weapon use and ammunition before resolving the projectile and damage.

## Acceptance criteria

- [ ] A valid shot consumes one configured arrow and can damage an eligible target once.
- [ ] A shot with no ammunition or an invalid request creates no authoritative projectile or damage.

**Delivery:** [#9](https://github.com/RobWin/eldoria/issues/9), [#33](https://github.com/RobWin/eldoria/issues/33), [#40](https://github.com/RobWin/eldoria/issues/40) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
