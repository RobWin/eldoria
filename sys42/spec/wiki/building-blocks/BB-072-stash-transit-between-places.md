---
id: BB-072
type: building-block
title: Stash transit between places
status: draft
created: 2026-12-22
updated: 2026-12-30
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[BB-071-place-roles-and-realm-run-entry]]", "[[BB-031-expedition-and-settlement-progression]]"]
tags: ["building-block","extraction","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-101-expedition-and-extraction-loop]]", "[[QR-001-conserve-items-and-gold]]"]
decisions: ["[[DR-003-validate-commands-at-the-authoritative-server-boundary]]"]
uses: ["[[BB-005-studio-owned-world-and-runtime-objects]]", "[[BB-014-race-application]]", "[[BB-062-player-profile-load-gate]]", "[[BB-071-place-roles-and-realm-run-entry]]"]
location: "src/server/TransitRecord.luau; src/server/Transit.luau; src/server/TransitWorld.luau; src/server/TravelRules.luau; src/server/HubGates.luau; src/server/RealmReturn.luau; src/server/RealmLeave.luau; tests/shared/TransitCases.luau"
state: current
superseded-by:
---

# Stash transit between places

## Purpose / Responsibility

Carries the content of a player's settlement chest from the hub into a realm and back, together with the race and the chosen look for that race (`look`, optional and bounded; a bad one is dropped and never fails the transit; a slot already chosen on the receiving server wins). On the way back the record also names the freshly extracted part (`loot`), which the hub moves from the chest into the backpack once the load state is Ready and the starter kit is there; what does not fit stays in the chest. At departure the hub packs everything carried beyond the starter kit and the worn equipment into the chest and names it `loadout`, which goes into the backpack in the realm once a run has started; death there loses what is carried. In the normal mode, worn equipment comes home after a timeout and after an abort or an idle "Return to hub" (owner decisions 2026-12-23 and 2026-12-30): `RealmReturn` packs it into the realm stash before the return and it travels home as `loot`; the grant key is `worn:<run id>` for timeout and abort, so at most once per run, and a fresh `worn:<GUID>` for the idle return, which packs only if the realm has a stash (without markers nothing is packed). A Humanoid death in a realm no longer returns the player: the character respawns in the same realm and starts a new run with the worn gear still on, so nothing is packed (superseded: the earlier rule that a death packs and returns). Hardcore packs nothing (superseded: "an abort loses worn equipment"). A disconnect in a realm counts like a death (owner decision 2026-12-30): `RealmLeave` stores the travelling chest, extracted loot, stage and workbench, in the normal mode also the worn gear, under a second MemoryStore key (`recovery:<user id>`, 30 minutes), which the hub claims at the next join; what is carried is lost. `weapons` carries rarity, damage roll and durability of the stashed weapons ([[BB-018-item-and-recipe-model]]). `equipped` names the slots of the units that were worn, in both directions; on arrival these are put on again if the slot is empty, else they stay in the backpack. It is a hint and never adds a unit. One temporary MemoryStore trip record per player, claimed at most once, as is the recovery record; the teleport data holds only a nonce. `stage` (hideout stage) and `workbench` (settlement workbench level 2 or 3, absent = 1) are optional and belong to the player, not to the stash: a bad value is dropped, the higher one wins on arrival, and they stay when a record was already taken. Gold is an ordinary item (BanditCoin) and travels like any other. The record is not a save. The durable target stays [[BB-032-persistent-profile-and-transaction-boundary]].

## Interfaces

`Transit` (pure, injected ports) offers `depart`, `arrive`, `teleportFailed`, `setHolder`, `leave`, `recover`, `arrivalUnresolved` and `recoveriesPending`. `RealmLeave` offers `capture` (once per leaving player, before the item ledger forgets the player) and `close` (closing realm server, waits at most 25 s for the writes). The holder of the stash is the settlement session in the hub and `RealmReturn` in a realm, both with `freeze`, `release` and `import` (`freeze` may also return `{ loot, loadout, weapons, equipped, stage, workbench }`, `import` receives it). Arrival hands the look to [[BB-014-race-application]] through `EldoriaSetLook` before any race apply, also when the arrival is late. `TransitRecord` holds the record rules, `TransitWorld` the MemoryStore and TeleportService wiring, `TravelRules` the departure conditions and `HubGates` the prompts of the authored gates. The persistence script calls `arrive` before it publishes Ready; `depart` is refused until that arrival is resolved, and an unexpected error resolves it too. While the claim is open the player attribute `EldoriaArrivalPending` is true. A race that arrives after the join went on is applied through the race bridge of [[BB-014-race-application]] only if the player has none yet. A departure is given up after 30 s if the teleport call has not returned, else 150 s after it returned. In Studio a hub may depart, and a realm only if the player arrived with a transit nonce; the store is probed before anything is locked.

## Quality / Performance

Lune tests run every failure path with a fake store, teleport and clock and count the usable copies of the stash. Nothing was executed against real MemoryStore, real teleports or in Studio. It is unproven whether Studio teleports carry the nonce and whether MemoryStore works there.

## Open issues

A server crash loses the stash. After a disconnect it is lost when the store is down longer than the 60 s of retries, when the recovery key stays occupied, when a claim was applied but every answer failed, when a departure from the hub was not confirmed, when the close is cut off, or when the player rejoins after 30 minutes (about 5 if the connection dropped during the return). A teleport that completes only after the hub took its record back arrives without the stash; the player is told. The hub gates have no confirmation dialog.
