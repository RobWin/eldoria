# ADR 0024: Temporary transit store between places

**Status:** Proposed. The owner approved temporary storage across a place change in chat (2026-12-22); the protocol below is for review in the PR.

Mapping: FR-101, QR-001, QR-005; BB-071, BB-072; builds on [ADR 0005](0005-validate-commands-at-the-authoritative-server-boundary.md) and [ADR 0010](0010-keep-transient-simulation-separate-from-durable-player-state.md) (MemoryStore is temporary coordination, never durable authority).

## Context

The hub and the realms are separate places. A teleport discards server memory, saves are off until #12, and teleport data is visible to and forgeable by the client. The content of the settlement chest must survive a trip into a realm and back without being duplicated or silently dropped.

## Decision

- One MemoryStore hash map, `EldoriaTransit_v1`, key = user id, lifetime 300 s. The record holds user id, nonce, destination place, issue time, race, the stash as item counts and optionally `loot`, `loadout`, `weapons`, `equipped` and `stage`. No DataStore is written.
- **Gear into a run** (owner 2026-12-22: "Ja, beim Tod ist sie verloren"). At departure, after every refusal, the hub removes everything carried beyond the starter kit (verified by the inventory projection) and imports exactly what disappeared into the chest under a fresh id; `loadout` names that part. A failed departure returns it to the backpack like extracted loot; if not everything can be removed, nothing is sent and what was removed goes back the same way. In the realm the loadout goes into the backpack once, after the starter kit is there and a run exists (without a run it stays in the travelling stash) and never on the way home; only what the inventory shows leaves the travelling stash. Deliveries follow the inventory's add order (large items first). While a hub player is travelling, grants are refused, so nothing found after packing is lost. Loot travels only realm to hub, loadout only hub to realm. Death, timeout and abort lose what was carried; the stash is unchanged.
- **Worn equipment** (owner decision 2026-12-23, T19 of [#184](https://github.com/RobWin/eldoria/issues/184); replaces "Worn equipment never travels"). Worn pieces travel in both directions as ordinary units of the stash and of `loadout` or `loot`. `equipped` (`{ [slot] = item id }`) names the slots they came from. It is a hint and never adds a unit: sender and receiver drop every entry whose slot is unknown, whose item does not fit the slot, or that exceeds the units of the loadout or loot over all slots. A record without the field, or with a bad one, is valid; the pieces then arrive in the backpack.
  - Departure and extraction take the grid units first and the worn pieces last, all at once, without needing a free cell. If a step fails, everything goes back and the pieces are put on again; the same holds for a departure that fails later.
  - On arrival the named units are delivered first, one by one, and put into their slots, only into empty ones and also without a living character. A piece that cannot be put on stays in the backpack, one without room in the chest or the travelling stash. If a run ends before the loadout was handed out, the pieces return to the settlement chest, not to the slots.
  - Death, timeout and abort never pack worn pieces, so they are lost. The start of a sandbox run is still refused while something is worn.
  - **Amendment (owner decision 2026-12-23, "Getragenes"; replaces the line above for death and timeout in the normal mode).** Worn equipment, including the weapon in hand, comes home. After the death drain, and only if there is a way back to the hub, `RealmReturn` moves the worn pieces into the realm stash through the same grantor as an extraction, under the key `worn:<run id>`, so at most once per run. They then travel as `loot` with their `equipped` slots. If packing fails, the pieces stay on, are lost at the teleport, and the player is told; the return happens anyway. A failed teleport keeps them in the stash for the retry. Carried items still go into the death bag. Hardcore packs nothing, and an abort still loses worn pieces. The mode is the one the death drain uses.
- **Weapon records.** `weapons` holds per item `{ rarity, damageRoll, durability }` of the stashed units, oldest first; loot or loadout are the last entries. The record bounds and copies them (at most one per unit, 128 weapons and, apart from them, 32 shields); the receiving weapon store checks the values and numbers them anew. A bad entry is dropped, never the stash: that unit rolls fresh.
- **Once per id.** A chest remembers every imported id for its whole life, because the settlement ledger keeps only 32 operations.
- **Extracted loot.** On the way back, `loot` names the freshly extracted part of the stash. The stash already contains it, so the field only says where it goes: the hub stores the whole stash in the settlement chest and, once the load state is Ready and the starter kit is in the inventory, withdraws the loot into the backpack through the normal verified withdraw, one stack per call, once per arrival. What cannot be moved stays in the chest. A `loot` field that is malformed or not part of the stash is ignored; the stash still arrives. A departure from the hub carries none.
- Teleport data carries only the nonce. It selects a record and proves nothing: the destination also checks user, place and age.
- A record is used by turning it into a tombstone with `UpdateAsync`, which is atomic. Exactly one claimant wins, either the destination or the source after a failed departure. A claim that was applied although the call failed is recognised by its claimant id.
- Records are also written with `UpdateAsync`, not `SetAsync`: a write under a nonce that already has a tombstone is refused, so a late write cannot revive a used record.
- **Hub:** the chest is frozen, not emptied. After a failed departure (store error, teleport error, `TeleportInitFailed`, or no departure in time) the source claims its own record and only then unfreezes. If the store does not answer, the chest stays locked until the record has expired, plus 30 s for clock differences.
- **Watchdog:** a departure is given up 30 s after it began if the teleport call has not returned. Once the call returned without an error the limit is 150 s from then, because the player may still be loading (240 s in Studio, which needed 2 to 3 minutes for the Humans realm); the record lives 300 s. A failure during the call already owns the retry timer, which the longer limit never replaces.
- **Realm:** the stash cannot be used there, so a failed return is not taken back. The same nonce is written again and the teleport retried until the player leaves; an earlier teleport that completes late is still valid.
- **Arrival** runs after a successful profile read and before the load state is Ready, waits at most 4 s, and delivers a later answer when it comes. Refused or unreachable records mean a normal join with a message. An unexpected error also ends the arrival, so it can never block departures for the rest of the session.
- **Race.** The race is chosen in the hub before a gate is used; a realm never shows the selection and its server refuses the client's choice. A race that arrives within the 4 s replaces the saved one. A later one is applied through the same race bridge only if the player has no race yet, and `HasSavedRace` becomes true.
- **Pending attribute.** The server sets the player attribute `EldoriaArrivalPending` to true when the arrival starts, before the load state is Ready, and to false when the claim was delivered, refused or failed, after a late race was applied. The hub shows the race selection only when the load state is Ready, no race is known and nothing is pending. A claim that is tried again by a later departure does not set it again.
- **No departure before the arrival is resolved.** A departure writes the player's one record, so it is refused until the inbound record was claimed or refused. If the store could not answer at the join, a departure first tries that claim again, for as long as the record can still exist.
- A stash that cannot be recorded (for example an unknown item) is refused before anything is written; the player is told once and the stash stays where it is.
- Leaving never writes or restores anything. Studio refuses a departure before anything is written.

**Note (2026-12-22):** this replaces the last sentence above about Studio. Departures in Studio are now allowed from the hub, and from a realm only if the player reached it with a transit nonce; a realm opened directly keeps the player. Before anything is locked, the store is probed once; if it does not answer, the departure is refused and nothing changes. It is unproven whether Studio teleports carry `TeleportData`/`JoinData` and whether MemoryStore works there.

- **Hideout stage** (slice B1, session-only, wired on the hub for Studio purchases). `stage` (`campfire`, `tent` or `house`; absent = none) is an optional field of the record and of the extras of `freeze`/`import`. It belongs to the player, not to the stash: a record that was already taken (`Transit.attempt`) and `RealmReturn.release(true)` keep it, `RealmReturn.leave` clears it. An unknown or mistyped value is dropped and never refuses the stash. On arrival the hub applies the stage and `stash.capacity = W*H` BEFORE the stash import (also when the import is refused); a late arrival never lowers it. A record without the field loads as before.

## Alternatives considered

- Stash in the teleport data: forgeable, rejected.
- Removing the stash from the source before the write: any failure between the two steps loses it.
- DataStore or ProfileStore: the durable answer, but it belongs to #12 and its fault evidence.

## Consequences

- When in doubt the protocol prefers a loss with a message over a second copy. Known losses: leaving the game or a server crash during a run; a destination that cannot reach MemoryStore; a teleport that completes only after the hub took its record back.
- Grid positions and the workbench level do not travel. Weapon records travel with the stash (rarity, damage roll, durability; see docs/WEAPON-ITEMS.md). Items picked up between the packing and the teleport are lost.
- To be replaced by the durable profile of #12. Do not extend this store to trading, currency or anything that must last.

## Verification

`tests/shared/TransitCases.luau` runs the real modules with a fake store, teleport and clock and counts the usable copies after each failure path. Real MemoryStore, TeleportService and two-server behaviour are unverified.
