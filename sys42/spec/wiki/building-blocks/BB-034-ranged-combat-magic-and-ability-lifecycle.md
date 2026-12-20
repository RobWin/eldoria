---
id: "BB-034"
type: "building-block"
title: "Ranged combat magic and ability lifecycle"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","magic","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-006-use-equipment-with-meaningful-lifecycles]]","[[FR-022-learn-select-and-cast-spells]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[FR-047-select-a-bounded-loadout-of-learned-spells]]","[[FR-048-consume-spell-resources-only-on-accepted-casts]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-016-responsive-combat-feedback]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-007-use-a-shared-lightweight-ability-and-effect-model]]","[[DR-009-replicate-authoritative-state-with-bounded-prediction]]"]
uses: ["[[BB-030-canonical-item-inventory-and-equipment-domain]]","[[BB-012-combat-and-enemy-spawning]]"]
location: "Target modules after reuse evaluation"
state: "target"
superseded-by: 
---

# Ranged combat magic and ability lifecycle

## Purpose / Responsibility

Server-accepted melee/ranged/spell actions, resource consumption, cooldowns and hit resolution. Evaluate SurvivorCore first, then FastCast2/ShapecastHitbox only for unmet needs.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **target**. Target means a proposed responsibility, not an implemented module.
- Location: Target modules after reuse evaluation.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
