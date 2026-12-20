---
id: "BB-052"
type: "building-block"
title: "Food and water consumption"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","crafting","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-006-use-equipment-with-meaningful-lifecycles]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[QR-001-conserve-items-and-gold]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-051-survival-stats-and-nonlethal-regeneration]]"]
location: "src/shared/Eldoria/SurvivalDefs.luau; EldoriaServer.UseItemRequest; Port.restoreSurvival"
state: "current"
superseded-by: 
---

# Food and water consumption

## Purpose / Responsibility

WaterFlask, Bread and Wildberries definitions; remove accepted item before applying effects. Starter chest is session-only. No durable ownership or repeatable economy guarantee.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/shared/Eldoria/SurvivalDefs.luau; EldoriaServer.UseItemRequest; Port.restoreSurvival. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
