# ADR 0022: Grid inventory with footprints and an injected capacity gate

**Status:** Accepted (owner decisions recorded during G1-G2b-2b, 2026-12-21). Implemented on branch `feat/ui-wow-style` (G2b-1 to G2b-2b-3); Lune tests and text guards only, not run in Studio. **Number provisional:** 0022 was free across the refs and worktrees checked when this ADR was written; renumber on merge if another branch takes it first. [ADR 0027](0027-keep-every-owned-item-in-one-ledger.md) (Proposed) amends the count ledger decision from its slice 3 on.

**Amended by [ADR 0027](0027-keep-every-owned-item-in-one-ledger.md) slice 3b (2026-12-27):** the item ledger is the only writable authority for carried and worn items. The vendor `Inventory` is a count projection, `InventoryGate` holds no state and has no `snapshot`, `restore`, `rebuild` or `reset`. Where this ADR calls the vendor inventory canonical, read the item ledger. The capacity rules and the `Port.add` contract below stay.

## Context
The adopted SurvivorCore inventory (ADR 0017) counts items per definition and has no spatial capacity: one slot per definition with an effectively unbounded stack (`STACK_LIMIT` 2^31-1, weight 0). The owner wants a Diablo-style grid where items occupy footprints, a full inventory refuses instead of hiding value in an overflow ledger, and one inventory authority (no second persistent inventory). Before G2b-2b-1 the Port's grant path wrote anything that did not fit into a hidden overflow ledger (ADR 0021 interim breach).

## Decision
- **Grid with footprints.** The player inventory is a 10x6 grid (`InventoryGate.DEFAULT_WIDTH/HEIGHT`). Items occupy `width x height` cells from `ItemData` (defaults 1x1; `ItemData.Placement` holds overrides) and stack up to `maxStack` (1 for Tools, 20 otherwise; `BanditCoin` is 1x1 with stack 99 and lives on the grid like any other item). Pure modules: `GridInventory` (cells, placement, merge, rebuild) and `GridOwner` (per-player layout operations: simulate, add, canAcceptBasket, fromCounts).
- **The vendor `Inventory` remains the count ledger.** It is the one canonical inventory; the grid is a capacity view derived from it, checked by `gate.checkInvariant` (grid total per id equals the vendor count).
- **Injected capacity gate.** `InventoryGate.new(ctx)` is installed with `Inventory.setCapacityGate(gate)` before `Inventory.start()`; the Port asserts `hasCapacityGate()`. Every vendor add/remove plans the whole amount first (plan-before-write) and commits only a fresh plan (`stale` otherwise); a refused add changes nothing (all-or-nothing). `Inventory.canAccept` consults the gate and fails closed when it errors. `equip`, `unequip` and `restoreEquip` fail closed while a gate is set (Eldoria does not use vendor equipment slots).
- **`Port.add` contract.** `true` or `false, "full" | "invalid" | "unavailable"`; all or nothing; no hidden overflow ledger. `Port.addBasket`, `Port.fitCount`, `Port.addUpTo` (count actually placed, used only where a remainder stays in a bag or is spilled) complete the API. Pure grant logic lives in `InventoryGrants`.
- **Full inventory refuses.** World pickups and chests keep the item in the world (`WorldGrantRules`, G2b-2b-2); enemy loot remainders, quest `payout.missing` and the load overflow become `spill` ground bags (`SpillRules`, G2b-2b-3, ADR 0021).
- **Load overflow is session-only.** Only `Port.replace` writes it (what the grid cannot hold at load); `Port.takeLoadOverflow` hands it on once and EldoriaServer spills it.
- **Stack identity.** Extras are per unit; two entries share a stack only when every non-core field is deep-equal in both directions, otherwise they occupy separate stacks.

## Known gaps
- Runtime behaviour is not verified in Studio.
- Duplication/loss risk once saves are on (#12): bags and the spill queue are session-only, the load race of ADR 0021 still applies. All save writes stay OFF.
- A validator for number-keyed/serialized grid data is needed before saves are enabled.
- The grid UI is G4; the E panel still shows counts, not the grid.
- Tools materialized in Backpack/Character keep their ledger entry and therefore take grid cells (the starter kit alone uses 20 of the 60 cells).
- G3 addendum (G3b-2B): the client `InventoryCommand` RemoteEvent now exists (created by `EldoriaServer` in ReplicatedStorage, handled by `src/server/InventoryCommands.luau`); the server pushes grid snapshots. Lune tests and text guards only; Studio runtime UNVERIFIED. Loot ops stay `not_allowed` until G3c.

## Consequences
- Capacity is decided only by the grid; `MaxInvSlots`/`getMaxSlots` carry no capacity meaning while the gate is on.
- Any new grant path must go through `Port.add`/`addBasket`/`addUpTo` and route refusals (world keeps the item or a spill bag), never into a hidden ledger.
- The vendor `systems/Inventory.luau` and `systems/Crafting.luau` were changed for this (gate seam, all-or-nothing `addQty`, `canAccept` pre-flight); the adopted SurvivorCore is Eldoria's own code (ADR 0017).
- See [INVENTORY-DESIGN.md](../INVENTORY-DESIGN.md) and [ADR 0021](0021-eldoria-owned-ground-bags.md).
