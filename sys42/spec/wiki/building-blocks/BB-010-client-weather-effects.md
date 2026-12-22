---
id: "BB-010"
type: "building-block"
title: "Client weather effects"
status: "draft"
created: "2026-12-20"
updated: "2026-12-21"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","world","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[QR-006-support-accessible-multiplayer-performance]]"]
decisions: []
uses: ["[[BB-017-day-night-and-weather]]","[[BB-066-weather-and-zone-mood-definitions]]","[[BB-068-client-weather-and-mood-applier]]"]
location: "src/client/EldoriaWeatherFX.client.luau"
state: "current"
superseded-by: 
---

# Client weather effects

## Purpose / Responsibility

Reads the replicated weather state attributes and renders local rain particles. Rates come from WeatherDefs (BB-066); the per-frame RenderStepped hook is connected only while precipitation is active. Atmosphere, Clouds and Brightness are applied by BB-068, not here. Client presentation is separate from server weather selection.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/client/EldoriaWeatherFX.client.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
