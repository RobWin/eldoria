---
id: "DR-012"
type: "decision-record"
title: "Stream worlds and profile before optimizing"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-016-responsive-combat-feedback]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
tags: ["decision-record","performance"]
aliases: ["ADR-0014"]
kind: "architecture"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-016-responsive-combat-feedback]]","[[QR-017-playable-client-frame-rate]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-024-bound-simulation-work-under-load]]"]
---

# ADR 0014: Stream worlds and profile before optimizing

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Large fantasy regions and mobile devices have memory, frame-time and network constraints.

## Decision drivers

FR-002, FR-013, FR-020, FR-045; QR-006, QR-016, QR-017, QR-022, QR-024. See linked delivery issues [#1](https://github.com/RobWin/eldoria/issues/1), [#7](https://github.com/RobWin/eldoria/issues/7), [#32](https://github.com/RobWin/eldoria/issues/32), [#39](https://github.com/RobWin/eldoria/issues/39).

## Decision

Evaluate native instance streaming, model LOD, collision fidelity and spatial queries first. Client must tolerate streamed-out instances; server never assumes client has full world. Set representative scene/device/network budgets using QR-016/017; record server CPU, memory, entity count and frame distribution. Optimize measured hotspots with bounded queries, batching or pooling only if lifecycle and ownership remain correct. Parallel Luau only for demonstrated suitable workloads.

## Alternatives considered

Load all world assets (mobile cost); premature pooling, bespoke spatial index or parallelism (complexity).

## Consequences and verification

Capture comparable before/after MicroProfiler and device results. Test streaming boundaries, respawn, missing visual instances and repeated spawn/despawn. Proposed thresholds require measured baseline; no false performance claims.

## Migration and delivery

Apply in small verified slices within [#1](https://github.com/RobWin/eldoria/issues/1), [#7](https://github.com/RobWin/eldoria/issues/7), [#32](https://github.com/RobWin/eldoria/issues/32), [#39](https://github.com/RobWin/eldoria/issues/39). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0014-stream-worlds-and-profile-before-optimizing.md)
