---
id: "BB-016"
type: "building-block"
title: "Player persistence baseline"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]","[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","persistence","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-014-resume-saved-progression]]","[[FR-035-resume-after-a-normal-disconnection]]","[[QR-002-recover-interrupted-transactions]]","[[QR-018-durable-recovery-of-confirmed-progress]]"]
decisions: []
uses: ["[[BB-044-adopted-survivorcore-inventory-and-server-port]]","[[BB-014-race-application]]"]
location: "src/server/EldoriaPersistence.server.luau"
state: "current"
superseded-by: 
---

# Player persistence baseline

## Purpose / Responsibility

DataStoreService GetAsync hydrates old v1 profiles. All save operations are explicitly disabled until persistence v2 (#12). No durable progress, transaction safety or release readiness is claimed.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaPersistence.server.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.


Current audit: [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
