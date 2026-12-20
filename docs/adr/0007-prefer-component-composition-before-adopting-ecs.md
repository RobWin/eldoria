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
