---
id: "BB-074"
type: "building-block"
title: "Client audio"
status: "draft"
created: "2026-12-23"
updated: "2026-12-29"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-068-client-weather-and-mood-applier]]"]
tags: ["building-block","world","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[FR-002-explore-connected-fantasy-regions]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-010-treat-assets-as-replaceable-prefabs-with-reviewed-provenance]]"]
uses: ["[[BB-066-weather-and-zone-mood-definitions]]","[[BB-067-server-weather-service]]"]
location: "src/shared/Eldoria/SoundDefs.luau; src/shared/Eldoria/SoundDirector.luau; src/client/SoundPlayer.luau; src/client/SoundBackend.luau; src/client/SoundHub.luau; src/client/EldoriaAudio.client.luau; src/client/MouthView.luau; src/shared/Eldoria/MouthMotion.luau; src/shared/Eldoria/MouthTracks.luau; tests/shared/MouthCases.luau; tests/shared/SoundCases.luau"
state: "current"
superseded-by: 
---

# Client audio

## Purpose / Responsibility

The only owner of audio instances. Turns published state (run attributes, enemy attack and death, chest lids, weather, time of day, combat results, own movement) and calls from client scripts into effects, voices, nature sounds, ambience and hub music. A run has no music. Presentation only: no remote and no gameplay decision.

The voice of the own character also moves its mouth: MouthMotion picks a mouth shape from a track prepared for the line, else from the loudness, and MouthView shows it on this client (docs/MOUTH-MOVEMENT.md). Works only on figures whose mouth pack [[BB-014-race-application]] has put on.

## Interfaces

SoundHub.play(cueId, position?, range?) for client scripts. Cues and asset ids are data in SoundDefs; every id needs a row in assets/catalog/roblox-audio-asset-ids.md.

## Quality / Performance

Per-cue rate and voice limits, one loop per channel, one scene check per second, ten movement samples per second for the own character and no per-frame work. Lune tests with a fake backend.

## Open issues

Not run in Studio. The first Creator Store sounds were chosen by description and not heard. See docs/AUDIO.md.
