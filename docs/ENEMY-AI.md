# Enemies: placing them and giving them a character

How it works and why: [ADR 0026](adr/0026-give-enemies-a-personality-with-utility-decisions-and-small-behaviour-trees.md). Tested with Lune only, **not run in Studio**. All numbers are placeholders.

## Place them

Everything is an invisible, anchored marker part with a tag, preferably in `workspace.RunLayout`. The tool "Marker" of the [Eldoria tools](ELDORIA-TOOLS.md) sets both kinds with a click ("Gegnerlager", "Patrouille").

Without any marker the realm computes its camps as before. Their enemies now guard, walk rounds and warn each other without further work.

### A camp that defends an area: tag `EnemyCamp`

| Attribute | Meaning |
| --- | --- |
| `GuardRadius` | Studs around the marker that the camp defends: 25 to 250, default 90. Enemies chase no farther, or half as far again for 8 s after being hit |
| `Boss` | `true`: the first enemy is a boss |
| `GuardSite`, `GuardKind` | Loot stays locked until the camp is dead, see [EXPEDITION-DESIGN.md](EXPEDITION-DESIGN.md#how-to-mark-a-guarded-site) |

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
| `GuardKind` | Default `bandit`. `orc_raiders`, `dwarf_outlaws`, `elf_rogues` and `raiders` select figure packs; other values keep the default packs |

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

To change a character, change its numbers. The tests check that every type keeps the fairness rules; they do not check whether it is fun.

## Check in Studio

In a scratch copy, with the rules of [RUN-SLICE-PLAYTEST.md](RUN-SLICE-PLAYTEST.md). Record PASS, FAIL or NOT RUN.

| # | Step | Expected |
| --- | --- | --- |
| 1 | Set an `EnemyCamp` and a way of three `EnemyPatrol` points, start, watch from afar | Sentries look around, the patrol walks its way in a column |
| 2 | Approach from behind at walking speed, then again sprinting | Sprinting is noticed much sooner |
| 3 | Kill a lone scout within a second of its shout | The camp stays calm |
| 4 | Let the shout finish | The others come, from different sides; at most two hit at a time |
| 5 | Stand behind a wall, a fence or a house | They walk around it and do not get stuck |
| 6 | Run out of the area | They give up at its border and go back |
| 7 | Hide during a chase | They search where they last saw you, then give up |
| 8 | Step aside when a boar charges | It runs past |
| 9 | Fight each boss down | Phases show at the health values above; every blow can be seen coming |
| 10 | Circle an enemy | It keeps facing you without jitter; the blow animation fits the hit |
| 11 | Open the server's script performance view with two camps awake | Note the share of enemy scripts |
