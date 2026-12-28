---
id: "BB-083"
type: "building-block"
title: "Client input layer"
status: "draft"
created: "2026-12-28"
updated: "2026-12-28"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[BB-069-mouse-aim-movement-and-cursor-panels]]"]
tags: ["building-block","client","input","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-049-manage-inventory-without-drag-only-controls]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
decisions: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-069-mouse-aim-movement-and-cursor-panels]]"]
location: "src/client/EldoriaInput.luau; src/shared/Eldoria/InputMap.luau; src/shared/Eldoria/InputRules.luau; tests/shared/InputMapCases.luau; tests/shared/InputFakes.luau"
state: "current"
superseded-by: 
---

# Client input layer

## Purpose / Responsibility

Turns keys and gamepad buttons into named actions for the client scripts. Client presentation and intent only: the scripts send the same remotes as before and the server decides. `InputMap` is the key map (pure data with a check for conflicts), `InputRules` decides when a context is on, which open panel Back closes and which button is selected first. `EldoriaInput` creates the contexts Gameplay, Menus, Back and Items (inventory, equipment and loot windows) and keeps the list of open panels. While an items window is open with a gamepad it switches the proximity prompts off, as the only writer of `ProximityPromptService.Enabled`. The key table is in docs/CONTROLS.md.

## Interfaces

`on(name, pressed, released?)`, `trigger(name)`, `registerPanel({ frame, close, first?, items? })`, `mode()`, `panelOpen()`, `cursorLocked()`, `aimReady()`. Requiring the module does nothing; the first use starts it for the session.

Outside of it: the mouse buttons of block and bow (`UserInputService`, because of `gameProcessed`), the map keys (own context in `EldoriaNavigation`), the keys inside the inventory grid, and button B of the race selection.

## Reuse decision

Roblox's Input Action System (`InputContext`, `InputAction`, `InputBinding`) and `GuiService.SelectedObject` are used directly. No input library.

## Quality / Performance

No per-frame work: contexts are switched by signals, and the state is asked once more when a key arrives. Tested in Lune with the real module on fake contexts. UNVERIFIED in Studio.
