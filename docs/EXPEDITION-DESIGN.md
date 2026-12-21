# Expedition and extraction loop: baseline audit and lifecycle rules (#1, T01/T02)

**Status: Draft for owner review.** Only the decisions recorded in section 5a are owner-decided; everything else is draft, and nothing here is implemented or playtested. It covers [#1](https://github.com/RobWin/eldoria/issues/1) tasks T01 (baseline audit) and T02 (lifecycle rules, ambiguities listed before coding).

All code evidence below refers to commit `2e34bfd` (branch `feat/issue-1-expedition-loop`), read statically. File paths are repo-relative; `vendor/` paths are under `vendor/SurvivorCore/src/`.

Requirements are linked, not copied: [FR-101](../sys42/spec/wiki/functional-requirements/FR-101-expedition-and-extraction-loop.md), [FR-103](../sys42/spec/wiki/functional-requirements/FR-103-expedition-loot-state-and-extraction-resolution.md), [FR-135](../sys42/spec/wiki/functional-requirements/FR-135-prepare-expedition-loadouts-and-preserve-secured-loot-semantics.md), [FR-013](../sys42/spec/wiki/functional-requirements/FR-013-adventure-alone-or-cooperatively.md), [FR-021](../sys42/spec/wiki/functional-requirements/FR-021-select-quick-access-actions-and-expedition-loadouts.md), [FR-033](../sys42/spec/wiki/functional-requirements/FR-033-separate-carried-loot-from-secured-property.md), [FR-034](../sys42/spec/wiki/functional-requirements/FR-034-resolve-defeat-and-extraction-without-conflicting-outcomes.md), [FR-035](../sys42/spec/wiki/functional-requirements/FR-035-resume-after-a-normal-disconnection.md), [DT-003](../sys42/spec/wiki/domain-terms/DT-003-expedition.md), [QR-002](../sys42/spec/wiki/quality-requirements/QR-002-recover-interrupted-transactions.md). Strategy: [SOL-001](SOLUTION-STRATEGY.md#sol-001), [SOL-008](SOLUTION-STRATEGY.md#sol-008). Reuse gate: [REUSE-STRATEGY](REUSE-STRATEGY.md), [ADR 0004](adr/0004-survivorcore-evaluation.md), [combat-slice evaluation](evaluation/SURVIVORCORE-COMBAT-SLICE.md). Traceability row: [REQUIREMENTS-TRACEABILITY](REQUIREMENTS-TRACEABILITY.md).

## 1. Baseline audit (T01, code reading only)

**T01's baseline PLAYTEST was NOT run. T01 stays open.** No Studio session, no engine test and no two-client test was executed for this document. Everything below is source reading.

| # | Finding | Evidence |
| --- | --- | --- |
| A1 | No run, expedition, extraction or run-ID concept exists in `src/` (case-insensitive grep for `runId`/`expedition` finds nothing). The only "secured" notion is unwired pure code (A7). | `src/` grep |
| A2 | The settlement "chest" is a one-shot starter grant, not storage: first `Triggered` per user sets `chestOpened` and adds Wood 4, Stone 2, Herb 2; a second open says "The chest is empty." `chestOpened` is memory only. | `src/server/EldoriaServer.server.luau:286-317` (flag at 28, set at 311) |
| A3 | The only `Humanoid.Died` handler in `src/server` is the enemy handler. It grants loot once to `LastDamagerUserId` and destroys the model. No loss or run handler exists for player death: inventory is untouched. Respawn is not effect-free, though: the hotbar clears the quick-select selection and re-pushes state on `CharacterAdded` (`EldoriaHotbar.server.luau:207-216`), and the race system re-applies the chosen race on respawn (`EldoriaRaceSystem.server.luau:76-81`, `:104-106`). The persistence position teleport runs only until the first successful teleport (`applied`, inside a 30 s window), not on every respawn (`EldoriaPersistence.server.luau:75-96`; the `applied` check is at `:78-79, 84`, line 83 is the `CharacterAdded` hook). Vendor `Mobs.luau:489` covers mobs only. | `EldoriaServer.server.luau:443-464` (grep `\.Died` in `src`: one hit, the enemy handler at 443); files above |
| A4 | Leaving only clears memory (`inventories`, port ledger, chest flag). Nothing is written or saved. | `EldoriaServer.server.luau:873-877`; `src/server/EldoriaPersistence.server.luau:2-7` (read-only, `GetAsync` at 103, no `SetAsync`/`BindToClose`/`PlayerRemoving`) |
| A5 | Join grants a fixed starter basket (OldSword, Wood 3, Herb 1, HealingSalve 1) via `SurvivorCorePort.replace`; a persistence load replaces it through the `EldoriaSetInventory` bridge. A second starter kit (axe, pickaxe, sword) is granted once per session on race commit. | `EldoriaServer.server.luau:858-866`, `:844-850`, `:764-789` |
| A6 | Loot arrives from enemy kills (A3), world chests via `EldoriaLootBridge`, and pickups via `EldoriaPickupCollected`. All go straight into the single inventory with no unsecured/secured tag. | `EldoriaServer.server.luau:443-464`, `:798-819` (bridges), `src/server/EldoriaLootChests.server.luau:1-20` |
| A7 | `secured` exists only in `src/shared/Eldoria/GridInventory.luau` (lines 8, 25, 64, 140, 256-257, 332, 354, 372, 409) and `InventorySchema.luau` (24, 32, 39, 161, 240-241). Both are required only by `tests/` (`tests/run.luau`, `tests/shared/*Cases.luau`), not by any `src/` runtime script. Migration would mark every legacy item `secured = true` (`InventorySchema.luau:32`). | grep of `src` and `tests` |
| A8 | Inventory authority is vendored SurvivorCore through a port that boots only `systems/Inventory`, plus Mobs and Combat. The port header says the root `start()` is never called, so LootBags, Movement, Consequences stay unbooted; `Port.startCombat` repeats "never Progression, LootBags, Movement". | `src/server/EldoriaSurvivorCorePort.luau:8-11`, `:41` (`Port.start`), `:80-81` |
| A9 | Persistence is read-only until #12; a v1 blob has no run or secured data. | `EldoriaPersistence.server.luau:2-7`; [ADR 0004](adr/0004-survivorcore-evaluation.md) |

Vendor LootBags (not booted, evidence for the reuse gate, section 4):

| # | Finding | Evidence |
| --- | --- | --- |
| V1 | Anyone may loot a bag (header) and the module is session-scoped. | `vendor/.../systems/LootBags.luau:8`, `:16` |
| V2 | `dropBag` runs `Inventory.clearAll` at 194, before the bag model exists (bag built later, contents as `IntValue` at 229-242). A failure between clear and bag creation would lose the snapshot; the caller only `pcall`s and warns (`:336`). | `LootBags.luau:192-242` |
| V3 | `player:died` is fired after the clear. | `LootBags.luau:199-200` |
| V4 | `Inventory.canAccept` is a non-mutating whole-basket fit oracle; `Inventory.clearAll` is snapshot-and-clear incl. equipment. | `vendor/.../systems/Inventory.luau:468`, `:569-575` |
| V5 | SurvivorCore inventory keys by item type id, no per-instance identity, no persistence. | [combat-slice evaluation](evaluation/SURVIVORCORE-COMBAT-SLICE.md) (source-confirmed table) |

**Not checked:** runtime behaviour of any of the above in Studio; whether Workspace has a `GreenvalePOIs.HomeBase.StashChest` in the place (the chest script silently returns if absent, `EldoriaServer.server.luau:287-294`); Studio-owned scripts or instances not exported to `src/`; remote validation.

## 2. Draft lifecycle rules (T02, for owner review)

Defaults are proposals, except the points marked as decided in section 5a (Q2: items only once instance ids exist, while design, state model and tests may come earlier; Q3/Q8: one run per player, linked by a party ID; Q4 partly: two death modes; Q14: lifecycle is Eldoria-owned, code only after #3; Q16 partly: mode chosen by the party leader; see 5a for the exact scope), which are owner decisions; items the owner must decide are cross-referenced to section 6. #1 defines lifecycle and rules; it holds **no item ids or counts** in lifecycle state.

### 2.1 Run ID

- A run ID is created by the server at deploy (Preparing to Deployed), is globally unique and opaque, and is never reused. Proposed form: server-generated GUID plus a per-profile monotonic run sequence number, so a profile can order its runs. (Q1)
- Lifecycle records are keyed by run ID; all mutating requests (extract, resolve, recover) carry the run ID plus an operation ID so #3 can deduplicate (A "request" without a live run ID is rejected).
- A lifecycle record holds only these fields: run ID, per-profile sequence number, lifecycle state, one owner player, region, timestamps, loadout snapshot reference, last confirmed position/region (section 2.5), operation ID of the last accepted mutation, death mode (normal/Hardcore; chosen by the party leader before deploy, same for all party members, fixed for the run; 5a Q16), and a party ID (always present, solo = party of one; Q8; section 2.7). No item ids, counts or gold.

### 2.2 Loadout snapshot
- The snapshot is a list of **references** to owned items (instance or stack ids per #8/#27), not copies of inventory ([FR-135](../sys42/spec/wiki/functional-requirements/FR-135-prepare-expedition-loadouts-and-preserve-secured-loot-semantics.md), [FR-021](../sys42/spec/wiki/functional-requirements/FR-021-select-quick-access-actions-and-expedition-loadouts.md)).
- Creation and validation (gear, backpack, consumables, spell slots, stale or missing references) are owned by #35. #1 only requires that a deploy request carries a valid snapshot reference, and that the snapshot is immutable once the run is Deployed.
- Today there are no item instance ids (A5/V5, ids are type ids), so a reference-based snapshot cannot be built before #8/#27. This is a sequencing dependency, not something #1 solves. (Q2)

### 2.3 States

| State | Meaning | Terminal |
| --- | --- | --- |
| Preparing | In settlement, loadout being validated; no risk yet | no |
| Deployed | In the expedition region, loot is unsecured | no |
| Extracting | Extraction channel started at an extraction point, can still fail | no |
| Extracted | Extraction accepted; secured transfer owned by #3 | yes |
| Dead | Defeat accepted; loss rule applied by #3 | yes |
| Suspended | Player disconnected while Deployed/Extracting; non-terminal per [FR-035](../sys42/spec/wiki/functional-requirements/FR-035-resume-after-a-normal-disconnection.md); becomes terminal after a timeout (value and outcome open, Q6) | no, then yes |
| Abandoned | Player voluntarily left or run discarded before any risk, or after Suspended timeout if the owner picks that outcome (Q6) | yes |

Transitions (proposal): Preparing to Deployed; Deployed to Extracting, Dead, Suspended, Abandoned; Extracting to Extracted, Deployed (cancelled or interrupted), Dead, Suspended; Suspended to Deployed or Extracting (reconnect, per recovery rule), Dead, Abandoned (timeout). Terminal states have no outgoing transitions. Which of two competing terminal transitions wins is #3's contract (section 2.7).

### 2.4 Entry
- Deploy only from Preparing with a validated snapshot reference from #35 and a loaded profile (no deploy while persistence is not authoritative; saves are OFF today, A4/A9).
- The player is shown the loss rule before deploying ([FR-101](../sys42/spec/wiki/functional-requirements/FR-101-expedition-and-extraction-loop.md): explain item loss before a run begins). The disclosed text is the single source for the published rule below.
- One active run per player at a time (Q3).

### 2.5 Exit, extraction and checkpoints
- Exit is only via a valid extraction point: server checks run is Deployed, player is in range, and no conflicting state. The channel timer, interruption and result display belong to #3 ([FR-103](../sys42/spec/wiki/functional-requirements/FR-103-expedition-loot-state-and-extraction-resolution.md)).
- Checkpoints are server-recorded lifecycle facts (state, timestamp, last confirmed position/region) written at deploy, at Extracting start and at every terminal transition, so recovery after a crash can resolve each run to one state (QR-002). Whether checkpoints are also written periodically while Deployed is open (Q7). Storage is #12's single persistence authority, not a new store from #1.

### 2.6 Published death, disconnect and loss rules (draft wording)
> Note: this section still describes the earlier draft with a single death rule. The owner decided two death modes (normal and Hardcore), chosen by the party leader before deployment, in the settlement (lobby-like, 5a Q16). The text must be aligned with the owner decisions.

1. **Death:** the player loses only the unsecured items collected or carried in the run. Secured settlement property and protected loadout items are not lost. Which loadout items are protected is proposed as #35's rule; the owner of the rule is still open (Q4/Q16) ([FR-103](../sys42/spec/wiki/functional-requirements/FR-103-expedition-loot-state-and-extraction-resolution.md): "preserves protected loadout"). (Q4)
2. **Disconnect/logout never secures loot** ([FR-035](../sys42/spec/wiki/functional-requirements/FR-035-resume-after-a-normal-disconnection.md)), and also never erases previously secured property or permanent gear.
3. **Reconnect:** the run moves Suspended to a defined recovery state: restore the last confirmed state, or a documented safe state. Candidate safe states: respawn at the region entry with unsecured loot kept; return to settlement with unsecured loot kept; or treat as Dead after timeout. (Q5/Q6)
4. **Server crash or shutdown:** on next load every non-terminal run for the profile is found by run ID and resolved to exactly one of the same recovery outcomes, never silently dropped (QR-002: resume to one committed or compensated outcome after a fault at each durable transition). Today no `BindToClose` and no write path exist (A4), so this rule is untestable until #12 provides a durable write; failure injection after each durable transition is required.
5. **Recovery never duplicates or silently erases items** ([FR-101](../sys42/spec/wiki/functional-requirements/FR-101-expedition-and-extraction-loop.md) acceptance); this is verified by conservation tests in #3/#12, not by #1 alone.

### 2.7 Co-op and contest ([FR-013](../sys42/spec/wiki/functional-requirements/FR-013-adventure-alone-or-cooperatively.md): fair personal loot; [FR-101](../sys42/spec/wiki/functional-requirements/FR-101-expedition-and-extraction-loop.md): two players can contest extraction without duplicating rewards)

> Note: the run-ownership bullet below is aligned with section 5a; the loot-ownership and contest bullets (Q9, Q10) are still open drafts.

Draft rules; only the points marked as decided in section 5a are owner decisions:
- **Run ownership:** decided (5a Q3/Q8): **one run per player**, linked by a party ID, created together on the same server. Still DRAFT in this bullet: sharing a region instance, an independent terminal outcome, independent recovery, and per-player loss application (the death mode is shared per party, Q16). Alternative, not chosen by the owner (Q8): one shared run with per-member state.
- **Loot ownership:** proposed default: personal loot, assigned to one player's run at the moment of the kill/open (FR-013 "fair personal loot"). Dropped or shared loot has no multi-claimant owner: a drop is bound to one run ID until a defined timeout, then either expires or becomes claimable. Vendor LootBags' "anyone may loot" (V1) conflicts with this and is not adopted as-is. (Q9)
- **Two players at one extraction point:** each extracts their own run independently; the point is not exclusive unless a design says so. Contest means interference (PvP, blocking, interrupting a channel), not competing for the same payout. (Q10)
- **One reward, two claimants:** a reward (objective payout, a shared drop) has one owner run ID; a second claim is rejected (idempotent). Rules for "first to claim" vs "assigned at generation" are open. (Q10)
- **Single terminal outcome / exactly-once resolution is delivered by #3 ([FR-034](../sys42/spec/wiki/functional-requirements/FR-034-resolve-defeat-and-extraction-without-conflicting-outcomes.md)), not by #1.** #1 defines the states, the transitions that are legal, and the published rules, and consumes #3's resolution contract (one terminal result per run ID; retries never grant a second reward or extra loss). #1 must not implement a competing resolver.

## 3. Scope: #1 versus neighbours

| Issue | Owns | #1's relation |
| --- | --- | --- |
| #1 | Run ID, states, entry/exit/checkpoint and published rules, region/objective/extraction-point wiring, loop acceptance tests | This document |
| #3 | Run loot state, secured transfer, single terminal outcome, idempotent extraction, extraction timer/contest display ([FR-103](../sys42/spec/wiki/functional-requirements/FR-103-expedition-loot-state-and-extraction-resolution.md), [FR-033](../sys42/spec/wiki/functional-requirements/FR-033-separate-carried-loot-from-secured-property.md), [FR-034](../sys42/spec/wiki/functional-requirements/FR-034-resolve-defeat-and-extraction-without-conflicting-outcomes.md)) | #1 consumes #3's contract; #1 holds no loot data |
| #8 / #27 | Item identity, instance ids, migration | Prerequisite for reference-based snapshots |
| #12 | Single persistence authority (ProfileStore vs Lyra), session ownership, durable write, recovery | #1 checkpoints and recovery depend on it; saves are OFF until then |
| #2 | Settlement/persistent progression, storage, return destination | Source of secured property and the Extracted destination |
| #35 (under #25) | Loadout prepare, validate, snapshot creation ([FR-135](../sys42/spec/wiki/functional-requirements/FR-135-prepare-expedition-loadouts-and-preserve-secured-loot-semantics.md)) | #1 only holds the snapshot reference |
| #1 (traceability) | Requirements the [traceability](REQUIREMENTS-TRACEABILITY.md) assigns to #1 (row 7: [FR-101](../sys42/spec/wiki/functional-requirements/FR-101-expedition-and-extraction-loop.md), PRD [FR-002](../sys42/spec/wiki/functional-requirements/FR-002-explore-connected-fantasy-regions.md), [FR-003](../sys42/spec/wiki/functional-requirements/FR-003-secure-expedition-loot.md), [FR-013](../sys42/spec/wiki/functional-requirements/FR-013-adventure-alone-or-cooperatively.md), [FR-014](../sys42/spec/wiki/functional-requirements/FR-014-resume-saved-progression.md), [QR-001](../sys42/spec/wiki/quality-requirements/QR-001-conserve-items-and-gold.md), [QR-002](../sys42/spec/wiki/quality-requirements/QR-002-recover-interrupted-transactions.md), [QR-006](../sys42/spec/wiki/quality-requirements/QR-006-support-accessible-multiplayer-performance.md); rows 60, 61, 64, 67: [FR-028](../sys42/spec/wiki/functional-requirements/FR-028-guide-players-through-their-first-expedition.md), [FR-029](../sys42/spec/wiki/functional-requirements/FR-029-discover-optional-landmarks-and-rewards.md), [FR-032](../sys42/spec/wiki/functional-requirements/FR-032-communicate-hostile-attacks-and-combat-outcomes.md) (shared with #40), [FR-035](../sys42/spec/wiki/functional-requirements/FR-035-resume-after-a-normal-disconnection.md) (shared with #3)) | Not all are designed here: this draft covers FR-101, FR-013, FR-035, QR-002; FR-002/003/014, FR-028/029/032 and QR-001/006 are assigned but not yet analysed in this draft |
| #25 | Equipment and loadout epic ([SOL-008](SOLUTION-STRATEGY.md#sol-008)) | #1/#3 keep expedition ownership and risk |
| #18 / #39 / #40 | Reuse evaluation, test foundation, SurvivorCore slice | Gate for section 4 |

## 4. Reuse-gate note: SurvivorCore loot, survival and combat loop (with #18/#39/#40)

Gate: [REUSE-STRATEGY](REUSE-STRATEGY.md) principles 2, 3 and 6, [ADR 0004](adr/0004-survivorcore-evaluation.md). SurvivorCore is now the permanent inventory, melee and enemy path (A8). Loot bags, survival stats/consequences and its combat loop form one coherent slice (death consequences, drops, hunger/blood drain, respawn flow); they should be judged together, not LootBags alone.

**Why vendor LootBags is not used as-is:**
- Death clears the inventory (V2, `LootBags.luau:194`) before a bag exists and before any run state; nothing records a run ID, a snapshot or secured vs unsecured. It would destroy secured property and protected loadout, contradicting [FR-033](../sys42/spec/wiki/functional-requirements/FR-033-separate-carried-loot-from-secured-property.md) and the draft rule 2.6.1.
- Anyone may loot a bag (V1), conflicting with personal loot ([FR-013](../sys42/spec/wiki/functional-requirements/FR-013-adventure-alone-or-cooperatively.md)).
- Session-scoped (V1): no recovery after crash (QR-002).
- Bag contents are `IntValue` item-id counts (`:229-242`), no instance identity (V5).
- The same applies to `SurvivalConsequences` and the root `start()`: booting it would also start Movement, which overwrites race WalkSpeed ([port header, `src/server/EldoriaSurvivorCorePort.luau:8-11`](../src/server/EldoriaSurvivorCorePort.luau)).

**Possibly reusable:**
- `Inventory.canAccept` (V4, `Inventory.luau:468`) as the capacity pre-flight for secure transfer and recovery.
- `Inventory.clearAll` (`:569-575`) as snapshot-and-clear for the loss step, only called by an #3-owned resolver after a run-ID-guarded transition, and with a durable snapshot written first (reverse of V2's order).
- Bag/beacon/countdown presentation ideas, behind the single run-owned loot owner.

**Proposal:** keep LootBags unbooted; implement lifecycle (#1) and resolution (#3) as Eldoria code on top of the SurvivorCore Inventory API. The lifecycle being Eldoria-owned, with code only after #3, is decided (Q14, section 5a). Still pending #40 (and #18/#39): revisit a patched LootBags (recorded in `vendor/SurvivorCore/PATCHES.md`) only after #40's decision on the whole survival/combat loop and #39's contract tests exist. No code change is proposed by this document.

## 5. Not decided here

Persistence engine (#12), item identity (#8/#27), loadout validation (#35), resolution (#3); see also section 5a for what the owner has decided. Nothing in this document changes behaviour.

## 5a. Owner decisions (2026-12-21)

Decided in chat by the owner, partly reflected (2.1, 2.7); other parts of 2.x may still describe the earlier draft. Each decision is recorded in its own scope and is not to be read as wider than written.

**Stale until aligned (the later answers below contradict or affect these rows; nothing here is resolved):** the decided-points list in section 2 (~line 39); the 2.3 table (Suspended outcome "open, Q6", the Abandoned path after a Suspended timeout, no "Expired" state); 2.6.2 ("never erases ... permanent gear" versus Hardcore plus loss); 2.6.3 ("unsecured loot kept" candidates); 2.7 ("Q9, Q10 still open" and "anyone may loot ... not adopted" versus "PvP-Beute möglich"); section 4 (~line 115, the "anyone may loot" objection); Q15(c) options; 2.1 "Proposed form" and the Q1 reference at ~line 39 (the Q1 answer is a design intent, not decided storage); ~line 64 "Suspended to Extracting" (conditional on Q12, which is open); 2.5 (~line 73 says periodic checkpoints are open, Q7 is partly answered; 2.5 has no Suspended checkpoint and no Extracting-to-Deployed (cancel) checkpoint).

- **Q14:** the expedition lifecycle is Eldoria-owned; implementation code starts only after #3.
- **Q2:** taking items into a run (the loadout snapshot) only once instance ids (#8/#27) exist; no temporary type-id snapshot. Design, state model and tests may come earlier than #8/#27, subject to Q14 (no implementation code before #3).
- **Q3/Q8:** one run per player; a party ID links the runs of a group; the runs of a party are created together at the same moment on the same server; party formation and ready-up happen in the settlement before deploy (Roblox Party API to be evaluated later, not assumed); solo = party of one. Shared loot between teammates is not part of the base rule and stays Q9. Q9 is partly answered and Q10 is not settled (see the entry below).
- **Q4 (partly answered):** two death modes, named "normal" and "Hardcore" by the owner. Normal: only loot collected in the run is lost, nothing carried. Hardcore: loot and carried items are lost, equipped items are kept. The remaining definition is open in Q16.
- **Q16 (partly answered):** the mode is chosen up front when the team starts, like a lobby: the group forms in the settlement, members join, then the mode is selected, then the deployment starts. All members of a party play the same mode (no mixing); a solo player chooses the same way. The mode belongs to the deployment, not to the profile or the region, and does not change during a run.
- **Q16, who selects the mode:** the player who creates the group is the leader and decides the mode.
- **Q16(a), hotbar part only (partly answered):** the only recorded owner answer is the label "Hotbar zählt als getragen" (hotbar counts as carried). Option text as shown to the owner (assistant wording, not confirmed): "Ausgerüstet = Rüstung und aktuell geführte Waffen/Werkzeug-Slots. Rucksack und Hotbar-Vorrat sind getragen und gehen im Hardcore verloren." Note: the option text classes the wielded weapon/tool as equipped; not confirmed by the owner. Still open: wielded item, quiver, and the rest of the carried/equipped definition. Tension noted once (Q4/Q16): in Hardcore, carried items are lost, which may conflict with [FR-101](../sys42/spec/wiki/functional-requirements/FR-101-expedition-and-extraction-loop.md) line 46 ("loses only the documented unsecured items") unless carried items are documented as unsecured.
- **Q5/Q6 (partly answered):** owner's chosen option: "Weiter an Ort, dann Verlust" (resume in place, then loss). Option text offered by the assistant, not confirmed in detail: resume at the last confirmed position; after the Suspended timeout the run is death with loss by mode. Open: the timeout value; "loss" is not mapped to the Dead state and the per-mode loss is not defined. "Last confirmed position" depends on the checkpoint cadence (Q7, partly answered below: checkpoints only at state changes) and on Q12 (disconnect during Extracting, open). Unconfirmed reading, open: see the Q5/Q6 versus Q7 conflict entry below. Possible conflict, only if carried items count as previously secured property: in Hardcore the loss would take carried items, against [FR-035](../sys42/spec/wiki/functional-requirements/FR-035-resume-after-a-normal-disconnection.md) line 30 / section 2.6.2 (disconnect never erases previously secured property). In normal mode only run loot is lost (Q4), so no conflict there.
- **Q9 (partly answered); Q10 not settled:** owner's chosen option: "PvP-Beute möglich" (PvP loot possible). Option text offered by the assistant, not confirmed in detail: others can pick dropped loot up after a timeout; PvP optional per region. Open: the timeout value. Possible tension with [FR-013](../sys42/spec/wiki/functional-requirements/FR-013-adventure-alone-or-cooperatively.md) "fair personal loot". The choice does not settle Q10 (extraction-point exclusivity, the winner of a contested reward, "PvP optional per region"); these stay open. New open sub-question: does death loss destroy the items or drop them as a claimable drop (QR-001 conservation, owner #3; compare the section 4 "anyone may loot" objection, ~line 115)?
- **Q15(a) only (partly answered):** owner's chosen option: "Ja, mit Verlust" (run timeout: yes, with loss). Option text offered by the assistant, not confirmed in detail: a run has a maximum duration and ending by timeout causes loss. Open: whether "Expired" is its own state or Dead, and the duration. Q15(b)-(d) stay open. The Q5/Q6 answer points Q15(c) toward the loss rule but does not settle it.
- **Q7 (partly answered):** owner's chosen label: "Nur bei Zustandswechseln" (checkpoints only at lifecycle transitions). Option text offered by the assistant, not confirmed in detail: "Checkpoint bei Aufbruch, Extraktionsstart und Ende. Eine Trennung während der Extraktion bricht den Kanal ab: Run wird Suspended, Extraktion zählt nicht." Gaps: the label covers every state change, but the option text lists only deploy, extraction start and end; section 2.5 has no Suspended checkpoint and no Extracting-to-Deployed (cancel) checkpoint. Open: the acceptable loss window after a server crash was NOT answered. Anything the option text said about a disconnect during Extracting is unconfirmed and recorded under Q12, which stays open.
- **Q5/Q6 versus Q7 (unconfirmed reading, open):** with checkpoints only at state changes, a resume after a server crash can only return to the deploy or extraction-start position, not "in place" as in "Weiter an Ort". This holds even if a Suspended checkpoint is added later, because a crash never writes a Suspended transition. This is a reading by the assistant, not an owner decision.
- **Q11 (answered, interim):** owner's chosen label: "Bleibt wie heute" (death stays as today: no loss, no run effect, until #3 delivers the loss rule). It does not override Q4/Q16; section 2.6.1 does not apply until #3. Option text offered by the assistant, not confirmed in detail: "Kein Verlust und kein Run-Effekt, bis #3 die Regel liefert. Nur Respawn."
- **Q13 (answered):** owner's chosen label: "Nur Rückkehrpunkt" (only a return point from #2 before #1's loop is testable). Option text offered by the assistant, not confirmed in detail: "Ein Rückkehrpunkt und ein Aufbruchspunkt reichen für die ersten Tests; Lager kommt später." Open tensions: it does not cover party formation, ready-up and mode selection in the settlement (Q3/Q8, Q16), and it leaves open where extracted loot becomes secured without storage.
- **Q1 (answered):** owner's chosen label: "GUID plus Zähler, serverübergreifend" (run ID = GUID plus per-profile sequence number, valid across servers). Option text offered by the assistant, not confirmed in detail: "Eindeutige Kennung mit laufender Nummer je Profil; bleibt gültig, wenn der Spieler den Server wechselt." Note: this is a design intent. A counter that keeps rising across sessions and cross-server resume need durable storage and #12 session ownership (saves are off until #12), so section 2.1 must not read as decided storage.

## 6. Open questions for the owner

1. ANSWERED (section 5a; cross-server part depends on #12): Run ID format and scope: GUID plus per-profile sequence, or other? Does a run ID survive across servers?
2. ANSWERED (section 5a): no temporary type-id snapshot; snapshot only once instance ids exist. Original question: #1 needs reference-based snapshots, but item instance ids do not exist yet (#8/#27). Accept a temporary type-id snapshot, or block #1's deploy on #8/#27?
3. ANSWERED (section 5a): one run per player. Original question: one active run per player, or may a player hold several (for example one per region)?
4. PARTLY ANSWERED (section 5a, two death modes; open remainder in Q16): what exactly is "protected loadout" and the "documented unsecured items" on death: are equipped items at risk, or only carried and loot items? Owner of the rule: #35 or #3?
5. PARTLY ANSWERED (section 5a): After reconnect, which recovery state is the default: resume in place, region entry, or settlement?
6. PARTLY ANSWERED (section 5a): Suspended timeout: value, and outcome after timeout (Dead with loss, Abandoned with unsecured loot kept, or return to settlement)?
7. PARTLY ANSWERED (section 5a): Are checkpoints only at lifecycle transitions, or also periodic while Deployed? What is the acceptable loss window after a server crash?
8. ANSWERED (section 5a): one run per player linked by a party ID. Original question: co-op: one run per player linked by a party ID (proposed), or one shared run?
9. PARTLY ANSWERED (section 5a): Dropped and shared loot: personal-only, or can others claim after a timeout? Is vendor "anyone may loot" ever wanted (for example PvP loot)?
10. NOT SETTLED (see Q9 and 5a; not settled): Contest: is an extraction point exclusive or open to all? Who wins a claim on one reward, and is PvP optional per region ([FR-013](../sys42/spec/wiki/functional-requirements/FR-013-adventure-alone-or-cooperatively.md))?
11. ANSWERED (section 5a, interim): Player death today has no loss or run effect: no player `Humanoid.Died` handler, no inventory loss, only respawn side effects (hotbar selection cleared, race re-applied; A3). Is that kept until #3 delivers the loss rule, or should death in the region be disabled outside runs?
12. Does disconnect during Extracting count as extracted, failed, or suspended with the channel cancelled?
13. ANSWERED (section 5a; party formation not covered): How much of the settlement (#2) must exist before #1's loop is testable: only a return point, or storage too?
14. ANSWERED (section 5a): lifecycle is Eldoria-owned, code only after #3. Original question: the T02 SurvivorCore playtest and #40's decision on the whole loot/survival/combat loop: block #1 implementation or proceed with Eldoria-owned lifecycle?
15. PARTLY ANSWERED (part (a) only; (b)-(d) undecided; section 5a): Run timeout and the meaning of "fails to extract" (undecided; sections 2.3 and 2.6 are NOT changed by this question):
    - (a) Run timeout: should a run have a maximum duration, ending in a possible terminal state "Expired" (also reachable from Suspended)? This is distinct from the Suspended reconnect timeout in Q6.
    - (b) [FR-101](../sys42/spec/wiki/functional-requirements/FR-101-expedition-and-extraction-loop.md) line 46 ("fails to extract") and [FR-103](../sys42/spec/wiki/functional-requirements/FR-103-expedition-loot-state-and-extraction-resolution.md) line 41 ("Failed extraction") need a definition. Proposed reading: the run ended without extracting (Dead or Expired). An interrupted extraction channel returning to Deployed is not a failure. Q12 uses "failed" for a disconnect during Extracting and must be aligned with this reading.
    - (c) The Abandoned-after-Deployed outcome and the "unsecured loot kept" options in Q6 and section 2.6.3 conflict with FR-101 line 46 and [FR-035](../sys42/spec/wiki/functional-requirements/FR-035-resume-after-a-normal-disconnection.md) unless they are placed under the loss rule.
    - (d) Once decided, revisit: section 2.3 "can still fail" (Extracting), section 2.5 "Exit is only via a valid extraction point", and the published rules in sections 2.4 and 2.6.

16. Death modes (partly answered, see section 5a; Q4 and Q16). Still open:
    - Owner of the rule: #35 or #3? (also kept in Q4)
    - (a) PARTLY ANSWERED (section 5a, hotbar part: counts as carried): The exact definition of "carried" (backpack) versus "equipped", including whether hotbar/quick-select items count as carried or equipped.
    - (b) The disclosed loss text in section 2.4 (the single source for the published rule) now depends on the mode and must be written per mode once (a) is decided.

## 7. Proposed update to the implementation-plan comment (issuecomment-7876049582)

DRAFT only, not posted. T01 and T02 stay unchecked.

```
Evidence/next action (draft, commit 2e34bfd, static code reading only):
- [ ] T01 baseline audit: code audit written in docs/EXPEDITION-DESIGN.md (section 1). The baseline PLAYTEST was NOT run; T01 stays open until a disposable-place playtest of the current starter chest / enemy loot / death / leave behaviour is recorded.
- [ ] T02 lifecycle rules: draft run ID, loadout-snapshot reference, states (Preparing, Deployed, Extracting, Extracted, Dead, Suspended, Abandoned), entry/exit/checkpoint and death/disconnect rules, incl. co-op/contest questions, in docs/EXPEDITION-DESIGN.md (sections 2, 6). Not accepted; needs owner answers to the numbered open questions before coding.
Findings: no run/extraction concept in src; no player-death handler or loss (respawn only clears hotbar selection and re-applies race; no inventory loss); leave only clears memory; persistence is read-only; `secured` exists only in unwired GridInventory/InventorySchema; vendor LootBags is unbooted and unsuitable as-is (clearAll before bag, anyone may loot, session-scoped).
Scope: single terminal outcome / exactly-once resolution is #3 (FR-034); #1 consumes it. Snapshot creation/validation is #35; item identity #8/#27; durable recovery #12.
Owner decisions (chat, 2026-12-21; recorded in docs/EXPEDITION-DESIGN.md section 5a, partly reflected (2.1, 2.7); other parts of 2.x may still describe the earlier draft): Q14 lifecycle Eldoria-owned, code only after #3; Q2 loadout snapshot only once instance ids (#8/#27) exist, design/state model/tests may come earlier subject to Q14; Q3/Q8 one run per player, party ID links runs created together, formation and ready-up in the settlement; Q4 partly answered (normal and Hardcore death modes); Q16 partly answered (mode chosen up front at team start, leader decides; Q16(a) hotbar counts as carried, rest open). Q5/Q6 partly answered ("Weiter an Ort, dann Verlust"), Q9 partly answered ("PvP-Beute möglich"), Q10 not settled, Q15(a) partly answered (5a; "Ja, mit Verlust"; (b)-(d) open). Further answers (5a): Q1 answered ("GUID plus Zähler, serverübergreifend"; design intent, cross-server part and the rising counter depend on durable storage and #12); Q7 partly answered ("Nur bei Zustandswechseln"; crash loss window not answered; Q12 stays open); Q11 answered, interim ("Bleibt wie heute", until #3); Q13 answered ("Nur Rückkehrpunkt"; party formation, ready-up and mode selection not covered, where extracted loot becomes secured is open). Open conflict (unconfirmed reading): with checkpoints only at state changes, a resume after a server crash can only return to the deploy or extraction-start position, not "in place" (Q5/Q6 versus Q7). Status: these are partly answered with open remainders (timeouts, Expired vs Dead, per-mode loss, drop vs destroy); stale rows listed in 5a and not yet aligned: the decided-points list in section 2 (line 39), 2.1 "Proposed form", the 2.3 table, the "Suspended to Extracting" transition (line 64, conditional on Q12), 2.5 (no Suspended or Extracting-to-Deployed checkpoint), 2.6.2, 2.6.3, 2.7, section 4 (the "anyone may loot" objection) and Q15(c).
Next action: owner review of docs/EXPEDITION-DESIGN.md; answers to the remaining open questions of Q1-Q16; LootBags revisit still waits on #40 (and #18/#39 contract tests) (section 4).
Not checked: any Studio playtest, native tests, two-client behaviour, Studio-only instances.
```
