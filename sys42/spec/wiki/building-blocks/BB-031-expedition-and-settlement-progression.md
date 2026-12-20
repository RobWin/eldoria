---
id: "BB-031"
type: "building-block"
title: "Expedition and settlement progression"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","extraction","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-003-secure-expedition-loot]]","[[FR-004-build-a-persistent-settlement]]","[[FR-033-separate-carried-loot-from-secured-property]]","[[FR-034-resolve-defeat-and-extraction-without-conflicting-outcomes]]","[[FR-035-resume-after-a-normal-disconnection]]","[[FR-036-store-and-retrieve-property-at-a-personal-settlement]]","[[FR-037-place-and-upgrade-owned-settlement-structures]]","[[QR-002-recover-interrupted-transactions]]","[[QR-018-durable-recovery-of-confirmed-progress]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-008-keep-transient-simulation-separate-from-durable-player-state]]","[[DR-011-use-state-machines-before-complex-npc-planners]]"]
uses: ["[[BB-030-canonical-item-inventory-and-equipment-domain]]","[[BB-016-player-persistence-baseline]]","[[BB-005-studio-owned-world-and-runtime-objects]]"]
location: "Target capability; existing world and persistence baseline"
state: "target"
superseded-by: 
---

# Expedition and settlement progression

## Purpose / Responsibility

Authoritative run outcomes, secure-state transitions, protected persistent storage and building. Evaluate existing SurvivorCore primitives and placement helpers. No separate implemented expedition or building system verified.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **target**. Target means a proposed responsibility, not an implemented module.
- Location: Target capability; existing world and persistence baseline.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
