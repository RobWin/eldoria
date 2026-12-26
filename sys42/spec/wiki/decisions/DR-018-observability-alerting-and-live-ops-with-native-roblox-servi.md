---
id: "DR-018"
type: "decision-record"
title: "Observability, alerting and live-ops with native Roblox services"
status: "draft"
created: "2026-12-21"
updated: "2026-12-25"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-119-instrument-economy-and-progression-with-native-roblox-analyticsservice]]","[[BB-060-pure-telemetry-core]]","[[BB-065-telemetry-analyticsservice-adapter-and-lifecycle-root]]"]
tags: ["decision-record","observability"]
aliases: ["ADR-0023"]
kind: "architecture"
drivers: ["[[FR-119-instrument-economy-and-progression-with-native-roblox-analyticsservice]]"]
---

# ADR 0023: Observability, alerting and live-ops with native Roblox services

**Status:** Accepted (owner, 2026-12-21)

## Context

Eldoria has no telemetry, crash visibility, alerting or kill switch in `src/` (only ad hoc `warn`/`print`). ARCHITECTURE.md:41 and SOLUTION-STRATEGY.md:27 already prefer `AnalyticsService` with post-commit events, and FR-119/FR-120 name economy instrumentation and ConfigService, but no ADR, FR or QR covers error reporting, crash handling, alerting, incident response or product metrics. The expedition loop and a server-side player death handler do not exist yet (docs/EXPEDITION-DESIGN.md, A1), so run metrics have no hook points today. Research and the full metric plan are in [OBSERVABILITY-AND-MONETIZATION.md](../OBSERVABILITY-AND-MONETIZATION.md).

### Sourced facts (create.roblox.com/docs, fetched 2026-12-21 through a summarizing tool; re-check before coding)

| Fact | Source |
| --- | --- |
| Error Report shows server and client Luau errors/warnings with stack traces; up to 100 ignore/group rules; 500 unique errors and 500 warnings; counts reset every 6 hours. | /production/analytics/error-report |
| Crashes page covers server crashes only, split into out-of-memory and platform crashes, with memory snapshots for out-of-memory. | /production/analytics/crashes |
| Alerts: threshold or percent-change on performance and data store metrics only; max 20; needs 100+ DAU; delivery by webhook (Slack, Discord, PagerDuty named); payload schema undocumented. No alerts on custom events or revenue. | /production/analytics/alerts |
| `AnalyticsService` events (economy, funnel, onboarding funnel, custom) work only from the server in published experiences. Global limit `120 + 20 * CCU` requests per minute; 100 custom event names; 10 funnels; 3 custom fields with string values; currency cap stated as 5 and 10 on different pages. | /reference/engine/classes/AnalyticsService, /production/analytics/event-types, economy-events, custom-fields |
| `ConfigService` is server-only; publish propagates within seconds up to 5 minutes (or 15-minute gradual rollout); 100 keys per repository; experiments run 14-60 days with up to 2 variants plus control. | /production/configs and the Roblox configs skill |
| Built-in dashboards already provide DAU, retention, session time, revenue, ARPPU/ARPDAU, payer conversion and benchmarks. | /production/analytics/analytics-dashboard |

## Decision

1. **Native services first.** Use Roblox Error Report, Crashes, Performance dashboards, Alerts, Analytics Dashboard/Explore and ConfigService. No third-party telemetry, error-tracking or feature-flag service and no new dependency (REUSE-STRATEGY). A custom HTTP alert path is allowed only later, behind its own reuse decision and ADR amendment.
2. **One telemetry module owns `AnalyticsService`.** (See the AMENDMENT 2026-12-21 below for the current location.) Target location `src/server/infrastructure/telemetry/` (GAME-ARCHITECTURE-PATTERNS.md:25). It is infrastructure: it owns no domain state, has explicit `start`/`shutdown` (no work on `require`, no unmanaged loops), and exposes only typed intents (`economy`, `funnel`, `custom`).
3. **Telemetry is non-authoritative and never gates outcomes.** Events are emitted after the durable or committed outcome, inside `pcall`, and failure is swallowed and counted. No telemetry call in frame callbacks. A rejected or replayed action must not emit a success event. Clients never call `AnalyticsService`; funnel step numbers come from server state only.
4. **Taxonomy is governed.** Event names, currencies (plan for 5), funnels and custom fields live in one validated definitions table with stable names. Pure event builders validate names, enums, string-only fields, positive amounts and caps. Prefer one event name plus custom fields, value buckets instead of raw numbers, and batching with a bounded flush for high-frequency counters. No personal data or player-controlled text in fields.
5. **Economy events come from the single inventory/currency authority**, after commit, with `endingBalance` read after the write. Purchase-related events remain blocked until purchases are approved (ADR-0018).
6. **Live-ops through ConfigService.** Risky features (extraction entry, shop, trading, loot tables) get a config kill switch with a safe in-code default, `pcall` on first load, and refresh between runs rather than mid-run. Config values are tunables only, never per-player state or secrets. Publishing and rollback of configs, and starting any experiment, need explicit owner approval.
7. **Alerting.** Configure Creator Hub alerts via webhook to a team channel once the experience is published with 100+ DAU: client crash rate, out-of-memory exits, server memory/CPU/FPS, CCU and session-time drops, data store usage. Thresholds are set after 7-14 days of data. Verify the webhook payload with a test alert. Alerts on business or exploit signals are out of scope until the custom path in decision 1 is approved.
8. **Release hygiene.** Publish to a non-production place first, watch "new since version" in Error Report and the alerts for a soak period, then promote. Production publishing is never automatic (AGENTS.md). Maintain a short incident runbook (who flips which config, how to roll back).
9. **Privacy.** Error messages avoid IDs and coordinates (grouping and privacy). Analytics payloads follow the same rule.
10. **Scope of this ADR.** It authorizes the pure telemetry core (`TelemetryEvents`, `Telemetry`) with Lune tests, not wired into gameplay. It enables no purchase, adds no real `AnalyticsService` adapter or composition-root wiring, and changes no persistence behavior. All save writes stay OFF. Wiring needs the expedition loop, a server death handler and the currency/inventory authority, and is a later slice.

### AMENDMENT 2026-12-21 to decision 2 (location)

The pure core lives flat at `src/server/TelemetryEvents.luau` and `src/server/Telemetry.luau`, not under `src/server/infrastructure/telemetry/`. Reasons: the existing pure slices are flat; `tests/run.luau` loads modules with `luau.load`, so relative requires do not work; and AGENTS.md says not to create empty packages just to match the target tree. `src/server/infrastructure/telemetry/` remains the later target for the real adapter and composition root.

### AMENDMENT 2026-12-21 (2) to decision 10 (scope: adapter and composition root)

The owner chose, in this session, to build the real `AnalyticsService` adapter next (answer "AnalyticsService-Adapter bauen"). Decision 10 is therefore widened by exactly this: a thin adapter (`TelemetryAdapter`, service and enums injected, Lune-tested with fakes), an injectable lifecycle module (`TelemetryRoot`: PlayerRemoving flush, cancellable periodic flush, BindToClose shutdown, Lune-tested with fakes) and a few-line `.server.luau` composition root that only wires them. Location stays flat in `src/server/` for the same reasons as the first amendment. Still out of scope: any gameplay event hook, the ConfigService kill switch (own slice, needs fallback/wrong-type tests and owner approval for config publishing), a `TelemetryHub` holder (no consumer yet), purchases, and persistence. The composition-root script is not executed in Lune or Studio in this slice; that stays an explicit limitation.

### AMENDMENT 2026-12-22 (3) to decision 10 (scope: gameplay hooks and TelemetryHub)

The owner asked, in this session, to build the telemetry and analytics data into the current code so playtests can be tested end to end ("Wenn ich bitte in den aktuellen Code einbauen, sodass das auch Ende zu Ende getestet werden kann") and answered "Ja, beides" to automatic tests plus wiring. Amendment 2 excluded gameplay event hooks and a `TelemetryHub`; this amendment widens decision 10 by exactly: a `TelemetryHub` holder (never yields, never throws, no-op while uninstalled), a pure `TelemetryGameplay` mapping from gameplay facts to telemetry calls, eight hook lines in `EldoriaServer.server.luau` placed after the authoritative commit, a Studio log line per event that reaches the adapter (`TelemetryStudioLog`), and the onboarding step 1 "Player Joined". Emitted: custom `PlayerDeath` (no cause field) and counters `EnemyKilled`, `ItemHarvested`, `ItemCrafted`, `ItemConsumed`, `LootGranted` (CustomField01 item/recipe/enemy id, CustomField02 source Grant, Enemy or StarterChest, value = amount really placed). Still out of scope: economy events, the Run funnel, `RunEnded`, `GearLost`, the death cause, ground bag pickups, the ConfigService kill switch, purchases and persistence.

### AMENDMENT 2026-12-25 (4): live tuning and A/B experiments through ConfigService (epic #1)

The owner asked (epic #1) that game values can be tuned without a release and that A/B experiments are possible. This amendment adds the server-side tuning layer; it widens decision 10 by exactly: a pure `Tuning` schema, a `LiveConfig` holder around `ConfigService` behind an injected port, a composition-root script `EldoriaLiveConfig.server.luau`, and five tuned keys wired into the run controller, the ground bags and the settlement chest.

API used (from the official Roblox skill rbx-configs-experimentation as quoted by the lead; server only; NOT re-checked against the engine and NOT executed): `ConfigService:GetConfigAsync()` (global snapshot), `ConfigService:GetConfigForPlayerAsync(player)` (per-player snapshot, the one experiments use), `snapshot:GetValue(key)`, `snapshot:Refresh()`, `snapshot.UpdateAvailable`. Rules:

- Every call is inside `pcall`. Missing, unavailable, wrongly typed, non-finite or out-of-range values are REJECTED and the code default (today's constant) is used; values are never clamped. No function reads all keys.
- The per-player snapshot is prefetched on join in a spawned task (never yielding inside `RunController.start` or any gameplay call). `GetValue(key)` runs only at the moment the value is used; that first call is the experiment exposure and enrolls the player. Before the prefetch finishes the default is used without calling `GetValue` (no enrollment). Snapshots refresh on `UpdateAvailable` and are released on leave.
- One holder (`LiveConfig`) is shared by the roots (`EldoriaServer` bags, `ExpeditionWorld` run, `EldoriaSettlement` stash), like `TelemetryHub`; it is a no-op returning defaults while uninstalled.
- A value is frozen where it is used: the run values on the run record at start, the death-bag windows on each bag at creation, the capacity on a section at creation. A change never alters a running run or an existing bag.

| Key | Type | Default | Range | Scope | Takes effect |
| --- | --- | --- | --- | --- | --- |
| `run_timeout_seconds` | number | 3600 | 60..14400 | per player | at the start of a run; the run keeps it (also the `ExpeditionEndsAt` attribute the HUD shows) |
| `extract_channel_seconds` | number | 5 | 1..60 | per player | at the start of a run; the run keeps it (`ExpeditionChannelEndsAt` is sent by the server) |
| `death_bag_ttl_seconds` | number | 600 (assumption of the orchestrator 2026-12-25, not an owner decision; was 300) | 30..1800 | global | when a death bag is created; stored per bag |
| `death_bag_owner_only_seconds` | number | 300 (owner decision 2026-12-25; was 120) | 0..900 | global | when a death bag is created; stored per bag. If it is not shorter than the TTL both keys fall back to their defaults |
| `stash_capacity` | integer | 20 | 1..24 | global | when a NEW settlement section is created; saved or imported sections keep their capacity; lowering uses the existing overflow rules, nothing is removed |

Notes: the stash maximum is 24 because `WeaponInstances.MAX_SHIELD_RECORDS` (32) must cover the chest, 7 grid slots and one worn shield (a test checks this); the chest never exceeds 1000. The capacity is global, not per player, because the section is created on join before a per-player prefetch could finish; an experiment on it would need a join gate (open). The clients never read these values: the HUD gets the run end and channel end as server-set player attributes, and the bag lock text is built on the server from the remaining seconds. `ABORT_CHANNEL_SECONDS` and `ABORT_DAMAGE_LOCK_SECONDS` are still read by the client from `ExpeditionConfig` and are deliberately NOT tunable. No price key exists because no purchase exists.

Approval and limits: publishing configs and creating experiments in Creator Hub is an owner decision and needs his approval. The agent that implemented this did not touch Creator Hub; no key is published, so the shipped game runs on the code defaults. The ConfigService calls, experiment enrollment and the `UpdateAvailable` refresh have run only against a fake port in Lune (`tests/shared/LiveConfigCases.luau`), not in Studio or a published experience.

## Implementation status

- `TelemetryEvents` and `Telemetry` exist ([BB-060](../building-blocks/BB-060-pure-telemetry-core.md)) with Lune tests (`tests/shared/TelemetryCases.luau`).
- `TelemetryAdapter`, `TelemetryRoot` and the composition-root script `EldoriaTelemetry.server.luau` exist ([BB-065](../building-blocks/BB-065-telemetry-analyticsservice-adapter-and-lifecycle-root.md)). The adapter and the root are Lune-tested with fakes only (`tests/shared/TelemetryAdapterCases.luau`, `tests/shared/TelemetryRootCases.luau`).
- `EldoriaTelemetry.server.luau` has NOT been executed in Lune or Studio, and no real `AnalyticsService` call has been verified anywhere.
- `TelemetryHub`, the pure `TelemetryGameplay` mapping, `TelemetryStudioLog` and eight gameplay hooks in `EldoriaServer.server.luau` exist ([BB-070](../building-blocks/BB-070-telemetry-gameplay-hub-and-event-mapping.md), ADR 0023 amendment 3), Lune-tested against a fake `AnalyticsService`; a Studio engine test checks the adapter's enum items (`tests/engine/TelemetryEnumTests.luau`, not run here).
- Live tuning (amendment 4, [BB-079](../building-blocks/BB-079-live-tuning-through-configservice.md)): `Tuning`, `LiveConfig` and `EldoriaLiveConfig.server.luau` exist and feed five keys; Lune-tested with a fake port only. Still no ConfigService kill switch. Server scripts have not been executed in Studio or a published experience.

## Alternatives considered

| Option | Why not now |
| --- | --- |
| External error/metrics service via `HttpService` | New runtime service without demonstrated need, rate limits unverified, privacy surface; revisit only if native alerts prove insufficient. |
| Per-call `AnalyticsService` use scattered across gameplay modules | Violates single owner and import-side-effect rules, duplicates naming, hard to test and to cap. |
| Custom in-game debug logger as the primary error channel | Error Report already captures errors with stack traces and version filters. |
| Wait for the expedition loop before deciding | Hooks, naming and caps are cheaper to fix before gameplay modules grow ad hoc calls. |

## Consequences

- A new FR for metric instrumentation of the run/onboarding/shop funnels and a QR for observability and alerting are needed; IDs are assigned through Systems42 (no ID is reserved here). FR-119 and FR-120 remain the economy and config owners.
- Run, death and extraction metrics are blocked until the expedition loop and a server-side death handler exist. Economy metrics are blocked on the currency/inventory authority and #12 for durability claims.
- Batches are keyed per player and bounded; the composition root (BB-065) calls `flushPlayer` on PlayerRemoving so nothing outlives a disconnect.
- Studio playtests record no analytics. Verification of real events needs a published test experience and the "View Events" stream; Lune tests cover event builders and validation only.
- Alerts require 100+ DAU, so before launch the manual Error Report review is the only coverage.
- Telemetry caps (rate limit, 100 names, 10 funnels) become a budget the team must manage in the definitions table.

## Test and evidence plan

- Lune tests (fake clock, fake `AnalyticsService` adapter): name/enum/field validation, positive amounts, string-only fields, cap enforcement, batching and flush, no emission on rejected or replayed actions, `pcall` isolation (adapter throws, gameplay result unchanged), `start`/`shutdown` idempotence.
- Engine test place: adapter calls are no-ops in Studio; verify once in a published disposable experience via "View Events" and Error Report, and record the evidence in the implementation-plan issue comment.
- Config: tests for default fallback when `GetConfigAsync` fails and for safe handling of nil/wrong-type values.

## Unverified / open questions

- Webhook payload schema and secret signing.
- Currency cap (5 vs. 10), name and value length limits for events and fields.
- Whether custom `LogService` output feeds Error Report; official `BindToClose` time limit.
- Retention of Error Report and Crashes data.
- Whether `LogOnboardingFunnelStepEvent` and funnels count players on re-join consistently with our run model.

## Limitations

Status of the code: the pure core (`src/server/TelemetryEvents.luau`, `src/server/Telemetry.luau`), the adapter (`src/server/TelemetryAdapter.luau`) and the lifecycle root (`src/server/TelemetryRoot.luau`) exist with Lune tests using fakes only. The composition-root script `src/server/EldoriaTelemetry.server.luau` is not executed in Lune or Studio, no real `AnalyticsService` call was verified, the gameplay hooks (BB-070, amendment 3) are Lune-tested with fakes only and not executed in Studio, and no alert or webhook was configured. The PRD stays authoritative per ADR-0003; the sys42 pages (BB-060, BB-065, BB-070, BB-079, DR-018) are draft projections.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0023-observability-and-live-ops.md)
