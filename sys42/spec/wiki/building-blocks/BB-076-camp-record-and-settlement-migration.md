---
id: BB-076
type: building-block
title: Camp record and Settlement migration
status: draft
created: 2026-12-23
updated: 2026-12-25
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[BB-075-camp-definitions]]"]
tags: ["building-block","camp","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-036-store-and-retrieve-property-at-a-personal-settlement]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]"]
uses: []
location: "src/server/CampRecord.luau; tests/shared/CampRecordCases.luau"
state: current
superseded-by:
---

# Camp record and Settlement migration

## Purpose / Responsibility

One versioned camp record (schema 1) and the migration of the Settlement schema-1 section into it with no item loss. Pure, unwired, Lune only: nothing reads it at runtime, nothing is saved, there is no flag. Issue #131, plan in docs/CAMP-STASH-LAND-PLAN.md. Provisional until #12 and #20.

## Interfaces

Settlement and Hideout are injected as arguments and stay unchanged; the module has no requires. `fromSettlement(Settlement, section, Hideout?, hideoutState?)` checks the version first, then `Settlement.validate`, deep copies and checks the invariant against the source; it returns the camp or a quarantine result with a stable code, never repairs and never throws. `toSettlement(Settlement, camp, Hideout?)` is the inverse, returns the hideout next to the section and answers `not-representable-v1` for anything v1 cannot hold (level above 1, upgrades other than a contiguous workbench, another tier, unknown camp fields). `checkInvariant(camp, sourceSection?, Hideout?)` is a bounded walk (unique instance ids, quantities, secured flags, capacity unless overflow, ledger at most 32, contiguous workbench; with a source, same id keeps item, quantity and secured). Unknown v1 fields at section and stash level live under `legacy.section` and `legacy.stash` and are restored; instance and ledger unknowns stay in place. The record has no placed, land or tabs field yet.

The optional field `hideout` holds the purchased hideout (stage, revision, ledger) and is checked by `Hideout.validate`. Absent is the canonical form of a new hideout. `fromSettlement` takes the state as an optional input, and `toSettlement` returns it next to the section. From the campfire on, the stash capacity must be the grid size of the stage. A malformed state is `malformed-hideout`, a wrong capacity `hideout-capacity`. A hideout state without the injected module is `hideout-unavailable`, which is no data defect. The stash tier id stays `stash.t1` at every stage.

## Quality / Performance

Tests cover a 20-stack fixture, colliding unknown names at all four levels, overflow, workbench 1 to 3, import ledger entries, a legal v1 section at exactly 16384 visits and table depth 12, negatives, and a seeded fuzz over real Settlement operations with a conservation check. Walk limits are slightly above v1's (depth 14, 16384 plus 64 visits, plus 132 for a full hideout). Hideout tests cover every stage, a house with 360 stacks, a stage raised by an import, malformed states and the largest record.

## Open issues

Not wired and not run in Studio. Mapping hideout stages to stash tier ids is open. The boot-time call and the save write belong to later issues (#132, #12).
