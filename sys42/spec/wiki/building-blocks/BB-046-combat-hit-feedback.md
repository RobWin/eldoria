---
id: "BB-046"
type: "building-block"
title: "Combat hit feedback"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","combat","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-016-responsive-combat-feedback]]","[[QR-017-playable-client-frame-rate]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-045-adopted-melee-and-mob-simulation]]"]
location: "src/client/EldoriaHitFeedback.client.luau; src/shared/Eldoria/HitFeedback.luau"
state: "current"
superseded-by: 
---

# Combat hit feedback

## Purpose / Responsibility

Client presentation based on Humanoid health changes, no damage authority; visual quality still needs playtest. See docs/COMBAT-FEEDBACK.md.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/client/EldoriaHitFeedback.client.luau; src/shared/Eldoria/HitFeedback.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
