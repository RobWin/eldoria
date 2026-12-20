---
id: "BB-017"
type: "building-block"
title: "Day night and weather"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","world","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[QR-006-support-accessible-multiplayer-performance]]"]
decisions: []
uses: ["[[BB-019-remote-and-bindable-contracts]]","[[BB-005-studio-owned-world-and-runtime-objects]]"]
location: "src/server/EldoriaDayNight.server.luau"
state: "current"
superseded-by: 
---

# Day night and weather

## Purpose / Responsibility

Server controls Lighting, Terrain and weather event; source defines 720-second day cycle. Client consumes WeatherChanged. Runtime performance and full world fidelity are unverified.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaDayNight.server.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
