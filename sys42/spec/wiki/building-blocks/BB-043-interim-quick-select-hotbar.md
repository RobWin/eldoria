---
id: "BB-043"
type: "building-block"
title: "Interim quick select hotbar"
status: "draft"
created: "2026-12-20"
updated: "2026-12-23"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","inventory","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-021-select-quick-access-actions-and-expedition-loadouts]]","[[FR-046-reference-owned-items-in-quick-access-slots]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-013-legacy-inventory-and-equipment]]","[[BB-019-remote-and-bindable-contracts]]"]
location: "src/shared/Eldoria/QuickSelect.luau; CooldownGate.luau; src/server/EldoriaHotbar.server.luau; src/server/HandTools.luau; src/client/EldoriaHotbar.client.luau"
state: "current"
superseded-by: 
---

# Interim quick select hotbar

## Purpose / Responsibility

Eldoria-owned session hotbar: slots 1-3 are views of the worn weapon and tool slots, 4 and 5 are inert placeholders for healing and mana; HandTools keeps one Tool per worn piece. Not a second inventory, no SurvivorCore hotbar UI adopted. Full bounded persistent loadouts remain #33/#35.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/shared/Eldoria/QuickSelect.luau; CooldownGate.luau; src/server/EldoriaHotbar.server.luau; src/server/HandTools.luau; src/client/EldoriaHotbar.client.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
