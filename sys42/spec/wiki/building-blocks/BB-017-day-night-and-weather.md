---
id: "BB-017"
type: "building-block"
title: "Day night and weather"
status: "draft"
created: "2026-12-20"
updated: "2026-12-21"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","world","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[QR-006-support-accessible-multiplayer-performance]]"]
decisions: []
uses: ["[[BB-067-server-weather-service]]","[[BB-066-weather-and-zone-mood-definitions]]","[[BB-019-remote-and-bindable-contracts]]","[[BB-005-studio-owned-world-and-runtime-objects]]","[[BB-068-client-weather-and-mood-applier]]"]
location: "src/server/EldoriaDayNight.server.luau; src/server/WeatherService.luau"
state: "current"
superseded-by: 
---

# Day night and weather

## Purpose / Responsibility

Composition root of the server day/night cycle and weather rotation (720-second day). It runs WeatherService (BB-067), creates the Clouds instance and publishes only the weather state; visual values are applied on each client (BB-068). The WeatherChanged remote no longer exists. Runtime performance and full world fidelity are unverified.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaDayNight.server.luau; src/server/WeatherService.luau.
- Phase 1.1 evidence (2026-12-21): Lune tests, static checks and both rojo builds pass; partial Studio evidence only (shared draft place "Eldoria", not a disposable copy; Rain forced via WeatherState attributes in the v57 session; late joiner with a second client still open; QR-017 not measured). See docs/ZONE-MOOD-WEATHER.md, BB-067, BB-068.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
