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
aliases: ["ADR-0024"]
kind: "architecture"
drivers: ["[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-005-reject-unauthorized-gameplay-mutations]]"]
---

# ADR 0024: Recoverable item and currency transactions (T01 facts, T02 design draft)

**Status:** Proposed. Design draft only. Nothing here is implemented, wired or tested. Every guarantee below is a DESIGN GOAL, listed together with the evidence that is still missing.

## Context

Issue [#12](https://github.com/RobWin/eldoria/issues/12) asks for recoverable item and currency transactions before any trade, marketplace or purchase authority exists. This ADR covers its tasks T01 (what is known about the store) and T02 (design). T03 to T07 stay open.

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

Adopt the following design as the target for T03 to T07. Each item is a proposal for review. None is implemented.

### Participants and journal placement (proposal)

A transaction touches 1 to N participants (a player profile, a settlement section, a marketplace record). Because there is no known cross-key atomicity, no single write can change two participants.

Proposal A (preferred for review): one journal record per participant, stored inside that participant's own profile record (same key, so same `UpdateAsync` and same session fence), plus one coordinator record under its own key per transaction.

- Participant record: `pending[txId] = { txId, termsHash, role, delta, state }`. Applying the delta and writing the journal entry happen in ONE `UpdateAsync` on that key, so the delta and its marker are durable together (same shape as the ReceiptLedger "receipt and grant durable together" rule).
- Coordinator record: `{ txId, termsHash, termsVersion, participants, state, updatedAt }`, written with `UpdateAsync` (compare-and-set on state).
- Trade-offs: no new store and uses the existing fence; but it grows the profile (4 MiB per key shared with everything else), needs pruning, and the coordinator key is a second authority that must not conflict with the profile owner.

Proposal B: coordinator record only, participant state derived from it. Fewer writes, but a participant is then not self-describing, and an offline or lost coordinator blocks recovery. Not preferred.

Proposal C: a single DataStore key per transaction holding all participant deltas, applied later by each owner. Gives one atomic decision point but delays visible effect and still needs per-participant apply with idempotency. Kept as an alternative.

Pruning of finished entries is mandatory in A and is the main open risk (see below).

### Identity and immutable terms

- `txId`: opaque string unique per intended operation, created by the server when the transaction is proposed (not by a client). Never reused. Scope is global, not per player (Settlement leaves scoping to the caller; here the journal owns it).
- Terms (what moves, from whom, to whom, amounts, item identities, expiry) are immutable once proposed. `termsHash` is a hash of a canonical encoding and `termsVersion` an integer. Any later step carrying a different hash is rejected as `terms-mismatch`. The hash function and canonical encoding are not chosen yet.
- Durable item identities are owned-item identities, not definition IDs and not Instances (see GAME-ARCHITECTURE-PATTERNS.md).

### State machine (proposal)

States: `proposed`, `reserved`, `committed`, `compensating`, `compensated`, `cancelled`, and `in_doubt`.

- Terminal: `committed`, `compensated`, `cancelled`.
- Non-terminal: `proposed`, `reserved`, `compensating`, `in_doubt`.
- `in_doubt` is an explicit non-terminal state. A store result `"unknown"` (the contract in ADR 0018 and `ReceiptLedger.luau`) maps to `in_doubt` and NEVER to committed, cancelled or compensated. It can only be left after recovery has read the durable state and decided from what it read. The caller sees neither success nor failure until then.

Legal transitions:

| From | To | Condition |
| --- | --- | --- |
| (none) | proposed | terms valid, all participants Ready (PlayerLoadGate), txId unused |
| proposed | reserved | every participant journal write returned `committed` or `duplicate` |
| proposed | cancelled | before any reserve write was attempted (terms rejected or a participant refused up front) |
| proposed | compensating | a participant refused or a step failed definitely after at least one reserve write was attempted (returned `committed`, `duplicate`, or was `unknown` and later resolved by a durable read; a possibly applied delta must be undone, an undo of a delta that was never applied is a no-op) |
| proposed | in_doubt | a reserve write returned `unknown` |
| reserved | committed | coordinator decision write returned `committed` or `duplicate`; the decision only makes the already applied reserve deltas final, no further apply step exists |
| reserved | compensating | a later step failed definitely, or expiry reached |
| reserved | in_doubt | the decision write returned `unknown` |
| compensating | compensated | every participant undo is durable (`committed` or `duplicate`) |
| compensating | in_doubt | an undo write returned `unknown` |
| in_doubt | proposed / reserved / committed / compensating | only after recovery read the durable state and the target equals what was read |
| any | same state | replay with the same txId and termsHash (returns the recorded outcome) |

Illegal (must be rejected and logged, no mutation): any transition out of a terminal state; `committed` to `compensating` (a committed transaction is reversed only by a NEW transaction with its own txId); `proposed` directly to `committed` or `compensated`; leaving `in_doubt` by timeout alone; any transition with a different `termsHash` or `termsVersion`; any step on a participant not Ready.

### Idempotency and the commit contract

- Per-participant idempotency key: `txId .. ":" .. participantId .. ":" .. step`. A repeated apply returns `duplicate`, applies nothing again, and returns the recorded outcome. This follows the `opId`/`expectedRevision` pattern of Settlement: the same key with identical parameters replays, the same key with different parameters is rejected (like `op-id-reused`), and `expectedRevision` guards stale writers.
- Every durable step goes through `store.commit(...) -> "committed" | "duplicate" | "unknown"` from ADR 0018. Only the store dedupes; nothing caches a non-committed result. No second contract is introduced. `committed` means durable confirmation only.
- Local acceptance is distinct from durable confirmation: the player-visible result is sent only after a terminal state is durable.

### Recovery (design only)

- Owner: a server-side reconciler composed at the server composition root, one instance per server. It scans the journal entries of profiles the server currently owns (session held) and coordinator records it created. Cross-server pickup of orphaned coordinator records is an open question.
- Work is event-driven (on profile load, on session start, on `in_doubt` creation) with a bounded periodic sweep. No unbounded polling, no persistence waits in frame callbacks, tasks and connections are cancelled on disconnect and shutdown (house rules).
- Bounded retry with exponential backoff and a maximum attempt count and age per transaction. Budget aware: recovery must stay inside the DataStore request budget above and yield to player traffic.
- Stuck-transaction reporting: when attempts or age are exceeded the reconciler stops retrying, keeps the state `in_doubt` (or `compensating`), and emits a structured event for the ADR 0023 telemetry path. It never guesses.
- Safe cancellation: directly only from `proposed` while no reserve write was attempted; once any reserve may be applied (partial reserve included), only through `compensating`. Cancel after `committed` is not possible.
- Crash during recovery must be safe: recovery steps are the same idempotent steps.

### Invariants (goals) and the tests that must prove them

| Invariant | Meaning | Proving evidence (not yet existing) |
| --- | --- | --- |
| Conservation | per item identity and per currency, the sum over participants is unchanged by a terminal transaction | T03 pure model tests, T06 crash-at-each-transition runs with a faulting fake store |
| No double spend | a repeated, replayed or concurrent apply moves value at most once | T03 replay and concurrent-apply cases, T06 fault matrix |
| One terminal result | each txId reaches exactly one of committed, compensated, cancelled, and never changes after | T03 transition table tests (all illegal rows), T06 |
| No grant on reject | rejected steps, and unknown steps once recovery has read the durable state, leave no partial state | T03, plus SC-02 style all-or-nothing plan-before-commit tests |
| In-doubt is not resolved by guess | `unknown` never produces a terminal state without a durable read | T06 |

No exactly-once claim is made. The goal is at-least-once attempts with idempotent, deduplicated effects, which gives the required outcome only if the invariants above are proven.

## Alternatives considered

- Single-key aggregate that holds all participants: not possible for player-to-player and cross-server trades; players are separate keys.
- Marketplace-style escrow account as intermediary: still needs two writes (debit, credit); only moves the problem. Kept as a possible shape of the reserve step.
- Two-phase commit by timeouts alone: forbidden by the `in_doubt` rule.
- Reuse the Settlement ledger as the journal: not adopted. It keeps only the last 32 outcomes per section, is provisional, and fixes no persisted format until #12.
- Adopt Lyra for transactions: not in scope, ProfileStore decision stays.

## Consequences

- Nothing is wired. Save writes stay OFF. No code, tests, ProfileStore or Settlement files change. T03 to T07 remain open. BB-032 stays `target`. No checkbox is ticked and no ADR 0019 point 6 item is met.
- The journal format becomes the first persisted transaction format only once an Accepted decision and T03 tests exist; until then Settlement stays provisional.
- If accepted later, the profile schema needs a `pending` journal area and a migration (not designed here).

## Unverified / open questions

- Timing of effects: this draft applies each delta at reserve time (inside the participant's own `UpdateAsync`) and treats `committed` only as the coordinator's decision that makes the deltas final. If a later design needs an apply step after the decision (for example a notification or a cross-key effect), that step needs its own participant-level state and `in_doubt` handling, because `committed` is terminal.
- An undo can be refused for certain (for example the value was already spent or the profile no longer holds the item). The design has no terminal path for that case: `compensating` would stay stuck and be reported. A policy (hold, manual review, or a compensating debt record) must be decided before T04.
- `store.commit` returns only `committed | duplicate | unknown`. A definite refusal or stale `expectedRevision` inside a write has no value in that contract; how a definite failure is reported (extra result or a separate precondition read) is open and must be settled before T04, without a second commit contract.
- Multi-key atomicity and the outcome of a timed-out write (see T01 UNVERIFIED list).
- Eviction of old opIds: Settlement forgets an opId after 32 entries and could re-apply it if the revision still matched. The journal must solve this, for example by keeping entries until both sides confirm and by bounding the replay window with `expectedRevision` and expiry. The retention rule is open.
- Journal growth versus the 4 MiB key limit, and pruning rules.
- Who recovers a coordinator record when its creating server is gone.
- Hash function and canonical encoding for `termsHash`.
- Interaction with the PlayerLoadGate (#76) after merge: gate API names, behaviour when a participant leaves mid-transaction.
- Session steal during a transaction: whether a stolen session must force `in_doubt` for all its entries.
- Throttling headroom for reserve, decision and apply writes under the budget above.
- Interaction with SC-02 (all-or-nothing inventory add) in the apply step.

## Limitations

Documentation only. Roblox facts come from page HTML fetched with `curl` on 2026-12-21 and may change. No code was written, no store, fault, Studio or Lune test was run for this design, and ProfileStore behaviour is described from reading comments and code, not from execution.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0024-recoverable-item-and-currency-transactions.md)
