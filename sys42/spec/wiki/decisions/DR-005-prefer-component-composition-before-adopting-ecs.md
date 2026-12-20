---
id: "DR-005"
type: "decision-record"
title: "Prefer component composition before adopting ECS"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]"]
tags: ["decision-record","simulation"]
aliases: ["ADR-0007"]
kind: "architecture"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]"]
---

# ADR 0007: Prefer component composition before adopting ECS

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Roblox Models, Attributes and CollectionService already support composition. Numerous NPCs may later need efficient iteration.

## Decision drivers

FR-002, FR-013, FR-020, FR-030; QR-007, QR-013, QR-017, QR-022. See linked delivery issues [#18](https://github.com/RobWin/eldoria/issues/18), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40).

## Decision

Compose capabilities such as Health, Movement, Loot, Equipment and Abilities through focused modules and explicit lifecycle. Tags discover relevant instances; register/unregister on tag and ancestry changes; avoid per-instance duplicate scripts. Use simple tables and services for durable domain objects. ECS (Matter OR Jecs) is an optional measured evolution for simulation-heavy systems, not a requirement for every item or transaction.

## Alternatives considered

Deep inheritance (combinatorial subclasses); mandatory ECS for everything (overhead and persistence impedance); several ECS runtimes (competing authorities).

## Consequences and verification

First prove component contracts and cleanup. Profile a representative NPC workload against baseline before proposing ECS, with documented migration, source/replication boundary and reproducible benchmark. Do not install an ECS solely on this ADR.

## Migration and delivery

Apply in small verified slices within [#18](https://github.com/RobWin/eldoria/issues/18), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0007-prefer-component-composition-before-adopting-ecs.md)
