---
id: "BB-052"
type: "building-block"
title: "Food and water consumption"
status: "draft"
created: "2026-12-20"
updated: "2026-12-30"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","crafting","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-006-use-equipment-with-meaningful-lifecycles]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[QR-001-conserve-items-and-gold]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-051-survival-stats-and-nonlethal-regeneration]]"]
location: "src/shared/Eldoria/SurvivalDefs.luau; EldoriaServer.UseItemRequest; Port.restoreSurvival; src/shared/Eldoria/HealingUse.luau; src/server/HealingService.luau; src/server/RealmRation.luau; src/client/EldoriaHealing.client.luau"
state: "current"
superseded-by: 
---

# Food and water consumption

## Purpose / Responsibility

WaterFlask, Bread and Wildberries definitions; remove accepted item before applying effects. Starter chest is session-only. No durable ownership or repeatable economy guarantee.

Healing items (Bandage 25 % in 2 s, HealingSalve 50 % in 3 s, MoonSalve 100 % in 5 s of MaxHealth) take a separate branch of UseItemRequest: HealingService runs one server-owned channel per player, consumes the item and applies the health only when the channel completes, and repeats every check then. Damage, death, respawn, leaving, an accepted attack or dodge and a raised shield end the use and keep the item. Meanwhile the walk speed is halved and sprinting refused (MovementModifiers). A completed use starts a shared 10 s cooldown. The client sends the existing intent (key G, HealingUse.pick) and shows server-set attributes.

In a realm RealmRation tops the carried bandages up to three once per realm visit (owner decision 2026-12-30; before that once per run, so a death with a new run would have refilled them), and the extraction never exports the first three (HealingUse.keepRation). Evidence: Lune cases HealingCases, PortMovementCases and MovementModifiersCases; Studio behaviour is UNVERIFIED.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/shared/Eldoria/SurvivalDefs.luau; EldoriaServer.UseItemRequest; Port.restoreSurvival; src/shared/Eldoria/HealingUse.luau; src/server/HealingService.luau; src/server/RealmRation.luau; src/client/EldoriaHealing.client.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
