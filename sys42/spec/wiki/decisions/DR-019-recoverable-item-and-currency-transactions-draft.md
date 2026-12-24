---
id: "DR-019"
type: "decision-record"
title: "Recoverable item and currency transactions (T01 facts, T02 design draft)"
status: "draft"
created: "2026-12-21"
updated: "2026-12-21"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-008-trade-eligible-items]]","[[FR-009-buy-and-sell-items-across-servers]]","[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[BB-032-persistent-profile-and-transaction-boundary]]","[[EIF-002-roblox-datastoreservice]]","[[DR-017-profilestore-adopted-as-eldoria-code-unwired]]"]
tags: ["decision-record","persistence"]
aliases: ["ADR-0025"]
kind: "architecture"
drivers: ["[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
---

# ADR 0025: Recoverable item and currency transactions (T01 facts, T02 design draft)

**Status:** Proposed. Design draft. The design is not implemented and not wired into `src/`. T03 adds only a test-only, unwired Lune model of it under `tests/shared` (model-level evidence, not Studio, not the T06 crash test). Every guarantee below is a DESIGN GOAL, listed together with the evidence that is still missing.

## Context

Issue [#12](https://github.com/RobWin/eldoria/issues/12) asks for recoverable item and currency transactions before any trade, marketplace or purchase authority exists. This ADR covers its tasks T01 (what is known about the store) and T02 (design). T03 added a test-only model of the design; T03 to T07 stay open and no checkbox is ticked.

Mapping: FR-112 (implement recoverable item and currency transactions), FR-008 (trade eligible items), FR-009 (buy and sell items across servers); QR-001 (conserve items and gold), QR-002 (recover interrupted transactions), QR-005 (reject unauthorized mutations); building block BB-032 (persistent profile and transaction boundary, stays `target`); external interface EIF-002 (DataStoreService); review findings SC-01, SC-02, SC-07 in [SURVIVORCORE-ARCHITECTURE-REVIEW.md](../evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md) (stay OPEN).

Relations:

- [ADR 0010](0010-keep-transient-simulation-separate-from-durable-player-state.md): active memory state is separate from the durable profile; this ADR adds a durable transaction journal on the durable side only.
- [ADR 0017](0017-survivorcore-adopted-as-eldoria-code.md): extend the existing authority through its port; no second inventory authority.
- [ADR 0018](0018-monetization-policy.md) and `src/server/ReceiptLedger.luau`: the store contract `store.commit(receipt, grant) -> "committed" | "duplicate" | "unknown"` is the ONLY commit contract. This ADR does not define a second one; the transaction journal must be a store that satisfies it.
- [ADR 0019](0019-profilestore-adopted-as-eldoria-code.md): ProfileStore is selected, unwired, session-locking semantics frozen. Decision point 6 there (transactions, idempotency, fencing evidence for multi-profile changes, crash-at-each-transition tests, throttling, schema migration, offline recovery) is NOT claimed as met by this ADR. Lyra stays a documented alternative; the store decision is not re-opened.
- Open PR [#76](https://github.com/RobWin/eldoria/pull/76) (PlayerLoadGate, BB-062, SC-07, slice 1a of #12, read-only): provides the per-player Loading/Ready/Failed gate (`EldoriaLoadState`, `EldoriaCanSave`). This ADR references that gate and does not redefine it. A transaction may only touch a participant whose gate state is Ready. #76 is not merged at the time of writing; its names may change.
- `src/shared/Eldoria/Settlement.luau`: its `opId` plus `expectedRevision` pattern is reused as a pattern only (see T02). Its 32-entry ledger is not adopted.

Reuse decision (docs/REUSE-STRATEGY.md): native DataStoreService (`UpdateAsync`) plus ProfileStore session ownership are the base. No new store or framework is added.

## T01: what is known

### Sourced facts

Fetched 2026-12-21 with `curl` from create.roblox.com (page HTML, text extracted by hand, not through the browser UI). Re-check before coding.

| Fact | Source |
| --- | --- |
| `UpdateAsync` takes a key and a callback that receives the current value and returns the new value; returning `nil` cancels the write. The callback must not yield. | https://create.roblox.com/docs/cloud-services/data-stores |
| `UpdateAsync` reads the current value from whichever server last updated the key, and is the documented safer choice for multi-server attempts; `SetAsync` may cause inconsistency when two servers set the same key at once. | https://create.roblox.com/docs/cloud-services/data-stores and https://create.roblox.com/docs/reference/engine/classes/GlobalDataStore |
| If the key changes between retrieval and write, `UpdateAsync` calls the callback again with the new value, discarding the previous result, as many times as needed. So the callback must be pure and repeatable. | https://create.roblox.com/docs/reference/engine/classes/GlobalDataStore |
| Standard data store budgets per minute: read and write `60 + numPlayers x 40` each; `UpdateAsync` counts against both. Exceeding limits is throttled into queues; throttling shows up as `DatastoreThrottled` or `KeyThrottled`. Game server and Open Cloud share the budget. | https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits |
| Value size limit is 4,194,304 characters per key (serialized); key, data store name and scope are limited to 50 characters. | https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits |
| Calls can fail and must be wrapped in `pcall`. | https://create.roblox.com/docs/cloud-services/data-stores |

UNVERIFIED (no official statement found in the fetched pages; treat as "no guarantee"):

- That there is NO atomicity across keys (no multi-key transaction API was found; this is an absence in the pages read, not a quoted statement).
- Whether a failed or timed-out `UpdateAsync` may still have been applied (the "unknown" outcome); this ADR assumes it can.
- Behaviour on server crash between two writes to two keys (follows from the first point).
- UNVERIFIED: that a participant's update callback cannot read another key and cannot yield. The yield rule is in the page cited above; "cannot read another key" is NOT stated in any page fetched for this ADR (no official create.roblox.com page was fetched for it). The design therefore does NOT assume that a write on one participant's key can see another key: every order the design needs between a reserve and a decision is enforced on the SAME key (a tombstone and an expiry check inside the participant's own write) or by a separate read followed by a separate write.
- Session locking is not a Roblox feature in these pages; it is a ProfileStore mechanism (below).

### What ProfileStore provides (read from `src/server/ProfileStore.luau`, not modified)

- Session lock stored in the profile's metadata (`ActiveSession` = PlaceId, JobId and `unique_session_id`, plus `SessionLoadCount`). A second server waits, then steals the session after `SESSION_STEAL` (40 s), or sooner when the holder looks dead (`ASSUME_DEAD`, 630 s without updates). `Steal = true` overrides.
- Each save runs inside `UpdateAsync` and only edits the profile if `ActiveSession` matches this server AND `SessionLoadCount` equals the loaded index; otherwise the session is treated as lost. This is the fencing behaviour per profile (per key).
- Released-profile saves repeat with backoff until they succeed.

Still unproven (see ADR 0019 point 6 and 7): the semantics are frozen but only Lune tests with fakes exist. No Studio run, no fault injection, no behaviour test of a stolen session during a multi-profile change, no throttling test. ProfileStore guards one key. It gives no atomicity or ordering between two profiles.

### Missing evidence (T01 gaps)

- Fault matrix (crash, timeout, throttle, session steal, duplicate delivery at each step) executed against a store: not run.
- #39 test harness for faulted stores: not available.
- Studio runs of ProfileStore's own Mock tests and of any transaction path: not run.
- Official statement or experiment on multi-key atomicity and on the outcome of a timed-out write: missing.

## Decision (Proposed)

Adopt the following design as the target for T03 to T07. Each item is a proposal for review. None is implemented in `src/`.

### Why escrow (not "apply every delta at reserve time")

An earlier draft applied every participant's delta (debits and credits) inside its reserve write. A receiver could then spend a credit while the transaction was still `reserved`; a later refusal could not undo it (item gone, gold insufficient), conservation broke and items duplicated (an A/B swap ended with two shields and the sword lost). The design below removes that class: value that has not been decided is never spendable by the receiver, and a debit is never lost, because it sits in escrow until the decision is durable.

### Participants and journal placement (proposal)

A transaction touches 1 to N participants (a player profile, a settlement section, a marketplace record). Because there is no known cross-key atomicity, no single write can change two participants.

Proposal A (preferred for review): one journal entry per participant, stored inside that participant's own profile record (same key, so same `UpdateAsync` and same session fence), plus one coordinator record and one decision key per transaction.

- Participant entry: `entries[txId] = { termsHash, termsVersion, expiresAt, out = { amounts, itemIds, state }, in = { amounts, itemIds, state } }` (the entry carries what the participant needs to reconcile it by itself) with debit side states `escrowed | consumed | returned` and credit side states `held | credited | released`. A participant tombstone set `tombstones[txId]` lives in the same record.
- Reserve writes the whole entry in ONE `UpdateAsync` on that key (same shape as the ReceiptLedger "receipt and grant durable together" rule). See escrow semantics below.
- Coordinator record: `{ txId, termsHash, termsVersion, participants, state, updatedAt }` (progress marks and state), plus ONE decision key per txId (below). The coordinator records its intent to reserve a participant BEFORE it sends the reserve, so a possibly applied reserve is always returned after an abort.
- Trade-offs: no new store and uses the existing fence; but it grows the profile (4 MiB per key shared with everything else), needs pruning, and the coordinator and decision keys are a second authority that must not conflict with the profile owner.

Proposal B: coordinator record only, participant state derived from it. Fewer writes, but a participant is then not self-describing, and an offline or lost coordinator blocks recovery. Not preferred.

Proposal C: a single DataStore key per transaction holding all participant deltas, applied later by each owner. Gives one atomic decision point but still needs per-participant apply with idempotency. Kept as an alternative.

Pruning of finished entries and tombstones is mandatory in A and is the main open risk (see below).

### Identity and immutable terms

- `txId`: opaque string unique per intended operation, created by the server when the transaction is proposed (not by a client). Never reused. Scope is global, not per player (Settlement leaves scoping to the caller; here the journal owns it).
- Terms (what moves, from whom, to whom, amounts, item identities, and `expiresAt`) are immutable once proposed. `expiresAt` is MANDATORY: terms without a finite `expiresAt` are rejected (`invalid-terms`). A transaction that can wait forever would keep escrow without an owner. `termsHash` is a hash of a canonical encoding and `termsVersion` an integer. EVERY later step (reserve, decision, settle, return, entry resolution, state transition) must carry both; a missing value is rejected as `terms-binding-missing`, a different one as `terms-mismatch`. The hash function and canonical encoding are not chosen yet.
- Durable item identities are owned-item identities, not definition IDs and not Instances (see GAME-ARCHITECTURE-PATTERNS.md).

### Escrow semantics (proposal)

- Reserve of a DEBITING participant: its gold and items move into the escrow side of its own entry together with the entry marker, in ONE durable write. The value is no longer spendable and is not lost.
- Reserve of a CREDITING participant: the write only records a HELD credit. It changes NO spendable value, so the receiver cannot spend it. The write also HOLDS the capacity the credit will need (ADR 0022 grid footprints and capacity, SC-02). If the capacity cannot be held, the reserve is refused up front and nothing is held. Owner decision, recommended default: hold capacity at reserve; the alternative (an overflow bag that accepts credits that do not fit) is listed in the open questions. Slots of the escrowed debit and of the held credit of the SAME entry may be shared, because settle and return are single writes (so two full inventories can still swap).
- A participant may debit and credit in the same transaction (swap); both sides live in one entry and settle or return together in one write.
- Decision: ONE decision key per txId with compare-and-set whose value is `commit` or `abort`; the first writer wins. The decision write is the point of no return. When the decision write returns `duplicate`, the coordinator READS the recorded decision durably and follows it; it never assumes its own value. A failed read changes nothing and is retried.
- After a durable `commit`: each entry is SETTLED by an idempotent write per entry (`escrowed -> consumed`, `held -> credited`). Settle writes are retried until success with bounded retry and backoff, reported as stuck when exhausted, and NEVER compensated. After `commit` compensation is impossible.
- After a durable `abort` (and only then) the coordinator writes a TOMBSTONE for the txId to EVERY participant named in the terms, not only to those that were tried: also to one that refused, timed out or never answered. Each tombstone write is ONE write on that participant's own key and also RETURNS any escrow or held entry it finds for that txId (`escrowed -> returned`, `held -> released`), so a reserve that landed late is returned by the same write that blocks the next one. A tombstone for a participant that never reserved writes only the tombstone. A terminal `cancelled` or `compensated` requires every named participant tombstoned, or the unreachable ones recorded as PENDING tombstones and reported (next bullets). The cancel path (no reserve attempted) is not an exception: it also needs the durable `abort` and a tombstone everywhere, because a participant that refused earlier can accept a re-sent reserve later (the refusal cause may be gone).
- Reserve is refused inside the participant's own write when the txId has a tombstone in that same record, or when `now >= expiresAt - skew`. Both checks read only the participant's own key: no cross-key read is assumed. `skew` is a design parameter (open questions: its value and the clock source).
- Expiry is an ABORT trigger, not a state change by itself: when the terms are expired and no decision is durable, the coordinator, or a participant's reconciler, writes `abort`. A commit write for expired terms is refused. If a commit is already durable, expiry changes nothing.
- Offline or not-Ready participant at settle or return time (owner decision, recommended default): a participant that may hold an entry (a reserve was attempted) is waited for: the pending entry stays as it is and is reconciled on that participant's next profile load BEFORE the participant becomes Ready (PlayerLoadGate, open PR #76: referenced, not redefined). A participant that never took part is recorded as a PENDING tombstone in a mailbox that only that participant reads on load; the coordinator may then reach its terminal state, the pending tombstone is REPORTED until the participant applies it (tombstone first, before Ready), and no reserve can land meanwhile because a not-Ready participant rejects it. Alternative: block the coordinator until the participant is Ready again (listed in the open questions).
- Participant-side reconciler (runs on profile load, before Ready, and while the participant is in session). It is driven by the PARTICIPANT's own record, not by enumerating coordinator records, so it works when the coordinator is gone. For each own live escrow or held entry it READS the decision key: `abort` -> return the entry and tombstone; `commit` -> settle; no decision and now at or past the entry's `expiresAt` -> write `abort` by compare-and-set on the decision key and then follow the value READ BACK (a rival `commit` may have won; it never assumes its own value); no decision and not yet expired -> the entry stays and the reconciler REPORTS it (never silent). An undecided live entry does not block Ready, because its value is not spendable. A failed read or write blocks Ready and is retried.
- Whether a transaction is fully settled is DERIVED from its entries (all terminal). `committed` stays terminal and there is no coordinator state for "settled". Alternative (a `settled` coordinator state) is listed in the open questions.

### State machine (proposal)

Coordinator states: `proposed`, `reserved`, `committed`, `compensating`, `compensated`, `cancelled`, and `in_doubt`.

- Terminal: `committed`, `compensated`, `cancelled`.
- Non-terminal: `proposed`, `reserved`, `compensating`, `in_doubt`.
- `in_doubt` arises ONLY for a write whose store result is `"unknown"` (the contract in ADR 0018 and `ReceiptLedger.luau`): a reserve, the decision, a return, or a settle write. It maps to `in_doubt` and NEVER to committed, cancelled or compensated. It is left only by a durable read of the matching key and target. Time alone never leaves it. A reserve, decision or return that is unknown puts the COORDINATOR in `in_doubt`. A settle that is unknown puts that ENTRY in_doubt (the coordinator is already `committed`); the entry leaves it only by a durable read of its settle key.

Legal coordinator transitions:

| From | To | Condition |
| --- | --- | --- |
| (none) | proposed | terms valid and balanced, all participants Ready (PlayerLoadGate), txId unused |
| proposed | reserved | every participant reserve confirmed (`committed`, `duplicate`, or `unknown` resolved by a durable read as applied) |
| proposed | cancelled | NO reserve write was attempted (a participant refused up front, or the terms expired) AND a durable `abort` is recorded AND every named participant has its tombstone write or a recorded pending tombstone |
| proposed | compensating | any reserve was attempted (including one that returned `unknown` and was resolved by a durable read) AND a durable `abort` is recorded |
| proposed | in_doubt | a reserve write, an abort decision write from `proposed`, or a tombstone write on the cancel path returned `unknown` (resolved by a durable read back to `proposed` when nothing was attempted) |
| reserved | committed | the decision `commit` is durable (the recorded value, read on `duplicate`) |
| reserved | compensating | the decision `abort` is durable (refusal, failed step or expiry led to it) |
| reserved | in_doubt | the decision write returned `unknown` |
| compensating | compensated | EVERY named participant (not only the attempted ones) has its tombstone write (which includes the return), or an untried unreachable one a recorded pending tombstone |
| compensating | in_doubt | a return write returned `unknown` |
| in_doubt | proposed / reserved / committed / compensating | only after a durable read of the doubtful key (and decision value) with matching key and target; the target must be the one the evidence permits |
| any | same state | replay with the same txId and termsHash (returns the recorded outcome) |

Legal participant entry transitions: debit side `escrowed -> consumed` (settle after `commit`) or `escrowed -> returned` (return after `abort`); credit side `held -> credited` (settle) or `held -> released` (return). Nothing else: no `consumed -> returned`, no `credited -> released`, no settle after `abort`, no return after `commit`. An entry is terminal when no side is `escrowed` or `held`.

Illegal (must be rejected and logged, no mutation): any transition out of a terminal state; `committed` to `compensating` (a committed transaction is reversed only by a NEW transaction with its own txId); `proposed` directly to `committed` or `compensated`; `cancelled` after any reserve attempt; `compensating` before the abort is durable; any return before the abort is durable; any settle before the commit is durable; leaving `in_doubt` by timeout alone or by evidence that is not a durable read with boolean `applied`, matching key and target; any step with a missing or different `termsHash` or `termsVersion`; a reserve, settle or return on a participant that is not Ready (except applying a pending entry during its own profile load); `cancelled` without a durable `abort` or before every named participant is tombstoned or recorded pending; `compensated` while a named participant (tried or not) has no tombstone write and no pending record; terms without a finite `expiresAt`; a reserve write at or after `expiresAt - skew` or for a txId with a tombstone (refused inside the participant's write, nothing lands); a live escrow or held entry next to a tombstone of the same txId.

### Idempotency and the commit contract

- Per-participant idempotency key: `txId .. ":" .. participantId .. ":" .. step` with steps `reserve`, `settle`, `return`, and `txId .. ":coord:decision"` for the decision. A repeated apply returns `duplicate`, applies nothing again, and returns the recorded outcome. This follows the `opId`/`expectedRevision` pattern of Settlement: the same key with identical parameters replays, the same key with different parameters is rejected (like `op-id-reused`), and `expectedRevision` guards stale writers.
- Every durable step goes through `store.commit(...) -> "committed" | "duplicate" | "unknown"` from ADR 0018. Only the store dedupes; nothing caches a non-committed result. No second contract is introduced and `commit` gets no new return value. `committed` means durable confirmation only.
- Local acceptance is distinct from durable confirmation: the player-visible result is sent only after a durable decision, and settlement is reported separately.

### Recovery (design only)

- Owner: a server-side reconciler composed at the server composition root, one instance per server. Two parts: (1) the coordinator side re-drives coordinator records it created; (2) the participant-side reconciler described under escrow semantics, driven by the journal entries (and mailbox) of profiles the server currently owns (session held), reading the decision key. Cross-server pickup of orphaned coordinator records, and who runs the participant side for a profile whose session is held elsewhere, are open questions.
- Reporting: an own entry that stays unresolved (undecided and not yet expired, decision read failed, write refused or unknown) is reported by the reconciler with its reason, a pending tombstone is reported until applied, and a stuck settle is reported with the coordinator. `isStuck` of the model includes stuck entries, not only the coordinator.
- Work is event-driven (on profile load, on session start, on `in_doubt` creation) with a bounded periodic sweep. No unbounded polling, no persistence waits in frame callbacks, tasks and connections are cancelled on disconnect and shutdown (house rules).
- Bounded retry with exponential backoff and a maximum attempt count and age per transaction and per entry. Budget aware: recovery must stay inside the DataStore request budget above and yield to player traffic.
- Stuck reporting: when attempts or age are exceeded the reconciler stops retrying, keeps the state (`in_doubt`, `compensating`, or a committed entry that is not yet settled), and emits a structured event for the ADR 0023 telemetry path. It never guesses and never compensates a settle.
- Safe cancellation: directly only from `proposed` while no reserve write was attempted. Once any reserve may be applied (partial reserve included), only through a durable `abort` and `compensating`. Cancel after `committed` is not possible.
- Crash during recovery must be safe: recovery steps are the same idempotent steps.

### Invariants (goals) and the tests that must prove them

| Invariant | Meaning | Proving evidence |
| --- | --- | --- |
| Conservation per step | per currency and per item id, counted once: spendable + escrow (of transactions not yet committed, not yet returned) + unapplied credits (held credits of committed transactions, not yet credited) is constant across EVERY durable write, not only at terminal states | T03 model tests with a per-step hook (model-level, exists); T06 crash-at-each-transition runs with a faulting fake store (not run) |
| Receiver cannot spend uncommitted value | a held credit is not spendable before it is settled | T03 swap and receiver tests (model-level, exists) |
| No double spend | a repeated, replayed or concurrent apply moves value at most once | T03 replay and concurrent-apply cases (model-level, exists), T06 fault matrix |
| One terminal result | each txId reaches exactly one of committed, compensated, cancelled, and never changes after | T03 transition table tests including all illegal rows (model-level, exists), T06 |
| Abort before return, commit before settle | no return before a durable abort, no settle before a durable commit | T03 per-step hook (model-level, exists) |
| No grant on reject | rejected steps, and unknown steps once recovery has read the durable state, leave no partial state | T03, plus SC-02 style all-or-nothing plan-before-commit tests (not run) |
| In-doubt is not resolved by guess | `unknown` never produces a terminal state without a durable read | T03 (model-level, exists), T06 |
| Nothing lands after the abort | after the abort is durable and a participant is tombstoned, no escrow or held entry exists for the txId there, and a re-sent or late reserve to a refused, untried or tombstoned participant is refused; never a live entry next to a tombstone of the same txId | T03 per-step hook and late-delivery loop in both swap orders (model-level, exists), T06 |
| No unowned escrow | every live escrow or held entry is covered by a live, non-expired, non-terminal transaction, or is committed and unsettled, or is reported (reconciler report or pending tombstone) | T03 per-step hook (model-level, exists), T06 |

No exactly-once claim is made. The goal is at-least-once attempts with idempotent, deduplicated effects, which gives the required outcome only if the invariants above are proven against the real store.

## Alternatives considered

- Single-key aggregate that holds all participants: not possible for player-to-player and cross-server trades; players are separate keys.
- Marketplace-style escrow account as a separate intermediary record: still needs two writes (debit, credit); only moves the problem. This ADR keeps the escrow inside each participant's own entry, so the debit and its escrow marker are one write.
- Applying every delta (credits too) at reserve time: rejected, see "Why escrow".
- Two-phase commit by timeouts alone: forbidden by the `in_doubt` rule.
- Reuse the Settlement ledger as the journal: not adopted. It keeps only the last 32 outcomes per section, is provisional, and fixes no persisted format until #12.
- Adopt Lyra for transactions: not in scope, ProfileStore decision stays.

## Consequences

- Nothing is wired. Save writes stay OFF. T03 adds only a test-only model of this escrow state machine and its invariant tests under `tests/shared` (`TransactionModel.luau`, `TransactionModelCases.luau`; Lune only, unwired, not an implementation and not a contract; its guarantees are model-level, not Studio and not the T06 crash test). No `src/`, ProfileStore, Settlement or ReceiptLedger file changes. T03 to T07 remain open. BB-032 stays `target`. No checkbox is ticked and no ADR 0019 point 6 item is met.
- The journal format becomes the first persisted transaction format only once an Accepted decision and T03 tests exist; until then Settlement stays provisional.
- If accepted later, the profile schema needs a `pending` journal area and a migration (not designed here).

## Unverified / open questions

- Not evidenced by the model: (a) the coordinator recording its reserve intent BEFORE sending (the model marks `tried` after the write, so this is a design requirement without model evidence); (b) a not-Ready participant refusing a late reserve while its tombstone is pending holds only if load-then-Ready is atomic against the mailbox write; if Ready could be set without a load, a late reserve could land after `compensated` (value stays conserved and is reported via the pending-tombstone list); (c) no test puts the cancel-path abort decision in doubt (the model ends `cancelled` there; a mutant returning `compensating` survives).
OWNER DECISIONS (a recommended default is modelled; each needs a decision before T04):

- Capacity: hold the capacity a credit needs at reserve and refuse the reserve if it cannot be held (modelled default). Alternative: accept the credit into an overflow bag. Also open: how ADR 0022 grid footprints map to the hold (the model counts slots only).
- Offline or not-Ready participant at settle or return time: apply the pending entry on its next profile load before it becomes Ready (modelled default; the PlayerLoadGate order of PR #76 must allow it). Alternative: block the coordinator until the participant is Ready.
- Fully settled: derived from the entries, `committed` stays terminal (modelled default). Alternative: a coordinator state `settled` after `committed`.

OPEN QUESTIONS:

- Tombstone fan-out cost: after an abort every named participant gets a write (also those that never reserved), plus a mailbox note for unreachable ones. This multiplies writes and request budget per aborted transaction; the cost against the budget above is not measured.
- `skew` choice and clock source for the reserve-versus-expiry check: the participant judges expiry on its own server clock in the model (with an offset parameter); which clock the real design may use, how large the skew must be, and what a clock rollback does are open and unverified.
- Pending-tombstone for offline participants: the mailbox location (a separate key per participant, written by the coordinator, read on load), its retention and pruning, and whether the coordinator may reach its terminal state with pending tombstones are open (the model allows it and reports it; the owner decision on blocking the coordinator instead is listed above).
- Reconciler ownership and cross-server pickup: which server runs the participant-side reconciler for an entry whose profile is not loaded anywhere, how often it runs while in session, and how it is throttled are open. The compare-and-set `abort` by a participant relies on a separate read followed by a separate write; whether the store gives a usable compare-and-set on the decision key is part of the first open question.
- Mandatory `expiresAt`: the allowed range (minimum and maximum lifetime) and how a lifetime that is shorter than the settle and return retries interacts with them are open.

- `store.commit` returns only `committed | duplicate | unknown`. A definite refusal or stale `expectedRevision` inside a write has no value in that contract; how a definite failure is reported (extra result or a separate precondition read) is open and must be settled before T04, without a second commit contract.
- A return can still be refused for reasons other than missing value (escrow keeps the value), for example the profile is gone or the session is lost. The design has no terminal path for that case: `compensating` stays stuck and is reported. A policy (hold, manual review) must be decided before T04.
- Conflicting commit recorded by another coordinator while this coordinator is still `proposed`: the model reports it stuck; the real rule is open.
- Multi-key atomicity and the outcome of a timed-out write (see T01 UNVERIFIED list).
- Eviction of old opIds: Settlement forgets an opId after 32 entries and could re-apply it if the revision still matched. The journal must solve this, for example by keeping entries until both sides confirm and by bounding the replay window with `expectedRevision` and expiry. Retention of entries and tombstones is open.
- Journal growth versus the 4 MiB key limit, and pruning rules.
- Who recovers a coordinator record or a decision key when its creating server is gone.
- Hash function and canonical encoding for `termsHash`.
- Interaction with the PlayerLoadGate (#76) after merge: gate API names, behaviour when a participant leaves mid-transaction.
- Session steal during a transaction: whether a stolen session must force `in_doubt` for all its entries.
- Throttling headroom for reserve, decision, settle and return writes under the budget above.
- Interaction with SC-02 (all-or-nothing inventory add) in the settle step.
- MODEL ASSUMPTIONS of the T03 test model (decisions the `commit` contract does not make, kept as explicit fake hooks outside `commit`; each needs a real decision before T04):
  - MA-1: a definite refusal by a participant (insufficient funds, item not held, tombstone, expired reserve, capacity hold, conflicting reservation of the same item or gold) is a precondition hook evaluated inside the participant's own write, not a `commit` result. The store dedupes an applied key before it runs, so a replay is never a refusal.
  - MA-2: a durable read of one idempotency key and of the decision key exists and may fail; `in_doubt` is left only by it.
  - MA-3: `termsHash` is a canonical string in the model, not a chosen hash function.
  - MA-4: participant readiness is a stand-in for the PlayerLoadGate (#76).
  - MA-5: coordinator progress marks and state changes other than the decision write, including the pending-tombstone note in the participant mailbox, are assumed not to fault.
  - MA-6: capacity is a slot count, not grid footprints; held credit slots and escrowed debit slots of one entry are shared.
  - MA-7: the decision key is first-writer-wins and its recorded value is known only through a durable read.
  - MA-8: an unknown reserve, decision or return puts the coordinator in_doubt; an unknown settle puts the entry in_doubt.
  - MA-9: a participant can read the decision key and write it by compare-and-set in separate calls (its own update callback is NOT assumed to read another key); after its write it follows the value read back.
  - MA-10: the participant judges expiry on its own clock with a `skew` parameter; the real clock source and skew are open.
  - `expectedRevision` is checked at propose time only in the model.

## Limitations

Roblox facts come from page HTML fetched with `curl` on 2026-12-21 and may change. The design is documentation. The only code is the T03 test-only Lune model and its tests under `tests/shared`: unwired, model-level, not Studio, not the T06 crash test, no real store, no real fault or throttling behaviour. ProfileStore behaviour is described from reading comments and code, not from execution.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0025-recoverable-item-and-currency-transactions.md)
