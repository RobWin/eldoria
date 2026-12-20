---
id: "BB-021"
type: "building-block"
title: "Playable character visual prototypes"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","character","current-architecture"]
parent: "[[BB-004-shared-definitions-and-procedural-models]]"
drivers: ["[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
decisions: []
uses: ["[[BB-020-race-data-model]]"]
location: "src/shared/Eldoria/CreatureFactory.luau: ApplyRaceAppearance; EldoriaArtDirection.luau"
state: "current"
superseded-by: 
---

# Playable character visual prototypes

## Purpose / Responsibility

Four race-specific appearance branches (Human, Elf, Dwarf, Orc) recolor avatars and add primitive modular decorative parts. Hair variation is code-defined. Separate male/female authored body meshes, fitted armor sets, rig QA and approved imported body IDs are not evidenced. The design intent is in the race table; current geometry is a prototype.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/shared/Eldoria/CreatureFactory.luau: ApplyRaceAppearance; EldoriaArtDirection.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
