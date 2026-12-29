# Transaction model, identifiers and durable journal (issue #12, task T02)

Date: 2026-12-21. Scope: [issue #12](https://github.com/RobWin/eldoria/issues/12) task T02 ("specify transaction ID, immutable terms, durable journal, reservations, commit/compensation states and per-participant idempotency; define authority and recovery ownership"). **Status: accepted by the owner on 2026-12-21 (T02); open items stay tagged [open].** This is a desk specification. No code, test, Studio run, live DataStore call or fault injection was done for it. It does not close SC-01 or SC-07 ([architecture review](SURVIVORCORE-ARCHITECTURE-REVIEW.md)), does not claim that any [ADR 0010](../adr/0010-keep-transient-simulation-separate-from-durable-player-state.md) requirement is met, does not enable saves (all save writes stay OFF) and does not enable trade, marketplace or purchases. T03 added an unwired pure model and Lune tests; their status, mapping and gaps are in section 7.1.

Inputs: [DATASTORE-FAILURE-MODES.md](DATASTORE-FAILURE-MODES.md) (cited as DFM, with its FM-xx and INV-xx IDs), [PLAYER-LOAD-GATE.md](PLAYER-LOAD-GATE.md), [ADR 0010](../adr/0010-keep-transient-simulation-separate-from-durable-player-state.md), [ADR 0019](../adr/0019-profilestore-adopted-as-eldoria-code.md), [ADR 0021](../adr/0021-eldoria-owned-ground-bags.md), [ADR 0022](../adr/0022-grid-inventory-with-footprints-and-capacity-gate.md), [SOLUTION-STRATEGY SOL-003](../SOLUTION-STRATEGY.md#sol-003), [PRD](../PRD.md) (FR-008, FR-009, FR-034, FR-050, FR-051, QR-001, QR-002, QR-005), [EXPEDITION-DESIGN.md](../EXPEDITION-DESIGN.md), building block [BB-032](../../sys42/spec/wiki/building-blocks/BB-032-persistent-profile-and-transaction-boundary.md) (state `target`).

## 1. Scope, status, legend, glossary

### 1.1 Scope

- [proposal] Fully specified here: (a) single-profile atomic mutation, (b) platform receipt grant, (c) expedition run payout and escrow return (#3). For (c) only the SHAPE after #3 is specified: no kind (c) code is written before #3 (EXPEDITION-DESIGN Q14), and until #3 decides, death has no run effect (EXPEDITION-DESIGN Q11; section 3.6).
- [proposal] Constraints only, NOT enabled: direct trade (FR-008, FR-050), cross-server marketplace (FR-009, FR-051) and any other two-player transfer. A separate follow-up specification is required before any of them is enabled.
- [decided-by-ADR] Out of scope as decisions: session locking (frozen by ADR 0019 decision 3), the choice of ProfileStore (ADR 0019 decision 1), ground-bag durability (bags are session-only, ADR 0021).

### 1.2 Legend

Every statement carries one tag:

- **[decided-by-ADR]** fixed by an accepted or proposed ADR named in the statement.
- **[code]** verified by reading the cited source on branch `feat/12-load-gate` (file:line). By reading only, nothing executed. `PS:<line>` means `src/server/ProfileStore.luau`.
- **[proposal]** this document's recommendation for owner review, not a fact.
- **[open]** not settled; needs an owner decision or evidence.

[proposal] Platform facts (DataStore limits, caching, budgets) are cited from DFM, where they carry that document's `[documented]` tag; the tag here belongs to the conclusion drawn from them. No UserIds, universe or place IDs, keys or tokens appear in this document; identifiers are shown only as placeholders such as `<txId>`.

### 1.3 Glossary

| Term | Meaning | Tag |
| --- | --- | --- |
| Transaction (tx) | One server-decided change with immutable terms, a participant list and a step list, which ends in exactly one terminal state. | [proposal] |
| Participant | A party whose state the tx changes: a profile owner (durable), a world actor (non-durable: ground bag, chest, NPC), or the platform (receipt source). | [proposal] |
| Coordinator | The server code path that creates the tx and drives it; never a client. | [proposal] |
| txId | Server-generated transaction identifier (section 3.4). | [proposal] |
| Op key | Per-participant idempotency key `<txId>:<participantKey>:<step>` (section 3.4). | [proposal] |
| Terms | Canonical, hashed, immutable description of what the tx does (section 3.5). | [proposal] |
| Reservation / prepare entry | A durable record in a participant's profile that freezes the amounts the tx may consume, written before the commit point. | [proposal] |
| Commit point | The single durable write whose presence decides COMMITTED. For one durable participant: that participant's profile save. For more than one: a commit-point record (section 5.3, not enabled). | [proposal] |
| Decision write | The write that moves the tx to COMMITTED or ABORTED; the first one to land wins. | [proposal] |
| Local acceptance | The server accepted the request and changed in-memory state; nothing is durable yet. | [decided-by-ADR] ADR 0010 (distinguish from durable confirmation) |
| Durable confirmation | An own uncached post-write read shows the op record in the stored value (DFM section 3.2); never `LastSavedData`, `KeyInfo` or `OnAfterSave` alone. | [proposal] |
| Session epoch | The profile's `SessionLoadCount` as seen by the holding session (PS:116; save fence PS:765-778, which holds only for non-overwriting saves, section 4.5). | [code] field and fence; use as epoch [proposal] |
| Horizon H | Retention horizon for op records and txIds (default proposal section 8.3). | [proposal] |
| Skew bound S | Maximum tolerated clock difference between servers. Value is [open]. | [open] |
| Safety margin M | Distance between the reservation deadline cap and H: every reservation deadline is at most creation time + H - M, with M at least 2S (section 3.4). Value is [open]. | [proposal]; value [open] |
| Reconciler | Server-side task, owned by the profile session, that resolves non-terminal entries (T05). | [proposal] |

## 2. Inventory of existing shapes

| Shape | Facts | Tag |
| --- | --- | --- |
| Settlement opId ledger | Ledger stored in the same section as the stash; checked before the revision check (Settlement.luau:35-39, 363-373); kept to the last 32 entries, oldest removed first (Settlement.luau:86, 414-417); opIds 1..64 characters, scoping per player is the caller's job (Settlement.luau:40-42, 88, 323). Same opId with different parameters is `op-id-reused` (Settlement.luau:365-368). New instance ids derive from the opId and can collide after eviction (Settlement.luau:48-50). Unwired, no persisted format committed (Settlement.luau:5-7). | [code] |
| ItemRules op list | Per-item `ops` list of `kind:id` strings, cap 16, trimmed oldest first (src/server/ItemRules.luau:74, 347-354); replay found by `kind:id` before the revision check, without comparing parameters (ItemRules.luau:326-342); op ids up to 64 characters (ItemRules.luau:75, 307-317). Unwired. | [code] |
| Known eviction gap (both) | Once an op is evicted, a fresh request that reuses it with the CURRENT revision is applied again; only a reuse with an old revision is rejected (Settlement.luau:40-42; ItemRules.luau:14). | [code] |
| ExpeditionRun | Per-run in-memory `_applied` map: each opId keeps its first result (ExpeditionRun.luau:14-18, 97, 181-198). Grantor contract with `grantKey = runId` returning `committed`, `duplicate`, `unknown` or `rejected`; payload frozen at the first attempt; `unknown`/throw keeps `grantPending` (ExpeditionRun.luau:20-28, 286-315). Run ids are GUID-shaped and injected; the module never generates ids (ExpeditionRun.luau:2-4, 112, 126-138). In-memory only; a crash loses the run (ExpeditionRun.luau:38). | [code] |
| ReceiptLedger | Keyed by `PurchaseId`; dedupe delegated to `store.commit`, which must return `committed` only after durable confirmation; in-flight guard per process only; `committed`/`duplicate` map to `PurchaseGranted`, all else to `NotProcessedYet` (ReceiptLedger.luau:6-14, 68-77). No real store exists. | [code] |
| Port quest reward guard | At most once per player and quest via an in-memory guard that is never cleared (EldoriaSurvivorCorePort.luau:653-655, 704; SurvivorCoreAdapter.luau:1339-1351). Session-only (SC-01 in the architecture review). | [code] |
| Ground bags | Session-only, lost when the server ends (GroundBagService.luau:11). | [code]; [decided-by-ADR] ADR 0021 |
| GridOwner transaction | Pure copy-on-write helper over an in-memory grid state, nothing durable (GridOwner.luau:22-26, 350). | [code] |
| Vendor Trade | Not booted; a guard test asserts that the Port never references it (tests/shared/SurvivorCoreGuardCases.luau:206-215). | [code] |
| ProfileStore messages | `MessageAsync` returns false when closing has started, before and after its retry loop (PS:1668-1670, 1676, 1746); queue cap 1000 with silent removal of the oldest (PS:193, 1702-1704); per-record update index (PS:1697-1698); a handler marks a message processed through a callback (PS:1153-1185). | [code] |
| ProfileStore save fence | A save edits only when the stored session equals this server and the load count matches (PS:765-778), but this check runs only while `is_overwriting` is not true (PS:767); with `is_overwriting` true ownership is assumed without a check (PS:776-778). Of all `SaveProfileAsync` call sites, only the view-mode `Profile:SetAsync` passes true (PS:1143-1151; view mode enforced at PS:1145-1147); no other file under `src/` calls `Profile:SetAsync`. `Save()` returns nothing (PS:1187). | [code] |

[code] Finding: none of the files above, and no other file under `src/` found by a search for journal, reservation, escrow and transaction identifiers, implements a durable transaction, a journal, a durable reservation, a two-profile change or fencing beyond ProfileStore's own session check. The vendor `Trade.luau` keeps its escrow in memory and is not booted. `transactionType` in `Telemetry.luau`/`TelemetryEvents.luau` is a telemetry label, not a mechanism.

## 3. Model

### 3.1 Participants

| Kind | Durable? | Examples | Rule | Tag |
| --- | --- | --- | --- | --- |
| Profile owner | yes (profile record) | player inventory, settlement section, currency | Changed only by the server holding its session; every change carries an op key. | [proposal] |
| World actor | no | ground bag, chest, NPC vendor, run-loot ledger in memory | Not a durable participant. On any ambiguity the world side prefers loss over duplication and reports it (consistent with ADR 0021's `UNKNOWN grant` rule). | [proposal]; bag rule [decided-by-ADR] ADR 0021 |
| Platform | external | developer product receipt | Supplies its own idempotency key (`PurchaseId`); Eldoria never generates it. | [code] ReceiptLedger.luau:15-19; rule [proposal] |

### 3.2 Transaction kinds

| Kind | Durable participants | Commit point | Status | Tag |
| --- | --- | --- | --- | --- |
| (a) single-profile atomic mutation (settlement deposit/withdraw/upgrade, item repair/enchant, crafting, quest reward) | 1 | that profile's save | specified | [proposal] |
| (b) platform receipt grant | 1 (+ platform) | the buyer's profile save | specified | [proposal] |
| (c) run payout and escrow return (#3) | 1 (run owner) | the owner's profile save | shape specified for after #3; no code before #3 | [proposal] |
| (d) direct trade, marketplace sale, any two-player transfer | 2 or more | commit-point record (section 5.3) | NOT enabled; constraints only (section 3.7) | [proposal] |

[proposal] Amended by [ADR 0027](../adr/0027-keep-every-owned-item-in-one-ledger.md): once the carried items and the stash are one item ledger, stash deposit and withdraw are a move without a delta inside one record. They are then no kind (a) transaction and get no op record. The other kinds are unchanged.

### 3.3 Generic model

[proposal] A tx is `{ txId, kind, terms, termsHash, participants[], steps[] }`. `participants[i] = { participantKey, role, durable }` with `role` in `debit`, `credit`, `both`, `mint-target`. `steps[]` is the ordered list of durable steps for the kind: `reserve` (per participant, only when the kind needs it), `decide`, `apply` (per participant), `release` (per participant, abort path only), `ack` (multi-participant only). Every durable step is written with the op key `<txId>:<participantKey>:<step>` and the session epoch of the writer.

### 3.4 Transaction id and op keys

- [proposal] Generated only by the server, never accepted from a client. Clients send an intent plus the revision they saw (for example Settlement `expectedRevision`); the server maps the intent to a new txId.
- [proposal] Format `v1.<t>.<r>`: `<t>` is the creation time in whole seconds, base-36, fixed 7 characters; `<r>` is a random part of 20 lowercase base-32 characters from a server-side source; total 31 characters. A validator rejects anything that does not match this exact shape, so the txId fits the 50-character key-name limit (DFM section 2) when used as a record key.
- [proposal] Op key `<txId>:<participantKey>:<step>` with `participantKey` at most 8 characters (a role slot such as `p1`, `p2`, never a UserId) and `step` at most 8 characters: at most 31 + 1 + 8 + 1 + 8 = 49 characters, inside the 64-character op-id limits of Settlement and ItemRules (Settlement.luau:88; ItemRules.luau:75 [code]). Derived deterministically, so a retry of the same step always produces the same key.
- [proposal] Stale rejection applies to NEW transactions and NEW op keys only: a request that would create a tx, or write a step under an op key that is not yet recorded, is rejected as `stale-tx` before any lookup when the txId's `<t>` is older than `now - H` or newer than `now + S`. Because the op records of a participant are kept for at least H + 2S (section 5.5), a server whose clock is off by at most S rejects such a request before the matching op record can disappear; eviction therefore can never re-open an old op. This closes the gap of section 2 for any module that adopts it.
- [proposal] Resolution of a recorded entry (a pending/prepare entry in the participant's own profile and, for (d), its commit-point record) is exempt from the age check, because the entry itself proves that the tx was admitted while fresh. Such a resolution must remove the pending entry in the SAME atomic profile write that adds the op record (apply) or performs the release; after that write the entry no longer exists, so once the op record is compacted the old txId can neither be resolved again (no entry) nor submitted anew (stale). Apply is never driven by the commit-point record alone: a participant applies only while its own pending entry for that txId exists.
- [proposal] Deadline cap: every reservation deadline is at most creation time + H - M (glossary), with M at least 2S. A commit decision writes new op keys and is therefore subject to the age check; the cap guarantees that a commit can only be decided while every server within the skew bound still accepts the txId. After the deadline only abort, release and the resolution of recorded entries happen, which are exempt; the (c) deadline/timeout write, which applies the shared loss function (section 3.6 step 12), is such a resolution of the recorded escrow entry. This applies to every kind with reservations, including (c) run escrow (section 3.6) and (d); a marketplace listing deadline must fit under the cap, or renewal of a longer listing is defined by the follow-up specification (section 3.7).
- [proposal] Kind (b) uses the platform `PurchaseId` as the dedupe key instead of a txId-derived key (section 3.6); its retention is [open] (section 8.3).
- [open] The cross-server clock skew bound S; nothing in the sources bounds it (DFM section 7 item 2).

### 3.5 Immutable terms

- [proposal] Content (in): `SchemaVersion`, kind, participant list (participantKey, role, an opaque profile reference), per-participant deltas as integer maps (definition id to count, currency to amount, and owned item instance ids where per-instance identity exists, FR-005), authority for any mint (named source: product, run, quest definition, live-ops ticket), the offer revision both sides confirmed (FR-050, kind (d) only), creation time and reservation deadline.
- [proposal] Out: Roblox Instances, Tool objects, Player objects, grid positions (a property of the item ledger entry, ADR 0027; until its slice 3 a capacity view derived from the count ledger, ADR 0022), display strings, client-supplied prices or quantities that were not re-derived by the server, and any mutable instance identity. No visual Instance as identity (AGENTS.md guardrail).
- [proposal] Canonical form: keys sorted, integers only (no fractional, NaN or infinite values, DFM FM-18), no nested tables beyond depth 4. Bounded: at most 16 delta lines per participant and at most 2,048 characters serialized; larger terms are refused.
- [proposal] `termsHash` is computed over the canonical form; a step whose terms hash differs from the stored one is `terms-mismatch` and changes nothing. [open] Hash algorithm (Luau has no built-in one; a pure-Luau function is needed; it guards against bugs, not adversaries, because terms are server-built).
- [proposal] The deltas of a kind (a) or (b) step come from the item ledger batch that is applied with it (ADR 0027). A batch has at most 16 operations, so it never needs more than 16 delta lines. [open] The core accepts only counts as deltas, so the hash does not bind owned item instance ids; an operation on one item (repair, enchant) must name the entry in its terms before it is journaled.
- [proposal] Plan before commit: before the decision write the coordinator runs the pure plan for every participant against its current state (ADR 0022 plan-before-write, all-or-nothing capacity gate) and refuses on any failure. For kinds with reservations, the reservation keeps the plan valid until the decision.

### 3.6 Fully specified kinds

**(a) Single-profile atomic mutation.**

1. [proposal] The coordinator validates the intent (type, bounds, ownership, rate limit, `expectedRevision`), builds terms, plans (section 3.5) and applies effect plus op record to the in-memory profile in one non-yielding step (local acceptance, state COMMITTING).
2. [proposal] It requests a save and then confirms with an own uncached read that the op record is stored (durable confirmation, COMMITTED). ProfileStore reads `profile.Data` inside the save transform (DFM section 3.2, PS:805), so effect and op record reach the store together.
3. [proposal] The item ledger (ADR 0027) becomes the canonical inventory and lives in `profile.Data` itself, so nothing is mirrored: the ledger batch and the op record are applied in the same step. `Value` is derived from it (`revision`, and `counts` over all locations) and is never stored beside it. [code] The live port changes carried, worn and stashed items only through the ledger (`src/shared/Eldoria/ItemLedger.luau`, ADR 0027 slices 3b and 4a); a Lune test runs its deltas through `applyAtomic` and gets the same revision and counts. [open] The running game saves no profile. The journal takes the ledger only through an injected items adapter (section 7.3), and it is not wired (ADR 0027 slices 4 and 5).
4. [proposal] A client that re-sends the same intent after a crash or reconnect carries the old revision and is rejected `stale-revision`; this, not the txId, protects against client re-sends.

**(b) Platform receipt grant.**

1. [proposal] On a receipt the coordinator checks the product allowlist and player availability (ReceiptLedger.luau:60-67 [code]) and whether the profile's receipt list already holds the `PurchaseId`; if so the result is `duplicate`.
2. [proposal] Otherwise grant and `PurchaseId` record go into the in-memory profile in one step, then save, then uncached read. `ProcessReceipt` returns `PurchaseGranted` ONLY after that read confirms the record; every other outcome returns `NotProcessedYet` and the platform retries later. This is the `store.commit` contract of ReceiptLedger.luau:6-10 [code].
3. [proposal] A receipt list that is full of entries inside the retention window answers `NotProcessedYet` (fail closed, no grant).

**(c) Run payout and escrow return (#3).**

1. [proposal] Precondition, following EXPEDITION-DESIGN section 5a: no kind (c) code exists or is written before #3 (Q14). Until #3 decides, death has NO run effect (Q11): no `Dead` record, no escrow release, no loss, nothing is written. The `Dead` state and `markDead` of ExpeditionRun are in memory only and report the lost run loot without writing anything durable (ExpeditionRun.luau:38-42 [code]). Steps 2-14 specify only the SHAPE of the transaction after #3.
2. [proposal] PREPARED: at deploy one run txId is generated and the run record is written into the owner's profile together with its escrow, i.e. a reservation (pending entry, role `escrow`) that freezes the loadout items referenced by the run (EXPEDITION-DESIGN.md section 2.2 keeps references, not copies). The run is not started before this deploy write is confirmed (E8 and E13 assume this). Frozen items cannot be deposited, traded or spent while the reservation exists. Which items are escrowed is [open] (#35, EXPEDITION-DESIGN Q4/Q16).
3. [proposal] One txId per run payout transaction: the escrow entry is the pending entry of that txId, and every terminal write of the run (payout, death, deadline/timeout abort, cancelled-deploy abort) uses that same txId; no second txId is generated for the payout or for a retry. A (c) run therefore consumes 1 pending slot while it is active and, after its terminal write, 1 applied slot (its op record) and no pending slot (section 5.2).
4. [proposal] Escrow deadline: derived from the run lifecycle (maximum run duration plus grace, value [open], #1/#3) AND capped at creation time + H - M (section 3.4). The two rules do not conflict: "tied to the run lifecycle" (section 8.3) means the deadline is computed from the run lifecycle within the cap; a run configuration whose lifetime would exceed the cap is refused at deploy.
5. [proposal] COMMITTING: on the first accepted `completeExtract` the payload is frozen (ExpeditionRun.luau:286-295 [code]) and the payout is decided under the run txId of step 3; no new txId is generated. One non-yielding in-memory step marks the run record terminal `Extracted` with that txId, credits the frozen lots, removes the escrow pending entry (releasing the escrow) and records the op key: effect, op record and run-terminal change live in ONE profile value. Then save and uncached read.
6. [proposal] No compensation and no abort transform for the payout: once the payout is accepted in memory it is never aborted. A compensating mutation of a profile-committed kind would be the rollback that section 6.5 forbids. Exactly two outcomes exist:
   - COMMITTED: any later successful save of the holding session persists it, because the save writes the whole in-memory profile value (PS:805 [code]). An ambiguous save (E5) is verified by an uncached read while the session is kept; if the op record is not yet visible, the unchanged held state is saved again and read again.
   - Session lost before a save landed: a displaced server's save edits nothing after a steal, because the save transform re-verifies session and load count (PS:765-778 [code]; this holds only for non-overwriting saves, section 4.5). The stored run record is therefore still non-terminal, the escrow is kept and the op record is absent: the tx is back at PREPARED (not applied), and effect, op record and run-terminal change roll back together because they were one value.
7. [proposal] Run terminal by death (after #3 only): one non-yielding in-memory step, followed by ONE profile write, sets the run record terminal `Dead`, removes the escrow pending entry, records the op key of the run txId (its 1 applied slot) and applies ONE shared mode-based loss function; the same function is used by the deadline/timeout abort (step 12). The loss function itself is [open] (#3, EXPEDITION-DESIGN Q16(a)). Constraints it must meet (EXPEDITION-DESIGN Q4): normal mode loses only run loot and nothing carried; run loot is the in-memory ExpeditionRun payload, a world-side value outside this profile transaction, so in normal mode the profile write debits nothing and every escrowed item returns. Hardcore loses carried items and keeps equipped items. Secured items are never lost (QR-018, FR-033). Escrow is never forfeited outright: every escrowed item is either returned or debited by the loss function, item by item, in that one write.
8. [proposal] Destination of Hardcore-debited items: destroyed or a claimable drop is [open] (EXPEDITION-DESIGN Q9 sub-question, QR-001, owner #3). If they drop, the ground-bag rule applies (section 4.5, section 8.1): the bag is credited only after an uncached read confirms the profile write that debited them. [open] next to that rule: a Hardcore loss applied by a deadline/timeout abort may find no live server for the run (EXPEDITION-DESIGN timeouts entry: a solo server closes when the last player leaves), and ground bags exist only for the session (ADR 0021), so such a drop may have nowhere to land.
9. [proposal] First terminal wins: payout, death, deadline/timeout abort and cancelled-deploy abort each require a non-terminal run record and are decided in one non-yielding step on the single-threaded session owner, so the first one accepted in memory wins and every later one is ignored (FR-034). A payout accepted in memory is already the first terminal, also while its save is IN_DOUBT; a death after it is ignored. Every terminal write follows the same local-acceptance/durable-confirmation path as the payout (step 6): an ambiguous save is resolved by an uncached read and a re-save of the held state while the session is kept.
10. [proposal] Grantor mapping (ExpeditionRun.luau:20-28 [code]): `committed` = durable confirmation; `duplicate` = the run was already terminal with this payout and that is durably confirmed; `unknown` = IN_DOUBT or not yet confirmed; `rejected` = refused BEFORE local acceptance (state stays PREPARED, payload stays frozen); what follows a rejection (for example a full stash) is [open] (#2/#3).
11. [proposal] Grantor retry: a `unknown` outcome or a throw keeps `grantPending`, and a later `completeExtract` calls the grantor again with the same `grantKey = runId` and the same frozen payload (ExpeditionRun.luau:286-298, 313-315 [code]). The retry finds the run record already terminal in memory, reuses the run txId and its op key and never credits again. It answers `duplicate` (or `committed`) only after a re-save of the held state plus an uncached read confirm the op record; until then it answers `unknown`. It never answers `rejected` after local acceptance, because ExpeditionRun treats `rejected` as not granted and clears `grantPending` (ExpeditionRun.luau:309-311 [code]) while the profile already holds the payout.
12. [proposal] PREPARED after the deadline or the Suspended timeout (section 6.2; EXPEDITION-DESIGN Q5/Q6, Q15(a)): ONE profile write of the same shape as step 7 sets the run record terminal, removes the escrow pending entry, records the op key of the run txId and applies the SAME shared loss function by mode; it applies only while the run record is non-terminal. It is not a full release. Whether a timeout ends in `Dead` or in a separate `Expired` state is [open] (EXPEDITION-DESIGN Q15(a) and timeouts entry, #3); ExpeditionRun has `Dead` but no `Expired` (ExpeditionRun.luau:42 [code]).
13. [proposal] Cancelled deploy: only the abort of a deploy cancelled before the run started is a FULL release. One profile write sets the run record terminal (aborted, state name [open], #3; ExpeditionRun has none, ExpeditionRun.luau:42 [code]), removes the escrow pending entry, returns every escrowed item and records the op key; the loss function is not called. Apart from the payout, which returns the escrow together with the credited lots (step 5), no other (c) path returns the escrow in full except as the result of the loss function. Whether a cancel after the run started counts as a cancelled deploy is [open] (#3); until decided such a cancel is refused and the run ends by payout, death or deadline/timeout. Every (c) terminal write removes the escrow pending entry in the same write that sets the run terminal, so (c) never reaches COMPENSATING.
14. [proposal] Session lost after a death or timeout was accepted in memory, before its write landed: nothing of it is durable (step 6, section 4.5), the stored run record stays non-terminal and the escrow stays pending. The death is NOT replayed, because no durable trace of it exists. The run ends later by the deadline/timeout abort of step 12 with the same shared loss function, or by a payout if the run is resumed and extracted under #1/#3 rules ([open]). Risk: in Hardcore a disconnect or a server crash between the death and the landed save can evade the death loss, because the run stays resumable and extractable until the deadline/timeout abort; the mitigation is [open] (#1/#3). [proposal] New in this spec, found in no other repo document: keep the disconnected player's body in the world, still able to die, for the Suspended wait, so a death can still be decided and saved by the live session; owned by #1/#3, [open].

### 3.7 Constraints for kind (d): trade, marketplace, two-player transfer (not enabled)

- [proposal] NOT enabled. A separate follow-up specification, owner approval, and T03-T06 evidence are required before enablement (PRD release rule 3, SOL-003 [decided-by-ADR] ADR 0010: explicit states, reservations, idempotency and reconciliation for multi-profile changes).
- [proposal] Conservation: the sum of deltas over all participants is zero for every definition id and currency (section 4.4).
- [proposal] FR-050: settles only when both participants confirmed the same immutable offer revision; the confirmed revision is part of the terms and its hash.
- [proposal] FR-051: one authoritative buyer and settlement even with the seller offline; achieved by the seller's reservation written while the seller was online (listing escrow) and by the commit-point record, so no write to an offline seller's profile is needed. Apply happens at the seller's next load, driven by the seller's own pending entry (never by the record alone) and removing that entry in the same write that adds the op record (section 3.4). The listing deadline is at most the deadline cap of section 3.4, or the follow-up specification defines renewal.
- [proposal] Each prepare entry is written only by the server holding that participant's session, never through `MessageAsync`. A direct trade therefore requires both participants on the same server.
- [proposal] Reused states and steps: PROPOSED, PREPARED, COMMITTING, IN_DOUBT, COMMITTED, COMPENSATING, ABORTED; steps reserve, decide, apply, release, ack; the commit-point record of section 5.3; load-time resolution of section 6.2.
- [decided-by-ADR] MemoryStore may be only a transient index and MessagingService only a hint (ADR 0010, SOL-003).

## 4. State machine

### 4.1 States

| State | Meaning | Durable trace | Terminal | Tag |
| --- | --- | --- | --- | --- |
| PROPOSED | Terms built and planned in memory; not every reservation is confirmed yet. | (a)(b): none; (c): possibly the deploy write (run record and escrow) while it is in doubt; (d): possibly the commit-point record (record state `PREPARED`, which means undecided) and some prepare entries, because the record is written first (section 5.3) | no | [proposal] |
| PREPARED/RESERVED | Every reservation confirmed by uncached read; for (d) the commit-point record exists in record state `PREPARED`. | prepare entries (and record) | no | [proposal] |
| COMMITTING | Decision write issued; local acceptance only. | possibly | no | [proposal] |
| IN_DOUBT | The decision write's outcome is unknown (FM-08). Resolved ONLY by an uncached read, never by issuing a new tx for the same intent. | unknown | no | [proposal] |
| COMMITTED | Decision write confirmed by uncached read. Per-participant apply may still be pending (it is idempotent and tracked per participant). | yes | yes | [proposal] |
| COMPENSATING | Abort decided durably; at least one reservation not yet released. | yes | no | [proposal] |
| ABORTED | Abort decided (or nothing was ever durable) and no reservation remains. | yes or none | yes | [proposal] |

[proposal] Reachability: (a) and (b) use PROPOSED, COMMITTING, IN_DOUBT, COMMITTED, ABORTED; (c) adds PREPARED; (d) uses all seven and is the only kind that reaches COMPENSATING. (c) never reaches COMPENSATING: every (c) terminal write (payout, death, deadline/timeout abort, cancelled-deploy abort) sets the run record terminal and removes the escrow pending entry in one profile write, so no reservation outlives the decision. Among the (c) aborts only the abort of a cancelled deploy is a full release; the death and the deadline/timeout abort apply the shared loss function by mode, and the payout returns the escrow with the credited lots (section 3.6 steps 5, 7, 12, 13). The payout ends in COMMITTED; death, deadline/timeout and cancelled deploy end in ABORTED (no payout). No state is unreachable across the set of kinds.

[proposal] The record state `PREPARED` of a (d) commit-point record means "undecided"; the tx state PREPARED additionally requires every prepare entry to be confirmed. A (d) tx whose record exists but whose prepares are incomplete is in tx state PROPOSED.

### 4.2 Transition table

Events: **E1** all reservations confirmed; **E2** refused (validation, capacity plan, ownership, stale revision, pending list full, grantor `rejected`); **E3** decide commit (issue decision write); **E4** decision write returned success and the uncached read confirms it; **E5** decision write errored, timed out, was cut by shutdown, or returned `unknown`; **E6** an uncached resolution read shows COMMITTED / the op record; **E7** an uncached resolution read shows not committed (record PREPARED or absent, op record absent); **E8** reservation deadline passed; **E9** cancel by a participant or the coordinator; **E10** every reservation release confirmed; **E11** the same txId or op key arrives again; **E12** fencing failure (session lost or epoch stale); **E13** the run owner died (kind (c) only, after #3; before #3 death has no run effect and E13 changes nothing, section 3.6 step 1). For (c), E8 covers both the reservation deadline and the Suspended timeout.

[proposal] Every (c) terminal write (payout, death, deadline/timeout abort, cancelled-deploy abort) is a decision write: between local acceptance and durable confirmation the tx is COMMITTING, and IN_DOUBT on an unknown outcome. E4 and E6 then end in COMMITTED for the payout and in ABORTED for every other (c) terminal write; E7 with the session lost returns to PREPARED (run record non-terminal, escrow pending). Cells that write "-> ABORTED" for a (c) terminal write mean this path.

| State | E1 | E2 | E3 | E4 | E5 | E6 | E7 | E8 | E9 | E10 | E11 | E12 | E13 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| PROPOSED | (a)(b): not used (no reservation), no change; (c): deploy write (run record plus escrow pending entry) confirmed by uncached read -> PREPARED; (d): last prepare entry confirmed -> PREPARED | (a)(b), and (c) with nothing durable: -> ABORTED; (c) with a deploy write that may have landed: cancelled-deploy write (run terminal, full release, op key; section 3.6 step 13) -> ABORTED; (d): abort transform on the record if it may exist, then -> COMPENSATING if a reservation write may have landed, else -> ABORTED | (a)(b): -> COMMITTING; (c)(d): reject `not-prepared` | reject `invalid-transition` | a reservation write is in doubt: stay, resolve that step by uncached read first | that reservation counts as confirmed; -> PREPARED if it was the last | that reservation is absent: re-issue the identical step (same op key) or -> ABORTED | (a)(b): no deadline, no change; (c): the run never started, so it is a cancelled deploy: as E2 for (c) (full release); (d): abort transform on the record, then -> COMPENSATING if a reservation may exist, else -> ABORTED | (a)(b): -> ABORTED; (c)(d): same as E8 | reject `invalid-transition` | answer `pending`, no effect | coordinator drops memory; leftovers resolved by E8 by the recovery owner | (a)(b)(d): not applicable, no change; (c): the run has not started (deploy unconfirmed): ignored and logged, no change |
| PREPARED | no change | (c): stay PREPARED, payload stays frozen (includes grantor `rejected`); (d): -> COMPENSATING via abort decision write | -> COMMITTING | treated as E6 | reject: no decision write issued | -> COMMITTED | no change | (c): deadline/timeout write (run terminal, escrow pending entry removed, op key, SAME shared loss function by mode; not a full release; section 3.6 step 12) -> ABORTED, only while the run record is non-terminal; (d): -> COMPENSATING via abort decision write (creates ABORTED if the record is absent) | (c): cancelled deploy before the run started: cancelled-deploy write (full release, section 3.6 step 13) -> ABORTED; cancel after the run started: [open] (#3), refused until decided, no change; (d): same as E8 | reject `invalid-transition` | answer `pending`, no effect | no durable change; recovery owner continues (section 6) | (a)(b)(d): not applicable, no change; (c) before #3: no effect, nothing written (Q11); (c) after #3: death write (run terminal `Dead`, escrow pending entry removed, op key, shared loss function; section 3.6 step 7) -> ABORTED, only while the run record is non-terminal; first terminal wins |
| COMMITTING | no change | ignored and logged (terms fixed, decision issued) | no-op, no second write | -> COMMITTED | -> IN_DOUBT | -> COMMITTED | reject: no read while the write is in flight | (a)(b): no deadline, no change; (c): no change, the accepted terminal (an accepted payout included) is never replaced; (d): no change, the decision transform enforces the deadline | reject `too-late` | reject `invalid-transition` | answer `pending`, no effect | -> IN_DOUBT | (a)(b)(d): not applicable, no change; (c): the terminal already accepted in memory (payout, death, timeout or cancel) is the first terminal: death ignored and logged, no change |
| IN_DOUBT | no change | ignored (a decision may exist) | reject: no new decision; only a re-save of the unchanged held profile (single durable participant, session held) is allowed, then read again | -> COMMITTED | stay, retry the read with backoff | -> COMMITTED | (a)(b)(c), session held: stay, re-save the held state and read again; (a)(b), session lost: -> ABORTED (nothing durable); (c), session lost: -> PREPARED (run record non-terminal, escrow kept, not applied; a lost death or timeout is not replayed); (d): -> PREPARED | (d): issue abort transform, its result decides (-> COMPENSATING or -> COMMITTED); (a)(b)(c): no change, resolved by E6 or E7 only ((c): an accepted terminal is never replaced) | reject `too-late` | reject `invalid-transition` | answer `in-doubt`, no effect | stay; the next session owner resolves at load | (a)(b)(d): not applicable, no change; (c): local acceptance of the terminal in doubt (also a payout) is the first terminal: death ignored and logged; if the session is then lost the run is PREPARED again and the death is not replayed (section 3.6 step 14) |
| COMMITTED | no change | no change | no change (replay) | no change | per-participant apply step in doubt; tx stays COMMITTED | no change | treated as a stale read: re-read uncached, alert if it persists | no change; (d) abort transform refuses | reject `committed` | reject `invalid-transition` | answer `committed` (replay), no effect | no change; pending apply done by next owner at load | (a)(b)(d): not applicable, no change; (c): run already terminal by payout: death ignored, no change |
| COMPENSATING | no change | no change | reject `aborted` | reject `invalid-transition` | release step in doubt: stay, resolve by read | invariant breach: freeze, report, live-ops | no change, continue releasing | no change | no change | -> ABORTED | answer `aborted`, no effect | stay; release continues at next load | not applicable ((d) only state), no change |
| ABORTED | no change | no change | reject `aborted` | reject `invalid-transition` | no change | invariant breach: freeze, report, live-ops | no change | no change | no change | no change | answer `aborted`, no effect | no change | (a)(b)(d): not applicable, no change; (c): run already terminal: death ignored, no change |

### 4.3 Terminal rules, triggers and replay

- [proposal] COMMITTED and ABORTED are terminal and have no outgoing transition. The first decision write that lands wins: for (d) through the commit-point transform (PREPARED to COMMITTED or ABORTED only; absent to ABORTED only); for (a)-(c) because the profile session owner is single-threaded and a displaced server's save edits nothing (PS:765-778 [code], DFM FM-11; qualified in section 4.5).
- [proposal] Presumed abort, (d): when the deadline passes, abort is written through the same transform as commit, so a commit that arrives late finds ABORTED and fails. For (c) the payout, the death, the deadline/timeout abort and the cancelled-deploy abort are all in-memory moves on the single-threaded session owner that require a non-terminal run record, decided in one non-yielding step, so the first one wins; an accepted payout is never aborted (section 3.6 step 9). Safety does not depend on clocks; clocks only decide when an abort is attempted.
- [proposal] Who may trigger: E1/E3/E9 the coordinator (E9 also a participant through a validated intent); E2 the coordinator or a participant's session owner; E4-E7 the actor that issued or resolves the write; E8 the reconciler of any participant's session owner, or the live-ops tool after the deadline only; E10 each participant's session owner; E12 is observed by the acting server. Clients never trigger a transition directly.
- [proposal] Replay results per state: PROPOSED/PREPARED/COMMITTING `pending`; IN_DOUBT `in-doubt`; COMMITTED `committed`; COMPENSATING/ABORTED `aborted`. A replay never changes state or value.

### 4.4 Conservation invariant

[proposal] For every definition id and currency, the sum of deltas over all participants of a transfer is zero; for a mint the sum equals the amount named in the terms by a named authority (product grant, frozen run payload, quest definition, live-ops ticket). Proof sketch:

1. The deltas are fixed in the terms at PROPOSED and validated to sum to zero (or to the named mint); the hash binds every later step to them.
2. Each participant applies its delta at most once: the op key and the delta are written in the same atomic profile value, a replayed op key is answered without effect, op records are kept at least H + 2S, NEW requests with older txIds are rejected, and a recorded pending entry is removed in the same write that adds its op record, so its apply cannot repeat after the op record is compacted (section 3.4).
3. Deltas are applied only after the decision is COMMITTED, and the decision is unique (section 4.3).
4. A debit is feasible at decision time because its amounts were removed from the available balance by the reservation and can afterwards only be consumed by apply or returned by release.
5. Hence every participant applies its delta exactly once (COMMITTED, possibly later at load) or not at all (ABORTED), so the total is preserved. Between decision and apply, value is counted as reserved or pending credit, not lost.

[proposal] A (c) loss applied by the shared loss function (section 3.6 steps 7 and 12) is a documented sink, not a transfer; whether it is a sink or a world-side drop is [open] (#3, section 3.6 step 8). World actors are outside this sum; any loss on their side is a documented sink that is reported (ADR 0021 known gaps).

### 4.5 Fencing and revisions

- [proposal] Every durable step stores the session epoch of the writer. Only the current session owner of a profile may apply, release or resolve that profile's entries; a step written under an older epoch stays valid durable data but its writer may no longer act on it.
- [code] ProfileStore already refuses to edit a record whose session or load count differ (PS:765-778), but only while `is_overwriting` is not true (PS:767); with it true the check is skipped and ownership is assumed (PS:776-778). The only call site that passes true is the view-mode `Profile:SetAsync` (PS:1143-1151, view mode enforced at PS:1145-1147); every other `SaveProfileAsync` call passes false or nothing (PS:859, 1107, 1204, 1366, 1573, 2176, 2252).
- [proposal] Every claim in this document that a displaced server's save edits nothing therefore holds only for non-overwriting saves. A live-ops overwrite through a view-mode profile and `Profile:SetAsync` is outside that guarantee: it replaces `Data`, including its pending entries, op records and run records, and clears the active session even while a live session holds the profile (PS:805, 819-820 [code]). Any such tool must be audited, and its use recorded, before it is allowed near profiles with transaction data; until then it is not part of any recovery path in section 6.
- [proposal] Before any decision write the coordinator verifies that it still holds the session of every durable participant it acts for, by an uncached read of `ActiveSession` and `SessionLoadCount` (DFM section 3.2); a mismatch is E12.
- [proposal] Stale revisions (Settlement `expectedRevision`, ItemRules `rev`, FR-050 offer revision) are checked after the replay check and before planning, as the existing modules already do (Settlement.luau:363-373; ItemRules.luau:326-342 [code]).
- [proposal] Local acceptance may be shown to the player as pending. Durable confirmation is only the own uncached post-write read (DFM section 3.2, INV-02); `LastSavedData`, `KeyInfo` and `OnAfterSave` never confirm. No external effect (receipt answer, notification to another player, telemetry claiming success) may depend on an unconfirmed tx.
- [proposal] Moving items out of a profile to the world or to another player (for example a drop or death drain into a ground bag) waits for durable confirmation: the world-side or receiving-side credit is created only after an uncached read confirms the profile write that debited the items, which also persists every earlier in-memory credit of that profile value. Until then the items are shown as pending. No in-memory credit outside the profile is ever stacked on unconfirmed profile credits, because a session loss would roll the profile back while the world copy survives. [open] For a Hardcore death drop (only if #3 chooses a drop over destruction, section 3.6 step 8): a deadline/timeout abort may run with no live server for the run, and ground bags exist only for the session (ADR 0021), so the drop may have nowhere to land.

## 5. Durable journal and commit point

### 5.1 Single durable participant: the profile is the commit point

- [proposal] For (a), (b) and (c) the participant's profile is the journal and the commit point; no separate store is used. Effect, op record and, for (c), the run record change and the removal of the escrow pending entry are written in the same profile value, so a session loss rolls them back together (for non-overwriting saves, section 4.5).
- [proposal] For (b), `ProcessReceipt` returns `PurchaseGranted` only after the profile save is confirmed by the uncached read (section 3.6).
- [proposal] Budget cost: one forced profile save plus one uncached read per tx, counted against the request budgets (DFM FM-02, INV-08). Saves are not coalesced across txs that need their own confirmation.

### 5.2 Profile records (schema)

[proposal] A new profile section `Tx` (no wiring now):

| Field | Type | Bounds | Tag |
| --- | --- | --- | --- |
| `SchemaVersion` | integer | 1 | [proposal] |
| `applied` | list of AppliedOp | at most APPLIED_LIMIT entries (default 512; hard ceiling STRUCT_MAX_APPLIED = 1024, section 7.2 H3) | [proposal]; ceiling [code] |
| `pending` | list of PendingEntry | at most PENDING_LIMIT entries (default 8; ceiling STRUCT_MAX_PENDING = 16) | [proposal]; ceiling [code] |
| `receipts` | list of ReceiptRecord | at most RECEIPT_LIMIT entries (default 128; ceiling STRUCT_MAX_RECEIPTS = 256) | [proposal]; ceiling [code] |

AppliedOp:

| Field | Type | Bounds | Tag |
| --- | --- | --- | --- |
| `opKey` | string | at most 49 characters, shape of section 3.4 | [proposal] |
| `kind` | string enum | `a`, `c`, `d` (receipts use ReceiptRecord) | [proposal] |
| `termsHash` | string | at most 64 characters | [proposal] |
| `at` | integer | server time in seconds when applied | [proposal] |
| `epoch` | integer | session epoch that applied it | [proposal] |

PendingEntry (PREPARE entry, written to each participant's profile BEFORE the commit point):

| Field | Type | Bounds | Tag |
| --- | --- | --- | --- |
| `txId` | string | 31 characters, section 3.4 | [proposal] |
| `kind` | string enum | `c`, `d` (`reserve` refuses `a` and `b`; needed for the AppliedOp `kind`) | [code] TransactionCore `reserve` |
| `termsHash` | string | 1..64 characters | [proposal]; bound [code] |
| `role` | string enum | `debit`, `credit`, `both`, `mint-target`, `escrow` (the terms roles, copied by `reserve`) | [code] |
| `reserved` | map definition id or currency to integer | at most 16 lines, integers 1..1e9 | [proposal] |
| `deadline` | integer | absolute server time in seconds, at most creation time + H - M (section 3.4); for (c) derived from the run lifecycle within that cap (section 3.6, value [open]) | [proposal] |
| `epoch` | integer | session epoch that wrote it | [proposal] |
| `state` | string enum | `PREPARED` is the only value the core writes; `IN_DOUBT` is NOT persisted: the reconciler keeps it in memory per session (section 7.2) | [code]; [proposal] |

ReceiptRecord: `purchaseKey` (string, the platform id, 1..`maxPurchaseKeyLength`, default 64, hard ceiling 128; the bound itself stays [open]), `at` (integer), `epoch` (integer). [proposal]; bounds [code]

[code] Every record has exactly these fields and no others; `at`, `epoch` and `deadline` are exact integers (|x| <= 2^52, `deadline` >= 0). `checkSection` enforces this shape (section 7.2).

- [proposal] The pending list has a FIXED limit and rejects a new tx with `pending-full` when full. It NEVER evicts: an entry is removed only in the same atomic write that applies it (adding the op record) or releases it after an abort; for (c) that is the single terminal write of the run (payout, death, deadline/timeout abort or cancelled-deploy abort, section 3.6), whose landing is itself the decision. This differs deliberately from the ProfileStore message queue, which drops its oldest entries silently (PS:1702-1704 [code]).
- [proposal] The applied list also never evicts entries younger than H + 2S. A new tx is refused (`applied-full`, no state change) when the applied entries younger than H + 2S plus the pending entries would exceed APPLIED_LIMIT; every recorded pending entry thereby keeps a reserved slot for the op record its resolution adds, so resolution is never blocked by a full list. Older entries are compacted (section 5.5). A (c) run has one txId and therefore uses exactly 1 pending slot while active (which also reserves 1 applied slot) and exactly 1 applied slot after its terminal write (section 3.6 step 3).
- [proposal] The receipt list never evicts entries inside the receipt retention window; when full of such entries a new receipt is answered `NotProcessedYet` (section 3.6 (b)).
- [proposal] Size (corrected in T05 preparation, section 7.2 H3): worst case with every string escaped (6 characters per character) and 24 characters per number, an AppliedOp is at most 535 characters serialized, a PendingEntry at most 7,167 (16 reserved lines with 64-character ids) and a ReceiptRecord at most 850. At the structural ceilings (1,024 / 16 / 256) the section stays at most 880,240 characters, within a quarter (1,048,576) of the 4,194,304-character value limit (DFM section 2). The section counts against that limit and is size-checked before every save (DFM FM-18).

### 5.3 More than one durable participant: commit-point record (NOT enabled)

- [proposal] Only for kind (d). A separate DataStore keyed by txId, written ONLY through `UpdateAsync` with a pure transform (DFM INV-10, FM-19) that enforces section 4.2: create as PREPARED only if absent; PREPARED to COMMITTED only if the terms hash matches, every listed participant's prepare was confirmed and the writer's time is not past the deadline; PREPARED to ABORTED always; absent to ABORTED (create-if-absent); a repeat of the same decision returns the record unchanged (idempotent replay); any other change returns nil (no write).
- [proposal] Order: create record (record state `PREPARED`; tx state still PROPOSED) -> prepare entry in each participant profile, each confirmed by uncached read (tx state PREPARED once all are confirmed) -> decision write -> apply per participant (one profile save that removes its pending entry and adds the op record; a participant without a pending entry for the txId applies nothing) -> ack per participant in the record.
- [proposal] Record fields: `SchemaVersion`, `txId`, `state`, `termsHash`, `terms` (canonical, at most 2,048 characters, so participants can apply without the coordinator), `participants[]` (participantKey, role, opaque profile reference, `epochAtPrepare`, `acked`), `createdAt`, `deadline`, `decidedAt`, `decidedBy` (`coordinator`, `deadline`, `live-ops`).
- [proposal] Budget: per two-party tx, two record `UpdateAsync` calls (create, decide) plus one ack per participant, i.e. four in total, each counting against the read and the write budget (DFM section 2, FM-02), plus two prepare and two apply profile saves and their confirmation reads.
- [proposal] First use is gated by T04 and T06 evidence. [decided-by-ADR] ADR 0019 decision 4 currently allows `UpdateAsync` only in `src/server/ProfileStore.luau`; this store therefore needs either a proposed ADR amendment for one audited second site or an Eldoria patch inside ProfileStore.luau (section 8.2).

### 5.4 Alternatives for the multi-participant commit point

| Alternative | Rejection reason | Tag |
| --- | --- | --- |
| Coordinator record inside the initiator's profile | Only the initiator's session can write it; settlement blocks while the initiator is offline, which violates FR-051 and SOL-003 (offline settlement must be recoverable). | [proposal] |
| MemoryStore only | Not durable; ADR 0010 allows MemoryStore only as a temporary index or coordination aid. | [decided-by-ADR] ADR 0010 |
| One shared profile blob holding both players | Not cross-profile: each player's data lives in its own session-locked profile (ADR 0019); a shared blob would add a second owner of player state. | [proposal]; [decided-by-ADR] ADR 0010 (no two frameworks) |
| MessagingService (or `MessageAsync`) as the transport | Best effort / hint only (ADR 0010, DFM FM-14, INV-12); `MessageAsync` drops old messages and returns false during shutdown (PS:1668-1670, 1702-1704). | [decided-by-ADR] ADR 0010; [code] |

### 5.5 Retention, compaction, schema version and migration

- [proposal] Op records and terminal commit-point records are kept at least H + 2S, measured by the compacting server, and then compacted to nothing (by `compact`, and since T05 preparation also by every admission, `applyAtomic` and `reserve`, before it counts `applied-full`; section 7.2 H1) (no tombstone needed: section 3.4 rejects NEW requests with their txIds by age, and the pending entry each op record resolved was removed in the same write that added it, so nothing is left that could be resolved again). A commit-point record is compacted only after every listed participant has acked; until then it is kept regardless of age. Cleanup for participants who never return is [open].
- [proposal] Receipt records are kept for their own retention window; how long the platform may redeliver an unresolved receipt is [open], so RECEIPT retention must be decided by the owner (section 8.3).
- [proposal] `SchemaVersion` in the `Tx` section and in every record; migrations are pure functions with a backup before any destructive step; an older server refuses a newer version (DFM FM-13, FM-15).
- [proposal] Settlement section and profile v1: the Settlement section keeps its own ledger for now; on adoption its `opId` becomes the op key of section 3.4 and its ledger moves from count eviction to age-based retention (section 8.1). The legacy v1 record gets no `Tx` section; the import into ProfileStore (DFM FM-16) creates it empty. No wiring is done by this document.

### 5.6 MessageAsync and notifications

- [proposal] `MessageAsync` is a DELIVERY HINT ONLY. The durable record is the truth.
- [code] ProfileStore drops the oldest message beyond 1000 silently (PS:193, 1702-1704) and `MessageAsync` returns false once closing has started (PS:1668-1670, 1746).
- [proposal] A failed, cut-off or unknown send is treated like IN_DOUBT for the notification only; the tx state is unaffected and nothing is retried as a new tx.
- [proposal] Participants discover pending work by themselves at session load, by an uncached read of their own pending entries and, for (d), of the commit-point record of each listed txId; they never wait for a message. This resolution is exempt from the age check and removes each pending entry in the same write that applies or releases it (section 3.4).

## 6. Authority and recovery ownership

### 6.1 Owners per layer

| Layer | Owner (target, not existing) | Tag |
| --- | --- | --- |
| Pure core: id shape, terms canonical form and hash, state machine, conservation check, plan | one module in `src/shared/Eldoria` (name chosen in T03; no empty package created now) | [proposal] |
| Durable adapter: profile `Tx` section, uncached confirmation read, epoch check, commit-point store | one module in `src/server` on top of ProfileStore; no second profile framework | [proposal]; [decided-by-ADR] ADR 0010, ADR 0019 decision 1; REUSE-STRATEGY rule 3 |
| Reconciler | server, per profile session (T05) | [proposal] |
| Domain rules | Settlement, ItemRules, ExpeditionRun, ReceiptLedger stay owners of their rules and call the core | [proposal] |

### 6.2 Recovery owner per state

| State found | Recovery owner | Trigger | Idempotent action | Tag |
| --- | --- | --- | --- | --- |
| PROPOSED | none (memory only) | - | nothing to recover; a re-sent client intent with an old revision is `stale-revision` | [proposal] |
| PREPARED, before deadline | participant session owner (reconciler) | profile load; reconciler tick | keep reserved; (c) resumes the run per #1/#3 rules ([open]); (d) read commit-point record | [proposal] |
| PREPARED, after deadline or Suspended timeout | (c): the run owner's session owner (reconciler); (d): any participant's reconciler; live-ops | reconciler tick; profile load | (c): one profile write that sets the run record terminal, removes the escrow pending entry, records the op key of the run txId and applies the shared loss function by mode (section 3.6 step 12; not a full release; before #3 nothing exists), only while the run record is non-terminal; (d): abort transform (create-if-absent ABORTED), then release | [proposal] |
| COMMITTING / IN_DOUBT | session owner that holds the profile, or the next one | profile load; reconciler tick | uncached read; never a new tx; (a)(b)(c) with session held: re-save the held state and read again; (a)(b) with session lost: ABORTED, nothing durable; (c) with session lost: the next owner finds the run record non-terminal, escrow kept, so the tx is PREPARED again; no compensation and no abort transform for (c); (d): read the commit-point record | [proposal] |
| (c) death or timeout accepted in memory, terminal write not confirmed | session owner that holds the profile; after a session loss the next one | save result; profile load | session held: uncached read, re-save the held state if the op record is absent, read again; session lost before the write landed: the next owner finds the run record still non-terminal and the escrow pending; the death is not replayed; the run ends by the later deadline/timeout abort with the same shared loss function, or by a payout if resumed under #1/#3 rules ([open]); Hardcore loss-evasion risk, section 3.6 step 14 | [proposal] |
| COMMITTED, apply pending | each participant's session owner | profile load | only if the participant's own pending entry exists: apply delta under the op key and remove the pending entry in the same write; then ack | [proposal] |
| COMPENSATING ((d) only) | each participant's session owner | profile load; reconciler tick | release reservation under op key `<txId>:<p>:release`, removing the pending entry in the same write; ack | [proposal] |
| ABORTED / COMMITTED, fully acked | compaction job | reconciler tick | compact after H + 2S | [proposal] |

### 6.3 Load-time resolution

- [proposal] At profile load (after the load gate accepted the data, PLAYER-LOAD-GATE.md) the reconciler reads every pending entry and, for (d), the commit-point record of each txId with an uncached read, then applies (COMMITTED), releases (ABORTED) or leaves it (PREPARED before deadline); a (c) escrow entry after its deadline or timeout is resolved by the write of section 3.6 step 12 (shared loss function, not a full release). This resolution is exempt from the age check of section 3.4; each apply or release removes the pending entry in the same write, and nothing is applied for a txId without a pending entry.
- [proposal] Initiator crash after COMMITTED and before notifying: covered, because participants resolve from the record at their next load. Session end with apply pending: covered by the same path.
- [proposal] If the commit-point read fails at load: the profile still becomes Ready, the reserved amounts stay frozen and the entry is marked IN_DOUBT, and the reconciler retries with backoff. The profile is NOT set Failed, and nothing is applied or released without a successful read.
- [proposal] If the commit-point record is missing: before the deadline the entry stays pending; after the deadline the reconciler writes ABORTED with create-if-absent, so the initiator's commit can only succeed by moving an existing record out of PREPARED, which is now impossible.

### 6.4 Crash matrix

| Kind | Crash after | Durable state found | Tx state | Recovery action | Tag |
| --- | --- | --- | --- | --- | --- |
| (a) | local acceptance, before save landed | nothing | ABORTED (never durable) | none; client re-send is `stale-revision` or a new intent | [proposal] |
| (a) | save landed, before confirmation read | op record present | COMMITTED | next load sees it; replay answers `committed` | [proposal] |
| (a) | save errored with unknown outcome, server alive | unknown | IN_DOUBT | uncached read; re-save held state if absent and session held | [proposal] |
| (b) | grant in memory, before save landed | nothing | ABORTED | platform retries; processed again from scratch with the same `PurchaseId` dedupe | [proposal] |
| (b) | save landed, before `PurchaseGranted` returned | receipt record present | COMMITTED | platform retries; dedupe answers `duplicate`, return `PurchaseGranted` | [proposal] |
| (c) | deploy write landed (run record + escrow) | PREPARED | PREPARED | run resumes or ends per #1/#3 ([open]); escrow stays frozen | [proposal] |
| (c) | payout in memory, before save landed (session lost) | run record non-terminal, escrow pending entry present, no op record | PREPARED (not applied) | effect, op record and run-terminal change were one profile value, so none landed (PS:765-778 [code], non-overwriting saves only, section 4.5); no compensation; run resumes or ends per #1/#3 ([open]); a later payout reuses the run txId and its op key, safe because the op record is absent and only a non-terminal run can pay | [proposal] |
| (c) | payout save outcome unknown, session still held | unknown | IN_DOUBT | uncached read; if the op record is absent, re-save the held state and read again; grantor answers `unknown` until confirmed, then `duplicate` on retry with the same run txId | [proposal] |
| (c) | payout save landed, before confirmation | run record terminal `Extracted` with the run txId | COMMITTED | after an uncached read confirms it, the grantor answers `duplicate`; no second payout | [proposal] |
| (c) | death or timeout accepted in memory, before its write landed (session lost) | run record non-terminal, escrow pending entry present, no op record | PREPARED | nothing of the death or timeout is durable; the death is not replayed; the run ends by the later deadline/timeout abort with the same shared loss function, or by a payout if resumed ([open]); Hardcore loss-evasion risk (section 3.6 step 14) | [proposal] |
| (c) | death or timeout write outcome unknown, session still held | unknown | IN_DOUBT | uncached read; if the op record is absent, re-save the held state and read again; later terminal events are ignored meanwhile | [proposal] |
| (c) | death or timeout write landed, before confirmation | run record terminal, escrow pending entry removed, op record present, loss applied by the shared function | ABORTED | an uncached read confirms it; later terminal events ignored; a Hardcore drop (if #3 chooses one) is credited only after this confirmation (section 4.5, [open]) | [proposal] |
| (c) | cancelled-deploy write landed | run record terminal (aborted), escrow pending entry removed, every escrowed item returned, op record present | ABORTED | none; full release, loss function not applied | [proposal] |
| (d) | record created (record state `PREPARED`), no prepare yet | record `PREPARED`, no pending entry | PROPOSED | deadline -> abort transform -> ABORTED (no reservation to release) | [proposal] |
| (d) | first prepare landed, second not | record `PREPARED`, one pending entry | PROPOSED | deadline -> abort transform (record ABORTED) -> COMPENSATING until the owner of the first releases at load -> ABORTED | [proposal] |
| (d) | all prepares landed, before decision | record PREPARED | PREPARED | coordinator may decide; else deadline -> ABORTED | [proposal] |
| (d) | decision write sent, outcome unknown | record PREPARED or COMMITTED | IN_DOUBT | uncached read decides; abort transform after deadline loses to a landed commit | [proposal] |
| (d) | decision COMMITTED, before any apply | record COMMITTED | COMMITTED | each participant applies at its next load | [proposal] |
| (d) | one apply landed, other not | record COMMITTED, one pending entry | COMMITTED | remaining participant applies at load; replay of the first is a no-op | [proposal] |
| (d) | applies landed, before ack | record COMMITTED, acks missing | COMMITTED | next load finds no pending entry for that txId, applies nothing (apply is never driven by the record alone) and writes the ack | [proposal] |
| (d) | abort decided, before release | record ABORTED, pending entries | COMPENSATING | each participant releases at load | [proposal] |
| any | shutdown cut a write (401/402, BindToClose 30 s) | unknown | IN_DOUBT | resolved at next load by uncached read (DFM FM-07) | [proposal] |

### 6.5 Client intents, rate limits, live-ops, unsupported cases

- [proposal] Client intents carry an intent nonce and the revision they saw. Within a session the server maps nonce to txId and answers a duplicate with the stored replay result; across sessions the revision check rejects a duplicate. Intent fields are validated for type, bounds, finiteness and ownership (QR-005, QR-021).
- [proposal] Rate limits: at most one non-terminal tx per profile per kind, at most 4 intents per second per player; excess is refused without state change. Values are owner decisions.
- [proposal] Live-ops may only abort a PREPARED tx after its deadline, with an audit entry, through the same path as the reconciler: for (d) the record transform, for (c) the single deadline/timeout write of section 3.6 step 12 (shared loss function, not a full release) by the run owner's session owner. A live-ops overwrite through `Profile:SetAsync` is not such a path (section 4.5). Reverting a COMMITTED tx is NOT supported; a correction would be a new, separately authorized tx. For a profile-committed kind ((a)-(c)) a compensating mutation of an effect that was accepted in memory would be exactly this rollback and is likewise forbidden; (c) can only be aborted from PREPARED, before a payout was accepted (section 3.6).
- [proposal] Explicitly NOT supported: transactions across universes or experiences, rollback of a committed tx, client-supplied txIds or op keys.
- [open] Disconnect during an extraction run: the current reading of EXPEDITION-DESIGN Q5/Q6/Q12 (channel cancelled, run Suspended) is unconfirmed and is not authoritative for this document. The death/timeout loss-evasion risk and the lingering-body proposal are in section 3.6 step 14.

## 7. Test obligations

T03 (model and invariants, Lune, fake clock and RNG):

| ID | Case | FM / INV |
| --- | --- | --- |
| TX-01 | Conservation: random transfers and mints over 2 participants; sums equal zero or the named mint after any interleaving. | INV-04 |
| TX-02 | Replay of the same op key at every state returns the documented replay result with no effect. | INV-04, FM-08 |
| TX-03 | Double spend: two txs reserving the same amount; the second is refused at plan or reservation. | INV-04 |
| TX-04 | Conflicting reservations on one escrowed item; only one PREPARED. | INV-04 |
| TX-05 | Every cell of the section 4.2 table, including all `invalid-transition` cells. | FM-17 |
| TX-06 | Stale txId for a NEW tx or NEW op key: older than H and newer than now + S are rejected before lookup; boundary values. Resolution of a recorded pending entry older than H is not age-checked and succeeds. A reservation deadline beyond creation time + H - M is refused; for (d) a commit after the deadline is refused; for (c) payout and deadline abort race on the session owner and the first wins. | INV-04 |
| TX-07 | Eviction replay: resolve a recorded pending entry (op record added and pending entry removed in one write), compact the op record after H + 2S, then re-send the old txId as a new request (rejected `stale-tx`) and re-run load-time resolution (no pending entry, nothing applied); the delta is applied exactly once. Also a (d) record COMMITTED without a pending entry applies nothing. | INV-04 |
| TX-08 | Pending list full: new tx refused, nothing evicted. | FM-14 (contrast) |
| TX-09 | Terms mismatch at any step: `terms-mismatch`, no change. | INV-04 |
| TX-10 | Deadline vs late commit: abort written first, commit transform refuses; and the reverse. | FM-17 |
| TX-11 | Transform purity: run each decision transform twice; identical output, no side effect. | INV-10, FM-19 |
| TX-12 | Grantor mapping for (c): `committed`, `duplicate`, `unknown`, `rejected`, throw. Retry with the same `grantKey = runId` after `unknown`: same run txId, no second credit, `unknown` until re-save plus uncached read confirm, never `rejected` after local acceptance. Session loss before the save landed: run record non-terminal, escrow kept, no op record, nothing compensated. | FM-08 |
| TX-13 | Receipt: `PurchaseGranted` only after confirmed read; duplicate redelivery. | FM-08, INV-02 |
| TX-14 | Stale epoch: a step from an older session does not act. | FM-10, FM-11 |
| TX-15 | Client re-send with old revision after commit is `stale-revision`. | INV-04 |
| TX-16 | Terms bounds: oversize, fractional, NaN, infinite values refused. | FM-18 |
| TX-29 | Applied list full: applied entries younger than H + 2S plus pending entries reach APPLIED_LIMIT; a new tx is refused `applied-full` with no state change, nothing is evicted, and resolving an existing pending entry still succeeds in its reserved slot. | INV-04 |
| TX-30 | Receipt list full of entries inside the retention window: a new receipt is answered `NotProcessedYet`, nothing is granted, nothing is evicted; a redelivered known `PurchaseId` still answers `duplicate`. | FM-08, INV-04 |
| TX-31 | (c) death after the payout was accepted in memory (COMMITTING or COMMITTED): ignored, run stays terminal `Extracted`, no loss applied, one op record only. | INV-04 |
| TX-32 | (c) death while the payout is IN_DOUBT: local acceptance of the payout is the first terminal, the death is ignored; after a subsequent session loss the run is PREPARED again and the death is not replayed. | FM-08, INV-04 |
| TX-33 | (c) death versus deadline/timeout race: both offered in either order; the single non-yielding step accepts exactly one, the other is ignored; one pending entry removed, one op record added. | FM-17, INV-04 |
| TX-34 | (c) terminal write by death and by deadline/timeout: one profile write sets the run terminal, removes the escrow pending entry, adds one op record and applies the shared loss function, identical for both paths and both modes; the loss function is a test stub because the rule is [open] (#3); every escrowed item is either returned or debited, none is forfeited outright. | INV-04 |
| TX-35 | (c) secured items outside the escrow (for example the stash) are untouched by every terminal write, in normal and Hardcore mode. | INV-04 |
| TX-36 | (c) cancelled-deploy abort: one write returns every escrowed item (full release), removes the pending entry, adds one op record and does not call the loss function; a cancel after the run started is refused while that rule is [open]. | INV-04 |
| TX-37 | (c) slot accounting: one txId per run; an active run uses 1 pending slot and reserves 1 applied slot; after its terminal write it uses 1 applied slot and no pending slot; a payout retry and a re-save never create a second txId. | INV-04 |

T06 (fault injection, fresh process after each fault, fake store and fake messaging):

| ID | Fault point | Expected | FM / INV |
| --- | --- | --- | --- |
| TX-17 | After each durable write of (a), (b), (c) and (d) in section 6.4 | exactly one terminal result, conservation holds | FM-17, INV-04 |
| TX-18 | Write applied, then error returned (unknown outcome) at each step | IN_DOUBT, resolved by uncached read, one effect | FM-08, INV-02 |
| TX-19 | Throttle 301-306 and 502 on decision and on confirmation read | no state change claimed, bounded retry | FM-01, FM-03, INV-07 |
| TX-20 | Budget exhausted | critical tx writes not skipped silently, reported | FM-02, INV-08 |
| TX-21 | Shutdown cut (401/402, 30 s) mid-tx | IN_DOUBT, resolved at next load | FM-07, INV-06 |
| TX-22 | Second server takes the session mid-tx | displaced server writes nothing, new owner resolves | FM-09, FM-10, FM-11, INV-11 |
| TX-23 | Cached read after write | confirmation uses an uncached read | FM-20, INV-02 |
| TX-24 | `MessageAsync` message dropped (queue over 1000) | tx resolved at load anyway | FM-14, INV-12 |
| TX-25 | `MessageAsync` returns false (closing) or never arrives | tx state unchanged, resolved at load | FM-14, FM-07, INV-12 |
| TX-26 | Commit-point read fails at load | profile Ready, entry IN_DOUBT, reserved frozen, nothing applied | FM-04, FM-17 |
| TX-27 | Commit-point record missing after deadline | create-if-absent ABORTED; late commit fails | FM-17 |
| TX-28 | Non-retryable 103/104/105 on a tx write | no retry storm, alert, tx stays non-terminal | FM-18, INV-07 |
| TX-38 | (c) session lost after a death or timeout was accepted in memory, before its write landed; and crash after that write landed, before confirmation | first case: run record non-terminal, escrow pending, no op record, death not replayed, the later deadline/timeout abort applies the shared loss function once; second case: run terminal, one op record, no second loss | FM-09, FM-10, FM-11, FM-17, INV-04 |

### 7.1 T03 status and mapping

[code] T03 model, by reading the files named here; the tests were run with Lune only (`lune run tests/run.luau`), no Studio, no DataStore, no fault-injection harness. Nothing is wired: no file under `src/` other than the module itself names `TransactionCore` (guard test). BB-032 stays `target`; nothing here is claimed current, and SC-01/SC-07 stay open.

- [code] Pure core (the section 6.1 "one module in `src/shared/Eldoria`"): `src/shared/Eldoria/TransactionCore.luau`. Contents: txId generate/parse/validate (section 3.4, 31 characters), config with the section 8.3 defaults (all still [open]), canonical terms encoding and one swappable hash function (`config.hash`; default is two 32-bit FNV-1a lanes, 16 hex characters, still [open] per section 8.3), op keys (at most 49 characters), the section 4.2 table as data (`TRANSITIONS`, 7 states x 13 events = 91 cells) with `lookup`/`step`, the `Tx` section lists of section 5.2 (pending never evicts, `applied-full` counts pending entries, receipt list fails closed), the stale/skew rule for NEW ids only, resolution exempt and removing the pending entry in the same returned value, the deadline cap, kind (a) `applyAtomic` and kind (b) `applyReceipt`.
- [code] Kinds (c) and (d) exist ONLY as a test fixture: `tests/shared/TransactionSpecFixtures.luau` (header "spec conformance fixture, NOT production code, never import from src/"; a guard test checks that no `src/` file names it). It models the run payout/death/timeout/cancelled deploy on top of the core (one txId per run, escrow = pending entry, first terminal wins, payout never aborted, death without run effect before #3 per Q11, loss function a stub marked [open]) and the commit-point transform (separate store keyed by txId, create-if-absent ABORTED, first terminal decision wins, IN_DOUBT resolved only by reading the record).
- [proposal] Decisions taken in T03 that the sections above leave open, for owner review: a `sink = { authority, amounts }` block next to `mint` so single-profile debits (for example an upgrade cost) satisfy the section 4.4 sum; `kind` stored in PendingEntry (section 5.2 needs it for the AppliedOp); `reserve` (escrow amounts) allowed only for role `escrow`; a state a kind never uses (section 4.1) is refused `state-not-used-by-kind`; a (c) terminal write cell is returned as COMMITTING plus the accepted terminal, E4/E6 then give COMMITTED for the payout and ABORTED otherwise (section 4.2 preamble); reject reasons the table only describes are named `no-decision-issued` (PREPARED E5), `write-in-flight` (COMMITTING E7), `no-new-decision` (IN_DOUBT E3), `needs-read-result` (IN_DOUBT E8 for (d) without an abort-transform result), `cancel-after-start-open` (PREPARED E9 for (c)), `invariant-breach` (COMPENSATING/ABORTED E6); receipts older than the retention window are compacted in the same step that adds a new one. Also: `settlePending` applies `returned` and `credit` amounts supplied by the caller and checks only the terms hash identity, not that the amounts equal the deltas bound by the terms (spec 4.4 step 1). [open] Owner decision 2026-12-21: the binding of settle amounts to the terms stays open until #3 decides the loss and lot model (no change to the terms schema before that; settlePending remains for the test-only kind (c) fixture, and the kind-neutral paths a, b, d derive amounts from the terms in resolvePending); the (c) fixture uses this path for payout lots and loss debits, so T03 does not prove that amounts cannot be inflated.

Mapping (case names in `tests/shared/TransactionCoreCases.luau` start with the TX id):

| TX | Test case (name prefix) | Exercised through | Tag |
| --- | --- | --- | --- |
| TX-01 | `TX-01 [spec 4.4] ...` (25 seeds x 160 random steps) | core | [code] |
| TX-02 | `TX-02 [spec 4.3] ...` | core | [code] |
| TX-03 | `TX-03 [spec 3.5, 4.4] ...` | core | [code] |
| TX-04 | `TX-04 [spec 3.6 (c) step 2] ...` | fixture (c) on core | [code] |
| TX-05 | `TX-05 [spec 4.2] ...` (91 cells, the 8 `invalid-transition` cells, every kind/fact branch, terminal absorption) | core | [code] |
| TX-06 | `TX-06 [spec 3.4] ...` | core; (d) late commit and (c) race through the fixture | [code] |
| TX-07 | `TX-07 [spec 3.4, 5.5, 6.3] ...` | core; (d) record through the fixture | [code] |
| TX-08 | `TX-08 [spec 5.2] ...` | core | [code] |
| TX-09 | `TX-09 [spec 3.5] ...` | core; (d) commit transform through the fixture | [code] |
| TX-10 | `TX-10 [spec 4.3, 5.3] ...` | fixture (d) | [code] |
| TX-11 | `TX-11 [spec 5.3] ...` | fixture (d) transforms and core functions | [code] |
| TX-12 | `TX-12 [spec 3.6 (c) steps 10-11] ...` | REAL `src/server/ExpeditionRun.luau` with an injected grantor built on the fixture | [code] |
| TX-13 | `TX-13 [spec 3.6 (b)] ...` | REAL `src/server/ReceiptLedger.luau` with a thin test store over `applyReceipt`, fake save and uncached read | [code] |
| TX-14 | `TX-14 [spec 4.5] ...` | core | [code] |
| TX-15 | `TX-15 [spec 3.6 (a) step 4, 6.5] ...` | core | [code] |
| TX-16 | `TX-16 [spec 3.5] ...` | core | [code] |
| TX-29 | `TX-29 [spec 5.2] ...` | core | [code] |
| TX-30 | `TX-30 [spec 3.6 (b) step 3, 5.2] ...` | REAL ReceiptLedger with the thin test store | [code] |
| TX-31 .. TX-37 | `TX-31` .. `TX-37` | fixture (c) on core; TX-37 also the core `applied-full` rule | [code] |
| (property) | `TX-property [spec 3.4, 4.2, 4.4, 5.2] ...` (40 seeds x 220 steps): no double apply, never-evict, identical replay, stale NEW id, IN_DOUBT left only by a read, terminal states absorb | core | [code] |
| (guards) | `TX-guard ...` (txId 31 characters, op key at most 49, config defaults, canonical order-insensitivity and hash determinism/collision sample, no engine globals or yields in the core, fixture not named under `src/`) | core source text | [code] |

[code] Mutation check (manual, not in CI): ten deliberate breaks of the core were each caught by at least one case above and the file was restored: evict instead of `pending-full`, skipped kind (a) replay lookup, pending entry not removed on settle, stale NEW id accepted, a wrong table cell, IN_DOUBT left without a read, `applied-full` ignoring pending entries, receipt limit not enforced, a non-absorbing terminal state, resolution age-checked.

Gaps against the real modules (not duplicated in tests):

- [code] ReceiptLedger has no store; durable confirmation (save plus uncached read) and the dedupe live in the thin test store over `applyReceipt`. ReceiptLedger's contract has no "full" outcome, so `receipt-list-full` reaches it as `unknown` and is answered `NotProcessedYet` by its existing mapping (ReceiptLedger.luau:74-77).
- [code] ExpeditionRun has no profile, no run txId, no escrow and no persistence (ExpeditionRun.luau:38); TX-12 checks its grantor mapping against the fixture model only. Its `markDead` stays in-memory and is not connected to the fixture's death write.
- [code] Settlement and ItemRules still use count-evicting ledgers (section 2); TX-07/TX-15 are proven on the core, not on them (section 8.1 adoption not done).

DEFERRED (not implemented by T03):

| Item | Reason | Tag |
| --- | --- | --- |
| TX-17 .. TX-28 | T06: fault injection with a fresh process after each fault and a fake store/messaging harness | [proposal] |
| TX-38 | T06: needs a restart after a death/timeout accepted in memory and after its write landed; the fixture models session loss in-process only | [proposal] |
| Durable adapter, uncached read, epoch read, `Tx` section in the profile | T04, partial: unwired journal and unwired session port with an uncached read, Lune only (section 7.3); wiring and Studio evidence still open | [proposal] |
| Reconciler, retry/backoff, stuck-tx reporting | T05; pure planner prepared, wiring and executor still open (section 7.2) | [proposal] |
| Kind (c) and (d) in `src/` | after #3 (Q14) and a follow-up spec for (d) (section 3.7) | [proposal] |
| Hash algorithm, H, S, M, limits, retention | owner decisions (section 8.3); defaults only | [open] |

### 7.2 T05 preparation status

[code] Date 2026-12-21, branch `feat/12-reconciler-prep`. Pure and unwired, Lune only: no Studio, no DataStore, no ProfileStore, no fault injection with a fresh process. BB-032 stays `target`; SC-01/SC-07 stay open; saves stay OFF. Every item below is a finding for owner review.

**Hardening of the core** (the only behaviour changes; all [proposal]):

- H1 [proposal] `applyAtomic` and `reserve` (admission) drop applied records older than H + 2S (same rule as `compact` and as the receipt pruning of `applyReceipt`) before they count `applied-full`, in the same returned value. Without it the applied list grew without bound whenever nobody called `compact`. Invariant now: `#applied + #pending <= appliedLimit` after every write. A pruned op key: a NEW request with its txId is `stale-tx` on `applyAtomic`/`reserve` (they call `checkFresh` first); `settlePending`/`resolvePending` never age-check and answer `no-pending-entry` once the entry and the record are gone, applying nothing. The reconciler takes no ack and no outcome from `no-pending-entry`; its decisions come only from the commit-point record and the profile read (section 6.3).
- H2 [proposal] `makeConfig` refuses values above hard ceilings: `maxDeltaLines` <= 16, `maxTermsChars` <= 2,048, `maxDepth` <= 4, `maxPurchaseKeyLength` <= 128, `pendingLimit` <= 16, `appliedLimit` <= 1,024, `receiptLimit` <= 256 (`invalid-config`, named `key`). Only `nil` (defaults) or a config made by `makeConfig` (weak registry) is accepted; any other table is `invalid-config` everywhere, and `retentionSeconds`/`deadlineCap`/`youngAppliedCount` return nil for it. The terms hash must be a string of 1..64 characters (`invalid-hash`); a throwing hash is caught (`hash-failed`). New export `isConfig`.
- H3 [code] Config-independent ceilings `STRUCT_MAX_APPLIED` 1,024, `STRUCT_MAX_PENDING` 16, `STRUCT_MAX_RECEIPTS` 256, derived from the value limit and the worst-case record sizes of section 5.2 (arithmetic in the module header and section 5.2; the JSON encoding of worst-case records was measured with Lune's encoder, Roblox's encoder was not run).

**checkSection** [code] `checkSection(section, nowSeconds?, config?)`: one deep validator of a persisted `Tx` section that never throws (defensive `pcall`, reason `internal-error`, never reached in 3,000 fuzzed inputs). Shapes from the core's own writers: exact field sets, dense lists 1..n under the STRUCT_MAX ceilings, enums (AppliedOp kind `a`/`c`/`d`; PendingEntry kind `c`/`d`, the five roles, state `PREPARED`), exact integers, txId/opKey format, termsHash 1..64, reserved map <= 16 lines of 1..1e9, unique txIds/opKeys/purchaseKeys, `#applied + #pending` <= 1,024, no pending txId with an applied `<txId>:` record; with a clock, nothing newer than now + S. Tables with a metatable are refused.

**Reconciler** [code] `src/shared/Eldoria/TransactionReconciler.luau`: a pure PLAN generator (`plan(core, input, state)`), the core injected, nothing in `src/` requires it. Rules as in its header: checkSection first on every section; invalid, failed, non-fresh or ambiguous reads give UNKNOWN or mark-stuck, never not-recorded, release, abort or apply; actions `apply-entry` (resolvePending), `release-entry` (settlePending full release), `abort-entry` (commit-point abort transform, after the deadline only), `re-save-and-read`, `schedule-read-retry`, `mark-stuck`, `stop-retrying`; no drop-as-terminal; kind (c) after the deadline is mark-stuck ([open] #3) unless the deploy was cancelled before the run started (full release); an accepted (c) terminal is never aborted. Retry: exponential backoff with jitter from the injected rng, monotonic and capped; attempt budget per key, work budget per pass, bounded reports with an overflow count; failure classes `retryable`/`outage`/`budget-exhausted` retry (the last two reported every pass), `non-retryable`/`shutdown` stop (INV-06/07/08, FM-02/04/07/18; mapping details and all defaults [open]); stuck by entry age from the txId creation time; retry state in memory, reset each session.

Mapping (tests in `tests/shared/TransactionReconcilerCases.luau` and `TransactionCoreHardeningCases.luau`; all PLAN-LEVEL):

| TX | Status | Tag |
| --- | --- | --- |
| TX-18 | plan-level: IN_DOUBT resolved only by a fresh read, landed/lost write, one effect (kinds a, b) | [code] |
| TX-19 | plan-level: throttle on profile and commit-point reads, bounded monotonic capped backoff, then stuck | [code] |
| TX-20 | plan-level: budget exhausted reported every pass, retried | [code] |
| TX-21 | plan-level: shutdown stops retrying; next session resolves from a fresh read | [code] |
| TX-23 | plan-level: a non-fresh read never decides; uncached-read proof deferred to T04 | [code]; gap [proposal] |
| TX-26 | plan-level: commit-point read fails, entry IN_DOUBT, reserved frozen, nothing applied | [code] |
| TX-27 | plan-level with the fixture transform: create-if-absent ABORTED, late commit fails, release | [code] |
| TX-28 | plan-level: non-retryable stops once, alert once, tx non-terminal | [code] |
| TX-17 | DEFERRED (fresh process, T06); an in-process model property (`TX-17-model`, 30 seeds: crash/restart as re-plan from the persisted value, faults, stale/corrupt reads) converges to one terminal result per tx with conservation | [proposal] |
| TX-22 | DEFERRED (session fencing in ProfileStore, T04); plan-level part: a stale epoch plans no write | [proposal] |
| TX-24, TX-25 | DEFERRED (`MessageAsync`, real ProfileStore, T04/T06) | [proposal] |
| TX-38 | DEFERRED (restart, T06) | [proposal] |

Existing tests changed by H1/H2: none (731 baseline cases pass unchanged). [code] Mutation check (manual, not in CI): eleven breaks were each caught and the sources restored byte-identical (sha256): no H1 prune, no hash length check, sparse lists accepted, pending-with-applied accepted, duplicate opKey accepted, planner trusting a section that failed checkSection, planner trusting a non-fresh read, apply on a non-COMMITTED read, drop-as-terminal (settle without op record), abort/cancel before the deadline, (c) release without a cancelled deploy.

Findings and divergences (not resolved here, owner review):

- [proposal] PendingEntry has no `participantKey`, so a participant cannot form its own op key from the entry alone; the planner takes it from the commit-point read (fixture level) or the (c) session descriptor. Proposal: store `participantKey` in the entry (schema change, needs a migration).
- [proposal] `reserve` refuses a txId only when `<txId>:<participantKey>:` is already applied; `checkSection` refuses any pending txId with any applied `<txId>:` record. A profile that reserves the same txId under a second participant key produces a section that `checkSection` refuses (fail closed, test `checkSection ... finding`). Proposal: align `reserve` to the txId prefix. Similarly `applyAtomic` does not look at pending entries; txIds are random, so this needs a txId reuse across kinds.
- [proposal] Section 5.2 allowed a persisted `IN_DOUBT` pending state; no writer produces it and `checkSection` refuses it. The reconciler keeps IN_DOUBT in memory.
- [open] A (d) commit-point record created before any prepare landed has no pending entry anywhere, so no participant reconciler aborts it; it stays `PREPARED` (nothing is reserved). Owner of that cleanup: coordinator or live-ops.
- [proposal] Commit-point lookups are not required to be fresh: COMMITTED and ABORTED are terminal and the abort transform refuses a committed record, so a cached terminal state cannot mislead.
- [code] `deadlineCap` now returns nil for a non-integer creation time (part of the H2 config hardening).

Remaining gaps: the `fresh` flag of a read is self-reported by the injected read; the real T04 port must prove an uncached read (FM-20). No executor, no wiring, no complete T04 adapter (only the unwired journal of section 7.3 on an injected port), no real store, no ProfileStore session fencing, no restart with a fresh process.

### 7.3 T04 status (partial)

[code] Date 2026-12-22, branch `feat/12-journal`. `src/server/TransactionJournal.luau` is the session-bound logic of the section 6.1 durable adapter for one held session, with core, config, clock and profile port injected. It is UNWIRED: nothing under `src/` names it (guard test), saves stay OFF. Evidence is Lune only, against a fake store that imitates the session fence and a save that lands later, and, for the port below, against the vendored store module under a fake DataStore. T04 stays open, BB-032 stays `target`, SC-01/SC-07 stay open.

- [code] `bind` requires Ready, `canSave` and an active session, captures the epoch and is the only place that creates an absent `Tx` section; it is one-shot per journal and per captured epoch. A malformed section is rejected. During operation an absent or invalid live section rejects.
- [code] Operations: `applyAtomic` (kind (a)) and `applyReceipt` (kind (b)). Each does the uncached pre-decision read of section 4.5, then one synchronous step: re-check of gate, session, epoch and fence latch, comparison of the stored data with live, core on deep copies, gate and identity re-check, swap of section and value together, save request. `accepted` is local acceptance only. A fence (owner or load count differs, session inactive, epoch moved) latches for the life of the journal.
- [code] `confirm` answers `confirmed` only from an uncached read of the held session with a valid section that holds the key. A failed read is `unknown`. `not-yet` saves the unchanged held state again (E7), never re-applies.
- [code] `applyReceipt` returns the ReceiptLedger store strings; a first delivery is normally `unknown` and the platform redelivery becomes `duplicate`. `readForReconcile` supplies the `read` input of section 7.2.
- [proposal] Addition for owner review: before every new write and every repeated save the uncached stored data is compared with live. `live-behind-store` when the requested key is stored but not live (whatever its age), when the stored `Value.revision` is higher than the live one, or when a stored applied, pending or receipt record that survives `compact` is missing in live (a stored pending entry also counts as present when live has an op record `<txId>:...`). An absent stored section passes, an absent stored `Value` sets no revision bound; an invalid stored section, a malformed stored `Value` or an error in the comparison rejects. The fence is not latched. Limits, both fail closed: a server clock that runs backwards, or a settled pending entry whose op record is pruned before any save lands, can reject until a save lands.
- [proposal] Addition for owner review: if the injected `config.hash` or clock yields and the live data table, section, value or value revision changed meanwhile, the operation is rejected `concurrent-change` and swaps nothing.
- [proposal] Addition for owner review: the confirmation inside a first `applyReceipt` does not request a second save.

Tests: `tests/shared/TransactionJournalCases.luau` (`TJ-...`). TX-22 and TX-23 are covered at FAKE LEVEL only there.

Session port (date 2026-12-29, branch `feat/12-profilestore-port`):

- [code] `src/server/JournalProfilePort.luau` implements the journal's port for one held session of the adopted store module, with profile, record read, load gate answers, closing and critical state injected. It is UNWIRED (guard test), nothing calls `ProfileStore.Start()` in `src/`, saves stay OFF.
- [code] `ProfileStore:ReadRecordAsync` (ADR 0019 patches 2 and 3) is the uncached read: one attempt, `UseCache = false`, queued behind the saves of the key on this server. The queued part runs on its own thread, so a cancelled caller cannot block later saves of the key. `ownerMatches` compares `MetaData.ActiveSession` with the held PlaceId and JobId; `sessionLoadCount` is the stored one.
- [code] A failed read is classed `shutdown` (closing, 401, 402), `budget-exhausted` (301 to 306), `non-retryable` (1xx, 403, empty key, corrupt record) or `retryable` (502 and unknown); the critical state turns `retryable` into `outage`. No failure fences. The code is read from the start of the error text; the real Roblox error text is UNVERIFIED.
- [code] `requestSave` raises unless `canSave`, not closing, the session is active and the data is a table.
- [code] Lune-only evidence: `tests/shared/JournalProfilePortCases.luau` (`JPP ...`) runs the vendored module in items mode with the real journal, core, ledger and reconciler under a fake DataStore (read cache, `UpdateAsync`, deep copies), a fake scheduler and clock, and two server loads. It covers the session fence after a steal and after a rejoin, lost and unanswered writes, the failure classes, a cancelled or foreign-resumed reader and the mock mode. Nothing was run in Studio.
- [open] Mock mode (the `.Mock` table, or no DataStore API access) requires `canSave` false. The read then answers from server memory, so `confirm` would otherwise report durability that does not exist. The port does not detect mock mode itself; the wiring has to ensure it.
- [open] The port cannot keep saves off. A started store module auto-saves and releases profiles without asking `canSave`; only not calling `Start()` keeps saves off.

Gaps (all open):

- [open] The port and the uncached read are Lune only: that Roblox honours `UseCache = false`, the queue order under real `task` scheduling and the error texts have no Studio evidence.
- [code] The store module runs a mandatory, injected pre-save guard on every save, autosave, release, shutdown and `SetAsync` (ADR 0019 patch 4). A refused save stores no data, so `confirm` never reports it as durable (`tests/shared/JournalProfilePortCases.luau`, `tests/shared/ProfileStoreSaveGuardCases.luau`, Lune only). The port is not told about a refusal.
- [open] Nothing is wired, so nothing injects `checkSave` as that guard yet.
- [proposal] A refused release drops the changes made since the last landed save; an acceptance that the journal had not confirmed is lost with them.
- [open] No save-completion trigger: nobody calls `confirm` again by itself after a save landed; kind (a) needs a caller or the T05 executor.
- [open] ADR 0019 decision 4 and its write-guard tests must be changed before a real port can be wired (section 8.2).
- [code] Optional items mode (ADR 0027, section 3.6 (a) step 3), still UNWIRED: with an injected `items = { counts, apply }` adapter the journal derives `Value` from the envelope's `Items` record, takes a `batch` in `applyAtomic` and `applyReceipt`, accepts it only when the resulting counts and revision equal the core's, and swaps `Items` and `Tx` together. A replay returns before the batch is looked at. Every apply, confirm re-save and bind rejects an absent `Tx`, a `Value`, a malformed record and pending reservations; applies and `confirm` reject stored data with only one of `Tx` and `Items`; a higher stored `Items.revision` is `live-behind-store`. Tests: `tests/shared/TransactionJournalItemsCases.luau` (`TJ-items ...`), real core and ledger against the fake store. When the stored section is structurally valid (`checkSection` without a clock), `readForReconcile` also fails closed on a `Value`, a missing or malformed stored record and pending reservations: it answers a `non-retryable` failure without a section. It passes an invalid or absent section on unchanged, so the reconciler refuses it (`invalid-section`); the clock check stays with the reconciler.
- [open] Items mode has no real port and no live `LedgerStore` behind it: the running game's records are not synced with a profile. `reserve` is not supported (kind (c) must mark the matching ledger entries, and marked entries do not count; ADR 0027, owner decision 2026-12-25). Weapon attributes are not carried into `Items`. The mode without `items`, which reads and swaps a stored `Value`, is still there and has to be removed.
- [open] Request budget (INV-08, FM-02): one read per operation, one more per confirmation or replay, one save per acceptance and per `not-yet`; nothing is limited or coalesced here.
- [open] Size check before a save (FM-18, section 5.2): exists as an unwired function (section 7.4). The store guard can run it; the journal does not call it before it accepts an operation.
- [open] A stored profile without a `Tx` section is passed to the reconciler as a missing section, which it treats as undecided; before the first landed save only `confirm` re-saves.
- [open] No Studio evidence and no fresh-process fault injection (T06).
- [proposal] `reserve`, `settlePending` and `resolvePending` are not exposed; deferred to #3.
- Limit found at acceptance: an in-place edit of live data during a yield that does not raise `Value.revision` is not detected; wiring must require a non-yielding `hash` and `clock`. With no stored `Tx` the revision check is skipped, so an older live `Value` would be accepted; settle this before wiring.

### 7.4 Profile envelope status (partial)

[code] Date 2026-12-25. `src/server/ProfileEnvelope.luau` is the pure, versioned player profile that a session would hold. It is UNWIRED (guard test), makes no store call, and saves stay OFF. T04 stays open, BB-032 stays `target`. Evidence is Lune only (`tests/shared/ProfileEnvelopeCases.luau`).

- [code] Shape: `SchemaVersion = 1`, the v1 fields except `Inventory` and `EquippedTools` unchanged at the top level (unknown ones too), `Items` (the item ledger record of ADR 0027, the only item authority), `camp` (the camp record, without items) and `Tx` (section 5.2). The schema version stays 1, because no envelope was ever written.
- [code] A second item authority is refused: a top-level `Inventory`, `EquippedTools` or `Value`, or an instance in `camp.stash`. `Value` is derived from `Items` (counts and revision) and never stored.
- [code] A load checks only the structure of `Items`. An unknown item, a stack above the catalog size, a full container or a missing position does not refuse it.
- [code] `importLegacy` turns a stored v1 record into a profile: a `settlement` section is moved into `camp` with the existing lossless migration, its stash instances go on into `Items`, an absent one gives an empty camp, `Tx` starts empty (section 5.5). `create` is for a new player only.
- [code] Import of the items: `Inventory` counts become carried stacks of at most the catalog stack size, `secured = true`, without a position; zero counts are skipped; an unknown item keeps its count in one stack. Stash instances keep id, quantity and `secured`. The result is compared with the old totals before it is returned.
- [code] Limits of the import: when the stacks do not fit the 1024 entries, the items with the most stacks keep their remainder in one oversized stack, which can be used up but not grow. The record is then full: a new entry needs a free one first. Refused are more than 1,000,000,000 units of an item, a count that is not an integer of at least 0, an id that is not 1 to 64 printable ASCII characters, a stash instance with an unknown field (for example wear), and more kinds of items plus stash instances than entries.
- [code] `EquippedTools` adds no unit, not even for a tool that `Inventory` does not count, and no slot is guessed: a worn tool arrives as carried. The list itself is not kept in the profile. The starter-kit clamp of `InventorySchema` is not applied, so tool counts inflated by the old starter kit arrive in full.
- [code] New ids come from an injected source and never equal a stash id. A failing id source or catalog refuses the import with `quarantine = false`.
- [code] The purchased hideout is the optional `camp.hideout` (stage, revision, ledger), checked by the injected `Hideout` module. Absent means nothing was bought. A malformed state or a `stash.capacity` that does not fit the stage is `invalid-camp`. A v1 record has no hideout. Nothing copies the live session state into a profile yet.
- [code] Refused and left unchanged, never reset or repaired: another or missing version, a malformed v1 field, a missing or invalid `camp` or `Tx`, and data JSON cannot hold unchanged. A `settlement` section next to `camp` is quarantined, never merged. "Quarantine" is only the returned flag here; no backup is written.
- [code] `checkSave` repeats the check and measures the size with an injected encoder. An encoder failure refuses the save.
- [proposal] Size limit 3,670,016 bytes: the store limit of 4,194,304 characters minus one eighth for what the store module wraps around the profile. The reserve is not measured.

Not done (all open):

- [open] The journal on `Items` exists only as an unwired optional mode (section 7.3). No runtime code constructs a journal with the item adapter; without it the journal binds on a profile, but its item and receipt operations are rejected, because there is no `Value`.
- [open] A real id source that never repeats an id, and a player notice or cleanup for oversized stacks and inflated starter tools.
- [open] The port, the uncached read and the pre-save guard of the store exist unwired and with Lune evidence only (section 7.3); `checkSave` has run as that guard in tests only. Still open:
  - the wiring passes `checkSave` as `check_save` to `ProfileStore.New`;
  - a new key is stored with the raw template, unchecked, so the wiring must install the profile of `envelope.create()` as the template (with ids that do not repeat);
  - a size check of the whole stored value (the guard sees `Data` only);
  - the backup of a refused or corrupt record (INV-05);
  - the release loop still retries forever on codes 103 to 105;
  - the cost of the guard on a large profile and its no-yield rule have no Studio evidence.
- [open] The import run itself: separate store, import marker, legacy key never written (FM-16, INV-09).
- [open] Fault matrix and fresh-process restart tests (T06), and tests in a disposable Studio place.
- [open] Wiring behind a flag that is off by default, with the ADR 0019 decision 4 guard change (section 8.2).

## 8. Mapping, gaps and owner decisions

### 8.1 Modules that must adopt this

| Module | Change needed (not done here) | Tag |
| --- | --- | --- |
| Settlement | Bind `opId` to the op key of section 3.4; replace count eviction (32) by age-based retention with refusal when full; keep replay-before-revision. | [proposal]; gap [code] |
| ItemRules | Same for `ops` (cap 16); compare terms hash on replay instead of `kind:id` only. | [proposal]; gap [code] |
| ExpeditionRun | `grantKey` stays `runId`; grantor implemented as a kind (c) tx; `unknown` maps to IN_DOUBT; one txId per run, created at deploy; a retry reuses the run txId and never answers `rejected` after local acceptance (section 3.6); run record persisted in the owner's profile; `markDead` and the deadline/timeout path call the one shared loss function; all only after #3 (Q14). | [proposal] |
| ReceiptLedger | `store.commit` implemented as kind (b) with the confirmation read. | [proposal] |
| Ground bags | Stay non-durable (ADR 0021); death drain is a world-actor transfer with documented loss on crash, until the owner decides otherwise; the bag is credited only after the profile debit is durably confirmed (section 4.5). [open] next to this rule: whether Hardcore-debited items drop at all is open (#3, section 3.6 step 8); a drop after a deadline/timeout abort may find no live server, and bags exist only for the session (ADR 0021). | [decided-by-ADR] ADR 0021; [proposal]; [open] |
| Port quest rewards | Reward guard moves into the profile as a kind (a) op per quest. | [proposal] |

[proposal] Slice 1b (SC-07) was the precondition of T04: a durable write path must not carry pre-load mutations into the store (DFM section 6, PLAYER-LOAD-GATE handoff). It was merged with PR #91, so it no longer blocks T04; its Studio behaviour is UNVERIFIED and SC-07 stays open. Every tx entry point must also check the gate's `canSave` (the journal of section 7.3 does).

### 8.2 ADR conflicts

- [proposal] Kinds (a)-(c) need no new ADR, but the ADR 0019 decision 4 guard (only ProfileStore.luau may name ProfileStore) must be adjusted when #12 wires the section 6.1 adapter, because the adapter requires ProfileStore.
- [proposal] Kind (d) only, when it is enabled: the separate commit-point store needs `UpdateAsync` outside `ProfileStore.luau`, which ADR 0019 decision 4 forbids today. Proposed ADR change (not made here): allow one audited, guard-pinned second site for the commit-point store, or implement it as an Eldoria patch inside ProfileStore.luau without changing session semantics (ADR 0019 decision 3).

### 8.3 Owner decisions (with recommended defaults)

| Decision | Recommended default | Tag |
| --- | --- | --- |
| Enable trade or marketplace now? | No; only after a follow-up spec and T03-T06 evidence | [open] |
| Retention horizon H for op records | 24 hours, configurable | [open] |
| Receipt retention | 30 days until platform redelivery behaviour is confirmed | [open] |
| Clock skew bound S | 120 seconds, configurable | [open] |
| Max participants per tx | 2 | [open] |
| Pending list limit | 8 per profile | [open] |
| Applied list limit | 512 per profile | [open] |
| Reservation deadlines | every deadline at most creation time + H - M; direct trade 120 s; run escrow derived from the run lifecycle within that cap (deploy refused if the run lifetime would exceed it); marketplace listing = listing expiry, at most the cap, or renewal defined by the follow-up spec | [open] |
| Deadline safety margin M | 1 hour, at least 2S, configurable | [open] |
| Rate limits | one non-terminal tx per kind per profile; 4 intents per second per player | [open] |
| Terms hash algorithm | pure-Luau function chosen in T03 | [open] |
| Kind (c) shared loss function, Hardcore drop target, timeout end state (`Dead` or `Expired`), cancel after run start | no default; decided by #3 (EXPEDITION-DESIGN Q4, Q9, Q15(a), Q16(a)); until then death has no run effect (Q11) | [open] |
| Hardcore loss evasion by disconnect or crash before the death save lands; lingering-body proposal | no default; #1/#3 | [open] |
