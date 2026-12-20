# SurvivorCore combat slice evaluation (#40)

Status: static source review plus a pure-Luau prototype. Upstream: [TemujinCalidius/SurvivorCore](https://github.com/TemujinCalidius/SurvivorCore), MIT (`LICENSE`, (c) 2026 Samuel Lison), v0.10.0 pre-release, pin `a0133473e3ce93fc805c9faf872cb750df1e11f5` (verified with `git rev-parse HEAD` in `.evaluation/SurvivorCore`, ignored by Git). Paths below are upstream files at that pin. Focus: melee swing, weapons/equipment, quick action weapon selection (hotbar), inventory, character selection. No decision is made here; see [ADR 0016](../adr/0016-survivorcore-evaluation.md).

## Evidence classes
- **Source-confirmed**: read in the pinned tree. Not executed.
- **Executed**: nothing from SurvivorCore was executed. The only executed code is Eldoria's own Lune suite, including the prototype quick-select tests (they test our prototype, not SurvivorCore). The Studio playtest (T02) was NOT done. The upstream CI build ([run 50600016874](https://github.com/RobWin/eldoria/actions/runs/50600016874)) compiles the demo only.

## Source-confirmed findings
| Area | Finding | Upstream evidence |
| --- | --- | --- |
| Dependencies | No runtime package dependencies found; `wally.toml` exists for publishing; toolchain rojo 7.7.0, stylua 2.5.2, selene 0.31.0, luau-lsp 1.68.1 (Eldoria pins 7.8.1/2.7.0/0.32.0/1.70.1) | `rokit.toml`, `wally.toml` |
| Tests | No unit/integration test directory or runner in the tracked files. CI is stylua, selene, luau-lsp analyze, Rojo build only | `.github/workflows/ci.yml:23-55`; `git ls-files` has no tests/spec; only manual demo scaffolding `demo/server/*TestStation.server.luau` |
| Melee | Server-authoritative. Swing remote handled in `onMeleeSwing`: alive check, equipped weapon read from the held `Tool` attribute `_ItemId`, per-player cooldown (`weaponCooldown` or config 0.6 s), range (`weaponRange`, default 8), damage `weaponDamage` from the item definition, nearest target in range with optional line-of-sight raycast, `TakeDamage` | `src/systems/Combat.luau:74-90, 153-222` |
| Weapon definition | `weaponKind` melee or bow, damage, range, cooldown; durability explicitly out of scope | `src/systems/Combat.luau:8`; `docs/combat.md:139` |
| Equipment | Slots head/top/pants/shoes/back/quiver; backpack item changes capacity. Weapons are not an equipment slot: weapons are held tools chosen by the hotbar | `src/shared/InventoryTypes.luau:35-36`; `src/systems/Inventory.luau:146-160, 695-745` |
| Hotbar | Client binds frames with attribute `HotbarSlot` 1..9; digit keys, click or touch fire `InventoryUseHotbar(n)`; drag swaps; right click unpins; calls `StarterGui:SetCoreGuiEnabled(Backpack, false)` | `src/client/Hotbar.luau:19-216, 64-76, 197-205` |
| Hotbar authority | Server validates slot range and that the item exists in inventory (`setHotbar`, `swapHotbar`, `useSlot`); state lives in Player Attributes `HotbarSlotN`, `HotbarEquippedSlot` | `src/systems/Inventory.luau:802-870, 905-936` |
| Hotbar to weapon | `ToolEquip` clones a Tool named by item id when the active pin has `toolType`, only if the player holds the item, and sets `_ItemId` | `src/systems/ToolEquip.luau:53-72, 109-141` |
| Item identity | Pins and stacks store item **type id** strings, no per-instance id; a stack is `InvSlot_N` / `InvQty_N` attributes | `src/shared/InventoryTypes.luau:14-17, 44-55`; `src/client/Hotbar.luau:86` |
| Inventory model | Flat slots and carry weight, not a spatial grid; durability, spoilage and 2D grid explicitly out of slice | `src/systems/Inventory.luau:24`; `docs/inventory.md:209` |
| Persistence | None. State is session-scoped Player Attributes; no DataStore usage in `src` (only a comment at `Inventory.luau:885`). `Inventory.restoreEquip` is a seam for an external restore | `src/systems/Inventory.luau:545`; `docs/loot-bags.md:66` |
| Secured loot | Death loot bags are an owner-tagged model with a beacon (`_OwnerUserId`); no secure-state or extraction model | `src/systems/LootBags.luau:207-263` |
| Character selection | Absent. `CharacterSheet` is a stats/equipment tab, not race or class selection | `src/client/CharacterSheet.luau:3` |
| Mobile | Combat input accepts `UserInputType.Touch` as primary; hotbar slots accept touch. No dedicated mobile layout verified | `src/client/CombatInput.luau:369-379`; `src/client/Hotbar.luau:132-135` |

## Mapping to Eldoria
| Concern | Eldoria today | SurvivorCore | Gap or cost |
| --- | --- | --- | --- |
| Melee swing | `src/server/EldoriaServer.server.luau` `onToolAdded` (~273-318): `Tool.Activated`, 0.6 s cooldown attribute, hard-coded range 9 and dot product cone, `DamageMult` from race, scans `workspace.Enemies` | `Combat.onMeleeSwing`: nearest target, LoS, config cooldown, `Mobs.getActive()` | Different target source (Enemies folder vs Mobs registry), no cone, no race multiplier hook. Needs adapter for `DamageMult` and enemy discovery |
| Weapons | Native `Tool` in Backpack from `ItemData` (`Type == "Tool"`, `Damage`) created by `makeToolInstance` | Item defs with `weaponDamage` etc. in its registries, Tool created by ToolEquip | ItemData must be translated into SurvivorCore registries; one weapon source of truth required |
| Inventory | Server table itemId to count, `Remotes.SyncInventory`, client panel in `src/client/EldoriaClient.client.luau` (inventory panel ~129-215) | Attribute slots plus weight, drag and drop UI | Replace both owner and UI, or keep ours and reject theirs; they cannot share ownership |
| Quick select | Native Roblox Backpack hotbar (no custom hotbar) | Custom hotbar; disables CoreGui Backpack | Reusing only the hotbar still needs its inventory remotes and attributes, i.e. a second inventory authority |
| Persistence | `EldoriaPersistence.server.luau` stores tool names (`EquippedTools`) and re-equips through `ServerStorage.EldoriaEquipTool` | None | Persistence stays Eldoria's (or #12 result); SurvivorCore state would have to be serialized and restored via `restoreEquip` |
| Character selection | `EldoriaRaceSystem.server.luau` (`SelectRace` remote, `applyRace`, `selectedRaces`) | Nothing | Stays Eldoria code; unaffected by adoption |

## Gaps
Per-instance item identity (required by #8/#27), spatial grid (#24), durability, persistence, secure loot state, race and character selection, automated tests, and a tested mobile layout. Combat has no cone/facing or hit-confirmation beyond range and optional LoS.

## Mobile and multiplayer notes
- Mobile: touch input exists; sizing of the 1..9 slot frames, thumb reach, and quick weapon switching on small screens are unverified. Digit keys have no touch analogue besides tapping slots.
- Multiplayer: swing validation and cooldown are per player on the server, which is the right trust model. `FriendlyFire` is a config switch. Attribute replication costs per slot were not measured. No server-side rate limit on hotbar remotes was found beyond argument validation.

## Migration cost (estimate, unmeasured)
- Full adoption: high. Replace inventory, hotbar, combat, tool creation and panel; migrate ItemData and saved tool names; build persistence and identity ourselves anyway.
- Partial reuse (melee targeting, cooldown, LoS ideas): low to medium; copy-level reuse of small functions with MIT notice, or re-implement.
- Hotbar-only: looks small but is not: the hotbar reads and writes SurvivorCore inventory attributes and remotes, so it implies a second inventory authority beside Eldoria's, which `docs/REUSE-STRATEGY.md` principle 3 forbids.

## Options (no decision)
1. **Full adoption**: coherent slice, but loses current save format, needs identity and persistence work, and brings no tests.
2. **Partial reuse**: borrow patterns (server melee validation, hotbar interaction design) and implement against Eldoria's single inventory authority, e.g. the interim hotbar slice in `src/shared/Eldoria/QuickSelect.luau`.
3. **Reject**: keep current code; record the reasons above.

## Interim hotbar slice (replaces the former prototype)
The prototype was promoted to `src/shared/Eldoria/QuickSelect.luau` and wired into gameplay as an INTERIM slice toward issue #33 (#33 specifies six slots; the count is a constant, default 6). No SurvivorCore code is used. Slots hold Eldoria item ids (inventory is itemId to count; no instance ids), are session-only and validated server-side against the real inventory (`EldoriaHotbar.server.luau`; remotes created at runtime under `ReplicatedStorage.Eldoria.HotbarRemotes`). Client: `EldoriaHotbar.client.luau` (keys 1-N, R/F cycle, tap on touch; CoreGui Backpack hidden unless more tools than slots). Also fixed: the equip path reset the swing cooldown, so weapon swapping bypassed it; the cooldown is now per player (`CooldownGate.luau`). Tests: `tests/shared/QuickSelectCases.luau`, `CooldownGateCases.luau`. In-Studio behaviour is UNVERIFIED. Issue #33 acceptance is not ticked.

## Not checked
Studio playtest (T02), gather to craft to equip to fight loop, runtime errors, performance, mobile devices, multiplayer, security fuzzing of remotes, and the actual number of ItemData fields that need translation.
