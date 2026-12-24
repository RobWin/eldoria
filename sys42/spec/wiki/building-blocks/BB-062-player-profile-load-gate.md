---
id: "BB-062"
type: "building-block"
title: "Player profile load gate"
status: "draft"
created: "2026-12-21"
updated: "2026-12-22"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-032-persistent-profile-and-transaction-boundary]]"]
tags: ["building-block","persistence","current-architecture"]
parent: "[[BB-016-player-persistence-baseline]]"
drivers: ["[[FR-014-resume-saved-progression]]","[[FR-035-resume-after-a-normal-disconnection]]","[[QR-018-durable-recovery-of-confirmed-progress]]"]
decisions: []
uses: []
location: "src/server/PlayerLoadGate.luau; src/server/EldoriaPersistence.server.luau; src/shared/Eldoria/LoadReadiness.luau; tests/shared/PlayerLoadGateCases.luau; tests/shared/LoadReadinessCases.luau"
state: "current"
superseded-by: 
---

# Player profile load gate

## Purpose / Responsibility

Per-player profile load state Loading -> Ready | Failed (forward-only, keyed by UserId, ticket per load generation), a bounded read with retry (3 attempts, waits 1 s and 2 s) and a 6 s watchdog. Non-table saved data, records that fail the injected shape check (wrong field types, NaN or infinite numbers, a Position without three finite numbers), exhausted reads and timeouts are Failed; a result that arrives after the deadline or after the player left is discarded. Applying the data fails closed: any apply error, also part-way, moves the current ticket Ready -> Failed (`fail`), so Ready is never published after an apply error. Issue #12 slice 1a; read-only, saves stay OFF, no write path. It does not close SC-01; slice 1b consumers (pure decisions in `src/shared/Eldoria/LoadReadiness.luau`) treat only `EldoriaLoadState == "Ready"` as loaded (nil, Loading and Failed are not), which narrows SC-07 without Studio evidence.

## Interfaces

Pure module with injected read, sleep, clock, scheduler and validator. `applyLoadedProfile(data, deps)` prepares everything that can throw, then sends inventory, race, equipped tools and the teleport scheduling through injected senders, and returns `{ ok, fired = { inventory, race, equipped } }`; `HasSavedRace` is true only if the race was sent. If the race was sent and a later step fails, `HasSavedRace` stays true and the gate still fails closed. A bridge fire means "sent", never "handled": Ready never claims the data was applied. The persistence script supplies the real dependencies, publishes Player attributes `EldoriaCanSave` (bool) and `EldoriaLoadState` (`Loading` / `Ready` / `Failed`, set last) and kicks on Failed outside Studio.

## Relation to ProfileStore

ProfileStore is adopted on main but unwired (ADR-0019, DR-017). This gate does not depend on it; in #12 it is meant to front the real profile loader, which replaces the injected read.

## Quality / Performance

Current source responsibility. Lune tests with a fake clock and scheduler only; the wiring is checked by a static source scan. No Studio run. Design note: [load gate slice 1a](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/PLAYER-LOAD-GATE.md).

## Open issues

Slice 1b consumers are implemented (Lune tests and static guards only, Studio UNVERIFIED): Port inventory mutators refuse with `unavailable` until Ready, the join default inventory and the starter kit wait for Ready and never run on Failed, `SelectRace` refuses until Ready and always in a realm place; `Port.replace` and the three apply bridges stay ungated (they are the apply path). A missing persistence run leaves the state nil, so mutators stay closed (fail closed); Failed locks the session in Studio. The deferred bridge handlers are unchecked: an error inside a handler is not seen by the gate. The client race picker opens only at Ready and closes after a refused selection. The apply-failure risk (gate Ready while the load state stayed Loading) is closed in 1a.

The vendor bow release in `Combat.luau` spent ammo with `Inventory.remove`, outside the Port mutators. It is gated now by the require-free vendor `systems/LoadGate` (fail closed without a predicate; `Port.startCombat` installs `Port.isLoaded`). This path is latent in a live server: `Port.startCombat` enables the bow remotes only in Studio (`BowConfig`), and only the Studio-only bow test kit grants a bow. That kit runs in the sandbox, the hub and the realms (in the hub and a realm only for a join without a transit nonce, so not after a teleport), waits for Ready, never runs on Failed, and must be removed before #12 enables save writes. Lune only (`tests/shared/LoadGateCases.luau`); no Studio run.
