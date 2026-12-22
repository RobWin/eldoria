# ADR 0024: Temporary transit store between places

**Status:** Proposed. The owner approved temporary storage across a place change in chat (2026-12-22); the protocol below is for review in the PR.

Mapping: FR-101, QR-001, QR-005; BB-071, BB-072; builds on [ADR 0005](0005-validate-commands-at-the-authoritative-server-boundary.md) and [ADR 0010](0010-keep-transient-simulation-separate-from-durable-player-state.md) (MemoryStore is temporary coordination, never durable authority).

## Context

The hub and the realms are separate places. A teleport discards server memory, saves are off until #12, and teleport data is visible to and forgeable by the client. The content of the settlement chest must survive a trip into a realm and back without being duplicated or silently dropped.

## Decision

- One MemoryStore hash map, `EldoriaTransit_v1`, key = user id, lifetime 300 s. The record holds user id, nonce, destination place, issue time, race and the stash as item counts. Carried inventory and equipment never travel. No DataStore is written.
- Teleport data carries only the nonce. It selects a record and proves nothing: the destination also checks user, place and age.
- A record is used by turning it into a tombstone with `UpdateAsync`, which is atomic. Exactly one claimant wins, either the destination or the source after a failed departure. A claim that was applied although the call failed is recognised by its claimant id.
- Records are also written with `UpdateAsync`, not `SetAsync`: a write under a nonce that already has a tombstone is refused, so a late write cannot revive a used record.
- **Hub:** the chest is frozen, not emptied. After a failed departure (store error, teleport error, `TeleportInitFailed`, or 30 s without a departure) the source claims its own record and only then unfreezes. If the store does not answer, the chest stays locked until the record has expired, plus 30 s for clock differences.
- **Realm:** the stash cannot be used there, so a failed return is not taken back. The same nonce is written again and the teleport retried until the player leaves; an earlier teleport that completes late is still valid.
- **Arrival** runs after a successful profile read and before the load state is Ready, waits at most 4 s, and delivers a later answer when it comes. Refused or unreachable records mean a normal join with a message.
- **No departure before the arrival is resolved.** A departure writes the player's one record, so it is refused until the inbound record was claimed or refused. If the store could not answer at the join, a departure first tries that claim again, for as long as the record can still exist.
- A stash that cannot be recorded (for example an unknown item) is refused before anything is written; the player is told once and the stash stays where it is.
- Leaving never writes or restores anything. Studio refuses a departure before anything is written.

## Alternatives considered

- Stash in the teleport data: forgeable, rejected.
- Removing the stash from the source before the write: any failure between the two steps loses it.
- DataStore or ProfileStore: the durable answer, but it belongs to #12 and its fault evidence.

## Consequences

- When in doubt the protocol prefers a loss with a message over a second copy. Known losses: leaving the game or a server crash during a run; a destination that cannot reach MemoryStore; a teleport that completes only after the hub took its record back.
- Weapon rolls, grid positions and the workbench level do not travel.
- To be replaced by the durable profile of #12. Do not extend this store to trading, currency or anything that must last.

## Verification

`tests/shared/TransitCases.luau` runs the real modules with a fake store, teleport and clock and counts the usable copies after each failure path. Real MemoryStore, TeleportService and two-server behaviour are unverified.
