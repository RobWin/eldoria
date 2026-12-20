---
id: "QR-023"
type: "quality-requirement"
title: "Extend content without duplicating gameplay rules"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-005-identify-and-own-equipment]]","[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]"]
tags: ["quality-requirement","content"]
dimensions: ["maintainable"]
priority: "must"
testable: true
---

# Extend content without duplicating gameplay rules

**Scenario (Q42 quality scenario).**

- **Source.** Content designer
- **Stimulus.** Adds an ordinary weapon, creature or recipe using existing capabilities
- **Environment.** Clean checkout with validated content catalog
- **Response.** Load a new stable definition and asset reference using the existing gameplay systems; reject invalid references
- **Measure.** Representative valid entries require no changes to core rule algorithms; all defined duplicate-ID, invalid-value and missing-reference fixtures fail validation

**Applies to.** [[FR-005-identify-and-own-equipment]], [[FR-015-define-spatial-item-metadata-and-migrate-inventories]], [[FR-020-display-modular-equipment-on-every-playable-race]], [[FR-038-craft-items-with-explicit-recipe-inputs]].

**Delivery:** [#8](https://github.com/RobWin/eldoria/issues/8), [#27](https://github.com/RobWin/eldoria/issues/27), [#32](https://github.com/RobWin/eldoria/issues/32), [#39](https://github.com/RobWin/eldoria/issues/39). Targets are proposed; execution evidence is pending.
