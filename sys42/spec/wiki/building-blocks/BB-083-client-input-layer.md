---
id: "BB-083"
type: "building-block"
title: "Client input layer"
status: "draft"
created: "2026-12-28"
updated: "2026-12-30"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[BB-069-mouse-aim-movement-and-cursor-panels]]"]
tags: ["building-block","client","input","current-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-049-manage-inventory-without-drag-only-controls]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
decisions: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-069-mouse-aim-movement-and-cursor-panels]]"]
location: "src/client/EldoriaInput.luau; src/client/EldoriaTouchHud.client.luau; src/client/DirectionInput.luau; src/shared/Eldoria/DirectionIntent.luau; src/shared/Eldoria/InputMap.luau; src/shared/Eldoria/InputRules.luau; tests/shared/InputMapCases.luau; tests/shared/TouchHudCases.luau; tests/shared/InputFakes.luau"
state: "current"
superseded-by: 
---

# Client input layer

## Purpose / Responsibility

Turns keys and gamepad buttons into named actions for the client scripts. Client presentation and intent only: the scripts send the same remotes as before (with the combat prototype also `ComboIntent`) and the server decides. `InputMap` is the key map (pure data with a check for conflicts), `InputRules` decides when a context is on, which open panel Back closes and which button is selected first. `EldoriaInput` creates the contexts Gameplay, Menus, Back and Items (inventory, equipment and loot windows) and keeps the list of open panels. While an items window is open with a gamepad it switches the proximity prompts off, as the only writer of `ProximityPromptService.Enabled`. On the gamepad it sets every proximity prompt to button Y on this client, and Y uses the shown prompt, otherwise it opens the inventory; each press has one owner (prompt, items window or inventory) until it is released. The lid prompt of an open searchable container is switched off locally in gamepad mode, so Y searches; a gamepad player cannot close it. `EldoriaTouchHud` draws the touch buttons, the small quest panel and the menu (also for the gamepad); its rectangles are pure functions of `UiLayout`. `DirectionInput` (with the pure rule `DirectionIntent`) gives the directional sword prototype its attack direction (blocking has none; the direction ring hides meanwhile): with keyboard and mouse from the keys A, D and W held at the call, with gamepad and touch from stick or swipe; see docs/DIRECTIONAL-MELEE.md. The key and button tables are in docs/CONTROLS.md.

## Interfaces

`on(name, pressed, released?)`, `trigger(name)`, `registerPanel({ frame, close, first?, items? })`, `mode()`, `panelOpen()`, `cursorLocked()`, `aimReady()`; for on-screen buttons `bindButton(name, button)`, `latch(name, button)`, `isHeld(name)`, `interrupt(name)`, `listened(name)`, `gameplayAllowed()`, `windowOpen()`, `onChanged(fn)`. Requiring the module does nothing; the first use starts it for the session.

Outside of it: the mouse buttons of block and bow (`UserInputService`, because of `gameProcessed`), the map keys (own context in `EldoriaNavigation`), the keys inside the inventory grid, and button B of the race selection.

## Reuse decision

Roblox's Input Action System (`InputContext`, `InputAction`, `InputBinding`) and `GuiService.SelectedObject` are used directly, for touch also `InputBinding.UIButton` and the default thumbstick and jump button. No input library.

## Quality / Performance

No per-frame work: contexts are switched by signals, and the state is asked once more when a key arrives. Tested in Lune with the real module on fake contexts. Smoke-tested in Studio with the keyboard (menus, Back, map, sprint, sneak); the touch HUD was only smoke-run in Studio's device emulator (iPhone 14, landscape: HUD shown, a tap latches sprint, the menu opens); a real gamepad and a real touch device are UNVERIFIED.
