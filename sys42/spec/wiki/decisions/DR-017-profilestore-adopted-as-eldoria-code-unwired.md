---
id: "DR-017"
type: "decision-record"
title: "ProfileStore adopted as Eldoria code, unwired"
status: "draft"
created: "2026-12-21"
updated: "2026-12-29"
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
2. The upstream file was first copied byte-identically to `src/server/ProfileStore.luau` (commit 1) and then modified by Eldoria (commit 2, see Provenance). Licence text is `LICENSES/ProfileStore-Apache-2.0.txt`; provenance is in THIRD-PARTY-NOTICES.md.
3. Like ADR 0017 the code is Eldoria code. Patches are allowed, each in its own commit with a modification notice in the file and a recorded diff (Apache-2.0 section 4). Commit 2 is limited to lifecycle and import side effects (explicit start instead of work at `require`). Session-locking semantics are frozen: they are not modified without a new ADR.
4. The module is UNWIRED. Guards in `tests/shared/SurvivorCoreGuardCases.luau` allow exactly the path `src/server/ProfileStore.luau` to contain `SetAsync`/`UpdateAsync`/`RemoveAsync` (exact string compare) and fail if any other src file names or requires ProfileStore.
5. Save writes stay OFF because nothing requires the module and nothing calls `ProfileStore.Start()`. Upstream performed work on `require`; the modified file does that work only in `ProfileStore.Start()` (idempotent): in Studio a write to the `____PS` DataStore, a `RunService.Heartbeat` connection and a `game:BindToClose` hook. `ProfileStore.New` errors until `Start()` ran. `tests/shared/ProfileStoreLoadCases.luau` pins this under fakes (no real I/O).
6. No ADR 0010 requirement is claimed as met. Transactions, idempotency, fencing evidence for multi-profile changes, crash-at-each-transition tests, throttling, schema migration and offline recovery remain a #12 gate before any wiring, trade or purchase. BB-032 stays `target`.
7. ProfileStore's own Mock tests run only in Studio (upstream calls `game:GetService` at load) with Studio API access off, via `tests.project.json`; they belong to #12 and have not been run.
8. Per ADR 0017 there is no pin, hash or "unchanged" guard for this file.

## Alternatives considered

- Lyra as primary store: not selected (see decision 1).
- Custom store on raw DataStoreService: reimplements session locking, which is the part upstream already proves in production games.
- Keep comparing before choosing: delays the head start the owner asked for; the comparison evidence is still required before wiring.
- Place the file under `src/shared/` or a vendor folder: it must stay server-only; `src/server` and `src/server_storage` are the mapped folders that are not replicated to clients.

## Consequences

- `src/server/ProfileStore.luau` is excluded from stylua and selene (upstream formatting kept, modified only in recorded commits) and listed in the source inventory. Rojo maps it as a ModuleScript in ServerScriptService; it does nothing until `ProfileStore.Start()` is called.
- Apache-2.0 obligations: keep the licence text, state changes in modified files, no upstream NOTICE file exists (checked at the pinned commit).
- Persistence of the current game is unchanged (read-only legacy path, saves OFF). Release gates in AGENTS.md still apply.

## Provenance

Upstream https://github.com/MadStudioRoblox/ProfileStore, commit `45c9847cbcf1fc260369c50eb335aba7c35aecdd`, v1.0.3, Apache-2.0, reviewed 2026-12-21, no NOTICE file. Commit 1 was byte-identical to the upstream blob `5b196af86a1eafa2ad5e94ef9398c483e87704ed`. Commit 2 modified the file (git blob SHA `4bb5ec9a5ebe9a369e7e5dbe76563b9299d13add`); later commits (patches 2 to 4 below) modified it again. It no longer equals upstream and its git blob SHA is now `6f1481cb92148f41e71b8c9a7b9e591c2510eb05`. Modifications (Apache-2.0 section 4(b)): (a) a modification notice at the top of the file; (b) the import-time bootstrap (DataStore API access check including the Studio `____PS` write, `RunService.Heartbeat` update loop, `game:BindToClose` hook) moved unchanged into the new idempotent `ProfileStore.Start()`; (c) `ProfileStore.New` errors with "ProfileStore.Start() must be called before ProfileStore.New" until `Start()` ran; (d) `Start` added to the module type and the header API comment. Session locking, autosave and release logic are untouched.

Patch 2 (issue #12, commit "feat(persistence): single uncached raw record read in ProfileStore"; its `git show` is the recorded diff) adds only: (a) `ProfileStore:ReadRecordAsync(profile_key)`, which makes exactly one attempt and returns `record, nil` (`nil, nil` for an empty key) or `nil, error_message`; no template, no retry, no write. A live read passes `DataStoreGetOptions.UseCache = false`. It waits in the update queue of the key with the same session token as the saves, releases the queue also after an error, checks `IsClosing` again after the wait and reports API errors through `RegisterError` like other calls; (b) its entry in the explicit `Mock` table and in the module type, the header API comment and the extended modification notice. Existing functions, session locking, autosave and release logic are untouched. Lune evidence with fakes only.

Patch 3 (issue #12, commit "fix(persistence): raw record read survives a cancelled caller"; its `git show` is the recorded diff) changes only `ProfileStore:ReadRecordAsync`: the queued part (queue wait, read, queue release, `RegisterError`) runs on its own spawned thread, because a caller cancelled during the queue wait or `GetAsync` would otherwise never release its queue entry and block every later save of the key. The caller yields until that thread has stored the result; a resume from elsewhere does not end the call. It also reverts two accidental whitespace changes of patch 2 around `VersionQuery`. The queue code, session locking, autosave and release logic are untouched. Lune evidence with fakes only.

Patch 4 (issue #12, commit "feat(persistence): mandatory pre-save guard in ProfileStore"; its `git show` is the recorded diff) changes the save path. (a) `ProfileStore.New(store_name, template, check_save)` raises without a function `check_save` (the Start error still comes first). (b) `SaveProfileAsync`, the single path of autosave, `Save()`, release and shutdown, runs the guard inside the `UpdateAsync` transform, on every run and only when this server owns the session. The guard runs in its own coroutine; only `result.ok == true` passes; raising, yielding, any other answer and a `Data` that is not a table refuse (a non-table value raised before the release until now). (c) A refused save keeps the stored `Data`, `RobloxMetaData`, `UserIds` and message queue. `LastUpdate`, the release and the force-load hand-over happen as before: the session-locking semantics of decision 3 are unchanged. After the call succeeded the module warns and fires `Profile.OnSaveRefused(code, detail)` once per save; it does not count as a DataStore error. (d) `Profile:SetAsync()` checks after `OnSave`, writes a copy of the checked data, and on refusal raises without a write and without counting a save job. Lune evidence with fakes only.

## Limitations

Only Lune tests with fakes were run for the modified file; no Studio test, no fault injection and no integration with Eldoria profiles exist yet.

[proposal] A refused release drops the changes made since the last landed save: the lock is freed and the memory state is gone. The alternative, keeping the lock until the data is repaired, would change the session semantics and nobody would be there to repair it.

Open after patch 4: no backup of a refused or corrupt record; a new key is stored with the raw template without a check, so the wiring has to pass the profile of `envelope.create()` as the template and `envelope.checkSave` as the guard; a release retries forever on codes 103 to 105; the guard sees `Data` only, not the size of the whole stored value, `RobloxMetaData` or `UserIds`; the cost of the guard and its behaviour on a yield are not checked in Studio; `OnSaveRefused` can be missed when a release write lands but is answered with an error (the retry no longer owns the session and reports nothing).

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0019-profilestore-adopted-as-eldoria-code.md)
