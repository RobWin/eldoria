# UI design (WoW-inspired, not copied)

Status: U1 (foundation) and U2 (live HUD restyle: hotbar, Hunger/Thirst bars, stamina bar) are implemented in code. Studio rendering has NOT been verified for either slice; U3 (character sheet, crafting) is open.

## Goals

- A warmer, more readable inventory view and action bar: dark-wood panels, worn-metal borders, gold accents and real item icons instead of flat coloured squares.
- PC first, maximum detail. No mobile budgets.
- Honest UI: it shows only what exists in the game. Server code stays authoritative for inventory, damage, loot and progression; the UI is presentation only.

## Theme

`src/shared/Eldoria/UiTheme.luau` is pure data (no Roblox types): palette as `{r, g, b}` integer tables, rarity colours, size constants, font names and a WCAG `contrastRatio` helper used by tests. `src/client/UiKit.luau` converts the tables to `Color3`. The palette extends the existing client look (background 35/30/25, accent 200/170/90, text 235/228/215).

## UiKit

`UiKit` is a set of plain helper functions, not a framework (see the UI row in [REUSE-STRATEGY](REUSE-STRATEGY.md)): `color`, `panel`, `slot`, `drawIcon`, `tooltip`, `bar`. It owns no state, does no per-frame work, makes no remote calls and uses no asset ids. Each builder returns a `destroy` function or a Frame. Shared modules are loaded with `WaitForChild` and a timeout, like the MeleeAnimator load-order fix.

## Icon system

`ItemIcons.luau` maps every `ItemData` id to `{ archetype, tint, accent }`; a test requires the ids to match `ItemData.Items` exactly. Archetypes: blade, axe, pickaxe, staff, flask, bread, berries, salve, hide, ore, wood, herb, shard, coin, dust, gel, scale, generic (fallback for unknown ids). `UiKit.drawIcon` composes the picture from Frames with Scale-based sizes (so any slot size works), a few `UICorner`/`UIGradient`/`UIStroke` for polish, at most about a dozen parts per icon, inside a `ClipsDescendants` square container. Rotated parts are kept inside the bounds because clipping does not apply to rotation.

## Rarity is display-only

`rarity` on `ItemData` (Common, Uncommon, Rare, Epic) only drives the slot border and tooltip name colour. It has no gameplay effect and no server logic reads it. Current assignments: Uncommon = IronSword, MoonSalve, HealingSalve, Elderwood, Moonpetal, Glowcap, ImpAsh; Rare = ElderStaff, WyvernScale; everything else Common (the existing default). Epic is defined for later use.

## Intentionally not shown

- No armour or equipment slots: there is no equipment system, so the UI must not imply one.
- No level or XP display: there is no progression system behind it.
- Hotbar stays 6 tool slots. The earlier "7-9 gap" is not real: the server size is 6 and the client checks that size.

## Planned slices

- U2 (done in code): hotbar on UiKit slots; Hunger/Thirst and stamina on UiKit bars. See the HUD section.
- U3: character sheet on E with a ViewportFrame showing a sanitised clone of the character (Archivable set, scripts and tools destroyed, anchored, rebuilt only on CharacterAdded or outfit change); crafting (C) restyle.
- EldoriaClient (inventory/crafting panels and its toggle buttons), EldoriaQuests and EldoriaAchievements are not restyled yet (U3).

## Live HUD (U2)

`EldoriaHotbar`, `EldoriaSurvival` and `EldoriaSprint` use UiKit. All three use one ScreenGui each with `ZIndexBehavior.Sibling` and the same `ScreenInsets` (`DeviceSafeInsets`, the bottom edge equals the default on PC). Offsets come from one pure function, `UiLayout.hud(viewW, count, touch)`, plus constants in `UiLayout.luau`; a Lune test checks that no block overlaps another at 1280 px and 1920 px.

| Block (px from the bottom) | Offsets | Owner |
| --- | --- | --- |
| Inventory/Crafting buttons | 14-50, x 14-262 (two 120x36 buttons) | EldoriaClient (mirrored as constants, comment says so) |
| Hunger/Thirst bars | 58-94, x 14-194 (2 bars of 16 px, 4 px gap) | EldoriaSurvival |
| Stamina bar | 98-110, x 14-194 | EldoriaSprint |
| Hotbar | 12 to 12+slot, centred (slot 54 PC, 64 touch, shrinks to 32) | EldoriaHotbar |
| Selected-item name | slot+18 to slot+38 (6 px above the hotbar), 300x20 | EldoriaHotbar |

Behaviour kept: the hotbar sends the same select/cycle intents (each slot has a transparent `TextButton` overlay for click and hover; keys 1-N and R/F unchanged), Survival stays read-only with no remote, Sprint keeps its single boolean intent and its input code runs before any UI work. Colours: warn colour at `warnAt` (danger red), grey bar with "--" when a value is missing, stamina turns red at 20%.

Load order and fallback (hotbar): inputs, the state handler and the Backpack tail run synchronously; UiKit is loaded afterwards in a `task.spawn` (`WaitForChild("UiKit", 10)` + `pcall(require)`). The latest payload is stored and drawn when UiKit is ready. If loading fails (`kitFailed`) the CoreGui Backpack is re-enabled, the state handler no longer hides it, and the 1-9 keys are not bound by the hotbar so the Backpack's own keys are not doubled (R/F cycling stays). Survival and Sprint wrap their UI build in `pcall` and only `warn` on failure; a UI failure never removes sprinting.

Not shown, and why: no Health bar (EldoriaClient has no health HUD and U2 does not add one), no item counts on hotbar slots (the hotbar payload carries only item ids, tools are not stacked), no cooldown sweep (the client has no cooldown source), no hotbar slots 7-9 (the server size is 6). Narrow viewports below 1280 px and touch layouts are not covered by the overlap test: with 64 px touch slots on an 800 px screen the hotbar overlaps the Hunger/Thirst bars and the Inventory/Crafting buttons (x 193-262, y 12-76). The game is PC-first, so this is a known limit, not a fix.

## Future Blender-rendered icons

Rendered icons would need explicit owner approval and asset-catalog entries (ids, source, licence). The current limit is test-place-only uploads, so code-drawn icons are the baseline.

## Gallery

`tools/studio/ui-icon-gallery.luau` is a Studio-only paste-in script (not in the Rojo tree). In a Play session of a disposable test place with the Rojo code synced, run it in the client datamodel (for example through the Studio MCP `execute_luau` tool targeting the client). It builds a `UiIconGallery` ScreenGui with all 29 icons at 64px, size studies at 32/48/96, the rarity borders, selected and cooldown states, a sample tooltip and sample bars. Review the result visually before U2 builds on it.

## Tests

`tests/shared/UiKitCases.luau` covers icon/ItemData id parity, spec validation, rarity colours, palette ranges and contrast, UiLayout edge cases (NaN, infinity, zero columns, tooltip at all four edges, count formatting) and source guards for UiKit and the gallery, the HUD layout (hotbar sizes, no block overlap) and source guards for the three HUD scripts (UiKit load with timeout and pcall, no new remotes, TextButton overlay, kitFailed fallback, async hotbar load). UiKit itself is not loadable in Lune, so it is covered by source-text guards only.
