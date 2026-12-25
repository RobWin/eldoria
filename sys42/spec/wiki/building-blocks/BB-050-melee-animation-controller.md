---
id: "BB-050"
type: "building-block"
title: "Melee animation controller"
status: "draft"
created: "2026-12-20"
updated: "2026-12-24"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","combat","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-016-responsive-combat-feedback]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-045-adopted-melee-and-mob-simulation]]","[[BB-046-combat-hit-feedback]]"]
location: "src/client/MeleeAnimator.luau; EldoriaCombat.client.luau; src/shared/Eldoria/MeleeCombo.luau; MeleeAnimations.luau; src/client/EldoriaSwingObserver.client.luau; src/shared/Eldoria/SwingObserver.luau; src/client/ShieldWatch.luau"
state: "current"
superseded-by: 
---

# Melee animation controller

## Purpose / Responsibility

Presentation and input timing; server cooldown remains authority. The send gate fixes the earliest next send at each send, with the cooldown of the weapon that swung (Lune-tested, not run in Studio). PR #57 records scratch-place integration reruns with placeholder animations; real animations, fallback branch and ~32ms timing margin still open. No production animation IDs confirmed. The keyframe sampling of MeleePoseDriver lives in src/shared/Eldoria/PoseSample.luau, shared with the bow pose (RangedPose, played by src/client/EldoriaBow.client.luau through the same joint writer; not run in Studio). EldoriaCombat ignores ranged Tools (RangedWeapon.isRanged): no swing, no slash. While a race guard is shown (src/client/EldoriaRaceGuard.client.luau, BB-058, no page yet), a swing starts from and returns to that guard instead of the fixed neutral keys (Lune-tested, not run in Studio). That guard also publishes the combat legs of the race through the joint writer; src/client/EldoriaMovementPose.client.luau solves them together with the crouch, over the swing (Lune-tested, not run in Studio). With a worn shield (src/client/ShieldWatch.luau reads the replicated EldoriaArmor folder) the race's shield arm lies over the one-handed swing and is held through the combo, and the block takes the race's shield pose, turned against the torso that the joint writer composed in the same frame. The disc faces forward outside swings only (Lune-tested, not verified in Studio). With a bow or crossbow the guard layer shows the race's ready stance instead, without a shield arm; the draw of EldoriaBow starts from it and returns to it, and a shown shield arm moves into the guard layer when the next weapon has none (Lune-tested, not verified in Studio).

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/client/MeleeAnimator.luau; EldoriaCombat.client.luau; src/shared/Eldoria/MeleeCombo.luau; MeleeAnimations.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
