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
| `orc`, `troll` | Orc raiders (there is no troll yet) | Goblin Warlord |
| `goblin` | Goblins and a kobold | Goblin Warlord |
| `undead` | Skeletons and a giant rat | Grave Knight |
| `beast` | Wolves and a wild boar | in turn |
| `orc_raiders`, `dwarf_outlaws`, `elf_rogues`, `raiders` | That people, or all three mixed | in turn |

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

**Cover.** Shot from a place it cannot fight at (a rock without a way up, or beyond its area), an enemy takes cover: it looks for a place the shooter cannot see, in its area, goes there and waits 2.5 to 5 s. It remembers the shooter for 12 s after the last hit, however short its memory. All enemy types do this, also those that never retreat or step back (stone creature, forest guardian, Grave Knight); otherwise they could be shot for free. Somebody beside it on its own level is still fought. With nothing to hide behind it backs off, never beyond 1.3 times the area. The group remembers an unreachable place for 25 s plus 0 to 6 s for each enemy, so they do not all leave cover in the same moment.

To change a character, change its numbers. The tests check that every type keeps the fairness rules; they do not check whether it is fun.

## Check in Studio

In a scratch copy, with the rules of [RUN-SLICE-PLAYTEST.md](RUN-SLICE-PLAYTEST.md). Record PASS, FAIL or NOT RUN.

| # | Step | Expected |
| --- | --- | --- |
| 1 | Set an `EnemyCamp` and a way of three `EnemyPatrol` points, start, watch from afar | Sentries look around, the patrol walks its way in a column |
| 2 | Approach a bandit from behind sneaking, walking, then sprinting | Noticed at about 9, 11 and 26 studs |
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

Large bodies (forest guardian): NOT RUN.
