---
id: "BB-014"
type: "building-block"
title: "Race application"
status: "draft"
created: "2026-12-20"
updated: "2026-12-29"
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

It also owns the chosen look per player and race (issue #338, slice 1): hair, face/beard and skin tone from the catalogue in src/shared/Eldoria/LookData.luau, kept by src/server/PlayerLooks.luau. SelectLook is accepted in every place; applyRace draws the stored choice after the outfit, and a change redraws only the look and bumps EldoriaAppearanceRev. Equipment and inventory are not touched. The choice is not persisted (#12), so it is lost when the player leaves the game. The choice for the selected race crosses realm gates in the transit record ([[BB-072-stash-transit-between-places]]): the bridges EldoriaGetLook and EldoriaSetLook read it and take it over, filling only unchosen slots; looks of other races do not travel.

Elf, Dwarf and Orc players wear a ready-made figure on their own R15 character: the Robelior elf man (default), dwarf and orc (src/server/RobeliorRaceFigureManifest.luau) or one of eight roster elf women (src/server/RosterManifest.luau). src/server/FigureLibrary.luau gives the plan of the chosen preset (else the first loaded one), src/server/CharacterKitWear.luau hides the body parts, gives them the figure's sizes and attachment positions and welds the figure meshes on. The character attribute EldoriaFigure holds the preset id. Without a loaded figure, or if wearing fails, the race look above applies; a figure that loads later replaces it once without touching health or speed. On a figure only the offhand armour is shown, and hair, face and skin choices are stored but not drawn.

The orc figure also exists as a modular kit (src/server/KitManifestRobeliorOrc.luau, KITS id robelior_orc, EldoriaFigure = kit_robelior_orc) whose first preset is the same look. Its assets are uploaded (2026-12-29); Orc players wear it once built, and if the kit cannot be loaded or built they wear the ready-made figure (if the wearing itself fails, the earlier procedural look applies, which also shows while the kit is still loading). No part can be chosen yet. Seen in a Play session on 2026-12-29 with the code loaded at runtime; synced boot not tested.

The modular Dwarf kit (uploaded asset 74918127671778, src/server/KitManifest.luau) is no longer loaded; a look that arrives with its options or with an old figure preset falls back to the default figure.

Human players wear a modular kit per body: src/server/KitRules.luau picks meshes and colours, FigureLibrary builds the private mesh library (all meshes or none) and CharacterKitWear wears it (uploaded assets 92413348831447 man and 71970169358468 woman; src/server/KitManifestHumanM.luau and KitManifestHumanF.luau; EldoriaFigure = kit_human_m or kit_human_f) and choose body, skin, face, hairstyle, hair colour and, as a man, beard. FigureLibrary.RACE_KITS maps race and body to the kit; LookData.kitChoice replaces a choice of the other body with the default. The kit is worn in underwear: clothes from worn items are not mapped yet. While the kit of the chosen body is not loaded the earlier human look applies. UNVERIFIED in Studio beyond loading the assets.

After a figure is worn, src/server/MouthLibrary.luau replaces the head mesh that holds the mouth by the same mesh without it and adds exchangeable mouths (src/server/MouthManifest.luau); [[BB-074-client-audio]] shows one of them while the character speaks. Uploaded packs: the Robelior man, elf man, dwarf and orc; other figures keep their fixed mouth.

## Interfaces

Static dependencies are listed in the native white-box projection.

Runtime remote ReplicatedStorage.Eldoria.LookRemotes.SelectLook (raceId, slot, optionId); player attributes EldoriaLookFigure, EldoriaLookHair, EldoriaLookFace, EldoriaLookSkin and for the modular kits EldoriaLookKitBody, EldoriaLookKitHair, EldoriaLookKitSkin, EldoriaLookKitFace, EldoriaLookKitHeadgear, EldoriaLookKitHairColor, EldoriaLookKitBeard, EldoriaLookKitOutfit; character attribute EldoriaFigure. The client panel src/client/EldoriaLookPanel.luau is presentation only.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaRaceSystem.server.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change. The chosen look has Lune tests (tests/shared/LookCases.luau, RaceRespawnCases.luau) against fakes; it is UNVERIFIED in Studio. The player figures have Lune tests (RaceRespawnCases, FigureLibraryCases, CharacterKitWearCases, KitRulesCases, LookCases, EquipmentVisualsCases) against fakes and are UNVERIFIED in Studio; InsertService:LoadAsset of the figure assets was verified in Studio only, not in a published place.
