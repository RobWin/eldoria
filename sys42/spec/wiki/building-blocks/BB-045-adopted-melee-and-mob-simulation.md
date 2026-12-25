---
id: "BB-045"
type: "building-block"
title: "Adopted melee and mob simulation"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","combat","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-031-resolve-ranged-attacks-with-ammunition]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[FR-033-separate-carried-loot-from-secured-property]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-016-responsive-combat-feedback]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]","[[QR-024-bound-simulation-work-under-load]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-018-item-and-recipe-model]]"]
location: "src/shared/SurvivorCore/systems/Combat.luau; Ballistics.luau; ShotBroadcast.luau; Mobs.luau; src/server/EldoriaSurvivorCorePort.luau; src/shared/Eldoria/BowConfig.luau; src/client/EldoriaBow.client.luau; src/client/BowAmmo.luau; src/client/BowArrowView.luau; src/client/ShotLead.luau; src/shared/Eldoria/ShotPath.luau; src/shared/Eldoria/SpearThrow.luau; src/client/EldoriaSpearThrow.client.luau; src/client/SpearFlightView.luau; src/shared/Eldoria/ThrowPoseData.luau; src/client/ThrowPoseView.luau"
state: "current"
superseded-by: 
---

# Adopted melee and mob simulation

## Purpose / Responsibility

Port.startCombat starts Mobs and Combat; validates living character, held Tool, server cooldown, range and line of sight. Melee reach and cooldown are per weapon; the weapon that swung sets the earliest next swing, so a weapon swap neither shortens nor lengthens the wait (bow shots keep a separate cooldown; Lune-tested, not run in Studio). Damage wrapper applies race scaling and loot attribution. Current melee nearest-target resolution does not itself verify canonical inventory ownership; bow handlers exist in Combat but bow capability is not adopted: Port.startCombat enables it only in Studio (BowConfig), so a live server has no BowDraw/BowRelease/BowState/BowShot. The ranged weapon types bow and crossbow (RangedWeapon) both register as vendor kind bow. Bow pose data and its state machine exist in src/shared/Eldoria (RangedPoseData, RangedPose; presentation only, Lune-tested). The bow client src/client/EldoriaBow.client.luau (rules in BowIntent and BowAim) sends BowDraw/BowRelease intents and plays the pose; it is inert without the bow remotes, Lune-tested and not run in Studio. The arc of a shot is simulated by the pure src/shared/SurvivorCore/systems/Ballistics.luau, to which Combat passes its raycast: optional quadratic drag per ammo (ammoDrag, all items 0), a step cap, and a miss at the origin for bad numbers (Lune-tested, not run in Studio). With Bow.AimCompensation (strict boolean, default on) Combat raises the launch by Ballistics.solveLaunch so that the arc passes through the aim point within reach; it ignores drag and maxRange, and an unreachable point gets a high arc that falls short; an aim point at 97 % of the bow range or more (about 291 studs, also the client's point without a hit) gets the direct shot (Lune-tested, not run in Studio). Each accepted shot is sent to the shooter and to living players within Bow.ShotBroadcastRadius (250 studs) of its start or impact by the server-to-client remote BowShot (bounded path and speed; rules in the pure ShotBroadcast.luau); src/client/BowArrowView.luau shows it as a placeholder part with the pure src/shared/Eldoria/ShotPath.luau (presentation only, Lune-tested, not run in Studio). The own bow arrow is shown from the release on and taken over by its BowShot; src/client/ShotLead.luau gives arrow, hit effects and sound the same lead (presentation only, Lune-tested, not seen in Studio). A held one-handed spear can be thrown: the remote SpearThrow exists only with the bow switch, the client sends a point, Combat checks identity, worn item, the swing time shared with melee and the attack gate and simulates the flight; the provider that EldoriaServer installs drops exactly the worn spear in the hand (Port.dropWorn) as a ground bag at the impact before any damage (session state, no exactly-once claim; Lune-tested, not run in Studio). Each accepted throw is then sent like an arrow, but by the remote SpearShot (behind the same switch, with the item id and the user id of the thrower); src/client/SpearFlightView.luau shows at most 8 flying spears from the prototype parts and removes them at the impact (presentation only, Lune-tested, not run in Studio). The throw has an overhand pose: src/client/ThrowPoseView.luau plays the pure src/shared/Eldoria/ThrowPoseData.luau through the shared joint writer; the own client sends its one request 0.2 s after the key and holds the pose for CombatResult, other clients play the throw from the wind-up on when SpearShot arrives (presentation only, Lune-tested, not run in Studio). SC-03 stays open: bow remotes gated by config; owned identity + stale-draw enforced in unit tests only; not verified in Studio. Mobs owns body, wind-up, hit, damage and death of an enemy; what a hostile enemy does is decided by [[BB-078-enemy-mind]] through Mobs.setBrain (Lune-tested, not run in Studio). Old melee handler removed; Eldoria retains loot authority. Verify target selection, ownership, remote allowlist and lifecycle in Studio.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/shared/SurvivorCore/systems/Combat.luau; Ballistics.luau; ShotBroadcast.luau; Mobs.luau; src/server/EldoriaSurvivorCorePort.luau; src/shared/Eldoria/BowConfig.luau; src/client/EldoriaBow.client.luau; src/client/BowArrowView.luau; src/client/ShotLead.luau; src/shared/Eldoria/SpearThrow.luau; src/client/EldoriaSpearThrow.client.luau; src/client/SpearFlightView.luau; src/shared/Eldoria/ThrowPoseData.luau; src/client/ThrowPoseView.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
