---
id: "BB-053"
type: "building-block"
title: "Sprint and stamina movement"
status: "draft"
created: "2026-12-20"
updated: "2026-12-21"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","simulation","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-013-adventure-alone-or-cooperatively]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-051-survival-stats-and-nonlethal-regeneration]]","[[BB-014-race-application]]"]
location: "Port.startMovement; src/shared/SurvivorCore/systems/Movement.luau; src/shared/SurvivorCore/systems/SpeedModifier.luau; src/shared/Eldoria/MovementModifiers.luau; src/client/EldoriaSprint.client.luau; src/client/EldoriaStance.client.luau"
state: "current"
superseded-by: 
---

# Sprint and stamina movement

## Purpose / Responsibility

Adopted movement applies server-configured sprint and race speed multiplier; Energy is session-only. Boolean SprintIntent is retained; verify rate limits, network ownership, cleanup and supported input.

Movement 2a adds server-authoritative speed modifiers, always on and configurable in the pure MovementModifiers module: sneak stance (factor 0.5, no sprint while sneaking), hit-slow (0.7 for 0.6 s, a new hit refreshes the timer and never stacks) and low-HP limp (linear from 1 at 30 % HP to 0.75 at 0 HP); the composed factor is clamped to at least 0.35. The boolean StanceIntent remote carries the absolute stance (true = sneaking); entering sneak is refused while dead or before the profile is loaded, every spawn resets to standing, and the stance is published as the character attribute EldoriaSneaking. The Port installs the provider in the fail-open vendor slot SpeedModifier before Movement starts; hit-slow is triggered by Hooks listeners on mob:attack and combat:hit, not by IncomingDamage. Movement remains the only WalkSpeed writer. No dodge, animation or HUD element in this slice.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: Port.startMovement; src/shared/SurvivorCore/systems/Movement.luau; src/shared/SurvivorCore/systems/SpeedModifier.luau; src/shared/Eldoria/MovementModifiers.luau; src/client/EldoriaSprint.client.luau; src/client/EldoriaStance.client.luau. Movement 2a evidence: Lune cases MovementModifiersCases, SpeedModifierCases and source guards in SurvivorCoreGuardCases; Studio behaviour of sneak, hit-slow and limp is UNVERIFIED. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
