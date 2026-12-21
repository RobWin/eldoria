# Inventory, equipment and loadouts

Status: proposed target. Implemented so far as pure, unwired modules with tests: item metadata defaults in `ItemData`, `InventorySchema` (schema v2 and v1 migration, see below) and `GridInventory`. No game system uses them yet. References: DayZ (clothing/backpack capacity), Diablo II (rectangular inventory and gear slots), Minecraft (stacks and hotbar), Dark and Darker / extraction games (loadout and risk). These are design inspirations, not copied assets or implementations.

## Player loop
Prepare in the protected settlement → equip and pack → explore and collect → choose what fits → extract eligible loot → transfer to stash → craft, repair, trade and prepare again. Only the extraction contract changes secured status. Disconnects follow #1/#3 recovery rules.

## Spatial inventory
A container has width/height; each definition has positive integer width/height, rotatable flag, stack limit and category. Examples (balancing hypotheses): potion 1×1 stack 5; arrows 1×1 stack 30; iron ore 1×1 stack 20; wood 1×2 stack 10; dagger 1×2; helm/shield 2×2; chest armor 2×3; longsword 1×4; longbow/two-hander 2×4; dragon egg 3×3. Equipment normally cannot stack. Items occupy a rectangular grid footprint; rotation exchanges width and height. Deterministic auto-place uses a documented scan order and only allowed orientations. A full grid does not destroy loot.

Base pouch and bags: small 4×3, explorer 6×5, merchant 8×7, enchanted 7×6; all illustrative. Smaller bag swaps must be planned and either fit or fail with no mutation; explicit transfer to authorized stash allowed. No arbitrary nested bags. Personal stash and storage chests expand through play; special resource storage, racks and cabinets are later extensions.

## Equipment and combat
Head (helmet/hood), chest, legs, hands, feet, main hand, off hand, back (bag), belt, neck, two rings, trinket, quiver. Core MVP: armor, hands and back first. One-handed sword + shield allowed; two-handed sword, bow or staff reserves both hands. Race does not lock equipment/profession. Unequipping must fit available storage. Equipped items remain owned unique instances and do not occupy bag cells. Use modular race-compatible visual attachments for all four races; no duplicate Tool authority.

Six hotbar references are a provisional UI limit, not extra item slots. Learned spells persist; initially four active spell slots, with mana, scrolls and magic charges using #9's item lifecycle. Invalid actions consume nothing. Loadout templates refer to actual owned gear and supplies and never create items.

## UI and carrying choices
Desktop: equipment/3D preview, grid and details; touch: tabs, tap select and Move/Equip/Use/Drop, plus rotate/split and quick transfer; gamepad: focus navigation. Compare actual damage/protection/size/rarity/durability/charges/secured state. Local placement prediction is visual only, reconciled to authoritative server revision. Show explicit failure reasons and capacity; no drag-only essential actions. Optional weight and category bags are deferred until grid-only playtests justify them. Weight counts equipped and carried items once; safe return must remain possible.

## Integration and verification
Existing ItemData, EldoriaServer, EldoriaClient and EldoriaPersistence are migration starting points; no second persistent inventory. Pure grid logic is independently testable. Use native Roblox Tool/Accessory, ViewportFrame, input and drag APIs where appropriate; review current official docs and candidate libraries before adoption, including maintenance/license. No dependency on an archived inventory library without reviewed justification. DataStore/persistence remains authoritative; operation IDs and revision validation protect against replay, overlap and partial swaps. Legacy overflow goes into recovery storage. See [requirements](PRD.md), [quality goals](QUALITY-GOALS.md), [solution strategy](SOLUTION-STRATEGY.md#sol-007), [traceability](REQUIREMENTS-TRACEABILITY.md).

Rarity, wear, repair and charged enchantments: see [ITEM-SYSTEM.md](ITEM-SYSTEM.md) (pure rules, unwired).

## Schema v2 and migration (pure, unwired)
`src/shared/Eldoria/InventorySchema.luau` defines schema version 2 and `migrateV1(blob, newId, getItem)`; tests are in `tests/shared/InventorySchemaCases.luau`.
- **Item definitions** (`ItemData`) carry `rarity` ("Common"), `tradeable` (true), `width`/`height` (1), `canRotate` (true) and `maxStack` (1 for Tool, 99 otherwise) as defaults applied in one place; explicit values win.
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
