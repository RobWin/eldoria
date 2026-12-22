---
id: "BB-009"
type: "building-block"
title: "Race selection UI"
status: "draft"
created: "2026-12-20"
updated: "2026-12-22"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","character","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-001-customize-fantasy-characters]]","[[FR-026-choose-a-playable-fantasy-race]]","[[FR-027-customize-character-appearance-independently-of-equipment]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
decisions: []
uses: ["[[BB-014-race-application]]","[[BB-020-race-data-model]]","[[BB-021-playable-character-visual-prototypes]]","[[BB-019-remote-and-bindable-contracts]]"]
location: "src/client/EldoriaRaceUI.client.luau"
state: "current"
superseded-by: 
---

# Race selection UI

## Purpose / Responsibility

Displays race choices and procedural preview using RaceData and CreatureFactory; sends SelectRace. Shown in the hub and the sandbox only, once the profile is Ready and no arrival is pending (`LoadReadiness.raceSelector`, player attributes `EldoriaLoadState`, `HasSavedRace` and `EldoriaArrivalPending`). The sandbox asks only while no race is known. The hub asks on every visit of the zone in front of a RealmGate, marks the current race (attribute `EldoriaRace`) and offers to keep it; a client-side ring shows the zone. A realm never shows it. Current appearance is not proof of production mesh quality.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/client/EldoriaRaceUI.client.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
