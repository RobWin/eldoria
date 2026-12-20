---
id: "BB-047"
type: "building-block"
title: "Session progression and achievements"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","progression","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-018-durable-recovery-of-confirmed-progress]]","[[QR-023-extend-content-without-duplicating-gameplay-rules]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-045-adopted-melee-and-mob-simulation]]"]
location: "src/server/EldoriaSurvivorCorePort.luau; src/shared/Eldoria/AchievementDefs.luau; src/shared/SurvivorCore/systems/Progression.luau; Achievements.luau"
state: "current"
superseded-by: 
---

# Session progression and achievements

## Purpose / Responsibility

Validated Eldoria definitions and counters; one session achievement projection. No XP/level system or durable achievement storage. Unlocks use Eldoria notifications.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/server/EldoriaSurvivorCorePort.luau; src/shared/Eldoria/AchievementDefs.luau; src/shared/SurvivorCore/systems/Progression.luau; Achievements.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
