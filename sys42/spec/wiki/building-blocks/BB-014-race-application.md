---
id: "BB-014"
type: "building-block"
title: "Race application"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","character","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-001-customize-fantasy-characters]]","[[FR-026-choose-a-playable-fantasy-race]]","[[FR-027-customize-character-appearance-independently-of-equipment]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
decisions: []
uses: ["[[BB-020-race-data-model]]","[[BB-021-playable-character-visual-prototypes]]","[[BB-023-approved-asset-lookup-and-attachment-contract]]","[[BB-019-remote-and-bindable-contracts]]"]
location: "src/server/EldoriaRaceSystem.server.luau"
state: "current"
superseded-by: 
---

# Race application

## Purpose / Responsibility

SelectRace and character respawn handling apply race stats, prefer approved HumanoidDescription on R15, and otherwise apply primitive race appearance. In the hub SelectRace may change a chosen race, except while the player travels or a race is still being applied; the parts and body of the earlier race are removed first. In the sandbox the race is chosen once per session. In a realm place the server refuses SelectRace; there a race only arrives through the EldoriaSetRace bridge (profile load or [[BB-072-stash-transit-between-places]]). Stats and race attributes are set at once; the look waits until the avatar has loaded and the character is in the workspace, at most 5 seconds, and is repeated once if the avatar arrives later. Sets EldoriaVisualStatus; does not establish that any approved template exists.

It also owns the chosen look per player and race (issue #338, slice 1): hair, face/beard and skin tone from the catalogue in src/shared/Eldoria/LookData.luau, kept by src/server/PlayerLooks.luau. SelectLook is accepted in every place; applyRace draws the stored choice after the outfit, and a change redraws only the look and bumps EldoriaAppearanceRev. Equipment and inventory are not touched. The choice is not persisted (#12) and is not part of TransitRecord, so it resets at realm gates.

## Interfaces

Static dependencies are listed in the native white-box projection.

Runtime remote ReplicatedStorage.Eldoria.LookRemotes.SelectLook (raceId, slot, optionId); player attributes EldoriaLookHair, EldoriaLookFace, EldoriaLookSkin. The client panel src/client/EldoriaLookPanel.luau is presentation only.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaRaceSystem.server.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change. The chosen look has Lune tests (tests/shared/LookCases.luau, RaceRespawnCases.luau) against fakes; it is UNVERIFIED in Studio.
