---
id: BB-070
type: building-block
title: Telemetry gameplay hub and event mapping
status: draft
created: 2026-12-22
updated: 2026-12-22
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-060-pure-telemetry-core]]"]
tags: ["building-block","observability","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-119-instrument-economy-and-progression-with-native-roblox-analyticsservice]]"]
decisions: ["[[DR-018-observability-alerting-and-live-ops-with-native-roblox-servi]]"]
uses: ["[[BB-060-pure-telemetry-core]]", "[[BB-065-telemetry-analyticsservice-adapter-and-lifecycle-root]]"]
location: "src/server/TelemetryHub.luau; src/server/TelemetryGameplay.luau; src/server/TelemetryStudioLog.luau; src/server/EldoriaTelemetry.server.luau; src/server/EldoriaServer.server.luau; tests/shared/TelemetryGameplayCases.luau; tests/engine/TelemetryEnumTests.luau"
state: current
superseded-by:
---

# Telemetry gameplay hub and event mapping

## Purpose / Responsibility

`TelemetryHub` is the holder gameplay code calls into after an authoritative commit; its functions never yield, never throw and do nothing while no telemetry is installed. `TelemetryGameplay` (pure, no requires) maps gameplay facts to telemetry calls: death to the custom event `PlayerDeath` (no cause field), enemy kill, harvest, craft, consume and loot to batched counters (`EnemyKilled`, `ItemHarvested`, `ItemCrafted`, `ItemConsumed`, `LootGranted`), and the first join to onboarding funnel step 1 "Player Joined" once per player. `TelemetryStudioLog` (BB-070, adapter boundary, Studio only) wraps the four adapter functions and prints one `[Telemetry] (Studio, not recorded in dashboard)` line per event that reached the adapter. Issue #19 third slice (ADR 0023 amendment 3). No economy events, no Run funnel and no GearLost yet.

## Interfaces

Offers `TelemetryHub.install(telemetry)`, `uninstall()`, `isInstalled()` and the fact functions `joined`, `died`, `enemyKilled`, `harvested`, `crafted`, `consumed`, `looted(player, itemId, source, amount)`; `TelemetryGameplay.create(telemetry)`; `TelemetryStudioLog.wrap(adapter, log)`. Needs the telemetry object from [[BB-060-pure-telemetry-core]] behind the adapter and lifecycle root of [[BB-065-telemetry-analyticsservice-adapter-and-lifecycle-root]]. `EldoriaTelemetry.server.luau` installs and uninstalls the hub and logs joins; `EldoriaServer.server.luau` holds eight hook lines placed after the committing call.

## Quality / Performance

Counters share the 60 events per minute budget of the core and are flushed every 30 seconds, on leave and on shutdown. Lune tests run the real mapping, core and adapter against a recording fake AnalyticsService and pin the hook order in the server source as text. The server scripts were not executed in Studio or in a published experience, and no real dashboard event has been verified.

## Open issues

GearLost, economy events and the Run funnel are not emitted yet; the death cause is not tracked. Ground bag pickups are not counted as loot.
