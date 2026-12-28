---
id: "BB-009"
type: "building-block"
title: "Race selection UI"
status: "draft"
created: "2026-12-20"
updated: "2026-12-28"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","character","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-001-customize-fantasy-characters]]","[[FR-026-choose-a-playable-fantasy-race]]","[[FR-027-customize-character-appearance-independently-of-equipment]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
decisions: []
uses: ["[[BB-014-race-application]]","[[BB-020-race-data-model]]","[[BB-021-playable-character-visual-prototypes]]","[[BB-019-remote-and-bindable-contracts]]"]
location: "src/client/EldoriaRaceUI.client.luau; src/client/RaceSelectHall.luau; src/shared/Eldoria/RaceSelectLayout.luau; src/shared/Eldoria/PreviewFigures.luau; src/server/PreviewFigurePublisher.luau"
state: "current"
superseded-by: 
---

# Race selection UI

## Purpose / Responsibility

Navy/gold look after the target picture: title on a soft dark backing over the card column with an ornate divider, navy cards with a thin gold frame, corner ornaments, a name plate and, on the picked card, a gold glow and a shield-shaped check badge; the gold "Continue" button is a transparent hit area with a gold background Frame and a separate cream label with dark stroke, so the gradient never tints the text. Frames are drawn from plain Gui instances (the brown nine-slice UiFrames art of PR 437 does not fit). Displays the four races as head-and-shoulders cards (live preview of the dressed rig from RaceData and CreatureFactory, with a "Preview unavailable" fallback) and one large full-body figure of the picked race in a castle hall built from Parts inside a ViewportFrame (`RaceSelectHall`, no uploaded assets, no lights; window, banner, shield, armour stand, rack, barrel and lanterns placed by pure `RaceSelectLayout.hallSlots` clear of the cards, title and button, with a simplified lion emblem from Parts). A card click or tap only picks; "Continue" confirms and sends SelectRace once. The pick is separate from the player's race, is set when the screen opens (current race, else Human) and is never overwritten by the hub refresh. The pure `RaceSelectLayout` owns the rectangles (desktop, phone landscape and portrait, touch targets of at least 44 px), the gamepad neighbour graph, the figure camera and the Continue decision (send / close without sending / nothing). Gamepad: the selection is set once when the screen opens and only when the preferred input is a gamepad; B closes a closable screen and is sunk so the dodge does not fire. A second full-bleed backdrop ScreenGui holds the hall and is destroyed with the screen. Shown in the hub and the sandbox only, once the profile is Ready and no arrival is pending (`LoadReadiness.raceSelector`, player attributes `EldoriaLoadState`, `HasSavedRace` and `EldoriaArrivalPending`). The sandbox asks only while no race is known. The hub asks on every visit of the zone in front of a RealmGate, marks the current race (attribute `EldoriaRace`) and shows a close button, and "Continue" with the unchanged race sends nothing; a client-side ring shows the zone. The close button exists only when the player already has a race. A realm never shows it. The Human card and the large Human figure show an uploaded comic-style figure (Model 74985343308308 (v4); 16 MeshParts, the 15 R15-named ones plus `Head__2`, and the loader accepts optional split parts named `<R15Part>__N` with N 2 to 4 such as `Head__2`, published by the server with a `PartCount` attribute the client waits for; the server measures the height, picks the import factor 1 or 1/0.28 that gives 4 to 9 studs, and turns a figure that faces away by 180 degrees from the foot order; the portrait frames the union of Head and Head__N; no per-version height is stored, published in `ReplicatedStorage.EldoriaPreviewFigures` by `PreviewFigurePublisher`, rules in `PreviewFigures`); the generated rig is built first and stays the fallback until the model has replicated, passed validation and preloaded. This preview uses a different set of assets than the in-game male Human character, which since PR 470 wears the Robelior modular kit; the other races are unchanged; A temporary client-local warm clone of the Human model sits in workspace 500 studs up for about 15 s after the model is applied or the screen opens, with timed viewport re-parenting, as an unproven mitigation for an invisible first-run preview; look and replication UNVERIFIED in Studio. Lune-tested; rendering, touch and gamepad UNVERIFIED in Studio. Current appearance is not proof of production mesh quality.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/client/EldoriaRaceUI.client.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
