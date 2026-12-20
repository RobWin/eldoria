---
id: "FR-045"
type: "functional-requirement"
title: "Render equipped items on all four races"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-132-render-equipped-gear-on-all-playable-races]]"]
tags: ["functional-requirement","equipment"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-020-display-modular-equipment-on-every-playable-race]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 45
goal: ["[[GOAL-012-enable-distinct-viable-equipment-builds]]"]
delivery: 
delivery-checked: 
---

# Render equipped items on all four races

The visible character shall represent the authoritative equipped items on each supported race.

## Acceptance criteria

- [ ] Helmet, chest armor, boots, weapon, shield and backpack render correctly in the four-race screenshot matrix.
- [ ] Unequip and respawn remove stale attachments and do not duplicate them.

**Delivery:** [#32](https://github.com/RobWin/eldoria/issues/32) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
