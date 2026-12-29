---
id: BB-080
type: building-block
title: Item ledger
status: draft
created: 2026-12-25
updated: 2026-12-29
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[BB-032-persistent-profile-and-transaction-boundary]]", "[[BB-059-grid-inventory-and-capacity-gate]]", "[[BB-076-camp-record-and-settlement-migration]]"]
tags: ["building-block","inventory","persistence","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-005-identify-and-own-equipment]]", "[[FR-112-implement-recoverable-item-and-currency-transactions]]", "[[QR-001-conserve-items-and-gold]]"]
decisions: ["[[DR-021-keep-every-owned-item-in-one-ledger]]"]
uses: []
location: "src/shared/Eldoria/ItemLedger.luau; src/server/LedgerStore.luau; src/server/LedgerGridOps.luau; tests/shared/ItemLedgerCases.luau; tests/shared/LedgerStoreCases.luau; tests/shared/LedgerGridOpsCases.luau; tests/shared/PortBehaviourCases.luau"
state: current
superseded-by:
---

# Item ledger

## Purpose / Responsibility

One record of everything a player owns: carried, worn and stashed. Pure; nothing is saved. Since slice 3b of [[DR-021-keep-every-owned-item-in-one-ledger]] it is the only writable authority for carried and worn items, since slice 4a also for the settlement chest (location `stash`). `src/server/LedgerStore.luau` holds the live record of each player, `src/server/LedgerGridOps.luau` turns a change of the grid into ledger operations. The grid gate ([[BB-059-grid-inventory-and-capacity-gate]]) and the equipment owner plan every change on the record; the vendor slots are a projection. `EldoriaSurvivorCorePort` creates a record in `Port.replace` and ends it in `Port.forget`. Issue #12.

## Interfaces

`new()`, `apply(record, batch, rules, maxOps?)`, `check(record, rules)`, `counts(record)`, `attributesValid(attributes)`, `makeRules(deps)`. A record has a schema version, a revision and a list of entries; an entry has a stable id, item, quantity, `secured`, a location with optional slot or grid position, and bounded attributes on a single unit. `apply` takes 1 to 16 operations (grant, consume, move, equip, unequip, split, merge), or up to 256 (live) or 2048 (bulk) when the caller asks for it with `maxOps`, judges the end state and answers a new record with the count changes, or a stable code. `counts` spans all locations and is never stored. `makeRules` builds the rules from GridInventory, EquipmentCore and ItemRules, which are injected; the module has no requires.

`LedgerStore.new(deps)` answers the store and, with `bulkRules`, a separate bulk half. The store: `restore`, `forget`, `record`, `snapshot`, `plan(player, ops)`, `commit(player, token)`, `newId`. A token works once, and only for the player, the generation and the record it was planned on. The bulk half has only `apply(player, ops)`: up to 2048 operations on stash entries, nothing else; the Port alone holds it.

`LedgerGridOps.new(deps)`: `plan(record, state, declaration, maxOps?)`, `fromGrid`, `toGrid`. The declaration is mandatory: gross units created and destroyed per item, and named transfers (equip, unequip, removal of a worn piece, a worn piece into the stash). What it does not explain is refused. `planStash` moves one item between grid and stash, `stashImport` and `stashClear` build the bulk operations.

## Quality / Performance

No function changes its input or throws on bad data. Limits: 1024 entries, of them at most 896 in the stash, 1,000,000,000 units per item, 1,310,720 JSON characters. Tests run with the real rule modules and the real transaction core, with a seeded conservation test and garbage input. Every batch copies and checks the whole record; plan and commit of the store took 0.34 ms at 60 and 2.71 ms at 1023 entries (p95, Studio Edit mode). Tests on the real Port compare a recorded play from before the switch and inject faults into every kind of change.

## Open issues

Slices 3b and 4a are tested in Lune only; the Studio play evidence is open. Weapon records and ground bags are not in the live ledger yet (rest of slice 4). No operation changes `secured` or attributes yet. The unwired profile envelope (`src/server/ProfileEnvelope.luau`) holds the record as `Items`, its only item authority, and imports old inventories and stashes into it (slice 2); the unwired journal ([[BB-032-persistent-profile-and-transaction-boundary]]) can take it through an injected items adapter (Lune tests only); nothing wires the two. An imported stack may be larger than the catalog allows; it can only shrink. An id that was consumed earlier is not recognised, so the caller's id source must never repeat one. Reservations for a run (#3) will mark entries instead of removing them (owner decision, see the decision record); not built.
