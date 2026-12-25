# Game architecture implementation guide

Target: a modular server-authoritative game monolith. This guide and the ADRs govern new and changed code; the existing Studio export is a legacy baseline, not already compliant. Apply patterns to actual needs, not every module. Do not perform a big-bang rewrite.

## Dependency and authority rules

| Boundary | Owns | Must not own |
| --- | --- | --- |
| Client controllers | Input, camera, rendering, UI, local prediction | Damage, item ownership, gold, receipt or loot outcomes |
| Command boundary | Decode, runtime validate, authorize, rate limit, dispatch | Duplicate gameplay state or trust client results |
| Gameplay domain | Single authoritative mutation owner for inventory, combat, crafting, run, trade | UI, network transport, raw engine dependency in pure rules |
| Simulation | Active entity behavior, bounded scheduling, state machines | Durable profile commits in frame callbacks |
| Content registry | Immutable definitions, stable references and validation | Per-instance mutable state |
| Infrastructure | Roblox remotes, engine effects, persistence and telemetry adapters | Independent copies of domain ownership |
| Visual asset registry | Approved prefab/mesh lookup and fitting | Item identity, damage or balance rules |

Dependencies go toward stable contracts and pure rules; runtime adapters are wired by the composition root. Domain modules do not import client code or call DataStore directly. No require cycles; no initialization side effects on import; no unbounded per-entity connections/loops. Shared code in ReplicatedStorage is visible to clients, so do not put private drop/authorization data there. Use Roblox Studio service mapping as it exists; don't remap the world or snapshot without reviewed change.

## Target directory layout (illustrative, not a mandate to create empty packages)

```text
src/server/Bootstrap.server.luau
src/server/gameplay/{inventory,equipment,combat,abilities,crafting,settlements,expeditions,economy,trading}/
src/server/simulation/{components,systems,ai}/
src/server/infrastructure/{persistence,networking,telemetry}/
src/server/content/                  # private definitions
src/client/Bootstrap.client.luau
src/client/{controllers,ui,input,animation,effects}/
src/shared/{types,contracts,content,rules}/
src/server_storage/EldoriaAssets/     # approved asset access
```

Keep current entrypoints during migrations. Move responsibility only when tests protect its behavior and the caller is converted. Use narrow adapters around actual replacement seams, not generic interfaces for every helper. No mandatory ECS, DI framework, behavior tree, custom networking framework, microservices, external broker or database. One proven implementation per capability.

## Runtime flows

- Attack: client sends intent and plays local anticipation → server validates eligibility/hand occupancy/range/cooldown → accepted activation commits documented cost → hit resolution applies authoritative effect at most once as defined → result reconciles presentation. An invalid command consumes no item charge; asynchronous hit/miss and cast interruption have explicit policy.
- Equip: validate ownership and revision → plan all slot and grid changes → commit together or reject unchanged → publish projection → render approved gear or labeled fallback. Hotbar references never create copies.
- Expedition: explicit legal state transition; one terminal outcome. Secure eligible loot only on extraction, not on location change. Acknowledge durable progress only after commit/recoverable journal; reconnect restores defined confirmed state.
- NPC: spawn/register components → schedule bounded behavior → cancel stale path or action on transition → despawn and cleanup. No save/HTTP wait in frame callbacks.
- Content: load versioned definitions → validate IDs, references and constraints → instantiate runtime state → resolve visual key independently. Adding an ordinary item does not require adding a subclass.

## Migration sequence

1. #39 and #40: establish test seam, record current behavior, inspect SurvivorCore and official Roblox Plant patterns. Preserve the accepted SurvivorCore-derived source adoption (ADR-0017), validate its current selected runtime and migrate incrementally before extracting overlapping functionality.
2. #8/#27 and #28: isolate typed content/identity and pure grid rules; prove migration and invariants.
3. #30/#31/#33: single server command boundary and equipment mutation owner; replace legacy paths in small slices, test revision and cleanup.
4. #9/#34: shared ability activation/effect contract; preserve combat and item behavior; test real accepted/rejected commands.
5. #1/#3/#2: explicit expedition/settlement state transitions; #12 chooses one persistence authority with fault proof before trading. No unverified data migration.
6. #36/#37/#32: state projection, presentation, input and approved visual prefabs; test devices and four races.
7. Profile representative Greenvale scenes; only adopt ECS, BT, pooling or custom netcode when evidence warrants. Update building-block state from target to current only with code and evidence.

## Decisions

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
| [ADR-0026](adr/0026-give-enemies-a-personality-with-utility-decisions-and-small-behaviour-trees.md) | Give enemies a personality with utility decisions and small behaviour trees | [#1](https://github.com/RobWin/eldoria/issues/1), [#40](https://github.com/RobWin/eldoria/issues/40), [#184](https://github.com/RobWin/eldoria/issues/184) |
| [ADR-0027](adr/0027-keep-every-owned-item-in-one-ledger.md) | Keep every owned item in one ledger (Proposed) | [#12](https://github.com/RobWin/eldoria/issues/12) |

See [architecture](ARCHITECTURE.md), [quality goals](QUALITY-GOALS.md), [reuse strategy](REUSE-STRATEGY.md), [test strategy](TEST-STRATEGY.md), and [traceability](REQUIREMENTS-TRACEABILITY.md).


Current code and open deviations: [SurvivorCore architecture review](evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md). No production release while persistence is read-only.
