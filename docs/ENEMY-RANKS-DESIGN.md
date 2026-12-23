# Enemy races, roles and ranks (issue #224)

Status: slice 1 only. `src/server/EnemyStats.luau` is a pure, server-only module that nothing requires yet. All numbers, traits, template mappings and boss entries below are **proposals/placeholders** for playtests (#184). No Studio run.

## Formula

Value = base x race x role x rank x traits x seeded spread (uniform +-10 percent on health, damage, speed, defence).

Defence is in EquipmentCore armor points: (base Defence, 0 if absent, + race + role + trait points) x spread. Slice 2 reduces damage with `EquipmentCore.mitigate`; this module has no mitigation rule.

| Race | Health | Damage | Speed | Defence points |
| --- | --- | --- | --- | --- |
| Human | 1 | 1 | 1 | 5 |
| Orc | 1.2 | 1.15 | 0.9 | 5 |
| Elf | 0.85 | 1 | 1.1 | 3 |
| Dwarf | 1 | 1 | 0.9 | 20 |
| Neutral (beasts, undead, other monsters) | 1 | 1 | 1 | 0 |

| Role | Health | Damage | Speed | Defence points |
| --- | --- | --- | --- | --- |
| brawler | 1.1 | 1.1 | 1 | 0 |
| skirmisher | 0.85 | 1 | 1.1 | 0 |
| guard | 1.15 | 0.9 | 0.9 | 10 |

| Rank | Health | Damage | Traits | Spawn weight |
| --- | --- | --- | --- | --- |
| Normal | 1 | 1 | 0 | 80 |
| Veteran | 1.3 | 1 | 0 | 15 |
| Elite | 1.8 | 1.25 | 1 | 5 |
| Boss | 4 | 1.4 | 2 | never rolled (placed) |

| Trait id | Effect |
| --- | --- |
| tough | health x1.2 |
| fierce | damage x1.15 |
| swift | speed x1.1 |
| armored | +15 defence points |

| Boss id | Template | Name | Traits |
| --- | --- | --- | --- |
| bandit_captain | Bandit | Bandit Captain | tough, fierce |
| goblin_warlord | Goblin | Goblin Warlord | fierce, swift |
| grave_knight | Skeleton | Grave Knight | tough, armored |

The boss ids are a proposal: bosses are keyed by display name today (`RealmEnemies`). Whether these three bosses stay is an open owner question.

## Identity

- The existing `config.Template` ids are the stable enemy type ids.
- `(campSeed, enemyIndex)` is only a proposed stat slot, not the identity of a live instance: no camp seed exists in code yet, the 32-bit hash may collide, and a respawn reuses the pair.

## Templates

Keys are the 14 `config.Template` ids (`Adapter.ENEMY_TEMPLATES`). Bandit is Human; all others are Neutral, including Goblin and Kobold (no race invented for monsters; open for the owner). No current template uses Orc, Elf or Dwarf.

| Role | Templates |
| --- | --- |
| brawler | Bandit, Slime, WildBoar, YoungWyvern |
| skirmisher | CaveSpider, FireImp, GiantRat, Goblin, Kobold, Wolf |
| guard | ForestGuardian, Mushroom, Skeleton, StoneCreature |

## Limits

- Non-bosses: health at most 3x base, speed at most 1.15x base.
- All ranks: health 1-1500, damage 0-60, walk speed 4-22, defence 0-60. The absolute limits apply after the caps.
- Only these global value limits exist; whether races need their own limits is an open owner question.
- Health, damage and defence are whole numbers; speed has two decimals.
- The health cap can flatten Elite spread for tough combinations; tune in playtests.
- Today's `RealmEnemies` bosses have 4.5x to 6x base health. Boss 4x will not reproduce them; slice 2 must decide.

## Seed

`seedFor(campSeed, enemyIndex)` gives a 32-bit seed; `rolls(seed)` gives six numbers (four spread, two trait picks); `unit(seed, RANK_STREAM)` feeds `rankRoll`. The server must own the camp seed. Who picks it is slice 2.

## Research note

Short notes on approaches of other games. Every row comes from web search summaries; the pages were never fetched, and no game was played. All rows are therefore **unverified**.

| Game | Approach | Adopted here | Verification |
| --- | --- | --- | --- |
| [Path of Exile monster tiers](https://www.poewiki.net/wiki/Monster) | Rarity tiers above normal monsters, with more life and added modifiers; unique monsters are named. | Rank ladder with health factors; elites and bosses get traits. | Unverified: search summary only, page never fetched. |
| [Shadow of Mordor / War Nemesis](https://shadowofwar.fandom.com/wiki/Nemesis) | Individual captains with own names, strengths and weaknesses, which persist and react to the player. | Named bosses with fixed traits. Not adopted: persistence, memory, weaknesses. | Unverified: search summary only, page never fetched. |
| Escape from Tarkov bosses | Named bosses tied to locations, with guards and better loot. | Fixed places, companions and better loot (later slices). | Unverified, unsourced: search summary only, page never fetched. |
| Hunt: Showdown | Few distinct bosses as the objective of a match, each with its own behaviour. | A boss should be worth the fight; own behaviour is out of scope. | Unverified, unsourced: search summary only, page never fetched. |

## Open

- Trait list, boss set, goblin/kobold race, per-race value limits.
- Slices 2-4: server wiring and defence, name and boss UI, loot by rank. Check reuse against #18 and #40 before slice 2.
