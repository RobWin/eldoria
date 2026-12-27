---
id: BB-080
type: building-block
title: Item ledger
status: draft
created: 2026-12-25
updated: 2026-12-27
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[BB-032-persistent-profile-and-transaction-boundary]]", "[[BB-059-grid-inventory-and-capacity-gate]]", "[[BB-076-camp-record-and-settlement-migration]]"]
tags: ["building-block","inventory","persistence","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-005-identify-and-own-equipment]]", "[[FR-112-implement-recoverable-item-and-currency-transactions]]", "[[QR-001-conserve-items-and-gold]]"]
decisions: ["[[DR-021-keep-every-owned-item-in-one-ledger]]"]
uses: []
location: "src/shared/Eldoria/ItemLedger.luau; src/server/LedgerShadow.luau; src/server/LedgerStore.luau; src/server/LedgerGridOps.luau; tests/shared/ItemLedgerCases.luau; tests/shared/LedgerStoreCases.luau; tests/shared/LedgerGridOpsCases.luau; tests/shared/PortBehaviourCases.luau"
state: current
superseded-by:
---

# Item ledger

## Purpose / Responsibility

One record of everything a player owns: carried, worn and stashed. Meant to become the only item authority before saves are enabled. Pure. The running game decides nothing with it and nothing is saved. Its only user in the game is the Studio-only shadow `src/server/LedgerShadow.luau` (slice 3a), which keeps a ledger and a count map per player beside the live inventory and warns when they differ from it. Two more modules are built on it but unwired (slice 3b part A): `src/server/LedgerStore.luau` holds the live record of each player, `src/server/LedgerGridOps.luau` turns a change of the grid into ledger operations. Until slice 3 of [[DR-021-keep-every-owned-item-in-one-ledger]] the vendor count ledger stays canonical. Issue #12.

## Interfaces

`new()`, `apply(record, batch, rules, maxOps?)`, `check(record, rules)`, `counts(record)`, `attributesValid(attributes)`, `makeRules(deps)`. A record has a schema version, a revision and a list of entries; an entry has a stable id, item, quantity, `secured`, a location with optional slot or grid position, and bounded attributes on a single unit. `apply` takes 1 to 16 operations (grant, consume, move, equip, unequip, split, merge), or up to 256 when the caller asks for it with `maxOps`, judges the end state and answers a new record with the count changes, or a stable code. `counts` spans all locations and is never stored. `makeRules` builds the rules from GridInventory, EquipmentCore and ItemRules, which are injected; the module has no requires.

`LedgerStore.new(deps)`: `restore`, `forget`, `record`, `snapshot`, `plan(player, ops)`, `commit(player, token)`, `newId`. A token works once, and only for the player, the generation and the record it was planned on.

`LedgerGridOps.new(deps)`: `plan(record, state, declaration, maxOps?)`, `fromGrid`, `toGrid`. The declaration is mandatory: gross units created and destroyed per item, and named transfers (equip, unequip, removal of a worn piece). What it does not explain is refused.

## Quality / Performance

No function changes its input or throws on bad data. Limits: 1024 entries, 1,000,000,000 units per item, 1,310,720 JSON characters. Tests run with the real rule modules and the real transaction core, with a seeded conservation test and garbage input. Every batch copies and checks the whole record; the cost in the engine is not measured. The seeded tests of the store and the translator run on the real grid, gate, grants, crafting and equipment modules.

## Open issues

No authority yet, and the shadow has not run in Studio. Slice 3b part B (the port changes items only through the store) is open and needs the engine measurement first. The shadow compares totals per item only, not places, slots, `secured`, attributes or identity. No operation changes `secured` or attributes yet. The unwired profile envelope (`src/server/ProfileEnvelope.luau`) holds the record as `Items`, its only item authority, and imports old inventories and stashes into it (slice 2); the journal does not use it yet. An imported stack may be larger than the catalog allows; it can only shrink. An id that was consumed earlier is not recognised, so the caller's id source must never repeat one. Reservations for a run (#3) will mark entries instead of removing them (owner decision, see the decision record); not built.
