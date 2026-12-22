# Architecture

## Current source-of-truth boundary

| Content | Current authority | Repository representation |
| --- | --- | --- |
| Luau scripts | Git + Rojo while connected | `src/` and `default.project.json` |
| World geometry, terrain, Studio-authored models and layout | Roblox Studio place | `Eldoria-original.rbxl` baseline; future Studio versions/snapshots |
| External Roblox assets | Roblox asset service plus asset catalog | IDs and metadata still require audit |
| Toolchain and CI | Git | `rokit.toml`, config files, workflows |

This is a partially managed Rojo workflow, aligned with Roblox's current guidance for teams that want code in Git while continuing to edit levels and art in Studio. The Rojo build validates the mapped code, but it does not reconstruct the complete world.

## Runtime areas

- **ServerScriptService**: inventory, harvesting, crafting, equipment, combat, enemies, race selection, loot, pickups, day/night, and persistence.
- **ReplicatedStorage.Eldoria**: shared item/race definitions and creature factory; remotes currently live in the Studio place snapshot.
- **ServerStorage**: art direction and server-side visual asset access.
- **StarterPlayerScripts**: inventory/crafting UI, race selection, and weather presentation.
- **Workspace**: Greenvale environment and POIs in Studio; not yet managed by Rojo.

## Boundaries and risks

The initial source is a set of existing scripts, not a completed modular rewrite. Remote validation, persistence guarantees, yielding behavior, concurrent requests, and asset ownership need review. Avoid changing these behaviors without focused issues, tests, and playtest evidence.

## Evolution path

1. Establish a clean source-to-place synchronization round trip on a disposable copy.
2. Inventory all instance trees, asset IDs, and external dependencies.
3. Decide per world component whether it stays Studio-managed, becomes a versioned package, or moves into Rojo.
4. Only then consider expanding Rojo to models or terrain. Keep a clean backup and review syncback dry runs; current Rojo Syncback has important binary and terrain limitations.

## Planned economy and platform integration

These are target capabilities, not claims about existing code. See [PRD](PRD.md) and epics [#4](https://github.com/RobWin/eldoria/issues/4)–[#7](https://github.com/RobWin/eldoria/issues/7).

- **Item lifecycle and inventory:** extend current shared definitions and server-owned item operations, with stable instance IDs and explicit rules for durability, use, repair, ownership and secured state.
- **Economy:** integer gold balances, operation IDs and explicit sources/sinks; deterministic conservation tests.
- **Trade and marketplace:** per-profile DataStore updates do not form an atomic multi-profile transaction. Evaluate a durable transaction state machine, reservations, idempotent application and reconciliation before enabling trading. MemoryStore may index listings; MessagingService may notify servers; neither is the durable authority. The only MemoryStore use today is the temporary transit record between places ([ADR 0024](adr/0024-temporary-transit-store-between-places.md)).
- **Purchases:** MarketplaceService and official Roblox catalog/shop flows; durable idempotent receipt fulfillment tied to profile persistence. PolicyService checks where applicable. No unapproved Robux exchange. See [ADR 0018](adr/0018-monetization-policy.md); PolicyGate is a pure policy module only, not a live shop or receipt integration.
- **Telemetry and configuration:** prefer AnalyticsService and evaluate ConfigService/Experiments; validate config versions and rollback. Telemetry failure must not invalidate committed gameplay.
- **Reuse:** inspect official feature packages and current code before adoption. Keep one owner of persistence and avoid overlapping systems. No external infrastructure without an evidenced requirement.

## Requirements and architecture governance

Use [Systems42](https://systems42.org/) as integrated in [#21](https://github.com/RobWin/eldoria/issues/21), using [Robotelos-Arc](https://github.com/robotelos/robotelos-arc) as a methodological reference. Prefer the in-repository integration in [ADR-0003](adr/0003-systems42.md); compare a separate architecture repo if needed. Keep Vision, PRD and accepted ADRs authoritative initially, with typed wiki pages as a traceable projection and GitHub issues as delivery authority. If adopting the wiki as the canonical source later, explicitly migrate rather than maintain conflicting documents. Use provenance, stable IDs, quality scenarios, requirement-to-test traceability, and upstream method validation. Respect CC BY-SA method attribution and review public documentation and assets before publication. Routine asset and gameplay changes should not require unnecessary architecture artifacts.


See [target solution strategy](SOLUTION-STRATEGY.md), [quality goals](QUALITY-GOALS.md), and [requirements traceability](REQUIREMENTS-TRACEABILITY.md).


## Inventory and equipment architecture (target)

Extend existing ItemData, inventory mutations and profile persistence rather than building a parallel inventory. Item definitions and instance/location contracts, pure grid algorithms, atomic server mutation and typed equipment slots are canonical. Tool/Accessory instances and client UI are derived representations. Hotbar and loadout entries reference existing items. See [inventory design](INVENTORY-DESIGN.md) and [SOL-007–009](SOLUTION-STRATEGY.md#sol-007).


## Reuse-first architecture and quality gates (target)

Prefer native services, then a coherent proven gameplay slice, then focused libraries, then only missing domain logic. SurvivorCore v0.10.0 is adopted Eldoria code in `src/shared/SurvivorCore` (owner decision 2026-12-20, ADR 0017, MIT attribution kept; migration per [plan](evaluation/SURVIVORCORE-MIGRATION-PLAN.md)). Layer 1 maps only `src/shared/SurvivorCore` as `ReplicatedStorage.SurvivorCore`, excluding `client/` and `ToolEquip`. Its Inventory, Mobs, Combat, Crafting, Harvesting, Progression, Achievements, Quests, SurvivalStats and Movement are selected current systems; the first three own inventory, enemy AI and melee (no feature flags; owner decision 2026-12-20), booted by the port `EldoriaSurvivorCorePort` required from `EldoriaServer`; a failed boot halts the server with `error()`, and reverting is only possible via git. Persistence is read-only: saves are OFF and the build must not be released before persistence v2 (#12). The flag removal has not run in Studio. ProfileStore is the selected persistence store (owner decision 2026-12-21, [ADR 0019](adr/0019-profilestore-adopted-as-eldoria-code.md)); its code is adopted in `src/server/ProfileStore.luau` with an explicit `Start()` lifecycle (modified from upstream) and is unwired, so saves stay OFF. Lyra is not selected. Transaction safety (#12 fault matrix) must be proven before it is wired and before any trade. Keep single authority for inventory, profiles, combat outcomes and state replication. Use reviewed adapters around replacement boundaries, not a second framework runtime. See the [complete FR-001–025 reuse matrix](REUSE-STRATEGY.md) and [SOL-010](SOLUTION-STRATEGY.md#sol-010).

CI now runs actual catalog regression tests in Lune and builds a separate native TestService place. Static checking of legacy Studio-dependent code and full native/multiplayer execution remain work under #39; only executed evidence may mark requirements verified. Preserve the existing Studio-owned world. No test scripts or candidate sources map into production.


## Source-backed building block view

The Systems42 ARC42 view now projects the block hierarchy and dependencies from typed pages, not an independently maintained diagram. `current` means source/configuration exists; `target` means proposed capability. Existing responsibilities inside EldoriaServer are logical sub-blocks, not extracted services.

| ID | Building block | State | Location |
| --- | --- | --- | --- |
| BB-001 | Eldoria game and engineering | current | Repository root; default.project.json; Eldoria-original.rbxl |
| BB-002 | Roblox client presentation | current | src/client/ |
| BB-003 | Roblox server gameplay | current | src/server/ |
| BB-004 | Shared definitions and procedural models | current | src/shared/Eldoria/ |
| BB-005 | Studio-owned world and runtime objects | current | Eldoria-original.rbxl; Workspace; unmapped Studio descendants |
| BB-006 | Visual asset intake and model library | current | src/server_storage/EldoriaAssets/; EldoriaArtDirection.luau |
| BB-007 | Engineering and documentation | current | rokit.toml; pesde.toml; package.json; .github/workflows; sys42/ |
| BB-008 | Inventory and crafting UI | current | src/client/EldoriaClient.client.luau |
| BB-009 | Race selection UI | current | src/client/EldoriaRaceUI.client.luau |
| BB-010 | Client weather effects (rain; reads WeatherState attributes) | current | src/client/EldoriaWeatherFX.client.luau |
| BB-011 | Gathering and crafting (crafting authority: SurvivorCore Crafting via Port.startCrafting/Port.craft, recipes from ItemData.Recipes through Adapter.toRecipeDefs; vendor craft remote never created; harvesting authority: SurvivorCore Harvesting via Port.startHarvesting/adoptNode/harvest, prompt mode only, HarvestSwing destroyed) | current | src/server/EldoriaServer.server.luau: setupNode, CraftRequest, UseItemRequest; src/server/EldoriaSurvivorCorePort.luau |
| BB-012 | Combat and enemy spawning | current | src/server/EldoriaServer.server.luau: onToolAdded, makeEnemy, spawnDefs |
| BB-043 | Interim quick-select hotbar (issue #33 slice, session-only, no SurvivorCore code) | current | src/shared/Eldoria/QuickSelect.luau; CooldownGate.luau; src/server/EldoriaHotbar.server.luau; src/client/EldoriaHotbar.client.luau; remotes ReplicatedStorage.Eldoria.HotbarRemotes (runtime) |
| BB-013 | Legacy inventory and equipment | current | src/server/EldoriaServer.server.luau: inventories, addItem, removeItem, makeToolInstance |
| BB-014 | Race application | current | src/server/EldoriaRaceSystem.server.luau |
| BB-015 | Loot chests and resource pickups | current | src/server/EldoriaLootChests.server.luau; src/shared/Eldoria/ChestPlacement.luau; src/server/GroundProbe.luau; src/server/EldoriaPickups.server.luau |
| BB-016 | Player persistence baseline | current | src/server/EldoriaPersistence.server.luau |
| BB-017 | Day night and weather (server composition root) | current | src/server/EldoriaDayNight.server.luau; src/server/WeatherService.luau |
| BB-018 | Item and recipe model | current | src/shared/Eldoria/ItemData.luau |
| BB-019 | Remote and bindable contracts | current | ReplicatedStorage.Eldoria.Remotes; ServerStorage bindable events |
| BB-020 | Race data model | current | src/shared/Eldoria/RaceData.luau |
| BB-021 | Playable character visual prototypes | current | src/shared/Eldoria/CreatureFactory.luau: ApplyRaceAppearance; EldoriaArtDirection.luau |
| BB-022 | Creature model factory and archetypes | current | src/shared/Eldoria/CreatureFactory.luau: ENEMY_TEMPLATES, BuildEnemy; src/server/EldoriaServer.server.luau |
| BB-023 | Approved asset lookup and attachment contract | current | src/server_storage/EldoriaAssets/AssetLibrary.luau; ImportGuide.luau |
| BB-024 | Weapon tool and item visual prototypes | current | src/server/EldoriaServer.server.luau: makeToolInstance; ItemData |
| BB-025 | World props and pickup visuals | current | src/server/EldoriaLootChests.server.luau; src/server/EldoriaPickups.server.luau |
| BB-026 | Local Blender asset pipeline | current | tools/assets.mjs; tools/blender_asset.py; tools/glb.mjs; assets/specs/demo-crate.json |
| BB-027 | Roblox toolchain and automated tests | current | rokit.toml; pesde.toml; tests/; tests.project.json; .github/workflows/ci.yml |
| BB-028 | Systems42 specification and Pages | current | sys42/; scripts/setup-systems42.py; scripts/build-systems42-site.py; .github/workflows/systems42-pages.yml |
| BB-029 | SurvivorCore isolated evaluation | current | .github/workflows/reuse-poc.yml |
| BB-044 | SurvivorCore Layer 1 inventory port (permanent, no flag; Inventory system only; saves OFF until #12; flag removal not run in Studio) | current | src/shared/Eldoria/SurvivorCoreAdapter.luau; src/server/EldoriaSurvivorCorePort.luau; src/shared/SurvivorCore (ReplicatedStorage.SurvivorCore) |
| BB-045 | SurvivorCore Layer 2 melee combat and mobs (permanent, no flag; Mobs + Combat only; all 14 enemy archetypes adopted, failed adoption disables the spawn; Eldoria keeps loot; Eldoria's own melee and enemy AI deleted; bow remotes only in Studio via BowConfig, Lune-tested, not run in Studio, SC-03 open; flag removal not run in Studio) | current | src/server/EldoriaSurvivorCorePort.luau: startCombat, adoptEnemy; src/shared/Eldoria/BowConfig.luau; src/shared/Eldoria/SurvivorCoreAdapter.luau; src/client/EldoriaCombat.client.luau; src/server/EldoriaServer.server.luau |
| BB-046 | Client combat hit feedback (presentation only: Highlight flash, damage numbers, particles, own-damage vignette/shake, hitstop; derived from Humanoid health drops; no new remotes; unverified in Studio) | current | src/client/EldoriaHitFeedback.client.luau; src/shared/Eldoria/HitFeedback.luau; docs/COMBAT-FEEDBACK.md |
| BB-047 | SurvivorCore Layer 3c progression and achievements (Progression + Achievements only via Port.startProgression; Eldoria defs strictly validated against real kill/craft/gather/use counters, any rejection halts boot; vendor toast off, unlocks use Eldoria notify, vendor Notify remote destroyed; item:use emitted after successful removal; session-only AchievementState attribute, saves OFF until #12; no XP or level system; J panel; unverified in Studio) | current | src/server/EldoriaSurvivorCorePort.luau: startProgression, itemUsed; src/shared/Eldoria/AchievementDefs.luau; src/shared/Eldoria/SurvivorCoreAdapter.luau; src/client/EldoriaAchievements.client.luau |
| BB-048 | SurvivorCore Layer 4A central inventory sync (one Hooks "inventory:changed" listener via Port.onInventoryChanged; mark dirty, one task.defer flush per player; skips players without inventory, unchanged projections (Port.notePushed from syncInventory) and changes during Port.replace; pushes through EldoriaServer's existing syncInventory; failed registration halts boot; unverified in Studio) | current | src/server/EldoriaSurvivorCorePort.luau: onInventoryChanged, notePushed, replace, forget; src/shared/Eldoria/SurvivorCoreAdapter.luau: projectionEquals, newInventorySync; src/server/EldoriaServer.server.luau: syncInventory |
| BB-049 | SurvivorCore Layer 4B quests (Quests only via Port.startQuests after progression and the 4A sync; Eldoria QuestDefs strictly validated by Adapter.toQuestDefs: no requires, no turn-in, autoStart, non-empty vocabulary targets, registered reward items with counts <= 10; vendor defs carry empty rewards, Eldoria pays on quest:completed via Port.add once per UserId and quest (Adapter.payQuestReward guard), a reward that does not fit is refused all-or-nothing (G2b-2b-1), reported in `payout.missing` and kept nowhere; a ground bag spill follows in G2b-2b-3; vendor toast off, QuestAccept/QuestTurnIn/Notify destroyed; no quest-giver component; read-only L panel on the session-only QuestLog attribute; cross-server rejoin re-pays until #12; unverified in Studio) | current | src/server/EldoriaSurvivorCorePort.luau: startQuests; src/shared/Eldoria/SurvivorCoreAdapter.luau: toQuestDefs, newQuestRewardGuard, payQuestReward; src/shared/Eldoria/QuestDefs.luau; src/client/EldoriaQuests.client.luau; src/server/EldoriaServer.server.luau |
| BB-030 | Canonical item inventory and equipment domain | target | Target extraction from EldoriaServer; no separate module yet |
| BB-031 | Expedition and settlement progression | target | Target capability; existing world and persistence baseline |
| BB-032 | Persistent profile and transaction boundary | target | Target replacement boundary for EldoriaPersistence |
| BB-033 | Economy trade and optional commerce | target | Target domain; issues #4–#17 |
| BB-034 | Ranged combat magic and ability lifecycle | target | Target modules after reuse evaluation |
| BB-035 | Production mesh and animation catalog | target | assets/source/; assets/specs/; reviewed Studio asset folders |
| BB-036 | Responsive spatial inventory and equipment UI | target | Target evolution of EldoriaClient |
| BB-037 | Quest and encounter progression | target | Target quest and progression capability |
| BB-050 | Client melee animation controller (sword/axe combo steps; presentation only, PC mouse via Tool.Activated; SurvivorCore remains the damage authority; hitDelay gates when CombatSwing is sent; no animation ids exist yet, so sword/axe steps flagged procedural run one client-side procedural driver (MeleePoseDriver samples the R15 pose data in MeleePoseData; src/client/CharacterJointWriter.luau is the one per-character joint writer that writes the joint Transforms, behaviour-preserving extraction, issue #68 PR2a, not yet run in Studio; not replicated; soft-falls back to the default slash on non-R15 bodies; run in Studio 2026-12-20/21, see docs/MELEE-ANIMATION.md) and an authored id wins; the pose data (tuned once in a scratch place, unit-validated against MeleeAnimations) is also turned into KeyframeSequences by a Studio-only builder for the user to publish; trail on at TrailOn/Hit, off at TrailOff/End/track stop; Studio-checked with placeholder animations: fake server, then the manual integration scenario against the real SurvivorCore in a scratch place at commit 405e866 and re-run on the committed content 2026-12-20 unpatched; the WaitForChild fallback branch and the strict-assertion removal were not exercised/re-run; buffered-gap margin about 32 ms is an open risk; no real animations or imported models) | current | src/shared/Eldoria/MeleeCombo.luau; src/shared/Eldoria/MeleeAnimations.luau; src/shared/Eldoria/MeleePoseData.luau; src/shared/Eldoria/MeleePoseDriver.luau; src/shared/Eldoria/TrailMarkers.luau; src/client/MeleeAnimator.luau; src/client/EldoriaCombat.client.luau; tools/studio/melee-animation-harness.luau; tools/studio/melee-pose-builder.luau; docs/MELEE-ANIMATION.md |
| BB-051 | SurvivorCore Layer 5A survival stats (HARDCORE MODE ONLY since ADR 0020: normal mode registers Energy only, GameMode.rules(CURRENT).survival gates Hunger/Thirst; Hunger + Thirst only via Port.startSurvival after quests; vendor SurvivalStats ticks/clamps, vendor stat roster and SurvivalConsequences never loaded; strict Adapter.toSurvivalStatDefs; slow drain via Config.override, 60/45 min to empty; reset to full on respawn; non-lethal: Eldoria-owned regen replaces the default Health script, factor 0.25..1 from Adapter.regenFactor, never writes MaxHealth; read-only HUD bars; session-only, saves OFF until #12; food/water consumption follows in 5B; unverified in Studio) | current | src/server/EldoriaSurvivorCorePort.luau: startSurvival; src/shared/Eldoria/SurvivorCoreAdapter.luau: SURVIVAL_STATS, toSurvivalStatDefs, regenFactor, regenStep, survivalFraction; src/server/EldoriaRegen.server.luau; src/client/EldoriaSurvival.client.luau |
| BB-052 | SurvivorCore Layer 5B food and water (three placeholder Consumables, HealAmount 1, no recipes; Hunger/Thirst amounts in SurvivalDefs strictly validated by Adapter.toSurvivalItemDefs at startSurvival, any rejection halts boot; Port.restoreSurvival is the only caller of the vendor clamped delta; UseItemRequest: living check, no-effect refusal via Adapter.wouldHaveEffect (one whole HUD point missing; missing attribute = full), then removal, then itemUsed, heal and restore; only source the Studio-world starter chest, re-granted on rejoin; session-only, saves OFF until #12; obtainability and runtime unverified in Studio) | current | src/shared/Eldoria/SurvivalDefs.luau; src/shared/Eldoria/ItemData.luau; src/shared/Eldoria/SurvivorCoreAdapter.luau: toSurvivalItemDefs, survivalDeltas, survivalMissingPoints, wouldHaveEffect; src/server/EldoriaSurvivorCorePort.luau: survivalItem, restoreSurvival; src/server/EldoriaServer.server.luau: UseItemRequest, starter chest |
| BB-053 | SurvivorCore Layer 6 sprint movement (vendor Movement via Port.startMovement after survival, failure halts boot; one Eldoria change in systems/Movement.luau setWalkSpeed multiplies the vendor speed by the Humanoid attribute EldoriaSpeedMult, which only the port writes from the clamped race WalkSpeedMult (0.5..1.5) on CharacterAdded and RaceId change; a second Eldoria change (race locomotion PR1) adds the helper desiredJumpPower, used by the spawn write and setJumpEnabled, which scales JumpPower by the Humanoid attribute EldoriaJumpMult (the port is the only writer, from the clamped race JumpMult 0.5..1.2; the two attributes are the port's only Humanoid writes, JumpPower stays vendor-only, the gate 0 below MinToJump is unchanged); Energy stat (max 100, rate 0, own allowlist) registered at startSurvival before the stat system starts; conservative Config.override strictly validated (walk 16, sprint 24, exhausted 16, JumpPower 50, free jumps); only the boolean SprintIntent remote kept; LeftShift/L3 client and stamina bar; session-only, never lethal; jump readback and standing jump heights were observed at commit 0ae9524 in a scratch place (Human 7.27, Elf 9.59, Dwarf 5.27, Orc 6.56 studs, mean of 3; ratios 1.32 / 0.725 / 0.903 against JumpPower-squared ratios 1.3225 / 0.7225 / 0.9025). Method: ServerStorage.EldoriaSetRace, not the real SelectRace remote; one player re-assigned per race; standing jumps only. Sprint, Energy and the WalkSpeed/JumpPower readback tolerance (1e-3, NaN-safe) remain unverified in Studio, and the tolerance change itself was not re-measured) | current | src/shared/SurvivorCore/systems/Movement.luau; src/server/EldoriaSurvivorCorePort.luau: startSurvival, startMovement; src/shared/Eldoria/SurvivorCoreAdapter.luau: MOVEMENT_STATS, MOVEMENT_CONFIG, toMovementStatDefs, validateMovementConfig, speedFactor, raceSpeedFactor, jumpFactor, raceJumpFactor; src/client/EldoriaSprint.client.luau; src/server/EldoriaServer.server.luau |

See [model inventory](MODEL-INVENTORY.md), [external dependency inventory](DEPENDENCIES.md), and [Systems42 index](../sys42/spec/index.md). The binary Studio snapshot and live asset catalog have not been independently enumerated.


## Target game architecture and decisions

Use the [game architecture implementation guide](GAME-ARCHITECTURE-PATTERNS.md) as the target design for a modular server-authoritative Roblox game monolith. The authoritative decisions are the canonical ADRs below; Systems42 decision pages mirror them as drafts until review. Existing code remains the baseline and is not represented as compliant. Client presentation, command boundary, gameplay domains, bounded simulation, validated content and Roblox infrastructure adapters have distinct responsibilities. Use explicit lifecycle, composition and stable data IDs rather than deep inheritance or competing state owners. Do not introduce ECS, a universal game loop, microservices, full Unreal GAS or custom netcode by default.

| ADR | Decision | Delivery |
| --- | --- | --- |
| [ADR-0004](adr/0004-use-a-modular-game-monolith-with-explicit-lifecycle.md) | Use a modular game monolith with explicit lifecycle | [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40) |
| [ADR-0005](adr/0005-validate-commands-at-the-authoritative-server-boundary.md) | Validate commands at the authoritative server boundary | [#9](https://github.com/RobWin/eldoria/issues/9), [#12](https://github.com/RobWin/eldoria/issues/12), [#28](https://github.com/RobWin/eldoria/issues/28), [#30](https://github.com/RobWin/eldoria/issues/30), [#31](https://github.com/RobWin/eldoria/issues/31), [#34](https://github.com/RobWin/eldoria/issues/34) |
| [ADR-0006](adr/0006-separate-data-driven-content-from-runtime-identity.md) | Separate data driven content from runtime identity | [#8](https://github.com/RobWin/eldoria/issues/8), [#20](https://github.com/RobWin/eldoria/issues/20), [#27](https://github.com/RobWin/eldoria/issues/27), [#32](https://github.com/RobWin/eldoria/issues/32) |
| [ADR-0007](adr/0007-prefer-component-composition-before-adopting-ecs.md) | Prefer component composition before adopting ECS | [#18](https://github.com/RobWin/eldoria/issues/18), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40) |
| [ADR-0008](adr/0008-use-engine-scheduling-with-bounded-simulation-work.md) | Use engine scheduling with bounded simulation work | [#1](https://github.com/RobWin/eldoria/issues/1), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40) |
| [ADR-0009](adr/0009-use-a-shared-lightweight-ability-and-effect-model.md) | Use a shared lightweight ability and effect model | [#9](https://github.com/RobWin/eldoria/issues/9), [#31](https://github.com/RobWin/eldoria/issues/31), [#33](https://github.com/RobWin/eldoria/issues/33), [#34](https://github.com/RobWin/eldoria/issues/34), [#40](https://github.com/RobWin/eldoria/issues/40) |
| [ADR-0010](adr/0010-keep-transient-simulation-separate-from-durable-player-state.md) | Keep transient simulation separate from durable player state | [#3](https://github.com/RobWin/eldoria/issues/3), [#8](https://github.com/RobWin/eldoria/issues/8), [#12](https://github.com/RobWin/eldoria/issues/12), [#14](https://github.com/RobWin/eldoria/issues/14), [#16](https://github.com/RobWin/eldoria/issues/16), [#27](https://github.com/RobWin/eldoria/issues/27), [#30](https://github.com/RobWin/eldoria/issues/30) |
| [ADR-0011](adr/0011-replicate-authoritative-state-with-bounded-prediction.md) | Replicate authoritative state with bounded prediction | [#30](https://github.com/RobWin/eldoria/issues/30), [#31](https://github.com/RobWin/eldoria/issues/31), [#33](https://github.com/RobWin/eldoria/issues/33), [#36](https://github.com/RobWin/eldoria/issues/36), [#39](https://github.com/RobWin/eldoria/issues/39) |
| [ADR-0012](adr/0012-treat-assets-as-replaceable-prefabs-with-reviewed-provenance.md) | Treat assets as replaceable prefabs with reviewed provenance | [#27](https://github.com/RobWin/eldoria/issues/27), [#32](https://github.com/RobWin/eldoria/issues/32), [#37](https://github.com/RobWin/eldoria/issues/37) |
| [ADR-0013](adr/0013-use-state-machines-before-complex-npc-planners.md) | Use state machines before complex NPC planners | [#1](https://github.com/RobWin/eldoria/issues/1), [#3](https://github.com/RobWin/eldoria/issues/3), [#40](https://github.com/RobWin/eldoria/issues/40) |
| [ADR-0014](adr/0014-stream-worlds-and-profile-before-optimizing.md) | Stream worlds and profile before optimizing | [#1](https://github.com/RobWin/eldoria/issues/1), [#7](https://github.com/RobWin/eldoria/issues/7), [#32](https://github.com/RobWin/eldoria/issues/32), [#39](https://github.com/RobWin/eldoria/issues/39) |
| [ADR-0015](adr/0015-use-deterministic-gameplay-tests-and-isolated-engine-verification.md) | Use deterministic gameplay tests and isolated engine verification | [#18](https://github.com/RobWin/eldoria/issues/18), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40) |

| ID | Additional target block | Location / state |
| --- | --- | --- |
| BB-038 | Runtime bootstrap and lifecycle composition | Target: server/Bootstrap.server.luau and focused lifecycle modules (target) |
| BB-039 | Authoritative command boundary | Target: server/infrastructure/networking; shared/contracts (target) |
| BB-040 | Component simulation and NPC state machines | Target: server/simulation/components, systems and ai (target) |
| BB-041 | Client state projection and reconciliation | Target: client/controllers and shared/contracts (target) |
| BB-042 | Validated content and asset definition registry | Target: shared/content and server-only content catalogs (target) |


## Runtime conformance and stable IDs (PR #55 onward)

The typed Systems42 IDs BB-038–042 retain their original target meanings. Current migration slices have unique IDs BB-043–058; previous duplicate Markdown IDs are reconciled. The current writer and projections are documented in [SurvivorCore architecture review](evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md). Persistence is read-only and a release blocker. The adopted source is not an immutable vendor dependency or an extra gameplay framework.

| ID | Added current component | Evidence |
| --- | --- | --- |
| BB-054 | Race outfit and environment candidate asset sources | assets/source/; assets/specs/; assets/catalog/roblox-asset-ids.md; assets/studio/eldoria-assets.rbxm; tools/gen/ |
| BB-055 | Pure monetization policy gate | src/server/PolicyGate.luau; tests/shared/PolicyGateCases.luau |
| BB-056 | Pure receipt decision (unwired, mocked store; blocked by #12 for wiring) | src/server/ReceiptLedger.luau; tests/shared/ReceiptLedgerCases.luau |
| BB-057 | Pure product catalog rules (issue #15 slice; unwired, Lune-only tests, blocked by #12/#16) | src/server/ProductCatalog.luau; tests/shared/ProductCatalogCases.luau |
| BB-058 | Race locomotion data (PR1: pure per-race motion tuning profiles and server-side per-race jump power; no client animation yet, see [RACE-MOTION](RACE-MOTION.md); the sys42 page is not written) | src/shared/Eldoria/RaceMotion.luau; tests/shared/RaceMotionCases.luau; src/shared/Eldoria/RaceData.luau: JumpMult; docs/RACE-MOTION.md |
| BB-059 | Grid inventory and capacity gate (ADR 0022; ID and ADR number provisional) | src/shared/Eldoria/GridInventory.luau; src/shared/Eldoria/GridOwner.luau; src/shared/Eldoria/InventoryGate.luau; src/shared/Eldoria/InventoryGrants.luau; src/shared/Eldoria/WorldGrantRules.luau; src/shared/Eldoria/SpillRules.luau; tests/shared/GridInventoryCases.luau; tests/shared/GridOwnerCases.luau; tests/shared/InventoryGateCases.luau; tests/shared/InventoryGrantsCases.luau; tests/shared/WorldGrantRulesCases.luau; tests/shared/SpillRulesCases.luau; tests/shared/InventoryG3aCases.luau; src/server/InventoryCommands.luau; tests/shared/InventoryCommandsCases.luau; src/server/EldoriaServer.server.luau: pushGridSnapshot, InventoryCommand remote wiring |
| BB-060 | Pure telemetry core (issue #19 slice; Lune-only tests; the AnalyticsService adapter and lifecycle root are BB-065, the gameplay hooks BB-070) | src/server/TelemetryEvents.luau; src/server/Telemetry.luau; tests/shared/TelemetryCases.luau |
| BB-065 | Telemetry AnalyticsService adapter and lifecycle root (issue #19 slice 2; adapter and root Lune-tested with fakes only, server script not executed in Lune or Studio, no real AnalyticsService call verified; gameplay hooks are BB-070) | src/server/TelemetryAdapter.luau; src/server/TelemetryRoot.luau; src/server/EldoriaTelemetry.server.luau; tests/shared/TelemetryAdapterCases.luau; tests/shared/TelemetryRootCases.luau |
| BB-070 | Telemetry gameplay hub and event mapping (issue #19 slice 3; TelemetryHub, pure TelemetryGameplay, eight hooks in EldoriaServer, Studio log line at the adapter boundary via TelemetryStudioLog; Lune-tested against a fake AnalyticsService, engine enum test not run, not executed in Studio or a published experience) | src/server/TelemetryHub.luau; src/server/TelemetryGameplay.luau; src/server/TelemetryStudioLog.luau; tests/shared/TelemetryGameplayCases.luau; tests/engine/TelemetryEnumTests.luau |
| BB-061 | Eldoria-owned ground bags (ADR 0021) | src/shared/Eldoria/GroundBagCore.luau; src/server/GroundBagService.luau; tests/shared/GroundBagCoreCases.luau; tests/shared/GroundBagServiceCases.luau |
| BB-062 | Player profile load gate (issue #12 slice 1a: Loading/Ready/Failed per player, bounded retry, 6 s watchdog, Player attributes; read-only, saves OFF; consumers not gated yet, so SC-01/SC-07 stay open; Lune tests plus static wiring scan, no Studio run; see [design note](evaluation/PLAYER-LOAD-GATE.md)) | src/server/PlayerLoadGate.luau; src/server/EldoriaPersistence.server.luau; tests/shared/PlayerLoadGateCases.luau |
| BB-066 | Weather and zone mood definitions (phase 1.1; pure, Lune tests) | src/shared/Eldoria/WeatherDefs.luau; src/shared/Eldoria/ZoneMoodDefs.luau; src/shared/Eldoria/MoodBlend.luau; tests/shared/WeatherDefsCases.luau; tests/shared/MoodBlendCases.luau |
| BB-067 | Server weather service (state attributes; no visual writes) | src/server/WeatherService.luau; tests/shared/WeatherServiceCases.luau |
| BB-068 | Client weather and mood applier (single writer of Atmosphere/Clouds/Brightness; no native test yet) | src/client/WeatherApplier.luau; src/client/EldoriaWeatherApplier.client.luau; tests/shared/WeatherApplierCases.luau |
| BB-069 | Mouse-aim movement and cursor panels (client presentation only: cursor locked and character faces the camera so A/D strafe; released while a panel tagged EldoriaCursorPanel is visible or LeftAlt is held; pure rules in MouseAim; Runtime UNVERIFIED in Studio) | src/client/EldoriaMovement.client.luau; src/shared/Eldoria/MouseAim.luau; tests/shared/MouseAimCases.luau |
| BB-071 | Place roles and realm run entry (hub, realm or sandbox by place id; a realm places characters at SpawnZone markers, starts the gated extraction run, opens the free extraction points and lets a player abort the run or go home; nothing saved; Lune tests and source guards only, UNVERIFIED in Studio) | src/shared/Eldoria/PlaceConfig.luau; src/server/RealmRules.luau; src/server/RealmEntry.luau; src/server/RealmWorld.luau; src/server/GroundProbe.luau; src/server/RealmExit.luau; src/server/ExpeditionWorld.luau; src/client/EldoriaRealmExit.client.luau; tests/shared/PlaceConfigCases.luau; tests/shared/RealmRulesCases.luau; tests/shared/RealmEntryCases.luau; tests/shared/RealmExitCases.luau |
| BB-072 | Stash transit between places (hub gates, teleport with a nonce only, one temporary MemoryStore record per player with single claim, return from a realm, ADR 0024; Lune tests with fakes and source guards only, UNVERIFIED on real servers) | src/server/TransitRecord.luau; src/server/Transit.luau; src/server/TransitWorld.luau; src/server/TravelRules.luau; src/server/HubGates.luau; src/server/RealmReturn.luau; tests/shared/TransitCases.luau |

Ground bags (ADR 0021) are two code components: `src/shared/Eldoria/GroundBagCore.luau` (pure rules) and `src/server/GroundBagService.luau` (server service with injected effects, wired in `EldoriaServer.server.luau`; tests `tests/shared/GroundBagCoreCases.luau`, `GroundBagServiceCases.luau`). Typed ID: BB-061.
