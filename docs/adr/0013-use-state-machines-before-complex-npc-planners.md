# ADR 0013: Use state machines before complex NPC planners

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence. For hostile enemies the question of behaviour trees is answered by [ADR 0026](https://github.com/RobWin/eldoria/blob/main/docs/adr/0026-give-enemies-a-personality-with-utility-decisions-and-small-behaviour-trees.md).

## Context

NPCs and expedition outcomes require understandable transitions and cancellation.

## Decision drivers

FR-002, FR-028, FR-029, FR-032, FR-034; QR-014, QR-017, QR-022, QR-024. See linked delivery issues [#1](https://github.com/RobWin/eldoria/issues/1), [#3](https://github.com/RobWin/eldoria/issues/3), [#40](https://github.com/RobWin/eldoria/issues/40).

## Decision

Use explicit state machines with legal transitions and deterministic priority (e.g. Idle, Patrol, Chase, Attack, Retreat, Dead). Expedition terminal outcome is an authoritative domain transition, not NPC logic. Use engine pathfinding with bounded retries; cancel stale paths and AI tasks when entity leaves. Evaluate Behavior Trees only for complex reusable decisions with evidence; no mandatory GOAP, LLM or general planner.

## Alternatives considered

Ad hoc boolean flags (invalid combinations); universal behavior tree/planner for simple agents (overhead).

## Consequences and verification

Test transition table, timeout, invalidation, defeat/extraction race, path failure and teardown using fake time. Profile AI cadence; existing SurvivorCore AI is a candidate, not an additional competing system.

## Migration and delivery

Apply in small verified slices within [#1](https://github.com/RobWin/eldoria/issues/1), [#3](https://github.com/RobWin/eldoria/issues/3), [#40](https://github.com/RobWin/eldoria/issues/40). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.
