---
id: "BB-053"
type: "building-block"
title: "Sprint and stamina movement"
status: "draft"
created: "2026-12-20"
updated: "2026-12-22"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","simulation","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-013-adventure-alone-or-cooperatively]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-051-survival-stats-and-nonlethal-regeneration]]","[[BB-014-race-application]]"]
location: "Port.startMovement; src/shared/SurvivorCore/systems/Movement.luau; src/shared/SurvivorCore/systems/SpeedModifier.luau; src/shared/SurvivorCore/systems/DodgeProvider.luau; src/shared/Eldoria/MovementModifiers.luau; src/shared/Eldoria/DodgeRules.luau; src/client/EldoriaSprint.client.luau; src/client/EldoriaStance.client.luau; src/client/EldoriaMovementPose.client.luau; src/shared/Eldoria/MovementPose.luau; src/shared/Eldoria/DeathRagdoll.luau; src/server/EldoriaDeathRagdoll.server.luau; src/client/EldoriaDeathRagdoll.client.luau"
state: "current"
superseded-by: 
---

# Sprint and stamina movement

## Purpose / Responsibility

Adopted movement applies server-configured sprint and race speed multiplier; Energy is session-only. Boolean SprintIntent is retained; verify rate limits, network ownership, cleanup and supported input.

Movement 2a adds server-authoritative speed modifiers, always on and configurable in the pure MovementModifiers module: sneak stance (factor 0.5, no sprint while sneaking), hit-slow (0.7 for 0.6 s, a new hit refreshes the timer and never stacks) and low-HP limp (linear from 1 at 30 % HP to 0.75 at 0 HP); the composed factor is clamped to at least 0.35. The boolean StanceIntent remote carries the absolute stance (true = sneaking); entering sneak is refused while dead or before the profile is loaded, every spawn resets to standing, and the stance is published as the character attribute EldoriaSneaking. The Port installs the provider in the fail-open vendor slot SpeedModifier before Movement starts; hit-slow is triggered by Hooks listeners on mob:attack and combat:hit, not by IncomingDamage. Movement remains the only WalkSpeed writer. No dodge, animation or HUD element in this slice.

Movement 2b (server slice) adds a dodge, always on and tunable in the pure DodgeRules module: Energy cost 25, cooldown 1.2 s, invulnerability frames 0.35 s, dash duration 0.25 s. The DodgeIntent remote carries no payload; the client keeps the dash direction. Vendor Movement gets the rules through the require-free slot DodgeProvider (no vendor-to-Eldoria require; nothing installed means every dodge is refused). A dodge is refused while dead or not spawned, before the profile is loaded, during the cooldown or below the Energy cost, and a refusal changes nothing. An accepted dodge spends the cost exactly once through the stat API (in addition to any sprint drain; sneaking is allowed), restarts the regen delay, starts cooldown and i-frames, and publishes the character attributes EldoriaDodgeSeq, EldoriaDodgeUntil (server time) and EldoriaDodgeDuration (the configured dash length). The client dash length is latency independent: the full published duration (client cap 0.5 s) is used when the confirmation is fresh (Until not more than 0.5 s in the past), otherwise no dash. It is never refunded; dodge state is cleared on every spawn and on leave. Port.startMovement owns the single incoming-damage hook: 0 while dodging, otherwise the armor mitigation that Port.startEquipment fills in. A dodged hit therefore deals 0 damage and triggers no hit-slow, while mob:attack and combat:hit still fire with damage 0. Known gaps: the client dash movement is client-owned physics and is not verified by the server (known anti-cheat gap, no displacement verification); i-frames end at server T+0.35 while the server sees the latency-shifted dash end only at about T+2L+0.25, so i-frame coverage of the dash degrades beyond ~50 ms one-way latency; the latency case is UNVERIFIED in Studio.

Visible crouch and roll (client only, no server change): src/client/EldoriaMovementPose.client.luau poses every player's character locally from the replicated attributes EldoriaSneaking and EldoriaDodgeSeq, as layers on the shared per-character CharacterJointWriter; the maths is pure in src/shared/Eldoria/MovementPose.luau. The roll is visual only (0.4-0.6 s) and outlasts the 0.35 s i-frames. Known risk: it brings torso and head near the ground on the locally simulated character, so contacts could alter the dash. Evidence: Lune cases MovementPoseCases and CharacterJointWriterCases; Studio look, AnimationConstraint rigs and collision behaviour are UNVERIFIED.

Player death ragdoll (presentation only): src/server/EldoriaDeathRagdoll.server.luau disables the R15 AnimationConstraints except Root on Humanoid.Died and lets the 15 whitelisted body parts collide; src/client/EldoriaDeathRagdoll.client.luau hands the crouch or roll offset of the Root joint over to HumanoidRootPart on the owning client and clears it on the others; the rules (whitelist, no-op for R6, Motor6D or missing ball sockets, 40 studs/s cap) are in src/shared/Eldoria/DeathRagdoll.luau. The CharacterJointWriter neither writes nor restores a dead character, and applyRace (BB-014) skips a dead Humanoid. Loot and death drop are unchanged. Evidence: Lune cases DeathRagdollCases; the scripts are UNVERIFIED in Studio (only a server-side spike of the same property changes was run).

## Evidence and location

Current source responsibility (not fully runtime verified). Location: Port.startMovement; src/shared/SurvivorCore/systems/Movement.luau; src/shared/SurvivorCore/systems/SpeedModifier.luau; src/shared/SurvivorCore/systems/DodgeProvider.luau; src/shared/Eldoria/MovementModifiers.luau; src/shared/Eldoria/DodgeRules.luau; src/client/EldoriaSprint.client.luau; src/client/EldoriaStance.client.luau. Movement 2a evidence: Lune cases MovementModifiersCases, SpeedModifierCases and source guards in SurvivorCoreGuardCases; Studio behaviour of sneak, hit-slow and limp is UNVERIFIED. Movement 2b evidence: Lune cases DodgeRulesCases (fake clock), the DodgeIntent and IncomingDamage hook guards in SurvivorCoreGuardCases and IncomingDamageCases; Studio behaviour of the dodge is UNVERIFIED. Behaviour evidence (Lune only, fake engine environment tests/shared/RobloxFakes.luau): MovementBehaviourCases loads the real vendor Movement and exercises the SprintIntent, StanceIntent and DodgeIntent handlers, the Heartbeat tick, spawn reset and PlayerRemoving cleanup; this is not Studio evidence and gives no line coverage. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
