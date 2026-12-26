# ADR 0028: Studio-only test save of the hub

**Status:** Accepted as a test aid only. The owner approved it in the orchestrator's chat on 2026-12-26: "Ja, nur Test" (Studio only, separate test DataStore). It is NOT the final save of [#12](https://github.com/RobWin/eldoria/issues/12). Live saves stay OFF.

Mapping: FR-102; QR-001, QR-014; builds on [ADR 0010](0010-keep-transient-simulation-separate-from-durable-player-state.md) and [ADR 0024](0024-temporary-transit-store-between-places.md).

## Context

Every playtest of the hub starts from nothing, so progress (gold, workbench, hideout stages) cannot be tried over several sessions. The final save needs the item ledger ([ADR 0027](0027-keep-every-owned-item-in-one-ledger.md)) and recoverable transactions ([ADR 0025](0025-recoverable-item-and-currency-transactions.md)) first.

## Decision

- **One predicate:** `StudioTestSave.isActive(RunService:IsStudio(), role)` is true only in Studio and in the place role `hub`. Everywhere else nothing is read, written, handed out or waited for. The wiring script returns on a live server before it asks for `DataStoreService`.
- **Own store** `EldoriaStudioTest_v1`, key `s_<placeId>_<userId>`. The profile store `EldoriaPlayerData_v1` and `EldoriaPersistence` are untouched and stay read-only.
- **Schema v1:** carried item counts, worn slots, chest item counts, hideout stage and workbench level. Gold is the item `BanditCoin`, so it is one of the counts.
- **Restore:** the player attribute `EldoriaTestRestore` goes from `pending` to exactly one of `restored`, `none` or `failed` (30 s limit). After the load state is Ready, the inventory is replaced and compared, then chest, worn pieces, stage and workbench level go through `SettlementSession.import` and are compared with the panel state. Only a match is `restored`. Unknown item ids are left out first, with a warning.
- **Fresh-join grants wait** for the final value. The bow test kit is skipped after `restored`. The starter kit only waits: worn pieces are delivered after it, and its top-up adds only missing starter tools.
- **Saving:** a snapshot read in one synchronous step is cached every 5 s and written when it changed, at most every 15 s. Leaving and shutdown write the cache and never read state that may be cleared already. Nothing is written before a successful read, and `failed` never writes in that session.
- **Return from a realm:** a player with a transit nonce gets no restore; saving resumes when that stash was imported.

## Limits

- Realm and sandbox are not saved. A test that ends in a realm falls back to the last hub state, so items lost there come back and loot found there is gone.
- Up to 5 s before the end of a session can be lost. A hard Studio stop may skip the last write.
- Not saved: weapon and shield records (rarity, damage roll and wear are rolled again), grid positions, race and look, quests, ground bags and queued spills.
- What a player picks up between Ready and the restore is replaced.
- After a `failed` session, a trip into a realm and back starts saving again if the stored record is readable, and then overwrites it.
- No session lock, no journal, no migration: one tester per key. The store may be deleted at any time.
- Remove it when #12 provides the durable profile. Do not extend it to live servers, currency balances, trading or purchases.

## Alternatives considered

- Enabling `ProfileStore` in Studio: it would need the #12 wiring and evidence first.
- Extending `EldoriaPersistence`: its read-only guards protect real profiles and stay as they are.

## Verification

`tests/shared/StudioTestSaveCases.luau` runs the rules with a fake store and clock around the real settlement session. `SurvivorCoreGuardCases` and `GroundBagCoreCases` exempt exactly `src/server/EldoriaStudioTestSave.server.luau` from the write ban and pin its guards and its single write call. Not run in Studio yet; the real DataStore, `BindToClose` timing and the attribute order are unverified. Evidence lines in the output start with `[Eldoria] TEST SAVE`.
