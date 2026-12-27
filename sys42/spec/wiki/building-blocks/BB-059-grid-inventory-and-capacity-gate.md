---
id: "BB-059"
type: "building-block"
title: "Grid inventory and capacity gate"
status: "draft"
created: "2026-12-21"
updated: 2026-12-27
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-003-roblox-server-gameplay]]", "[[BB-061-eldoria-ground-bags]]"]
tags: ["building-block","inventory","loot","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: []
uses: []
location: "src/shared/Eldoria/GridInventory.luau; src/shared/Eldoria/GridOwner.luau; src/shared/Eldoria/InventoryGate.luau; src/shared/Eldoria/InventoryGrants.luau; src/shared/Eldoria/WorldGrantRules.luau; src/shared/Eldoria/SpillRules.luau; tests/shared/GridInventoryCases.luau; tests/shared/GridOwnerCases.luau; tests/shared/InventoryGateCases.luau; tests/shared/InventoryGrantsCases.luau; tests/shared/WorldGrantRulesCases.luau; tests/shared/SpillRulesCases.luau; tests/shared/InventoryG3aCases.luau; src/server/InventoryCommands.luau; tests/shared/InventoryCommandsCases.luau; src/server/EldoriaServer.server.luau: pushGridSnapshot, InventoryCommand remote wiring; src/shared/Eldoria/EquipmentView.luau; src/client/EldoriaEquipmentPanel.luau; tests/shared/EquipmentViewCases.luau; src/server/EquipmentVisuals.luau; tests/shared/EquipmentVisualsCases.luau"
state: "current"
superseded-by: 
---

# Grid inventory and capacity gate

## Purpose / Responsibility

Diablo-style 10x6 grid with item footprints as the capacity authority over the carried items of the item ledger (ADR 0022, `docs/adr/0022-grid-inventory-with-footprints-and-capacity-gate.md`; number provisional). `GridInventory` and `GridOwner` hold the pure grid rules; `InventoryGate` is the injected all-or-nothing, plan-before-write capacity gate installed by `EldoriaSurvivorCorePort.luau` before `Inventory.start()`; `InventoryGrants` holds the Port's add/addBasket/fitCount/replace logic; `WorldGrantRules` covers world pickups and chests that refuse when full; `SpillRules` turns value that did not fit into spill ground bags ([[BB-061-eldoria-ground-bags]]). A full inventory refuses; there is no hidden overflow ledger.

## Item ledger (ADR 0027 slice 3b; Lune only)

The item ledger ([[BB-080-item-ledger]]) is the authority for carried and worn items. `InventoryGate` holds no state: it derives the grid from the player's record, plans each change as one ledger batch and commits it. `EquipmentOwner` holds no state either; a displaced piece moves in the same batch, and there is no limbo. The vendor `Inventory` is a count projection that is rebuilt from the ledger after a failure. The sections below describe earlier slices; where they name gate `reset`, `rebuild` or `restore`, or the vendor count ledger as canonical, this section applies.

## Evidence and location

Current source responsibility, covered by Lune tests only (the test files listed in `location`). Studio runtime behaviour is unverified. The grid UI (G4), Studio verification of the loot viewer (G3c) and a number-key validator before saves are later work; durable handling depends on #12. The ID BB-059 is provisional until merged.

## G3a server commands (logic only, no remote)

Slice G3a adds, without a remote and without a caller: `GridOwner.removeFrom` (pinned removal from one stack by instance id), an optional `instanceId` on the gate's remove plan (the vendor `Inventory.remove` passes it through; unchanged without it), `InventoryGate.revision` (per-player counter, only increases, bumped on commit, reset, rebuild, restore and layout), `InventoryGate.layout` (grid-only move/rotate/merge/split with protocol codes, fails closed when totals would change), `InventoryGate.view`/`stackOf`, `InventoryGrants.dropStack`/`restoreDropped`, and the Port functions `Port.revision`, `Port.gridSnapshot`, `Port.layout`, `Port.dropStack` and `Port.restoreDropped`. Covered by `tests/shared/InventoryG3aCases.luau` (Lune only); nothing ran in Studio and no end-to-end grid exists yet.

## G3b-1 command handler (logic only, no remote)

Slice G3b-1 adds `src/server/InventoryCommands.luau`: a synchronous command handler with injected dependencies (protocol validation, per-player token bucket 10/s burst 5, stale check against the gate revision, layout dispatch, and drop with a per-owner cap of 3 drop bags, a refusal at the global bag cap, spawn under pcall with whole-basket or cut-only restore and spill as last resort, Tool destruction only after a successful spawn). Loot ops answered `not_allowed` until G3c-2 (see below). It also adds `GroundBagService:countLive(ownerUserId, kind)` and the extras rule: `InventoryGrants.dropStack` refuses a stack with non-empty extras before removing anything, because ground bags store only counts. Covered by `tests/shared/InventoryCommandsCases.luau` (Lune only); no remote, no EldoriaServer wiring (G3b-2) and nothing ran in Studio.

## G3b-2B production wiring (remote; Studio UNVERIFIED)

Slice G3b-2B wires the handler into `src/server/EldoriaServer.server.luau`: ONE `InventoryCommand` RemoteEvent in ReplicatedStorage, created after the ground bags and `spillPosition` and before `onPlayerAdded`, with `OnServerEvent` (pcall-wrapped handler, no yields) connected before `Parent` is set. `syncInventory` also pushes `Port.gridSnapshot` (nothing when nil; unchanged revision skipped unless forced; the revision is recorded only after `FireClient`). Forced pushes happen in `replaceInventory` and on `CharacterAdded`; `PlayerRemoving` calls `forget` and clears the pushed revision. The remote-creation guard is now 4. Covered by text guards in `tests/shared/InventoryCommandsCases.luau` and `tests/shared/WorldGrantRulesCases.luau` (Lune only); nothing ran in Studio.

## G3c-2 loot ops (Studio smoke test passed; Escape and take-all unverified)

Slice G3c-2 replaces the `not_allowed` stub for `lootTake`, `lootTakeAll` and `lootClose` in `InventoryCommands` with optional deps routed to the ground bag viewer ([[BB-061-eldoria-ground-bags]]). Loot ops cost one rate token, carry no rev and trigger no handler resync; a take answering `ok` sends nothing more (the service pushes), any other code is rejected from `not_found`, `not_allowed`, `out_of_range`, `full`, `unavailable` (unknown codes, raises and missing deps become `unavailable`; `busy` is never emitted). `lootClose` is never rejected and is answered with `lootClosed` (once per empty-bucket period while the rate bucket is empty). Contract in `docs/INVENTORY-PROTOCOL.md`. Covered by `tests/shared/InventoryCommandsCases.luau` (Lune only, including text guards on the EldoriaServer wiring); a Studio smoke test on the disposable copy passed for open, single take and close; Escape and take-all remain UNVERIFIED.

## S2b-2b equipment wiring addendum (Studio UNVERIFIED)

The Port builds the server equipment owner (`src/server/EquipmentOwner.luau`) on its own gate (`Port.startEquipment`), exposes `Port.equip`/`Port.unequip`, adds the worn pieces to `Port.gridSnapshot`, merges the hardcore equipment death drop into `drainForDeath` and spills worn pieces on `Port.replace`. `InventoryCommands` routes `equip`/`unequip` after the stale check. Covered by Lune tests and text guards only. Release blockers: equipped items are not persisted (#12) and the reverse two-handed guard (S2b-2c) is open.

## S4a/S4b equipment panel addendum (Studio UNVERIFIED)

`src/shared/Eldoria/EquipmentView.luau` is the pure view model of the equipment panel (cells from the core slot order, worn names, the two-handed offhand hint, equip and unequip commands, an estimated armor summary, the pending-op reject texts and double-click detection). `src/client/EldoriaEquipmentPanel.luau` draws it as its own frame next to the grid, as a character window (slice 3a: an empty figure backdrop in the middle, the cells in a left and a right column; the pixel layout comes from the pure `UiLayout.characterWindowLayout`, the slot positions stay in `EquipmentView`): a worn cell shows the inventory icon (`kit.drawIcon`) plus a small name label and an empty cell its slot label; it has no remote, `EldoriaInventoryGrid` stays the only `InventoryCommand` consumer and passes `send`. Controls: select a stack then click a slot, right-click or double-click an equippable stack, click a worn slot to unequip; no drag. The armor line is an estimate (base numbers only). Covered by Lune tests and source guards only; nothing ran in Studio.

## S5b visible armor addendum (Studio UNVERIFIED)

`src/server/EquipmentVisuals.luau` shows worn armor as placeholder parts on the character (display only, never authoritative). The equipment owner calls an optional `onChanged` hook once per state write; the Port starts the applier in a separate pcall and passes `markDirty`, which defers one rebuild per player. Race outfit pieces are hidden only by Transparency and restored on unequip; `EldoriaRaceSystem.applyRace` bumps `EldoriaAppearanceRev` last so the armor is rebuilt on the final body. Covered by Lune tests (apply on Lune Roblox Instances) and source guards only; nothing ran in Studio.

## Quality / Performance

See [[QR-021-prevent-unsafe-inventory-and-trade-commands]] and the [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
