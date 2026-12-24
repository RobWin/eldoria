---
id: "BB-060"
type: "building-block"
title: "Pure telemetry core"
status: "draft"
created: "2026-12-21"
updated: "2026-12-21"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-057-pure-product-catalog-rules]]","[[BB-065-telemetry-analyticsservice-adapter-and-lifecycle-root]]"]
tags: ["building-block","observability","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-119-instrument-economy-and-progression-with-native-roblox-analyticsservice]]"]
decisions: ["[[DR-018-observability-alerting-and-live-ops-with-native-roblox-servi]]"]
uses: []
location: "src/server/TelemetryEvents.luau; src/server/Telemetry.luau; tests/shared/TelemetryCases.luau"
state: "current"
superseded-by: 
---

# Pure telemetry core


## Purpose / Responsibility

Pure event definitions and builders (economy, funnel, onboarding funnel, custom) plus a telemetry core with an injected adapter, clock, rate budget and bounded per-player batching. Every adapter call runs in pcall; failures are counted, never thrown. The core itself requires no Roblox API. The real AnalyticsService adapter and the lifecycle root live in [[BB-065-telemetry-analyticsservice-adapter-and-lifecycle-root]]; the gameplay hooks that feed it are in [[BB-070-telemetry-gameplay-hub-and-event-mapping]]. Issue #19 first slice.

## Interfaces

Needs an injected adapter with the four AnalyticsService-shaped functions, the events table, a clock and budgets. The composition root (BB-065) calls `start`, `flushPlayer` on PlayerRemoving and `shutdown`.

## Quality / Performance

Current source responsibility, Lune tests only (fake adapter, fake clock). No Studio run; the AnalyticsService adapter was not exercised. Location: src/server/TelemetryEvents.luau; src/server/Telemetry.luau; tests/shared/TelemetryCases.luau.

## Open issues

Wiring is blocked by the expedition loop, a server death handler and the currency/inventory authority (ADR 0023).
