---
id: "BB-068"
type: "building-block"
title: "Client weather and mood applier"
status: "draft"
created: "2026-12-21"
updated: "2026-12-26"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-017-day-night-and-weather]]", "[[BB-073-client-fx-kit-fire-water-lava-underwater]]"]
tags: ["building-block","world","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[QR-006-support-accessible-multiplayer-performance]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-006-use-engine-scheduling-with-bounded-simulation-work]]"]
uses: ["[[BB-066-weather-and-zone-mood-definitions]]","[[BB-067-server-weather-service]]"]
location: "src/client/WeatherApplier.luau; src/client/SkyApplier.luau; src/client/EldoriaWeatherApplier.client.luau; src/client/UnderwaterState.luau; src/client/RegionGrade.luau; src/client/RegionAtmosphere.luau; src/client/EldoriaAtmosphere.client.luau; tests/shared/WeatherApplierCases.luau; tests/shared/SkyCases.luau; tests/shared/RegionMoodCases.luau; tests/shared/AtmosphereCases.luau"
state: "current"
superseded-by: 
---

# Client weather and mood applier

## Purpose / Responsibility

The only writer of Atmosphere Density/Haze/Glare, Clouds Cover/Density and Lighting.Brightness. Reads the replicated weather state, composes weather x zone offsets with MoodBlend, tweens with Quad Out over the transition length (Brightness steps instantly, as before) and writes only properties whose current value differs from the planned one (read back from the instance, so outside writes self-heal), at a fixed 10 Hz Heartbeat hook that is disconnected on stop. It looks for Atmosphere/Clouds on every update for 30 s, then warns once and retries every 5 s, so a late instance still gets values. Client-local writes do not replicate (spike S6).

## Interfaces

SkyApplier (src/client/SkyApplier.luau, no requires, engine access injected) is the only writer of the Sky Skybox* properties: reads the replicated `SkyId`, preloads the six textures (ContentProvider in the root), captures the place Sky once before the first write, applies on change, restores it for Original or an unknown id, creates a Sky only after 30 s without one. A failed or 15 s late preload still applies. See docs/ZONE-MOOD-WEATHER.md.

Dependency-injected module (no requires); EldoriaWeatherApplier.client.luau is the composition root. Zone weights come from an injected function: the neutral mood everywhere except the combined place "four", where the root derives them from the local position (RealmRegions via ZoneMoodDefs.moodWeights) and also remaps the sky id per region (SkyDefs.skyFor). In "four" only, RegionGrade (src/client/RegionGrade.luau, no requires, injected) owns its own ColorCorrectionEffect: a weighted grade (MoodBlend.blendGrade) eased and written at 10 Hz, disabled while submerged, destroyed with the script. The region state is computed once per 0.1 s tick and shared. See docs/ZONE-MOOD-WEATHER.md.

Region atmosphere ("four" only): RegionAtmosphere (src/client/RegionAtmosphere.luau, no requires, injected; root EldoriaAtmosphere.client.luau) blends AtmosphereDefs by the region weights at 5 Hz. Per owner decision (2026-12-29) it creates only the emitter layers named in the AtmosphereDefs.ACTIVE_LAYERS allow-list (ElvesMist, DwarvesMist, OrcsHaze) and the leaf pool when AtmosphereDefs.LEAVES_ENABLED; fireflies, dust and other dot particles are not created. Each slot keeps the index of its layer in defs.layers because mix.rates is positional. It owns its own BloomEffect and SunRaysEffect (each only if Lighting has none after loading) and is the only writer of workspace.GlobalWind (restored on stop). An emission ledger keeps at most 370 particles + 30 leaves alive; it pauses while UnderwaterState is submerged and writes no property owned by WeatherApplier or SkyApplier.

Optional dependency `deps.overlay() -> { alpha, Atmosphere = { Density, Haze, Glare } }?` (BB-073 underwater fog): called under pcall once per update; on a COPY of the planned values Density/Haze/Glare are lerped toward the overlay by alpha (alpha 1 or more writes the overlay values) before the plan is made. Absent, nil, alpha 0 or less, a malformed result or an error (also after the overlay mutated something) leave the output identical to the version without it. The composition root passes `UnderwaterState.overlay` (src/client/UnderwaterState.luau) and calls `applier:update()` on every state change so the blend is applied per step instead of per 10 Hz tick; the state is always nil unless the underwater FX switch is on.

## Quality / Performance

Lune tests with fakes: overlay cases, parity values, no writes when unchanged, fixed rate, Quad Out mid and end values, late joiner, malformed state, zone layering, missing instances, replaced instance, outside write, late Clouds, stop. No native Studio test and no manual check in a disposable place yet: both are documented gaps. Region mood is covered by Lune tests with fakes (tests/shared/RegionMoodCases.luau); no native engine run and no visual check of the region values. Region atmosphere: Lune tests with fakes (tests/shared/AtmosphereCases.luau); look and frame time not checked in Studio. Studio evidence is partial only (shared draft place "Eldoria", not a disposable copy; Rain forced via WeatherState attributes in the v57 session; late joiner with a second client still open; QR-017 not measured); see docs/ZONE-MOOD-WEATHER.md.

## Open issues

Native Studio test of the applier is open. Frame times were taken only in Studio (capped at 60 FPS), so the real gap is that QR-017 is not measured on a reference PC. Initial state snaps to Clear instead of tweening from the Studio-authored values over 10 s (deliberate parity difference).
