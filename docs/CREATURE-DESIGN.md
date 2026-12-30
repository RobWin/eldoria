# Creature design

Creature roles should be recognizable at a distance and reinforce biome, threat, and reward. The current game source references wolves, goblins, forest guardians, wild boars, and bandits, with a shared creature factory and server-owned archetype stats.

Each production creature needs a documented role, silhouette, biome, behavior, health/damage range, loot table, rig type, animation set, asset provenance, and performance budget. Keep AI, stats, and loot independent from the visual model. Verify all rigs and animations in a Studio playtest before marking a model approved.

## Large figure enemies (Cave Troll, Minotaur)

`CaveTroll` ("Cave Troll") and `Minotaur` (fixed rank Elite) are built by `src/server/EnemyRigBuilder.luau`; the `CreatureFactory` models of the same names are only the fallback. They are empty-handed and have no voice (no fitting sound is catalogued), no armor or bandage drop. Numbers are placeholders. All of this is behind the `ServerStorage` attribute `EldoriaEnemyRigs` ([ENEMY-AI.md](ENEMY-AI.md)): it **ships off**, and visibility in a published place is **not yet verified**. Off, no rig is loaded, `troll` camps hold orc raiders and there are no `GuardSite` overrides. On, Cave Trolls hold the `troll` camps. In the combined place "four", `RealmEnemies` also sets by `GuardSite`: a Minotaur at `Kriegsfestung_Vorfeld` and a Cave Troll at `Kriegsfestung_Tor` (first enemy each), and a shadow cultist, a necromancer and a skeleton in turn at `Nachtstollen_Vorplatz`; a boss stays, and the server warns once at boot about a site without a camp. Not playtested.

## Toy enemies (Goblin, Kobold)

With `EldoriaEnemyRigs` on, every `Goblin` and `Kobold` (the Goblin Warlord too, as it uses the `Goblin` template) takes one of four uploaded toy models per type from `EnemyRigBuilder`, chosen from the spawn seed; the weapon from `EnemyWeapons` is welded to the right hand. Off (as shipped) or while a model is not built, the `CreatureFactory` model stays. Stats are unchanged, so the model size does not follow the old `RootSize`. Studio playtest in a throwaway place 2026-12-29: 4 goblins and 2 kobolds spawned rigged with weapons, walked and attacked (not all presets, not the Warlord). These meshes were the previous version; the current ones are not playtested.

## Toy enemies (Zombie, Skeleton Archer, Bandit, Orc Shaman, Shadow Cultist, Necromancer)

Wired behind the same switch `EldoriaEnemyRigs` (ships off), four uploaded models per type. **Not playtested**: rig, clips, held weapon and look in a running game are unverified; only unit tests with fake assets ran.

- `Bandit` (Bandit Captain and training dummy too) wears the toy model instead of its Robelior figure; stats, camps and quests are unchanged.
- `Zombie`, `SkeletonArcher`, `OrcShaman`, `ShadowCultist` and `Necromancer` are new templates with placeholder numbers. As shipped all of them fight in **melee only**; with the second switch `EldoriaEnemyRanged` the archer shoots arrows and the casters bolts ([ENEMY-AI.md](ENEMY-AI.md#ranged-enemies)). The Zombie is unarmed and uses the zombie clips, the others hold a dagger.
- Camps, with the switch on only (`RealmEnemies`): `undead` camps and the default skeleton camps hold Skeleton, Zombie, Skeleton Archer, Skeleton (no giant rat); `orc` and `orc_raiders` camps alternate Orc Raider and Orc Shaman; see above for `Nachtstollen_Vorplatz`. Bandit camps keep their packs. Off, every roster is the old one and the Studio test corner refuses the five new types.
- The five new types have no `CreatureFactory` model. While none of its presets is built, a spawn shows a stand-in (`EnemyRigBuilder.STAND_IN`: the Orc Raider for the shaman, the Skeleton for the others) with its own stats, loot and `EnemyType`, so the camp and its guarded loot keep working.
- Known gap: the robes of the shaman, cultist and necromancer and the necromancer's cape are rigid pieces on the R15 parts. In a stride the leg shells swing out of the hip piece and cut the belt flap or cape; a moving (skinned) robe is a later slice.

## Axe Knight

`AxeKnight` ("Axe Knight") is the owner's cardboard figure as an enemy, wired behind the same switch `EldoriaEnemyRigs` (ships off). One model with one body mesh per R15 part plus the axe (`tools/gen/characters/robelior_axe_knight.py`); the armour is closed, so the skin under it is left out. The axe is its own mesh in the model, welded to the right hand; `EnemyWeapons` attaches none. Placeholder numbers: slow, tough, heavy blows.

- It stands in **no camp yet**: only the Studio test picker (or an authored spawn) creates it. While its model is not built it shows the Bandit model (`EnemyRigBuilder.STAND_IN`).
- It drops bandit weapons and the usual armor, **not** its own helmet, armour or axe. Those pieces exist as separate meshes that fit the male human player, but have no item definitions yet.

## Figure enemies (orc, dwarf, elf, bandit)

`OrcRaider`, `DwarfOutlaw` and `ElfRogue` wear the uploaded Robelior figure of their race (`RobeliorRaceFigureManifest`, one preset each; the elf is always the man, the female elves are for players only). `src/server/FigureLibrary.luau` loads them at server start and publishes one rigid R15 template per preset as `ServerStorage.EldoriaAssets.Creatures.<Type>_<presetId>` with `RigStyle = "Parts"`, `RigKind = "Biped"` and `Source = "FigureLibrary"`; templates without that `Source` are never overwritten. The Motor6Ds carry the `CreaturePose.Joints` names (`Forearm_L` does not exist on R15). The preset of a spawn comes from the spawn seed, among the loaded ones. The held weapon is welded at `RightGripAttachment`. At death the server turns the anchored root over, because clients reset `Parts` rigs to the rest pose. While a figure is not loaded, the enemy shows a `CreatureFactory` model. `FigureLibrary.spawnModel(race, presetIdOrSeed)` gives an unanimated copy for other uses.

`Bandit` (also the Bandit Captain and the bandit of the first quest) wears one of six uploaded Robelior bandits (`BanditFigureManifest`, templates `Bandit_bandit_<a-f>_v1`), chosen from the spawn seed like the other presets. While none of them is built, every spawn point gets its own person of the Robelior human kit in a dark brown outfit, built per spawn with the same rig, weapon grip and death pose; see [CHARACTER-VARIANTS](CHARACTER-VARIANTS.md) "Bandit figures".

Realm camps: figures mix in only at camps with neither `GuardKind` nor `GuardSite`; there only the second enemy (never a boss) is a figure, so every species of the default packs still appears (Humans: orc, elf; Elves and Dwarves: orc; Orcs: dwarf, elf; combined place "four": all three, which takes effect only with PR 306, because `PlaceConfig` does not list that place yet). Shipwreck, burial, bandit and `GuardSite` camps keep their packs unless their `GuardKind` names figures. The server loads the figures at start (not in the hub): Greenvale figure spawns and the realm camp loop wait until the load has worked or failed, the camp loop for about 50 s at most. An `EnemyCamp` marker with `GuardKind` `orc_raiders`, `dwarf_outlaws`, `elf_rogues` or `raiders` holds only those; a boss camp of these kinds keeps the boss of the rotation as its first enemy. Health, damage and loot values are placeholders; on average a Normal Orc Raider has 66 health and 13 damage, a Dwarf Outlaw 55 and 10, an Elf Rogue 40 and 11 (Bandit 66 and 13), before the spawn spread of 10 %.

Status: unit tests only; the rigs, their animation, the weapon grip, the death pose and loading in a published place are not verified.

## Client-side part-rig animation

Part-rigged creatures (model attribute `RigStyle = "Parts"`, e.g. the Goblin) are animated on each client by `src/client/EldoriaCreatureAnim.client.luau` using the pure sampler `src/shared/Eldoria/CreaturePose.luau`. The script writes `Motor6D.Transform` locally, because Transform does not replicate; the server only replicates positions, health and attributes.

- Walk and idle derive from the root position delta (XZ), not from AssemblyLinearVelocity.
- AttackStamp contract: the server sets the model attribute `AttackStamp` to `workspace:GetServerTimeNow()` on each `mob:windup` hook, i.e. when the attack wind-up starts, not at impact (`Port.startCombat` in `EldoriaSurvivorCorePort.luau`, gated on `RigStyle = "Parts"` or `RigStyle = "Body"`). For `Parts` models clients play a swing from that stamp that does not end before the hit lands: known moves on bipeds last `AttackWindup + 0.42` seconds; quads and unknown moves use `CreaturePose.AttackDuration` (for bipeds `max(0.45, AttackWindup + 0.42)`, 0.45 s without an `AttackWindup` attribute). It is presentation only; damage stays server-authoritative.
- Joint-name contract: the model must contain Motor6Ds named as in `CreaturePose.Joints` (Root, Neck, Shoulder_L/R, Hip_L/R, Waist, Elbow_L/R, Knee_L/R, Wrist_R, Forearm_L). Missing joints are skipped silently.
- Creatures farther than 150 studs from the camera are not animated; dead creatures are reset to the rest pose, except the hostile wolf (below).
- Hostile wolf (`RigStyle = "Parts"` and `EnemyType = "Wolf"`): the client also plays the `WildlifeClips` wolf clips, chosen by the pure `src/shared/Eldoria/EnemyWolfClip.luau` with priority death > pounce > run > gait, ground offsets from `WildlifeManifest` and a 0.25 s crossfade. Run: from 14 studs/s until below 12, distance-driven (8 studs per loop, rate cap 2). Pounce: on `AttackStamp`, time-mapped so that `elapsed = AttackWindup` is the contact pose. Death: stops at the hold pose, the lift fades out during the server's 0.4 s topple, and the corpse stays tracked and posed until removed; one first seen dead starts at the hold pose. A missing module or clip leaves the old gait and reset. **Not verified in Studio.**

Status: unit and source-text tests only; not verified in a Studio playtest.

## Body joint and universal attack cue

Enemies built by `CreatureFactory.BuildEnemy` (all factory templates; approved Studio templates from `VisualAssets` are not changed) get one animatable joint so the attack is visible on every enemy. Per-limb poses are a later slice.

- Body part: after `template.Build`, the visible torso is cloned into a part named `Body` (same CFrame, shape, colour, material, transparency and children; `CanCollide = false`, `CanTouch = false`, `CanQuery = true`, `Massless = true`), parented directly to the model. The `HumanoidRootPart` keeps its size, collision and name but becomes invisible (`Transparency = 1`); its children are destroyed because the clone carries them (the FireImp ember emitter therefore lives on `Body` and follows the cue).
- Root Motor6D: a single `Motor6D` named `Root` under `Body` with `Part0 = HumanoidRootPart`, `Part1 = Body` and `C0 = C1 = CFrame.new(0, -(RootSize.Y / 2 + HipHeight), 0)`: the pivot is at ground level (root bottom minus HipHeight), so rotations pivot at the feet and the rest pose (Transform = identity) is unchanged. Every other part is welded to `Body` with a `WeldConstraint` (flat star, all parts stay direct model children), except the weapon arm and the built-in weapon parts of armed humanoids (see Weapon arm swing).
- `Humanoid.BreakJointsOnDeath = false`, so the joint survives until the server destroys the model 3 s after death.
- `RigStyle` attribute values: `"Parts"` (part-rigged creatures with the `CreaturePose.Joints` Motor6Ds, e.g. the Goblin) and `"Body"` (factory creatures with the `Root` joint; armed humanoids also have the weapon arm joints).
- Cue: `src/shared/Eldoria/CreatureCue.luau` (pure) returns `{ x, y, z, rx, ry, rz }` (studs, degrees) for the `Root` Transform from `elapsed = GetServerTimeNow() - AttackStamp`, `AttackWindup` (default 0.35) and `AttackArchetype`. Axes: front = -Z, +rx pitches the nose up. Phases: wind-up `0 .. windup` (smoothstep) to the anticipation pose, strike `windup .. windup + 0.12` (ease-out snap, so the pitch is already forward at the strike midpoint) to the lunge pose, recover over 0.30 s (smoothstep) back to zero; zero before, after and for unknown archetypes. The client script writes it in the same PreSimulation loop as the Parts rig, resets to identity when outside the cue, culled (> 150 studs) or dead.

| Archetype | Wind-up pose (y, z studs; rx deg) | Strike pose (z studs; rx deg) |
| --- | --- | --- |
| biped | dip -0.15; pitch +10 | lunge -0.8; -12 |
| quad | dip -0.35, back +0.3; pitch +8 | lunge -1.6; -12 |
| crawler | dip -0.25; pitch +12 | lunge -1.0; -12 |
| blob | dip -0.4 (squash cue); 0 | lunge -1.2; -12 |
| giant | rise +0.4; lean back +18 | lunge -0.9; -20 |

- Body motion (#184 T9): `src/shared/Eldoria/CreatureMotion.luau` (pure, no requires) adds idle breathing/sway, walk bob and lean from speed and distance, a short additive hit flinch on health drops and a ~1 s death topple (biped pitches forward; Wolf, GiantRat and WildBoar use smaller bob and roll to the side) on top of the attack cue. Priority: death > attack cue over damped walk/idle; hit is additive; all weights are smoothed. `CreatureCue.Sample` is unchanged. The client writes one `Root.Transform` per enemy per frame; a dead `Body` creature stays tracked and down until the server removes the model (`Parts` rigs still untrack at death, except the hostile wolf, which stays posed). The server anchors the corpse root and zeroes its velocity in the `Died` handler. Presentation only; **not verified in Studio** (look of the topple, whether the anchored root plus topple clips terrain, and the pivot at the feet need a playtest). With the combat prototype, a published hit reaction replaces that flinch by a directional jolt of torso and head (`HitImpulse.luau`, see DIRECTIONAL-MELEE.md).

Not verified in a Studio playtest. Open points to check there: whether the Humanoid keeps a part (e.g. a part named `Head`) collidable and whether the lunge of the massless `Body` shoves players or other enemies; whether the Highlight hit flash and the health bar (still parented to the invisible root) look right; whether the Humanoid treats the Motor6D rig correctly (no ragdoll, no root drift).

### Weapon arm swing

Goblin, Kobold, Bandit, Skeleton and FireImp (and the bosses that reuse these templates) swing the right arm in an attack. ForestGuardian and StoneCreature hold a weapon too, but have no arm joint and no swing: the weapon is welded to `Body` and moves only with the body cue (lunge). Approved Studio templates are not changed.

- `WeaponArm` (Motor6D, `Body` to the right `Arm`, built by `CreatureFactory`): pivot at the upper end of the arm. Built-in part weapons are welded to the arm.
- `WeaponWrist` (Motor6D, arm to the weapon Handle, built by `attachEnemyWeapon`): pivot at the fist, see `docs/WEAPON-ITEMS.md`.
- Both joint frames have the orientation of `Body`, so positive X raises forward and the rest pose is unchanged. Blade elevation relative to `Body` = rest elevation + shoulder + wrist (0 = level forward, 90 = up, 180 = level backward). The client derives the rest elevation from `WeaponWrist.C1`. The pitch of the `Root` cue comes on top.
- Curve: `CreatureCue.SampleArm` (pure), from the same `AttackStamp` and `AttackWindup` as the body cue. The weapon arrives at the end of the wind-up, the moment of the damage; the body lunge follows during the hold.

| Style | Draw, 0 to 60 % of the wind-up | Strike, at 100 % of the wind-up |
| --- | --- | --- |
| swing | shoulder +150, blade 160 (behind the hand) | shoulder +60, blade 0 |
| thrust | shoulder -40, blade 0 | shoulder +70, blade 0 (level all the way) |
| builtin (no wrist) | shoulder +40 | shoulder -50, blade about 55 to 60 |

The strike pose is held for 0.12 s, then the arm returns to rest in 0.30 s. `EldoriaCreatureAnim` writes `Root`, `WeaponArm` and `WeaponWrist` once per frame each. The arm joints are optional and are looked up again if they replicate late; they are reset on cull, removal and death. No remote and no server timing changed. The Grave Knight moves only the right arm.

Tested offline only (joint math on the real factory and attachment code). **Not verified in Studio:** the look (including the FireImp swing and the weapons on the two giants), and the ground and body clearance of the long weapons (spears, prototype sword, maul). The enemy prototype sword scales to its row length (the player's stays 5.1 studs); this is by calculation only.

## Looks of the moves

`Mobs` sets the model attribute `AttackMove` (`strike`, `quick`, `heavy`, `sweep`, `charge`) with every wind-up, before the hook that sets `AttackStamp`. A feint is published as `strike`, the fake and the real blow after it, so no client can tell. The client reads `AttackMove` and `AttackWindup` once, when the stamp changes.

`src/shared/Eldoria/CreatureMoves.luau` (pure) holds three key frames per move: drawn back at 60 % of the wind-up, hit at its end, follow-through 0.12 s later; then 0.30 s back to rest.

| Move | Look |
| --- | --- |
| strike | Cut from above (`Body` rigs: the cue above, unchanged) |
| quick | Stab from the hip with a turn of the body, short draw |
| heavy | Leans back, weapon high (`Parts`: both arms), then down with the whole body |
| sweep | Turns far to the right and swings level to the left |
| charge | Head down, body far forward (`Parts`: both arms in front) |

- `Parts` bipeds get joint angles over the walk pose. `Body` rigs get an offset added to `CreatureCue` and a changed weapon arm, which also turns sideways in a sweep.
- `Parts` quads, unknown moves and a missing attribute keep the one old swing.
- A blow may begin while the last one still swings out (0.35 s after the hit, the swing lasts 0.42 s). The client blends from what it showed over 0.12 s.

Tested offline only. **Not verified in Studio:** the look of every move, the sign and size of the joint angles on the real models, and weapons passing through body or ground.

## Attack wind-up

Every enemy attack has a short wind-up before damage resolves. A hostile enemy chooses between several blows, each with its own wind-up, reach, damage factor and recovery (`src/server/EnemyMoves.luau`, [ENEMY-AI.md](ENEMY-AI.md)); the values below are those of its ordinary blow. Values live in `src/shared/Eldoria/EnemyAttackProfiles.luau`; `Port.adoptEnemy` passes `EnemyAttackProfiles.Get(template)` to `Adapter.mobAttributes`, which sets the model attributes `AttackWindup`, `AttackReach` and `AttackArchetype` before `Mobs.adopt`.

- Server flow (`src/shared/SurvivorCore/systems/Mobs.luau`): on attack the mob faces the target, fires the hook `mob:windup` `{ instance, mobType, player, windup, position }` and holds position (no movement, no second attack). After `AttackWindup` seconds (`task.delay` plus a token) the pure rule `src/shared/SurvivorCore/systems/AttackWindup.luau` decides: `land` if mob and target are alive and the target is within `attackRange + AttackReach` studs, which applies damage and fires `mob:attack`; otherwise `mob:whiff` `{ instance, mobType, player, position }`. Mob death or removal cancels a pending wind-up. Mobs without `AttackWindup` attack instantly as before.
- Attributes: `AttackStamp` (set at `mob:windup`, see above), `AttackMove` (see above), `AttackWindup` (seconds, set again for every blow), `AttackReach` (studs), `AttackArchetype` (presentation family).

| Archetype | Types | Wind-up (s) | Recover (s) | Reach (studs beyond range 5) |
| --- | --- | --- | --- | --- |
| biped | Goblin, Kobold, Bandit, Skeleton, FireImp | 0.35 | 0.5 | 2.0 |
| quad | Wolf, WildBoar, GiantRat, YoungWyvern | 0.40 | 0.5 | 2.5 |
| crawler | CaveSpider | 0.30 | 0.5 | 2.0 |
| blob | Slime, Mushroom | 0.45 | 0.5 | 1.5 |
| giant | StoneCreature, ForestGuardian | 0.60 | 0.5 | 3.0 |

Values are starting points and tunable. Status: unit and source-text tests only; not verified in a Studio playtest.

## RigKind and joint lists

Templates with `RigStyle = "Parts"` may set the string attribute `RigKind`; the client reads it once per model. A missing or unknown value means `"Biped"`, so the existing Goblin template keeps working. The joint lists live in `src/shared/Eldoria/CreaturePose.luau` (`Rigs`, `JointsFor(kind)`); poses come from `SampleKind(kind, ...)` and the swing length from `AttackDuration(kind, windup)`. All angles are degrees (Motor6D.Transform, +X swings a hanging limb forward); front is Roblox -Z, `_L`/`L` is -X. Missing joints are skipped at runtime; joint-name lookups retry with a 1 s to 8 s backoff.

| RigKind | Joints (Root first, this order) | Swing duration |
|---|---|---|
| Biped (default, Goblin) | Root, Neck, Shoulder_L, Shoulder_R, Hip_L, Hip_R, Waist, Elbow_L, Elbow_R, Knee_L, Knee_R, Wrist_R, Forearm_L | max(0.45, windup + 0.42) |
| Quad | Root, Neck, Tail1, Tail2, Shoulder_FL, Shoulder_FR, Hip_BL, Hip_BR, Knee_FL, Knee_FR, Knee_BL, Knee_BR | max(0.5, windup + 0.35) |

Quad gait (`SampleQuad`): diagonal pairs (FL with BR, FR with BL) half a cycle apart, shoulders/hips swing about X (at most 34 degrees), knees flex only on the forward swing, the root bobs at twice the walk frequency, the neck counter-nods, Tail1/Tail2 sway about Y with Tail2 lagging, and the attack lunge (peak at phase 0.5) pushes the neck forward/down and reaches with the front shoulders. All four inputs are sanitised. Status: unit tests only; not verified in a Studio playtest.
