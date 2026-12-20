# SurvivorCore migration plan

Owner decision (2026-12-20): migrate all SurvivorCore features into Eldoria; copying the code and adapting it is wanted ([ADR 0004](../adr/0004-survivorcore-evaluation.md)). Pin `a0133473e3ce93fc805c9faf872cb750df1e11f5`, MIT. Layer 0 is done. Layers 1 and 2a are implemented. After the accepted playtest, the owner decided (2026-12-20) to drop the feature flags `ENABLE_SURVIVORCORE_INVENTORY` and `ENABLE_SURVIVORCORE_COMBAT`: SurvivorCore Inventory + Mobs + Combat are the permanent path, the flag-off Eldoria code (table inventory, own melee handler, own enemy AI) and `SurvivorCoreConfig.luau` are deleted. Reverting is possible only via git. **Saves are OFF** (persistence is read-only) until persistence v2 (#12); the build must not be released before that. The flag removal itself has not run in Studio yet. No GitHub issue criteria are ticked by this plan.

## Layer 0: vendor unbooted (done, static checks only)
Upstream is copied byte-identically to `vendor/SurvivorCore/` (see its `VENDORED.md`) and excluded from stylua and selene. A Luau compile (parse) check and a Lune guard test cover it. Layer 1 replaced the "not mapped" guard (see below).

## Layer 1: inventory port (implemented, permanent; playtested with the former flag ON, flag removal not yet run in Studio)
Owner decision (2026-12-20): SurvivorCore inventory is the only inventory authority. There is no switch and no table-inventory fallback.

**Failure policy.** If `Port.start()` returns false, `EldoriaServer` calls `error()` and the server script stops (no fallback).

**Boot.** There is no separate boot Script, so nothing races `EldoriaServer.server.luau`. `EldoriaServer` requires the ModuleScript `src/server/EldoriaSurvivorCorePort.luau` unconditionally and calls `Port.start()`. The root `SurvivorCore.start()` (`init.luau:113`) is never called and the root module is never required, because it would boot Movement (overwrites race WalkSpeed), LootBags (clears inventory on death, `systems/LootBags.luau:194`), Consequences and Combat. The port boots only the Inventory system through its own entry points:
1. `require(shared.InventoryConfig)` defines the "Inventory" section (`shared/InventoryConfig.luau:39`).
2. `Config.override("Inventory", ...)` (`foundation/Config.luau:41`) sets `BasePocketSlots` = number of ItemData items and `BasePocketWeight` = 1e12.
3. `Registries.Items.register(def)` (`registries/init.luau:13`, `foundation/Registry.luau:29`) for each ItemData item.
4. `Inventory.start()` (`systems/Inventory.luau:939`). The module also requires `systems/SurvivalStats` (`:33`), which is inert until its own `start()` and is not started.
Not applied: `EngineConfig.apply()` and `SurvivorCoreContent` folders (root `start()` only). SurvivorCore creates its own `ReplicatedStorage.SurvivorCoreRemotes` folder (`shared/Remotes.luau:20`) and `SurvivorCoreItemData` value (`shared/ItemData.luau:26`). The Studio-authored Eldoria Remotes folder is not touched.

**Mapping.** `default.project.json` maps only `vendor/SurvivorCore/src` as `ReplicatedStorage.SurvivorCore` (upstream `script.Parent` require paths keep working). `globIgnorePaths` excludes `src/client` and `systems/ToolEquip.luau`. No Templates or `assets/` are mapped. Only the root `init.luau` references those excluded modules, and the port never requires it. Upstream files are unmodified, and `PATCHES.md` records no patches. A Lune inspection of the built `builds/code-snapshot.rbxl` confirmed: 46 ModuleScripts plus 4 Folders under SurvivorCore, no `client`, no `ToolEquip`, no `Templates`.

**Adapter.** `src/shared/Eldoria/SurvivorCoreAdapter.luau` is pure and has no services:
- ItemData -> SC defs: the name is taken from ItemData, `stack` = 2147483647, `weight` = 0, no category and no onConsume (so no auto-hotbar pin). ItemData stays the item-definition source.
- v1 blob -> slot snapshot -> v1 projection: one slot per distinct item, an overflow ledger (`no-capacity`), and a quarantine ledger with ideas from InventorySchema (unknown or invalid ids and counts, invalid EquippedTools entries). `EquippedTools` is passed through. GridInventory is not used.
- Unlike InventorySchema v2, Layer 1 does not clamp starter-kit tools, so the projection reproduces v1 counts exactly.
- `canResumeV1Writes(blobBefore, projection)` is pure and fails closed.

**Runtime projection.** `EldoriaServer` `addItem`/`removeItem` delegate to the port, and `inventories[player]` becomes `Port.projection(player)`. Session defaults and the `EldoriaSetInventory` load bridge hydrate through `Port.replace`, which runs `clearAll` and then `Inventory.add`. A partial placement (`systems/Inventory.luau:177-225`) is measured through `getQty` and recorded in the overflow ledger (`sc-rejected`). Nothing is dropped silently. The ledgers are session-only, and `canResumeV1Writes` is only logged as a diagnostic. The client panel, the interim hotbar (`EldoriaHotbar.*`, via `EldoriaGetInventory`/`EldoriaInventoryChanged`) and `makeToolInstance` keep working on the projection unchanged. Race selection is untouched. `QuickSelect`, `GridInventory` and `InventorySchema` are unchanged. Their replacement by SurvivorCore hotbar or ToolEquip is a later slice.

**Persistence (read-only, saves OFF until #12).** `EldoriaPersistence` has no write path at all: no save on leave, no autosave, no shutdown save. It still reads `EldoriaPlayerData_v1` (key and schema unchanged), sets `HasSavedRace` (used by `EldoriaRaceUI.client.luau`) and applies saved data through the bridges. Before the first player is loaded it waits, bounded to 10 s each, for `EldoriaSetInventory`, `EldoriaEquipTool` and `EldoriaSetRace` (otherwise `HasSavedRace` could be true while no race is applied and the starter kit never fires). The build must not be released before persistence v2 (#12).

**Guards.** `tests/shared/VendorSurvivorCoreCases.luau` and `scripts/validate-source-inventory.luau` assert:
- only `vendor/SurvivorCore/src` is mapped, with client and ToolEquip ignored and no Templates;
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
- Loot/XP: Eldoria's `Died` handler, guarded to run once. SurvivorCore's `onDied` only fires its hooks and destroys the corpse after 5 s (Eldoria already destroys after 3 s).

**Unverified (Studio playtest needed).** The former flag-ON state was playtested and accepted; the flag removal has not run. Still open from the original list: `Mobs.adopt` on every creature template (needs Humanoid + PrimaryPart/HumanoidRootPart), the SurvivorCore FSM moving the templates (line-of-sight raycasts, leash, wander), mob attack damage on players, remote replication timing for the client script, Tool `Activated` on the client with the interim hotbar, `DamageMult` application, loot attribution, and the respawn loop with SurvivorCore's corpse cleanup. SurvivorCore melee picks the single nearest target within range and line of sight, with no facing cone (Eldoria hit every enemy within 9 studs in a 0.25-dot cone); this is a deliberate behaviour change and not yet playtested.

## Layer 2b: remaining systems
- Movement: race WalkSpeed versus the overwrite in `Movement.luau` must be reconciled.
- Crafting, harvesting, loot bags, quests, trade, stats, achievements and UI.
- Race selection and the world stay Eldoria's.

## Other constraints
- Remotes: SurvivorCore `shared/Remotes.luau` uses its own `SurvivorCoreRemotes` folder, so it does not collide with the Studio-authored Eldoria Remotes folder (static reading, unverified at runtime).
- Template models listed under `Templates` in the vendored `default.project.json` (`assets/`) need Studio to be placed. They are not mapped in Layer 1.
- Adaptations live outside `vendor/` or are recorded in `vendor/SurvivorCore/PATCHES.md`.

## Not executed
T02 (Studio playtest of the pinned demo) is not executed. T04 (adapter spike) exists only as the pure adapter plus Lune tests and has not run in the engine. The owner playtested and accepted the former flag-ON state; the flag removal itself has not run in Studio.

**Open gates (not yet verified).** (1) Saves are OFF: nothing is saved in any session until persistence v2 (#12); do not release. (2) SurvivorCore's own inventory remotes (vendor `systems/Inventory.luau:906-911`) stay wired; a client-fired `InventorySplitStack` can use up free slots, and later grants land in the in-memory overflow ledger, which is lost when the player leaves. Review these remotes before any non-disposable use. (3) A Studio place must be Rojo-synced: a stale `SurvivorCoreConfig` ModuleScript left in Studio is unused, and a missing `ReplicatedStorage.SurvivorCore` mapping now halts the server via `error()`.
