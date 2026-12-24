---
id: "BB-067"
type: "building-block"
title: "Server weather service"
status: "draft"
created: "2026-12-21"
updated: "2026-12-23"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-017-day-night-and-weather]]"]
tags: ["building-block","world","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[QR-006-support-accessible-multiplayer-performance]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-006-use-engine-scheduling-with-bounded-simulation-work]]"]
uses: ["[[BB-066-weather-and-zone-mood-definitions]]"]
location: "src/server/WeatherService.luau; src/server/EldoriaDayNight.server.luau; src/shared/Eldoria/SkyDefs.luau; tests/shared/WeatherServiceCases.luau; tests/shared/SkyCases.luau"
state: "current"
superseded-by: 
---

# Server weather service

## Purpose / Responsibility

Server owner of Lighting.ClockTime (720 s day) and of the weather state. start(deps) returns a handle whose stop() cancels every scheduled task; clock, RNG and scheduler are injected. The state is published as attributes (WeatherState, WeatherPrev, WeatherSeq, WeatherStart from GetServerTimeNow, WeatherDuration) on one replicated Folder named WeatherState under ReplicatedStorage.Eldoria. The per-server seed is logged. The server writes no Atmosphere, Clouds or Brightness values and only creates the Clouds instance; EldoriaDayNight.server.luau is the composition root.

## Interfaces

Rotating sky (optional dep `sky = { defs, set, poolKey, rng }`, own RNG so the weather sequence is unchanged): publishes attribute `SkyId` on the same state instance; base sky picked at start, re-rolled at most every 600 s and only around rain, rain sky published after the 10 s transition when entering rain and at once when leaving, never when neither side rains. The sky step runs under pcall after the next rotation is scheduled. See docs/ZONE-MOOD-WEATHER.md.

Replicated attribute channel above (WeatherPrev is an addition to the design so a late joiner can reproduce the transition). The WeatherChanged remote was removed.

## Quality / Performance

Lune tests with fake clock, RNG and scheduler: first state, seed log, ClockTime, rotation delay and no repeat, stop cancels every timer, a bounded number of live timers, source-text check that no visual property is written. Studio evidence is partial only (shared draft place "Eldoria", not a disposable copy; Rain forced via WeatherState attributes in the v57 session; late joiner with a second client still open; QR-017 not measured); see docs/ZONE-MOOD-WEATHER.md.

## Open issues

Raid seed arrives with the expedition work. A WeatherChanged RemoteEvent that already exists in the Studio place is unused and was not deleted (Studio is authoritative for non-exported instances).
