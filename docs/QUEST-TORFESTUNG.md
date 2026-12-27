# Quest: Gate of Bandits (Die Torfestung)

**State: code and Lune tests only. The camp marker is not placed, so the quest cannot be completed in the game yet. Not run in Studio.**

## What exists

- Quest `torfestung` in `src/shared/Eldoria/QuestDefs.luau`: defeat 4 bandits of the camp whose `GuardSite` is exactly `torfestung`. Reward: 2 Healing Salve and 3 Iron Ore, no gold.
- It starts by itself for every player in every place, like all quests, so its text names Vier Reiche.
- Event flow, server only:
  1. `RealmLayout` reads `GuardSite` from the `EnemyCamp` marker; `RealmEnemies.roster` puts it on the enemy as `post.site`.
  2. When the enemy dies, `EldoriaServer` calls `Port.siteEnemyDefeated(killer, site, template)`.
  3. `Adapter.clearTarget` lets only listed pairs through (`Adapter.CLEAR_SITES`: `torfestung` counts `Bandit`).
  4. The port emits `site:enemy`; Progression turns it into the kind `clear`, target `torfestung`.
  5. Quests counts to 4 and completes; Eldoria pays the reward once per player and server session.
- The kind is `clear`, not `kill`: the vendor already counts the same death in `kills_total`.

## Limits

- Only the last damager gets the credit. The progress of a group is not shared.
- Defeated enemies return after 600 s (`CampDirector.RESPAWN_SECONDS`). Whoever misses one of the four bandits waits for the respawn.
- Nothing is saved (#12). Progress is lost on a server change, and a new server pays the reward again.

## Open: setup in Studio (Vier Reiche)

Place it at the gate line `b34_env-crownwall-gateline` (village_muehlfurt), x -1283 to -1187, z 2233 to 2257.

1. Exactly one part with the tag `EnemyCamp` and the attributes `GuardSite` = `torfestung` (lower case, exact) and `GuardKind` = `bandit`. `Boss` = true is optional; the captain counts as a bandit.
2. Exactly 5 child parts named `SpawnPoint`, each with a floor below it. The bandit pack then has 4 bandits and 1 wolf. The wolf does not count, and with fewer points there are too few bandits.
3. A `LootContainer` with the attribute `GuardSite` = `torfestung`, so the camp guards its loot.
4. No plain camp (without `GuardSite`) within 180 studs, or its enemies mix with the bandits and do not count.
5. The camp must lie in the human region. In another region of Vier Reiche a bandit camp holds that region's people, and the quest cannot be completed.

General marker rules: [EXPEDITION-DESIGN.md](EXPEDITION-DESIGN.md#how-to-mark-a-guarded-site).

Then check in a playtest: the `[RealmLayout]` lines name the camp and its container, four bandits complete the quest once, the wolf does not count, and the quest window (L) shows the progress in German and English.
