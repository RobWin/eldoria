---
id: BB-079
type: building-block
title: Live tuning through ConfigService
status: draft
created: 2026-12-25
updated: 2026-12-25
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-070-telemetry-gameplay-hub-and-event-mapping]]"]
tags: ["building-block","live-ops","config","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-120-implement-versioned-economy-configuration-and-deterministic-balancing-simulations]]"]
decisions: ["[[DR-018-observability-alerting-and-live-ops-with-native-roblox-servi]]"]
uses: []
location: "src/server/Tuning.luau; src/server/LiveConfig.luau; src/server/EldoriaLiveConfig.server.luau; tests/shared/LiveConfigCases.luau"
state: current
superseded-by:
---

# Live tuning through ConfigService

## Purpose / Responsibility

Lets five game values be tuned and A/B tested without a release (epic #1, issue #354; ADR 0023 amendment 4). `Tuning` is the pure schema with defaults and ranges. `LiveConfig` is one server holder around `ConfigService` behind an injected port. A value is frozen where it is used: run values on the run record, bag windows on each bag, stash capacity on a new settlement section.

## Interfaces

Keys: `run_timeout_seconds`, `extract_channel_seconds` (per player), `death_bag_ttl_seconds`, `death_bag_owner_only_seconds`, `stash_capacity` (global). Every call is in `pcall`. A missing, unavailable, wrongly typed, non-finite or out-of-range value is rejected and the code default is used, never clamped. The per-player snapshot is prefetched on join in a spawned task, `GetValue` runs only where the value is used (that call is the experiment exposure), and snapshots refresh on `UpdateAvailable` and are released on leave. Before the prefetch ends or while uninstalled, the default is used. The composition-root script `EldoriaLiveConfig.server.luau` only wires the holder; the roots in EldoriaServer, ExpeditionWorld and EldoriaSettlement read from it. Clients never read the values. Defaults of the death bag windows since 2026-12-25: owner-only 300 s (owner decision), TTL 600 s (assumption of the orchestrator, not an owner decision).

## Quality / Performance

No yield in gameplay calls and no polling. Lune tests with a fake port (`tests/shared/LiveConfigCases.luau`) cover fallback, wrong type, range, enrollment timing, refresh and release.

## Open issues

Tested with a fake port only. The real `ConfigService` calls, experiment enrollment and the `UpdateAvailable` refresh have not run in Studio or a published experience, and the API names were not re-checked against the engine. Nothing is published to Creator Hub and no experiment exists; both need owner approval. A per-player experiment on `stash_capacity` needs a join gate. No price key exists because no purchase exists.
