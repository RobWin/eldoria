---
id: "BB-045"
type: "building-block"
title: "Adopted melee and mob simulation"
status: "draft"
created: "2026-12-20"
updated: "2026-12-21"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","combat","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-016-responsive-combat-feedback]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]","[[QR-024-bound-simulation-work-under-load]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-018-item-and-recipe-model]]"]
location: "src/shared/SurvivorCore/systems/Combat.luau; Mobs.luau; src/server/EldoriaSurvivorCorePort.luau"
state: "current"
superseded-by: 
---

# Adopted melee and mob simulation

## Purpose / Responsibility

Port.startCombat starts Mobs and Combat; validates living character, held Tool, server cooldown, range and line of sight. Damage wrapper applies race scaling and loot attribution. Current melee nearest-target resolution does not itself verify canonical inventory ownership; bow handlers exist in Combat but bow capability is not adopted: Port.startCombat boots Combat with `{ bow = false }`, so BowDraw/BowRelease are not created (SC-03 boot-option gate; owned-identity and stale-draw checks still open). Old melee handler removed; Eldoria retains loot authority. Verify target selection, ownership, remote allowlist and lifecycle in Studio.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/shared/SurvivorCore/systems/Combat.luau; Mobs.luau; src/server/EldoriaSurvivorCorePort.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
