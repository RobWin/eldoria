# UI design (WoW-inspired, not copied)

Status: U1 (foundation) and U2 (live HUD restyle: hotbar, Hunger/Thirst bars, stamina bar) are implemented in code. U3 (character sheet on K, restyled crafting panel) is implemented in code as well. Studio rendering has NOT been verified for any of these slices.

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

`rarity` on `ItemData` only drives the cell border, glow, pips and the tooltip name colour. It has no gameplay effect and no server logic reads it. The client names (Common, Uncommon, Rare, Epic, Legendary) match `ItemRules.Rarities` on the server; a test checks the parity. Current assignments: Uncommon = IronSword, MoonSalve, HealingSalve, Elderwood, Moonpetal, Glowcap, ImpAsh; Rare = ElderStaff, WyvernScale; everything else Common (the existing default). Epic and Legendary exist client-side (colours, pips) but no item uses them yet. Unknown rarities draw as Common.

| Rarity | Border and glow | Text token (names) | Pips |
| --- | --- | --- | --- |
| Common | `#ffffff` | 255, 255, 255 | 0 |
| Uncommon | `#1eff00` | 80, 255, 60 | 1 |
| Rare | `#0070dd` | 95, 170, 255 | 2 |
| Epic | `#a335ee` | 200, 130, 255 | 3 |
| Legendary | `#ff8000` | 255, 150, 40 | 4 |

Border and glow use the exact WoW colours; text uses lightened tokens that a test holds at 4.5:1 or better on `backgroundDeep` and `panelLight`. Pips are a 2x2 block of small squares in the top-right corner (size `max(3, floor(side / 10))`, gap 1, margin 4), so rarity is readable without colour.

Cell states change thickness, glow and an inner cue only (rarity changes colour and pips only): `normal` 2 px border, glow transparency 0.88; `hover` 2 px, 0.65; `selected` 3 px, 0.55 and a 1 px inner ring in the accent colour; `locked` 1 px, no glow, border transparency 0.6. All 20 rarity x state combinations differ in at least one non-colour cue (tested).

Owners: `UiTheme.cellStyle`, `UiTheme.cellRings` and `UiTheme.pipLayout` (pure data) define the look; `UiKit.styleCell(frame, rarity, state, opts)` is the single applier (idempotent, reuses the children `RarityBorder`, `RarityGlow`, `RaritySelected`, `Pip1`..`Pip4`; Frames, UICorner and UIStroke only, no tweens or connections; ZIndex 3-6, above the opaque slot `Inner` and below the hotbar `Hit` layer). `UiKit.rarityOf(itemId)` gives the rarity for the loot panel. Hotbar slots, grid stacks, loot entries and equipment cells all go through it; grid stacks add a per-stack hover from the existing hit-layer `InputChanged` handler.

Border-inside-footprint rule: a UIStroke is drawn outside its frame, so each ring is a frame inset by its thickness. The rings therefore stay inside the cell and never reach the neighbouring cell (`UiTheme.strokeOverflow(state)` is derived from the rings and is 0; it must stay below the grid gap of 2 to 3 px). Empty hotbar slots use `locked`; empty equipment cells use `normal`, and only the blocked offhand uses `locked`. Rendering of all this in Studio is unverified.

## Intentionally not shown

- Armour and equipment slots appear only in the equipment panel (see "Equipment panel"); the character sheet still shows only the Main hand slot.
- No level or XP display: there is no progression system behind it.
- Hotbar stays 6 tool slots. The earlier "7-9 gap" is not real: the server size is 6 and the client checks that size.

## Planned slices

- U2 (done in code): hotbar on UiKit slots; Hunger/Thirst and stamina on UiKit bars. See the HUD section.
- U3 (done in code): character sheet on K and the crafting (C) restyle. See the U3 section. The sheet is on K, not E: E stays the inventory until G4 replaces that panel.
- The E inventory panel (still the old one), the EldoriaClient toggle buttons, EldoriaQuests and EldoriaAchievements are not restyled yet.

## Live HUD (U2)

`EldoriaHotbar`, `EldoriaSurvival` and `EldoriaSprint` use UiKit. All three use one ScreenGui each with `ZIndexBehavior.Sibling` and the same `ScreenInsets` (`DeviceSafeInsets`, the bottom edge equals the default on PC). Offsets come from one pure function, `UiLayout.hud(viewW, count, touch, survival)`, plus constants in `UiLayout.luau`; a Lune test checks that no block overlaps another at 1280 px and 1920 px.

| Block (px from the bottom) | Offsets | Owner |
| --- | --- | --- |
| Inventory/Crafting buttons | 14-50, x 14-262 (two 120x36 buttons) | EldoriaClient (mirrored as constants, comment says so) |
| Hunger/Thirst bars | 58-94, x 14-194 (2 bars of 16 px, 4 px gap) | EldoriaSurvival |
| Stamina bar | 98-110, x 14-194 | EldoriaSprint |
| Hotbar | 12 to 12+slot, centred (slot 54 PC, 64 touch, shrinks to 32) | EldoriaHotbar |
| Selected-item name | slot+18 to slot+38 (6 px above the hotbar), 300x20 | EldoriaHotbar |

The table is the hardcore-mode layout (`survival = true`). In normal mode (the default, ADR 0020) there are no Hunger/Thirst bars: `EldoriaSurvival` creates no ScreenGui, the needs block has height 0, and the stamina bar sits at 58-70 (`NEEDS_BOTTOM`). `UiLayout.statLines(fields, survival)` and `UiLayout.sheetRect(viewW, viewH, survival)` follow the same flag; the character sheet leaves out the Hunger and Thirst rows and their attribute watchers in normal mode. Both layouts are covered by Lune tests.

Behaviour kept: the hotbar sends the same select/cycle intents (each slot has a transparent `TextButton` overlay for click and hover; keys 1-N and R/F unchanged), Survival stays read-only with no remote, Sprint keeps its single boolean intent and its input code runs before any UI work. Colours: warn colour at `warnAt` (danger red), grey bar with "--" when a value is missing, stamina turns red at 20%.

Load order and fallback (hotbar): inputs, the state handler and the Backpack tail run synchronously; UiKit is loaded afterwards in a `task.spawn` (`WaitForChild("UiKit", 10)` + `pcall(require)`). The latest payload is stored and drawn when UiKit is ready. If loading fails (`kitFailed`) the CoreGui Backpack is re-enabled, the state handler no longer hides it, and the 1-9 keys are not bound by the hotbar so the Backpack's own keys are not doubled (R/F cycling stays). Survival and Sprint wrap their UI build in `pcall` and only `warn` on failure; a UI failure never removes sprinting.

Not shown, and why: no Health bar (EldoriaClient has no health HUD and U2 does not add one), no item counts on hotbar slots (the hotbar payload carries only item ids, tools are not stacked), no cooldown sweep (the client has no cooldown source), no hotbar slots 7-9 (the server size is 6). Narrow viewports below 1280 px and touch layouts are not covered by the overlap test: with 64 px touch slots on an 800 px screen the hotbar overlaps the Hunger/Thirst bars and the Inventory/Crafting buttons (x 193-262, y 12-76). The game is PC-first, so this is a known limit, not a fix.

## Character sheet and crafting (U3)

Status: implemented in `src/client/EldoriaCharacterSheet.luau`, wired from `EldoriaClient.client.luau`. Verified once in a Studio playtest of a disposable copy (Rojo synced, Human race): K opened the sheet with the character preview, live stats and the Main hand slot (empty, then Old Sword after pressing 1); C opened the restyled crafting panel with disabled Craft buttons (ingredients missing); the hotbar showed tool icons; Sprint raised WalkSpeed to 24; the console had no errors. NOT verified: a successful craft click with enough ingredients, the inventory panel on E after this change, other races, respawn/race change rebuilding the preview, 720p layout, chat focus behaviour of K, and an Explorer check that the preview clone contains no scripts.

- Keys: **K** toggles the character sheet (ignored while chat or a text box has focus: the handler honours `gameProcessed`; the quest panel owns the L key, which is not used here); the X button closes it; **C** and the Crafting button open the restyled crafting panel; **E** is unchanged. There is no third toggle button: a `Character [K]` button next to the existing two (x 270-390) would stay clear of the hotbar at 1280 px (its left edge is near x 463 with six 54 px slots) but would crowd the stamina/needs bars and shrinks the gap to the hotbar on narrower views, so it was left out; only the key opens the sheet.
- The module is a ModuleScript that creates no ScreenGui: `EldoriaClient` passes its existing `EldoriaUI` gui, the loaded `UiKit` and an `onCraft` callback. The module has no `FireServer`, no `Remotes` and no `RunService`; the craft intent still goes through the existing craft remote, fired by `EldoriaClient`. The sheet is placed by the pure `UiLayout.sheetRect` (centred, clear of every HUD block at 1280 and 1920 px, clamped on small views) using the gui's `AbsoluteSize`.
- Preview: a `ViewportFrame` with a sanitised clone of the character (Archivable switched on and restored inside `pcall`; every `LuaSourceContainer`, Tool, Animator, ForceField, BillboardGui and Sound destroyed before parenting; all parts anchored; a "Preview unavailable" placeholder if cloning fails). It is built once when the panel opens and rebuilt only while open, debounced by 0.3 s, on `CharacterAppearanceLoaded` and changes of `RaceId`, `EldoriaCustomBody` and `EldoriaVisualStatus`. All connections are dropped when the panel closes or the character is removed. No per-frame work. The camera distance comes from `UiLayout.viewportCameraDistance`.
- Stats are honest: live `Health / MaxHealth`, race name (`RaceId` character attribute through `RaceData`), walk speed labelled "base" (`16 x RaceData.WalkSpeedMult`; the multiplier is not a replicated attribute, so the shared `RaceData` is read, and sprinting or other effects are not included), `DamageMult` and `HarvestBonus` (character attributes), Hunger and Thirst (hardcore mode only; names from `Adapter.SURVIVAL_STATS`) and Energy (player attributes, shown as a percentage of the registered 100 maximum). A missing or invalid value shows `--`; `UiLayout.statLines` never invents a number.
- One "Main hand" slot shows the Tool the character is holding (the server sets the `ItemId` attribute on every tool; a unique name match is the fallback), with icon and rarity border.
- Not shown, and why: the equipment slots live in their own panel, not on this sheet; no level or XP (those systems do not exist; see "Intentionally not shown").
- Crafting panel: a `UiKit.panel` on the right with one row per recipe (sorted by name through `UiLayout.recipeOrder`): ingredient slots with `owned/needed` counts (green when enough, red when not), a result slot and a Craft button. `UiLayout.canCraft` decides whether the button is active, and a click is ignored otherwise. Recipe data (`ItemData.Recipes`), the craft remote and the inventory payload (`SyncInventory`, `{[itemId] = count}`) are the same as before. The server still validates every craft.
- Fallback: `EldoriaClient` registers all listeners, buttons and the E/C handlers synchronously as before, then loads `UiKit` and the module in a `task.spawn` (`WaitForChild(name, 10)` + `pcall(require)`). On failure it warns, sets `kitFailed` and the old crafting panel stays in use; K then does nothing. The E inventory panel is the old one and is not touched (G4 replaces it).
- Vendor `src/shared/SurvivorCore/client/CharacterSheet.luau` is deliberately not reused (reuse gate, [REUSE-STRATEGY](REUSE-STRATEGY.md)): it is dormant (never booted by Eldoria), depends on the vendor panel manager, which Eldoria does not run, and displays stats Eldoria does not have. UiKit is used instead, so there is one panel style and no second UI framework.
- Tests: `tests/shared/CharacterSheetCases.luau` covers `statLines`, `sheetRect` (no overlap with any HUD block at 1280 and 1920 px, small and non-finite views), `viewportCameraDistance`, `recipeOrder` and `canCraft` edge cases, plus source guards (no RunService/per-frame events, no remote calls in the module, K and not the L key, sanitising strings, sync-before-async order in EldoriaClient). The class/enum allowlist scan in `UiKitCases` now also covers `EldoriaClient` and the new module (ViewportFrame, Camera, ScrollingFrame and UIGridLayout were added deliberately).

## Future Blender-rendered icons

Rendered icons would need explicit owner approval and asset-catalog entries (ids, source, licence). The current limit is test-place-only uploads, so code-drawn icons are the baseline.

## Gallery

`tools/studio/ui-icon-gallery.luau` is a Studio-only paste-in script (not in the Rojo tree). In a Play session of a disposable test place with the Rojo code synced, run it in the client datamodel (for example through the Studio MCP `execute_luau` tool targeting the client). It builds a `UiIconGallery` ScreenGui with all 29 icons at 64px, size studies at 32/48/96, the five rarity borders with pips, selected and cooldown states, the four cell states, a 3x3 block of adjacent cells with mixed rarities, a sample tooltip and sample bars. Review the result visually before U2 builds on it.

## Tests

`tests/shared/UiKitCases.luau` covers icon/ItemData id parity, spec validation, rarity colours, palette ranges and contrast, UiLayout edge cases (NaN, infinity, zero columns, tooltip at all four edges, count formatting) and source guards for UiKit and the gallery, the HUD layout (hotbar sizes, no block overlap) and source guards for the three HUD scripts (UiKit load with timeout and pcall, no new remotes, TextButton overlay, kitFailed fallback, async hotbar load). UiKit itself is not loadable in Lune, so it is covered by source-text guards only.

## G4a grid inventory (note)

`src/client/EldoriaInventoryGrid.luau` is the E-key grid panel (10 x 6 cells from the server snapshot, UiKit panel and code-drawn icons, cell size from `UiLayout.cellSizeFor`, 51 px and a 557 x 429 panel at 1280 x 720). Layout maths and the view model live in `UiLayout`; see the G4a block in [INVENTORY-DESIGN](INVENTORY-DESIGN.md). The old count list stays the E panel until a valid snapshot arrives. Studio rendering is unverified.

Capacity bar (slice 2, in code, not run in Studio): the info row under the buttons shares its fixed height (no panel growth) between the selection hint on the left and a 130 x 16 `UiKit.bar` on the right. `UiLayout.capacitySummary(stacks, cols, rows)` counts the cells covered by the stacks' effective footprints (multi-cell and rotated stacks count all their cells) against cols x rows and returns used, total, fraction and a level: normal, warning from 80%, full at 100%. `UiTheme.capacityColors` gives the fill (green, amber, red). The text reads `12 / 60`, and `FULL 60 / 60` at 100%, so the level never depends on colour alone. It is redrawn only with the inventory redraw (no loop, no tween, no new connection). Deliberately not shown: currency, weight or gold (the game has no such data), and no server value (it is derived from the snapshot already drawn). Studio rendering is unverified.

The grid panel has a `Close [Esc]` button and closes on Escape (like the Rotate/Drop keys, Escape is ignored when the engine already processed it). `hasSnapshot()` is true only while the panel frame exists, so the E key never toggles a missing panel. The hover highlight is reset whenever the stacks are redrawn.

## G4b loot window (note)

`src/client/EldoriaLootPanel.luau` is a two-inventory window: the container entries (`{itemId, count, w, h}` from `{t="loot"}`, packed by their footprints with `UiLayout.lootPack`, 6 columns, scrollable) on the left and the own grid (read-only, from the latest snapshot) on the right. `EldoriaInventoryGrid` stays the only `OnClientEvent` consumer: it validates every message and forwards `loot`, `lootClosed` and its view model to the panel, which sends through the grid's validated, throttled `send`.

- A plain click on an entry sends `{op="lootTake", bagId, itemId}` (no `n`, no `rev`: the whole entry). Shift+click (`UserInputService:IsKeyDown` LeftShift/RightShift), right-click and the small `[1]` button (top-left of an entry, shown only when its count is above 1, a sibling with a higher ZIndex so its click does not also take the whole entry) send the same command with `n = 1`. A hint line under the status reads "Click or drag to inventory: take stack. Shift, right-click or [1]: take one". No take of any kind is sent while the window is closing. Each click sends at most one command; the throttled `send` (8/s, burst 4) drops commands beyond the burst silently. The next `loot` push shows the result. Mouse drag and drop: pressing an entry and moving at least 6 px shows a ghost icon (a non-interactive Frame on the gui, high ZIndex); releasing it over the loot window's "Your inventory" mirror or over the visible main grid panel sends the same `lootTake` (whole entry, or `n = 1` with Shift held at release). The press captures only `bagId`, `itemId` and `count`, never the entry index; `UiLayout.lootDropCmd` finds the entry again by `itemId` in the current list and refuses a closing window, another bag or a vanished entry. A plain drop takes the server's CURRENT count, not the captured one. The pointer is polled with `GetMouseLocation()` minus `GetGuiInset()` by one `RenderStepped` connection that exists only while a drag is pending or active; the release is read from `UserInputService.InputEnded` (not gated on `gameProcessed`, the release usually lands on a GUI object). The ghost and the connection are removed on release, close, Escape, bag change and destroy. A drag suppresses the following `MouseButton1Click` (no double take). Touch stays tap-only. The loot window is positioned by `UiLayout.lootPanelX`: centred, but 16 px right of the visible inventory grid when they would overlap, clamped into the view (fixes the overlap at 1366 x 768 and 1280 x 720); the grid tells the panel via a callback when it is shown, hidden or rebuilt. Reuse decision: the pattern of `src/shared/SurvivorCore/client/DragDrop.luau` was ported (the module itself is not used: unused start, uncleaned RenderStepped, no removeTarget); `UIDragDetector` was rejected (it drags an Instance; here the drop only sends an intent, so a ghost plus a hit test is needed anyway). Not run in Studio. `Take all` sends `{op="lootTakeAll", bagId}`; it looks enabled only when the own inventory holds nothing but the starter tools (OldSword, StoneAxe, StonePickaxe), which is a hint only, the server decides and answers `not_allowed` otherwise.
- Close button and Escape send `{op="lootClose", bagId}` and put the window in a pending state ("Closing...", takes blocked). The window closes only on `{t="lootClosed", bagId}`; pressing Close or Escape again resends the request. Malformed `loot` messages are ignored.
- While the window is open, reject codes use the loot texts: full "Inventory full", not_found "Item is gone", out_of_range "Too far away", rate_limited "Slow down", not_allowed "Not allowed" (other codes keep the normal texts, `stale` stays silent).
- All decisions are pure `UiLayout` functions (`lootApply`, `lootApplyClosed`, `lootTakeCmd`, `lootClickCmd`, `lootShowTakeOne`, `lootTakeAllCmd`, `lootCloseCmd`, `lootView`, `lootTakeAllHint`, `lootPack`, `lootRejectText`) covered by Lune tests. The single take (Shift detection, right-click, the `[1]` button overlap, the hint layout) is UNVERIFIED in Studio. A Studio smoke test showed the window rendering, a single take and the close on lootClosed; Escape handling next to the Roblox menu and take-all are UNVERIFIED.

## Equipment panel (S4b)
`src/client/EldoriaEquipmentPanel.luau` is a separate `UiKit.panel` frame placed right of the grid frame (top-aligned, clamped into the view). It is shown while the grid is visible and hidden while a loot window is open. The doll is 3 x 5 cells of 56 px with a 6 px gap (180 x 304 px), laid out by `EquipmentView.slotLayout`. A worn slot shows the item name, an empty one its label; with a two-handed weapon in hand the offhand cell is dimmed and a click only shows a toast. The line under the doll reads "Armor N (-X% est.)": an estimate from base armor numbers. Colours come from `UiTheme.palette` only. Studio rendering is UNVERIFIED.

## Avatar portrait
`src/client/EldoriaAvatarPortrait.luau` shows a live picture of the LOCAL player's own character (with worn armor) while the inventory grid OR the loot window is open, so the owner sees their avatar. Client presentation only: no server or protocol change, players stay R15, no assets and no 3D models. It is a small framed `UiKit.panel` (palette colours, `Active = false`, ZIndex 3 to 8, far below the loot drag ghost at 100) with one `ViewportFrame` and a `Camera` (field of view 35, in front of the character, distance from `UiLayout.viewportCameraDistance`). The picture is a sanitised clone of the character (scripts, tools, animators, force fields, billboards and sounds destroyed, parts anchored); a failed clone shows the visible text "Preview unavailable", a character whose appearance is not loaded yet (`player:HasAppearanceLoaded()`, a Player method, read in a pcall; a failing call counts as loaded) shows "Loading..." and is rebuilt on `CharacterAppearanceLoaded`. Build and refresh run in a pcall and the grid calls its portrait sync in a pcall, so an error shows the placeholder and never reaches the grid or loot handlers. No `WorldModel`, no per-frame callback.

- Lifecycle: the clone exists only while the portrait is active AND has a rect; hiding or `destroy()` removes it and cancels a pending rebuild. Rebuilds are debounced 0.3 s (`task.delay` plus a cancel token) on `CharacterAppearanceLoaded`, `CharacterAdded`, the character attributes `RaceId`, `EldoriaCustomBody`, `EldoriaVisualStatus`, `EldoriaAppearanceRev` and on the `EldoriaArmor` folder being removed or added (the server replaces it). Per-character connections are dropped on `CharacterRemoving` and on destroy.
- Placement: pure `UiLayout.portraitRect(viewW, viewH, aspect 0.6, prefH 250, minH 96, gridRect, equipRect, lootRect)`. Obstacles are the visible grid, the visible equipment panel (only while the loot window is closed) and the open loot window. Candidates in order, each inside the screen with an 8 px margin and a 12 px gap to EVERY obstacle: right of the rightmost obstacle (150 x 250, vertically centred), left of the loot window, the free band above the obstacles, the free band below. A candidate under 96 px height or under 64 px width (a sliver) is rejected, and of the candidates that fit the one with the largest area wins (ties: the earlier); with none left the portrait is hidden (no corner overlay: it would cover the loot window and its drop area). The rects are built from `Position`, `AnchorPoint`, the fixed sizes and the gui size, NOT from `AbsolutePosition` (stale right after `Position` is set); the loot and equipment panels expose a read-only `rect()` for this, and `EldoriaInventoryGrid` recomputes in `syncEquip` and on a gui `AbsoluteSize` change. The equipment panel width comes from one helper, `UiLayout.equipPanelWidth(DOLL_W, PAD)`, used by `build()` and `place()`.
- Known limit: with a grid taller than 6 rows the free band above the loot window can be too small and the portrait is hidden while looting; at 1280 x 720 with the grid and the loot window (613 x 423) open, the right side leaves only 58 px and the left side is blocked by the grid, so the band above the windows is used (computed: 75.3 x 125.5 px at y = 8); at 1366 x 768 it sits right of the loot window (144 x 240). With grid and equipment panel open (loot closed) it is 150 x 250 right of the equipment panel at 1280, 1366 and 1920. Studio rendering is UNVERIFIED.
- Reuse decision and debt: the clone sanitising is a copy of `sanitisedClone` in `EldoriaCharacterSheet.luau` (the K sheet is unchanged). Debt: extract one shared helper later; until then a test asserts that both class lists are equal.
