# Build versus reuse — Eldoria

Status: recommended evaluation strategy, not an approved runtime dependency set. Research date: 2026-12-20. The checked-in PoC builds a candidate; build success is not a gameplay playtest or proof of coverage. Existing code, world and saves remain the baseline.

## Principles
1. Prefer Roblox-native engine and managed services for commodity capabilities.
2. Prefer a coherent, tested reusable gameplay slice over duplicating it. Inspect the actual source and release, not merely feature marketing or roadmaps.
3. Keep exactly one canonical authority for inventory/ownership, profile persistence, combat outcomes and state replication. Do not mix competing game frameworks or introduce a second save store.
4. Introduce narrow adapters only at real replacement boundaries; avoid abstraction around trivial native calls. Keep unique item identity, spatial fit, secure loot, economy/transaction policy and purchase entitlements under authoritative domain contracts.
5. Every candidate decision records version/commit, license, maintenance, dependency tree, source-confirmed feature coverage, tests actually executed, compatibility, security, migration/rollback, measured performance and remaining gaps. A rejected candidate also has a reason.
6. No dependency is approved just because its demo builds. New production packages must have a reviewed ADR, pinned version and committed lockfile, compatible Rojo mapping and regression tests; preserve upstream notices. No external runtime services without a demonstrated need.

## Candidate status

| Candidate | Scope | Current evidence and decision |
| --- | --- | --- |
| [SurvivorCore](https://github.com/TemujinCalidius/SurvivorCore) | Survival, gathering, crafting, combat, NPCs, loot, quests, inventory and direct trade | v0.10.0 pre-release, MIT, pin `a0133473e3ce93fc805c9faf872cb750df1e11f5`. Official demo builds in [CI run 50600016874](https://github.com/RobWin/eldoria/actions/runs/50600016874). Static combat-slice source review done ([evaluation](evaluation/SURVIVORCORE-COMBAT-SLICE.md), [ADR 0016](adr/0016-survivorcore-evaluation.md), Accepted 2026-12-20 as an owner decision on static review only): no upstream tests, no persistence, no per-instance identity, no character selection; hotbar-only reuse implies a second inventory authority. Runtime/gameplay (Studio playtest T02, spike T04) and compatibility not yet executed. Owner decision 2026-12-20 (supersedes the earlier reference-only decision): migrate all SurvivorCore features; code was copied in (Layer 0), is now adopted Eldoria code in `src/shared/SurvivorCore` (MIT attribution kept in the `init.luau` header, `LICENSES/` and `THIRD-PARTY-NOTICES.md`; [ADR 0017](adr/0017-survivorcore-adopted-as-eldoria-code.md)) and was adapted in later layers (Layer 6: `systems/Movement.luau`), see the [migration plan](evaluation/SURVIVORCORE-MIGRATION-PLAN.md). Layers 1 and 2a (Inventory, Mobs, Combat) are the permanent path since 2026-12-20: the feature flags and Eldoria's flag-off inventory, melee and enemy-AI code are removed (revert only via git); persistence is read-only, so saves are OFF and the build must not be released before #12; the flag removal has not run in Studio. Eldoria pure modules (`GridInventory`, `InventorySchema`, `QuickSelect`, `CooldownGate` for the hotbar) stay for now. #12 (persistence authority) and #28 (GridPack gate) stay open. Documented slot/weight inventory is not a verified spatial grid; persistent saves and durability gaps require investigation. |
| [ProfileStore](https://github.com/MadStudioRoblox/ProfileStore) (selected); [Lyra](https://github.com/paradoxum-games/lyra) (not selected) | Persistent profiles, session ownership, migration, trade transactions | Reuse decision (owner, 2026-12-21, [ADR 0019](adr/0019-profilestore-adopted-as-eldoria-code.md)): ProfileStore v1.0.3 (Apache-2.0) is adopted in `src/server/ProfileStore.luau` with an explicit `Start()` lifecycle (modified from upstream, notice in file), unwired; mapping FR-004, FR-014, FR-102, QR-001/002/005/006, BB-032. Lyra's multi-key transaction mechanism is promising but requires loaded records and upstream warns about production readiness. Adoption (wiring) stays pending #12: prove fencing, restart and offline seller recovery; ProfileStore is not automatically a complete marketplace. |
| [GridPack](https://github.com/inurentto/grid-pack), [InventoryMaker](https://devforum.roblox.com/t/inventorymaker-a-framework-to-help-you-create-your-own-inventory-system/3619173), [Stoway](https://github.com/zyn-ic/stoway) | Inventory UI, hotbar, geometry | GridPack archived; reference or reviewed fork only. Prove rectangle/rotation/stack invariants and integration with canonical identity; prefer small pure core if no maintained package qualifies. |
| [ShapecastHitbox](https://github.com/TeamSwordphin/ShapecastHitbox), [FastCast2](https://github.com/weenachuangkud/FastCast2) | Melee/projectile simulation | Evaluate after SurvivorCore; one hit/projectile authority, validate server and lifecycle consumption. FastCast2 reports simulation regression tests; not verified in Eldoria. |
| [SimplePath](https://github.com/ahmicy/simplepath), native PathfindingService, [Roblox NPC Kit](https://create.roblox.com/docs/resources/npc-kit) | NPC navigation/behavior | Prefer native pathfinding and proven SurvivorCore AI; focus helpers only for uncovered needs. ECS only with profiling evidence. Enemies: native pathfinding plus an own small behaviour tree; [Arbor](https://github.com/Axp3cter/Arbor) 2.1.0 was tested and not adopted, reasons in [ADR 0026](adr/0026-give-enemies-a-personality-with-utility-decisions-and-small-behaviour-trees.md). |
| [PlacementService](https://github.com/zblox164/PlacementService), [LibreGrid](https://github.com/completelyhazel/LibreGrid) | Building preview and snapping | Geometry/preview candidates only; ownership, resource spend, persistence and recovery remain authoritative. |
| [React Luau](https://github.com/Roblox/react-luau) OR [Fusion](https://github.com/dphfox/Fusion) | UI | Evaluate current UI and SurvivorCore before selecting exactly one reactive runtime. Native ViewportFrame/UIDragDetector/input where suitable. Interim decision (UI slice U1): `src/client/UiKit.luau` is plain helper functions over native Instances, not Fusion/React/Roact and not a state owner; this does not select the reactive runtime, see [UI design](UI-DESIGN.md). |
| [RbxUtil](https://sleitnick.github.io/RbxUtil/), [Replica](https://github.com/MadStudioRoblox/Replica) | Signals, lifecycle cleanup, typed remotes, state synchronization | Adopt focused modules where justified. Typed remotes are not runtime authorization. One replication owner; avoid premature ECS/network stack. |
| Roblox native feature packages (Core, Missions, Bundles, Season Passes, Engagement Rewards) | Quests, commerce and progression UI | #18 checks source, licenses, data ownership and actual coverage. No overlapping profile ownership or pressure mechanics. |

## Full functional requirement coverage

| FR | Native / library candidate | Eldoria-specific gap / gate |
| --- | --- | --- |
| FR-001 | Avatar Setup, Accessory, HumanoidDescription | Four-race visuals and customization |
| FR-002 | Terrain, SurvivorCore, Missions, NPC Kit | Regions, lore, exploration and encounter design |
| FR-003 | SurvivorCore loot primitives | Run ID, secure-state transition, death/disconnect resolution |
| FR-004 | ProfileStore (selected, unwired); PlacementService/LibreGrid | Plot permissions, cost, persistent upgrades and recovery |
| FR-005 | SurvivorCore, InventoryMaker, current ItemData | One canonical instance, ownership and migration |
| FR-006 | SurvivorCore item use; focused combat libraries if needed | Durability, finite use, recharge and accepted-action invariants |
| FR-007 | SurvivorCore crafting/gathering; AnalyticsService | Gold ledger, recipes, profession rules, sources/sinks |
| FR-008 | SurvivorCore direct trade; ProfileStore (selected, unwired) | Consent, eligibility, durable item and gold conservation |
| FR-009 | DataStore, MemoryStore, MessagingService, ProfileStore (selected, unwired) | Durable listing, escrow, offline seller, retries and recovery |
| FR-010 | MarketplaceService, Shop, Core/Bundles, passes, products | Durable entitlements and transparent product configuration |
| FR-011 | PolicyService and native platform monetization APIs | Eligibility, safe defaults, approved scope |
| FR-012 | AnalyticsService, ConfigService, Experiments | Commit-aware metrics, simulation, versioned config |
| FR-013 | Roblox multiplayer, SurvivorCore combat/AI | Cooperative/PvP rules, personal loot and fairness |
| FR-014 | ProfileStore (selected, unwired) | Save schema, session/fencing, migration, resume |
| FR-015 | SurvivorCore definitions, existing ItemData | Spatial metadata and legacy migration |
| FR-016 | GridPack reference, InventoryMaker | Pure deterministic rectangle/rotation/stack invariants |
| FR-017 | SurvivorCore weight/equipment | Variable container capacity and atomic bag swaps |
| FR-018 | SurvivorCore loot, selected persistence adapter | One transfer/claim authority and secure state |
| FR-019 | Native Tool/Accessory; SurvivorCore equipment | Typed slots, hand rules, atomic swap and stats |
| FR-020 | Roblox rig/attachment APIs, CreatureFactory | Four-race fitting and replication |
| FR-021 | SurvivorCore/Stoway, native inputs | Hotbar references and expedition templates |
| FR-022 | SurvivorCore combat, FastCast2 if justified | Learned spells, mana/charges and accepted actions |
| FR-023 | Native ViewportFrame/input, React Luau OR Fusion | Accessible inventory UX and server revision reconciliation |
| FR-024 | SurvivorCore weight, native movement | Optional balance prototype and no double-counting |
| FR-025 | Rokit/Rojo/pesde/Lune/Luau LSP, native TestService, Systems42 | Reproducible evidence, integration contracts, CI and isolated playtests |

## Ordered work
- P0: #39 establishes test foundation; #40 verifies the already adopted SurvivorCore-derived runtime and closes its remaining integration and conformance gaps; #18 owns the wider evaluation.
- #8/#27 establish item identity and migration. #24–#26 integrate the best proven spatial/equipment/UI primitives. #12 proves ProfileStore (selected, ADR-0019) against the fault matrix before it is wired or any new trade authority exists.
- #4/#5 deliver only missing gameplay gaps. #6 uses native Roblox monetization. #7/#20 use native analytics/config and measured playtests.
- Existing PR #23 includes a format/lint/compile/type-check/unit/build pipeline and a separate pinned SurvivorCore build. Do not treat the PoC artifact as a complete playable Eldoria build.

## Reproduce the isolated SurvivorCore PoC

Run the following from the repository root after `rokit install`. The external source remains under ignored `.evaluation/` and is not included in the game.

```sh
git clone https://github.com/TemujinCalidius/SurvivorCore.git .evaluation/survivorcore
git -C .evaluation/survivorcore checkout --detach a0133473e3ce93fc805c9faf872cb750df1e11f5
rojo build .evaluation/survivorcore/demo.project.json --output builds/survivorcore-demo.rbxl
```

Create the builds directory first. Alternatively download the CI artifact. Open it only in disposable Studio with production data disabled. Record gather→craft→equip→fight→loot→trade results, runtime failures, extension seams, actual test evidence and decision in #40. Upstream code is not executed during the CI build.

Sources: [Roblox external tools](https://create.roblox.com/docs/projects/external-tools), [pesde manifest](https://docs.pesde.dev/reference/manifest/), [SurvivorCore release](https://github.com/TemujinCalidius/SurvivorCore/releases/tag/v0.10.0), [Lyra Store](https://paradoxum-games.github.io/lyra/api/Store/), [TestService](https://create.roblox.com/docs/reference/engine/classes/TestService), [StudioTestService](https://create.roblox.com/docs/reference/engine/classes/StudioTestService), [Open Cloud](https://create.roblox.com/docs/cloud/reference/features/luau-execution). See [requirements](PRD.md), [solution strategy](SOLUTION-STRATEGY.md#sol-010), [quality goals](QUALITY-GOALS.md), and [issue traceability](REQUIREMENTS-TRACEABILITY.md).


Current adoption is governed by ADR-0017 and [architecture review](evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md). Candidate libraries are evaluated against the current single owner, not added alongside it.

## Settlement module (issue #2; wired session-only, provisional)
`src/shared/Eldoria/Settlement.luau` (tests: `tests/shared/SettlementCases.luau`) is a reuse-gate decision for the settlement stash and first upgrade: a small pure rule module, no new framework, state owner or dependency. It is called only by the session-only settlement chest (`SettlementSession`, Studio UNVERIFIED) and commits to no persisted format until #12 and #24/#30 are decided.
- Contract: `deposit`, `withdraw`, `upgrade`, `normalize`, `validate`, `migrate`; count-table inventory in, fresh copies out (`migrate` shares unrelated nested profile tables by reference), both authorities updated together or neither; revision check plus a ledger of the last 32 outcomes for idempotent replays (opId scoped per player by the caller).
- Limits: no session lock or fencing (belongs to #12; ProfileStore selected but unwired, ADR-0019), no carrying-capacity check on withdraw, an evicted opId can be applied again, save writes stay OFF.
- Owner decisions: the first upgrade is the workbench level (1 to 2: Wood 10 + Stone 5 + 3 gold; 2 to 3: Stone 15 + Herb 5 + 6 gold; test values of 2026-12-25); deposits are blocked by default and only accept items the caller's policy attests as already secured; the stash holds 20 stacks.
- Gold (2026-12-25, session-only): the existing item `BanditCoin` is reused as gold, display name "Gold". No second coin, wallet or currency module was added; a durable currency stays with #10 and #12.
