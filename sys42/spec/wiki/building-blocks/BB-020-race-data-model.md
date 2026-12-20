---
id: "BB-020"
type: "building-block"
title: "Race data model"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","character","current-architecture"]
parent: "[[BB-004-shared-definitions-and-procedural-models]]"
drivers: ["[[FR-001-customize-fantasy-characters]]","[[FR-026-choose-a-playable-fantasy-race]]","[[FR-027-customize-character-appearance-independently-of-equipment]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
decisions: []
uses: []
location: "src/shared/Eldoria/RaceData.luau"
state: "current"
superseded-by: 
---

# Race data model

## Purpose / Responsibility

Four definitions with existing health, speed, damage and harvest values. The listed values are source observations, not approved balancing targets.

| Race ID | Health | Speed multiplier | Damage multiplier | Harvest bonus | Art intent |
| --- | ---: | ---: | ---: | ---: | --- |
| Human | 100 | 1.0 | 1.0 | 0 | Blue/brown tunic; steel/silver; brown, black or blonde hair |
| Elf | 80 | 1.25 | 1.0 | 0 | Forest green/brown, pointed ears, long hair, gold; silver/blonde/brown |
| Dwarf | 150 | 0.9 | 1.0 | 1 | Broad silhouette, braided beard, bronze/iron; brown/red/gray |
| Orc | 100 | 1.0 | 1.25 | 0 | Olive skin, tusks, dark hair, leather/fur/iron |

## Interfaces

No additional static block dependency is recorded.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/shared/Eldoria/RaceData.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
