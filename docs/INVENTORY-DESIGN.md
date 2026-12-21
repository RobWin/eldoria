# Inventory, equipment and loadouts

Status: proposed target. Implemented so far as pure, unwired modules with tests: item metadata defaults in `ItemData`, `InventorySchema` (schema v2 and v1 migration, see below) and `GridInventory`. No game system uses them yet. References: DayZ (clothing/backpack capacity), Diablo II (rectangular inventory and gear slots), Minecraft (stacks and hotbar), Dark and Darker / extraction games (loadout and risk). These are design inspirations, not copied assets or implementations.

## Player loop
Prepare in the protected settlement → equip and pack → explore and collect → choose what fits → extract eligible loot → transfer to stash → craft, repair, trade and prepare again. Only the extraction contract changes secured status. Disconnects follow #1/#3 recovery rules.

## Spatial inventory
A container has width/height; each definition has positive integer width/height, rotatable flag, stack limit and category. Footprints (owner numbers, width×height; all rotatable, see the G1 table below): swords and shields 2×4; helmets 2×2; chest 2×3; boots and gloves 2×2; rings and amulets 1×1; axe/pickaxe 2×3; staff 1×4; wood 1×2 stack 10; materials 1×1 stack 20; potion-like salves 1×1 stack 5. Further balancing hypotheses: arrows 1×1 stack 30; dagger 1×2; longbow/two-hander 2×4; dragon egg 3×3. Equipment normally cannot stack. Items occupy a rectangular grid footprint; rotation exchanges width and height. Deterministic auto-place uses a documented scan order and only allowed orientations. A full grid does not destroy loot.

Base pouch and bags: small 4×3, explorer 6×5, merchant 8×7, enchanted 7×6; all illustrative. Smaller bag swaps must be planned and either fit or fail with no mutation; explicit transfer to authorized stash allowed. No arbitrary nested bags. Personal stash and storage chests expand through play; special resource storage, racks and cabinets are later extensions.

## Equipment and combat
Head (helmet/hood), chest, legs, hands, feet, main hand, off hand, back (bag), belt, neck, two rings, trinket, quiver. Core MVP: armor, hands and back first. One-handed sword + shield allowed; two-handed sword, bow or staff reserves both hands. Race does not lock equipment/profession. Unequipping must fit available storage. Equipped items remain owned unique instances and do not occupy bag cells. Use modular race-compatible visual attachments for all four races; no duplicate Tool authority.

Six hotbar references are a provisional UI limit, not extra item slots. Learned spells persist; initially four active spell slots, with mana, scrolls and magic charges using #9's item lifecycle. Invalid actions consume nothing. Loadout templates refer to actual owned gear and supplies and never create items.

## UI and carrying choices
Desktop: equipment/3D preview, grid and details; touch: tabs, tap select and Move/Equip/Use/Drop, plus rotate/split and quick transfer; gamepad: focus navigation. Compare actual damage/protection/size/rarity/durability/charges/secured state. Local placement prediction is visual only, reconciled to authoritative server revision. Show explicit failure reasons and capacity; no drag-only essential actions. Optional weight and category bags are deferred until grid-only playtests justify them. Weight counts equipped and carried items once; safe return must remain possible.

## Integration and verification
Existing ItemData, EldoriaServer, EldoriaClient and EldoriaPersistence are migration starting points; no second persistent inventory. Pure grid logic is independently testable. Use native Roblox Tool/Accessory, ViewportFrame, input and drag APIs where appropriate; review current official docs and candidate libraries before adoption, including maintenance/license. No dependency on an archived inventory library without reviewed justification. DataStore/persistence remains authoritative; operation IDs and revision validation protect against replay, overlap and partial swaps. Legacy overflow goes into recovery storage. See [requirements](PRD.md), [quality goals](QUALITY-GOALS.md), [solution strategy](SOLUTION-STRATEGY.md#sol-007), [traceability](REQUIREMENTS-TRACEABILITY.md).

## Schema v2 and migration (pure, unwired)
`src/shared/Eldoria/InventorySchema.luau` defines schema version 2 and `migrateV1(blob, newId, getItem)`; tests are in `tests/shared/InventorySchemaCases.luau`.
- **Item definitions** (`ItemData`) carry `rarity` ("Common"), `tradeable` (true), `width`/`height` (1), `canRotate` (true) and `maxStack` (1 for Tool, 20 otherwise) as defaults applied in one place; explicit values win, and `ItemData.Placement` holds the per-item footprint/stack overrides (G1 table below). 99 remains only `InventorySchema`'s fallback for a definition without a valid maxStack.
- **Instance record**: `{ instanceId, itemId, quantity, secured }`. Split IDs come from an injected `newId` factory, so migration is deterministic.
- **Blob v2**: `SchemaVersion = 2`, `overflow` (unbounded container; nothing is placed on a grid), `equipped` (references to overflow instance IDs, not extra items), `quarantine` and `notes`. `Race`, `Position` and `SavedAt` are copied through.
- **Legacy v1**: `Inventory = {itemId = count}` plus `EquippedTools = {itemId}`. The starter kit is re-granted every session, so stored Tool counts are inflated. Rule: only the starter-kit tools (`OldSword`, `StoneAxe`, `StonePickaxe`) are clamped to quantity 1; the surplus is recorded in `notes` (kind `tool-clamp`) and preserved in `quarantine` (reason `starter-kit-surplus`) so no quantity is deleted. Every other tool keeps all copies as separate instances (crafting can legitimately produce duplicates). Other items are split into stacks of at most maxStack. All migrated items are `secured = true`.
- **Quarantine**: unknown items, non-string keys, non-numeric, NaN, non-integer and non-positive counts, and equipped entries without a matching instance (or duplicates) are kept with a reason instead of being dropped.
- **Idempotent and pure**: a v2 blob is returned unchanged; the input is never mutated; `validate` returns ok plus an error list; `quantityOf` supports conservation checks.
- **Not wired**: `EldoriaPersistence` only reads v1 (`EldoriaPlayerData_v1`); its write path is deleted, so saves are OFF until persistence v2 (#12) and the build must not be released before that. No real save is migrated or rewritten, and nothing enables schema v2. Wiring needs the persistence authority decision (#12), operation IDs and a rollback plan first. Studio behaviour is unverified.

## SurvivorCore Layer 1 (permanent; saves OFF until #12; flag removal not run in Studio)
The vendored SurvivorCore Inventory system is the permanent inventory authority (owner decision 2026-12-20, after the accepted playtest with the former flag ON). The feature flags and `SurvivorCoreConfig.luau` are removed, and the old v1 table inventory in `EldoriaServer` is deleted; `inventories[player]` is always a projection derived from SurvivorCore slots. If SurvivorCore fails to start, the server halts with `error()` (no fallback). Reverting is only possible via git. `EldoriaPersistence` is read-only (no saves).
- `SurvivorCoreAdapter.luau` (pure) maps ItemData onto SurvivorCore defs (unbounded stack, no weight, no category). It turns a v1 blob into a slot snapshot and back. Overflow and quarantine are ledgers, so nothing is dropped. Saved starter-kit counts are kept, not clamped.
- Starter kit (package A): `EldoriaServer` no longer adds the kit unconditionally. `Adapter.starterTopUp` raises each starter tool to quantity 1 only if it is missing (session default OldSword 1 stays 1, not 2), and the top-up re-runs after every `Port.replace` once the kit was granted this session, so the persistence load order cannot duplicate or remove a starter tool.
- SurvivorCore's eight client-facing inventory RemoteEvents (`Adapter.DISABLED_INVENTORY_REMOTES`) are destroyed by the port right after `Inventory.start()`; Eldoria uses only the server API.
- `canResumeV1Writes(blobBefore, projection)` decides, fail closed, whether writing a projection would lose anything. It is tested, but it does not resume writes at runtime.
- The default SurvivorCore capacity (5 slots, stack 1 without `stack`) would lose items. A negative test documents this.
- The client panel, the interim hotbar and Tool creation consume the projection unchanged. `QuickSelect`, `GridInventory` and `InventorySchema` stay as they are for now.
- Layer 2 (permanent): Tool defs always carry melee weapon fields (`weaponKind = "melee"`, damage from ItemData, range 9, cooldown 0.6) and `makeToolInstance` always stamps `_ItemId` on the Tool. Inventory quantities are unaffected.
See [the migration plan](evaluation/SURVIVORCORE-MIGRATION-PLAN.md). The former flag-ON state was playtested and accepted; the flag removal has not been run in Studio.

## G1 spatial footprints (pure model, NOT wired)
Pure data and pure functions only: no server code, remote, UI or equipment system consumes them yet. The runtime still uses SurvivorCore slots and `STACK_LIMIT`.

| Item(s) | w×h | maxStack |
|---|---|---|
| OldSword, WoodenSword, IronSword | 2×4 (rotatable) | 1 |
| StoneAxe, StonePickaxe | 2×3 (rotatable) | 1 |
| ElderStaff | 1×4 (rotatable) | 1 |
| HealingSalve, MoonSalve | 1×1 | 5 |
| WaterFlask | 1×2 | 1 |
| Bread, Wildberries | 1×1 | 10 |
| Wood, Elderwood | 1×2 | 10 |
| WolfPelt, BoarHide, WyvernScale | 2×2 | 5 |
| BanditCoin | 1×1 | 99 |
| all other materials | 1×1 | 20 |

`ItemData.FootprintDefaults` (data for future items, no item and no equipment system exists): shield 2×4, helmet 2×2, chest 2×3, boots 2×2, gloves 2×2, ring 1×1, amulet 1×1.

New `GridInventory` functions (all pure; input grids are immutable snapshots, rollback = keep the old grid):
- **removeQuantity(grid, itemId, n) -> (grid, removed, code)**: removal order is smallest stack first, ties the lexicographically highest instanceId (string order, so "i9" is removed before "i10"). The `grid` in a `simulate` report is a preview only (its new stacks carry temporary "~sim" ids) and must never be committed; known minor limits: no upper bound check on amounts above 2^31-1, and `rebuild` does not apply the 64-cell size cap that `deserialize` enforces. `secured` stacks are never removable; if fewer than `n` are removable the removable part is taken and the code is `insufficient` (nothing removable returns the same grid).
- **simulate(grid, basket, alsoRemoving, ctx) -> (fits, report)**: applies `alsoRemoving` with removeQuantity's own order, then inserts the `{itemId = count}` basket (larger footprint first, then itemId; first-fit; stacks topped up; always unsecured). Report: `fits`, `overflow`, `notRemoved`, `error`, resulting `grid`. This order differs from the vendored `Inventory.canAccept`, which frees the last slot first; G2 must pick one rule.
- **serialize(grid) / deserialize(data, ctx)**: plain data, `version = 1`, `items` array sorted by instanceId with `{instanceId, itemId, quantity, secured, x, y, rotation 0|1}`. Deserialize checks the structure first (table, version, whitelisted keys, array of tables, string ids, integer in-range sizes up to 64 and coordinates, rotation, boolean secured), only then definitions and `validate`; it returns `nil, code` on bad input and never mutates it.
- **rebuild(counts, ctx) -> (grid?, overflow, code)**: grid of `ctx.width × ctx.height` from a `{[itemId] = count}` ledger, ids from `ctx.newId`, larger footprints first then itemId. What does not fit (or is unknown) is returned in the overflow ledger, never dropped.

Identity and `secured`: serialize/deserialize keep every instanceId and `secured` flag unchanged (round-trip tested), so loadouts may store instance-id references and rely on stable ids. `rebuild` starts from a plain ledger that has no ids or secured information: it creates NEW ids and unsecured stacks only, so it must not be used where identity or protection must survive. Ids are created by `insert` extra stacks, `split` and `rebuild`/`simulate`; retired by `remove`, an emptied `removeQuantity` stack and a fully absorbed `merge` source; kept by `move`, `rotate`, a partial `removeQuantity` and `merge` (target id kept).

Planned slices: G2 vendor capacity hook with rollback; G3 one Eldoria-owned InventoryCommand remote; G4 grid UI with UiKit; G5 QuickSelect only for grid items. G1 is the model, G2a (GridOwner, pure) exists; G2b-G5 do not.

## G2a: GridOwner (pure, NOT wired)
`src/shared/Eldoria/GridOwner.luau` (tests: `tests/shared/GridOwnerCases.luau`) is the per-player layout owner that G2b will inject as the capacity seam of the vendored SurvivorCore Inventory. It is pure Luau (no Roblox types, services or remotes), written as immutable snapshots on top of `GridInventory`; nothing in the runtime requires it yet. `GridInventory` is injected via `ctx.gridInventory` (plus `ctx.defs`, `ctx.newId`, optional `ctx.width`/`ctx.height`), because shared modules do not require each other under the Lune loader.

API (a state is `{ grid, ctx }`; failure returns the original state reference):
- `new(width, height, ctx)`, constants `DEFAULT_WIDTH = 10`, `DEFAULT_HEIGHT = 6`; `fromGrid(grid, ctx)` imports a validated grid; `fromCounts(counts, ctx) -> (state, overflow, code)` uses `GridInventory.rebuild`, nothing is dropped (unknown or non-fitting counts go to the overflow ledger).
- `canAccept(state, itemId, amount, alsoRemoving?)` and `canAcceptBasket(state, basket, alsoRemoving?)`: exact, via `GridInventory.simulate`, whole amount only.
- `add(state, itemId, amount) -> (state, added, code)`: ALL OR NOTHING; code `full` leaves the state unchanged. `addUpTo(...) -> (state, added, remainder, code)` is the only partial operation (existing stacks first in instanceId order, then first-fit); the caller owns the remainder.
- `remove(state, itemId, amount) -> (state, removed, code)`: all or nothing (`insufficient`), smallest stack first.
- `craft(state, ingredients, outputs) -> (state, ok, code)`: checks `canAccept(outputs, alsoRemoving = ingredients)` exactly, removes then adds on a snapshot and restores it on any failure. Codes: `missing_ingredients`, `full`, `bad-ledger`, `unknown-item`, `secured_unsupported`.
- `snapshot(state)` / `restore(snapshot)` / `transaction(state, fn)`: rollback is "keep the old immutable state". Pattern: `local snap = state; ...; on failure state = snap`, or `state, ok = transaction(state, function(s) return ok, newState end)`.
- `totals(state)` and `checkInvariant(state, ledgerCounts) -> (ok, differences, gridCode)`: per-item sum over the grid must equal the ledger (later `Inventory.getQty`); differences list `{ itemId, grid, ledger, difference }`.

Secured stacks are NOT supported in G2: a state containing one rejects add/addUpTo/remove/craft with `secured_unsupported` and `canAccept` returns false. Extraction and secured loot come with a later slice.

Real-footprint results on the 10x6 (60 cell) bag, as asserted by the tests: starter kit (OldSword, StoneAxe, StonePickaxe, Wood 3, Herb, HealingSalve) = 24 cells; one maximal chest roll of every loot type = 12 cells; both together = 32 cells (wood, herb and salve stacks merge) and fit. 250 Wood alone = 25 stacks = 50 cells and fits; starter kit plus 250 Wood (72 cells) and 250 Wood beside sword, axe and staff (68 cells) do not fit (40 Wood overflow, for the sword, axe and staff basket); 200 Wood beside those three tools = 58 cells fits.

What G2b will wire: the vendored Inventory `addQty`/`removeQty`/`canAccept` call the owner as a capacity check, with the transaction pattern around each public mutation, and `checkInvariant` against `Inventory.getQty` as a guard. Note the removal order here (smallest stack first) differs from the vendored LIFO slot order; G2b must pick one rule per call site.

Owner decision (bag full): REFUSE with a message. G2b uses `add` (all or nothing, code `full`); the item stays in the world (chest, pickup, harvest node) and the player gets an "inventory full" notification. `addUpTo` (remainder) is NOT used for pickups; it stays available for later features such as loot bag pickup where the remainder remains in the bag. No hidden overflow ledger for pickups.

## Ground bags (L7b-1, ADR 0021)
Eldoria owns one ground-bag mechanism for death drops, thrown-out items and rewards that do not fit; vendor LootBags is not adapted. The pure core is `src/shared/Eldoria/GroundBagCore.luau` (L7b-1); L7b-2 adds `src/server/GroundBagService.luau` and the player death hook: a dead body is ONE container, items are taken one by one (`pickupOne`), "take all" only when the collector's own inventory is empty (starter kit does not count), the interim prompt "Take item" takes the next single entry; the later two-inventory UI (G4) calls the same two operations through one Eldoria remote; enemy/NPC containers follow after G2b and obey the same rule. A full inventory REFUSES: whatever does not fit stays in the bag (`applyPickup` returns `taken`, `remainder`, `emptied`), nothing goes to a hidden overflow ledger, and bags are lost when the server ends. Caps: 40 bags, 64 entries per bag; TTL 300 s (death), 120 s (drop), 120 s (spill); the oldest bag is evicted first. The death drop never includes the starter kit (one of each starter tool is kept) and only touches the inventory slots. Eldoria does not use the vendor equipment slots, so a materialized Tool (Backpack or Character) is still in the slots: `Port.drainForDeath(player, starters, equippedIds)` keeps one of each starter and of each materialized Tool id passed by the caller (valid ids only, at most 32); ids beyond 64 distinct per bag stay with the player. `Port.addUpTo` returns the count actually placed (the `getQty` delta if the vendor call errors midway), refuses invalid ids and never writes the overflow ledger; `Port.drainForDeath` removes the drop through `Port.remove` and returns what was really removed. Planned order: (L7b-2 done in code, not run in Studio), G2b (grid owner wired into the Port), spill wiring, G3 drop operation, G4 UI.
