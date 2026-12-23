---
id: "BB-068"
type: "building-block"
title: "Client weather and mood applier"
status: "draft"
created: "2026-12-21"
updated: "2026-12-21"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-017-day-night-and-weather]]"]
tags: ["building-block","world","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[QR-006-support-accessible-multiplayer-performance]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-006-use-engine-scheduling-with-bounded-simulation-work]]"]
uses: ["[[BB-066-weather-and-zone-mood-definitions]]","[[BB-067-server-weather-service]]"]
location: "src/client/WeatherApplier.luau; src/client/EldoriaWeatherApplier.client.luau; tests/shared/WeatherApplierCases.luau"
state: "current"
superseded-by: 
---

# Client weather and mood applier

## Purpose / Responsibility

The only writer of Atmosphere Density/Haze/Glare, Clouds Cover/Density and Lighting.Brightness. Reads the replicated weather state, composes weather x zone offsets with MoodBlend, tweens with Quad Out over the transition length (Brightness steps instantly, as before) and writes only properties whose current value differs from the planned one (read back from the instance, so outside writes self-heal), at a fixed 10 Hz Heartbeat hook that is disconnected on stop. It looks for Atmosphere/Clouds on every update for 30 s, then warns once and retries every 5 s, so a late instance still gets values. Client-local writes do not replicate (spike S6).

## Interfaces

Dependency-injected module (no requires); EldoriaWeatherApplier.client.luau is the composition root. Zone weights come from an injected function, currently always the neutral mood.

## Quality / Performance

Lune tests with fakes: parity values, no writes when unchanged, fixed rate, Quad Out mid and end values, late joiner, malformed state, zone layering, missing instances, replaced instance, outside write, late Clouds, stop. No native Studio test and no manual check in a disposable place yet: both are documented gaps. Studio evidence is partial only (shared draft place "Eldoria", not a disposable copy; Rain forced via WeatherState attributes in the v57 session; late joiner with a second client still open; QR-017 not measured); see docs/ZONE-MOOD-WEATHER.md.

## Open issues

Native Studio test of the applier is open. Frame times were taken only in Studio (capped at 60 FPS), so the real gap is that QR-017 is not measured on a reference PC. Initial state snaps to Clear instead of tweening from the Studio-authored values over 10 s (deliberate parity difference).
