---
id: "BB-066"
type: "building-block"
title: "Weather and zone mood definitions"
status: "draft"
created: "2026-12-21"
updated: "2026-12-26"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-017-day-night-and-weather]]"]
tags: ["building-block","world","current-architecture"]
parent: "[[BB-004-shared-definitions-and-procedural-models]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[QR-006-support-accessible-multiplayer-performance]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-006-use-engine-scheduling-with-bounded-simulation-work]]"]
uses: ["[[BB-042-validated-content-and-asset-definition-registry]]"]
location: "src/shared/Eldoria/WeatherDefs.luau; src/shared/Eldoria/ZoneMoodDefs.luau; src/shared/Eldoria/MoodBlend.luau; src/shared/Eldoria/SkyDefs.luau; src/shared/Eldoria/RealmRegions.luau; src/shared/Eldoria/AtmosphereDefs.luau; tests/shared/WeatherDefsCases.luau; tests/shared/MoodBlendCases.luau; tests/shared/RegionMoodCases.luau; tests/shared/AtmosphereCases.luau"
state: "current"
superseded-by: 
---

# Weather and zone mood definitions

## Purpose / Responsibility

Pure, data-driven content and composition for weather and zone mood. WeatherDefs holds the five weather states (moved over unchanged from the former EldoriaDayNight table) and ZoneMoodDefs the zone offset moods (neutral `default`, `greenvale`); both are validated through the injected DefinitionRegistry (BB-042). MoodBlend has no requires: it normalises zone weights, blends offsets, composes weather x zone with clamping, eases (Quad Out), plans minimal property writes and reconstructs the replicated state for a late joiner. Phase 1.1 of the landscape plan.

## Interfaces

`WeatherDefs.build(DR)` and `ZoneMoodDefs.build(DR)` return a set or a list of problems (never throw; bad content means do not activate). `WeatherDefs.pick(set, excludeId, roll)` and `nextDelay(roll)` take the roll as a parameter. `MoodBlend.compose/transition/desired/plan/resolveState` take definitions and the current time as arguments. `AtmosphereDefs` holds the ambient layers, leaves, wind, bloom and sun rays per realm region with the alive budget (370 particles + 30 leaves); `mix(weights, clockTime, out)` blends them without allocating.

## Quality / Performance

Lune tests only (fake RNG, no clock): validator rejections, weighted pick including rolls 0 and total, exclusion of the current state, parity of composed end values and the Brightness formula with the old table, easing, no writes when unchanged, late-joiner reconstruction. The greenvale values are [assumed] tuning starting points. No Studio run.

## Open issues

No zone region data exists, so no client is weighted into any zone mood at runtime yet. Content is built at each composition root; no shared loader, no server-only/replicated split (DefinitionRegistry limitation).
