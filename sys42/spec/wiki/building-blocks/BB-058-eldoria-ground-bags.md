---
id: "BB-058"
type: "building-block"
title: "Eldoria-owned ground bags"
status: "draft"
created: "2026-12-21"
updated: "2026-12-21"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-003-roblox-server-gameplay]]"]
tags: ["building-block","inventory","loot","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: []
uses: []
location: "src/shared/Eldoria/GroundBagCore.luau; src/server/GroundBagService.luau; tests/shared/GroundBagCoreCases.luau; tests/shared/GroundBagServiceCases.luau"
state: "current"
superseded-by: 
---

# Eldoria-owned ground bags

## Purpose / Responsibility

One Eldoria-owned container mechanism for death drops, thrown-out items and spilled rewards (ADR 0021, `docs/adr/0021-eldoria-owned-ground-bags.md`). `GroundBagCore` holds the pure rules (caps, TTL, eviction, take-one and take-all planning); `GroundBagService` is the server service with injected effects, wired in `EldoriaServer.server.luau` (one ProximityPrompt, death hook). Items are taken one by one; take-all only into an empty inventory. No remote and no persistence.

## Evidence and location

Current source responsibility, covered by Lune tests only. Studio runtime behaviour is unverified. Enemy/NPC containers (after G2b) and the G4 two-inventory UI are later work. Bags are session-only; durable handling depends on #12.

## Quality / Performance

See [[QR-021-prevent-unsafe-inventory-and-trade-commands]] and the [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
