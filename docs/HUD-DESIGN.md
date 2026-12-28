# HUD design: vitals, icons, navigation and map (first slice)

Status: plan and first slice (2026-12-22), PC-first. Runtime behaviour is **unverified in Studio**. Evidence labels: **[repo]**, **[official]**, **[third-party]**, **[unconfirmed]**. Research found thin sources: most "best practice" statements below are design judgement, not documented facts.

## 1. What exists today [repo]

- No health bar exists in Eldoria code; the engine default health display is not controlled (only `Backpack` is disabled by the hotbar). Stamina (`EldoriaSprint`) and Hunger/Thirst (`EldoriaSurvival`, Hardcore only) are `UiKit.bar` rows at bottom-left, x 14. Hotbar bottom centre; Inventory/Crafting buttons bottom-left (y 14..50); notifications top centre y 12, 600 wide; the new compass top centre y 14..68 (notifications overlap it).
- Conflicts found: toasts sit under the compass; the map panel top row can lie under the compass; Escape is handled by three listeners; `Tab` opens the engine player list (not disabled).
- The vendored SurvivorCore client HUD is dormant (`startClient` never called).

## 2. Layout (reference 1280x720 values, scale with the viewport)

| Area | Content |
|---|---|
| Top centre | Compass bar (hidden while the map is open), heading box, waypoint distance; toasts stay at y 12 (600 wide) and can cover the compass while shown |
| Bottom left (above the button row) | Vitals column, bottom to top (existing offsets kept): Hardcore only **Hunger** (bread icon) and **Thirst** (flask icon), **Stamina** (foot icon, thin bar), **Health** (heart icon, bar, number) on top. Icon column 24 px, bars shifted right by it |
| Bottom centre | Hotbar (unchanged) |
| Centre | Kept clear (crosshair, interaction prompts) |

Rules: icon column 24 px left of every bar (icon + bar, never text alone); the centre and the right half stay free; health always visible; **stamina hides 2 s after reaching full** and returns on use (`HudRules.staminaVisible`, fake-clock tested); Hunger/Thirst stay visible in Hardcore for now (the "only below 60 %" idea was dropped: hiding rows would leave gaps in the fixed column); low states (<= 25 %) turn red; health additionally gets a "!" prefix (the other bars show their percentage text; a "!" marker for them is a follow-up) so colour is not the only signal; health shows the number; the engine health bar (by `EldoriaHealth`) and player list (by `EldoriaNavigation`) are disabled (`SetCoreGuiEnabled`, pcall with up to 8 retries) because Eldoria owns them.

## 3. Icons

Roblox font glyph coverage for symbols such as hearts is **unconfirmed** [unconfirmed], and no 2D HUD icons are catalogued [repo]. So icons are **drawn from Frames**: `HudIcons` (heart, foot) plus the existing `UiKit.drawIcon` item icons (Bread, WaterFlask) for hunger and thirst, with no asset upload and no licence question. That stays the look with mouse and gamepad.

The phone HUD uses an uploaded **icon atlas** (960x960, 160 px tiles: button rings, light and dark icons, heart, bolt, quest diamond): `HudIconAtlas` holds the rectangles and one image id per race, `HudIcons.skin` draws it. Source `assets/ui/hud-icons/`, generator `tools/gen/hud_icons.py`, id in `assets/catalog/ui-race-asset-ids.md`. All four race sets are uploaded (elf, dwarf and orc in `assets/ui/hud-icons/{elf,dwarf,orc}/`); an unknown race falls back to the human set. The race comes from the player attribute `EldoriaRace` and is followed on change. The drawn look (text, frames) is the fallback: it is hidden only after `IsLoaded`, so a missing or moderated image leaves a usable HUD.

## 4. Navigation and map in the HUD

- `M` **and `Tab`** toggle the map (two bindings of one `InputAction`). Because `Tab` opens the engine player list, `PlayerList` core GUI is disabled.
- `M` is rebindable; the Tab binding is skipped when the main key is rebound to Tab, and neither key toggles while a text box (chat) has focus. A plain left click on the map sets the waypoint; when the player is in a party the same click is also sent as a **party ping** (every ping or clear goes through one latest-wins outbox `PingOutbox`, released when the server's 2 s rate limit ends; right click mirrors the clear) (server validated, rate limited), so the team sees it and follows it on the compass (Normal mode). Solo: personal waypoint only. Ctrl+click stays as "ping only, keep my waypoint" and Ctrl+right click clears the ping (owner request 2026-12-22: the waypoint should be seen by the whole team).
- Compass hidden while the map is open so it cannot cover the Close button.

- All other keys and the gamepad buttons: [CONTROLS](CONTROLS.md).

## 5. Configuration

`Eldoria.HudRules` (pure, validated like `PartyConfig`): `staminaAutoHideSeconds` 2 and `lowPercent` 25. Party ping timing is in `PartyConfig` (`pingIntervalSeconds` 2, `pingLifetimeSeconds` 300). HUD scale and opacity are not implemented (the layout assumes scale 1); a settings UI and Minimal/Standard/Full presets are a follow-up.

- With touch the vitals, the hotbar and the healing bar use section 7 instead of section 2.

## 6. Not in this slice

Armor/shield row, HUD settings screen and presets, teammate bars (needs the party system), interaction prompt placement, quest/achievement toast layout, an overlap guard for the centred panels (character sheet, quests, achievements, loot), unifying the three Escape listeners, ultrawide/1440p testing.

## 7. Touch HUD

Phones and tablets in landscape (`PlayerGui.ScreenOrientation = LandscapeSensor`, no portrait layout). `UiLayout.touchHud(width, height)` gives every rectangle in pixels of a `DeviceSafeInsets` GUI; `TouchHudCases` checks 568x320 to 932x430 and two tablet sizes for overlap. **Not run in Studio or on a device**; the zones of the default thumbstick and jump button are taken from the PlayerModule, not measured.

| Area | Content |
|---|---|
| Top left (y 70, under the Roblox top bar and the compass) | Small quest panel (up to 170x36), read-only: name and first open objective of the first begun active quest (`QuestDefs.focus` on the attribute `QuestLog`) |
| Top right | Button "Menü" (also with a gamepad) |
| Bottom left | Default thumbstick: left 40 %, lower two thirds. No button of the game stands there |
| Bottom centre, between thumbstick and action buttons | One row 46 px high at the bottom edge: heal button (44x44), slim vitals panel (34 px high, up to 200 wide: heart with health in red, bolt with stamina in blue, numbers like 100/100, always shown), weapon button (44x44, short name of the held item; a tap draws the next one) |
| Bottom right | Default jump button; around it attack (gold, the largest, up and left of it), block, dodge, sprint, sneak, and with a staff or spear the special button |

- With touch the action buttons, "Menü", the heal button, the heart, the bolt and the quest panel wear the icon atlas (section 3); an active button gets the gold ring and the dark icon. The heal icon keeps its count or cooldown seconds on top, the weapon button gets only the ring and keeps the item name, the jump button stays the default one. Rectangles and hit areas are unchanged; only the glow of the attack ring reaches over its button. Changing to mouse or gamepad restores the drawn look. **Not yet seen in Studio or on a device.**
- Every button is at least 44 px. Navy and gold are `UiTheme.kitPalette`; the texts are German for every player (`Loc`, `touch.*` and `quest.*`).
- The action buttons, the weapon button and the quest panel are hidden while a window is open. The Inventory and Crafting buttons at the bottom left are hidden with touch.
- Below 620 px width (`TOUCH_NARROW`) heal and weapon button stand side by side next to the action buttons, and the vitals panel left of them lies on the thumbstick zone. It is display only, touches pass through it.
- The run chip stands under the Studio shop buttons; at 320 px height left of them, because sneak and special reach up there. At 568 px width the button "Menü" covers the right end of the 520 px wide compass.
- Open: Hunger and Thirst (Hardcore only) keep their place at the bottom left, inside the thumbstick zone. The item name on the weapon button and the windows behind the menu still have English texts.
