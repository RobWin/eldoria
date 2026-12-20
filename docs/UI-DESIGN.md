# UI design (WoW-inspired, not copied)

Status: slice U1 (foundation) only. Nothing here is wired into the existing client UI scripts yet; Studio rendering of the new pieces has not been verified.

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

- U2: action bar restyle on UiKit slots plus Health/Hunger/Thirst/Energy (stamina) bars.
- U3: character sheet on E with a ViewportFrame showing a sanitised clone of the character (Archivable set, scripts and tools destroyed, anchored, rebuilt only on CharacterAdded or outfit change); crafting (C) restyle.
- Existing client UI scripts (EldoriaClient, EldoriaHotbar, EldoriaSurvival, EldoriaSprint, EldoriaQuests, EldoriaAchievements) are restyled in U2/U3, not in U1.

## Future Blender-rendered icons

Rendered icons would need explicit owner approval and asset-catalog entries (ids, source, licence). The current limit is test-place-only uploads, so code-drawn icons are the baseline.

## Gallery

`tools/studio/ui-icon-gallery.luau` is a Studio-only paste-in script (not in the Rojo tree). In a Play session of a disposable test place with the Rojo code synced, run it in the client datamodel (for example through the Studio MCP `execute_luau` tool targeting the client). It builds a `UiIconGallery` ScreenGui with all 29 icons at 64px, size studies at 32/48/96, the rarity borders, selected and cooldown states, a sample tooltip and sample bars. Review the result visually before U2 builds on it.

## Tests

`tests/shared/UiKitCases.luau` covers icon/ItemData id parity, spec validation, rarity colours, palette ranges and contrast, UiLayout edge cases (NaN, infinity, zero columns, tooltip at all four edges, count formatting) and source guards for UiKit and the gallery. UiKit itself is not loadable in Lune, so it is covered by source-text guards only.
