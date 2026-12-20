---
id: "FR-049"
type: "functional-requirement"
title: "Manage inventory without drag-only controls"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-136-build-responsive-grid-inventory-and-loot-stash-interaction-ui]]","[[FR-137-add-character-preview-item-tooltips-and-gear-comparison]]"]
tags: ["functional-requirement","accessibility"]
stereotype: "prose"
level: "requirement"
parent: ["[[FR-023-manage-inventory-across-supported-devices]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 49
goal: ["[[GOAL-015-make-essential-gameplay-accessible-across-inputs]]"]
delivery: 
delivery-checked: 
---

# Manage inventory without drag-only controls

Players shall be able to select, move, rotate, equip, use and transfer items without requiring dragging or hover.

## Acceptance criteria

- [ ] The essential action matrix is completed using touch and gamepad input.
- [ ] An invalid action displays an understandable reason and restores authoritative state.

**Delivery:** [#36](https://github.com/RobWin/eldoria/issues/36), [#37](https://github.com/RobWin/eldoria/issues/37) (refines existing delivery scope; confirm coverage in the linked plan).

**Verification:** execute a deterministic test or the named isolated playtest; record evidence in the linked issue. No implementation status is inferred.
