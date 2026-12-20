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
