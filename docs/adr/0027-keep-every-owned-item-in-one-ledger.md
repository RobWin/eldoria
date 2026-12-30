# ADR 0027: Keep every owned item in one ledger

**Status:** Proposed. The direction is the owner's choice (chat, 2026-12-25): player items move straight to the final bookkeeping, and that bookkeeping is the only item authority before saving is enabled. Slices 1 (the pure module) and 2 (the profile envelope holds it) are implemented and tested with Lune only. Slice 3 is implemented: the ledger is the only writable authority for carried and worn items (3b), after a time as a Studio-only shadow (3a, removed). Slice 3b is tested with Lune; its Studio play evidence is still open. Slice 4a (the settlement chest) is implemented and tested with Lune only. Slice 4b-1 (weapon attributes, pure code) is implemented, not wired and tested with Lune only. The rest of slice 4 and slice 5 are open. Saves stay OFF.

## Context

What a player owns is spread over several places today: the vendor count ledger and the grid beside it ([ADR 0022](0022-grid-inventory-with-footprints-and-capacity-gate.md)), the worn pieces in `EquipmentOwner`, the stash instances in the Settlement section and in the unwired camp record, the weapon records in `WeaponInstances`, the custody lists of `ExpeditionStash` and the baskets of ground bags. Each hand-over between two of them can lose or double an item once a save lands in between. Most of them hold counts, so an item has no stable identity ([FR-005](../../sys42/spec/wiki/functional-requirements/FR-005-identify-and-own-equipment.md)).

The transaction core works on a `Value` of `revision` and `counts`. How it maps onto the inventory was open ([TRANSACTION-SPEC](../evaluation/TRANSACTION-SPEC.md) 3.6 (a) step 3 and 7.4).

## Decision drivers

FR-005, FR-112; QR-001 (conserve items), QR-002 (recover), QR-005 (reject unauthorized mutations), QR-014 (reproducible tests). Issue [#12](https://github.com/RobWin/eldoria/issues/12).

## Decision

1. **One record.** `ItemLedger` (`src/shared/Eldoria/ItemLedger.luau`) holds one list of entries for everything a player owns. Every entry has a stable `instanceId`, an item id, a quantity, a `secured` flag and a location: `carried`, `equipped` with a slot, or `stash`. A single unit may carry bounded attributes such as its durability.
2. **Counts are derived.** `counts(record)` adds up all locations. It is the `Value.counts` of the transaction core, `revision` is its `Value.revision`. Neither is stored a second time.
3. **Changes are batches.** A list of operations (grant, consume, move, equip, unequip, split, merge, set-attributes) applies together or not at all and raise the revision by one. Places, slots and stack sizes are judged on the end state, so a swap with a full grid or an occupied slot works. There are three limits. 16 operations is the default and the limit of a journaled transaction. A live change that is not journaled may ask for more, at most 256. The system itself has a third limit of 2048 (every entry out and every entry in) for a whole stash that arrives or leaves; only the bulk half of `LedgerStore` uses it. A longer batch is refused, never cut into parts.
4. **`secured` is not a place.** Moving, wearing and splitting keep it, and only entries with an equal flag merge. No operation changes `secured` yet. Attributes are replaced as a whole by `set-attributes` (slice 4b-1), only on a single unit; every other operation keeps them.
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
- Attributes are changed by repair, enchant and wear (slice 4). All three write the result with the one operation `set-attributes` (instance id and the complete new attributes), which exists since slice 4b-1. The rules of repair, enchant and wear stay in `ItemRules`. Repair and enchant are journaled, wear is not. The operation carries no expected revision and no replay key (decision 6): a stale plan is refused by `LedgerStore`, a repeated request by the journal.

A caller must not imitate them with consume and grant, because that would change the identity of the item.

## What happens to the existing parts

| Part | Fate |
| --- | --- |
| Vendor `Inventory` | count projection of the ledger (slice 3) |
| `GridInventory` (BB-059) | stays pure geometry |
| `GridOwner`, `InventoryGate` (BB-059) | rules and view of the carried entries, no state (slice 3) |
| `EquipmentCore` | stays the slot rules |
| `EquipmentOwner` | rules of the worn entries, no state (slice 3) |
| Settlement section | revision, workbench level, capacity and the operation list; no items since slice 4a. The operation list stays until the journal replaces it |
| `ExpeditionStash`, `GroundBagCore` and its service | custody of owned items moves onto the ledger later in slice 4; a bag in the world stays session-only (ADR 0021) |
| `InventorySchema` v2 | only a source for the import of old data |
| Stash instances in the camp record and the envelope | become `stash` entries: the envelope in slice 2, the live chest in slice 4a |
| `WeaponInstances` records | stay the owner of the weapon condition until slice 4b, then become attributes of the entries |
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
   - **4a, settlement chest (done in code, Lune only; no Studio run).** What lies in the chest are entries with the location `stash`. `SettlementSession` keeps no content; `Settlement` computes capacity, caps and view from the entries.
     - Deposit, withdraw, a price and taking off the worn pieces for a departure are one plan and one commit each. A refusal moves nothing. The ways to give materials back and the partial results are gone. The operation list of the session still answers a repeated request.
     - Every change that touches a carried or worn item goes through `InventoryGate`. The gate plans the grid, the session plans the stash entries, and the translator refuses the batch unless both differ by exactly the amount. A whole stack that moves keeps its id and attributes.
     - The bulk half of `LedgerStore` is a second object that only the Port holds. It takes a whole arrival or empties the chest, and refuses every operation that names or creates a carried or worn entry.
     - The stash takes at most 896 entries, so 128 stay free for the grid and the slots. The capacity of a player is checked by `Settlement` on the planned chest. An overfull chest stays legal and can only shrink.
     - An arrival waits until the record exists and its commit succeeds. It is never dropped; it ends with the session, like the chest. If the player leaves for another place first, it travels with its weapon records, stage and workbench level. Three arrivals that the ledger would refuse for ever have a rule: too many units stay in oversized stacks; a full stash folds stacks of one item; an item without a size or stack limit lies in the chest until the catalog is repaired. Items unknown to this version are reported and left out.
     - When the chest cannot be emptied after a departure, it stays locked, because its content is already on the way.
   - **4b, weapon records (open).** Durability and rolls become attributes of the entries.
     - **4b-1, building blocks (done in code, Lune only; not wired).** Nothing in the running game calls them; `WeaponInstances` still owns the live condition.
       - `ItemLedger` has the operation `set-attributes`. The bulk half of `LedgerStore` refuses it.
       - `makeRules` accepts `attributeRules`, one optional rule per item id. `WeaponInstances` supplies one for every weapon and shield row: the fixed keys `rarity`, `damageRoll`, `durability`, `maxDurability`, `rev` and optional `enchant`, with bounds that do not depend on the catalog. A shield has the fixed `damageRoll` 1. Attributes stay optional, and reading a record stays structural.
       - `toAttributes` and `fromAttributes` of `WeaponInstances` convert a weapon record and check the exact catalog ranges. The instance id of the entry replaces the uid, and `rev` is the revision of the condition. The operation list of the condition is dropped on purpose. Any other state the attributes cannot hold is refused.
     - **4b-2 preparation, removal order (done in code, Lune only; unwired).** `InventoryGate`, `GridOwner` and `GridInventory.removeQuantity`/`simulate` accept an optional `worse(a, b)` comparator on grid entries through the context (`worse` is copied by both context whitelists). Without it the order is unchanged: smallest stack, then highest instance id, secured skipped. `WeaponInstances` offers `api.worse`: units without valid attributes are one class that goes first (as at the cap in `ensureForOwned`), then broken, lower rarity, lower roll; items without a weapon row compare equal. Ties fall back to the old order. No production caller passes it yet.
     - **4b-2 step 1, attribute batches through the gate (done in code, Lune only; unwired).** `InventoryGate.planAttributes` sets the attributes of single units and can remove carried units (a repair kit) in the same batch. An empty request, an unknown unit and a unit the removal would use up are refused before the ledger is asked. A commit that only sets attributes raises the revision of the record, but not `gate.revision`, the number the client sends back: wear in combat would otherwise turn every inventory command stale. The gate counts the skipped batches per record table; a record from a bulk change or a restore starts at zero, so the client number can jump forward but never back. Stale plans are still found by the record.
     - **4b-2 step 2, instance hook in the gate (done in code, Lune only; unwired).** `InventoryGate` accepts an optional `ctx.instances.open(player, origin)`, a draft with `claim`, `depart`, `check` and `settle`. The gate plans the batch, compares the two records by id and location, and asks only about units that become carried from nowhere or from the chest (`claim`) and entries whose id is gone from every location (`depart`). Claimed attributes are added to the same batch as `set-attributes`. A claim without an answer never refuses, so `fitCount` still holds; a unit that already has attributes is not claimed and keeps them. Taking off, depositing and layout changes do not ask. At commit `check` runs before the ledger and refuses like a stale plan; `settle` runs once after it, and a raise there is only warned. A draft advances the serials of its pools first, with plain writes. The bulk half, `forget` and `restore` of `LedgerStore` bypass the hook; the cutover has to move the pools there itself.
     - **4b-2 step 3, chest import with records (done in code, Lune only; unwired).** `SettlementSession` accepts an optional `unitAttributes(itemId, raw)`. With it the weapon records of an arrival become attributes in the same commit as the units, and `importWeapons` is not called; without it nothing changes. Only items with `maxStack` 1 take them. A bad record is dropped with one warning per arrival and its unit arrives without attributes. With more records than units the newest stay, in their order. The chest takes new ones up to 128 entries with attributes (`Settlement.MAX_IMPORT_UNITS`, one limit for weapons and shields together); units beyond it arrive without. A waiting arrival keeps its records as they came. In a section such an entry is marked (`unique`): nothing grows or folds it, and marked units of an arrival are created before everything else, also above 500 stacks. If too few unmarked stacks are left to fold, a chest stays above the limit asked for. `Port.stashEntries` hands out the attributes as copies. `Settlement.withdraw` takes marked units first (newest first) and plain stacks after them, so a recorded unit is what leaves; without marked units the order is unchanged. Still open for the cutover: a departure exports item counts and `exportWeapons`, so the attributes of the chest itself do not travel yet.
     - **4b-2 step 4, leaving with a record and changed catalogs (done in code, Lune only; unwired).** `EquipmentOwner` and `InventoryGrants` accept an optional `mayLeave({ instanceId, itemId, quantity, extras })`. It is asked only for a piece with attributes, after the starter check, and only `true` allows. Without it nothing changes: `takeWorn` and `dropStack` refuse such a piece, and a hardcore death drops it with a warning that its attributes are stripped. A part of a stack with attributes never leaves. The basket does not carry the record, the instance hook of step 2 (`depart`) does, so `mayLeave` may only be passed together with it. `WeaponInstances` offers `normalize(itemId, attributes, def)` for attributes from an older catalog: the durability keeps its share of the maximum (0 stays 0, anything else stays at least 1), the damage roll is clamped into the current range, and rarity, `rev` and enchantment stay. Because of the clamp, a large buff puts every old weapon at the lowest roll of the new range. Damaged attributes are refused, not repaired.
     - **4b-2 step 5a, condition on the entries (Lune only, unwired).** `WeaponLedger` (`src/server/WeaponLedger.luau`) is the successor of the record store in `WeaponInstances` for the reads, the swing, wear and repair. It holds no item state: a view is built from the attributes of an entry on every read, normalized to the current catalog, and written back as one `planAttributes` batch. The view has the shape of a weapon record; its uid only passes the validation and is never an identity. A repair takes the kit and raises the durability in the same batch. A refused or raising plan or commit changes nothing, tells no notice and is warned once per player, action and code. The commit is injected and must be the one of the Port, which also writes the slots. Only a worn shield wears. Difference to the live store: a swing remembers the instance id, so a melee hit that lands after its sword was dropped and taken up again no longer wears it, because it comes back as a new entry. Still open: new rolls, the pools of dropped weapons, and the cutover itself, with one known blocker: a thrown spear does not wear here, because SurvivorCore Combat.luau commits the throw (~1304) before landHit (~1328) and wearHit finds no entry, while the live store wears the bag's record. Parts B/C must wear the bag's record after `depart` has taken it, once, and still tell the low/broken notice.
   - **Remaining (open).** Ground bags, the loss of a run, the reservation mark and `secured`. Stash entries carry `secured = false` for now; the settlement rules treat what lies in the chest as secured.
5. ProfileStore persistence, the fault matrix, Studio tests approved by the owner. Only then are saves turned on.

No slice may leave two writable item authorities behind.

## Alternatives

- **Save the counts and rebuild the rest.** Rejected: identity, `secured`, durability and layout would be lost or kept in a second record.
- **One record per container with transfers between them.** Rejected: every deposit becomes a transaction with two sides and needs its own recovery.
- **Journal every change.** Rejected: at most 512 operation records are kept for more than 24 hours. Ordinary looting would fill them, and every record costs a save and a read.

## Consequences and limits

- At most 1024 entries, 16 operations per batch by default, 256 for a live change and 2048 for the bulk half, 1,000,000,000 units per item and 1,310,720 JSON characters per record. The size is half of what the profile limit leaves beside the transaction section. 1024 entries without attributes always fit; attributes share the rest.
- The caller supplies ids. The ledger refuses an id that is present or was used earlier in the same batch. It cannot know an id that was consumed long ago, so the id source must never repeat one.
- The ledger does not check who asks, distance, rate or the revision a client saw. The port does.
- The hash of a transaction binds counts, not instance ids. Before repair or enchant is journaled, its terms must name the entry.
- A stash that is already overfull stays legal and can only shrink, like the overflow of the camp record.
- Every batch copies and checks the whole record. The engine measurement of slice 3b covers plan and commit of the store, not the whole way through the grid and the slots. The tests print that way too, but only from Lune.
- The translator sees units, not reasons. Units that were destroyed and created inside one surviving stack cannot be seen in the grid. It accepts them up to what the surviving stacks can hide.

## Verification

`tests/shared/ItemLedgerCases.luau` runs with the real `GridInventory`, `EquipmentCore`, `ItemRules`, item catalog and transaction core: every operation, refusals that leave the input unchanged, a seeded conservation test, limits, garbage input and a guard that only the store, the translator, the gate and the Port name the module. `tests/shared/LedgerStoreCases.luau` and `tests/shared/LedgerGridOpsCases.luau` cover the store and the translator: seeded play on the real grid; refusals; stale, forgotten and restored plans; and guards that there is one creation, one commit and no second place for an item. `tests/shared/PortBehaviourCases.luau` covers the switch on the real Port with fakes: a recorded play whose answers, counts, cells and worn pieces are equal before and after the switch; faults in the plan, the commit and the slot writes for every change; the life of a record with the real vendor setup of a player; every item in every slot; and the largest batches (61 of 256 operations). `tests/shared/ProfileEnvelopeCases.luau` covers slice 2 with the real ledger: refusals, a seeded import without loss, id collisions, limits and the size of a full profile. Slice 4a: the same three suites cover the bulk half, the stash batches and their limits (256/257, 896/897, 2048/2049); the `SettlementLedger` cases in `PortBehaviourCases` run the real session and settlement rules on the real Port and store: refused commits, waiting and travelling arrivals, the three special arrivals and a refused clear. `PortMovementCases` runs the journey with the real weapon records. No Studio run of slices 3b and 4a and no save.
