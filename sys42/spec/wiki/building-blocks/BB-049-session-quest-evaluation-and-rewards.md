---
id: "BB-049"
type: "building-block"
title: "Session quest evaluation and rewards"
status: "draft"
created: "2026-12-20"
updated: "2026-12-27"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","exploration","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-028-guide-players-through-their-first-expedition]]","[[FR-029-discover-optional-landmarks-and-rewards]]","[[QR-001-conserve-items-and-gold]]","[[QR-018-durable-recovery-of-confirmed-progress]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-047-session-progression-and-achievements]]","[[BB-048-central-inventory-projection-and-synchronization]]"]
location: "Port.startQuests; Port.buildStage; Port.siteEnemyDefeated; src/shared/Eldoria/SettlementSession.luau (session.stage); src/shared/Eldoria/QuestDefs.luau; src/shared/SurvivorCore/systems/Quests.luau"
state: "current"
superseded-by: 
---

# Session quest evaluation and rewards

## Purpose / Responsibility

Eldoria defines and pays rewards; adopted Quests receives empty upstream rewards. In-memory once-per-user/quest guard; resets across server sessions. The quest goblin_trouble also pays 5 gold (the item BanditCoin), again on every server. Do not enable durable economy or one-time rewards before #12. Read-only quest UI; no upstream accept/turn-in remote.

Since #133 there are five quests: leather_cap (craft LeatherCap, whose recipe needs workbench level 2; 2 Bandage) and make_camp (objective type `build`, target Campfire, counter builds_Campfire; 2 Bandage, no gold). The `build` objective is state based, with no once-only flag: Port.buildStage emits `build:stage` whenever the hideout stage is campfire, tent or house, when a quest with a build objective starts (the settlement session is asked for the stage) and on every stage change or import. A realm has no settlement server and emits nothing. Quest state is session-only: a quest restarts on every server, so its reward is paid again once per server (once per player and quest within one server).

A sixth quest, torfestung ("Gate of Bandits"), asks for four defeated bandits of the camp whose GuardSite is `torfestung` (objective type `clear`, counter clears_torfestung; 2 HealingSalve and 3 IronOre, no gold). EldoriaServer reports the death to Port.siteEnemyDefeated, which counts only the site and enemy template listed in Adapter.CLEAR_SITES. Only the last damager gets the credit. The camp marker is not placed yet, so the quest cannot be completed in the game. Setup: docs/QUEST-TORFESTUNG.md. Evidence: Lune tests, no Studio run.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: Port.startQuests; src/shared/Eldoria/QuestDefs.luau; src/shared/SurvivorCore/systems/Quests.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
