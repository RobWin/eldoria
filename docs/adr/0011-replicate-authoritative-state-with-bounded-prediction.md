# ADR 0011: Replicate authoritative state with bounded prediction

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Network round trips affect player feedback; replication and StreamingEnabled can deliver incomplete or reordered data.

## Decision drivers

FR-013, FR-021, FR-023, FR-030, FR-032, FR-049; QR-005, QR-006, QR-012, QR-016, QR-021. See linked delivery issues [#30](https://github.com/RobWin/eldoria/issues/30), [#31](https://github.com/RobWin/eldoria/issues/31), [#33](https://github.com/RobWin/eldoria/issues/33), [#36](https://github.com/RobWin/eldoria/issues/36), [#39](https://github.com/RobWin/eldoria/issues/39).

## Decision

Prefer Roblox replication for physical objects; explicit owner-scoped snapshots and revisioned deltas for private inventory/UI when needed. Apply monotonic revisions, detect gaps and request resync; invalidate stale item references. Predict local animations/UI previews only, reconcile rejection, and keep economy and damage authority on server. Use reliable channels for commands/results and appropriate lossy channels only for ephemeral effects. Evaluate engine-provided prediction/rollback before custom netcode; do not assume prerequisites or availability.

## Alternatives considered

Wait for every server response before feedback (lag); client-authoritative outcomes (cheat); custom transport/rollback stack (premature).

## Consequences and verification

Test duplicate, delayed, lost/out-of-order updates and reconnect, and isolate other players' private state. No unbounded remote payload, replay history or polling. Measure latency using defined device/network scenarios.

## Migration and delivery

Apply in small verified slices within [#30](https://github.com/RobWin/eldoria/issues/30), [#31](https://github.com/RobWin/eldoria/issues/31), [#33](https://github.com/RobWin/eldoria/issues/33), [#36](https://github.com/RobWin/eldoria/issues/36), [#39](https://github.com/RobWin/eldoria/issues/39). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.
