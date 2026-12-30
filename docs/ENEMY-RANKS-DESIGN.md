# Enemy races, roles and ranks (issue #224)

Status: slices 1 to 4. `src/server/EnemyStats.luau` is a pure, server-only module; `makeEnemy` in `src/server/EldoriaServer.server.luau` applies it to every spawned enemy, and `src/client/EldoriaEnemyNameplate.client.luau` shows names and the boss bar. `src/server/EnemyRankLoot.luau` raises loot by rank. All numbers, traits, template mappings and boss entries below are **proposals/placeholders** for playtests (#184). No Studio run.

## Formula

Value = base x race x role x rank x traits x seeded spread (uniform +-10 percent on health, damage, speed, defence). Bosses differ, see below.

Defence is in EquipmentCore armor points: (base Defence, 0 if absent, + race + role + trait points) x spread. Damage is reduced with `EquipmentCore.mitigate` (see Server wiring); this module has no mitigation rule.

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
| Boss | 1 (final base) | 1 (final base) | 2 | never rolled (placed) |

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

**Boss rule.** The health, damage and walk speed of a boss config (`RealmEnemies` BOSSES over its archetype) are already the final base. Race, role and rank factors do not apply to them; only the spread and the absolute limits do. The defence points of race, role and traits still count. So `tough` and `fierce` are no-ops for bosses (names only), while `swift` (speed) and `armored` (defence) work. Example: Bandit Captain 270 health and 18 damage, each +-10 percent, damage then rounded (16 to 20).

The boss ids are a proposal: bosses are keyed by display name today (`RealmEnemies`). Whether these three bosses stay is an open owner question.

## Identity

- The existing `config.Template` ids are the stable enemy type ids.
- `(campSeed, enemyIndex)` is only a proposed stat slot, not the identity of a live instance: no camp seed exists in code. The same holds for the position seed in use: the 32-bit hash may collide, and a respawn reuses it.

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
- Bosses are not built from a health factor: the `RealmEnemies` numbers (4.5x to 6x of the archetype) stay the base, see Boss rule.

## Seed

`seedFor(campSeed, enemyIndex)` gives a 32-bit seed; `rolls(seed)` gives six numbers (four spread, two trait picks); `unit(seed, RANK_STREAM)` feeds `rankRoll`. `seedFor` has no caller in the game: spawns use `seedForPosition(floor(x), floor(z))`, which takes any integers. So a spawn point always gives the same rank and values, also after a respawn and in every server.

## Server wiring (slice 2)

- `makeEnemy` calls `EnemyStats.applyTo(config, seed)` before it builds the model and passes the returned copy on (Humanoid, adapter attributes, SurvivorCore Mobs). The shared archetype is not changed. An error spawns nothing and warns once per enemy name.
- Model attributes set on the server: `Rank`, `DisplayName`, `Traits` (comma-separated ids), `Defence`. They replicate; the nameplate client (slice 3) reads the first three.
- Defence is applied in one place: `Adapter.resolveHit` behind the port's `Mobs.damage` wrapper, after the race `DamageMult`, for every source, with `EquipmentCore.mitigate` (default config). The result is not rounded. Formula limit: 60 points take 30 percent.
- The `combat:hit` hook still reports the damage before `DamageMult` and defence.

## Name and boss UI (slice 3)

- Rules: `src/shared/Eldoria/EnemyNameplateRules.luau` (pure). Client: `src/client/EldoriaEnemyNameplate.client.luau`, read-only, reads the model attributes `Rank`, `DisplayName`, `Traits`; no remotes.
- Look-at: a camera ray through the screen centre about 10 times a second, own character excluded. Normal shows nothing; Veteran the name; Elite a yellow name and trait line; Boss an orange name and traits. Range 25 studs, measured from the character.
- The nameplate is a BillboardGui above the health bar. The boss bar is in a ScreenGui at the bottom centre, on top of the HUD stack (`UiLayout.bottomStack(...).transients.boss`, so its height above the bottom depends on the view and mode), at most 600 px wide. It shows the nearest living boss within 80 studs that is damaged or was hit in the last 8 seconds (80 and 8 are proposals). A boss that has not been hit yet shows no bar; a damaged boss that is idle keeps it while it is within 80 studs. The client polls at 10 Hz.
- Server: the name label on the `HealthBar` billboard is removed (the bar stays) and enemy humanoids use `DisplayDistanceType = None`.
- Studio rendering and behaviour are unverified. That the default Humanoid name tag would otherwise appear is assumed, not observed.
- Open: the boss bar is not hidden while the character sheet or another centred panel is open (it only has a lower DisplayOrder).

## Loot by rank (slice 4)

Rules: `src/server/EnemyRankLoot.luau` (pure, server-only). Rank changes the amount and the chance of the existing rolls; there are no new items, tables or rolls.

| Rank | Count bonus | Chance scale | Weapon chance (base 6 %) | Armor chance if no weapon dropped (base 5 %) |
| --- | --- | --- | --- | --- |
| Normal | 0 | 1 | 6 % | 5 % |
| Veteran | +1 | 1.5 | 9 % | 7.5 % |
| Elite | +2 | 3 | 18 % | 15 % |
| Boss | +4 | 3 | always | never rolled (the weapon always drops) |

- Count: the roll in [LootMin, LootMax] plus the bonus, at most 50. For the same random number the count rises strictly with rank.
- Chance: the server passes `u / scale` as `uChance` to the unchanged `WeaponLoot.rollEnemyDrop` and `ArmorLoot.rollEnemyDrop`. Only templates that already drop weapons or armor are affected. Bosses keep `uChance` 0 for the weapon, so the boss scale has no effect today.
- Supply roll: `SupplyLoot.rollEnemyDrop` (Bandit 20 %; Goblin, OrcRaider, DwarfOutlaw, ElfRogue, OrcShaman, ShadowCultist and Necromancer 10 %; one Bandage, in addition to the other loot) gets the same scaled chance (`scaleChanceRoll`), so Elite and Boss rolls are three times as likely (Bandit 60 %; the 10 % types 30 %). It is a third chance roll beside weapon and armor; the count bonus does not apply (always one).
- The rank comes from the stats the server resolved at spawn, never from the replicated `Rank` attribute.
- Fail closed: an unknown rank counts as bonus 0 and scale 1; an invalid random number gives LootMin and no weapon or armor; an invalid loot range grants no loot item and warns. `validate` runs at server start; on problems it warns and every enemy drops with bonus 0 and scale 1.
- Unchanged: only the last damager (stamped by the server) gets loot, once per enemy; what does not fit is spilled as a ground bag.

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
- Loot balance (#184): enemies that drop a single item (LootMin = LootMax = 1) give three at Elite; the three bosses give 5 to 7 (Bandit Captain) or 5 to 6 (Goblin Warlord, Grave Knight) of their loot item.
- Elite spots can be farmed: the rank is fixed per spawn point, so the same place gives an Elite after every respawn (#184).
- Loot by rank is not persisted until #12.
- Slice 4 has not run in Studio; only Lune tests and source pins.
- Studio playtest of slice 2 (#184): nothing has run in Studio.
- No cleanup test for despawn or disconnect. The existing enemy cleanup and the older `HealthChanged` connections in `makeEnemy` are unchanged and not retested in Studio.
- `warnedEnemyStats` is bounded: it is keyed by enemy name.
- `BowRelease` receives a `clientAlpha` that is unused.

The `Minotaur` archetype sets `Rank = "Elite"`, so it is Elite at every spawn point instead of by the roll.
