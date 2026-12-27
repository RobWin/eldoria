---
id: "DR-021"
type: "decision-record"
title: "Keep every owned item in one ledger"
status: "draft"
created: "2026-12-25"
updated: "2026-12-27"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[DR-019-recoverable-item-and-currency-transactions-draft]]","[[BB-080-item-ledger]]","[[BB-059-grid-inventory-and-capacity-gate]]","[[BB-032-persistent-profile-and-transaction-boundary]]","[[FR-005-identify-and-own-equipment]]","[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]"]
tags: ["decision-record","persistence","inventory"]
aliases: ["ADR-0027"]
kind: "architecture"
drivers: ["[[FR-005-identify-and-own-equipment]]","[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]"]
---

# ADR 0027: Keep every owned item in one ledger

**Status:** Proposed. The direction is the owner's choice (chat, 2026-12-25): player items move straight to the final bookkeeping, and that bookkeeping is the only item authority before saving is enabled. Slices 1 (the pure module) and 2 (the profile envelope holds it) are implemented and tested with Lune only. Slice 3 is implemented: the ledger is the only writable authority for carried and worn items (3b), after a time as a Studio-only shadow (3a, removed). Slice 3b is tested with Lune; its Studio play evidence is still open. Slices 4 and 5 are open. Saves stay OFF.

## Context

What a player owns is spread over several places today: the vendor count ledger and the grid beside it ([ADR 0022](0022-grid-inventory-with-footprints-and-capacity-gate.md)), the worn pieces in `EquipmentOwner`, the stash instances in the Settlement section and in the unwired camp record, the weapon records in `WeaponInstances`, the custody lists of `ExpeditionStash` and the baskets of ground bags. Each hand-over between two of them can lose or double an item once a save lands in between. Most of them hold counts, so an item has no stable identity ([FR-005](../../sys42/spec/wiki/functional-requirements/FR-005-identify-and-own-equipment.md)).

The transaction core works on a `Value` of `revision` and `counts`. How it maps onto the inventory was open ([TRANSACTION-SPEC](../evaluation/TRANSACTION-SPEC.md) 3.6 (a) step 3 and 7.4).

## Decision drivers

FR-005, FR-112; QR-001 (conserve items), QR-002 (recover), QR-005 (reject unauthorized mutations), QR-014 (reproducible tests). Issue [#12](https://github.com/RobWin/eldoria/issues/12).

## Decision

1. **One record.** `ItemLedger` (`src/shared/Eldoria/ItemLedger.luau`) holds one list of entries for everything a player owns. Every entry has a stable `instanceId`, an item id, a quantity, a `secured` flag and a location: `carried`, `equipped` with a slot, or `stash`. A single unit may carry bounded attributes such as its durability.
2. **Counts are derived.** `counts(record)` adds up all locations. It is the `Value.counts` of the transaction core, `revision` is its `Value.revision`. Neither is stored a second time.
3. **Changes are batches.** A list of operations (grant, consume, move, equip, unequip, split, merge) applies together or not at all and raise the revision by one. Places, slots and stack sizes are judged on the end state, so a swap with a full grid or an occupied slot works. There are two limits. 16 operations is the default and the limit of a journaled transaction. A live change that is not journaled may ask for more, at most 256. A longer batch is refused, never cut into parts.
4. **`secured` is not a place.** Moving, wearing and splitting keep it, and only entries with an equal flag merge. No operation of slice 1 changes `secured` or attributes.
5. **Rules are injected.** `GridInventory`, `EquipmentCore` and `ItemRules` stay the only owners of their rules. A rule that fails refuses the batch.
6. **The ledger has no operation keys, no replay list, no journal and no escrow.** These belong to the transaction core.

This amends ADR 0022: since slice 3 the vendor count ledger is no longer canonical, it is a projection.

## What is journaled

The accepted kinds of TRANSACTION-SPEC 3.2 decide this, not the escrow sketch in [ADR 0025](0025-recoverable-item-and-currency-transactions.md). An operation key is written only for:

| Kind | Operations |
| --- | --- |
| (a) | settlement and hideout upgrade, item repair and enchant, crafting, quest reward |
| (b) | platform receipt grant |
| (c) | run payout and escrow return, only after [#3](https://github.com/RobWin/eldoria/issues/3) |
| (d) | trade and marketplace: not enabled |

A journaled operation applies the ledger batch and the operation record in one step, without a yield, to one profile value. The batch supplies the deltas.

Everything else is **not journaled**: moving, wearing, splitting, merging, picking up, dropping, using up, stash deposit and withdraw. These changes persist with the profile snapshot. A lost session rolls the whole snapshot back, so within one profile nothing is lost halfway. Items that leave the profile for the world still wait for the durable confirmation of TRANSACTION-SPEC 4.5.

**Stash deposit and withdraw.** TRANSACTION-SPEC 3.2 listed them as kind (a), because carried items and stash were two records. In the ledger they are one `move` in one record with no delta. There is nothing to recover: either the snapshot holds the move or it does not. A request that is sent twice carries an old revision and is refused. So they leave the list of journaled operations.

**Reservations.** Owner decision 2026-12-25: a reserved item is marked, not removed. The entry stays in the ledger with id, `secured` and attributes and carries a mark that names the run; a marked entry cannot be moved, consumed, split, merged or traded. `reserve` of the transaction core takes the reserved amount out of `Value.counts`, so the counts derived from the ledger must then leave marked entries out, which keeps the equality. A release removes the mark; a loss removes the entry. Nothing of this is built: the mark and its effect on the counts come with slice 4.

## Later operations

- `secured` is set by the extraction operation (slice 4), when a run ends well.
- Attributes are changed by repair, enchant and wear operations (slice 4). Repair and enchant are journaled, wear is not.

Both are new operations with their own rules. A caller must not imitate them with consume and grant, because that would change the identity of the item.

## What happens to the existing parts

| Part | Fate |
| --- | --- |
| Vendor `Inventory` | count projection of the ledger (slice 3) |
| `GridInventory` (BB-059) | stays pure geometry |
| `GridOwner`, `InventoryGate` (BB-059) | rules and view of the carried entries, no state (slice 3) |
| `EquipmentCore` | stays the slot rules |
| `EquipmentOwner` | rules of the worn entries, no state (slice 3) |
| Settlement operation list | stays until slice 4 folds it into the journal |
| `ExpeditionStash`, `GroundBagCore` and its service | custody of owned items moves onto the ledger in slice 4; a bag in the world stays session-only (ADR 0021) |
| `InventorySchema` v2 | only a source for the import of old data |
| Stash instances in the camp record and the envelope | become `stash` entries: the envelope in slice 2, the live paths in slice 4 |
| `WeaponInstances` records | become entries with attributes in slice 4 |
| `ItemRules.Condition` | stays the condition rules; its operation list is not stored |

## Slices

1. The pure ledger with tests. Done.
2. The profile envelope holds the ledger and imports the old inventory and stash into it. Done, unwired. The profile field is `Items`. A profile with a second item authority (`Inventory`, `EquippedTools`, `Value` or an instance in the camp stash) is refused. A load checks only the structure, so a changed catalog locks nobody out. The import keeps every unit: what does not fit the entry limit stays in one oversized stack, and data the ledger cannot hold unchanged refuses the import. No slot is guessed from the old tool list, and the starter-kit clamp is not applied. Details: [TRANSACTION-SPEC](../evaluation/TRANSACTION-SPEC.md) 7.4.
3. The live port changes items only through the ledger. This includes the vendor systems that call the vendor inventory directly: crafting, harvesting, combat and quests.
   - **3a, shadow (done, removed by 3b).** `LedgerShadow` kept an `ItemLedger` record and an independent count map per player beside the live inventory. Both were fed by the observed operations: the vendor inventory (its transaction and its clear), every state write of `EquipmentOwner`, and the hand-over of the load overflow. After each change they were compared with the vendor counts and with the grid, each plus worn pieces, overflow and quarantine. A difference was warned as `[ledger-parity]` and followed by a counted reseed. It compared totals only: places, slots, `secured`, attributes and stack identity were not shadowed.
   - **3b, part A, building blocks (done).**
     - `LedgerStore` (`src/server/LedgerStore.luau`) holds one frozen record per player. `plan` answers a token bound to the player, the generation of the player and the record table. `commit` needs all three, otherwise it refuses and changes nothing. A forget and a restore raise the generation.
     - `LedgerGridOps` (`src/server/LedgerGridOps.luau`) turns the next carried grid into one batch. The caller must declare what it did: all units created and all units destroyed per item (gross, not the difference) and every transfer by id: equip, unequip into a named cell, or the removal of a worn piece that does not pass the grid. Units or ids that the declaration does not explain refuse the change. A piece that is put on or taken off keeps its entry. The flat extra fields of a grid stack and the attributes of an entry convert both ways; a value the ledger cannot hold refuses.
   - **3b, part B, switch (done in code, Lune only; the Studio play evidence is still open).** The ledger is the only writable authority for carried and worn items. The stash, the weapon records and the bags follow in slice 4. Nothing is saved.
     - Evidence before the switch. The shadow of 3a in Studio play: 329 player summaries, 0 mismatches, 0 errors, 0 `[ledger-parity]` warnings. Cost in Studio (Edit mode) of `LedgerStore` plan plus commit, a grant into the carried grid, p95 at 10/30/60/300/1023 entries: 0.18/0.31/0.34/0.94/2.71 ms.
     - `InventoryGate` holds no state. It derives grid, totals and worn pieces from the record and turns every change into one batch. The vendor slots, the weight and the hotbar are a projection.
     - Order of every change: plan, write the projection, commit, then the events, without a yield in between. After any failure `Inventory.reproject` rebuilds the slots from the ledger. There is no rollback of the ledger.
     - A craft, a basket and an equip with a swap are one batch each. `EquipmentOwner` holds no state, and there is no list of pieces in limbo any more.
     - The Port owns the life of a record. `Port.replace` creates it, `Port.forget` ends it for good. Without a record every read is empty and every write refuses. A late `Port.replace` answers nil.
     - `Port.replace` is a full reseed in steps, not one batch: clear, add, then the worn pieces leave. Units are conserved at every step.
     - The Port keeps the overflow and quarantine of the last load (`loadRests`). These are leftovers to hand on, not owned items.
     - Instance ids are a GUID of the server plus a counter.
     - `LedgerShadow` is deleted. In Studio the Port compares the slots with the ledger after each changing call, warns `[ledger-parity]` and repairs the slots.
4. Stash, weapon records, ground bags and the loss of a run move onto the ledger.
5. ProfileStore persistence, the fault matrix, Studio tests approved by the owner. Only then are saves turned on.

No slice may leave two writable item authorities behind.

## Alternatives

- **Save the counts and rebuild the rest.** Rejected: identity, `secured`, durability and layout would be lost or kept in a second record.
- **One record per container with transfers between them.** Rejected: every deposit becomes a transaction with two sides and needs its own recovery.
- **Journal every change.** Rejected: at most 512 operation records are kept for more than 24 hours. Ordinary looting would fill them, and every record costs a save and a read.

## Consequences and limits

- At most 1024 entries, 16 operations per batch by default and 256 for a live change, 1,000,000,000 units per item and 1,310,720 JSON characters per record. The size is half of what the profile limit leaves beside the transaction section. 1024 entries without attributes always fit; attributes share the rest.
- The caller supplies ids. The ledger refuses an id that is present or was used earlier in the same batch. It cannot know an id that was consumed long ago, so the id source must never repeat one.
- The ledger does not check who asks, distance, rate or the revision a client saw. The port does.
- The hash of a transaction binds counts, not instance ids. Before repair or enchant is journaled, its terms must name the entry.
- A stash that is already overfull stays legal and can only shrink, like the overflow of the camp record.
- Every batch copies and checks the whole record. The engine measurement of slice 3b covers plan and commit of the store, not the whole way through the grid and the slots. The tests print that way too, but only from Lune.
- The translator sees units, not reasons. Units that were destroyed and created inside one surviving stack cannot be seen in the grid. It accepts them up to what the surviving stacks can hide.

## Verification

`tests/shared/ItemLedgerCases.luau` runs with the real `GridInventory`, `EquipmentCore`, `ItemRules`, item catalog and transaction core: every operation, refusals that leave the input unchanged, a seeded conservation test, limits, garbage input and a guard that only the store, the translator, the gate and the Port name the module. `tests/shared/LedgerStoreCases.luau` and `tests/shared/LedgerGridOpsCases.luau` cover the store and the translator: seeded play on the real grid; refusals; stale, forgotten and restored plans; and guards that there is one creation, one commit and no second place for an item. `tests/shared/PortBehaviourCases.luau` covers the switch on the real Port with fakes: a recorded play whose answers, counts, cells and worn pieces are equal before and after the switch; faults in the plan, the commit and the slot writes for every change; the life of a record with the real vendor setup of a player; every item in every slot; and the largest batches (61 of 256 operations). `tests/shared/ProfileEnvelopeCases.luau` covers slice 2 with the real ledger: refusals, a seeded import without loss, id collisions, limits and the size of a full profile. No Studio run of slice 3b and no save.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0027-keep-every-owned-item-in-one-ledger.md)
