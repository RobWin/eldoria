# HUD design: vitals, icons, navigation and map (first slice)

Status: plan and first slice (2026-12-22), PC-first. Only the idle HUD was **seen in Studio** (2026-12-30); the rest of the runtime behaviour is unverified, the mana bar included. Evidence labels: **[repo]**, **[official]**, **[third-party]**, **[unconfirmed]**. Research found thin sources: most "best practice" statements below are design judgement, not documented facts.

## 1. State before this design [repo]

- No health bar exists in Eldoria code; the engine default health display is not controlled (only `Backpack` is disabled by the hotbar). Stamina (`EldoriaSprint`) and Hunger/Thirst (`EldoriaSurvival`, Hardcore only) are `UiKit.bar` rows at bottom-left, x 14. Hotbar bottom centre; Inventory/Crafting buttons bottom-left (y 14..50); notifications top centre y 12, 600 wide; the new compass top centre y 14..68 (notifications overlap it).
- Conflicts found: toasts sit under the compass; the map panel top row can lie under the compass; Escape is handled by three listeners; `Tab` opens the engine player list (not disabled).
- The vendored SurvivorCore client HUD is dormant (`startClient` never called).

## 2. Layout (pixels; one bottom stack for every device)

| Area | Content |
|---|---|
| Top centre | Compass bar (hidden while the map is open), heading box, waypoint distance; toasts stay at y 12 (600 wide) and can cover the compass while shown |
| Bottom centre, from the bottom | Hotbar, item name, **vitals panel** (navy with gold border, up to 260 wide: from the top **Health** (heart, number/maximum), **Stamina** (bolt, amount), only with a staff in the hand **Mana** (drop), Hardcore only **Hunger** (bread) and **Thirst** (flask)), healing use bar with the air bar beside it, spell label, boss bar. The heal key hint stands right of the panel. |
| Bottom left | Inventory and Crafting buttons (navy and gold, position unchanged) |
| Centre | Kept clear (crosshair, interaction prompts) |

Rules: `UiLayout.bottomStack` places every bottom-centre element; `hud` (mouse, gamepad) and `touchHud` use it, so the design is the same everywhere (only the phone adds touch buttons). Icon column left of every bar (icon + bar, never text alone); health and **stamina are always visible**; fill colours are semantic (health red, stamina yellow, mana blue, hunger orange, thirst blue); low states (<= 25 %) turn red; health additionally gets a "!" prefix (a "!" marker for the other bars is a follow-up) so colour is not the only signal. The **air** bar (thirst blue, only while the air is not full) has no height of its own: it shares the row of the healing bar, which is always on the view centre: the air bar stands right of it, and on short views left of it. A narrow air cell (about 50 px at 568x320) shows only the percentage. Below 450 px height (touch: 390) healing bar, air bar and spell label share one row (air left, healing in the middle, spell right) and, in Hardcore, health stands beside stamina and hunger beside thirst. Healing bar, air bar, spell label and boss bar are transient: they do not shrink the character sheet. A mouse window below 375 px height has no room for the whole stack under the mission banner. The engine health bar (by `EldoriaHealth`) and player list (by `EldoriaNavigation`) are disabled (`SetCoreGuiEnabled`, pcall with up to 8 retries) because Eldoria owns them.

**Mana bar** (`EldoriaMana`): shown only while the held Tool's `_ItemId` is a staff (`SpellCastRules.isStaff`). One client module, `ManaHud`, is that signal: every script of the bottom stack re-places itself on its change, and `HitFeedback` and `EnemyNameplate` pass it to `bottomStack`. It is a **placeholder**: there are no mana mechanics, so it is always full, shows no number and nothing drains it. Rows from the top:

| View | Without a staff | With a staff |
|---|---|---|
| Tall, Normal | health / stamina | health / stamina / mana (one row more) |
| Short, Normal | health / stamina | health / stamina and mana side by side |
| Tall, Hardcore | health / stamina / hunger / thirst | health / stamina / mana / hunger and thirst side by side (2 px lower on mouse, no extra row) |
| Short, Hardcore | health and stamina / hunger and thirst | health and stamina / hunger, thirst and mana |

The character sheet always keeps room for the mana row (`sheetRect`).

## 3. Icons

Roblox font glyph coverage for symbols such as hearts is **unconfirmed** [unconfirmed]. The heart and the stamina bolt are **drawn from Frames** (`HudIcons`) and covered by the uploaded atlas once that has loaded; hunger and thirst use the existing `UiKit.drawIcon` item icons (Bread, WaterFlask).

The HUD uses an uploaded **icon atlas** (960x960, 160 px tiles: button rings, light and dark icons, heart, bolt, quest diamond): `HudIconAtlas` holds the rectangles and one image id per race, `HudIcons.skin` draws it. The heart and the bolt wear it on every device, the rings and button icons only with touch. Source `assets/ui/hud-icons/`, generator `tools/gen/hud_icons.py`, id in `assets/catalog/ui-race-asset-ids.md`. All four race sets are uploaded (elf, dwarf and orc in `assets/ui/hud-icons/{elf,dwarf,orc}/`); an unknown race falls back to the human set. The race comes from the player attribute `EldoriaRace` and is followed on change. The drawn look (text, frames) is the fallback: it is hidden only after `IsLoaded`, so a missing or moderated image leaves a usable HUD.

## 4. Navigation and map in the HUD

- `M` **and `Tab`** toggle the map (two bindings of one `InputAction`). Because `Tab` opens the engine player list, `PlayerList` core GUI is disabled.
- `M` is rebindable; the Tab binding is skipped when the main key is rebound to Tab, and neither key toggles while a text box (chat) has focus. A plain left click on the map sets the waypoint; when the player is in a party the same click is also sent as a **party ping** (every ping or clear goes through one latest-wins outbox `PingOutbox`, released when the server's 2 s rate limit ends; right click mirrors the clear) (server validated, rate limited), so the team sees it and follows it on the compass (Normal mode). Solo: personal waypoint only. Ctrl+click stays as "ping only, keep my waypoint" and Ctrl+right click clears the ping (owner request 2026-12-22: the waypoint should be seen by the whole team).
- Compass hidden while the map is open so it cannot cover the Close button.

- All other keys and the gamepad buttons: [CONTROLS](CONTROLS.md).

## 5. Configuration

`Eldoria.HudRules` (pure, validated like `PartyConfig`): `lowPercent` 25. Party ping timing is in `PartyConfig` (`pingIntervalSeconds` 2, `pingLifetimeSeconds` 300). HUD scale and opacity are not implemented (the layout assumes scale 1); a settings UI and Minimal/Standard/Full presets are a follow-up.

- With touch the weapon button replaces the hotbar, see section 7.
- The combat cue rows move up to clear the boss bar of this stack as far as there is room; on phones and small windows they may briefly cover HUD elements (rules and limits: [COMBAT-FEEDBACK](COMBAT-FEEDBACK.md)).

## 6. Not in this slice

Armor/shield row, HUD settings screen and presets, teammate bars (needs the party system), interaction prompt placement, quest/achievement toast layout, an overlap guard for the centred panels (character sheet, quests, achievements, loot), unifying the three Escape listeners, ultrawide/1440p testing.

## 7. Touch HUD

Phones and tablets in landscape (`PlayerGui.ScreenOrientation = LandscapeSensor`, no portrait layout). `UiLayout.touchHud(width, height)` gives every rectangle in pixels of a `DeviceSafeInsets` GUI; `TouchHudCases` checks 568x320 to 932x430 and two tablet sizes for overlap. **Only the idle HUD was seen in Studio on 2026-12-30 (section 7 list below); not run on a device**; the zones of the default thumbstick and jump button are taken from the PlayerModule, not measured.

| Area | Content |
|---|---|
| Top left (y 70, under the Roblox top bar and the compass) | Small quest panel (up to 170x36), read-only: name and first open objective of the first begun active quest (`QuestDefs.focus` on the attribute `QuestLog`) |
| Top right | Button "Menü" (also with a gamepad) |
| Bottom left | Default thumbstick: left 40 %, lower two thirds. No button of the game stands there |
| Bottom centre | Centred vitals panel at the bottom edge (up to 200 wide, display only, may lie on the thumbstick zone). Heal button and weapon button (44x44, short name of the held item; a tap draws the next one) right of it when there is room, else in a row above it |
| Bottom right | Default jump button; around it attack (gold, the largest, up and left of it), block, dodge, sprint, sneak, and with a staff or spear the special button |

- With touch the action buttons, "Menü", the heal button, the heart, the bolt and the quest panel wear the icon atlas (section 3); an active button gets the gold ring and the dark icon. The heal icon keeps its count or cooldown seconds on top, the weapon button gets only the ring and keeps the item name, the jump button stays the default one. Rectangles and hit areas are unchanged; only the glow of the attack ring reaches over its button. Changing to mouse or gamepad restores the drawn look. **Seen in Studio on 2026-12-30 (desktop and a simulated iPhone 17 Pro, empty code-only place); not tested on a real device, the air bar not seen.**
- Every button is at least 44 px. Navy and gold are `UiTheme.kitPalette`; the texts are German for every player (`Loc`, `touch.*` and `quest.*`).
- The action buttons, the weapon button and the quest panel are hidden while a window is open. The Inventory and Crafting buttons at the bottom left are hidden with touch.
- Boss bar, healing bar, air bar and spell label are clamped left of the action buttons; boss bar and healing bar stay centred, the air bar stands beside the healing bar.
- The run chip stands under the Studio shop buttons; at 320 px height left of them, because sneak and special reach up there. At 568 px width the button "Menü" covers the right end of the 520 px wide compass.
- Open: the item name on the weapon button and the windows behind the menu still have English texts.
