# ADR 0015: Use deterministic gameplay tests and isolated engine verification

**Status:** Proposed target decision for review in this PR. Apply the architecture guardrails to new work; existing code is not claimed compliant. Optional framework adoption requires separate evidence.

## Context

Existing CI has Lune catalog tests and isolated test place builds, not full engine playtests.

## Decision drivers

FR-025, FR-055; QR-007, QR-013, QR-014, QR-022, QR-023, QR-024, QR-025. See linked delivery issues [#18](https://github.com/RobWin/eldoria/issues/18), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40).

## Decision

Keep pure rules independent of Roblox Instances, using injected clock/RNG and narrow adapters when meaningful. Execute real source tests for invariants, invalid input, concurrency and failure. Extend existing Lune harness; native TestService in disposable Studio place for engine behavior, StudioTestService/multiplayer and device testing for replication/UX. Use Open Cloud only with isolated credentials and approved test universe. Record exact commands and observed results; static build is not runtime test.

## Alternatives considered

Manual-only tests (regression risk); simulate entire engine with mocks (false confidence); add overlapping test frameworks without need.

## Consequences and verification

Every changed behavior has applicable regression tests and linked evidence; no skipped mandatory checks. Add test coverage incrementally in #39 and gameplay stories. Keep CI blocking; no production publishing/data.

## Migration and delivery

Apply in small verified slices within [#18](https://github.com/RobWin/eldoria/issues/18), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40). Preserve the existing Rojo/Studio ownership boundary, public contracts and save compatibility. Record the change, regression evidence and unresolved risks in the existing issue checklist. Do not rewrite the game or adopt a new dependency just to satisfy this document.
