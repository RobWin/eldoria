---
id: "DR-006"
type: "decision-record"
title: "Use engine scheduling with bounded simulation work"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-016-responsive-combat-feedback]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
tags: ["decision-record","simulation"]
aliases: ["ADR-0008"]
kind: "architecture"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[QR-016-responsive-combat-feedback]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
---

# ADR 0008: Use engine scheduling with bounded simulation work

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Frame budget, server scheduling and network load matter more than request throughput alone.

## Decision drivers

FR-002, FR-013, FR-030, FR-032; QR-016, QR-017, QR-022, QR-024. See linked delivery issues [#1](https://github.com/RobWin/eldoria/issues/1), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40).

## Decision

Use RunService phases appropriate to physics/rendering; use event-driven inventory/crafting/commerce and timer-driven world systems. Choose explicit cadence/delta-time, bounded catch-up and work budgets for simulation; stagger NPC updates and avoid one Heartbeat loop per object. A local fixed-step simulation is optional only for a defined need. Never yield for DataStore or HTTP in frame callbacks; queue durable work separately with backpressure.

## Alternatives considered

Custom global game loop replacing Roblox (redundant); unbounded per-entity polling (load spikes); update all systems per frame (waste).

## Consequences and verification

Document cadence, ownership and cancellation. Treat AI 5–10 Hz and other example rates as profiling hypotheses, not commitments. Test fake-clock scheduling, large delta-time, cancellation and overload; measure representative frame/server cost.

## Migration and delivery

Apply in small verified slices within [#1](https://github.com/RobWin/eldoria/issues/1), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0008-use-engine-scheduling-with-bounded-simulation-work.md)
