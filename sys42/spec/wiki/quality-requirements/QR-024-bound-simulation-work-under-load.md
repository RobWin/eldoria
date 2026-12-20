---
id: "QR-024"
type: "quality-requirement"
title: "Bound simulation work under load"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-030-resolve-melee-attacks-on-the-server]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]"]
tags: ["quality-requirement","performance"]
dimensions: ["efficient","reliable"]
priority: "must"
testable: true
---

# Bound simulation work under load

**Scenario (Q42 quality scenario).**

- **Source.** Simulation scheduler
- **Stimulus.** Receives a large delta, high entity count or delayed work
- **Environment.** Deterministic fake-clock test and representative Studio profiling scene
- **Response.** Respect explicit work/catch-up budget and cancel stale work; do not block frame callbacks on persistence
- **Measure.** No execution exceeds configured per-step work/catch-up limit in deterministic tests; record server frame time and queue depth under named load before setting numerical release budget

**Applies to.** [[FR-002-explore-connected-fantasy-regions]], [[FR-013-adventure-alone-or-cooperatively]], [[FR-030-resolve-melee-attacks-on-the-server]], [[FR-032-communicate-hostile-attacks-and-combat-outcomes]].

**Delivery:** [#1](https://github.com/RobWin/eldoria/issues/1), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40). Targets are proposed; execution evidence is pending.
