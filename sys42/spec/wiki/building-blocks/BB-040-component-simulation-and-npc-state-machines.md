---
id: "BB-040"
type: "building-block"
title: "Component simulation and NPC state machines"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: []
tags: ["building-block","simulation","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
decisions: ["[[DR-005-prefer-component-composition-before-adopting-ecs]]","[[DR-006-use-engine-scheduling-with-bounded-simulation-work]]","[[DR-011-use-state-machines-before-complex-npc-planners]]","[[DR-012-stream-worlds-and-profile-before-optimizing]]"]
uses: ["[[BB-034-ranged-combat-magic-and-ability-lifecycle]]","[[BB-042-validated-content-and-asset-definition-registry]]"]
location: "Target: server/simulation/components, systems and ai"
state: "target"
superseded-by: 
---

# Component simulation and NPC state machines

## Purpose / Responsibility

Compose active entities and reusable behaviors with explicit ownership and cleanup; native engine scheduling, bounded work and pathfinding. Simple FSM first; ECS/BT only after measured evidence.

## Interfaces

Use the explicit dependencies in the native white-box projection. The block is a responsibility boundary, not a mandatory separate package.

## Evidence and location

Target: server/simulation/components, systems and ai. Proposed, not implemented. See linked decisions and requirements.

## Quality / Performance

Verify linked quality scenarios before marking implementation current.
