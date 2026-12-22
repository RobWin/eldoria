---
id: BB-065
type: building-block
title: Telemetry AnalyticsService adapter and lifecycle root
status: draft
created: 2026-12-21
updated: 2026-12-22
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-060-pure-telemetry-core]]"]
tags: ["building-block","observability","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-119-instrument-economy-and-progression-with-native-roblox-analyticsservice]]"]
decisions: ["[[DR-018-observability-alerting-and-live-ops-with-native-roblox-servi]]"]
uses: ["[[BB-060-pure-telemetry-core]]"]
location: "src/server/TelemetryAdapter.luau; src/server/TelemetryRoot.luau; src/server/EldoriaTelemetry.server.luau; tests/shared/TelemetryAdapterCases.luau; tests/shared/TelemetryRootCases.luau"
state: current
superseded-by:
---

# Telemetry AnalyticsService adapter and lifecycle root

## Purpose / Responsibility

A thin adapter that forwards the four telemetry calls to an injected AnalyticsService with colon calls and enum mapping, an injectable lifecycle root (PlayerRemoving flush, cancellable periodic flush, BindToClose shutdown, idempotent stop) and a few-line server script that wires them to the pure core. Issue #19 second slice (ADR 0023 amendment 2). Gameplay hooks and event emission live in [[BB-070-telemetry-gameplay-hub-and-event-mapping]].

## Interfaces

Offers `TelemetryAdapter.fromService(service, enums)` and `TelemetryRoot.start(deps)` returning a handle with `stop()`. Needs the telemetry object from [[BB-060-pure-telemetry-core]], the service, the Enum table, the Players signal, a scheduler and `bindToClose`, all injected.

## Quality / Performance

Adapter and root are tested with fakes in Lune only. The server script `EldoriaTelemetry.server.luau` was not executed in Lune or Studio. No real AnalyticsService call has been verified. Location: src/server/TelemetryAdapter.luau; src/server/TelemetryRoot.luau; src/server/EldoriaTelemetry.server.luau; tests/shared/TelemetryAdapterCases.luau; tests/shared/TelemetryRootCases.luau.

## Open issues

No ConfigService kill switch exists yet (the hub and gameplay hooks are [[BB-070-telemetry-gameplay-hub-and-event-mapping]]); a published disposable experience is needed to verify real events (ADR 0023).
