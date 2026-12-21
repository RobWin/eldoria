# Content and motion framework (DRAFT, proposal for owner review)

Status: DRAFT proposal. No ADR number is assigned (the owner assigns it). Nothing in this document is current code:
every "target" below is unbuilt unless a `file:line` says otherwise. Facts carry a `file:line`; everything else is
marked **Synthesis**. Related: [ADR-0006](adr/0006-separate-data-driven-content-from-runtime-identity.md),
[ADR-0012](adr/0012-treat-assets-as-replaceable-prefabs-with-reviewed-provenance.md),
[ADR-0013](adr/0013-use-state-machines-before-complex-npc-planners.md),
[ADR-0017](adr/0017-survivorcore-adopted-as-eldoria-code.md), QR-023 ([QUALITY-GOALS](QUALITY-GOALS.md)),
[CREATURE-DESIGN](CREATURE-DESIGN.md), [GAME-ARCHITECTURE-PATTERNS](GAME-ARCHITECTURE-PATTERNS.md).

## Goal

Adding a race, character, animal or enemy should be: new data entries, a new asset spec, a validation run. No edit to
combat, inventory or movement algorithms. This is QR-023 (a content designer adds a creature using existing
capabilities; invalid references are rejected) and the ADR-0006 rule that a content-only change must not touch
algorithms.

## 1. Problem today

Sourced:

- Race ids are repeated: `RaceData.Races` (`src/shared/Eldoria/RaceData.luau:8`, BB-020), `CreatureFactory.RACE_LOOKS`
  (`src/shared/Eldoria/CreatureFactory.luau:110`), `ArtDirection.Catalog.Races` (`src/server_storage/EldoriaArtDirection.luau:62-63`),
  and on branch `feat/race-locomotion` also `RaceMotion.RACE_IDS` (`src/shared/Eldoria/RaceMotion.luau:54`, worktree
  `race-loco`, read-only).
- Enemy ids are repeated: server archetype tables in `EldoriaServer.server.luau` (e.g. `GOBLIN` at `:620`, `Template`
  string at `:621`), `CreatureFactory.ENEMY_TEMPLATES` (`CreatureFactory.luau:622`, a separate builder table), the
  hand-kept list `Adapter.ENEMY_TEMPLATES` (`src/shared/Eldoria/SurvivorCoreAdapter.luau:809`; its comment at `:807-808`
  says a static test keeps "the two lists" equal: those are the `Template` strings in `EldoriaServer.server.luau` and
  the adapter list, checked by `tests/shared/SurvivorCoreGuardCases.luau:521-540`, not the CreatureFactory table),
  `ArtDirection.Catalog.Enemies` (`EldoriaArtDirection.luau:62,85`), and BB-022 in `docs/ARCHITECTURE.md:92`.
- SurvivorCore already ships content registries, created in `src/shared/SurvivorCore/registries/init.luau`: `Items`
  (`:13`), `Recipes`, `Resources`, `Stats`, `Achievements`, `Quests`, `Codex`, `Appearance` (`:29`) and `Mobs` (`:30`).
  `Mobs` is read by the mob engine (`systems/Mobs.luau:61`, `Registries.Mobs.get(mobType)`), `Items` by Combat, Inventory
  and LootBags (`systems/Combat.luau:81`, `systems/Inventory.luau:41`, `systems/LootBags.luau:138`). Any new `items`,
  `races` or `creatureArchetype` domain overlaps these existing owners.
- Two walk-speed authorities for players: `EldoriaRaceSystem.server.luau:279` writes `16 * race.WalkSpeedMult`; the
  SurvivorCore port documents that the vendor tick multiplies base speed by a race factor and corrects a raw value
  within 0.1 s (`EldoriaSurvivorCorePort.luau:925-930`). Enemies set `humanoid.WalkSpeed = config.WalkSpeed`
  (`EldoriaServer.server.luau:521`).
- Rig mismatch: players are R15 Humanoid (RACE-MOTION.md:9, race-loco); enemies are welded Parts built by
  `CreatureFactory`. Another session is changing enemies toward a "Body" rig on `feat/goblin-rig-attack-windup`. I have
  not read that branch; its shape is unknown to this document.
- `CREATURE-DESIGN.md` requires per-creature rig type, animation set and provenance but no machine-checked place holds
  them (`docs/CREATURE-DESIGN.md:5`).

**Synthesis:** a new enemy today means editing at least four lists plus a factory template; a typo in one list is caught
only where a hand-written test compares two of them.

## 2. Target layering (Synthesis, from ADR-0006/0012)

| Layer | What it is | Identity | Mutable |
| --- | --- | --- | --- |
| Definition | typed, schema-versioned row: stats, refs, asset key | stable definition id (string) | no, frozen per loaded version |
| Owned instance | what a player owns (item stack, later a pet/companion) | unique runtime id, only where identity matters | yes |
| Runtime entity | live enemy/NPC/player character: HP, FSM state, target | entity id, dies with the entity | yes, server memory |
| Visual prefab | Instance built or cloned from an asset key | none; never persisted | replaceable |

Rules: definitions hold references (ids), never Instances. A visual swap changes only the asset key target, never the
definition id or owned id (ADR-0012). Private data (loot odds) stays server-side; the replicated view is a projection
(ADR-0006). Existing ids are preserved; renames are explicit migrations.

## 3. One generic DefinitionRegistry, thin domain registries (target)

Proposed core (another session builds it; tentative path `src/shared/Eldoria/DefinitionRegistry.luau`): pure Luau, no
Instances, no Roblox services.

- `define(domain, fieldSpec)` where a field spec lists name, type, required, numeric range, enum, `refTo = domain`.
- `register(domain, row)`: checks schema version, unique id, field types and ranges; freezes the row. (None of this
  exists in `foundation/Registry.luau`; see the open question below.)
- `validateAll()`: per-domain checks plus cross-registry reference checks (every `refTo` resolves); returns a list of
  errors, never throws half-way, never activates partial content.
- Domain registries supply only field specs and (where needed) one extra pure check:

| Domain | Key fields (proposal) | References |
| --- | --- | --- |
| items | existing catalog rows; overlaps the existing `SurvivorCore.Items` registry | asset key |
| races | health, `WalkSpeedMult`, `JumpMult` (`WalkSpeedMult` exists in `RaceData` on main; `JumpMult` exists only on branch `feat/race-locomotion`, PR 61, not yet merged), look params | `motionProfile`, asset key |
| motionProfile | `rigKind = r15 / biped / quad`, cadence, stride, bob, lean, land (today the table in `RaceMotion.luau`) | none |
| creatureArchetype | health, damage, speed, aggro range, `attackProfile` (wind-up, active, recovery, reach), `motionProfile`, asset key, `lootTable`; overlaps the existing `SurvivorCore.Mobs` registry | motionProfile, asset key, loot |

**OPEN question (owner):** reuse or wrap the adopted registries instead of a new core. AGENTS.md forbids overlapping
state owners, so the proposed `items` and `creatureArchetype` domains must not become a second owner next to the existing
`Items`, `Appearance` and `Mobs` registries (`registries/init.luau:13,29,30`). The framework must either wrap or extend
those registries, or justify a replacement through owner review. Facts about `src/shared/SurvivorCore/foundation/Registry.luau`
(read in full, 119 lines):

- `Options` has only `keyField` and an optional `validate(def) -> (boolean, string?)` (`:13-16`). `registries/init.luau`
  never passes `validate`, so no registry validates today.
- `register` throws through `assert` on a missing key or a duplicate (`:31-32`) and on a failed `validate` (`:33-36`). It
  does not collect errors; the first failure aborts the boot call.
- There is no freeze, no field specs, no schema version and no cross-registry reference check.
- `applyOverrides` (`:79-96`) mutates the registered def in place (`def[attrName] = value`, `:90-94`). That conflicts with
  "frozen per loaded version" in section 2: either overrides are applied before freeze, or the immutability rule is relaxed.
- `loadFromFolder` (`:53-70`) skips and warns on invalid entries instead of failing.

Whether it can be extended into the target is not established. ADR-0017 allows rewriting it. Decide before the core is
merged.

## 4. Checklist: add a new race, animal or enemy (target workflow)

1. Pick a stable id (PascalCase string, never reused).
2. Add rows only: `races` or `creatureArchetype`, plus a `motionProfile` row (or reference an existing one), plus a
   loot reference for creatures.
3. Add an asset spec JSON (id, source, licence, rig kind, dimensions, pivot) under the existing asset pipeline
   ([ASSET-PIPELINE](ASSET-PIPELINE.md)); provenance in the asset catalog (ADR-0012).
4. If no generator fits, add one dedicated generator (Blender, or a `CreatureFactory`-style builder) for that asset id;
   keep it free of gameplay values.
5. Run `lune run tests/run.luau`. `validateAll` must pass.
6. Studio playtest in a disposable place (ADR-0015, TEST-STRATEGY): rig, animation, scale, collision. Record evidence.

**Needs no code change (when the capabilities already exist):** damage, health, loot, aggro, FSM (ADR-0013), persistence,
walk-speed application, replication. New *behaviour* (a new attack kind, a new rig kind) is code, not content.

**Validation fixtures that must FAIL** (one test each, with the expected error text):

- duplicate id in one domain;
- missing reference (creature points at an unknown motion profile, loot table or asset key);
- out-of-range value (negative health, `WalkSpeedMult` of 0 or above the clamp, wind-up longer than the cooldown);
- unknown `rigKind`;
- id used by a visual layer (ArtDirection, factory template) with no definition (the reverse of the missing reference);
- wrong schema version.

## 5. Ownership and single authorities

- **Sessions (Synthesis):** (a) player melee and race presentation (`feat/race-locomotion`, BB-058 on that branch only, BB-050); (b)
  creature and enemy animation and rig (`feat/goblin-rig-attack-windup`); (c) items and Blender assets; (d) the registry
  core. Each owns its field specs; nobody edits another's domain table without a hand-off note. The core API is the
  contract between them.
- **Gameplay values are server-authoritative** (ADR-0005; RACE-MOTION.md:14-16 (on `feat/race-locomotion`, not on main) already states this for races).
  `WalkSpeedMult`, `JumpMult`, health, damage are gameplay data; motion profiles are presentation only and never
  decide a hit, a cost or a speed.
- **One walk-speed authority (proposal):** the SurvivorCore Movement tick, fed by the race factor, owns player
  WalkSpeed; `EldoriaRaceSystem:279` and the port overlap today and should converge on one writer in a separate slice.
  Enemy speed comes from the archetype and is written once at spawn.
- **(proposal, unverified)** **Enemy attack wind-up timing: one authority = the enemy attack profile on the creature
  branch.** The server FSM reads it for the damage window; the client animation only reads the same numbers to play. No
  second timing table in motion data. I have not verified what that branch implements.
- Player melee swing amplitude lives in the race motion profile (presentation). The single joint writer rule from
  RACE-MOTION.md:60-67 (on `feat/race-locomotion`) stays with session (a).
- Cleanup on despawn, respawn and disconnect for any motion code (ADR-0008, QR-022).

## 6. Migration order (small, tested slices; Synthesis)

1. Core `DefinitionRegistry` plus its fixtures-must-fail tests, no consumers (or the Registry reuse decision).
2. Races domain: wrap `RaceData` rows; one cross-check that `RACE_LOOKS` and `ArtDirection.Races` ids equal the
   registry (test only, no behaviour change).
3. `MotionProfile` domain: move `RaceMotion` tables in; add `rigKind`.
4. Creature archetype domain: generate `Adapter.ENEMY_TEMPLATES` from the registry, delete the hand list and its
   equality test; then the server archetype tables and `CreatureFactory` template keys read ids from it.
5. Attack profile and wind-up timing in the archetype (after the creature branch lands its version).
6. Loot and asset-key references validated cross-domain.
7. Walk-speed single-writer slice.
8. First "new content only" proof: add one animal by data and asset spec, as the QR-023 evidence.

Each slice: tests alongside, gates `stylua --check src tests scripts`, `selene`, `lune run tests/run.luau`, native
check where relevant. Save writes stay OFF (migration gate in AGENTS.md); no persisted id changes in these slices.

## Open owner decisions

1. ADR number and status for this framework (or an amendment to ADR-0006).
2. Wrap or extend the existing SurvivorCore registries (`Items`, `Appearance`, `Mobs`, via `foundation/Registry.luau`)
   versus a new `DefinitionRegistry`; a replacement needs a justified owner review.
3. A functional requirement for race-specific presentation: RACE-MOTION.md:96 (on `feat/race-locomotion`) notes FR-026 has no delivery issue.
4. Whether `rigKind = biped|quad` waits for the creature-rig branch outcome.
5. Who owns the two player walk-speed writers.

## Not verified

No branch other than `feat/race-locomotion` was read. No code was run against this proposal. `foundation/Registry.luau` and
`registries/init.luau` were read in full; the other SurvivorCore systems were only grepped for registry use.
