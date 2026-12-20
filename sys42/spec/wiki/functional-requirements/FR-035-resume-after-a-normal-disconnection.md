---
id: "FR-035"
type: "functional-requirement"
title: "Resume after a normal disconnection"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-101-expedition-and-extraction-loop]]","[[FR-103-expedition-loot-state-and-extraction-resolution]]"]
tags: ["functional-requirement","persistence"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-014-resume-saved-progression]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 35
goal: ["[[GOAL-014-let-players-resume-with-confidence]]"]
delivery: 
delivery-checked: 
---

# Resume after a normal disconnection

A returning player shall recover the confirmed character and expedition state under published recovery rules.

## Acceptance criteria

- [ ] Reconnect restores the last confirmed state or a documented safe recovery state.
- [ ] Disconnect alone does not secure loot or erase previously secured property.

**Delivery:** [#1](https://github.com/RobWin/eldoria/issues/1), [#3](https://github.com/RobWin/eldoria/issues/3) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
