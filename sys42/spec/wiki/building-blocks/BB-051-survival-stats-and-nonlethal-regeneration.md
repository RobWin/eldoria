---
id: "BB-051"
type: "building-block"
title: "Survival stats and nonlethal regeneration"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","simulation","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]"]
location: "Port.startSurvival; src/shared/SurvivorCore/systems/SurvivalStats.luau; src/server/EldoriaRegen.server.luau"
state: "current"
superseded-by: 
---

# Survival stats and nonlethal regeneration

## Purpose / Responsibility

Hunger and thirst tick with session-only stats; survival consequences/root boot disabled. Eldoria regen is nonlethal, no MaxHealth mutation. No durable survival-state claim.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: Port.startSurvival; src/shared/SurvivorCore/systems/SurvivalStats.luau; src/server/EldoriaRegen.server.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
