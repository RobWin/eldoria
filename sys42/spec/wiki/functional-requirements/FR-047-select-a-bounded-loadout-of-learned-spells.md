---
id: "FR-047"
type: "functional-requirement"
title: "Select a bounded loadout of learned spells"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-134-implement-learned-spellbook-and-bounded-spell-loadouts]]"]
tags: ["functional-requirement","magic"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-022-learn-select-and-cast-spells]]"]
building-blocks: []
priority: "Should"
lane: "backbone"
order: 47
goal: ["[[GOAL-012-enable-distinct-viable-equipment-builds]]"]
delivery: 
delivery-checked: 
---

# Select a bounded loadout of learned spells

Players shall select known spells up to a configured active-slot limit independently of consumable scrolls.

## Acceptance criteria

- [ ] Selecting a known spell within the limit persists across reconnect.
- [ ] Selecting an unknown spell or exceeding the configured limit is rejected.

**Delivery:** [#34](https://github.com/RobWin/eldoria/issues/34) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
