# Player profile load gate (#12 slice 1a, BB-061)

Status: slice 1a implemented, Lune tests plus a static wiring scan only. No Studio run. Read-only: saves stay OFF, no ProfileStore wiring (see below), no write path. **This slice does not close SC-01 or SC-07** ([architecture review](SURVIVORCORE-ARCHITECTURE-REVIEW.md)); it only provides the gate that slice 1b consumers must check.

## Design

- `src/server/PlayerLoadGate.luau` (pure, no Instance or service access, no requires). Per UserId: `Loading -> Ready | Failed`, forward-only. `begin(key)` returns a ticket (new generation; a re-begin supersedes the old ticket). `complete(key, ticket, outcome)` returns true only for the current ticket while `Loading`; otherwise it returns false and changes nothing. `release(key, ticket)` clears the entry and ignores stale tickets. Queries: `state`, `isReady`, `canSave`, `isPending`.
- Outcome mapping: `data` and `none` (new player) -> Ready, canSave true. `unavailable` (DataStore API known unavailable, Studio only) -> Ready with canSave false in Studio, Failed elsewhere. `error` (retries exhausted), `invalid` (stored value is not a table) and `timeout` (watchdog) -> Failed, canSave false. `cancelled` (player left) -> no transition, nothing applied. canSave is true only for `data` and `none`; with saves OFF it is advisory.
- `loadWithRetry`: at most 3 attempts, waits 1 s then 2 s (injected `sleep`). The store is obtained inside each attempt, so a brief `GetDataStore` failure at startup is retried and cannot kick every player. It stops as soon as `isActive()` is false (ticket used up by the watchdog or player left), so no DataStore budget is spent after a timeout, and no attempt starts after the deadline. `unavailable` is reported only after exhaustion when the existing startup probe failed in Studio.
- Shape check: before `complete()`, a stored table goes through the injected `validate` (wiring: `PlayerLoadGate.validateProfileShape`), called under `pcall`. Missing and unknown fields are allowed. A known field of the wrong type (`Inventory`/`EquippedTools` not a table, `Race` not a string, equipped entries neither string nor finite number), a NaN or infinite number in `Inventory`, or a `Position` without three finite numbers makes the record `invalid`; a throwing validator also counts as `invalid`. Invalid is Failed, canSave false, never applied and never overwritten.
- `run`: publishes `Loading`, arms the watchdog (`schedule(LOAD_DEADLINE_SECONDS = 6, ...)`, production `task.delay`), reads, and applies data only if `complete()` returned true, with no yield in between. Order on Ready: apply data (`HasSavedRace` + bridges), then `EldoriaCanSave`, then `EldoriaLoadState = "Ready"` last. On Failed: `HasSavedRace = false`, `EldoriaCanSave = false`, `EldoriaLoadState = "Failed"`, then `Player:Kick` only when not `RunService:IsStudio()`. A result that arrives after the timeout finds a consumed ticket and is thrown away.
- Apply failure (fail closed): `apply` runs under `pcall`. If it throws, or returns anything but a result with `ok == true`, `gate.fail(key, ticket, "apply")` moves the current ticket `Ready -> Failed` with canSave false (a stale ticket is ignored, a second call changes nothing), then `HasSavedRace = false` unless the race bridge fired, `EldoriaCanSave = false`, `EldoriaLoadState = "Failed"` and `onFailed("apply", result)` (warning with stage, fired counts and error; Kick outside Studio). Ready is never published after an apply error. This holds for a part-way failure too: any apply error ends Failed. `run` returns the apply result as its third value.
- `applyLoadedProfile(data, deps)` (pure, in the gate module): first prepares everything that can throw (race applicability: bridge present and RaceData id valid, with a warning on reject; equipped list; position with three finite numbers via the injected `makeVector`), then sends under `pcall` in order: inventory, race, equipped tools, then the teleport scheduling (`CharacterAdded` hook; the 30 s disconnect is armed only for a real connection). The first failure stops and is reported as `{ ok = false, fired = { inventory, race, equipped }, stage, err }`. `HasSavedRace` is set once, after the race send returned: true only if the race was sent. A prepare failure sends nothing.
- Partial send: if the race was sent and a later step fails (for example an equipped tool), `HasSavedRace` stays true and the gate still fails closed (Failed, kicked live). In Studio such a session continues without saves but with the race that was already sent.
- `BindableEvent:Fire` only means "sent", never "handled". `Ready` therefore never claims the data was applied by the bridge handlers.
- Wiring (`EldoriaPersistence.server.luau`): `player.AncestryChanged` is connected first and releases the ticket on leave; `player.Parent == nil` is checked before the first yield; players already in the game load via `task.spawn`. The script only supplies real dependencies (`Vector3.new`, bridge senders, `task.spawn`/`task.delay`, `WaitForChild`, `PivotTo`) and has no direct bridge `Fire` of its own.

## Relation to ProfileStore

ProfileStore is adopted on `main` but not wired (ADR-0019, DR-017). This gate does not depend on it. In #12 the gate is meant to front the real profile loader: the loader replaces the injected read, while the gate keeps the Loading/Ready/Failed state, the watchdog, the shape check and the fail-closed apply. Source files do not mention ProfileStore; a guard on `main` allows the name only in `ProfileStore.luau`.

## Evidence

- Lune (`tests/shared/PlayerLoadGateCases.luau`, fake clock and scheduler): transitions, idempotency, stale tickets, outcome table live vs Studio, canSave rules, cancelled, retry counts and waits, exhaustion, stop on inactive, deadline, invalid data, late result after timeout discarded, success before the deadline with watchdog no-op, leave mid-load. Apply failure: `fail()` current ticket only, stale ignored, idempotent; apply throws or fails part-way -> Failed, canSave false, attributes Failed, Ready never published; after `fail()` a watchdog and a release publish nothing and apply nothing; corrupt, NaN or infinite `Position` and wrong field types -> invalid; throwing validator -> invalid; valid and missing-field records pass. `applyLoadedProfile`: race sent only when applicable, `HasSavedRace` true iff sent, missing bridge and invalid race id warn and send nothing, prepare failure sends nothing, race send throwing after inventory -> partial with `race = false`, equipped count on a part-way failure, 30 s disconnect only for a real connection.
- Static scan only (not executed): the Roblox wiring in `EldoriaPersistence.server.luau` — attribute names and order, `task.delay` with the 6 s constant, `Kick` guarded by `not RunService:IsStudio()`, the `task.spawn` loop, `AncestryChanged` before `begin` and the run, store obtained inside the attempt, `applyLoadedProfile` called only from the apply callback, the validator passed, no direct bridge `Fire`, no write calls.

## Residual risks of slice 1a

- Bridges are deferred `BindableEvent`s: `EldoriaLoadState = "Ready"` does not prove `EldoriaSetInventory` / `EldoriaSetRace` / `EldoriaEquipTool` have already applied the data. The deferred bridge handlers are unchecked: an error inside a handler is not seen by the gate.
- A `GetAsync` that returns after the timeout cannot apply data; that player is Failed (kicked live) even though the read succeeded.
- In Studio, Failed and `unavailable` sessions continue without saves, and without the saved race only when the race bridge did not fire (`HasSavedRace = false`).
- Closed in 1a: an exception inside `apply` (for example a corrupt saved `Position`) no longer leaves the gate Ready with `EldoriaLoadState = "Loading"`; the shape check rejects such records before apply, and any remaining apply error fails closed.
- The client race UI waits up to 8 s for `HasSavedRace`; with a 6 s deadline it is set in time, but this was not observed in Studio.

## Handoff: slice 1b consumers (not done)

Each must refuse or defer mutations until `EldoriaLoadState == "Ready"` and must not overwrite loaded data:

1. Default inventory on join: `EldoriaServer.server.luau` `onPlayerAdded` -> `replaceInventory(...)` (~1041-1048) runs before the load and races the `EldoriaSetInventory` bridge.
2. Starter kit on `EldoriaRaceChanged` (~942-962).
3. Race selection: `EldoriaRaceSystem.server.luau` `SelectRace` (~339-357) and the `EldoriaSetRace` bridge handler (~388-391) that fires `EldoriaRaceChanged`.
4. Pickups and chest loot bridges (`EldoriaServer` ~974-990) grant items during `Loading`.
5. `Port.replace` via `replaceInventory` overwrites the session inventory, including pre-load mutations (SC-07).

Also open for #12 after 1b: one profile authority with session fencing, a durable write path, migration and restart tests (SC-01).
