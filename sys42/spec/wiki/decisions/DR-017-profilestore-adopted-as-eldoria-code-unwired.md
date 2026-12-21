---
id: "DR-017"
type: "decision-record"
title: "ProfileStore adopted as Eldoria code, unwired"
status: "draft"
created: "2026-12-21"
updated: "2026-12-21"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: ["[[FR-004-build-a-persistent-settlement]]","[[FR-014-resume-saved-progression]]","[[FR-102-persistent-settlement-and-progression]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-006-support-accessible-multiplayer-performance]]","[[BB-032-persistent-profile-and-transaction-boundary]]","[[EIF-002-roblox-datastoreservice]]","[[DR-008-keep-transient-simulation-separate-from-durable-player-state]]","[[DR-015-survivorcore-adopted-as-eldoria-code]]"]
tags: ["decision-record","persistence"]
aliases: ["ADR-0019"]
kind: "architecture"
drivers: ["[[FR-004-build-a-persistent-settlement]]","[[FR-014-resume-saved-progression]]","[[FR-102-persistent-settlement-and-progression]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-006-support-accessible-multiplayer-performance]]"]
---

# ADR 0019: ProfileStore adopted as Eldoria code, unwired

**Status:** Accepted (owner decision, 2026-12-21). Amends [ADR 0010](0010-keep-transient-simulation-separate-from-durable-player-state.md) by narrowing "ProfileStore OR Lyra" to ProfileStore. Follows the approach of [ADR 0017](0017-survivorcore-adopted-as-eldoria-code.md). Adoption here means "the code is in the repository and owned by Eldoria"; it does NOT mean "wired" or "ADR 0010 is satisfied".

## Context

Issue [#12](https://github.com/RobWin/eldoria/issues/12) must replace the direct GetAsync/SetAsync profile path with one session-owning store before any trade or marketplace authority exists. ADR 0010 asked for a comparison of ProfileStore and Lyra under one fault matrix. The owner decided on 2026-12-21 to treat ProfileStore like SurvivorCore: copy it completely, adapt it later.

Issue mapping: FR-004 (persistent settlement), FR-014 (resume saved progression), FR-102 (delivery requirement for #2, persistent settlement and progression); QR-001, QR-002, QR-005, QR-006; building block BB-032 (persistent profile and transaction boundary, still `target`); decision projection DR-017; external interface EIF-002.

Reuse decision (docs/REUSE-STRATEGY.md): native DataStoreService is the base; ProfileStore is the proven reusable component for session ownership, selected over Lyra and over a custom store. Lyra stays a documented alternative only.

## Decision

1. ProfileStore is the selected persistence store. Lyra is not selected as the primary store: it is 0.x and its upstream warns against production use where data loss is catastrophic. A second profile framework is not added (ADR 0010: two frameworks split ownership).
2. The upstream file is copied byte-identically to `src/server/ProfileStore.luau` (commit 1). Licence text is `LICENSES/ProfileStore-Apache-2.0.txt`; provenance is in THIRD-PARTY-NOTICES.md.
3. Like ADR 0017 the code is Eldoria code. Patches are allowed, each in its own commit with a modification notice in the file and a recorded diff (Apache-2.0 section 4). The planned commit 2 is limited to lifecycle and import side effects (explicit start instead of work at `require`). Session-locking semantics are frozen: they are not modified without a new ADR.
4. The module is UNWIRED. Guards in `tests/shared/SurvivorCoreGuardCases.luau` allow exactly the path `src/server/ProfileStore.luau` to contain `SetAsync`/`UpdateAsync`/`RemoveAsync` (exact string compare) and fail if any other src file names or requires ProfileStore.
5. Save writes stay OFF only because nothing requires the module. Upstream performs work on `require`: in Studio a write to the `____PS` DataStore, a `RunService.Heartbeat` connection and a `game:BindToClose` hook. `tests/shared/ProfileStoreLoadCases.luau` records this as a baseline under fakes (no real I/O) that commit 2 must remove.
6. No ADR 0010 requirement is claimed as met. Transactions, idempotency, fencing evidence for multi-profile changes, crash-at-each-transition tests, throttling, schema migration and offline recovery remain a #12 gate before any wiring, trade or purchase. BB-032 stays `target`.
7. ProfileStore's own Mock tests run only in Studio (upstream calls `game:GetService` at load) with Studio API access off, via `tests.project.json`; they belong to #12 and have not been run.
8. Per ADR 0017 there is no pin, hash or "unchanged" guard for this file.

## Alternatives considered

- Lyra as primary store: not selected (see decision 1).
- Custom store on raw DataStoreService: reimplements session locking, which is the part upstream already proves in production games.
- Keep comparing before choosing: delays the head start the owner asked for; the comparison evidence is still required before wiring.
- Place the file under `src/shared/` or a vendor folder: it must stay server-only; `src/server` and `src/server_storage` are the mapped folders that are not replicated to clients.

## Consequences

- `src/server/ProfileStore.luau` is excluded from stylua and selene (verbatim until adapted) and listed in the source inventory. Rojo maps it as a ModuleScript in ServerScriptService; it does not run unless required.
- Apache-2.0 obligations: keep the licence text, state changes in modified files, no upstream NOTICE file exists (checked at the pinned commit).
- Persistence of the current game is unchanged (read-only legacy path, saves OFF). Release gates in AGENTS.md still apply.

## Provenance

Upstream https://github.com/MadStudioRoblox/ProfileStore, commit `45c9847cbcf1fc260369c50eb335aba7c35aecdd`, v1.0.3, Apache-2.0, reviewed 2026-12-21, no NOTICE file. Git blob SHAs of the copies equal the upstream blobs at that commit.

## Limitations

Only Lune tests with fakes were run for the copy; no Studio test, no fault injection and no integration with Eldoria profiles exist yet.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0019-profilestore-adopted-as-eldoria-code.md)
