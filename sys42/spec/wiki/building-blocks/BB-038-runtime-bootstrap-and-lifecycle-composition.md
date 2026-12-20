---
id: "BB-038"
type: "building-block"
title: "Runtime bootstrap and lifecycle composition"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: []
tags: ["building-block","architecture","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-022-release-gameplay-resources-deterministically]]"]
decisions: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]","[[DR-005-prefer-component-composition-before-adopting-ecs]]","[[DR-013-use-deterministic-gameplay-tests-and-isolated-engine-verification]]"]
uses: ["[[BB-030-canonical-item-inventory-and-equipment-domain]]","[[BB-032-persistent-profile-and-transaction-boundary]]","[[BB-034-ranged-combat-magic-and-ability-lifecycle]]","[[BB-039-authoritative-command-boundary]]","[[BB-040-component-simulation-and-npc-state-machines]]"]
location: "Target: server/Bootstrap.server.luau and focused lifecycle modules"
state: "target"
superseded-by: 
---

# Runtime bootstrap and lifecycle composition

## Purpose / Responsibility

Own explicit startup order, dependencies, registration and reverse cleanup; initialize existing modules incrementally. Client bootstrap follows the same rules without server authority. No hidden service locator or work at import.

## Interfaces

Use the explicit dependencies in the native white-box projection. The block is a responsibility boundary, not a mandatory separate package.

## Evidence and location

Target: server/Bootstrap.server.luau and focused lifecycle modules. Proposed, not implemented. See linked decisions and requirements.

## Quality / Performance

Verify linked quality scenarios before marking implementation current.
