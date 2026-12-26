---
id: "BB-049"
type: "building-block"
title: "Session quest evaluation and rewards"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","exploration","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-028-guide-players-through-their-first-expedition]]","[[FR-029-discover-optional-landmarks-and-rewards]]","[[QR-001-conserve-items-and-gold]]","[[QR-018-durable-recovery-of-confirmed-progress]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-047-session-progression-and-achievements]]","[[BB-048-central-inventory-projection-and-synchronization]]"]
location: "Port.startQuests; src/shared/Eldoria/QuestDefs.luau; src/shared/SurvivorCore/systems/Quests.luau"
state: "current"
superseded-by: 
---

# Session quest evaluation and rewards

## Purpose / Responsibility

Eldoria defines and pays rewards; adopted Quests receives empty upstream rewards. In-memory once-per-user/quest guard; resets across server sessions. The quest goblin_trouble also pays 5 gold (the item BanditCoin), again on every server. Do not enable durable economy or one-time rewards before #12. Read-only quest UI; no upstream accept/turn-in remote.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: Port.startQuests; src/shared/Eldoria/QuestDefs.luau; src/shared/SurvivorCore/systems/Quests.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
