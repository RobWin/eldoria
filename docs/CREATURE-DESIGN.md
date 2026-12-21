# Creature design

Creature roles should be recognizable at a distance and reinforce biome, threat, and reward. The current game source references wolves, goblins, forest guardians, wild boars, and bandits, with a shared creature factory and server-owned archetype stats.

Each production creature needs a documented role, silhouette, biome, behavior, health/damage range, loot table, rig type, animation set, asset provenance, and performance budget. Keep AI, stats, and loot independent from the visual model. Verify all rigs and animations in a Studio playtest before marking a model approved.

## Client-side part-rig animation

Part-rigged creatures (model attribute `RigStyle = "Parts"`, e.g. the Goblin) are animated on each client by `src/client/EldoriaCreatureAnim.client.luau` using the pure sampler `src/shared/Eldoria/CreaturePose.luau`. The script writes `Motor6D.Transform` locally, because Transform does not replicate; the server only replicates positions, health and attributes.

- Walk and idle derive from the root position delta (XZ), not from AssemblyLinearVelocity.
- AttackStamp contract: the server sets the model attribute `AttackStamp` to `workspace:GetServerTimeNow()` on each `mob:windup` hook, i.e. when the attack wind-up starts, not at impact (`Port.startCombat` in `EldoriaSurvivorCorePort.luau`, gated on `RigStyle = "Parts"`). Clients play a 0.45 s swing from that stamp. It is presentation only; damage stays server-authoritative.
- Joint-name contract: the model must contain Motor6Ds named as in `CreaturePose.Joints` (Root, Neck, Shoulder_L/R, Hip_L/R, Waist, Elbow_L/R, Knee_L/R, Wrist_R, Forearm_L). Missing joints are skipped silently.
- Creatures farther than 150 studs from the camera are not animated; dead creatures are reset to the rest pose.

Status: unit and source-text tests only; not verified in a Studio playtest.

## Attack wind-up

Every enemy attack has a short wind-up before damage resolves; damage, health and the shared 1.2 s attack cooldown are unchanged. Values live in `src/shared/Eldoria/EnemyAttackProfiles.luau`; `Port.adoptEnemy` passes `EnemyAttackProfiles.Get(template)` to `Adapter.mobAttributes`, which sets the model attributes `AttackWindup`, `AttackReach` and `AttackArchetype` before `Mobs.adopt`.

- Server flow (`src/shared/SurvivorCore/systems/Mobs.luau`): on attack the mob faces the target, fires the hook `mob:windup` `{ instance, mobType, player, windup, position }` and holds position (no movement, no second attack). After `AttackWindup` seconds (`task.delay` plus a token) the pure rule `src/shared/SurvivorCore/systems/AttackWindup.luau` decides: `land` if mob and target are alive and the target is within `attackRange + AttackReach` studs, which applies damage and fires `mob:attack`; otherwise `mob:whiff` `{ instance, mobType, player, position }`. Mob death or removal cancels a pending wind-up. Mobs without `AttackWindup` attack instantly as before.
- Attributes: `AttackStamp` (set at `mob:windup`, see above), `AttackWindup` (seconds), `AttackReach` (studs), `AttackArchetype` (presentation family).

| Archetype | Types | Wind-up (s) | Recover (s) | Reach (studs beyond range 5) |
| --- | --- | --- | --- | --- |
| biped | Goblin, Kobold, Bandit, Skeleton, FireImp | 0.35 | 0.5 | 2.0 |
| quad | Wolf, WildBoar, GiantRat, YoungWyvern | 0.40 | 0.5 | 2.5 |
| crawler | CaveSpider | 0.30 | 0.5 | 2.0 |
| blob | Slime, Mushroom | 0.45 | 0.5 | 1.5 |
| giant | StoneCreature, ForestGuardian | 0.60 | 0.5 | 3.0 |

Values are starting points and tunable. Status: unit and source-text tests only; not verified in a Studio playtest.
