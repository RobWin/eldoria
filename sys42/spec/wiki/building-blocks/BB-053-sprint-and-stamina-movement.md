---
id: "BB-053"
type: "building-block"
title: "Sprint and stamina movement"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","simulation","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-013-adventure-alone-or-cooperatively]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-051-survival-stats-and-nonlethal-regeneration]]","[[BB-014-race-application]]"]
location: "Port.startMovement; src/shared/SurvivorCore/systems/Movement.luau; src/client/EldoriaSprint.client.luau"
state: "current"
superseded-by: 
---

# Sprint and stamina movement

## Purpose / Responsibility

Adopted movement applies server-configured sprint and race speed multiplier; Energy is session-only. Boolean SprintIntent is retained; verify rate limits, network ownership, cleanup and supported input.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: Port.startMovement; src/shared/SurvivorCore/systems/Movement.luau; src/client/EldoriaSprint.client.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
