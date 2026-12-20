---
id: "FR-034"
type: "functional-requirement"
title: "Resolve defeat and extraction without conflicting outcomes"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-103-expedition-loot-state-and-extraction-resolution]]"]
tags: ["functional-requirement","extraction"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-003-secure-expedition-loot]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 34
goal: ["[[GOAL-014-let-players-resume-with-confidence]]"]
delivery: 
delivery-checked: 
---

# Resolve defeat and extraction without conflicting outcomes

Each expedition shall have one authoritative terminal outcome with disclosed loss rules.

## Acceptance criteria

- [ ] Simultaneous extraction and defeat produce one terminal result.
- [ ] Retrying the result never grants a second reward or causes extra loss.

**Delivery:** [#3](https://github.com/RobWin/eldoria/issues/3) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
