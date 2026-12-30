# Enemies: placing them and giving them a character

How it works and why: [ADR 0026](adr/0026-give-enemies-a-personality-with-utility-decisions-and-small-behaviour-trees.md). Tested with Lune, and in Studio on flat test ground, see [the results](#check-in-studio). All numbers are placeholders.

## Place them

Everything is an invisible, anchored marker part with a tag, preferably in `workspace.RunLayout`. The tool "Marker" of the [Eldoria tools](ELDORIA-TOOLS.md) sets both kinds with a click ("Gegnerlager", "Patrouille").

Without any marker the realm computes its camps as before. Their enemies now guard, walk rounds and warn each other without further work.

### A camp that defends an area: tag `EnemyCamp`

| Attribute | Meaning |
| --- | --- |
| `GuardRadius` | Studs around the marker that the camp defends: 25 to 250. Without it `LeashRange` counts, else 90, and the area grows until it holds every enemy place. A value set by hand stays; the server log names a `SpawnPoint` outside it. Enemies chase no farther, or half as far again for 8 s after being hit. They go up to a third beyond it to fight somebody right beside them, and watch somebody farther out for 5 s before they go back |
| `Boss` | `true`: the first enemy is a boss |
| `GuardSite` | Loot stays locked until the camp is dead, see [EXPEDITION-DESIGN.md](EXPEDITION-DESIGN.md#how-to-mark-a-guarded-site). Child parts named `SpawnPoint` then replace the computed enemy places; these enemies stroll and walk no round, because a round lies on the terrain |
| `GuardKind` | Who stands there, see the next table. Other values keep the default packs in turn |
| `LeashRange` | Only without `GuardRadius`: the defended area in studs, 10 to 250 |
| `WanderRadius` | How far a strolling enemy goes from its own place, at least 3 studs |
| `AggroRange` | How far the enemies see, instead of the value of their kind |

| `GuardKind` | Enemies | Boss with `Boss = true` |
| --- | --- | --- |
| `bandit` | Bandits and a wolf. In the combined place all of the people of the region: elf rogues, dwarf outlaws or orc raiders; bandits in the human region | Bandit Captain |
| `orc` | Orc raiders; with `EldoriaEnemyRigs` on in turn with orc shamans | Goblin Warlord |
| `troll` | Orc raiders; Cave Trolls with `EldoriaEnemyRigs` on (see below) | Goblin Warlord |
| `goblin` | Goblins and a kobold | Goblin Warlord |
| `undead` | Skeletons and a giant rat; with `EldoriaEnemyRigs` on skeletons, a zombie and a skeleton archer | Grave Knight |
| `beast` | Wolves and a wild boar | in turn |
| `orc_raiders`, `dwarf_outlaws`, `elf_rogues`, `raiders` | That people, or all three mixed; `orc_raiders` like `orc` with `EldoriaEnemyRigs` on | in turn |

**Switch `EldoriaEnemyRigs`** (boolean attribute on `ServerStorage`, **ships off**, read once at server start): on, the jointed enemy models (Orc Raider, Skeleton, Minotaur, Cave Troll, Goblin, Kobold, Zombie, Skeleton Archer, Bandit, Orc Shaman, Shadow Cultist, Necromancer, Axe Knight) and their clips are used, `troll` camps hold Cave Trolls, undead and orc camps get the new types and the `GuardSite` overrides of the combined place apply ([CREATURE-DESIGN.md](CREATURE-DESIGN.md)). Visibility in a published place is **not yet verified**.

One `EnemyCamp` without `GuardSite` replaces **all** computed camps. Whoever sets one sets all of them.

What the members do while it is quiet follows from their kind: a bandit camp has sentries who look around, a patrol on a round about the camp, and somebody strolling.

### A patrol or a guarded road: tag `EnemyPatrol`

One marker per point of the way. Patrols are added to the camps and replace nothing.

| Attribute | Meaning |
| --- | --- |
| `Route` | Name of the way. All markers with the same name belong together |
| `Order` | Number of the point: 1, 2, 3 ... |
| `Loop` | `true` on any point: a closed circle. Otherwise there and back |
| `Boss` | `true` on any point: a boss leads |
| `GuardKind` | Default `bandit`. The values of the table above |

- Three enemies walk in a column. If the first one dies, the next one leads.
- **A single marker is a road guard:** three enemies stay there and watch.
- No point may be more than 250 studs from the middle of the way, because enemies vanish 500 studs from the nearest player. The server log names a way that is too long; split it into two.
- Computed start points keep 220 studs away from every point of a way. Start points set by hand are not moved.

After a start, read the `[RealmLayout]` lines in the server log: they name every camp without room for enemies and every way that is too long.

## Characters

`src/server/EnemyPersonalities.luau` holds one entry per type; the fields are explained at its top.

| Enemy | Character |
| --- | --- |
| Bandit | Disciplined: takes turns, comes from two sides, feints |
| Orc raider | Loud brawler: walks rounds, comes straight on with heavy blows and charges, never runs |
| Dwarf outlaw | Stubborn: mostly stands guard, waits for an opening, sweeping and heavy blows |
| Elf rogue | Quiet skirmisher: does not shout on sight; calls for help only after fleeing. Circles, feints, slips away when hurt |
| Goblin | Brave in a crowd, runs when alone or hurt |
| Kobold | Sly: waits behind you and stabs once |
| Wolf | Pack hunter: surrounds, darts in and out |
| Wild boar | Short temper: charges in a straight line |
| Skeleton | Slow, never runs, never warns, moves in a line |
| Giant rat | Many and hasty, flees early |
| Cave spider | Patient, sees nearly all round, leaps |
| Fire imp | Restless series of quick blows |
| Young wyvern | Alone, dives from a distance |
| Slime, mushroom | Simple: come closer and hit |
| Stone creature, forest guardian | Heavy, wide blows; never retreat |
| **Bandit Captain** | Duels with feints. At 55 % health he calls everybody onto you, at 25 % he presses without pause |
| **Goblin Warlord** | Lets his goblins fight and shouts. The fewer are left, the more he fights himself; furious from 40 % |
| **Grave Knight** | Never steps back. Slow, terrible, always announced; at 50 % and 20 % the pauses shrink |

**Combos.** After a blow an enemy goes on with the chance `combo` of its type. Bandit, orc raider, dwarf outlaw, elf rogue, goblin and skeleton then draw one of their `combos`: a weight and one or two moves of `src/server/EnemyMoves.luau`. All others, the bosses included, add one quick blow as before; a boss phase may set its own `combos`. The limits:

- At most three blows in a turn, the first one included, with damage factors of 2.5 together. A blow that would exceed this ends the combo. After two turns with a combo comes one without.
- Every blow has its own full wind-up, which begins at least 0.35 s after the one before was decided. After the last blow the enemy stands open for the whole `recover` of that blow.
- A charge or a feint never follows a blow. A mistake in the data stops the server at the start and fails the tests.
- The combo ends when the target is gone, out of reach, on another level or more than 60 degrees to the side, or when a push interrupts it.

**Directions (Studio-only prototype).** With the switch `EldoriaDirectionalMelee` every blow, also each one of a combo, comes from `left`, `right` or `middle`: one of the `directions` of its move in `EnemyMoves.luau`. An arrow over the enemy shows the side of the player the blow arrives at; it hides while the player blocks, because blocking has no direction. A feint shows one too, and the real blow may come from another side. Without the switch nothing changes. The player's own strikes cycle right, left, overhead by themselves; nobody chooses a direction. See [DIRECTIONAL-MELEE.md](DIRECTIONAL-MELEE.md#attacks-of-enemies).

How the moves look: [CREATURE-DESIGN.md](CREATURE-DESIGN.md#looks-of-the-moves).

**Cover.** Shot from a place it cannot fight at (a rock without a way up, or beyond its area), an enemy takes cover: it looks for a place the shooter cannot see, in its area, goes there and waits 2.5 to 5 s. It remembers the shooter for 12 s after the last hit, however short its memory. All enemy types do this, also those that never retreat or step back (stone creature, forest guardian, Grave Knight); otherwise they could be shot for free. Somebody beside it on its own level is still fought. With nothing to hide behind it backs off, never beyond 1.3 times the area. The group remembers an unreachable place for 25 s plus 0 to 6 s for each enemy, so they do not all leave cover in the same moment.

### Ranged enemies

**Switch `EldoriaEnemyRanged`** (boolean attribute on `ServerStorage`, **ships off**, read once at server start, works only together with `EldoriaEnemyRigs`): the skeleton archer shoots arrows; orc shaman, shadow cultist and necromancer cast bolts (storm, arcane, nature). Off, no remote exists and the four fight in melee as before. Bosses do not shoot. **Lune-tested only, never run in Studio**; all numbers are placeholders.

| | Arrow | Bolt |
| --- | --- | --- |
| Wind-up / open afterwards | 0.9 s / 0.8 s | 1.0 s / 0.8 s |
| Damage factor | 0.9 | 1.0 |
| Seconds from one shot to the next | 3 | 3.5 |
| Half width of the hit | 1.2 studs | 1.6 studs |
| Chosen up to | 45 studs | 45 studs |

- **Behaviour:** they keep 24 to 28 studs away and shoot when they see the target and it is their turn (the same two turns per player as for blows). Only somebody within 7 studs, in sight and on their level, is struck instead. Whoever sees its target does not hide from it on a rock, and shoots back from the border of its area. Out of its sight or range it takes cover like the others.
- **The shot:** the aim is fixed at the end of the wind-up and never turns afterwards, so stepping aside avoids it. 60 studs/s, 80 studs, at most 24 shots at once in the whole place (one more is not released). It ends at the first player or solid thing; enemies are not in its way. Death, a player's combo hit or removal before the release cancels it; afterwards it flies on without its shooter.
- **Damage:** once, on the server, through `IncomingDamage` with the source `bow` or `magic` and the place of the release. A shield in that direction stops both, a raised sword guard neither. A hit slows like a blow.
- **Code:** `EnemyMoves.shots`, `EnemyPersonalities.ranged`, `Mobs.strike` (release), `EnemyShots` (flight), `EnemyShotService` (rays, remote), `EnemyShotRules` (numbers shared with the client), `EldoriaEnemyShots` (view, with `BowArrowView` and `SpellFx`). The one remote `EldoriaEnemyShot` goes from the server to the clients near the shot; clients send nothing. Own flight code instead of FastCast2: a straight line without gravity needs one ray per frame and no dependency.
- **Deviation from #34:** that issue plans spells through a learned spellbook, slots and mana, for players. Enemies cast without any of it: a bolt is an enemy move with a cooldown. When #34 brings a shared ability system, the bolts should move there.
- **Known:** while no rig model of a type is built, its stand-in shoots without a bow. The bow string does not move.

To change a character, change its numbers. The tests check that every type keeps the fairness rules; they do not check whether it is fun.

## Sneaking

Crouched walking is the sneaking (the server attribute `EldoriaSneaking`); there is no extra button. The host reads it per player and the mind (`EnemySenses`) treats a crouched player it does not know yet differently: it sees him only within 0.6 of its sight range, notices him all round only within 0.4 of its near range, and takes 1.5 times as long to be sure. This holds for every belief that is not known yet, also a suspicious one and also while the enemy is alert. Speed still decides the noise: a crouched player is silent, one who falls or is pushed fast is heard.

- **Known stays known.** A player the enemy already knows is seen as before when he crouches; only cover helps then. Crouching is no vanishing trick in a fight.
- **Reach from behind.** Getting into striking reach from behind while sneaking is intended: it is the reward for sneaking. Measured in the tests (bandit, placeholder numbers): from behind crouched about 3 studs, walking about 10, sprinting about 22; from the front crouched about 24, walking about 42.
- **Cover.** The server ray for a crouched player ends 1 stud below his root (`SNEAK_LOWER` in `EnemyHost`), because the model is only posed crouched on the client. It then ends about 2 studs above the floor. The enemy looks from about 4 studs, so a wall of 2.5 studs hides him only when he crouches close behind it (the last quarter of the way), a higher one from farther away. This also holds for an enemy that already knows him. Calculated; Studio confirmed only one spot, the player 1.5 studs behind a wall and 8 studs from the enemy (see the results below). Farther behind a wall, and an enemy that already knows him: NOT RUN.
- **Not covered:** peaceful animals (they do not use the enemy mind), and any hostile enemy without the mind installed (it stands still).

## Knockback

A melee hit or a thrown spear pushes a surviving enemy a short way back from the attacker. Only enemies: players are never pushed, and peaceful animals neither. Server only; tested with Lune, **never run in Studio**. All numbers are placeholders in `src/server/KnockbackRules.luau`; `ENABLED = false` there switches it off.

| Weapon type | Studs |
| --- | --- |
| Dagger | 1.5 |
| Sword, spear thrust | 2 |
| Axe | 2.5 |
| Thrown spear | 3 |
| Hammer | 4 (the cap) |
| Bow, crossbow, staff, anything else | 0 |

- **Character:** the field `knock` in `EnemyPersonalities.luau` scales the way: forest guardian 0, stone creature 0.4, young wyvern 0.5, all others 1. Bosses are never pushed. Less than 1 stud is left out, so a stone creature yields only to an axe, a hammer or a thrown spear.
- **When:** at most once a second, counted from the last push that happened. Not while a blow is coming, nor during a dash or feint: a begun blow is carried out. While the enemy stands open after its blow it can be pushed. A killing blow does not push. Exception (Studio-only prototype `EldoriaDirectionalMelee`): a hit of the player's three-hit combo interrupts a blow that is coming and holds a hostile enemy for a short timed moment (just past the next hit, 0.6 s after the last one), and the third hit pushes even within the second; bosses are never affected.
- **Where to:** straight away from the attacker, without a change of height; if both stand at the same place, backwards. The way and 2 studs behind it must be free, dry and even, and the end inside the area of the camp (up to 1.3 times its radius) or nearer to its middle than before. Otherwise half the way is tried, then nothing happens.
- **How:** it slides backwards at 20 studs/s, still facing the attacker, does nothing else for 0.3 s (the 0.2 s decision tick makes it up to about 0.5 s) and then goes on with what it did. A patroller that is more than 1.3 times the radius away from its old anchor can refuse an outward first push.
- **The way of a hit:** hook `combat:hit` in `EldoriaServer` -> `Port.pushEnemy` -> `Mobs.push` -> `EnemyHost` -> `EnemyBrain.push`. The damage does not depend on it.

Limits: the check of the ground looks at the start and the end of so short a way, so a gap narrower than that is not seen, and a step of up to 4 studs counts as even. The free 2 studs are the same for big bodies. The body walks with `Humanoid:MoveTo`, which may stop up to about a stud early, so the push of a dagger may be hard to see.

## Check in Studio

In a scratch copy, with the rules of [RUN-SLICE-PLAYTEST.md](RUN-SLICE-PLAYTEST.md). Record PASS, FAIL or NOT RUN.

| # | Step | Expected |
| --- | --- | --- |
| 1 | Set an `EnemyCamp` and a way of three `EnemyPatrol` points, start, watch from afar | Sentries look around, the patrol walks its way in a column |
| 2 | Approach a bandit from behind crouched, walking, then sprinting; then from the front crouched and walking | From behind noticed at about 3, 10 and 22 studs; from the front at about 24 (crouched) and 42 (walking). Values of the test model with the placeholder numbers (steps of 0.2 s), to be read as rough; a crouched approach clearly later than a walking one |
| 3 | Kill a lone scout within a second of its shout | The camp stays calm |
| 4 | Let the shout finish | The others come, from different sides; at most two hit at a time |
| 5 | Stand behind a wall, a fence or a house | They walk around it and do not get stuck |
| 6 | Run out of the area; then stand just beyond the border | They give up at its border and go back; whoever stays right beside them is attacked. Whoever is hit from beyond the border takes cover instead of standing or going home |
| 7 | Hide during a chase | They search where they last saw you, then give up |
| 8 | Step aside when a boar charges | It runs past |
| 9 | Fight each boss down | Phases show at the health values above; every blow can be seen coming |
| 10 | Circle an enemy, walking and sprinting | It turns with you without jitter, also during a blow; behind its back you are not hit; the animation fits the hit |
| 11 | Open the server's script performance view with two camps awake | Note the share of enemy scripts |
| 12 | Obstacles: step behind a wall during a blow; stand on a rock with a ramp; stand on a block without a way up, hide there, come down | The blow misses; they come up the ramp; below the block they strike no air and keep moving, give up the search and go home, and attack again once you are down |
| 13 | Stand on a rock without a way up, next to a wall or house; shoot (or hit) an enemy; walk about and jump on the rock; come down | It goes behind the wall and waits there; it can be hit only on its way and when it looks out again, about half of the time or less; jumping changes nothing; once you are down it attacks. With no wall near it backs off but stays in its area |
| 14 | Knockback: hit a bandit with a dagger, a sword, an axe and a hammer, thrust and throw a spear | It slides back facing you, farther with the heavier weapon, stops and fights on; no jitter, no turning round |
| 15 | Knockback: push enemies against a wall and a fence, towards water and the edge of a rock or bridge, and at the border of a camp | They stay in front of it; nobody falls, swims or gets stuck |
| 16 | Knockback: strike as fast as you can with a dagger and a sword; hit during the wind-up and during a charge | It still gets its blows in; the wind-up and the charge are not broken off |
| 17 | Knockback: hit a boss, a forest guardian, a stone creature, a deer and (duel) another player | Only the stone creature moves, and only by an axe, a hammer or a thrown spear |

### Results

**2026-12-25, state of PR 352 before its merge:** local copy, flat test ground, placeholder bodies, player with 5000 health. Passed: 1, 3, 4, 6, 7, 8, 9. Step 11 measured: enemy scripts took 8 % of the script time at rest and 11 % in a fight, with six enemies. Not passed, corrected afterwards:

| # | Seen | Cause and correction |
| --- | --- | --- |
| 2 | Sprinting was noticed at 16 to 19 studs, walking at 15 | Walking counted as loud, and a noise needed time to be noticed. The thresholds now fit the speeds of the game, without the race factor, and a noise is noticed at once |
| 5 | After going around an obstacle some stood still, once for over 35 s | After a failed way the enemy gave up at each step and threw the next answer away before it came. It now waits for the answer |
| 10 | No turning during a blow, hits with its back to the player | Only the distance was checked. It now turns during the wind-up, and a blow needs the target in front |
| - | A wolf stood idle beside the player at its border for about 15 s | It now fights somebody that close, or goes back after 5 s |

**2026-12-25, state of PR 363:** the corrections ran in Studio (local copy, placeholder bodies, player with 5000 health). Passed: 2, 5, 6, 10 and the wolf.

**2026-12-25, obstacles (step 12):** three faults seen in the same Studio copy, corrected afterwards. Studio result of the corrections (same copy, simulated ping of about 245 ms): **passed**. Wall during the wind-up 0 of 8 hits, without a wall 6 of 6, over a fence 3 studs high 6 of 6. An enemy put into the corner of the rock was on top after 1.5 s. Below the block no blow in two runs, longest standstill 3.5 s; whoever came down was attacked again. A crate 4.5 studs high, a house with a narrow door, a closing gate and a dead end worked as before. Large bodies: NOT RUN; real terrain and several floors: see step 13.

| Seen | Cause and correction |
| --- | --- |
| A blow landed through a wall that came in between during the wind-up, 8 of 8 times | Only distance and direction were checked. It now also needs a free way |
| Beside a rock with a ramp an enemy stood for over 20 s | It skipped the jump of its path, because points counted as reached by horizontal distance alone. Height now counts too |
| Below a player on a block without a way up it stood still for 13 to 18 s, or began blows that could not hit | It looked for a point in the air and never noticed that there is no way. It now notices, attacks only on the same level, prowls for 5 s before it tries again as long as the player stays up there, and no search walks longer than 15 s to one place |

**2026-12-25, cover (step 13), real terrain and several floors:** same Studio copy, terrain of Greenvale, placeholder bodies. The shots were one hit per second by a test script on the nearest enemy with a clear line to the player, not real arrows. **Passed**, measured as the share of seconds with a hit; without cover it is 100 %.

| Scene | Seen |
| --- | --- |
| Block without a way up, a crate and a rock near; the player walks about and jumps up there | Two bandits hid behind them, a wolf backed off to more than 120 studs; 27 hits in 57 s (47 %), in the last 25 s one enemy at a time looked out. One bandit alone, player standing still, before the correction below: 21 in 62 s (34 %) |
| Block in the open, nothing near | Three of four hid at the foot of the block, the fourth backed off to more than 115 studs, inside its area; 17 hits in 43 s (40 %). Before the correction (they backed off too little) 43 in 43 s. Once the player was down they attacked |
| House with three floors, two stairs | A skeleton followed over both stairs and fought on each floor |
| Steep hill of 40 studs | A bandit and a wolf climbed it and fought at the top; the second bandit gave up at its border |
| Village: once round two houses | Two bandits and a wolf kept up, longest standstill 0.6 s |

**2026-12-30, state of PR 606, in the place "Vier Reiche" (draft v220, Studio Play, one player with 1000000 health moved by a test script):**

- **Step 2, passed.** One bandit, its body held in place and its facing pinned, sight 20 studs (not the 45 of the test model). Distance at which it called out its suspicion: from behind crouched 2 to 3, walking 8, sprinting 10 to 24; from the front crouched 8 to 10, walking 16, sprinting 22. Two or three runs each, walking from behind and sprinting from the front one. Sprinting is heard (up to 26 studs), so it carries farther than the sight. The wide spread was not examined. In a separate check LeftControl set `EldoriaSneaking` and WalkSpeed 8.
- **Low wall, passed.** Player at 8 studs, 1.5 studs behind a wall: crouched not noticed in 6 s (walls of 2.5 and 3.5 studs); standing behind 2.5 studs, or crouched without a wall, noticed within 0.6 s. One run each.
- **Step 5, passed.** 17 runs at 7 places (houses, ruins, tents, a pen, palisades, a high fence, a stall; bandits and orcs): the player ran from the middle of the camp to a hidden point 14 to 30 studs away. 119 of 124 enemies came within 9 studs in 13 to 14 s; at the end of a run nobody had been standing still for more than 4 s farther than 12 studs away. The other five did not arrive in that time. Standstills over 4 s were tracked for the whole run only at the first place (none). castle_crownkeep and aschenraun_3 had no fitting hidden point: NOT RUN there.
- Step 10 was not repeated.

Large bodies (forest guardian): NOT RUN.

**Knockback (steps 14 to 17):** NOT RUN. Lune tests only.
