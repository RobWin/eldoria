# ADR 0002: Pinned Roblox toolchain

**Status:** Accepted for the initial engineering foundation

## Decision

Pin Rokit-managed versions of Rojo, StyLua, Selene, Luau LSP, Lune, and pesde in `rokit.toml`. Use the same versions locally and in CI.

## Rationale

This gives Windows contributors a reproducible installation and avoids depending on tools installed globally. Pesde is present for future dependency work, but the initial migration adds no third-party runtime dependency.

## Consequences

Tool versions must be updated deliberately with release and compatibility review. CI setup action versions also need routine security updates and should eventually be pinned to full commit SHAs.


## 2026-12-20 extension

The pinned Lune runtime is the initial deterministic unit-test runner and native TestService is the isolated engine-test framework. CI now compiles source, checks portable strict types, runs actual catalog tests and builds separate code/engine artifacts. pesde is retained, with valid target metadata, Wally index support and lockfile gate for future approved dependencies. The SurvivorCore pinned demo is built in a separate evaluation job only; do not introduce runtime dependencies until #18/#40 and applicable acceptance tests support the choice. See [reuse strategy](../REUSE-STRATEGY.md) and [test strategy](../TEST-STRATEGY.md).
