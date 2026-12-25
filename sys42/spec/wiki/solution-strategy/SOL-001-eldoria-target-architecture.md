---
id: "SOL-001"
type: "solution-strategy"
title: "Eldoria target architecture"
status: "draft"
created: "2026-12-19"
updated: "2026-12-25"
sources: ["[[SRC-001-eldoria-vision-and-prd-baseline]]","[[SRC-003-inventory-equipment-and-loadout-concept]]","[[SRC-004-reuse-research-and-automated-verification-evidence]]","[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]","[[SRC-006-repository-architecture-and-model-inventory-baseline]]","[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: []
tags: ["solution-strategy"]
drivers: ["[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-005-reject-unauthorized-gameplay-mutations]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-008-safely-change-balancing-configuration]]","[[QR-009-protect-data-and-public-documentation]]","[[GOAL-002-enjoy-repeatable-expeditions]]","[[GOAL-003-develop-a-sustainable-item-economy]]","[[GOAL-004-enable-trustworthy-player-exchange]]","[[GOAL-005-earn-voluntary-fair-revenue]]","[[GOAL-006-maintain-reliable-and-extensible-gameplay]]","[[QR-010-preserve-inventory-invariants-and-atomic-swaps]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]","[[GOAL-007-reduce-reimplementation-and-regression-risk]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]","[[GOAL-008-understand-the-first-adventure]]","[[GOAL-009-enjoy-responsive-skill-based-combat]]","[[GOAL-010-reward-curiosity-and-exploration]]","[[GOAL-011-make-carrying-choices-meaningful]]","[[GOAL-012-enable-distinct-viable-equipment-builds]]","[[GOAL-013-reward-crafting-and-settlement-progression]]","[[GOAL-014-let-players-resume-with-confidence]]","[[GOAL-015-make-essential-gameplay-accessible-across-inputs]]","[[GOAL-016-keep-item-trading-trustworthy]]","[[GOAL-017-make-product-decisions-discoverable]]","[[GOAL-018-keep-essential-progression-free]]","[[QR-015-first-session-comprehension]]","[[QR-016-responsive-combat-feedback]]","[[QR-017-playable-client-frame-rate]]","[[QR-018-durable-recovery-of-confirmed-progress]]","[[QR-019-safe-free-player-progression]]","[[QR-020-discoverable-published-requirements]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-023-extend-content-without-duplicating-gameplay-rules]]","[[QR-024-bound-simulation-work-under-load]]","[[QR-025-reconcile-replicated-views-after-network-disruption]]"]
decisions: ["[[DR-001-adopt-systems42-in-the-game-repository]]"]
state: "target"
superseded-by: 
---

# Eldoria target architecture

## Strategy

## SOL-001
### Expedition, settlement and persistence
Drivers: FR-003/004/013/014, QR-001/002/005/006. Reuse existing inventory and profile. A server-owned run state machine uses stable run/operation IDs and competing terminal transitions for extraction and death. Keep secured and unsecured ownership distinct; persist checkpoints and deterministic recovery. Logout never secures loot. Per-profile mutation and deduplication commit together where supported. Preserve and migrate saves; validate session ownership; storage and upgrades consume authorized secured value only. Studio owns world and unmapped assets, Rojo owns mapped source.
Verification: transition/conservation tests, migration fixtures, failure injection, solo/two-client Studio playtests (#1–#3).

## SOL-002
### Item lifecycle, crafting and economy
Drivers: FR-005–007, QR-001/004/005. Data-driven definitions plus stable unique instances or stacks; ownership, provenance, rarity, secured and trade eligibility. One server mutation boundary validates accepted actions before decrementing durability, charge or consumable. Distinguish broken repairable, finite-use removal, rechargeable and permanent cosmetic items. Integer gold ledger distinguishes transfers and sources/sinks. Recipe inputs and outputs commit together with capacity and profession checks. Avoid duplicating current inventory and crafting.
Verification: migration, replay, invalid-action, conservation, salvage-loop and free progression tests (#4, #8–#11).

## SOL-003
### Recoverable trading and marketplace
Drivers: FR-008/009, QR-001/002/005. DataStore updates are per key, not cross-profile atomic. Define durable journal, immutable terms, reservations, per-participant deduplication, session/fencing checks and reconciliation owner. Prove commit/compensation model with failure injection before enabling trading. Direct trade requires both players confirm identical revision. Cross-server listings are durable; MemoryStore optional transient index, MessagingService notification hint; revalidate at purchase. Offline settlement and cancellation are recoverable. Earned and bought gold (separate balances; ADR 0018 amendment 2026-12-25); trades involving paid gold or items need IsPaidItemTradingAllowed for both players; unknown eligibility fails closed.
Verification: faults after every durable write, concurrent purchase/cancel, stale index and restart/two-server tests (#5, #12–#14).

## SOL-004
### Native Roblox commerce and fair purchases
Drivers: FR-010/011, QR-002/003/004/009. Use approved MarketplaceService, native Shop, Developer Products and passes. Show actual applicable prices and precise contents, usage and duration. Prefer cosmetics and noncompetitive benefits. Persist grant/receipt together or via recoverable journal; acknowledge only after durable grant. Never trust client purchase notifications. PolicyService gates restricted actions; transfers do not imply an approved Robux item market. Sales disabled until approved.
Verification: receipt replay/failure/reconnect, policy mocks, free progression and authorized development tests (#6, #15–#17).

## SOL-005
### Reuse, telemetry and live balancing
Drivers: FR-012, QR-006–009. Inspect official feature packages and current code; adopt only proven compatible functionality, with a single profile owner. Prefer AnalyticsService post-commit events, bounded best effort, no sensitive payloads. Evaluate ConfigService/Experiments; validate versioned bounded settings and rollback without corrupting existing entitlements. Seeded simulations and device/playtest baselines inform balance. No spending-pressure experiments.
Verification: isolated PoC, event mapping and failure, config rollback, simulations and multiplayer measurements (#7, #18–#20).

## SOL-006
### Requirements engineering and publication
Drivers: QR-007/009. Use pinned upstream Systems42 and dashboard under sys42; preserve root agent rules and Rojo boundary. Maintain a single requirement authority: existing Vision/PRD pending migration; typed draft wiki is a reviewed projection. GitHub issue comments hold mutable checklists. Validate schema and all trace links in CI. A public repository and public Pages are permitted after review of history, assets and secrets; no player data or unlicensed content. Static docs deployment is distinct from Roblox publishing.
Verification: clean checkout, upstream lint, trace checks, static export, public repository and Pages approval (#21).


See the [linked strategy document](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md).


## SOL-007
### Spatial inventory and durable container ownership
Drivers: FR-015–018, QR-001/002/005/010. Extend the existing ItemData and profile schema with typed definitions, stable instance/stack IDs and one canonical location. Pure Luau grid algorithms handle rectangular occupancy, 90-degree rotation, deterministic row-major auto-placement and stack limits. Server operations use validated ownership, expected revision and replay IDs; plan the entire mutation before committing. A rejected operation leaves source and destination unchanged. Migrate count-based saves once, reconcile existing Tool representations and preserve unplaceable legacy items in a recoverable overflow stash. Equipable backpacks derive capacity from server-owned gear; no nested bags. Stash and loot transfers share the same ownership contract; securing loot remains #3's responsibility. Cross-profile transaction recovery stays #12.
Verification: migration fixtures, seeded grid invariants, full capacity, concurrent claims, replay and reconnect tests (#24, #27–#30).

## SOL-008
### Equipment, visual representation, quick access and magic
Drivers: FR-019–022, FR-003/014, QR-001/004/005/011. Equipment maps item IDs to typed slots; two-handed gear reserves both hand slots without duplicating identity. Plan displaced items into valid containers before committing a swap. Derive damage/protection from canonical instances; use #9's existing lifecycle contract. Roblox Tools and Accessories are derived presentation, not inventory authority. Fit assets to race rigs/attachments and reconcile visuals after respawn. Hotbar and loadout templates are references, not extra storage. Store learned spells separately from selected slots, use accepted-action mana/charge/scroll consumption and keep expedition ownership/risk under #1/#3.
Verification: slot compatibility, four-race screenshot matrix, two-client replication, stale references, finite spell uses and end-to-end expedition playtests (#25, #31–#35).

## SOL-009
### Accessible UI and optional carrying constraints
Drivers: FR-023/024, QR-006/010/011/012. Use a responsive desktop grid/equipment/details view and touch tabs with tap-to-act and gamepad focus. Local placement previews are not authoritative; reconcile snapshots/revisions and show rejection reasons. Use native ViewportFrame and input/drag facilities where suitable; compare actual item state, remaining uses and size. Start with grid limits only, then prototype optional weight/specialty bags behind a disabled-by-default flag and adopt only after playtest evidence. Keep balancing in #20, and avoid competing inventory/UI systems.
Verification: supported device task completion, rejected/out-of-order updates, screenshot review, deterministic weight thresholds and optional-feature decision (#26, #36–#38).


## SOL-010
### Reuse-first architecture and automated verification
Drivers: FR-025, QR-007/013/014 and every gameplay requirement. Prefer Roblox-native services for payments, physics, data, rendering and analytics; then an existing tested implementation, then a focused reusable library, then only missing Eldoria-specific rules. SurvivorCore-derived MIT source is adopted under ADR-0017; selected gameplay systems are active through the server port. The pinned upstream demo remains an isolated comparison; do not introduce a second authority. Verify real runtime behavior in disposable Studio. ProfileStore is the selected persistent authority (ADR-0019, 2026-12-21) and is present unwired; Lyra is not selected. Wiring it requires the #12 fault-injection evidence. Evaluate grid/placement, UI, hit detection, pathfinding and replication libraries only for evidenced gaps. Native Tool/Accessory/ViewportFrame are presentation, not ownership. Keep one authoritative item, profile, combat and replication path; protect secure-loot, gold and receipt invariants. Use the existing Rokit pins and pesde manifest for reviewed dependencies; commit a lockfile and appropriate Rojo mapping on adoption, not generated packages. Lune executes deterministic tests against actual source; strict type checking covers portable test contracts initially; Rojo builds code and an isolated TestService test place. Native engine execution, StudioTestService multiplayer and Open Cloud require separate authorized test environments. Never publish or test production data automatically.
Verification: clean CI, pin/lock review, candidate PoCs, contract/failure tests, native and device playtests where applicable. See [reuse strategy](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/REUSE-STRATEGY.md), [test strategy](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/TEST-STRATEGY.md), #18, #39 and #40.


## SOL-011
### Discoverable specification and measurable product acceptance
Drivers: GOAL-008–018, FR-026–055, QR-015–021. Decompose broad features into independently verifiable requirements with concrete acceptance cases and explicit parent, goal and delivery links. Keep each goal's metric singular, with proposed target and horizon; do not invent measured baselines. Use existing native Systems42 search rather than a fork: curated topic tags, domain-term aliases and bilingual synonyms enrich the generated index. Validate expected tags, alias groups, requirement IDs and search links on export and anonymous deployment. Use formative playtests, reproducible device/network scenarios and failure matrices to evaluate the product criteria. Targets remain proposals until reviewed; no changes to live gameplay, monetization or production data.
Verification: schema/traceability validation, search-index checks and actual published HTTP smoke checks; gameplay evidence remains in linked issues.


## SOL-012
### Observable architecture and model/dependency ownership
Drivers: FR-020/025/045/055, QR-007/011/013/014/020. Record current code, model factories, Studio-owned assets and engineering dependencies as typed building blocks; distinguish target responsibilities from current implementations. Native Systems42 parent/uses relationships generate white-box projections. Track exact dependency pins, isolate candidate PoCs, and preserve a single runtime authority. Catalog procedural model IDs, variants, item definitions and current source locations without counting them as approved meshes; inventory actual Studio asset IDs, provenance and review evidence before claiming completeness. See [model inventory](https://github.com/RobWin/eldoria/blob/main/docs/MODEL-INVENTORY.md) and [dependencies](https://github.com/RobWin/eldoria/blob/main/docs/DEPENDENCIES.md).


## SOL-013
### Modular game architecture and lifecycle
Drivers: FR-025, QR-007/013/014/022/023. Use explicit server/client composition roots, capability modules, narrow engine adapters and lifecycle cleanup. Use data-driven stable definitions and runtime identities independent of visual assets. Extract existing code incrementally, preserve Studio ownership and use reuse gates before replacement. ADR-0004/0006/0007/0012/0015. Target blocks BB-038 and BB-042.

## SOL-014
### Authoritative commands, abilities and replication
Drivers: FR-030/031/038/41/44/48/50, QR-005/010/016/021/025. Validate runtime intent at a bounded server command boundary, plan critical state mutations before commit and use explicit activation/cost/cooldown/effect contracts for combat and spells. Replicate owner-scoped authoritative state with revisions and recovery; predict presentation only. Separate active state from durable acknowledged progress. ADR-0005/0009/0010/0011. Target blocks BB-039, BB-041, BB-030/032/034.

## SOL-015
### Bounded simulation, NPC behavior and scalable worlds
Drivers: FR-002/013/032, QR-016/017/022/024. Use native engine phases, event-driven discrete state and bounded scheduled work. Compose reusable entity capabilities and explicit FSMs; use native pathfinding and streaming. Measure representative scenarios before considering ECS, behavior trees, pooling, parallelism or custom networking. ADR-0007/0008/0013/0014. Target block BB-040.

See [implementation guide](https://github.com/RobWin/eldoria/blob/main/docs/GAME-ARCHITECTURE-PATTERNS.md). All strategies are target decisions; no gameplay code or production dependencies are added by the documentation PR.

**Decisions:** [[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]], [[DR-003-validate-commands-at-the-authoritative-server-boundary]], [[DR-004-separate-data-driven-content-from-runtime-identity]], [[DR-005-prefer-component-composition-before-adopting-ecs]], [[DR-006-use-engine-scheduling-with-bounded-simulation-work]], [[DR-007-use-a-shared-lightweight-ability-and-effect-model]], [[DR-008-keep-transient-simulation-separate-from-durable-player-state]], [[DR-009-replicate-authoritative-state-with-bounded-prediction]], [[DR-010-treat-assets-as-replaceable-prefabs-with-reviewed-provenance]], [[DR-011-use-state-machines-before-complex-npc-planners]], [[DR-012-stream-worlds-and-profile-before-optimizing]], [[DR-013-use-deterministic-gameplay-tests-and-isolated-engine-verification]]

**Target building blocks:** [[BB-038-runtime-bootstrap-and-lifecycle-composition]], [[BB-039-authoritative-command-boundary]], [[BB-040-component-simulation-and-npc-state-machines]], [[BB-041-client-state-projection-and-reconciliation]], [[BB-042-validated-content-and-asset-definition-registry]]


## SOL-016
### Converge adopted SurvivorCore code on Eldoria's architecture
Drivers: FR-025, QR-001/010/013/014/018/021–025. ADR-0017 adopts the code, not a separate runtime owner. Keep BB-029 as an upstream comparison, boot selected systems through BB-044 and converge current BB-043–055 on target BB-038–042 incrementally. Preserve one inventory/combat authority, separate public definitions and server-private code, remove unused remote registration, require atomic mutations, bounded commands, and explicit lifecycle. Existing Lune guard tests and scratch-place melee runs are partial evidence; add native engine and multiplayer tests. Release remains blocked on persistence v2 and durable reward handling (#12); do not enable trading or purchases. See [review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
