# SurvivorCore migration plan

Owner decision (2026-12-20): migrate all SurvivorCore features into Eldoria; copying the code and adapting it is wanted ([ADR 0016](../adr/0016-survivorcore-evaluation.md)). Pin `a0133473e3ce93fc805c9faf872cb750df1e11f5`, MIT. Layer 0 is done. Layers 1 and 2a are implemented. After the accepted playtest, the owner decided (2026-12-20) to drop the feature flags `ENABLE_SURVIVORCORE_INVENTORY` and `ENABLE_SURVIVORCORE_COMBAT`: SurvivorCore Inventory + Mobs + Combat are the permanent path, the flag-off Eldoria code (table inventory, own melee handler, own enemy AI) and `SurvivorCoreConfig.luau` are deleted. Reverting is possible only via git. **Saves are OFF** (persistence is read-only) until persistence v2 (#12); the build must not be released before that. The flag removal itself has not run in Studio yet. No GitHub issue criteria are ticked by this plan.

## Layer 0: vendor unbooted (done, static checks only)
Upstream was copied byte-identically (since Adoption S2 it is Eldoria code in `src/shared/SurvivorCore`, see [ADR 0017](../adr/0017-survivorcore-adopted-as-eldoria-code.md)) and is excluded from stylua and selene. A Luau compile (parse) check and a Lune guard test cover it. Layer 1 replaced the "not mapped" guard (see below).

## Layer 1: inventory port (implemented, permanent; playtested with the former flag ON, flag removal not yet run in Studio)
Owner decision (2026-12-20): SurvivorCore inventory is the only inventory authority. There is no switch and no table-inventory fallback.

**Failure policy.** If `Port.start()` returns false, `EldoriaServer` calls `error()` and the server script stops (no fallback).

**Boot.** There is no separate boot Script, so nothing races `EldoriaServer.server.luau`. `EldoriaServer` requires the ModuleScript `src/server/EldoriaSurvivorCorePort.luau` unconditionally and calls `Port.start()`. The root `SurvivorCore.start()` (`init.luau:113`) is never called and the root module is never required, because it would boot Movement (overwrites race WalkSpeed), LootBags (clears inventory on death, `systems/LootBags.luau:194`), Consequences and Combat. The port boots only the Inventory system through its own entry points:
1. `require(shared.InventoryConfig)` defines the "Inventory" section (`shared/InventoryConfig.luau:39`).
2. `Config.override("Inventory", ...)` (`foundation/Config.luau:41`) sets `BasePocketSlots` = number of ItemData items and `BasePocketWeight` = 1e12.
3. `Registries.Items.register(def)` (`registries/init.luau:13`, `foundation/Registry.luau:29`) for each ItemData item.
4. `Inventory.start()` (`systems/Inventory.luau:939`). The module also requires `systems/SurvivalStats` (`:33`), which is inert until its own `start()` and is not started.
Not applied: `EngineConfig.apply()` and `SurvivorCoreContent` folders (root `start()` only). SurvivorCore creates its own `ReplicatedStorage.SurvivorCoreRemotes` folder (`shared/Remotes.luau:20`) and `SurvivorCoreItemData` value (`shared/ItemData.luau:26`). The Studio-authored Eldoria Remotes folder is not touched.

**Mapping.** `default.project.json` maps only `src/shared/SurvivorCore` as `ReplicatedStorage.SurvivorCore` (upstream `script.Parent` require paths keep working). `globIgnorePaths` excludes `src/shared/SurvivorCore/client/**` and `systems/ToolEquip.luau`: the upstream client modules and ToolEquip were NOT adopted (the `src/client/` folder at the repo root is Eldoria's own client code, unrelated to them). No Templates or `assets/` are mapped. Only the root `init.luau` references those excluded modules, and the port never requires it. Upstream files were unmodified until Layer 6. Since the owner decision of 2026-12-20 the code is Eldoria's own and freely modifiable (so far one change in `systems/Movement.luau`, see Layer 6). A Lune inspection of the built `builds/code-snapshot.rbxl` confirmed: 46 ModuleScripts plus 4 Folders under SurvivorCore, no `client`, no `ToolEquip`, no `Templates`.

**Adapter.** `src/shared/Eldoria/SurvivorCoreAdapter.luau` is pure and has no services:
- ItemData -> SC defs: the name is taken from ItemData, `stack` = 2147483647, `weight` = 0, no category and no onConsume (so no auto-hotbar pin). ItemData stays the item-definition source.
- v1 blob -> slot snapshot -> v1 projection: one slot per distinct item, an overflow ledger (`no-capacity`), and a quarantine ledger with ideas from InventorySchema (unknown or invalid ids and counts, invalid EquippedTools entries). `EquippedTools` is passed through. GridInventory is not used.
- Unlike InventorySchema v2, Layer 1 does not clamp starter-kit tools, so the projection reproduces v1 counts exactly.
- `canResumeV1Writes(blobBefore, projection)` is pure and fails closed.

**Runtime projection.** `EldoriaServer` `addItem`/`removeItem` delegate to the port, and `inventories[player]` becomes `Port.projection(player)`. Session defaults and the `EldoriaSetInventory` load bridge hydrate through `Port.replace`, which runs `clearAll` and then `Inventory.add`. A partial placement (`systems/Inventory.luau:177-225`) is measured through `getQty` and recorded in the overflow ledger (`sc-rejected`). Nothing is dropped silently. The ledgers are session-only, and `canResumeV1Writes` is only logged as a diagnostic. The client panel, the interim hotbar (`EldoriaHotbar.*`, via `EldoriaGetInventory`/`EldoriaInventoryChanged`) and `makeToolInstance` keep working on the projection unchanged. Race selection is untouched. `QuickSelect`, `GridInventory` and `InventorySchema` are unchanged. Their replacement by SurvivorCore hotbar or ToolEquip is a later slice.

**Persistence (read-only, saves OFF until #12).** `EldoriaPersistence` has no write path at all: no save on leave, no autosave, no shutdown save. It still reads `EldoriaPlayerData_v1` (key and schema unchanged), sets `HasSavedRace` (used by `EldoriaRaceUI.client.luau`) and applies saved data through the bridges. Before the first player is loaded it waits, bounded to 10 s each, for `EldoriaSetInventory`, `EldoriaEquipTool` and `EldoriaSetRace` (otherwise `HasSavedRace` could be true while no race is applied and the starter kit never fires). The build must not be released before persistence v2 (#12).

**Guards.** `tests/shared/SurvivorCoreGuardCases.luau` and `scripts/validate-source-inventory.luau` assert:
- only `src/shared/SurvivorCore` is mapped, with client and ToolEquip ignored and no Templates;
- no flag, `SurvivorCoreConfig` or `combatEnabled` reference remains in `src`, and the config module is gone;
- the port is required unconditionally, `Port.start()`/`Port.startCombat()` failure leads to `error()`, and vendor requires occur only inside the port's start functions;
- no other `src` file reaches `SurvivorCore`;
- no `src` file contains a DataStore write call, and persistence has the three bounded bridge waits before the first player load.
`tests/shared/SurvivorCoreAdapterCases.luau` covers conservation including ledgers, idempotence and no mutation over these fixtures: empty, simple, >5 slots, duplicate crafted tools, starter-kit inflation, unknown/invalid, large counts. It also includes the negative test (the SC default of 5 slots with maxStack overflows, and `canResumeV1Writes` rejects that projection) and the stack-limit overflow.

**Unverified.** The former flag-ON state was playtested and accepted by the owner. The flag removal (deleted fallback code, `error()` on boot failure, read-only persistence, bridge waits, adoption-failure handling) has not run in Studio. Still open: behaviour with `MaxInvSlots` around 26 and the warn paths. Resuming saves requires persistence v2 (#12) with Studio evidence.

### Known critical risk: data loss through persistence
SurvivorCore inventory defaults to 5 slots (`shared/InventoryConfig.luau:20`) and LootBags clears the inventory on death (`systems/LootBags.luau:194`). A projection written back as a v1 save could overwrite a player's real v1 save with a truncated or emptied table.
Mitigation: the persistence write path is deleted entirely (no guard constant). The pure round-trip tests pass, but saving again is a separate decision under #12 (`canResumeV1Writes` plus Studio evidence). Real saves are never touched during development or tests (disposable place and test data only).

## Layer 2a: melee combat and mobs (implemented, permanent; flag removal not yet run in Studio)
**No switch.** SurvivorCore Mobs + Combat are the only melee and enemy-AI authority. If `Port.startCombat()` returns false, `EldoriaServer` calls `error()`. Eldoria's own `Tool.Activated` melee handler, its `CooldownGate` use in `EldoriaServer`, and its enemy AI loop (aggro, chase, attack, wander) are deleted. `_ItemId` is always stamped, Tool defs always carry weapon fields, and the client script always wires `CombatSwing`. `CooldownGate` remains as a module used by `EldoriaHotbar.server.luau`. The enemy `Died` handler keeps its once-only loot guard.

**Boot.** `EldoriaServer` calls `Port.startCombat()` after `Port.start()`. It requires `shared/MobsConfig` and `shared/CombatConfig` (define the sections), wraps `Mobs.damage`, then calls `Mobs.start()` (`systems/Mobs.luau:572`) and `Combat.start()` (`systems/Combat.luau:376`, creates `CombatSwing`/`CombatResult`/`BowDraw`/`BowRelease` in `SurvivorCoreRemotes`). `SurvivorCore.start()`, Progression, LootBags, Movement, carcasses (no Mobs defs registered, so `carcassItem` is empty) and the vendor tool-equip system are not booted. No vendor patch.

**Authority (one per domain).**
- Enemy AI: SurvivorCore Mobs FSM. `makeEnemy` (all 14 archetypes go through it) parents the model to `workspace.Enemies`, then `Port.adoptEnemy` sets `MobType`, `Faction = "hostile"`, `Health`, `WalkSpeed`, `RunSpeed` (= Eldoria WalkSpeed), `AttackDamage`, `AttackCooldown = 1.2`, `AttackRange = 5`, `AggroRange`, `LeashRange = 2 x AggroRange` and `WanderRadius = 20` (pure `Adapter.mobAttributes`) before `Mobs.adopt`. If adoption fails (an unadopted enemy would be melee-immune, vendor `systems/Combat.luau:180`), `makeEnemy` destroys the model, the spawner disables that spawn index and warns once, so the 15 s respawn retry does not loop on a permanent failure.
- Melee damage: SurvivorCore Combat via `CombatSwing`. `src/client/EldoriaCombat.client.luau` fires it on `Tool.Activated` for Tools with `_ItemId` ; hit feedback is presentation-only in `src/client/EldoriaHitFeedback.client.luau` (see `docs/COMBAT-FEEDBACK.md`). Eldoria has no server-side melee handler; SurvivorCore applies its own per-player `weaponCooldown` (0.6).
- Weapons: every ItemData Tool is registered with `weaponKind = "melee"`, `weaponDamage` = ItemData `Damage` (default 5), `weaponRange = 9`, `weaponCooldown = 0.6`, no `toolType` (pure `Adapter.weaponFields`). `makeToolInstance` sets `_ItemId` (`Combat.luau:80`).
- Race damage: SurvivorCore has no damage hook, so the port replaces `Mobs.damage` on the shared module table (`Combat.luau:139` resolves it per call). The wrapper applies the attacker character's `DamageMult` with Eldoria's rounding (`Adapter.scaleDamage`) and stamps `LastDamagerUserId` on the living enemy before the Humanoid takes damage. Deviation from the plan check: attribution is in this wrapper instead of a `mob:hit` hook, because it runs synchronously in the same call before `TakeDamage`. `combat:hit` hook payloads still report the unscaled damage.
- Loot: Eldoria's `Died` handler, guarded to run once (Eldoria has no XP or level system). SurvivorCore's `onDied` only fires its hooks and destroys the corpse after 5 s (Eldoria already destroys after 3 s).

**Unverified (Studio playtest needed).** The former flag-ON state was playtested and accepted; the flag removal has not run. Still open from the original list: `Mobs.adopt` on every creature template (needs Humanoid + PrimaryPart/HumanoidRootPart), the SurvivorCore FSM moving the templates (line-of-sight raycasts, leash, wander), mob attack damage on players, remote replication timing for the client script, Tool `Activated` on the client with the interim hotbar, `DamageMult` application, loot attribution, and the respawn loop with SurvivorCore's corpse cleanup. SurvivorCore melee picks the single nearest target within range and line of sight, with no facing cone (Eldoria hit every enemy within 9 studs in a 0.25-dot cone); this is a deliberate behaviour change and not yet playtested.

## Package A: cleanup (implemented, static checks and Lune tests only; not run in Studio)
- **Starter kit top-up.** The kit is still granted once per session on `EldoriaRaceChanged`, but as a top-up: pure `Adapter.starterTopUp(projection, Adapter.STARTER_TOOLS)` returns only the amount missing to reach quantity 1 per tool (`OldSword`, `StoneAxe`, `StonePickaxe`). The session default (`OldSword = 1`) plus the kit now yields 1, not 2. Every `Port.replace` (session default and the `EldoriaSetInventory` load bridge) goes through `replaceInventory`, which re-runs the top-up if the kit was already granted, so load-after-race cannot remove a starter tool and race-after-load cannot duplicate it. Saved counts above 1 are kept (no clamp; see Layer 1). Tested: existing quantity 0, 1, 2, repeat top-up, invalid inventories.
- **Inventory remotes destroyed.** Right after `Inventory.start()`, `Port.start()` destroys these RemoteEvents in `ReplicatedStorage.SurvivorCoreRemotes` (vendor `systems/Inventory.luau:905-937`, `wireRemotes`): `InventorySwapSlots`, `InventorySplitStack`, `InventoryUseItem`, `InventoryEquip`, `InventoryUnequip`, `InventorySetHotbar`, `InventorySwapHotbar`, `InventoryUseHotbar` (list: `Adapter.DISABLED_INVENTORY_REMOTES`). Destroying a RemoteEvent disconnects its `OnServerEvent` handlers; `Port.start()` fails (and the server halts) if one is still present afterwards. The server API the port uses (`add`, `remove`, `getQty`, `getSlots`, `clearAll`) does not use remotes. No vendor patch. A Lune guard checks that the list equals every `Remotes.event` name in vendor `wireRemotes`.
- **Mobs.damage wrapper is pure and guarded.** The wrapper logic moved to `Adapter.wrapDamage(raw, probe)` / `Adapter.resolveHit` (DamageMult via `scaleDamage` for Player sources only; `LastDamagerUserId` stamped before the raw call, only for living targets hit by a Player; non-Player sources and dead targets are not stamped). The port supplies the Roblox probe. `wrapDamage` returns an already wrapped function unchanged, so a retried `Port.startCombat()` cannot apply the multiplier twice. Unit-tested with fakes; the port wiring is checked statically.
- **Race bridge fail safe.** `EldoriaPersistence` sets `HasSavedRace` only if the `EldoriaSetRace` bridge exists and the saved race is valid in `RaceData`; otherwise it warns and reports no saved race, so the client offers race selection (which grants the starter kit). The race bridge fires only in that case. A saved value that is not a table is ignored with a warning. Static test updated.
- **Missing creature template** warns once per template name instead of on every 15 s spawner retry.
- **Not testable in Lune:** the client tool animation (`EldoriaCombat.client.luau`) and all Roblox runtime behaviour (remote destruction timing, top-up with real persistence loads) need Studio.

**Open item: melee target choice.** SurvivorCore Combat picks the single nearest target within range and line of sight (vendor `systems/Combat.luau:139-143`). Changing that without a vendor patch is only possible as a veto in the `Mobs.damage` wrapper, which would still send hit feedback (`CombatResult`) for a hit that was dropped. Deferred; not implemented.

## Layer 3a: crafting (implemented, static checks and Lune tests only; not run in Studio)
- **Authority.** SurvivorCore `systems/Crafting.luau` decides and performs every craft (`canCraft`, then `craft`: consume, produce, refund on failure). Recipes stay in `ItemData.Recipes` (there is no RecipeData file); pure `Adapter.toRecipeDefs(ItemData.Recipes, ItemData.Items)` turns them into defs `{ id, station = "hand", ingredients = { { item, count } } sorted by item, output = { item = product, count = 1 } }`. Validation is strict because vendor `ingredientsOf` is lenient (it skips malformed ingredients and coerces counts to at least 1, which would make a bad recipe cheaper or free): any non-table recipe, empty ingredients, unregistrable product or ingredient, or non-integer / non-positive count rejects the whole recipe.
- **Boot.** `Port.startCrafting()` (after `startCombat`) requires `root.registries` and `root.systems.Crafting` and registers the defs with `Registries.Recipes.register`. A rejected recipe fails the boot and `EldoriaServer` halts with `error()`. The vendor `Crafting.start()` is never called: it would create the client-fireable `CraftRecipe` remote (channelled craft) and publish `SurvivorCoreRecipeData`. After boot the port asserts that neither exists.
- **Request path.** Eldoria's `CraftRequest` remote stays. The handler requires a string recipe id and a live inventory, calls `Port.craft(player, recipeId)` (`canCraft` first for the failure reason, then the instant `craft`; it warns if `craft` returns false while the output quantity changed), then re-projects once (`inventories[player] = Port.projection(player)`, one `syncInventory`). `"unknown"` returns silently, `"ingredients"` sends the red "You lack the materials for that." message, success sends "Crafted X!". `hasIngredients` and the old removal loop are deleted.
- **What stays.** Client crafting panel (reads `ItemData.Recipes`), `CraftRequest`, notification texts, persistence of the projection, tool instance creation. Craft time is instant (no channel bar, a deliberate change from vendor player crafting).
- **Studio-only checks.** Craft each of the six recipes (WoodenSword, StoneAxe, IronSword, HealingSalve, ElderStaff, MoonSalve) with exact ingredient consumption; insufficient materials shows the red message; unknown and non-string recipe ids are ignored without error; the inventory panel refreshes once per craft; a crafted tool is auto-assigned to the hotbar; `SurvivorCoreRemotes.CraftRecipe` and `SurvivorCoreRecipeData` are absent at runtime; count conservation (ingredients removed equal recipe counts, product +1, nothing else changes).

## Layer 3b: harvesting (implemented, static checks and Lune tests only; not run in Studio)
- **Authority.** SurvivorCore `systems/Harvesting.luau` (`tryHarvest`) decides and performs every hit on Eldoria's Studio-authored `ResourceNode` models. Eldoria keeps the ProximityPrompt, the hide/respawn visuals, `RespawnSeconds` and the "+N item" notification.
- **Boot.** `Port.startHarvesting()` (after `startCrafting`; `EldoriaServer` halts with `error()` if it returns false) requires only `root.shared.HarvestingConfig` and `root.systems.Harvesting`, applies `Config.override("Harvesting", { ShowHealthBar = false, SwingCooldown = 0 })` (`Adapter.HARVESTING_CONFIG`) and calls `Harvesting.start()` (creates `HarvestResult`, wires `HarvestSwing`, clears per-player state). The port then destroys `SurvivorCoreRemotes.HarvestSwing` and asserts it is absent. The vendor components folder, the Gatherable component and the root module are never required (they would bind a second prompt).
- **Per node.** `setupNode` calls `Port.adoptNode(node)` using pure `Adapter.gatherAttributes`: `_ItemId = _Resource = ItemType` (must pass `ItemData.Get` and `isValidId`), `_RequireTool = ""`, `_YieldMin = _YieldMax = YieldAmount or 1`, `_HP = _MaxHP = 1`, `_DestroyOnDeplete = false` (stamped explicitly; the vendor default destroys the node), then the `Gatherable` tag. Invalid or unknown `ItemType` or yield: warn and skip the node.
- **Trigger.** The prompt handler requires a live inventory, computes the yield with pure `Adapter.harvestYield(YieldAmount, tool HarvestBonus, character HarvestBonus)` (default 1, nil/NaN/non-positive bonuses ignored, integer, at least 1), stamps `_YieldMin/_YieldMax` and calls `Port.harvest(node, player)` (`tryHarvest(node, player, "prompt")`, measures the item quantity before/after and returns `hit, granted`). `EldoriaServer` re-projects once, calls `syncInventory` once and notifies with the measured amount. A full inventory or dead player yields no hit and no notification.
- **Respawn.** No vendor hook. After a hit with `_HP <= 0` Eldoria hides the node, disables the prompt and `task.delay(RespawnSeconds, restore)`; restore resets `_HP` to 1 (otherwise the node stays dead). The `Depleted` attribute is gone; `_HP` is the depletion authority.
- **Tools.** No tool-type mapping (`toolType` stays nil, `weaponFields` untouched). Bare hands harvest; tools only add their `HarvestBonus`.
- **Client.** `EldoriaHarvest.client.luau` connects a no-op listener to `HarvestResult` (Eldoria shows feedback through `Notify`).
- **Studio-only checks.** Every ResourceNode is wired (`FindFirstChildOfClass("ProximityPrompt", true)` finds direct children only: check nodes whose prompt is nested deeper); exactly one prompt per node and no HP billboard; yields for base, axe (+1), dwarf (+1) and both (+2); inventory panel refreshes once per harvest; hide, respawn and re-harvest work and the node is never destroyed; `SurvivorCoreRemotes.HarvestSwing` is absent at runtime; two nodes in quick succession both pay out; a dead player gets nothing; no client warning about `HarvestResult`.

## Layer 3c: progression and achievements (implemented, static checks and Lune tests only; not run in Studio)
- **What it is.** SurvivorCore `systems/Progression.luau` translates EventBridge events into `(kind, target, amount)` and `systems/Achievements.luau` bumps the counters `"<kind>s_total"` and `"<kind>s_<target>"`, unlocking each def once its threshold is reached. There is no XP or level system anywhere in Eldoria; Progression only produces counters.
- **Counter sources (verified, not duplicated).** `kills_*`: `mob:died` from vendor Mobs (`mobType` = enemy `Template` via `Adapter.mobAttributes`; the killer is `lastDamageBy`, no kill without a player). `crafts_*`: `craft:end` from vendor Crafting (target = output item = product id, amount 1). `gathers_*`: `gather:hit` from vendor Harvesting (target = node `ItemType`, amount = granted yield, so "10 gathered" means ten resources, not ten prompt uses). `uses_*`: Eldoria's `UseItemRequest` handler calls `Port.itemUsed(player, itemId)` only after `removeItem` succeeded (consumables only); it fires `item:use` on Hooks and EventBridge in the vendor shape. `quests_*` is produced since Layer 4B but deliberately not part of the achievement vocabulary.
- **Content and strict validation.** Defs are Eldoria content in `src/shared/Eldoria/AchievementDefs.luau` (12 defs: first kill, 10 goblins, 5 wolves, a young wyvern, 50 kills, first craft, 10 crafts, 5 healing salves, first harvest, 10 resources, 25 wood, first consumable used). The vendor check (`shared/AchievementData.luau` `toDisplay`) only requires a non-empty counter string, so a typo would silently never unlock. Pure `Adapter.toAchievementDefs(defs, Adapter.counterVocabulary(ItemData.Items, ItemData.Recipes, Adapter.ENEMY_TEMPLATES))` rejects unknown fields, invalid or duplicate keys, empty names, counters outside the real vocabulary (`kills_<Template>` for the 14 templates, `crafts_<product>`, `gathers_<Material>`, `uses_<Consumable>`, the four `_total` counters) and thresholds that are not integers >= 1. Any rejected def fails the boot. A static test keeps `Adapter.ENEMY_TEMPLATES` equal to the `Template` names in `EldoriaServer`.
- **Boot.** `EldoriaServer` calls `Port.startProgression(onUnlocked)` after `startHarvesting` (placed after `notify` is defined) and halts with `error()` if it returns false. Order inside: `Config.override("Achievements", { Toasts = false })`, strict validation, `Registries.Achievements.register` (Achievements snapshots the registry at start), `Hooks.on("achievement:unlocked")` bridged to Eldoria's `notify` ("Achievement unlocked: <name>", yellow), `Progression.start()`, `Achievements.start()`. No other vendor system and not the root module. `Achievements.start` eagerly creates `SurvivorCoreRemotes.Notify`; it is never fired (toasts off) and the port destroys it and asserts it absent. The vendor also publishes a read-only `SurvivorCoreAchievementData` StringValue (no remote; Eldoria's client does not read it).
- **State is session-only.** Counters and unlocks live in server memory and replicate as the JSON player attribute `AchievementState` (`{ v = 1, c = { [counter] = n }, u = { [key] = true } }`). Nothing is saved until persistence v2 (#12); a rejoin starts from zero. Counters are per player, not per character, so they keep counting across respawns.
- **Client.** `src/client/EldoriaAchievements.client.luau` toggles a small panel with J, listing each def with progress and unlock state via pure `AchievementDefs.view(defs, decodedState)`; a missing or malformed attribute shows everything locked.
- **Studio-only checks.** Server boots with the progression line printed and no `SurvivorCoreRemotes.Notify`; first kill, first craft and first harvest each unlock once with the Eldoria toast; a goblin kill increments `kills_Goblin` and `kills_total` once (not twice); using a Healing Salve increments `uses_HealingSalve`, and a failed removal does not; harvesting with yield 2 adds 2 to `gathers_total`; the J panel shows the state and updates live; counters keep counting after the player respawns; no extra client-fireable remote exists in `SurvivorCoreRemotes`.

## Layer 4A: central inventory sync (implemented, static checks and Lune tests only; not run in Studio)
- **Why.** SurvivorCore systems that change an inventory by themselves (quest rewards next, later loot bags and trade) bypass Eldoria's per-action syncs (craft, harvest, use, loot, pickups). Their changes must still reach the client inventory and hotbar view. Quests are not implemented by this layer.
- **Seam.** Vendor `systems/Inventory.luau` `fireChanged` calls `Hooks.run("inventory:changed", { player, kind, itemId?, equipSlot? })` for add, remove, use, clear, move, split, equip, unequip and hotbar changes. It is Hooks-only (not on the EventBridge), and `foundation/Hooks.luau` `Hooks.run` starts every listener with `task.spawn`.
- **Boot.** `EldoriaServer` calls `Port.onInventoryChanged(callback)` after `Port.start()` and after `syncInventory` is defined (before `startProgression`). It halts with `error()` if the call returns false. The port registers exactly one `Hooks.on("inventory:changed")` listener and refuses a second registration. It also refuses when `Port.start()` has not run, when the callback is missing, or when registration fails.
- **Flow.** The listener only marks the player dirty. The pure `Adapter.newInventorySync` state machine schedules one `task.defer` flush per player, so a burst of changes is pushed once. The flush skips a player without an inventory in the port (no ledger, or `player.Parent == nil` after leaving). It also skips a projection equal to the last pushed one (`Adapter.projectionEquals`). Eldoria's `syncInventory` records every push with `Port.notePushed`, so the existing explicit craft, harvest and use syncs are not repeated by the deferred flush. The callback sets `inventories[player]` to the projection and calls the existing `syncInventory`. That keeps a single client sync path (`SyncInventory:FireClient` plus the `EldoriaInventoryChanged` persistence snapshot bridge).
- **Replace.** `Port.replace` (session start and the persistence load) wraps its body in `beginReplace` / `endReplace`. Hooks fired during the replace are ignored, and a flush still pending from before the replace does not push. `replaceInventory` keeps its explicit sync. `Port.forget` (on `PlayerRemoving`) drops the dirty mark, the replace flag and the last pushed projection.
- **Tests.** The Lune tests cover equality, coalescing, the unchanged skip, the no-inventory skip, replace suppression and forget, using a fake defer queue. Static guards in `SurvivorCoreGuardCases` check the single subscription, the deferred flush, replace suppression, the cleanup, exactly one `EldoriaServer` callback that reuses `syncInventory`, the `error()` halt, and that the vendor seam is still present.
- **Studio-only checks.** The server prints the Layer 4A line. A craft or harvest fires `SyncInventory` once, not twice. Joining fires no half-state sync during the replace. An inventory change made directly through the vendor API (for example from the command bar via the port) reaches the client within the same frame. Leaving the game raises no errors from a pending flush.

## Layer 4B: quests (implemented, static checks and Lune tests only; not run in Studio)
- **Authority.** Vendor `systems/Quests.luau` tracks accept, progress and completion. Progress comes from the same Progression stream as achievements (gather, craft, kill, use). Eldoria owns the content (`src/shared/Eldoria/QuestDefs.luau`, three starter quests: defeat 3 goblins, gather 10 wood + 5 stone, craft a wooden sword). Eldoria also owns the **reward payout**.
- **Why Eldoria pays rewards.** Vendor `grantRewards` (`Quests.luau:103-111`) re-parks a whole reward line when `Inventory.add` placed it only partially (`Inventory.luau` `addQty` returns false after a partial placement). The parked reward is retried on every `inventory:changed`, so it could be paid twice. Therefore every vendor def is registered with **empty rewards**. The port pays the validated Eldoria rewards on the vendor `quest:completed` hook through `Port.add`. Pure `Adapter.payQuestReward` claims a pure `Adapter.newQuestRewardGuard` **before** granting, so a double hook, a partial placement or an error in `add` can never pay twice. The guard is keyed by `UserId` and never cleared, so a rejoin on the **same** server does not re-pay either. Anything that does not land stays in the port's overflow ledger (existing `Port.add` behaviour). It is never re-granted, and the player gets a red Eldoria notify naming it. A player without a loaded inventory gets nothing (still claimed). The vendor assumptions the payout relies on are pinned in a test: `stack = STACK_LIMIT`, `weight = 0`, one pocket slot per item.
- **Strict validation.** Pure `Adapter.toQuestDefs(defs, items, recipes, templates)` rejects any of the following:
  - unknown fields (also inside objectives and rewards), and invalid or duplicate ids or empty names;
  - **any `requires`**: completing a prerequisite auto-accepts dependents inside `tryFinish` (`Quests.luau:157-162`) while `onProgress` iterates the active table (`:250`), which is an insert during iteration;
  - `turnIn = true` and `autoStart = false`;
  - objective targets that are empty (a vendor blank target matches anything, `:255`), unknown or duplicate (target counters must come from `Adapter.counterVocabulary`), and objective counts outside 1..1000 (at most 5 objectives);
  - reward items that are not registered `ItemData` items, duplicate reward items, and reward counts outside 1..10 (`Adapter.QUEST_REWARD_MAX_COUNT`; at most 3 rewards).

  It emits `autoStart = true` and `turnIn = false`. Any rejection fails the boot.
- **Boot.** `EldoriaServer` calls `Port.startQuests(onRewarded)` after `startProgression` and halts with `error()` if it returns false. It refuses unless progression is started and the Layer 4A sync is registered (rewards reach the client only through that sync). Order inside:
  1. `require(shared.QuestsConfig)` (defines the section; `foundation/Config.luau:42` asserts it before an override).
  2. `Config.override("Quests", { Toasts = false })`.
  3. Strict validation, then `Registries.Quests.register`.
  4. The `quest:completed` reward hook.
  5. `Quests.start()`.
  6. Destroy and assert absent `QuestAccept`, `QuestTurnIn` and `Notify` (`Adapter.DISABLED_QUEST_REMOTES`). The vendor file has 4 `Remotes.event(` calls, pinned in a test.

  The quest-giver component and `root.components` are never loaded, because no quest NPCs exist. The port re-emits no quest event. The vendor publishes a read-only `SurvivorCoreQuestData` StringValue.
- **Counters.** `quest:completed` now feeds `quests_total` / `quests_<id>` via vendor Progression. These counters are deliberately not in `counterVocabulary` (no achievement uses them). The achievement test keeps them rejected.
- **Client.** `src/client/EldoriaQuests.client.luau` toggles a read-only panel with **L** (J is achievements). It reads the `QuestLog` attribute (`{ v = 1, active = { [id] = { p = {...} } }, ready, done }`, vendor `QuestData.LOG_ATTR`) through pure `QuestDefs.view`. A missing or malformed attribute shows every quest as not started. No remotes.
- **#12 gate.** Quest state is session-only and saves are off. A rejoin on **another** server restarts every quest and **pays its reward again**. Persistence v2 (#12) must persist completed quest ids (or the reward guard) before release.
- **Studio-only checks.**
  - The server prints the Layer 4B line, and `SurvivorCoreRemotes` has no `QuestAccept`, `QuestTurnIn` or `Notify`.
  - All three quests auto-start on join (`QuestLog` attribute).
  - 3 goblin kills complete Goblin Trouble once, with 2 Healing Salves added, the inventory panel refreshed via the 4A sync, and one yellow notify.
  - The gather quest counts yield, not prompt uses.
  - Crafting a Wooden Sword completes First Blade.
  - Rejoining the same server shows "already rewarded" and pays nothing.
  - The L panel updates live, and quests_* does not break achievements.

## Layer 5A: survival stats, non-lethal (implemented, static checks and Lune tests only; not run in Studio)
- **Mode gate (owner decision 2026-12-21, ADR 0020).** Hunger and Thirst are OFF in normal mode and belong to a later Hardcore mode. The code, SurvivalDefs and the food items are kept. `Port.startSurvival` still runs (it registers Energy, which `startMovement` needs) but registers Hunger/Thirst only when `GameMode.rules(GameMode.CURRENT).survival` is true; `survivalItem`/`restoreSurvival` are inert otherwise, the HUD bars, sheet rows and starter-chest food are absent. The text below describes the hardcore behaviour.
- **Owner decision (2026-12-20, "start gently").** Hunger and thirst drop slowly and never kill. They only slow health regeneration. No death from hunger or thirst.
- **Vendor or own model.** The vendor stat system `systems/SurvivalStats.luau` is used. It runs with any registered stats (it iterates `StatConfig.resolve()` over `Registries.Stats`), ticks each stat by its signed `ratePerSecond` at 10 Hz, and clamps to `0..max`. It stores each stat as a player attribute named after the stat. It creates no remote, writes no Humanoid property, and does not boot Movement. Its HUD install is a no-op because no `Templates` are mapped. So no pure Eldoria drain model is needed.
- **Only Hunger and Thirst.** The vendor roster module (`stats/StatDefs`, seven stats) is never required (only the never-required root `init.luau` loads it). Eldoria defs live in `Adapter.SURVIVAL_STATS`. Pure `Adapter.toSurvivalStatDefs` rejects any of the following: a non-list, unknown fields, any stat other than Hunger/Thirst, duplicates, a missing stat, `minutesToEmpty` outside 15..1440, and `warnAt` outside 0..100. Any rejection fails the boot.
- **Semantics and rates.** Eldoria uses resource semantics: 100 = fed or hydrated, falling toward 0 (`dangerHigh = false`). The vendor default instead rises toward 100. Hunger empties in 60 min (`ratePerSecond = -100/3600 ≈ -0.0278`). Thirst empties in 45 min (`-100/2700 ≈ -0.0370`). The value floors at 0 because of the vendor clamp.
- **Boot.** `Port.startSurvival()` runs after `startQuests`, and `EldoriaServer` halts with `error()` if it returns false. It refuses unless quests have started. Order inside:
  1. Strict validation.
  2. Assert that the Stats registry is empty and that no `SurvivalStats` section or `Templates` exists.
  3. `Config.defineSection("SurvivalStats", {})` + `Config.override("SurvivalStats", section)` (the slow drain).
  4. `Registries.Stats.register` for the two defs, then assert that only these two are registered.
  5. `SurvivalStats.start()`.
  6. Any new client-fireable remote in `SurvivorCoreRemotes` is destroyed and asserted absent (none expected).
  7. `resetPlayer` on every `CharacterAdded`.
- **Not booted.** Vendor `SurvivalConsequences` is never booted. It drains Health and kills at Blood <= 0 with no config key. A static guard forbids every reference to it, `ConsequenceConfig` and `root.stats.` in `src`. The former Movement ban was replaced in Layer 6 by precise guards.
- **Regeneration is Eldoria-owned.** The vendor has no health regen. `src/server/EldoriaRegen.server.luau` disables and destroys the default character `Health` script on every spawn, including one inserted later via `ChildAdded`. Once per second it sets `Humanoid.Health = Adapter.regenStep(Health, MaxHealth, dt, Adapter.regenFactor(Hunger, Thirst))`.
  - The base rate is 1% of MaxHealth per second (the Roblox default).
  - `regenFactor` is 1.0 while both needs are >= 50, and falls linearly with the mean shortfall to 0.25 when both are 0. It is always within [0.25, 1], never 0 and never negative. Missing attributes count as fed.
  - `regenStep` never heals the dead, never exceeds or lowers MaxHealth, and caps a step at 5 s.
  - It never writes MaxHealth (the race system owns it, `EldoriaRaceSystem` `applyRace`). Dead humanoids are skipped. Connections are dropped on leave.
- **Respawn and saves.** Both stats reset to 100 on every spawn: a fresh body starts fed. Values are session-only, and saves are OFF until persistence v2 (#12).
- **HUD.** `src/client/EldoriaSurvival.client.luau` is read-only, with two 180x16 bars at the bottom left, just above the Inventory/Crafting buttons. It reads the `Hunger` / `Thirst` attributes through `Adapter.survivalFraction`. A missing attribute shows a grey bar with "--", and the bar turns red at or below `warnAt` (25). It uses no remotes.
- **Owner layer caveat.** A Studio-authored `ReplicatedStorage.SurvivalStatsConfig` would still retune the rates (vendor highest-priority layer). Values stay clamped and nothing kills.
- **Next: 5B.** Food and water items and consumption via `UseItemRequest` (raising Hunger/Thirst): see Layer 5B. The #12 gate applies.
- **Studio-only checks.**
  - The server prints the Layer 5A line, and `SurvivorCoreRemotes` gains no remote.
  - The Hunger/Thirst attributes start at 100 and fall at the documented rate.
  - They reset to 100 after death.
  - At 0 the player does not die and still regenerates (slower).
  - No default `Health` script remains in the character, and regen stops while dead.
  - Race MaxHealth and WalkSpeed are unchanged.
  - The HUD position does not overlap the hotbar on small or touch screens.

## Layer 5B: food and water, non-lethal (implemented, static checks and Lune tests only; not run in Studio)
- **Owner decision unchanged.** Hunger and thirst never kill. Food and water only bring regeneration back to full speed.
- **Items.** Three placeholder Consumables in `ItemData` with the Healing Salve shape and `HealAmount = 1`: Water Flask, Bread, Wildberries. No recipes. Their Hunger/Thirst amounts live in `src/shared/Eldoria/SurvivalDefs.luau` (`WaterFlask` thirst 35, `Bread` hunger 30, `Wildberries` hunger 10 + thirst 5; an omitted field counts as 0).
- **Strict validation.** Pure `Adapter.toSurvivalItemDefs(SurvivalDefs.Defs, ItemData.Items)` rejects any of the following: a non-table, a list or an empty table; ids that are invalid, unknown or not ItemData Consumables; ids that collide case-insensitively; unknown fields; amounts that are not finite numbers within 0..100; and defs without any amount > 0. It returns fresh copies and does not mutate the input. `Port.startSurvival` runs it right after the stat validation, and any rejection fails the boot (`EldoriaServer` halts with `error()`).
- **Single stat writer.** `Port.restoreSurvival(player, hunger, thirst)` is the only caller of the vendor one-time delta function (`systems/SurvivalStats.luau`). That function clamps to `0..max`, so a stat cannot exceed 100. The vendor module is kept as a module-level upvalue assigned in `startSurvival` and is not required a second time. `restoreSurvival` returns false before survival has started. It applies only Hunger/Thirst with finite deltas > 0 (pure `Adapter.survivalDeltas`, zeros skipped), each inside `pcall`. `Port.survivalItem(itemId)` returns a copy of the validated amounts, or nil.
- **UseItemRequest order.** The steps run in this order:
  1. Item and inventory checks.
  2. The living-humanoid check. It runs before removal, because `CharacterAdded` resets both stats to full, so using an item while dead would waste it.
  3. The no-effect refusal.
  4. `removeItem`.
  5. Inside the successful branch only: the single `Port.itemUsed` call site, then the heal, then `restoreSurvival` for survival items.

  Before 5B the heal ran before the removal. A failed removal now has no effect at all.
- **No-effect refusal.** The client fires `UseItemRequest` on every inventory slot click, also when the player only wants to inspect an item. Hunger drains at 10 Hz, so `value < max` is true about 0.1 s after spawn. Pure `Adapter.wouldHaveEffect(item, survivalDef, stats, health, maxHealth)` therefore accepts a survival item only in two cases:
  - A stat it restores misses at least one whole point after the HUD rounding (`Adapter.survivalMissingPoints`, the same `math.floor(fraction * 100 + 0.5)` as `EldoriaSurvival.client.luau`). A missing, NaN or non-number attribute counts as full.
  - Its `HealAmount` is above 1 and at least one whole health point is missing.

  `HealAmount = 1` never counts. Pure healing consumables keep their existing behaviour. On refusal nothing is removed, healed or restored, no use is counted, and the player gets a short yellow notify ("You are not hungry or thirsty.").
- **Source.** The only source is the Eldoria starter chest in `EldoriaServer` (2 Water Flasks, 2 Bread, 3 Wildberries via `chestOpened` / `addItem`). The items are not in `STARTER_TOOLS`, not in the session default inventory, and not in the foreign `EldoriaLootChests`. The chest exists only in the Studio world (`workspace.GreenvalePOIs.HomeBase.StashChest`). Without it the block returns silently and the items cannot be obtained. `chestOpened` is cleared on leave, so a rejoin grants the items again. **Whether the items can be obtained is unverified in Studio.**
- **HUD max.** The vendor stat system publishes only the value attribute and no max attribute. The HUD therefore keeps dividing by `Adapter.SURVIVAL_MAX`, which equals the registered max.
- **Tests.** `tests/shared/SurvivalItemCases.luau` covers the validation, the deltas, the rounding boundaries (99.4 / 99.6 / 100), the refusal predicate, and the rule that a refused use removes nothing. Static guards in `SurvivorCoreGuardCases` check:
  - The vendor delta function is used exactly once in `src`, only inside `restoreSurvival` (case-insensitive).
  - The order living check < refusal < removal < `itemUsed` < heal < restore, with one heal and one `itemUsed` call site.
  - `restoreSurvival` has a single caller.
  - The items come from the chest only.
  - The vendor `adjust` signature and clamp are pinned.
- **#12 gate.** Stats and inventories are session-only and saves are OFF. A rejoin refills the chest grant, which is acceptable only while saves are off. Persistence v2 must decide whether the starter chest is once per profile.
- **Known limits.** These are placeholder items with no meshes, icons or tool models. There is no eating animation or sound. Clicking a survival item at full shows the refusal notify (inspect and use share one click). A Studio-authored `SurvivalStatsConfig` could still retune the max. In that case the HUD and refusal rounding assume 100.
- **Studio-only checks.**
  - The server boots with the Layer 5A line and no SurvivalDefs rejection.
  - The chest grants the three items once per session.
  - Clicking Water Flask right after spawn refuses and keeps the item.
  - After Thirst drops below 99.5, using a flask removes one, raises Thirst by 35 (capped at 100) and increments `uses_WaterFlask` once.
  - Using an item while dead does nothing.
  - Healing Salve still heals as before.

## Layer 6: sprint movement and Energy (implemented, static checks and Lune tests only; not run in Studio)
- **Owner decisions (2026-12-20).** Vendor Movement is booted with a small vendor change, so the race WalkSpeed (for example Elf +25 %) survives. Later the same day the owner unfroze the code: it is Eldoria's own and may be changed, refactored and improved (ADR 0017). The 1/1 numstat and hash-manifest requirement was dropped; a behavioural guard on Movement replaces it.
- **Vendor change (PATCHES.md entry 1).** `systems/Movement.luau` gets a local helper `desiredWalkSpeed(humanoid, speed)` = `speed * (tonumber(humanoid:GetAttribute("EldoriaSpeedMult")) or 1)`. `setWalkSpeed` (tracking, guard and write) and the `setupCharacter` spawn write all use that scaled value. An earlier version patched only the write and left the spawn write raw, which lost the race speed after respawn (acceptance finding): with the race system's handler running first, the unscaled guard (16 == 16) never rewrote. `git diff --numstat 2e34bfd -- vendor` reports the exact size (Movement.luau plus the docs).
- **Energy (critical).** Vendor Movement reads the stat `Energy` every tick. An unregistered stat reads 0, which forces `ExhaustedSpeed` and JumpPower 0.
  - `Port.startSurvival` therefore also registers Energy: max 100, start 100, `ratePerSecond` 0, so it never drains passively. Energy comes from the strict `Adapter.toMovementStatDefs` and its own allowlist `Adapter.MOVEMENT_STAT_NAMES`, disjoint from `SURVIVAL_STAT_NAMES`.
  - Registration happens before `SurvivalStats.start()`, because the vendor resolves the roster only there.
  - The 5A guard now asserts exactly Hunger + Thirst + Energy. `restoreSurvival` stays Hunger/Thirst only.
  - Energy resets to 100 on every spawn (vendor `resetPlayer`). Sprinting drains it, and the vendor regen refills it after 0.75 s standing still. It never kills and has no effect besides gating sprint. It is session-only.
- **Config (`Adapter.MOVEMENT_CONFIG`, strictly validated by `Adapter.validateMovementConfig`).** These values are conservative so the current feel stays. The owner may tune them within the validated bounds.

  | Setting | Eldoria value | Vendor default | Reason |
  |---|---|---|---|
  | WalkSpeed | 16 | 16 | Same as the race system base |
  | SprintSpeed | 24 | 24 | 1.5x walk |
  | ExhaustedSpeed | 16 | 6 | Running out only stops sprinting |
  | JumpPower | 50 | 80 | Roblox default; the vendor forces `UseJumpPower = true` |
  | JumpCost / MinToJump | 0 / 0 | 10 / 10 | Jumps stay free and are never gated |
  | SprintDrainPerSecond | 16 | 16 | About 6 s of sprint from full |
  | RegenPerSecond | 14 | 14 | Vendor value |
  | RegenDelaySeconds | 0.75 | 0.75 | Vendor value |

- **Race speed.** `Port.startMovement` sets the Humanoid attribute `EldoriaSpeedMult` to `Adapter.raceSpeedFactor(RaceData.Get(character.RaceId))`. The factor is finite, clamped to 0.5..1.5, and defaults to 1. It is set on every `CharacterAdded` and on every change of the character's `RaceId` attribute. The race system is unchanged. Whatever order the handlers run in, and also if the factor arrives after the vendor spawn write, the vendor tick compares against `base * factor` and rewrites a raw or lower WalkSpeed on its next 0.1 s tick. The race system still writes `16 * WalkSpeedMult` itself, which is the same value. That attribute is the port's only Humanoid write: no WalkSpeed, JumpPower, HipHeight, AutoRotate, MaxHealth or Health writes.
- **Boot.** `Port.startMovement()` runs after `startSurvival`, and `EldoriaServer` halts with `error()` on false. Order inside:
  1. Strict config validation.
  2. Assert that Energy resolves with max 100.
  3. `require(shared.MovementConfig)` + `Config.override("Movement", ...)`.
  4. `Movement.start()`.
  5. Every new client-fireable remote except `Adapter.MOVEMENT_REMOTES = { "SprintIntent" }` is destroyed and asserted absent. `SprintIntent` is asserted present. It accepts a boolean only (vendor Movement.luau:199-208), and the client sends no speed.
  6. The race factor watchers.
- **Client.** `src/client/EldoriaSprint.client.luau` handles the sprint input. Holding LeftShift or gamepad ButtonL3 fires `SurvivorCoreRemotes.SprintIntent` with `true` or `false`, only on change. Releasing the key or losing window focus sends `false`. Touch has no sprint button yet.
  - It also draws a read-only 180x12 "Stamina" bar from the `Energy` attribute, 4 px above the Hunger/Thirst bars (bottom left, bottom offset 98). The bar turns red at 20 % or below.
  - The vendor client scripts (`MovementFeedback` etc.) are not used.
- **Known semantics.** Vendor `regenBlocked` treats Hunger/Thirst at max as "starving" (vendor semantics are inverted from Eldoria's 100 = fed). Eldoria's drain is always strictly negative (at most 24 h to empty), so a stat sits at max for at most one 0.1 s tick after spawn or eating. Energy regen is blocked only in that tick. Energy regenerates only while the player stands still (vendor rule). LeftShift is also Roblox's Shift Lock key, so it can clash: a player who enables Shift Lock toggles it with the same key while sprinting. Gamepad ButtonL3 is unaffected; a rebind is a later owner decision.
- **Tests.** `tests/shared/MovementCases.luau` covers the factor clamp, every RaceData `WalkSpeedMult` being reproduced unclamped, the Energy def validation and the config validation. `SurvivorCoreGuardCases` checks:
  - The Movement change is in place (the former PATCHES.md record was removed in S2).
  - Movement is required exactly once, only in `startMovement`.
  - Energy is registered before `stats.start()`, and `restoreSurvival` cannot touch Energy.
  - The order validate < Energy check < override < start < remote sweep.
  - The SprintIntent-only allowlist, and that SprintIntent is never destroyed.
  - The factor attribute is the only Humanoid write.
  - The boot order with `error()`, and the client sends only a boolean.
- **#12 gate.** Not needed: nothing is persisted.
- **Studio-only checks.**
  - The Layer 6 boot line appears, and `SurvivorCoreRemotes` holds `SprintIntent` and no other Movement remote.
  - Elf walks at 20 and sprints at 30, Dwarf at 14.4 / 21.6, Human and Orc at 16 / 24.
  - Energy drains while sprinting and moving, regenerates while standing, and resets on respawn.
  - At 0 Energy the player can still walk at full race speed and jump.
  - Jump height matches the previous feel (JumpPower 50 vs the place's StarterPlayer setting).
  - The stamina bar does not overlap the Hunger/Thirst bars or the hotbar.

## Layer 7a: pure death drop and bag position (implemented, Lune tests only; not run in Studio)
- **Scope.** Only pure logic in `src/shared/Eldoria/SurvivorCoreAdapter.luau`. No Port wiring, no Roblox services, no vendor LootBags edit, no server change. Bags are session-only (no persistence).
- **`Adapter.deathDrop(projection, starterTools)`** returns `{ drop, keep, totalDropped }` from the live projection (itemId -> count). Everything drops, except `keep = min(held, 1)` of each starter tool (list such as `Adapter.STARTER_TOOLS`, or a set). For every item `drop + keep == held`. Counts are floored, and non-finite, non-number or <= 0 counts are ignored. Nothing is mutated. An empty drop (`totalDropped == 0`) means the caller creates NO bag.
- **`Adapter.bagPosition(deathPosition, groundHitPosition, spawnPosition, fallenPartsDestroyHeight)`** takes `{x,y,z}` tables and returns `{x,y,z,usedFallback}` or nil. A finite ground hit not below the destroy height gives hit + 0.5 studs up. A miss, nil, NaN, a hit below the destroy height, or a death position that is non-finite or below the destroy height falls back to spawn + 0.5 with `usedFallback = true`. An invalid spawn returns nil. Void deaths never produce a bag under the map.
- **Tests.** Cases named `Layer 7a: ...` in `tests/shared/SurvivorCoreAdapterCases.luau`, including a seeded 200-case conservation property test.
- **Open work, plan-check corrections for L7b/L7c.**
  - (a) **Done in L7b-1:** `Port.addUpTo` exists, a wrapper over `Inventory.addUpTo` without overflow ledger. (Original note: it did not exist at EldoriaSurvivorCorePort.luau ~1058-1072.)
  - (b) The Died handler in EldoriaServer.server.luau (~583) handles ENEMIES only, nothing handles player death: the hook lives in the adapted vendor LootBags booted via `Port.startLootBags(callbacks)`. **Superseded by ADR 0021 (L7b-1): Eldoria-owned ground bags (`GroundBagCore`), not the adapted vendor LootBags; the hook is the L7b-2 server module.**
  - (c) The starter kit is NOT topped up on respawn (granted once per session ~942-963), so the keep rule must be exactly `min(held, 1)` of each starter tool and the death-drop must leave the player able to fight.
  - (d) Build `deathDrop` from the live `Port.projection(player)`, remove only through `Port.remove` (not `removeItem`, which syncs once per item), and leave the single push to the 4A deferred flush with a guard.
  - (e) **Reversed (ADR 0021):** vendor LootBags is not adapted and stays never booted (the guard at tests/shared/SurvivorCoreGuardCases.luau stays). Its former cut list is moot.
  - (f) Void death bag position is now solved by `Adapter.bagPosition`.
  - (g) **Updated:** moot, vendor LootBags and its `Progression.map('player:died')` are not used; any death counter is decided in L7b-2.
  - (h) Studio evidence required before L7b reaches main: smoke test of layers 3-6 including respawn. L7 minimum evidence: exact drop counts, 1 starter tool of each kept, exactly one SyncInventory, a second player picks up into a full inventory and the remainder stays in the bag, the bag despawns, no new remotes. The bag is an Eldoria ground bag; no vendor LootBags involved.
- **L7b-1 status (implemented, Lune tests only; not run in Studio).** `src/shared/Eldoria/GroundBagCore.luau` (pure: normalize, merge, applyPickup, planEviction, isExpired, ttlFor, buildDeathBasket, drainWithRemove), `Port.addUpTo` and `Port.drainForDeath`, tests in `tests/shared/GroundBagCoreCases.luau`, ADR 0021. Nothing is spawned, no death hook, no prompt, no UI, no new remote. Next: L7b-2 server module and death hook, G2b, spill wiring, G3 drop op, G4 UI.
- **L7b-2 status (implemented, Lune tests only; not run in Studio).** `src/server/GroundBagService.luau` (injected effects, spawnBag kinds death/drop/spill, onDeath with rollback, pickupOne, pickupAll only into an empty inventory, trigger, TTL/eviction/shutdown), the death hook and the single bag ProximityPrompt in EldoriaServer, tests in `tests/shared/GroundBagServiceCases.luau` (including a seeded conservation property). No new remote, no enemy wiring (after G2b), no UI (G4). Studio evidence still required (item h).

## Layer 2b: remaining systems
- Movement: done in Layer 6 (race WalkSpeed preserved through the recorded vendor change).
- Loot bags, trade, stats and UI (quests: see Layer 4B).
- Race selection and the world stay Eldoria's.

## Other constraints
- Remotes: SurvivorCore `shared/Remotes.luau` uses its own `SurvivorCoreRemotes` folder, so it does not collide with the Studio-authored Eldoria Remotes folder (static reading, unverified at runtime).
- Template models listed under `Templates` in the upstream `default.project.json` (deleted in S2, still in git history) need Studio to be placed. They are not mapped in Layer 1.
- Adaptations live in adapter layers or directly in `src/shared/SurvivorCore`; the code is Eldoria's own since 2026-12-20 (ADR 0017).

## Not executed
T02 (Studio playtest of the pinned demo) is not executed. T04 (adapter spike) exists only as the pure adapter plus Lune tests and has not run in the engine. The owner playtested and accepted the former flag-ON state; the flag removal itself has not run in Studio.

**Open gates (not yet verified).** (1) Saves are OFF: nothing is saved in any session until persistence v2 (#12); do not release. (2) SurvivorCore's own inventory remotes (vendor `systems/Inventory.luau:906-936`) are destroyed after `Inventory.start()` (package A); that this holds at runtime is not yet verified in Studio. (3) A Studio place must be Rojo-synced: a stale `SurvivorCoreConfig` ModuleScript left in Studio is unused, and a missing `ReplicatedStorage.SurvivorCore` mapping now halts the server via `error()`.

## Adoption S1

Adoption S1: code moved to `src/shared/SurvivorCore` (git mv, history preserved), no behaviour change. The Roblox instance path stays `ReplicatedStorage.SurvivorCore`. The moved folder stays excluded from stylua and selene until slice S3; non-source upstream files remained in `vendor/SurvivorCore` until slice S2.

## Adoption S2

Adoption S2: licence handling, `vendor/` removal, test framing, no behaviour change. The full MIT text and copyright line are the header comment of `src/shared/SurvivorCore/init.luau` (the published place ships it to clients), also in `LICENSES/SurvivorCore-MIT.txt` and `THIRD-PARTY-NOTICES.md`; a guard case and `scripts/validate-source-inventory.luau` check them. The `vendor/` folder (README, CHANGELOG, VENDORED.md, PATCHES.md, upstream docs, `assets/` models incl. `SurvivalHud.model.json`, upstream project file) was deleted with `git rm`; it remains in history. `tests/shared/VendorSurvivorCoreCases.luau` became `tests/shared/SurvivorCoreGuardCases.luau`; only the pin, file-count, `vendor/` and PATCHES.md/VENDORED.md assertions were dropped (see [ADR 0017](../adr/0017-survivorcore-adopted-as-eldoria-code.md)). The stylua/selene exclusion of `src/shared/SurvivorCore` stays until slice S3.
- **G2b-1 status (seam only, implemented, Lune tests only; not run in Studio).** `src/shared/Eldoria/InventoryGate.luau` (pure per-player GridOwner states: plan, commit, fitCount, reset, rebuild, snapshot/restore, checkInvariant), `Inventory.setCapacityGate(gate)` in the vendor `systems/Inventory.luau` (nil = no gate; with a gate addQty/removeQty plan the whole amount first and restore the slots on any failure; clearAll resets the grid; addUpTo asks `fitCount` once; equip, unequip and restoreEquip fail closed). `addQty` is now all-or-nothing in the no-gate path too (a refused add no longer leaves partially written slots). Tests: `tests/shared/InventoryGateCases.luau` (real vendor module under a fake environment, seeded property test). NOT wired: nothing installs the gate, no call site changed, no new remote. Next: G2b-2 (Port wiring, gate guard changes deliberately), G2b-3 (ADR, UI refusal message).
