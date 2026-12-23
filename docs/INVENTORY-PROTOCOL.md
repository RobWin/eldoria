# Inventory command protocol (slice P0 of G3/G4)

Status: protocol and pure validator (`src/shared/Eldoria/InventoryProtocol.luau`, tests in `tests/shared/InventoryProtocolCases.luau`). Since G3b-2B the `InventoryCommand` remote exists and the server pushes snapshots (see the G3b-2B status below; Studio UNVERIFIED). It lets a server worker (G3) and a client worker (G4) work in parallel on disjoint files. References: ADR 0021 (ground bags), ADR 0022 (grid inventory and capacity gate), `docs/INVENTORY-DESIGN.md`.

## Transport
ONE new RemoteEvent `InventoryCommand`, used in both directions. It is NOT created in P0. The G3 commit creates it and raises the remote-creation guard in `tests/shared/WorldGrantRulesCases.luau` from 3 to 4 in the same commit. The server owns the truth; the client sends intent and only predicts presentation.

## Client to server
Table `{ op, id, x, y, rot, n, rev, bagId, itemId }`; unknown keys are stripped by `validateCommand`. Types: `id` = stack instance id (string from `ctx.newId`, non-empty, length at most 64); `x`, `y` = 0-based integer cells (0..63); `rot` = 0 or 1; `n` = positive integer (1..9999); `rev` = integer 0..2^53-1; `bagId` = finite integer >= 1 (GroundBagService ids are incrementing numbers); `itemId` = non-empty string, length at most 64; `slot` = non-empty string, length at most 64 (only the shape is checked here, slot ids are validated on the server; the protocol stays require-free).

Frozen-contract extension (append-only, equipment slice): the ops `equip` and `unequip`, the CHECK `slot`, `MAX_EQUIPMENT = 16` and the optional snapshot field `equipment` are appended; no existing op, field or reject code changed and no reject code was added. Studio runtime UNVERIFIED (Lune tests only).

| op | required | optional | meaning |
|---|---|---|---|
| move | id, x, y, rot, rev | | move the stack to top-left cell (x, y) with rotation rot. Onto an occupied cell: merge only, no swap |
| rotate | id, rev | | rotate in place keeping the top-left cell |
| merge | id, x, y, rev | | merge into the stack at cell (x, y) |
| split | id, n, x, y, rot, rev | | split n off the stack into a new stack at (x, y) |
| drop | id, rev | n | remove the pinned stack (by instance id) and spawn a `drop` ground bag; n absent = whole stack |
| lootTake | bagId, itemId | n | take itemId from the bag the player has open (GroundBagService `takeEntry`, all-or-nothing through `addBasket`; NOT `pickupOne`; one entry at a time, never the whole container). n absent = the WHOLE entry; n (integer 1..9999, the same check as `drop`) = exactly n units, the entry is decremented by n and leaves the bag only at 0; n larger than the entry gives `not_found` and changes nothing. `full` changes nothing in both forms. A take with n is NOT idempotent: every accepted command takes its units once (no rev, no idempotency key); the client sends one command per click |
| lootTakeAll | bagId | | take every entry, all-or-nothing, ONLY while the collector's inventory is empty (starter kit ignored; GroundBagService `takeAll`, ADR 0021); otherwise `not_allowed` |
| lootClose | bagId | | leave the bag viewer set; never rejected, answered (once per empty-bucket period while limited) with `{t="lootClosed", bagId}` (also when the player does not view that bag) |
| equip | id, rev | slot | equip the pinned stack (instance id); `slot` absent = the server picks the slot from the item definition. Uses the shared gate revision |
| unequip | slot, rev | | move the item in `slot` back into the grid. Uses the shared gate revision |

Any missing, wrong-typed, NaN, infinite, negative, non-integer, oversized or boolean/table value gives `bad_request`.

## Server to client
- `{t="snapshot", rev, w, h, stacks=[{instanceId,itemId,quantity,secured,x,y,rotated,w,h}]}`: built by a whitelist (`encodeSnapshot`). NEVER copy a whole entry: `cloneEntry` keeps `extras`, which is private rule data. At most 360 stacks. Optional `equipment=[{slot,instanceId,itemId}]` (whitelist only, never extras; at most `MAX_EQUIPMENT` = 16; `encodeSnapshot(rev,w,h,stacks,equipment?)` defaults to `{}`). `validateServerMessage` treats an absent `equipment` as `{}` (a snapshot without it stays valid) and rejects a duplicate slot, a duplicate instanceId, non-string values or an oversized list with `bad_request`. Per-stack `w`,`h` are the EFFECTIVE footprint (already swapped when `rotated` is true): the client draws `w x h` cells at (x,y) and never swaps again; for a client-side rotate preview it swaps once itself.
- `{t="reject", code, rev}`: `code` from the closed set below; an unknown code is encoded as `bad_request`.
- `{t="loot", bagId, items=[{itemId,count,w,h}], rev}`: at most 64 items.
- `{t="lootClosed", bagId}`.
The client checks every message with `validateServerMessage` (shape and bounded sizes).

Per-instance weapon data (rarity, durability) is not part of this protocol: it travels on the separate server-to-owner remote `WeaponCondition` with its own revision: a list per itemId, which must not be matched to stacks by position, and `stacks`, keyed by the `instanceId` of the snapshot, which the grid shows. It can lag the snapshot by 0.5 s or more ([WEAPON-ITEMS](WEAPON-ITEMS.md), "Weapon condition").

## Reject codes (closed set)
`bad_request, stale, rate_limited, not_found, no_room, not_allowed, full, busy, out_of_range, unavailable`.
- `full`: grid/inventory capacity exhausted for an add or take.
- `no_room`: target cell or footprint occupied or out of bounds for a move, rotate or split.

### Mapping from existing codes
| existing code (source) | protocol code |
|---|---|
| `full` (InventoryGate/GridOwner add, craft outputs) | `full` |
| `no-space` (GridInventory insert/place) | `full` for add/take, `no_room` for move/split |
| `blocked`, `out-of-bounds`, `not-rotatable`, `bad-position` (GridInventory place/rotate) | `no_room` (`not-rotatable`: `not_allowed`) |
| `overflow` (GridInventory) | `full` |
| `insufficient`, `missing_ingredients` | `not_found` for loot/drop of an absent amount, `not_allowed` for crafting |
| `unknown-instance`, `unknown-item` | `not_found` |
| `stale` (InventoryGate.commit) | `stale` (plus a fresh snapshot) |
| `bad-op`, `bad-amount`, `bad-ledger`, `bad-entry`, `bad-shape`, `bad-size`, `bad-data`, `bad-version`, `bad-extra`, `bad-quantity`, `bad-grid`, `duplicate-id`, `no-id-source` | `bad_request` for client-caused, `unavailable` for server-state faults (`bad-ledger`, `bad-grid`, `duplicate-id`, `no-id-source`) |
| `full-stack`, `same-instance`, `item-mismatch`, `secured-mismatch`, `extra-mismatch` (merge/split) | `not_allowed` |
| `secured_unsupported` | `unavailable` |
| (new) rate limit, concurrent command | `rate_limited`, `busy` |
| (new) bag/viewer range | `out_of_range`, gone bag `not_found` |

### Equipment mapping (equip, unequip; no new codes)
| situation | protocol code |
|---|---|
| `invalid`, `bad_slot` | `bad_request` |
| `not_armor`, `wrong_slot`, `quantity`, `two_handed`, `secured`, `dead` | `not_allowed` |
| unknown instance, empty slot | `not_found` |
| unequip (or a displaced item) does not fit in the grid | `full` |
| inventory not loaded, server fault | `unavailable` |
| `rev` mismatch | `stale` (plus a fresh snapshot) |

## Revision
One per-player integer counter that only goes up. It is owned by the server gate (G3 adds `gate.revision`), bumped on every layout or count change including pickups, crafting and loot. It is NOT derived from GridOwner. A command whose `rev` differs from the current one gets `reject stale` plus a fresh snapshot.

## Rate limit
Token bucket, about 10 commands per second, burst 5, with an injected clock (G3); over the limit gives `rate_limited`. Every command costs a token before validation (also malformed ones); the first refusal of an empty-bucket period answers one `rate_limited` reject, further refusals until a token is available again are dropped silently (G3b-2A).

## Rules
- drop: pinned-stack removal by instance id (needs `GridOwner.removeFrom` in G3), then spawn a `drop` bag, with rollback if the spawn fails. Starter tools are not droppable by default; an equipped tool may be dropped (unequip, then destroy).
- Moving onto an occupied cell is merge only (no swap). Rotate keeps the top-left cell.
- Loot ops carry NO `rev`: they are validated against live server state each time, never against the client's view. A single take (`lootTake` with `n`) is intentionally not idempotent; a replay takes another unit while units remain, which is the same effect as a second click. The client throttle (`UiLayout.throttleTake`, 8 commands/s, burst 4) drops commands beyond the burst silently (no toast, nothing sent), so fast repeated clicks can take fewer units than clicks. `lootTake` of an entry that another viewer already took (or that no longer exists) gives `not_found` and the next `{t="loot"}` push shows the real contents; a take that does not fit gives `full` and changes nothing (all-or-nothing, no partial take). `{t="loot"}.rev` is the collector's grid revision at send time (so the client can tell its grid snapshot is current); there is no separate bag revision. Handlers are synchronous, so `busy` is reserved for a future async path and must not be emitted today.
- An equipped starter tool is NOT droppable (starter wins over equipped); any other equipped tool may be dropped (unequip, then destroy).
- Additional G4 file: `src/shared/Eldoria/UiLayout.luau` (+ `tests/shared/UiLayoutCases.luau`) belongs to G4 only.
- Loot: the ProximityPrompt fires server-side, so the server sends `{t="loot"}`. No per-opener lock: a viewer set per bag with a range re-check on every take; contents are pushed to all viewers; `lootClosed` when the bag is gone or the viewer is out of range. The prompt opens the loot window (BAG_OPEN_VIA_PROMPT = true); the direct take remains only as the flag-off fallback.

## G3 server (adds)
`InventoryGate.revision` and layout, `GridOwner.removeFrom`, `Port.layout/dropStack/revision/gridSnapshot`, a GroundBagService viewer set, `src/server/InventoryCommands.luau` with injected dependencies (clock, rng/newId, ground bag spawn, gate), tests, the remote and the guard 3 -> 4.

G3a status: the server-side pieces `InventoryGate.revision`/`layout`, `GridOwner.removeFrom` and `Port.revision/gridSnapshot/layout/dropStack/restoreDropped` exist without a remote and without a caller (Lune tests only, see `docs/INVENTORY-DESIGN.md`). The contract above is unchanged.

G3b-1 status: `src/server/InventoryCommands.luau` (the handler with injected dependencies, token bucket, stale check, layout dispatch and drop with spawn and restore) exists without a remote and is not wired into `EldoriaServer` (G3b-2). Loot ops answer `not_allowed` until G3c. Lune tests only.

G3b-2B status: the `InventoryCommand` RemoteEvent now exists. `EldoriaServer` creates it once in ReplicatedStorage (after the ground bags, before `onPlayerAdded`; `OnServerEvent` connected before `Parent`, handler pcall-wrapped) and routes client commands into `InventoryCommands`. The server pushes `snapshot` messages from `syncInventory` (only when `Port.gridSnapshot` returns one; an unchanged `rev` is skipped unless forced; forced on inventory replace/load and on `CharacterAdded`), and `reject` messages from the handler. The remote-creation guard is 4. Lune tests and text guards only; Studio runtime UNVERIFIED.

G3c-2 status (loot ops wired; Studio smoke test passed for open, single take and close; Escape and take-all UNVERIFIED): `InventoryCommands` routes `lootTake`, `lootTakeAll` and `lootClose` to `GroundBagService:takeEntry`, `takeAll` and `closeViewer` (injected deps `lootTake`, `lootTakeAll`, `lootClose`). Each loot op costs one rate token, carries no `rev` (no stale check) and triggers no extra resync from the handler. A take answering `ok` sends nothing more from the handler: the service resyncs the taker (snapshot) and pushes `{t="loot"}` to every viewer, or `lootClosed` when the bag emptied. Any other code is a `reject` with one of `not_found`, `not_allowed`, `out_of_range`, `full`, `unavailable`; an unknown code, a raised error or a missing dep becomes `unavailable`; `busy` is never emitted. `lootClose` is never rejected: the service detaches the player only when it views that bag (`closeViewer` stays silent) and `InventoryCommands` answers `{t="lootClosed", bagId}` (also for a non-viewer or a stale bagId); a client ignores a `lootClosed` whose bagId does not match its open window and otherwise stops waiting on "Closing...". A raising `addBasket` (grant may have happened) removes the entries from the bag, warns `UNKNOWN grant` and answers `unavailable` (no duplicate). EldoriaServer injects `addBasket` (Port.addBasket; the projection/sync step after the grant is pcall-wrapped so it cannot raise after a grant), `footprint` (ItemData + `GridInventory.footprint(def, false)`), `send` (late-bound `InventoryCommand` FireClient under pcall), `gridRev` (Port.revision) and `openViaPrompt = BAG_OPEN_VIA_PROMPT` (currently true since 2d044a2: the prompt opens the window, ActionText "Open"; false would restore the direct take with ActionText "Take item"). Studio smoke test (disposable copy): open, single take, emptied bag closes, Close answers lootClosed; Escape and take-all unverified. While a client has an empty bucket one lootClose per empty period is still answered. `PlayerRemoving` reaches `groundBags:forgetPlayer` (viewer and cooldown). Lune tests and text guards, plus the Studio smoke test noted above.

S2b-2b status (equipment ops wired; Lune tests and text guards only, Studio UNVERIFIED): `InventoryCommands` routes `equip` and `unequip` after the stale check (before `drop`) to the optional deps `equip(p, id, slot?)` / `unequip(p, slot)` = `Port.equip` / `Port.unequip`, each returning `(ok, code, limboBasket)`. Each op costs one rate token; the call runs under `pcall`; a non-ok code is forwarded only when it is in the closed reject set (anything else, a raise or a missing dep -> `unavailable`); a non-empty limbo basket goes to the existing `spill` dep; one resync always follows. The `EquipmentOwner` is built inside the Port (`Port.startEquipment`, after `Port.start()`); `EldoriaServer` supplies only world reads (alive, held Tool `ItemId`, `GameMode.CURRENT`, starter list, warn). Snapshots now carry `equipment` (`Port.gridSnapshot` passes the owner's view under `pcall`). Death drop (hardcore drops the non-starter worn pieces into the body bag; normal keeps them) and the replace reconcile (worn pieces spilled with reason `equipped`) go through the Port. Release blockers: equipped items are NOT persisted (lost when saves go on, #12); the reverse two-handed guard (S2b-2c) is not done.

## G4 client (builds)
`src/client/EldoriaInventoryGrid.luau`, `src/client/EldoriaLootPanel.luau`, UiLayout `cellFromPoint`, footprint rectangle and preview fit. The E panel keeps the count list as fallback until the first snapshot arrives.

## Disjoint file lists
G3: `src/server/*`, `src/shared/Eldoria/InventoryGate.luau`, `GridOwner.luau`, server tests, `WorldGrantRulesCases.luau`. G4: `src/client/*`, UiLayout, client-side tests. Shared and frozen for both: `InventoryProtocol.luau` (change only by agreement; the equipment extension above is append-only).

## Known risks
- Starter-tool top-up farming on `Port.replace`.
- GroundBagService `_apply` throw-after-grant duplication (prompt path, `addUpTo`): UNKNOWN, to be logged and reproduced in G3. The loot-window path (`takeEntry`/`takeAll`) removes the entries on a raising `addBasket` and warns `UNKNOWN grant` (possible loss, never a duplicate).
- `extras` (wear, charges) cannot survive a drop because ground bags store only `{ [itemId] = count }`. Since G3b-1 `InventoryGrants.dropStack` refuses a stack with non-empty extras with `not_allowed` before anything is removed, so nothing is lost; such items cannot be dropped until bags carry extras.
- No yields between validation and commit; the command handler must stay synchronous.
